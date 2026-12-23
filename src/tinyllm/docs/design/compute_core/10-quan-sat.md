---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 10. Quan sát, gỡ lỗi và hiệu năng

## 10.1. Giới hạn quan sát qua cổng lõi

**DR-10-01** Lõi chỉ xuất kết quả và thống kê qua các cổng đã quy định. Lõi không có cổng
đọc trực tiếp RAM trên chip hay cổng xuất tensor trung gian. Thiết kế không thêm
bộ nhớ lưu vết (trace) hay giao dịch DDR chỉ để phục vụ đối chiếu trong mô
phỏng.

## 10.2. Hành vi KV cache qua các lượt

**DR-10-02** Với K cũng như V, mỗi tọa độ mới $(\ell,h,L_{prev}+t,d)$ phải được ghi đúng một
lần. Không được ghi lên phần KV đã có (các vị trí trước $L_{prev}$), kể cả ghi
lại cùng giá trị.

**DR-10-03** Với cùng model và cùng chuỗi token ID, kết quả ở cùng vị trí cuối phải giống
nhau dù chuỗi được chạy trong một lệnh hay chia thành nhiều lệnh.

## 10.3. Đếm chu kỳ và lưu lượng

### 10.3.1. Cửa sổ đo

**DR-10-04** Toàn bộ thống kê được xóa về mặt logic tại cạnh reset hoặc cạnh nhận lệnh, kể cả
lệnh sai. Bắt đầu từ cạnh ngay sau cạnh nhận lệnh, bộ đếm tính mỗi cạnh lên có
`st_busy = 1` ngay trước cạnh đó.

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
| 1 | `issue` | 1 khi issue một cặp toán hạng thật, kể cả tích đầu tile |
| 2 | `wait_w` | 1 khi thiếu W theo quy tắc bên dưới |
| 3 | `wait_drn` | 1 khi thiếu slot drain |
| 4 | `wait_e` | 1 khi PV thiếu E |
| 5 | `spacing` | **DR-10-09** 1 khi bước có `cap` phải chờ đủ 64 cạnh kể từ `cap` trước hoặc, với bước kết thúc PV, kể từ bước đầu PV theo [mục 4.7.4](04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile) |
| 6 | `switch` | 1 khi đã có descriptor kế tiếp nhưng phải đợi mảng rỗi để đổi `row_en` hoặc chế độ |
| 7 | `finish` | 1 khi issue chu kỳ kết thúc |
| 8 | `rd_bytes` | `MEM_DW/8` khi handshake `mem_rd` |
| 9 | `wr_bytes` | `MEM_DW/8` khi handshake `mem_wr` |
| 10 | `data_idle` | **DR-10-10** 1 khi không có lần chuyển dữ liệu đọc lẫn ghi |
| 11 | `rd_gap` | **DR-10-11** 1 khi đầu chu kỳ còn yêu cầu đọc đã được nhận nhưng trong chu kỳ không có lần chuyển dữ liệu đọc |
| 12 | `w_full` | **DR-10-12** 1 khi yêu cầu W của nhóm 0 chỉ bị chặn vì hết slot, theo mục 5.4.5 |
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

**DR-10-19** Bộ đếm 1…7 quan sát ở đầu đường căn chỉnh. Tại cạnh `kill` và trong `DRAIN`, các
bộ đếm 1…7, 12 và 13 không tăng. Các bộ đếm 8…11 vẫn đo cổng ngoài theo trạng
thái trước cạnh.

**DR-10-20** **Chọn nguyên nhân cho bộ đếm 1…7.** Ở mỗi cạnh, tối đa một trong bảy bộ đếm này
tăng, theo mã `array_event`. `array_event` bằng 0 khi có hủy, khi không có
descriptor cần chạy, hoặc khi không có bước nào được xét. Trong các trường hợp
còn lại, mã được chọn theo điều kiện đúng đầu tiên trong thứ tự sau.

1. `switch` (6) khi đổi chế độ hoặc `row_en` mà mảng chưa rỗi.
2. `spacing` (5) khi còn ít nhất một điều kiện khoảng cách ở dòng 5 chưa thỏa.
3. `wait_drn` (3) khi bước cần `cap` nhưng thiếu slot drain.
4. `finish` (7) khi issue chu kỳ kết thúc.
5. `wait_w` (2) khi chế độ của bộ đệm W không khớp hoặc thiếu W cần đọc. Với PV
   thiếu $E$, dùng `wait_e` (4).
6. `issue` (1) khi issue một cặp toán hạng. Bước này không được đếm lần nữa khi
   ra khỏi đường căn chỉnh sau $H$ cạnh.

**DR-10-21** Số byte đọc và ghi gồm cả byte đệm, beat đọc báo lỗi và các giao dịch hoàn tất
trong `DRAIN`. Số này không gồm địa chỉ, phản hồi ghi hay thời gian giữ `valid`
khi chưa handshake.

### 10.3.3. Phân thời gian theo phép và layer

**DR-10-22** Mỗi chu kỳ bận thuộc đúng một pha. Ngoài `RUN`, pha được xác định theo trạng
thái lệnh; `HEAD` thuộc pha LM head. Trong `RUN`, pha được xác định theo các quy
tắc sau.

- Mỗi layer bắt đầu ở chu kỳ sau khi embedding, hoặc residual sau FFN của layer
  trước, hoàn tất. Pha đầu tiên là Norm trước attention.
- **DR-10-23** Lõi chuyển sang pha của một phép nhân ma trận tại **chính cạnh nhận** `mm`.
  Pha và layer này được giữ trong lúc phát, chờ ghi đích hay chờ descriptor kế
  tiếp.
  Thời gian của các lần QK, PV, gate và up được cộng dồn riêng theo loại phép
  trong layer.
- **DR-10-24** Sau khi cả residual và tổng bình phương của O hoàn tất, chu kỳ kế tiếp thuộc
  pha Norm trước FFN. Sau down cuối của model, chu kỳ kế tiếp thuộc pha Norm
  cuối. Mỗi pha Norm gồm cả thời gian chờ điều kiện bắt đầu. Cạnh nhận descriptor
  của LM head được tính ngay vào `head`.
- **DR-10-25** Nếu có lỗi, cạnh phát hiện lỗi và hai cạnh tiếp theo, tới hết cạnh hủy,
  được tính vào pha hiện hành. Trước cạnh hủy, lõi vẫn chạy nên chuyển pha vẫn theo
  DR-10-23; tại cạnh hủy, việc chuyển pha bị bỏ. Sau cạnh hủy, thời gian được tính
  vào `DRAIN`.

**DR-10-26** Bộ đếm của layer $\ell$, phép $o$ có chỉ số $32+16\ell+o$, với $o=4\ldots14$ là
mã bước ở mục 8.5.3.

**DR-10-27** Khối thống kê chốt các sự kiện của lõi vào thanh ghi rồi đếm ở chu kỳ sau;
các quy tắc dưới đây tính theo cạnh của sự kiện. Với layer hiện hành, khối dùng một
thanh ghi 32 bit cho pha đang chạy và một RAM phân tán $16\times32$ giữ tổng của các
pha còn lại. Ở mỗi cạnh, chỉ một pha được cộng, và tối đa một ô BRAM được ghi theo
thứ tự ưu tiên sau.

1. **Hủy trong pha của layer:** ghi tổng của pha hiện hành, **gồm cả cạnh hủy**.
   Mọi chuyển pha ở cùng cạnh bị bỏ.
2. **Hoàn tất O hoặc down** (đã đủ cả hai xác nhận): ghi tổng của pha đó, gồm cả
   cạnh hiện tại. Sau khi ghi down, tăng số layer hoàn tất và xóa nhóm thanh ghi
   tích lũy.
3. **Handshake `mm` làm đổi pha:** ghi tổng **trước cạnh** của pha cũ, nếu pha này
   thuộc layer, và cộng cạnh hiện tại vào pha mới. Tổng của các đoạn thuộc cùng
   một phép được giữ qua các lần ghi, áp dụng cho QK, PV, gate và up.
4. **Các cạnh khác:** chỉ cập nhật thanh ghi, không ghi BRAM.

**DR-10-28** Số đếm theo layer nằm trong một BRAM18 $512\times32$. Một mask 11 bit đánh
dấu các ô đã ghi của layer đang chạy và được xóa khi sang layer mới. **DR-10-29** Đọc một ô
chưa ghi trả về 0, kể cả ô của layer chưa chạy, nên không cần xóa từng word trong
RAM. Các pha ngoài layer dùng bộ đếm riêng.

## 10.4. Đọc bộ đếm

**DR-10-30** Lõi chỉ nhận yêu cầu đọc khi `perf_req` bằng 1, lõi không bận và không nhận lệnh
ở cùng cạnh. Các yêu cầu khác bị bỏ, không được xếp hàng. Mỗi chu kỳ lõi nhận
tối đa một yêu cầu. Đúng hai chu kỳ sau khi nhận yêu cầu, `perf_valid` bằng 1
cùng với `perf_data` và `perf_overflow`. Nếu chỉ số chưa được dùng, `perf_data`
bằng 0. Wrapper phải luôn sẵn sàng nhận kết quả. Reset hủy cả kết quả đang chờ
trả.

**DR-10-31** Giá trị được đọc ở cạnh sau cạnh nhận yêu cầu. Nếu lõi nhận lệnh mới ở cạnh
đọc hoặc cạnh trả kết quả, wrapper vẫn nhận giá trị cũ. Cổng đọc RAM chỉ được bật khi truy vấn
một ô có hiệu lực. Địa chỉ thanh ghi cho CPU và việc chuyển miền xung nhịp
nằm ở wrapper.

## 10.5. Quan hệ giữa các số đếm

Khi bộ đếm không tràn, các số đếm phải thỏa các điều kiện sau.

- **DR-10-32** `busy` bằng tổng các chỉ số 15…21 cộng thời gian của 30 layer.
  Tổng các chỉ số 1…7 không được vượt `busy`.
- **DR-10-33** Với lượt thành công, `out` bằng `out_wait` cộng 1. Số byte
  đọc và ghi của lượt phải khớp với lưu lượng theo cấu hình ở
  [mục 3.5](03-du-lieu-bo-nho.md#35-các-đường-truyền-dữ-liệu).
