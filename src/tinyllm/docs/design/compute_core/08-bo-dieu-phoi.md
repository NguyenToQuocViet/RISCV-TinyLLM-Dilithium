---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 8. Bộ điều phối

## 8.1. Phân cấp điều khiển

**DR-08-01** Bộ điều phối gồm máy trạng thái của lệnh, bộ đọc bảng mô tả model và scheduler
(bộ lập lịch, phát lần lượt các phép của lượt). Mỗi lệnh chạy đúng một lượt.
Thứ tự các phép được cố định trong mạch; bảng mô tả model chỉ chứa tham số và vị
trí dữ liệu.

| Khối giữ trạng thái | Phạm vi điều khiển |
|------------|--------------------------------|
| Máy trạng thái của lệnh | Lệnh đang chạy, bảng hợp lệ, `cache_len`, nhận token, trả kết quả và lỗi |
| Bộ đọc bảng | Nhận word 32 bit của DMA, kiểm tra bảng mô tả model và lập bảng địa chỉ trên chip |
| Scheduler | Layer, bước trong layer, token attention, cặp gate/up, descriptor kế tiếp và điều kiện chuyển bước |
| DMA | Vị trí prefetch, yêu cầu đang chờ, chỗ đã giữ và trạng thái từng đích nạp |
| Matmul engine | Tile, khối token, khối key, kênh vào, đổi chế độ, giữ chỗ trong FIFO drain và tag |
| Hậu xử lý và bộ nhớ | Điều khiển từng pipeline, chọn hệ số, địa chỉ đích và xác nhận ghi cuối |

: Khối chịu trách nhiệm cập nhật từng nhóm trạng thái.

DMA và scheduler duyệt W theo cùng một quy tắc, nhưng mỗi bên tự giữ vị trí duyệt
của mình.

## 8.2. Bảng mô tả model

### 8.2.1. Định dạng trong DDR

**DR-08-02** Phiên bản định dạng 1 dài đúng 4.096 byte, gồm 1.024 word unsigned 32 bit,
little-endian. Word $i$ nằm ở địa chỉ `cmd_model_addr` $+4i$. DMA luôn đọc độ dài
cố định này, không dựa vào trường độ dài trong bảng. Địa chỉ bảng chỉ cần căn
theo word của [cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ), không cần căn 4 KiB.

| Word | Giá trị |
|-----|---------------------------------------|
| 0 | `0x4D4C4C54`, bốn byte ASCII `TLLM` theo địa chỉ tăng |
| 1 | Phiên bản định dạng, bằng 1 |
| 2 | Độ dài bảng theo byte, bằng 4.096 |
| 3 | Số mục DDR, bằng $8n_L+4=244$ |
| 4…10 | Lần lượt `N_LAYER`, `D_MODEL`, `D_FF`, `N_HEAD`, `N_KV_HEAD`, `D_HEAD`, `VOCAB` |
| 11…15 | 0 |
| 16…991 | 244 bản ghi theo địa chỉ đầu tăng dần |
| 992…1.023 | 0 |

: Định dạng của bảng mô tả model.

**DR-08-03** Định dạng này gắn với [số học của lõi](02-so-hoc.md#21-phiên-bản-số-học) và
[bố trí DDR](03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr). Mọi thay đổi không tương
thích về cách giải mã phải đi kèm một phiên bản định dạng mới. Lõi chỉ so phiên
bản định dạng; phiên bản của công cụ đóng gói được công cụ ghi riêng trong hồ sơ
tạo dữ liệu.

**DR-08-04** Bản ghi thứ $i=0\ldots243$ bắt đầu ở word $16+4i$.

| Word tương đối | Nội dung |
|---|---|
| 0 | Bit [7:0] là loại, [15:8] là layer, [31:16] bằng 0 |
| 1, 2 | Địa chỉ byte $A$ unsigned 64 bit, word thấp trước |
| 3 | Độ dài $S$ theo byte, kể cả đệm đến bội số 4 KiB |

: Bốn word của một bản ghi. Với loại 0…7, layer là $\ell=0\ldots n_L-1$. Loại 8…11
dùng layer `0xFF`.

| Loại | Dữ liệu | $S$ (byte) | Chỉ số tra $u$ |
|---|---|---|---|
| 0, 3 | W của Q, O | 331.776 | $8\ell+$ loại |
| 1, 2 | W của K, V | 110.592 | $8\ell+$ loại |
| 4, 5, 6 | W của gate, up, down | 884.736 | $8\ell+$ loại |
| 7 | Khối hệ số layer | 45.056 | $8\ell+7$ |
| 8 | W của LM head | 28.311.552 | 240 |
| 9 | Hệ số LM head | 196.608 | 241 |
| 10 | Bản embedding | 31.457.280 | 242 |
| 11 | Khối hệ số toàn cục | 12.288 | 243 |

: Các loại mục DDR và chỉ số tra $u$ trong bảng địa chỉ trên chip.

Chỉ số tra $u$ không phụ thuộc vào thứ tự đặt các mục DDR hay thứ tự thực
thi.

Ví dụ, W của K tại layer 2 đặt ở địa chỉ `0x0100_0000` có bản ghi gồm bốn word
`0x0000_0201`, `0x0100_0000`, `0x0000_0000`, `0x0001_B000`. Bộ đọc ghi địa chỉ
này vào ô $u=17$.

### 8.2.2. Kiểm tra và giữ bảng

**DR-08-05** Bộ đọc nhận một word 32 bit ở mỗi chu kỳ mà [bộ tách word của DMA](05-dma.md#562-bộ-tách-word)
có dữ liệu. Chỉ số word chỉ tăng khi nhận được word và không bị đặt lại ở ranh giới giữa
hai yêu cầu đọc.

**DR-08-06** Tại cạnh nhận lệnh hợp lệ có yêu cầu nạp lại, bộ đọc xóa `model_valid`, cờ báo
bảng sai và 244 bit đánh dấu mục DDR đã gặp. Sau đó, bộ đọc thực hiện từng kiểm tra
dưới đây ngay khi đã nhận đủ các word cần thiết.

1. **DR-08-07** **Phần đầu bảng.** So các word đầu bảng với mục 8.2.1 và so cả bảy tham số với
   giá trị ở [mục 1.3.2](01-tong-quan.md#132-tham-số-model). Mọi bit dành riêng
   và mọi word đệm của bảng phải bằng 0.
2. **DR-08-08** **Loại và layer.** Kiểm tra loại và layer trước khi tính $u$. Lỗi xảy ra khi
   loại nằm ngoài bảng, layer sai, hoặc bit đánh dấu của $u$ đã bằng 1 (mục DDR bị lặp). Mỗi bản ghi đúng đặt bit đánh dấu của nó.
3. **DR-08-09** **Độ dài và địa chỉ.** $S$ phải đúng theo loại, $A$ phải chia hết cho 4.096
   và $A+S$ không được vượt $2^{\texttt{MEM\_AW}}$; được phép bằng đúng giá trị
   này. Điều kiện này phải đúng với giá trị 64 bit đầy đủ của $A$, không được thu
   hẹp trước khi kiểm tra. Vì $A$ và $S$ là bội của 4.096, bộ đọc so theo số trang:
   mọi bit của $A$ từ vị trí `MEM_AW` trở lên phải bằng 0, và trang cuối cộng 1
   không vượt $2^{\texttt{MEM\_AW}-12}$. Vùng của bảng mô tả model và vùng ghi
   logits được kiểm tra cuối vùng tại mục 8.3.1.
4. **DR-08-10** **Chồng lấp.** Khoảng $[A,A+S)$ phải nằm ngoài vùng của bảng mô tả model. Từ
   bản ghi thứ hai, $A$ phải lớn hơn hoặc bằng cuối khoảng của bản ghi trước;
   hai mục DDR không bắt buộc liền nhau. RTL không kiểm tra vùng ghi logits có chồng lên các mục DDR hay không; phần mềm chịu trách nhiệm cấp phát vùng này không
   chồng lấp.
5. **DR-08-11** **Kết luận.** Sau word 1.023, khi mọi kiểm tra đã có kết quả, bộ đọc chỉ báo
   bảng hợp lệ nếu đã gặp đủ mọi mục DDR và không có lỗi. Nếu gặp sai lệch định dạng
   giữa chừng, bộ đọc giữ cờ sai và chỉ báo lỗi sau khi đã kiểm tra hết bảng. Độ dài, số mục DDR hay địa chỉ chưa qua kiểm tra không được dùng để phát yêu cầu bộ
   nhớ.

**DR-08-12** Sau khi bảng qua kiểm tra, DMA nạp khối hệ số toàn cục. `model_valid` chỉ được
đặt sau khi mọi word hữu ích đã vào đích và DMA đã xuất hết các word đệm mà không
gặp lỗi. Nếu lỗi đọc xảy ra khi đọc bảng hoặc khi đọc khối toàn cục, cả model mất
hiệu lực; lõi không khôi phục bảng cũ. Lõi không kiểm tra nội dung tensor, hệ số
và LUT; việc này thuộc trách nhiệm của công cụ đóng gói.

**DR-08-13** **Lưu trên chip.** Lõi giữ bảy tham số đã kiểm tra và số trang $A/4096$ của từng mục DDR. Với `MEM_AW` = 31, bảng địa chỉ theo layer có $240\times19$ bit, dùng một
BRAM18 dạng $512\times36$. Bốn địa chỉ của các mục DDR toàn cục nằm trong bốn thanh
ghi 19 bit. 244 bit đánh dấu chỉ được cập nhật trong lúc nạp. Lõi không giữ bản
sao của độ dài hay của toàn bộ bảng 4 KiB. Với độ rộng địa chỉ khác, lõi phải
giữ đủ các bit trang hữu ích, tới bit 63 của định dạng, và mở rộng bằng 0 nếu
cần.

- **DR-08-14** Khi chạy, DMA đọc bảng địa chỉ theo $u$ rồi ghép lại 12 bit 0 ở phía thấp để
  có địa chỉ byte. Bảng có một cổng đọc đồng bộ, trả kết quả sau một chu kỳ. Nếu
  nhiều luồng cùng cần tra, khối hệ số layer được ưu tiên trước W. Luồng chưa
  được chọn giữ nguyên yêu cầu.
- **DR-08-15** DMA giữ địa chỉ gốc của ma trận đang đọc; trong đoạn xen kẽ gate/up, DMA giữ
  cả hai địa chỉ gốc. Khi đã có địa chỉ gốc hiện tại, DMA tra trước địa chỉ gốc
  kế tiếp. Địa chỉ gốc được đổi khi yêu cầu cuối của mục DDR hiện tại đã được nhận;
  riêng gate/up đổi theo cặp. Nhờ vậy không phải tra bảng cho từng word W.
- Từ lúc model hợp lệ đến khi nạp lại, dữ liệu model trong DDR phải được giữ
  nguyên, kể cả trong thời gian giữa các lệnh. Nếu phần mềm đổi dữ liệu này,
  phần mềm phải nạp lại bảng bằng một lệnh có $L_{prev}=0$.

## 8.3. Máy trạng thái của lệnh

### 8.3.1. Nhận lệnh

**DR-08-16** Tại cạnh handshake, bộ điều phối kiểm tra trực tiếp các trường trên cổng lệnh và
chỉ lưu các trường cần dùng. $L_{prev}+T$ được tính bằng 11 bit trước khi so với
$L_{max}$. Các kiểm tra dưới đây được xếp theo thứ tự ưu tiên báo lỗi.

1. Bốn điều kiện ở [mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh), dùng
   `cache_len` và `model_valid` **trước** cạnh nhận.
2. Nếu `cmd_load_desc` bằng 1, kiểm tra vùng của bảng mô tả model, dài 4.096
   byte.
3. Nếu `cmd_logits_en` bằng 1, kiểm tra vùng ghi logits, dài 49.152 byte.

Mỗi vùng được kiểm tra phải có địa chỉ đầu căn theo `MEM_DW/8` và, với vùng dài
$S$ byte, không lớn hơn $2^{\texttt{MEM\_AW}}-S$. Địa chỉ mà lệnh không dùng thì
không được kiểm tra.

- **DR-08-17** **Lệnh sai** chuyển lõi sang trạng thái lỗi ngay. Lệnh này không khởi động DMA
  và giữ nguyên model, trạng thái của nửa hệ số đang giữ layer 0, `cache_len`
  và mọi byte KV.
- **DR-08-18** **Lệnh đúng:** bộ điều phối chốt $L_{prev}$, $T$ và $z$, đặt `cache_len` bằng
  $L_{prev}$ và cho DMA bắt đầu một lượt.

### 8.3.2. Chuyển trạng thái

![Máy trạng thái của lệnh. Nét đứt là đường lỗi. Hình bỏ qua các chu kỳ giữ trạng thái và đường reset về IDLE. Đường lỗi trong lượt áp dụng cho DESC, GLOBAL, EMB, RUN và HEAD.](figures/build/dieu_phoi_lenh.svg)

| Trạng thái | Hành động và chuyển khi không lỗi |
|------|-------------------------------------|
| `IDLE` | Nhận một lệnh. Nếu lệnh hợp lệ và yêu cầu nạp bảng, sang `DESC`. Nếu lệnh hợp lệ và dùng model đang giữ, sang `EMB` |
| `DESC` | Đọc và kiểm tra bảng mô tả model. Khi bảng đúng, cho phép DMA dùng địa chỉ khối toàn cục và sang `GLOBAL` |
| `GLOBAL` | Khi `model_valid` được đặt, sang `EMB` |
| `EMB` | Chạy khối ghi embedding và cấp token ID cho DMA. Khi [embedding xong](06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương), sang `RUN` với $\ell=0$ |
| `RUN` | Chạy scheduler. Khi mảng nhận descriptor của LM head, sang `HEAD` |
| `HEAD` | **DR-08-19** Chờ argmax xong và DMA xong, theo dõi bằng hai cờ riêng. Khi đủ cả hai, sang `OUT` |
| `OUT` | Giữ token ra. Tại cạnh bên ngoài nhận token, cập nhật `cache_len`, phát xung báo xong và về `IDLE` |
| `DRAIN` | Hủy công việc nội bộ và hoàn tất các giao dịch bộ nhớ đã đưa ra. Khi không còn giao dịch nào, sang `ERROR` |
| `ERROR` | Giữ lỗi cho tới cạnh `err_clr = 1` rồi về `IDLE` |

: **DR-08-20** Các trạng thái của lệnh.

`IDLE` và `ERROR` ứng với trạng thái rỗi và lỗi ở
[mục 0.2.5](00-ranh-gioi.md#025-cổng-trạng-thái); ở mọi trạng thái còn lại, lõi
bận. Khi điều kiện chuyển chưa thỏa, máy giữ nguyên trạng thái.

**DR-08-21** Sau reset, máy về `IDLE`; `model_valid`, `st_done` và mọi cờ công việc bằng 0.
Bộ đếm số token ID đã nhận và thanh ghi chờ ID được khởi tạo lại khi bắt đầu mỗi
lượt. DMA chạy độc lập với máy trạng thái trong `EMB`, `RUN` và `HEAD`. Mỗi bước
chỉ được khởi động một lần.

### 8.3.3. Nhận token

**DR-08-22** Bộ điều phối chỉ đặt `tok_in_ready` bằng 1 trong `EMB`, khi số token đã nhận nhỏ
hơn $T$ và thanh ghi chờ có thể nhận thêm một ID. Thanh ghi chờ gồm bit hợp lệ,
ID 16 bit và $t$ 9 bit. Thanh ghi được phép nhận ID mới ngay trong cạnh DMA lấy
ID cũ. Bộ đếm số token đã nhận rộng 10 bit; giá trị của bộ đếm trước khi tăng
chính là $t$.

**DR-08-23** Ở mỗi lần handshake, bộ điều phối so ID với $n_V$.

- Nếu ID sai, ID này không được đưa vào DMA và lõi báo lỗi; wrapper phải hủy các
  token đang chờ.
- **DR-08-24** Nếu ID đúng, bộ điều phối tăng bộ đếm và giữ $(t,\mathrm{ID})$ tới khi DMA
  nhận.

DMA chỉ lấy ID khi đã giữ chỗ slot $t\bmod2$ cho cả bản ghi. Khối ghi embedding xử
lý theo thứ tự $t$ và không đợi nhận đủ $T$ ID.

## 8.4. Scheduler

### 8.4.1. Descriptor

**DR-08-25** Scheduler giữ một descriptor kế tiếp và không có hàng đợi vi lệnh. Scheduler đặt
`valid` khi descriptor đã sẵn sàng và đủ điều kiện phát, rồi giữ nguyên các
trường tới khi handshake. Khi nhận, khối đích chép lại cấu hình để dùng cho cả
phép. Nhờ đó, scheduler có thể chuẩn bị ngay descriptor sau mà không ghi đè cấu
hình đang chạy.

**DR-08-26** Mỗi sự kiện xong của một khối là một xung dài một chu kỳ. Bên nhận phải luôn
nhận được xung này và tự giữ cờ nếu chưa dùng ngay.

| Khối nhận | Cấu hình khi bắt đầu |
|-------|------------------------------------|
| DMA | Các trường lệnh đã kiểm tra, tham số model và đường tra địa chỉ. Nếu nạp lại model, DMA chỉ dùng tham số mới sau khi bảng đã qua kiểm tra |
| Ghi embedding | $T$, nguồn bản ghi và đích residual. Hệ số đi cùng từng bản ghi |
| RMSNorm | Loại (trước attention, trước FFN hoặc cuối), layer nếu có, token đầu và số token |
| Matmul engine | Loại phép, layer, chế độ, `row_en`, dãy token, $K$, chỉ số và số lượng tile hoặc vòng, $L$ với attention. Hai nguồn toán hạng được suy ra từ loại phép theo bảng sau |
| Hậu xử lý | $L_{prev}$, $T$ và bit bật ghi logits, giữ trong cả lượt. Lệnh chép hệ số đầu layer mang theo $\ell$. Mỗi entry drain được xử lý theo tag của chính entry đó |

: **DR-08-27** Các trường mà mỗi khối nhận khi bắt đầu.

Không được dùng bước hiện tại của scheduler để định tuyến kết quả, vì kết quả
đang drain có thể thuộc phép trước.

**DR-08-28** Cận vòng lặp được tính từ các tham số model đang giữ. $C$ là số token của phép
và $t_0$ là token đầu: phép chạy cho $U$ có $(t_0,C)=(0,T)$, phép chạy cho một
token $t$ có $(t_0,C)=(t,1)$. Với Linear tách và LM head, hàng $r$ của mỗi nhóm
xử lý token $t_0+r$ khi $r<C$. Với QK và PV, cả 9 hàng cùng xử lý token $t_0$.
Giá trị $t_0$ được mang trong tag tới tận lần ghi vào đích.

| Phép | Nguồn activation, nguồn trọng số | $K$ | Phạm vi đầu ra của một descriptor |
|----|------------|----|------------------|
| Q | A12, W của Q | $d$ | $n_h$ tile |
| K, V | A12, W tương ứng | $d$ | $n_{kv}$ tile mỗi phép |
| QK | Q của $t$, K của layer | $d_h$ | $\lceil L/d_h\rceil$ khối key của một token |
| PV | FIFO E, V của layer | $L$ | Một tile của một token |
| O | Context, W của O | $n_h d_h$ | $d/d_h$ tile |
| gate, up | A12, W tương ứng | $d$ | Chỉ tile hoặc vòng $a$ của một nhánh |
| down | Product, W của down | $d_{ff}$ | $d/d_h$ tile |
| LM head | A12 cuối, W dùng chung | $d$ | $n_V/d_h$ tile |

: Nguồn toán hạng và phạm vi của một descriptor.

Mọi phép bắt đầu từ tile 0, trừ gate và up. Với Linear tách và LM head, số vòng
bằng số tile của toàn ma trận chia cho $G$. Các hàng được chọn theo
[mục 4.2.2](04-matmul-os-g.md#422-hai-chế-độ). Mỗi khối tự tính địa chỉ
activation, KV và hệ số từ các chỉ số trong descriptor hoặc tag.

### 8.4.2. Bước và bộ đếm

**DR-08-29** Trong trạng thái `RUN`, scheduler đi qua các bước logic dưới đây.

- Ở bước phát phép cho mảng, scheduler chuyển bước sau khi mảng nhận descriptor
  qua handshake. Mảng nhận descriptor kế tiếp sớm nhất ở chu kỳ kết thúc của phép
  trước.
- Ở bước phải chờ dữ liệu được ghi, scheduler chuẩn bị sẵn descriptor nhưng chỉ
  đặt `valid` khi đủ điều kiện.

| Bước | Chuyển tiếp |
|---------|-----------------------------------|
| Norm trước attention | Phát lệnh RMSNorm khi đã đủ residual và tổng bình phương; khối RMSNorm tự kiểm tra hệ số khi nhận. Khi RMSNorm xong, phát lệnh chép hệ số và phép đầu tiên của bộ ba Q, K, V |
| Bộ ba | Phát ba descriptor Q, K, V theo đúng thứ tự ở mục 7.1.1. Sau descriptor cuối, đặt $t$ bằng token đầu của $J$ rồi chờ cả Q và KV ghi đủ |
| QK | Phát QK cho token $t$, rồi chuyển sang PV của cùng token |
| PV | Phát PV cho token $t$. Nếu $t<z$, tăng $t$ và $L$ rồi quay lại QK. Nếu $t=z$, chuyển sang chờ context cuối |
| O | Phát khi context cuối đã ghi. Chờ ghi xong residual sau attention và tổng bình phương, rồi chuyển sang Norm trước FFN |
| Norm trước FFN | Chạy RMSNorm một lần cho $J$. Khi xong đặt $a=0$, chuyển sang gate |
| gate | Phát gate của $a$, rồi chuyển sang up |
| up | Phát up của $a$. Nếu còn cặp, tăng $a$ và quay lại gate. Nếu hết cặp, chờ tích cuối được ghi |
| down | Phát khi tích cuối đã ghi. Chờ ghi xong residual sau FFN và tổng bình phương. Nếu $\ell+1<n_L$, tăng $\ell$ và quay lại Norm trước attention; nếu không, chuyển sang Norm cuối |
| Norm cuối | Chạy RMSNorm một lần cho $z$. Khi xong, phát LM head và trả điều khiển về máy trạng thái của lệnh |

: Các bước của scheduler.

**DR-08-30** Ở đầu layer, scheduler phát hai yêu cầu cho hai đích khác nhau: lệnh chép hệ số
và phép Linear đầu tiên. Hai yêu cầu có thể được phát trong cùng chu kỳ và được
theo dõi bằng hai lần handshake riêng. Scheduler chỉ chuyển sang phép thứ hai
khi cả hai yêu cầu đã được nhận. Đường drain phải chờ chép xong, nhưng mảng vẫn
được tính tile đầu trong lúc chờ.

Các bộ đếm của scheduler như sau.

- **DR-08-31** $\ell$ rộng 5 bit; $t$ và $z$ rộng 9 bit. $L$ rộng 10 bit, khởi tạo bằng
  $L_{prev}+t+1$ và không tăng sau token cuối. Khi $J$ chỉ có $z$, $L$ bắt đầu
  ngay ở $L_{prev}+T$.
- $a$ rộng 5 bit. Số cặp gate/up là $d_{ff}/d_h$ ở chế độ chung và
  $d_{ff}/(Gd_h)$ ở chế độ tách. Ở cả hai nhánh, chỉ số tile hoặc vòng đầu của
  descriptor bằng đúng $a$; chỉ số này không được đặt lại khi đổi nhánh.
- Số khối token $\lceil T/9\rceil$ rộng 6 bit, số khối key rộng 4 bit, $K$ rộng
  11 bit và số tile rộng 10 bit. Số vòng có thể bằng 256 nên cần 9 bit; chỉ số
  vòng của LM head chạy từ 0 đến 255.
- **DR-08-32** Chỉ số phát không tăng khi descriptor đang bị chặn. Chỉ số toán hạng không tăng
  khi mảng chèn chu kỳ trống. Tag drain lấy theo phép mà mảng đã nhận, không lấy
  theo bộ đếm của scheduler, vì bộ đếm có thể đã chuyển sang phép mới.

### 8.4.3. Xác nhận kết quả

**DR-08-33** Bộ điều phối dùng các cờ để ghi nhớ xung báo hoàn tất từ các khối. Bộ điều phối
bắt đầu theo dõi mỗi nhóm cờ tại một cạnh handshake trong bảng dưới đây; tại
cạnh đó, giá trị cũ của nhóm bị xóa.

| Cạnh bắt đầu theo dõi | Xác nhận cần giữ tới khi dùng |
|--------------|---------------------------|
| `start_valid` | DMA xong, kể cả trước HEAD |
| Nhận `emb` | Hai xác nhận cuối của embedding, do khối ghi embedding tự giữ |
| Nhận `mm` đầu bộ ba (Q hoặc K) | Q và KV đủ |
| Nhận `mm` QK đầu layer | Context đủ |
| Nhận `mm` gate đầu layer | Tích đủ |
| Nhận `mm` O hoặc down | Ghi residual và tổng cuối của phép đó |
| Nhận `mm` LM head | Argmax xong |

: Thời điểm bắt đầu theo dõi từng nhóm cờ.

**DR-08-34** Xung báo hoàn tất, gồm cả xung báo RMSNorm xong, đi qua một thanh ghi trước
khi bộ điều phối xét. Ở mỗi cạnh, giá trị dùng để xét của một cờ là OR của xung đã
qua thanh ghi và giá trị đang giữ; ngay tại cạnh bắt đầu theo dõi nhóm, giá trị
đang giữ được coi là 0. Bộ điều phối dùng giá trị này để xét chuyển bước ngay
trong cạnh đó. Nếu cờ đã được dùng để chuyển bước thì xóa cờ, kể cả khi xung vừa
tới. Nếu chưa dùng thì giữ giá trị dùng để xét.

**DR-08-35** Reset và `kill` xóa mọi cờ công việc. Mô phỏng phải kiểm tra bằng assertion rằng
không có nhóm nào bị bắt đầu theo dõi lại khi còn đang chờ, và không có xung nào đến trùng
hoặc đến ngoài công việc tương ứng.

| Sự kiện | Khối phát và cạnh xác nhận |
|-------|------------------------------------|
| Q đủ | Đường ghi activation đã ghi chiều thứ hai của cặp cuối, ở tile hoặc vòng cuối và khối token cuối của Q |
| KV đủ | Bộ gom đã nhận entry cuối của cả K và V, đường ghi đã hết entry chờ, và lần ghi KV cuối đang vào URAM. Đường ghi trống lúc ban đầu không đặt cờ này |
| Context đủ | Đã ghi cột 63 của PV tại $(\ell,z)$ |
| Tích đủ | Đã ghi cột 63 của up ở cặp cuối; ở chế độ chung, đó là cột 63 của khối token cuối |
| Residual đủ | Cả lần ghi cuối của O hoặc down và lần cập nhật tổng bình phương cuối của phép đó đều đã xong. Hai xác nhận này được giữ độc lập |
| Giải phóng nửa hệ số | Tầng đọc hệ số đã đọc xong hệ số cho entry cuối của down trong layer. DMA nhận sự kiện này kèm $\ell$, độc lập với cờ residual |
| Argmax xong | Đã cập nhật kết quả với ứng viên cuối. Slot logits cuối được ghi đủ sau đó vài chu kỳ; việc ghi logits ra DDR được theo dõi bằng cờ DMA xong |

: **DR-08-36** Các sự kiện hoàn tất.

**DR-08-37** Bộ chọn đích nhận biết lần ghi cuối bằng layer, phép, chỉ số cuối và cột của
chính entry vừa ghi. Dữ liệu được xác nhận chỉ được đọc từ cạnh sau cạnh có xung
xác nhận.

## 8.5. Hoàn tất và báo lỗi

### 8.5.1. Trả token

**DR-08-38** `tok_out_valid` chỉ bằng 1 trong trạng thái `OUT`. Giá trị ID lấy trực tiếp từ
ID mà [argmax](06-hau-xu-ly.md#6151-chọn-token) đang giữ. Lõi đặt
`tok_out_valid` mà không đợi `tok_out_ready`. Khi bên ngoài chưa sẵn sàng, lõi
giữ nguyên ID, trạng thái bận và `cache_len`. Điều kiện DMA xong không phụ thuộc
cổng token.

**DR-08-39** Trong chu kỳ rỗi đầu tiên sau cạnh handshake token ra, `st_done` bằng 1 đúng một
chu kỳ và `st_cache_len` đã bằng $L_{prev}+T$. Lõi có thể nhận lệnh mới ở cuối
chu kỳ này. `st_done` không được phát khi có lỗi hoặc reset.

### 8.5.2. Dừng và phục hồi

**DR-08-40** Tại mỗi cạnh lên, thứ tự ưu tiên là reset, lỗi mới của lượt đang chạy, rồi
chuyển trạng thái bình thường. Trong `DRAIN` và `ERROR`, lỗi đã chốt không bị
ghi đè. `err_clr` chỉ được lấy mẫu trong `ERROR`. Reset đồng bộ được phép hủy cả
giao dịch đang dở ở ngoài lõi, vì wrapper được reset cùng lúc.

Khi có lỗi trong lượt, lõi dừng và phục hồi theo các bước sau.

1. **DR-08-41** **Phát hiện lỗi.** Tại cạnh phát hiện, bộ điều phối chốt nguyên nhân và vị
   trí lỗi và đặt `halt`. Từ chu kỳ sau, `halt` giữ nguyên máy trạng thái của lệnh
   và cấm DMA chọn yêu cầu mới. Bộ điều phối phát `kill` một chu kỳ sau đó; tại
   **cạnh hủy**, là cạnh thứ hai sau cạnh phát hiện, máy chuyển sang `DRAIN`. Mọi
   handshake với bên ngoài xảy ra ở cạnh phát hiện vẫn được ghi nhận. Không được
   dùng `halt` hay `kill` để chặn tổ hợp chính tín hiệu handshake hoặc `valid` đã
   gây ra lỗi, vì sẽ tạo vòng lặp tổ hợp. Kết quả thành công đến quanh cạnh lỗi
   không làm lượt thành công.
2. **DR-08-42** **Hủy công việc nội bộ.** Tại cạnh hủy, `kill` vô hiệu đồng bộ công việc
   nội bộ, chỗ đã giữ và các lần ghi đang chờ trên đường tính, gồm cả FIFO drain,
   bộ gom KV, FIFO E, bộ chia, bản ghi embedding và các cờ hoàn tất. Kết quả cũ
   không được phép ghi muộn vào lượt sau. Dữ liệu và trạng thái mà DMA cần cho
   bước hoàn tất giao dịch được giữ nguyên.
3. **DR-08-43** **Vào `ERROR`.** Bộ điều phối vào `ERROR` khi DMA đã xong bước hoàn tất giao dịch và
   không còn lần ghi nội bộ nào của lượt bị hủy. Lõi không chờ đủ số token, số vòng LM
   head hay số yêu cầu của một lượt thành công. Phần mềm phải bỏ toàn bộ vùng
   logits của lượt lỗi, kể cả khi một phần đã được ghi.
4. **DR-08-44** **Sau khi xóa lỗi.** Lệnh kế được dùng lại phần KV đã có: với lượt đã bắt đầu,
   `cache_len` vẫn bằng $L_{prev}$. Cả hai nửa hệ số theo layer đã bị vô hiệu.
   Model vẫn được giữ nếu khối toàn cục đã nạp xong trước khi có lỗi. Khi
   `model_valid` bằng 0, lệnh hợp lệ kế tiếp phải nạp lại bảng mô tả model.

Từ chu kỳ sau cạnh lỗi, lõi không nhận thêm token, không khởi động khối ghi
embedding và DMA không chọn yêu cầu mới. Công việc nội bộ còn chạy tới cạnh hủy rồi
bị bỏ toàn bộ. Việc hủy đồng bộ cũng giải phóng các handshake nội bộ của công việc
bị bỏ. Các
yêu cầu bộ nhớ đã được chọn vẫn phải hoàn tất, và lõi bận tới khi xong bước hoàn
tất giao dịch.

### 8.5.3. Mã và vị trí lỗi

**DR-08-45** Tại cạnh phát hiện lỗi, bộ điều phối chốt bốn giá trị sau.

- `st_err_code` là mã trong bảng dưới.
- `st_err_layer` là layer 0…29, hoặc 31 nếu lỗi nằm ngoài các layer.
- `st_err_op` là mã của bước đang điều khiển.
- `st_err_addr` là địa chỉ đầu của yêu cầu bị lỗi đọc hoặc ghi. Với các lỗi
  khác, giá trị này bằng 0.

**DR-08-46** Trong `DRAIN`, bốn giá trị được lưu nội bộ. Khi vào `ERROR`, chúng được đưa ra
cùng `st_err` và giữ nguyên tới khi lỗi được xóa. Ngoài `ERROR`, cả bốn tín hiệu
bằng 0.

| Mã | Nguyên nhân |
|---|---|
| 0 | Không lỗi |
| 1 | Sai điều kiện lệnh, gồm thiếu model hợp lệ |
| 2 | Địa chỉ dùng trong lệnh sai căn lề hoặc tràn cuối vùng |
| 3 | Sai định dạng hoặc nội dung bảng mô tả |
| 4 | ID token vào ngoài từ vựng |
| 5 | Phản hồi đọc khác `00` |
| 6 | Phản hồi ghi khác `00` |

: Mã lỗi. Mã 7 dành riêng.

**DR-08-47** Lõi giữ lỗi đầu tiên theo thời gian. Nếu nhiều lỗi xảy ra ở cùng cạnh trong một
lượt, thứ tự ưu tiên là mã 5, 6, 3 rồi 4. Với lệnh bị từ chối, mã 1 được ưu tiên
trước mã 2.

**DR-08-48** Mã bước dùng cho `st_err_op` như sau.

| Mã | Bước | Mã | Bước |
|---|---|---|---|
| 0 | Kiểm tra lệnh | 8 | QK |
| 1 | Đọc bảng mô tả model | 9 | PV |
| 2 | Nạp khối toàn cục | 10 | O |
| 3 | Embedding | 11 | Norm trước FFN |
| 4 | Norm trước attention; Norm cuối (với layer 31) | 12 | gate |
| 5 | Q | 13 | up |
| 6 | K | 14 | down |
| 7 | V | 15 | LM head (với layer 31) |

: Mã bước.

Bước được báo xác định như sau.

- Trong `RUN`, đó là bước đang phát, hoặc bước vừa phát nếu scheduler còn chờ kết quả
  của bước đó được ghi vào đích.
- Khi chờ cả Q và KV, đó là phép cuối của bộ ba Q, K, V.
- Khi đang đưa descriptor của LM head và chờ mảng nhận, và trong `HEAD`, dùng mã
  15 với layer 31.

Vị trí này chỉ cho biết tiến độ của bộ điều phối. DMA prefetch dữ liệu, nên yêu
cầu bị lỗi có thể thuộc layer khác; khi đó phải xác định layer theo
`st_err_addr`.

## 8.6. Clock enable theo khối

**DR-08-49** Để giảm hoạt động chuyển mạch, các khối dùng tín hiệu cho phép cập nhật (clock
enable) trong miền `clk` của lõi, không tạo xung nhịp mới. Reset và hủy có ưu
tiên cao hơn việc giữ trạng thái.

- Bộ đếm chỉ đổi theo sự kiện của nó. Thanh ghi dữ liệu ở đầu vào của một đường
  tính chỉ nạp khi có dữ liệu mới. Bit valid vẫn phải được xóa khi entry được lấy
  hoặc bị hủy.
- Chỉ các cổng và bank bộ nhớ cần đọc hoặc ghi mới được bật, kể cả trong lúc chờ
  DMA. Nguồn toán hạng của khối không dùng được giữ ở giá trị trước. Bộ sinh DMA
  đã hết việc thì giữ nguyên chỉ số, còn đường nhận phản hồi vẫn hoạt động.
- Với pipeline độ trễ cố định, khi không có dữ liệu mới, đầu vào được giữ nguyên
  nhưng bit valid vẫn tiếp tục dịch để mọi entry đã phát đi hết pipeline. Không được dừng
  riêng một tầng và không được đổi giao diện của
  [phép tính cơ bản](02-so-hoc.md#234-hiện-thực-các-phép-tính-cơ-bản).
- **DR-08-50** Cả khối chỉ được nghỉ khi thỏa đủ ba điều kiện: không còn entry
  trong pipeline, không còn yêu cầu chưa được trả lời và không còn kết quả chờ
  chuyển. Tín hiệu khởi động phải đánh thức được khối ngay
  khi có việc.
- Trong mảng, việc tắt clock enable phải theo quy tắc
  [tắt hàng](04-matmul-os-g.md#423-tắt-hàng) và quy tắc của
  [thanh ghi drain](04-matmul-os-g.md#433-thanh-ghi-drain). Khi mảng chờ toán hạng,
  không được dừng cây broadcast đang truyền hoặc việc đọc thanh ghi drain còn cột
  chưa đọc.

**DR-08-51** Lõi không có lệnh tạm dừng giữa phép.
