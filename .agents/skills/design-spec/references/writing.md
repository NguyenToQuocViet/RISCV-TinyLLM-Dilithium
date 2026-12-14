# Viết đặc tả để hiện thực và kiểm tra RTL

## Chọn nội dung

Người viết RTL phải xác định được đầu ra, trạng thái kế tiếp và thời điểm
cập nhật từ đặc tả và các mục được dẫn. Người rà soát phải tìm được quy tắc
đó mà không cần đọc lịch sử thiết kế.

- Đi thẳng từ tên phần đến mục kỹ thuật đầu tiên. Bỏ lời dẫn, mục đích,
  tóm tắt đầu phần, kết luận nhắc lại và đề mục trống. Giữ một câu định vị
  nếu thiếu nó người đọc dễ nhầm phạm vi hay cách đánh chỉ số.
- Mỗi quy tắc có một nơi định nghĩa. Đặt quy tắc chung ở giao diện hoặc
  khối sở hữu nó. Tại nơi dùng, chỉ nêu hệ quả riêng, điều kiện khác biệt
  và trỏ đúng mục cần tra. Có thể nhắc lại đơn vị, dấu, mốc chu kỳ hay
  điều kiện biên ngay cạnh công thức nếu bỏ đi dễ áp dụng sai.
- Giữ ràng buộc và hệ quả có thể kiểm tra. Đưa lý do lựa chọn, so sánh
  phương án, phép tính khảo sát và lịch sử sang ghi chú thiết kế liên quan.
  Dùng lại ghi chú sẵn có nếu đã đủ. Chỉ dẫn tới ghi chú từ README.
  Nếu một lập luận chứa điều kiện bắt buộc, tách điều kiện đó ra trước.
  Ví dụ, giữ quy tắc dành đủ chỗ cho cả phản hồi trước khi phát yêu cầu
  đọc. Cách chọn dung lượng dự phòng thuộc ghi chú.
- Viết tiếng Việt tự nhiên. Nêu rõ khối nào làm gì, khi nào, trên dữ liệu
  nào. Tách các nhánh điều kiện phức tạp. Dùng tên tín hiệu và thuật ngữ
  chuẩn nhất quán. Giải thích khái niệm riêng khi giới thiệu, dùng phụ lục
  để tra cứu. Tránh định nghĩa lại mỗi lần sang phần mới.
- Dùng bảng cho các trường cùng cấu trúc, danh sách cho trình tự, công thức
  cho quan hệ chỉ số. Đừng kể lại từng hàng bảng hay từng mũi tên trong hình.
  Giữ ví dụ ngắn có kết quả tự kiểm được khi nó phân biệt hai cách hiểu,
  như làm tròn số âm hoặc qua ranh giới bộ nhớ.

## Rà độ đầy đủ

Dùng các câu hỏi dưới đây để kiểm tra nội dung áp dụng cho khối, kể cả
phần đã định nghĩa ở nơi khác. Không biến danh sách thành mẫu mục bắt buộc.

| Phạm vi | Điều người viết RTL phải xác định được |
|---|---|
| Chức năng và cấu hình | Khối nhận gì, trả gì, nối với ai, tham số nào cố định lúc tổng hợp hay nhận lúc chạy, tên, ký hiệu, đơn vị, giá trị của model đích và miền hợp lệ |
| Giao diện | Tên, hướng, độ rộng, dấu, miền xung nhịp, mã hóa, thứ tự dữ liệu và điều kiện chuyển trên từng cổng |
| Điều khiển | Cạnh lấy mẫu, trạng thái hoặc tầng pipeline, độ trễ tính từ đâu, tốc độ nhận và xuất, thứ tự ưu tiên khi sự kiện trùng nhau, phần nào giữ hay vẫn chạy khi bị chặn |
| Bộ nhớ | Dung lượng, loại tài nguyên, cổng, bank, đơn vị địa chỉ, ánh xạ bit, căn lề, đệm, quyền đọc/ghi, giữ chỗ và xử lý xung đột |
| Số học | Công thức, miền mã, dấu, độ rộng và cận từng bước, mở rộng, thứ tự làm tròn, thu hẹp, bão hòa, tràn số, mặt nạ và phần tử cuối |
| Reset và lỗi | Trạng thái sau reset, dữ liệu giữ lại hay mất hiệu lực, lỗi và mã báo, giao dịch đang chờ, điều kiện dừng và khôi phục |
| Kiểm chứng và chi phí | Điểm quan sát, bộ đếm, assertion, ca biên, kết quả đối chiếu golden kể cả khi gộp phép, ước tính tài nguyên và thời gian nếu thuộc phạm vi |

Thử lần theo một giao dịch bình thường và một ca biên qua các mục liên quan.
Nếu hai cách hiện thực vẫn có thể cho kết quả khác nhau, xác định chỗ thiếu
hoặc mâu thuẫn. Đánh dấu điều chưa quyết trong bản nháp, không tự chọn.

Khi rút gọn, đối chiếu với **bản làm việc trước khi sửa**. Với mỗi đoạn bỏ,
xác nhận quy tắc còn ở đâu, kể cả quy tắc chỉ xuất hiện trong ví dụ, chú
thích hoặc lý do. So lại bảng cổng, công thức, giá trị, từ chỉ mức bắt buộc,
ngoại lệ, đánh dấu và liên kết hai chiều. Không lấy độ dài làm tiêu chí
thay cho các kiểm tra này.

## Nguồn và trạng thái

- Nêu nguồn một lần cho nhóm số liệu cùng nguồn. Ghi kết quả suy ra kèm
  công thức, số đo kèm điều kiện, lệnh và ngày đo. Phân biệt ước tính,
  giả định, giới hạn bắt buộc và đề xuất. Không dùng từ mơ hồ để quy định
  hành vi đã chốt.
- Đưa đủ quy tắc số học cần cho RTL vào đặc tả. Ghi phiên bản ở mục số học
  và ghi “(numerical contract)” cho nhóm quy tắc quan trọng lấy từ đó.
  Không dẫn đường dẫn hay số mục của contract.
- Nội dung kỹ thuật chỉ dẫn mục khác trong đặc tả và tài liệu kỹ thuật
  bên ngoài khi cần. Không đưa tài liệu quản lý, tiến độ, mã quyết định,
  ghi chú hay báo cáo thí nghiệm vào nội dung này. Riêng đánh dấu `Mở` và
  `Đề xuất` được trỏ tới sườn hoặc ghi chú.

| Đánh dấu | Ý nghĩa |
|---|---|
| `> **Mở:** …` | Câu hỏi chưa quyết, kèm phương án nếu có |
| `> **Đề xuất:** …` | Phương án chờ người dùng quyết |
| `> **Hỏi:** …` | Câu hỏi của người rà soát |
| `> **Sửa:** …` | Yêu cầu sửa tại chỗ |

## Markdown cho VS Code và pandoc

```markdown
---
trang_thai: nháp
ngay_chot:
---

# Phần N. Tên phần

## N.1. Tên mục kỹ thuật
```

- Đánh số tay tối đa ba cấp. Giữ số và đích liên kết đang được dùng.
  Liên kết tới mục cụ thể như `[mục 3.2](03-du-lieu-bo-nho.md#32-bộ-nhớ-trên-chip)`.
- Chừa dòng trống hai bên bảng, khối mã và công thức `$$…$$`. Chú thích
  bảng `: Chú thích` cách bảng một dòng trống. Viết `$…$` sát dấu đô la.
- Đặt `![Chú thích](figures/build/ten.svg)` thành đoạn riêng. Không dùng HTML thô.
