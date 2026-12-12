---
trang_thai: nháp
ngay_chot:
---

# Phần 4. Matmul engine OS-G

## 4.1. Kích thước và tham số

### 4.1.1. Giá trị

Theo [tham số tổng hợp](01-tong-quan.md#131-tham-số-lúc-tổng-hợp),
mảng $M \times N = 9 \times 64$ dùng 576 DSP48E2. Mỗi PE giữ và cộng dồn
một kết quả tại chỗ tới khi xong (output-stationary).

### 4.1.2. Cột và head

$N = d_h = 64$. Mỗi tile Q hoặc K chứa trọn một head, dùng một scale
(numerical contract) và chứa đủ cặp RoPE $(j, j + 32)$. Mỗi hàng PV
trả đủ 64 chiều của một head.

### 4.1.3. Nhóm hàng

$G = n_{kv} = 3$ nhóm, mỗi nhóm $R = n_h/n_{kv} = 3$ hàng liền nhau.
Khi QK và PV, ba nhóm xử lý song song ba KV head. Nhóm $g$ dùng chung K
hoặc V của KV head $g$ cho ba query head, cộng PV qua mọi key tại nhóm đó.
Không có mạch cộng tổng con PV giữa các nhóm.

Với [SmolLM2-135M](01-tong-quan.md#132-tham-số-model), mọi Linear và LM head
đều có số đầu ra chia hết cho 64 và số tile chia hết cho 3.

### 4.1.4. Hệ quả

**Decode.** Bộ cấp cạnh trên phải cấp được $G \cdot N \cdot 8$ = 1.536 bit
(192 byte) mỗi chu kỳ. Tốc độ này ít nhất gấp ba băng thông DDR trong
[khoảng S3](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt).
Ở 300 MHz, DDR cấp 44,7–57,7 byte mỗi chu kỳ. Ở 250 MHz, cổng 512 bit
giới hạn ở 64 byte mỗi chu kỳ (16,0 GB/s).

**Prefill, chế độ chung.** Với $K$ tích mỗi kết quả và $n_{out}$ đầu ra
mỗi Linear, số chu kỳ phát toán hạng cho các Linear của decoder là

$$
n_L \left\lceil \frac{T}{M} \right\rceil \sum_{\text{Linear}} \frac{n_{out}}{64}\, K
= 30 \left\lceil \frac{T}{9} \right\rceil \cdot 55.296
$$

Trong đó $55.296 = (9 + 3 + 3 + 9 + 24 + 24) \cdot 576 + 9 \cdot 1.536$.
Ở 300 MHz, ước tính 237,8 ms với $T = 384$ và 315,2 ms với $T = 512$.
Tổng thời gian và các độ trễ chưa tính ở mục 4.9.

## 4.2. Cấu trúc mảng

### 4.2.1. Hàng, cột và nhóm

- Hàng được đánh số $m = 0 \ldots M - 1$. Hàng $m$ thuộc nhóm $g = \lfloor m / R
  \rfloor$ và là hàng $r = m - gR$ trong nhóm. Ví dụ hàng 4 là hàng 1 của nhóm 1.
- Cột được đánh số $n = 0 \ldots N - 1$.
- Mỗi hàng nhận activation riêng từ cạnh trái và phát tới mọi cột.
  Mỗi cột trong nhóm nhận trọng số chung cho ba hàng từ cạnh trên.
- Nhóm 0 luôn nhận luồng 0. Nhóm $g \ge 1$ chọn nguồn theo mục 4.2.2.

![Matmul engine. Nét đứt chỉ đường điều khiển. Kết quả từ cột 0 qua khâu nắn lệch và FIFO xả tới khối hậu xử lý.](figures/build/mm_engine.svg)

### 4.2.2. Hai chế độ

| Chế độ | Bộ chọn nhóm | Toán hạng trọng số |
|---|---|---|
| Chung | Lấy từ nhóm trên | Một luồng cho cả mảng, từ nhóm 0 |
| Tách | Lấy luồng riêng | Mỗi nhóm một luồng riêng |

: Hai chế độ của mảng.

Ba nhóm dùng cùng chế độ trong suốt một phép.

- **Tile đầu ra** thứ $j$ của một Linear là 64 phần tử đầu ra liền nhau
  $o = 64j \ldots 64j + 63$. Phần tử đầu ra $o$ được tính từ hàng $o$ của W.
- **Khối token** thứ $i$ là 9 token $9i \ldots 9i + 8$ của lượt.
- Trong QK, **khối key** thứ $b$ là 64 key $64b \ldots 64b + 63$.
- Query head $h$ dùng KV head $\lfloor h / 3 \rfloor$.
- Ở chế độ tách, một **vòng** là khoảng $K$ chu kỳ trong đó 3 nhóm tính 3 tile
  khác nhau.

| Phép | Chế độ | Hàng $m$ tính cho | Cột $n$ tính cho | Hàng dùng |
|---|---|---|---|---|
| Linear, $T \ge 4$ | Chung | Token $9i + m$ của khối token $i$ | Phần tử đầu ra $64j + n$ | Cả 9 hàng |
| Linear, $T \le 3$ | Tách | Hàng $r$ của nhóm $g$: token thứ $r$ của lượt | Phần tử đầu ra $64 j_g + n$; $j_g$ là tile của nhóm $g$ | Hàng $r < T$ của mỗi nhóm |
| LM head | Tách | Hàng $r = 0$ của nhóm $g$: token cuối của lượt | Phần tử đầu ra $64 j_g + n$ | Hàng $r = 0$ của mỗi nhóm |
| QK | Tách | Query head $h = 3g + r$ của token đang tính | Key $64b + n$ của khối key $b$ | Cả 9 hàng |
| PV | Tách | Query head $h = 3g + r$ của token đang tính | Chiều $n$ của head | Cả 9 hàng |

: Vai trò của hàng và cột. Linear khi decode là trường hợp $T = 1$.

### 4.2.3. Tắt hàng

Matmul engine đặt `row_en` của 9 hàng từ mô tả phép cùng lúc với chế độ,
giữ nguyên tới hết phép.

- Với `row_en = 0`, clock enable của mọi DSP48E2 và flip-flop trong hàng
  (kể cả thanh ghi đệm) bằng 0. Xung nhịp vẫn chạy. P không xác định và
  bit `drn_mask` của hàng bằng 0.
- Linear tách tắt hàng $r \ge T$ của mỗi nhóm. LM head chỉ bật hàng $r = 0$
  dù lượt có nhiều token. Với $T = 1$, cả hai tắt hàng 1, 2, 4, 5, 7, 8.
- Hàng thừa của khối token lẻ ở chế độ chung vẫn bật (mục 4.8.1).

## 4.3. PE

### 4.3.1. Cấu hình DSP48E2

Mỗi PE gồm một DSP48E2 nhân–cộng vào P và một thanh ghi đệm 32 bit
ngoài DSP (AMD UG579).

![Đường nhân–cộng và thanh ghi đệm của PE.](figures/build/mm_pe.svg)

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

Bộ cấp cạnh trái mở rộng dấu A12, Q8 và mở rộng bằng 0 cho P12 hoặc
giá trị mũ 8 bit. Độ rộng cổng B là 18 bit. Cận tổng khi xả ở
[mục 2.4](02-so-hoc.md#24-cộng-dồn).

### 4.3.2. Điều khiển và bắt đầu tile mới

Ba bit điều khiển đi cùng activation phải tới tầng cộng đúng chu kỳ có
tích tương ứng. Bộ điều khiển chỉ phát các tổ hợp sau.

| `acc` | `first` | `cap` | Tầng cộng | Thanh ghi đệm |
|---|---|---|---|---|
| 1 | 0 | 0 | $P \leftarrow P + \text{tích}$ | Đẩy |
| 0 | 0 | 0 | $P \leftarrow P$ | Đẩy |
| 1 | 1 | 0 | $P \leftarrow \text{tích}$ | Đẩy |
| 1 | 1 | 1 | $P \leftarrow \text{tích}$ | Nạp $P[31{:}0]$ cũ |
| 0 | 1 | 1 | $P \leftarrow 0$ | Nạp $P[31{:}0]$ cũ |

: Mã điều khiển của PE. "Đẩy" là nhận giá trị từ cột $n + 1$ (mục 4.7.1).

- `acc = 1` báo tích hợp lệ. Chu kỳ trống dùng dòng 2, giữ P.
- `first = 1` chọn $Z = 0$. Với tích đầu tile, P nhận tích ngay, không
  mất chu kỳ xóa P. Tile đầu của phép dùng `cap = 0`. Các tile sau
  dùng `cap = 1` để chép P cũ cùng cạnh lên.
- Sau toán hạng cuối của phép, phát thêm **chu kỳ kết thúc** (dòng cuối)
  để chép tổng cuối và đưa P về 0.

Chỉ `acc` và `first` vào OPMODE 9 bit. `cap` điều khiển thanh ghi đệm.

| Bit OPMODE | Bộ chọn | Giá trị |
|---|---|---|
| [1:0] | X | `01` (M) khi `acc = 1`; `00` (0) khi `acc = 0` |
| [3:2] | Y | Như X |
| [6:4] | Z | `010` (P) khi `first = 0`; `000` (0) khi `first = 1` |
| [8:7] | W | `00` (0) |

: Mã OPMODE của PE: $\{00,\ 0,\ \overline{first},\ 0,\ 0,\ acc,\ 0,\ acc\}$ (AMD UG579).

### 4.3.3. Thanh ghi đệm

Khi `row_en = 1`, thanh ghi đệm nạp ở mọi cạnh lên `clk`. Không có reset
hay clock enable khác. Bộ chọn 2 ngả 32 bit lấy $P[31{:}0]$ cũ nếu
`cap = 1`. Nếu `cap = 0`, lấy thanh ghi đệm của cột $n + 1$ (cột 63 nhận 0).
Cả mảng dùng $576 \times 32$ = 18.432 flip-flop và một bộ chọn mỗi PE.

## 4.4. Truyền dữ liệu và cách dừng

### 4.4.1. Đường activation

Mỗi hàng có một **cây phát chung**. Đó là một cây thanh ghi đưa toán hạng
activation, cùng ba bit điều khiển `acc`, `first`, `cap` (mục 4.3.2), từ bộ cấp
cạnh trái tới cổng B của cả 64 DSP trong hàng.

- Cây có `A_TREE_LAT` = 1 tầng thanh ghi: thanh ghi ra của bộ cấp lái 8 thanh
  ghi lá, mỗi thanh ghi lá lái 8 cổng B. Mỗi thanh ghi lái tối đa 8 điểm.
- Cả mảng dùng 1.512 flip-flop cho cây phát chung một tầng.

### 4.4.2. Đường trọng số và bộ chọn nhóm

Mỗi nhóm có một thanh ghi đầu nhóm 512 bit. Byte $n$ lái cổng A của
ba DSP ở cột $n$ trong cùng chu kỳ. Nguồn ghi theo mục 4.2.2.

- Chế độ chung truyền từ thanh ghi nhóm $g - 1$ sang nhóm $g$ trong một chu kỳ.
- Chế độ tách dùng bộ cấp cạnh trên để trễ luồng $g$ thêm $g$ chu kỳ.

### 4.4.3. Thời điểm

1. Trong mỗi nhóm, cả 3 hàng và 64 cột nhận cặp toán hạng cùng chỉ số $k$
   trong cùng chu kỳ, bắt đầu và kết thúc tile cùng lúc.
2. Ở cả hai chế độ, nhóm $g$ nhận trọng số muộn $g$ chu kỳ so với nhóm 0.
   Bộ cấp cạnh trái trễ activation và ba bit điều khiển tương ứng $g$ chu kỳ.
3. Tại nhóm 0, từ đầu ra bộ cấp đến AREG có 2 tầng (thanh ghi đầu nhóm,
   AREG), đến BREG có `A_TREE_LAT` + 1 tầng. Để AREG và BREG nạp cùng lúc,
   bộ cấp cạnh trên phát sau cạnh trái `A_TREE_LAT` − 1 chu kỳ (mặc định 0).
4. Ba bit điều khiển đến lá cùng activation. Tại lá, trễ `acc`, `first`
   thêm 1 tầng để OPMODEREG nạp cùng MREG. Trễ `cap` thêm 2 tầng để
   thanh ghi đệm nạp cùng PREG.

Từ khi bộ cấp cạnh trái phát tới khi P của nhóm 0 chứa tích mất
$D$ = `A_TREE_LAT` + 3 = 4 chu kỳ (cây, BREG, MREG, PREG).
Với nhóm $g$ là $D + g$.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|---|---|---|---|
| `A_TREE_LAT` | Số tầng thanh ghi của cây phát chung | 1 | $\ge 1$ |
| `DRN_FIFO_DEPTH` | Số mục của FIFO xả (mục 4.7.2) | 128 | $\ge 64$, lũy thừa của 2 |

: Tham số lúc tổng hợp của matmul engine.

### 4.4.4. Cách dừng

Mỗi chu kỳ, bộ điều khiển trong matmul engine cho cả hai bộ cấp cùng phát
một cặp toán hạng hoặc cùng chèn chu kỳ trống. Có hai trường hợp phải chèn.

- Một nguồn ở bất kỳ cạnh nào chưa có dữ liệu cho $k$ kế tiếp.
- Sắp phát đầu tile với `cap = 1` nhưng chưa đủ điều kiện ở mục 4.7.4.

Ở chế độ tách, cả ba nhóm cùng tiến theo $k$. Thiếu một luồng thì cả mảng
chèn chu kỳ trống. `acc = 0` đi qua cây cùng dữ liệu. Không dừng cây,
thanh ghi đầu nhóm hay chuỗi đệm. Toán hạng đã phát vẫn đi tiếp và được cộng.

### 4.4.5. Đổi phép và đổi chế độ

Mỗi mô tả phép ứng với một lần chạy, như Linear Q của một layer hay QK
của một token. Sau chu kỳ kết thúc ở mục 4.3.2 có hai trường hợp.

- Nếu giữ chế độ và `row_en`, mảng phát toán hạng đầu của phép kế ngay
  chu kỳ kế tiếp nếu không phải chèn chu kỳ trống theo mục 4.4.4.
- Chỉ đổi chế độ hoặc `row_en` khi mảng **rỗi**, tức khi không còn toán
  hạng trong mảng và mọi thanh ghi đệm đã đẩy hết kết quả vào FIFO xả.
  Từ chu kỳ kết thúc đến khi rỗi mất $D + 2 + 64 + 2$ = 72 chu kỳ,
  gồm $D + 2$ tới P nhóm 2, 64 để xả và 2 để nắn lệch.

Khi chuyển giữa Linear và attention, chỉ đổi chế độ, `row_en` và nguồn
hai bộ cấp. Bộ cấp và khối hậu xử lý diễn giải chỉ số hàng theo phép.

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

- Duyệt $k$ tăng từ 0 theo thứ tự kênh gốc, kể cả O. Bộ cấp không nhân
  hệ số cho Linear và LM head vì [đầu vào đã là A12](02-so-hoc.md#22-biểu-diễn-số).
- Với Linear tách, làn $r$ tính một lần cho token $r$ rồi cấp cho các hàng
  $r$, $3+r$, $6+r$. Mỗi hàng $m$ có thanh ghi gốc riêng. Bộ chọn trước
  thanh ghi lấy làn $m$ cho Linear chung, làn $m \bmod 3$ cho Linear tách.
  Mỗi làn lái tối đa ba thanh ghi gốc. Khi QK hoặc PV, mỗi hàng nhận
  toán hạng của chính head $m$ theo bảng trên.
- [Bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation) trả
  9 phần tử theo thứ tự làn trong một chu kỳ, không xung đột cổng.
  Linear chung đọc 9 token cùng kênh, QK đọc 9 head cùng chiều.

> **Mở:** Toán hạng xác suất của PV là P12 hay giá trị mũ $E$, và khối chuyển
> điểm sang toán hạng này (đoạn Attention).

> **Mở:** RMSNorm trên đường cấp, nếu đoạn RMSNorm và residual chọn gộp
> RMSNorm vào đường cấp (đoạn RMSNorm và residual).

## 4.6. Bộ cấp cạnh trên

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

Mỗi luồng đọc 64 byte liền nhau theo [bố trí W](03-du-lieu-bo-nho.md#313-trọng-số-decoder)
hoặc [KV cache](03-du-lieu-bo-nho.md#324-kv-cache). Ở chế độ chung, đọc
lại tile $j$ từ bộ đệm $\lceil T/9 \rceil$ lần liên tiếp, mỗi khối token một lần.

### 4.6.2. Cột key không hợp lệ

Trong khối key cuối của QK, bộ cấp thay dữ liệu KV bằng 0 ở cột
$64b + n \ge L$. Điểm ở cột bị che bằng 0. Khối hậu xử lý phải loại
cột đó khỏi softmax theo $L$.

## 4.7. Xả kết quả

### 4.7.1. Chuỗi xả theo cột

Tại cạnh lên `cap = 1`, các hàng đang bật trong nhóm nạp tổng cũ vào
chuỗi 64 thanh ghi đệm (mục 4.3.3). Đầu ra cột 0 là **làn xả**.
Ở chu kỳ $c = 0 \ldots 63$ tính từ lúc nạp, làn $m$ xuất kết quả
$(m,c)$ của tile. Chuỗi dịch về cột 0 mỗi chu kỳ trong khi PE tính tile kế.

### 4.7.2. Nắn lệch và FIFO xả

Trễ các làn của nhóm $g$ thêm $2-g$ chu kỳ để 9 kết quả cùng cột ra cùng
lúc. Khâu này dùng $3 \cdot 2 + 3 \cdot 1 = 9$ thanh ghi 32 bit.

Mỗi chu kỳ có kết quả, ghi một mục vào FIFO `DRN_FIFO_DEPTH` mục.
FIFO giữ kết quả tới khi khối hậu xử lý nhận bằng
[valid/ready](00-ranh-gioi.md#021-quy-tắc-chung).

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
- Dùng nhãn và `drn_col` để xác định phần tử theo bảng ở mục 4.2.2,
  thay $n$ bằng $c$ và $j_g$ bằng $3p + g$. Ví dụ, Linear chung xả
  $Y[9i + m,\ 64j + c]$. Linear tách xả token $r$ ở kênh $64(3p + g) + c$,
  với $m = 3g + r$.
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

Số chỗ có thể dùng bằng số mục trống trừ số đã giữ. Chuỗi đệm không dừng
giữa 64 lần đẩy. Nếu thiếu chỗ, mảng chờ ở đầu tile kế, kết quả không đổi.

Linear (576 hoặc 1.536 chu kỳ) và QK (64 chu kỳ) luôn đủ khoảng cách.
QK chạy liên tục cần hậu xử lý nhận 9 kết quả mỗi chu kỳ.
Với PV có $L < 64$, chèn chu kỳ trống cho đủ 64 chu kỳ.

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

![Linear chung. Mỗi byte trọng số dùng cho tối đa 9 token trong cùng chu kỳ.](figures/build/mm_linear_prefill.svg)

Sau $K$ chu kỳ phát toán hạng, PE $(m,n)$ giữ $Y[9i + m,\ 64j + n]$.

![Thứ tự đọc tile W. Giữ tile hiện tại cho mọi khối token trong khi nạp tile kế. Mỗi tile chỉ đọc từ DDR một lần mỗi layer.](figures/build/mm_linear_order.svg)

- **Khối token lẻ.** Khi $T$ không chia hết cho 9, khối cuối có
  $T - 9(\lceil T/9 \rceil - 1)$ token.
  - Hàng thừa nhận toán hạng 0 và có `drn_mask = 0`.
  - Khối lẻ vẫn tốn đủ $K$ chu kỳ.
  - Ví dụ $T = 512$: 56 khối đủ và một khối 8 token.

**Chế độ tách ($T \le 3$).** Mỗi vòng $p$, nhóm $g$ tính tile $j_g = 3p + g$ của
cùng một Linear. Hàng $r$ của nhóm $g$ là token thứ $r$ của lượt.

![Linear tách với $T = 1$. Chỉ hàng đầu mỗi nhóm hoạt động.](figures/build/mm_linear_decode.svg)

- Một vòng dài $K$ chu kỳ và cho $3 \times 64$ đầu ra của mỗi token.
- Mọi Linear có số tile chia hết cho 3 (mục 4.1.3). Vì vậy một vòng chỉ chứa tile
  của một Linear, và không nhóm nào ngồi không. Số vòng mỗi layer: Q 3, K 1, V 1,
  O 3, gate 8, up 8, down 3, tổng 27.

Q/K/V dùng chung đầu vào và chạy liền nhau. Tính Q từ tile 0 đến 8,
rồi K, rồi V. O đọc context theo thứ tự $k = 64h + d$.
Không xếp lại cột của $W_O$.

**Gate và up** dùng chung đầu vào, xen kẽ theo cặp cùng chỉ số.

- **Chế độ chung:** gate tile $j$ (mọi khối token), rồi up tile $j$, rồi gate tile
  $j + 1$, …, tới up tile 23.
- **Chế độ tách:** vòng gate $p$ (tile $3p \ldots 3p + 2$), rồi vòng up $p$, rồi
  vòng gate $p + 1$, …, tới vòng up 7. Mỗi vòng vẫn chỉ chứa tile của một Linear.

Khối hậu xử lý giữ kết quả gate theo thứ tự xả và nhân với up cùng token,
cùng kênh, cùng thứ tự. Cần giữ $T \times 64$ giá trị ở chế độ chung
hoặc $3 \times 64 \times T$ ở chế độ tách.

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

![Attention ở chế độ tách. Mỗi nhóm dùng một KV head cho ba query head của cùng token.](figures/build/mm_attention_decode.svg)

- Bỏ khối hoàn toàn sau $p$. Chỉ khối cuối có thể cần che cột (mục 4.6.2).
- Với $L_{prev} > 0$, chỉ $p$ và $L$ dời đi $L_{prev}$.
- Linear K và V phải hoàn tất cho cả lượt và
  [ghi xong KV](03-du-lieu-bo-nho.md#324-kv-cache) trước QK của token đầu.

Ví dụ: $L_{prev} = 0$, $t = 70$ cho $L = 71$. QK chạy 2 khối key (128 chu kỳ);
ở khối 1, cột $n = 0 \ldots 6$ hợp lệ.

### 4.8.3. PV

Mỗi token $t$ dùng một tile. Mỗi hàng cộng dồn tích của V và toán hạng xác suất
cho $L$ key hợp lệ, mỗi chu kỳ một key $l = 0 \ldots L - 1$.

- Hàng $m$ nhận toán hạng xác suất của head $m$ với key $l$.
- Cột $n$ của nhóm $g$ nhận $V_g[l, n]$.
- Sau $L$ chu kỳ, PE ở hàng $m$, cột $n$ có chiều $n$ của context của head $m$.
  Tile chứa trọn context của token $t$: 9 head, mỗi head 64 chiều.

Nếu $L < 64$, kéo dài tile bằng chu kỳ trống theo mục 4.7.4.

**Điểm chắn.** PV của token $t$ chỉ bắt đầu khi QK đã xả mọi khối key của
$t$, đã có max từng hàng và khối chuyển điểm đã có toán hạng xác suất.
[Bộ điều phối](07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc) được xếp các
token theo mọi thứ tự thỏa điểm chắn và mục 4.7.4, chẳng hạn chạy QK
của $t+1$ trước PV của $t$.

### 4.8.4. LM head

LM head tính logits cho đúng một token: token cuối của lượt, cả khi prefill.
Nó là một Linear rất lớn với $n_{out} = 49.152$, chạy ở chế độ tách.

- W là bộ mã dùng chung với embedding. Tile $j$ là các hàng từ vựng
  $64j \ldots 64j + 63$; $K = 576$.
- Có 768 tile, chia thành 256 vòng; vòng $p$ cho nhóm $g$ tile $j_g = 3p + g$.
- Đầu vào là đầu ra final RMSNorm của token cuối, ở dạng A12.
- Mỗi vòng xả $3 \times 64$ tổng, ở hàng 0, 3, 6.

### 4.8.5. Chọn chế độ theo $T$

Chọn một lần theo bảng ở mục 4.2.2. Chỉ Linear đổi chế độ khi $T$ đi
từ 3 lên 4. QK, PV và LM head luôn dùng chế độ tách.

## 4.9. Số chu kỳ và throughput

Các ước tính ở 300 MHz chỉ tính chu kỳ phát toán hạng. Các khoản sau chưa được tính.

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

Ước tính decode giả định DDR vẫn nạp W trong lúc mảng làm attention,
chờ khối phi tuyến hoặc chờ rỗi. Mỗi layer phải thỏa cả hai điều kiện.

- Thời gian không nhận W không quá khoảng 43.000 chu kỳ ($61.369 - 18.432$).
- Lượng W dồn lại không vượt dung lượng bộ đệm nạp trước. Ví dụ attention
  ở $L = 512$ tích tối đa $1.024 \cdot 57{,}7 \approx$ 59 KB. Sau đó
  mảng rút ròng $192 - 57{,}7 \approx 134$ byte mỗi chu kỳ.

So với [B0](00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt),
prefill tăng tối đa khoảng 1,4 ms do kéo dài tile PV ngắn và LM head chờ DDR.
[Mục 7.1](07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc) còn phải tính điểm
chắn và khối phi tuyến.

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

| Thông tin | Ví dụ |
|---|---|
| Loại phép và chế độ | Linear chung, Linear tách, LM head, QK, PV |
| `row_en` của 9 hàng | Linear tách với $T = 1$: chỉ hàng 0, 3, 6 |
| $K$, số tile hoặc số vòng | Q chế độ chung: $K = 576$, 9 tile |
| $T$ và số khối token | $T = 512$: 57 khối, khối cuối 8 token |
| Token đang tính, $L$ | QK của token $t$: $L = L_{prev} + t + 1$ |
| Nguồn của hai bộ cấp | Tile W nào trong bộ đệm nạp trước; layer của KV cache |

: Nội dung của mô tả phép. Mã hóa theo mục Mở ở mục 4.7.3.
