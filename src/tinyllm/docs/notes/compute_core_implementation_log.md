# Nhật ký hiện thực và kiểm thử lõi TinyLLM

Khi bàn giao hoặc có quyết định ảnh hưởng đến phiên sau, ghi tiếp một mục ngắn
theo ngày và mốc, gồm phiên bản nguồn, việc đã làm, quyết định, điểm còn mở,
bước tiếp theo và liên kết tới bằng chứng. Khi đóng mốc, chuyển ghi chép chi
tiết sang tệp theo mốc trong `docs/notes/` và giữ tóm tắt cùng liên kết ở đây.

[Kế hoạch RTL](../plans/compute_core_rtl.md#theo-dõi-tiến-độ) giữ trạng thái bàn
giao. [Sổ kết quả](../verification/compute_core_results.md) giữ phạm vi đã rà,
mã đợt và kết quả từng ca. Tệp cấu hình ca dùng cho bộ chạy và dẫn đến dữ liệu,
lịch chặn/lỗi cùng thư mục đầu ra.

## Tổ chức các mốc tiếp theo

Giao một phiên phụ trách từ rà đặc tả, hiện thực đến kiểm thử và bàn giao mỗi
mốc có phạm vi phù hợp. Chạy các job kiểm thử lần lượt trên máy đang phục vụ
dự án chính. Cân nhắc chia phiên khi có các đầu việc độc lập, có lợi về thời
gian và máy có đủ tài nguyên.

## Mốc 5A

**Đạt ngày 2026-12-16.** Bộ chạy, ảnh DDR, vector golden và mô hình DDR
đã qua kiểm tra bàn giao. Tiếp theo là 5B.1 trên cùng bộ chạy đã xác minh.
[Hồ sơ nghiệm thu](../verification/compute_core_results.md#nghiệm-thu-5a)

[Nhật ký mốc 5A](compute_core_5a_log.md) lưu phạm vi đã duyệt, cách khôi phục
W8, toolchain cục bộ và bàn giao của hai phiên thực thi.
