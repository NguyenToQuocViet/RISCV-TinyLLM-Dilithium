---
name: academic-report
description: Lập đề cương, viết, biên tập hoặc phản biện báo cáo học thuật kỹ thuật, đồ án và luận văn từ template LaTeX cùng tài liệu và kết quả nghiên cứu. Dùng cho yêu cầu viết report, chương luận văn hoặc rà soát học thuật; không thay thế quy trình chạy thí nghiệm hay phát triển RTL/phần mềm.
---

# Viết báo cáo học thuật kỹ thuật

Biến tài liệu và bằng chứng nghiên cứu thành một lập luận có thể kiểm tra.
Đọc [quy tắc học thuật](references/academic-writing.md) khi lập đề cương,
viết nội dung hoặc review học thuật; không cần đọc khi chỉ sửa định dạng LaTeX.
Khi viết hoặc biên tập tiếng Việt, áp dụng thêm [văn phong kỹ thuật tiếng
Việt](../_shared/vietnamese-technical-style.md). Với báo cáo, ưu tiên đoạn văn
có mạch lập luận; chỉ tách thành danh sách khi nội dung là các bước hoặc điều
kiện song song.

## 1. Xác định đầu vào

- Với báo cáo của repo này, tự đọc [AGENTS.md của report](../../../src/tinyllm/docs/report/AGENTS.md)
  cùng hướng dẫn cha chưa nạp trong phiên, README của template và bản thảo
  hiện tại, kể cả khi phiên bắt đầu tại root. Dùng thư mục report mặc định
  theo TinyLLM guide trừ khi người dùng chỉ định nơi khác. Tuân thủ quy
  trình làm việc của workspace.
- Xác định loại báo cáo, người đọc, mục tiêu/câu hỏi nghiên cứu, phạm vi chương
  được giao, ngôn ngữ, quy định nộp bài, giới hạn độ dài và đầu ra cần bàn giao.
  Tận dụng thông tin đã có; chỉ hỏi điểm thiếu làm thay đổi nội dung hoặc cấu trúc.
- Quy định của đơn vị nhận báo cáo/giảng viên và rubric đã cung cấp chi phối
  hình thức. Không biến một template, hướng dẫn của trường khác hoặc thông lệ
  journal thành quy định bắt buộc của luận văn này.

## 2. Lập đề cương và nối với bằng chứng

Với báo cáo mới hoặc tái cấu trúc lớn, lập một kế hoạch ngắn tại vị trí do
hướng dẫn cục bộ chỉ định. Với chỉnh sửa nhỏ, dùng đề cương hiện có và giữ
phạm vi cục bộ; không tạo thêm kế hoạch chỉ để sửa một đoạn văn.

Mỗi chương cần có mục đích, các luận điểm chính, nguồn hoặc kết quả hỗ trợ,
và khoảng trống còn cần xử lý. Sắp xếp theo mạch vấn đề → phương pháp →
bằng chứng → ý nghĩa; không mặc định chép cây thư mục source thành mục lục.
Phân biệt đóng góp thiết kế/hiện thực/đánh giá với tuyên bố tính mới khoa học.

- Với nghiên cứu liên quan, mở và đọc nguồn gốc trước khi dùng để hỗ trợ
  luận điểm. Ưu tiên paper gốc, tiêu chuẩn và tài liệu chính thức. Nếu chỉ đọc
  được abstract, giới hạn nhận định ở thông tin abstract thực sự xác nhận.
- Với dự án, phân biệt yêu cầu, đề xuất, thiết kế được chấp nhận, mã hiện có
  và kết quả đã kiểm chứng. Kế hoạch không chứng minh việc đã hoàn thành;
  mã nguồn không tự chứng minh hiệu năng hoặc tính đúng đắn.
- Với số liệu, truy đến artifact, cấu hình và điều kiện đo hiện có. Tính lại
  tỷ lệ/tổng hợp được dùng trong báo cáo; nêu công thức, đơn vị và mẫu số.
  Không chạy lại cả campaign chỉ để xác minh nguồn đã cố định và kiểm tra.
- Khi thiếu nguồn hoặc phép đo, ghi rõ khoảng trống trong kế hoạch; nếu cần
  bản nháp, đánh dấu bằng comment LaTeX `% TODO: ...` hoặc diễn đạt rõ giới hạn.
  Không điền số liệu, citation, thành tích hay bằng chứng tưởng tượng.

## 3. Viết theo đơn vị có thể review

- Viết chương/mục được giao và cập nhật bibliography, hình, cross-reference
  liên quan trong cùng lượt. Không tự mở rộng sang toàn bộ bản thảo.
- Mỗi đoạn phát triển một ý: nhận định, căn cứ, phân tích và liên hệ với câu
  hỏi nghiên cứu khi cần. Dùng văn xuôi cho lập luận; dùng bảng/danh sách khi
  giúp so sánh hoặc mô tả các bước. Tránh văn phong quảng bá và khẳng định tuyệt đối.
- Đặt citation sát nhận định vay mượn; phân biệt công trình của nhóm với nguồn
  được kế thừa. Không xem AI là nguồn xác thực kiến thức hoặc kết quả.
- Giữ thống nhất thuật ngữ, ký hiệu, tên cấu hình và trạng thái hoàn thành.
  Viết rõ giả định, điều kiện áp dụng, sai số và giới hạn khái quát hóa.
- Hoàn thiện tóm tắt và kết luận sau khi nội dung chính ổn định. Nếu viết trước,
  xác định đó là bản nháp; khi hoàn thiện chỉ giữ kết quả đã được trình bày trong thân bài.

## 4. Rà soát và bàn giao

Kiểm tra theo thứ tự để tránh chỉ trau chuốt câu chữ trên lập luận còn sai:

1. **Nội dung:** câu hỏi/mục tiêu có được trả lời, đóng góp có căn cứ, các
   chương có cùng một mạch lập luận và phân biệt kết quả với diễn giải không?
2. **Bằng chứng:** citation có hỗ trợ đúng nhận định, số liệu có đúng điều
   kiện so sánh, tính toán có đúng, kết luận có vượt phạm vi kiểm chứng không?
3. **Diễn đạt:** thuật ngữ/ký hiệu có nhất quán, câu có rõ chủ thể và điều kiện,
   có thể bỏ phần lặp hoặc nền tảng không phục vụ mục tiêu không?
4. **Xuất bản:** khi sửa LaTeX/BibTeX/hình hoặc chuẩn bị PDF, build bằng lệnh
   cục bộ, kiểm tra log và các trang bị ảnh hưởng. Kiểm tra toàn PDF ở lượt
   hoàn thiện. Build thành công không phải kết luận đạt chất lượng học thuật.

Với review-only, trả findings theo mức ảnh hưởng, vị trí, bằng chứng và cách
sửa; không tự viết lại bản thảo. Với tác vụ viết, sửa lỗi trong phạm vi được
giao rồi báo ngắn gọn phần đã đổi, kiểm tra đã chạy và khoảng trống còn lại.
Không tuyên bố review độc lập nếu chỉ tự rà soát; không xem bản nháp là bản
sẵn sàng nộp khi còn thiếu bằng chứng hoặc kiểm tra bắt buộc.
