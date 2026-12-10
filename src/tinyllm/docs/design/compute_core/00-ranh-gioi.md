---
trang_thai: rà soát
ngay_chot:
---

# Phần 0. Ranh giới lõi và các mục chốt trước

## 0.0. Ý chính

Phần này xác định lõi tính toán gồm những gì, giao tiếp với bên ngoài qua giao
diện nào, các giả định hệ thống mà thiết kế lõi dựa vào, và các quyết định phải
chốt trước khi viết các phần sau.

- Lõi chạy trọn một lượt suy luận SmolLM2-135M, từ embedding lookup tới chọn
  token, và có bộ điều phối riêng. Mỗi lệnh chạy một lượt; firmware lặp lệnh để
  sinh nhiều token.
- Lõi truy cập bộ nhớ bằng yêu cầu trừu tượng gồm địa chỉ và độ dài. AXI master
  nằm ngoài lõi; mỗi yêu cầu ứng với đúng một burst AXI4.
- Lõi có bốn cổng (lệnh, token, bộ nhớ, trạng thái) trong một miền xung nhịp.
  Kết quả của lõi không phụ thuộc độ trễ trên các cổng.
- Lõi dùng riêng một kênh DDR4 khi bận, chạy bằng xung nhịp 300 MHz của MIG, và
  dùng khoảng một SLR (một trong ba mảnh silicon của FPGA) tài nguyên.
- Mục tiêu: decode 7,8–10,1 ms/token; prefill 512 token khoảng 344 ms (ước
  tính).

## 0.1. Phạm vi lõi

**Lõi tính toán** (gọi tắt là lõi) là khối RTL thực hiện một lượt suy luận
SmolLM2-135M. **Phần vỏ** `tinyllm_top` bao quanh lõi và nối lõi với CPU và bộ
nhớ của SoC. Phần vỏ không thuộc đặc tả này.

### 0.1.1. Trong lõi

Lõi thực hiện các phép sau:

- Embedding lookup.
- 30 decoder layer. Mỗi layer gồm: RMSNorm; Q/K/V; RoPE; ghi và đọc KV cache;
  QK; softmax; PV; O; cộng residual; RMSNorm; gate/up; SiLU; nhân hai nhánh;
  down; cộng residual.
- Final RMSNorm, LM head, greedy argmax.

Lõi gồm năm khối phần cứng:

| Khối | Vai trò |
|---|---|
| Matmul engine OS-G | Mọi phép nhân ma trận: Linear, LM head, QK, PV |
| Khối hậu xử lý | Requant, RMSNorm, RoPE, softmax, SiLU, cộng residual, embedding, argmax |
| Bộ nhớ trên chip | Bộ đệm nạp trước trọng số, bộ đệm activation, KV cache, hệ số và bảng tra |
| Bộ máy DMA | Sinh yêu cầu đọc/ghi bộ nhớ, giữ chỗ trong bộ đệm trước khi phát yêu cầu, nhận dữ liệu trả về |
| Bộ điều phối | Nhận lệnh, đọc bảng mô tả model khi lệnh yêu cầu, điều khiển lịch chạy, báo trạng thái và lỗi |

KV cache và activation chỉ nằm trên chip. Lõi dùng DDR cho hai loại dữ liệu:

- Dữ liệu chỉ đọc: trọng số, hệ số, bảng tra, bảng mô tả model.
- Dữ liệu xuất: logits và dump. Dump là bản chép một tensor trung gian (ví dụ
  đầu ra RMSNorm của một layer) từ bộ nhớ trên chip ra DDR, để phần mềm so với
  golden khi gỡ lỗi.

### 0.1.2. Ngoài lõi

- Khối giao tiếp với CPU: nhận yêu cầu của CPU, chuyển thành lệnh và token cho
  lõi, trả trạng thái và token được chọn cho CPU. CPU giao việc bằng lệnh tùy
  biến (CI, lệnh máy do dự án thêm vào CPU) hoặc bằng MMIO (đọc/ghi thanh ghi của
  TinyLLM như đọc/ghi một địa chỉ bộ nhớ).
- Bộ đệm token mà CPU ghi vào.
- Tạo ngắt.
- AXI master: khối chuyển yêu cầu bộ nhớ của lõi thành các burst AXI4 và đổi mã
  lỗi AXI sang mã lỗi của lõi. AXI4 là giao thức bus của AMD/Arm; một burst là
  một lần gửi địa chỉ kèm một chuỗi nhịp dữ liệu liên tiếp.
- Đổi độ rộng dữ liệu, CDC (chuyển tín hiệu an toàn giữa hai miền xung nhịp),
  đồng bộ reset.
- Interconnect (mạng nối các khối của SoC), MIG (bộ điều khiển DDR4 do AMD cung
  cấp), xung nhịp và reset hệ thống.
- Công cụ đóng gói trọng số trên máy tính và đường nạp dữ liệu vào DDR.
- Firmware, tokenizer, detokenizer.

### 0.1.3. Truy cập bộ nhớ

- Lõi phát yêu cầu đọc và ghi dạng trừu tượng. Mỗi yêu cầu gồm địa chỉ byte và
  độ dài. Lõi không phát tín hiệu AXI.
- Lý do: lõi không phụ thuộc giao thức bus, và testbench của lõi dùng được mô
  hình bộ nhớ đơn giản có độ trễ tùy ý.

Ghi chú: AXI master có thể được chuyển vào trong lõi mà không phải đổi các khối
khác. Khi đó lõi có cổng AXI4, còn cổng ở mục 0.2 trở thành giao diện nội bộ
giữa bộ máy DMA và AXI master. Cổng AXI4 ở mép `tinyllm_top` nối vào
interconnect không đổi.

### 0.1.4. Các trường hợp ở biên

Bảng sau ghi các việc nằm ở chỗ lõi tiếp giáp bên ngoài, để mỗi việc có đúng một
bên chịu trách nhiệm.

Các giao diện trong bảng được định nghĩa ở mục 0.2.

| Việc | Trong lõi | Ngoài lõi | Giao diện |
|---|---|---|---|
| Lệnh | Nhận lệnh, kiểm tra hợp lệ, giữ trạng thái và mã lỗi | Khối giao tiếp với CPU chuyển yêu cầu của CPU thành lệnh | Cổng lệnh, cổng trạng thái |
| Token vào và ra | Nhận token vào, xuất token được chọn | Bộ đệm token cho CPU | Cổng token |
| Báo xong | Tín hiệu bận/xong | Ngắt, hoặc thanh ghi để CPU hỏi vòng | Cổng trạng thái |
| Đọc/ghi DDR | Sinh yêu cầu, giữ chỗ trong bộ đệm, giới hạn số yêu cầu chờ, nhận dữ liệu | AXI master, đổi độ rộng, CDC, interconnect, MIG | Cổng bộ nhớ |
| Lỗi phản hồi bộ nhớ | Dừng và giữ mã lỗi | Đổi `RRESP`, `BRESP` của AXI sang mã lỗi của cổng bộ nhớ | Cổng bộ nhớ |
| Dữ liệu trong DDR | Định nghĩa định dạng; đọc và kiểm tra bảng mô tả model | Công cụ đóng gói tạo dữ liệu; nạp dữ liệu vào DDR | Định dạng dữ liệu trong DDR ([mục 3.1](03-du-lieu-bo-nho.md)) |
| Hệ số và bảng tra (ROM RoPE, LUT) | Bộ nhớ chứa trên chip | Công cụ đóng gói tạo nội dung | Định dạng dữ liệu trong DDR |
| Vòng sinh token | Một lệnh chạy một lượt, từ embedding tới argmax | Firmware lặp lệnh và đưa token vừa chọn vào lệnh kế tiếp | Cổng lệnh, cổng token |
| Chọn token | Greedy argmax | Cách lấy mẫu khác, chạy trên logits do lõi xuất | Cổng bộ nhớ (ghi logits) |
| Dump, logits, bộ đếm | Tạo dữ liệu, ghi dump và logits qua cổng bộ nhớ, giữ bộ đếm | Thanh ghi để CPU đọc bộ đếm; so với golden bằng phần mềm | Cổng bộ nhớ, cổng trạng thái |
| Reset | Nhận reset đã đồng bộ với xung nhịp lõi | Bộ đồng bộ reset | Tín hiệu reset |
| Xung nhịp | Một miền xung nhịp; tắt hàng mảng không dùng trong một phép | Tạo xung nhịp; mọi phần tử trên mạng xung nhịp | Tín hiệu xung nhịp |

: Các việc ở ranh giới lõi.

Mọi hệ số và bảng tra được nạp từ DDR theo bảng mô tả model, cùng đường với
trọng số; không khắc sẵn lúc tổng hợp. Lý do: đổi bộ hệ số không phải tổng hợp
lại thiết kế.

## 0.2. Giao diện của lõi

Lõi có bốn cổng: cổng lệnh, cổng token, cổng bộ nhớ và cổng trạng thái, cộng
xung nhịp `clk` và reset `rst_n`. S1–S6 trong mục này là các giả định hệ thống ở
mục 0.3; B0–B6 là các quyết định ranh giới ở mục 0.4.

| Cổng | Hướng dữ liệu | Nội dung |
|------|----------|--------------------|
| Lệnh | vào | Một lệnh cho mỗi lượt tính |
| Token | vào và ra | Token vào của lượt; token được chọn |
| Bộ nhớ | hai chiều | Yêu cầu đọc/ghi và dữ liệu, một bộ cho mỗi cổng bộ nhớ |
| Trạng thái | ra, cộng một tín hiệu xóa lỗi | Bận, xong, lỗi, độ dài cache, bộ đếm |

: Các cổng của lõi.

### 0.2.1. Quy tắc chung

- Mọi tín hiệu của lõi thuộc miền xung nhịp `clk` và được lấy mẫu ở cạnh lên.
- Các luồng dữ liệu dùng **bắt tay valid/ready**. Một lần chuyển xảy ra ở cạnh
  lên mà tại đó `valid = 1` và `ready = 1`. Khi `valid = 1` và `ready = 0`, bên
  phát giữ nguyên `valid` và dữ liệu cho tới lần chuyển. `valid` không được phụ
  thuộc tổ hợp vào `ready`; `ready` được phép phụ thuộc vào `valid`.
- **Tính đúng không phụ thuộc thời gian.** Kết quả của một lệnh (token ra,
  logits, dump, mã lỗi, độ dài cache) chỉ phụ thuộc vào lệnh, token vào, dữ liệu
  trong DDR, bảng mô tả model đang giữ và độ dài cache trước lệnh. Độ trễ phản
  hồi và các khoảng dừng trên mọi cổng chỉ làm thay đổi thời gian chạy.
- Lõi không có bộ đếm thời gian chờ (timeout), vì timeout làm kết quả phụ thuộc
  vào độ trễ. Nếu bộ nhớ không bao giờ trả lời thì lõi ở trạng thái bận mãi;
  chỉ reset đưa lõi về trạng thái ban đầu.

### 0.2.2. Cổng lệnh

Một lệnh yêu cầu lõi chạy một **lượt** cho $T$ token liên tiếp, bắt đầu từ vị
trí $L_{prev}$: token thứ $j$ của lượt có vị trí $L_{prev} + j$, với
$0 \le j < T$.

- Lượt có $T = 1$ là **decode**.
- Lượt có $T > 1$ là **prefill**. Với $L_{prev} = 0$ đó là prompt đầu tiên. Với
  $L_{prev} > 0$ đó là đoạn token nối thêm vào cache đã có, ví dụ câu hỏi tiếp
  theo trong một hội thoại.
- Lõi xử lý cả $T$ token trong một lượt (B2).

Lệnh ở đây là một lần chuyển trên cổng lệnh, không phải lệnh máy của CPU. Lõi
không quy định CPU tạo lệnh bằng cách nào; phần vỏ tạo lệnh từ yêu cầu của CPU.

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `cmd_valid` | vào | 1 | Có lệnh |
| `cmd_ready` | ra | 1 | Lõi nhận lệnh; bằng 1 khi và chỉ khi lõi ở trạng thái rỗi |
| `cmd_load_desc` | vào | 1 | 1: đọc bảng mô tả model trước khi chạy lượt |
| `cmd_model_addr` | vào | `MEM_AW` | Địa chỉ byte của bảng mô tả model trong DDR, căn theo `MEM_DW/8`; chỉ dùng khi `cmd_load_desc = 1` |
| `cmd_l_prev` | vào | 10 | $L_{prev}$ |
| `cmd_t` | vào | 10 | $T$ |

: Tín hiệu cổng lệnh. `MEM_AW`, `MEM_DW` là tham số ở mục 0.2.4.

Lệnh còn mang các trường cho dữ liệu xuất (B4): địa chỉ vùng ghi trong DDR (căn
theo `MEM_DW/8`), có ghi logits của token cuối hay không, và chọn tensor nào để
dump. Tên và độ rộng của các trường này chốt ở [phần 10](10-quan-sat.md).

**Bảng mô tả model** (B5). Bảng nằm trong DDR, cạnh trọng số. Bảng ghi kích
thước model, địa chỉ và kích thước từng tensor; định dạng ở
[mục 3.1](03-du-lieu-bo-nho.md). Khi `cmd_load_desc = 1`, lõi đọc và kiểm tra
bảng, rồi giữ bảng trên chip cho các lệnh sau. Sau reset, lõi chưa có bảng.

**Độ dài cache.** Lõi giữ thanh ghi `cache_len` (unsigned 10 bit): số vị trí đầu
của KV cache đang chứa dữ liệu hợp lệ. Sau reset, `cache_len = 0`.

**Kiểm tra khi nhận lệnh.** Lệnh hợp lệ khi thỏa cả bốn điều kiện sau:

1. $T \ge 1$.
2. $L_{prev} + T \le 512$, độ dài context lớn nhất (numerical contract).
3. $L_{prev} \le$ `cache_len`. Lệnh không được đọc vị trí KV chưa được ghi.
4. Nếu `cmd_load_desc = 0` thì lõi đang giữ một bảng mô tả hợp lệ. Nếu
   `cmd_load_desc = 1` thì $L_{prev} = 0$, vì KV cũ có thể thuộc model khác.

Ví dụ: với `cache_len = 20`, lệnh $(L_{prev} = 20, T = 1)$ là decode tiếp theo
và hợp lệ. Lệnh $(L_{prev} = 0, T = 7)$ bắt đầu chuỗi mới và hợp lệ. Lệnh
$(L_{prev} = 21, T = 1)$ không hợp lệ.

**Cập nhật KV và độ dài cache.**

- Lệnh không hợp lệ không thay đổi `cache_len` hay KV cache. Lõi chuyển sang
  trạng thái lỗi.
- Khi nhận một lệnh hợp lệ, lõi đặt `cache_len` = $L_{prev}$. Lượt tính chỉ ghi
  KV tại các vị trí từ $L_{prev}$ tới $L_{prev} + T - 1$.
- Khi lượt xong không lỗi, lõi đặt `cache_len` = $L_{prev} + T$.
- Khi lượt dừng vì lỗi, `cache_len` giữ bằng $L_{prev}$. KV của các vị trí nhỏ
  hơn $L_{prev}$ vẫn dùng được.
- Nếu bảng mô tả vừa đọc không hợp lệ thì lõi không còn giữ bảng hợp lệ nào.

**Hàng đợi lệnh.** Không có. `cmd_ready = 1` chỉ khi lõi rỗi, nên lệnh đến lúc
lõi đang bận sẽ chờ ở phần vỏ. Lý do: lệnh decode kế tiếp cần token mà lệnh
trước vừa chọn, nên hàng đợi không giúp chồng lấp được.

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

- Sau khi nhận một lệnh hợp lệ, lõi nhận đúng $T$ token vào, theo thứ tự vị trí.
  Lõi được phép giữ `tok_in_ready = 0` bao lâu tùy ý. Bên ngoài phải cấp đủ $T$
  token; nếu thiếu, lõi chờ mãi.
- Token vào có ID không nhỏ hơn kích thước từ vựng của model là lỗi. Lõi
  ngừng nhận token và chuyển sang trạng thái lỗi. Bên ngoài phải xóa các token
  còn lại của lượt đó.
- Mỗi lượt xong không lỗi xuất đúng một token ra: kết quả argmax của vị trí
  $L_{prev} + T - 1$.

Token vào là luồng, không đi qua DDR. Bộ đệm token nằm ở phần vỏ: CPU ghi token
vào và đọc token ra qua phần vỏ, bằng lệnh tùy biến hoặc MMIO; phần vỏ đẩy token
vào cổng theo thứ tự. Lõi không định địa chỉ trong bộ đệm này.

### 0.2.4. Cổng bộ nhớ

Lõi có `MEM_PORTS` cổng bộ nhớ, mỗi cổng gồm một kênh đọc và một kênh ghi. Với
`MEM_PORTS = 2`, mỗi tín hiệu dưới đây là một mảng hai phần tử. Lõi chỉ ghi qua
cổng 0.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|-----------|--------------------|-------|---------|
| `MEM_PORTS` | Số cổng bộ nhớ | 1 (S1) | 1, 2 |
| `MEM_DW` | Độ rộng một từ dữ liệu, bit | 512 (S3) | 128, 256, 512 |
| `MEM_AW` | Độ rộng địa chỉ byte | 31 (S6) | $\ge$ 28 |
| `MEM_LEN_W` | Độ rộng trường độ dài, bằng $\log_2$ của 32768 / `MEM_DW` | 6 | 6–8 |
| `RD_OUTSTANDING` | Số yêu cầu đọc đang chờ tối đa trên mỗi cổng | 8 (S2) | $\ge$ 1 |
| `WR_OUTSTANDING` | Số yêu cầu ghi đang chờ tối đa | 2 | $\ge$ 1 |

: Tham số của cổng bộ nhớ. Cận dưới của `MEM_AW` là ước tính: $2^{28}$ byte =
256 MiB chứa được 128,25 MiB trọng số cùng hệ số và vùng ghi.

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

Nhờ các ràng buộc này, mỗi yêu cầu ứng với đúng một burst AXI4 INCR có nhịp đủ
độ rộng. Với `MEM_DW` $\ge 128$, một yêu cầu không quá 256 nhịp, là giới hạn của
AXI4. AXI master ngoài lõi chỉ đổi tín hiệu, không cần chia yêu cầu, không cần
bộ đệm dữ liệu và không phải sắp xếp lại thứ tự dữ liệu trả về.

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
- Mọi lần ghi là ghi đủ từ; không có mặt nạ byte. Vùng ghi logits và dump được
  đệm cho đủ từ.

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

Cổng trạng thái còn có hai nhóm tín hiệu. Ngữ nghĩa của chúng chốt ở đây; tên
và độ rộng chốt ở phần nêu trong ngoặc:

- **Mã lỗi và vị trí lỗi.** Lõi báo loại lỗi, cùng với layer và phép đang chạy
  khi lỗi ([phần 8](08-bo-dieu-phoi.md), nơi định nghĩa bảng mã phép). Độ rộng
  của trường layer phụ thuộc số layer của model.
- **Bộ đếm hiệu năng.** Lõi cho đọc từng bộ đếm qua một cổng đọc chọn theo chỉ
  số, để phần vỏ tự đặt các bộ đếm vào bản đồ thanh ghi
  ([phần 10](10-quan-sat.md), nơi định nghĩa danh sách bộ đếm). Bộ đếm về 0 khi
  reset và khi nhận lệnh, để mỗi bộ đếm đo đúng một lượt.

**Các loại lỗi** (B6):

- Lệnh không hợp lệ theo mục 0.2.2.
- Địa chỉ trong lệnh không căn lề.
- Bảng mô tả model không hợp lệ.
- Token vào ngoài miền từ vựng.
- Lỗi phản hồi đọc.
- Lỗi phản hồi ghi.

Lõi có ba trạng thái:

| Trạng thái | `st_busy` | `st_err` | `cmd_ready` | Chuyển sang |
|------|------|------|-------|--------------------|
| Rỗi | 0 | 0 | 1 | Bận khi nhận lệnh hợp lệ; lỗi khi nhận lệnh không hợp lệ |
| Bận | 1 | 0 | 0 | Rỗi khi lượt xong; lỗi khi gặp lỗi và đã nhận hết phản hồi đang chờ |
| Lỗi | 0 | 1 | 0 | Rỗi ở chu kỳ sau khi `err_clr = 1` |

: Trạng thái của lõi.

**Lượt xong** khi thỏa cả ba điều kiện: token ra đã được nhận; mọi yêu cầu ghi
đã có phản hồi; không còn yêu cầu đọc nào đang chờ. Ở chu kỳ đó lõi phát
`st_done = 1` và đặt `cache_len` = $L_{prev} + T$.

Ở trạng thái lỗi, mã lỗi, vị trí lỗi và `st_err_addr` giữ nguyên tới khi lỗi
được xóa. Ở trạng thái rỗi và bận, mã lỗi bằng giá trị "không lỗi".

Lõi không có cổng để đọc trực tiếp bộ nhớ trên chip. Dữ liệu gỡ lỗi ra ngoài qua
dump.

### 0.2.6. Xung nhịp và reset

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `clk` | vào | 1 | Xung nhịp lõi, tần số theo S3 |
| `rst_n` | vào | 1 | Reset đồng bộ, tích cực thấp |

: Tín hiệu xung nhịp và reset.

- `rst_n` là reset đồng bộ: lõi lấy mẫu nó ở cạnh lên của `clk`. Phần vỏ bảo đảm
  `rst_n` đã được đồng bộ với `clk`. Lý do: các thanh ghi trong DSP48E2 chỉ có
  reset đồng bộ (kiến thức chung, AMD UG579), nên reset không đồng bộ ngăn công
  cụ đặt thanh ghi pipeline vào trong DSP.
- Sau reset: lõi ở trạng thái rỗi, `cache_len = 0`, chưa có bảng mô tả model,
  không có yêu cầu bộ nhớ đang chờ, bộ đếm bằng 0.
- Nội dung URAM và BRAM không được reset. KV cache được coi là rỗng nhờ
  `cache_len = 0`.
- Mọi khối trên đường bộ nhớ giữa lõi và DDR, kể cả AXI master, phải được reset
  cùng lúc với lõi. Nếu không, phản hồi của yêu cầu phát trước reset có thể tới
  lõi sau reset.
- Lõi chỉ có một miền xung nhịp. Hàng mảng không dùng trong một phép được tắt bằng
  clock enable của DSP48E2 và flip-flop, không chặn xung nhịp trên mạng xung nhịp.
  Lý do: không cần bộ đệm xung nhịp có cổng chặn và không thêm miền xung nhịp.

## 0.3. Giả định hệ thống cần kiến trúc sư SoC chốt

Thiết kế lõi dựa trên các giả định sau về SoC và board VCU118. Đại lượng chưa đo
được ghi thành khoảng. Mọi lựa chọn phần cứng ở các phần sau phải đúng với mọi
giá trị trong khoảng; số đo trên board chỉ thu hẹp khoảng hiệu năng ở B0.

| # | Giả định | Giá trị | Hệ quả cho lõi |
|--|----------|----------------------|------------|
| S1 | Kênh DDR4 cho TinyLLM | Một kênh DDR4-2400, 64 bit dữ liệu, đỉnh 19,2 GB/s. TinyLLM dùng riêng kênh này khi lõi bận. Khi lõi rỗi, phần vỏ cho bộ nạp trọng số và CPU truy cập kênh này | `MEM_PORTS` = 1 |
| S2 | Băng thông duy trì và độ trễ đọc | Băng thông 70–90% của đỉnh, tức 13,4–17,3 GB/s; danh định 85%. Độ trễ đọc 100 ns – 1 µs, kể cả lúc DRAM refresh | `RD_OUTSTANDING` = 8; bộ đệm nạp trước 288 KiB |
| S3 | Xung nhịp lõi | `ui_clk` của MIG trên kênh S1: 300 MHz. Khoảng hợp lệ 250–300 MHz | `MEM_DW` = 512; đường dữ liệu bộ nhớ không cần CDC |
| S4 | Ngân sách tài nguyên | Khoảng một SLR của XCVU9P: $\approx$ 2.280 DSP, $\approx$ 320 khối URAM (11,25 MiB), $\approx$ 720 khối BRAM36 | Mảng nhân–cộng 576 DSP; không giữ LM head trên chip |
| S5 | Chỗ đặt code, dữ liệu của CPU và bảng tokenizer | Kênh DDR4 còn lại, kèm cache BRAM của CPU | CPU không tranh băng thông kênh S1 khi lõi bận |
| S6 | Không gian địa chỉ của TinyLLM | Toàn bộ kênh S1, bắt đầu từ địa chỉ 0; 2 GiB khi MIG dùng 64 bit dữ liệu | `MEM_AW` = 31 |

: Giả định hệ thống.

**S1.** Mỗi token decode phải đọc hết 128,25 MiB trọng số, nên băng thông DDR
quyết định tốc độ decode. Một kênh dùng riêng cho tốc độ ổn định, không phụ
thuộc CPU và Dilithium đang làm gì. Bộ chọn giữa lõi, bộ nạp và CPU nằm ngoài
lõi.

**S2.** Băng thông duy trì thấp hơn đỉnh vì DRAM phải refresh, đổi hàng và đổi
chiều đọc/ghi. Băng thông đọc được gọi là **duy trì** khi đo trên một lần đọc
dài. **Độ trễ đọc** là thời gian từ lúc phát yêu cầu tới lúc nhận từ dữ liệu đầu
tiên. Cách định cỡ, dùng đầu cao của khoảng (ước tính):

- Số byte đang chờ $\ge$ băng thông × độ trễ = 17,3 GB/s × 1 µs
  $\approx$ 17 KB, tức khoảng 5 yêu cầu 4 KiB. Chọn 8 để có dư.
- Bộ đệm nạp trước $\ge$ băng thông × thời gian dài nhất mảng ngừng nhận trọng
  số + số byte đang chờ = 17,3 GB/s × 4,3 µs + 32 KiB $\approx$ 105 KiB. Chọn
  288 KiB, gồm 3 làn 96 KiB
  ([mục 3.2.2](03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước)). Thời gian 4,3 µs là
  ước tính, kiểm tra ở
  [phần 7](07-lich-thuc-thi.md).

**S3.** `ui_clk` là xung nhịp ở giao diện người dùng của MIG. Với DDR4-2400 và tỉ
lệ 4:1, MIG chạy 300 MHz với bus 512 bit. 512 bit × 300 MHz = 19,2 GB/s, bằng
băng thông đỉnh, nên cổng bộ nhớ không thành nút cổ chai và lõi không cần chạy
nhanh hơn. Lõi và MIG chung xung nhịp nên đường dữ liệu bộ nhớ không cần CDC.
CDC chỉ có trên đường lệnh, token và trạng thái sang phía CPU, ở phần vỏ.

Nếu không đạt timing ở 300 MHz:

1. Sửa pipeline và cách đặt khối trước.
2. Nếu vẫn không đạt, lõi chạy ở 250 MHz bằng xung nhịp riêng, phần vỏ thêm CDC
   trên đường bộ nhớ, `MEM_DW` giữ 512. Cổng bộ nhớ khi đó chở tối đa 16,0 GB/s,
   nên decode chậm hơn tối đa khoảng 8% ở đầu cao của S2.

Theo AMD DS923, ở VCCINT 0,85 V FMAX của DSP48E2 là 775 MHz, của URAM có thanh
ghi đầu ra là 600 MHz; ở 0,72 V các giới hạn này thấp hơn khoảng 17–21%. FMAX là
tần số tối đa của một khối riêng lẻ. VCCINT phụ thuộc phiên bản board, nên phải
kiểm tra board trước khi tin vào 300 MHz.

**S4.** SLR là một mảnh silicon; XCVU9P ghép ba SLR, và tín hiệu đi qua ranh giới
SLR chậm hơn. Ngân sách là tổng của AMD DS890 chia đều cho 3 (ước tính).

- DSP: mảng nhân–cộng $9 \times 64$ PE dùng 576 DSP
  ([mục 4.1](04-matmul-os-g.md#41-kích-thước-và-tham-số)); phần còn lại, khoảng
  1.700 DSP, cho khối hậu xử lý.
- URAM: KV cache 192 khối; bộ đệm activation cho prefill 512 token 72–90 khối
  (ước tính, B2). Tổng 264–282 khối, dưới 320
  ([mục 3.6](03-du-lieu-bo-nho.md#36-tổng-dung-lượng)).
- BRAM: bộ đệm nạp trước 288 KiB đặt trong BRAM, 72 khối BRAM36 (mỗi khối 4 KiB
  dữ liệu, rộng 64 bit), trên khoảng 720 khối mỗi SLR (ước tính). Lý do: khi
  decode, bộ đệm phải cấp 1.536 bit mỗi chu kỳ
  ([mục 4.6.1](04-matmul-os-g.md#461-nguồn-và-thứ-tự-đọc)), mà 288 KiB URAM
  chỉ là 8 khối, rộng tổng cộng 576 bit. 72 khối BRAM36 tạo được 3 làn, mỗi làn
  rộng 512 bit.
- LM head (27 MiB) không vừa ngân sách, nên được đọc từ DDR ở mỗi token.
- Chọn kênh DDR4 nào và đặt lõi ở SLR nào: chốt khi đặt thiết kế lên board.
  Ghi chú: đặt lõi cùng SLR với các bank I/O của kênh S1 giúp đường bộ nhớ không
  phải qua ranh giới SLR.

**S6.** Lõi chỉ dùng phần đầu của kênh: trọng số, hệ số, bảng mô tả và vùng ghi;
`MEM_AW` $\ge$ 28 là đủ. Chọn 31 để lõi thấy cả kênh. Dung lượng 2 GiB xác nhận khi
tạo MIG.

## 0.4. Quyết định ranh giới do TinyLLM chốt

| # | Quyết định | Giá trị |
|--|----------|------------------------------|
| B0 | Mục tiêu hiệu năng | Decode 7,8–10,1 ms/token. Prefill $T = 512$: khoảng 344 ms (ước tính); cận trên chốt cùng mô hình chu kỳ ở mục 7.1. Cả hai ở 300 MHz, một kênh DDR4 |
| B1 | Mức tự chủ của lõi | Một lệnh chạy đúng một lượt, từ embedding tới argmax. Không có chế độ tự sinh nhiều token; firmware lặp lệnh |
| B2 | Ngữ nghĩa lệnh và KV | KV giữ lại giữa các lệnh. Lệnh nhận mọi $L_{prev}$, $T$ thỏa mục 0.2.2, kể cả $L_{prev} > 0$ với $T > 1$. Lõi xử lý cả $T$ token trong một lượt |
| B3 | Chọn token | Greedy argmax; hòa thì chọn ID nhỏ nhất. Cách chọn khác chạy ngoài lõi, trên logits |
| B4 | Dữ liệu xuất ngoài token | Logits của token cuối, dump tensor theo tên boundary, bộ đếm hiệu năng |
| B5 | Bảng mô tả model | Bảng nằm trong DDR; lệnh chỉ đưa địa chỉ bảng. Lõi tự đọc kích thước model, địa chỉ và kích thước từng tensor, giữ bảng trên chip, chỉ đọc lại khi lệnh yêu cầu |
| B6 | Báo lỗi và dừng | Các loại lỗi ở mục 0.2.5. Khi gặp lỗi, lõi ngừng phát yêu cầu mới, nhận hết phản hồi đang chờ, rồi giữ mã lỗi tới khi được xóa |

: Quyết định ranh giới.

**B0.** Decode bị giới hạn bởi băng thông DDR; prefill bị giới hạn bởi số DSP.

- Decode: 135.783.040 byte mỗi token chia cho 17,3–13,4 GB/s (S2). Số byte gồm
  134.479.872 byte trọng số (numerical contract) và 1.303.168 byte hệ số và hàng
  embedding ([mục 3.5](03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển)).
- Prefill: 58,9 G MAC chia cho $576 \cdot 300$ MHz là 341 ms; tính theo từng
  tile, kể cả tile lẻ, là 344 ms
  ([mục 4.1.4](04-matmul-os-g.md#414-hệ-quả)). Số MAC là tổng của
  512 × 106,17 M (Linear của decoder), 28,3 M (LM head cho token cuối) và
  4,54 G (QK và PV có causal mask).
- Hai con số chưa tính thời gian mảng chờ DDR; mô hình chu kỳ đầy đủ ở
  [mục 7.1](07-lich-thuc-thi.md). Ở 250 MHz, prefill chậm hơn 1,2 lần.

**B2.** Cho $L_{prev} > 0$ với $T > 1$ để nối thêm câu hỏi mới vào hội thoại mà
không tính lại cả prompt. Phần cứng chỉ thêm việc dịch causal mask đi $L_{prev}$
vị trí. Lõi giữ activation của cả $T$ token trên chip, để mỗi trọng số chỉ đọc
một lần cho mỗi layer (khoảng 3 MiB ở $T = 512$, S4). Nếu
[phần 3](03-du-lieu-bo-nho.md) cho thấy không đủ chỗ, lõi tự chia lượt thành các
đợt nhỏ hơn bên trong; giao diện không đổi.

**B5.** Lõi đọc bảng vì bộ điều phối và DMA cần địa chỉ từng tensor để phát yêu
cầu đúng. Phần vỏ chỉ đổi yêu cầu trừu tượng sang AXI và không cần hiểu định dạng
model. Bảng do cùng công cụ đóng gói sinh ra cạnh trọng số, nên luôn khớp với
trọng số; CPU không cần biết bố trí trọng số. Bảng chỉ cỡ vài KiB và chỉ đọc một
lần, nên đi qua DDR không làm chậm lõi.

## 0.5. Quy ước RTL chung

- **Ngôn ngữ và công cụ:** SystemVerilog. Tổng hợp và đặt–nối dây bằng Vivado;
  mô phỏng bằng Verilator. Phiên bản công cụ chốt khi bắt đầu viết RTL.
- **Reset:** đồng bộ, tích cực thấp, theo mục 0.2.6.
- **Bắt tay valid/ready:** dùng cho mọi luồng dữ liệu, ở cổng của lõi và giữa
  các khối bên trong, theo quy tắc ở mục 0.2.1. Khi `valid = 1` và `ready = 0`,
  bên phát giữ nguyên dữ liệu.
- **Thứ tự byte:** little-endian. Trong một từ rộng, phần tử có chỉ số nhỏ nằm ở bit thấp: phần tử thứ $i$ rộng $w$ bit nằm ở
  bit $[w(i+1)-1 : wi]$.
- **Đặt tên và package tham số:** chốt khi bắt đầu viết RTL.
