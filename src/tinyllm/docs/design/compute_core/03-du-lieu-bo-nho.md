---
trang_thai: nháp
ngay_chot:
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

Bảng của RoPE và softmax nằm trong khối hệ số toàn cục và khối hệ số layer
(mục 3.1.5), không cần loại mục riêng.

> **Mở:** Mã hóa của bảng (độ rộng từng trường, mã loại mục) và các kiểm tra khi
> đọc bảng chốt ở phần 8. Loại mục cho bảng của các khối phi tuyến còn lại và cho
> vùng ghi được thêm ở các đoạn sau
> ([sườn đặc tả, phần 3](../../notes/compute_core_spec_outline.md#phần-3-dữ-liệu-và-bộ-nhớ)).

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

với $A_W$ là địa chỉ của mục. Ví dụ: Q có $K = 576$; phần tử $W[130, 5]$ thuộc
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
| 576–579 | Từ hệ số đổi hàng $v$ sang scale của residual (định dạng ở mục 3.1.5) |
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

Trường $M$ chứa được cả unsigned 16 bit và signed 25 bit. Trường $s$ chứa
được dải $-11 \ldots 34$. Ví dụ đóng gói hai lớp hệ số như sau.

- $M = 40.000$, $s = 27$: từ `0x3600_9C40`.
- $M = -9.000.000$, $s = -3$: từ `0xFB76_ABC0`.

**Khối hệ số layer** dài 9.216 từ (36 KiB). Các bảng xếp nối tiếp
theo thứ tự dưới đây. Offset tính bằng từ kể từ đầu khối.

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

: Các bảng của khối hệ số layer. Mọi từ, trừ bảng mũ, là từ hệ số. Bảng mũ
là $T_h$ của softmax ([mục 6.10](06-hau-xu-ly.md#610-softmax)).

Mỗi bảng bắt đầu ở offset chia hết cho 64. Đệm 0 giữa hai bảng.
Mỗi tile 64 kênh phải nằm trọn trong một đoạn 64 từ (mục 3.2.5).

> **Mở:** Từ offset 6.144 còn 3.072 từ. Hệ số tích FFN cần 1.536 từ,
> gamma của hai RMSNorm cần 1.152 từ. Còn tối đa 384 từ trước khi xếp các
> hệ số vô hướng và đệm. Bảng SiLU của một layer gồm 4.096 mã S12, cần
> 1.536 từ ngay cả khi ghép sát. Đoạn FFN phải xác định cách nén khôi phục
> đúng từng mã hoặc điều chỉnh bố trí và kiểm lại dung lượng, băng thông nạp
> ([sườn đặc tả, phần 3](../../notes/compute_core_spec_outline.md#phần-3-dữ-liệu-và-bộ-nhớ)).

**Khối hệ số toàn cục** chứa các bảng dùng chung cho mọi layer. Lõi đọc khối
này ngay sau bảng mô tả model, khi lệnh có `cmd_load_desc = 1`, và giữ nó qua
các lệnh. Mỗi từ dài 32 bit; offset tính bằng từ kể từ đầu khối.

| Bảng | Số từ | Nội dung từ thứ $i$ | Offset (từ) |
|---|---|---|---|
| $\Omega$ của RoPE | 32 | Bit [25:0] là $\Omega_i$; các bit khác bằng 0 | 0 |
| $\tau$ của RoPE | 257 | Bit [16:0] là $\tau_i$; các bit khác bằng 0 | 64 |
| Bit sửa của RoPE | 1.024 | Bit $2e$ là $\beta_C$ và bit $2e + 1$ là $\beta_S$ của cặp $n = 16i + e$, $e = 0 \ldots 15$, với $n = 32p + j$ | 384 |

: Các bảng của khối hệ số toàn cục. Định nghĩa của ba bảng RoPE ở
[mục 6.9.2](06-hau-xu-ly.md#692-tạo-c-và-s).

Mỗi bảng bắt đầu ở offset chia hết cho 64. Đệm 0 giữa hai bảng. Từ 0 tới 1.407
dành cho RoPE.

> **Mở:** Cách đóng gói bảng R192 dùng chung (193 nút U14) và gamma của
> RMSNorm cuối từ offset 1.408 (đoạn RMSNorm và residual).

Không đóng gói hệ số smoothing riêng cho đầu vào Linear ([mục 2.2](02-so-hoc.md#22-biểu-diễn-số)).

### 3.1.6. Vùng ghi

> **Mở:** Layout vùng ghi logits trong DDR (đoạn Embedding và argmax; phần 10).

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

| Bộ nhớ | Dữ liệu giữ trên chip | Đọc | Ghi |
|---|---|---|---|
| Nạp trước (3.2.2) | W của Linear và LM head | Bộ cấp cạnh trên | DMA |
| Activation (3.2.3) | Đầu vào Linear, Q, context, tích FFN | Bộ cấp cạnh trái | Hậu xử lý |
| KV cache (3.2.4) | K, V của mọi vị trí đã tính | Bộ cấp cạnh trên | Bộ gom KV |
| Bộ gom KV (3.2.4) | Một tile K hoặc V mỗi KV head, đệm đôi | Đường ghi KV | Hậu xử lý |
| Hệ số layer (3.2.5) | Layer đang chạy và layer kế | Hậu xử lý | DMA |
| Hệ số LM head (3.2.5) | Các vòng LM head sắp xả | Hậu xử lý | DMA |
| Hệ số toàn cục (3.1.5) | Bảng dùng chung cho mọi layer, gồm ba bảng RoPE | Khối dùng bảng | DMA |
| Bộ đệm điểm ([6.10.1](06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm)) | Điểm QK của một token, 9 head | Khối tạo E | Khối QK |
| Bảng mũ ([6.10.2](06-hau-xu-ly.md#6102-khối-tạo-e)) | Bảng mũ của layer đang chạy | Khối tạo E | Khối hậu xử lý, chép từ bộ đệm hệ số layer |
| FIFO E ([6.10.2](06-hau-xu-ly.md#6102-khối-tạo-e)) | Giá trị $E$ chờ bộ cấp cạnh trái | Bộ cấp cạnh trái | Khối tạo E |

: Cổng đọc và ghi theo bộ nhớ. Băng thông ở mục 3.5, tài nguyên ở mục 3.6.

> **Mở:** Bộ nhớ của các khối phi tuyến còn lại: residual và tổng bình phương của
> RMSNorm; bộ đệm SiLU; trạng thái argmax, logits và bộ đệm hàng embedding (các
> đoạn sau).

### 3.2.2. Bộ đệm nạp trước

Bộ đệm có 3 làn 512 bit. Mỗi làn có một cổng đọc và một cổng ghi độc lập.
Mỗi chu kỳ, bộ đệm phải nhận được một từ từ DMA trong khi mảng đọc một từ
(chế độ chung) hoặc ba từ (chế độ tách).

- Một làn gồm 24 BRAM36 dạng $512 \times 72$: 8 khối cạnh nhau × 3 hàng. Khối $i$
  của mỗi hàng giữ byte $8i \ldots 8i + 7$ của từ. Hàng $r$ giữ các từ
  $512r \ldots 512r + 511$, và bộ chọn ở đầu ra lấy hàng theo hai bit cao của
  địa chỉ.
- Một làn chứa 1.536 từ = 96 KiB. Cả bộ đệm có 288 KiB, 72 BRAM36
  (`PREFETCH_BYTES`, [mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp)).

![Một làn gồm 24 BRAM36. Ba làn hoạt động độc lập khi tách nhóm và nối thành vòng ở chế độ chung.](figures/build/mem_prefetch_lanes.svg)

**Chế độ tách** (Linear với $T \le 3$ và LM head). Làn $g$ chỉ chứa trọng số
của nhóm $g$ và chỉ cấp cho nhóm này. Ở vòng $p$, mỗi nhóm đọc một từ
của tile $3p + g$ mỗi chu kỳ.

- DMA ghi mẩu 4 KiB (64 từ) thứ $r$ của tile $3p + g$ vào làn $g$. Ba mẩu thứ $r$
  của ba tile nằm ở cùng vị trí trong ba làn.
- Ba làn có chung vị trí đọc $q$ ($0 \ldots 1.535$, quay vòng). Nhóm $g$ đọc từ
  $q$ của làn $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ, theo độ lệch nhóm
  ([mục 4.4.3](04-matmul-os-g.md#443-thời-điểm)).

**Chế độ chung** (Linear với $T \ge 4$).

- Ba làn nối thành một vòng 4.608 từ: vị trí $a$ nằm ở làn $\lfloor a/1.536
  \rfloor$, từ $a \bmod 1.536$ của làn đó.
- Tile $j$ chiếm $K$ vị trí liền nhau. Mảng đọc từ đầu tile cho từng khối
  token, tổng cộng $\lceil T/9 \rceil$ lần. Chỉ giải phóng sau lần đọc cuối.
- DMA đồng thời ghi tile kế vào phần khác của vòng, kể cả trên cùng làn.

Thời điểm DMA được ghi vào từng phần của làn và cách theo dõi
mức đầy thuộc [phần 5](05-dma.md).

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

: Các kiểu truy cập bộ đệm activation.

**Bank và địa chỉ.** Bộ đệm có 9 **bank**. Mỗi bank là một cột URAM288 ghép theo
chiều sâu, với cổng A để đọc và cổng B để ghi. Phần tử (token $t$, kênh $k$) của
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

Ví dụ: tensor đầu vào Linear có $K = 576$, $A_0 = 0$. Phần tử $t = 20$, $k = 100$
nằm ở bank $120 \bmod 9 = 3$, địa chỉ $2 \cdot 576 + 100 = 1.252$, tức từ 313,
ô 0.

![Khung vàng chỉ 9 token cùng kênh của Linear. Ô xanh lục chỉ token 4, chiều 2 của ba head đầu khi QK, lần lượt ở bank 6, 7, 8.](figures/build/mem_act_bank.svg)

**Xung đột bank.** Linear chung dùng $b = (m + k) \bmod 9$,
QK và PV dùng $b = (t + d + h) \bmod 9$ vì $64 \bmod 9 = 1$.
Cả hai cách đều phân 9 phần tử vào 9 bank khác nhau.

Khi ghi Linear tách, token $r$ của nhóm $g$ dùng bank
$(3p + c + r + g) \bmod 9$. Với $T = 1$, ba nhóm ghi ba bank riêng.
Chỉ khi $T = 2$ hoặc 3 mới có các cặp cùng $r + g$ trùng bank,
tối đa 3 phần tử mỗi bank.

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
- Khi trùng bank, ghi trong tối đa 3 chu kỳ và giữ `ready = 0` tới khi xong.
  FIFO xả giữ các mục chờ (xem [mục 6.6](06-hau-xu-ly.md#66-khớp-tốc-độ)).

![Đường đọc và ghi của bộ đệm activation.](figures/build/mem_act_path.svg)

**Các vùng.** Mỗi tensor chiếm một vùng, có cùng $A_0$ ở cả 9 bank. Mỗi bank cần
$\lceil T/9 \rceil \cdot K / S$ từ cho một vùng.

| Tensor | $K$ | Dữ liệu | Ô | Từ mỗi bank ($T = 512$) | Ghi khi | Đọc bởi |
|------------|--------|--------|--------|------------|------------|------------|
| Đầu vào Linear | 576 | Signed 12 | 2 byte | 8.208 | RMSNorm xong | Q, K, V, gate, up, LM head |
| Q | 576 | Signed 8 | 1 byte | 4.104 | Xả Q | QK |
| Context | 576 | Signed 12 | 2 byte | 8.208 | Xả PV | O |
| Product | 1.536 | Signed 12 | 2 byte | 21.888 | Xả up | down |

: Các vùng của bộ đệm activation trong phạm vi matmul engine. Độ rộng dữ liệu
theo numerical contract.

Vùng Q lưu Q sau RoPE theo chiều vật lý: phần tử $(t,\ 64h + c)$ là chiều
$\pi(c)$ của head $h$ (mục 3.1.3). K trong KV cache dùng cùng thứ tự, nên QK
không cần đổi chỉ số.

Ví dụ ước tính dung lượng ở $T = 512$: đỉnh rơi vào pha FFN, khi residual
(8.208 từ, ô 2 byte), đầu vào Linear và product cùng sống, tổng 38.304 từ mỗi
bank, tức 10 URAM288 theo chiều sâu, 90 URAM cho 9 bank. Nếu không lưu đầu vào
Linear thì còn 30.096 từ, 8 URAM theo chiều sâu, 72 URAM.

> **Mở:** Residual nằm trong bộ đệm này hay ở bộ nhớ riêng, có lưu đầu vào Linear
> hay tính RMSNorm trên đường cấp, cách cấp $A_0$ cho từng vùng và số URAM theo
> chiều sâu của mỗi bank (đoạn RMSNorm và residual, đoạn FFN).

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

**Bộ đệm hệ số layer** có hai nửa, mỗi nửa giữ một khối hệ số layer 9.216 từ
(36 KiB).

- Nạp xong hệ số trước khi chạy layer $\ell$. Layer này giữ nửa
  $\ell \bmod 2$ tới khi xong, chỉ sau đó mới được ghi đè.
- Trong lúc layer $\ell$ chạy, DMA nạp hệ số layer $\ell + 1$ vào nửa kia.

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
  ở đoạn 91–95 (bank 1–5). Khối hậu xử lý chép chúng ra thanh ghi và bộ nhớ bảng
  mũ khi bắt đầu layer
  ([mục 6.3.2](06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ)).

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
- $W$ và $F$ về 0 khi bắt đầu LM head của mỗi lượt.

Ví dụ: vòng 5 dùng từ $960 \ldots 1.151$, thuộc yêu cầu 0 và 1, nên chỉ được xả
khi $W \ge 2$. Từ 1.023, từ cuối của ngăn 0, được đọc ở cột 63 của vòng 5; sau
đó $F = 1$ và DMA được ghi yêu cầu 3 vào ngăn 0.

> **Mở:** Thời điểm DMA phát các yêu cầu hệ số LM head (phần 5).

Hệ số đổi embedding sang residual đi cùng bản ghi (mục 3.1.4), không qua
bộ đệm hệ số. Khối hệ số toàn cục giữ tới lần đọc bảng mô tả kế tiếp.

## 3.3. Sinh địa chỉ

Trong các công thức địa chỉ, mọi phép nhân đều nhân với hằng số.
Dùng bộ đếm cộng dồn hoặc ghép bit, không cần bộ nhân.

### 3.3.1. Đọc DDR

| Luồng | Yêu cầu thứ $r$ | Độ dài | Thứ tự phát |
|---|---|---|---|
| W, tile $j$ của mục ở $A_W$ | $A_W + 64K \cdot j + 4.096\, r$, $r = 0 \ldots 64K/4.096 - 1$ | 64 từ | Chế độ chung: $j$ tăng dần, trong tile $r$ tăng dần. Chế độ tách: ở vòng $p$, với mỗi $r$ phát tile $3p$, $3p + 1$, $3p + 2$ |
| Khối hệ số layer $\ell$ ở $A_C(\ell)$ | $A_C(\ell) + 4.096\, r$, $r = 0 \ldots 8$ | 64 từ | $r$ tăng dần |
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
| DDR → bộ đệm hệ số | 512 bit | 36 KiB mỗi layer | 36 KiB mỗi layer | DMA |
| Bộ đệm hệ số → khối hậu xử lý | 1, 3 hoặc 9 từ hệ số | Mỗi mục xả | Mỗi mục xả | Khối hậu xử lý |
| DDR → bộ đệm hệ số LM head | 512 bit | 192 KiB mỗi lượt | 192 KiB mỗi token | DMA |
| DDR → bản ghi embedding | 512 bit | 640 byte mỗi token | 640 byte | DMA |
| Khối QK → bộ đệm điểm | 72 bit | 9 điểm mỗi chu kỳ khi xả QK | Như prefill | Khối hậu xử lý |
| Bộ đệm điểm → khối tạo E | 72 bit | 9 điểm mỗi chu kỳ | Như prefill | Khối tạo E |
| Khối tạo E → bộ cấp cạnh trái | $9 \times 8$ bit | 9 giá trị $E$ mỗi chu kỳ khi PV | Như prefill | Khối tạo E, matmul engine |
| Bộ đệm hệ số layer → thanh ghi hệ số theo head, bảng mũ | 32 bit | 309 từ mỗi layer | Như prefill | Khối hậu xử lý |
| DDR → bảng RoPE | Một từ 32 bit mỗi chu kỳ vào bảng | 1.408 từ mỗi lần đọc bảng mô tả | Như prefill | DMA |

: Các đường vận chuyển của phần này.

Mỗi token decode đọc từ DDR 134.479.872 byte trọng số, $30 \cdot 36.864 + 196.608 = 1.302.528$ byte hệ số và
640 byte embedding, tổng 135.783.040 byte.

> **Mở:** Đường residual, đường ghi logits, đường đọc bảng mô tả và phần còn lại
> của khối hệ số toàn cục (các đoạn sau).

## 3.6. Tổng dung lượng

| Bộ nhớ | URAM288 | BRAM36 | Ghi chú |
|---|---|---|---|
| Bộ đệm nạp trước | 0 | 72 | 288 KiB |
| Bộ đệm activation | 72–90 | 0 | Ước tính ở $T = 512$ |
| KV cache | 192 | 0 | 5,625 MiB dữ liệu |
| Bộ đệm hệ số layer | 0 | 18 | 9 bank × 2 |
| Bộ đệm hệ số LM head | 0 | 3 | Vòng 3.072 từ |
| Bộ gom KV | 0 | 0 | 3.456 byte thanh ghi hoặc LUTRAM |
| Bảng RoPE | 0 | 1,5 | Bảng $\tau$: 1 BRAM18; bit sửa: 1 BRAM36; bảng $\Omega$: LUTRAM |
| Bộ đệm điểm | 0 | 1 | $512 \times 72$ bit |
| Bảng mũ, FIFO E | 0 | 0 | LUTRAM, $9.216 + 32 \cdot 72$ bit |
| Tổng phần đã xác định | 264–282 | 95,5 | |
| Ngân sách một SLR (S4) | $\approx$ 320 | $\approx$ 720 | |

: Tài nguyên bộ nhớ của phần này.

URAM là tài nguyên chật nhất: sau phần này còn khoảng 38–56 khối cho bộ nhớ của
các khối phi tuyến.

> **Mở:** Phần còn lại của khối hệ số toàn cục và bộ nhớ của các khối phi tuyến
> ở các đoạn sau.
