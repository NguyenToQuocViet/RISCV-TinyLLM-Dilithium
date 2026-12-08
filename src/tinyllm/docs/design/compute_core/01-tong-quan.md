---
trang_thai: đã chốt
ngay_chot: 2026-12-05
---

# Phần 1. Tổng quan kiến trúc lõi

Phần này xác định cấu trúc mức cao nhất của lõi: kết nối giữa các khối, các
đường dữ liệu và điều khiển chính, các tham số toàn cục và phạm vi mở rộng. Cấu
trúc bên trong mỗi khối thuộc phần đặc tả của khối đó.

## 1.1. Sơ đồ khối

Lõi gồm năm khối ở [mục 0.1.1](00-ranh-gioi.md#011-trong-lõi): matmul engine
OS-G, khối hậu xử lý, bộ nhớ trên chip, bộ máy DMA và bộ điều phối. Hình dưới vẽ
kết nối giữa các khối và với bốn cổng của lõi.

![Sơ đồ khối của lõi. Khối xanh lục là các nhóm bộ nhớ thuộc khối bộ nhớ trên chip. Nét liền là đường dữ liệu; nét đứt là đường điều khiển (cấu hình, bắt đầu, báo xong, báo lỗi). Hình chỉ vẽ các đường chính; danh sách đầy đủ ở mục 1.2.](figures/build/so_do_khoi_loi.svg)

Bộ nhớ trên chip gồm bốn nhóm:

| Nhóm bộ nhớ | Nội dung |
|---|---|
| Bộ đệm nạp trước | Trọng số mà DMA đã đọc từ DDR, chờ matmul engine dùng |
| Bộ đệm activation | Các tensor trung gian của một lượt, trừ K và V. Ví dụ: residual, đầu vào của Linear, Q, điểm QK, logits |
| KV cache | K và V của mọi vị trí đã tính, giữ lại giữa các lượt |
| Hệ số và bảng tra | Hệ số nhân–dịch, bảng RoPE, bảng tra của softmax và RMSNorm, bảng SiLU |

: Các nhóm bộ nhớ trên chip. Từng bộ nhớ cụ thể, dung lượng và loại tài nguyên
được xác định ở [mục 3.2](03-du-lieu-bo-nho.md).

Bảng tra (LUT) là bảng giá trị được tính trước trên máy tính; phần cứng đọc giá
trị theo chỉ số thay vì tính hàm.

Matmul engine thực hiện mọi phép nhân ma trận: Linear, LM head, QK và PV. Mỗi
phép nhận hai toán hạng:

- **Toán hạng trọng số:** W của Linear và LM head, từ bộ đệm nạp trước; K cho QK
  và V cho PV, từ KV cache.
- **Toán hạng activation:** từ bộ đệm activation. Đó là đầu vào của Linear và
  LM head, Q cho QK, xác suất softmax cho PV.

Matmul engine xả kết quả, tức đưa các tổng đã cộng xong ra ngoài, sang khối hậu
xử lý.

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
|---|---|---|
| Trọng số | Cổng bộ nhớ → DMA → bộ đệm nạp trước → matmul engine | W của Linear và LM head |
| Hàng embedding | Cổng bộ nhớ → DMA → bộ nhớ trên chip → khối hậu xử lý → bộ đệm activation | Hàng của token vào, trong bộ mã W dùng chung với LM head |
| Activation | Bộ đệm activation → matmul engine | Toán hạng activation |
| Kết quả | Matmul engine → khối hậu xử lý → bộ đệm activation | Kết quả của Linear, QK, PV và LM head. K và V của token mới đi theo đường K, V |
| Residual | Bộ đệm activation → khối hậu xử lý → bộ đệm activation | Khối hậu xử lý cộng residual với đầu ra O hoặc down rồi ghi lại |
| K, V | Khối hậu xử lý → KV cache → matmul engine | K và V của token mới, 8 bit (numerical contract); K đã qua RoPE |
| Hệ số và bảng tra | Cổng bộ nhớ → DMA → nhóm hệ số và bảng tra → khối dùng hệ số | Mọi hệ số và bảng tra mà lõi dùng |
| Bảng mô tả model | Cổng bộ nhớ → DMA → bộ điều phối | Đọc khi lệnh có `cmd_load_desc = 1` ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)) |
| Token vào | Cổng token → bộ điều phối → DMA | Bộ điều phối kiểm tra ID; DMA đọc hàng embedding của token |
| Token ra | Khối hậu xử lý → cổng token | Kết quả argmax của vị trí cuối của lượt |
| Logits, dump | Bộ nhớ trên chip → DMA → cổng bộ nhớ | Chỉ ghi qua cổng 0. Khi lệnh yêu cầu logits, khối hậu xử lý ghi logits vào bộ đệm activation trước |

: Các đường dữ liệu chính.

### 1.2.3. Đường điều khiển

- Bộ điều phối nhận lệnh từ cổng lệnh và đưa trạng thái, mã lỗi ra cổng trạng
  thái.
- Bộ điều phối gửi cấu hình và lệnh bắt đầu cho DMA, matmul engine và khối hậu
  xử lý. Các khối này báo xong và báo lỗi về bộ điều phối; DMA báo cả lỗi phản
  hồi bộ nhớ.

## 1.3. Tham số toàn cục

Mục này là nơi định nghĩa các tham số toàn cục của lõi; các phần khác dùng đúng
tên và ký hiệu ở đây. Tham số toàn cục phát sinh ở các phần sau được thêm vào
mục này. Dung lượng các bộ nhớ trên chip suy ra từ các tham số ở đây và được xác
định ở [mục 3.2](03-du-lieu-bo-nho.md).

### 1.3.1. Tham số lúc tổng hợp

Tham số lúc tổng hợp cố định khi tổng hợp mạch; đổi giá trị phải tổng hợp lại.

| Tên | Ký hiệu | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|---|
| `ARR_ROWS` | $M$ | Số hàng của mảng nhân–cộng trong matmul engine | 9 | $G \cdot R$ ([mục 4.1](04-matmul-os-g.md#41-kích-thước-và-tham-số)) |
| `ARR_COLS` | $N$ | Số cột của mảng nhân–cộng | 64 | $d_h$ |
| `ARR_GROUPS` | $G$ | Số nhóm hàng của mảng nhận luồng trọng số riêng khi decode | 3 | $n_{kv}$ |
| `ARR_GROUP_ROWS` | $R$ | Số hàng mỗi nhóm | 3 | $n_h / n_{kv}$ |
| `L_MAX` | $L_{max}$ | Số vị trí của KV cache; giới hạn của $L_{prev} + T$ | 512 | 512 |
| `PREFETCH_BYTES` | — | Dung lượng bộ đệm nạp trước, byte | 262.144 (256 KiB, S2) | Không nhỏ hơn cận ở S2 |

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

Quy định:

- Bảng mô tả model chỉ hợp lệ khi mọi tham số ở bảng trên bằng đúng giá trị cho
  SmolLM2-135M. Nếu không, lõi báo lỗi bảng mô tả model không hợp lệ
  ([mục 0.2.5](00-ranh-gioi.md#025-cổng-trạng-thái)).
- Bộ điều phối và DMA lấy số vòng lặp và địa chỉ từ các tham số này trong bảng
  mô tả đang giữ, không từ hằng số trong mạch. Lý do: khi mở rộng model, chỉ phải
  đổi khoảng hợp lệ và kích thước lớn nhất lúc tổng hợp.

## 1.4. Phạm vi mở rộng

### 1.4.1. Ngoài phạm vi

Lõi không hoặc chưa hỗ trợ:

- Model khác SmolLM2-135M (mục 1.3.2).
- Context dài hơn 512 vị trí. KV cache chỉ nằm trên chip, không đặt trong DDR
  ([mục 0.1.1](00-ranh-gioi.md#011-trong-lõi)).
- Batch lớn hơn 1, hoặc nhiều chuỗi token chạy xen kẽ: lõi chỉ giữ một KV cache
  và một `cache_len` ([mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh)).
- Embedding và LM head có trọng số riêng: lõi dùng một bộ mã W chung cho cả
  hai.
- Linear có bias, RoPE scaling, hoặc phép không có trong danh sách phép của
  lõi.
- Phép cộng dồn có hơn 8.191 tích A12 × W8, vì tổng cộng dồn là số nguyên có dấu
  32 bit (numerical contract). Mỗi tích có trị tuyệt đối không quá
  $2048 \cdot 128 = 2^{18}$, nên
  $8191 \cdot 2^{18} \le 2^{31} - 1 < 8192 \cdot 2^{18}$. Phép dài nhất của
  SmolLM2-135M là down, 1.536 tích.

### 1.4.2. Mở rộng sang model lớn hơn

Cần chốt sau, khi đã hoàn thành thiết kế cho SmolLM2-135M:

- Model đích khi mở rộng.
- Kích thước lớn nhất lúc tổng hợp và khoảng hợp lệ lúc chạy của các tham số ở
  mục 1.3.2.
- Giới hạn nào ở mục 1.4.1 được nới.

Khi chốt, phải kiểm tra ít nhất:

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
