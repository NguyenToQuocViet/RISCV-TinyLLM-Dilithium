# Hình vẽ trong ghi chú

Vẽ trực tiếp trong Markdown bằng TikZ (khối ```` ```{=latex} ````); không cần
công cụ ngoài. Màu đã định nghĩa trong `scripts/header.tex`.

## Bảng màu (xanh HCMUT làm chủ đạo)

| Tên | Mã | Dùng cho |
|---|---|---|
| `hcmutdark` | #032B91 | viền, chữ, mũi tên chính |
| `hcmutblue` | #1488DB | khối/đối tượng chính |
| `hcmutblue!10`, `!25` | tint xanh | nền khối, vùng nhóm |
| `accentteal` | #1FA39A | dữ liệu, bộ nhớ (phụ 1) |
| `accentamber` | #F2A33A | một điểm cần chú ý (phụ 2) |
| `accentred` | #D6453D | lỗi, cảnh báo |
| `neutralgray` | #6B7280 | nhãn phụ, nét đứt |

Hai màu xanh đầu được lấy từ logo `src/tinyllm/docs/report/hcmut.png`.

## Quy tắc phối màu

- Xanh dương (đậm, sáng và tint của chúng) chiếm phần lớn diện tích màu;
  mỗi hình dùng tối đa 1-2 màu phụ, mỗi màu phụ mang một nghĩa nhất quán trong
  cả ghi chú (ví dụ teal = dữ liệu, amber = điểm nhấn).
- Nền khối dùng tint nhạt (`hcmutblue!10`), viền và chữ dùng `hcmutdark`.
  Không tô khối bằng màu phụ đậm trên diện rộng.
- Không dùng thêm xanh lá, tím, hồng ngoài bảng màu. Phân biệt bằng nhãn,
  nét liền/nét đứt hoặc độ đậm khi cần nhiều hơn 3 loại.
- Chữ nhỏ trong hình tối thiểu cỡ `\footnotesize`; kiểm tra khi in đen trắng
  vẫn phân biệt được qua nhãn.

## Mẫu

```{=latex}
\begin{figure}[htbp]\centering
\begin{tikzpicture}[font=\footnotesize, node distance=14mm,
  blk/.style={draw=hcmutdark, fill=hcmutblue!10, rounded corners=2pt,
              minimum width=22mm, minimum height=8mm, text=hcmutdark},
  mem/.style={blk, fill=accentteal!15, draw=accentteal!80!black},
  arr/.style={-{Stealth}, hcmutdark, thick}]
  \node[blk] (a) {Tính toán};
  \node[mem, right=of a] (b) {Bộ nhớ};
  \node[blk, right=of b, fill=accentamber!25, draw=accentamber!80!black] (c) {Điểm nhấn};
  \draw[arr] (a)--(b); \draw[arr] (b)--(c);
\end{tikzpicture}
\caption{Chú thích hình.}
\end{figure}
```
