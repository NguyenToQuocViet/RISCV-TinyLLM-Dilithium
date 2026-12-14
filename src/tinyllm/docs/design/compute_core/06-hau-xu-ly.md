---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 6. Khối hậu xử lý và phi tuyến

## 6.1. Cấu trúc

Mọi phép dùng chung đường hậu xử lý 9 làn. Làn $m$ nhận tổng của hàng $m$.
Mỗi chu kỳ, khối lấy tối đa một [mục xả](04-matmul-os-g.md#473-nội-dung-một-mục-xả)
từ FIFO xả.

![Đường hậu xử lý. Nét cam chỉ mục xả, xanh ngọc chỉ hệ số, nét đứt xám chỉ điều khiển. Các khối viền đứt được đặc tả riêng.](figures/build/pp_path.svg)

| Tầng | Việc | Đặc tả ở |
|---|--------|--|
| Lấy mục | Lấy một mục xả khỏi FIFO xả khi đủ điều kiện; tính địa chỉ hệ số từ nhãn và cột của mục | 6.4 |
| Đọc hệ số | Đọc 1, 3 hoặc 9 từ hệ số, hoặc lấy thanh ghi hệ số theo head; với PV lấy thêm hệ số chuẩn hóa $(R, k)$; chọn hệ số cho từng làn | 6.3 |
| Nhân–dịch, bão hòa | 9 làn nhân–dịch; với PV, chuẩn hóa hàng trước; bão hòa về S8, S12 hoặc S16 theo phép | 6.2 |
| Khối theo phép | Hàm phi tuyến của phép đang xả. Phép không có khối theo phép thì đi thẳng | 6.7 |
| Bộ đệm ra | FIFO `PP_OUT_DEPTH` mục, giữ mục đã tính xong tới khi đích nhận | 6.4 |
| Chọn đích | Tính địa chỉ đích từ nhãn và cột; ghi vào đích | 6.5 |

: Các tầng của đường hậu xử lý.

Từ đọc hệ số đến hết khối theo phép, pipeline
[không dừng](02-so-hoc.md#234-hiện-thực-các-phép-tính-nền). $D_{PP}$ là
số chu kỳ từ khi lấy mục xả đến khi mục tương ứng vào bộ đệm ra
hoặc trả chỗ nếu không tạo mục ra. Độ trễ cố định theo từng đường.

Ngoài đường xả, khối hậu xử lý còn có khối tạo E và bộ chia của softmax
(mục 6.10), khối RMSNorm (mục 6.12) và khối ghi embedding (mục 6.14).

Cổng, nhãn và máy trạng thái của tầng lấy mục theo
[mục 9.5–9.7](09-giao-dien-noi-bo.md#95-nhãn-và-fifo-xả).

## 6.2. Nhân–dịch khi xả

### 6.2.1. Phép tính

Tổng signed 32 bit $a_m$ có scale của tích hai toán hạng. Với hệ số
$(M_m, s_m)$ của làn $m$ ở mục 6.3, mã đầu ra là

$$
y_m = \mathrm{sat}_F\big(\mathrm{requant}(a_m;\ M_m, s_m)\big)
$$

Trừ PV, mỗi kết quả chỉ [nhân–dịch có làm tròn](02-so-hoc.md#233-nhândịch)
rồi [bão hòa](02-so-hoc.md#232-bão-hòa) một lần (numerical contract). PV
chuẩn hóa hàng trước bước nhân–dịch, nên làm tròn hai lần (mục 6.2.4).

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

: Nhân–dịch khi xả theo phép. Khoảng $s$ đo trên cả 30 layer của bộ tham số ở
[mục 2.1](02-so-hoc.md#21-phiên-bản-số-học), ngày 2026-12-10. Mọi $M$ ở bảng này
thuộc lớp đổi scale, unsigned 16 bit.

Mở rộng dấu $y_m$ thành 16 bit trước khi sang tầng sau, với mọi $F$.
Ví dụ với Q, $1.000.000 \cdot 40.000 / 2^{27} \approx 298{,}02$.
Làm tròn được 298, bão hòa S8 được 127.
Với QK, $-5.000 \cdot 50.000 / 2^{21} \approx -119{,}21$.
Làm tròn được $-119$, vẫn trong miền S8.

### 6.2.2. Độ rộng

| Tín hiệu | Độ rộng | Cận hoặc trường dữ liệu |
|---|---|---|
| Tổng vào $a_m$ | Signed 30 bit, lấy 30 bit thấp của kết quả 32 bit | Với làn hợp lệ, bit 31 và 30 đều bằng bit 29 theo [cận cộng dồn](02-so-hoc.md#24-cộng-dồn) |
| $M_m$ | Unsigned 16 bit | Lớp đổi scale |
| Số dịch $s'_m = s_m - 18$ | Unsigned 4 bit | `S_MIN` = 18, `S_MAX` = 33 |
| Tích $a_m M_m$ | Signed 46 bit | $\lvert a_m \rvert < 2^{29}$, $M_m < 2^{16}$ |
| Tổng trước khi dịch phải | Signed 47 bit | $\max(46, s_m) + 1$ theo [mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne) |
| Sau $\mathrm{rshift\_RNE}$ | Signed 29 bit | $46 - 18 + 1$ ([mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne)) |
| $y_m$ | Signed 16 bit | S16 là định dạng rộng nhất |

: Độ rộng ở một làn nhân–dịch.

- Công cụ đóng gói phải từ chối hệ số dùng khi xả có $s$ ngoài 18…33 hoặc $M$
  ngoài lớp đổi scale ([mục 2.5](02-so-hoc.md#25-cận-và-tràn-số)).
- Độ trễ của mỗi bản là tham số `LAT` của phép tính nền.

### 6.2.3. Số bản

[Mỗi làn có một bản nhân–dịch và một bản bão hòa](02-so-hoc.md#263-bản-phép-tính-nền).
Bản nhân–dịch của làn có hai bộ nhân, dùng cho mọi phép (mục 6.2.4).
Cả đường nhận được một mục xả mỗi chu kỳ, kể cả khi QK xả liên tục.

### 6.2.4. Chuẩn hóa hàng của PV

Với PV, tổng $A_m$ của làn $m$ là tổng của giá trị mũ $E$ nhân V qua mọi key
của token ([mục 4.8.3](04-matmul-os-g.md#483-pv)), chưa chia cho tổng $S$ của
$E$. Làn chuẩn hóa $A_m$ bằng hệ số $(R_m, k_m)$ của head $m$, token của mục
xả (mục 6.10.3), rồi nhân–dịch bằng hệ số context $(M_m, s_m)$ ở mục 6.3.1
(numerical contract):

$$
U_m = \mathrm{rshift\_RNE}(A_m R_m,\ k_m), \qquad
y_m = \mathrm{sat}_{S12}\big(\mathrm{rshift\_RNE}(U_m M_m,\ s_m)\big)
$$

$U_m$ xấp xỉ $4095 A_m / S$, tức tổng PV theo xác suất 12 bit, nên hệ số
context giữ dạng của các phép khác. Không bão hòa $U_m$.

| Tín hiệu | Độ rộng | Cận |
|---|---|---|
| $A_m$ | Signed 25 bit, bit [24:0] của tổng vào | $-128 S \le A_m \le 127 S$, $\lvert A_m \rvert \le 16.711.680$; bit [29:25] bằng bit 24 |
| $R_m$ | Unsigned 17 bit | $65.521 \ldots 131.040$ |
| $k_m$ | Unsigned 5 bit | $12 \ldots 21$ |
| $A_m R_m$ | Signed 41 bit | $\lvert A_m R_m \rvert \le 1.099.251.518.720 < 2^{40}$ |
| $U_m$ | Signed 20 bit | $\lvert U_m \rvert \le 524.164$ |
| $U_m M_m$ | Signed 36 bit | $\lvert U_m M_m \rvert \le 34.350.563.576 < 2^{35}$ |

: Độ rộng khi chuẩn hóa PV. Cận của $A_m R_m$ và $U_m$ tính bằng số nguyên chính
xác trên mọi $S$ từ 255 tới 130.560 với $\lvert A_m \rvert = 128 S$; cận của
$U_m M_m$ dùng $M_m \le 65.534$ của bảng context. Ngày 2026-12-13.

**Hai bộ nhân của làn.** Mỗi làn có hai bộ nhân $N_A$ và $N_B$. Mỗi bộ nhân một
tích có dấu không quá $27 \times 18$ bit, vừa một DSP48E2.

| Bộ nhân | Phép thường | PV |
|---|---|---|
| $N_A$ | $a_{lo} M$, với $a_{lo} = a[16{:}0]$ (U17), $M$ (U16) | $A R$: $A$ (S25), $R$ (U17) |
| $N_B$ | $a_{hi} M$, với $a_{hi} = a[29{:}17]$ (S13), $M$ (U16) | $U M$: $U$ (S20), $M$ (U16) |

: Toán hạng của hai bộ nhân trong một làn.

- Phép thường ghép $a M = 2^{17} a_{hi} M + a_{lo} M$ (signed 46 bit), rồi dịch
  và bão hòa theo mục 6.2.1.
- PV nối tiếp hai bộ nhân: $N_B$ nhận $U$ sau bước $\mathrm{rshift\_RNE}$ theo $k$.
- Từ lúc vào làn tới đầu ra bão hòa mất `PP_LANE_LAT` chu kỳ, như nhau ở mọi
  phép. Ở phép thường, $a_{hi}$ được trễ để khớp với lịch của PV.

![Một làn nhân–dịch. Nét đứt cam là đường chỉ PV dùng.](figures/build/sm_pv_lane.svg)

Ví dụ: ở layer 0, head 0, một hàng có ba key với $E = 255, 236, 219$, nên
$S = 710$, $k = 9 + 5 = 14$ và $R = \mathrm{RNE}(4095 \cdot 2^{14} / 710) = 94.496$.
V ở chiều 0 là $10, -5, 21$, nên $A = 5.969$ và
$U = \mathrm{RNE}(5.969 \cdot 94.496 / 2^{14}) = 34.427$. Hệ số context của
head 0, chiều 0 là $(34.662, 23)$, nên $y = \mathrm{RNE}(34.427 \cdot 34.662 / 2^{23}) = 142$.

## 6.3. Cấp hệ số

### 6.3.1. Hệ số của từng làn

Gọi $c$ là cột của mục xả (`drn_col`) và $g = \lfloor m/3 \rfloor$ là nhóm của
làn $m$.

| Phép | Hệ số của làn $m$ | Nguồn | Số từ đọc mỗi mục xả |
|----|-----|-----|---|
| Linear, chế độ chung, tile $j$ | Kênh ra $64j + c$, như nhau ở mọi làn | Bảng của Linear đó, trong bộ đệm hệ số layer | 1 |
| Linear, chế độ tách, vòng $p$ | Kênh ra $64(3p + g) + c$ | Như trên | 3, ở 3 bank khác nhau |
| up, thêm cho khối FFN | Hệ số tích của kênh ra của làn (mục 6.13) | Bảng hệ số tích, trong bộ đệm hệ số layer | Thêm 1 (chế độ chung) hoặc 3 (chế độ tách), ở bank khác các từ hệ số của up |
| LM head, vòng $p$ | Hàng $192p + 64g + c$ | Bộ đệm hệ số LM head | 3, ở 3 bank khác nhau |
| QK | Head $m$ | Thanh ghi hệ số theo head $m$ (mục 6.3.2) | 0 |
| PV | Head $m$, chiều $c$: từ $64m + c$ của bảng context; cùng $(R_m, k_m)$ của token | Bộ đệm hệ số layer, bank $m$; thanh ghi chuẩn hóa (mục 6.10.3) | 9 |

: Nguồn hệ số theo [cách chia bank](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số).
Mỗi tile 64 kênh chiếm một đoạn 64 từ. Các đoạn liên tiếp nằm ở các bank liên tiếp.

Với Q và K, bảng hệ số đầu ra đã được hoán vị cùng hàng W
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)). Làn vẫn đọc từ $64j + c$ như các
Linear khác. Hệ số sau RoPE do khối RoPE lấy từ thanh ghi hệ số theo head
(mục 6.9.4).

Ví dụ:

- PV, cột $c = 5$, làn 4: từ $5.184 + 64 \cdot 4 + 5 = 5.445$ của khối hệ số
  layer, thuộc đoạn $\lfloor 5.445/64 \rfloor = 85$, bank $85 \bmod 9 = 4$.
- gate ở chế độ tách, vòng $p = 2$ (tile 6, 7, 8): bảng gate bắt đầu ở đoạn
  $1.536/64 = 24$, nên 3 tile nằm ở đoạn 30, 31, 32, tức bank 3, 4, 5.
- up ở vòng $p$: bảng up bắt đầu ở đoạn 48, bảng hệ số tích ở đoạn 115. Ba từ
  của up nằm ở bank $(3p + 3 + g) \bmod 9$, ba từ hệ số tích ở bank
  $(3p + 7 + g) \bmod 9$, $g = 0, 1, 2$; sáu bank khác nhau. Ở chế độ chung,
  tile $j$ dùng bank $(j + 3) \bmod 9$ và $(j + 7) \bmod 9$.

**Tách trường.** $M_m$ là bit [15:0] của từ hệ số, $s_m$ là bit [31:25]
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)); $s'_m$ là 4 bit thấp của
$s_m - 18$. Bit [24:16] của mọi hệ số dùng khi xả bằng 0, do công cụ đóng gói
bảo đảm.

### 6.3.2. Thanh ghi hệ số theo head và bảng mũ

Bảng hệ số theo head của layer có 21 từ, cùng nằm ở đoạn 90, tức bank 0. Bốn
hệ số căn nhánh residual nằm ở từ 7.298…7.301, đoạn 114, tức bank 6
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)). Khối giữ 25 từ này trong 25 thanh
ghi 32 bit.

| Thanh ghi | Hệ số | Dùng ở |
|---|---|---|
| 0…8 | Điểm QK của query head 0…8 | Nhân–dịch khi xả QK |
| 9…17 | Q sau RoPE của query head 0…8 | Khối RoPE (mục 6.9.4) |
| 18…20 | K sau RoPE của KV head 0…2 | Khối RoPE (mục 6.9.4) |
| 21, 22 | Nhánh trái, nhánh phải của phép cộng sau attention | Khối residual khi xả O (mục 6.11) |
| 23, 24 | Nhánh trái, nhánh phải của phép cộng sau FFN | Khối residual khi xả down (mục 6.11) |

: Thanh ghi hệ số theo head.

Cùng lúc, khối chép 288 từ bảng mũ của layer vào bộ nhớ bảng mũ của khối tạo
E (mục 6.10.2). Thanh ghi và bảng mũ dùng chung một số layer. Sau reset, số
layer không hợp lệ.

Sau RMSNorm trước attention, bộ điều phối khởi động chép hệ số song
song với phép Q đầu layer, hoặc K ở layer cuối khi prefill.

1. Chỉ nhận lệnh chép khi nửa $\ell\bmod2$ đã sẵn sàng, RMSNorm đã
   trả cổng đọc và đường xả cùng khối tạo E đã hết việc của layer trước.
   Khi nhận, xóa hiệu lực số layer cũ.
2. Trong 313 chu kỳ liên tiếp đọc mỗi chu kỳ một từ, lần lượt từ
   $5.760+n$ vào thanh ghi $n$ ($n=0\ldots20$), từ $7.298+n$ vào
   thanh ghi $21+n$ ($n=0\ldots3$), rồi từ $5.824+n$ vào bộ nhớ bảng mũ
   ($n=0\ldots287$).
3. Khi ghi xong từ cuối, đặt số layer bằng $\ell$ và cho phép lấy mục
   xả của layer này. Không chép lại trong cùng layer. Hủy lượt hoặc
   nạp lại model làm mất hiệu lực số layer.

Chặn lấy mục xả decoder khi số layer chưa hợp lệ hoặc khác nhãn,
kể cả khi lệnh chép chưa được nhận. LM head không dùng điều kiện này.

### 6.3.3. Hệ số chưa sẵn sàng

- **Bộ đệm hệ số layer:** layer $\ell$ dùng nửa $\ell \bmod 2$. Mục xả của
  layer $\ell$ chỉ được lấy khi nửa đó đã chứa khối hệ số của layer $\ell$.
  Nửa được coi là đã chứa khối hệ số khi DMA đã ghi xong cả 11 yêu cầu của khối,
  gồm cả nửa $\ell \bmod 2$ của bảng SiLU (mục 6.13.3).
- **Bộ đệm hệ số LM head:** mục xả của vòng $p$ chỉ được lấy khi các từ hệ số
  của vòng đó đã được ghi, theo quy tắc ở mục 3.2.5.
- **Hệ số chuẩn hóa:** mục xả PV của token $t$ chỉ được lấy khi thanh ghi chuẩn
  hóa đang giữ $(R, k)$ hợp lệ của token $t$ (mục 6.10.3).

Trạng thái sẵn sàng của một nửa và thời điểm nửa đó được ghi đè theo
[mục 5.5](05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0).

## 6.4. Lấy mục và giữ chỗ

**Bộ đệm ra** là FIFO `PP_OUT_DEPTH` mục. Mỗi mục ra chứa 9 mã 16 bit cùng
`drn_mask`, `drn_col` và `drn_tag` của mục xả. Tầng lấy mục giữ bộ đếm
$n_{giu}$, là số mục xả đã lấy mà mục ra của chúng chưa vào bộ đệm ra. Gọi
$n_{ra}$ là số mục đang nằm trong bộ đệm ra.

Tầng lấy mục lấy một mục xả ở chu kỳ thỏa đủ các điều kiện sau:

1. FIFO xả có mục (`valid = 1`).
2. $n_{ra} + n_{giu} <$ `PP_OUT_DEPTH`.
3. Hệ số của mục đã sẵn sàng (mục 6.3.3).
4. Đã dành được lượt nhận tại thời điểm mã bão hòa đến khối theo phép
   theo [mục 9.6.1](09-giao-dien-noi-bo.md#961-máy-trạng-thái).
5. Với decoder, số layer của thanh ghi hệ số và bảng mũ khớp nhãn (mục 6.3.2).
6. Nếu mục thuộc một phép khác phép của mục lấy ngay trước và phép mới có
   $D_{PP}$ nhỏ hơn, thì $n_{giu} = 0$.

Khi lấy một mục xả, $n_{giu}$ tăng 1. Khi một mục ra vào bộ đệm ra, $n_{giu}$
giảm 1. Một mục xả không tạo mục ra thì trả chỗ giữ ở chu kỳ nó rời pipeline:
mục xả cột chẵn của Q và K khi vào thanh ghi chờ của khối RoPE (mục 6.9.5), mục
xả QK khi rời khối QK (mục 6.10.1), mục xả LM head khi rời khối argmax
(mục 6.15). Sau reset, $n_{giu} = 0$ và bộ đệm ra rỗng.

Điều kiện 6 giữ thứ tự mục ra khi phép sau đi qua ít tầng hơn, ví dụ khi
chuyển từ K (qua khối RoPE) sang V (đi thẳng tới đích).

**Thông lượng.** Tính cả thời gian chờ dùng lại chỗ vừa trả và lần
ghi đích theo [mục 9.6.2](09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ).

Ví dụ đường PV đang chạy đều, $D_{PP}=12$, $n_{giu}=12$ và
$n_{ra}=1$. Nếu đích dừng 50 chu kỳ, tầng lấy thêm 19 mục trước khi
$n_{ra}+n_{giu}$ chạm 32. Các mục đã phát tiếp tục vào bộ đệm ra. FIFO xả giữ các mục
mới của mảng. Nếu FIFO xả không còn 64 chỗ trống chưa giữ khi mảng định bắt đầu
tile kế, mảng dừng ở đầu tile đó
([mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)).

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|
| `PP_OUT_DEPTH` | Số mục của bộ đệm ra | 32 | Thỏa cả hai cận mục 9.6.2 |
| `PP_LANE_LAT` | Số chu kỳ từ lúc vào làn nhân–dịch tới đầu ra bão hòa, như nhau ở mọi phép (mục 6.2.4) | Chọn khi viết RTL | Theo mục 9.6.2 |
| `ROPE_LAT` | Số chu kỳ từ lúc khối RoPE nhận mục lẻ tới khi mục ra rời khối (mục 6.9.5) | Chọn khi viết RTL | Không quá 64 |
| `RES_LAT` | Số chu kỳ từ lúc khối residual nhận mục tới khi mục ra rời khối (mục 6.11.2) | Chọn khi viết RTL | Không quá 64 |
| `FFN_LAT` | Số chu kỳ từ lúc khối FFN nhận mục tới khi mục ra rời khối, như nhau ở gate và up (mục 6.13.2) | Chọn khi viết RTL | Không quá 64 |
| `EMB_FIFO_DEPTH` | Số phần tử của FIFO ra của khối ghi embedding (mục 6.14.3) | Chọn khi viết RTL | Ít nhất `EMB_LAT` cộng 2 |
| `EG_FIFO_DEPTH` | Số phần tử của FIFO E (mục 6.10.2) | 32 | Ít nhất `EG_LAT` cộng 2 |
| `DIV_LAT` | Độ trễ của bộ chia (mục 6.10.3) | Chọn khi viết RTL | — |

: Tham số lúc tổng hợp của khối hậu xử lý.

## 6.5. Ghi đích

Bộ đệm ra đưa mục ra theo đúng thứ tự vào, với bắt tay valid/ready tới đích của
mục. Bộ chọn đích tính phần tử của từng làn từ nhãn và cột, theo ý nghĩa của kết
quả xả ([mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả)).

| Phép | Đích | Phần tử của làn $m$ | Làn được ghi |
|---|---|---|---|
| Q | Bộ đệm activation, vùng Q | Token và head của làn (mục 6.9.4), chiều vật lý $c - 1$ và $c$ | Làn có bit `drn_mask` bằng 1 |
| K | Bộ gom KV của KV head của làn (mục 6.9.4) | Token của làn, chiều vật lý $c - 1$ và $c$ | Làn có bit `drn_mask` bằng 1 |
| V, chế độ chung, tile $j$, khối token $i$ | Bộ gom KV của KV head $j$ | Token $9i + m$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| V, chế độ tách | Bộ gom KV của KV head $g$ | Token $m - 3g$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| PV, token $t$ | Bộ đệm activation, vùng context | Token $t$, kênh $64m + c$ | Cả 9 làn |
| QK | Không có mục ra. Khối QK ghi bộ đệm điểm (mục 6.10.1) | — | — |
| O, down | Bộ đệm activation, vùng residual | Phần tử của làn (mục 6.11.2) | Làn có bit `drn_mask` bằng 1 |
| gate, up | Bộ đệm activation, vùng product | Phần tử của làn (mục 6.13); up ghi đè mã SiLU | Làn có bit `drn_mask` bằng 1 |
| LM head | Không có mục ra. Khối argmax giữ token tốt nhất và ghi bộ đệm logits (mục 6.15) | — | — |

: Đích ghi theo phép. Với Q và K, $c$ là cột của mục ra của khối RoPE, luôn lẻ.

- Mục ra của khối RoPE mang hai mã S8 ở mỗi làn (mục 6.9.5). Bộ chọn đích ghi
  chiều $c - 1$ ở lần ghi đầu, chiều $c$ ở lần ghi sau. Chiều vật lý là thứ tự
  sau hoán vị ([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)).
- [Bộ gom KV](03-du-lieu-bo-nho.md#324-kv-cache) nhận mã 8 bit: 8 bit thấp của
  $y_m$ với V, mã sau RoPE với K.
- Q được ghi vào ô 1 byte; context, residual, mã SiLU và tích FFN được ghi
  nguyên 16 bit vào ô 2 byte của bộ đệm activation. 9 phần tử của một lần ghi nằm ở 9 bank khác nhau ở chế độ
  chung, nên được ghi trong một chu kỳ.
- Làn có bit `drn_mask` bằng 0 không được ghi.

## 6.6. Khớp tốc độ

Mảng không phải dừng vì khối hậu xử lý khi, trong thời gian của mỗi tile, khối
hậu xử lý lấy hết 64 mục xả của tile đó. FIFO xả có 128 mục, và tile mới chỉ bắt
đầu khi còn 64 chỗ trống, nên FIFO bù được chênh lệch trong phạm vi một tile.

| Phép | Kết quả có nghĩa mỗi mục xả | Chu kỳ mỗi tile | Mục xả mỗi chu kỳ (trung bình) |
|---|---|---|---|
| Linear, chế độ chung | 9; khối token cuối có thể ít hơn | 576; down 1.536 | 0,11; down 0,042 |
| Linear, chế độ tách | $3T$, với $T \le 3$ | 576; down 1.536 | 0,11; down 0,042 |
| LM head | 3 | 576 | 0,11 |
| QK | 9 | 64 | 1 |
| PV, $L$ key | 9 | $\max(L, 64)$ | $64 / \max(L, 64)$, tối đa 1 |

: Nhịp xả theo phép. Mỗi tile có 64 mục xả. Số chu kỳ mỗi tile theo
[mục 4.9](04-matmul-os-g.md#49-số-chu-kỳ-và-throughput).

Bộ gom KV và vùng context đều nhận được một mục mỗi chu kỳ. Với V và PV,
khối hậu xử lý không làm mảng dừng. Khối residual nhận một mục mỗi 6 chu kỳ
(mục 6.11.2), nên O và down cũng không làm mảng dừng. Khối FFN cũng nhận một
mục mỗi 6 chu kỳ (mục 6.13.2), và khối argmax nhận một mục mỗi chu kỳ
(mục 6.15.1), nên gate, up và LM head không làm mảng dừng khi đích và DMA theo
kịp.

Khi một khối theo phép ghi vào bộ đệm activation ở chế độ tách với $T = 2$ hoặc
3, mỗi lần ghi cần tối đa 3 chu kỳ do trùng bank. 64 mục xả cần tối đa 192 chu
kỳ ghi, ít hơn 576 chu kỳ của tile, nên mảng vẫn không phải dừng. Với Q, mỗi mục
ra của khối RoPE cần hai lần ghi, tức tối đa 6 chu kỳ, trong khi hai mục ra liên
tiếp cách nhau ít nhất 18 chu kỳ.

## 6.7. Chỗ dành cho khối theo phép

Mỗi khối theo phép nhận 9 mã 16 bit sau bão hòa của một mục xả, cùng `drn_mask`,
`drn_col` và `drn_tag`. Với mỗi mục xả, nó đưa ra không quá một mục ra. Mọi khối
theo phép phải:

- Là pipeline không dừng, độ trễ cố định theo phép, tối đa 64 chu kỳ.
  K và V của token mới phải vào KV cache trước khi QK bắt đầu.
- Cho tầng lấy mục biết khả năng nhận ở thời điểm dữ liệu tới theo
  mục 9.6.1. Thực hiện đúng lượt đã dành, không chặn giữa đường.
- Có nhịp nhận trung bình không thấp hơn bảng dưới, để mảng không phải dừng
  (mục 6.6).
- Với QK và PV, giữ đủ chỗ theo mục 9.6.2.
- Đặt các bảng theo layer của khối trong khối hệ số layer, từ offset 6.144
  (mục 3.1.5). Riêng bảng SiLU nằm sau 9.216 từ đầu của khối và được nạp vào
  bảng SiLU của khối FFN. Bộ nhớ trên chip của khối nằm trong phần URAM và BRAM còn lại ở
  [mục 3.6](03-du-lieu-bo-nho.md#36-tổng-tài-nguyên).

| Phép | Khối theo phép | Nhịp nhận tối thiểu (mục xả mỗi chu kỳ) |
|---|------|---|
| Q | Khối RoPE (mục 6.9) | 1/9 |
| K | Khối RoPE (mục 6.9): quay, đổi thang về mã K của KV cache, ghi bộ gom KV | 1/9 |
| QK | Khối QK (mục 6.10.1): mặt nạ key, max của hàng, ghi bộ đệm điểm | 1 |
| O, down | Khối residual (mục 6.11): cộng residual, tổng bình phương cho RMSNorm | 1/9; down 1/24 |
| gate, up | Khối FFN (mục 6.13): tra SiLU khi xả gate; nhân hai nhánh và đổi thang khi xả up | 1/9 |
| LM head | Khối argmax (mục 6.15): chọn token, gom logits khi lệnh yêu cầu | 1/9 |
| V, PV | Không có; đi thẳng tới đích (mục 6.5) | — |

: Chỗ dành cho khối theo phép.

Nhờ hoán vị hàng W của Q và K
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)), chiều $j$ và $j + 32$
của một head ra ở hai mục xả liền nhau, cột $2j$ và $2j + 1$.

![Các khối của attention trong một layer. Khối cam là khối theo phép hoặc khối của softmax; khối xanh ngọc là bộ nhớ.](figures/build/att_flow.svg)

Các cận sau suy ra từ [miền mã](02-so-hoc.md#22-biểu-diễn-số) của
numerical contract.

- Với điểm QK S8, hiệu giữa điểm hợp lệ lớn nhất và một điểm hợp lệ cùng hàng
  nằm trong $[0,255]$, cần 8 bit không dấu.
- Cận của khối FFN ở mục 6.13.1.

## 6.8. Điểm quan sát

Testbench so với golden số học mọi boundary do matmul engine tạo ra ngay sau bão
hòa, kể cả [tensor không lưu](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu),
và các điểm ở bảng dưới.

- Điểm quan sát của đường xả là đầu ra tầng bão hòa của mỗi mục xả: 9 mã 16 bit
  cùng `drn_mask`, `drn_col` và `drn_tag`. Ý nghĩa của từng làn theo nhãn và cột
  ở [mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả).
- Testbench đọc trực tiếp các tín hiệu này trong mô phỏng. Lõi không có phần
  cứng chép dữ liệu tại điểm quan sát.

| Điểm | Dữ liệu | So với |
|---|---|---|
| Đầu ra khối RoPE | Mục ra của Q hoặc K: hai mã S8 mỗi làn | Q sau RoPE; mã K của KV cache |
| Đầu vào FIFO E | 9 giá trị $E$ của key $l$, token $t$ | $E$ tính lại từ điểm QK và bảng mũ |
| Đầu vào bộ chia | $S_h$ của token $t$ | $S$ tính lại từ $E$ |
| Đầu ra bộ chia | $(R_h, k_h)$ của token $t$ | $(R, k)$ tính lại từ $S$ |
| Đầu ra khối residual | Mục ra: 9 mã $y$ S16, `drn_mask`, `drn_col`, `drn_tag` | Residual sau attention, sau FFN |
| Đầu ra bước 2 của khối RMSNorm | 9 mã S12 cùng kênh $k$, kèm token của từng làn | Đầu ra RMSNorm; với RMSNorm cuối chỉ token $T - 1$ |
| Đầu ra khối FFN khi xả gate | Mục ra: 9 mã $\sigma$ S12, `drn_mask`, `drn_col`, `drn_tag` | Đầu ra SiLU |
| Đầu ra khối FFN khi xả up | Mục ra: 9 mã $y$ S12, `drn_mask`, `drn_col`, `drn_tag` | Tích hai nhánh FFN |
| Đầu ra khối ghi embedding | Mã $x_{t,k}$ S8 kèm $(t, k)$ | Đầu ra embedding |
| Thanh ghi $(b, u)$ của khối argmax sau mục cuối; `tok_out_id` | Logit tốt nhất và token được chọn | Argmax của logits golden, hòa thì chọn ID nhỏ nhất |
| Vùng ghi logits trong DDR, khi lệnh có `cmd_logits_en` = 1 | 49.152 mã S8 | Logits golden của token cuối |

: Điểm quan sát ngoài tầng bão hòa. Tên boundary của residual và RMSNorm ở
[mục 7.2.2](07-lich-thuc-thi.md#722-đầu-vào-linear-và-residual), của FFN,
embedding và logits ở [mục 7.2.4](07-lich-thuc-thi.md#724-ffn-embedding-và-logits).

Golden không xuất biến nội bộ của softmax và RMSNorm ($E$, $S$, $R$, $k$, $Q_t$,
$u_t$, $e_t$). Ở các điểm của softmax, testbench tính giá trị mong đợi từ đầu vào
của khối bằng hàm tham chiếu của golden số học.

Với Q và K, chiều vật lý $c$ ở đầu ra tầng bão hòa, ở đầu ra khối RoPE, trong
vùng Q và trong KV cache là chiều $\pi(c)$ của golden
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)). Testbench đổi chỉ số
khi so; lõi không đổi lại thứ tự.

Dữ liệu kiểm tra của attention phải gồm các ca sau.

- Vị trí $p = 0$ (phép quay đồng nhất), $p = 511$; cặp $j = 0$ và $j = 31$; mã
  $a$, $b$ bằng $-128$ và $127$.
- $L = 1, 63, 64, 65, 128, 129, 511, 512$; $T = 1, 2, 3, 4, 9, 10$; $L_{prev} > 0$,
  gồm decode ngay sau prefill.
- Hàng có mọi điểm bằng nhau ($E = 255$ ở mọi key, $S = 255 L$); hàng có hiệu
  $d \ge 128$ ($E = 0$); max ở key 0 và ở key cuối; mọi điểm hợp lệ âm trong khi
  cột bị che của khối key cuối bằng 0.

Dữ liệu kiểm tra của residual và RMSNorm phải gồm các ca sau.

- Vector toàn 0 ($e_t = -9$, đầu ra 0); vector có mọi mã bằng $-32.768$
  ($Q_t = 576 \cdot 2^{30}$); $\mu$ cho $w$ làm tròn thành 262.144 rồi bị chặn.
- $L + R$ có phần dư đúng 128 ở bước làm tròn 8 bit, cả dương và âm; $y$ bão hòa ở
  cả hai phía.
- Phép cộng sau attention của layer 0 ($q_L$ là mã embedding S8); $T = 1, 2, 3,
  4, 9, 10, 512$; RMSNorm cuối với token $T - 1$ ở làn 0 và làn 8.

Dữ liệu kiểm tra của FFN, embedding và argmax phải gồm các ca sau.

- $q_g = -2.048, -1, 0, 2.047$ (ô 0, 2.047, 2.048, 4.095 của bảng SiLU); $P$ ở hai
  cận $-2.048 \cdot 2.047$ và $2.048^2$; $y$ bão hòa ở cả hai phía; phần dư đúng
  nửa ở bước làm tròn.
- Gate và up ở chế độ chung và chế độ tách, $T = 1, 2, 3, 4, 9, 10, 512$; hai layer
  liền nhau để kiểm hai nửa của bảng SiLU.
- Token ID 0 và 49.151; hai token giống nhau trong cùng lượt; bản ghi vắt qua
  ranh giới 4 KiB ($v = 6$).
- Logits có hòa giữa hai ID ở hai mục xả khác nhau, với ID nhỏ hơn đến sau (ví
  dụ ở mục 6.15.1); logit lớn nhất ở ID 0 và ở ID 49.151; mọi logit bằng nhau.
- Lượt có và không có `cmd_logits_en`; vùng ghi logits bắt đầu ở địa chỉ không
  chia hết cho 4.096.

## 6.9. RoPE

Khối RoPE là khối theo phép của Q và K. Nó quay từng cặp chiều $(j, j + 32)$
của một head theo vị trí token, rồi đổi thang về S8 (numerical contract). Lõi
chỉ hỗ trợ RoPE với hệ số 16 bit, $D_C = 32.767$.

### 6.9.1. Ghép cặp bằng hoán vị

Công cụ đóng gói xếp lại hàng W của Q và K trong mỗi head
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)). Cột vật lý $c$ của tile
chứa chiều $\pi(c)$ của head, với

$$
\pi(2j) = j, \qquad \pi(2j + 1) = j + 32, \qquad j = 0 \ldots 31.
$$

![Hoán vị trong một head Q hoặc K. Hai chiều của một cặp RoPE ra ở hai cột liền nhau.](figures/build/rope_perm.svg)

- Mục xả cột $2j$ mang $a = X[j]$ và mục xả cột $2j + 1$ mang $b = X[j + 32]$
  của 9 làn.
- Q sau RoPE và K được lưu theo chiều vật lý, trong vùng Q và KV cache. QK nhân
  Q và K của cùng chiều vật lý nên điểm không đổi. Không đổi lại thứ tự gốc.
- V, O và context giữ thứ tự gốc.

### 6.9.2. Tạo C và S

Bộ tạo C, S tính lại đúng mã của ROM RoPE trong numerical contract từ ba bảng
nhỏ. Lõi không lưu ROM $512 \times 32$. Mã của ROM là

$$
C[p, j] = \mathrm{RNE}\big(32.767 \cos(p\,\omega_j)\big), \qquad
S[p, j] = \mathrm{RNE}\big(32.767 \sin(p\,\omega_j)\big), \qquad
\omega_j = 100000^{-j/32}
$$

Với vị trí $p$ và cặp $j$:

1. Pha: $u = p\,\Omega_j \bmod 2^{28}$. Với C dùng
   $\varphi = (u + 2^{26}) \bmod 2^{28}$; với S dùng $\varphi = u$.
2. Tách $\varphi$: dấu $\sigma = \varphi[27]$, gương $\mu = \varphi[26]$, chỉ số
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
|---|---|---|
| $\Omega$ | $\Omega_j = \mathrm{RNE}(2^{28} \omega_j / 2\pi)$ | $32 \times$ U26; $612 \ldots 42.722.830$ |
| $\tau$ | $\tau_i = \mathrm{RNE}(131.068 \sin(i\pi/512))$, $131.068 = 4 \cdot 32.767$ | $257 \times$ U17; $0 \ldots 131.068$ |
| Bit sửa | $(\beta_C, \beta_S)$ là bit 0 của $C[p, j]$ và $S[p, j]$ | $16.384 \times 2$ bit |

: Ba bảng của bộ tạo C, S. Công cụ đóng gói sinh $\Omega$, $\tau$ bằng số thực 64 bit
rồi RNE, và lấy bit sửa từ ROM của bộ tham số.

| Đại lượng | Độ rộng | Cận |
|---|---|---|
| $p\,\Omega_j$ | Unsigned 35 bit | Giữ 28 bit thấp |
| $\tau_{i_1} - \tau_{i_0}$ | Signed 11 bit | $[-805, 805]$ |
| $f\,(\tau_{i_1} - \tau_{i_0})$ | Signed 29 bit | $[-210.691.040,\ 210.687.396]$ |
| $Z$ | Unsigned 35 bit | $0 \le Z \le 34.358.689.792 < 2^{35}$ |
| $\pm Z$ | Signed 36 bit | — |
| $g$, $y$ ($C$, $S$) | Signed 16 bit | $[-32.767,\ 32.767]$ |

: Độ rộng của bộ tạo C, S.

Với các bảng trên, bước 1–4 cho $g$ bằng mã ROM hoặc nhỏ hơn mã ROM 1 đơn vị ở
mọi $(p, j)$, nên bước 5 tái tạo đúng cả 16.384 mã C và 16.384 mã S. Có 9.257 mã
C và 8.484 mã S cần cộng 1. Kết quả kiểm bằng số nguyên chính xác trên ROM của
bộ tham số ở [mục 2.1](02-so-hoc.md#21-phiên-bản-số-học), ngày 2026-12-13. Công
cụ đóng gói phải kiểm lại điều này mỗi lần tạo bảng
([mục 3.1.7](03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói)).

Ví dụ $p = 71$, $j = 1$: $\Omega_1 = 29.813.297$, nên
$u = 71\,\Omega_1 \bmod 2^{28} = 237.695.895$.

- C: $\varphi = 36.369.303$, $\sigma = 0$, $\mu = 0$, $i = 138$, $f = 193.431$;
  $\tau_{138} = 98.188$, $\tau_{139} = 98.719$; $Z = 25.842.106.933$, $g = 24.644$.
  $\beta_C = 1$ khác bit 0 của $g$, nên $C = 24.645$.
- S: $\varphi = u$, $\sigma = 1$, $\mu = 1$, $i = 138$, nên $(i_0, i_1) = (118, 117)$;
  $Z = 22.642.840.613$, $g = \lfloor -Z / 2^{20} \rfloor = -21.594$. $\beta_S = 0$
  bằng bit 0 của $g$, nên $S = -21.594$.

| Bộ nhớ | Đọc | Ghi | Tài nguyên |
|---|---|---|---|
| $\Omega$, $32 \times 26$ bit | Một lần mỗi làn, địa chỉ $j$ | Khi nạp khối hệ số toàn cục, một từ mỗi chu kỳ | LUTRAM |
| $\tau$, $257 \times 17$ bit | Hai lần mỗi chu kỳ, địa chỉ $i_0$ và $i_1$ | Như trên, qua cổng A | 1 BRAM18 hai cổng, dạng $1.024 \times 18$ |
| Bit sửa, $16.384 \times 2$ bit | Một lần mỗi làn, địa chỉ $\{p[8{:}0], j[4{:}0]\}$ | Như trên, từ 32 bit chứa 16 cặp bit | 1 BRAM36, cổng ghi dạng $1.024 \times 36$, cổng đọc dạng $16.384 \times 2$ |

: Bộ nhớ của khối RoPE. Nội dung nạp từ [khối hệ số toàn cục](03-du-lieu-bo-nho.md#315-hệ-số)
khi lệnh có `cmd_load_desc = 1`, giữ tới lần đọc bảng mô tả kế tiếp. BRAM36 cho
phép hai cổng khác độ rộng (AMD UG573).

### 6.9.3. Quay và chia

Với $a = X[j]$, $b = X[j + 32]$ của một làn (S8) và $(C, S)$ ở vị trí của làn,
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

Hai cách cho cùng $n_0$, $n_1$ với mọi số nguyên. Mọi tích và tổng giữ chính xác.

![Quay, chia và đổi thang trong một làn của khối RoPE.](figures/build/rope_datapath.svg)

| Đại lượng | Độ rộng | Cận |
|---|---|---|
| $a + b$ | Signed 9 bit | $[-256, 254]$ |
| $C + S$, $S - C$ | Signed 17 bit | $\lvert \cdot \rvert \le 65.534$; ROM của bộ tham số cho $\le 46.340$ |
| $P_0$ | Signed 24 bit | $\lvert P_0 \rvert \le 256 \cdot 32.767 = 8.388.352$ |
| $P_1$, $P_2$ | Signed 24 bit | $\lvert \cdot \rvert \le 128 \cdot 65.534$ |
| $n_0$, $n_1$ | Signed 24 bit; phép cộng, trừ tính ở 25 bit | $\lvert n \rvert \le 2 \cdot 128 \cdot 32.767 = 8.388.352$ (numerical contract); ROM cho $\le 5.931.520$ |
| $r_0$, $r_1$ | Signed 10 bit | $\lvert r \rvert \le 256$; ROM cho $\le 181$ |

: Độ rộng của phép quay. Giá trị theo ROM tính trên mọi vị trí, mọi cặp và mọi mã
$a$, $b$ S8, ngày 2026-12-13.

**Chia cho 32.767.** Với $x = \lvert n \rvert$ (unsigned 23 bit), đặt
$h = \lfloor x / 2^{15} \rfloor$ và $z = (x \bmod 2^{15}) + h$. Khi đó
$x = 32.767\,h + z$, với $0 \le z \le 33.022$, và

$$
\lvert r \rvert = h + [z \ge 16.384], \qquad r = \lvert r \rvert \text{ khi } n \ge 0, \quad r = -\lvert r \rvert \text{ khi } n < 0.
$$

- 32.767 lẻ nên không có trường hợp đúng nửa.
- Khi $z \ge 32.767$, thương là $h + 1$ và số dư không quá 255, nên công thức
  vẫn đúng.
- Công thức bằng $\mathrm{div\_RNE}(n, 32.767)$ với mọi $\lvert n \rvert \le 8.388.352$
  (kiểm hết ngày 2026-12-13).

Ví dụ $p = 1$, $j = 0$, $(a, b) = (3, -4)$: $C = 17.704$, $S = 27.572$.
$P_0 = -17.704$, $P_1 = -181.104$, $P_2 = 29.604$, nên $n_0 = 163.400$ và
$n_1 = 11.900$. Với $n_0$: $h = 4$, $z = 32.328 + 4 = 32.332 \ge 16.384$, nên
$r_0 = 5$. Với $n_1$: $h = 0$, $z = 11.900$, nên $r_1 = 0$.

### 6.9.4. Đổi thang về S8

$$
y_0 = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(r_0 M_h,\ s_h)\big), \qquad
y_1 = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(r_1 M_h,\ s_h)\big)
$$

- Với Q, $(M_h, s_h)$ là thanh ghi $9 + h$ của query head $h$; kết quả là Q sau
  RoPE. Với K, $(M_h, s_h)$ là thanh ghi $18 + g$ của KV head $g$; kết quả là
  mã K của KV cache. K chỉ được quantize một lần, ngay sau phép quay (numerical
  contract).
- $M_h$ thuộc lớp đổi scale (unsigned 16 bit). Bộ tham số có $s_h = 15 \ldots 16$,
  nên bản nhân–dịch này có `S_MIN` = 15, `S_MAX` = 16.
- $\lvert r M_h \rvert \le 256 \cdot 65.535 < 2^{24}$, cần signed 25 bit. Sau dịch,
  giá trị không quá 512 (signed 11 bit) trước khi bão hòa.

| Phép, chế độ | Head của làn $m$ | Token của làn $m$ |
|---|---|---|
| Q, chế độ chung, tile $j$, khối token $i$ | Query head $j$ | $9i + m$ |
| Q, chế độ tách, vòng $v$ | Query head $3v + \lfloor m/3 \rfloor$ | $m \bmod 3$ |
| K, chế độ chung, tile $j$, khối token $i$ | KV head $j$ | $9i + m$ |
| K, chế độ tách | KV head $\lfloor m/3 \rfloor$ | $m \bmod 3$ |

: Head và token của mỗi làn khi mốc token của phép bằng 0. Khi chỉ
chạy Q của token cuối, dùng token $T-1$ theo mục 9.5.1. Vòng $v$ là vòng $p$ của
[mục 4.8.1](04-matmul-os-g.md#481-linear); K chỉ có vòng 0.

Vị trí của làn là $p = L_{prev} + t$, với $t$ là token của làn và $L_{prev}$ của
lệnh ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)). Làn có `drn_mask` = 0 dùng
$p \bmod 512$; kết quả của làn đó không được ghi.

Ví dụ, ở layer 0, Q của head 0 có $(M_h, s_h) = (64.812, 16)$. Với $r_0 = 5$ ở
ví dụ của mục 6.9.3, $y_0 = \mathrm{RNE}(5 \cdot 64.812 / 2^{16}) = \mathrm{RNE}(4{,}94) = 5$.

### 6.9.5. Nhận mục, lịch phát và mục ra

**Nhận mục.** Khối có một thanh ghi chờ, giữ 9 mã S8, `drn_mask`, `drn_col` và
`drn_tag` của một mục xả cột chẵn.

- Mục xả cột chẵn $c$ được nhận khi thanh ghi chờ trống. Nó vào thanh ghi chờ và
  không tạo mục ra.
- Mục xả cột lẻ $c$ được nhận khi thanh ghi chờ giữ cột $c - 1$ của cùng tile và
  đã qua ít nhất 18 chu kỳ từ lần nhận mục lẻ trước. Ở chu kỳ nhận, $a$ của 9 làn
  (từ thanh ghi chờ) và $b$ của 9 làn (từ mục lẻ) được chép sang thanh ghi phát;
  thanh ghi chờ trống từ chu kỳ sau.
- Xả theo cột ([mục 4.7.1](04-matmul-os-g.md#471-chuỗi-xả-theo-cột)) bảo đảm mục
  chẵn đến ngay trước mục lẻ cùng cặp, và hai mục có cùng `drn_mask`.
- Sau reset, thanh ghi chờ trống và mục lẻ đầu tiên không phải chờ 18 chu kỳ.

**Lịch phát.** Gọi chu kỳ nhận mục lẻ là chu kỳ 0. Làn $m$ bắt đầu ở chu kỳ
$2m$, $m = 0 \ldots 8$. Khối có bốn bộ nhân; mỗi tích vừa một DSP48E2
($27 \times 18$ có dấu).

| Bộ nhân | Hai phép của một làn | Toán hạng |
|---|---|---|
| N1 | $p\,\Omega_j$ ở một chu kỳ chẵn, $P_0$ ở một chu kỳ lẻ | U9 × U26; S9 × S16 |
| N2 | $f\,(\tau_{i_1} - \tau_{i_0})$ của C, rồi của S | U18 × S11 |
| N3 | $P_1$, rồi $P_2$ | S8 × S17 |
| N4 | $r_0 M_h$, rồi $r_1 M_h$ | S10 × U16 |

: Bốn bộ nhân của khối RoPE. Chẵn, lẻ tính từ chu kỳ 0.

- N2, N3, N4 dùng hai chu kỳ liền nhau cho mỗi làn.
- N1 dùng một chu kỳ chẵn cho pha và một chu kỳ lẻ cho $P_0$ của mỗi làn. Vì các
  làn bắt đầu ở chu kỳ chẵn, hai việc này không trùng nhau.
- Bảng $\tau$ được đọc hai ô mỗi chu kỳ: ô của C ở một chu kỳ, ô của S ở chu kỳ
  kế.

![Lịch nhận mục và phát làn của khối RoPE.](figures/build/rope_timing.svg)

**Mục ra.** Mục ra rời khối đúng `ROPE_LAT` chu kỳ sau chu kỳ 0, sau khi làn 8
xong. Ở làn $m$ của mục ra, bit [7:0] là $y_0$ (chiều vật lý $c - 1$) và bit
[15:8] là $y_1$ (chiều vật lý $c$). `drn_col` bằng $c$; `drn_mask` và `drn_tag`
là của mục lẻ.

**Nhịp.** Khối nhận hai mục xả mỗi 18 chu kỳ, đúng nhịp tối thiểu 1/9 ở
mục 6.7. 64 mục xả của một tile cần 576 chu kỳ, bằng thời gian của một tile
Linear.

## 6.10. Softmax

Softmax của token $t$, query head $h$ dùng điểm QK $x_{h,l}$ của mọi key hợp lệ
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

$T_h$ là bảng mũ 128 ô của head $h$ trong layer
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)). Lõi không lưu xác suất: $E$ đi
thẳng vào PV, rồi tổng PV của mỗi head được chuẩn hóa bằng $(R_h, k_h)$ tính từ
$S_h$ (mục 6.2.4).

| Bước | Khối | Lúc chạy |
|---|---|---|
| Tìm $m_h$, lưu điểm | Khối QK (mục 6.10.1) | Khi xả QK của token $t$ |
| Tính $E$ và $S_h$, cấp $E$ cho PV | Khối tạo E (mục 6.10.2) | Khi mảng chạy PV của token $t$ |
| Tính $(R_h, k_h)$ | Bộ chia (mục 6.10.3) | Sau key cuối của hàng |
| Chuẩn hóa | Làn nhân–dịch (mục 6.2.4) | Khi xả PV của token $t$ |

: Các bước của softmax.

### 6.10.1. Khối QK: mặt nạ, max và bộ đệm điểm

Khối QK là khối theo phép của QK. Mục xả QK sau bão hòa có điểm $x_{m,l}$ (S8)
của query head $m$ ở làn $m$, với key $l = 64b + c$; $b$ là khối key trong nhãn và
$c$ là cột. Nhãn cũng cho token $t$ và layer $\ell$; $L = L_{prev} + t + 1$.

- **Mặt nạ.** Key hợp lệ khi $l < L$. Key $l \ge L$ chỉ có ở khối key cuối và có
  điểm 0 ([mục 4.6.2](04-matmul-os-g.md#462-cột-key-không-hợp-lệ)); khối bỏ qua
  chúng.
- **Max.** Khối có 9 thanh ghi $m_h$ (S8). Ở mục $l = 0$ ($b = 0$, $c = 0$),
  $m_h \leftarrow x_{h,0}$; key 0 luôn hợp lệ vì $L \ge 1$. Ở mỗi mục hợp lệ khác,
  $m_h \leftarrow \max(m_h, x_{h,l})$.
- **Ghi điểm.** Với mỗi mục hợp lệ, khối ghi từ $l$ của bộ đệm điểm; bit
  $[8h + 7 : 8h]$ là $x_{h,l}$.
- **Hàng sẵn sàng.** Mục cuối của hàng có $b = \lceil L/64 \rceil - 1$ và
  $c = 63$. Sau khi xử lý mục này, khối báo hàng sẵn sàng cho khối tạo E kèm
  $(\ell, t, L, m_0 \ldots m_8)$, và giữ các giá trị này tới khi khối tạo E nhận.
- **Nhận mục.** Khối nhận một mục mỗi chu kỳ, trừ mục đầu của hàng ($b = 0$,
  $c = 0$): mục này chỉ được nhận khi bộ đệm điểm không giữ hàng nào (mục 6.10.4).
- Khối không tạo mục ra và có độ trễ cố định.
- Lõi không có lỗi "hàng không có key hợp lệ", vì key 0 luôn hợp lệ.

**Bộ đệm điểm** có 512 từ 72 bit, là một BRAM36 dạng $512 \times 72$ với một cổng
ghi và một cổng đọc. Địa chỉ là $l$ (9 bit). Khối QK ghi; khối tạo E đọc. Từ
$l \ge L$ không được đọc nên không cần xóa.

![Khối QK. Ví dụ dưới: token có $L = 71$ chạy hai khối key; ở khối key 1 chỉ cột 0…6 hợp lệ.](figures/build/sm_qk_block.svg)

### 6.10.2. Khối tạo E

Khối tạo E bắt đầu một hàng khi khối QK báo hàng sẵn sàng và thanh ghi $S$ giữ
(mục 6.10.3) đang trống. Nó chép $(\ell, t, L, m_0 \ldots m_8)$ vào thanh ghi hàng
và đặt $S_h = 0$. Sau đó, với $l = 0 \ldots L - 1$ theo thứ tự:

1. Đọc từ $l$ của bộ đệm điểm, được $x_{0,l} \ldots x_{8,l}$.
2. $d_{h,l} = m_h - x_{h,l}$. Hiệu của hai mã S8 tính ở 9 bit; với key hợp lệ nó
   luôn nằm trong $0 \ldots 255$, nên lấy 8 bit thấp (U8).
3. $E_{h,l} = T_h[d_{h,l}]$ khi bit 7 của $d_{h,l}$ bằng 0, ngược lại $E_{h,l} = 0$.
4. $S_h \leftarrow S_h + E_{h,l}$ (unsigned 17 bit).
5. Ghi $(E_{0,l}, \ldots, E_{8,l})$ vào FIFO E.

Sau key $L - 1$, khối chép 9 tổng vào thanh ghi $S$ giữ và kết thúc hàng.

![Khối tạo E và bộ chia. Bảng mũ được nạp ở mục 6.3.2.](figures/build/sm_egen.svg)

- Mọi key $l < L$ đều hợp lệ theo causal mask, nên bước 1–5 không cần mặt nạ.
- Khối chỉ phát lần đọc key $l$ khi FIFO E còn chỗ cho mọi phần tử đang trên
  đường, giữ chỗ như mục 6.4. Pipeline sau lần đọc không dừng. Khi FIFO E luôn
  có chỗ, khối xử lý một key mỗi chu kỳ, bằng nhịp PV dùng toán hạng.
- FIFO E đưa $E$ tới [bộ cấp cạnh trái](04-matmul-os-g.md#451-nguồn-theo-phép)
  bằng valid/ready: làn cấp $m$ nhận $E_{m,l}$ ở chỉ số $k = l$. Bộ cấp lấy đúng
  $L$ phần tử cho PV của token $t$.
- $S_h \ge 255$, vì key có điểm lớn nhất cho $E = T_h[0] = 255$, và
  $S_h \le 512 \cdot 255 = 130.560$.

**Bộ nhớ bảng mũ** gồm 9 bộ nhớ, mỗi head một bộ $32 \times 32$ bit (128 mã U8).

- Ghi khi nạp (mục 6.3.2), một từ 32 bit mỗi chu kỳ: từ $n$ của bảng mũ
  ($n = 0 \ldots 287$) vào bộ nhớ của head $\lfloor n/32 \rfloor$, địa chỉ
  $n \bmod 32$.
- Đọc: $T_h[d]$ là byte $d \bmod 4$ của từ $\lfloor d/4 \rfloor$ của bộ nhớ head
  $h$. Mỗi chu kỳ đọc một mã ở mỗi head.
- Dùng LUTRAM hai cổng, tổng 9.216 bit. FIFO E dùng LUTRAM,
  `EG_FIFO_DEPTH` phần tử 72 bit.

Ví dụ ở layer 0, head 0: $T_0[0 \ldots 10] = 255, 236, 219, 203, 189, 175, 162,
150, 140, 129, 120$, và ô khác 0 cuối cùng là $d = 82$. Một hàng có $L = 3$ và
điểm $40, 39, 38$ cho $m_0 = 40$, $d = 0, 1, 2$, $E = 255, 236, 219$ và $S_0 = 710$.

### 6.10.3. Bộ chia và thanh ghi chuẩn hóa

Với mỗi $S$ (unsigned 17 bit, $255 \ldots 130.560$), bộ chia tính
(numerical contract)

$$
k = \lfloor \log_2 S \rfloor + 5, \qquad R = \mathrm{div\_RNE}(4095 \cdot 2^k,\ S)
$$

1. $k$ bằng vị trí bit 1 cao nhất của $S$ (7…16) cộng 5, nên $k = 12 \ldots 21$.
2. $N = 4095 \cdot 2^k$ (unsigned 33 bit). Số dư ban đầu là
   $\lfloor N / 2^{17} \rfloor$, luôn nhỏ hơn $S$ vì $S \ge 2^{k - 5}$.
3. 17 bước dịch–trừ, lần lượt với bit 16 tới bit 0 của $N$: số dư nhân 2 cộng
   bit của $N$; nếu số dư không nhỏ hơn $S$ thì trừ $S$ và bit thương bằng 1,
   ngược lại bit thương bằng 0. Được thương $q$ (unsigned 17 bit) và số dư $z_r$.
4. $R = q + 1$ khi $2 z_r > S$, hoặc khi $2 z_r = S$ và $q$ lẻ. Ngược lại $R = q$.

| Đại lượng | Độ rộng | Miền |
|---|---|---|
| $k$ | Unsigned 5 bit | $12 \ldots 21$ |
| $N$ | Unsigned 33 bit | $\le 4095 \cdot 2^{21} = 8.587.837.440$ |
| Số dư | Unsigned 17 bit; so sánh ở 18 bit | $< S$ |
| $q$ | Unsigned 17 bit | $65.520 \ldots 131.040$ |
| $R$ | Unsigned 17 bit | $65.521 \ldots 131.040$ |

: Độ rộng của bộ chia. Thuật toán cho đúng $\mathrm{div\_RNE}(4095 \cdot 2^k, S)$ với
cả 130.306 giá trị của $S$ (kiểm hết ngày 2026-12-13).

- Bộ chia là pipeline nhận một $S$ mỗi chu kỳ, độ trễ cố định `DIV_LAT`.
- **Thanh ghi chuẩn hóa** giữ 9 cặp $(R_h, k_h)$, token $t$ và layer $\ell$. Nó
  có ba trạng thái:
  - *trống*: sau reset, và từ khi tầng lấy mục lấy mục xả PV có $c = 63$ của
    token đang giữ;
  - *chờ*: từ khi khối phát $S_0$ vào bộ chia;
  - *hợp lệ*: từ khi bộ chia ghi xong 9 kết quả.
- Khi thanh ghi $S$ giữ đầy và thanh ghi chuẩn hóa trống, khối phát
  $S_0 \ldots S_8$ vào bộ chia trong 9 chu kỳ liên tiếp. Thanh ghi $S$ giữ trống
  sau khi phát $S_8$.
- Tầng lấy mục dùng $(R_m, k_m)$ cho làn $m$ của mục xả PV của token $t$ khi thanh
  ghi chuẩn hóa hợp lệ và giữ đúng layer và token $(\ell,t)$ (mục 6.3.3).

Ví dụ $S = 710$: bit cao nhất là bit 9, nên $k = 14$ và $N = 67.092.480$. Phép
chia cho $q = 94.496$, $z_r = 320$; $2 z_r < 710$, nên $R = 94.496$.

$(R, k)$ của token $t$ có sau key cuối của hàng khoảng `DIV_LAT` + 9 chu kỳ. Trong
lúc đó, mục xả PV của token $t$ đứng trong FIFO xả. Mảng vẫn chạy QK của token
$t + 1$ nếu FIFO xả còn 64 chỗ trống
([mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)).

### 6.10.4. Thứ tự theo token

Mảng chạy attention của một lượt theo thứ tự QK của token 0, PV của token 0, QK
của token 1, PV của token 1, … ([mục 4.8.3](04-matmul-os-g.md#483-pv)). Mỗi tài
nguyên dưới đây giữ một token tại một thời điểm.

| Tài nguyên | Bắt đầu giữ token $t$ | Thôi giữ |
|---|---|---|
| Bộ đệm điểm | Khối QK nhận mục xả QK đầu tiên của $t$ | Khối tạo E phát lần đọc key $L - 1$ |
| Thanh ghi max và $(\ell, t, L)$ của khối QK | Mục xả QK đầu tiên của $t$ | Khối tạo E chép vào thanh ghi hàng |
| Thanh ghi $S$ giữ | Khối tạo E xử lý xong key $L - 1$ | Khối phát $S_8$ vào bộ chia |
| Thanh ghi chuẩn hóa | Khối phát $S_0$ vào bộ chia | Tầng lấy mục lấy mục xả PV có $c = 63$ |
| Bộ nhớ bảng mũ | Lần nạp của layer (mục 6.3.2) | Lần nạp của layer kế |

: Tài nguyên dùng chung giữa các token.

![Thứ tự xử lý hai token liên tiếp. Trục ngang là thời gian, không theo tỉ lệ.](figures/build/sm_token_order.svg)

Không được chạy QK của token $t + 1$ trước PV của token $t$: khi đó mục xả QK
của token $t + 1$ chờ bộ đệm điểm, còn khối tạo E chờ PV của token $t$ lấy $E$,
nên lõi dừng mãi.

Sau reset: bộ đệm điểm không giữ hàng nào, khối tạo E rỗi, thanh ghi $S$ giữ
trống, thanh ghi chuẩn hóa trống và FIFO E rỗng.

## 6.11. Cộng residual

Khối residual là khối theo phép của O và down. Với mỗi mục xả, khối đọc mã
residual cũ của 9 phần tử, cộng với đầu ra O hoặc down, đưa mã residual mới ra
bộ đệm ra và cộng bình phương của mã mới vào bảng tổng bình phương.

![Cộng residual và RMSNorm. Khối cam là khối residual và hai bước của khối RMSNorm, khối xanh ngọc là bộ nhớ. Hàng trên chạy khi xả O hoặc down; hàng dưới chạy sau khi vùng residual đã ghi xong.](figures/build/norm_flow.svg)

### 6.11.1. Phép tính

Với phần tử của làn $m$, căn hai nhánh với $g = 8$ bit lẻ (numerical contract):

$$
L = \mathrm{requant}(q_L;\ M_L, s_L), \qquad
R = \mathrm{requant}(q_R;\ M_R, s_R), \qquad
y = \mathrm{sat}_{S16}\big(\mathrm{rshift\_RNE}(L + R,\ 8)\big)
$$

- $q_R$ là mã S16 của đầu ra O hoặc down ở làn $m$, sau bão hòa
  ([mục 6.2.1](#621-phép-tính)).
- $q_L$ là mã cũ của cùng phần tử trong vùng residual: mã embedding S8 khi xả O
  của layer 0; residual sau FFN của layer trước khi xả O của các layer khác;
  residual sau attention của cùng layer khi xả down.
- $(M_L, s_L)$ và $(M_R, s_R)$ là hai **hệ số căn nhánh** của phép cộng, dùng
  chung cho mọi phần tử và thuộc lớp đổi scale
  ([mục 2.3.3](02-so-hoc.md#233-nhândịch)). Máy tính tạo chúng từ
  $c_L = 2^8 \delta_L / \delta_y$ và $c_R = 2^8 \delta_R / \delta_y$, với
  $\delta_L$, $\delta_R$, $\delta_y$ là scale của $q_L$, $q_R$ và $y$.
- Không bão hòa $L$ và $R$. Cộng $L + R$ chính xác rồi làm tròn một lần.

| Đại lượng | Độ rộng | Miền hoặc cận |
|---|---|---|
| $q_L$ | Signed 16 bit | S16; mã embedding S8 được mở rộng dấu |
| $q_R$ | Signed 16 bit | S16 |
| $M_L$, $M_R$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_L$, $s_R$ | — | $1 \ldots 15$ và $6 \ldots 18$ |
| $q_L M_L$, $q_R M_R$ | Signed 32 bit | $\lvert q M \rvert \le 2^{15} (2^{16} - 1) < 2^{31}$ |
| $L$, $R$ | Signed 31 bit | $\lvert L \rvert, \lvert R \rvert < 2^{30}$ vì $s \ge 1$ |
| $L + R$ | Signed 32 bit | $< 2^{31}$ |
| $\mathrm{rshift\_RNE}(L + R, 8)$ | Signed 25 bit | Theo [mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne) |
| $y$ | Signed 16 bit | S16 |

: Độ rộng ở một làn của khối residual. Khoảng $s$ tính từ scale của bộ tham số
ở mục 2.1 với $g = 8$.

Ví dụ ở layer 0, khi xả O: $(M_L, s_L) = (54.926, 1)$ và
$(M_R, s_R) = (56.502, 8)$. Với $q_L = 100$, $q_R = -2.000$:
$L = 2.746.300$, $R = \mathrm{RNE}(-441.421{,}875) = -441.422$,
$L + R = 2.304.878$, và $y = \mathrm{RNE}(9.003{,}43) = 9.003$.

Khối có 9 làn, mỗi làn một bản nhân–dịch cho mỗi nhánh, một bản
$\mathrm{rshift\_RNE}$ 8 bit và một bản bão hòa S16
([mục 2.6.3](02-so-hoc.md#263-bản-phép-tính-nền)).

### 6.11.2. Phần tử, đọc và ghi

Phần tử của làn $m$ là phần tử mà mục xả mang
([mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả)): ở chế độ chung, tile
$j$, khối token $i$, đó là token $9i + m$, kênh $64j + c$; ở chế độ tách, vòng
$p$, đó là token $t_0+m-3g$, kênh $64(3p + g) + c$, với $g = \lfloor m/3 \rfloor$.
Mốc $t_0$ lấy từ nhãn ở mục 9.5.1, áp dụng cả khi đọc và ghi FFN.
Làn có bit `drn_mask` bằng 0 không đọc, không ghi và không cộng bình phương.

- **Nhận mục.** Khối nhận một mục xả khi đã qua ít nhất 6 chu kỳ từ lần nhận
  trước. Nhịp 1/6 cao hơn nhịp tối thiểu của O (1/9) và down (1/24) ở mục 6.7.
- **Đọc $q_L$.** Ở chu kỳ nhận mục, khối gửi tối đa 9 yêu cầu đọc, mỗi yêu cầu
  kèm $(t, k)$, tới cổng B của
  [bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation). Bộ đệm dành
  cổng B cho lần đọc này trong đúng 3 chu kỳ, kể cả khi không trùng bank, và trả
  9 mã sau một độ trễ cố định.
- **Ghi $y$.** Mục ra gồm 9 mã $y$ (16 bit), `drn_mask`, `drn_col` và
  `drn_tag` của mục xả. Bộ chọn đích ghi mục ra vào vùng residual, đúng phần tử
  đã đọc ([mục 6.5](#65-ghi-đích)), đè lên $q_L$.
- **Hệ số.** Khối lấy hệ số căn nhánh của phép cộng đang chạy từ thanh ghi hệ số
  theo head ([mục 6.3.2](#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ)).
- **Độ trễ.** Từ lúc nhận mục tới lúc mục ra rời khối mất đúng `RES_LAT` chu
  kỳ ([mục 6.4](#64-lấy-mục-và-giữ-chỗ)).

Mỗi phần tử được đọc và ghi đúng một lần trong một phép, nên lần đọc của một mục
không trùng phần tử với lần ghi của mục trước.

### 6.11.3. Bảng tổng bình phương

Bảng giữ $Q_t = \sum_k y_{t,k}^2$ (unsigned 40 bit) của mỗi token $t$ của lượt,
cho RMSNorm kế tiếp ([mục 6.12.1](#6121-bước-1-hệ-số-chuẩn-hóa)).

- Bảng có 9 bank LUTRAM. Token $t$ nằm ở bank $t \bmod 9$, địa chỉ
  $\lfloor t/9 \rfloor$ ($0 \ldots 56$).
- **Chế độ chung:** làn $m$ là token $9i + m$, nên cộng $y_m^2$ vào bank $m$.
- **Chế độ tách:** token thứ $r$ của lượt nhận ba làn $r$, $3 + r$, $6 + r$ của
  cùng mục, nên cộng $y_r^2 + y_{3+r}^2 + y_{6+r}^2$ vào ô của token đó. Ở layer
  cuối khi prefill, đó là token $T - 1$
  ([mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill)).
- Với mục xả có $c = 0$ ở tile 0 (chế độ chung) hoặc vòng 0 (chế độ tách),
  khối ghi tổng mới vào ô mà không cộng giá trị cũ. Đây là mục đầu tiên của phép
  ở mọi token của mục.
- Cập nhật một ô (đọc, cộng, ghi) xong trong không quá 6 chu kỳ, trước khi mục
  kế của khối tới bước này.
- Khi ghi mã embedding vào vùng residual, khối ghi embedding cập nhật bảng theo
  cùng quy tắc.

| Đại lượng | Độ rộng | Cận |
|---|---|---|
| $y^2$ | Unsigned 31 bit | $\le 2^{30}$ |
| Tổng ba làn ở chế độ tách | Unsigned 32 bit | $\le 3 \cdot 2^{30}$ |
| $Q_t$ | Unsigned 40 bit | $\le 576 \cdot 2^{30}$ |

: Độ rộng của tổng bình phương.

Sau reset, nội dung bảng không xác định; phép ghi residual đầu tiên của lượt ghi
đè mọi ô của token của lượt.

## 6.12. RMSNorm

Khối RMSNorm nằm ngoài đường xả. Mỗi lần chạy, khối chuẩn hóa vector 576 mã
của mỗi token trong vùng residual và ghi mã A12 vào vùng đầu vào Linear của
[bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation).

| Lần chạy | Vùng residual đang chứa | Hệ số | Token |
|---|---|---|---|
| Trước attention của layer $\ell$ | Mã embedding S8 ($\ell = 0$) hoặc residual sau FFN của layer $\ell - 1$ | Khối hệ số layer $\ell$: gamma ở từ 6.144…6.719; hệ số đổi tổng bình phương ở từ 7.296 | $0 \ldots T - 1$ |
| Trước FFN của layer $\ell$ | Residual sau attention của layer $\ell$ | Khối hệ số layer $\ell$: gamma ở từ 6.720…7.295; hệ số đổi tổng bình phương ở từ 7.297 | $0 \ldots T - 1$; chỉ $T - 1$ ở layer cuối khi prefill ([mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill)) |
| RMSNorm cuối | Residual sau FFN của layer 29 | Khối hệ số toàn cục ([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)) | $T - 1$ |

: Ba loại lần chạy của khối RMSNorm. Tên boundary của đầu ra ở
[mục 7.2.2](07-lich-thuc-thi.md#722-đầu-vào-linear-và-residual).

Khối bắt đầu một lần chạy khi đủ cả ba điều kiện:

1. Phép ghi vùng residual ngay trước (xả O, xả down hoặc ghi embedding) đã ghi
   xong mọi phần tử và cập nhật xong bảng tổng bình phương.
2. Với RMSNorm của layer $\ell$, nửa $\ell \bmod 2$ của bộ đệm hệ số layer đã
   chứa khối hệ số layer $\ell$ ([mục 6.3.3](#633-hệ-số-chưa-sẵn-sàng)).
3. Matmul engine không đọc bộ đệm activation cho tới khi khối báo xong.

Mỗi lần chạy gồm bước 1 rồi bước 2. Khối báo xong cho bộ điều phối khi phần tử
cuối của bước 2 đã được ghi.

### 6.12.1. Bước 1: hệ số chuẩn hóa

Với mỗi token $t$, khối tính hệ số chuẩn hóa $(u_t, e_t)$ từ $Q_t$ của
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
  là trung bình bình phương cộng epsilon, thang $2^{-40}$.
- $\mathrm{bitlen}(\mu)$ là vị trí bit 1 cao nhất của $\mu$ cộng 1. Phép chia
  lấy sàn cả khi tử âm, ví dụ $\lfloor -17/2 \rfloor = -9$.
- Chặn $w$ sau khi làm tròn, vì kết quả làm tròn có thể bằng 262.144.
- $v_0 \ldots v_{192}$ là 193 nút U14 của bảng R192
  ([mục 6.12.3](#6123-bảng-và-thanh-ghi)). Làm tròn đúng một lần trên cả tử;
  không làm tròn riêng $(v_h - v_{h+1}) f / 1.024$.

| Đại lượng | Độ rộng | Miền hoặc cận |
|---|---|---|
| $Q_t$ | Unsigned 40 bit | $\le 576 \cdot 2^{30}$ |
| $M_\mu$, $s_\mu$ | Unsigned 24 bit; — | $M_\mu > 0$; $s_\mu \in [-6, 19]$ |
| $Q_t M_\mu$ | Unsigned 64 bit | |
| $\mu$ | Unsigned 70 bit | $\varepsilon \le \mu < 2^{70}$, kể cả dịch trái tối đa 6 bit |
| $e_t$ | Signed 5 bit | $[-9, 14]$; số dịch $24 + 2e_t$ thuộc $[6, 52]$ |
| $w$ | Unsigned 18 bit | $[65.536, 262.143]$, thang $2^{-16}$ |
| $h$, $f$ | Unsigned 8 bit, unsigned 10 bit | $[0, 191]$, $[0, 1.023]$ |
| $v_h - v_{h+1}$ | Unsigned 7 bit | $[16, 126]$ |
| $(v_h - v_{h+1}) f$ | Unsigned 17 bit | $\le 126 \cdot 1.023$ |
| Tử $1.024\, v_h - (v_h - v_{h+1}) f$ | Unsigned 24 bit | $[8.192 \cdot 1.024,\ 16.383 \cdot 1.024]$ |
| $u_t$ | Unsigned 14 bit | $[8.192, 16.383]$, thang $2^{-14}$ |

: Độ rộng ở bước 1.

Ví dụ, vector toàn 0 có $Q_t = 0$, nên $\mu = \varepsilon = 10.995.116$ và
$\mathrm{bitlen}(\mu) = 24$. Do đó $e_t = \lfloor -17/2 \rfloor = -9$,
$w = \mathrm{RNE}(10.995.116 / 2^6) = 171.799$, $h = 103$, $f = 791$. Với
$v_{103} = 10.143$, $v_{104} = 10.112$, tử bằng $10.361.911$ và $u_t = 10.119$.
Đầu ra của mọi kênh là 0 vì mã vào bằng 0.

- Bước 1 là pipeline nhận một token mỗi chu kỳ, lần lượt $t = 0 \ldots T - 1$.
  Lần chạy chỉ có token $T - 1$ ở bảng trên chỉ tính $t = T - 1$.
- $(M_\mu, s_\mu)$ đọc một lần ở đầu lần chạy: từ bộ đệm hệ số layer với RMSNorm
  của layer, từ thanh ghi của khối với RMSNorm cuối.
- $(u_t, e_t)$ được ghi vào **bảng $(u, e)$**: 9 bank LUTRAM, token $t$ ở bank
  $t \bmod 9$, địa chỉ $\lfloor t/9 \rfloor$, mỗi ô 19 bit.

### 6.12.2. Bước 2: nhân gamma

Sau khi bước 1 ghi xong token cuối, khối đọc lại vùng residual theo thứ tự sau:

```text
for i = 0 .. ceil(T/9) - 1:           # khối token
    for k = 0 .. 575:                 # kênh, mỗi chu kỳ một k
        làn m: token t = 9i + m, kênh k
```

Với phần tử của làn $m$ (numerical contract):

$$
y = \mathrm{sat}_{S12}\Big(\mathrm{rshift\_RNE}\big(q\, u_t\, M_\gamma[k],\ s_\gamma[k] + 14 + e_t\big)\Big)
$$

- $q$ là mã trong vùng residual. Khối đọc 9 mã của cùng kênh $k$ qua cổng A,
  theo cách đọc của Linear chung
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)).
- $(M_\gamma[k], s_\gamma[k])$ là **hệ số gamma** của kênh $k$, lớp phi tuyến,
  đã gộp gamma và smoothing của các Linear nhận. Bit [24:0] của từ hệ số là
  $M_\gamma$, bit [31:25] là $s_\gamma$. Một từ mỗi chu kỳ, dùng chung cho 9 làn.
- $(u_t, e_t)$ của 9 token đọc từ bank $m$, địa chỉ $i$ của bảng $(u, e)$.
- Nhân $q u_t$ trước rồi nhân với $M_\gamma$. Giữ đủ tích tới lần làm tròn duy
  nhất ở cuối.
- Khối ghi 9 mã $y$ (signed 12 bit, mở rộng dấu thành 16 bit) vào vùng đầu vào
  Linear, cùng token và kênh, qua cổng B. 9 phần tử nằm ở 9 bank khác nhau nên
  ghi trong một chu kỳ.
- Không đọc, không ghi làn có $t \ge T$. Lần chạy chỉ có token $T - 1$ chỉ chạy
  khối token $i = \lfloor (T - 1)/9 \rfloor$ và chỉ ghi làn $(T - 1) \bmod 9$.

| Đại lượng | Độ rộng | Miền hoặc cận |
|---|---|---|
| $q$ | Signed 16 bit | S16, hoặc mã embedding S8 |
| $q u_t$ | Signed 30 bit | $\lvert q u_t \rvert \le 2^{15} \cdot 16.383 < 2^{29}$ |
| $M_\gamma$ | Signed 25 bit | $2^{23} \le \lvert M_\gamma \rvert \le 2^{24} - 1$ |
| $q u_t M_\gamma$ | Signed 54 bit | $< 2^{53}$ |
| Số dịch $s_\gamma + 14 + e_t$ | Unsigned 6 bit sau khi trừ 20 | $[20, 60]$, vì $s_\gamma \in [15, 32]$ |
| $y$ | Signed 12 bit | S12 |

: Độ rộng ở bước 2.

Bước 2 nhận 9 phần tử mỗi chu kỳ và mất $\lceil T/9 \rceil \cdot 576$ chu kỳ
cộng độ trễ pipeline: 32.832 chu kỳ khi $T = 512$, 576 chu kỳ khi $T = 1$ và
với RMSNorm cuối. Khối trễ hệ số gamma và $(u_t, e_t)$ cho khớp với dữ liệu đọc
từ bộ đệm activation.

### 6.12.3. Bảng và thanh ghi

| Bộ nhớ | Nội dung | Tài nguyên | Nạp |
|---|---|---|---|
| Bảng R192 | 193 nút U14 $v_0 \ldots v_{192}$ | Hai bản LUTRAM $193 \times 14$ bit, để đọc $v_h$ và $v_{h+1}$ trong một chu kỳ | Từ khối hệ số toàn cục |
| Bảng gamma cuối | 576 từ hệ số gamma của RMSNorm cuối | 1 BRAM36 dạng $1.024 \times 36$ | Từ khối hệ số toàn cục |
| Thanh ghi hệ số cuối | $(M_\mu, s_\mu)$ của RMSNorm cuối; $\varepsilon$ | 2 thanh ghi 32 bit | Từ khối hệ số toàn cục |
| Bảng $(u, e)$ | $(u_t, e_t)$ của mọi token của lượt | 9 bank LUTRAM $57 \times 19$ bit | Bước 1 |

: Bộ nhớ của khối RMSNorm. Bảng tổng bình phương ở mục 6.11.3.

Khối hệ số toàn cục được nạp khi đọc bảng mô tả model và giữ tới lần đọc bảng mô
tả kế tiếp. Nút của bảng R192 nằm ở bit [13:0] của từ, các bit khác bằng 0.
$\varepsilon$ nằm ở bit [23:0] của từ.

RMSNorm của mọi layer và RMSNorm cuối dùng chung bảng R192 và $\varepsilon$.

## 6.13. FFN

Khối FFN là khối theo phép của gate và up. Khi xả gate, khối tra bảng SiLU và
ghi mã SiLU vào vùng product của
[bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation). Khi xả up, khối
đọc lại mã SiLU của cùng phần tử, nhân với mã up, đổi thang và ghi tích đè lên
mã SiLU. Down đọc tích từ vùng product.

![Khối FFN. Hàng trên chạy khi xả gate tile $j$, hàng dưới khi xả up tile $j$; cả hai ghi cùng phần tử của vùng product.](figures/build/ffn_flow.svg)

Phần tử của làn $m$ là phần tử mà mục xả mang
([mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả)), như ở
[mục 6.11.2](#6112-phần-tử-đọc-và-ghi): token $t$ và kênh $k$, với
$k = 0 \ldots 1.535$ là kênh ra của gate và up, cũng là kênh vào của down. Làn có
bit `drn_mask` bằng 0 không tra bảng, không đọc và không ghi.

### 6.13.1. Phép tính

Với phần tử của làn $m$ (numerical contract):

$$
\sigma = Y_\ell[q_g + 2.048], \qquad
P = \sigma\, q_u, \qquad
y = \mathrm{sat}_{S12}\big(\mathrm{rshift\_RNE}(P\, M_k,\ s_k)\big)
$$

- $q_g$, $q_u$ là mã S12 của gate và up ở làn $m$, sau bão hòa
  ([mục 6.2.1](#621-phép-tính)).
- $Y_\ell$ là bảng SiLU 4.096 mã S12 của layer $\ell$ (mục 6.13.3). Chỉ số
  $q_g + 2.048$ là $q_g$ đảo bit 11, không cần bộ cộng.
- $\sigma$ là mã SiLU, được tính khi xả gate và đọc lại từ vùng product khi xả up.
- $(M_k, s_k)$ là **hệ số tích** của kênh $k$, thuộc lớp đổi scale
  ([mục 2.3.3](02-so-hoc.md#233-nhândịch)), đã gộp smoothing của down. Vì
  $s_k \ge 20$, phép nhân–dịch chỉ dịch phải.
- Mở rộng dấu $\sigma$ và $q_u$ trước khi nhân. Giữ đủ $P M_k$ tới lần làm tròn
  duy nhất, rồi bão hòa về S12.

| Đại lượng | Độ rộng | Miền hoặc cận |
|---|---|---|
| $q_g$, $q_u$, $\sigma$ | Signed 12 bit | S12 |
| Chỉ số bảng $q_g + 2.048$ | Unsigned 12 bit | $0 \ldots 4.095$ |
| $P$ | Signed 24 bit | $[-2.048 \cdot 2.047,\ 2.048^2]$ |
| $M_k$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_k$ | Unsigned 3 bit sau khi trừ 20 | $20 \ldots 27$ |
| $P M_k$ | Signed 39 bit | $\lvert P M_k \rvert \le 2^{22} (2^{16} - 1) < 2^{38}$ |
| $\mathrm{rshift\_RNE}(P M_k, s_k)$ | Signed 20 bit | Theo [mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne) |
| $y$ | Signed 12 bit | S12 |

: Độ rộng ở một làn của khối FFN. Khoảng $s_k$ đo trên cả 30 layer của bộ tham
số ở [mục 2.1](02-so-hoc.md#21-phiên-bản-số-học), ngày 2026-12-14.

Ví dụ ở layer 0, kênh 0: $q_g = 100$ cho $\sigma = Y_0[2.148] = 122$. Với
$q_u = -300$, $P = -36.600$. Hệ số tích của kênh 0 là $(43.977, 24)$, nên
$P M_k = -1.609.558.200$, chia $2^{24}$ được $-95{,}94$, và $y = -96$.

Khối có 9 làn. Mỗi làn có một bộ nhân $\sigma q_u$, một bản nhân–dịch và một bản
bão hòa S12 ([mục 2.6.3](02-so-hoc.md#263-bản-phép-tính-nền)). Mỗi bộ nhân vừa
một DSP48E2.

### 6.13.2. Nhận mục, đọc và ghi

- **Nhận mục.** Khối nhận một mục xả khi đã qua ít nhất 6 chu kỳ từ lần nhận
  trước, ở cả gate và up. Nhịp 1/6 cao hơn nhịp tối thiểu 1/9 ở mục 6.7.
- **Mục đầu của up.** Trước khi giữ chỗ cho chính mục này, tầng lấy mục
  kiểm điều kiện sau. Mục xả đầu tiên của up tile $j$ (chế độ chung: khối token
  0, $c = 0$) hoặc của vòng up $p$ (chế độ tách: $c = 0$) chỉ được nhận khi mọi
  mục ra trước đó đã được ghi vào bộ đệm activation: $n_{giu} = 0$, bộ đệm ra
  rỗng và đường ghi không còn lần ghi dở
  ([mục 6.4](#64-lấy-mục-và-giữ-chỗ)). Nhờ vậy mã SiLU của gate tile $j$ đã nằm
  trong vùng product trước lần đọc đầu tiên của up tile $j$.
- **Khi xả gate.** Khối tra bảng SiLU cho các làn có bit `drn_mask` bằng 1, hai
  làn mỗi chu kỳ theo thứ tự làn 0–1, 2–3, 4–5, 6–7, 8. Mục ra gồm 9 mã $\sigma$
  (mở rộng dấu thành 16 bit), `drn_mask`, `drn_col` và `drn_tag` của mục xả. Bộ
  chọn đích ghi mục ra vào vùng product ([mục 6.5](#65-ghi-đích)).
- **Khi xả up.** Ở chu kỳ nhận mục, khối gửi tối đa 9 yêu cầu đọc, mỗi yêu cầu
  kèm $(t, k)$, tới cổng B của bộ đệm activation, theo cách đọc của khối residual
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)). Mục ra gồm 9 mã $y$,
  `drn_mask`, `drn_col` và `drn_tag` của mục xả. Bộ chọn đích ghi mục ra vào
  đúng phần tử đã đọc, đè lên $\sigma$.
- **Hệ số.** Tầng đọc hệ số đọc hệ số tích cùng lúc với hệ số của up
  ([mục 6.3.1](#631-hệ-số-của-từng-làn)) và trễ nó cho khớp với mục khi tới
  khối FFN.
- **Bảng.** Khối dùng nửa $\ell \bmod 2$ của bảng SiLU, với $\ell$ là layer trong
  nhãn.
- **Độ trễ.** Từ lúc nhận mục tới lúc mục ra rời khối mất đúng `FFN_LAT` chu kỳ,
  như nhau ở gate và up ([mục 6.4](#64-lấy-mục-và-giữ-chỗ)).

Mỗi phần tử của vùng product được ghi một lần khi xả gate, rồi đọc một lần và
ghi một lần khi xả up. Trong phép up, lần đọc của một mục không trùng phần tử
với lần ghi của mục khác.

Down đọc vùng product qua cổng A. Phép down chỉ bắt đầu khi mục ra cuối của phép
up đã được ghi ([mục 7.1](07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc)).

### 6.13.3. Bảng SiLU

Bảng SiLU có hai nửa. Nửa $h$ giữ bảng $Y_\ell$ của layer có $\ell \bmod 2 = h$.

- Mỗi nửa gồm 2 BRAM36 dạng $4.096 \times 9$ đặt cạnh nhau. Khối thấp giữ bit
  [8:0], khối cao giữ bit [11:9] của mã. Địa chỉ là chỉ số $q_g + 2.048$
  (12 bit). Cả bảng dùng 4 BRAM36.
- **Đọc.** Hai cổng của nửa đang dùng, mỗi cổng một mã mỗi chu kỳ.
- **Ghi.** DMA nạp 2.048 từ cuối của khối hệ số layer $\ell$
  ([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)) vào nửa $\ell \bmod 2$, một từ
  mỗi chu kỳ. Từ $n$ chứa $Y_\ell[2n]$ ở bit [11:0] và $Y_\ell[2n + 1]$ ở bit
  [27:16]; hai cổng của nửa đó ghi hai mã trong cùng chu kỳ. Bit [15:12] và
  [31:28] là bit mở rộng dấu, không lưu.
- Nửa $\ell \bmod 2$ chỉ được ghi khi nửa đó trống, cùng trạng thái với nửa của
  bộ đệm hệ số layer ([mục 5.5](05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0)).
- Sau reset, nội dung không xác định.

## 6.14. Khối ghi embedding

Khối ghi embedding nằm ngoài đường xả. Ở đầu mỗi lượt, khối đổi hàng của bộ mã
W của mỗi token vào sang mã S8 của đầu ra embedding, ghi vào vùng residual và
tính tổng bình phương cho RMSNorm trước attention của layer 0.

![Khối ghi embedding và khối argmax. Nét đứt là đường chỉ dùng khi lệnh yêu cầu logits.](figures/build/emb_argmax.svg)

### 6.14.1. Phép tính

Với token $t$ của lượt có ID $v$ và kênh $k = 0 \ldots 575$ (numerical contract):

$$
x_{t,k} = \mathrm{sat}_{S8}\big(\mathrm{rshift\_RNE}(qW[v, k]\, M_v,\ s_v)\big), \qquad
Q_t = \sum_{k} x_{t,k}^2
$$

- $qW[v, k]$ là mã W8 của bộ mã dùng chung, đọc từ bản ghi embedding của hàng $v$
  ([mục 3.1.4](03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding)).
- $(M_v, s_v)$ là từ hệ số ở byte 576–579 của bản ghi, thuộc lớp đổi scale. Vì
  $s_v \ge 15$, phép nhân–dịch chỉ dịch phải.
- $Q_t$ là tổng bình phương của token $t$ cho
  [bảng tổng bình phương](#6113-bảng-tổng-bình-phương).

| Đại lượng | Độ rộng | Miền hoặc cận |
|---|---|---|
| $qW[v, k]$ | Signed 8 bit | S8 |
| $M_v$ | Unsigned 16 bit | $[32.768, 65.535]$ |
| $s_v$ | Unsigned 2 bit sau khi trừ 15 | $15 \ldots 18$ |
| $qW[v, k]\, M_v$ | Signed 24 bit | $\lvert \cdot \rvert \le 128 \cdot 65.535 < 2^{23}$ |
| $\mathrm{rshift\_RNE}(\cdot, s_v)$ | Signed 10 bit | Theo [mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne) |
| $x_{t,k}$ | Signed 8 bit | S8 |
| $x_{t,k}^2$ | Unsigned 15 bit | $\le 2^{14}$ |
| $Q_t$ | Unsigned 24 bit | $\le 576 \cdot 2^{14} < 2^{24}$ |

: Độ rộng ở khối ghi embedding. Khoảng $s_v$ đo trên 49.152 hàng của bộ tham số
ở [mục 2.1](02-so-hoc.md#21-phiên-bản-số-học), ngày 2026-12-14.

Ví dụ, hàng $v = 1.000$ có $(M_v, s_v) = (42.820, 17)$. Ở $k = 0$,
$qW = -38$ cho $-1.627.160 / 2^{17} = -12{,}41$, nên $x = -12$. Ở $k = 2$,
$qW = 11$ cho $3{,}59$, nên $x = 4$.

Khối có một làn: một bản nhân–dịch, một bản bão hòa S8 và một bộ bình phương
([mục 2.6.3](02-so-hoc.md#263-bản-phép-tính-nền)).

### 6.14.2. Bộ đệm bản ghi

**Bộ đệm bản ghi** có 2 ngăn, mỗi ngăn giữ một bản ghi embedding 640 byte. Token
$t$ của lượt dùng ngăn $t \bmod 2$.

- Với mỗi token đã qua kiểm tra ID ([mục 0.2.3](00-ranh-gioi.md#023-cổng-token)),
  theo thứ tự token, DMA đọc bản ghi của hàng $v$
  ([mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr)) vào ngăn $t \bmod 2$. DMA chỉ
  phát yêu cầu khi ngăn đó trống. Từ đầu tiên của bản ghi vào từ 0 của ngăn.
- Ngăn nhận tối đa một từ nội bộ 512 bit mỗi chu kỳ. Ngăn đủ sau
  10 từ, tương ứng $640 / ($`MEM_DW`$/8)$ nhịp trên cổng ngoài
  theo [mục 5.2](05-dma.md#52-các-luồng).
- Ngăn trống lại sau khi khối đã đọc byte 575.
- LUTRAM, $2 \cdot 640 \cdot 8$ = 10.240 bit. Sau reset, cả hai ngăn trống.

### 6.14.3. Ghi và tổng bình phương

Khối bắt đầu token $t$ khi ngăn $t \bmod 2$ đã đủ. Nó đọc từ hệ số, rồi đọc
byte $k = 0 \ldots 575$, mỗi chu kỳ một byte.

- **Ghi.** Mỗi chu kỳ, khối gửi một phần tử $x_{t,k}$, mở rộng dấu thành 16 bit,
  kèm $(t, k)$ tới đường ghi của bộ đệm activation, vào vùng residual. Đường ghi
  đưa phần tử tới bank $(t + k) \bmod 9$
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)).
- **FIFO ra.** Phần tử ra khỏi bản nhân–dịch và bản bão hòa vào FIFO ra
  `EMB_FIFO_DEPTH` phần tử, rồi tới đường ghi bằng valid/ready. Khối chỉ đọc
  byte kế khi số phần tử trong FIFO cộng số phần tử đang trong pipeline nhỏ hơn
  `EMB_FIFO_DEPTH`.
- **Tổng bình phương.** Khối cộng $x_{t,k}^2$ vào thanh ghi $Q$. Sau $k = 575$, khối
  ghi $Q_t$, mở rộng 0 thành 40 bit, vào ô của token $t$ trong bảng tổng bình
  phương (bank $t \bmod 9$, địa chỉ $\lfloor t/9 \rfloor$), không cộng giá trị cũ.
- **Xong.** Khối báo xong cho bộ điều phối khi phần tử cuối của token $T - 1$ đã
  được ghi và $Q_{T-1}$ đã vào bảng. Từ đó khối RMSNorm được chạy
  ([mục 6.12](#612-rmsnorm), điều kiện 1).

Trong lúc khối ghi embedding chạy, đường xả không ghi bộ đệm activation và khối
RMSNorm không chạy. Bộ chọn trước đường ghi lấy phần tử của khối ghi embedding.

Khối xử lý một phần tử mỗi chu kỳ khi bản ghi có sẵn và đường ghi nhận, tức 576
chu kỳ mỗi token: 294.912 chu kỳ khi $T = 512$, cộng độ trễ pipeline.

## 6.15. Argmax và logits

Khối argmax là khối theo phép của LM head. Mỗi mục xả của vòng $p$, cột $c$ có
logit S8 ở làn 0, 3, 6, sau nhân–dịch về thang logits chung và bão hòa
([mục 6.2.1](#621-phép-tính)). Làn $3g$ là logit của token
$v_g = 192p + 64g + c$, $g = 0, 1, 2$
([mục 4.8.4](04-matmul-os-g.md#484-lm-head)).

### 6.15.1. Chọn token

Khối giữ hai thanh ghi: logit tốt nhất $b$ (S8) và ID $u$ (unsigned 16 bit).

- Với mỗi mục xả, khối xét lần lượt ba ứng viên $(z_g, v_g)$, $g = 0, 1, 2$. Ứng
  viên thay $(b, u)$ khi $z_g > b$, hoặc khi $z_g = b$ và $v_g < u$ (numerical
  contract: hòa thì chọn ID nhỏ nhất).
- Ở mục đầu của LM head ($p = 0$, $c = 0$), ứng viên $g = 0$ luôn thay $(b, u)$.
- Sau mục cuối ($p = n_V/192 - 1$, $c = 63$), khối giữ ID $u$ vừa cập nhật,
  báo xong theo [mục 8.4.3](08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) và
  giữ ID tới khi token được nhận hoặc lượt bị hủy. Bộ điều phối cho phép
  xuất token theo [mục 8.5.1](08-bo-dieu-phoi.md#851-trả-token).

Các mục xả không đi theo ID tăng dần: mục $(p, c)$ mang ID $192p + c$,
$192p + c + 64$, $192p + c + 128$. Vì vậy phải so cả ID khi hòa. Ví dụ, mục
$(0, 10)$ có logit 50 ở ID 74 và nhỏ hơn ở hai ID kia, nên $(b, u) = (50, 74)$.
Mục kế $(0, 11)$ có logit 50 ở ID 11, nên $u$ đổi thành 11.

Khối nhận một mục xả mỗi chu kỳ, có độ trễ cố định và không tạo mục ra.

### 6.15.2. Ghi logits

Khi lệnh có `cmd_logits_en` = 1 ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)),
khối argmax còn gom logits vào **bộ đệm logits** để DMA ghi ra
[vùng ghi logits](03-du-lieu-bo-nho.md#316-vùng-ghi-logits).

- Bộ đệm logits có 2 ngăn, mỗi ngăn 192 byte. Vòng $p$ dùng ngăn $p \bmod 2$.
- Với mục xả $(p, c)$, khối ghi logit của làn $3g$ vào byte $64g + c$ của ngăn,
  $g = 0, 1, 2$. Byte $n$ của ngăn là logit của token $192p + n$.
- Sau mục $c = 63$ của vòng $p$, ngăn đầy và DMA ghi ngăn ra DDR
  ([mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr)). Ngăn trống lại khi cổng bộ nhớ đã nhận
  nhịp dữ liệu cuối của ngăn.
- Khối chỉ nhận mục xả $c = 0$ của vòng $p$ khi ngăn $p \bmod 2$ trống.
- LUTRAM hoặc thanh ghi, $2 \cdot 192 \cdot 8$ = 3.072 bit. Sau reset, cả hai ngăn
  trống.

Khi `cmd_logits_en` = 0, khối không ghi bộ đệm logits và không chờ ngăn trống.
