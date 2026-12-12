---
trang_thai: nháp
ngay_chot:
---

# Phần 7. Lịch thực thi

## 7.1. Thứ tự và phụ thuộc

> **Mở:** Xác định thứ tự các phép trong một layer, vòng lặp, điểm chắn,
> các bước chạy chồng lấp và khoảng dừng nhận trọng số dài nhất để kiểm tra
> [dung lượng bộ đệm nạp trước](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt).
> Viết sau khi các phần 3–6 và mục 7.2 đã đi qua mọi đoạn tính toán
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

## 7.2. Gộp phép và tensor không lưu

Hai phép nhân ma trận chạy nối tiếp trên cùng mảng phải lưu tensor trung gian.
Nếu hàm phi tuyến nhận kết quả ngay khi xả, có thể bỏ lần lưu này.

Gộp phép giữ nguyên số học khi giữ đủ các bước làm tròn và bão hòa đúng
thứ tự. Nếu bỏ hoặc đổi chỗ bước làm tròn, phải ghi thay đổi số học ở
[mục 2.7](02-so-hoc.md#27-khác-biệt-so-với-numerical-contract) trước khi hiện thực.

### 7.2.1. Đầu ra của matmul engine

[Nhân–dịch và bão hòa khi xả](06-hau-xu-ly.md#62-nhândịch-khi-xả) giữ đúng
[mã từng boundary](02-so-hoc.md#261-module-tạo-và-module-nhận).
Golden so mọi đầu ra trong bảng tại [điểm quan sát](06-hau-xu-ly.md#68-điểm-quan-sát).
Với V và context, so thêm tại nơi lưu.

“Không lưu” nghĩa là không ghi vào bộ đệm activation hay DDR.
[Khối theo phép](06-hau-xu-ly.md#67-chỗ-dành-cho-khối-theo-phép) vẫn được
giữ một phần trong bộ đệm riêng.

| Tên trong bộ tham số | Nơi lưu hoặc xử lý trực tiếp |
|-------------------|-------------------------|
| `self_attn.q_proj.output` | Không lưu, chuyển vào RoPE |
| `self_attn.k_proj.output` | Không lưu, chuyển vào RoPE rồi lượng tử hóa KV8 |
| Mã V (8 bit, ngoài danh sách boundary) | KV cache |
| `self_attn.score` | Không ghi vào bộ đệm activation. Bộ đệm điểm giữ một hàng tới khi biết max |
| `self_attn.context` | Vùng context của bộ đệm activation |
| `self_attn.o_proj.output`, `mlp.down_proj.output` | Không lưu, cộng residual |
| `mlp.gate_proj.output` | Không ghi vào bộ đệm activation, chuyển vào SiLU |
| `mlp.up_proj.output` | Không lưu, chuyển vào phép nhân hai nhánh |
| `lm_head.output` | Đưa thẳng vào argmax. Chỉ ghi logits khi lệnh yêu cầu |

: Đầu ra khi xả. Tên theo layer lược tiền tố `model.layers.`$\ell$`.`.

### 7.2.2. Đầu vào Linear

Bộ cấp cạnh trái đọc trực tiếp A12, không thêm lượt đổi scale.
[Smoothing đã gộp vào khối tạo A12](02-so-hoc.md#22-biểu-diễn-số).

> **Mở:** Các boundary còn lại: đầu ra RMSNorm, Q sau RoPE, xác suất softmax,
> residual, đầu ra SiLU, tích hai nhánh FFN, đầu ra embedding. Mỗi boundary ghi
> nơi lưu và điểm so với golden khi đoạn tương ứng chọn chỗ gộp: đoạn Attention,
> đoạn RMSNorm và residual, đoạn FFN, đoạn Embedding và argmax
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).
