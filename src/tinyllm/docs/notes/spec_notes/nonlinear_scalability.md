---
title: "Khả năng mở rộng các khối phi tuyến"
date: "TinyLLM · SmolLM2 trên OS-G · 13/12/2026"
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
\def\@oddhead{\footnotesize\color{hcmutdark}\textbf{TinyLLM}\quad / \quad SmolLM2\hfil\color{neutralgray}OS-G \quad · \quad Khả năng mở rộng}%
\def\@oddfoot{\footnotesize\color{neutralgray}Phân tích thiết kế \quad / \quad VCU118\hfil\color{hcmutdark}\thepage\quad / \quad 7}%
\let\@evenhead\@oddhead\let\@evenfoot\@oddfoot}
\makeatother
\pagestyle{note}\thispagestyle{note}\vspace{-5mm}
```

# Ý chính

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.92mm]
\rh{0}{Thành phần}{Giữ phương pháp}{Cần đổi}{Điểm kiểm tra}
\rr{-11}{RMSNorm}{Nội suy R192}{Tổng và hệ số}{$D$, thang mới}
\rr{-22}{SiLU}{Tra trực tiếp}{Bảng mỗi lớp}{Chênh lệch U2}
\rr{-33}{FFN}{Tích S12, RNE}{Độ rộng tổng}{$F=2048,8192$}
\rr{-44}{Softmax}{D trực tiếp, E8}{Số bit, số làn}{$L=515$}
\rr{-55}{RoPE}{Nội suy, ba tích}{Mốc pha}{Vị trí 1.358}
\lane{-70}{KV và ba vùng dữ liệu · ước tính khi xử lý 512 token một lượt}
\foreach \x/\n/\k/\r/\sty in {26/{135M}/{192 + 72}/{264}/mem,81/{360M}/{320 + 120}/{440}/hot,136/{1,7B}/{1.536 + 320}/{1.856}/hot}{
\node[\sty,minimum width=50mm,minimum height=16mm] at (\x,-85) {\n\\$\k=\r$ URAM};}
\end{tikzpicture}
\caption{Ngân sách dự kiến 320 URAM. Sang 360M, riêng KV đã dùng hết số này nếu giữ cách bố trí cũ.}
\end{figure}
```

- **Giữ năm phương pháp** cho 135M. Tách giới hạn số học, bộ nhớ và số làn khi mở rộng.
- **360M** có phương án giữ KV trên chip ở 512 vị trí. **1,7B** cần đổi cách lưu KV.
- Các ngưỡng trên áp dụng cho giả định ở từng trang. Chưa đo trên FPGA.

# Ba cấu hình cùng chiều head 64

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.92mm]
\rh{0}{SmolLM2}{Lớp · $D$ · $F$}{Head Q / KV}{$\theta$ RoPE}
\rr{-11}{\href{https://huggingface.co/HuggingFaceTB/SmolLM2-135M/raw/main/config.json}{135M}}{30 · 576 · 1.536}{9 / 3}{100.000}
\rr{-22}{\href{https://huggingface.co/HuggingFaceTB/SmolLM2-360M/raw/main/config.json}{360M}}{32 · 960 · 2.560}{15 / 5}{100.000}
\rr{-33}{\href{https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B/raw/main/config.json}{1,7B}}{24 · 2.048 · 8.192}{32 / 32}{130.000}
\end{tikzpicture}
\caption{Cấu hình gốc cho phép 8.192 vị trí. Lõi hiện tại chỉ nhận 135M với tối đa 512 vị trí.}
\end{figure}
\src{Tên model mở cấu hình gốc. $D$ là chiều ẩn, $F$ là chiều FFN. Mốc \texttt{3ae63f0}, contract v1.2, đặc tả nháp §§0.3, 1.3–1.4. Ba vùng theo đề xuất đóng gói ở \texttt{rmsnorm\_silu\_microarchitecture.pdf}.}
\pagecut
```

# RMSNorm · bảng độc lập với chiều ẩn

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Một token · một tổng $Q$ · một hệ số nghịch căn}
\bx{blk}{a}{18}{-14}{$Q=\sum x_i^2$\\$D$ mã S16}
\bx{blk}{b}{60}{-14}{$Q\to t\to m$\\hệ số có $1/D$}
\bx{hot}{c}{102}{-14}{R192\\$192\times21$ bit}
\bx{mem}{d}{144}{-14}{$u,k$ dùng lại\\$D$ lần}
\joinb{a/b,b/c,c/d}
\node[lab] at (81,-28){$65\,536\le m\le262\,143$ \quad $Q_{\max}=D\,2^{30}$ \quad $b_Q=\lceil\log_2(Q_{\max}+1)\rceil$};
\rh{-41}{Chiều $D$}{Tổng $Q$}{Tích $Q M_t$}{Hai gamma/lớp}
\rr{-52}{576}{U40}{U64}{4,5 KiB}
\rr{-63}{960}{U40}{U64}{7,5 KiB}
\markrow{-74}
\rr{-74}{2.048}{U42}{U66}{16 KiB}
\node[lab] at (81,-86){$M_t$ U24 · cận đủ chứa trước dịch · gamma lưu 32 bit/kênh};
\end{tikzpicture}
\caption{R192 luôn nhìn cùng miền phần trị. Với 2.048 mã cực tiểu, tổng bằng đúng $2^{41}$ nên cần 42 bit.}
\end{figure}
```

- Tính lại hệ số, cận $t,k$ và số dịch cho từng bộ tham số. Giữ đúng quy tắc làm tròn.
- Chuẩn hóa khi cấp lần đầu. Muốn cấp $M$ token/nhịp phải nhân gamma trên $M$ làn.
- Tăng số lớp làm tăng số lượt và dữ liệu hệ số. Chỉ cần một bảng R192 chung.

# SiLU · chiều FFN và độ rộng mã có tác động khác nhau

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.94mm]
\rh{0}{Gate có dấu}{Số địa chỉ}{SiLU S12}{So với S12}
\rr{-11}{S10}{1.024}{1,5 KiB}{$1/4$}
\markrow{-22}
\rr{-22}{S12}{4.096}{6 KiB}{$1$}
\rr{-33}{S14}{16.384}{24 KiB}{$4$}
\rr{-44}{S16}{65.536}{96 KiB}{$16$}
\lane{-58}{Nén theo chênh lệch · kết quả kiểm mã trên máy chủ}
\pill{mem}{39}{-71}{75}{135M · 30 lớp · 0 bước tràn}
\pill{hot}{123}{-71}{75}{Thử thang $4:1$ · 429 bước tràn}
\end{tikzpicture}
\caption{Bảng hoạt động tăng theo số bit gate. Thay chiều FFN chỉ làm tăng số lần tra với cùng độ rộng.}
\end{figure}
```

- Giữ bảng trực tiếp S12. Chỉ nén U2 sau khi kiểm đủ 4.096 địa chỉ mỗi lớp.
- Nếu tràn, đổi cách lưu hoặc nạp bảng thô. Không cắt bước để cố giữ U2.

```{=latex}
\src{Contract §§6, 9. R192 và SiLU từ hàm thực là đề xuất. S10, S14, S16 và tỷ lệ thang $4:1$ là ca giả định, chưa đánh giá chất lượng mô hình.}
\pagecut
```
# FFN · giữ hai nhánh S12, mở rộng tổng trước khi đổi thang

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\bx{mem}{y}{18}{-8}{SiLU, up\\S12 mỗi mã}
\bx{blk}{p}{60}{-8}{Tích S24\\nhân U16}
\bx{hot}{s}{102}{-8}{RNE, chặn\\S12}
\bx{strong}{a}{144}{-8}{Down\\$F$ tích với W8}
\joinb{y/p,p/s,s/a}
\node[lab] at (81,-23){$(-2048)(-128)=2^{18}$ \quad Tổng dương lớn nhất $F\,2^{18}$ \quad S30 chỉ đủ tới $F=2047$};
\rh{-36}{Model}{Độ rộng down}{Cặp W gate/up}{Tile W down}
\rr{-47}{135M}{S30}{72 KiB}{96 KiB}
\markrow{-58}
\rr{-58}{360M}{S31}{120 KiB}{160 KiB}
\rr{-69}{1,7B}{S33}{256 KiB}{512 KiB}
\node[lab] at (81,-81){Cặp $2\times64D$ byte · một tile down $64F$ byte · vòng nạp trước hiện tại 288 KiB};
\end{tikzpicture}
\caption{360M cần bỏ giả định 30 bit thấp luôn đủ. 1,7B có thể chạm $+2^{31}$ ngay trước khi xả.}
\end{figure}
```

- 360M giữ tổng S32. Đường nhân hậu xử lý phải nhận S31 và giữ tích S47.
- 1,7B cần tổng rộng hơn hoặc ghép tổng con chính xác. Không làm tròn giữa các đoạn.
- Khi dùng lại W cho nhiều khối, phải giữ được tile hoặc đổi lịch nạp.

# Tốc độ xả khi tăng số hàng mảng

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.96mm]
\lane{0}{Mảng $M\times64$ · hai cổng SiLU · ba làn tích · mỗi đợt xả 64 cột}
\rh{-13}{$M$ hàng}{Gate / up}{Đỉnh FIFO}{Cách hai đợt}
\rr{-24}{9}{320 / 192}{51 / 43}{576}
\rr{-35}{15}{512 / 320}{56 / 51}{960}
\rr{-46}{32}{1.024 / 704}{60 / 58}{2.048}
\node[lab] at (81,-59){Nhu cầu mỗi đợt $64I$ nhịp \quad $I_g=\lceil M/2\rceil$ \quad $I_u=\lceil M/3\rceil$};
\lane{-71}{Khi tách nhóm · số byte W tiêu thụ mỗi nhịp phát}
\pill{blk}{25}{-82}{47}{135M · 192 B}
\pill{blk}{81}{-82}{47}{360M · 320 B}
\pill{hot}{137}{-82}{47}{1,7B · 2.048 B}
\end{tikzpicture}
\caption{Mô phỏng từng đợt không chặn cho thấy khối SiLU theo kịp. DDR chỉ cấp trung bình 44,7–57,7 byte/nhịp.}
\end{figure}
```

- Đỉnh FIFO đo trước khi lấy mục. Kiểm lại tín dụng, độ trễ và cổng khi tăng $M$.
- Đệm SiLU một khối cần $96M$ byte. Tách nhóm vẫn chỉ cần một khối.

```{=latex}
\src{§§1.3, 2.4, 3.2, 4.1, 6.4. Giả sử tổng hợp lại với $M=n_h$, $G=n_{kv}$ và $N=d_h=64$. Băng thông theo S1–S3 ở 300 MHz. RNE là làm tròn gần nhất, đúng nửa chọn chẵn.}
\pagecut
```

# Softmax D·E8 · mở rộng tổng, giữ 17 bit thương

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Mỗi head · $L$ key hợp lệ · tra sau khi chốt cực đại}
\bx{mem}{e}{18}{-15}{$E$ U8\\$0\ldots255$}
\bx{blk}{s}{60}{-15}{$S=\sum E$\\$255\ldots255L$}
\bx{hot}{r}{102}{-15}{$R$ U17\\một lần/hàng}
\bx{strong}{u}{144}{-15}{$R\,A$ rồi RNE\\$U$ S21}
\joinb{e/s,s/r,r/u}
\draw[arr] (e.south)--++(0,-8) -| (u.south) node[pos=.32,wd,fill=white]{$A=\sum EV,\quad |A|\le128 S$};
\rh{-40}{Số key $L$}{$S$ / $A$}{$k_{\max}$}{$A R$ đủ dùng}
\rr{-51}{512}{U17 / S25}{21}{S41}
\markrow{-62}
\rr{-62}{1.024}{U18 / S26}{22}{S42}
\rr{-73}{2.048}{U19 / S27}{23}{S43}
\rr{-84}{8.192}{U21 / S29}{25}{S45}
\node[lab] at (81,-96){$k=\lfloor\log_2 S\rfloor+5$ \qquad $R=\RN(4095\cdot2^k/S)$};
\end{tikzpicture}
\caption{Quét 2.088.706 mẫu số nguyên. Từ 515 key, S và A đều có thể vượt độ rộng hiện hành.}
\end{figure}
```

- Giữ 17 bước chia, mở rộng số dư. Cận dưới an toàn của $R$ giảm từ 65.521 xuống 65.520.
- Tới 2.048 key, $A$ vừa cổng S27. Với 8.192, cần tách tích hoặc đổi bộ nhân.
- Vẫn kiểm tràn trước khi thu hẹp. Bảng ghi cận đủ, cho phép giữ thanh ghi rộng hơn.

# Bảng mũ đi theo head, bộ đệm điểm đi theo ngữ cảnh

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.90mm]
\rh{0}{Head Q}{Bảng/lớp}{Một hàng, 512}{Một hàng, 8.192}
\rr{-11}{9}{1.152 B}{4,5 KiB}{72 KiB}
\rr{-22}{15}{1.920 B}{7,5 KiB}{120 KiB}
\rr{-33}{32}{4.096 B}{16 KiB}{256 KiB}
\lane{-47}{Khi nào có thể bỏ nửa sau của bảng 256 ô?}
\pill{mem}{39}{-60}{76}{$\min\Delta=0{,}05243$ · 135M}
\pill{hot}{123}{-60}{76}{$\Delta=0{,}04$ · $E[128]=2$}
\node[lab] at (81,-71){Điều kiện $E[128]=0$ tương ứng $\Delta\ge\ln(510)/128\approx0{,}04871$ trên số thực};
\end{tikzpicture}
\caption{Kiểm 270 bảng của 135M đạt. Với thang nhỏ hơn, có thể phải lưu đủ 256 ô mỗi head.}
\end{figure}
```

- Nếu mở bảng, tái sinh từ hàm mũ, kiểm mã và chấm lại theo D03.
- Prefill tính $L(L+1)/2$ cặp hợp lệ mỗi head. Decode thêm một token đọc $L$ key.

```{=latex}
\src{§§8.2–8.3. Bộ đệm chứa điểm S8 của một token theo nháp §6.10, chưa tính đệm, cấp trước và nhãn. Thay đổi độ dài không tự bảo đảm cùng chất lượng.}
\pagecut
```
# RoPE · sai số pha tích lũy theo vị trí tuyệt đối

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.90mm]
\lane{0}{Đếm mã sin và cos khác chuẩn S16 sau khi đã sửa bit · $d_h=64$}
\rh{-13}{Vị trí từ 0 tới}{$\theta=100\,000$}{$\theta=130\,000$}{Mốc mỗi 512}
\rr{-24}{511}{0}{0}{0}
\rr{-35}{1.023}{0}{0}{0}
\markrow{-46}
\rr{-46}{2.047}{267}{114}{0}
\rr{-57}{4.095}{11.282}{6.967}{0}
\rr{-68}{8.191}{100.840}{71.346}{0}
\lane{-81}{Vị trí đầu tiên sai mã khi dùng $pW_j$ trực tiếp với pha 28 bit}
\pill{hot}{40}{-94}{77}{135M, 360M · $p=1358$}
\pill{hot}{123}{-94}{77}{1,7B · $p=1368$}
\end{tikzpicture}
\caption{Sửa một bit chỉ chọn được giữa hai số nguyên kề nhau. Khi lệch pha đủ lớn, cả hai đều sai.}
\end{figure}
```

- Đo trên CPU. Chuẩn 512 vị trí đầu của 135M khớp bộ mã thật.
- Cột cuối đúng cho cả hai giá trị $\theta$. Chưa đo chất lượng mô hình ở ngữ cảnh dài.

# Chia vị trí thành số khối và độ lệch trong khối

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.90mm]
\lane{0}{Ví dụ $p=1358=2\times512+334$ · $p=L_{\rm prev}+t$}
\bx{mem}{b}{18}{-14}{$b=2$\\mốc $P_{b,j}$}
\bx{blk}{r}{18}{-33}{$r=334$\\tích $rW_j$}
\bx{hot}{u}{64}{-24}{Cộng pha\\modulo $2^{28}$}
\bx{mem}{y}{105}{-24}{Nội suy\\sửa bit đích}
\bx{strong}{q}{145}{-24}{Ba tích\\quay Q, K}
\draw[arr] (b.east)--(u.west);\draw[arr] (r.east)--(u.west);\joinb{u/y,y/q}
\node[lab] at (81,-47){$P_{b,j}=\RN(2^{28}\,512b\,\omega_j/(2\pi))\bmod 2^{28}$ \quad $W_j=\RN(2^{28}\omega_j/(2\pi))$};
\rh{-60}{Số vị trí}{Bảng S16 đủ}{Bit sửa}{Tổng nén}
\rr{-71}{512}{64 KiB}{4 KiB}{4,67 KiB}
\rr{-82}{8.192}{1.024 KiB}{64 KiB}{66,42 KiB}
\end{tikzpicture}
\caption{Sinh mốc độc lập từ góc gốc. Độ lệch luôn vừa 9 bit nên có thể giữ bộ nhân pha cũ.}
\end{figure}
```

- Cận sai số trước lấy sàn dưới 0,476 mã. Đã kiểm thêm 8.192 vị trí với $d_h=128$ giả định.
- Mỗi cặp đọc hai bit sửa theo vị trí tuyệt đối. Chia prefill không cho phép quay lại vị trí 0.

```{=latex}
\src{§7 và \texttt{attention\_softmax\_rope.pdf}, tr. 4–5. Bảng tần số và nội suy dùng chung. Tính mỗi mẫu U17 trong ô 18 bit và cả 16 mốc, kể cả mốc 0 ở 8.192 vị trí. Với 512 vị trí bỏ hẳn bảng mốc.}
\pagecut
```

# Bao nhiêu ngữ cảnh vừa trên chip?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{135M · ước tính URAM khi giới hạn số token mới $T$ độc lập với sức chứa KV $L$}
\foreach \y/\tx/\kv/\act/\tot in {-14/{512 / 512}/192/72/264,-25/{512 / 640}/240/72/312,-36/{512 / 704}/264/72/336,-47/{128 / 768}/288/27/315,-58/{128 / 832}/312/27/339,-69/{128 / 1.024}/360/27/387}{
\node[lab,anchor=east] at (30,\y){\tx};
\fill[pattern=north east lines,pattern color=hcmutblue!65] (33,\y-3) rectangle ++(.275*\kv,6);
\fill[pattern=north west lines,pattern color=accentamber] (33+.275*\kv,\y-3) rectangle ++(.275*\act,6);
\node[kpi] at (151,\y){\tot};}
\draw[thick,hcmutdark,dashed] (121,-8)--(121,-75);
\node[lab] at (16,-6){$T$ / $L$};\node[lab] at (121,-6){320};
\node[lab] at (81,-81){Gạch xanh · KV theo §3.2.4 \qquad Gạch vàng · residual, A12 và tích dùng chung với Q, context};
\end{tikzpicture}
\caption{Xử lý ít token mới mỗi lượt tiết kiệm bộ đệm trung gian. KV vẫn phải giữ mọi vị trí cũ.}
\end{figure}
```

- Dự trù $L$ theo bội 64. Với $T=512$, mức 640 đã dùng 312/320 URAM.
- Giảm $T$ xuống 128 đẩy giới hạn dung lượng lên 768. Cần đổi đường Softmax trước khi chạy.
- Đây là cận theo hai nhóm bộ nhớ, chưa tính mọi khối và độ khó đặt mạch.

# Tách byte cuối để giữ KV của 360M trên chip

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Một bank KV · 32 lớp · 512 vị trí · 32.768 từ 64 byte}
\foreach \i in {0,...,6}{
\node[mem,minimum width=19mm,minimum height=13mm] at (10+20.4*\i,-15)
{U\i\\\the\numexpr9*\i\relax…\the\numexpr9*\i+8\relax};}
\node[hot,minimum width=16mm,minimum height=13mm] at (153,-15) {B\\63};
\node[lab] at (81,-29){7 làn URAM × 9 byte \qquad 1 làn BRAM × 1 byte \qquad 8 khối sâu mỗi làn};
\rh{-41}{5 bank}{URAM}{BRAM36}{Mỗi nhịp đọc}
\rr{-52}{8 làn URAM}{320}{0}{320 B}
\markrow{-63}
\rr{-63}{7 làn + 1 byte}{280}{40}{320 B}
\end{tikzpicture}
\caption{Kiểm ánh xạ 2.097.152 byte của một bank, cả ghi từng phần của K lẫn cách đánh địa chỉ V.}
\end{figure}
```

- Tắt ECC. Dùng chế độ cho phép ghi riêng byte thứ chín. BRAM dùng $4096\times9$.
- Đọc hai nhánh cùng địa chỉ, căn trễ rồi ghép. Kiểm mặt nạ tại mọi biên khối.

```{=latex}
\src{AMD \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Byte-Write-Enable-Function}{UG573, Byte Write Enable} và \href{https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Data-In-Buses-DIN_A-DIN_B}{DIN}. Đây là thay đổi bố trí so với quy ước chỉ dùng 64 bit của nháp §3.2.1. Chưa xác nhận bằng RTL.}
\pagecut
```
# Chọn bước mở rộng đầu tiên cho 360M

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet]
\lane{0}{Đề xuất · 15 hàng × 64 cột · 5 nhóm · ngữ cảnh 512 · tối đa 270 token/lượt}
\pill{mem}{43}{-12}{83}{0…269 · 18 khối đủ}
\pill{blk}{124}{-12}{74}{270…511 · 17 khối}
\node[lab] at (81,-23){Biên tại 270 · giữ 14 byte đầu trong từ K của các vị trí 256…319};
\rh{-36}{Chia 512 token}{Khối 15 hàng}{Nhịp FFN/lớp}{W mỗi prompt}
\rr{-47}{Một lượt}{35}{4.032.000}{345 MiB}
\rr{-58}{256 + 256}{36}{4.147.200}{690 MiB}
\markrow{-69}
\rr{-69}{270 + 242}{35}{4.032.000}{690 MiB}
\rr{-80}{Ba lần 135 + 107}{35}{4.032.000}{1.380 MiB}
\node[lab] at (81,-93){Số nhịp phát lý tưởng · W8 đọc lại cả decoder và LM head mỗi lượt · chưa cộng hệ số};
\end{tikzpicture}
\caption{Tận dụng trọn 18 khối ở lượt đầu tiết kiệm 115.200 nhịp phát FFN mỗi lớp so với chia đều.}
\end{figure}
```

- Ước tính **310 URAM** cho KV và tích. **415 BRAM36** cho phần đã bố trí, xem phụ lục.
- Chèn 64 từ đệm trước hệ số tích ở 360M để tách bank đọc up và tích.

# Quyết định nào nên chốt bây giờ?

```{=latex}
\figstart
\begin{tikzpicture}[nb,sheet,y=.97mm]
\rh{0}{Mức}{Giữ}{Tính lại}{Điều kiện}
\rr{-11}{Số học}{RNE, bão hòa}{Cận và thang}{Kiểm mọi bảng}
\rr{-22}{Sinh hệ số}{Công thức}{Bảng, nén}{So từng mã}
\rr{-33}{Tổng hợp}{Nguyên lý OS-G}{Làn, cổng, FIFO}{Đủ tốc độ đỉnh}
\rr{-44}{Lúc chạy}{Thứ tự nhân quả}{$T,L_{\rm prev}$}{Đúng giới hạn}
\lane{-57}{Ba mốc quyết định}
\pill{mem}{26}{-70}{50}{135M · giữ thiết kế}
\pill{blk}{81}{-70}{50}{360M · chia lượt}
\pill{hot}{136}{-70}{50}{1,7B · đổi bộ nhớ}
\draw[arr] (51,-70)--(56,-70);\draw[arr] (106,-70)--(111,-70);
\end{tikzpicture}
\caption{Giữ cách tính trong miền đã kiểm, xác nhận lại độ rộng và chất lượng cho mỗi bộ tham số mới.}
\end{figure}
```

- 360M cần xử lý phần dư ở LM head. Với 1,7B, riêng KV cần 48 MiB tại 512 vị trí.
- Chưa chấm 360M hoặc 1,7B trên dữ liệu ngôn ngữ. Không suy chất lượng từ dung lượng hoặc sai số cục bộ.

```{=latex}
\src{Theo D03–D06. Lựa chọn cho 360M là phương án nghiên cứu tiếp. Cần kiểm lại DDR, xung đột cổng, số bit, ánh xạ mảng và chất lượng trước khi mở phạm vi lõi. Mã kiểm và phép tính ở cuối Markdown.}
```

```{=html}
PHỤ LỤC  ·  Phạm vi và phép tính để rà soát

Đây là phần mở rộng của hai ghi chú rmsnorm_silu_microarchitecture.md
và attention_softmax_rope.md. Khi mô tả Softmax khác nhau, dùng đúng
../design/numerical_contract.md v1.2 §§8, 14 với D·E8. RoPE ở §7 định
nghĩa mã bảng S16. Nội suy có bit sửa và quay ba tích là phương án
phần cứng kiểm theo mã đó. Tại 3ae63f0, contract vẫn đánh dấu RoPE,
RMSNorm và SiLU tạm thời. Ghi chú lấy các phương án đã chọn để phân
tích, không thay đổi trạng thái của chúng. Đối chiếu cả nháp làm
việc §§3.1.5, 6.9 và 6.10 trên nền 3ae63f0. Dùng một hàng điểm,
thứ tự QK rồi PV của cùng token và hệ số theo head xếp chung.

Thông số gốc và điều kiện suy rộng
  ../PROJECT.md §3, ../DECISIONS.md D03–D06, ../design/compute_core/
  00-ranh-gioi.md §§0.2–0.4, 01-tong-quan.md §§1.3–1.4,
  02-so-hoc.md §§2.4–2.7, 03-du-lieu-bo-nho.md §§3.1–3.6,
  04-matmul-os-g.md §§4.1, 4.7–4.9, 06-hau-xu-ly.md §§6.3–6.7.
  Cấu hình SmolLM2-135M, 360M và 1.7B lấy từ HuggingFaceTB, xem
  ba liên kết ở hình 2. Cả ba có SiLU, epsilon 1e−5, từ vựng 49152,
  dùng chung embedding và LM head, không bật rope_scaling.
  Dùng batch 1, W8, biên A12, KV8, residual S16 cho cả ba để so cấu
  trúc. Chỉ 135M có tham số lượng tử thật. Các cận độc lập trọng số.
  M=n_h, G=n_kv, Rg=M/G hàng mỗi nhóm, N=d_h=64. Đặt C=ceil(T/M).
  T là sức chứa token mới khi định cỡ bộ nhớ và số token mới khi
  đếm một lượt. L là sức chứa KV hoặc số key hợp lệ của một hàng
  như ghi tại hình. Một lượt có tiền tố dài P tạo T hàng có P+1
  tới P+T key, tổng TP+T(T+1)/2 mỗi head. Mặt nạ vẫn cần khi đệm.
  Không đồng nhất số key với lượng công việc QK đã đệm theo tile.

I. Điều có thể cố định và điều phải tính lại

  1. RMSNorm. Cận Q theo S16 kể cả mã −32768. Thang mới làm thay
  M_t và s_t. Chọn độ rộng t đủ RNE((D·2^30)·M_t/2^s_t)+epsilon
  lớn nhất. Tính tại cả hai đầu miền để kiểm k và số dịch, kể cả
  dịch âm, bão hòa phần trị ở 262143. Cận U70 của 135M không phải
  hằng số chung. R192 chỉ dùng m sau chuẩn hóa, nên giữ được các
  nút và phép làm tròn toàn tử nếu giữ miền phần trị và tỉ lệ u.
  Lưu hai bộ gamma D kênh mỗi lớp và một bộ cho final. Lớp đầu
  lấy embedding S8. Khi tăng D, tăng số tile giảm tổng, vẫn một
  hệ số nghịch căn cho mỗi token mỗi lần norm. Giữ Q theo token,
  cộng khi cột có hiệu lực. Chặn dữ liệu cuối vẫn là bắt buộc.
  Với ít hơn M bộ áp gamma, muốn cấp M mã/nhịp phải tính trước để
  bù phần thiếu. Chia thời gian cho bộ nghịch căn dễ hơn vì nó chỉ
  phải nhận M tổng mỗi D nhịp khi xả tile cuối liên tiếp.

  2. SiLU. 2^b_g · b_y bit cho một lớp. Bảng không tăng theo D,F
  khi giữ cùng thang gate và SiLU trong mỗi lớp. Với thang riêng
  từng kênh, cần đổi cách tạo địa chỉ hoặc tăng số bảng theo số
  nhóm thang thực sự khác nhau. Tra S12 vẫn là lựa chọn ưu tiên.
  Ở 30 lớp hiện tại, δ_gate/δ_y từ 1 đến 2,05876. Kiểm d+1 ở nửa
  âm, d ở nửa dương, d là hiệu hai mã kề. Tất cả vừa U2. Cặp giả
  định 0,01 và 0,0025 cho 429 bước vượt, lớn nhất 5 sau đổi mã.
  Phải giải nén ngược rồi so từng mã khi đóng gói. Tăng độ rộng
  lưu chênh lệch là thay đổi bố trí nếu khớp. Khi không còn vừa
  khối hệ số, phải tăng số trang. Nếu đổi gate thành S16, bảng
  65536 ô và thời gian giải nén 32768 nhịp hai làn là lý do xét
  lại PWL hoặc phân đoạn. Không có số đo chất lượng cho trường hợp đó.
  Với S12 và hai làn bung, 2048 nhịp cộng khởi động và đuôi. Sau
  vòng Q đầu ở chế độ tách, còn tối thiểu (Rg+1)D nhịp phát Q/K/V,
  lần lượt 2304, 3840, 4096. Phải giữ cổng đọc và chờ đúng lớp sẵn.

  3. FFN. Hai mã S12 có tích S24, nhân U16 ra S40, RNE và chặn
  một lần để tạo S12 vào down. F ảnh hưởng tới số lần lặp và độ
  rộng tổng down. Độ rộng đủ cho K tích là 1+bit_length(K·2^18).
  Với K=D, ba cỡ cần 29, 29, 31 bit. Với K=F cần 30, 31, 33 bit.
  Tổng S32 bao phủ tối đa 8191 tích theo cận độc lập trọng số.
  Trường hợp 8192 có phản ví dụ cụ thể khi mọi cặp là (−2048,−128).
  Không cắt 32 bit ở xả trước khi ghép tổng con. Nếu chứng minh
  biên chặt hơn theo W thật, phải kiểm lại từng hàng khi nạp.
  Đổi độ rộng nguyên giữ chính xác phép tính nhưng cần cập nhật
  miền hỗ trợ, định dạng và bằng chứng trước khi dùng model mới.

  Thông lượng. Với M hàng đầy, mỗi đợt có N cột. Nếu mỗi lần lấy
  cách I nhịp, yêu cầu đều là N·I ≤ D khi các tile có cùng chiều
  K=D. Điều kiện này chưa đủ xác nhận không nghẽn ở biên pha.
  Đỉnh FIFO xả đo trước lần lấy là 64−ceil(63/I) cho một đợt rỗng
  đầu vào ở thời điểm trước đợt. Cặp gate/up dùng chung đệm SiLU.
  Cần chốt cột cuối gate trước khi đọc, và không ghi đè khi còn up.
  Với I_g=5,8,16, trễ giả định 24 nhịp, thời điểm hoàn tất tương đối
  63·I_g+24 là 339,528,1032, đều nhỏ hơn D. Chưa tính chờ W và hệ số.
  Nếu giảm chiều D nhưng tăng số hàng, có thể phải nhân bản cổng.
  Độ sâu tính bằng số mục không nói lên số bit khi tăng M.

  4. Softmax. 255≤S≤255L. Bề rộng an toàn gồm bit_length(255L)
  cho S và 1+bit_length(128·255L) cho A. L=514 cho S tối đa 131070.
  L=515 cho 131325. Vì k=floor(log2 S)+5, 2^k/S=32 tại đầu
  miền lũy thừa hai và tỷ lệ nằm trong (16,32] trên toàn miền.
  Do vậy R=RNE(4095·2^k/S) thuộc [65520,131040]. Dùng tử 12+k_max
  bit, cột phép chia rộng đủ dịch trừ, vẫn 17 bit thương. Kiểm
  tất cả S từ 255 đến 2088960 bằng chia lấy dư và dịch trừ.
  |A·R| ≤128·S·R ≤128·(4095·2^k+S/2) <524164·2^k.
  Sau RNE, |U|≤524164. Bề rộng bảng hình 7 là cận từ tương quan
  này. Nếu giữ tích theo tổng độ rộng hai toán hạng, có thể cần
  nhiều hơn. Không bỏ bit trước phép nhân dựa trên cận đầu ra.
  Với DSP48E2 có ngõ 27×18 có dấu, U17 mở rộng dấu 0. Từ L=2057
  trở đi, S27 cho A không còn được bảo đảm bởi cận này.

  Theo nháp §6.10, giữ một hàng điểm S8, dung lượng M·L byte,
  chưa tính căn theo bề rộng cổng. Hàng kế chờ giải phóng hàng cũ.
  Bộ chia nhận một S mỗi nhịp, thời gian chờ sau key cuối khoảng
  DIV_LAT + M nhịp khi thanh ghi trống. Mục xả PV giữ tại FIFO xả
  nếu hệ số chưa đủ. Khi tăng M, kiểm lại độ sâu, chỗ giữ ở cap và
  số lần chờ. Không mặc định FIFO E luôn có thể che thời gian chia.
  Giữ một R cho mỗi head của hàng, không chuẩn hóa từng khối key.

  Ngưỡng d=128. Khi δ_score nhỏ, phần đuôi không còn bằng 0. Phải
  kiểm T[0]=255, T[128]=0 trên từng head, không mặc định độ rộng
  128 địa chỉ. Bảng 256 ô vẫn tra trực tiếp, nhưng sẽ khác quy tắc
  cắt miền v1.2 khi đuôi khác 0. Ngay cả khi cắt miền đúng, mã E8
  có thể làm mất nhiều khối lượng xác suất ở hàng dài. Với thang
  nhỏ nhất của 135M, hiệu 119 cho E thực 0,49747 rồi làm tròn về 0.
  Nếu một key đạt cực đại, còn 511 key cùng hiệu này thì nhóm bị
  mất có trọng số thực gần 50%. Đây là phản ví dụ nhân tạo,
  không là kết quả trên mô hình. Đánh giá lại chất lượng chuỗi dài
  khi có model và giao thức phù hợp. Giữ selection và heldout tách
  biệt. Không chuyển kết quả §14.3 sang ngữ cảnh hay model khác.

  5. RoPE. Với tần số cố định ω_j=θ^(−2j/d_h), dùng r=p mod 512,
  b=floor(p/512) và P_b,j ở hình 10. Phải tính mốc từ ω_j thật,
  không từ 512b·W_j đã làm tròn. Với b=0, đúng mạch cũ. Với b>0,
  thêm một lần đọc mốc theo (b,j), cộng modulo trước tra. Có thể
  tính mốc trước khi dùng j. Không suy ra tự động cùng độ trễ.
  Lỗi pha do làm tròn mốc và bước không quá (r+1)π/2^28 radian.
  Hàm sin, cos có độ dốc và đạo hàm bậc hai bị chặn bởi 1. Nội suy
  bước π/512 có sai số tối đa (π/512)^2/8. Bảng T lượng tử ở thang
  gấp 4, sai số quy ra S16 không quá 1/8. Tổng cận mã là
  32767·(512π/2^28+(π/512)^2/8)+1/8 = 0,475552 < 1/2.
  Vậy kết quả RNE đích thuộc {floor(x),floor(x)+1} với x là nội
  suy có dấu. Bit thấp của đích chọn đúng mã. Cần giữ đủ bit trước
  lấy sàn, đặc biệt với góc âm. Kết luận dùng mốc và bước làm tròn
  đúng, góc tuyến tính theo vị trí. Không áp dụng nguyên xi cho
  RoPE scaling động, tần số theo lớp hoặc đổi thang hệ số.
  Tổng dung lượng logic bằng 257·18 + (d_h/2)·26 + L·d_h bit,
  cộng ceil(L/512)·(d_h/2)·28 bit nếu dùng bảng mốc. Bảng sửa
  vẫn tăng tuyến tính với L. Ở d_h=128, cần ghép hai tile 64 cột
  của mỗi head và giữ đúng cặp split-half. Có thể hoán vị từng cặp
  trước khi đóng gói. Thử góc 128 chưa kiểm đường ghép hai tile.
  Nhu cầu quay một tile Q/K là 32·M cặp, một cặp mỗi hai nhịp
  tiêu thụ đúng 64M=D nhịp. Đỉnh FIFO xả 56,58,62 cho ba cỡ theo
  lịch lấy hai cột kề mỗi 2M nhịp. Không dư tốc độ ở tải đầy.
  Nếu giả sử trễ 31 từ lúc phát cặp, thời gian chờ làn cuối cộng
  trễ là 2M−1+31 = 48,60,94. Cần kiểm tín dụng và đuôi, nhất là
  khi chia sẻ DSP hoặc giữ thêm tầng mốc. Không làm tròn giữa
  ba tích, giữ phép chia RNE cho 32767 và requant riêng sau quay.

II. Bộ nhớ, địa chỉ và lịch phát

  Các số tính theo khối vật lý, không lấy byte chia chung toàn chip.
  Với d_h=64, một bank KV cần Z=2·n_L·64·ceil(L/64) từ khi đệm
  cả K và V. Cách cũ dùng 8G·ceil(Z/4096) URAM, hỗn hợp dùng
  7G·ceil(Z/4096) URAM và G·ceil(Z/4096) BRAM36. Bảy làn 72 bit
  giữ 63 byte đầu. Làn 4096×9 dùng 8 bit cho byte cuối, không bật
  ECC, BWE_MODE=PARITY_INDEPENDENT cho URAM. Dùng một đọc và một
  ghi, cấm đọc dữ liệu chưa xác nhận. Mô phỏng ánh xạ bằng mảng
  byte và mặt nạ không xác nhận RAM thật, độ trễ hay định tuyến.

  Gọi C=ceil(T/M). Từ 72 bit mỗi bank cho residual, A12, vùng P
  lần lượt là CD/4, 11CD/64 và max(11CF/64,24CD/64). Số 24 gồm
  8 từ Q S8 và 16 từ context trong ô 16 bit. Bố trí như ghi chú
  RMSNorm, P đổi chủ sau khi O đọc hết. Làm tròn riêng từng vùng
  theo độ sâu 4096. Nếu residual dư không quá 256 từ sau bội 4096,
  có thể đưa phần dư vào một BRAM18 dạng 1024×18 mỗi bank. Ghi
  A12 và P theo nhóm sáu mã, đặt lại ở mỗi tile. Đề xuất bank
  (t+Rg·j) mod M cho tile j, cộng thêm c ở residual. Khi j=G·p+g,
  t=r<Rg, các bank r+Rg·g khác nhau. Với Q và context, biểu thức
  cũ (t+64h+d) mod M chỉ cho M/gcd(M,64) bank phân biệt khi biến
  thiên head h. Hệ số bước theo head là 1,4,0 cho M=9,15,32.
  Dùng (t+h+d) mod M để đọc đồng thời M head và ghi context,
  kiểm riêng xung đột khi ghi Q tách. Mặt nạ và ghép từ thuộc
  đường ghi, không được tự suy ra từ độ dài tensor.

  Phương án cho 360M, T tối đa 270, C=18, L=512. Dùng 15 bank cho
  các vùng dữ liệu. Tính theo BRAM36 và URAM288 như sau.
    KV   5 bank × 8 tầng × (7 URAM + 1 BRAM36)     280 U     40 B
    P    15 bank × ceil(max(7920,6480)/4096)         30 U
    R    15 bank × ceil(18·960/2048), S16 ở ×18             135 B
    A    15 bank × ceil(2970/512) từ ×72                     90 B
    W    5 làn 96 KiB thay 3 làn, 24 khối/làn                120 B
    Hệ số 15 bank × 2 nửa 1024×36                            30 B
    Cộng riêng những vùng trên                        310 U 415 B
  Còn danh nghĩa 10 URAM, 305 BRAM36 theo S4. Chưa tính bộ gom
  KV, hệ số LM, bảng dùng chung, ROM, FIFO, điểm, logits, SiLU,
  DMA và điều khiển. Không có kết luận toàn lõi vừa một SLR.
  Ở 135M, T=256, L=1024, cách hỗn hợp tương tự dùng 315 URAM
  và 45 BRAM36 cho KV, thêm 270 BRAM36 nếu cả R,A,P vào BRAM.
  Cần kiểm bộ đếm cache_len chứa được 1024, tức ít nhất 11 bit.
  Cũng cần rà soát độ rộng địa chỉ, cổng lệnh, mặt nạ và thời gian
  chạy. Ở 1,7B ngay cả KV thô 48 MiB đã vượt S4. Cần xét nhiều
  vùng FPGA hoặc bộ nhớ ngoài và lịch truyền theo cụm head.
  Không tự đổi giao diện chung hoặc giả định được cấp thêm SLR.

  Khối hệ số lớp theo nháp đang làm việc §3.1.5. Đầu tiên dùng
  4D+2G·64+2F từ cho các bảng Linear và context. Cộng 2M+G từ
  hệ số theo head và 32M từ bảng mũ, căn mỗi bảng lên 64 từ.
  Với 135M, có thể bắt đầu bảng tích ở 6144 thay cho 6208 trong
  đề xuất cũ. Chênh 3 bank với up, hai nhóm 3 bank không trùng.
  Với 360M, 10176/64 trừ 5120/64 bằng 79, chia 15 dư 4. Hai
  nhóm 5 bank trùng một bank khi cùng đọc qua cổng A. Thêm 64 từ
  đệm để bắt đầu tại 10240, lệch 5 bank. Đây là cách tránh tranh
  cổng khi chưa thay lịch đọc. Không đổi vị trí hệ số 135M trong
  đặc tả ở bước khảo sát. Cộng F cho tích, 2D cho gamma, 257 cho
  SiLU và 8 vô hướng. Ba tổng 9097,14985,42377 từ, làm tròn
  4 KiB thành 36,60,168 KiB khi nén U2 và E[128]=0. Trường hợp
  M=G=32, cả 32 bank đều trùng cho một lượt up và tích cùng cổng.
  Khi đó cần đọc trước hoặc tách cổng. Trường hợp tăng kích thước
  từ vựng, tính lại ceil(n_V/64) tile và ceil(ceil(n_V/64)/G)
  vòng, chặn cột đệm trong argmax. Với 360M, 768 tile chia 5 dư 3.
  Duy trì đúng cùng mã W giữa LM head và embedding.

  Chia prefill. Với 360M và 512 token, hai lượt 270 + 242 giữ 35
  khối, không mất lượt phát so với một lượt. Một khối FFN cần
  2·40·960+15·2560=115200 nhịp. KV nối tiếp, vị trí RoPE vẫn
  tuyệt đối. Không đưa token dự đoán của lượt trung gian vào prompt.
  Khi ghi K tại 270, 14 byte đầu của nhóm 256…319 đã thuộc lượt
  trước. Khi lần lượt chạy toàn bộ các layer, mỗi lượt đều đọc lại
  W. Kích thước W8 đọc mỗi lượt là n_L·(2D²+2DG·64+3DF)+n_V D.
  Ba giá trị bằng 128,25, 345 và 1632 MiB. Không cộng bản embedding
  đầy đủ vào lưu lượng LM. Chỉ riêng W 360M ở 13,4…17,3 GB/s cần
  khoảng 20,9…27,0 ms dịch vụ/lượt, chưa tính phần còn lại. Đổi
  số nhóm không tự rút ngắn giới hạn này. Một lượt 512 của 360M
  cần 340 URAM ở cùng cách bố trí, vượt S4. Nếu nhả KV ra ngoài
  hoặc đổi bố trí, phải tính lại tất cả. Lịch 270 + 242 là lựa
  chọn trong các trường hợp trên, không chứng minh tối ưu toàn cục.

III. Tái lập

  Chạy từ src/tinyllm/quantize. Python 3.12.3, NumPy 2.2.3, CPU.
  Kiểm cuối trả 0. Đầu vào là config và coefficients trong
  results/numerical/shared_smooth/artifact_fold. Mã băm SHA-256
  96823321f8c8ab10c9c3ed456dcb53e8f429e833b274e4c69176ba7237bf44a8
  a30f7b8649c5fe676c103922b678ccafbbf3255999f79a889eac00cdbbfe3cea
  Không nạp trọng số model lớn, không chạy selection hoặc heldout.
  Không dùng bộ sinh ngẫu nhiên. Các thử nghiệm trên góc và lịch
  đều tất định. Các bảng độ rộng là cận, không phải số đo FPGA.
```

<!--
```bash
set -eu
awk '/^FILE extent.py$/{f=1;next} f&&/^```$/{exit} f&&!/^```/{print}' \
  ../docs/notes/nonlinear_scalability.md | .venv/bin/python -
```

FILE extent.py
```python
"""Launch in src/tinyllm/quantize with .venv/bin/python. No model inference."""
import json,math
from pathlib import Path
import numpy as np
from safetensors.numpy import load_file
path=Path('results/numerical/shared_smooth/artifact_fold')
codes=load_file(str(path/'coefficients.safetensors'))
cfg=json.loads((path/'config.json').read_text())
assert cfg['name']=='w8a12kv8_smoothquant_shared_fold_d_e8'
fmt=cfg['formats']
print('numpy',np.__version__)
def ceil(a,b): return (a+b-1)//b
def phase(theta,H):
    B=28
    L=8192
    mask=2**B-1
    p=np.arange(L,dtype=np.int64)[:,None]
    omega=theta**(-np.arange(H//2)/(H/2))
    def quant(v): return np.rint(v).astype(np.int64)
    Y=32767*np.stack([np.cos(p*omega),np.sin(p*omega)])
    ref=quant(Y)
    if (theta,H)==(100000,64):
        assert np.array_equal(np.stack([codes['rope.cos'],codes['rope.sin']]),ref[:,:512])
    T=quant(131068*np.sin(np.arange(257)*np.pi/512))
    w=quant((2**B/(2*np.pi))*omega)
    block=np.arange(0,L,512)[:,None]
    anchor=quant((2**B/(2*np.pi))*block*omega)&mask
    for tag,u in [('orig',p*w),('block',anchor[p[:,0]//512]+(p%512)*w)]:
        a=np.stack([u+(1<<26),u])&mask
        sign=1-2*(a>>27)
        rev=(a>>26)&1
        i=(a>>18)&255
        frac=a&262143
        j=np.where(rev,256-i,i)
        z=sign*((T[j]<<18)+frac*(T[j+1-2*rev]-T[j]))
        floor=z>>20
        rebuilt=floor+((floor^ref)&1)
        bad=rebuilt!=ref
        loc=np.argwhere(bad)
        print('phase',theta,H,tag,[(n,int(bad[:,:n].sum()),
              round(float(abs(z[:,:n]/2**20-Y[:,:n]).max()),6)) for n in (512,1024,2048,4096,8192)],
              'first',int(loc[:,1].min()) if len(loc) else None)
        if tag=="orig" and H==64 and theta==100000:
            assert not bad[:,:512].any() and int(loc[:,1].min())==1358
        if tag=='block':
            assert np.array_equal(rebuilt,ref)
for theta,H in [(100000,64),(130000,64),(100000,128)]: phase(theta,H)
print('phase bound',.125+32767*(math.pi/512)**2/8+32767*math.pi*512/2**28)
def silu(g,v):
    x=np.arange(-2048,2048,dtype=float)*g
    return np.rint(x/(1+np.exp(-x))/v).clip(-2048,2047).astype(np.int64)
def u2(y):
    d=np.diff(y.reshape(2,-1),axis=1)+np.array([[1],[0]])
    return int(d.min()),int(d.max()),int(((d<0)|(d>3)).sum())
scores=[]
sg=[]
for layer in range(30):
    name=f'model.layers.{layer}.'
    g,v=[fmt[name+'mlp.'+t]['scale'] for t in ['gate_proj.output','silu_output']]
    sg.append((g/v,u2(silu(g,v))))
    delta=fmt[name+'self_attn.score']['scale']
    z=np.rint(255*np.exp(-np.array(delta)[:,None]*np.arange(256))).astype(int)
    assert (z[:,0]==255).all() and not z[:,128:].any()
    assert np.array_equal(z[:,:128],codes[name+'self_attn.softmax_exp'])
    scores.extend(delta)
print('U2',min(sg),max(sg),sum(q[2] for _,q in sg),'counterexample',u2(silu(.01,.0025)))
print('scores',min(scores),max(scores),math.log(510)/128,round(255*math.exp(-.04*128)))
s=np.arange(255,255*8192+1,dtype=np.int64)
k=np.frexp(s.astype(float))[1]+4
num=4095<<k.astype(np.int64)
q,r=divmod(num,s)
R=q+((2*r>s)|((2*r==s)&(q%2==1)))
assert np.array_equal(np.rint(num/s).astype(np.int64),R)
P=128*s*R
for L in [512,514,515,1024,2048,4096,8192]:
    sel=slice(0,L*255-254)
    bound=255*L
    print('D-E8',L,int(bound).bit_length(),(128*bound).bit_length()+1,k[sel][-1],
          R[sel].min(),R[sel].max(),int(P[sel].max()).bit_length()+1,
          int(np.rint(P[sel]/(1<<k[sel].astype(np.int64))).max()))
def budget(D,F,M,G,layers,T,L):
    n=64
    R=M//G
    assert D==M*n and M==G*R and F%n==0
    C=ceil(T,M)
    KV=G*8*ceil(2*layers*ceil(L,n)*n,4096)
    x=C*D//4
    a=C*(D//64)*11
    prod=C*(F//64)*11
    att=C*(D//64)*24
    y=max(prod,att)
    tail=int(0<x%4096<=256)
    U=M*(ceil(x,4096)-tail+ceil(a,4096)+ceil(y,4096))
    BR=M*(ceil(C*D,2048)+ceil(a,512)+ceil(y,512))
    base=4*D+2*G*n+2*F
    slot=base+64*(ceil(2*M+G,64)+ceil(M*32,64))
    up=2*D+2*G*n+F
    def overlap(start):
        return len({(up//64+i)%M for i in range(G)}&{(start//64+i)%M for i in range(G)})
    print('before padding',slot,overlap(slot))
    if M>=2*G:
        while overlap(slot): slot+=64
    words=slot+F+2*D+257+8
    col={(up//64+g)%M for g in range(G)}
    col2={(slot//64+g)%M for g in range(G)}
    print(D,'T,L',T,L,'KV,act,total,tailBR18',KV,U,KV+U,tail*M,
          'depths',x,a,prod,att,'allBR',BR)
    if T!=512 or L!=512: return
    print('layer words',words,ceil(words,1024)*4,'KiB','bank collisions',len(col&col2),
          'offset',slot,up)
    print('Q bits',(D<<30).bit_length(),'K bits',[(k<<18).bit_length()+1 for k in (D,F)])
    print('G,U,pair,unpack window',64*ceil(M,2),64*ceil(M,3),64*M,(R+1)*D,
          'drain peaks',[64-ceil(63,ii) for ii in (ceil(M,2),ceil(M,3))])
    print('banks Q',len({64*h%M for h in range(M)}),
          'slope',64%M,'heads',M,'div',17+3+M-1)
    print('shared tile KiB',2*D//16,F//16,'split B/clk',G*n,'Vtail',768%G)
    for j in range(0,F//64,G):
        b=[(r+R*(j+g))%M for r in range(R) for g in range(G) if j+g<F//64]
        assert len(set(b))==len(b)
    for u in range(64):
        assert len({(h+u)%M for h in range(M)})==M
    weights=layers*(2*D*D+2*D*G*n+3*D*F)+49152*D
    print('W lower bound bytes',weights,weights/(2**20),'W with embedding copy',weights+49152*D)
for shape in [(576,1536,9,3,30),(960,2560,15,5,32),(2048,8192,32,32,24)]:
    for T,L in [(512,512),(128,512),(128,768),(128,1024),(128,8192)]:
        budget(*shape,T,L)
for T,L in [(512,640),(512,704),(128,832)]: budget(576,1536,9,3,30,T,L)
budget(960,2560,15,5,32,128,384)
budget(576,1536,9,3,30,256,1024)
for T in [128,256,270,512]:
    budget(960,2560,15,5,32,T,512)
    C=ceil(T,15)
    depth=8
    print('360M hybrid',T,7*5*depth+15*ceil(C*40*11,4096),
          5*depth+15*(ceil(960*C,2048)+ceil(C*15*11,512))+120+30)
def mixed():
    # Both K and V, all layers of one 360M bank. Address high bits select depth.
    A=np.arange(32768,dtype=np.int64)[:,None]
    b=np.arange(64)
    target=((A*101+b*31+(A>>12)*7)&255).astype('uint8')
    U=np.zeros((8,4096,7,9),dtype=np.uint8)
    B=np.zeros((8,4096),dtype=np.uint8)
    for first,last in [(0,1),(1,9),(9,24),(24,60),(60,63),(63,64)]:
        for col in range(first,last):
            if col<63:
                U[A[:,0]>>12,A[:,0]&4095,col//9,col%9]=target[:,col]
            else:
                B[A[:,0]>>12,A[:,0]&4095]=target[:,col]
        out=np.concatenate((U.reshape(-1,63),B.reshape(-1,1)),axis=1)
        assert (out[:,:last]==target[:,:last]).all() and not out[:,last:].any()
    # Bijective K transpose and V layout over each layer.
    index=np.arange(512)[:,None]
    dim=np.arange(64)
    for addr,col in [(index//64*64+dim,index%64),(512+index,dim)]:
        k=addr*64+col
        assert np.array_equal(np.sort(k.ravel()),np.arange(k.min(),k.min()+32768))
    print('KV bytes per bank',out.size)
mixed()
# Causal valid pairs are unchanged under prompt splitting.
for T in (128,256,512):
    lengths=[start+q+1 for start in range(0,512,T) for q in range(T)]
    assert lengths==list(range(1,513))
    print('chunk',T,'pairs',sum(lengths),'360M G/U+D cycles',
          512//T*ceil(T,15)*(2*960*40+15*2560))
# Exact recurrence for 17-bit normalized quotient across all denominators.
rem=num.copy()
floor=np.zeros_like(num)
for bit in range(16,-1,-1):
    take=rem>=(s<<bit)
    rem-=take*(s<<bit)
    floor|=take.astype(np.int64)<<bit
assert np.array_equal(floor,q) and np.array_equal(rem,r)
print('restoring',len(rem))
# Proposed 360M scheduling. Token 270 shares a K word with the earlier chunk.
for chunks in ((512,),(256,256),(270,242),(135,135,135,107)):
    C=sum(ceil(T,15) for T in chunks)
    total=0
    seen=np.zeros((8,64),bool)
    for T in chunks:
        for p in range(total,total+T):
            slot=p//64,p%64
            assert not seen[slot]
            seen[slot]=True
            assert seen.sum()==p+1
        total+=T
    assert seen.all()
    print(chunks,C,C*115200,'cycles',len(chunks)*345,'MiB')

for m in (9,15,32):
    # One active lane pair every two cycles, pop two adjacent columns per group.
    # A column consumes a drain credit. Here output accepts pair results immediately.
    launch=2*m
    assert 32*launch==64*m
    arrivals=[c for c in range(64)]
    for gap in (launch,ceil(m,2),ceil(m,3)):
        pop=[j*gap+off for j in range(32) for off in (0,1)] if gap==launch else [i*gap for i in range(64)]
        peak=max(1+c-sum(p<c for p in pop) for c in arrivals)
        print('burst',m,gap,peak,pop[-1])
# synthetic lost mass for repeated tails, independent of selection
print('threshold',255*math.exp(-min(scores)*119))
```
-->
