---
name: technical-note-pdf
description: Tạo PDF ghi chú kỹ thuật ngắn, ít chữ, giải thích chủ yếu bằng sơ đồ (figure-first) từ Markdown, để hiểu và quyết định về thuật toán, vi kiến trúc, quyết định thiết kế hoặc kết quả. Dùng khi người dùng muốn giải thích/hướng dẫn kỹ thuật dưới dạng PDF hoặc "ghi chú để đọc lại"; không dùng cho báo cáo học thuật (academic-report) hay slide (academic-slides).
---

# Ghi chú kỹ thuật dạng PDF, hình là chính

Mục tiêu: một PDF mà người đọc **nhìn hình là hiểu** thuật toán hoặc vi kiến
trúc và đủ thông tin để quyết định. Không phải báo cáo trang trọng: không trang
bìa, tóm tắt học thuật hay danh mục tài liệu tham khảo trừ khi nội dung cần.

## Khi nào tạo

Chỉ tạo khi người dùng yêu cầu, hoặc khi họ đã đồng ý bạn đề xuất ghi lại
một giải thích quan trọng. Giải thích ngắn thì trả lời trực tiếp trong chat.

## Quy trình

1. **Lập dàn ý bằng hình trước khi viết chữ**: liệt kê các mục, và với mỗi mục
   ghi câu hỏi mà hình chính trả lời cùng mẫu hình (P1-P8 trong
   [figures.md](references/figures.md)). Mục nào chưa nghĩ ra hình thì chưa
   hiểu rõ đủ để viết.
2. Viết nguồn Markdown, một chủ đề một file, vào
   `src/tinyllm/docs/notes/<chu-de-ngan-gon>.md` trừ khi người dùng chỉ nơi khác.
   Chủ đề thuộc vùng khác thì dùng thư mục notes tương ứng nếu có; không tạo
   thư mục mới trong `docs/` gốc. Kiểm tra file đã tồn tại trước khi ghi đè.
3. Biên dịch: `.agents/skills/technical-note-pdf/scripts/build_note_pdf.sh <file.md>`
   Kết quả là PDF cùng tên, cạnh file nguồn. Cần `pandoc` (~/.local/bin) và
   `xelatex`. Script tự chạy `scripts/check_note.sh` để cảnh báo (không làm
   hỏng build) khi vượt ngân sách chữ, chú thích quá dài hoặc quá số trang.
4. Kiểm tra bằng ảnh: chuyển **từng trang** thành PNG và xem. Hình không tràn
   lề, nhãn không đè nhau, không trang trống lớn, chữ trong hình đọc được.
   Sửa rồi build lại. Xử lý các cảnh báo của bước 3 bằng cách đổi chữ thành
   hình, không bằng cách rút ý.
5. Báo người dùng đường dẫn PDF và một câu về nội dung. Không commit.

## Nguyên tắc figure-first

- **Cái gì vẽ được thì phải vẽ**, không viết thành đoạn văn: đường đi dữ liệu,
  pipeline và thời gian theo chu kỳ, khối có độ rộng bit, bố cục bộ nhớ, ví dụ
  số (vẽ thành bảng mã), thuật toán (lưu đồ có kiểu số nguyên), so sánh
  trước/sau, so sánh phương án, số đo PPA. Mẫu và đoạn TikZ có sẵn ở
  [figures.md](references/figures.md).
- **Một mục = một hình chính + một chú thích + tối đa 3 gạch đầu dòng ngắn**
  (hoặc một bảng nhỏ). Hình đặt ngay dưới tiêu đề mục. Chữ chỉ để nêu điều
  hình không nói được: lý do, điều kiện, ràng buộc, kết luận.
- Chữ trong hình là nhãn (≤ 4 từ) và con số; giải thích dài không nhét vào hình.
- Hai hình nhỏ cùng chủ đề đặt cạnh nhau; nhiều hình cùng loại dùng chung bố
  cục và màu để so sánh được bằng mắt.

### Ngân sách chữ

| Thành phần | Tối đa |
|---|---|
| Mục đầu "Ý chính" | 1 hình tổng quan + ≤ 3 gạch đầu dòng, ≤ 80 từ |
| Mỗi mục thường | ≤ 60 từ chữ: ≤ 3 gạch đầu dòng, mỗi gạch ≤ 20 từ |
| Chú thích hình/bảng | 1 câu, ≤ 25 từ, nêu điều cần thấy trên hình |
| Bảng nhỏ | ≤ 6 hàng × 5 cột, ô ≤ 4 từ (đèn giao thông thay cho câu) |
| Toàn ghi chú | ≤ 150 từ chữ trung bình mỗi trang; trang chủ yếu là hình |

Không đoạn văn dài hơn 3 câu. Đoạn dài hơn thì chuyển thành hình hoặc bảng.
Từ chữ không gồm nhãn trong hình, tiêu đề, bảng và code.

## Cách viết

- Bắt đầu bằng YAML `title:` và `date:`; mục đầu là **ý chính**: hình tổng
  quan và kết luận cần nhớ (kỹ thuật là gì, vì sao dự án cần, nên chọn gì).
- Theo thứ tự: bức tranh tổng thể → từng bước/khối (mỗi bước một hình) → ví dụ
  số nhỏ có thể tự kiểm tra (vẽ) → so sánh phương án và đề xuất → áp dụng
  trong dự án (trỏ tới file/hàm cụ thể) → bẫy thường gặp (gạch đầu dòng).
- Mỗi thuật ngữ giải thích lần đầu xuất hiện, ngay trên hình (nhãn) hoặc
  trong một gạch đầu dòng. Công thức ngắn dùng `$...$`; chỉ dùng `$$...$$`
  khi cần. Khối code ngắn (≤ 15 dòng) và chỉ khi hình không thay được.
- Phân biệt điều đã kiểm chứng trong dự án, kiến thức chung và suy đoán:
  trên biểu đồ, số đã đo vẽ cột đặc, số ước tính vẽ gạch chéo; trong bảng và
  gạch đầu dòng ghi rõ "đo" hoặc "ước tính". Không bịa số liệu; số từ dự án
  phải truy được tới nguồn (liên kết hoặc đường dẫn file). Số trong ví dụ minh
  họa ghi rõ là minh họa.
- Viết bằng ngôn ngữ người dùng đang dùng (tiếng Việt, ít xen tiếng Anh); giữ
  thuật ngữ kỹ thuật gốc khi cần để tra cứu.

## Độ dài

Hình cần chỗ, nên giới hạn là **12 trang** (ghi chú chữ thuần trước đây là 10).
Mỗi trang nên là hình; không kéo dài hay rút gọn chỉ để vừa số trang. Nếu buộc
phải vượt 12 trang, không build ngay: báo người dùng số trang dự kiến cùng lý
do và chờ duyệt. Chủ đề lớn nên đề xuất tách thành nhiều ghi chú.

## Giao diện

Mẫu bám template báo cáo của dự án: phông Latin Modern, công thức và trích dẫn
màu xanh, bảng booktabs có chú thích "Bảng", khối code kiểu minted `vs`. Chỉnh
trong `scripts/header.tex` và `scripts/vs.theme`. Kiểu hình dùng chung (`nb`,
`blk`, `mem`, `hot`, `bad`, `arr`, `wd`, `\cyc`, `\good`...) cũng nằm trong
`header.tex`; ghi chú cũ tự định nghĩa kiểu cùng tên vẫn biên dịch như trước.

## Giới hạn

Sơ đồ vẽ bằng TikZ/pgfplots theo [hướng dẫn hình vẽ](references/figures.md):
xanh HCMUT chủ đạo, màu phụ tiết chế, mỗi màu một nghĩa. Đọc file này trước khi
vẽ hình; ảnh có sẵn dùng `![chú thích](hinh.png)`. Script không render Mermaid.
Bảng dài có thể bị ngắt giữa hai trang. `check_note.sh` chỉ đếm từ gần đúng,
không thay cho việc xem ảnh từng trang.
