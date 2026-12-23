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

**Q15 đổi độ trễ từ 3 thành 4 chu kỳ.**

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

## Q08. Làm tròn RNE và dịch bit bằng DSP có sẵn

Trước: mỗi làn tự dịch, so phần bị bỏ với một nửa rồi cộng bằng LUT. Sau: cộng sẵn nửa đơn
vị ở cổng C của DSP, dịch, rồi xóa bit thấp nhất nếu phần bị bỏ đúng bằng một nửa. Hệ số dùng
chung cho cả vector được dịch trước một lần. Kết quả giống từng bit so với cách cũ.

Lý do: các bộ dịch và bộ cộng rộng là phần tốn LUT nhất của hậu xử lý. Hậu xử lý giảm từ
17.526 xuống 3.746 LUT, vẫn dùng 18 DSP.

## Q09. Residual và tổng bình phương dùng chung ba làn

Trước: chín làn chạy song song, 27 DSP và 9 bank tổng, cần chia 9 để chọn bank. Sau: ba làn
chạy ba đợt, 6 DSP cho residual và 3 DSP cho tổng, tổng nằm trong ba BRAM36.

Lý do: các entry này chỉ tới mỗi 9 chu kỳ một lần nên chín làn phần lớn thời gian đứng chờ.
Residual giảm từ 3.457 xuống 347 LUT, bảng tổng từ 5.306 xuống 187 LUT.

## Q10. RMSNorm chia thành nhiều tầng và đếm token từ đầu phép

Trước: 30 tầng logic trong một chu kỳ, có phép chia token cho 9. Sau: 18 tầng pipeline cho
bước 1 và 21 tầng cho bước 2, token đếm từ `norm.first` nên không cần chia.

Lý do: đây là khối không đạt 300 MHz kể cả khi đứng riêng. Slack của khối đổi từ −1,628 ns
thành +1,338 ns sau synthesis, LUT giảm từ 8.368 xuống 1.911.

## Q11. PV dùng ba bộ chia chạy ba vòng

Trước: chín mẫu số đi lần lượt qua một bộ chia có pipeline riêng cho từng bit. Sau: ba bộ chia lặp, mỗi
bộ làm ba mẫu số, mỗi vòng 18 chu kỳ.

Lý do: kết quả chỉ cần mỗi 64 chu kỳ một lần, trong khi pipeline cũ có thể nhận mỗi chu kỳ
một mẫu số. Attention giảm từ 1.991 xuống 1.041 FF.

## Q12. Tham số hóa trong giới hạn của mảng hiện tại, vượt giới hạn thì báo lỗi

Trước: một số độ rộng địa chỉ và bộ đếm còn cố định. Với model lớn hơn, lõi vẫn build được
nhưng tính sai hoặc chờ mãi. Sau: các độ rộng này lấy từ `tinyllm_pkg.sv`. Kích thước mà lõi
chưa hỗ trợ sẽ dừng ngay lúc elaborate bằng `$error` trong `tinyllm_core.sv`.

Với mảng hiện tại, số layer tăng được tới 31, FFN tới 1.920, vocab theo bội của 3.072 và
context tới 512 token. Số head (9), số KV head (3) và hidden (576) chưa đổi được, vì mảng, bank nhớ
và attention được bố trí theo 9 head.

Lý do: đổi số head là đổi kiến trúc mảng, cần chốt cùng số học của từng model theo D10. Báo lỗi
sớm an toàn hơn là để lõi chạy ra kết quả sai.

## Q13. Đo timing sau route với mạng clock thật

Trước: lõi đứng riêng không có nguồn clock, nên Vivado coi độ lệch clock bằng 0 và báo WNS
+0,028 ns. Sau: script chèn một `BUFGCE` vào netlist và đi dây clock thật. Cùng thiết kế đó chỉ
còn −0,330 ns, nên số cũ không dùng làm kết quả.

`HD.CLK_SRC` cũng được thử, nhưng nó chỉ ước lượng độ lệch (WNS −0,775 ns). Khi place, script
đặt mục tiêu chặt hơn 0,15 ns, vì placer ngừng cải thiện khi vừa đạt timing. Báo cáo cuối không
dùng phần siết thêm này.

## Q14. Phép mới và bước mới của scheduler bắt đầu từ thanh ghi

Trước: tín hiệu "xong" đi thẳng qua scheduler tới mảng, FIFO và DMA trong một chu kỳ, dài 11–13
tầng logic. Sau: phép mới chạy từ thanh ghi ở chu kỳ sau khi được nhận. Các xung hoàn tất cũng qua
một thanh ghi trước khi scheduler chuyển bước.

Mảng nhận phép kế tiếp ngay trong chu kỳ kết thúc của phép trước, nên hai phép liền nhau không
mất thêm chu kỳ. Decode một token chỉ tăng 3 chu kỳ.

## Q15. Bộ đệm activation thêm hai tầng, URAM trễ 4 chu kỳ

Trước: `URAM_LAT = 3`, các độ trễ `A_LAT`, `B_LAT`, `W_LAT`, `KV_LAT` là 9. Sau: `URAM_LAT = 4`,
các độ trễ trên là 12.

Lý do: Q06 chọn 3 từ phép thử một cột URAM đứng riêng với clock lý tưởng. Trong toàn lõi, chín
bank trải khắp một SLR, nên đường địa chỉ và đường dữ liệu về là nơi xấu nhất khi tính lệch
clock. Giá phải trả là khoảng 300 FF.
