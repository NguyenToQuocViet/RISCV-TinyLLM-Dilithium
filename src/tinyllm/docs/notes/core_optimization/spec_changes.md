# Thay đổi đặc tả trong đợt tối ưu lõi

Bảng này liệt kê những chỗ trong [đặc tả lõi](../../design/compute_core/) đã đổi để khớp với
RTL sau tối ưu. Số học và mã DR giữ nguyên.

Cột **Q** là lý do, theo số mục trong [decisions.md](decisions.md). Dấu `-` là thay đổi do thêm
tầng pipeline hoặc giảm diện tích của riêng khối đó, theo nguyên tắc ở Q02.

Cột **Loại** cho biết mức ảnh hưởng:

- **HV**: đổi hành vi hoặc thời điểm nhìn thấy được ở biên khối.
- **NB**: chỉ đổi cấu trúc bên trong.
- **SL**: chỉ đổi số liệu hoặc câu chữ.

## Phần 0–2

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-00-36 | Ngừng phát yêu cầu khi nhận mã lỗi | Ngừng chọn từ chu kỳ sau; yêu cầu được chọn ngay tại cạnh lỗi vẫn hoàn tất | Q04 | HV |
| Mục 1.3.1, sau DR-01-08 | Chưa nêu giới hạn tham số | Kích thước lớn nhất lấy từ `tinyllm_pkg`; liệt kê điều kiện dừng elaborate; 64 < `L_MAX` ≤ 512 | Q03, Q12 | HV (elaborate) |
| DR-02-14, DR-02-15 | Instance requant có tham số `S_MIN`, `S_MAX` và cổng $s'$ | Khoảng $s$ cố định; cho phép chặn $s$ rồi đổi sang độ lệch hoặc nhân sẵn vào $M$ | Q08 | NB |
| Mục 2.3.4 | Module con dạng pipeline | Tầng pipeline nằm trong khối dùng | Q08 | SL |
| DR-02-34 (bảng instance) | 1 bộ chia; residual 9 làn | 3 bộ chia, 18 chu kỳ; residual 3 làn | Q09, Q11 | SL |

## Phần 3

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-03-22 (bộ gom KV) | Một tile mỗi head, đệm đôi | Một entry đang ghi và 16 chiều V mỗi hàng | Q05 | SL |
| DR-03-24 (bộ đệm W) | Chưa nêu ràng buộc ghi lại | Không ghi lại một ô trong `W_LAT` − 2 chu kỳ sau lệnh đọc cuối; thiết kế giữ ít nhất 64 | Q06, Q15 | NB |
| DR-03-30 | Xoay rồi đổi head riêng | Bộ xoay hai tầng, gộp đổi head | - | NB |
| DR-03-31 | Chưa ràng buộc kiểu truy cập cổng B | Ba kiểu hàng, nhóm, head; cả chín làn mang tọa độ đúng; làn bật cùng $\lfloor t/9\rfloor$ | - | HV (quy tắc cho bên ghi) |
| DR-03-37 | 64 URAM mỗi bank | Thêm cascade, `OREG`, `URAM_LAT` = 4 | Q06, Q15 | HV (độ trễ) |
| DR-03-38 | Ba bank đọc song song | Bank $g$ trả sau `KV_LAT` + $g$ | Q05 | HV |
| DR-03-39 đến DR-03-45 | Bộ gom mỗi bank hai nửa $9\times64$ byte; V ghi nguyên word | K ghi thẳng; V gom 16 chiều; quy tắc `ready`, `kill`, số lần ghi và điều kiện "ghi xong" mới | Q05 | HV |
| DR-03-46 đến DR-03-47 (hệ số) | RMSNorm đọc trực tiếp; hệ số tích và up ở bank khác | Đường ghi trễ một chu kỳ; RMSNorm đọc từng word qua bộ đọc hệ số; hệ số up và hệ số tích đọc ở hai chu kỳ liền nhau | - | NB |
| DR-03-50, DR-03-56 | Bộ đếm cộng dồn $i\cdot K$ | Nhân hằng bằng mạch cộng, tính từ $t$, $k$ đầu giao dịch | - | NB |
| Bảng 3.4, 3.5 | V ghi 1 word mỗi token; 313 word tới thanh ghi | 4 lần ghi V mỗi token; bản sao hệ số ở khối dùng | Q05 | SL |
| DR-03-64, DR-03-65, mục 3.6.1, 3.6.2 | 78 BRAM36, khoảng 663 DSP, 30% | 282 URAM, 80,5 BRAM36 quy đổi, 645 DSP, 28% | Q05, Q09, Q10 | SL |

## Phần 4 và 5

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-04-09 (cấu hình DSP) | CE chung theo `row_en` | CE theo từng thanh ghi | - | NB |
| DR-04-11, DR-04-14, DR-04-15, DR-04-26 | Chuỗi dịch 64 thanh ghi | Thanh ghi giữ kết quả, đọc qua mux 64:1 hai tầng | Q07 | NB |
| DR-04-18 | Bộ cấp làm trễ luồng $g$ | Nguồn tạo độ lệch: bộ đệm W và KV cache | Q05 | NB |
| DR-04-22 | Cột 63 ghi vào FIFO tại $f+D+66$; rỗi từ $f+D+67$ | $f+D+68$; rỗi từ $f+D+69$ | Q07 | HV |
| DR-04-05, mục 4.7.4 (DR-04-29, DR-04-30) | "chuỗi drain" | "đọc thanh ghi drain" | Q07 | SL |
| DR-04-42 | Tổng bình phương token trước $z$ không ghi lại | Thêm: tổng của $z$ ở ô 0, chỉ ô này còn nghĩa | Q09 | HV |
| DR-05-03, DR-05-32, DR-05-36 | Không chọn yêu cầu từ cạnh lỗi | Từ chu kỳ sau cạnh lỗi; yêu cầu chọn tại cạnh lỗi được giữ | Q04 | HV |
| DR-05-26, DR-05-27 | Word được chép sang thanh ghi của bộ tách | Tách ngay trong ô FIFO; giải phóng ô ở word 32 bit thứ 12 | - | NB |
| DR-05-28 | Đầu ra thẳng tới đích | Thêm một tầng thanh ghi | - | HV (thời điểm nạp) |
| DR-05-38 | Bỏ slot logits tại cạnh hủy | Tại cạnh đầu tiên sau cạnh lỗi | Q04 | HV |

## Phần 6

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| Mục 6.2, DR-06-09 | Ghép tổng 46 bit; RNE riêng | Cộng phần cao trong DSP; RNE bằng cộng nửa bước rồi sửa bit thấp | Q08 | NB |
| DR-06-13 | 25 thanh ghi chung | Bản sao tại nơi dùng, được lưu dạng đã giải mã | - | NB |
| DR-06-14, DR-06-15 | `copy` đặt lại ghép cặp RoPE; chưa nêu thời gian | Bỏ đặt lại; 320 chu kỳ từ cạnh nhận lệnh | - | HV |
| DR-06-18, ví dụ PV | FIFO giữ cả tag; $D_{PP}=12$ | FIFO giữ 9 mã, tag ở hàng đợi riêng; $D_{PP}=19$ | - | SL |
| Điều kiện lấy entry (mục 6.4), DR-06-24 | Không có khóa sau O, down, gate, up | Khóa mọi lần lấy trong 5 chu kỳ sau entry của các phép này | Q09 | HV |
| Bảng RoPE (DR-06-31) | $\Omega$ đọc khi nhận cột chẵn | Đọc khi nhận cột lẻ | - | NB |
| DR-06-33 | Chia theo $\lvert n\rvert$ | $\lfloor(n+16383)/32767\rfloor$; ví dụ tính lại. Kết quả số không đổi | - | SL |
| DR-06-36 đến DR-06-38 | Cột lẻ cách nhau số chẵn ≥ 18 theo gốc thời gian | Cột chẵn cách cột lẻ trước ≥ 17; lẻ–lẻ ≥ 18; không còn gốc thời gian | - | HV |
| DR-06-39, DR-06-40 | 4 bộ nhân, `P0_DELAY` | 5 bộ nhân N1–N5 | - | NB |
| DR-06-42 | `ROPE_LAT` tính từ cạnh nhận | `ROPE_LAT` = 39 | - | HV |
| DR-06-48, DR-06-50 | Thanh ghi giữ tổng $S$ riêng | Thanh ghi cộng dồn giữ tổng tới khi các bộ chia lấy hết | Q11 | NB |
| DR-06-54, DR-06-55, DR-06-56 | Một bộ chia pipeline, `DIV_LAT` + 9 | 3 bộ chia lặp, `DIV_LAT` = 18, 3 vòng, khoảng 54 chu kỳ | Q11 | HV |
| DR-06-59, DR-06-61, DR-06-63 | 9 làn residual | 3 làn, 3 đợt; `sat` giữ mã 6 chu kỳ; `RES_LAT` = 23 | Q09 | HV |
| DR-06-64 đến DR-06-68 | 9 bank LUTRAM theo token; `SQUARE_LAT`, forward | 3 bank BRAM theo ô $n$ (token đầu phép + $n$); kênh `square` và `total`; `SUM_LAT` = 3 | Q09 | HV |
| DR-06-72 | $24+2e_t$ tính rồi đổi | Lấy từ cặp bit cao nhất của $\mu$ | Q10 | NB |
| DR-06-74, DR-06-75, DR-06-77 | Token tuyệt đối; bước 2 sau khi bước 1 xong | Ô $first+n$; `ISSUE_LEAD` = 6; khối token tính từ `first`; lần chạy một token dùng làn 0 | Q10 | HV |
| DR-06-83 đến DR-06-86 | Mỗi entry có tầng trễ riêng | Đọc từ `sat`; hàng đợi hệ số tích; thanh ghi ghép chung; `SILU_LAT` = 1, `MUL_LAT` = 8, `FFN_LAT` = 25 | - | HV |
| Entry đầu của up (mục 6.13.2) | $n_{giu}=n_{ra}=0$ trước cạnh lấy | Được dùng trạng thái rỗng chốt ở chu kỳ trước | - | HV |
| DR-06-94 | Cập nhật tổng theo `emb_x_valid` | Cập nhật ở đầu ra bão hòa, gửi qua `total` | Q09 | NB |
| DR-06-100 | Ghi từng byte, thanh ghi hoặc LUTRAM | Gom 8 cột, nhóm $g$ trễ $g$; slot đầy khi ghi mẩu cuối | - | HV |

## Phần 7 và 8

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-07-04 | Mảng nhận descriptor sau chu kỳ kết thúc | Nhận từ chu kỳ kết thúc, phát bước đầu sớm nhất chu kỳ sau | Q14 | HV |
| DR-08-09 | Cộng $A+S$ đủ rộng | So theo số trang; điều kiện vẫn đúng trên 64 bit | - | NB |
| DR-08-29 | Như DR-07-04 cũ | Như DR-07-04 mới | Q14 | HV |
| DR-08-34 | Dùng xung ngay khi tới | Xung qua một thanh ghi | Q14 | HV |
| DR-08-36 | KV đủ: bộ gom; argmax đã ghi đủ slot logits | KV đủ: đường ghi rỗng, lần ghi cuối đang vào; argmax không chờ slot logits | Q05 | HV |
| DR-08-41, DR-08-42 và đoạn sau DR-08-44 | `kill` và `DRAIN` tại cạnh phát hiện | `halt` từ chu kỳ sau; `kill` và `DRAIN` tại cạnh thứ hai | Q04 | HV |
| DR-08-49, DR-08-50 và gạch cuối mục 8.6 | "thanh ghi dữ liệu", "chuỗi drain" | Thanh ghi ở đầu vào pipeline; đọc thanh ghi drain | Q07 | SL |

## Phần 9

| DR | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-09-06, DR-09-09 | `kill` tại cạnh phát hiện; `start_valid` tại cạnh nhận lệnh | `halt`, rồi `kill`; `start_valid` chu kỳ sau; thêm `clear` | Q04 | HV |
| DR-09-08 | `half_free` ở cạnh chốt dữ liệu; tổng theo `square` | `half_free` 5 cạnh sau khi lấy; hai kênh `square`, `total`; xung hoàn tất qua thanh ghi | Q09, Q14 | HV |
| DR-09-13 | Nhận `mm` từ cạnh sau chu kỳ kết thúc; issue ngay | Nhận tại cạnh issue chu kỳ kết thúc; issue sớm nhất cạnh sau | Q14 | HV |
| DR-09-14 đến DR-09-17 | Mọi xung phát tại cạnh hoàn thành | `sum_done`, `emb_done`, `dma_done`, `drain_done` trễ một chu kỳ | Q04, Q14 | HV |
| DR-09-20 | `log_full` cùng cạnh ghi cột 63 | Tại cạnh ghi mẩu cuối của cột 63 | - | HV |
| DR-09-23, DR-09-27 | KV làm trễ ở mảng; không nêu giá trị độ trễ | KV trả lệch theo head; `A/B/W/KV_LAT` = 12 | Q05, Q15 | HV |
| DR-09-39 | Dùng lại slot từ $n+H+D+69$ | $n+H+D+71$ | Q07 | HV |
| DR-09-42 | Gốc thời gian Q, K; PV chép 9 cặp theo entry | Quy tắc mới như DR-06-37; khóa 5 chu kỳ; PV đọc từ thanh ghi | - | HV |
| Ví dụ sau DR-09-47 | $P=30$ | $P=19$ | - | SL |
| DR-09-49 đến DR-09-56 | Các độ trễ là khoảng cho phép | Giá trị cố định: `EG_LAT` 3, `EMB_LAT` 5, `DIV_LAT` 18, `ROPE_LAT` 39, `B_LAT` ≥ 3, `RES_LAT` = `B_LAT`+11, `SUM_LAT` 3, `MUL_LAT` 8, `FFN_LAT` = `B_LAT`+13, `N1_LAT` 18, `N2_LAT` = `A_LAT`+12 | Q09–Q11, Q15 | HV (cấu hình) |
| DR-09-57, DR-09-59, DR-09-61, DR-09-63 | `prod` cùng `sat`; PV chốt cặp; `lane` mang `recip` | `prod` đi trước; ba phần tử bằng nhau ở chế độ chung; làn đọc cặp sau `COEF_LAT` | - | NB |
| DR-09-65, DR-09-66, DR-09-69 | `kv_wr` mỗi bộ gom; `square` 9 bank; `sum_rd` theo `t` | `square`, `total`, `sum_rd` theo hàng và bank; `collect_ready` mới | Q05, Q09 | NB |
| DR-09-70, DR-09-72 | Chín head liên tiếp vào một bộ chia | Ba vòng, ba bộ chia | Q11 | HV |
| DR-09-73, DR-09-74 | `norm_vec`, `gamma`, `emb_x` theo thời điểm cũ | Đọc bảng khi mã tới; gamma về cùng mã; `emb_x` mang cờ | Q10 | NB |

## Phần 10 và phụ lục

| DR / mục | Trước | Sau | Q | Loại |
|---|---|---|---|---|
| DR-10-20 | "kể cả khi descriptor vừa nhận có thể dùng ngay" | Bỏ cụm này | Q14 | HV |
| DR-10-25 | Chỉ cạnh phát hiện thuộc pha hiện hành | Cạnh phát hiện và hai cạnh tiếp theo | Q04 | HV |
| DR-10-27, DR-10-28 | 11 thanh ghi tích lũy, BRAM36 | Một bộ đếm và LUTRAM $16\times32$, BRAM18 $512\times32$; đếm trễ một chu kỳ | - | NB |
| DR-10-30, DR-10-31 | `perf_valid` sau 1 chu kỳ | Sau 2 chu kỳ | - | HV |
| Thuật ngữ "Làn drain", "Bộ gom KV" | Chuỗi drain; giữ một tile | Bộ chọn cột; K ghi thẳng, V gom 16 | Q05, Q07 | SL |
