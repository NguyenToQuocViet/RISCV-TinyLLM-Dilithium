# Target Router

| Field | Value |
| --- | --- |
| Description | Routes the MEM transaction to the data OBI port or the `dil_*` port by the EX/MEM `ci`. |
| Last modified | 2026-12-08 |
| Status | Accepted by Việt on 2026-12-08 |
| Owner | Nguyễn Tô Quốc Việt |
| RTL | `rtl/target_router.sv`, module `target_router`, instance `mem_target_router` in `memory_stage`. The file does not exist yet. |
| Parent | [Memory stage](memory-stage.md) (MEM-D10, MEM-D11); [CI-A2](../decisions/dilithium-ci-mem-transaction.md) (decisions 4 and 5); [Data OBI controller](data-obi-controller.md); [Dilithium compute extension](dilithium-compute-extension.md#9-core-interface); [Five-stage BASE core](5-stage-baseline-core.md) (build profiles, OBI baseline configuration) |

## 1. Overview

- `target_router` connects the MEM transaction of `data_obi_controller` to the data OBI port or to the `dil_*` port, chosen by the EX/MEM `ci`.
- It exists only in `BASE_CI` ([MEM-D11](memory-stage.md#10-decisions-and-open-items)). In BASE the controller drives the data port directly.
- It drives the CI payload from EX/MEM fields, so the payload bypasses the request formatter ([TR-D4](#10-decisions-and-open-items)).
- It is purely combinational, because the controller holds the only transaction state.
- It does not decide ownership, outstanding state or `mem_wait`, and it does no formatting.
- It does not carry `addr`, `we`, `be`, `wdata` or `rready`, which go from the controller to the data port around it ([TR-D3](#10-decisions-and-open-items)).

## 2. Block Design

```text
                                     +-------------------------+
ctrl_req <- data_obi_controller      |                         | -> ctrl_gnt, ctrl_rvalid, ctrl_rdata (data_obi_controller)
ci, ci_funct3, ci_funct7,            |                         | -> data_req (data OBI subordinate)
  ex_result, store_data              |      target_router      | -> dil_req, dil_group, dil_op,
  <- memory_stage (EX/MEM)           |                         |      dil_src, dil_dst (Dilithium accelerator)
data_gnt, data_rvalid, data_rdata    |                         |
  <- data OBI subordinate            |                         |
dil_gnt, dil_rvalid, dil_status      |                         |
  <- Dilithium accelerator           |                         |
                                     +-------------------------+
```

## 3. Interface

- The router has 12 inputs and 9 outputs, and no clock, reset or parameter.
- Each prefix names one side: `ctrl_` faces the controller, `data_` the data OBI port and `dil_` the accelerator ([TR-D1](#10-decisions-and-open-items)).

| Signal | Dir | Width | Peer | Description |
| --- | --- | --- | --- | --- |
| `ctrl_req` | Input | 1 | `data_obi_controller` | Request of the MEM owner, before routing. |
| `ci` | Input | 1 | `memory_stage` | The EX/MEM instruction is a CI. |
| `ci_funct3` | Input | 3 | `memory_stage` | EX/MEM opaque CI operation. |
| `ci_funct7` | Input | 7 | `memory_stage` | EX/MEM opaque CI group. |
| `ex_result` | Input | `DATA_WIDTH` | `memory_stage` | EX/MEM `ex_result`, which is `rs1_val` for a CI. |
| `store_data` | Input | `DATA_WIDTH` | `memory_stage` | EX/MEM `store_data`, which is `rs2_val` for a CI. |
| `data_gnt` | Input | 1 | Data OBI subordinate | OBI address-phase grant. |
| `data_rvalid` | Input | 1 | Data OBI subordinate | OBI response valid. |
| `data_rdata` | Input | `DATA_WIDTH` | Data OBI subordinate | OBI response payload. |
| `dil_gnt` | Input | 1 | Dilithium accelerator | Grant of the CI request. |
| `dil_rvalid` | Input | 1 | Dilithium accelerator | Response valid: the operation is done. |
| `dil_status` | Input | `DATA_WIDTH` | Dilithium accelerator | Status word, valid with `dil_rvalid`. |
| `ctrl_gnt` | Output | 1 | `data_obi_controller` | Grant of the selected port. |
| `ctrl_rvalid` | Output | 1 | `data_obi_controller` | Response valid of the selected port. |
| `ctrl_rdata` | Output | `DATA_WIDTH` | `data_obi_controller` | Response word of the selected port. |
| `data_req` | Output | 1 | Data OBI subordinate | OBI request of a load or store. |
| `dil_req` | Output | 1 | Dilithium accelerator | Request of a CI. |
| `dil_group` | Output | 7 | Dilithium accelerator | Group ([extension section 4.2](dilithium-compute-extension.md#42-opcode-map)). |
| `dil_op` | Output | 3 | Dilithium accelerator | Operation within the group. |
| `dil_src` | Output | `DATA_WIDTH` | Dilithium accelerator | Input operands ([extension section 4.3](dilithium-compute-extension.md#43-operands)). |
| `dil_dst` | Output | `DATA_WIDTH` | Dilithium accelerator | Output operands. |

- The widths come from `riscv_pkg`, and the supported configuration is `DATA_WIDTH` 32.
- The `dil_*` names and widths come from the [Dilithium compute extension](dilithium-compute-extension.md#9-core-interface).

## 4. Internal Structure

- None, because the router has no sub-blocks.

## 5. State

- None, because the router is combinational. The `outstanding` bit of [data-obi-controller.md](data-obi-controller.md) is the only transaction state.

## 6. Behavior

- `ci` selects the port that carries the request and returns the handshake.

| Condition | `data_req` | `dil_req` | `ctrl_gnt` | `ctrl_rvalid` | `ctrl_rdata` |
| --- | --- | --- | --- | --- | --- |
| `ci` 0 | `ctrl_req` | 0 | `data_gnt` | `data_rvalid` | `data_rdata` |
| `ci` 1 | 0 | `ctrl_req` | `dil_gnt` | `dil_rvalid` | `dil_status` |

- The CI payload follows the EX/MEM fields in every cycle.

| Output | Value |
| --- | --- |
| `dil_group` | `ci_funct7` |
| `dil_op` | `ci_funct3` |
| `dil_src` | `ex_result` |
| `dil_dst` | `store_data` |

- `ci` alone selects, because `ctrl_req` already carries the instruction validity ([TR-D2](#10-decisions-and-open-items)).
- Every response belongs to the EX/MEM owner, because the controller allows one outstanding transaction.
- The port not selected sees a request of 0, and its grant and response do not reach the controller.
- A CI never requests on the data port, so its `ex_result`, which is not an address, never reaches the data subordinate with a request.
- The CI payload is meaningful only when `dil_req` is 1, so the router does not gate it ([TR-D4](#10-decisions-and-open-items)).

## 7. Timing and Control

- Every output is combinational in the same cycle, and the router adds no cycle to a transaction.
- No combinational loop passes through the router, because the controller's request depends only on `instruction_valid`, `mem_en` and `outstanding` ([data-obi-controller.md](data-obi-controller.md#6-behavior)).
- No path runs from `ctrl_req` to `ctrl_gnt` in the router, so the controller sees `COMB_GNT = False` when both ports obey it ([OBI baseline configuration](5-stage-baseline-core.md#obi-baseline-configuration)).
- `data_req` and `dil_req` depend only on `ctrl_req` and `ci`, which come from registered state, so no path runs from EX to either port.
- `dil_rvalid` reaches `mem_wait` and the hazard control unit through `ctrl_rvalid`, one 2:1 mux longer than the BASE path from `rvalid`.

### When valid

| Signal group | When valid |
| --- | --- |
| `data_req`, `dil_req`, `ctrl_gnt`, `ctrl_rvalid` | Every cycle |
| `dil_group`, `dil_op`, `dil_src`, `dil_dst` | When `dil_req` is 1 |
| `ctrl_rdata` | When `ctrl_rvalid` is 1 |

### Reset, stall, flush

| Event | Effect on this block |
| --- | --- |
| Reset | None of its own. Reset clears the EX/MEM valid, so `ctrl_req` is 0 and both requests are 0. |
| Stall | None of its own. A MEM wait holds EX/MEM, so `ci` and the payload stay stable until the response. |
| Flush | None. BASE never flushes EX/MEM ([HCU-D2](hazard-control-unit.md#10-decisions-and-open-items)). |

- The trace shows the hardest case: the port switches from a store to a CI, then to a load.
- Before edge 1, EX/MEM holds `S` (`sw a3, 0(s0)`) with no accepted request.
- ID/EX holds `C` (`dil.add a0, t0, t1`), and IF/ID holds `L` (`lw a4, 0(s1)`).

| Cycle | MEM owner | Inputs | Router outputs | After the edge |
| --- | --- | --- | --- | --- |
| 1 | `S`, `ci` 0 | `ctrl_req` 1; `data_gnt` 1 | `data_req` 1; `dil_req` 0; `ctrl_gnt` 1 | `outstanding` 1 |
| 2 | `S`, `ci` 0 | `ctrl_req` 0; `data_rvalid` 1 | `data_req` 0; `ctrl_rvalid` 1 | `S` in MEM/WB; `C` in EX/MEM; `L` in ID/EX |
| 3 | `C`, `ci` 1 | `ctrl_req` 1; `dil_gnt` 0; `data_gnt` 1 | `dil_req` 1; `data_req` 0; `ctrl_gnt` 0 | Unchanged; payload held |
| 4 | `C`, `ci` 1 | `ctrl_req` 1; `dil_gnt` 1 | `dil_req` 1; `ctrl_gnt` 1 | `outstanding` 1; the wrapper starts `C` |
| 5 | `C`, `ci` 1 | `ctrl_req` 0; `dil_rvalid` 1; `dil_status` 0 | `dil_req` 0; `ctrl_rvalid` 1; `ctrl_rdata` 0 | `C` in MEM/WB with its status; `L` in EX/MEM |
| 6 | `L`, `ci` 0 | `ctrl_req` 1; `data_gnt` 1 | `data_req` 1; `dil_req` 0; `ctrl_gnt` 1 | `outstanding` 1 |

- In cycle 3 the router hides `data_gnt`, so `C` is not accepted before `dil_gnt`.
- `C` is offered only after the response of `S`, and `L` only after the response of `C`, so the two ports never hold transactions together.

## 8. Assumptions and Corner Cases

- The router relies on four preconditions that it does not check, because it sees only its inputs.

| Assumption | Guaranteed by | If violated |
| --- | --- | --- |
| `ci` and the payload inputs stay stable while their instruction owns MEM | The hazard control unit, which holds EX/MEM during a MEM wait ([HCU section 6](hazard-control-unit.md#6-behavior)) | The payload changes before the grant, or a response goes to the wrong port. |
| At most one transaction is outstanding, and the EX/MEM instruction owns it | `data_obi_controller`, under `DATA_OUTSTANDING_MAX` 1 ([OBI baseline configuration](5-stage-baseline-core.md#obi-baseline-configuration)) | The response of an older instruction is routed by a younger `ci`. |
| The wrapper returns exactly one `dil_rvalid` per transfer, no earlier than the next cycle, and `dil_gnt` does not depend combinationally on `dil_req` | The accelerator wrapper ([extension section 9](dilithium-compute-extension.md#9-core-interface)) | A CI completes twice or never, or a long path runs from `dil_req` through the wrapper to the controller state. |
| The data subordinate follows the BASE OBI configuration | The data OBI subordinate ([BASE](5-stage-baseline-core.md#obi-response-validity-and-reset)) | As in BASE. |

| Case | Inputs | Result | Reason |
| --- | --- | --- | --- |
| Stray response on the other port | `ci` 0 with `dil_rvalid` 1, or `ci` 1 with `data_rvalid` 1 | `ctrl_rvalid` follows the selected port only; the stray response is lost | The router selects by `ci`, so only a checker on the raw port sees it ([memory-stage.md](memory-stage.md#9-verification)). |
| Bubble with an old `ci` | `instruction_valid` 0 in EX/MEM, `ci` 1 | Both requests 0; the handshake comes from the `dil_*` port | `ctrl_req` is 0, and the controller has no owner to complete. |
| Grant in the first cycle | `dil_req` 1 and `dil_gnt` 1 in the first MEM cycle of a CI | Transfer on that edge; the response comes no earlier than the next cycle | [CI-A2](../decisions/dilithium-ci-mem-transaction.md#traces) trace 3. |
| Reset while a CI runs | `rst_n` low after the `dil_*` transfer | `dil_req` 0 from reset on; the router keeps nothing | What the wrapper does with the operation is [CI-A2](../decisions/dilithium-ci-mem-transaction.md#open-items) open item 1. |

## 9. Verification

- No router test and no router RTL exist.
- The checks below are planned. Expected values follow from the tables in section 6.

| Requirement | Stimulus | Expected observation |
| --- | --- | --- |
| Data route (TR-D2) | `ci` 0, `ctrl_req` 1; different values on the `data_*` and `dil_*` inputs | `data_req` 1, `dil_req` 0; `ctrl_gnt`, `ctrl_rvalid` and `ctrl_rdata` equal the `data_*` inputs |
| CI route (TR-D2) | `ci` 1, `ctrl_req` 1; the same input values | `dil_req` 1, `data_req` 0; `ctrl_gnt`, `ctrl_rvalid` and `ctrl_rdata` equal `dil_gnt`, `dil_rvalid` and `dil_status` |
| No request | `ctrl_req` 0, with `ci` 0 and then 1 | `data_req` 0 and `dil_req` 0 |
| CI payload (TR-D4) | `ci` 1; `ci_funct7` `0000000`, `ci_funct3` `100`, `ex_result` `0x0000_8503`, `store_data` `0x0000_0086` | `dil_group` 0, `dil_op` 4, `dil_src` `0x0000_8503` with the low bits kept, `dil_dst` `0x0000_0086` |
| Response masking | `ci` 0 with only `dil_rvalid` 1; `ci` 1 with only `data_rvalid` 1 | `ctrl_rvalid` 0 in both |
| Grant independence | `ctrl_req` toggles; `ci`, `data_gnt` and `dil_gnt` fixed | `ctrl_gnt` does not change |
| Stateless | Any input sequence | Outputs depend only on the current inputs; no clock input exists |

- The payload vector is the ADD example of [extension section 4.3](dilithium-compute-extension.md#43-operands): A `0x03`, B `0x85`, `dst` `0x86`.
- A pass proves the routing only. The CI sequences in MEM are the memory-stage check "Target router (MEM-D10)".

## 10. Decisions and Open Items

| ID | Decision | Reason |
| --- | --- | --- |
| TR-D1 | The ports form three groups: `ctrl_` toward the controller, `data_` toward the data OBI port and `dil_` toward the accelerator. The payload inputs keep the stage port names. | One signal exists on two sides of the router, so a prefix names the side. `ctrl_` matches the memory-stage nets, and `data_` matches core top and CI-A2. |
| TR-D2 | `ci` alone selects the port, without `instruction_valid`. | `ctrl_req` already carries the validity, and with one outstanding transaction every response belongs to the EX/MEM owner. |
| TR-D3 | Only the request, grant, response valid and response word pass through the router. `addr`, `we`, `be`, `wdata` and `rready` go around it. | `data_req` is 0 for a CI, so the data payload carries no meaning then, and routing it adds muxes and no case. |
| TR-D4 | The CI payload comes from `ci_funct7`, `ci_funct3`, `ex_result` and `store_data`, not from the request formatter, and is not gated. | The request formatter clears the low two bits of `rs1_val`. The payload is meaningful only with `dil_req`, so gating adds logic and no case. |

- History: 2026-12-08 the Owner approved the outline, with the port prefixes, the `TR` ID prefix and selection by `ci` alone. The spec was drafted from CI-A2 decision 4 and accepted by Việt on 2026-12-08.
- Old ID map: none, because the file is new.
- Open items: none. CI-A2 open item 1 concerns the wrapper, not the router, because the router holds no state across reset.
