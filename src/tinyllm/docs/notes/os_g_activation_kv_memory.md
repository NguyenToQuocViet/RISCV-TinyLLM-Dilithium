---
title: "Bộ đệm activation và KV cache cho matmul engine OS-G"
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
  atxt/.style={font=\footnotesize, text=accentteal!60!black, align=center, inner sep=1pt},
  rtxt/.style={font=\footnotesize, text=accentred, align=center, inner sep=1pt},
  ttl/.style={font=\footnotesize\bfseries, text=hcmutdark, align=center},
  blk/.style={draw=hcmutdark, fill=hcmutblue!10, rounded corners=2pt, font=\footnotesize, text=hcmutdark, align=center, inner sep=3pt},
  mem/.style={draw=accentteal!80!black, fill=accentteal!12, line width=0.4pt},
  memhi/.style={draw=accentamber!85!black, fill=accentamber!45, line width=0.5pt},
  memred/.style={draw=accentred, fill=accentred!25, line width=0.5pt},
  memteal/.style={draw=accentteal!85!black, fill=accentteal!40, line width=0.5pt},
  cell/.style={draw=hcmutdark!45, fill=hcmutblue!6, line width=0.25pt},
  karr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=hcmutdark, line width=0.6pt},
  tarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentteal!85!black, line width=0.7pt},
  oarr/.style={-{Stealth[length=1.6mm,width=1.3mm]}, draw=accentamber!85!black, line width=0.7pt},
  brc/.style={decorate, decoration={brace, amplitude=3pt}, draw=hcmutdark, line width=0.5pt},
}
```

# Ý chính

- Bộ đệm activation cấp 9 phần tử mỗi chu kỳ cho cạnh trái và nhận 9 kết quả mỗi chu kỳ từ đường xả. Các phép đọc và ghi theo những hình dạng khác nhau, nên 9 phần tử của một chu kỳ phải luôn nằm ở 9 bank khác nhau.
- Đề xuất: phần tử (token $t$, kênh $k$) vào bank $(t + k) \bmod 9$. Cách này không xung đột ở mọi phép đọc và ghi của đoạn 1, trừ ghi khi xả ở chế độ tách với $T = 2, 3$; trường hợp đó chậm tối đa 3 lần nhưng vẫn dư thời gian. Context lưu theo thứ tự kênh gốc, nên **không cần thứ tự $k' = 9d + h$** cho O.
- Mỗi phần tử chiếm một ô 18 bit (hoặc 9 bit với dữ liệu 8 bit) trong từ URAM 72 bit, để ghi riêng từng phần tử bằng bit cho phép ghi theo byte.
- KV cache có 3 bank, mỗi KV head một bank. Từ K chứa 64 key ở một chiều $d$; từ V chứa 64 chiều của một key. Kết quả xả của K, V được gom một tile rồi mới ghi: K ghi theo byte, V ghi nguyên từ. KV cache cần 192 URAM, nhiều hơn ước tính 160 ở phần 0.
- Xung đột bank đã được kiểm bằng script với mọi mẫu truy cập, $T = 512$ và $T = 1, 2, 3$. Dung lượng là ước tính tính tay.

# Các phép đọc và ghi bộ đệm activation

Gọi $t$ là chỉ số token trong lượt ($0 \ldots T-1$) và $k$ là chỉ số kênh của tensor ($0 \ldots 575$, hoặc $0 \ldots 1.535$ với product). Một tensor activation là một bảng $T$ hàng × $K$ cột. Với Q và context, kênh $k = 64h + d$: head $h$, chiều $d$.

| Phép | Đọc hay ghi | 9 phần tử của một chu kỳ |
|---|---|---|
| Linear, chế độ chung | Ghi khi xả | 9 token $9i \ldots 9i{+}8$, cùng kênh ra $64j + c$ |
| Linear, chế độ chung | Đọc ở cạnh trái | 9 token $9i \ldots 9i{+}8$, cùng kênh vào $k$ |
| Linear, chế độ tách | Ghi khi xả | $T$ token, mỗi token 3 kênh $64(3p{+}g) + c$, $g = 0, 1, 2$ |
| Linear tách, LM head | Đọc ở cạnh trái | $T$ token, cùng kênh $k$ |
| QK | Đọc Q ở cạnh trái | 1 token $t$, 9 head ở cùng chiều $d$ |
| PV | Ghi context khi xả | 1 token $t$, 9 head ở cùng chiều $c$ |

: Các mẫu truy cập bộ đệm activation của đoạn 1 (phần 4, mục 4.5, 4.7).

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\bw{0.44}\def\rh{0.2}
\newcommand{\grid}{%
  \foreach \b in {0,...,8} \draw[cell] (\b*\bw,0) rectangle ++(\bw-0.03,-9*\rh);
  \foreach \r in {1,...,8} \draw[thin] (0,-\r*\rh) -- (9*\bw-0.03,-\r*\rh);}
% (a)
\node[ttl] at (2.0,0.75) {(a) Linear chế độ chung};
\grid
\fill[accentamber!80] (1*\bw+0.18,0) rectangle ++(0.08,-9*\rh);
\node[otxt] at (2.0,0.3) {9 token, cùng kênh $k$};
\node[sub, rotate=90] at (-0.3,-0.9) {token $t$};
\node[sub] at (2.0,-2.1) {kênh $k$: 9 đoạn 64 kênh};
% (b)
\begin{scope}[shift={(5.3,0)}]
\node[ttl] at (2.0,0.75) {(b) QK đọc Q, PV ghi context};
\grid
\foreach \b in {0,...,8} \fill[accentteal!90] (\b*\bw+0.12,-4*\rh) rectangle ++(0.08,-\rh);
\node[atxt] at (2.0,0.3) {1 token, 9 head ở cùng chiều $d$};
\node[sub] at (2.0,-2.1) {đoạn $h$ = head $h$};
\end{scope}
% (c)
\begin{scope}[shift={(10.6,0)}]
\node[ttl] at (2.0,0.75) {(c) Linear tách, $T = 1$, xả};
\grid
\foreach \b in {3,4,5} \fill[accentamber!80] (\b*\bw+0.22,0) rectangle ++(0.08,-\rh);
\node[otxt] at (2.0,0.3) {token 0, 3 tile của vòng $p$};
\node[sub] at (2.0,-2.1) {vòng $p = 1$: tile 3, 4, 5};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Hình dạng 9 phần tử (hoặc 3 khi tách) của một chu kỳ trên bảng tensor token $\times$ kênh. Mỗi cột ô là một đoạn 64 kênh; vạch màu là các phần tử được truy cập. Bộ đệm phải phục vụ cả vạch dọc (a) lẫn hàng rải cách 64 kênh (b, c).}\label{fig:shapes}
\end{minipage}\par\medskip
```

**Ràng buộc.** Bộ đệm gồm 9 **bank**. Mỗi bank là một cột URAM có cổng riêng: mỗi chu kỳ một lần đọc (cổng A) và một lần ghi (cổng B). Nếu hai phần tử của cùng một chu kỳ rơi vào một bank thì phải tốn thêm chu kỳ.

# Cách A: bank theo token và thứ tự $k'$

Đây là cách các ghi chú trước ngầm dùng: bank = $t \bmod 9$.

- Linear chế độ chung: 9 token rơi vào 9 bank. Tốt.
- QK và PV: 9 phần tử thuộc **một** token, nên cùng một bank. Xung đột 9 lần.

Cách sửa của cách A là dùng **từ rộng**: một từ chứa 9 head của cùng một chiều $d$. Muốn vậy Q và context phải được lưu theo thứ tự kênh

$$
k' = 9d + h,
$$

thay cho thứ tự gốc $k = 64h + d$. Khi đó QK đọc một từ, PV ghi một từ. Vì context lưu theo $k'$, Linear O phải đọc kênh vào theo $k'$, nên công cụ đóng gói xếp lại các cột của $W_O$. Đây chính là nguồn gốc của $k'$ ở mục 4.8.1.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\cw{0.82}
\node[lbl, anchor=east] at (-0.15,0) {thứ tự gốc $k$};
\foreach \i/\t in {0/{h0d0},1/{h0d1},2/{h0d2},3/$\cdots$,4/{h1d0},5/{h1d1},6/$\cdots$,7/{h8d0},8/$\cdots$}{
  \draw[cell] (\i*\cw,0.22) rectangle ++(\cw-0.03,-0.44);
  \node[font=\scriptsize, text=hcmutdark] at (\i*\cw+0.4,0) {\t};}
\foreach \i in {0,4,7} \draw[memteal] (\i*\cw,0.22) rectangle ++(\cw-0.03,-0.44);
\foreach \i/\t in {0/{h0d0},4/{h1d0},7/{h8d0}} \node[font=\scriptsize, text=hcmutdark] at (\i*\cw+0.4,0) {\t};
\node[lbl, anchor=east] at (-0.15,-1.1) {thứ tự $k' = 9d + h$};
\foreach \i/\t in {0/{h0d0},1/{h1d0},2/$\cdots$,3/{h8d0},4/{h0d1},5/{h1d1},6/$\cdots$,7/{h8d1},8/$\cdots$}{
  \draw[cell] (\i*\cw,-0.88) rectangle ++(\cw-0.03,-0.44);
  \node[font=\scriptsize, text=hcmutdark] at (\i*\cw+0.4,-1.1) {\t};}
\foreach \i in {0,1,2,3} \draw[memteal] (\i*\cw,-0.88) rectangle ++(\cw-0.03,-0.44);
\foreach \i/\t in {0/{h0d0},1/{h1d0},2/$\cdots$,3/{h8d0}} \node[font=\scriptsize, text=hcmutdark] at (\i*\cw+0.4,-1.1) {\t};
\draw[brc] (4*\cw-0.03,-1.37) -- node[below=3pt, sub]{một từ: 9 head ở chiều $d = 0$} (0,-1.37);
\node[sub, anchor=west, align=left] at (7.6,0.0) {9 phần tử QK cần ở chu kỳ $d = 0$\\nằm rải trong cả hàng};
\node[sub, anchor=west, align=left] at (7.6,-1.1) {nằm liền trong một từ:\\đọc 1 từ mỗi chu kỳ};
\end{tikzpicture}
\captionof{figure}{Thứ tự $k'$ của cách A cho một token. Các ô xanh lục là 9 phần tử QK đọc ở chiều $d = 0$. Xếp lại theo $k'$ đưa chúng vào một từ.}\label{fig:kprime}
\end{minipage}\par\medskip
```

Cách A còn hai điểm yếu:

- Xả Linear ở chế độ chung ghi mỗi bank một phần tử, tức một phần của từ 9 phần tử. Muốn ghi riêng từng phần tử mà không phải đọc lại từ cũ, mỗi phần tử cần một ô 18 bit (mục ô phần tử bên dưới). Từ 9 phần tử khi đó rộng 162 bit, phải dùng 3 URAM (216 bit) cho mỗi bank, tức chỉ dùng khoảng 50% với dữ liệu 12 bit.
- Xả Linear ở chế độ tách với $T = 1$ (decode) ghi 3 kênh của token 0, cả ba vào bank 0. Mỗi mục xả tốn 3 chu kỳ.

# Cách B: bank lệch theo token và kênh

**Quy tắc.** Phần tử (token $t$, kênh $k$) của một tensor nằm ở

$$
\text{bank} = (t + k) \bmod 9, \qquad \text{địa chỉ trong bank} = A_0 + \lfloor t/9 \rfloor \cdot K + k,
$$

với $A_0$ là địa chỉ gốc của vùng chứa tensor đó và $K$ là số kênh của tensor. Mọi tensor dùng thứ tự kênh gốc.

**Vì sao không xung đột.**

- **Chín token cùng kênh** (Linear chung, đọc và ghi): $t = 9i + m$, $m = 0 \ldots 8$, cho bank $(m + k) \bmod 9$: đủ 9 bank khác nhau.
- **Chín head của một token** (QK, PV): $k = 64h + d$. Vì $64 = 7 \cdot 9 + 1$, nên $64 \equiv 1 \pmod 9$ và bank $= (t + h + d) \bmod 9$: 9 head cho 9 bank khác nhau.
- **Chế độ tách, $T = 1$**: kênh $64(3p + g) + c$ cho bank $(3p + g + c) \bmod 9$: 3 bank khác nhau.
- **Chế độ tách, $T = 2, 3$**: token $r$, kênh của nhóm $g$ cho bank $(r + 3p + g + c) \bmod 9$. Các cặp $(r, g)$ có cùng $r + g$ trùng bank, tối đa 3 phần tử một bank.
- **Địa chỉ không trùng**: trong một khối 9 token, mỗi kênh $k$ có đúng một token ở mỗi bank, nên mỗi cặp (bank, địa chỉ) chỉ chứa một phần tử.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\cw{0.48}\def\rh{0.25}
\newcommand{\bankgrid}[1]{%
  \foreach \ci/\k/\x in {0/0/0,1/1/1,2/2/2,3/3/3,4/64/4.6,5/65/5.6,6/66/6.6,7/67/7.6,8/128/9.2,9/129/10.2,10/130/11.2,11/131/12.2}{
    \node[font=\tiny, text=neutralgray] at (\x*\cw+\cw/2,0.18) {\k};
    \foreach \t in {0,...,8}{
      \pgfmathtruncatemacro{\bk}{#1}
      \draw[cell] (\x*\cw,-\t*\rh) rectangle ++(\cw,-\rh);
      \node[font=\scriptsize, text=hcmutdark] at (\x*\cw+\cw/2,-\t*\rh-\rh/2) {\bk};}}
  \foreach \t in {0,...,8} \node[font=\scriptsize, text=neutralgray] at (-0.2,-\t*\rh-\rh/2) {\t};
  \node[font=\scriptsize, text=neutralgray] at (4.3*\cw,-1.1) {$\cdots$};
  \node[font=\scriptsize, text=neutralgray] at (8.9*\cw,-1.1) {$\cdots$};}
% (a) cach A
\node[ttl] at (3.0,0.7) {(a) Cách A: bank $= t \bmod 9$};
\bankgrid{mod(\t,9)}
\foreach \x in {2,6.6,11.2} {\draw[memred] (\x*\cw,-4*\rh) rectangle ++(\cw,-\rh); \node[font=\scriptsize, text=hcmutdark] at (\x*\cw+\cw/2,-4.5*\rh) {4};}
\draw[oarr, draw=accentamber!85!black] (2*\cw,0.32) rectangle ++(\cw,-9*\rh-0.32);
\node[rtxt] at (3.0,-2.65) {QK (token 4, $d = 2$): mọi head ở bank 4};
% (b) cach B
\begin{scope}[shift={(8.3,0)}]
\node[ttl] at (3.0,0.7) {(b) Cách B: bank $= (t + k) \bmod 9$};
\bankgrid{mod(\t+\k,9)}
\foreach \x/\v in {2/6,6.6/7,11.2/8} {\draw[memteal] (\x*\cw,-4*\rh) rectangle ++(\cw,-\rh); \node[font=\scriptsize, text=hcmutdark] at (\x*\cw+\cw/2,-4.5*\rh) {\v};}
\draw[draw=accentamber!85!black, line width=0.7pt] (2*\cw,0.32) rectangle ++(\cw,-9*\rh-0.32);
\node[atxt] at (3.0,-2.65) {QK (token 4, $d = 2$): bank 6, 7, 8, \ldots};
\end{scope}
\node[sub] at (7.1,-3.15) {hàng: token $t = 0 \ldots 8$; cột: kênh $k$ (head 0: 0–3, head 1: 64–67, head 2: 128–131); số trong ô: bank};
\end{tikzpicture}
\captionof{figure}{Bank của từng phần tử với hai cách chia. Khung vàng: Linear chế độ chung đọc 9 token ở kênh $k = 2$; cả hai cách đều cho 9 bank khác nhau. Ô tô màu: QK đọc token 4 ở chiều $d = 2$ (chỉ vẽ 3 trong 9 head). Cách A dồn mọi head vào bank 4; cách B rải ra vì kênh $64h + d$ dịch bank đi $h$.}\label{fig:bank}
\end{minipage}\par\medskip
```

**Phần cứng đi kèm.**

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\foreach \b in {0,...,8} {\draw[mem] (4.2,-\b*0.32) rectangle ++(1.6,-0.26); \node[font=\scriptsize, text=hcmutdark] at (5.0,-\b*0.32-0.13) {bank \b};}
\node[blk, minimum height=2.9cm, minimum width=1.4cm] (rot) at (7.6,-1.4) {bộ xoay\\9 làn};
\node[blk, minimum height=2.9cm, minimum width=1.4cm] (sel) at (2.2,-1.4) {bộ chọn\\$9 \times 9$};
\node[blk, minimum width=1.6cm] (agn) at (5.0,-4.15) {sinh địa chỉ\\mỗi bank};
\draw[karr] (agn.north) -- (5.0,-2.94);
\foreach \b in {0,...,8} {\draw[karr] (5.8,-\b*0.32-0.13) -- (6.9,-\b*0.32-0.13); \draw[karr] (2.9,-\b*0.32-0.13) -- (4.2,-\b*0.32-0.13);}
\draw[karr] (8.3,-1.4) -- ++(0.9,0) node[right, lbl, align=left]{9 làn\\cạnh trái};
\draw[karr] (0.4,-1.4) node[left, lbl, align=right]{9 làn\\xả (sau\\hậu xử lý)} -- (1.5,-1.4);
\node[sub, anchor=north] at (7.6,-3.0) {xoay $k \bmod 9$ (Linear)\\hoặc $(t + d) \bmod 9$ (QK)};
\node[sub, anchor=north] at (2.2,-3.0) {chọn bank $(t + k) \bmod 9$\\cho từng làn};
\end{tikzpicture}
\captionof{figure}{Đường đọc và ghi của bộ đệm activation theo cách B.}\label{fig:hw}
\end{minipage}\par\medskip
```

- **Đọc:** ở mọi phép đọc, làn $m$ lấy từ bank $(m + \rho) \bmod 9$ với $\rho = k$ (Linear) hoặc $\rho = t + d$ (QK). Đó là một **bộ xoay** 9 làn.
- **Ghi:** Linear chung và PV cũng là phép xoay. Chế độ tách thì không, nên phía ghi dùng **bộ chọn $9 \times 9$**. Khi nhiều phần tử trùng bank ($T = 2, 3$), khâu ghi tốn tối đa 3 chu kỳ cho một mục xả. Một tile có 64 mục và dài ít nhất 576 chu kỳ, nên khâu ghi xong trong tối đa 192 chu kỳ. FIFO xả 128 mục giữ phần chờ, mảng không phải dừng (mục 4.7.4).
- **Địa chỉ:** Linear chung dùng cùng một địa chỉ ở cả 9 bank. Với QK và PV, bank $b$ chứa head $h_b = (b - t - d) \bmod 9$, nên mỗi bank tự cộng địa chỉ $A_0 + \lfloor t/9 \rfloor \cdot 576 + 64 h_b + d$.

**Hệ quả cho $k'$.** Context ghi theo kênh gốc $64h + c$ vẫn rải đủ 9 bank, và O đọc 9 token ở cùng kênh $k$ cũng rải đủ 9 bank. Vì vậy $k'$ không còn cần:

- Mục 4.8.1 bỏ thứ tự kênh $k'$ của O. Phần 4 còn là nháp, nên sửa được mà không mở lại phần đã chốt.
- Công cụ đóng gói không xếp lại cột $W_O$.
- Mọi tensor trong bộ đệm có cùng thứ tự kênh với contract, nên dump và so khớp với golden (phần 10) không phải đổi thứ tự.

# Ô phần tử trong từ URAM

Theo UG573, từ URAM 72 bit được chia thành **8 nhóm 9 bit** (1 byte dữ liệu + 1 bit chẵn lẻ). Mỗi nhóm có bit cho phép ghi riêng (chế độ `PARITY_INTERLEAVED`). Ghi một phần tử mà không chạm phần tử bên cạnh chỉ làm được khi phần tử chiếm trọn một số nhóm.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\g{1.2}
\node[lbl, anchor=east] at (-0.15,0) {12 hoặc 16 bit};
\foreach \s in {0,...,3} {\draw[memteal] (\s*2*\g,0.25) rectangle ++(2*\g*0.67,-0.5);
  \draw[cell] (\s*2*\g+2*\g*0.67,0.25) rectangle ++(2*\g*0.33,-0.5);
  \node[font=\scriptsize, text=hcmutdark] at (\s*2*\g+0.8,0) {ô \s: 12 bit};}
\foreach \i in {0,...,8} \draw[thin] (\i*\g,0.4) -- (\i*\g,0.25);
\node[lbl, anchor=east] at (-0.15,-0.9) {8 bit};
\foreach \s in {0,...,7} {\draw[memteal] (\s*\g,-0.65) rectangle ++(\g*0.89,-0.5);
  \draw[cell] (\s*\g+\g*0.89,-0.65) rectangle ++(\g*0.11,-0.5);
  \node[font=\scriptsize, text=hcmutdark] at (\s*\g+0.53,-0.9) {ô \s};}
\draw[brc] (0,0.45) -- node[above=3pt, sub]{72 bit = 8 nhóm 9 bit, mỗi nhóm một bit cho phép ghi} (8*\g,0.45);
\end{tikzpicture}
\captionof{figure}{Ô phần tử trong một từ URAM. Trên: 4 ô 18 bit (2 nhóm) cho dữ liệu 12 hoặc 16 bit. Dưới: 8 ô 9 bit cho dữ liệu 8 bit (Q sau RoPE). Phần trắng là bit không dùng.}\label{fig:slot}
\end{minipage}\par\medskip
```

- Dữ liệu 12 bit (đầu vào Linear, context, product) và 16 bit (residual): ô 18 bit, 4 ô một từ. Dùng 67% với 12 bit, 89% với 16 bit.
- Dữ liệu 8 bit (Q): ô 9 bit, 8 ô một từ.
- Trong một bank, địa chỉ $a$ nằm ở từ $\lfloor a/S \rfloor$, ô $a \bmod S$, với $S$ = 4 hoặc 8 tùy vùng.
- **Vì sao không xếp khít 6 phần tử 12 bit vào 72 bit:** hai phần tử kề nhau sẽ dùng chung một nhóm 9 bit. PV và decode ghi từng phần tử lẻ, nên mỗi lần ghi phải đọc từ cũ, sửa rồi ghi lại, tốn thêm một lần đọc mỗi lần ghi. Xếp khít tiết kiệm khoảng 1/3 dung lượng; chỉ nên xét lại nếu thiếu URAM.

# Dung lượng ước tính

Ước tính cho prefill $T = 512$, theo cách B và ô ở trên. Số từ mỗi bank = $\lceil 512 \cdot K / 9 / S \rceil$.

| Tensor | Kênh mỗi token | Ô | Từ mỗi bank | Khi nào cần |
|---|---|---|---|---|
| Đầu vào Linear (A12) | 576 | 18 bit | 8.192 | Q/K/V, gate/up, LM head |
| Q sau RoPE | 576 | 9 bit | 4.096 | Attention |
| Context | 576 | 18 bit | 8.192 | Attention, O |
| Product | 1.536 | 18 bit | 21.846 | FFN, down |
| Residual (đoạn 3 có thể đặt riêng) | 576 | 18 bit | 8.192 | Cả layer |

: Các vùng của bộ đệm activation. Q và context dùng lại chỗ của product vì không sống cùng lúc.

Đỉnh rơi vào pha FFN:

- Có lưu đầu ra RMSNorm: residual + A12 + product = 38.230 từ mỗi bank, tức 10 URAM sâu × 9 bank = **90 URAM**.
- Nếu đoạn 3 gộp RMSNorm vào đường cấp (không lưu A12): 30.038 từ, tức 8 URAM sâu × 9 bank = **72 URAM**.

Cộng KV cache 192 URAM (mục KV dưới đây): **264–282 trên khoảng 320 URAM** của một SLR (S4). Ngân sách vẫn đủ, nhưng hẹp hơn ước tính 250 ở phần 0 (S4). Con số cuối chốt ở đoạn RMSNorm và đoạn FFN.

# KV cache

## Hình dạng đọc (đã chốt ở phần 4)

- QK: nhóm $g$ đọc $K_g[64b + n,\ d]$ với $n = 0 \ldots 63$: 64 key liền nhau ở chiều $d$.
- PV: nhóm $g$ đọc $V_g[l,\ n]$ với $n = 0 \ldots 63$: 64 chiều của key $l$.
- 3 nhóm đọc cùng lúc, mỗi nhóm một KV head: 3 lần đọc 512 bit mỗi chu kỳ.

## Layout

- **3 bank**, bank $g$ chứa KV head $g$ của mọi layer.
- **Từ K** $(\ell, b, d)$: byte $n$ là $K[64b + n,\ d]$ của layer $\ell$. Địa chỉ $1.024\,\ell + 64 b + d$.
- **Từ V** $(\ell, l)$: byte $n$ là $V[l,\ n]$. Địa chỉ $1.024\,\ell + 512 + l$.
- Mỗi layer 1.024 từ (8 khối key × 64 chiều cho K, 512 vị trí cho V). 30 layer = 30.720 từ mỗi bank, địa chỉ 15 bit.
- **Vật lý:** mỗi bank 8 URAM rộng (URAM $i$ giữ byte $8i \ldots 8i+7$, dùng 64 trong 72 bit) × 8 URAM sâu (32.768 từ) = 64 URAM. 3 bank = **192 URAM**.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% bank g layout
\node[ttl] at (1.2,0.55) {Bank $g$};
\draw[mem] (0,0.2) rectangle (2.4,-0.9); \node[font=\footnotesize, text=hcmutdark, align=center] at (1.2,-0.35) {K layer 0\\512 từ};
\draw[mem] (0,-0.9) rectangle (2.4,-2.0); \node[font=\footnotesize, text=hcmutdark, align=center] at (1.2,-1.45) {V layer 0\\512 từ};
\draw[cell] (0,-2.0) rectangle (2.4,-2.55); \node[font=\footnotesize, text=hcmutdark] at (1.2,-2.27) {layer 1 \ldots 29};
\node[sub, anchor=east] at (-0.05,0.1) {0};
\node[sub, anchor=east] at (-0.05,-0.9) {512};
\node[sub, anchor=east] at (-0.05,-2.0) {1.024};
% K word
\begin{scope}[shift={(4.4,0)}]
\node[ttl, anchor=west] at (0,0.55) {Từ K $(\ell, b, d)$: 64 key ở chiều $d$};
\foreach \i in {0,...,15} \draw[cell] (\i*0.5,0.2) rectangle ++(0.48,-0.45);
\node[font=\scriptsize, text=hcmutdark] at (0.24,-0.03) {$64b$};
\node[font=\scriptsize, text=hcmutdark] at (3.99,-0.03) {$\cdots$};
\node[font=\scriptsize, text=hcmutdark] at (7.74,-0.03) {$+63$};
\node[ttl, anchor=west] at (0,-0.75) {Từ V $(\ell, l)$: 64 chiều của key $l$};
\foreach \i in {0,...,15} \draw[cell] (\i*0.5,-1.1) rectangle ++(0.48,-0.45);
\node[font=\scriptsize, text=hcmutdark] at (0.24,-1.33) {$d0$};
\node[font=\scriptsize, text=hcmutdark] at (3.99,-1.33) {$\cdots$};
\node[font=\scriptsize, text=hcmutdark] at (7.74,-1.33) {$d63$};
\draw[brc] (8,-1.65) -- node[below=3pt, sub]{64 byte = 8 URAM $\times$ 8 byte, ghi được từng byte} (0,-1.65);
\end{scope}
\draw[karr, neutralgray] (2.4,-0.35) -- (4.4,0.0);
\draw[karr, neutralgray] (2.4,-1.45) -- (4.4,-1.3);
\end{tikzpicture}
\captionof{figure}{Layout của một bank KV. Một từ K chứa cùng một chiều của 64 key liền nhau, đúng thứ tự cạnh trên cần cho QK. Một từ V chứa 64 chiều của một key, đúng thứ tự cho PV.}\label{fig:kv}
\end{minipage}\par\medskip
```

## Ghi K và V

K và V của các token trong lượt đến từ đường xả của Linear K và Linear V. Mỗi chu kỳ xả cho một chiều $c$ của 9 token (chế độ chung) hoặc của $T$ token ở cả 3 KV head (chế độ tách). Từ K cần một chiều của 64 key; từ V cần 64 chiều của một key. Vì vậy cả hai đều phải **gom** trước khi ghi.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\node[blk] (dr) at (0,0) {đường xả\\K hoặc V};
\node[blk, fill=accentamber!15, right=6mm of dr] (pp) {hậu xử lý (phần 6):\\requant, RoPE (K),\\quantize KV8};
% staging grid
\begin{scope}[shift={(5.6,0.9)}]
\node[ttl, anchor=west] at (0,0.3) {bộ gom: 1 tile};
\foreach \r in {0,...,8} \foreach \c in {0,...,15} \draw[cell] (\c*0.17,-\r*0.2) rectangle ++(0.17,-0.2);
\fill[accentteal!70] (5*0.17,0) rectangle ++(0.17,-1.8);
\fill[accentamber!70] (0,-3*0.2) rectangle ++(16*0.17,-0.2);
\node[sub, anchor=north] at (1.36,-1.85) {9 token (hàng) $\times$ 64 chiều (cột)};
\end{scope}
\draw[karr] (dr) -- (pp); \draw[karr] (pp.east) -- (5.5,0);
% outputs
\node[atxt, anchor=west, align=left] at (9.0,0.65) {K: mỗi chiều $d$ (cột) $\to$ từ $(\ell, b, d)$,\\ghi byte $p \bmod 64$ của các token; $\le 2$ từ};
\node[otxt, anchor=west, align=left] at (9.0,-0.45) {V: mỗi token (hàng) $\to$ từ $(\ell, p)$,\\ghi nguyên 64 byte};
\draw[tarr] (8.4,0.0) -- (9.0,0.6);
\draw[oarr] (8.4,-0.3) -- (9.0,-0.45);
\end{tikzpicture}
\captionof{figure}{Đường ghi KV. Bộ gom giữ một tile đã quantize (9 token $\times$ 64 chiều, 576 byte). Cột của bộ gom thành một lần ghi K có mặt nạ byte; hàng của bộ gom thành một lần ghi V nguyên từ. $p = L_{prev} + t$ là vị trí của token.}\label{fig:kvwrite}
\end{minipage}\par\medskip
```

**Đề xuất đường ghi:**

- **Bộ gom:** mỗi KV head một bộ gom đệm đôi, mỗi bộ giữ một tile 9 token × 64 chiều × 8 bit = 576 byte. Tổng $3 \times 2 \times 576$ byte, đủ nhỏ để làm bằng thanh ghi hoặc LUTRAM.
- **Ghi K:** với mỗi chiều $d$, các token của tile ở vị trí $p = L_{prev} + 9i + m$. Chúng nằm trong khối key $b = \lfloor p/64 \rfloor$, ở byte $p \bmod 64$. Chín vị trí liền nhau trải trên tối đa 2 khối, nên mỗi $d$ cần 1 hoặc 2 lần ghi có mặt nạ byte. Mỗi tile tối đa 128 lần ghi.
- **Ghi V:** mỗi token một lần ghi nguyên từ tại $(\ell, p)$: 9 lần ghi mỗi tile.
- **Chế độ chung:** tile $j$ của Linear K (hoặc V) là KV head $j$, nên mọi lần ghi của tile vào bank $j$.
- **Chế độ tách (decode):** 3 nhóm là 3 KV head; 3 bank ghi song song. Với $T = 1$, K cần 64 lần ghi một byte mỗi bank, V cần 1 lần.
- **Thời gian:** tối đa 128 lần ghi trong khi tile kế dài 576 chu kỳ, nên một cổng ghi mỗi bank là đủ.
- **Cổng:** ghi xảy ra trong Linear K, V; đọc xảy ra trong QK, PV, sau khi K, V của cả lượt đã vào cache (mục 4.8.2). Mỗi bank dùng một cổng đọc và một cổng ghi, không tranh nhau.
- **Vị trí chưa ghi:** không cần xóa. QK đưa 0 vào cột của key không hợp lệ (mục 4.6.2); PV chỉ đọc $l < L$.

Đoạn 2 vẫn chọn RoPE nằm ở đâu: trên làn xả với bộ trễ 32 giá trị, hoặc đọc cặp $(d, d + 32)$ từ bộ gom nếu bộ gom giữ giá trị trước RoPE. Lựa chọn nào cũng không đổi layout và các lần ghi ở trên.

**Nếu thiếu URAM:** 2.048 từ cuối của mỗi bank (128 KiB) có thể chuyển sang 32 BRAM36, tiết kiệm 24 URAM và tốn 96 BRAM36.

# Các quyết định cần chốt

| # | Mục | Đề xuất |
|--|------------|------------------------------------------|
| A1 | Chia bank activation | Bank $(t + k) \bmod 9$, địa chỉ $A_0 + \lfloor t/9 \rfloor K + k$; bộ xoay khi đọc, bộ chọn $9 \times 9$ khi ghi |
| A2 | Thứ tự $k'$ của O | Bỏ; mọi tensor dùng thứ tự kênh gốc; sửa mục 4.8.1 |
| A3 | Ô phần tử | 18 bit cho dữ liệu 12 và 16 bit; 9 bit cho dữ liệu 8 bit; ghi theo nhóm 9 bit |
| A4 | Layout KV | 3 bank theo KV head; từ K $(\ell, b, d)$, từ V $(\ell, l)$; 192 URAM |
| A5 | Ghi KV | Gom một tile mỗi KV head; K ghi theo byte cho từng $d$; V ghi nguyên từ cho từng token |
| A6 | Ngân sách URAM | Cập nhật S4 (phần 0): KV 192, activation 72–90 |

: Quyết định của đợt 2, phần 3.

Nguồn: phần 4 (mục 4.5–4.8, 4.10), phần 0 (S4), numerical contract v1.1 §8 (độ rộng context và product), AMD UG573 (URAM288). Kiểm tra xung đột bank: liệt kê mọi mẫu truy cập ở bảng đầu với $T = 512$ và $T = 1, 2, 3$, đếm số phần tử lớn nhất trong một bank.
