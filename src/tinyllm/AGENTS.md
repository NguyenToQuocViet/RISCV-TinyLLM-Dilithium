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
| Presentation slides | [docs/slides/AGENTS.md](docs/slides/AGENTS.md), [README](docs/slides/README.md) | [academic-slides](../../.agents/skills/academic-slides/SKILL.md) |
| Compute-core design specification | [README](docs/design/compute_core/README.md) | [design-spec](../../.agents/skills/design-spec/SKILL.md) |
| Phase 1 project report, TinyLLM part | [Phase 1 report](#phase-1-report) | — |

Load only the routes of the requested deliverables. Ordinary status responses and experiment logs do not trigger these routes.

## Phase 1 Report

Applies to the TinyLLM part of the shared team report in [docs/report/](../../docs/report/). Before writing, read [main.tex](../../docs/report/main.tex), [commands.tex](../../docs/report/commands.tex), the [Dilithium chapter](../../docs/report/chapters/03-dilithium.tex) as the format reference, and the [Vietnamese technical style](../../.agents/skills/_shared/vietnamese-technical-style.md).

### Scope and readers

- The report covers phase 1 of the team's graduation project. The TinyLLM part presents what has been achieved on the `tinyllm` branch at the time of writing. Select the most important and representative content; do not transcribe the specification, plans or run records.
- The TinyLLM part is `\section{Bộ tăng tốc TinyLLM}`. Its entry [chapters/04-tinyllm.tex](../../docs/report/chapters/04-tinyllm.tex) holds the section heading and `\input`s one file per subsection from `chapters/tinyllm/`. It targets 40–50 pages, figures and tables included.
- Readers are the instructor and the review council: computer-engineering lecturers who have not followed the project. Explain enough for them to follow each design choice.
- The report presents the work as engineering content: the problem, the method, the design, the results. Do not mention milestones, stages, roadmaps or other personal work plans of the author, and do not organize any section by them.
- Do not use internal identifiers: decision IDs (D01–D09), requirement IDs (DR-xx), assumption and boundary codes (S1–S6, B0–B6) or test-case IDs (such as 6A-01). Present their content, numbered in the report's own way when needed.
- Edit only TinyLLM content. Change shared files (`main.tex`, `preamble.tex`, `commands.tex`, `references.bib`) only as the TinyLLM part requires, without changing existing entries. Leave other members' chapters and the shared chapters (introduction, system integration, conclusion) unless the user assigns them.

### Sources and claims

- Take facts and numbers from [PLAN](docs/PLAN.md#tiến-độ-và-công-việc-còn-lại), [DECISIONS](docs/DECISIONS.md), the [numerical contract](docs/design/numerical_contract.md), the [compute-core specification](docs/design/compute_core/README.md), [verification evidence](docs/verification/) and [quantization reports](quantize/reports/). Recheck a milestone's status in the [RTL roadmap](docs/plans/compute_core_rtl.md#lộ-trình-hoàn-thiện-lõi) before reporting it.
- State the level of every result next to it: Verilator functional simulation against the golden model; performance from simulation with the DDR model calibrated to S2; Vivado out-of-context synthesis on U200 under D09, before placement and routing; no VCU118 implementation or board run. Report unfavourable results, such as post-synthesis timing at 300 MHz, with the D07 interpretation instead of omitting them.
- The specification is not frozen (D07) and there is no baseline comparison (D08). Describe related work qualitatively and claim no advantage over other designs without a measured comparison.
- Separate own work from adopted methods, for example SmoothQuant and integer-only inference, and cite the original sources. Read a source before citing it; [docs/papers/](docs/papers/) holds the main ones.
- Do not change design, contract or evidence documents to suit the report. Report inconsistencies or missing evidence to the user.

### Outline

Agreed with the user on 2026-12-19. Page counts are targets. The skeleton files in `chapters/tinyllm/` hold the detailed headings and the figure plan; keep them consistent with this outline.

1. **Theoretical background** (about 6 pages): the decoder-only Transformer and SmolLM2-135M (RMSNorm, GQA, RoPE, SwiGLU FFN, shared embedding and LM head); autoregressive inference with prefill, decode and KV cache, including why decode is limited by memory bandwidth; the nonlinear functions and their hardware difficulties; quantization (PTQ, SmoothQuant, integer-only inference); two-dimensional PE arrays for matrix multiplication, described along two axes: which data stays in the PE (weight-, output- or input-stationary) and how operands reach the PEs (systolic passing between neighbours or broadcast). This lets the architecture place OS-G as output-stationary with register-tree broadcast and a shift-chain drain; do not present a pure systolic array as the target architecture. No DSP48E2 background: name the DSP48E2 only where the PE is described. No related-work subsection for now; the user will reconsider it.
2. **Model quantization and the numerical contract** (about 9 pages): the evaluation method (FP32 reference, calibration, selection and heldout sets, PPL, PIQA and decode metrics, quality thresholds); the PTQ survey and why W8A12KV8 SmoothQuant was chosen; then how the numerical contract was completed step by step, from number formats, MAC and requantization to each nonlinear function, ending with the final quality on selection and heldout and the bit-exact golden model. Present one numerical contract that grows step by step. Do not name contract versions (v1, v1.x, v2.0) and do not describe superseded choices; for each nonlinear function present only the current algorithm and why it fits.
3. **Compute-core architecture and implementation** (about 20 pages, the main part): core boundary and interfaces with the system assumptions; block diagram; data and memory organization; the OS-G matrix engine (PE, feeders, drain, mapping of Linear, QK, PV and LM head); DMA and weight prefetch; the architecture of every post-processing and nonlinear block (requantization on drain, coefficient feed, entry reservation and write-back, RoPE, softmax, residual, RMSNorm, FFN and SiLU, embedding, argmax and logits); execution schedule and controller; RTL module hierarchy and parameterization. Use many figures and diagrams. The specification is far more detailed than the report needs: redraw, merge or simplify its figures so the reader understands the architecture, instead of reproducing each one. Leave out the resource-inference approach (D09), the specification-first process (D04) and the implementation milestones.
4. **Verification and evaluation** (about 9 pages): the method and environment (independent golden model, Verilator framework, DDR model and image); block and integration tests; full-core tests (prefill and decode over 30 layers, 512-token context, generation loop, error recovery); performance; Vivado synthesis (resources, DSP, BRAM and URAM mapping, timing); a summary table of what each level verifies. Organize by verification level and function, never by milestone.

Deferred:

- The TinyLLM introduction (problem, objectives, scope, place in the SoC, contributions) will be merged into the report-wide introduction in `chapters/01-introduction.tex`, which will introduce all three blocks and absorb the current “Tóm tắt” of the Dilithium chapter. Do not write an introduction subsection inside the TinyLLM part.
- Evaluation, limitations and the phase 2 direction will be written later; their position in the report is undecided.

### Format

Follow the conventions of the Dilithium chapter so the report reads as one document:

- **Headings.** `\subsection`, `\subsubsection` and `\paragraph` below the section, and `\mini{}` for small unnumbered headings. Prefix every label with `tinyllm-`, for example `sec:tinyllm-osg`, `fig:tinyllm-pe`, `tab:tinyllm-synth`, `eq:tinyllm-requant`, because the Dilithium chapter uses unprefixed labels.
- **Figures.** Inline TikZ, grayscale only, using the styles in `commands.tex` (`blk`, `blkw`, `blkg`, `blkd`, `scope`, `lbl`, `arr`, `darr`, `darrd`). Fit wide figures with `\resizebox{\linewidth}{!}{…}` or `adjustbox` with `max width=\linewidth`. Draw simple bar charts in TikZ with `black!65` fill. Specification figures must be redrawn to these styles. Screenshots, such as Vivado reports or waveforms, are PNG files under `figures/tinyllm/`. Use `\centering`, placement `[H]` or `[!tbp]`, and a caption that only states what the figure shows.
- **Tables.** `booktabs` rules, `\small`, `tabularx` with `@{}` edges and the `Y` and `L{…}` column types; caption and label above the body. Mark the selected configuration or the key result in bold.
- **Text.** Vietnamese number format: decimal comma and thousands dot (60.187; 26,12\%), `{,}` inside math. `\sig{}` for signals, modules and parameters, `\fn{}` for functions and file names, `\texttt{}` for tool options and log strings. Cross-reference with `\figref`, `\tabref`, `\secref`; cite with `\cite`. Use `algorithm` with `algpseudocode` for algorithms. Use `itemize` for parallel points and `enumerate` with a bold lead-in for steps; otherwise prefer argued paragraphs. Keep common English terms (pipeline, handshake, drain, requant, tile, prefill, decode, KV cache) and gloss each once. State inherited structures and own changes explicitly. Abbreviations are allowed when expanded at first use; do not add an abbreviation list. Do not write sentences that announce what a section or paragraph does, such as “Mục này trình bày…” or “Mục này xác định…”; start with the content itself.
- **Gaps.** Mark missing content with `\todo{}` or `\figplaceholder{}` and resolve or list them before handoff.

### Build and checks

- Build with `latexmk` inside `docs/report` (XeLaTeX through `.latexmkrc`, output `build/main.pdf`). Do not edit files in `build/`.
- Check the log for errors, undefined references or citations and overfull boxes on TinyLLM pages. Read the TinyLLM page range from `build/main.toc` against the page budget, and inspect changed pages in the PDF.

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
- Run independent tests and builds concurrently when available CPU, memory, and account limits permit. Give each job its own writable output directory and share prepared inputs read-only. Run dependent steps and jobs that conflict over writable files or require exclusive access to the same device in sequence.
- When a change invalidates evidence, flag the affected results in the evidence document, update the affected RTL roadmap rows, and rerun the required checks. Keep prior executions for traceability.
