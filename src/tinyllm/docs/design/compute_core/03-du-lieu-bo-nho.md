---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 3. Dữ liệu và bộ nhớ

## 3.1. Bố trí trong DDR

### 3.1.1. Quy tắc chung

- Địa chỉ tính bằng byte, thứ tự little-endian. Với
  [cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ) 512 bit, một từ DDR là 64 byte.
- Mỗi ma trận trọng số, khối hệ số hoặc bảng là một **mục**. Địa chỉ đầu
  và độ dài đều là bội số 4.096 byte. Đệm 0 ở cuối nếu thiếu.
- Công cụ đóng gói chọn thứ tự các mục. Lõi chỉ dùng địa chỉ trong bảng mô tả.

![Ví dụ bố trí DDR và kích thước các mục trong một layer.](figures/build/mem_ddr_map.svg)

### 3.1.2. Bảng mô tả model

Lõi nạp và giữ bảng theo [lệnh](00-ranh-gioi.md#022-cổng-lệnh).

| Phần | Nội dung |
|---|---|
| Phần đầu | Mã nhận dạng định dạng; phiên bản định dạng; 7 tham số model ở [mục 1.3.2](01-tong-quan.md#132-tham-số-model); số mục; độ dài bảng |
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

Bảng của RoPE, softmax, RMSNorm và SiLU nằm trong khối hệ số toàn cục và khối hệ
số layer (mục 3.1.5), không cần loại mục riêng. Vùng ghi logits không phải là mục;
địa chỉ của nó nằm trong lệnh (mục 3.1.6).

Bảng dài 4 KiB. Định dạng, thứ tự bản ghi, kiểm tra và bộ nhớ tra địa chỉ
theo [mục 8.2](08-bo-dieu-phoi.md#82-bảng-mô-tả-model).

### 3.1.3. Trọng số decoder

W có $n_{out}$ hàng đầu ra và $K$ cột kênh vào. Tile $j$ gồm 64 hàng
$64j \ldots 64j + 63$ và cấp đủ $K$ chu kỳ cho mảng.

- Xếp các tile liền nhau theo $j$ tăng dần, không xen từ giữa các tile.
- Trong tile $j$, **từ $k$** ($k = 0 \ldots K - 1$) chứa cột $k$ của tile:
  byte $n$ của từ là $W[64j + n,\ k]$.

Vì vậy phần tử $W[o, i]$ nằm ở

$$
A_W + 64K \lfloor o/64 \rfloor + 64 i + (o \bmod 64),
$$

với $A_W$ là địa chỉ của mục. Ví dụ với ma trận O có $K = 576$, phần tử $W[130, 5]$ thuộc
tile 2, từ 5, byte 2, ở $A_W + 73.728 + 320 + 2 = A_W + 74.050$.

![Công cụ đóng gói chuyển vị từng tile W để một cột nằm trọn trong một từ DDR.](figures/build/mem_w_tile.svg)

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
- **Q và K xếp lại hàng trong mỗi head.** Tile $j$ của Q hoặc K là head $j$.
  Hàng thứ $c$ của tile, ứng với cột $c$ của mảng, là hàng $64j + \pi(c)$ của W
  gốc, với $\pi(2i) = i$ và $\pi(2i + 1) = i + 32$, $i = 0 \ldots 31$
  ([mục 6.9.1](06-hau-xu-ly.md#691-ghép-cặp-bằng-hoán-vị)). Công thức địa chỉ ở
  trên áp cho W đã xếp lại: $W[64j + \pi(c),\ k]$ nằm ở byte $c$ của từ $k$ trong
  tile $j$. Ví dụ, hàng gốc 97 của K là chiều 33 của KV head 1; vì
  $\pi(3) = 33$, hàng này nằm ở byte 3 của các từ trong tile 1.
- V, O, gate, up và down giữ thứ tự hàng gốc.

### 3.1.4. Bộ mã W dùng chung: LM head và embedding

Embedding và LM head dùng chung một bộ mã $qW$ gồm $49.152 \times 576$ mã
signed 8 bit (numerical contract). Công cụ đóng gói tạo hai bản từ cùng
một tensor. Các mã tương ứng phải giống nhau từng byte. Mỗi bản chiếm một mục DDR riêng.

**LM head** dùng 768 tile theo mục 3.1.3 với $K = 576$, tổng 28.311.552 byte.

**Bản embedding** gồm 49.152 bản ghi 640 byte; bản ghi của hàng $v$ nằm ở
$A_E + 640 v$:

| Byte | Nội dung |
|---|---|
| 0–575 | $qW[v, i]$, $i = 0 \ldots 575$ |
| 576–579 | Từ hệ số đổi mã của hàng $v$ sang mã S8 của đầu ra embedding (định dạng ở mục 3.1.5) |
| 580–639 | 0 |

: Bản ghi embedding. Tổng 31.457.280 byte.

Lõi đọc một bản ghi mỗi token. Nếu bản ghi vượt ranh giới 4 KiB,
DMA tách thành hai yêu cầu. Ví dụ, bản ghi $v = 6$ chiếm byte
3.840–4.479 tính từ $A_E$ (hai yêu cầu ở mục 3.3.1), còn $v = 7$ chiếm
byte 4.480–5.119 (một yêu cầu).

**Bảng hệ số LM head** gồm 49.152 từ hệ số; từ của hàng $o$ nằm ở $A_{LC} + 4o$
và đổi logit từ scale riêng của hàng về scale chung. Bảng dài 196.608 byte.

### 3.1.5. Hệ số

Một **từ hệ số** 32 bit chứa một [cặp nhân–dịch](02-so-hoc.md#233-nhândịch).

| Bit | Trường |
|---|---|
| [24:0] | $M$, bù hai 25 bit |
| [31:25] | $s$, bù hai 7 bit |

: Từ hệ số.

Trường $M$ chứa được cả unsigned 16 bit và signed 25 bit. Trường $s$ biểu diễn
được $-64 \ldots 63$. Từng khối giới hạn số dịch theo mục 2.6.3. Ví dụ đóng gói hai lớp hệ số như sau.

- $M = 40.000$, $s = 27$: từ `0x3600_9C40`.
- $M = -9.000.000$, $s = -3$: từ `0xFB76_ABC0`.

**Khối hệ số layer** dài 11.264 từ (44 KiB). Các bảng xếp nối tiếp
theo thứ tự dưới đây. Offset tính bằng từ kể từ đầu khối. 9.216 từ đầu được nạp
vào [bộ đệm hệ số layer](#325-bộ-đệm-hệ-số); 2.048 từ cuối là bảng SiLU, được
nạp vào [bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu) của khối FFN.

| Bảng | Số từ | Từ thứ $i$ là hệ số của | Offset (từ) |
|---|---|---|---|
| Đầu ra Q | 576 | Kênh ra $64h + \pi(c)$, với $i = 64h + c$ (mục 3.1.3) | 0 |
| Đầu ra K | 192 | Như Q | 576 |
| Đầu ra V (vào V cache) | 192 | Kênh ra $i$ | 768 |
| Đầu ra O | 576 | Kênh ra $i$ | 960 |
| Đầu ra gate | 1.536 | Kênh ra $i$ | 1.536 |
| Đầu ra up | 1.536 | Kênh ra $i$ | 3.072 |
| Đầu ra down | 576 | Kênh ra $i$ | 4.608 |
| Context sau PV | 576 | Head $h$, chiều $d$, với $i = 64h + d$ | 5.184 |
| Hệ số theo head | 21 | $i = 0 \ldots 8$: điểm QK của query head $i$; $9 \ldots 17$: Q sau RoPE của query head $i - 9$; $18 \ldots 20$: K sau RoPE của KV head $i - 18$ | 5.760 |
| Bảng mũ softmax | 288 | Không phải từ hệ số: byte $n$ của từ $32h + q$ là $T_h[4q + n]$, $q = 0 \ldots 31$ | 5.824 |
| Gamma của RMSNorm trước attention | 576 | Kênh $i$ | 6.144 |
| Gamma của RMSNorm trước FFN | 576 | Kênh $i$ | 6.720 |
| Hệ số vô hướng của RMSNorm và residual | 6 | $i = 0, 1$: đổi tổng bình phương của RMSNorm trước attention, trước FFN; $2, 3$: nhánh trái, nhánh phải của phép cộng sau attention; $4, 5$: như vậy cho phép cộng sau FFN | 7.296 |
| Hệ số tích FFN | 1.536 | Kênh $i$ của tích, cũng là kênh vào $i$ của down | 7.360 |
| Bảng SiLU | 2.048 | Không phải từ hệ số: bit [15:0] là $Y_\ell[2i]$, bit [31:16] là $Y_\ell[2i + 1]$; mỗi mã S12 được mở rộng dấu thành 16 bit | 9.216 |

: Các bảng của khối hệ số layer. Mọi từ, trừ bảng mũ và bảng SiLU, là từ hệ
số. Bảng mũ là $T_h$ của softmax ([mục 6.10](06-hau-xu-ly.md#610-softmax)). Gamma
và hệ số vô hướng dùng ở [mục 6.11](06-hau-xu-ly.md#611-cộng-residual) và
[mục 6.12](06-hau-xu-ly.md#612-rmsnorm); hệ số tích và bảng SiLU dùng ở
[mục 6.13](06-hau-xu-ly.md#613-ffn).

Mỗi bảng bắt đầu ở offset chia hết cho 64. Đệm 0 giữa hai bảng, gồm từ
8.896…9.215. Mỗi tile 64 kênh phải nằm trọn trong một đoạn 64 từ (mục 3.2.5).

**Khối hệ số toàn cục** chứa các bảng dùng chung cho mọi layer. Lõi đọc khối
này ngay sau bảng mô tả model, khi lệnh có `cmd_load_desc = 1`, và giữ nó qua
các lệnh. Mỗi từ dài 32 bit; offset tính bằng từ kể từ đầu khối.

| Bảng | Số từ | Nội dung từ thứ $i$ | Offset (từ) |
|---|---|---|---|
| $\Omega$ của RoPE | 32 | Bit [25:0] là $\Omega_i$; các bit khác bằng 0 | 0 |
| $\tau$ của RoPE | 257 | Bit [16:0] là $\tau_i$; các bit khác bằng 0 | 64 |
| Bit sửa của RoPE | 1.024 | Bit $2e$ là $\beta_C$ và bit $2e + 1$ là $\beta_S$ của cặp $n = 16i + e$, $e = 0 \ldots 15$, với $n = 32p + j$ | 384 |
| Nút R192 | 193 | Bit [13:0] là $v_i$; các bit khác bằng 0 | 1.408 |
| Gamma của RMSNorm cuối | 576 | Từ hệ số của kênh $i$ | 1.664 |
| Hệ số vô hướng của RMSNorm | 2 | $i = 0$: từ hệ số đổi tổng bình phương của RMSNorm cuối; $i = 1$: bit [23:0] là mã epsilon $\varepsilon$, các bit khác bằng 0 | 2.240 |

: Các bảng của khối hệ số toàn cục. Định nghĩa của ba bảng RoPE ở
[mục 6.9.2](06-hau-xu-ly.md#692-tạo-c-và-s), của các bảng RMSNorm ở
[mục 6.12](06-hau-xu-ly.md#612-rmsnorm).

Mỗi bảng bắt đầu ở offset chia hết cho 64. Đệm 0 giữa hai bảng. Khối dài
2.242 từ.

Không đóng gói hệ số smoothing riêng cho đầu vào Linear ([mục 2.2](02-so-hoc.md#22-biểu-diễn-số)).

### 3.1.6. Vùng ghi logits

Khi lệnh có `cmd_logits_en` = 1 ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)), lõi
ghi logits của token cuối vào $n_V$ byte liên tiếp, bắt đầu từ địa chỉ
$A_{LG}$ = `cmd_logits_addr`. Byte $v$ là mã S8 bù hai của logit token $v$, ở thang
logits chung của đầu ra LM head.

- Vùng không có phần đầu, không đệm. Với SmolLM2-135M, vùng dài 49.152 byte.
- $A_{LG}$ căn theo `MEM_DW/8`; không cần căn 4 KiB.
- Vùng không là mục của bảng mô tả model. Phần mềm cấp phát vùng và không đặt nó
  chồng lên bảng mô tả hay bất kỳ mục nào.

Ví dụ, logit của token 1.000 là byte $A_{LG} + 1.000$; mã `0xF6` là $-10$.

### 3.1.7. Công cụ đóng gói

Từ W và hệ số của phiên bản số học đang dùng, công cụ trên máy tính tạo
các mục theo 3.1.1–3.1.5 và bảng mô tả model. Trước khi ghi, công cụ phải
kiểm tra căn lề 4 KiB, đối chiếu từng byte mã W giữa hai bản ở mục 3.1.4,
từ chối hệ số không vừa từ 32 bit và kiểm tra [cận dữ liệu nạp](02-so-hoc.md#25-cận-và-tràn-số).

Với attention, công cụ còn phải:

- Xếp lại hàng W và bảng hệ số đầu ra của Q, K theo $\pi$ (mục 3.1.3 và bảng
  khối hệ số layer ở trên).
- Từ chối bộ tham số không dùng RoPE 16 bit ($D_C = 32.767$).
- Sinh ba bảng RoPE và kiểm bộ tạo C, S tái tạo đúng mọi mã của ROM RoPE trong
  bộ tham số ([mục 6.9.2](06-hau-xu-ly.md#692-tạo-c-và-s)). Sai một mã thì từ chối.
- Kiểm hệ số sau RoPE có $s$ trong 15…16
  ([mục 6.9.4](06-hau-xu-ly.md#694-đổi-thang-về-s8)) và bảng mũ có
  $T_h[0] = 255$ ở mọi head và mọi layer.

Với R192 và SiLU, công cụ đối chiếu kết quả sau giải mã bảng với bộ mã
gốc theo [mục 2.5](02-so-hoc.md#25-cận-và-tràn-số). Từ chối nếu sai một mã.

Với FFN và embedding, công cụ còn phải kiểm hệ số tích có $s$ trong 20…27
([mục 6.13.1](06-hau-xu-ly.md#6131-phép-tính)) và từ hệ số trong bản ghi
embedding có $s$ trong 15…18 ([mục 6.14.1](06-hau-xu-ly.md#6141-phép-tính)). Cả
hai loại có $M$ thuộc lớp đổi scale và bit [24:16] bằng 0. Sai một hệ số thì từ
chối.

Với residual và RMSNorm, công cụ còn phải:

- Tạo hệ số căn nhánh với $g = 8$ bit lẻ
  ([mục 6.11.1](06-hau-xu-ly.md#6111-phép-tính)).
- Kiểm $s$ của hệ số căn nhánh trái trong 1…15, nhánh phải trong 6…18, hệ số
  gamma trong 15…32 và hệ số đổi tổng bình phương trong −6…19
  ([mục 6.11.1](06-hau-xu-ly.md#6111-phép-tính),
  [mục 6.12](06-hau-xu-ly.md#612-rmsnorm)). Sai một hệ số thì từ chối.

Công cụ ghi bảng theo [mục 8.2.1](08-bo-dieu-phoi.md#821-định-dạng-trong-ddr),
sắp bản ghi theo địa chỉ và kiểm các khoảng không tràn, không chồng lấp
trước khi xuất.

## 3.2. Bộ nhớ trên chip

### 3.2.1. Danh sách

Các bộ nhớ trên chip được dựng từ hai loại khối nhớ của FPGA (AMD UG573):

- **BRAM36:** khối 36 Kb. Ở dạng $512 \times 72$, khối có một cổng đọc và một
  cổng ghi độc lập, mỗi cổng 72 bit mỗi chu kỳ.
- **URAM288:** khối 288 Kb, cố định $4.096 \times 72$ bit, có hai cổng; mỗi
  cổng đọc hoặc ghi một từ mỗi chu kỳ. URAM ghi được riêng từng byte.

Mỗi từ 72 bit gồm 64 bit dữ liệu và 8 bit chẵn lẻ. Các bộ nhớ ở phần này chỉ
dùng 64 bit dữ liệu.

| Bộ nhớ | Dữ liệu giữ trên chip | Đọc | Ghi |
|---|---|---|---|
| Nạp trước (3.2.2) | W của Linear và LM head | Bộ cấp cạnh trên | DMA |
| Activation (3.2.3) | Residual, đầu vào Linear, Q, context, mã SiLU và tích FFN | Bộ cấp cạnh trái, khối RMSNorm; khối residual và khối FFN qua cổng B | Hậu xử lý, khối RMSNorm, khối ghi embedding |
| KV cache (3.2.4) | K, V của mọi vị trí đã tính | Bộ cấp cạnh trên | Bộ gom KV |
| Bộ gom KV (3.2.4) | Một tile K hoặc V mỗi KV head, đệm đôi | Đường ghi KV | Hậu xử lý |
| Hệ số layer (3.2.5) | Layer đang chạy và layer kế | Hậu xử lý | DMA |
| Hệ số LM head (3.2.5) | Các vòng LM head sắp xả | Hậu xử lý | DMA |
| Hệ số toàn cục (3.1.5) | Bảng dùng chung cho mọi layer: ba bảng RoPE, bảng R192, gamma và hệ số của RMSNorm cuối | Khối dùng bảng | DMA |
| Bộ đệm điểm ([6.10.1](06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm)) | Điểm QK của một token, 9 head | Khối tạo E | Khối QK |
| Bảng mũ ([6.10.2](06-hau-xu-ly.md#6102-khối-tạo-e)) | Bảng mũ của layer đang chạy | Khối tạo E | Khối hậu xử lý, chép từ bộ đệm hệ số layer |
| FIFO E ([6.10.2](06-hau-xu-ly.md#6102-khối-tạo-e)) | Giá trị $E$ chờ bộ cấp cạnh trái | Bộ cấp cạnh trái | Khối tạo E |
| Bảng tổng bình phương ([6.11.3](06-hau-xu-ly.md#6113-bảng-tổng-bình-phương)) | $Q_t$ của mọi token của lượt | Khối RMSNorm | Khối residual, khối ghi embedding |
| Bảng $(u, e)$ ([6.12.1](06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa)) | Hệ số chuẩn hóa của mọi token của lượt | Bước 2 của khối RMSNorm | Bước 1 của khối RMSNorm |
| Bảng SiLU ([6.13.3](06-hau-xu-ly.md#6133-bảng-silu)) | Bảng SiLU của layer đang chạy và layer kế | Khối FFN | DMA |
| Bộ đệm bản ghi ([6.14.2](06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi)) | Bản ghi embedding của hai token | Khối ghi embedding | DMA |
| Bộ đệm logits ([6.15.2](06-hau-xu-ly.md#6152-ghi-logits)) | Logits của hai vòng LM head | DMA | Khối argmax |
| Bảng địa chỉ | Số trang của các mục theo [mục 8.2.2](08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DMA | Bộ điều phối |
| Bộ đệm chuyển độ rộng ([5.6](05-dma.md#56-bộ-đệm-chuyển-độ-rộng)) | Dữ liệu đọc của bảng mô tả, các khối hệ số và bảng hệ số LM head, chờ xả | Bộ xả của DMA | DMA |

: Cổng đọc và ghi theo bộ nhớ. Băng thông ở mục 3.5, tài nguyên ở mục 3.6.

### 3.2.2. Bộ đệm nạp trước

Bộ đệm có 3 làn 512 bit. Mỗi làn có một cổng đọc và một cổng ghi độc lập.
Mỗi chu kỳ, bộ đệm phải nhận được một từ từ DMA trong khi mảng đọc một từ
(chế độ chung) hoặc ba từ (chế độ tách).

- Một làn gồm 16 BRAM36 dạng $512 \times 72$: 8 khối cạnh nhau × 2 hàng. Khối $i$
  của mỗi hàng giữ byte $8i \ldots 8i + 7$ của từ. Hàng $r$ giữ các từ
  $512r \ldots 512r + 511$, và bộ chọn ở đầu ra lấy hàng theo bit 9 của địa chỉ.
- Một làn chứa 1.024 từ = 64 KiB. Cả bộ đệm có 192 KiB, 48 BRAM36
  (`PREFETCH_BYTES`, [mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp)).

![Một làn gồm 16 BRAM36. Ba làn hoạt động độc lập khi tách nhóm và nối thành vòng ở chế độ chung.](figures/build/mem_prefetch_lanes.svg)

**Chế độ tách** (Linear với $T \le 3$ và LM head). Làn $g$ chỉ chứa trọng số
của nhóm $g$ và chỉ cấp cho nhóm này. Ở vòng $p$, mỗi nhóm đọc một từ
của tile $3p + g$ mỗi chu kỳ.

- DMA ghi mẩu 4 KiB (64 từ) thứ $r$ của tile $3p + g$ vào làn $g$. Ba mẩu thứ $r$
  của ba tile nằm ở cùng vị trí trong ba làn.
- Ba làn có chung vị trí đọc $q$ ($0 \ldots 1.023$, quay vòng). Nhóm $g$ đọc từ
  $q$ của làn $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ, theo độ lệch nhóm
  ([mục 4.4.3](04-matmul-os-g.md#443-thời-điểm)).

**Chế độ chung** (Linear với $T \ge 4$).

- Ba làn nối thành một vòng 3.072 từ: vị trí $a$ nằm ở làn $\lfloor a/1.024
  \rfloor$, từ $a \bmod 1.024$ của làn đó.
- Tile $j$ chiếm $K$ vị trí liền nhau. Mảng đọc từ đầu tile cho từng khối
  token, tổng cộng $\lceil T/9 \rceil$ lần. Chỉ giải phóng sau lần đọc cuối.
- DMA đồng thời ghi tile kế vào phần khác của vòng, kể cả trên cùng làn.

Thời điểm DMA được ghi vào từng phần của làn và cách theo dõi
mức đầy theo [mục 5.4](05-dma.md#54-luồng-w-và-bộ-đệm-nạp-trước).

### 3.2.3. Bộ đệm activation

Một tensor activation là một bảng $T$ hàng × $K$ cột: hàng là token $t$ của lượt
($0 \ldots T - 1$), cột là kênh $k$. Với Q và context, kênh $k = 64h + d$ là
chiều $d$ của head $h$.

| Phép | Truy cập | Các phần tử trong một chu kỳ |
|---|---|---|
| Linear, chế độ chung | Ghi khi xả | 9 token $9i \ldots 9i + 8$, cùng kênh ra $k$ |
| Linear, chế độ chung | Đọc | 9 token $9i \ldots 9i + 8$, cùng kênh vào $k$ |
| Linear, chế độ tách | Ghi khi xả | $T$ token, mỗi token 3 kênh $64(3p + g) + c$, $g = 0, 1, 2$ |
| Linear tách | Đọc | $T$ token, cùng kênh $k$ |
| LM head | Đọc | Kênh $k$ của token cuối ([mục 4.8.4](04-matmul-os-g.md#484-lm-head)) |
| QK | Đọc Q | 1 token $t$, 9 head ở cùng chiều $d$ |
| PV | Ghi context khi xả | 1 token $t$, 9 head ở cùng chiều $c$ |
| O, down | Khối residual đọc rồi ghi vùng residual qua cổng B | Như ghi Linear chung hoặc tách |
| gate | Khối FFN ghi vùng product qua cổng B | Như ghi Linear chung hoặc tách |
| up | Khối FFN đọc rồi ghi vùng product qua cổng B | Như ghi Linear chung hoặc tách |
| Embedding | Khối ghi embedding ghi vùng residual | 1 token $t$, 1 kênh $k$ |
| RMSNorm | Đọc vùng residual; ghi vùng đầu vào Linear | 9 token $9i \ldots 9i + 8$, cùng kênh $k$ |

: Các kiểu truy cập bộ đệm activation. Với Linear tách, số token
trong bảng là số token của phép. Nếu phép chỉ chạy cho token cuối,
lấy $t_0=T-1$ và một token theo mục 4.8.6.

**Bank và địa chỉ.** Bộ đệm có 9 **bank**. Mỗi bank là một cột URAM288 ghép theo
chiều sâu, với cổng A để đọc và cổng B để ghi; riêng khối residual và khối FFN đọc qua
cổng B.
Phần tử (token $t$, kênh $k$) của
một tensor nằm ở

$$
b(t, k) = (t + k) \bmod 9, \qquad a(t, k) = A_0 + \lfloor t/9 \rfloor \cdot K + k,
$$

với $b$ là bank, $a$ là địa chỉ phần tử trong bank, và $A_0$ là địa chỉ gốc của
vùng chứa tensor, như nhau ở cả 9 bank.

**Ô phần tử.** Mỗi từ URAM chứa $S$ ô.

- Vùng có dữ liệu tới 8 bit: ô 1 byte, $S = 8$ ô mỗi từ. Ô $s$ là byte $s$.
- Vùng có dữ liệu 9–16 bit: ô 2 byte, $S = 4$ ô mỗi từ. Ô $s$ là byte $2s$ và
  $2s + 1$. Giá trị 12 bit được lưu mở rộng dấu thành 16 bit.
- Phần tử ở địa chỉ $a$ nằm ở từ $\lfloor a/S \rfloor$, ô $a \bmod S$. $A_0$ chia
  hết cho $S$.
- Mỗi lần ghi chỉ bật cho phép ghi ở các byte của ô đó.

![Ô phần tử trong một từ URAM: 4 ô 2 byte hoặc 8 ô 1 byte trong 64 bit dữ liệu; 8 bit chẵn lẻ không dùng.](figures/build/mem_act_slot.svg)

Ví dụ: tensor residual có $K = 576$, $A_0 = 0$. Phần tử $t = 20$, $k = 100$
nằm ở bank $120 \bmod 9 = 3$, địa chỉ $2 \cdot 576 + 100 = 1.252$, tức từ 313,
ô 0.

![Khung vàng chỉ 9 token cùng kênh của Linear. Ô xanh lục chỉ token 4, chiều 2 của ba head đầu khi QK, lần lượt ở bank 6, 7, 8.](figures/build/mem_act_bank.svg)

**Xung đột bank.** Linear chung dùng $b = (m + k) \bmod 9$,
QK và PV dùng $b = (t + d + h) \bmod 9$ vì $64 \bmod 9 = 1$.
Cả hai cách đều phân 9 phần tử vào 9 bank khác nhau.

Khi ghi Linear tách, token $r$ của nhóm $g$ dùng bank
$(t_0+3p+c+r+g)\bmod 9$, với $t_0$ là token đầu của phép. Với một token, ba nhóm ghi ba bank riêng.
Chỉ khi $T = 2$ hoặc 3 mới có các cặp cùng $r + g$ trùng bank,
tối đa 3 phần tử mỗi bank.

**Đọc.** Bộ đệm đưa ra 9 phần tử đã xếp theo hàng: phần tử thứ $m$ là toán hạng
của hàng (hoặc làn cấp) $m$ của bộ cấp cạnh trái
([mục 4.5](04-matmul-os-g.md#45-bộ-cấp-cạnh-trái)), hoặc là mã của làn $m$ của
khối RMSNorm. Khối RMSNorm đọc như Linear chung và chỉ đọc khi matmul engine
không đọc ([mục 6.12](06-hau-xu-ly.md#612-rmsnorm)).

- Làn đọc $m$ lấy bank $(m+\rho)\bmod 9$ qua một **bộ xoay** 9 làn.
  Với Linear và LM head, gọi $t_b$ là token đầu của khối đọc
  ([mục 9.5.1](09-giao-dien-noi-bo.md#951-mã-hóa)). Dùng
  $\rho=(t_b+k)\bmod 9$, địa chỉ $A_0+\lfloor t_b/9\rfloor K+k$.
  Khi chung, $t_b=9i$. Khi tách, đọc một lần mỗi token $t_b+r$
  trước khi cấp cho ba nhóm. Với QK, $\rho=(t+d)\bmod 9$.
  RMSNorm giữ mốc $9i$ kể cả khi chỉ bật một làn theo mục 6.12.2.
- Ví dụ $T=512$, LM head dùng $t_b=511$. Với $k=0$, đọc bank 7
  tại $A_0+56\cdot576$ vào làn 0 rồi cấp cho hàng 0, 3 và 6.
- Ở Linear và LM head, cả 9 bank đọc cùng địa chỉ $a$.
- Ở QK, bank $b$ chứa head $h_b = (b - t - d) \bmod 9$, nên mỗi bank tự tính địa
  chỉ $A_0 + \lfloor t/9 \rfloor \cdot 576 + 64 h_b + d$.

**Ghi.** Khối hậu xử lý gửi tối đa 9 phần tử mỗi lần, mỗi phần tử kèm $(t, k)$, với
bắt tay valid/ready. Một **bộ chọn $9 \times 9$** đưa mỗi phần tử tới bank
$b(t, k)$ với địa chỉ $a(t, k)$.

- Khi mỗi bank nhận tối đa một phần tử, mọi phần tử được ghi trong một chu kỳ.
- Khi trùng bank, ghi trong tối đa 3 chu kỳ và giữ `ready = 0` tới khi xong.
  FIFO xả giữ các mục chờ (xem [mục 6.6](06-hau-xu-ly.md#66-khớp-tốc-độ)).

**Đọc qua cổng B.** Khối residual hoặc khối FFN gửi tối đa 9 yêu cầu đọc, mỗi
yêu cầu kèm $(t, k)$ ([mục 6.11.2](06-hau-xu-ly.md#6112-phần-tử-đọc-và-ghi),
[mục 6.13.2](06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi)). Hai khối không chạy
cùng lúc; bộ chọn trước cổng B lấy yêu cầu của khối theo phép đang xả. Bộ chọn $9 \times 9$
thứ hai đưa yêu cầu tới bank $b(t, k)$ với địa chỉ $a(t, k)$ và trả mã về đúng làn.

- Lần đọc chiếm cổng B trong đúng 3 chu kỳ, kể cả khi không trùng bank. Các bank
  trùng đọc lần lượt trong 3 chu kỳ đó.
- Lần đọc được ưu tiên hơn lần ghi. Trong 3 chu kỳ đọc, phía ghi giữ `ready = 0`.
- Mã trả về sau một độ trễ cố định tính từ chu kỳ đầu của lần đọc.

![Đường đọc và ghi của bộ đệm activation.](figures/build/mem_act_path.svg)

**Các vùng.** Mỗi tensor chiếm một vùng, có cùng $A_0$ ở cả 9 bank. Mỗi bank cần
$\lceil T/9 \rceil \cdot K / S$ từ cho một vùng.

| Tensor | $K$ | Dữ liệu | Ô | Từ mỗi bank ($T = 512$) | Ghi khi | Đọc bởi |
|------------|--------|--------|--------|------------|------------|------------|
| Residual | 576 | Signed 16; mã embedding S8 mở rộng dấu | 2 byte | 8.208 | Ghi embedding; xả O, down | Khối residual, khối RMSNorm |
| Đầu vào Linear | 576 | Signed 12 | 2 byte | 8.208 | Bước 2 của khối RMSNorm | Q, K, V, gate, up, LM head |
| Q | 576 | Signed 8 | 1 byte | 4.104 | Xả Q | QK |
| Context | 576 | Signed 12 | 2 byte | 8.208 | Xả PV | O |
| Product | 1.536 | Signed 12 | 2 byte | 21.888 | Xả gate (mã SiLU); xả up (tích, ghi đè) | Khối FFN qua cổng B khi xả up; down |

: Các vùng của bộ đệm activation. Độ rộng dữ liệu
theo numerical contract.

Vùng Q lưu Q sau RoPE theo chiều vật lý: phần tử $(t,\ 64h + c)$ là chiều
$\pi(c)$ của head $h$ (mục 3.1.3). K trong KV cache dùng cùng thứ tự, nên QK
không cần đổi chỉ số.

Vùng residual giữ một vector 576 mã cho mỗi token suốt lượt. Mã embedding được
ghi vào đây trước layer 0; mỗi phép cộng residual ghi đè mã cũ tại chỗ.

| Vùng | $A_0$ (phần tử) | Từ đầu | Từ cuối |
|---|---|---|---|
| Residual | 0 | 0 | 8.207 |
| Đầu vào Linear | 32.832 | 8.208 | 16.415 |
| Q | 131.328 | 16.416 | 20.519 |
| Context | 82.080 | 20.520 | 28.727 |
| Product | 65.664 | 16.416 | 38.303 |

: Vị trí các vùng trong mỗi bank. $A_0$ tính theo ô của vùng (ô 1 byte với Q, ô
2 byte với các vùng khác), nên $A_0 / S$ là từ đầu.

- Vị trí các vùng tính cho $T = 512$ và giữ nguyên với mọi $T$.
- Vùng product dùng chung chỗ với vùng Q và context. Q và context chỉ được dùng
  từ lúc xả Q tới hết O. Product chỉ được dùng từ lúc xả gate tới hết down, sau
  khi RMSNorm trước FFN đã chạy xong.
- Đỉnh là 38.304 từ mỗi bank. Mỗi bank gồm $D = 10$ URAM288 theo chiều sâu
  (40.960 từ), nên bộ đệm dùng 90 URAM.

Ví dụ: phần tử $t = 20$, $k = 100$ của vùng product nằm ở bank 3, địa chỉ
$65.664 + 2 \cdot 1.536 + 100 = 68.836$, tức từ 17.209, ô 0.

### 3.2.4. KV cache

KV cache giữ K và V của cả 30 layer qua các lệnh.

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
requant vào V cache) theo từng mục ra. Mỗi mục ra của V là một chiều $c$ của các
token trong tile; mỗi mục ra của K là hai chiều liền nhau. Ở chế độ chung, tile $j$ của Linear K hoặc V là KV head $j$ và hàng
$m$ là token $9i + m$. Ở chế độ tách, hàng $m = 3g + r$ là head $g$, token $r$.

- **Bộ gom KV.** Mỗi bank có một bộ gom đệm đôi. Mỗi nửa giữ một tile: 9 token ×
  64 chiều × 8 bit = 576 byte. Khối hậu xử lý ghi các chiều của các token hợp lệ
  vào nửa đang gom ([mục 6.5](06-hau-xu-ly.md#65-ghi-đích)). Sau khi nhận chiều 63
  của tile, nửa đó được ghi ra bank trong khi nửa kia gom tile kế.
- **Ghi một tile K:** với $d = 0 \ldots 63$, và với mỗi khối key $b$ chứa vị trí
  của token hợp lệ, theo $b$ tăng dần: ghi từ K $(\ell, b, d)$, đặt giá trị của
  token ở vị trí $p$ vào byte $p \bmod 64$, chỉ bật cho phép ghi ở các byte đó.
- **Ghi một tile V:** với mỗi token hợp lệ theo thứ tự tăng dần: ghi nguyên từ V
  $(\ell, p)$.
- Mỗi bank ghi một từ mỗi chu kỳ qua cổng B. Hàng có `drn_mask = 0` không được
  ghi.

K cần 64 lần ghi nếu tile nằm trong một khối key (kể cả decode), 128 lần
nếu qua hai khối. V cần một lần mỗi token. Mỗi nửa bộ gom ghi xong trong
tối đa 128 chu kỳ, trước khi tile kế dài ít nhất 576 chu kỳ kết thúc.

Ví dụ $L_{prev} = 0$, khối token 7 gồm vị trí $63 \ldots 71$. Với mỗi $d$,
ghi byte 63 của từ K $(\ell, 0, d)$ và byte $0 \ldots 7$ của từ $(\ell, 1, d)$.

KV cache báo **ghi xong** khi cả hai nửa của ba bộ gom đều trống và lần ghi cuối
đã vào URAM. K và V của mọi token trong lượt phải ghi xong trước khi QK của lượt
bắt đầu ([mục 4.8.2](04-matmul-os-g.md#482-qk)). Vị trí chưa ghi không cần xóa: QK
đưa 0 vào cột của key không hợp lệ, và PV chỉ đọc vị trí nhỏ hơn $L$.

Chiều $d$ của từ K và từ V là chiều vật lý. Với K, đó là chiều $\pi(d)$ của head
(mục 3.1.3); V giữ thứ tự gốc. Khối RoPE nằm trước bộ gom, nên bộ gom chỉ nhận K
đã quay ([mục 6.9](06-hau-xu-ly.md#69-rope)).

### 3.2.5. Bộ đệm hệ số

**Bộ đệm hệ số layer** có hai nửa, mỗi nửa giữ 9.216 từ đầu của một khối hệ số
layer (36 KiB). 2.048 từ cuối của khối nằm ở
[bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu).

- Nạp xong hệ số trước khi chạy layer $\ell$. Chỉ ghi đè nửa
  $\ell \bmod 2$ sau sự kiện trả nửa hệ số ở mục 5.5.
- Trong lúc layer $\ell$ chạy, DMA nạp hệ số layer $\ell + 1$ vào nửa kia.
  Cuối lượt, DMA nạp sẵn layer 0 cho lượt sau. Trạng thái của hai nửa và thứ tự
  nạp theo [mục 5.5](05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0).
- Mỗi BRAM36 ghi một từ hệ số mỗi chu kỳ từ bộ xả của DMA, chỉ khi nửa của nó
  đang được nạp ([mục 5.6.2](05-dma.md#562-bộ-xả)).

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
- Ba đoạn liên tiếp của Linear tách và chín đoạn của PV nằm ở các bank
  khác nhau theo [ánh xạ từng làn](06-hau-xu-ly.md#631-hệ-số-của-từng-làn).
- 21 từ của bảng hệ số theo head nằm ở đoạn 90 (bank 0); 288 từ của bảng mũ nằm
  ở đoạn 91–95 (bank 1–5); 6 hệ số vô hướng của RMSNorm và residual nằm ở đoạn
  114 (bank 6). Khi bắt đầu layer, khối hậu xử lý chép bảng hệ số theo head, bảng
  mũ và 4 hệ số căn nhánh ra thanh ghi và bộ nhớ bảng mũ
  ([mục 6.3.2](06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ)).
- Khối RMSNorm đọc trực tiếp gamma và hệ số đổi tổng bình phương, khi đường xả
  không đọc bộ đệm ([mục 6.12](06-hau-xu-ly.md#612-rmsnorm)).
- 1.536 từ hệ số tích FFN nằm ở đoạn 115–138. Khi xả up, các từ hệ số tích và từ
  hệ số của up của cùng mục nằm ở các bank khác nhau
  ([mục 6.3.1](06-hau-xu-ly.md#631-hệ-số-của-từng-làn)).

Ví dụ: từ 5.445 (context, head 4, chiều 5) của nửa 1 thuộc đoạn 85, nằm ở bank
$85 \bmod 9 = 4$, địa chỉ $1.024 + 64 \cdot 9 + 5 = 1.605$.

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
- $W$ và $F$ về 0 khi nhận lệnh. DMA nạp ba yêu cầu đầu trong lúc các layer
  chạy ([mục 5.6.3](05-dma.md#563-hệ-số-lm-head)).

Ví dụ: vòng 5 dùng từ $960 \ldots 1.151$, thuộc yêu cầu 0 và 1, nên chỉ được xả
khi $W \ge 2$. Từ 1.023, từ cuối của ngăn 0, được đọc ở cột 63 của vòng 5; sau
đó $F = 1$ và DMA được ghi yêu cầu 3 vào ngăn 0.

Hệ số đổi hàng embedding sang mã S8 đi cùng bản ghi (mục 3.1.4), không qua
bộ đệm hệ số. Khối hệ số toàn cục giữ tới lần đọc bảng mô tả kế tiếp.

## 3.3. Sinh địa chỉ

Trong các công thức địa chỉ, mọi phép nhân đều nhân với hằng số.
Dùng bộ đếm cộng dồn hoặc ghép bit, không cần bộ nhân.

### 3.3.1. Đọc và ghi DDR

| Luồng | Yêu cầu thứ $r$ | Độ dài | Thứ tự phát |
|---|---|---|---|
| W, tile $j$ của mục ở $A_W$ | $A_W + 64K \cdot j + 4.096\, r$, $r = 0 \ldots 64K/4.096 - 1$ | 64 từ | Chế độ chung: $j$ tăng dần, trong tile $r$ tăng dần. Chế độ tách: ở vòng $p$, với mỗi $r$ phát tile $3p$, $3p + 1$, $3p + 2$ |
| Khối hệ số layer $\ell$ ở $A_C(\ell)$ | $A_C(\ell) + 4.096\, r$, $r = 0 \ldots 10$ | 64 từ | $r$ tăng dần. Yêu cầu 0–8 vào bộ đệm hệ số layer, 9–10 vào bảng SiLU |
| Bảng hệ số LM head ở $A_{LC}$ | $A_{LC} + 4.096\, r$, $r = 0 \ldots 47$ | 64 từ | $r$ tăng dần, theo tiến độ LM head |
| Bản ghi embedding $v$ | $A_E + 640 v$ | 10 từ; tách thành 2 yêu cầu nếu vắt qua ranh giới 4 KiB | Theo thứ tự token |

: Yêu cầu đọc DDR. Độ dài tính bằng từ 64 byte.

![Thứ tự DMA đọc W. Mỗi ô là một yêu cầu 4 KiB, số trong ô là thứ tự phát.](figures/build/mem_dma_order.svg)

- Ví dụ chế độ tách: Q ở vòng $p = 1$ dùng tile 3, 4, 5. Ba yêu cầu đầu ở
  $A_W + 110.592$, $A_W + 147.456$ và $A_W + 184.320$; yêu cầu thứ tư ở
  $A_W + 114.688$.
- Ví dụ embedding: bản ghi $v = 6$ bắt đầu ở $A_E + 3.840$. Yêu cầu thứ nhất là
  4 từ ở $A_E + 3.840$; yêu cầu thứ hai là 6 từ ở $A_E + 4.096$.
- Với W, $j < 768$ (10 bit), $r < 24$ (5 bit). Chỉ số $r$ của bảng hệ số
  LM head chạy tới 47 nên cần ít nhất 6 bit. Với embedding,
  $v < 49.152$ (16 bit) và $640v = 512v + 128v$.

**Ghi logits.** Khi lệnh có `cmd_logits_en` = 1, sau khi ngăn của vòng $p$ của bộ
đệm logits đầy ([mục 6.15.2](06-hau-xu-ly.md#6152-ghi-logits)), DMA ghi 192 byte
của ngăn vào $A_{LG} + 192p$ (mục 3.1.6), gồm $192 / ($`MEM_DW`$/8)$ từ, tức 3 từ
với `MEM_DW` = 512. Nếu đoạn này vắt qua ranh giới 4 KiB, DMA tách thành hai yêu
cầu tại ranh giới. Các vòng được ghi theo $p$ tăng dần.

Ví dụ với $A_{LG}$ căn 4 KiB: vòng 21 ghi byte 4.032–4.223. Yêu cầu thứ nhất là
1 từ ở $A_{LG} + 4.032$; yêu cầu thứ hai là 2 từ ở $A_{LG} + 4.096$.

**Bảng mô tả và khối toàn cục.** Đọc 4.096 byte từ `cmd_model_addr`.
Với $x$ là phần dư của địa chỉ khi chia cho 4.096, đọc $4.096-x$ byte
rồi đọc $x$ byte nếu $x>0$, giữ nguyên thứ tự. Đọc khối toàn cục ở
địa chỉ mục loại 11 cộng $4.096r$ với $r=0,1,2$, mỗi lần 4 KiB.
Trong 3.072 từ hẹp, chỉ các từ thuộc bảng ở mục 3.1.5 được ghi vào đích.

### 3.3.2. Bộ đệm nạp trước

- **Chế độ tách:** vị trí $q$ rộng 10 bit, quay vòng tự nhiên $0 \ldots 1.023$.
  Từ $q$ nằm ở hàng $q[9]$, từ $q[8{:}0]$ của hàng, ở cả ba làn.
- **Chế độ chung:** vị trí $a$ rộng 12 bit, quay từ 3.071 về 0. Làn là $a[11{:}10]$,
  từ trong làn là $a[9{:}0]$, nên không cần phép chia.
- Mỗi lần đọc lại tile, vị trí đọc quay về vị trí đầu của tile.

### 3.3.3. Bộ đệm activation

- Bộ đếm $t$ rộng 9 bit, $k$ rộng 11 bit. Bộ điều khiển giữ riêng
  $i = \lfloor t/9 \rfloor$ (6 bit) và $t \bmod 9$, và cộng dồn $i \cdot K$ khi
  $i$ tăng.
- Số xoay $\rho$ và số bank được giữ bằng bộ đếm modulo 9.
- Địa chỉ phần tử $a$ rộng $\lceil \log_2(S \cdot 4.096 \cdot D) \rceil$ bit, với
  $D$ là số URAM288 theo chiều sâu của mỗi bank.

### 3.3.4. KV cache

| Từ | Địa chỉ 15 bit |
|---|---|
| K $(\ell, b, d)$ | $\{\ell[4{:}0],\ 0,\ b[2{:}0],\ d[5{:}0]\}$ |
| V $(\ell, p)$ | $\{\ell[4{:}0],\ 1,\ p[8{:}0]\}$ |

: Địa chỉ KV cache. $b = p[8{:}6]$; byte của vị trí $p$ trong từ K là $p[5{:}0]$.

### 3.3.5. Bộ nhớ của attention

| Bộ nhớ | Địa chỉ | Độ rộng địa chỉ |
|---|---|---|
| Bộ đệm điểm | Key $l$ | 9 bit |
| Bảng $\Omega$ | Cặp $j$ | 5 bit |
| Bảng $\tau$ | $i_0$ và $i_1$, $0 \ldots 256$ | 9 bit |
| Bảng bit sửa | $\{p[8{:}0],\ j[4{:}0]\}$ | 14 bit |
| Bảng mũ của head $h$ | Từ $d[6{:}2]$, byte $d[1{:}0]$ | 5 bit |

: Địa chỉ trong các bộ nhớ của khối RoPE và softmax.

Trong bộ đệm hệ số layer, từ $5.760 + n$ của bảng hệ số theo head và từ
$5.824 + n$ của bảng mũ nằm ở bank và địa chỉ theo mục 3.2.5. Ví dụ, từ 5.961
(bảng mũ, head 4, $d = 36 \ldots 39$) thuộc đoạn 93, nên ở bank $93 \bmod 9 = 3$,
địa chỉ $64 \cdot 10 + 9 = 649$ của nửa 0.

### 3.3.6. Bộ nhớ của FFN, embedding và argmax

| Bộ nhớ | Địa chỉ | Độ rộng địa chỉ |
|---|---|---|
| Bảng SiLU, nửa $h$ | Chỉ số $q_g + 2.048$ = $\{\overline{q_g[11]},\ q_g[10{:}0]\}$ | 12 bit |
| Bộ đệm bản ghi | Ngăn $t[0]$; byte $n$ của bản ghi ở từ $\lfloor n/64 \rfloor$, byte $n \bmod 64$, với `MEM_DW` = 512 | 1 + 4 + 6 bit |
| Bộ đệm logits | Ngăn $p[0]$, byte $64g + c$ | 1 + 8 bit |

: Địa chỉ trong các bộ nhớ của khối FFN, khối ghi embedding và khối argmax.

## 3.4. Chuyển vị

| Dữ liệu | Thứ tự tạo ra hoặc lưu gốc | Thứ tự nơi dùng cần | Đổi ở đâu |
|---|---|---|---|
| W decoder, W LM head | Theo hàng $[out, in]$ | Mỗi từ là byte $k$ của 64 hàng | Công cụ đóng gói (mục 3.1.3) |
| Hàng W của Q, K | Chiều $j$ và $j + 32$ của head cách nhau 32 hàng | Cặp RoPE ra ở hai cột liền nhau | Công cụ đóng gói xếp lại hàng trong mỗi head (mục 3.1.3) |
| Bộ mã W cho embedding | Theo hàng | Một hàng liền | Công cụ đóng gói tạo bản theo hàng (mục 3.1.4) |
| Đầu ra Linear sang Linear kế, Q sang QK, context sang O | Mỗi mục xả là một cột của 9 hàng | Theo kiểu đọc của phép sau | Không đổi; bank lệch phục vụ cả hai (mục 3.2.3) |
| K | Mỗi mục ra của khối RoPE là hai chiều của các token | Mỗi từ là một chiều của 64 key | Bộ gom KV, ghi theo byte (mục 3.2.4) |
| V | Mỗi mục xả là một chiều của các token | Mỗi từ là 64 chiều của một token | Bộ gom KV, ghi nguyên từ (mục 3.2.4) |
| Cột của $W_O$ | Thứ tự kênh gốc | Thứ tự kênh gốc | Không đổi |
| Mã SiLU sang phép nhân với up | Mục xả gate tile $j$ | Mục xả up tile $j$, cùng thứ tự | Không đổi; cùng phần tử của vùng product (mục 3.2.3) |
| Logits | Mỗi mục xả LM head mang 3 ID cách nhau 64 | ID tăng dần trong DDR | Bộ đệm logits gom một vòng 192 ID liền nhau ([mục 6.15.2](06-hau-xu-ly.md#6152-ghi-logits)) |

: Các chỗ đổi thứ tự dữ liệu.

## 3.5. Các đường vận chuyển

Ở 300 MHz, DDR cấp duy trì 44,7–57,7 byte mỗi chu kỳ (S2, S3).

| Đường | Độ rộng | Prefill ($T = 512$) | Decode | Điều khiển |
|---|---|---|---|---|
| DDR → bộ đệm nạp trước | 512 bit | Trung bình $64 / \lceil T/9 \rceil$ byte mỗi chu kỳ, tức 1,1 | Toàn bộ băng thông DDR | DMA |
| Bộ đệm nạp trước → bộ cấp cạnh trên | 512 hoặc 1.536 bit | 64 byte mỗi chu kỳ | 192 byte mỗi chu kỳ | Matmul engine |
| KV cache → bộ cấp cạnh trên | $3 \times 512$ bit | 192 byte mỗi chu kỳ trong QK, PV | Như prefill | Matmul engine |
| Bộ đệm activation → bộ cấp cạnh trái | 9 phần tử | 9 phần tử mỗi chu kỳ | Linear đọc $T$ phần tử mỗi chu kỳ, QK đọc 9 | Matmul engine |
| Khối hậu xử lý → bộ đệm activation | 9 phần tử | Tối đa 9 phần tử mỗi chu kỳ | Linear ghi tối đa 3 phần tử mỗi chu kỳ, PV ghi 9 | Khối hậu xử lý |
| Khối hậu xử lý → bộ gom KV → KV cache | 9 byte vào, 1 từ ra mỗi bank | Tối đa 128 từ mỗi tile | Tối đa 128 từ mỗi tile | Khối hậu xử lý, KV cache |
| DDR → bộ đệm chuyển độ rộng → bộ đệm hệ số layer, bảng SiLU | 512 bit vào, 32 bit ra | 44 KiB mỗi layer: 36 KiB vào bộ đệm hệ số, 8 KiB vào bảng SiLU | Như prefill | DMA |
| Bộ đệm hệ số → khối hậu xử lý | 1, 3 hoặc 9 từ hệ số | Mỗi mục xả | Mỗi mục xả | Khối hậu xử lý |
| DDR → bộ đệm chuyển độ rộng → bộ đệm hệ số LM head | 512 bit vào, 32 bit ra | 192 KiB mỗi lượt | 192 KiB mỗi token | DMA |
| DDR → bộ đệm bản ghi | 512 bit | 640 byte mỗi token | 640 byte | DMA |
| Bộ đệm bản ghi → khối ghi embedding → bộ đệm activation | 1 phần tử | 1 phần tử mỗi chu kỳ | Như prefill | Khối ghi embedding |
| Khối QK → bộ đệm điểm | 72 bit | 9 điểm mỗi chu kỳ khi xả QK | Như prefill | Khối hậu xử lý |
| Bộ đệm điểm → khối tạo E | 72 bit | 9 điểm mỗi chu kỳ | Như prefill | Khối tạo E |
| Khối tạo E → bộ cấp cạnh trái | $9 \times 8$ bit | 9 giá trị $E$ mỗi chu kỳ khi PV | Như prefill | Khối tạo E, matmul engine |
| Bộ đệm hệ số layer → thanh ghi hệ số theo head, bảng mũ | 32 bit | 313 từ mỗi layer | Như prefill | Khối hậu xử lý |
| Bộ đệm activation $\leftrightarrow$ khối residual | 9 phần tử mỗi chiều, cổng B | Đọc và ghi 9 phần tử mỗi mục xả O, down | Đọc và ghi tối đa 3 phần tử mỗi mục | Khối residual |
| Bộ đệm activation $\leftrightarrow$ khối FFN | 9 phần tử mỗi chiều, cổng B | Ghi 9 phần tử mỗi mục xả gate; đọc và ghi 9 phần tử mỗi mục xả up | Tối đa 3 phần tử mỗi mục | Khối FFN |
| Bảng SiLU → khối FFN | 2 mã 12 bit | 2 mã mỗi chu kỳ khi xả gate | Như prefill | Khối FFN |
| Khối argmax → bộ đệm logits → DDR | 3 byte vào, 512 bit ra | 192 byte mỗi vòng LM head, chỉ khi lệnh yêu cầu | Như prefill | Khối argmax, DMA |
| Bộ đệm activation → khối RMSNorm → bộ đệm activation | 9 phần tử | 9 phần tử mỗi chu kỳ | 1 phần tử mỗi chu kỳ | Khối RMSNorm |
| Bộ đệm hệ số layer → khối RMSNorm | 32 bit | Một từ gamma mỗi chu kỳ ở bước 2 | Như prefill | Khối RMSNorm |
| DDR → bộ đệm chuyển độ rộng → bộ điều phối | 512 bit vào, 32 bit ra | 1.024 từ mỗi lần đọc bảng mô tả | Như prefill | DMA |
| DDR → bộ đệm chuyển độ rộng → bảng của khối hệ số toàn cục | 512 bit vào, 32 bit ra | 2.242 từ mỗi lần đọc bảng mô tả | Như prefill | DMA |

: Các đường vận chuyển của phần này.

Mỗi token decode đọc từ DDR 134.479.872 byte trọng số,
$30 \cdot 45.056 + 196.608 = 1.548.288$ byte hệ số và bảng SiLU, và 640 byte
embedding, tổng 136.028.800 byte. Khi lệnh yêu cầu logits, lõi ghi thêm 49.152 byte.

Tổng trên ứng với lượt dùng lại model và đã giữ hệ số layer 0. Nếu
chưa giữ, đọc thêm 45.056 byte. Nếu nạp lại model, cộng thêm 4.096 byte
bảng mô tả và 12.288 byte khối toàn cục ngoài phần nạp layer 0.

## 3.6. Tổng tài nguyên

### 3.6.1. Bộ nhớ

| Bộ nhớ | URAM288 | BRAM36 | Ghi chú |
|---|---|---|---|
| Bộ đệm nạp trước | 0 | 48 | 192 KiB |
| Bộ đệm activation | 90 | 0 | 9 bank × 10 URAM; residual, đầu vào Linear, Q, context và product (mục 3.2.3) |
| KV cache | 192 | 0 | 5,625 MiB dữ liệu |
| Bộ đệm hệ số layer | 0 | 18 | 9 bank × 2 |
| Bộ đệm hệ số LM head | 0 | 3 | Vòng 3.072 từ |
| Bộ gom KV | 0 | 0 | 3.456 byte thanh ghi hoặc LUTRAM |
| Bảng RoPE | 0 | 1,5 | Bảng $\tau$: 1 BRAM18; bit sửa: 1 BRAM36; bảng $\Omega$: LUTRAM |
| Bộ đệm điểm | 0 | 1 | $512 \times 72$ bit |
| Bảng mũ, FIFO E | 0 | 0 | LUTRAM, $9.216 + 32 \cdot 72$ bit |
| Bảng tổng bình phương, bảng $(u, e)$, bảng R192 | 0 | 0 | LUTRAM, $9 \cdot 57 \cdot (40 + 19) + 2 \cdot 193 \cdot 14$ bit |
| Bảng gamma cuối | 0 | 1 | $1.024 \times 36$ |
| Bảng SiLU | 0 | 4 | 2 nửa × 2 BRAM36 dạng $4.096 \times 9$ |
| Bộ đệm bản ghi, bộ đệm logits | 0 | 0 | LUTRAM, $10.240 + 3.072$ bit |
| Bộ đệm chuyển độ rộng | 0 | 0 | LUTRAM, $64 \cdot 512$ = 32.768 bit |
| Bảng địa chỉ layer | 0 | 0,5 | 240 địa chỉ trang 19 bit với `MEM_AW` = 31 |
| FIFO xả mặc định | 0 | 4 | Bốn bank $512\times72$, dùng 128 địa chỉ. Nhãn và mặt nạ giữ riêng theo mục 9.5.2 |
| FIFO ra hậu xử lý | 0 | 0 | LUTRAM $32\times(144+27+9+6)$ bit |
| Thống kê theo layer | 0 | 1 | Bảng ở mục 10.3.3 |
| Tổng | 282 | 82 | |
| Ngân sách một SLR (S4) | $\approx$ 320 | $\approx$ 720 | |

: Tài nguyên bộ nhớ.

URAM là tài nguyên chật nhất: còn khoảng 38 khối dự phòng.

### 3.6.2. DSP48E2

Mỗi bộ nhân có tích vừa $27 \times 18$ có dấu dùng một DSP48E2. Tích rộng hơn
được tính theo số khối cần để ghép. Công cụ tổng hợp có thể chọn khác, nên số
ngoài mảng là ước tính.

| Khối | Bộ nhân | DSP48E2 |
|---|---|---|
| Mảng nhân–cộng ([mục 4.1](04-matmul-os-g.md#41-kích-thước-và-tham-số)) | $9 \times 64$ PE | 576 |
| Làn nhân–dịch khi xả ([mục 6.2.4](06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv)) | 9 làn × 2 | 18 |
| Khối RoPE ([mục 6.9.5](06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra)) | 4 | 4 |
| Khối residual ([mục 6.11](06-hau-xu-ly.md#611-cộng-residual)) | 9 làn × 2 căn nhánh; 9 bình phương | 27 |
| Khối RMSNorm, bước 1 ([mục 6.12.1](06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa)) | $Q_t M_\mu$ (U40 × U24), nội suy R192 | Khoảng 5 |
| Khối RMSNorm, bước 2 ([mục 6.12.2](06-hau-xu-ly.md#6122-bước-2-nhân-gamma)) | 9 làn × ($q u_t$, rồi S30 × S25 cần 2 khối) | 27 |
| Khối FFN ([mục 6.13.1](06-hau-xu-ly.md#6131-phép-tính)) | 9 làn × 2 | 18 |
| Khối ghi embedding ([mục 6.14.1](06-hau-xu-ly.md#6141-phép-tính)) | Nhân–dịch, bình phương | 2 |
| Tổng | | Khoảng 677 |
| Ngân sách một SLR (S4) | | $\approx$ 2.280 |

: DSP48E2 theo khối. Softmax, bộ chia và argmax không dùng bộ nhân.

Lõi dùng khoảng 30% số DSP48E2 của một SLR.
