# Sổ kết quả kiểm chứng lõi TinyLLM — Chặng 5–6

Sổ ghi bằng chứng kiểm thử RTL, đo hiệu năng và tổng hợp của Chặng 5–6.
Trạng thái bàn giao nằm ở từng dòng trong [kế hoạch RTL](../plans/compute_core_rtl.md#theo-dõi-tiến-độ).
Điều kiện kiểm và liên kết DR nằm trong [kế hoạch kiểm thử](../plans/compute_core_verification.md).
Bằng chứng phần mềm Chặng 4 nằm trong [hồ sơ Chặng 4](stage4_software.md).

**Tình trạng khởi tạo:** Chưa ghi nhận đợt kiểm RTL Chặng 5–6 trong sổ này.

## Phạm vi đã rà

Ghi riêng phạm vi đặc tả, DR, hai đầu giao diện và ca cần kiểm trước khi hiện
thực từng mốc. Ghi điểm còn mở để nối tiếp lần rà sau.

| Mốc | Bản đặc tả và phạm vi | DR, ca con và cấu hình đã rà | Điểm còn mở |
|---|---|---|---|

## Đợt kiểm

Mỗi đợt có một mã và một hồ sơ có thể dùng để tái hiện. Ghi commit và phần sửa
chưa commit nếu có, công cụ, nguồn dựng, tham số thực, dấu vân tay dữ liệu,
lệnh, mã thoát, seed, giới hạn và nhật ký theo
[yêu cầu hồ sơ](../plans/compute_core_verification.md#đối-chiếu-tiêu-chí-cấp-chặng).
Đính [báo cáo nhận diện công cụ](rtl_toolchain.md) của máy đã chạy đợt đó và
ghi bản cài thực tế nếu khác cấu hình tham chiếu.

| Mã đợt | Phiên bản đã kiểm | Phạm vi và cấu hình | Thời điểm | Hồ sơ dựng và chạy |
|---|---|---|---|---|

## Kết quả từng ca con

Ghi một dòng cho mỗi ca con ở cấp, cấu hình và phiên bản thực tế trong đợt.
Nếu chạy lại với kích thích hoặc seed khác, giữ kết quả của từng lượt.
Một lượt có thể liên kết nhiều DR trên cùng dòng. Nếu kết luận khác nhau giữa
các điều kiện kiểm trong lượt, ghi rõ điều kiện và DR tương ứng trong bằng
chứng. Hồ sơ chi tiết lưu kích thích, điều kiện đã kích hoạt, số mẫu dự kiến
và thực tế, số lần kiểm, sai lệch đầu tiên và liên kết nhật ký theo ca.

| Mã đợt | Ca con và biến thể | Cấp và cấu hình | DR và điều kiện đã kiểm | Kết luận | Bằng chứng hoặc lý do |
|---|---|---|---|---|---|

Dùng [quy tắc kết luận từng ca](../plans/compute_core_verification.md#kết-luận-từng-ca).
Giữ bằng chứng của lượt cũ và ghi lý do khi kết quả mất hiệu lực. Khi rà
nghiệm thu một mốc, dùng [ma trận truy vết](../plans/compute_core_verification.md#ma-trận-truy-vết)
để tìm các DR còn thiếu ca hoặc cấp kiểm bắt buộc. Ghi phần thiếu ở dòng mốc
hoặc trong hồ sơ nghiệm thu được liên kết từ dòng đó.

## Đo hiệu năng và tổng hợp

Ghi tính hợp lệ của phép đo và kết luận đối chiếu mục tiêu ở hai cột riêng.
Đính bảng chu kỳ và lưu lượng theo lệnh, hoặc báo cáo tài nguyên và ràng buộc
tổng hợp theo loại phép đánh giá.

| Mã đợt | Phép đo hoặc tổng hợp | Tính hợp lệ | Kết quả so với B0 hoặc S4 khi áp dụng | Báo cáo |
|---|---|---|---|---|
