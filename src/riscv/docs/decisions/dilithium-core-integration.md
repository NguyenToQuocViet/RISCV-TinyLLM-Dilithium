# CI-A1 — Dilithium CI in the Core Pipeline

**Status:** Accepted by Việt on 2026-12-08. Decisions 3 to 5, the `mem_en = 0` of decision 2 and the wrapper start mark of decision 7 are superseded by [CI-A2](dilithium-ci-mem-transaction.md).
**Type:** Microarchitecture decision (build profile and pipeline contract).
**Decision owner:** Nguyễn Tô Quốc Việt — RISC-V subsystem owner.
**Author:** Nguyễn Tô Quốc Việt
**Applies to:** [BASE build profiles and pipeline](../designs/5-stage-baseline-core.md), [Core top](../designs/core-top.md), [Control unit](../designs/control-unit.md), [Decode stage](../designs/decode-stage.md), [Execute stage](../designs/execute-stage.md), [Memory stage](../designs/memory-stage.md), [Hazard control unit](../designs/hazard-control-unit.md).
**Supersedes:** CI ABI v1 ([asynchronous accelerator control extension](../designs/asynchronous-accelerator-control-extension.md)) as the content of the `BASE_CI` profile.
**Behavioral authority:** [Dilithium compute extension](../designs/dilithium-compute-extension.md) for the instructions; BASE for everything this record does not change.

## Context: why

The [Dilithium compute extension](../designs/dilithium-compute-extension.md) defines 12 custom-1
instructions that the core sends to the accelerator on a new `dil_*` port, and states that a CI waits in
MEM like a load. Its section 9 lists the core contracts to amend. Three gaps appeared when those
contracts were read:

- **Profile.** The BASE profile matrix has `BASE`, `BASE_CI` (ABI v1, custom-0) and `BASE_CI_IRQ`. ABI v1
  is Proposed and not implemented, and the Dilithium extension had no profile.
- **Load-use.** A CI result exists only at the end of MEM, as a load result does. Forwarding already
  excludes an EX/MEM producer with `wb_src = 1`, but the hazard control unit detects load-use only from
  `mem_en` and `mem_write`. Without a change, an instruction right behind a CI reads a stale register
  (trace 1). The extension's sentence "forwarding and the HCU need no new case" is wrong.
- **Operand transport.** EX/MEM carries `ex_result` and `store_data` (forwarded `rs2`) but no forwarded
  `rs1`.

## Decision

1. **Profile.** `BASE_CI = 1` becomes the Dilithium CI profile: BASE plus the 12 instructions of the
   Dilithium extension, 50 operations. CI ABI v1 is dropped, and the `ci_cmd_*` ports of the common top
   are replaced by the `dil_*` port. Adding a new profile was rejected, because `BASE_CI` would then name
   a profile that is never built.
2. **Decode.** In `BASE_CI`, every word with `instruction[6:0] = 0101011` is a CI, whatever its `funct3`,
   `funct7`, `rs1`, `rs2` and `rd`, because the accelerator wrapper decodes the operation and returns
   `ERR_OP` for an unknown one. A CI decodes `ci = 1`, `rs1_used = rs2_used = 1`, `reg_write = 1`,
   `mem_en = 0`, `control_flow = CF_NONE` and `wb_src = 1`. Its `funct3` and `funct7` cross to MEM as
   `ci_funct3` and `ci_funct7`, an opaque operation code that no core stage interprets.
3. **Operand transport.** EX outputs `ci_rs1`, the forwarded `rs1`, as it outputs `store_data`, the
   forwarded `rs2`. EX/MEM carries `ci`, `ci_funct3`, `ci_funct7` and `ci_rs1`; `store_data` supplies
   `rs2_val`. Passing `rs1` through the ALU as `rs1 + 0` was rejected, because the immediate of a custom-1
   word is `any` and would need a new immediate rule.
4. **Load-use.** The hazard control unit takes `ex_ci` from ID/EX. A load-use exists when EX holds a
   valid load or a valid CI with a nonzero destination that ID reads. The priority table is unchanged.
5. **Wait and result.** In `BASE_CI`, MEM drives `dil_req_valid = instruction_valid & ci` from the
   registered EX/MEM state, raises `mem_wait` while `dil_req_valid` is 1 and `dil_rsp_ready` is 0, and
   places `dil_rsp_result` in `load_result` for a CI. WB and forwarding are unchanged, because both
   already treat `wb_src = 1` as a result that exists after MEM.
6. **Profile gating.** `control_unit`, `decode_stage` and `memory_stage` take the parameter
   `CORE_PROFILE`. In `BASE`, a custom-1 word stays unsupported, `ci` is constant 0, MEM generates no CI
   logic and the `dil_req_*` outputs are constant 0.
7. **Unchanged.** The core holds no CI state: the accelerator wrapper remembers that it has started an
   operation and clears that mark when it pulses `dil_rsp_ready` (extension section 9). A CI enters
   EX/MEM only after every older redirect has resolved in EX, so no wrong-path CI reaches the port.

## Traces

Each trace lists the instruction in ID, EX, MEM and WB before the edge. `C` is `dil.add a0, t0, t1`.

**Trace 1: a CI followed by a reader of its destination.** `U` is `addi a1, a0, 1`. The accelerator
pulses `dil_rsp_ready` in the second cycle of `dil_req_valid`.

| Cycle | ID, EX, MEM, WB | Events | After the edge |
| --- | --- | --- | --- |
| 1 | `U`, `C`, -, - | Load-use: `ex_ci` 1, `rd` `a0` read by `U` | `C` in MEM, bubble in EX, `U` held in ID |
| 2 | `U`, -, `C`, - | `dil_req_valid` 1, `dil_rsp_ready` 0, `mem_wait` 1 | Unchanged |
| 3 | `U`, -, `C`, - | `dil_rsp_ready` 1, `mem_wait` 0 | `C` in WB with the status in `load_result`, `U` in EX |
| 4 | -, `U`, -, `C` | `U` takes `a0` from MEM/WB forwarding; `C` retires | `U` in MEM |

Without decision 4, `U` enters EX in cycle 2. In cycle 3, the EX/MEM producer `C` has `wb_src = 1` and
is not forwarded, MEM/WB holds an older instruction, so `U` advances with the stale `a0` from ID.

**Trace 2: two CIs back to back.** `C2` is `dil.sub a2, t2, t3`, independent of `C`.

| Cycle | ID, EX, MEM, WB | Events | After the edge |
| --- | --- | --- | --- |
| 1 | -, `C2`, `C`, - | `dil_req_valid` 1 for `C`, `dil_rsp_ready` 1 | `C` in WB, `C2` in MEM |
| 2 | -, -, `C2`, `C` | `dil_req_valid` 1 for `C2`, with no low cycle between the two | The wrapper starts `C2` |

`dil_req_valid` stays high across the edge, so the wrapper must treat the cycle after a `dil_rsp_ready`
pulse as a new instruction (extension section 9).

**Trace 3: a CI behind a load that waits.** `L` is `lw a3, 0(s0)`.

| Cycle | ID, EX, MEM, WB | Events | After the edge |
| --- | --- | --- | --- |
| 1 | -, `C`, `L`, - | `data_rvalid` 0, `mem_wait` 1; `dil_req_valid` 0, because EX/MEM holds `L` | Unchanged |
| 2 | -, `C`, `L`, - | `data_rvalid` 1, `mem_wait` 0 | `L` in WB, `C` in MEM |
| 3 | -, -, `C`, `L` | `dil_req_valid` 1 for `C` | |

A CI and a load or store never own MEM together, and a CI request starts only from registered EX/MEM
state.

## Consequences

- **Contracts changed.**
  - BASE: profile matrix and its override table, common top ports, ID decode contract, ID/EX and EX/MEM
    state, forwarding, load-use and MEM-wait definitions.
  - `core-top.md`: the `dil_*` ports replace `ci_cmd_*`; new nets; the profile check expects profile 1 to
    elaborate once the CI RTL exists.
  - `control-unit.md`, `decode-stage.md`: the parameter, the `ci`, `ci_funct3` and `ci_funct7` outputs,
    the custom-1 class.
  - `execute-stage.md`: the `ci_rs1` output.
  - `memory-stage.md`: the parameter, the CI inputs, the `dil_*` port, the wait and the result mux.
  - `hazard-control-unit.md`: the `ex_ci` input and the load-use rule.
  - `dilithium-compute-extension.md`: section 1 (ABI v1 replaced) and section 9.
  - `asynchronous-accelerator-control-extension.md`: Superseded.
- **Unchanged contracts.** Pipeline register, forwarding unit, writeback stage, ALU, immediate generator.
- **Open.** The [IRQ extension](../designs/external-interrupt-extension.md) (Proposed) has `BASE_CI` as
  parent and reuses the ABI v1 serialized-control protocol for CSR and MRET. Before IRQ is implemented,
  it must define that protocol itself and restate its parent as this profile.
- **Changed with the RTL, not here.** `rtl/core_top.sv` and the exploratory tests (`xp_core_harness.py`,
  `xp_monitors.py`, `core_tieoff_cocotb.py`, `harness_selftest_cocotb.py`, `perf/tb_perf.cpp`) use the
  `ci_cmd_*` ports. The verification plan names them too: monitor M6 in `core-verification.md` and rows
  X-09, T-01 and T-02 of `VERIFICATION_PLAN.xlsx`, whose recorded results are Pass against `ci_cmd_*`.
  The plan rows change together with those tests, so that no Pass refers to a port the tests do not
  drive.
- **Cost.** EX/MEM grows by 43 bits (`ci`, 10 bits of operation code, 32 bits of `rs1`), ID/EX by 11
  bits. MEM adds one 2:1 mux on `load_result` and two gates. Not synthesized.
