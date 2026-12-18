# TinyLLM Agent Guide

Applies to `src/tinyllm/`; paths below are relative to this directory. Follow the [root guide](../../AGENTS.md) for project context, ownership, and working rules.

## TinyLLM Context

After root startup reading, read in order when TinyLLM work begins in a new session:

1. [docs/PROJECT.md](docs/PROJECT.md) — objectives, scope, and technical requirements.
2. [docs/PLAN.md](docs/PLAN.md) — milestones, completion criteria, and progress.
3. [docs/DECISIONS.md](docs/DECISIONS.md) — decisions, their status, and unresolved choices.
4. Relevant material in `docs/design/`, then task-specific source and verification evidence.

Consult notes, papers, and experiment reports as needed. Do not treat implementations or experiment results as accepted decisions or populate missing context files unless assigned.

## Deliverable Routing

Route automatically by the requested deliverable, including from a root session. Use these locations unless the user specifies another; read each applicable guide, README, and skill before working on that deliverable.

| Deliverable | Guide and workflow | Skill |
| --- | --- | --- |
| Academic report/thesis | [docs/report/AGENTS.md](docs/report/AGENTS.md), [README](docs/report/README.md) | [academic-report](../../.agents/skills/academic-report/SKILL.md) |
| Presentation slides | [docs/slides/AGENTS.md](docs/slides/AGENTS.md), [README](docs/slides/README.md) | [academic-slides](../../.agents/skills/academic-slides/SKILL.md) |
| Compute-core design specification | [README](docs/design/compute_core/README.md) | [design-spec](../../.agents/skills/design-spec/SKILL.md) |

Load both routes only when both deliverables are requested. Ordinary status responses and experiment logs do not trigger these routes.

## Numerical Contract

- Keep [the numerical contract](docs/design/numerical_contract.md) as the single complete document for the current version. When the contract version changes, edit the affected rules and the version in the title in place. Keep the filename stable and use Git history for previous versions. Do not create versioned copies or documents that only list changes.
- When the active candidate or contract version changes, search all of TinyLLM for the previous name, version, artifact paths and descriptions of the current configuration. Update every reference to the active configuration in the same change, including the [compute-core outline](docs/notes/spec_notes/compute_core_spec_outline.md), specification, plans, code, tests and generated outputs. Verify the candidate name against the runtime artifact's `config.json` and recheck for stale references. Preserve historical results, baselines and reproduction instructions with their original candidate and version.
- Follow [D03](docs/DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế) for evaluating numerical changes and recording selection evidence.

## Working Process

- One agent carries a task from investigation through implementation, verification, and self-review. Use subagents only when the user asks.
- For large or architectural changes, present a plan and wait for the user's approval before implementing.
- Material scope expansion or changes to approved requirements need a user decision.
- Self-review is not independent review; do not report it as one.
- Keep agent-specific instructions in agent guides and working documents. Describe engineering scope, decisions and acceptance criteria in the main project documents without assigning work to agents there.

## Verification and Evidence

- Before adding or changing tests or shared verification tooling, follow the [testbench layout, assertion placement and reuse rules](tb/README.md#tổ-chức-và-mở-rộng). Update the guide when shared verification infrastructure changes.
- Match checks to the change. Documentation changes need diff, structure, link, and format checks, plus any task or deliverable checks. After the final relevant source, test, fixture, configuration, or selector change, rerun affected required checks.
- Record actual commands, tool versions, backend/configuration, selectors, exit status, and outcomes; include seeds/timeouts when relevant. Map campaigns to every required testcase/subcase; names alone do not prove backend or coverage.
- Keep test oracles/reference computations independent. Never weaken accepted assertions, numerical tolerances, interfaces, timeout requirements, or coverage to obtain a pass. For RTL decisions, consider timing, area, power, numerical accuracy, and testability when relevant.
- Distinguish a violated criterion, missing checks or evidence, and a blocking dependency. Unexpected timeouts are not passes. Give evidence and useful diagnosis, identify what unblocks the task, and continue independent in-scope work.

### Compute-core progress in Stages 5–6

- When starting or resuming a compute-core milestone, read its row in the [Stages 5–6 roadmap](docs/plans/compute_core_rtl.md#lộ-trình-hoàn-thiện-lõi), its [verification plan](docs/plans/compute_core_verification.md), and the applicable [verification evidence](docs/verification/compute_core_evidence.md).
- Before writing compute-core RTL, read the [implementation rules](docs/plans/compute_core_rtl.md#quy-ước-hiện-thực) for static parameters and the [FPGA resource inference decision](docs/DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).
- Use the [specification reading list](docs/plans/compute_core_rtl.md#đặc-tả-cần-đọc-theo-mốc) to help the owner understand the data path, control flow and block interfaces for a milestone. Review the applicable DRs, checks and evidence yourself. Summarize verification and link to the evidence when asked or when a finding affects an owner decision. The owner decides when implementation starts and approves changes to design and acceptance criteria.
- Before implementation, use the [verification plan format](docs/plans/compute_core_verification.md#cách-bổ-sung-theo-mốc) for handoff criteria, stable case IDs, stimuli, expected results, and DR coverage. Apply approved changes to these criteria in the plan.
- After verification, update the [evidence and handoff record](docs/verification/compute_core_evidence.md#cách-cập-nhật-theo-mốc) using the same case IDs. Link current runs, verified configurations, any gaps, and deliverables. Keep run history in the run records. Update the affected RTL roadmap rows with the milestone status and links to the evidence. Mark a milestone accepted only when its applicable checks and handoff criteria have current evidence.
- Keep every subcase result in the run evidence at its actual integration level, configuration, and verified revision. Reuse a run record when it supports several requirements. Use the applicable DRs and current evidence to identify gaps that affect acceptance.
- Run tests and builds sequentially within the resource limits assigned to the account by the server.
- When a change invalidates evidence, flag the affected results in the evidence document, update the affected RTL roadmap rows, and rerun the required checks. Keep prior executions for traceability.
