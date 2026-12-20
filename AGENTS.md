# Workspace Agent Guide

This SoC workspace integrates RISC-V, TinyLLM, and Dilithium. The agent supports the TinyLLM owner and assigned integration work.

## Context and Routing

Determine the scope and deliverable from the request. Read the applicable child `AGENTS.md` before entering its scope. For TinyLLM, start with [src/tinyllm/AGENTS.md](src/tinyllm/AGENTS.md) and follow the route for the task, even from a root session. The user does not need to name a directory or skill.

Before editing, read the [core project rules](docs/PROJECT_MANAGEMENT.md#21-core-project-rules) and the policy sections that govern the change. Use the table to find the sources needed for the task.

| Task | Read |
| --- | --- |
| Project orientation | [README.md](README.md) |
| Ownership or a shared contract | [Ownership §4](docs/PROJECT_MANAGEMENT.md#4-ownership-và-development-boundary) and relevant material in `docs/architecture/`, `docs/designs/`, or `docs/decisions/`. |
| Branch, feature, or migration work | [Branch model §5](docs/PROJECT_MANAGEMENT.md#5-branch-model) and the applicable [feature or migration rules §8](docs/PROJECT_MANAGEMENT.md#8-feature). |
| Integration | [Integration branch policy §9](docs/PROJECT_MANAGEMENT.md#9-integration) and the applicable shared contract. |
| Commit or pull request | [Commit policy](docs/PROJECT_MANAGEMENT.md#19-commit-policy) or [pull request policy](docs/PROJECT_MANAGEMENT.md#11-pull-request-policy), as applicable. |
| Milestone scope or project acceptance | [ROADMAP.md](docs/ROADMAP.md) and, when changing it, [roadmap policy](docs/PROJECT_MANAGEMENT.md#18-roadmap-policy). |
| Accepted changes or release status | [CHANGELOG.md](docs/CHANGELOG.md) and, when changing it, [changelog policy](docs/PROJECT_MANAGEMENT.md#17-changelog-policy). |
| Release or hotfix | [Release and versioning §§12–18](docs/PROJECT_MANAGEMENT.md#12-release-pull-request), [ROADMAP.md](docs/ROADMAP.md), and [CHANGELOG.md](docs/CHANGELOG.md). For a hotfix, include [§10](docs/PROJECT_MANAGEMENT.md#10-hotfix). |

Read directly from the workspace. Open specific headings, tables, and linked sources before expanding to a whole file. Reuse material already read in the session. Read more when the task enters a new scope or a relevant source changes.

If sources are missing, empty, or inconsistent, identify the gap; do not infer accepted contracts from legacy code or scaffolds. Continue independent in-scope work and seek clarification only when the unresolved point materially affects the task.

## Ownership and Editing Boundaries

| Area | Authority |
| --- | --- |
| `src/tinyllm/` | Primary work area; follow its guide. |
| `src/riscv/`, `src/dilithium/` | Read/review only, including during integration. Do not add, edit, move, or delete any files. Report issues with location, evidence, impact, and a recommendation for the owner. |
| `src/interconnect/`, `src/common/`, `src/soc/` | Edit only when assigned, with established ownership and applicable system contracts/review. |
| Root files and `docs/` | Edit only content relevant to the assigned task and governing policies. |

Other subsystem guides do not grant editing authority. Shared interfaces, memory maps, interconnect, interrupts, clock/reset relationships, and changes affecting multiple subsystems require project architect review. For integration, distinguish TinyLLM, shared-area, and other-owner responsibilities; proposals are not accepted contracts. Agent reviews do not replace project approvals.

## Working Rules

- Before editing, inspect the branch, `git status`, and relevant diffs; identify the task baseline and pre-existing changes.
- For work with this user, use `tinyllm` by default for TinyLLM-only work and create a new branch only when the user explicitly requests one. This is a user-specific instruction for the agent, not a change to project policy in `docs/PROJECT_MANAGEMENT.md`. Follow the applicable project branch policy for other work; do not develop or push directly to `main` or `develop`. Do not commit, push, merge, tag, or release unless assigned.
- When making a commit, use only the single subject line required by the project commit convention; do not add a body, trailers, or other supplementary commit-message content. Do not list the agent as a co-author.
- Verify with supported, task-appropriate build, lint, simulation, or tests. Review all task changes against the baseline, including committed, untracked, and ignored files as applicable.
- For documentation changes, inspect the diff, links, and formatting and run `git diff --check`; separately check files outside Git's diff. State any verification gaps.

## Background Runs

- Start authorized, long-running, non-interactive commands (e.g. model evaluations, simulations, synthesis, regression suites) in the background as soon as their inputs are ready and the session can track completion. Keep short or interactive commands in the foreground.
- Retain the job handle and output. Continue independent work while the job runs. Keep its inputs stable and serialize work that would conflict over files, hardware, or resource limits.
- If no independent work remains, wait for completion in the same turn. Prefer completion notifications or blocking waits over frequent polling. Check the exit status and expected results, then resume dependent work automatically. Diagnose failures and timeouts before proceeding. Do not end the turn with required jobs pending unless the user asks for a handoff.
