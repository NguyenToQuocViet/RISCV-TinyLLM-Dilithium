---
name: academic-slides
description: Lập storyboard, tạo, chỉnh sửa và review slide báo cáo nghiên cứu, đồ án hoặc tiến độ cho giảng viên và cấp trên chưa theo dự án từ đầu. Dùng khi cần bài trình bày ngắn, ít chữ, nhiều sơ đồ và biểu đồ có bằng chứng; không dùng thay workflow viết báo cáo dài hoặc chạy thí nghiệm.
---

# Slide báo cáo kỹ thuật dễ theo dõi

Tạo bài nói có mạch lập luận, giúp người nghe hiểu vấn đề, giải pháp, bằng
chứng và việc cần làm tiếp trong thời gian được giao. Đọc
[nguyên tắc trình bày](references/presentation-design.md) khi lập storyboard,
thiết kế nội dung hoặc review; sửa định dạng cục bộ không cần nạp toàn bộ hướng dẫn.
Khi viết tiếng Việt, áp dụng thêm [văn phong kỹ thuật tiếng
Việt](../_shared/vietnamese-technical-style.md) cho tiêu đề, chú thích và ghi chú
lời nói. Nhãn trong hình và điểm cần nhớ trên slide được viết thành cụm ngắn,
miễn là không gây hiểu nhầm.

## 1. Chốt brief

Với slide của repo này, tự đọc [AGENTS.md của slides](../../../src/tinyllm/docs/slides/AGENTS.md)
cùng hướng dẫn cha chưa nạp trong phiên, README của template và bản slide
hiện tại, kể cả khi phiên bắt đầu tại root. Dùng thư mục slides mặc định
theo TinyLLM guide trừ khi người dùng chỉ định nơi khác.
Xác định mục đích buổi báo cáo, người nghe biết gì về dự án,
thời gian nói và hỏi đáp, ngôn ngữ, nguồn/kết quả được dùng, cùng điều
muốn người nghe nhớ hoặc phản hồi. Tận dụng thông tin đã có; chỉ hỏi phần
thiếu ảnh hưởng đáng kể tới lựa chọn nội dung.

Với giảng viên/cấp trên chưa theo dự án, mặc định họ có chuyên môn nhưng
thiếu bối cảnh dự án. Giải thích mục tiêu và vị trí phần việc trước khi đi
vào thiết kế hoặc kết quả. Không yêu cầu họ nhớ các buổi báo cáo trước.

## 2. Lập storyboard từ thông điệp và bằng chứng

Với deck mới hoặc thay đổi lớn, dùng một kế hoạch tại vị trí hướng dẫn cục
bộ chỉ định; với sửa nhỏ, cập nhật kế hoạch hiện có nếu cần. Mỗi slide ghi
thông điệp, hình định dùng, nguồn bằng chứng, ý nói/chuyển ý và thời lượng
dự kiến; đánh dấu phần chính và dự phòng. Không tạo thêm bản ghi riêng cho
cùng thông tin. Nếu chỉ được giao lập đề cương, dừng ở storyboard.

- Xác định thông điệp trung tâm trước khi chọn slide. Sắp xếp mạch: vấn đề
  và mục tiêu → vị trí giải pháp → kết quả/bằng chứng → ý nghĩa, giới hạn và
  bước tiếp theo hoặc phản hồi cần nhận. Điều chỉnh theo mục đích buổi họp.
- Sau phần định vị ngắn, báo sớm trạng thái/kết quả chính và điều cần góp ý;
  dùng phần thân để giải thích bằng chứng, giúp người nghe ít thời gian vẫn
  nắm được trọng tâm.
- Đặt tiêu đề nội dung thành câu nêu ý chính trong phạm vi bằng chứng.
  Đọc nối các tiêu đề để kiểm tra mạch chuyện trước khi dựng hình.
- Giữ nền tảng cần thiết để hiểu kết quả; đưa công thức dài, bảng đầy đủ,
  cấu hình chi tiết và nhánh phụ sang slide dự phòng. Giữ điều kiện/giới hạn
  làm thay đổi cách hiểu ngay cạnh kết quả trong phần chính.
- Phân bổ thời gian theo độ khó, kể cả trang chuyển phần và overlay. Không
  dùng số slide hoặc số từ như chứng nhận rằng bài nói vừa giờ.

## 3. Dựng slide bằng hình có nhiệm vụ rõ

Ưu tiên một hình/sơ đồ/biểu đồ trung tâm cho mỗi thông điệp cần minh họa;
chữ dùng cho tiêu đề, nhãn, chú thích và điểm cần nhớ. Chọn cách thể hiện theo
câu hỏi cần trả lời trong hướng dẫn tham khảo. Không thay đoạn văn dài bằng
một mạng lưới các hộp vẫn chứa nguyên lượng chữ đó.

- Vẽ sơ đồ bằng công cụ vector/code phù hợp template; sinh đồ thị định lượng
  từ dữ liệu bằng công cụ vẽ. Giữ nguồn chỉnh sửa hoặc cách sinh khi cần tái
  tạo. Ảnh minh họa không thay thế dữ liệu, waveform hoặc ảnh phần cứng thật.
- Giới thiệu cách đọc hình mới trước khi yêu cầu người nghe suy luận từ nó.
  Dẫn mắt bằng nhãn trực tiếp, nhóm, khoảng trắng và điểm nhấn có chọn lọc;
  giữ cùng tên, màu và hướng luồng cho cùng thành phần xuyên suốt deck.
- Với sơ đồ phức tạp, đi từ tổng thể tới vùng đang xét; giữ dấu chỉ vị trí.
  Chỉ dùng overlay khi việc hiện từng bước giúp hiểu cơ chế hoặc thứ tự.
- Số liệu, citation và trạng thái phải truy được về nguồn. Phân biệt kết quả
  phần mềm, mô phỏng RTL, synthesis và đo board; ghi rõ ước lượng/đề xuất nếu
  chưa đo. Không bịa hình, số liệu hay tuyên bố hoàn thành để làm đầy deck.
- Ghi nguồn ngắn, đọc được ở slide liên quan và thông tin đầy đủ ở phần tài
  liệu tham khảo. Chi tiết lời nói để trong ghi chú theo quy ước cục bộ;
  không chép nguyên kịch bản lên slide.

## 4. Kiểm tra từ góc nhìn người nghe

1. **Mạch chuyện:** chỉ đọc tiêu đề có hiểu vấn đề, lựa chọn, kết quả và ý
   nghĩa không? Có thuật ngữ, hình hoặc bước suy luận chưa được giới thiệu không?
2. **Bằng chứng:** hình có hỗ trợ đúng tiêu đề, số liệu/công thức có đúng,
   so sánh có cùng điều kiện, giới hạn quan trọng có hiện rõ không?
3. **Khả năng nhìn:** build theo template rồi xem từng trang và các bước
   overlay ở kích thước trình chiếu. Kiểm tra chữ/nhãn/trục, tương phản,
   hình bị cắt hoặc chồng lấn, placeholder và phần phụ lấn vào vùng nội dung.
   Giảm nội dung hoặc tách slide khi khó đọc; không thu nhỏ toàn trang để nhét vừa.
4. **Khả năng nói:** kiểm tra chuyển ý, thời lượng dự kiến, phần có thể lược
   khi thiếu giờ, câu kết và câu hỏi dự kiến. Đề xuất tập nói có bấm giờ;
   chỉ ghi thời gian thực tế khi có lần diễn tập được đo hoặc người dùng cung cấp.

Với tác vụ tạo deck, sửa vấn đề trong phạm vi được giao trước bàn giao.
Với review-only, trả findings theo slide, ảnh hưởng và đề xuất sửa. Báo rõ
đã kiểm tra nguồn, build, hình thức và thời gian đến mức nào; không gọi tự
rà soát là kiểm thử với người nghe độc lập hoặc ước tính là diễn tập thực tế.
