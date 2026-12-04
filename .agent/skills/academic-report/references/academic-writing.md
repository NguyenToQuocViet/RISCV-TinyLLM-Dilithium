# Quy tắc học thuật cho báo cáo kỹ thuật

Các nguồn dưới đây là hướng dẫn của trường đại học và IEEE, được tra cứu ngày
2026-11-01. Đây là cơ sở xây dựng quy ước viết, không phải quy chế nộp luận văn
của HCMUT. Các mục “Áp dụng cho báo cáo phần cứng/AI” là quy ước của workflow
này, suy ra từ nhu cầu kiểm chứng kỹ thuật của dự án.

## Cấu trúc theo chức năng

Luận văn STEM thường cần các chức năng sau; có thể ghép/tách chương hoặc lặp
phần phương pháp–kết quả–thảo luận cho nhiều nghiên cứu. Không áp đặt số chương
hay bắt buộc dùng nguyên tên IMRaD. [Monash — Thesis structures](https://www.monash.edu/student-academic-success/excel-at-writing/how-to-write/thesis-chapter/thesis-structures).

| Phần | Câu hỏi cần trả lời |
| --- | --- |
| Mở đầu | Vấn đề gì, vì sao cần giải quyết, mục tiêu và phạm vi nào? |
| Cơ sở và công trình liên quan | Cần nền tảng gì để hiểu lựa chọn thiết kế; nghiên cứu trước để lại khoảng trống nào? |
| Phương pháp/thiết kế/hiện thực | Làm gì, làm thế nào, vì sao chọn cách này, điều kiện nào để tái hiện? |
| Kết quả | Đã quan sát hoặc đo được gì theo protocol đã mô tả? |
| Thảo luận | Kết quả trả lời mục tiêu thế nào, khác nghiên cứu trước ở đâu, giới hạn nào ảnh hưởng cách hiểu? |
| Kết luận | Đóng góp đã chứng minh là gì và câu hỏi nào còn mở? |

Tóm tắt cần tự đủ nghĩa, nêu vấn đề, cách làm, kết quả chính và kết luận.
Hoàn thiện sau thân bài; thông thường không đặt citation hay hình/bảng trong
tóm tắt nếu đơn vị nhận không yêu cầu khác. Kết luận không đưa kết quả mới;
phụ lục chứa chi tiết cần tra cứu nhưng làm đứt mạch đọc nếu để trong thân bài.
[KU Leuven — Report writing: structure and content](https://eng.kuleuven.be/en/study/engineering-essentials/reporting/structure-content).

## Tổng quan và nguồn tham khảo

- Tổ chức tổng quan theo vấn đề, phương pháp hoặc trade-off; đối chiếu các
  nguồn với nhau để làm rõ điều đã biết, điểm bất đồng và khoảng trống.
  Chọn tài liệu theo mức liên quan; tránh chuỗi tóm tắt từng paper không có
  tổng hợp. [Monash — The process of writing a literature review](https://www.monash.edu/student-academic-success/excel-at-writing/how-to-write/literature-review/the-process-of-writing-a-literature-review).
- Trích dẫn cả khi diễn giải bằng lời mình, dùng lại ý tưởng/thuật toán,
  dữ liệu, hình hay bảng; ghi rõ hình tự vẽ, phỏng theo hay tái sử dụng.
  Trích nguyên văn phải có dấu hiệu nhận diện và nguồn. Không thêm citation
  không liên quan để tăng số lượng. Không bịa, sửa hoặc bỏ dữ liệu làm sai
  ý nghĩa nghiên cứu. [IEEE — Ethical Requirements](https://journals.ieeeauthorcenter.ieee.org/become-an-ieee-journal-author/publishing-ethics/ethical-requirements/).
- Khi tạo BibTeX, đối chiếu tác giả, tiêu đề, năm, venue, DOI/URL với trang
  gốc của tài liệu. Phân biệt preprint và bản xuất bản, giữ đúng phiên bản đã
  đọc; không tự đoán trường metadata còn thiếu. Citation tồn tại chưa đủ:
  nguồn phải thực sự hỗ trợ nhận định tại chỗ được trích.

## Diễn giải, văn phong và hình thức

- Phân biệt kết quả quan sát với diễn giải và khả năng còn giả định. Nêu mức
  chắc chắn tương xứng bằng chứng; thảo luận cả kết quả không ủng hộ giả thuyết
  và cách giải thích khác có cơ sở. Không dùng “chứng minh tối ưu”, “triệt tiêu
  hoàn toàn” hay “lần đầu” khi nghiên cứu chưa đủ để xác nhận. [Monash — Reporting and discussion thesis chapters](https://www.monash.edu/student-academic-success/excel-at-writing/how-to-write/thesis-chapter/reporting-and-discussion-thesis-chapters).
- Viết ngắn, rõ và chính xác; dùng ngôi chủ động hoặc bị động theo điều cần
  nhấn mạnh, không cấm ngôi thứ nhất một cách máy móc. Định nghĩa thuật ngữ và
  chữ viết tắt lần đầu; giữ cùng tên cho cùng khái niệm trong toàn báo cáo.
- Hình và caption phải giúp đọc hiểu kết quả: chỉ rõ đối tượng, thông điệp và
  điều kiện cần biết. Giữ văn bản quanh công thức đủ nghĩa và giải thích ký
  hiệu. Tránh quảng bá quá mức, mô tả đúng cả điểm yếu của phương pháp.
  [MIT — Foundations of Computer Vision, How to Write Papers](https://visionbook.mit.edu/how_to_write_papers.html).
- Dùng label/ref tự động; hình/bảng phải được gọi và giải thích trong nội
  dung. Trục có đại lượng, đơn vị, thang đo và legend; caption giải thích
  error bar, cỡ mẫu hoặc phép tổng hợp nếu có. Dùng số chữ số có nghĩa phù hợp
  độ chính xác phép đo; không làm nổi bật chênh lệch không có cơ sở đánh giá.
  Sinh biểu đồ định lượng từ dữ liệu bằng công cụ vẽ; không dùng ảnh AI tạo
  để thay thế đồ thị hoặc bằng chứng thực nghiệm.

## Áp dụng cho báo cáo phần cứng/AI

Đây là tiêu chí kiểm tra nội dung kỹ thuật, không phải yêu cầu chạy thêm mọi
phép thử dưới đây cho một tác vụ viết.

- **Phương pháp:** ghi model/checkpoint, workload/dữ liệu và cách chia tập,
  định dạng số, baseline, metric, điều kiện chạy và artifact đủ để tái hiện
  kết quả được dùng. Dẫn đến hồ sơ thí nghiệm hiện có cho chi tiết dài.
- **Chất lượng:** phân biệt calibration, selection và heldout; nói rõ dùng
  tập nào. Không gọi selection là đánh giá độc lập cuối cùng. Nếu chưa có
  đánh giá tổng quát hóa, giới hạn kết luận đúng phạm vi đã đo.
- **So sánh:** cùng metric, workload và điều kiện có thể so sánh; công bố
  khác biệt về precision, batch/context, clock, nền tảng và cấu hình có ảnh
  hưởng. Kết quả từ paper khác giữ nguyên điều kiện gốc; không coi là phép
  đo trực tiếp trên hệ thống của nhóm.
- **Phần cứng:** phân biệt mô hình phần mềm, mô phỏng RTL, synthesis,
  implementation/place-and-route và đo trên board. Ghi giai đoạn và điều kiện
  kèm area/timing/power. Không chuyển giảm số bit logic thành mức giảm DSP,
  silicon hoặc năng lượng đã đo; không xem timing sau synthesis là timing đã đóng.
- **Hiệu năng:** định nghĩa latency và throughput theo phạm vi đo, ví dụ
  kernel hay end-to-end, prefill hay decode; nêu phần truyền dữ liệu có được
  tính hay không. Speedup dùng cùng phạm vi và mẫu số. Với công thức ước lượng,
  nêu giả định và gọi rõ là ước lượng.
- **Đóng góp:** ablation hoặc đối chứng thích hợp hỗ trợ nhận định rằng một
  cơ chế mang lại cải thiện. Nếu chưa có, mô tả lợi ích dự kiến dưới dạng giả
  thuyết và nêu bằng chứng còn thiếu; không suy ra quan hệ nhân quả từ một
  kết quả tổng hợp.

