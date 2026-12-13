"""Softmax variants for the I/D comparison: exp table I (v1.1) or D (direct), normalization P12 or E8.

I : E_h[d] = exp_lut[clip(requant(d, score_to_index_h), 0, N-1)]   (contract v1.1 §8.2)
D : E_h[d] = RNE(255*exp(-delta_score_h*d))                       (direct table)
P12: probabilities RNE(4095*E/S) before PV                        (contract v1.1 §8.3)
E8 : A = sum E*V, then U = RNE(A*R/2^k), R = RNE(4095*2^k/S), k = floor(log2 S)+5,
     followed by the unchanged pv_to_context requant (attention_softmax_rope.md, E8 page).

Tables cover every score code d in [0, 2^bits) for any score width, so the same code serves the
v1 factor-screen artifacts (score S8/S12/S16) and the v1.1 artifact. Only the table content and the
normalization differ between variants; masking, max and sums follow the runtime.
"""
import torch

from ptq.contract.fast_runtime import FastContractRuntime, exact_round_divide


class SoftmaxVariant(FastContractRuntime):
    table_kind = "I"      # "I" or "D"
    normalize = "P12"     # "P12" or "E8"

    def _exp_table(self, prefix):
        table = self._exp_tables.get(prefix)
        if table is not None:
            return table
        fmt = self._format(prefix+".score")
        heads = self.query_heads
        delta = torch.arange(1 << fmt.bits, dtype=torch.int64)
        if self.table_kind == "I":
            entries = int(self.softmax["entries"])
            index = self._apply(delta.view(1, 1, 1, -1).expand(1, heads, 1, -1), prefix+".score_to_index",
                                axis=1, clamp=(0, entries-1))
            table = self._lut("softmax.exp_lut")[index].reshape(heads, -1)
        elif self.table_kind == "D":
            scale = torch.as_tensor(self.config["formats"][prefix+".score"]["scale"], dtype=torch.float64)
            scale = scale.reshape(-1, 1).expand(heads, 1) if scale.numel() > 1 else scale.view(1, 1).expand(heads, 1)
            table = torch.round(255*torch.exp(-scale*delta.to(torch.float64)))  # torch.round = RNE
        else:
            raise ValueError(self.table_kind)
        if table.shape != (heads, 1 << fmt.bits) or table[:, 0].ne(255).any():
            raise ArithmeticError("exp table must give 255 at d=0 for every head")
        self._exp_tables[prefix] = table
        return table

    def _softmax(self, scores, allowed, prefix):
        table = self._exp_table(prefix)
        fmt = self._format(prefix+".score")
        top = scores.masked_fill(~allowed, fmt.bounds[0]).amax(-1, keepdim=True)
        delta = (top-scores).clamp_min_(0).long()
        heads = torch.arange(self.query_heads).view(1, -1, 1, 1)
        exp = table[heads, delta].masked_fill_(~allowed, 0)
        denominator = exp.sum(-1, keepdim=True)
        if not torch.all(denominator >= 255) or not torch.all(denominator <= 512*255):
            raise ArithmeticError("softmax denominator invariant")
        if self.normalize == "P12":
            self.gain = None
            return exact_round_divide(exp*4095, denominator, as_float=True)
        power = torch.pow(2., torch.floor(torch.log2(denominator))+5)
        ratio = torch.round(4095*power/denominator)
        if ratio.max() >= 1 << 17:
            raise ArithmeticError("R must fit U17")
        self.gain = ratio/power
        return exp

    def _apply(self, value, coefficient, **kwargs):
        if self.normalize == "E8" and coefficient.endswith(".pv_to_context"):
            # |A*R| < 2**41 and 2**k is a power of two, so value*gain is exact before RNE.
            value = torch.round(value.to(torch.float64)*self.gain)
        return super()._apply(value, coefficient, **kwargs)


class SoftmaxIP12(SoftmaxVariant):
    table_kind, normalize = "I", "P12"


class SoftmaxIE8(SoftmaxVariant):
    table_kind, normalize = "I", "E8"


class SoftmaxDP12(SoftmaxVariant):
    table_kind, normalize = "D", "P12"


class SoftmaxDE8(SoftmaxVariant):
    table_kind, normalize = "D", "E8"


def i_p12(path):
    return SoftmaxIP12.from_config(path)


def i_e8(path):
    return SoftmaxIE8.from_config(path)


def d_p12(path):
    return SoftmaxDP12.from_config(path)


def d_e8(path):
    return SoftmaxDE8.from_config(path)
