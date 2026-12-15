# Đặc tả lõi tính toán TinyLLM

Đặc tả thiết kế lõi tính toán của accelerator SmolLM2-135M, từ embedding lookup
tới chọn token, gồm cả bộ điều phối. Phạm vi và vai trò của đặc tả theo
[PLAN chặng 4](../../PLAN.md#4-đặc-tả-thiết-kế-chi-tiết-và-golden-số-học). Các
câu hỏi mỗi phần phải trả lời nằm ở [sườn đặc tả](../../notes/compute_core_spec_outline.md).
Quy trình viết, rà soát, chốt và dựng PDF theo skill
[design-spec](../../../../../.agents/skills/design-spec/SKILL.md).
[Ghi chú thiết kế](../../notes/compute_core_rationale.md) giải thích các lựa chọn
và đánh đổi. Các quy tắc RTL nằm trong các phần đánh số bên dưới.

Mã **DR-PP-NN** đặt cạnh quy định cần kiểm. PP là số phần khi cấp mã,
NN là số thứ tự trong phần, ít nhất hai chữ số. Giữ mã khi di chuyển nội
dung, cấp số mới khi tách yêu cầu và không dùng lại mã đã bỏ. Mã ở chú thích
bảng áp dụng cho các dòng quy định trong bảng. Mã ở đầu đoạn hoặc danh sách
áp dụng cho quy tắc và các điều kiện đi kèm cho tới quy tắc kế tiếp. Ví dụ,
lý do thiết kế và giả định hệ thống không trở thành yêu cầu của RTL.

[Kế hoạch hiện thực](../../plans/compute_core_rtl.md) và
[kế hoạch kiểm thử và đánh giá](../../plans/compute_core_verification.md)
dùng chung cho Chặng 5–6. Tra mã DR trong
[ma trận truy vết](../../plans/compute_core_verification.md#ma-trận-truy-vết).
Các mã đã chuyển về nguồn chính có [bảng đối chiếu mã cũ và mã đích](../../plans/compute_core_verification.md#mã-đã-chuyển-về-nguồn-chính).
[Bản nháp ca kiểm thử](../../verification/compute_core.md) chỉ dùng tham khảo.
Các tài liệu này nằm ngoài PDF.

## Các file

| File | Nội dung |
|---|---|
| `00-ranh-gioi.md` … `10-quan-sat.md` | Phần 0–10, cùng số với sườn đặc tả |
| `90-thuat-ngu.md` | Phụ lục thuật ngữ |
| `meta.yaml` | Trang bìa và tên file PDF |
| `figures/<ten>.tex` | Nguồn TikZ của hình; `figures/build/` do script sinh ra |
| `figures/nhap/` | Hình phác thảo khi còn nháp |
| `build/TinyLLM_compute_core.pdf` | Bản PDF ghép các phần đã chốt, cộng các phần chưa chốt được nêu khi dựng |

Trạng thái của mỗi phần (`nháp`, `rà soát`, `đã chốt`) nằm trong front matter
của chính file đó. Xem nhanh bằng lệnh `--check` bên dưới.

## Rà soát và sửa

- Mở file `.md` trong VS Code, bấm `Ctrl+K V` để xem trước bên cạnh. Sửa trực
  tiếp trong file nguồn; Git diff cho thấy mọi thay đổi.
- Chỗ cần hỏi hoặc cần sửa: thêm một dòng `> **Hỏi:** …` hoặc `> **Sửa:** …`
  ngay tại vị trí đó. Agent sẽ gom và xử lý các dòng này.
- Muốn chốt một phần: yêu cầu agent chốt. Phần chỉ chốt được khi không còn dòng
  đánh dấu nào và mọi hình đã là hình TikZ.
- Extension VS Code nên có: Markdown Preview Mermaid Support và Draw.io
  Integration (chỉ để phác hình khi còn nháp).

## Dựng

Chạy từ thư mục gốc repository:

```bash
S=.agents/skills/design-spec/scripts/build_spec.py
python3 $S src/tinyllm/docs/design/compute_core --check    # trạng thái và lỗi
python3 $S src/tinyllm/docs/design/compute_core --figures  # dựng hình để xem trong Markdown
python3 $S src/tinyllm/docs/design/compute_core            # dựng PDF các phần đã chốt
python3 $S src/tinyllm/docs/design/compute_core --parts 4  # ghép thêm phần 4 dù chưa chốt
```

Phần chưa chốt được ghép theo `--parts` có dòng trạng thái dưới đề mục; trang
bìa ghi rõ bản PDF gồm phần chưa chốt.
