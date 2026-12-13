"""Fast, bit-exact execution of the integer contract runtime (``ptq.contract.runtime``).

``FastContractRuntime`` is a drop-in subclass of ``ContractRuntime``: every method keeps the
same signature and returns the same integer codes (and the same dtypes) as the original, so a
variant written against ``ContractRuntime`` can subclass this class unchanged. Speed comes from
three exact substitutions, each guarded by a bound check with a fallback to the original code:

* Integer GEMMs (Linear, QK, PV) run in FP32 when every partial sum is provably an integer of
  magnitude <= 2**24 (Cauchy-Schwarz per row for Linear, max/row-sum bounds for attention). Rows
  that fail are split ``a = 64*hi + lo`` (each half certified) or run in FP64 as before.
* ``multiply_shift`` / ``round_shift`` / ``round_divide`` run in FP64 (``round(x*M*2**-s)``,
  ``round(n/d)``; IEEE ties-to-even) when the exact product is < 2**53, otherwise in int64 with
  bit operations, otherwise through the original big-int code.
* Weights are converted to FP32 once at load. Token-zero variants retain INT8 inputs.

Extra entry points: ``forward_rows`` (LM head only on selected rows) and ``packed_forward``
(several sequences sharing a prefix packed in one call with a tree attention mask). Both are
exact for any runtime whose attention depends only on the allowed key set (true for v1.1 and v1.2);
``ptq.evaluation.fast`` checks this per variant before using them.
"""
from pathlib import Path
from types import SimpleNamespace

import torch
import torch.nn.functional as F

from ptq.contract.runtime import ArtifactCache, ContractRuntime, RuntimeFormat
from ptq.contract.integer import multiply_shift, round_divide, round_divide_scalar, round_shift
from ptq.contract import softmax as softmax_contract

FP32_EXACT = 1 << 24      # every integer with |x| <= 2**24 is exact in FP32
FP64_EXACT = 1 << 53
STATS = {"linear_rows_fp32": 0, "linear_rows_split": 0, "linear_rows_fp64": 0,
         "matmul_fp32": 0, "matmul_fp64": 0, "mul_shift_f64": 0, "mul_shift_i64": 0,
         "mul_shift_fallback": 0, "divide_f64": 0, "divide_fallback": 0}


def _maxabs(tensor):
    """max |x| as a Python int (no narrow-dtype overflow of abs(INT_MIN))."""
    if not tensor.numel():
        return 0
    return max(-int(tensor.min()), int(tensor.max()))


def _pow2(shift):
    """Exact float64 2**-shift for integer shifts in [-1000, 1000] (built from the exponent bits)."""
    shift = torch.as_tensor(shift, dtype=torch.int64)
    return torch.bitwise_left_shift(1023 - shift, 52).view(torch.float64)


def exact_multiply_shift(value, multiplier, shift, *, as_float=False):
    """Bit-identical to ``ptq.contract.integer.multiply_shift``; returns int64 (or float64 if as_float)."""
    value = torch.as_tensor(value)
    multiplier = torch.as_tensor(multiplier, dtype=torch.int64)
    shift = torch.as_tensor(shift, dtype=torch.int64)
    if value.numel() == 0:
        result = multiply_shift(value, multiplier, shift)
        return result.double() if as_float else result
    bound = _maxabs(value) * _maxabs(multiplier)
    low, high = int(shift.min()), int(shift.max())
    if bound < FP64_EXACT and -900 <= low and high <= 900 and bound.bit_length() + max(0, -low) < 62:
        STATS["mul_shift_f64"] += 1
        result = torch.round(value.to(torch.float64) * (multiplier.to(torch.float64) * _pow2(shift)))
        return result if as_float else result.to(torch.int64)
    if bound.bit_length() + max(0, -low) < 62 and high < 62:
        STATS["mul_shift_i64"] += 1
        product = value.to(torch.int64) * multiplier
        result = _int_round_shift(product, shift)
        return result.double() if as_float else result
    STATS["mul_shift_fallback"] += 1
    result = multiply_shift(value.to(torch.int64), multiplier, shift)
    return result.double() if as_float else result


def _int_round_shift(n, shift):
    """RNE(n / 2**shift) for int64 n with |n| < 2**62, shift < 62; left shift for negative shift."""
    n, shift = torch.broadcast_tensors(n, shift)
    positive = shift.clamp(min=1)
    half_minus_one = torch.bitwise_left_shift(torch.ones_like(positive), positive - 1) - 1
    odd = torch.bitwise_right_shift(n, positive) & 1
    rounded = torch.bitwise_right_shift(n + half_minus_one + odd, positive)
    if int(shift.min()) >= 1:
        return rounded
    left = torch.bitwise_left_shift(n, (-shift).clamp(min=0))
    return torch.where(shift >= 1, rounded, left)


def exact_round_shift(value, shift, *, as_float=False):
    """Bit-identical to ``ptq.contract.integer.round_shift``."""
    return exact_multiply_shift(value, torch.ones((), dtype=torch.int64), shift, as_float=as_float)


def exact_round_divide(numerator, denominator, *, as_float=False):
    """Bit-identical to ``ptq.contract.integer.round_divide`` (RNE of the exact rational)."""
    numerator = torch.as_tensor(numerator)
    denominator = torch.as_tensor(denominator)
    if numerator.numel() and denominator.numel():
        dmin, dmax = int(denominator.min()), int(denominator.max())
        if dmin > 0 and dmax < FP64_EXACT and _maxabs(numerator) < (1 << 51):
            # |n| < 2**51: the correctly rounded quotient cannot cross a half-integer.
            STATS["divide_f64"] += 1
            n, d = torch.broadcast_tensors(numerator.to(torch.float64), denominator.to(torch.float64))
            result = torch.round(n / d)
            return result if as_float else result.to(torch.int64)
    STATS["divide_fallback"] += 1
    result = round_divide(numerator.to(torch.int64), denominator.to(torch.int64))
    return result.double() if as_float else result


def exact_matmul(lhs, rhs):
    """Exact integer ``lhs @ rhs`` (integer-valued tensors) returned as float64.

    FP32 is used when max|lhs_row|_1 * max|rhs| <= 2**24 (every partial sum is then an exactly
    representable integer, whatever the summation order); otherwise FP64 as in the original."""
    lmax = _maxabs(lhs)
    rmax = _maxabs(rhs)
    terms = lhs.shape[-1]
    if lmax * rmax * terms <= FP32_EXACT or (
            lmax * rmax * terms < FP64_EXACT
            and int(lhs.to(torch.float64).abs().sum(-1).max()) * rmax <= FP32_EXACT):
        STATS["matmul_fp32"] += 1
        return torch.matmul(lhs.to(torch.float32), rhs.to(torch.float32)).to(torch.float64)
    if lmax * rmax * terms >= FP64_EXACT:
        raise ArithmeticError("integer matmul exceeds the exact FP64 range")
    STATS["matmul_fp64"] += 1
    return torch.matmul(lhs.to(torch.float64), rhs.to(torch.float64)).round()


class FastContractRuntime(ContractRuntime):
    """Bit-exact fast runtime. Subclass it and override ``_softmax``/``_silu``/``_rms``/``_rope``...

    Overrides may use the original integer helpers (exact but slow) or ``exact_*`` helpers here.
    ``self._apply`` is already fast. Method inputs/outputs are int64 code tensors as in the original
    (``_softmax`` may also return float64 integer-valued tensors)."""

    LINEAR_SPLIT = 64   # a = 64*hi + lo, hi in [-32, 31], lo in [0, 63] for A12

    def __init__(self, config, weights, coefficients):
        super().__init__(config, weights, coefficients)
        self._scale_cache = {}
        self._w32 = {}
        self._w2max = {}
        for name in list(self.weights):
            weight = self.weights[name]
            self._w32[name] = weight.to(torch.float32).contiguous()
            self._w2max[name] = int((weight.to(torch.int64) ** 2).sum(-1).max())
            if not self.token0 and name != "shared_embedding_lm_head.weight":
                del self.weights[name]
        self._exp_tables = {}
        self._silu_tables = {}
        self._identity = {}
        self._lut_cache = {}
        self._packed_allowed = None
        self._lm_rows = None

    # ----- coefficient helpers ---------------------------------------------------------------
    def _scale(self, name):
        """Cached (float64 M*2**-shift, max|M|, (min shift, max shift)) for a coefficient pair."""
        multiplier = self.coefficients[name+".M"]
        key = (name, id(multiplier), id(self.coefficients[name+".shift"]))
        cached = self._scale_cache.get(name)
        if cached is None or cached[0] != key:
            m, s = self._coefficient(name)
            value = (m.to(torch.float64) * _pow2(s.clamp(-900, 900)),
                     _maxabs(m), (int(s.min()), int(s.max())))
            cached = (key, value)
            self._scale_cache[name] = cached
        return cached[1]

    def _apply(self, value, coefficient, *, axis=-1, clamp=None, as_float=False):
        if coefficient.endswith(".smooth"):
            # A factory may replace coefficients after loading but before the first call.
            if coefficient not in self._identity:
                m, shift = self._coefficient(coefficient)
                self._identity[coefficient] = bool((m == 32768).all() and (shift == 15).all())
            if self._identity[coefficient]:
                result = value if clamp is None else value.clamp(*clamp)
                return result.double() if as_float else result.long()
        scale, mmax, (low, high) = self._scale(coefficient)
        bound = _maxabs(value) * mmax
        if bound < FP64_EXACT and -900 <= low and high <= 900 and bound.bit_length() + max(0, -low) < 62:
            STATS["mul_shift_f64"] += 1
            shaped, _ = self._shaped_pair((scale, scale), value, axis)
            result = torch.round(value.to(torch.float64) * shaped)
            if clamp is not None:
                result = result.clamp(*clamp)
            return result if as_float else result.to(torch.int64)
        pair = self._shaped_pair(self._coefficient(coefficient), value, axis)
        result = exact_multiply_shift(value, *pair)
        result = result.clamp(*clamp) if clamp is not None else result
        return result.double() if as_float else result

    def _lut(self, name):
        table = self.coefficients[name]
        cached = self._lut_cache.get(name)
        if cached is None or cached[0] is not table:
            cached = (table, table.to(torch.float64))
            self._lut_cache[name] = cached
        return cached[1]

    # ----- linear ----------------------------------------------------------------------------
    def _exact_linear_accumulator(self, source, weight_name):
        """Exact integer accumulator source @ W.T as float64 [.., N] (source integer-valued)."""
        weight = self._w32[weight_name]
        flat = source.reshape(-1, source.shape[-1]).to(torch.float64)
        squares = (flat * flat).sum(-1)                         # exact: < 2**53
        ok = squares.to(torch.int64) * self._w2max[weight_name] <= (FP32_EXACT * FP32_EXACT)
        if bool(ok.all()):
            STATS["linear_rows_fp32"] += flat.shape[0]
            out = F.linear(flat.to(torch.float32), weight).to(torch.float64)
            return out.reshape(*source.shape[:-1], weight.shape[0])
        out = torch.empty((flat.shape[0], weight.shape[0]), dtype=torch.float64)
        rows = ok.nonzero().flatten()
        bad = (~ok).nonzero().flatten()
        if rows.numel():
            STATS["linear_rows_fp32"] += rows.numel()
            out[rows] = F.linear(flat[rows].to(torch.float32), weight).to(torch.float64)
        part = flat[bad]
        hi = torch.floor(part / self.LINEAR_SPLIT)
        lo = part - hi * self.LINEAR_SPLIT
        wmax = 128
        terms = flat.shape[-1]
        if (_maxabs(hi) * wmax * terms <= FP32_EXACT and _maxabs(lo) * wmax * terms <= FP32_EXACT):
            STATS["linear_rows_split"] += bad.numel()
            both = F.linear(torch.cat((hi, lo)).to(torch.float32), weight).to(torch.float64)
            out[bad] = both[:bad.numel()] * self.LINEAR_SPLIT + both[bad.numel():]
        else:
            STATS["linear_rows_fp64"] += bad.numel()
            out[bad] = F.linear(part, weight.to(torch.float64)).round()
        return out.reshape(*source.shape[:-1], weight.shape[0])

    def _linear(self, name, value, token0=None):
        if token0 is not None:   # separate position-0 scales: keep the original code path
            return super()._linear(name, value, token0)
        input_bounds = (-(1 << (self.linear_input_bits-1)), (1 << (self.linear_input_bits-1))-1)
        source = self._apply(value, name+".smooth", axis=-1, clamp=input_bounds, as_float=True)
        weight_name = "shared_embedding_lm_head.weight" if name == "lm_head" else name+".weight"
        if weight_name not in self._w32:
            raise KeyError(f"artifact weight missing: {weight_name}")
        direct_cache = name.endswith(".v_proj")
        target = None if direct_cache else self._format(name+".output")
        output_dtype = (torch.int16 if not direct_cache and target.bits <= 16 else
                        torch.int32 if not direct_cache and target.bits <= 32 else torch.int64)
        bounds = (-(1 << 7), (1 << 7)-1) if direct_cache else target.bounds
        coefficient = name+(".to_v_cache" if direct_cache else ".output")
        rows = self._w32[weight_name].shape[0]
        chunk = 8192 if rows > 8192 else rows
        if chunk == rows:
            accumulator = self._exact_linear_accumulator(source, weight_name)
            return self._apply(accumulator, coefficient, axis=-1, clamp=bounds).to(output_dtype)
        output = torch.empty((*source.shape[:-1], rows), dtype=output_dtype)
        weight = self._w32[weight_name]
        scale, mmax, (low, high) = self._scale(coefficient)
        flat = source.reshape(-1, source.shape[-1])
        squares = (flat * flat).sum(-1)
        if not bool((squares.to(torch.int64) * self._w2max[weight_name] <= FP32_EXACT * FP32_EXACT).all()):
            accumulator = self._exact_linear_accumulator(source, weight_name)
            return self._apply(accumulator, coefficient, axis=-1, clamp=bounds).to(output_dtype)
        source32 = source.to(torch.float32)
        for start in range(0, rows, chunk):
            stop = min(start+chunk, rows)
            accumulator = F.linear(source32, weight[start:stop]).to(torch.float64)
            # Cauchy-Schwarz above already certifies every accumulator.
            if FP32_EXACT * mmax < FP64_EXACT and 0 <= low <= high <= 900 and scale.ndim <= 1:
                factor = scale if scale.numel() == 1 else scale[start:stop]
                codes = accumulator.mul_(factor).round_().clamp_(*bounds)
            else:
                m, s = self._coefficient(coefficient)
                if m.ndim:
                    m, s = m[start:stop], s[start:stop]
                codes = exact_multiply_shift(accumulator, m, s).clamp(*bounds)
            output[..., start:stop] = codes.to(output_dtype)
        STATS["linear_rows_fp32"] += flat.shape[0]
        return output

    def _embedding(self, ids):
        weight = self.weights["shared_embedding_lm_head.weight"]
        raw = weight[ids].to(torch.int64)
        multiplier = self.coefficients["embedding.to_residual.M"].to(torch.int64)[ids].unsqueeze(-1)
        shift = self.coefficients["embedding.to_residual.shift"].to(torch.int64)[ids].unsqueeze(-1)
        return exact_multiply_shift(raw, multiplier, shift).clamp(*self._format("model.embed_tokens.output").bounds)

    # ----- nonlinear blocks (contract algorithms, fast exact arithmetic) ------------------------
    def _rms(self, name, codes, source_format):
        aligned = self.config.get("aligned_norm_inputs", {}).get(name)
        if source_format.axis is not None:
            if aligned is None:
                raise ValueError(f"per-channel RMS input lacks scalar alignment format: {name}")
            codes = self._apply(codes, name+".align_input", clamp=(-(1 << 23), (1 << 23)-1))
            source_format = RuntimeFormat.from_json(aligned)
        output_format = self._format(name+".output")
        x = codes.reshape(-1, codes.shape[-1]).to(torch.int64)
        ft = int(self.config.get("nonlinear_contract", {}).get("rms_t_fractional_bits", 40))
        epsilon = int(self.coefficients[name+".epsilon"])
        to_t_m, to_t_s = self._coefficient(name+".to_t")
        to_t_m, to_t_s = int(to_t_m), int(to_t_s)
        square_sums = (x*x).sum(-1).tolist()
        ts = [(round_divide_scalar(total*to_t_m, 1 << to_t_s) if to_t_s >= 0 else
               (total*to_t_m) << -to_t_s) + epsilon for total in square_sums]
        ks = [(t.bit_length()-1-ft)//2 for t in ts]
        ms = [round_divide_scalar(t, 1 << (ft+2*k-16)) if ft+2*k-16 >= 0 else
              t << -(ft+2*k-16) for t, k in zip(ts, ks)]
        seed_entries = self.coefficients["rms.seed_lut"].numel()
        m = torch.tensor(ms, dtype=torch.int64).clamp(1 << 16, (4 << 16)-1)
        index = ((m-(1 << 16))*seed_entries // (3 << 16)).clamp(0, seed_entries-1)
        seed = self.coefficients["rms.seed_lut"].to(torch.int64)[index]
        a = seed*seed
        b = exact_round_shift(m*a, 28)
        u = exact_round_shift(seed*((3 << 16)-b), 17)
        gm, gs = self._coefficient(name+".gamma_output")
        shift = gs.reshape(1, -1)+14+torch.tensor(ks, dtype=torch.int64)[:, None]
        result = exact_multiply_shift(x*u[:, None], gm.to(torch.int64).reshape(1, -1), shift)
        return result.clamp(*output_format.bounds).reshape(codes.shape)

    def _rope(self, codes, positions):
        if positions.ndim == 1:
            positions = positions.unsqueeze(0)
        if positions.numel() and (int(positions.min()) < 0 or int(positions.max()) >= self.coefficients["rope.cos"].shape[0]):
            raise ValueError("position is outside the prepared RoPE table")
        cosine = self._lut("rope.cos")[positions].unsqueeze(1)
        sine = self._lut("rope.sin")[positions].unsqueeze(1)
        values = codes.to(torch.float64)
        a, b = values[..., :self.head_dim//2], values[..., self.head_dim//2:]
        bound = (1 << (int(self.config["nonlinear"]["rope"]["coefficient_bits"])-1))-1
        # |a*cos - b*sin| <= 2*max|code|*2**15 is exact in FP64 and far below 2**51.
        if _maxabs(values) >= (1 << 30):
            return ContractRuntime._rope(self, codes, positions)
        denominator = torch.tensor(float(bound), dtype=torch.float64)
        return torch.cat((torch.round((a*cosine-b*sine) / denominator),
                          torch.round((b*cosine+a*sine) / denominator)), dim=-1).to(torch.int64)

    def _softmax(self, scores, allowed, prefix):
        # For narrow scores, tabulate the exact delta -> index -> exp per head.
        # Never substitute a table for a variant's own _softmax implementation.
        fmt = self._format(prefix+".score")
        if self.softmax_direct_e8:
            # v1.2: E = T_h[d] (0 for d >= table length); the row sum S is kept for the E8 step.
            if prefix not in self._exp_tables:
                table = self.coefficients[softmax_contract.table_name(prefix)].to(torch.float64)
                padded = torch.zeros((self.query_heads, max(1 << fmt.bits, table.shape[-1])), dtype=torch.float64)
                padded[:, :table.shape[-1]] = table
                self._exp_tables[prefix] = padded
            top = scores.masked_fill(~allowed, fmt.bounds[0]).amax(-1, keepdim=True)
            delta = (top-scores).clamp_min_(0).long()
            heads = torch.arange(self.query_heads).view(1, -1, 1, 1)
            exp = self._exp_tables[prefix][heads, delta].masked_fill_(~allowed, 0)
            denominator = exp.sum(-1, keepdim=True)
            if not torch.all(denominator >= softmax_contract.EXP_MAX):
                raise ArithmeticError("softmax denominator invariant")
            self._softmax_denominator = denominator
            return exp
        if fmt.bits <= 8:
            if prefix not in self._exp_tables:
                delta = torch.arange(1 << fmt.bits).view(1, 1, 1, -1).expand(1, self.query_heads, 1, -1)
                index = self._apply(delta, prefix+".score_to_index", axis=1,
                                    clamp=(0, self.softmax["entries"]-1))
                self._exp_tables[prefix] = self._lut("softmax.exp_lut")[index].reshape(self.query_heads, -1)
            top = scores.masked_fill(~allowed, fmt.bounds[0]).amax(-1, keepdim=True)
            delta = (top - scores).clamp_min_(0)
            heads = torch.arange(self.query_heads).view(1, -1, 1, 1)
            exp = self._exp_tables[prefix][heads, delta].masked_fill_(~allowed, 0)
            denominator = exp.sum(-1, keepdim=True)
            if not torch.all(denominator >= 255):
                raise ArithmeticError("IndexSoftmax denominator invariant")
            bits = int(self.softmax["probability_bits"])
            # Uint8 exponentials times P12 are below 2**20. Use the generic guard for wider tables.
            if bits <= 16 and self.coefficients["softmax.exp_lut"].dtype == torch.uint8:
                return exp.mul_((1 << bits)-1).div_(denominator).round_()
            return exact_round_divide(exp*((1 << bits)-1), denominator, as_float=True)
        values = scores.to(torch.float64)
        maximum = values.masked_fill(~allowed, float("-inf")).amax(-1, keepdim=True)
        difference = maximum-values
        difference = torch.where(allowed, difference, torch.zeros((), dtype=torch.float64))
        indices = self._apply(difference, prefix+".score_to_index", axis=1, as_float=True).clamp(0, self.softmax["entries"]-1)
        exponential = self._lut("softmax.exp_lut")[indices.to(torch.int64)].masked_fill(~allowed, 0)
        denominator = exponential.sum(-1, keepdim=True)
        if not torch.all(denominator >= 255):
            raise ArithmeticError("IndexSoftmax denominator invariant")
        bits = int(self.softmax["probability_bits"])
        return exact_round_divide(exponential*((1 << bits)-1), denominator, as_float=True)

    def _silu(self, index, codes):
        fmt = self._format(f"model.layers.{index}.mlp.gate_proj.output")
        if fmt.bits > 12:
            return self._silu_pwl(index, codes)
        lo, hi = fmt.bounds
        if index not in self._silu_tables:
            self._silu_tables[index] = self._silu_pwl(index, torch.arange(lo, hi+1))
        return self._silu_tables[index][codes.long()-lo]

    def _silu_pwl(self, index, codes):
        prefix = f"model.layers.{index}.mlp"
        key = prefix+".pwl."
        codes = codes.to(torch.int64)
        breakpoints = self.coefficients[key+"breakpoints"].to(torch.int64)
        segment = torch.bucketize(codes.contiguous(), breakpoints[1:-1], right=True)
        slope = self._lut(key+"slopes")[segment]
        intercept = self._lut(key+"intercepts")[segment]
        shifts = self.coefficients[key+"shifts"].to(torch.int64)[segment]
        values = codes.to(torch.float64)
        linear = values*slope+intercept
        if _maxabs(values) * _maxabs(self.coefficients[key+"slopes"]) + _maxabs(self.coefficients[key+"intercepts"]) < FP64_EXACT:
            middle = exact_round_shift(linear, shifts, as_float=True)
        else:
            middle = round_shift(codes*slope.to(torch.int64)+intercept.to(torch.int64), shifts).double()
        positive = self._apply(codes, prefix+".pwl.positive", as_float=True)
        output = torch.where(codes < breakpoints[0], torch.zeros((), dtype=torch.float64),
                             torch.where(codes >= breakpoints[-1], positive, middle))
        return output.clamp(*self._format(prefix+".silu_output").bounds).to(torch.int64)

    def _residual(self, index, kind, left, right):
        name = f"model.layers.{index}.residual_after_{kind}"
        fmt = self._format(name)
        lhs = self._apply(left, name+".left_to_guard", clamp=None, as_float=True)
        rhs = self._apply(right, name+".right_to_guard", clamp=None, as_float=True)
        total = lhs+rhs   # exact: both < 2**52 by the _apply bound
        if _maxabs(total) >= FP64_EXACT:
            return ContractRuntime._residual(self, index, kind, left, right)
        return exact_round_shift(total, 20, as_float=True).clamp(*fmt.bounds).to(torch.int64)

    def _product(self, index, activated, up):
        prefix = f"model.layers.{index}.mlp"
        product = exact_multiply_shift(activated.to(torch.int64)*up.to(torch.int64), *self._coefficient(prefix+".product"))
        return product.clamp(*self._format(prefix+".gate_product").bounds)

    # ----- attention ---------------------------------------------------------------------------
    def _attention(self, index, hidden, positions, past, use_cache, attention_mask):
        prefix = f"model.layers.{index}.self_attn"
        batch, seq, _ = hidden.shape
        token0 = self._token0_rows(positions)
        q = self._linear(prefix+".q_proj", hidden, token0)
        k = self._linear(prefix+".k_proj", hidden, token0)
        v = self._linear(prefix+".v_proj", hidden, token0)
        q = q.view(batch, seq, self.query_heads, self.head_dim).transpose(1, 2)
        k = k.view(batch, seq, self.kv_heads, self.head_dim).transpose(1, 2)
        q = self._rope(q, positions)
        k = self._rope(k, positions)
        q = self._apply(q, prefix+".q_rope_to_qk", axis=1, clamp=self._format(prefix+".query_post_rope").bounds)
        k = self._apply(k, prefix+".k_rope_to_cache", axis=1, clamp=(-(1 << 7), (1 << 7)-1))
        v = v.view(batch, seq, self.kv_heads, self.head_dim).transpose(1, 2)
        if past is not None:
            k, v = past.update(k, v, index)
        key_length = k.shape[-2]
        allowed = self._allowed(positions, batch, seq, key_length, attention_mask)
        # Each query still sees its complete causal prefix, in the original key order.
        # Tree masks use non-contiguous positions. Keep their full key extent.
        tile = 128 if self._packed_allowed is None else seq
        chunks = []
        for start in range(0, seq, tile):
            end = min(start+tile, seq)
            length = key_length-seq+end if self._packed_allowed is None else key_length
            rows = end-start
            grouped_q = q[:, :, start:end].reshape(batch, self.kv_heads, self.groups*rows, self.head_dim)
            dot = exact_matmul(grouped_q, k[:, :, :length].transpose(-2, -1))
            dot = dot.reshape(batch, self.query_heads, rows, length)
            score = self._apply(dot, prefix+".qk_to_score", axis=1, clamp=self._format(prefix+".score").bounds)
            self._softmax_denominator = None
            probabilities = self._softmax(score, allowed[..., start:end, :length], prefix)
            grouped_p = probabilities.reshape(batch, self.kv_heads, self.groups*rows, length)
            pv = exact_matmul(grouped_p, v[:, :, :length]).reshape(batch, self.query_heads, rows, self.head_dim)
            if self.softmax_direct_e8:
                pv = self._e8_normalize(pv, self._softmax_denominator)
            # A variant may use per-row statistics from its immediately preceding softmax.
            chunks.append(self._apply(pv, prefix+".pv_to_context", axis=1,
                                      clamp=self._format(prefix+".context").bounds))
        pv = chunks[0] if len(chunks) == 1 else torch.cat(chunks, dim=2)
        context = pv.transpose(1, 2).contiguous().reshape(batch, seq, self.hidden_size)
        return self._linear(prefix+".o_proj", context, token0)

    def _e8_normalize(self, accumulator, denominator):
        """U = RNE(A*R/2^k), R = RNE(4095*2^k/S): exact in FP64 since |A*R| < 2**41."""
        if denominator is None:
            raise RuntimeError("E8 normalization needs the row sums of this call's _softmax")
        shift = softmax_contract.floor_log2(denominator.to(torch.int64))+int(self.softmax["ratio_shift_offset"])
        numerator = ((1 << int(self.softmax["probability_bits"]))-1)*torch.pow(2., shift.to(torch.float64))
        ratio = exact_round_divide(numerator, denominator, as_float=True)
        if _maxabs(accumulator)*_maxabs(ratio) >= FP64_EXACT:
            return softmax_contract.e8_normalize(accumulator.to(torch.int64), denominator.to(torch.int64),
                                                 self.softmax["probability_bits"],
                                                 self.softmax["ratio_shift_offset"]).to(torch.float64)
        return torch.round(accumulator*(ratio*_pow2(shift)))

    def _allowed(self, positions, batch, seq, key_length, attention_mask):
        if self._packed_allowed is not None:
            return self._packed_allowed.reshape(batch, 1, seq, key_length)
        qpositions = positions
        if qpositions.ndim == 1:
            qpositions = qpositions.unsqueeze(0).expand(batch, -1)
        key_positions = torch.arange(key_length, dtype=torch.int64)
        allowed = key_positions.reshape(1, 1, 1, -1) <= qpositions.reshape(batch, 1, seq, 1)
        if attention_mask is not None:
            mask = torch.as_tensor(attention_mask)
            if mask.ndim == 2:
                allowed &= mask[:, None, None, :key_length].bool()
        return allowed

    # ----- forward -----------------------------------------------------------------------------
    def _decoder(self, ids, positions, past_key_values, use_cache, attention_mask, token0):
        hidden = self._embedding(ids)
        for index in range(self.layer_count):
            residual = hidden
            source = self._format("model.embed_tokens.output" if index == 0 else f"model.layers.{index-1}.residual_after_ffn")
            normalized = self._rms(f"model.layers.{index}.input_layernorm", residual, source)
            attention = self._attention(index, normalized, positions, past_key_values, use_cache, attention_mask)
            hidden = self._residual(index, "attention", residual, attention)
            residual = hidden
            normalized = self._rms(f"model.layers.{index}.post_attention_layernorm", residual,
                                   self._format(f"model.layers.{index}.residual_after_attention"))
            prefix = f"model.layers.{index}.mlp"
            gate = self._linear(prefix+".gate_proj", normalized, token0)
            up = self._linear(prefix+".up_proj", normalized, token0)
            activated = self._silu(index, gate)
            product = self._product(index, activated, up)
            down = self._linear(prefix+".down_proj", product, token0)
            hidden = self._residual(index, "ffn", residual, down)
        return hidden

    def _head(self, hidden, token0, rows=None):
        final_source = self._format(f"model.layers.{self.layer_count-1}.residual_after_ffn")
        if rows is not None:
            hidden = hidden.index_select(1, rows)
            token0 = None if token0 is None else token0.index_select(0, rows)
            token0 = token0 if token0 is not None and bool(token0.any()) else None
        normalized = self._rms("model.norm", hidden, final_source)
        logits = self._linear("lm_head", normalized, token0)
        logits_format = self._format("lm_head.output")
        scale = torch.as_tensor(logits_format.scale, dtype=torch.float64)
        if scale.ndim:
            shape = [1] * logits.ndim
            shape[logits_format.axis] = scale.numel()
            scale = scale.reshape(shape)
        return (logits.to(torch.float64)*scale).to(torch.float32), logits

    def _forward(self, input_ids, attention_mask=None, position_ids=None,
                 cache_position=None, past_key_values=None, use_cache=False,
                 logits_to_keep=0):
        ids = torch.as_tensor(input_ids, dtype=torch.long)
        if ids.ndim == 1:
            ids = ids.unsqueeze(0)
        if ids.ndim != 2 or ids.numel() == 0:
            raise ValueError("input_ids must have shape [batch, sequence]")
        batch, seq = ids.shape
        if batch != 1:
            raise ValueError("the prepared model contract supports batch size 1")
        if past_key_values is not None and not isinstance(past_key_values, ArtifactCache):
            raise TypeError("past_key_values must be an ArtifactCache")
        if use_cache and past_key_values is None:
            past_key_values = ArtifactCache(self.layer_count)
        past_length = 0 if past_key_values is None else past_key_values.get_seq_length(0)
        if cache_position is not None:
            positions = torch.as_tensor(cache_position, dtype=torch.int64).reshape(-1)
        elif position_ids is not None:
            positions = torch.as_tensor(position_ids, dtype=torch.int64)
            if positions.ndim == 2:
                positions = positions[0]
        else:
            positions = torch.arange(past_length, past_length+seq, dtype=torch.int64)
        if positions.numel() != seq:
            raise ValueError("position count must equal input sequence length")
        if not torch.equal(positions.cpu(), torch.arange(past_length, past_length+seq, dtype=torch.int64)):
            raise ValueError("positions must be contiguous after the cached prefix")
        if past_length + seq > 512:
            raise ValueError("the prepared RoPE/cache contract is limited to 512 tokens")
        token0 = self._token0_rows(positions)
        hidden = self._decoder(ids, positions, past_key_values, use_cache, attention_mask, token0)
        rows = self._lm_rows
        float_logits, logits = self._head(hidden, token0, rows)
        if rows is None:
            if isinstance(logits_to_keep, int) and logits_to_keep > 0:
                float_logits = float_logits[:, -logits_to_keep:]
                logits = logits[:, -logits_to_keep:]
            elif isinstance(logits_to_keep, torch.Tensor):
                float_logits = float_logits.index_select(1, logits_to_keep.to(torch.long))
                logits = logits.index_select(1, logits_to_keep.to(torch.long))
            elif not isinstance(logits_to_keep, int) or logits_to_keep < 0:
                raise ValueError("logits_to_keep must be a nonnegative integer or position tensor")
        return SimpleNamespace(logits=float_logits, logit_codes=logits,
                               past_key_values=past_key_values if use_cache else None)

    # ----- extra entry points ------------------------------------------------------------------
    @torch.inference_mode()
    def forward_rows(self, ids, rows=None):
        """Full (no-cache) forward of one sequence; LM head only on ``rows`` (all rows if None).

        Returns (float32 logits [R, V], logit codes [R, V])."""
        self._lm_rows = None if rows is None else torch.as_tensor(rows, dtype=torch.long)
        try:
            out = self(input_ids=torch.tensor([ids], dtype=torch.long),
                       attention_mask=torch.ones((1, len(ids)), dtype=torch.long), use_cache=False)
        finally:
            self._lm_rows = None
        return out.logits[0], out.logit_codes[0]

    @torch.inference_mode()
    def packed_batch(self, packs):
        """Pad independent PIQA trees and compute just the answer rows, in input order."""
        if self.token0:
            raise ValueError("token-zero scales require the single-tree path")
        size = max(len(p[0]) for p in packs)
        ids = torch.zeros((len(packs), size), dtype=torch.long)
        positions = torch.zeros_like(ids)
        allowed = torch.zeros((len(packs), size, size), dtype=torch.bool)
        allowed[:, :, 0] = True  # valid denominator for unused padding queries
        rows = []
        for i, (tokens, pos, mask, chosen, _) in enumerate(packs):
            n = len(tokens)
            ids[i, :n] = torch.tensor(tokens)
            positions[i, :n] = torch.tensor(pos)
            allowed[i, :n, :n] = mask
            rows.extend(i*size+j for j in chosen)
        self._packed_allowed = allowed
        try:
            hidden = self._decoder(ids, positions, None, False, None, None)
        finally:
            self._packed_allowed = None
        logits, codes = self._head(hidden.reshape(1, -1, self.hidden_size), None, torch.tensor(rows))
        return logits[0], codes[0]

    @torch.inference_mode()
    def decode_batch(self, ids, prefill):
        """Stream one prompt at a time, then batch only the independent one-token calls.

        Yields (first position, logits, codes) for each prompt followed by the decode
        steps. Keeping separate immutable snapshots lets us check every prefix.
        """
        length = ids.shape[1]
        if not 0 < prefill < length <= 512:
            raise ValueError("invalid cache lengths")
        seeds = []
        for row in ids:
            seed = self.new_cache()
            output = self(input_ids=row[None, :prefill], past_key_values=seed, use_cache=True)
            seeds.append(seed)
            yield 0, output.logits, output.logit_codes
            del output
        past = self.new_cache()
        for layer in range(self.layer_count):
            past.update(torch.cat([s.keys[layer] for s in seeds]),
                        torch.cat([s.values[layer] for s in seeds]), layer)
        for pos in range(prefill, length):
            hidden = self._decoder(ids[:, pos:pos+1], torch.tensor([pos]), past, True, None, None)
            yield pos, *self._head(hidden, None)
        for i, seed in enumerate(seeds):
            for old, new in ((seed.keys, past.keys), (seed.values, past.values)):
                if any(not torch.equal(x[0], y[i, :, :prefill]) for x, y in zip(old, new)):
                    raise AssertionError("artifact KV cache prefix changed during decode")

    @torch.inference_mode()
    def packed_forward(self, ids, positions, allowed, rows):
        """One no-cache forward over a packed token list with explicit positions and a [T, T]
        boolean attention mask; LM head only on ``rows``. Exact iff the runtime's attention result
        for a query depends only on its allowed key set (and key order), as in v1.1 and v1.2."""
        ids = torch.as_tensor(ids, dtype=torch.long).reshape(1, -1)
        positions = torch.as_tensor(positions, dtype=torch.int64).reshape(-1)
        if int(positions.max()) >= 512:
            raise ValueError("the prepared RoPE/cache contract is limited to 512 tokens")
        token0 = self._token0_rows(positions)
        self._packed_allowed = torch.as_tensor(allowed, dtype=torch.bool)
        try:
            hidden = self._decoder(ids, positions, None, False, None, token0)
            float_logits, logits = self._head(hidden, token0, torch.as_tensor(rows, dtype=torch.long))
        finally:
            self._packed_allowed = None
        return float_logits[0], logits[0]


def load_fast_contract(config_path):
    return FastContractRuntime.from_config(Path(config_path))
