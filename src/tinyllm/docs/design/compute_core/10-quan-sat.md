---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 10. Quan sát, gỡ lỗi và hiệu năng

## 10.1. Lấy mẫu trong mô phỏng

Testbench đọc tín hiệu tại cạnh lên, trước cập nhật thanh ghi. Với kênh
bắt tay, lấy đúng một mẫu khi cả `valid` và `ready` bằng 1. Với đường
cố định, lấy mỗi cạnh có `valid`. Với ghi bộ nhớ, lấy từng lần ghi
vật lý theo byte được phép ghi. Với kết quả giữ trong thanh ghi, đọc
giá trị **sau** cạnh cập nhật cuối. Không thêm cổng đọc tensor, bộ nhớ
lưu vết hay yêu cầu DDR phục vụ đối chiếu.

1. Đánh số lượt ở cạnh nhận lệnh. Giữ $L_{prev},T$, trạng thái model,
   tiền tố KV và dãy ID đã nhận. Dùng cùng mã trọng số, hệ số và bảng
   tra với mô hình số học chuẩn (golden) theo [mục 2.1](02-so-hoc.md#21-phiên-bản-số-học).
2. Tạo tập tọa độ cần có từ lệnh, kích thước model và phạm vi tính ở
   [mục 7.1.1](07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt).
   Khóa so gồm lượt, điểm lấy mẫu, tên tensor, layer nếu có, token $t$
   trong lượt và kênh, hoặc head và chiều/key. Vị trí tuyệt đối là
   $L_{prev}+t$. Không ghép hai luồng theo thời điểm đến.
3. Tại mỗi điểm, khôi phục tọa độ từ tín hiệu thực. So mã nguyên đúng
   dấu và độ rộng logic, kiểm riêng bit mở rộng ở nơi có quy định.
   Gạch đúng một tọa độ khỏi tập. Báo sai ngay khi có mã khác, mẫu
   trùng, tọa độ ngoài tập hoặc giá trị chưa xác định trên làn hợp lệ.
   Khi nhận token ra, mọi tập bắt buộc phải rỗng.
4. Nếu reset hoặc hủy, ngừng yêu cầu đủ mẫu của lượt đó. Không bỏ
   sai lệch đã phát hiện trước lỗi. Theo dõi giao dịch ngoài còn lại,
   kiểm mã và vị trí lỗi theo mục 8.5.3, không nhận kết quả thành công.
   Kiểm riêng việc giữ tiền tố theo mục 0.2.2. Sau reset bỏ cả tiền tố.

Với lỗi đầu tiên, ghi chu kỳ, lượt, tọa độ logic, mã mong đợi và thực
tế, kèm nhãn, cột và làn nếu đi qua đường xả. Với lỗi lưu, ghi thêm
bank, địa chỉ và mặt nạ byte. Testbench có thể lưu mẫu tới khi golden
có dữ liệu. Không làm chậm lõi để đợi golden.

## 10.2. Ánh xạ mã và điểm so

### 10.2.1. Các tensor có tên trong `config.formats`

Trong bảng, tên tương đối có tiền tố `model.layers.`$\ell$`.`.
Ba tên bắt đầu bằng `model.` hoặc `lm_head.` giữ nguyên. Các điểm
vật lý theo [mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).
Dùng [nhãn của chính mục](09-giao-dien-noi-bo.md#951-mã-hóa)
khi đường xả và điều phối đang ở hai phép khác nhau.

| Điểm và điều kiện | Tên trong `formats` | Chỉ số so sau token |
|--------------------------|---------------------------------------------|--------------------------|
| `emb_x`, trước mở rộng dấu | `model.embed_tokens.output` | $k$ |
| `norm_y`, trước attention | `input_layernorm.output` | $k$ |
| `sat` của Q, K | `self_attn.q_proj.output`, `self_attn.k_proj.output` | $64h+\pi(c)$ |
| `result` của Q | `self_attn.query_post_rope` | $h,\pi(c-1)$ và $h,\pi(c)$ |
| `sat` của QK | `self_attn.score` | $m,64b+c$ nếu key hợp lệ |
| `sat` của PV và ghi context | `self_attn.context` | $64m+c$ |
| `sat` của O | `self_attn.o_proj.output` | Kênh ra |
| `result` của O | `residual_after_attention` | Kênh ra |
| `norm_y`, trước FFN | `post_attention_layernorm.output` | $k$ |
| `sat` của gate, up | `mlp.gate_proj.output`, `mlp.up_proj.output` | Kênh ra |
| `result` của gate, up | `mlp.silu_output`, `mlp.gate_product` | Kênh ra |
| `sat` của down | `mlp.down_proj.output` | Kênh ra |
| `result` của down | `residual_after_ffn` | Kênh ra |
| `norm_y`, cuối | `model.norm.output` | $k$ |
| `sat` của LM head và ghi DDR nếu bật | `lm_head.output` | $192p+64g+c$ |

: 15 tên mỗi layer và 3 tên toàn cục, tổng $30\cdot15+3=453$.
Mỗi tên trong bảng ứng với một tập riêng. Khi đối chiếu thêm nơi
lưu, lập tập thứ hai. Kiểm tập tên và định dạng với bộ tham số đã nạp
trước khi so, không chỉ kiểm số lượng.

- Khôi phục chiều gốc bằng $\pi(2j)=j$, $\pi(2j+1)=j+32$.
  Với K, $h$ là KV head. Với Q sau RoPE, byte thấp ứng với cột
  chẵn. Không hoán vị V hay context.
- Loại làn bị che. Với QK, kiểm điểm vật lý bằng 0 khi key ngoài
  phạm vi, không so key đó với điểm hữu ích, không tính vào max hay
  tổng. Mỗi query head của token $t$ có đúng $L_{prev}+t+1$ điểm.
- Với prefill ở layer cuối, vẫn so RMSNorm trước attention, K và V
  cho đủ $T$ token. Từ Q tới residual sau FFN chỉ so token $T-1$,
  trừ K và V. Norm cuối và LM head luôn chỉ có token $T-1$.
- Với $T=512$, Q vòng đầu của layer 29, cột 1, làn 3 ứng với
  token 511, head 1, chiều gốc 32. So kênh 96 trước RoPE và
  hai chiều 0, 32 của head 1 sau RoPE.

### 10.2.2. Cache, biến nội bộ và kết quả lệnh

| Nơi kiểm | Quy tắc đối chiếu |
|---|---|
| `result` của K, `sat` của V | So mã K sau RoPE và V theo thang KV8 của golden, tách khỏi danh sách 453 tên |
| `kv_wr` | Giải mã địa chỉ theo mục 3.3.4, kiểm từng byte bật. K lấy vị trí từ khối key và byte, V lấy vị trí từ địa chỉ và chiều từ byte |
| `eg` và `exp` | So chín mã E theo thứ tự key ở cả đầu vào và đầu ra FIFO. Mỗi bên đúng $L$ lần mỗi token attention |
| `den` và `div_out` | Tính lại $S$ và $(R,k)$ từ điểm chuẩn và bảng mũ theo mục 6.10, so đủ chín head |
| Argmax và cổng token | Tính trên đủ 49.152 logit S8 chung thang, lấy ID nhỏ nhất khi hòa. So cả mã tốt nhất và ID giữ, rồi ID tại bắt tay |
| Ghi logits | Nếu bật, ghép byte từ các lần chuyển dữ liệu theo thứ tự yêu cầu, kể cả dữ liệu đi trước địa chỉ. So từ địa chỉ gốc tới byte 49.151 và kiểm phản hồi. Nếu tắt, không có giao dịch ghi |

: Không tạo tên giả trong `formats`. Dùng hàm tham chiếu số học độc lập
với lịch RTL cho các biến bên trong. So từng mã, không dùng sai số
số thực hoặc chỉ so token cuối.

Mỗi loại K và V phải ghi đúng một lần cho từng tọa độ mới
$(\ell,h,L_{prev}+t,d)$. Cấm ghi lên tiền tố, kể cả ghi lại cùng giá trị.
Khi lệnh thành công, cập nhật bản KV chuẩn tới $L_{prev}+T$, bỏ đuôi
cũ khi rút ngắn. Khi nối tiếp, kiểm dữ liệu đọc hợp lệ với bản chuẩn,
kể cả key ở hai phía biên 64. Không dùng kết quả ghi của RTL làm giá
trị mong đợi cho lần đọc. Đối chiếu cùng vị trí cuối giữa chạy liền
và chạy chia lệnh với cùng model và chuỗi ID.

## 10.3. Đếm chu kỳ và lưu lượng

### 10.3.1. Cửa sổ đo

Xóa logic toàn bộ thống kê tại cạnh reset hoặc nhận lệnh, kể cả lệnh sai.
Từ cạnh sau nhận lệnh, đếm mỗi cạnh mà `st_busy` trước cạnh bằng 1.
Tính cả cạnh nhận token ra hoặc cạnh kết thúc DRAIN. Không tính chu kỳ
phát `st_done`, chờ `err_clr` hay thời gian rỗi giữa hai lệnh. Lệnh sai
ngay lúc nhận có số đếm bằng 0. Giữ kết quả qua xóa lỗi.

Tất cả số đếm là U32, cộng tới `0xFFFFFFFF` rồi giữ. Đặt cờ tràn chung
khi tổng toán học của **bất kỳ** bộ đếm nào vượt giá trị đó, kể cả khi
cộng nhiều byte. Chỉ reset hoặc lệnh mới xóa cờ. Không dùng số đếm
để điều khiển, báo lỗi lệnh hay giới hạn thời gian chờ.

### 10.3.2. Chỉ số toàn lượt

| Chỉ số | Tên | Lượng cộng trên mỗi cạnh được đếm |
|---|---|---|
| 0 | `busy` | 1 |
| 1 | `issue` | 1 khi dành cặp toán hạng thực, kể cả tích đầu tile |
| 2 | `wait_w` | 1 khi thiếu W theo quy tắc bên dưới |
| 3 | `wait_drn` | 1 khi thiếu ngăn xả |
| 4 | `wait_e` | 1 khi PV thiếu E |
| 5 | `spacing` | 1 khi chưa đủ khoảng cách xả |
| 6 | `switch` | 1 khi đã có mô tả kế nhưng phải đợi rỗi để đổi hàng hoặc chế độ |
| 7 | `finish` | 1 khi dành chu kỳ kết thúc |
| 8 | `rd_bytes` | `MEM_DW/8` khi bắt tay `mem_rd` |
| 9 | `wr_bytes` | `MEM_DW/8` khi bắt tay `mem_wr` |
| 10 | `data_idle` | 1 khi không có lần chuyển dữ liệu đọc lẫn ghi |
| 11 | `rd_gap` | 1 khi còn yêu cầu đọc đã nhận đầu chu kỳ nhưng không có lần chuyển dữ liệu đọc |
| 12 | `w_full` | 1 khi riêng thiếu khe chặn chọn yêu cầu W nhóm 0 theo mục 5.4.5 |
| 13 | `drn_block` | 1 khi `drn_valid` và không `drn_ready` |
| 14 | `out_wait` | 1 khi `tok_out_valid` và không `tok_out_ready` |
| 15 | `drain` | 1 trong DRAIN |
| 16 | `desc_cycles` | 1 trong DESC |
| 17 | `global_cycles` | 1 trong GLOBAL |
| 18 | `emb_cycles` | 1 trong EMB, gồm chờ ID |
| 19 | `final_norm` | 1 trong pha Norm cuối ở mục 10.3.3 |
| 20 | `head` | 1 trong pha LM head ở mục 10.3.3 |
| 21 | `out` | 1 trong OUT, kể cả cạnh nhận |

: Bộ đếm 1…7 quan sát đầu đường căn hàng ở mục 9.4. Trong chu kỳ
hủy chỉ xét quyết định thực sự được thực hiện. Không tính công việc đã
hủy là lần phát mới. Bộ đếm 8…13 có thể tăng đồng thời với các nhóm khác.

Khi mảng không có mô tả cần chạy, cả 1…7 đứng yên. Nếu có, chọn đúng
một trường hợp theo thứ tự sau, dừng ở trường hợp đầu tiên thỏa.

1. Phải đổi chế độ và chưa rỗi, tính `switch`.
2. Bước cần `cap` nhưng chưa đủ khoảng cách, kể cả khi kéo dài
   PV ngắn theo mục 9.4, tính `spacing`. Nếu
   đã đủ khoảng cách nhưng thiếu chỗ, tính `wait_drn`.
3. Bước kết thúc đủ điều kiện, tính `finish`.
4. Bước cần W nhưng sai chế độ đệm hoặc thiếu từ ở ít nhất một
   làn cần đọc, tính `wait_w`. Với PV chưa có E, tính `wait_e`.
5. Cặp được dành, tính `issue`. Không tính hai lần khi toán hạng
   đến mảng sau $H$ chu kỳ.

`drn_block` đo chặn ngay trước hậu xử lý. Chỉ `wait_drn` đo phần
chặn đã lan tới mảng. `data_idle` đo cổng dữ liệu trống tại biên lõi.
Không suy ra trạng thái vật lý của DRAM từ tín hiệu này. Đếm cả byte
đệm, nhịp đọc báo lỗi và giao dịch hoàn tất trong DRAIN. Không đếm
địa chỉ, phản hồi ghi hoặc thời gian giữ `valid` khi chưa bắt tay.

### 10.3.3. Phân thời gian theo phép và layer

Mỗi chu kỳ bận thuộc duy nhất một pha. Ngoài RUN, dùng trạng thái
lệnh theo mục 8.3.2, riêng HEAD thuộc pha LM head. Trong RUN dùng
quy tắc sau.

- Bắt đầu layer ở chu kỳ sau khi embedding hoặc residual sau FFN
  của layer trước hoàn tất. Pha đầu là Norm trước attention.
- Chuyển sang pha nhân ma trận tại **chính cạnh nhận** `mm`. Giữ
  pha và layer đã nhận trong lúc phát, chờ ghi đích hay chờ mô tả kế.
  Các lần QK, PV, gate và up cộng dồn riêng theo loại trong layer.
- Sau khi cả residual và tổng bình phương của O hoàn tất, chu kỳ kế
  thuộc Norm trước FFN. Sau down cuối model, chu kỳ kế thuộc Norm
  cuối. Mỗi pha Norm bao gồm cả chờ điều kiện bắt đầu. Khi nhận
  mô tả LM head, tính ngay vào `head`.
- Nếu lỗi, tính cạnh phát hiện theo pha hiện hành, bỏ chuyển pha
  do mô tả bị hủy. Từ chu kỳ sau tính DRAIN. Phép đang chạy có thể
  chỉ có một phần thời gian.

Chỉ số của một ô bằng $32+16\ell+o$, với $o=4\ldots14$ là mã
phép của mục 8.5.3. Phần vỏ cộng 11 ô để lấy thời gian layer,
cộng cùng mã qua các layer để lấy tổng theo phép. Các số này đo
thời gian trôi qua theo lịch. Ví dụ khi đang phát V và còn xả K,
chu kỳ thuộc V, dù cả hai khối hoạt động.

Dùng 11 thanh ghi tích lũy cho layer hiện hành. Chỉ bật thanh ghi
của pha được tính. Tại cạnh cuối mỗi đoạn liên tục của một pha,
ghi tổng mới gồm cạnh đó vào BRAM. Nếu nhận `mm` bắt đầu pha mới,
ghi tổng **trước cạnh** của pha cũ và tính cạnh này vào pha mới.
Khi kết thúc layer, xóa logic nhóm tích lũy sau khi ghi down. Khi
hủy trong layer, ghi pha dang dở kể cả cạnh hủy. Không có hai lần ghi một cạnh. Dùng mặt nạ
11 bit của layer hiện tại và số layer hoàn tất để trả 0 cho ô chưa
ghi, không xóa từng từ BRAM. Khi bắt đầu layer mới xóa mặt nạ.
Một BRAM36 dạng $1.024\times36$ đủ cho bảng này.

## 10.4. Đọc bộ đếm

| Cổng | Hướng ở lõi | Bit | Ý nghĩa |
|---|---|---|---|
| `perf_req` | Vào | 1 | Yêu cầu đọc một chỉ số |
| `perf_index` | Vào | 9 | Chỉ số ở mục 10.3 |
| `perf_valid` | Ra | 1 | Có kết quả sau đúng một chu kỳ |
| `perf_data` | Ra | 32 | Số đếm hoặc 0 với chỉ số chưa dùng |
| `perf_overflow` | Ra | 1 | Cờ tràn chung đi cùng dữ liệu |

: Phần mở rộng cổng trạng thái ở mục 0.2.5. Chỉ nhận đọc khi
`perf_req` bằng 1, lõi không bận và không nhận lệnh cùng cạnh.
Các yêu cầu khác bị bỏ, không xếp hàng. Mỗi chu kỳ nhận tối đa một
lần, phần vỏ luôn nhận kết quả. Reset hủy cả câu trả lời đang chờ.

Chốt giá trị tại cạnh đọc. Nếu nhận lệnh mới ở cạnh trả lời, phần
vỏ vẫn nhận kết quả cũ ở cạnh ấy. Đọc hết các chỉ số cần dùng trước
khi phát lệnh kế. Chỉ bật cổng đọc RAM khi truy vấn ô có hiệu lực.
Địa chỉ thanh ghi CPU và chuyển miền xung nhịp nằm ở phần vỏ.

## 10.5. Đối chiếu hiệu năng và hoạt động chuyển mạch

Khi không tràn, kiểm tổng `busy` bằng tổng chỉ số 15…21 và thời gian
30 layer. Tổng 1…7 không vượt `busy`. Với lượt thành công,
`out` bằng `out_wait` cộng 1. Đối chiếu số byte với
[mục 3.5](03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển).
Ví dụ decode dùng lại model và hệ số layer 0 đọc 136.028.800 byte,
ghi 0 hoặc 49.152 byte. Không cộng `rd_gap` vào thời gian lượt.

Ở tần số $f$ Hz, thời gian lượt bằng `busy` $/f$ giây. Với decode
một lệnh cho một token, tốc độ riêng của lõi bằng $f$ chia cho
`busy`, tính bằng token/s.
Ghi kèm $T,L_{prev}$, trạng thái nạp model, giữ layer 0, bật logits,
độ rộng cổng và điều kiện cấp token, nhận kết quả, cấp bộ nhớ.
Không dùng lượt lỗi hoặc tràn để báo tốc độ. Khi kiểm ngân sách
[mục 7.1.3](07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode),
testbench đo trực tiếp khoảng cách giữa các `w_take`, tách chờ nguồn
và kiểm mức đầy từng chu kỳ. Tổng số chu kỳ chờ không cho biết khoảng
dừng liên tục dài nhất.

Trong mô phỏng, đếm riêng số hàng thực hiện tích hữu ích, số lần
bật từng bank đọc/ghi và số lần đổi bit trên các đường W, activation,
xả và điều khiển. Với QK bỏ cột bị che khi tính số tích hữu ích.
So trên cùng chuỗi ID, tiền tố, cấu hình và lịch đáp ứng bộ nhớ.
Ghi cả thời gian chờ và số lần chuyển trên mỗi token. Đây là chỉ báo
hoạt động mạch. Chỉ báo năng lượng mỗi token khi có phép đo hoặc
ước tính công suất có nêu phương pháp và cửa sổ đo.
