---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 2. Số học

## 2.1. Phiên bản số học

**DR-02-01** Lõi dùng numerical contract 2.0.

- Bộ mã `w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`.
- Bộ tham số nguồn `w8a12kv8_smoothquant_shared`.
- Thư mục lưu `shared_smooth/artifact_fold`.

Mô hình tham chiếu số học (golden) tính trên số nguyên và xuất mã của từng
boundary. RTL phải khớp từng bit với golden tại mọi điểm so sánh; lõi không có
ngoại lệ nào so với numerical contract. Mọi thay đổi số học về sau phải được đưa
vào numerical contract thành một phiên bản 2.x trước khi hiện thực.

**DR-02-02** Độ rộng của boundary và datapath cố định lúc tổng hợp. Hệ số requant, nội dung
ROM và bảng tra được nạp từ DDR, nên có thể đổi mà không cần tổng hợp lại, với
điều kiện chúng thỏa các giới hạn ở mục 2.3.3 và 2.5.

## 2.2. Biểu diễn số

Mỗi giá trị thực $v$ được biểu diễn bằng một **mã** $q$ (số nguyên sau lượng tử
hóa) và một **scale** $\delta > 0$, với $v = \delta \cdot q$. Zero-point luôn bằng 0 (numerical
contract).

- **DR-02-03** Lõi chỉ tính trên mã. Lõi không lưu và không tính scale. Mọi phép đổi scale
  là một phép requant với hệ số đã được tính trước trên máy tính.
- Signed $b$ bit là số bù hai, miền $[-2^{b-1}, 2^{b-1}-1]$. Unsigned $b$ bit
  có miền $[0, 2^b-1]$.
- Độ rộng nêu trong đặc tả là độ rộng logic, tức số bit mà datapath phải giữ.
  Bộ nhớ trên chip và DDR được phép chứa một mã trong ô rộng hơn; giá trị của mã
  không đổi.

**Boundary** là tensor truyền giữa hai phép, có tên, định dạng và scale cố định.

| Định dạng | Miền mã | Số boundary | Ví dụ |
|-----|--------|------|------------------------|
| S8 | $[-128, 127]$ | 122 | Đầu ra Q và K, Q sau RoPE, điểm QK, đầu ra embedding, logits |
| S12 | $[-2048, 2047]$ | 211 | Đầu ra RMSNorm, gate, up, SiLU, context, tích hai nhánh FFN |
| S16 | $[-32768, 32767]$ | 120 | Residual, đầu ra O và down |

: Định dạng boundary. Số boundary đếm trên cả 30 layer.

W và các mã K, V trong KV cache là signed 8 bit. Độ rộng các biến nội bộ của
một hàm phi tuyến được quy định tại khối tính hàm đó.

**DR-02-04** **Đầu vào Linear và LM head** được lưu trong bộ nhớ ở dạng A12 (activation
signed 12 bit). Dữ liệu đi từ bộ nhớ tới mảng không qua bước đổi scale nào. LM
head không dùng smoothing.

Với Linear của decoder, smoothing chia mỗi kênh activation đầu vào cho một hệ số
riêng, còn công cụ đóng gói trên máy tính nhân trước trọng số của kênh đó với
cùng hệ số này. Q, K và V dùng chung một vector smoothing; gate và up dùng chung một
vector khác. Lõi không thực hiện phép chia này riêng, vì nó đã được gộp vào hệ
số requant của khối tạo ra A12: gamma của RMSNorm, hệ số context sau PV hoặc
hệ số tích của hai nhánh FFN.

## 2.3. Phép tính cơ bản

### 2.3.1. Làm tròn RNE

**DR-02-05** Mọi bước làm tròn dùng RNE (round to nearest, ties to even; numerical contract):
chọn số nguyên gần nhất, và chọn số chẵn khi giá trị nằm đúng giữa hai số
nguyên. Ví dụ, $\mathrm{RNE}(\pm 0{,}5) = 0$ và
$\mathrm{RNE}(\pm 1{,}5) = \pm 2$. Với $n$ signed và $d$ nguyên dương,
$\mathrm{div\_RNE}(n,d)$ được tính theo ba bước sau.

1. Đặt $a = \lvert n \rvert$, $u = \lfloor a / d \rfloor$, $r = a - u d$.
2. Tăng $u$ thêm 1 nếu $2r > d$ hoặc nếu $2r = d$ và $u$ lẻ.
3. Kết quả là $u$ khi $n \ge 0$, là $-u$ khi $n < 0$.

**DR-02-06** $\mathrm{rshift\_RNE}(n, s) = \mathrm{div\_RNE}(n, 2^s)$ với $s \ge 0$. Dịch
trái $s$ bit là nhân chính xác với $2^s$. Phép dịch phải số học đơn thuần làm
tròn xuống nên không thay được $\mathrm{rshift\_RNE}$.

**DR-02-07** Với $n$ signed $W$ bit, $a$ có thể bằng $2^{W-1}$, nên $a$ cần $W$ bit không dấu.
Khi so sánh $2r$ với $d$, phải giữ đủ bit để biểu diễn $2r$ tới giá trị lớn nhất
$2(d-1)$.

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

**DR-02-08** Độ rộng, với $n$ signed $W$ bit và $s \ge 1$:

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

**DR-02-09** $\mathrm{sat}_F(x)$ giữ nguyên $x$ trong miền mã $F$ và đưa giá trị ngoài
miền về cận gần nhất. Ví dụ $\mathrm{sat}_{S8}(130) = 127$ và
$\mathrm{sat}_{S8}(-129) = -128$.

- Bão hòa chỉ thực hiện sau bước làm tròn, và chỉ ở các bước mà công thức có
  $\mathrm{sat}$ (numerical contract).
- Trước bão hòa, giá trị phải được giữ đủ độ rộng; không được bỏ bit cao.

### 2.3.3. Requant

**DR-02-10** **Requant** đổi mã từ một scale sang scale khác bằng một hệ số
nguyên $M$ và một số dịch $s$:

$$
\mathrm{requant}(q; M, s) =
\begin{cases}
\mathrm{rshift\_RNE}(q M, s) & s \ge 0 \\
q M \cdot 2^{-s} & s < 0
\end{cases}
$$

- Tích $qM$ là tích chính xác; không làm tròn tích trước khi dịch.
- Phép requant không tự bão hòa. Bão hòa, nếu có, do bước dùng kết quả quy
  định (numerical contract).
- **DR-02-11** Phép nhân được viết bằng toán tử nhân trong RTL. Công cụ tổng hợp chọn số khối
  DSP48E2 và cách ghép chúng.

**DR-02-12** Máy tính tạo $(M, s)$ từ hệ số thực $c = f \cdot 2^e$, với
$0{,}5 \le \lvert f \rvert < 1$: $M = \mathrm{RNE}(f \cdot 2^p)$, $s = p - e$;
nếu $\lvert M \rvert = 2^p$ thì $M$ chia đôi và $s$ giảm 1. Vì vậy mọi hệ số
khác 0 có $2^{p-1} \le \lvert M \rvert \le 2^p - 1$ (numerical contract). Lõi có
hai lớp hệ số:

| Lớp | $p$ | Mã $M$ | Khoảng $s$ trong bộ hệ số | Dùng cho |
|----|--|------|-----|---------------|
| Đổi scale | 16 | Unsigned 16 bit, $[32768, 65535]$ | $1$ … $33$ | Đầu ra mọi Linear và LM head; Q và K sau RoPE; điểm QK; context, đã gộp smoothing của O; V vào cache; tích hai nhánh FFN, đã gộp smoothing của down; đưa hai nhánh residual về scale residual với 8 bit phần lẻ; embedding |
| Phi tuyến | 24 | Signed 25 bit, $2^{23} \le \lvert M \rvert \le 2^{24} - 1$ | $-6$ … $32$ | RMSNorm (đổi tổng bình phương sang trung bình; nhân gamma, đã gộp smoothing của Linear nhận) |

: Hai lớp hệ số requant. Khoảng $s$ trích từ bộ hệ số của bộ tham số nguồn,
ngày 2026-12-14. Bộ hệ số còn giữ các cặp smoothing $(32768, 15)$ để giữ định
dạng; các cặp này là phép đồng nhất và lõi không dùng.

**DR-02-13** **Độ rộng.** Với $q$ signed $W_q$ bit:

- Tích $qM$ cần signed $W_q + 16$ bit với lớp đổi scale, signed $W_q + 24$ bit
  với lớp phi tuyến (vì $\lvert M \rvert < 2^{24}$).
- Khi $s < 0$, kết quả rộng thêm $-s$ bit.
- Khi $s \ge 1$, độ rộng kết quả theo quy tắc ở mục 2.3.1, với $W$ là độ rộng
  của tích.

**DR-02-14** Mỗi instance requant có hai tham số lúc tổng hợp `S_MIN`
và `S_MAX`, là khoảng $s$ mà instance đó nhận. Khoảng này phải chứa khoảng $s$ của mọi hệ số mà instance đó dùng
trong bộ hệ số.

**DR-02-15** **Mã hóa số dịch.** Trong DDR, $s$ là số bù hai 7 bit. Với instance có số dịch thay
đổi, khối dùng hệ số không đưa $s$ mà đưa độ lệch $s'=s-$ `S_MIN` vào
instance requant; $s'$ là số unsigned rộng $\lceil\log_2($`S_MAX` $-$ `S_MIN` $+1)\rceil$ bit. Nếu hai cận
bằng nhau, instance đó không có cổng số dịch. Trước khi dịch, instance requant phải khôi
phục $s$ có dấu và xét dấu của nó.

RTL được phép nối dây cố định cho phần dịch không đổi, miễn là bảo toàn mọi bit
cần cho RNE, kể cả bit nhớ của phép cộng. Ví dụ, khi dịch phải hai bit, 5 và 7
đều có phần nguyên là 1 nhưng kết quả RNE lần lượt là 1 và 2.

**DR-02-16** **Trộn kiểu có dấu và không dấu.** Phải mở rộng và ép kiểu dấu của toán hạng
trước khi tính. Toán hạng unsigned phải được thêm một bit 0 ở đầu trước khi vào
phép nhân có dấu. Kết quả trích bit phải được ép lại kiểu có dấu nếu nó biểu
diễn số có dấu.

Riêng trong RMSNorm, $Q_tM_\mu$ và $\mu$ là số không dấu, nên RTL dùng dịch phải
logic và cộng phần làm tròn trên độ rộng có thêm một bit nhớ. Quy tắc trả về 0 khi
$s\ge W$ ở mục 2.3.1 chỉ áp dụng cho số có dấu.

Ví dụ dịch trái, $\mathrm{requant}(100; 40000, -4) = 64.000.000$.

### 2.3.4. Hiện thực các phép tính cơ bản

$\mathrm{rshift\_RNE}$, $\mathrm{sat}$ và requant là các module con dạng pipeline
có độ trễ cố định, không dùng handshake.

- **DR-02-17** Pipeline không có `ready` và không dừng. Mỗi chu kỳ, module nhận được một bộ
  toán hạng mới và xuất được một kết quả. Trong pipeline có tối đa `LAT` bộ toán
  hạng đang được xử lý, độc lập với nhau.
- Khi `in_valid` bằng 1 ở chu kỳ $t$, module xuất kết quả của bộ toán hạng
  đó cùng `out_valid = 1` sau đúng `LAT` chu kỳ. Thứ tự ra trùng thứ tự vào.
- Phía nhận phải lấy kết quả ngay khi `out_valid = 1` và không tự đếm `LAT`. Khi
  `out_valid = 0`, dữ liệu ra không có nghĩa. Khối chứa module chỉ được cấp toán
  hạng khi bảo đảm phía nhận sẽ lấy được kết quả.
- **DR-02-18** Bit valid tiến một tầng ở mọi cạnh. Reset hoặc `kill` xóa mọi bit valid; nếu đầu ra là mạch tổ hợp thì cũng phải chặn `out_valid` ở chính
  cạnh đó. Thanh ghi dữ liệu không cần reset và được phép giữ giá trị cũ khi
  tầng không nhận dữ liệu mới.
- **DR-02-19** Mỗi instance có độ trễ cố định `LAT` bằng số tầng thanh ghi trên đường
  tính. `LAT = 0` là mạch tổ hợp. Dùng cấu hình mặc định của đường tính khi
  có quy định. Mọi cấu hình phải giữ nguyên chức năng và thỏa
  [ràng buộc độ trễ của khối sử dụng](09-giao-dien-noi-bo.md#962-thời-điểm-giải-phóng-chỗ).

## 2.4. Cộng dồn

**DR-02-20** Matmul engine tính mỗi tích chính xác, mở rộng dấu rồi cộng vào thanh ghi 48 bit
của DSP48E2 (AMD UG579). Được phép đổi thứ tự cộng hoặc chia thành các tổng con
nếu giữ đủ độ rộng. Không làm tròn hay bão hòa trong lúc cộng dồn.

**DR-02-21** Kết quả logic của phép cộng dồn là S32 (numerical contract). Vì mọi tổng hợp lệ
đều nằm vừa trong S30, đường drain chỉ truyền các bit [29:0] của thanh ghi P,
dưới dạng số có dấu.

| Phép | Toán hạng | Số tích | Cận của một tích | Cận của tổng | Signed tối thiểu |
|-----------|-------|------|-----------------|------------------------|-------|
| Q, K, V, O, gate, up, LM head | A12 × W8 | 576 | $[-262016, 262144]$ | $[-150921216, 150994944]$ | 29 bit |
| Down | A12 × W8 | 1.536 | $[-262016, 262144]$ | $[-402456576, 402653184]$ | 30 bit |
| QK | Q8 × K8 | 64 | $[-16256, 16384]$ | $[-1040384, 1048576]$ | 22 bit |
| PV | E8 × V8 | Tới 512 | $[-32640, 32385]$ | $[-16711680, 16581120]$ | 25 bit |

: Cận cộng dồn, xét trên toàn miền mã của toán hạng.

**DR-02-22** Khi đổi cấu hình, phải kiểm tra $K\cdot 2^{18}<2^{29}$ cho mọi tích vô hướng A12
× W8 đi qua đường drain S30, với $K$ là số tích. Từ $K=2.048$ trở lên, điều kiện
này không còn đúng và phải tính lại độ rộng đường drain.

**DR-02-23** Toán hạng activation của PV là giá trị mũ $E$ unsigned 8 bit, chưa chuẩn hóa
(numerical contract). Tổng $S$ các giá trị $E$ của một hàng không vượt
$512 \cdot 255 = 130560$, và $E$ không âm. Vì vậy mọi tổng con của PV có trị
tuyệt đối không quá $128 \cdot S \le 16711680$.

## 2.5. Cận và tràn số

**DR-02-24** Với đầu vào và hệ số hợp lệ, mọi kết quả trung gian phải nằm trong cận đã xác
định. Tràn số ở giá trị trung gian là lỗi hiện thực, kể cả khi bước sau có
[bão hòa](#232-bão-hòa) (numerical contract). Khi thu hẹp độ rộng mà giữ nguyên
giá trị, các bit cao bị bỏ phải bằng bit dấu còn lại đối với số có dấu, và bằng
0 đối với số không dấu.

Độ rộng được chọn theo toàn miền mã và khoảng hệ số cho phép, không theo giá trị
quan sát được khi hiệu chỉnh. Cận theo miền mã đúng với mọi đầu vào. Với các cận
phụ thuộc dữ liệu nạp từ DDR, công cụ đóng gói phải kiểm tra các điều kiện sau
trước khi tạo dữ liệu.

- **DR-02-25** $M$ thuộc đúng lớp hệ số và $s$ thuộc khoảng của instance requant dùng hệ số đó.
  Hệ số bằng 0 bị từ chối ở mọi trường yêu cầu hệ số chuẩn hóa, kể cả gamma.
  Khoảng giá trị của các số dịch dẫn xuất phải được kiểm tra riêng trên mọi đầu
  vào hợp lệ.
- **DR-02-26** Nội dung ROM và bảng tra nằm trong miền quy định tại khối dùng chúng; ví dụ,
  các bảng RoPE phải tái tạo đúng ROM. Với từng layer và head, bảng mũ phải thỏa
  mục 8.2 của numerical contract, gồm $T_h[0]=255$ và
  $\mathrm{RNE}(255\exp(-128\,\delta_{score}[h]))=0$.
- **DR-02-27** Bảng R192 cho đúng mã $u$ trên toàn miền $w$
  ([mục 6.12.1](06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa)), và bảng SiLU tái
  tạo đủ 4.096 mã S12 của mỗi layer.

**DR-02-28** Lõi không phát hiện hay báo lỗi tràn số lúc chạy. Giá trị của toán hạng không
được làm thay đổi lịch chạy, số bước phát, trạng thái điều khiển hay yêu cầu
DDR. Tràn số được kiểm tra bằng assertion trong mô phỏng.

Nếu dữ liệu nạp vi phạm các ràng buộc trên, kết quả số học không được đem so với
golden, nhưng lõi vẫn phải chạy đúng số bước, truy cập địa chỉ hợp lệ và không
phát sinh loại lỗi mới. Để bảo đảm điều này, RTL xử lý các giá trị ngoài miền
như sau.

- **DR-02-29** Tổng $S$ nằm ngoài $[255,130.560]$ được thay bằng 255 trước khi tìm bit 1 cao
  nhất và chia.
- **DR-02-30** $\mu=0$ được thay bằng $\varepsilon=10.995.116$ trước khi tìm bit 1 cao nhất.
- **DR-02-31** Chỉ số bảng và số dịch dẫn xuất được chặn (clamp) vào miền của instance tương ứng
  trước mọi bước dùng chúng: truy cập bảng, trừ độ lệch, thu hẹp bit hoặc dịch.

## 2.6. Boundary và module

### 2.6.1. Module tạo và module nhận

| Phép drain hoặc khối | Mã tạo ra | Module nhận |
|----------------------|---------------------------------------------|------------------------------|
| Khối ghi embedding | `model.embed_tokens.output` (S8) | Vùng residual, rồi khối RMSNorm trước attention và phép cộng residual sau attention của layer 0 |
| RMSNorm trước attention | `input_layernorm.output` (S12) | Đầu vào chung của Q, K, V |
| RMSNorm trước FFN | `post_attention_layernorm.output` (S12) | Đầu vào chung của gate, up |
| RMSNorm cuối | `model.norm.output` (S12) | LM head |
| Q, K | Đầu ra Q, K (S8) | Khối RoPE |
| Khối RoPE | Q sau RoPE (S8) | Vùng Q rồi bộ cấp activation khi QK |
| Khối RoPE | Mã K (S8), ngoài danh sách boundary | Bộ gom KV, KV cache rồi bộ cấp trọng số khi QK |
| V | Mã V (S8) | Bộ gom KV, KV cache rồi bộ cấp trọng số khi PV |
| QK | Điểm QK (S8) | Khối QK, bộ đệm điểm rồi khối tạo E |
| Khối tạo E | Giá trị mũ $E$ (U8), biến nội bộ của softmax | FIFO E rồi bộ cấp activation khi PV |
| PV | Context (S12), sau chuẩn hóa hàng | Bộ đệm activation rồi bộ cấp activation khi O |
| O, down | Đầu ra O, down (S16) | Khối residual |
| Khối residual | `residual_after_attention`, `residual_after_ffn` (S16) | Vùng residual, rồi khối RMSNorm và phép cộng residual kế |
| gate, up | Đầu ra gate, up (S12) | Khối FFN |
| Khối FFN, khi drain gate | `mlp.silu_output` (S12) | Vùng product, rồi khối FFN khi drain up cùng tile |
| Khối FFN, khi drain up | `mlp.gate_product` (S12) | Vùng product, rồi bộ cấp activation khi down |
| LM head | `lm_head.output`, logits (S8) | Khối argmax; bộ đệm logits khi lệnh yêu cầu |
| Khối argmax | Token được chọn (unsigned 16 bit), ngoài danh sách boundary | Cổng token |

: **DR-02-32** Mã truyền giữa các khối. Tên boundary theo layer được lược tiền tố
`model.layers.`$\ell$`.`.

### 2.6.2. Độ rộng ở cổng datapath

| Cổng | Dữ liệu | Độ rộng logic lớn nhất |
|-----|---|------|
| Toán hạng trọng số vào mảng | W, K, V | Signed 8 bit |
| Toán hạng activation vào mảng | A12, Q, giá trị mũ $E$ | 12 bit có dấu, đủ chứa A12 signed 12 bit và $E$ unsigned 8 bit |
| Mảng → hậu xử lý (`drn_data`) | Kết quả cộng dồn của mỗi PE khi drain | Signed 30 bit mỗi làn |
| Hệ số requant khi drain | $M$, $s'$ | Unsigned 16 bit, unsigned 4 bit |
| Kết quả requant khi drain | Mã của boundary | Signed 16 bit |
| Khối hậu xử lý → bộ gom KV | Mã K, mã V | Signed 8 bit |
| Khối hậu xử lý → bộ đệm activation | Q sau RoPE; context, mã SiLU, tích FFN; residual, mã embedding | Signed 8 bit trong ô 1 byte; signed 12 bit trong ô 2 byte; signed 16 bit và signed 8 bit trong ô 2 byte |
| Bộ đệm activation → khối residual | Mã residual cũ | Signed 16 bit |
| Bộ đệm activation $\leftrightarrow$ khối RMSNorm | Mã residual vào; mã A12 ra | Signed 16 bit; signed 12 bit trong ô 2 byte |
| Thanh ghi chuẩn hóa → làn requant | $R$, $k$ của PV | Unsigned 17 bit, unsigned 5 bit |
| Bộ đệm activation → khối FFN | Mã SiLU | Signed 12 bit |
| Bảng SiLU → khối FFN | Mã SiLU | Signed 12 bit |
| Khối argmax → cổng token, bộ đệm logits | Token ID; logit | Unsigned 16 bit; signed 8 bit |

: **DR-02-33** Độ rộng logic ở các cổng datapath của matmul engine và đường drain.

### 2.6.3. Instance của phép tính cơ bản

| Instance | Khối | Số instance | `S_MIN` | `S_MAX` | Throughput mỗi instance |
|----|-----|--|--|--|---|
| Requant khi drain | Khối hậu xử lý | 9 | 18 | 33 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8, S12, S16 khi drain | Khối hậu xử lý | 9 | — | — | Một kết quả mỗi chu kỳ |
| Chuẩn hóa hàng của PV | Làn requant | 9 | 12 | 21 | Một kết quả mỗi chu kỳ |
| Chia RNE cho 32.767 | Khối RoPE | 1 | — | — | Một kết quả mỗi chu kỳ |
| Requant sau RoPE | Khối RoPE | 1 | 15 | 16 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8 sau RoPE | Khối RoPE | 1 | — | — | Một kết quả mỗi chu kỳ |
| Chia tạo $R$ | Bộ chia | 1 | — | — | Một $S$ mỗi chu kỳ |
| Đổi scale nhánh trái residual | Khối residual | 9 | 1 | 15 | Một kết quả mỗi chu kỳ |
| Đổi scale nhánh phải residual | Khối residual | 9 | 6 | 18 | Một kết quả mỗi chu kỳ |
| $\mathrm{rshift\_RNE}$ 8 bit, bão hòa S16 | Khối residual | 9 | 8 | 8 | Một kết quả mỗi chu kỳ |
| Đổi tổng bình phương | Khối RMSNorm | 1 | $-6$ | 19 | Một token mỗi chu kỳ |
| Tạo $w$ | Khối RMSNorm | 1 | 6 | 52 | Một token mỗi chu kỳ |
| Nội suy R192 | Khối RMSNorm | 1 | 10 | 10 | Một token mỗi chu kỳ |
| Nhân gamma | Khối RMSNorm | 9 | 20 | 60 | Một kết quả mỗi chu kỳ |
| Bão hòa về S12 sau RMSNorm | Khối RMSNorm | 9 | — | — | Một kết quả mỗi chu kỳ |
| Requant tích FFN | Khối FFN | 2 | 20 | 27 | Một kết quả mỗi chu kỳ |
| Bão hòa về S12 sau tích FFN | Khối FFN | 2 | — | — | Một kết quả mỗi chu kỳ |
| Requant embedding | Khối ghi embedding | 1 | 15 | 18 | Một kết quả mỗi chu kỳ |
| Bão hòa về S8 sau embedding | Khối ghi embedding | 1 | — | — | Một kết quả mỗi chu kỳ |

: **DR-02-34** Các instance của phép tính cơ bản. Khối argmax chỉ so sánh, không dùng instance nào.
