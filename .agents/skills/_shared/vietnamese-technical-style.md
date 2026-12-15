# Văn phong kỹ thuật tiếng Việt

Quy tắc chung cho đặc tả, báo cáo và slide. Quy tắc riêng của từng loại tài
liệu nằm trong skill tương ứng và được ưu tiên khi khác với file này.

## Câu và đoạn

- Viết câu đủ ý: khối hoặc người nào, làm gì, với đối tượng nào, trong điều
  kiện nào. Câu không có chủ thể chỉ dùng khi chủ thể vừa được nêu ngay trước đó.
- Viết tiếng Việt tự nhiên. Không dịch từng chữ từ tiếng Anh và không bỏ từ nối
  đến mức người đọc phải tự suy ra quan hệ giữa các ý.
- Mỗi câu nêu một quy tắc hoặc một ý. Tách câu chứa nhiều điều kiện thành danh
  sách, mỗi mục một điều kiện hoặc một bước.
- Bỏ câu thừa, ý lặp và tham chiếu chỉ để nhắc nhở. Rút gọn bằng cách bỏ ý
  thừa, không bằng cách cắt chủ ngữ, điều kiện hay từ nối.
- Nói rõ mức bắt buộc: "phải", "không được", "được phép", "có thể".

| Cụt, khó hiểu | Đủ ý |
|---|---|
| Giữ `valid` tới khi nhận | Bên phát giữ `valid` bằng 1 cho tới khi bên nhận đặt `ready` bằng 1 |
| Trả ngăn khi lấy cột 63 | FIFO trả ngăn sau khi khối hậu xử lý lấy xong cột 63 |
| Dùng trạng thái trước cạnh | Điều kiện được xét theo trạng thái ngay trước cạnh lên của `clk` |

## Thuật ngữ

- Dùng thuật ngữ phổ biến trong ngành và một tên duy nhất cho mỗi khái niệm.
- Giữ tiếng Anh khi bản dịch khó hiểu hoặc không ai dùng, ví dụ pipeline,
  handshake, deadlock, clock enable. Nếu dùng từ tiếng Việt ít gặp, kèm từ tiếng
  Anh ở lần đầu, ví dụ "nắn lệch (deskew)".
- Định nghĩa ký hiệu và thuật ngữ riêng ở nơi dùng đầu tiên. Tránh một từ mang
  hai nghĩa trong cùng đoạn, ví dụ "cạnh" của xung nhịp và "cạnh" của mảng.

## Bảng và chú thích

- Chú thích bảng hoặc hình chỉ nói nội dung của nó và ký hiệu cần để đọc. Đưa
  quy tắc, điều kiện và giải thích ra phần thân bài.
- Nội dung ô bảng cũng phải đủ ý. Ô dài hơn vài câu thì chuyển thành đoạn văn
  hoặc danh sách.

## Khi biên tập nội dung có sẵn

- Giữ nguyên ý nghĩa kỹ thuật, công thức, số liệu, tên tín hiệu, điều kiện,
  ngoại lệ và mức bắt buộc. Không thêm chức năng hay quyết định mới.
- Nếu một câu có thể hiểu theo hai cách, tìm nơi định nghĩa chính thức. Nếu vẫn
  không rõ hoặc có mâu thuẫn, ghi lại riêng và báo người dùng, không tự chọn.
- Sau khi sửa, đối chiếu với bản trước: số liệu, công thức, tên trong dấu
  `` ` `` và số hàng bảng không được mất ngoài ý muốn.
- Tìm cả ý bị lặp. Khi gộp nhiều đoạn gốc vào một đoạn mới, xóa hết các đoạn gốc
  đó rồi đọc lại liền mạch cả mục, nhất là chỗ nối giữa phần mới và phần giữ lại.
