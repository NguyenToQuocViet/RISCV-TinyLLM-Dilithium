# Nguyên tắc trình bày cho người chưa theo dự án

Nguồn được tra cứu ngày 2026-11-01. Đây là hướng dẫn thiết kế bài nói và các
quy ước áp dụng cho báo cáo kỹ thuật; không phải quy định nộp bài của trường.
Mục tiêu là người nghe hiểu nhanh, đánh giá được bằng chứng và phản hồi đúng chỗ.

## Mạch nội dung và mức chi tiết

Chọn mục tiêu, đối tượng và thông điệp trung tâm trước khi làm slide. Bắt
đầu từ vấn đề người nghe quan tâm, dẫn vào công việc cụ thể, rồi nối kết quả
về ý nghĩa của nó. Chọn nội dung theo thông điệp và thời gian, không theo số
slide cố định. [MIT NSE — Structuring a Slide Presentation](https://mitcommlab.mit.edu/nse/commkit/structuring-a-slide-presentation/).

Với buổi báo cáo tiến độ của dự án này, dùng các câu hỏi sau để chọn nội dung;
đây là khung điều chỉnh được, không bắt buộc một câu hỏi tương ứng một slide:

1. Dự án giải quyết việc gì và vì sao đáng làm?
2. Phần đang báo cáo nằm ở đâu trong toàn hệ thống, đầu vào/đầu ra là gì?
3. Vướng mắc chính là gì, cách tiếp cận nào được chọn và vì sao?
4. Đã làm được gì, bằng chứng nào cho thấy điều đó, kết quả có ý nghĩa gì?
5. Giới hạn/rủi ro nào còn quan trọng, bước tiếp theo và phản hồi cần nhận là gì?

Buổi sau vẫn cần tái lập bối cảnh ngắn, rồi làm rõ điều thay đổi so với mốc
trước nếu có dữ liệu để đối chiếu. Không kể nhật ký công việc thay cho kết quả.
Nếu chưa có kết quả mới, có thể trình bày câu hỏi, phương án và kế hoạch kiểm
chứng; phải nói đúng trạng thái, không tạo một câu chuyện thành công giả.

Mỗi slide nội dung nên có một thông điệp; tiêu đề truyền đạt ý chính, phần
thân cung cấp hình/bằng chứng hỗ trợ. Chi tiết thứ yếu đặt ở ghi chú. Đây là
cách áp dụng assertion–evidence, không phải lệnh cấm mọi danh sách hoặc bảng.
[Penn State — Assertion-Evidence Approach](https://writing.engr.psu.edu/assertion_evidence_EA.html).

## Chọn cách minh họa

| Cần người nghe hiểu | Cách thể hiện phù hợp |
| --- | --- |
| Vị trí của một khối trong hệ thống | Sơ đồ tổng quan, tô vùng đang xét; giữ nhãn các khối chính. |
| Luồng dữ liệu hoặc trình tự xử lý | Sơ đồ luồng/sequence, đầu vào → biến đổi → đầu ra; nhãn trên mũi tên khi cần. |
| Cơ chế khó hình dung | Ví dụ nhỏ hoặc hình từng bước, sau đó mới khái quát. |
| So sánh vài phương án | Biểu đồ cột/điểm hoặc bảng ngắn, cùng metric và điều kiện. |
| Xu hướng theo thời gian hoặc tham số | Đồ thị đường với trục và miền giá trị rõ; điểm nào đo thì thể hiện đúng. |
| Đánh đổi giữa hai chỉ tiêu | Scatter plot, chỉ rõ chiều tốt hơn và các ràng buộc. |
| Kết quả chạy trên thiết bị | Ảnh/demo hoặc waveform thật có chú thích vùng chứng minh nhận định. |
| Tiến độ và bước tiếp theo | Mốc công việc theo đầu ra/tiêu chí hoàn thành, trạng thái và phụ thuộc chính. |

Bảng này là gợi ý thực hành của workflow. Hình phải tập trung vào thông điệp,
bằng chứng liên quan và khả năng đọc của đối tượng; một sơ đồ giới thiệu có
thể dùng để giải thích khái niệm thay vì chứng minh kết quả thực nghiệm.
[MIT EECS — Figure Design](https://mitcommlab.mit.edu/eecs/commkit/figure-design/).

## Thiết kế ít chữ, dễ nhìn

- Chọn một điểm nhìn chính, bố trí nhóm liên quan gần nhau và để khoảng
  trắng phân tách. Chỉ giữ chi tiết phục vụ thông điệp; điều chỉnh hình lấy
  từ paper thay vì bê nguyên nhiều panel và nhãn quá nhỏ. Tên viết tắt cần
  được giải thích trước khi dùng. [MIT AeroAstro — Slide Design](https://mitcommlab.mit.edu/aeroastro/commkit/slide-design/).
- Màu có vai trò nhất quán; kết hợp nhãn, hình dạng hoặc nét để phân biệt,
  nhất là trạng thái đạt/chưa đạt. Chữ, nhãn trục và đường vẽ phải đọc được
  từ xa, tương phản đủ với nền. Không lấy một con số point-size của PowerPoint
  áp nguyên vào canvas Beamer; kiểm tra trên trang đã render và màn hình đích.
- Giữ nền, logo và footer nằm sau nội dung về mức nổi bật. Tránh ảnh trang trí,
  hiệu ứng chuyển cảnh hoặc nhiều điểm nhấn cùng cạnh tranh sự chú ý.
- Không dùng “6 dòng × 6 từ”, tỷ lệ hình/chữ hay “mỗi phút một slide” làm tiêu
  chí đạt. Kiểm tra bằng việc người nghe có nhìn, hiểu và theo kịp trong thời
  lượng đó không. Các con số bố cục chỉ có thể là gợi ý ban đầu.

Hạn chế chữ để người nghe có thể vừa nhìn vừa nghe; dùng font rõ, hình đủ lớn,
tương phản tốt và chuyển động có mục đích. Khi tập nói, mô tả điểm cần nhìn
thay vì chỉ nói “như trên hình”. [W3C WAI — Accessible Presentations](https://www.w3.org/WAI/teach-advocate/accessible-presentations/#preparing-slides-and-projected-material).

## Biểu đồ phải trung thực và đọc được

- Ghi đại lượng, đơn vị, chiều tốt hơn, baseline và điều kiện so sánh cần thiết.
  Đặt nhãn/annotation ngay chỗ cần chú ý; làm mờ phần phụ thay vì tô đậm mọi thứ.
  Nếu có error bar hoặc tổng hợp nhiều lần chạy, giải thích ý nghĩa và cỡ mẫu.
- Biểu đồ cột biểu diễn giá trị bằng chiều dài nên bắt đầu trục số từ 0.
  Đồ thị đường/điểm có thể thu miền trục khi cần nhưng phải ghi rõ thang đo;
  dùng cùng thang cho các hình so sánh trực tiếp. Tránh trục đôi khó diễn giải.
  [ONS — Axes and gridlines](https://service-manual.ons.gov.uk/data-visualisation/guidance/axes-and-gridlines).
- Sinh biểu đồ từ dữ liệu thực; giữ đúng ý nghĩa khi lược bớt đường hoặc panel.
  Dẫn đến nguồn số liệu/cấu hình; không dùng ảnh AI tạo thay cho dữ liệu đo.
  Nêu rõ ước lượng, kết quả software selection hay số đo phần cứng. Các nhãn
  này là điều kiện hiểu kết quả, không được giấu hết trong slide dự phòng.

## Lời nói, hỏi đáp và kết thúc

Slide hỗ trợ người nói, nên ghi chú chứa ý giải thích và câu chuyển, không
phải văn bản đọc nguyên trang. Tập nói có bấm giờ, kiểm tra chỗ cần dừng để
giải thích hình. Chuẩn bị slide dự phòng cho các câu hỏi kỹ thuật có khả năng
xuất hiện. [MIT EECS — Slide Presentation](https://mitcommlab.mit.edu/eecs/commkit/slideshow/).

Trước trang cảm ơn của template, kết bằng kết quả/giới hạn quan trọng, bước
tiếp theo và phản hồi mong muốn. Nếu bị rút thời gian, vẫn giữ được chuỗi
vấn đề → bằng chứng chính → kết luận. Cần giữ một kết luận ngắn có thể quay
lại khi hỏi đáp; không cần thêm nhiều phiên bản deck cho mọi tình huống.
