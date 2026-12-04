# Quy tắc viết đặc tả

## Người đọc và mục tiêu

Người đọc là người viết RTL và người rà soát thiết kế, kể cả chính tác giả sau
vài tháng. Đọc xong một phần đã chốt, họ phải viết được RTL của phần đó **mà
không phải đoán** và không phải đọc thêm gì ngoài các nguồn được trỏ tới.

## Văn phong

- Câu ngắn, mỗi câu một ý. Chủ ngữ là khối hoặc tín hiệu cụ thể: "Bộ điều phối
  phát `start` cho khối RMSNorm sau khi tile cuối của O đã xả xong."
- Dùng từ đơn giản. Viết tiếng Việt; giữ thuật ngữ tiếng Anh khi đó là tên
  chuẩn để tra cứu (DSP48E2, valid/ready, URAM), giải thích ở lần đầu xuất hiện
  trong phần và thêm vào phần thuật ngữ.
- Mỗi hành vi phải xác định: ghi rõ ở chu kỳ nào, điều kiện nào, giá trị nào.
  Trong phần đã chốt không dùng "có thể", "khoảng", "thường" để mô tả hành vi
  phần cứng; chỉ dùng chúng cho số ước tính và ghi rõ là ước tính.
- "Phải" là yêu cầu bắt buộc. Không dùng "nên" trong phần đã chốt: hoặc là yêu
  cầu, hoặc là ghi chú không ràng buộc ("Ghi chú: …").
- Ưu tiên bảng, danh sách và hình hơn đoạn văn dài. Một đoạn văn tối đa khoảng
  5 câu.
- Có ví dụ số nhỏ tự kiểm tra được khi mô tả công thức, địa chỉ hoặc lịch.

## Số liệu và nguồn

- Mỗi con số ghi kèm nguồn: phần khác của đặc tả, "(numerical contract)" theo
  quy tắc ở mục "Numerical contract" dưới đây, số đo (điều kiện, lệnh và ngày
  đo), tài liệu kỹ thuật bên ngoài, hoặc *ước tính* (kèm công thức). Không bịa
  số.
- Tham số ghi tên, ký hiệu, đơn vị, giá trị cho SmolLM2-135M và khoảng hợp lệ.
- Mỗi sự kiện chỉ có một nơi gốc trong đặc tả, giữa các phần cũng vậy.
- Phân biệt rõ: đã quyết, đề xuất, kiến thức chung, giả định.

## Tham chiếu

Đặc tả là bản thiết kế kiến trúc. Nó phải đọc được độc lập với các tài liệu
quản lý và ghi chú phát triển dự án.

- **Không đề cập tài liệu quản lý dự án.** Nội dung đặc tả không trỏ tới và
  không nhắc tên PLAN, PROJECT, DECISIONS, ROADMAP, CHANGELOG, ghi chú trong
  `notes/` hay báo cáo thí nghiệm. Cũng không nhắc chặng, tiến độ hay mã quyết
  định (D0x).
- Điều đã quyết được viết thẳng thành yêu cầu trong đặc tả. Nội dung lấy từ
  ghi chú phải được kiểm tra lại và viết thành nội dung của đặc tả.
- **Chỉ được tham chiếu:** phần khác của đặc tả này và tài liệu kỹ thuật bên
  ngoài (chuẩn giao thức, tài liệu của AMD, bài báo). Numerical contract theo
  mục riêng dưới đây.
- **Chỉ tham chiếu khi thật sự cần**, tức khi người đọc phải mở nơi đó mới viết
  được RTL: lấy một giá trị, một định nghĩa hay một ràng buộc nằm ở đó. Không
  thêm "(phần N)" chỉ để báo rằng một chủ đề được bàn ở chỗ khác; không viết
  "xem thêm".
- Trong một mục, mỗi nơi được tham chiếu nhiều nhất một lần, ở chỗ đầu tiên cần
  đến nó.
- Ngoại lệ: dòng `> **Mở:**` và `> **Đề xuất:**` được trỏ tới sườn đặc tả hoặc
  ghi chú, vì các dòng này phải được xóa trước khi chốt.

## Numerical contract

Numerical contract là điểm tựa của người thiết kế, không phải tài liệu mà đặc
tả phụ thuộc vào. Đặc tả phải đọc được độc lập với nó.

- **Không có đường dẫn hay số mục tới file contract** trong nội dung đặc tả.
- Giá trị, định dạng hay quy tắc số học mà RTL cần thì viết thẳng vào đặc tả,
  không bắt người đọc mở contract.
- Chỉ ở chỗ quan trọng do contract quy định, ví dụ một quy tắc làm tròn, một
  độ rộng bit hay một cận overflow, ghi "(numerical contract)" ngay sau câu đó,
  không kèm đường dẫn.
- Điều có thể đứng như một quyết định thiết kế thì viết như quyết định thiết kế,
  không ghi là theo contract. Ví dụ: "greedy argmax, hòa thì chọn ID nhỏ nhất"
  là quyết định chọn token, không cần ghi "(numerical contract)".

## Đánh dấu trạng thái trong nội dung

| Đánh dấu | Ai viết | Ý nghĩa |
|---|---|---|
| `> **Mở:** …` | Agent hoặc người dùng | Câu hỏi chưa quyết; ghi các phương án nếu có |
| `> **Đề xuất:** …` | Agent | Phương án đề xuất, chờ người dùng quyết |
| `> **Hỏi:** …` | Người dùng khi rà soát | Câu hỏi cho agent |
| `> **Sửa:** …` | Người dùng khi rà soát | Yêu cầu sửa tại chỗ |

Phần đã chốt không được còn đánh dấu nào; script dựng PDF kiểm tra điều này.

## Mẫu một phần

```markdown
---
trang_thai: nháp
ngay_chot:
---

# Phần N. Tên phần

## N.0. Mục đích

1–3 câu: phần này xác định gì. Không tóm tắt kết quả, không liệt kê phụ thuộc.

## N.1. …
```

Đề mục đánh số bằng tay (`N.x`, `N.x.y`), tối đa ba cấp, không trùng nhau trong
toàn đặc tả, vì liên kết và mục lục PDF dựa vào nội dung đề mục.

## Mẫu đặc tả một module

Mỗi module có đủ các mục sau; mục không áp dụng thì ghi "Không có" kèm lý do.

1. **Chức năng:** một đoạn ngắn; vị trí trong sơ đồ khối (trỏ tới hình).
2. **Tham số:** bảng tên, ý nghĩa, giá trị, khoảng hợp lệ.
3. **Cổng:** bảng như dưới; mọi cổng thuộc miền xung nhịp của lõi trừ khi ghi khác.

   | Tên | Hướng | Độ rộng | Ý nghĩa |
   |---|---|---|---|
   | `in_valid` | vào | 1 | … |

4. **Bắt tay và thời gian:** giao thức, độ trễ (chu kỳ), throughput, hành vi khi
   bị chặn; giản đồ thời gian cho các trường hợp không hiển nhiên.
5. **Hoạt động:** máy trạng thái (hình và bảng chuyển trạng thái) hoặc pipeline
   từng tầng.
6. **Bộ nhớ:** dung lượng, độ rộng, cổng, loại tài nguyên, bố trí dữ liệu.
7. **Số học:** công thức và độ rộng từng bước, viết đủ trong đặc tả; ghi
   "(numerical contract)" ở các quy tắc do contract quy định.
8. **Reset:** trạng thái sau reset; những gì không được reset.
9. **Lỗi:** điều kiện lỗi, mã lỗi, hành vi.
10. **Quan sát:** bộ đếm, điểm dump, assertion.
11. **Kiểm tra:** trường hợp phải kiểm tra, so với golden ở đâu.
12. **Tài nguyên:** ước tính DSP, BRAM/URAM, LUT, FF.

## Markdown tương thích với cả xem trước VS Code và pandoc

- Một dòng trống trước và sau bảng, khối code, công thức `$$…$$`.
- Chú thích bảng: dòng `: Chú thích` ngay sau bảng, cách một dòng trống.
- Công thức: `$…$` không có dấu cách ngay sau `$` mở và trước `$` đóng.
- Hình: `![Chú thích đầy đủ](figures/build/ten.svg)` đứng riêng một đoạn.
- Liên kết giữa các phần: `[mục 3.2](03-du-lieu-bo-nho.md#32-bộ-nhớ-trên-chip)`.
- Không dùng HTML thô.
