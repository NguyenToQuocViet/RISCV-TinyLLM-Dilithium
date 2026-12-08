# Dilithium Compute Extension - Contract

| Field | Value |
| --- | --- |
| Description | Polynomial-level compute instructions that the RV32I core uses to drive the Dilithium accelerator. |
| Last modified | 2026-12-08 |
| Status | Accepted by Việt on 2026-12-05; amendment CI-A1 (sections 1, 9, 11) accepted by Việt on 2026-12-08; amendment CI-A2 (section 9) accepted by Việt on 2026-12-08. Open items are in section 11. |
| Owner | Nguyễn Tô Quốc Việt (CPU side); Hùng (accelerator side) |
| Related | [Core top](core-top.md); [CI-A1](../decisions/dilithium-core-integration.md); [CI-A2](../decisions/dilithium-ci-mem-transaction.md); FIPS 204<sup>[10]</sup> |

## 1. Overview

- This contract defines the compute custom instructions (CI) that the RV32I
  core uses to drive the Dilithium accelerator.
- It is a shared interface: CPU-side items are Việt's decisions, datapath items
  are Hùng's, and the SoC memory map needs the project authority.
- Coupling: tightly-coupled control and memory-mapped data.
  - Control: each operation is an instruction with register operands. The
    instruction does not complete until the accelerator finishes (v0), and
    `rd` receives a status word<sup>[1]</sup>.
  - Data: the CPU reads and writes coefficients and bytes through MMIO
    (section 3). There is no DMA<sup>[1]</sup>.
- One instruction processes a whole polynomial of 256
  coefficients<sup>[1]</sup>.
- Standard: FIPS 204 (ML-DSA)<sup>[10]</sup>. Round-3 Dilithium behavior is not
  a target. The implementation targets ML-DSA-44 first.
- In scope: polynomial-level compute instructions, SHAKE instructions (section
  6), the `SETCFG` configuration instruction (section 7), their operands,
  result status, blocking behavior, and how the CPU reads and writes
  polynomials and SHAKE data.
- Out of scope: KeyGen, Sign and Verify sequencing (firmware); samplers
  (hardware when ready, firmware fallback, section 10); Decompose, hints, norm
  checks and byte encoding (firmware or later extensions).
- These instructions form the `BASE_CI` build profile and replace CI ABI v1
  (custom-0), which is superseded ([CI-A1](../decisions/dilithium-core-integration.md)).

## 2. Accelerator state

The CPU names five kinds of accelerator state:

| Object | Named by | Defined in |
|---|---|---|
| Polynomial slot | 8-bit polynomial ID | 2.1 |
| SHAKE byte array | Byte address | 6.2 |
| SHAKE descriptor | `descriptor_id` | 6.2 |
| SHAKE context | `ctx_id` | 6.3 |
| Configuration register | - (one register, `sec_lvl`) | 7.1 |

### 2.1 Polynomials, slots and IDs

- A polynomial has 256 coefficients. Every coefficient an instruction writes is
  in [0, q), q = 8380417 (23 bits). Accelerator BRAM stores 24 bits per
  coefficient.
- A slot holds one polynomial and is named by a polynomial ID. Operands are
  IDs, not memory addresses<sup>[1]</sup>.
- Each ID is 8 bits<sup>[5]</sup>:

  ```
  ID[7]   = bank   (0 = bank 1, 1 = bank 2)
  ID[6:0] = slot   (0..127 within the bank)
  ```

  Example: `0x03` is bank 1 slot 3; `0x85` is bank 2 slot 5.
- The width covers ML-DSA-87, the largest FIPS 204 parameter set, so
  ML-DSA-44, -65 and -87 use the same encoding with no ISA change. Peak slot
  need at ML-DSA-87 Sign with the whole matrix A resident is about 117
  (estimate, not counted step by step), which needs at least 7 bits; 8 bits
  keeps each ID byte-aligned.
- The width does not fix the number of slots. Each bank provides N physical
  slots, sized by Hùng for ML-DSA-44 (about 45 needed in total, estimate).

### 2.2 Banks

- Accelerator BRAM has two banks, bank 1 and bank 2, and `ID[7]` names the
  bank of every polynomial.
- Every instruction uses the banks in fixed roles (section 5.2)<sup>[1]</sup>.

### 2.3 Domains

- A polynomial is either in the normal domain or in the NTT domain.
- The accelerator does not track domains; firmware does.

## 3. CPU data access (MMIO)

The CPU reaches all accelerator data through three MMIO windows<sup>[6]</sup>:

```
address = BASE + win * 256 KB + offset

win = 0 : normal window, offset = ID * 1 KB + k * 4, k = coefficient a_k  (FIPS 204 order)
win = 1 : NTT window,    offset = ID * 1 KB + k * 4, k = coefficient â_k  (FIPS 204 NTT order)
win = 2 : SHAKE window,  offset = descriptors and byte array (section 3.2)
```

- Keys, the message and the signature are data and also move through MMIO.
- `BASE` and the region size belong to the SoC memory map (O1).

### 3.1 Polynomial windows

- Windows 0 and 1 reach the same slots. The ID is used as is, so bank 2 starts
  at `+128 KB` inside each window; addresses past the N physical slots of a
  bank are not mapped.
- The value is in bits [23:0]. The bridge packs and unpacks the 96-bit BRAM
  words.
- Firmware writes and reads normal-domain polynomials through the normal
  window, and NTT-domain polynomials it must write in FIPS order (for example
  Â from the sampler) through the NTT window.
- Inside BRAM, every NTT-domain polynomial uses one internal layout, whether the
  NTT instruction produced it or firmware wrote it<sup>[6]</sup>. Firmware
  never sees that layout.
  - The RTL input `encode_mode` rotates the word index
    (`address_resolver.sv`), and MULT reads B in natural order but A, C and
    `dst` through the rotated index<sup>[7]</sup>.
  - The wrapper ties `encode_mode` to `STANDARD` for every instruction, so all
    operands use one order and every NTT-domain polynomial has one internal
    layout<sup>[6]</sup>. `encode_mode` is not part of the ISA.
- The NTT window maps FIPS index k to that internal layout. If the layout is a
  permutation of the address bits, the bridge only rewires address bits.
- The accelerator side must document the internal NTT layout, so the bridge and
  the testbench can use it. The layout is not yet checked by simulation (O4).

### 3.2 SHAKE window

```
offset 0x0000 : descriptors, 8 bytes each (descriptor_id * 8), room for 256
offset 0x1000 : SHAKE byte array, SHAKE_BUF_BYTES long
```

- Byte `i` of the array is at offset `0x1000 + i`, little-endian inside each
  word, so firmware copies seeds and messages with an ordinary byte copy and
  the bytes reach Keccak in FIPS 204 order<sup>[6]</sup>.
- The descriptor format is in section 6.2.

## 4. Instruction format

### 4.1 Fields

```
 31      25 24  20 19  15 14  12 11   7 6      0
[ funct7  ][ rs2 ][ rs1 ][funct3][ rd  ][0101011]   custom-1, R-type
```

| Field | Content |
|---|---|
| `opcode` | `0101011` (custom-1)<sup>[1]</sup>; the only field the core decodes |
| `funct7` | Group (section 4.2) |
| `funct3` | Operation within the group (section 4.2) |
| `rs1` | Register whose value holds the inputs (section 4.3) |
| `rs2` | Register whose value holds the outputs (section 4.3) |
| `rd` | Register that receives the status word (section 8) |

### 4.2 Opcode map

`funct7` selects the group and `funct3` selects the operation within the
group, as RV32M does<sup>[6]</sup>. A group matches one engine of the
accelerator; the operation matches that engine's mode. Each group holds up to 8
operations, and there are 128 groups.

| `funct7` | Group | `funct3` | Instruction |
|---|---|---|---|
| 0000000 | Polynomial arithmetic<sup>[5]</sup> | 000 | NTT |
| | | 001 | INTT |
| | | 010 | PWM |
| | | 011 | PWMACC |
| | | 100 | ADD |
| | | 101 | SUB |
| | | 11x | Reserved |
| 0000001 | SHAKE (section 6) | 000 | INIT_ABSORB_128 |
| | | 001 | INIT_ABSORB_256 |
| | | 010 | FINALIZE |
| | | 011 | SQUEEZE |
| | | 100 | ABSORB |
| | | 101-111 | Reserved |
| 0000010 | Configuration (section 7) | 000 | SETCFG |
| | | 001-111 | Reserved |
| 0000011 and up | Reserved for samplers, Decompose/hints, norm check, packing (section 10) | - | Assigned when defined |

- `funct3` codes are ISA codes, not the RTL `mode` numbers: for example the RTL
  uses PWMACC = 2 and PWM = 5<sup>[8]</sup>. The wrapper maps one to the other
  with a 3-bit table, so the RTL numbering can change without changing the
  ISA.
- The core decodes only the custom-1 opcode<sup>[5]</sup>. It forwards
  `funct3` and `funct7` unchanged, with the values of `rs1` and `rs2`, and the
  accelerator wrapper decodes them. Adding an instruction therefore changes
  only the wrapper, not the core.
- Decoding is parallel: the wrapper matches all 10 bits of `funct7` and
  `funct3` at once, so the group/operation split costs no extra logic level.

### 4.3 Operands

The value of `rs1` carries the inputs and the value of `rs2` carries the
outputs<sup>[5]</sup>. These are the 32-bit register values the core reads and
forwards as `rs1_val`/`rs2_val` (section 9), not the 5-bit register-index
fields of the instruction.

```
rs1_val:  [31:24] = 0    [23:16] = C     [15:8] = B     [7:0] = A / src
rs2_val:  [31:8]  = 0                                   [7:0] = dst
```

| Instruction | `rs1_val` | `rs2_val` |
|---|---|---|
| NTT, INTT | `[7:0] = src` | `[7:0] = dst` |
| ADD, SUB, PWM | `[15:8] = B`, `[7:0] = A` | `[7:0] = dst` |
| PWMACC | `[23:16] = C`, `[15:8] = B`, `[7:0] = A` | `[7:0] = dst` |
| SHAKE (all operations) | `[15:8] = descriptor_id`, `[7:0] = ctx_id` | 0, because SHAKE writes bytes, not a slot |
| SETCFG | `[2:0] = sec_lvl` | 0 |

- The role of an ID (A, B, C, `src`, `dst`) comes from its position in
  `rs1_val`/`rs2_val`; `ID[7]` gives only its location.
- `rs1_val`/`rs2_val` carry control values only: slot IDs, buffer and context
  IDs, and configuration such as `sec_lvl`. Data that an engine processes
  (coefficients, SHAKE input bytes such as seeds) always goes through MMIO,
  whatever its size.
- Unused fields must be 0; they are reserved for later instructions and later
  configuration fields.
- `rs1_val` holds up to four inputs and `rs2_val` up to four outputs, so a
  later instruction with two outputs (for example Power2Round or Decompose)
  uses `rs2_val = {dst2, dst1}`.
- The wrapper extracts each field from fixed bits, so the layout costs no
  logic.

Example, ADD with A = `0x03`, B = `0x85`, `dst` = `0x86`:

```
li      t0, 0x8503        # rs1_val = {B, A}
li      t1, 0x86          # rs2_val = {dst}
dil.add a0, t0, t1        # a0 = status
```

## 5. Polynomial arithmetic

### 5.1 Instructions

| # | Name | Inputs | Output | Operation (i = 0..255, all mod q) | Cycles<sup>[9]</sup> |
|---|---|---|---|---|---|
| 1 | NTT | `src` | `dst` (must equal `src`) | `src = NTT(src)`, in place | 304 |
| 2 | INTT | `src` (NTT domain) | `dst` (must equal `src`) | `src = INTT(src)`, in place, includes the 1/256 scaling | 296 |
| 3 | PWM | A, B (NTT domain) | `dst` | `dst[i] = A[i] * B[i]` | 73 |
| 4 | PWMACC | A, B, C (NTT domain) | `dst` | `dst[i] = C[i] + A[i] * B[i]` | 73 |
| 5 | ADD | A, B | `dst` | `dst[i] = A[i] + B[i]` | 73 |
| 6 | SUB | A, B | `dst` | `dst[i] = A[i] - B[i]` | 73 |

- Every instruction names an explicit destination slot. Sources are not
  overwritten unless the destination names them<sup>[1]</sup>.
- NTT and INTT run in place only, so `dst` must equal `src`<sup>[6]</sup>,
  because the RTL reads and writes the same RAM1 locations over its
  rounds<sup>[7]</sup>. The `dst` field stays in the encoding so a later
  out-of-place version needs no ISA change.
- INTT halves the value at every butterfly stage, so its result already
  includes the 1/256 scaling<sup>[7]</sup>.
- The multiply datapath reduces `A[i] * B[i]` (Barrett), adds `C[i]`, and
  subtracts q once, so every result is in [0, q)<sup>[7]</sup>.
  - At `d7c2534` the RTL has one multiply mode (MULT), which always adds
    C<sup>[7]</sup>.
  - At `21d4406` `operation_module` has PWMACC (mode 2) and PWM (mode 5,
    accumulator input forced to 0)<sup>[6][8]</sup>, so PWM and PWMACC share the 73-cycle MULT
    count.
- PWM and PWMACC are polynomial multiplication only when both operands are in
  the NTT domain. ADD and SUB are valid in either domain when both operands are
  in the same domain.
- A matrix-vector row uses PWM for the first product and PWMACC for the rest,
  for example `t_i = A_i0*s1_0 + ... + A_i(L-1)*s1_(L-1)`. A single product
  (`c*s1`, `c*s2`, `c*t0`, `c*t1`) uses PWM.
- No other alias is forbidden. ADD, SUB, PWM and PWMACC may write `dst = B`,
  because in the RTL every write trails the read of the same
  coefficient<sup>[7]</sup>. `dst = A` and `dst = C` cannot occur, because the
  bank rules (section 5.2) put them in different banks.

### 5.2 Bank rules

The accelerator's fixed mapping<sup>[2]</sup>:

| Instruction | Bank 1 | Bank 2 |
|---|---|---|
| NTT, INTT | `src`, `dst` | - |
| ADD, SUB, PWM | A | B, `dst` |
| PWMACC | A, C | B, `dst` |

- The swapped mapping exchanges bank 1 and bank 2.
- The instruction carries no `bank_swap` bit<sup>[5]</sup>. The wrapper
  derives the swap from the bank bit of the IDs: `swap = A[7]` (`src[7]` for
  NTT and INTT). The other IDs must then obey:

  | Instruction | Rule |
  |---|---|
  | NTT, INTT | `dst` in the same bank as `src` |
  | ADD, SUB, PWM | B and `dst` in the same bank, other than the bank of A |
  | PWMACC | C in the bank of A; B and `dst` in the other bank |

- An ID names the real location of its polynomial, so firmware cannot set a
  swap bit that contradicts the IDs.
- The RTL has no swap and runs NTT and INTT on RAM1 only<sup>[7]</sup>. The
  wrapper's swap exchanges the two RAMs for every instruction, so NTT and INTT
  with `src` in bank 2 use the same exchange.

Example, one row of a matrix-vector product (`'` marks bank 2):

```
PWM     t'  = A00 * s1_0'           # A in bank 1: no swap, dst in bank 2
PWMACC  t   = t' + A01' * s1_1      # A in bank 2: swap, dst in bank 1
PWMACC  t'  = t + A02 * s1_2'       # A in bank 1: no swap, dst in bank 2
```

Firmware therefore places matrix columns and vector entries in alternate
banks.

## 6. SHAKE

### 6.1 Operations

SHAKE runs as a sequence of operations on one context<sup>[3][6]</sup>:

| Operation | Effect | Descriptor fields used |
|---|---|---|
| INIT_ABSORB_128, INIT_ABSORB_256 | Initializes the context, stores the mode (SHAKE128 or SHAKE256) in it, and absorbs the input | `in_addr`, `in_len` |
| ABSORB | Absorbs one more segment into the context without re-initializing it | `in_addr`, `in_len` |
| FINALIZE | Finalizes the absorb phase | None |
| SQUEEZE | Writes exactly one rate block: 168 bytes for SHAKE128, 136 bytes for SHAKE256 | `out_addr` |

- Order per context: INIT_ABSORB, then ABSORB any number of times, then
  FINALIZE, then SQUEEZE any number of times. ABSORB and FINALIZE require an
  initialized context that is not finalized; SQUEEZE requires a finalized one.
- ABSORB, FINALIZE and SQUEEZE need no mode of their own, because INIT_ABSORB
  stores it in the context.
- ABSORB exists because `tr = H(pk)` and `μ = H(tr ‖ M')` can be longer than
  the byte array (M has any length), and the CPU cannot refill the array
  during a blocking CI<sup>[6]</sup>. Hùng adapts the Keccak core, which today
  takes the whole input as one stream of known length<sup>[4]</sup>.
- SQUEEZE is called again whenever more output is needed. For rejection
  sampling, firmware reads the block and calls SQUEEZE again if it still needs
  samples, so the total byte count need not be known in advance.
- The cycle counts of the SHAKE operations are not yet known.

### 6.2 Byte array and descriptors

- Input and output bytes live in one byte array inside the accelerator,
  `SHAKE_BUF_BYTES` long (section 3.2)<sup>[6]</sup>. There are no numbered
  buffers: firmware places inputs and outputs anywhere in the array, so the
  pieces of an input such as `K ‖ rnd ‖ μ` sit next to each other without a
  copy between buffers.
- A descriptor is an MMIO record of two words<sup>[6]</sup>:

  ```
  word 0: [15:0]  in_addr   byte address of the input in the array
          [31:16] in_len    input length in bytes
  word 1: [15:0]  out_addr  byte address where SQUEEZE writes its block
          [31:16] 0         reserved
  ```

- `in_addr` and `out_addr` must be multiples of 8, and `in_len` must be a
  multiple of 8 for every segment except the last one before FINALIZE. The
  Keccak core takes 64-bit words (`din[63:0]`)<sup>[8]</sup>, so the wrapper
  needs no byte shifter and keeps no partial word between ABSORB calls.
- The input and output ranges must lie inside `SHAKE_BUF_BYTES`.
- The accelerator side chooses `SHAKE_BUF_BYTES` (at most 64 KB, the reach of
  the 16-bit address fields)
  and `SHAKE_DESC_NUM` (at most 256). Both affect only BRAM, not correctness
  (O5).

### 6.3 Contexts

- The wrapper keeps the Keccak state per `ctx_id` (1600-bit state,
  absorb/squeeze position, mode, phase) in a context RAM and loads and stores
  it itself<sup>[3]</sup>, so a SHAKE256 call between SHAKE128 calls does not
  lose the SHAKE128 state. Firmware never saves or restores state.
- v0 has at least 2 contexts. One context runs at a time, because the
  instruction is blocking.

### 6.4 Flow

Generating A, s1 or s2:

```
CPU writes seed || nonce into the byte array
-> SHAKE INIT_ABSORB
-> SHAKE ABSORB for each further segment (long inputs only)
-> SHAKE FINALIZE
-> SHAKE SQUEEZE (168 or 136 bytes)
-> firmware rejection-samples
-> SHAKE SQUEEZE again while samples are missing
```

## 7. Configuration and external inputs

### 7.1 SETCFG

- SETCFG writes a configuration register inside the accelerator
  wrapper<sup>[6]</sup>. It is an instruction, not an MMIO store, so it
  returns a status, it is ordered with the other CIs on the same port, and it
  does not depend on the memory map.
- `sec_lvl` uses Hùng's codes: 2 = ML-DSA-44, 3 = ML-DSA-65,
  5 = ML-DSA-87<sup>[4]</sup>.
- After reset, `sec_lvl = ML-DSA-44`, so ML-DSA-44 firmware need not call
  SETCFG.
- An invalid level leaves the register unchanged.
- The wrapper drives `sec_lvl` to the engines that take it (decomposer,
  encoder/decoder, samplers). The six polynomial-arithmetic instructions and
  SHAKE do not depend on it.

### 7.2 External inputs

Besides the keys, the message and the signature (section 3), three values come
from outside the accelerator:

| Value | Size | Used by | Path into the accelerator |
|---|---|---|---|
| `sec_lvl` | 3 bits | Extension engines | SETCFG (section 7.1) |
| ξ | 32 bytes, random | KeyGen | Firmware writes it to the SHAKE byte array through MMIO, then calls INIT_ABSORB |
| `rnd` | 32 bytes, random (all zero for deterministic signing) | Sign | Same as ξ |

- Firmware obtains ξ and `rnd` outside the accelerator (a TRNG, or test
  vectors).
- Every other seed (ρ, ρ', K) and every sampled polynomial is derived from them
  with SHAKE.

## 8. Status word

`rd` receives one code<sup>[5][6]</sup>; bits [31:3] are 0.

| Code | Name | Condition |
|---|---|---|
| 0 | OK | The operation completed |
| 1 | `ERR_OP` | Unknown group or operation (section 4.2), an invalid SETCFG level (section 7.1), or a SHAKE operation out of order (section 6.1) |
| 2 | `ERR_RSVD` | An unused field of `rs1_val`/`rs2_val` is not 0 (section 4.3) |
| 3 | `ERR_ID` | A slot number is >= N (section 2.1), or a `ctx_id` or `descriptor_id` is past the number of contexts or `SHAKE_DESC_NUM` (section 6) |
| 4 | `ERR_BANK` | A bank rule is violated (section 5.2) |
| 5 | `ERR_ALIAS` | NTT or INTT with `dst` not equal to `src` (section 5.1) |
| 6 | `ERR_DESC` | A SHAKE descriptor breaks the alignment rule, or its input or output range reaches past `SHAKE_BUF_BYTES` (section 6.2) |
| 7 | - | Reserved |

- When several errors apply, the lowest non-zero code is returned, so one
  wrong instruction always gives the same code.
- An erroring instruction writes nothing: every slot, the SHAKE byte array,
  every SHAKE context and the configuration register keep their values.
- All checks depend only on `funct3`, `funct7`, the IDs and, for SHAKE, the
  descriptor and the phase of the context, so the wrapper decides before it
  starts the datapath, and the error returns within a few cycles.
- The status does not name the faulty operand.
- Cost (estimate, not synthesized): about 30-50 LUTs in the wrapper, and at
  most one extra cycle per instruction if Hùng registers the check result.

## 9. Core interface

- The CI waits in MEM, like a load waiting for its data<sup>[6]</sup>. While it
  waits, the whole pipeline stalls through the existing `mem_wait` path of the
  hazard control unit.
- Its result exists only after MEM, so, like a load, a CI in EX is a load-use
  producer: an instruction right behind it that reads its `rd` waits one bubble.
  The core decodes a CI as a word load, so the existing load rules cover it
  ([CI-A2](../decisions/dilithium-ci-mem-transaction.md)).
- The `dil_*` port connects the core and the wrapper, and replaces the
  `ci_cmd_*` port of CI ABI v1.

```
dil_req                core -> acc   request, held with its payload until gnt
dil_gnt                acc -> core   grant; a transfer is req && gnt on a rising edge
dil_group[6:0]         core -> acc   group, funct7 (section 4.2)
dil_op[2:0]            core -> acc   operation within the group, funct3 (section 4.2)
dil_src[31:0]          core -> acc   input operands, rs1_val (section 4.3)
dil_dst[31:0]          core -> acc   output operands, rs2_val (section 4.3)
dil_rvalid             acc -> core   response valid: the operation is done
dil_status[31:0]       acc -> core   status word (section 8), valid with rvalid
```

- The port follows the request and response phases of OBI, like the core's
  data port. The wrapper starts an operation on each transfer and captures the
  payload there, so one transfer is one instruction and the wrapper needs no
  flag of its own.
- The wrapper returns exactly one response per transfer, no earlier than the
  cycle after the transfer.
- `dil_gnt` does not depend combinationally on `dil_req` (`COMB_GNT = False`,
  as on the data port). The core is always ready for the response, so the port
  has no `rready`.
- The names use the accelerator's vocabulary, not CPU instruction fields, so
  the wrapper does not depend on the CPU encoding.
- `busy`/`done` stay internal to the wrapper.
- The CPU makes no MMIO access while a CI runs. This holds by construction,
  because the pipeline is stalled until `dil_rvalid`.

The core side is specified in [CI-A1](../decisions/dilithium-core-integration.md)
and [CI-A2](../decisions/dilithium-ci-mem-transaction.md), which amend BASE, core
top, control unit, decode stage, immediate generator, execute stage, memory
stage, data OBI controller and hazard control unit.

## 10. Samplers and extensions

- Hardware samplers go into v0 if they are ready in time; firmware samplers
  (ExpandA, ExpandS, ExpandMask, SampleInBall) are the
  fallback<sup>[5][6]</sup>.
- With the fallback, firmware turns SHAKE output into coefficients and writes
  them into slots through MMIO. A hardware sampler reads the SHAKE byte array
  directly, so the CPU no longer reads the intermediate bytes<sup>[3]</sup>.
- The fallback is kept because the sampler RTL is not yet verified against
  FIPS 204:
  - At `d7c2534`, `gen_a`, `gen_s` and `gen_c` were only partly FIPS
    204<sup>[7]</sup>.
  - At `21d4406`, Hùng moved them toward FIPS 204 (`expandmask_ext` takes a
    512-bit `tr` and `rnd`; `gen_c` takes `sec_lvl`) and added a Keccak
    core (`keccak_top` and related files)<sup>[8]</sup>. Neither is reviewed or tested against FIPS 204 yet
    (O2).
- Cost of the fallback (estimate, not measured): about 15-20 instructions per
  coefficient, so about 4,000-5,000 cycles per polynomial, against about 256
  cycles for the MMIO stores. Firmware ExpandA is expected to dominate KeyGen
  time.
- Hardware samplers write coefficients directly into a slot and remove that
  cost. Groups from `funct7 = 0000011` are reserved for them (section 4.2), so
  adding them changes no existing encoding.
- Whether the hardware sampler makes v0 depends on how long porting `gen_a` to
  FIPS 204 takes (O3).

## 11. Open items

| # | Item | Owner | Section |
|---|---|---|---|
| O1 | `BASE` and the region size, including the SHAKE window | Project authority | 3 |
| O2 | Review the Keccak core and samplers added at `21d4406` against sections 6 and 10 | Việt | 6, 10 |
| O3 | Time to port `gen_a` to FIPS 204 | Hùng | 10 |
| O4 | Internal NTT-domain layout: document it, and confirm by simulation that `STANDARD` everywhere gives correct NTT, PWM/PWMACC and INTT results | Hùng | 3.1 |
| O5 | Values of `SHAKE_BUF_BYTES` and `SHAKE_DESC_NUM` | Hùng | 6.2 |
| O6 | The IRQ extension has `BASE_CI` as parent and reuses the serialized-control protocol of the superseded ABI v1; it must define that protocol itself before IRQ is implemented | Việt | 1, 9 |

## 12. References

1. Việt and Hùng, discussion before 2026-12-04: whole-polynomial instructions,
   ID operands without DMA, explicit destination, blocking, status in `rd`,
   custom-1 with `funct3` and `funct7`, MMIO data access, banks fixed by role
   with a swap.
2. Hùng, proposal before 2026-12-04: the fixed bank mapping and a `bank_swap`
   bit. [5] replaces the `bank_swap` bit with the bank bit of each ID.
3. Hùng, chat, 2026-12-04: SHAKE design (operations, byte buffers in the
   accelerator, descriptors, per-context state, rate-block SQUEEZE), answering
   Việt's four SHAKE questions.
4. Hùng, chat, 2026-12-05: `sec_lvl` codes; agreement to ABSORB and to adapt the
   Keccak core.
5. Việt, design decisions, 2026-12-04: instruction set, ID width and layout, no
   `bank_swap` bit, operand layout, status codes 0-5, decode split, group-0
   `funct3` codes, sampler plan. Its `funct3`-family encoding is replaced by
   [6].
6. Việt, design decisions, 2026-12-05: group/operation encoding, SETCFG, SHAKE
   operation codes and ABSORB, in-place NTT and INTT, PWM with the accumulator
   forced to 0, MMIO windows and the NTT-domain layout, the SHAKE window, byte
   array and descriptor format, `ERR_DESC`, handshake and pipeline, sampler
   plan update.
7. Hùng, accelerator RTL, branch `feature/dilithium/basic-blocks` at
   `d7c2534` (2026-11-28).
8. Hùng, accelerator RTL, branch `feature/dilithium/custom-instruction` at
   `21d4406` (2026-12-05).
9. Cycle measurement: Verilator on [7], zetas set to 0, counted from `start` to
   `done`. Cycle counts only, results not checked; CPU issue and handshake
   cycles excluded.
10. NIST FIPS 204, Module-Lattice-Based Digital Signature Standard, 2024.
