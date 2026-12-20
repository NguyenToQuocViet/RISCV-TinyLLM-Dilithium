# Quy tắc hình vẽ trong đặc tả

## Hai giai đoạn

- **Khi nháp và rà soát:** được phác nhanh bằng Mermaid (khối ```` ```mermaid ````
  trong Markdown) hoặc draw.io (`figures/nhap/<ten>.drawio.svg`, sửa bằng
  extension Draw.io Integration của VS Code). Mục đích là thống nhất nội dung.
- **Trước khi chốt:** vẽ lại bằng TikZ tại `figures/<ten>.tex`, dựng bằng
  `build_spec.py --figures`, rồi trong Markdown thay hình nháp bằng
  `![Chú thích](figures/build/<ten>.svg)` và xóa file phác thảo. Từ đây chỉ còn
  một nguồn: SVG trong Markdown và hình trong PDF cùng sinh ra từ file `.tex`.

## Công cụ theo loại hình

| Loại hình | Công cụ trong `figures/<ten>.tex` |
|---|---|
| Sơ đồ khối, datapath, dòng dữ liệu | `tikzpicture` với các style `blk`, `mem`, `arr`, `bus`, `ctl` |
| Máy trạng thái | `tikzpicture` với style `st` (thư viện `automata`) |
| Giản đồ thời gian: bắt tay, pipeline | `tikztimingtable` (gói `tikz-timing`) |
| Trường bit, định dạng lệnh, bố trí bộ nhớ | `bytefield`; dùng `\bitheader[endianness=big]` để bit cao nằm bên trái |
| Biểu đồ số liệu | `tikzpicture` + `axis` (gói `pgfplots`) |

File `.tex` chỉ chứa thân hình. Thư viện và style nằm trong
`scripts/spec_style.tex`.

## Kiểu hình

Hình theo cùng mẫu với [báo cáo đồ án](../../../../docs/report/commands.tex): chỉ
dùng đen, trắng và xám. Mỗi kiểu giữ cùng một nghĩa trong toàn đặc tả:

| Style hoặc nền | Dùng cho |
|---|---|
| `blk`: nền trắng, viền liền | Khối tính toán, điều khiển |
| `mem`: nền `black!10` | Bộ nhớ, bộ đệm, FIFO |
| `hot`: viền đậm | Khối được nhấn mạnh trong hình |
| `ext`, `grp`: viền nét đứt | Khối ngoài phạm vi; vùng nhóm các khối |
| `arr`: nét liền | Dữ liệu |
| `ctl`: nét đứt | Điều khiển, đường lỗi hoặc đường có điều kiện; chú thích nêu nghĩa |
| `bus`: nét liền, đậm | Bus rộng |
| Nền `black!20` | Ô, hàng hoặc cột đang được nói tới |

- Không đặt màu trong file hình và không nhắc tới màu trong chú thích. Các màu
  `hcmut…` trong `spec_style.tex` chỉ dùng cho đề mục và khung trang của PDF.
- Chữ trong hình tối thiểu cỡ `\footnotesize` (style đã đặt sẵn).
- Chiều rộng hình không quá khoảng 16 cm để vừa trang A4 mà không bị thu nhỏ.
- Phân biệt các loại đường bằng nét liền/nét đứt và nhãn, không chỉ bằng màu.
- Tên tín hiệu trong hình trùng với tên cổng trong bảng cổng.

## Mẫu

```latex
\begin{tikzpicture}[node distance=20mm]
  \node[mem] (buf) {Bộ đệm nạp trước};
  \node[blk, right=of buf] (pe) {Mảng OS-G\\$M \times 64$};
  \node[blk, right=of pe] (ppu) {Hậu xử lý};
  \draw[bus] (buf) -- node[lbl, above] {64 B/chu kỳ} (pe);
  \draw[arr] (pe) -- (ppu);
\end{tikzpicture}
```

```latex
\begin{tikztimingtable}
  \texttt{clk}   & 10{C} \\
  \texttt{valid} & L 6H 3L \\
  \texttt{ready} & 3L 4H 3L \\
  \texttt{data}  & U 6D{d0} 3U \\
\end{tikztimingtable}
```

## Kiểm tra

Script thêm nền trắng vào mỗi SVG, nên hình đọc được cả khi VS Code dùng giao
diện tối; không thêm nền trong file `.tex`.

Sau `--figures`, mở `figures/build/<ten>.svg` trong xem trước Markdown và
`figures/build/<ten>.pdf` để kiểm tra chữ tiếng Việt, ký hiệu toán, nền xám và
khoảng cách. Sửa `.tex` rồi dựng lại; không sửa tay file trong `figures/build/`.
