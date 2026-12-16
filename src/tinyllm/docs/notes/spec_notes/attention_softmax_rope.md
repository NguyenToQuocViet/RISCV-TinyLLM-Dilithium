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
\newcommand{\attnpage}{\clearpage}
\setlength{\intextsep}{7pt}
\setlength{\parskip}{4pt}
\renewcommand{\figurename}{Hình}
\captionsetup{font=small,labelfont={bf,color=hcmutdark},skip=5pt}
\makeatletter
\renewcommand\section{\@startsection{section}{1}{0pt}{-9pt}{4pt}{\large\bfseries\color{hcmutdark}}}
\def\ps@tn{%
\def\@oddhead{\footnotesize\color{hcmutdark}\textbf{TinyLLM}\quad / \quad SmolLM2-135M\hfil\color{neutralgray}Đoạn 2 \quad · \quad Attention}%
\def\@oddfoot{\footnotesize\color{neutralgray}Đề xuất vi kiến trúc \quad / \quad VCU118\hfil\color{hcmutdark}\thepage\quad / \quad 17}%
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

- **RoPE** quay Q/K ngay khi xả. Đổi bảng 10,75 KiB sang nội suy 4,67 KiB, vẫn đúng từng mã.
- **Softmax** giữ bảng mũ v1.1 (I), nhân mã mũ 8 bit (E8) với V rồi chuẩn hóa.
- I · E8 giảm $1/3$ lưu lượng RAM điểm so với P12. SOLE lai L6 đạt ngưỡng nhưng cần thêm bộ đệm.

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
\src{Điểm mới ở trang 4, 8–9 và 13–14. Chưa đo trên FPGA. Xem \texttt{docs/design/compute\_core/}, bản nháp §3.2, §4.8–4.9, §6.7, §7.2 và \texttt{numerical\_contract.md} §8.3. S là có dấu, U là không dấu, A12 là kích hoạt có dấu 12 bit.}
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
  \node[mem,minimum width=27mm,minimum height=10mm] (sr) at (.45,-4) {Tính pha\\4 nhịp};
  \node[blk,minimum width=33mm,minimum height=10mm] (ang) at (4,-4) {Tra và nội suy\\11 nhịp};
  \node[blk,minimum width=33mm,minimum height=10mm] (num) at (7.8,-4) {Quay và chia\\9 nhịp};
  \node[hot,minimum width=35mm,minimum height=10mm] (round) at (11.6,-4) {Đổi thang, gói\\7 nhịp};
  \connect{sr/ang,ang/num,num/round}
  \node[kpi] at (6.3,-5.1) {Trễ mục tiêu\quad $17+31=48$ chu kỳ $\le64$};
\end{tikzpicture}
\caption{Một cặp cột mỗi 18 chu kỳ đáp ứng đúng 32 cặp trong 576 chu kỳ của tile Linear.}
\end{figure}
```

- Cột chẵn giữ 9 mã S8, trả chỗ khi rời đường ống. Cột lẻ cùng nhãn kích hoạt quay.
- Đóng hai kết quả S8 vào mỗi ô 16 bit của `PP_OUT`. Một mục ra, hai lần ghi theo chiều.
- Giữ chỗ trước khi nhận. Khi đổi phép, chờ phần đuôi nếu đầu ra có thể trùng nhịp.

```{=latex}
\src{§3.1.3, §3.1.5, §4.7.3, §6.4–6.8 cần nhận diện định dạng mới. Lịch minh họa có 31 nhịp trễ từ lúc phát việc, chưa đo sau tổng hợp. Giữ cột chẵn qua mọi chu kỳ chờ. Mặt nạ của hai cột cần giống nhau.}
\attnpage
```

# Phương án dự phòng H/B · tách vị trí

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

# RoPE mới · nội suy trên một phần tư chu kỳ

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[blk,minimum width=70mm,minimum height=12mm] (freq) at (36,0) {$\omega_j=100000^{-j/32}$\\$W_j=\RN(2^{28}\omega_j/(2\pi))$ · U26};
  \node[strong,minimum width=78mm,minimum height=12mm] (mul) at (122,0) {$u=pW_j\bmod 2^{28}$\\Sin lấy $u$, cos lấy $u+2^{26}$ modulo $2^{28}$};
  \draw[arr] (freq)--(mul);
  \barline{-13}{Tách pha}
  \foreach \x/\w/\l/\t in {11/20/27/Dấu,35/23/26/Gương,71/46/{25:18}/{$i=0\ldots255$},128/64/{17:0}/{$f$ · U18}}{
    \node[mem,minimum width=\w mm] at (\x,-24) {\l};
    \node[lab] at (\x,-32) {\t};}
  \node[mem,minimum height=15mm,minimum width=71mm] (tab) at (37,-46) {Hai cổng đọc · $257\times18$ bit\\$T_i=\RN(131068\sin(i\pi/512))$};
  \node[blk,minimum height=15mm,minimum width=80mm] (idx) at (121,-46) {Cặp địa chỉ $(a,b)$\\$(i,i+1)$ hoặc $(256-i,255-i)$};
  \draw[arr] (idx)--(tab);
  \node[strong,minimum width=77mm,minimum height=13mm] (z) at (40,-67) {$Z=\pm(2^{18}T_a+f(T_b-T_a))$\\$g=\lfloor Z/2^{20}\rfloor$};
  \node[hot,minimum width=74mm,minimum height=13mm] (restore) at (124,-67) {Bit thấp đích $b_0$ ở $32p+j$\\$y=g+((g\bmod 2)\ \mathrm{XOR}\ b_0)$};
  \draw[arr] (tab)--(z);
  \draw[arr] (z)--(restore);
  \node[lab] at (81,-81) {Đo trên 32.768 hệ số · lệch trước sửa 3.015 mã khi RNE · sau sửa 0};
\end{tikzpicture}
\caption{Dùng cùng bảng cho sin và cos, đọc hai mẫu kề mỗi nhịp, hiệu chỉnh bằng hai bit mỗi cặp.}
\end{figure}
```

- Từ [nội suy CMSIS](https://raw.githubusercontent.com/ARM-software/CMSIS-DSP/main/Source/FastMathFunctions/arm_sin_q31.c), chọn riêng độ rộng và bit sửa cho TinyLLM. Dấu âm khi bit 27 bật.
- Sai số cực đại đo được trước lấy sàn là 0,31963 mã. Đích thuộc $\{g,g+1\}$.
- Tổng $32\times26+257\times18+16384\times2=38226$ bit. Nạp cùng mô tả mô hình, dùng chung 30 lớp.

# Ba tích thay bốn tích cho một cặp

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet]
  \node[blk,minimum width=43mm] (t) at (81,0) {$t=(a+b)C$};
  \node[blk,minimum width=43mm] (q) at (23,0) {$v=b(C+S)$};
  \node[blk,minimum width=43mm] (r) at (139,0) {$w=a(S-C)$};
  \node[hot,minimum width=60mm] (p) at (45,-16) {$n_0=t-v=aC-bS$};
  \node[hot,minimum width=60mm] (u) at (117,-16) {$n_1=t+w=bC+aS$};
  \connect{t/p,t/u,q/p,r/u}

  \foreach \x/\t in {16/{Phát},52/{DSP 1},84/{DSP 2},116/{DSP 3},147/{DSP 4}}{\node[kpi] at (\x,-30){\t};}
  \foreach \y/\l/\a/\b/\c/\d in {-40/Chẵn/{$pW$ · 0}/{$S$ · 8}/{$v$ · 16}/{$r_0M$ · 24},-50/Lẻ/{$t$ · 15}/{$C$ · 7}/{$w$ · 17}/{$r_1M$ · 25}}{
    \foreach \x/\s in {16/\l,52/\a,84/\b,116/\c,147/\d}{\node[blk,minimum width=29mm] at (\x,\y){\s};}}
  \node[lab] at (81,-60) {Nhịp tương đối cho một cặp · cặp sau lệch 2 nhịp · mục tiêu gói xong ở nhịp 31};
\end{tikzpicture}
\caption{Nhân pha và tính t dùng chung một DSP ở hai nhịp khác nhau trong đường ống.}
\end{figure}
```

- Giữ S9 cho $a+b$, S17 cho $C\pm S$, S26 trước thu về S24. Khớp mọi tử ở trang 5.
- [AMD PG104](https://docs.amd.com/r/en-US/pg104-cmpy/Three-Real-Multiplier-Solution) cảnh báo tăng logic và giảm tần số. Dự phòng 5 DSP nếu chia sẻ trượt 300 MHz.

```{=latex}
\src{Dùng lại bit sửa ở trang 3. Lấy $a=x_j$, $b=x_{j+32}$. Bảng T cần hai cổng đọc. $f$ mở rộng lên S19, hiệu hai mẫu vừa S11. Dùng H/B nếu nội suy không đạt thời gian.}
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
- Dùng ba tích như trang 4. Với H/B dự phòng, giữ cấu hình cũ 5 DSP.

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
\src{Nguồn I từ \texttt{ptq/contract/fast\_runtime.py} hàm \texttt{\_softmax} và \paper{2511.21513}{IntAttention}. D dựa trên tra trực tiếp như \href{https://github.com/google/XNNPACK/blob/master/src/operators/softmax-nc.c}{XNNPACK}, dùng thang từng đầu của TinyLLM.}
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

# SOLE · E2Softmax trên hàng điểm S8

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.96]
  \barline{0}{Một đầu, mỗi nhóm tối đa 32 key hợp lệ}
  \node[blk,minimum width=48mm,minimum height=14mm] (x) at (25,-15) {Điểm nhóm $i$\\$\ell_i=\max_{j\in i} x_j$};
  \node[strong,minimum width=51mm,minimum height=14mm] (m) at (81,-15) {Cực đại tiền tố\\$m_i=\max(m_{i-1},\ell_i)$};
  \node[mem,minimum width=47mm,minimum height=14mm] (hist) at (138,-15) {Lưu $m_i$ · S8\\$M=m_{\rm cuối}$};
  \connect{x/m,m/hist}
  \node[blk,minimum width=49mm,minimum height=13mm] (y) at (25,-37) {Mã mũ U4\\$y_j=K(m_i-x_j)$};
  \node[blk,minimum width=51mm,minimum height=13mm] (b) at (81,-37) {Dịch tổng cũ\\$b_i=K(m_i-m_{i-1})$};
  \node[mem,minimum width=47mm,minimum height=13mm] (c) at (138,-37) {Sửa khi đọc\\$c_i=K(M-m_i)$};
  \connect{x/y,m/b,hist/c}
  \node[blk,minimum width=104mm,minimum height=13mm] (s) at (53,-57) {Tổng trực tuyến U25, 15 bit lẻ\\$S_i=(S_{i-1}\gg b_i)+\sum_{j\in i}(32768\gg y_j)$};
  \node[hot,minimum width=47mm,minimum height=13mm] (z) at (138,-57) {Đọc mã, cộng U5\\$z_j=y_j+c_i$};
  \draw[arr] (y.south)--(25,-50.5);
  \draw[arr] (b.south)--(81,-50.5);
  \draw[arrm] (c)--(z);
  \node[strong,minimum width=159mm,minimum height=13mm] (p) at (81,-78) {E2 · ALDivision trong đường gốc, rồi ghép với PV\\$S_{\rm cuối}/32768=2^k(1+s),\quad P_8=\RN(255\,2^{-z_j-k}[\;0{,}818-0{,}25[s\ge0{,}5]\;])$};
  \draw[arr] (s.south)--(53,-71.5);
  \draw[arr] (z.south)--(138,-71.5);
  \node[kpi] at (81,-93) {$K(d)=\min(15,\RN(23\,\Delta_h d/16))$ \quad $\Delta_h$ là thang điểm của đầu $h$};
\end{tikzpicture}
\caption{Sửa tổng mỗi lần tăng max và sửa mã theo max cuối có thể cho kết quả khác nhau.}
\end{figure}
```

- [SOLE](https://arxiv.org/abs/2510.17189) §III.B, thuật toán 1 dùng cực đại tiền tố. Áp dụng theo nhóm 32 như hình 4 và §V.
- Nhóm đầu lấy $m_1=\ell_1$, $S_0=b_1=0$. Bỏ key bị che trước chia nhóm, kể cả khi ghép PIQA.
- Giả định tổng 15 bit lẻ, dịch cắt, U5 sau cộng và $P_{12}=\RN(4095P_8/255)$ trước PV.

# Vì sao thử lại với U17 sau EV?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.96]
  \barline{0}{Ví dụ lớp 0, đầu 0 · $\Delta_h=0{,}07537758$}
  \foreach \x/\v in {16/{Nhóm},45/{$x_j$},76/{$b_i$},108/{$S_i/2^{15}$},143/{$z_j$ cuối}}{\node[kpi] at (\x,-10){\v};}
  \foreach \y/\i/\x/\s/\z in {-20/1/0/32/1,-30/2/3/64/0,-40/3/6/96/0}{
    \foreach \u/\v in {16/\i,45/\x,76/0,108/\s,143/\z}{\node[blk,minimum width=27mm] at (\u,\y){\v};}}
  \node[hot,minimum width=158mm] at (81,-53) {$K(3)=0,\ K(6)=1$ \qquad $\sum_j 2^{-z_j}=16+32+32=80\ne96$};
\end{tikzpicture}
\caption{Mỗi nhóm có 32 điểm bằng nhau nên mọi mã cục bộ đều bằng 0.}
\end{figure}
```

- **L4** giữ $z$, giải mã $E=\RN(255\cdot2^{-z})$. Cộng lại $S=\sum E$ trong EV để khớp tử và mẫu.
- **L6** lấy $K=\min(63,\RN(8\cdot23\Delta_h d/16))$. Khi $z<63$, $E=\RN(255\cdot2^{-z/8})$. Còn lại cho 0.
- Cả hai dùng $R$ U17 ở trang 7, bỏ tổng trực tuyến $S_i$ và đầu ra P8.

```{=latex}
\src{Với 512 điểm bằng nhau, giả định P8 cho $\RN(255\times0{,}818/512)=0$ mọi key. Đã dùng (8) và (13) để giải thích hướng dịch trong hình 4. Đây là mô hình số học, chưa đối chiếu RTL tác giả.}
\attnpage
```

# 4 bit có thực sự giảm bộ nhớ?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.86]
  \barline{0}{Hai vùng luân phiên, 9 đầu, $L=512$}
  \foreach \x/\s in {18/{Dữ liệu},55/{Mã · KiB},91/{Max · B},122/{Đợi · B},149/{BRAM36}}{\node[kpi] at (\x,-10) {\s};}
  \foreach \y/\s/\codes/\mx/\fifo/\br/\style in {-21/{I · E8}/9/0/0/2/hot,-33/{E2, L4}/{4{,}5}/288/288/1/mem,-45/L6/{6{,}75}/288/288/{1{,}5}/mem}{
    \foreach \x/\w/\n in {18/34/\s,55/34/\codes,91/32/\mx,122/24/\fifo,149/25/\br}{\node[\style,minimum width=\w mm] at (\x,\y) {\n};}}
  \barline{-57}{Trao đổi nội bộ mỗi token, mỗi lớp}
  \foreach \y/\s/\w/\n in {-69/I/72/9,-81/L4/36/{4{,}5},-93/L6/54/{6{,}75}}{
    \node[kpi] at (6,\y){\s};
    \node[blk,minimum width=37mm] at (37,\y){Mã \n{} KiB};
    \node[mem,minimum width=39mm] at (79,\y){\ifnum\w=72 0\else Đợi 9 KiB\fi};
    \node[mem,minimum width=28mm] at (115,\y){\ifnum\w=72 0\else 288 B\fi};
    \node[hot,minimum width=29mm] at (146,\y){\ifnum\w=72 9\else\ifnum\w=36 13,78\else 16,03\fi\fi{} KiB};}
\end{tikzpicture}
\caption{Tính một lần ghi và một lần đọc cho từng mã, từng cực đại nhóm và từng điểm chờ.}
\end{figure}
```

- Mỗi nhóm giữ $32\times9$ điểm S8 tới khi biết $m_i$. Mỗi token lưu $16\times9$ cực đại S8.
- L4 dùng $1024\times36$. L6 thêm $1024\times18$. Mỗi RAM cần một cổng đọc và một cổng ghi.
- Chưa tính max hiện hành, bảng và FIFO cấp EV. Giữ nguyên số lần đọc V.

# Lịch trên OS-G và giá của hiệu chỉnh

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.86]
  \foreach \x/\t in {38/0,66/32,94/64,122/96,150/128}{\node[lab] at (\x,0){\t};}
  \foreach \y/\s in {-10/{Xả QK},-22/{Mã hóa},-34/{Đọc mã}}{\node[ttl] at (0,\y){\s};}
  \foreach \i in {0,1,2}{
    \node[mem,minimum width=28mm] at (52+28*\i,-10) {Nhóm \i};
    \node[blk,minimum width=28mm] at (80+28*\i,-22) {$y_{\i}$};}
  \node[hot,minimum width=28mm] at (136,-34){$z_0$};
  \node[lab] at (64,-34){$M$ chốt ở nhịp 96};
  \barline{-46}{L4 và L6 · một key mỗi nhịp}
  \boxrow{mem}{a}{18}{-60}{FIFO S8\\32 từ, 1R + 1W}
  \boxrow{blk}{b}{60}{-60}{9 bảng $K_h$\\hiệu điểm}
  \boxrow{mem}{c}{102}{-60}{9 mã $y$\\1R + 1W}
  \boxrow{strong}{e}{144}{-60}{Cộng $c_i$\\9 bộ giải mã}
  \connect{a/b,b/c,c/e}
  \node[mem,minimum width=62mm] (d) at (86,-78) {1 đọc lịch sử / 32 nhịp};
  \node[blk,minimum width=40mm] (corr) at (140,-78) {$c_i$ · 9 đầu};
  \connect{d/corr,corr/e}
\end{tikzpicture}
\caption{Hàng 96 key có thể đọc nhóm đầu khi đang mã hóa nhóm cuối nếu các cổng độc lập.}
\end{figure}
```

- Bỏ qua trễ đường ống. E2 chờ tổng thêm khoảng 32 nhịp ở hàng dài.
- E2 cần $9\times256$ ô tra. L4/L6 chỉ cần $9\times128$ ô. L6 thêm 576 byte giải mã.
- E2 thêm 9 tổng U25 và mạch dịch. L4/L6 dùng lại 18 DSP như I · E8.

```{=latex}
\src{Chỉ tính nội bộ. FIFO đọc trước ghi đè. Lịch sử max cần 1R + 1W. Tách cổng sửa mã hoặc tránh trùng bằng lịch. Khi $d\ge128$, L4 và L6 đều giải mã ra 0 trên cả 270 đầu. Không giả định DSP rảnh khi xả QK.}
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
\caption{Giảm một phần ba lưu lượng RAM điểm, tương ứng 13,13 ms nếu phải quét tuần tự.}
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
  \foreach \y/\name/\ram/\mul/\rate/\sty in {-21/RoPE đầy đủ/16 BRAM36/3 DSP/{1 cặp/2 nhịp}/blk,-33/RoPE H và B/{2{,}5 BRAM36}/5 DSP/{1 cặp/2 nhịp}/blk,-45/RoPE nội suy/{1{,}5 BRAM36}/4 DSP/{1 cặp/2 nhịp}/hot,-57/Điểm QK/2 BRAM36/0 DSP/{9 điểm/nhịp}/mem,-69/Bảng mũ/{9.216 bit}/0 DSP/{9 mã/nhịp}/mem,-81/Chuẩn hóa EV/288 B FIFO/{0 hoặc 9 DSP}/{9 mã/nhịp}/hot}{
    \node[\sty,minimum width=45mm] at (24,\y) {\name};
    \node[blk,minimum width=37mm] at (68,\y) {\ram};
    \node[blk,minimum width=36mm] at (108,\y) {\mul};
    \node[blk,minimum width=32mm] at (145,\y) {\rate};}
\end{tikzpicture}
\caption{Nội suy và phép quay ba tích dự kiến bớt một BRAM36 và một DSP so với H/B.}
\end{figure}
```

- Bảng T dùng một BRAM18 hai cổng, bit sửa dùng một BRAM36. W cần thêm 832 bit.
- Tổng 96,5/720 BRAM36 với I · E8. Bảng mũ, W và FIFO nhỏ dùng RAM phân tán.
- Cần đo cả logic chia và dây nối. E10 vừa bộ nhân 27 bit, E12 cần 29 bit.

```{=latex}
\src{Giả định §0.3, §3.6 và §6.2. Kích thước khối theo \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Block-RAM-Library-Primitives}{AMD UG573} và \href{https://docs.amd.com/api/khub/documents/pTysoma4TYgNH95BrY1Sbw/content}{UG579}. Với mũ U$b$, $|A|\le 128\times512(2^b-1)$. E10 cần 146 ô/đầu, E12 cần 172 với bảng D, chưa chấm trên tập chọn.}
\attnpage
```

# Đối chứng đã đo trên SmolLM2-135M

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
\src{Từ \texttt{src/tinyllm/quantize/}, chạy \texttt{ptq.evaluation.fast} với \texttt{artifact\_fold}, PyTorch 2.6 CPU. D · E8 đã đo đủ 64 cửa sổ và 16 ca KV riêng. PIQA bị dừng giữa chừng, không tính điểm. Mã tái lập ở cuối nguồn Markdown.}
\attnpage
```

# Kết quả mới · cùng bộ tham số SmolLM2-135M

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.85]
  \node[ttl] at (0,0) {Đo trên tập chọn};
  \node[lab] at (106,0) {Cùng 32.704 token đích · PPL thấp tốt hơn};
  \foreach \x/\s in {16/{Cấu hình},50/{PPL 64},81/{PIQA /919},113/{KV 32},146/{KV 448}}{\node[kpi] at (\x,-11) {\s};}
  \newcommand{\resline}[7]{\node[#7,minimum width=31mm] at (16,#1) {#2};\foreach \x/\n in {50/{#3},81/{#4},113/{#5},146/{#6}}{\node[#7,minimum width=30mm] at (\x,#1) {\n};}}
  \resline{-22}{Ngưỡng}{$\le23{,}7034$}{$\ge605$}{$\le28{,}0099$}{$\le12{,}6204$}{ghost}
  \resline{-34}{I · P12}{23,3917}{605}{27,3758}{12,6102}{blk}
  \resline{-46}{I · E8}{23,4751}{612}{27,2111}{12,5873}{hot}
  \resline{-58}{E2}{\textcolor{accentred}{24,7395}}{—}{—}{—}{blk}
  \resline{-70}{L4}{23,6432}{613}{27,6274}{\textcolor{accentred}{12,8571}}{blk}
  \resline{-82}{L6}{23,5013}{619}{27,7260}{12,6068}{mem}
  \node[lab] at (81,-93) {E2 theo SOLE · L4, L6 là đề xuất lai · dấu gạch ngang là chưa chấm};
\end{tikzpicture}
\caption{L6 đạt ngưỡng, tăng ròng 14 câu PIQA so với I · P12, nhưng PPL tăng ở cả ba phép đo.}
\end{figure}
```

- E2 kém I · P12 ở cả 64 cửa sổ. Dừng theo tiêu chí PPL của v1.1.
- L4 vượt ngưỡng KV 448. Đo KV và PIQA riêng do lượt chấm chung bị dừng.
- L4, L6 khớp mã và tiền tố cả 16 ca KV. PIQA của L6 thêm 33, mất 19.

# Lợi ích nào đáng đổi phần cứng?

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.90]
  \barline{0}{So với I · E8}
  \foreach \x/\t in {22/{Đại lượng},70/{I · E8},108/{L6},145/{Chênh lệch}}{\node[kpi] at (\x,-10){\t};}
  \foreach \y/\t/\a/\b/\v in {-21/{PIQA · câu}/{612}/{619}/{+7},-33/{Dư KV 448}/{0,0332}/{0,0136}/{−0,0196},-45/{BRAM lưu mã}/{2}/{1,5}/{−0,5},-57/{KiB nội bộ}/{9}/{16,03}/{+7,03}}{
    \node[blk,minimum width=47mm] at (24,\y){\t};
    \node[hot,minimum width=34mm] at (70,\y){\a};
    \node[mem,minimum width=34mm] at (108,\y){\b};
    \node[blk,minimum width=33mm] at (145,\y){\v};}
  \node[lab] at (81,-68) {Hai hàng trên đo bằng phần mềm · hai hàng dưới ước tính với FIFO ở trang 9};
  \node[strong,minimum width=158mm] at (81,-80) {Giữ I · E8 cho OS-G \qquad L6 dự phòng khi ưu tiên PIQA};
\end{tikzpicture}
\caption{L6 giảm nửa BRAM lưu mã nhưng cần thêm bộ đệm chờ, lịch sử max và bảng giải mã.}
\end{figure}
```

- Ưu tiên ít truy cập và ít tranh cổng. Chưa kết luận ý nghĩa thống kê của PIQA.
- RoPE chọn nội suy và quay ba tích để giảm bộ nhớ. Chờ kiểm chứng tần số.
- 2.268 hàng tổng hợp khớp mô hình độc lập, kể cả mặt nạ không liền nhau.

```{=latex}
\src{Hai mốc lấy từ trang 12. Chấm mới bằng \texttt{ptq.evaluation.fast}, PyTorch 2.6 CPU, 4 luồng, cùng \texttt{artifact\_fold}. Chưa chấm tập cuối. Xem mã và giả định ở cuối Markdown.}
\attnpage
```


# Bổ sung · mã log và chuẩn hóa

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.685]
  \colheads{Điểm mới}
  \cand{1}{\paper{2111.13824}{FQ-ViT}}{Log xác suất}{Vẫn cần tổng trước}{\poor}
  \cand{2}{\paper{2212.08254}{RepQ-ViT}}{Log $\sqrt2$ cho P}{Thêm đổi thang}{\fair}
  \cand{3}{\paper{2407.12951}{AdaLog}}{Học cơ số}{Cần hiệu chỉnh lại}{\fair}
  \cand{4}{\href{https://doi.org/10.3390/mi17010084}{Kang}}{Dùng lại LUT}{Tranh cổng mũ}{\fair}
  \cand{5}{\paper{2505.14201}{FLASH-D}}{Sigmoid hồi tiếp}{Phụ thuộc key trước}{\poor}
  \cand{6}{\paper{2511.00295}{H-FA}}{Nhân V miền log}{Đổi PE số nguyên}{\poor}
\end{tikzpicture}
\caption{Ba cách đầu mã hóa xác suất đã chuẩn hóa, trong khi L4 và L6 lưu log trước khi biết tổng.}
\end{figure}
```

- Kang dùng lại bảng mũ cho phép chia. Phải tránh tranh cổng với đường EV.

# Bổ sung · mạch Softmax và đầu ra QKV

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.685]
  \colheads{Phần cứng}
  \cand{1}{\href{https://pmc.ncbi.nlm.nih.gov/articles/PMC8319144/}{Pseudo-softmax}}{Thay $e$ bằng 2}{Đổi nhiệt độ}{\poor}
  \cand{2}{\paper{2311.13290}{Hyft}}{Đổi định dạng}{Thêm mạch FP}{\poor}
  \cand{3}{\href{https://github.com/Yuxin-Yu/QuadPipe}{QuadPipe}}{4 kết quả FP32}{Cần 9 mỗi nhịp}{\poor}
  \cand{4}{\paper{2607.01798}{BRAM-free}}{Nội suy 16 đoạn}{Thêm chín nội suy}{\poor}
  \cand{5}{\href{https://github.com/aws-neuron/nki-library/blob/main/src/nkilib_src/nkilib/core/qkv/qkv.py}{AWS NKI}}{Gộp chiếu, quay}{Bỏ ghi Q/K thô}{\good}
  \cand{6}{\href{https://docs.flashinfer.ai/generated/flashinfer.rope.rope_quantize_fp8_append_paged_kv_cache.html}{FlashInfer}}{Quay, nén, ghi}{Ghi thẳng KV}{\good}
\end{tikzpicture}
\caption{Giữ vị trí quay của hai triển khai cuối cùng với KV8 và ba bank hiện có.}
\end{figure}
```

- Bảng I vốn dùng RAM phân tán. Hai BRAM lưu điểm vẫn cần thiết.

# Bổ sung · hoán vị và nén K

```{=latex}
\onefig
\begin{tikzpicture}[nb,sheet,yscale=.685]
  \colheads{Đường Q/K}
  \cand{1}{\href{https://github.com/huggingface/transformers/blob/main/src/transformers/models/llama/convert_llama_weights_to_hf.py}{Transformers}}{Đảo cặp lúc nạp}{Kiểm hướng $\pi$}{\good}
  \cand{2}{\paper{2608.13365}{RoPE-aligned}}{Quay từng cặp}{Đổi mã Q/K}{\poor}
  \cand{3}{\paper{2505.20839}{FireQ}}{Thang trước, sau}{Đổi hệ số KV8}{\fair}
  \cand{4}{\href{https://doi.org/10.1109/LCA.2025.3535470}{RoPIM}}{Quay trong bank}{URAM thiếu MAC}{\poor}
  \cand{5}{\paper{2506.18879}{CommVQ}}{Mã giao hoán}{Huấn luyện từ điển}{\poor}
  \cand{6}{\paper{2611.26857}{CarrierKV}}{Tách sóng mang}{Bù từng điểm QK}{\fair}
\end{tikzpicture}
\caption{Giữ phép đổi thứ tự ở máy chủ và tránh tính lại thành phần vị trí khi đọc từng key.}
\end{figure}
```

- CarrierKV cần bù chín điểm mỗi nhịp tại đây. Chỉ cân nhắc nếu giảm KV xuống dưới 8 bit.
- Tròn là giữ, thoi là dự phòng, vuông là loại. Chưa chấm 18 phương án này.

```{=latex}
\src{Trang 15–17 giữ khảo sát cũ. Không chấm lại phương án đã loại. Chỉ lấy ý tưởng phù hợp từ mã nguồn triển khai.}
\attnpage
```


# Đối chiếu cũ · vị trí đặt phép quay

```{=latex}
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

- Chuẩn hóa trực tuyến chính xác trên số thực. Làm tròn E8 làm hỏng tính chất này (trang 7).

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
  \cand{4}{\paper{2510.17189}{SOLE} §III.B}{Chỉ ALDivision}{Hệ số thô}{\poor}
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
\src{Phạm vi mới đến 12/12/2026. Tìm theo log-int, online softmax, attention accelerator, DDS, complex multiply, RoPE fusion và KV. Lần theo trích dẫn từ SOLE tới Kang, RoFormer tới CommVQ. Chi tiết trong Markdown.}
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

```text
Bổ sung kiểm chứng SOLE và RoPE, 12/12/2026

Mốc tài liệu là fe64c15. So khớp mục 1 và 4 của nonlinear_survey.md
(tên cũ nonlinear_codesign/survey.md), danh sách trích dẫn và các bảng
của ghi chú trước. Chỉ bổ sung kỹ thuật chưa được so sánh ở đó, cùng
E2Softmax theo yêu cầu. Các lệnh cũ ở trên là hướng dẫn lịch sử để
tái lập đối chứng. Không chạy lại ứng viên cũ trong lượt bổ sung.

Tra cứu theo họ giải thuật trên arXiv, các trang tạp chí, kho mã và
tài liệu IP. Từ khóa gồm Log-Int-Softmax, post-softmax quantization,
logarithmic attention, online normalization, sigmoid recurrence,
FPGA attention accelerator, softmax exponent, rotary/positional
embedding, sincos DDS interpolation, three real multiplier,
QKV fusion, sliced/interleaved rotary, paged KV và RoPE-aware cache.
Theo nhánh tham chiếu ở SOLE (thuật toán 1, hình 4, tài liệu 27 và 29)
và bài Kang mục liên quan có dẫn SOLE [18]. Nhánh RoFormer dẫn tới
CommVQ §3.2, rồi so với đường lưu KV của CarrierKV và FlashInfer.
Đây là khảo sát theo kỹ thuật có thể ánh xạ lên OS-G, không khẳng
định đã bao phủ mọi ấn phẩm. URL từng hàng nằm trong hình ở trang 14.
Đã dùng tiêu đề, tóm tắt hoặc tài liệu triển khai để sàng lọc. Chỉ số
đo của nhóm tác giả trên ViT, BERT hay tiến trình ASIC khác không
được dùng làm kết quả SmolLM2 hoặc dự báo tài nguyên FPGA.

Đối chiếu bài SOLE lưu ở docs/papers với arXiv 2510.17189.
Hình 4 vẽ dịch trái và đường trừ. Bản dựng lấy hệ số 23/16 ở (8)
và số mũ âm của tổng k+z ở (13) làm chuẩn. Mỗi nhóm gồm tối đa
32 key hợp lệ theo thứ tự nhân quả, không ghép các đầu. Cực đại
lưu là max tiền tố tính đến hết nhóm đó, không chỉ max riêng nhóm.
Lựa chọn nhóm hóa này dùng cấu hình 32 phần tử ở §V và công thức
cập nhật của thuật toán 1. Không thể suy đủ chi tiết RTL từ bài.
Tính bảng K_h cho mỗi thang điểm bằng FP64 ở máy chủ. Làm tròn một
lần sau nhân cả thang và 23/16, không cắt riêng từng số hạng dịch.
Cắt dịch trên tổng không âm Q15. Giữ 25 bit kể cả 512 × 32768.
Dùng U5 cho z của E2 và L4, U7 cho L6. P8 làm tròn theo thang 255,
giải mã về 4095 trước khi nhân V. Không thay AILayerNorm cho
RMSNorm. Không tách ALDivision thành ứng viên độc lập. So E2 với
L4 thay cả mẫu số, vị trí chuẩn hóa và làm tròn nên không quy hết
sai lệch cho một khối. L6 thay cả bước log lẫn quy tắc xóa đuôi.

Chi phí trang 9 tính riêng cho cách ghép có FIFO S8. Một cặp ghi/đọc
của bộ đệm vòng 32 × 72 là 9 KiB mỗi hàng 512 key. Cần bảo toàn từ
cũ ở địa chỉ trùng, ví dụ lấy trước một từ vào thanh ghi. Đầu vào
dừng thì giữ chỉ số. Mỗi từ lịch sử chứa 9 cực đại, 16 từ mỗi token.
Một hàng đọc 16 và ghi 16 từ, cộng 288 byte. Không giả định tổ chức
này tiết kiệm điện hơn RAM lưu điểm. Nếu giữ 32 từ trong thanh ghi,
vẫn phải tính hoạt động chuyển mạch và fanout. Với L < 32, chỉ bắt
đầu giải mã sau khi chốt max cuối và có mã đầu. L4/L6 đọc nhóm i
song song với ghi nhóm i+1. Không tranh cổng dữ liệu khi xả QK và
đọc EV trên hai vùng khác nhau. Nếu không kịp ghi hoặc đọc, điều
khiển phải đợi. E2 cần thêm tích lũy nhóm, dịch tổng tại biên và
mạch chuẩn hóa ra P8 cho cả 9 đầu mỗi nhịp. Dùng bảng nhỏ cho ánh
xạ P8 về P12 hoặc dịch cộng và làm tròn làm tăng chi phí. Bảng K_h
có thể thay phép nhân theo đầu. Với L4 và L6, mỗi đầu cần một lần
tra y mỗi nhịp, một lần tra c mỗi nhóm và một lần giải mã E mỗi
nhịp. Trường hợp trùng pha cần nhân bản bảng K hoặc cổng thứ hai.
Khi d >= 128, L6 luôn có K=63. L4 luôn có K>=9 nên E làm tròn về
0. Do đó có thể rút bảng K của hai bản lai xuống 128 ô mỗi đầu.
E2 cần đủ miền vì mẫu số cộng ở độ chính xác 15 bit lẻ.
Không tính các bảng này hai lần nếu chúng thay thế bảng I.
Chi phí lưu một bản K cho L4 là 4608 bit, cho L6 là 6912 bit,
so với 9216 bit của bảng I. L6 cần thêm 4608 bit giải mã.
Nhân bản cổng K sẽ cộng thêm 6912 bit. Coi số mã giải bằng 0
khi d >= 128, không thay K bằng 0. Với L4 có thể dùng K = 15,
với L6 dùng K = 63. Thử bằng đoạn mã kiểm bảng bên dưới.

Hình trang 4 dùng pha modulo một vòng, gập góc bằng hai bit cao,
hiệu chỉnh với bit đích của cùng (p,j), bảo toàn hai bước làm tròn
cũ. Không đổi W_Q hay W_K theo giá trị, chỉ đổi thứ tự đóng gói.
Nếu đổi bảng góc tham chiếu phải kiểm lại toàn bộ. Số DSP là lịch
phát giả định có đường ống. Khâu tra tần số W_j dùng ROM phân tán.
T đọc hai từ kề bằng hai cổng mỗi chu kỳ. Bit sửa lấy một cặp mỗi
hai nhịp. Các phép cộng, trễ căn làn, chọn chế độ và đổi dấu phải
tổng hợp riêng. Tại DSP 1, W_j dương vừa S27 và vị trí vừa S10.
DSP 2 nhân độ dốc S11 với phần lẻ mở rộng S19. Sau dịch tổng và
đổi dấu, lấy sàn trên số có dấu. DSP 3 nhận một tích mỗi chu kỳ.
Bộ đổi thang DSP 4 có thể dùng riêng, chưa ghi nhận tiết kiệm thêm
khi dùng chung với hậu xử lý vì nguy cơ tranh cổng. Không suy tốc
độ hoặc công suất từ số DSP. Chưa tổng hợp, đặt tuyến hay đo điện.

Phiên bản đo mới. Ba tệp tham số có mã băm trùng phần trên.
ab30d04372ab8448ff49cd6c14567864b5b508d6659f71e5d76b3cce8b36bbbf  ptq/evaluation/fast.py
4256975e9d3d21f7806c1a68e43e0b6f2485d479b46b37ed40efd8d70595d44d  ptq/evaluation/selection.py
ebcc9f9f0459fa6dfbd42b6290e1b6a4ecf4c3dbcf6448c9ef3871e527f55e3f  ptq/contract/fast_runtime.py
12c706626b23b68e701d84d2be25892ff0936e666eda68dac8e2729cdb4d541c  data/wikitext_selection.json
a6ca85925d5d5ea94e2a84b1f860d6ddcdb7c7e52dd61274d29637f0ff791b1e  data/piqa_selection.json
3ece292474cba9b1fdd8a078c9d62a6c856d45cd693c5b43f2f2d5e8b7a1e8a7  data/cache_cases.json
b0e48ec51614ab188a373014254cf312d86c5cf88b6668c9c905886202c2dee8  results/nonlinear/fasteval/baseline_v1.1.json
a7b373e570ac24c7e1500f48bd01312b2ef58f3da0dd120cd96fd1722c7cecc9  identity.digest của mô-đun sole

Giải thích thêm bảng ứng viên ở trang 14, theo đúng thứ tự các hình.
Liên kết gốc nằm ở từng hàng. Lý do chọn chỉ áp dụng cho cấu hình này.

- FQ-ViT tiết kiệm bit sau chuẩn hóa. Ở đây E được cấp thẳng vào
  mảng nên không có RAM P để nén. RepQ-ViT đổi cơ số và tái tham số
  hóa P. Chỉ có lợi nếu giao diện buộc phải lưu P. AdaLog tối ưu
  cơ số theo phân bố, có thể thử khi có ngân sách hiệu chỉnh trên
  train. Không dùng selection để học cơ số.
- Kang đưa phép chia về miền log rồi dùng lại bảng mũ. Tại OS-G
  chín cổng đang phát E trong EV. Chia sẻ bằng lịch phải chứng minh
  không làm ngắt chuỗi. FLASH-D cần chuỗi phụ thuộc sigmoid và log
  qua từng key, khó đạt một key mỗi nhịp cùng hàng nếu không trải
  rộng hoặc xen nhiều hàng. H-FA thay số học tích với V bằng miền
  log. Không thể áp nguyên chi phí của họ cho PE nhân số nguyên.
- Pseudo-softmax dùng trực tiếp cơ số hai làm đổi độ sắc phân bố
  nếu không bù thang. Hyft đổi định dạng trung gian, cần chuyển
  đổi với số thực. QuadPipe có bốn kết quả FP32 mỗi nhịp trong
  cấu hình công bố. Duy trì chín đầu sẽ cần tăng độ song song.
  Bộ 16 đoạn tránh BRAM nhưng thêm logic từng làn để thay bảng
  cố định dùng RAM phân tán. Chưa tổng hợp để biết diện tích thực.
- NKI QKV cho thấy có thể nối phép chiếu và quay. FlashInfer kết
  hợp RoPE với lượng tử và nối KV. Dùng ý tưởng đặt phép ở biên
  ghi, không lấy FP8, bộ nhớ phân trang hay cách chia luồng GPU.
  Transformers có chiều đổi từ xen kẽ về hai nửa. Đóng gói ở đây
  đi theo chiều ngược lại. Phải hoán vị cả M,s và khôi phục
  chiều ở ghi Q/K để không đổi bố trí đã chốt.
- Quay theo cặp giao hoán với RoPE trên số thực không bảo đảm
  đổi cơ sở trước làm tròn vẫn bảo toàn mã. FireQ gợi ý đổi thang
  cả trước và sau quay nếu muốn hạ bit trong tương lai. RoPIM cần
  tính toán trong bank, không có trong URAM thường. CommVQ cần
  từ điển đã học và giải mã trên đường đọc. CarrierKV chuyển
  một phần vị trí thành hạng bù ở điểm QK. Chỉ nên trả chi phí đó
  khi có lợi ích băng thông thật sự từ KV dưới 8 bit.

Lệnh chạy mới từ src/tinyllm/quantize, đầu vào cố định, không seed
hay timeout tùy chỉnh. PyTorch 2.6.0+cpu, PIQA packed, batch 4.
Các lệnh kiểm số học, quick4 và quick16 đều trả 0. Chỉ dùng lại
kết quả hoàn tất có cùng identity. Bỏ mọi bước chưa chấm xong khi
tiến trình dừng (143). Với full, mã thoát 0 chưa đủ để nói đạt.
E2 trả 0, rejected_ppl. L6 trả 0, complete, pass_v1_1=true.
L4 hoàn tất PPL 64 trong lượt full trước khi bị dừng ở PIQA (143).
Bảng dùng đúng 64 cửa sổ đã ghi ra, không dùng điểm PIQA một phần.
Kiểm KV bằng Evaluator.cache và PIQA bằng Evaluator.piqa của cùng
mô-đun, cùng số luồng, đúng chỉ mục, không dùng lại tệp dang dở.
Kiểm KV độc lập trả 0, khớp logits và giữ tiền tố cả 16 ca.
PPL 448 là 12,8571273475, vượt 12,6204101668. Không gắn nhãn
complete cho lượt chấm chung. PIQA độc lập trả 0, đủ 919 câu.
```

```bash
D=$(mktemp -d)
export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$D:$PWD"
for f in sole.py check_sole.py phase.py gauss.cpp check_kv.py check_piqa.py; do
    awk -v name="$f" '$0=="FILE "name {active=1;next} active&&/^```$/{exit} active&&!/^```/{print}' ../docs/notes/attention_softmax_rope.md > "$D/$f"
done
.venv/bin/python "$D/check_sole.py"
.venv/bin/python - <<'PYTHON'
import json
fm=json.load(open('results/numerical/shared_smooth/artifact_fold/config.json'))['formats']
step=[x for l in range(30) for x in fm[f'model.layers.{l}.self_attn.score']['scale']]
for f,t in [(1,15),(1,9),(8,63)]:
    print(f,t,max(i for d in step for i in range(256) if round(i*d*23/16*f)<t))
PYTHON
.venv/bin/python "$D/phase.py"
g++ -O3 -std=c++17 "$D/gauss.cpp" -o "$D/g"
"$D/g" < "$D/trig.txt"
for v in e2 l4 l6; do
    .venv/bin/python -u -m ptq.evaluation.fast --variant "sole:$v" --variant-key "sole32-$v-v1" --mode quick4 --threads 4 --out "$D/$v.quick4.json"
done
.venv/bin/python -u -m ptq.evaluation.fast --variant sole:l4 --variant-key sole32-l4-v1 --mode quick16 --threads 4 --out "$D/l4.quick16.json" --reuse "$D/l4.quick4.json"
for v in e2 l6 l4; do
    prev=quick4
    if [ "$v" = l4 ]; then prev=quick16; fi
    .venv/bin/python -u -m ptq.evaluation.fast --variant "sole:$v" --variant-key "sole32-$v-v1" --mode full --threads 4 --out "$D/$v.full.json" --reuse "$D/$v.$prev.json" --stop-on-fail
done
.venv/bin/python -u "$D/check_kv.py"
.venv/bin/python -u "$D/check_piqa.py"
```


FILE sole.py
```python
from ptq.contract.fast_runtime import FastContractRuntime
import torch
import torch.nn.functional as F

class LogSoftmax(FastContractRuntime):
    frac=0
    original=False
    def _softmax(self,scores,allowed,prefix):
        b,h,r,n=scores.shape
        if self._packed_allowed is not None:
            # Compact valid keys in causal order before defining slices of 32.
            addr=(allowed.long().cumsum(-1)-1).clamp_min(0).expand_as(scores)
            x=torch.full_like(scores,-128)
            x.scatter_reduce_(-1,addr,scores.masked_fill(~allowed,-128),'amax')
            mask=torch.arange(n)<allowed.sum(-1,keepdim=True)
        else:
            x,mask=scores,allowed
        pad=(-n)%32
        a=F.pad(x.masked_fill(~mask,-128),(0,pad),value=-128).reshape(b,h,r,-1,32)
        valid=F.pad(mask,(0,pad)).reshape(b,1,r,-1,32)
        m=a.amax(-1).cummax(-1).values
        if prefix not in self._exp_tables:
            step=torch.tensor(self.config['formats'][prefix+'.score']['scale'],dtype=torch.double)
            k=(step[:,None]*torch.arange(256)*(23/16)*(1<<self.frac)).round()
            self._exp_tables[prefix]=k.long().clamp_max_(15 if self.frac==0 else 63)
        table=self._exp_tables[prefix]
        j=torch.arange(h).reshape(1,h,1,1)
        y=table[j.unsqueeze(-1),m.unsqueeze(-1)-a]
        c=table[j,m[...,-1:]-m]
        z=y+c.unsqueeze(-1)
        if self.original:
            add=(32768>>y).masked_fill_(~valid,0).sum(-1)
            change=table[j,m[...,1:]-m[...,:-1]]
            s=add[...,0]
            for i in range(1,m.shape[-1]):
                s=(s>>change[...,i-1])+add[...,i]
            # s is the integer numerator of the Q15 sum. Compare the bit after its leading one.
            t=torch.floor(torch.log2(s.double())).long()
            num=torch.where(2*s>=3*(1<<t),568,818)
            den=1000<<((t-15)[...,None,None]+z)
            p=(255*num[...,None,None]/den.double()).round()
            w=(4095*p/255).round()
        else:
            dec=(255*torch.exp2(-torch.arange(128,dtype=torch.double)/(1<<self.frac))).round()
            if self.frac: dec[63:]=0
            w=dec[z]
        w=w.masked_fill_(~valid,0).flatten(-2)[...,:n]
        if self._packed_allowed is not None:
            w=w.gather(-1,addr).masked_fill_(~allowed,0)
        if not self.original:
            s=w.sum(-1,keepdim=True)
            assert s.min()>=255 and s.max()<=130560
            power=torch.exp2(torch.floor(torch.log2(s))+5)
            self.gain=(4095*power/s).round()/power
        return w
    def _apply(self,value,coefficient,**kwargs):
        if not self.original and coefficient.endswith('.pv_to_context'):
            value=(value*self.gain).round()
        return super()._apply(value,coefficient,**kwargs)

class E2(LogSoftmax):
    original=True
class Fine(LogSoftmax):
    frac=3
def e2(p): return E2.from_config(p)
def l4(p): return LogSoftmax.from_config(p)
def l6(p): return Fine.from_config(p)
```

FILE check_sole.py
```python
import torch, math
from ptq.evaluation.fast import ARTIFACT
from sole import E2,Fine,LogSoftmax
torch.set_num_threads(1)
def rn(n,d):
    q,r=divmod(n,d)
    return q+int(2*r>d or (2*r==d and q%2))
def oracle(x,scale,cls):
    frac=cls.frac
    def enc(d):
        return min(63 if frac else 15,round(d*scale*23*(2**frac)/16))
    local=-128
    sm=0
    stores=[]
    for i in range(0,len(x),32):
        row=x[i:i+32]
        old=local
        local=max(old,max(row))
        sm//=2**enc(local-old)
        for a in row:
            y=enc(local-a)
            sm+=2**(15-y)
            stores.append((local,y))
    z=[y+enc(local-m) for m,y in stores]
    if cls.original:
        e=sm.bit_length()-1
        num=818 if sm<(3<<(e-1)) else 568
        return [rn(4095*rn(255*num,1000*2**(e-15+a)),255) for a in z],None
    w=[0 if frac and a>=63 else round(255*2**(-a/2**frac)) for a in z]
    k=sum(w).bit_length()+4
    return w,rn(4095<<k,sum(w))/2**k
lens=[1,2,31,32,33,63,64,65,127,255,448,511,512,512]
i=torch.arange(512)
x=torch.stack([((i*37+j*121)%256-128) for j in range(len(lens))])
x[3].fill_(-128)
x[-1].fill_(127)
x[-2,32:64]=127
x[4,:32]=-128
x[4,32]=127
x=x[None,None].expand(1,9,-1,-1)
mask=(i<torch.tensor(lens)[:,None])[None,None]
tree=mask.clone()
tree[...,2:7]=False
for cls in (E2,LogSoftmax,Fine):
    obj=cls.from_config(ARTIFACT)
    count=0
    for packed,valid in ((False,mask),(True,tree)):
        obj._packed_allowed=valid if packed else None
        for idx in (0,15,29):
            key=f'model.layers.{idx}.self_attn'
            out=obj._softmax(x,valid,key)
            assert not out.masked_select(~valid).any()
            for h,step in enumerate(obj.config['formats'][key+'.score']['scale']):
                for j,v in enumerate(valid[0,0]):
                    w,gain=oracle(x[0,h,j,v].tolist(),step,cls)
                    assert out[0,h,j,v].tolist()==w
                    if gain is not None: assert gain==obj.gain[0,h,j,0]
                    count+=1
    print(cls.__name__,count,'rows OK')
    del obj
```

FILE phase.py
```python
import numpy as np
from safetensors.numpy import load_file
a=load_file('results/numerical/shared_smooth/artifact_fold/coefficients.safetensors')
R=np.stack([a['rope.cos'],a['rope.sin']]).astype(np.int64)
p=np.arange(512)[:,None]
w=100000.**(-np.arange(32)/32)
Y=32767*np.stack([np.cos(p*w),np.sin(p*w)])
assert np.array_equal(np.rint(Y),R)
T=np.rint(131068*np.sin(np.arange(257)*np.pi/512)).astype(np.int64)
W=np.rint((1<<28)*w/(2*np.pi)).astype(np.int64)
u=(p*W)%(1<<28)
phase=np.stack([(u+(1<<26))%(1<<28),u])
neg=phase>>27
rev=(phase>>26)&1
i=(phase>>18)&255
f=phase&262143
j=np.where(rev,256-i,i)
d=T[j+1-2*rev]-T[j]
Z=(1-2*neg)*((T[j]<<18)+f*d)
lo=Z>>20
fix=lo+((lo^R)&1)
print('phase',W.max(),abs(d).max(),abs(Z).max(),abs(Z/2**20-Y).max(),
      (np.rint(Z/2**20)!=R).sum(),(fix!=R).sum())
assert np.array_equal(fix,R)
# Gauss applied first to the original angle tables and then to the rotations
H=np.rint(4*Y[:,(p//16*16).ravel()]).astype(np.int64)
B=np.rint((131072/32767)*Y[:,(p%16).ravel()]).clip(-131072,131071).astype(np.int64)
def three(a,b,c,s):
    t=(a+b)*c
    return np.stack([t-b*(c+s),t+a*(s-c)])
Z3=three(H[0],H[1],B[0],B[1])
assert np.array_equal(Z3,np.stack([H[0]*B[0]-H[1]*B[1],H[1]*B[0]+H[0]*B[1]]))
print('Gauss H/B intermediates',abs(H.sum(0)).max(),abs(B.sum(0)).max(),abs(B[1]-B[0]).max())
np.savetxt(__file__.replace('phase.py','trig.txt'),np.concatenate([R,fix]).reshape(4,-1).T,fmt='%d')
```

FILE gauss.cpp
```cpp
#include <cassert>
#include <iostream>
#include <cstdint>
int main(){
 int C,S,c,s;
 int64_t total=0,bad=0;
 while(std::cin>>C>>S>>c>>s)
  for(int a=-128;a<128;++a) for(int b=-128;b<128;++b) {
   const int t=(a+b)*c;
   bad+=(t-b*(c+s)!=a*C-b*S || t+a*(s-c)!=b*C+a*S);
   ++total;
  }
 std::cout<<total<<" pairs, mismatches "<<bad<<"\n";
 assert(total==1073741824 && bad==0);
}
```

FILE check_kv.py
```python
from pathlib import Path
import torch,sole
from ptq.evaluation import fast
fast.configure_runtime()
torch.set_num_threads(4)
ev=fast.Evaluator(sole.l4(fast.ARTIFACT),threads=4)
v=ev.cache(list(range(8)))
fast.write_json(Path(sole.__file__).with_name('l4.cache.json'),v)
print(v['regimes'], v['all_codes_equal'],v['all_prefix_preserved'])
```

FILE check_piqa.py
```python
from pathlib import Path
import torch,sole
from ptq.evaluation import fast
fast.configure_runtime()
torch.set_num_threads(4)
ev=fast.Evaluator(sole.l4(fast.ARTIFACT),threads=4)
v=ev.piqa(list(range(919)))
fast.write_json(Path(sole.__file__).with_name('l4.piqa.json'),v)
print(v['questions'],v['correct'],v['packed_check'])
```

-->
