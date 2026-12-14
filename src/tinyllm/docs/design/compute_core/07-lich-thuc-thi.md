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
| `self_attn.q_proj.output` | Không lưu, chuyển vào khối RoPE |
| `self_attn.k_proj.output` | Không lưu, chuyển vào khối RoPE rồi đổi thang về mã K |
| Mã V (8 bit, ngoài danh sách boundary) | KV cache |
| `self_attn.score` | Không ghi vào bộ đệm activation. Bộ đệm điểm giữ một hàng tới khi khối tạo E đọc xong |
| `self_attn.context` | Vùng context của bộ đệm activation |
| `self_attn.o_proj.output`, `mlp.down_proj.output` | Không lưu, cộng residual |
| `mlp.gate_proj.output` | Không ghi vào bộ đệm activation, chuyển vào SiLU |
| `mlp.up_proj.output` | Không lưu, chuyển vào phép nhân hai nhánh |
| `lm_head.output` | Đưa thẳng vào argmax. Chỉ ghi logits khi lệnh yêu cầu |

: Đầu ra khi xả. Tên theo layer lược tiền tố `model.layers.`$\ell$`.`.

Với Q và K, cột vật lý $c$ là chiều $\pi(c)$ của head
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)).

### 7.2.2. Đầu vào Linear

Bộ cấp cạnh trái đọc trực tiếp A12, không thêm lượt đổi scale.
[Smoothing đã gộp vào khối tạo A12](02-so-hoc.md#22-biểu-diễn-số).

So đầu ra RMSNorm sau khi nhân gamma, làm tròn và bão hòa về S12.
Với FFN, so `mlp.silu_output` ngay sau tra bảng và `mlp.gate_product`
sau khi đổi thang và bão hòa về S12. Ghép các phép vào cùng đường tính
vẫn phải quan sát được các mã này theo token và kênh.

> **Mở:** Nơi lưu và tín hiệu lấy mẫu các mã trên, cùng điểm so đầu ra
> residual và embedding, được xác định khi chọn chỗ gộp ở đoạn RMSNorm và
> residual, đoạn FFN, đoạn Embedding và argmax
> ([sườn đặc tả, thứ tự làm các phần](../../notes/compute_core_spec_outline.md#thứ-tự-làm-các-phần)).

### 7.2.3. Attention

| Tensor | Nơi lưu | So với golden |
|---|---|---|
| `self_attn.query_post_rope` | Vùng Q của bộ đệm activation, theo chiều vật lý | Đầu ra khối RoPE |
| Mã K sau RoPE (ngoài danh sách boundary) | KV cache, theo chiều vật lý | Đầu ra khối RoPE |
| Giá trị mũ $E$ | Không lưu; đi qua FIFO E tới bộ cấp cạnh trái | Đầu vào FIFO E |
| $S$, $(R, k)$ của mỗi token và head | Thanh ghi $S$ giữ, thanh ghi chuẩn hóa | Đầu vào và đầu ra bộ chia |

: Tensor của attention ngoài đầu ra khi xả. Điểm so ở
[mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

$E$, $S$, $R$, $k$ là biến nội bộ của softmax, không phải boundary. Golden phải
xuất chúng theo token và head, kèm key với $E$, để testbench khoanh lỗi bên
trong softmax.

> **Mở:** Tên của $E$, $S$, $R$, $k$ trong dữ liệu xuất của golden, và có thêm
> chúng vào `config.formats` hay không. Chốt khi viết golden của softmax
> ([sườn đặc tả, phần 10](../../notes/compute_core_spec_outline.md#phần-10-quan-sát-gỡ-lỗi-và-hiệu-năng)).
