---
title: "Trọng số từ DDR tới mảng OS-G: layout, DMA, bộ đệm nạp trước và hệ số"
date: 2026-12-08
---

```{=latex}
\usetikzlibrary{decorations.pathreplacing}
\tikzset{
  mat/.style={draw=hcmutdark, line width=0.5pt},
  thin/.style={draw=neutralgray!55, line width=0.25pt},
  lbl/.style={font=\footnotesize, text=hcmutdark, align=center, inner sep=1pt},
  sub/.style={font=\footnotesize, text=neutralgray, align=center, inner sep=1pt},
  otxt/.style={font=\footnotesize, text=accentamber!60!black, align=center, inner sep=1pt},
  rtxt/.style={font=\footnotesize, text=accentred, align=center, inner sep=1pt},
  ttl/.style={font=\footnotesize\bfseries, text=hcmutdark, align=center},
  blk/.style={draw=hcmutdark, fill=hcmutblue!10, rounded corners=2pt, font=\footnotesize, text=hcmutdark, align=center, inner sep=3pt},
  mem/.style={draw=accentteal!80!black, fill=accentteal!12, line width=0.4pt},
  memhi/.style={draw=accentamber!85!black, fill=accentamber!40, line width=0.6pt},
  cell/.style={draw=hcmutdark!60, fill=hcmutblue!8, line width=0.3pt},
  karr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=hcmutdark, line width=0.6pt},
  tarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentteal!85!black, line width=0.7pt},
  brc/.style={decorate, decoration={brace, amplitude=3pt}, draw=hcmutdark, line width=0.5pt},
}
```

# Ý chính

- Ghi chú này giải thích các đề xuất của phần 3, đoạn 1, cho đường trọng số: W nằm trong DDR thế nào, DMA đọc thế nào, bộ đệm nạp trước tổ chức ra sao, và hệ số requant để ở đâu. Bộ đệm activation và KV cache ở ghi chú [os_g_activation_kv_memory.pdf](os_g_activation_kv_memory.pdf).
- Mỗi tile W là một khối liền $64K$ byte; từ thứ $k$ của khối là cột $k$ của tile. Tile luôn dài bội số 4 KiB, nên không cần đệm.
- DMA có một cổng DDR nhưng chạy 1 luồng (prefill) hoặc 3 luồng luân phiên (decode). Không xen 3 tile trong DDR.
- Bộ đệm nạp trước nên gồm 3 làn, mỗi làn rộng 512 bit, mỗi nhóm mảng đọc một làn: 3 × 96 KiB = 288 KiB, 72 BRAM36. Giá trị 256 KiB hiện tại không chia đều cho 3 làn.
- Hệ số đọc từ DDR theo từng layer, mỗi cặp hệ số một từ 32 bit; decode chậm thêm khoảng 1%.
- Số liệu là ước tính tính tay từ phần 0, phần 4 và numerical contract v1.1, trừ chỗ ghi "đọc từ file".

# Từ vựng: tile, từ, luồng

- **W của một Linear** có $n_{out}$ hàng (đầu ra) và $K$ cột (kênh vào), theo contract §12.
- **$K$** là số kênh vào, cũng là độ dài tích vô hướng mà mỗi PE cộng dồn, và là số chu kỳ của một tile. $K = 576$ với Q, K, V, O, gate, up và LM head; $K = 1.536$ với down.
- **Tile $j$** là 64 hàng liên tiếp $64j \ldots 64j+63$ của W. Số 64 chính là $N = 64$ cột của mảng: mỗi hàng của tile đi tới một cột.
- **Từ** là 64 byte = 512 bit, bằng một từ của cổng bộ nhớ (`MEM_DW`) và bằng lượng trọng số một nhóm mảng nhận mỗi chu kỳ.
- **Yêu cầu DMA** dài tối đa 4 KiB và không vượt qua ranh giới 4 KiB (mục 0.2.4).

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) ma tran W
\node[ttl] at (1.3,2.05) {(a) Ma trận W: $n_{out}$ hàng};
\draw[mat, fill=hcmutblue!8] (0,1.4) rectangle (2.6,-1.4);
\foreach \y in {1.0,0.6,0.2,-0.2,-0.6,-1.0} \draw[thin] (0,\y) -- (2.6,\y);
\draw[memhi] (0,-0.2) rectangle (2.6,-0.6);
\node[sub, anchor=east] at (-0.05,1.2) {tile 0};
\node[sub, anchor=east] at (-0.05,0.8) {tile 1};
\node[lbl, anchor=east] at (-0.05,-0.4) {tile $j$};
\draw[brc] (0,1.45) -- node[above=2pt, sub]{$K$ kênh vào} (2.6,1.45);
\draw[karr, accentamber!80!black] (2.65,-0.4) -- (5.3,0.0);
% (b) tile j
\begin{scope}[shift={(5.5,0)}]
\node[ttl] at (1.5,2.05) {(b) Tile $j$: 64 hàng $\times$ $K$ cột};
\draw[mat, fill=accentamber!12] (0,1.0) rectangle (3.0,-1.0);
\foreach \x in {0.2,0.4,...,2.81} \draw[thin] (\x,1.0) -- (\x,-1.0);
\draw[memhi] (1.2,1.0) rectangle (1.4,-1.0);
\node[otxt, anchor=south] at (1.3,1.02) {cột $k$};
\node[sub, anchor=east] at (-0.05,0.85) {$64j$};
\node[sub, anchor=east] at (-0.05,-0.85) {$64j{+}63$};
\node[sub, anchor=west, align=left] at (3.2,0) {cột $k$ = 64 byte\\byte $n$ = $W[64j{+}n,\ k]$};
\end{scope}
% (c) DDR
\begin{scope}[shift={(1.9,-3.0)}]
\node[ttl, anchor=west] at (-1.9,0.95) {(c) Trong DDR};
\foreach \i/\t in {0/từ 0,1/từ 1,2/$\cdots$,3/từ $k$,4/$\cdots$,5/{từ $K{-}1$}}{
  \draw[cell] (\i*1.4,0.3) rectangle ++(1.35,-0.6);
  \node[font=\footnotesize, text=hcmutdark] at (\i*1.4+0.675,0) {\t};}
\draw[memhi] (3*1.4,0.3) rectangle ++(1.35,-0.6);
\node[font=\footnotesize, text=hcmutdark] at (3*1.4+0.675,0) {từ $k$};
\draw[karr] (8.6,0) -- node[above, sub]{địa chỉ tăng} (10.6,0);
\draw[brc] (8.35,-0.35) -- node[below=3pt, sub]{tile $j$ = $K$ từ liền nhau = $64K$ byte: 36 KiB khi $K = 576$, 96 KiB khi $K = 1.536$} (0,-0.35);
\node[sub, anchor=west] at (-1.9,-1.15) {Ở chu kỳ $k$ của tile, byte $n$ của từ $k$ đi tới cột $n$ của mảng.};
\end{scope}
\draw[karr, accentamber!80!black] (6.8,-1.0) -- (6.775,-2.7);
\end{tikzpicture}
\captionof{figure}{Layout một tile W. Gói lại một tile chỉ là chuyển vị bên trong tile: hàng của W thành byte trong từ, cột của W thành thứ tự từ. Công cụ đóng gói trên máy tính làm việc này.}\label{fig:tile}
\end{minipage}\par\medskip
```

# Layout W trong DDR

**Đề xuất.** Mỗi ma trận được lưu thành các tile $j = 0, 1, \ldots$ liền nhau. Trong tile, từ $k$ là cột $k$ (hình trên). Các ma trận của một layer nằm liền nhau. Mỗi ma trận bắt đầu ở địa chỉ căn 4 KiB.

| Ma trận | $n_{out} \times K$ | Số tile | Byte | Số khối 4 KiB |
|---|---|---|---|---|
| Q, O | $576 \times 576$ | 9 | 331.776 | 81 |
| K, V | $192 \times 576$ | 3 | 110.592 | 27 |
| gate, up | $1.536 \times 576$ | 24 | 884.736 | 216 |
| down | $576 \times 1.536$ | 9 | 884.736 | 216 |
| Một layer | | 81 | 3.538.944 | 864 |

: Kích thước W của một layer. Tile $K = 576$ là 36 KiB = 9 khối 4 KiB; tile down là 96 KiB = 24 khối.

**Vì sao không cần đệm.** Mỗi yêu cầu DMA phải nằm trọn trong một khối 4 KiB căn lề. Vì mọi tile dài đúng bội số 4 KiB, ta có:

- Nếu tile đầu bắt đầu ở địa chỉ căn 4 KiB thì mọi tile sau cũng vậy. Không cần chèn byte trống giữa các tile.
- Mỗi tile chia đúng thành 9 hoặc 24 yêu cầu 4 KiB. Không yêu cầu nào chứa phần của hai tile.
- Cả layer dài 864 khối 4 KiB, nên layer kế tiếp cũng bắt đầu căn lề.

Ví dụ: nếu một tile chỉ dài 36.000 byte thì tile kế bắt đầu ở địa chỉ lệch 864 byte so với ranh giới 4 KiB. Khi đó hoặc phải chèn 864 byte trống, hoặc mọi yêu cầu của tile kế phải tính lại ranh giới.

# DMA: một luồng hay ba luồng

Lõi chỉ có một cổng DDR (S1). **Luồng** là một dãy yêu cầu đọc theo địa chỉ tăng dần của một tile, cộng với chỗ ghi riêng trong bộ đệm nạp trước. Ba luồng không có nghĩa là ba cổng: DMA phát yêu cầu của ba luồng luân phiên trên cùng một cổng.

- **Chế độ chung (prefill, $T \ge 4$):** mảng dùng một tile mỗi lúc. DMA đọc tile $j$, rồi tile $j + 1$, địa chỉ tăng liên tục: **1 luồng**.
- **Chế độ tách (decode, $T \le 3$):** 3 nhóm dùng 3 tile $3p$, $3p+1$, $3p+2$ cùng lúc. Ba tile này nằm ở ba địa chỉ cách nhau 36 KiB. DMA phát 4 KiB của tile $3p$, rồi 4 KiB của tile $3p+1$, rồi 4 KiB của tile $3p+2$, rồi quay lại: **3 luồng**. Mỗi yêu cầu vẫn là một burst 4 KiB liền.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a) chung
\node[ttl, anchor=west] at (-0.2,0.55) {(a) Chế độ chung: 1 luồng};
\foreach \t/\x in {$j$/0,$j{+}1$/4.2} {
  \foreach \c in {0,...,8} \draw[cell] (\x+\c*0.44,0) rectangle ++(0.44,-0.42);
  \node[sub, anchor=north] at (\x+1.98,-0.45) {tile \t};}
\foreach \c in {1,...,9} \node[font=\scriptsize, text=hcmutdark] at (\c*0.44-0.22,-0.21) {\c};
\foreach \c in {10,...,18} \node[font=\scriptsize, text=hcmutdark] at (4.2+\c*0.44-4.18,-0.21) {\c};
\node[sub, anchor=west] at (8.3,-0.21) {$\cdots$};
\node[blk, anchor=west] (pf1) at (10.2,-0.21) {bộ đệm\\nạp trước};
\draw[karr] (9.0,-0.21) -- (pf1.west);
% (b) tach
\begin{scope}[shift={(0,-1.85)}]
\node[ttl, anchor=west] at (-0.2,0.55) {(b) Chế độ tách: 3 luồng, luân phiên mỗi 4 KiB};
\foreach \g/\x in {0/0,1/4.2,2/8.4} {
  \foreach \c in {0,...,8} \draw[cell] (\x+\c*0.42,0) rectangle ++(0.42,-0.42);
  \node[sub, anchor=north] at (\x+1.89,-0.45) {tile $3p{+}\g$};
  \foreach \c in {0,1,2} {\pgfmathtruncatemacro{\o}{3*\c+\g+1}
    \node[font=\scriptsize, text=hcmutdark] at (\x+\c*0.42+0.21,-0.21) {\o};}
  \node[font=\scriptsize, text=neutralgray] at (\x+1.5,-0.21) {$\cdots$};
  \draw[tarr] (\x+1.89,-0.85) -- ++(0,-0.4) node[below, font=\footnotesize, text=accentteal!60!black] {làn \g\ $\to$ nhóm \g};}
\end{scope}
% (c) xen
\begin{scope}[shift={(0,-4.5)}]
\node[ttl, anchor=west] at (-0.2,0.55) {(c) Nếu xen 3 tile trong DDR (không chọn)};
\foreach \i in {0,...,11} {\pgfmathtruncatemacro{\g}{mod(\i,3)}\pgfmathtruncatemacro{\k}{\i/3}
  \ifnum\g=0 \draw[memhi] (\i*0.86,0) rectangle ++(0.86,-0.42); \else \draw[cell] (\i*0.86,0) rectangle ++(0.86,-0.42); \fi
  \node[font=\scriptsize, text=hcmutdark] at (\i*0.86+0.43,-0.21) {$g\g{:}k\k$};}
\node[sub, anchor=west] at (10.4,-0.21) {$\cdots$};
\node[otxt, anchor=west, align=left] at (0,-0.85) {prefill chỉ cần tile $3p$ (ô vàng): hoặc đọc 1 từ bỏ 2 từ (mất burst), hoặc giữ cả 3 tile};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Thứ tự DMA phát yêu cầu. Mỗi ô là một yêu cầu 4 KiB; số trong ô là thứ tự phát. (a) Prefill đọc tile nối tiếp. (b) Decode luân phiên 3 tile, mỗi tile vào một làn của bộ đệm nạp trước. (c) Xen 3 tile theo từng từ ($g$: tile $3p{+}g$, $k$: chỉ số từ) cho decode một luồng liền, nhưng làm hỏng prefill.}\label{fig:dma}
\end{minipage}\par\medskip
```

**Vì sao không xen 3 tile trong DDR.** Nếu các từ của tile $3p$, $3p+1$, $3p+2$ xen nhau (hình c), decode đọc được một luồng liền. Nhưng prefill dùng mỗi tile cho mọi khối token rồi mới sang tile kế. Khi đó có hai cách, đều xấu:

- Chỉ đọc tile $3p$: mỗi lần đọc 1 từ rồi bỏ 2 từ. Mỗi yêu cầu chỉ còn 64 byte, không còn burst.
- Đọc cả khối liền: kéo theo hai tile chưa dùng, nên bộ đệm phải giữ cả 3 tile trong lúc chỉ dùng 1. Với down là $3 \times 96 = 288$ KiB, cộng 288 KiB cho 3 tile kế, gấp đôi dung lượng hiện có.

**Cái giá của 3 luồng.** DDR phải đổi hàng nhớ khi chuyển giữa ba tile, tối đa một lần mỗi 4 KiB. Giả định S2 (70–90% đỉnh) được hiểu là đã bao gồm việc này; cần xác nhận khi đo DDR bằng RTL đại diện.

# Thứ tự tile gate và up

**Vì sao cần chốt.** Nếu đoạn FFN nhân SiLU(gate) với up ngay trên đường xả, kết quả gate của tile $j$ phải có trước khi up của tile $j$ xả. Thứ tự tile quyết định bộ đệm SiLU lớn bao nhiêu. Nếu đoạn FFN không gộp thì thứ tự này không tốn gì.

**Đề xuất:**

- **Prefill:** gate tile $j$ (cho mọi khối token), rồi up tile $j$, rồi gate tile $j + 1$, … Bộ đệm SiLU giữ $T \times 64$ giá trị: 512 × 64 = 32.768 giá trị ở $T = 512$.
- **Decode:** vòng gate $p$ (tile $3p \ldots 3p+2$), rồi vòng up $p$, rồi vòng gate $p + 1$, … Mỗi vòng vẫn chỉ chứa tile của một Linear, như mục 4.8.1. Bộ đệm SiLU giữ $3 \times 64 \times T$ giá trị.
- **Trong DDR:** gate và up là hai ma trận riêng, mỗi ma trận lưu tile liền như mục trên. Thứ tự đọc do bộ điều phối và DMA quyết, không nằm trong layout.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\node[lbl, anchor=east] at (-0.15,0) {prefill};
\foreach \i/\t in {0/gate 0,1/up 0,2/gate 1,3/up 1,4/gate 2,5/up 2}{
  \pgfmathtruncatemacro{\u}{mod(\i,2)}
  \ifnum\u=0 \draw[cell] (\i*1.55,0.25) rectangle ++(1.5,-0.5); \else \draw[memhi] (\i*1.55,0.25) rectangle ++(1.5,-0.5); \fi
  \node[font=\footnotesize, text=hcmutdark] at (\i*1.55+0.75,0) {\t};}
\node[sub, anchor=west] at (9.35,0) {$\cdots$ up 23};
\node[sub, anchor=north] at (0.75,-0.3) {57 khối token};
\node[lbl, anchor=east] at (-0.15,-1.2) {decode};
\foreach \i/\t in {0/{gate 0,1,2},1/{up 0,1,2},2/{gate 3,4,5},3/{up 3,4,5}}{
  \pgfmathtruncatemacro{\u}{mod(\i,2)}
  \ifnum\u=0 \draw[cell] (\i*2.3,-0.95) rectangle ++(2.25,-0.5); \else \draw[memhi] (\i*2.3,-0.95) rectangle ++(2.25,-0.5); \fi
  \node[font=\footnotesize, text=hcmutdark] at (\i*2.3+1.125,-1.2) {\t};}
\node[sub, anchor=west] at (9.35,-1.2) {$\cdots$ up 21,22,23};
\node[sub, anchor=north] at (1.125,-1.5) {một vòng: 3 nhóm};
\end{tikzpicture}
\captionof{figure}{Thứ tự tile gate và up đề xuất. Kết quả của một ô gate (xanh) chờ ở bộ đệm SiLU tới khi ô up (vàng) kế tiếp xả.}\label{fig:gateup}
\end{minipage}\par\medskip
```

**Bảng mô tả và thứ tự đọc.** Theo B5, bảng mô tả cho địa chỉ gốc của **mọi** tensor, không riêng gate và up. Trong một ma trận, địa chỉ tile $j$ = địa chỉ gốc + $j \cdot 64K$, do phần cứng tự tính. Thứ tự đọc các tile là thứ tự lịch chạy, cố định trong bộ điều phối; bảng mô tả không chứa thứ tự.

# Embedding và LM head: một bản hay hai bản

Contract buộc embedding và LM head dùng **chung một bộ mã W8** (contract §3, §11). Điều đó nói về giá trị mã, không cấm lưu hai bản giống hệt nhau ở hai layout khác nhau. Số học không đổi nếu cả hai bản được tạo từ cùng một tensor.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\node[ttl] at (3.2,0.75) {(a) Một bản, layout của LM head};
\foreach \i in {0,...,8} {\draw[cell] (\i*0.72,0.4) rectangle ++(0.68,-0.9);
  \draw[memhi] (\i*0.72+0.25,0.4) rectangle ++(0.09,-0.9);}
\node[sub, anchor=west] at (6.5,-0.05) {$\cdots$ 576 từ};
\node[otxt, align=center] at (3.2,-1.05) {hàng $v$ = byte $v \bmod 64$ của mọi từ trong tile $\lfloor v/64 \rfloor$};
\node[sub] at (3.2,-1.5) {đọc 36 KiB, giữ 576 byte};
\begin{scope}[shift={(8.6,0)}]
\node[ttl] at (3.0,0.75) {(b) Thêm bản theo hàng cho embedding};
\foreach \i in {0,...,8} \draw[memhi] (\i*0.58,0.4) rectangle ++(0.55,-0.9);
\draw[cell] (9*0.58,0.4) rectangle ++(0.55,-0.9);
\node[font=\scriptsize, text=hcmutdark, rotate=90] at (9*0.58+0.275,-0.05) {$M$, shift};
\node[otxt, align=center] at (3.0,-1.05) {bản ghi $v$: 576 byte mã + 1 từ hệ số = 10 từ};
\node[sub] at (3.0,-1.5) {đọc 640 byte};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Đọc một hàng embedding. (a) Với một bản theo layout tile, mỗi byte của hàng nằm ở một từ khác nhau, nên phải đọc cả tile. (b) Bản thứ hai lưu theo hàng; từ cuối chứa cặp hệ số đổi sang residual của hàng đó.}\label{fig:emb}
\end{minipage}\par\medskip
```

| | Một bản | Hai bản |
|---|---|---|
| Dung lượng DDR | 27 MiB | 27 + 30 MiB (trên 2 GiB) |
| Đọc mỗi token | 36 KiB = 9 yêu cầu | 640 byte = 1 yêu cầu (2 nếu bản ghi vắt qua ranh giới 4 KiB) |
| Prefill $T = 512$ | 1,09–1,41 ms | 19–25 µs |
| Decode | 2,1–2,8 µs mỗi token | gần 0 |
| Nạp trọng số vào DDR | 128,25 MiB | thêm 23% |
| Công cụ đóng gói | một bản | ghi hai bản từ cùng tensor, kiểm tra khớp từng byte |

: So sánh, với băng thông DDR 13,4–17,3 GB/s (S2).

**Nhận xét.** Lợi về thời gian nhỏ: khoảng 0,4% thời gian prefill, khoảng 0,03% thời gian decode. Lợi thật là đường embedding đơn giản hơn: một yêu cầu ngắn thay vì đọc 36 KiB rồi nhặt một byte trong mỗi từ, và hệ số đổi scale của hàng nằm sẵn trong bản ghi. Giá phải trả là 30 MiB DDR (khoảng 1,5% của 2 GiB) và thời gian nạp dài hơn. **Đề xuất: hai bản**, theo hướng của bạn. Đặc tả phải ghi rõ bản embedding được suy ra từ cùng bộ mã W.

# BRAM, URAM và bộ đệm nạp trước

## Cấu trúc BRAM36 và URAM288

Theo AMD UG573:

| | BRAM36 | URAM288 |
|---|---|---|
| Dung lượng | 36 Kb (4 KiB dữ liệu + bit chẵn lẻ) | 288 Kb (32 KiB dữ liệu + 4 KiB chẵn lẻ) |
| Hình dạng | Chọn được: 1K × 36 (hai cổng độc lập), hoặc 512 × 72 (1 cổng đọc + 1 cổng ghi), và các dạng hẹp hơn | Cố định 4K × 72 bit, gồm 64 bit dữ liệu và 8 bit dùng làm chẵn lẻ hoặc dữ liệu |
| Cổng | Hai cổng, mỗi chu kỳ mỗi cổng đọc hoặc ghi; hoặc một đọc một ghi | Hai cổng, mỗi chu kỳ mỗi cổng đọc hoặc ghi một lần |
| Ghi từng byte | Có | Có, 9 bit cho phép ghi cho từ 72 bit |
| Ghép sâu | Qua logic chọn ở đầu ra | Có đường ghép sẵn giữa các khối |
| Ngân sách một SLR (S4) | $\approx$ 720 khối | $\approx$ 320 khối |

: Hai loại bộ nhớ khối của UltraScale+.

URAM chứa nhiều gấp 8 lần nhưng chỉ rộng 72 bit. BRAM nhỏ nhưng nhiều khối, nên ghép được thành bộ nhớ rất rộng.

## Ghép BRAM thành một bộ nhớ rộng

Để đọc 512 bit trong một chu kỳ, ghép **8 BRAM36 cạnh nhau** ở dạng 512 × 72. Cả 8 khối nhận cùng địa chỉ; khối $i$ giữ byte $8i \ldots 8i+7$ của từ. Một hàng 8 khối như vậy chứa 512 từ × 64 byte = 32 KiB. Muốn sâu hơn thì xếp thêm hàng 8 khối và chọn hàng theo các bit cao của địa chỉ.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\foreach \r/\lab in {0/{từ 0..511},1/{từ 512..1023},2/{từ 1024..1535}} {
  \foreach \i in {0,...,7} {\draw[mem] (\i*1.15,-\r*0.75) rectangle ++(1.05,-0.6);
    \ifnum\r=0 \node[font=\footnotesize, text=hcmutdark] at (\i*1.15+0.525,-0.3) {khối \i}; \fi}
  \node[sub, anchor=east] at (-0.1,-\r*0.75-0.3) {\lab};}
\draw[karr] (-2.4,0.55) -- node[above, sub]{địa chỉ từ} (-0.2,0.55);
\draw[karr] (-0.2,0.55) -| (9.6,-0.3);
\node[blk] (mx) at (10.6,-0.9) {chọn\\hàng};
\foreach \r in {0,1,2} \draw[karr] (9.2,-\r*0.75-0.3) -- (mx.west|-0,-\r*0.75-0.3);
\draw[karr] (mx.east) -- ++(0.6,0) node[right, lbl]{512 bit};
\node[sub, anchor=north, align=center] at (4.55,-2.25) {khối $i$ của mỗi hàng giữ byte $8i \ldots 8i{+}7$ của từ\\8 khối rộng $\times$ 3 hàng = 24 BRAM36 = 1.536 từ = 96 KiB; mỗi chu kỳ đọc 512 bit và ghi 512 bit};
\end{tikzpicture}
\captionof{figure}{Một làn của bộ đệm nạp trước: 24 BRAM36 ở dạng 512 $\times$ 72, chỉ dùng 64 bit dữ liệu mỗi khối.}\label{fig:lane}
\end{minipage}\par\medskip
```

## Yêu cầu và chỗ dễ xung đột

Mỗi chu kỳ, bộ đệm nạp trước phải:

- Chế độ chung: đọc 1 từ (cho cả mảng) và nhận 1 từ từ DMA.
- Chế độ tách: đọc 3 từ, mỗi nhóm một từ của tile riêng, và nhận 1 từ từ DMA.

Một hàng BRAM chỉ có một cổng đọc. Vì vậy 3 lần đọc của chế độ tách phải rơi vào 3 phần nhớ khác nhau. Nếu chia 256 KiB hiện tại thành 8 phần 32 KiB và rải từ theo **số dư** (từ $w$ vào phần $w \bmod 8$), thì xung đột:

- Một tile có $K = 576$ từ, vì mỗi kênh vào $k$ là một từ.
- 576 chia hết cho 8. Nếu ba tile đặt liền nhau, từ $k$ của tile $3p+g$ là từ $576g + k$, vào phần $(576g + k) \bmod 8 = k \bmod 8$. Cả ba nhóm cùng đọc một phần ở mọi chu kỳ.

Nếu rải theo dải địa chỉ (từ $w$ vào phần $\lfloor w/512 \rfloor$) thì ba tile liền nhau không đụng nhau, vì một tile dài hơn một phần. Nhưng khi decode, DMA ghi xen 4 KiB của ba tile (hình DMA b), nên tile không còn liền nhau trong bộ đệm. Cách gọn nhất là cho mỗi nhóm một làn riêng.

## Đề xuất: ba làn

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\node[ttl] at (2.4,0.75) {(a) Chế độ tách};
\foreach \g in {0,1,2} {
  \draw[mem] (0,-\g*0.75) rectangle ++(4.8,-0.55);
  \node[font=\footnotesize, text=hcmutdark] at (2.4,-\g*0.75-0.275) {làn \g: phần của tile $3p{+}\g$};
  \draw[tarr] (4.8,-\g*0.75-0.275) -- ++(0.7,0) node[right, font=\footnotesize, text=accentteal!60!black] {nhóm \g};}
\draw[karr, accentamber!80!black] (1.6,-2.55) -- (1.6,-2.15);
\node[otxt, anchor=north] at (1.6,-2.55) {cùng vị trí đọc ở 3 làn};
\draw[karr] (-1.3,-0.95) node[left, lbl]{DMA} -- (0,-0.95);
\begin{scope}[shift={(8.6,0)}]
\node[ttl] at (2.4,0.75) {(b) Chế độ chung};
\foreach \g in {0,1,2} \draw[mem] (0,-\g*0.75) rectangle ++(4.8,-0.55);
\draw[memhi] (0,0) rectangle (4.8,-0.55); \node[font=\footnotesize, text=hcmutdark] at (2.4,-0.275) {tile $j$ đang dùng lại};
\node[font=\footnotesize, text=hcmutdark] at (2.4,-1.025) {tile $j{+}1$ đang nạp};
\node[font=\footnotesize, text=neutralgray] at (2.4,-1.775) {tile $j{+}2$ hoặc trống};
\draw[karr] (4.8,-0.275) -- ++(0.6,0) node[right, lbl]{cả mảng};
\node[sub, anchor=north] at (2.4,-2.25) {3 làn nối thành vòng: làn 0 $\to$ 1 $\to$ 2 $\to$ 0};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Bộ đệm nạp trước 3 làn, mỗi làn 96 KiB. (a) Decode: làn $g$ chỉ cấp nhóm $g$; ba làn đọc cùng vị trí, lệch nhau một chu kỳ theo độ lệch nhóm. (b) Prefill: ba làn nối thành một vòng; tile down vừa đúng một làn.}\label{fig:lanes}
\end{minipage}\par\medskip
```

- **Tổ chức:** 3 làn, mỗi làn 8 BRAM36 rộng × 3 hàng = 1.536 từ = 96 KiB. Tổng 288 KiB, 72 BRAM36, khoảng 10% ngân sách BRAM.
- **Decode:** làn $g$ cấp nhóm $g$. DMA ghi mẩu 4 KiB của tile $3p+g$ vào làn $g$. Ba nhóm tiêu thụ cùng tốc độ, nên ba làn dùng chung một con trỏ.
- **Prefill:** ba làn nối thành một vòng 4.608 từ. Tile đang dùng lại và tile đang nạp nằm ở hai làn; làn thứ ba cho DMA chạy trước thêm một tile.
- **Dung lượng đủ:** prefill cần tile đang dùng cộng tile kế, tối đa 2 × 96 KiB (down). Decode cần khoảng 105 KiB để đuổi kịp (S2). 288 KiB đáp ứng cả hai.
- **Phương án nhỏ nhất:** 3 làn × 64 KiB = 192 KiB, 48 BRAM36. Vừa đúng tile down đang dùng cộng tile kế, không còn dư.
- **Hệ quả:** `PREFETCH_BYTES` (phần 1) và ghi chú 64 BRAM36 ở S4 (phần 0) phải sửa. Hai phần này đã chốt, nên phải mở lại để rà soát. Chính sách mức đầy và thời điểm phát yêu cầu thuộc phần 5.

# Hệ số requant và các bảng khác

## File 2,8 MB là gì

Đó là `quantize/results/numerical/shared_smooth/artifact_fold/coefficients.safetensors`, bộ hệ số của numerical contract v1.1, dài 2.801.844 byte, gồm 1.935 tensor. Mỗi cặp hệ số lưu $M$ ở INT32 và shift ở INT8 (contract §12), tức 5 byte mỗi cặp. Đọc từ file:

| Nhóm | Mỗi layer | Giá trị | Lúc chạy |
|---|---|---|---|
| Smoothing của 7 Linear (`*.smooth`) | 4.992 cặp | Mọi cặp bằng (32768, 15), tức nhân 1 | Không cần: v1.1 đã gộp |
| Requant khi xả: đầu ra Q, K, V, O, gate, up, down; PV; QK | 5.769 cặp | $M$ 32.768–65.535, shift 19–33 | Cần (đoạn 1) |
| Tích FFN (`product`) | 1.536 cặp | $M$ 16 bit, shift 20–27 | Cần (đoạn 4) |
| Gamma của 2 RMSNorm | 1.152 cặp | $M$ có dấu, tới 24 bit, shift 15–32 | Cần (đoạn 3) |
| Vô hướng: RoPE, softmax, RMSNorm, residual | khoảng 30 giá trị | | Cần (đoạn 2–3) |
| Bảng PWL của SiLU | 33 điểm gãy, 32 bộ (độ dốc, giao điểm, shift) | | Cần (đoạn 4) |
| Toàn cục: ROM RoPE cos, sin | $2 \times 512 \times 32$ INT16 = 64 KiB | | Cần (đoạn 2) |
| Toàn cục: LUT RMSNorm, LUT mũ softmax, gamma cuối | 128 B, 32 B, 576 cặp | | Cần |
| Theo hàng từ vựng: LM head, embedding | 49.152 cặp mỗi loại | $M$ 16 bit, shift 15–28 | Cần |

: Nội dung file hệ số v1.1, đọc bằng safetensors.

## Dung lượng thật cần lúc chạy

Mọi cặp hệ số vừa một từ 32 bit: $M$ có dấu 25 bit (giá trị tuyệt đối lớn nhất trong file nhỏ hơn $2^{24}$) và shift có dấu 7 bit (từ −11 tới 33). Bỏ nhóm smoothing:

- Mỗi layer: 8.584 từ = 33,5 KiB; làm tròn thành 36 KiB (9 khối 4 KiB). 30 layer: khoảng 1,05 MiB.
- Toàn cục: khoảng 67 KiB, phần lớn là ROM RoPE.
- LM head: 192 KiB. Embedding: 192 KiB, nằm trong bản ghi hàng nếu chọn hai bản.

## Hai cách và đề xuất

| | Giữ hết trên chip | Đọc theo layer |
|---|---|---|
| Bộ nhớ trên chip | khoảng 1,45 MiB: khoảng 46 URAM hoặc 360 BRAM36 | 2 × 36 KiB cho layer đang dùng và layer kế (18 BRAM36), cộng 67 KiB toàn cục (17 BRAM36) và một FIFO nhỏ cho hệ số LM head |
| Đọc thêm từ DDR mỗi token decode | 0 | 30 × 36 KiB + 192 KiB = 1,24 MiB, khoảng +1% thời gian decode (+0,08–0,10 ms) |
| Prefill | 0 | Không đáng kể |

: Hai cách giữ hệ số.

**Đề xuất: đọc theo layer.** URAM đang chật vì KV cache cần 192 khối (ghi chú activation và KV), nên không nên dùng 46 URAM cho hệ số. Khối hệ số của layer $\ell + 1$ nằm ngay trước W của layer đó trong DDR, theo thứ tự dùng, và được nạp trong lúc layer $\ell$ chạy. Mục tiêu decode B0 hiện chỉ tính byte trọng số, nên phải cộng thêm khoảng 1% này.

Cách đọc hệ số trên chip (mỗi chu kỳ 1 cặp cho Linear chung, 3 cặp cho Linear tách, 9 cặp cho PV) được chốt cùng khối requant ở phần 6.

# Các quyết định cần chốt

| # | Mục | Đề xuất |
|--|------------|------------------------------------------|
| W1 | Layout tile W | Tile liền $64K$ byte; từ $k$ là cột $k$; ma trận căn 4 KiB |
| W2 | DMA | 1 luồng khi chế độ chung; 3 luồng luân phiên mỗi 4 KiB khi chế độ tách; không xen tile trong DDR |
| W3 | Thứ tự gate, up | Prefill: gate $j$ rồi up $j$. Decode: vòng gate $p$ rồi vòng up $p$. Hai ma trận lưu riêng |
| W4 | Embedding và LM head | Hai bản: LM head theo tile; embedding theo hàng, 10 từ mỗi hàng gồm hệ số |
| W5 | Bảng mô tả | Phần đầu bảng cộng danh sách mục (loại, layer, địa chỉ, độ dài); đã đồng ý |
| W6 | Bộ đệm nạp trước | 3 làn × 96 KiB = 288 KiB, 72 BRAM36; mở lại phần 0 và phần 1 |
| W7 | Hệ số | Đọc theo layer; một từ 32 bit mỗi cặp; bỏ hệ số smoothing; cộng khoảng 1% vào B0 |

: Quyết định của đợt 1, phần 3.

Nguồn số liệu: phần 0 (S1–S4, mục 0.2.4), phần 4 (mục 4.6, 4.8, 4.9), numerical contract v1 §3, §11–13 và v1.1 §5, §8; file hệ số ở trên; AMD UG573 cho cấu trúc BRAM36 và URAM288.
