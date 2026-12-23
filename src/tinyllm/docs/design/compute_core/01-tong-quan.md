---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 1. Tổng quan kiến trúc lõi

## 1.1. Sơ đồ khối

![Sơ đồ khối của lõi. Khối nền xám là các nhóm bộ nhớ thuộc khối bộ nhớ trên chip. Nét liền là đường dữ liệu; nét đứt là đường điều khiển (cấu hình, bắt đầu, báo xong, báo lỗi). Hình chỉ vẽ các đường chính.](figures/build/so_do_khoi_loi.svg)

**DR-01-01** Matmul engine nhận hai toán hạng, tính tích ma trận, rồi **drain** (đẩy ra) các
tổng đã cộng xong sang khối hậu xử lý.
[Bộ nhớ trên chip](03-du-lieu-bo-nho.md#32-bộ-nhớ-trên-chip) gồm bộ đệm trọng
số, bộ đệm activation, KV cache và nhóm hệ số, bảng tra.

| Phép | Toán hạng activation | Toán hạng trọng số |
|---|---|---|
| Linear, LM head | Đầu vào của phép | W từ bộ đệm trọng số |
| QK | Q | K từ KV cache |
| PV | Giá trị mũ $E$ của softmax | V từ KV cache |

: Nguồn toán hạng của matmul engine. $E$ là giá trị 8 bit theo numerical
contract.

## 1.2. Các đường dữ liệu và điều khiển

### 1.2.1. Quy tắc chung

- DMA phát các yêu cầu trên [cổng bộ nhớ ngoài của lõi](05-dma.md#51-cấu-trúc).
- **DR-01-03** Đích của dữ liệu đọc từ DDR là bộ nhớ trên chip hoặc bộ điều phối.
  Bộ điều phối nhận các word của bảng mô tả model qua FIFO chuyển độ rộng của DMA.
- **DR-01-04** Dữ liệu ghi ra DDR được DMA lấy từ bộ nhớ trên chip.
- **DR-01-05** Mọi kết quả của matmul engine đi qua khối hậu xử lý trước khi được lưu hoặc
  dùng tiếp.

### 1.2.2. Đường dữ liệu

| Đường | Đi qua | Ghi chú |
|-------|----------------|-----------------|
| Trọng số | Cổng bộ nhớ → DMA → bộ đệm trọng số → matmul engine | W của Linear và LM head |
| Hàng embedding | Cổng bộ nhớ → DMA → bộ nhớ trên chip → khối hậu xử lý → bộ đệm activation | Hàng của token vào, trong bộ mã W dùng chung với LM head |
| Activation | Bộ đệm activation → matmul engine | Đầu vào Linear và LM head, Q |
| Giá trị mũ $E$ | Khối hậu xử lý → matmul engine | Toán hạng của PV, tạo từ điểm QK |
| Kết quả drain | Matmul engine → khối hậu xử lý → đích theo phép | Q, context của PV, residual và kết quả hai nhánh FFN vào bộ đệm activation. K, V vào bộ gom KV. Điểm QK vào bộ đệm điểm. Logits từ LM head vào khối argmax, và vào bộ đệm logits khi lệnh yêu cầu ghi logits |
| Residual | Bộ đệm activation → khối hậu xử lý → bộ đệm activation | Khối hậu xử lý cộng residual với đầu ra O hoặc down rồi ghi lại |
| RMSNorm | Bộ đệm activation → khối hậu xử lý → bộ đệm activation | Khối RMSNorm đọc vùng residual và ghi đầu vào của Q, K, V, gate, up và LM head |
| K, V | Khối hậu xử lý → KV cache → matmul engine | K và V của token mới, 8 bit (numerical contract); K đã qua RoPE |
| Hệ số và bảng tra | Cổng bộ nhớ → DMA → nhóm hệ số và bảng tra → khối dùng hệ số | Hệ số requant, RoPE, softmax, RMSNorm, SiLU |
| Bảng mô tả model | Cổng bộ nhớ → DMA → bộ điều phối | Đọc khi lệnh có `cmd_load_desc = 1` |
| Token vào | Cổng token → bộ điều phối → DMA | Bộ điều phối kiểm tra ID; DMA đọc hàng embedding của token |
| Token ra | Khối hậu xử lý → cổng token | Kết quả argmax của vị trí cuối của lượt |
| Logits | Khối hậu xử lý (bộ đệm logits) → DMA → cổng bộ nhớ | Chỉ ghi khi lệnh có `cmd_logits_en = 1`. Khối argmax gom logits theo từng vòng LM head |

: Các đường dữ liệu chính.

### 1.2.3. Đường điều khiển

- **DR-01-06** Bộ điều phối nhận lệnh từ cổng lệnh và đưa trạng thái, mã lỗi ra cổng trạng
  thái.
- Bộ điều phối gửi cấu hình và lệnh bắt đầu cho DMA, matmul engine và khối hậu
  xử lý. Mỗi khối ghi dữ liệu báo về bộ điều phối khi đã ghi xong.
- Bộ điều phối kiểm tra lệnh, bảng mô tả model và token ID. DMA phát hiện lỗi
  phản hồi bộ nhớ và báo cho bộ điều phối.
- [Tràn số học](02-so-hoc.md#25-cận-và-tràn-số) được kiểm tra bằng mô phỏng.

## 1.3. Tham số toàn cục

### 1.3.1. Tham số lúc tổng hợp

| Tên | Ký hiệu | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|-----------------------|----------|------------------------|--------------|------------------------|
| `ARR_ROWS` | $M$ | Số hàng của mảng MAC (nhân–cộng dồn) trong matmul engine | 9 | $G \cdot R$ |
| `ARR_COLS` | $N$ | Số cột của mảng MAC | 64 | $d_h$ |
| `ARR_GROUPS` | $G$ | Số nhóm hàng của mảng nhận luồng trọng số riêng khi decode | 3 | $n_{kv}$ |
| `ARR_GROUP_ROWS` | $R$ | Số hàng mỗi nhóm | 3 | $n_h / n_{kv}$ |
| `L_MAX` | $L_{max}$ | Số vị trí của KV cache; giới hạn của $L_{prev} + T$ | 512 | 512 |
| `PREFETCH_BYTES` | — | Dung lượng bộ đệm trọng số, byte | 196.608 (192 KiB) | 196.608 |
| `DMA_STAGE_WORDS` | — | Số word 512 bit của FIFO chuyển độ rộng trong DMA | 64 | $\ge 64$, độ dài yêu cầu lớn nhất |

: **DR-01-08** Tham số lúc tổng hợp.

Các kích thước model lớn nhất mà phần cứng được dựng theo (`MAX_LAYERS`,
`MAX_HIDDEN`, `MAX_FFN`, `MAX_HEADS`, `MAX_KV_HEADS`, `HEAD_DIM`, `MAX_VOCAB`,
`L_MAX`) là hằng số trong `tinyllm_pkg` và bằng giá trị của SmolLM2-135M ở mục
1.3.2; độ sâu bộ nhớ và độ rộng địa chỉ suy ra từ chúng. Lõi dừng khi elaborate
nếu một trong các điều kiện sau bị vi phạm.

- `MAX_HEADS` = `ARR_ROWS`, `MAX_KV_HEADS` = `ARR_GROUPS`, `HEAD_DIM` = 64 và
  `MAX_HIDDEN` = `MAX_HEADS` × `HEAD_DIM`.
- `MAX_FFN` không nhỏ hơn `MAX_HIDDEN` và là bội của 192; `MAX_VOCAB` là bội của
  3.072.
- `MAX_HIDDEN` < 1.024 (tổng bình phương U40) và `MAX_FFN` < 2.048 (drain 30 bit).
- 64 < `L_MAX` ≤ 512 (cận trên do bảng bit sửa RoPE và định dạng DDR; cận dưới do
  địa chỉ khối key của KV cache); `MAX_LAYERS` ≤ 31 (bảng mô tả model).
- `64 × MAX_FFN` ≤ `PREFETCH_BYTES`: bộ đệm trọng số chứa trọn một tile W dài nhất.

### 1.3.2. Tham số model

**DR-01-09** Lõi đọc các tham số model từ bảng mô tả model lúc chạy. Giá trị cho SmolLM2-135M
lấy theo cấu hình gốc của model.

| Tên | Ký hiệu | Ý nghĩa | SmolLM2-135M |
|-----|----|---------------------------|------|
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

**DR-01-10** Sau khi bảng mô tả model đã qua kiểm tra, bộ điều phối và DMA lấy cận của các
vòng lặp từ bảy tham số trên và lấy địa chỉ gốc của dữ liệu từ bảng. Các đại lượng gắn với cấu trúc
phần cứng, như số bank, kích thước tile và bước địa chỉ (stride) của định dạng
dữ liệu, là hằng số lúc tổng hợp.

**DR-01-11** Khi tính các tổng và các phép chia làm tròn lên, RTL phải tính trên độ rộng đủ
lớn rồi mới thu hẹp kết quả. Yêu cầu này áp dụng cả cho trường hợp $L=T=512$ và cho các tử
số $L+63$, $T+8$.

## 1.4. Phạm vi mở rộng

### 1.4.1. Ngoài phạm vi

**DR-01-12** Lõi chỉ hỗ trợ SmolLM2-135M với context tối đa 512 và batch 1. Tại một thời
điểm, lõi xử lý một chuỗi với một KV cache trên chip và một `cache_len`.
Embedding và LM head dùng chung
[một bộ mã W](03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding).

Lõi không hỗ trợ các trường hợp sau.

- Linear có bias, RoPE scaling hoặc bất kỳ phép nào ngoài các phép ở
  [mục 0.1.1](00-ranh-gioi.md#011-trong-lõi).
- Phép cộng dồn có hơn 8.191 tích A12 × W8, vì tổng cộng dồn là số nguyên có dấu
  32 bit (numerical contract). Mỗi tích có trị tuyệt đối không quá
  $2048 \cdot 128 = 2^{18}$, nên
  $8191 \cdot 2^{18} \le 2^{31} - 1 < 8192 \cdot 2^{18}$. Phép dài nhất của
  SmolLM2-135M là down, gồm 1.536 tích. Đường drain chỉ truyền 30 bit nên có
  giới hạn chặt hơn, tối đa 2.047 tích theo mục 2.4.

### 1.4.2. Mở rộng sang model lớn hơn

Sau khi hoàn thành SmolLM2-135M, cần chọn model đích, giới hạn lúc tổng hợp và
miền hợp lệ lúc chạy của từng tham số model, cùng các giới hạn được nới. Khi
đó phải kiểm tra ít nhất bốn điểm sau.

- Dung lượng KV cache, $2 \cdot n_L \cdot n_{kv} \cdot L_{max} \cdot d_h$
  byte, so với ngân sách URAM (S4). Với SmolLM2-135M là
  $2 \cdot 30 \cdot 3 \cdot 512 \cdot 64$ = 5.898.240 byte.
- Thời gian decode, xấp xỉ tổng byte trọng số chia băng thông DDR duy trì
  (B0).
- Phép cộng dồn dài nhất, so với giới hạn 8.191 tích.
- Kích thước mảng MAC: chọn lại $N$, $G$, $R$ theo khoảng hợp lệ trong
  bảng tham số lúc tổng hợp. Nếu $G \ne n_{kv}$, matmul engine cần thêm mạch
  cộng tổng con PV giữa các nhóm.

Lõi chỉ có một cổng bộ nhớ. Nếu muốn dùng thêm kênh DDR thứ hai để tăng băng
thông decode, thiết kế cần thêm một cổng bộ nhớ, quy định cách chia W giữa hai
kênh trong bố trí DDR và một luồng W riêng cho mỗi cổng trong DMA.
