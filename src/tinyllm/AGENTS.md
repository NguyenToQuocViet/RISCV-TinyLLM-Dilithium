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

- Match checks to the change. Documentation changes need diff, structure, link, and format checks, plus any task or deliverable checks. After the final relevant source, test, fixture, configuration, or selector change, rerun affected required checks.
- Record actual commands, backend/configuration, selectors, exit status, and outcomes; include seeds/timeouts when relevant. Map campaigns to every required testcase/subcase; names alone do not prove backend or coverage.
- Keep test oracles/reference computations independent. Never weaken accepted assertions, numerical tolerances, interfaces, timeout requirements, or coverage to obtain a pass. For RTL decisions, consider timing, area, power, numerical accuracy, and testability when relevant.
- Distinguish a violated criterion, missing checks or evidence, and a blocking dependency. Unexpected timeouts are not passes. Give evidence and useful diagnosis, identify what unblocks the task, and continue independent in-scope work.

### Compute-core progress in Stages 5–6

- When starting or resuming a compute-core milestone, read the [Stages 5–6 roadmap](docs/plans/compute_core_rtl.md#lộ-trình-hoàn-thiện-lõi) for the integration order and handoff criteria. Check the milestone row in the same plan, the applicable requirements and checks in the [verification plan](docs/plans/compute_core_verification.md), and the linked evidence in the [results log](docs/verification/compute_core_results.md).
- Use the [specification reading list](docs/plans/compute_core_rtl.md#đặc-tả-cần-đọc-theo-mốc) to help the owner understand the data path, control flow and block interfaces for a milestone. Review the applicable DRs, verification plan, subcases and evidence yourself. Summarize verification and link to the evidence when asked or when a finding affects an owner decision. The owner decides when implementation starts and approves changes to design and acceptance criteria.
- In each session that runs RTL tools, run `bash src/tinyllm/scripts/rtl_toolchain.sh info` from the repository root before the first RTL invocation and after switching tool installations. Use the same launcher for the run, and save its report with the evidence. Follow the [local toolchain setup](docs/verification/rtl_toolchain.md) and the verification plan when the installed versions differ from the reference environment.
- Before handing off work, update the affected rows in the RTL plan. Use the results log for the scope reviewed, outcome, decisions, open items, next step, and links to the run records. Update these existing files for each handoff. Mark a milestone accepted only when its applicable checks and handoff criteria have current evidence.
- Keep every subcase result in the run evidence at its actual integration level, configuration, and verified revision. Summarize related checks together in the results log and link to the detailed results. Reuse a run record when it supports several requirements. Use the traceability matrix and current evidence to assess DR coverage and record gaps that affect acceptance.
- Run tests and builds sequentially within the resource limits assigned to the account by the server.
- When a change invalidates evidence, flag the affected results as invalid, update affected milestone rows, and rerun the required checks. Keep prior executions for traceability.
