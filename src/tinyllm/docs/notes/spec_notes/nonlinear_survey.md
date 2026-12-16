# Literature survey: nonlinear operators for an integer (W8A12KV8) SmolLM2-135M accelerator on OS-G DSP48E2 array

Session: literature survey. Version 1 written 2026-12-11 ~16:50 UTC (refined later, see "Revision log" at the end).
Scope: Softmax, RMSNorm, SiLU/SwiGLU, RoPE, cross-cutting unified units and FPGA resource reports. Prioritises LLM / FPGA / integer works 2019-2026.
Nothing here edits the spec; everything is a proposal. Numbers are quoted with their conditions; my own estimates are marked **(est.)**.

## 0. How to read this

Baseline (contract v1.1, from [numerical contract §§6–9](../../design/numerical_contract.md) and the brief): RMSNorm = sum x^2 -> LOD + seed LUT64 + 1 Newton, gamma folded per feature; RoPE = ROM 512 x 32 (C,S 16-bit);
softmax = max-subtract, exp LUT32 (c=8, E u8, no interpolation), S u17, **per-element divide to P12**, then PV; SiLU = non-uniform PWL 32 segments, T=8; residual guard 20 bits.
Drain rules (part 06 6.7): accept rate Q/K RoPE 1/9, QK 1 entry/cycle, O/down 1/9 and 1/24, gate/up 1/9, argmax 1/9.

Evidence tags used in tables
- **[full]** I read the paper text (PDF) this session and the quoted numbers come from it.
- **[abs]** only abstract/metadata read; numbers are from the abstract.
- **[exist]** existence and title/venue verified (alphaXiv/OpenAlex) but content not re-read; I only state widely-known technique facts, no numbers.
- **[inf]** engineering inference by me, not claimed by any paper.

Caveats that apply to every row
1. Most hardware numbers are ASIC (7/16/28 nm um^2, mW), not FPGA LUT/DSP/BRAM. They rank ideas, they do not transfer to VU9P resource counts. FPGA-native numbers are collected in 6.2.
2. Most accuracy numbers are BERT/ViT/GLUE, or LLMs 1B-70B with FP16 matmuls. None is a W8A12KV8 135M model, whose margins vs the +5% PPL gate are ~0 (brief). Treat accuracy columns as "direction", not "prediction".
3. Several 2026 preprints (ids 26xx.*) are un-reviewed and unreproduced.

---------------------------------------------------------------------------------------------------

## 1. Softmax

### 1.1 Exponential (integer / LUT / shift-add)

| Method | Paper (verified id) | Key idea | Accuracy evidence (conditions) | HW cost reported | Applicability to our design / verdict |
|---|---|---|---|---|---|
| Integer polynomial exp (range reduction by ln2 + 2nd-order poly) | I-BERT, Kim et al., ICML 2021, arXiv 2101.01321 [abs+known] | exp(x)=2^-z * poly(p), p in (-ln2,0]; also integer GELU/LayerNorm (Newton sqrt) | Abstract: RoBERTa-Base/Large GLUE matches or slightly exceeds FP; no numbers in abstract | Abstract: 2.4-4.0x INT8 vs FP32 speedup on T4 GPU (preliminary) | Needs multipliers + 32-bit intermediates (SOLE paper criticises 32-bit buffering). Baseline LUT32 is cheaper. **Skip** (reference only) |
| Shift-based exp "Shiftmax" | I-ViT, Li & Gu, ICCV 2023, arXiv 2207.01405 [abs] | exp via integer shifts and adds | Abstract: INT8 comparable (or slightly higher) to FP on ViTs (QAT) | Abstract: 3.72-4.11x speedup over FP on GPU integer units (TVM) | Vision, QAT-calibrated; no LLM evidence. Same shift trick as SOLE Log2Exp. **Skip** |
| Integer-only softmax with clip + shift (DI-ClippedSoftmax, DI-Exp) | I-LLM, Hu et al., arXiv 2405.17849 [abs] | fully integer LLM PTQ with dynamic-integer scales; softmax/norm via shifts | Abstract: W4A4 "negligible" loss vs FP, LLM PTQ (needs block reconstruction FSBR) | not an HW paper | Shows clipped integer softmax works on LLMs, but needs per-token dynamic integer scales we do not have. **Reference** |
| **32-entry UINT8 exp LUT + integer clip (IndexSoftmax)** = our baseline's family | IntAttention, Zhong et al., MLSys 2026, arXiv 2511.21513 [full] | max-subtract, clip distance at c_int, idx = round(d*(2^b-1)/c_int), LUT of 2^b u8 entries, rowsum, **per-element** normalise to UINT8 | Llama-3.2-1B WikiText PPL FP16 12.663, INT8 quant-only 13.701, IntAttention 13.070; OPT-1.3B 16.413/18.323/16.802; Qwen3-1.7B 23.013/32.945/27.751 (QK^T, PV INT8 dynamic per-tensor, so the gap includes QKV quantisation, authors say remaining gap is mostly Q/K/V quant). Sweep: plateau for b>=4, c in [5.5,7.7]; chosen (b,c)=(5,6.6). Long-ctx (Llama-3.2-1B, PPL FP16 vs IndexSoftmax): C4 29.935 vs 30.015 (+0.3%), OpenWebText-10k 11.502 vs 12.091 (+5.1%), RedPajama 26.756 vs 27.043 (+1.1%); 8K-token stress test: no NaN/Inf | CPU only (Armv8): up to 3.7x vs FP16, 61% energy; 58-65% of INT8-attention latency was dequant+softmax+requant, falls to 14-22% | Independent confirmation that LUT32 + c~6.6 is on the accuracy plateau (our c=8 is slightly wider). UINT8 P beat INT8 P (cos-sim 0.99908 vs 0.99661). **Baseline is already near best known; the lever is the normalisation step, see 1.3** |
| Exponent-aware clipping to 2-3 bit LUT | EXAQ, Shkolnik et al., arXiv 2410.03185 [abs] | analytical optimal clip, 2-4 bit exp quant | Abstract: 2-bit matches baseline on PIQA with LLaMA1-30B. But IntAttention Table 7 (Llama-3.2-1B): EXAQ INT3 C4 PPL 32.413 vs FP16 29.935, INT2 39.578 | Abstract: ~4x faster accumulation phase, 36.9% faster full softmax (GPU) | Small models are much more sensitive than 30B. **Do not go below 8-bit E / 32 entries** |
| Base-2 exp (4-seg LPW for frac, shift for int) | Softermax, Stevens et al., DAC 2021, arXiv 2103.09301 [full] | e^x -> 2^x (log2e folded in scale), int part = shift, frac in [0,1) = 4-segment linear piecewise; Q(6,2) in, Q(1,15) unnormed, Q(1,7) out | BERT-Base/Large SQuAD+GLUE avg +0.9/+0.7 vs 8-bit baseline, worst drop <0.5%, **with Softermax-aware fine-tuning** | TSMC 7nm: Unnormed unit 0.25x area / 0.10x energy vs DesignWare 16-bit FP; in a MAGNet PE: 0.90x area (text: 1.11x more area-efficient) and 2.35x better energy | log2e can be folded into our per-head score requant coefficient at zero HW cost **[inf]**, then exp2 = shift + small frac LUT and range is no longer limited by the table clip. Fine-tuning not available to us, but with an integer-aligned grid the error is only the frac table. **Candidate (see Top ideas 5)** |
| Mult-free, LUT-free Log2Exp | SOLE E2Softmax, Wang et al., arXiv 2510.17189 [full] | Log2Exp(x) = -round(x*1.4375) via x + x>>1 - x>>4; exp output stored as 4-bit log2 value | DeiT/Swin ImageNet: FP32 -> FP32+SOLE <=0.9% drop (e.g. Swin-T 81.38 -> 80.58), INT8 +SOLE <=0.8%; BERT-Base GLUE/SQuAD within ~1 pt (SQuAD INT8 87.16 -> 86.45). **No LLM / perplexity evidence** | 28 nm: 2.82x area-eff, 3.04x energy-eff vs Softermax (their re-impl.); 4-bit intermediate buffer vs 16-bit | Log-domain 4-bit E loses info for long rows (512-8192 keys); no LLM data; 4-bit buffers do not matter for us (score buffer is S8 either way). **Skip for exp** |
| Two-LUT exp (coarse 7 + residual 8 entries, radix 8) | Hardware-efficient Softmax/LN with guaranteed normalisation, Choi, Kim, Kim (Hanyang), arXiv 2604.23647 [full] | exp = LUT_coarse[frac] * LUT_resid[rem] | GPT-Neo-1.3B WikiText PPL 13.72 -> 13.74 (+0.09%), BERT GLUE +0.07% avg, SQuAD F1 -0.01% | Samsung 28 nm, 250 MHz: 942 um^2 softmax unit (INT8), latency N cycles; vs 2492-10081 um^2 for other designs | Two tiny LUTs replace one big one: product of two tables gives a wide range with ~15 entries. Gives an alternative to LUT32+clip if wider dynamic range is wanted. **Reference / low priority** |
| PWL exp (shared with other functions) | MIVE 2606.17781, NLI 2602.02988, EMLUT 2612.04439, 2611.40175 | see 5.1 | see 5.1 | see 5.1 | see 5.1 |
| Schraudolph-style bf16 exp | VEXP (ETH Zurich / U. Bologna), arXiv 2504.11227 [abs] | FP exponent-bit trick + correction, as RISC-V FPU extension | Abstract: "negligible" loss GPT-2/GPT-3/ViT, no numbers | Abstract: ~1% area, softmax 162.7x lower latency, 74.3x energy vs baseline cluster | FP format, not integer; relevant to the RISC-V side only. **Skip** |
| Exp-free surrogate (clipped linear, head-calibrated) | HCCS, Danopoulos et al. (CERN), arXiv 2604.02292 [abs+partial] | bounded monotone clipped-linear mapping of max-centred logits, per-head calibration offline | Abstract: competitive task accuracy on small/heavily quantised MHA **after quantisation-aware retraining** | Versal AIE int8 MAC mapping | Needs retraining. **Skip** |
| Learned constant softmax | ConSmax, Liu et al., arXiv 2402.10930 [full] | softmax(s)=exp(s-beta)/gamma with learned per-head beta,gamma: no max, no sum; bitwidth-split LUT (2 x 16 entries) | GPT-2 (6 layers, 384 emb) WikiText103 trained from scratch: +2.3% PPL early, <0.9% degradation after 10K iters; **requires (re)training** and output is not normalised | 16 nm: 0.0008 mm^2, 0.2 mW, 1.25 GHz; 2.75x area / 3.35x power better than Softermax counterpart | Needs training of beta/gamma per head; not a PTQ option for a pretrained SmolLM2. Also dangerous on out-of-distribution inputs (fixed beta replaces the max). **Reject; flag only as an upper bound of PPA gain** |

### 1.2 Online / streaming / deferred normalisation

| Method | Paper | Key idea | Accuracy evidence | HW cost reported | Applicability / verdict |
|---|---|---|---|---|---|
| Online normaliser | Milakov & Gimelshein, NVIDIA, arXiv 1805.02867 [abs] | running max m and sum d with d <- d*e^(m_old-m_new) + e^(x-m_new); single pass | exact algorithm | fewer memory accesses (GPU) | The principle behind everything below. Exact |
| **Integer-max online softmax with shift renormalisation** | Softermax 2103.09301 [full] | base-2 + IntMax (ceil) so old-max minus new-max is an integer: renormalise the running sum with a **shifter**; Unnormed unit in the PE post-processing, Normalization unit (LPW reciprocal + integer multiplier) shared between PEs and global buffer | see 1.1 | see 1.1 | **Direct template for a drain-side unit**: "Unnormed Softmax unit integrated in the post-processing vector unit per PE" = our QK drain. Evidence it removes the separate max pass; cost: base-2 + integer max |
| Online + 4-bit log E, local/global max | SOLE 2510.17189 [full] | two stages with ping-pong buffers; stage 1 keeps local max, stores Log2Exp output + correction; stage 2 corrects by Log2Exp(m_i - m_L) | see 1.1 | see 1.1 | Same structure as Softermax, confirms tile-granular max + stored correction. Using tile (64-key) granularity of local max means one shift value per tile instead of per element **[inf]** |
| Block-wise online softmax with deferred 1/l | FlashAttention, Dao et al., NeurIPS 2022, arXiv 2205.14135 (OpenAlex verifies title/venue, DOI 10.52202/068431-1189) [exist]; FlashAttention-2, arXiv 2307.08691 [exist] | tiling with running (m,l); FA-2 keeps output un-normalised and divides by l **once at the end** | exact | GPU | Gives the **deferred normalisation** result: out = (sum E*V) * (1/S). No per-element division |
| Unified max, no sync | FlashDecoding++, Hong et al., arXiv 2311.01282 [abs via search] | use a shared max value (pre-profiled phi) across partial softmaxes to avoid synchronisation | Authors measure sync overhead 18.8% of attention for Llama2-7B on A100 @1024 tokens | GPU | We already have the true row max on the QK drain, so no need. Unsafe when the max is unknown. **Skip** |
| Single-pass per-token attention, no score materialisation | SwiftKV, Zhang et al., arXiv 2601.10953 [abs] | each (k_t,v_t) processed once through a uniform per-token pipeline | Abstract: 7.16x faster than native attention on edge accelerator | FPGA, decode only | Decode-only pipeline (1 query). We have 9 heads in parallel in split mode; same idea. **Reference** |
| Hardware reduce with correction PWL | MIVE, Alexandridis & Dimitrakopoulos, arXiv 2606.17781 [full] | Softmax correction Sold <- Sold * PWL(e^(Mold-Mnew)) + Snew; same datapath does LN/RMSNorm (muladd + vecsum) | OPT-30B LAMBADA 81 -> 80 %; Llama2-7B WikiText PPL 5.8 -> 6.0 (INT8 SmoothQuant + MIVE vs FP16; so includes quantisation loss) | 28 nm, 2 GHz, L=8: 4811 um^2, 9.5 mW, 332.6 GOPS/mm^2 | Shows the same online correction implementable with PWL e^x. Good reference for a **shared** exp/rsqrt/reciprocal unit |

### 1.3 Normalisation step (division / reciprocal) and probability width

| Method | Paper | Key idea | Accuracy evidence | HW cost | Applicability / verdict |
|---|---|---|---|---|---|
| Per-element exact-ish division to P (our baseline) | IntAttention (UINT8 P), contract v1.1 (P12) | p_i = round(255*E_i / S) | UINT8 P: cos-sim 0.99908, rel-L1 0.0410 vs INT8 P 0.99661 / 0.0774 (IntAttention Table 9) | one divide per element (CPU) | Baseline. **Costs a divider per lane (9 lanes) and an extra P12 buffer/pass** |
| **Deferred normalisation** (multiply 1/S after PV) | FlashAttention-2 2307.08691 [exist]; SwiftKV 2601.10953 [abs]; Softermax Normalization Unit (LPW reciprocal + multiplier) | accumulate PV with un-normalised E; one reciprocal per row, one multiply per output element at PV drain | exact in real arithmetic; in integers the rounding differs (rounding after the sum, **not per element**). Evidence that per-element rounding is the weaker side: contract note "P8 -> 512 equal scores give all zeros"; IntAttention shows normalised-P resolution matters (INT8 vs UINT8 P) | 1 reciprocal/row + the existing drain multiply-shift (coefficient stage) | **Top candidate** (idea 1). Also keeps PV operand at E8 (8x7 mult) instead of P12. Output range: sum(E*V) <= 255*L*127 <= 2.7e8 for L=8192 **(est.)**, fits the 32-bit drain sums |
| Guaranteed-normalisation reciprocal (shift-subtract fixed-point divider on the sum) | 2604.23647 [full] | exploit sum Z -> scaling factor Dmax/Z; outputs normalised so sum p = 1 | GPT-Neo-1.3B PPL +0.09%; the same paper reports (citing prior designs, their refs [13],[14]) un-normalised softmax/LN variants losing 13.68% / 3.29% / 0.73% perplexity | 942 um^2 INT8 softmax (28 nm, 250 MHz) | Evidence **against** unnormalised or coarse-reciprocal softmax for perplexity-scored LLM tasks; supports exact-ish 1/S per row (cheap once per row) |
| Approximate log-domain division (ALDivision, 1-bit mantissa) | SOLE 2510.17189 [full] | Q = 2^-(ky+ks+1) * (1.636 - q(s)), q(s) in {0,0.5}; LOD + mux + shifts | see 1.1; ALDivision itself has relative error of roughly -18% .. +23% over a row, because mantissa is quantised to one bit (derived from the formulas in the paper, **(est.)**) and applies the same scale error to the whole row | LOD, subtractor, mux, 2 shifters | **Avoid**: a single reciprocal per row can be exact-ish for free. A uniform per-row gain error of that size is not validated for LLM perplexity |
| Piecewise-linear reciprocal + multiplier | Softermax 2103.09301 [full]; MIVE 2606.17781 [full] | LPW / PWL(1/S) then multiply | see above | small | Fine if a unit is already shared; one per row only |
| Probability bit-width | IntAttention 2511.21513 [full]; Softermax Q(1,7); SOLE 4-bit log2 | UINT8 P ok on 1B-1.7B LLMs; Softermax 8-bit out; our P12 | IntAttention 8-bit UINT8 P PPL within 3-5% of FP16 on 3 LLMs but mixed with QKV quant; contract: P8 had an all-zero failure case with 512 equal scores | - | With deferred normalisation the P bit-width question disappears (E8 values, exact row sum) |

### 1.4 Long context, sparsity, skip

| Method | Paper | Key idea | Evidence | Applicability / verdict |
|---|---|---|---|---|
| Integer-domain clip = exact zero beyond c | IntAttention 2511.21513 [full] | d > c_int -> idx saturated, E = 0 (last LUT entry 0) | PPL plateau for c in [5.5,7.7] (Llama-3.2-1B); speed tests to 16K; 8K stress test: max token loss 26.50 vs 26.61 FP16; long-corpus PPL +0.3% to +5.1% (see 1.1) | Our LUT already ends in 0, so a share of E are exactly 0. **Measure fraction of E==0 on selection data** [inf]: if large, PV MACs with E=0 are wasted but an OS array cannot skip lanes; only DDR V-fetch for those keys could be skipped in decode of large models |
| Sparsity-based softmax approximation | TurboAttention, Kang et al., arXiv 2412.08585 [abs] | LUT for integer part + polynomial fractional + drop negligible exponentials (SAS) | Abstract: 1.2-1.8x attention speedup, >4.4x KV reduction, up to 2.37x throughput (GPU, with FlashQ) | GPU-oriented, FP-ish; same idea as clip. **Reference** |
| Token/head pruning in accelerators | SpAtten, Wang et al., arXiv 2012.09852 [exist]; Energon, arXiv 2110.09310 [exist]; A^3, Ham et al., HPCA 2020, DOI 10.1109/HPCA47549.2020.00035 (arXiv 2002.10941) [exist] | cascade token pruning, candidate selection by approximate scores | encoders (BERT/GPT-2); accuracy depends on retraining | Changes the model function; not on the table for a 135M model with ~0 PPL margin. **Skip** |
| Scale softmax by log-length | Scalable-Softmax, Nakanishi, arXiv 2501.19399 [exist] | attention fading with context length; multiply logits by s*log n | requires training | Not applicable to pretrained SmolLM2 |
| Sync overhead at long context | FlashDecoding++ 2311.01282 [abs]; ConSmax 2402.10930 [full] | quote 18.8% (A100, 1024 tok) and ~20% sync overhead | GPU profiles | Motivates avoiding extra passes; our design with tile-granular max/sum on the QK drain avoids it by construction **[inf]** |

---------------------------------------------------------------------------------------------------

## 2. Normalisation (RMSNorm / LayerNorm)

| Method | Paper | Key idea | Accuracy evidence | HW cost | Applicability / verdict |
|---|---|---|---|---|---|
| RMSNorm itself (one statistic, no mean) | Zhang & Sennrich, arXiv 1910.07467 [exist, in repo] | y = x/rms * gamma | n/a | only sum of squares needed (single pass) | Already in baseline: stat on residual drain |
| **Defer 1/sigma to the next GEMM output ("layer-fused RMSNorm")** | Hybrid systolic edge LLM accelerator, Chen et al. (Cornell), arXiv 2507.09010 [full] | apply only gamma; fold sigma^-1 and beta into the **next layer's scale S_{n+1} and bias B_{n+1}**: Y_{n+1}=W*Y*_n*S*_{n+1}+B (Y*_n = Y_n*gamma, S*_{n+1} = sigma^-1 * S_{n+1}) | mathematically equivalent (their statement) | removes the RMSNorm input buffer (32 kB for d=4096, batch 16) and eliminates RMSNorm latency (5-10% of total) by pipelining sum of squares with the next layer's MACs; TSMC 28 nm | **Top candidate for RMSNorm (idea 3).** In OS-G common mode rows = 9 tokens, so sigma^-1 is a per-row scalar at the drain coefficient stage (9 lanes, 9 small multipliers). Catch: the feed then carries un-normalised x*gamma, so A12 quantisation range is token-dependent. Options: (a) feed S16 residual x (gamma folded into W columns: W8 per-output-channel quantisation of W*diag(gamma) must be checked, and it collides with v1.1 smoothing which already folds a per-channel scale into the producer), or (b) quantise to A12 with a power-of-two token scale 2^-k (the LOD already computes k) and let the drain multiply by u1*2^k |
| Fold gamma (and smoothing) into next weights | QuaRot, Ashkboos et al., arXiv 2404.00456 [exist]; SpinQuant, Liu et al. (Meta), arXiv 2405.16406 [exist]; SmoothQuant 2211.10438 [exist, in repo] | RMSNorm's diag(gamma) is absorbed into the following linear weights, leaving only x/rms (a per-token scalar) which commutes with rotations | LLM W4A4-level accuracy with rotations; for gamma-folding alone the W8 distribution after folding is the only risk | zero HW | Gives the algebra for the deferred scheme above; not a cost item. Interaction with v1.1 shared smoothing must be checked (smoothing already uses the same per-input-channel freedom) |
| GEMM-epilogue fusion of norm/activation/residual (GPU training context) | CODA, MIT/Princeton/Together AI/Meta, arXiv 2605.19269 [exist, abstract snippet only] | rewrites transformer blocks so normalisation, activations, residual updates run as GEMM epilogues | not read | GPU | Same fusion principle as drain-side processing; no number used |
| Reuse MX block scales as statistic | MXNorm, arXiv 2603.13180 [exist] | uses block scales (MXFP) to estimate RMS | in abstract: LLM pretraining proof, MX formats | We have no MX scales on the residual (per-tensor S16). **Not applicable** |
| LOD + seed LUT + Newton rsqrt | baseline; Hanyang 2604.23647 (compressed reciprocal-Newton, ref CoRN-LN) [full]; I-BERT Newton sqrt [exist] | the baseline method | Hanyang: LayerNorm unit 1199 um^2, N+1 cycles; sigma=1 guarantee matters (see 1.3) | 28 nm | Baseline is already this. Cost is negligible per token. **Keep** |
| PWL 1/sqrt shared datapath | MIVE 2606.17781 [full]; NLI 2602.02988 [full] | PWL rsqrt with cutpoints; NLI worst-case rsqrt error stays <1.2e-3 over FP16 domain | NLI: Llama3-8B WikiText 6.14 -> 6.14, Qwen2.5-7B 7.46 -> 7.46 (FP16 interpolation arithmetic) | NLI engine 7787 um^2 at 28 nm (SMIC) | A single shared unit is feasible; here rsqrt occurs once per token, so dedicated vs shared is irrelevant for area. **Skip** |
| Dynamic compression for the statistic | SOLE AILayerNorm, 2510.17189 [full] | squares of 4-bit compressed inputs via 16-entry LUT; PTF per-channel shifts | 0.2% error on E[x^2], 0.4% on std (uniform inputs); GLUE/ImageNet drops <=0.8-0.9% | multiplier-free statistic, 28 nm | Saves multipliers; on DSP48E2 a 16x16 square plus accumulate is one DSP, and 1/9..1/24 accept rate needs one DSP per lane at most **(est.)**. **No gain; skip** |
| Parallel/online variance correction | MIVE 2606.17781 [full] | Chan-style correction for LayerNorm sub-vectors | see above | - | LayerNorm only; RMSNorm has no mean so one-pass sum of squares is exact. Not needed |
| Normalisation sensitivity | 2604.23647 [full] | un-normalised LN (sigma != 1) is the dominant perplexity risk | PPL 13.72 -> 13.74 with guarantee; prior approximations lose 0.73% to 13.7% (their refs) | - | Keep the Newton step (baseline has it); do not drop to seed-only for RMSNorm |

---------------------------------------------------------------------------------------------------

## 3. SiLU / GELU / SwiGLU

| Method | Paper | Key idea | Accuracy evidence | HW cost | Applicability / verdict |
|---|---|---|---|---|---|
| Non-uniform PWL, DP-optimal cutpoints (NLI) | NLI, Yu et al. (Houmo AI, SEU), ICLR 2026, arXiv 2602.02988 [full] | choose cutpoints by dynamic programming (global minimum interpolation error); hardware layout 10 macro-intervals, middle eight x 32 uniform bins = 259 cutpoints; two-level address translation, 10 comparators instead of 259; FP16 interpolation (y0 + t*dy) | SiLU, RMSNorm (rsqrt), softmax (exp) replaced together: Llama3-8B WikiText 6.14 (FP32 6.14), MMLU 62.14 vs 62.16; Qwen2.5-7B 7.46 vs 7.46; Qwen3-8B 9.73 vs 9.72; **NN-LUT in the same harness collapses**: Qwen2.5-7B PPL 28194, Qwen3-8B 825, Llama3-8B 8.28 | SMIC 28 nm, 1 GHz: 7787 um^2, 34 mW vs NN-LUT 23238 um^2, 46 mW (-68% area) | Confirms that PWL with good cutpoints is lossless on LLMs; our 32-segment PWL is smaller than their 259-cutpoint design. FP16 arithmetic inside. **Reference** for cutpoint search; our contract already uses non-uniform segments |
| NN-LUT / RI-LUT | Yu et al., DAC 2022, arXiv 2112.02191 (OpenAlex DOI 10.1145/3489517.3530505) [exist]; numbers via NLI paper [full] | 1-hidden-layer ReLU net fitted LUT of breakpoints, slopes, intercepts | see NLI row: fails on outlier-heavy LLMs | NLI paper Table 5: 23238 um^2 (LUT 12268, comparator 10496) | **Avoid** as is (range/outlier fragility) |
| Runtime-configurable non-uniform PWL, FPGA | Nepveu Nelson et al. (TEC Costa Rica), arXiv 2611.40175 [full] | one datapath, coefficients loaded at runtime for exp, GELU, ReLU, sigmoid, SiLU, tanh; non-uniform segments (Lagrange-based) | Qwen2.5-0.5B-Instruct (a similar-size model): Q16.16/Q8.16/Q8.8 stable, loss +~0.083 CE, PPL 11.31 -> 12.29 (+8.7%) vs FP32; **Q4.4 numerical failure**; error ~1e-3 at 24/32-bit | Alveo U55C, 200 MHz, 16-bit: 89,783 LUT, 22,139 FF, 128 DSP, 61 BRAM; LUT -47% vs CORDIC same DSP; 376 cycles in one setting | A 0.5B model loses 8.7% PPL with a generic PWL on **all** nonlinear functions at Q8.x: warns that coarse fixed-point on small models is costly. Resource count is huge vs our needs. **Reference / warning** |
| LUT-based SiLU in post-processing array | TriGen NPU, Lee et al. (Samsung), arXiv 2602.12962 [full] | PPA (post-processing array) after the matrix array applies ReLU/SiLU through a LUT with interpolation, plus requant | LUT (interpolated) MAPE: reciprocal 8.4e-7, ISQR 5.5e-6, exp 2.0e-5, SiLU 1.6e-6 (uniform sampling step 1/1024 over each function's input range) | - | Same architecture pattern as our drain path (post-processing after matrix array). **Pattern confirmation** |
| Power-of-two-slope PWL fused with requant | GRAU, Liu, Ullah, Kumar, arXiv 2602.22352 [abs] | PWL with power-of-two slopes: comparators + 1-bit shifters; fuses (BN, activation, requantisation); runtime switch SiLU/GELU | Abstract: >=~90% LUT reduction vs multi-threshold (2^n-1 thresholds) activation-requant units; accuracy/HW trade-off with GRAU-aware training | FPGA | Cuts multipliers but needs training for accuracy. Our PWL uses one MAC; no gain. **Skip** |
| Sigmoid via exp + reciprocal | 2502.10659 SPU (x/(1+e^-x) pipeline) [full]; FlightLLM SFU LUTs for SiLU/Softmax/GELU stored in DDR [full] | SiLU(x)=x*sigmoid(x) | FP16 | see 6.2 | Fine in FP16, wasteful in integers; **skip** |
| Polynomial / Chebyshev / CORDIC | I-BERT i-GELU (poly erf) [exist]; Chebyshev systolic activation unit, Schaible et al., arXiv 2608.04734 [abs]; CORDIC sigmoid 2604.23547 [exist] | polynomial or iterative evaluation | abstract: up to 71% lower MAE than CORDIC baseline for tanh, 4.6% less area/5.1% less power | multiple DSP stages | More DSP/latency than a table. **Skip** |
| **Direct full-code LUT for the low-bit gate input** | no single paper; same principle as table-based activation in TriGen (LUT), FlightLLM (SiLU LUT in DDR) and LUT-LLM [exist] | gate is S12 (4096 codes): store SiLU(code) already requantised to the S12 output grid: 4096 x 12 bit = 48 Kib **(est.)** = about 2 BRAM36 or 768 LUT6 in LUTRAM; zero approximation error beyond output rounding | exact for the quantised input, so >= PWL accuracy **[inf]**; per-layer table (gate scale differs per layer) => ~6 KiB reload per layer, negligible next to weight traffic **(est.)** | no multiplier for activation; only the gate*up product (1 DSP) | gate/up accept rate is 1/9, i.e. one table read per cycle serves all 9 lanes **[inf]** (one BRAM port). **Top candidate** (idea 2). For larger models S12 stays => same table |
| Fuse gate*up product at drain, interleaved gate/up tiles | contract 9 / os_g_on_the_fly note; FlightLLM 4.1 [full] ("SiLU and Eltwise are MISC ops that can be computed immediately after the MV operators") | SwiGLU product without writing gate and up separately | FlightLLM FP16; SwiGLU tile-level fusion on GPUs: 2607.02521 [exist] says SwiGLU intermediate tensor materialisation costs 9-37% of MLP time (CUTLASS SM90) | - | Already in the plan; literature agrees. **Keep** |

---------------------------------------------------------------------------------------------------

## 4. RoPE

| Method | Paper | Key idea | Accuracy evidence | HW cost | Applicability / verdict |
|---|---|---|---|---|---|
| Full ROM (position x pair) | baseline; RoFormer arXiv 2104.09864 [in repo] | 512 pos x 32 pairs x (C,S) 16-bit = 64 KiB | exact up to 16-bit rounding | for ctx 8192: 8192 x 32 x 2 x 2 B = 1 MiB **(est.)** | Does not scale: at ctx 8192 this is ~29 URAM of the ~38-56 left **(est.)** |
| **Quarter-wave sine ROM + frequency LUT (DDS-style)** | Li et al. (CASIA), arXiv 2502.10659 [full] | sin/cos generator = ROM of 4096 points of one quarter cycle; address generator = LUT of inverse frequencies 10000^(-i/4096) producing the read address from the token number | LLaMA2-7B AWQ-4bit on KV260 at 300 MHz; no separate accuracy figure for RoPE | SPU (all of RoPE, softmax, RMSNorm, SiLU, quant) 29K LUT (25%), 24 DSP, 3 URAM, 6.5 BRAM on KV260 (FP16) | Table size independent of context length; theta base = 100000 means only the frequency LUT changes. a 4096-point quarter-wave table without interpolation has worst-case phase error ~1.9e-4 rad **(est.)**, about 6 LSB of a 16-bit coefficient, so matching the baseline ROM needs interpolation or a 4x larger table (16K points); to be measured |
| **Two-level (hi/lo position) table** | [inf]; identity cos(a+b)=cos a cos b - sin a sin b | pos = 64*hi + lo: tables of 128 + 64 positions x 32 pairs, apply two rotations or one combined C/S | rounding of two 16-bit stages ~ sqrt(2)x error | ~(128+64) x 32 x 2 x 2 B = 24 KiB **(est.)**; extra DSPs: 2 complex mult per pair | Cheap at the 1/9 accept rate (est. 4 pairs/cycle) and DSPs are plentiful. Alternative to DDS. **Candidate for ctx 8192 scalability (idea 6)** |
| Incremental trigonometric recurrence | Hybrid systolic 2507.09010 [full] | sin((m+1)theta), cos((m+1)theta) from sin(m theta), cos(m theta) via angle addition, **reusing the embedding multipliers/adders** ("Embed mode" / "Update mode"); angle memory holds sin/cos per head dim | not separately reported | RoPE unit ~4% of total accelerator area (TSMC 28 nm); no DRAM table fetch | Decode (1 token at a time) fits well; for prefill of 9 consecutive tokens use hi/lo or DDS. Error accumulation over 8192 steps not reported. Decode-only **candidate** |
| Pre-computed in DDR | TeLLMe v2, arXiv 2510.15926 [exist] (as described by search results) | tables stored off-chip | - | DDR traffic | Not attractive (DDR-bound decode) |
| CORDIC | Hybrid systolic 2507.09010 mentions "high cost of on-chip CORDIC"; CORDIC activation works 2604.23547, 2605.06878 [exist] | iterative rotation | - | iterations x stages | Hybrid paper explicitly avoids it. **Skip** |
| Decode RoPE circuit | SwiftKV-MHA 2601.10953 [abs] | "decoder-specialised RoPE" in per-head processors; authors note a lack of circuit-level RoPE optimisation | - | - | Confirms that RoPE hardware is under-explored in literature; few quantitative references |
| Fusion of RoPE with QK / projection | Not found as a published technique with numbers | **No paper located** that fuses RoPE into Q/K projection output on an OS array; our on-drain RoPE (contract/os_g note) appears to be a reasonable original design | - | - | Flag as gap; literature offers nothing better than on-drain |
| RoPE with long context | Not covered by hardware papers I located | scaling/NTK variants (software) change omega_j only | - | - | With DDS or two-level tables, only the frequency table changes; an advantage over full ROM |

---------------------------------------------------------------------------------------------------

## 5. Cross-cutting

### 5.1 Unified / reconfigurable nonlinear units vs dedicated

| Work | Idea | Numbers (conditions) | Verdict for us |
|---|---|---|---|
| MIVE 2606.17781 [full] | one programmable engine (muladd + vecsum) for Softmax, LN, RMSNorm; PWL exp/reciprocal/rsqrt | 28 nm 2 GHz L=8: 4811 um^2, 9.5 mW, 16 GOPS; SOLE (L=8 INT8) 7622 um^2, 18.8 mW in their table; LLM accuracy OPT-30B 81->80 %, Llama2-7B 5.8->6.0 PPL | Area win comes from sharing across **vector** blocks; ours are scattered along the drain, each at 1/9-1 entry/cycle. Dedicated micro-blocks are tiny; **only share the reciprocal/rsqrt Newton unit** (idea 8) |
| NLI engine 2602.02988 [full] | universal nonlinear unit (SiLU, RMSNorm, softmax) from DP cutpoints | 7787 um^2, 34 mW (28 nm SMIC, 1 GHz) vs NN-LUT 23238 um^2 | Good if a software-programmable block is wanted. Not for a fixed pipeline |
| EMLUT 2612.04439 [full abstract] | programmable via exponent-minus-log graphs on base-2 LNS | 27.1-94.6x vs RISC-V software on 6 kernels; WikiText-2 PPL +<=0.678% over FP32 on Qwen2.5-3B and GPT-2; 90.5-93.3% less energy/output vs programmable peers (14 nm, 100 MHz) | LNS arithmetic; relevant only for the RISC-V co-processor view. **Skip** |
| Runtime-configurable PWL on FPGA 2611.40175 [full] | see 3 | 89,783 LUT / 128 DSP / 61 BRAM @U55C | Too big for us (our budget is ~1,700 DSP total post-processing, ~38-56 URAM) |
| Chebyshev systolic activation+softmax 2608.04734 [abs] | one array for tanh/etc. and softmax | -4.6% area vs CORDIC; softmax KL -44.6% vs CORDIC, -79.0% vs PWL | Not on LLM accuracy; **skip** |
| FlightLLM SFU, EdgeLLM, TriGen | dedicated SFU/post-processing arrays | see 5.2 | Matches our dedicated-per-op drain plan |

### 5.2 FPGA LLM accelerators that report nonlinear cost

| Work | Platform / precision | Nonlinear resources or share (conditions) | Notes |
|---|---|---|---|
| FlightLLM, Zeng, Liu et al., FPGA'24, arXiv 2401.03868 [full] | Alveo U280, FP16 SFU, INT-quantised MPE | Table 3: SFU 30k LUT (2.3%), 36k FF (1.4%), 24 BRAM (1.2%), 201 DSP (2.1%) vs MPE 190k LUT, 6144 DSP (68.1%); total 6345 DSP (70.2%) | "softmax and LayerNorm computed in FP16 since SFU hardware cost is acceptable"; SiLU/Eltwise run right after MV; Softmax/LN need the complete vector; LUTs for Softmax/SiLU/GELU stored in DDR; MISC hidden by sub-vector fine-grain scheduling |
| Edge LLM on KV260, Li et al., arXiv 2502.10659 [full] | KV260, 300 MHz, FP16 dot engine, LLaMA2-7B AWQ-4bit | SPU (RoPE + Softmax + RMSNorm + SiLU + quant): 29K LUT (25%), 40K FF, 24 DSP (2%), 3 URAM, 6.5 BRAM; VPU 34K LUT, 266 DSP | Softmax uses 3 passes (max, sum, normalise), RMSNorm 2 passes: simple multi-pass FP16 units |
| LlamaF, Xu, Li, Ji, arXiv 2409.11424 [full] | Xilinx ZCU102, TinyLlama 1.1B, INT8 weights; PS (ARM CPU) software profile | Software profile (not FPGA units): matrix 97.6-99.0%, MHA 0.47-1.82% (pos 63..255), SwiGLU 0.13%, RoPE 0.07%, RMSNorm 0.06% of forward time; attention kept on PS "due to complexities of softmax on FPGAs" | Shows nonlinear ops are negligible at short ctx in **software**, but the numbers say nothing about an accelerated GEMM |
| HLSTransform, He et al., arXiv 2405.00738 [full] | Llama 2 on Xilinx via HLS, exact nonlinear (no approximation) | No per-unit resources reported; nonlinear functions computed exactly in floating point; device is Xilinx Virtex UltraScale+ **VU9P (same device as ours)** via Vitis HLS | Authors avoid approximations to avoid training; RMSNorm params kept FP32. Useful only as a same-device existence proof |
| EdgeLLM, Huang et al., arXiv 2407.21325 [full] | CPU-FPGA, AMD Xilinx VCU128 (HBM + DDR) | "most nonlinear functions (LN/RMSNorm, RoPE, softmax) consume ~41 W" total FPGA power including 40.36 W standby, i.e. net ~0.7 W (their statement) | Nonlinear ops are cheap in power; MM operators 2-18 W |
| Hybrid Systolic (edge, ASIC 28 nm), arXiv 2507.09010 [full] | RetNet 1.3B (no softmax) | RMSNorm fused removes 5-10% latency + 32 kB; RoPE ~4% of area | See 2 and 4 |
| LUT-LLM, He et al. (UCLA/MSR), arXiv 2511.06174 [full] | AMD V80 FPGA, 1B+ LLM | dedicated SFUs for SwiGLU and LayerNorm; attention engine applies RoPE and softmax between FP32 GEMM/GEMV engines | pattern only; no per-SFU resource row extracted |
| TriGen, Samsung, arXiv 2602.12962 [full] | NPU ASIC | LUT module (value+exponent LUTs, interpolation) for reciprocal, inv-sqrt, exp, SiLU, softmax/normalisation, no separate vector unit | pattern only |

Share of area/latency taken by nonlinear ops (what is reported)
- FlightLLM: SFU about 2% of U280 DSP/LUT/FF **[full]**. KV260 design: SPU 25% of LUT but 2% DSP **[full]** (FP16 and tiny matrix array).
- Softmax+quant/dequant: 58-65% of INT8-attention latency on Armv8 CPUs, 14-22% after IndexSoftmax **[full]**. FlashDecoding++: sync of partial softmax 18.8% of attention (A100, 1024 tokens) **[abs]**.
- RMSNorm: 5-10% of total latency before fusion (Hybrid systolic, ASIC, d=4096 batch 16) **[full]**.
- For our array: the Section-6 estimate in `os_g_on_the_fly.md` (up to ~26 ms of 345 ms prefill, 7.6%) is the relevant local number.

### 5.3 Scalability to larger models / long context (literature + inference)
- Softmax row sum width grows with ctx: E u8, S <= 255*L: 17 bits at L=512, 21 bits at L=8192 **(est.)**. Per-element P12 has the same resolution problem at 8192 keys (p_i ~ 1/8192 is below a P12 step 1/4095 for flat rows); deferred normalisation removes it **[inf]**.
- IntAttention keeps (b,c)=(5,6.6) for all contexts; long-corpus PPL on Llama-3.2-1B is +0.3% (C4), +1.1% (RedPajama) but +5.1% (OpenWebText-10k) vs FP16, so the LUT32 error is not uniformly negligible at long context **[full]**; the FlashAttention family shows exactness of tile-wise online normalisation.
- SmolLM2-360M/1.7B use head_dim 64, so the 64-column tile = one head; RoPE tables only depend on position and omega_j. The two-level/DDS RoPE removes the ROM growth with ctx.
- SiLU LUT width stays S12 for 360M/1.7B (FFN 2560/8192 more tiles, same per-entry rate).
- RMSNorm width: hidden 960/2048 => sum x^2 <= d*2^30 fits 41 bits; no new hardware.

---------------------------------------------------------------------------------------------------

## 6. Top ideas for this design (ranked by expected PPA gain x accuracy safety)

Ranking is my judgement from the evidence above plus the stated drain/feed constraints; **none is validated on SmolLM2** yet.

1. **Deferred softmax normalisation (multiply 1/S at PV drain, E8 as PV operand)** [FlashAttention-2, Softermax normalisation unit]. Removes 9 per-element dividers and the P12 write/read pass, uses the existing drain multiply-shift with a per-row coefficient; accuracy likely >= baseline (no per-element rounding, no all-zero P8 failure case); only one reciprocal per row (LOD+LUT+Newton, can share with RMS rsqrt unit). Needs the contract change flagged as open in os_g note ("E fused").
2. **Direct full-code SiLU table (S12 -> S12, exact)** replacing 32-segment PWL (comparators + 1 MAC) in the gate drain; at 1/9 accept rate one BRAM port serves all lanes, table ~6 KiB per layer **(est.)**. Zero approximation error, so safe; swap table per layer.
3. **RMSNorm: apply gamma at the source, defer 1/rms to the next GEMM's drain coefficient** [Hybrid systolic 2507.09010; QuaRot/SpinQuant algebra]. Removes the feed-side u1 multipliers and the norm pass/buffer; check A12 range (use the LOD power-of-two shift k as token scale) and interaction with v1.1 smoothing; 5-10% latency claim is from a different ASIC context.
4. **Tile-granular online softmax on the QK drain** (running max M, running sum S with shift renormalisation, store E8 + per-tile max) [Softermax, SOLE]. Eliminates the S pass of L cycles and the max re-read; storage unchanged (E8 vs S8). Moderate complexity; accuracy risk from shifting stale E8 values, mitigate with 10-12-bit E in the buffer.
5. **Fold log2(e) into the per-head score requant coefficient; use base-2 exp (shift + 16-32 entry fractional LUT)** [Softermax]. Zero extra hardware, removes the table clip c as a hard limit; enables idea 4 (integer max => renormalisation by shift).
6. **RoPE tables independent of context**: quarter-wave sine ROM + frequency LUT (DDS) [2502.10659] or hi/lo two-level tables [inf] (ctx 8192 full ROM = 1 MiB **(est.)**; two-level about 24 KiB **(est.)**). Needed for SmolLM2-360M/1.7B at ctx 8192; for decode alone the angle-addition recurrence [2507.09010] is a third option.
7. **Direct-code exp table per head (256 x u8 on S8 distance) instead of index requant + LUT32** [inf]; avoids index quantisation (up to ~13% relative step error in E at c=8/31 **(est.)**), costs ~9 x 32 LUT6 **(est.)**. Cheap accuracy gain that could pay for other approximations; IntAttention says b>=4 is on the plateau, so gain may be small: test.
8. **Share one reciprocal / rsqrt Newton unit** (softmax 1/S per row + RMSNorm rsqrt per token); both are per-row/per-token and tolerate tens of cycles; MIVE/NLI show sharing is accepted practice. Negligible PPA but removes duplicated code/verification.
9. **Keep exact-ish row normalisation; do not adopt log-domain division (ALDivision) or 4-bit log2 E** [SOLE]: no LLM evidence and up to ~20% row-gain error **(est.)**; 2604.23647 shows perplexity-scored LLM tasks are normalisation-sensitive.
10. **Do not adopt**: ConSmax / HCCS / GRAU (need training), NN-LUT (collapses on Qwen/Llama in NLI harness), EXAQ <4-bit (hurts 1B), generic Q8.8 PWL for everything (+8.7% PPL on Qwen2.5-0.5B), SOLE dynamic compression (no gain on DSP48E2), CORDIC/Chebyshev (more DSP/latency than a table).
11. **Measure first, then decide on skipping**: fraction of E==0 per row and per context length on selection data. If large, decode on larger models can skip V fetch for those keys (DDR-bound); an OS array cannot skip MACs.
12. **PPA-excellent but accuracy-flagged (for the user to consider, not recommended)**: ConSmax-style constant softmax (removes max, sum, divide entirely; 16 nm: 0.2 mW, 0.0008 mm^2; but requires retraining and PPL risk), and SOLE E2Softmax (multiplier-free, 4-bit buffers; BERT/ViT drops <=0.9%, no LLM data). Under a relaxed +8% PPL they remain unvalidated for SmolLM2.

---------------------------------------------------------------------------------------------------

## 7. Citation list with verification status

| Short name | Title | Authors / venue / year | id | Verified how |
|---|---|---|---|---|
| Online softmax | Online normalizer calculation for softmax | Milakov, Gimelshein (NVIDIA), 2018 | arXiv 1805.02867 | alphaXiv search (title, NVIDIA) |
| FlashAttention | FlashAttention: Fast and Memory-Efficient Exact Attention with IO-Awareness | Dao, Fu, Ermon, Rudra, Re, NeurIPS 2022 | arXiv 2205.14135; DOI 10.52202/068431-1189 | OpenAlex (title, authors, venue); arXiv id from memory |
| FlashAttention-2 | FlashAttention-2: Faster Attention with Better Parallelism and Work Partitioning | Dao, ICLR 2024 | arXiv 2307.08691 | OpenAlex (DOI 10.48550/arxiv.2307.08691) |
| FlashDecoding++ | FlashDecoding++: Faster Large Language Model Inference on GPUs | Hong et al., 2023 (MLSys 2024) | arXiv 2311.01282 | web search result |
| Softermax | Softermax: Hardware/Software Co-Design of an Efficient Softmax for Transformers | Stevens, Venkatesan, Dai, Khailany, Raghunathan, DAC 2021 | arXiv 2103.09301; DOI 10.1109/DAC18074.2021.9586134 | full text read; OpenAlex |
| ConSmax | ConSmax: Hardware-Friendly Alternative Softmax with Learnable Parameters | Liu et al. (Google Research, U. Michigan), 2024 | arXiv 2402.10930 | full text read |
| SOLE | SOLE: Hardware-Software Co-design of Softmax and LayerNorm for Efficient Transformer Inference | Wang, Zhou, Sun, Sun, Liu (Tsinghua/Megvii), 2025 | arXiv 2510.17189 | full text read; also in repo |
| IntAttention | IntAttention: A Fully Integer Attention Pipeline for Efficient Edge Inference | Zhong, Feng, Zhou, Peng, Yu (SUSTech/Peng Cheng Lab), MLSys 2026 | arXiv 2511.21513 | full text read |
| I-BERT | I-BERT: Integer-only BERT Quantization | Kim, Gholami, Yao, Mahoney, Keutzer, ICML 2021 | arXiv 2101.01321 | alphaXiv + OpenAlex + abs |
| I-ViT | I-ViT: Integer-only Quantization for Efficient Vision Transformer Inference | Li, Gu, ICCV 2023 | arXiv 2207.01405; DOI 10.1109/ICCV51070.2023.01565 | OpenAlex + abs |
| I-LLM | I-LLM: Efficient Integer-Only Inference for Fully-Quantized Low-Bit Large Language Models | Hu et al. (Houmo AI), 2024 | arXiv 2405.17849 | alphaXiv + abs |
| EXAQ | EXAQ: Exponent Aware Quantization For LLMs Acceleration | Shkolnik et al. (Habana/Intel, Technion), 2024 | arXiv 2410.03185 | alphaXiv + abs |
| TurboAttention | TurboAttention: Efficient Attention Approximation For High Throughputs LLMs | Kang et al. (Microsoft, Georgia Tech), 2024 | arXiv 2412.08585 | alphaXiv + abs |
| VEXP | VEXP: A Low-Cost RISC-V ISA Extension for Accelerated Softmax Computation in Transformers | ETH Zurich / U. Bologna, 2025 | arXiv 2504.11227 | alphaXiv + abs |
| HCCS | Taming the Exponential: A Fast Softmax Surrogate for Integer-Native Edge Inference | Danopoulos, Lupi, Kagan, Pierini (CERN/SLAC), 2026 | arXiv 2604.02292 | PDF metadata + abstract |
| Guaranteed-norm softmax/LN | Hardware-Efficient Softmax and Layer Normalization with Guaranteed Normalization for Edge Devices | Choi, Kim, Kim (Hanyang), 2026 | arXiv 2604.23647 | full text read |
| MIVE | MIVE: A Minimalist Integer Vector Engine for Softmax LayerNorm and RMSNorm Acceleration | Alexandridis, Dimitrakopoulos (DUTH), 2026 | arXiv 2606.17781 | full text read |
| NLI | NLI: Non-uniform Linear Interpolation Approximation of Nonlinear Operations for Efficient LLMs Inference | Yu, Han, Hu, Xu, Jiang, Yang (Houmo AI, SEU), ICLR 2026 | arXiv 2602.02988 | full text read |
| NN-LUT | NN-LUT: Neural Approximation of Non-Linear Operations for Efficient Transformer Inference | Yu et al., DAC 2022 | arXiv 2112.02191; DOI 10.1145/3489517.3530505 | OpenAlex |
| PWL FPGA | Exploring Runtime-Configurable Piecewise Linear Function Interpolation for FPGA-Based LLM Hardware Acceleration | Nepveu Nelson, Jimenez Chacon, Morales Monge, Leon-Vega, Castro-Godinez (TEC), 2026 | arXiv 2611.40175 | full text read |
| EMLUT | EMLUT: A Programmable Nonlinear Function Accelerator for Edge AI | Nam, Lee, Kwak, Lee (Chung-Ang), 2026 | arXiv 2612.04439 | abstract |
| Chebyshev systolic | A Systolic Array Architecture for Nonlinear Activation Functions and Softmax Computation using Chebyshev Polynomials | Schaible, Bharadwaj, Schlichtmann, Hu, 2026 | arXiv 2608.04734 | abstract |
| GRAU | GRAU: A Generic Runtime-Reconfigurable Activation-Requantization Unit for Quantized Neural Network Accelerators | Liu, Ullah, Kumar, 2026 | arXiv 2602.22352 | abstract |
| TriGen | TriGen: NPU Architecture for End-to-End Acceleration of Large Language Models based on SW-HW Co-Design | Lee et al. (Gachon, Samsung), 2026 | arXiv 2602.12962 | text read (LUT table) |
| Hybrid systolic | Hybrid Systolic Array Accelerator with Optimized Dataflow for Edge Large Language Model Inference | Chen, Mun, Meng, Abdelfattah, Seo (Cornell), 2025 | arXiv 2507.09010 | full text read; also in repo |
| FlightLLM | FlightLLM: Efficient Large Language Model Inference with a Complete Mapping Flow on FPGAs | Zeng, Liu et al., FPGA'24 | arXiv 2401.03868 | full text read (repo copy); alphaXiv |
| EdgeLLM | EdgeLLM: A Highly Efficient CPU-FPGA Heterogeneous Edge Accelerator for Large Language Models | Huang, Shen, Li, Peng, Li, Su, Yu, 2024 | arXiv 2407.21325 | full text read |
| LlamaF | LlamaF: An Efficient Llama2 Architecture Accelerator on Embedded FPGAs | Xu, Li, Ji, 2024 | arXiv 2409.11424 | full text read |
| HLSTransform | HLSTransform: Energy-Efficient Llama 2 Inference on FPGAs Via High Level Synthesis | He et al. (Cornell), 2024 | arXiv 2405.00738 | full text read |
| Embedded FPGA decode | Pushing up to the Limit of Memory Bandwidth and Capacity Utilization for Efficient LLM Decoding on Embedded FPGA | Li, Li, Shen, Zhao, Zhang, Zeng (CASIA), 2025 | arXiv 2502.10659 | full text read |
| SwiftKV | SwiftKV: An Edge-Oriented Attention Algorithm and Multi-Head Accelerator for Fast, Efficient LLM Decoding | Zhang et al., 2026 | arXiv 2601.10953 | abstract |
| LUT-LLM | LUT-LLM: Efficient Language Model Inference with Memory-based Computations on FPGAs | He, Ye, Ma, Wang, Cong, 2025 | arXiv 2511.06174 | partial read |
| TeLLMe v2 | TeLLMe v2: An Efficient End-to-End Ternary LLM Prefill and Decode Accelerator with Table-Lookup Matmul on Edge FPGAs | UC Irvine, 2025 | arXiv 2510.15926 | alphaXiv listing only |
| SpAtten | SpAtten: Efficient Sparse Attention Architecture with Cascade Token and Head Pruning | MIT, 2020 | arXiv 2012.09852 | alphaXiv |
| Energon | Energon: Towards Efficient Acceleration of Transformers Using Dynamic Sparse Attention | PKU, 2021 | arXiv 2110.09310 | alphaXiv |
| A^3 | A^3: Accelerating Attention Mechanisms in Neural Networks with Approximation | Ham et al., HPCA 2020 | arXiv 2002.10941; DOI 10.1109/HPCA47549.2020.00035 | OpenAlex |
| NPE | NPE: An FPGA-based Overlay Processor for Natural Language Processing | Khan et al., FPGA 2021 | arXiv 2104.06535; DOI 10.1145/3431920.3439477 | OpenAlex |
| Scalable-Softmax | Scalable-Softmax Is Superior for Attention | Nakanishi (U. Tokyo), 2025 | arXiv 2501.19399 | alphaXiv listing |
| QuaRot | QuaRot: Outlier-Free 4-Bit Inference in Rotated LLMs | Ashkboos et al., 2024 | arXiv 2404.00456 | alphaXiv |
| SpinQuant | SpinQuant: LLM quantization with learned rotations | Meta, 2024 | arXiv 2405.16406 | alphaXiv |
| SmoothQuant | SmoothQuant: Accurate and Efficient Post-Training Quantization for Large Language Models | Xiao et al., ICML 2023 | arXiv 2211.10438 | OpenAlex; in repo |
| MXNorm | MXNorm: Reusing MXFP block scales for efficient tensor normalisation | Graphcore, 2026 | arXiv 2603.13180 | alphaXiv listing |
| RMSNorm | Root Mean Square Layer Normalization | Zhang, Sennrich, 2019 | arXiv 1910.07467 | alphaXiv; in repo |
| RoFormer | RoFormer: Enhanced Transformer with Rotary Position Embedding | Su et al., 2021 | arXiv 2104.09864 | in repo |
| SwiGLU tile overlap | Tile-Level Activation Overlap for Efficient LLM Inference | 2026 | arXiv 2607.02521 | alphaXiv listing (abstract snippet only) |

Not cited because unverified: any "Hyft", "approximate softmax layer (Gao et al., ISCAS 2020)", GELU-specific FPGA papers: titles surfaced only inside other papers' bibliographies. An OpenAlex hit for "Hardware-efficient softmax approximation for self-attention networks" matched Koca, Do, Chang (ISCAS 2023), **not** Kim et al.; not used.

## 8. Gaps found
- No published work found that fuses RoPE into the Q/K projection output of a systolic/OS array; no published per-token-scale RMSNorm fusion on an **output-stationary** array (the Hybrid systolic paper is the closest).
- No LLM perplexity evidence for SOLE, Softermax (BERT only), ConSmax (GPT-2 small trained from scratch) in a PTQ setting; IntAttention and NLI are the only PTQ-LLM-validated nonlinear approximations I found.
- FPGA numbers for individual nonlinear units (softmax, RMSNorm, RoPE, SiLU) are almost never broken down; FlightLLM's SFU and the KV260 SPU are aggregates.
- All ASIC areas (um^2) are not comparable across papers (different libraries, frequencies, vector length, bit widths).

## Core set (if the reader wants ~30 works only)
Softmax: IntAttention 2511.21513, Softermax 2103.09301, SOLE 2510.17189, FlashAttention-2 2307.08691, Milakov 1805.02867, 2604.23647, EXAQ 2410.03185, ConSmax 2402.10930, MIVE 2606.17781.
Norm: Hybrid systolic 2507.09010, QuaRot 2404.00456, SmoothQuant 2211.10438.
SiLU: NLI 2602.02988, NN-LUT 2112.02191, 2611.40175, TriGen 2602.12962, GRAU 2602.22352.
RoPE: 2502.10659, 2507.09010.
FPGA/cross-cutting: FlightLLM 2401.03868, 2502.10659, EdgeLLM 2407.21325, LlamaF 2409.11424, HLSTransform 2405.00738, LUT-LLM 2511.06174, EMLUT 2612.04439.
The remaining rows are context or explicit rejects; no further searching planned (quota).

## Revision log
- v1 (16:50 UTC): first full draft.
- v2 (~16:55 UTC): numeric fixes (IntAttention long-corpus PPL, DDS table error estimate, platforms), CODA row, core-set list. Final.
