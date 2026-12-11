---
trang_thai: nháp
ngay_chot:
---

# Phần 3. Dữ liệu và bộ nhớ

## 3.0. Ý chính

Phần này xác định dữ liệu của lõi nằm ở đâu và xếp theo thứ tự nào: bố trí trong
DDR, các bộ nhớ trên chip, công thức địa chỉ, những chỗ phải đổi thứ tự dữ liệu,
và các đường chở dữ liệu giữa chúng.

- **Trọng số trong DDR.** Mỗi ma trận trọng số được chia thành các tile, mỗi
  tile là 64 hàng liền nhau của ma trận. Trong tile, mỗi từ 64 byte chứa một cột
  của tile. Đó đúng là 64 byte mà mảng nhân–cộng cần ở mỗi chu kỳ, nên lõi không
  phải đổi thứ tự trọng số.
- **Hai bản của bộ mã dùng chung.** Embedding và LM head dùng chung một bộ mã
  trọng số. Bộ mã này được lưu hai bản giống hệt về giá trị: bản theo tile cho LM
  head và bản theo hàng cho embedding.
- **Hệ số.** Mỗi cặp hệ số nhân–dịch được gói vào một từ 32 bit. Hệ số của từng
  layer được nạp vào bộ đệm hệ số trên chip trước khi layer đó chạy.
- **Bộ đệm nạp trước** gồm 3 làn BRAM, mỗi làn 96 KiB và đọc được 64 byte mỗi
  chu kỳ. Khi mỗi nhóm hàng của mảng cần một luồng trọng số riêng, nhóm $g$ đọc
  làn $g$.
- **Bộ đệm activation** gồm 9 bank URAM. Phần tử của token $t$ ở kênh $k$ nằm ở
  bank $(t + k) \bmod 9$. Nhờ vậy 9 phần tử mà mảng đọc hoặc ghi trong một chu kỳ
  nằm ở 9 bank khác nhau. Trường hợp duy nhất có trùng bank là khi ghi kết quả
  của một lượt có 2 hoặc 3 token; trường hợp đó được ghi chậm hơn mà mảng không
  phải dừng.
- **KV cache** gồm 3 bank URAM, mỗi KV head một bank. Một từ K chứa một chiều
  của 64 key liền nhau; một từ V chứa 64 chiều của một key. K và V mới được gom
  đủ một tile rồi mới ghi.
- **Tài nguyên** (ước tính, prefill 512 token): 264–282 khối URAM và 93 khối
  BRAM36, chưa gồm bộ nhớ của các khối phi tuyến.

## 3.1. Bố trí trong DDR

DDR chứa mọi dữ liệu cố định mà lõi đọc lúc chạy: trọng số, hệ số, bảng tra và
bảng mô tả model. Công cụ đóng gói trên máy tính tạo dữ liệu này; lõi tìm từng
phần dữ liệu qua bảng mô tả model. Mục này quy định từng phần dữ liệu nằm trong
DDR theo thứ tự byte nào.

### 3.1.1. Quy tắc chung

- **Địa chỉ** là địa chỉ byte của cổng bộ nhớ
  ([mục 0.2.4](00-ranh-gioi.md#024-cổng-bộ-nhớ)). Dữ liệu nhiều byte là
  little-endian: byte ở địa chỉ thấp nằm ở bit thấp.
- Một **từ** là 64 byte, bằng một lần chuyển dữ liệu của cổng bộ nhớ.
- Dữ liệu được chia thành các **mục**. Mỗi ma trận trọng số, mỗi khối hệ số và
  mỗi bảng là một mục. Bảng mô tả model ghi loại, địa chỉ và độ dài của từng mục.
- Mỗi mục bắt đầu ở địa chỉ chia hết cho 4.096 và dài bội số của 4.096 byte.
  Phần thừa ở cuối mục là byte 0.
- Công cụ đóng gói chọn thứ tự các mục trong DDR. Lõi không giả định thứ tự nào;
  nó chỉ dùng địa chỉ trong bảng mô tả.

![Một cách xếp các mục trong DDR. Thứ tự chỉ là ví dụ; địa chỉ thật của từng mục lấy từ bảng mô tả model. Bên phải là các mục của một layer cùng kích thước.](figures/build/mem_ddr_map.svg)

**Lý do căn 4 KiB.** Mỗi yêu cầu bộ nhớ của lõi phải nằm trọn trong một khối
4 KiB căn lề. Khi mọi mục bắt đầu ở ranh giới 4 KiB, DMA chia mục thành các yêu
cầu 4 KiB trọn vẹn mà không phải tính ranh giới riêng cho từng mục. Với
SmolLM2-135M, mọi ma trận và bảng đã dài đúng bội số 4 KiB, nên chỉ khối hệ số
layer phải đệm (mục 3.1.5).

### 3.1.2. Bảng mô tả model

Bảng mô tả model cho lõi biết kích thước model và vị trí của từng mục. Lõi đọc
bảng khi lệnh có `cmd_load_desc = 1` và giữ bảng trên chip
([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)). Bảng gồm hai phần.

| Phần | Nội dung |
|---|---|
| Phần đầu | Mã nhận dạng định dạng; phiên bản định dạng; phiên bản numerical contract; 7 tham số model ở [mục 1.3.2](01-tong-quan.md#132-tham-số-model); số mục; độ dài bảng |
| Danh sách mục | Mỗi mục: loại, layer (với mục thuộc một layer), địa chỉ byte, độ dài byte |

: Cấu trúc bảng mô tả model.

| Loại mục | Số mục | Định dạng |
|---|---|---|
| W của Q, K, V, O, gate, up, down | 7 mỗi layer | Mục 3.1.3 |
| Khối hệ số layer | 1 mỗi layer | Mục 3.1.5 |
| W của LM head | 1 | Mục 3.1.4 |
| Bảng hệ số LM head | 1 | Mục 3.1.4 |
| Bản embedding | 1 | Mục 3.1.4 |
| Khối hệ số toàn cục | 1 | Mục 3.1.5 |

: Các loại mục trong DDR. Với SmolLM2-135M có $30 \cdot 8 + 4 = 244$ mục.

**Lý do.** Mỗi mục được tìm qua địa chỉ của nó, nên công cụ đóng gói được tự do
xếp các mục, và thêm một loại dữ liệu mới chỉ thêm một loại mục.

> **Mở:** Mã hóa của bảng (độ rộng từng trường, mã loại mục) và các kiểm tra khi
> đọc bảng chốt ở phần 8. Loại mục cho bảng của các khối phi tuyến và cho vùng
> ghi được thêm ở các đoạn sau
> ([sườn đặc tả, phần 3](../../notes/compute_core_spec_outline.md#phần-3-dữ-liệu-và-bộ-nhớ)).

### 3.1.3. Trọng số decoder

Ở mỗi chu kỳ của một tile, mỗi nhóm hàng của mảng nhận byte thứ $k$ của 64 hàng
liền nhau của W ([mục 4.6.1](04-matmul-os-g.md#461-nguồn-và-thứ-tự-đọc)). Layout
dưới đây đặt đúng 64 byte đó vào một từ, nên DMA chỉ việc đọc tuần tự.

Ma trận W của một Linear có $n_{out}$ hàng (đầu ra) và $K$ cột (kênh vào).
$K$ cũng là số chu kỳ của một tile. **Tile $j$** gồm 64 hàng
$64j \ldots 64j + 63$; số 64 bằng số cột của mảng.

- Các tile của một ma trận nằm liền nhau theo $j$ tăng dần.
- Trong tile $j$, **từ $k$** ($k = 0 \ldots K - 1$) chứa cột $k$ của tile:
  byte $n$ của từ là $W[64j + n,\ k]$.

Vì vậy phần tử $W[o, i]$ nằm ở

$$
A_W + 64K \lfloor o/64 \rfloor + 64 i + (o \bmod 64),
$$

với $A_W$ là địa chỉ của mục. Ví dụ: Q có $K = 576$; phần tử $W[130, 5]$ thuộc
tile 2, từ 5, byte 2, ở $A_W + 73.728 + 320 + 2 = A_W + 74.050$.

![Layout một tile W. (a) Tile $j$ là 64 hàng liên tiếp của W. (b) Cột $k$ của tile là 64 byte, mỗi byte của một hàng. (c) Trong DDR, tile là $K$ từ liền nhau, từ $k$ là cột $k$. Công cụ đóng gói làm phép chuyển vị trong tile này.](figures/build/mem_w_tile.svg)

| Ma trận | $n_{out} \times K$ | Số tile | Byte mỗi tile | Byte |
|---|---|---|---|---|
| Q, O | $576 \times 576$ | 9 | 36.864 | 331.776 |
| K, V | $192 \times 576$ | 3 | 36.864 | 110.592 |
| gate, up | $1.536 \times 576$ | 24 | 36.864 | 884.736 |
| down | $576 \times 1.536$ | 9 | 98.304 | 884.736 |

: Trọng số của một layer, tổng 3.538.944 byte. Mọi tile dài bội số 4.096 byte.

- Mọi ma trận dùng thứ tự kênh vào gốc. Kênh vào của O là $k = 64h + d$ (head
  $h$, chiều $d$), không xếp lại.
- gate và up là hai mục riêng. Thứ tự đọc tile của chúng do lịch chạy quy định
  ([mục 4.8.1](04-matmul-os-g.md#481-linear)).

**Lý do.**

- Layout theo tile cho mỗi chu kỳ đúng một từ DDR, nên lõi không cần khối chuyển
  vị trọng số.
- Ba tile mà ba nhóm dùng cùng lúc ở chế độ tách không được xen nhau trong DDR.
  Khi prefill, mảng dùng một tile cho mọi khối token rồi mới sang tile kế. Nếu
  tile xen nhau thì DMA hoặc phải đọc 1 từ bỏ 2 từ, mất burst, hoặc phải giữ cả
  ba tile trong bộ đệm nạp trước: với down là $3 \times 96$ KiB, cộng thêm ba tile
  kế.
- gate và up để riêng vì prefill và decode đọc tile của chúng theo hai thứ tự
  khác nhau. Mỗi tile là các yêu cầu 4 KiB trọn vẹn, nên DMA nhảy giữa hai mục
  không tốn gì.

### 3.1.4. Bộ mã W dùng chung: LM head và embedding

Embedding và LM head dùng chung một bộ mã $qW$ gồm $49.152 \times 576$ mã signed
8 bit (numerical contract). LM head đọc bộ mã theo tile như một Linear; embedding
đọc một hàng cho mỗi token. Bộ mã được lưu thành hai mục.

**Bản LM head** theo layout ở mục 3.1.3, với $n_{out} = 49.152$ và $K = 576$:
768 tile, 28.311.552 byte.

**Bản embedding** gồm 49.152 bản ghi 640 byte; bản ghi của hàng $v$ nằm ở
$A_E + 640 v$:

| Byte | Nội dung |
|---|---|
| 0–575 | $qW[v, i]$, $i = 0 \ldots 575$ |
| 576–579 | Từ hệ số đổi hàng $v$ sang scale của residual (định dạng ở mục 3.1.5) |
| 580–639 | 0 |

: Bản ghi embedding. Tổng 31.457.280 byte.

Một bản ghi có thể vắt qua ranh giới 4 KiB và khi đó cần hai yêu cầu. Ví dụ:
bản ghi $v = 6$ nằm ở $A_E + 3.840 \ldots A_E + 4.479$, vắt qua $A_E + 4.096$;
bản ghi $v = 7$ nằm ở $A_E + 4.480 \ldots A_E + 5.119$, trọn trong một khối.

**Bảng hệ số LM head** gồm 49.152 từ hệ số; từ của hàng $o$ nằm ở $A_{LC} + 4o$
và đổi logit của hàng $o$ về scale logit chung. Bảng dài 196.608 byte. Mỗi hàng
cần hệ số riêng vì mỗi hàng của bộ mã có scale riêng (numerical contract).

Công cụ đóng gói phải tạo cả hai bản từ cùng một tensor mã và kiểm tra hai bản
bằng nhau từng byte.

**Lý do.** Trong bản theo tile, 576 byte của hàng $v$ nằm rải trong 576 từ của
tile $\lfloor v/64 \rfloor$. Nếu chỉ có bản này, mỗi token phải đọc cả tile
36 KiB rồi nhặt một byte trong mỗi từ. Với bản theo hàng, mỗi token chỉ đọc
640 byte gồm cả hệ số của hàng. Ước tính ở băng thông S2: prefill 512 token đọc
0,33 MB thay vì 18,9 MB, nhanh hơn 1,09–1,41 ms. Giá phải trả là 30 MiB DDR
trong 2 GiB. Giá trị số không đổi vì hai bản cùng mã.

### 3.1.5. Hệ số

Khối hậu xử lý dùng các cặp nhân–dịch $(M, s)$
([mục 2.3.3](02-so-hoc.md#233-nhândịch)). Các cặp được gói thành từ hệ số và
xếp thành khối theo layer.

**Từ hệ số** dài 32 bit:

| Bit | Trường |
|---|---|
| [24:0] | $M$, bù hai 25 bit |
| [31:25] | $s$, bù hai 7 bit |

: Từ hệ số.

Định dạng này chứa được cả hai lớp hệ số của mục 2.3.3: $M$ unsigned 16 bit
hoặc signed 25 bit, và $s$ trong khoảng $-11 \ldots 34$. Công cụ đóng gói phải từ
chối hệ số nằm ngoài miền của từ. Ví dụ:

- $M = 40.000$, $s = 27$: từ `0x3600_9C40`.
- $M = -9.000.000$, $s = -3$: từ `0xFB76_ABC0`.

**Khối hệ số layer.** Mỗi layer có một khối 9.216 từ (36 KiB). Các bảng nằm liền
nhau theo thứ tự dưới đây; offset của một bảng bằng tổng số từ của các bảng đứng
trước.

| Bảng | Số từ | Từ thứ $i$ là hệ số của | Offset (từ) |
|---|---|---|---|
| Đầu ra Q | 576 | Kênh ra $i$ | 0 |
| Đầu ra K | 192 | Kênh ra $i$ | 576 |
| Đầu ra V (vào V cache) | 192 | Kênh ra $i$ | 768 |
| Đầu ra O | 576 | Kênh ra $i$ | 960 |
| Đầu ra gate | 1.536 | Kênh ra $i$ | 1.536 |
| Đầu ra up | 1.536 | Kênh ra $i$ | 3.072 |
| Đầu ra down | 576 | Kênh ra $i$ | 4.608 |
| Context sau PV | 576 | Head $h$, chiều $d$, với $i = 64h + d$ | 5.184 |
| Điểm QK | 9 | Head $i$ | 5.760 |

: Các bảng hệ số của khối hệ số layer dùng cho requant khi xả.

Mỗi bảng bắt đầu ở một offset chia hết cho 64. Từ đệm giữa hai bảng bằng 0. Lý
do: bộ đệm hệ số chia bank theo đoạn 64 từ (mục 3.2.5), và cách chia đó chỉ cấp
đủ hệ số mỗi chu kỳ khi mỗi tile 64 kênh nằm trọn trong một đoạn.

> **Mở:** Các bảng của khối phi tuyến (tích hai nhánh FFN 1.536 từ, gamma của hai
> RMSNorm, các hệ số vô hướng của RoPE, softmax, RMSNorm và residual, bảng PWL
> của SiLU) được nối từ offset 5.824 ở các đoạn sau. Tổng ước tính khoảng 8.640
> từ cộng các từ đệm, nằm trong 9.216 từ của khối
> ([sườn đặc tả, phần 3](../../notes/compute_core_spec_outline.md#phần-3-dữ-liệu-và-bộ-nhớ)).

**Khối hệ số toàn cục** chứa các bảng dùng chung cho mọi layer: ROM RoPE, bảng
tra của RMSNorm và softmax, gamma của final RMSNorm. Lõi đọc khối này ngay sau
bảng mô tả model, khi lệnh có `cmd_load_desc = 1`, và giữ nó qua các lệnh.

> **Mở:** Nội dung và layout của khối hệ số toàn cục (các đoạn sau).

Không có hệ số smoothing riêng cho đầu vào Linear: smoothing đã nằm trong hệ số
của khối tạo ra đầu vào đó (numerical contract).

**Lý do.**

- Một định dạng cho cả hai lớp hệ số giúp khối hậu xử lý chỉ cần một cách tách
  trường. Mỗi cặp chiếm 4 byte thay vì 5 byte khi lưu $M$ và $s$ riêng.
- Hệ số được nạp theo layer thay vì giữ hết trên chip. Giữ hết cần khoảng
  1,4 MiB, tức khoảng 46 URAM, trong khi URAM là tài nguyên chật nhất (mục 3.6).
  Đổi lại, mỗi token decode đọc thêm $30 \cdot 36.864 + 196.608 = 1.302.528$ byte,
  làm decode chậm thêm khoảng 1% (ước tính).

### 3.1.6. Vùng ghi

> **Mở:** Layout vùng ghi dump và logits trong DDR, và ai cấp địa chỉ cho vùng
> này (đoạn Embedding và argmax; phần 10).

### 3.1.7. Công cụ đóng gói

Công cụ đóng gói chạy trên máy tính, ngoài lõi. Lõi đặt cho nó các yêu cầu sau:

- **Đầu vào:** bộ mã W và bộ hệ số của phiên bản numerical contract đang dùng.
- **Đầu ra:** mọi mục theo mục 3.1.1–3.1.5, cùng bảng mô tả model.
- **Kiểm tra trước khi ghi:** hai bản của bộ mã dùng chung bằng nhau từng byte;
  mọi hệ số vừa định dạng từ hệ số; mọi mục căn 4 KiB.

> **Mở:** Cách đánh phiên bản định dạng và công cụ, cùng với mã hóa bảng mô tả
> (phần 8).

## 3.2. Bộ nhớ trên chip

### 3.2.1. Danh sách

Các bộ nhớ trên chip được dựng từ hai loại khối nhớ của FPGA (AMD UG573):

- **BRAM36:** khối 36 Kb. Ở dạng $512 \times 72$, khối có một cổng đọc và một
  cổng ghi độc lập, mỗi cổng 72 bit mỗi chu kỳ.
- **URAM288:** khối 288 Kb, cố định $4.096 \times 72$ bit, có hai cổng; mỗi
  cổng đọc hoặc ghi một từ mỗi chu kỳ. URAM ghi được riêng từng byte.

Mỗi từ 72 bit gồm 64 bit dữ liệu và 8 bit chẵn lẻ. Các bộ nhớ ở phần này chỉ
dùng 64 bit dữ liệu.

| Bộ nhớ | Nội dung | Tài nguyên | Đọc | Ghi | Mục |
|---|---|---|---|---|---|
| Bộ đệm nạp trước | W của Linear và LM head | 72 BRAM36 | Bộ cấp cạnh trên: 1 từ (chế độ chung) hoặc 3 từ (chế độ tách) mỗi chu kỳ | DMA: 1 từ mỗi chu kỳ | 3.2.2 |
| Bộ đệm activation | Đầu vào Linear, Q, context, product | 72–90 URAM (ước tính) | Bộ cấp cạnh trái: 9 phần tử mỗi chu kỳ | Khối hậu xử lý: 9 phần tử mỗi chu kỳ | 3.2.3 |
| KV cache | K, V của mọi vị trí đã tính | 192 URAM | Bộ cấp cạnh trên: 3 từ mỗi chu kỳ | Bộ gom KV: 1 từ mỗi bank mỗi chu kỳ | 3.2.4 |
| Bộ gom KV | Một tile K hoặc V mỗi KV head, đệm đôi | 3.456 byte, thanh ghi hoặc LUTRAM | Đường ghi KV | Khối hậu xử lý | 3.2.4 |
| Bộ đệm hệ số | Khối hệ số của layer đang chạy và layer kế | 18 BRAM36 | Khối hậu xử lý: tối đa 9 từ mỗi chu kỳ | DMA | 3.2.5 |
| Bộ đệm hệ số LM head | Hệ số của các vòng LM head sắp xả | 3 BRAM36 | Khối hậu xử lý: 3 từ mỗi chu kỳ | DMA | 3.2.5 |
| Khối hệ số toàn cục | Mục 3.1.5 | Mở | Khối dùng bảng | DMA | 3.2.5 |

: Các bộ nhớ trên chip của phần này.

> **Mở:** Bộ nhớ của các khối phi tuyến: residual và tổng bình phương của
> RMSNorm; bộ đệm điểm QK và toán hạng xác suất của PV; ROM RoPE; bộ đệm SiLU;
> trạng thái argmax, logits và bộ đệm hàng embedding (các đoạn sau).

### 3.2.2. Bộ đệm nạp trước

Bộ đệm nạp trước giữ trọng số mà DMA đã đọc từ DDR cho tới khi bộ cấp cạnh trên
dùng. Mỗi chu kỳ, bộ đệm phải:

- **Ở chế độ chung** (một luồng trọng số cho cả mảng; Linear khi $T \ge 4$): đọc
  1 từ, và cho đọc lại cùng một tile $\lceil T/9 \rceil$ lần, mỗi khối token một
  lần.
- **Ở chế độ tách** (mỗi nhóm một luồng; Linear khi $T \le 3$ và LM head): đọc
  3 từ, mỗi nhóm một từ của tile riêng.
- Nhận 1 từ từ DMA.

**Cấu trúc.**

- Bộ đệm có 3 **làn**. Mỗi làn là một bộ nhớ rộng 512 bit với một cổng đọc và
  một cổng ghi riêng.
- Một làn gồm 24 BRAM36 dạng $512 \times 72$: 8 khối cạnh nhau × 3 hàng. Khối $i$
  của mỗi hàng giữ byte $8i \ldots 8i + 7$ của từ. Hàng $r$ giữ các từ
  $512r \ldots 512r + 511$, và bộ chọn ở đầu ra lấy hàng theo hai bit cao của
  địa chỉ.
- Một làn chứa 1.536 từ = 96 KiB. Cả bộ đệm có 288 KiB, 72 BRAM36
  (`PREFETCH_BYTES`, [mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp)).

![Bộ đệm nạp trước. Trên: một làn gồm 24 BRAM36. Dưới: (a) ở chế độ tách, làn $g$ chỉ chứa trọng số của nhóm $g$, ba làn đọc cùng vị trí; (b) ở chế độ chung, ba làn nối thành một vòng, giữ tile đang dùng lại và tile đang nạp.](figures/build/mem_prefetch_lanes.svg)

**Chế độ tách.** Ở vòng $p$, nhóm $g$ dùng tile $3p + g$.

- Làn $g$ chỉ chứa trọng số của tile mà nhóm $g$ dùng, và chỉ cấp cho nhóm $g$.
- DMA ghi mẩu 4 KiB (64 từ) thứ $r$ của tile $3p + g$ vào làn $g$. Ba mẩu thứ $r$
  của ba tile nằm ở cùng vị trí trong ba làn.
- Ba làn có chung vị trí đọc $q$ ($0 \ldots 1.535$, quay vòng). Nhóm $g$ đọc từ
  $q$ của làn $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ, theo độ lệch nhóm
  ([mục 4.4.3](04-matmul-os-g.md#443-thời-điểm)).

**Chế độ chung.**

- Ba làn nối thành một vòng 4.608 từ: vị trí $a$ nằm ở làn $\lfloor a/1.536
  \rfloor$, từ $a \bmod 1.536$ của làn đó.
- Tile $j$ chiếm $K$ vị trí liền nhau trên vòng. Mảng đọc lại tile từ vị trí đầu
  của nó cho mỗi khối token. Chỗ của tile chỉ được giải phóng sau lần đọc cuối.
- Trong lúc đó DMA ghi tile kế vào phần khác của vòng. Đọc và ghi cùng một làn
  trong cùng chu kỳ không xung đột, vì mỗi làn có cổng đọc và cổng ghi riêng.
- Ví dụ: tile down đang dùng lại chiếm trọn làn 0; tile down kế được ghi vào
  làn 1; làn 2 cho DMA nạp trước thêm một tile.

Thời điểm DMA được ghi vào một phần của làn và mức đầy của bộ đệm được quy định
ở [phần 5](05-dma.md).

**Lý do.**

- Chế độ tách cần 3 lần đọc mỗi chu kỳ, mà mỗi BRAM chỉ có một cổng đọc. Vì vậy
  ba luồng phải nằm ở ba bộ nhớ khác nhau. Cho mỗi nhóm một làn riêng bảo đảm
  không xung đột với mọi thứ tự ghi của DMA.
- Không rải từ $w$ vào phần nhớ $w \bmod 8$: một tile có 576 từ, chia hết cho 8,
  nên từ $k$ của ba tile liền nhau luôn rơi vào cùng một phần nhớ.
- Mỗi làn 96 KiB vì tile lớn nhất (down) dài đúng 96 KiB. Prefill cần giữ tile
  đang dùng cộng tile kế; decode cần ít nhất khoảng 105 KiB để đuổi kịp sau lúc
  mảng ngừng nhận trọng số (S2,
  [mục 0.3](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt)).
  Ba làn phải bằng nhau và mỗi làn lớn theo bước 32 KiB (một hàng BRAM), nên
  không chia được 256 KiB. 288 KiB được chọn thay vì 192 KiB để prefill còn một
  làn dư.

### 3.2.3. Bộ đệm activation

Bộ đệm activation giữ các tensor activation mà mảng đọc ở cạnh trái hoặc khối
hậu xử lý ghi sau khi xả. Mỗi chu kỳ, bộ cấp cạnh trái cần 9 phần tử và khối hậu
xử lý ghi tối đa 9 phần tử, theo những hình dạng khác nhau tùy phép.

Một tensor activation là một bảng $T$ hàng × $K$ cột: hàng là token $t$ của lượt
($0 \ldots T - 1$), cột là kênh $k$. Với Q và context, kênh $k = 64h + d$ là
chiều $d$ của head $h$.

| Phép | Truy cập | Các phần tử trong một chu kỳ |
|---|---|---|
| Linear, chế độ chung | Ghi khi xả | 9 token $9i \ldots 9i + 8$, cùng kênh ra $k$ |
| Linear, chế độ chung | Đọc | 9 token $9i \ldots 9i + 8$, cùng kênh vào $k$ |
| Linear, chế độ tách | Ghi khi xả | $T$ token, mỗi token 3 kênh $64(3p + g) + c$, $g = 0, 1, 2$ |
| Linear tách, LM head | Đọc | $T$ token, cùng kênh $k$ |
| QK | Đọc Q | 1 token $t$, 9 head ở cùng chiều $d$ |
| PV | Ghi context khi xả | 1 token $t$, 9 head ở cùng chiều $c$ |

: Các kiểu truy cập bộ đệm activation.

**Bank và địa chỉ.** Bộ đệm có 9 **bank**. Mỗi bank là một cột URAM288 ghép theo
chiều sâu, với cổng A để đọc và cổng B để ghi. Phần tử (token $t$, kênh $k$) của
một tensor nằm ở

$$
b(t, k) = (t + k) \bmod 9, \qquad a(t, k) = A_0 + \lfloor t/9 \rfloor \cdot K + k,
$$

với $b$ là bank, $a$ là địa chỉ phần tử trong bank, và $A_0$ là địa chỉ gốc của
vùng chứa tensor, như nhau ở cả 9 bank.

**Ô phần tử.** Một từ URAM chứa nhiều phần tử; mỗi phần tử chiếm một **ô**:

- Vùng có dữ liệu tới 8 bit: ô 1 byte, $S = 8$ ô mỗi từ. Ô $s$ là byte $s$.
- Vùng có dữ liệu 9–16 bit: ô 2 byte, $S = 4$ ô mỗi từ. Ô $s$ là byte $2s$ và
  $2s + 1$. Giá trị 12 bit được lưu mở rộng dấu thành 16 bit.
- Phần tử ở địa chỉ $a$ nằm ở từ $\lfloor a/S \rfloor$, ô $a \bmod S$. $A_0$ chia
  hết cho $S$.
- Mỗi lần ghi chỉ bật cho phép ghi ở các byte của ô đó.

![Ô phần tử trong một từ URAM: 4 ô 2 byte hoặc 8 ô 1 byte trong 64 bit dữ liệu; 8 bit chẵn lẻ không dùng.](figures/build/mem_act_slot.svg)

Ví dụ: tensor đầu vào Linear có $K = 576$, $A_0 = 0$. Phần tử $t = 20$, $k = 100$
nằm ở bank $120 \bmod 9 = 3$, địa chỉ $2 \cdot 576 + 100 = 1.252$, tức từ 313,
ô 0.

![Bank của từng phần tử với $b = (t + k) \bmod 9$. Hàng là token $t = 0 \ldots 8$; cột là kênh $k$ của head 0, 1, 2. Khung vàng: Linear chế độ chung đọc 9 token ở kênh 2. Ô xanh lục: QK đọc token 4 ở chiều 2; ba head vẽ được rơi vào bank 6, 7, 8.](figures/build/mem_act_bank.svg)

**Vì sao 9 phần tử nằm ở 9 bank khác nhau.** Cộng cùng một hằng số vào 9 số khác
nhau $0 \ldots 8$ rồi lấy dư cho 9 vẫn cho 9 số khác nhau. Lập luận cho từng kiểu
truy cập:

- **9 token cùng kênh** (Linear chung): $t = 9i + m$ với $m = 0 \ldots 8$, nên
  $b = (m + k) \bmod 9$. Với $k$ cố định, 9 giá trị $m$ cho 9 bank.
- **9 head của một token** (QK, PV): $k = 64h + d$. Vì $64 = 7 \cdot 9 + 1$ nên
  $64h \bmod 9 = h \bmod 9$, và $b = (t + d + h) \bmod 9$. Với $t$, $d$ cố định,
  9 giá trị $h$ cho 9 bank.
- **Chế độ tách, $T = 1$:** $b = (3p + c + g) \bmod 9$, nên 3 nhóm $g$ cho 3 bank.
- **Chế độ tách, $T = 2, 3$:** thêm token $r$, nên $b = (3p + c + r + g) \bmod 9$.
  Các cặp $(r, g)$ có cùng $r + g$ trùng bank, tối đa 3 phần tử một bank. Đây là
  trường hợp duy nhất có trùng bank.

**Đọc.** Bộ đệm đưa ra 9 phần tử đã xếp theo hàng: phần tử thứ $m$ là toán hạng
của hàng (hoặc làn cấp) $m$ của bộ cấp cạnh trái
([mục 4.5](04-matmul-os-g.md#45-bộ-cấp-cạnh-trái)).

- Phần tử của hàng $m$ nằm ở bank $(m + \rho) \bmod 9$. Ở Linear (chung, tách) và
  LM head, $\rho = k \bmod 9$; ở QK, $\rho = (t + d) \bmod 9$. Vì vậy phía đọc chỉ
  cần một **bộ xoay** 9 làn, xoay theo $\rho$.
- Ở Linear và LM head, cả 9 bank đọc cùng địa chỉ $a$.
- Ở QK, bank $b$ chứa head $h_b = (b - t - d) \bmod 9$, nên mỗi bank tự tính địa
  chỉ $A_0 + \lfloor t/9 \rfloor \cdot 576 + 64 h_b + d$.

**Ghi.** Khối hậu xử lý gửi tối đa 9 phần tử mỗi lần, mỗi phần tử kèm $(t, k)$, với
bắt tay valid/ready. Một **bộ chọn $9 \times 9$** đưa mỗi phần tử tới bank
$b(t, k)$ với địa chỉ $a(t, k)$.

- Khi mỗi bank nhận tối đa một phần tử, mọi phần tử được ghi trong một chu kỳ.
- Khi nhiều phần tử trùng bank (chế độ tách, $T = 2, 3$), bộ đệm ghi chúng trong
  tối đa 3 chu kỳ và giữ `ready = 0` tới khi xong. Một tile có 64 mục xả và dài ít
  nhất 576 chu kỳ, nên việc ghi xong trong tối đa 192 chu kỳ. FIFO xả giữ các mục
  chờ, và mảng không phải dừng
  ([mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)).

![Đường đọc và ghi của bộ đệm activation: bộ chọn $9 \times 9$ phía ghi, bộ xoay 9 làn phía đọc, và khối sinh địa chỉ cho từng bank.](figures/build/mem_act_path.svg)

**Các vùng.** Mỗi tensor chiếm một vùng, có cùng $A_0$ ở cả 9 bank. Mỗi bank cần
$\lceil T/9 \rceil \cdot K / S$ từ cho một vùng.

| Tensor | $K$ | Dữ liệu | Ô | Từ mỗi bank ($T = 512$) | Ghi khi | Đọc bởi |
|---|---|---|---|---|---|---|
| Đầu vào Linear | 576 | Signed 12 | 2 byte | 8.208 | RMSNorm xong | Q, K, V, gate, up, LM head |
| Q | 576 | Signed 8 | 1 byte | 4.104 | Xả Q | QK |
| Context | 576 | Signed 12 | 2 byte | 8.208 | Xả PV | O |
| Product | 1.536 | Signed 12 | 2 byte | 21.888 | Xả up | down |

: Các vùng của bộ đệm activation trong phạm vi matmul engine. Độ rộng dữ liệu
theo numerical contract.

Ví dụ ước tính dung lượng ở $T = 512$: đỉnh rơi vào pha FFN, khi residual
(8.208 từ, ô 2 byte), đầu vào Linear và product cùng sống, tổng 38.304 từ mỗi
bank, tức 10 URAM288 theo chiều sâu, 90 URAM cho 9 bank. Nếu không lưu đầu vào
Linear thì còn 30.096 từ, 8 URAM theo chiều sâu, 72 URAM.

> **Mở:** Residual nằm trong bộ đệm này hay ở bộ nhớ riêng, có lưu đầu vào Linear
> hay tính RMSNorm trên đường cấp, cách cấp $A_0$ cho từng vùng và số URAM theo
> chiều sâu của mỗi bank (đoạn RMSNorm và residual, đoạn FFN).

**Lý do.**

- Không chia bank theo token ($b = t \bmod 9$). Cách đó hợp với Linear nhưng dồn
  9 phần tử của QK và PV vào một bank. Muốn sửa phải dùng từ 9 phần tử và xếp lại
  kênh của Q, context và cột của $W_O$ theo thứ tự $9d + h$. Bank lệch phục vụ mọi
  kiểu truy cập với thứ tự kênh gốc.
- Ô 1 hoặc 2 byte thay vì xếp khít phần tử 12 bit. PV và decode ghi từng phần tử
  lẻ; nếu xếp khít, hai phần tử kề nhau dùng chung một byte và mỗi lần ghi phải
  đọc lại từ cũ. Giá phải trả là dữ liệu 12 bit chiếm 2 byte, tức thêm khoảng 1/3
  dung lượng.

### 3.2.4. KV cache

KV cache giữ K và V của mọi vị trí đã tính, ở cả 30 layer, qua các lệnh. Bộ cấp
cạnh trên đọc nó cho QK và PV; đường xả của Linear K và Linear V ghi vào nó.

Trong mục này, $\ell$ là layer ($0 \ldots 29$), $g$ là KV head ($0 \ldots 2$),
$p$ là vị trí ($0 \ldots 511$), $d$ là chiều ($0 \ldots 63$), và khối key
$b = \lfloor p/64 \rfloor$ là 64 vị trí liền nhau.

**Bố trí.**

- KV cache có 3 bank. Bank $g$ chứa KV head $g$ của mọi layer. Mỗi từ dài 64 byte.
- **Từ K** $(\ell, b, d)$ ở địa chỉ $1.024\,\ell + 64b + d$: byte $n$ là
  $K[64b + n,\ d]$ của head $g$, layer $\ell$.
- **Từ V** $(\ell, p)$ ở địa chỉ $1.024\,\ell + 512 + p$: byte $n$ là $V[p,\ n]$.
- Mỗi layer chiếm 1.024 từ: 8 khối key × 64 chiều cho K, 512 vị trí cho V. Mỗi
  bank có 30.720 từ, địa chỉ 15 bit.
- **Vật lý:** mỗi bank gồm 8 URAM288 cạnh nhau (URAM $i$ giữ byte $8i \ldots
  8i + 7$) × 8 URAM288 theo chiều sâu (32.768 từ), tức 64 URAM. Cả KV cache dùng
  192 URAM.

![Layout của một bank KV. Một từ K chứa cùng một chiều của 64 key liền nhau; một từ V chứa 64 chiều của một key.](figures/build/mem_kv_layout.svg)

Ví dụ: layer 2, KV head 1, vị trí 70, chiều 5. Phần tử K nằm ở bank 1, địa chỉ
$2.048 + 64 + 5 = 2.117$, byte 6. Phần tử V nằm ở bank 1, địa chỉ
$2.048 + 512 + 70 = 2.630$, byte 5.

**Đọc.** Ở chu kỳ $d$ của khối key $b$, QK đọc từ K $(\ell, b, d)$; ở chu kỳ $l$,
PV đọc từ V $(\ell, l)$. Ba bank đọc song song qua cổng A, với độ trễ đọc cố
định.

**Ghi.** Khối hậu xử lý đưa ra K (sau requant, RoPE và quantize KV8) và V (sau
requant vào V cache) theo từng mục xả. Mỗi mục là một chiều $c$ của các token
trong tile. Ở chế độ chung, tile $j$ của Linear K hoặc V là KV head $j$ và hàng
$m$ là token $9i + m$. Ở chế độ tách, hàng $m = 3g + r$ là head $g$, token $r$.

- **Bộ gom KV.** Mỗi bank có một bộ gom đệm đôi. Mỗi nửa giữ một tile: 9 token ×
  64 chiều × 8 bit = 576 byte. Khối hậu xử lý ghi chiều $c$ của các token hợp lệ
  vào nửa đang gom. Sau mục xả cuối của tile ($c = 63$), nửa đó được ghi ra bank
  trong khi nửa kia gom tile kế.
- **Ghi một tile K:** với $d = 0 \ldots 63$, và với mỗi khối key $b$ chứa vị trí
  của token hợp lệ, theo $b$ tăng dần: ghi từ K $(\ell, b, d)$, đặt giá trị của
  token ở vị trí $p$ vào byte $p \bmod 64$, chỉ bật cho phép ghi ở các byte đó.
- **Ghi một tile V:** với mỗi token hợp lệ theo thứ tự tăng dần: ghi nguyên từ V
  $(\ell, p)$.
- Mỗi bank ghi một từ mỗi chu kỳ qua cổng B. Hàng có `drn_mask = 0` không được
  ghi.

Số lần ghi mỗi tile: K cần 64 lần ghi nếu mọi vị trí của tile thuộc một khối
key, hoặc 128 lần nếu chúng vắt qua hai khối. V cần một lần ghi cho mỗi token. Ví
dụ với $L_{prev} = 0$: khối token 6 có vị trí $54 \ldots 62$, thuộc khối key 0,
nên K cần 64 lần ghi. Khối token 7 có vị trí $63 \ldots 71$; với mỗi $d$, K ghi
byte 63 của từ $(\ell, 0, d)$ và byte $0 \ldots 7$ của từ $(\ell, 1, d)$, tổng
128 lần ghi. Decode chỉ có một vị trí, nên K luôn cần đúng 64 lần ghi.

Tối đa 128 lần ghi mất 128 chu kỳ, trong khi tile kế của Linear K hoặc V dài ít
nhất 576 chu kỳ. Vì vậy một nửa bộ gom luôn ghi xong trước khi nửa kia cần được
gom lại.

KV cache báo **ghi xong** khi cả hai nửa của ba bộ gom đều trống và lần ghi cuối
đã vào URAM. K và V của mọi token trong lượt phải ghi xong trước khi QK của lượt
bắt đầu ([mục 4.8.2](04-matmul-os-g.md#482-qk)). Vị trí chưa ghi không cần xóa: QK
đưa 0 vào cột của key không hợp lệ, và PV chỉ đọc vị trí nhỏ hơn $L$.

> **Mở:** RoPE nằm trên làn xả, với bộ trễ 32 giá trị để có cặp chiều
> $(d, d + 32)$, hay trong bộ gom, khi bộ gom giữ giá trị trước RoPE (đoạn
> Attention). Layout và các lần ghi ở trên không đổi theo lựa chọn này.

**Lý do.**

- Mỗi KV head một bank vì QK và PV đọc 3 head trong cùng một chu kỳ.
- K được lưu chuyển vị vì mỗi chu kỳ QK cần một chiều của 64 key liền nhau. Mỗi
  token đọc lại K của mọi vị trí trước nó, còn K của một vị trí chỉ được ghi một
  lần, nên layout ưu tiên phía đọc. Phía ghi tốn tối đa 128 chu kỳ mỗi tile và
  nằm trong thời gian của tile kế.
- Từ V cần 64 chiều của một token, mà đường xả đưa ra một chiều mỗi chu kỳ, nên V
  bắt buộc phải gom. Gom cả K giúp mỗi bank chỉ ghi tối đa một từ mỗi chu kỳ qua
  một cổng, thay vì hai từ trong cùng chu kỳ khi các vị trí vắt qua hai khối key.

### 3.2.5. Bộ đệm hệ số

**Bộ đệm hệ số layer** có hai nửa, mỗi nửa giữ một khối hệ số layer 9.216 từ
(36 KiB).

- Layer $\ell$ dùng một nửa trong suốt layer đó. Trong lúc layer $\ell$ chạy, DMA
  nạp khối hệ số của layer $\ell + 1$ vào nửa kia.
- Một nửa chỉ được ghi đè sau khi layer dùng nó đã xong.
- Mỗi mục xả, khối hậu xử lý cần: 1 từ ở Linear chế độ chung (kênh $64j + c$),
  3 từ ở Linear chế độ tách (kênh $64(3p + g) + c$), 9 từ ở PV (kênh $64h + c$,
  $h = 0 \ldots 8$), và 9 từ không đổi trong cả tile ở QK.

**Bank.** Bộ đệm hệ số layer chia thành 9 bank, mỗi bank đọc một từ mỗi chu kỳ.
Gọi $i$ là chỉ số của từ trong khối hệ số layer và $j = \lfloor i/64 \rfloor$ là
**đoạn** 64 từ chứa nó. Từ $i$ của nửa $h$ nằm ở

$$
b = j \bmod 9, \qquad a = 1.024\,h + 64 \lfloor j/9 \rfloor + (i \bmod 64),
$$

với $b$ là bank và $a$ là địa chỉ trong bank.

- Khối hệ số có 144 đoạn, mỗi bank giữ 16 đoạn, tức 1.024 từ, của mỗi nửa.
  $a$ rộng 11 bit và là phép ghép bit $\{h,\ \lfloor j/9 \rfloor[3{:}0],\ i[5{:}0]\}$.
- Mỗi bank gồm 2 BRAM36 ở dạng $1.024 \times 36$, mỗi khối giữ một nửa. Cả bộ đệm
  dùng 18 BRAM36.
- Mọi bảng bắt đầu ở offset chia hết cho 64 (mục 3.1.5), nên các đoạn liền nhau
  nằm ở các bank liền nhau. Ở chế độ tách, 3 từ của một mục xả nằm ở 3 đoạn liền
  nhau; ở PV, 9 từ nằm ở 9 đoạn liền nhau, head $h$ ở bank $h$. Vì vậy chúng luôn
  ở các bank khác nhau.
- 9 từ của bảng điểm QK cùng nằm ở đoạn 90, tức bank 0. Khối hậu xử lý chép
  chúng ra thanh ghi trước khi dùng
  ([mục 6.3.2](06-hau-xu-ly.md#632-thanh-ghi-hệ-số-qk)).

Ví dụ: từ 5.445 (context, head 4, chiều 5) của nửa 1 thuộc đoạn 85, nằm ở bank
$85 \bmod 9 = 4$, địa chỉ $1.024 + 64 \cdot 9 + 5 = 1.605$.

**Lý do.** Chia theo đoạn 64 từ thay vì theo từng từ ($b = i \bmod 9$, như bộ
đệm activation) giúp PV và chế độ tách không cần bộ xoay, và địa chỉ chỉ là phép
ghép bit. Giá phải trả là bảng điểm QK cần 9 thanh ghi. Chép nguyên khối hệ số
cho mỗi làn thì tốn 162 BRAM36.

**Bộ đệm hệ số LM head** là một vòng 3.072 từ, gồm 3 **ngăn** 1.024 từ. Mỗi ngăn
giữ đúng một yêu cầu đọc DMA 4 KiB của bảng hệ số LM head (mục 3.3.1); yêu cầu
$r$ được ghi vào ngăn $r \bmod 3$. Từ $n$ của bảng, tức hệ số của hàng $n$ của
bộ từ vựng, nằm ở vị trí $q = n \bmod 3.072$, bank $\lfloor q/64 \rfloor \bmod 3$,
địa chỉ $64 \lfloor q/192 \rfloor + (q \bmod 64)$.

- Mỗi bank giữ 1.024 từ trong một BRAM36 dạng $1.024 \times 36$; cả bộ đệm dùng
  3 BRAM36.
- Mục xả ở vòng $p$, cột $c$ cần hệ số của hàng $192p + 64g + c$ cho nhóm
  $g = 0, 1, 2$. Hàng này nằm ở bank $g$, nên 3 từ của một mục xả đọc được trong
  một chu kỳ.
- Hai bộ đếm điều khiển vòng: $W$ là số yêu cầu đã ghi xong vào bộ đệm, $F$ là
  số ngăn đã dùng xong. DMA chỉ ghi yêu cầu $r$ khi $r < F + 3$. Khối hậu xử lý
  chỉ lấy mục xả của vòng $p$ khi $192(p + 1) \le 1.024\,W$.
- Từ cuối của mỗi ngăn có chỉ số $n$ với $n \bmod 64 = 63$, nên được đọc ở cột
  63 của một vòng. Các vòng xả theo thứ tự tăng dần, nên khi mục xả đó qua tầng
  đọc hệ số, cả ngăn đã dùng xong và $F$ tăng 1.
- $W$ và $F$ về 0 khi bắt đầu LM head của mỗi lượt.

Ví dụ: vòng 5 dùng từ $960 \ldots 1.151$, thuộc yêu cầu 0 và 1, nên chỉ được xả
khi $W \ge 2$. Từ 1.023, từ cuối của ngăn 0, được đọc ở cột 63 của vòng 5; sau
đó $F = 1$ và DMA được ghi yêu cầu 3 vào ngăn 0.

**Lý do.** Mỗi ngăn bằng một yêu cầu 4 KiB, nên luồng hệ số LM head dùng cùng
kích thước yêu cầu với mọi luồng đọc DDR khác. Một bộ đệm đôi 2 × 192 từ trên
LUTRAM không tốn BRAM, nhưng buộc DMA phát yêu cầu 768 byte và tách yêu cầu khi
vắt qua ranh giới 4 KiB.

> **Mở:** Thời điểm DMA phát các yêu cầu hệ số LM head (phần 5).

**Khối hệ số toàn cục** được giữ trên chip từ lúc đọc bảng mô tả model cho tới
lần đọc bảng kế tiếp. Hệ số đổi hàng embedding sang residual đến cùng bản ghi
embedding (mục 3.1.4), không qua bộ đệm hệ số.

## 3.3. Sinh địa chỉ

Mục này cho công thức địa chỉ của từng luồng và độ rộng bộ đếm. Mọi phép nhân
trong công thức đều nhân với hằng số, nên được hiện thực bằng bộ đếm cộng dồn
hoặc ghép bit, không cần bộ nhân.

### 3.3.1. Đọc DDR

| Luồng | Yêu cầu thứ $r$ | Độ dài | Thứ tự phát |
|---|---|---|---|
| W, tile $j$ của mục ở $A_W$ | $A_W + 64K \cdot j + 4.096\, r$, $r = 0 \ldots 64K/4.096 - 1$ | 64 từ | Chế độ chung: $j$ tăng dần, trong tile $r$ tăng dần. Chế độ tách: ở vòng $p$, với mỗi $r$ phát tile $3p$, $3p + 1$, $3p + 2$ |
| Khối hệ số layer $\ell$ ở $A_C(\ell)$ | $A_C(\ell) + 4.096\, r$, $r = 0 \ldots 8$ | 64 từ | $r$ tăng dần |
| Bảng hệ số LM head ở $A_{LC}$ | $A_{LC} + 4.096\, r$, $r = 0 \ldots 47$ | 64 từ | $r$ tăng dần, theo tiến độ LM head |
| Bản ghi embedding $v$ | $A_E + 640 v$ | 10 từ; tách thành 2 yêu cầu nếu vắt qua ranh giới 4 KiB | Theo thứ tự token |

: Yêu cầu đọc DDR. Độ dài tính bằng từ 64 byte.

![Thứ tự DMA phát yêu cầu đọc W. Mỗi ô là một yêu cầu 4 KiB, số trong ô là thứ tự phát. (a) Chế độ chung đọc tile nối tiếp. (b) Chế độ tách luân phiên ba tile; mẩu của tile $3p + g$ vào làn $g$.](figures/build/mem_dma_order.svg)

- Ví dụ chế độ tách: Q ở vòng $p = 1$ dùng tile 3, 4, 5. Ba yêu cầu đầu ở
  $A_W + 110.592$, $A_W + 147.456$ và $A_W + 184.320$; yêu cầu thứ tư ở
  $A_W + 114.688$.
- Ví dụ embedding: bản ghi $v = 6$ bắt đầu ở $A_E + 3.840$. Yêu cầu thứ nhất là
  4 từ ở $A_E + 3.840$; yêu cầu thứ hai là 6 từ ở $A_E + 4.096$.
- Độ rộng: $j < 768$ (10 bit), $r < 24$ (5 bit), $v < 49.152$ (16 bit).
  $640v = 512v + 128v$.

> **Mở:** Địa chỉ đọc bảng mô tả model và khối hệ số toàn cục (phần 8).

### 3.3.2. Bộ đệm nạp trước

- **Chế độ tách:** vị trí $q$ rộng 11 bit, quay vòng $0 \ldots 1.535$. Từ $q$ nằm
  ở hàng $\lfloor q/512 \rfloor$, từ $q \bmod 512$ của hàng, ở cả ba làn.
- **Chế độ chung:** vị trí $a$ rộng 13 bit, quay vòng $0 \ldots 4.607$. Bộ đếm giữ
  riêng số làn ($a$ chia 1.536) và vị trí trong làn, nên không cần phép chia.
- Mỗi lần đọc lại tile, vị trí đọc quay về vị trí đầu của tile.

### 3.3.3. Bộ đệm activation

- Bộ đếm $t$ rộng 9 bit, $k$ rộng 11 bit. Bộ điều khiển giữ riêng
  $i = \lfloor t/9 \rfloor$ (6 bit) và $t \bmod 9$, và cộng dồn $i \cdot K$ khi
  $i$ tăng.
- Số xoay $\rho$ và số bank được giữ bằng bộ đếm modulo 9.
- Địa chỉ phần tử $a$ rộng $\lceil \log_2(S \cdot 4.096 \cdot D) \rceil$ bit, với
  $D$ là số URAM288 theo chiều sâu của mỗi bank.

### 3.3.4. KV cache

Vì $1.024 = 2^{10}$ và $64 = 2^6$, địa chỉ KV là phép ghép bit:

| Từ | Địa chỉ 15 bit |
|---|---|
| K $(\ell, b, d)$ | $\{\ell[4{:}0],\ 0,\ b[2{:}0],\ d[5{:}0]\}$ |
| V $(\ell, p)$ | $\{\ell[4{:}0],\ 1,\ p[8{:}0]\}$ |

: Địa chỉ KV cache. $b = p[8{:}6]$; byte của vị trí $p$ trong từ K là $p[5{:}0]$.

## 3.4. Chuyển vị

Mục này liệt kê mọi chỗ thứ tự dữ liệu được tạo ra khác thứ tự nơi dùng cần, và
nơi đổi thứ tự.

| Dữ liệu | Thứ tự tạo ra hoặc lưu gốc | Thứ tự nơi dùng cần | Đổi ở đâu |
|---|---|---|---|
| W decoder, W LM head | Theo hàng $[out, in]$ | Mỗi từ là byte $k$ của 64 hàng | Công cụ đóng gói (mục 3.1.3) |
| Bộ mã W cho embedding | Theo hàng | Một hàng liền | Công cụ đóng gói tạo bản theo hàng (mục 3.1.4) |
| Đầu ra Linear sang Linear kế, Q sang QK, context sang O | Mỗi mục xả là một cột của 9 hàng | Theo kiểu đọc của phép sau | Không đổi; bank lệch phục vụ cả hai (mục 3.2.3) |
| K | Mỗi mục xả là một chiều của các token | Mỗi từ là một chiều của 64 key | Bộ gom KV, ghi theo byte (mục 3.2.4) |
| V | Mỗi mục xả là một chiều của các token | Mỗi từ là 64 chiều của một token | Bộ gom KV, ghi nguyên từ (mục 3.2.4) |
| Cột của $W_O$ | Thứ tự kênh gốc | Thứ tự kênh gốc | Không đổi |

: Các chỗ đổi thứ tự dữ liệu.

> **Mở:** Cặp chiều $(d, d + 32)$ của RoPE (đoạn Attention).

## 3.5. Các đường vận chuyển

Bảng dưới liệt kê các đường chở dữ liệu của phần này. Băng thông DDR duy trì là
44,7–57,7 byte mỗi chu kỳ ở 300 MHz (S2, S3).

| Đường | Độ rộng | Prefill ($T = 512$) | Decode | Điều khiển |
|---|---|---|---|---|
| DDR → bộ đệm nạp trước | 512 bit | Trung bình $64 / \lceil T/9 \rceil$ byte mỗi chu kỳ, tức 1,1 | Toàn bộ băng thông DDR | DMA |
| Bộ đệm nạp trước → bộ cấp cạnh trên | 512 hoặc 1.536 bit | 64 byte mỗi chu kỳ | 192 byte mỗi chu kỳ | Matmul engine |
| KV cache → bộ cấp cạnh trên | $3 \times 512$ bit | 192 byte mỗi chu kỳ trong QK, PV | Như prefill | Matmul engine |
| Bộ đệm activation → bộ cấp cạnh trái | 9 phần tử | 9 phần tử mỗi chu kỳ | $T$ phần tử mỗi chu kỳ | Matmul engine |
| Khối hậu xử lý → bộ đệm activation | 9 phần tử | Tối đa 9 phần tử mỗi chu kỳ | Tối đa 3 phần tử mỗi chu kỳ | Khối hậu xử lý |
| Khối hậu xử lý → bộ gom KV → KV cache | 9 byte vào, 1 từ ra mỗi bank | Tối đa 128 từ mỗi tile | Tối đa 128 từ mỗi tile | Khối hậu xử lý, KV cache |
| DDR → bộ đệm hệ số | 512 bit | 36 KiB mỗi layer | 36 KiB mỗi layer | DMA |
| Bộ đệm hệ số → khối hậu xử lý | 1, 3 hoặc 9 từ hệ số | Mỗi mục xả | Mỗi mục xả | Khối hậu xử lý |
| DDR → bộ đệm hệ số LM head | 512 bit | 192 KiB mỗi lượt | 192 KiB mỗi token | DMA |
| DDR → bản ghi embedding | 512 bit | 640 byte mỗi token | 640 byte | DMA |

: Các đường vận chuyển của phần này.

Mỗi token decode đọc từ DDR 134.479.872 byte trọng số, 1.302.528 byte hệ số và
640 byte embedding, tổng 135.783.040 byte.

> **Mở:** Đường điểm QK sang softmax và sang bộ cấp cạnh trái của PV, đường
> residual, đường ghi dump và logits, đường đọc bảng mô tả và khối hệ số toàn cục
> (các đoạn sau).

## 3.6. Tổng dung lượng

| Bộ nhớ | URAM288 | BRAM36 | Ghi chú |
|---|---|---|---|
| Bộ đệm nạp trước | 0 | 72 | 288 KiB |
| Bộ đệm activation | 72–90 | 0 | Ước tính ở $T = 512$ |
| KV cache | 192 | 0 | 5,625 MiB dữ liệu |
| Bộ đệm hệ số layer | 0 | 18 | 9 bank × 2 |
| Bộ đệm hệ số LM head | 0 | 3 | Vòng 3.072 từ |
| Bộ gom KV | 0 | 0 | 3.456 byte thanh ghi hoặc LUTRAM |
| Tổng phần đã xác định | 264–282 | 93 | |
| Ngân sách một SLR (S4) | $\approx$ 320 | $\approx$ 720 | |

: Tài nguyên bộ nhớ của phần này.

URAM là tài nguyên chật nhất: sau phần này còn khoảng 38–56 khối cho bộ nhớ của
các khối phi tuyến.

> **Mở:** Khối hệ số toàn cục và bộ nhớ của các khối phi tuyến (các đoạn sau).
