---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 6. Khối hậu xử lý và phi tuyến

## 6.1. Cấu trúc

**DR-06-01** Mọi phép dùng chung một đường hậu xử lý gồm 9 làn; làn $m$ nhận tổng của hàng
$m$ trong mảng. Mỗi chu kỳ, khối lấy tối đa một
[entry drain](04-matmul-os-g.md#473-nội-dung-một-entry-drain) từ FIFO drain.

![Đường hậu xử lý. Nét liền là dữ liệu: entry drain đi từ trái sang phải, hệ số vào khối requant từ phía trên. Nét đứt là điều khiển. Các khối viền nét đứt được đặc tả riêng.](figures/build/pp_path.svg)

| Tầng | Việc |
|---|--------|
| Lấy entry | Lấy một entry drain khỏi FIFO drain khi đủ điều kiện; tính địa chỉ hệ số từ tag và cột của entry |
| Đọc hệ số | Đọc và chọn hệ số cho từng làn. Phép up cần đọc thêm hệ số tích. QK lấy hệ số từ thanh ghi. PV dùng thêm cặp chuẩn hóa $(R,k)$ |
| Requant, bão hòa | 9 làn requant; với PV, chuẩn hóa hàng trước; bão hòa về S8, S12 hoặc S16 theo phép |
| Khối chuyên dụng | Tính hàm phi tuyến của phép đang drain. Với phép không có khối chuyên dụng, dữ liệu đi thẳng qua tầng này |
| Bộ đệm ra | FIFO `PP_OUT_DEPTH` entry, giữ entry đã tính xong tới khi đích nhận |
| Chọn đích | Tính địa chỉ đích từ tag và cột; ghi vào đích |

: Các tầng của đường hậu xử lý.

**DR-06-02** Từ tầng đọc hệ số đến hết khối chuyên dụng, pipeline
[không dừng](02-so-hoc.md#234-hiện-thực-các-phép-tính-cơ-bản). Gọi $D_{PP}$ là số
chu kỳ từ khi lấy một entry drain đến khi entry ra tương ứng vào bộ đệm ra.
Nếu entry không tạo entry ra, $D_{PP}$ tính đến khi chỗ dành cho entry đó được
giải phóng. Giá trị $D_{PP}$ cố định cho
từng đường xử lý.

Ngoài đường drain, khối hậu xử lý còn có khối tạo E và bộ chia của softmax, khối
RMSNorm và khối ghi embedding.

## 6.2. Requant khi drain

### 6.2.1. Phép tính

**DR-06-03** Kết quả cộng dồn S30 $a_m$ của làn $m$ mang scale bằng tích scale của hai toán
hạng. Với hệ số
$(M_m, s_m)$ của làn $m$, mã đầu ra là

$$
y_m = \mathrm{sat}_F\big(\mathrm{requant}(a_m;\ M_m, s_m)\big)
$$

Trừ PV, mỗi kết quả chỉ được [requant](02-so-hoc.md#233-requant) (có làm tròn)
rồi [bão hòa](02-so-hoc.md#232-bão-hòa) đúng một lần (numerical contract). PV
được chuẩn hóa hàng trước bước requant, nên bị làm tròn hai lần.

| Phép | $F$ | Một hệ số cho mỗi | Khoảng $s$ |
|---|---|---|---|
| Q | S8 | Kênh ra | 26–33 |
| K | S8 | Kênh ra | 27–32 |
| V | S8 | Kênh ra | 26–29 |
| O | S16 | Kênh ra | 19–24 |
| gate | S12 | Kênh ra | 22–28 |
| up | S12 | Kênh ra | 23–28 |
| down | S16 | Kênh ra | 19–25 |
| LM head | S8 | Hàng của bộ từ vựng | 25–28 |
| QK | S8 | Query head | 21–24 |
| PV | S12 | Query head và chiều | 19–25 |

: Requant khi drain theo phép. Khoảng $s$ đo trên cả 30 layer của bộ tham số
nguồn, ngày 2026-12-10. Mọi $M$ ở bảng này thuộc lớp đổi scale, unsigned 16
bit.

Với mọi $F$, $y_m$ được mở rộng dấu thành 16 bit trước khi sang tầng sau.

Ví dụ với Q, $1.000.000 \cdot 40.000 / 2^{27} \approx 298{,}02$; làm tròn được
298 và bão hòa S8 được 127. Với QK,
$-5.000 \cdot 50.000 / 2^{21} \approx -119{,}21$; làm tròn được $-119$, vẫn nằm
trong miền S8.

### 6.2.2. Độ rộng

| Tín hiệu | Độ rộng | Cận hoặc trường dữ liệu |
|-----------|---------------|------------------|
| Tổng vào $a_m$ | Signed 30 bit | Bit 29 của mỗi làn là bit dấu. Xem [cận cộng dồn](02-so-hoc.md#24-cộng-dồn) |
| $M_m$ | Unsigned 16 bit | Lớp đổi scale |
| Số dịch $s'_m = s_m - 18$ | Unsigned 4 bit | `S_MIN` = 18, `S_MAX` = 33 |
| Tích $a_m M_m$ | Signed 46 bit | $\lvert a_m \rvert < 2^{29}$, $M_m < 2^{16}$ |
| Tổng trước khi dịch phải | Signed 47 bit | $\max(46, s_m) + 1$ theo [mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne) |
| Sau $\mathrm{rshift\_RNE}$ | Signed 29 bit | $46 - 18 + 1$ |
| $y_m$ | Signed 16 bit | S16 là định dạng rộng nhất |

: **DR-06-04** Độ rộng ở một làn requant.

- **DR-06-05** Công cụ đóng gói phải từ chối hệ số dùng khi drain có $s$ ngoài 18…33 hoặc $M$
  ngoài lớp đổi scale.
- Độ trễ của mỗi instance requant hoặc bão hòa là tham số `LAT` của phép tính cơ bản.

### 6.2.3. Số instance

**DR-06-06** [Mỗi làn có
một instance requant và một instance bão hòa](02-so-hoc.md#263-instance-của-phép-tính-cơ-bản). Instance requant của làn có hai bộ
nhân, dùng cho mọi phép. Cả đường nhận được một entry drain mỗi chu kỳ, kể cả
khi QK drain liên tục.

### 6.2.4. Chuẩn hóa hàng của PV

**DR-06-07** Với PV, tổng $A_m$ của làn $m$ là tổng các tích $E \cdot V$ qua mọi key của
token, chưa chia cho tổng $S$ của các $E$. Làn chuẩn hóa $A_m$ bằng hệ số
$(R_m, k_m)$ của head $m$ và token của entry drain (mục 6.10.3), rồi requant
bằng hệ số context $(M_m, s_m)$ (numerical contract):

$$
U_m = \mathrm{rshift\_RNE}(A_m R_m,\ k_m), \qquad
y_m = \mathrm{sat}_{S12}\big(\mathrm{rshift\_RNE}(U_m M_m,\ s_m)\big)
$$

$U_m$ xấp xỉ $4095 A_m / S$, tức tổng PV tính theo xác suất 12 bit; nhờ vậy hệ
số context có cùng dạng với hệ số của các phép khác. $U_m$ không bị bão hòa.

| Tín hiệu | Độ rộng | Cận |
|----|--------------|-------------------------|
| $A_m$ | Signed 25 bit, bit [24:0] của tổng vào | $-128 S \le A_m \le 127 S$, $\lvert A_m \rvert \le 16.711.680$; bit [29:25] bằng bit 24 |
| $R_m$ | Unsigned 17 bit | $65.521 \ldots 131.040$ |
| $k_m$ | Unsigned 5 bit | $12 \ldots 21$ |
| $A_m R_m$ | Signed 41 bit | $\lvert A_m R_m \rvert \le 1.099.251.518.720 < 2^{40}$ |
| $U_m$ | Signed 20 bit | $\lvert U_m \rvert \le 524.164$ |
| $U_m M_m$ | Signed 36 bit | $\lvert U_m M_m\rvert\le34.351.087.740<2^{35}$ |

: **DR-06-08** Độ rộng khi chuẩn hóa PV.

Cận của $A_m R_m$ và $U_m$ được tính bằng số nguyên chính xác trên mọi $S$ từ
255 tới 130.560, với $\lvert A_m\rvert=128S$. Cận của $U_m M_m$ trong bảng tính
với $M_m$ trên toàn miền, tới 65.535. Trong bộ hệ số hiện tại, hệ số context lớn
nhất là 65.534, cho cận 34.350.563.576. Khi so với golden, $U_m$ được mở rộng
dấu lên S21.

**DR-06-09** **Hai bộ nhân của làn.** Mỗi làn có hai bộ nhân $N_A$ và $N_B$. Mỗi bộ tính một
tích có dấu không quá $27 \times 18$ bit, vừa một DSP48E2.

| Bộ nhân | Phép thường | PV |
|----|----------------------|-----------|
| $N_A$ | $a_{lo} M$, với $a_{lo} = a[16{:}0]$ (U17), $M$ (U16) | $A R$: $A$ (S25), $R$ (U17) |
| $N_B$ | $a_{hi} M$, với $a_{hi} = a[29{:}17]$ (S13), $M$ (U16) | $U M$: $U$ (S20), $M$ (U16) |

: Toán hạng của hai bộ nhân trong một làn.

- Với phép thường, $a M = 2^{17} a_{hi} M + a_{lo} M$ (signed 46 bit), sau đó
  được dịch và bão hòa. Làn không dựng tổng 46 bit: bit $[33{:}17]$ của $a_{lo}M$
  được cộng vào $a_{hi} M$, còn việc 17 bit thấp của $a_{lo}M$ có bằng 0 hay không
  được giữ riêng để làm tròn.
- Với PV, hai bộ nhân hoạt động nối tiếp: $N_B$ nhận $U$ sau bước
  $\mathrm{rshift\_RNE}$ theo $k$.
- Mỗi bước $\mathrm{rshift\_RNE}$ được làm bằng cách cộng nửa bước dịch ngay trong
  bộ cộng của DSP, dịch phải, rồi xóa bit thấp khi giá trị nằm đúng giữa hai số.
- **DR-06-10** Từ lúc dữ liệu vào làn tới đầu ra bão hòa mất `PP_LANE_LAT` chu kỳ, như nhau ở
  mọi phép. Với phép thường, $a_{hi}$ được làm trễ để dùng $N_B$ theo cùng lịch
  với PV.

![Một làn requant. Nét đứt là đường chỉ PV dùng.](figures/build/sm_pv_lane.svg)

Ví dụ: ở layer 0, head 0, một hàng có ba key với $E = 255, 236, 219$, nên
$S = 710$, $k = 9 + 5 = 14$ và $R = \mathrm{RNE}(4095 \cdot 2^{14} / 710) = 94.496$.
V ở chiều 0 là $10, -5, 21$, nên $A = 5.969$ và
$U = \mathrm{RNE}(5.969 \cdot 94.496 / 2^{14}) = 34.427$. Hệ số context của
head 0, chiều 0 là $(34.662, 23)$, nên $y = \mathrm{RNE}(34.427 \cdot 34.662 / 2^{23}) = 142$.

## 6.3. Cấp hệ số

### 6.3.1. Hệ số của từng làn

Gọi $c$ là cột của entry drain (`drn_col`) và $g = \lfloor m/3 \rfloor$ là nhóm của
làn $m$.

| Phép | Hệ số của làn $m$ | Nguồn | Số word đọc mỗi entry drain |
|----|-----|-----|---|
| Linear, chế độ chung, tile $j$ | Kênh ra $64j + c$, như nhau ở mọi làn | Bảng của Linear đó, trong bộ đệm hệ số layer | 1 |
| Linear, chế độ tách, vòng $p$ | Kênh ra $64(3p + g) + c$ | Như trên | 3, ở 3 bank khác nhau |
| up, thêm cho khối FFN | Hệ số tích của kênh ra của làn | Bảng hệ số tích, trong bộ đệm hệ số layer | Thêm 1 (chế độ chung) hoặc 3 (chế độ tách), ở bank khác các word hệ số của up |
| LM head, vòng $p$ | Hàng $192p + 64g + c$ | Bộ đệm hệ số LM head | 3, ở 3 bank khác nhau |
| QK | Head $m$ | Thanh ghi hệ số theo head $m$ | 0 |
| PV | Head $m$, chiều $c$: word $64m + c$ của bảng context; cùng $(R_m, k_m)$ của token | Bộ đệm hệ số layer, bank $m$; thanh ghi chuẩn hóa | 9 |

: **DR-06-11** Nguồn hệ số theo [cách chia bank](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số).
Mỗi tile 64 kênh chiếm một đoạn 64 word. Các đoạn liên tiếp nằm ở các bank liên tiếp.

Với Q và K, bảng hệ số đầu ra đã được hoán vị giống hàng W, nên làn vẫn đọc word
$64j + c$ như các Linear khác. Hệ số sau RoPE do khối RoPE lấy từ thanh ghi hệ
số theo head.

Ví dụ:

- PV, cột $c = 5$, làn 4: word $5.184 + 64 \cdot 4 + 5 = 5.445$ của khối hệ số
  layer, thuộc đoạn $\lfloor 5.445/64 \rfloor = 85$, bank $85 \bmod 9 = 4$.
- gate ở chế độ tách, vòng $p = 2$ (tile 6, 7, 8): bảng gate bắt đầu ở đoạn
  $1.536/64 = 24$, nên 3 tile nằm ở đoạn 30, 31, 32, tức bank 3, 4, 5.
- up ở vòng $p$: bảng up bắt đầu ở đoạn 48, bảng hệ số tích ở đoạn 115. Ba word
  của up nằm ở bank $(3p + 3 + g) \bmod 9$, ba word hệ số tích ở bank
  $(3p + 7 + g) \bmod 9$, $g = 0, 1, 2$; sáu bank khác nhau. Ở chế độ chung,
  tile $j$ dùng bank $(j + 3) \bmod 9$ và $(j + 7) \bmod 9$.

**DR-06-12** **Tách trường.** $M_m$ là bit [15:0] và $s_m$ là bit [31:25] của word hệ số. $s_m$
được chặn vào $[18,33]$, rồi trừ 18 để được $s'_m$ (U4). Bit [24:16] của mọi hệ
số dùng khi drain bằng 0, do công cụ đóng gói bảo đảm.

### 6.3.2. Thanh ghi hệ số theo head và bảng mũ

**DR-06-13** Đầu mỗi layer, khối hậu xử lý chép 25 hệ số dùng thường xuyên từ bộ đệm hệ số
layer ra các bộ nhớ nhỏ đặt tại khối dùng: thanh ghi 0…8 ở tầng chọn hệ số, thanh
ghi 9…20 ở khối RoPE, thanh ghi 21…24 ở khối residual. Trong đó, 21 word của bảng
hệ số theo head nằm ở đoạn 90, tức bank 0. Bốn hệ số đổi scale nhánh residual là
các word 7.298…7.301, nằm ở đoạn 114, tức bank 6.

Các word được đọc theo định dạng 32 bit. Khối dùng được phép lưu hệ số ở dạng đã
giải mã, nếu vẫn cho đúng kết quả của $M$ và $s$ trong miền của từng phép ở mục
2.6.

| Thanh ghi | Hệ số | Dùng ở |
|-----|------------------------|-------------|
| 0…8 | Điểm QK của query head 0…8 | Requant khi drain QK |
| 9…17 | Q sau RoPE của query head 0…8 | Khối RoPE |
| 18…20 | K sau RoPE của KV head 0…2 | Khối RoPE |
| 21, 22 | Nhánh trái, nhánh phải của phép cộng sau attention | Khối residual khi drain O |
| 23, 24 | Nhánh trái, nhánh phải của phép cộng sau FFN | Khối residual khi drain down |

: Thanh ghi hệ số theo head.

Trong cùng lần chép, khối còn chép 288 word của bảng mũ vào bộ nhớ bảng mũ của
khối tạo E. Thanh ghi hệ số và bảng mũ dùng chung một thanh ghi số layer, cho
biết chúng đang chứa hệ số của layer nào. Sau reset, số layer này không hợp lệ.

Sau RMSNorm trước attention, bộ điều phối phát lệnh chép hệ số song song với
phép Linear đầu tiên của layer (Q, hoặc K ở layer cuối khi prefill). Việc chép
gồm ba bước.

1. **DR-06-14** **Nhận lệnh chép.** Khối nhận lệnh khi thỏa đủ ba điều kiện:
   - Nửa $\ell\bmod2$ của bộ đệm hệ số đã sẵn sàng.
   - RMSNorm đã giải phóng cổng đọc của bộ đệm hệ số.
   - Residual và tổng bình phương cuối của layer trước đã được ghi xong; với
     layer 0, điều kiện này là đã nhận `emb_done`.

   Khối không đợi FIFO drain rỗng, vì FIFO có thể đã chứa entry của layer mới.
   Khi nhận lệnh, khối đánh dấu số layer cũ là không hợp lệ.
2. **DR-06-15** **Chép.** Trong 313 chu kỳ liên tiếp, mỗi chu kỳ khối đọc một word theo thứ tự:
   - Word $5.760+n$ vào thanh ghi $n$, với $n=0\ldots20$.
   - Word $7.298+n$ vào thanh ghi $21+n$, với $n=0\ldots3$.
   - Word $5.824+n$ vào bộ nhớ bảng mũ, với $n=0\ldots287$.
3. **Hoàn tất.** Khi ghi xong word cuối, khối đặt số layer bằng $\ell$. Từ chu kỳ
   sau, tầng lấy entry được phép lấy entry drain của layer này. Hệ số không được chép
   lại trong cùng layer. Từ cạnh nhận lệnh tới cạnh đặt số layer là 320 chu kỳ.

**DR-06-16** Số layer mất hiệu lực khi hủy lượt, khi nạp lại model và ở mỗi lần có `start`,
để bảng mũ của lượt cũ không bị dùng lại.

Tầng lấy entry không lấy entry drain của decoder khi số layer chưa hợp lệ hoặc khác với
layer trong tag, kể cả khi lệnh chép chưa được nhận. LM head không dùng điều
kiện này.

### 6.3.3. Hệ số chưa sẵn sàng

- **DR-06-17** **Bộ đệm hệ số layer:** layer $\ell$ dùng nửa $\ell \bmod 2$. Entry drain của
  layer $\ell$ chỉ được lấy khi nửa đó đã chứa khối hệ số của layer $\ell$.
  Nửa được coi là đã chứa khối hệ số khi DMA đã ghi xong cả 11 yêu cầu của
  khối, gồm cả nửa $\ell \bmod 2$ của bảng SiLU.
- **Bộ đệm hệ số LM head:** entry drain của vòng $p$ chỉ được lấy khi các word hệ số
  của vòng đó đã được ghi, theo quy tắc ở mục 3.2.5.
- **Hệ số chuẩn hóa:** entry drain PV của token $t$ chỉ được lấy khi thanh ghi
  chuẩn hóa đang giữ $(R, k)$ hợp lệ của token $t$.

## 6.4. Lấy entry và giữ chỗ

**DR-06-18** **Bộ đệm ra** là FIFO `PP_OUT_DEPTH` entry. Mỗi entry ra gồm 9 mã 16 bit cùng
`drn_mask`, `drn_col` và `drn_tag` của entry drain. FIFO chỉ giữ 9 mã; tag, mask,
cột và cờ cuối phép nằm trong một hàng đợi riêng, ghi theo thứ tự lấy entry của
các entry sẽ có entry ra. Tầng lấy entry giữ bộ đếm
$n_{giu}$, là số entry drain đã lấy mà entry ra của chúng chưa vào bộ đệm ra. Gọi
$n_{ra}$ là số entry đang nằm trong bộ đệm ra.

Tầng lấy entry lấy một entry drain ở chu kỳ thỏa đủ các điều kiện sau:

1. FIFO drain có entry (`valid = 1`).
2. $n_{ra} + n_{giu} <$ `PP_OUT_DEPTH`.
3. Hệ số của entry đã sẵn sàng (mục 6.3.3).
4. Khối chuyên dụng chắc chắn nhận được entry vào thời điểm mã bão hòa tới khối đó.
   Chu kỳ nhận này được đặt trước theo
   [mục 9.6.1](09-giao-dien-noi-bo.md#961-máy-trạng-thái).
5. Với entry drain của decoder, số layer của thanh ghi hệ số và bảng mũ khớp với
   layer trong tag.
6. **DR-06-19** Nếu entry thuộc một phép khác phép của entry lấy ngay trước và phép mới có
   $D_{PP}$ nhỏ hơn, thì $n_{giu} = 0$.
7. Entry lấy gần nhất của O, down, gate hoặc up đã được lấy trước đó ít nhất 6 chu
   kỳ (DR-06-24).

Hai bộ đếm $n_{giu}$ và $n_{ra}$ được cập nhật đồng thời theo mục 9.6.2. Sau
reset hoặc hủy lượt, cả hai bằng 0.

Điều kiện 6 giữ đúng thứ tự entry ra khi phép sau đi qua ít tầng hơn phép trước,
ví dụ khi chuyển từ K (qua khối RoPE) sang V (đi thẳng tới đích).

**Throughput.** Khi tính throughput, phải kể cả thời gian từ lúc lấy entry tới
lúc dùng lại được chỗ của nó, gồm cả lần ghi vào đích, theo
[mục 9.6.2](09-giao-dien-noi-bo.md#962-thời-điểm-giải-phóng-chỗ).

Ví dụ, đường PV đang chạy đều với $D_{PP}=19$, $n_{giu}=19$ và $n_{ra}=1$. Nếu
đích dừng 50 chu kỳ, tầng lấy entry chỉ lấy thêm được 12 entry trước khi
$n_{ra}+n_{giu}$ chạm 32. Các entry đang trong pipeline tiếp tục vào bộ đệm ra,
còn FIFO drain giữ các entry mới của mảng. Nếu FIFO drain hết slot trống, mảng dừng
trước bước mang `cap` kế tiếp, kể cả khi bước đó là chu kỳ kết thúc.

**DR-06-20** Một entry tới đầu ra bão hòa muộn hơn $P$ chu kỳ so với lúc được lấy ($P$ định
nghĩa ở mục 9.6.1). Vì vậy tầng lấy entry phải đặt trước chu kỳ nhận theo trạng thái dự
báo, đã tính cả các entry đang đi trong pipeline. Không được quyết định chỉ theo
trạng thái hiện tại của khối chuyên dụng, vì trạng thái này chưa phản ánh các entry
đang trên đường.

## 6.5. Ghi đích

**DR-06-21** Bộ đệm ra đưa các entry ra theo đúng thứ tự vào và dùng handshake valid/ready với
đích của entry. Bộ chọn đích tính tọa độ phần tử của từng làn từ tag và cột, theo
bảng sau.

| Phép | Đích | Phần tử của làn $m$ | Làn được ghi |
|--------|---------------|-------------|---------|
| Q | Bộ đệm activation, vùng Q | Token và head của làn (mục 6.9.4), chiều sau hoán vị $c - 1$ và $c$ | Làn có bit `drn_mask` bằng 1 |
| K | Bộ gom KV của KV head của làn (mục 6.9.4) | Token của làn, chiều sau hoán vị $c - 1$ và $c$ | Làn có bit `drn_mask` bằng 1 |
| V, chế độ chung, tile $j$, khối token $i$ | Bộ gom KV của KV head $j$ | Token $9i + m$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| V, chế độ tách | Bộ gom KV của KV head $g$ | Token $m - 3g$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| PV, token $t$ | Bộ đệm activation, vùng context | Token $t$, kênh $64m + c$ | Cả 9 làn |
| QK | Không có entry ra. Khối QK ghi bộ đệm điểm | — | — |
| O, down | Bộ đệm activation, vùng residual | Phần tử của làn (mục 6.11.2) | Làn có bit `drn_mask` bằng 1 |
| gate, up | Bộ đệm activation, vùng product | Phần tử của làn (mục 6.11.2); up ghi đè mã SiLU | Làn có bit `drn_mask` bằng 1 |
| LM head | Không có entry ra. Khối argmax giữ token tốt nhất và ghi bộ đệm logits | — | — |

: Đích ghi theo phép. Với Q và K, $c$ là cột của entry ra của khối RoPE, luôn lẻ.

- Entry ra của khối RoPE mang hai mã S8 ở mỗi làn. Bộ chọn đích ghi chiều $c - 1$
  trước, rồi ghi chiều $c$. Thứ tự chiều ở đây là thứ tự sau hoán vị.
- [Bộ gom KV](03-du-lieu-bo-nho.md#324-kv-cache) nhận mã 8 bit: 8 bit thấp của
  $y_m$ với V, mã sau RoPE với K.
- Q được ghi vào ô 1 byte. Context, residual, mã SiLU và tích FFN được ghi vào ô
  2 byte; các mã S12 được mở rộng dấu.
- **DR-06-22** Mỗi chiều được ghi tại đúng một cạnh handshake, đồng thời cho mọi làn có
  `drn_mask` bằng 1. Làn bị che không được bật ghi. Trong lúc chờ đích, toàn bộ
  yêu cầu ghi được giữ nguyên.
- **DR-06-23** Mỗi entry ra của Q và K cần hai lần handshake: lần đầu ghi chiều $c-1$, lần sau
  ghi chiều $c$. Bộ chọn đích dùng một bit để nhớ rằng chiều đầu đã ghi, và chỉ
  lấy entry khỏi FIFO ở lần handshake thứ hai. Khi hủy lượt, bit này được xóa và
  phần chưa ghi bị bỏ.

## 6.6. Khớp tốc độ

Mỗi tile drain 64 entry. Để theo kịp mảng khi dữ liệu luôn có sẵn và đích luôn nhận,
số entry trung bình phải xử lý mỗi chu kỳ là:

- $1/9$ với Linear (trừ down) và LM head, $1/24$ với down.
- 1 với QK và $64/\max(L,64)$ với PV.

**DR-06-24** Khả năng nhận của các đường như sau: V, PV và argmax nhận được một entry ở mỗi
cạnh; khối residual và khối FFN nhận hai entry cách nhau ít nhất 6 cạnh; Q và K
cần hai lần ghi đích cho mỗi cặp, theo lịch ở mục 6.9.5. Khối residual và khối FFN
đọc mã thẳng từ tầng `sat`, nên sau khi lấy một entry của O, down, gate hoặc up,
tầng lấy entry không lấy entry nào trong 5 chu kỳ tiếp theo.

## 6.7. Chỗ dành cho khối chuyên dụng

**DR-06-25** Sau bước bão hòa (`sat`), mỗi khối chuyên dụng nhận entry đúng vào
chu kỳ đã được đặt trước. Khối chạy liên tục với độ trễ cố định tối đa 64 chu kỳ và tạo tối đa một
entry ra cho mỗi entry vào. Tầng lấy entry phải bảo đảm nhịp nhận ở mục 6.6 và các
giới hạn giữ chỗ ở mục 9.6.2.

![Các khối của attention trong một layer. Khối viền đậm là khối chuyên dụng hoặc khối của softmax; khối nền xám là bộ nhớ.](figures/build/att_flow.svg)

## 6.8. Điểm quan sát

RTL được đối chiếu với golden ở hai điểm: mã tại `sat` trước khối chuyên dụng và
mã tại `result` sau khối chuyên dụng. Việc đối chiếu áp dụng cho cả các tensor
không được lưu vào bộ nhớ. Với đường không tạo `result`, testbench lấy mẫu trực
tiếp tại khối nhận.

## 6.9. RoPE

Khối RoPE là khối chuyên dụng cho Q và K. Nó quay từng cặp chiều $(j, j + 32)$
của một head theo vị trí token, rồi đổi scale về S8 (numerical contract). Lõi
chỉ hỗ trợ RoPE với hệ số 16 bit, $D_C = 32.767$.

### 6.9.1. Ghép cặp bằng hoán vị

Nhờ hoán vị $\pi$ của hàng W ở [mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder),
cột $c$ của tile Q hoặc K chứa chiều $\pi(c)$ của head.

![Hoán vị trong một head Q hoặc K. Hai chiều của một cặp RoPE ra ở hai cột liền nhau.](figures/build/rope_perm.svg)

- **DR-06-26** Entry drain cột $2j$ mang $a = X[j]$ và entry drain cột $2j + 1$ mang $b = X[j + 32]$
  của 9 làn.
- Q sau RoPE và K được lưu theo chiều sau hoán vị, trong vùng Q và KV cache. QK nhân
  Q và K của cùng chiều sau hoán vị nên điểm không đổi. Lõi không đổi lại về thứ tự
  gốc.
- V, O và context giữ thứ tự gốc.

### 6.9.2. Tạo C và S

**DR-06-27** Bộ tạo C, S tính lại đúng mã của ROM RoPE trong numerical contract từ ba bảng
nhỏ. Lõi không lưu ROM $512 \times 32$. Mã của ROM là

$$
C[p, j] = \mathrm{RNE}\big(32.767 \cos(p\,\omega_j)\big), \qquad
S[p, j] = \mathrm{RNE}\big(32.767 \sin(p\,\omega_j)\big), \qquad
\omega_j = 100000^{-j/32}
$$

Với vị trí $p$ và cặp $j$:

1. **DR-06-28** Pha: $u = p\,\Omega_j \bmod 2^{28}$. Với C dùng
   $\varphi = (u + 2^{26}) \bmod 2^{28}$; với S dùng $\varphi = u$.
2. Tách $\varphi$: dấu $\sigma = \varphi[27]$, bit đối xứng (mirror) $\mu = \varphi[26]$, chỉ số
   $i = \varphi[25{:}18]$, phần lẻ $f = \varphi[17{:}0]$.
3. Địa chỉ bảng $\tau$: $(i_0, i_1) = (i, i + 1)$ khi $\mu = 0$;
   $(i_0, i_1) = (256 - i, 255 - i)$ khi $\mu = 1$.
4. Nội suy: $Z = 2^{18} \tau_{i_0} + f\,(\tau_{i_1} - \tau_{i_0})$. Lấy
   $g = \lfloor Z / 2^{20} \rfloor$ khi $\sigma = 0$, $g = \lfloor -Z / 2^{20} \rfloor$
   khi $\sigma = 1$.
5. Sửa bit thấp: $y = g + \big((g \bmod 2) \oplus \beta\big)$, với $\beta$ là bit
   0 của mã đích ở địa chỉ $32p + j$ của bảng bit sửa: $\beta_C$ cho C,
   $\beta_S$ cho S.

$2^{28}$ ứng với một chu kỳ $2\pi$; $\sigma$ và $\mu$ chọn một phần tư chu kỳ.
Bước 5 đúng khi mã đích bằng $g$ hoặc $g + 1$. $g \bmod 2$ là bit 0 của $g$ ở
dạng bù hai.

![Bộ tạo C, S. Bảng $\tau$ có hai cổng đọc; mỗi làn tra bốn ô, hai ô cho C và hai ô cho S.](figures/build/rope_cs.svg)

| Bảng | Nội dung | Kích thước, miền |
|----|-------------------------|--------------|
| $\Omega$ | $\Omega_j = \mathrm{RNE}(2^{28} \omega_j / 2\pi)$ | $32 \times$ U26; $612 \ldots 42.722.830$ |
| $\tau$ | $\tau_i = \mathrm{RNE}(131.068 \sin(i\pi/512))$, $131.068 = 4 \cdot 32.767$ | $257 \times$ U17; $0 \ldots 131.068$ |
| Bit sửa | $(\beta_C, \beta_S)$ là bit 0 của $C[p, j]$ và $S[p, j]$ | $16.384 \times 2$ bit |

: **DR-06-29** Ba bảng của bộ tạo C, S. Công cụ đóng gói sinh $\Omega$, $\tau$ bằng số thực 64 bit
rồi RNE, và lấy bit sửa từ ROM của bộ tham số.

| Đại lượng | Độ rộng | Cận |
|-----------|--------|---------------|
| $p\,\Omega_j$ | Unsigned 35 bit | Giữ 28 bit thấp |
| $\tau_{i_1} - \tau_{i_0}$ | Signed 11 bit | $[-805, 805]$ |
| $f\,(\tau_{i_1} - \tau_{i_0})$ | Signed 29 bit | $[-210.691.040,\ 210.687.396]$ |
| $Z$ | Unsigned 35 bit | $0 \le Z \le 34.358.689.792 < 2^{35}$ |
| $\pm Z$ | Signed 36 bit | — |
| $g$, $y$ ($C$, $S$) | Signed 16 bit | $[-32.767,\ 32.767]$ |

: **DR-06-30** Độ rộng của bộ tạo C, S.

Với các bảng trên, bước 1–4 cho $g$ bằng mã ROM hoặc nhỏ hơn mã ROM 1 đơn vị ở
mọi $(p, j)$, nên bước 5 tái tạo đúng cả 16.384 mã C và 16.384 mã S. Có 9.257
mã C và 8.484 mã S cần cộng 1. Kết quả kiểm bằng số nguyên chính xác trên ROM
của bộ tham số nguồn, ngày 2026-12-13. Công cụ đóng gói phải kiểm lại điều này
mỗi lần tạo bảng.

Ví dụ $p = 71$, $j = 1$: $\Omega_1 = 29.813.297$, nên
$u = 71\,\Omega_1 \bmod 2^{28} = 237.695.895$.

- C: $\varphi = 36.369.303$, $\sigma = 0$, $\mu = 0$, $i = 138$, $f = 193.431$;
  $\tau_{138} = 98.188$, $\tau_{139} = 98.719$; $Z = 25.842.106.933$, $g = 24.644$.
  $\beta_C = 1$ khác bit 0 của $g$, nên $C = 24.645$.
- S: $\varphi = u$, $\sigma = 1$, $\mu = 1$, $i = 138$, nên $(i_0, i_1) = (118, 117)$;
  $Z = 22.642.840.613$, $g = \lfloor -Z / 2^{20} \rfloor = -21.594$. $\beta_S = 0$
  bằng bit 0 của $g$, nên $S = -21.594$.

| Bộ nhớ | Đọc | Ghi | Tài nguyên |
|--------|------------|-----------|-------------|
| $\Omega$, $32 \times 26$ bit | Một lần mỗi cặp khi nhận cột lẻ, địa chỉ $j$ | Khi nạp khối hệ số toàn cục, một word mỗi chu kỳ | LUTRAM |
| $\tau$, $257 \times 17$ bit | Hai lần mỗi chu kỳ, địa chỉ $i_0$ và $i_1$ | Như trên, qua cổng A | 1 BRAM18 hai cổng, dạng $1.024 \times 18$ |
| Bit sửa, $16.384 \times 2$ bit | Một lần mỗi làn, địa chỉ $\{p[8{:}0], j[4{:}0]\}$ | Như trên, word 32 bit chứa 16 cặp bit | 1 BRAM36, cổng ghi dạng $1.024 \times 36$, cổng đọc dạng $16.384 \times 2$ |

: **DR-06-31** Bộ nhớ của khối RoPE. Nội dung được nạp từ
[khối hệ số toàn cục](03-du-lieu-bo-nho.md#315-hệ-số) khi lệnh có
`cmd_load_desc = 1` và giữ tới lần đọc bảng mô tả model kế tiếp. BRAM36 cho phép
hai cổng khác độ rộng (AMD UG573).

### 6.9.3. Quay và chia

**DR-06-32** Với $a = X[j]$, $b = X[j + 32]$ của một làn (S8) và $(C, S)$ ở vị trí của làn,
khối tính (numerical contract)

$$
n_0 = aC - bS, \quad n_1 = bC + aS, \quad
r_0 = \mathrm{div\_RNE}(n_0,\ 32.767), \quad r_1 = \mathrm{div\_RNE}(n_1,\ 32.767)
$$

Khối dùng ba tích thay cho bốn:

$$
P_0 = (a + b)\,C, \quad P_1 = b\,(C + S), \quad P_2 = a\,(S - C), \quad
n_0 = P_0 - P_1, \quad n_1 = P_0 + P_2
$$

Hai cách tính cho cùng $n_0$, $n_1$ với mọi số nguyên. Mọi tích và tổng được giữ
chính xác.

![Quay, chia và đổi scale trong một làn của khối RoPE.](figures/build/rope_datapath.svg)

| Đại lượng | Độ rộng | Cận |
|------|---------------|-----------------------|
| $a + b$ | Signed 9 bit | $[-256, 254]$ |
| $C + S$, $S - C$ | Signed 17 bit | $\lvert \cdot \rvert \le 65.534$; ROM của bộ tham số cho $\le 46.340$ |
| $P_0$ | Signed 24 bit | $\lvert P_0 \rvert \le 256 \cdot 32.767 = 8.388.352$ |
| $P_1$, $P_2$ | Signed 24 bit | $\lvert \cdot \rvert \le 128 \cdot 65.534$ |
| $n_0$, $n_1$ | Signed 24 bit; phép cộng, trừ tính ở 25 bit | $\lvert n \rvert \le 2 \cdot 128 \cdot 32.767 = 8.388.352$ (numerical contract); ROM cho $\le 5.931.520$ |
| $r_0$, $r_1$ | Signed 10 bit | $\lvert r \rvert \le 256$; ROM cho $\le 181$ |

: Độ rộng của phép quay. Giá trị theo ROM tính trên mọi vị trí, mọi cặp và mọi mã
$a$, $b$ S8, ngày 2026-12-13.

**DR-06-33** **Chia cho 32.767.** Vì 32.767 lẻ, không có trường hợp đúng nửa, và

$$
\mathrm{div\_RNE}(n,\ 32.767) = \lfloor (n + 16.383) / 32.767 \rfloor
$$

Số 16.383 được cộng ngay vào $P_0$, nên tử đi ra khỏi phép quay là $n' = n + 16.383$. Đặt
$h = \lfloor n' / 2^{15} \rfloor$ và $z = (n' \bmod 2^{15}) + h$. Khi đó
$n' = 32.767\,h + z$ và

$$
r = h + [z \ge 32.767] - [z < 0].
$$

Với mọi $\lvert n \rvert \le 8.388.352$, $\lvert h \rvert \le 256$ và
$-256 \le z \le 33.023$, nên một lần sửa $\pm 1$ là đủ.

Ví dụ $p = 1$, $j = 0$, $(a, b) = (3, -4)$: $C = 17.704$, $S = 27.572$.
$P_0 = -17.704$, $P_1 = -181.104$, $P_2 = 29.604$, nên $n_0 = 163.400$ và
$n_1 = 11.900$. Với $n_0$: $n' = 179.783$, $h = 5$, $z = 15.943 + 5 = 15.948$,
nên $r_0 = 5$. Với $n_1$: $n' = 28.283$, $h = 0$, $z = 28.283$, nên $r_1 = 0$.

### 6.9.4. Đổi scale về S8

**DR-06-34**

$$
y_0 = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(r_0 M_h,\ s_h)\big), \qquad
y_1 = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(r_1 M_h,\ s_h)\big)
$$

- Với Q, $(M_h, s_h)$ là thanh ghi $9 + h$ của query head $h$; kết quả là Q sau
  RoPE. Với K, $(M_h, s_h)$ là thanh ghi $18 + g$ của KV head $g$; kết quả là
  mã K của KV cache. K chỉ được quantize một lần, ngay sau phép quay (numerical
  contract).
- $M_h$ thuộc lớp đổi scale (unsigned 16 bit). Bộ tham số có $s_h = 15 \ldots 16$,
  nên instance requant này có `S_MIN` = 15, `S_MAX` = 16.
- $\lvert r M_h \rvert \le 256 \cdot 65.535 < 2^{24}$, cần signed 25 bit. Sau dịch,
  giá trị không quá 512 (signed 11 bit) trước khi bão hòa.

| Phép, chế độ | Head của làn $m$ | Token của làn $m$ |
|-------------------|----------|--------|
| Q, chế độ chung, tile $j$, khối token $i$ | Query head $j$ | $9i + m$ |
| Q, chế độ tách, vòng $v$ | Query head $3v+\lfloor m/3\rfloor$ | $t_0+(m\bmod3)$ |
| K, chế độ chung, tile $j$, khối token $i$ | KV head $j$ | $9i + m$ |
| K, chế độ tách | KV head $\lfloor m/3\rfloor$ | $t_0+(m\bmod3)$ |

: **DR-06-35** Mốc $t_0$ lấy từ tag. Vòng $v$ là vòng $p$ của Linear tách; K chỉ có vòng 0.

Vị trí của làn là $p = L_{prev} + t$, với $t$ là token của làn và $L_{prev}$
của lệnh. Làn có `drn_mask` = 0 dùng $p \bmod 512$; kết quả của làn đó không
được ghi.

Ví dụ, ở layer 0, Q của head 0 có $(M_h, s_h) = (64.812, 16)$. Với $r_0 = 5$ ở
ví dụ của mục 6.9.3, $y_0 = \mathrm{RNE}(5 \cdot 64.812 / 2^{16}) = \mathrm{RNE}(4{,}94) = 5$.

### 6.9.5. Nhận entry, lịch phát và entry ra

**DR-06-36** **Nhận entry.** Khối có một thanh ghi chờ giữ 9 mã S8 của entry drain cột
chẵn. Một bit ghép cặp ở tầng lấy entry bảo đảm cột chẵn và cột lẻ đi xen kẽ.

- **Cột chẵn** được ghi vào thanh ghi chờ và không sinh entry ra.
- **Cột lẻ** không có thanh ghi riêng: các làn đọc mã thẳng từ tầng `sat`, là nơi
  giữ entry này cho tới khi làn cuối đã lấy mã. Cột lẻ thuộc cùng tag và mask với
  cột chẵn ngay trước nó, vì FIFO drain giữ đúng thứ tự.
- **DR-06-37** **Khoảng cách giữa các cột.** Cột chẵn kế tiếp chỉ được lấy sau cột lẻ
  trước ít nhất 17 chu kỳ, kể cả khi qua biên tile hoặc chuyển giữa Q và K. Vì
  vậy hai cột lẻ liên tiếp cách nhau ít nhất 18 chu kỳ.
- Tầng lấy entry kiểm tra các điều kiện trên trước khi lấy entry.
- **DR-06-38** Trạng thái ghép cặp và lịch phát bị xóa khi reset, khi bắt đầu lượt và
  khi có `kill`. Chúng không bị đặt lại khi nhận `copy` hoặc khi chuyển giữa hai
  phép Q và K.

**DR-06-39** **Lịch phát.** Chu kỳ được tính từ chu kỳ mã cột lẻ tới khối, coi là chu kỳ
0. Làn $m$ bắt đầu tại $u=2m$, với $m=0\ldots8$. $\Omega_j$ được đọc một lần cho
mỗi cặp khi cột lẻ tới và giữ cho cả 9 làn; bit sửa được đọc theo $(p,j)$ của
từng làn. Làn bị che vẫn chiếm đủ hai chu kỳ nhưng kết quả không được ghi. Mỗi bộ
nhân có thể nhận một phép mỗi chu kỳ.

| Bộ nhân | Thứ tự phát mỗi làn | Toán hạng |
|----|------------------|----------|
| N1 | $p\,\Omega_j$ | U9 × U26 |
| N2 | $P_0$ | S16 × S9 |
| N3 | Nội suy C rồi S | U18 × S11 |
| N4 | $P_1$ rồi $P_2$ | S8 × S17 |
| N5 | $r_0 M_h$ rồi $r_1 M_h$ | S10 × U17 |

: Lịch dùng năm bộ nhân của khối RoPE. Toán hạng U26 và U18 vào cổng 27 bit của
bộ nhân và được thêm bit 0 ở đầu trước khi nhân có dấu. Khi $s_h=15$, $M_h$ được
nhân đôi (U17), để phép dịch cuối luôn là 16.

- **DR-06-40** **N1 và N2** là hai bộ nhân riêng, nên tích pha và tích $P_0$ không
  tranh nhau, kể cả khi nhiều cặp cùng nằm trong pipeline.
- **N3, N4, N5:** mỗi bộ phát hai tích ở hai chu kỳ liên tiếp, với độ lệch cố
  định so với $u$, sau khi đã đủ toán hạng.
- **Bảng $\tau$:** N3 dùng cả hai cổng đọc của bảng $\tau$, đọc cho $C$ rồi cho
  $S$ ở hai chu kỳ liên tiếp.
- **DR-06-41** **Độ rộng của $Z$:** khi lập $Z$, $\tau$ được mở rộng trước khi dịch, rồi cộng
  với tích có dấu trên S36.

Các tích, chỉ số, hệ số và mask phải được làm trễ để luôn khớp với đúng làn.

![Lịch nhận entry và phát làn của khối RoPE.](figures/build/rope_timing.svg)

**DR-06-42** **Entry ra.** Entry ra rời khối đúng `ROPE_LAT` = 39 chu kỳ sau khi cột lẻ tới
khối, sau khi làn 8 tính xong. Ở làn $m$ của entry ra, bit [7:0] là $y_0$ (chiều sau hoán vị $c - 1$)
và bit [15:8] là $y_1$ (chiều sau hoán vị $c$). `drn_col` bằng $c$; `drn_mask` và
`drn_tag` lấy từ entry drain cột lẻ.

Kết quả của mọi làn được làm trễ để ra cùng cạnh với làn 8, kể cả khi làn 8 bị
che. Mỗi cặp cột có chỗ riêng trong pipeline cho tới lúc ghép entry ra. Khi không
phải chờ, 32 cặp liên tiếp của một tile chiếm $32\cdot18=576$ chu kỳ, tính từ
đầu tile này tới đầu tile kế.

## 6.10. Softmax

**DR-06-43** Softmax của token $t$, query head $h$ dùng điểm QK $x_{h,l}$ của mọi key hợp lệ
$l < L$, với $L = L_{prev} + t + 1$ (numerical contract):

$$
m_h = \max_{l < L} x_{h,l}, \qquad d_{h,l} = m_h - x_{h,l}, \qquad
E_{h,l} =
\begin{cases}
T_h[d_{h,l}] & d_{h,l} < 128 \\
0 & d_{h,l} \ge 128
\end{cases}, \qquad
S_h = \sum_{l < L} E_{h,l}
$$

$T_h$ là bảng mũ 128 ô của head $h$ trong layer. Lõi không tính và không lưu xác
suất. Thay vào đó, $E$ đi thẳng vào PV, rồi tổng PV của mỗi head được chuẩn hóa
bằng cặp $(R_h, k_h)$ tính từ $S_h$.

| Bước | Khối | Lúc chạy |
|--------------|-------|--------------|
| Tìm $m_h$, lưu điểm | Khối QK | Khi drain QK của token $t$ |
| Tính $E$ và $S_h$, cấp $E$ cho PV | Khối tạo E | Khi mảng chạy PV của token $t$ |
| Tính $(R_h, k_h)$ | Bộ chia | Sau key cuối của hàng |
| Chuẩn hóa | Làn requant | Khi drain PV của token $t$ |

: Các bước của softmax.

### 6.10.1. Khối QK: mask, max và bộ đệm điểm

Khối QK là khối chuyên dụng cho QK. Entry drain QK sau bão hòa có điểm $x_{m,l}$ (S8)
của query head $m$ ở làn $m$, với key $l = 64b + c$; $b$ là khối key trong tag và
$c$ là cột. Tag cũng cho token $t$ và layer $\ell$; $L = L_{prev} + t + 1$.

- **DR-06-44** **Mask.** Key hợp lệ khi $l < L$. Các key có $l \ge L$ chỉ xuất hiện ở khối
  key cuối, có điểm 0 và bị khối QK bỏ qua.
- **DR-06-45** **Max.** Khối có 9 thanh ghi $m_h$ (S8). Ở entry $l = 0$ ($b = 0$, $c = 0$),
  $m_h \leftarrow x_{h,0}$; key 0 luôn hợp lệ vì $L \ge 1$. Ở mỗi entry hợp lệ khác,
  $m_h \leftarrow \max(m_h, x_{h,l})$.
- **DR-06-46** **Ghi điểm.** Với mỗi entry hợp lệ, khối ghi word $l$ của bộ đệm điểm; bit
  $[8h + 7 : 8h]$ là $x_{h,l}$.
- **DR-06-47** **Hàng sẵn sàng.** Entry cuối của hàng có $b = \lceil L/64 \rceil - 1$ và
  $c = 63$. Sau khi xử lý entry này, khối báo hàng sẵn sàng cho khối tạo E kèm
  $(\ell, t, L, m_0 \ldots m_8)$, và giữ các giá trị này tới khi khối tạo E nhận.
- **Nhận entry.** Khối nhận mọi entry mà tầng lấy entry đã đặt trước chu kỳ nhận. Entry
  đầu của hàng ($b=0,c=0$) dùng quyền ghi bộ đệm điểm đã được chiếm từ lúc lấy
  entry, nên khối không kiểm tra lại điều kiện trống.
- Khối không tạo entry ra và có độ trễ cố định.
- Không cần mã lỗi cho trường hợp hàng không có key hợp lệ, vì key 0 luôn hợp
  lệ.

**Bộ đệm điểm** có 512 word 72 bit, là một BRAM36 dạng $512 \times 72$ với một
cổng ghi và một cổng đọc. Địa chỉ là $l$ (9 bit). Khối QK ghi và khối tạo E đọc.
Các word có $l \ge L$ không bao giờ được đọc, nên không cần xóa.

![Khối QK. Ví dụ dưới: token có $L = 71$ chạy hai khối key; ở khối key 1 chỉ cột 0…6 hợp lệ.](figures/build/sm_qk_block.svg)

### 6.10.2. Khối tạo E

**DR-06-48** Khối tạo E bắt đầu một hàng khi khối QK báo hàng sẵn sàng và tổng $S$ của
hàng trước đã được các bộ chia lấy hết. Khối chép $(\ell, t, L, m_0 \ldots m_8)$ vào thanh ghi hàng và
đặt $S_h = 0$. Sau đó, với $l = 0 \ldots L - 1$ theo thứ tự, khối thực hiện các
bước sau.

1. **DR-06-49** Đọc word $l$ của bộ đệm điểm, được $x_{0,l} \ldots x_{8,l}$.
2. $d_{h,l} = m_h - x_{h,l}$. Hiệu của hai mã S8 tính ở 9 bit; với key hợp lệ nó
   luôn nằm trong $0 \ldots 255$, nên lấy 8 bit thấp (U8).
3. $E_{h,l} = T_h[d_{h,l}]$ khi bit 7 của $d_{h,l}$ bằng 0, ngược lại $E_{h,l} = 0$.
4. $S_h \leftarrow S_h + E_{h,l}$ (unsigned 17 bit).
5. Ghi $(E_{0,l}, \ldots, E_{8,l})$ vào FIFO E.

**DR-06-50** Sau key $L - 1$, 9 tổng được giữ nguyên trong thanh ghi cộng dồn, gọi là
thanh ghi giữ tổng $S$, cho tới khi các bộ chia lấy hết; khối kết thúc hàng.

![Khối tạo E và bộ chia. Bảng mũ được nạp khi bắt đầu layer.](figures/build/sm_egen.svg)

- Mọi key $l < L$ đều hợp lệ theo causal mask, nên bước 1–5 không cần mask.
- **DR-06-51** Khối chỉ phát lần đọc key $l$ khi FIFO E còn đủ chỗ cho mọi phần tử đang nằm
  trong pipeline và phần tử mới. Pipeline sau lần đọc không dừng. Khi FIFO E
  luôn có chỗ, khối xử lý một key mỗi chu kỳ, bằng với tốc độ PV tiêu thụ toán
  hạng.
- FIFO E đưa $E$ tới [bộ cấp activation](04-matmul-os-g.md#451-nguồn-theo-phép)
  bằng handshake valid/ready: làn cấp $m$ nhận $E_{m,l}$ ở chỉ số $k = l$. Bộ cấp lấy đúng
  $L$ phần tử cho PV của token $t$.
- $S_h \ge 255$, vì key có điểm lớn nhất cho $E = T_h[0] = 255$, và
  $S_h \le 512 \cdot 255 = 130.560$.

**DR-06-52** **Bộ nhớ bảng mũ** gồm 9 bộ nhớ, mỗi head một bộ $32 \times 32$ bit (128 mã U8).

- Ghi khi nạp, một word 32 bit mỗi chu kỳ: word $n$ của bảng mũ
  ($n = 0 \ldots 287$) vào bộ nhớ của head $\lfloor n/32 \rfloor$, địa chỉ
  $n \bmod 32$.
- Đọc: $T_h[d]$ là byte $d \bmod 4$ của word $\lfloor d/4 \rfloor$ của bộ nhớ head
  $h$. Mỗi chu kỳ đọc một mã ở mỗi head.
- Bộ nhớ bảng mũ dùng LUTRAM hai cổng, tổng 9.216 bit.

FIFO E cũng dùng LUTRAM, gồm `EG_FIFO_DEPTH` phần tử 72 bit.

Ví dụ ở layer 0, head 0: $T_0[0 \ldots 10] = 255, 236, 219, 203, 189, 175, 162,
150, 140, 129, 120$, và ô khác 0 cuối cùng là $d = 82$. Một hàng có $L = 3$ và
điểm $40, 39, 38$ cho $m_0 = 40$, $d = 0, 1, 2$, $E = 255, 236, 219$ và $S_0 = 710$.

### 6.10.3. Bộ chia và thanh ghi chuẩn hóa

**DR-06-53** Với mỗi $S$ (unsigned 17 bit, $255 \ldots 130.560$), bộ chia tính
(numerical contract)

$$
k = \lfloor \log_2 S \rfloor + 5, \qquad R = \mathrm{div\_RNE}(4095 \cdot 2^k,\ S)
$$

1. $k$ bằng vị trí bit 1 cao nhất của $S$ (7…16) cộng 5, nên $k = 12 \ldots 21$.
2. $N = 4095 \cdot 2^k$ (unsigned 33 bit). Số dư ban đầu là
   $\lfloor N / 2^{17} \rfloor$, luôn nhỏ hơn $S$ vì $S \ge 2^{k - 5}$.
3. Thực hiện 17 bước dịch–trừ, lần lượt với bit 16 tới bit 0 của $N$. Ở mỗi
   bước, số dư mới bằng số dư cũ nhân 2 cộng với bit của $N$. Nếu số dư mới
   không nhỏ hơn $S$ thì trừ đi $S$ và bit thương bằng 1; ngược lại bit thương
   bằng 0. Kết quả là thương $q$ (unsigned 17 bit) và số dư $z_r$.
4. $R = q + 1$ khi $2 z_r > S$, hoặc khi $2 z_r = S$ và $q$ lẻ. Ngược lại $R = q$.

| Đại lượng | Độ rộng | Miền |
|---|---|---|
| $k$ | Unsigned 5 bit | $12 \ldots 21$ |
| $N$ | Unsigned 33 bit | $\le 4095 \cdot 2^{21} = 8.587.837.440$ |
| Số dư | Unsigned 17 bit; so sánh ở 18 bit | $< S$ |
| $q$ | Unsigned 17 bit | $65.520 \ldots 131.040$ |
| $R$ | Unsigned 17 bit | $65.521 \ldots 131.040$ |

: Độ rộng của bộ chia. Thuật toán cho đúng $\mathrm{div\_RNE}(4095 \cdot 2^k, S)$ với
cả 130.306 giá trị của $S$ (đã kiểm tra toàn bộ ngày 2026-12-13).

- **DR-06-54** Khối có 3 bộ chia lặp, mỗi bộ ra một bit thương mỗi chu kỳ. Một $S$
  mất `DIV_LAT` = 18 chu kỳ: một chu kỳ nạp và 17 bước, làm tròn ở bước cuối. 9
  head được chia trong 3 vòng; head $h$ dùng bộ chia $h \bmod 3$ ở vòng
  $\lfloor h/3 \rfloor$.
- **DR-06-55** **Thanh ghi chuẩn hóa** giữ 9 cặp $(R_h, k_h)$, token $t$ và layer $\ell$. Nó
  có ba trạng thái:
  - *trống*: sau reset, và từ khi tầng lấy entry lấy entry drain PV có $c = 63$ của
    token đang giữ;
  - *chờ*: từ khi khối phát $S_0$ vào bộ chia;
  - *hợp lệ*: từ khi vòng chia thứ ba ghi xong kết quả.
- Khi thanh ghi giữ tổng $S$ đầy và thanh ghi chuẩn hóa trống, $S_0 \ldots S_8$
  được phát vào ba bộ chia trong ba vòng: vòng $r$ nhận
  $S_{3r}, S_{3r+1}, S_{3r+2}$. Vòng sau được phát khi cả ba bộ chia rỗi. Thanh
  ghi giữ tổng $S$ trống sau khi vòng cuối được phát.
- Với entry drain PV của token $t$ ở layer $\ell$, tầng lấy entry dùng $(R_m, k_m)$ cho
  làn $m$ khi thanh ghi chuẩn hóa hợp lệ và đang giữ đúng $(\ell,t)$.

Ví dụ $S = 710$: bit cao nhất là bit 9, nên $k = 14$ và $N = 67.092.480$. Phép
chia cho $q = 94.496$, $z_r = 320$; $2 z_r < 710$, nên $R = 94.496$.

$(R, k)$ của token $t$ sẵn sàng sau key cuối của hàng khoảng $3 \cdot$ `DIV_LAT` =
54 chu kỳ. Trong thời gian này, các entry drain PV đã vào FIFO phải đợi. Mảng vẫn có thể bắt
đầu QK của token $t+1$ sau chu kỳ kết thúc của PV, miễn là còn slot trống khi
issue bước mang `cap`.

### 6.10.4. Thứ tự theo token

**DR-06-56** Với từng $t\in J$ tăng dần, mảng phát QK rồi PV. Mỗi tài nguyên dưới đây chỉ giữ
dữ liệu của một token tại một thời điểm. Mảng có thể đã tính QK của token kế
tiếp, nhưng tầng lấy entry chỉ lấy entry drain QK đó sau khi đã lấy entry PV cột 63 của
token trước.

| Tài nguyên | Bắt đầu giữ token $t$ | Giải phóng khi |
|-------------|-----------------|--------------|
| Bộ đệm điểm | Tầng lấy entry giữ chỗ cho cột 0 của khối QK đầu tiên của $t$ | Khối tạo E phát lần đọc key $L - 1$ |
| Thanh ghi max và $(\ell, t, L)$ của khối QK | Entry drain QK đầu tiên của $t$ | Khối tạo E chép vào thanh ghi hàng |
| Thanh ghi giữ tổng $S$ | Khối tạo E xử lý xong key $L - 1$ | Vòng chia cuối được phát |
| Thanh ghi chuẩn hóa | $S_0$ được phát vào bộ chia | Tầng lấy entry lấy entry drain PV có $c = 63$ |
| Bộ nhớ bảng mũ | Lần nạp của layer | Lần nạp của layer kế |

: Tài nguyên dùng chung giữa các token.

![Thứ tự xử lý hai token liên tiếp. Trục ngang là thời gian, không theo tỉ lệ.](figures/build/sm_token_order.svg)

Không được chạy QK của token $t + 1$ trước PV của token $t$. Nếu làm vậy, entry drain
QK của token $t + 1$ phải chờ bộ đệm điểm được giải phóng, trong khi khối tạo E chỉ
đọc hết và giải phóng bộ đệm điểm khi PV của token $t$ lấy $E$; hai bên chờ nhau nên lõi
bị deadlock.

**DR-06-57** Sau reset, bộ đệm điểm không giữ hàng nào, khối tạo E rỗi, thanh ghi giữ tổng
$S$ và thanh ghi chuẩn hóa đều trống, FIFO E rỗng.

## 6.11. Cộng residual

Khối residual là khối chuyên dụng cho O và down. Với mỗi entry drain, khối đọc mã
residual cũ của 9 phần tử, cộng với đầu ra O hoặc down, đưa mã residual mới ra
bộ đệm ra và cộng bình phương của mã mới vào bảng tổng bình phương.

![Cộng residual và RMSNorm. Khối viền đậm là khối residual và hai bước của khối RMSNorm; khối nền xám là bộ nhớ. Hàng trên chạy khi drain O hoặc down; hàng dưới chạy sau khi vùng residual đã ghi xong.](figures/build/norm_flow.svg)

### 6.11.1. Phép tính

**DR-06-58** Với phần tử của làn $m$, khối đưa hai nhánh về cùng scale có $g = 8$ bit phần lẻ
rồi cộng (numerical contract):

$$
L = \mathrm{requant}(q_L;\ M_L, s_L), \qquad
R = \mathrm{requant}(q_R;\ M_R, s_R), \qquad
y = \mathrm{sat}_{S16}\big(\mathrm{rshift\_RNE}(L + R,\ 8)\big)
$$

- **DR-06-59** $q_R$ là mã S16 của đầu ra O hoặc down ở làn $m$, sau bão hòa.
- $q_L$ là mã cũ của cùng phần tử trong vùng residual: mã embedding S8 khi drain O
  của layer 0; residual sau FFN của layer trước khi drain O của các layer khác;
  residual sau attention của cùng layer khi drain down.
- $(M_L, s_L)$ và $(M_R, s_R)$ là hai **hệ số đổi scale nhánh** của phép cộng, dùng
  chung cho mọi phần tử và thuộc lớp đổi scale. Máy tính tạo chúng từ
  $c_L = 2^8 \delta_L / \delta_y$ và $c_R = 2^8 \delta_R / \delta_y$, với
  $\delta_L$, $\delta_R$, $\delta_y$ là scale của $q_L$, $q_R$ và $y$.
- Không bão hòa $L$ và $R$. Cộng $L + R$ chính xác rồi làm tròn một lần.

| Đại lượng | Độ rộng | Miền hoặc cận |
|----------|--------|-------------------|
| $q_L$ | Signed 16 bit | S16; mã embedding S8 được mở rộng dấu |
| $q_R$ | Signed 16 bit | S16 |
| $M_L$, $M_R$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_L$, $s_R$ | — | $1 \ldots 15$ và $6 \ldots 18$ |
| $q_L M_L$, $q_R M_R$ | Signed 32 bit | $\lvert q M \rvert \le 2^{15} (2^{16} - 1) < 2^{31}$ |
| $L$, $R$ | S31, S26 | $\lvert L\rvert\le1.073.725.440$, $\lvert R\rvert\le33.553.920$ |
| $L + R$ | S32 | Hai nhánh được mở rộng dấu trước khi cộng |
| $\mathrm{rshift\_RNE}(L + R,8)$ | S24 | Trị tuyệt đối không quá 4.325.310 |
| $y$ | Signed 16 bit | S16 |

: Độ rộng ở một làn của khối residual. Khoảng $s$ tính từ scale của bộ tham số
nguồn với $g = 8$.

Ví dụ ở layer 0, khi drain O: $(M_L, s_L) = (54.926, 1)$ và
$(M_R, s_R) = (56.502, 8)$. Với $q_L = 100$, $q_R = -2.000$:
$L = 2.746.300$, $R = \mathrm{RNE}(-441.421{,}875) = -441.422$,
$L + R = 2.304.878$, và $y = \mathrm{RNE}(9.003{,}43) = 9.003$.

Khối có 3 làn, phục vụ 9 phần tử của một entry trong 3 đợt; đợt $g$ xử lý phần tử
$3g \ldots 3g+2$. Mỗi làn có một bộ nhân đổi scale dùng chung cho hai nhánh: ở mỗi
đợt, mã cũ đi vào trước, mã mới đi vào ở chu kỳ sau. Mỗi làn còn có một instance
$\mathrm{rshift\_RNE}$ 8 bit và một instance bão hòa S16.

### 6.11.2. Phần tử, đọc và ghi

**DR-06-60** Phần tử mà làn $m$ xử lý được xác định từ entry drain, với $g = \lfloor m/3 \rfloor$:

- Ở chế độ chung, tile $j$, khối token $i$: token $9i + m$, kênh $64j + c$.
- Ở chế độ tách, vòng $p$: token $t_0+m-3g$, kênh $64(3p + g) + c$. Token đầu
  $t_0$ lấy từ tag.

Khối FFN cũng xác định phần tử theo quy tắc này. Làn có bit `drn_mask` bằng 0
không đọc, không ghi và không cộng bình phương.

- **DR-06-61** **Nhận entry.** Hai lần nhận entry drain liên tiếp phải cách nhau ít nhất 6 chu kỳ.
  Trong 6 chu kỳ đó, tầng `sat` giữ nguyên mã của entry. Nhịp nhận 1/6 này cao hơn
  nhịp tối thiểu mà O (1/9) và down (1/24) yêu cầu.
- **Đọc $q_L$.** Ở chu kỳ nhận entry, khối gửi tối đa 9 yêu cầu đọc, mỗi yêu cầu
  kèm $(t, k)$, tới cổng B của
  [bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation). Các yêu cầu
  được phát trong cùng một cạnh và dữ liệu trả về sau `B_LAT` chu kỳ.
- **DR-06-62** **Ghi $y$.** Entry ra gồm 9 mã $y$ (16 bit), `drn_mask`, `drn_col` và
  `drn_tag` của entry drain. Bộ chọn đích ghi entry ra vào vùng residual, đúng phần
  tử đã đọc, đè lên $q_L$.
- **Hệ số.** Khối lấy hệ số đổi scale nhánh của phép cộng đang chạy từ thanh ghi hệ
  số theo head.
- **DR-06-63** **Độ trễ.** Từ lúc nhận entry tới lúc entry ra rời khối mất đúng
  `RES_LAT` = `B_LAT` + 11 = 23 chu kỳ.

Mỗi phần tử được đọc và ghi đúng một lần trong một phép, nên lần đọc của một entry
không trùng phần tử với lần ghi của entry trước.

### 6.11.3. Bảng tổng bình phương

**DR-06-64** Bảng giữ $Q_t = \sum_k y_{t,k}^2$ (unsigned 40 bit) của mỗi token mà phép
ghi vùng residual gần nhất đã xử lý, cho RMSNorm kế tiếp. Ô $n$ của bảng ứng với
token $t_{\mathrm{first}} + n$, trong đó $t_{\mathrm{first}}$ là token đầu của phép
ghi đó.

- Bảng có 3 bank BRAM, mỗi bank $171 \times 40$ bit. Ô $n$ nằm ở bank $n \bmod 3$,
  hàng $\lfloor n/3 \rfloor$. Mỗi bank có một bộ bình phương và cộng dồn.
- **Chế độ chung:** làn $m$ là token $9i + m$, ô $9i + m$; đợt $g$ ghi ba ô của
  hàng $3i + g$.
- **Chế độ tách:** token $t_0+r$ nhận ba làn $r$, $3 + r$, $6 + r$ của cùng
  entry, nên bank $r$ cộng dồn $y_r^2$, $y_{3+r}^2$ và $y_{6+r}^2$ qua ba đợt rồi
  ghi vào ô $r$. Ở layer cuối khi prefill, chỉ có token $T - 1$, nằm ở ô 0.
- **DR-06-65** **Gửi mã để tính tổng.** Mỗi đợt, khối residual phát một `square` gồm
  3 mã $y$ đã bão hòa, hàng và các cờ. Ba đợt rời khối ở `B_LAT` + 7,
  `B_LAT` + 9 và `B_LAT` + 11 chu kỳ sau khi nhận `sat`, không phụ thuộc vào việc
  entry ra có phải chờ ghi vào đích hay không. Khối residual đặt:
  - `replace=1` khi $c=0$ và chỉ số tile hoặc vòng bằng 0; ở chế độ tách chỉ đặt ở
    đợt đầu.
  - `keep=1` ở chế độ tách, để cộng tiếp vào tổng của đợt trước.
  - `write=1` ở mọi đợt của chế độ chung và ở đợt cuối của chế độ tách.
  - `last=1` ở đợt cuối của entry cuối của O hoặc down, xác định theo tag và cột,
    kể cả khi khối token cuối không đủ 9 làn.
- **DR-06-66** **Cập nhật bảng.** Bảng tự bình phương mã, đọc, cộng và ghi. Số hạng
  cũ là 0 khi `replace=1`, là tổng của đợt trước khi `keep=1`, và là giá trị của ô
  trong các trường hợp còn lại. Lần ghi xảy ra đúng `SUM_LAT` = 3 chu kỳ sau khi
  nhận `square`. Cùng một ô được đọc lại sớm nhất sau 6 chu kỳ, nên bảng không
  cần chuyển tiếp (forward) kết quả. `sum_done` lên một chu kỳ sau lần ghi của đợt
  có `last=1`.
- **DR-06-67** **Nguồn embedding.** Khối ghi embedding gửi tổng đầy đủ của từng token qua
  kênh `total`. Bảng ghi thẳng tổng này vào ô $t$, và đặt `last=1` chỉ khi
  $t=T-1$. Trong trạng thái `EMB`, `sum_done` được dùng bởi khối ghi embedding.
  Trong trạng thái `RUN`, bộ điều phối dùng xung này cho O và down.

| Đại lượng | Độ rộng | Cận |
|---|---|---|
| $y^2$ | Unsigned 31 bit | $\le 2^{30}$ |
| Tổng ba làn ở chế độ tách | Unsigned 32 bit | $\le 3 \cdot 2^{30}$ |
| $Q_t$ | Unsigned 40 bit | $\le 576 \cdot 2^{30}$ |

: **DR-06-68** Độ rộng của tổng bình phương.

Sau reset, nội dung bảng không xác định. Khối ghi embedding khởi tạo ô của từng
token. Mỗi phép residual thay tổng cũ bằng giá trị mới ở entry đầu tiên của từng
token.

## 6.12. RMSNorm

**DR-06-69** Khối RMSNorm nằm ngoài đường drain. Mỗi lần chạy, khối chuẩn hóa vector 576 mã
của mỗi token trong vùng residual và ghi mã A12 vào vùng đầu vào Linear của
[bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation).

| Lần chạy | Vùng residual đang chứa | Hệ số | Token |
|--------|-------------|---------------|---------|
| Trước attention của layer $\ell$ | Mã embedding S8 ($\ell = 0$) hoặc residual sau FFN của layer $\ell - 1$ | Khối hệ số layer $\ell$: gamma ở word 6.144…6.719; hệ số đổi tổng bình phương ở word 7.296 | $0 \ldots T - 1$ |
| Trước FFN của layer $\ell$ | Residual sau attention của layer $\ell$ | Khối hệ số layer $\ell$: gamma ở word 6.720…7.295; hệ số đổi tổng bình phương ở word 7.297 | $0 \ldots T - 1$; chỉ $T - 1$ ở layer cuối khi prefill |
| RMSNorm cuối | Residual sau FFN của layer 29 | Khối hệ số toàn cục | $T - 1$ |

: Ba loại lần chạy của khối RMSNorm.

**DR-06-70** Khối bắt đầu một lần chạy khi đủ cả ba điều kiện:

1. Phép ghi vùng residual ngay trước (drain O, drain down hoặc ghi embedding) đã ghi
   xong mọi phần tử và cập nhật xong bảng tổng bình phương.
2. Với RMSNorm của layer $\ell$, nửa $\ell \bmod 2$ của bộ đệm hệ số layer đã
   chứa khối hệ số layer $\ell$.
3. Matmul engine không đọc bộ đệm activation trong suốt lần chạy, tới khi khối
   báo xong.

Mỗi lần chạy gồm bước 1 rồi bước 2. Khối báo xong cho bộ điều phối khi phần tử
cuối của bước 2 đã được ghi.

### 6.12.1. Bước 1: hệ số chuẩn hóa

**DR-06-71** Với mỗi token $t$, khối tính hệ số chuẩn hóa $(u_t, e_t)$ từ $Q_t$ của
[bảng tổng bình phương](#6113-bảng-tổng-bình-phương) (numerical contract):

$$
\mu =
\begin{cases}
\mathrm{rshift\_RNE}(Q_t M_\mu,\ s_\mu) + \varepsilon & s_\mu \ge 0 \\
Q_t M_\mu \cdot 2^{-s_\mu} + \varepsilon & s_\mu < 0
\end{cases}
$$

$$
e_t = \left\lfloor \frac{\mathrm{bitlen}(\mu) - 41}{2} \right\rfloor, \qquad
w = \min\big(\max(\mathrm{rshift\_RNE}(\mu,\ 24 + 2e_t),\ 65.536),\ 262.143\big)
$$

$$
h = \left\lfloor \frac{w - 65.536}{1.024} \right\rfloor, \qquad
f = w \bmod 1.024, \qquad
u_t = \mathrm{rshift\_RNE}\big(1.024\, v_h - (v_h - v_{h+1}) f,\ 10\big)
$$

- $(M_\mu, s_\mu)$ là hệ số đổi tổng bình phương sang trung bình, thuộc lớp phi
  tuyến. $\varepsilon$ là mã epsilon, bằng 10.995.116 với SmolLM2-135M. $\mu$
  là trung bình bình phương cộng epsilon, scale $2^{-40}$.
- $\mathrm{bitlen}(\mu)$ là vị trí bit 1 cao nhất của $\mu$ cộng 1. Phép chia
  lấy sàn cả khi tử âm, ví dụ $\lfloor -17/2 \rfloor = -9$.
- **DR-06-72** Kết quả làm tròn trước khi chặn vào miền của $w$ phải giữ ít nhất 19 bit, vì
  giá trị có thể bằng 262.144. Số dịch $s_\gamma+14+e_t$ phải được tính bằng số có
  dấu ít nhất 8 bit, rồi mới đổi sang độ lệch so với `S_MIN`. Số dịch $24+2e_t$
  lấy trực tiếp từ vị trí cặp bit 1 cao nhất của $\mu$.
- **DR-06-73** $v_0 \ldots v_{192}$ là 193 nút U14 của bảng R192. Chỉ làm tròn đúng một lần,
  trên toàn bộ tử số của $u_t$; không được làm tròn riêng
  $(v_h - v_{h+1}) f / 1.024$.

| Đại lượng | Độ rộng | Miền hoặc cận |
|-----------|-------------|--------------------|
| $Q_t$ | Unsigned 40 bit | $\le 576 \cdot 2^{30}$ |
| $M_\mu$, $s_\mu$ | Unsigned 24 bit; — | $M_\mu > 0$; $s_\mu \in [-6, 19]$ |
| $Q_t M_\mu$ | Unsigned 64 bit | |
| $\mu$ | Unsigned 70 bit | $\varepsilon \le \mu < 2^{70}$, kể cả dịch trái tối đa 6 bit |
| $e_t$ | Signed 5 bit | $[-9, 14]$; số dịch $24 + 2e_t$ thuộc $[6, 52]$ |
| $w$ | Unsigned 18 bit | $[65.536, 262.143]$, scale $2^{-16}$ |
| $h$, $f$ | Unsigned 8 bit, unsigned 10 bit | $[0, 191]$, $[0, 1.023]$ |
| $v_h - v_{h+1}$ | Unsigned 7 bit | $[16, 126]$ |
| $(v_h - v_{h+1}) f$ | Unsigned 17 bit | $\le 126 \cdot 1.023$ |
| Tử $1.024\, v_h - (v_h - v_{h+1}) f$ | Unsigned 24 bit | $[8.192 \cdot 1.024,\ 16.383 \cdot 1.024]$ |
| $u_t$ | Unsigned 14 bit | $[8.192, 16.383]$, scale $2^{-14}$ |

: Độ rộng ở bước 1.

Ví dụ, vector toàn 0 có $Q_t = 0$, nên $\mu = \varepsilon = 10.995.116$ và
$\mathrm{bitlen}(\mu) = 24$. Do đó $e_t = \lfloor -17/2 \rfloor = -9$,
$w = \mathrm{RNE}(10.995.116 / 2^6) = 171.799$, $h = 103$, $f = 791$. Với
$v_{103} = 10.143$, $v_{104} = 10.112$, tử bằng $10.361.911$ và $u_t = 10.119$.
Đầu ra của mọi kênh là 0 vì mã vào bằng 0.

- **DR-06-74** Bước 1 là pipeline nhận một ô của
  [bảng tổng](#6113-bảng-tổng-bình-phương) mỗi chu kỳ, từ ô 0; ô $n$ ứng với token
  $first + n$. Một lần chạy bắt đầu ở token 0 ($first = 0$) hoặc chỉ có một token.
  Lần chạy chỉ dùng token $T - 1$ có $first = T - 1$ và chỉ đọc ô 0.
- $(M_\mu, s_\mu)$ đọc một lần ở đầu lần chạy: từ bộ đệm hệ số layer với RMSNorm
  của layer, từ thanh ghi của khối với RMSNorm cuối.
- $(u_t, e_t)$ được ghi vào **bảng $(u, e)$**: 9 bank LUTRAM, token $first + n$ ở
  bank $n \bmod 9$, địa chỉ $\lfloor n/9 \rfloor$, mỗi ô 19 bit.

### 6.12.2. Bước 2: nhân gamma

**DR-06-75** Bước 2 đọc lại vùng residual theo thứ tự dưới đây. Lần đọc đầu được phát
`ISSUE_LEAD` = `N1_LAT` − `A_LAT` = 6 chu kỳ sau khi bước 1 nhận ô cuối của khối
token đầu; hệ số chuẩn hóa của khối đó được ghi trước khi mã activation về.

```text
for i = 0 .. ceil(count/9) - 1:
    for k = 0 .. 575:
        làn m: t = first + 9i + m, chỉ bật nếu 9i + m < count
```

**DR-06-76** Với phần tử của làn $m$ (numerical contract):

$$
y = \mathrm{sat}_{S12}\Big(\mathrm{rshift\_RNE}\big(q\, u_t\, M_\gamma[k],\ s_\gamma[k] + 14 + e_t\big)\Big)
$$

- $q$ là mã trong vùng residual. Khối đọc 9 mã của cùng kênh $k$ qua cổng A,
  theo cách đọc của Linear chung
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)).
- $(M_\gamma[k], s_\gamma[k])$ là **hệ số gamma** của kênh $k$, lớp phi tuyến,
  đã gộp gamma và smoothing của các Linear nhận. Bit [24:0] của word hệ số là
  $M_\gamma$, bit [31:25] là $s_\gamma$. Một word mỗi chu kỳ, dùng chung cho 9 làn.
- $(u_t, e_t)$ của 9 token đọc từ bank $m$, địa chỉ $i$ của bảng $(u, e)$.
- Nhân $q u_t$ trước rồi nhân với $M_\gamma$. Giữ đủ tích tới lần làm tròn duy
  nhất ở cuối.
- **DR-06-77** Khối ghi 9 mã $y$ (signed 12 bit, mở rộng dấu thành 16 bit) vào vùng đầu vào
  Linear, cùng token và kênh, qua cổng B. 9 phần tử nằm ở 9 bank khác nhau nên
  ghi trong một chu kỳ.
- Làn có $9i + m \ge count$ không đọc và không ghi. Lần chạy chỉ dùng token
  $T - 1$ có một khối token bắt đầu ở $T - 1$, và chỉ làn 0 đọc và ghi.

| Đại lượng | Độ rộng | Miền hoặc cận |
|------------|---------------|----------------|
| $q$ | Signed 16 bit | S16, hoặc mã embedding S8 |
| $q u_t$ | Signed 30 bit | $\lvert q u_t \rvert \le 2^{15} \cdot 16.383 < 2^{29}$ |
| $M_\gamma$ | Signed 25 bit | $2^{23} \le \lvert M_\gamma \rvert \le 2^{24} - 1$ |
| $q u_t M_\gamma$ | Signed 54 bit | $< 2^{53}$ |
| Số dịch $s_\gamma + 14 + e_t$ | Unsigned 6 bit sau khi trừ 20 | $[20, 60]$, vì $s_\gamma \in [15, 32]$ |
| $y$ | Signed 12 bit | S12 |

: Độ rộng ở bước 2.

Bước 2 nhận tối đa 9 phần tử mỗi chu kỳ, và mỗi khối token cần 576 lần phát.
Chạy cả $T=512$ token cần 32.832 lần phát; chạy riêng token cuối $z$ cần 576
lần. Các số này chưa cộng độ trễ pipeline. Khối làm trễ hệ số gamma và
$(u_t, e_t)$ để khớp với dữ liệu đọc từ bộ đệm activation.

### 6.12.3. Bảng và thanh ghi

| Bộ nhớ | Nội dung | Tài nguyên | Nạp |
|-------|---------------|------------|----------|
| Bảng R192 | 193 nút U14 $v_0\ldots v_{192}$ | Hai bank LUTRAM chẵn và lẻ, 97 và 96 word | Nút $i$ vào bank $i\bmod2$, địa chỉ $\lfloor i/2\rfloor$ |
| Bảng gamma cuối | 576 word hệ số gamma của RMSNorm cuối | 1 BRAM36 dạng $1.024 \times 36$ | Từ khối hệ số toàn cục |
| Thanh ghi hệ số cuối | $(M_\mu, s_\mu)$ của RMSNorm cuối; $\varepsilon$ | 2 thanh ghi 32 bit | Từ khối hệ số toàn cục |
| Bảng $(u, e)$ | $(u_t, e_t)$ của mọi token của lượt | 9 bank LUTRAM $57 \times 19$ bit | Bước 1 |

: **DR-06-78** Bộ nhớ của khối RMSNorm.

Để lấy $(v_h,v_{h+1})$ trong một lần đọc, khối đọc bank chẵn tại địa chỉ
$\lfloor(h+1)/2\rfloor$ và bank lẻ tại địa chỉ $\lfloor h/2\rfloor$. Khi $h$
chẵn, $v_h$ lấy từ bank chẵn và $v_{h+1}$ lấy từ bank lẻ. Khi $h$ lẻ, thứ tự này
đảo lại.

Các bảng và thanh ghi nạp từ khối hệ số toàn cục được giữ tới lần đọc bảng mô tả
model kế tiếp. Nút của bảng R192 nằm ở bit [13:0] của word, các bit khác bằng 0.
$\varepsilon$ nằm ở bit [23:0] của word.

RMSNorm của mọi layer và RMSNorm cuối dùng chung bảng R192 và $\varepsilon$.

## 6.13. FFN

**DR-06-79** Khối FFN là khối chuyên dụng cho gate và up. Khi drain gate, khối tra bảng SiLU và
ghi mã SiLU vào vùng product của
[bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation). Khi drain up, khối
đọc lại mã SiLU của cùng phần tử, nhân với mã up, đổi scale và ghi tích đè lên
mã SiLU. Down đọc tích từ vùng product.

![Khối FFN. Hàng trên chạy khi drain gate tile $j$, hàng dưới khi drain up tile $j$; cả hai ghi cùng phần tử của vùng product.](figures/build/ffn_flow.svg)

Phần tử của làn $m$ xác định như ở [mục 6.11.2](#6112-phần-tử-đọc-và-ghi), gồm
token $t$ và kênh $k$, với $k = 0 \ldots 1.535$ là kênh ra của gate và up,
cũng là kênh vào của down. Làn có bit `drn_mask` bằng 0 không tra bảng, không
đọc và không ghi.

### 6.13.1. Phép tính

**DR-06-80** Với phần tử của làn $m$ (numerical contract):

$$
\sigma = Y_\ell[q_g + 2.048], \qquad
P = \sigma\, q_u, \qquad
y = \mathrm{sat}_{S12}\big(\mathrm{rshift\_RNE}(P\, M_k,\ s_k)\big)
$$

- $q_g$, $q_u$ là mã S12 của gate và up ở làn $m$, sau bão hòa.
- $Y_\ell$ là bảng SiLU 4.096 mã S12 của layer $\ell$. Chỉ số $q_g + 2.048$ là
  $q_g$ đảo bit 11, không cần bộ cộng.
- $\sigma$ là mã SiLU, được tính khi drain gate và đọc lại từ vùng product khi drain up.
- **DR-06-81** $(M_k, s_k)$ là **hệ số tích** của kênh $k$, thuộc lớp đổi scale, đã gộp
  smoothing của down. Vì $s_k \ge 20$, phép requant chỉ dịch phải.
- Mở rộng dấu $\sigma$ và $q_u$ trước khi nhân. Giữ đủ $P M_k$ tới lần làm tròn
  duy nhất, rồi bão hòa về S12.

| Đại lượng | Độ rộng | Miền hoặc cận |
|------------|---------------|----------------|
| $q_g$, $q_u$, $\sigma$ | Signed 12 bit | S12 |
| Chỉ số bảng $q_g + 2.048$ | Unsigned 12 bit | $0 \ldots 4.095$ |
| $P$ | Signed 24 bit | $[-2.048 \cdot 2.047,\ 2.048^2]$ |
| $M_k$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_k$ | Unsigned 3 bit sau khi trừ 20 | $20 \ldots 27$ |
| $P M_k$ | Signed 39 bit | $\lvert P M_k \rvert \le 2^{22} (2^{16} - 1) < 2^{38}$ |
| $\mathrm{rshift\_RNE}(P M_k, s_k)$ | S19 | Trị tuyệt đối không quá 262.140 |
| $y$ | Signed 12 bit | S12 |

: Độ rộng ở một làn của khối FFN. Khoảng $s_k$ đo trên cả 30 layer của bộ tham
số nguồn, ngày 2026-12-14.

Ví dụ ở layer 0, kênh 0: $q_g = 100$ cho $\sigma = Y_0[2.148] = 122$. Với
$q_u = -300$, $P = -36.600$. Hệ số tích của kênh 0 là $(43.977, 24)$, nên
$P M_k = -1.609.558.200$, chia $2^{24}$ được $-95{,}94$, và $y = -96$.

Khối FFN có hai làn tính. Mỗi làn có hai bộ nhân nối tiếp, lần lượt tính
$\sigma q_u$ và $P M_k$, rồi làm tròn và bão hòa về S12. Mỗi tích vừa một
DSP48E2. Tích phải được giữ đủ độ rộng trước khi thu hẹp. Khi so với golden,
tích S39 được mở rộng dấu lên S40.

### 6.13.2. Nhận entry, đọc và ghi

- **DR-06-82** **Nhận entry.** Ở cả gate và up, hai lần nhận entry drain liên tiếp phải cách nhau ít
  nhất 6 chu kỳ. Nhịp nhận 1/6 này cao hơn nhịp tối thiểu 1/9.
- **Entry đầu của up.** Điều kiện này áp dụng cho entry drain đầu tiên của up tile $j$
  (chế độ chung: khối token 0, $c = 0$) hoặc của vòng up $p$ (chế độ tách:
  $c = 0$). Tầng lấy entry chỉ được lấy entry này khi mọi entry ra trước đó đã được
  ghi vào đích, tức là $n_{giu}=n_{ra}=0$. Điều kiện được kiểm tra trước khi giữ
  chỗ cho chính entry này, và được phép dùng trạng thái rỗng đã chốt ở chu kỳ
  trước.
- **DR-06-83** **Phát làn.** Gọi $v$ là cạnh khối FFN nhận mã bão hòa. Tầng `sat` giữ mã,
  tag, cột và mask của entry trong 6 chu kỳ, nên khối đọc thẳng từ `sat`. Chín làn
  được xử lý trong 5 đợt: ở đợt $i=0\ldots4$, khối xử lý làn $2i$ và $2i+1$, bỏ
  qua làn có chỉ số vượt 8 và mọi làn bị che. Làn bị che vẫn chiếm chỗ trong đợt
  của nó; không dồn các làn còn lại lên. Hệ số tích của up tới trước `sat` của
  entry và chờ trong một hàng đợi theo đúng thứ tự entry.
- **DR-06-84** **Gate.** Tại cạnh $v+i$, khối chốt hai địa chỉ của đợt $i$, rồi tra
  nửa $\ell\bmod2$ của bảng SiLU (nửa này đã sẵn sàng) và nhận $\sigma$ sau
  `SILU_LAT` = 1 chu kỳ.
- **DR-06-85** **Up.** Tại cạnh $v$, khối phát một lần đọc cổng B cho mọi làn hợp lệ. Mã
  $q_u$ được làm trễ để khớp với dữ liệu trả về. Tại cạnh $v+$ `B_LAT`
  $+i$, hai làn tính nhận toán hạng của đợt $i$. Mỗi làn tính trả $y$ sau
  `MUL_LAT` = 8 chu kỳ.
- **DR-06-86** **Gom.** Kết quả của năm đợt được ghép vào một thanh ghi 9 mã, rồi cả
  vector, mở rộng dấu thành S16, rời khối tại cạnh $v+$ `FFN_LAT` =
  $v+$ `B_LAT` $+13 = v+25$. Bộ chọn đích ghi $\sigma$ khi drain gate và ghi đè
  bằng $y$ khi drain up. Hai entry cách nhau ít nhất 6 chu kỳ, nên entry trước đã
  rời khối trước khi entry sau ghi vào thanh ghi ghép.

Mỗi phần tử của vùng product được ghi một lần khi drain gate, rồi đọc một lần và
ghi một lần khi drain up. Trong phép up, lần đọc của một entry không trùng phần tử
với lần ghi của entry khác.

**DR-06-87** Down đọc vùng product qua cổng A. Phép down chỉ bắt đầu khi entry ra cuối của
phép up đã được ghi.

### 6.13.3. Bảng SiLU

**DR-06-88** Bảng SiLU có hai nửa. Nửa $h$ giữ bảng $Y_\ell$ của layer có $\ell \bmod 2 = h$.

- Mỗi nửa gồm một BRAM36 $4.096\times9$ giữ bit [8:0] của mã và một BRAM18
  $4.096\times4$ giữ bit [11:9] ở ba bit thấp; bit dư được ghi 0. Cả hai khối
  dùng dạng TDP. Ở mỗi cổng, hai khối dùng chung địa chỉ $q_g+2.048$, tín hiệu
  cho phép và độ trễ đọc. Khi nửa ở trạng thái `READY`, hai cổng của nó đọc được
  hai mã mỗi chu kỳ.
- **Ghi.** DMA nạp 2.048 word cuối của khối hệ số layer $\ell$ vào nửa
  $\ell \bmod 2$, một word mỗi chu kỳ. Word $n$ chứa $Y_\ell[2n]$ ở bit [11:0] và
  $Y_\ell[2n + 1]$ ở bit [27:16]; hai cổng của nửa đó ghi hai mã trong cùng
  chu kỳ. Bit [15:12] và [31:28] là bit mở rộng dấu, không lưu.
- **DR-06-89** Chỉ được ghi vào nửa đang `LOADING` cho đúng layer. Không được đọc nửa đang
  nạp. Reset hoặc hủy lượt làm mất hiệu lực cả hai nửa.

## 6.14. Khối ghi embedding

Khối ghi embedding nằm ngoài đường drain. Ở đầu mỗi lượt, với mỗi token vào,
khối lấy hàng tương ứng của bộ mã W, đổi sang mã S8 của đầu ra embedding, ghi
vào vùng residual và tính tổng bình phương cho RMSNorm trước attention của layer
0.

![Khối ghi embedding và khối argmax. Nét đứt là đường chỉ dùng khi lệnh yêu cầu logits.](figures/build/emb_argmax.svg)

### 6.14.1. Phép tính

**DR-06-90** Với token $t$ của lượt có ID $v$ và kênh $k = 0 \ldots 575$ (numerical contract):

$$
x_{t,k} = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(qW[v, k]\, M_v,\ s_v)\big), \qquad
Q_t = \sum_{k} x_{t,k}^2
$$

- $qW[v, k]$ là mã W8 của bộ mã dùng chung, đọc từ bản ghi embedding của hàng
  $v$.
- $(M_v, s_v)$ là word hệ số ở byte 576–579 của bản ghi, thuộc lớp đổi scale. Vì
  $s_v \ge 15$, phép requant chỉ dịch phải.
- $Q_t$ là tổng bình phương của token $t$ cho
  [bảng tổng bình phương](#6113-bảng-tổng-bình-phương).

| Đại lượng | Độ rộng | Miền hoặc cận |
|----------|---------------|--------------|
| $qW[v, k]$ | Signed 8 bit | S8 |
| $M_v$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_v$ | Unsigned 2 bit sau khi trừ 15 | $15 \ldots 18$ |
| $qW[v, k]\, M_v$ | Signed 24 bit | $\lvert \cdot \rvert \le 128 \cdot 65.535 < 2^{23}$ |
| $\mathrm{rshift\_RNE}(\cdot, s_v)$ | S9 | $[-256,254]$ |
| $x_{t,k}$ | Signed 8 bit | S8 |
| $x_{t,k}^2$ | Unsigned 15 bit | $\le 2^{14}$ |
| $Q_t$ | Unsigned 24 bit | $\le 576 \cdot 2^{14} < 2^{24}$ |

: Độ rộng ở khối ghi embedding. Khoảng $s_v$ đo trên 49.152 hàng của bộ tham
số nguồn, ngày 2026-12-14.

Ví dụ, hàng $v = 1.000$ có $(M_v, s_v) = (42.820, 17)$. Ở $k = 0$,
$qW = -38$ cho $-1.627.160 / 2^{17} = -12{,}41$, nên $x = -12$. Ở $k = 2$,
$qW = 11$ cho $3{,}59$, nên $x = 4$.

Khối có một làn: một instance requant, một instance bão hòa S8 và một bộ bình phương.

### 6.14.2. Bộ đệm bản ghi

**DR-06-91** **Bộ đệm bản ghi** có hai slot. Mỗi slot nhận một bản ghi 640 byte,
giữ mã và hệ số của một token. Token $t$ dùng slot $t \bmod 2$.

- Với mỗi token đã qua kiểm tra ID, theo thứ tự token, DMA đọc bản ghi của hàng
  $v$ vào slot $t\bmod2$. DMA giữ chỗ slot trống một lần khi nhận ID. Nếu bản ghi
  cắt qua ranh giới 4 KiB, đoạn thứ hai dùng tiếp slot này. Các word nội bộ được
  ghi theo thứ tự liên tục từ 0 tới 9.
- Slot nhận tối đa một word nội bộ 512 bit mỗi chu kỳ. Slot đủ sau 10 word, tương
  ứng $640 / ($`MEM_DW`$/8)$ beat trên cổng ngoài.
- Slot trống lại sau khi khối đã đọc byte 575.
- Mỗi slot lưu 576 byte mã và 32 bit hệ số, lấy từ bit [31:0] của word 9. Các byte
  đệm bị bỏ. Sau reset hoặc `kill`, cả hai slot trống.

### 6.14.3. Ghi và tổng bình phương

**DR-06-92** Từ cạnh sau khi word 9 của bản ghi được ghi, khối có thể phát các byte
$k=0\ldots575$ vào pipeline, mỗi chu kỳ một byte. Hệ số được chốt riêng cho từng
slot khi ghi word 9 và đi cùng byte qua pipeline. Nếu FIFO ra còn chỗ và slot kế
đã đầy, khối phát byte 0 của token kế ngay sau byte 575 của token trước.

- **DR-06-93** **Ghi.** Mỗi chu kỳ, khối gửi một phần tử $x_{t,k}$, mở rộng dấu thành 16 bit,
  kèm $(t, k)$ tới đường ghi của bộ đệm activation, vào vùng residual. Đường ghi
  đưa phần tử tới bank $b(t,k)$
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)).
- **FIFO ra.** Phần tử đi qua instance requant và instance bão hòa, vào FIFO ra gồm
  `EMB_FIFO_DEPTH` phần tử, rồi tới đường ghi bằng handshake valid/ready. Khối chỉ
  đọc byte kế tiếp khi số phần tử trong FIFO cộng số phần tử đang trong pipeline
  nhỏ hơn `EMB_FIFO_DEPTH`.
- **DR-06-94** **Tổng bình phương.** Tổng được cập nhật một lần cho mỗi phần tử ở đầu ra
  của instance bão hòa, trước FIFO ra, nên không bị cộng lại trong lúc FIFO chờ
  ghi. Với $k=0$, khối đặt $Q=x^2$; với các kênh còn lại, khối đặt
  $Q=Q_{\mathrm{old}}+x^2$. Tại $k=575$, khối gửi **giá trị mới** của $Q$, thêm bit
  0 ở đầu thành U32, qua kênh `total` tới ô của token $t$.
- **DR-06-95** **Xong.** Khối theo dõi riêng hai sự kiện: phần tử cuối của token $T - 1$ đã
  được ghi vào bộ đệm activation, và $Q_{T-1}$ đã vào bảng tổng bình phương. Khi
  có đủ cả hai, khối báo xong cho bộ điều phối và khối RMSNorm được phép chạy.

Trong lúc khối ghi embedding chạy, đường drain không ghi bộ đệm activation và khối
RMSNorm không chạy. Bộ chọn trước đường ghi lấy phần tử của khối ghi embedding.

Khối xử lý một phần tử mỗi chu kỳ khi bản ghi có sẵn và đường ghi nhận, tức 576
chu kỳ mỗi token: 294.912 chu kỳ khi $T = 512$, cộng độ trễ pipeline.

## 6.15. Argmax và logits

**DR-06-96** Khối argmax là khối chuyên dụng cho LM head. Mỗi entry drain của vòng $p$, cột $c$ có
logit S8 ở làn 0, 3, 6, sau requant về scale logits chung và bão hòa. Làn
$3g$ là logit của token $v_g = 192p + 64g + c$, $g = 0, 1, 2$.

### 6.15.1. Chọn token

**DR-06-97** Khối giữ hai thanh ghi: logit tốt nhất $b$ (S8) và ID $u$ (unsigned 16 bit).

- Với mỗi entry drain, khối xét lần lượt ba ứng viên $(z_g, v_g)$, $g = 0, 1, 2$,
  trong đó $z_g$ là logit của token $v_g$. Ứng viên thay $(b, u)$ khi $z_g > b$,
  hoặc khi $z_g = b$ và $v_g < u$ (numerical contract: khi bằng nhau thì chọn ID
  nhỏ nhất).
- Ở entry đầu của LM head ($p = 0$, $c = 0$), ứng viên $g = 0$ luôn thay $(b, u)$.
- **DR-06-98** Sau entry cuối ($p = n_V/192 - 1$, $c = 63$), khối giữ ID $u$ vừa cập nhật,
  báo xong và giữ ID tới khi token được nhận hoặc lượt bị hủy.

Các entry drain không đi theo ID tăng dần: entry $(p, c)$ mang ID $192p + c$,
$192p + c + 64$, $192p + c + 128$. Vì vậy, khi hai logit bằng nhau phải so cả
ID. Ví dụ, entry $(0, 10)$ có logit 50 ở ID 74 và logit nhỏ hơn ở hai ID kia, nên
$(b, u) = (50, 74)$. Entry kế $(0, 11)$ có logit 50 ở ID 11, nên $u$ đổi thành 11.

Khối nhận một entry drain mỗi chu kỳ, có độ trễ cố định và không tạo entry ra.

### 6.15.2. Ghi logits

**DR-06-99** Khi lệnh có `cmd_logits_en` = 1, khối argmax còn gom logits vào **bộ đệm
logits** để DMA ghi ra [vùng ghi
logits](03-du-lieu-bo-nho.md#316-vùng-ghi-logits).

- Bộ đệm logits có 2 slot, mỗi slot 192 byte. Vòng $p$ dùng slot $p \bmod 2$.
- Với entry drain $(p, c)$, khối ghi logit của làn $3g$ vào byte $64g + c$ của slot,
  $g = 0, 1, 2$. Byte $n$ của slot là logit của token $192p + n$.
- Sau entry $c = 63$ của vòng $p$, slot đầy và DMA ghi slot ra DDR. Slot trống
  lại khi cổng bộ nhớ đã nhận beat dữ liệu cuối của slot.
- Tầng lấy entry chỉ lấy entry cột 0 của vòng $p$ khi slot $p\bmod2$ trống.
- **DR-06-100** Mỗi slot có ba nhóm 64 byte. Mỗi entry đưa tới một byte cho mỗi nhóm tại
  vị trí $c$. Mỗi nhóm gom 8 cột liền nhau thành một mẩu 8 byte rồi ghi vào LUTRAM;
  nhóm $g$ được làm trễ $g$ chu kỳ, nên các mẩu dùng chung một cổng ghi. Slot được
  báo đầy ở chu kỳ ghi mẩu cuối của cột 63. DMA phải đọc được đủ 64 byte của một
  nhóm trong một chu kỳ, kể cả khi argmax đang ghi slot kia. Sau reset, cả hai slot
  trống.

**DR-06-101** Khi `cmd_logits_en` = 0, khối không ghi bộ đệm logits và không chờ slot trống.
