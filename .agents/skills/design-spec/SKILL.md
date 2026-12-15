---
name: design-spec
description: Viết, rút gọn, rà soát, chốt và dựng PDF cho đặc tả thiết kế phần cứng gồm nhiều phần Markdown (ví dụ đặc tả lõi tính toán TinyLLM). Dùng khi người dùng muốn viết hoặc sửa một phần đặc tả, xử lý ghi chú rà soát, chốt một phần, vẽ hình cho đặc tả hoặc dựng bản PDF HCMUT. Không dùng cho báo cáo học thuật (academic-report), slide (academic-slides) hay ghi chú kỹ thuật ngắn (technical-note-pdf).
---

# Đặc tả thiết kế: Markdown để làm việc, PDF để trình bày

Mỗi đặc tả là một thư mục gồm nhiều file Markdown, mỗi file là một phần. File
Markdown là **bản gốc duy nhất**: người dùng đọc, rà soát và sửa tay trực tiếp
trên đó. Bản PDF theo khung báo cáo HCMUT ghép các phần **đã chốt** theo thứ tự
số của file, nên lớn dần thành bản thiết kế hoàn chỉnh. Khi người dùng yêu cầu
xem một phần chưa chốt dưới dạng PDF, ghép thêm phần đó bằng `--parts`; phần
này mang dòng trạng thái dưới đề mục và trang bìa ghi rõ bản PDF gồm phần chưa
chốt. Chốt và dựng PDF là hai việc độc lập.

Đọc [quy tắc viết](references/writing.md) và [văn phong kỹ thuật tiếng
Việt](../_shared/vietnamese-technical-style.md) trước khi viết hoặc rà soát nội
dung. Đọc [quy tắc hình vẽ](references/figures.md) trước khi vẽ hình.

## Cấu trúc một thư mục đặc tả

| Thành phần | Vai trò |
|---|---|
| `README.md` | Mục đích, danh sách phần, cách rà soát và dựng PDF của đặc tả đó |
| `meta.yaml` | Thông tin trang bìa và tên file PDF |
| `NN-ten.md` | Một phần đặc tả. Front matter `trang_thai` (`nháp`, `rà soát`, `đã chốt`) và `ngay_chot` |
| `figures/<ten>.tex` | Nguồn TikZ của hình, chỉ gồm thân hình (không có `\documentclass`) |
| `figures/build/<ten>.pdf`, `.svg` | Do script tạo. PDF dùng cho bản PDF, SVG (nền trắng) dùng để xem trong Markdown |
| `figures/nhap/` | Hình phác thảo khi còn nháp (Mermaid, draw.io); không được dùng trong phần đã chốt |
| `build/` | Bản PDF đầu ra; `build/.tmp/` là file trung gian, không commit |

Đặc tả lõi tính toán TinyLLM nằm ở `src/tinyllm/docs/design/compute_core/`.

## Quy trình

1. **Nạp ngữ cảnh.** Đọc README của thư mục đặc tả, phần đang làm, các phần nó
   phụ thuộc, numerical contract và sườn đặc tả. PLAN, DECISIONS và ghi chú chỉ
   dùng để lấy ngữ cảnh; nội dung đặc tả không trỏ tới chúng (mục "Nguồn và trạng thái"
   trong quy tắc viết). Chỉ đọc phần liên quan, không đọc lại toàn bộ đặc tả mỗi
   lượt.
2. **Viết hoặc sửa một phần.** Đặt mỗi quy tắc RTL ở một nơi, tách lý do
   thiết kế sang ghi chú. Dùng [quy tắc viết](references/writing.md) để rà
   những gì cần cho hiện thực và kiểm chứng.
   Điều chưa quyết ghi bằng đánh dấu `> **Mở:**` hoặc `> **Đề xuất:**`, không
   viết như thể đã quyết. Không tự đổi nội dung của phần đã chốt.
3. **Xử lý rà soát.** Người dùng ghi `> **Hỏi:**` hoặc `> **Sửa:**` ngay trong
   file. Tìm hết các đánh dấu này (`grep -rn '\*\*Hỏi:\*\*\|\*\*Sửa:\*\*'`),
   trả lời hoặc sửa nội dung, rồi xóa đánh dấu đã xử lý. Câu hỏi cần người
   dùng quyết thì đổi thành `> **Mở:**` và báo lại.
4. **Chốt.** Chỉ người dùng quyết định chốt. Khi được yêu cầu: chạy `--check`,
   bảo đảm phần không còn đánh dấu nào và mọi hình là hình TikZ, rồi đặt
   `trang_thai: đã chốt` và `ngay_chot: YYYY-MM-DD`. Quyết định dài hạn rút ra
   từ phần đó được ghi vào `DECISIONS.md` theo yêu cầu của người dùng.
5. **Sửa phần đã chốt.** Đổi `trang_thai` về `rà soát` trước khi sửa, xem phần
   nào khác phụ thuộc vào nội dung bị đổi, rồi chốt lại theo bước 4. Nếu đổi
   ranh giới lõi (phần 0) thì theo quy tắc ở PLAN chặng 7.
6. **Dựng.** Từ thư mục gốc repository:

   ```bash
   S=.agents/skills/design-spec/scripts/build_spec.py
   python3 $S src/tinyllm/docs/design/compute_core --figures  # chỉ dựng hình
   python3 $S src/tinyllm/docs/design/compute_core --check    # chỉ kiểm tra
   python3 $S src/tinyllm/docs/design/compute_core            # dựng PDF các phần đã chốt
   python3 $S src/tinyllm/docs/design/compute_core --parts 4,90   # ghép thêm phần 4 và phụ lục dù chưa chốt
   ```

   Chỉ ghép phần chưa chốt khi người dùng yêu cầu, và chỉ các phần được nêu.
   Đánh dấu `Mở`, `Đề xuất`, `Hỏi`, `Sửa` của phần chưa chốt được giữ nguyên
   trong PDF.

   Chạy bằng `python3` có `pymupdf` (đang cài trong user site, không dùng `-I`).
   Cần `pandoc` 3.x (`~/.local/bin`), `latexmk` và `xelatex`.

## Kiểm tra trước khi bàn giao

- Khi sửa Markdown, đối chiếu hành vi trước và sau theo quy tắc viết. Rà diff,
  phụ lục, các liên kết tới mục đã sửa và chạy `--check`. Xử lý cả cảnh báo.
- Thêm hoặc sửa hình: chạy `--figures`, mở cả SVG (xem trước Markdown) và PDF
  của hình để kiểm tra chữ, màu, tràn khung.
- Chốt một phần hoặc dựng PDF: chạy lệnh dựng đầy đủ (kèm `--parts` nếu người
  dùng yêu cầu phần chưa chốt), đọc số dòng Overfull và tham chiếu chưa giải
  quyết, xem các trang của phần mới chốt hoặc mới ghép. Nếu chưa xem được PDF
  thì báo rõ là chỉ kiểm tra qua log.
- Báo cho người dùng: phần đã sửa, đánh dấu còn lại, kết quả kiểm tra. Không commit.

## Giới hạn

- Script không vẽ Mermaid hay draw.io vào PDF; hai dạng này chỉ dùng khi nháp.
- Đề mục được đánh số bằng tay trong Markdown; LaTeX không đánh số lại, nên số
  mục giữ nguyên khi các phần trước chưa chốt. Hình và bảng do LaTeX đánh số,
  vì vậy trong văn bản trỏ tới hình bằng nội dung, không bằng số.
- Liên kết tới phần không có trong bản PDF hiện thành chữ kèm "(phần chưa chốt)";
  liên kết tới file ngoài đặc tả hiện thành chữ kèm đường dẫn trong repository.
