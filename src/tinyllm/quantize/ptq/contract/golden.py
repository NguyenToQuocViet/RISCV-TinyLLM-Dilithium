"""Integer block references for contract v2.0 (RMSNorm and FFN unchanged since v1.3). Keys of the results are the observed config.formats boundaries."""
import torch

from ptq.contract.integer import multiply_shift, round_divide_scalar
from ptq.contract.rms_silu import NODES, silu_name


def rmsnorm(name, codes, coefficients):
    """One or more vectors of embedding/residual codes, before the receiving Linear."""
    x = codes.to(torch.int64)
    mt = int(coefficients[name+".to_t.M"])
    st = int(coefficients[name+".to_t.shift"])
    epsilon = int(coefficients[name+".epsilon"])
    nodes = coefficients[NODES].tolist()
    # Python integers cover U64 Q*Mt and U70 t, including the left shift.
    factors, exponents = [], []
    for total in (x*x).sum(-1).reshape(-1).tolist():
        t = round_divide_scalar((total*mt) << max(-st, 0), 1 << max(st, 0)) + epsilon
        k = (t.bit_length()-41)//2
        m = min(262143, max(65536, round_divide_scalar(t, 1 << (24+2*k))))
        h, f = divmod(m-65536, 1024)
        numerator = (nodes[h] << 10) - (nodes[h]-nodes[h+1])*f
        factors.append(round_divide_scalar(numerator, 1024))
        exponents.append(k)
    shape = (*x.shape[:-1], 1)
    value = x * torch.tensor(factors, dtype=torch.int64).reshape(shape)
    shift = coefficients[name+".gamma_output.shift"].long() + 14 + torch.tensor(exponents).reshape(shape)
    out = multiply_shift(value, coefficients[name+".gamma_output.M"], shift)
    return {name+".output": out.clamp(-2048, 2047)}


def ffn_product(layer, gate, up, coefficients):
    """Inputs are the individually requantized and saturated S12 projections."""
    prefix = f"model.layers.{layer}.mlp."
    activated = coefficients[silu_name(layer)][gate.long()+2048].long()
    value = multiply_shift(activated*up.long(), coefficients[prefix+"product.M"],
                           coefficients[prefix+"product.shift"])
    return {prefix+"silu_output": activated, prefix+"gate_product": value.clamp(-2048, 2047)}
