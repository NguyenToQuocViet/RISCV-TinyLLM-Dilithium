#!/usr/bin/env bash
# Usage: build_note_pdf.sh <note.md> [output.pdf]
# Biên dịch ghi chú Markdown thành PDF dễ đọc bằng pandoc + xelatex.
set -euo pipefail

src="${1:?Usage: $0 <note.md> [output.pdf]}"
out="${2:-${src%.md}.pdf}"
PATH="$HOME/.local/bin:$PATH"

command -v pandoc >/dev/null || { echo "Thiếu pandoc (cần >= 3.x trong PATH hoặc ~/.local/bin)" >&2; exit 1; }
command -v xelatex >/dev/null || { echo "Thiếu xelatex" >&2; exit 1; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

pandoc "$src" -o "$out" \
  --from markdown+tex_math_dollars+pipe_tables+fenced_code_blocks \
  --pdf-engine=xelatex \
  --include-in-header="$here/header.tex" \
  --syntax-highlighting="$here/vs.theme" \
  --number-sections \
  -V documentclass=article -V fontsize=11pt \
  -V geometry:a4paper,margin=2.2cm \
  -V colorlinks=true -V linkcolor=black -V citecolor=blue -V urlcolor=blue \
  -V lang=vi
echo "$out"
"$here/check_note.sh" "$src" "$out" || true
