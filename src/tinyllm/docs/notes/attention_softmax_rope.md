---
title: "Softmax và RoPE trên mảng OS-G"
date: "Đề xuất cho đoạn 2 · 12/12/2026"
---

```{=latex}
\newcommand{\paper}[2]{\href{https://arxiv.org/abs/#1}{#2}}
\newcommand{\src}[1]{\par\smallskip{\footnotesize\color{neutralgray}#1\par}}
\newcommand{\RN}{\operatorname{RNE}}
\newcommand{\sat}{\operatorname{sat}}
\newcommand{\onefig}{\begin{figure}[H]\centering}
\tikzset{sheet/.style={x=1mm,y=1mm},wide/.style={minimum width=33mm,minimum height=11mm},sub/.style={text=hcmutdark,align=center,font=\small}}
\newcommand{\barline}[2]{\draw[hcmutblue!25] (0,#1)--(162,#1);\node[ttl,fill=white] at (2,#1) {#2};}
\newcommand{\connect}[1]{\foreach \va/\vb in {#1}{\draw[arr] (\va)--(\vb);}}
\newcommand{\boxrow}[5]{\node[#1,minimum width=33mm,minimum height=11mm] (#2) at (#3,#4) {#5};}
\newcommand{\attnpage}{\clearpage}
\setlength{\intextsep}{7pt}
\setlength{\parskip}{4pt}
\renewcommand{\figurename}{Hình}
\captionsetup{font=small,labelfont={bf,color=hcmutdark},skip=5pt}
\makeatletter
\renewcommand\section{\@startsection{section}{1}{0pt}{-9pt}{4pt}{\large\bfseries\color{hcmutdark}}}
\def\ps@tn{%
\def\@oddhead{\footnotesize\color{hcmutdark}\textbf{TinyLLM}\quad / \quad SmolLM2-135M\hfil\color{neutralgray}Đoạn 2 \quad · \quad Attention}%
\def\@oddfoot{\footnotesize\color{neutralgray}Đề xuất vi kiến trúc \quad / \quad VCU118\hfil\color{hcmutdark}\thepage\quad / \quad 12}%
\let\@evenhead\@oddhead\let\@evenfoot\@oddfoot}
\makeatother
\pagestyle{tn}\thispagestyle{tn}
```

# Ý chính

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Chiếu Q, K, V}
  \boxrow{strong}{os}{18}{-14}{OS-G $9\times64$\\một mảng}
  \boxrow{blk}{pp}{60}{-14}{Hậu xử lý\\9 làn, ra S8}
  \boxrow{hot}{rot}{102}{-14}{Quay RoPE\\từng cặp Q/K}
  \boxrow{mem}{q}{144}{-14}{Q sau quay\\9 đầu truy vấn}
  \boxrow{mem}{k}{144}{-33}{K sau quay\\3 đầu}
  \boxrow{mem}{v}{60}{-33}{V không quay\\3 đầu}
  \connect{os/pp,pp/rot,rot/q,pp/v}
  \draw[arrm] (rot) |- (k);
  \node[lab] at (19,-33) {Vị trí $p$\\$=L_{\rm prev}+t$};
  \barline{-47}{Chờ Q và KV}
  \boxrow{strong}{qk}{18}{-62}{Cùng mảng\\$QK^{\mathsf T}$}
  \boxrow{hot}{ma}{60}{-62}{Che key\\tìm max}
  \boxrow{mem}{sc}{102}{-62}{Điểm S8\\2 vùng luân phiên}
  \boxrow{blk}{exp}{144}{-62}{Tra hàm mũ\\$E$ 8 bit}
  \connect{qk/ma,ma/sc,sc/exp}
  \boxrow{strong}{pv}{102}{-82}{Cùng mảng\\$A=\sum E V$}
  \boxrow{hot}{end}{60}{-82}{Chuẩn hóa\\đổi thang}
  \boxrow{mem}{ct}{18}{-82}{Context A12\\cấp O}
  \boxrow{blk}{sum}{144}{-82}{$S=\sum E$\\tạo hệ số $R$}
  \connect{exp/sum,pv/end,end/ct}
  \draw[arr] (exp.south)--++(0,-4) -| (pv.north);
  \draw[arr] (sum.south)--++(0,-4) -| (end.south);
  \node[wd] at (118,-71.5) {E đi cùng V};
\end{tikzpicture}
\caption{Cùng một mảng tính QK rồi nhân V với mã mũ E, không lưu ma trận xác suất.}
\end{figure}
```

- **RoPE** quay Q/K ngay khi xả. Nén bảng từ 64 xuống 10,75 KiB, giữ đúng từng mã hệ số.
- **Softmax** giữ bảng mũ v1.1 (I), nhân mã mũ 8 bit (E8) với V rồi chuẩn hóa.
- I · E8 qua các ngưỡng đã đo, giảm $1/3$ lưu lượng RAM điểm so với chuẩn hóa trước (P12).

# Vì sao vẫn giữ một hàng điểm?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[ttl] at (0,1) {Một token};
  \node[lab] at (106,1) {$L=p+1$ key hợp lệ};
  \node[strong,minimum width=54mm] (a) at (29,-11) {QK · $64\lceil L/64\rceil$};
  \node[hot,minimum width=42mm] (b) at (81,-11) {Đợi cực đại};
  \node[strong,minimum width=54mm] (c) at (133,-11) {PV · $\max(L,64)$};
  \connect{a/b,b/c}
  \node[lab] at (29,-21) {9 điểm/chu kỳ};
  \node[lab] at (81,-21) {$9\times512$ byte tối đa};
  \node[lab] at (133,-21) {9 trọng số/chu kỳ};
\end{tikzpicture}
\caption{Mảng bận tính QK nên chưa thể đồng thời nhân V cho chính hàng đó.}
\end{figure}
\src{Đề xuất chưa đo trên FPGA. Xem \texttt{docs/design/compute\_core/}, bản nháp §3.2, §4.8–4.9, §6.7, §7.2 và \texttt{numerical\_contract.md} §8.3. S là có dấu, U là không dấu, A12 là kích hoạt có dấu 12 bit.}
\attnpage
```

# Đưa hai nửa của RoPE ra liền nhau

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Một đầu Q hoặc K}
  \foreach \x/\t in {0/0,1/1,2/2,3/3,4/{\ldots},5/31,6/32,7/33,8/34,9/35,10/{\ldots},11/63}{
    \node[pe,minimum width=10.5mm,minimum height=7mm] (c\x) at (29+11.5*\x,-12) {$\t$};}
  \foreach \x/\t in {0/0,1/32,2/1,3/33,4/2,5/34,6/3,7/35,8/{\ldots},9/{\ldots},10/31,11/63}{
    \node[pemem,minimum width=10.5mm,minimum height=7mm] (r\x) at (29+11.5*\x,-37) {$\t$};}
  \node[ttl] at (0,-12) {Gốc};
  \node[ttl] at (0,-37) {Xả};
  \foreach \i/\j in {0/0,6/1,1/2,7/3,5/10,11/11}{\draw[arr] (c\i.south)--(r\j.north);}
  \foreach \i/\j/\u in {0/1/0,2/3/1,4/5/2,6/7/3,10/11/31}{
    \draw[decorate,decoration={brace,mirror,amplitude=2pt},hcmutdark] ([yshift=-1.5mm]r\i.south west)--([yshift=-1.5mm]r\j.south east) node[midway,below=3pt,lab] {$j=\u$};}
  \boxrow{blk}{h}{18}{-61}{Đóng gói\\$W_Q,W_K$}
  \node[hot,wide] (map) at (66,-61) {$\pi(2j)=j$\\$\pi(2j+1)=j+32$};
  \boxrow{blk}{mq}{110}{-61}{$M,s$ đầu ra\\cùng hoán vị}
  \node[mem,minimum height=11mm] (dma) at (147,-61) {Từ 64 B\\như cũ};
  \connect{h/map,map/mq,mq/dma}
\end{tikzpicture}
\caption{Hai chiều cách nhau 32 cột trở thành hai mục liên tiếp, giữ nguyên phép quay theo cặp gốc.}
\end{figure}
```

- Theo [TeLLMe v2, §3.3.3](https://arxiv.org/html/2510.15926v2), với cột vật lý $c$, đọc hàng $64h+\pi(c)$. Chỉ hoán vị trong đầu Q/K.
- Giữ `drn_col` vật lý. Khi ghi và đối chiếu, trả chiều về $\pi(c)$. V và O giữ thứ tự.
- Dữ liệu chờ ghép giảm từ $32\times9=288$ xuống **9 byte**, chưa tính nhãn và thanh ghi đường ống.

# Chia thời gian cho chín làn

```{=latex}
\onefig
\begin{tikzpicture}[nb]
  \setlength{\cu}{6.8mm}
  \cycruler{0}{18}
  \cyclab{1}{Nhận cột}
  \cyc[mem]{1}{0}{1}{$2j$}\cyc[hot]{1}{1}{1}{$+1$}
  \cyc[mem]{1}{18}{1}{$2j'$}
  \cyclab{2}{Làn}
  \foreach \i in {0,...,8}{\cyc[strong]{2}{(1+2*\i)}{2}{$m_{\i}$}}
  \cyclab{3}{Tử số}
  \foreach \i in {0,...,8}{\cyc{3}{(1+2*\i)}{1}{$n_0$}\cyc[hot]{3}{(2+2*\i)}{1}{$n_1$}}
  \node[lab] at (6.6,-2.80) {Thứ tự phát việc, chưa cộng độ trễ từng tầng};
  \node[mem,minimum width=27mm,minimum height=10mm] (sr) at (.45,-4) {Đọc bảng\\2 nhịp};
  \node[blk,minimum width=33mm,minimum height=10mm] (ang) at (4,-4) {Ghép góc\\5 nhịp};
  \node[blk,minimum width=33mm,minimum height=10mm] (num) at (7.8,-4) {Quay và chia\\6 nhịp};
  \node[hot,minimum width=35mm,minimum height=10mm] (round) at (11.6,-4) {Đổi thang, gói\\5 nhịp};
  \connect{sr/ang,ang/num,num/round}
  \node[kpi] at (6.3,-5.1) {Trễ mục tiêu\quad $17+18=35$ chu kỳ $\le64$};
\end{tikzpicture}
\caption{Một cặp cột mỗi 18 chu kỳ đáp ứng đúng 32 cặp trong 576 chu kỳ của tile Linear.}
\end{figure}
```

- Cột chẵn giữ 9 mã S8, trả chỗ khi rời đường ống. Cột lẻ cùng nhãn kích hoạt quay.
- Đóng hai kết quả S8 vào mỗi ô 16 bit của `PP_OUT`. Một mục ra, hai lần ghi theo chiều.
- Giữ chỗ trước khi nhận. Khi đổi phép, chờ phần đuôi nếu đầu ra có thể trùng nhịp.

```{=latex}
\src{§3.1.3, §3.1.5, §4.7.3, §6.4–6.8 cần nhận diện định dạng mới. Lịch minh họa có 18 nhịp trễ từ lúc phát việc, chưa đo sau tổng hợp. Giữ cột chẵn qua mọi chu kỳ chờ. Mặt nạ của hai cột cần giống nhau.}
\attnpage
```

# Sinh lại bảng góc từ hai phần vị trí

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[strong,minimum width=42mm] (p) at (81,0) {$p=16u+v,\quad 0\le j<32$};
  \node[blk,minimum width=42mm] (w) at (24,0) {$\omega_j=100000^{-j/32}$};
  \node[lab] at (137,0) {$F(x)=(\cos x,\sin x)$};
  \node[mem,minimum width=51mm,minimum height=16mm] (h) at (26,-21) {Bảng H · S18\\$\RN(131068\, F(16u\omega_j))$\\$1024\times36$ bit};
  \node[mem,minimum width=51mm,minimum height=16mm] (l) at (81,-21) {Bảng B · S18\\$\sat_{18}(\RN(131072\, F(v\omega_j)))$\\$512\times36$ bit};
  \node[mem,minimum width=49mm,minimum height=16mm] (ls) at (136,-21) {Bit thấp gốc\\$b_C=C\bmod2,\ b_S=S\bmod2$\\$16384\times2$ bit};
  \draw[arr] (p.south)--++(0,-4)-|(h);
  \draw[arr] (p.south)--++(0,-4)-|(ls);
  \draw[arr] (p)--(l);
  \node[strong,minimum width=68mm,minimum height=13mm] (z) at (51,-45) {$Z_C=H_c B_c-H_s B_s$\\$Z_S=H_s B_c+H_c B_s$};
  \node[hot,minimum width=46mm,minimum height=13mm] (e) at (136,-45) {Khôi phục C, S\\từng mã S16};
  \draw[arrm] (h.south)--(26,-38.5);
  \draw[arrm] (l.south)--(81,-38.5);
  \draw[arrm] (ls.south)--(e);
  \draw[arr] (z)--node[wd,above]{S37}(e);
  \node[lab] at (51,-57) {Hai bộ nhân $18\times18$ · hai chu kỳ/cặp};
  \node[kpi] at (136,-57) {10,75 KiB};
  \node[lab] at (81,-66) {$u=\lfloor p/16\rfloor,\quad v=p\bmod16$};
  \node[blk,minimum width=48mm] at (26,-76) {Địa chỉ H\\$32u+j$};
  \node[blk,minimum width=48mm] at (81,-76) {Địa chỉ B\\$32v+j$};
  \node[blk,minimum width=48mm] at (136,-76) {Địa chỉ bit\\$32p+j$};
\end{tikzpicture}
\caption{Bảng góc và hai bit thấp mỗi cặp thay cho 64 KiB hệ số, dùng chung cả 30 lớp.}
\end{figure}
```

- Dựa vào công thức cộng góc trong [Hybrid, hình 6](https://arxiv.org/pdf/2507.09010#page=5). Tách vị trí và sửa bit là đề xuất cho TinyLLM.
- Máy chủ đóng gói H, B và bit sửa. Nạp một lần khi đọc mô tả mô hình.
- $131068=4\times32767$. Chia tích cho $2^{19}$ trả về thang $32767$, chỉ cần dịch số học.

# Một bit chọn đúng số nguyên

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[blk,minimum width=43mm] (lo) at (23,0) {$f=\lfloor Z/2^{19}\rfloor$};
  \node[hot,minimum width=52mm] (par) at (82,0) {$e=(f\bmod2)\mathbin{\mathrm{XOR}} b$};
  \node[strong,minimum width=37mm] (out) at (142,0) {$y=f+e$};
  \connect{lo/par,par/out}
  \barline{-14}{Ví dụ $p=71,\ j=1$}
  \foreach \x/\txt in {14/{Mã},50/{$Z$},87/{$f$},113/{$b$},144/{$y$}}{\node[kpi] at (\x,-24) {\txt};}
  \foreach \y/\a/\z/\f/\b/\c in {-33/C/12920954536/24644/1/24645,-43/S/-11321500728/-21595/0/-21594}{
    \node[sub] at (14,\y) {$\a$}; \node[blk,minimum width=39mm] at (50,\y) {$\z$};
    \node[blk,minimum width=25mm] at (87,\y) {$\f$};
    \node[mem] at (113,\y) {$\b$}; \node[hot,minimum width=27mm] at (144,\y) {$\c$};}
\end{tikzpicture}
\caption{Với số âm, phép dịch lấy sàn để chọn đúng giữa hai mã kề nhau.}
\end{figure}
```

- So với hàm lượng giác nhân 32767, sai số lớn nhất đo được trước lấy sàn là **0,37919** mã (< 0,5).
- Vì vậy mã đích thuộc $\{f,f+1\}$. RNE trên tích lệch 3.771 mã. Sửa bit khớp **32.768/32.768**.
- Khi đổi mô hình, kiểm hết bảng. Nếu lệch mã, dùng ROM đầy đủ.

```{=latex}
\src{RNE làm tròn gần nhất, hòa chọn chẵn. Bão hòa S18 giữ miền $[-131072,131071]$. Đo bằng số nguyên 64 bit và FP64 trên \texttt{artifact\_fold/coefficients.safetensors}, hai bảng \texttt{rope.cos}, \texttt{rope.sin}. Quy tắc gốc ở \texttt{numerical\_contract.md} §7.}
\attnpage
```

# Quay một cặp mà không làm tròn giữa hai tích

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[strong,minimum height=12mm] (ab) at (15,0) {$a=x_j$\\$b=x_{j+32}$};
  \node[blk,minimum height=12mm] (n) at (59,0) {$n_0=aC-bS$\\$n_1=bC+aS$};
  \node[hot,minimum height=12mm] (r) at (106,0) {$r=\RN(n/32767)$\\S9};
  \node[mem,minimum height=12mm] (end) at (148,0) {Q8 / K8\\$\sat_8$};
  \draw[arr] (ab)--node[wd,above]{S8}(n);
  \draw[arr] (n)--node[wd,above]{S24}(r);
  \draw[arr] (r)--node[wd,above]{$M,s$}(end);
  \barline{-17}{Chia hằng số}
  \node[blk,minimum width=42mm,minimum height=12mm] (hi) at (22,-31) {$x=|n|$\\$h=x\gg15$};
  \node[blk,minimum width=47mm,minimum height=12mm] (re) at (79,-31) {$z=(x\bmod 2^{15})+h$\\$x=32767h+z$};
  \node[hot,minimum width=48mm,minimum height=12mm] (inc) at (137,-31) {$|r|=h+[z\ge16384]$\\Khôi phục dấu};
  \connect{hi/re,re/inc}
  \barline{-47}{Ví dụ $p=1,\ j=0$}
  \node[mem,minimum width=42mm] (cs) at (22,-60) {$(a,b)=(3,-4)$\\$(C,S)=(17704,27572)$};
  \node[blk,minimum width=47mm] (ex) at (79,-60) {$(163400,11900)$};
  \node[strong,minimum width=48mm] (exr) at (137,-60) {$(5,0)$ trước đổi thang};
  \connect{cs/ex,ex/exr}
  \node[lab] at (81,-70) {Quét mọi vị trí và mọi cặp mã S8 trước đổi thang};
  \node[hot,minimum width=48mm] at (26,-80) {$512\times32\times256^2$};
  \node[mem,minimum width=48mm] at (81,-80) {0 cặp sai};
  \node[blk,minimum width=48mm] at (136,-80) {$\max |r|=181$};
\end{tikzpicture}
\caption{Vì 32767 lẻ và $z$ không quá 33021, một phép so sánh đủ để làm tròn chính xác.}
\end{figure}
```

- Quét đủ $0\le |n|\le 2\cdot128\cdot32767$. Cả **8.388.353** độ lớn khớp phép chia nguyên có làm tròn.
- Giữ $r$ S9. Hệ số theo đầu cho $y=\sat_8(\RN(rM/2^s))$, $M$ U16, $s=15$ hoặc $16$.
- Hai bộ nhân tạo tử, một bộ đổi thang. Cộng hai bộ khôi phục góc thành **5 DSP** dự kiến.

# Ghi K chuyển vị ngay trong bộ gom

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[ttl] at (0,0) {Một chiều $d$};
  \foreach \x in {0,...,8}{
    \node[peon,minimum width=9mm] (b\x) at (43+10*\x,0) {\the\numexpr63+\x\relax};}
  \node[lab] at (146,0) {vị trí $p$};
  \node[ttl] at (0,-20) {Khối 0};
  \node[ttl] at (85,-20) {Khối 1};
  \node[ghost,minimum width=40mm] at (40,-20) {byte 0…62};
  \node[hot,minimum width=13mm] (k) at (69,-20) {63};
  \node[mem,minimum width=25mm] (m) at (116,-20) {byte 0…7};
  \node[ghost,minimum width=29mm] at (146,-20) {8…63};
  \draw[arra] (b0.south)--(k.north);
  \foreach \x in {1,...,8}{\draw[arrm] (b\x.south)--({105+3*\x},-16);}
  \node[lab] at (81,-32) {Chỉ bật byte hợp lệ · 64 chiều $\times$ 2 khối = 128 lần ghi};
  \node[blk,minimum width=72mm] at (38,-44) {K · một chiều, 64 vị trí};
  \node[blk,minimum width=72mm] at (123,-44) {V · một vị trí, 64 chiều};
\end{tikzpicture}
\caption{Tile chứa vị trí 63–71 cắt qua hai từ K cho mỗi chiều, giữ nguyên các byte của tiền tố.}
\end{figure}
```

- Chế độ chung dùng $t=9i+m$. Khi tách, làn $m=3g+r$ dùng token $r$, đầu $3a+g$ ở vòng $a$.
- Ghi Q theo bank $(t+64h+d)\bmod9$. Khi $T=2,3$, dành tối đa ba chu kỳ mỗi chiều.
- Xả Q rồi K rồi V. Chỉ cho QK đọc sau khi Q và cả ba bộ gom KV ghi xong.

```{=latex}
\src{Xem §3.2.3–4 và §4.8.1. Kiểm tra riêng hoán vị W và hệ số với 18 đầu vào A12 tổng hợp mỗi lớp. Khớp 414.720 mã trước quay và toàn bộ mã Q/K sau đổi thang.}
\attnpage
```

# Tìm cực đại trong lúc xả QK

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Chín đầu song song}
  \boxrow{strong}{q}{18}{-14}{Điểm $x_{hl}$ · S8\\đã tính $1/8$}
  \boxrow{blk}{v}{60}{-14}{Key $l=64b+c$\\$l<L$ ?}
  \boxrow{hot}{max}{102}{-14}{$m_h\gets\max(m_h,x_{hl})$\\9 thanh ghi}
  \boxrow{mem}{row}{144}{-14}{Lưu 9 mã\\$512\times72$ bit}
  \connect{q/v,v/max}
  \draw[arrm] (v.south)--++(0,-5)-|(row.south);
  \node[wd] at (114,-24.5) {chỉ key hợp lệ};
  \node[lab] at (18,-24) {$g=\lfloor h/3\rfloor$};
  \barline{-35}{Ví dụ $L=71$}
  \node[strong,minimum width=70mm] at (37,-48) {Khối 0 · 64 key};
  \node[hot,minimum width=17mm] at (83,-48) {7 key};
  \node[ghost,minimum width=66mm] at (127,-48) {57 cột bị che};
  \foreach \x/\n in {3/0,71/63,76/64,90/70,96/71,159/127}{\node[lab] at (\x,-56) {\n};}
  \boxrow{mem}{x}{18}{-70}{Đọc điểm\\khi đủ hàng}
  \boxrow{blk}{d}{60}{-70}{$d=m_h-x_{hl}$\\U8, $0\ldots255$}
  \boxrow{hot}{e}{102}{-70}{$E=T_h[d]$\\9 bảng độc lập}
  \boxrow{blk}{acc}{144}{-70}{$S_h=\sum_l E_{hl}$\\U17}
  \connect{x/d,d/e,e/acc}
\end{tikzpicture}
\caption{Mặt nạ tách khỏi dữ liệu để điểm 0 do đệm không lấn át hàng toàn âm.}
\end{figure}
```

- Khởi tạo max bằng key đầu. Chốt sau khối cuối, tính cả key cuối.
- Mỗi hàng có $E_{\max}=255$. Bởi vậy $255\le S\le130560$. Báo lỗi nếu không có key hợp lệ.
- Gắn lớp, token và $L$ vào vùng điểm. Chỉ tăng bộ đếm khi cả hai phía nhận cùng phần tử.

# Hai cách nạp cùng một mạch tra bảng

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[ttl] at (0,0) {Hiệu $d$};
  \foreach \x/\n in {38/0,50/1,62/2,74/3,86/4,98/5,110/6,122/7,134/8,146/9,158/10}{\node[lab] at (\x,0) {$\n$};}
  \node[ttl] at (0,-10) {I · v1.1};
  \node[ttl] at (0,-19) {D · trực tiếp};
  \foreach \n [count=\i from 0] in {255,255,197,197,197,197,152,152,152,118,118}{\node[pe,minimum width=11.5mm,minimum height=7mm] at (38+12*\i,-10) {\n};}
  \foreach \n [count=\i from 0] in {255,236,219,203,189,175,162,150,140,129,120}{\node[pemem,minimum width=11.5mm,minimum height=7mm] at (38+12*\i,-19) {\n};}
  \node[blk,minimum width=79mm,minimum height=13mm] at (40,-36) {$I[d]=\mathrm{LUT}_{32}[\min(31,\RN(dM/2^s))]$\\Sai số lớn nhất · 30,8053};
  \node[hot,minimum width=79mm,minimum height=13mm] at (123,-36) {$D[d]=\RN(255\exp(-\Delta_{\rm score}d))$\\Sai số lớn nhất · 0,5000};
  \barline{-54}{Đề xuất bố trí hệ số lớp}
  \node[mem,minimum width=53mm,minimum height=12mm] (et) at (27,-68) {Bảng E · 288 từ\\$5824+32h+\lfloor d/4\rfloor$};
  \node[ghost,minimum width=19mm,minimum height=12mm] at (65,-68) {Đệm\\32 từ};
  \node[mem,minimum width=41mm,minimum height=12mm] at (97,-68) {Sau quay · 12 từ\\6144…6155};
  \node[ghost,minimum width=42mm,minimum height=12mm] at (141,-68) {Bảng kế tiếp\\từ 6208};
  \node[lab] at (81,-79) {E ở byte $d\bmod 4$ · 9 hệ số Q và 3 hệ số K · còn 3.008 từ cho các khối khác};
\end{tikzpicture}
\caption{Các mã minh họa ở lớp 0, đầu 0 cho hiệu điểm từ 0 đến 10. Sai số đo trên toàn bộ bảng.}
\end{figure}
```

- I gộp phép đổi chỉ số và bảng mũ hiện có. D bỏ bước làm tròn chỉ số, đổi số học.
- Đo $270\times256$ ô so với mũ thực. Chỉ số khác 0 cuối của I/D là 120/118.
- Với $d\ge128$, ép E bằng 0. Nạp 288 từ lúc rảnh cổng hệ số, xong trước QK.

```{=latex}
\src{Nguồn I từ \texttt{ptq\_fast\_runtime.py} hàm \texttt{\_softmax} và \paper{2511.21513}{IntAttention}. D dựa trên tra trực tiếp như \href{https://github.com/google/XNNPACK/blob/master/src/operators/softmax-nc.c}{XNNPACK}, dùng thang từng đầu của TinyLLM.}
\attnpage
```

# Đặt phép chia trước hay sau khi nhân V?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{P12 · chuẩn hóa từng key}
  \boxrow{mem}{e}{18}{-15}{$E$ và $S$\\đã biết}
  \node[blk,minimum height=11mm,minimum width=44mm] (p) at (66,-15) {$P_l=\RN(4095 E_l/S)$\\U12};
  \boxrow{strong}{p1}{112}{-15}{$U=\sum_l P_l V_l$\\S21}
  \node[mem,minimum width=22mm] (s1) at (149,-15) {$U$};
  \connect{e/p,p/p1,p1/s1}
  \barline{-30}{E8 · chuẩn hóa sau khi nhân V}
  \boxrow{mem}{e2}{18}{-46}{$E$ đang đọc\\U8}
  \node[strong,minimum height=11mm,minimum width=46mm] (t) at (66,-46) {$A=\sum_l E_l V_l$\\S25};
  \node[hot,minimum height=11mm,minimum width=54mm] (u) at (133,-46) {$U=\RN(A R/2^k)$\\S21};
  \node[blk,minimum height=12mm,minimum width=46mm] (s) at (66,-65) {$S=\sum_l E_l$\\$k=\lfloor\log_2 S\rfloor+5$};
  \node[hot,minimum height=12mm,minimum width=54mm] (rr) at (133,-65) {$R=\RN(4095\cdot 2^k/S)$\\U17};
  \connect{e2/t,t/u,s/rr,rr/u}
  \draw[arr] (e2) |- (s);
  \node[blk,minimum width=157mm,minimum height=10mm] at (81,-84) {Chung hai nhánh\quad $\mathrm{context}_{h,d}=\sat_{12}(\RN(U_{h,d}\,M_{h,d}/2^{s_{h,d}}))$ \quad A12 cho O};
\end{tikzpicture}
\caption{E8 cộng mẫu song song với tích EV, rồi dùng một hệ số cho cả 64 chiều của từng đầu.}
\end{figure}
```

- Thừa số 4095 giữ thang của bảng PV hiện có. Đổi vị trí làm tròn làm thay đổi mã context.
- $|A|\le128S\le16711680$. Quét 130.306 mẫu số thấy $65521\le R\le131040$, sai số tương đối tối đa 7,61 phần triệu.
- $A R$ giữ S43. Sau dịch $k=12\ldots21$, $|U|\le524164$. Không bão hòa trước bước nhân hệ số PV.

# Ba key có thể cho hai mã U khác nhau

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \foreach \x/\s in {12/{Đại lượng},47/{Key 0},68/{Key 1},89/{Key 2},132/{Kết quả}}{\node[kpi] at (\x,0) {\s};}
  \foreach \y/\s/\a/\b/\c/\tot/\sty in {-10/E/255/236/219/{S=710}/mem,-20/V/10/-5/21/{A=5969}/blk,-30/P/1471/1361/1263/{U=34428}/blk}{
  \node[kpi] at (12,\y) {$\s$};\foreach \x/\d in {47/\a,68/\b,89/\c}{\node[\sty,minimum width=19mm] at (\x,\y) {$\d$};}
  \node[\sty,minimum width=51mm] at (132,\y) {$\tot$};}
  \node[ttl] at (0,-42) {Sau EV};
  \node[hot,minimum width=61mm] at (68,-42) {$k=14,\quad R=94496$};
  \node[hot,minimum width=51mm] at (132,-42) {$U=34427$};
  \node[blk,minimum width=148mm] at (81,-57) {$U_{\rm P12}=1471\times10-1361\times5+1263\times21=34428$};
  \node[hot,minimum width=148mm] at (81,-68) {$U_{\rm E8}=\RN(5969\times94496/16384)=34427$};
\end{tikzpicture}
\caption{Ví dụ dùng bảng D, một chiều V và ba hiệu điểm 0, 1, 2. Đây là U trước đổi thang.}
\end{figure}
```

- Với 512 điểm bằng nhau, P8 làm tròn thành toàn 0. P12 cho 8 mỗi key, tổng 4096.
- Khi max tăng, không nhân lại các mã mũ đã làm tròn. Chẳng hạn $236^2/255$ làm tròn thành 218, khác 219.

```{=latex}
\src{Đối chiếu \texttt{numerical\_contract.md} §8.2–8.3 và \paper{2307.08691}{FlashAttention-2} §3.1. Hệ số $R$ U17 là biến thể đánh giá ở đây.}
\attnpage
```

# Xen kẽ hai token để che thời gian xả

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Ví dụ $L=129,130,131$}
  \foreach \x/\s in {1/0,29/192,57/384,76/513,104/705,123/835,142/966}{\node[lab] at (\x+17,-9) {\s};}
  \foreach \y/\s in {-18/{Mảng},-30/{Vùng A},-42/{Vùng B},-54/{Tra $E$}}{\node[kpi,anchor=west] at (-1,\y) {\s};}
  \foreach \x/\w/\s/\col in {18/28/{QK 0}/strong,46/28/{QK 1}/strong,74/19/{PV 0}/hot,93/28/{QK 2}/strong,121/19/{PV 1}/hot,140/19/{PV 2}/hot}{
  \node[\col,anchor=west,minimum width=\w mm] at (\x,-18) {\s};}
  \foreach \x/\w/\y/\s in {18/75/-30/{Giữ token 0},93/66/-30/{Giữ token 2},46/94/-42/{Giữ token 1}}{
  \node[mem,anchor=west,minimum width=\w mm] at (\x,\y) {\s};}
  \foreach \x/\s in {74/0,121/1,140/2}{\node[blk,anchor=west,minimum width=19mm] at (\x,-54) {$E_{\s}$};}
  \node[lab] at (84,-64) {Mốc phát lý tưởng · chưa tính chờ, đọc trước và chu kỳ kết thúc};
  \node[hot,minimum width=145mm] at (88,-75) {Giải phóng điểm sau đọc cuối · giữ riêng $(R,k)$ tới cột xả 63};
\end{tikzpicture}
\caption{QK của token sau có thể lấp khoảng đợi của token trước. Đây là thứ tự phát dự kiến.}
\end{figure}
```

- Đặt chỗ A/B trước QK. Chỉ phát PV khi cực đại và cặp $(E_l,V_l)$ sẵn sàng. Decode dùng một vùng.
- Gặp nghẽn, giữ dữ liệu và chỉ số. Đọc V qua ba bank, đồng bộ bằng bộ đệm có chỗ giữ.
- Token cuối thiếu QK kế để che đuôi. Phải tính thời gian chờ đó khi đo hiệu năng.

# Đưa mẫu số tới trước kết quả EV

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \boxrow{mem}{a}{18}{0}{Tra E\\9 byte/nhịp}
  \boxrow{mem}{b}{60}{0}{FIFO $32\times72$\\288 byte}
  \boxrow{strong}{c}{102}{0}{EV\\E mở rộng 0}
  \boxrow{mem}{d}{144}{0}{FIFO xả\\A của 9 đầu}
  \connect{a/b,b/c,c/d}
  \boxrow{blk}{s}{18}{-23}{9 tổng S\\khi vào FIFO}
  \boxrow{hot}{r}{60}{-23}{Một bộ chia\\17 bước}
  \boxrow{mem}{g}{102}{-23}{9 cặp $(R,k)$\\theo token}
  \boxrow{blk}{m}{144}{-23}{Chờ đủ R\\rồi lấy A}
  \connect{a/s,s/r,r/g,g/m,d/m}
  \barline{-38}{Hai DSP mỗi làn}
  \node[blk,minimum width=42mm,minimum height=12mm] (u) at (23,-53) {DSP thứ nhất\\S25 $\times$ U17};
  \node[hot,minimum width=30mm,minimum height=12mm] (t) at (65,-53) {RNE\\dịch $k$};
  \node[blk,minimum width=37mm,minimum height=12mm] (o) at (105,-53) {DSP thứ hai\\S21 $\times$ U16};
  \node[mem,minimum width=32mm,minimum height=12mm] (y) at (146,-53) {RNE · dịch $s$\\A12};
  \connect{u/t,t/o,o/y}
  \node[lab] at (81,-67) {Bộ chia nhận một S mỗi nhịp · 17 tầng, 8 nhịp lệch, 3 nhịp phụ};

\end{tikzpicture}
\caption{Đọc trước tối đa 32 key giúp che phép chia. Khi chưa đủ hệ số, chờ tại FIFO xả.}
\end{figure}
```

- Bắt đầu nạp ngay khi có max. Cấp EV ngay khi có cặp hợp lệ.
- Dịch–trừ 17 bit thương. Với dư $r$, tăng thương nếu $2r>S$ hoặc hòa và thương lẻ.
- Mục tiêu 28 nhịp cho 9 đầu. Từ lúc lấy mục xả, giữ $D_{PP}\le32$.

```{=latex}
\src{Theo \paper{2307.03493}{ITA} và \href{https://docs.amd.com/api/khub/documents/tvTJfGUQMBC4DwiYDsl4hg/content}{AMD PG151}. Đề xuất chuyển 18 DSP từ tích S30 × U16 sang hai tầng nối tiếp cho EV. Dự phòng thêm 9 DSP nếu đường chọn chế độ làm giảm tần số.}
\attnpage
```

# Đếm truy cập vào bộ nhớ cục bộ

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Một token, $L=512$}
  \node[ttl] at (0,-13) {P12};
  \node[ttl] at (0,-27) {E8};
  \foreach \x/\s in {37/{Ghi điểm},78/{Đọc tìm S},119/{Đọc cấp PV}}{
   \node[blk,minimum width=39mm] at (\x,-13) {\s};}
  \node[blk,minimum width=39mm] at (37,-27) {Ghi điểm};
  \node[hot,minimum width=39mm] at (78,-27) {Đọc cấp EV};
  \node[ghost,minimum width=39mm] at (119,-27) {Bỏ một lượt};
  \node[kpi] at (152,-13) {13,5 KiB};
  \node[kpi] at (152,-27) {9 KiB};
  \node[lab] at (78,-36) {Mỗi lượt $512\times9=4608$ byte · chỉ tính RAM điểm};
  \barline{-46}{Prefill 512 · 30 lớp}
  \node[blk,minimum width=66mm,minimum height=12mm] (n) at (34,-60) {$N=30\sum_{L=1}^{512}L$\\3.939.840 key};
  \node[hot,minimum width=39mm,minimum height=12mm] (save) at (94,-60) {$9N$ byte\\33,82 MiB};
  \node[mem,minimum width=39mm,minimum height=12mm] (time) at (141,-60) {$N/(300\,\mathrm{MHz})$\\13,13 ms};
  \draw[arr] (n)--(save);
  \draw[arr] (n.south)--++(0,-4)-|(time.south);
  \node[lab] at (81,-77) {Decode $L=512$ · giảm 4,5 KiB/lớp · vẫn bị giới hạn bởi DDR theo §4.9};
\end{tikzpicture}
\caption{Bỏ lượt tính S riêng giảm một phần ba lưu lượng RAM điểm. 13,13 ms chỉ ứng với quét tuần tự.}
\end{figure}
```

- Đối chứng P12 tra E hai lần rồi chia lúc cấp PV, không lưu P.
- Nếu che hết lượt quét, bỏ nó không giảm thời gian. Số MAC và lượt đọc KV giữ nguyên.
- Xả RoPE trực tiếp như §7.2 tránh $2\times768\times512\times30$ byte (22,5 MiB) so với lưu Q/K thô.

# Tài nguyên ở tốc độ yêu cầu

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \barline{0}{Ước tính phần tăng thêm}
  \foreach \x/\s in {25/Khối,68/Bộ nhớ,109/Phép nhân,146/Thông lượng}{\node[kpi] at (\x,-10) {\s};}
  \foreach \y/\name/\ram/\mul/\rate/\sty in {-21/RoPE đầy đủ/16 BRAM36/3 DSP/{1 cặp/2 nhịp}/blk,-34/RoPE nén/{2{,}5 BRAM36}/5 DSP/{1 cặp/2 nhịp}/hot,-47/Điểm QK/2 BRAM36/0 DSP/{9 điểm/nhịp}/mem,-60/Bảng mũ/{9.216 bit}/0 DSP/{9 mã/nhịp}/mem,-73/Chuẩn hóa EV/288 B FIFO/{0 hoặc 9 DSP}/{9 mã/nhịp}/hot}{
    \node[\sty,minimum width=45mm] at (24,\y) {\name};
    \node[blk,minimum width=37mm] at (68,\y) {\ram};
    \node[blk,minimum width=36mm] at (108,\y) {\mul};
    \node[blk,minimum width=32mm] at (145,\y) {\rate};}
\end{tikzpicture}
\caption{RoPE nén đổi hai DSP lấy 13,5 BRAM36 tương đương, không dùng thêm URAM.}
\end{figure}
```

- Hai bảng góc dùng 1 BRAM36 và 1 BRAM18. Hiệu chỉnh dùng 1 BRAM36.
- Cộng vào 93 BRAM36 thành 97,5/720. Bảng mũ và FIFO nhỏ dùng RAM phân tán.
- Cần đo cả logic chia và dây nối. E10 vừa bộ nhân 27 bit, E12 cần 29 bit.

```{=latex}
\src{Giả định §0.3, §3.6 và §6.2. Kích thước khối theo \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Block-RAM-Library-Primitives}{AMD UG573} và \href{https://docs.amd.com/api/khub/documents/pTysoma4TYgNH95BrY1Sbw/content}{UG579}. Với mũ U$b$, $|A|\le 128\times512(2^b-1)$. E10 cần 146 ô/đầu, E12 cần 172 với bảng D, chưa chấm trên tập chọn.}
\attnpage
```

# Chất lượng trên SmolLM2-135M

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.93]
  \node[ttl] at (0,0) {Đo trên tập chọn};
  \node[lab] at (113,0) {PPL càng thấp càng tốt · PIQA càng cao càng tốt};
  \foreach \x/\s in {16/{Cấu hình},50/{PPL 64},81/{PIQA /919},113/{KV 32},146/{KV 448}}{\node[kpi] at (\x,-11) {\s};}
  \newcommand{\qline}[7]{\node[#7,minimum width=31mm] at (16,#1) {#2};\foreach \x/\n in {50/{#3},81/{#4},113/{#5},146/{#6}}{\node[#7,minimum width=30mm] at (\x,#1) {\n};}}
  \qline{-22}{Ngưỡng}{$\le23{,}7034$}{$\ge605$}{$\le28{,}0099$}{$\le12{,}6204$}{ghost}
  \qline{-34}{I · P12}{23,3917}{605}{27,3758}{12,6102}{blk}
  \qline{-46}{I · E8}{23,4751}{612}{27,2111}{12,5873}{hot}
  \qline{-58}{D · P12}{23,4136}{610}{26,6861}{12,3462}{blk}
  \qline{-70}{D · E8}{23,4266}{Chưa đủ}{27,4647}{\textcolor{red!75!black}{\textbf{12,6656}}}{blk}
  \node[lab] at (81,-80) {I = bảng v1.1 · D = bảng trực tiếp · P12 = trước PV · E8 = sau EV};
  \node[lab] at (81,-87) {PPL trên 64 cửa sổ · KV là PPL giải mã sau khi nạp 32 hoặc 448 token};
\end{tikzpicture}
\caption{Trong mỗi cấu hình, cả 16 ca dùng KV giữ nguyên tiền tố và khớp mã logits khi tính lại.}
\end{figure}
```

- I · P12 là mốc v1.1 ở contract §14.4. Xét ngưỡng §14.3 trước khi làm tròn, giữ nguyên trọng số.
- I · E8 qua ngưỡng, thêm 7 câu đúng. D · E8 trượt KV 448 dù mũ chính xác hơn.
- Chưa kiểm tra lại sinh tham lam và nạp mô hình. Chưa dùng tập kiểm tra cuối.

# Các điểm phải khớp trước khi chốt đặc tả

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.93]
  \barline{0}{Kiểm tra số nguyên}
  \boxrow{blk}{a}{18}{-15}{Q/K trước quay\\gắn $\pi(c)$}
  \boxrow{blk}{b}{60}{-15}{Q và K8\\sau quay}
  \boxrow{blk}{c}{102}{-15}{$m,E,S,R$\\theo đầu}
  \boxrow{blk}{d}{144}{-15}{$A,U$ và\\context A12}
  \connect{a/b,b/c,c/d}
  \barline{-30}{Nơi cần cập nhật}
  \node[blk,minimum width=48mm,minimum height=13mm] at (26,-45) {§2.4, §2.6–7\\cận EV, thay P12};
  \node[blk,minimum width=48mm,minimum height=13mm] at (81,-45) {§3, §4.5, §4.8\\hoán vị, bảng, cấp E};
  \node[blk,minimum width=48mm,minimum height=13mm] at (136,-45) {§6, §7, §10\\thời điểm, đối chiếu};
  \node[hot,minimum width=157mm,minimum height=10mm] at (81,-64) {D03–D06 · Chấm lại bản số học kế tiếp trước khi chốt};
\end{tikzpicture}
\caption{So mã sau bão hòa và ghi thêm từng tổng của hàng khi bỏ P12.}
\end{figure}
```

- Thử $L=1,63,64,65,511,512$, $T=1,2,3,9,10$, max cuối, hòa, toàn âm, key bị che và nối tiếp giải mã.
- Khi dừng hoặc đặt lại, kiểm tra thẻ token, vị trí tuyệt đối, quyền ghi KV và chỗ đã giữ.
- Đo sau đặt mạch với cùng tải ở 300 MHz. Tách thời gian đợi RAM, mảng và chia.

```{=latex}
\src{Từ \texttt{src/tinyllm/quantize/}, chạy \texttt{ptq\_fast\_eval.py} với \texttt{artifact\_fold}, PyTorch 2.6 CPU. D · E8 đã đo đủ 64 cửa sổ và 16 ca KV riêng. PIQA bị dừng giữa chừng, không tính điểm. Mã tái lập ở cuối nguồn Markdown.}
\attnpage
```

# Khảo sát RoPE theo vị trí đặt phép quay

```{=latex}
\newcommand{\colheads}[1]{
  \fill[hcmutblue!10,rounded corners=2pt] (0,5) rectangle (162,-5);
  \node[kpi] at (21,0) {Công trình};
  \node[kpi] at (64,0) {#1};
  \node[kpi] at (112,0) {Lý do trên OS-G};
  \node[kpi] at (151,0) {Xét};}
\newcommand{\cand}[5]{
  \begin{scope}[shift={(0,-11*#1)}]
  \draw[hcmutblue!20] (0,-5.4)--(162,-5.4);
  \node[align=center] at (21,0) {#2};
  \node[align=center] at (64,0) {#3};
  \node[align=center] at (112,0) {#4};
  \node[align=center] at (151,0) {#5};
  \end{scope}}
\newcommand{\legendmarks}{\node[lab] at (81,-80) {Tròn = giữ \qquad Thoi = dự phòng \qquad Vuông = loại ở cấu hình này};}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.91]
  \colheads{Vị trí}
  \cand{1}{\paper{2104.09864}{RoFormer}}{Quay Q/K}{Giữ góc tương đối}{\good}
  \cand{2}{\paper{2510.15926}{TeLLMe v2}}{Đổi hàng W}{Chờ một cột}{\good}
  \cand{3}{\href{https://docs.nvidia.com/cudnn/latest/operations/RoPE/}{cuDNN RoPE}}{Quay sát QK}{Lặp quay khi đọc}{\poor}
  \cand{4}{\paper{2401.18079}{KVQuant}}{Nén trước quay}{Quay lại K cũ}{\poor}
  \cand{5}{\paper{2604.09742}{RoME}}{Dạng ma trận}{Tranh lượt Linear}{\poor}
  \cand{6}{\paper{2601.10953}{SwiftKV-MHA}}{Mạch từng đầu}{Nhân bản mạch quay}{\poor}
  \legendmarks
\end{tikzpicture}
\caption{Lấy cách hoán vị của TeLLMe v2, rồi quay trên đường xả và ghi đúng chiều gốc.}
\end{figure}
```

- Quay K khi đọc đòi xử lý 64 key mỗi nhịp cho từng nhóm ba đầu Q.
- Đặt RoPE trong bộ gom K vẫn cần đường riêng cho Q. Dùng chung mạch trước khi tách.
- Dấu đánh giá từng kỹ thuật. Liên kết mở công trình gốc, kể cả bản tiền công bố.

# Khảo sát cách tạo sin và cos

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.91]
  \colheads{Cách tạo}
  \cand{1}{\paper{2510.15926}{TeLLMe v2}}{Bảng trong DDR}{Đọc ngoài lặp lại}{\poor}
  \cand{2}{\paper{2104.09864}{RoFormer} + v1 §7}{ROM S16 đủ}{Đúng, dễ định thời}{\fair}
  \cand{3}{\paper{2502.10659}{Li · KV260}}{¼ chu kỳ sóng}{Lượng tử góc}{\fair}
  \cand{4}{\paper{2507.09010}{Hybrid} / \paper{2601.10953}{SwiftKV}}{Cộng góc lặp}{Sai số tích lũy}{\poor}
  \cand{5}{\href{https://doi.org/10.1109/JETCAS.2025.3556443}{Li · JETCAS}}{Quay CORDIC}{Bù góc, lặp dịch}{\poor}
  \cand{6}{\href{https://doi.org/10.1016/j.vlsi.2026.102920}{SC-RoPE}}{Chuỗi bit ngẫu nhiên}{258 nhịp/phép quay}{\poor}
  \legendmarks
\end{tikzpicture}
\caption{Giữ công thức cộng góc của Hybrid, tra hai phần độc lập và sửa bit để tránh sai số tích lũy.}
\end{figure}
```

- Thử góc gần nhất theo bước $\pi/8192$. So ROM S16, lệch **22.891** hệ số, tối đa 7 mã.
- Truy hồi từ vị trí 0 với hệ số S16, RNE mỗi bước. Lệch **31.058**, tối đa 293 mã.
- Hai phép thử nội bộ. SC-RoPE công bố 258 chu kỳ với chuỗi 256 bit, vượt trần 64.

```{=latex}
\src{Khảo sát đến 12/12/2026 theo RoPE, FPGA, CORDIC, tách góc, hoán vị và bộ nhớ KV. Đối với SC-RoPE và Li (JETCAS), căn cứ vào tóm tắt công bố.}
\attnpage
```

# Softmax trực tuyến đến đâu?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.75]
  \colheads{Thời điểm}
  \cand{1}{\paper{1805.02867}{Milakov}}{Cập nhật cực đại}{Nhận lúc xả}{\good}
  \cand{2}{\paper{1805.02867}{Milakov}}{Sửa tổng trên E8}{Sai khi làm tròn}{\poor}
  \cand{3}{\paper{2205.14135}{FlashAttention}}{Gộp theo khối}{Phải lưu tử tạm}{\poor}
  \cand{4}{\paper{2307.08691}{FlashAttention-2}}{Chia cuối hàng}{Bỏ lượt tính S}{\good}
  \cand{5}{\paper{2311.01282}{FlashDecoding++}}{Dùng chung max}{Đã có max thật}{\poor}
  \cand{6}{\paper{2611.09225}{Fused-Softmax}}{Gộp mũ vào GEMM}{Cần định dạng FP}{\poor}
\end{tikzpicture}
\caption{Tích lũy mũ sau khi biết cực đại cuối cùng, chia sau khi đã nhân V.}
\end{figure}
```

- Chuẩn hóa trực tuyến chính xác trên số thực. Làm tròn E8 làm hỏng tính chất này (trang 6).

# Những kiến trúc có thể thay lịch hiện hành

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.75]
  \colheads{Ánh xạ}
  \cand{1}{\paper{2601.10953}{SwiftKV}}{Từng cặp K,V}{Tranh cổng KV}{\poor}
  \cand{2}{\paper{2507.11331}{SystolicAttention}}{Sửa mảng FSA}{Phải sửa PE}{\poor}
  \cand{3}{\paper{2611.09522}{Atik}}{Chung mảng MAC}{Không thêm mảng}{\good}
  \cand{4}{\paper{2604.25306}{QFlash}}{Tích lũy theo khối}{Đổi thang từng khối}{\fair}
  \cand{5}{\paper{2307.03493}{ITA}}{Chia theo hàng}{Giảm số bộ chia}{\good}
  \cand{6}{\paper{2411.17847}{SoftmAP}}{Tính trong nhớ}{Khác loại RAM}{\poor}
\end{tikzpicture}
\caption{Lịch QK rồi EV dùng một cổng đọc mỗi bank, còn lịch SwiftKV cần đồng thời cả K và V.}
\end{figure}
```

- Nếu chia mỗi 64 key, phải bảo toàn $9\times64$ tử qua các lần chuyển mảng, kèm hiệu chỉnh max.

# Chọn phép chia và cách tích lũy

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.75]
  \colheads{Chuẩn hóa}
  \cand{1}{\paper{2511.21513}{IntAttention} + v1}{Chia từng mã}{P12 khớp v1.1}{\fair}
  \cand{2}{\paper{2604.23647}{Choi} / \href{https://docs.amd.com/api/khub/documents/tvTJfGUQMBC4DwiYDsl4hg/content}{PG151}}{Dịch và trừ}{Giữ dư cho RNE}{\good}
  \cand{3}{\paper{2103.09301}{Softermax}}{Xấp xỉ $1/S$}{Thêm sai số hàng}{\poor}
  \cand{4}{\paper{2510.17189}{SOLE}}{Chia miền log}{Hệ số thô}{\poor}
  \cand{5}{\paper{2606.17781}{MIVE}}{Dùng chung RMSNorm}{Chờ lịch RMSNorm}{\fair}
  \cand{6}{\paper{2612.04439}{EMLUT}}{Dùng chung log/mũ}{Đổi miền số}{\poor}
\end{tikzpicture}
\caption{Bộ chia tạo R dùng chung cho 64 chiều, còn v1.1 yêu cầu bảng I và phép chia từng mã P12.}
\end{figure}
```

- Tròn là giữ, thoi là dự phòng, vuông là loại. Tốc độ trên nền khác chỉ để tham khảo.

```{=latex}
\attnpage
```

# Bảng mũ, đa thức hay thay cơ số?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.69]
  \colheads{Tính mũ}
  \cand{1}{\paper{2511.21513}{IntAttention}}{Chỉ số ngắn}{Khớp LUT32}{\good}
  \cand{2}{\href{https://github.com/google/XNNPACK/blob/master/src/operators/softmax-nc.c}{XNNPACK}}{Tra hiệu điểm}{Chỉ đạt với P12}{\fair}
  \cand{3}{\paper{2101.01321}{I-BERT}}{Đa thức bậc hai}{Thêm phép nhân}{\poor}
  \cand{4}{\paper{2207.01405}{I-ViT}}{Shiftmax}{Đổi phép tính mũ}{\poor}
  \cand{5}{\paper{2405.17849}{I-LLM}}{DI-ClippedSoftmax}{Cần thang động}{\poor}
  \cand{6}{\paper{2103.09301}{Softermax}}{Cơ số hai}{Dịch khi đổi max}{\fair}
\end{tikzpicture}
\caption{Tính sẵn 256 giá trị trên máy chủ tránh nhân hệ số chỉ mục ở cả chín làn.}
\end{figure}
```

- Cơ số hai thuận tiện khi đổi max, cần kiểm tra lại hệ số QK và làm tròn.

# Khi dung lượng bảng không còn là nút thắt

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.69]
  \colheads{Giảm chi phí}
  \cand{1}{\paper{2604.23647}{Choi}}{Hai bảng con}{Thêm tích ghép}{\poor}
  \cand{2}{\href{https://www.mdpi.com/2079-9292/15/6/1312}{Distribution-Aware}}{Đoạn không đều}{Cần tìm đoạn}{\poor}
  \cand{3}{\href{https://www.mdpi.com/2079-9292/15/9/1774}{Small-FPGA}}{Chuỗi Maclaurin}{Nhiều tầng nhân}{\poor}
  \cand{4}{\paper{2410.03185}{EXAQ}}{Mũ ít bit}{Mất đuôi nhỏ}{\poor}
  \cand{5}{\paper{2504.11227}{VEXP}}{Mũ BF16}{Cần dấu phẩy động}{\poor}
  \cand{6}{\paper{2511.06767}{QUARK}}{Log-sum-exp}{Đổi miền tính}{\poor}
\end{tikzpicture}
\caption{Các phương án này cần thêm toán tử hoặc đổi độ chính xác để thay bảng 128 byte mỗi đầu.}
\end{figure}
```

- Cần đọc đồng thời chín bảng. Một cổng gây nghẽn dù bảng nhỏ.
- Loại [NLI](https://arxiv.org/abs/2602.02988) và [nội suy trên FPGA](https://arxiv.org/abs/2611.40175) vì cần chín đường nội suy song song.

# Vì sao không bỏ chuẩn hóa hoặc bỏ key?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.69]
  \colheads{Đổi giải thuật}
  \cand{1}{\paper{2402.10930}{ConSmax}}{Học hằng số}{Cần huấn luyện}{\poor}
  \cand{2}{\paper{2604.02292}{HCCS}}{Tuyến tính chặn}{Đổi hàm gốc}{\poor}
  \cand{3}{\paper{2412.08585}{TurboAttention}}{Bỏ đuôi nhỏ}{V dùng chung}{\poor}
  \cand{4}{\paper{2012.09852}{SpAtten} / \paper{2110.09310}{Energon}}{Tỉa hoặc lọc}{Đổi tập key}{\poor}
  \cand{5}{\paper{2511.21513}{IntAttention} + v1}{$E=0$ chính xác}{Tắt tích vô ích}{\fair}
  \cand{6}{\paper{2501.19399}{SSMax}}{Thang theo $L$}{Đổi thang QK}{\poor}
\end{tikzpicture}
\caption{Một đầu có E bằng 0 chưa đủ để bỏ đọc V của cả nhóm ba đầu.}
\end{figure}
```

- Chỉ xét bỏ nhịp nếu cả chín E bằng 0 và vẫn điều khiển đúng đầu, cuối tile.
- Tròn là giữ, thoi là dự phòng, vuông là loại.

```{=latex}
\src{Khảo sát theo họ giải thuật, gồm softmax số nguyên, trực tuyến, FPGA, bảng tra và phép chia. Kết luận áp dụng riêng cho OS-G và bộ trọng số này.}
```

<!--
```text
Phụ lục tái lập, chỉ có trong nguồn Markdown

Thư mục chạy là src/tinyllm/quantize với .venv của dự án, bộ tham số
results/numerical/shared_smooth/artifact_fold và dữ liệu selection.
Chỉ dùng tập chọn và đầu vào tổng hợp cố định. Không chấm tập kiểm tra cuối.
Giữ bảng chuẩn results/nonlinear/fasteval/baseline_v1.1.json khi chạy.
Mã SHA-256 bên dưới ứng với tệp gốc ở commit 21de3be. Các lệnh tái lập
và import bên dưới dùng bố cục gói ptq hiện tại.

168898cc6fb59442910a7f2bb4fd6e85b0e0f7ea3311372beff01f86190a6770  ptq_fast_eval.py
9c58bcb05a63345986322761a7152e3c2425d06a17524f4af5bb5eb83eecfe21  ptq_fast_runtime.py
119090d22e2976cfd5054fc25dbd595d24530245cd35d3c492f439432aedc42b  ptq_selection.py
452747989308972ec774c0da6d0d5a4417fe1f2ea49c63e9c16efcb21c28c2c4  config.json
d6b4c4884b75237d6895c24466e718e71e7930d60d6bc903748ade555a0fa1f4  coefficients.safetensors
c8d7aaafa1016db51c3e197142aaa6c3b1f7f4fd85a0dfaa9c2cd316c013407f  weights.safetensors

Các lệnh dưới đây tách mã vào thư mục tạm. Mỗi kết quả nằm trong một tệp JSON.
e8 dùng I · E8, directp dùng D · P12, direct dùng D · E8.
I · P12 lấy từ numerical_contract.md §14.4.
Hai biến thể e8, directp hoàn tất giao thức full. Với direct, bước PPL
hoàn tất 64 cửa sổ (4 cửa sổ dùng lại từ quick4) rồi tiến trình bị
dừng khi chấm PIQA. Không ghi nhận điểm PIQA hay coi lượt full đó
là hoàn tất. Bước KV chạy độc lập qua Evaluator.cache trên cả 8 ca
với 2 độ dài mỗi ca. PPL sau 448 token đã vượt ngưỡng.
Các lệnh bên dưới cho phép chạy lại từng phép đo. Lệnh full nếu chạy
đến hết sẽ chấm thêm PIQA. Chỉ so mã logits giữa hai cách chạy của
cùng biến thể. Các phương án E8 không bảo toàn mã đầu ra v1.1.
```

```bash
D=$(mktemp -d)
export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$D:$PWD"
for f in variants.py check_arith.py check_variant.py perm.py rotate.cpp; do
    awk -v name="$f" '$0=="FILE "name {active=1;next} active&&/^```$/{exit} active&&!/^```/{print}' ../docs/notes/attention_softmax_rope.md > "$D/$f"
done
.venv/bin/python "$D/check_arith.py"
.venv/bin/python "$D/perm.py"
.venv/bin/python "$D/check_variant.py"
g++ -std=c++17 -O3 -march=native "$D/rotate.cpp" -o "$D/rotate"
"$D/rotate" < "$D/angle.txt"
for variant in e8 directp; do
    .venv/bin/python -u -m ptq.evaluation.fast --variant variants:$variant --mode full --threads 4 --out "$D/$variant.json"
done
```

```bash
run_combined() {
    nice -n 15 .venv/bin/python -u -m ptq.evaluation.fast --variant variants:direct --variant-key D8-R17 --threads 2 "$@"
}
.venv/bin/python - <<'PYTHON'
from pathlib import Path
import os
import torch
import ptq.evaluation.fast as ev
import variants
ev.configure_runtime()
torch.set_num_threads(2)
run = ev.Evaluator(variants.direct(ev.ARTIFACT), threads=2)
v = run.cache(list(range(8)))
ev.write_json(Path(os.environ['PYTHONPATH'].split(os.pathsep)[0]) / 'kv.json', v)
print(v['regimes'], v['all_codes_equal'], v['all_prefix_preserved'])
PYTHON
run_combined --mode quick4 --out "$D/quick.json"
run_combined --mode full --reuse "$D/quick.json" --out "$D/direct.json"
```

FILE variants.py
```python
from ptq.contract.fast_runtime import FastContractRuntime
import torch
class Stream(FastContractRuntime):
    direct=False
    defer=True
    def _softmax(self, scores, allowed, prefix):
        if prefix not in self._exp_tables:
            d=torch.arange(256).view(1,1,1,-1).expand(1,9,1,-1)
            if self.direct:
                scale=torch.tensor(self.config['formats'][prefix+'.score']['scale'],dtype=torch.float64).view(9,1)
                table=(255*torch.exp(-scale*torch.arange(256))).round()
            else:
                j=self._apply(d,prefix+'.score_to_index',axis=1,clamp=(0,31))
                table=self._lut('softmax.exp_lut')[j].view(9,256)
            assert not torch.any(table[:,128:])
            self._exp_tables[prefix]=table
        top=scores.masked_fill(~allowed,-128).amax(-1,keepdim=True)
        delta=(top-scores).clamp_min_(0)
        e=self._exp_tables[prefix][torch.arange(9).view(1,-1,1,1),delta].masked_fill_(~allowed,0)
        s=e.sum(-1,keepdim=True)
        assert s.min()>=255 and s.max()<=130560
        if not self.defer:
            return (4095*e/s).round()
        power=torch.pow(2.,torch.floor(torch.log2(s))+5)
        r=(4095*power/s).round()
        assert r.max()<131072
        self.gain=r/power
        return e
    def _apply(self, value, coefficient, **kwargs):
        if self.defer and coefficient.endswith('.pv_to_context'):
            value=(value*self.gain).round()
        return super()._apply(value,coefficient,**kwargs)
class Direct(Stream):
    direct=True
class DirectP(Direct):
    defer=False
def e8(p):return Stream.from_config(p)
def direct(p):return Direct.from_config(p)
def directp(p):return DirectP.from_config(p)
```

FILE check_arith.py
```python
from pathlib import Path
import json
import numpy as np
from safetensors.numpy import load_file

folder = Path("results/numerical/shared_smooth/artifact_fold")
c = load_file(folder / "coefficients.safetensors")
formats = json.loads((folder / "config.json").read_text())["formats"]
def coeff(name):
    return c[name].astype(np.int64)
def stack(name):
    return np.stack([coeff(f"model.layers.{i}.self_attn.{name}") for i in range(30)])

# Sinh bảng, kiểm tra với bộ hệ số v1.1
pos = np.arange(512)
angle = pos[:, None] * 100000. ** (-np.arange(32) / 32)
F = np.stack([np.cos(angle), np.sin(angle)])
ref = np.stack([coeff("rope.cos"), coeff("rope.sin")])
assert np.array_equal(np.rint(F * 32767), ref)
H = np.rint(131068 * F[:, pos//16*16]).astype(np.int64)
B = np.clip(np.rint(131072 * F[:, pos%16]), -131072, 131071).astype(np.int64)
z = np.stack([H[0]*B[0]-H[1]*B[1], H[1]*B[0]+H[0]*B[1]])
floor = z >> 19
assert np.array_equal(floor + ((floor ^ ref) & 1), ref)
print("H/B", abs(z/2**19-32767*F).max(), np.count_nonzero(np.rint(z/2**19)-ref))
np.savetxt(Path(__file__).with_name("angle.txt"),
           np.concatenate((ref,H,B),axis=0).reshape(6,-1).T,fmt="%d")

# Đối chứng góc gần nhất và truy hồi S16
grid = np.rint(angle / (np.pi/8192)) * (np.pi/8192)
dds = np.rint(32767 * np.stack([np.cos(grid), np.sin(grid)]))
t = ref.copy()
for i in range(1,512):
    a,b = t[:,i-1]
    x,y = ref[:,1]
    t[:,i] = np.rint(np.stack([a*x-b*y,b*x+a*y]) / 32767)
for data in dds,t:
    print("angle errors",abs(data-ref).max(),np.count_nonzero(data-ref))
n = np.arange(2*128*32767+1)
h = n>>15
assert np.array_equal(h+(((n & 32767)+h)>=16384), (n+16383)//32767)

# Duyệt 270 đầu và mọi khoảng cách của hai mã S8
d = np.arange(256)
scale = np.array([formats[f"model.layers.{i}.self_attn.score"]["scale"] for i in range(30)])
true = 255*np.exp(-scale[...,None]*d)
num = stack("score_to_index.M")[...,None]*d
shift = stack("score_to_index.shift")[...,None]
index = np.rint(num/2.**shift).clip(0,31).astype(int)
for table in (coeff("softmax.exp_lut")[index],np.rint(true)):
    print("E",np.nonzero(table)[2].max(),abs(table-true).max())
    assert np.all(table[...,128:]==0)

# 17 bước dịch–trừ, đối chiếu trực tiếp với số hữu tỉ
s = np.arange(255,130561,dtype=np.int64)
k = np.array([int(x).bit_length()+4 for x in s])
N = 4095<<k
rem = N>>17
q = np.zeros_like(s)
for bit in reversed(range(17)):
    rem = (rem<<1) | ((N>>bit)&1)
    ge = rem>=s
    q = 2*q+ge
    rem -= s*ge
assert np.array_equal(q*s+rem,N) and ((rem>=0)&(rem<s)).all()
r = q + ((2*rem>s) | ((2*rem==s)&((q&1)==1)))
assert np.array_equal(r,np.rint(N/s))
print("R",r.min(),r.max(),abs(r*s/N-1).max(),np.rint(128*s*r/2.**k).max())
```

FILE check_variant.py
```python
import torch
from variants import Stream,Direct,DirectP
from ptq.evaluation.fast import ARTIFACT
from ptq.contract.integer import round_divide
from ptq.contract.runtime import ContractRuntime
torch.set_num_threads(1)
s=torch.arange(255,130561)
k=torch.tensor([int(v).bit_length()+4 for v in s.tolist()])
r=round_divide(4095<<k,s)
power=torch.pow(2.,torch.floor(torch.log2(s.double()))+5)
assert torch.equal(power,(1<<k).double())
assert torch.equal((4095*power/s).round(),r)
print("R matched",len(s))
count=0
for model in [Stream,DirectP,Direct]:
    a=model.from_config(ARTIFACT)
    for layer in range(30):
        key=f'model.layers.{layer}.self_attn'
        vals=torch.arange(256).view(1,1,1,-1)
        data=(127-vals).repeat(1,9,1,2)
        data=torch.cat([data,-data-1,torch.full_like(data,-128),torch.full_like(data,127)],dim=-2)
        lengths=[512,511,65,1]
        mask=torch.arange(512).view(1,1,1,-1)<torch.tensor(lengths).view(1,1,-1,1)
        z=a._softmax(data,mask,key)
        if a.direct:
            scale=torch.tensor(a.config['formats'][key+'.score']['scale'],dtype=torch.float64).view(1,9,1,1)
            E=(255*torch.exp(scale*(data-data.masked_fill(~mask,-129).amax(-1,keepdim=True)))).round().long().masked_fill(~mask,0)
        else:
            E=ContractRuntime._softmax(a,data,mask,key)
            assert torch.equal(E,round_divide(z.long()*4095,z.sum(-1,keepdim=True).long()))
            E=z.long()
        S=E.sum(-1,keepdim=True)
        if a.defer:
            assert torch.equal(z.long(),E)
            V=(torch.arange(512*64).reshape(512,64)*2371+17)%256-128
            A=E@V
            ref=round_divide(A*r[S-255],1<<k[S-255])
            answer=a._apply(A.double(),key+'.pv_to_context',axis=1,clamp=(-2048,2047))
            expected=ContractRuntime._apply(a,ref,key+'.pv_to_context',axis=1,clamp=(-2048,2047))
            assert torch.equal(expected,answer)
        else:assert torch.equal(z.long(),round_divide(E*4095,S))
        count+=36
    print(model.__name__,'total rows',count)
    del a
```

FILE perm.py
```python
import numpy as np
from safetensors.numpy import load_file
d='results/numerical/shared_smooth/artifact_fold/'
w=load_file(d+'weights.safetensors')
c=load_file(d+'coefficients.safetensors')
pc=np.arange(64)
perm=pc//2+32*(pc%2)
inv=np.argsort(perm)
tot=0
p=np.array([0,1,2,3,8,9,62,63,64,65,70,71,127,128,255,448,510,511])
X=(p[:,None]*1171+np.arange(576)[None,:]*131+17)%4096-2048
def round_even(a,s):
 q=a>>s
 r=a-(q<<s)
 return q+((2*r>(1<<s))|((2*r==(1<<s))&((q&1)==1)))
for layer in range(30):
 pre=f'model.layers.{layer}.self_attn.'
 for kind,H,post in (('q',9,'q_rope_to_qk'),('k',3,'k_rope_to_cache')):
  name=pre+kind+'_proj.'
  W=w[name+'weight'].reshape(H,64,576).astype('int64')
  M=c[name+'output.M'].reshape(H,64).astype('int64')
  S=c[name+'output.shift'].reshape(H,64).astype('int64')
  J=c[pre+post+'.M'].astype('int64')[None,:,None]
  F=c[pre+post+'.shift'].astype('int64')[None,:,None]
  C=c['rope.cos'][p].astype('int64')[:,None,:]
  B=c['rope.sin'][p].astype('int64')[:,None,:]
  v=np.rint(np.einsum('ik,hjk->ihj',X,W)*M/2.**S).clip(-128,127)
  a,b=np.split(v,2,axis=-1)
  ref=np.rint(np.rint(np.concatenate((a*C-b*B,b*C+a*B),-1)/32767)*J/2.**F).clip(-128,127)
  for arr in W,S,M:
   assert np.array_equal(arr[:,perm][:,inv],arr)
  packed=np.einsum('ik,hjk->ihj',X,W[:,perm])
  y=round_even(packed*M[:,perm],S[:,perm]).clip(-128,127)
  assert np.array_equal(v,y[:,:,inv])
  a,b=y[:,:,::2],y[:,:,1::2]
  n=np.stack((a*C-b*B,b*C+a*B),axis=-1).reshape(y.shape)
  x=np.abs(n)
  hi=x>>15
  res=(x&32767)+hi
  r=np.sign(n)*(hi+(res>=16384))
  calc=round_even(r*J,F).clip(-128,127)
  assert np.array_equal(ref,calc[:,:,inv])
  tot+=ref.size
print('Q/K exact',tot,'at each boundary')
```

FILE rotate.cpp
```cpp
#include <cmath>
#include <iomanip>
#include <iostream>
#include <algorithm>
#include <cstdint>
#include <cassert>
using namespace std;
static inline int restored(int64_t z,int ref){
 int f=z>>19;
 return f+((f^ref)&1);
}
static inline int rot(int n){
 int v=abs(n);
 int h=v>>15;
 int m=h+(((v&32767)+h)>=16384);
 return n<0?-m:m;
}
int main(){
 for(int x=0;x<=2*128*32767;++x)
   assert(rot(x)==(x+16383)/32767 && rot(-x)==-rot(x));
 int e=0;
 int C,S,Hc,Hs,Bc,Bs;
 int tables=0,err=0,peak=0;
 while(cin>>C>>S>>Hc>>Hs>>Bc>>Bs){
  int cr=restored(int64_t(Hc)*Bc-int64_t(Hs)*Bs,C), sr=restored(int64_t(Hs)*Bc+int64_t(Hc)*Bs,S);
  if(cr!=C||sr!=S)++err;
  ++tables;
  for(int a=-128;a<128;++a) for(int b=-128;b<128;++b){
   int r0=rot(a*cr-b*sr),r1=rot(a*sr+b*cr);
   int n0=C*a-S*b, n1=S*a+C*b;
   e+=(abs(r0*32767-n0)>16383 || abs(r1*32767-n1)>16383);
   peak=max(peak,max(abs(r0),abs(r1)));
  }
 }
 cout<<"angle pairs = "<<tables<<", total input pairs = "<<uint64_t(tables)*65536<<" table errors "<<err<<" mismatches "<<e<<" max output "<<peak<<"\n";
 assert(tables==16384 && !err && !e);
}
```

-->
