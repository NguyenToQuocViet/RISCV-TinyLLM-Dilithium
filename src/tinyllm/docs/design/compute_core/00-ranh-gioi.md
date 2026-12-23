---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 0. Ranh giới lõi và các mục chốt trước

## 0.1. Phạm vi lõi

**Lõi tính toán** (gọi tắt là lõi) là khối RTL thực hiện một lượt suy luận
SmolLM2-135M. **Wrapper** `tinyllm_top` bao quanh lõi và nối lõi với CPU và bộ
nhớ của SoC. Wrapper không thuộc đặc tả này.

### 0.1.1. Trong lõi

**DR-00-01** Mỗi **lượt** (một lần chạy của lõi theo một lệnh) bắt đầu bằng embedding
lookup, đi qua 30 decoder layer, rồi tới final RMSNorm, LM head và greedy argmax.
Mỗi layer gồm hai bước theo thứ tự sau.

1. RMSNorm, Q/K/V, RoPE, ghi và đọc KV cache, QK, softmax, PV, O và cộng residual.
2. RMSNorm, gate/up, SiLU, nhân hai nhánh, down và cộng residual.

| Khối | Vai trò |
|----------|----------------------------------|
| Matmul engine OS-G | Mọi phép nhân ma trận: Linear, LM head, QK, PV |
| Khối hậu xử lý | Requant, RMSNorm, RoPE, softmax, SiLU, cộng residual, embedding, argmax |
| Bộ nhớ trên chip | Bộ đệm trọng số, bộ đệm activation, KV cache, hệ số và bảng tra |
| DMA | Sinh yêu cầu đọc/ghi bộ nhớ, giữ chỗ (reserve) trong bộ đệm đích trước khi phát yêu cầu, nhận dữ liệu trả về |
| Bộ điều phối | Nhận lệnh, đọc bảng mô tả model khi lệnh yêu cầu, điều khiển lịch chạy, báo trạng thái và lỗi |

**DR-00-02** KV cache và activation chỉ nằm trên chip. Từ DDR, lõi chỉ đọc trọng số, hệ số,
bảng tra và bảng mô tả model. Dữ liệu duy nhất lõi ghi ra DDR là logits của
token cuối, và lõi chỉ ghi khi lệnh yêu cầu.

### 0.1.2. Ngoài lõi

Wrapper giao tiếp với CPU qua lệnh tùy biến (CI) hoặc MMIO. CPU ghi token
vào bộ đệm và đọc kết quả qua wrapper. Firmware, tokenizer, detokenizer,
công cụ đóng gói và đường nạp dữ liệu vào DDR đều nằm ngoài lõi.

### 0.1.3. Truy cập bộ nhớ

Lõi chỉ phát các yêu cầu đọc/ghi trừu tượng, gồm địa chỉ byte và độ dài, không
gắn với giao thức bus. AXI master ở ngoài lõi đổi các yêu cầu này thành giao
dịch AXI4.

### 0.1.4. Các trường hợp ở biên

| Việc | Trong lõi | Ngoài lõi | Giao diện |
|-------|--------------|----------------|--------|
| Lệnh | Nhận lệnh, kiểm tra tính hợp lệ, giữ trạng thái và mã lỗi | Khối giao tiếp với CPU chuyển yêu cầu của CPU thành lệnh | Cổng lệnh, cổng trạng thái |
| Token vào và ra | Nhận token vào, xuất token được chọn | Bộ đệm token cho CPU | Cổng token |
| Báo xong | Tín hiệu bận/xong | Ngắt, hoặc thanh ghi để CPU polling | Cổng trạng thái |
| Đọc/ghi DDR | Giữ chỗ, giới hạn số yêu cầu đang chờ, nhận dữ liệu | AXI master, ghép cổng lõi với độ rộng phía MIG, CDC, interconnect, MIG và bộ chọn giữa lõi, bộ nạp và CPU | Cổng bộ nhớ |
| Lỗi phản hồi bộ nhớ | Dừng và giữ mã lỗi | Đổi `RRESP`, `BRESP` của AXI sang mã lỗi của cổng bộ nhớ | Cổng bộ nhớ |
| Dữ liệu trong DDR | Định nghĩa định dạng, đọc và kiểm tra bảng mô tả model | Đóng gói, nạp dữ liệu, kể cả hệ số và bảng tra | [Bố trí trong DDR](03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) |
| Vòng sinh token | Một lệnh chạy một lượt, từ embedding tới argmax | Firmware lặp lệnh và đưa token vừa chọn vào lệnh kế tiếp | Cổng lệnh, cổng token |
| Chọn token | Greedy argmax | Cách lấy mẫu khác, chạy trên logits do lõi xuất | Cổng bộ nhớ (ghi logits) |
| Logits, bộ đếm | Ghi logits qua cổng bộ nhớ, giữ bộ đếm | Thanh ghi để CPU đọc bộ đếm | Cổng bộ nhớ, cổng trạng thái |
| Reset | Nhận reset đã đồng bộ với xung nhịp lõi | Bộ đồng bộ reset | Tín hiệu reset |
| Xung nhịp | Dùng một miền xung nhịp; tắt các hàng của mảng mà phép đang chạy không dùng | Tạo xung nhịp; chứa mọi phần tử trên mạng xung nhịp | Tín hiệu xung nhịp |

: Các việc ở ranh giới lõi.

**DR-00-03** Lõi nạp mọi hệ số và bảng tra, kể cả bảng RoPE, từ DDR theo bảng mô tả model,
nên nội dung của chúng không cố định lúc tổng hợp. DMA đọc các dữ liệu này qua
cổng bộ nhớ giống như đọc trọng số, nhưng ghi chúng vào bộ đệm hệ số hoặc vào bộ
nhớ của khối dùng bảng, thay vì vào bộ đệm trọng số.

## 0.2. Giao diện của lõi

**DR-00-04** Lõi có bốn cổng (lệnh, token, bộ nhớ, trạng thái) cùng hai tín hiệu `clk` và
`rst_n`. Trong các bảng dưới đây, S1–S6 là các giả định hệ thống ở mục 0.3, còn
B0–B6 là các quyết định của TinyLLM ở mục 0.4.

### 0.2.1. Quy tắc chung

- **DR-00-05** Mọi tín hiệu của lõi thuộc miền xung nhịp `clk` và được lấy mẫu ở cạnh lên.
  Trong toàn bộ đặc tả, khi nói về thời gian, "cạnh" là cạnh lên của `clk`.
- **DR-00-06** Các luồng dữ liệu dùng **handshake valid/ready**. Một lần chuyển xảy ra ở
  cạnh lên mà tại đó `rst_n=1`, `valid=1` và `ready=1`.
  - **DR-00-07** Bên phát đặt `valid` bằng 1 khi có dữ liệu, không chờ `ready`. Sau đó bên
    phát giữ nguyên `valid`, dữ liệu và các tín hiệu đi kèm cho tới khi lần
    chuyển xảy ra. Ngoại lệ duy nhất là khi hủy token vào, theo mục 0.2.3.
  - Bên nhận được phép tạo `ready` từ `valid`.
  - Reset đồng bộ hủy mọi giao dịch đang dở.
- **DR-00-08** **Tính đúng không phụ thuộc thời gian.** Với cùng lệnh, token, model và phần
  KV đã có từ trước, nếu bộ nhớ không báo lỗi thì các khoảng dừng trên cổng chỉ
  làm thay đổi thời gian chạy, không làm thay đổi kết quả. Nếu có nhiều lỗi độc
  lập, lõi giữ lỗi được phát hiện đầu tiên.
- **DR-00-09** Lõi không giới hạn thời gian chờ (timeout). Nếu bộ nhớ không trả lời, lõi ở
  trạng thái bận cho tới khi được reset.

### 0.2.2. Cổng lệnh

**DR-00-10** Mỗi lần handshake trên cổng lệnh yêu cầu một lượt cho $T$ token liên tiếp.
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

: Tín hiệu cổng lệnh. `MEM_AW`, `MEM_DW` là tham số của cổng bộ nhớ.

Khi `cmd_load_desc = 1`, lõi đọc và kiểm tra
[bảng mô tả model](03-du-lieu-bo-nho.md#312-bảng-mô-tả-model), rồi giữ bảng
trên chip cho các lệnh sau. Thanh ghi `cache_len` (unsigned 10 bit) đếm số
vị trí hợp lệ liên tiếp từ đầu KV cache.

**DR-00-11** **Kiểm tra khi nhận lệnh.** Mỗi vùng địa chỉ mà lệnh dùng phải bắt đầu ở địa chỉ
căn theo `MEM_DW/8` và nằm trọn trong không gian $2^{\texttt{MEM\_AW}}$ byte.
Ngoài ra, lệnh phải thỏa cả bốn điều kiện sau.

1. **DR-00-12** $T \ge 1$.
2. **DR-00-13** $L_{prev} + T \le 512$, độ dài context lớn nhất (numerical contract).
3. **DR-00-14** $L_{prev} \le$ `cache_len`, để lượt không đọc vị trí KV chưa được ghi.
4. **DR-00-15** Nếu `cmd_load_desc = 0` thì lõi đang giữ một bảng mô tả hợp lệ. Nếu
   `cmd_load_desc = 1` thì $L_{prev} = 0$.

Ví dụ, khi đang giữ bảng hợp lệ, `cmd_load_desc = 0` và `cache_len = 20`,
lõi nhận $(L_{prev},T) = (20,1)$ hoặc $(0,7)$ nhưng từ chối $(21,1)$.

**Cập nhật KV và độ dài cache.**

- Với lệnh bị từ chối, xem trạng thái và KV ở [mục 8.3.1](08-bo-dieu-phoi.md#831-nhận-lệnh).
- **DR-00-17** Khi nhận một lệnh hợp lệ, lõi đặt `cache_len` = $L_{prev}$. Trong lượt đó,
  lõi chỉ ghi KV tại các vị trí từ $L_{prev}$ tới $L_{prev} + T - 1$.
- **DR-00-18** Khi lượt xong không lỗi, lõi đặt `cache_len` = $L_{prev} + T$.
- **DR-00-19** Khi lượt dừng vì lỗi, `cache_len` vẫn bằng $L_{prev}$. KV của các vị trí nhỏ
  hơn $L_{prev}$ vẫn dùng được.
- **DR-00-20** Nếu bảng mô tả vừa đọc không hợp lệ thì lõi không còn giữ bảng hợp lệ nào.

**DR-00-21** Lõi không có hàng đợi lệnh. Lệnh đến khi lõi bận phải chờ ở wrapper.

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

- **DR-00-22** Trong một lượt không lỗi, lõi nhận đúng $T$ token vào, theo thứ tự vị trí. Lõi
  được phép giữ `tok_in_ready = 0` trong khoảng thời gian bất kỳ.
- Để lượt kết thúc, bên ngoài phải cấp đủ $T$ token và nhận token ra. Nếu bên
  ngoài cấp thiếu token hoặc không bao giờ đặt `tok_out_ready` bằng 1, lõi có
  thể chờ mãi.
- **DR-00-23** Token ID từ $n_V$ trở lên gây lỗi.
- **DR-00-24** **Hủy token khi có lỗi.** Mọi handshake xảy ra đúng ở cạnh phát hiện lỗi vẫn
  thuộc lượt đang chạy. Từ chu kỳ sau, lõi đặt `tok_in_ready` về 0. Khi thấy
  `st_err=1`, bên phát hủy mọi token còn lại của lượt, kể cả token đang giữ
  `valid` mà chưa được chuyển. Bên phát phải hủy ngay tại cạnh đầu tiên thấy
  lỗi, kể cả khi `err_clr=1` ở cùng cạnh đó, và không được chuyển token của lượt
  cũ sang lệnh mới. Quy tắc hủy này chỉ áp dụng cho cổng token, không áp dụng
  cho cổng bộ nhớ.
- **DR-00-25** Mỗi lượt kết thúc không lỗi xuất đúng một token ra, là kết quả argmax tại vị
  trí $L_{prev} + T - 1$.

**DR-00-26** Token vào đi thẳng qua cổng token, không qua DDR. Lõi không truy cập theo địa
chỉ vào bộ đệm token của wrapper.

### 0.2.4. Cổng bộ nhớ

Lõi có một cổng bộ nhớ, gồm một kênh đọc và một kênh ghi.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|-----------|--------------------|-------|---------|
| `MEM_DW` | Độ rộng một word dữ liệu, bit | 512 (S3) | 128, 256, 512 |
| `MEM_AW` | Độ rộng địa chỉ byte | 31 (S6) | $\ge$ 28 |
| `MEM_LEN_W` | Độ rộng trường độ dài, bằng $\log_2$ của 32768 / `MEM_DW` | 6 | 6–8 |
| `RD_OUTSTANDING` | Số yêu cầu đọc đang chờ tối đa trên mỗi cổng | 8 (S2) | $\ge$ 1 |
| `WR_OUTSTANDING` | Số yêu cầu ghi đang chờ tối đa | 2 | $\ge$ 1 |

: **DR-00-27** Tham số của cổng bộ nhớ. Cận dưới của `MEM_AW` là ước tính: $2^{28}$ byte =
256 MiB chứa đủ 167.550.976 byte khi xếp liền các vùng, gồm 128,25 MiB trọng
số, 30 MiB bản embedding, 1.548.288 byte hệ số theo layer và LM head, 16.384
byte bảng mô tả và khối toàn cục, 49.152 byte logits.

**Địa chỉ và dữ liệu.**

- **DR-00-28** Địa chỉ là địa chỉ byte trong không gian mà TinyLLM truy cập (S6).
- Một word gồm `MEM_DW/8` byte. Byte tại địa chỉ $a + i$ nằm ở bit
  $[8i+7 : 8i]$ của word có địa chỉ $a$ (little-endian).
  Ví dụ với `MEM_DW = 512`: trong word tại địa chỉ `0x40`, byte ở `0x41` là bit
  $[15:8]$.
- Mọi yêu cầu có địa chỉ căn theo `MEM_DW/8` và gồm `len + 1` word, với `len` là
  giá trị của trường độ dài.
- **DR-00-29** Mọi yêu cầu nằm trọn trong một khối 4 KiB căn lề. Lõi tự chia một lần đọc dài
  thành nhiều yêu cầu. Ví dụ với `MEM_DW = 512`: yêu cầu từ `0x0001_0000` với
  `len = 63` (4096 byte) hợp lệ. Yêu cầu từ `0x0001_0F80` với `len = 1` hợp lệ;
  với `len = 2` thì vượt sang khối `0x0001_1000` và không hợp lệ.

**Yêu cầu đối với AXI master.** Wrapper nối cổng bộ nhớ với bus AXI4 và phải
bảo đảm các quy tắc sau.

- **Chuyển đổi yêu cầu.** Mỗi yêu cầu của lõi trở thành đúng một burst AXI4
  loại INCR. Mỗi beat của burst mang trọn một word `MEM_DW` bit. Burst dài nhất
  có 256 beat, khi đọc hoặc ghi 4 KiB với `MEM_DW = 128`.
- **Chỉ trả lời yêu cầu đã nhận.** AXI master chỉ trả dữ liệu đọc hoặc phản hồi
  ghi cho yêu cầu mà nó đã nhận qua handshake. Mỗi word dữ liệu chỉ được trả một
  lần.
- **Thời điểm sớm nhất khi đọc.** Nếu yêu cầu đọc được nhận ở cạnh $n$, word dữ
  liệu đầu tiên được chuyển sớm nhất ở cạnh $n+1$.
- **Thời điểm sớm nhất khi ghi.** Địa chỉ và dữ liệu của một yêu cầu ghi có thể
  được nhận theo thứ tự bất kỳ. Gọi $n$ là cạnh mà AXI master đã nhận đủ cả địa
  chỉ lẫn word dữ liệu cuối. Phản hồi ghi được chuyển sớm nhất ở cạnh $n+1$.
- **Hoàn tất mọi giao dịch.** AXI master phải nhận hết yêu cầu và dữ liệu ghi mà
  lõi đã phát, rồi trả đủ dữ liệu đọc và phản hồi ghi. Quy tắc này vẫn áp dụng
  sau khi có lỗi. Nếu còn thiếu một giao dịch, lõi tiếp tục chờ và không kết
  thúc lượt, cũng không kết thúc bước hoàn tất giao dịch sau lỗi.

**Kênh đọc.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `mem_rd_req_valid` | ra | 1 | Có yêu cầu đọc |
| `mem_rd_req_ready` | vào | 1 | Bên ngoài nhận yêu cầu |
| `mem_rd_req_addr` | ra | `MEM_AW` | Địa chỉ byte của word đầu |
| `mem_rd_req_len` | ra | `MEM_LEN_W` | Số word trừ 1 |
| `mem_rd_valid` | vào | 1 | Có một word dữ liệu trả về |
| `mem_rd_ready` | ra | 1 | Lõi nhận word dữ liệu |
| `mem_rd_data` | vào | `MEM_DW` | Word dữ liệu |
| `mem_rd_last` | vào | 1 | Word cuối của yêu cầu |
| `mem_rd_err` | vào | 2 | Mã phản hồi của word này |

: Tín hiệu kênh đọc.

- Dữ liệu trả về theo đúng thứ tự yêu cầu. Mỗi yêu cầu trả về đúng `len + 1` word;
  `mem_rd_last = 1` ở word cuối.
- **DR-00-30** Lõi chỉ phát một yêu cầu đọc khi đã giữ chỗ trong bộ nhớ trên chip cho toàn
  bộ dữ liệu của yêu cầu đó. Nhờ vậy lõi luôn giữ `mem_rd_ready = 1` khi còn yêu
  cầu đọc đang chờ, và không làm nghẽn đường bộ nhớ.
- **DR-00-31** Lõi không có quá `RD_OUTSTANDING` yêu cầu đọc đã phát mà chưa nhận đủ dữ liệu.

**Kênh ghi.**

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `mem_wr_req_valid` | ra | 1 | Có yêu cầu ghi |
| `mem_wr_req_ready` | vào | 1 | Bên ngoài nhận yêu cầu |
| `mem_wr_req_addr` | ra | `MEM_AW` | Địa chỉ byte của word đầu |
| `mem_wr_req_len` | ra | `MEM_LEN_W` | Số word trừ 1 |
| `mem_wr_valid` | ra | 1 | Có một word dữ liệu ghi |
| `mem_wr_ready` | vào | 1 | Bên ngoài nhận word dữ liệu |
| `mem_wr_data` | ra | `MEM_DW` | Word dữ liệu |
| `mem_wr_last` | ra | 1 | Word cuối của yêu cầu |
| `mem_wr_resp_valid` | vào | 1 | Có phản hồi ghi |
| `mem_wr_resp_ready` | ra | 1 | Lõi nhận phản hồi; lõi giữ bằng 1 |
| `mem_wr_resp_err` | vào | 2 | Mã phản hồi của yêu cầu |

: Tín hiệu kênh ghi.

- **DR-00-32** Lõi gửi dữ liệu ghi theo thứ tự yêu cầu, mỗi yêu cầu đúng `len + 1` word. Việc
  lõi phát `mem_wr_req_valid` không phụ thuộc vào `mem_wr_ready`, và việc lõi
  phát `mem_wr_valid` không phụ thuộc vào `mem_wr_req_ready`.
- Mỗi yêu cầu ghi nhận đúng một phản hồi, theo thứ tự yêu cầu. **DR-00-33** Một yêu cầu ghi
  chỉ được coi là xong khi lõi đã nhận phản hồi của nó.
- **DR-00-34** Lõi luôn ghi trọn word, nên cổng không có mask byte. Khi lệnh bật ghi logits
  và lượt thành công, lõi ghi đúng 49.152 byte, không thêm byte đệm. Nếu đoạn
  ghi được chia thành nhiều yêu cầu, lõi đặt `mem_wr_last = 1` ở word cuối của
  từng yêu cầu.

**DR-00-35** **Mã phản hồi** (`mem_rd_err`, `mem_wr_resp_err`). Mã dùng cùng cách mã hóa với
`RRESP` và `BRESP` của AXI4, nên AXI master chuyển thẳng được.

| Mã | Ý nghĩa |
|----|--------------------|
| `00` | Không lỗi |
| `01` | Không dùng; lõi coi như lỗi |
| `10` | Lỗi phía bộ nhớ |
| `11` | Lỗi giải mã địa chỉ |

: Mã phản hồi bộ nhớ.

**DR-00-36** Khi nhận một mã khác `00`, lõi ngừng chọn yêu cầu mới từ chu kỳ sau; yêu cầu
được chọn ngay tại cạnh nhận mã lỗi vẫn được phát và hoàn tất. Lõi vẫn nhận hết
dữ liệu và phản hồi của các yêu cầu đã phát, rồi mới chuyển sang trạng thái lỗi.
Bước này gọi là **bước hoàn tất giao dịch**.

### 0.2.5. Cổng trạng thái

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `st_busy` | ra | 1 | Mức: lõi đang chạy một lượt |
| `st_done` | ra | 1 | Xung một chu kỳ: lượt vừa xong không lỗi |
| `st_err` | ra | 1 | Mức: lõi ở trạng thái lỗi |
| `st_err_code` | ra | 3 | Mã lỗi |
| `st_err_layer` | ra | 5 | Layer xảy ra lỗi |
| `st_err_op` | ra | 4 | Bước đang thực hiện khi phát hiện lỗi |
| `st_err_addr` | ra | `MEM_AW` | Địa chỉ của yêu cầu bộ nhớ bị lỗi |
| `st_cache_len` | ra | 10 | Giá trị `cache_len` |
| `err_clr` | vào | 1 | Xung: xóa lỗi |

: Tín hiệu trạng thái và lỗi. Các trường `st_err_*` là unsigned.

Wrapper đọc từng bộ đếm hiệu năng theo chỉ số để ánh xạ vào thanh ghi cho CPU.

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `perf_req` | vào | 1 | Yêu cầu đọc một bộ đếm |
| `perf_index` | vào | 9 | Chỉ số bộ đếm |
| `perf_valid` | ra | 1 | Có kết quả đọc |
| `perf_data` | ra | 32 | Giá trị bộ đếm |
| `perf_overflow` | ra | 1 | Cờ tràn chung của các bộ đếm |

: Tín hiệu đọc bộ đếm, thuộc cổng trạng thái.

**DR-00-37** **Lỗi (B6)** gồm lệnh không hợp lệ, địa chỉ trong lệnh không căn lề hoặc khiến
vùng dữ liệu vượt quá không gian địa chỉ, bảng mô tả model không hợp lệ, token
ngoài từ vựng, lỗi phản hồi đọc và lỗi phản hồi ghi.

| Trạng thái | `st_busy` | `st_err` | `cmd_ready` | Chuyển sang |
|------|------|------|-------|--------------------|
| Rỗi | 0 | 0 | 1 | Bận khi nhận lệnh hợp lệ; lỗi khi nhận lệnh không hợp lệ |
| Bận | 1 | 0 | 0 | Rỗi khi lượt xong; lỗi khi đã gặp lỗi và đã nhận hết phản hồi đang chờ |
| Lỗi | 0 | 1 | 0 | Rỗi ở chu kỳ sau khi `err_clr = 1` |

: Trạng thái của lõi.

**DR-00-38** **Lượt xong** tại cạnh mà bên ngoài nhận token ra. Lõi chỉ đưa token ra khi đã
có kết quả argmax và DMA đã hoàn tất mọi giao dịch của lượt mà không gặp lỗi.

Giới hạn quan sát qua cổng lõi theo [mục 10.1](10-quan-sat.md#101-giới-hạn-quan-sát-qua-cổng-lõi).

### 0.2.6. Xung nhịp và reset

| Tên | Hướng | Độ rộng | Ý nghĩa |
|----------|-----|-------|----------------------|
| `clk` | vào | 1 | Xung nhịp lõi, tần số theo S3 |
| `rst_n` | vào | 1 | Reset đồng bộ, active-low |

: Tín hiệu xung nhịp và reset.

- Wrapper đồng bộ `rst_n` với `clk`. Mọi khối trên đường từ lõi đến DDR, kể cả
  AXI master, phải được reset cùng lúc với lõi.
- **DR-00-40** Sau reset, lõi ở trạng thái rỗi, `cache_len = 0`, chưa có bảng mô tả model,
  không còn yêu cầu bộ nhớ đang chờ và các bộ đếm bằng 0. **DR-00-41** KV cache rỗng về mặt
  logic; reset không xóa nội dung URAM và BRAM.
- **DR-00-42** Lõi tắt các hàng không dùng của mảng bằng clock enable của DSP48E2 và
  flip-flop, không chặn xung nhịp trên mạng phân phối xung nhịp (clock gating).

## 0.3. Giả định hệ thống

Đặc tả này chỉ quyết định thiết kế nội bộ của TinyLLM. Thiết kế lõi dựa trên các
giả định S1–S6 dưới đây về SoC và board VCU118; kiến trúc sư SoC đã duyệt các
giả định này. Đại lượng chưa đo được ghi thành khoảng. Mọi lựa chọn phần cứng ở
các phần sau phải đúng với mọi giá trị trong khoảng đó; giá trị thực trên board
chỉ ảnh hưởng tới hiệu năng ở B0.

| # | Giả định | Giá trị | Hệ quả cho lõi |
|---|----------|-----------------------|------------|
| S1 | Kênh DDR4 cho TinyLLM | Một kênh DDR4-2400, 64 bit dữ liệu, đỉnh 19,2 GB/s. TinyLLM dùng riêng kênh này khi lõi bận. Khi lõi rỗi, wrapper cho bộ nạp trọng số và CPU truy cập kênh này | Một cổng bộ nhớ |
| S2 | Băng thông duy trì và độ trễ đọc | Băng thông 70–90% của đỉnh, tức 13,4–17,3 GB/s; danh định 85%. Độ trễ đọc 100 ns – 1 µs, kể cả lúc DRAM refresh | `RD_OUTSTANDING` = 8; bộ đệm trọng số 192 KiB |
| S3 | Xung nhịp lõi | `ui_clk` của MIG trên kênh S1: 300 MHz. Khoảng hợp lệ 250–300 MHz | `MEM_DW` = 512; đường dữ liệu bộ nhớ không cần CDC |
| S4 | Ngân sách tài nguyên | Khoảng một SLR của XCVU9P: $\approx$ 2.280 DSP, $\approx$ 320 khối URAM (11,25 MiB), $\approx$ 720 khối BRAM36 | Mảng MAC 576 DSP; không giữ LM head trên chip |
| S5 | Chỗ đặt code, dữ liệu của CPU và bảng tokenizer | Kênh DDR4 còn lại, kèm cache BRAM của CPU | CPU không tranh băng thông kênh S1 khi lõi bận |
| S6 | Không gian địa chỉ của TinyLLM | Toàn bộ kênh S1, bắt đầu từ địa chỉ 0; 2 GiB khi MIG dùng 64 bit dữ liệu | `MEM_AW` = 31 |

: Giả định hệ thống.

**S2.** Băng thông được đo trên một luồng đọc dài. Độ trễ được đo từ cạnh yêu cầu
được nhận tới cạnh nhận word dữ liệu đầu tiên; thời gian chờ để yêu cầu được nhận
phải báo riêng. Với cận trên của S2, lượng dữ liệu đang chờ trả về phải đạt ít
nhất $17{,}3$ GB/s × 1 µs $\approx$ 17 KB (5 yêu cầu 4 KiB).

Mô hình bộ nhớ dùng để mô phỏng S2 phải giới hạn tốc độ nhận yêu cầu, sao cho
thời gian yêu cầu nằm trong hàng đợi không đẩy độ trễ ra ngoài khoảng của S2. Ví dụ, nếu
tám burst 64 beat được nhận ở các cạnh $0,2,\ldots,14$ và word đầu của burst 1 về
ở cạnh 30, thì word đầu của burst 8 về sớm nhất ở cạnh 478. Độ trễ của burst 8 là
$478-14=464$ chu kỳ, vượt 300 chu kỳ. Ca kiểm thử gây đầy hàng đợi như vậy phải
tách khỏi ca đo theo S2, nhưng lõi vẫn phải cho kết quả đúng khi độ trễ vượt
khoảng S2.

Với 8 yêu cầu đang chờ, dung lượng 192 KiB của bộ đệm trọng số được kiểm tra
theo số slot đã giữ chỗ và nhịp trả dữ liệu ở
[mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ).

**S3.** Ở 300 MHz, wrapper chỉ cần CDC trên đường lệnh, token và trạng thái sang
CPU. Khi hiện thực trên board, phải kiểm tra điện áp VCCINT và timing. Nếu
timing chưa đạt, trước hết chỉnh pipeline và vị trí đặt khối. Nếu vẫn không đạt,
cho lõi dùng xung nhịp riêng 250 MHz, thêm CDC trên đường bộ nhớ ở wrapper và
giữ `MEM_DW = 512`.

**S4 và S6.** Ngân sách tài nguyên được ước tính theo một trong ba SLR của
XCVU9P (AMD DS890). Sau khi cấp 576 DSP cho mảng MAC, còn khoảng 1.700 DSP cho
khối hậu xử lý.

Kênh DDR4 và SLR cụ thể được chọn khi đặt thiết kế lên board; dung lượng 2 GiB
được xác nhận khi tạo MIG. Lõi dùng phần đầu của kênh cho trọng số, hệ số, bảng
mô tả model và vùng ghi logits.

## 0.4. Quyết định ranh giới do TinyLLM chốt

| # | Quyết định | Giá trị |
|--|----------|------------------------------|
| B0 | Mục tiêu hiệu năng | **DR-00-43** Decode 7,9–10,2 ms/token ở 300 MHz với một kênh DDR4. Prefill đo với $T = 512$ trong cùng điều kiện |
| B1 | Phạm vi của một lệnh | Mỗi lệnh chạy một lượt, firmware lặp lệnh. Lõi không tự sinh nhiều token |
| B2 | Lệnh và KV | Giữ KV giữa các lệnh. Mỗi lượt xử lý cả $T$ token |
| B3 | Chọn token | Greedy argmax; khi nhiều token có cùng logit lớn nhất thì chọn ID nhỏ nhất |
| B4 | Dữ liệu xuất ngoài token | Logits của token cuối và bộ đếm hiệu năng. Không xuất tensor trung gian |
| B5 | Bảng mô tả model | **DR-00-44** Lệnh chỉ cấp địa chỉ bảng trong DDR. Lõi chỉ đọc lại khi lệnh yêu cầu |
| B6 | Báo lỗi và dừng | Với mọi lỗi, lõi ngừng phát yêu cầu mới, nhận hết phản hồi đang chờ rồi giữ mã lỗi tới khi lỗi được xóa |

: Quyết định ranh giới.

**B0.** Mốc đối chiếu của decode là một lượt dùng lại model và hệ số layer 0 đã
prefetch, tắt ghi logits, với nguồn token vào và đích nhận token ra luôn sẵn
sàng. Mỗi
lượt như vậy đọc
[136.028.800 byte](03-du-lieu-bo-nho.md#35-các-đường-truyền-dữ-liệu). Thời gian cả
lượt được đo bằng bộ đếm `busy`. Các trường hợp phải nạp lại model, có ghi
logits và prefill 512 token được báo riêng. B0 chưa đặt ngưỡng thời gian cho
prefill.

**DR-00-45** **B2.** Causal mask được dịch đi $L_{prev}$ vị trí. **DR-00-46** Lõi giữ activation của cả
$T$ token trên chip và **DR-00-47** đọc mỗi trọng số Linear từ DDR đúng một lần trong lượt.
Bộ đệm activation chứa được mọi $T\le512$, nên lõi không chia lượt thành nhiều
phần nhỏ hơn.

## 0.5. Quy ước RTL chung

- **DR-00-48** **Ngôn ngữ và công cụ:** SystemVerilog. Tổng hợp và PnR bằng Vivado;
  mô phỏng bằng Verilator. Phiên bản công cụ chốt khi bắt đầu viết RTL.
- **DR-00-49** **Giao tiếp giữa các khối:** luồng mà bên nhận có thể chưa nhận ngay dùng
  handshake valid/ready. Đường bên trong lõi có độ trễ cố định và đã bảo đảm
  trước là bên nhận có chỗ thì chỉ dùng bit valid, không có `ready`. Bên nhận xung báo
  hoàn tất phải nhận xung ngay trong chu kỳ xung xuất hiện.
- **DR-00-50** **Thứ tự byte:** little-endian. Trong một word rộng, phần tử có chỉ số nhỏ nằm ở
  bit thấp: phần tử thứ $i$ rộng $w$ bit nằm ở bit $[w(i+1)-1 : wi]$.
- **Đặt tên và package tham số:** chốt khi bắt đầu viết RTL.
