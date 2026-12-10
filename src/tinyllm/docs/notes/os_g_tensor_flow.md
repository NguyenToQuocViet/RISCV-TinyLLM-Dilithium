---
title: "Đường đi của tensor trong lõi OS-G: từ DDR qua mảng rồi trở lại bộ nhớ"
date: 2026-12-10
---

```{=latex}
\usetikzlibrary{decorations.pathreplacing}
\tikzset{
  mat/.style={draw=hcmutdark, line width=0.5pt},
  thin/.style={draw=neutralgray!55, line width=0.25pt},
  lbl/.style={font=\footnotesize, text=hcmutdark, align=center, inner sep=1pt},
  sub/.style={font=\footnotesize, text=neutralgray, align=center, inner sep=1pt},
  otxt/.style={font=\footnotesize, text=accentamber!60!black, align=center, inner sep=1pt},
  atxt/.style={font=\footnotesize, text=accentteal!60!black, align=center, inner sep=1pt},
  ttl/.style={font=\footnotesize\bfseries, text=hcmutdark, align=center},
  blk/.style={draw=hcmutdark, fill=hcmutblue!10, rounded corners=2pt, font=\footnotesize, text=hcmutdark, align=center, inner sep=3pt},
  open/.style={draw=neutralgray, dashed, fill=neutralgray!8, rounded corners=2pt, font=\footnotesize, text=neutralgray, align=center, inner sep=3pt},
  ditem/.style={draw=accentteal!80!black, fill=white, font=\footnotesize, text=hcmutdark, align=center, minimum width=2.6cm, minimum height=1.05cm, inner sep=1pt},
  mem/.style={draw=accentteal!80!black, fill=accentteal!12, line width=0.4pt},
  memhi/.style={draw=accentamber!85!black, fill=accentamber!45, line width=0.5pt},
  memteal/.style={draw=accentteal!85!black, fill=accentteal!40, line width=0.5pt},
  cell/.style={draw=hcmutdark!45, fill=hcmutblue!6, line width=0.25pt},
  pe/.style={draw=hcmutdark!70, fill=hcmutblue!10, line width=0.3pt},
  peoff/.style={draw=neutralgray!60, fill=neutralgray!12, line width=0.3pt},
  karr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=hcmutdark, line width=0.6pt},
  tarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentteal!85!black, line width=0.7pt},
  oarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentamber!85!black, line width=0.7pt},
  garr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=neutralgray, dashed, line width=0.6pt},
  brc/.style={decorate, decoration={brace, amplitude=3pt}, draw=hcmutdark, line width=0.5pt},
  stp/.style={circle, fill=accentamber, text=hcmutdark, font=\footnotesize\bfseries, inner sep=0pt, minimum size=4.2mm},
}
```

# Ý chính

- Ghi chú này đi theo một tensor qua lõi: nó nằm ở đâu, xếp theo thứ tự nào, vào mảng $9 \times 64$ thế nào, ra khỏi mảng thế nào, và được ghi vào bộ nhớ kế tiếp theo hình dạng nào. Nội dung bám phần 2, 3 và 4 của đặc tả compute core (`src/tinyllm/docs/design/compute_core/`, bản nháp ngày 2026-12-10).
- Chỉ có một quy tắc lặp lại khắp nơi: **mỗi chu kỳ, mảng nhận một "cột" dữ liệu**. Bên trên là 64 byte trọng số của 64 đầu ra ở cùng kênh vào $k$; bên trái là 9 phần tử activation ở cùng kênh $k$. Mọi layout trong bộ nhớ được chọn để một chu kỳ chỉ cần **một lần đọc mỗi bộ nhớ**.
- Kết quả ra khỏi mảng **theo cột của tile**: mỗi chu kỳ 9 tổng 32 bit ở cùng cột $c$. Khối hậu xử lý requant chúng rồi ghi vào bộ đệm activation (đầu ra Linear, Q, context) hoặc vào bộ gom KV (K, V).
- Các bước thuộc khối phi tuyến (RMSNorm, residual, RoPE, softmax, SiLU, argmax), nguồn toán hạng xác suất của PV, và nội bộ khối hậu xử lý **chưa chốt**. Trên hình chúng là khối xám nét đứt, không vẽ chi tiết.

# Ký hiệu

| Ký hiệu | Nghĩa | Miền |
|------|------------------------|---------|
| $T$, $t$ | Số token của lượt; token thứ $t$ của lượt | $T \le 512$ |
| $K$, $k$ | Số kênh vào của một phép; kênh vào, cũng là chỉ số chu kỳ trong một tile | $K = 576$ hoặc 1.536 |
| $n_{out}$, $o$ | Số đầu ra của Linear; đầu ra (hàng của $W$) | 192 … 49.152 |
| $j$ | Tile đầu ra: 64 đầu ra $64j \ldots 64j{+}63$ | |
| $i$ | Khối token: 9 token $9i \ldots 9i{+}8$ | $0 \ldots \lceil T/9 \rceil{-}1$ |
| $m$; $g$, $r$ | Hàng của mảng; nhóm $g = \lfloor m/3 \rfloor$ và hàng trong nhóm $r = m - 3g$ | $m < 9$; $g, r < 3$ |
| $n$, $c$ | Cột của mảng; $c$ là cột đang được xả | $0 \ldots 63$ |
| $p$ | Vòng ở chế độ tách: nhóm $g$ làm tile $3p + g$ | |
| $h$, $d$ | Head câu hỏi; chiều trong head. Kênh của Q và context là $64h + d$ | $h < 9$, $d < 64$ |
| $\ell$, $b$, $l$, $L$ | Layer; khối key (64 key); key; số key của token đang tính | $\ell < 30$ |
| $\mathrm{pos}$ | Vị trí của token: $L_{prev} + t$ (đặc tả mục 3.2.4 viết là $p$) | $< 512$ |
| $\beta$, $a$, $S$ | Bank của bộ đệm activation (đặc tả mục 3.2.3 viết là $b$); địa chỉ phần tử trong bank; số ô mỗi từ URAM | $\beta < 9$; $S = 4$ hoặc 8 |
| $A_W$, $A_0$ | Địa chỉ DDR của một mục; địa chỉ gốc của một vùng trong bộ đệm activation | |

: Ký hiệu dùng trong mọi hình. Định dạng mã: W8, K8, V8 là signed 8 bit; A12 là signed 12 bit (đầu vào mọi Linear); Q sau RoPE là signed 8 bit; tổng cộng dồn là signed 32 bit.

# Bức tranh toàn cảnh

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% DDR
\draw[mem] (0,0) rectangle (2.9,-7.7);
\node[ttl] at (1.45,0.3) {DDR (ngoài chip)};
\node[ditem] (dw) at (1.45,-0.8) {W của layer $\ell$\\7 mục, theo tile};
\node[ditem] (dc) at (1.45,-2.25) {Khối hệ số $\ell$\\9.216 từ 32 bit};
\node[ditem] (dl) at (1.45,-3.7) {W của LM head\\768 tile};
\node[ditem] (dlc) at (1.45,-5.15) {Hệ số LM head\\49.152 từ};
\node[ditem] (de) at (1.45,-6.6) {Bản embedding\\640 B mỗi hàng};
% DMA
\node[blk, minimum width=0.8cm, minimum height=7.4cm] (dma) at (3.5,-3.85) {};
\node[lbl, rotate=90] at (3.5,-3.85) {DMA: yêu cầu 4 KiB, 64 byte mỗi chu kỳ};
\foreach \n in {dw,dc,dl,dlc,de} \draw[karr] (\n.east) -- (\n.east -| dma.west);
% prefetch
\node[ttl] at (6.0,0.3) {Bộ đệm nạp trước};
\foreach \g in {0,1,2} {\draw[mem] (4.6,-0.05-\g*0.5) rectangle (7.4,-0.5-\g*0.5);
  \node[lbl] at (6.0,-0.275-\g*0.5) {làn \g: 96 KiB};}
\draw[karr] (3.9,-0.75) -- (4.6,-0.75);
% activation buffer
\node[ttl] at (6.0,-1.8) {Bộ đệm activation};
\foreach \b in {0,...,8} {\draw[mem] (4.6+\b*0.31,-2.05) rectangle ++(0.27,-2.1);
  \node[sub] at (4.735+\b*0.31,-4.35) {\b};}
\node[sub] at (6.0,-4.7) {9 bank URAM, bank $\beta$};
% left feeder
\node[blk, minimum width=0.55cm, minimum height=2.7cm] (lf) at (8.1,-3.05) {};
\node[lbl, rotate=90] at (8.1,-3.05) {cấp cạnh trái};
\draw[karr] (7.4,-3.05) -- (lf.west);
% array
\foreach \g in {0,1,2} \fill[hcmutblue!\the\numexpr 8+\g*7\relax] (8.6,-1.7-\g*0.9) rectangle (12.4,-2.6-\g*0.9);
\draw[mat] (8.6,-1.7) rectangle (12.4,-4.4);
\foreach \m in {1,...,8} \draw[thin] (8.6,-1.7-\m*0.3) -- (12.4,-1.7-\m*0.3);
\node[ttl, fill=white, inner sep=2pt] at (9.75,-3.05) {Mảng $9 \times 64$};
\foreach \g in {0,1,2} \node[sub, anchor=east] at (12.38,-2.15-\g*0.9) {nhóm \g};
\draw[karr] (lf.east) -- (8.6,-3.05);
% top feeder
\node[blk, minimum width=3.8cm, minimum height=0.75cm] (tf) at (10.5,-0.75) {Bộ cấp cạnh trên\\1 hoặc 3 luồng $\times$ 64 B};
\draw[karr] (7.4,-0.75) -- (tf.west);
\draw[karr] (tf.south) -- (10.5,-1.7);
% KV cache
\node[ttl] at (14.5,0.3) {KV cache: 3 bank};
\foreach \g in {0,1,2} {\draw[mem] (13.0+\g*1.0,-0.05) rectangle ++(0.92,-1.25);
  \node[lbl] at (13.46+\g*1.0,-0.67) {$g{=}\g$};}
\draw[karr] (13.0,-0.75) -- (tf.east);
% drain, post
\node[blk, minimum width=3.8cm, minimum height=0.8cm] (dr) at (10.5,-5.15) {Xả, nắn lệch, FIFO xả\\mục $c$: 9 tổng 32 bit};
\draw[karr] (10.5,-4.4) -- (dr.north);
\node[blk, minimum width=3.8cm, minimum height=0.75cm] (pp) at (10.5,-6.35) {Khối hậu xử lý\\requant $(M, s)$};
\draw[karr] (dr.south) -- (pp.north);
\node[blk, fill=accentteal!12, draw=accentteal!80!black, minimum width=3.8cm, minimum height=0.55cm] (cb) at (10.5,-7.45) {Bộ đệm hệ số};
\draw[karr] (cb.north) -- (pp.south);
\draw[karr] (3.9,-7.45) -- (cb.west);
\draw[karr] (pp.west) -- (6.0,-6.35) -- (6.0,-4.95);
\node[lbl, anchor=north] at (7.3,-6.45) {đầu ra Linear,\\Q, context};
% gom
\node[blk, fill=accentteal!12, draw=accentteal!80!black, minimum width=2.9cm, minimum height=0.8cm] (gm) at (14.45,-2.6) {Bộ gom KV\\3 bank, đệm đôi};
\draw[karr] (pp.east) ++(0,0.15) -- (12.75,-6.2) -- (12.75,-2.6) -- (gm.west);
\node[lbl, anchor=west] at (12.8,-4.0) {K, V};
\draw[karr] (gm.north) -- (14.45,-1.3);
% nonlinear
\node[open, minimum width=2.9cm, minimum height=2.2cm, text width=2.7cm] (nl) at (14.45,-6.5) {Khối phi tuyến\\(chưa chốt):\\RMSNorm, residual,\\RoPE, softmax,\\SiLU, argmax};
\draw[garr] (pp.east) ++(0,-0.15) -- (nl.west |- 0,-6.5);
% steps
\node[stp] at (-0.25,0.3) {1};
\node[stp] at (4.3,0.3) {2};
\node[stp] at (4.3,-1.8) {3};
\node[stp] at (8.1,-1.4) {4};
\node[stp] at (8.3,-5.15) {5};
\node[stp] at (12.85,0.3) {6};
\end{tikzpicture}
\captionof{figure}{Các bộ nhớ và đường dữ liệu của matmul engine. Số tròn là mục của ghi chú giải thích bước đó: 1 trọng số trong DDR, 2 bộ đệm nạp trước, 3 bộ đệm activation, 4 một chu kỳ trong mảng, 5 xả và ghi lại, 6 KV cache. Khối xám nét đứt chưa chốt.}\label{fig:all}
\end{minipage}\par\medskip
```

Có hai đường vào mảng và một đường ra:

- **Cạnh trên** nhận trọng số W (từ DDR qua bộ đệm nạp trước) hoặc K, V (từ KV cache). Mỗi luồng 64 byte mỗi chu kỳ, byte $n$ đi tới cột $n$.
- **Cạnh trái** nhận activation từ bộ đệm activation: 9 phần tử mỗi chu kỳ, phần tử thứ $m$ đi tới hàng $m$.
- **Đường ra** là đường xả: mỗi chu kỳ một mục gồm 9 tổng của cùng một cột. Sau requant, kết quả quay lại bộ đệm activation hoặc đi vào KV cache, thành đầu vào của phép kế.

Có hai chế độ (đặc tả mục 4.2.2). **Chế độ chung**: một luồng trọng số cho cả 9 hàng; 9 hàng là 9 token; dùng cho Linear khi $T \ge 4$. **Chế độ tách**: mỗi nhóm 3 hàng nhận một luồng riêng; dùng cho Linear khi $T \le 3$, LM head, QK và PV. Mục 1–5 đi theo Linear ở chế độ chung; mục 6–8 nói phần khác đi của chế độ tách, K, V và attention.

# Bước 1: trọng số trong DDR

Mỗi ma trận $W$ ($n_{out}$ hàng × $K$ cột, mã W8) là một **mục** trong DDR. Mục được chia thành tile 64 hàng. Trong tile, **từ** $k$ (64 byte) chứa cột $k$ của tile, nên một từ là đúng thứ mà 64 cột của mảng cần ở chu kỳ $k$.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) W
\node[ttl] at (1.1,0.75) {(a) Ma trận $W$ (W8)};
\draw[mat, fill=hcmutblue!6] (0,0) rectangle (2.2,-2.6);
\draw[memhi] (0,-0.9) rectangle (2.2,-1.3);
\node[otxt] at (1.1,-1.1) {tile $j$};
\node[sub] at (1.1,0.22) {cột $i$: kênh vào};
\node[sub, rotate=90] at (-0.3,-1.3) {hàng $o$: đầu ra};
\node[sub] at (1.1,-2.85) {$n_{out}$ hàng $\times$ $K$ cột};
% (b) tile
\node[ttl] at (5.4,0.75) {(b) Tile $j$: 64 hàng $\times$ $K$ cột};
\draw[mat, fill=accentamber!15] (3.4,-0.2) rectangle (7.4,-2.4);
\draw[memteal] (4.3,-0.2) rectangle (4.5,-2.4);
\node[atxt] at (4.4,0.05) {cột $k$};
\node[sub, anchor=east] at (3.35,-0.32) {$n{=}0$};
\node[sub, anchor=east] at (3.35,-2.28) {$n{=}63$};
\node[atxt] at (5.4,-2.7) {cột $k$: 64 byte $W[64j{+}n,\ k]$};
\draw[thin, dashed] (2.2,-0.9) -- (3.4,-0.2);
\draw[thin, dashed] (2.2,-1.3) -- (3.4,-2.4);
% (c) DDR words
\node[ttl] at (12.9,0.75) {(c) Tile $j$ trong DDR: $K$ từ liền nhau};
\foreach \r/\t in {0/{từ 0},1/{từ 1},2/{$\vdots$},3/{từ $k$},4/{$\vdots$},5/{từ $K{-}1$}} {
  \draw[cell] (10.4,-0.1-\r*0.34) rectangle (16.0,-0.4-\r*0.34);
  \node[lbl, anchor=east] at (10.35,-0.25-\r*0.34) {\t};}
\draw[memteal] (10.4,-1.12) rectangle (16.0,-1.42);
\node[lbl] at (13.2,-1.27) {địa chỉ $A_W + 64Kj + 64k$};
\draw[tarr] (4.5,-1.3) -- (9.3,-1.27);
\node[atxt] at (8.2,-1.05) {chuyển vị (đóng gói)};
% bytes of word k
\foreach \x/\t/\bb in {0/{byte 0}/{[7:0]},1/{byte 1}/{[15:8]},2/{byte 2}/{[23:16]},3/{$\cdots$}/{},4/{byte 63}/{[511:504]}} {
  \draw[memteal] (10.4+\x*1.12,-2.6) rectangle ++(1.08,-0.42);
  \node[lbl] at (10.94+\x*1.12,-2.81) {\t};
  \node[sub] at (10.94+\x*1.12,-3.25) {\bb};}
\draw[thin, dashed] (10.4,-1.42) -- (10.4,-2.6);
\draw[thin, dashed] (16.0,-1.42) -- (15.88,-2.6);
\node[sub, anchor=east] at (10.35,-2.81) {từ $k$:};
\node[sub, anchor=east] at (10.35,-3.25) {bit:};
\node[atxt, anchor=east] at (16.0,-3.7) {byte $n$ $= W[64j{+}n,\ k]$ $\rightarrow$ cột $n$ của mảng};
\end{tikzpicture}
\captionof{figure}{Từ ma trận tới từ DDR. Cột $k$ của tile (b) thành từ $k$ (c). Byte $n$ của từ là trọng số của đầu ra $64j + n$ và đi tới cột $n$ của mảng. Dữ liệu là little-endian: byte $n$ nằm ở bit $[8n{+}7 : 8n]$ của từ 512 bit.}\label{fig:wtile}
\end{minipage}\par\medskip
```

Phần tử $W[o, i]$ nằm ở byte $A_W + 64K\lfloor o/64 \rfloor + 64i + (o \bmod 64)$. Ví dụ Q ($K = 576$): $W[130, 5]$ thuộc tile 2, từ 5, byte 2.

Các mục khác trong DDR (đặc tả mục 3.1):

| Mục | Hình dạng trong DDR | Người đọc |
|---------|--------------------|--------|
| W của Q, K, V, O, gate, up, down | Như hình \ref{fig:wtile}; tile 36 KiB, riêng down 96 KiB | Bộ đệm nạp trước |
| W của LM head | Như hình \ref{fig:wtile}, $n_{out} = 49.152$, 768 tile | Bộ đệm nạp trước |
| Bản embedding | Bản ghi 640 byte mỗi hàng $v$ ở $A_E + 640v$: 576 byte mã, 4 byte từ hệ số, 60 byte 0 | Chưa chốt đích (residual) |
| Khối hệ số layer | 9.216 từ 32 bit; từ = $M$ ở bit [24:0], $s$ ở bit [31:25] | Bộ đệm hệ số |
| Hệ số LM head | Từ hệ số của hàng $o$ ở $A_{LC} + 4o$ | Bộ đệm hệ số LM head |

: Các mục trong DDR. Mọi mục bắt đầu ở bội số 4 KiB.

# Bước 2: bộ đệm nạp trước và cạnh trên

DMA đọc từng mẩu 4 KiB (64 từ) của tile và ghi vào bộ đệm nạp trước. Bộ đệm có 3 **làn**, mỗi làn 1.536 từ 64 byte (96 KiB) với một cổng đọc và một cổng ghi. Cách dùng làn khác nhau theo chế độ.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) chung
\node[ttl, anchor=west] at (0,1.3) {(a) Chế độ chung: 3 làn nối thành một vòng 4.608 từ};
\foreach \g in {0,1,2} \draw[mem] (\g*5.0,0) rectangle ++(4.6,-0.5);
\node[sub] at (4.15,-0.75) {làn 0}; \node[sub] at (7.3,-0.75) {làn 1}; \node[sub] at (12.3,-0.75) {làn 2};
\draw[memhi] (1.2,0) rectangle (2.925,-0.5);
\node[lbl] at (2.06,-0.25) {tile $j$};
\draw[memteal] (2.925,0) rectangle (4.6,-0.5);
\node[lbl] at (3.76,-0.25) {tile $j{+}1$};
\draw[oarr] (2.8,0.05) to[out=60, in=120, looseness=1.2] (1.3,0.05);
\node[otxt] at (2.06,0.75) {đọc lại $\lceil T/9 \rceil$ lần};
\draw[tarr] (5.55,0.6) node[right, atxt] {DMA ghi tile kế} to[out=180, in=60] (3.9,0.05);
\draw[karr] (2.06,-0.55) -- (2.06,-1.2);
\node[lbl, anchor=north west] at (0,-1.2) {luồng 0: từ $k$ của tile $j$ $\rightarrow$ nhóm 0 $\rightarrow$ nhóm 1 $\rightarrow$ nhóm 2};
\node[sub, anchor=north west] at (8.6,-1.2) {vị trí $a$: làn $\lfloor a / 1.536 \rfloor$, từ $a \bmod 1.536$};
% (b) tach
\begin{scope}[shift={(0,-2.5)}]
\node[ttl, anchor=west] at (0,0.3) {(b) Chế độ tách, vòng $p$: làn $g$ chỉ chứa tile $3p{+}g$};
\node[lbl, anchor=west] at (0,-0.2) {DDR:};
\foreach \g in {0,1,2} {
  \foreach \r in {0,1,2} {\pgfmathtruncatemacro{\o}{3*\r+\g+1}
    \draw[cell] (1.0+\g*3.0+\r*0.7,0) rectangle ++(0.66,-0.4);
    \node[lbl] at (1.33+\g*3.0+\r*0.7,-0.2) {\o};}
  \node[lbl] at (3.35+\g*3.0,-0.2) {$\cdots$};}
\node[sub] at (2.05,-0.65) {tile $3p$}; \node[sub] at (5.05,-0.65) {tile $3p{+}1$}; \node[sub] at (8.05,-0.65) {tile $3p{+}2$};
\node[sub, anchor=west] at (10.1,-0.0) {mỗi ô: mẩu 4 KiB};
\node[sub, anchor=west] at (10.1,-0.45) {số: thứ tự DMA phát};
\draw[tarr] (4.0,-0.9) -- (4.0,-1.3);
\node[atxt, anchor=west] at (4.1,-1.1) {mẩu $r$ của tile $3p{+}g$ $\rightarrow$ làn $g$, từ $64r \ldots 64r{+}63$};
\foreach \g in {0,1,2} {
  \node[lbl, anchor=east] at (0.95,-1.65-\g*0.5) {làn \g};
  \foreach \r in {0,1,2,3} {\pgfmathtruncatemacro{\o}{3*\r+\g+1}
    \draw[mem] (1.0+\r*1.2,-1.45-\g*0.5) rectangle ++(1.15,-0.42);
    \node[lbl] at (1.575+\r*1.2,-1.66-\g*0.5) {\o};}
  \node[lbl] at (6.1,-1.66-\g*0.5) {$\cdots$};
  \draw[karr] (6.5,-1.66-\g*0.5) -- (7.3,-1.66-\g*0.5);}
\node[lbl, anchor=west] at (7.35,-1.66) {nhóm 0 (trễ 0): $W[64 \cdot 3p + n,\ k]$};
\node[lbl, anchor=west] at (7.35,-2.16) {nhóm 1 (trễ 1 chu kỳ): $W[64(3p{+}1) + n,\ k]$};
\node[lbl, anchor=west] at (7.35,-2.66) {nhóm 2 (trễ 2 chu kỳ): $W[64(3p{+}2) + n,\ k]$};
\draw[oarr, dashed] (2.9,-1.38) -- (2.9,-3.0);
\node[otxt, anchor=north] at (2.9,-3.0) {vị trí đọc $q$ chung cho 3 làn};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Bộ đệm nạp trước. (a) Chế độ chung: tile $j$ (ví dụ $K = 576$ từ) được đọc lại cho mọi khối token trong khi DMA ghi tile $j{+}1$ vào phần khác của vòng. (b) Chế độ tách: ba tile nằm liền nhau trong DDR; DMA phát yêu cầu luân phiên ba tile, mẩu của tile $3p{+}g$ vào làn $g$. Ba làn đọc cùng vị trí $q$; nhóm $g$ đọc muộn $g$ chu kỳ.}\label{fig:pref}
\end{minipage}\par\medskip
```

- **Chế độ chung.** Bộ cấp cạnh trên đọc một từ mỗi chu kỳ. Từ $k$ đi vào thanh ghi đầu nhóm 0, rồi sang nhóm 1, nhóm 2, mỗi lần chậm một chu kỳ, nên cả 9 hàng dùng chung một byte trọng số ở cột $n$.
- **Chế độ tách.** Ba làn đọc ba từ cùng lúc, mỗi làn cấp một nhóm. Đây là lý do có ba làn: mỗi BRAM chỉ có một cổng đọc.
- Làn 96 KiB vì tile lớn nhất (down, $64 \times 1.536$) dài đúng 96 KiB. Mỗi làn là $8 \times 3$ BRAM36 dạng $512 \times 72$: 8 khối cạnh nhau cho 64 byte, 3 hàng khối cho 1.536 từ.

# Bước 3: activation trong 9 bank

Một tensor activation là một bảng $T$ hàng (token) × $K$ cột (kênh). Bộ đệm activation có 9 **bank** URAM; phần tử $(t, k)$ nằm ở

$$
\beta = (t + k) \bmod 9, \qquad a = A_0 + \lfloor t/9 \rfloor \cdot K + k .
$$

Vì 9 token liền nhau ($t = 9i + m$) ở cùng kênh $k$ có $\beta = (m + k) \bmod 9$, chúng nằm ở 9 bank khác nhau và được đọc trong một chu kỳ, cả 9 bank cùng địa chỉ $a$.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) bank map
\node[ttl, anchor=west] at (-0.8,0.75) {(a) Bank $\beta$ của khối token $i = 0$};
\foreach \t in {0,...,8} {
  \node[sub, anchor=east] at (-0.05,-0.16-\t*0.32) {$t{=}\t$};
  \foreach \k in {0,...,10} {\pgfmathtruncatemacro{\bb}{mod(\t+\k,9)}
    \draw[cell] (\k*0.42,-\t*0.32) rectangle ++(0.4,-0.3);
    \node[lbl] at (\k*0.42+0.2,-0.15-\t*0.32) {\bb};}}
\foreach \k in {0,...,10} \node[sub] at (\k*0.42+0.2,0.2) {\k};
\node[sub, anchor=west] at (4.6,0.2) {$k$};
\node[lbl] at (4.8,-1.45) {$\cdots$};
\draw[accentamber!85!black, line width=1.1pt] (0.84,0.02) rectangle (1.24,-2.9);
\node[otxt, anchor=north] at (1.04,-2.95) {kênh $k = 2$};
% (b) banks -> rotator -> lanes
\node[ttl, anchor=west] at (5.4,0.75) {(b) Đọc ở chu kỳ $k = 2$: cả 9 bank cùng địa chỉ $a$};
\foreach \b in {0,...,8} {\pgfmathtruncatemacro{\tt}{mod(\b+7,9)}
  \draw[mem] (5.4+\b*1.12,0.25) rectangle ++(1.05,-0.45);
  \node[lbl] at (5.925+\b*1.12,0.025) {$\beta{=}\b$};
  \draw[memhi] (5.45+\b*1.12,-0.3) rectangle ++(0.95,-0.4);
  \node[lbl] at (5.925+\b*1.12,-0.5) {$t{=}\tt$};}
\draw[mat, fill=hcmutblue!10] (5.4,-1.0) -- (15.45,-1.0) -- (15.15,-1.55) -- (5.7,-1.55) -- cycle;
\node[lbl] at (10.4,-1.275) {bộ xoay 9 làn, $\rho = k \bmod 9 = 2$: bank $(m + \rho) \bmod 9$ $\rightarrow$ làn $m$};
\foreach \m in {0,...,8} {
  \draw[karr] (5.925+\m*1.12,-1.55) -- (5.925+\m*1.12,-1.85);
  \draw[pe] (5.45+\m*1.12,-1.85) rectangle ++(0.95,-0.42);
  \node[lbl] at (5.925+\m*1.12,-2.06) {$m{=}\m$};}
\node[lbl, anchor=west] at (5.4,-2.6) {làn $m$ $\rightarrow$ hàng $m$ của mảng: $X[9i{+}m,\ k]$, mở rộng dấu 12 $\rightarrow$ 18 bit};
% (c) slot
\node[ttl, anchor=west] at (-0.8,-3.55) {(c) Một từ URAM: 64 bit dữ liệu + 8 bit chẵn lẻ (không dùng)};
\foreach \s in {0,...,3} {\draw[cell] (\s*1.9,-3.85) rectangle ++(1.86,-0.42);
  \node[lbl] at (\s*1.9+0.93,-4.06) {ô \s: 16 bit};}
\draw[thin, fill=neutralgray!15] (7.6,-3.85) rectangle ++(0.6,-0.42);
\node[lbl, anchor=west] at (8.35,-4.06) {$S = 4$: A12, mở rộng dấu lên 16 bit};
\foreach \s in {0,...,7} {\draw[cell] (\s*0.95,-4.45) rectangle ++(0.91,-0.42);
  \node[lbl] at (\s*0.95+0.455,-4.66) {ô \s};}
\draw[thin, fill=neutralgray!15] (7.6,-4.45) rectangle ++(0.6,-0.42);
\node[lbl, anchor=west] at (8.35,-4.66) {$S = 8$: Q, 8 bit};
\node[lbl, anchor=west] at (-0.8,-5.2) {phần tử ở địa chỉ $a$ nằm ở từ $\lfloor a/S \rfloor$, ô $a \bmod S$; mỗi lần ghi chỉ bật cho phép ghi ở byte của ô đó};
\end{tikzpicture}
\captionof{figure}{Bộ đệm activation. (a) Bank của từng phần tử: mỗi cột (cùng kênh) chứa đủ 9 bank. (b) Đọc 9 token ở kênh $k = 2$: bank $\beta$ chứa token $t = (\beta - 2) \bmod 9$; bộ xoay đưa chúng về thứ tự hàng. (c) Ô phần tử trong một từ URAM.}\label{fig:act}
\end{minipage}\par\medskip
```

Ví dụ: đầu vào Linear có $K = 576$, $A_0 = 0$. Phần tử $t = 20$, $k = 100$ nằm ở bank $120 \bmod 9 = 3$, địa chỉ $2 \cdot 576 + 100 = 1.252$, tức từ 313, ô 0.

| Vùng (tensor) | $K$ | Mã | Ô | Ai ghi | Ai đọc |
|-------|----|------|----|--------|--------|
| Đầu vào Linear | 576 | A12 | 2 byte | RMSNorm (chưa chốt) | Q, K, V, gate, up, LM head |
| Q | 576 | S8, sau RoPE | 1 byte | Xả Q | QK |
| Context | 576 | A12 | 2 byte | Xả PV | O |
| Product | 1.536 | A12 | 2 byte | Tích gate–up (chưa chốt) | down |

: Các vùng trong bộ đệm activation. Mỗi vùng có cùng $A_0$ ở 9 bank.

# Bước 4: một chu kỳ trong mảng

Ở chế độ chung, mảng tính một tile kết quả $9 \times 64$: khối token $i$ nhân tile đầu ra $j$. Mỗi chu kỳ là một kênh vào $k$.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\foreach \c/\x in {0/3.0,1/4.0,2/5.0,63/7.0} \node[sub] at (\x+0.35,0.62) {$n{=}\c$};
\node[lbl] at (6.35,0.62) {$\cdots$};
\node[lbl] at (1.0,0.9) {hàng $m$: $X[9i{+}m,\ k]$};
\node[atxt, anchor=west] at (7.95,0.62) {cột $n$ nhận byte $n$: $W[64j{+}n,\ k]$};
\foreach \g in {0,1,2} {
  \pgfmathsetmacro{\gy}{-1.6*\g+0.45}
  \draw[memteal] (2.9,\gy) rectangle (7.8,\gy-0.22);
  \node[atxt, anchor=east] at (2.85,\gy-0.11) {đầu nhóm \g};
  \foreach \r in {0,1,2} {
    \pgfmathtruncatemacro{\m}{3*\g+\r}
    \pgfmathsetmacro{\yy}{\gy-0.32-0.42*\r}
    \foreach \x in {3.0,4.0,5.0,7.0} \draw[pe] (\x,\yy) rectangle ++(0.7,-0.32);
    \node[lbl] at (6.35,\yy-0.16) {$\cdots$};
    \node[lbl, anchor=east] at (2.0,\yy-0.16) {$m{=}\m$};
    \draw[karr] (2.05,\yy-0.16) -- (2.95,\yy-0.16);}
  \node[otxt, anchor=east] at (1.0,\gy-0.74) {trễ \g};}
\draw[tarr] (6.35,1.3) node[above, atxt] {luồng 0: từ $k$ của tile $j$} -- (6.35,0.47);
\draw[tarr] (7.85,0.34) -- (8.35,0.34) -- (8.35,-1.26) -- (7.85,-1.26);
\draw[tarr] (8.35,-1.26) -- (8.35,-2.86) -- (7.85,-2.86);
\node[atxt, anchor=west] at (8.4,-0.46) {+1 chu kỳ};
\node[atxt, anchor=west] at (8.4,-2.06) {+1 chu kỳ};
% PE zoom
\draw[pe] (10.1,-0.6) rectangle (16.2,-3.2);
\node[ttl] at (13.15,-0.85) {PE ở hàng $m$, cột $n$};
\node[lbl, align=left, anchor=north west] at (10.2,-1.1) {chu kỳ $k$:\\\quad $P \leftarrow P + W[64j{+}n,k] \cdot X[9i{+}m,k]$\\$k = 0$: \texttt{first} $= 1$, $P$ bắt đầu lại\\sau $K$ chu kỳ: $P = Y[9i{+}m,\ 64j{+}n]$\\\quad signed 32 bit, chưa requant};
% timeline
\begin{scope}[shift={(0,-4.75)}]
\node[lbl, anchor=east] at (2.1,0) {thời gian};
\foreach \x/\w/\t in {2.2/2.4/{$(j, i)$},4.7/2.4/{$(j, i{+}1)$},7.2/1.0/{$\cdots$},8.3/2.4/{$(j, \text{cuối})$},10.8/2.4/{$(j{+}1, 0)$}} \draw[cell] (\x,0.2) rectangle ++(\w,-0.4) node[midway, lbl] {\t};
\foreach \x in {2.2,4.7,8.3,10.8} \draw[oarr] (\x,-0.6) -- (\x,-0.22);
\node[otxt, anchor=west] at (13.35,0) {(khối token $i$, tile $j$)};
\node[otxt, anchor=west] at (2.2,-0.85) {đầu mỗi ô: \texttt{first} $= 1$; \texttt{cap} $= 1$ chép tổng của ô trước (trừ ô đầu của phép)};
\node[sub, anchor=west] at (2.2,-1.25) {mỗi ô dài $K$ chu kỳ; tile $j$ chạy cho mọi khối token rồi mới sang tile $j{+}1$};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Linear ở chế độ chung, chu kỳ $k$. Một từ trọng số đi qua thanh ghi đầu của ba nhóm, mỗi nhóm chậm hơn một chu kỳ; activation của hàng thuộc nhóm $g$ được trễ $g$ chu kỳ cho khớp. Mỗi toán hạng được phát chung: activation tới 64 cột của hàng, trọng số tới 3 hàng của nhóm.}\label{fig:cycle}
\end{minipage}\par\medskip
```

Tile W ở vòng lặp ngoài, khối token ở vòng trong, nên mỗi tile W chỉ đọc từ DDR một lần mỗi layer (đặc tả mục 4.8.1). Khi $T$ không chia hết cho 9, hàng thừa của khối cuối nhận 0 và kết quả của nó bị đánh dấu không hợp lệ.

# Bước 5: xả, requant và ghi lại

Ở đầu tile kế (`cap = 1`), mỗi PE chép tổng 32 bit vào **thanh ghi đệm** của nó, rồi lập tức tính tile mới. Thanh ghi đệm của một hàng nối thành chuỗi chạy về cột 0, nên ở chu kỳ thứ $c$ sau khi chép, **làn xả** của hàng $m$ đưa ra kết quả $(m, c)$.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) chain
\node[ttl, anchor=west] at (0,0.55) {(a) Chuỗi thanh ghi đệm của hàng $m$};
\foreach \x/\t in {1.6/{cột 0},3.0/{cột 1},4.4/{cột 2},5.8/{$\cdots$},7.2/{cột 63}} \draw[pe] (\x,0.2) rectangle ++(1.2,-0.45) node[midway, lbl] {\t};
\foreach \x in {3.0,4.4,5.8,7.2} \draw[karr] (\x,-0.025) -- (\x-0.2,-0.025);
\draw[karr] (1.6,-0.025) -- (1.0,-0.025) node[left, lbl] {làn xả $m$};
\node[sub, anchor=west] at (8.6,-0.025) {chu kỳ thứ $c$ sau \texttt{cap}: ra kết quả $(m, c)$};
% (b) pipeline
\node[ttl, anchor=west] at (0,-0.85) {(b) Từ 9 làn xả tới bộ đệm activation};
\node[blk, minimum height=1.75cm, text width=1.8cm] (dk) at (1.05,-2.1) {nắn lệch\\nhóm 0: +2\\nhóm 1: +1\\nhóm 2: +0};
\node[blk, minimum height=1.75cm, text width=2.9cm, align=left] (ff) at (4.0,-2.1) {mục xả (FIFO):\\\texttt{drn\_data}: $9 \times 32$ bit\\\texttt{drn\_mask}: 9 bit\\\texttt{drn\_col} $= c$, \texttt{drn\_tag}};
\node[blk, minimum height=1.75cm, text width=3.4cm] (rq) at (8.0,-2.1) {requant mỗi hàng $m$:\\$\mathit{acc}_m \cdot M$, dịch $s$ bit, RNE\\$(M, s)$ của kênh $64j{+}c$};
\node[blk, fill=accentteal!12, draw=accentteal!80!black, text width=3.4cm] (cf) at (8.0,-3.75) {bộ đệm hệ số:\\bảng của Linear, từ $64j{+}c$};
\node[blk, minimum height=1.75cm, text width=4.2cm] (sel) at (12.75,-2.1) {bộ chọn $9 \times 9$:\\$(t, k) = (9i{+}m,\ 64j{+}c)$\\bank $(m + j + c) \bmod 9$\\địa chỉ $A_0' + i \cdot n_{out} + 64j + c$};
\draw[karr] (dk) -- (ff); \draw[karr] (ff) -- (rq); \draw[karr] (rq) -- (sel); \draw[karr] (cf) -- (rq);
\node[lbl, anchor=north] at (12.75,-3.05) {9 phần tử vào 9 bank khác nhau};
\end{tikzpicture}
\captionof{figure}{Đường xả ở Linear chế độ chung. Một mục xả là cột $c$ của tile, tức 9 token ở đầu ra $64j + c$. Sau requant, mục đó thành 9 phần tử cùng kênh $k = 64j + c$ của tensor đích, nằm ở 9 bank khác nhau vì $64 \equiv 1 \pmod 9$. $A_0'$ là gốc vùng của tensor đích; tensor đích có $n_{out}$ kênh.}\label{fig:drain}
\end{minipage}\par\medskip
```

Hình dạng trước và sau một Linear:

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% X
\node[ttl] at (1.5,0.45) {$X$: $T \times K$ (A12)};
\draw[mat, fill=hcmutblue!6] (0,0) rectangle (3.0,-2.6);
\draw[memhi] (0,-0.9) rectangle (3.0,-1.3);
\draw[accentteal!85!black, line width=1.1pt] (1.2,-0.9) rectangle (1.32,-1.3);
\node[otxt, anchor=west] at (3.05,-1.1) {khối $i$};
\node[atxt] at (1.26,-1.6) {cột $k$: đọc ở chu kỳ $k$};
% W
\node[ttl] at (6.3,0.45) {$W^{\mathsf T}$: $K \times n_{out}$ (W8)};
\draw[mat, fill=hcmutblue!6] (4.8,0) rectangle (7.8,-2.6);
\draw[memhi] (5.7,0) rectangle (6.1,-2.6);
\draw[accentteal!85!black, line width=1.1pt] (5.7,-1.2) rectangle (6.1,-1.32);
\node[otxt] at (5.9,-2.85) {tile $j$};
\node[atxt, anchor=west] at (6.15,-1.26) {từ $k$};
% Y
\node[ttl] at (11.6,0.45) {$Y$: $T \times n_{out}$, cũng là $X$ của phép kế};
\draw[mat, fill=hcmutblue!6] (9.8,0) rectangle (13.4,-2.6);
\draw[memhi] (10.88,-0.9) rectangle (11.28,-1.3);
\draw[accentteal!85!black, line width=1.1pt] (11.0,-0.9) rectangle (11.08,-1.3);
\node[atxt, align=left, anchor=west] at (13.5,-1.1) {mục xả $c$:\\cột $64j{+}c$,\\9 token};
\node[otxt] at (11.08,-2.85) {tile kết quả $9 \times 64$};
\node[lbl] at (4.35,-1.2) {$\times$}; \node[lbl] at (8.75,-1.2) {$=$};
\end{tikzpicture}
\captionof{figure}{Một Linear trên bảng tensor. Mảng đọc $X$ theo cột (một kênh của 9 token mỗi chu kỳ) và ghi $Y$ cũng theo cột (một kênh của 9 token mỗi mục xả). Vì vậy đầu ra của Linear này được phép kế đọc theo đúng cách nó được ghi, không cần chuyển vị.}\label{fig:shape}
\end{minipage}\par\medskip
```

Đầu ra Q đi qua requant và RoPE (chưa chốt) rồi vào vùng Q dạng S8. Đầu ra O và down đi tới residual (chưa chốt). Đầu ra gate và up đi tới khối tạo product (chưa chốt); product nằm trong vùng product và là đầu vào của down. Thứ tự tile gate $j$ rồi up $j$ giúp khối đó chỉ phải giữ một tile gate.

# Bước 6: chế độ tách (decode, $T \le 3$, LM head)

Khi decode chỉ có một token, chế độ chung chỉ dùng 1 trong 9 hàng. Chế độ tách cho mỗi nhóm một tile khác nhau: ở vòng $p$, nhóm $g$ tính tile $3p + g$.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\node[lbl, anchor=south] at (0.3,0.5) {làn cấp 0: $x[k]$};
\draw[hcmutdark, line width=0.6pt] (0.3,0.5) -- (0.3,-3.78);
\foreach \g in {0,1,2} {
  \pgfmathsetmacro{\gy}{-1.65*\g}
  \draw[memteal] (2.9,\gy) rectangle (7.8,\gy-0.22);
  \draw[tarr] (8.7,\gy-0.11) -- (7.85,\gy-0.11);
  \foreach \r in {0,1,2} {
    \pgfmathtruncatemacro{\m}{3*\g+\r}
    \pgfmathsetmacro{\yy}{\gy-0.32-0.42*\r}
    \ifnum\r=0
      \foreach \x in {3.0,4.0,5.0,7.0} \draw[pe] (\x,\yy) rectangle ++(0.7,-0.32);
      \node[lbl, anchor=east] at (2.0,\yy-0.16) {$m{=}\m$};
      \draw[hcmutdark, line width=0.6pt] (0.3,\yy-0.16) -- (1.0,\yy-0.16);
      \draw[karr] (2.05,\yy-0.16) -- (2.95,\yy-0.16);
    \else
      \foreach \x in {3.0,4.0,5.0,7.0} \draw[peoff] (\x,\yy) rectangle ++(0.7,-0.32);
      \node[sub, anchor=east] at (2.0,\yy-0.16) {$m{=}\m$ tắt};
    \fi
    \node[lbl] at (6.35,\yy-0.16) {$\cdots$};}}
\node[atxt, anchor=west] at (8.75,-0.11) {làn 0 của bộ đệm nạp trước: $W[64 \cdot 3p + n,\ k]$};
\node[atxt, anchor=west] at (8.75,-1.76) {làn 1: $W[64(3p{+}1) + n,\ k]$};
\node[atxt, anchor=west] at (8.75,-3.41) {làn 2: $W[64(3p{+}2) + n,\ k]$};
\node[lbl, anchor=west] at (8.75,-0.6) {nhóm 0 tính tile $3p$};
\node[lbl, anchor=west] at (8.75,-2.25) {nhóm 1 tính tile $3p{+}1$};
\node[lbl, anchor=west] at (8.75,-3.9) {nhóm 2 tính tile $3p{+}2$};
\node[blk, text width=15.6cm, align=left, anchor=north west] at (0,-4.95) {mục xả $c$: chỉ hàng 0, 3, 6 hợp lệ (\texttt{drn\_mask}). Hàng $3g$ là đầu ra $64(3p{+}g){+}c$ của token; requant dùng 3 hệ số;\\3 phần tử $(t{=}0,\ k{=}64(3p{+}g){+}c)$ vào bank $(3p + g + c) \bmod 9$: 3 bank khác nhau.};
\end{tikzpicture}
\captionof{figure}{Linear ở chế độ tách với $T = 1$. Mỗi nhóm nhận luồng trọng số từ làn riêng của bộ đệm nạp trước; activation $x[k]$ của token được phát tới hàng đầu của cả ba nhóm, các hàng còn lại tắt (\texttt{row\_en} $= 0$). Mỗi chu kỳ mảng dùng $3 \times 64$ byte trọng số.}\label{fig:split}
\end{minipage}\par\medskip
```

- Với $T = 2, 3$, hàng $r < T$ của mỗi nhóm là token $r$. Phần tử ghi lại có bank $(3p + c + r + g) \bmod 9$, nên các cặp $(r, g)$ cùng $r + g$ trùng bank: tối đa 3 phần tử mỗi bank. Bộ đệm ghi chúng trong tối đa 3 chu kỳ; FIFO xả giữ các mục chờ, mảng không phải dừng.
- **LM head** đi đúng đường này với $n_{out} = 49.152$: 256 vòng, chỉ hàng 0, 3, 6, đầu vào là đầu ra final RMSNorm của token cuối. Hệ số lấy theo từng hàng từ vựng $64(3p{+}g){+}c$. Logits đi tới argmax (chưa chốt).

# Bước 7: K và V vào KV cache

Linear K và V chạy như mọi Linear. Ở chế độ chung, tile $j$ của K (hoặc V) chính là KV head $j$, và hàng $m$ là token $9i + m$. Mỗi mục xả là **một chiều $c$ của 9 token**. KV cache lại cần hai hình dạng khác: từ K chứa **một chiều của 64 key**, từ V chứa **64 chiều của một key**. Bộ gom KV đổi hình dạng này.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% gom
\node[ttl, anchor=west] at (-0.8,0.75) {Bộ gom của bank $g$ (một nửa, 576 byte)};
\foreach \m in {0,...,8} {
  \node[sub, anchor=east] at (-0.05,-0.15-\m*0.3) {$m{=}\m$};
  \foreach \c in {0,...,11} \draw[cell] (\c*0.42,-\m*0.3) rectangle ++(0.4,-0.28);}
\foreach \c/\t in {0/0,1/1,2/2,3/3,11/63} \node[sub] at (\c*0.42+0.2,0.2) {\t};
\node[sub] at (2.6,0.2) {$\cdots$};
\draw[memteal] (0.84,0) rectangle (1.24,-2.68);
\node[atxt, anchor=north] at (1.04,-2.75) {cột $d$};
\draw[memhi] (0,-1.5) rectangle (5.02,-1.78);
\node[otxt, anchor=west] at (5.1,-1.64) {hàng $m$};
\node[sub, align=left, anchor=north west] at (-0.8,-3.2) {mục xả $c$ (mã 8 bit sau requant) ghi vào cột $c$\\hàng $m$: token ở vị trí $\mathrm{pos} = L_{prev} + 9i + m$};
% K write
\node[ttl, anchor=west] at (6.9,0.75) {Ghi K: cột $d$ $\rightarrow$ từ K $(\ell, b, d)$, có mặt nạ byte};
\node[lbl, anchor=east] at (7.65,0.09) {byte};
\foreach \a/\b/\t in {7.7/8.5/{0},8.55/9.35/{1},9.4/10.4/{$\cdots$},13.9/14.9/{$\cdots$},14.95/15.75/{63}} {\draw[cell] (\a,0.3) rectangle (\b,-0.12); \node[lbl] at ({(\a+\b)/2},0.09) {\t};}
\draw[memteal] (10.45,0.3) rectangle (13.85,-0.12);
\node[lbl] at (12.15,0.09) {9 byte từ $\mathrm{pos} \bmod 64$};
\node[lbl, align=left, anchor=north west] at (6.9,-0.3) {byte $n$ của từ K $(\ell, b, d)$ là $K_g[64b + n,\ d]$, với $b = \lfloor \mathrm{pos}/64 \rfloor$\\địa chỉ $1.024\ell + 64b + d = \{\ell,\ 0,\ b,\ d\}$\\64 lần ghi mỗi tile; 128 nếu 9 vị trí vắt qua hai khối key};
% V write
\node[ttl, anchor=west] at (6.9,-1.8) {Ghi V: hàng $m$ $\rightarrow$ nguyên từ V $(\ell, \mathrm{pos})$};
\foreach \x/\t in {0/{$V[\mathrm{pos},0]$},1/{$V[\mathrm{pos},1]$},2/{$\cdots$},3/{$V[\mathrm{pos},63]$}} {
  \draw[memhi] (7.7+\x*2.02,-2.1) rectangle ++(1.97,-0.42); \node[lbl] at (8.685+\x*2.02,-2.31) {\t};}
\node[lbl, align=left, anchor=north west] at (6.9,-2.65) {địa chỉ $1.024\ell + 512 + \mathrm{pos} = \{\ell,\ 1,\ \mathrm{pos}\}$; một lần ghi mỗi token};
% bank layout
\node[ttl, anchor=west] at (6.9,-3.4) {Một layer trong bank $g$: 1.024 từ 64 byte};
\draw[memteal] (6.9,-3.7) rectangle (11.35,-4.15) node[midway, lbl] {K: 8 khối key $\times$ 64 chiều};
\draw[memhi] (11.35,-3.7) rectangle (15.8,-4.15) node[midway, lbl] {V: 512 vị trí};
\node[sub] at (6.9,-4.4) {$1.024\ell$}; \node[sub] at (11.35,-4.4) {$1.024\ell + 512$};
\end{tikzpicture}
\captionof{figure}{Đường ghi KV. Bộ gom giữ một tile đã thành mã 8 bit (RoPE của K chưa chốt). Cột $d$ của bộ gom là 9 byte trong một từ K, tức K được lưu chuyển vị; hàng $m$ là nguyên một từ V. Mỗi bank ghi một từ mỗi chu kỳ trong lúc nửa kia của bộ gom nhận tile kế.}\label{fig:kv}
\end{minipage}\par\medskip
```

Ví dụ ($L_{prev} = 0$): khối token 7 có vị trí $63 \ldots 71$. Với mỗi $d$, K ghi byte 63 của từ $(\ell, 0, d)$ và byte $0 \ldots 7$ của từ $(\ell, 1, d)$, tổng 128 lần ghi. Ở chế độ tách, hàng $m = 3g + r$ là head $g$, token $r$, nên bank $g$ nhận hàng của nhóm $g$. K, V của cả lượt phải ghi xong trước QK của token đầu.

# Bước 8: QK và PV

QK và PV chạy ở chế độ tách cho từng token $t$, cả khi prefill. Nhóm $g$ làm KV head $g$; hàng $m = 3g + r$ là head câu hỏi $h = m$ (head $h$ dùng KV head $\lfloor h/3 \rfloor$).

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\foreach \px/\ttl/\op/\st/\res in {
  0/{(a) QK, token $t$, khối key $b$: chu kỳ $d = 0 \ldots 63$}/Q/K/{điểm (head $m$, key $64b{+}n$)},
  8.4/{(b) PV, token $t$: chu kỳ $l = 0 \ldots L{-}1$}/P/V/{context (head $m$, chiều $n$)}} {
\begin{scope}[shift={(\px,0)}]
\node[ttl, anchor=west] at (0,0.75) {\ttl};
\foreach \g in {0,1,2} {
  \pgfmathsetmacro{\gy}{-1.25*\g+0.3}
  \draw[memteal] (2.0,\gy) rectangle (4.75,\gy-0.16);
  \draw[tarr] (5.35,\gy-0.08) -- (4.8,\gy-0.08);
  \if\st K \node[atxt, anchor=west] at (5.4,\gy-0.08) {$K_{\g}[64b{+}n,\, d]$};
  \else \node[atxt, anchor=west] at (5.4,\gy-0.08) {$V_{\g}[l,\, n]$}; \fi
  \foreach \r in {0,1,2} {
    \pgfmathtruncatemacro{\m}{3*\g+\r}
    \pgfmathsetmacro{\yy}{\gy-0.24-0.3*\r}
    \foreach \x in {2.05,2.7,4.05} \draw[pe] (\x,\yy) rectangle ++(0.6,-0.24);
    \node[lbl] at (3.7,\yy-0.12) {$\cdots$};
    \if\op Q \node[lbl, anchor=east] at (1.6,\yy-0.12) {$Q[t, \m, d]$};
    \else \node[sub, anchor=east] at (1.6,\yy-0.12) {xác suất $(\m, l)$}; \fi
    \draw[karr] (1.65,\yy-0.12) -- (2.0,\yy-0.12);}}
\foreach \x/\t in {2.35/0,4.35/63} \node[sub] at (\x,0.47) {$n{=}\t$};
\node[lbl, anchor=north west] at (0,-3.25) {PE $(m, n)$ = \res};
\end{scope}}
% notes below
\node[blk, text width=7.6cm, align=left, anchor=north west] at (0,-3.75) {cột có $64b + n \ge L$ nhận 0 (causal mask)\\Q: bank $(t{+}d{+}h) \bmod 9$; xoay $\rho = (t{+}d) \bmod 9$\\xả cột $c$: 9 điểm của key $64b{+}c$ $\rightarrow$ requant\\(hệ số của head $m$, 9 từ cố định trong tile)};
\node[blk, text width=7.6cm, align=left, anchor=north west] at (8.4,-3.75) {xả cột $c$: 9 giá trị (head $m$, chiều $c$)\\$\rightarrow$ requant (hệ số $64m{+}c$ của bảng context) $\rightarrow$ A12\\$\rightarrow$ vùng context, phần tử $(t,\ 64m{+}c)$\\\quad ở bank $(t + c + m) \bmod 9$: 9 bank khác nhau};
\node[open, text width=7.4cm] (sm) at (3.9,-6.35) {softmax, khối chuyển điểm (chưa chốt) $\rightarrow$ toán hạng xác suất của PV};
\draw[garr] (3.9,-5.6) -- (sm.north);
\draw[karr] (12.3,-5.6) -- (12.3,-5.95);
\node[lbl, anchor=north] at (12.3,-5.95) {Linear O đọc context theo kênh gốc $64h + d$};
\end{tikzpicture}
\captionof{figure}{Attention trên mảng, chế độ tách. Nhóm $g$ nhận K hoặc V của KV head $g$ từ bank $g$; hàng $m = 3g + r$ là head câu hỏi $h = m$. (a) QK: mỗi chu kỳ một chiều $d$ của Q (9 head) và của 64 key. (b) PV: mỗi chu kỳ một key $l$; toán hạng xác suất đến từ khối chuyển điểm (chưa chốt). Hàng xám nét đứt là phần chưa chốt.}\label{fig:attn}
\end{minipage}\par\medskip
```

- QK chỉ chạy các khối key $b = 0 \ldots \lceil L/64 \rceil - 1$, với $L = \mathrm{pos} + 1$. Khối cuối có cột bị causal mask che; cạnh trên đưa 0 vào đó.
- PV chỉ bắt đầu khi softmax có max của cả hàng điểm. Tile PV ngắn hơn 64 chu kỳ được kéo dài bằng chu kỳ trống.

# Tổng kết

**Chưa chốt (không vẽ chi tiết):** khối phi tuyến và vị trí RoPE; nguồn và định dạng toán hạng xác suất của PV; nơi chứa residual; bên trong khối hậu xử lý và cách chia bank bộ đệm hệ số (phần 6); đích của bản ghi embedding và vùng ghi logits.

| Tensor | Nằm ở | Hình dạng một từ | Ghi bởi | Đọc mỗi chu kỳ |
|------|---------|-----------|---------|---------|
| W, W LM head | DDR $\rightarrow$ bộ đệm nạp trước | 64 byte: byte $k$ của 64 hàng | Công cụ đóng gói; DMA | 1 từ (chung) hoặc 3 từ (tách) |
| Đầu vào Linear, product | Bộ đệm activation | Ô 2 byte; $(t,k)$ ở bank $(t+k) \bmod 9$ | Khối phi tuyến (chưa chốt) | 9 token cùng $k$ |
| Q | Bộ đệm activation | Ô 1 byte | Xả Q, requant, RoPE | 9 head của token $t$ cùng $d$ |
| Context | Bộ đệm activation | Ô 2 byte | Xả PV, requant | (như đầu vào Linear, cho O) |
| K | KV cache bank $g$ | Một chiều của 64 key | Bộ gom KV, ghi theo byte | Từ K $(\ell, b, d)$ |
| V | KV cache bank $g$ | 64 chiều của một key | Bộ gom KV, ghi nguyên từ | Từ V $(\ell, l)$ |
| Hệ số $(M, s)$ | DDR $\rightarrow$ bộ đệm hệ số | Từ 32 bit | DMA, mỗi layer một khối | 1, 3 hoặc 9 từ mỗi mục xả |

: Mỗi tensor nằm ở đâu và đi theo hình dạng nào.
