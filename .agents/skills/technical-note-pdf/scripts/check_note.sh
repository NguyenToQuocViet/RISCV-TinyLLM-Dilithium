#!/usr/bin/env bash
# Usage: check_note.sh <note.md> [note.pdf]
# Cảnh báo (không làm hỏng build) khi ghi chú nhiều chữ hơn ngân sách figure-first:
#   - mục có hình: <= 60 từ chữ; mục không có hình: <= 40 từ; mục đầu ("Ý chính"): <= 80 từ
#   - chú thích hình/bảng: <= 25 từ; mỗi mục có hình chính nên có ít nhất 1 tikzpicture/axis
#   - toàn ghi chú: <= 150 từ chữ trung bình mỗi trang (cần PDF); số trang: <= 12
# "Từ chữ" = chữ trong đoạn văn và gạch đầu dòng; không tính YAML, tiêu đề, khối
# ```...```, khối {=latex} (nhãn hình), dòng bảng Markdown.
set -euo pipefail
src="${1:?Usage: $0 <note.md> [note.pdf]}"
pdf="${2:-${src%.md}.pdf}"

report=$(awk '
function flush(   lim) {
  if (name == "") return
  total += words
  lim = (first ? 80 : (figs > 0 ? 60 : 40))
  if (words > lim) printf "CẢNH BÁO: mục \"%s\": %d từ chữ (tối đa %d, %s hình)\n", name, words, lim, figs
  else if (figs == 0 && !first && words > 0) printf "LƯU Ý: mục \"%s\" chưa có hình (%d từ)\n", name, words
}
BEGIN { yaml = 0; incode = 0; inlatex = 0; first = 1; name = "" }
NR == 1 && /^---[ \t]*$/ { yaml = 1; next }
yaml { if (/^(---|\.\.\.)[ \t]*$/) yaml = 0; next }
/^```/ {
  if (incode) { incode = 0; inlatex = 0 } else { incode = 1; inlatex = ($0 ~ /\{=latex\}/) }
  next
}
incode {
  if (inlatex) {
    if ($0 ~ /\\begin\{(tikzpicture|axis)\}/) figs++
    if (match($0, /\\caption\{.*/)) {
      c = substr($0, RSTART + 9); gsub(/\\[a-zA-Z]+|[{}$]/, " ", c); n = split(c, w, /[ \t]+/)
      nw = 0; for (i = 1; i <= n; i++) if (w[i] != "") nw++
      if (nw > 25) printf "CẢNH BÁO: chú thích dài %d từ (tối đa 25): %.50s...\n", nw, c
    }
  }
  next
}
/^#+[ \t]/ { flush(); if (name != "") first = 0; name = $0; sub(/^#+[ \t]+/, "", name); words = 0; figs = 0; next }
/^[ \t]*\|/ { next }
{ s = $0; gsub(/[#*`>\-]|\[|\]|\([^)]*\)/, " ", s); n = split(s, w, /[ \t]+/); for (i = 1; i <= n; i++) if (w[i] != "") words++ }
END { flush(); print "TOTAL " total + 0 }
' "$src" || true)
printf '%s\n' "$report" | grep -v '^TOTAL ' >&2 || true
total=$(printf '%s\n' "$report" | sed -n 's/^TOTAL //p')
echo "Tổng từ chữ: ${total:-?}" >&2

if [ -f "$pdf" ]; then
  pages=$( (python3 -c 'import sys,pymupdf; print(len(pymupdf.open(sys.argv[1])))' "$pdf" 2>/dev/null) \
           || grep -a -c '/Type */Page[^s]' "$pdf" || true )
  echo "Số trang: ${pages:-?}" >&2
  if [ -n "${total:-}" ] && [ "${pages:-0}" -gt 0 ] 2>/dev/null && [ $((total / pages)) -gt 150 ]; then
    echo "CẢNH BÁO: $((total / pages)) từ chữ/trang (tối đa 150): chuyển bớt chữ thành hình" >&2
  fi
  [ "${pages:-0}" -gt 12 ] 2>/dev/null && echo "CẢNH BÁO: ${pages} trang > 12; báo người dùng và chờ duyệt (xem SKILL.md)" >&2
fi
exit 0
