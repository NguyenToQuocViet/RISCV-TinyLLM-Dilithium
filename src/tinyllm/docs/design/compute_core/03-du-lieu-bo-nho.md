---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 3. Dữ liệu và bộ nhớ

## 3.1. Bố trí trong DDR

### 3.1.1. Quy tắc chung

- **DR-03-01** Địa chỉ tính bằng byte, thứ tự little-endian. Với
  [cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ) 512 bit, một word DDR là 64 byte.
- Mỗi ma trận trọng số, khối hệ số hoặc bảng trong DDR là một **mục DDR** của bảng
  mô tả model. Địa chỉ đầu và độ dài của mục DDR đều là bội số của 4.096 byte; nếu
  dữ liệu ngắn hơn, phần cuối được đệm bằng 0.
- **DR-03-02** Công cụ đóng gói quyết định thứ tự các mục DDR. Lõi chỉ tìm các mục DDR theo
  địa chỉ ghi trong bảng mô tả model.

![Ví dụ bố trí DDR và kích thước các mục DDR trong một layer.](figures/build/mem_ddr_map.svg)

### 3.1.2. Bảng mô tả model

**DR-03-03** Bảng mô tả model dài 4 KiB, gồm 1.024 word. Mỗi bản ghi nêu loại,
layer, địa chỉ và độ dài của một mục DDR theo [mục 8.2.1](08-bo-dieu-phoi.md#821-định-dạng-trong-ddr).
Lõi chỉ đọc lại bảng khi lệnh yêu cầu
([B5](00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt)). Bộ điều phối đọc
đủ bảng nhưng chỉ giữ các trường nêu tại
[mục 8.2.2](08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng). Địa chỉ của vùng ghi
logits không nằm trong bảng mà do cổng lệnh cấp
([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)).

### 3.1.3. Trọng số decoder

**DR-03-04** W có $n_{out}$ hàng, mỗi hàng ứng với một kênh ra, và $K$ cột, mỗi cột ứng với
một kênh vào. Tile $j$ gồm 64 hàng $64j \ldots 64j + 63$ và cấp toán hạng cho
mảng trong đúng $K$ chu kỳ.

- Các tile nằm liền nhau theo $j$ tăng dần; word của tile này không xen vào tile
  khác.
- Trong tile $j$, **word $k$** ($k = 0 \ldots K - 1$) chứa cột $k$ của tile:
  byte $n$ của word là $W[64j + n,\ k]$.

Vì vậy phần tử $W[o, i]$ nằm ở

$$
A_W + 64K \lfloor o/64 \rfloor + 64 i + (o \bmod 64),
$$

với $A_W$ là địa chỉ của mục DDR. Ví dụ với ma trận O có $K = 576$, phần tử $W[130, 5]$ thuộc
tile 2, word 5, byte 2, ở $A_W + 73.728 + 320 + 2 = A_W + 74.050$.

![Công cụ đóng gói chuyển vị từng tile W để một cột nằm trọn trong một word DDR.](figures/build/mem_w_tile.svg)

| Ma trận | $n_{out} \times K$ | Số tile | Byte mỗi tile | Byte |
|---|---|---|---|---|
| Q, O | $576 \times 576$ | 9 | 36.864 | 331.776 |
| K, V | $192 \times 576$ | 3 | 36.864 | 110.592 |
| gate, up | $1.536 \times 576$ | 24 | 36.864 | 884.736 |
| down | $576 \times 1.536$ | 9 | 98.304 | 884.736 |

: Trọng số của một layer, tổng 3.538.944 byte. Độ dài mọi tile là bội số của
4.096 byte.

- Mọi ma trận dùng thứ tự kênh vào gốc. Kênh vào của O là $k = 64h + d$ (head
  $h$, chiều $d$), không được xếp lại.
- Trọng số của gate và của up là hai mục DDR riêng.
- **DR-03-05** **Q và K xếp lại hàng trong mỗi head.** Tile $j$ của Q hoặc K là head $j$.
  Hàng thứ $c$ của tile, ứng với cột $c$ của mảng, là hàng $64j + \pi(c)$ của
  W gốc, với $\pi(2i) = i$ và $\pi(2i + 1) = i + 32$, $i = 0 \ldots 31$. Công
  thức địa chỉ ở trên áp dụng cho W đã xếp lại: $W[64j + \pi(c),\ k]$ nằm ở byte
  $c$ của word $k$ trong tile $j$. Ví dụ, hàng gốc 97 của K là chiều 33 của KV
  head 1; vì $\pi(3) = 33$, hàng này nằm ở byte 3 của các word trong tile 1.
- V, O, gate, up và down giữ thứ tự hàng gốc.

### 3.1.4. Bộ mã W dùng chung: LM head và embedding

**DR-03-06** Embedding và LM head dùng chung một bộ mã $qW$ gồm $49.152 \times 576$ mã signed
8 bit (numerical contract). Vì hai nơi dùng cần hai thứ tự dữ liệu khác nhau,
công cụ đóng gói tạo hai bản từ cùng một tensor, mỗi bản chiếm một mục DDR
riêng. Các mã tương ứng của hai bản phải giống nhau từng byte.

**LM head** dùng 768 tile theo mục 3.1.3 với $K = 576$, tổng 28.311.552 byte.

**DR-03-07** **Bản embedding** gồm 49.152 bản ghi 640 byte; bản ghi của hàng $v$ nằm ở
$A_E + 640 v$:

| Byte | Nội dung |
|----|------------------------------|
| 0–575 | $qW[v, i]$, $i = 0 \ldots 575$ |
| 576–579 | Word hệ số đổi mã của hàng $v$ sang mã S8 của đầu ra embedding |
| 580–639 | 0 |

: Bản ghi embedding. Tổng 31.457.280 byte.

**DR-03-08** Lõi đọc một bản ghi cho mỗi token vào. Nếu bản ghi vượt ranh giới 4 KiB, DMA
tách thành hai yêu cầu. Ví dụ, bản ghi $v = 6$ chiếm byte 3.840–4.479 tính từ
$A_E$ nên cần hai yêu cầu, còn $v = 7$ chiếm byte 4.480–5.119 nên chỉ cần một
yêu cầu.

**DR-03-09** **Bảng hệ số LM head** gồm 49.152 word hệ số; word của hàng $o$ nằm ở $A_{LC} + 4o$
và đổi logit từ scale riêng của hàng về scale chung. Bảng dài 196.608 byte.

### 3.1.5. Hệ số

**DR-03-10** Một **word hệ số** 32 bit chứa một [cặp requant](02-so-hoc.md#233-requant).

| Bit | Trường |
|---|---|
| [24:0] | $M$, bù hai 25 bit |
| [31:25] | $s$, bù hai 7 bit |

: Word hệ số.

Trường $M$ chứa được cả unsigned 16 bit và signed 25 bit. Trường $s$ biểu diễn
được $-64 \ldots 63$, nhưng mỗi khối chỉ nhận một khoảng số dịch hẹp hơn. Hai ví
dụ dưới đây minh họa cách đóng gói của lớp đổi scale và lớp phi tuyến.

- $M = 40.000$, $s = 27$: word `0x3600_9C40`.
- $M = -9.000.000$, $s = -3$: word `0xFB76_ABC0`.

**DR-03-11** **Khối hệ số layer** dài 11.264 word (44 KiB), gồm các bảng xếp nối tiếp theo thứ
tự dưới đây. Offset tính bằng word, kể từ đầu khối. DMA nạp 9.216 word đầu vào
[bộ đệm hệ số layer](#325-bộ-đệm-hệ-số) và 2.048 word cuối vào
[bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu) của khối FFN.

| Bảng | Số word | Word thứ $i$ là hệ số của | Offset (word) |
|-------------|---|----------------------|------|
| Đầu ra Q | 576 | Kênh ra $64h + \pi(c)$, với $i = 64h + c$ | 0 |
| Đầu ra K | 192 | Như Q | 576 |
| Đầu ra V (vào V cache) | 192 | Kênh ra $i$ | 768 |
| Đầu ra O | 576 | Kênh ra $i$ | 960 |
| Đầu ra gate | 1.536 | Kênh ra $i$ | 1.536 |
| Đầu ra up | 1.536 | Kênh ra $i$ | 3.072 |
| Đầu ra down | 576 | Kênh ra $i$ | 4.608 |
| Context sau PV | 576 | Head $h$, chiều $d$, với $i = 64h + d$ | 5.184 |
| Hệ số theo head | 21 | $i = 0 \ldots 8$: điểm QK của query head $i$; $9 \ldots 17$: Q sau RoPE của query head $i - 9$; $18 \ldots 20$: K sau RoPE của KV head $i - 18$ | 5.760 |
| Bảng mũ softmax | 288 | Không phải word hệ số: byte $n$ của word $32h + q$ là $T_h[4q + n]$, $q = 0 \ldots 31$ | 5.824 |
| Gamma của RMSNorm trước attention | 576 | Kênh $i$ | 6.144 |
| Gamma của RMSNorm trước FFN | 576 | Kênh $i$ | 6.720 |
| Hệ số vô hướng của RMSNorm và residual | 6 | $i = 0, 1$: đổi tổng bình phương của RMSNorm trước attention, trước FFN; $2, 3$: nhánh trái, nhánh phải của phép cộng sau attention; $4, 5$: như vậy cho phép cộng sau FFN | 7.296 |
| Hệ số tích FFN | 1.536 | Kênh $i$ của tích, cũng là kênh vào $i$ của down | 7.360 |
| Bảng SiLU | 2.048 | Không phải word hệ số: bit [15:0] là $Y_\ell[2i]$, bit [31:16] là $Y_\ell[2i + 1]$; mỗi mã S12 được mở rộng dấu thành 16 bit | 9.216 |

: Các bảng của khối hệ số layer. Mọi word đều là word hệ số, trừ bảng mũ $T_h$ của
softmax và bảng SiLU.

Mỗi bảng bắt đầu ở offset chia hết cho 64, để mỗi tile 64 kênh nằm trọn trong
một đoạn 64 word. Các word nằm giữa hai bảng được đệm bằng 0, gồm cả các word
8.896…9.215.

**DR-03-12** **Khối hệ số toàn cục** chứa các bảng dùng chung cho mọi layer. Khi lệnh có
`cmd_load_desc = 1`, lõi đọc khối này ngay sau bảng mô tả model và giữ nó tới
lần đọc bảng mô tả model kế tiếp. Mỗi word dài 32 bit; offset tính bằng word, kể từ
đầu khối.

| Bảng | Số word | Nội dung word thứ $i$ | Offset (word) |
|-----------|---|------------------------|------|
| $\Omega$ của RoPE | 32 | Bit [25:0] là $\Omega_i$; các bit khác bằng 0 | 0 |
| $\tau$ của RoPE | 257 | Bit [16:0] là $\tau_i$; các bit khác bằng 0 | 64 |
| Bit sửa của RoPE | 1.024 | Bit $2e$ là $\beta_C$ và bit $2e + 1$ là $\beta_S$ của cặp $n = 16i + e$, $e = 0 \ldots 15$, với $n = 32p + j$ | 384 |
| Nút R192 | 193 | Bit [13:0] là $v_i$; các bit khác bằng 0 | 1.408 |
| Gamma của RMSNorm cuối | 576 | Word hệ số của kênh $i$ | 1.664 |
| Hệ số vô hướng của RMSNorm | 2 | $i = 0$: word hệ số đổi tổng bình phương của RMSNorm cuối; $i = 1$: bit [23:0] là mã epsilon $\varepsilon$, các bit khác bằng 0 | 2.240 |

: Các bảng của khối hệ số toàn cục. Định nghĩa của ba bảng RoPE ở
[mục 6.9.2](06-hau-xu-ly.md#692-tạo-c-và-s), của các bảng RMSNorm ở
[mục 6.12](06-hau-xu-ly.md#612-rmsnorm).

Mỗi bảng bắt đầu ở offset chia hết cho 64. Trong các vị trí 0…2.241 có 2.084 word
hữu ích. Các word nằm giữa hai bảng và các word từ 2.242 tới hết 3.071 được đệm bằng
0, nên cả khối dài 12.288 byte trong DDR.

**DR-03-13** Công cụ đóng gói không tạo mục DDR riêng cho hệ số smoothing ở đầu vào Linear, vì
các hệ số này đã được gộp vào hệ số requant.

### 3.1.6. Vùng ghi logits

**DR-03-14** Khi lệnh có `cmd_logits_en` = 1, lõi ghi logits của token cuối vào $n_V$ byte
liên tiếp, bắt đầu từ địa chỉ $A_{LG}$ = `cmd_logits_addr`. Byte $v$ là mã S8
bù hai của logit token $v$, ở scale logits chung của đầu ra LM head.

- Vùng chỉ chứa logits, không có phần đầu (header) và không có byte đệm. Với
  SmolLM2-135M, vùng dài 49.152 byte.
- $A_{LG}$ căn theo `MEM_DW/8`; không cần căn 4 KiB.
- Vùng này không phải là một mục DDR của bảng mô tả model. Phần mềm cấp phát vùng và
  phải bảo đảm vùng không chồng lên bảng mô tả model hay bất kỳ mục DDR nào.

Ví dụ, logit của token 1.000 là byte $A_{LG} + 1.000$; mã `0xF6` là $-10$.

### 3.1.7. Công cụ đóng gói

**DR-03-15** Công cụ đóng gói chạy trên máy tính, nhận W và hệ số của phiên bản số học đang
dùng rồi tạo các mục DDR và bảng mô tả model. Trước khi ghi, công cụ phải:

- Kiểm tra căn lề 4 KiB của các mục DDR.
- Đối chiếu từng byte mã W giữa hai bản của bộ mã W dùng chung.
- Từ chối hệ số không vừa word 32 bit.
- Kiểm tra [cận của dữ liệu nạp](02-so-hoc.md#25-cận-và-tràn-số).

**DR-03-16** Với attention, công cụ còn phải:

- Xếp lại hàng W và bảng hệ số đầu ra của Q, K theo $\pi$.
- Từ chối bộ tham số không dùng RoPE 16 bit ($D_C = 32.767$).
- Sinh ba bảng RoPE và kiểm tra rằng bộ tạo C, S tái tạo đúng mọi mã của ROM
  RoPE trong bộ tham số. Nếu sai dù chỉ một mã, công cụ từ chối bộ tham số.
- Kiểm tra hệ số sau RoPE có $s$ trong 15…16 và bảng mũ có $T_h[0] = 255$ ở mọi
  head và mọi layer.

**DR-03-17** Với R192 và SiLU, công cụ giải mã lại bảng đã đóng gói, đối chiếu kết quả với bộ
mã gốc và từ chối nếu sai dù chỉ một mã.

**DR-03-18** Với FFN và embedding, công cụ còn phải kiểm tra hệ số tích có $s$ trong 20…27 và
word hệ số trong bản ghi embedding có $s$ trong 15…18. Ở cả hai loại, $M$ phải
thuộc lớp đổi scale và bit [24:16] phải bằng 0. Công cụ từ chối bộ tham số nếu
có bất kỳ hệ số nào vi phạm.

**DR-03-19** Với residual và RMSNorm, công cụ còn phải:

- Tạo hệ số đổi scale nhánh với $g = 8$ bit phần lẻ.
- Kiểm tra $s$ của hệ số đổi scale nhánh trái trong 1…15, nhánh phải trong 6…18, hệ số
  gamma trong 15…32 và hệ số đổi tổng bình phương trong −6…19. Công cụ từ chối
  bộ tham số nếu có bất kỳ hệ số nào vi phạm.

**DR-03-20** Công cụ ghi bảng mô tả model theo
[mục 8.2.1](08-bo-dieu-phoi.md#821-định-dạng-trong-ddr), sắp các bản ghi theo
địa chỉ tăng dần. Trước khi xuất, công cụ kiểm tra rằng các khoảng địa chỉ không
vượt không gian địa chỉ và không chồng lấp nhau.

## 3.2. Bộ nhớ trên chip

### 3.2.1. Danh sách

Các bộ nhớ trên chip được dựng từ hai loại khối nhớ của FPGA (AMD UG573):

- **DR-03-21** **BRAM36** có 36 Kb.
  - Dạng SDP (simple dual-port) $512\times72$ có một cổng đọc và một cổng ghi.
    Dạng TDP (true dual-port) cho phép dùng cả hai cổng để đọc, hoặc đọc ở một
    cổng và ghi ở cổng kia tại địa chỉ khác.
  - Với độ rộng 9, 18, 36, 72, các bit parity được ghép vào phía cao của 8, 16,
    32, 64 bit dữ liệu tương ứng. ECC được tắt và mỗi lần ghi phải ghi trọn word.
    Các bit cao dư được ghi 0 và bỏ qua khi đọc.
  - BRAM chứa bit sửa RoPE được ghi theo word 32 bit và được đọc ra từng cặp 2 bit.
  - Bộ đệm điểm dùng đủ 72 bit.
  - FIFO drain ghép bốn khối theo thứ tự từ bit thấp tới bit cao, giữ
    $9\times30$ bit dữ liệu ở phía thấp; 18 bit cao còn lại được ghi 0 và bỏ qua
    khi đọc.
- **DR-03-22** **URAM288** có $4.096\times72$ bit và hai cổng đồng bộ; mỗi cổng đọc hoặc ghi
  một word mỗi chu kỳ. ECC được tắt, `BWE_MODE` đặt là `PARITY_INDEPENDENT` và lõi
  chỉ dùng 64 bit thấp. `BWE[8]` luôn bằng 0; với $0\le i<8$, `BWE[i]` cho phép
  ghi byte $i$. Một lần ghi một phần word phải giữ nguyên các byte còn lại.

| Bộ nhớ | Dữ liệu giữ trên chip | Đọc | Ghi |
|--------|--------------|-----------|----------|
| Trọng số | W của Linear và LM head | Bộ cấp trọng số | DMA |
| Activation | Residual, đầu vào Linear, Q, context, mã SiLU và tích FFN | Bộ cấp activation, khối RMSNorm; khối residual và khối FFN qua cổng B | Hậu xử lý, khối RMSNorm, khối ghi embedding |
| KV cache | K, V của mọi vị trí đã tính | Bộ cấp trọng số | Bộ gom KV |
| Bộ gom KV | Một entry K hoặc V đang ghi; 16 chiều V của mỗi hàng đang gom | Đường ghi KV | Hậu xử lý |
| Hệ số layer | Layer đang chạy và layer kế | Hậu xử lý | DMA |
| Hệ số LM head | Các vòng LM head sắp drain | Hậu xử lý | DMA |
| Hệ số toàn cục | Bảng dùng chung cho mọi layer: ba bảng RoPE, bảng R192, gamma và hệ số của RMSNorm cuối | Khối dùng bảng | DMA |
| Bộ đệm điểm | Điểm QK của một token, 9 head | Khối tạo E | Khối QK |
| Bảng mũ | Bảng mũ của layer đang chạy | Khối tạo E | Khối hậu xử lý, chép từ bộ đệm hệ số layer |
| FIFO E | Giá trị $E$ chờ bộ cấp activation | Bộ cấp activation | Khối tạo E |
| Bảng tổng bình phương | $Q_t$ của mọi token của lượt | Khối RMSNorm | Khối residual, khối ghi embedding |
| Bảng $(u, e)$ | Hệ số chuẩn hóa của mọi token của lượt | Bước 2 của khối RMSNorm | Bước 1 của khối RMSNorm |
| Bảng SiLU | Bảng SiLU của layer đang chạy và layer kế | Khối FFN | DMA |
| Bộ đệm bản ghi | Bản ghi embedding của hai token | Khối ghi embedding | DMA |
| Bộ đệm logits | Logits của hai vòng LM head | DMA | Khối argmax |
| Bảng địa chỉ | Số trang của các mục DDR | DMA | Bộ điều phối |
| FIFO chuyển độ rộng | Dữ liệu đọc của bảng mô tả, các khối hệ số và bảng hệ số LM head, chờ tách thành word 32 bit | Bộ tách word của DMA | DMA |

: **DR-03-23** Các bộ nhớ trên chip và khối đọc, ghi từng bộ nhớ.

### 3.2.2. Bộ đệm trọng số

**DR-03-24** Bộ đệm có 3 làn 512 bit, mỗi làn có một cổng đọc và một cổng ghi độc lập. Trong
cùng một chu kỳ, bộ đệm phải nhận được một word từ DMA trong khi mảng đọc một word
(chế độ chung) hoặc ba word (chế độ tách).

Một làn gồm 15 BRAM36 dạng TDP $1.024\times36$; 15 khối này dùng chung một địa
chỉ đọc 10 bit và một địa chỉ ghi 10 bit. Word 512 bit được thêm 28 bit 0 ở phía cao rồi chia
cho 15 khối; khối $i$ giữ bit $36i$ tới $36i+35$. Khi đang ghi, hai cổng không
được truy cập cùng một địa chỉ. Word từ DMA vào BRAM muộn hơn một chu kỳ, còn
địa chỉ đọc tới BRAM muộn hơn `W_LAT` − 2 chu kỳ, nên một ô không được ghi lại
trong `W_LAT` − 2 chu kỳ sau lệnh đọc cuối của nó. Cách giải phóng chỗ theo trang
4 KiB (chế độ tách) hoặc theo tile (chế độ chung) giữ khoảng cách này ít nhất 64
chu kỳ. Mỗi làn chứa 1.024 word; cả bộ đệm có dung lượng
192 KiB và dùng 45 BRAM36 ở cấu hình mặc định.

![Ba làn của bộ đệm trọng số: độc lập ở chế độ tách, nối thành vòng ở chế độ chung.](figures/build/mem_prefetch_lanes.svg)

**DR-03-25** **Chế độ tách** (LM head và Linear có số token của phép $C\le3$). Làn $g$ chỉ
chứa trọng số của nhóm $g$ và chỉ cấp cho nhóm này. Ở vòng $p$, mỗi chu kỳ nhóm
$g$ đọc một word của tile $3p + g$.

- DMA ghi mẩu 4 KiB (64 word) thứ $r$ của tile $3p + g$ vào làn $g$. Ba mẩu thứ $r$
  của ba tile nằm ở cùng vị trí trong ba làn.
- Ba làn có chung vị trí đọc $q$ ($0 \ldots 1.023$, quay vòng). Nhóm $g$ đọc
  word $q$ của làn $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ, do độ lệch thời gian giữa
  các nhóm.

**DR-03-26** **Chế độ chung** (Linear có số token của phép $C\ge4$).

- Ba làn nối thành một vòng 3.072 word: vị trí $a$ nằm ở làn $\lfloor a/1.024
  \rfloor$, word $a \bmod 1.024$ của làn đó.
- Tile $j$ chiếm $K$ vị trí liền nhau. Với mỗi khối token, mảng đọc lại tile từ
  đầu, tổng cộng $\lceil T/9 \rceil$ lần. Chỗ của tile chỉ được giải phóng sau
  lần đọc cuối.
- Trong lúc mảng đọc tile hiện tại, DMA ghi tile kế vào phần khác của vòng, kể
  cả khi hai phần nằm trên cùng một làn.

### 3.2.3. Bộ đệm activation

**DR-03-27** Một tensor activation là một bảng $T$ hàng × $K$ cột: hàng là token $t$ của lượt
($0 \ldots T - 1$), cột là kênh $k$. Với Q và context, kênh $k = 64h + d$ là
chiều $d$ của head $h$.

| Phép | Truy cập | Các phần tử trong một chu kỳ |
|---------|-----------------|------------------|
| Linear, chế độ chung | Ghi khi drain | 9 token $9i \ldots 9i + 8$, cùng kênh ra $k$ |
| Linear, chế độ chung | Đọc | 9 token $9i \ldots 9i + 8$, cùng kênh vào $k$ |
| Linear, chế độ tách | Ghi khi drain | $C$ token, mỗi token 3 kênh $64(3p + g) + c$, $g = 0, 1, 2$ |
| Linear tách | Đọc | $C$ token, cùng kênh $k$ |
| LM head | Đọc | Kênh $k$ của token cuối |
| QK | Đọc Q | 1 token $t$, 9 head ở cùng chiều $d$ |
| PV | Ghi context khi drain | 1 token $t$, 9 head ở cùng chiều $c$ |
| O, down | Khối residual đọc rồi ghi vùng residual qua cổng B | Như ghi Linear chung hoặc tách |
| gate | Khối FFN ghi vùng product qua cổng B | Như ghi Linear chung hoặc tách |
| up | Khối FFN đọc rồi ghi vùng product qua cổng B | Như ghi Linear chung hoặc tách |
| Embedding | Khối ghi embedding ghi vùng residual | 1 token $t$, 1 kênh $k$ |
| RMSNorm | Đọc vùng residual; ghi vùng đầu vào Linear | 9 token $9i \ldots 9i + 8$, cùng kênh $k$ |

: Các kiểu truy cập bộ đệm activation. Với Linear tách, $C$ là số token của
phép.

Khi một phép chỉ chạy cho token cuối, token đầu của phép là $t_0=T-1$ và $C=1$.

**DR-03-28** **Bank và địa chỉ.** Bộ đệm có 9 **bank**. Mỗi bank là một cột URAM288 ghép theo
chiều sâu. Cổng A dùng để đọc, cổng B dùng để ghi; riêng khối residual và khối
FFN đọc qua cổng B. Đặt $j=\lfloor k/64\rfloor$ và $c=k\bmod64$. Phần tử của
token $t$, kênh $k$ nằm ở bank $b(t,k)$, trong đó hàm $F$ lặp lại sau mỗi 9
tile:

$$
F(j)=3(j\bmod3)+(\lfloor j/3\rfloor\bmod3),\qquad
b(t,k)=(t+c+F(j))\bmod9.
$$

Địa chỉ của phần tử trong bank là $a(t,k)=A_0+\lfloor t/9\rfloor K+k$. Gốc $A_0$
của một vùng giống nhau ở cả 9 bank. Mọi phép modulo lấy phần dư không âm, kể cả
khi tính ngược từ số bank ra làn.

**DR-03-29** **Ô phần tử.** Mỗi word URAM chứa $S$ ô.

- Vùng có dữ liệu tới 8 bit: ô 1 byte, $S = 8$ ô mỗi word. Ô $s$ là byte $s$.
- Vùng có dữ liệu 9–16 bit: ô 2 byte, $S = 4$ ô mỗi word. Ô $s$ là byte $2s$ và
  $2s + 1$. Giá trị 12 bit được lưu mở rộng dấu thành 16 bit.
- Phần tử ở địa chỉ $a$ nằm ở word $\lfloor a/S \rfloor$, ô $a \bmod S$. $A_0$ chia
  hết cho $S$.
- Mỗi lần ghi chỉ bật cho phép ghi ở các byte của ô đó.

![Ô phần tử trong một word URAM: 4 ô 2 byte hoặc 8 ô 1 byte trong 64 bit dữ liệu; 8 bit parity không dùng.](figures/build/mem_act_slot.svg)

Ví dụ: tensor residual có $K = 576$, $A_0 = 0$. Phần tử $t = 20$, $k = 100$ nằm
ở bank $(20+36+3)\bmod 9=5$, địa chỉ $2\cdot576+100=1.252$, tức word 313, ô 0.

![Khung viền đậm chỉ 9 token cùng kênh. Ô nền xám chỉ token 4, chiều 2 của ba head đầu ở bank 6, 0, 3.](figures/build/mem_act_bank.svg)

**DR-03-30** **Cổng A (đọc).** Sau khi đọc, bộ xoay đưa dữ liệu của bank $(m+\rho)\bmod9$ về
làn $m$. Bộ xoay gồm hai tầng, xoay theo bội của 3 rồi xoay 0–2; với QK, tầng
cuối gộp cả phép đổi thứ tự head. Chỉ các làn có trong mask của yêu cầu đọc mới
được bật.

- **Linear, LM head và RMSNorm** đọc cùng địa chỉ $a(t_b,k)$ ở các bank, với
  $\rho=(t_b+c+F(j))\bmod9$. Token mốc $t_b$ được chọn như sau.
  - Linear chung và RMSNorm: $t_b=9i$, kể cả khi khối token của RMSNorm chỉ bật
    một làn.
  - Linear tách: $t_b=t_0$. Mỗi token $t_b+r$ được đọc một lần rồi cấp cho cả ba
    nhóm.
  - LM head: $t_b=T-1$. Ví dụ, với $T=512$ và $k=0$, LM head đọc bank 7 tại
    $A_0+56\cdot576$ vào làn 0 để cấp cho hàng 0, 3 và 6.
- **QK** dùng $\rho=(t+d)\bmod9$. Bank $b$ đọc địa chỉ $a(t,64h+d)$ với
  $h=F((b-\rho)\bmod9)$. Sau bộ xoay, head $h$ lấy dữ liệu ở làn $F(h)$. Trên
  chín head, $F=(0,3,6,1,4,7,2,5,8)$ và $F(F(h))=h$.

**DR-03-31** **Cổng B (ghi và đọc lại).** Mỗi giao dịch truy cập tối đa chín phần tử $(t,k)$
của cùng một chiều. Mạch định tuyến đưa từng làn tới bank $b(t,k)$ và trả dữ
liệu đọc về theo thứ tự làn ban đầu. Ghi và đọc lại dùng cùng một ánh xạ.
Một giao dịch phải thuộc một trong ba kiểu: hàng (chín token liền nhau, một
kênh), nhóm (Linear tách, ba token liền nhau ở ba nhóm) hoặc head (một token,
chín head). Cả chín làn đều mang tọa độ đúng kiểu, kể cả làn bị mask, vì bộ đệm
suy ra kiểu từ chúng và lấy token, kênh gốc từ làn 0. Các làn được bật phải có
cùng $\lfloor t/9\rfloor$.

- Trong mọi kiểu truy cập, các làn luôn rơi vào các bank khác nhau, nên mỗi bank
  có tối đa một truy cập, kể cả khi chỉ bật một phần các làn:
  - Với Linear chung và RMSNorm, các làn khác nhau ở $t\bmod9$.
  - Với Q và context truy cập theo head, các làn khác nhau ở $F(h)$.
  - Với Linear tách, $j=3p+g$ và $m=3g+r$, nên bank là
    $(t_0+c+(p\bmod3)+m)\bmod9$.
- Mỗi lần đọc lại của khối residual hoặc khối FFN (khi drain up) chiếm cổng B
  đúng một chu kỳ và được ưu tiên hơn lần ghi. Dữ liệu đọc, cùng mask và phép hoán
  vị đã được làm trễ tương ứng, trả về sau `B_LAT` chu kỳ.
- **DR-03-32** Cổng B chỉ ghi tại cạnh handshake, và ghi đồng thời mọi làn hợp lệ.

![Đường đọc và ghi của bộ đệm activation.](figures/build/mem_act_path.svg)

**DR-03-33** **Các vùng.** Mỗi tensor chiếm một vùng, có cùng $A_0$ ở cả 9 bank. Mỗi bank cần
$\lceil T/9 \rceil \cdot K / S$ word cho một vùng.

| Tensor | $K$ | Dữ liệu | Ô | Word mỗi bank ($T = 512$) | Ghi khi | Đọc bởi |
|------------|--------|--------|--------|------------|------------|------------|
| Residual | 576 | Signed 16; mã embedding S8 mở rộng dấu | 2 byte | 8.208 | Ghi embedding; drain O, down | Khối residual, khối RMSNorm |
| Đầu vào Linear | 576 | Signed 12 | 2 byte | 8.208 | Bước 2 của khối RMSNorm | Q, K, V, gate, up, LM head |
| Q | 576 | Signed 8 | 1 byte | 4.104 | Drain Q | QK |
| Context | 576 | Signed 12 | 2 byte | 8.208 | Drain PV | O |
| Product | 1.536 | Signed 12 | 2 byte | 21.888 | Drain gate (mã SiLU); drain up (tích, ghi đè) | Khối FFN qua cổng B khi drain up; down |

: Các vùng của bộ đệm activation. Độ rộng dữ liệu
theo numerical contract.

**DR-03-34** Vùng Q lưu Q sau RoPE theo chiều sau hoán vị: phần tử $(t,\ 64h + c)$ là chiều
$\pi(c)$ của head $h$ (mục 3.1.3). K trong KV cache dùng cùng thứ tự, nên QK
không cần đổi chỉ số.

Vùng residual giữ một vector 576 mã cho mỗi token suốt lượt. Mã embedding được
ghi vào đây trước layer 0; mỗi phép cộng residual ghi đè mã cũ tại chỗ.

| Vùng | $A_0$ (phần tử) | Word đầu | Word cuối |
|---|---|---|---|
| Residual | 0 | 0 | 8.207 |
| Đầu vào Linear | 32.832 | 8.208 | 16.415 |
| Q | 131.328 | 16.416 | 20.519 |
| Context | 82.080 | 20.520 | 28.727 |
| Product | 65.664 | 16.416 | 38.303 |

: Vị trí các vùng trong mỗi bank. $A_0$ tính theo ô của vùng (ô 1 byte với Q, ô
2 byte với các vùng khác), nên $A_0 / S$ là word đầu.

- Vị trí các vùng tính cho $T = 512$ và giữ nguyên với mọi $T$.
- Vùng product dùng chung chỗ với vùng Q và vùng context, vì thời gian sử dụng
  của chúng không chồng nhau. Q và context chỉ được dùng từ lúc drain Q tới hết O.
  Product chỉ được dùng từ lúc drain gate tới hết down, sau khi RMSNorm trước FFN
  đã chạy xong.
- **DR-03-35** Mức sử dụng lớn nhất là 38.304 word mỗi bank. Mỗi bank gồm $D = 10$ URAM288 theo
  chiều sâu (40.960 word), nên bộ đệm dùng 90 URAM.

Ví dụ: phần tử $t = 20$, $k = 100$ của vùng product nằm ở bank 5, địa chỉ
$65.664 + 2 \cdot 1.536 + 100 = 68.836$, tức word 17.209, ô 0.

### 3.2.4. KV cache

KV cache giữ K và V của cả 30 layer qua các lệnh.

Trong mục này, $\ell$ là layer ($0 \ldots 29$), $g$ là KV head ($0 \ldots 2$),
$p$ là vị trí ($0 \ldots 511$), $d$ là chiều ($0 \ldots 63$), và khối key
$b = \lfloor p/64 \rfloor$ là 64 vị trí liền nhau.

**DR-03-36** **Bố trí.**

- KV cache có 3 bank. Bank $g$ chứa KV head $g$ của mọi layer. Mỗi word dài 64 byte.
- **Word K** $(\ell, b, d)$ ở địa chỉ $1.024\,\ell + 64b + d$: byte $n$ là
  $K[64b + n,\ d]$ của head $g$, layer $\ell$.
- **Word V** $(\ell, p)$ ở địa chỉ $1.024\,\ell + 512 + p$: byte $n$ là $V[p,\ n]$.
- Mỗi layer chiếm 1.024 word: 8 khối key × 64 chiều cho K, 512 vị trí cho V. Mỗi
  bank có 30.720 word, địa chỉ 15 bit.
- Bộ sinh địa chỉ ghép địa chỉ K thành $\{\ell[4{:}0],\ 0,\ b[2{:}0],\ d[5{:}0]\}$
  và địa chỉ V thành $\{\ell[4{:}0],\ 1,\ p[8{:}0]\}$. Với K, $b=p[8{:}6]$
  và byte trong word là $p[5{:}0]$.
- **DR-03-37** **Vật lý:** mỗi bank gồm 8 URAM288 cạnh nhau (URAM $i$ giữ byte $8i \ldots
  8i + 7$) × 8 URAM288 theo chiều sâu (32.768 word), tức 64 URAM. Cả KV cache dùng
  192 URAM. Các URAM288 theo chiều sâu, ở KV cache cũng như ở bộ đệm activation,
  nối bằng đường cascade riêng; mỗi cột bật `OREG` và hai tầng thanh ghi cascade,
  nên đọc mất `URAM_LAT` = 4 chu kỳ.

![Layout của một bank KV. Một word K chứa cùng một chiều của 64 key liền nhau; một word V chứa 64 chiều của một key.](figures/build/mem_kv_layout.svg)

Ví dụ: layer 2, KV head 1, vị trí 70, chiều 5. Phần tử K nằm ở bank 1, địa chỉ
$2.048 + 64 + 5 = 2.117$, byte 6. Phần tử V nằm ở bank 1, địa chỉ
$2.048 + 512 + 70 = 2.630$, byte 5.

**DR-03-38** **Đọc.** Ở chu kỳ $d$ của khối key $b$, QK đọc word K $(\ell, b, d)$; ở chu kỳ $l$,
PV đọc word V $(\ell, l)$. Địa chỉ đi qua cổng A của bank 0, 1 rồi 2, mỗi bank
chậm hơn bank trước một chu kỳ; bank $g$ trả word sau `KV_LAT` $+ g$ chu kỳ kể
từ lệnh đọc, đúng thứ tự mà các nhóm hàng của mảng dùng.

**DR-03-39** **Ghi.** Khối hậu xử lý đưa K (sau requant, RoPE và quantize KV8) và V (sau
requant vào V cache) tới bộ gom KV theo từng entry. Mỗi entry mang một chiều của
các token trong tile, một byte mỗi hàng. Mỗi kết quả của RoPE gồm hai chiều liền
nhau nên được đưa thành hai entry, chiều chẵn trước. Các chiều của một tile V tới
theo thứ tự 0…63. Ở chế độ chung, tile $j$ của Linear K hoặc V là KV head $j$ và
hàng $m$ là token $9i + m$. Ở chế độ tách, hàng $m = 3g + r$ là head $g$, token
$r$.

**DR-03-40** Bộ gom KV có một thanh ghi nhận entry, sau đó chia hai đường.

- **K** được ghi thẳng, vì một entry đã đúng thứ tự byte của word K: bộ gom xoay
  hàng $m$ về byte của vị trí $p$ trong word và chỉ bật các byte của hàng hợp lệ.
- **V** phải chuyển vị: mỗi hàng gom 16 chiều liền nhau. Hàng $r$ được làm trễ
  $r$ chu kỳ nên chín hàng đủ dữ liệu lần lượt, mỗi chu kỳ một hàng, và được ghi
  theo đúng thứ tự đó.

Các quy tắc còn lại của đường ghi như sau.

- **DR-03-41** Ở chế độ tách, một entry K ghi mọi bank liên quan trong cùng một
  chu kỳ, chung địa chỉ và mask byte. Với V, ba hàng của head $g$ ghi vào bank
  $g$, lần lượt từng hàng như ở chế độ chung.
- **DR-03-42** Khi có `kill`, mọi bit valid của đường ghi bị xóa; không có lần ghi
  nào tại cạnh `kill` hoặc sau đó.
- **DR-03-43** **Ghi một entry K:** bộ gom ghi word K $(\ell, b, d)$, đặt giá trị
  của token ở vị trí $p$ vào byte $p \bmod 64$. Nếu các token của entry nằm ở hai
  khối key, bộ gom ghi hai lần liên tiếp, khối nhỏ trước.
- **DR-03-44** **Ghi V:** mỗi 16 chiều liền nhau của một token được ghi một lần,
  vào 16 byte thẳng hàng của word V $(\ell, p)$; mỗi token cần bốn lần ghi.
- Mỗi bank ghi tối đa một word mỗi chu kỳ qua cổng B. Hàng có `drn_mask = 0` không được
  ghi.

Một tile K cần 64 lần ghi mỗi bank nếu nằm trong một khối key (kể cả khi decode),
hoặc 128 lần nếu trải qua hai khối. Một tile V cần bốn lần ghi cho mỗi token. Bộ
gom đặt `ready` về 0 một chu kỳ khi một entry K phải ghi hai lần, và trong lúc một
entry K phải chờ V ghi xong các hàng đã gom. Trong lúc FIFO ra của khối hậu xử lý
phải chờ, đường ghi URAM vẫn chạy độc lập. Thiết kế không được giả định một
khoảng cách tối thiểu giữa hai tile ở đầu vào bộ gom.

Ví dụ, với $L_{prev} = 0$, khối token 7 gồm các vị trí $63 \ldots 71$. Với mỗi
$d$, bộ gom ghi byte 63 của word K $(\ell, 0, d)$ và byte $0 \ldots 7$ của word
$(\ell, 1, d)$.

**DR-03-45** KV cache báo **ghi xong** khi bộ gom đã nhận entry cuối của cả K và V trong
layer, đường ghi đã rỗng và lần ghi cuối đã vào URAM. K và V
của mọi token trong lượt phải ghi xong trước khi QK của layer đó bắt đầu. Vị trí
chưa ghi không cần xóa, vì QK đưa 0 vào cột của key không hợp lệ và PV chỉ đọc
vị trí nhỏ hơn $L$.

Với word K, $d$ là chiều sau hoán vị, tức chiều $\pi(d)$ của head (mục 3.1.3).
Với word V, $d$ là chiều gốc. Khối RoPE nằm trước bộ gom, nên bộ gom chỉ
nhận K đã quay.

### 3.2.5. Bộ đệm hệ số

**DR-03-46** **Bộ đệm hệ số layer** có hai nửa, mỗi nửa giữ 9.216 word đầu của một khối hệ số
layer (36 KiB). 2.048 word cuối của khối nằm ở
[bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu).

- Hệ số của layer $\ell$ phải được nạp xong trước khi layer này chạy. DMA chỉ
  được ghi đè nửa $\ell \bmod 2$ sau sự kiện giải phóng nửa hệ số ở mục 5.5.
- Trong lúc layer $\ell$ chạy, DMA nạp hệ số layer $\ell + 1$ vào nửa kia.
  Cuối lượt, DMA prefetch hệ số layer 0 cho lượt sau.
- Mỗi BRAM36 nhận một word hệ số mỗi chu kỳ từ bộ tách word của DMA, và chỉ ghi khi
  nửa của nó đang được nạp. Đường ghi có một tầng thanh ghi sau phép chọn bank,
  nên word vào RAM muộn hơn một chu kỳ.

**DR-03-47** **Bank.** Bộ đệm hệ số layer chia thành 9 bank, mỗi bank đọc một word mỗi chu kỳ.
Gọi $i$ là chỉ số của word trong khối hệ số layer và $j = \lfloor i/64 \rfloor$ là
**đoạn** 64 word chứa nó. Word $i$ của nửa $h$ nằm ở

$$
b = j \bmod 9, \qquad a = 1.024\,h + 64 \lfloor j/9 \rfloor + (i \bmod 64),
$$

với $b$ là bank và $a$ là địa chỉ trong bank.

- Phần hệ số trước bảng SiLU có 144 đoạn, mỗi bank giữ 16 đoạn, tức 1.024 word, của mỗi nửa.
  $a$ rộng 11 bit và là phép ghép bit $\{h,\ \lfloor j/9 \rfloor[3{:}0],\ i[5{:}0]\}$.
- Mỗi bank gồm 2 BRAM36 ở dạng $1.024 \times 36$, mỗi khối giữ một nửa. Cả bộ đệm
  dùng 18 BRAM36.
- Ba đoạn liên tiếp của Linear tách và chín đoạn của PV nằm ở các bank
  khác nhau theo [ánh xạ từng làn](06-hau-xu-ly.md#631-hệ-số-của-từng-làn).
- 21 word của bảng hệ số theo head nằm ở đoạn 90 (bank 0); 288 word của bảng mũ nằm
  ở đoạn 91–95 (bank 1–5); 6 hệ số vô hướng của RMSNorm và residual nằm ở đoạn
  114 (bank 6).
- Khối RMSNorm đọc từng word gamma và hệ số đổi tổng bình phương từ bộ đệm này,
  qua bộ đọc hệ số của khối hậu xử lý, vào lúc đường drain không đọc bộ đệm.
- 1.536 word hệ số tích FFN nằm ở đoạn 115–138. Khi drain up, mỗi entry cần cả hệ
  số tích và hệ số của up; hai loại word hệ số này được đọc ở hai chu kỳ liền
  nhau, hệ số của up trước.

Ví dụ: word 5.445 (context, head 4, chiều 5) của nửa 1 thuộc đoạn 85, nằm ở bank
$85 \bmod 9 = 4$, địa chỉ $1.024 + 64 \cdot 9 + 5 = 1.605$.

**DR-03-48** **Bộ đệm hệ số LM head** là một vòng 3.072 word, gồm 3 **slot** 1.024 word. Mỗi
slot giữ đúng một yêu cầu đọc DMA 4 KiB của bảng hệ số LM head; yêu cầu $r$
được ghi vào slot $r \bmod 3$. Word $n$ của bảng, tức hệ số của hàng $n$ của bộ
từ vựng, nằm ở vị trí $q = n \bmod 3.072$, bank
$\lfloor q/64 \rfloor \bmod 3$, địa chỉ
$64 \lfloor q/192 \rfloor + (q \bmod 64)$.

- Mỗi bank giữ 1.024 word trong một BRAM36 dạng $1.024 \times 36$; cả bộ đệm dùng
  3 BRAM36.
- Entry drain ở vòng $p$, cột $c$ cần hệ số của hàng $192p + 64g + c$ cho nhóm
  $g = 0, 1, 2$. Hàng này nằm ở bank $g$, nên 3 word hệ số của một entry drain
  được đọc trong cùng một chu kỳ.
- **DR-03-49** Hai bộ đếm điều khiển vòng: $W$ là số yêu cầu đã ghi xong vào bộ đệm, $F$ là
  số slot đã dùng xong. DMA chỉ ghi yêu cầu $r$ khi $r < F + 3$. Khối hậu xử lý
  chỉ lấy entry drain của vòng $p$ khi $192(p + 1) \le 1.024\,W$.
- Word cuối của mỗi slot có chỉ số $n$ với $n \bmod 64 = 63$, nên được đọc ở cột
  63 của một vòng. Các vòng được drain theo thứ tự tăng dần, nên khi entry drain
  đó qua tầng đọc hệ số thì cả slot đã dùng xong, và $F$ tăng 1.
- $W$ và $F$ về 0 khi nhận lệnh.

Ví dụ: vòng 5 dùng word $960 \ldots 1.151$, thuộc yêu cầu 0 và 1, nên chỉ được drain
khi $W \ge 2$. Word 1.023, word cuối của slot 0, được đọc ở cột 63 của vòng 5; sau
đó $F = 1$ và DMA được ghi yêu cầu 3 vào slot 0.

Hệ số đổi hàng embedding sang mã S8 nằm trong chính bản ghi embedding, không qua
bộ đệm hệ số.

## 3.3. Sinh địa chỉ

**DR-03-50** Trong các công thức địa chỉ, mọi phép nhân đều nhân với hằng số. Vì vậy các bộ
sinh địa chỉ dùng bộ đếm cộng dồn, ghép bit hoặc nhân hằng số bằng mạch cộng,
không cần DSP.

### 3.3.1. Đọc và ghi DDR

| Luồng | Yêu cầu thứ $r$ | Độ dài | Thứ tự phát |
|----------|------------|---------|--------------|
| W, tile $j$ của mục DDR ở $A_W$ | $A_W + 64K \cdot j + 4.096\, r$, $r = 0 \ldots 64K/4.096 - 1$ | 64 word | Chế độ chung: $j$ tăng dần, trong tile $r$ tăng dần. Chế độ tách: ở vòng $p$, với mỗi $r$ phát tile $3p$, $3p + 1$, $3p + 2$ |
| Khối hệ số layer $\ell$ ở $A_C(\ell)$ | $A_C(\ell) + 4.096\, r$, $r = 0 \ldots 10$ | 64 word | $r$ tăng dần. Yêu cầu 0–8 vào bộ đệm hệ số layer, 9–10 vào bảng SiLU |
| Bảng hệ số LM head ở $A_{LC}$ | $A_{LC} + 4.096\, r$, $r = 0 \ldots 47$ | 64 word | $r$ tăng dần, theo tiến độ LM head |
| Bản ghi embedding $v$ | $A_E + 640 v$ | 10 word; tách thành 2 yêu cầu nếu vắt qua ranh giới 4 KiB | Theo thứ tự token |

: **DR-03-51** Yêu cầu đọc DDR. Độ dài tính bằng word 64 byte.

![Thứ tự DMA đọc W. Mỗi ô là một yêu cầu 4 KiB, số trong ô là thứ tự phát.](figures/build/mem_dma_order.svg)

- Ví dụ chế độ tách: Q ở vòng $p = 1$ dùng tile 3, 4, 5. Ba yêu cầu đầu ở
  $A_W + 110.592$, $A_W + 147.456$ và $A_W + 184.320$; yêu cầu thứ tư ở
  $A_W + 114.688$.
- Ví dụ embedding: bản ghi $v = 6$ bắt đầu ở $A_E + 3.840$. Yêu cầu thứ nhất là
  4 word ở $A_E + 3.840$; yêu cầu thứ hai là 6 word ở $A_E + 4.096$.
- Với W, $j < 768$ (10 bit), $r < 24$ (5 bit). Chỉ số $r$ của bảng hệ số
  LM head chạy tới 47 nên cần ít nhất 6 bit. Với embedding,
  $v < 49.152$ (16 bit) và $640v = 512v + 128v$.

**DR-03-52** **Ghi logits.** Khi lệnh có `cmd_logits_en` = 1, sau khi slot của vòng $p$ của
bộ đệm logits đầy, DMA ghi 192 byte của slot vào $A_{LG} + 192p$, gồm
$192 / ($`MEM_DW`$/8)$ word, tức 3 word với `MEM_DW` = 512. Nếu đoạn này vắt qua
ranh giới 4 KiB, DMA tách thành hai yêu cầu tại ranh giới. Các vòng được ghi
theo $p$ tăng dần.

Ví dụ với $A_{LG}$ căn 4 KiB: vòng 21 ghi byte 4.032–4.223. Yêu cầu thứ nhất là
1 word ở $A_{LG} + 4.032$; yêu cầu thứ hai là 2 word ở $A_{LG} + 4.096$.

**DR-03-53** **Bảng mô tả và khối toàn cục.** DMA đọc 4.096 byte của bảng mô tả model từ
`cmd_model_addr`. Gọi $x$ là phần dư của địa chỉ này khi chia cho 4.096. DMA đọc
$4.096-x$ byte đầu; nếu $x>0$, DMA đọc tiếp $x$ byte còn lại bằng yêu cầu thứ
hai. Thứ tự byte được giữ nguyên.

**DR-03-54** Khối hệ số toàn cục được đọc bằng ba yêu cầu 4 KiB, ở địa chỉ của mục DDR loại 11
cộng $4.096r$ với $r=0,1,2$. Trong 3.072 word 32 bit nhận được, chỉ các word thuộc
các bảng ở mục 3.1.5 được ghi vào đích.

### 3.3.2. Bộ đệm trọng số

- **DR-03-55** **Chế độ tách:** vị trí $q$ rộng 10 bit, quay vòng tự nhiên $0 \ldots 1.023$.
  Word $q$ dùng trực tiếp địa chỉ $q[9{:}0]$ trong mỗi làn.
- **Chế độ chung:** vị trí $a$ rộng 12 bit, quay từ 3.071 về 0. Làn là $a[11{:}10]$,
  word trong làn là $a[9{:}0]$, nên không cần phép chia.
- Mỗi lần đọc lại tile, vị trí đọc quay về vị trí đầu của tile.

### 3.3.3. Bộ đệm activation

- **DR-03-56** Mỗi cổng có một bộ sinh địa chỉ nhận token đầu $t$ (9 bit) và kênh
  đầu $k$ (11 bit) của giao dịch. Bộ này tính $i = \lfloor t/9 \rfloor$,
  $t \bmod 9$ và $(c+F(j)) \bmod 9$, rồi nhân $i$ với hằng số $K$.
- Giá trị $F$ được tra theo $j\bmod9$ hoặc theo chỉ số head, rồi cộng modulo 9
  theo công thức bank ở mục 3.2.3.
- Địa chỉ phần tử $a$ rộng $\lceil \log_2(S \cdot 4.096 \cdot D) \rceil$ bit, với
  $D$ là số URAM288 theo chiều sâu của mỗi bank.

### 3.3.4. KV cache

Bộ sinh địa chỉ dùng cách ghép 15 bit ở [mục 3.2.4](#324-kv-cache).

### 3.3.5. Bộ nhớ của attention

| Bộ nhớ | Địa chỉ | Độ rộng địa chỉ |
|---|---|---|
| Bộ đệm điểm | Key $l$ | 9 bit |
| Bảng $\Omega$ | Cặp $j$ | 5 bit |
| Bảng $\tau$ | $i_0$ và $i_1$, $0 \ldots 256$ | 9 bit |
| Bảng bit sửa | $\{p[8{:}0],\ j[4{:}0]\}$ | 14 bit |
| Bảng mũ của head $h$ | Word $d[6{:}2]$, byte $d[1{:}0]$ | 5 bit |

: **DR-03-58** Địa chỉ trong các bộ nhớ của khối RoPE và softmax.

Trong bộ đệm hệ số layer, word $5.760 + n$ của bảng hệ số theo head và word
$5.824 + n$ của bảng mũ nằm ở bank và địa chỉ theo mục 3.2.5. Ví dụ, word 5.961
(bảng mũ, head 4, $d = 36 \ldots 39$) thuộc đoạn 93, nên ở bank $93 \bmod 9 = 3$,
địa chỉ $64 \cdot 10 + 9 = 649$ của nửa 0.

### 3.3.6. Bộ nhớ của FFN, embedding và argmax

| Bộ nhớ | Địa chỉ | Độ rộng địa chỉ |
|--------|--------------------------|--------|
| Bảng SiLU, nửa $h$ | Chỉ số $q_g + 2.048$ = $\{\overline{q_g[11]},\ q_g[10{:}0]\}$ | 12 bit |
| Mã embedding | Slot $t[0]$, word nội bộ $\lfloor k/64 \rfloor$, byte $k\bmod64$ với $0\le k<576$ | 1 + 4 + 6 bit |
| Hệ số embedding | Thanh ghi của slot $t[0]$, chốt bit [31:0] của word nội bộ 9 | 1 bit |
| Bộ đệm logits | Slot $p[0]$, byte $64g + c$ | 1 + 8 bit |

: **DR-03-59** Địa chỉ trong các bộ nhớ của khối FFN, khối ghi embedding và khối argmax.

## 3.4. Chuyển vị

| Dữ liệu | Thứ tự tạo ra hoặc lưu gốc | Thứ tự nơi dùng cần | Đổi ở đâu |
|-----------|-----------|---------|-------------|
| W decoder, W LM head | Theo hàng $[out, in]$ | Mỗi word là byte $k$ của 64 hàng | Công cụ đóng gói |
| Hàng W của Q, K | Chiều $j$ và $j + 32$ của head cách nhau 32 hàng | Cặp RoPE ra ở hai cột liền nhau | Công cụ đóng gói xếp lại hàng trong mỗi head |
| Bộ mã W cho embedding | Theo hàng | Một hàng liền | Công cụ đóng gói tạo bản theo hàng |
| Đầu ra Linear sang Linear kế, Q sang QK, context sang O | Mỗi entry drain là một cột của 9 hàng | Theo kiểu đọc của phép sau | Không đổi thứ tự; cách chia bank lệch phục vụ được cả hai kiểu truy cập |
| K | Mỗi entry ra của khối RoPE là hai chiều của các token | Mỗi word là một chiều của 64 key | Bộ gom KV, ghi theo byte |
| V | Mỗi entry drain là một chiều của các token | Mỗi word là 64 chiều của một token | Bộ gom KV, gom 16 chiều rồi ghi 16 byte |
| Cột của $W_O$ | Thứ tự kênh gốc | Thứ tự kênh gốc | Không đổi |
| Mã SiLU sang phép nhân với up | Entry drain gate của tile $j$ | Entry drain up của tile $j$, cùng thứ tự | Không đổi; hai entry dùng cùng phần tử của vùng product |
| Logits | Mỗi entry drain LM head mang 3 ID cách nhau 64 | ID tăng dần trong DDR | Bộ đệm logits gom một vòng 192 ID liền nhau |

: **DR-03-60** Các chỗ đổi thứ tự dữ liệu.

## 3.5. Các đường truyền dữ liệu

Ở 300 MHz, DDR cấp duy trì 44,7–57,7 byte mỗi chu kỳ (S2, S3).

| Đường | Độ rộng | Prefill ($T = 512$) | Decode | Điều khiển |
|------------|------|----------|--------|-------|
| DDR → bộ đệm trọng số | 512 bit | Nhu cầu trung bình $64/\lceil T/9\rceil$ byte mỗi lần phát chung, tức 1,1 | Tối đa 64 byte mỗi chu kỳ | DMA |
| Bộ đệm trọng số → bộ cấp trọng số | 512 hoặc 1.536 bit | Chung 64, tách 192 byte mỗi chu kỳ phát, gồm LM head | 192 byte mỗi chu kỳ phát | Matmul engine |
| KV cache → bộ cấp trọng số | $3 \times 512$ bit | 192 byte mỗi chu kỳ trong QK, PV | Như prefill | Matmul engine |
| Bộ đệm activation → bộ cấp activation | 9 phần tử | 9 phần tử mỗi chu kỳ | Linear đọc $T$ phần tử mỗi chu kỳ, QK đọc 9 | Matmul engine |
| Khối hậu xử lý → bộ đệm activation | 9 phần tử | Tối đa 9 phần tử mỗi chu kỳ | Linear ghi tối đa 3 phần tử mỗi chu kỳ, PV ghi 9 | Khối hậu xử lý |
| Hậu xử lý → bộ gom KV → KV cache | 9 byte mỗi entry, một chiều | Mỗi bank ghi tối đa một lần mỗi chu kỳ, tối đa 128 lần K hoặc 36 lần V mỗi tile | 64 lần K hoặc 4 lần V mỗi bank | Bộ gom KV |
| DDR → FIFO chuyển độ rộng → bộ đệm hệ số layer, bảng SiLU | 512 bit vào, 32 bit ra | 44 KiB mỗi layer: 36 KiB vào bộ đệm hệ số, 8 KiB vào bảng SiLU | Như prefill | DMA |
| Bộ đệm hệ số layer hoặc LM head → hậu xử lý | Word 32 bit | Mỗi lần lấy entry dùng 0 word khi QK, 1 chung, 3 tách, 9 PV. Riêng up dùng 2 chung hoặc 6 tách | Như prefill | Hậu xử lý |
| DDR → FIFO chuyển độ rộng → bộ đệm hệ số LM head | 512 bit vào, 32 bit ra | 192 KiB mỗi lượt | 192 KiB mỗi token | DMA |
| DDR → bộ đệm bản ghi | 512 bit | 640 byte mỗi token | 640 byte | DMA |
| Bộ đệm bản ghi → khối ghi embedding → bộ đệm activation | 1 phần tử | 1 phần tử mỗi chu kỳ | Như prefill | Khối ghi embedding |
| Khối QK → bộ đệm điểm | 72 bit | 9 điểm mỗi chu kỳ khi drain QK | Như prefill | Khối hậu xử lý |
| Bộ đệm điểm → khối tạo E | 72 bit | 9 điểm mỗi chu kỳ | Như prefill | Khối tạo E |
| Khối tạo E → bộ cấp activation | $9 \times 8$ bit | 9 giá trị $E$ mỗi chu kỳ khi PV | Như prefill | Khối tạo E, matmul engine |
| Bộ đệm hệ số layer → bản sao hệ số ở khối dùng, bảng mũ | 32 bit | 313 word mỗi layer | Như prefill | Khối hậu xử lý |
| Bộ đệm activation $\leftrightarrow$ khối residual | 9 phần tử mỗi chiều, cổng B | Đọc và ghi 9 phần tử mỗi entry drain O, down | Đọc và ghi tối đa 3 phần tử mỗi entry | Khối residual |
| Bộ đệm activation $\leftrightarrow$ khối FFN | 9 phần tử mỗi chiều, cổng B | Ghi 9 phần tử mỗi entry drain gate; đọc và ghi 9 phần tử mỗi entry drain up | Tối đa 3 phần tử mỗi entry | Khối FFN |
| Bảng SiLU → khối FFN | 2 mã 12 bit | 2 mã mỗi chu kỳ khi drain gate | Như prefill | Khối FFN |
| Khối argmax → bộ đệm logits → DDR | 3 byte vào, 512 bit ra | 192 byte mỗi vòng LM head, chỉ khi lệnh yêu cầu | Như prefill | Khối argmax, DMA |
| Bộ đệm activation → khối RMSNorm → bộ đệm activation | 9 phần tử | 9 phần tử mỗi chu kỳ | 1 phần tử mỗi chu kỳ | Khối RMSNorm |
| Bộ đệm hệ số layer → khối RMSNorm | 32 bit | Một word gamma mỗi chu kỳ ở bước 2 | Như prefill | Khối RMSNorm |
| DDR → FIFO chuyển độ rộng → bộ điều phối | 512 bit vào, 32 bit ra | 1.024 word mỗi lần đọc bảng mô tả | Như prefill | DMA |
| DDR → FIFO chuyển độ rộng → bảng toàn cục | 512 bit vào, 32 bit ra | 3.072 word truyền, 2.084 word hữu ích trong 2.242 vị trí đầu | Khi nạp lại | DMA |

: **DR-03-61** Các đường truyền dữ liệu.

**DR-03-62** Mỗi token decode đọc từ DDR 134.479.872 byte trọng số,
$30 \cdot 45.056 + 196.608 = 1.548.288$ byte hệ số và bảng SiLU, và 640 byte
embedding, tổng 136.028.800 byte. Khi lệnh yêu cầu logits, lõi ghi thêm 49.152 byte.

**DR-03-63** Tổng trên ứng với một lượt dùng lại model và đã giữ sẵn hệ số layer 0. Nếu chưa giữ
hệ số layer 0, lõi đọc thêm 45.056 byte. Nếu nạp lại model, ngoài phần nạp layer
0 này, lõi còn đọc 4.096 byte bảng mô tả model và 12.288 byte khối toàn cục.

## 3.6. Tổng tài nguyên

### 3.6.1. Bộ nhớ

| Bộ nhớ | URAM288 | BRAM36 | Ghi chú |
|--------------|-------|-----|--------------------|
| Bộ đệm trọng số | 0 | 45 | 192 KiB |
| Bộ đệm activation | 90 | 0 | 9 bank × 10 URAM; residual, đầu vào Linear, Q, context và product |
| KV cache | 192 | 0 | 5,625 MiB dữ liệu |
| Bộ đệm hệ số layer | 0 | 18 | 9 bank × 2 |
| Bộ đệm hệ số LM head | 0 | 3 | Vòng 3.072 word |
| Bộ gom KV | 0 | 0 | Thanh ghi; 144 byte để gom V |
| Bảng RoPE | 0 | 1,5 | Bảng $\tau$: 1 BRAM18; bit sửa: 1 BRAM36; bảng $\Omega$: LUTRAM |
| Bộ đệm điểm | 0 | 1 | $512 \times 72$ bit |
| Bảng mũ, FIFO E | 0 | 0 | LUTRAM, $9.216 + 32 \cdot 72$ bit |
| Bảng tổng bình phương | 0 | 3 | 3 bank, mỗi bank $171 \times 40$ bit |
| Bảng $(u, e)$, bảng R192 | 0 | 0 | LUTRAM, $9 \cdot 57 \cdot 19 + 193 \cdot 14$ bit |
| Bảng gamma cuối | 0 | 1 | $1.024 \times 36$ |
| Bảng SiLU | 0 | 3 | Mỗi nửa 1 BRAM36 và 1 BRAM18 |
| Bộ đệm bản ghi, bộ đệm logits | 0 | 0 | LUTRAM, $2\cdot(576\cdot8+32)+3.072$ bit |
| FIFO chuyển độ rộng | 0 | 0 | LUTRAM, $64 \cdot 512$ = 32.768 bit |
| Bảng địa chỉ layer | 0 | 0,5 | 240 địa chỉ trang 19 bit với `MEM_AW` = 31 |
| FIFO drain mặc định | 0 | 4 | Bốn bank $512\times72$, dùng 128 địa chỉ. Tag và mask giữ riêng |
| FIFO ra hậu xử lý | 0 | 0 | LUTRAM: $32\times144$ bit mã; $32\times43$ bit tag, mask, cột, cờ cuối |
| Thống kê theo layer | 0 | 0,5 | 1 BRAM18 $512\times32$; tổng tạm của layer đang chạy ở LUTRAM $16\times32$ bit |
| Tổng | 282 | 80,5 | 78 BRAM36 và 5 BRAM18 |
| Ngân sách một SLR (S4) | $\approx$ 320 | $\approx$ 720 | |

: **DR-03-64** Tài nguyên bộ nhớ.

URAM là tài nguyên chật nhất: còn khoảng 38 khối dự phòng.

### 3.6.2. DSP48E2

Mỗi bộ nhân có tích vừa một bộ nhân có dấu $27 \times 18$ dùng một DSP48E2. Bộ
nhân rộng hơn được tính theo số khối cần ghép. Số ở bảng dưới khớp kết quả tổng
hợp Vivado của RTL hiện tại.

| Khối | Bộ nhân | DSP48E2 |
|------------|---------------------|------|
| **DR-03-65** Mảng MAC | $9 \times 64$ PE | 576 |
| Làn requant khi drain | 9 làn × 2 | 18 |
| Khối RoPE | Pha, nội suy, hai phép quay, requant | 5 |
| Khối residual và bảng tổng bình phương | 3 làn × 2 DSP (S16 × U33); 3 bình phương | 9 |
| Khối RMSNorm, bước 1 | $Q_t M_\mu$ (U40 × U24) ba khối ghép, nội suy R192 | 4 |
| Khối RMSNorm, bước 2 | 9 làn × ($q u_t$, rồi S30 × S25 cần 2 khối) | 27 |
| Khối FFN | 2 làn × 2 | 4 |
| Khối ghi embedding | Requant, bình phương | 2 |
| Tổng | | 645 |
| Ngân sách một SLR (S4) | | $\approx$ 2.280 |

: DSP48E2 theo khối. Softmax, bộ chia và argmax không dùng bộ nhân.

Lõi dùng khoảng 28% số DSP48E2 của một SLR.
