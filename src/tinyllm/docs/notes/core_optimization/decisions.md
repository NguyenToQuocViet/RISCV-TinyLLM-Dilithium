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

## Q04. `start_valid` và `kill` đi ra từ thanh ghi

Trước: hai tín hiệu này là mạch tổ hợp chạy qua gần như toàn lõi. Đường xấu nhất có 48
tầng logic, WNS −9,435 ns. Sau: lệnh được kiểm tra ở cạnh nhận rồi mới phát `start_valid`
ở chu kỳ sau. Khi có lỗi, `halt` lên sau một chu kỳ để chặn yêu cầu DDR mới, `kill` lên sau
hai chu kỳ để xóa pipeline.

Lý do: đây là nguồn vi phạm chung của hầu hết các khối. Thử bỏ riêng `kill` chỉ đưa WNS
lên −8,941 ns, nên phải sửa cả hai. Giá phải trả là vài chu kỳ mỗi lệnh.

## Q05. Bộ gom KV không giữ trọn tile

Trước: ba bank, mỗi bank hai bộ đệm 9 × 64 byte bằng thanh ghi, tốn 43.905 LUT và
28.005 FF. Sau: K ghi thẳng vào URAM, V gom 16 byte mỗi hàng rồi ghi, còn 1.134 LUT và
2.016 FF.

Lý do: mỗi entry K vốn đã là các byte liền nhau trong một word của URAM nên không cần gom.
Đã cân nhắc giữ nguyên cách gom và chuyển sang LUTRAM, nhưng K đọc theo cột còn V đọc theo
hàng nên vẫn cần mux rộng.

## Q06. URAM nối bằng dây cascade riêng, đọc trễ 3 chu kỳ

Trước: chọn dữ liệu giữa 8–10 khối URAM bằng LUT, `A_LAT = B_LAT = W_LAT = KV_LAT = 1`.
Sau: khai báo `URAM288` với cascade và thanh ghi có sẵn, `URAM_LAT = 3`, các độ trễ trên là 9.

Lý do: dây cascade không tốn LUT. Thử place một cột 10 khối: trễ 2 dư 0,340 ns, trễ 3 dư
1,298 ns, trễ 4 dư 1,465 ns, nên 3 là mức nhỏ nhất còn dư nhiều cho route. Độ trễ thêm chỉ
xuất hiện lúc đổi phép.

## Q07. PE giữ kết quả tại chỗ và drain qua mux

Trước: mỗi hàng là một chuỗi dịch 64 thanh ghi 30 bit. Sau: mỗi PE giữ kết quả của mình,
mỗi hàng đọc ra qua mux 64:1 có hai tầng thanh ghi. Mảng giảm từ 20.380 xuống 7.707 LUT.

Lý do: chuỗi dịch cần một LUT cho mỗi bit và cả 17.280 bit cùng đổi giá trị ở mỗi chu kỳ
drain, nên tốn cả LUT lẫn năng lượng.
