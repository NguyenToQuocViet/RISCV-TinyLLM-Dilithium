# Quyết định của đợt tối ưu lõi trên U200

Đợt này thử đưa `tinyllm_core` đạt 300 MHz trên U200 với chi phí thấp nhất, đồng thời
chuẩn bị parameter cho hướng nhiều model. File này ghi các quyết định đã ra trong đợt,
tách khỏi [DECISIONS.md](../../DECISIONS.md).

## Q01. Tiêu chí timing là kết quả sau place & route trên U200

Chạy riêng lõi (OOC) với chu kỳ 3,333 ns, yêu cầu WNS ≥ 0 và WHS ≥ 0. Kết quả sau
synthesis chỉ dùng để tìm chỗ cần sửa.

Lý do: sau synthesis, trễ dây chỉ là ước lượng nên chưa đủ để kết luận mạch đạt timing.

## Q02. Được thêm tầng pipeline dựa trên kết quả U200

D07 quy định chỉ xét thêm tầng khi kết quả sau route trên VCU118 không đạt. Đợt thử nghiệm
này dùng kết quả U200 làm căn cứ. D07 giữ nguyên cho kế hoạch chính.

Lý do: chủ thiết kế duyệt riêng cho đợt này, và Vivado chưa có giấy phép cho VCU118.

## Q03. Kích thước model và mảng khai báo một chỗ trong `tinyllm_pkg`

Trước: mỗi module tự ghi 9, 64, 576, 1536 và độ rộng bit. Sau: gói có nhóm `MAX_*`,
`L_MAX`, `ARR_*`, và mọi độ rộng bit được tính từ đó. Giá trị mặc định vẫn là SmolLM2-135M,
nên số bit của mọi struct không đổi.

Lý do: khi mở rộng chỉ sửa một chỗ. Đợt này chưa thêm tính năng mới cho model khác vì D10
chưa chốt kiến trúc mở rộng.
