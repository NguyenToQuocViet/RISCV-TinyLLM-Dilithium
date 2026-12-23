---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 4. Matmul engine OS-G

## 4.1. Kích thước và tham số

### 4.1.1. Giá trị

**DR-04-01** Theo [tham số lúc tổng hợp](01-tong-quan.md#131-tham-số-lúc-tổng-hợp), mảng MAC
có $M \times N = 9 \times 64$ PE (processing element), dùng 576 DSP48E2. Mảng
tính theo kiểu output-stationary: mỗi PE giữ một phần tử kết quả và cộng dồn tại
chỗ cho tới khi tính xong.

### 4.1.2. Cột và head

**DR-04-02** Số cột $N$ bằng $d_h = 64$. Vì vậy mỗi tile Q hoặc K chứa trọn một head, dùng
chung một scale (numerical contract) và chứa đủ các cặp chiều RoPE
$(j, j + 32)$. Nhờ hàng của W đã được hoán vị, hai chiều của một cặp ra ở hai
cột liền nhau. Ở PV, mỗi hàng của mảng trả đủ 64 chiều của một head.

### 4.1.3. Nhóm hàng

**DR-04-03** Mảng có $G = n_{kv} = 3$ nhóm, mỗi nhóm gồm $R = n_h/n_{kv} = 3$ hàng liền nhau.
Khi chạy QK và PV, ba nhóm xử lý song song ba KV head. Nhóm $g$ dùng K hoặc V
của KV head $g$ cho cả ba query head của nhóm, và cộng dồn PV qua mọi key ngay
trong nhóm đó. Vì vậy không cần mạch cộng tổng con PV giữa các nhóm.

Với [SmolLM2-135M](01-tong-quan.md#132-tham-số-model), mọi Linear và LM head
đều có số đầu ra chia hết cho 64 và số tile chia hết cho 3.

### 4.1.4. Hệ quả

**DR-04-04** **Decode.** Bộ cấp trọng số phải cấp được $G \cdot N \cdot 8$ = 1.536 bit (192
byte) mỗi chu kỳ. Tốc độ này gấp ít nhất ba lần băng thông DDR trong
[khoảng S3](00-ranh-gioi.md#03-giả-định-hệ-thống): ở 300 MHz, DDR cấp 44,7–57,7
byte mỗi chu kỳ; ở 250 MHz, cổng 512 bit giới hạn ở 64 byte mỗi chu kỳ (16,0
GB/s).

**Prefill với $T\ge4$.** Gọi $I=\lceil T/9\rceil$ là số khối token. Ở mỗi layer
trước layer cuối, mảng phát toán hạng của các Linear trong $55.296I$ chu kỳ, với
$55.296=(9+3+3+9+24+24)\cdot576+9\cdot1.536$. Ở layer cuối, chỉ K và V còn chạy
đủ $I$ khối token; các Linear khác chạy ở chế độ tách, chỉ cho token cuối. Tổng
số chu kỳ phát của các Linear trong decoder là

$$
(n_L-1)\cdot55.296I+3.456I+17.280.
$$

Trong đó $3.456=6\cdot576$ là phần của K và V, còn $17.280=(55.296-3.456)/3$ là
phần của các Linear khác. Với $T=512$, tổng là 91.618.560 chu kỳ. Tổng này không
gồm LM head, attention, chu kỳ kết thúc và các khoảng chờ.

## 4.2. Cấu trúc mảng

### 4.2.1. Hàng, cột và nhóm

- **DR-04-05** Hàng được đánh số $m = 0 \ldots M - 1$. Hàng $m$ thuộc nhóm $g = \lfloor m / R
  \rfloor$ và là hàng $r = m - gR$ trong nhóm. Ví dụ hàng 4 là hàng 1 của nhóm 1.
- Cột được đánh số $n = 0 \ldots N - 1$.
- Mỗi hàng nhận một toán hạng activation riêng từ phía trái của mảng và
  broadcast toán hạng này tới mọi cột của hàng. Trong mỗi nhóm, mỗi cột nhận một
  trọng số từ phía trên của mảng và dùng chung trọng số này cho cả ba hàng của
  nhóm.
- Nhóm 0 luôn nhận luồng trọng số 0. Nhóm $g \ge 1$ chọn nguồn trọng số theo chế
  độ của phép.

![Matmul engine. Nét đứt chỉ đường điều khiển. Kết quả drain qua khâu deskew và FIFO drain tới khối hậu xử lý.](figures/build/mm_engine.svg)

### 4.2.2. Hai chế độ

| Chế độ | Bộ chọn nhóm | Toán hạng trọng số |
|---|---|---|
| Chung (shared) | Lấy từ nhóm trên | Một luồng cho cả mảng, từ nhóm 0 |
| Tách (split) | Lấy luồng riêng | Mỗi nhóm một luồng riêng |

: Hai chế độ của mảng.

**DR-04-06** Ba nhóm dùng cùng chế độ trong suốt một phép.

- **Tile đầu ra** thứ $j$ của một Linear là 64 phần tử đầu ra liền nhau
  $o = 64j \ldots 64j + 63$. Phần tử đầu ra $o$ được tính từ hàng $o$ của W.
- **Khối token** thứ $i$ là 9 token $9i \ldots 9i + 8$ của lượt.
- Trong QK, **khối key** thứ $b$ là 64 key $64b \ldots 64b + 63$.
- Query head $h$ dùng KV head $\lfloor h / 3 \rfloor$.
- Ở Linear chế độ tách và LM head, một **vòng** gồm $K$ bước phát; trong một
  vòng, ba nhóm tính ba tile khác nhau.

Trong bảng dưới đây, $C$ là số token của phép và $t_0$ là token đầu của phép.

| Phép | Chế độ | Hàng $m$ tính cho | Cột $n$ tính cho | Hàng dùng |
|------|----|--------------|------------|--------|
| Linear, $C\ge4$ | Chung | Token $9i+m$ của khối $i$ | Kênh $64j+n$ | Cả 9 hàng |
| Linear, $C\le3$ | Tách | Hàng $r$ của nhóm $g$ xử lý token $t_0+r$ | Kênh $64j_g+n$, $j_g$ là tile của nhóm $g$ | Hàng $r<C$ của mỗi nhóm |
| LM head | Tách | Hàng $r = 0$ của nhóm $g$: token cuối của lượt | Phần tử đầu ra $64 j_g + n$ | Hàng $r = 0$ của mỗi nhóm |
| QK | Tách | Query head $h = 3g + r$ của token đang tính | Key $64b + n$ của khối key $b$ | Cả 9 hàng |
| PV | Tách | Query head $h = 3g + r$ của token đang tính | Chiều $n$ của head | Cả 9 hàng |

: **DR-04-07** Vai trò của hàng và cột. Linear khi decode là trường hợp $T = 1$.

### 4.2.3. Tắt hàng

**DR-04-08** Khi bắt đầu một phép, matmul engine đặt `row_en` của 9 hàng theo descriptor của
phép, cùng lúc với chế độ, rồi giữ nguyên cho tới hết phép.

- Hàng có `row_en = 0` bị tắt clock enable của thanh ghi dữ liệu và của DSP. Khi
  đó giá trị P của hàng không xác định và `drn_mask` của hàng bằng 0. Các bit valid của hàng vẫn phải nhận reset và `kill`.
- Linear tách tắt các hàng $r\ge C$ của mỗi nhóm. LM head chỉ bật hàng $r=0$ của
  mỗi nhóm, kể cả khi lượt có nhiều token. Với $T = 1$, cả hai loại phép đều tắt
  hàng 1, 2, 4, 5, 7, 8.
- Ở chế độ chung, các hàng thừa của khối token lẻ (khối có ít hơn 9 token) vẫn
  được bật.

## 4.3. PE

### 4.3.1. Cấu hình DSP48E2

**DR-04-09** Mỗi PE gồm một DSP48E2 nhân rồi cộng dồn vào thanh ghi P, và một thanh ghi drain
30 bit nằm ngoài DSP (AMD UG579).

![Đường MAC và thanh ghi drain của PE.](figures/build/mm_pe.svg)

| Cổng, thuộc tính | Giá trị | Ghi chú |
|--------|-------------------|-----------------|
| A (30 bit, bộ nhân dùng 27 bit) | Trọng số W8, K8 hoặc V8, mở rộng dấu lên 30 bit | `AREG = 1`; `INMODE = 00000`: không dùng bộ cộng trước |
| B (18 bit) | Toán hạng activation, mở rộng lên 18 bit | `BREG = 1` |
| Bộ nhân | $27 \times 18$ signed | `MREG = 1` |
| Bộ cộng | $Z + X + Y$: $X$ và $Y$ cùng lấy tích từ M (M chia tích ra làm hai phần) hoặc cùng bằng 0; $Z$ lấy P hoặc 0 | `ALUMODE = 0000` |
| P | 48 bit | `PREG = 1`; nạp 30 bit thấp |
| OPMODE | Từ `acc`, `first` | `OPMODEREG = 1` |
| Clock enable, reset | CE của A2, B2 bật khi nạp toán hạng của một tích; CE của M bật cùng `acc`; CE của P bật khi có tích hoặc cần xóa P; CE của thanh ghi điều khiển luôn bật. Hàng tắt không nhận bit điều khiển nào, nên CE dữ liệu của nó bằng 0. CE của A1, B1 và các CE không dùng khác nối 0 | Mọi RST nối 0. Tắt các thanh ghi C, D, AD, INMODE, ALUMODE, CARRYIN, CARRYINSEL |
| Đường vào | `A_INPUT` và `B_INPUT` là `DIRECT`, `ACASCREG=BCASCREG=1` | `USE_MULT=MULTIPLY`, `USE_SIMD=ONE48`. Các đầu vào cascade, C, D, carry và chọn carry nối 0 |

: Cấu hình DSP48E2 của PE.

**DR-04-10** Cây broadcast mang toán hạng S12: A12 giữ nguyên, Q8 được mở rộng dấu, còn $E$
(U8) được thêm các bit 0 ở đầu. Tại thanh ghi lá (tầng cuối của cây), toán hạng
S12 được mở rộng dấu lên 18 bit trước khi vào cổng B.

### 4.3.2. Điều khiển và bắt đầu tile mới

**DR-04-11** Ba bit điều khiển `acc`, `first`, `cap` đi cùng activation và phải tới tầng cộng
đúng chu kỳ có tích tương ứng. Bộ điều khiển chỉ phát các tổ hợp sau.

| `acc` | `first` | `cap` | Tầng cộng | Thanh ghi drain |
|---|---|---|---|---|
| 1 | 0 | 0 | $P \leftarrow P + \text{tích}$ | Giữ |
| 0 | 0 | 0 | $P \leftarrow P$ | Giữ |
| 1 | 1 | 0 | $P \leftarrow \text{tích}$ | Giữ |
| 1 | 1 | 1 | $P \leftarrow \text{tích}$ | Nạp $P[29{:}0]$ cũ |
| 0 | 1 | 1 | $P \leftarrow 0$ | Nạp $P[29{:}0]$ cũ |

: Mã điều khiển của PE.

- `acc = 1` báo tích hợp lệ. Chu kỳ trống (bubble, chu kỳ không phát toán hạng)
  dùng dòng 2 của bảng, nên P giữ nguyên tổng.
- `first = 1` chọn $Z = 0$. Khi có tích đầu tile, P nhận thẳng tích đó, nên
  không mất một chu kỳ để xóa P. Tile đầu của phép dùng `cap = 0`. Các tile sau
  dùng `cap = 1` để chép tổng cũ trong P vào thanh ghi drain ở cùng cạnh.
- **DR-04-12** Sau toán hạng cuối của phép, bộ điều khiển phát thêm một **chu kỳ kết thúc**
  (dòng cuối của bảng) để chép tổng của tile cuối vào thanh ghi drain và đưa P về 0.

**DR-04-13** `acc` và `first` được giải mã thành OPMODE 9 bit. `cap` chỉ điều khiển thanh ghi drain.

| Bit OPMODE | Bộ chọn | Giá trị |
|---|---|---|
| [1:0] | X | `01` (M) khi `acc = 1`; `00` (0) khi `acc = 0` |
| [3:2] | Y | Như X |
| [6:4] | Z | `010` (P) khi `first = 0`; `000` (0) khi `first = 1` |
| [8:7] | W | `00` (0) |

: Mã OPMODE của PE: $\{00,\ 0,\ \overline{first},\ 0,\ 0,\ acc,\ 0,\ acc\}$ (AMD UG579).

### 4.3.3. Thanh ghi drain

**DR-04-14** Tại một hàng đang bật, khi `cap` hợp lệ, cả 64 cột đồng thời nạp giá trị cũ
$P[29{:}0]$ vào thanh ghi drain. Thanh ghi drain giữ nguyên tới lần nạp kế. Trong
64 chu kỳ sau đó, kể cả các chu kỳ trống, từng cột được đọc ra qua bộ chọn 64:1
có hai tầng thanh ghi: chọn 1 trong 8 cột ở mỗi nhánh 8 PE, rồi chọn 1 trong 8
nhánh.

- Không được nạp đè khi còn cột chưa được đọc.
- Các hàng trong một nhóm dùng chung một bộ đếm cột drain.
- **DR-04-15** Reset hoặc `kill` xóa trạng thái valid, chặn nạp và đọc ra, nhưng
  không xóa dữ liệu.
- **DR-04-16** Tại mỗi lần nạp có dữ liệu, assertion phải kiểm tra $P[47{:}30]$ bằng 18 bản sao
  của bit 29 trước khi thu hẹp.

Cả mảng dùng $576\times30=17.280$ bit thanh ghi drain.

## 4.4. Truyền dữ liệu và cách dừng

### 4.4.1. Đường activation

**DR-04-17** Mỗi hàng có một **cây broadcast**: một cây thanh ghi đưa toán hạng activation,
cùng ba bit điều khiển `acc`, `first`, `cap`, từ bộ cấp activation tới cổng B
của cả 64 DSP trong hàng.

- Cây có `A_TREE_LAT` = 1 tầng thanh ghi: thanh ghi ra của bộ cấp lái (drive) 8
  thanh ghi lá, mỗi thanh ghi lá lái 8 cổng B. Như vậy fanout của mỗi thanh ghi
  tối đa là 8.
- Một tầng dùng $9\times8\times(12+3)=1.080$ flip-flop. Khi tăng `A_TREE_LAT`,
  các tầng mới được thêm trước tầng lá, đồng thời phải căn lại độ trễ của đường
  điều khiển và của bộ cấp trọng số.

### 4.4.2. Đường trọng số và bộ chọn nhóm

**DR-04-18** Mỗi nhóm có một thanh ghi đầu nhóm 512 bit. Byte $n$ lái cổng A của ba DSP ở
cột $n$ trong cùng chu kỳ.

- Ở chế độ chung, trọng số truyền từ thanh ghi đầu nhóm $g - 1$ sang thanh ghi
  đầu nhóm $g$ trong một chu kỳ.
- Ở chế độ tách, bộ cấp trọng số làm trễ luồng $g$ thêm $g$ chu kỳ. Độ lệch này
  do nguồn tạo ra: bộ đệm trọng số đọc làn $g$ muộn $g$ chu kỳ, và KV cache trả
  bank $g$ muộn $g$ chu kỳ.

### 4.4.3. Thời điểm

Thời điểm của một bước được tính theo hai mốc khác nhau.

- **Cạnh issue** $n$ là cạnh mà mảng quyết định đưa bước đó vào đầu đường căn
  chỉnh, tức các tầng trễ làm hai toán hạng tới mảng cùng lúc (mục 9.4).
- **Mốc phát** $f$ là cạnh mà bộ cấp activation đưa toán hạng của bước đó ra, tức
  cạnh nạp thanh ghi gốc của bộ cấp. Mốc phát muộn hơn cạnh issue $H$ chu kỳ:
  $f=n+H$, với $H$ là độ trễ của đường căn chỉnh.

Hai toán hạng của một bước tới PE theo các quy tắc sau.

1. **DR-04-19** Trong mỗi nhóm, cả 3 hàng và 64 cột nhận cặp toán hạng cùng chỉ số $k$
   trong cùng chu kỳ. Chúng bắt đầu và kết thúc tile cùng lúc.
2. Ở cả hai chế độ, trọng số tới nhóm $g$ muộn hơn nhóm 0 đúng $g$ chu kỳ.
   Activation phải tới nhóm $g$ cùng lúc với trọng số. Vì vậy, sau thanh ghi gốc
   `left`, activation của ba hàng nhóm $g$ và bản sao `acc, first, cap` của nhóm
   được làm trễ đúng $g$ chu kỳ trước khi vào cây broadcast. Chu kỳ trống cũng
   được dịch qua các tầng trễ này. Tại thanh ghi lá không có độ trễ nào khác
   ngoài các tầng nêu ở bước 4.
3. Tại nhóm 0, trọng số đi từ đầu ra bộ cấp đến AREG qua 2 tầng (thanh ghi đầu
   nhóm, AREG). Activation đi từ đầu ra bộ cấp đến BREG qua `A_TREE_LAT` + 1
   tầng. Để AREG và BREG nạp cùng lúc, bộ cấp trọng số phát muộn hơn bộ cấp
   activation `A_TREE_LAT` − 1 chu kỳ (mặc định là 0).
4. Ba bit điều khiển đến thanh ghi lá cùng lúc với activation. Từ đó, `acc` và
   `first` được làm trễ thêm 1 tầng để OPMODEREG nạp cùng lúc với MREG. `cap`
   được làm trễ thêm 2 tầng để thanh ghi drain nạp cùng lúc với PREG.

Với nhóm $g$, một bước có mốc phát $f$ đi qua bốn cạnh nạp liên tiếp, bắt đầu từ
cạnh $f+g+$ `A_TREE_LAT`:

1. Thanh ghi lá cuối nạp.
2. AREG và BREG nạp.
3. MREG và OPMODEREG nạp.
4. PREG nạp.

Vì vậy, từ mốc phát tới khi P của nhóm 0 chứa tích mất $D$ = `A_TREE_LAT` + 3 =
4 chu kỳ (cây, BREG, MREG, PREG). Với nhóm $g$, độ trễ này là $D + g$.

| Tham số | Ý nghĩa | Giá trị | Khoảng hợp lệ |
|--------|------------------|----|----------|
| `A_TREE_LAT` | Số tầng thanh ghi của cây broadcast | 1 | $\ge 1$ |
| `DRN_FIFO_DEPTH` | Số entry của FIFO drain | 128 | $\ge 64$, lũy thừa của 2 |

: **DR-04-20** Tham số lúc tổng hợp của matmul engine.

### 4.4.4. Cách dừng

**DR-04-21** Ở mỗi chu kỳ, bộ điều khiển trong matmul engine cho cả hai bộ cấp cùng phát một
cặp toán hạng hoặc cùng chèn một chu kỳ trống. Chu kỳ trống phải được chèn trong
hai trường hợp sau.

- Nguồn activation hoặc nguồn trọng số chưa có dữ liệu cho chỉ số $k$ kế tiếp.
- Bước kế tiếp mang `cap = 1` nhưng chưa đủ điều kiện ở mục 4.7.4.

Ở chế độ tách, cả ba nhóm cùng tiến theo $k$. Vì vậy, chỉ cần một luồng thiếu dữ
liệu thì cả mảng phải chèn chu kỳ trống. Trong chu kỳ trống, cây broadcast nhận mã
điều khiển `000`; không được giữ lại giá trị `cap` cũ. Các tầng đang có dữ liệu
và việc đọc thanh ghi drain vẫn tiến bình thường. Nhờ đó, toán hạng đã phát vẫn
đi tiếp và được cộng.

### 4.4.5. Đổi phép và đổi chế độ

**DR-04-22** Mỗi **descriptor** (bộ cấu hình của một phép) ứng với một lần chạy của mảng, như
Linear Q của một layer hay QK của một token. Mảng xét việc chuyển sang phép kế ở
đầu đường căn chỉnh, sau khi đã issue chu kỳ kết thúc của phép trước. Cấu hình mới
có hiệu lực theo các quy tắc sau, tính tại cạnh issue.

- **Giữ nguyên chế độ và `row_en`:** nếu đủ điều kiện ở
  [mục 9.4](09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng), mảng có thể issue toán
  hạng đầu của phép kế ngay ở cạnh sau cạnh issue chu kỳ kết thúc.
- **Thời điểm drain xong phép cũ:** gọi $n$ là cạnh issue chu kỳ kết thúc và
  $f=n+H$ là mốc phát của bước đó. Nhóm $g$ nạp thanh ghi drain tại cạnh $f+D+g$.
  Kết quả của một cột đi qua hai tầng bộ chọn, một thanh ghi làn và deskew. Vì
  vậy, cột $c$ được ghi vào FIFO tại cạnh
  $f+D+g+3+c+(2-g)=f+D+5+c$. Cột 63 được ghi tại $f+D+68$, tức $f+72$ với $D=4$.
- **Đổi chế độ hoặc đổi `row_en`:** mảng được coi là **rỗi** từ cạnh $f+D+69$.
  Chỉ từ cạnh này, mảng mới được đổi cấu hình và issue bước mới. Mảng không cần
  chờ khối hậu xử lý lấy hết FIFO, vì các entry đã vào FIFO vẫn giữ tag cũ. Nếu chưa có phép nào
  chạy kể từ reset hoặc từ lần hủy gần nhất, mảng rỗi ngay.

Khi chuyển giữa Linear và attention, mảng chỉ đổi chế độ, `row_en` và nguồn của
hai bộ cấp. Các bộ cấp và khối hậu xử lý tự diễn giải chỉ số hàng theo loại
phép.

## 4.5. Bộ cấp activation

Bộ cấp activation (phía trái mảng) là module con của matmul engine. Nó có 9
**làn cấp**, mỗi làn tạo toán hạng cho một hàng. Ở mỗi chu kỳ không phải chu kỳ
trống, làn cấp $m$ đưa ra một toán hạng S12 cùng ba bit điều khiển.

### 4.5.1. Nguồn theo phép

| Phép | Nguồn | Hàng $m$ nhận ở chỉ số $k$ | Biến đổi |
|--------|-----------------|------------|-------|
| Linear, chế độ chung | Đầu vào Linear của khối token $i$, bộ đệm activation | $X[9i + m,\ k]$ | Giữ S12 |
| Linear, chế độ tách | Đầu vào Linear của $C$ token, bộ đệm activation | Hàng $r$ của mỗi nhóm: $X[t_0+r,\ k]$ | Giữ S12 |
| LM head | Đầu ra final RMSNorm của token cuối | Hàng 0 của mỗi nhóm: $x[k]$ | Giữ S12 |
| QK | Q sau RoPE của token đang tính | $Q[h = m,\ d = k]$ | Mở rộng dấu từ 8 bit |
| PV | Khối tạo E, qua FIFO E | Giá trị mũ $E$ của head $m$, key $l = k$ | Mở rộng số 0 |

: **DR-04-23** Nguồn của bộ cấp activation. $t_0$ là token đầu của phép.

- Chỉ số $k$ được duyệt tăng dần từ 0 theo thứ tự kênh gốc, kể cả với O. Với
  Linear và LM head, bộ cấp không nhân hệ số vì
  [đầu vào đã là A12](02-so-hoc.md#22-biểu-diễn-số).
- Với Linear tách, dữ liệu của token $t_0+r$ được đọc một lần ở làn $r$ rồi cấp
  cho ba hàng $r$, $3+r$, $6+r$.
- Mỗi hàng $m$ có một thanh ghi gốc riêng. Bộ chọn trước thanh ghi lấy làn $m$
  khi chạy Linear chung và làn $m \bmod 3$ khi chạy Linear tách, nên mỗi làn lái
  tối đa ba thanh ghi gốc. Khi chạy QK hoặc PV, mỗi hàng nhận toán hạng của
  chính head $m$ theo bảng trên.
- Mỗi chu kỳ, [bộ đệm activation](03-du-lieu-bo-nho.md#323-bộ-đệm-activation)
  trả 9 phần tử theo thứ tự làn sau độ trễ `A_LAT`, không có xung đột cổng. Linear
  chung đọc 9 token cùng kênh; QK đọc 9 head cùng chiều.
- Ở QK, chỉ số $d = k$ là chiều sau hoán vị của Q, cùng thứ tự với K trong KV
  cache.
- Toán hạng của PV là giá trị mũ $E$ unsigned 8 bit, chưa chuẩn hóa (numerical
  contract). [Khối tạo E](06-hau-xu-ly.md#6102-khối-tạo-e) đưa 9 giá trị mỗi
  chu kỳ qua FIFO E. Khi FIFO E rỗng, mảng chèn chu kỳ trống.
- Đầu vào của Q, K, V, gate, up và LM head nằm ở vùng đầu vào Linear, do khối
  RMSNorm ghi; bộ cấp không tính RMSNorm. Đầu vào của O nằm ở vùng context,
  của down ở vùng product.

## 4.6. Bộ cấp trọng số

### 4.6.1. Nguồn và thứ tự đọc

**DR-04-24** Bộ cấp trọng số (phía trên mảng) có 1 luồng ở chế độ chung và 3 luồng ở chế độ
tách. Mỗi luồng
đưa ra 64 byte ở mỗi chu kỳ không trống; byte $n$ đi tới cột $n$.

| Phép | Nguồn | Luồng $g$ ở chỉ số $k$ |
|-----------|---------------|-----------------|
| Linear, chế độ chung | Bộ đệm trọng số, tile $j$ | Chỉ luồng 0: $W[64j + n,\ k]$ |
| Linear chế độ tách, LM head | Bộ đệm trọng số, 3 tile của vòng $p$ | $W[64 j_g + n,\ k]$, với $j_g = 3p + g$ |
| QK | KV cache, K của KV head $g$ | $K_g[64b + n,\ d = k]$; 0 nếu $64b + n \ge L$ |
| PV | KV cache, V của KV head $g$ | $V_g[l = k,\ n]$ |

: Nguồn của bộ cấp trọng số. $L$ là số key của token đang tính.

Mỗi luồng đọc 64 byte liền nhau theo
[bố trí W](03-du-lieu-bo-nho.md#313-trọng-số-decoder) hoặc
[KV cache](03-du-lieu-bo-nho.md#324-kv-cache). Ở chế độ chung, bộ cấp đọc tile
$j$ từ bộ đệm trọng số $\lceil T/9 \rceil$ lần liên tiếp, mỗi khối token một
lần.

### 4.6.2. Cột key không hợp lệ

**DR-04-25** Trong khối key cuối của QK, bộ cấp thay dữ liệu KV bằng 0 ở các cột có
$64b + n \ge L$, nên điểm ở các cột này bằng 0.
[Khối QK](06-hau-xu-ly.md#6101-khối-qk-mask-max-và-bộ-đệm-điểm) loại các cột
đó khỏi softmax theo $L$.

## 4.7. Drain kết quả

### 4.7.1. Đọc thanh ghi drain theo cột

**DR-04-26** Tại cạnh mà bit `cap = 1` tới thanh ghi drain, các hàng đang bật trong nhóm nạp
tổng cũ vào 64 thanh ghi drain của hàng. Bộ chọn 64:1 của hàng đưa lần lượt từng
cột ra **làn drain**. Kết quả của cột $c=0\ldots63$ vào thanh ghi làn ở cạnh thứ
$2+c$ sau cạnh nạp. Như vậy làn $m$ lần lượt đưa ra các kết quả $(m,c)$ của tile.

### 4.7.2. Deskew và FIFO drain

**DR-04-27** Khâu deskew (bù độ lệch thời gian giữa các nhóm) làm trễ các làn của nhóm $g$
thêm $2-g$ chu kỳ, để 9 kết quả cùng cột ra cùng lúc. Khâu này dùng $3\cdot2+3\cdot1=9$ thanh ghi S30 (270
bit).

Ở mỗi chu kỳ có kết quả, khâu deskew ghi một entry vào FIFO drain, sâu
`DRN_FIFO_DEPTH` entry. FIFO giữ kết quả tới khi khối hậu xử lý nhận bằng
handshake [valid/ready](00-ranh-gioi.md#021-quy-tắc-chung).

### 4.7.3. Nội dung một entry drain

| Trường | Độ rộng | Ý nghĩa |
|------|----|----------------------------------|
| `drn_data` | $9 \times 30$ | Kết quả cộng dồn S30 của hàng $m$ tại cột `drn_col` nằm ở các bit $[30m + 29 : 30m]$ |
| `drn_mask` | 9 | Bit $m$ bằng 1 khi kết quả của hàng $m$ có nghĩa |
| `drn_col` | 6 | Cột $c$ |
| `drn_last` | 1 | 1 ở cột 63 |
| `drn_tag` | 27 | Tag của tile, chép từ cấu hình của tile lúc issue toán hạng đầu |

: **DR-04-28** Giao diện logic của một entry drain.

- `drn_mask` bằng 0 ở hàng có `row_en = 0` và ở hàng thừa của khối token lẻ.
  Khối hậu xử lý không ghi kết quả của các hàng đó.
- `drn_tag` cho biết tile thuộc phép nào và vị trí nào: layer, loại phép, chế
  độ, token đầu của khối đang drain, và chỉ số tile, vòng hoặc khối key. Khối hậu
  xử lý dùng layer để chọn nửa của bộ đệm hệ số.
- Tọa độ của từng phần tử được xác định từ tag và `drn_col` theo bảng ở mục
  4.2.2, thay $n$ bằng $c$ và $j_g$ bằng $3p + g$. Ví dụ, Linear chung drain
  $Y[9i + m,\ 64j + c]$. Linear tách drain token $t_0+r$ ở kênh $64(3p + g) + c$,
  với $m = 3g + r$.
- Matmul engine đưa thẳng kết quả từ FIFO ra `drn_data`, không biến đổi. Mọi
  phép requant sau phép nhân ma trận do khối hậu xử lý thực hiện.

### 4.7.4. Điều kiện bắt đầu tile

Bước có `cap = 1` là toán hạng đầu của tile kế trong cùng descriptor, hoặc là
chu kỳ kết thúc. Khi tới tầng PREG, bước này nạp thanh ghi drain. Vì vậy, tại
cạnh issue bước này (mục 9.4), bộ điều khiển phải kiểm tra đồng thời hai điều
kiện sau.

1. **DR-04-29** **Đủ khoảng cách.** Nếu trước đó đã có một bước mang `cap`, hai cạnh issue
   phải cách nhau ít nhất 64 cạnh, để 64 cột của tile trước được đọc hết. Điều kiện
   này áp dụng cả khi hai bước thuộc hai descriptor khác nhau.
2. **DR-04-30** **FIFO drain còn ít nhất một slot trống.** Mỗi slot gồm 64 entry. Mỗi lần
   issue một bước có `cap` chiếm đúng một slot.

Slot đã giữ chỗ được lấp dần bằng dữ liệu khi từng entry được ghi vào FIFO. Chỗ chỉ
được cấp lại theo **cả slot**, sau khi khối hậu xử lý lấy xong cột 63. Nhờ đã
giữ chỗ trước, việc đọc thanh ghi drain không bao giờ phải dừng.

**DR-04-31** Với PV, chu kỳ kết thúc phải cách bước đầu của tile ít nhất 64 cạnh, kể cả khi
$L<64$. Với QK, mỗi tile dài đúng 64 chu kỳ nên luôn đủ khoảng cách, nhưng mảng
vẫn có thể phải chờ slot trống.

## 4.8. Ánh xạ phép

### 4.8.1. Linear

Một Linear tính $Y=XW^{\mathsf T}$ cho $C$ token bắt đầu từ $t_0$, trong lượt có
$T$ token. $X$ có $K$ kênh vào; $W$ có $n_{out}$ hàng và $K$ cột. Mảng tính một
tile $9\times64$ ở chế độ chung, hoặc ba tile $3\times64$ song song ở chế độ
tách.

**DR-04-32** **Chế độ chung ($C\ge4$).** Khi đó $t_0=0$ và $C=T$.

```text
for j = 0 .. n_out/64 - 1:            # tile đầu ra
    for i = 0 .. ceil(C/9) - 1:       # khối token
        for k = 0 .. K - 1:           # kênh vào, mỗi chu kỳ một k
            hàng m: X[9i + m, k];  cột n: W[64j + n, k]
```

![Linear chung. Mỗi byte trọng số dùng cho tối đa 9 token trong cùng chu kỳ.](figures/build/mm_linear_prefill.svg)

Khi tích thứ $K$ tới P, PE $(m,n)$ giữ $Y[9i + m,\ 64j + n]$.

![Thứ tự đọc tile W. Giữ tile hiện tại cho mọi khối token trong khi nạp tile kế. Mỗi tile chỉ đọc từ DDR một lần mỗi layer.](figures/build/mm_linear_order.svg)

- **DR-04-33** **Khối token lẻ.** Khi $T$ không chia hết cho 9, khối cuối có
  $T - 9(\lceil T/9 \rceil - 1)$ token.
  - Hàng thừa nhận toán hạng 0 và có `drn_mask = 0`.
  - Khối lẻ vẫn tốn đủ $K$ chu kỳ.
  - Ví dụ $T = 512$: 56 khối đủ và một khối 8 token.

**DR-04-34** **Chế độ tách ($C\le3$).** Mỗi vòng $p$, nhóm $g$ tính tile $j_g = 3p + g$ của
cùng một Linear. Hàng $r$ của nhóm $g$ là token $t_0+r$.

![Linear tách với $T = 1$. Chỉ hàng đầu mỗi nhóm hoạt động.](figures/build/mm_linear_decode.svg)

- Một vòng dài $K$ chu kỳ và cho $3 \times 64$ đầu ra của mỗi token.
- Mọi Linear có số tile chia hết cho 3. Vì vậy một vòng chỉ chứa tile của một
  Linear, và cả ba nhóm đều có việc trong mọi vòng. Khi cả layer chạy ở chế độ
  tách, số vòng mỗi layer là: Q 3, K 1, V 1, O 3, gate 8, up 8, down 3, tổng 27.

**DR-04-35** Bộ điều phối phát một descriptor cho mỗi Linear. Riêng gate và up được phát xen
kẽ, mỗi descriptor chỉ gồm một tile (chế độ chung) hoặc một vòng (chế độ tách)
của một nhánh. Mỗi descriptor có một chu kỳ kết thúc riêng.

Q, K và V dùng chung đầu vào và chạy liền nhau: Q từ tile 0 đến tile 8, rồi K,
rồi V. Riêng layer cuối khi prefill chạy theo thứ tự ở mục 4.8.6. O đọc context
theo thứ tự $k = 64h + d$, nên các cột của $W_O$ không cần xếp lại.

**Gate và up** dùng chung đầu vào, xen kẽ theo cặp cùng chỉ số.

- **Chế độ chung:** gate tile $j$ (mọi khối token), rồi up tile $j$, rồi gate tile
  $j + 1$, …, tới up tile 23.
- **Chế độ tách:** vòng gate $p$ (tile $3p \ldots 3p + 2$), rồi vòng up $p$, rồi
  vòng gate $p + 1$, …, tới vòng up 7. Mỗi vòng vẫn chỉ chứa tile của một Linear.

### 4.8.2. QK

**DR-04-36** Prefill và decode tính QK theo cùng một cách: lần lượt từng token. Token $t$ của
lượt có vị trí $p = L_{prev} + t$ và được dùng $L = p + 1$ key, từ key $0$ tới
key $p$. Decode là trường hợp $T = 1$, $t = 0$.

Gọi $J$ là tập token mà layer đang chạy phải tính attention (mục 4.8.6). Với mỗi
token $t\in J$, QK chạy các khối key $b = 0 \ldots \lceil L / 64 \rceil - 1$
theo thứ tự tăng dần:

- Mỗi khối key là một tile dài 64 chu kỳ, mỗi chu kỳ một chiều sau hoán vị
  $d = 0 \ldots 63$. Q và K dùng cùng hoán vị chiều nên điểm không đổi.
- Hàng $m$ nhận $Q[t, h = m, d]$.
- Cột $n$ của nhóm $g$ nhận $K_g[64b + n, d]$.
- Khi tích thứ 64 tới P, PE ở hàng $m$, cột $n$ có điểm của head $m$ với key $64b + n$.

![Attention ở chế độ tách. Mỗi nhóm dùng một KV head cho ba query head của cùng token.](figures/build/mm_attention_decode.svg)

- Các khối key nằm hoàn toàn sau $p$ không được chạy. Chỉ khối key cuối có thể
  cần che cột.
- Khi $L_{prev} > 0$, cách tính không đổi; chỉ $p$ và $L$ tăng thêm $L_{prev}$.
- Linear K và V phải hoàn tất cho cả lượt và
  [ghi xong KV](03-du-lieu-bo-nho.md#324-kv-cache) trước QK của token đầu.

Ví dụ: $L_{prev} = 0$, $t = 70$ cho $L = 71$. QK chạy 2 khối key (128 chu kỳ);
ở khối 1, cột $n = 0 \ldots 6$ hợp lệ.

### 4.8.3. PV

**DR-04-37** Mỗi token $t$ dùng một tile. Mỗi hàng cộng dồn tích của V và giá trị mũ $E$
cho $L$ key hợp lệ, mỗi chu kỳ một key $l = 0 \ldots L - 1$.

- Hàng $m$ nhận $E$ của head $m$ với key $l$.
- Cột $n$ của nhóm $g$ nhận $V_g[l, n]$.
- Khi tích cuối tới P, hàng $m$, cột $n$ giữ tử số
  $A[m,n]=\sum_l E[m,l]V_{\lfloor m/3\rfloor}[l,n]$ trước chuẩn hóa.

Nếu $L < 64$, mảng chèn chu kỳ trống để tile kéo dài đủ 64 chu kỳ.

**DR-04-38** **Thứ tự token.** Các token $t\in J$ được duyệt tăng dần theo mục 4.8.6. Mảng
phát xong QK rồi PV của một token trước khi phát QK của token kế tiếp.

- PV của token $t$ được phát ngay sau chu kỳ kết thúc của QK của token $t$. Khi
  chưa có $E$ của key $l$, mảng chèn chu kỳ trống. Khối tạo E chỉ tạo $E$ khi QK
  của token $t$ đã drain hết và đã có max từng hàng, nên PV tự động chờ tới lúc đó.
- Khối hậu xử lý chuẩn hóa tổng PV khi drain.

### 4.8.4. LM head

**DR-04-39** LM head tính logits cho đúng một token: token cuối của lượt, cả khi prefill.
Nó là một Linear rất lớn với $n_{out} = 49.152$, chạy ở chế độ tách.

- W là bộ mã dùng chung với embedding. Tile $j$ là các hàng từ vựng
  $64j \ldots 64j + 63$; $K = 576$.
- Có 768 tile, chia thành 256 vòng; vòng $p$ cho nhóm $g$ tile $j_g = 3p + g$.
- Đầu vào là đầu ra final RMSNorm của token cuối, ở dạng A12.
- Mỗi vòng drain $3 \times 64$ tổng, ở hàng 0, 3, 6.

### 4.8.5. Chọn chế độ theo số token của phép

**DR-04-40** Chế độ của Linear được chọn theo số token $C$ của phép, như bảng ở mục 4.2.2.
$C=T$, trừ các phép chỉ chạy cho token cuối, khi đó $C=1$. QK, PV và LM head
luôn dùng chế độ tách.

### 4.8.6. Layer cuối khi prefill

**DR-04-41** Đặt $U=\{0,\ldots,T-1\}$ là tập mọi token của lượt và $z=T-1$ là token cuối. $J$
là tập token mà các phép từ Q trở đi phải tính trong một layer. Ở layer cuối khi
prefill nhiều token, $J=\{z\}$. Ở các layer khác và khi $T=1$, $J=U$.

| Phép | Token | Địa chỉ và chế độ |
|------------------|------|------------------|
| RMSNorm trước attention | $U$ | Ghi đủ A12 của mọi token cho K và V |
| K, V | $U$ | Theo $C=T$ |
| Q, O, gate, up, down | $J$ | Theo $C=\lvert J\rvert$, mốc $t_0=\min J$ |
| QK, PV | Từng $t\in J$ | Tách, $L=L_{prev}+t+1$ |
| Hai lần cộng residual, RMSNorm trước FFN | $J$ | Chỉ cập nhật token được chọn |
| RMSNorm cuối và LM head | $z$ | Địa chỉ vật lý của token cuối |

: Tập token được tính trong một lượt.

**DR-04-42** Khi $J\ne U$:

- Thứ tự chạy ba Linear đầu layer là K, V, Q. Sau lần đọc cuối của V, A12 của
  các token trước $z$ không còn được dùng; A12 của $z$ phải được giữ cho Q.
- Residual của các token trước $z$ không được ghi lại ở layer này. Tổng bình phương
  của $z$ nằm ở ô 0 của bảng tổng
  ([mục 6.11.3](06-hau-xu-ly.md#6113-bảng-tổng-bình-phương)); chỉ ô này còn có
  nghĩa.
- Trong các Linear tách chỉ chạy cho $z$, hàng $3g$ xử lý token $z$, và tag drain
  mang token $z$ với $r=0$.

Khi $J=U$, thứ tự chạy là Q, K, V.

Ví dụ $T = 512$, $L_{prev} = 0$: K và V chạy chế độ chung cho 57 khối token, rồi
Q, O, gate, up, down chạy chế độ tách với một token, QK có 8 khối key và PV có
$L = 512$.

## 4.9. Số chu kỳ và throughput

**DR-04-43** Bảng dưới đây đếm số chu kỳ phát toán hạng khi dữ liệu luôn có sẵn. Khi lập
lịch, phải tính thêm các khoảng sau.

- Độ trễ $D$ và 64 chu kỳ drain của tile cuối mỗi phép.
- Chu kỳ kết thúc, một chu kỳ cho mỗi descriptor.
- Thời gian chờ mảng rỗi khi đổi chế độ.
- Thời gian chờ phụ thuộc dữ liệu giữa các phép và thời gian chờ khối hậu xử lý.

| Phép | Số chu kỳ | Giải thích |
|------------|------------|-----------------|
| Một tile Linear, LM head | $K$ (576; down 1.536) | Mỗi chu kỳ một kênh vào |
| Linear, chế độ chung | $\lceil T/9 \rceil \cdot (n_{out}/64) \cdot K$ | Mỗi tile chạy cho mọi khối token |
| Linear, chế độ tách | $(n_{out}/64/3) \cdot K$ | Mỗi vòng 3 tile |
| QK, token có $L$ key | $64 \lceil L/64 \rceil$ | Mỗi khối key 64 chu kỳ |
| PV, token có $L$ key | $\max(L, 64)$ | Tile ngắn được kéo dài tới 64 chu kỳ |
| LM head | $256 \cdot 576$ = 147.456 | 256 vòng |

: Số chu kỳ theo phép.

**Prefetch trong chế độ chung.** Gọi $B$ là số byte DDR cấp mỗi chu kỳ.
Một tile trọng số Linear có $64K$ byte, dùng trong $\lceil T/9 \rceil K$
chu kỳ. Để nạp kịp tile kế cùng kích thước trong thời gian đó, cần
$B \lceil T/9 \rceil \ge 64$. Với $B = 44{,}7$–$57{,}7$ ở 300 MHz,
điều kiện này thỏa khi $T \ge 10$.

**DR-04-44** **Prefetch khi decode.** Mỗi layer cần 3.538.944 byte trọng số và
$(5 + 3 + 16) \cdot 576 + 3 \cdot 1.536 = 18.432$ chu kỳ phát toán hạng Linear.
Để lõi nhận kịp luồng trọng số liên tục từ DDR, tổng số chu kỳ mảng không nhận
trọng số trong một layer không được vượt $3.538.944/B - 18.432$. Tổng này chỉ
tính các khoảng dừng do lịch nội bộ; thời gian chờ W được tính riêng.

Trong mỗi khoảng dừng,
[bộ đệm trọng số](03-du-lieu-bo-nho.md#322-bộ-đệm-trọng-số) phải còn đủ chỗ
cho dữ liệu dồn lại và các yêu cầu đang chờ, theo điều kiện ở
[mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ). Khi mảng nhận trọng
số trở lại, lượng dữ liệu trong bộ đệm giảm $192 - B$ byte mỗi chu kỳ.

Ví dụ, với $L = 512$, riêng QK và PV chiếm $512 + 512 = 1.024$ chu kỳ
phát toán hạng. Nếu DDR vẫn cấp trọng số ở $B = 57{,}7$ byte mỗi chu kỳ,
bộ đệm cần thêm khoảng $1.024 \cdot 57{,}7 \approx 59$ KB trong khoảng này.
