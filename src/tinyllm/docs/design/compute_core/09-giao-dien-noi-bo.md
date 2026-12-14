---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 9. Giao diện giữa các khối bên trong

## 9.1. Quy ước cổng và thời gian

Mỗi dòng trong các bảng nối dây xác định đồng thời cổng ra của nguồn và
cổng vào cùng tên của đích. Với kênh `x`, trường `f:w` là `x_f` rộng
$w$ bit, unsigned nếu không ghi S. Trường một bit được bỏ độ rộng.
Mảng $n\times w$ xếp phần tử 0 ở $w$ bit thấp. Các trường không dùng
của mô tả và nhãn đặt bằng 0. Làn bị che có thể cho kết quả vật lý nhưng không được cập nhật
trạng thái số học của token.

| Loại | Dây điều khiển ngoài các trường trong bảng | Cạnh chuyển |
|---|---|---|
| Bắt tay | `x_valid` đi xuôi, `x_ready` đi ngược | Cả hai bằng 1 theo [mục 0.2.1](00-ranh-gioi.md#021-quy-tắc-chung) |
| Cố định | `x_valid` đi xuôi | Mỗi cạnh có hiệu lực. Bên phát đã dành chỗ trước khi khởi động |
| Xung | Chính tên trong bảng, một bit đi xuôi | Mỗi cạnh bằng 1 là một sự kiện, kể cả hai cạnh liên tiếp |
| Mức | Chỉ các trường trong bảng | Đích lấy mẫu ở cạnh sử dụng |

: Mỗi kênh chuyển tối đa một bộ trường mỗi chu kỳ. Một yêu cầu đọc
cố định ở cạnh $n$ trả đúng một kết quả ở cạnh $n+D$ kể cả khi sau
đó ngừng phát. Dịch bit hợp lệ, chỉ số và mặt nạ cùng dữ liệu.

Tất cả module nhận `clk` và `rst_n` theo mục 0.2.6. Bộ điều phối phát
`kill` một chu kỳ khi phát hiện lỗi trong lượt. Tại cạnh đó ưu tiên
reset, hủy, rồi cập nhật bình thường theo
[mục 8.5.2](08-bo-dieu-phoi.md#852-dừng-và-phục-hồi). Xóa hiệu lực cả
các lần đọc đã phát nhưng chưa trả. Không reset mảng dữ liệu. DMA và
ngăn logits giữ phần đã cam kết theo [mục 5.9](05-dma.md#59-lỗi-phản-hồi).
Bộ đếm hiệu năng vẫn quan sát giao dịch ngoài tới hết thu hồi.

Bộ điều phối nối trực tiếp cổng lệnh, trạng thái và token của phần 0,
DMA nối cổng bộ nhớ. Ngoại lệ là dữ liệu token ra lấy từ argmax và cổng
đọc thống kê ở [mục 10.4](10-quan-sat.md#104-đọc-bộ-đếm).
Các khối dùng tham số tổng hợp ở [mục 1.3](01-tong-quan.md#13-tham-số-toàn-cục),
DMA dùng thêm năm tham số cổng nhớ ở mục 0.2.4. Mảng dùng tham số mục
4.4.3, hậu xử lý dùng mục 6.4. Các bộ sinh địa chỉ và FIFO nằm trong
khối quản lý chúng. Cổng dưới đây là ranh giới chức năng, kể cả khi
hai khối được ghép trong cùng module RTL.

## 9.2. Phát công việc và nhận kết quả

### 9.2.1. Cấu hình

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `start` | Điều phối → DMA, hậu xử lý | Cố định, `prev:10, count:10, logits`. Riêng DMA nhận thêm `load, model_addr:MEM_AW, logits_addr:MEM_AW` |
| `model` | Điều phối → DMA, mảng, hậu xử lý | Mức, `ok, layers:5, hidden:10, ffn:11, heads:4, kv_heads:2, dim:7, vocab:16` |
| `run_enable` | Điều phối → DMA | Mức, cho phép các luồng 2–5 theo mục 5.10 |
| `id` | Điều phối → DMA | Bắt tay, `t:9, token:16` |
| `emb` | Điều phối → ghi embedding | Bắt tay, `count:10` |
| `norm` | Điều phối → RMSNorm | Bắt tay, `kind:2, layer:5, first:9, count:10` |
| `copy` | Điều phối → đọc hệ số | Bắt tay, `layer:5` |
| `mm` | Điều phối → mảng | Bắt tay, mô tả ở bảng sau |

: `start_valid` trùng cạnh nhận lệnh hợp lệ. Chốt $L_{prev},T$ và
`cmd_logits_en` cho cả lượt. `model` theo thứ tự bảy tham số ở mục
1.3.2, chỉ dùng khi `model_ok`. `norm_kind` bằng 0 trước attention,
1 trước FFN, 2 ở cuối. Layer ngoài decoder dùng 31.

| Trường của `mm` | Bit | Giá trị tại cạnh nhận |
|---|---|---|
| `op, layer` | 4, 5 | Mã phép của [mục 8.5.3](08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi), layer của phép |
| `split, row_en` | 1, 9 | Tách khi bằng 1, hàng bật theo mục 4.2.2 và 4.8.6 |
| `first, count` | 9, 10 | $t_0,C$ theo mục 8.4.1. QK và PV có $C=1$ |
| `k_len, keys` | 11, 10 | Chiều tích $K$, số key $L$ riêng QK và PV |
| `base, span` | 5, 10 | Chỉ số đầu và **số lượng** tile chung, vòng tách hoặc khối key |

: `base` bằng $a$ cho gate và up, bằng 0 cho các phép khác.
`span` bằng 1 cho mỗi nhánh gate/up và PV, bằng $\lceil L/64\rceil$
cho QK, bằng 256 cho LM head. Giải mã hai nguồn từ `op` theo
[mục 8.4.1](08-bo-dieu-phoi.md#841-mô-tả-công-việc).
Số khối token chung là $\lceil C/9\rceil$. Trong mỗi mô tả, chỉ số
chạy từ `base` tới `base + span − 1`, cộng đủ rộng trước khi thu hẹp.

Mỗi đích nhận khi rỗi và đủ điều kiện ở mục 7.1.2. `id` dùng thanh ghi
chờ ở mục 8.3.3. `copy` và `mm` có bit đã nhận riêng. Sau chu kỳ kết
thúc, mảng có thể nhận mô tả mới ngay ở cạnh kế và dùng nó để dành
toán hạng đầu cùng cạnh nếu giữ chế độ và hàng. Nếu cần đổi, chốt mô tả
mới, đợi rỗi theo mục 4.4.5 rồi mới đổi. Không dùng `mm_done` làm điều
kiện nhận. Cấu hình cũ đi theo các yêu cầu đã phát tới hết đường xả.

### 9.2.2. Xác nhận

| Nguồn → điều phối | Xung và trường đi kèm |
|---|---|
| Ghi embedding, RMSNorm | `emb_done`, `norm_done` sau ghi cuối của lần chạy |
| Mảng | `mm_done` khi cột 63 của tile cuối mô tả vào FIFO xả |
| Đường ghi activation | `q_done`, `ctx_done`, `product_done`, `res_write_done` |
| Bộ gom KV, khối residual | `kv_done`, `sum_done` tương ứng |
| Argmax | `arg_done` và mức `best_id:16` giữ tới khi trả token |
| DMA | `global_done`, `dma_done`, `drain_done`, `rd_fault` kèm `rd_addr:MEM_AW`, `wr_fault` kèm `wr_addr:MEM_AW` |

: Cạnh xác nhận theo [mục 8.4.3](08-bo-dieu-phoi.md#843-xác-nhận-kết-quả)
và mục 5.9–5.10. Khi vào DRAIN mà DMA đã rỗng, phát `drain_done`
ở chu kỳ DRAIN đầu. Hai lỗi DMA độc lập, điều phối chọn theo mục 8.5.3.

Giữ bit cuối mô tả cùng lần nạp chuỗi xả tới khi ghi cột 63. Các đích
khác nhận biết kết quả cuối từ nhãn, cột và cận của lượt. Với K và V,
giữ hai cờ nhận cuối riêng tới khi bộ gom ghi hết. Xóa các cờ theo
mục 8.4.3, kể cả khi một sự kiện đến trước bước chờ.

## 9.3. DMA và các bộ đệm

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `desc` | DMA → điều phối | Cố định, `index:10, data:32` theo mục 8.2 |
| `desc_ok` | Điều phối → DMA | Xung sau khi kiểm hết bảng đúng, cho phép đọc toàn cục |
| `root` | Điều phối → DMA | Mức, `addr:4 × MEM_AW`, theo thứ tự loại toàn cục ở mục 8.2.1 |
| `lookup` | DMA → bảng địa chỉ | Bắt tay, `u:8`, một yêu cầu được chọn theo mục 8.2.2 |
| `page` | Bảng địa chỉ → DMA | Cố định, `addr:MEM_AW` sau một chu kỳ, đã ghép 12 bit 0 |
| `weight` | DMA → đệm W | Cố định, `lane:2, pos:10, data:512` |
| `record` | DMA → đệm embedding | Cố định, `slot, word:4, data:512`, từ 0…9 |
| `record_free` | Ghi embedding → DMA | Xung kèm `slot` khi đọc byte 575 |
| `param` | DMA → bộ nhớ hệ số | Cố định, `kind:2, half, index:16, data:32` |
| `half` | DMA → RMSNorm, đọc hệ số | Mức, `ok:2, layer:2 × 5` |
| `half_free` | Đọc hệ số → DMA | Xung kèm `layer:5` sau lần đọc down cuối |
| `lm_written` | DMA → đọc hệ số | Mức 6 bit, số yêu cầu $W$ đã ghi xong |
| `lm_free` | Đọc hệ số → DMA | Xung tăng $F$ ở mục 3.2.5 |
| `log_full` | Argmax → DMA | Xung kèm `slot` khi ghi xong cột 63 |
| `log_sel` | DMA → đệm logits | Mức, `slot, word:2` |
| `log_data` | Đệm logits → DMA | Mức 512 bit, từ 0…2 của ngăn đã đầy |
| `log_free` | DMA → argmax | Xung kèm `slot` khi nhận nhịp cuối ngăn |

: Mỗi lần ghi dùng một cổng riêng ở đích. `slot` là bit thấp của $t$
hoặc $p$. DMA giữ trạng thái đầy từng ngăn logits và vị trí byte tới
khi gửi hết theo mục 5.8. Đọc ngăn bằng địa chỉ ổn định trong chu kỳ,
giữ qua mọi lần chờ. Với embedding, từ 9 đánh dấu đủ bản ghi.

`param_kind` bằng 0 cho toàn cục, 1 cho nửa hệ số layer, 2 cho SiLU,
3 cho LM head. `index` đếm từ 32 bit từ đầu từng bảng theo mục 5.6.2,
riêng LM head dùng chỉ số tuyệt đối trước khi lấy modulo 3.072.
`half` chọn nửa của layer và SiLU. Bỏ đệm toàn cục ngay trong DMA.
`global_done` tính cả đệm. Giữ `root` ổn định từ `desc_ok` tới lần
nạp lại. Nếu bảng sai, `kill` thay cho `desc_ok`.

## 9.4. Ghép hai toán hạng

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `w_avail` | Đệm W → mảng | Mức, `split, present:3` theo mục 5.4 |
| `w_take` | Mảng → đệm W | Xung kèm `repeat, last_use, k_len:11` |
| `w_g` | Đệm W → cấp trên | Cố định, `data:512` cho mỗi nhóm $g$ được đọc |
| `act_a` | Mảng hoặc RMSNorm → activation | Bắt tay, `region:3, first:9, k:11, mask:9` |
| `act_q` | Activation → bên đọc A | Cố định, `data:9 × S16` đã xoay, mở rộng dấu |
| `kv_rd` | Mảng → KV | Cố định, `addr:15` theo mục 3.3.4 |
| `kv_q` | KV → cấp trên | Cố định, `data:3 × 512` theo head tăng dần |
| `exp` | FIFO E → cấp trái | Bắt tay, `data:9 × U8` theo query head |
| `left` | Cấp trái → cây phát | Cố định, `data:9 × 18, acc, first, cap` |
| `top_g` | Cấp trên → thanh ghi nhóm $g$ | Cố định, `data:512`, byte $n$ là cột $n$ |

: Mã vùng activation 0…4 lần lượt là residual, đầu vào Linear, Q,
context, product. `first` của `act_a` là token đầu các làn đọc, riêng
QK là token chung và `k` là chiều vật lý. RMSNorm giữ thứ tự làn của
mục 6.12.2. `mask` chỉ bật các nguồn cần đọc trước khi nhân bản làn.

1. Dành một bước khi cả hai nguồn có dữ liệu, cổng A thuộc bên đọc nếu
   cần và có thể dành chỗ xả theo mục 4.7.4 nếu bước mang `cap`.
   Cổng A luôn sẵn sàng cho chủ hiện tại theo mục 7.1.2. Phát `act_a`
   khi nguồn kia và chỗ xả đã sẵn sàng. Chỉ lấy W hoặc phát đọc K
   cùng cạnh bắt tay A. Với PV lấy E và phát đọc V cùng cạnh.
2. Ở chế độ tách, cần cả ba bit `present` và trừ cả ba làn ở `w_take`.
   Ở chế độ chung chỉ xét bit 0 khi đọc lần đầu. `repeat` báo đọc lại,
   `last_use` báo từ cuối lần dùng cuối của tile. Đệm W giữ địa chỉ và
   trả chỗ theo [mục 5.4](05-dma.md#54-luồng-w-và-bộ-đệm-nạp-trước).
   Không lấy khi chế độ W chưa khớp.
3. Gọi `A_LAT`, `W_LAT`, `KV_LAT` là số chu kỳ từ cạnh phát đọc vật lý
   tới dữ liệu, mỗi giá trị ít nhất 1. Dùng cùng độ trễ căn hàng
   bằng giá trị lớn nhất $H$ trong ba tham số cho mọi bước, kể cả
   chu kỳ kết thúc. Trễ E, điều khiển và nguồn nhanh cho đủ $H$.
   Cạnh trái phát sau $H$, cạnh trên nhóm 0 sau thêm `A_TREE_LAT`
   trừ 1. W tách đã trễ địa chỉ $g$ chu kỳ, chỉ trễ thêm $g$ cho
   KV đọc đồng thời. W chung truyền giữa các nhóm theo mục 4.4.2.
4. Khi không dành bước, chèn một chu kỳ trống. Ở đầu ra
   đặt cả ba bit điều khiển bằng 0. Chu kỳ kết thúc chỉ cần chỗ xả,
   không lấy toán hạng. Với PV ngắn, đợi đủ 64 chu kỳ từ bước đầu
   PV tới bước kết thúc. Áp khoảng cách 64 và giữ chỗ tại đầu đường
   căn hàng, trước khi tăng bộ đếm. Mốc phát ở mục 4.4 là đầu ra
   cạnh trái. Đợi rỗi phải tính cả bước còn trên đường căn hàng.

Chỉ bật cổng nhớ được chọn. Một bước đã dành luôn đi tiếp kể cả khi
bước sau thiếu W. Ví dụ PV có $L=1$ lấy đúng một mục E. Các chu kỳ
kéo dài để đủ khoảng cách xả không đọc V hay lấy E lần nữa.

## 9.5. Nhãn và FIFO xả

### 9.5.1. Mã hóa

`drn` là kênh bắt tay từ mảng tới tầng lấy mục. Các trường theo
[mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả).
`drn_tag` rộng 27 bit, bất biến trong 64 cột của một tile.

| Bit | Tên | Giá trị |
|---|---|---|
| 26…22 | `layer` | `mm_layer` |
| 21…18 | `op` | `mm_op` |
| 17 | `split` | `mm_split` |
| 16…8 | `token` | Token đầu của khối đang xả, tính trong lượt |
| 7…0 | `index` | Tile $j$, vòng $p$, khối key $b$ hoặc 0 với PV |

: `index` chứa được cả vòng 255 của LM head. Không đưa số vòng
256 vào trường chỉ số. `token` bằng $t_0+9i$ khi chung, bằng $t_0$
khi tách. Không cộng $L_{prev}$ vào nhãn.

| Phép | Token của làn $m$ | Kênh hoặc tọa độ |
|---|---|---|
| Linear chung | `token` $+m$ | $64j+c$ |
| Linear tách, LM head | `token` $+r$ | $64(3p+g)+c$ |
| QK | `token` | Head $m$, key $64b+c$ |
| PV | `token` | Head $m$, chiều $c$ |

: $g=\lfloor m/3\rfloor$, $r=m\bmod3$. Xét `drn_mask` trước khi
dùng tọa độ. Với QK, kiểm thêm key theo mục 6.10.1. Ở layer cuối,
$T=512$, Q vòng 0 có `token` = 511, ba làn 0, 3, 6 ứng với ba head
0, 1, 2 của **cùng** token 511. K và V vẫn dùng cả lượt.

### 9.5.2. Lưu và trả chỗ

Khi dành bước đầu tile, chốt nhãn và mặt nạ. Bước có `cap` chuyển
**nhãn cũ** cùng tổng cũ, kể cả khi thay nhãn ngay cạnh đó.
Đặt $B=$ `DRN_FIFO_DEPTH` $/64$. Dùng vòng $B$ ngăn, mỗi ngăn
64 từ 288 bit và một bản nhãn kèm mặt nạ 36 bit.

- Mỗi `cap` dành nguyên một ngăn trống ở đuôi. Ghi nhãn và mặt nạ
  một lần. Sau nắn lệch, ghi cột 0…63 vào ngăn ấy, mỗi chu kỳ một từ.
  Theo dõi số từ đã ghi chưa lấy riêng với số ngăn đã dành.
- Cho đọc ngay khi có từ đã ghi, kể cả trước cột 63. Đọc trước một
  từ vào thanh ghi đầu, cho thay ngay khi bắt tay. Với RAM đồng bộ
  một chu kỳ, chỉ phát đọc khi thanh ghi trống hoặc được lấy tại
  cạnh này và còn từ chưa đọc. Tính thanh ghi này trong sức chứa.
- `drn_col` là bộ đếm 6 bit phía lấy, `drn_last` là so bằng 63.
  Giữ toàn bộ mục khi chờ. Chỉ bắt tay cột 63 mới trả ngăn và chuyển
  nhãn đầu. Khi đọc trước qua biên ngăn, ghép đúng nhãn của từ mới.
  Xét số ngăn trống trước cạnh, dùng lại từ chu kỳ sau.

Vì luôn dành 64 từ một lần, khi đầu vòng đã lấy $c<64$ từ, $c$ chỗ
lẻ không đủ dành thêm một tile. Kiểm ngăn trống tương đương kiểm 64
chỗ chưa giữ ở mục 4.7.4. Sau reset hoặc hủy, mọi ngăn trống,
hai con trỏ và số cột về 0, không còn lần ghi hay đọc trước hợp lệ.

## 9.6. Lấy mục và điều khiển hậu xử lý

### 9.6.1. Máy trạng thái

| Trạng thái | Điều kiện và chuyển tiếp |
|---|---|
| Xét đầu | Không có mục thì giữ. Có mục thì xét các điều kiện mục 6.4. Nếu cần đợi đường cũ rỗng, sang Chờ hết. Nếu đủ mọi điều kiện, bắt tay và tiếp tục xét đầu mới ở chu kỳ sau |
| Chờ hết | Giữ nguyên mục đầu, không giữ chỗ cho nó. Đợi $n_{giu}=0$ khi giảm độ trễ. Riêng đầu up đợi cả điều kiện mục 6.13.2. Ngay chu kỳ đủ điều kiện, xét các điều kiện còn lại như ở Xét đầu |

: Khởi đầu ở Xét đầu, chưa có phép trước. Hai trạng thái có thể giải
mã từ mục đầu và các cờ đang giữ. Chỉ một lần `drn_valid` và `drn_ready`
cùng bằng 1 mới cập nhật phép trước, lấy mục, đọc hệ số và giữ chỗ.

Gọi $P$ là tổng `COEF_LAT` và `PP_LANE_LAT`. `COEF_LAT` tính từ
cạnh lấy tới đầu vào làn nhân–dịch, gồm đọc và chọn hệ số. Các đường
dùng thanh ghi cũng căn đủ độ trễ này. Với mục lấy ở cạnh $n$, dành
quyền nhận tại khối theo phép ở cạnh $n+P$. Không đợi tới cạnh đó
mới thử khả năng nhận. Cụ thể, cập nhật trạng thái sau ngay khi lấy.

| Phép | Điều kiện và tài nguyên giữ trước |
|---|---|
| Q, K | Giữ một bit chờ cặp ở đầu vào. Chẵn cần trống và đặt bit. Lẻ cần bit đã đặt của cùng cặp, xóa bit và khóa lần lấy lẻ kế trong 17 chu kỳ tiếp |
| O, down, gate, up | Khóa 5 chu kỳ tiếp giữa hai lần lấy cùng khối. O, down và up dành cổng B cho ba chu kỳ từ $n+P$ |
| QK | Cột 0 khối 0 chiếm quyền ghi hàng điểm trống. Trả khi phát đọc key cuối theo mục 6.10.4 |
| PV | Chép 9 cặp chuẩn hóa đúng layer và token cùng mục. Cho trả thanh ghi sau khi lấy cột 63 |
| LM head | Nếu ghi logits, lấy cột 0 phải chiếm ngăn trống. Giữ qua cả 64 cột, chuyển sang đầy khi ghi thực cột 63, trả bởi `log_free` |
| V | Không giữ thêm tài nguyên ngoài chỗ ra và hệ số |

: Các khoảng cách tính giữa cạnh lấy, bằng khoảng cách giữa cạnh nhận
vì $P$ chung. Bit chờ cặp đi theo thứ tự FIFO. Kiểm nhãn cặp tại
thanh ghi chẵn ở mục 6.9.5. Các lần đọc B thuộc hai khối khác nhau
được ngăn bởi RMSNorm. Khi chờ, đường đã phát, bộ đếm khoảng cách,
đường ghi đích và DMA vẫn tiến.

### 9.6.2. Thời điểm trả chỗ

`PP_OUT_DEPTH` tính cả mục đang ghi dở. FIFO ra không chuyển thẳng
mục vừa ghi tới đích trong cùng cạnh. Xét số chỗ **trước cạnh**.
Gọi $a$ là số lấy, $e$ số vào FIFO ra, $f$ số rời pipeline không
vào FIFO, $w$ số mục hoàn tất tại đích trong cạnh đang xét.

$$
n'_{giu}=n_{giu}+a-e-f,\qquad n'_{ra}=n_{ra}+e-w.
$$

Với độ sâu $N$ của FIFO ra, cả hai bộ đếm rộng
$\lceil\log_2(N+1)\rceil$ bit.
Luôn có $0\le n_{giu}+n_{ra}\le$ `PP_OUT_DEPTH`. Xét từng đường
kết thúc độc lập, kể cả khi một cột chẵn vào thanh ghi chờ cùng
cạnh một cặp cũ vào FIFO. Không cho hai mục cùng ghi FIFO một cạnh.

| Đường | $D_{PP}$ từ lúc lấy | Sự kiện |
|---|---|---|
| V, PV | $P$ | $e$ |
| Q, K chẵn | $P$ | $f$ |
| Q, K lẻ | $P+$ `ROPE_LAT` | $e$ |
| O, down | $P+$ `RES_LAT` | $e$ |
| gate, up | $P+$ `FFN_LAT` | $e$ |
| QK, LM head | $P+$ `QK_LAT` hoặc $P+$ `ARG_LAT` | $f$ khi hoàn thành mục |

: Khi so độ trễ giữa hai phép ở mục 6.4 dùng đường dài nhất của mỗi
phép. Trong cùng Q hoặc K, cột chẵn không ghi FIFO. Các mục lẻ giữ
thứ tự. `QK_LAT` và `ARG_LAT` tính từ nhận mã bão hòa đến cập nhật
trạng thái tương ứng, cùng giới hạn mục 6.7.

Nếu đích luôn nhận, mục không vào FIFO trả chỗ ở cạnh $n+D_{PP}$,
mục vào FIFO sớm nhất ở $n+D_{PP}+1$. Chỗ trả chỉ có thể dùng ở
chu kỳ tiếp. Để không hụt nhịp vì chỗ ra khi lấy liên tục, yêu cầu

$$
D_{PP}(\mathrm{QK})+1 \le 32,\qquad D_{PP}(\mathrm{PV})+2 \le 32
$$

với cấu hình 32 mục. Thay 32 bằng độ sâu thực khi đổi cấu hình.
Với PV và $P=30$, mục lấy ở cạnh 0 vào FIFO ở cạnh 30, ghi đích
ở cạnh 31, nhường chỗ cho mục thứ 33 ở cạnh 32. Khi đích chậm,
dừng lấy theo tổng hai bộ đếm, không dừng pipeline.

## 9.7. Các đường nội bộ của hậu xử lý

### 9.7.1. Hệ số và các làn

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `coef_rd` | Tầng lấy, chép hoặc RMSNorm → hệ số layer | Cố định, `en:9, addr:9 × 11` theo bank |
| `coef_q` | Hệ số layer → bên đọc | Cố định, `data:9 × 32` |
| `lm_rd`, `lm_q` | Tầng lấy → hệ số LM head, trả về tầng chọn | Cố định, `addr:10` chung ba bank, trả `data:3 × 32` |
| `lane` | Chọn hệ số → 9 làn | Cố định, `acc:9 × S30, mul:9 × 16, shift:9 × 4, recip:9 × 17, power:9 × 5` |
| `sat` | 9 làn → khối theo phép | Cố định, `data:9 × S16` mở rộng dấu |
| `result` | Khối theo phép hoặc đường thẳng → FIFO ra | Cố định, `data:9 × 16` |
| `out` | FIFO ra → chọn đích | Bắt tay, cùng trường với `result` |

: Từ `lane` tới `out` mang thêm `tag:27, mask:9, col:6`.
Với up, chuyển cả 1 hoặc 3 từ hệ số tích 32 bit tới FFN, căn cùng
`sat`. Với RoPE, `result` chứa hai byte theo mục 6.9.5. `out_ready`
chỉ lên khi hoàn thành toàn bộ mục, kể cả chiều thứ hai của Q và K.

Hai đường đọc hệ số trả sau `COEF_RD_LAT` chu kỳ, từ 1 tới
`COEF_LAT`. Chọn chủ theo mục 6.3, 6.12, không đọc bank bị tắt.
Đường chép chạy 313 lần đọc rồi đợi lần ghi cuối. Trả nửa layer
và ngăn hệ số LM khi dữ liệu cuối đã được chốt ở đầu ra bộ nhớ.
Cổng mỗi bản số học ở mục 2.6.3 gồm `in_valid`, toán hạng theo
mục tính tương ứng, `out_valid` và kết quả sau `LAT` theo mục 2.3.4.

### 9.7.2. Ghi và đọc lại

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `act_b` | Residual hoặc FFN → activation | Cố định, `region:3, mask:9, t:9 × 9, k:9 × 11` |
| `old` | Activation → bên đọc B | Cố định, `data:9 × S16`, SiLU lấy 12 bit thấp |
| `write` | Chọn đích, embedding hoặc RMSNorm → activation | Bắt tay, trường của `act_b` và `data:9 × S16` |
| `collect` | Chọn đích → bộ gom KV | Bắt tay, `tag:27, mask:9, dim:6, data:9 × S8` |
| `kv_wr` | Mỗi bộ gom → bank KV tương ứng | Cố định, `addr:15, bytes:64, data:512`, mỗi bit cho phép một byte |
| `square` | Residual hoặc embedding → bảng tổng | Cố định, `en:9, addr:9 × 6, data:9 × 40` theo bank |
| `sum_rd`, `sum_q` | RMSNorm → bảng tổng, trả về RMSNorm | Cố định, `t:9`, trả `data:40` sau một chu kỳ |

: Tọa độ theo mục 9.5.1. Mỗi lần ghi Q hoặc K tách thành hai
lần chuyển theo chiều tăng, giữ bit đã chuyển chiều đầu. `collect`
chỉ chuyển khi mọi bank liên quan cùng nhận được. Khi đã mở tile,
giữ đúng nửa gom tới hết chiều 63.

Cổng B phục vụ đọc trong ba chu kỳ từ `act_b_valid`. Trả đủ các
làn đồng thời sau `B_LAT` $\ge 3$ chu kỳ kể từ cạnh đầu, căn trong
`RES_LAT` hoặc `FFN_LAT`. Khi ghi, giữ mặt nạ làn còn thiếu,
mỗi bank chọn làn thấp nhất chưa ghi. Tạm giữ mặt nạ khi bị đọc
chiếm cổng. Chỉ bắt tay `write` ở lần ghi cuối. Embedding dùng
làn 0. RMSNorm dùng các làn ở mục 6.12.2 và có riêng hai cổng.

### 9.7.3. Softmax và chuẩn hóa

| Kênh | Nguồn → đích | Loại và trường |
|---|---|---|
| `row` | QK → tạo E | Bắt tay, `layer:5, t:9, keys:10, max:9 × S8` |
| `score_rd`, `score_q` | Tạo E → bộ đệm điểm, trả về tạo E | Cố định, `key:9`, trả `data:9 × S8` |
| `eg` | Tạo E → FIFO E | Cố định, `data:9 × U8` |
| `den` | Tạo E → thanh ghi tổng | Cố định, `layer:5, t:9, sum:9 × 17` |
| `div_in`, `div_out` | Thanh ghi tổng → bộ chia → thanh ghi chuẩn hóa | Cố định, `sum:17`, trả `recip:17, power:5` sau `DIV_LAT` |

: `score_q` trả sau `SCORE_LAT` chu kỳ. `EG_LAT` từ phát đọc
đến ghi `eg` gồm cả `SCORE_LAT`. Dùng quy tắc FIFO có mục ra ở
mục 9.6.2 với `EG_FIFO_DEPTH` và `EG_LAT`. Áp dụng tương tự cho
`EMB_FIFO_DEPTH` với `EMB_LAT` từ phát đọc byte đến ghi FIFO.

Chốt `row` sau cột 63 cuối kể cả cột bị che. Duyệt key hợp lệ,
đẩy tổng đã cộng key cuối. Phát chín mẫu chia theo head tăng dần,
giữ layer và token từ mẫu đầu, đếm đầu ra hợp lệ tới mẫu thứ chín.
Không đợi chia để mở `exp`. Trạng thái và điều kiện trả từng vùng
theo mục 6.10.3–6.10.4.

Các tham số độ trễ là số cạnh nguyên không âm, cố định khi tổng hợp.
Chọn theo mục 2.3.4, kiểm cả giới hạn từng FIFO, nhịp mục 6.7 và
[ngân sách toàn đường](07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode).
Không dùng các giá trị ngân sách làm bộ đếm chờ.

### 9.7.4. RMSNorm, SiLU và embedding

| Kênh | Nguồn → đích | Trường và thời điểm |
|---|---|---|
| `norm_u` | Bước 1 → bảng chuẩn hóa | `t:9, u:14, e:S5` sau `N1_LAT` kể từ lần đọc tổng |
| `norm_vec` | Bảng chuẩn hóa → bước 2 | `u:9 × 14, e:9 × S5` theo làn, một chu kỳ sau đặt đọc `act_a` |
| `gamma` | Hệ số layer hoặc bảng gamma cuối → bước 2 | `data:32`, cùng kênh $k$ với `act_a`, sau `COEF_RD_LAT` |
| `norm_y` | Bước 2 → đường ghi | `block:6, k:10, mask:9, data:9 × S12` sau `N2_LAT` kể từ `act_a` |
| `silu_rd`, `silu_q` | FFN → bảng SiLU, trả về FFN | `half, en:2, addr:2 × 12`, trả `data:2 × S12` sau `SILU_LAT` |
| `emb_x` | Đổi mã embedding → FIFO ra và tính tổng | `t:9, k:10, data:S8` sau `EMB_LAT` kể từ lần đọc byte |

: Các kênh cố định. Bước 1 chỉ đặt đọc tổng sau khi có hệ số
vô hướng. Bước 2 chỉ phát sau lần ghi `norm_u` cuối, căn ba
nguồn với nhau rồi ghi liên tục từng kênh. Dùng số khối `block`
và mặt nạ để khôi phục token theo mục 6.12.2. `N1_LAT` gồm
đọc tổng và nội suy. `N2_LAT` gồm độ trễ lớn nhất trong các đường
đọc và toàn bộ phép tính bước 2. `SILU_LAT` ít nhất một chu kỳ,
phải trả cả làn cuối trong `FFN_LAT`. Lịch địa chỉ theo mục 6.13.2.

Khối embedding giữ chỉ số ngăn và bộ đếm byte nội bộ theo mục 6.14.3.
Cộng bình phương một lần ở `emb_x_valid`, không cộng lại khi FIFO
chờ ghi. Đầu FIFO dùng bắt tay `write`. Với cả hai nguồn ghi
embedding và RMSNorm, mở rộng dấu thành S16 trước khi ghi.

## 9.8. Tín hiệu đo

Khối thống kê lấy mẫu song song với các đích chức năng. Đầu vào
không có `ready`, không điều khiển ngược nguồn. Đầu ra duy nhất là
[cổng đọc](10-quan-sat.md#104-đọc-bộ-đếm).

| Nguồn | Tín hiệu đưa tới khối thống kê | Ý nghĩa |
|---|---|---|
| Điều phối | `cmd_valid`, `cmd_ready`, `st_busy`, `kill`, `phase:4` | `phase` từ 0 đến 8 theo thứ tự trạng thái ở mục 8.3.2 |
| Điều phối | `mm_valid`, `mm_ready`, `mm_layer:5`, `mm_op:4`, `layer_end`, `attn_end` | Hai xung cuối là điều kiện đã đủ ghi và tổng bình phương của down, O tại đúng cạnh chuyển bước |
| Mảng | `array_event:3`, `drn_valid`, `drn_ready` | Mã 1…7 theo thứ tự ưu tiên ở mục 10.3.2, 0 nếu không có sự kiện |
| DMA | `rd_fire`, `wr_fire`, `rd_pending`, `w_full` | Hai lần chuyển dữ liệu, mức còn yêu cầu đọc và điều kiện chặn riêng do đầy khe |
| Cổng token | `tok_out_valid`, `tok_out_ready` | Phân biệt giữ token và đã trả |

: Đếm theo [mục 10.3](10-quan-sat.md#103-đếm-chu-kỳ-và-lưu-lượng).
`array_event` mã hóa kết quả chọn nguyên nhân, không lấy mã nhỏ
nhất khi nhiều điều kiện cùng đúng. `rd_fire`, `wr_fire` là tích
logic của `valid` và `ready` trên từng kênh dữ liệu. Chỉ đưa các
bit sự kiện vào khối đếm. Giữ các đường dữ liệu rộng ở khối nguồn.
