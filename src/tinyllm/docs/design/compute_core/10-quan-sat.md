---
trang_thai: rà soát
ngay_chot:
---

# Phần 10. Quan sát, gỡ lỗi và hiệu năng

## 10.1. Lấy mẫu trong mô phỏng

Testbench đọc tín hiệu tại cạnh lên, trước khi thanh ghi cập nhật. Cách lấy mẫu
phụ thuộc loại tín hiệu:

- Kênh bắt tay: lấy đúng một mẫu khi cả `valid` và `ready` bằng 1.
- Kênh cố định: lấy một mẫu ở mỗi cạnh có `valid`.
- Ghi bộ nhớ: lấy từng lần ghi vật lý, theo các byte được phép ghi.
- Kết quả giữ trong thanh ghi: đọc giá trị **sau** cạnh cập nhật cuối.

**DR-10-01** Lõi chỉ xuất kết quả và thống kê qua các cổng đã quy định. Lõi
không có cổng đọc trực tiếp RAM trên chip hay cổng chép tensor trung gian ra
ngoài. Không thêm bộ nhớ lưu vết hoặc yêu cầu DDR để phục vụ đối chiếu.

Quy trình đối chiếu như sau.

1. **Ghi nhận đầu vào.** Testbench đánh số lượt ở cạnh nhận lệnh và lưu
   $L_{prev}$, $T$, trạng thái model, tiền tố KV và dãy ID đã nhận. RTL và mô
   hình số học chuẩn (golden) phải dùng cùng mã trọng số, hệ số và bảng tra.
2. **Lập tập tọa độ cần có** từ lệnh, kích thước model và phạm vi tính ở
   [mục 7.1.1](07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt). Khóa so sánh gồm
   lượt, điểm lấy mẫu, tên tensor, layer (nếu có), token $t$ trong lượt, và kênh
   hoặc cặp head với chiều/key. Vị trí tuyệt đối của token là $L_{prev}+t$.
   Không được ghép mẫu của hai luồng theo thời điểm chúng xuất hiện.
3. **So từng mẫu.** Tại mỗi điểm, testbench khôi phục tọa độ từ tín hiệu thực,
   rồi so mã nguyên theo đúng dấu và độ rộng logic. Ở những nơi có quy định về
   bit mở rộng, các bit này được kiểm tra riêng. Mỗi mẫu đúng gạch đúng một tọa
   độ khỏi tập. Testbench báo sai ngay khi có mã khác, mẫu trùng, tọa độ ngoài
   tập hoặc giá trị chưa xác định trên làn hợp lệ. Khi token ra được nhận, mọi
   tập bắt buộc phải rỗng.
4. **Khi reset hoặc hủy lượt.** Testbench không còn yêu cầu lượt đó có đủ mẫu,
   nhưng vẫn giữ các sai lệch đã phát hiện trước khi có lỗi. Testbench tiếp tục
   theo dõi các giao dịch ngoài còn lại, kiểm tra mã và vị trí lỗi theo mục
   8.5.3, và bảo đảm lõi không báo kết quả thành công. Tiền tố KV được kiểm tra
   riêng; sau reset, cả tiền tố cũng mất hiệu lực.

Verilator chủ yếu mô phỏng hai trạng thái (0 và 1). Vì vậy testbench phải dùng
một mô hình độc lập để theo dõi hiệu lực và các byte đã khởi tạo, và chạy lặp
lại với dữ liệu khởi tạo khác nhau. Giá trị X trên các làn hữu ích phải được
kiểm tra bằng mô phỏng bốn trạng thái, hoặc bằng một chứng minh tương đương về
khởi tạo và hiệu lực. Với DSP48E2, Verilator dùng mô hình hành vi theo từng
tầng; khi chạy mô phỏng có thư viện thiết bị, mô hình này phải được đối chiếu
với primitive về CE, OPMODE và P.

Với sai lệch đầu tiên, testbench ghi lại chu kỳ, lượt, tọa độ logic, mã mong đợi
và mã thực tế. Nếu dữ liệu đi qua đường xả, ghi thêm nhãn, cột và làn. Nếu sai
lệch xảy ra khi lưu vào bộ nhớ, ghi thêm bank, địa chỉ và mặt nạ byte. Testbench
có thể lưu mẫu lại tới khi golden có dữ liệu, nhưng không được làm chậm lõi để
đợi golden.

## 10.2. Ánh xạ mã và điểm so

### 10.2.1. Các tensor có tên trong `config.formats`

Trong bảng, các tên được viết lược tiền tố `model.layers.`$\ell$`.`. Riêng ba
tên bắt đầu bằng `model.` hoặc `lm_head.` là tên đầy đủ. Khi đường xả và bộ điều
phối đang ở hai phép khác nhau, phải dùng
[nhãn của chính mục](09-giao-dien-noi-bo.md#951-mã-hóa) để xác định tensor.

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

: Điểm lấy mẫu của các tensor có tên. Có 15 tên mỗi layer và 3 tên toàn cục,
tổng $30\cdot15+3=453$.

Mỗi tên trong bảng ứng với một tập tọa độ riêng. Khi đối chiếu thêm ở nơi lưu dữ
liệu, lập một tập thứ hai. Trước khi so, testbench phải kiểm tra tập tên và định
dạng có khớp với bộ tham số đã nạp hay không; chỉ kiểm tra số lượng tên là chưa
đủ.

- Chiều gốc của Q và K được khôi phục bằng $\pi$ ở
  [mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder). Với K, $h$ là KV head.
  Với Q sau RoPE, byte thấp của mỗi làn ứng với cột chẵn. V và context không bị
  hoán vị.
- Các làn bị che không được so. Với QK, khi key nằm ngoài phạm vi, testbench chỉ
  kiểm tra rằng điểm vật lý bằng 0; điểm này không được so với điểm hữu ích và
  không được tính vào max hay tổng. Mỗi query head của token $t$ có đúng
  $L_{prev}+t+1$ điểm.
- Với prefill ở layer cuối, RMSNorm trước attention, K và V vẫn được so cho đủ
  $T$ token. Các tensor còn lại, từ Q tới residual sau FFN, chỉ được so ở token
  $T-1$. RMSNorm cuối và LM head luôn chỉ có token $T-1$.
- Ví dụ, với $T=512$, xét mục xả Q ở vòng đầu của layer 29, cột 1, làn 3. Mục
  này ứng với token 511, head 1, chiều gốc 32. Vì vậy phải so kênh 96 trước
  RoPE, và hai chiều 0, 32 của head 1 sau RoPE.

### 10.2.2. Cache, biến nội bộ và kết quả lệnh

| Nơi kiểm | Quy tắc đối chiếu |
|----------|----------------------------------|
| `result` của K, `sat` của V | So mã K sau RoPE và mã V theo thang KV8 của golden. Hai tập này tách khỏi danh sách 453 tên |
| `kv_wr` | Giải mã địa chỉ theo mục 3.3.4 và kiểm tra từng byte được bật. Với K, vị trí lấy từ khối key và số byte. Với V, vị trí lấy từ địa chỉ và chiều lấy từ số byte |
| `eg` và `exp` | So chín mã $E$ theo thứ tự key ở cả đầu vào và đầu ra FIFO. Với mỗi token có tính attention, mỗi bên phải có đúng $L$ lần chuyển |
| `den`, `div_in` và `div_out` | Tính lại $S$ và $(R,k)$ từ điểm chuẩn và bảng mũ, rồi so từng head cả trước và sau bộ chia |
| `square`, `sum_q`, `norm_u` | Tính độc lập phần đóng góp của từng bank, tổng $Q_t$ và cặp $(u_t,e_t)$ từ residual chuẩn, kể cả với embedding |
| Argmax và cổng token | Tính trên đủ 49.152 logit S8 cùng thang và lấy ID nhỏ nhất khi bằng nhau. So cả logit tốt nhất và ID đang giữ, rồi so ID tại cạnh bắt tay |
| Ghi logits | Nếu bật, ghép các byte từ những lần chuyển dữ liệu theo thứ tự yêu cầu, kể cả khi dữ liệu đi trước địa chỉ. So từ địa chỉ gốc tới byte 49.151 và kiểm tra phản hồi. Nếu tắt, không được có giao dịch ghi nào |

: Các điểm kiểm tra không có tên trong `formats`.

Không được tạo tên giả trong `formats` cho các điểm này. Giá trị mong đợi của
các biến bên trong phải được tính bằng hàm tham chiếu số học độc lập với lịch
RTL. Phải so từng mã nguyên, không dùng sai số số thực và không chỉ so token
cuối.

Với `eg`, `exp` và hai đầu bộ chia, testbench giữ các chỉ số riêng theo thứ tự
hàng, key và head. Mỗi chỉ số chỉ tăng ở lần chuyển thực tế trên chính đường đó.
Reset hoặc hủy lượt xóa các chỉ số của lượt.

Testbench dùng một mô hình địa chỉ riêng để kiểm tra bank, ô và mặt nạ tại từng
lần ghi activation, gồm cả hai lần ghi chiều của Q và các tổng bình phương đã
gộp theo token.

**DR-10-02** **Kiểm tra KV cache.** Với K cũng như V, mỗi tọa độ mới $(\ell,h,L_{prev}+t,d)$
phải được ghi đúng một lần. Không được ghi lên tiền tố, kể cả ghi lại cùng giá
trị.

- Khi lệnh thành công, bản KV chuẩn của testbench được cập nhật tới
  $L_{prev}+T$. Nếu lệnh rút ngắn cache, phần đuôi cũ bị bỏ.
- Ở lượt nối tiếp, dữ liệu KV đọc ra và hợp lệ phải được so với bản chuẩn, kể cả
  các key ở hai phía của biên 64. Không được dùng kết quả ghi của RTL làm giá
  trị mong đợi cho lần đọc.
- **DR-10-03** Với cùng model và chuỗi ID, kết quả ở cùng vị trí cuối phải giống nhau giữa
  cách chạy trong một lệnh và cách chia thành nhiều lệnh.

## 10.3. Đếm chu kỳ và lưu lượng

### 10.3.1. Cửa sổ đo

**DR-10-04** Toàn bộ thống kê được xóa về mặt logic tại cạnh reset hoặc cạnh nhận lệnh, kể cả
lệnh sai. Từ cạnh sau cạnh nhận lệnh, bộ đếm tính mỗi cạnh mà `st_busy` trước
cạnh bằng 1.

- **DR-10-05** Cửa sổ đo gồm cả cạnh nhận token ra hoặc cạnh kết thúc `DRAIN`.
- Cửa sổ đo không gồm chu kỳ phát `st_done`, thời gian chờ `err_clr` và thời
  gian rỗi giữa hai lệnh.
- **DR-10-06** Lệnh bị từ chối ngay lúc nhận có mọi số đếm bằng 0.
- Kết quả được giữ nguyên khi xóa lỗi.

**DR-10-07** Mọi số đếm là U32, tăng tới `0xFFFFFFFF` rồi giữ nguyên giá trị này. Cờ tràn
chung được đặt khi tổng toán học của **bất kỳ** bộ đếm nào vượt `0xFFFFFFFF`, kể
cả khi một lần cộng nhiều byte. Chỉ reset hoặc lệnh mới xóa cờ này. **DR-10-08** Không được
dùng số đếm để điều khiển lõi, báo lỗi lệnh hay giới hạn thời gian chờ.

### 10.3.2. Chỉ số toàn lượt

| Chỉ số | Tên | Lượng cộng trên mỗi cạnh được đếm |
|----|---------|--------------------------------|
| 0 | `busy` | 1 |
| 1 | `issue` | 1 khi dành cặp toán hạng thực, kể cả tích đầu tile |
| 2 | `wait_w` | 1 khi thiếu W theo quy tắc bên dưới |
| 3 | `wait_drn` | 1 khi thiếu ngăn xả |
| 4 | `wait_e` | 1 khi PV thiếu E |
| 5 | `spacing` | **DR-10-09** 1 khi bước có `cap` phải chờ đủ 64 cạnh kể từ `cap` trước hoặc, với bước kết thúc PV, kể từ bước đầu PV theo [mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile) |
| 6 | `switch` | 1 khi đã có mô tả phép kế tiếp nhưng phải đợi mảng rỗi để đổi `row_en` hoặc chế độ |
| 7 | `finish` | 1 khi dành chu kỳ kết thúc |
| 8 | `rd_bytes` | `MEM_DW/8` khi bắt tay `mem_rd` |
| 9 | `wr_bytes` | `MEM_DW/8` khi bắt tay `mem_wr` |
| 10 | `data_idle` | **DR-10-10** 1 khi không có lần chuyển dữ liệu đọc lẫn ghi |
| 11 | `rd_gap` | **DR-10-11** 1 khi đầu chu kỳ còn yêu cầu đọc đã được nhận nhưng trong chu kỳ không có lần chuyển dữ liệu đọc |
| 12 | `w_full` | **DR-10-12** 1 khi yêu cầu W của nhóm 0 chỉ bị chặn vì hết khe, theo mục 5.4.5 |
| 13 | `drn_block` | **DR-10-13** 1 khi `drn_valid` bằng 1 và `drn_ready` bằng 0 |
| 14 | `out_wait` | **DR-10-14** 1 khi `tok_out_valid` bằng 1 và `tok_out_ready` bằng 0 |
| 15 | `drain` | **DR-10-15** 1 trong DRAIN |
| 16 | `desc_cycles` | **DR-10-16** 1 trong DESC |
| 17 | `global_cycles` | 1 trong GLOBAL |
| 18 | `emb_cycles` | 1 trong EMB, gồm chờ ID |
| 19 | `final_norm` | **DR-10-17** 1 trong pha Norm cuối |
| 20 | `head` | 1 trong pha LM head |
| 21 | `out` | 1 trong OUT, kể cả cạnh nhận |

: **DR-10-18** Các bộ đếm toàn lượt.

**DR-10-19** Bộ đếm 1…7 quan sát ở đầu đường căn hàng. Tại cạnh `kill` và trong `DRAIN`, các
bộ đếm 1…7, 12 và 13 không tăng. Các bộ đếm 8…11 vẫn đo cổng ngoài theo trạng
thái trước cạnh.

**DR-10-20** **Chọn nguyên nhân cho bộ đếm 1…7.** Ở mỗi cạnh, tối đa một trong bảy bộ đếm này
tăng, theo mã `array_event`. `array_event` bằng 0 khi có hủy, khi không có mô tả
phép cần chạy hoặc khi không có bước nào được xét. Trong các trường hợp còn lại,
kể cả khi mô tả vừa nhận có thể dùng ngay, mã được chọn theo điều kiện đúng đầu
tiên trong thứ tự sau.

1. `switch` (6) khi đổi chế độ hoặc `row_en` mà mảng chưa rỗi.
2. `spacing` (5) khi còn ít nhất một điều kiện khoảng cách ở dòng 5 chưa thỏa.
3. `wait_drn` (3) khi bước cần `cap` nhưng thiếu ngăn xả.
4. `finish` (7) khi dành chu kỳ kết thúc.
5. `wait_w` (2) khi chế độ của bộ đệm W không khớp hoặc thiếu W cần đọc. Với PV
   thiếu $E$, dùng `wait_e` (4).
6. `issue` (1) khi dành cặp toán hạng. Bước này không được đếm lần nữa khi ra
   khỏi đường căn hàng sau $H$ cạnh.

**Ý nghĩa của các bộ đếm chờ.** `drn_block` đo việc bị chặn ngay trước khối hậu
xử lý, còn `wait_drn` chỉ đo phần chặn đã lan tới mảng. `data_idle` đo cổng dữ
liệu trống tại biên lõi; không được suy ra trạng thái vật lý của DRAM từ tín
hiệu này.

**DR-10-21** Số byte đọc và ghi gồm cả byte đệm, nhịp đọc báo lỗi và các giao dịch hoàn tất
trong `DRAIN`. Số này không gồm địa chỉ, phản hồi ghi hay thời gian giữ `valid`
khi chưa bắt tay.

### 10.3.3. Phân thời gian theo phép và layer

**DR-10-22** Mỗi chu kỳ bận thuộc đúng một pha. Ngoài `RUN`, pha được xác định theo trạng
thái lệnh; `HEAD` thuộc pha LM head. Trong `RUN`, pha được xác định theo các quy
tắc sau.

- Mỗi layer bắt đầu ở chu kỳ sau khi embedding, hoặc residual sau FFN của layer
  trước, hoàn tất. Pha đầu tiên là Norm trước attention.
- **DR-10-23** Lõi chuyển sang pha của một phép nhân ma trận tại **chính cạnh nhận** `mm`.
  Pha và layer này được giữ trong lúc phát, chờ ghi đích hay chờ mô tả kế tiếp.
  Thời gian của các lần QK, PV, gate và up được cộng dồn riêng theo loại phép
  trong layer.
- **DR-10-24** Sau khi cả residual và tổng bình phương của O hoàn tất, chu kỳ kế tiếp thuộc
  pha Norm trước FFN. Sau down cuối của model, chu kỳ kế tiếp thuộc pha Norm
  cuối. Mỗi pha Norm gồm cả thời gian chờ điều kiện bắt đầu. Cạnh nhận mô tả LM
  head được tính ngay vào `head`.
- **DR-10-25** Nếu có lỗi, cạnh phát hiện lỗi được tính vào pha hiện hành, và việc chuyển pha
  do mô tả bị hủy không có hiệu lực. Từ chu kỳ sau, thời gian được tính vào
  `DRAIN`. Do đó phép đang chạy có thể chỉ có một phần thời gian.

**DR-10-26** Bộ đếm của layer $\ell$, phép $o$ có chỉ số $32+16\ell+o$, với $o=4\ldots14$ là
mã bước ở mục 8.5.3. Phần vỏ cộng 11 ô của một layer để lấy thời gian của layer
đó, và cộng cùng một mã qua các layer để lấy tổng theo phép.

Các số này đo thời gian trôi qua theo lịch, không đo thời gian hoạt động của
từng khối. Ví dụ, khi mảng đang phát V trong lúc K còn xả, chu kỳ được tính cho
V dù cả hai phép đều đang được xử lý.

**DR-10-27** Khối thống kê dùng 11 thanh ghi tích lũy cho layer hiện hành. Ở mỗi cạnh, chỉ
một pha được cộng, và tối đa một ô BRAM được ghi theo thứ tự ưu tiên sau.

1. **Hủy trong pha của layer:** ghi tổng của pha hiện hành, **gồm cả cạnh hủy**.
   Mọi chuyển pha ở cùng cạnh bị bỏ.
2. **Hoàn tất O hoặc down** (đã đủ cả hai xác nhận): ghi tổng của pha đó, gồm cả
   cạnh hiện tại. Sau khi ghi down, tăng số layer hoàn tất và xóa nhóm thanh ghi
   tích lũy.
3. **Bắt tay `mm` làm đổi pha:** ghi tổng **trước cạnh** của pha cũ, nếu pha này
   thuộc layer, và cộng cạnh hiện tại vào pha mới. Tổng của các đoạn thuộc cùng
   một phép được giữ qua các lần ghi, áp dụng cho QK, PV, gate và up.
4. **Các cạnh khác:** chỉ cập nhật thanh ghi, không ghi BRAM.

**DR-10-28** Số đếm theo layer nằm trong một BRAM36 $1.024\times36$. Một mặt nạ 11 bit đánh
dấu các ô đã ghi của layer đang chạy và được xóa khi sang layer mới. **DR-10-29** Đọc một ô
chưa ghi trả về 0, kể cả ô của layer chưa chạy, nên không cần xóa từng từ của
RAM. Các pha ngoài layer dùng bộ đếm riêng.

## 10.4. Đọc bộ đếm

**DR-10-30** Lõi chỉ nhận yêu cầu đọc khi `perf_req` bằng 1, lõi không bận và không nhận lệnh
ở cùng cạnh. Các yêu cầu khác bị bỏ, không được xếp hàng. Mỗi chu kỳ lõi nhận
tối đa một yêu cầu. Đúng một chu kỳ sau khi nhận yêu cầu, `perf_valid` bằng 1
cùng với `perf_data` và `perf_overflow`. Nếu chỉ số chưa được dùng, `perf_data`
bằng 0. Phần vỏ phải luôn sẵn sàng nhận kết quả. Reset hủy cả kết quả đang chờ
trả.

**DR-10-31** Giá trị được chốt tại cạnh đọc. Nếu lõi nhận lệnh mới ở đúng cạnh trả kết quả,
phần vỏ vẫn nhận giá trị cũ ở cạnh đó. Phần mềm phải đọc hết các chỉ số cần dùng
trước khi phát lệnh kế tiếp. Cổng đọc RAM chỉ được bật khi truy vấn một ô có
hiệu lực. Địa chỉ thanh ghi cho CPU và việc chuyển miền xung nhịp nằm ở phần vỏ.

## 10.5. Đối chiếu hiệu năng và hoạt động chuyển mạch

**DR-10-32** Khi không có tràn, các số đếm phải thỏa những quan hệ sau.

- `busy` bằng tổng các chỉ số 15…21 cộng thời gian của 30 layer.
- Tổng các chỉ số 1…7 không vượt `busy`.
- **DR-10-33** Với lượt thành công, `out` bằng `out_wait` cộng 1.
- Số byte khớp với [mục 3.5](03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển). Ví
  dụ, lượt decode dùng lại model và hệ số layer 0 đọc 136.028.800 byte và ghi 0
  hoặc 49.152 byte.

Không được cộng `rd_gap` vào thời gian lượt.

Ở tần số $f$ Hz, thời gian lượt bằng `busy` $/f$ giây. Khi decode với một lệnh
cho mỗi token, tốc độ riêng của lõi bằng $f$ chia cho `busy`, tính bằng token/s.
Kết quả đo phải ghi kèm:

- $T$ và $L_{prev}$.
- Lượt có nạp model hay không, có giữ layer 0 hay không, có bật ghi logits hay
  không.
- Độ rộng cổng bộ nhớ.
- Điều kiện cấp token, nhận kết quả và đáp ứng của bộ nhớ.

Không được dùng lượt có lỗi hoặc có tràn bộ đếm để báo tốc độ.

Khi kiểm tra ngân sách ở
[mục 7.1.3](07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode), testbench
phải đo trực tiếp khoảng cách giữa các `w_take`, tách riêng thời gian chờ nguồn
và kiểm tra mức đầy của bộ đệm ở từng chu kỳ. Tổng số chu kỳ chờ không cho biết
khoảng dừng liên tục dài nhất.

**Hoạt động của mạch.** Trong cùng cửa sổ mô phỏng, testbench đếm số hàng
hoạt động, số tích hữu ích và số lần bật đọc và ghi của từng bank. Với QK,
các cột bị che không được tính vào số tích hữu ích. Khi cần chẩn đoán mức
chuyển mạch, testbench có thể đếm thêm số bit đổi trên các đường W,
activation, xả và điều khiển.

Các lần đo chỉ được so với nhau khi có cùng chuỗi ID, tiền tố, cấu hình và lịch
đáp ứng bộ nhớ. Phải ghi cả thời gian chờ, tổng các số đếm và số đếm trên mỗi
token. Chỉ được báo năng lượng mỗi token khi có phép đo hoặc ước tính công
suất, kèm phương pháp và cửa sổ đo.
