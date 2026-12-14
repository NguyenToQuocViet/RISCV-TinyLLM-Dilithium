---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 8. Bộ điều phối

## 8.1. Phân cấp điều khiển

Bộ điều phối gồm máy trạng thái của lệnh, bộ đọc bảng mô tả và máy trạng
thái phát phép. Mỗi lệnh chạy đúng một lượt theo
[mục 7.1](07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc). Thứ tự phép nằm
trong mạch. Bảng mô tả chỉ chứa tham số và vị trí dữ liệu.

| Khối giữ trạng thái | Phạm vi điều khiển |
|---|---|
| Máy trạng thái của lệnh | Lệnh đang chạy, bảng hợp lệ, `cache_len`, nhận token, trả kết quả và lỗi |
| Bộ đọc bảng | Nhận từ hẹp của DMA, kiểm tra và lập bảng địa chỉ trên chip |
| Máy phát phép | Layer, bước trong layer, token attention, cặp gate/up, mô tả kế và điều kiện chuyển bước |
| DMA | Vị trí đọc trước, yêu cầu đang chờ, chỗ giữ và trạng thái từng đích nạp theo [phần 5](05-dma.md) |
| Matmul engine | Tile, khối token, khối key, kênh vào, đổi chế độ, giữ chỗ xả và nhãn theo [phần 4](04-matmul-os-g.md) |
| Hậu xử lý và bộ nhớ | Điều khiển từng pipeline, chọn hệ số, địa chỉ đích và xác nhận ghi cuối theo [phần 6](06-hau-xu-ly.md) |

: Chủ thể cập nhật các bộ đếm. DMA và máy phát phép dùng cùng quy tắc
duyệt W, mỗi bên giữ vị trí riêng.

## 8.2. Bảng mô tả model

### 8.2.1. Định dạng trong DDR

Phiên bản định dạng 1 dùng đúng 4.096 byte, gồm 1.024 từ unsigned 32 bit,
little-endian. Từ $i$ ở `cmd_model_addr` $+4i$. Độ dài đọc cố định,
không lấy từ dữ liệu vừa đọc. Địa chỉ bảng chỉ cần căn theo từ của
[cổng bộ nhớ](00-ranh-gioi.md#024-cổng-bộ-nhớ).

| Từ | Giá trị |
|---|---|
| 0 | `0x4D4C4C54`, bốn byte ASCII `TLLM` theo địa chỉ tăng |
| 1 | Phiên bản định dạng, bằng 1 |
| 2 | Độ dài bảng theo byte, bằng 4.096 |
| 3 | Số mục, bằng $8n_L+4=244$ |
| 4…10 | Lần lượt `N_LAYER`, `D_MODEL`, `D_FF`, `N_HEAD`, `N_KV_HEAD`, `D_HEAD`, `VOCAB` |
| 11…15 | 0 |
| 16…991 | 244 bản ghi theo địa chỉ đầu tăng dần |
| 992…1.023 | 0 |

: Định dạng gắn với [số học của lõi](02-so-hoc.md#21-phiên-bản-số-học)
và [bố trí DDR](03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr). Thay đổi không
tương thích về cách giải mã phải đổi phiên bản định dạng. Công cụ đóng gói
ghi phiên bản công cụ riêng trong hồ sơ tạo dữ liệu. Lõi chỉ so phiên bản
định dạng.

Bản ghi thứ $i=0\ldots243$ bắt đầu ở từ $16+4i$.

| Từ tương đối | Nội dung |
|---|---|
| 0 | Bit [7:0] là loại, [15:8] là layer, [31:16] bằng 0 |
| 1, 2 | Địa chỉ byte $A$ unsigned 64 bit, từ thấp trước |
| 3 | Độ dài $S$ theo byte, kể cả đệm đến bội số 4 KiB |

: Bốn từ của một mục. Với loại 0…7, layer là $\ell=0\ldots n_L-1$.
Loại 8…11 dùng layer `0xFF`.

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

: Kích thước đối chiếu theo mục 3.1.3 đến 3.1.5. Thứ tự tra độc lập
với thứ tự đặt trong DDR và thứ tự thực thi.

Ví dụ, W của K tại layer 2 ở `0x0100_0000` có bốn từ
`0x0000_0201`, `0x0100_0000`, `0x0000_0000`, `0x0001_B000`.
Bộ đọc ghi địa chỉ vào ô 17.

### 8.2.2. Kiểm tra và giữ bảng

Bộ đọc nhận một từ 32 bit mỗi chu kỳ có dữ liệu từ
[bộ xả DMA](05-dma.md#562-bộ-xả). Chỉ tăng chỉ số từ khi nhận, không
đặt lại tại ranh giới yêu cầu. Tại cạnh nhận lệnh hợp lệ yêu cầu nạp lại, xóa cờ `model_valid`, cờ sai
và 244 bit đánh dấu mục đã gặp. Thực hiện các kiểm tra sau ngay khi đủ từ.

1. Đối chiếu phần đầu với mục 8.2.1 và cả bảy giá trị ở
   [mục 1.3.2](01-tong-quan.md#132-tham-số-model). Kiểm mọi bit dành
   riêng và từ đệm của bảng bằng 0.
2. Kiểm loại và layer trước khi lập $u$. Loại ngoài bảng, layer sai hoặc
   bit đã gặp của $u$ bằng 1 đều là lỗi. Mỗi mục đúng đặt bit của nó.
3. Kiểm $S$ đúng theo loại, $A$ chia hết cho 4.096 và $A+S$ không vượt
   giới hạn địa chỉ. Tính cả bit nhớ, kiểm bit cao trước khi thu hẹp.
   Với địa chỉ bảng và vùng ghi, áp dụng cùng phép kiểm cuối vùng ở mục 8.3.1.
4. Khoảng $[A,A+S)$ phải nằm ngoài bảng mô tả. Từ bản ghi thứ hai, $A$
   phải lớn hơn hoặc bằng cuối khoảng trước. Không yêu cầu hai mục liền
   nhau. Không dò chồng lấp vùng ghi logits trong RTL, phần mềm cấp phát
   theo [mục 3.1.6](03-du-lieu-bo-nho.md#316-vùng-ghi-logits).
5. Sau từ 1.023 và các kết quả kiểm tra cuối, chỉ báo bảng hợp lệ nếu đủ
   mọi mục và không có lỗi. Khi gặp sai lệch định dạng, giữ cờ sai tới
   cuối bảng. Chỉ báo lỗi định dạng sau khi kiểm hết bảng. Không dùng
   độ dài, số mục hay địa chỉ lỗi để phát yêu cầu.

Sau khi bảng qua kiểm tra, DMA nạp khối toàn cục theo
[mục 5.7](05-dma.md#57-bảng-mô-tả-và-khối-hệ-số-toàn-cục). Chỉ đặt
`model_valid` sau khi mọi từ hữu ích đã vào đích và DMA đã bỏ hết đệm
không lỗi. Lỗi đọc ở một trong hai bước làm mất hiệu lực cả model.
Không khôi phục bảng cũ. Công cụ đóng gói chịu trách nhiệm kiểm nội dung
tensor, hệ số và LUT theo [mục 3.1.7](03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói).

**Lưu trên chip.** Giữ bảy tham số đã kiểm và số trang $A/4096$ của
từng mục. Với `MEM_AW` = 31, bảng layer có $240\times19$ bit, dùng một
BRAM18 dạng $512\times36$. Bốn địa chỉ toàn cục dùng bốn thanh ghi 19 bit.
Chỉ cập nhật 244 bit đánh dấu trong khi nạp. Không giữ bản sao độ dài hoặc
toàn bộ 4 KiB. Với độ rộng địa chỉ khác, giữ đủ bit trang hữu ích tới
bit 63 của định dạng và mở rộng 0 nếu cần.

- Khi chạy, DMA đọc bảng layer theo $u$, ghép lại 12 bit 0 ở thấp.
  Một cổng đọc đồng bộ, trả sau một chu kỳ. Nếu cùng cần tra, ưu tiên
  khối hệ số layer rồi W. Bên chưa được chọn giữ yêu cầu.
- Giữ địa chỉ gốc của ma trận đang đọc, giữ cả hai gốc gate/up trong
  đoạn xen kẽ. Tra trước gốc tiếp theo khi đã có gốc hiện tại. Đổi gốc
  khi đã nhận yêu cầu cuối của mục hiện tại, riêng gate/up đổi theo
  cặp ở mục 7.1.1. Không tra bảng trên từng từ W.
- Từ lúc model hợp lệ đến khi nạp lại, dữ liệu model trong DDR phải
  giữ nguyên, kể cả giữa các lệnh. Sau khi đổi dữ liệu phải nạp lại
  bảng với $L_{prev}=0$.

## 8.3. Máy trạng thái của lệnh

### 8.3.1. Nhận lệnh

Tại cạnh bắt tay, kiểm các trường trực tiếp trên cổng. Chỉ lưu các
trường đang dùng. Cộng $L_{prev}+T$ bằng 11 bit trước khi so với
$L_{max}$. Kiểm lần lượt theo thứ tự ưu tiên lỗi sau.

1. Bốn điều kiện ở [mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh), dùng
   `cache_len` và `model_valid` **trước** cạnh nhận.
2. Nếu `cmd_load_desc` bằng 1, kiểm vùng bảng dài 4.096 byte.
3. Nếu `cmd_logits_en` bằng 1, kiểm vùng ghi dài 49.152 byte.

Địa chỉ đầu mỗi vùng được kiểm phải căn theo `MEM_DW/8`. Với vùng dài
$S$ byte, địa chỉ đầu không lớn hơn $2^{\texttt{MEM\_AW}}-S$.
Không kiểm địa chỉ bị bỏ qua. Lệnh sai vào trạng thái lỗi ngay, không
khởi động DMA, không đổi model, cờ giữ layer 0 hay KV. Lệnh đúng chốt
$L_{prev},T,z$, đặt `cache_len` theo mục 0.2.2 và bắt đầu một lượt DMA.

### 8.3.2. Chuyển trạng thái

![Máy trạng thái của lệnh. Hình bỏ qua các chu kỳ giữ trạng thái và đường reset về IDLE. Đường lỗi trong lượt áp dụng cho DESC, GLOBAL, EMB, RUN và HEAD.](figures/build/dieu_phoi_lenh.svg)

| Trạng thái | Hành động và chuyển khi không lỗi |
|---|---|
| `IDLE` | Nhận một lệnh. Nếu cần nạp bảng, sang `DESC`, nếu dùng model đang giữ, sang `EMB` |
| `DESC` | Đọc và kiểm bảng. Khi bảng đúng, cho DMA dùng địa chỉ khối toàn cục và sang `GLOBAL` |
| `GLOBAL` | Khi `model_valid` được đặt, sang `EMB` |
| `EMB` | Chạy khối ghi embedding, cấp ID cho DMA. Khi [embedding xong](06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương), sang `RUN` với $\ell=0$ |
| `RUN` | Chạy máy phát phép ở mục 8.4. Khi mảng nhận mô tả LM head, sang `HEAD` |
| `HEAD` | Giữ riêng hai cờ argmax xong và DMA xong. Khi đủ cả hai, sang `OUT` |
| `OUT` | Giữ token ra. Tại cạnh nhận token, cập nhật độ dài cache, phát xung xong và về `IDLE` |
| `DRAIN` | Hủy công việc nội bộ, hoàn tất giao dịch đã đưa ra theo mục 8.5.2. Khi hết, sang `ERROR` |
| `ERROR` | Giữ lỗi cho tới cạnh `err_clr = 1` rồi về `IDLE` |

: Máy trạng thái của lệnh. `IDLE`, `ERROR` ứng với rỗi và lỗi ở
[mục 0.2.5](00-ranh-gioi.md#025-cổng-trạng-thái). Các trạng thái còn lại
đều bận. Không có chuyển ngầm khi phải chờ.

Sau reset, máy về `IDLE`, `model_valid`, `st_done` và mọi cờ công việc
bằng 0. Khởi tạo lại bộ đếm nhận ID và thanh ghi chờ khi bắt đầu lượt.
Cờ xong của DMA được xóa khi bắt đầu lượt và ghi nhận cả khi DMA xong
trước `HEAD`. Cờ argmax xóa trước khi phát LM head. Nếu điều kiện cuối
đến cùng cạnh với một cờ khác, dùng cả hai ngay tại cạnh đó. DMA chạy
độc lập trong `EMB`, `RUN` và `HEAD`. Mỗi bước chỉ khởi động một lần.

### 8.3.3. Nhận token

Chỉ bật `tok_in_ready` trong `EMB`, khi số token đã nhận nhỏ hơn $T$
và còn chỗ chuyển ID cho DMA. Dùng một thanh ghi chờ gồm bit hợp lệ,
ID 16 bit và $t$ 9 bit. Cho phép thay mục trong cùng cạnh DMA lấy mục
cũ. Bộ đếm số đã nhận rộng 10 bit, giá trị trước khi tăng là $t$.

Mỗi lần bắt tay, so ID với $n_V$. Nếu sai, không đưa ID đó vào DMA.
Nếu đúng, tăng bộ đếm và giữ $(t,\mathrm{ID})$ tới khi DMA nhận.
DMA chỉ lấy khi có thể dành ngăn $t\bmod2$ cho cả bản ghi. Khi tách
yêu cầu tại 4 KiB, DMA giữ ngăn tới hết cả hai đoạn. Khối ghi embedding
đọc theo thứ tự $t$, không đợi nhận đủ $T$ ID. Nếu lỗi, phần vỏ bỏ
mọi token chưa nhận của lượt.

## 8.4. Máy phát phép

### 8.4.1. Mô tả công việc

Bộ điều phối giữ một mô tả kế. Nguồn đặt `valid` khi mô tả sẵn sàng
và đủ điều kiện phát, giữ các trường tới khi bắt tay. Khi nhận, khối
đích chép cấu hình dùng cho toàn phép. Mỗi sự kiện xong của khối là
một xung một chu kỳ. Bên nhận luôn lấy được và giữ cờ nếu cần. Bộ phát
có thể chuẩn bị ngay mô tả sau, không ghi đè cấu hình đang chạy. Không có hàng đợi vi lệnh.

| Khối nhận | Cấu hình khi bắt đầu |
|---|---|
| DMA | Trường lệnh đã kiểm, tham số và đường tra địa chỉ ở mục 8.2.2. Nếu nạp lại, chỉ dùng tham số mới sau khi kiểm bảng |
| Ghi embedding | $T$, nguồn bản ghi và đích residual. Hệ số đi cùng từng bản ghi |
| RMSNorm | Loại trước attention, trước FFN hoặc cuối, layer nếu có, token đầu và số token. Vùng và offset hệ số theo [mục 6.12](06-hau-xu-ly.md#612-rmsnorm) |
| Matmul engine | Loại phép, layer, chế độ, `row_en`, dãy token, $K$, tile hoặc vòng đầu và số lượng, $L$ với attention, hai nguồn theo [mục 4.10](04-matmul-os-g.md#410-mặt-tiếp-giáp-với-các-khối-khác) |
| Hậu xử lý | $L_{prev}$, $T$, bật ghi logits giữ cả lượt. Lệnh chép hệ số đầu layer mang $\ell$. Với mỗi mục xả dùng nhãn của chính mục đó theo [mục 4.7.3](04-matmul-os-g.md#473-nội-dung-một-mục-xả) |

: Trường có nghĩa ở mỗi lần nhận. Mã hóa đường dây thuộc
[phần 9](09-giao-dien-noi-bo.md). Không dùng bước hiện tại của bộ phát
để định tuyến kết quả của phép trước.

Dùng tham số đang giữ để lập cận vòng lặp. Đặt $C$ là số token của
phép, $t_0$ là token đầu. Với $U$ dùng $(0,T)$, với token đơn dùng
$(t,1)$. Với Linear tách và LM head, hàng $r$ của mỗi nhóm truy cập $t_0+r$
khi $r<C$. Với QK và PV, cả 9 hàng đều xử lý cùng $t_0$.
Giá trị $t_0$ đi theo nhãn tới tận lần ghi đích.

| Phép | Nguồn trái, nguồn trên | $K$ | Phạm vi đầu ra của một mô tả |
|---|---|---|---|
| Q | A12, W của Q | $d$ | $n_h$ tile |
| K, V | A12, W tương ứng | $d$ | $n_{kv}$ tile mỗi phép |
| QK | Q của $t$, K của layer | $d_h$ | $\lceil L/d_h\rceil$ khối key của một token |
| PV | FIFO E, V của layer | $L$ | Một tile của một token |
| O | Context, W của O | $n_h d_h$ | $d/d_h$ tile |
| gate, up | A12, W tương ứng | $d$ | Chỉ tile hoặc vòng $a$ của một nhánh |
| down | Product, W của down | $d_{ff}$ | $d/d_h$ tile |
| LM head | A12 cuối, W dùng chung | $d$ | $n_V/d_h$ tile |

: Các phép bắt đầu từ tile 0 trừ gate/up. Với Linear tách và LM head,
chia số tile toàn ma trận cho $G$ để lấy số vòng. Chọn hàng theo
[mục 4.2.2](04-matmul-os-g.md#422-hai-chế-độ). Địa chỉ activation, KV,
hệ số do từng khối lập từ các chỉ số theo [mục 3.3](03-du-lieu-bo-nho.md#33-sinh-địa-chỉ).

### 8.4.2. Bước và bộ đếm

Các bước tuần tự dưới đây là trạng thái logic trong `RUN`. Ở bước
phát cho mảng, chuyển sau bắt tay mô tả. Mảng chỉ mở nhận mô tả kế
sau chu kỳ kết thúc của phép trước. Ở bước có điều kiện ghi, chuẩn bị
sẵn mô tả nhưng chưa đặt `valid` tới khi đủ điều kiện.

| Bước | Chuyển tiếp |
|---|---|
| Norm trước attention | Khi đủ điều kiện ở mục 7.1.2, phát RMSNorm một lần. Khi xong, khởi động chép hệ số và phát phép thứ nhất của bộ ba |
| Bộ ba | Duyệt ba mô tả theo đúng nhánh ở mục 7.1.1. Sau mô tả cuối đặt $t$ bằng token đầu của $J$, chờ cả Q và KV |
| QK | Phát cho $t$, chuyển sang PV cùng $t$ |
| PV | Nếu $t<z$, tăng $t$ và $L$ rồi quay lại QK. Nếu $t=z$, chuyển sang chờ context cuối |
| O | Phát khi context cuối đã ghi. Chờ residual sau attention và tổng bình phương, chuyển sang Norm trước FFN |
| Norm trước FFN | Chạy RMSNorm một lần cho $J$. Khi xong đặt $a=0$, chuyển sang gate |
| gate | Phát nhánh gate của $a$, chuyển sang up |
| up | Sau khi phát, nếu còn cặp thì tăng $a$ và quay lại gate. Khi hết cặp, chờ tích cuối |
| down | Phát khi tích cuối đã ghi. Chờ residual sau FFN và tổng bình phương. Nếu $\ell+1<n_L$, tăng $\ell$ và quay lại Norm trước attention, nếu hết thì sang Norm cuối |
| Norm cuối | Chạy RMSNorm một lần cho $z$. Khi xong phát LM head, chuyển điều khiển về máy trạng thái của lệnh |

: Khi bước đầu layer có hai đích nhận, theo dõi riêng hai lần bắt tay.
Có thể phát cùng chu kỳ. Chỉ chuyển sang phép thứ hai khi cả hai đã nhận.
Đường xả chờ chép xong, không chặn tính tile đầu.

- $\ell$ rộng 5 bit, $t$ và $z$ rộng 9 bit. Khởi tạo $L=L_{prev}+t+1$
  ở 10 bit, không tăng sau token cuối. Khi $J$ chỉ có $z$, bắt đầu thẳng
  ở $L=L_{prev}+T$.
- $a$ rộng 5 bit. Số cặp là $d_{ff}/d_h$ nếu chung,
  $d_{ff}/(Gd_h)$ nếu tách. Đặt chỉ số đầu đúng bằng $a$ ở cả hai
  nhánh. Không đặt lại chỉ số tile khi đổi nhánh.
- Số khối token $\lceil T/9\rceil$ rộng 6 bit, số khối key rộng
  4 bit, $K$ rộng 11 bit. Số tile dùng 10 bit, số vòng cần chứa cả
  256 nên dùng 9 bit. Đếm chỉ số vòng LM head từ 0 đến 255.
- Không tăng chỉ số phát khi mô tả đang bị chặn. Không tăng chỉ số toán hạng
  khi chèn chu kỳ trống. Nhãn xả đi theo công việc đã
  nhận, không theo bộ đếm đã chuyển sang phép mới.

### 8.4.3. Xác nhận kết quả

Dùng cờ giữ cho sự kiện có thể đến trước bước chờ. Xóa cờ Q và KV
khi bắt đầu bộ ba, cờ context khi bắt đầu QK đầu tiên của layer,
cờ tích khi bắt đầu gate đầu tiên, hai cờ residual khi bắt đầu O
và khi bắt đầu down.
Cờ đã đặt giữ tới khi bên chờ dùng. Với các sự kiện đồng thời, tính
điều kiện chuyển từ cả cờ đã giữ lẫn sự kiện mới. Không cần bảng theo
dõi từng tile.

| Sự kiện | Khối phát và cạnh xác nhận |
|---|---|
| Q đủ | Đường ghi activation ghi chiều thứ hai của cặp cuối, tile hoặc vòng cuối và khối token cuối của Q |
| KV đủ | Đã nhận mục cuối của cả K và V vào bộ gom, sau đó tất cả lần ghi KV đã xong. Mức trống ban đầu của bộ gom không đặt cờ này |
| Context đủ | Đã ghi cột 63 của PV tại $(\ell,z)$ |
| Tích đủ | Đã ghi cột 63 của up ở cặp cuối, khối token cuối nếu chung |
| Residual đủ | Cả lần ghi cuối của O hoặc down và lần cập nhật tổng bình phương cuối của phép đó đã xong. Giữ hai xác nhận độc lập |
| Trả nửa hệ số | Tầng đọc hệ số đọc xong mục cuối của down trong layer. DMA nhận sự kiện kèm $\ell$, độc lập với cờ residual |
| Argmax xong | Đã cập nhật kết quả với ứng viên cuối và đã ghi đủ ngăn logits cuối nếu bật ghi |

: Dùng layer, phép, chỉ số cuối và cột trong nhãn để nhận biết mục cuối.
Với truy cập nhiều chu kỳ, đợi hết mọi làn hợp lệ. Tín hiệu xong của
embedding và RMSNorm đã bao gồm ghi đích.

## 8.5. Hoàn tất và báo lỗi

### 8.5.1. Trả token

Chỉ `OUT` được đặt `tok_out_valid`. Dùng trực tiếp ID đang giữ ở
[argmax](06-hau-xu-ly.md#6151-chọn-token). Không đợi `tok_out_ready`
để đặt `valid`. Khi bên nhận chưa sẵn sàng, giữ ID, trạng thái bận
và `cache_len`. Điều kiện DMA xong theo [mục 5.10](05-dma.md#510-reset-bắt-đầu-và-kết-thúc-lượt)
không phụ thuộc cổng token.

Sau cạnh bắt tay token ra, `st_done` bằng 1 trong đúng chu kỳ rỗi đầu
tiên, `st_cache_len` đã bằng $L_{prev}+T$. Có thể nhận lệnh mới ở
cuối chu kỳ này. Không phát `st_done` khi lỗi hoặc reset.

### 8.5.2. Dừng và phục hồi

Thứ tự ưu tiên tại cạnh lên là reset, lỗi mới của lượt đang chạy,
rồi chuyển bình thường. Trong `DRAIN` và `ERROR` không ghi đè lỗi.
Chỉ lấy mẫu `err_clr` trong `ERROR`. Reset đồng bộ theo
[mục 0.2.6](00-ranh-gioi.md#026-xung-nhịp-và-reset) được phép hủy cả
giao dịch ngoài lõi vì phần vỏ cùng reset.

1. Lệnh sai xử lý ở mục 8.3.1. Với lỗi trong lượt, chốt nguyên nhân
   và vị trí ở cạnh phát hiện, chuyển sang `DRAIN`. Ghi nhận mọi bắt
   tay ngoài lõi tại cạnh đó. Không công nhận kết quả thành công trùng cạnh.
2. Từ chu kỳ sau, ngừng nhận token và ngừng phát công việc mới. Hủy
   đồng bộ các mô tả, bit hợp lệ, chỗ giữ và lần ghi đang chờ bên trong
   đường tính, kể cả FIFO xả, bộ gom KV, FIFO E, bộ chia, bản ghi embedding
   và cờ hoàn tất. Không cho kết quả cũ ghi muộn vào lượt sau. Giữ nguyên
   mọi dữ liệu và trạng thái DMA còn cần theo [mục 5.9](05-dma.md#59-lỗi-phản-hồi).
3. Khi DMA đã kết thúc thu hồi và không còn ghi nội bộ của lượt bị hủy,
   vào `ERROR`. Không chờ đủ số token, đủ số vòng LM head hoặc đủ số
   yêu cầu của một lượt thành công. Phần mềm bỏ toàn bộ vùng kết quả
   logits của lượt lỗi, kể cả khi một phần đã ghi.
4. Sau xóa lỗi, dùng lại tiền tố theo [mục 0.2.2](00-ranh-gioi.md#022-cổng-lệnh).
   Với lượt đã bắt đầu, `cache_len` vẫn bằng $L_{prev}$. Xóa cờ giữ
   layer 0 và hiệu lực hệ số theo layer. Giữ model nếu đã nạp xong
   cả khối toàn cục trước lỗi. Khi `model_valid` bằng 0, lệnh hợp lệ
   kế phải nạp lại bảng.

Hủy đồng bộ là ngoại lệ cho bắt tay **nội bộ** của công việc bị bỏ.
Không rút yêu cầu đang đưa ra cổng bộ nhớ. Khi chưa nhận đủ phản hồi,
lõi vẫn bận, không đặt thời hạn chờ.

### 8.5.3. Mã và vị trí lỗi

| Tín hiệu ra | Bit | Giá trị trong `ERROR` |
|---|---|---|
| `st_err_code` | 3 | Mã trong bảng dưới |
| `st_err_layer` | 5 | Layer 0…29, hoặc 31 nếu ngoài layer |
| `st_err_op` | 4 | Bước đang điều khiển ở cạnh phát hiện |
| `st_err_addr` | `MEM_AW` | Địa chỉ đầu yêu cầu bị lỗi đọc hoặc ghi, các lỗi khác bằng 0 |

: Tín hiệu unsigned. Ngoài `ERROR` cả bốn bằng 0. Trong `DRAIN` lưu
nội bộ để công bố cùng `st_err`.

| Mã | Nguyên nhân |
|---|---|
| 0 | Không lỗi |
| 1 | Sai điều kiện lệnh, gồm thiếu model hợp lệ |
| 2 | Địa chỉ dùng trong lệnh sai căn lề hoặc tràn cuối vùng |
| 3 | Sai định dạng hoặc nội dung bảng mô tả theo mục 8.2.2 |
| 4 | ID token vào ngoài từ vựng |
| 5 | Phản hồi đọc khác `00` |
| 6 | Phản hồi ghi khác `00` |

: Mã 7 dành riêng. Giữ lỗi đầu theo thời gian. Nếu nhiều lỗi cùng cạnh
trong một lượt, ưu tiên 5, 6, 3 rồi 4. Lệnh bị từ chối ưu tiên 1 trước 2.

Mã bước 0…15 lần lượt là kiểm lệnh, đọc bảng, nạp toàn cục, embedding,
Norm trước attention, Q, K, V, QK, PV, O, Norm trước FFN, gate, up, down
và LM head. Norm cuối dùng mã 4 với layer 31. Trong `RUN` lấy bước
đang phát hoặc bước vừa phát nếu còn chờ ghi đích của nó. Khi chờ cả
Q và KV lấy phép cuối của bộ ba. Khi đang đưa mô tả LM head và chờ
mảng nhận, dùng mã 15 với layer 31. `HEAD` dùng mã 15, layer 31.
Vị trí này chỉ tiến độ bộ điều phối. Yêu cầu lỗi do DMA đọc trước
có thể thuộc layer khác, xác định theo `st_err_addr`.

## 8.6. Cho phép hoạt động theo khối

Dùng tín hiệu cho phép cập nhật (clock enable) trong miền `clk` của lõi.
Reset và hủy có ưu tiên cao hơn giữ trạng thái. Không tạo xung nhịp mới.

- Bộ đếm chỉ đổi theo sự kiện của nó. Thanh ghi dữ liệu chỉ nạp khi có
  dữ liệu mới. Bit hợp lệ vẫn phải xóa khi mục được lấy hoặc bị hủy.
- Chỉ bật cổng và bank bộ nhớ cần đọc hoặc ghi, kể cả khi chờ DMA.
  Giữ nguồn toán hạng của khối không dùng ở giá trị trước. Các bộ sinh
  DMA đã hết việc giữ chỉ số, đường nhận phản hồi vẫn hoạt động.
- Với pipeline độ trễ cố định, giữ đầu vào khi không phát dữ liệu,
  vẫn dịch bit hợp lệ và cho mọi mục đã phát đi hết. Không dừng riêng
  một tầng, không đổi giao diện [phép tính nền](02-so-hoc.md#234-hiện-thực-các-phép-tính-nền).
  Chỉ cho cả khối nghỉ khi không còn mục trên đường, yêu cầu chưa
  trả hay kết quả chờ chuyển. Tín hiệu khởi động phải đánh thức được
  khối ngay khi có việc.
- Giữ quy tắc [tắt hàng OS-G](04-matmul-os-g.md#423-tắt-hàng) và
  [chèn chu kỳ trống](04-matmul-os-g.md#444-cách-dừng). Không dùng
  trạng thái chờ toán hạng để dừng cây phát hoặc chuỗi xả.

Gỡ lỗi theo [điểm quan sát](06-hau-xu-ly.md#68-điểm-quan-sát) trong
mô phỏng và bộ đếm của [phần 10](10-quan-sat.md). Không có lệnh tạm
dừng giữa phép hay cổng chép tensor trung gian.
