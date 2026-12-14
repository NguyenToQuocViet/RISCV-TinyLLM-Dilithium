#!/usr/bin/env python3
"""Kiểm tra, dựng hình và ghép các phần của một đặc tả thiết kế thành PDF.

Cách dùng (chạy từ bất kỳ đâu):
  build_spec.py <thư mục đặc tả>                  kiểm tra, dựng hình, dựng PDF các phần đã chốt
  build_spec.py <thư mục đặc tả> --parts 4,90     như trên, ghép thêm các phần được nêu dù chưa chốt
  build_spec.py <thư mục đặc tả> --check          chỉ kiểm tra và in trạng thái
  build_spec.py <thư mục đặc tả> --figures        chỉ dựng hình (để xem trong Markdown)

Phần chưa chốt được ghép theo --parts có dòng ghi trạng thái ngay dưới đề mục,
và trang bìa ghi rõ bản PDF gồm phần chưa chốt.

Thư mục đặc tả gồm: meta.yaml, các phần NN-ten.md, figures/<ten>.tex.
Đầu ra: figures/build/<ten>.pdf và .svg; build/<ten_pdf>.pdf.
Cần: pandoc 3.x, latexmk, xelatex, Python có pymupdf.
"""
import argparse
import datetime
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
LOGO = HERE.parent / "assets" / "hcmut.png"
STATUSES = ("nháp", "rà soát", "đã chốt")
LOCKED = "đã chốt"
PART_RE = re.compile(r"^\d{2}-[^/]+\.md$")
MARKERS = ("**Hỏi:**", "**Sửa:**", "**Mở:**", "**Đề xuất:**")
# Chú thích hình được chứa một cấp ngoặc vuông, ví dụ công thức $X[t, k]$.
IMG_RE = re.compile(r"!\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\(([^)\s]+)\)")
LINK_RE = re.compile(r"(?<!!)\[([^\]]+)\]\(([^)\s]+)\)")
FIG_IMG_RE = re.compile(r"^figures/build/([A-Za-z0-9_\-]+)\.svg$")
SVG_OPEN_RE = re.compile(r"(<svg\b[^>]*>)")
PANDOC_FROM = ("markdown+gfm_auto_identifiers+tex_math_dollars+pipe_tables"
               "+lists_without_preceding_blankline")


def env_with_texinputs(*dirs):
    env = os.environ.copy()
    env["PATH"] = f"{Path.home() / '.local/bin'}:{env.get('PATH', '')}"
    env["TEXINPUTS"] = ":".join([".", *(str(d) for d in dirs)]) + ":" + env.get("TEXINPUTS", "")
    return env


def parse_front(text):
    """Tách front matter dạng `khóa: giá trị` ở đầu file."""
    meta = {}
    if not text.startswith("---\n"):
        return meta, text
    end = text.find("\n---\n", 4)
    if end < 0:
        return meta, text
    for line in text[4:end].splitlines():
        if ":" in line and not line.lstrip().startswith("#"):
            k, v = line.split(":", 1)
            meta[k.strip()] = v.strip().strip('"').strip("'")
    return meta, text[end + 5:]


def gfm_slug(s):
    s = s.strip().lower()
    s = re.sub(r"[^\w\- ]", "", s)
    return s.replace(" ", "-")


def heading_slugs(body):
    slugs, in_code = [], False
    for line in body.splitlines():
        if line.startswith("```"):
            in_code = not in_code
        elif not in_code and re.match(r"^#{1,6}\s", line):
            slugs.append(gfm_slug(line.lstrip("#").strip()))
    return slugs


class Part:
    def __init__(self, path):
        self.path = path
        self.front, self.body = parse_front(path.read_text(encoding="utf-8"))
        self.status = self.front.get("trang_thai", "")
        self.date = self.front.get("ngay_chot", "")
        m = re.search(r"^# (.+)$", self.body, re.M)
        self.title = m.group(1).strip() if m else ""
        self.slugs = heading_slugs(self.body)

    @property
    def locked(self):
        return self.status == LOCKED


def repo_root(start):
    p = start.resolve()
    for q in [p, *p.parents]:
        if (q / ".git").exists():
            return q
    return p


def check(spec, parts):
    errors, warns = [], []
    by_name = {p.path.name: p for p in parts}
    for p in parts:
        where = p.path.name
        if p.status not in STATUSES:
            errors.append(f"{where}: trang_thai phải là một trong {STATUSES}, đang là '{p.status}'")
        if not p.title:
            errors.append(f"{where}: thiếu đề mục cấp 1 (# ...)")
        in_code = False
        for no, line in enumerate(p.body.splitlines(), 1):
            if line.startswith("```"):
                if p.locked and line.strip().startswith("```mermaid"):
                    errors.append(f"{where}:{no}: phần đã chốt còn hình nháp Mermaid")
                in_code = not in_code
                continue
            if in_code:
                continue
            if p.locked:
                for mk in MARKERS:
                    if mk in line:
                        errors.append(f"{where}:{no}: phần đã chốt còn đánh dấu {mk}")
            for _, src in IMG_RE.findall(line):
                m = FIG_IMG_RE.match(src)
                if p.locked and not m:
                    errors.append(f"{where}:{no}: hình '{src}' chưa phải hình TikZ ở figures/build/")
                if m and not (spec / "figures" / f"{m.group(1)}.tex").exists():
                    errors.append(f"{where}:{no}: thiếu nguồn figures/{m.group(1)}.tex")
            for _, target in LINK_RE.findall(line):
                if re.match(r"^[a-z]+:", target) or target.startswith("#"):
                    continue
                file, _, frag = target.partition("#")
                if PART_RE.match(file) and "/" not in file:
                    if file not in by_name:
                        errors.append(f"{where}:{no}: liên kết tới phần không tồn tại '{file}'")
                    elif frag and frag not in by_name[file].slugs:
                        warns.append(f"{where}:{no}: không thấy mục '#{frag}' trong {file}")
                elif not (p.path.parent / file).exists():
                    warns.append(f"{where}:{no}: không thấy tệp '{file}'")
        if p.locked and not p.date:
            errors.append(f"{where}: phần đã chốt phải có ngay_chot")
    return errors, warns


def build_figures(spec):
    figdir, outdir = spec / "figures", spec / "figures" / "build"
    sources = sorted(f for f in figdir.glob("*.tex") if not f.name.startswith("_")) if figdir.exists() else []
    if not sources:
        return []
    try:
        import pymupdf
    except ImportError:
        sys.exit("Thiếu thư viện pymupdf (pip install --user pymupdf)")
    outdir.mkdir(parents=True, exist_ok=True)
    tmp = spec / "build" / ".tmp" / "figures"
    tmp.mkdir(parents=True, exist_ok=True)
    # Dựng lại khi nguồn hình, kiểu chung hoặc chính script này thay đổi.
    style_time = max((HERE / "spec_style.tex").stat().st_mtime, Path(__file__).stat().st_mtime)
    built = []
    for src in sources:
        pdf, svg = outdir / f"{src.stem}.pdf", outdir / f"{src.stem}.svg"
        newest = max(src.stat().st_mtime, style_time)
        if pdf.exists() and svg.exists() and pdf.stat().st_mtime >= newest:
            continue
        wrapper = tmp / f"_wrap_{src.stem}.tex"
        wrapper.write_text(
            "\\documentclass[border=4pt]{standalone}\n\\usepackage{fontspec}\n"
            "\\input{spec_style.tex}\n\\begin{document}\n"
            f"\\input{{{src.as_posix()}}}\n\\end{{document}}\n", encoding="utf-8")
        r = subprocess.run(["xelatex", "-interaction=nonstopmode", "-halt-on-error", wrapper.name],
                           cwd=tmp, env=env_with_texinputs(HERE, figdir),
                           capture_output=True, text=True)
        if r.returncode != 0:
            log = (tmp / f"{wrapper.stem}.log").read_text(errors="replace")
            sys.exit(f"Lỗi biên dịch hình {src.name}:\n" + "\n".join(log.splitlines()[-25:]))
        shutil.copyfile(tmp / f"{wrapper.stem}.pdf", pdf)
        doc = pymupdf.open(pdf)
        # Nền trắng để hình đọc được khi trình xem Markdown dùng giao diện tối.
        image = SVG_OPEN_RE.sub(r'\1<rect width="100%" height="100%" fill="white"/>',
                                doc[0].get_svg_image(text_as_path=True), count=1)
        svg.write_text(image, encoding="utf-8")
        built.append(src.name)
    return built


def tex_escape(s):
    rep = {"\\": r"\textbackslash{}", "&": r"\&", "%": r"\%", "$": r"\$", "#": r"\#",
           "_": r"\_", "{": r"\{", "}": r"\}", "~": r"\textasciitilde{}", "^": r"\^{}"}
    return "".join(rep.get(c, c) for c in s)


def rewrite_part(p, spec, by_name, root, included):
    out, in_code, title_done = [], False, False
    for line in p.body.splitlines():
        if line.startswith("```"):
            in_code = not in_code
        if in_code or line.startswith("```"):
            out.append(line)
            continue

        def img(m):
            fm = FIG_IMG_RE.match(m.group(2))
            if fm:
                return f"![{m.group(1)}]({(spec / 'figures' / 'build' / (fm.group(1) + '.pdf')).as_posix()})"
            return m.group(0)

        def link(m):
            text, target = m.group(1), m.group(2)
            if re.match(r"^[a-z]+:", target) or target.startswith("#"):
                return m.group(0)
            file, _, frag = target.partition("#")
            if PART_RE.match(file) and file in by_name:
                q = by_name[file]
                if q.path.name in included:
                    return f"[{text}](#{frag or gfm_slug(q.title)})"
                return f"{text} (phần chưa chốt)"
            rel = os.path.relpath((p.path.parent / file).resolve(), root)
            return f"{text} (`\\nolinkurl{{{rel}}}`{{=latex}})"

        line = IMG_RE.sub(img, line)
        out.append(LINK_RE.sub(link, line))
        if not title_done and line.startswith("# "):
            title_done = True
            if not p.locked:
                out += ["", "```{=latex}", f"\\SpecPartStatus{{{tex_escape(p.status or '?')}}}", "```"]
    return "\n".join(out)


def vn_date(d):
    return f"ngày {d.day:02d} tháng {d.month:02d} năm {d.year}"


def build_pdf(spec, parts, meta, extra=()):
    root = repo_root(spec)
    tmp = spec / "build" / ".tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    by_name = {p.path.name: p for p in parts}
    chosen = [p for p in parts if p.locked or p.path.name in extra]
    included = {p.path.name for p in chosen}
    drafts = [p for p in chosen if not p.locked]

    fields = {
        "SpecTitle": meta.get("tieu_de", "Đặc tả thiết kế"),
        "SpecShortTitle": meta.get("tieu_de_ngan", meta.get("tieu_de", "Đặc tả thiết kế")),
        "SpecSubtitle": meta.get("phu_de", ""),
        "SpecAuthor": meta.get("nguoi_thuc_hien", ""),
        "SpecProject": meta.get("du_an", ""),
        "SpecSubsystem": meta.get("phan_he", ""),
        "SpecBuildDate": vn_date(datetime.date.today()),
        "SpecDraftNote": ("Bản làm việc, gồm phần chưa chốt: " + "; ".join(
            f"{p.title.split('.')[0]} ({p.status})" for p in drafts)) if drafts else "",
    }
    (tmp / "meta.tex").write_text("".join(
        f"\\newcommand{{\\{k}}}{{{tex_escape(v)}}}\n" for k, v in fields.items()), encoding="utf-8")

    if chosen:
        md = "\n\n".join(rewrite_part(p, spec, by_name, root, included) for p in chosen)
        r = subprocess.run(["pandoc", "-f", PANDOC_FROM, "-t", "latex", "--wrap=preserve",
                            "--syntax-highlighting=none", "-o", str(tmp / "body.tex")],
                           input=md, text=True, capture_output=True, env=env_with_texinputs())
        if r.returncode != 0:
            sys.exit("Lỗi pandoc:\n" + r.stderr)
    else:
        (tmp / "body.tex").write_text("\\section*{Chưa có phần nào được chốt}\n", encoding="utf-8")

    shutil.copyfile(HERE / "template.tex", tmp / "main.tex")
    shutil.copyfile(LOGO, tmp / "hcmut.png")
    r = subprocess.run(["latexmk", "-xelatex", "-interaction=nonstopmode", "-halt-on-error", "main.tex"],
                       cwd=tmp, env=env_with_texinputs(HERE), capture_output=True, text=True)
    log = (tmp / "main.log").read_text(errors="replace") if (tmp / "main.log").exists() else ""
    if r.returncode != 0:
        sys.exit("Lỗi LaTeX:\n" + "\n".join(log.splitlines()[-30:]))
    out = spec / "build" / meta.get("ten_pdf", "dac_ta.pdf")
    shutil.copyfile(tmp / "main.pdf", out)
    overfull = len(re.findall(r"^Overfull \\hbox", log, re.M))
    undef = len(re.findall(r"LaTeX Warning: (Reference|Hyper reference).*undefined", log))
    return out, overfull, undef


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("spec_dir")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--check", action="store_true", help="chỉ kiểm tra")
    g.add_argument("--figures", action="store_true", help="chỉ dựng hình")
    ap.add_argument("--parts", default="",
                    help="số phần ghép thêm dù chưa chốt, cách nhau bằng dấu phẩy, ví dụ 4,90")
    a = ap.parse_args()

    spec = Path(a.spec_dir).resolve()
    meta_file = spec / "meta.yaml"
    meta = parse_front("---\n" + meta_file.read_text(encoding="utf-8") + "\n---\n")[0] if meta_file.exists() else {}
    parts = [Part(f) for f in sorted(spec.glob("*.md")) if PART_RE.match(f.name)]
    extra = set()
    for num in filter(None, (x.strip() for x in a.parts.split(","))):
        hit = [p.path.name for p in parts if p.path.name.split("-", 1)[0] == f"{int(num):02d}"]
        if not hit:
            sys.exit(f"Không có phần số {num}")
        extra.update(hit)

    if a.figures:
        built = build_figures(spec)
        print("Đã dựng hình:", ", ".join(built) if built else "không có hình cần dựng lại")
        return

    errors, warns = check(spec, parts)
    for p in parts:
        print(f"  {p.path.name:<32} {p.status or '?':<9} {p.date}")
    for w in warns:
        print("Cảnh báo:", w)
    for e in errors:
        print("Lỗi:", e)
    if a.check:
        sys.exit(1 if errors else 0)
    if errors:
        sys.exit("Dừng: sửa các lỗi trên trước khi dựng PDF.")
    built = build_figures(spec)
    if built:
        print("Đã dựng hình:", ", ".join(built))
    out, overfull, undef = build_pdf(spec, parts, meta, extra)
    print(f"PDF: {out}")
    print(f"Overfull hbox: {overfull}; tham chiếu chưa giải quyết: {undef}")


if __name__ == "__main__":
    main()
