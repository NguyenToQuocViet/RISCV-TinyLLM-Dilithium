---
title: "Phép phi tuyến on-the-fly giữa các phép nhân ma trận trên OS-G"
date: 2026-12-04
---

```{=latex}
\usetikzlibrary{decorations.pathreplacing,patterns}
\tikzset{
  mm/.style={draw=hcmutdark, fill=hcmutblue!35, rounded corners=2pt, font=\footnotesize\bfseries, text=hcmutdark, minimum height=9mm, minimum width=12mm, align=center, inner sep=2pt},
  fd/.style={draw=accentteal!80!black, fill=white, line width=0.7pt, rounded corners=2pt, font=\scriptsize, text=hcmutdark, minimum height=9mm, align=center, inner sep=2pt},
  dr/.style={draw=accentamber!85!black, fill=accentamber!14, line width=0.7pt, rounded corners=2pt, font=\scriptsize, text=hcmutdark, minimum height=9mm, align=center, inner sep=2pt},
  memn/.style={draw=accentteal!80!black, fill=accentteal!22, font=\scriptsize, text=hcmutdark, minimum height=7mm, align=center, inner sep=2pt},
  memsm/.style={draw=accentteal!80!black, fill=accentteal!6, dashed, font=\scriptsize, text=hcmutdark, minimum height=7mm, align=center, inner sep=2pt},
  pass/.style={draw=neutralgray, fill=white, rounded corners=2pt, font=\scriptsize, text=hcmutdark, minimum height=7mm, align=center, inner sep=2pt},
  ar/.style={-{Stealth[length=1.5mm,width=1.3mm]}, draw=hcmutdark, line width=0.6pt},
  oar/.style={-{Stealth[length=1.5mm,width=1.3mm]}, draw=accentamber!85!black, line width=0.7pt},
  tar/.style={-{Stealth[length=1.5mm,width=1.3mm]}, draw=accentteal!85!black, line width=0.7pt},
  lbl/.style={font=\footnotesize, text=hcmutdark, align=center, inner sep=1pt},
  sub/.style={font=\scriptsize, text=neutralgray, align=center, inner sep=1pt},
  gone/.style={font=\scriptsize, text=neutralgray, align=left, inner sep=1pt},
  otxt/.style={font=\scriptsize, text=accentamber!60!black, align=center, inner sep=1pt},
  atxt/.style={font=\scriptsize, text=accentteal!65!black, align=center, inner sep=1pt},
  rtxt/.style={font=\scriptsize, text=accentred, align=center, inner sep=1pt},
  ttl/.style={font=\footnotesize\bfseries, text=hcmutdark, align=center},
  pe/.style={draw=hcmutdark!55, fill=hcmutblue!10, line width=0.4pt},
}
```

# Ý chính

- **Câu hỏi.** Phép phi tuyến nằm giữa hai phép nhân ma trận có thể nhận thẳng kết quả từ đường xả, hoặc chạy ngay trên đường cấp, thay vì chạy một lượt riêng (đọc bộ nhớ, tính, ghi lại) hay không. Nếu có thì đổi lại bằng gì.
- **Trả lời ngắn.** Kiến trúc OS-G hợp với việc này. Bảy trong chín chỗ xét làm được mà không đổi contract; giá chủ yếu là các ràng buộc về lịch và cách lưu ở mục 6, không cần thêm phép nhân và không đổi contract. Có hai giới hạn cứng:
  - Chỉ có một mảng, nên kết quả phải qua bộ nhớ trước khi sang phép nhân sau.
  - RMSNorm và softmax có điểm chắn: phải biết tổng của cả vector, hoặc max của cả hàng, rồi mới tính được.
- **Có đáng không.** Lợi lớn nhất là **dung lượng trên chip**: đỉnh bộ đệm activation khi prefill 512 token giảm từ khoảng 4,1 MiB xuống khoảng 2,1 MiB, phần lớn nhờ gộp nhánh gate và up. Lợi về thời gian là bỏ được tới khoảng 26 ms (7,6%) các lượt riêng của prefill, nếu các lượt đó không chạy chồng được với mảng. Decode gần như không lợi, vì decode bị DDR giới hạn.
- **Kết luận theo từng chỗ** ở mục 7: nên làm 6 chỗ; tùy 2 chỗ (RMSNorm trên đường cấp; $E$ ghép, vì đổi contract); bỏ 1 chỗ (softmax online, vì đổi contract và không cần).
- Giả định đi kèm:
  - Mảng $9 \times 64$, xả theo cột 9 làn ([os_g_drain_direction.pdf](os_g_drain_direction.pdf)).
  - Linear prefill chạy tile ở ngoài, token ở trong, giữ tile W và dùng lại cho mọi token (đề xuất đợt 2a, theo B2).
  - Attention prefill theo cách B.
  - Định dạng tensor theo `config.formats` của candidate.
  - Số liệu là ước tính *suy ra*, không phải số đo.

Màu: khối xanh đậm là mảng; viền xanh ngọc là phép đặt trên **đường cấp** (cạnh trái); viền vàng cam là phép đặt trên **đường xả**; khối xanh ngọc đặc là bộ nhớ có lưu; khối nét đứt là bộ đệm nhỏ cục bộ.

# Bốn cách đặt một phép phi tuyến

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=4mm]
% (a) lượt riêng
\node[ttl, anchor=west] at (-0.6,0.75) {(a) Lượt riêng};
\node[mm] (a1) at (0.2,0) {mảng};
\node[dr, right=0mm of a1] (a2) {requant};
\node[memn, right=of a2] (a3) {tensor A};
\node[pass, right=of a3] (a4) {khối phi tuyến};
\node[memn, right=of a4] (a5) {tensor B};
\node[fd, right=of a5] (a6) {A12};
\node[mm, right=0mm of a6] (a7) {mảng};
\draw[ar] (a2)--(a3); \draw[ar] (a3)--(a4); \draw[ar] (a4)--(a5); \draw[ar] (a5)--(a6);
\node[rtxt, anchor=west] at (14.0,0) {ghi 2, đọc 2};
% (b) đường xả
\node[ttl, anchor=west] at (-0.6,-0.85) {(b) Gộp vào đường xả};
\node[mm] (b1) at (0.2,-1.6) {mảng};
\node[dr, right=0mm of b1] (b2) {requant\\+ phi tuyến};
\node[memn, right=of b2] (b3) {tensor B};
\node[fd, right=of b3] (b4) {A12};
\node[mm, right=0mm of b4] (b5) {mảng};
\draw[ar] (b2)--(b3); \draw[ar] (b3)--(b4);
\node[otxt, anchor=west] at (14.0,-1.6) {ghi 1, đọc 1};
% (c) đường cấp
\node[ttl, anchor=west] at (-0.6,-2.45) {(c) Gộp vào đường cấp};
\node[mm] (c1) at (0.2,-3.2) {mảng};
\node[dr, right=0mm of c1] (c2) {requant};
\node[memn, right=of c2] (c3) {tensor A};
\node[fd, right=of c3] (c4) {phi tuyến\\+ A12};
\node[mm, right=0mm of c4] (c5) {mảng};
\draw[ar] (c2)--(c3); \draw[ar] (c3)--(c4);
\node[otxt, anchor=west] at (14.0,-3.2) {ghi 1, đọc 1\\(tính lại mỗi lần đọc)};
% (d) không lưu
\node[ttl, anchor=west] at (-0.6,-4.05) {(d) Không lưu};
\node[mm] (d1) at (0.2,-4.8) {mảng};
\node[dr, right=0mm of d1] (d2) {requant\\+ phi tuyến};
\node[memsm, right=of d2] (d3) {bộ đệm nhỏ\\hoặc kết quả cuối};
\draw[ar] (d2)--(d3);
\node[otxt, anchor=west] at (14.0,-4.8) {không qua bộ đệm\\activation};
\draw[neutralgray, densely dashed] (13.8,0.95) -- (13.8,-5.35);
\end{tikzpicture}
\captionof{figure}{Bốn chỗ đặt một phép phi tuyến nằm giữa hai phép nhân. Hai khối "mảng" ở hai đầu là cùng một mảng chạy hai phép nối tiếp; vì vậy giữa hai phép nhân luôn phải có bộ nhớ, trừ khi kết quả không dùng cho phép nhân nào nữa (d).}\label{fig:cach}
\end{minipage}\par\medskip
```

# Một decoder layer khi gộp

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=4mm]
% ---- hàng 1: QKV
\node[memn] (r0) at (0,0) {residual};
\node[fd, right=of r0] (f1) {RMSNorm\\A12};
\node[mm, right=0mm of f1] (m1) {Q, K, V};
\node[dr, right=0mm of m1] (d1) {requant, RoPE\\Q8, KV8};
\node[memn, right=of d1] (q) {Q};
\node[memn, right=of q] (kv) {KV cache};
\draw[ar] (r0)--(f1); \draw[ar] (d1)--(q); \draw[ar] (d1.north east) to[bend left=18] (kv.north);
\node[gone, anchor=north west] at (f1.south west) {không lưu: đầu ra RMSNorm (576 KiB), Q và K trước RoPE (384 KiB)};
% ---- hàng 2: attention
\node[memn] (q2) at (0,-1.75) {Q, KV};
\node[mm, right=of q2] (m2) {QK};
\node[dr, right=0mm of m2] (d2) {requant\\mặt nạ, max};
\node[memsm, right=of d2] (sb) {điểm\\$9 \times L$};
\node[fd, right=of sb] (f3) {$E$, P12};
\node[mm, right=0mm of f3] (m3) {PV};
\node[dr, right=0mm of m3] (d3) {requant};
\node[memn, right=of d3] (ctx) {context};
\draw[ar] (q2)--(m2); \draw[ar] (d2)--(sb); \draw[ar] (sb)--(f3); \draw[ar] (d3)--(ctx);
\node[gone, anchor=north west] at (m2.south west) {không lưu: xác suất P12 (2,25 MiB); điểm chỉ qua bộ đệm $\le$ 9 KiB thay vì 1,13 MiB};
% ---- hàng 3: O
\node[memn] (c3) at (0,-3.5) {context};
\node[fd, right=of c3] (f4) {A12};
\node[mm, right=0mm of f4] (m4) {O};
\node[dr, right=0mm of m4] (d4) {requant, + residual\\$\Sigma x^2$ theo token};
\node[memn, right=of d4] (r1) {residual};
\draw[ar] (c3)--(f4); \draw[ar] (d4)--(r1);
\node[gone, anchor=north west] at (f4.south west) {không lưu: đầu ra O (576 KiB)};
% ---- hàng 4: gate/up
\node[memn] (r2) at (0,-5.95) {residual};
\node[fd, right=of r2] (f5) {RMSNorm\\A12};
\node[mm, right=0mm of f5] (m5) {gate, up\\xen kẽ};
\node[dr, right=0mm of m5] (d5) {gate: SiLU\\up: $\times$ SiLU};
\node[memsm, above=4mm of d5] (gt) {SiLU tile $j$};
\node[memn, right=of d5] (pr) {product};
\draw[ar] (r2)--(f5); \draw[ar] ([xshift=-4mm]d5.north) -- node[left, sub]{gate} ([xshift=-4mm]gt.south); \draw[ar] ([xshift=4mm]gt.south) -- node[right, sub]{up} ([xshift=4mm]d5.north); \draw[ar] (d5)--(pr);
\node[gone, anchor=north west] at (f5.south west) {không lưu: đầu ra RMSNorm, gate, up, SiLU (576 KiB + 3 $\times$ 1,5 MiB)};
% ---- hàng 5: down
\node[memn] (p2) at (0,-7.7) {product};
\node[fd, right=of p2] (f6) {A12};
\node[mm, right=0mm of f6] (m6) {down};
\node[dr, right=0mm of m6] (d6) {requant, + residual\\$\Sigma x^2$ theo token};
\node[memn, right=of d6] (r3) {residual};
\node[lbl, right=of r3] (nx) {layer sau};
\draw[ar] (p2)--(f6); \draw[ar] (d6)--(r3); \draw[ar] (r3)--(nx);
\node[gone, anchor=north west] at (f6.south west) {không lưu: đầu ra down (576 KiB)};
% ---- hàng 6: cuối
\node[memn] (r4) at (0,-9.45) {residual};
\node[fd, right=of r4] (f7) {RMSNorm\\A12};
\node[mm, right=0mm of f7] (m7) {LM head};
\node[dr, right=0mm of m7] (d7) {requant\\argmax};
\node[lbl, right=of d7] (tk) {token};
\draw[ar] (r4)--(f7); \draw[ar] (d7)--(tk);
\node[gone, anchor=north west] at (f7.south west) {không lưu: logits (trừ khi lệnh yêu cầu xuất)};
\end{tikzpicture}
\captionof{figure}{Một decoder layer khi gộp đủ các chỗ đề xuất. Chỉ còn năm tensor được lưu vào bộ đệm activation hoặc KV cache: Q, K/V, context, residual, product. Dòng xám dưới mỗi hàng là các tensor không còn phải lưu. Dung lượng tính ở prefill $T = 512$ theo container trong \texttt{config.formats}.}\label{fig:layer}
\end{minipage}\par\medskip
```

# Chi tiết từng chỗ gộp

## Q, K, V: RoPE và quantize trên đường xả

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=3.5mm]
% tile
\foreach \m in {0,...,8}{\foreach \n in {0,...,7}{\draw[pe] (\n*0.22,-\m*0.2) rectangle ++(0.2,-0.18);}
  \draw[oar] (1.78,-\m*0.2-0.09) -- (2.15,-\m*0.2-0.09);}
\node[sub, anchor=south] at (0.88,0.02) {tile = 1 head};
\node[sub, anchor=east] at (-0.03,-0.9) {9 token};
\node[dr, anchor=west] (rq) at (2.25,-0.9) {requant\\theo cột};
\node[dr, right=of rq] (dl) {trễ 32\\mỗi làn};
\node[dr, right=of dl] (rp) {RoPE\\cặp $d$, $d{+}32$};
\node[dr, right=of rp] (q8) {requant\\$\rightarrow$ s8};
\draw[oar] (rq)--(dl); \draw[oar] (dl)--(rp); \draw[oar] (rp)--(q8);
\node[memsm, above=5mm of rp] (rom) {ROM RoPE\\9 bank theo vị trí mod 9};
\draw[ar] (rom)--(rp);
\node[memn, right=7mm of q8, yshift=7mm] (qb) {Q: byte $h$ của từ $(t, d)$};
\node[memn, right=7mm of q8, yshift=-7mm] (kc) {K cache: 9 byte vào từ $(g, b, d)$};
\draw[ar] (q8.east) -- (qb.west); \draw[ar] (q8.east) -- (kc.west);
\node[dr, anchor=west] (vg) at (2.25,-2.6) {V: requant $\rightarrow$ KV8};
\node[dr, right=of vg] (vg2) {gom 64 byte\\mỗi làn};
\node[memn, right=of vg2] (vc) {V cache: từ = 1 token};
\draw[oar] (vg)--(vg2); \draw[ar] (vg2)--(vc);
\end{tikzpicture}
\captionof{figure}{Q, K, V khi prefill. Một tile là trọn một head, nên cặp RoPE và scale theo head nằm gọn trong tile. Mỗi làn là một token ở vị trí riêng; ROM RoPE chia 9 bank theo vị trí mod 9 để 9 làn đọc cùng lúc. Khi decode chỉ có 3 làn (0, 3, 6), mỗi làn một tile.}\label{fig:qkv}
\end{minipage}\par\medskip
```

Điều kiện: tile bằng một head (đã có, $N = d_h$); mỗi làn có bộ trễ 32 giá trị và 2 phép nhân cho RoPE; bộ nhớ Q và K cache ghi được từng byte.

## Attention: max trên đường xả, softmax trên đường cấp

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=3.5mm]
\node[mm] (qk) at (0,0) {QK};
\node[dr, right=0mm of qk] (d1) {requant $c_h$\\mặt nạ $l \le p$\\max$_h$};
\node[memsm, right=6mm of d1] (sb) {bộ đệm điểm\\3 bản $\times$ 4,5 KiB\\từ = 9 head tại key $l$};
\draw[ar] (d1)--(sb);
\node[pass, right=6mm of sb, yshift=8mm] (sp) {lượt $S$: $j = \mathrm{idx}(m_h - s)$\\$S_h \mathrel{+}= \mathrm{LUT}[j]$};
\node[pass, right=of sp] (pt) {bảng $P_h[j]$, 32 giá trị\\$= \mathrm{RNE}(4095\,\mathrm{LUT}[j] / S_h)$};
\draw[ar] (sb.north east) -- (sp.west); \draw[ar] (sp)--(pt);
\node[fd, right=6mm of sb, yshift=-8mm] (fe) {$j$ $\rightarrow$ $P_h[j]$\\9 làn};
\node[mm, right=0mm of fe] (pv) {PV};
\node[dr, right=0mm of pv] (d2) {requant\\$\rightarrow$ s8};
\node[memn, right=5mm of d2] (cx) {context\\từ $(t, d)$};
\draw[ar] (sb.south east) -- (fe.west); \draw[ar] (pt.south) -- (pt.south |- fe.north) -- (fe.north east);
\draw[ar] (d2)--(cx);
% timeline
\begin{scope}[shift={(0,-2.4)}]
\def\u{0.045}
\newcommand{\bx}[5]{\draw[draw=#4, fill=#5, rounded corners=1pt] (#1*\u,-0.15) rectangle (#2*\u,0.15); \node[font=\scriptsize, text=hcmutdark] at ({(#1+#2)/2*\u},0) {#3};}
\node[sub, anchor=east] at (-0.1,0) {mảng};
\bx{0}{64}{QK($t$)}{hcmutdark}{hcmutblue!25}
\bx{64}{128}{QK($t{+}1$)}{hcmutdark}{hcmutblue!25}
\bx{128}{192}{QK($t{+}2$)}{hcmutdark}{hcmutblue!25}
\bx{192}{232}{PV($t$)}{hcmutdark}{hcmutblue!25}
\bx{232}{296}{QK($t{+}3$)}{hcmutdark}{hcmutblue!25}
\begin{scope}[yshift=-0.45cm]
\node[sub, anchor=east] at (-0.1,0) {hậu xử lý};
\bx{64}{128}{xả, max($t$)}{accentamber!85!black}{accentamber!20}
\bx{128}{168}{lượt $S$($t$)}{neutralgray}{white}
\bx{168}{192}{bảng $P$}{neutralgray}{white}
\end{scope}
\node[sub, anchor=west] at (13.6*\u*5,0) {};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Attention theo contract v1 (P12). Max của hàng tính ngay khi xả QK. Vì $E$ chỉ lấy 32 giá trị (LUT32), mỗi hàng chỉ có 32 mã P12 khác nhau: tính sẵn bảng $P_h[j]$ (32 phép chia mỗi head), rồi đường cấp chỉ tra bảng. Bảng cho đúng mã của contract. Lượt $S$ phải đọc lại bộ đệm điểm $L$ chu kỳ; dòng thời gian (ví dụ $L = 40$) cho thấy lượt này chồng được với QK của 2 token kế nếu giữ 3 bản bộ đệm điểm.}\label{fig:attn}
\end{minipage}\par\medskip
```

- **Max khi xả QK** là việc chắc chắn nên làm: mỗi làn chỉ cần 1 bộ so sánh, và bỏ được một lượt đọc bộ đệm điểm.
- **P12 trên đường cấp** không đổi contract. Lượt $S$ dài $L$ chu kỳ là chi phí còn lại:
  - Nếu không chồng được, mỗi layer tốn $\sum L \approx$ 131 nghìn chu kỳ, tức khoảng 13 ms cho prefill.
  - Giữ 3 bản bộ đệm điểm (13,5 KiB) thì lượt $S$ chồng được với QK của token kế, chỉ còn chờ ít ở các token đầu.
  - Nếu muốn lượt $S$ ngắn hơn: điểm là s8 nên có tối đa 256 mức. Đếm số key ở mỗi mức ngay khi xả, rồi tính $S$ từ bảng đếm trong tối đa 256 chu kỳ, không phụ thuộc $L$ (*suy ra*, chưa kiểm).
- **$E$ ghép** (nhân $1/S$ khi xả PV) bỏ được lượt $S$, nhưng đổi chỗ làm tròn so với v1. Muốn dùng phải ghi vào contract v2 và chấm riêng trên selection (D03).

## O và down: cộng residual trên đường xả, RMSNorm trên đường cấp

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=3.5mm]
\node[mm] (o) at (0,0) {O / down};
\node[dr, right=0mm of o] (rq) {requant\\$\rightarrow$ s16};
\node[dr, right=of rq] (ad) {căn scale\\+ residual};
\node[memn, right=6mm of ad] (res) {residual\\bank $t \bmod 9$};
\draw[oar] (rq)--(ad);
\draw[ar] ([yshift=1.5mm]ad.east) -- node[above, sub]{ghi} ([yshift=1.5mm]res.west);
\draw[ar] ([yshift=-1.5mm]res.west) -- node[below, sub]{đọc} ([yshift=-1.5mm]ad.east);
\node[dr, below=6mm of ad] (sq) {$x^2$, cộng\\vào $\Sigma x^2[t]$};
\draw[oar] (ad.south) -- (sq.north);
\node[memsm, right=6mm of sq] (acc) {$\Sigma x^2$: $T$ ô};
\draw[ar] (sq)--(acc);
\node[pass, right=6mm of acc] (nw) {sau tile cuối:\\LOD, LUT, Newton\\$\rightarrow$ $u_1$, $k$ mỗi token};
\draw[ar] (acc)--(nw);
\node[fd, right=9mm of res] (fn) {$\times u_1 \gamma$ $\rightarrow$ s12\\smoothing $\rightarrow$ A12};
\node[mm, right=0mm of fn] (nx) {Linear\\sau};
\draw[ar] (res.east) -- (res.east -| fn.west);
\draw[ar] (nw.north) to[out=90,in=-90] (fn.south);
% tile order strip
\begin{scope}[shift={(0,-2.75)}]
\node[sub, anchor=east] at (-0.15,0.0) {thứ tự tile};
\foreach \j in {0,...,8}{\pgfmathtruncatemacro{\last}{\j==8}
  \ifnum\last=1 \def\fc{accentamber!35}\else\def\fc{hcmutblue!15}\fi
  \draw[draw=hcmutdark, fill=\fc] (\j*1.25,-0.2) rectangle ++(1.2,0.4);
  \node[font=\scriptsize] at (\j*1.25+0.6,0) {tile \j};}
\node[otxt, anchor=north] at (8*1.25+0.6,-0.25) {$\Sigma x^2$ của khối token\\đủ ở đây};
\node[sub, anchor=north] at (3.0,-0.25) {mỗi tile chạy qua mọi khối 9 token};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Cộng residual và chuẩn bị RMSNorm. Khi xả O (hoặc down), mỗi làn là một token: đọc residual, cộng, ghi lại ở bank của token đó, đồng thời cộng dồn $\Sigma x^2$ của token. Vector 576 phần tử của một token chỉ đủ khi tile cuối (tile 8) xả xong, nên RMSNorm không làm được trên đường xả. Nó được áp ở đường cấp của Linear sau, kết hợp với bước smoothing/A12 mà đường cấp vốn đã làm.}\label{fig:res}
\end{minipage}\par\medskip
```

- **Cộng residual khi xả:** mỗi làn tốn 2--3 phép nhân (căn scale với 20 bit guard). Bộ nhớ residual cần đọc và ghi trong cùng chu kỳ (2 cổng, bank theo token). Bỏ được việc lưu đầu ra O và down cùng một lượt cộng riêng.
- **RMSNorm trên đường cấp:**
  - Mỗi làn cạnh trái thêm 2 phép nhân, cạnh hai bước làm tròn của contract.
  - RMSNorm bị tính lại mỗi lần một tile đọc lại X: 15 lần cho Q/K/V, 48 lần cho gate/up. Việc tính lại chỉ tốn điện, không tốn thời gian.
  - Điểm chắn chỉ là "tile cuối của O xả xong", và khối token 0 xong trước. Vì vậy Linear sau gần như bắt đầu ngay.
  - Đường lui nếu đường cấp vướng timing: chạy RMSNorm thành lượt riêng, đi trước mảng theo từng khối token. Cách này cần thêm 576 KiB và một đường đọc–ghi.

## FFN: tile gate và up xen kẽ

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm, node distance=3.5mm]
% strip
\node[sub, anchor=east] at (-0.15,0.9) {thứ tự W};
\foreach \j/\t/\c in {0/gate 0/hcmutblue!15,1/up 0/accentamber!25,2/gate 1/hcmutblue!15,3/up 1/accentamber!25,4/gate 2/hcmutblue!15,5/up 2/accentamber!25}{
  \draw[draw=hcmutdark, fill=\c] (\j*1.35,0.7) rectangle ++(1.3,0.4); \node[font=\scriptsize] at (\j*1.35+0.65,0.9) {\t};}
\node[font=\scriptsize, anchor=west] at (8.15,0.9) {$\cdots$ up 23};
% pipeline
\node[mm] (g) at (0,-0.6) {gate $j$};
\node[dr, right=0mm of g] (g1) {requant s12\\SiLU (PWL)};
\node[memsm, right=6mm of g1] (buf) {SiLU tile $j$\\$T \times 64$, 64 KiB};
\draw[ar] (g1)--(buf);
\node[mm] (u) at (0,-2.0) {up $j$};
\node[dr, right=0mm of u] (u1) {requant s12\\$\times$ SiLU, requant s16};
\node[memn, right=6mm of u1] (pr) {product\\1,5 MiB};
\draw[ar] (buf.south) -- (buf.south |- u1.north east) -- (u1.north east);
\draw[ar] (u1)--(pr);
\node[fd, right=6mm of pr] (fa) {A12};
\node[mm, right=0mm of fa] (dn) {down};
\draw[ar] (pr)--(fa);
\end{tikzpicture}
\captionof{figure}{FFN khi prefill. Host xếp tile W theo thứ tự gate $j$, up $j$, gate $j{+}1$, \ldots. Khi xả gate $j$, tính SiLU và giữ vào bộ đệm một tile ($T \times 64$ s12). Khi xả up $j$, nhân ngay với SiLU cùng token, cùng kênh, rồi requant về product. Gate, up và SiLU không bao giờ được lưu trọn. Khi decode, gán cặp tile cho 3 nhóm theo cùng thứ tự; bộ đệm chỉ còn 64 giá trị.}\label{fig:ffn}
\end{minipage}\par\medskip
```

Product ($T \times 1536$ s16, 1,5 MiB) vẫn phải lưu đủ. Lý do: down cần đủ 1.536 kênh của token, và chỉ chạy sau khi mọi tile gate/up xong (giữ tile W cho mọi token, B2).

# Chỗ không làm được

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
% (a)
\begin{scope}
\node[ttl, anchor=west] at (0,0.6) {(a) RMSNorm khi xả O};
\foreach \j in {0,...,8}{\pgfmathtruncatemacro{\d}{\j<3}
  \ifnum\d=1 \draw[draw=hcmutdark, fill=accentamber!40] (\j*0.45,0) rectangle ++(0.42,-0.35);
  \else \draw[draw=neutralgray, dashed, fill=white] (\j*0.45,0) rectangle ++(0.42,-0.35);\fi}
\node[sub, anchor=north] at (2.0,-0.4) {vector 576 của token $t$, lúc xả tile 2};
\node[rtxt, anchor=north] at (2.0,-0.85) {chưa đủ $\Sigma x^2$ $\Rightarrow$ chuyển sang đường cấp};
\end{scope}
% (b)
\begin{scope}[shift={(5.6,0)}]
\node[ttl, anchor=west] at (0,0.6) {(b) Tính $E$ khi xả QK};
\foreach \b in {0,...,5}{\pgfmathtruncatemacro{\d}{\b<2}
  \ifnum\d=1 \draw[draw=hcmutdark, fill=accentamber!40] (\b*0.6,0) rectangle ++(0.56,-0.35);
  \else \draw[draw=neutralgray, dashed, fill=white] (\b*0.6,0) rectangle ++(0.56,-0.35);\fi}
\node[sub, anchor=north] at (1.8,-0.4) {các khối key của một hàng};
\node[rtxt, anchor=north] at (1.8,-0.85) {max chưa biết $\Rightarrow$ điểm qua bộ đệm};
\end{scope}
% (c)
\begin{scope}[shift={(10.6,0)}]
\node[ttl, anchor=west] at (0,0.6) {(c) Nối thẳng hai phép nhân};
\draw[draw=hcmutdark, fill=hcmutblue!25] (0,0) rectangle (2.0,-0.35); \node[font=\scriptsize] at (1.0,-0.175) {Q: mọi token};
\draw[draw=hcmutdark, fill=hcmutblue!15] (2.05,0) rectangle (4.4,-0.35); \node[font=\scriptsize] at (3.2,-0.175) {QK, PV};
\node[sub, anchor=north] at (2.2,-0.4) {một mảng, chạy nối tiếp};
\node[rtxt, anchor=north] at (2.2,-0.85) {Q phải lưu chờ phép sau};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Ba giới hạn cứng. (a) Với tile ngoài, token trong, vector của một token chỉ đủ sau tile cuối. (b) Max của cả hàng chỉ biết sau khối key cuối; softmax online (cập nhật max dần) đổi thứ tự làm tròn so với contract nên không dùng. (c) Một mảng không chạy hai phép cùng lúc; prefill lại phải xong mọi token trước phép kế, nên Q, context, residual, product phải lưu.}\label{fig:khong}
\end{minipage}\par\medskip
```

Thêm một trường hợp làm được nhưng không lợi: tính SiLU và nhân với up ngay trên **đường cấp** của down. Cách này phải lưu cả gate lẫn up (2 tensor, mỗi tensor 1,5 MiB) thay vì chỉ product, và mỗi lần cấp phải đọc 2 tensor.

# Có đáng không

Mốc so sánh là **phương án không gộp**: requant vẫn làm khi xả (bắt buộc, vì nếu không phải lưu tổng 32 bit), còn mọi phép phi tuyến khác chạy thành lượt riêng qua bộ đệm activation, tốc độ 9 phần tử mỗi chu kỳ.

```{=latex}
\par\medskip\noindent\begin{minipage}{\linewidth}\centering\everymath{}
\begin{tikzpicture}[x=1cm,y=1cm]
\def\s{0.7}
\newcommand{\seg}[5]{\draw[draw=hcmutdark, fill=#4] (#1,#2*\s) rectangle (#1+1.1,#3*\s); \node[font=\scriptsize] at (#1+0.55,{(#2+#3)/2*\s}) {#5};}
\node[ttl, anchor=west] at (-0.4,3.55) {(a) Đỉnh bộ đệm activation};
\seg{0.4}{0}{0.5625}{accentteal!35}{residual}
\seg{0.4}{0.5625}{1.125}{accentteal!18}{RMSNorm}
\seg{0.4}{1.125}{2.625}{hcmutblue!18}{gate}
\seg{0.4}{2.625}{4.125}{hcmutblue!32}{up}
\node[lbl, anchor=south] at (0.95,4.125*\s) {4,1 MiB};
\node[sub, anchor=north] at (0.95,-0.05) {không gộp};
\seg{2.3}{0}{0.5625}{accentteal!35}{residual}
\seg{2.3}{0.5625}{2.0625}{accentamber!30}{product}
\seg{2.3}{2.0625}{2.125}{accentamber!12}{}
\node[lbl, anchor=south] at (2.85,2.125*\s) {2,1 MiB};
\node[sub, anchor=north] at (2.85,-0.05) {gộp};
\node[sub, anchor=west, align=left] at (3.6,2.2) {chênh 2 MiB\\$\approx$ 57 khối URAM\\$\approx$ 18\% ngân sách\\URAM ở S4};
% (b) thời gian
\begin{scope}[shift={(9.2,0)}]
\node[ttl, anchor=west] at (-2.6,3.55) {(b) Lượt riêng không chồng được (ms)};
\def\w{0.33}
\newcommand{\tbar}[4]{\draw[draw=hcmutdark, fill=hcmutblue!25] (0,#1) rectangle (#2*\w,#1+0.34); \node[font=\scriptsize, anchor=east] at (-0.05,#1+0.17) {#3}; \node[font=\scriptsize, anchor=west] at (#2*\w+0.05,#1+0.17) {#4};}
\tbar{2.6}{6.55}{RMSNorm $\times 2$}{6,6}
\tbar{2.1}{4.37}{RoPE Q, K}{4,4}
\tbar{1.6}{6.55}{residual $\times 2$}{6,6}
\tbar{1.1}{8.74}{SiLU, product}{8,7}
\draw[draw=neutralgray, dashed, fill=white] (0,0.6) rectangle (13.1*\w,0.94); \node[font=\scriptsize, anchor=east] at (-0.05,0.77) {lượt $S$ (P12)}; \node[font=\scriptsize, anchor=west] at (13.1*\w+0.05,0.77) {13,1};
\node[sub, anchor=north west, align=left] at (-2.6,0.45) {cộng 4 thanh đặc $\approx$ 26 ms (7,6\% của 344 ms); lượt $S$ chồng được (hình 4).\\Decode: $\approx$ 50 µs mỗi token, bị thời gian chờ DDR che.};
\end{scope}
\end{tikzpicture}
\captionof{figure}{Lợi của việc gộp so với phương án không gộp. (a) Đỉnh dung lượng ở pha FFN, prefill $T = 512$: không gộp cần residual, đầu ra RMSNorm, gate và up cùng lúc (SiLU và product ghi đè tại chỗ); gộp chỉ cần residual, product và bộ đệm SiLU một tile. (b) Thời gian các lượt riêng ở 9 phần tử mỗi chu kỳ, 30 layer, 300 MHz; đây là trần, vì một phần có thể chạy chồng với mảng nếu bộ nhớ đủ cổng.}\label{fig:loi}
\end{minipage}\par\medskip
```

Giá của việc gộp, so với cùng phương án không gộp:

- **Phép nhân:** gộp không cần thêm phép nhân. Đường xả cần khoảng 5--6 phép nhân mỗi làn, dùng chung giữa các phép vì mỗi phép một chế độ. Đường cấp cần khoảng 4--5 phép nhân mỗi làn. Tổng cỡ 100 DSP, tức khoảng 4% ngân sách S4. Phần lớn số này cũng cần cho lượt riêng nếu lượt riêng chạy cùng tốc độ.
- **Ràng buộc lên thiết kế khác:**
  - Thứ tự tile gate/up xen kẽ, do host sắp xếp.
  - Thêm $T$ ô $\Sigma x^2$ và bộ đệm SiLU 64 KiB.
  - 3 bản bộ đệm điểm.
  - Residual cần 2 cổng.
  - Đường xả QK không được dừng.
  - Không có ràng buộc nào mâu thuẫn với các lựa chọn đã có: tile = head, B2, cách B, xả theo cột.
- **Kiểm chứng:** các tensor không còn lưu (đầu ra RMSNorm, Q trước RoPE, xác suất, đầu ra O, gate, up, SiLU, đầu ra down) không còn nằm trong bộ nhớ để so với golden. Cần cổng quan sát trên đường xả và đường cấp (phần 10, D03). Đây là cái giá thật nhất.
- **Contract:** các chỗ gộp đề xuất giữ đủ mọi bước làm tròn của v1. Chỉ $E$ ghép, và việc gộp hai hệ số liền nhau thành một, mới đổi contract.

# Tổng hợp

| Chỗ | Gộp vào | Lợi chính ($T = 512$, mỗi layer) | Ràng buộc chính | Kết luận |
|---|---|---|---|---|
| RoPE, Q8, KV8 | Xả Q, K | 384 KiB, 1 lượt | Tile = head; trễ 32; ROM 9 bank | Nên |
| Max của hàng | Xả QK | 1 lượt đọc điểm mỗi khối hàng | 1 bộ so sánh mỗi làn; xả không dừng | Nên |
| Softmax P12 | Cấp PV | Không lưu xác suất (2,25 MiB) | Lượt $S$; 3 bản bộ đệm điểm; bảng $P$ 32 giá trị | Nên |
| Cộng residual, $\Sigma x^2$ | Xả O, down | 576 KiB × 2, 2 lượt | Residual 2 cổng; $T$ ô $\Sigma x^2$ | Nên |
| SiLU, nhân up | Xả gate, up | 4,5 MiB tensor; đỉnh giảm 2 MiB | Tile gate/up xen kẽ; bộ đệm 64 KiB | Nên |
| Argmax | Xả LM head | Không lưu logits | So sánh có xét ID khi hòa | Nên |
| RMSNorm | Cấp Linear sau | 576 KiB × 2, 2 lượt | 2 nhân mỗi làn cạnh trái; tính lại mỗi tile | Tùy timing |
| $E$ ghép, $1/S$ | Xả PV | Bỏ lượt $S$ | Đổi contract (v2) | Tùy, chỉ khi cần |
| Softmax online | Xả QK | Bỏ bộ đệm điểm (9 KiB) | Đổi thứ tự làm tròn | Bỏ |

: Đánh giá từng chỗ gộp. "Lượt" là một lần đọc–ghi tensor qua bộ đệm activation.

**Đánh giá chung.** OS-G hợp với việc tính on-the-fly, vì bốn lý do:

1. Mảng giữ tổng tại chỗ, nên mỗi kết quả ra đúng một lần và đã cộng xong. Mọi phép theo từng phần tử đều đặt được trên đường xả.
2. Mỗi làn xả là một hàng: token ở Linear, head ở attention. Vì vậy trạng thái theo hàng ($\Sigma x^2$, max, $S$, $u_1$) nằm gọn trong làn.
3. Tile bằng một head, nên RoPE và scale theo head khép kín trong tile.
4. Ở cạnh trái, 9 hàng dùng cùng một kênh tại mỗi chu kỳ. Hệ số theo kênh (smoothing, $\gamma$) phát chung cho cả 9 hàng; hệ số theo token hoặc head nằm ở từng hàng.

Trong các chỗ "nên", lợi đáng kể nhất là gộp gate/up. Không gộp chỗ này thì đỉnh bộ đệm activation tăng khoảng 2 MiB. Nếu hệ số cũng giữ trên chip (khoảng 2,2 MiB), tổng URAM vượt ngân sách S4, và prefill buộc phải chia đoạn (B2). Các chỗ còn lại lợi nhỏ hơn nhưng gần như không tốn gì.

Nếu bỏ hẳn on-the-fly, số học không đổi, nhưng phải chịu ba điều:

- Bộ đệm activation khoảng 4,1 MiB.
- Thêm một khối chạy lượt riêng, có bộ sinh địa chỉ đọc–ghi của nó.
- Tới khoảng 26 ms prefill, nếu lượt riêng không chồng được với mảng.
