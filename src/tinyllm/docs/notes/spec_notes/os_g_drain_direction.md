---
title: "Xả kết quả mảng OS-G: theo hàng hay theo cột"
date: 2026-12-04
---

```{=latex}
\usetikzlibrary{decorations.pathreplacing,patterns}
\tikzset{
  pe/.style={draw=hcmutdark!55, fill=hcmutblue!10, line width=0.4pt},
  peoff/.style={draw=neutralgray!70, fill=white, dashed, line width=0.4pt},
  warr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=hcmutblue, line width=0.7pt},
  aarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentteal!85!black, line width=0.7pt},
  oarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentamber!85!black, line width=0.8pt},
  karr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=hcmutdark, line width=0.6pt},
  thin/.style={draw=neutralgray!45, line width=0.2pt},
  mat/.style={draw=hcmutdark, line width=0.5pt},
  lbl/.style={font=\footnotesize, text=hcmutdark, align=center, inner sep=1pt},
  sub/.style={font=\footnotesize, text=neutralgray, align=center, inner sep=1pt},
  atxt/.style={font=\footnotesize, text=accentteal!65!black, align=center, inner sep=1pt},
  otxt/.style={font=\footnotesize, text=accentamber!60!black, align=center, inner sep=1pt},
  rtxt/.style={font=\footnotesize, text=accentred, align=center, inner sep=1pt},
  ttl/.style={font=\footnotesize\bfseries, text=hcmutdark, align=center},
  blk/.style={draw=hcmutdark, fill=hcmutblue!10, rounded corners=2pt, font=\footnotesize, text=hcmutdark, align=center, inner sep=3pt},
  mem/.style={draw=accentteal!80!black, fill=accentteal!10, line width=0.4pt},
  memhi/.style={draw=accentamber!85!black, fill=accentamber!45, line width=0.6pt},
  brc/.style={decorate, decoration={brace, amplitude=3pt}, draw=hcmutdark, line width=0.5pt},
}
```

# Ý chính

- Khi một tile xong, mỗi PE chép tổng của nó sang **thanh ghi đệm** rồi tính ngay tile kế. Các thanh ghi đệm nối thành chuỗi để đẩy kết quả ra ngoài. Có hai cách nối:
  - **Xả theo hàng**: chuỗi chạy dọc từng cột. Mỗi chu kỳ ra một hàng của tile, tức 64 giá trị. Một tile xả trong 9 chu kỳ.
  - **Xả theo cột**: chuỗi chạy ngang từng hàng. Mỗi chu kỳ ra một cột của tile, tức 9 giá trị qua 9 **làn**. Một tile xả trong 64 chu kỳ.
- Trong mảng, hai cách tốn như nhau: 576 thanh ghi đệm 32 bit. Chúng khác nhau ở **dạng dòng dữ liệu ra**, và dạng này quyết định khối hậu xử lý cùng cách ghi vào bộ nhớ.
- Mỗi cách có cái giá riêng; hình và bảng ở mục 7 liệt kê đủ. Ghi chú này **đề xuất xả theo cột**. Lý do chính: khối hậu xử lý chỉ cần 9 làn, và mỗi làn là một hàng (token hoặc head), khớp với nơi kết quả được dùng tiếp. Mọi phép đặt trên đường xả đều nhân lên theo số làn (xem [os_g_on_the_fly.pdf](os_g_on_the_fly.pdf)).
- Giả định: mảng $9 \times 64$ ([đặc tả, phần 4](../../design/compute_core/04-matmul-os-g.md)); prefill attention theo **cách B** (9 hàng là 9 head của một token, đề xuất, chưa chốt); điểm QK, Q và context là signed 8 (`config.formats`). Số liệu là ước tính, *suy ra* từ các giả định này.

Màu trong hình: xanh dương là mảng và phép tính; vàng cam là kết quả và đường xả; xanh ngọc là bộ nhớ; đỏ là chỗ phải chờ hoặc xung đột. Mảng vẽ 8 cột thay cho 64.

# Hai cơ chế xả

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\cw{0.4}\def\ch{0.3}\def\gg{0.14}
\newcommand{\arr}{%
  \foreach \m in {0,...,8}{\pgfmathsetmacro{\y}{-(\m*\ch+floor(\m/3)*\gg)}%
    \foreach \n in {0,...,7}{\draw[pe] (\n*\cw+0.03,\y-0.03) rectangle ++(\cw-0.06,-\ch+0.06);}}}
% ---------- (a) theo hàng
\begin{scope}
\node[ttl] at (1.6,0.5) {(a) Xả theo hàng};
\arr
\foreach \n in {0,...,7} \draw[oarr] (\n*\cw+\cw/2,-0.06) -- (\n*\cw+\cw/2,-3.35);
\node[otxt, anchor=north] at (1.6,-3.4) {64 cổng ra ở đáy mảng\\mỗi chu kỳ: 1 hàng = 64 giá trị};
\begin{scope}[shift={(4.25,-0.55)}]
  \node[sub, anchor=south] at (0.8,0.05) {thứ tự ra};
  \fill[accentamber!75] (0,0) rectangle (1.6,-0.18);
  \fill[accentamber!30] (0,-0.18) rectangle (1.6,-0.36);
  \draw[thin, xstep=0.2, ystep=0.18] (0,0) grid (1.6,-1.62);
  \draw[mat] (0,0) rectangle (1.6,-1.62);
  \node[sub, anchor=east] at (-0.02,-0.09) {ck 1};
  \node[sub, anchor=east] at (-0.02,-0.85) {$\vdots$};
  \node[sub, anchor=east] at (-0.02,-1.53) {ck 9};
\end{scope}
\end{scope}
% ---------- (b) theo cột
\begin{scope}[shift={(8.5,0)}]
\node[ttl] at (1.6,0.5) {(b) Xả theo cột};
\arr
\foreach \m in {0,...,8}{\pgfmathsetmacro{\y}{-(\m*\ch+floor(\m/3)*\gg)-\ch/2}
  \draw[oarr] (0.06,\y) -- (3.6,\y);}
\node[otxt, anchor=north] at (1.6,-3.4) {9 làn ra ở mép phải\\mỗi chu kỳ: 1 cột = 9 giá trị};
\begin{scope}[shift={(4.25,-0.55)}]
  \node[sub, anchor=south] at (0.8,0.3) {thứ tự ra};
  \fill[accentamber!75] (0,0) rectangle (0.2,-1.62);
  \fill[accentamber!30] (0.2,0) rectangle (0.4,-1.62);
  \draw[thin, xstep=0.2, ystep=0.18] (0,0) grid (1.6,-1.62);
  \draw[mat] (0,0) rectangle (1.6,-1.62);
  \node[sub, anchor=south, font=\scriptsize] at (0.1,0) {1};
    \node[sub, anchor=south, font=\scriptsize] at (0.9,0) {$\cdots$};
  \node[sub, anchor=south, font=\scriptsize] at (1.5,0) {64};
  \node[sub, anchor=north] at (0.8,-1.65) {(ck)};
\end{scope}
\end{scope}
\end{tikzpicture}
\captionof{figure}{Hai cách nối chuỗi thanh ghi đệm. (a) Chuỗi chạy dọc mỗi cột, kết quả ra ở đáy: mỗi chu kỳ một hàng của tile, 9 chu kỳ hết tile. (b) Chuỗi chạy ngang mỗi hàng, kết quả ra ở mép phải: mỗi chu kỳ một cột của tile, 64 chu kỳ hết tile. Ô tô đậm: ra ở chu kỳ 1; ô tô nhạt: chu kỳ 2.}\label{fig:co-che}
\end{minipage}\par\medskip
```

Hàng của tile là token (Linear prefill) hoặc head (QK, PV). Cột của tile là một đầu ra của Linear, một key (QK) hoặc một chiều của head (PV). Vì vậy:

- Xả theo hàng cho ra **trọn một vector**: 64 đầu ra của một token, hoặc 64 điểm của một head.
- Xả theo cột cho ra **cùng một vị trí của 9 vector**: mỗi làn luôn là một token hoặc một head.

# Nhịp xả và khối hậu xử lý

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\u{0.05}
\newcommand{\tl}[4]{\draw[draw=hcmutdark, fill=hcmutblue!18, rounded corners=1pt] (#1*\u,#3-0.17) rectangle (#2*\u,#3+0.17); \node[lbl] at ({(#1+#2)/2*\u},#3) {#4};}
\newcommand{\drh}[3]{\draw[draw=accentamber!85!black, fill=accentamber!55] (#1*\u,#3-0.28) rectangle (#2*\u,#3+0.28);}
\newcommand{\drc}[4]{\draw[draw=accentamber!85!black, fill=accentamber!25] (#1*\u,#3-0.1) rectangle (#2*\u,#3+0.1); \node[otxt, font=\scriptsize] at ({(#1+#2)/2*\u},#3) {#4};}
% ---- (a) QK
\begin{scope}
\node[ttl, anchor=west] at (-3.0,0.75) {(a) QK: mỗi tile 64 chu kỳ};
\node[lbl, anchor=east] at (-0.15,0) {mảng};
\tl{0}{64}{0}{QK tile 1}\tl{64}{128}{0}{QK tile 2}\tl{128}{192}{0}{QK tile 3}
\node[lbl, anchor=east] at (-0.15,-0.75) {xả theo hàng};
\drh{64}{73}{-0.75}\drh{128}{137}{-0.75}
\node[otxt, anchor=west, font=\scriptsize] at (73*\u,-0.6) {64/ck trong 9 ck};
\node[sub, anchor=west, font=\scriptsize] at (73*\u,-0.9) {rồi nghỉ 55 ck};
\node[lbl, anchor=east] at (-0.15,-1.45) {xả theo cột};
\drc{64}{128}{-1.45}{9/ck, 64 ck}\drc{128}{192}{-1.45}{9/ck, 64 ck}
\node[sub, anchor=west] at (9.9,-0.75) {dư 55 ck};
\node[rtxt, anchor=west] at (9.9,-1.45) {vừa khít, dư 0};
\end{scope}
% ---- (b) PV ngắn
\begin{scope}[shift={(0,-3.05)}]
\node[ttl, anchor=west] at (-3.0,0.75) {(b) Cách B, token $t = 19$: PV chỉ có $L = 20$ chu kỳ};
\node[lbl, anchor=east] at (-0.15,0) {mảng};
\node[sub, anchor=east] at (-0.15,-0.32) {(xả theo hàng)};
\tl{0}{64}{0}{QK($t{+}1$)}\tl{64}{84}{0}{PV($t$)}\tl{84}{148}{0}{QK($t{+}2$)}
\drh{64}{73}{-0.75}\drh{84}{93}{-0.75}
\node[otxt, anchor=west, font=\scriptsize] at (94*\u,-0.75) {không phải chờ};
\node[lbl, anchor=east] at (-0.15,-1.6) {mảng};
\node[sub, anchor=east] at (-0.15,-1.92) {(xả theo cột)};
\tl{0}{64}{-1.6}{QK($t{+}1$)}\tl{64}{84}{-1.6}{PV($t$)}
\fill[pattern=north east lines, pattern color=accentred] (84*\u,-1.77) rectangle (128*\u,-1.43);
\draw[accentred, line width=0.6pt] (84*\u,-1.77) rectangle (128*\u,-1.43);
\node[rtxt, fill=white, inner sep=1pt, font=\scriptsize] at (106*\u,-1.6) {chờ 44};
\tl{128}{192}{-1.6}{QK($t{+}2$)}
\drc{64}{128}{-2.25}{xả QK($t{+}1$)}\drc{128}{192}{-2.25}{xả PV($t$)}
\end{scope}
% ---- (c) hậu xử lý
\begin{scope}[shift={(0,-6.9)}]
\node[ttl, anchor=west] at (-3.0,0.95) {(c) Khối hậu xử lý cần có (QK cần trung bình 9 giá trị mỗi chu kỳ)};
\node[blk, minimum width=1.6cm] (ah) at (-1.6,0) {mảng};
\draw[oarr] (ah.east) -- node[above, otxt]{64} ++(0.9,0) node[right, blk, fill=accentamber!20, draw=accentamber!85!black] (pa) {64 làn};
\node[sub, anchor=west] at ($(pa.east)+(0.15,0)$) {hoặc};
\node[blk, fill=accentamber!20, draw=accentamber!85!black, anchor=west] (gb) at ($(pa.east)+(0.9,0)$) {đổi độ rộng\\64 $\rightarrow$ 16};
\draw[oarr] (gb.east) -- ++(0.5,0) node[right, blk, fill=accentamber!20, draw=accentamber!85!black] {16 làn};
\node[sub, anchor=north] at (2.6,-0.45) {xả theo hàng: 64 làn ngồi không 86\% thời gian,\\hoặc xả 1 hàng mỗi 4 ck qua 16 làn (36 ck mỗi tile)};
\node[blk, minimum width=1.6cm] (ac) at (8.3,0) {mảng};
\draw[oarr] (ac.east) -- node[above, otxt]{9} ++(0.9,0) node[right, blk, fill=accentamber!20, draw=accentamber!85!black] {9 làn};
\node[sub, anchor=north] at (9.4,-0.45) {xả theo cột:\\khớp đúng nhu cầu QK};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Nhịp tính và nhịp xả (1 mm = 2 chu kỳ). (a) QK: xả theo hàng ra một cụm 64 giá trị mỗi chu kỳ rồi nghỉ; xả theo cột ra đều 9 giá trị mỗi chu kỳ và vừa khít thời gian của tile kế. (b) Tile ngắn hơn 64 chu kỳ: với xả theo cột, PV($t$) xong lúc QK($t{+}1$) còn đang xả, nên mảng phải chờ. (c) Cụm 64 giá trị buộc khối hậu xử lý rộng 64 làn, hoặc phải có bộ đổi độ rộng.}\label{fig:nhip}
\end{minipage}\par\medskip
```

| Phép | Kết quả mỗi tile | Chu kỳ mỗi tile | Trung bình mỗi chu kỳ |
|---|---|---|---|
| Linear prefill | $9 \times 64$ | 576 (down 1.536) | 1,0 (down 0,375) |
| Linear, LM head decode | $3 \times 64$ | 576 | 0,33 |
| QK | $9 \times 64$ | 64 | **9** |
| PV, $L$ key | $9 \times 64$ | $L$ | $576 / \max(L, 64)$ khi xả theo cột |

: Nhu cầu xả, theo [kế hoạch phần 4, đợt 5](compute_core_part4_batches.md#đợt-5-xả-kết-quả). QK quyết định độ rộng khối hậu xử lý.

Giá phải chờ của xả theo cột ở (b): mỗi token $t < 63$ chờ $63 - t$ chu kỳ, tổng 2.016 chu kỳ mỗi layer. Với 30 layer là khoảng 0,2 ms trên 344 ms prefill. Khi decode với $L < 64$, mảng chờ tối đa 63 chu kỳ mỗi layer; decode đã bị DDR giới hạn nên khoảng chờ này bị che.

# Đầu ra đi vào bộ nhớ

## Điểm QK sang PV

PV cần mỗi chu kỳ **9 hàng tại cùng một key** $l$. Xả theo cột tạo đúng thứ đó.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\tw{0.28}\def\th{0.2}
\newcommand{\tile}{%
  \draw[thin, xstep=\tw, ystep=\th] (0,0) grid (8*\tw,-9*\th); \draw[mat] (0,0) rectangle (8*\tw,-9*\th);
  \node[sub, anchor=east, font=\scriptsize] at (-0.02,-0.5*\th) {head 0};
  \node[sub, anchor=east, font=\scriptsize] at (-0.02,-8.5*\th) {head 8};
  \node[sub, anchor=south, font=\scriptsize] at (3.5*\tw,0) {64 key, khối $b$};}
% ---- (a) theo cột
\begin{scope}
\node[ttl, anchor=west] at (-1.2,0.75) {(a) Xả theo cột};
\fill[accentamber!60] (2*\tw,0) rectangle (3*\tw,-9*\th);
\tile
\node[otxt, anchor=north] at (2.5*\tw,-9*\th-0.05) {key $l$};
\draw[oarr] (8*\tw+0.15,-0.9) -- (3.2,-0.9);
\node[otxt, anchor=south] at (2.75,-0.9) {9 byte};
% memory: words of 9 cells
\foreach \w in {0,...,5}{
  \ifnum\w=2 \def\st{memhi}\else\def\st{mem}\fi
  \foreach \c in {0,...,8}{\draw[\st] (3.3+\c*0.18,-\w*0.27) rectangle ++(0.18,-0.22);}}
\node[atxt, anchor=south] at (4.11,0.05) {bộ đệm điểm};
\node[sub, anchor=north] at (4.11,-1.65) {từ = 9 head tại 1 key};
\node[sub, anchor=west, font=\scriptsize] at (4.95,-0.65) {key $l$};
\draw[aarr] (5.75,-0.65) -- node[above, atxt]{đọc 1 từ} (7.4,-0.65);
\foreach \r in {0,...,8}{\draw[aarr, line width=0.5pt] (7.5,-\r*0.17+0.05) -- (7.85,-\r*0.17+0.05);
  \draw[pe] (7.88,-\r*0.17+0.12) rectangle ++(0.5,-0.14);}
\node[lbl, anchor=west] at (8.45,-0.65) {9 hàng của PV\\ở chu kỳ $l$};
\node[otxt, anchor=west] at (10.9,-0.65) {ghi 1 từ, đọc 1 từ;\\không cần chuyển vị};
\end{scope}
% ---- (b) theo hàng
\begin{scope}[shift={(0,-3.5)}]
\node[ttl, anchor=west] at (-1.2,0.75) {(b) Xả theo hàng};
\fill[accentamber!60] (0,-3*\th) rectangle (8*\tw,-4*\th);
\tile
\draw[oarr] (8*\tw+0.15,-1.25) -- (3.2,-1.25);
\node[otxt, anchor=north] at (2.75,-1.3) {64 byte};
% 9 banks, mỗi bank vài từ 64 key
\foreach \bk in {0,...,8}{
  \foreach \w in {0,...,2}{
    \ifnum\bk=3 \ifnum\w=1 \def\st{memhi}\else\def\st{mem}\fi \else\def\st{mem}\fi
    \draw[\st] (3.3+\w*0.62,-\bk*0.19) rectangle ++(0.58,-0.15);}}
\node[atxt, anchor=south west] at (3.3,0.05) {9 bank, mỗi head một bank};
\node[sub, anchor=north] at (4.2,-1.75) {từ = 64 key của 1 head};
\draw[aarr] (5.25,-0.8) -- node[above, atxt, font=\scriptsize]{9 từ / 64 ck} (6.9,-0.8);
\foreach \r in {0,...,8}{\draw[mem] (7.0,-\r*0.17+0.05) rectangle ++(0.75,-0.13);
  \draw[aarr, line width=0.5pt] (7.78,-\r*0.17-0.015) -- (8.05,-\r*0.17-0.015);}
\node[atxt, anchor=north] at (7.4,-1.5) {9 thanh ghi hàng\\(64 byte mỗi hàng)};
\node[lbl, anchor=west] at (8.1,-0.65) {dịch 1 key\\mỗi chu kỳ};
\node[otxt, anchor=west] at (10.9,-0.65) {làm được, thêm 9 bank\\và 9 thanh ghi hàng};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Đường điểm QK sang cạnh trái của PV. (a) Xả theo cột: một cột của tile là 9 điểm tại key $l$, đúng một từ mà PV đọc ở chu kỳ $l$. (b) Xả theo hàng: một hàng là 64 điểm của một head; PV phải nạp 9 thanh ghi hàng từ 9 bank rồi dịch dần. Bộ đệm điểm tối đa $9 \times 512$ byte trong cả hai cách.}\label{fig:diem}
\end{minipage}\par\medskip
```

## K cache và context

K cache lưu chuyển vị: mỗi từ chứa 64 key tại một chiều $d$. Context ở cách B là 9 head của một token, và đi tiếp vào Linear O.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\tw{0.24}\def\th{0.17}
\newcommand{\tile}[2]{%
  \draw[thin, xstep=\tw, ystep=\th] (0,0) grid (8*\tw,-9*\th); \draw[mat] (0,0) rectangle (8*\tw,-9*\th);
  \node[sub, anchor=east, font=\scriptsize] at (-0.02,-4.5*\th) {#1};
  \node[sub, anchor=south, font=\scriptsize] at (4*\tw,0) {#2};}
\newcommand{\kblk}{%
  \foreach \d in {0,...,7}{\draw[mem] (0,-\d*0.2) rectangle (3.0,-\d*0.2-0.16);}
  \node[atxt, anchor=south] at (1.5,0.02) {K cache, khối 64 key};
  \node[sub, anchor=east, font=\scriptsize] at (-0.02,-0.08) {$d = 0$};
  \node[sub, anchor=east, font=\scriptsize] at (-0.02,-1.48) {$d = 63$};}
% ---- (a) K, theo cột
\begin{scope}
\node[ttl, anchor=west] at (-1.0,0.8) {(a) K, xả theo cột};
\fill[accentamber!60] (2*\tw,0) rectangle (3*\tw,-9*\th);
\tile{9 token}{64 chiều $d$}
\draw[oarr] (8*\tw+0.1,-0.75) -- (2.75,-0.75);
\begin{scope}[shift={(3.1,0)}]\kblk
\fill[accentamber!70] (1.2,-0.4) rectangle (1.62,-0.56);\draw[accentamber!85!black] (1.2,-0.4) rectangle (1.62,-0.56);
\node[otxt, anchor=north] at (1.5,-1.65) {1 lần ghi 9 byte vào 1 từ};
\end{scope}
\end{scope}
% ---- (b) K, theo hàng
\begin{scope}[shift={(8.4,0)}]
\node[ttl, anchor=west] at (-1.0,0.8) {(b) K, xả theo hàng};
\fill[accentamber!60] (0,-3*\th) rectangle (8*\tw,-4*\th);
\tile{9 token}{64 chiều $d$}
\draw[oarr] (8*\tw+0.1,-0.75) -- (2.75,-0.75);
\begin{scope}[shift={(3.1,0)}]\kblk
\foreach \d in {0,...,7}{\fill[accentamber!80] (1.34,-\d*0.2) rectangle (1.4,-\d*0.2-0.16);}
\node[otxt, anchor=north] at (1.5,-1.65) {64 lần ghi 1 byte};
\end{scope}
\end{scope}
% ---- (c) context, theo cột
\begin{scope}[shift={(0,-3.1)}]
\node[ttl, anchor=west] at (-1.0,0.8) {(c) Context (cách B), xả theo cột};
\fill[accentamber!60] (2*\tw,0) rectangle (3*\tw,-9*\th);
\tile{9 head}{64 chiều $d$}
\draw[oarr] (8*\tw+0.1,-0.75) -- (2.75,-0.75);
\begin{scope}[shift={(3.1,0)}]
\foreach \w in {0,...,5}{\ifnum\w=2 \def\st{memhi}\else\def\st{mem}\fi
  \foreach \c in {0,...,8}{\draw[\st] (\c*0.2,-\w*0.25) rectangle ++(0.2,-0.2);}}
\node[atxt, anchor=south] at (0.9,0.02) {từ $(t, d)$ = 9 head};
\node[otxt, anchor=north] at (0.9,-1.5) {1 lần ghi 1 từ};
\node[sub, anchor=west, align=left] at (2.15,-0.75) {O đọc theo\\$k' = 9d + h$:\\host hoán vị\\cột của $W_O$};
\end{scope}
\end{scope}
% ---- (d) context, theo hàng
\begin{scope}[shift={(8.4,-3.1)}]
\node[ttl, anchor=west] at (-1.0,0.8) {(d) Context (cách B), xả theo hàng};
\fill[accentamber!60] (0,-3*\th) rectangle (8*\tw,-4*\th);
\tile{9 head}{64 chiều $d$}
\draw[oarr] (8*\tw+0.1,-0.75) -- (2.75,-0.75);
\begin{scope}[shift={(3.1,0)}]
\foreach \w in {0,...,8}{\ifnum\w=3 \def\st{memhi}\else\def\st{mem}\fi
  \draw[\st] (0,-\w*0.17) rectangle (2.4,-\w*0.17-0.13);}
\node[atxt, anchor=south] at (1.2,0.02) {từ $(t, h)$ = 64 chiều};
\node[otxt, anchor=north] at (1.2,-1.55) {thứ tự kênh tự nhiên;\\cần từ rộng 64 B hoặc 8 lần ghi};
\end{scope}
\end{scope}
\end{tikzpicture}
\captionof{figure}{(a, b) Ghi K của Linear prefill vào K cache. Xả theo cột cho 9 token tại cùng chiều $d$, rơi vào cùng một từ của K cache. Xả theo hàng cho 64 chiều của một token, rơi vào 64 từ khác nhau. (c, d) Ghi context ở cách B. Xả theo cột tạo từ 9 byte gồm 9 head tại chiều $d$; Linear O khi đó đọc kênh theo thứ tự $k' = 9d + h$, nên host xếp lại cột của $W_O$ và hệ số smoothing của O. Xả theo hàng giữ thứ tự kênh tự nhiên.}\label{fig:kctx}
\end{minipage}\par\medskip
```

Các đường còn lại:

- **Linear prefill sang phép sau.** Xả theo cột: làn $m$ là token $9i + m$, ghi vào bank $t \bmod 9$ của chính token đó; Linear sau đọc 9 bank ở cùng địa chỉ. Xả theo hàng: cả 64 giá trị của một hàng vào cùng một bank, nên cần từ rộng hoặc ghi dần. Linear có tile 576 chu kỳ, dư nhiều thời gian, nên cả hai cách đều được.
- **Q cho QK ở cách B.** Xả theo cột: lưu Q theo từ 9 head như context; QK đọc một từ mỗi chu kỳ. Xả theo hàng: lưu 9 vector 64 byte của token, nạp vào 9 thanh ghi hàng trước mỗi token.
- **V cache.** Mỗi từ là 64 chiều của một token. Xả theo hàng ghi thẳng một từ. Xả theo cột gom 64 byte ở mỗi làn rồi mới ghi.
- **RoPE** ghép chiều $d$ với $d + 32$. Xả theo hàng có sẵn cả hai trong một hàng. Xả theo cột phải giữ 32 giá trị ở mỗi làn rồi mới tính.

# Độ lệch thời gian

Nếu toán hạng đi qua từng ô (cách truyền chưa chốt, đợt 3), PE $(m, n)$ xong tile muộn hơn PE $(0, 0)$ đúng $m + n$ chu kỳ.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% ---- (a) thời điểm xong
\begin{scope}
\node[ttl, anchor=west] at (-0.3,0.55) {(a) Độ trễ $m{+}n$};
\foreach \m in {0,...,8}{\foreach \n in {0,...,7}{
  \pgfmathtruncatemacro{\v}{\m+\n}\pgfmathtruncatemacro{\sh}{100-\v*6}
  \draw[pe, fill=accentamber!\sh!white] (\n*0.42,-\m*0.3) rectangle ++(0.4,-0.28);
  \node[font=\scriptsize, text=hcmutdark] at (\n*0.42+0.2,-\m*0.3-0.14) {\v};}}
\node[sub, anchor=north] at (1.68,-2.75) {cột thứ 8 vẽ thay cho cột 63};
\end{scope}
% ---- (b) theo cột
\begin{scope}[shift={(5.2,0)}]
\def\u{0.032}
\node[ttl, anchor=west] at (0,0.55) {(b) Xả theo cột: 9 làn};
\fill[accentred!25] (0,0) -- (8*\u,-8*0.25) -- (8*\u,-8*0.25-0.18) -- (0,-8*0.25-0.18) -- cycle;
\foreach \m in {0,...,8}{\fill[accentamber!40] (\m*\u,-\m*0.25) rectangle ++(64*\u,-0.18);
  \draw[accentamber!85!black, line width=0.3pt] (\m*\u,-\m*0.25) rectangle ++(64*\u,-0.18);}
\node[lbl, anchor=north] at (1.15,-2.35) {nắn lệch: tối đa 8 ck,\\36 tầng thanh ghi};
\node[sub, anchor=east] at (-0.05,-0.09) {làn 0};
\node[sub, anchor=east] at (-0.05,-2.09) {làn 8};
\end{scope}
% ---- (c) theo hàng
\begin{scope}[shift={(10.4,0)}]
\def\u{0.032}
\node[ttl, anchor=west] at (0,0.55) {(c) Xả theo hàng: 64 cổng};
\fill[accentred!25] (0,0) -- (63*\u,-63*0.035) -- (0,-63*0.035) -- cycle;
\foreach \n in {0,...,63}{\fill[accentamber!75] (\n*\u,-\n*0.035) rectangle ++(9*\u,-0.03);}
\node[lbl, anchor=north] at (1.25,-2.35) {nắn lệch: tối đa 63 ck,\\2.016 tầng thanh ghi};
\node[sub, anchor=east] at (-0.05,-0.05) {cột 0};
\node[sub, anchor=east] at (-0.05,-2.2) {cột 63};
\node[otxt, anchor=west, align=left] at (2.35,-0.9) {mỗi chu kỳ\\chỉ $\approx 9$\\cổng có\\dữ liệu};
\end{scope}
\end{tikzpicture}
\captionof{figure}{(a) Thời điểm xong tile của từng PE, tính từ PE $(0,0)$. (b) Xả theo cột: 9 làn lệch nhau 1 chu kỳ; muốn 9 làn thẳng hàng (để ghi một từ) chỉ cần trễ tối đa 8 chu kỳ. (c) Xả theo hàng: mỗi cột chỉ xả được khi cả 9 PE của cột đã xong; 64 cột lần lượt lệch nhau, dữ liệu ra theo đường chéo, mỗi chu kỳ khoảng 9 giá trị. Muốn có trọn một hàng 64 giá trị cùng lúc phải trễ tới 63 chu kỳ. Tầng thanh ghi rộng bằng giá trị xả (32 bit, hoặc 8--16 bit nếu nắn sau requant).}\label{fig:lech}
\end{minipage}\par\medskip
```

Hệ quả: lợi thế "một hàng 64 giá trị mỗi chu kỳ, 9 chu kỳ mỗi tile" của xả theo hàng chỉ có khi toán hạng được **phát chung** tới cả hàng, cả cột (không lệch), hoặc khi chấp nhận khối nắn lệch khoảng 2.016 tầng. Xả theo cột chịu lệch rẻ hơn nhiều.

# Hàng bị tắt khi decode

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\cw{0.36}\def\ch{0.26}\def\gg{0.12}
\newcommand{\arrd}{%
  \foreach \m in {0,...,8}{\pgfmathsetmacro{\y}{-(\m*\ch+floor(\m/3)*\gg)}\pgfmathtruncatemacro{\r}{mod(\m,3)}%
    \foreach \n in {0,...,7}{\ifnum\r=0 \draw[pe] (\n*\cw+0.03,\y-0.03) rectangle ++(\cw-0.06,-\ch+0.06);
      \else \draw[peoff] (\n*\cw+0.03,\y-0.03) rectangle ++(\cw-0.06,-\ch+0.06);\fi}}}
\begin{scope}
\node[ttl] at (1.44,0.45) {(a) Xả theo hàng};
\arrd
\foreach \n in {0,...,7} \draw[oarr] (\n*\cw+\cw/2,-0.06) -- (\n*\cw+\cw/2,-2.85);
\foreach \m in {1,2,4,5,7,8}{\pgfmathsetmacro{\y}{-(\m*\ch+floor(\m/3)*\gg)-\ch/2}
  \node[rtxt, font=\scriptsize] at (3.15,\y) {$\times$};}
\node[rtxt, anchor=north] at (1.44,-2.9) {chuỗi xả phải chạy qua 6 hàng đang tắt};
\end{scope}
\begin{scope}[shift={(7.3,0)}]
\node[ttl] at (1.44,0.45) {(b) Xả theo cột};
\arrd
\foreach \m in {0,3,6}{\pgfmathsetmacro{\y}{-(\m*\ch+floor(\m/3)*\gg)-\ch/2}
  \draw[oarr] (0.06,\y) -- (3.2,\y);}
\node[otxt, anchor=north] at (1.44,-2.9) {chỉ 3 làn có dữ liệu; hàng tắt không xả};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Linear khi decode chỉ dùng hàng đầu của mỗi nhóm; 6 hàng còn lại bị tắt bằng clock enable (mục 4.2.3 của đặc tả). (a) Xả theo hàng: chuỗi dọc đi qua các hàng tắt, nên thanh ghi đệm phải nằm ngoài tín hiệu tắt hàng hoặc có đường vòng. (b) Xả theo cột: không ảnh hưởng.}\label{fig:decode}
\end{minipage}\par\medskip
```

```{=latex}
\newpage
```

# So sánh và điều kiện đi kèm

| | Xả theo hàng | Xả theo cột |
|---|---|---|
| Thanh ghi đệm trong mảng | 576 × 32 bit, chuỗi dọc 9 tầng | 576 × 32 bit, chuỗi ngang 64 tầng |
| Mỗi chu kỳ ra | 1 hàng: 64 giá trị | 1 cột: 9 giá trị |
| Tile ngắn nhất không phải chờ | 9 chu kỳ (36 nếu dùng 16 làn) | 64 chu kỳ; QK dư 0; PV $L < 64$ chờ, $\approx$ 0,2 ms mỗi prefill |
| Làn hậu xử lý | 64, hoặc đổi độ rộng + 16 làn | 9 |
| Mỗi làn là | 1 cột (đầu ra, key, chiều) | 1 hàng (token, head) |
| Hệ số theo cột (Linear) | 64 thanh ghi, nạp mỗi tile | 1 hệ số mỗi chu kỳ, phát chung |
| Max, hệ số theo hàng (QK, PV) | Cây so sánh 64 đầu vào | 1 bộ so sánh mỗi làn |
| Điểm QK sang PV | 9 bank + 9 thanh ghi hàng | 1 từ mỗi key, đọc thẳng |
| Ghi K cache | 64 lần ghi 1 byte mỗi token | 1 lần ghi 9 byte mỗi chiều |
| Ghi V cache | 1 từ 64 byte mỗi token | Gom 64 byte mỗi làn rồi ghi |
| RoPE | Cặp $d$, $d{+}32$ có sẵn | Trễ 32 giá trị mỗi làn |
| Q, context (cách B) | Thứ tự kênh tự nhiên | Từ 9 head; host hoán vị kênh vào O |
| Nắn lệch, nếu truyền qua từng ô | Tới 63 chu kỳ, 2.016 tầng | Tới 8 chu kỳ, 36 tầng |
| Hàng tắt khi decode | Chuỗi đi qua hàng tắt | Không ảnh hưởng |

: Đối chiếu hai cách xả. Số chu kỳ và số tầng là *suy ra* cho mảng $9 \times 64$.

**Điều kiện đi kèm nếu chọn xả theo hàng:**

1. Khối hậu xử lý rộng 64 làn, hoặc có bộ đổi độ rộng và ít nhất 16 làn. Mỗi phép đặt trên đường xả nhân theo số làn này.
2. Toán hạng phát chung (đợt 3), hoặc có khối nắn lệch khoảng 2.016 tầng.
3. Thanh ghi đệm không bị tắt cùng hàng (sửa quy định ở mục 4.2.3).
4. Bộ đệm điểm chia 9 bank, có 9 thanh ghi hàng ở cạnh trái cho PV.

**Điều kiện đi kèm nếu chọn xả theo cột:**

1. Đường xả không được dừng trong lúc QK, vì QK dư 0 chu kỳ. Các khối trên đường xả của QK phải chạy liền mạch, không được báo "chưa nhận kịp".
2. Chấp nhận chờ ở tile ngắn hơn 64 chu kỳ: khoảng 0,2 ms mỗi prefill.
3. Q và context lưu theo từ 9 head. Công cụ đóng gói hoán vị cột của $W_O$ và hệ số smoothing của O. Dump `context` ra theo thứ tự hoán vị, nên phần 10 phải ghi cách so khớp.
4. Mỗi làn có bộ trễ 32 giá trị cho RoPE và bộ gom 64 byte cho V cache.
5. Bộ nhớ ghi được từng byte trong từ 72 bit (Q, K cache). Theo hiểu biết chung, URAM có chế độ ghi riêng 9 byte; cần kiểm lại trong UG573 khi viết phần 3.

# Đề xuất

Đề xuất **xả theo cột**, ghi vào đợt 5:

- QK là phép cần xả nhiều nhất (9 giá trị mỗi chu kỳ). Xả theo cột khớp đúng nhu cầu đó, nên khối hậu xử lý chỉ cần 9 làn.
- Làn trùng với hàng, nên các thứ theo hàng (max, $1/S$, hệ số theo head, bank theo token) nằm gọn trong một làn.
- Đầu ra ghi thẳng vào bộ đệm điểm, K cache và context, không cần thanh ghi hàng hay chuyển vị.
- Chịu lệch thời gian rẻ, và không vướng cơ chế tắt hàng.
- Cái giá là 5 điều kiện ở trên. Hai điều kiện cần cân nhắc nhất là QK không còn chu kỳ dư và việc hoán vị kênh vào O.

Xả theo hàng đáng chọn lại nếu cả ba điều sau cùng đúng:

- Đợt 3 chọn phát chung toán hạng, nên không có lệch.
- Khối hậu xử lý được giữ tối thiểu, chỉ requant.
- Việc giữ thứ tự kênh tự nhiên (không hoán vị $W_O$) được coi trọng hơn chi phí khối hậu xử lý rộng 16--64 làn.
