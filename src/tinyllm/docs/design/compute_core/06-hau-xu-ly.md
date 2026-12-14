---
trang_thai: nháp
ngay_chot:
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
số chu kỳ từ khi lấy mục xả đến khi mục tương ứng vào bộ đệm ra.
Độ trễ này cố định cho từng phép.

Ngoài đường xả, khối hậu xử lý còn có khối tạo E và bộ chia của softmax
(mục 6.10).

> **Mở:** Danh sách cổng, mã hóa nhãn và máy trạng thái của tầng lấy mục
> ([sườn đặc tả, phần 9](../../notes/compute_core_spec_outline.md#phần-9-giao-diện-giữa-các-khối-bên-trong)).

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

**Tách trường.** $M_m$ là bit [15:0] của từ hệ số, $s_m$ là bit [31:25]
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)); $s'_m$ là 4 bit thấp của
$s_m - 18$. Bit [24:16] của mọi hệ số dùng khi xả bằng 0, do công cụ đóng gói
bảo đảm.

### 6.3.2. Thanh ghi hệ số theo head và bảng mũ

Bảng hệ số theo head của layer có 21 từ, cùng nằm ở đoạn 90, tức bank 0
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)). Khối giữ chúng trong 21 thanh
ghi 32 bit.

| Thanh ghi | Hệ số | Dùng ở |
|---|---|---|
| 0…8 | Điểm QK của query head 0…8 | Nhân–dịch khi xả QK |
| 9…17 | Q sau RoPE của query head 0…8 | Khối RoPE (mục 6.9.4) |
| 18…20 | K sau RoPE của KV head 0…2 | Khối RoPE (mục 6.9.4) |

: Thanh ghi hệ số theo head.

Cùng lúc, khối chép 288 từ bảng mũ của layer vào bộ nhớ bảng mũ của khối tạo
E (mục 6.10.2). Thanh ghi và bảng mũ dùng chung một số layer. Sau reset, số
layer không hợp lệ.

Trước khi lấy một mục xả của Q, K, QK hoặc PV thuộc layer $\ell$, nếu số layer
không hợp lệ hoặc khác $\ell$, tầng lấy mục nạp lại:

1. Chờ tới khi nửa $\ell \bmod 2$ của bộ đệm hệ số layer đã sẵn sàng (mục 6.3.3)
   và khối tạo E không còn hàng nào chưa xong.
2. Trong 309 chu kỳ liên tiếp, không lấy mục xả nào và đọc mỗi chu kỳ một từ:
   từ $5.760 + n$ vào thanh ghi $n$ ($n = 0 \ldots 20$), rồi từ $5.824 + n$ vào
   bộ nhớ bảng mũ ($n = 0 \ldots 287$).
3. Đặt số layer bằng $\ell$.

Trong một layer, mục xả Q đầu tiên gây ra lần nạp này. K, QK và PV của layer
đó dùng lại thanh ghi và bảng mũ đã nạp.

### 6.3.3. Hệ số chưa sẵn sàng

- **Bộ đệm hệ số layer:** layer $\ell$ dùng nửa $\ell \bmod 2$. Mục xả của
  layer $\ell$ chỉ được lấy khi nửa đó đã chứa khối hệ số của layer $\ell$.
- **Bộ đệm hệ số LM head:** mục xả của vòng $p$ chỉ được lấy khi các từ hệ số
  của vòng đó đã được ghi, theo quy tắc ở mục 3.2.5.
- **Hệ số chuẩn hóa:** mục xả PV của token $t$ chỉ được lấy khi thanh ghi chuẩn
  hóa đang giữ $(R, k)$ hợp lệ của token $t$ (mục 6.10.3).

> **Mở:** Cách báo một nửa của bộ đệm hệ số layer đã sẵn sàng và thời điểm nửa
> đó được ghi đè; khối dùng hệ số ngoài đường xả (ví dụ gamma của RMSNorm) cũng
> giữ nửa của layer
> ([sườn đặc tả, phần 8](../../notes/compute_core_spec_outline.md#phần-8-bộ-điều-phối)).

## 6.4. Lấy mục và giữ chỗ

**Bộ đệm ra** là FIFO `PP_OUT_DEPTH` mục. Mỗi mục ra chứa 9 mã 16 bit cùng
`drn_mask`, `drn_col` và `drn_tag` của mục xả. Tầng lấy mục giữ bộ đếm
$n_{giu}$, là số mục xả đã lấy mà mục ra của chúng chưa vào bộ đệm ra. Gọi
$n_{ra}$ là số mục đang nằm trong bộ đệm ra.

Tầng lấy mục lấy một mục xả ở chu kỳ thỏa đủ các điều kiện sau:

1. FIFO xả có mục (`valid = 1`).
2. $n_{ra} + n_{giu} <$ `PP_OUT_DEPTH`.
3. Hệ số của mục đã sẵn sàng (mục 6.3.3).
4. Khối theo phép của phép đó nhận mục mới ở chu kỳ này (mục 6.7).
5. Không đang nạp thanh ghi hệ số theo head và bảng mũ (mục 6.3.2).
6. Nếu mục thuộc một phép khác phép của mục lấy ngay trước và phép mới có
   $D_{PP}$ nhỏ hơn, thì $n_{giu} = 0$.

Khi lấy một mục xả, $n_{giu}$ tăng 1. Khi một mục ra vào bộ đệm ra, $n_{giu}$
giảm 1. Một mục xả không tạo mục ra thì trả chỗ giữ ở chu kỳ nó rời pipeline:
mục xả cột chẵn của Q và K khi vào thanh ghi chờ của khối RoPE (mục 6.9.5), mục
xả QK khi rời khối QK (mục 6.10.1). Sau reset, $n_{giu} = 0$ và bộ đệm ra rỗng.

Điều kiện 6 giữ thứ tự mục ra khi phép sau đi qua ít tầng hơn, ví dụ khi
chuyển từ K (qua khối RoPE) sang V (đi thẳng tới đích).

**Thông lượng.** Mỗi mục xả giữ chỗ trong $D_{PP}$ chu kỳ. Khi đích luôn nhận,
đường hậu xử lý lấy được một mục mỗi chu kỳ nếu $D_{PP} \le$ `PP_OUT_DEPTH`. Nếu
$D_{PP}$ lớn hơn, nó lấy được trung bình `PP_OUT_DEPTH` $/ D_{PP}$ mục mỗi chu kỳ.

Ví dụ: $D_{PP} = 12$ và đích ngừng nhận 50 chu kỳ. Bộ đệm ra đầy sau khoảng 20
chu kỳ, $n_{ra} + n_{giu}$ chạm 32 và tầng lấy mục ngừng lấy. FIFO xả giữ các mục
mới của mảng. Nếu FIFO xả không còn 64 chỗ trống chưa giữ khi mảng định bắt đầu
tile kế, mảng dừng ở đầu tile đó
([mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)).

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|
| `PP_OUT_DEPTH` | Số mục của bộ đệm ra | 32 | Không nhỏ hơn $D_{PP}$ của QK và PV |
| `PP_LANE_LAT` | Số chu kỳ từ lúc vào làn nhân–dịch tới đầu ra bão hòa, như nhau ở mọi phép (mục 6.2.4) | Chọn khi viết RTL | $D_{PP}$ của PV không quá `PP_OUT_DEPTH` |
| `ROPE_LAT` | Số chu kỳ từ lúc khối RoPE nhận mục lẻ tới khi mục ra rời khối (mục 6.9.5) | Chọn khi viết RTL | Không quá 64 |
| `EG_FIFO_DEPTH` | Số phần tử của FIFO E (mục 6.10.2) | 32 | Lớn hơn số chu kỳ từ lúc phát đọc bộ đệm điểm tới lúc ghi FIFO E |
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
| O, gate, up, down, LM head | Đích của khối theo phép | Mục 6.7 | — |

: Đích ghi theo phép. Với Q và K, $c$ là cột của mục ra của khối RoPE, luôn lẻ.

- Mục ra của khối RoPE mang hai mã S8 ở mỗi làn (mục 6.9.5). Bộ chọn đích ghi
  chiều $c - 1$ ở lần ghi đầu, chiều $c$ ở lần ghi sau. Chiều vật lý là thứ tự
  sau hoán vị ([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)).
- [Bộ gom KV](03-du-lieu-bo-nho.md#324-kv-cache) nhận mã 8 bit: 8 bit thấp của
  $y_m$ với V, mã sau RoPE với K.
- Q được ghi vào ô 1 byte, context được ghi nguyên 16 bit vào ô 2 byte của bộ
  đệm activation. 9 phần tử của một lần ghi nằm ở 9 bank khác nhau ở chế độ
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
khối hậu xử lý không làm mảng dừng. Các phép khác phụ thuộc mục 6.7.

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
- Báo cho tầng lấy mục ở mỗi chu kỳ là nó có nhận mục mới hay không (điều kiện 4
  ở mục 6.4). Khối nhận ít hơn một mục mỗi chu kỳ thì báo theo nhịp của nó.
- Có nhịp nhận trung bình không thấp hơn bảng dưới, để mảng không phải dừng
  (mục 6.6).
- Với QK, giữ $D_{PP}$ không quá `PP_OUT_DEPTH` (mục 6.4).
- Đặt các bảng theo layer của khối trong khối hệ số layer, từ offset 6.144
  (mục 3.1.5). Bộ nhớ trên chip của khối nằm trong phần URAM và BRAM còn lại ở
  [mục 3.6](03-du-lieu-bo-nho.md#36-tổng-dung-lượng).

| Phép | Khối theo phép | Nhịp nhận tối thiểu (mục xả mỗi chu kỳ) |
|---|------|---|
| Q | Khối RoPE (mục 6.9) | 1/9 |
| K | Khối RoPE (mục 6.9): quay, đổi thang về mã K của KV cache, ghi bộ gom KV | 1/9 |
| QK | Khối QK (mục 6.10.1): mặt nạ key, max của hàng, ghi bộ đệm điểm | 1 |
| O, down | Cộng residual, tổng bình phương cho RMSNorm | 1/9; down 1/24 |
| gate, up | SiLU, nhân hai nhánh | 1/9 |
| LM head | Argmax | 1/9 |
| V, PV | Không có; đi thẳng tới đích (mục 6.5) | — |

: Chỗ dành cho khối theo phép.

Nhờ hoán vị hàng W của Q và K
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)), chiều $j$ và $j + 32$
của một head ra ở hai mục xả liền nhau, cột $2j$ và $2j + 1$.

![Các khối của attention trong một layer. Khối cam là khối theo phép hoặc khối của softmax; khối xanh ngọc là bộ nhớ.](figures/build/att_flow.svg)

Các cận sau suy ra từ [miền mã](02-so-hoc.md#22-biểu-diễn-số) của
numerical contract 1.3.

- Với điểm QK S8, hiệu giữa điểm hợp lệ lớn nhất và một điểm hợp lệ cùng hàng
  nằm trong $[0,255]$, cần 8 bit không dấu.
- RMSNorm nhận embedding S8 hoặc residual S16 đã bão hòa. Cộng chính xác 576
  bình phương trước khi đổi thang. Tổng $Q$ không vượt $576 \cdot 2^{30}$
  và vừa U40. Tích $Q M_t$ vừa U64. Mã $t$ sau dịch và cộng epsilon cần U70.
- R192 dùng 193 nút U14. Với $k$ từ $-9$ đến 14, dịch $24+2k$ bit có RNE rồi
  chặn $m$ vào $[65.536,262.143]$. Chọn đoạn $h=\lfloor m/1024\rfloor-64$
  và phần dư $f=m\bmod 1024$. Hiệu hai nút $D=v_h-v_{h+1}$ thuộc $[16,126]$.
  Tử $1024v_h-Df$ vừa U24. Chia cả tử cho 1.024 bằng RNE để lấy $u$ U14.
  Nhân mã đầu vào với $u$ cho tích S30, rồi nhân gamma đã gộp cho tích S54.
  Dịch $s_\gamma+14+k$ bit (20…60) với RNE rồi bão hòa về S12.
- SiLU tra bảng của layer tại $q_{gate}+2048$ sau khi gate đã bão hòa về S12.
  Nhân kết quả S12 với up sau bão hòa S12. Tích thuộc
  $[-2048 \cdot 2047, 2048^2]$, vừa S24. Nhân tiếp với hệ số U16 cho tích S40.
  Dịch 20…27 bit có RNE rồi bão hòa về S12 trước khi cấp cho down.

> **Mở:** Chọn số làn, độ trễ, cổng tra bảng và bộ đệm theo từng đoạn.
> Các khối còn mở trên đường xả gồm cộng residual và tổng bình phương (đoạn
> RMSNorm và residual), SiLU và nhân hai nhánh (đoạn FFN), argmax (đoạn
> Embedding và argmax). Các khối ngoài đường xả gồm RMSNorm, embedding
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 6.8. Điểm quan sát

Golden số học so mọi boundary do matmul engine tạo ra ngay sau bão hòa,
kể cả [tensor không lưu](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu),
và các biến của attention ở bảng dưới.

- Điểm quan sát của đường xả là đầu ra tầng bão hòa của mỗi mục xả: 9 mã 16 bit
  cùng `drn_mask`, `drn_col` và `drn_tag`. Ý nghĩa của từng làn theo nhãn và cột
  ở [mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả).
- Testbench đọc trực tiếp các tín hiệu này trong mô phỏng. Lõi không có phần
  cứng chép dữ liệu tại điểm quan sát.

| Điểm | Dữ liệu | So với golden |
|---|---|---|
| Đầu ra khối RoPE | Mục ra của Q hoặc K: hai mã S8 mỗi làn | Q sau RoPE; mã K của KV cache |
| Đầu vào FIFO E | 9 giá trị $E$ của key $l$, token $t$ | $E$ của softmax |
| Đầu vào bộ chia | $S_h$ của token $t$ | $S$ |
| Đầu ra bộ chia | $(R_h, k_h)$ của token $t$ | $(R, k)$ |

: Điểm quan sát của attention.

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

: Head và token của mỗi làn. Vòng $v$ là vòng $p$ của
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

![Khối QK. Ví dụ dưới: token có $L = 71$ chạy hai khối key; ở khối key 1 chỉ cột 0…6 hợp lệ.](figures/build/sm_qk_block.svg)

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
  ghi chuẩn hóa hợp lệ và giữ token $t$ (mục 6.3.3).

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
