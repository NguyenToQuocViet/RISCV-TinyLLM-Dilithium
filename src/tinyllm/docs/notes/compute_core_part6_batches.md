---
title: "Kế hoạch viết phần 6, mục 7.2 và mục 2.6 cho đoạn 1: matmul engine cho mọi phép"
date: 2026-12-11
---

# Mục đích

Ghi chú này ghi lại phần còn lại của đoạn 1 sau phần 4 và phần 3: khối hậu xử lý
([phần 6](../design/compute_core/06-hau-xu-ly.md)), gộp phép
([mục 7.2](../design/compute_core/07-lich-thuc-thi.md)) và bước số học
([mục 2.6](../design/compute_core/02-so-hoc.md)). Nó cũng giữ khung mục mà các đoạn
sau phải điền. Đây là kế hoạch làm việc, không phải đặc tả.

Danh sách các đoạn nằm ở
[sườn đặc tả](compute_core_spec_outline.md#thứ-tự-làm-các-phần).

# Khung mục

| Mục | Đoạn 1 đã điền | Đoạn sau điền |
|---|---|---|
| 6.0 Ý chính | Có | Cập nhật khi chốt cả phần |
| 6.1 Cấu trúc | Đường chung 9 làn, các tầng, hình `pp_path` | Cổng, mã hóa nhãn, máy trạng thái tầng lấy mục (phần 9) |
| 6.2 Nhân–dịch khi xả | Có | — |
| 6.3 Cấp hệ số | Có | Cách báo nửa bộ đệm hệ số sẵn sàng (phần 8) |
| 6.4 Lấy mục và giữ chỗ | Có | — |
| 6.5 Ghi đích | V, context | Đích của từng khối theo phép |
| 6.6 Khớp tốc độ | Có | — |
| 6.7 Chỗ dành cho khối theo phép | Yêu cầu chung, nhịp nhận tối thiểu | Thuật toán và hiện thực: RoPE, KV8, mặt nạ, max (Attention); residual, $\Sigma x^2$ (RMSNorm và residual); SiLU, nhân hai nhánh (FFN); argmax (Embedding và argmax); các khối ngoài đường xả |
| 6.8 Điểm quan sát | Vị trí, giữ chỗ | Chọn phép, đường ra DDR (phần 10) |
| 7.1 | — | Sau bước 3 |
| 7.2 | Boundary do matmul engine tạo ra; đầu vào Linear | Các boundary còn lại |
| 2.6 | Hàng của đoạn 1 | Các khối phi tuyến |

: Khung mục và nơi điền.

# Quyết định

Người dùng chấp nhận các đề xuất sau ngày 2026-12-11 và yêu cầu viết vào đặc tả
cùng ngày:

- P1. Một đường hậu xử lý chung 9 làn cho mọi phép.
- P2. 9 bản nhân–dịch. Phương án 3 bản bị loại: prefill chậm thêm khoảng 31 ms.
- P3. Nhân–dịch sau FIFO xả.
- P4. Toán hạng 30 bit, $M$ 16 bit, `S_MIN` = 18, `S_MAX` = 33. Contract giữ
  v1.1. `S_MIN` = 15 để embedding dùng chung làn được để đoạn Embedding và argmax
  quyết.
- P5. Bộ đệm hệ số layer chia 9 bank theo đoạn 64 từ; mọi bảng căn 64 từ; bảng
  phi tuyến từ offset 5.824; 9 thanh ghi hệ số QK. Bộ đệm hệ số LM head là vòng
  3.072 từ, 3 BRAM36.
- P6. Giữ chỗ trong bộ đệm ra 32 mục.
- P7. Nhịp nhận tối thiểu cho từng khối theo phép; độ trễ tối đa 64 chu kỳ.
- P8. Một điểm quan sát sau bước bão hòa. Các boundary do matmul engine tạo ra
  không lưu vào bộ đệm activation, trừ context và K, V.
- Q0. Phần 5 viết sau đoạn 5, trước khi đóng bước 3.
- Q1. `LAT` là tham số, chọn khi tổng hợp RTL ở chặng 5.

# Sửa đổi đi kèm

- Phần 2: đưa về numerical contract v1.1 (mục 2.1, 2.2, 2.3.3, 2.7). Bản trên
  máy làm việc trước có sửa đổi này nhưng chưa commit; bản ở đây viết lại theo
  cùng nội dung, khoảng $s$ được đo lại từ artifact.
- Phần 2: bỏ dòng `Mở` về `LAT`; điền mục 2.6 cho đoạn 1.
- Phần 3: quy tắc căn 64 từ (3.1.5), chia bank và vòng LM head (3.2.5), 93
  BRAM36 (3.0, 3.6).
- Phần 4: `drn_tag` mang số layer (4.7.3).
- Phụ lục thuật ngữ: thêm các từ mới của phần 6 và 7.
