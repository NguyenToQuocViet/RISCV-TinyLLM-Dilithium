---
name: technical-note-pdf
description: Tạo PDF ghi chú kỹ thuật ngắn, dễ đọc và dễ tra cứu từ Markdown để giải thích một kỹ thuật, thuật toán, quyết định thiết kế hoặc kết quả cho người dùng. Dùng khi người dùng muốn giải thích/hướng dẫn kỹ thuật dưới dạng PDF hoặc "ghi chú để đọc lại"; không dùng cho báo cáo học thuật (academic-report) hay slide (academic-slides).
---

# Ghi chú kỹ thuật dạng PDF

Mục tiêu: một PDF ngắn để người dùng đọc hiểu và tra cứu lại, không phải
báo cáo trang trọng. Không trang bìa, tóm tắt học thuật hay danh mục tài liệu
tham khảo trừ khi nội dung cần.

## Khi nào tạo

Chỉ tạo khi người dùng yêu cầu, hoặc khi họ đã đồng ý bạn đề xuất ghi lại
một giải thích quan trọng. Giải thích ngắn thì trả lời trực tiếp trong chat.

## Quy trình

1. Viết nguồn Markdown, một chủ đề một file, vào
   `src/tinyllm/docs/notes/<chu-de-ngan-gon>.md` trừ khi người dùng chỉ nơi khác.
   Chủ đề thuộc vùng khác thì dùng thư mục notes tương ứng nếu có; không tạo
   thư mục mới trong `docs/` gốc. Kiểm tra file đã tồn tại trước khi ghi đè.
2. Biên dịch: `.agents/skills/technical-note-pdf/scripts/build_note_pdf.sh <file.md>`
   Kết quả là PDF cùng tên, cạnh file nguồn. Cần `pandoc` (~/.local/bin) và `xelatex`.
3. Kiểm tra: đếm số trang (≤ 10); mở PDF (hoặc chuyển trang đầu thành ảnh) để xem công thức, bảng,
   code không bị tràn lề hay lỗi font. Sửa Markdown rồi build lại.
4. Báo cho người dùng đường dẫn PDF và một câu về nội dung. Không commit.

## Cách viết

- Bắt đầu bằng YAML `title:` và `date:`; mục đầu là **ý chính trong 3-5 dòng**:
  kỹ thuật là gì, vì sao dự án cần, kết luận cần nhớ.
- Theo thứ tự: trực giác → định nghĩa/công thức → ví dụ số nhỏ có thể tự
  kiểm tra → áp dụng trong dự án (trỏ tới file/hàm cụ thể) → bẫy thường gặp.
- Mỗi thuật ngữ giải thích lần đầu xuất hiện. Một ý một đoạn; ưu tiên bảng
  và ví dụ cụ thể hơn văn dài.
- Công thức dùng `$...$` và `$$...$$`. Code dùng khối ```` ```python ````.
  Tránh khối code dài hơn khoảng 25 dòng.
- Phân biệt rõ điều đã kiểm chứng trong dự án, điều là kiến thức chung và
  điều là suy đoán. Không bịa số liệu; số từ dự án phải truy được tới nguồn.
- Độ dài tối đa 10 trang; ưu tiên đầy đủ nội dung quan trọng và cần thiết,
  không kéo dài hay rút gọn chỉ để vừa số trang. Nếu buộc phải vượt 10 trang,
  không build ngay: báo người dùng số trang dự kiến cùng lý do và chờ duyệt.
  Chủ đề lớn nên đề xuất tách thành nhiều ghi chú. Ghi nguồn bằng liên kết
  hoặc đường dẫn file khi cần.
- Viết bằng ngôn ngữ người dùng đang dùng; giữ thuật ngữ kỹ thuật gốc khi
  cần để tra cứu.

## Giao diện

Mẫu bám template báo cáo của dự án: phông Latin Modern, công thức và trích dẫn
màu xanh, bảng booktabs có chú thích "Bảng", khối code kiểu minted `vs` (nền
xanh biển nhạt, khung, số dòng). Chỉnh trong `scripts/header.tex` và
`scripts/vs.theme`.

## Giới hạn

Sơ đồ vẽ bằng TikZ theo [hướng dẫn hình vẽ](references/figures.md): xanh
HCMUT làm chủ đạo, màu phụ tiết chế. Đọc file này trước khi vẽ hình; ảnh có sẵn
dùng `![chú thích](hinh.png)`. Script không render Mermaid. Bảng dài có thể bị ngắt giữa hai trang.
