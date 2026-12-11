---
trang_thai: nháp
ngay_chot:
---

# Phần 6. Khối hậu xử lý và phi tuyến

## 6.0. Ý chính

Phần này xác định khối hậu xử lý. Khối này nhận mọi kết quả của matmul engine,
đổi chúng về mã của boundary (tensor có định dạng và scale cố định mà một phép
xuất ra), tính các hàm phi tuyến đặt sau phép nhân ma trận, rồi ghi kết quả vào
bộ nhớ.

- Matmul engine xả kết quả theo **mục xả**. Mỗi mục xả gồm 9 tổng 32 bit ở cùng
  một cột của tile, mỗi tổng của một hàng mảng. Khối hậu xử lý lấy mục xả từ
  FIFO xả, tối đa một mục mỗi chu kỳ.
- Khối hậu xử lý là một **đường chung** cho mọi phép, gồm 9 làn. Làn $m$ xử lý
  kết quả của hàng $m$ của mảng.
- Mỗi mục xả đi qua lần lượt các bước: đọc hệ số; nhân–dịch rồi bão hòa về định
  dạng của boundary; khối theo phép (ví dụ RoPE với Q và K); bộ đệm ra. Sau đó
  kết quả được ghi vào đích: bộ đệm activation, bộ gom KV hoặc đích của khối theo
  phép.
- Đường này không dừng giữa chừng. Một mục xả chỉ được lấy khi bộ đệm ra đã có
  chỗ dành cho nó. Khi phía sau chậm, FIFO xả đầy dần và mảng dừng ở đầu tile kế;
  kết quả không đổi.
- Hệ số nhân–dịch nằm trong bộ đệm hệ số chia 9 bank, nên mỗi mục xả đọc được
  tới 9 hệ số trong một chu kỳ.
- Mỗi khối phi tuyến trên đường xả có chỗ dành sẵn: tốc độ nhận tối thiểu và độ
  trễ tối đa (mục 6.7).
- Mọi kết quả của matmul engine đi qua một điểm quan sát sau bước bão hòa; golden
  số học so các boundary không được lưu tại điểm này.

## 6.1. Cấu trúc

Mục này mô tả các tầng của đường hậu xử lý và lý do dùng một đường chung cho mọi
phép.

![Đường hậu xử lý. Nét liền màu cam là mục xả đi qua đường; nét liền màu xanh ngọc là hệ số; nét đứt xám là điều khiển. Khối viền đứt là phần không thuộc mục này: FIFO xả thuộc matmul engine; khối theo phép và các đích khác được đặc tả riêng.](figures/build/pp_path.svg)

| Tầng | Việc | Đặc tả ở |
|---|--------|--|
| Lấy mục | Lấy một mục xả khỏi FIFO xả khi đủ điều kiện; tính địa chỉ hệ số từ nhãn và cột của mục | 6.4 |
| Đọc hệ số | Đọc 1, 3 hoặc 9 từ hệ số, hoặc lấy thanh ghi hệ số QK; chọn hệ số cho từng làn | 6.3 |
| Nhân–dịch, bão hòa | 9 bản nhân–dịch; bão hòa về S8, S12 hoặc S16 theo phép | 6.2 |
| Khối theo phép | Hàm phi tuyến của phép đang xả. Phép không có khối theo phép thì đi thẳng | 6.7 |
| Bộ đệm ra | FIFO `PP_OUT_DEPTH` mục, giữ mục đã tính xong tới khi đích nhận | 6.4 |
| Chọn đích | Tính địa chỉ đích từ nhãn và cột; ghi vào đích | 6.5 |

: Các tầng của đường hậu xử lý.

Các tầng từ đọc hệ số tới hết khối theo phép là một pipeline không dừng, theo
quy ước của phép tính nền
([mục 2.3.4](02-so-hoc.md#234-hiện-thực-các-phép-tính-nền)): mục xả đã vào thì
ra sau một số chu kỳ cố định. Gọi $D_{PP}$ là số chu kỳ từ lúc tầng lấy mục lấy
một mục xả tới lúc mục ra tương ứng vào bộ đệm ra. $D_{PP}$ phụ thuộc phép, vì
mỗi phép đi qua một khối theo phép khác nhau.

**Lý do.**

- Mảng chỉ chạy một phép tại một thời điểm, nên các khối riêng cho từng phép sẽ
  không bao giờ chạy cùng lúc. Một đường chung chỉ cần một bộ nhân–dịch và một
  đường ghi vào mỗi bộ nhớ. Mọi kết quả cũng đi qua một điểm, nên một điểm quan
  sát (mục 6.8) thấy được mọi boundary do matmul engine tạo ra.
- Nhân–dịch đặt sau FIFO xả. Đặt trước thì FIFO hẹp lại, 16 thay vì 32 bit mỗi
  kết quả, nhưng việc đọc hệ số phải theo kịp chuỗi thanh ghi đệm của mảng, vốn
  không dừng được. Lợi chỉ khoảng 2 BRAM36 (ước tính).

> **Mở:** Danh sách cổng, mã hóa nhãn và máy trạng thái của tầng lấy mục, theo
> mẫu đặc tả module
> ([sườn đặc tả, phần 9](../../notes/compute_core_spec_outline.md#phần-9-giao-diện-giữa-các-khối-bên-trong)).

## 6.2. Nhân–dịch khi xả

Mỗi kết quả xả là một tổng cộng dồn signed 32 bit, có scale của tích hai toán
hạng. Tầng nhân–dịch đổi tổng đó về mã của boundary mà phép tạo ra.

### 6.2.1. Phép tính

Với tổng $a_m$ của làn $m$ và cặp hệ số $(M_m, s_m)$ của làn đó (mục 6.3):

$$
y_m = \mathrm{sat}_F\big(\mathrm{requant}(a_m;\ M_m, s_m)\big)
$$

Trong đó $\mathrm{requant}$ là phép nhân–dịch
([mục 2.3.3](02-so-hoc.md#233-nhândịch)), $\mathrm{sat}_F$ là bão hòa về định
dạng $F$ của phép ([mục 2.3.2](02-so-hoc.md#232-bão-hòa)). Mỗi boundary được làm
tròn và bão hòa đúng một lần, như numerical contract quy định cho đầu ra của mọi
Linear, LM head, QK và PV (numerical contract).

| Phép | Kết quả ra | $F$ | Một hệ số cho mỗi | Khoảng $s$ trong bộ hệ số |
|---|---|---|---|---|
| Q | Đầu ra Q | S8 | Kênh ra | 26–33 |
| K | Đầu ra K | S8 | Kênh ra | 27–32 |
| V | Mã V vào KV cache | S8 | Kênh ra | 26–29 |
| O | Đầu ra O | S16 | Kênh ra | 19–24 |
| gate | Đầu ra gate | S12 | Kênh ra | 22–28 |
| up | Đầu ra up | S12 | Kênh ra | 23–28 |
| down | Đầu ra down | S16 | Kênh ra | 19–25 |
| LM head | Logits | S8 | Hàng của bộ từ vựng | 25–28 |
| QK | Score | S8 | Query head | 21–24 |
| PV | Context | S12 | Query head và chiều | 19–25 |

: Nhân–dịch khi xả theo phép. Khoảng $s$ đo trên cả 30 layer của bộ tham số ở
[mục 2.1](02-so-hoc.md#21-phiên-bản-số-học), ngày 2026-12-10. Mọi $M$ ở bảng này
thuộc lớp đổi scale, unsigned 16 bit.

Kết quả $y_m$ được mở rộng dấu thành 16 bit trước khi sang tầng sau, với mọi
$F$.

Ví dụ:

- Q, $a_m = 1.000.000$, $M_m = 40.000$, $s_m = 27$:
  $1.000.000 \cdot 40.000 / 2^{27} = 298{,}02$, làm tròn thành 298, bão hòa S8
  thành 127.
- QK, $a_m = -5.000$, $M_m = 50.000$, $s_m = 21$:
  $-5.000 \cdot 50.000 / 2^{21} = -119{,}21$, làm tròn thành $-119$, nằm trong
  S8.

### 6.2.2. Độ rộng

| Tín hiệu | Độ rộng | Lý do |
|---|---|---|
| Tổng vào $a_m$ | Signed 30 bit, là 30 bit thấp của kết quả 32 bit trong mục xả | Cận lớn nhất là của down, $\lvert a_m \rvert < 2^{29}$ ([mục 2.4](02-so-hoc.md#24-cộng-dồn)) |
| $M_m$ | Unsigned 16 bit | Lớp đổi scale |
| Số dịch $s'_m = s_m - 18$ | Unsigned 4 bit | `S_MIN` = 18, `S_MAX` = 33 |
| Tích $a_m M_m$ | Signed 46 bit | $\lvert a_m \rvert < 2^{29}$, $M_m < 2^{16}$ |
| Sau $\mathrm{rshift\_RNE}$ | Signed 29 bit | $46 - 18 + 1$ ([mục 2.3.1](02-so-hoc.md#231-làm-tròn-rne)) |
| $y_m$ | Signed 16 bit | S16 là định dạng rộng nhất |

: Độ rộng ở một làn nhân–dịch.

- 30 bit thấp giữ đúng giá trị của tổng vì cận ở mục 2.4 là cận theo miền mã,
  đúng với mọi đầu vào.
- Khoảng $s$ đo được là 19–33, tức 15 giá trị. Số dịch 4 bit chứa được 16 giá
  trị, nên `S_MIN` = 18 không tốn thêm mạch và cho thêm một giá trị dự phòng.
- Công cụ đóng gói phải từ chối hệ số dùng khi xả có $s$ ngoài 18…33 hoặc $M$
  ngoài lớp đổi scale ([mục 2.5](02-so-hoc.md#25-cận-và-tràn-số)).
- Độ trễ của mỗi bản là tham số `LAT` của phép tính nền.
- Ghi chú hiện thực: toán hạng 30 bit rộng hơn cổng 27 bit của bộ nhân
  DSP48E2 (AMD UG579), nên mỗi làn dùng 2 DSP48E2, tức 18 DSP48E2 cho cả 9 làn
  (ước tính).

### 6.2.3. Số bản

Khối có 9 bản nhân–dịch, mỗi làn một bản, nên nhân–dịch được một mục xả mỗi chu
kỳ.

**Lý do.** QK xả liên tục một mục mỗi chu kỳ, vì tile QK dài 64 chu kỳ và có 64
mục xả ([mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)). Với 3 bản,
mỗi mục cần 3 chu kỳ. Khi đó mỗi tile QK và PV xả trong ít nhất 192 chu kỳ, và
prefill 512 token chậm thêm khoảng 31 ms, tức khoảng 9% (ước tính:
$30 \cdot (294.912 + 16.320)$ chu kỳ thêm cho QK và PV, ở 300 MHz). Decode không
chậm hơn vì đã bị DDR giới hạn. 9 bản chỉ tốn thêm khoảng 12 DSP48E2 so với 3
bản.

## 6.3. Cấp hệ số

Mỗi kết quả cần một cặp hệ số. Tùy phép, 9 làn dùng chung 1 hệ số, chia nhau 3
hệ số hoặc dùng 9 hệ số khác nhau. Mục này xác định hệ số của từng làn lấy từ
đâu.

### 6.3.1. Hệ số của từng làn

Gọi $c$ là cột của mục xả (`drn_col`) và $g = \lfloor m/3 \rfloor$ là nhóm của
làn $m$.

| Phép | Hệ số của làn $m$ | Nguồn | Số từ đọc mỗi mục xả |
|----|-----|-----|---|
| Linear, chế độ chung, tile $j$ | Kênh ra $64j + c$, như nhau ở mọi làn | Bảng của Linear đó, trong bộ đệm hệ số layer | 1 |
| Linear, chế độ tách, vòng $p$ | Kênh ra $64(3p + g) + c$ | Như trên | 3, ở 3 bank khác nhau |
| LM head, vòng $p$ | Hàng $192p + 64g + c$ | Bộ đệm hệ số LM head | 3, ở 3 bank khác nhau |
| QK | Head $m$ | Thanh ghi hệ số QK $m$ (mục 6.3.2) | 0 |
| PV | Head $m$, chiều $c$: từ $64m + c$ của bảng context | Bộ đệm hệ số layer, bank $m$ | 9 |

: Nguồn hệ số theo phép. Chế độ chung là một luồng trọng số cho cả mảng; chế độ
tách là mỗi nhóm 3 hàng một luồng, mỗi vòng tính 3 tile.

Cách chia bank của hai bộ đệm nằm ở
[mục 3.2.5](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số). Mỗi bảng của khối hệ số layer
bắt đầu ở offset chia hết cho 64, nên mỗi tile 64 kênh chiếm đúng một đoạn 64 từ,
và các đoạn liền nhau nằm ở các bank liền nhau. Vì vậy 3 tile của một vòng nằm ở
3 bank khác nhau, và 9 head của bảng context nằm ở 9 bank, head $h$ ở bank $h$.

Ví dụ:

- PV, cột $c = 5$, làn 4: từ $5.184 + 64 \cdot 4 + 5 = 5.445$ của khối hệ số
  layer, thuộc đoạn $\lfloor 5.445/64 \rfloor = 85$, bank $85 \bmod 9 = 4$.
- gate ở chế độ tách, vòng $p = 2$ (tile 6, 7, 8): bảng gate bắt đầu ở đoạn
  $1.536/64 = 24$, nên 3 tile nằm ở đoạn 30, 31, 32, tức bank 3, 4, 5.

**Tách trường.** $M_m$ là bit [15:0] của từ hệ số, $s_m$ là bit [31:25]
([mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số)); $s'_m$ là 4 bit thấp của
$s_m - 18$. Bit [24:16] của mọi hệ số dùng khi xả bằng 0, do công cụ đóng gói
bảo đảm.

### 6.3.2. Thanh ghi hệ số QK

9 hệ số của bảng điểm QK nằm liền nhau trong một đoạn 64 từ, nên cùng một bank
và không đọc được trong một chu kỳ. Khối hậu xử lý giữ chúng trong 9 thanh ghi
32 bit, kèm số layer mà chúng thuộc về.

- Trước khi đưa vào pipeline mục xả QK đầu tiên có layer khác số layer của các
  thanh ghi, tầng lấy mục đọc 9 từ của bảng điểm QK trong 9 chu kỳ liên tiếp,
  ghi vào thanh ghi $0 \ldots 8$ và cập nhật số layer. Trong 9 chu kỳ này tầng
  lấy mục không lấy mục xả nào.
- Sau reset, số layer của các thanh ghi ở trạng thái không hợp lệ.

**Lý do.** 9 thanh ghi rẻ hơn việc giãn bảng điểm QK ra 9 đoạn 64 từ. Mỗi layer
chỉ mất 9 chu kỳ để nạp.

### 6.3.3. Hệ số chưa sẵn sàng

Tầng lấy mục không lấy mục xả khi hệ số của mục đó chưa có trong bộ đệm.

- **Bộ đệm hệ số layer:** layer $\ell$ dùng nửa $\ell \bmod 2$. Mục xả của
  layer $\ell$ chỉ được lấy khi nửa đó đã chứa khối hệ số của layer $\ell$.
- **Bộ đệm hệ số LM head:** mục xả của vòng $p$ chỉ được lấy khi các từ hệ số
  của vòng đó đã được ghi, theo quy tắc ở mục 3.2.5.

> **Mở:** Cách báo một nửa của bộ đệm hệ số layer đã sẵn sàng và thời điểm nửa
> đó được ghi đè; khối dùng hệ số ngoài đường xả (ví dụ gamma của RMSNorm) cũng
> giữ nửa của layer
> ([sườn đặc tả, phần 8](../../notes/compute_core_spec_outline.md#phần-8-bộ-điều-phối)).

## 6.4. Lấy mục và giữ chỗ

Pipeline của đường hậu xử lý không dừng, nên một mục xả đã lấy phải luôn có chỗ
ở cuối đường. Tầng lấy mục bảo đảm điều này bằng cách giữ chỗ trong bộ đệm ra
trước khi lấy.

**Bộ đệm ra** là FIFO `PP_OUT_DEPTH` mục. Mỗi mục ra chứa 9 mã 16 bit cùng
`drn_mask`, `drn_col` và `drn_tag` của mục xả. Tầng lấy mục giữ bộ đếm
$n_{giu}$, là số mục xả đã lấy mà mục ra của chúng chưa vào bộ đệm ra. Gọi
$n_{ra}$ là số mục đang nằm trong bộ đệm ra.

Tầng lấy mục lấy một mục xả ở chu kỳ thỏa đủ các điều kiện sau:

1. FIFO xả có mục (`valid = 1`).
2. $n_{ra} + n_{giu} <$ `PP_OUT_DEPTH`.
3. Hệ số của mục đã sẵn sàng (mục 6.3.3).
4. Khối theo phép của phép đó nhận mục mới ở chu kỳ này (mục 6.7).
5. Không đang nạp thanh ghi hệ số QK (mục 6.3.2).
6. Nếu phép đang được quan sát: bộ đệm quan sát còn chỗ chưa giữ (mục 6.8).

Khi lấy một mục xả, $n_{giu}$ tăng 1. Khi một mục ra vào bộ đệm ra, $n_{giu}$
giảm 1. Một mục xả không tạo mục ra thì trả chỗ giữ ở chu kỳ nó rời pipeline.
Sau reset, $n_{giu} = 0$ và bộ đệm ra rỗng.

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
| `PP_OBS_DEPTH` | Số mục của bộ đệm quan sát | 32 | Không nhỏ hơn số chu kỳ từ lúc lấy mục tới tầng bão hòa |

: Tham số lúc tổng hợp của khối hậu xử lý.

**Lý do.**

- Dừng cả pipeline khi đích không nhận đòi hỏi clock enable tới mọi thanh ghi,
  với fanout lớn (mục 2.3.4).
- Không bỏ được bộ đệm ra. Bộ đệm activation có lúc không nhận
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)), trong khi mục đã vào
  pipeline không giữ lại được.
- `PP_OUT_DEPTH` = 32 vì QK và PV cần một mục mỗi chu kỳ (mục 6.6). Độ sâu này đủ
  khi $D_{PP}$ của hai phép đó không quá 32 chu kỳ.

## 6.5. Ghi đích

Bộ đệm ra đưa mục ra theo đúng thứ tự vào, với bắt tay valid/ready tới đích của
mục. Bộ chọn đích tính phần tử của từng làn từ nhãn và cột, theo ý nghĩa của kết
quả xả ([mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả)).

| Phép | Đích | Phần tử của làn $m$ | Làn được ghi |
|---|---|---|---|
| V, chế độ chung, tile $j$, khối token $i$ | Bộ gom KV của KV head $j$ | Token $9i + m$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| V, chế độ tách | Bộ gom KV của KV head $g$ | Token $m - 3g$ của lượt, chiều $c$ | Làn có bit `drn_mask` bằng 1 |
| PV, token $t$ | Bộ đệm activation, vùng context | Token $t$, kênh $64m + c$ | Cả 9 làn |
| Q, K, QK, O, gate, up, down, LM head | Đích của khối theo phép | Mục 6.7 | — |

: Đích ghi theo phép.

- Bộ gom KV là bộ đệm gom một tile K hoặc V vừa xả để ghi vào KV cache theo từ
  ([mục 3.2.4](03-du-lieu-bo-nho.md#324-kv-cache)). Giá trị ghi là 8 bit thấp của
  $y_m$.
- Context được ghi nguyên 16 bit vào ô 2 byte của bộ đệm activation. 9 phần tử
  của một mục nằm ở 9 bank khác nhau, nên được ghi trong một chu kỳ.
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

Phần nhân–dịch nhận một mục mỗi chu kỳ (mục 6.2.3). Bộ gom KV và vùng context của
bộ đệm activation cũng nhận một mục mỗi chu kỳ. Vì vậy với V và PV, khối hậu xử
lý không làm mảng phải dừng. Các phép còn lại phụ thuộc tốc độ của khối theo
phép, theo yêu cầu ở mục 6.7.

Khi một khối theo phép ghi vào bộ đệm activation ở chế độ tách với $T = 2$ hoặc
3, mỗi mục cần tối đa 3 chu kỳ ghi do trùng bank. 64 mục cần tối đa 192 chu kỳ,
ít hơn 576 chu kỳ của tile, nên mảng vẫn không phải dừng.

## 6.7. Chỗ dành cho khối theo phép

Khối theo phép là phần của đường hậu xử lý tính hàm phi tuyến của phép đang xả,
ngay sau bước bão hòa. Mục này đặt các yêu cầu mà mọi khối theo phép phải thỏa,
để khi chọn thuật toán của từng khối thì không phải sửa đường chung.

Mỗi khối theo phép nhận 9 mã 16 bit sau bão hòa của một mục xả, cùng `drn_mask`,
`drn_col` và `drn_tag`. Với mỗi mục xả, nó đưa ra không quá một mục ra. Mọi khối
theo phép phải:

- Là pipeline không dừng, có độ trễ cố định theo phép, không quá 64 chu kỳ. Lý
  do: độ trễ này cộng thẳng vào các điểm chắn giữa các phép, ví dụ K và V của
  token mới phải vào KV cache trước khi QK bắt đầu.
- Báo cho tầng lấy mục ở mỗi chu kỳ là nó có nhận mục mới hay không (điều kiện 4
  ở mục 6.4). Khối nhận ít hơn một mục mỗi chu kỳ thì báo theo nhịp của nó.
- Có nhịp nhận trung bình không thấp hơn bảng dưới, để mảng không phải dừng
  (mục 6.6).
- Với QK, giữ $D_{PP}$ không quá `PP_OUT_DEPTH` (mục 6.4).
- Đặt các bảng theo layer của khối trong khối hệ số layer, từ offset 5.824
  (mục 3.1.5). Bộ nhớ trên chip của khối nằm trong phần URAM và BRAM còn lại ở
  [mục 3.6](03-du-lieu-bo-nho.md#36-tổng-dung-lượng).

| Phép | Khối theo phép | Nhịp nhận tối thiểu (mục xả mỗi chu kỳ) |
|---|------|---|
| Q | RoPE | 1/9 |
| K | RoPE, quantize KV8, ghi bộ gom KV | 1/9 |
| QK | Mặt nạ key, max của hàng, ghi bộ đệm điểm | 1 |
| O, down | Cộng residual, tổng bình phương cho RMSNorm | 1/9; down 1/24 |
| gate, up | SiLU, nhân hai nhánh | 1/9 |
| LM head | Argmax | 1/9 |
| V, PV | Không có; đi thẳng tới đích (mục 6.5) | — |

: Chỗ dành cho khối theo phép. Bộ đệm điểm giữ điểm QK của một hàng cho tới khi
biết max của hàng đó.

Nhịp 1/9 bằng 64 mục xả trong 576 chu kỳ của một tile Linear; nhịp 1/24 tương
ứng tile down 1.536 chu kỳ. RoPE ghép chiều $d$ với chiều $d + 32$ của cùng head.
Vì một tile Linear đúng bằng một head, hai mục xả của cột $d$ và $d + 32$ thuộc
cùng tile và cách nhau 32 mục.

> **Mở:** Thuật toán, độ rộng, bảng và hiện thực của từng khối theo phép: RoPE,
> quantize KV8, mặt nạ và max (đoạn Attention); cộng residual và tổng bình
> phương (đoạn RMSNorm và residual); SiLU và nhân hai nhánh (đoạn FFN); argmax
> (đoạn Embedding và argmax). Cùng các khối không nằm trên đường xả: softmax và
> chuyển điểm cho PV, RMSNorm, embedding
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 6.8. Điểm quan sát

Điểm quan sát nằm ngay sau bước bão hòa. Mọi boundary mà matmul engine tạo ra đi
qua điểm này, kể cả các boundary không được lưu
([mục 7.2](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu)). Golden số học
so các boundary đó tại đây.

- Ở chế độ gỡ lỗi, điểm quan sát chép 9 mã 16 bit sau bão hòa của mỗi mục xả
  thuộc phép được chọn, cùng `drn_mask`, `drn_col` và `drn_tag`, vào bộ đệm quan
  sát `PP_OBS_DEPTH` mục. Bộ đệm này đưa dữ liệu tới đường dump.
- Bộ đệm quan sát được giữ chỗ như bộ đệm ra (điều kiện 6 ở mục 6.4). Vì vậy khi
  đường dump chậm, đường hậu xử lý chậm theo; kết quả không đổi.
- Ngoài chế độ gỡ lỗi, điểm quan sát không chép gì và không ảnh hưởng tới đường
  hậu xử lý.

> **Mở:** Cách chọn phép và layer được quan sát, và đường từ bộ đệm quan sát ra
> DDR
> ([sườn đặc tả, phần 10](../../notes/compute_core_spec_outline.md#phần-10-quan-sát-gỡ-lỗi-và-hiệu-năng)).
