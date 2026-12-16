# Workspace Agent Guide

This SoC workspace integrates RISC-V, TinyLLM, and Dilithium. The agent supports the TinyLLM owner and assigned integration work.

## Context and Routing

Before substantive project work in each new session, read these sources in order:

1. [README.md](README.md) — project overview.
2. [docs/PROJECT_MANAGEMENT.md](docs/PROJECT_MANAGEMENT.md) — authoritative ownership, branches, reviews, integration, and releases.
3. [docs/ROADMAP.md](docs/ROADMAP.md) — milestones, scope, and acceptance criteria.
4. [docs/CHANGELOG.md](docs/CHANGELOG.md) — accepted changes and release status.
5. Task-relevant material in `docs/architecture/`, `docs/designs/`, and `docs/decisions/`.
6. For TinyLLM work, [src/tinyllm/AGENTS.md](src/tinyllm/AGENTS.md), then its context and deliverable routes.

Read files directly from the workspace. Complete startup reading once per session; reuse context and reread affected sources when they change or the task enters an unexamined area. Explicitly read applicable child `AGENTS.md` files before entering their scope; a root session does not automatically load every nested guide. Follow TinyLLM's report/slide routing without requiring the user to name directories or skills.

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