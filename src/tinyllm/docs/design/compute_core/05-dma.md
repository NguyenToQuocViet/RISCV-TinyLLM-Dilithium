---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 5. DMA và nạp trước

## 5.1. Cấu trúc

DMA là khối duy nhất phát yêu cầu trên [cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ).
DMA tự sinh mọi yêu cầu của một lượt từ lệnh và bảng mô tả model đang giữ. Bộ
điều phối báo bắt đầu lượt, kết quả kiểm bảng, ID token, trả nửa hệ số
và hủy lượt theo [phần 8](08-bo-dieu-phoi.md). DMA đồng bộ với các
khối dùng dữ liệu qua bộ đếm chỗ trống của từng bộ đệm, không qua lệnh theo
từng phép.

![Cấu trúc DMA. Nét liền là dữ liệu, nét đứt là bộ đếm chỗ trống và sự kiện.](figures/build/dma_khoi.svg)

| Thành phần | Việc |
|---|---|
| Bộ sinh luồng | Mỗi luồng ở mục 5.2 có một bộ sinh. Bộ sinh tạo địa chỉ và độ dài của yêu cầu kế tiếp, và chỉ đưa yêu cầu ra khi đích đủ chỗ |
| Bộ phân xử | Chọn một yêu cầu đọc theo ưu tiên ở mục 5.2 |
| Bảng yêu cầu chờ | FIFO `RD_OUTSTANDING` mục. Mỗi mục giữ đích, địa chỉ byte, độ dài và vị trí trong đích của một yêu cầu đọc đã phát |
| Bộ định tuyến | Đưa mỗi từ dữ liệu trả về tới đích của mục đầu bảng yêu cầu chờ |
| Bộ đệm chuyển độ rộng | Nhận từ 512 bit của các luồng hẹp, xả 32 bit mỗi chu kỳ vào đích (mục 5.6) |
| Bộ sinh ghi | Ghi logits qua kênh ghi (mục 5.8) |

: Thành phần của DMA.

## 5.2. Các luồng

| Ưu tiên | Luồng | Dữ liệu | Đích | Điều kiện để đưa ra yêu cầu kế |
|---|---|---|---|---|
| 1 | Mô tả | Bảng mô tả model, khối hệ số toàn cục | Bộ đệm chuyển độ rộng, rồi bộ điều phối và các bảng toàn cục | Mục 5.7 |
| 2 | Embedding | Bản ghi embedding của token $t$ | [Bộ đệm bản ghi](06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi), ngăn $t \bmod 2$ | Ngăn trống; token $t$ đã qua kiểm tra ID |
| 3 | Hệ số layer | Khối hệ số layer, gồm bảng SiLU | Bộ đệm chuyển độ rộng, rồi bộ đệm hệ số layer hoặc bảng SiLU | Mục 5.5; bộ đệm chuyển độ rộng đủ chỗ |
| 4 | Hệ số LM head | Bảng hệ số LM head | Bộ đệm chuyển độ rộng, rồi bộ đệm hệ số LM head | Mục 5.6.3; bộ đệm chuyển độ rộng đủ chỗ |
| 5 | W | W của Linear và LM head | [Bộ đệm nạp trước](03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước) | Mục 5.4 |

: Các luồng đọc. Số ưu tiên nhỏ được chọn trước. Địa chỉ và độ dài theo
[mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr).

**Phân xử.** Khi kênh yêu cầu đọc không có yêu cầu đang đưa ra và bảng yêu cầu
chờ còn chỗ, bộ phân xử chọn luồng có ưu tiên nhỏ nhất trong các luồng có yêu
cầu kế đủ điều kiện.

- Ở chu kỳ chọn, luồng được chọn giữ chỗ trong đích cho toàn bộ dữ liệu của yêu
  cầu, rồi bộ phân xử đặt `mem_rd_req_valid = 1`.
- Yêu cầu giữ nguyên trên kênh tới khi `mem_rd_req_ready = 1`, kể cả khi một
  luồng ưu tiên cao hơn có yêu cầu trong lúc đó
  ([mục 0.2.1](00-ranh-gioi.md#021-quy-tắc-chung)).
- Ở chu kỳ bắt tay, yêu cầu được ghi vào cuối bảng yêu cầu chờ.

Luồng mô tả chỉ chạy khi các luồng khác chưa bắt đầu (mục 5.7). Luồng 2–4 có số
yêu cầu giới hạn và bị chặn bởi chỗ trống của đích, nên luồng W không bị chặn
mãi.

**Đơn vị truyền.** Các số từ và chu kỳ của phần này dùng cấu hình
512 bit, trừ khi ghi khác. Với cổng 128 hoặc 256 bit, giữ nguyên vùng
byte, thứ tự và ranh giới yêu cầu. Trên cổng, một yêu cầu $s$ byte có
`len` bằng $s/(\texttt{MEM\_DW}/8)-1$. Ghép các nhịp đọc theo địa chỉ
tăng thành từ nội bộ 512 bit, tách theo chiều ngược lại khi ghi.
Với bảng mô tả có thể bắt đầu giữa một từ 64 byte, ghép từ byte đầu
bảng và giữ phần lẻ qua biên yêu cầu. Tính chỗ giữ theo số từ nội bộ
mà yêu cầu chạm tới, chỉ giữ một lần với từ chung giữa hai đoạn.
Đếm `last` theo từng yêu cầu ngoài, chỉ tăng số từ nội bộ đã ghi khi
từ đó đủ dữ liệu. Với logits, tiếp tục đúng vị trí byte trong ngăn
nếu đoạn đầu kết thúc giữa từ nội bộ. Hai đoạn đọc bảng mô tả được
phát liền nhau theo thứ tự khi còn chỗ. Với embedding, nếu đã bắt đầu
bản ghi tách đôi thì tiếp tục dùng ngăn đã giữ cho đoạn thứ hai.

## 5.3. Dữ liệu trả về

- Lõi giữ `mem_rd_ready = 1` ở mọi chu kỳ.
- Mỗi từ `mem_rd_data` thuộc yêu cầu ở đầu bảng yêu cầu chờ. Bộ định tuyến đếm
  từ trong yêu cầu, ghi từ thứ $n$ vào vị trí đầu của yêu cầu cộng $n$ trong
  đích, rồi xóa mục đầu bảng ở từ có `mem_rd_last = 1`.
- Mỗi đích dành riêng cổng ghi cho DMA. Từ nội bộ được ghi ở chu kỳ
  sau chu kỳ nhận nhịp cuối tạo thành từ đó, không chờ.
- Bộ đếm "đã ghi" của mục 5.4 và 5.6 tăng ở chu kỳ từ được ghi vào đích.

## 5.4. Luồng W và bộ đệm nạp trước

### 5.4.1. Thứ tự đọc

Bộ sinh luồng W duyệt cùng chuỗi phép với matmul engine:

```text
for l = 0 .. n_L - 1:
    for mỗi Linear của layer l, theo thứ tự ở mục 4.8.1 và 4.8.6:
        đọc mọi tile của phép, theo chế độ của phép (mục 3.3.1)
LM head: 256 vòng, chế độ tách
```

Chế độ của mỗi phép theo [mục 4.8.5](04-matmul-os-g.md#485-chọn-chế-độ-theo-t) và
[mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill). Bộ sinh lấy địa chỉ
mục từ bảng mô tả. Luồng W không chờ phép trước chạy xong. Nó đọc trước qua
attention, RMSNorm, ranh giới layer và LM head, chỉ bị giới hạn bởi chỗ trống
trong bộ đệm.

### 5.4.2. Chế độ tách

Mỗi làn $g$ là một FIFO 1.024 từ. Ba làn có chung vị trí đọc $q$ (10 bit,
[mục 3.3.2](03-du-lieu-bo-nho.md#332-bộ-đệm-nạp-trước)). Một **khe** là 64 vị
trí $q$ liền nhau có cùng $q[9{:}6]$ ở cả ba làn. Mẩu 4 KiB thứ $n$ của làn $g$
nằm ở khe $n \bmod 16$.

| Bộ đếm | Miền | Tăng | Giảm |
|---|---|---|---|
| $n_{khe}$ | $0 \ldots 16$ | 1 khi chọn yêu cầu của nhóm 0 cho một mẩu | 1 khi luồng 2 đọc từ có $q \bmod 64 = 63$ |
| $c_g$, $g = 0, 1, 2$ | $0 \ldots 1.024$ | 1 khi DMA ghi một từ vào làn $g$ | 1 khi bộ cấp cạnh trên dành một từ của mỗi làn cho cùng bước $k$ |

: Bộ đếm ở chế độ tách.

- Yêu cầu của nhóm 0 cho mẩu kế chỉ được đưa ra khi $n_{khe} < 16$. Yêu cầu
  của nhóm 1 và 2 cho cùng mẩu dùng khe đã giữ, không kiểm tra thêm. Thứ tự
  phát theo mục 3.3.1: nhóm 0, 1, 2 của mẩu $r$ rồi tới mẩu $r + 1$.
- Chỉ dành bước $k$ khi cả ba $c_g>0$ và bộ cấp có thể nhận bước đó.
  Trừ cả ba cùng cạnh và tăng $q$ một lần. Chuyển địa chỉ cũ và bit đọc
  tới làn $g$ trễ $g$ chu kỳ, kể cả khi bước sau bị chặn. Không trừ lại
  khi đọc vật lý. Như vậy không dùng lại từ đã dành cho làn 1 hoặc 2.
- Khe được trả khi luồng 2 đọc xong, vì luồng 2 đọc sau luồng 0 và 1
  ([mục 4.4.3](04-matmul-os-g.md#443-thời-điểm)).

### 5.4.3. Chế độ chung

Ba làn nối thành vòng 3.072 vị trí. Vị trí $a$ (12 bit, quay từ 3.071 về 0)
nằm ở làn $a[11{:}10]$, từ $a[9{:}0]$ của làn. Tile thứ $j$ của chuỗi trong chế
độ này bắt đầu ở $b_j$, với $b_0 = 0$ và $b_{j+1} = (b_j + K_j) \bmod 3.072$.

| Bộ đếm | Miền | Tăng | Giảm |
|---|---|---|---|
| $n_{giu}$ | $0 \ldots 3.072$ | 64 khi chọn một yêu cầu | $K_j$ khi giải phóng tile $j$ |
| $n_{moi}$ | $0 \ldots 3.072$ | 1 khi DMA ghi một từ | 1 khi bộ cấp cạnh trên đọc một từ trong lần đọc đầu của tile |

: Bộ đếm ở chế độ chung.

- Yêu cầu chỉ được đưa ra khi $n_{giu} \le 3.072 - 64$.
- Lần đọc đầu của tile chỉ đọc từ kế khi $n_{moi} > 0$. Các lần đọc lại không
  kiểm tra, vì tile đã nằm trọn trong vòng.
- Tile được giải phóng ở chu kỳ bộ cấp đọc từ cuối của lần đọc thứ
  $\lceil T/9 \rceil$.
- Mọi $K_j$ và mọi địa chỉ yêu cầu là bội số 64 từ, nên một yêu cầu nằm trọn
  trong một làn và một tile.

Với $K_j \le 1.536$, vòng chứa được cả tile đang đọc lại và trọn tile kế.

### 5.4.4. Đổi chế độ

Ở đầu lượt, mọi bộ đếm và vị trí về 0, và bộ đệm dùng chế độ của phép Linear
đầu tiên. Khi phép kế dùng chế độ tách mà phép trước dùng chế độ chung:

1. Bộ sinh dừng phát yêu cầu W tới khi $n_{giu} = 0$, tức mọi tile đã được giải
   phóng.
2. Đặt $q$, vị trí ghi của từng làn, $n_{khe}$ và mọi $c_g$ về 0, rồi phát yêu
   cầu đầu của phép mới.

Trong một lượt chỉ có một lần đổi như vậy, khi $T \ge 4$, trước Q của layer cuối
(mục 4.8.6). Không có lần đổi từ chế độ tách sang chế độ chung.

### 5.4.5. Điều kiện để DDR không phải chờ

Xét chế độ tách, cổng 512 bit, đọc W theo mẩu 4 KiB. Mỗi khe giữ
ba mẩu. Đếm cả yêu cầu đang giữ `valid` chưa được nhận. Khi chọn yêu
cầu đã giữ trước một mục trong giới hạn `RD_OUTSTANDING`, không đếm
lại ở cạnh bắt tay.

Xét cửa sổ $t$ chu kỳ không trả khe, bắt đầu ngay sau lần trả khe
trước. Gọi $n_0$ là số khe còn giữ ở đầu cửa sổ. Có nhiều nhất
$\lceil t/64\rceil$ mẩu W nhận được từ cuối trong cửa sổ, vì mẩu đầu
có thể chỉ còn một từ và mỗi mẩu sau cần 64 chu kỳ. Số mẩu W mới
được chọn không vượt số đó cộng `RD_OUTSTANDING` còn có thể đang chờ
ở cuối. Một cận đủ để luôn còn ít nhất một khe trống là

$$
n_0+\left\lceil
\frac{\lceil t/64\rceil+\texttt{RD\_OUTSTANDING}}{3}
\right\rceil \le 15.
$$

Với $t_w$ ở [mục 7.1.3](07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode),
đoạn dừng giữa các phép nằm đúng biên khe vì $K$ chia hết cho 64.
Từ lần trả khe cuối tới lần trả khe kế có tối đa $t_w+64$ chu kỳ nếu
64 lần lấy W kế liên tiếp. Độ lệch hai chu kỳ của nhóm 2 giống nhau
ở cả hai đầu. Với $t_w=1.728$ và 8 yêu cầu, số khe tăng tối đa
$\lceil(28+8)/3\rceil=12$. Nếu $n_0\le3$ thì còn ít nhất một khe.
Đây là cận theo tốc độ đỉnh, không giả định bộ đệm rỗng đầu khoảng dừng.

Có thể kiểm chặt hơn bằng số mẩu $f_0$ đã nhận hết nhưng chưa trả
khe ở đầu cửa sổ. Số yêu cầu W còn chờ ở đầu cộng số mới chọn bằng số hoàn tất
trong cửa sổ cộng số còn chờ ở cuối. Vì vậy cận số khe là
$\lceil(f_0+\lceil t/64\rceil+\texttt{RD\_OUTSTANDING})/3\rceil$.
Với cùng cửa sổ, $f_0\le9$ là đủ, dù DMA đã giữ thêm khe cho yêu cầu
đang chờ. Hai cận này chỉ dùng khi kiểm tra, không thêm bộ đếm vào RTL.

Khi có thêm khoảng trống hoặc vượt cận, kiểm trực tiếp từng chu kỳ
bằng $n_{khe}$ ở mục 5.4.2. Đếm chu kỳ chặn do đầy khi yêu cầu W
nhóm 0 kế có thể được chọn nếu bỏ riêng điều kiện $n_{khe}<16$.
Mục tiêu khi decode theo mục 7.1.3 là không có chu kỳ như vậy.
Cận đủ không đạt chưa kết luận DDR phải chờ. Khi đầy, luôn dừng
chọn khe mới, không ghi đè dữ liệu.

## 5.5. Hệ số layer và nạp sẵn layer 0

Bộ đệm hệ số layer ([mục 3.2.5](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số)) và
[bảng SiLU](06-hau-xu-ly.md#6133-bảng-silu) có hai nửa. Nửa $h$ của hai bộ nhớ
cùng giữ một khối hệ số layer và đổi trạng thái cùng nhau.

| Trạng thái của nửa $h$ | Vào trạng thái khi |
|---|---|
| Trống | Reset; nhận lệnh hợp lệ, trừ trường hợp giữ layer 0 ở dưới; đã trả nửa hệ số |
| Đang nạp layer $\ell$ | DMA đưa ra yêu cầu đầu của khối hệ số layer $\ell$ |
| Sẵn sàng layer $\ell$ | Bộ đệm chuyển độ rộng ghi xong từ cuối của yêu cầu thứ 11 của khối |

: Trạng thái của một nửa.

**Trả nửa hệ số.** DMA lấy lại nửa của layer $\ell$ khi tầng đọc hệ số
đọc xong mục xả cuối của down trong layer đó. Sau đó không phép nào của layer
$\ell$ còn đọc nửa $\ell \bmod 2$: RMSNorm của layer đã chạy trước gate, còn
thanh ghi hệ số theo head đã chép từ đầu layer
([mục 6.3.2](06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ)).

**Thứ tự nạp.** Bộ sinh nạp lần lượt các layer $\lambda = 0, 1, \ldots, n_L - 1$,
rồi nạp thêm layer 0 cho lượt sau. Mỗi khối được nạp vào nửa $\lambda \bmod 2$
và chỉ bắt đầu khi nửa đó trống. Yêu cầu $r = 0 \ldots 10$ của khối phát theo
$r$ tăng dần (mục 3.3.1).

**Giữ layer 0 qua lượt.** Khi lần nạp layer 0 ở cuối lượt xong, DMA đặt cờ
*giữ layer 0*.

- Nếu cờ bằng 1 khi nhận lệnh có `cmd_load_desc = 0`, nửa 0 ở trạng thái sẵn sàng
  layer 0 và bộ sinh bắt đầu từ $\lambda = 1$.
- Reset, lệnh hợp lệ có `cmd_load_desc = 1` và lượt dừng vì lỗi đều xóa cờ.

Ví dụ với $n_L = 30$: nửa 0 trống khi layer 28 trả nửa hệ số. DMA nạp layer 0 vào nửa 0
trong lúc layer 29 và LM head chạy. Lượt decode sau bắt đầu RMSNorm của layer 0
mà không chờ hệ số.

Khối dùng hệ số chờ trạng thái sẵn sàng theo
[mục 6.3.3](06-hau-xu-ly.md#633-hệ-số-chưa-sẵn-sàng).

## 5.6. Bộ đệm chuyển độ rộng

### 5.6.1. Cấu trúc và giữ chỗ

- FIFO 64 từ × 512 bit, LUTRAM (`DMA_STAGE_WORDS`,
  [mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp)). Một cổng ghi nhận từ dữ
  liệu trả về, một cổng đọc cấp cho bộ xả.
- Luồng mô tả, hệ số layer và hệ số LM head chỉ đưa ra yêu cầu khi số từ trống chưa giữ
  đủ chứa phần cần giữ thêm theo mục 5.2. Mỗi yêu cầu dài tối đa 64 từ
  nội bộ.
- Chỗ giữ được trả khi bộ xả lấy từ khỏi FIFO.

### 5.6.2. Bộ xả

Bộ xả lấy từng từ 512 bit theo thứ tự vào và xuất 16 **từ hẹp** 32 bit, mỗi
chu kỳ một từ hẹp. Từ hẹp thứ $i$ là bit $[32i + 31 : 32i]$. Đích nhận từ hẹp ở
mọi chu kỳ, vì cổng ghi của đích chỉ dùng cho DMA khi đích đang được nạp.

| Đích | Từ hẹp thứ $n$ của yêu cầu $r$ | Chu kỳ xả mỗi yêu cầu |
|---|---|---|
| Bộ đệm hệ số layer, nửa $h$ ($r = 0 \ldots 8$) | Từ $i = 1.024 r + n$ của khối, ở bank và địa chỉ theo mục 3.2.5 | 1.024 |
| Bảng SiLU, nửa $h$ ($r = 9, 10$) | Từ $1.024(r - 9) + n$ của bảng, ghi hai mã theo mục 6.13.3 | 1.024 |
| Bộ đệm hệ số LM head | Từ $1.024 r + n$ của bảng, vào ngăn $r \bmod 3$ theo mục 3.2.5 | 1.024 |
| Bảng của khối hệ số toàn cục | Từ $1.024 r + n$ của khối, vào bảng theo offset ở mục 3.1.5; từ đệm bị bỏ | Tới 1.024 |
| Bộ điều phối | Từ của bảng mô tả model, nối liên tục khi tách yêu cầu | 1.024 cho cả bảng |

: Đích của bộ xả. Yêu cầu $r$ đánh số trong mục DDR của luồng.

Ví dụ: từ hẹp $n = 300$ của yêu cầu $r = 5$ là từ hệ số $i = 5.420$, thuộc đoạn
84, nên được ghi vào bank $84 \bmod 9 = 3$ của nửa đang nạp.

### 5.6.3. Hệ số LM head

- Bộ sinh phát 48 yêu cầu theo $r$ tăng dần, từ khi các luồng 2–5 được phép chạy. Yêu cầu
  $r$ chỉ được đưa ra khi $r < F + 3$ ([mục 3.2.5](03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số)).
- Ngăn $r \bmod 3$ được tính là đã ghi ($W$ tăng 1) ở chu kỳ bộ xả ghi từ hẹp
  cuối của yêu cầu $r$.

Ba yêu cầu đầu có thể nạp trong lúc các layer chạy. Nếu chưa kịp,
đường xả LM head chờ theo mục 6.3.3.

## 5.7. Bảng mô tả và khối hệ số toàn cục

Khi nhận lệnh có `cmd_load_desc = 1`, DMA chạy các bước sau trước mọi luồng khác
của lượt:

1. Đọc bảng mô tả model từ `cmd_model_addr` qua bộ đệm chuyển độ rộng vào bộ
   điều phối.
2. Chờ bộ điều phối báo bảng hợp lệ. Nếu bảng không hợp lệ, DMA không phát thêm
   yêu cầu.
3. Đọc cả mục khối hệ số toàn cục qua bộ đệm chuyển độ rộng vào các bảng ở
   [mục 3.1.5](03-du-lieu-bo-nho.md#315-hệ-số).
4. Bắt đầu các luồng 2–5 sau khi đã xả hết cả khối, kể cả đệm,
   và model hợp lệ.

Độ dài đọc và cách tách yêu cầu theo
[mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr). Dùng bộ đếm từ
hẹp chung cho cả bảng mô tả theo [mục 8.2](08-bo-dieu-phoi.md#82-bảng-mô-tả-model).
Cấp một từ hẹp mỗi chu kỳ có dữ liệu, bỏ từ đệm của khối toàn cục tại
bộ xả.

## 5.8. Ghi logits

Bộ sinh ghi chỉ chạy khi lệnh có `cmd_logits_en = 1`.

- Khi ngăn $p \bmod 2$ của [bộ đệm logits](06-hau-xu-ly.md#6152-ghi-logits) đầy,
  bộ sinh tạo một hoặc hai yêu cầu ghi cho 192 byte ở $A_{LG} + 192p$
  ([mục 3.3.1](03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr)). Từ $w = 0, 1, 2$ của
  vòng là byte $64w \ldots 64w + 63$ của ngăn.
- Bộ sinh chỉ đưa ra yêu cầu ghi khi số yêu cầu ghi chưa có phản hồi nhỏ hơn
  `WR_OUTSTANDING`.
- Khi chọn một đoạn, giữ một chỗ chờ phản hồi và cam kết gửi cả địa
  chỉ lẫn dữ liệu. Hai kênh bắt tay độc lập. Đánh dấu `mem_wr_last`
  ở từ cuối **từng yêu cầu**. Không chọn đoạn kế trước khi cả địa chỉ
  và từ cuối của đoạn này được nhận. Không cần đợi phản hồi nếu còn chỗ.
- Dữ liệu ghi theo thứ tự yêu cầu. Ngăn trống lại ở chu kỳ từ cuối của ngăn được
  nhận (`mem_wr_valid = 1` và `mem_wr_ready = 1`).
- Kênh ghi chạy độc lập với kênh đọc, không qua bộ phân xử đọc.

## 5.9. Lỗi phản hồi

Tại cạnh nhận từ đọc hoặc phản hồi ghi có mã khác `00`, DMA báo ngay
lỗi và địa chỉ đầu yêu cầu cho bộ điều phối, lấy từ đầu FIFO tương ứng.
Vẫn tính lần nhận này vào tiến độ. Khi có lỗi DMA hoặc khi bộ điều phối
hủy lượt theo [mục 8.5.2](08-bo-dieu-phoi.md#852-dừng-và-phục-hồi),
DMA thu hồi như sau.

1. Từ chu kỳ sau không chọn thêm yêu cầu. Giữ yêu cầu đã đưa ra tới
   khi được nhận. Giữ cả đoạn ghi đã cam kết dù chỉ địa chỉ hoặc chỉ
   dữ liệu đã được nhận.
2. Nhận tới `mem_rd_last` cho từng yêu cầu đọc, bỏ dữ liệu, không
   chờ đích. Xóa hiệu lực dữ liệu trong bộ chuyển độ rộng và các lần
   ghi đích đang trên đường. Giữ đường nhận phản hồi hoạt động.
3. Giữ ngăn logits còn dữ liệu phải gửi, gửi nốt từng đoạn đã cam kết,
   nhận tất cả phản hồi ghi. Nếu lỗi giữa hai đoạn của một vòng, bỏ
   đoạn chưa cam kết.
4. Báo thu hồi xong khi không còn yêu cầu đang đưa ra, dữ liệu phải
   gửi, phản hồi đang chờ hay lần ghi nội bộ còn hiệu lực. Xóa cờ
   giữ layer 0 và trạng thái tạm của lượt. Không xóa tiền tố KV hoặc
   model đã nạp thành công.

## 5.10. Reset, bắt đầu và kết thúc lượt

- **Sau reset:** không có yêu cầu đang chờ, bảng yêu cầu chờ và bộ đệm chuyển độ
  rộng rỗng, mọi bộ đếm bằng 0, cả hai nửa hệ số layer trống, cờ giữ layer 0
  bằng 0.
- **Khi nhận lệnh hợp lệ:** mọi bộ sinh về đầu chuỗi; $W$, $F$ của bộ đệm hệ số
  LM head về 0; bộ đệm nạp trước theo mục 5.4.4; hai nửa hệ số layer theo
  mục 5.5. Chỉ cho phép các luồng 2–5 phát khi `model_valid` bằng 1
  và máy lệnh đã vào `EMB` hoặc bước chạy sau đó.
- **DMA xong lượt** khi mọi bộ sinh đã phát hết yêu cầu, gồm cả lần nạp layer 0
  cho lượt sau, tất cả lượt đọc đã ghi xong vào đích, bộ chuyển độ rộng
  đã xả hết, không còn yêu cầu hay dữ liệu đang đưa ra, bảng yêu cầu chờ
  rỗng và mọi yêu cầu ghi đã có phản hồi. Đây là
  điều kiện về bộ nhớ của [lượt xong](00-ranh-gioi.md#025-cổng-trạng-thái).

## 5.11. Thời gian nạp

| Luồng | Thời gian | Phải xong trước |
|---|---|---|
| Hệ số layer | Ước tính $11 \cdot (1.024 + t_{lat})$ chu kỳ mỗi khối, $t_{lat}$ là độ trễ đọc. Với $t_{lat} = 300$ ($1\ \mu s$ ở 300 MHz) là 14.564 chu kỳ | Layer dùng khối bắt đầu. Khối $\ell + 1$ có từ lúc layer $\ell - 1$ xong tới lúc layer $\ell$ xong. Mốc đối chiếu trung bình khi decode là 56.000 chu kỳ để đọc 3.584.000 byte mỗi layer ở 64 byte mỗi chu kỳ |
| Hệ số LM head | Mỗi yêu cầu $1.024 + t_{lat}$ chu kỳ | Vòng đầu cần yêu cầu đó. Mỗi ngăn đủ cho 5,3 vòng |
| Bản ghi embedding | $t_{lat}$ + 10 chu kỳ | Khối ghi embedding đọc ngăn; mỗi token dùng ngăn 576 chu kỳ |

: Ước tính khi không chờ phân xử, không bị chặn bởi đích và dữ liệu
trả liên tục sau từ đầu. Thời gian W ở mục 5.4.5.

Mỗi yêu cầu 4 KiB chiếm 64 nhịp dữ liệu ở 512 bit, mỗi bản ghi embedding chiếm 10 nhịp. Phần còn lại là thời gian
xả, trong lúc đó DDR vẫn chở W.
