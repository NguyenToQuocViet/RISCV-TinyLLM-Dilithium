---
title: "RMSNorm và SiLU trên mảng OS-G"
date: "TinyLLM · Đề xuất cho đoạn 3 và 4 · 13/12/2026"
---

```{=latex}
\newcommand{\ppr}[2]{\href{https://arxiv.org/pdf/#1}{#2}}
\newcommand{\src}[1]{\par\smallskip{\footnotesize\color{neutralgray}#1\par}}
\newcommand{\RN}{\operatorname{RNE}}
\newcommand{\sat}{\operatorname{sat}}
\newcommand{\figstart}{\begin{figure}[H]\centering}
\newcommand{\joinb}[1]{\foreach \a/\b in {#1}{\draw[arr] (\a)--(\b);}}
\newcommand{\bx}[5]{\node[#1,minimum width=34mm,minimum height=12mm] (#2) at (#3,#4) {#5};}
\newcommand{\lane}[2]{\draw[hcmutblue!28] (0,#1)--(162,#1);\node[ttl,fill=white] at (1,#1) {#2};}
\newcommand{\rh}[5]{\fill[hcmutblue!11,rounded corners=2pt] (0,{#1-5}) rectangle (162,{#1+5});
\foreach \x/\v in {21/{#2},63/{#3},105/{#4},145/{#5}}{\node[kpi] at (\x,#1) {\v};}}
\newcommand{\rr}[5]{\draw[hcmutblue!23] (0,{#1-5.4})--(162,{#1-5.4});
\node[align=center] at (21,#1) {#2};\node[align=center] at (63,#1) {#3};
\node[align=center] at (105,#1) {#4};\node[align=center] at (145,#1) {#5};}
\newcommand{\markrow}[1]{\fill[accentamber!18] (0,{#1-5}) rectangle (162,{#1+5});}
\newcommand{\pill}[5]{\node[#1, minimum height=7mm,minimum width=#4mm, inner sep=1pt] at (#2,#3) {#5};}
\newcommand{\pagecut}{\clearpage}
\tikzset{sheet/.style={x=1mm,y=1mm},mathbox/.style={blk,minimum height=11mm}}
\setlength{\intextsep}{6pt}
\setlength{\parskip}{4pt}
\renewcommand{\figurename}{Hình}
\captionsetup{font=small,labelfont={bf,color=hcmutdark},skip=5pt}
\makeatletter
\renewcommand\section{\@startsection{section}{1}{0pt}{-9pt}{4pt}{\large\bfseries\color{hcmutdark}}}
\def\ps@note{%
\def\@oddhead{\footnotesize\color{hcmutdark}\textbf{TinyLLM}\quad / \quad SmolLM2-135M\hfil\color{neutralgray}Đoạn 3 + 4 \quad · \quad RMSNorm \& SiLU}%
\def\@oddfoot{\footnotesize\color{neutralgray}Đề xuất vi kiến trúc \quad / \quad VCU118\hfil\color{hcmutdark}\thepage\quad / \quad 12}%
\let\@evenhead\@oddhead\let\@evenfoot\@oddfoot}
\makeatother
\pagestyle{note}\thispagestyle{note}\vspace{-5mm}
```

# Ý chính

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Cộng nhánh tắt (residual) và chuẩn bị hệ số của token}
\bx{strong}{o}{18}{-14}{OS-G $9\times64$\\O hoặc down}
\bx{blk}{r}{60}{-14}{Cộng residual\\làm tròn, chặn}
\bx{mem}{x}{102}{-14}{Mã $x_i$\\lưu tại chỗ}
\bx{hot}{q}{144}{-14}{$Q=\sum x_i^2$\\đủ 576 mã}
\bx{hot}{u}{144}{-34}{Nghịch căn\\một lần/token}
\bx{blk}{a}{102}{-34}{Áp RMSNorm\\và smoothing}
\bx{mem}{aa}{60}{-34}{A12 dùng lại\\từ lần hai}
\bx{strong}{mm}{18}{-34}{Cùng mảng\\Q/K/V hoặc FFN}
\joinb{o/r,r/x,x/q,q/u,u/a,x/a,a/aa,aa/mm}
\draw[arra] (a.south)--++(0,-5) -| (mm.south);
\node[wd] at (60,-45){cấp thẳng lần đầu};
\draw[arrm] (x.north)--++(0,3) -| (r.north);
\node[wd] at (81,-5){mã cũ};
\lane{-55}{Mạng truyền thẳng (FFN) dùng lại cùng mảng}
\bx{strong}{g}{18}{-70}{gate S12}
\bx{blk}{s}{60}{-70}{Tra bảng SiLU\\4.096 mã S12}
\bx{mem}{b}{102}{-70}{Giữ 64 cột\\tối đa 864 B}
\bx{strong}{w}{144}{-70}{up S12}
\bx{hot}{p}{102}{-88}{Nhân hai nhánh\\đổi thang}
\bx{mem}{z}{60}{-88}{Tích A12\\trên chip}
\bx{strong}{d}{18}{-88}{down\\về residual}
\joinb{g/s,s/b,b/p,p/z,z/d}
\draw[arr] (w) |- (p);
\end{tikzpicture}
\caption{Giữ vector đến khi đủ 576 mã và giữ SiLU đến khi có up tương ứng.}
\end{figure}
```

- **RMSNorm** cộng bình phương khi xả. Nội suy đều 192 đoạn, nhân gamma ở lần cấp đầu.
- **SiLU** tra 4.096 mã/lớp sinh từ hàm thực. Giải nén trước gate, nhân khi up xả.
- **FFN** giữ S12, ghép sáu mã mỗi từ. Đề xuất đổi số học tại §§6.2 và 9.

# Cấu hình dùng để so sánh

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.85mm]
\rh{0}{Lượt $T$ token}{Chế độ Linear}{Mỗi cột xả}{Khối hoặc vòng}
\rr{-11}{1 · kể cả decode}{Tách 3 nhóm}{3 mã}{3 tile/vòng}
\rr{-22}{2, 3 · prefill}{Tách 3 nhóm}{$3T$ mã}{3 tile/vòng}
\rr{-33}{4 đến 512}{Chung trọng số}{Tối đa 9 token}{$C=\lceil T/9\rceil$ khối}
\end{tikzpicture}
\caption{Một tile gồm 64 kênh ra. LM head luôn tách nhóm và chỉ lấy token cuối.}
\end{figure}
\src{Mốc v1.2 trên nhánh làm việc, \texttt{w8a12kv8\_smoothquant\_shared\_fold\_d\_e8}. Softmax D·E8 đã chốt. Ba nhóm theo nháp §4.1. Đây là đề xuất cho phần 3 và 4 của quá trình thiết kế, chưa sửa đặc tả.}
\pagecut
```
# Cộng trước, bình phương mã đã bão hòa

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Một trong 9 làn · S có dấu, U không dấu}
\bx{mem}{x}{18}{-14}{Residual cũ\\S8 hoặc S16}
\bx{strong}{y}{18}{-34}{O hoặc down\\sau chặn S16}
\bx{blk}{a}{60}{-14}{$a=R(LM_L,s_L)$\\S43}
\bx{blk}{b}{60}{-34}{$b=R(YM_Y,s_Y)$\\S43}
\bx{blk}{s}{102}{-24}{$a+b$\\S44}
\bx{hot}{r}{144}{-24}{$R(a+b,20)$\\chặn S16}
\joinb{x/a,y/b,s/r}
\draw[arr] (a.east)--(s.west); \draw[arr] (b.east)--(s.west);
\bx{mem}{z}{144}{-45}{Ghi $x$\\đúng một lần}
\bx{blk}{sqr}{102}{-45}{$x^2$ · U31\\$\le 2^{30}$}
\bx{blk}{acc}{60}{-53}{64 bình phương\\U37}
\bx{mem}{saved}{18}{-53}{Tổng theo token\\U40}
\draw[arrm] (r)--(z);
\draw[arra] (r.south)--++(0,-3) -| (sqr.north);
\draw[arr] (sqr.west)--(acc.east);\draw[arrm] (acc)--(saved);
\node[lab] at (81,-66) {$R(n,s)=\RN(n/2^s)$ \quad $M_L,M_Y$ U16 \quad $-11\le s_L,s_Y\le6$ \quad $|a|,|b|<2^{42}$};
\end{tikzpicture}
\caption{Bình phương chính mã sẽ ghi vào bộ nhớ sau khi đổi thang và cộng.}
\end{figure}
```

- $R$ làm tròn gần nhất, đúng nửa chọn chẵn. Dịch âm là dịch trái chính xác. Không cuộn số.
- Hai nhánh giữ 20 bit lẻ. Không được cộng hai mã thô hoặc bình phương trước khi chặn.
- Đổi từng hàng embedding về S8. Bình phương khi ghi, mở rộng dấu khi cộng.

# Khi nào có đủ 576 phần tử?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Chung · cố định khối token $i$ trong hình}
\foreach \j in {0,...,8}{
\node[peon,minimum width=16mm,minimum height=8mm] at (9+18*\j,-12) {$j=\j$};
\node[lab] at (9+18*\j,-21) {\the\numexpr64*(\j+1)\relax};}
\draw[arra] (9,-27)--(153,-27) node[midway,wd] {mỗi làn một token · giữa hai tile có $C-1$ khối khác};
\lane{-38}{Tách · $m=3g+r$, cộng ba nhóm cùng token $r$}
\foreach \p in {0,1,2}{
\foreach \g in {0,1,2}{
\node[pemem,minimum width=15mm,minimum height=8mm] at (10+55*\p+16*\g,-50) {$j=\the\numexpr3*\p+\g\relax$};}
\draw[arr] (26+55*\p,-55)--++(0,-5);
\node[blk,minimum width=46mm] at (26+55*\p,-65) {U38 · cộng thêm 192 mã};}
\node[kpi] at (81,-77){$Q_{\max}=576\cdot 2^{30}=618\,475\,290\,624$ \quad 9 tile hoặc 3 vòng};
\end{tikzpicture}
\caption{Sau cột 63 của tile 8 hoặc vòng 2, từng token hợp lệ mới có tổng cuối.}
\end{figure}
```

- Chín DSP giữ tổng cục bộ. Đọc tổng cũ đầu tile, ghi một lần cuối.
- Khởi tạo bằng 0 ở tile đầu. Chỉ nhận làn có mặt nạ hợp lệ. Đếm theo lần nhận.
- Khối cuối của $T=512$ chỉ có tám token. Vị trí KV trước lượt không đổi chỉ số cục bộ.

```{=latex}
\src{Numerical contract §§2, 6, 10–11. Đặc tả §§2.3–2.5, 4.7, 6.2. So với \href{https://github.com/flashinfer-ai/flashinfer/blob/main/include/flashinfer/norm.cuh}{FlashInfer, FusedAddRMSNormKernel}, thứ tự thu hẹp trước khi bình phương là ràng buộc riêng ở đây.}
\pagecut
```
# Nghịch căn bằng nội suy đều 192 đoạn

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.94mm]
\lane{0}{Mỗi token một hệ số · phương án R192 · độ trễ mục tiêu 20 chu kỳ}
\node[mathbox,minimum width=53mm] (q) at (27,-14) {$t=R(Q M_t,s_t)+10\,995\,116$\\U70 · 40 bit lẻ};
\node[mathbox,minimum width=46mm] (k) at (83,-14) {$k=\lfloor(\lfloor\log_2t\rfloor-40)/2\rfloor$\\S5 · $-9\ldots14$};
\node[hot,minimum width=49mm,minimum height=11mm] (m) at (138,-14) {$m=R(t,24+2k)$\\chặn $65\,536\ldots262\,143$};
\node[mathbox,minimum width=49mm] (j) at (138,-35) {$h=(m\gg10)-64$\\$f=m\bmod1024$};
\node[mem,minimum width=46mm,minimum height=11mm] (l) at (83,-35) {$192\times21$ bit\\$v_h$ U14 · $D$ U7};
\node[mathbox,minimum width=53mm] (b) at (27,-35) {$V=(v_h\ll10)-Df$\\U24 · 1 DSP};
\node[hot,minimum height=12mm,minimum width=53mm] (u) at (27,-56) {$u=R(V,10)$\\U14 · $8192\ldots16383$};
\node[mem,minimum height=12mm,minimum width=101mm] (v) at (110,-56) {Ghi $(u,k)$ · 19 bit/token\\$1/\sqrt{t\,2^{-40}}\approx u\,2^{-14-k}$};
\joinb{q/k,k/m,m/j,j/l,l/b,b/u,u/v}
\draw[arrg] (j.south)--++(0,-4) -| (45,-40.5) node[pos=.27,wd]{$f$ · U10};
\lane{-71}{Ví dụ giữa đoạn đầu · $m=66\,048$}
\foreach \x/\v in {18/{$h=0,\ f=512$},60/{$v_0=16\,383$},102/{$D=126$},144/{$u=16\,320$}}{
\node[blk,minimum width=34mm] at (\x,-83) {\v};}
\end{tikzpicture}
\caption{Tách phần lẻ bằng dây nối. Bảng trả cả giá trị trái lẫn hiệu hai đầu, đủ cho một phép nhân trừ.}
\end{figure}
```

- $M_t$ U24, $s_t=-6\ldots19$. Vector 0 vẫn có epsilon dương.
- Máy chủ sinh $v_i=\min(16383,\RN(16384/\sqrt{1+i/64}))$, $0\le i\le192$. Lưu $D=v_h-v_{h+1}$ từ 16 đến 126.
- Làm tròn cả hiệu. Làm tròn riêng $Df/1024$ có thể sai khi đúng nửa và $v_h$ lẻ.

# Nội suy hay hạt giống và Newton?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.94mm]
\rh{0}{Cách tính $u$}{Bảng mỗi cách}{DSP sau $m$}{ppm / số lệch}
\rr{-11}{Tra 512 hạt}{$512\times14$}{0}{1.482 / 179.668}
\rr{-22}{64 hạt + Newton}{$192\times42$}{3}{228,9 / 38.261}
\markrow{-33}
\rr{-33}{Nội suy R192}{$192\times21$}{1}{111,0 / 37.973}
\rr{-44}{Nội suy P512}{$512\times32$}{1}{61,1 / 572}
\rr{-55}{Tra U14 lý tưởng}{$196\,608\times14$}{0}{61,0 / 0}
\node[lab] at (81,-67){ppm = sai số tương đối cực đại nhân $10^6$ · đếm mã khác U14 lý tưởng sau chặn};
\end{tikzpicture}
\caption{Quét 196.608 mã. R192 lệch tối đa một đơn vị với U14 lý tưởng, bốn đơn vị với Newton.}
\end{figure}
```

- Trong 144 cách nội suy thử thêm, P512 ít mã lệch nhất khi giới hạn 512 từ 32 bit.
- Thử 18 cấu hình hạt và 0–2 bước Newton. Ước tính DSP ở một kết quả/nhịp.
- Tra thẳng tốn 96 BRAM36 nếu mỗi từ 18 bit. Cả hai bảng nội suy đều vừa một BRAM18.

```{=latex}
\src{Đề xuất thay §6.2. Chuẩn lý tưởng $\min(16383,\RN(2^{22}/\sqrt{m}))$. P512 chia đôi miền tại $131\,072$, dùng 256 đoạn mỗi phía, bù sai số dây cung và giữ 7 bit bảo vệ. Kết quả toàn mô hình ở trang 11.}
\pagecut
```
# Tính A12 một lần ngay trên đường cấp

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Hệ số theo kênh do máy chủ tạo}
\node[mem,minimum width=76mm,minimum height=12mm] at (39,-13) {Q/K/V hoặc gate/up\\$c_i=\gamma_i\delta_X/(s_{G,i}\delta_{A,G})$};
\node[mem,minimum width=76mm,minimum height=12mm] at (123,-13) {Final RMSNorm\\$c_i=\gamma_i\delta_X/\delta_{A,\rm LM}$};
\node[lab] at (81,-25){Biên dịch $c_i\to(M_i,s_i)$ · $M_i$ S25, $|M_i|<2^{24}$ · $15\le s_i\le32$};
\bx{mem}{x}{18}{-39}{$x_i$ S16\\$u$ U14}
\bx{blk}{h}{60}{-39}{$H=x_i u$\\S30}
\bx{blk}{g}{102}{-39}{$Z=HM_i$\\S54}
\bx{hot}{y}{144}{-39}{$R(Z,s_i+14+k)$\\chặn A12}
\joinb{x/h,h/g,g/y}
\node[lab] at (81,-52){$Z=(H\bmod2^{17})M_i+2^{17}(H\gg17)M_i$ \qquad dịch $20\ldots60$};
\bx{mem}{a}{144}{-66}{Bộ nhớ A12\\ghi lần đầu}
\bx{strong}{os}{60}{-66}{Cạnh trái\\9 làn}
\bx{blk}{sel}{102}{-66}{Chọn nguồn\\theo lượt đọc}
\draw[arrm] (y)--(a);\joinb{a/sel,sel/os}
\draw[arra] ([xshift=-13mm]y.south)--(131,-57) -| (sel.north);
\node[wd] at (120,-57){lần đầu};
\end{tikzpicture}
\caption{Nhân đủ độ rộng rồi làm tròn một lần. Bản A12 cấp lại có cùng mã với đường đi thẳng.}
\end{figure}
```

- Chín làn chung hệ số kênh, riêng $(u,k)$. Khi tách, phát cùng mã cho ba nhóm.
- Final cấp token cuối suốt 256 vòng. Embedding và LM head trùng từng byte W8.
- Với MAC trọng số 1, $R(1,1)+R(1,1)=0$, còn $R(1+1,1)=1$.

# Khoảng chờ từ lần chốt cuối của O hoặc down

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.95mm]
\lane{0}{Lịch đề xuất · gốc 0 là lệnh chép tổng cuối vào chuỗi xả (cap)}
\foreach \x/\n/\s in {17/0/{cap},49/8…71/{lấy 64 cột},81/32…95/{ghi residual},113/98/{đưa $Q$ vào},145/118…126/{$u,k$ sẵn}}{
\node[lab] at (\x,-9){\n}; \node[blk,minimum width=29mm] at (\x,-17) {\s};}
\rh{-32}{Trường hợp}{Đọc $x$ đầu}{Phát A12 đầu}{Lượt riêng thêm}
\rr{-43}{$T=1,2,3$}{$118+T-1$}{130, 131, 132}{576}
\rr{-54}{$T=4\ldots9$}{$118+T-1$}{133…138}{576}
\markrow{-65}
\rr{-65}{$C>1$}{96}{108}{$576C$}
\rr{-76}{$C>1$, làm trước}{$160-K$}{4}{$576C$}
\end{tikzpicture}
\caption{Giả sử đủ trọng số và hệ số. Cột cuối so với chạy thêm một lượt tuần tự ở chín làn.}
\end{figure}
```

- Đặt trễ hậu xử lý 24, chốt tổng thêm 3, nghịch căn 20, cấp 12. Đây là giả thiết.
- Với $C>1$, thử làm trước 128 kênh khối 0. Đọc A12 ở nhịp 0, tiếp tục $x$ từ 120.
- LM head chờ mảng rỗi ở 72 và hệ số token cuối. Sớm nhất ở 130.

```{=latex}
\src{§§4.4–4.5, 4.8, 6.4. $K=576$ cho O, $1536$ cho down. Mặc định chờ ghi xong. Làm trước giả sử trễ đọc A12 là 4 nhịp. Đã kiểm 1.006 lịch không nghẽn. Chưa tính DMA và lệnh.}
\pagecut
```
# SiLU theo mã nguyên và theo hàm thực

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.95mm]
\lane{0}{Đề xuất · máy chủ sinh 4.096 mã mỗi lớp, phần cứng chỉ tra bảng}
\node[mem,minimum height=12mm,minimum width=39mm] (in) at (20,-14) {$x$ S12\\$z=x\delta_g$};
\node[blk,minimum height=12mm,minimum width=56mm] (func) at (75,-14) {$s=z/(1+\exp(-z))$\\$\RN(s/\delta_y)$};
\node[hot,minimum height=12mm,minimum width=51mm] (sat) at (136,-14) {Chặn S12\\ghi $Y[x+2048]$};
\joinb{in/func,func/sat}
\lane{-29}{Đối chứng v1.2 · xấp xỉ tuyến tính từng đoạn (PWL) · 33 mốc $B$ S13}
\foreach \x/\w/\nam/\expr in {20/38/{x<B_0}/{0},81/72/{B_j\le x<B_{j+1}}/{R(xA_j+\beta_j,s_j)},142/39/{x\ge B_{32}}/{R(xM_+,s_+)}}{
\node[blk,minimum width=\w mm,minimum height=12mm] (e\x) at (\x,-43){$\nam$\\$\expr$};}
\node[mem,minimum width=102mm] (out) at (81,-60){$Y_{\rm PWL}[x+2048]=\sat_{\rm S12}(\text{kết quả nhánh})$};
\foreach \x in {20,81,142}{\draw[arr] (e\x.south)--++(0,-3) -| (out.north);}
\lane{-71}{Ví dụ đo tại lớp 0}
\foreach \txt/\y in {gate/-80,PWL/-88,Hàm thực/-96}{\node[ttl] at (0,\y){\txt};}
\foreach \a/\b/\c [count=\i from 0] in {-3/-4/-3,-2/-3/-2,-1/-2/-1,0/-1/0,1/0/1,2/1/2,3/3/3,4/4/4,5/5/5}{
\node[pe,minimum width=13mm,minimum height=7mm] at (35+15*\i,-80){\a};
\node[pemem,minimum width=13mm,minimum height=7mm] at (35+15*\i,-88){\b};
\node[pehot,minimum width=13mm,minimum height=7mm] at (35+15*\i,-96){\c};}
\end{tikzpicture}
\caption{Ở lớp 0, gate bằng 0 cho mã SiLU bằng −1 theo PWL. Bảng tính từ hàm thực trả 0.}
\end{figure}
```

- Giữ thang $\delta_g$ của gate và $\delta_y$ của SiLU. Chỉ máy chủ cần tính hàm mũ.
- PWL dùng $A,\beta$ S25. Chọn đoạn phải ở mốc, không cắt các mốc nằm ngoài S12.
- Hai bảng khác 8.243/122.880 mã, tối đa một đơn vị. Tra trực tiếp vẫn tái tạo chính xác PWL.

# Nén không mất mã khi nạp

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\rh{0}{Địa chỉ $i$}{Mốc khởi đầu}{$d_i=Y_i-Y_{i-1}$}{Lưu U2}
\rr{-11}{0…2047}{$Y_0$ S12}{$-1,0,1$}{$d_i+1$}
\rr{-22}{2048…4095}{$Y_{2048}$ S12}{$0,1,2,3$}{$d_i$}
\bx{mem}{b}{18}{-40}{256 từ\\16 bước/từ}
\bx{blk}{d}{60}{-40}{2 bộ cộng\\S13, kiểm S12}
\bx{mem}{ram}{102}{-40}{Bảng giải nén\\$4096\times12$}
\bx{strong}{q}{144}{-40}{Hai địa chỉ\\mỗi chu kỳ}
\joinb{b/d,d/ram,ram/q}
\node[kpi] at (81,-53){Hai mốc trong từ 257 \quad $6\,144$ B $\longrightarrow 1\,028$ B/lớp \quad khớp toàn miền};
\end{tikzpicture}
\caption{Hai nửa giải nén độc lập. Bước đầu của mỗi nửa được bỏ qua để giữ địa chỉ đơn giản.}
\end{figure}
```

- Kiểm từng bước và giải mã ngược. Vượt miền thì đổi định dạng khi đóng gói.
- Với PWL, dùng $f(z)=z+f(-z)$ trên mã đã làm tròn gây lệch 6.930/61.410 cặp.
- Nội suy mỗi 8 mã lệch 10.800 ô PWL, 10.647 ô hàm thực. Nén U2 khớp cả hai.

```{=latex}
\src{Numerical contract §9. Kiểm tra độc lập với \texttt{ptq/contract/runtime.py}, hàm \texttt{\_silu}. Với đối xứng, thử $\sat_{12}(Y_{2048-i}+\RN(i\delta_g/\delta_y))$ cho $1\le i\le2047$.}
\pagecut
```
# Bảng nào vừa khối hệ số 36 KiB?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=0.897mm]
\rh{0}{Phương án}{Từ 32 bit/lớp}{Tra lúc chạy}{Giá chính}
\rr{-11}{PWL trực tiếp}{130}{2 làn}{2 DSP + so}
\rr{-22}{PWL sinh bảng}{130}{2 cổng}{4.096 nhịp}
\rr{-33}{Bảng S12 thô}{1.536}{2 cổng}{+8 KiB/lớp}
\markrow{-44}
\rr{-44}{Bước U2}{257}{2 cổng}{2.048 nhịp}
\rr{-55}{Mốc mỗi 8 mã}{416 từ}{2 cổng}{1 BRAM36 + cộng}
\lane{-71}{Cùng nhịp nhận · một cột 9 mã sau mỗi 5 chu kỳ}
\foreach \x/\a/\b in {37/0/1,65/2/3,93/4/5,121/6/7,149/8/{--}}{
\node[lab] at (\x,-80){nhịp \the\numexpr(\x-37)/28\relax};
\node[peon,minimum width=25mm,minimum height=6mm] at (\x,-87){làn \a};
\node[pemem,minimum width=25mm,minimum height=6mm] at (\x,-94){\b};}
\node[ttl] at (0,-87){Cổng A};\node[ttl] at (0,-94){Cổng B};
\end{tikzpicture}
\caption{Hai BRAM36 cùng nhận hai địa chỉ, mỗi khối trả một phần của mã. Không cần chín bản sao.}
\end{figure}
```

- PWL có 33 mốc, 96 từ và một cặp dương. So song song hoặc tìm nhị phân.
- Sinh tuần tự cộng $A$, đặt lại tử ở mốc. Bảng thô cần khối 44 KiB.
- U2 giữ 18 BRAM hệ số. Ghép hai BRAM36 $4096\times9$ cho bảng hoạt động.

# Địa chỉ và lượt đọc đồng thời

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=0.897mm]
\lane{0}{Địa chỉ tính bằng từ trong nửa đang chạy · không theo tỉ lệ}
\foreach \x/\n/\t/\s in {20/{0…5823}/{Hệ số cũ}/blk,61/{5824…6207}/{Dành cho chú ý}/ghost,102/{6208…7743}/{Tích FFN}/mem,143/{7744…8319}/{Gamma QKV}/mem}{
\node[\s,minimum width=38mm,minimum height=12mm] at (\x,-13){\t\\\n};}
\foreach \x/\n/\t/\s in {20/{8320…8895}/{Gamma FFN}/mem,61/{8896…9152}/{Bước và mốc}/hot,102/{9153…9160}/{Hệ số vô hướng}/blk,143/{9161…9215}/{55 từ trống}/ghost}{
\node[\s,minimum width=38mm,minimum height=12mm] at (\x,-30){\t\\\n};}
\lane{-44}{Tách nhóm · ví dụ vòng 0, cột 0}
\foreach \b/\v in {0/P,1/{},2/{},3/U,4/U,5/U,6/{},7/P,8/P}{
\node[lab] at (9+18*\b,-53){bank \b};
\node[peon,minimum width=16mm,minimum height=7mm] at (9+18*\b,-61){\v};}
\node[lab] at (81,-70){U = up · P = tích \quad $\lfloor\mathrm{offset}/64\rfloor\bmod9$ \quad hai bộ ba cách nhau 4 bank theo vòng};
\end{tikzpicture}
\caption{Sáu lượt đọc của cột up không trùng bank và vẫn giữ vùng dành cho Softmax, RoPE.}
\end{figure}
```

- Tám từ chứa bốn cặp residual, hai cặp tạo $t$ và hai epsilon.
- Sau tile hoặc vòng Q đầu, cổng B đọc hai từ cách nhau 128 mỗi 16 nhịp.
- Còn ít nhất $4\times576=2304$ nhịp giải nén. Gate chờ đúng bảng của lớp.

```{=latex}
\src{§§3.1.5, 3.2.5, 6.3. \texttt{attention\_softmax\_rope.pdf}, tr. 6. Cổng A đọc hệ số xả, B của nửa hoạt động cấp gamma hoặc giải nén. DMA ghi nửa kia.}
\pagecut
```
# Giữ cặp trọng số để thu nhỏ bộ đệm SiLU

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.935mm]
\lane{0}{Cùng một $j$, ví dụ ba khối token · mỗi ô 576 chu kỳ phát}
\foreach \x/\txt/\sty in {14/$G_0$/blk,41/$G_1$/blk,68/$G_2$/blk,95/$U_0$/mem,122/$U_1$/mem,149/$U_2$/mem}
{\pill{\sty}{\x}{-12}{26}{\txt}}
\node[lab] at (81,-21){Lịch §4.8.1 · giữ SiLU của cả $T$ token trước up};
\foreach \x/\txt/\sty in {14/$G_0$/blk,41/$U_0$/mem,68/$G_1$/blk,95/$U_1$/mem,122/$G_2$/blk,149/$U_2$/mem}
{\pill{\sty}{\x}{-32}{26}{\txt}}
\node[kpi] at (81,-42){Đề xuất · $j\to i\to(G_i,U_i)\to k$ · giữ một khối};
\lane{-54}{Vòng nạp trước 288 KiB ở chế độ chung}
\pill{blk}{11}{-66}{20}{G}
\pill{mem}{32}{-66}{20}{U}
\pill{ghost}{102}{-66}{118}{216 KiB còn lại · nạp cặp kế hoặc down}
\draw[arra] (1,-72)--(42,-72) node[midway,below,lab]{ghim $2\times36$ KiB};
\node[lab] at (102,-77){hai con trỏ đọc · nhả sau $U_{C-1}$};
\end{tikzpicture}
\caption{Xen kẽ gate (G) và up (U) trong mỗi khối vẫn chỉ nạp mỗi tile trọng số một lần.}
\end{figure}
```

- $T=512$ giảm từ $512\times64\times12$ bit (48 KiB) xuống $9\times64\times12$ bit (864 B).
- Tách nhóm giữ nguyên tám cặp vòng, lưu $3T\times64$ mã. Decode cần 192 mã, 288 B.
- Gộp gate/up vào một mô tả. Đổi nhãn từng tile, tránh $48C-1$ nhịp kết thúc khi chung.

# Nhân ngay khi up xả, giữ sản phẩm cho down

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.935mm]
\bx{mem}{a}{18}{-5}{SiLU S12\\$[c,m]$}
\bx{strong}{b}{18}{-22}{up S12\\$[c,m]$}
\bx{blk}{s}{60}{-14}{$P=YU$\\S24}
\bx{blk}{r}{102}{-14}{$P M_j$\\S40}
\bx{hot}{v}{144}{-14}{$R(PM_j,s_j)$\\chặn S12}
\draw[arr] (a.east)--(s.west);\draw[arr] (b.east)--(s.west);\joinb{s/r,r/v}
\node[lab] at (81,-34){$-4\,192\,256\le P\le 4\,194\,304$ \quad $M_j$ U16 \quad $20\le s_j\le27$};
\node[mem,minimum width=159mm,minimum height=10mm] at (81,-45)
{$c_j=\delta_{\rm SiLU}\delta_{\rm up}/(s_{{\rm down},j}\delta_{A,{\rm down}})$ \quad $j$ ở đây là kênh, đủ 1.536 cặp};
\lane{-60}{Số nhịp phát khi đủ dữ liệu · chưa cộng thời gian chờ}
\rh{-71}{Chế độ}{Gate và up}{Down}{Cả FFN}
\rr{-82}{Tách}{9.216}{4.608}{13.824}
\rr{-93}{Chung $T=512$}{1.575.936}{787.968}{2.363.904}
\end{tikzpicture}
\caption{Ba làn nhân phục vụ chín hàng trong ba chu kỳ. Cả hai lần chặn S12 trước tích đều được giữ.}
\end{figure}
```

- Đọc 108 bit. Kiểm cùng lớp, tile, khối, cột và mặt nạ. Ghép sáu mã/từ.
- Down tái đọc cùng sản phẩm 9 lần khi chung, 3 lần khi tách. Phải giữ $T\times1536$ ô.
- Chia nhỏ chiều cộng dồn đòi lưu tổng dở S32, đổi lịch trọng số và nạp lại P của DSP.

```{=latex}
\src{§§3.1.3, 3.2.2, 4.3, 4.8, 7.2. Pha gate/up cần $48C\times576$ hoặc $16\times576$ chu kỳ phát. Nếu chỉ đọc tuần tự, giữ lịch nháp.}
\pagecut
```
# Đỉnh xả 64 cột liên tiếp có làm mảng dừng?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Sau cap · thời gian tính từ đầu mỗi đợt, không có nghẽn ngoài}
\foreach \x/\v in {31/0,45/64,74/192,103/320,161/576}{
\draw[neutralgray!40,dashed] (\x,-11)--(\x,-57);
\node[lab] at (\x,-7){\v};}
\foreach \y/\w/\n/\l/\u/\col in {-17/14/Xả/71/{$8\dots71$}/blk,-28/14/{Lấy O}/95/{xong 95}/mem,-39/71/{Lấy gate}/347/{xong 347}/hot,-50/43/{Lấy up}/221/{xong 221}/mem}{
\node[ttl] at (0,\y){\n};
\draw[draw=hcmutdark,pattern=north east lines,pattern color=hcmutblue!50] (33,\y-3) rectangle ++(\w,6);
\node[lab,anchor=west] at (34+\w,\y){\u};}
\node[lab] at (81,-63){Dải gạch là thời gian lấy mục · cách 1, 5 hoặc 3 nhịp · trễ 24 nhịp};
\rh{-75}{Mô phỏng}{Đỉnh FIFO xả}{Đỉnh giữ + ra}{Chờ cap}
\rr{-86}{8 tile O/down}{1}{24}{0}
\rr{-97}{4 cặp G/U}{51}{8}{0}
\rr{-108}{G/U, 1 cổng}{57}{8}{0}
\end{tikzpicture}
\caption{64 mục xả đến trong 64 nhịp. Với hai cổng, gate lấy 13 mục trước khi đợt xả kết thúc.}
\end{figure}
```

- Đo FIFO trước lấy, $T=3$. Mục cuối ra ở $8+63I+24$, kể cả khi tách nhóm.
- $I$ là khoảng cách nhận. Một cổng, $I=9$, xong nhịp 599. Up chờ 15 nhịp, mảng vẫn chạy.
- Down có 1.536 nhịp giữa hai lần chốt. Giữ $I=1$ để rút ngắn đuôi residual.

# Chống nghẽn và mở sớm phép down

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\bx{strong}{a}{18}{-4}{Mảng\\giữ 64 chỗ}
\bx{mem}{d}{60}{-4}{FIFO xả\\128 mục}
\bx{blk}{p}{102}{-4}{Hậu xử lý\\đặt chỗ trước}
\bx{mem}{f}{144}{-4}{FIFO ra\\32 mục}
\joinb{a/d,d/p,p/f}
\draw[arrg] (f.south)--++(0,-6) -| (p.south);
\draw[arrg] (d.south)--++(0,-6) -| (a.south);
\node[lab] at (39,-19){trống chưa giữ $\ge64$};
\node[lab] at (123,-19){$n_{\rm ra}+n_{\rm giu}<32$};
\pill{blk}{21}{-32}{40}{up cuối chốt 0}
\pill{mem}{71}{-32}{56}{ghi xong 221}
\pill{hot}{131}{-32}{59}{đọc đuôi $k\ge1344$}
\end{tikzpicture}
\caption{Cho down bắt đầu từ kênh 0 khi trọng số và các kênh đầu đã sẵn.}
\end{figure}
```

- Chặn thì giữ nhãn và mã. Gate trả chỗ tại đệm riêng, chờ up cũ ghi hết.
- Chỉ đọc vùng đã ghi. Đuôi up bắt đầu ở kênh 1.344 khi tách, 1.472 khi chung.
- Chặn 1.400 nhịp rồi ngẫu nhiên 25% với 8 tile O. Đỉnh 96/128, 32/32, chờ 286 nhịp.

```{=latex}
\src{Mô phỏng cục bộ theo §§4.7.4, 6.4–6.7. Đặt cùng độ trễ 24 tránh hai kết quả cùng nhịp. Xả đã phát luôn chạy hết. Khi đổi sang đường có độ trễ khác, chờ đuôi trước.}
\pagecut
```
# Sáu mã S12 trong một từ 72 bit

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.96mm]
\rh{0}{9 bank/vùng}{Bank theo tile}{Từ/bank}{URAM}
\rr{-11}{Residual S16}{$(t+3j+c)\bmod9$}{8.208}{18 + đuôi}
\rr{-22}{A12 lưu lại}{$(t+3j)\bmod9$}{5.643}{18}
\markrow{-33}
\rr{-33}{Tích FFN}{$(t+3j)\bmod9$}{15.048}{36}
\lane{-47}{Một tile $j$ · 64 mã · 11 từ · dùng cả 72 bit dữ liệu URAM}
\foreach \z in {0,...,5}{
\node[peon,minimum width=10mm,minimum height=8mm] at (8+11*\z,-59){\z};
\ifnum\z<4
\node[pemem,minimum width=10mm,minimum height=8mm] at (99+11*\z,-59){\the\numexpr60+\z\relax};
\else
\node[ghost,minimum width=10mm,minimum height=8mm] at (99+11*\z,-59){0};
\fi}
\node[lab] at (81,-59){$\cdots$};
\node[lab] at (35,-69){Từ 0 · ghi ở $c=5$};
\node[lab] at (126,-69){Từ 10 · ghi ở $c=63$};
\lane{-79}{Ghi tích tách nhóm · $T=3$, $j=3p+g$, mọi cột}
\foreach \g in {0,1,2}{
\node[lab] at (27+54*\g,-87){Nhóm \g};
\foreach \r in {0,1,2}{
\node[pemem,minimum width=17mm,minimum height=7mm] at (9+54*\g+18*\r,-96){bank \the\numexpr3*\g+\r\relax};}}
\end{tikzpicture}
\caption{Mỗi bank chỉ nhận một mã mỗi lần. Chốt đủ sáu mã hoặc hết tile mới ghi nguyên từ.}
\end{figure}
```

- $k=64j+c$. Từ A hoặc tích có địa chỉ $11(\lfloor t/9\rfloor K/64+j)+\lfloor c/6\rfloor$, ô $c\bmod6$.
- Với residual, thêm 9 BRAM18 cho 64 ô cuối mỗi bank. Vẫn đọc và ghi 144 bit/nhịp.
- Q và context chiếm $4104+8208$ từ/bank. Sau O, dùng lại vùng này cho tích.

# Đổi bộ nhớ lấy số phép tính

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.94mm]
\rh{0}{Một nhóm Linear}{Đọc $x$/A12}{Ghi A12}{Lần chuẩn hóa}
\rr{-11}{Tính lại}{$F/0$}{0}{$F$}
\rr{-22}{Lượt riêng}{$1/F$}{1}{1}
\markrow{-33}
\rr{-33}{Lưu lần đầu}{$1/(F-1)$}{1}{1}
\node[kpi] at (81,-46){$F$ của QKV và gate/up · 15 và 48 khi chung · 5 và 16 khi tách · 256 cho LM};
\end{tikzpicture}
\caption{Mỗi token đọc F vector dù tính lại hay lưu lần đầu.}
\end{figure}
```

- $T=512$, đọc một lượt A12 cần 432 KiB hữu ích. Bỏ A12 tiết kiệm 18 URAM.
- Ghi $1536T$ tích, đọc 9 hoặc 3 lượt. Bỏ lưu gate/up tránh 4,5 MiB khi $T=512$.
- Giữ hai bộ ghép 9 làn riêng cho A12 và tích. Đệm SiLU vẫn ghi, đọc mỗi mã một lần.

```{=latex}
\src{So với ô 16 bit theo §3.2.3, giảm 18 URAM và 9 BRAM18. Lưu lượng tính theo mã S12, bỏ qua đệm. Dùng \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Data-In-Buses-DIN_A-DIN_B}{URAM 72 bit}, tắt ECC, chỉ ghi nguyên từ.}
\pagecut
```
# Những cách khác để vượt điểm chờ RMSNorm

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.90mm]
\rh{0}{Nguồn gốc}{Cơ chế}{Lợi ích}{Giới hạn OS-G}
\rr{-11}{\ppr{1910.07467}{pRMSNorm} / \ppr{2502.11832}{HAAN}}{Lấy mẫu, dự báo}{Biết hệ số sớm}{Sai tổng $Q$}
\rr{-22}{\ppr{2502.16473}{TerEffic · FPGA}}{$x\gamma$ song song}{Che trễ nhân}{Giữ S40}
\rr{-33}{\ppr{2507.09010}{Hybrid · ASIC}}{Dời nghịch căn}{Chồng với MAC}{Đổi RNE A12}
\rr{-44}{\ppr{2404.00456}{QuaRot} / \ppr{2211.10438}{SmoothQuant}}{Gộp vào W}{Giảm nhân kênh}{Lượng tử lại W}
\rr{-55}{\ppr{2101.01321}{I-BERT}}{Newton tìm căn}{Số nguyên}{Còn chia}
\rr{-66}{\href{https://doi.org/10.3390/mi17010084}{Kang–Wang}}{Hai bảng tra}{Giảm số bước}{Đổi mã $u$}
\lane{-81}{Hai nguyên lý có thể dùng cùng nhau}
\pill{blk}{23}{-93}{45}{\ppr{2503.18002}{Loihi 2 · A.2.2}}
\pill{hot}{81}{-93}{56}{Hạt + Newton}
\pill{mem}{139}{-93}{45}{\ppr{2606.17781}{MIVE · ASIC}}
\draw[arr] (46,-93)--(52,-93);\draw[arr] (116,-93)--(110,-93);
\end{tikzpicture}
\caption{Có thể kết hợp ý tưởng hạt và Newton với cách dùng chung tài nguyên của MIVE.}
\end{figure}
```

- Dời nghịch căn sau MAC có thể khiến 576 tích S16 × W8 vượt S32.
- Gộp gamma vào W phải đổi thang hàng. Final còn dùng W chung với embedding.
- Chia Softmax và nghịch căn khác độ rộng và lịch. Cần phân xử khi dùng chung.

# SiLU và hai nhánh của FFN

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.90mm]
\rh{0}{Nguồn gốc}{Cơ chế}{Lợi ích}{Giới hạn OS-G}
\rr{-11}{\ppr{2305.04546}{Flex-SFU}}{Cây nhị phân}{Mốc bất kỳ}{Nhiều tầng}
\rr{-22}{\ppr{2602.02988}{NLI} / \ppr{2403.19591}{GQA-LUT}}{Tối ưu mốc}{Giảm sai số}{Phải chấm lại}
\rr{-33}{\ppr{2602.22352}{GRAU}}{Dốc lũy thừa}{Dịch thay nhân}{Đổi hệ số}
\rr{-44}{\ppr{2602.12962}{TriGen} / \ppr{2502.10659}{Li}}{Nội suy / sigmoid}{Miền rộng}{Thêm phép tính}
\rr{-55}{\ppr{2401.03868}{FlightLLM} / \ppr{2607.02521}{Tile overlap}}{Ghép theo tile}{Giảm ghi đọc}{Giữ đúng cặp}
\markrow{-66}
\rr{-66}{\ppr{2609.36634}{CompressedLUT}}{Tách bảng}{Nén đúng mã}{Cần giải nén}
\end{tikzpicture}
\caption{Tách bảng gợi ý nén không mất mã. Hai dãy chênh lệch U2 là thiết kế riêng từ dữ liệu TinyLLM.}
\end{figure}
```

- [Nepveu và cộng sự](https://arxiv.org/pdf/2611.40175#page=12) chỉ thay Swish trong MLP khi chấm PPL. Khảo sát cũ ghi quá rộng.
- Chỉ dùng nguyên lý từ bài gốc. Tính lại chi phí theo lịch OS-G.

```{=latex}
\src{Đọc thêm trong nguồn Markdown về cận khi dời hệ số, nạp bảng, PWL thu gọn và thứ tự FFN. Các công trình mới gồm cả bản tiền công bố.}
\pagecut
```
# Kiểm đường giữ số học v1.2

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.89mm]
\rh{0}{Điểm so}{Mẫu}{Số mã}{Số lệch}
\rr{-11}{N64 với §6.2}{Toàn miền $m$}{196.608}{0}
\rr{-22}{RMSNorm}{$61\times23$ vector}{808.128}{0}
\rr{-33}{Residual}{60 phép cộng}{3.932.160}{0}
\rr{-44}{PWL và U2}{$30\times4096$}{122.880}{0}
\rr{-55}{Tích A12}{$30\times32$ hàng}{1.474.560}{0}
\rr{-66}{Logits}{$3\times11$ vị trí}{1.622.016}{0}
\end{tikzpicture}
\caption{Đối chứng với v1.2 khi giữ Newton và PWL. Đổi công thức cần đối chứng riêng và chấm toàn mô hình.}
\end{figure}
```

- Kiểm hai bảng nội suy trên toàn miền $m$ và 122.880 ô SiLU hàm thực.
- Kiểm logits từng phương án với phép tính độc lập, toàn chuỗi và hai lần dùng cache trên 11 token.

# Chất lượng khi thay từng phép và ghép lại

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.88mm]
\foreach \x/\v in {20/{Phương án},56/{PPL toàn},87/{PIQA},116/{KV64 · 32},147/{KV64 · 448}}{
\node[kpi] at (\x,0){\v};}
\newcommand{\qualrow}[6]{
\draw[hcmutblue!24] (0,#1-5)--(162,#1-5);
\node at (20,#1){#2};\node at (56,#1){#3};\node at (87,#1){#4};\node at (116,#1){#5};\node at (147,#1){#6};}
\qualrow{-10}{Ngưỡng}{$\le23{,}7034$}{$\ge605$}{$\le33{,}6330$}{$\le16{,}7552$}
\qualrow{-21}{v1.2}{23,4266}{612}{33,0497}{16,5863}
\qualrow{-32}{R192}{23,4228}{619}{33,2968}{16,6449}
\qualrow{-43}{P512}{23,4630}{\textbf{604}}{33,3840}{16,6121}
\qualrow{-54}{SiLU thực}{23,4143}{613}{33,1871}{16,5304}
\markrow{-65}
\qualrow{-65}{R192 + thực}{23,4125}{615}{33,2307}{16,4961}
\qualrow{-76}{P512 + thực}{23,4355}{613}{33,4249}{16,5598}
\node[lab] at (81,-88){PPL càng thấp càng tốt · PIQA đếm số câu đúng trong 919 câu · nền vàng là đề xuất};
\end{tikzpicture}
\caption{Đo trên selection với Softmax D·E8. Hai cột cuối chấm 4.096 đích mỗi chế độ, sau 32 và 448 token.}
\end{figure}
```

- R192 ghép SiLU thực dư 10 câu. PPL sau 32 token tăng 0,1810, còn dư 0,4023.
- P512 ghép PWL trượt một câu dù nghịch căn sát lý tưởng nhất trong hai cách nội suy.
- R192 dễ tạo địa chỉ. Bảng SiLU thực bỏ khâu tìm mốc và khớp hệ số PWL.

```{=latex}
\src{Theo D03, D05, D06 và §14.3. Mốc \texttt{baseline\_v1.2.json}. 64 cửa sổ 512 token, 32.704 đích. Cache thật trên 8 cửa sổ mỗi chế độ. Ngưỡng PIQA và giao thức KV64 đã được chọn sau quan sát trước đây. Không dùng heldout.}
\pagecut
```
# Chi phí nào đáng trả?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=0.93mm]
\rh{0}{Khối}{Bản nhân}{DSP48E2}{RAM chính}
\rr{-11}{Cộng, bình phương}{$9\times(2+1)$}{27}{9 tổng U40}
\rr{-22}{Nghịch căn}{$3+1$}{4}{1 BRAM18}
\rr{-33}{Đường cấp A12}{$9\times(1+2)$}{27}{Gamma cuối · 1}
\rr{-44}{SiLU và tích}{$3\times2$}{6}{Bảng 2, đệm 2}
\markrow{-55}
\rr{-55}{Ngoài mảng và PP}{Ước tính}{64}{5,5 BRAM36}
\lane{-68}{Bộ nhớ đã tính · gồm cả phần xác định ở §3.6}
\foreach \y/\n/\w/\v in {-80/URAM/89/{192 KV + 72 = 264 trên 320},-91/BRAM36/15/{93 + 4,5 + 5,5 = 103 trên 720}}{
\node[ttl] at (0,\y){\n};
\fill[neutralgray!12] (39,\y-4) rectangle (147,\y+4);
\fill[pattern=north east lines,pattern color=hcmutblue!40] (39,\y-4) rectangle ++(\w,8);
\node at (93,\y){\v};}
\end{tikzpicture}
\caption{Ước tính cấu trúc riêng từng đường. Chưa tính hàng đợi, bộ nạp, khối chú ý và đường nối.}
\end{figure}
```

- Tổng và hệ số dùng khoảng 531 LUT6. Đệm cấp 16 mục cần 2.304 FF nếu dùng thanh ghi.
- Mục tiêu 300 MHz cần chia tầng dịch rộng, cộng S54 và xoay bank.
- DDR 44,7–57,7 B/nhịp. Tách cần 192, chung $64/C$. Mảng có thể phải chờ.

# Những quyết định trước khi viết đặc tả

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=0.9mm]
\rh{0}{Cần chọn}{Đề xuất}{Điều kiện thử}{Phần liên quan}
\rr{-11}{RMSNorm, SiLU}{R192 + LUT thực}{So từng mã}{2, 6, 10}
\rr{-22}{Residual, A12}{RAM riêng}{Đối chiếu 6 mã/từ}{3, 4, 6}
\rr{-33}{Bảng SiLU}{Nén U2}{Giải mã toàn lớp}{3, 5, 6}
\rr{-44}{Cặp gate/up}{Ghim 72 KiB}{Đo chờ DMA}{3, 4, 5, 7}
\rr{-55}{Mở down}{Theo vùng sẵn}{Thử nghẽn lâu}{6, 7, 8, 9}
\rr{-66}{Dùng chung DSP}{Tách trước}{Đặt và nối dây}{1, 6, 9}
\end{tikzpicture}
\caption{Cố định cách sinh mã, cho phép thay lịch và bố trí RAM nếu giữ đúng mã.}
\end{figure}
```

- Nếu duyệt, sửa contract §§6.2, 9, 12, 14 và đặc tả §§2.5–2.7.
- Chấm lại nếu đổi số học RoPE.
- Xem cách tái lập trong Markdown.

```{=latex}
\src{S1–S4 là giả định ở §0.3. Cấu hình khối theo AMD \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Block-RAM-Summary}{UG573} và \href{https://docs.amd.com/api/khub/documents/pTysoma4TYgNH95BrY1Sbw/content\#page=38}{UG579}. PP là hậu xử lý chung. Đây là đề xuất, chưa thay đổi quyết định hay đặc tả.}
```

```{=html}
PHỤ LỤC NGUỒN  ·  Cách đọc và phạm vi

PDF có 12 trang. Các bảng tính dưới đây dùng để rà soát và chạy lại.
Phần cuối có mã thử biệt lập, không thêm bộ mô phỏng vào quantize.

Mốc khảo sát   feature/tinyllm/compute-core-spec-scope. Bản chụp khi đang sửa
               đã đối chiếu với 3ae63f0. Khóa đầu vào bằng SHA-256 ở G.
Đã chấp nhận   D03 đến D06 trong ../DECISIONS.md. Chặng 4 ở ../PLAN.md.
               ../design/numerical_contract.md v1.2 chốt Softmax D·E8.
               RMSNorm, SiLU và RoPE vẫn đang được lựa chọn.
Mốc thực chạy  w8a12kv8_smoothquant_shared_fold_d_e8, trường name của
               ../../quantize/results/numerical/shared_smooth/artifact_fold/config.json.
               Tên ở nháp §2.1 chưa đủ để nhận dạng bộ tham số chạy.
So với v1.1    Cùng W8, 453 định dạng chung, RMSNorm, SiLU, FFN, RoPE và
               residual. Mốc v1.1 dùng Softmax khác. Đối chiếu cùng giao thức
               KV64 ở §14.4, không trộn với gate 8 cửa sổ cũ.
Đang rà soát   Phần 0, 1. Dùng S1–S4 để so, chưa coi là cam kết SoC.
Nháp           Phần 2–7 trong ../design/compute_core/. Dùng 9 hàng, 3 nhóm,
               64 cột và FIFO 128/32 theo nháp 4, 6.
Đề xuất        Lựa chọn thuật toán, sơ đồ ghép, cách bố trí RAM, địa chỉ,
               độ trễ và chia sẻ trong ghi chú này. Chưa nâng phiên bản hay viết RTL.
Còn mở         Phần 5, 7–10, lịch DMA, điều khiển giữa lớp và phần cứng chú ý.

Nguồn để tra ngược
  ../PROJECT.md, compute_core_spec_outline.md, compute_core_rationale.md
  nonlinear_survey.md, nonlinear_approximation_proposal.md
  attention_softmax_rope.md và bản PDF, đặc biệt trang 6–7
  os_g_matmul_engine.md, os_g_dataflow.md, os_g_tensor_flow.md
  os_g_activation_kv_memory.md, os_g_weight_layout_prefetch.md
  os_g_drain_direction.md, os_g_on_the_fly.md
  ../../quantize/ptq/contract/{integer,runtime,fast_runtime}.py
  ../../quantize/ptq/evaluation/{selection,fast}.py

Quy ước
  Mỗi nhịp phát tối đa một cặp toán hạng cạnh trái và cạnh trên. Cap là
  lệnh đi cùng toán hạng đầu tile kế, hoặc một nhịp riêng cuối phép.
  Một mục xả mang cùng cột c của chín hàng, kèm nhãn và mặt nạ.
  PP là đường hậu xử lý. I là số nhịp giữa hai lần lấy mục liên tiếp.
  D là số kênh ẩn, H là số kênh FFN. Ở đây D=576, H=1536.
  T là số token mới, 1 ≤ T ≤ 512 − L_prev. KV giữ theo vị trí tuyệt đối.
  C=ceil(T/9). Khi tách T≤3 thì C=1. Vòng p xử lý tile j=3p+g ở nhóm g.
  R(n,s) là làm tròn gần nhất, đúng nửa chọn chẵn. Mọi chỉ số từ 0.
  U/S trước số bit chỉ không dấu/có dấu. A12 là mã S12 vào Linear.
  Độ rộng áp dụng cho bộ tham số trên. Kiểm lại trước khi nạp bộ khác.
```

```{=html}
A  ·  Từ residual đến cạnh trái  ·  hình 3–8

1. Vì sao phải thấy mã cuối

  Xét hai vector có cùng 575 mã đầu, ít nhất một mã khác 0. Đổi mã cuối
  từ 0 sang −32768 làm Q tăng 2^30. Không có một nghịch căn chung cho hai
  trường hợp nói chung. Chỉ được phát đầu ra chắc chắn khi đã tính đủ Q.
  Đây là phụ thuộc trong một token. Khối token khác có thể chạy trước.
  Residual S16 còn dùng để cộng nhánh tắt kế tiếp. Giữ mã này có hai lợi ích
  là duy trì nhánh tắt và cấp lại cho phép nhân với u. Không cần bản sao
  576 mã cạnh bộ bình phương, cũng không đọc lại x chỉ để tính Q.

  Nguồn x       Khi bắt đầu tích lũy          Chọn bộ to_t nào
  embedding     Ghi S8 của từng hàng         input_layernorm lớp 0
  O lớp l       Sau residual_after_attention  post_attention_layernorm lớp l
  down lớp l    Sau residual_after_ffn        input_layernorm lớp l+1
  down lớp 29   Như trên, giữ token cuối     model.norm, hệ số toàn cục

  Không dùng lại hệ số của lớp l cho lớp l+1. Lấy trước to_t và epsilon
  từ nửa kế đã nạp, hoặc giữ Q và chờ. Gamma đọc khi cấp. Chỉ đổi nửa
  sau lần dùng cuối, gồm cả PP, dù cap cuối đã phát. Cuối lớp 29 có thể
  bỏ cập nhật Q của token khác nếu lệnh chỉ lấy logit cuối. Cần giữ đủ
  mọi vị trí khi so full forward trong phần mềm.

2. Độ rộng có chứng minh, kể cả khi làm tròn

  Theo §2 và §10, trước PP giữ tổng MAC S32. Với H=1536,
  H·2048·128=402.653.184 < 2^29. Lấy S30 sau kiểm mở rộng dấu,
  nhân U16 ra S46 rồi RNE và chặn đúng định dạng. Không bỏ chặn vì
  sản phẩm của hai mã chưa chặn có thể vượt cận S24.
  Đổi hàng embedding dùng M=32768…65134, s=15…18. PP §6.2 chỉ nhận
  s=18…33. Dùng bộ nhân đổi thang nhánh tắt khi khởi động, mở miền
  dịch đến 18 cho đường này. Không nối thẳng vào bộ dịch giới hạn của PP.
  LM dùng M=32772…65223, s=25…28, PP gốc đủ.

  |qL M|,|qR M| ≤ 32768·65535 < 2^31. Dịch trái tối đa 11, còn < 2^42.
  Guard dùng S43 mỗi phía và S44 cho tổng. Tách phép RNE thành thương
  floor và bit tăng để không cộng hằng làm tròn vào tử cùng độ rộng.
  Nếu s>0, q=n >> s (dịch số học), r=n−q·2^s. Tăng q khi r>2^(s−1)
  hoặc r bằng nửa và q lẻ. Với S54 và s≥54, kết quả bằng 0, kể cả
  −2^53 ở s=54. Chặn ở đầu ra. Công thức cộng bù trong mã thử dùng
  số nguyên không giới hạn hoặc biến rộng hơn, không cho phần cứng cuộn số.

  64·2^30=2^36 cần U37, 192·2^30<2^38 cần U38, 576·2^30<2^40 cần U40.
  Tổng là phép cộng nguyên chính xác, ghép ba nhóm theo r không đổi mã.
  Chỉ bình phương r hợp lệ. Khởi tạo ở c=0 và đọc tổng cũ trong thời gian
  xả. Kết thúc c=63 mới ghép tổng. Với T=2 chỉ dùng các hàng 0,1,3,4,6,7.
  Lần tách đầu cuối lớp chỉ tính mỗi u một lần, không nhân ba số token.

  Với c_t=δX²·2^40/576, M_t=8.522.962…15.468.888. Q·M_t vừa U64.
  Q≤576·2^30 nên kể cả nhân 2^6 rồi cộng epsilon vẫn < 2^70.
  t=10.995.116 ở vector 0, k=−9. Đếm bit 1 theo nhóm rồi mã hóa vị trí,
  chia lấy sàn kể cả ell âm. m dịch 6…52. Không cho m=262144 tràn về 0.
  Ba cách tính sau m. Mọi cách đều sinh u U14 cùng tỉ lệ. Không
  dùng lại mốc chất lượng khi đổi chỉ một mã u.

  • N64 của §6.2. Hạt u0[j]=RNE(16384/sqrt(1+3(j+0,5)/64)).
    Lặp mỗi hạt ở ba địa chỉ vì floor((m−65536)/3072) bằng
    floor(floor((m−65536)/1024)/3). Lưu u0 và u0² trong từ 42 bit.
    b=R(m·u0²,28), u=R(u0·(196608−b),17), u=8192…16381.
    Hai DSP nhân m với hai phần 17+11 bit của u0², một DSP cho
    hiệu U18 nhân u0 U14. Không bỏ lần RNE nào. Có thể lưu 64 từ
    trong LUT phân tán và chia địa chỉ cho ba. Đây là cách tiết kiệm
    BRAM nếu vẫn chọn Newton. Một DSP dùng nối tiếp cũng đủ tốc độ
    trung bình, nhưng tăng thời gian để có đủ chín hệ số.
  • R192. Nút v_i=min(16383,RNE(16384/sqrt(1+i/64))), i=0…192.
    h=(m−65536)>>10, f=m mod 1024, u=R((1024−f)v_h+fv_{h+1},10).
    D=v_h−v_{h+1} từ 16 đến 126. Lưu word=(v_h<<7)|D trong 21 bit.
    Khi đọc, V=((word>>7)<<10)−(word & 127)·f vừa U24, u=R(V,10).
    Dùng cặp hai đầu mút 28 bit cũng đúng nhưng cần lấy hiệu lúc chạy.
    r192check.py xác nhận phép nhân trừ cho mọi m trên bảng đóng gói.
    Cả R192 và P512 đều dùng một DSP sau m cho một kết quả mỗi nhịp.
    Nút đầu đã bão hòa. Bản này không có bit bảo vệ, khác các đường
    đều bước với g=0 trong phép quét.
  • P512. Hai khoảng [65536,131072) và [131072,262144) có cùng
    số đoạn. Chọn w=256 hoặc 512, i và f theo hình 5. Đầu trái
    a=w·(256+i mod 256). F(x)=2^29/sqrt(x). Sai số dây cung dương
    do tính lồi. Trừ h=(F(a)+F(a+w)−2F(a+w/2))/4 ở cả hai đầu để
    cân bằng sai số tại biên và giữa đoạn. Đây là hiệu chỉnh gần đúng.
    B=RNE(F(a)−h), D=B−RNE(F(a+w)−h). Ghi word=((B−2^20)<<12)|D.
    Đọc lại B=2^20+(word>>12), D=word & 4095. Dùng f U9 cho cả hai
    miền. V=(B<<9)−D·f dương U30, R(V,16) gồm 9 bit vị trí và 7 bit
    bảo vệ. Chặn về [0,16383] sau RNE, không cắt bit 14 trước chặn.
    Một phép nhân trừ trong DSP, một lần đọc BRAM18 dạng 512×36.
    B=1049601…2097151, D=1025…4085. Quét hết miền xác nhận u giảm
    không nghiêm ngặt, u=8192…16383. So N64 có 38.473 mã khác, tối đa 4.
    So U14 lý tưởng có 572 mã khác, tối đa 1. R192 khác N64 ở 57.815 mã.
    Lưu các từ đã sinh làm chuẩn. Không yêu cầu phần cứng tính căn.

  Miền khảo sát. n thuộc {16,32,64,128,256,512}. N0,N1,N2 là n hạt
  giữa đoạn trên miền [1,4), lặp 0,1,2 bước Newton đúng cách làm
  tròn của §6.2. Đường U có 3n đoạn đều. Đường D có 2n đoạn như P512.
  Mỗi đường dùng g=0,2,4,6,7,8 bit bảo vệ và có hoặc không trừ h.
  Dùng 2^(22+g) trong tử F, thay số bit dịch theo w lớn nhất.
  Đo sai số trên 196.608 m phân biệt, trọng số bằng nhau. Chuẩn thực
  là 2^22/sqrt(m) trước chặn, chuẩn mã là RNE rồi chặn U14. Kết quả
  sau đây phục vụ chọn ứng viên đại diện, không dự báo PPL.

  Cách                  Số từ   ppm cực đại   ppm RMS   Lệch chuẩn mã
  Hạt 512, không lặp     512      1481,979     423,804     179.668
  N64, một bước           64       228,886      41,333      38.261
  N128, một bước         128        78,804      28,960      12.140
  N64, hai bước           64        64,852      27,950       4.189
  R192                   192       111,034      35,411      37.973
  U128, g6, hiệu chỉnh   384        61,322      27,869       1.339
  D256, g6, hiệu chỉnh   512        61,322      27,863         788
  D256, g7, P512         512        61,071      27,861         572
  D256, g8, hiệu chỉnh   512        61,273      27,861         517
  D512, g8, hiệu chỉnh  1024        61,035      27,860         190
  U14 lý tưởng        196608        61,035      27,860           0

  Ưu tiên tối đa 512 từ 32 bit để nạp một từ hệ số mỗi đoạn và một
  lần đọc BRAM18. Đây là tiêu chí xếp hạng của đề xuất, không phải
  giới hạn thiết bị. Trừ một bit khi mọi B có cùng bit cao nhất.
  P512 ít lệch mã nhất trong 61/144 cách nội suy vừa ngân sách này.
  Bản g8 cũng vừa 36 bit trong cùng RAM nhưng phải đóng gói khác,
  giảm 55 mã lệch và tăng nhẹ sai số cực đại. Gấp đôi số từ chỉ giảm
  0,036 ppm cực đại. Chưa thử mọi độ rộng hay phép fit minimax.
  N128 và N512 đều cần nhiều phép nhân hơn nội suy nếu giữ I=1.
  Không phải toàn bộ quét cục bộ đều là đề xuất đổi contract. Chấm
  toàn mô hình cho R192 đơn giản và P512 có hiệu chỉnh, với N64 làm mốc.

  H=x·u trong S30. |H·M| < 2^(15+14+24)=2^53, đủ S54. Nhân hai phần
  của H với M S25 rồi ghép đầy đủ. Phần thấp U17, phần cao S13.
  Trái dấu cũng đúng vì H=2^17·floor(H/2^17)+(H mod 2^17).

3. Hai phía của đường cấp

  Tính A12 riêng trước Linear       9 làn, 576C nhịp xử lý rồi đọc A12.
  Tính lại ở từng lần cấp          9 làn và đọc gamma mỗi k. Tiết kiệm
                                    18 URAM, cùng nhịp phát nếu
                                    cả 9 làn chạy liên tục, không tranh RAM.
  Lưu lần đầu, cấp thẳng           9 làn. Chỉ nhân gamma một lượt. Ghi thêm
                                    1,5·576T byte/nhóm hữu ích. Chọn vì giảm số phép
                                    mà không thêm lượt đọc hoặc lượt phát.
  Ít DSP, đi trước một phần        3 làn có thể tính ba đợt, nhưng khối cần
                                    9 A12/nhịp trong 576 nhịp. Muốn cấp đủ
                                    phải có sẵn ≥3456 mã mỗi khối đủ 9 token.
                                    Không thể hứa liên tục chỉ từ trung bình.

  Mỗi lớp chung, tính lại dùng 63·576T lần áp hệ số so với 2·576T,
  riêng tích x·u và H·M cho từng phần tử. Khi tách là 21·576T so với
  2·576T, phát cùng A12 ba nhóm. LM chỉ tính 576 mã thay vì 256·576.
  Xét chung cho một nhóm, cách lưu lần đầu vẫn đọc F vector và ghi một,
  cách tính lại đọc F và ghi 0. Tránh tuyên bố giảm điện năng khi chưa
  có hoạt động chuyển mạch đo được. Có thể chọn tính lại nếu thiếu URAM.

  Đầu vào A12 đầu tiên của một khối đi qua hàng đợi 16 mục kể cả dữ
  liệu đang tính. Đặt chỗ trước khi đọc x. Ghi A và chuyển tiếp cùng mã
  theo nhãn (lớp, nhóm phép, i, k). Khi mất W hoặc không thể cap, không
  tăng k phát. Dừng cấp yêu cầu mới khi hết chỗ, không dừng dữ liệu đang
  bay. Đường đọc lại dùng cùng thứ tự và căn trễ, chuyển nguồn tại biên
  k. Cần đưa yêu cầu của đường kế trước khi hết 12 nhịp đuôi hoặc phải
  chèn nhịp trống. Không tăng hai lần khi một mã vừa được ghi vừa cấp.
```

```{=html}
B  ·  Lịch có thể kiểm tra  ·  hình 4, 8, 13, 15–18

Đếm phát toán hạng khi đủ dữ liệu, chưa tính cap cuối hay đổi chế độ

  Phép         Chung             T=512, C=57     T=1,2,3
  Q/K/V        15·576C             492.480         2.880
  O             9·576C             295.488         1.728
  Gate/up      48·576C           1.575.936         9.216
  Down          9·1536C            787.968         4.608
  Tổng                           3.151.872        18.432
  LM cuối     256·576              147.456       147.456

  Không gồm attention, embedding, chờ hệ số, lưu KV hay phần vỏ.
  Với T=512, một lượt RMSNorm tuần tự 576C=32.832 nhịp (109,44 µs
  ở 300 MHz). Với T=1 là 576 (1,92 µs). Đây là thời gian phát của
  lượt riêng có thể bỏ khi nối thẳng. Nếu lượt đó đã chồng lấp, không
  được trừ nguyên số này khỏi thời gian chạy. Giữ tần số như nhau.

Các mốc đề xuất tính từ lần lấy một mục, chưa tổng hợp

   0…7    Đọc R cũ và hệ số, PP 9 làn đổi thang, RNE rồi chặn.
          Nhận cùng lúc cả cột. Giữ cả chín mã trong thanh ghi cục bộ.
   8…12   O/down nhân hai phía với M16, căn guard. Gate gửi năm cặp
          địa chỉ sang hai cổng LUT. Up lấy 108 bit và chia ba lượt
          nhân ba cặp Y,U (bỏ làn trống). Gắn M,s theo kênh lúc lấy mục.
  13…17   O/down cộng, RNE và chặn S16. Gom kết quả gate sau trễ BRAM.
          Up ghép các tích đã nhân M16 và làm tròn riêng từng làn.
  18…23   Bình phương và cộng trong DSP, căn trễ nhãn, gom chín mã.
     24   Ghi đệm SiLU hoặc đưa mục sang FIFO ra. Với residual, sau
          cột cuối thêm ba nhịp ghép ba nhóm và cộng với tổng trước.
          Giả thiết FIFO cho đi thẳng khi rỗng. FIFO đăng ký thêm một
          tầng sẽ dời mốc ghi. Chỉ công bố x sẵn sau xác nhận ghi cuối.
          Nếu tổng xong sớm, cho tính u nhưng chưa cho đọc x.

  Nghịch căn nhận từng token theo thứ tự. Có thể xếp 0…5 cho Q·M_t
  và cộng tích từng phần, 6…10 cho dịch có RNE, epsilon và đếm bit,
  11…15 cho m và đọc bảng, 16…18 cho nhân trừ và 19 cho RNE của
  R192 hoặc P512. Với N64, nhịp 16…20 cho ma và b, 21…23 cho u.
  Trễ mục tiêu 20 và 24 chỉ để so với cùng đường trước m. Đường
  cấp dự kiến 0…3 đọc RAM và xoay, 4…6 cho H, 7…9 cho ghép Z, 10…11
  cho RNE và chặn. Dịch lớn có thể cần thêm tầng. Với 9 token cùng
  hoàn tất, giữ 9 tổng trong thanh ghi và đưa lần lượt vào 1 đường
  vô hướng. Khoảng cách đến đợt kế ít nhất 576 nhịp. Một bộ lặp có
  I=20 cũng đủ tốc độ trung bình nhưng làm token thứ chín muộn thêm
  152 nhịp. Trường hợp ấy nên tính trước trong lúc mảng bận.

Mốc sau cap cuối, khi không bị nghẽn

  D=4 của §4.4.3 cộng hai nhịp nhóm và hai nhịp nắn lệch → xả 8…71.
  Residual ghi 32…95. Cột 63 vào mạch tổng ở 95, Q sẵn 98. Hệ số
  nội suy sẵn ở 118…126. Chờ mọi token của khối đầu, rồi cộng 12
  nhịp cấp. T=1/2/3 → 130/131/132. T=4…9 → 133…138. T=10…512 →
  108 do khối 0 đã có hệ số, chỉ chờ hết ghi ở 95 rồi đọc ở 96.
  LM ưu tiên token cuối ở 98, đợi đổi row_en hoặc chế độ nếu có.
  t=130 lớn hơn mốc rỗi t=72. Không cộng hai mốc tuyệt đối với nhau.
  N64 chậm hơn 4 nhịp trong lịch này nếu phải chờ hệ số khối cuối,
  cùng mốc 108 với C>1. Trên một lớp decode có 18.432 nhịp phát
  Linear, giảm 8 nhịp ở hai ranh giới chỉ tương đương 0,043%.
  Không dự báo tăng tốc nếu thời gian chờ đã bị che bởi tải W.

  Lựa chọn làm trước, chỉ cho C>1 giữa O→gate và down→Q
  Gọi K=576 hoặc 1536, cap áp cuối ở −K. Khối 0 đủ u muộn nhất ở
  −K+130 kể cả khi dùng N64. Đọc x và gamma của 128 kênh đầu từ −K+160 đến −K+287.
  Ghi A sau 12 nhịp. R cũ được đọc ở −K+8…−K+71 và +8…+71.
  Từ 0…127 đọc A cũ, phát ở 4…131. Từ 120…567 đọc x[128…575],
  phát ở 132…579 và ghi A. Cổng A12 đọc và ghi độc lập. Các yêu cầu
  x và A chồng lấp nhưng không tranh RAM. Dùng thanh ghi căn trễ hoặc
  hai hàng đợi có nhãn. Khối 1 cần x sớm nhất ở 568, sau 130.
  Cho phép đọc đón ở cap, trước khi nhận mô tả kế, đòi hỏi lệnh nhìn
  trước, dữ liệu W và gamma kế sẵn cùng chế độ. Nếu thiếu, chờ xác nhận
  từng vùng và quay lại lịch thường. Số 4 là mốc có điều kiện, không phải
  ngưỡng bắt buộc. Tại T=512, 2·(108−4)/3.151.872 ≈ 0,0066% số nhịp
  phát Linear. Tại T=10 là 0,188%. Chưa đáng ép vào thiết kế đầu tiên.

Giao thức chống nghẽn

  Giữ 64 chỗ tại cap khi free≥64 sau khi trừ chỗ đã hứa. Từ nhịp 8
  đẩy đủ 64 mục, giảm số đã hứa tương ứng. Chỉ pop khi đủ nhãn,
  hệ số, đúng pha, tài nguyên nhận được và n_ra+n_giữ<32. Đặt chỗ
  trước cho mọi mục, kể cả gate. Khi rời ống, chuyển chỗ giữ thành
  mục ra hoặc trả ngay nếu ghi nội bộ. Giữ nguyên thứ tự giữa các pha.
  Đổi sang PP khác độ trễ cần chờ đuôi hoặc phân xử theo nhịp về.
  Chỉ chặn lần nhận mới. Dữ liệu đang xả và phép đã nhận luôn đi hết.

  Đỉnh trước lấy đối với một đợt cô lập là 64−ceil(63/I). Với I=1,5,9
  lần lượt là 1,51,57. Hàng đợi đầu ra tính cả dữ liệu đang bay. Ở I=3
  có tối đa tám mục đang bay trong lịch không chặn. Bộ ghép từ riêng.
  Từ cap, lần ghi cuối của gate I=5 ở 347, up ở 221, O/down ở 95.
  Một cổng I=9 phù hợp mức trung bình. Khi up đã tới ở 584, cột gate
  cuối chỉ sẵn ở 599, nên phải đợi. Hai cổng là chế độ sẵn của RAM.

  Mỗi cột up chờ đúng cặp. Không cho gate mới chiếm đệm khi up trước
  còn việc. Nếu không, thử chặn dài có thể làm sai thứ tự hoàn tất.
  Bộ ghép tiếp nhận cả cột cùng lúc. Đến biên sáu ô hoặc cuối tile,
  chỉ lấy cột khi ghi được cả từ. Không nhận trùng sau nghẽn. Trả
  chỗ FIFO khi đã chuyển quyền giữ mã. Xóa cờ hợp lệ, số giữ và
  nhãn dở khi reset, vô hiệu cả lượt nếu hủy theo giao thức của lõi.
  Chặn vô hạn cho phép mảng dừng tại cap. Không thể bảo đảm tiến triển
  nếu đích không bao giờ nhận. Khi chạy tiếp, ưu tiên tháo nghẽn đầu ra
  và nạp hệ số còn thiếu, không chờ sang lớp mới để nhả RAM cũ.

  Kiểm mô phỏng sự kiện chỉ cho O/down, gate/up và lịch đọc nêu trên.
  Quy ước lấy trước khi chốt mức FIFO ra cuối nhịp, không ghi nửa từ.
  Không mô phỏng giao thức AXI, tính toán PE hay toàn bộ bộ điều phối.
```

```{=html}
C  ·  SiLU, ghép gate và up, cấp down  ·  hình 9–18

1. Cùng hai kết quả tra mỗi nhịp

  Địa chỉ x+2048 tạo bằng đảo bit dấu của S12. Với thuật toán gốc,
  33 mốc có miền −2840…2841. Không cắt mốc về S12. Duyệt bằng dấu ≥
  từ trái sang phải khi tạo bảng. Miền giữa có 32 đoạn, |A|,|β|<2^24.
  |xA+β| < (2048+1)·2^24 < 2^36, S37 đủ. Tử nhánh dương vừa S36.
  Đổi quy tắc tại mốc, làm tròn trước cộng hoặc thay Y[2048] bằng 0
  đều có thể phá đối chiếu. FastContractRuntime._silu đã tạo bảng mã
  trên CPU. Đối chứng dùng ContractRuntime._silu và tự sinh lại từng
  đoạn bằng vòng quét số nguyên, không chỉ so hai lần tra cùng bảng.

  Phương án           Tạo và lưu                          Nút thắt
  PWL trực tiếp       2×(33 so S13, mã ưu tiên, chọn     Chuỗi chọn lớn.
                      hệ số, 1 DSP, dịch và bão hòa).   Chia ống cây 6 mức
                      B lưu riêng, A kèm s, β riêng.     cần bản đọc đa tầng.
  PWL sinh tại chỗ    Cộng A mỗi bước. Đặt lại tử từ    4096 nhịp một làn,
                      xA+β ở mốc, chuẩn bị trước.        hoặc 2048 hai làn.
  Bảng thô            6144 B/lớp = 1536 từ. 30 lớp       Đọc 2 cổng, 2 BRAM36
                      dùng 180 KiB logic. Tách độc lập   cho mỗi lớp thường trú.
                      từng lớp tốn 60 BRAM36.            Tải thêm nếu nạp trễ.
  Mốc mỗi 8 mã        512×26 bit = 416 từ đóng liền.     Một BRAM36 TDP.
                      S12 đầu, 7 bước U2. Địa chỉ cao    Hai cây cộng tiền tố
                      chọn từ, thấp chọn số bước.        S13, thêm tầng chọn.
  Nén U2 rồi bung     257 từ/lớp. Cộng dồn 2 làn S13,    2 BRAM36 TDP.
                      không nhân khi giải nén hay tra.   Không cộng lúc tra.

  Có thể ghi trực tiếp 512 từ nhóm 8 sau khi giải mã U2. Bản 416 từ
  ở trên là cách đóng gói thay thế. Nếu thay nguyên 257 từ trong khối
  36 KiB, 416 từ sẽ vượt 104 từ. Nếu chỉ cần tiết kiệm một BRAM36,
  cân nhắc đóng gói nhóm 8 trên chip sau khi nạp U2. Đo lại trễ PP.
  Với hai LUT hai cổng ghép ngang, ghép 9+3 bit cho mỗi trong hai địa
  chỉ, cho phép hai lần đọc cùng địa chỉ. Hai nửa chỉ ghi địa chỉ khác
  nhau trong lúc chuẩn bị, cấm tra đến khi đã ghi xong.

  Định dạng U2 đề xuất cho lớp
  Từ 8896+floor(i/16), bit 2·(i mod 16) trước, 0≤i<4096. Các mã i=0,
  2048 để 0, bỏ qua lúc bung. Từ 9152 chứa Y0 tại [11:0] và Y2048 tại
  [27:16], phần thừa bằng 0. Cộng mã đã trừ 1 cho nửa âm, nguyên mã
  cho nửa dương. Phần mềm kiểm miền, đối chiếu khứ hồi, xác nhận lớp và
  phiên bản. Không quay vòng chênh lệch. Không giả định mô hình mới vừa U2.

  So sánh nội suy số nguyên giữa các mã đã làm tròn, mốc tại 0,8,…,4088,
  4095. Khoảng cuối chỉ dài 7. Lệch 10.800/122.880 với PWL, 10.647 với
  bảng hàm thực. Không đưa nội suy hay phép đối xứng vào đề cử vì vừa
  mất mã vừa cần tính khi tra. Đây là kiểm tra khả năng nén chính xác,
  không có kết luận về PPL cho hai cách đó. Gom sigmoid riêng rồi nhân
  x hoặc gộp luôn up chưa qua RNE là thuật toán khác. Tra cặp gate/up
  đầy đủ cần 2^24 địa chỉ, đã 24 MiB cho đầu ra 12 bit trước khi tính
  khác biệt hệ số theo kênh. Chọn tra một chiều, nhân chính xác hai S12,
  giữ đủ S24 rồi S40 trước RNE. M_j trong 32768…65534.

  Bảng sinh từ hàm thực. Ở mỗi lớp, với x S12, z=x·δ_gate, lưu
  Y[x+2048]=sat_S12(RNE((z/(1+exp(−z)))/δ_silu)). Máy chủ sinh
  bằng FP64, phần cứng chỉ tra mã đã lưu. Mốc PWL32 và cách mới
  dùng cùng thang vào, ra và hai cổng. Chênh 8.243/122.880 mã, cực
  đại 1. Đối chiếu độc lập cả 30 lớp bằng Decimal 60 chữ số trên
  thang nhị phân thực lưu trong artifact cho cùng mã với math.exp.
  Ở đây Decimal là phép kiểm chéo, không chứng minh cho mọi scale.
  Nếu dùng bảng này, chính mã bảng là chuẩn, không dùng lại hệ số
  PWL để tái sinh. Giữ thuật toán và định dạng tệp tách biệt với U2.

  Sàng lọc giảm bit. Với một biên x đã lượng tử, đặt b=8…11 và
  h=2^(12−b). Thử h·sat_Sb(RNE(x/h)) thay x, giữ nguyên ba biên
  còn lại. Bộ thử 30×32×1536 mã tất định giống check_codes, có
  up cực trị, không lấy từ selection. Đếm mã tích cuối khác mốc
  12 bit tương ứng. Đây là mô phỏng mất mã khi thu hẹp, không
  hiệu chuẩn lại, không gộp hai bước RNE, không dự báo PPL.

  Y        b    chỉ gate     chỉ up     chỉ Y    chỉ tích
  PWL      8     398866      417266     768423     997487
           9     316176      325780     703223     946413
          10     232729      237455     586089     840925
          11     142090      145422     388477     628582
  Hàm thực 8     399097      417440     774882    1003829
           9     316610      325747     709338     952549
          10     232515      237606     591889     845616
          11     141973      145593     393459     632119

  Không đề cử giảm bit cho đường này. S8…S11 không đổi số tile MAC
  W8, không giảm số DSP khi giữ một phép nhân mỗi làn. Đệm cặp 9×8
  vừa một cổng 72 bit thay cho hai khối, nhưng cần đổi mã Y. Hạ
  gate còn 11 bit có thể bớt một BRAM36 tra, mất chỉ số. Một lớp có
  tới 2049 kết quả SiLU hàm thực khác nhau, vượt 2048 mã. Với quy
  tắc không cắt mã qua từ, 64 cột cần 8,8,10,11 từ ứng với S8…S11.
  Dù ép P xuống 8 hay 9 bit chỉ cần 10944 từ/bank, Q và context
  vẫn cần 12312, quá ba URAM đúng 24 từ. Không tiết kiệm URAM nếu
  giữ nguyên bố trí chú ý và không tách đuôi sang BRAM. Không loại
  trừ hướng đó cho cấu hình bị giới hạn URAM. Cách ghép 6 mã S12
  giữ đúng mã, giảm ngay một phần ba số URAM của P so với ô 16 bit.
  Tương tự, bỏ RNE của up phải mang tử PP rộng đến 46 bit vào phép
  nhân với Y, tiếp tục nhân hệ số kênh. Không giảm số lượt xả, ghi
  hoặc đọc. Trộn hệ số không loại bỏ quy tắc xử lý khi up bão hòa.

2. Nạp đồng thời với chạy

  Giữ 5824 từ đầu và để nguyên 384 từ của đề xuất chú ý. Không sử
  dụng lại phần đệm khi chưa định phiên bản. Với gamma và tích, lưu
  [24:0] M bù hai và [31:25] s bù hai theo §3.1.5. Tại 9153…9160
  đặt liên tiếp các cặp trái/phải cho O, trái/phải cho down, to_t
  và epsilon cho input_layernorm, to_t và epsilon cho post_attention.
  Epsilon dùng từ nguyên, không giải như cặp nhân dịch.
  Khối toàn cục thêm 576 từ gamma cuối, một to_t, một epsilon và
  bảng nghịch căn dùng chung cho mọi lớp. Với R192, 192 từ U32
  cộng 578 từ là 3080 B, vừa một trang 4 KiB. P512 dùng 2048 B, cộng
  578 từ là 4360 B trước khi căn. Nếu nạp từ DDR riêng và căn 4 KiB
  thì vượt một trang 264 B. Đề xuất ROM cố định chung ở BRAM18,
  phiên bản và mã băm gắn với golden. Nếu dùng N64, 64 hạt U16
  (128 B) mở rộng khi nạp hoặc nạp 192 cặp 64 bit (1536 B). Ngay
  cả khi so 2048 B với 128 B, phần tăng chỉ xuất hiện một lần.
  Toàn bộ là ảnh của bộ đóng gói phần cứng. Không thay các tệp gốc.

  Mỗi nửa hệ số nằm trên BRAM riêng. Nửa chạy dùng cổng A cho PP,
  B cấp gamma hoặc bung U2. Đọc vô hướng vào thanh ghi trước pha dùng.
  Với up tách, địa chỉ cột c có đoạn 48+3p+g và 97+3p+g. Cộng 49
  dịch bốn bank theo vòng chín, hai bộ ba không giao nhau. Chung chỉ
  cần hai bank. Gamma có thể trùng bank A vì dùng cổng B. Dùng cả
  hai cổng thật sự của BRAM, cập nhật quy định một đọc tại §3.2.5.
  Chế độ chung, sau Q tile 0 cả C khối, gamma đã dùng xong. Tách thì
  sau vòng Q đầu là đủ. Chép hai mốc, đọc 8896+r và 9024+r vào hai
  thanh ghi 32 bit cho r=0…127. Có 16 nhịp để lấy cặp kế. Giải nén
  2048 nhịp cộng khởi động và đuôi, trong ít nhất 2304 nhịp còn lại.
  Nếu cần cổng B cho việc khác, hoãn và bắt buộc chờ table_ready[l].

  512 bit DDR là 16 từ hệ số liền nhau, có thể cùng một bank.
  Không giả sử ghi 16 từ vào một BRAM trong một nhịp. Một lựa chọn
  là vùng tạm 4 KiB, 8 BRAM36 đặt ngang, nhận từng yêu cầu 4 KiB
  rồi ghi tuần tự 1024 từ sang nửa còn lại. Với 9 yêu cầu, riêng
  ghi tốn 9216 nhịp. Giới hạn một yêu cầu loại này đang chờ, nhường
  DDR cho W khi tháo vùng tạm. Nếu mỗi lần mất 300 nhịp rồi nhận
  liên tiếp 64 nhịp, 9·(300+64+1024)=12.492 nhịp, chưa tính phân xử.
  Đây là ví dụ định cỡ, không phải bảo đảm dịch vụ bộ nhớ. Thêm vùng
  tạm này sẽ nâng 103 lên 111 BRAM36. DMA phần 5 còn mở, phải kiểm cả
  hồi đáp W, cấp LM và độ trễ chuyển lớp trong một vết truy cập chung.

  Cần 8896+1536+8=10.440 từ nếu truyền bảng S12 thô. Làm tròn 4 KiB
  thành 44 KiB. So với 36 KiB tăng 8 KiB/lớp hay 245.760 B/lượt,
  tương đương 14,2…18,3 µs thời gian dịch vụ ở 17,3…13,4 GB/s.
  Dùng U2, bảng không làm tăng DDR so với PWL nếu cùng lấy khối 36 KiB.
  Máy chủ lưu 30 bảng U2 là 30.840 B logic. Không tính tiết kiệm hai lần.

3. Khi nào giảm được lưu trữ FFN

  Duy trì hai vùng W riêng trong DDR, mỗi tile 36 KiB, truy cập theo
  cặp chỉ thay bộ sinh địa chỉ đọc trên chip. Với C>1, đặt hai địa chỉ
  gốc trong vòng 4608 từ, tua lại theo i, trả sau lần dùng cuối. Một
  cổng đọc 512 bit là đủ vì G và U không phát cùng lúc. Giữ chỗ cho
  DMA theo số byte còn sống và yêu cầu chưa về. Nếu không thể tua lại,
  lịch nháp giữ cả SiLU của j, 3648×108 bit gồm hàng đệm ở T=512,
  có thể dùng 12 BRAM36 dạng 4096×9. Đề xuất giữ 64×108 bit, hai
  BRAM36 dạng 512×72. Với C=1 không cần ghim cặp. Khi tách giữ đọc
  tuần tự ba làn 96 KiB. Lưu đúng 3T hàng S12 theo c, mỗi nhóm một tile.

  Mô tả chung gate/up đổi loại theo tile, giữ row_en và k. Khi cap đi
  cùng k=0 của tile mới phải mang nhãn tile cũ. Nếu phải kết thúc mỗi
  lần đổi nhánh, có 48C−1 nhịp phụ (15 khi tách) so với một mô tả,
  chưa kể điều khiển. Không coi việc giảm này là lợi ích riêng của
  ghim cặp vì lịch nháp cũng có thể dùng mô tả chung.

  Down đọc theo k tăng dần. Khi chốt up cuối, các tile trước đã cung
  cấp ít nhất 1344 kênh/từng token nếu không nghẽn, còn đủ thời gian
  trước lần đọc đuôi. Có thể đọc k=0 sau cap khi sẵn, cộng trễ RAM.
  Vùng tích có cổng đọc và cổng ghi độc lập. Cấm đọc trước xác nhận
  ghi. Theo dõi số đoạn hoàn tất theo khối khi đã ghi từ cuối.
  Tách chỉ tăng số đoạn khi đủ ba nhóm. Nghẽn thì chờ chứ không
  lấy thời gian danh nghĩa làm tín hiệu hợp lệ.
  Mảng duy nhất không đồng thời làm MAC gate/up và down. Cái chồng
  được là đuôi PP của up với cấp đầu down. Ở T=512, các kênh đầu
  đã chiếm phần lớn vùng tích (1,125 MiB mã S12 thật) khi up cuối
  đến. Chia K thành 24
  đoạn để tiêu thụ ngay sẽ phải dừng down để mảng quay về G/U, giữ
  T·576 tổng S32 và khôi phục chúng. Tại T=512 là 1,125 MiB và
  23·2·1,125=51,75 MiB trao đổi nếu ghi và đọc hết mỗi lần. Còn phải
  chia lại W_down, thêm ngõ nạp tổng, chứng minh không ghi đè R.
  Trộn 32 cột G với 32 cột U cùng tile giảm tuổi thọ cặp nhưng đổi
  xen kẽ W, ánh xạ cột, đường đọc hệ số và thẻ PP. Số MAC vẫn nguyên.

  Băng thông W không thay đổi. Một chu kỳ tách rút 192 B, cần bù
  134,3…147,3 B/nhịp từ phần nạp trước nếu muốn phát liên tục.
  Với 288 KiB ban đầu đầy, giả sử chỉ W và cho dùng hết, chỉ giữ được
  khoảng 2002…2195 nhịp như vậy. Chung T=4…9 cũng thiếu băng thông
  duy trì. T≥10 đủ theo trung bình các tile cùng K, chưa bảo đảm khi
  chuyển 36→96 KiB. Nạp down sớm khi còn 216 KiB ngoài cặp đang giữ.
  Một khoảng nghỉ 138 nhịp có thể tích thêm 7963 B ở 57,7 B/nhịp.
  Cộng 8 yêu cầu 4 KiB dự phòng cần khoảng 40 KiB trống. Không phát
  yêu cầu vượt chỗ. Phải kiểm riêng độ trễ dài hơn do attention.
```

```{=html}
D  ·  Đọc bài gốc rồi đối chiếu với OS-G  ·  hình 19–20

Các tên màu xanh trên trang 2, 10 và 12 mở mã hoặc bài gốc. Số cạnh
tên bài là mã arXiv, trừ tài liệu AMD, mã nguồn và DOI. Chi phí
trong ghi chú tính lại cho TinyLLM, kể cả với công trình đo trên FPGA.

Cộng residual và đổi vị trí chuẩn hóa
  FlashInfer, include/flashinfer/norm.cuh, FusedAddRMSNormKernel
  cho thấy có thể ghép cộng và tính thống kê trước khâu nhân trọng số.
  Ở đây x phải là kết quả RNE và bão hòa S16. Không suy Q từ hai tổng
  bình phương riêng vì còn tích chéo, làm tròn và bão hòa.
  TerEffic 2502.16473, hình 4, giữ x·γ trong SRAM khi tính căn. Nếu
  giữ x·M_i chính xác trước u thì cần S40 thay S16 (thêm 864 KiB nếu
  thay cả vùng ở T=512). Thực tế vẫn cần x cho residual, thêm hẳn
  1.440 KiB nếu lưu mọi x·M. Cách này không bỏ được điểm chờ 576.
  Hybrid Systolic Array 2507.09010, (4), giữ γ phía trước rồi đưa
  nghịch căn sang thang của phép sau. QuaRot 2404.00456 và SmoothQuant
  2211.10438 gợi ý hấp thụ hệ số kênh vào W. Cần phân biệt tích số thực
  với RNE từng phần tử A12. Ví dụ ở trang 4 bác bỏ đồng nhất thức chung.
  Ngay khi dùng x S16 không nhân γ thì 576·32768·128=2.415.919.104,
  cần S33 cho cận độc lập dấu, vượt đường PP S30. Gộp γ vào W còn
  thay mã W8. Riêng LM thay một bản W phá ràng buộc khớp embedding,
  thay cả hai có thể thay mô hình. Hai bản vật lý trong nháp §3.1.4
  phải có cùng giá trị và thang từng hàng. So byte sau khi đảo chuyển vị.
  Không bỏ requant logit chung trước argmax, hòa chọn ID nhỏ hơn.
  pRMSNorm 1910.07467 và HAAN 2502.11832 giảm mẫu hoặc dự báo thống kê.
  HAAN xét cả chuẩn hóa có phương sai. Dùng cho Q ở đây là phép ngoại
  suy, cần hiệu chuẩn và chấm lại, đặc biệt khi năng lượng tập trung ở đuôi.

Nghịch căn nguyên
  I-BERT 2101.01321 dùng căn nguyên cho LayerNorm. Căn bằng Newton
  z' = floor((z+floor(t/z))/2) đòi phép chia hoặc thay bằng căn phục hồi
  theo từng cặp bit (t U70 cần 35 bước để lấy phần nguyên). Còn phải
  nghịch đảo và cân tỉ lệ. Không tự bảo toàn u của v1.2.
  Loihi 2 2503.18002 A.2.2 dùng hạt và lặp điểm cố định, số lần lặp
  khác. Kang và Wang, DOI 10.3390/mi17010084 hình 6, tách số mũ và
  bù phần trị qua bảng. Dịch để chia khi kích thước là lũy thừa hai
  không áp dụng trực tiếp cho 576. Ở đây hệ số to_t chứa luôn 1/576.
  Có thể thử viết R192 dưới dạng
  u=v_h+R(f·(v_{h+1}−v_h),10)
  nhưng làm tròn tích riêng có thể sai ở đúng nửa nếu v_h lẻ. Phải
  xét chẵn lẻ của tổng hoặc tính R((v_h<<10)+f·Δ,10) như khi đo.
  Dùng U10 cho f, S15 cho Δ, S26 cho tích cộng bảo thủ. Một DSP và
  bảng hai đầu mút. Hạt đơn, ít hạt hơn, nhiều vòng hơn cũng không
  phải thay thế giữ mã. Nếu cần giảm DSP, ưu tiên chia thời gian các
  tích hiện có trước khi đổi thuật toán.
  MIVE 2606.17781 dùng lại phép vector cho nhiều hàm. Chia sẻ hữu ích
  nhất ở đây là đổi thang embedding, rồi thử ghép các bộ nhân guard
  với đường cấp gamma. Khi chờ ghi hết, hai pha không trùng nhưng
  có thể phải bỏ phương án làm trước hoặc thêm phân xử. Chia sẻ với
  RoPE và chuẩn hóa E8 cần lịch mới, nhất là khi PP của phép trước
  chưa ra hết. Không đổi bảng nghịch căn thành bảng chia của Softmax.

  Sür và Öztürk, LightningRMS (GLSVLSI 2026). Tóm tắt của tác giả
  mô tả hai bộ điều khiển luân phiên, tách tích lũy và chuẩn hóa.
  https://research.sabanciuniv.edu/id/eprint/54340/
  Áp dụng nguyên lý cho các khối token khác nhau. Không chuyển kết
  quả tốc độ hay phép nghịch căn dấu phẩy động sang mã nguyên ở đây.

  de Dinechin, Joldes, Pasca và Revy, Multiplicative square root
  algorithms for FPGAs, phân tích đánh đổi giữa truy hồi chữ số và
  đa thức khi có bộ nhân phần cứng. Đối tượng chính là căn bậc hai.
  https://perso.univ-perp.fr/guillaume.revy/publications/files/pdf/DiJoPaRe10.pdf
  Iştoan và Pasca, Flexible fixed-point function generation for FPGAs,
  xét trực tiếp x^(−1/2), chuẩn hóa và các kiểu xấp xỉ theo miền.
  https://www.bogdan-pasca.org/resources/publications/2017-ARITH-FXPGEN.pdf
  Mốc ở đây đã phải tìm k để đổi thang cuối nên giữ chuẩn hóa theo
  chẵn lẻ số mũ. Đa thức bậc hai giảm số đoạn nhưng thêm một tầng
  nhân hoặc cổng cho bình phương. Khi một BRAM18 đã đủ cho P512 và
  sai số sát U14, chưa có lý do tăng bậc. Hai miền và hiệu chỉnh
  trong A là phép thử tự thiết kế. Không gán các con số đó cho bài báo.

SiLU, hệ số và cách ghép
  Mốc gốc fit trên 4097 điểm rồi tối ưu sau lượng tử hóa (§9).
  Flex-SFU 2305.04546 cho phép tìm mốc không đều bằng cây nhị phân.
  NLI 2602.02988 dùng quy hoạch động chọn điểm cắt, GQA-LUT 2403.19591
  đưa làm tròn vào đột biến khi tìm hệ số. Nếu cần S16 trở lên, cân
  nhắc tối ưu trên mã nguyên sau RNE, dùng phân bố từ calibration,
  đánh giá độc lập trên selection. Không dùng selection để fit.
  GRAU 2602.22352 thay độ dốc bằng lũy thừa hai và ghép requant. Với
  độ dốc âm gần cực tiểu phải giữ dấu. Không hấp thụ đổi thang tích
  vào A_j vì còn Y S12 và up chưa biết. TriGen 2602.12962 khai thác
  đuôi gần ReLU và ghép phép ở đầu ra mảng. Li 2502.10659 hình 5C5
  tính x/(1+exp(−x)) rồi nhân up. Hợp lý nếu đã có tài nguyên hàm mũ
  cùng thang. Softmax dùng hiệu S8 theo head, không cho sẵn sigmoid
  S12 theo lớp. Nepveu 2611.40175 tr.12 thử Swish trong MLP, không
  suy PPL cho mọi hàm hoặc cho TinyLLM từ phép đo đó.
  FlightLLM 2401.03868 ghép Linear, SiLU, phép từng phần tử trong
  luồng ánh xạ. Tile-Level Activation Overlap 2607.02521 chồng kích
  hoạt với tải tile up trên GPU. OS-G dùng PP khi mảng đang nhân up.
  Không có hai mảng độc lập. CompressedLUT 2609.36634 khai thác cấu
  trúc giữa bảng con. U2 ở đây dựa vào chênh lệch hai nửa bảng đo
  trong 30 lớp, không yêu cầu mạch giải nén ở từng lần tra.

E  ·  Bố trí, chia sẻ và mở rộng  ·  hình 17, 18, 23

  Ba RAM tách rời R (residual), A (A12), P (tích FFN). Mỗi vùng có 9
  bank. Với t là token cục bộ, k=64j+c, i=floor(t/9), dùng như sau.

  R    b=(t+3j+c) mod 9, ô=576i+k. Bốn ô 16 bit trên một từ. Xoay
       theo c để nhận cả ba nhóm đồng thời, kể cả khi đọc R cũ rồi
       ghi R mới. Mỗi bank có 8208 từ, 8192 từ trong hai URAM và
       64 ô cuối trong một BRAM18. Cân trễ nhánh BRAM. Duy trì ô
       S16 và ghi theo byte. Cần kiểm tra kích hoạt byte và bit
       parity theo cấu hình URAM, không coi chín byte là chín ô S16.
  A,P  b=(t+3j) mod 9, từ a=11·(i·K/64+j)+floor(c/6), K=576,1536.
       S12 bù hai ở bit 12·(c mod 6) đến 12·(c mod 6)+11. Khởi động
       lại bộ đếm ô theo từng tile, không lấy k mod 6. Từ cuối chỉ có
       4 mã thật, hai ô trên ghi 0. Dùng đủ 72 bit URAM khi tắt ECC.
       Ghi nguyên từ vì một mã S12 sẽ cắt ngang ranh giới byte.
       Đặt cổng đọc trước cổng ghi, cấm cùng địa chỉ chưa xác nhận.

  Với khối 9 token, xoay bank theo 0,3,6. Khi tách P, t=r, j=3p+g
  nên b=r+3g, không trùng nếu r<T≤3. Mỗi nhịp chỉ có một mục hợp
  lệ tối đa 9 mã. Ghi A chỉ một lần cho mỗi token thật rồi phát lại
  T mã cho ba nhóm. LM chọn đúng t cuối, không mặc định t=0.
  Không tạo bản sao A cho từng nhóm. Khi đọc theo k tuần tự, phát
  trước yêu cầu đọc từ kế để cấp đủ sáu ô liên tiếp, cuối tile còn
  bốn ô. Từ cuối và từ đầu của tile sau độc lập. Khi nghẽn, giữ mã
  chưa tiêu thụ và đặt chỗ cho mọi từ đang đọc. Đánh dấu cả tile
  sẵn khi c=63 đã ghi, không đánh dấu ngay lúc nhận c=63 vào PP.
  Nếu cổng đặt thêm thanh ghi, dịch cả mốc xác nhận và tín hiệu sẵn.

  Không dùng chung thanh ghi ghép A và P. Mỗi bên giữ 9×60 bit nếu
  ghép thẳng mã thứ sáu, tổng tối thiểu 1080 bit dữ liệu cho hai bộ.
  Hai thanh ghi đọc 9×72 dùng luân phiên cần 1296 bit nếu tách khỏi
  thanh ghi RAM và dùng chung ở cạnh trái. Độ rộng dây đọc vật lý
  tối đa 648 bit, chỉ 108 bit S12 hữu ích cấp mảng mỗi nhịp. R vẫn
  đọc và ghi đồng thời 144 bit hữu ích. Up tách cần tới 6×32 bit
  hệ số, có thể thêm 32 bit gamma khi cấp A. Với T=512, một lượt
  ghi/đọc A thật là 512·9·11=50.688 từ 72 bit, một lượt P là
  512·24·11=135.168 từ. Ghi và đọc lượng dữ liệu này theo số lượt
  hình 18, không suy tổng điện năng chỉ từ số từ.

  URAM theo số từ một bank. R=8208, A=5643, P=15048. Tổng 18+18+36,
  cộng 192 của KV thành 264. Bản dùng ô 16 bit cả ba vùng cần 282
  URAM và thêm 9 BRAM18 so với cách này. P khi chạy chú ý vẫn dùng
  cách bố trí Q và context cũ với b=(t+k) mod 9, bốn ô/từ. Gốc Q=0,
  context=4104 từ, kết thúc ở 12312 từ, vừa bốn URAM. Phải đợi O
  đọc xong và hết yêu cầu còn bay trước khi ghi P theo địa chỉ mới.
  Khi quay về chú ý cũng phải đợi down nhả vùng. Không đổi KV.
  Việc bổ sung bộ ghép và xoay cần kiểm sau đặt nối. Không suy cải
  thiện tốc độ từ giảm số RAM.

  Embedding có hệ số ở sau 576 byte. Giữ hàng chờ từ cuối của bản
  ghi 640 byte rồi dùng lại chín làn đổi thang. Để liên tục trong
  một tile, cấp 7 lượt đủ 9 kênh và một lượt 1 kênh, 72 nhịp/token
  trước đuôi. Tích lũy theo làn rồi ghép 9 phần cho cùng token,
  không dùng trực tiếp quy tắc một token mỗi làn của O. Chỉ số c
  đổi 0…63 nên không xung đột ở bước ghi. Có thể giữ hai hàng để
  nạp trước. Với luồng chín kênh này cần bộ ghép tổng riêng hoặc
  dùng lại cây cộng tách qua nhiều nhịp. Đây là lịch khả thi theo
  bank, chưa kiểm băng thông và lịch DMA của đoạn embedding.

  Ước lượng DSP theo UG579, nhân có dấu 27×18. U40 tách 17+17+6,
  U24 mở bằng 0. U18×U28 tách phía U28 thành 17+11. S30×S25 tách
  phía S30 thành 17+13. Dùng LUT cho cộng rộng và guard ngoài DSP.
  PP nền 9 làn S30×U16 ước 18 DSP, mảng 576. Thêm 64 là 658 so với
  2280 giả định một SLR, chưa phải tổng accelerator. Có ba điểm cân nhắc.
  • Nếu chỉ dùng ba làn cho residual, 9 thay 27 DSP. Xử lý 3 lát
    mỗi cột, giữ tổng riêng từng làn. Cố định I=3 làm cột cuối muộn
    thêm 126 nhịp, vẫn đủ trung bình nhưng tăng khoảng chờ khi decode.
  • Tái dùng PP cho P·M vì S24 vừa S30 và s=20…27. PP nhận cột up
    ở 0,3,6,… Nếu gom lại chín tích, có thể dành một trong hai pha
    trống cho lần nhân thứ hai, tiết kiệm ba DSP. Phải chứng minh
    pha trở về khác 0 mod 3, giữ hệ số, nhãn và cờ chỗ ra riêng,
    chặn chuyển pha tới khi trả hết. Dễ tạo cạnh tranh ở đầu PP.
  • Tổ chức 64 hàng ×9 bank ×(40+19) bit cho Q và (u,k), 531 LUT6
    nếu một LUT làm 64×1 và truy cập đúng pha. Ghi u theo từng bank,
    đọc khối khi cần rồi chốt tại chỗ. Tránh vừa đọc vừa ghi một địa
    chỉ, có thể cần nhân bản nếu thêm cổng. Nếu tổng cục bộ ra khỏi
    DSP cần 333 FF. Đệm cấp 16×144 bit là 2304 FF nếu bằng thanh ghi.
    Còn bộ xoay, điều khiển, mặt nạ, nhãn, độ trễ RAM, dịch lớn và
    cộng S54. Không suy tổng LUT/FF, công suất hay Fmax từ các số trên.

  Muốn giữ 3,33 ns cần chốt đầu ra RAM, tách cây đếm bit và dịch,
  chia tầng cộng tích, nhân bản thanh ghi điều khiển theo cụm DSP.
  Nếu trễ PP vượt 32, tính lại n_giữ và đỉnh FIFO, không lấy lịch
  I=1 làm mặc định. Đo cùng ràng buộc, cùng vùng đặt và cùng vết
  chặn cho các biến thể trước khi kết luận theo D04.

  Mở rộng với D,H,Tmax. Độ rộng Q là ceil(log2(D·2^(2b−2)+1))
  với b bit có dấu. Biên dịch lại 1/D, kiểm t,k,s và chiều rộng
  MAC theo H. Ở 9 hàng, R cần ceil(Tmax/9)·ceil(D/4) từ/bank.
  A, P cần ceil(Tmax/9)·ceil(K/64)·ceil(64/floor(72/b)) từ/bank,
  K=D hoặc H với b bit một mã. Kiểm cả pha dùng chung khác của P.
  Giữ cặp tốn 2·64D byte W8, còn đệm SiLU 9·64·b_y bit. Một tile
  không còn vừa vòng khi D lớn. Đổi kích thước tile hoặc trả về
  lịch giữ T token. Với b_g bit, bảng đầy đủ tăng như 2^b_g·b_y.
  D hay H không chia hết cho 64 hoặc số tile không chia hết cho 3
  cần mặt nạ kênh, tổng theo số thực, kiểm lại lịch xoay bank,
  hệ số, cổng và cấp W. Nháp §1.3 vẫn giới hạn cấu hình hỗ trợ.
```

```{=html}
F  ·  Kiểm chứng và quyết định  ·  hình 21–24

Các biên có tên trong config.formats, thêm model.layers.{l}. cho hàng có *
  model.embed_tokens.output           sau đổi thang hàng, trước mở rộng dấu
  *self_attn.o_proj.output            sau PP, trước cộng
  *residual_after_attention           dữ liệu ghi R, đồng thời vào bình phương
  *post_attention_layernorm.output    A12 cấp gate/up, gồm lần cấp thẳng
  *mlp.gate_proj.output               x trước tra LUT
  *mlp.silu_output                    Y ghi đệm cặp
  *mlp.up_proj.output                 U trước nhân
  *mlp.gate_product                   tích sau chặn, khi ghi P và cấp down
  *mlp.down_proj.output               sau PP, trước cộng
  *residual_after_ffn                 dữ liệu ghi R
  *input_layernorm.output            A12 cấp Q/K/V
  model.norm.output                   A12 cấp LM ở token cuối
  lm_head.output                      sau đổi thang chung, trước argmax

  Theo D05, bộ kiểm tra dựng tensor theo nhãn tại nơi bắt tay thành công,
  bỏ làn đệm, kiểm không mất, không trùng, kể cả khi ghép nhiều mã mỗi từ.
  Dùng điểm lấy tín hiệu bên trong testbench, không thêm cổng ghi DDR.
  Q,t,k,m,j,b,u,H,Z và YU trước requant chỉ để khoanh lỗi. Golden số
  học không phụ thuộc lịch. Dùng cùng mã W, LUT và hệ số. Chưa triển
  khai golden sản phẩm. Thử sau cần reset giữa lượt, token 0/511, cache
  sát giới hạn, chặn trước và sau cột 63, thiếu W một nhóm, sai nhãn,
  mốc PWL, nửa chẵn/lẻ, nạp lại và hòa logits.

Thực nghiệm trên CPU
  Check_codes tự chia tích, ghép ba tile, RNE bằng công thức số nguyên,
  đối chiếu hàm runtime. Với m, đối chứng là biểu thức §6.2 dùng trực
  tiếp bảng gốc và round_shift. Mỗi norm dùng 7 vector định trước và
  16 vector giả ngẫu nhiên seed 576. 61 bộ to_t và gamma thật. Đối số
  source_format chỉ được dùng để kiểm axis vô hướng trong _rms, dùng
  định dạng đại diện cho S16. Max t quan sát 454532908431633270188,
  69 bit, không thay cận U70. Residual dùng hoán vị các giá trị phía
  phải thay vì tích Descartes. Tích dùng 32 hàng tất định mỗi lớp.
  Kiểm bit cục bộ có cả giá trị cực trị, không phải phép chứng minh
  vét cạn mọi cặp S16 hay toàn không gian vector.
  joint.py so logits của BitPath với ContractRuntime, 11 vị trí,
  chạy toàn chuỗi và hai độ dài prefill 3/10. Cả ba khớp. KV cũ giữ
  nguyên. Bước này dùng lại đường Linear và chú ý của Fast Eval, đổi
  riêng cách nhóm Q, mở rộng bảng hạt, tách tích và khôi phục Y.
  audit.py đối chiếu từng biến thể được chấm với lớp kế thừa
  ContractRuntime, cùng chuỗi 11 token, ba lần xuất logits như trên.
  Nghịch căn P512 được sinh độc lập từ các đoạn trong sweep.py,
  R192 dùng nút Decimal và RNE trên tổng, SiLU dùng Decimal 60 chữ
  số. Tách các mã được chọn để tránh dùng cùng một hàm với Fast
  Eval. Mỗi biến thể so 3×11×49152=1.622.016 mã, không lệch và
  giữ cache cũ. Các lớp vẫn dùng chung bộ mã, trọng số và những
  toán tử còn lại của hai runtime. Không suy ra bao phủ mọi đầu vào.
  verify.py giải mã từng từ P512, kiểm hệ số sinh độc lập, quét
  toàn bộ m và kiểm số mã lệch với chuẩn U14. Đối chiếu 122.880 ô
  SiLU từ hàm thực. table8.py kiểm cả hai bảng ở cách nén nhóm tám.
  Đề xuất dùng cùng cách sinh bảng cho 30 lớp.

  Dùng Softmax D·E8 đã chốt, RoPE16 hiện hành, cả khi chấm riêng
  và ghép. Xếp lại kênh RoPE chỉ tương đương khi giữ đúng thứ tự
  đầu ra, mask và scale ở O. Thay đổi mã RoPE hoặc smoothing phải
  chấm lại tổ hợp. Dành nguyên vùng 5824…6207 theo bản đề xuất chú ý.
  Quyết định về số học Softmax không chốt thay địa chỉ hay lịch nạp.

  bursts.py, seed T+576. T=1,2,3,4,9,10,511,512. Mỗi T thử 8 O,
  8 down và 4 cặp G/U khi thông và khi bị chặn. Ca chặn không nhận
  ở t<1400, sau đó từ chối xác suất 0,25 mỗi lần có dữ liệu. Kiểm
  đủ (t,k) và bank theo mặt nạ ở tám T, mọi tập bank hệ số, chờ
  với T=1…512, lịch làm trước khi không nghẽn với T=10…512.
  Giới hạn time<100000 chỉ để phát hiện kẹt. packing.py dựng và đọc
  lại cả hai RAM cho 14 kích thước, kiểm địa chỉ, đệm 0, token cuối
  và chín cổng. watermark.py xét khối cuối, cho down đọc từ nhịp 0
  nếu cấp được. Không nghẽn, up hoàn tất ở 221, không chờ dữ liệu.
  Chặn ghi tới nhịp 2000, sau đó từ chối 25%, chặn đọc ngẫu nhiên
  15%, chờ vùng đuôi 327…477 nhịp, không đọc nhầm. Mô phỏng này
  bắt đầu với các tile trước đã ghi, đếm nhịp yêu cầu đọc, bỏ trễ
  trả về. Không đồng mô phỏng AXI hay điều khiển toàn lõi.

Chấm riêng rồi ghép theo D03, D06

  Mốc v1.2 lấy từ baseline_v1.2.json. Mốc v1.1 cùng thước đo KV64
  lấy từ §14.4, chỉ để đối chiếu. Biến thể mới giữ D·E8 và RoPE16.
  Không fit lại W hoặc thang. Cách đọc tên trong lệnh và bảng số
  rms   R192, giữ PWL32        silu  N64, bảng hàm thực
  p512  P512, giữ PWL32        both  R192, bảng hàm thực
  mix   P512, bảng hàm thực
  Mốc N64 là 64 hạt và một bước Newton. Mọi ứng viên đều tra bảng
  SiLU theo lớp khi chạy. Điểm khác nhau là cách sinh bảng. Đo riêng
  xong mới đo hai tổ hợp. Giữ cả trường hợp có một phép riêng trượt
  để xét tương tác, không dùng kết quả ghép để sửa điểm đo riêng.

  Kết quả trên selection. PPL càng thấp càng tốt. PIQA càng cao càng tốt.
  Mốc         Full64   PIQA     KV64/32    KV64/448
  v1.1      23.391711    605   33.229774   16.562645
  v1.2      23.426563    612   33.049694   16.586313
  rms       23.422837    619   33.296779   16.644933
  silu      23.414275    613   33.187115   16.530357
  p512      23.463002    604   33.384009   16.612097
  both      23.412483    615   33.230684   16.496149
  mix       23.435525    613   33.424926   16.559800

  Khoảng dư dương là tốt. Ngưỡng trừ PPL hoặc PIQA trừ 605.
  Mốc         Full64   PIQA     KV64/32    KV64/448
  v1.1      +0.311739     +0   +0.403250   +0.192526
  v1.2      +0.276887     +7   +0.583330   +0.168857
  rms       +0.280613    +14   +0.336245   +0.110237
  silu      +0.289175     +8   +0.445909   +0.224813
  p512      +0.240448     -1   +0.249014   +0.143073
  both      +0.290967    +10   +0.402340   +0.259021
  mix       +0.267925     +8   +0.208097   +0.195371

  §14.3. WikiText 64 cửa sổ × 512 token, 32.704 đích. Hai phép đo
  KV64 dùng 64 đích liền nhau mỗi cửa sổ sau tiền tố dài 32 và 448,
  gồm cả đích đầu sau tiền tố. Mỗi cột tính PPL trên 4.096 đích từ
  các hàng logits của cùng 64 cửa sổ. Ngưỡng bằng 1,05 lần FP32,
  lần lượt 23,7034499113, 33,6330236197 và 16,7551703465. PIQA
  919 câu, tổng log-likelihood phần đáp án, ngưỡng 605 câu đúng.
  Mỗi biến thể đều khớp bit mọi mã logits với chạy toàn chuỗi và
  giữ nguyên cache cũ trong 16 ca chạy cache thật (8 mỗi độ dài).
  So PIQA ghép lô với đường thường trên 3 câu đầu, đều khớp.
  Chưa chạy lại greedy hoặc kiểm tuần tự hóa artifact mới.

  Đánh giá độ nhạy. So với v1.2, cột đầu là số câu PIQA thêm/mất.
  Các khoảng là bách phân vị 2,5…97,5% của chênh lệch NLL trung bình
  mỗi token so với mốc. Lấy mẫu lại theo cặp cửa sổ, có hoàn lại,
  20.000 lần, NumPy default_rng(576), cùng chỉ số cho mọi phương án.
  Giá trị âm có lợi. Khoảng chứa 0 chưa đủ để kết luận bên nào hơn.
  Mốc    PIQA         Full64                  KV64/32               KV64/448
  rms     33/26    [-0.00352,+0.00316]   [-0.00372,+0.01844]   [-0.00519,+0.01201]
  silu    33/32    [-0.00391,+0.00292]   [-0.00826,+0.01620]   [-0.01363,+0.00692]
  p512    31/39    [-0.00233,+0.00551]   [-0.00150,+0.02181]   [-0.00709,+0.01003]
  both    31/28    [-0.00424,+0.00301]   [-0.00618,+0.01708]   [-0.01710,+0.00602]
  mix     32/31    [-0.00373,+0.00453]   [+0.00110,+0.02156]   [-0.01116,+0.00810]

  Trong bảng này, riêng mix ở KV64/32 có khoảng nằm hẳn trên 0.
  Đó là tín hiệu bất lợi so với v1.2 dù vẫn qua ngưỡng. Cả ba
  khoảng của both đều chứa 0.

  Không dùng heldout. Ngưỡng PIQA và quy tắc KV64 đều đã được
  chủ thiết kế chọn sau khi xem các kết quả trước đó. Cửa sổ KV64
  và Full64 trùng dữ liệu. Khoảng trên chỉ để đọc độ nhạy, không
  thay gate, không hiệu chỉnh cho nhiều lần chọn trên cùng tập.

  Để đối chiếu kết quả cũ. Phép thử với Softmax v1.1 và thước đo
  8 cửa sổ từng cho kết quả dưới đây. Không dùng các cột cuối của
  bảng này để xếp hạng trên v1.2. Lệnh ở G chạy lại cho mốc hiện tại.
  Trên bản f49713b, dùng ptq và tham số cùng phiên bản với choices.py,
  variant-key đuôi -1 thay -12. Chưa đo P512 trên Softmax cũ.

  Softmax cũ        Full64    PIQA   8 ca/32    8 ca/448
  v1.1           23,391711    605   27,375818   12,610201
  R192           23,480995    605   28,324023   12,412000
  SiLU thực      23,418425    613   27,715051   12,106715
  R192 + thực    23,479019    621   27,828351   12,656743

  R192 từng trượt sau 32 ở giao thức cũ. Cả Softmax và phép đo
  decode đều đổi, không quy toàn bộ khác biệt cho một nguyên nhân.
  Với v1.2, dùng 8 ca để xác nhận khớp mã và prefix theo §14.3.


Đề xuất cho đặc tả hiện tại

  1. Chọn R192 và bảng SiLU từ hàm thực, giữ nguyên mã S12 sau đổi thang tích FFN.
     Điều kiện đầu là qua toàn bộ §14.3 trên cùng mốc D·E8. Khi nhiều
     tổ hợp qua, ưu tiên ít phép phụ thuộc nhau, bảng dễ tạo, đường
     ghi đọc có đủ cổng, có khoảng dư khi thay riêng và khi ghép.
     Đây là cách xếp hạng kỹ thuật của đề xuất. Không thêm gate.
     R192 và SiLU mới đều qua khi thay riêng. P512 với PWL thiếu
     một câu, dù P512 với SiLU mới qua. N64 với SiLU mới cũng qua.
     N64 không có lợi thế về số phép nhân sau m ở cùng nhịp nhận.
     Dùng chung một DSP theo thời gian là phương án có thể làm hẹp
     chênh lệch diện tích. Không vì thế kết luận độ trễ thực từ số DSP.

     So R192 và P512 khi cùng dùng SiLU mới. Bảng R192 4.032 bit,
     P512 16.384 bit, mỗi bảng dùng một BRAM18, một DSP sau m.
     R192 không cần chọn giữa hai miền. Có thể đổi sang ROM bằng
     LUT phân tán sau này. Tốn ít bit logic hơn chưa tự giảm một
     BRAM vật lý. P512 thắng sai số cục bộ. R192 có cả ba PPL thấp
     hơn và hơn 2 câu PIQA trong cặp ghép. Khoảng 95% của hiệu NLL
     R192 trừ P512 trên ba phép lần lượt là [−0,00504,+0,00287],
     [−0,01718,+0,00583] và [−0,01420,+0,00617]. Không có cơ sở
     khẳng định mô hình khái quát tốt hơn. Lý do quyết định là
     cách tính đơn giản, đủ chính xác trên selection, dễ kiểm hết mã.

     So cách sinh bảng SiLU với cùng R192. Bảng mới bỏ khâu fit
     32 đoạn, xử lý mốc và lượng tử hệ số. Phần cứng vẫn đọc cùng
     số cổng và cùng lượng dữ liệu U2. Đổi lại 615 so với 619 câu,
     thêm 26 mất 30, cả ba PPL đều giảm. Bảng mới được chọn vì
     quy tắc gần định nghĩa SiLU và ít tham số, không vì chênh vài
     câu PIQA. Khi so v1.2, KV64/32 tăng 0,180990, là bất lợi cần
     theo dõi. Không dùng tỷ lệ hoặc trung bình để che một gate trượt.

  2. Đưa vào hợp đồng số học nếu được duyệt. §6.2 giữ t,k,m, thay
     bảng hạt và hai RNE Newton bằng đúng v_i, h, f, RNE trên cả
     tử và miền u của R192. §9 thay PWL bằng bảng Y S12 đầy đủ cho
     từng lớp. §12 và §12.1 cần định dạng, phiên bản, trình sinh,
     phép kiểm giá trị và hàm băm, §14 cần bằng chứng mới. Quy định
     mã chuẩn là 193 nút và 30×4096 kết quả Y, có thể lưu U16 và
     S16 mở rộng dấu cho phần mềm. D là hiệu được suy từ nút. Dữ
     liệu chuẩn không phụ thuộc nén U2 hoặc vị trí trong BRAM.
     Giữ §6.1, §6.3, thang, smoothing, chặn ở từng nhánh gate/up,
     RNE sản phẩm, trọng số gắn chung, Softmax D·E8 và RoPE hiện tại.
     Kiểm lại cận §2, §4, §§10–11, §13.1. Nếu bỏ hệ số PWL, bỏ
     yêu cầu nạp và kiểm các hệ số đó. Chưa nâng phiên bản hay tạo
     bộ tham số chính thức. Thay số đoạn, nút, làm tròn hay bất kỳ
     mã Y nào về sau đều phải xét lại số học theo D03.

  3. Đưa vào thiết kế lõi. Tích lũy sau chặn, giữ residual tại chỗ,
     dùng đường nghịch căn chung, chín làn cấp và lưu A12 lần đầu.
     Mặc định chờ ghi xong, chưa làm trước 128 kênh. Chọn hai cổng
     tra, nạp U2, ghim cặp W khi chung, đệm 64 cột, ba làn tích,
     ghi 6 mã/từ, mở down theo đoạn sẵn. Dùng bộ nhân riêng cho từng khối.
     Có thể thay độ sâu ống, số cổng, phép chia sẻ, cách đóng gói và
     thứ tự tile nếu giữ nguyên mã, thứ tự phụ thuộc và kiểm lại
     sức chứa. Ưu tiên xác nhận bộ nạp tua lại được hai tile W mà
     không làm chậm DMA. Nếu chỉ đọc tuần tự, cần quay lại lịch cũ
     và giữ SiLU theo T, vẫn giữ phương pháp tính đã chọn.

  4. Khi viết đặc tả, rà §1.3 tham số, §2.1 tên bộ mã, §§2.2, 2.5–2.7
     cho đường cấp thẳng và cận, §§3.1–3.6 cho đóng gói, bank, đuôi
     và cổng, §§4.4–4.5, 4.7–4.9 cho nhãn, mô tả và lịch W. Bổ sung
     tín dụng nạp trước ở phần 5, §§6.3–6.8 cho PP, 7.1–7.2 cho
     phụ thuộc, 8–9 cho vòng đời và bắt tay, 10 cho điểm quan sát.
     Có thể đo đặt và nối dây sau để tinh chỉnh vi kiến trúc theo D04.
```

```{=html}
G  ·  Tái lập từ src/tinyllm/quantize

  Dùng bản làm việc v1.2, Python 3.12.3, Torch 2.6.0+cpu, Fast Eval
  chế độ full, PIQA packed batch 4. Bộ mã và ptq khớp 3ae63f0.
  Lệnh bên dưới chỉ sao chép các tệp cần dùng vào thư mục tạm.
  Giữ nguyên choices.py đã dùng cho đối chiếu v1.1 để kiểm được
  cả hai mốc. Chú thích tên phiên bản trong tệp đó nói về nguồn
  của hai phép thử, không chọn bộ tham số. Mốc chạy do PYTHONPATH,
  config, baseline và lệnh gọi xác định. Mỗi phép thử dùng score
  từ đầu. Với rms và silu, sau khi tiến trình bị ngắt, kiểm identity
  và 64 hàng PPL đã đủ, chạy lại trọn PIQA và cache bằng Evaluator
  và tính gates bằng cùng module. Không ghép các câu trả lời dở.
  Để tái lập, lệnh chuẩn dưới đây chạy liền cả ba chặng.
  Kiểm status và gates trong JSON, không dùng mã thoát
  của tiến trình làm kết luận. Các cờ 8% không phải ngưỡng áp dụng.

  SHA-256 của đầu vào và thuật toán
a30f7b8649c5fe676c103922b678ccafbbf3255999f79a889eac00cdbbfe3cea  coefficients.safetensors
96823321f8c8ab10c9c3ed456dcb53e8f429e833b274e4c69176ba7237bf44a8  config.json
c8d7aaafa1016db51c3e197142aaa6c3b1f7f4fd85a0dfaa9c2cd316c013407f  weights.safetensors
b642e9d970a23a23ef59d83a7562690db041c194f5d8b5e45d64eb77a85ef517  baseline_v1.2.json
b29455f3942d9e39d20d20c78788d11b6f4043eee10cd26e73506961ed6a36f5  fp32_kv64.json
522899f97829b600df5db8dcd61dd6038f92b6ba75f9a1fe60b302e9047f9182  choices.py
c2a5769f6fe598f1439ac22fdf457412317fd1c9cb56ca4cd6733526f03d2b34  compact.py
b0b0605411226be002a73458903edbd715589a33dd16c9eb610c8868ea15e045  combo.py

  SHA-256 bảng gợi ý nếu đổi phương pháp. 192 từ R192 U32, 512 từ P512 U32 và 30
  bảng 4096 mã SiLU hàm thực S16 mở rộng dấu, little endian, theo
  thứ tự lớp tăng dần, trong lớp theo mã gate từ −2048 đến 2047.
946396f4f14a14bff39c26fc44120f17c925aa0f0b915fe7df65d087b9ed55c3  R192
ab52520c6efb005d0a920c5130622424984b7dcf3ba47d21d9317ab34c49638b  P512
5741ae297d2415648270483a72e0ef082eb53d8051f7e93a2985153ffba6e81e  SiLU

  Fast Eval identity.digest gồm đầu vào và mã theo selection_digest.
  Khi nạp module combo cần kiểm thêm SHA-256 của choices và compact.
4edfeca2135ad4e9614a212113cf2e2598014ab65393a7f4a8f73aef9290b727  rms, silu, both
7ca0a3678ddd92522bdea7c5b1982e624b6b0b2bc9325c8b7a74825ea85fd69a  p512
ff0a84f258cbd8bd8c30d8b175132e9a323db33207b08888620081600d4a198f  mix
```

<!--
```bash
set -eu
D=$(mktemp -d)
F=results/numerical/shared_smooth/artifact_fold
mkdir "$D/base"
cp -r --parents ptq data/{wikitext_selection,piqa_selection,cache_cases}.json "$F" \
  results/nonlinear/fasteval/{baseline_v1.2,fp32_kv64}.json "$D/base/"
py=$PWD/.venv/bin/python
export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$D/base:$D"
for f in choices.py compact.py combo.py sweep.py verify.py r192check.py check_codes.py table8.py width.py bitpath.py joint.py audit.py bursts.py packing.py watermark.py metrics.py; do
  awk -v name="$f" '$0=="FILE "name {active=1;next} active&&/^```$/{exit} active&&!/^```/{print}' \
    ../docs/notes/rmsnorm_silu_microarchitecture.md > "$D/$f"
  test -s "$D/$f"
done
cd "$D"
sha256sum "base/$F"/* base/results/nonlinear/fasteval/* choices.py compact.py combo.py
```

```bash
for x in sweep verify r192check check_codes table8 width joint bursts packing watermark; do
  OPENBLAS_NUM_THREADS=1 "$py" "$x.py"
done
for v in choices:rms choices:silu compact:p512 choices:both combo:mix; do
  t=4
  if [ "$v" = compact:p512 ]; then t=2; fi
  id=${v#*:}
  "$py" -P -u -m ptq.evaluation.fast --mode full --threads "$t" --variant "$v" \
    --variant-key "$id-12" --out "$id.json"
done
"$py" audit.py rms silu p512 both mix
"$py" metrics.py rms silu p512 both mix
```

FILE choices.py
```python
"""Fast Eval factories for two independent numerical experiments on v1.1."""
import math
import torch
from ptq.contract.fast_runtime import FastContractRuntime, exact_multiply_shift
from ptq.contract.integer import round_divide_scalar as rn

def interpolate(m):
    i, f = divmod(m - 65536, 1024)
    return rn((1024-f)*endpoints[i]+f*endpoints[i+1], 1024)

endpoints = [min(16383, round(16384/math.sqrt(1+i/64))) for i in range(193)]

def analytic_table(g, y):
    return torch.tensor([max(-2048, min(2047, round((x*g)/(1+math.exp(-x*g))/y)))
                         for x in range(-2048, 2048)], dtype=torch.long)

class Analytic(FastContractRuntime):
    def _silu(self, index, codes):
        if index not in self._silu_tables:
            p = f"model.layers.{index}.mlp."
            self._silu_tables[index] = analytic_table(
                self._format(p+"gate_proj.output").scale, self._format(p+"silu_output").scale)
        return self._silu_tables[index][codes.long()+2048]

class Interpolated(FastContractRuntime):
    def _rms(self, name, codes, source_format):
        assert source_format.axis is None
        x = codes.reshape(-1, 576).long()
        a, s = map(int, self._coefficient(name+".to_t"))
        eps = int(self.coefficients[name+".epsilon"])
        ks, us = [], []
        for q in (x*x).sum(-1).tolist():
            t = eps + (rn(q*a, 1 << s) if s >= 0 else q*a << -s)
            k = (t.bit_length()-41)//2
            m = max(65536, min(262143, rn(t, 1 << (24+2*k))))
            ks.append(k)
            us.append(interpolate(m))
        gm, gs = self._coefficient(name+".gamma_output")
        shifts = gs.long().reshape(1, -1)+14+torch.tensor(ks)[:,None]
        y = exact_multiply_shift(x*torch.tensor(us)[:,None], gm.long().reshape(1,-1), shifts)
        return y.clamp(-2048,2047).reshape(codes.shape)

class Both(Analytic, Interpolated):
    pass

def silu(path):
    return Analytic.from_config(path)

def rms(path):
    return Interpolated.from_config(path)

def both(path):
    return Both.from_config(path)
```

FILE compact.py
```python
"""Candidate P512 on v1.2. The sole change is generation of u from m."""
import math
import torch
from ptq.contract.fast_runtime import FastContractRuntime, exact_multiply_shift
from ptq.contract.integer import round_divide_scalar as rn

def make_word(i):
    w=256 if i<256 else 512
    x=(256+i%256)*w
    a,b,c=[2**29/math.sqrt(z) for z in (x,x+w,x+w//2)]
    corr=((a+b)/2-c)/2
    p=round(a-corr)
    slope=p-round(b-corr)
    assert 2**20<=p<2**21 and 0<=slope<4096
    return ((p-(1<<20))<<12)+slope

rom=[make_word(i) for i in range(512)]
def pw(m):
    i,f=divmod(m,512) if m>=131072 else ((m>>8)-256,(m&255)*2)
    word=rom[i]
    v=((1<<20)+(word>>12))*512-(word&4095)*f
    return min(16383,rn(v,65536))

class P512(FastContractRuntime):
    def _rms(self,name,codes,source_format):
        assert source_format.axis is None
        x=codes.reshape(-1,576).long()
        a,s=map(int,self._coefficient(name+'.to_t'))
        eps=int(self.coefficients[name+'.epsilon'])
        ks,us=[],[]
        for q in (x*x).sum(-1).tolist():
            t=eps+(rn(q*a,1<<s) if s>=0 else q*a<<-s)
            k=(t.bit_length()-41)//2
            m=max(65536,min(262143,rn(t,1<<(24+2*k))))
            ks.append(k)
            us.append(pw(m))
        gm,gs=self._coefficient(name+'.gamma_output')
        shifts=gs.long().reshape(1,-1)+14+torch.tensor(ks)[:,None]
        y=exact_multiply_shift(x*torch.tensor(us)[:,None],gm.long().reshape(1,-1),shifts)
        return y.clamp(-2048,2047).reshape(codes.shape)

def p512(path):
    return P512.from_config(path)
```

FILE combo.py
```python
from choices import Analytic
from compact import P512

class Joint(Analytic,P512):
    pass

def mix(path):
    return Joint.from_config(path)
```

FILE sweep.py
```python
"""Hardware filters on the complete mantissa domain, independent of selection."""
import numpy as np
m=np.arange(65536,262144,dtype=np.int64)
true=2**22/np.sqrt(m)
exact=np.rint(true).clip(max=16383).astype(np.int64)
def rne(v,s):
    q=v>>s
    return (v+(1<<(s-1))-1+(q&1))>>s
def line(n,g,bias,dual):
    # n bins per 65536 in lower range. Upper range has n or 2n bins.
    h=65536//n
    x=np.r_[np.arange(65536,131072,h),np.arange(131072,262144,h*(2 if dual else 1))]
    w=np.diff(np.r_[x,262144])
    a=2**22/np.sqrt(x)
    b=2**22/np.sqrt(x+w)
    mid=2**22/np.sqrt(x+w/2)
    correction=((a+b)/2-mid)/2 if bias else 0
    base=np.rint((a-correction)*2**g).astype(np.int64)
    delta=base-np.rint((b-correction)*2**g).astype(np.int64)
    assert delta.min()>=0 and delta.max()<2**17
    bits=int(base.max()).bit_length()+int(delta.max()).bit_length()
    i=np.repeat(np.arange(x.size),w)
    width=w.max()
    f=(m-x[i])*(width//w[i])
    y=rne(base[i]*width-delta[i]*f,g+int(width).bit_length()-1).clip(max=16383)
    return y,bits,base,delta
def newton(n,steps):
    seed=np.rint(16384/np.sqrt(1+3*(np.arange(n)+0.5)/n)).astype(np.int64)
    v=seed[(m-65536)*n//196608]
    for j in range(steps):
        v=rne(v*(196608-rne(m*v*v,28)),17)
    return v.clip(0,16383)
if __name__=='__main__':
    print('name entries bits ppmax pprms neq maxerr')
    def summary(name,y,n,bits):
        e=1e6*(y/true-1)
        print(name,n,bits,round(abs(e).max(),3),round(np.mean(e**2)**.5,3),
              (y!=exact).sum(),abs(y-exact).max())
    summary('ideal14',exact,len(m),14)
    summary('R192',rne(np.interp(m,np.arange(65536,262145,1024),
        np.rint(2**22/np.sqrt(np.arange(65536,262145,1024))).clip(max=16383)).__mul__(1024).astype(np.int64),10),193,14)
    for steps in (0,1,2):
        for n in (16,32,64,128,256,512):
            summary('N%d'%steps,newton(n,steps),n,14)
    for dual in (False,True):
        for n in (16,32,64,128,256,512):
            for g in (0,2,4,6,7,8):
                for bias in (0,1):
                    y,b,base,delta=line(n,g,bias,dual)
                    summary(('D' if dual else 'U')+f'{n}g{g}b{bias}',y,len(base),b)
```

FILE verify.py
```python
from decimal import Decimal as Z, getcontext
import json, hashlib, struct
from ptq import ROOT
from compact import pw,rom
from choices import analytic_table
from sweep import m, line, exact, newton
import numpy as np
from safetensors.numpy import load_file

getcontext().prec=60
def rat(n,d):
    q,r=divmod(int(n),d)
    return q+int(2*r>d or (2*r==d and q%2))
def ref(i):
    width=256 if i<256 else 512
    x=65536+i*256 if i<256 else 131072+(i-256)*512
    a,b,c=[2**29/Z(k).sqrt() for k in (x,x+width,x+width//2)]
    h=(a+b-2*c)/4
    l=round(a-h)
    return l,l-round(b-h)
def code(n):
    i=(n-65536)//256 if n<131072 else 256+(n-131072)//512
    w=256 if i<256 else 512
    a,d=coeff[i]
    y=a*w-d*(n%w)
    assert 0<=y*(512//w)<2**30
    return min(16383,rat(y,w*128))
coeff=[ref(i) for i in range(512)]
assert coeff==[(2**20+(v>>12),v&4095) for v in rom]
print('bounds',np.min(coeff,0),np.max(coeff,0),'ROM',hashlib.sha256(struct.pack('<512I',*rom)).hexdigest())
tested=np.array([pw(int(n)) for n in m])
assert np.array_equal(tested,[code(int(n)) for n in m])
assert np.array_equal(tested,line(256,7,1,True)[0])
assert np.array_equal(exact,[min(16383,round(2**22/Z(int(n)).sqrt())) for n in m])
base=ROOT/'results/numerical/shared_smooth/artifact_fold'
c=load_file(str(base/'coefficients.safetensors'))
seeds=c['rms.seed_lut'].astype(np.int64)[(m-65536)//3072]
assert np.array_equal(seeds,newton(64,0))
n64=newton(64,1)
assert (np.diff(tested)<=0).all()
print('u range',tested.min(),tested.max(),'neq N64',sum(n64!=tested),max(abs(n64-tested)))
formats=json.load(open(base/'config.json'))['formats']
buf=[]
uniq=[]
for j in range(30):
    ns=f'model.layers.{j}.mlp.'
    g,v=[formats[ns+k]['scale'] for k in ('gate_proj.output','silu_output')]
    val=analytic_table(g,v).tolist()
    z=[x*Z.from_float(g) for x in range(-2048,2048)]
    assert val==[max(-2048,min(2047,round(x/((1+(-x).exp())*Z.from_float(v))))) for x in z]
    buf.extend(val)
    uniq.append(len(set(val)))
print('SiLU',len(buf),min(uniq),max(uniq),'S16',hashlib.sha256(struct.pack('<122880h',*buf)).hexdigest())
rows=[]
for dual in (True,False):
    for n in (16,32,64,128,256,512):
        for g in (0,2,4,6,7,8):
            for b in (0,1):
                y,bits,p,d=line(n,g,b,dual)
                bits-=int(int(p.min()).bit_length()==int(p.max()).bit_length())
                if bits<=32 and p.size<=512:
                    rows.append((int((y!=exact).sum()),bits,'DU'[not dual],n,g,b))
print(len(rows),sorted(rows)[:5])
```

FILE r192check.py
```python
from decimal import Decimal as Z, getcontext
import struct, hashlib
from choices import interpolate
getcontext().prec=60
E=[min(16383,round(2**22/Z(x).sqrt())) for x in range(65536,262145,1024)]
d=[a-b for a,b in zip(E,E[1:])]
assert min(d)==16 and max(d)==126
rom=[(v<<7)|w for v,w in zip(E,d)]
old=16383
for m in range(65536,262144):
    i=(m>>10)-64
    word=rom[i]
    a=(word>>7)*1024-(word&127)*(m&1023)
    assert 0<a<2**24
    v,r=divmod(a,1024)
    v+=int(r>512 or (r==512 and v&1))
    assert v==interpolate(m) and v<=old
    old=v
print(len(rom),min(d),max(d),old,hashlib.sha256(struct.pack('<192I',*rom)).hexdigest())
```

FILE check_codes.py
```python
"""Independent datapath checks against the v1.2 artifact, from quantize/."""
import math
import random
import torch
from ptq.contract.runtime import ContractRuntime
from ptq.contract.integer import round_shift
from ptq.evaluation.fast import ARTIFACT
from choices import interpolate, analytic_table

torch.set_num_threads(1)
rt = ContractRuntime.from_config(ARTIFACT)
assert rt.config["name"] == "w8a12kv8_smoothquant_shared_fold_d_e8"
c = rt.coefficients
rng = random.Random(576)
def r(x,s):
    return x << -s if s <= 0 else (x+(1 << (s-1))-1+((x>>s)&1)) >> s

def clip(x):
    return max(-2048,min(2047,x))

def split(x, a):
    return (x & 131071)*a + ((x >> 17)*a << 17)

def gamma(name, x, u, k):
    return [clip(r(split(v*u, a), s+14+k)) for v,a,s in zip(x,
            c[name+'.gamma_output.M'].tolist(), c[name+'.gamma_output.shift'].tolist())]

seed = c['rms.seed_lut'].tolist()
def newton(m):
    u = seed[((m-65536) >> 10)//3]
    b = r(split(u*u, m),28)
    return r(u*(196608-b),17)

def rms(name, x):
    parts = [sum(v*v for v in x[i:i+64]) for i in range(0,576,64)]
    q = sum(parts[g]+parts[g+1]+parts[g+2] for g in (0,3,6))
    a,s = int(c[name+'.to_t.M']), int(c[name+'.to_t.shift'])
    p = sum(((q>>i)&131071)*a << i for i in (0,17,34))
    t = r(p,s)+int(c[name+'.epsilon'])
    k = (t.bit_length()-41)//2
    assert 0<t<2**70 and -9<=k<=14
    m = max(65536,min(262143,r(t,24+2*k)))
    return gamma(name,x,newton(m),k), t

m = torch.arange(65536,262144)
u0 = c['rms.seed_lut'].long()[(m-65536)*64//196608]
ref = round_shift(u0*(196608-round_shift(m*u0*u0,28)),17)
assert ref.tolist() == [newton(y) for y in m.tolist()]
for label,vals in [('N64',ref),('R192',torch.tensor([interpolate(y) for y in m.tolist()]))]:
    err = (vals*torch.sqrt(m.double()/65536)/16384-1).abs()
    print(label, int((ref!=vals).sum()), int((ref-vals).abs().max()), float(err.max()))

names = sorted(k[:-8] for k in c if k.endswith('.epsilon'))
assert len(names)==61
rms_count, maxt = 0,0
for n in names:
    first = n=='model.layers.0.input_layernorm'
    bound = 128 if first else 32768
    source = rt._format('model.embed_tokens.output' if first else 'model.layers.0.residual_after_ffn')
    assert source.axis is None
    vectors = [[i]*576 for i in (0,-bound,bound-1,-1,1)]
    vectors += [[0]*575+[-bound],[-bound,bound-1]*288]
    vectors += [[rng.randrange(-bound,bound) for _ in range(576)] for _ in range(16)]
    golden = rt._rms(n,torch.tensor(vectors),source).tolist()
    for x,goal in zip(vectors,golden):
        y,t = rms(n,x)
        assert y==goal
        rms_count += len(y)
        maxt = max(t,maxt)
print('RMS',rms_count,'max t',maxt,maxt.bit_length())

def rr(v,s):
    q = v >> s.clamp(min=0)
    inc = (1 << (s-1).clamp(min=0))-1+(q&1)
    return torch.where(s>0, (v+inc)>>s.clamp(min=0), v<<(-s).clamp(min=0))

def pair(x,n):
    return rr(x*c[n+'.M'].long(),c[n+'.shift'].long())

diff = sym = peak = prod = res = 0
dsets = [set(),set()]
for l in range(30):
    base = f'model.layers.{l}.'
    for kind in ['attention','ffn']:
        n = base+'residual_after_'+kind+'.'
        b = torch.arange(-32768,32768)
        x = b if l or kind=='ffn' else b.remainder(256)-128
        b = (b*197+19+32768)%65536-32768
        tot = pair(x,n+'left_to_guard')+pair(b,n+'right_to_guard')
        got = rr(tot,torch.tensor(20)).clamp(-32768,32767)
        assert torch.equal(got,rt._residual(l,kind,x,b))
        res += x.numel()
    n = base+'mlp.'
    b,a,z,s = [c[n+'pwl.'+k].tolist() for k in ('breakpoints','slopes','intercepts','shifts')]
    pm,ps = int(c[n+'pwl.positive.M']),int(c[n+'pwl.positive.shift'])
    y = []
    j = -1
    for x in range(-2048,2048):
        while j<32 and x>=b[j+1]:
            j+=1
        y.append(clip(0 if j<0 else r(x*pm,ps) if j==32 else r(x*a[j]+z[j],s[j])))
    goal = rt._silu(l,torch.arange(-2048,2048))
    assert goal.tolist()==y
    # U2 first difference, low code first. Two S12 anchors in word 256.
    words = [0]*256+[(y[0]&4095) | ((y[2048]&4095)<<16)]
    for i in range(4096):
        if i%2048:
            d = y[i]-y[i-1]
            dsets[i>>11].add(d)
            code = d + (i<2048)
            assert 0<=code<4
            words[i//16] |= code << (2*(i%16))
    decoded = []
    for i in range(4096):
        if i%2048==0:
            acc = (words[256]>>(16*(i>>11)))&4095
            acc -= 4096*(acc>=2048)
        else:
            acc += ((words[i//16]>>(2*(i%16)))&3)-(i<2048)
        decoded.append(acc)
    assert decoded==y
    g,v = [rt._format(n+k).scale for k in ('gate_proj.output','silu_output')]
    real_codes = analytic_table(g,v)
    diff += int((real_codes!=goal).sum())
    peak = max(peak,int((real_codes-goal).abs().max()))
    sym += sum(y[2048+i]!=clip(y[2048-i]+round(i*g/v)) for i in range(1,2048))
    if l==0:
        print('L0 gate -3 to +5',y[2045:2054],real_codes[2045:2054].tolist())
    # 32 deterministic rows, saturated and negative cases included.
    idx = torch.arange(32*1536).view(32,-1)
    t = (idx*411+13)%4096
    up = (idx*139+2026)%4096-2048
    up[0], up[1] = -2048,2047
    w = torch.tensor(decoded)[t]*up
    assert torch.equal(pair(w,n+'product').clamp(-2048,2047),
                       rt._apply(goal[t]*up,n+'product',clamp=(-2048,2047)))
    prod+=w.numel()
print('SiLU',len(y)*30,dsets,'real mismatch',diff,peak,'sym mismatch',sym,
      'residual',res,'product',prod)
```

FILE table8.py
```python
import json,math
import numpy as np
from safetensors.numpy import load_file

from ptq import ROOT
path = str(ROOT/'results/numerical/shared_smooth/artifact_fold')+'/'
c = load_file(path+'coefficients.safetensors')
f = json.load(open(path+'config.json'))['formats']
x = np.arange(-2048,2048,dtype=np.int64)
for kind in ('pwl','real'):
    flips = 0
    sets = [set(),set()]
    cases = 0
    for l in range(30):
        n = f'model.layers.{l}.mlp.'
        p = n+'pwl.'
        g,v = [f[n+k]['scale'] for k in ('gate_proj.output','silu_output')]
        if kind == 'pwl':
            b,a,z,s = [c[p+k].astype('int64') for k in ('breakpoints','slopes','intercepts','shifts')]
            j = np.searchsorted(b[1:-1],x,side='right')
            y = np.where(x<b[0],0,np.where(x>=b[-1],
                np.rint(x*c[p+'positive.M']/2.**c[p+'positive.shift']),
                np.rint((x*a[j]+z[j])/2.**s[j])))
        else:
            y = np.array([round((i*g)/(1+math.exp(-i*g))/v) for i in x.tolist()])
        y = y.clip(-2048,2047).astype('int64')
        for i,h in enumerate(y.reshape(2,2048)):
            d = np.diff(h)
            sets[i].update(d)
            assert (d>=-1+i).all() and (d<=2+i).all()
        # Block of 8. Signed anchor, seven biased two-bit steps.
        y = y.reshape(-1,8)
        neg = np.arange(512)<256
        code = y[:,0]&4095
        for i in range(1,8):
            code |= ((y[:,i]-y[:,i-1]+neg)<<(10+2*i))
        assert code.max() < (1<<26)
        r = (code&4095)-4096*((code&4095)>=2048)
        assert (r==y[:,0]).all()
        for i in range(1,8):
            r += ((code>>(10+2*i))&3)-neg
            assert (r==y[:,i]).all()
        # Straight-line interpolation on quantized endpoints, exact RNE.
        flat=y.flatten()
        knots=np.r_[np.arange(0,4096,8),4095]
        out=np.rint(np.interp(np.arange(4096),knots,flat[knots]))
        flips += (out!=flat).sum()
        cases += flat.size
    print(kind,'8-code round trip',cases,sets,'linear interpolation mismatch',flips)
```

FILE width.py
```python
"""Change one boundary at a time on fixed synthetic S12 codes. No calibration."""
import numpy as np, math, json
from safetensors.numpy import load_file
from ptq import ROOT
root=ROOT/'results/numerical/shared_smooth/artifact_fold'
c=load_file(str(root/'coefficients.safetensors'))
fmt=json.load(open(root/'config.json'))['formats']
i=np.arange(32*1536).reshape(32,-1)
gate,up=(i*411+13)%4096-2048,(i*139+2026)%4096-2048
up[0],up[1]=-2048,2047
def low(x,b):
    h=2**(12-b)
    return np.rint(x/h).astype(np.int64).clip(-2048//h,2048//h-1)*h
changes=np.zeros((2,4,4),dtype=np.int64)
for layer in range(30):
    n=f'model.layers.{layer}.mlp.'
    g,v=[fmt[n+k]['scale'] for k in ('gate_proj.output','silu_output')]
    m,s=(c[n+'product.'+k].astype(np.int64) for k in ('M','shift'))
    def product(y,u):
        return np.rint((y*u*m)/2.**s).clip(-2048,2047).astype(np.int64)
    x=np.arange(-2048,2048)
    b,a,z,s0=[c[n+'pwl.'+k].astype('int64') for k in ('breakpoints','slopes','intercepts','shifts')]
    j=np.searchsorted(b[1:-1],x,side='right')
    table0=np.where(x<b[0],0,np.where(x>=b[-1],np.rint(x*c[n+'pwl.positive.M']/2.**c[n+'pwl.positive.shift']),
        np.rint((x*a[j]+z[j])/2.**s0[j]))).clip(-2048,2047).astype('int64')
    table1=np.array([round((k*g)/(1+math.exp(-k*g))/v) for k in x.tolist()]).clip(-2048,2047)
    for t,table in enumerate((table0,table1)):
        y=table[gate+2048]
        ref=product(y,up)
        for bits in range(8,12):
            tests=(product(table[low(gate,bits)+2048],up),product(y,low(up,bits)),
                   product(low(y,bits),up),low(ref,bits))
            changes[t,bits-8]+=[(trial!=ref).sum() for trial in tests]
print(changes,ref.size*30)
```

FILE bitpath.py
```python
"""Selection with tile sums, expanded seed and two-bit SiLU differences."""
import torch
from ptq.contract.fast_runtime import FastContractRuntime, exact_round_shift

def shift(q,s):
    return q<<-s if s<=0 else (q+(1<<(s-1))-1+((q>>s)&1))>>s

class BitPath(FastContractRuntime):
    def _silu(self, index, codes):
        if index not in self._silu_tables:
            ref = self._silu_pwl(index,torch.arange(-2048,2048)).view(2,-1)
            diff = ref[:,1:]-ref[:,:-1]
            bias = torch.tensor([[1],[0]])
            encoded = diff+bias
            assert encoded.min()>=0 and encoded.max()<=3
            buf = torch.cat((ref[:,:1],encoded-bias),1).cumsum(1)
            assert torch.equal(buf,ref)
            self._silu_tables[index] = buf.flatten()
        return self._silu_tables[index][codes.long()+2048]

    def _rms(self,name,codes,source_format):
        assert source_format.axis is None
        x = codes.long().reshape(-1,576)
        blocks = (x*x).view(-1,9,64).sum(-1)
        q = blocks.view(-1,3,3).sum(-1).sum(-1)
        c = self.coefficients
        a,s = map(int,self._coefficient(name+'.to_t'))
        eps = int(c[name+'.epsilon'])
        if not hasattr(self,'seeds'):
            self.seeds = [(v,v*v) for v in c['rms.seed_lut'].tolist() for _ in range(3)]
        ks,us = [],[]
        for z in q.tolist():
            t = shift(z*a,s)+eps
            k = (t.bit_length()-41)//2
            m = max(65536,min(262143,shift(t,24+2*k)))
            u,sq = self.seeds[(m-65536)>>10]
            ks.append(k)
            us.append(shift(u*(196608-shift(m*sq,28)),17))
        g,d = self._coefficient(name+'.gamma_output')
        h = x*torch.tensor(us)[:,None]
        y = (h&131071)*g + (((h>>17)*g)<<17)
        out = exact_round_shift(y,d+14+torch.tensor(ks)[:,None])
        return out.clamp(-2048,2047).reshape(codes.shape)

def exact(path):
    return BitPath.from_config(path)
```

FILE joint.py
```python
import gc
import torch
from ptq.evaluation.fast import ARTIFACT
from ptq.contract.runtime import ContractRuntime
from bitpath import exact

torch.set_num_threads(2)
ids = [0,49151,120,3,109,7,345,1,2,255,512]
with torch.inference_mode():
    rt = ContractRuntime.from_config(ARTIFACT)
    target = rt(input_ids=torch.tensor([ids]), attention_mask=torch.ones(1,len(ids),dtype=torch.long),
                use_cache=False).logit_codes[0].clone()
    del rt
    gc.collect()
    trial = exact(ARTIFACT)
    full = trial.forward_rows(ids)[1]
    assert torch.equal(full,target)
    print('full',list(full.shape),flush=True)
    for length in (3,10):
        _,codes,ok = trial.cached_outputs(ids,length,verify_prefix=True)
        assert ok and torch.equal(codes,target)
        print('prefix',length,list(codes.shape),ok,flush=True)
```

FILE audit.py
```python
"""Independent math on ContractRuntime vs Fast Eval for selection variants."""
import gc, sys, torch
from decimal import Decimal as Z, getcontext
from ptq.contract.runtime import ContractRuntime
from ptq.evaluation.fast import ARTIFACT
from choices import silu, rms, both
from compact import p512
from combo import mix
from sweep import line
getcontext().prec=60
torch.set_num_threads(1)
table=line(256,7,1,True)[0].tolist()
endpoints=[min(16383,round(2**22/Z(x).sqrt())) for x in range(65536,262145,1024)]
def shift(x,s):
    if s<=0: return x<<-s
    q,r=divmod(x,1<<s)
    return q+int(2*r>1<<s or (2*r==1<<s and q%2))
class Reference(ContractRuntime):
    def _rms(self,name,codes,source_format):
        if case=='silu':
            return super()._rms(name,codes,source_format)
        assert source_format.axis is None
        a,s=map(int,self._coefficient(name+'.to_t'))
        gm,gs=[v.flatten().tolist() for v in self._coefficient(name+'.gamma_output')]
        out=[]
        for x in codes.reshape(-1,576).tolist():
            q=sum(sum(v*v for v in x[i:i+64]) for i in range(0,576,64))
            t=shift(q*a,s)+int(self.coefficients[name+'.epsilon'])
            k=(t.bit_length()-41)//2
            m=max(65536,min(262143,shift(t,24+2*k)))
            j,f=divmod(m-65536,1024)
            u=table[m-65536] if case in ['mix','p512'] else shift(
                (endpoints[j]<<10)+f*(endpoints[j+1]-endpoints[j]),10)
            out.append([max(-2048,min(2047,shift(u*v*z,d+14+k))) for v,z,d in zip(x,gm,gs)])
        return torch.tensor(out).reshape(codes.shape)
    def _silu(self,index,codes):
        if case in ['p512','rms']:
            return super()._silu(index,codes)
        prefix=f'model.layers.{index}.mlp.'
        a,b=[Z.from_float(self._format(prefix+k).scale) for k in ['gate_proj.output','silu_output']]
        flat=codes.flatten().tolist()
        def v(z):
            return max(-2048,min(2047,round(z/((1+(-z).exp())*b))))
        lut={q:v(q*a) for q in set(flat)}
        return torch.tensor([lut[q] for q in flat]).reshape(codes.shape)
ids=[0,49151,120,3,109,7,345,1,2,255,512]
with torch.inference_mode():
    for case in sys.argv[1:]:
        rt=Reference.from_config(ARTIFACT)
        target=rt(input_ids=torch.tensor([ids]),attention_mask=torch.ones(1,11,dtype=torch.long),
                  use_cache=False).logit_codes[0].clone()
        del rt
        gc.collect()
        trial=globals()[case](ARTIFACT)
        assert torch.equal(target,trial.forward_rows(ids)[1])
        for p in (3,10):
            _,result,ok=trial.cached_outputs(ids,p,verify_prefix=True)
            assert ok and torch.equal(result,target)
        print(case,target.shape,'ok')
        del trial
        gc.collect()
```

FILE bursts.py
```python
"""Local queue and address checks. A cap can be held before a burst, never within."""
from collections import deque, Counter
from random import Random

def sim(pattern,T,block=0,prob=0.0,gate_ii=5,lat=24):
    rng = Random(T+576)
    reserved, pipeline, fifo, output = (deque() for _ in range(4))
    col_order,committed = [],[]
    time = issue = next_cap = next_take = peak = credit = waiting = 0
    used, pending = 0,0
    slot = set()
    while len(committed)<len(pattern)*64:
        assert time<100000
        if issue<len(pattern) and time>=next_cap:
            op = pattern[issue]
            if len(fifo)+len(reserved)<=64:
                reserved.extend((time+8+c,issue,c) for c in range(64))
                issue+=1
                next_cap = time+(1536 if op=='D' else 576)
            else:
                waiting+=1
        if reserved and reserved[0][0]==time:
            _,i,c=reserved.popleft()
            fifo.append((i,c))
        peak=max(peak,len(fifo))
        if pipeline and pipeline[0][0]==time:
            _,i,c=pipeline.popleft()
            if pattern[i]=='G':
                assert c not in slot
                slot.add(c)
                committed.append((i,c))
            else:
                output.append((i,c))
        credit=max(credit,len(pipeline)+len(output))
        if len(pipeline)+len(output)<32 and fifo and time>=next_take:
            i,c=fifo[0]
            op=pattern[i]
            if (op!='U' or len(slot)==64) and not (op=='G' and c==0 and (pipeline or output)):
                if op=='G' and c==0:
                    assert not slot
                if op=='U' and c==63:
                    slot.clear()
                col_order.append(fifo.popleft())
                next_take=time+{'G':gate_ii,'U':3,'O':1,'D':1}[op]
                pipeline.append((time+lat,i,c))
        if output and time>=block and rng.random()>=prob:
            i,c=output[0]
            pending+=1
            if pending==1:
                pending=0
                committed.append(output.popleft())
        used=max(used,len(output))
        assert len(fifo)+len(reserved)<=128 and len(output)+len(pipeline)<=32
        time+=1
    order=[(i,c) for i in range(len(pattern)) for c in range(64)]
    assert col_order==order==committed and not slot
    return peak,credit,used,waiting,time-1

for t in (1,2,3,4,9,10,511,512):
    print(t,sim('O'*8,t),sim('GU'*4,t),sim('D'*8,t))
    for pat in ['GU'*4,'O'*8,'D'*8]:
        sim(pat,t,1400,0.25)
print('stalled O',sim('O'*8,3,1400,0.25))
print('G single-port',sim('GU'*4,3,gate_ii=9))

for T in range(1,513):
    C=(T+8)//9
    n=min(9,T)
    barrier=(96 if C>1 else 98+20+n-1)+12
    assert 98+20+n-1 <= barrier-12+(C-1)*576
    assert (8+63*3+24)<1344
    if T in (1,2,3,4,9,10,512):
        print('start',T,barrier,'extra sequential',576*C)
for T in [1,2,3,4,9,10,511,512]:
    for K in (576,1536):
        visited=set()
        for i in range((T+8)//9):
            for j in range(0,K//64,3 if T<4 else 1):
                for col in range(64):
                    keys=[(t,64*(j+g)+col) for g in range(3 if T<4 else 1)
                          for t in range(i*9,min(T,i*9+9))]
                    b=Counter((t+3*(k//64))%9 for t,k in keys)
                    assert max(b.values())==1
                    if K==576:
                        assert len({(t+3*(k//64)+k%64)%9 for t,k in keys})==len(keys)
                    for t,k in keys:
                        assert (t,k) not in visited
                        visited.add((t,k))
        assert len(visited)==T*K
for g in (1,3):
    for j in range(0,24,g):
        banks=[(base//64+j+i)%9 for base in (3072,6208) for i in range(g)]
        assert len(set(banks))==2*g
print('bank checks passed')

# Prefix option. Last block of O or down is captured at cycle 0.
# A repeated read takes 4 cycles. A first fill takes 12.
for T in range(10,513):
    C=(T+8)//9
    for K in (576,1536):
        # Relative to penultimate cap, 160..287 compute k=0..127.
        assert -(C-1)*K + 130 < -K + 160
        assert 287+12 < K
        assert 130 < 4+576-12
        # Synthetic held-free schedule for all C, last two caps.
        old=set(range(-K+8,-K+72))|set(range(8,72))
        early=set(range(-K+160,-K+288))
        suffix=set(range(120,568))
        assert not (old & (early | suffix)) and not early & suffix
        assert max(early)+12 < 0
        assert list(range(4,132))+sorted(t+12 for t in suffix)==list(range(4,580))
print('prefix: 1006 cases, no port collision, A valid on cycles 4..579')

# Conservative embedding packing: within a tile, batches of nine, then one.
for tok in range(9):
    for j in range(9):
        for c in range(0,64,9):
            b=[(tok+3*j+i)%9 for i in range(c,min(64,c+9))]
            assert len(b)==len(set(b))
print('embedding ports passed')
```

FILE packing.py
```python
"""Six signed codes/word. Compare against independently generated (t,k) data."""
import numpy as np
def sample(t,k):
    return (t*733+k*101+117)%4096-2048

def check(T,K,split,already_split=False):
    G=3 if split else 1
    J=K//64
    cap=57*11*J
    banks=np.zeros((9,cap,6),np.int16)
    used=np.zeros((9,cap),bool)
    tick=0
    for i in range((T+8)//9):
        rows=np.arange(9*i,min(9*i+9,T))
        for p in range(J//G):
            # A is written by apply, once per real row. P follows three groups.
            t=np.tile(rows,G)
            j=np.repeat(np.arange(G*p,G*p+G),rows.size)
            b=(t+3*j)%9
            if already_split:
                assert np.array_equal(b,np.arange(t.size)%rows.size+3*(j%3))
            assert len(set(b))==len(t)
            data=np.zeros((t.size,66),np.int16)
            data[:,:64]=sample(t[:,None],64*j[:,None]+np.arange(64))
            a=(11*(i*J+j))[:,None]+np.arange(11)
            assert not used[b[:,None],a].any()
            used[b[:,None],a]=True
            banks[b[:,None],a]=data.reshape(-1,11,6)
            tick+=11*t.size
    assert used.sum()==tick==T*J*11
    for i in range((T+8)//9):
        t=np.arange(i*9,min(i*9+9,T))
        k=np.arange(K)
        b=(t[:,None]+3*(k//64))%9
        a=11*(i*J+k//64)+(k%64)//6
        assert (np.diff(np.sort(b,axis=0),axis=0)>0).all()
        assert np.all(banks[b,a,(k%64)%6]==sample(t[:,None],k))
        assert not banks[b[:,63::64],a[63::64],4:].any()
        if i==(T-1)//9:
            assert (banks[b[-1],a,(k%64)%6]==sample(T-1,k)).all()
for T in [1,2,3,4,8,9,10,11,12,18,19,505,511,512]:
    check(T,576,False)
    check(T,1536,T<4,T<4)
print('packed A/P ok',57*9*11,57*24*11)
```

FILE watermark.py
```python
"""Read/write overlap of the last tile(s) of the last block. Ready on next edge."""
from random import Random
def sim(T,stall):
    rng=Random(1800+T)
    groups=3 if T<=3 else 1
    base=24-groups
    tokens=range(9*((T-1)//9),T)
    words={}
    def word(t,j,u):
        return ((t+3*j)%9,11*(24*(t//9)+j)+u)
    def data(t,j,col):
        return ((t*733+(j*64+col)*101+117)%4096)-2048
    for t in tokens:
        for j in range(base):
            for u in range(11):
                words[word(t,j,u)]=[data(t,j,v) if v<64 else 0 for v in range(u*6,u*6+6)]
    buf={(t,j):[] for t in tokens for j in range(base,24)}
    k=c=wait=0
    end=0
    for cycle in range(8000):
        j,r=divmod(k,64)
        if j>=base and c<64:
            wait+=1
        elif not stall or rng.random()>=0.15:
            for t in tokens:
                assert words[word(t,j,r//6)][r%6]==data(t,j,r)
            k+=1
        if c<64 and cycle>=32+3*c and (not stall or cycle>=2000 and rng.random()>=0.25):
            banks=set()
            for (t,j),cells in buf.items():
                cells.append(data(t,j,c))
                if c%6==5 or c==63:
                    key=word(t,j,c//6)
                    assert key not in words and key[0] not in banks
                    banks.add(key[0])
                    words[key]=cells+[0]*(6-len(cells))
                    cells.clear()
            c+=1
            end=cycle
        if k==1536:
            break
    assert k==1536 and c==64 and not any(buf.values())
    assert (wait>0)==stall
    if not stall: assert end==221 and cycle==1535
    return end,wait
for t in [1,2,3,4,9,10,511,512]:
    print(t,sim(t,False),sim(t,True))
```

FILE metrics.py
```python
import json,sys,numpy as np,math
rng=np.random.default_rng(576)
resample=rng.integers(64,size=(20000,64))
ref=json.load(open('base/results/nonlinear/fasteval/baseline_v1.2.json'))
base={r['id']:r for r in ref['full64']['per_window']}
def nll(row):
    return np.array([row['nll']/511,row['kv']['32']/64,row['kv']['448']/64])
for name in sys.argv[1:]:
    t=json.load(open(name+'.json'))
    rows=t['ppl']['per_window']
    p=np.exp(np.mean([nll(x) for x in rows],axis=0))
    d=np.array([nll(x)-nll(base[x['id']]) for x in rows])
    print(name,t['status'],p,'margins',np.array([23.703449911271242,33.63302361973791,16.755170346547846])-p)
    print('diff',d.mean(0),'wins',(d<0).sum(0),'boot95',np.quantile(d[resample].mean(1),[.025,.975],axis=0))
    if 'piqa' in t:
        print({k:t['piqa']['paired_vs_baseline'][k] for k in ('gained','lost')},t['piqa']['packed_check'])
    if 'gates' in t:
        assert not t['heldout_used'] and t['status']=='complete' and t['mode']=='full'
        assert len(t['cache']['runs'])==16 and t['piqa']['questions']==919 and len(rows)==64
        print(t['gates'],t['identity']['digest'])
```

-->
