# Hình vẽ trong ghi chú (figure-first)

Hình là phương tiện giải thích chính; chữ chỉ làm nhãn và kết luận. Vẽ bằng
TikZ/pgfplots trong khối ```` ```{=latex} ````. Màu và kiểu dùng chung nằm ở
`scripts/header.tex`, định nghĩa một lần: **không chép lại vào từng ghi chú**.
Ghi chú cần kiểu riêng thì thêm `\tikzset{...}` ở đầu file (kiểu cùng tên sẽ
ghi đè kiểu chung).

## Quy tắc chung

- Mỗi hình trả lời **một câu hỏi**; chú thích hình nêu câu trả lời đó (≤ 25 từ).
- Nhãn trong hình ≤ 4 từ; con số ghi thẳng lên hình (bit, chu kỳ, KiB, ms).
- Hình rộng đúng một dòng chữ (≈ 16 cm). Nếu tràn, giảm khoảng cách giữa
  các khối trước, rồi mới `\resizebox{\linewidth}{!}{...}`; chữ sau khi co
  không nhỏ hơn cỡ `\scriptsize` (kiểm tra bằng ảnh).
- Bọc hình trong `figure[H]` kèm `\caption`, và dùng `[nb]` cho `tikzpicture`.
- Cần so sánh qua nhiều hình thì dùng cùng bố cục, cùng thứ tự và cùng màu.

## Bảng màu và nghĩa nhất quán

| Kiểu | Màu | Nghĩa |
|---|---|---|
| `blk`, `strong` | xanh `hcmutblue` (tint / đậm) | tính toán, khối chính |
| `mem`, `arrm` | teal `accentteal` | dữ liệu, bộ nhớ |
| `hot`, `arra` | amber `accentamber` | điểm cần chú ý, phương án đề xuất |
| `bad` | đỏ `accentred` | lỗi, chi phí, cảnh báo |
| `ghost`, `arrg` | xám nét đứt | tùy chọn, điều khiển, bộ đệm nhỏ |

Xanh dương chiếm phần lớn diện tích; mỗi hình dùng tối đa 1-2 màu phụ. Không
thêm xanh lá, tím, hồng. Phân biệt thêm bằng nét liền/đứt và nhãn để bản in đen
trắng vẫn đọc được. Hai màu xanh lấy từ logo `src/tinyllm/docs/report/hcmut.png`.
Số đã đo và số ước tính phải khác nhau về hình thức (đặc / gạch chéo, xem P8).

## Chọn mẫu hình theo nội dung

| Cần giải thích | Mẫu |
|---|---|
| Đường đi dữ liệu, độ rộng bit | P1 |
| Hoạt động theo chu kỳ, chồng lấn, độ trễ | P2 |
| Dữ liệu chảy qua mảng (cấp, xả, hàng/cột) | P3 |
| Bố cục bộ nhớ/bank, ví dụ số dạng bảng mã | P4 |
| Thuật toán từng bước, kiểu số nguyên | P5 |
| Trước/sau, cũ/mới | P6 |
| Chọn giữa nhiều phương án | P7 |
| Số đo diện tích/công suất/thời gian | P8 |

Các đoạn dưới đây đã được biên dịch thử; chép nguyên rồi sửa nhãn và số.

## P1. Datapath có độ rộng bit

Khối nối bằng mũi tên; mỗi cạnh ghi `độ rộng × số làn` bằng `wd`.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb]
  \node[strong] (a) {Mảng\\$9{\times}64$};
  \node[hot, right=26mm of a] (b) {Requant\\INT32$\to$INT8};
  \node[mem, right=26mm of b] (c) {Bộ đệm\\activation};
  \draw[arr]  (a)--node[wd,above]{32 b $\times$ 9}(b);
  \draw[arrm] (b)--node[wd,above]{8 b $\times$ 9}(c);
\end{tikzpicture}
\caption{Đường xả: mảng $\to$ requant $\to$ bộ đệm.}
\end{figure}
```

## P2. Dải thời gian (pipeline)

Mỗi hàng là một tài nguyên, mỗi ô là một công việc trải trên các chu kỳ.
`\cyc[kiểu]{hàng}{chu kỳ đầu}{số chu kỳ}{nhãn}`; `\cu` = 8 mm một chu kỳ
(`\setlength{\cu}{6mm}` nếu hơn 18 chu kỳ). Dùng `bad` cho chu kỳ chờ.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb]
  \cycruler{0}{16}
  \cyclab{1}{tải}  \cyc[mem]{1}{0}{4}{tải W}    \cyc[mem]{1}{4}{4}{tải W}
  \cyclab{2}{tính} \cyc[strong]{2}{2}{4}{tile 1} \cyc[strong]{2}{6}{4}{tile 2}
  \cyclab{3}{xả}   \cyc[hot]{3}{6}{3}{xả 1}      \cyc[bad]{3}{10}{3}{chờ}
  \draw[decorate,decoration={brace,amplitude=2pt,mirror}]
    ({6*\cu},-3.5*6.5mm-3mm)--({9*\cu},-3.5*6.5mm-3mm) node[midway,below=1pt,lab]{3 chu kỳ};
\end{tikzpicture}
\caption{Tải, tính, xả chồng nhau; xả bắt đầu ở chu kỳ 6.}
\end{figure}
```

## P3. Dataflow trên mảng

Lưới ô (`pe`); ô đang hoạt động `peon`, ô cần chú ý `pehot`. Cấp = amber,
xả = teal. Vẽ mảng nhỏ (4×8) thay vì kích thước thật; ghi kích thước thật vào nhãn.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb]
  \foreach \r in {0,...,3} \foreach \c in {0,...,7} \node[pe] at ({\c*5mm},{-\r*5mm}) {};
  \foreach \c in {0,...,7} \node[peon] at ({\c*5mm},-5mm) {};
  \node[pehot] at (35mm,-15mm) {};
  \draw[arra] (-9mm,-5mm)--(-3.5mm,-5mm) node[pos=0,left,lab]{cấp hàng 1};
  \draw[arrm] (17.5mm,-18mm)--(17.5mm,-27mm) node[below,lab]{xả theo cột};
  \node[lab] at (17.5mm,5mm) {mảng $9{\times}64$ (vẽ $4{\times}8$)};
\end{tikzpicture}
\caption{Một hàng chạy (xanh đậm); ô vàng là PE cuối chờ xả.}
\end{figure}
```

## P4. Bộ nhớ/bank và bảng mã

Ô nhớ `pemem`, ô dữ liệu `pe`; đặt tên bank ở hàng trên, địa chỉ tăng
xuống dưới. Ví dụ số cũng vẽ thế này: mỗi ô một mã (hex hoặc nhị phân), ô
được giải thích tô `pehot`, thay cho đoạn văn mô tả.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb]
  \foreach \b in {0,...,3}{
    \node[pemem, minimum width=11mm] at ({\b*12mm},0) {Bank \b};
    \node[pe, minimum width=11mm] at ({\b*12mm},-5mm) {W\b};
    \node[pe, minimum width=11mm] at ({\b*12mm},-10mm) {W\the\numexpr\b+4\relax};}
  \node[pehot, minimum width=11mm] at (24mm,-10mm) {W6};
  \node[lab, anchor=west] at (44mm,-5mm) {địa chỉ $\downarrow$};
  \foreach \v [count=\i from 0] in {7F,80,01,FF}
    \node[pe, minimum width=9mm] at ({75mm+\i*10mm},-5mm) {\v};
  \node[lab] at (90mm,0) {mã INT8 (hex)};
\end{tikzpicture}
\caption{W đặt xen kẽ 4 bank; W6 nằm ở bank 2, hàng 2.}
\end{figure}
```

## P5. Thuật toán dạng lưu đồ có độ rộng số nguyên

Mỗi bước ghi phép tính; cạnh ghi kiểu và độ rộng (`wd`). Quyết định dùng
`dec`. Tối đa ~6 bước/hình; dài hơn thì tách hình.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb, node distance=9mm]
  \node[flow] (a) {$x$ (INT8)};
  \node[flow, below=of a] (b) {$s = \sum x^2$};
  \node[dec,  below=of b] (c) {$s>0$?};
  \node[flow, below=of c, hot] (d) {$r = \mathrm{rsqrt}(s)$};
  \node[flow, right=22mm of d] (e) {$y = x\cdot r$ (INT8)};
  \draw[arr] (a)--(b); \draw[arr] (b)--node[wd,right]{32 b}(c);
  \draw[arr] (c)--node[wd,right]{có}(d); \draw[arr] (d)--node[wd,above]{16 b}(e);
\end{tikzpicture}
\caption{Chuẩn hóa: tổng bình phương 32 bit, rsqrt 16 bit, nhân lại INT8.}
\end{figure}
```

## P6. Trước/sau (hai panel)

Hai panel cùng bố cục, trục thời gian hay luồng giống nhau; dòng `kpi` dưới
mỗi panel là con số khác biệt (cũ = `bad` hoặc xanh, mới = `mem`/`hot`).

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb, node distance=4mm]
  \node[ttl] at (0,12mm) {(a) Lượt riêng};
  \node[blk] (a1) at (10mm,0) {mảng};
  \node[mem, right=of a1] (a2) {RAM};
  \node[ghost, right=of a2] (a3) {phi tuyến};
  \node[mem, right=of a3] (a4) {RAM};
  \draw[arr] (a1)--(a2); \draw[arr] (a2)--(a3); \draw[arr] (a3)--(a4);
  \node[kpi, text=accentred] at (45mm,-11mm) {ghi 2, đọc 2};
  \node[ttl] at (0,-22mm) {(b) Gộp vào đường xả};
  \node[blk] (b1) at (10mm,-34mm) {mảng};
  \node[hot, right=of b1] (b2) {phi tuyến};
  \node[mem, right=of b2] (b3) {RAM};
  \draw[arr] (b1)--(b2); \draw[arr] (b2)--(b3);
  \node[kpi, text=accentteal!70!black] at (35mm,-45mm) {ghi 1, đọc 1};
\end{tikzpicture}
\caption{Gộp phi tuyến vào đường xả bỏ một lần ghi và một lần đọc.}
\end{figure}
```

## P7. Bảng so sánh phương án có đèn giao thông

`\good` (tròn teal) tốt, `\fair` (thoi amber) trung bình, `\poor` (vuông đỏ)
xấu: khác hình nên đọc được khi in đen trắng. Ô chữ ≤ 4 từ; hàng đề xuất tô
nền amber nhạt. Mỗi tiêu chí ghi đúng một dấu, kèm con số ở cột riêng nếu có.

```{=latex}
\begin{table}[H]\centering\footnotesize
\begin{tabular}{@{}lcccc@{}}\toprule
Phương án & Fanout & Độ trễ & Diện tích & Đổi contract \\\midrule
A & \poor & \good & \poor & \good \\
B & \fair & \fair & \fair & \good \\
\rowcolor{accentamber!15} C (đề xuất) & \good & \fair & \good & \poor \\\bottomrule
\end{tabular}
\caption{\good{} tốt, \fair{} trung bình, \poor{} xấu.}
\end{table}
```

## P8. Biểu đồ cột (PPA)

Dùng pgfplots. Mỗi cột một `\addplot`, kiểu `meas` (đặc, đã đo), `est` (gạch
chéo, ước tính), `chosen` (amber, phương án đề xuất); chú giải qua `\legend`.
Bắt buộc viết `[ybar, nbbar, enlarge x limits=0.25, ...]` và trục x là số
nguyên kèm `xticklabels`. Đơn vị nằm ở `ylabel`.

```{=latex}
\begin{figure}[H]\centering
\begin{tikzpicture}[nb]
\begin{axis}[ybar, nbbar, enlarge x limits=0.25, xtick={1,2,3}, xticklabels={A,B,C},
  ylabel={Diện tích (kGE)}, ymin=0, ymax=60, width=0.7\linewidth, height=45mm]
  \addplot+[meas]   coordinates {(1,40)};
  \addplot+[est]    coordinates {(2,28)};
  \addplot+[chosen] coordinates {(3,19)};
  \legend{đã đo, ước tính, đề xuất}
\end{axis}
\end{tikzpicture}
\caption{Phương án C nhỏ nhất (số minh họa).}
\end{figure}
```

## Bố cục trang

- Một mục = một hình chính + chú thích + ≤ 3 gạch đầu dòng; hình đặt ngay
  dưới tiêu đề mục. Hai hình nhỏ cùng chủ đề có thể đặt cạnh nhau bằng hai
  `minipage` 0.48\linewidth.
- Hình cao quá nửa trang thì cho hình một trang riêng, không cắt hình.
- Sau khi build, xem lại từng trang bằng ảnh: không nhãn đè nhau, không
  tràn lề, không trang trống lớn do hình bị đẩy sang trang sau.
