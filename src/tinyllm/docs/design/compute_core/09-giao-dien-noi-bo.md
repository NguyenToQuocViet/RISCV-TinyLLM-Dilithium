---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 9. Giao diện giữa các khối bên trong

## 9.1. Quy ước cổng và thời gian

Một nhóm tín hiệu gồm các tín hiệu đi cùng nhau trong một lần truyền giữa hai
khối. Tên nhóm đứng đầu tên các tín hiệu thành phần. Ví dụ, nhóm `id` truyền
`id_t` rộng 9 bit và `id_token` rộng 16 bit. Bên phát đưa ra `id_valid`, bên
nhận đưa ra `id_ready`. Bên nhận lấy cả hai giá trị ở cạnh lên của `clk` khi
`id_valid` và `id_ready` cùng bằng 1.

**DR-09-01** Nối cổng ra của khối nguồn với cổng vào cùng tên ở khối đích
theo các bảng nối dây. Mỗi tín hiệu phải đúng hướng, độ rộng, dấu và thứ tự
phần tử.

- Trong các bảng, cách viết gọn `data:32` trong nhóm `x` chỉ tín hiệu `x_data`
  rộng 32 bit. Ký hiệu S chỉ số có dấu. Mặc định là số không dấu. Tín hiệu
  một bit có thể được ghi bằng tên.
- **DR-09-02** Các trường của descriptor và tag mà phép không dùng được đặt bằng 0. Làn bị
  che (bit mask bằng 0) có thể vẫn cho ra một giá trị vật lý, nhưng giá trị này
  không được làm thay đổi trạng thái số học của token.

| Kiểu truyền | Tín hiệu điều khiển của nhóm `x` | Cạnh chuyển |
|------|-----------------|----------------------|
| Handshake | Bên phát đưa ra `x_valid`, bên nhận đưa ra `x_ready` | Cả hai bằng 1 |
| Cố định | Bên phát đưa ra `x_valid` | Bên nhận lấy dữ liệu ở mỗi cạnh lên của `clk` có `x_valid = 1` |
| Xung | Bên phát đưa ra tín hiệu một bit mang tên ghi trong bảng | Mỗi cạnh bằng 1 là một sự kiện, kể cả hai cạnh liên tiếp |
| Mức | Chỉ có các tín hiệu ghi trong bảng | Đích lấy mẫu ở cạnh cần dùng giá trị |

: **DR-09-03** Kiểu truyền của các nhóm tín hiệu. Kiểu cố định có độ trễ cố định và dùng `valid` làm tín hiệu điều khiển duy nhất.

- Mỗi nhóm truyền tối đa một lần mỗi chu kỳ. Bên nhận lấy các tín hiệu của
  nhóm ở cùng một cạnh.
- **DR-09-04** Một yêu cầu đọc kiểu cố định phát ở cạnh $n$ trả đúng một kết quả ở cạnh $n+D$
  nếu chưa bị hủy, với $D$ là độ trễ của đường đọc. Bit valid vẫn được dịch qua
  các tầng khi bên phát ngừng phát. Chỉ số và mask phải được làm trễ cùng với
  dữ liệu.
- **DR-09-05** Quyết định nhận hay không nhận ở một cạnh dựa trên trạng thái ngay trước cạnh
  đó.
- Dữ liệu không valid không được gây ra lần ghi, làm thay đổi tổng hay tag, hoặc
  tạo xung hoàn tất.

**DR-09-06** Tất cả module nhận `clk` và `rst_n`. Khi phát hiện lỗi trong lượt, bộ điều phối
đặt tín hiệu mức `halt`, cấm DMA chọn yêu cầu mới từ chu kỳ sau, rồi phát `kill`
một chu kỳ sau đó, trong một chu kỳ ([mục 8.5.2](08-bo-dieu-phoi.md#852-dừng-và-phục-hồi)).
Tại cạnh có `kill`, thứ tự ưu tiên là reset, hủy, rồi cập
nhật bình thường. `kill` xóa bit valid của cả các lần đọc đã phát nhưng chưa trả
dữ liệu. Nội dung các bộ nhớ dữ liệu không bị reset. DMA và slot logits giữ lại
phần giao dịch chưa hoàn tất theo [mục 5.9](05-dma.md#59-lỗi-phản-hồi). Bộ đếm hiệu
năng vẫn quan sát các giao dịch ở cổng ngoài tới khi xong bước hoàn tất giao dịch.

**DR-09-07** Các cổng ngoài ở phần 0 được nối như sau.

- Cổng lệnh, trạng thái và token nối với bộ điều phối. Ngoại lệ là dữ liệu token
  ra lấy từ khối argmax và các tín hiệu `perf_*` nối với khối thống kê.
- Cổng bộ nhớ nối với DMA.

Các cổng trong phần này là ranh giới chức năng, có hiệu lực kể cả khi hai khối
được ghép trong cùng một module RTL.

**DR-09-08** Bảng quy định khối nào cập nhật từng trạng thái dùng chung và
sự kiện nào làm trạng thái đó thay đổi.

| Đối tượng | Khối cập nhật | Khi nào cập nhật |
|---|---|---|
| Yêu cầu đọc hoặc ghi ở cổng bộ nhớ | DMA | Bắt đầu theo dõi tại cạnh chọn yêu cầu. Kết thúc theo dõi khi nhận beat đọc cuối hoặc phản hồi ghi, kể cả khi lượt bị hủy. |
| Nửa bộ đệm hệ số layer và SiLU | DMA | Đánh dấu nửa trống là `LOADING` khi chọn yêu cầu nạp đầu tiên. Hậu xử lý phát `half_free` sau khi lần đọc hệ số cho entry drain cuối của down đã tới RAM; DMA nhận xung này ở cạnh thứ năm sau cạnh lấy entry đó. DMA có thể dùng lại nửa đó từ chu kỳ sau. |
| Bộ đệm trọng số W | DMA | Giữ chỗ khi chọn yêu cầu đọc. Chỉ tính một word là sẵn sàng khi word đó đã được ghi vào bộ đệm. Ở chế độ tách, giải phóng slot khi nhóm 2 đọc word cuối của slot. Ở chế độ chung, giải phóng vùng của tile khi `last_use = 1`. |
| Slot của FIFO drain | Matmul engine | Giữ chỗ một slot khi issue bước có `cap`. Slot dùng lại được từ chu kỳ sau cạnh tầng lấy entry nhận cột 63. |
| Tài nguyên hậu xử lý | Tầng lấy entry | Giữ chỗ tài nguyên tại cạnh `drn_valid` và `drn_ready` cùng bằng 1. Thời điểm dùng lại tùy từng đường xử lý, theo mục 9.6. |
| Ô tổng bình phương | Bảng tổng bình phương | Nhận qua `square` ba mã của một bước residual, cộng vào tổng và ghi khi bước mang `write`; nhận qua `total` tổng đã xong của một token embedding và ghi thẳng. Phát `sum_done` ở chu kỳ sau lần ghi entry có `last = 1`. |
| Cờ hoàn tất công việc | Bộ điều phối | Xét xung hoàn tất đã qua một thanh ghi cùng với cờ đã ghi từ chu kỳ trước. Nếu đã dùng để chuyển bước thì xóa cờ. Nếu chưa dùng thì ghi nhớ để xét ở chu kỳ sau, theo mục 8.4.3. |

: Thời điểm cập nhật các trạng thái dùng chung.

Tại cạnh lên của `clk`, mỗi khối thực hiện reset nếu reset có hiệu lực.
Khi reset không có hiệu lực và `kill = 1`, khối vô hiệu hóa công việc nội bộ
của lượt, kể cả các lần ghi và cờ hoàn tất lẽ ra được cập nhật tại cạnh đó.
DMA vẫn ghi nhận các lần handshake ở cổng bộ nhớ và hoàn tất các giao dịch đã
chọn theo [mục 5.9](05-dma.md#59-lỗi-phản-hồi). Các bộ đếm cổng bộ nhớ tiếp
tục cập nhật theo [Phần 10](10-quan-sat.md#1032-chỉ-số-toàn-lượt) tới hết
`DRAIN`. Ở các cạnh còn lại, mỗi khối cập nhật theo quy tắc hoạt động của nó.

## 9.2. Phát công việc và nhận kết quả

### 9.2.1. Cấu hình

| Nhóm tín hiệu | Nguồn → đích | Kiểu truyền | Tín hiệu và độ rộng |
|---|---|---|---|
| `start` | Điều phối → DMA, hậu xử lý | Cố định | `start_prev` (10 bit), `start_count` (10 bit), `start_logits` (1 bit). Riêng DMA nhận thêm `start_load` (1 bit), `start_model_addr` (`MEM_AW` bit), `start_logits_addr` (`MEM_AW` bit) |
| `model` | Điều phối → DMA, mảng, hậu xử lý | Mức | `model_ok` (1 bit), `model_layers` (5 bit), `model_hidden` (10 bit), `model_ffn` (11 bit), `model_heads` (4 bit), `model_kv_heads` (2 bit), `model_dim` (7 bit), `model_vocab` (16 bit) |
| `run_enable` | Điều phối → DMA | Mức | `run_enable` (1 bit) cho phép các luồng 2–5 chạy |
| `id` | Điều phối → DMA | Handshake | `id_t` (9 bit) là vị trí token trong lượt. `id_token` (16 bit) là ID dùng để chọn bản ghi embedding |
| `emb` | Điều phối → ghi embedding | Handshake khởi động | Khối ghi embedding dùng `start_count` đã chốt |
| `norm` | Điều phối → RMSNorm | Handshake | `norm_kind` (2 bit), `norm_layer` (5 bit), `norm_first` (9 bit), `norm_count` (10 bit) |
| `copy` | Điều phối → đọc hệ số | Handshake | `copy_layer` (5 bit) |
| `mm` | Điều phối → mảng | Handshake | Xem bảng descriptor `mm` bên dưới |

: **DR-09-09** Các nhóm tín hiệu cấu hình.

- `start_valid` bằng 1 đúng một chu kỳ, ngay sau cạnh nhận lệnh hợp lệ. $L_{prev}$, $T$ và
  `cmd_logits_en` được chốt cho cả lượt.
- Bộ điều phối phát thêm `clear` (1 bit), bằng 1 ở cùng chu kỳ với `start_valid`
  và với `kill`. Hậu xử lý dùng tín hiệu này để xóa trạng thái của lượt.
- Bảy tín hiệu tham số của `model` xếp theo thứ tự ở mục 1.3.2, và chỉ được dùng
  khi `model_ok` bằng 1.
- `norm_kind` bằng 0 cho RMSNorm trước attention, 1 cho RMSNorm trước FFN và 2
  cho RMSNorm cuối.
- Các bước không thuộc layer decoder nào dùng giá trị layer 31.

| Tín hiệu của `mm` | Bit | Giá trị tại cạnh nhận |
|-------|----|-------------------------------|
| `mm_op`, `mm_layer` | 4, 5 | Mã phép của [mục 8.5.3](08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi), layer của phép |
| `mm_split`, `mm_row_en` | 1, 9 | Chế độ và mask hàng, được bộ điều phối giải mã một lần từ `mm_op` và `mm_count` theo mục 4.2.3 và 4.8.6 |
| `mm_first`, `mm_count` | 9, 10 | $t_0,C$ của phép. QK và PV có $C=1$ |
| `mm_k_len`, `mm_keys` | 11, 10 | Số bước tích $K$; số key $L$, chỉ dùng cho QK và PV |
| `mm_base`, `mm_span` | 5, 9 | Chỉ số đầu và **số lượng** tile chung, vòng tách hoặc khối key |

: **DR-09-10** Các tín hiệu của descriptor `mm`.

- `mm_base` bằng $a$ cho gate và up, bằng 0 cho các phép khác.
- `mm_span` bằng 1 cho PV và cho mỗi nhánh gate/up, bằng $\lceil L/64\rceil$ cho QK
  và bằng 256 cho LM head. Với các Linear còn lại, `mm_span` là số tile hoặc số
  vòng của phép. Giá trị lớn nhất là 256 nên vừa 9 bit.
- Trong mỗi descriptor, chỉ số chạy từ `mm_base` tới `mm_base + mm_span − 1`. Phép cộng này
  phải được tính đủ rộng trước khi thu hẹp.
- Số khối token ở chế độ chung là $\lceil C/9\rceil$.
- Hai nguồn toán hạng được giải mã từ `mm_op` theo
  [mục 8.4.1](08-bo-dieu-phoi.md#841-descriptor).

- **DR-09-11** **`norm`:** bộ điều phối đặt `norm_valid` khi residual và tổng bình phương đã
  được ghi đủ. Khối RMSNorm đặt `norm_ready` khi khối đang rỗi, đã có quyền dùng
  cả hai cổng của bộ đệm activation, và nửa hệ số của đúng layer đã sẵn sàng. Với
  RMSNorm cuối, khối kiểm tra hệ số toàn cục thay cho nửa hệ số.
- **`emb`:** bộ điều phối đặt `emb_valid` khi đã vào trạng thái `EMB`. Khối ghi
  embedding nhận một lần khi rỗi, kể cả khi chưa có bản ghi nào.
- **DR-09-12** **`copy` và `mm`:** `copy_valid` và `mm_valid` được giữ độc lập tới khi từng
  nhóm được nhận. Khối chép hệ số chỉ nhận khi đủ điều kiện ở mục 6.3.2. Nếu
  mảng nhận `mm` trước, chỉ có tầng lấy entry của layer mới phải chờ tới khi chép
  xong.
- **`id`:** dữ liệu lấy từ thanh ghi chờ ID của bộ điều phối.
- **DR-09-13** **Mảng nhận `mm`** khi chưa giữ descriptor nào, hoặc ngay tại cạnh
  issue chu kỳ kết thúc của phép trước. Mảng chốt descriptor tại cạnh nhận và issue
  toán hạng đầu sớm nhất ở cạnh kế tiếp nếu đủ điều kiện ở mục 9.4. Nếu cần đổi chế độ hoặc `mm_row_en`, mảng
  chốt descriptor mới rồi đợi tới khi rỗi theo mục 4.4.5. Cấu hình cũ vẫn đi theo các bước đang
  trong pipeline.

### 9.2.2. Xác nhận

| Nguồn → điều phối | Xung và trường đi kèm |
|-----------|---------------------------------|
| Ghi embedding, RMSNorm | `emb_done`, `norm_done` |
| Chọn đích | `q_done`, `ctx_done`, `product_done`, `res_write_done`, phát tại lần chuyển cuối xác định theo `out_tag, out_col`, kể cả lần ghi chiều thứ hai của Q |
| Bộ gom KV | `kv_done`, khi đã nhận entry cuối của cả K và V và lần ghi cuối đang vào KV cache |
| Bảng tổng bình phương | `sum_done`, sau lần ghi entry có `last` của O hoặc down, hoặc tổng cuối của embedding. Trong `EMB`, xung này được chuyển tới khối ghi embedding |
| Argmax | `arg_done`, và tín hiệu mức `best_id:16` giữ tới khi token được trả |
| DMA | `global_done`, `dma_done`, `drain_done`, `rd_fault` kèm `rd_addr:MEM_AW`, `wr_fault` kèm `wr_addr:MEM_AW` |

: **DR-09-14** Các xung xác nhận gửi về bộ điều phối.

Mỗi xung xác nhận phát đúng một lần cho mỗi công việc không bị hủy, tại cạnh hoàn
thành hoặc ở chu kỳ sau đó đối với `sum_done`, `emb_done`, `dma_done` và
`drain_done`. Khối nguồn xác định công việc theo tag của entry đang ghi và các
cờ ở mục 8.4.3, không suy ra từ phép đang phát. Dữ liệu vừa ghi, chỗ vừa giải phóng và
quyền vừa cấp chỉ được dùng từ cạnh sau, trừ những đường được nêu riêng là được
dùng ngay trong cùng cạnh.

- **DR-09-15** `norm_done` phát tại cạnh handshake của lần ghi cuối. `emb_done` phát ở
  chu kỳ sau sự kiện muộn hơn trong hai sự kiện: ghi activation cuối và
  `sum_done` của tổng bình phương cuối.
- `kv_done` phát tại lần ghi vật lý cuối, khi bộ gom đã nhận hết K và V.
  `arg_done` phát tại cạnh cập nhật ứng viên cuối; giá trị `best_id` mới được
  dùng từ cạnh kế tiếp.
- **DR-09-16** `global_done` phát khi bộ tách word xuất word 32 bit thứ 3.071. `dma_done` phát ở
  chu kỳ đầu tiên mà trạng thái đã chốt thỏa điều kiện ở mục 5.10, sớm nhất là chu
  kỳ sau giao dịch cuối. Khi lượt bị hủy, cả hai xung này không được phát.
- **DR-09-17** `drain_done` phát trong trạng thái `DRAIN`, ở chu kỳ sau giao dịch cuối
  cùng. Nếu không còn giao dịch nào, xung phát ngay ở cạnh `DRAIN` đầu tiên.
- Hai xung lỗi `rd_fault` và `wr_fault` độc lập với nhau; thứ tự ưu tiên theo
  mục 8.5.3.

## 9.3. DMA và các bộ đệm

| Kênh | Nguồn → đích | Loại và trường |
|--------|------------|--------------------------|
| `desc` | DMA → điều phối | Cố định, `data:32`. Bộ điều phối đếm chỉ số word theo `desc_valid`, liên tục qua ranh giới 4 KiB |
| `desc_ok` | Điều phối → DMA | Xung phát tại cạnh rời `DESC` khi bảng đúng, cho phép đọc khối toàn cục |
| `root` | Điều phối → DMA | Mức, `addr:4 × MEM_AW`, theo thứ tự loại toàn cục ở mục 8.2.1 |
| `lookup` | DMA → bảng địa chỉ | Handshake, `u:8`, mỗi lần một yêu cầu |
| `page` | Bảng địa chỉ → DMA | Cố định, `addr:MEM_AW` sau một chu kỳ, đã ghép 12 bit 0 |
| `weight` | DMA → bộ đệm trọng số | Cố định, `lane:2, pos:10, data:512` |
| `record` | DMA → bộ đệm bản ghi | Cố định, `slot, word:4, data:512`, với `word` từ 0 tới 9 |
| `record_free` | Ghi embedding → DMA | Xung kèm `slot` khi đọc byte 575 |
| `param` | DMA → bộ nhớ hệ số | Cố định, `kind:2, half, index:16, data:32` |
| `half` | DMA → RMSNorm, đọc hệ số | Mức, `ok:2, layer:2 × 5` |
| `half_free` | Đọc hệ số → DMA | Xung kèm `layer:5`, sau lần đọc hệ số cuối của down |
| `lm_written` | DMA → đọc hệ số | Mức 6 bit, số yêu cầu $W$ đã ghi xong |
| `lm_free` | Đọc hệ số → DMA | Xung tăng $F$ |
| `log_full` | Argmax → DMA | Xung kèm `slot` khi ghi xong cột 63 |
| `log_sel` | DMA → bộ đệm logits | Mức, `slot, word:2` |
| `log_data` | Bộ đệm logits → DMA | Mức, 512 bit, là word 0…2 của slot đã đầy |
| `log_free` | DMA → argmax | Xung kèm `slot`, tại beat dữ liệu cuối khi đã gửi đủ 192 byte |

: **DR-09-18** Các kênh giữa DMA và các bộ đệm. `slot` là bit thấp của $t$ (embedding) hoặc
$p$ (logits).

Mỗi kênh ghi dùng một cổng ghi riêng ở đích.

**DR-09-19** **Bộ đệm bản ghi** thuộc khối ghi embedding. Khối này tự đánh dấu slot đã đủ bản
ghi khi nhận `record_valid` với `word=9`. DMA giữ quyền cấp slot từ lúc nhận ID
tới khi có `record_free`.

**DR-09-20** **Bộ đệm logits** thuộc khối argmax. Bộ đệm gom mỗi 8 cột của một nhóm thành
một đoạn, với dữ liệu nhóm $g$ được làm trễ $g$ chu kỳ. `log_full` phát ở cạnh ghi
đoạn cuối của cột 63 vào bộ đệm. DMA
giữ trạng thái đầy của từng slot và vị trí byte tới khi gửi hết. Địa chỉ đọc
slot phải ổn định trong chu kỳ và được giữ nguyên trong mọi lần chờ. Khi hủy
lượt, áp dụng mục 5.9.

**DR-09-21** **Kênh `param`.** `index` là chỉ số word 32 bit tính từ gốc của từng bảng theo mục
5.6.2.

| `param_kind` | Dữ liệu | Khoảng `index` |
|---|---|---|
| 0 | Khối toàn cục | 0…3.071 |
| 1 | Hệ số layer | 0…9.215 |
| 2 | Bảng SiLU | 0…2.047 |
| 3 | Hệ số LM head | 0…49.151 |

: Các loại dữ liệu của kênh `param`.

- Khi bỏ word đệm của khối toàn cục, chỉ số của các word sau không bị dồn lại. Với
  hệ số LM head, `index` là chỉ số trong cả bảng, trước khi lấy modulo theo kích
  thước bộ đệm.
- `param_half` chỉ có nghĩa với loại 1 và 2. `half_ok[h]` bằng 1 khi nửa $h$
  đang `READY`.
- `global_done` tính cả các word đệm.

**DR-09-22** `root` được giữ từ `desc_ok` tới lần nạp lại model. Nếu bảng sai, bộ điều phối
phát `kill` thay cho `desc_ok`.

## 9.4. Ghép hai toán hạng

| Kênh | Nguồn → đích | Loại và trường |
|------|--------------|--------------------------|
| `w_avail` | DMA → mảng | Mức, `split, present:3` |
| `w_take` | Mảng → DMA | Xung kèm `repeat, last_use, k_len:11` |
| `w_rd` | DMA → đệm W | Cố định, `en:3, pos:3 × 10` theo làn vật lý |
| `w_g` | Bộ đệm trọng số → bộ cấp trọng số | Cố định, `data:512` cho mỗi nhóm được đọc. Ở chế độ chung, tín hiệu chọn làn vật lý được làm trễ cùng lần đọc |
| `act_a` | Mảng hoặc RMSNorm → activation | Handshake, `region:3, first:9, k:11, mask:9` |
| `act_q` | Activation → bên đọc cổng A | Cố định, `data:9 × S16` đã xoay, sắp thứ tự và mở rộng dấu |
| `kv_rd` | Mảng → KV | Cố định, `addr:15` theo mục 3.3.4 |
| `kv_q` | KV → bộ cấp trọng số | Cố định, `data:3 × 512` theo head tăng dần; dữ liệu của head $g$ tới muộn hơn head 0 đúng $g$ chu kỳ |
| `exp` | FIFO E → bộ cấp activation | Handshake, `data:9 × U8` theo query head |
| `left` | Bộ cấp activation → cây broadcast | Cố định, `data:9 × S12, acc, first, cap` |
| `top_g` | Bộ cấp trọng số → thanh ghi đầu nhóm $g$ | Cố định, `data:512`, byte $n$ là cột $n$ |

: **DR-09-23** Các kênh ghép toán hạng.

**DR-09-24** Mã vùng activation (`region`) 0…4 lần lượt là residual, đầu vào Linear, Q,
context và product. `act_a_first` là token đầu của các làn đọc; riêng với QK, đó
là token chung của cả 9 làn và `act_a_k` là chiều sau hoán vị. `act_a_mask` chỉ bật
các nguồn cần đọc, trước khi nhân bản làn cho các hàng.

Với QK, cổng A thực hiện cả hoán vị $F$ ở mục 3.2.3 trong thời gian `A_LAT`. Làn
$h$ của `act_q` đã là head $h$, nên bộ cấp activation không hoán vị lại. Với
RMSNorm, dữ liệu theo thứ tự làn ở mục 6.12.2.

Một bước toán hạng được xử lý như sau.

1. **DR-09-25** **Issue bước.** Mảng issue một bước khi thỏa tất cả các điều kiện sau.
   - Cả hai nguồn có dữ liệu.
   - Nếu bước cần cổng A thì cổng A đang thuộc về bên đọc.
   - Nếu bước mang `cap` thì đã giữ chỗ được một slot drain theo mục 4.7.4.

   Cổng A luôn sẵn sàng cho khối đang có quyền dùng nó. Mảng chỉ phát `act_a` khi
   nguồn toán hạng còn lại và slot drain đã sẵn sàng. Mảng chỉ lấy W, hoặc chỉ phát
   lệnh đọc K, ở đúng cạnh handshake `act_a`. Với PV, mảng lấy $E$ và phát lệnh đọc
   V ở cùng một cạnh.
2. **DR-09-26** **Lấy W.** Mảng chỉ phát `w_take` khi chế độ của mảng khớp với chế độ
   của bộ đệm. `k_len` bằng $K_j$. DMA tự tạo các lần đọc RAM trễ theo từng làn và
   tự giải phóng slot. Các tín hiệu còn lại phụ thuộc chế độ.
   - **Chế độ tách:** DMA đặt `present[g]` bằng 1 khi $c_g>0$. Mảng chỉ lấy W khi
     cả ba bit bằng 1. `repeat` và `last_use` bằng 0.
   - **Chế độ chung:** bit 0 của `present` bằng 1 khi $n_{moi}>0$, hai bit kia bằng
     0. Mảng chỉ kiểm tra bit 0 trong lần đọc đầu của tile. `repeat` bằng 1
     **suốt** từng lần đọc lại. `last_use` chỉ bằng 1 ở word cuối của lần đọc cuối,
     kể cả khi tile chỉ được đọc một lần.
3. **DR-09-27** **Căn chỉnh hai toán hạng.** `A_LAT`, `W_LAT`, `KV_LAT` là số chu kỳ từ
   cạnh phát lệnh đọc vật lý tới khi có dữ liệu. Mỗi giá trị ít nhất bằng 1; cấu hình
   mặc định có cả ba, và `B_LAT`, bằng `URAM_LAT` $+8=12$. Gọi
   $H$ là giá trị lớn nhất trong ba tham số này. Mọi bước, kể cả chu kỳ kết thúc,
   đều đi qua đường căn chỉnh với cùng độ trễ $H$. $E$, tín hiệu điều khiển và các
   nguồn có độ trễ nhỏ hơn $H$ được làm trễ thêm cho đủ $H$.
   - Bộ cấp activation phát bước đó sau cạnh issue $H$ chu kỳ. Bộ cấp trọng số phát
     cho nhóm 0 muộn hơn bộ cấp activation `A_TREE_LAT` − 1 chu kỳ.
   - Trọng số phải tới nhóm $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ. Với W ở chế độ
     tách, độ lệch này đã có sẵn do địa chỉ đọc được làm trễ. Với W ở chế độ chung,
     trọng số được truyền lần lượt qua các nhóm. KV được đọc cùng lúc cho cả ba
     nhóm, và KV cache trả dữ liệu của nhóm $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ.
4. **DR-09-28** **Chu kỳ trống và chu kỳ kết thúc.** Khi không issue được bước nào, mảng
   chèn một chu kỳ trống, với cả ba bit điều khiển ở đầu ra bằng 0. Chu kỳ kết thúc
   chỉ cần đủ điều kiện ở mục 4.7.4, không lấy toán hạng.
   - Điều kiện khoảng cách 64 cạnh và việc giữ chỗ slot drain được xét tại cạnh
     issue, tức ở đầu đường căn chỉnh, trước khi tăng bộ đếm. Chúng không tính theo
     mốc phát $f$ ở mục 4.4.3.
   - Khi đợi mảng rỗi, phải tính cả các bước còn nằm trên đường căn chỉnh.

**DR-09-29** **Bit valid khi đọc W.** `w_rd_valid` bằng OR của các bit cho phép `en`. Từng bit
cho phép được dịch cùng địa chỉ riêng của nó, kể cả khi không có `w_take` mới. Ở
chế độ chung, làn vật lý được chọn theo `en` đã làm trễ, và chỉ `w_0_valid`
được dùng. Ở chế độ tách, mỗi `w_g_valid` bằng bit cho phép tương ứng trễ `W_LAT`
cạnh.

**DR-09-30** **Thời điểm của `left` và `top_g`.** Hai kênh này được tính tại cạnh nạp thanh
ghi ra của bộ cấp tương ứng.

- `left` là một bước chung cho cả mảng, **trước** khi được làm trễ theo nhóm ở
  mục 4.4.3. `left_valid = acc || cap`.
- `top_g` nằm trước thanh ghi đầu nhóm và đã được căn theo nhóm $g$. Riêng W ở
  chế độ chung chỉ được cấp qua `top_0`, rồi truyền qua các thanh ghi đầu nhóm. `top_g_valid`
  chỉ báo trọng số của bước có `acc`, sau khi đã căn theo nhóm.
- Theo thứ tự `acc,first,cap`, mã `011` là chu kỳ kết thúc; mã này đi qua đủ các
  độ trễ $H$, $D$, $g$ và mang tag của tile cũ. Mã `000` là chu kỳ trống.

Chỉ các cổng nhớ cần dùng mới được bật. PV với $L=1$ lấy đúng một giá trị $E$
cho mỗi head và đọc V đúng một lần.

**DR-09-31** **Bit valid.** Bit valid được dịch qua từng tầng kể cả khi clock enable
của dữ liệu tắt. Reset và `kill` vô hiệu mọi bước đang trong pipeline, gồm cả
lệnh đọc trễ, điều khiển `cap`, khâu deskew và lần ghi FIFO. Không được suy ra
bit valid từ giá trị còn lại trong DSP hoặc RAM. Tích đầu tiên của mỗi tile luôn
bỏ qua giá trị cũ của P.

## 9.5. Tag và FIFO drain

### 9.5.1. Mã hóa

**DR-09-32** `drn` là kênh handshake từ mảng tới tầng lấy entry, với các trường theo
[mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-entry-drain). `drn_tag` rộng 27 bit và
không đổi trong 64 cột của một tile.

| Bit | Tên | Giá trị |
|---|---|---|
| 26…22 | `layer` | `mm_layer` |
| 21…18 | `op` | `mm_op` |
| 17 | `split` | `mm_split` |
| 16…8 | `token` | Token đầu của khối đang drain, tính trong lượt |
| 7…0 | `index` | Tile $j$, vòng $p$, khối key $b$ hoặc 0 với PV |

: Các trường của tag drain.

`index` là chỉ số tile, vòng hoặc khối key; giá trị lớn nhất là 255, ở vòng cuối
của LM head. Không được ghi số lượng vòng (256) vào trường này. `token` bằng $t_0+9i$ ở chế độ chung và bằng $t_0$ ở
chế độ tách. Giá trị này không cộng $L_{prev}$.

| Phép | Token của làn $m$ | Kênh hoặc tọa độ |
|---|---|---|
| Linear chung | `token` $+m$ | $64j+c$ |
| Linear tách, LM head | `token` $+r$ | $64(3p+g)+c$ |
| QK | `token` | Head $m$, key $64b+c$ |
| PV | `token` | Head $m$, chiều $c$ |

: **DR-09-33** Tọa độ của làn $m$ theo tag, với $g=\lfloor m/3\rfloor$ và $r=m\bmod3$.

Phải xét `drn_mask` trước khi dùng tọa độ; với QK, phải kiểm tra thêm key có hợp
lệ hay không. Ví dụ, ở layer cuối với $T=512$, entry drain Q của vòng 0 có `token` =
511, và ba làn 0, 3, 6 ứng với ba head 0, 1, 2 của **cùng** token 511. K và V ở
layer này vẫn được tính cho cả lượt.

### 9.5.2. Lưu và giải phóng chỗ

**DR-09-34** Khi issue bước đầu của tile, mảng chốt tag và mask của tile đó. Bước có `cap`
gửi **tag cũ** cùng tổng cũ xuống đường drain, kể cả khi tag mới được chốt ở ngay
cạnh đó.

**DR-09-35** FIFO drain được tổ chức thành bộ đệm vòng gồm $B=$ `DRN_FIFO_DEPTH` $/64$ slot. Mỗi slot
chứa 64 word 270 bit, cùng một bản tag và mask dài 36 bit.

- **Giữ chỗ và ghi.** Mỗi bước có `cap` giữ chỗ trọn một slot trống ở cuối hàng
  đợi. Tag và mask được ghi một lần cho cả slot. Sau khâu deskew, cột 0…63
  được ghi vào slot đó, mỗi chu kỳ một word. FIFO đếm riêng số slot đã giữ chỗ và số
  word đang chờ.
- **DR-09-36** **Đọc trước.** RAM trả dữ liệu sau một chu kỳ, nên FIFO có một thanh ghi đầu
  chứa word sắp được lấy. Xét theo trạng thái ngay trước cạnh, gọi:
  - $u$ là số word đã ghi nhưng chưa phát lệnh đọc, $v$ là bit hợp lệ của thanh
    ghi đầu.
  - $w$ là lần ghi ở cạnh này, $a=v\land\texttt{drn\_ready}$ là lần lấy, và
    $r=(u>0)\land(\neg v\lor a)$ là lần phát lệnh đọc.

  Trạng thái mới là $u'=u+w-r$ và $v'=(v\land\neg a)\lor r$. Con trỏ đọc tăng
  khi $r$ bằng 1. Số word chưa lấy phải tính cả $v$. Không được đọc word vừa ghi ở
  cùng cạnh.
- **DR-09-37** **Lấy và giải phóng slot.** `drn_col` là bộ đếm 6 bit ở phía lấy; `drn_last` là kết
  quả so sánh bộ đếm này với 63. Khi phải chờ, toàn bộ entry được giữ nguyên. Chỉ
  khi handshake cột 63, FIFO mới giải phóng slot và chuyển sang tag của slot kế. Khi đọc
  trước qua biên slot, word mới phải được ghép với đúng tag của nó. Số slot trống
  được xét theo trạng thái trước cạnh; slot vừa giải phóng được dùng lại từ chu kỳ sau.

Chỗ luôn được giữ theo cả slot 64 word, và slot chỉ được giải phóng khi đã lấy đủ
64 word. Khi slot đầu mới được lấy $c<64$ word, $c$ chỗ đã trống chưa dùng được
cho tile mới. Do đó, kiểm tra còn một slot trống
tương đương với kiểm tra còn 64 chỗ chưa giữ. **DR-09-38** Sau reset hoặc hủy, mọi slot
trống, hai con trỏ và số cột về 0, và không còn lần ghi hay đọc trước nào hợp
lệ.

**DR-09-39** **Thời gian dùng lại slot.** Nếu đích luôn nhận, slot được giữ chỗ tại cạnh $n$ được
ghi cột cuối ở cạnh $n+H+D+68$; lệnh đọc word này được phát sớm nhất ở cạnh kế
tiếp, và handshake xảy ra sau thêm một cạnh. Vì vậy slot có thể được dùng lại từ cạnh $n+H+D+71$.

Độ sâu 64 ($B=1$) vẫn cho kết quả đúng nhưng buộc mảng phải chờ. Để phát liên
tục các tile QK cách nhau 64 cạnh, cần $H+D+71\le64B$ và đường lấy entry phải luôn
theo kịp. Giá trị mặc định là $B=2$.

## 9.6. Lấy entry và điều khiển hậu xử lý

### 9.6.1. Máy trạng thái

| Trạng thái | Điều kiện và chuyển tiếp |
|------|--------------------------------------|
| Xét entry đầu | Nếu không có entry, giữ nguyên trạng thái. Nếu có entry, xét các điều kiện ở mục 6.4. Khi cần đợi đường xử lý cũ rỗng, sang Chờ pipeline rỗng. Khi đủ mọi điều kiện, handshake lấy entry và xét entry đầu mới ở chu kỳ sau |
| Chờ pipeline rỗng | Giữ nguyên entry đầu và chưa giữ chỗ cho entry này. Khi chuyển sang phép có độ trễ nhỏ hơn, đợi $n_{giu}=0$. Riêng entry đầu của up phải đợi điều kiện ở mục 6.13.2. Ngay ở chu kỳ đủ điều kiện, xét các điều kiện còn lại như ở Xét entry đầu |

: **DR-09-40** Máy trạng thái của tầng lấy entry.

Sau reset, tầng lấy entry ở trạng thái Xét entry đầu và chưa có phép trước. Hai trạng
thái này có thể được giải mã trực tiếp từ entry đầu và các cờ đang giữ, không bắt
buộc có thanh ghi trạng thái. Chỉ khi `drn_valid` và `drn_ready` cùng bằng 1,
tầng lấy entry mới cập nhật phép trước, lấy entry, đọc hệ số và giữ chỗ.

**DR-09-41** Gọi $P$ là tổng của `COEF_LAT` và `PP_LANE_LAT`. `COEF_LAT` tính từ cạnh lấy entry
tới đầu vào làn requant, gồm cả đọc và chọn hệ số. Các đường lấy hệ số từ
thanh ghi cũng được làm trễ đủ `COEF_LAT`. Vì vậy, entry lấy ở cạnh $n$ tới khối
chuyên dụng ở cạnh $n+P$.

Tầng lấy entry phải bảo đảm trước rằng khối chuyên dụng nhận được entry ở cạnh $n+P$,
không đợi tới cạnh đó mới kiểm tra. Để làm được việc này, tầng lấy entry giữ một
bản dự báo trạng thái của khối chuyên dụng và cập nhật nó ngay khi lấy entry.

| Phép | Điều kiện và tài nguyên cần giữ chỗ trước |
|-------|-------------------------------------|
| Q, K | Một bit cho biết thanh ghi chờ cột chẵn đang giữ cột chẵn của một cặp; cột chẵn và cột lẻ chỉ được lấy khi khớp với bit này. Sau khi lấy cột lẻ, không lấy cột Q, K nào trong 16 chu kỳ tiếp theo |
| O, down, gate, up | Sau mỗi lần lấy, không lấy entry nào trong 5 chu kỳ tiếp theo. O, down và up đặt trước chu kỳ đọc cổng B, đúng ở cạnh $n+P$ |
| QK | Cột 0 của khối key 0 chỉ được lấy khi bộ đệm điểm trống, và chiếm quyền ghi bộ đệm này. Quyền được giải phóng khi khối tạo E phát lệnh đọc key cuối |
| PV | Thanh ghi chuẩn hóa đã có 9 cặp của đúng layer và token; các làn đọc cặp từ thanh ghi này. Thanh ghi được giải phóng tại cạnh lấy cột 63 |
| LM head | Nếu bật ghi logits, entry cột 0 chỉ được lấy khi chiếm được một slot trống. Slot được giữ qua cả 64 cột, chuyển sang đầy khi cột 63 được ghi thật và được giải phóng bởi `log_free` |
| V | Không cần tài nguyên nào ngoài chỗ trong bộ đệm ra và hệ số |

: **DR-09-42** Điều kiện và tài nguyên tầng lấy entry phải giữ chỗ trước.

- Các khoảng cách được tính giữa hai cạnh lấy entry. Vì $P$ chung cho mọi phép,
  chúng cũng bằng khoảng cách giữa hai cạnh nhận ở khối chuyên dụng.
- Trạng thái chờ ghép cặp của Q, K đi theo thứ tự FIFO. Hai cột của một cặp đi liền
  nhau trong cùng tile; thanh ghi chờ cột chẵn chỉ giữ mã, còn tag lấy từ cột lẻ.
- Khối residual và khối FFN không bao giờ cùng đọc cổng B, vì giữa O và FFN có
  RMSNorm, còn giữa up cuối và down phải ghi xong toàn bộ tích.
- **DR-09-43** Trong lúc tầng lấy entry chờ, các entry đã phát, bộ đếm khoảng cách, đường ghi
  đích và DMA vẫn tiến.

### 9.6.2. Thời điểm giải phóng chỗ

**DR-09-44** `PP_OUT_DEPTH` tính cả entry đang được ghi dở ra đích. FIFO ra không cho entry vừa
ghi đi thẳng tới đích trong cùng cạnh (không bypass). Số chỗ được xét theo trạng thái
**trước cạnh**. Trong cạnh đang xét, gọi $a$ là số entry được lấy, $e$ là số entry
vào FIFO ra, $f$ là số entry rời pipeline mà không vào FIFO và $w$ là số entry hoàn
tất tại đích.

$$
n'_{giu}=n_{giu}+a-e-f,\qquad n'_{ra}=n_{ra}+e-w.
$$

Với $N$ là độ sâu của FIFO ra, cả hai bộ đếm rộng $\lceil\log_2(N+1)\rceil$ bit
và luôn thỏa $0\le n_{giu}+n_{ra}\le$ `PP_OUT_DEPTH`. Sự kiện kết thúc của từng
đường được xét độc lập, kể cả khi một cột chẵn vào thanh ghi chờ ở cùng cạnh mà
một cặp cũ vào FIFO. **DR-09-45** Hai entry không được cùng ghi vào FIFO ở một cạnh.

| Đường | $D_{PP}$ từ lúc lấy | Sự kiện |
|------|-------------|----------|
| V, PV | $P$ | $e$ |
| Q, K chẵn | $P$ | $f$ |
| Q, K lẻ | $P+$ `ROPE_LAT` | $e$ |
| O, down | $P+$ `RES_LAT` | $e$ |
| gate, up | $P+$ `FFN_LAT` | $e$ |
| QK, LM head | $P+$ `QK_LAT` hoặc $P+$ `ARG_LAT` | $f$ khi hoàn thành entry |

: **DR-09-46** Độ trễ và sự kiện kết thúc của từng đường.

Khi so $D_{PP}$ của hai phép ở mục 6.4, dùng đường dài nhất của mỗi phép. Trong
cùng phép Q hoặc K, cột chẵn không ghi FIFO nên các entry lẻ luôn giữ đúng thứ tự.
`QK_LAT` và `ARG_LAT` tính từ lúc nhận mã bão hòa đến lúc cập nhật trạng thái
tương ứng.

**DR-09-47** Nếu đích luôn nhận, entry lấy ở cạnh $n$ giải phóng chỗ ở cạnh $n+D_{PP}$ nếu không vào
FIFO, hoặc sớm nhất ở cạnh $n+D_{PP}+1$ nếu có vào FIFO. Chỗ vừa giải phóng chỉ được
dùng từ chu kỳ tiếp theo. Để việc lấy entry liên tục không bị ngắt vì thiếu chỗ
trong bộ đệm ra, cần

$$
D_{PP}(\mathrm{QK})+1 \le 32,\qquad D_{PP}(\mathrm{PV})+2 \le 32
$$

với cấu hình 32 entry. Khi đổi cấu hình, thay 32 bằng độ sâu thực tế.

Ví dụ, với PV và $P=19$: entry lấy ở cạnh 0 vào FIFO ở cạnh 19, được ghi vào đích
ở cạnh 20 và nhường chỗ cho entry thứ 33 ở cạnh 21. Khi đích chậm, tầng lấy entry
dừng lấy theo tổng hai bộ đếm, còn pipeline không dừng. Nếu $e=f=1$ và $a=0$ ở
cùng cạnh, $n_{giu}$ phải giảm 2 trong cùng một lần cập nhật.

**DR-09-48** **Điều kiện cấu hình.** Cấu hình dùng khi tổng hợp phải thỏa các
điều kiện dưới đây.

- Mọi độ trễ là số cạnh nguyên, cố định. Tầng tổ hợp được phép có độ trễ 0 nếu
  bảng không nêu cận dưới khác. Độ trễ của một khối bao gồm mọi tầng căn chỉnh và
  đóng gói.
- Giá trị mặc định: `PP_OUT_DEPTH` $=N=32$, `EG_FIFO_DEPTH` $=32$, và
  `EMB_FIFO_DEPTH` bằng `EMB_LAT` cộng 2.
- Các độ trễ được chọn theo pipeline thực tế. Mỗi lần đo phải ghi lại cấu hình
  đã dùng.

| Đường | Điều kiện |
|--------|------------------------------------|
| Hệ số và bão hòa | **DR-09-49** `COEF_RD_LAT` $\ge1$ và `COEF_LAT` $=$ `COEF_RD_LAT` $+6$. `PP_LANE_LAT` tính từ `lane` tới `sat`. Dùng cận $D_{PP}$ của QK và PV ở DR-09-47 |
| QK, argmax | **DR-09-50** `QK_LAT` và `ARG_LAT` từ 1 tới 64. Khối nhận được một entry ở mỗi cạnh, nên phải chuyển tiếp (forward) giá trị max và ID mới nhất, kể cả giữa hai cột liên tiếp. Muốn lấy liên tục 64 entry LM head khi đủ slot, cần $N\ge\min(64,P+$ `ARG_LAT` $+1)$ |
| Tạo E, embedding | **DR-09-51** `SCORE_LAT` $=1$, `EG_LAT` $=3$, `EMB_LAT` $=5$. Độ sâu mỗi FIFO ít nhất bằng độ trễ từ phát lệnh đọc tới ghi FIFO cộng 2 |
| Chia | **DR-09-52** `DIV_LAT` $=18$ từ `div_in` tới `div_out`. Ba bộ chia chạy song song, mỗi bộ nhận một head mỗi 18 chu kỳ; chín head cần ba vòng |
| RoPE | **DR-09-53** `ROPE_LAT` $=39$, tính từ lúc nhận cột lẻ tới khi có entry ra: 16 chu kỳ khởi động lần lượt chín làn, 22 chu kỳ tới mã thứ hai của một làn và 1 chu kỳ ghép entry ra |
| Residual | **DR-09-54** `B_LAT` $\ge3$, vì bộ nhân được phát sớm ba tầng trước khi mã cũ về. `RES_LAT` $=$ `B_LAT` $+11$, tối đa 64. `SUM_LAT` $=3$. Cả đường residual và đường tổng nhận được một entry mỗi 6 cạnh |
| FFN | **DR-09-55** `B_LAT` $\ge1$, `SILU_LAT` $=1$. `MUL_LAT` $=8$, gồm cả hai tích, dịch và bão hòa. `FFN_LAT` $=$ `B_LAT` $+13$, tối đa 64 |
| RMSNorm | **DR-09-56** `N1_LAT` $=18$, gồm một cạnh đọc tổng và toàn bộ bước 1. `N2_LAT` $=$ `A_LAT` $+12$, tính từ lệnh đọc activation tới mã đã bão hòa. Cả hai bước nhận dữ liệu liên tiếp ở mỗi cạnh |

: Độ trễ và giới hạn ở khối hậu xử lý.

Ngoài các điều kiện trên, phải kiểm tra khoảng dừng của toàn đường theo mục
7.1.3. Các điều kiện về nhịp liên tục giả thiết rằng đích luôn sẵn sàng.

## 9.7. Các đường nội bộ của hậu xử lý

### 9.7.1. Hệ số và các làn

| Kênh | Nguồn → đích | Loại và trường |
|--------|----------------|---------------------|
| `coef_rd` | Tầng lấy, chép hoặc RMSNorm → hệ số layer | Cố định, `en:9, addr:9 × 11` theo bank |
| `coef_q` | Hệ số layer → bên đọc | Cố định, `data:9 × 32` |
| `lm_rd`, `lm_q` | Tầng lấy → hệ số LM head, trả về tầng chọn | Cố định, `addr:10` chung ba bank, trả `data:3 × 32` |
| `lane` | Chọn hệ số → 9 làn | Cố định, `acc:9 × S30, mul:9 × 16, shift:9 × 4` |
| `sat` | 9 làn → khối chuyên dụng | Cố định, `data:9 × S16` mở rộng dấu |
| `prod` | Chọn hệ số → FFN | Cố định, `mul:3 × 16, shift:3 × 3`, đi trước `sat` của up |
| `scale` | Khối chép → chọn hệ số, RoPE, residual | Mức, `ok, layer:5, data:25 × 32` theo mục 6.3.2 |
| `pv` | Thanh ghi chuẩn hóa → tầng lấy và 9 làn | Mức, `ok, layer:5, t:9` cho tầng lấy; `recip:9 × 17, power:9 × 5` cho các làn |
| `result` | Khối chuyên dụng hoặc đường đi thẳng (bypass) → FIFO ra | Cố định, `data:9 × 16` |
| `out` | FIFO ra → chọn đích | Handshake, cùng trường với `result` |

: **DR-09-57** Các kênh hệ số và làn. `lane`, `sat`, `result` và `out` mang thêm
`tag:27, mask:9, col:6`. Ở `result`, FIFO ra chỉ giữ chín mã 16 bit; `tag, mask,
col` đi qua một hàng đợi riêng theo cùng thứ tự.

- **DR-09-58** `lane_shift` là $s-18$ (U4). `lane_power` là giá trị thật của $k$ (U5); phép
  trừ 12 để ra độ lệch số dịch chỉ được thực hiện ở đầu instance chuẩn hóa PV.
- **DR-09-59** `prod_valid` phát theo thứ tự entry up, trước `sat_valid` của entry đó;
  khối FFN xếp hệ số vào hàng đợi tới khi dùng. Mỗi phần tử của `prod`
  mang $M_k$ và $s_k-20$, sau khi chặn $s_k$ vào $[20,27]$. Nhóm $g$ dùng
  phần tử $g$; ở chế độ chung, ba phần tử bằng nhau.
- **DR-09-60** Trong `result`, khối RoPE trả hai byte ở mỗi làn.
- `out_ready` chỉ bằng 1 khi toàn bộ entry hoàn thành, kể cả lần ghi chiều thứ hai
  của Q và K.
- `scale` mô tả các word hệ số ở mức logic; trong RTL, mỗi nơi dùng chỉ cần nối
  tập con của mình.
- **DR-09-61** Làn requant đọc cặp của `pv` `COEF_LAT` chu kỳ sau cạnh lấy entry PV.
  Thanh ghi chuẩn hóa phải giữ nguyên các cặp tới lúc đó, kể cả sau khi lấy cột 63.
- **DR-09-62** `coef_rd_valid` bằng OR của các bit `en`. Theo lịch, mỗi cạnh chỉ có một khối
  được đọc bộ đệm hệ số. Thông tin về khối đọc, mask bank và chỉ số được làm
  trễ cùng dữ liệu qua `COEF_RD_LAT` cạnh, nên `coef_q` luôn được trả cho khối
  đã phát lệnh đọc, kể cả khi quyền đọc đã chuyển sang khối khác. `lm_q` có cùng
  độ trễ.
- **DR-09-63** `half_free` và `lm_free` phát sau khi lần đọc cuối tương ứng đã tới RAM
  và được DMA nhận ở cạnh thứ năm sau cạnh lấy entry cuối; không đợi `sat`.
- **DR-09-64** Mỗi bảng toàn cục nằm trong khối dùng nó, theo mục 6.9.2 và 6.12.3. Bảng mũ
  thuộc khối tạo E.
- Khối chép chuyển từng word của bảng mũ tới khối tạo E qua kênh cố định `lut_wr`,
  gồm `index:9, data:32`, với chỉ số 0…287 theo thứ tự đọc. `scale_ok` được đặt
  sau lần ghi cuối và bị xóa theo mục 6.3.2.

### 9.7.2. Ghi và đọc lại

| Kênh | Nguồn → đích | Loại và trường |
|---------|-----------------|---------------------|
| `act_b` | Residual hoặc FFN → activation | Cố định, `region:3, mask:9, t:9 × 9, k:9 × 11` |
| `old` | Activation → bên đọc cổng B | Cố định, `data:9 × S16`; mã SiLU lấy 12 bit thấp |
| `write` | Chọn đích, embedding hoặc RMSNorm → activation | Handshake, trường của `act_b` và `data:9 × S16` |
| `collect` | Chọn đích → bộ gom KV | Handshake, `tag:27, mask:9, dim:6, data:9 × S8` |
| `kv_wr` | Bộ gom → ba bank KV | Cố định, mỗi bank: `valid, addr:15, bytes:64, data:512`, mỗi bit của `bytes` cho phép một byte |
| `square` | Residual → bảng tổng | Cố định, `replace, keep, write, last, row:8, codes:3 × S16` |
| `total` | Embedding → bảng tổng | Cố định, `last, bank:3, row:8, sum:32`; `bank` là mã one-hot |
| `sum_rd`, `sum_q` | RMSNorm → bảng tổng, trả về RMSNorm | Cố định, `row:8, bank:2`, trả `data:40` sau một chu kỳ |

: **DR-09-65** Các kênh ghi và đọc lại. Tọa độ theo mục 9.5.1.

- **DR-09-66** Mỗi lần chuyển trên `write` hoặc `collect` mang đúng một chiều.
- `square` mang ba mã residual của một bước, mỗi bank một mã. `total` mang tổng
  đã xong của một token embedding; `sum` phải chứa được $576\cdot 2^{14}$, và phải
  tính lại khi đổi chiều embedding.
- **DR-09-67** `write_ready` bằng 0 khi `act_b_valid` bằng 1; `old_valid` trả về sau `B_LAT`
  cạnh. Ở mọi cạnh còn lại, cổng B nhận ghi từ khối đang có quyền dùng cổng.
- **DR-09-68** Khối ghi embedding dùng làn 0 của `write`. Khối RMSNorm dùng các làn ở mục
  6.12.2 và có riêng cả hai cổng khi chạy.
- **DR-09-69** `collect_ready` chỉ bằng 0 khi entry đang giữ ở đầu vào bộ gom chưa vào
  được đường ghi: entry K đang chờ các hàng của V được ghi, hoặc đang ghi word đầu
  trong hai word của một lần ghi vắt qua ranh giới khối key.

### 9.7.3. Softmax và chuẩn hóa

| Kênh | Nguồn → đích | Loại và trường |
|-----------|----------------|--------------------|
| `row` | QK → tạo E | Handshake, `layer:5, t:9, keys:10, max:9 × S8` |
| `score_rd`, `score_q` | Tạo E → bộ đệm điểm, trả về tạo E | Cố định, `key:9`, trả `data:9 × S8` |
| `eg` | Tạo E → FIFO E | Cố định, `data:9 × U8` |
| `den` | Tạo E → thanh ghi tổng | Cố định, `layer:5, t:9, sum:9 × 17` |
| `div_in`, `div_out` | Thanh ghi tổng → 3 bộ chia → thanh ghi chuẩn hóa | Cố định, `sum:3 × 17`, trả `recip:3 × 17, power:3 × 5` sau `DIV_LAT` |

: **DR-09-70** Các kênh của softmax và chuẩn hóa.

`score_q` trả về sau `SCORE_LAT` chu kỳ. `EG_LAT` tính từ lúc phát lệnh đọc điểm
đến lúc ghi `eg`, gồm cả `SCORE_LAT`. FIFO E theo quy tắc của đường có entry vào
FIFO ở mục 9.6.2, với độ sâu `EG_FIFO_DEPTH` và độ trễ `EG_LAT`. FIFO ra của
khối ghi embedding theo cùng quy tắc, với độ sâu `EMB_FIFO_DEPTH` và độ trễ
`EMB_LAT`, tính từ lúc phát lệnh đọc byte đến lúc ghi FIFO.

Thời điểm của các kênh này như sau.

- **DR-09-71** Nếu cột 63 của khối key cuối cập nhật ở cạnh $n$, `row_valid` bằng 1 từ cạnh
  $n+1$, mang giá trị max mới. Lệnh đọc key đầu được phát sớm nhất sau cạnh nhận
  `row`.
- `den_valid` phát cùng cạnh với `eg_valid` cuối, và tổng đã gồm key cuối.
- **DR-09-72** Khi thanh ghi giữ tổng $S$ đầy và thanh ghi chuẩn hóa trống, chín mẫu số được
  nạp vào ba bộ chia trong ba vòng: head $h$ vào bộ chia $h \bmod 3$ ở vòng
  $\lfloor h/3\rfloor$. `pv_ok` chỉ được đặt sau khi vòng cuối trả kết quả. Hàng điểm
  kế tiếp chỉ được nhận sau khi vòng cuối đã nạp.
- `exp` được phép phát mà không đợi bộ chia.

### 9.7.4. RMSNorm, SiLU và embedding

| Kênh | Nguồn → đích | Trường và thời điểm |
|---------|---------------|----------------------|
| `norm_u` | Bước 1 → bảng chuẩn hóa | `t:9, u:14, e:S5` sau `N1_LAT` kể từ lần đọc tổng |
| `norm_vec` | Bảng chuẩn hóa → bước 2 | `u:9 × 14, e:9 × S5` theo làn, đọc theo số khối token khi mã của `act_q` tới |
| `gamma` | Hệ số layer hoặc bảng gamma cuối → bước 2 | `data:32`, cùng kênh $k$ với `act_a`, về cùng lúc với mã của `act_q` |
| `norm_y` | Bước 2 → đường ghi | `block:6, k:10, mask:9, data:9 × S12` sau `N2_LAT` kể từ `act_a` |
| `silu_rd`, `silu_q` | FFN → bảng SiLU, trả về FFN | `half, en:2, addr:2 × 12`, trả `data:2 × S12` sau `SILU_LAT` |
| `emb_x` | Đổi mã embedding → FIFO ra và tính tổng | `data:S8` kèm cờ đầu token, cuối token và cuối lượt, sau `EMB_LAT` kể từ lần đọc byte |

: **DR-09-73** Các kênh của RMSNorm, SiLU và embedding. Tất cả là kênh cố định.

- **DR-09-74** Bước 1 chỉ phát lệnh đọc tổng sau khi đã có hệ số vô hướng.
- Bước 2 bắt đầu `N1_LAT` $-$ `A_LAT` chu kỳ sau lần đọc tổng cuối của khối token
  đầu; hệ số của mỗi khối được ghi trước khi mã của khối đó tới. Ba nguồn của bước 2 (`act_q`,
  `norm_vec`, `gamma`) được căn trễ với nhau, rồi kết quả được ghi liên tục theo
  từng kênh. Token được khôi phục từ số khối `block` và mask theo mục 6.12.2.
- Gamma của RMSNorm cuối được đọc bằng chỉ số kênh của `act_a`. Gamma của layer
  được đọc từng word qua đường đọc hệ số. Cả hai lệnh đọc được phát trễ sao cho
  dữ liệu về đúng thời điểm của `gamma`.

**DR-09-75** Khối ghi embedding giữ chỉ số slot và bộ đếm byte ở bên trong. Đầu ra của FIFO
dùng handshake `write`. Cả khối ghi embedding và khối RMSNorm phải mở rộng dấu dữ
liệu thành S16 trước khi ghi.

## 9.8. Tín hiệu đo

**DR-09-76** Khối thống kê chỉ quan sát các tín hiệu dưới đây, song song với các đích chức
năng. Đầu vào của khối không có `ready`, nên khối không thể làm chậm nguồn. Đầu
ra duy nhất là các tín hiệu `perf_*` của cổng trạng thái.

| Nguồn | Tín hiệu đưa tới khối thống kê | Ý nghĩa |
|-----|-------------------|--------------------|
| Điều phối | `cmd_valid`, `cmd_ready`, `st_busy`, `kill`, `cmd_state:4` | Trạng thái lệnh 0…8 theo thứ tự ở mục 8.3.2 |
| Điều phối | `mm_valid`, `mm_ready`, `mm_layer:5`, `mm_op:4`, `layer_end`, `attn_end` | `layer_end` và `attn_end` phát khi residual và tổng bình phương của down và của O, tương ứng, đã ghi đủ, tại đúng cạnh chuyển bước |
| Mảng | `array_event:3`, `drn_valid`, `drn_ready` | `array_event` bằng 0 hoặc một chỉ số 1…7 theo mục 10.3.2 |
| DMA | `rd_fire`, `wr_fire`, `rd_pending`, `w_full` | Lần chuyển dữ liệu đọc và ghi; còn yêu cầu đọc đang chờ; bị chặn chỉ vì hết slot |
| Cổng token | `tok_out_valid`, `tok_out_ready` | Phân biệt token đang giữ và token đã trả |

: **DR-09-77** Các tín hiệu đưa tới khối thống kê.

- **DR-09-78** `array_event` là kết quả đã chọn theo thứ tự ưu tiên ở mục 10.3.2. Khi nhiều
  điều kiện cùng đúng, không được chọn theo mã nhỏ nhất.
- `rd_pending` chỉ tính các yêu cầu đã được nhận và còn trong bảng yêu cầu đang chờ
  trước cạnh.
- `rd_fire` và `wr_fire` là AND của `valid` và `ready` trên kênh dữ liệu tương
  ứng.
- Khối đếm chỉ nhận các bit sự kiện. Các đường dữ liệu rộng ở lại khối nguồn.
