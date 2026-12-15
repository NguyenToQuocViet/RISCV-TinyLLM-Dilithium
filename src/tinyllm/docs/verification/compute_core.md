# Kế hoạch kiểm thử compute_core

Bản nháp, dùng để tham khảo các ca kiểm thử, do agent sinh và chưa được duyệt nên chưa dùng được.
Dùng cùng [đặc tả](../design/compute_core/README.md) trên cả hai máy.
Áp dụng [quy tắc lấy mẫu và đối chiếu](../design/compute_core/10-quan-sat.md)
và [hợp đồng số học](../design/numerical_contract.md). Các ca dưới đây
là yêu cầu kiểm thử, chưa phải kết quả mô phỏng.

Mỗi lần chạy ghi mã ca và biến thể, commit cùng diff nếu có, cấu hình
RTL và độ trễ, artifact, lệnh, trình mô phỏng, seed, giới hạn chu kỳ và
kết quả. Tách ca chưa chạy, lỗi, quá hạn và đạt. Với ca có chặn, nhả
chặn sau số cạnh hữu hạn và kiểm tiến độ tới kết thúc. Dùng mô hình
độc lập tính dữ liệu, địa chỉ và số lần chuyển.

## Ca số học

Dữ liệu kiểm tra của attention phải gồm các ca sau.

- Vị trí $p = 0$ (phép quay đồng nhất), $p = 511$; cặp $j = 0$ và $j = 31$; mã
  $a$, $b$ bằng $-128$ và $127$.
- $L = 1, 63, 64, 65, 128, 129, 511, 512$; $T = 1, 2, 3, 4, 9, 10$; $L_{prev} > 0$,
  gồm decode ngay sau prefill.
- Hàng có mọi điểm bằng nhau ($E = 255$ ở mọi key, $S = 255 L$); hàng có hiệu
  $d \ge 128$ ($E = 0$); max ở key 0 và ở key cuối; mọi điểm hợp lệ âm trong khi
  cột bị che của khối key cuối bằng 0.

Dữ liệu kiểm tra của residual và RMSNorm phải gồm các ca sau.

- Vector toàn 0 ($e_t = -9$, đầu ra 0); vector có mọi mã bằng $-32.768$
  ($Q_t = 576 \cdot 2^{30}$); $\mu$ cho $w$ làm tròn thành 262.144 rồi bị chặn.
- $L + R$ có phần dư đúng 128 ở bước làm tròn 8 bit, cả dương và âm; $y$ bão hòa ở
  cả hai phía.
- Phép cộng sau attention của layer 0 ($q_L$ là mã embedding S8); $T = 1, 2, 3,
  4, 8, 9, 10, 512$. Kiểm token cuối ở làn 0, 7 và 8.

Dữ liệu kiểm tra của FFN, embedding và argmax phải gồm các ca sau.

- Tra SiLU tại $q_g=-2.048,-1,0,2.047$ và cực trị thực $-156,2.047$
  của bộ bảng. Thử riêng bộ nhân với $\sigma=-2.048$ tổng hợp để đạt
  $P=-2.048\cdot2.047$ và $2.048^2$. Kiểm bão hòa và phần dư đúng nửa.
- Gate và up ở chế độ chung và chế độ tách, $T = 1, 2, 3, 4, 9, 10, 512$; hai layer
  liền nhau để kiểm hai nửa của bảng SiLU.
- Token ID 0 và 49.151; hai token giống nhau trong cùng lượt; bản ghi vắt qua
  ranh giới 4 KiB ($v = 6$).
- Logits có hòa giữa hai ID ở hai mục xả khác nhau, với ID nhỏ hơn đến sau;
  logit lớn nhất ở ID 0 và ở ID 49.151; mọi logit bằng nhau.
- Lượt có và không có `cmd_logits_en`; vùng ghi logits bắt đầu ở địa chỉ không
  chia hết cho 4.096.

## Ca kiểm qua nhiều khối

Kết hợp các ca số học với các tình huống dưới đây. Dừng nguồn và đích
độc lập, kiểm cả các cạnh trùng sự kiện. Khi thử dữ liệu sai miền ở
mục 2.5, vẫn kiểm địa chỉ, số bước và kết thúc.

| Đường | Kích thích | Kết quả cần kiểm |
|---|---|---|
| Lệnh và bảng | $T=0,1,512,513,1.023$, tổng 512 và 513, tràn địa chỉ một nhịp, sai từ cuối, thiếu hoặc lặp mục | Lệnh sai không phát DMA. Nạp lại hỏng không khôi phục bảng cũ |
| DMA | Cổng 128, 256, 512 bit. Hạn mức đọc 1, 3, 8 và ghi 1, 2. Tách bảng, bản ghi, logits qua biên trang | 256 nhịp không tràn. Giữ từ chung một lần. Đích, nửa và chỉ số đúng sau khi trả mục yêu cầu |
| Hệ số | Đổi yêu cầu 8, 9, 10, hủy ở từ con 0 hoặc 15, ghi SiLU cuối, lỗi ở đệm cuối toàn cục | Chỉ mở đúng nửa sau ghi thật. Không đặt model hợp lệ khi thiếu phản hồi |
| OS-G | $T=1,2,3,4,8,9,10,511,512$, cây 1 và 2 tầng, đổi riêng hàng, thiếu W gần biên tile và lúc vòng đọc quay về 0 | Một tích mỗi bước, trả khe theo nhóm 2. Kiểm riêng nhãn cũ, cạnh ghi 64 cột và cạnh đổi hàng |
| FIFO và hậu xử lý | Chặn cột 0, 1, 62, 63, đọc trước qua ngăn, đường dài sang ngắn, lấy và trả nhiều chỗ cùng cạnh | Không mất, lặp, đảo thứ tự hoặc cấp quá sức chứa. Độ sâu 64 được phép chờ |
| RoPE và KV | Thử lấy lẻ cách 18, 19, 20 cạnh qua biên tile và đổi phép. $(L_{prev},T)=(63,2),(62,3),(63,9)$ với V dồn sau K | Không dùng N1 hai lần cùng cạnh. Lần cách 19 phải đợi. Chỉ mở QK sau ghi KV cuối, không ghi đè tiền tố |
| Activation | Tách ba token, thử chặn giữa hai chiều Q ở bộ chọn đích, gate rồi up rồi gate. Thử tổng cũ khác 0 và embedding chỉ có byte cuối khác 0 | Mỗi bank ghi đúng một lần trên cạnh nhận, không đọc SiLU sớm. Cộng đủ bình phương rồi mới nhận norm |
| Softmax và LM | $L=31,32,33,127,512$, max ở key cuối. Vòng LM 5, 10, 15, 255, toàn logit −128, hòa ID 74 và 11 | Không chờ chia trước khi lấy E. Chỉ đọc ngăn hệ số đã nạp, không ghi đè logits chưa gửi. Chọn 0 khi hòa toàn bộ và 11 khi hòa cặp |
| Lỗi | ID sai cùng lỗi đọc trong `EMB`. Lỗi đọc cùng lỗi ghi khi xuất logits. Giữ token qua `DRAIN` rồi xóa lỗi ngay. Chỉ nhận địa chỉ hoặc chỉ nhận dữ liệu, hủy khi còn đọc trễ, chia hoặc xả | Đúng thứ tự ưu tiên. Chỉ hoàn tất giao dịch đã cam kết, không có ID cũ, ghi muộn hoặc kết quả cũ khi chạy lại |
| Đo | Lỗi đồng thời đổi pha, nhận lệnh ở cạnh trả thống kê, ép bộ đếm gần tràn | Mỗi cạnh bận thuộc đúng một pha, ghi BRAM tối đa một lần, trả đúng mẫu cũ, bão hòa U32 |

Thử reset tại từng pha, kể cả khi cổng đang chờ.

## Ca biên bổ sung

Các số mục dưới đây trỏ tới phần đánh số của đặc tả. Với điều kiện không
thể tạo tại cổng lệnh hợp lệ, kiểm ở cấp khối hoặc khi tạo cấu hình.
Không tính tiêm lỗi nội bộ là bằng chứng đã chạy đường lệnh hoàn chỉnh.

| Mã | Mục | Kích thích | Kết quả bắt buộc |
|---|---|---|---|
| CC01 | 4.4, 9.4 | Gắn mã riêng từng hàng và bước, chèn chu kỳ trống trước và sau `111`, kết thúc `011`. Đổi độ trễ cây và từng nguồn | Nhóm $g$ nạp P ở $f+D+g$, cùng chỉ số hai toán hạng. Xả tổng và nhãn cũ đúng một lần |
| CC02 | 5.8–5.9 | Gốc logits căn trang, vòng 21. Hủy sau chọn đoạn 64 byte, trước hoặc đúng nhịp cuối đoạn, trước chọn đoạn 128 byte | Chỉ gửi 64 byte dù địa chỉ bị chặn. Không đợi đủ 192 byte. Nhận phản hồi rồi vào ERROR với cả hai ngăn trống |
| CC03 | 5.9, 6.15 | Hủy khi đoạn hai đã chọn, đồng thời đang gom vòng sau. Chặn riêng địa chỉ, dữ liệu và phản hồi. Chạy lại bật rồi tắt logits | Hoàn tất cả hai đoạn, bỏ vòng dở. Dữ liệu chờ ổn định, không ghi thừa hoặc chờ ngăn cũ |
| CC04 | 6.13, 9.7 | Hệ số tích khác nhau ở ba nhóm, dịch 20 và 27, xen gate với up, đổi giữa chung và tách qua các lượt | So từng làn với hệ số đúng kênh. Kiểm `prod_valid`, mã dịch 0 và 7 cùng cạnh `sat` |
| CC05 | 8.4, 9.2 | Cho chép nhận trước, sau hoặc cùng Q hay K đầu. Đổi thứ tự Q đủ và KV đủ, kể cả đồng thời | Không phát lặp. Mở cờ đúng một lần, chỉ phát QK từ cạnh sau khi đủ cả hai |
| CC06 | 8.4 | Đảo thứ tự ghi và tổng, thử cùng cạnh ở embedding, O và down. Gây hủy trùng xác nhận cuối | Đủ cặp mới đi tiếp. Cờ đã dùng hoặc bị hủy không sang nhóm mới. Bắt lỗi xung trùng bằng assertion |
| CC07 | 8.3, 9.2 | DMA xong sớm trước HEAD, cùng hoặc sau argmax. Chặn token ra rồi nhận lệnh kế ở chu kỳ rỗi đầu | Chỉ một kết quả sau đủ hai xác nhận. ID ổn định, cập nhật cache đúng cạnh, không dùng cờ cũ |
| CC08 | 3.1, 5.6 | Theo dõi mọi chỉ số khối toàn cục, đặt lỗi lần lượt trong và sau 2.242 vị trí đầu | Lượt tốt truyền 3.072 từ, ghi đúng 2.084 từ, xong ở 3.071. Lỗi ở đệm cũng vô hiệu model |
| CC09 | 2.5, 6.10 | Kiểm mọi bảng bằng FP64 từ scale chuẩn, thay riêng ô 0 hoặc scale làm mã ở 128 khác 0 | Công cụ từ chối bảng sai. RTL với bảng hợp lệ tra đúng 127 và trả 0 ở 128, 255 |
| CC10 | 2.4 | Thử tích cực đại $(-2048)(-128)$ với 1.536 phần tử. Kiểm cận cấu hình giả lập $K=2.047,2.048$ | Tổng thật 402.653.184. Cận S30 qua tại 2.047 và bị từ chối tại 2.048 |
| CC11 | 2.5, 6.3 | Tiêm số dịch xả 17, 18, 33, 34 và tích FFN 19, 20, 27, 28 | Công cụ từ chối ngoài miền. Kiểm mã dịch sau chặn lần lượt 0, 0, 15, 15 và 0, 0, 7, 7. Lịch không đổi |
| CC12 | 9.5 | FIFO xả sâu 64 và 128. Đọc trước qua cột 63, thay đầu, thử ghi khi chưa có từ chưa đọc | So hàng đợi tham chiếu sau từng cạnh, không đọc từ vừa ghi. Chỉ tái dùng ngăn từ cạnh sau lấy cột 63 |
| CC13 | 9.6 | Quét độ sâu E và embedding quanh độ trễ cộng 2. Với 32 mục, thử các cặp độ trễ (PV, QK) bằng (30,31), (30,32), (31,32) | Chấp nhận đúng cận, từ chối cấu hình vi phạm. Với đích luôn nhận, không hụt nhịp vì hết chỗ ở cận hợp lệ |
| CC14 | 6.11 | Ba làn cùng mã −32.768, tổng cũ khác 0, cập nhật cùng ô cách 6 chu kỳ với `SUM_LAT=6` | Đóng góp 3.221.225.472, mở 0 trước cộng, dùng tổng mới nhất. Xung xong chỉ tại ghi thật |
| CC15 | 3.2, 9.4 | Điền Q theo head phân biệt ở mọi chiều, token 0, 8, 9 và 511. Dùng K riêng từng nhóm | Làn $h$ của `act_q` đúng head $h$ và chiều vật lý, không hoán vị hai lần |
| CC16 | 6.3, 9.7 | Thay độ trễ đọc hệ số, xen chu kỳ trống, đổi chủ và hủy khi phản hồi đang tới | Trả đúng chủ và bank. Chép đúng 25 hệ số và 288 từ mũ. Không mở layer hoặc trả nửa từ phản hồi bị hủy |
| CC17 | 6.10 | Hàng một key rồi hàng dài, chia chậm, giữ PV cột 63, sau đó cho tiếp tục | Tổng gồm key cuối. Chín cặp đúng head chỉ hợp lệ sau kết quả cuối. Cột 63 vẫn dùng cặp cũ khi thanh ghi được tái sử dụng |
| CC18 | 8.2 | Với địa chỉ 28 và 31 bit, thử cuối vùng đúng giới hạn, vượt một trang và đặt bit 63 của địa chỉ mục. Thử cộng tràn U64 | Nhận trường hợp vừa khít nếu các điều kiện khác đúng. Không cắt bit cao để nhận nhầm, không phát DMA theo bảng sai |
| CC19 | 10.3 | Hủy trùng chặn xả hoặc đầy W và bắt tay bộ nhớ. Kéo dài DRAIN, thử cả phản hồi lỗi thứ hai | Chỉ số 1…7, 12, 13 đứng từ cạnh hủy. Chỉ số 8…11 vẫn theo cổng. Giữ lỗi đầu, tổng pha bằng busy khi không tràn |
| CC20 | 5.4, 7.1 | Decode theo mục 7.1.3 với $L=1,63,64,65,511,512$, thay độ trễ và nhịp cấp W theo S2. Chạy thêm ca chờ vượt S2 | Tách chờ nguồn, đo từng khoảng giữa các `w_take`, đỉnh số khe và `w_full`. Đối chiếu mọi ngân sách mục 7.1.3, gồm V tới O tối đa 1.728 cạnh trong điều kiện quy định. Ngoài S2 vẫn kiểm đúng dữ liệu và tiến độ sau nhả chặn |
