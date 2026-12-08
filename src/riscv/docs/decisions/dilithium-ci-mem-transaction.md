# CI-A2 — Dilithium CI as a MEM Transaction on the Shared Controller

**Status:** Accepted by Việt on 2026-12-08
**Type:** Microarchitecture decision (pipeline and accelerator-interface contract).
**Decision owner:** Nguyễn Tô Quốc Việt — RISC-V subsystem owner.
**Author:** Nguyễn Tô Quốc Việt
**Applies to:** [BASE build profiles and pipeline](../designs/5-stage-baseline-core.md), [Core top](../designs/core-top.md), [Control unit](../designs/control-unit.md), [Immediate generator](../designs/immediate-generator.md), [Execute stage](../designs/execute-stage.md), [Memory stage](../designs/memory-stage.md), [Data OBI controller](../designs/data-obi-controller.md), [Hazard control unit](../designs/hazard-control-unit.md), [Dilithium compute extension](../designs/dilithium-compute-extension.md) section 9.
**Supersedes:** Decisions 3, 4 and 5 of [CI-A1](dilithium-core-integration.md), the `mem_en = 0` of its decision 2, the wrapper start mark of its decision 7, and the `valid`/`ready` protocol of the `dil_*` port.
**Behavioral authority:** [Dilithium compute extension](../designs/dilithium-compute-extension.md) for the instructions; BASE and CI-A1 for everything this record does not change.

## Context: why

CI-A1 gives a CI its own path in MEM: glue that drives `dil_req_valid` from EX/MEM, holds `mem_wait`
until `dil_rsp_ready`, and muxes `dil_rsp_result` into `load_result`. It needs a new HCU input `ex_ci`, a
32-bit `ci_rs1` through EX/MEM, and a wrapper that remembers it has started an operation, because
`valid` may stay high across two back-to-back CIs (CI-A1 trace 2). The core and the wrapper then agree on
instruction boundaries only through that wrapper flag.

BASE already gives MEM the properties a CI transaction needs:

- MEM has one owner at a time, and no younger instruction passes an unresolved MEM wait.
- `DATA_OUTSTANDING_MAX = 1`: one accepted, incomplete transaction at most.
- `data_obi_controller` issues one request per owner, suppresses duplicates after the grant, and releases
  `mem_wait` only on the expected response.

A CI and a load or store therefore never need a controller transaction in the same cycle, and one
controller can serve both. No CI RTL exists yet, so the change costs contract text only.

## Decision

1. **Shared controller.** `data_obi_controller` carries the MEM transaction of a load, a store or a CI.
   Its `outstanding` bit is shared, and its logic does not change.
2. **Decode a CI as a word load.** In `BASE_CI`, a CUSTOM-1 word keeps `ci = 1`, `rs1_used = rs2_used =
   1`, `reg_write = 1`, `CF_NONE` and `wb_src = 1` from CI-A1, and now decodes `mem_en = 1`,
   `mem_write = 0`, `mem_type = MEM_WORD`, `alu_op = ALU_ADD`, `alu_src_a = ALU_A_RS1` and
   `alu_src_b = ALU_B_IMM`. Consequences that need no new rule:
   - The hazard control unit detects a CI in EX as a load (`ex_mem_en` 1, `ex_mem_write` 0); `ex_ci` is
     not needed.
   - Forwarding already excludes an EX/MEM producer with `wb_src = 1`.
   - WB selects `load_result`, which holds the status word.
   - The load formatter passes a `MEM_WORD` response unchanged, whatever `ex_result[1:0]` is.
   - The MEM type checker (MEM-D8) accepts `MEM_WORD` for a load.
3. **Operands from existing fields.** `ex_result` carries `rs1_val` as `rs1 + 0`, and `store_data`
   carries `rs2_val`. The [immediate generator](../designs/immediate-generator.md) fixes `imm = 0` for
   CUSTOM-1 in `BASE_CI`, which amends IMM-D1 for that opcode only. EX/MEM carries `ci`, `ci_funct3` and
   `ci_funct7` from CI-A1; `ci_rs1` is removed.
4. **Target router.** In `BASE_CI`, MEM adds a combinational leaf `target_router` (instance
   `mem_target_router`) between the controller and the two ports, selected by the EX/MEM `ci`:

   ```text
   data_req     = req & ~ci            dil_req    = req & ci
   data_addr, data_we, data_be, data_wdata = controller payload, as in BASE
   dil_group    = ci_funct7            dil_op     = ci_funct3
   dil_src      = ex_result            dil_dst    = store_data
   gnt          = ci ? dil_gnt    : data_gnt
   rvalid       = ci ? dil_rvalid : data_rvalid
   rdata        = ci ? dil_status : data_rdata
   ```

   The CI payload bypasses the request formatter. In BASE the router is not generated: the controller
   drives the data port directly and the `dil_*` outputs are constant 0 (MEM-D11 kept).
5. **OBI-style `dil_*` port.** The port follows the request and response phases of the data port, so the
   controller needs no adapter:

   | Signal | Direction | Meaning |
   | --- | --- | --- |
   | `dil_req` | core -> acc | Request; held with its payload until `dil_gnt` |
   | `dil_gnt` | acc -> core | Grant; a transfer is `dil_req && dil_gnt` on a rising edge |
   | `dil_group[6:0]` | core -> acc | Group (extension section 4.2) |
   | `dil_op[2:0]` | core -> acc | Operation within the group (extension section 4.2) |
   | `dil_src[31:0]` | core -> acc | Input operands, `rs1_val` (extension section 4.3) |
   | `dil_dst[31:0]` | core -> acc | Output operands, `rs2_val` (extension section 4.3) |
   | `dil_rvalid` | acc -> core | Response valid: the operation is done |
   | `dil_status[31:0]` | acc -> core | Status word (extension section 8), valid with `dil_rvalid` |

   - The wrapper starts an operation on each transfer and captures the payload there. It returns exactly
     one response per transfer, no earlier than the cycle after the transfer: a response on the transfer
     edge cannot complete the transaction (data OBI controller section 8).
   - `dil_gnt` does not depend combinationally on `dil_req` (`COMB_GNT = False`, as on the data link).
   - The core's response readiness is constant 1, so the port has no `rready`.
   - This replaces `dil_req_valid`, `dil_req_funct3`, `dil_req_funct7`, `dil_req_rs1`, `dil_req_rs2`,
     `dil_rsp_ready` and `dil_rsp_result`. The wrapper no longer needs a started flag.
   - Control signals keep the OBI names, because they follow the OBI handshake. Payload and response
     signals use the accelerator vocabulary of the extension, not CPU instruction fields: the router
     maps `ci_funct7`, `ci_funct3`, `rs1_val` and `rs2_val` onto them, so the wrapper does not depend
     on the CPU encoding and can serve another frontend, such as an MMIO driver, unchanged.

## Traces

Each trace lists the instruction in ID, EX, MEM and WB before the edge, and the control-table row of
`data_obi_controller` for the MEM owner. `C` is `dil.add a0, t0, t1`.

**Trace 1: one CI, grant delayed one cycle.**

| Cycle | ID, EX, MEM, WB | `outstanding` | Port | `mem_wait` | After the edge |
| --- | --- | --- | --- | --- | --- |
| 1 | -, -, `C`, - | 0 | `dil_req` 1, `dil_gnt` 0 | 1 | Unchanged; payload held |
| 2 | -, -, `C`, - | 0 | `dil_req` 1, `dil_gnt` 1 | 1 | `outstanding` 1; the wrapper starts `C` |
| 3 to n-1 | -, -, `C`, - | 1 | `dil_req` 0, `dil_rvalid` 0 | 1 | Unchanged |
| n | -, -, `C`, - | 1 | `dil_rvalid` 1 | 0 | `C` in WB with `dil_status` in `load_result`; `outstanding` 0 |

**Trace 2: two CIs back to back.** `C2` is `dil.sub a2, t2, t3`, independent of `C`.

| Cycle | ID, EX, MEM, WB | `outstanding` | Port | `mem_wait` | After the edge |
| --- | --- | --- | --- | --- | --- |
| 1 | -, `C2`, `C`, - | 1 | `dil_req` 0, `dil_rvalid` 1 | 0 | `C` in WB, `C2` in MEM; `outstanding` 0 |
| 2 | -, -, `C2`, `C` | 0 | `dil_req` 1, `dil_gnt` 1 | 1 | `outstanding` 1; the wrapper starts `C2` |

`dil_req` is 0 for the whole response wait of `C`, so each CI is exactly one transfer, and the wrapper
needs no flag to tell `C2` from `C`.

**Trace 3: fastest CI, an error status.** `E` is a CUSTOM-1 word with a reserved `funct3`.

| Cycle | ID, EX, MEM, WB | `outstanding` | Port | `mem_wait` | After the edge |
| --- | --- | --- | --- | --- | --- |
| 1 | -, -, `E`, - | 0 | `dil_req` 1, `dil_gnt` 1 | 1 | `outstanding` 1 |
| 2 | -, -, `E`, - | 1 | `dil_rvalid` 1, `dil_status` 1 (`ERR_OP`) | 0 | `E` in WB |

A CI owns MEM for at least two cycles, as a load or store does.

**Trace 4: a store right before a CI.** `S` is `sw a3, 0(s0)`.

| Cycle | ID, EX, MEM, WB | `outstanding` | Port | `mem_wait` | After the edge |
| --- | --- | --- | --- | --- | --- |
| 1 | -, `C`, `S`, - | 0 | `data_req` 1, `data_gnt` 1; `dil_req` 0 | 1 | `outstanding` 1 |
| 2 | -, `C`, `S`, - | 1 | `data_rvalid` 1 | 0 | `S` in WB, `C` in MEM |
| 3 | -, -, `C`, `S` | 0 | `dil_req` 1, `dil_gnt` 1 | 1 | The wrapper starts `C` |

`C` is offered only after the response of `S`. Whether the store is visible to the accelerator by then is
open item 2.

**Trace 5: a CI right before a load.** `L` is `lw a4, 0(s1)`.

| Cycle | ID, EX, MEM, WB | `outstanding` | Port | `mem_wait` | After the edge |
| --- | --- | --- | --- | --- | --- |
| n | -, `L`, `C`, - | 1 | `dil_rvalid` 1 | 0 | `C` in WB, `L` in MEM |
| n+1 | -, -, `L`, `C` | 0 | `data_req` 1, `data_gnt` 1; `dil_req` 0 | 1 | `outstanding` 1 |

**Trace 6: a reader of the CI destination.** `U` is `addi a1, a0, 1`.

| Cycle | ID, EX, MEM, WB | Events | After the edge |
| --- | --- | --- | --- |
| 1 | `U`, `C`, -, - | Load-use: `C` has `ex_mem_en` 1, `ex_mem_write` 0, `rd` `a0` read by `U` | `C` in MEM, bubble in EX, `U` held in ID |
| 2 | `U`, -, `C`, - | `dil_req` 1, `dil_gnt` 1, `mem_wait` 1 | Unchanged; `outstanding` 1 |
| 3 | `U`, -, `C`, - | `dil_rvalid` 1, `mem_wait` 0 | `C` in WB with the status, `U` in EX |
| 4 | -, `U`, -, `C` | `U` takes `a0` from MEM/WB forwarding | `U` in MEM |

## Alternatives

| Option | Why not selected |
| --- | --- |
| Keep CI-A1 (own glue, `valid`/`ready`) | The instruction boundary depends on a wrapper flag; HCU and EX/MEM grow (`ex_ci`, 32-bit `ci_rs1`) for state the load path already has. |
| Two controllers, one per port | Two transaction states that the pipeline must keep from overlapping, and the shared one-outstanding rule is no longer held by one bit. |
| Keep `valid`/`ready` and add an adapter to the controller | The adapter needs the started flag that this record removes, now inside the core. |
| Send the CI on the data OBI port as an addressed access | BASE forbids a responder from holding a normal control access until a long accelerator job finishes ([MMIO, FENCE, and integration obligations](../designs/5-stage-baseline-core.md#mmio-fence-and-integration-obligations)), and a 32-bit `wdata` cannot carry `rs1_val`, `rs2_val` and the operation code. |

## Consequences

- **Contracts changed** (each amended when this record is accepted; no edit before):

  | Contract | Change |
  | --- | --- |
  | BASE | Override table rows (decode, metadata, hold, admission, reset); load-use sentence (a CI is covered as a load); unresolved MEM wait (a MEM transaction on either port, released by its expected response); `DATA_OUTSTANDING_MAX` covers both ports together; common-top tie-off list with the new `dil_*` names |
  | `control-unit.md` | CUSTOM-1 class row: `mem_en` 1, `mem_write` 0, `mem_type` `MEM_WORD`, `alu_src_b` `ALU_B_IMM`; note under the row; P2-related text ("`mem_en` only for loads and stores") |
  | `immediate-generator.md` | IMM-D1: `imm = 0` for CUSTOM-1 in `BASE_CI` |
  | `execute-stage.md` | Remove `ci_rs1` and EX-D11; a CI is an ordinary ALU instruction in EX |
  | `memory-stage.md` | Four leaves in `BASE_CI`; ports: `ci_rs1` removed, `dil_*` renamed; MEM-D1 and MEM-D10 restated for the router; the stage keeps no logic of its own |
  | `target-router.md` | New leaf spec |
  | `data-obi-controller.md` | `mem_en` means "requires a MEM transaction"; in `BASE_CI` its OBI peer is the router; DOC-D1 boundary restated. No logic change |
  | `hazard-control-unit.md` | Remove `ex_ci`, HCU-D7 and the two CI check rows; P2 covers a CI through `mem_en` |
  | `core-top.md` | `dil_*` ports renamed; `ci_rs1` nets and the `hcu.ex_ci` consumer removed; `ex_mem_reg_ci` reaches only `mem_stage` |
  | `dilithium-compute-extension.md` | Section 9: protocol of decision 5; the `ex_ci` sentence removed |
  | CI-A1 | Status gains "decisions 3 to 5 superseded by CI-A2" |

- **Unchanged contracts.** Decode stage, forwarding unit, load formatter, request formatter, writeback
  stage, pipeline register, ALU.
- **Shared interface.** The `dil_*` protocol is shared with the accelerator side; Việt confirms it with
  Hùng.
- **Verification.**
  - The `BASE_CI` tests must monitor both raw ports: the router masks a `dil_rvalid` while a load owns MEM
    and a `data_rvalid` while a CI owns it, so the controller never sees such a response.
  - The `ex_result` of a CI is `rs1_val`, not an address, so it may look like a misaligned word load.
    The alignment checker that [memory-stage.md](../designs/memory-stage.md#9-verification) requires
    must exclude a valid `ci`, or check the data port instead of `mem_en`.
  - In BASE a CUSTOM-1 word is unsupported and retires as a no-op without an error. A CI test must load a
    sentinel, such as the reserved status 7, into `rd` before each CI, so that a swallowed CI is detected.
- **Cost.** Against CI-A1: EX/MEM 32 bits smaller (no `ci_rs1`), one HCU input fewer. MEM: two AND gates
  and a 2:1 mux of 34 bits (`gnt`, `rvalid`, `rdata`) in place of CI-A1's 32-bit `load_result` mux and
  two gates. Not synthesized.
- **Revisit** if a CI becomes non-blocking (launch and wait, completion by interrupt), or if MEM allows
  more than one outstanding transaction. Either one needs the CI separated from the controller again.

## Open items

| # | Item | Owner |
| --- | --- | --- |
| 1 | Reset while a CI runs: whether the wrapper aborts the operation or finishes it, and what state its slots, SHAKE contexts and configuration register hold afterwards. The data OBI controller only clears `outstanding` and cannot cancel accepted work. | Việt, Hùng |
| 2 | Extend the observer rule of [MMIO, FENCE, and integration obligations](../designs/5-stage-baseline-core.md#mmio-fence-and-integration-obligations) to the `dil_*` port: the MMIO bridge returns a store response only after the accelerator memory holds the data, so a CI that follows the store sees it. | Việt, project authority |
