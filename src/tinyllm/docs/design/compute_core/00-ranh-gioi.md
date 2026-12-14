---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 0. Ranh giới lõi và các mục chốt trước

## 0.1. Phạm vi lõi

**Lõi tính toán** (gọi tắt là lõi) là khối RTL thực hiện một lượt suy luận
SmolLM2-135M. **Phần vỏ** `tinyllm_top` bao quanh lõi và nối lõi với CPU và bộ
nhớ của SoC. Phần vỏ không thuộc đặc tả này.

### 0.1.1. Trong lõi

Mỗi lượt bắt đầu bằng embedding lookup, qua 30 decoder layer rồi đến final
RMSNorm, LM head và greedy argmax. Mỗi layer gồm hai bước theo thứ tự sau.

1. RMSNorm, Q/K/V, RoPE, ghi và đọc KV cache, QK, softmax, PV, O và cộng residual.
2. RMSNorm, gate/up, SiLU, nhân hai nhánh, down và cộng residual.

| Khối | Vai trò |
|---|---|
| Matmul engine OS-G | Mọi phép nhân ma trận: Linear, LM head, QK, PV |
| Khối hậu xử lý | Requant, RMSNorm, RoPE, softmax, SiLU, cộng residual, embedding, argmax |
| Bộ nhớ trên chip | Bộ đệm nạp trước trọng số, bộ đệm activation, KV cache, hệ số và bảng tra |
| Bộ máy DMA | Sinh yêu cầu đọc/ghi bộ nhớ, giữ chỗ trong bộ đệm trước khi phát yêu cầu, nhận dữ liệu trả về |
| Bộ điều phối | Nhận lệnh, đọc bảng mô tả model khi lệnh yêu cầu, điều khiển lịch chạy, báo trạng thái và lỗi |

KV cache và activation chỉ nằm trên chip. Trong DDR, lõi chỉ đọc trọng số,
hệ số, bảng tra và bảng mô tả model. Lõi chỉ ghi logits của token cuối, khi
lệnh yêu cầu.

### 0.1.2. Ngoài lõi

Phần vỏ giao tiếp với CPU qua lệnh tùy biến (CI) hoặc MMIO. CPU ghi token
vào bộ đệm và đọc kết quả qua phần vỏ. Firmware, tokenizer, detokenizer,
công cụ đóng gói và đường nạp dữ liệu vào DDR đều nằm ngoài lõi.

### 0.1.3. Truy cập bộ nhớ

Lõi chỉ phát yêu cầu đọc/ghi gồm địa chỉ byte và độ dài. AXI master ngoài lõi
đổi mỗi yêu cầu thành một burst AXI4 INCR theo mục 0.2.4.

### 0.1.4. Các trường hợp ở biên

| Việc | Trong lõi | Ngoài lõi | Giao diện |
|---|---|---|---|
| Lệnh | Nhận lệnh, kiểm tra hợp lệ, giữ trạng thái và mã lỗi | Khối giao tiếp với CPU chuyển yêu cầu của CPU thành lệnh | Cổng lệnh, cổng trạng thái |
| Token vào và ra | Nhận token vào, xuất token được chọn | Bộ đệm token cho CPU | Cổng token |
| Báo xong | Tín hiệu bận/xong | Ngắt, hoặc thanh ghi để CPU polling | Cổng trạng thái |
| Đọc/ghi DDR | Giữ chỗ, giới hạn số yêu cầu chờ, nhận dữ liệu | AXI master, đổi độ rộng, CDC, interconnect, MIG và bộ chọn giữa lõi, bộ nạp và CPU | Cổng bộ nhớ |
| Lỗi phản hồi bộ nhớ | Dừng và giữ mã lỗi | Đổi `RRESP`, `BRESP` của AXI sang mã lỗi của cổng bộ nhớ | Cổng bộ nhớ |
| Dữ liệu trong DDR | Định nghĩa định dạng, đọc và kiểm tra bảng mô tả model | Đóng gói, nạp dữ liệu, kể cả hệ số và bảng tra | [Mục 3.1](03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) |
| Vòng sinh token | Một lệnh chạy một lượt, từ embedding tới argmax | Firmware lặp lệnh và đưa token vừa chọn vào lệnh kế tiếp | Cổng lệnh, cổng token |
| Chọn token | Greedy argmax | Cách lấy mẫu khác, chạy trên logits do lõi xuất | Cổng bộ nhớ (ghi logits) |
| Logits, bộ đếm | Ghi logits qua cổng bộ nhớ, giữ bộ đếm | Thanh ghi để CPU đọc bộ đếm | Cổng bộ nhớ, cổng trạng thái |
| Reset | Nhận reset đã đồng bộ với xung nhịp lõi | Bộ đồng bộ reset | Tín hiệu reset |
| Xung nhịp | Một miền xung nhịp; tắt hàng mảng không dùng trong một phép | Tạo xung nhịp; mọi phần tử trên mạng xung nhịp | Tín hiệu xung nhịp |

: Các việc ở ranh giới lõi.

Lõi nạp mọi hệ số và bảng tra (kể cả bảng RoPE) từ DDR theo bảng mô tả model.
DMA đọc chúng qua cổng bộ nhớ giống như trọng số, nhưng ghi vào bộ đệm hệ số
hoặc bộ nhớ của khối dùng bảng, không ghi vào bộ đệm nạp trước
([mục 3.2.1](03-du-lieu-bo-nho.md#321-danh-sách)). Nội dung không cố định lúc
tổng hợp.

## 0.2. Giao diện của lõi

Lõi có bốn cổng (lệnh, token, bộ nhớ, trạng thái), `clk` và `rst_n`.
S1–S6 là giả định hệ thống ở mục 0.3. B0–B6 là quyết định của TinyLLM ở mục 0.4.

### 0.2.1. Quy tắc chung

- Mọi tín hiệu của lõi thuộc miền xung nhịp `clk` và được lấy mẫu ở cạnh lên.
- Các luồng dữ liệu dùng **bắt tay valid/ready**. Một lần chuyển xảy ra ở cạnh
  lên mà tại đó `valid = 1` và `ready = 1`. Khi `valid = 1` và `ready = 0`, bên
  phát giữ nguyên `valid` và dữ liệu cho tới lần chuyển. `valid` không được phụ
  thuộc tổ hợp vào `ready`; `ready` được phép phụ thuộc vào `valid`.
- **Tính đúng không phụ thuộc thời gian.** Với cùng lệnh, token, model và
  tiền tố KV, khi bộ nhớ không báo lỗi, mọi khoảng dừng chỉ thay đổi thời
  gian chạy. Nếu có nhiều lỗi độc lập, giữ lỗi phát hiện đầu tiên theo
  [mục 8.5.3](08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi).
- Lõi không giới hạn thời gian chờ (timeout). Nếu bộ nhớ không trả lời, lõi bận tới khi reset.

### 0.2.2. Cổng lệnh

Mỗi lần bắt tay trên cổng lệnh yêu cầu một lượt cho $T$ token liên tiếp.
Token thứ $j$ có vị trí $L_{prev} + j$, với $0 \le j < T$.

- **Decode** khi $T = 1$.
- **Prefill** khi $T > 1$. Nếu $L_{prev} = 0$, lượt bắt đầu prompt mới.
  Nếu $L_{prev} > 0$, lượt nối thêm token vào cache có sẵn.

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `cmd_valid` | vào | 1 | Có lệnh |
| `cmd_ready` | ra | 1 | Lõi nhận lệnh; bằng 1 khi và chỉ khi lõi ở trạng thái rỗi |
| `cmd_load_desc` | vào | 1 | 1: đọc bảng mô tả model trước khi chạy lượt |
| `cmd_model_addr` | vào | `MEM_AW` | Địa chỉ byte của bảng mô tả model trong DDR, căn theo `MEM_DW/8`; chỉ dùng khi `cmd_load_desc = 1` |
| `cmd_l_prev` | vào | 10 | $L_{prev}$ |
| `cmd_t` | vào | 10 | $T$ |
| `cmd_logits_en` | vào | 1 | 1: ghi logits của token cuối vào DDR (B4) |
| `cmd_logits_addr` | vào | `MEM_AW` | Địa chỉ byte của [vùng ghi logits](03-du-lieu-bo-nho.md#316-vùng-ghi-logits), căn theo `MEM_DW/8`; chỉ dùng khi `cmd_logits_en = 1` |

: Tín hiệu cổng lệnh. `MEM_AW`, `MEM_DW` là tham số ở mục 0.2.4.

Khi `cmd_load_desc = 1`, lõi đọc và kiểm tra
[bảng mô tả model](03-du-lieu-bo-nho.md#312-bảng-mô-tả-model), rồi giữ bảng
trên chip cho các lệnh sau. Thanh ghi `cache_len` (unsigned 10 bit) đếm số
vị trí hợp lệ liên tiếp từ đầu KV cache.

**Kiểm tra khi nhận lệnh.** Lệnh phải qua kiểm tra địa chỉ ở
[mục 8.3.1](08-bo-dieu-phoi.md#831-nhận-lệnh) và thỏa cả bốn điều kiện sau.

1. $T \ge 1$.
2. $L_{prev} + T \le 512$, độ dài context lớn nhất (numerical contract).
3. $L_{prev} \le$ `cache_len`. Lệnh không được đọc vị trí KV chưa được ghi.
4. Nếu `cmd_load_desc = 0` thì lõi đang giữ một bảng mô tả hợp lệ. Nếu
   `cmd_load_desc = 1` thì $L_{prev} = 0$.

Ví dụ, khi đang giữ bảng hợp lệ, `cmd_load_desc = 0` và `cache_len = 20`,
lõi nhận $(L_{prev},T) = (20,1)$ hoặc $(0,7)$ nhưng từ chối $(21,1)$.

**Cập nhật KV và độ dài cache.**

- Lệnh không hợp lệ không thay đổi `cache_len` hay KV cache. Lõi chuyển sang
  trạng thái lỗi.
- Khi nhận một lệnh hợp lệ, lõi đặt `cache_len` = $L_{prev}$. Lượt tính chỉ ghi
  KV tại các vị trí từ $L_{prev}$ tới $L_{prev} + T - 1$.
- Khi lượt xong không lỗi, lõi đặt `cache_len` = $L_{prev} + T$.
- Khi lượt dừng vì lỗi, `cache_len` giữ bằng $L_{prev}$. KV của các vị trí nhỏ
  hơn $L_{prev}$ vẫn dùng được.
- Nếu bảng mô tả vừa đọc không hợp lệ thì lõi không còn giữ bảng hợp lệ nào.

Lõi không có hàng đợi lệnh. Lệnh đến khi lõi bận phải chờ ở phần vỏ.

### 0.2.3. Cổng token

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `tok_in_valid` | vào | 1 | Có token vào |
| `tok_in_ready` | ra | 1 | Lõi nhận token vào |
| `tok_in_id` | vào | 16 | Token ID, unsigned |
| `tok_out_valid` | ra | 1 | Có token được chọn |
| `tok_out_ready` | vào | 1 | Bên ngoài nhận token được chọn |
| `tok_out_id` | ra | 16 | Token ID được chọn, unsigned |

: Tín hiệu cổng token.

- Với lượt không lỗi, lõi nhận đúng $T$ token vào, theo thứ tự vị trí.
  Lõi được phép giữ `tok_in_ready = 0` bao lâu tùy ý. Bên ngoài phải cấp đủ $T$
  token; nếu thiếu, lõi chờ mãi.
- Token vào có ID không nhỏ hơn kích thước từ vựng của model là lỗi. Lõi
  ngừng nhận token và chuyển sang trạng thái lỗi. Bên ngoài phải xóa các token
  còn lại của lượt đó.
- Mỗi lượt xong không lỗi xuất đúng một token ra: kết quả argmax của vị trí
  $L_{prev} + T - 1$.

Token vào không qua DDR. Lõi không định địa chỉ trong bộ đệm token của phần vỏ.

### 0.2.4. Cổng bộ nhớ

Lõi có một cổng bộ nhớ, gồm một kênh đọc và một kênh ghi.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|-----------|--------------------|-------|---------|
| `MEM_DW` | Độ rộng một từ dữ liệu, bit | 512 (S3) | 128, 256, 512 |
| `MEM_AW` | Độ rộng địa chỉ byte | 31 (S6) | $\ge$ 28 |
| `MEM_LEN_W` | Độ rộng trường độ dài, bằng $\log_2$ của 32768 / `MEM_DW` | 6 | 6–8 |
| `RD_OUTSTANDING` | Số yêu cầu đọc đang chờ tối đa trên mỗi cổng | 8 (S2) | $\ge$ 1 |
| `WR_OUTSTANDING` | Số yêu cầu ghi đang chờ tối đa | 2 | $\ge$ 1 |

: Tham số của cổng bộ nhớ. Cận dưới của `MEM_AW` là ước tính: $2^{28}$ byte =
256 MiB chứa đủ 167.550.976 byte khi xếp liền các vùng theo mục 3.1,
gồm 128,25 MiB trọng số, 30 MiB bản embedding, 1.548.288 byte hệ số
theo layer và LM head, 16.384 byte bảng mô tả và khối toàn cục,
49.152 byte logits.

**Địa chỉ và dữ liệu.**

- Địa chỉ là địa chỉ byte trong không gian mà TinyLLM truy cập (S6).
- Một từ gồm `MEM_DW/8` byte. Byte tại địa chỉ $a + i$ nằm ở bit
  $[8i+7 : 8i]$ của từ có địa chỉ $a$ (little-endian).
  Ví dụ với `MEM_DW = 512`: trong từ tại địa chỉ `0x40`, byte ở `0x41` là bit
  $[15:8]$.
- Mọi yêu cầu có địa chỉ căn theo `MEM_DW/8` và gồm `len + 1` từ, với `len` là
  trường độ dài.
- Mọi yêu cầu nằm trọn trong một khối 4 KiB căn lề. Lõi tự chia các lượt đọc dài
  thành nhiều yêu cầu. Ví dụ với `MEM_DW = 512`: yêu cầu từ `0x0001_0000` với
  `len = 63` (4096 byte) hợp lệ. Yêu cầu từ `0x0001_0F80` với `len = 1` hợp lệ;
  với `len = 2` thì vượt sang khối `0x0001_1000` và không hợp lệ.

Mỗi yêu cầu tương ứng một burst AXI4 INCR đủ độ rộng, tối đa 256 nhịp
(`MEM_DW` $\ge 128$). AXI master chỉ đổi tín hiệu, không cần chia yêu cầu,
đệm hay sắp xếp lại dữ liệu trả về.

**Kênh đọc.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `mem_rd_req_valid` | ra | 1 | Có yêu cầu đọc |
| `mem_rd_req_ready` | vào | 1 | Bên ngoài nhận yêu cầu |
| `mem_rd_req_addr` | ra | `MEM_AW` | Địa chỉ byte của từ đầu |
| `mem_rd_req_len` | ra | `MEM_LEN_W` | Số từ trừ 1 |
| `mem_rd_valid` | vào | 1 | Có một từ dữ liệu trả về |
| `mem_rd_ready` | ra | 1 | Lõi nhận từ dữ liệu |
| `mem_rd_data` | vào | `MEM_DW` | Từ dữ liệu |
| `mem_rd_last` | vào | 1 | Từ cuối của yêu cầu |
| `mem_rd_err` | vào | 2 | Mã phản hồi của từ này |

: Tín hiệu kênh đọc.

- Dữ liệu trả về theo đúng thứ tự yêu cầu. Mỗi yêu cầu trả về đúng `len + 1` từ;
  `mem_rd_last = 1` ở từ cuối.
- Lõi chỉ phát một yêu cầu đọc khi bộ nhớ trên chip đã giữ chỗ cho toàn bộ dữ
  liệu của yêu cầu đó. Vì vậy lõi giữ `mem_rd_ready = 1` khi còn yêu cầu đọc đang
  chờ, và không làm nghẽn đường bộ nhớ.
- Lõi không có quá `RD_OUTSTANDING` yêu cầu đọc đã phát mà chưa nhận đủ dữ liệu.

**Kênh ghi.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `mem_wr_req_valid` | ra | 1 | Có yêu cầu ghi |
| `mem_wr_req_ready` | vào | 1 | Bên ngoài nhận yêu cầu |
| `mem_wr_req_addr` | ra | `MEM_AW` | Địa chỉ byte của từ đầu |
| `mem_wr_req_len` | ra | `MEM_LEN_W` | Số từ trừ 1 |
| `mem_wr_valid` | ra | 1 | Có một từ dữ liệu ghi |
| `mem_wr_ready` | vào | 1 | Bên ngoài nhận từ dữ liệu |
| `mem_wr_data` | ra | `MEM_DW` | Từ dữ liệu |
| `mem_wr_last` | ra | 1 | Từ cuối của yêu cầu |
| `mem_wr_resp_valid` | vào | 1 | Có phản hồi ghi |
| `mem_wr_resp_ready` | ra | 1 | Lõi nhận phản hồi; lõi giữ bằng 1 |
| `mem_wr_resp_err` | vào | 2 | Mã phản hồi của yêu cầu |

: Tín hiệu kênh ghi.

- Lõi gửi dữ liệu ghi theo thứ tự yêu cầu, mỗi yêu cầu đúng `len + 1` từ. Việc
  lõi phát `mem_wr_req_valid` không phụ thuộc vào `mem_wr_ready`, và việc lõi
  phát `mem_wr_valid` không phụ thuộc vào `mem_wr_req_ready`.
- Mỗi yêu cầu ghi nhận đúng một phản hồi, theo thứ tự yêu cầu. Một yêu cầu ghi
  chỉ được coi là xong khi lõi đã nhận phản hồi của nó.
- Mọi lần ghi là ghi đủ từ; không có mặt nạ byte. Vùng ghi logits được đệm cho đủ
  từ.

**Mã phản hồi** (`mem_rd_err`, `mem_wr_resp_err`). Mã dùng cùng cách mã hóa với
`RRESP` và `BRESP` của AXI4, nên AXI master chuyển thẳng được.

| Mã | Ý nghĩa |
|----|--------------------|
| `00` | Không lỗi |
| `01` | Không dùng; lõi coi như lỗi |
| `10` | Lỗi phía bộ nhớ |
| `11` | Lỗi giải mã địa chỉ |

: Mã phản hồi bộ nhớ.

Khi nhận một mã khác `00`, lõi ngừng phát yêu cầu mới. Lõi vẫn nhận hết dữ liệu
và phản hồi của các yêu cầu đã phát, rồi mới chuyển sang trạng thái lỗi.

### 0.2.5. Cổng trạng thái

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `st_busy` | ra | 1 | Mức: lõi đang chạy một lượt |
| `st_done` | ra | 1 | Xung một chu kỳ: lượt vừa xong không lỗi |
| `st_err` | ra | 1 | Mức: lõi ở trạng thái lỗi |
| `st_err_addr` | ra | `MEM_AW` | Địa chỉ của yêu cầu bộ nhớ bị lỗi |
| `st_cache_len` | ra | 10 | Giá trị `cache_len` |
| `err_clr` | vào | 1 | Xung: xóa lỗi |

: Tín hiệu cổng trạng thái đã xác định độ rộng.

- [Mục 8.5.3](08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi) quy định ba trường
  bổ sung gồm mã lỗi, layer và bước đang chạy.
- [Phần 10](10-quan-sat.md) liệt kê các bộ đếm hiệu năng. Phần vỏ đọc từng
  bộ đếm theo chỉ số để ánh xạ vào thanh ghi. Cổng đọc và hiệu lực kết quả theo
  [mục 10.4](10-quan-sat.md#104-đọc-bộ-đếm).

**Lỗi (B6)** gồm lệnh không hợp lệ (mục 0.2.2), địa chỉ trong lệnh không
căn lề hoặc tràn cuối vùng, bảng mô tả model không hợp lệ, token ngoài từ vựng, lỗi phản hồi
đọc và lỗi phản hồi ghi.

| Trạng thái | `st_busy` | `st_err` | `cmd_ready` | Chuyển sang |
|------|------|------|-------|--------------------|
| Rỗi | 0 | 0 | 1 | Bận khi nhận lệnh hợp lệ; lỗi khi nhận lệnh không hợp lệ |
| Bận | 1 | 0 | 0 | Rỗi khi lượt xong; lỗi khi gặp lỗi và đã nhận hết phản hồi đang chờ |
| Lỗi | 0 | 1 | 0 | Rỗi ở chu kỳ sau khi `err_clr = 1` |

: Trạng thái của lõi.

**Lượt xong** tại cạnh nhận token ra. Lõi chỉ đưa token ra khi đã có
kết quả argmax và DMA xong không lỗi. Thời điểm cập nhật `cache_len` và
phát `st_done` theo [mục 8.5.1](08-bo-dieu-phoi.md#851-trả-token).

Ở trạng thái lỗi, mã lỗi, vị trí lỗi và `st_err_addr` giữ nguyên tới khi lỗi
được xóa. Ở trạng thái rỗi và bận, mã lỗi bằng giá trị "không lỗi".

Lõi không có cổng để đọc trực tiếp bộ nhớ trên chip và không xuất tensor trung
gian.

### 0.2.6. Xung nhịp và reset

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `clk` | vào | 1 | Xung nhịp lõi, tần số theo S3 |
| `rst_n` | vào | 1 | Reset đồng bộ, tích cực thấp |

: Tín hiệu xung nhịp và reset.

- Phần vỏ đồng bộ `rst_n` với `clk`. Mọi khối trên đường từ lõi đến DDR,
  kể cả AXI master, phải reset cùng lúc với lõi.
- Sau reset, lõi rỗi, `cache_len = 0`, chưa có bảng mô tả model, không còn
  yêu cầu bộ nhớ đang chờ và các bộ đếm bằng 0. KV cache rỗng về mặt logic.
  Không reset nội dung URAM và BRAM.
- Tắt hàng không dùng bằng clock enable của DSP48E2 và flip-flop.
  Không chặn xung nhịp trên mạng phân phối.

## 0.3. Giả định hệ thống cần kiến trúc sư SoC chốt

Phạm vi chốt của tài liệu là thiết kế nội bộ TinyLLM. Các giả định
S1–S6 cần kiến trúc sư SoC xác nhận trước khi dùng làm cam kết tích hợp.
Thiết kế lõi dựa trên các giả định sau về SoC và board VCU118. Đại lượng chưa đo
được ghi thành khoảng. Mọi lựa chọn phần cứng ở các phần sau phải đúng với mọi
giá trị trong khoảng; số đo trên board chỉ thu hẹp khoảng hiệu năng ở B0.

| # | Giả định | Giá trị | Hệ quả cho lõi |
|---|----------|-----------------------|------------|
| S1 | Kênh DDR4 cho TinyLLM | Một kênh DDR4-2400, 64 bit dữ liệu, đỉnh 19,2 GB/s. TinyLLM dùng riêng kênh này khi lõi bận. Khi lõi rỗi, phần vỏ cho bộ nạp trọng số và CPU truy cập kênh này | Một cổng bộ nhớ |
| S2 | Băng thông duy trì và độ trễ đọc | Băng thông 70–90% của đỉnh, tức 13,4–17,3 GB/s; danh định 85%. Độ trễ đọc 100 ns – 1 µs, kể cả lúc DRAM refresh | `RD_OUTSTANDING` = 8; bộ đệm nạp trước 192 KiB |
| S3 | Xung nhịp lõi | `ui_clk` của MIG trên kênh S1: 300 MHz. Khoảng hợp lệ 250–300 MHz | `MEM_DW` = 512; đường dữ liệu bộ nhớ không cần CDC |
| S4 | Ngân sách tài nguyên | Khoảng một SLR của XCVU9P: $\approx$ 2.280 DSP, $\approx$ 320 khối URAM (11,25 MiB), $\approx$ 720 khối BRAM36 | Mảng nhân–cộng 576 DSP; không giữ LM head trên chip |
| S5 | Chỗ đặt code, dữ liệu của CPU và bảng tokenizer | Kênh DDR4 còn lại, kèm cache BRAM của CPU | CPU không tranh băng thông kênh S1 khi lõi bận |
| S6 | Không gian địa chỉ của TinyLLM | Toàn bộ kênh S1, bắt đầu từ địa chỉ 0; 2 GiB khi MIG dùng 64 bit dữ liệu | `MEM_AW` = 31 |

: Giả định hệ thống.

**S2.** Đo băng thông duy trì trên một lần đọc dài. Độ trễ đọc tính từ khi
phát yêu cầu đến khi nhận từ đầu tiên. Với cận trên của S2, lượng dữ liệu
đang chờ cần đạt ít nhất $17{,}3$ GB/s × 1 µs $\approx$ 17 KB (5 yêu cầu 4 KiB).
Với 8 yêu cầu, kiểm tra bộ đệm nạp trước 192 KiB theo số khe đã giữ và
nhịp trả dữ liệu ở [mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ).

**S3.** Ở 300 MHz, phần vỏ chỉ cần CDC trên đường lệnh, token và trạng thái
sang CPU. Kiểm tra VCCINT của board và timing. Nếu chưa đạt, chỉnh pipeline
và vị trí khối trước. Nếu vẫn không đạt, dùng xung riêng 250 MHz, thêm CDC
bộ nhớ ở phần vỏ và giữ `MEM_DW = 512`.

**S4 và S6.** Ngân sách ước tính theo một trong ba SLR của XCVU9P (AMD DS890).
Sau khi cấp 576 DSP cho mảng, còn khoảng 1.700 DSP cho hậu xử lý.
Đối chiếu bộ nhớ và DSP48E2 với [mục 3.6](03-du-lieu-bo-nho.md#36-tổng-tài-nguyên).
Chọn kênh DDR4 và SLR khi đặt thiết kế lên board. Xác nhận dung lượng 2 GiB
khi tạo MIG. Lõi dùng phần đầu kênh cho trọng số, hệ số, bảng mô tả và vùng ghi.

## 0.4. Quyết định ranh giới do TinyLLM chốt

| # | Quyết định | Giá trị |
|--|----------|------------------------------|
| B0 | Mục tiêu hiệu năng | Decode 7,9–10,2 ms/token ở 300 MHz với một kênh DDR4. Prefill đo với $T = 512$ trong cùng điều kiện |
| B1 | Mức tự chủ | Firmware lặp lệnh theo mục 0.1.4. Lõi không tự sinh nhiều token |
| B2 | Lệnh và KV | Giữ KV giữa các lệnh. Xử lý cả $T$ token trong một lượt theo mục 0.2.2 |
| B3 | Chọn token | Greedy argmax, hòa thì chọn ID nhỏ nhất |
| B4 | Dữ liệu xuất ngoài token | Logits của token cuối và bộ đếm hiệu năng. Không xuất tensor trung gian |
| B5 | Bảng mô tả model | Lệnh chỉ cấp địa chỉ bảng trong DDR. Lõi chỉ đọc lại khi lệnh yêu cầu (mục 0.2.2) |
| B6 | Báo lỗi và dừng | Với mọi lỗi ở mục 0.2.5, ngừng phát yêu cầu mới, nhận hết phản hồi đang chờ rồi giữ mã lỗi tới khi được xóa |

: Quyết định ranh giới.

**B0.** Khi decode, mỗi token cần đọc
[136.028.800 byte](03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển)
từ DDR với băng thông theo S2.

**B2.** Dịch causal mask đi $L_{prev}$ vị trí. Lõi giữ activation của cả
$T$ token trên chip để mỗi layer chỉ đọc mỗi trọng số một lần. Nếu thiếu
chỗ, lõi tự chia lượt thành các đợt nhỏ hơn, giữ nguyên giao diện.

## 0.5. Quy ước RTL chung

- **Ngôn ngữ và công cụ:** SystemVerilog. Tổng hợp và PnR bằng Vivado;
  mô phỏng bằng Verilator. Phiên bản công cụ chốt khi bắt đầu viết RTL.
- Reset theo mục 0.2.6. Luồng có thể chờ dùng valid/ready theo mục 0.2.1.
  Bên trong lõi, đường có độ trễ cố định và đã bảo đảm nơi nhận
  chỉ truyền bit hợp lệ. Xung hoàn tất luôn có bên nhận theo
  [mục 9.1](09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian).
- **Thứ tự byte:** little-endian. Trong một từ rộng, phần tử có chỉ số nhỏ nằm ở bit thấp: phần tử thứ $i$ rộng $w$ bit nằm ở
  bit $[w(i+1)-1 : wi]$.
- **Đặt tên và package tham số:** chốt khi bắt đầu viết RTL.
