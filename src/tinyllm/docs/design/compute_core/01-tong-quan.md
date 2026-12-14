---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 1. Tổng quan kiến trúc lõi

## 1.1. Sơ đồ khối

![Sơ đồ khối của lõi. Khối xanh lục là các nhóm bộ nhớ thuộc khối bộ nhớ trên chip. Nét liền là đường dữ liệu; nét đứt là đường điều khiển (cấu hình, bắt đầu, báo xong, báo lỗi). Hình chỉ vẽ các đường chính; danh sách đầy đủ ở mục 1.2.](figures/build/so_do_khoi_loi.svg)

Matmul engine nhận hai toán hạng và xả các tổng đã tính xong sang khối hậu
xử lý. [Bộ nhớ trên chip](03-du-lieu-bo-nho.md#32-bộ-nhớ-trên-chip) gồm bộ đệm nạp trước,
bộ đệm activation, KV cache và nhóm hệ số, bảng tra.

| Phép | Toán hạng activation | Toán hạng trọng số |
|---|---|---|
| Linear, LM head | Đầu vào của phép | W từ bộ đệm nạp trước |
| QK | Q | K từ KV cache |
| PV | Giá trị mũ $E$ của softmax | V từ KV cache |

: Nguồn toán hạng. Toán hạng của PV là giá trị mũ $E$ 8 bit theo numerical contract ([mục 4.5.1](04-matmul-os-g.md#451-nguồn-theo-phép)).

## 1.2. Các đường dữ liệu và điều khiển

### 1.2.1. Quy tắc chung

- DMA là khối duy nhất phát yêu cầu trên cổng bộ nhớ.
- Dữ liệu đọc từ DDR đi vào bộ nhớ trên chip, trừ bảng mô tả model đi vào bộ
  điều phối.
- Dữ liệu ghi ra DDR được DMA lấy từ bộ nhớ trên chip.
- Mọi kết quả của matmul engine đi qua khối hậu xử lý trước khi được lưu hoặc
  dùng tiếp.

### 1.2.2. Đường dữ liệu

| Đường | Đi qua | Ghi chú |
|-------|----------------|-----------------|
| Trọng số | Cổng bộ nhớ → DMA → bộ đệm nạp trước → matmul engine | W của Linear và LM head |
| Hàng embedding | Cổng bộ nhớ → DMA → bộ nhớ trên chip → khối hậu xử lý → bộ đệm activation | Hàng của token vào, trong bộ mã W dùng chung với LM head |
| Activation | Bộ đệm activation → matmul engine | Đầu vào Linear và LM head, Q |
| Giá trị mũ $E$ | Khối hậu xử lý → matmul engine | Toán hạng của PV, tạo từ điểm QK ([mục 6.10](06-hau-xu-ly.md#610-softmax)) |
| Kết quả | Matmul engine → khối hậu xử lý → bộ đệm activation | Kết quả của Linear, QK, PV và LM head. K và V của token mới đi theo đường K, V |
| Residual | Bộ đệm activation → khối hậu xử lý → bộ đệm activation | Khối hậu xử lý cộng residual với đầu ra O hoặc down rồi ghi lại |
| RMSNorm | Bộ đệm activation → khối hậu xử lý → bộ đệm activation | Khối RMSNorm đọc vùng residual và ghi đầu vào của Q, K, V, gate, up và LM head |
| K, V | Khối hậu xử lý → KV cache → matmul engine | K và V của token mới, 8 bit (numerical contract); K đã qua RoPE |
| Hệ số và bảng tra | Cổng bộ nhớ → DMA → nhóm hệ số và bảng tra → khối dùng hệ số | Hệ số nhân–dịch, RoPE, softmax, RMSNorm, SiLU |
| Bảng mô tả model | Cổng bộ nhớ → DMA → bộ điều phối | Đọc khi lệnh có `cmd_load_desc = 1` ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)) |
| Token vào | Cổng token → bộ điều phối → DMA | Bộ điều phối kiểm tra ID; DMA đọc hàng embedding của token |
| Token ra | Khối hậu xử lý → cổng token | Kết quả argmax của vị trí cuối của lượt |
| Logits | Khối hậu xử lý (bộ đệm logits) → DMA → cổng bộ nhớ | Chỉ ghi khi lệnh có `cmd_logits_en = 1`. Khối argmax gom logits theo từng vòng LM head ([mục 6.15.2](06-hau-xu-ly.md#6152-ghi-logits)) |

: Các đường dữ liệu chính.

### 1.2.3. Đường điều khiển

- Bộ điều phối nhận lệnh từ cổng lệnh và đưa trạng thái, mã lỗi ra cổng trạng
  thái.
- Bộ điều phối gửi cấu hình và lệnh bắt đầu cho DMA, matmul engine và khối hậu
  xử lý. Các khối này báo xong và báo lỗi về bộ điều phối; DMA báo cả lỗi phản
  hồi bộ nhớ.

## 1.3. Tham số toàn cục

### 1.3.1. Tham số lúc tổng hợp

| Tên | Ký hiệu | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|-----------------------|----------|------------------------|--------------|------------------------|
| `ARR_ROWS` | $M$ | Số hàng của mảng nhân–cộng trong matmul engine | 9 | $G \cdot R$ ([mục 4.1](04-matmul-os-g.md#41-kích-thước-và-tham-số)) |
| `ARR_COLS` | $N$ | Số cột của mảng nhân–cộng | 64 | $d_h$ |
| `ARR_GROUPS` | $G$ | Số nhóm hàng của mảng nhận luồng trọng số riêng khi decode | 3 | $n_{kv}$ |
| `ARR_GROUP_ROWS` | $R$ | Số hàng mỗi nhóm | 3 | $n_h / n_{kv}$ |
| `L_MAX` | $L_{max}$ | Số vị trí của KV cache; giới hạn của $L_{prev} + T$ | 512 | 512 |
| `PREFETCH_BYTES` | — | Dung lượng bộ đệm nạp trước, byte | 196.608 (192 KiB) | 196.608; cận ở [mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ) |
| `DMA_STAGE_WORDS` | — | Số từ 512 bit của bộ đệm chuyển độ rộng trong DMA | 64 | $\ge 64$, độ dài yêu cầu lớn nhất ([mục 5.6](05-dma.md#56-bộ-đệm-chuyển-độ-rộng)) |

: Tham số lúc tổng hợp.

### 1.3.2. Tham số model

Lõi đọc các tham số model từ bảng mô tả model lúc chạy. Giá trị cho SmolLM2-135M
lấy theo cấu hình gốc của model.

| Tên | Ký hiệu | Ý nghĩa | SmolLM2-135M |
|---|---|---|---|
| `N_LAYER` | $n_L$ | Số decoder layer | 30 |
| `D_MODEL` | $d$ | Số phần tử của vector residual (hidden size) | 576 |
| `D_FF` | $d_{ff}$ | Số đầu ra của gate và của up; số đầu vào của down | 1.536 |
| `N_HEAD` | $n_h$ | Số query head | 9 |
| `N_KV_HEAD` | $n_{kv}$ | Số KV head | 3 |
| `D_HEAD` | $d_h$ | Số chiều của mỗi head | 64 |
| `VOCAB` | $n_V$ | Kích thước từ vựng; số hàng của bộ mã W dùng chung cho embedding và LM head | 49.152 |

: Tham số model.

Đại lượng suy ra:

- Số query head dùng chung một KV head: $n_h / n_{kv} = 3$.
- Số đầu ra của Q và số đầu vào của O: $n_h \cdot d_h = 576$, bằng $d$.
- Số đầu ra của K và của V: $n_{kv} \cdot d_h = 192$.

Nếu bất kỳ tham số nào khác giá trị trong bảng, lõi báo
[lỗi bảng mô tả model](00-ranh-gioi.md#025-cổng-trạng-thái).
Bộ điều phối và DMA phải lấy số vòng lặp và địa chỉ từ các tham số trong
bảng mô tả đang giữ, không dùng hằng số trong mạch.

## 1.4. Phạm vi mở rộng

### 1.4.1. Ngoài phạm vi

Lõi chỉ hỗ trợ SmolLM2-135M, context tối đa 512, batch 1, một chuỗi với một
KV cache trên chip và một `cache_len`. Embedding và LM head dùng chung [một bộ mã W](03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding).

Lõi không hỗ trợ các trường hợp sau.

- Linear có bias, RoPE scaling hoặc phép ngoài [mục 0.1.1](00-ranh-gioi.md#011-trong-lõi).
- Phép cộng dồn có hơn 8.191 tích A12 × W8, vì tổng cộng dồn là số nguyên có dấu
  32 bit (numerical contract). Mỗi tích có trị tuyệt đối không quá
  $2048 \cdot 128 = 2^{18}$, nên
  $8191 \cdot 2^{18} \le 2^{31} - 1 < 8192 \cdot 2^{18}$. Phép dài nhất của
  SmolLM2-135M là down, 1.536 tích.

### 1.4.2. Mở rộng sang model lớn hơn

Sau khi hoàn thành SmolLM2-135M, cần chọn model đích, giới hạn lúc tổng hợp
và miền hợp lệ lúc chạy của từng tham số ở mục 1.3.2, cùng các giới hạn
được nới ở mục 1.4.1. Khi đó phải kiểm tra ít nhất bốn điểm sau.

- Dung lượng KV cache, $2 \cdot n_L \cdot n_{kv} \cdot L_{max} \cdot d_h$ byte, so
  với ngân sách URAM ở [mục 0.3](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt)
  (S4). Với SmolLM2-135M là $2 \cdot 30 \cdot 3 \cdot 512 \cdot 64$ =
  5.898.240 byte.
- Thời gian decode, xấp xỉ tổng byte trọng số chia băng thông DDR duy trì
  ([mục 0.4](00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt), B0).
- Phép cộng dồn dài nhất, so với giới hạn 8.191 tích.
- Kích thước mảng nhân–cộng: chọn lại $N$, $G$, $R$ theo ràng buộc ở
  [mục 4.1](04-matmul-os-g.md#41-kích-thước-và-tham-số). Nếu $G \ne n_{kv}$,
  matmul engine cần thêm mạch cộng tổng con PV giữa các nhóm.

Lõi chỉ có một cổng bộ nhớ. Dùng thêm kênh DDR thứ hai để tăng băng thông
decode cần thêm cổng, cách chia W giữa hai kênh trong bố trí DDR và luồng W
riêng cho mỗi cổng trong DMA ([phần 5](05-dma.md)).
