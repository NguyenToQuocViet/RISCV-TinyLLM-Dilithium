# Phase 1 report guide for TinyLLM

Use the shared team report in [docs/report/](../../../docs/report/). The report
sources may live in a separate worktree. If the sources are absent here,
locate the existing report worktree or use the source supplied for the task.

Before writing, read [main.tex](../../../docs/report/main.tex),
[commands.tex](../../../docs/report/commands.tex), and the
[Vietnamese technical style](../../../.agents/skills/_shared/vietnamese-technical-style.md).
Use the relevant examples in the [Dilithium chapter](../../../docs/report/chapters/03-dilithium.tex)
to match the conventions for the material being edited. Read the TinyLLM
subsection in scope and the engineering sources it needs.

## Scope and readers

- The report covers phase 1 of the team's graduation project. The TinyLLM part presents what has been achieved on the `tinyllm` branch at the time of writing. Select the most important and representative content; do not transcribe the specification, plans or run records.
- The TinyLLM part is `\section{Bộ tăng tốc TinyLLM}`. Its entry [chapters/04-tinyllm.tex](../../../docs/report/chapters/04-tinyllm.tex) holds the section heading and `\input`s one file per subsection from `chapters/tinyllm/`. It targets 40–50 pages, figures and tables included.
- Readers are the instructor and the review council: computer-engineering lecturers who have not followed the project. Explain enough for them to follow each design choice.
- The report presents the work as engineering content: the problem, the method, the design, the results. Do not mention milestones, stages, roadmaps or other personal work plans of the author, and do not organize any section by them.
- Do not use internal identifiers: decision IDs (D01–D09), requirement IDs (DR-xx), assumption and boundary codes (S1–S6, B0–B6) or test-case IDs (such as 6A-01). Present their content, numbered in the report's own way when needed.
- Edit only TinyLLM content. Change shared files (`main.tex`, `preamble.tex`, `commands.tex`, `references.bib`) only as the TinyLLM part requires, without changing existing entries. Leave other members' chapters and the shared chapters (introduction, system integration, conclusion) unless the user assigns them.

## Sources and claims

- Take facts and numbers from [PLAN](PLAN.md#tiến-độ-và-công-việc-còn-lại), [DECISIONS](DECISIONS.md), the [numerical contract](design/numerical_contract.md), the [compute-core specification](design/compute_core/README.md), [verification evidence](verification/) and [quantization reports](../quantize/reports/). Recheck a milestone's status in the [RTL roadmap](plans/compute_core_rtl.md#lộ-trình-hoàn-thiện-lõi) before reporting it.
- State the level of every result next to it: Verilator functional simulation against the golden model; performance from simulation with the DDR model calibrated to S2; Vivado out-of-context synthesis on U200 under D09, before placement and routing; no VCU118 implementation or board run. Report unfavourable results, such as post-synthesis timing at 300 MHz, with the D07 interpretation instead of omitting them.
- Use [D07](DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm) for the specification status. D08 records the status of baseline comparisons. Describe related work qualitatively and claim no advantage over other designs without a measured comparison.
- Separate own work from adopted methods, for example SmoothQuant and integer-only inference, and cite the original sources. Read a source before citing it; [docs/papers/](papers/) holds the main ones.
- Do not change design, contract or evidence documents to suit the report. Report inconsistencies or missing evidence to the user.

## Outline

Agreed with the user on 2026-12-19. Page counts are targets. The skeleton files in `chapters/tinyllm/` hold the detailed headings and the figure plan; keep them consistent with this outline.

1. **Theoretical background** (about 6 pages): the decoder-only Transformer and SmolLM2-135M (RMSNorm, GQA, RoPE, SwiGLU FFN, shared embedding and LM head); autoregressive inference with prefill, decode and KV cache, including why decode is limited by memory bandwidth; the nonlinear functions and their hardware difficulties; quantization (PTQ, SmoothQuant, integer-only inference); two-dimensional PE arrays for matrix multiplication, described along two axes: which data stays in the PE (weight-, output- or input-stationary) and how operands reach the PEs (systolic passing between neighbours or broadcast). This lets the architecture place OS-G as output-stationary with register-tree broadcast and a shift-chain drain; do not present a pure systolic array as the target architecture. No DSP48E2 background: name the DSP48E2 only where the PE is described. No related-work subsection.
2. **Model quantization and the numerical contract** (about 9 pages): the evaluation method (FP32 reference, calibration, selection and heldout sets, PPL, PIQA and decode metrics, quality thresholds); the PTQ survey and why W8A12KV8 SmoothQuant was chosen; then how the numerical contract was completed step by step, from number formats, MAC and requantization to each nonlinear function, ending with the final quality on selection and heldout and the bit-exact golden model. Present one numerical contract that grows step by step. Do not name contract versions (v1, v1.x, v2.0) and do not describe superseded choices; for each nonlinear function present only the current algorithm and why it fits.
3. **Compute-core architecture and implementation** (about 20 pages, the main part): core boundary and interfaces with the system assumptions; block diagram; data and memory organization; the OS-G matrix engine (PE, feeders, drain, mapping of Linear, QK, PV and LM head); DMA and weight prefetch; the architecture of every post-processing and nonlinear block (requantization on drain, coefficient feed, entry reservation and write-back, RoPE, softmax, residual, RMSNorm, FFN and SiLU, embedding, argmax and logits); execution schedule and controller; RTL module hierarchy and parameterization. Use many figures and diagrams. The specification is far more detailed than the report needs: redraw, merge or simplify its figures so the reader understands the architecture, instead of reproducing each one. Leave out the resource-inference approach (D09), the specification-first process (D04) and the implementation milestones.
4. **Verification and evaluation** (about 9 pages): the method and environment (independent golden model, Verilator framework, DDR model and image); block and integration tests; full-core tests (prefill and decode over 30 layers, 512-token context, generation loop, error recovery); performance; Vivado synthesis (resources, DSP, BRAM and URAM mapping, timing); a summary table of what each level verifies. Organize by verification level and function, never by milestone.

## Format

Follow the conventions of the Dilithium chapter so the report reads as one document:

- **Headings.** `\subsection`, `\subsubsection` and `\paragraph` below the section, and `\mini{}` for small unnumbered headings. Prefix every label with `tinyllm-`, for example `sec:tinyllm-osg`, `fig:tinyllm-pe`, `tab:tinyllm-synth`, `eq:tinyllm-requant`, because the Dilithium chapter uses unprefixed labels.
- **Figures.** Inline TikZ, grayscale only, using the styles in `commands.tex` (`blk`, `blkw`, `blkg`, `blkd`, `scope`, `lbl`, `arr`, `darr`, `darrd`). Fit wide figures with `\resizebox{\linewidth}{!}{…}` or `adjustbox` with `max width=\linewidth`. Draw simple bar charts in TikZ with `black!65` fill. Specification figures must be redrawn to these styles. Screenshots, such as Vivado reports or waveforms, are PNG files under `figures/tinyllm/`. Use `\centering`, placement `[H]` or `[!tbp]`, and a caption that only states what the figure shows.
- **Tables.** `booktabs` rules, `\small`, `tabularx` with `@{}` edges and the `Y` and `L{…}` column types; caption and label above the body. Mark the selected configuration or the key result in bold.
- **Text.** Vietnamese number format: decimal comma and thousands dot (60.187; 26,12\%), `{,}` inside math. `\sig{}` for signals, modules and parameters, `\fn{}` for functions and file names, `\texttt{}` for tool options and log strings. Cross-reference with `\figref`, `\tabref`, `\secref`; cite with `\cite`. Use `algorithm` with `algpseudocode` for algorithms. Use `itemize` for parallel points and `enumerate` with a bold lead-in for steps; otherwise prefer argued paragraphs. Keep common English terms (pipeline, handshake, drain, requant, tile, prefill, decode, KV cache) and gloss each once. State inherited structures and own changes explicitly. Abbreviations are allowed when expanded at first use; do not add an abbreviation list. Do not write sentences that announce what a section or paragraph does, such as “Mục này trình bày…” or “Mục này xác định…”; start with the content itself.
- **Gaps.** Mark missing content with `\todo{}` or `\figplaceholder{}` and resolve or list them before handoff.

## Build and checks

- Build with `latexmk` inside `docs/report` (XeLaTeX through `.latexmkrc`, output `build/main.pdf`). Do not edit files in `build/`.
- Check the log for errors, undefined references or citations and overfull boxes on TinyLLM pages. Read the TinyLLM page range from `build/main.toc` against the page budget, and inspect changed pages in the PDF.
