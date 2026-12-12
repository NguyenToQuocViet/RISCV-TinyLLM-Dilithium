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
| Đọc hệ số | Đọc 1, 3 hoặc 9 từ hệ số, hoặc lấy thanh ghi hệ số QK; chọn hệ số cho từng làn | 6.3 |
| Nhân–dịch, bão hòa | 9 bản nhân–dịch; bão hòa về S8, S12 hoặc S16 theo phép | 6.2 |
| Khối theo phép | Hàm phi tuyến của phép đang xả. Phép không có khối theo phép thì đi thẳng | 6.7 |
| Bộ đệm ra | FIFO `PP_OUT_DEPTH` mục, giữ mục đã tính xong tới khi đích nhận | 6.4 |
| Chọn đích | Tính địa chỉ đích từ nhãn và cột; ghi vào đích | 6.5 |

: Các tầng của đường hậu xử lý.

Từ đọc hệ số đến hết khối theo phép, pipeline
[không dừng](02-so-hoc.md#234-hiện-thực-các-phép-tính-nền). $D_{PP}$ là
số chu kỳ từ khi lấy mục xả đến khi mục tương ứng vào bộ đệm ra.
Độ trễ này cố định cho từng phép.

> **Mở:** Danh sách cổng, mã hóa nhãn và máy trạng thái của tầng lấy mục
> ([sườn đặc tả, phần 9](../../notes/compute_core_spec_outline.md#phần-9-giao-diện-giữa-các-khối-bên-trong)).

## 6.2. Nhân–dịch khi xả

### 6.2.1. Phép tính

Tổng signed 32 bit $a_m$ có scale của tích hai toán hạng. Với hệ số
$(M_m, s_m)$ của làn $m$ ở mục 6.3, mã đầu ra là

$$
y_m = \mathrm{sat}_F\big(\mathrm{requant}(a_m;\ M_m, s_m)\big)
$$

Mỗi kết quả chỉ [nhân–dịch có làm tròn](02-so-hoc.md#233-nhândịch) rồi
[bão hòa](02-so-hoc.md#232-bão-hòa) một lần (numerical contract).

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
Cả đường nhận được một mục xả mỗi chu kỳ, kể cả khi QK xả liên tục.

## 6.3. Cấp hệ số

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

: Nguồn hệ số theo [cách chia bank](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số).
Mỗi tile 64 kênh chiếm một đoạn 64 từ. Các đoạn liên tiếp nằm ở các bank liên tiếp.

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

Chín hệ số QK nằm cùng bank. Khối giữ chúng trong 9 thanh ghi 32 bit
kèm số layer. Sau reset, số layer không hợp lệ.

Nếu số layer chưa hợp lệ hoặc khác layer của mục QK sắp lấy, tầng lấy mục
phải nạp lại hệ số trước khi đưa mục vào pipeline. Trong 9 chu kỳ liên tiếp,
tầng này không lấy mục xả nào, đọc 9 từ theo thứ tự vào thanh ghi
$0 \ldots 8$ và cập nhật số layer.

### 6.3.3. Hệ số chưa sẵn sàng

- **Bộ đệm hệ số layer:** layer $\ell$ dùng nửa $\ell \bmod 2$. Mục xả của
  layer $\ell$ chỉ được lấy khi nửa đó đã chứa khối hệ số của layer $\ell$.
- **Bộ đệm hệ số LM head:** mục xả của vòng $p$ chỉ được lấy khi các từ hệ số
  của vòng đó đã được ghi, theo quy tắc ở mục 3.2.5.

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

- [Bộ gom KV](03-du-lieu-bo-nho.md#324-kv-cache) nhận 8 bit thấp của $y_m$.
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

Bộ gom KV và vùng context đều nhận được một mục mỗi chu kỳ. Với V và PV,
khối hậu xử lý không làm mảng dừng. Các phép khác phụ thuộc mục 6.7.

Khi một khối theo phép ghi vào bộ đệm activation ở chế độ tách với $T = 2$ hoặc
3, mỗi mục cần tối đa 3 chu kỳ ghi do trùng bank. 64 mục cần tối đa 192 chu kỳ,
ít hơn 576 chu kỳ của tile, nên mảng vẫn không phải dừng.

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

RoPE ghép chiều $d$ và $d + 32$ của cùng head. Hai cột ở cùng tile,
cách nhau 32 mục xả.

Các cận sau suy ra từ [miền mã](02-so-hoc.md#22-biểu-diễn-số) của
numerical contract 1.1, trước khi chọn cách hiện thực từng hàm.

- Với điểm QK S8, hiệu giữa điểm hợp lệ lớn nhất và một điểm hợp lệ cùng hàng
  nằm trong $[0,255]$, cần 8 bit không dấu.
- Với vector residual S16, mỗi bình phương không vượt $2^{30}$.
  Tổng 576 bình phương không vượt $576 \cdot 2^{30} < 2^{40}$, cần
  40 bit không dấu. Cộng chính xác trước khi đổi scale.
- Tích hai mã S12 của SiLU và up nằm trong $[-2048 \cdot 2047, 2048^2]$,
  cần 24 bit có dấu trước khi nhân–dịch và bão hòa về S12.

> **Mở:** Khi chọn thuật toán và bảng của từng khối, xác định cận và độ rộng
> từng biến trung gian theo [mục 2.5](02-so-hoc.md#25-cận-và-tràn-số).
> Các khối còn mở trên đường xả gồm RoPE, lượng tử hóa KV8, mặt nạ và max
> (đoạn Attention), cộng residual và tổng bình phương (đoạn RMSNorm và
> residual), SiLU và nhân hai nhánh (đoạn FFN), argmax (đoạn Embedding và
> argmax). Các khối ngoài đường xả gồm softmax và chuyển điểm cho PV,
> RMSNorm, embedding
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 6.8. Điểm quan sát

Golden số học so mọi boundary do matmul engine tạo ra ngay sau bão hòa,
kể cả [tensor không lưu](07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu).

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
