---
trang_thai: nháp
ngay_chot:
---

# Phần 0. Ranh giới lõi và các mục chốt trước

## 0.0. Ý chính

Phần này xác định lõi tính toán gồm những gì, giao tiếp với bên ngoài qua giao
diện nào, và các giả định hệ thống mà thiết kế lõi dựa vào.

- Lõi chạy trọn một lượt suy luận SmolLM2-135M, từ embedding lookup tới chọn
  token, và có bộ điều phối riêng.
- Lõi truy cập bộ nhớ bằng yêu cầu trừu tượng gồm địa chỉ và độ dài. AXI master
  nằm ngoài lõi; mỗi yêu cầu ứng với đúng một burst AXI4.
- Lõi có bốn cổng (lệnh, token, bộ nhớ, trạng thái) trong một miền xung nhịp.
  Kết quả của lõi không phụ thuộc độ trễ trên các cổng.
- Mỗi lệnh chạy một lượt cho $T$ token từ vị trí $L_{prev}$. Độ dài cache chỉ
  tăng khi lượt xong không lỗi.

**Phụ thuộc:** contract §5 (miền của token, vị trí và độ dài cache), contract
§12 (thứ tự byte).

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
| Bộ điều phối | Nhận lệnh, đọc bảng mô tả model, điều khiển lịch chạy, báo trạng thái và lỗi |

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
| Hệ số và bảng tra (ROM RoPE, LUT) | Bộ nhớ chứa trên chip | Công cụ tạo nội dung | Định dạng dữ liệu trong DDR, hoặc nội dung khởi tạo lúc tổng hợp |
| Vòng sinh token | Một lệnh chạy một lượt, từ embedding tới argmax | Firmware lặp lệnh và đưa token vừa chọn vào lệnh kế tiếp | Cổng lệnh, cổng token |
| Chọn token | Greedy argmax | Cách lấy mẫu khác, chạy trên logits do lõi xuất | Cổng bộ nhớ (ghi logits) |
| Dump, logits, bộ đếm | Tạo dữ liệu, ghi dump và logits qua cổng bộ nhớ, giữ bộ đếm | Thanh ghi để CPU đọc bộ đếm; so với golden bằng phần mềm | Cổng bộ nhớ, cổng trạng thái |
| Reset | Nhận reset đã đồng bộ với xung nhịp lõi | Bộ đồng bộ reset | Tín hiệu reset |
| Xung nhịp | Một miền xung nhịp; tắt hàng không dùng khi decode | Tạo xung nhịp; mọi phần tử trên mạng xung nhịp | Tín hiệu xung nhịp |

: Các việc ở ranh giới lõi.

> **Mở:** Ba dòng của bảng còn phụ thuộc quyết định ở mục 0.4: nạp hệ số và
> bảng tra từ DDR hay khắc sẵn lúc tổng hợp; có chế độ tự sinh token không (nếu
> có thì vòng sinh token chuyển vào lõi); có xuất logits không.

## 0.2. Giao diện của lõi

Lõi có bốn cổng: cổng lệnh, cổng token, cổng bộ nhớ và cổng trạng thái, cộng
xung nhịp `clk` và reset `rst_n`. S1–S6 trong mục này là các giả định hệ thống ở
mục 0.3; B1–B7 là các quyết định ranh giới ở mục 0.4.

| Cổng | Hướng dữ liệu | Nội dung |
|---|---|---|
| Lệnh | vào | Một lệnh cho mỗi lượt tính |
| Token | vào và ra | Token vào của lượt; token được chọn |
| Bộ nhớ | hai chiều | Yêu cầu đọc/ghi và dữ liệu, một bộ cho mỗi cổng bộ nhớ |
| Trạng thái | ra, cộng một tín hiệu xóa lỗi | Bận, xong, lỗi, độ dài cache, bộ đếm |

: Các cổng của lõi.

> **Đề xuất:** Toàn bộ mục 0.2 là đề xuất chờ duyệt. Các dấu `Đề xuất` và `Mở`
> bên trong đánh dấu các điểm có phương án khác hoặc phụ thuộc mục 0.3, 0.
### 0.2.1. Quy tắc chung

- Mọi tín hiệu của lõi thuộc miền xung nhịp `clk` và được lấy mẫu ở cạnh lên.
- Các luồng dữ liệu dùng **bắt tay valid/ready**. Một lần chuyển xảy ra ở cạnh
  lên mà tại đó `valid = 1` và `ready = 1`. Khi `valid = 1` và `ready = 0`, bên
  phát giữ nguyên `valid` và dữ liệu cho tới lần chuyển. `valid` không được phụ
  thuộc tổ hợp vào `ready`; `ready` được phép phụ thuộc vào `valid`.
- **Tính đúng không phụ thuộc thời gian.** Kết quả của một lệnh (token ra,
  logits, dump, mã lỗi, độ dài cache) chỉ phụ thuộc vào lệnh, token vào, dữ liệu
  trong DDR và độ dài cache trước lệnh. Độ trễ phản hồi và các khoảng dừng trên
  mọi cổng chỉ làm thay đổi thời gian chạy.
- Lõi không có bộ đếm thời gian chờ (timeout), vì timeout làm kết quả phụ thuộc
  vào độ trễ. Nếu bộ nhớ không bao giờ trả lời thì lõi ở trạng thái bận mãi;
  chỉ reset đưa lõi về trạng thái ban đầu.

### 0.2.2. Cổng lệnh

Một lệnh yêu cầu lõi chạy một **lượt** cho $T$ token liên tiếp, bắt đầu từ vị
trí $L_{prev}$: token thứ $j$ của lượt có vị trí $L_{prev} + j$, với
$0 \le j < T$. Prefill là lượt có $T$ bằng độ dài prompt và $L_{prev} = 0$.
Decode là lượt có $T = 1$.

Lệnh ở đây là một lần chuyển trên cổng lệnh, không phải lệnh máy của CPU. Lõi
không quy định CPU tạo lệnh bằng cách nào; phần vỏ tạo lệnh từ các thanh ghi mà
CPU ghi.

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
| `cmd_valid` | vào | 1 | Có lệnh |
| `cmd_ready` | ra | 1 | Lõi nhận lệnh; bằng 1 khi và chỉ khi lõi ở trạng thái rỗi |
| `cmd_model_addr` | vào | `MEM_AW` | Địa chỉ byte của dữ liệu model trong DDR, căn theo `MEM_DW/8` |
| `cmd_l_prev` | vào | 10 | $L_{prev}$ |
| `cmd_t` | vào | 10 | $T$ |

: Tín hiệu cổng lệnh. `MEM_AW`, `MEM_DW` là tham số ở mục 0.2.4.

Lệnh còn mang các trường cho dữ liệu xuất: địa chỉ vùng ghi trong DDR, có ghi
logits của token cuối hay không, và chọn tensor nào để dump. Tên và độ rộng của
các trường này chốt cùng B4 và cách chọn dump ở [phần 11](11-quan-sat.md).

**Độ dài cache.** Lõi giữ thanh ghi `cache_len` (unsigned 10 bit): số vị trí đầu
của KV cache đang chứa dữ liệu hợp lệ. Sau reset, `cache_len = 0`.

**Kiểm tra khi nhận lệnh.** Lệnh hợp lệ khi thỏa cả ba điều kiện sau (miền giá
trị theo [contract §5](../numerical_contract_v1.md#5-kv-cache-gqa-và-vị-trí)):

1. $T \ge 1$.
2. $L_{prev} + T \le 512$.
3. $L_{prev} \le$ `cache_len`. Lệnh không được đọc vị trí KV chưa được ghi.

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

**Hàng đợi lệnh.** Không có. `cmd_ready = 1` chỉ khi lõi rỗi, nên lệnh đến lúc
lõi đang bận sẽ chờ ở phần vỏ. Lý do: lệnh decode kế tiếp cần token mà lệnh
trước vừa chọn, nên hàng đợi không giúp chồng lấp được.

> **Mở:** Ý nghĩa của `cmd_model_addr` phụ thuộc B6: đó là địa chỉ của bảng mô
> tả model, hoặc điểm gốc của một bố trí cố định. Nếu có bảng mô tả thì lõi giữ
> bảng trên chip và chỉ đọc lại khi lệnh yêu cầu (thêm một trường lệnh), không
> đọc lại ở mỗi lệnh.

> **Mở:** Nếu B1 chọn chế độ tự sinh thì lệnh cần thêm số token tối đa và token
> EOS.

### 0.2.3. Cổng token

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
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

> **Đề xuất:** Token vào là luồng thay vì để lõi tự đọc token từ DDR, để token
> không phải đi qua DDR. Phần vỏ có bộ đệm token: CPU ghi token vào và đọc token
> ra qua MMIO; phần vỏ đẩy token từ bộ đệm vào luồng vào theo thứ tự. Lõi không
> định địa chỉ trong bộ đệm này.

### 0.2.4. Cổng bộ nhớ

Lõi có `MEM_PORTS` cổng bộ nhớ, mỗi cổng gồm một kênh đọc và một kênh ghi. Với
`MEM_PORTS = 2`, mỗi tín hiệu dưới đây là một mảng hai phần tử. Lõi chỉ ghi qua
cổng 0.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|
| `MEM_PORTS` | Số cổng bộ nhớ | Theo S1 | 1, 2 |
| `MEM_DW` | Độ rộng một từ dữ liệu, bit | Đề xuất 512 | 128, 256, 512 |
| `MEM_AW` | Độ rộng địa chỉ byte | Theo S6 | ≥ 28 |
| `MEM_LEN_W` | Độ rộng trường độ dài | $\log_2(32768 / \text{MEM\_DW})$ | 6–8 |
| `RD_OUTSTANDING` | Số yêu cầu đọc đang chờ tối đa trên mỗi cổng | Theo S2 | ≥ 1 |
| `WR_OUTSTANDING` | Số yêu cầu ghi đang chờ tối đa | Đề xuất 2 | ≥ 1 |

: Tham số của cổng bộ nhớ. Cận dưới của `MEM_AW` là ước tính: $2^{28}$ byte =
256 MiB chứa được 128,25 MiB trọng số cùng hệ số và vùng ghi.

> **Mở:** Ở 250 MHz, một từ 512 bit mỗi chu kỳ cho 16,0 GB/s. Con số này thấp
> hơn một chút so với 16,3 GB/s, tức 85% của 19,2 GB/s mà một kênh DDR4 được giả
> định duy trì được (ước tính). Nếu số đo S2 vượt 16,0 GB/s thì cổng bộ nhớ thành
> nút cổ chai. Phương án: tăng xung nhịp lõi (S3) hoặc dùng từ 1024 bit.

**Địa chỉ và dữ liệu.**

- Địa chỉ là địa chỉ byte trong không gian mà TinyLLM truy cập (S6).
- Một từ gồm `MEM_DW/8` byte. Byte tại địa chỉ $a + i$ nằm ở bit
  $[8i+7 : 8i]$ của từ có địa chỉ $a$ (little-endian, [contract §12](../numerical_contract_v1.md#12-định-dạng-lưunạp)).
  Ví dụ với `MEM_DW = 512`: trong từ tại địa chỉ `0x40`, byte ở `0x41` là bit
  $[15:8]$.
- Mọi yêu cầu có địa chỉ căn theo `MEM_DW/8` và gồm `len + 1` từ, với `len` là
  trường độ dài.
- Mọi yêu cầu nằm trọn trong một khối 4 KiB căn lề. Lõi tự chia các lượt đọc dài
  thành nhiều yêu cầu. Ví dụ với `MEM_DW = 512`: yêu cầu từ `0x0001_0000` với
  `len = 63` (4096 byte) hợp lệ. Yêu cầu từ `0x0001_0F80` với `len = 1` hợp lệ;
  với `len = 2` thì vượt sang khối `0x0001_1000` và không hợp lệ.

Nhờ các ràng buộc này, mỗi yêu cầu ứng với đúng một burst AXI4 INCR có nhịp đủ
độ rộng. Với `MEM_DW ≥ 128`, một yêu cầu không quá 256 nhịp, là giới hạn của
AXI4. AXI master ngoài lõi chỉ đổi tín hiệu, không cần chia yêu cầu, không cần
bộ đệm dữ liệu và không phải sắp xếp lại thứ tự dữ liệu trả về.

**Kênh đọc.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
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
  chờ, và không làm nghẽn đường bus dùng chung.
- Lõi không có quá `RD_OUTSTANDING` yêu cầu đọc đã phát mà chưa nhận đủ dữ liệu.

**Kênh ghi.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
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
|---|---|
| `00` | Không lỗi |
| `01` | Không dùng; lõi coi như lỗi |
| `10` | Lỗi phía bộ nhớ |
| `11` | Lỗi giải mã địa chỉ |

: Mã phản hồi bộ nhớ.

Khi nhận một mã khác `00`, lõi ngừng phát yêu cầu mới. Lõi vẫn nhận hết dữ liệu
và phản hồi của các yêu cầu đã phát, rồi mới chuyển sang trạng thái lỗi.

### 0.2.5. Cổng trạng thái

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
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
  của trường layer phụ thuộc số layer tối đa theo B5.
- **Bộ đếm hiệu năng.** Lõi cho đọc từng bộ đếm qua một cổng đọc chọn theo chỉ
  số, để phần vỏ tự đặt các bộ đếm vào bản đồ thanh ghi
  ([phần 11](11-quan-sat.md), nơi định nghĩa danh sách bộ đếm).

Lõi có ba trạng thái:

| Trạng thái | `st_busy` | `st_err` | `cmd_ready` | Chuyển sang |
|---|---|---|---|---|
| Rỗi | 0 | 0 | 1 | Bận khi nhận lệnh hợp lệ; lỗi khi nhận lệnh không hợp lệ |
| Bận | 1 | 0 | 0 | Rỗi khi lượt xong; lỗi khi gặp lỗi và đã nhận hết phản hồi đang chờ |
| Lỗi | 0 | 1 | 0 | Rỗi ở chu kỳ sau khi `err_clr = 1` |

: Trạng thái của lõi.

**Lượt xong** khi thỏa cả ba điều kiện: token ra đã được nhận; mọi yêu cầu ghi
đã có phản hồi; không còn yêu cầu đọc nào đang chờ. Ở chu kỳ đó lõi phát
`st_done = 1` và đặt `cache_len` = $L_{prev} + T$.

Ở trạng thái lỗi, mã lỗi, vị trí lỗi và `st_err_addr` giữ nguyên tới khi lỗi
được xóa. Ở trạng thái rỗi và bận, mã lỗi bằng giá trị "không lỗi".

> **Đề xuất:** Các loại lỗi, chốt cùng B7: lệnh không hợp lệ theo mục 0.2.2;
> địa chỉ trong lệnh không căn lề; dữ liệu model trong DDR không hợp lệ; token
> vào ngoài miền từ vựng; lỗi phản hồi đọc; lỗi phản hồi ghi.

> **Đề xuất:** Bộ đếm hiệu năng về 0 khi reset và khi nhận lệnh, để mỗi bộ đếm
> đo đúng một lượt.

Lõi không có cổng để đọc trực tiếp bộ nhớ trên chip. Dữ liệu gỡ lỗi ra ngoài qua
dump.

### 0.2.6. Xung nhịp và reset

| Tên | Hướng | Độ rộng | Ý nghĩa |
|---|---|---|---|
| `clk` | vào | 1 | Xung nhịp lõi, tần số theo S3 |
| `rst_n` | vào | 1 | Reset đồng bộ, tích cực thấp |

: Tín hiệu xung nhịp và reset.

- `rst_n` là reset đồng bộ: lõi lấy mẫu nó ở cạnh lên của `clk`. Phần vỏ bảo đảm
  `rst_n` đã được đồng bộ với `clk`. Lý do: các thanh ghi trong DSP48E2 chỉ có
  reset đồng bộ (kiến thức chung, AMD UG579), nên reset không đồng bộ ngăn công
  cụ đặt thanh ghi pipeline vào trong DSP.
- Sau reset: lõi ở trạng thái rỗi, `cache_len = 0`, không có yêu cầu bộ nhớ
  đang chờ, bộ đếm bằng 0.
- Nội dung URAM và BRAM không được reset. KV cache được coi là rỗng nhờ
  `cache_len = 0`.
- Mọi khối trên đường bộ nhớ giữa lõi và DDR, kể cả AXI master, phải được reset
  cùng lúc với lõi. Nếu không, phản hồi của yêu cầu phát trước reset có thể tới
  lõi sau reset.
- Lõi chỉ có một miền xung nhịp. Hàng mảng không dùng khi decode được tắt bằng
  clock enable của DSP48E2 và flip-flop, không chặn xung nhịp trên mạng xung nhịp.
  Lý do: không cần bộ đệm xung nhịp có cổng chặn và không thêm miền xung nhịp.

## 0.3. Giả định hệ thống cần kiến trúc sư SoC chốt

> **Mở:** Chưa viết. Câu hỏi phải trả lời nằm ở sườn đặc tả, phần 0.

## 0.4. Quyết định ranh giới do TinyLLM chốt

> **Mở:** Chưa viết. Câu hỏi phải trả lời nằm ở sườn đặc tả, phần 0.

## 0.5. Quy ước RTL chung

> **Mở:** Chưa viết. Câu hỏi phải trả lời nằm ở sườn đặc tả, phần 0.
