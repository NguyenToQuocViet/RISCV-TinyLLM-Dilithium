---
trang_thai: nháp
ngay_chot:
---

# Phần 4. Matmul engine OS-G

## 4.0. Ý chính

Phần này xác định matmul engine OS-G: kích thước mảng, PE, cách cấp và xả dữ
liệu, cách đưa từng phép nhân ma trận lên mảng và số chu kỳ của từng phép.

- Mảng gồm $9 \times 64$ PE, mỗi PE là một DSP48E2. 9 hàng được chia thành 3
  nhóm, mỗi nhóm 3 hàng liền nhau.
- Mỗi PE cộng dồn kết quả của chính nó tại chỗ cho tới khi xong
  (output-stationary). Mỗi PE còn có một thanh ghi đệm: khi tile xong, tổng được
  chép sang thanh ghi này để xả, còn PE bắt đầu tính tile kế ngay.
- Hai chế độ:
  - **Chế độ chung:** một luồng trọng số đi qua cả 3 nhóm, và 9 hàng là 9 token.
    Dùng cho Linear khi prefill có $T \ge 4$.
  - **Chế độ tách:** mỗi nhóm nhận một luồng trọng số riêng. Dùng cho Linear khi
    $T \le 3$, cho LM head, và cho QK, PV ở cả prefill lẫn decode. Ở QK và PV,
    nhóm $g$ làm KV head $g$, và 9 hàng là 9 head câu hỏi của một token.
- Toán hạng activation của một hàng được phát chung, tức đưa tới cả 64 cột của
  hàng trong cùng một chu kỳ. Toán hạng trọng số của một cột được phát chung tới
  3 hàng của nhóm. Nhóm $g$ nhận toán hạng muộn hơn nhóm 0 đúng $g$ chu kỳ.
- Mảng xả theo cột. Thanh ghi đệm của mỗi hàng nối thành chuỗi và đẩy kết quả về
  cột 0, mỗi chu kỳ một cột; đầu ra của chuỗi là làn xả của hàng đó. Mỗi chu kỳ,
  9 làn đưa ra 9 kết quả ở cùng một cột, nên một tile xả hết trong 64 chu kỳ. Vì
  vậy hai lần chép vào thanh ghi đệm phải cách nhau ít nhất 64 chu kỳ.
- Linear khi prefill chạy tile đầu ra ở vòng lặp ngoài, khối 9 token ở vòng lặp
  trong. Nhờ vậy mỗi tile W chỉ đọc từ DDR một lần cho mỗi layer.
- Ước tính ở 300 MHz: prefill 512 token khoảng 345 ms; decode do DDR giới hạn,
  7,8–10,1 ms mỗi token.

## 4.1. Kích thước và tham số

### 4.1.1. Giá trị

Mảng nhân–cộng gồm $M \times N$ PE, mỗi PE là một khối DSP48E2. $M$ hàng được
chia thành $G$ nhóm, mỗi nhóm $R$ hàng liền nhau.

| Ký hiệu | Giá trị | Ràng buộc |
|---|---|---|
| $N$ | 64 | $N = d_h$ |
| $G$ | 3 | $G = n_{kv}$ |
| $R$ | 3 | $R = n_h / n_{kv}$ |
| $M$ | 9 | $M = G \cdot R$ |

: Kích thước mảng. Tên và ý nghĩa của các tham số ở
[mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp); $d_h$, $n_h$, $n_{kv}$
là tham số model ở [mục 1.3.2](01-tong-quan.md#132-tham-số-model).

Mảng dùng $M \cdot N$ = 576 DSP48E2.

### 4.1.2. Lý do chọn $N = 64$

$N$ bằng số chiều của một head, $d_h = 64$. Khi đó:

- Một tile 64 đầu ra của Q hoặc K là trọn một head. Hai chiều $j$ và $j + 32$
  mà RoPE ghép cặp nằm trong cùng một tile.
- Q và K có scale theo head (numerical contract), nên scale không đổi trong một
  tile.
- Mỗi lần PV cho trọn 64 chiều đầu ra của một head.
- Mọi số đầu ra của Linear và LM head đều chia hết cho 64: 576, 192, 1.536 và
  49.152.

Với cùng số DSP, $N$ nhỏ hơn thì $M$ lớn hơn. Khi đó bộ cấp cạnh trái phải cấp
nhiều giá trị hơn mỗi chu kỳ, mỗi hàng một giá trị. Ngược lại, với $N = 128$, K và V chỉ có 192 đầu ra nhưng chiếm 2 tile 128
cột, nên một phần tư số cột ngồi không.

### 4.1.3. Lý do chọn $R = 3$ và $G = 3$

**$R = n_h / n_{kv} = 3$.** Mỗi KV head được 3 head câu hỏi dùng chung. Khi
decode chỉ có một token, nên trong QK và PV, mỗi khối K hoặc V chỉ được nhân với
3 vector Q. Vì vậy mỗi nhóm có 3 hàng: 3 hàng nhận chung một luồng K hoặc V, mỗi
hàng tính cho một head câu hỏi. Nếu nhóm có hàng thứ tư, hàng đó sẽ không bao
giờ có việc khi decode attention.

**$G = n_{kv} = 3$.** Khi decode attention, nhóm $g$ làm trọn QK và PV của KV
head $g$, nên 3 nhóm làm 3 KV head cùng lúc.

- Mỗi nhóm cộng qua mọi key của KV head của mình, nên tổng PV nằm trọn trong
  nhóm đó. Lõi không cần mạch cộng tổng con giữa các nhóm.
- Với $G < n_{kv}$, một nhóm phải làm thêm một vòng cho KV head còn lại. Với
  $G > n_{kv}$, key của một head phải chia cho nhiều nhóm, và lúc xả phải cộng
  các tổng con.
- Số tile 64 đầu ra của mọi Linear và LM head chia hết cho 3: 9 (Q, O, down),
  3 (K, V), 24 (gate, up), 768 (LM head). Ở chế độ tách, mỗi vòng cả 3 nhóm đều
  có tile để tính.

Ràng buộc $G = n_{kv}$ chỉ đúng cho model mà lõi nhận. Lõi hiện tại chỉ nhận
SmolLM2-135M ([mục 1.3.2](01-tong-quan.md#132-tham-số-model)), nên lõi không có
mạch cộng tổng con PV giữa các nhóm. Sau này nếu có scale lên model lớn hơn, kích thước mảng có thể được điều chỉnh, sử dụng parameter.

### 4.1.4. Hệ quả

**Decode.** Khi decode, mỗi nhóm nhận 64 byte trọng số mỗi chu kỳ, nên mảng
nhận tối đa $G \cdot 64$ = 192 byte mỗi chu kỳ. Bộ cấp cạnh trên vì vậy phải cấp
được $G \cdot N \cdot 8$ = 1.536 bit mỗi chu kỳ. Trong khi đó DDR chỉ cấp:

- 44,7–57,7 byte mỗi chu kỳ ở 300 MHz (S2, S3 ở
  [mục 0.3](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt));
- tối đa 64 byte mỗi chu kỳ ở 250 MHz, vì cổng bộ nhớ 512 bit giới hạn ở
  16,0 GB/s.

Như vậy mảng nhận trọng số nhanh hơn DDR cấp ít nhất 3 lần, ở mọi xung nhịp trong
khoảng S3, nên decode chỉ bị DDR giới hạn (mục 4.9).

**Prefill** (ước tính, 300 MHz). Mỗi tile mất $K$ chu kỳ, với $K$ là số tích được
cộng dồn vào mỗi kết quả. Số dưới đây chưa tính độ trễ nạp và xả mảng, các điểm
chắn, và độ trễ của khối phi tuyến. Số chu kỳ của các Linear trong decoder là:

$$
n_L \left\lceil \frac{T}{M} \right\rceil \sum_{\text{Linear}} \frac{n_{out}}{64}\, K
= 30 \left\lceil \frac{T}{9} \right\rceil \cdot 55.296
$$

Trong đó $n_{out}$ là số đầu ra của Linear, và
$55.296 = (9 + 3 + 3 + 9 + 24 + 24) \cdot 576 + 9 \cdot 1.536$.

Với $T = 384$, các Linear mất 237,8 ms; với $T = 512$ là 315,2 ms. Tổng thời
gian prefill, gồm cả QK, PV và LM head, ở mục 4.9.

## 4.2. Cấu trúc mảng

### 4.2.1. Hàng, cột và nhóm

- Hàng được đánh số $m = 0 \ldots M - 1$. Hàng $m$ thuộc nhóm $g = \lfloor m / R
  \rfloor$ và là hàng $r = m - gR$ trong nhóm. Ví dụ hàng 4 là hàng 1 của nhóm 1.
- Cột được đánh số $n = 0 \ldots N - 1$.
- Mỗi hàng nhận toán hạng activation riêng từ bộ cấp cạnh trái. Toán hạng này
  được phát chung tới mọi cột của hàng (mục 4.4.1).
- Ở đầu mỗi nhóm, mỗi cột nhận một toán hạng trọng số. Toán hạng này được phát
  chung tới 3 hàng của nhóm (mục 4.4.2).
- Ở đầu mỗi nhóm $g \ge 1$ có một **bộ chọn nhóm**, chọn nguồn trọng số của
  nhóm theo chế độ (mục 4.2.2). Nhóm 0 luôn nhận luồng 0.

![Sơ đồ khối của matmul engine. Bộ cấp cạnh trái phát activation tới 9 hàng qua cây phát chung; bộ cấp cạnh trên đưa 1 hoặc 3 luồng trọng số tới bộ chọn nhóm ở đầu mỗi nhóm. Kết quả ra 9 làn ở cột 0, qua nắn lệch và FIFO xả tới khối hậu xử lý. Nét đứt là điều khiển.](figures/build/mm_engine.svg)

### 4.2.2. Hai chế độ

| Chế độ | Bộ chọn nhóm | Toán hạng trọng số |
|---|---|---|
| Chung | Lấy từ nhóm trên | Một luồng cho cả mảng, từ nhóm 0 |
| Tách | Lấy luồng riêng | Mỗi nhóm một luồng riêng |

: Hai chế độ của mảng.

- Chế độ được đặt cho từng phép và giữ nguyên trong suốt phép đó.
- Ba bộ chọn nhóm luôn ở cùng một chế độ.

Bảng dưới dùng các tên sau:

- **Tile đầu ra** thứ $j$ của một Linear là 64 phần tử đầu ra liền nhau
  $o = 64j \ldots 64j + 63$. Phần tử đầu ra $o$ được tính từ hàng $o$ của W.
- **Khối token** thứ $i$ là 9 token $9i \ldots 9i + 8$ của lượt.
- Trong QK, **khối key** thứ $b$ là 64 key $64b \ldots 64b + 63$.
- Head câu hỏi $h$ dùng KV head $\lfloor h / 3 \rfloor$.
- Ở chế độ tách, một **vòng** là khoảng $K$ chu kỳ trong đó 3 nhóm tính 3 tile
  khác nhau.

Cột "Hàng $m$ tính cho" và "Cột $n$ tính cho" cho biết PE ở hàng $m$, cột $n$
giữ kết quả của token, head, key hay đầu ra nào.

| Phép | Chế độ | Hàng $m$ tính cho | Cột $n$ tính cho | Hàng dùng |
|---|---|---|---|---|
| Linear, $T \ge 4$ | Chung | Token $9i + m$ của khối token $i$ | Phần tử đầu ra $64j + n$ | Cả 9 hàng |
| Linear, $T \le 3$ | Tách | Hàng $r$ của nhóm $g$: token thứ $r$ của lượt | Phần tử đầu ra $64 j_g + n$; $j_g$ là tile của nhóm $g$ | Hàng $r < T$ của mỗi nhóm |
| LM head | Tách | Hàng $r = 0$ của nhóm $g$: token cuối của lượt | Phần tử đầu ra $64 j_g + n$ | Hàng $r = 0$ của mỗi nhóm |
| QK | Tách | Head câu hỏi $h = 3g + r$ của token đang tính | Key $64b + n$ của khối key $b$ | Cả 9 hàng |
| PV | Tách | Head câu hỏi $h = 3g + r$ của token đang tính | Chiều $n$ của head | Cả 9 hàng |

: Vai trò của hàng và cột. Linear khi decode là trường hợp $T = 1$.

### 4.2.3. Tắt hàng

Hàng không dùng trong một phép bị tắt trong suốt phép đó:

- Mỗi hàng có một tín hiệu cho phép hàng `row_en`. Khi `row_en = 0`, clock
  enable của mọi DSP48E2 và flip-flop trong hàng, kể cả thanh ghi đệm, bằng 0,
  nên hàng đứng yên. Xung nhịp vẫn chạy
  ([mục 0.2.6](00-ranh-gioi.md#026-xung-nhịp-và-reset)).
- Matmul engine đặt `row_en` của 9 hàng từ mô tả phép, cùng lúc với chế độ.
  `row_en` không đổi trong suốt phép.
- Theo bảng ở mục 4.2.2, chỉ Linear ở chế độ tách và LM head tắt hàng: hàng
  $r \ge T$ của mỗi nhóm. Với $T = 1$ đó là hàng 1, 2, 4, 5, 7, 8.
- Thanh ghi cộng dồn P của hàng bị tắt chứa giá trị không xác định; kết quả của
  hàng đó có `drn_mask = 0` (mục 4.7.3).
- Hàng thừa trong khối token lẻ của prefill không bị tắt bằng tín hiệu này; cách
  xử lý hàng đó ở mục 4.8.1.

Lý do chỉ tắt theo từng phép: `row_en` chỉ đổi giữa hai phép, không đổi từng chu
kỳ, nên tín hiệu này không nằm trên đường critical.

## 4.3. PE

### 4.3.1. Cấu hình DSP48E2

Mỗi PE gồm một DSP48E2 và một thanh ghi đệm 32 bit nằm ngoài DSP. Mỗi chu kỳ,
DSP nhân toán hạng trọng số với toán hạng activation rồi cộng tích vào thanh ghi
P 48 bit của nó (AMD UG579).

![Một PE. Trọng số vào cổng A, activation vào cổng B; tích qua MREG được cộng vào P. Bộ chọn $Z$ đưa P (cộng tiếp) hoặc 0 (bắt đầu tile mới) vào bộ cộng. Thanh ghi đệm nạp 32 bit thấp của P khi `cap = 1`, còn lại nhận giá trị từ cột $n + 1$ và đẩy giá trị của nó sang cột $n - 1$.](figures/build/mm_pe.svg)

| Cổng, thuộc tính | Giá trị | Ghi chú |
|---|---|---|
| A (30 bit, bộ nhân dùng 27 bit) | Trọng số W8, K8 hoặc V8, mở rộng dấu lên 30 bit | `AREG = 1`; `INMODE = 00000`: không dùng bộ cộng trước |
| B (18 bit) | Toán hạng activation, mở rộng lên 18 bit | `BREG = 1` |
| Bộ nhân | $27 \times 18$ signed | `MREG = 1` |
| Bộ cộng | $Z + X + Y$: $X$ và $Y$ cùng lấy tích từ M (M chia tích ra làm hai phần) hoặc cùng bằng 0; $Z$ lấy P hoặc 0 | `ALUMODE = 0000` |
| P | 48 bit | `PREG = 1`; xả 32 bit thấp |
| OPMODE | Từ `acc`, `first` (mục 4.3.2) | `OPMODEREG = 1` |
| Clock enable, reset | CE của AREG, BREG, MREG, PREG và OPMODEREG nối `row_en`; mọi chân RST nối 0 | Các thanh ghi không dùng (C, D, AD, INMODE, ALUMODE, CARRYIN) đặt bằng 0 |
| Cascade ACIN, BCIN, PCIN | Không dùng | Toán hạng đến qua mạng nối thường |

: Cấu hình DSP48E2 của PE.

- Cổng B rộng 18 bit, đủ chứa mọi toán hạng activation. Bộ cấp cạnh trái mở
  rộng A12 và Q8 theo dấu; xác suất P12 hoặc giá trị mũ 8 bit được mở rộng số 0.
  18 bit là độ rộng của cổng, không phải độ chính xác của dữ liệu.
- Cascade là đường nối riêng giữa hai DSP kề nhau. PE không dùng cascade vì cả
  hai toán hạng được phát chung từ một thanh ghi tới nhiều DSP trong cùng chu kỳ
  (mục 4.4), không chuyển nối tiếp từ DSP này sang DSP kề.
- Chỉ 32 bit thấp của P được xả. 32 bit này vẫn giữ đúng tổng, vì mọi cận cộng
  dồn đều nằm trong signed 32 bit ([mục 2.4](02-so-hoc.md#24-cộng-dồn)).

### 4.3.2. Điều khiển và bắt đầu tile mới

Mỗi toán hạng activation đi kèm ba bit điều khiển, cho PE biết phải làm gì với
toán hạng đó. Ba bit này phải tới tầng cộng của DSP cùng chu kỳ với tích của
toán hạng đó.

| `acc` | `first` | `cap` | Tầng cộng | Thanh ghi đệm |
|---|---|---|---|---|
| 1 | 0 | 0 | $P \leftarrow P + \text{tích}$ | Đẩy |
| 0 | 0 | 0 | $P \leftarrow P$ | Đẩy |
| 1 | 1 | 0 | $P \leftarrow \text{tích}$ | Đẩy |
| 1 | 1 | 1 | $P \leftarrow \text{tích}$ | Nạp $P[31{:}0]$ cũ |
| 0 | 1 | 1 | $P \leftarrow 0$ | Nạp $P[31{:}0]$ cũ |

: Mã điều khiển của PE. "Đẩy" là nhận giá trị từ cột $n + 1$ (mục 4.7.1).

- `acc = 1` cho biết chu kỳ này có tích hợp lệ. `acc = 0` là **chu kỳ trống**:
  bộ cấp không có toán hạng hợp lệ, nên PE giữ nguyên tổng. Dòng 2 làm điều này
  bằng $X = Y = 0$, $Z = P$.
- `first = 1` chọn $Z = 0$: tích của chu kỳ này là tích đầu tiên của tile mới,
  nên P bắt đầu lại từ tích đó thay vì cộng vào tổng cũ. Nhờ vậy tile mới bắt
  đầu ngay sau tile trước mà mảng không mất chu kỳ nào để xóa P.
- `cap = 1` chép tổng của tile vừa xong vào thanh ghi đệm, ở đúng cạnh lên mà P
  nhận giá trị đầu của tile mới, nên tổng cũ không bị mất. Tile đầu tiên của một
  phép dùng `cap = 0`, vì trước nó chưa có tile nào cần xả.
- Dòng cuối là **chu kỳ kết thúc**. Sau toán hạng cuối của mỗi phép không còn
  tile mới nào kích `cap`, nên matmul engine phát thêm chu kỳ này để chép tile
  cuối vào thanh ghi đệm. P về 0.
- Các tổ hợp còn lại không bao giờ được phát.

`acc` và `first` được đổi thành OPMODE 9 bit như sau; `cap` không vào DSP mà điều
khiển bộ chọn của thanh ghi đệm (mục 4.3.3).

| Bit OPMODE | Bộ chọn | Giá trị |
|---|---|---|
| [1:0] | X | `01` (M) khi `acc = 1`; `00` (0) khi `acc = 0` |
| [3:2] | Y | Như X |
| [6:4] | Z | `010` (P) khi `first = 0`; `000` (0) khi `first = 1` |
| [8:7] | W | `00` (0) |

: Mã OPMODE của PE: $\{00,\ 0,\ \overline{first},\ 0,\ 0,\ acc,\ 0,\ acc\}$ (AMD UG579).

### 4.3.3. Thanh ghi đệm

- Mỗi PE có một thanh ghi đệm 32 bit, phía trước là một bộ chọn 2 ngả:
  - Khi `cap = 1`, thanh ghi nạp 32 bit thấp của P.
  - Khi `cap = 0`, thanh ghi nhận giá trị của thanh ghi đệm ở cột $n + 1$. Thanh
    ghi đệm ở cột 63 nhận 0.
- Thanh ghi đệm nạp ở mọi cạnh lên của `clk` khi `row_en = 1`. Nó không có clock
  enable nào khác và không được reset. Chuỗi thanh ghi đệm của một hàng hoạt động
  như ở mục 4.7.1.
- Tài nguyên: $576 \times 32$ = 18.432 flip-flop cho thanh ghi đệm, cộng bộ chọn
  2 ngả 32 bit ở mỗi PE.

## 4.4. Truyền dữ liệu và cách dừng

Ở mỗi PE, toán hạng activation chỉ số $k$ và toán hạng trọng số chỉ số $k$ phải
tới **cùng một chu kỳ**. Các mục dưới đây
xác định đường đi và độ trễ của hai toán hạng để bảo đảm điều này.

### 4.4.1. Đường activation

Mỗi hàng có một **cây phát chung**. Đó là một cây thanh ghi đưa toán hạng
activation, cùng ba bit điều khiển `acc`, `first`, `cap` (mục 4.3.2), từ bộ cấp
cạnh trái tới cổng B của cả 64 DSP trong hàng.

- Cây có `A_TREE_LAT` = 1 tầng thanh ghi: thanh ghi ra của bộ cấp lái 8 thanh
  ghi lá, mỗi thanh ghi lá lái 8 cổng B. Mỗi thanh ghi lái tối đa 8 điểm.
- Một tầng là đủ: mảng $9 \times 64$ với cây một tầng đạt timing ở 400 MHz, các
  đường của cây dư ít nhất 0,73 ns (số đo: Vivado 2023.2, XCKU5P-FFVB676-2-E,
  out-of-context, ngày 2026-12-05).

Lý do không cho activation đi lần lượt qua từng ô (kiểu systolic thuần): cột $n$
khi đó nhận toán hạng và xong tile muộn $n$ chu kỳ, kéo theo (ước tính):

- **Làm lệch trọng số:** 2.016 tầng trễ 8 bit mỗi luồng, khoảng 2.300 LUT dạng
  SRL cho 3 luồng.
- **Xả chỉ đạt nửa tốc độ:** cột $n$ ra ở chu kỳ $2n$, một tile xả mất 128 chu
  kỳ, không kịp tile QK 64 chu kỳ. Muốn đủ tốc độ phải chia mỗi hàng thành 2 đoạn
  xả, thêm khoảng 9.200 flip-flop.
- **Bit điều khiển:** mỗi PE cần thanh ghi riêng, 1.728 flip-flop.

Cây phát chung một tầng chỉ tốn 1.512 flip-flop cho cả mảng.

### 4.4.2. Đường trọng số và bộ chọn nhóm

Trọng số đi từ bộ cấp cạnh trên xuống, qua **thanh ghi đầu nhóm** của từng nhóm.

- Mỗi nhóm có một thanh ghi đầu nhóm 512 bit, tức 64 byte, mỗi byte cho một cột.
  Byte $n$ của thanh ghi lái cổng A của 3 DSP ở cột $n$ của nhóm. Như vậy trọng
  số cũng được phát chung tới 3 hàng của nhóm trong cùng chu kỳ.
- Thanh ghi đầu nhóm 0 luôn nhận luồng 0 của bộ cấp cạnh trên.
- Thanh ghi đầu nhóm $g \ge 1$ nhận đầu ra của bộ chọn nhóm $g$: thanh ghi đầu
  nhóm $g - 1$ ở chế độ chung, luồng $g$ của bộ cấp cạnh trên ở chế độ tách.

**Độ lệch giữa các nhóm.** Ở chế độ chung, trọng số đi qua thanh ghi đầu nhóm 0
rồi mới tới thanh ghi đầu nhóm 1, rồi mới tới nhóm 2. Mỗi lần đi qua một thanh ghi
chậm 1 chu kỳ. Vì vậy trọng số chỉ số $k$ tới nhóm 1 muộn hơn nhóm 0 một chu kỳ,
tới nhóm 2 muộn hơn hai chu kỳ.

Ở chế độ tách, ba luồng có thể tới cùng lúc. Nhưng bộ cấp cạnh trên cố ý trễ
luồng $g$ thêm $g$ chu kỳ, để nhóm $g$ luôn muộn $g$ chu kỳ ở cả hai chế độ. Nhờ
vậy bộ cấp cạnh trái, đường xả và bộ điều khiển dùng cùng một lịch thời gian cho
mọi phép.

### 4.4.3. Thời điểm

Bốn quy tắc giữ cho mỗi PE nhận đúng cặp toán hạng và đúng mã điều khiển:

1. Trong một nhóm, 3 hàng và 64 cột nhận toán hạng ở cùng một chu kỳ, nên mọi
   PE của nhóm bắt đầu và kết thúc mỗi tile cùng lúc.
2. Nhóm $g$ nhận trọng số muộn $g$ chu kỳ so với nhóm 0 (mục 4.4.2). Bộ cấp cạnh
   trái vì vậy trễ toán hạng activation và ba bit điều khiển của các hàng thuộc
   nhóm $g$ thêm $g$ chu kỳ.
3. Ở nhóm 0, trọng số chỉ số $k$ tới AREG cùng chu kỳ activation chỉ số $k$ tới
   BREG:
   - Từ thanh ghi ra của bộ cấp cạnh trên tới AREG có 2 tầng: thanh ghi đầu nhóm
     và AREG.
   - Từ thanh ghi ra của bộ cấp cạnh trái tới BREG có `A_TREE_LAT` + 1 tầng: các
     tầng của cây và BREG.
   - Vì vậy bộ cấp cạnh trên đưa trọng số chỉ số $k$ ra muộn hơn activation chỉ
     số $k$ đúng `A_TREE_LAT` − 1 chu kỳ. Với `A_TREE_LAT` = 1, hai toán hạng ra
     cùng chu kỳ.
4. Ba bit điều khiển tới thanh ghi lá cùng chu kỳ với toán hạng, rồi được trễ
   thêm ở lá cho khớp với tầng dùng chúng trong PE:
   - `acc`, `first`: thêm 1 tầng, để OPMODEREG nạp chúng ở cạnh lên mà MREG
     nạp tích của toán hạng đó.
   - `cap`: thêm 2 tầng, để thanh ghi đệm nạp ở cạnh lên mà PREG nạp tích đó.

Gọi $D$ là số chu kỳ từ lúc bộ cấp cạnh trái đưa một toán hạng ra tới lúc tích
của nó đã nằm trong P của nhóm 0. Đường đi gồm `A_TREE_LAT` tầng của cây, rồi
BREG, MREG, PREG, nên $D$ = `A_TREE_LAT` + 3 = 4. Với nhóm $g$ là $D + g$.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|
| `A_TREE_LAT` | Số tầng thanh ghi của cây phát chung | 1 | $\ge 1$ |
| `DRN_FIFO_DEPTH` | Số mục của FIFO xả (mục 4.7.2) | 128 | $\ge 64$, lũy thừa của 2 |

: Tham số lúc tổng hợp của matmul engine.

### 4.4.4. Cách dừng

Mảng không có một tín hiệu "dừng" nối tới mọi thanh ghi. Mảng dừng bằng **chu kỳ
trống**: trong chu kỳ đó bộ cấp không đưa cặp toán hạng mới, và PE giữ nguyên
tổng. Kết quả không đổi, chỉ thời gian dài hơn.

- **Bộ điều khiển mảng** là module con của matmul engine. Ở mỗi chu kỳ, nó quyết
  định phát một cặp toán hạng hay phát chu kỳ trống. Hai bộ cấp cùng làm theo
  quyết định này, nên hai toán hạng luôn đi cùng nhau.
- Bộ điều khiển phát chu kỳ trống khi:
  - Một nguồn dữ liệu của bộ cấp cạnh trái hoặc cạnh trên chưa có dữ liệu cho
    chỉ số $k$ kế tiếp, ví dụ DDR chưa cấp kịp trọng số.
  - Toán hạng sắp phát là toán hạng đầu của một tile mới có `cap = 1`, nhưng điều
    kiện xả ở mục 4.7.4 chưa thỏa.
- Chu kỳ trống mang `acc = 0` (mục 4.3.2). Bit này đi qua cây phát chung như
  dữ liệu, tới từng PE đúng lúc.
- Trong chu kỳ trống, cây phát chung, thanh ghi đầu nhóm và chuỗi thanh ghi đệm
  vẫn chạy bình thường. Các toán hạng đã phát trước đó vẫn đi tiếp và được cộng.
- Ở chế độ tách, 3 nhóm luôn ở cùng chỉ số $k$. Nếu một trong ba luồng trọng số
  chưa có dữ liệu thì cả mảng phát chu kỳ trống.

Lý do không dùng clock enable chung: tín hiệu đó phải tới hàng chục nghìn thanh
ghi trong cùng một chu kỳ, nên là đường dây dài và có fanout rất lớn, khó đạt
300 MHz. Bit `acc` đi qua cây phát chung cùng dữ liệu, nên không có tín hiệu nào
phải tới cả mảng trong một chu kỳ.

### 4.4.5. Đổi phép và đổi chế độ

Một **phép** là một lần matmul engine chạy theo một mô tả phép, ví dụ Linear Q
của một layer hoặc QK của một token.

- **Chu kỳ kết thúc.** Mỗi phép kết thúc bằng một chu kỳ kết thúc (mục 4.3.2).
- **Hai phép cùng chế độ và cùng `row_en`**, ví dụ QK rồi PV của một token:
  toán hạng đầu của phép kế được phát ngay chu kỳ sau chu kỳ kết thúc, không mất
  thêm chu kỳ nào.
- **Đổi chế độ hoặc `row_en`.** Bộ chọn nhóm và tín hiệu cho phép hàng chỉ được
  đổi khi matmul engine **rỗi**: không còn toán hạng nào đang đi trong mảng, và
  mọi thanh ghi đệm đã đẩy hết kết quả vào FIFO xả. Nếu đổi sớm hơn, trọng số
  đang đi qua bộ chọn nhóm sẽ tới nhầm nhóm, hoặc một hàng bị tắt khi chưa xả
  xong.
- **Thời gian chờ rỗi** tính từ chu kỳ kết thúc là $D + 2 + 64 + 2$ = 72 chu kỳ:
  - $D + 2$ để toán hạng cuối đi tới P của nhóm 2.
  - 64 để chuỗi thanh ghi đệm đẩy hết tile cuối.
  - 2 để qua khâu nắn lệch.
- **Đổi giữa Linear và attention** chỉ đổi chế độ, `row_en` và nguồn của hai bộ
  cấp. Với PE, hàng vẫn chỉ là hàng; việc hàng là token (Linear) hay head câu hỏi
  (QK, PV) chỉ có nghĩa ở bộ cấp và ở khối hậu xử lý.

## 4.5. Bộ cấp cạnh trái

Bộ cấp cạnh trái là module con của matmul engine. Nó có 9 **làn cấp**, mỗi làn
cấp tính toán hạng cho một hàng. Ở mỗi chu kỳ không trống, làn cấp $m$ đưa ra một
toán hạng 18 bit cùng ba bit điều khiển.

### 4.5.1. Nguồn theo phép

| Phép | Nguồn | Hàng $m$ nhận ở chỉ số $k$ | Biến đổi |
|---|---|---|---|
| Linear, chế độ chung | Đầu vào Linear của khối token $i$, bộ đệm activation | $X[9i + m,\ k]$ | Mở rộng dấu từ 12 bit |
| Linear, chế độ tách | Đầu vào Linear của $T$ token, bộ đệm activation | Hàng $r$ của mỗi nhóm: $X[r,\ k]$ | Mở rộng dấu từ 12 bit |
| LM head | Đầu ra final RMSNorm của token cuối | Hàng 0 của mỗi nhóm: $x[k]$ | Mở rộng dấu từ 12 bit |
| QK | Q sau RoPE của token đang tính | $Q[h = m,\ d = k]$ | Mở rộng dấu từ 8 bit |
| PV | Điểm QK của token đang tính, qua khối chuyển điểm | Toán hạng xác suất của head $m$, key $l = k$ | Mở rộng số 0 |

: Nguồn của bộ cấp cạnh trái.

Đầu vào của mọi Linear và của LM head đã ở dạng A12 khi nằm trong bộ nhớ: phép
chia smoothing và đổi scale được gộp vào phép tạo ra đầu vào đó (numerical
contract). Vì vậy bộ cấp cạnh trái không nhân hệ số nào.

- Ở chế độ tách, 3 nhóm tính 3 tile khác nhau trên cùng các token, nên hàng $r$
  của cả 3 nhóm nhận cùng token $r$. Bộ cấp tính toán hạng của token $r$ một lần
  ở làn cấp $r$, rồi đưa tới hàng $r$, $3 + r$ và $6 + r$.
- Mỗi hàng $m$ có một thanh ghi ra riêng, là gốc cây phát chung của hàng đó.
  Trước thanh ghi này là một bộ chọn: chế độ chung lấy làn cấp $m$; chế độ tách
  lấy làn cấp $m \bmod 3$. Vì vậy mỗi làn cấp lái tối đa 3 thanh ghi gốc.

Yêu cầu đọc bộ nhớ:

- Linear ở chế độ chung đọc 9 token của một khối ở cùng chỉ số $k$ trong một chu
  kỳ.
- QK đọc 9 head của một token ở cùng chiều $d$ trong một chu kỳ.
- Bộ đệm activation cấp được cả hai kiểu đọc này mà không xung đột cổng, và đưa
  ra 9 phần tử đã xếp theo hàng: phần tử thứ $m$ là toán hạng của làn cấp $m$
  ([mục 3.2.3](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)).

Chỉ số $k$ tăng dần từ 0 trong mỗi tile, theo thứ tự kênh gốc của tensor, kể cả
với Linear O.

> **Mở:** Toán hạng xác suất của PV là P12 hay giá trị mũ $E$, và khối chuyển
> điểm sang toán hạng này (đoạn Attention).

> **Mở:** RMSNorm trên đường cấp, nếu đoạn RMSNorm và residual chọn gộp
> RMSNorm vào đường cấp (đoạn RMSNorm và residual).

## 4.6. Bộ cấp cạnh trên

Bộ cấp cạnh trên là module con của matmul engine. Nó đọc toán hạng trọng số từ
bộ đệm nạp trước (W) hoặc từ KV cache (K, V).

### 4.6.1. Nguồn và thứ tự đọc

Bộ cấp cạnh trên có 1 luồng ở chế độ chung và 3 luồng ở chế độ tách. Mỗi luồng
đưa ra 64 byte ở mỗi chu kỳ không trống; byte $n$ đi tới cột $n$.

| Phép | Nguồn | Luồng $g$ ở chỉ số $k$ |
|---|---|---|
| Linear, chế độ chung | Bộ đệm nạp trước, tile $j$ | Chỉ luồng 0: $W[64j + n,\ k]$ |
| Linear chế độ tách, LM head | Bộ đệm nạp trước, 3 tile của vòng $p$ | $W[64 j_g + n,\ k]$, với $j_g = 3p + g$ |
| QK | KV cache, K của KV head $g$ | $K_g[64b + n,\ d = k]$; 0 nếu $64b + n \ge L$ |
| PV | KV cache, V của KV head $g$ | $V_g[l = k,\ n]$ |

: Nguồn của bộ cấp cạnh trên. $L$ là số key của token đang tính (mục 4.8.2).

Mỗi ô ở cột cuối của bảng là **một lần đọc 64 byte liền nhau** trong bộ đệm nạp
trước hoặc KV cache: với Linear là byte thứ $k$ của 64 hàng liền nhau của W; với
QK là chiều $d$ của 64 key liền nhau; với PV là 64 chiều của một key. Cách bố trí
trọng số để đạt điều này ở [mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder),
của K và V ở [mục 3.2.4](03-du-lieu-bo-nho.md#324-kv-cache).

Băng thông:

- Chế độ chung đọc 64 byte mỗi chu kỳ.
- Chế độ tách đọc 3 lần 64 byte mỗi chu kỳ, tức 1.536 bit.

Ở chế độ chung, tile $j$ được đọc từ bộ đệm nạp trước $\lceil T/9 \rceil$ lần
liền nhau, mỗi lần cho một khối token (mục 4.8.1).

### 4.6.2. Cột key không hợp lệ

Trong QK, khối key cuối của một token có thể chứa key không hợp lệ, tức key
$64b + n \ge L$. Đó là các vị trí sau token đang tính, bị causal mask che.

- Bộ cấp cạnh trên đưa 0 vào các cột đó, thay cho giá trị đọc từ KV cache.
- Điểm ở các cột này vì vậy bằng 0. Khối hậu xử lý loại chúng khỏi softmax theo
  $L$.

Lý do: KV cache ở vị trí chưa ghi chứa giá trị không xác định. Đưa 0 vào giữ cho
mọi kết quả của mảng xác định, để so khớp được với mô phỏng.

## 4.7. Xả kết quả

Đường xả gồm ba phần nối tiếp: chuỗi thanh ghi đệm trong mảng, khâu nắn lệch, và
FIFO xả. Mỗi chu kỳ nó đưa ra 9 kết quả ở cùng một cột, mỗi kết quả của một
hàng.

### 4.7.1. Chuỗi xả theo cột

Mỗi hàng có một chuỗi 64 thanh ghi đệm, mỗi PE một thanh ghi (mục 4.3.3). Chuỗi
này giống một băng chuyền chạy về phía cột 0.

1. Ở cạnh lên có `cap = 1`, mọi thanh ghi đệm của các hàng trong nhóm nạp tổng
   của tile vừa xong. Cùng lúc đó, P của mỗi PE bắt đầu tile mới.
2. Từ chu kỳ đó, mỗi chu kỳ chuỗi dịch một ô về phía cột 0. Thanh ghi ở cột 0
   là đầu ra của hàng, gọi là **làn xả**.
3. Ở chu kỳ thứ $c = 0 \ldots 63$ sau khi nạp, làn xả của hàng $m$ đưa ra kết
   quả của cột $c$, tức kết quả $(m, c)$ của tile.
4. Sau 64 chu kỳ, cả hàng đã ra hết. Trong 64 chu kỳ đó, PE vẫn tính tile kế.

Một thanh ghi đệm mỗi PE là đủ, vì mọi tile dài ít nhất 64 chu kỳ (mục 4.7.4).

### 4.7.2. Nắn lệch và FIFO xả

**Nắn lệch.** Nhóm $g$ xong tile muộn hơn nhóm 0 đúng $g$ chu kỳ (mục 4.4.3),
nên làn của nhóm $g$ cũng ra muộn $g$ chu kỳ. Khâu nắn lệch trễ làn nhóm 0 thêm 2
chu kỳ và làn nhóm 1 thêm 1 chu kỳ. Sau đó 9 làn của cùng một cột ra cùng chu kỳ.
Khâu này tốn $3 \cdot 2 + 3 \cdot 1 = 9$ thanh ghi 32 bit.

**FIFO xả.** Mỗi chu kỳ có kết quả, khâu nắn lệch ghi một mục vào FIFO xả.

- FIFO có `DRN_FIFO_DEPTH` mục, mỗi mục chứa 9 kết quả của một cột cùng các
  trường ở mục 4.7.3.
- Đầu ra FIFO là luồng valid/ready tới khối hậu xử lý
  ([mục 0.2.1](00-ranh-gioi.md#021-quy-tắc-chung)).
- FIFO giữ kết quả trong lúc khối hậu xử lý tạm không nhận, vì chuỗi thanh ghi
  đệm không dừng được (mục 4.7.4).

### 4.7.3. Nội dung một mục xả

| Trường | Độ rộng | Ý nghĩa |
|---|---|---|
| `drn_data` | $9 \times 32$ | Kết quả của 9 hàng ở cột `drn_col`; hàng $m$ ở bit $[32m + 31 : 32m]$ |
| `drn_mask` | 9 | Bit $m$ bằng 1 khi kết quả của hàng $m$ có nghĩa |
| `drn_col` | 6 | Cột $c$ |
| `drn_last` | 1 | 1 ở cột 63 |
| `drn_tag` | Theo phần 9 | Nhãn của tile, chép từ mô tả tile lúc phát toán hạng đầu |

: Một mục của FIFO xả.

- `drn_mask` bằng 0 ở hàng có `row_en = 0` và ở hàng thừa của khối token lẻ.
  Khối hậu xử lý không ghi kết quả của các hàng đó.
- `drn_tag` cho biết tile thuộc phép nào và vị trí nào: layer, loại phép, chỉ số
  tile hoặc vòng, chỉ số khối token hoặc token, và chỉ số khối key với QK. Khối
  hậu xử lý dùng layer để chọn nửa của bộ đệm hệ số.
- Từ nhãn và `drn_col`, khối hậu xử lý biết từng kết quả là phần tử nào:

  | Phép | Kết quả hàng $m$, cột $c$ |
  |---|---|
  | Linear chế độ chung, tile $j$, khối token $i$ | $Y[9i + m,\ 64j + c]$ |
  | Linear chế độ tách, vòng $p$ | Token $r$, đầu ra $64(3p + g) + c$, với $m = 3g + r$ |
  | QK, token $t$, khối key $b$ | Điểm của head $m$ với key $64b + c$ |
  | PV, token $t$ | Context của head $m$, chiều $c$ |

  : Ý nghĩa của một kết quả xả theo loại phép.

- Kết quả là tổng cộng dồn signed 32 bit. Matmul engine không nhân hệ số nào;
  mọi phép nhân–dịch sau phép nhân ma trận nằm ở khối hậu xử lý.

> **Mở:** Mã hóa của `drn_tag` và của mô tả phép, theo quy ước giao diện giữa các
> khối ([sườn đặc tả, phần 9](../../notes/compute_core_spec_outline.md#phần-9-giao-diện-giữa-các-khối-bên-trong)).

### 4.7.4. Điều kiện bắt đầu tile

Lần nạp thanh ghi đệm xảy ra khi bộ điều khiển phát một toán hạng có `cap = 1`:
toán hạng đầu của tile mới, hoặc chu kỳ kết thúc. Bộ điều khiển chỉ phát toán
hạng đó khi cả hai điều kiện sau thỏa:

1. **Đã qua ít nhất 64 chu kỳ** kể từ toán hạng có `cap = 1` trước đó.
2. **FIFO xả còn ít nhất 64 mục trống chưa giữ chỗ.** Khi phát, bộ điều khiển
   giữ chỗ 64 mục; chỗ giữ được trả dần khi các mục được ghi.

Lý do của từng điều kiện:

- **Điều kiện 1.** Sau mỗi lần nạp, chuỗi thanh ghi đệm cần 64 chu kỳ để đẩy hết
  64 kết quả của hàng ra. Nếu lần nạp sau đến sớm hơn, nó ghi đè các kết quả chưa
  kịp ra và chúng bị mất.
- **Điều kiện 2.** Chuỗi thanh ghi đệm không dừng được. Một khi đã nạp, nó đẩy
  liên tục 64 mục vào FIFO trong 64 chu kỳ. Nếu khối hậu xử lý ngừng nhận đúng
  lúc đó, FIFO phải đủ chỗ cho cả 64 mục. Để biết điều này, bộ điều khiển mảng
  đếm số mục trống của FIFO trừ đi số mục đã giữ chỗ.

Hệ quả:

- **Tile dài từ 64 chu kỳ trở lên** không bao giờ vướng điều kiện 1. Linear có
  tile 576 hoặc 1.536 chu kỳ.
- **QK** có tile đúng 64 chu kỳ, vừa khít điều kiện 1. QK chạy liên tục chỉ khi
  khối hậu xử lý nhận đủ 9 kết quả mỗi chu kỳ. Nếu khối hậu xử lý chậm, FIFO đầy
  dần, điều kiện 2 không thỏa, và mảng dừng ở đầu tile kế. Kết quả không đổi.
- **Tile ngắn hơn 64 chu kỳ** (PV với $L < 64$) được kéo dài thành 64 chu kỳ bằng
  chu kỳ trống.

## 4.8. Ánh xạ phép

### 4.8.1. Linear

Một Linear tính $Y = X W^{\mathsf T}$, với $X$ có $T$ hàng (token) và $K$ cột
(kênh vào), W có $n_{out}$ hàng (đầu ra) và $K$ cột. Mảng tính mỗi lần một tile
kết quả $9 \times 64$ hoặc $3 \times 64$.

**Chế độ chung ($T \ge 4$).** Mỗi Linear chạy theo vòng lặp sau:

```text
for j = 0 .. n_out/64 - 1:            # tile đầu ra
    for i = 0 .. ceil(T/9) - 1:       # khối token
        for k = 0 .. K - 1:           # kênh vào, mỗi chu kỳ một k
            hàng m: X[9i + m, k];  cột n: W[64j + n, k]
```

![Linear ở chế độ chung. (a) Khối 9 token của $X$ nhân với tile đầu ra $j$ của $W^{\mathsf T}$ cho một tile kết quả $9 \times 64$. (b) Ở chu kỳ $k$, cột $n$ nhận byte $W[64j + n, k]$ từ một luồng chung, đi qua cả ba nhóm; hàng $m$ nhận $X[9i + m, k]$. Mỗi byte trọng số được dùng cho 9 token.](figures/build/mm_linear_prefill.svg)

Mỗi lần lặp trong cùng là một chu kỳ. Sau $K$ chu kỳ, PE ở hàng $m$, cột $n$ có
phần tử $Y[9i + m,\ 64j + n]$.

![Thứ tự vòng lặp của một Linear khi prefill. Tile W được giữ trong bộ đệm nạp trước và cấp lại cho mọi khối token; trong lúc đó tile kế được đọc từ DDR đúng một lần.](figures/build/mm_linear_order.svg)

- **Vì sao tile W ở vòng ngoài.** Mỗi tile W được dùng cho mọi khối token trước
  khi chuyển sang tile kế. Vì vậy mỗi trọng số chỉ đọc từ DDR một lần cho mỗi
  layer. Nếu đặt khối token ở ngoài, mỗi khối token phải đọc lại toàn bộ W: với
  $T = 512$ là 57 lần 106,17 MB mỗi lượt, vượt xa thời gian tính.
- **Bộ đệm nạp trước** giữ tile đang dùng và nạp tile kế. Tile $64 \times 576$ là
  36 KiB, tile down $64 \times 1.536$ là 96 KiB. Hai tile down là 192 KiB, nhỏ
  hơn 288 KiB ([mục 1.3.1](01-tong-quan.md#131-tham-số-lúc-tổng-hợp)).
- **Khối token lẻ.** Khi $T$ không chia hết cho 9, khối cuối có
  $T - 9(\lceil T/9 \rceil - 1)$ token.
  - Hàng thừa nhận toán hạng 0 và có `drn_mask = 0`.
  - Khối lẻ vẫn tốn đủ $K$ chu kỳ.
  - Ví dụ $T = 512$: 56 khối đủ và một khối 8 token.

**Chế độ tách ($T \le 3$).** Mỗi vòng $p$, nhóm $g$ tính tile $j_g = 3p + g$ của
cùng một Linear. Hàng $r$ của nhóm $g$ là token thứ $r$ của lượt.

![Linear ở chế độ tách với $T = 1$. (a) Vector $x$ của token duy nhất nhân với ba tile đầu ra, mỗi nhóm một tile $j_g$. (b) Ở chu kỳ $k$, nhóm $g$ nhận luồng trọng số riêng $W[64 j_g + n, k]$; hàng đầu của mỗi nhóm nhận activation kênh $k$ của token. Hai hàng còn lại của mỗi nhóm bị tắt. Mỗi chu kỳ mảng dùng $3 \times 64$ byte trọng số.](figures/build/mm_linear_decode.svg)

- Một vòng dài $K$ chu kỳ và cho $3 \times 64$ đầu ra của mỗi token.
- Mọi Linear có số tile chia hết cho 3 (mục 4.1.3). Vì vậy một vòng chỉ chứa tile
  của một Linear, và không nhóm nào ngồi không. Số vòng mỗi layer: Q 3, K 1, V 1,
  O 3, gate 8, up 8, down 3, tổng 27.

**Thứ tự giữa các Linear trong một layer.** Q, K, V chạy liền nhau vì dùng chung
đầu vào. Thứ tự tile: Q từ tile 0 tới 8, rồi K, rồi V. Mỗi tile Q hoặc K là trọn
một head.

**Thứ tự kênh vào của O.** O đọc context theo thứ tự kênh gốc $k = 64h + d$.
Bộ đệm activation ghi context từ đường xả PV và cấp nó cho O theo thứ tự này mà
không xung đột (mục 3.2.3), nên cột của $W_O$ không bị xếp lại.

**Thứ tự tile của gate và up.** gate và up dùng chung đầu vào và có cùng số tile.
Tile của chúng xen nhau theo cặp, để mỗi tile up xả ngay sau tile gate cùng chỉ
số:

- **Chế độ chung:** gate tile $j$ (mọi khối token), rồi up tile $j$, rồi gate tile
  $j + 1$, …, tới up tile 23.
- **Chế độ tách:** vòng gate $p$ (tile $3p \ldots 3p + 2$), rồi vòng up $p$, rồi
  vòng gate $p + 1$, …, tới vòng up 7. Mỗi vòng vẫn chỉ chứa tile của một Linear.

Lý do: khối hậu xử lý nhân kết quả gate và up của cùng token, cùng kênh. Với thứ
tự này, nó chỉ phải giữ tạm kết quả gate của một tile: $T \times 64$ giá trị ở chế
độ chung, $3 \times 64 \times T$ giá trị ở chế độ tách. Kết quả gate được giữ theo
đúng thứ tự xả, và up xả theo cùng thứ tự đó.

### 4.8.2. QK

Prefill và decode tính QK theo cùng một cách: lần lượt từng token. Token $t$ của
lượt có vị trí $p = L_{prev} + t$. Nó được nhìn $L = p + 1$ key: key $0 \ldots p$.
Decode là trường hợp $T = 1$, $t = 0$.

Với mỗi token $t$, QK chạy các khối key $b = 0 \ldots \lceil L / 64 \rceil - 1$
theo thứ tự tăng dần:

- Mỗi khối key là một tile dài 64 chu kỳ, mỗi chu kỳ một chiều $d = 0 \ldots 63$.
- Hàng $m$ nhận $Q[t, h = m, d]$.
- Cột $n$ của nhóm $g$ nhận $K_g[64b + n, d]$.
- Sau 64 chu kỳ, PE ở hàng $m$, cột $n$ có điểm của head $m$ với key $64b + n$.

![QK và PV ở chế độ tách, dùng cho cả prefill và decode. Nhóm $g$ nhận K hoặc V của KV head $g$; hàng $r$ của nhóm $g$ là head câu hỏi $h = 3g + r$ của token đang tính. (a) QK: ở chu kỳ $d$, cột $n$ nhận $K[64b + n, d]$, hàng nhận $Q[h, d]$; sau 64 chu kỳ, mảng có điểm của 64 key trong khối $b$ cho cả 9 head. (b) PV: ở chu kỳ $l$, cột $n$ nhận $V[l, n]$, hàng nhận toán hạng xác suất $p[h, l]$ của key $l$; mỗi nhóm cộng qua mọi key của KV head của nó.](figures/build/mm_attention_decode.svg)

Các trường hợp ở biên:

- Khối key nằm hoàn toàn sau vị trí $p$ không được tính. Đây là cách bỏ phần bị
  causal mask che hết.
- Chỉ khối key cuối, chứa vị trí $p$, có cột bị che (mục 4.6.2).
- Với $L_{prev} > 0$, cách tính không đổi; chỉ $p$ và $L$ dời đi $L_{prev}$.
- K và V của mọi token của lượt đã nằm trong KV cache trước QK của token đầu,
  vì Linear K, V chạy xong cho cả lượt trước attention.

Ví dụ: $L_{prev} = 0$, $t = 70$ cho $L = 71$. QK chạy 2 khối key (128 chu kỳ);
ở khối 1, cột $n = 0 \ldots 6$ hợp lệ.

### 4.8.3. PV

PV tính context của token $t$: với mỗi head, cộng V của mọi key, mỗi key nhân với
xác suất softmax của nó. Với mỗi token $t$, PV chạy một tile dài $L$ chu kỳ, mỗi
chu kỳ một key $l = 0 \ldots L - 1$:

- Hàng $m$ nhận toán hạng xác suất của head $m$ với key $l$.
- Cột $n$ của nhóm $g$ nhận $V_g[l, n]$.
- Sau $L$ chu kỳ, PE ở hàng $m$, cột $n$ có chiều $n$ của context của head $m$.
  Tile chứa trọn context của token $t$: 9 head, mỗi head 64 chiều.

Các trường hợp ở biên:

- Không có key bị che, vì $l$ chỉ chạy tới $L - 1 = p$.
- Khi $L < 64$, tile được kéo dài tới 64 chu kỳ bằng chu kỳ trống (mục 4.7.4).

**Điểm chắn giữa QK và PV.** Softmax cần max của cả hàng điểm. Vì vậy PV của
token $t$ chỉ bắt đầu khi khối chuyển điểm đã có toán hạng xác suất, tức sau khi
điểm của mọi khối key của token $t$ đã xả xong và đã có max của từng hàng. Thứ
tự giữa tile QK và PV của các token do bộ điều phối đặt
([mục 7.1](07-lich-thuc-thi.md)). Matmul engine nhận mọi thứ tự thỏa mục 4.7.4,
ví dụ QK của token $t + 1$ chạy trước PV của token $t$ để mảng không ngồi chờ.

### 4.8.4. LM head

LM head tính logits cho đúng một token: token cuối của lượt, cả khi prefill.
Nó là một Linear rất lớn với $n_{out} = 49.152$, chạy ở chế độ tách.

- W là bộ mã dùng chung với embedding. Tile $j$ là các hàng từ vựng
  $64j \ldots 64j + 63$; $K = 576$.
- Có 768 tile, chia thành 256 vòng; vòng $p$ cho nhóm $g$ tile $j_g = 3p + g$.
- Đầu vào là đầu ra final RMSNorm của token cuối, ở dạng A12.
- Mỗi vòng xả $3 \times 64$ tổng, ở hàng 0, 3, 6.

### 4.8.5. Chọn chế độ theo $T$

Chế độ được chọn một lần cho cả phép, theo $T$ của lượt.

| Phép | $T \le 3$ | $T \ge 4$ |
|---|---|---|
| Linear | Tách, hàng $r < T$ | Chung |
| QK, PV | Tách, từng token | Tách, từng token |
| LM head | Tách, 1 token | Tách, 1 token |

: Chế độ theo $T$.

Lý do ngưỡng 3:

- Chế độ tách chứa tối đa $R = 3$ token mà không phải đọc lại W, vì mỗi nhóm chỉ
  có 3 hàng.
- Với $4 \le T \le 9$, chế độ tách phải đọc W ít nhất hai lần, nên dùng chế độ
  chung.
- Với $T \le 9$, chế độ chung chỉ có một khối token và dùng 64 byte trọng số mỗi
  chu kỳ. Con số này gần mức DDR cấp (44,7–57,7 byte mỗi chu kỳ). Linear vì vậy
  chạy bằng tốc độ DDR mà không còn dư để đuổi kịp sau các lúc mảng chờ.
- Chế độ tách dùng tới 192 byte mỗi chu kỳ, gấp hơn 3 lần DDR, nên đuổi kịp
  được. Vì vậy với $T \le 3$, chế độ tách nhanh hơn.

## 4.9. Số chu kỳ và throughput

Số chu kỳ dưới đây là số chu kỳ phát toán hạng của mảng, ở 300 MHz. Chưa tính:

- Độ trễ $D$ và 64 chu kỳ xả của tile cuối mỗi phép.
- Chu kỳ kết thúc, một chu kỳ mỗi phép (mục 4.3.2).
- Thời gian chờ rỗi khi đổi chế độ (mục 4.4.5).
- Điểm chắn giữa các phép, và thời gian chờ khối hậu xử lý.

| Phép | Số chu kỳ | Giải thích |
|---|---|---|
| Một tile Linear, LM head | $K$ (576; down 1.536) | Mỗi chu kỳ một kênh vào |
| Linear, chế độ chung | $\lceil T/9 \rceil \cdot (n_{out}/64) \cdot K$ | Mỗi tile chạy cho mọi khối token |
| Linear, chế độ tách | $(n_{out}/64/3) \cdot K$ | Mỗi vòng 3 tile |
| QK, token có $L$ key | $64 \lceil L/64 \rceil$ | Mỗi khối key 64 chu kỳ |
| PV, token có $L$ key | $\max(L, 64)$ | Tile ngắn được kéo dài tới 64 chu kỳ |
| LM head | $256 \cdot 576$ = 147.456 | 256 vòng |

: Số chu kỳ theo phép.

**Prefill, $T = 512$, $L_{prev} = 0$** (ước tính):

| Thành phần | Số chu kỳ | Thời gian |
|---|---|---|
| Linear của 30 layer | $30 \cdot 57 \cdot 55.296$ = 94.556.160 | 315,2 ms |
| QK và PV của 30 layer | 8.424.000 | 28,1 ms |
| LM head | Đọc 28,3 MB trọng số từ DDR | 1,6–2,1 ms |
| Tổng | | 344,9–345,4 ms |

: Prefill 512 token. QK và PV gồm 2.016 chu kỳ mỗi layer kéo dài tile PV có
$L < 64$.

Khi nào prefill bị DDR giới hạn:

- Mỗi tile Linear ở chế độ chung dài $\lceil T/9 \rceil \cdot K$ chu kỳ và cần
  $64K$ byte trọng số. DDR cấp $B$ byte mỗi chu kỳ, nên đọc tile mất $64K/B$ chu
  kỳ. Linear bị tính toán giới hạn khi $\lceil T/9 \rceil \cdot K \ge 64K/B$.
- Với $B$ = 44,7–57,7, điều kiện này đúng khi $T \ge 10$.
- Với $T \ge 10$, nạp tile kế từ DDR mất tối đa $36.864 / 44{,}7 \approx 825$
  chu kỳ (tile down: 2.201), luôn ngắn hơn tile đang chạy ($\ge 2K$). Vì vậy
  prefill không phải chờ DDR, trừ tile đầu của mỗi layer.

**Decode, một token** (ước tính):

| Thành phần | Mỗi layer | 30 layer |
|---|---|---|
| Linear, chế độ tách | $(5 + 3 + 16) \cdot 576 + 3 \cdot 1.536$ = 18.432 chu kỳ | 1,84 ms |
| Đọc W của layer từ DDR | 3.538.944 byte: 61.369–79.230 chu kỳ | 6,1–7,9 ms |
| QK và PV, $L = 512$ | $512 + 512$ = 1.024 chu kỳ | 0,10 ms |
| LM head | 147.456 chu kỳ mảng; DDR 1,6–2,1 ms | 1,6–2,1 ms |
| Đọc hệ số từ DDR | Khối hệ số layer 36.864 byte; hệ số LM head 196.608 byte mỗi token | 0,08–0,10 ms |
| Tổng (DDR giới hạn) | | 7,8–10,1 ms |

: Decode một token. Tổng bằng 135.783.040 byte đọc từ DDR (trọng số, hệ số và
hàng embedding, [mục 3.5](03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển)) chia băng
thông DDR 13,4–17,3 GB/s (S2).

Vì sao decode chỉ phụ thuộc DDR:

- Mảng tính Linear của một layer trong 18.432 chu kỳ, trong khi DDR cần ít nhất
  61.369 chu kỳ để cấp trọng số của layer đó. Mảng nhanh hơn DDR hơn 3 lần.
- Trong lúc mảng làm attention, chờ khối phi tuyến hoặc chờ rỗi, DDR vẫn đọc và
  dồn trọng số vào bộ đệm nạp trước. Sau đó mảng rút bộ đệm nhanh hơn DDR nạp.
- Điều này đúng khi tổng thời gian mảng không nhận trọng số trong một layer không
  quá khoảng 43.000 chu kỳ ($61.369 - 18.432$), và lượng trọng số dồn lại không
  vượt dung lượng bộ đệm nạp trước.
- Ví dụ: attention ở $L = 512$ dừng nhận trọng số 1.024 chu kỳ. DDR dồn tối đa
  $1.024 \cdot 57{,}7 \approx$ 59 KB vào bộ đệm nạp trước, nhỏ hơn 288 KiB. Sau
  đó mảng rút bộ đệm với tốc độ $192 - 57{,}7 \approx 134$ byte mỗi chu kỳ.

Cả hai kết quả nằm trong mục tiêu B0
([mục 0.4](00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt)). Prefill
dài hơn số 344 ms ở B0 khoảng 1,4 ms, do kéo dài tile PV ngắn và do LM head chờ
DDR. Mô hình chu kỳ đầy đủ, gồm điểm chắn và khối phi tuyến, ở
[mục 7.1](07-lich-thuc-thi.md).

## 4.10. Mặt tiếp giáp với các khối khác

| Mặt tiếp giáp | Dữ liệu | Bắt tay | Khi phía kia chưa sẵn sàng |
|---|---|---|---|
| Bộ điều phối → matmul engine | Mô tả phép | valid/ready | Matmul engine nhận mô tả kế sau chu kỳ kết thúc của phép trước |
| Matmul engine → bộ điều phối | Phép xong: mục cuối của phép đã vào FIFO xả | Xung 1 chu kỳ | Không có |
| Bộ đệm nạp trước → bộ cấp cạnh trên | 1 hoặc 3 luồng, mỗi luồng 512 bit | valid/ready mỗi luồng | Chu kỳ trống |
| KV cache → bộ cấp cạnh trên | 3 lần đọc 512 bit mỗi chu kỳ, một lần cho mỗi KV head | Độ trễ đọc cố định | Không có: KV cache không bị ghi trong lúc QK, PV |
| Bộ đệm activation → bộ cấp cạnh trái | 9 phần tử mỗi chu kỳ | valid/ready | Chu kỳ trống |
| Khối chuyển điểm → bộ cấp cạnh trái | 9 toán hạng xác suất mỗi chu kỳ | valid/ready | Chu kỳ trống |
| FIFO xả → khối hậu xử lý | Một mục xả (mục 4.7.3) | valid/ready | FIFO đầy dần; mảng dừng ở đầu tile kế (mục 4.7.4) |

: Mặt tiếp giáp của matmul engine.

- Bộ điều phối giao được phép kế trong lúc tile cuối của phép trước còn đang xả.
  Nếu phép kế đổi chế độ hoặc `row_en`, matmul engine tự chờ rỗi (mục 4.4.5).
- "Phép xong" chỉ nói mục xả cuối đã vào FIFO; kết quả lúc đó chưa chắc đã qua
  khối hậu xử lý.
- KV cache là cổng đọc bộ nhớ: đưa địa chỉ, dữ liệu về sau một số chu kỳ cố
  định.

Mô tả phép phải mang các thông tin sau:

| Thông tin | Ví dụ |
|---|---|
| Loại phép và chế độ | Linear chung, Linear tách, LM head, QK, PV |
| `row_en` của 9 hàng | Linear tách với $T = 1$: chỉ hàng 0, 3, 6 |
| $K$, số tile hoặc số vòng | Q chế độ chung: $K = 576$, 9 tile |
| $T$ và số khối token | $T = 512$: 57 khối, khối cuối 8 token |
| Token đang tính, $L$ | QK của token $t$: $L = L_{prev} + t + 1$ |
| Nguồn của hai bộ cấp | Tile W nào trong bộ đệm nạp trước; layer của KV cache |

: Nội dung của mô tả phép. Mã hóa theo mục Mở ở mục 4.7.3.
