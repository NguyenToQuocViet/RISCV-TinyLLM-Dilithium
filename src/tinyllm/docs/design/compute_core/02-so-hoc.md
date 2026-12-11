---
trang_thai: nháp
ngay_chot:
---

# Phần 2. Số học

## 2.0. Mục đích

Phần này xác định số học mà mọi khối của lõi dùng chung: cách biểu diễn giá trị
bằng mã nguyên, các phép tính nền (làm tròn, bão hòa, nhân–dịch, cộng dồn), cách
hiện thực các phép tính nền và các cận dùng để chọn độ rộng. Thuật toán của các
hàm phi tuyến không thuộc phần này.

## 2.1. Phiên bản số học

- Lõi hiện thực numerical contract phiên bản 1.1:
  - bộ tham số `w8a12kv8_smoothquant_shared`;
  - artifact `shared_smooth/artifact_fold`.
- **Golden số học** là phần mềm tính đúng số học nguyên của bộ tham số này và
  xuất mã của từng boundary (mục 2.2). Kết quả của lõi phải khớp từng bit với
  golden số học tại mọi boundary được so.
- Độ rộng của từng boundary và của datapath cố định lúc tổng hợp theo bộ tham số
  này. Hệ số nhân–dịch, ROM và bảng tra được nạp từ DDR lúc chạy. Đổi giá trị
  của chúng không phải tổng hợp lại, với điều kiện giá trị mới thỏa các ràng
  buộc ở mục 2.3.3 và mục 2.5.

> **Mở:** Contract v2 thay phiên bản 1.1 khi các hàm phi tuyến và chỗ gộp phép
> được chốt trong vòng thiết kế các phần 3–7. Mục này đổi tên phiên bản khi
> contract v2 đóng băng; các khác biệt ghi ở mục 2.7
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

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

**Boundary** là tensor mà một phép xuất ra và phép kế tiếp nhận vào, ví dụ đầu
ra RMSNorm của một layer. Mỗi boundary có tên, một định dạng và một scale cố
định. Mỗi boundary có một trong bốn định dạng:

| Định dạng | Miền mã | Số boundary | Ví dụ |
|---|---|---|---|
| S8 | $[-128, 127]$ | 122 | Đầu ra Q và K, Q sau RoPE, score QK, đầu ra embedding, logits |
| S12 | $[-2048, 2047]$ | 211 | Đầu ra RMSNorm, gate, up, SiLU, context, tích hai nhánh FFN |
| S16 | $[-32768, 32767]$ | 120 | Residual, đầu ra O và down |
| U12 | $[0, 4095]$ | 30 | Xác suất softmax |

: Định dạng boundary. Số boundary đếm trên cả 30 layer, theo bộ tham số ở mục
2.1.

Các mã khác có định dạng cố định:

- W, K và V trong KV cache: signed 8 bit.
- A12: signed 12 bit, đầu vào của mọi Linear và LM head. Với Linear của
  decoder, activation được **smoothing**: mỗi kênh vào được chia cho một hệ số
  riêng, và trọng số của kênh đó đã được nhân trước với cùng hệ số trên máy tính.
  Q, K, V dùng chung một vector smoothing; gate và up cũng vậy. Trong lõi,
  smoothing nằm sẵn trong hệ số nhân–dịch của khối tạo ra đầu vào Linear: gamma
  của RMSNorm, hệ số context sau PV, hệ số của tích hai nhánh FFN. Vì vậy đầu
  vào đã là A12 khi nằm trong bộ nhớ, và giữa bộ nhớ và mảng không có phép đổi
  scale nào. LM head không smoothing.
- Biến bên trong một hàm phi tuyến có độ rộng xác định ở khối tính hàm đó.

## 2.3. Phép tính nền

### 2.3.1. Làm tròn RNE

**RNE** là làm tròn tới số nguyên gần nhất; khi đúng nửa thì chọn số chẵn. Ví
dụ: $\mathrm{RNE}(0{,}5) = 0$, $\mathrm{RNE}(1{,}5) = 2$,
$\mathrm{RNE}(-0{,}5) = 0$, $\mathrm{RNE}(-1{,}5) = -2$. Mọi bước làm tròn trong
lõi dùng RNE (numerical contract).

Phép chia RNE $\mathrm{div\_RNE}(n, d)$, với $n$ signed và $d$ nguyên dương,
được định nghĩa như sau (numerical contract):

1. Đặt $a = \lvert n \rvert$, $u = \lfloor a / d \rfloor$, $r = a - u d$.
2. Tăng $u$ thêm 1 nếu $2r > d$, hoặc nếu $2r = d$ (tie - to - even) và $u$ lẻ.
3. Kết quả là $u$ khi $n \ge 0$, là $-u$ khi $n < 0$.

$\mathrm{rshift\_RNE}(n, s) = \mathrm{div\_RNE}(n, 2^s)$ với $s \ge 0$. Dịch
trái $s$ bit là nhân chính xác với $2^s$. Phép dịch phải số học đơn thuần làm
tròn xuống nên không thay được $\mathrm{rshift\_RNE}$.

**Dạng hiện thực.** RTL tính $\mathrm{rshift\_RNE}$ trên số bù hai theo công
thức:

$$
\mathrm{rshift\_RNE}(n, s) =
\begin{cases}
n & s = 0 \\
(n + 2^{s-1} - 1 + n_s) \gg s & s \ge 1
\end{cases}
$$

Trong đó $n_s$ là bit thứ $s$ của $n$ (bit 0 là bit thấp nhất), còn $\gg$ là
dịch phải số học, tức chia cho $2^s$ rồi làm tròn xuống.

Lý do công thức đúng: viết $n = 2^s u + r$ với $u = \lfloor n / 2^s \rfloor$ và
$0 \le r < 2^s$. Khi đó $n_s$ là bit thấp nhất của $u$, và kết quả RNE là $u$
hoặc $u + 1$. Việc cộng thêm $2^{s-1} - 1 + n_s$ làm tổng vượt qua bội kế tiếp của
$2^s$ khi và chỉ khi $r > 2^{s-1}$, hoặc $r = 2^{s-1}$ và $u$ lẻ. Đó đúng là
điều kiện chọn $u + 1$ của RNE.

Độ rộng, với $n$ signed $W$ bit và $s \ge 1$:

- Tổng trước khi dịch cần signed $\max(W, s) + 1$ bit.
- Khi $s \le W$, kết quả nằm trong signed $W - s + 1$ bit. Bit thêm so với
  $W - s$ là cần thiết, vì làm tròn lên có thể cho $2^{W-1-s}$. Ví dụ
  $W = 8$, $n = 127$, $s = 1$: $63{,}5$ làm tròn thành 64.

| $n$ | $s$ | $n / 2^s$ | $2^{s-1}$ | $n_s$ | Tổng trước khi dịch | Kết quả |
|---|---|---|---|---|---|---|
| 3 (`00011`) | 1 | 1,5 | 1 | 1 | 4 | 2 |
| 5 (`00101`) | 2 | 1,25 | 2 | 1 | 7 | 1 |
| 10 (`01010`) | 2 | 2,5 | 2 | 0 | 11 | 2 |
| −5 (`11011`) | 1 | −2,5 | 1 | 1 | −4 | −2 |
| −6 (`11010`) | 2 | −1,5 | 2 | 0 | −5 | −2 |

: Ví dụ $\mathrm{rshift\_RNE}$ theo dạng hiện thực. Dạng nhị phân của $n$ là
số bù hai 5 bit, bit 0 ở bên phải. Tổng trước khi dịch bằng
$n + 2^{s-1} - 1 + n_s$.

Phép chia RNE cho mẫu không phải lũy thừa của 2 chỉ có trong các hàm phi tuyến.
Khối tính hàm đó chọn cách hiện thực, nhưng kết quả phải bằng
$\mathrm{div\_RNE}$.

### 2.3.2. Bão hòa

$\mathrm{sat}_F(x)$ đưa $x$ về miền mã của định dạng $F$: $x$ nhỏ hơn cận dưới
thì kết quả là cận dưới; $x$ lớn hơn cận trên thì kết quả là cận trên; còn lại
giữ nguyên $x$. Ví dụ $\mathrm{sat}_{S8}(130) = 127$ và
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
| Đổi scale | 16 | Unsigned 16 bit, $[32768, 65535]$ | $-11$ … $33$ | Đầu ra mọi Linear và LM head; Q và K sau RoPE; score QK; context, đã gộp smoothing của O; V vào cache; tích hai nhánh FFN, đã gộp smoothing của down; đưa hai nhánh residual về dạng có bit bảo vệ; embedding |
| Phi tuyến | 24 | Signed 25 bit, $2^{23} \le \lvert M \rvert \le 2^{24} - 1$ | $-6$ … $32$ | RMSNorm (đổi tổng bình phương sang trung bình; nhân gamma, đã gộp smoothing của Linear nhận); tạo chỉ số bảng tra softmax; nhánh dương của SiLU |

: Hai lớp hệ số nhân–dịch. Khoảng $s$ trích từ bộ hệ số của bộ tham số ở mục
2.1, ngày 2026-12-11. Bộ hệ số còn giữ các cặp smoothing $(32768, 15)$ để giữ
định dạng; các cặp này là phép đồng nhất và lõi không dùng.

- Hệ số đổi scale là tỉ số giữa các scale dương nên luôn dương, vì vậy $M$ là
  unsigned 16 bit.
- Hệ số phi tuyến gồm cả gamma của RMSNorm, có thể âm, nên $M$ là signed 25 bit.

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

Lý do: công cụ tổng hợp dựng bộ dịch theo độ rộng của tín hiệu số dịch, không
theo các giá trị thật sự xảy ra. Đưa nguyên trường $s$ 8 bit vào thì bộ dịch
phải xử lý mọi giá trị từ $-128$ tới $127$ và lớn gấp nhiều lần.

| $q$ | $M$ | $s$ | $qM \cdot 2^{-s}$ | Kết quả |
|---|---|---|---|---|
| 3 | 32768 | 16 | 1,5 | 2 |
| 5 | 32768 | 16 | 2,5 | 2 |
| −3 | 32768 | 16 | −1,5 | −2 |
| 100 | 40000 | −4 | 64.000.000 | 64.000.000 |

: Ví dụ nhân–dịch. $M = 32768$ với $s = 16$ là hệ số $0{,}5$.

### 2.3.4. Hiện thực các phép tính nền

Phép tính nền ($\mathrm{rshift\_RNE}$, $\mathrm{sat}$, nhân–dịch) là module con
bên trong một khối. Nó không phải một khối theo quy ước bắt tay ở
[mục 0.5](00-ranh-gioi.md#05-quy-ước-rtl-chung).

- Mỗi phép tính nền là một pipeline có độ trễ cố định `LAT` chu kỳ. `LAT = 0`
  nghĩa là mạch tổ hợp. `LAT` là tham số của module; tăng `LAT` là thêm tầng
  thanh ghi để đạt timing, hành vi chức năng không đổi.
- Module nhận một bộ toán hạng mới ở mọi chu kỳ: `in_valid` được bằng 1 ở mọi
  chu kỳ liên tiếp, không cần khoảng nghỉ. Tối đa `LAT` bộ toán hạng nằm trong
  pipeline cùng lúc và không ảnh hưởng nhau. Throughput là một kết quả mỗi chu
  kỳ.
- Module có `in_valid` và `out_valid`. Module không có `ready` và không bao giờ
  dừng.
- Nếu `in_valid = 1` ở chu kỳ $t$ thì ở chu kỳ $t$ + `LAT` có `out_valid = 1`,
  và dữ liệu ra là kết quả của bộ toán hạng nhận ở chu kỳ $t$. Kết quả chỉ phụ
  thuộc bộ toán hạng đó.
- Thanh ghi dữ liệu nạp ở mọi cạnh lên của `clk`, không có clock enable và không
  được reset. Dữ liệu ra chỉ có nghĩa khi `out_valid = 1`. Thanh ghi dịch của
  `out_valid` được reset về 0.

Kết quả ra theo đúng thứ tự toán hạng vào: kết quả thứ $k$ có `out_valid = 1`
là kết quả của bộ toán hạng thứ $k$ có `in_valid = 1`. Phía nhận nhận kết quả
theo `out_valid` và không dùng giá trị `LAT`.

Phía nhận phải nhận mọi kết quả có `out_valid = 1` ở đúng chu kỳ kết quả đó xuất
hiện. Bộ điều khiển của khối chứa chỉ đưa toán hạng vào khi điều này được bảo
đảm.

Lý do: pipeline rộng có nhiều thanh ghi. Một tín hiệu clock enable hay ready
phải đi tới mọi thanh ghi đó có fanout lớn và dễ thành đường critical ở 300 MHz.
`out_valid` nằm trong module, nên khi `LAT` đổi, khối dùng không phải sửa phần
nhận biết kết quả hợp lệ.

Giá trị `LAT` của mỗi bản được chọn khi tổng hợp RTL, là số tầng nhỏ nhất đạt
timing ở 300 MHz. Đặc tả không cố định giá trị này. Khối nào có yêu cầu phụ thuộc
độ trễ thì ghi yêu cầu đó thành ràng buộc lên tổng độ trễ, ví dụ độ sâu bộ đệm ra
của khối hậu xử lý
([mục 6.4](06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ)).

## 2.4. Cộng dồn

Quy tắc cộng dồn (numerical contract):

- Mỗi tích được tính chính xác và mở rộng dấu trước khi cộng.
- Không làm tròn, không bão hòa trong lúc cộng dồn.
- Mọi tổng con giữ đủ độ rộng, nên thứ tự cộng không ảnh hưởng kết quả. Matmul
  engine được chọn thứ tự cộng bất kỳ, kể cả chia một tổng thành nhiều tổng con
  rồi cộng lại.

Trong matmul engine, tổng nằm trong thanh ghi cộng dồn 48 bit của DSP48E2 (AMD
UG579). Khi xả, matmul engine đưa ra 32 bit thấp của thanh ghi này dưới dạng
signed 32 bit (numerical contract). 32 bit thấp giữ đúng giá trị vì mọi cận ở
bảng dưới nằm trong signed 32 bit.

| Phép | Toán hạng | Số tích | Cận của một tích | Cận của tổng | Signed tối thiểu |
|---|---|---|---|---|---|
| Q, K, V, O, gate, up, LM head | A12 × W8 | 576 | $[-262016, 262144]$ | $[-150921216, 150994944]$ | 29 bit |
| Down | A12 × W8 | 1.536 | $[-262016, 262144]$ | $[-402456576, 402653184]$ | 30 bit |
| QK | Q8 × K8 | 64 | $[-16256, 16384]$ | $[-1040384, 1048576]$ | 22 bit |
| PV | P12 × V8 | Tới 512 | $[-524160, 520065]$ | $[-556928, 552577]$ | 21 bit |

: Cận cộng dồn, xét toàn miền mã của toán hạng.

Cận của PV không phải số tích nhân cận của một tích. Tổng các mã xác suất của
một hàng không vượt $4095 + 256 = 4351$ (numerical contract), và mã xác suất
không âm. Vì vậy mọi tổng con của PV có trị tuyệt đối không quá
$128 \cdot 4351 = 556928$.

> **Mở:** Cận của PV phụ thuộc cách chuẩn hóa softmax và đổi nếu mục 2.7 ghi
> nhận softmax ghép
> ([sườn đặc tả, phần 2](../../notes/compute_core_spec_outline.md#phần-2-số-học)).

## 2.5. Cận và tràn số

Mọi độ rộng trong đặc tả được chọn từ một cận, xét trên toàn miền mã của đầu
vào và toàn khoảng cho phép của hệ số. Không chọn độ rộng từ giá trị quan sát
trên dữ liệu calibration. Cận được ghi ngay cạnh độ rộng mà nó quyết định: cận
của phép tính nền ở phần này, cận của biến bên trong một hàm phi tuyến ở khối
tính hàm đó.

Có hai loại cận:

1. **Cận theo miền mã.** Cận chỉ phụ thuộc miền mã của toán hạng, ví dụ các cận
   cộng dồn ở mục 2.4. Cận này đúng với mọi đầu vào.
2. **Cận theo dữ liệu nạp.** Cận đúng khi dữ liệu nạp từ DDR thỏa ràng buộc:
   $M$ thuộc lớp hệ số của nó, $s$ nằm trong `S_MIN`…`S_MAX` của bản nhân–dịch
   dùng nó, nội dung ROM và bảng tra nằm trong miền mà khối tính hàm quy định.
   Công cụ đóng gói trên máy tính phải kiểm tra các ràng buộc này trước khi tạo
   dữ liệu.

Lõi không phát hiện tràn số lúc chạy và không có mã lỗi cho tràn số. Lý do:
phát hiện tràn ở mọi phép cần mạch so sánh trên mọi đường dữ liệu, trong khi
dữ liệu nạp đã được kiểm tra một lần trên máy tính.

- Giá trị của dữ liệu tính toán không ảnh hưởng tới lịch chạy, yêu cầu bộ nhớ,
  trạng thái hay mã lỗi của lõi.
- Nếu dữ liệu nạp vi phạm ràng buộc ở loại 2, giá trị số của kết quả không xác
  định. Lượt vẫn chạy và kết thúc như với dữ liệu đúng.

## 2.6. Boundary và module

Mục này ghi, cho từng boundary, module tạo ra và module nhận; độ rộng logic lớn
nhất ở các cổng datapath; và các bản phép tính nền cùng khoảng số dịch và số bản
sao của chúng.

### 2.6.1. Module tạo và module nhận

| Boundary | Định dạng | Module tạo | Module nhận |
|----|--|-----|-----|
| Đầu ra Q, đầu ra K | S8 | Khối hậu xử lý, nhân–dịch khi xả Q, K | Khối theo phép của Q, K (RoPE) |
| Mã V vào KV cache | S8 | Khối hậu xử lý, nhân–dịch khi xả V | Bộ gom KV, rồi KV cache; bộ cấp cạnh trên khi PV |
| Score | S8 | Khối hậu xử lý, nhân–dịch khi xả QK | Khối theo phép của QK |
| Context | S12 | Khối hậu xử lý, nhân–dịch khi xả PV | Bộ đệm activation; bộ cấp cạnh trái khi O |
| Đầu ra O, đầu ra down | S16 | Khối hậu xử lý, nhân–dịch khi xả O, down | Khối theo phép của O, down (cộng residual) |
| Đầu ra gate, đầu ra up | S12 | Khối hậu xử lý, nhân–dịch khi xả gate, up | Khối theo phép của gate, up (SiLU, nhân hai nhánh) |
| Logits | S8 | Khối hậu xử lý, nhân–dịch khi xả LM head | Khối theo phép của LM head (argmax) |

: Boundary do matmul engine tạo ra. Nơi lưu và điểm so với golden số học của các
boundary này ở [mục 7.2](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu).

### 2.6.2. Độ rộng ở cổng datapath

| Cổng | Dữ liệu | Độ rộng logic lớn nhất |
|-----|---|------|
| Toán hạng trọng số vào mảng | W, K, V | Signed 8 bit |
| Toán hạng activation vào mảng | A12, Q, xác suất P12 | 13 bit có dấu, đủ chứa A12 signed 12 bit và P12 unsigned 12 bit |
| Tổng trong mục xả | Tổng cộng dồn | Signed 32 bit; 30 bit thấp đủ chứa mọi cận ở mục 2.4 |
| Hệ số nhân–dịch khi xả | $M$, $s'$ | Unsigned 16 bit, unsigned 4 bit |
| Kết quả nhân–dịch khi xả | Mã của boundary | Signed 16 bit |
| Khối hậu xử lý → bộ gom KV | Mã V | Signed 8 bit |
| Khối hậu xử lý → bộ đệm activation | Context | Signed 12 bit, trong ô 16 bit |

: Độ rộng logic ở các cổng datapath của matmul engine và đường xả.

### 2.6.3. Bản phép tính nền

| Bản | Khối | Số bản sao | `S_MIN` | `S_MAX` | Throughput mỗi bản |
|----|-----|--|--|--|---|
| Nhân–dịch khi xả | Khối hậu xử lý ([mục 6.2](06-hau-xu-ly.md#62-nhândịch-khi-xả)) | 9 | 18 | 33 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8, S12, S16 khi xả | Khối hậu xử lý | 9 | — | — | Một kết quả mỗi chu kỳ |

: Các bản phép tính nền.

> **Mở:** Boundary, cổng và bản phép tính nền của các khối phi tuyến (RoPE,
> softmax, RMSNorm, residual, SiLU, embedding, argmax) được thêm theo các đoạn
> tính toán còn lại và đóng khi vòng thiết kế các phần 3–7 kết thúc
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 2.7. Khác biệt so với numerical contract

Mục này liệt kê mọi chỗ lõi tính khác numerical contract phiên bản 1.1. Mỗi khác
biệt ghi: phép bị đổi, công thức mới, các boundary bị ảnh hưởng và điểm so với
golden số học thay cho boundary không còn. Hiện chưa có khác biệt nào.

> **Mở:** Ứng viên đầu tiên là softmax ghép: nhân trực tiếp giá trị mũ $E$ vào
> PV rồi chuẩn hóa theo hàng bằng $1/S$ khi xả, thay cho chuẩn hóa từng xác suất
> về 12 bit. Một khác biệt chỉ được ghi vào đây sau khi đã chấm riêng trên
> selection
> ([ghi chú OS-G](../../notes/os_g_matmul_engine.md#softmax-ghép-vào-pv)).
