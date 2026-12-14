---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 2. Số học

## 2.1. Phiên bản số học

Lõi dùng numerical contract 2.0.

- Bộ mã `w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`.
- Bộ tham số nguồn `w8a12kv8_smoothquant_shared`.
- Thư mục lưu `shared_smooth/artifact_fold`.

Golden số học tính trên số nguyên
và xuất mã từng boundary (mục 2.2). RTL phải khớp từng bit tại mọi điểm so.
Lõi không tính khác numerical contract ở chỗ nào. Mọi thay đổi số học về sau
phải vào numerical contract, thành phiên bản 2.x, trước khi hiện thực.

Độ rộng boundary và datapath cố định lúc tổng hợp. Hệ số nhân–dịch, ROM và
bảng tra nạp từ DDR được phép đổi mà không tổng hợp lại nếu thỏa mục 2.3.3
và 2.5.

## 2.2. Biểu diễn số

Mỗi giá trị thực $v$ được biểu diễn bằng một **mã** nguyên $q$ và một **scale**
$\delta > 0$, với $v = \delta \cdot q$. Zero-point luôn bằng 0 (numerical
contract).

- Lõi chỉ tính trên mã. Lõi không lưu và không tính scale. Mọi phép đổi scale
  là một phép nhân–dịch (mục 2.3.3) với hệ số đã tính trước trên máy tính.
- Signed $b$ bit là số bù hai, miền $[-2^{b-1}, 2^{b-1}-1]$. Unsigned $b$ bit
  có miền $[0, 2^b-1]$.
- Độ rộng nêu trong đặc tả là độ rộng logic, tức số bit mà datapath phải giữ.
  Bộ nhớ trên chip và DDR được phép chứa một mã trong ô rộng hơn; giá trị của mã
  không đổi.

**Boundary** là tensor truyền giữa hai phép, có tên, định dạng và scale cố định.

| Định dạng | Miền mã | Số boundary | Ví dụ |
|---|---|---|---|
| S8 | $[-128, 127]$ | 122 | Đầu ra Q và K, Q sau RoPE, score QK, đầu ra embedding, logits |
| S12 | $[-2048, 2047]$ | 211 | Đầu ra RMSNorm, gate, up, SiLU, context, tích hai nhánh FFN |
| S16 | $[-32768, 32767]$ | 120 | Residual, đầu ra O và down |

: Định dạng boundary. Số boundary đếm trên cả 30 layer, theo bộ tham số ở mục
2.1.

W và các mã K, V trong KV cache là signed 8 bit. Độ rộng biến nội bộ của
hàm phi tuyến do khối tính hàm quy định.

**Đầu vào Linear và LM head** đã là A12 (signed 12 bit) trong bộ nhớ.
Không đổi scale từ bộ nhớ tới mảng. LM head không dùng smoothing.

Với Linear của decoder, smoothing chia mỗi kênh vào cho hệ số riêng.
Máy tính nhân trước trọng số của kênh với cùng hệ số. Q/K/V dùng chung
một vector smoothing, gate/up dùng chung một vector khác. Lõi gộp phép
chia vào hệ số nhân–dịch của khối tạo A12 (gamma của RMSNorm, hệ số
context sau PV hoặc hệ số tích hai nhánh FFN).

## 2.3. Phép tính nền

### 2.3.1. Làm tròn RNE

Mọi bước làm tròn dùng RNE (numerical contract). Chọn số nguyên gần nhất,
đúng nửa thì chọn số chẵn. Ví dụ, $\mathrm{RNE}(\pm 0{,}5) = 0$ và
$\mathrm{RNE}(\pm 1{,}5) = \pm 2$. Với $n$ signed và $d$ nguyên dương,
$\mathrm{div\_RNE}(n,d)$ thực hiện ba bước sau.

1. Đặt $a = \lvert n \rvert$, $u = \lfloor a / d \rfloor$, $r = a - u d$.
2. Tăng $u$ thêm 1 nếu $2r > d$ hoặc nếu $2r = d$ và $u$ lẻ.
3. Kết quả là $u$ khi $n \ge 0$, là $-u$ khi $n < 0$.

$\mathrm{rshift\_RNE}(n, s) = \mathrm{div\_RNE}(n, 2^s)$ với $s \ge 0$. Dịch
trái $s$ bit là nhân chính xác với $2^s$. Phép dịch phải số học đơn thuần làm
tròn xuống nên không thay được $\mathrm{rshift\_RNE}$.

Với $n$ signed $W$ bit, $a$ có thể bằng $2^{W-1}$ nên cần $W$ bit không dấu.
Khi so sánh $2r$ với $d$, giữ đủ bit để biểu diễn $2r$ tới $2(d-1)$.

**Dạng hiện thực.** RTL tính $\mathrm{rshift\_RNE}$ trên số bù hai theo công
thức:

$$
\mathrm{rshift\_RNE}(n, s) =
\begin{cases}
n & s = 0 \\
(n + 2^{s-1} - 1 + n_s) \gg s & s \ge 1
\end{cases}
$$

Trong đó $n_s$ là bit thứ $s$ của $n$ sau khi mở rộng dấu (bit 0 là bit thấp nhất), còn $\gg$ là
dịch phải số học, tức chia cho $2^s$ rồi làm tròn xuống.

Độ rộng, với $n$ signed $W$ bit và $s \ge 1$:

- Tổng trước khi dịch cần signed $\max(W, s) + 1$ bit.
- Khi $s \ge W$, kết quả bằng 0 vì $\lvert n / 2^s \rvert \le 1/2$.
- Khi $1 \le s < W$, kết quả nằm trong signed $W - s + 1$ bit. Bit thêm so với
  $W - s$ là cần thiết, vì làm tròn lên có thể cho $2^{W-1-s}$. Ví dụ
  $W = 8$, $n = 127$, $s = 1$: $63{,}5$ làm tròn thành 64.

| $n$ | $s$ | $n / 2^s$ | $2^{s-1}$ | $n_s$ | Tổng trước khi dịch | Kết quả |
|--------|---|-------|-------|-----|----------|--------|
| 3 (`00011`) | 1 | 1,5 | 1 | 1 | 4 | 2 |
| 5 (`00101`) | 2 | 1,25 | 2 | 1 | 7 | 1 |
| 10 (`01010`) | 2 | 2,5 | 2 | 0 | 11 | 2 |
| −5 (`11011`) | 1 | −2,5 | 1 | 1 | −4 | −2 |
| −6 (`11010`) | 2 | −1,5 | 2 | 0 | −5 | −2 |

: Ví dụ $\mathrm{rshift\_RNE}$ với $n$ bù hai 5 bit, bit 0 ở bên phải.

Phép chia RNE cho mẫu không phải lũy thừa của 2 chỉ có trong các hàm phi tuyến.
Khối tính hàm đó chọn cách hiện thực, nhưng kết quả phải bằng
$\mathrm{div\_RNE}$.

### 2.3.2. Bão hòa

$\mathrm{sat}_F(x)$ giữ nguyên $x$ trong miền mã $F$ và đưa giá trị ngoài
miền về cận gần nhất. Ví dụ $\mathrm{sat}_{S8}(130) = 127$ và
$\mathrm{sat}_{S8}(-129) = -128$.

- Bão hòa chỉ làm sau bước làm tròn, và chỉ ở các bước mà công thức có
  $\mathrm{sat}$ (numerical contract).
- Trước bão hòa, giá trị giữ đủ độ rộng. Không bỏ bit cao.

### 2.3.3. Nhân–dịch

**Nhân–dịch** (requant) đổi mã từ một scale sang scale khác bằng một hệ số
nguyên $M$ và một số dịch $s$:

$$
\mathrm{requant}(q; M, s) =
\begin{cases}
\mathrm{rshift\_RNE}(q M, s) & s \ge 0 \\
q M \cdot 2^{-s} & s < 0
\end{cases}
$$

- Tích $qM$ là tích chính xác; không làm tròn tích trước khi dịch.
- Phép nhân–dịch không tự bão hòa. Bão hòa, nếu có, do bước dùng kết quả quy
  định (numerical contract).
- Phép nhân được viết bằng toán tử nhân trong RTL. Công cụ tổng hợp chọn số khối
  DSP48E2 và cách ghép chúng.

Máy tính tạo $(M, s)$ từ hệ số thực $c = f \cdot 2^e$, với
$0{,}5 \le \lvert f \rvert < 1$: $M = \mathrm{RNE}(f \cdot 2^p)$, $s = p - e$;
nếu $\lvert M \rvert = 2^p$ thì $M$ chia đôi và $s$ giảm 1. Vì vậy mọi hệ số
khác 0 có $2^{p-1} \le \lvert M \rvert \le 2^p - 1$ (numerical contract). Lõi có
hai lớp hệ số:

| Lớp | $p$ | Mã $M$ | Khoảng $s$ trong bộ hệ số | Dùng cho |
|----|--|------|-----|---------------|
| Đổi scale | 16 | Unsigned 16 bit, $[32768, 65535]$ | $1$ … $33$ | Đầu ra mọi Linear và LM head; Q và K sau RoPE; score QK; context, đã gộp smoothing của O; V vào cache; tích hai nhánh FFN, đã gộp smoothing của down; căn hai nhánh residual về thang residual với 8 bit lẻ; embedding |
| Phi tuyến | 24 | Signed 25 bit, $2^{23} \le \lvert M \rvert \le 2^{24} - 1$ | $-6$ … $32$ | RMSNorm (đổi tổng bình phương sang trung bình; nhân gamma, đã gộp smoothing của Linear nhận) |

: Hai lớp hệ số nhân–dịch. Khoảng $s$ trích từ bộ hệ số của bộ tham số ở mục
2.1, ngày 2026-12-14. Bộ hệ số còn giữ các cặp smoothing $(32768, 15)$ để giữ
định dạng; các cặp này là phép đồng nhất và lõi không dùng.

**Độ rộng.** Với $q$ signed $W_q$ bit:

- Tích $qM$ cần signed $W_q + 16$ bit với lớp đổi scale, signed $W_q + 24$ bit
  với lớp phi tuyến (vì $\lvert M \rvert < 2^{24}$).
- Khi $s < 0$, kết quả rộng thêm $-s$ bit.
- Khi $s \ge 1$, độ rộng kết quả theo quy tắc ở mục 2.3.1, với $W$ là độ rộng
  của tích.

Mỗi bản nhân–dịch có hai tham số lúc tổng hợp `S_MIN` và `S_MAX`, là khoảng $s$
mà bản đó nhận. Khoảng này phải chứa khoảng $s$ của mọi hệ số mà bản đó dùng
trong bộ hệ số.

Tín hiệu số dịch đưa vào bản nhân–dịch là độ lệch $s' = s -$ `S_MIN`, unsigned
$\lceil \log_2($`S_MAX` $-$ `S_MIN` $+ 1) \rceil$ bit. Phần dịch cố định
`S_MIN` bit là nối dây, không qua bộ chọn. Bản nhân–dịch chỉ có mạch dịch trái
khi `S_MIN` $< 0$. Ví dụ: một bản chỉ dùng cho đầu ra Q có `S_MIN` = 26 và `S_MAX` = 33, nên
$s'$ rộng 3 bit, và bộ dịch tương đương một bộ chọn 8 ngả cho mỗi bit đầu ra.

Ví dụ dịch trái, $\mathrm{requant}(100; 40000, -4) = 64.000.000$.

### 2.3.4. Hiện thực các phép tính nền

$\mathrm{rshift\_RNE}$, $\mathrm{sat}$ và nhân–dịch là module con không dùng
bắt tay [mục 0.5](00-ranh-gioi.md#05-quy-ước-rtl-chung).

- Pipeline không có `ready` và không dừng. Mỗi chu kỳ nhận được một bộ
  toán hạng mới và xuất được một kết quả. Tối đa `LAT` bộ đang xử lý độc lập.
- Khi `in_valid` bằng 1 ở chu kỳ $t$, module xuất kết quả của bộ toán hạng
  đó cùng `out_valid = 1` sau đúng `LAT` chu kỳ. Thứ tự ra trùng thứ tự vào.
- Phía nhận phải lấy kết quả ngay khi `out_valid = 1`, không đếm `LAT`.
  Ngoài chu kỳ đó, dữ liệu ra không có nghĩa. Khối chứa chỉ cấp toán hạng
  khi bảo đảm được việc nhận.
- Thanh ghi dữ liệu nạp ở mọi cạnh lên `clk`, không có clock enable và
  không reset. Reset thanh ghi dịch `out_valid` về 0.
- Mỗi bản có độ trễ cố định `LAT`, bằng số tầng thanh ghi nhỏ nhất đạt
  300 MHz khi tổng hợp. `LAT = 0` là mạch tổ hợp. Đổi `LAT` giữ nguyên
  chức năng và phải thỏa ràng buộc tổng độ trễ của khối dùng, như
  [mục 6.4](06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ).

## 2.4. Cộng dồn

Matmul engine tính tích chính xác, mở rộng dấu rồi cộng vào thanh ghi
48 bit của DSP48E2 (AMD UG579). Cho phép đổi thứ tự cộng và chia tổng
con nếu giữ đủ độ rộng. Không làm tròn hay bão hòa trong lúc cộng dồn.
Khi xả, lấy 32 bit thấp dưới dạng signed (numerical contract). Với mỗi kết
quả hợp lệ, các bit [47:32] của tổng đều bằng bit 31.

| Phép | Toán hạng | Số tích | Cận của một tích | Cận của tổng | Signed tối thiểu |
|-----------|-------|------|-----------------|------------------------|-------|
| Q, K, V, O, gate, up, LM head | A12 × W8 | 576 | $[-262016, 262144]$ | $[-150921216, 150994944]$ | 29 bit |
| Down | A12 × W8 | 1.536 | $[-262016, 262144]$ | $[-402456576, 402653184]$ | 30 bit |
| QK | Q8 × K8 | 64 | $[-16256, 16384]$ | $[-1040384, 1048576]$ | 22 bit |
| PV | E8 × V8 | Tới 512 | $[-32640, 32385]$ | $[-16711680, 16581120]$ | 25 bit |

: Cận cộng dồn, xét toàn miền mã của toán hạng.

Toán hạng activation của PV là giá trị mũ $E$ unsigned 8 bit, chưa chuẩn hóa
(numerical contract). Tổng $S$ các giá trị $E$ của một hàng không vượt
$512 \cdot 255 = 130560$, và $E$ không âm. Vì vậy mọi tổng con của PV có trị
tuyệt đối không quá $128 \cdot S \le 16711680$.

## 2.5. Cận và tràn số

Với đầu vào và hệ số hợp lệ, mọi kết quả trung gian phải nằm trong cận
đã xác định. Tràn số là lỗi hiện thực, kể cả khi
bước sau có [bão hòa](#232-bão-hòa) (numerical contract). Khi thu hẹp
mà giữ nguyên giá trị, các bit cao bỏ đi phải bằng bit dấu còn lại với
số có dấu, bằng 0 với số không dấu.

Chọn độ rộng theo toàn miền mã và khoảng hệ số cho phép, không theo giá
trị quan sát khi hiệu chỉnh. Cận theo miền mã (mục 2.4) đúng với mọi đầu vào.
Với cận phụ thuộc dữ liệu nạp, công cụ đóng gói phải kiểm tra trước khi tạo
dữ liệu DDR.

- $M$ thuộc đúng lớp hệ số và $s$ nằm trong `S_MIN`…`S_MAX` của bản nhân–dịch.
- ROM và bảng tra nằm trong miền quy định tại khối tính hàm, ví dụ bảng RoPE
  tái tạo đúng ROM và bảng mũ có $T_h[0] = 255$
  ([mục 3.1.7](03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói)).
- Bảng R192 phải cho đúng mã $u$ trên toàn miền $w$
  ([mục 6.12.1](06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa)) và bảng SiLU phải
  tái tạo đủ 4.096 mã S12 của mỗi layer
  ([mục 6.13.3](06-hau-xu-ly.md#6133-bảng-silu)).

Lõi không phát hiện hay báo lỗi tràn số lúc chạy.

- Giá trị của dữ liệu tính toán không ảnh hưởng tới lịch chạy, yêu cầu bộ nhớ,
  trạng thái hay mã lỗi của lõi.
- Nếu dữ liệu nạp vi phạm các ràng buộc trên, giá trị số của kết quả không xác
  định. Lượt vẫn chạy và kết thúc như với dữ liệu đúng.

## 2.6. Boundary và module

### 2.6.1. Module tạo và module nhận

Bảng dưới đây ghi mã tại đầu ra từng khối, kể cả mã chuyển thẳng sang khối kế tiếp.
[Mục 7.2](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu) quy định
nơi lưu và điểm so với golden.

| Phép xả hoặc khối | Mã tạo ra | Module nhận |
|----------------------|---------------------------------------------|------------------------------|
| Khối ghi embedding | `model.embed_tokens.output` (S8) | Vùng residual, rồi khối RMSNorm trước attention và phép cộng residual sau attention của layer 0 |
| RMSNorm trước attention | `input_layernorm.output` (S12) | Đầu vào chung của Q, K, V |
| RMSNorm trước FFN | `post_attention_layernorm.output` (S12) | Đầu vào chung của gate, up |
| RMSNorm cuối | `model.norm.output` (S12) | LM head |
| Q, K | Đầu ra Q, K (S8) | Khối RoPE |
| Khối RoPE | Q sau RoPE (S8) | Vùng Q rồi bộ cấp cạnh trái khi QK |
| Khối RoPE | Mã K (S8), ngoài danh sách boundary | Bộ gom KV, KV cache rồi bộ cấp cạnh trên khi QK |
| V | Mã V (S8) | Bộ gom KV, KV cache rồi bộ cấp cạnh trên khi PV |
| QK | Score (S8) | Khối QK, bộ đệm điểm rồi khối tạo E |
| Khối tạo E | Giá trị mũ $E$ (U8), biến nội bộ của softmax | FIFO E rồi bộ cấp cạnh trái khi PV |
| PV | Context (S12), sau chuẩn hóa hàng | Bộ đệm activation rồi bộ cấp cạnh trái khi O |
| O, down | Đầu ra O, down (S16) | Khối residual |
| Khối residual | `residual_after_attention`, `residual_after_ffn` (S16) | Vùng residual, rồi khối RMSNorm và phép cộng residual kế |
| gate, up | Đầu ra gate, up (S12) | Khối FFN |
| Khối FFN, khi xả gate | `mlp.silu_output` (S12) | Vùng product, rồi khối FFN khi xả up cùng tile |
| Khối FFN, khi xả up | `mlp.gate_product` (S12) | Vùng product, rồi bộ cấp cạnh trái khi down |
| LM head | `lm_head.output`, logits (S8) | Khối argmax; bộ đệm logits khi lệnh yêu cầu |
| Khối argmax | Token được chọn (unsigned 16 bit), ngoài danh sách boundary | Cổng token |

: Mã giữa các khối. Tên theo layer lược tiền tố `model.layers.`$\ell$`.`.

### 2.6.2. Độ rộng ở cổng datapath

| Cổng | Dữ liệu | Độ rộng logic lớn nhất |
|-----|---|------|
| Toán hạng trọng số vào mảng | W, K, V | Signed 8 bit |
| Toán hạng activation vào mảng | A12, Q, giá trị mũ $E$ | 12 bit có dấu, đủ chứa A12 signed 12 bit và $E$ unsigned 8 bit |
| Tổng trong mục xả | Tổng cộng dồn | Signed 32 bit; 30 bit thấp đủ chứa mọi cận ở mục 2.4 |
| Hệ số nhân–dịch khi xả | $M$, $s'$ | Unsigned 16 bit, unsigned 4 bit |
| Kết quả nhân–dịch khi xả | Mã của boundary | Signed 16 bit |
| Khối hậu xử lý → bộ gom KV | Mã K, mã V | Signed 8 bit |
| Khối hậu xử lý → bộ đệm activation | Q sau RoPE; context, mã SiLU, tích FFN; residual, mã embedding | Signed 8 bit trong ô 1 byte; signed 12 bit trong ô 2 byte; signed 16 bit và signed 8 bit trong ô 2 byte |
| Bộ đệm activation → khối residual | Mã residual cũ | Signed 16 bit |
| Bộ đệm activation $\leftrightarrow$ khối RMSNorm | Mã residual vào; mã A12 ra | Signed 16 bit; signed 12 bit trong ô 2 byte |
| Thanh ghi chuẩn hóa → làn nhân–dịch | $R$, $k$ của PV | Unsigned 17 bit, unsigned 5 bit |
| Bộ đệm activation → khối FFN | Mã SiLU | Signed 12 bit |
| Bảng SiLU → khối FFN | Mã SiLU | Signed 12 bit |
| Khối argmax → cổng token, bộ đệm logits | Token ID; logit | Unsigned 16 bit; signed 8 bit |

: Độ rộng logic ở các cổng datapath của matmul engine và đường xả.

### 2.6.3. Bản phép tính nền

| Bản | Khối | Số bản sao | `S_MIN` | `S_MAX` | Throughput mỗi bản |
|----|-----|--|--|--|---|
| Nhân–dịch khi xả | Khối hậu xử lý ([mục 6.2](06-hau-xu-ly.md#62-nhândịch-khi-xả)) | 9 | 18 | 33 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8, S12, S16 khi xả | Khối hậu xử lý | 9 | — | — | Một kết quả mỗi chu kỳ |
| Chuẩn hóa hàng của PV | Làn nhân–dịch ([mục 6.2.4](06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv)) | 9 | 12 | 21 | Một kết quả mỗi chu kỳ |
| Chia RNE cho 32.767 | Khối RoPE ([mục 6.9.3](06-hau-xu-ly.md#693-quay-và-chia)) | 1 | — | — | Một kết quả mỗi chu kỳ |
| Nhân–dịch sau RoPE | Khối RoPE ([mục 6.9.4](06-hau-xu-ly.md#694-đổi-thang-về-s8)) | 1 | 15 | 16 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8 sau RoPE | Khối RoPE | 1 | — | — | Một kết quả mỗi chu kỳ |
| Chia tạo $R$ | Bộ chia ([mục 6.10.3](06-hau-xu-ly.md#6103-bộ-chia-và-thanh-ghi-chuẩn-hóa)) | 1 | — | — | Một $S$ mỗi chu kỳ |
| Căn nhánh trái residual | Khối residual ([mục 6.11.1](06-hau-xu-ly.md#6111-phép-tính)) | 9 | 1 | 15 | Một kết quả mỗi chu kỳ |
| Căn nhánh phải residual | Khối residual | 9 | 6 | 18 | Một kết quả mỗi chu kỳ |
| $\mathrm{rshift\_RNE}$ 8 bit, bão hòa S16 | Khối residual | 9 | 8 | 8 | Một kết quả mỗi chu kỳ |
| Đổi tổng bình phương | Khối RMSNorm ([mục 6.12.1](06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa)) | 1 | $-6$ | 19 | Một token mỗi chu kỳ |
| Tạo $w$ | Khối RMSNorm | 1 | 6 | 52 | Một token mỗi chu kỳ |
| Nội suy R192 | Khối RMSNorm | 1 | 10 | 10 | Một token mỗi chu kỳ |
| Nhân gamma | Khối RMSNorm ([mục 6.12.2](06-hau-xu-ly.md#6122-bước-2-nhân-gamma)) | 9 | 20 | 60 | Một kết quả mỗi chu kỳ |
| Bão hòa về S12 sau RMSNorm | Khối RMSNorm | 9 | — | — | Một kết quả mỗi chu kỳ |
| Nhân–dịch tích FFN | Khối FFN ([mục 6.13.1](06-hau-xu-ly.md#6131-phép-tính)) | 9 | 20 | 27 | Một kết quả mỗi chu kỳ |
| Bão hòa về S12 sau tích FFN | Khối FFN | 9 | — | — | Một kết quả mỗi chu kỳ |
| Nhân–dịch embedding | Khối ghi embedding ([mục 6.14.1](06-hau-xu-ly.md#6141-phép-tính)) | 1 | 15 | 18 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8 sau embedding | Khối ghi embedding | 1 | — | — | Một kết quả mỗi chu kỳ |

: Các bản phép tính nền. Khối argmax chỉ so sánh, không dùng bản nào.
