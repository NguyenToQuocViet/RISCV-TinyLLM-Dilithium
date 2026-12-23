---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 5. DMA và prefetch

## 5.1. Cấu trúc

**DR-05-01** DMA là khối duy nhất phát yêu cầu của lõi ra
[cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ). DMA tự sinh các yêu cầu từ nội
dung lệnh và bảng mô tả model đang giữ; bộ điều phối không phải ra lệnh cho từng
phép.

DMA chỉ trao đổi với các khối khác những thông tin sau.

- Bộ điều phối báo cho DMA việc bắt đầu lượt, kết quả kiểm tra bảng mô tả model,
  token ID và việc hủy lượt.
- Tầng đọc hệ số của khối hậu xử lý báo trực tiếp cho DMA khi giải phóng một nửa bộ đệm
  hệ số layer.
- DMA đồng bộ với các khối dùng dữ liệu thông qua bộ đếm chỗ trống của từng bộ
  đệm.

![Cấu trúc DMA. Nét liền là dữ liệu, nét đứt là bộ đếm chỗ trống và sự kiện.](figures/build/dma_khoi.svg)

| Thành phần | Việc |
|-----------|---------------------------------|
| Bộ sinh luồng | Mỗi luồng có một bộ sinh. Bộ sinh tạo địa chỉ và độ dài của yêu cầu kế tiếp, và chỉ đưa yêu cầu ra khi đích có đủ chỗ |
| Bộ phân xử | Chọn một yêu cầu đọc theo ưu tiên của luồng |
| Bảng yêu cầu đang chờ (outstanding) | FIFO `RD_OUTSTANDING` entry. Mỗi entry giữ đích, địa chỉ byte, độ dài và vị trí trong đích của một yêu cầu đọc đã được bên ngoài nhận |
| Bộ định tuyến | Đưa mỗi word dữ liệu trả về tới đích ghi trong entry đầu của bảng yêu cầu đang chờ |
| FIFO chuyển độ rộng | Nhận word 512 bit của các luồng hẹp (luồng có đích nhận 32 bit mỗi chu kỳ). Bộ tách word ở đầu ra đưa 32 bit mỗi chu kỳ vào đích |
| Bộ sinh ghi | Ghi logits qua kênh ghi |

: Thành phần của DMA.

## 5.2. Các luồng

| Ưu tiên | Luồng | Dữ liệu | Đích | Điều kiện để đưa ra yêu cầu kế |
|---|------|----------|------------|------------|
| 1 | Bảng mô tả | Bảng mô tả model, khối hệ số toàn cục | FIFO chuyển độ rộng, rồi bộ điều phối và các bảng toàn cục | Mục 5.7 |
| 2 | Embedding | Bản ghi embedding của token $t$ | [Bộ đệm bản ghi](06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi), slot $t \bmod 2$ | Đã nhận ID và đã giữ chỗ một slot. Nếu bản ghi bị tách, đoạn hai dùng tiếp slot của đoạn đầu |
| 3 | Hệ số layer | Khối hệ số layer, gồm bảng SiLU | FIFO chuyển độ rộng, rồi bộ đệm hệ số layer hoặc bảng SiLU | Mục 5.5; FIFO chuyển độ rộng đủ chỗ |
| 4 | Hệ số LM head | Bảng hệ số LM head | FIFO chuyển độ rộng, rồi bộ đệm hệ số LM head | Mục 5.6.3; FIFO chuyển độ rộng đủ chỗ |
| 5 | W | W của Linear và LM head | [Bộ đệm trọng số](03-du-lieu-bo-nho.md#322-bộ-đệm-trọng-số) | Mục 5.4 |

: **DR-05-02** Các luồng đọc. Số ưu tiên nhỏ được chọn trước. Địa chỉ và độ dài theo
[mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr).

**DR-05-03** **Phân xử.** Mọi điều kiện dưới đây được xét theo trạng thái ngay trước cạnh. Bộ
phân xử có một thanh ghi yêu cầu. Khi thanh ghi này rỗng và số yêu cầu đang chờ
còn dưới `RD_OUTSTANDING`, bộ phân xử chọn luồng có số ưu tiên nhỏ nhất trong
các luồng đủ điều kiện. Bộ phân xử không chọn yêu cầu mới trong lúc reset, và từ
chu kỳ sau cạnh phát hiện lỗi cho tới hết bước hoàn tất giao dịch. Mỗi yêu cầu đi
qua ba bước.

1. **DR-05-04** **Chọn.** Tại cạnh chọn, bộ phân xử chốt yêu cầu vào thanh ghi, tăng chỉ số
   phát của luồng một lần, giữ chỗ phần còn thiếu ở đích và chiếm một entry trong
   hạn mức `RD_OUTSTANDING`. Riêng luồng embedding đã giữ chỗ một slot cho cả bản ghi từ
   cạnh nhận `id`. DMA chỉ nhận `id` khi slot tương ứng trống và bộ sinh đã
   chọn hết các đoạn của mọi token ID nhận trước đó.
2. **DR-05-05** **Phát.** Từ chu kỳ sau, DMA đặt `mem_rd_req_valid = 1` và giữ nguyên yêu cầu
   tới khi bên ngoài nhận, kể cả khi xuất hiện luồng có ưu tiên cao hơn hoặc khi
   lượt bị hủy.
3. **DR-05-06** **Handshake.** Tại cạnh handshake, DMA đưa thông tin của yêu cầu vào bảng yêu
   cầu đang chờ và xóa bit valid của thanh ghi yêu cầu. Bước này không giữ chỗ thêm. Yêu
   cầu kế tiếp được chọn sớm nhất ở cạnh sau.

**DR-05-07** **Bộ đếm và con trỏ.** Giá trị mới của mỗi bộ đếm bằng giá trị cũ cộng tổng các
lượng tăng và trừ tổng các lượng giảm ở cùng cạnh, tính với đủ bit trung gian.
Chỗ vừa giải phóng chỉ được dùng từ chu kỳ sau. Với FIFO có độ sâu $N$:

- Con trỏ quay về 0 sau $N-1$, kể cả khi $N$ không phải lũy thừa của 2. Với
  $N=1$, chỉ số luôn bằng 0.
- Bộ đếm số entry phải biểu diễn được cả giá trị $N$.

**DR-05-08** Trường `len` phải được mở rộng trước khi cộng 1, để biểu diễn được 256 beat.

Luồng bảng mô tả chỉ chạy khi các luồng khác chưa bắt đầu. Luồng 2–4 có số yêu cầu
giới hạn và phải chờ khi đích hết chỗ, nên chúng không thể chặn luồng W mãi.

**DR-05-09** **Đơn vị truyền.** Các số word và số chu kỳ trong phần này tính cho cổng 512 bit,
trừ khi ghi khác. Khi cổng rộng 128 hoặc 256 bit, vùng byte, thứ tự và ranh giới
của các yêu cầu giữ nguyên, và áp dụng các quy tắc sau.

- Một yêu cầu dài $s$ byte có `len` bằng $s/(\texttt{MEM\_DW}/8)-1$.
- Khi đọc, DMA ghép các beat theo địa chỉ tăng dần thành word nội bộ 512 bit. Khi
  ghi, DMA tách word nội bộ theo chiều ngược lại.
- `last` được đếm theo từng yêu cầu ở cổng ngoài. Số word nội bộ đã ghi chỉ tăng
  khi word đó đã đủ dữ liệu.

Một yêu cầu cũng có thể bắt đầu hoặc kết thúc ở giữa một word nội bộ. Có hai
trường hợp:

- **DR-05-10** **Bảng mô tả model** có thể nằm ở địa chỉ bắt đầu giữa một word 64 byte. DMA bắt
  đầu ghép word nội bộ từ byte đầu của bảng và giữ phần lẻ khi chuyển qua ranh
  giới yêu cầu. Chỗ cần giữ bằng số word nội bộ mà yêu cầu chạm tới; word nằm chung
  giữa hai đoạn chỉ được giữ chỗ một lần. Hai đoạn đọc của bảng được phát liền
  nhau theo thứ tự khi còn chỗ.
- **DR-05-11** **Logits:** nếu đoạn đầu kết thúc giữa một word nội bộ, đoạn sau tiếp tục từ
  đúng vị trí byte đó trong slot.

## 5.3. Dữ liệu trả về

- **DR-05-12** Ngoài lúc reset, DMA luôn giữ `mem_rd_ready=1`. Mỗi word dữ liệu nhận được thuộc
  về entry đứng đầu bảng yêu cầu đang chờ ngay trước cạnh đó. Ở mỗi lần
  handshake, DMA tăng vị trí byte thêm số byte của một beat. Tại beat cuối của
  yêu cầu, DMA kiểm tra `mem_rd_last` và loại entry khỏi bảng, kể cả khi ở cùng
  cạnh có entry mới được thêm vào.
- **DR-05-13** Khi ghép đủ 64 byte, DMA chốt dữ liệu cùng đích, làn hoặc nửa, vị trí và dấu
  cuối của yêu cầu đó, rồi ghi vào đích ở cạnh kế tiếp. Lần ghi dùng thông tin
  đã chốt, không dùng entry đang đứng đầu bảng, vì entry cũ có thể đã bị loại.
  Khi hủy lượt, DMA bỏ các lần ghi còn đang chờ.
- Số word đã ghi của một đích chỉ tăng khi dữ liệu thật sự được ghi vào đích đó.
  Với các luồng hẹp, thông tin về đích và vị trí phải đi kèm dữ liệu qua cả bộ
  tách word.

## 5.4. Luồng W và bộ đệm trọng số

### 5.4.1. Thứ tự đọc

**DR-05-14** Bộ sinh luồng W duyệt cùng chuỗi phép với matmul engine:

```text
for l = 0 .. n_L - 1:
    for mỗi Linear của layer l, theo thứ tự ở mục 4.8.1 và 4.8.6:
        đọc mọi tile của phép, theo chế độ của phép
LM head: 256 vòng, chế độ tách
```

Chế độ của mỗi phép theo
[mục 4.8.5](04-matmul-os-g.md#485-chọn-chế-độ-theo-số-token-của-phép) và
[mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill). Bộ sinh lấy địa chỉ mục DDR từ bảng mô tả model. Luồng W không chờ phép trước chạy xong. DMA tiếp tục
prefetch W của các phép sau trong lúc lõi chạy attention, RMSNorm hoặc chuyển
layer, kể cả W của LM head. Chỉ chỗ trống trong bộ đệm mới giới hạn việc
prefetch này.

**DR-05-15** DMA quản lý cả địa chỉ đọc, địa chỉ ghi và mọi bộ đếm của bộ đệm trọng số; bộ
đệm chỉ lưu dữ liệu và trả dữ liệu sau độ trễ đọc. Khi mảng issue một bước, bộ
cấp trọng số gửi xung `w_take`. DMA dùng địa chỉ hiện tại để đọc RAM cho bước
đó, kể cả khi bước kế tiếp bị chặn. Số chỗ trống và số word có sẵn được xét theo trạng
thái trước cạnh.

### 5.4.2. Chế độ tách

**DR-05-16** Mỗi làn $g$ là một FIFO 1.024 word. Ba làn có chung vị trí đọc $q$ (10 bit). Một **slot**
là 64 vị trí $q$ liền nhau có cùng $q[9{:}6]$ ở cả ba làn. Mẩu 4 KiB thứ $n$
của làn $g$ nằm ở slot $n \bmod 16$.

| Bộ đếm | Miền | Tăng | Giảm |
|-------|-----|--------------|------------------|
| $n_{slot}$ | $0 \ldots 16$ | 1 khi chọn yêu cầu của nhóm 0 cho một mẩu | 1 khi luồng 2 đọc word có $q \bmod 64 = 63$ |
| $c_g$, $g = 0, 1, 2$ | $0 \ldots 1.024$ | 1 khi DMA ghi một word vào làn $g$ | 1 khi bộ cấp trọng số issue bước $k$, lấy một word của mỗi làn |

: Bộ đếm ở chế độ tách.

- Yêu cầu của nhóm 0 cho mẩu kế tiếp chỉ được chọn khi $n_{slot} < 16$. Yêu cầu
  của nhóm 1 và 2 cho cùng mẩu dùng slot đã giữ chỗ, nên không cần kiểm tra thêm. Với
  mỗi mẩu $r$, DMA phát yêu cầu cho nhóm 0, 1, 2, rồi mới chuyển sang mẩu
  $r + 1$.
- **DR-05-17** Bước $k$ chỉ được issue khi cả ba $c_g>0$ và bộ cấp có thể nhận bước đó. Tại
  cạnh issue, cả ba bộ đếm $c_g$ cùng giảm 1 và $q$ tăng một lần. Địa chỉ $q$
  trước khi tăng, cùng bit cho phép đọc, được đưa tới làn $g$ sau $g$ chu kỳ trễ,
  kể cả khi bước sau bị chặn. $c_g$ không giảm thêm lần nữa khi làn được đọc
  thật. Nhờ đó, một word ở làn 1 hoặc 2 đã được issue sẽ không bị issue lại trong
  lúc chờ đọc.
- Slot được giải phóng khi luồng 2 đọc xong, vì luồng 2 luôn đọc sau luồng 0 và 1.

### 5.4.3. Chế độ chung

**DR-05-18** Ba làn nối thành vòng 3.072 vị trí. Vị trí $a$ (12 bit, quay từ 3.071 về 0)
nằm ở làn $a[11{:}10]$, word $a[9{:}0]$ của làn. Tile thứ $j$ của chuỗi trong chế
độ này bắt đầu ở $b_j$, với $b_0 = 0$ và $b_{j+1} = (b_j + K_j) \bmod 3.072$.

| Bộ đếm | Miền | Tăng | Giảm |
|----|-----|-----------|----------------------|
| $n_{giu}$ | $0 \ldots 3.072$ | 64 khi chọn một yêu cầu | $K_j$ khi giải phóng tile $j$ |
| $n_{moi}$ | $0 \ldots 3.072$ | 1 khi DMA ghi một word | 1 khi bộ cấp trọng số đọc một word trong lần đọc đầu của tile |

: Bộ đếm ở chế độ chung.

- Chỉ chọn yêu cầu khi $n_{giu} \le 3.072 - 64$.
- Trong lần đọc đầu của tile, word kế tiếp chỉ được đọc khi $n_{moi} > 0$. Các lần
  đọc lại không cần kiểm tra, vì tile đã nằm trọn trong vòng.
- **DR-05-19** Mỗi `w_take` tăng $k$ đúng một lần. `repeat=1` trong mọi bước của các lần đọc
  sau lần đầu. `last_use=1` chỉ ở word cuối của lần đọc cuối, kể cả khi tile chỉ
  được đọc một lần.
- Tại $k=K_j-1$, $k$ quay về 0. Nếu tile còn được đọc lại, $b_j$ giữ nguyên. Nếu
  `last_use=1`, $n_{giu}$ giảm $K_j$ và vị trí đầu chuyển sang $b_{j+1}$. Chỉ
  đặt lại các giá trị này ở biên tile hoặc biên lần đọc.
- Địa chỉ đọc là $(b_j+k)\bmod3.072$. Các tổng $b_j+k$ và $b_j+K_j$ được tính
  trên 13 bit, rồi trừ 3.072 một lần khi cần.
- Mọi $K_j$ và mọi địa chỉ yêu cầu là bội số 64 word, nên một yêu cầu nằm trọn
  trong một làn và một tile.

Với $K_j \le 1.536$, vòng chứa được cả tile đang đọc lại và trọn vẹn tile kế
tiếp.

### 5.4.4. Đổi chế độ

**DR-05-20** Ở đầu lượt, mọi bộ đếm và vị trí về 0, và bộ đệm dùng chế độ của phép Linear
đầu tiên. Khi phép kế dùng chế độ tách mà phép trước dùng chế độ chung:

1. Bộ sinh dừng phát yêu cầu W tới khi $n_{giu} = 0$, tức là mọi tile của phép
   trước đã được giải phóng.
2. DMA đặt $q$, vị trí ghi của từng làn, $n_{slot}$ và mọi $c_g$ về 0, rồi phát
   yêu cầu đầu tiên của phép mới.

Trong một lượt có nhiều nhất một lần đổi như vậy. Lần đổi này chỉ xảy ra khi
$T \ge 4$, trước Q của layer cuối. Không có lần đổi nào từ chế độ tách sang chế
độ chung.

### 5.4.5. Điều kiện để DDR không phải chờ

Mục này xét chế độ tách với cổng 512 bit, đọc W theo từng mẩu 4 KiB. Mỗi slot
chứa ba mẩu.

Một yêu cầu chiếm một entry trong hạn mức `RD_OUTSTANDING` từ lúc được chọn. Vì
vậy, số yêu cầu đang chờ gồm cả yêu cầu đang đặt `valid` mà bên ngoài chưa nhận.
Yêu cầu đó không bị đếm lại ở cạnh handshake.

**Cận theo số slot đã giữ chỗ.** Xét một cửa sổ $t$ chu kỳ bắt đầu ngay sau một
lần giải phóng slot. Trong cửa sổ này không có slot nào khác được giải phóng. Gọi
$n_0$ là số slot đã giữ chỗ ở đầu cửa sổ.

- Số mẩu W nhận được word cuối trong cửa sổ không quá $\lceil t/64\rceil$. Mẩu đầu
  có thể chỉ còn thiếu một word, còn mỗi mẩu sau cần 64 chu kỳ.
- Ở cuối cửa sổ còn tối đa `RD_OUTSTANDING` yêu cầu đang chờ.
- Số mẩu W mới được chọn không vượt quá tổng của hai số trên.

Do đó, điều kiện đủ để luôn còn ít nhất một slot trống là

$$
n_0+\left\lceil
\frac{\lceil t/64\rceil+\texttt{RD\_OUTSTANDING}}{3}
\right\rceil \le 15.
$$

Lấy $t_w$ là khoảng dừng nhận W dài nhất ở
[mục 7.1.3](07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode). Vì $K$ chia
hết cho 64, khoảng dừng giữa hai phép nằm đúng ở biên slot. Giả sử 64 lần lấy W
đầu tiên sau khoảng dừng diễn ra liên tiếp. Khi đó, lần giải phóng slot cuối trước
khoảng dừng và lần giải phóng slot kế tiếp cách nhau tối đa $t_w+64$ chu kỳ. Nhóm 2
trễ hai chu kỳ ở cả hai đầu, nên độ trễ này không ảnh hưởng tới kết quả.

Với $t_w=1.728$ và 8 yêu cầu, số slot tăng tối đa $\lceil(28+8)/3\rceil=12$. Vì
vậy, nếu $n_0\le3$ thì luôn còn ít nhất một slot trống. Cận này tính theo tốc độ
đỉnh của cổng và không giả định bộ đệm rỗng ở đầu khoảng dừng.

**Cận theo số mẩu đã nhận hết.** Có thể kiểm tra chặt hơn bằng $f_0$, là số mẩu
đã nhận hết ở đầu cửa sổ mà slot chứa chúng chưa được giải phóng. Các yêu cầu W
đang chờ ở đầu cửa sổ và các yêu cầu mới chọn chỉ có hai khả năng: hoàn tất trong
cửa sổ, hoặc còn chờ ở cuối cửa sổ. Vì vậy số slot không vượt
$\lceil(f_0+\lceil t/64\rceil+\texttt{RD\_OUTSTANDING})/3\rceil$. Với cùng cửa
sổ trên, $f_0\le9$ là đủ, dù DMA đã giữ chỗ thêm slot cho các yêu cầu đang
chờ.

Hai cận trên chỉ dùng khi kiểm tra thiết kế, không yêu cầu thêm bộ đếm trong
RTL.

**DR-05-21** **Kiểm tra trực tiếp.** Hai cận trên chỉ là điều kiện đủ, nên không
thỏa cận chưa có nghĩa là DDR phải chờ. Khi lịch có thêm khoảng trống hoặc khi cận
không thỏa, phải kiểm tra từng chu kỳ bằng $n_{slot}$. Một chu kỳ được đếm là bị
chặn do bộ đệm đầy khi $n_{slot}<16$ là điều kiện duy nhất chưa thỏa để chọn yêu
cầu W kế tiếp của nhóm 0. Mục tiêu
khi decode theo mục 7.1.3 là không có chu kỳ nào như vậy. Khi bộ đệm đầy, DMA
luôn dừng chọn slot mới và không ghi đè dữ liệu.

## 5.5. Hệ số layer và prefetch layer 0

**DR-05-22** Bộ đệm hệ số layer và [bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu) đều có hai
nửa. Nửa $h$ của hai bộ nhớ này cùng chứa một khối hệ số layer và luôn có chung
một trạng thái.

| Trạng thái của nửa $h$ | Vào trạng thái khi |
|----------|----------------------------------|
| `EMPTY` | Reset, hủy lượt hoặc khi nửa được giải phóng. Khi bắt đầu một lượt hợp lệ, mọi nửa cũng về `EMPTY`, trừ nửa được giữ lại theo quy tắc giữ layer 0 |
| `LOADING` | DMA chọn yêu cầu $r=0$ của khối khi nửa đang trống. DMA chốt số layer $\ell$ ở cạnh này |
| `READY` | Word cuối của bảng SiLU đã được ghi thật vào đúng nửa, tức là `param_valid` với `kind=2, index=2047` |

: Trạng thái của một nửa và thời điểm vào trạng thái.

**DR-05-23** **Giải phóng nửa hệ số.** DMA lấy lại nửa của layer $\ell$ sau khi tầng đọc hệ số đã
chốt dữ liệu đọc cho entry drain cuối của down trong layer đó. Nửa này được dùng lại
sớm nhất ở chu kỳ kế tiếp. Từ thời điểm đó, không phép nào của layer $\ell$ còn
đọc nửa $\ell \bmod 2$: RMSNorm của layer đã chạy trước gate, còn thanh ghi hệ
số theo head đã được chép từ đầu layer.

**DR-05-24** **Thứ tự nạp.** Bộ sinh nạp lần lượt các layer
$\lambda = 0, 1, \ldots, n_L - 1$, rồi nạp thêm layer 0 cho lượt sau. Mỗi khối
được nạp vào nửa $\lambda \bmod 2$ và chỉ bắt đầu khi nửa đó trống. Sau yêu cầu
$r=0$, DMA chọn tiếp $r=1\ldots10$ theo thứ tự tăng dần, trong khi nửa vẫn ở
`LOADING` với đúng layer.

Trong lúc một nửa ở `LOADING`, chỉ hệ số và bảng SiLU của khối đó được ghi vào
nửa. Các khối khác chỉ được đọc nửa ở trạng thái `READY` và đúng layer, sớm nhất
từ chu kỳ sau lần ghi cuối.

**DR-05-25** **Giữ layer 0 qua lượt.** Tại cạnh nhận lệnh hợp lệ, nếu lệnh dùng lại model
đang hợp lệ và nửa 0 đang `READY` với hệ số của layer 0, DMA giữ nguyên nửa này
và bắt đầu nạp từ $\lambda=1$. Trong các trường hợp còn lại, DMA vô hiệu cả hai
nửa và bắt đầu từ $\lambda=0$. Quy tắc này chỉ dựa trên trạng thái của nửa 0,
không cần cờ lưu riêng. Lệnh bị từ
chối trước khi chạy không làm thay đổi hai nửa.

Ví dụ với $n_L = 30$: nửa 0 trống khi layer 28 giải phóng nửa hệ số. DMA nạp layer 0
vào nửa 0 trong lúc layer 29 và LM head chạy. Nhờ đó, lượt decode sau bắt đầu
RMSNorm của layer 0 mà không phải chờ hệ số.

## 5.6. FIFO chuyển độ rộng

### 5.6.1. Cấu trúc và giữ chỗ

- **DR-05-26** FIFO 64 word × 512 bit, LUTRAM (`DMA_STAGE_WORDS`). Một cổng ghi nhận word dữ
  liệu trả về, một cổng đọc cấp cho bộ tách word.
- Luồng bảng mô tả, hệ số layer và hệ số LM head chỉ đưa ra yêu cầu khi FIFO
  còn đủ word trống cho phần chỗ mà yêu cầu cần giữ thêm. Word đã giữ chỗ không
  được tính là trống. Mỗi yêu cầu dài tối đa
  64 word nội bộ.
- Bộ tách word đọc word đang tách ngay trong ô của FIFO. Ô được giải phóng khi bộ
  tách word xuất word 32 bit thứ 12. Yêu cầu được chọn sau cạnh này chỉ có thể ghi
  dữ liệu vào ô khi word cũ đã được đọc hết.
- **DR-05-27** Mỗi word chưa xuất hết, gồm cả word đang được tách, phải đi kèm
  đích, nửa và chỉ số tuyệt đối của word 32 bit đầu tiên của nó. Các word thuộc cùng một đoạn được phép
  dùng chung thông tin này nếu thông tin được giữ tới hết đoạn. Khi một word ghép
  chứa dữ liệu ở cả hai phía của ranh giới 4 KiB, chỉ số của word là chỉ số của
  byte đầu trong word ghép.
- Bộ tách word xong một word khi xuất word 32 bit thứ 15, và có thể nhận word
  512 bit kế tiếp ngay ở cùng cạnh.

### 5.6.2. Bộ tách word

**DR-05-28** Bộ tách word lấy từng word 512 bit theo thứ tự vào và xuất 16 word 32 bit, mỗi chu
kỳ một word. Word 32 bit thứ $i$ là bit $[32i + 31 : 32i]$. Đầu ra của bộ tách word
qua một tầng thanh ghi trước khi tới đích. Đích nhận được word 32 bit ở mọi chu kỳ,
vì khi đích đang được nạp, cổng ghi của nó chỉ dành cho DMA.

| Đích | Word 32 bit thứ $n$ của yêu cầu $r$ | Chu kỳ xuất mỗi yêu cầu |
|-----------|---------------------|------------|
| Bộ đệm hệ số layer, nửa $h$ ($r = 0 \ldots 8$) | Word $i = 1.024 r + n$ của khối, ở bank và địa chỉ theo mục 3.2.5 | 1.024 |
| Bảng SiLU, nửa $h$ ($r = 9, 10$) | Word $1.024(r - 9) + n$ của bảng, ghi hai mã theo mục 6.13.3 | 1.024 |
| Bộ đệm hệ số LM head | Word $1.024 r + n$ của bảng, vào slot $r \bmod 3$ theo mục 3.2.5 | 1.024 |
| Bảng toàn cục | Word $1.024r+n$ của khối, tính cả các word đệm. Bộ tách word chỉ phát `param_valid` cho các word thuộc sáu bảng ở mục 3.1.5 | 1.024. `global_done` phát ở vị trí 3.071 |
| Bộ điều phối | Word của bảng mô tả model, đánh số liên tục kể cả khi bảng được đọc bằng hai yêu cầu | 1.024 cho cả bảng |

: Đích của bộ tách word. Yêu cầu $r$ được đánh số trong mục DDR của luồng.

Ví dụ: word 32 bit $n = 300$ của yêu cầu $r = 5$ là word hệ số $i = 5.420$, thuộc đoạn
84, nên được ghi vào bank $84 \bmod 9 = 3$ của nửa đang nạp.

### 5.6.3. Hệ số LM head

- **DR-05-29** Bộ sinh phát 48 yêu cầu theo $r$ tăng dần, từ khi các luồng 2–5 được phép
  chạy. Yêu cầu $r$ chỉ được đưa ra khi $r < F + 3$.
- Slot $r \bmod 3$ được tính là đã ghi ($W$ tăng 1) ở chu kỳ mà bộ tách word ghi word
  32 bit cuối của yêu cầu $r$.

Ba yêu cầu đầu có thể được nạp trong lúc các layer chạy. Nếu hệ số chưa được nạp
kịp, đường drain của LM head phải chờ.

## 5.7. Bảng mô tả và khối hệ số toàn cục

**DR-05-30** Khi nhận lệnh có `cmd_load_desc = 1`, DMA chạy các bước sau trước mọi luồng khác
của lượt:

1. Đọc bảng mô tả model từ `cmd_model_addr` qua FIFO chuyển độ rộng vào bộ
   điều phối.
2. Chờ bộ điều phối báo bảng hợp lệ. Nếu bảng không hợp lệ, DMA không phát thêm
   yêu cầu.
3. Đọc cả mục DDR chứa khối hệ số toàn cục qua FIFO chuyển độ rộng vào các bảng toàn
   cục.
4. Bắt đầu các luồng 2–5 sau khi bộ tách word đã xuất hết khối toàn cục, kể cả
   phần đệm, và model đã hợp lệ.

DMA dùng một bộ đếm word 32 bit liên tục cho cả bảng mô tả model. Mỗi chu kỳ có
dữ liệu, bộ tách word cấp một word 32 bit. Các word đệm của khối toàn cục bị bỏ tại bộ
tách word.

## 5.8. Ghi logits

**DR-05-31** Bộ sinh ghi chỉ chạy khi lệnh có `cmd_logits_en = 1`.

- Khi slot $p \bmod 2$ của [bộ đệm logits](06-hau-xu-ly.md#6152-ghi-logits)
  đầy, bộ sinh tạo một hoặc hai yêu cầu ghi cho 192 byte ở $A_{LG} + 192p$. Word
  $w = 0, 1, 2$ của vòng là byte $64w \ldots 64w + 63$ của slot.
- **DR-05-32** Bộ sinh chọn các đoạn ghi theo thứ tự địa chỉ. Một đoạn chỉ được chọn khi số
  yêu cầu ghi đang chờ còn dưới `WR_OUTSTANDING` và cả kênh địa chỉ lẫn kênh dữ
  liệu đã chuyển xong đoạn trước. Bộ sinh không chọn đoạn mới trong lúc reset, và
  từ chu kỳ sau cạnh phát hiện lỗi cho tới hết bước hoàn tất giao dịch.
- Khi chọn một đoạn, bộ sinh ghi địa chỉ của đoạn vào FIFO phản hồi và giữ entry
  này tới khi nhận được phản hồi ghi. Hai bit riêng theo dõi việc địa chỉ đã
  được chuyển và beat dữ liệu cuối đã được chuyển.
- **DR-05-33** Từ chu kỳ sau cạnh chọn, địa chỉ và dữ liệu được phát độc lập; kênh nào chưa
  được nhận thì giữ nguyên tín hiệu. Con trỏ byte chỉ tăng khi có handshake dữ
  liệu.
  `mem_wr_last` bằng 1 ở beat cuối của từng đoạn. Dữ liệu được phép đi trước địa
  chỉ, nhưng đoạn kế chỉ được chọn khi cả hai bit theo dõi đã đặt.
- **DR-05-34** Slot logits được giải phóng khi bên ngoài nhận xong byte thứ 192 của vòng. Địa chỉ đã
  chốt vẫn được giữ sau khi slot đã được giải phóng. Bộ sinh không cần đợi phản hồi ghi mới
  chọn đoạn tiếp theo, nếu còn chỗ trong `WR_OUTSTANDING`.
- Kênh ghi chạy độc lập với kênh đọc, không qua bộ phân xử đọc.

## 5.9. Lỗi phản hồi

**DR-05-35** Tại cạnh nhận một word đọc hoặc một phản hồi ghi có mã khác `00`, DMA báo ngay cho
bộ điều phối loại lỗi và địa chỉ đầu của yêu cầu, lấy từ entry đầu của FIFO
tương ứng. Lần nhận này vẫn được tính vào tiến độ của yêu cầu. Khi DMA gặp lỗi
hoặc khi bộ điều phối hủy lượt, DMA thực hiện
**bước hoàn tất giao dịch** như sau.

1. **DR-05-36** **Ngừng chọn yêu cầu mới.** Từ chu kỳ sau cạnh lỗi, DMA không chọn thêm
   yêu cầu, và vẫn thực hiện mọi handshake với bên ngoài theo tín hiệu trước cạnh.
   Yêu cầu đã chọn, kể cả yêu cầu được chọn ngay tại cạnh lỗi, được giữ cho tới khi
   bên ngoài nhận. Với đoạn ghi đã chọn, DMA gửi đủ cả địa chỉ và dữ liệu.
2. **DR-05-37** **Nhận hết dữ liệu đọc.** DMA nhận tới `mem_rd_last` của từng yêu cầu đọc và
   bỏ dữ liệu, không chờ đích. Bit valid của dữ liệu trong FIFO chuyển độ rộng
   và của các lần ghi vào đích đang trên đường đều bị xóa. Đường nhận phản
   hồi vẫn hoạt động.
3. **DR-05-38** **Gửi nốt dữ liệu ghi.** Nếu còn dữ liệu ghi phải gửi:
   - DMA tiếp tục điều khiển `log_sel` theo slot, word và vị trí byte đã chốt, và
     giữ `log_data` khi phải chờ. Slot đang gửi bị khóa, không cho ghi đè, tới
     cạnh bên ngoài nhận beat dữ liệu cuối **của đoạn đã chọn**.
   - Tại cạnh đầu tiên sau cạnh lỗi, các slot khác bị bỏ, kể cả slot đang ghi dở và
     đoạn chưa được chọn. Nếu dữ liệu của đoạn đã chọn đã gửi đủ, tính cả lần
     chuyển ở cạnh này, thì slot đang gửi cũng bị bỏ.
   - Địa chỉ và phản hồi còn phải chờ được theo dõi riêng. DMA không đợi
     `log_free` cho vòng bị cắt ngắn. Khi vào `ERROR`, cả hai slot đều trống.
4. **DR-05-39** **Báo hoàn tất.** DMA báo xong khi không còn yêu cầu đang đưa ra, dữ liệu
   phải gửi, phản hồi đang chờ hay lần ghi nội bộ còn hiệu lực. Hai nửa hệ số đã
   bị vô hiệu từ cạnh hủy. Tiền tố KV và model đã nạp thành công được giữ lại.

## 5.10. Reset, bắt đầu và kết thúc lượt

- **DR-05-40** **Sau reset:** không có yêu cầu đang chờ, bảng yêu cầu đang chờ và FIFO chuyển độ rộng rỗng, mọi bộ đếm bằng 0, hai nửa hệ số layer trống.
- **DR-05-41** **Khi nhận lệnh hợp lệ:** mọi bộ sinh về đầu chuỗi; $W$ và $F$ của bộ đệm hệ
  số LM head về 0. Các luồng 2–5 chỉ được phát khi `model_valid` bằng 1 và máy
  trạng thái của lệnh đã vào `EMB` hoặc một trạng thái chạy sau đó.
- **DR-05-42** **DMA xong lượt** khi thỏa tất cả các điều kiện sau. Đây là điều kiện về bộ
  nhớ của [lượt xong](00-ranh-gioi.md#025-cổng-trạng-thái).
  - Mọi bộ sinh đã phát hết yêu cầu, gồm cả lần nạp layer 0 cho lượt sau.
  - Dữ liệu của mọi yêu cầu đọc đã được ghi xong vào đích và FIFO chuyển độ
    rộng đã xuất hết.
  - Không còn yêu cầu hay dữ liệu đang đưa ra, và bảng yêu cầu đang chờ đã rỗng.
  - Mọi yêu cầu ghi đã có phản hồi.

## 5.11. Thời gian nạp

| Luồng | Thời gian ước tính | Hạn dùng đầu tiên |
|-------|-----------------|--------------------|
| Hệ số layer | Ước tính $11 \cdot (1.024 + t_{lat})$ chu kỳ mỗi khối, với $t_{lat}$ là độ trễ đọc. Với $t_{lat} = 300$ ($1\ \mu s$ ở 300 MHz), thời gian là 14.564 chu kỳ | Trước khi layer dùng khối bắt đầu. DMA có thể nạp khối $\ell + 1$ từ lúc layer $\ell - 1$ xong tới lúc layer $\ell$ xong. Để đối chiếu, khi decode, mỗi layer cần trung bình 56.000 chu kỳ để đọc 3.584.000 byte ở 64 byte mỗi chu kỳ |
| Hệ số LM head | Mỗi yêu cầu $1.024 + t_{lat}$ chu kỳ | Trước vòng LM head đầu tiên cần dữ liệu của yêu cầu đó. Mỗi slot đủ cho 5,3 vòng |
| Bản ghi embedding | 10 beat dữ liệu cộng độ trễ đọc và một cạnh ghi cuối; cộng thêm thời gian chờ giữa hai đoạn nếu bản ghi cắt qua ranh giới 4 KiB | Trước khi đọc byte 0 của bản ghi. Sau đó khối ghi embedding phát đủ 576 byte liên tiếp khi không bị chặn |

: **DR-05-43** Áp dụng các hạn dùng ở cột cuối. Cột giữa ước tính thời gian nạp
khi phân xử và đích luôn sẵn sàng, dữ liệu trả liên tục sau word đầu.

Ở cổng 512 bit, mỗi yêu cầu 4 KiB chiếm 64 beat dữ liệu và mỗi bản ghi embedding
chiếm 10 beat. Phần thời gian còn lại là thời gian bộ tách word xuất dữ liệu từ
FIFO chuyển độ rộng; trong lúc đó DDR vẫn truyền được W.
