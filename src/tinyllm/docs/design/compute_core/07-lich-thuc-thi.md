---
trang_thai: nháp
ngay_chot:
---

# Phần 7. Lịch thực thi

## 7.0. Mục đích

Phần này xác định lịch chạy của cả lõi: thứ tự các phép và các tile, điểm chắn,
chồng lấp, mô hình chu kỳ, và tensor nào được lưu hay đi thẳng từ phép này sang
phép kế tiếp.

## 7.1. Thứ tự và phụ thuộc

> **Mở:** Thứ tự các phép trong một layer, thứ tự vòng lặp, điểm chắn, chồng lấp
> và mô hình chu kỳ; viết sau khi các phần 3–6 và mục 7.2 đã đi qua mọi đoạn tính
> toán
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 7.2. Gộp phép và tensor không lưu

Một tensor nằm giữa hai phép nhân ma trận phải được lưu vào bộ nhớ, vì chỉ có
một mảng và hai phép chạy nối tiếp trên mảng đó. Các tensor nằm giữa một phép
nhân ma trận và một hàm phi tuyến thì không bắt buộc phải lưu: khối hậu xử lý
tính hàm phi tuyến ngay khi kết quả được xả ra. Mục này ghi, cho từng boundary,
boundary đó được lưu ở đâu hay không được lưu, và golden số học so nó ở đâu.

**Quy tắc.** Gộp phép mà giữ đủ mọi bước làm tròn và bão hòa của numerical
contract thì số học không đổi. Gộp mà bỏ bớt hoặc đổi chỗ một bước làm tròn là
đổi số học, và phải được ghi vào
[mục 2.7](02-so-hoc.md#27-khác-biệt-so-với-numerical-contract) trước khi hiện
thực.

### 7.2.1. Đầu ra của matmul engine

Mọi kết quả của matmul engine đi qua bước nhân–dịch và bão hòa khi xả
([mục 6.2](06-hau-xu-ly.md#62-nhândịch-khi-xả)), tạo ra đúng mã của boundary như
numerical contract. Các boundary dưới đây vì vậy không đổi số học, dù phần lớn
không được lưu. Tên boundary là tên trong bộ tham số, bỏ tiền tố
`model.layers.`$\ell$`.` của layer. Định dạng của từng boundary ở
[mục 2.6.1](02-so-hoc.md#261-module-tạo-và-module-nhận).

| Boundary | Lưu ở | Golden so ở |
|----|------|---|
| `self_attn.q_proj.output` | Không lưu; đi thẳng vào RoPE trên đường xả | Điểm quan sát |
| `self_attn.k_proj.output` | Không lưu; đi thẳng vào RoPE và quantize KV8 trên đường xả | Điểm quan sát |
| Mã V trong KV cache | KV cache | Điểm quan sát; đọc KV cache |
| `self_attn.score` | Không lưu vào bộ đệm activation; bộ đệm điểm giữ điểm của một hàng tới khi biết max | Điểm quan sát |
| `self_attn.context` | Bộ đệm activation, vùng context | Điểm quan sát; vùng context |
| `self_attn.o_proj.output` | Không lưu; đi thẳng vào phép cộng residual | Điểm quan sát |
| `mlp.gate_proj.output` | Không lưu vào bộ đệm activation; đi vào SiLU | Điểm quan sát |
| `mlp.up_proj.output` | Không lưu; đi vào phép nhân hai nhánh | Điểm quan sát |
| `mlp.down_proj.output` | Không lưu; đi thẳng vào phép cộng residual | Điểm quan sát |
| `lm_head.output` | Không lưu; đi thẳng vào argmax. Được ghi ra khi lệnh yêu cầu xuất logits | Điểm quan sát |

: Boundary do matmul engine tạo ra. Mã V trong KV cache không phải boundary của
bộ tham số; nó là mã 8 bit lưu trong cache. Điểm quan sát ở
[mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

- "Không lưu" nghĩa là boundary không được ghi vào bộ đệm activation hay DDR. Một
  khối theo phép vẫn có thể giữ một phần nhỏ của nó trong bộ đệm riêng, ví dụ
  bộ đệm điểm của QK.
- Khối theo phép của mỗi boundary và yêu cầu tốc độ của nó ở
  [mục 6.7](06-hau-xu-ly.md#67-chỗ-dành-cho-khối-theo-phép).

**Lý do.** Không lưu các boundary này giảm dung lượng bộ đệm activation và bỏ
các lượt đọc–ghi riêng cho hàm phi tuyến. Golden số học vẫn so được các boundary
đó, vì mọi kết quả của matmul engine đi qua một điểm quan sát.

### 7.2.2. Đầu vào Linear

Smoothing của đầu vào Linear đã nằm trong hệ số nhân–dịch của khối tạo ra đầu
vào đó: gamma của RMSNorm, hệ số context sau PV, hệ số của tích hai nhánh FFN
([mục 2.2](02-so-hoc.md#22-biểu-diễn-số)). Vì vậy đầu vào Linear đã là A12 khi
nằm trong bộ nhớ, và giữa bộ nhớ và bộ cấp cạnh trái không có phép đổi scale
nào.

> **Mở:** Các boundary còn lại: đầu ra RMSNorm, Q sau RoPE, xác suất softmax,
> residual, đầu ra SiLU, tích hai nhánh FFN, đầu ra embedding. Mỗi boundary ghi
> nơi lưu và điểm so với golden khi đoạn tương ứng chọn chỗ gộp: đoạn Attention,
> đoạn RMSNorm và residual, đoạn FFN, đoạn Embedding và argmax
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).
