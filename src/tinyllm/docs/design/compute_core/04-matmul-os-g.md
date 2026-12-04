---
trang_thai: nháp
ngay_chot:
---

# Phần 4. Matmul engine OS-G

## 4.0. Ý chính

Phần này xác định matmul engine OS-G: kích thước mảng, PE, cách cấp và xả dữ
liệu, cách đưa từng phép nhân ma trận lên mảng và số chu kỳ của từng phép.

> **Mở:** Các ý chính viết sau khi các mục 4.1–4.10 có nội dung cho Linear
> ([kế hoạch phần 4, đợt 6](../../notes/compute_core_part4_batches.md#đợt-6-tổng-hợp)).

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
- Mỗi lượt PV cho trọn 64 chiều đầu ra của một head.
- Mọi số đầu ra của Linear và LM head đều chia hết cho 64: 576, 192, 1.536 và
  49.152.

Với cùng số DSP, $N$ nhỏ hơn làm $M$ lớn hơn. Khi đó bộ cấp dữ liệu cạnh trái phải cấp
nhiều giá trị hơn mỗi chu kỳ và cần nhiều bản quantize A12 hơn. $N = 128$ bỏ
phí một phần tư số cột ở K và V (192 đầu ra).

### 4.1.3. Lý do chọn $R = 3$ và $G = 3$

**$R = n_h / n_{kv} = 3$.** Mỗi KV head phục vụ 3 head câu hỏi. Khi decode chỉ
có một token, nên trong QK và PV, mỗi khối K hoặc V chỉ được dùng bởi 3 vector
Q. Ba hàng của một nhóm nhận chung một luồng K hoặc V, mỗi hàng là một head câu
hỏi. Một hàng thứ tư trong nhóm không bao giờ có việc khi decode.

**$G = n_{kv} = 3$.** Khi decode attention, nhóm $g$ làm trọn QK và PV của KV
head $g$.

- Mỗi nhóm cộng qua mọi key của KV head của mình, nên tổng PV nằm trọn trong
  nhóm đó. Lõi không cần mạch cộng tổng con giữa các nhóm.
- Với $G < n_{kv}$, một nhóm phải làm thêm một lượt cho KV head còn lại. Với
  $G > n_{kv}$, key của một head phải chia cho nhiều nhóm, và lúc xả phải cộng
  các tổng con.
- Số tile 64 đầu ra của mọi Linear và LM head chia hết cho 3: 9 (Q, O, down),
  3 (K, V), 24 (gate, up), 768 (LM head). Khi decode, mỗi lượt cả 3 nhóm đều có
  tile để tính.

Ràng buộc $G = n_{kv}$ chỉ đúng cho model mà lõi nhận. Lõi chỉ nhận
SmolLM2-135M ([mục 1.3.2](01-tong-quan.md#132-tham-số-model)), nên lõi không có
mạch cộng tổng con PV giữa các nhóm.

### 4.1.4. Hệ quả

**Decode.** Mỗi nhóm nhận 64 byte trọng số mỗi chu kỳ, nên mảng nhận tối đa
$G \cdot 64$ = 192 byte mỗi chu kỳ. Bộ cấp cạnh trên vì vậy phải cấp
$G \cdot N \cdot 8$ = 1.536 bit mỗi chu kỳ khi decode. DDR cấp 44,7–57,7 byte
mỗi chu kỳ ở 300 MHz (S2, S3 ở
[mục 0.3](00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt)), và
tối đa 64 byte mỗi chu kỳ ở 250 MHz, khi cổng bộ nhớ 512 bit giới hạn ở
16,0 GB/s. Mảng vì vậy nhận trọng số nhanh hơn DDR ít nhất 3 lần ở mọi xung
nhịp trong khoảng S3. Sau mỗi lần mảng phải chờ attention hoặc khối phi tuyến,
mảng rút bộ đệm nạp trước xuống, và DDR không phải dừng vì mảng.

**Prefill** (ước tính, 300 MHz). Mỗi tile mất $K$ chu kỳ, với $K$ là số tích
cộng dồn của mỗi kết quả. Chưa tính độ trễ nạp và xả mảng, các điểm chắn và độ
trễ của khối phi tuyến. Số chu kỳ của các Linear của decoder:

$$
n_L \left\lceil \frac{T}{M} \right\rceil \sum_{\text{Linear}} \frac{n_{out}}{64}\, K
= 30 \left\lceil \frac{T}{9} \right\rceil \cdot 55.296
$$

Trong đó $n_{out}$ là số đầu ra của Linear, và
$55.296 = (9 + 3 + 3 + 9 + 24 + 24) \cdot 576 + 9 \cdot 1.536$.

| $T$ | Linear | QK và PV | LM head | Tổng |
|---|---|---|---|---|
| 384 | 237,8 ms | 16,1 ms | 0,5 ms | 254 ms |
| 512 | 315,2 ms | 28,1 ms | 0,5 ms | 344 ms |

: Thời gian prefill ước tính. QK và PV giả định mỗi tile hàng gồm 3 token × 3
head câu hỏi và bỏ các khối key bị causal mask che hết. LM head chỉ tính cho
token cuối, 3 nhóm tính song song.

## 4.2. Cấu trúc mảng

### 4.2.1. Hàng, cột và nhóm

- Hàng được đánh số $m = 0 \ldots M - 1$. Hàng $m$ thuộc nhóm $g = \lfloor m / R
  \rfloor$ và là hàng $r = m - gR$ trong nhóm. Ví dụ hàng 4 là hàng 1 của nhóm 1.
- Cột được đánh số $n = 0 \ldots N - 1$.
- Mỗi hàng nhận toán hạng activation riêng từ bộ cấp cạnh trái. Toán hạng này
  đi dọc hàng, qua mọi cột.
- Mỗi cột nhận toán hạng trọng số ở đầu mỗi nhóm. Toán hạng này đi xuống qua
  các hàng của nhóm.
- Ở đầu mỗi nhóm $g \ge 1$ có một **bộ chọn nhóm**, chọn toán hạng trọng số cho
  cả 64 cột của nhóm từ một trong hai nguồn:
  - Từ hàng cuối của nhóm $g - 1$.
  - Từ luồng riêng của nhóm $g$, do bộ cấp cạnh trên đưa tới.
  - Nhóm 0 luôn nhận luồng riêng của nó.

### 4.2.2. Hai chế độ

| Chế độ | Bộ chọn nhóm | Toán hạng trọng số |
|---|---|---|
| Chung | Lấy từ nhóm trên | Một luồng cho cả mảng, từ nhóm 0 |
| Tách | Lấy luồng riêng | Mỗi nhóm một luồng riêng |

: Hai chế độ của mảng.

- Chế độ được đặt cho từng phép và không đổi trong suốt phép đó. Bộ điều phối
  đặt chế độ khi giao phép cho matmul engine.
- Ba bộ chọn nhóm luôn cùng một chế độ.

**Tile đầu ra** thứ $j$ của một Linear là 64 phần tử đầu ra liền nhau
$o = 64j \ldots 64j + 63$. Phần tử đầu ra $o$ được tính từ hàng $o$ của W.
Trong QK, **khối key** thứ $b$ là 64 key $64b \ldots 64b + 63$. Head câu hỏi $h$
dùng KV head $\lfloor h / 3 \rfloor$.

| Phép | Chế độ | Hàng $m$ tính cho | Cột $n$ tính cho | Hàng dùng |
|---|---|---|---|---|
| Linear, prefill | Chung | Token thứ $m$ của khối 9 token | Phần tử đầu ra $64j + n$ | Cả 9 hàng |
| Linear, decode | Tách | Hàng $r = 0$ của nhóm $g$: token của lượt | Phần tử đầu ra $64 j_g + n$; $j_g$ là tile của nhóm $g$ | Hàng $r = 0$ của mỗi nhóm |
| QK, decode | Tách | Head câu hỏi $h = 3g + r$ | Key $64b + n$ của khối key $b$ | Cả 9 hàng |
| PV, decode | Tách | Head câu hỏi $h = 3g + r$ | Chiều $n$ của head | Cả 9 hàng |

: Vai trò của hàng và cột. Cách chọn tile, thứ tự vòng lặp và tile lẻ ở mục 4.8.

> **Mở:** Chế độ và vai trò của hàng khi prefill QK và PV. Hai phương án: chế độ
> chung, 9 hàng là 3 token × 3 head câu hỏi của cùng một KV head; hoặc chế độ
> tách như decode, mỗi nhóm một KV head, 3 hàng là 3 head câu hỏi của cùng một
> token (đoạn Attention).

> **Mở:** Chế độ của LM head (đoạn Embedding, LM head, argmax).

### 4.2.3. Luồng dữ liệu của từng phép

Các hình dưới vẽ một tile của từng phép trên mảng, theo bảng ở mục 4.2.2.

- Toán hạng trọng số (xanh dương) vào từ trên; toán hạng activation (xanh ngọc)
  vào từ trái; kết quả và đường xả màu cam. PE nét đứt thuộc hàng bị tắt.
- Mảng được vẽ 8 cột thay cho 64 cột.
- Ở mỗi chu kỳ, PE ở hàng $m$, cột $n$ nhân toán hạng trọng số của cột $n$ với
  toán hạng activation của hàng $m$, rồi cộng vào tổng của nó. Sau đủ số chu kỳ
  cộng dồn, mảng xả cả tile kết quả.

![Linear khi prefill, chế độ chung. (a) Khối 9 token của $X$ nhân với tile đầu ra $j$ của $W^{\mathsf T}$ cho một tile kết quả $9 \times 64$. (b) Ở chu kỳ $k$, cột $n$ nhận byte $W[64j + n, k]$ từ một luồng chung, đi qua cả ba nhóm; hàng $m$ nhận $X[t_0 + m, k]$. Mỗi byte trọng số được dùng cho 9 token.](figures/build/mm_linear_prefill.svg)

![Linear khi decode, chế độ tách. (a) Vector $x$ của token duy nhất nhân với ba tile đầu ra, mỗi nhóm một tile $j_g$. (b) Ở chu kỳ $k$, nhóm $g$ nhận luồng trọng số riêng $W[64 j_g + n, k]$; hàng đầu của mỗi nhóm nhận activation kênh $k$ của token. Hai hàng còn lại của mỗi nhóm bị tắt. Mỗi chu kỳ mảng dùng $3 \times 64$ byte trọng số.](figures/build/mm_linear_decode.svg)

![QK và PV khi decode, chế độ tách. Nhóm $g$ nhận K hoặc V của KV head $g$; hàng $r$ của nhóm $g$ là head câu hỏi $h = 3g + r$. (a) QK: ở chu kỳ $d$, cột $n$ nhận $K[64b + n, d]$, hàng nhận $Q[h, d]$; sau 64 chu kỳ, mảng có điểm của 64 key trong khối $b$ cho cả 9 head. (b) PV: ở chu kỳ $l$, cột $n$ nhận $V[l, n]$, hàng nhận trọng số softmax $p[h, l]$ của key $l$; mỗi nhóm cộng qua mọi key của KV head của nó.](figures/build/mm_attention_decode.svg)

> **Mở:** $p[h, l]$ trong PV là xác suất P12 hay giá trị mũ $E$ (đoạn
> Attention).

### 4.2.4. Tắt hàng

Hàng không dùng trong một phép được tắt suốt phép đó:

- Mỗi hàng có một tín hiệu cho phép hàng. Khi tín hiệu này bằng 0, clock enable
  của mọi DSP48E2 và flip-flop trong hàng bằng 0. Xung nhịp vẫn chạy
  ([mục 0.2.6](00-ranh-gioi.md#026-xung-nhịp-và-reset)).
- Bộ điều phối đặt tín hiệu cho phép của 9 hàng khi giao phép, cùng lúc với chế
  độ. Tín hiệu không đổi trong suốt phép.
- Theo bảng ở mục 4.2.2, chỉ Linear khi decode tắt hàng: hàng $r = 1$ và
  $r = 2$ của mỗi nhóm, tức hàng 1, 2, 4, 5, 7, 8.
- Nội dung thanh ghi cộng dồn của hàng bị tắt không xác định. Phần xả không đưa
  kết quả của hàng bị tắt ra ngoài.
- Hàng thừa trong tile lẻ của prefill không tắt bằng tín hiệu này; cách xử lý ở
  mục 4.8.1.

Lý do tắt theo phép: tín hiệu cho phép hàng chỉ đổi giữa hai phép, nên không nằm
trên đường critical theo từng chu kỳ.

## 4.3. PE

> **Mở:** Cấu hình DSP48E2: cổng nhận W8 và cổng nhận activation, độ rộng cổng
> activation, thanh ghi pipeline, cách bắt đầu tile mới, thanh ghi đệm để xả, tín
> hiệu điều khiển
> ([kế hoạch phần 4, đợt 3](../../notes/compute_core_part4_batches.md#đợt-3-pe-truyền-dữ-liệu-và-cách-dừng)).

> **Mở:** Xác nhận độ rộng cổng activation khi chọn P12 hay $E$ cho PV (đoạn
> Attention).

## 4.4. Truyền dữ liệu và cách dừng

> **Mở:** Truyền nối tiếp qua từng ô hay phát chung; độ lệch thời gian theo hàng
> và cột; đường đi qua bộ chọn đầu nhóm; cách mảng dừng; chuyển chế độ giữa hai
> phép Linear
> ([kế hoạch phần 4, đợt 3](../../notes/compute_core_part4_batches.md#đợt-3-pe-truyền-dữ-liệu-và-cách-dừng)).

> **Mở:** Chuyển giữa Linear và attention, khi hàng đổi từ token sang cặp
> (token, head câu hỏi) (đoạn Attention).

## 4.5. Bộ cấp cạnh trái

> **Mở:** Đọc bộ đệm activation; quantize A12 khi cấp, gồm số bản nhân–dịch, cách
> nạp hệ số theo kênh vào và khoảng số dịch; mở rộng dấu; tạo độ lệch thời gian;
> che hàng của tile lẻ
> ([kế hoạch phần 4, đợt 4](../../notes/compute_core_part4_batches.md#đợt-4-bộ-cấp-cạnh-trái-và-cạnh-trên)).

> **Mở:** Nguồn Q (8 bit, mở rộng dấu) và nguồn $E$ hoặc P12 cho PV (đoạn
> Attention).

> **Mở:** Phép RMSNorm trên đường cấp, nếu đoạn RMSNorm và residual chọn gộp
> RMSNorm vào đường cấp (đoạn RMSNorm và residual).

## 4.6. Bộ cấp cạnh trên

> **Mở:** Thứ tự đọc 64 byte trọng số cho mỗi nhóm từ bộ đệm nạp trước; bộ chọn
> nguồn cho từng nhóm
> ([kế hoạch phần 4, đợt 4](../../notes/compute_core_part4_batches.md#đợt-4-bộ-cấp-cạnh-trái-và-cạnh-trên)).

> **Mở:** Nguồn KV cache; khi decode, nhóm $g$ đọc K và V của KV head $g$ (đoạn
> Attention).

## 4.7. Xả kết quả

> **Mở:** Thứ tự xả, số phần tử mỗi chu kỳ, chồng lấp với tile kế tiếp, hành vi
> khi khối hậu xử lý chưa nhận kịp, hệ số theo cột cho Linear
> ([kế hoạch phần 4, đợt 5](../../notes/compute_core_part4_batches.md#đợt-5-xả-kết-quả)).

> **Mở:** Xả điểm QK và kết quả PV; hệ số theo hàng (đoạn Attention).

> **Mở:** Xả gate và up theo cặp để nhân ngay (đoạn FFN).

> **Mở:** Argmax khi xả LM head (đoạn Embedding, LM head, argmax).

## 4.8. Ánh xạ phép

### 4.8.1. Linear

> **Mở:** Prefill: thứ tự vòng lặp, giữ và dùng lại tile W, tile lẻ. Decode:
> cách chia tile cho các nhóm, Linear có số tile không chia hết cho số nhóm
> ([kế hoạch phần 4, đợt 2a](../../notes/compute_core_part4_batches.md#đợt-2a-ánh-xạ-linear-và-lm-head)).

> **Mở:** Thứ tự tile của gate và up (đoạn FFN).

### 4.8.2. QK

> **Mở:** Prefill và decode, tile lẻ, bỏ khối key bị causal mask che hết; cách
> xếp hàng khi prefill theo mục 4.2.2 (đoạn Attention).

### 4.8.3. PV

> **Mở:** Prefill và decode, mặt nạ; khi decode, mỗi nhóm cộng qua mọi key của
> KV head của nó (đoạn Attention).

### 4.8.4. LM head

> **Mở:** Ánh xạ LM head; LM head là phép nhân vector cả khi prefill (đoạn
> Embedding, LM head, argmax).

### 4.8.5. Chọn chế độ theo $T$

> **Mở:** Ngưỡng $T$ để chọn chế độ prefill hay decode cho Linear
> ([kế hoạch phần 4, đợt 2a](../../notes/compute_core_part4_batches.md#đợt-2a-ánh-xạ-linear-và-lm-head)).

> **Mở:** Xác nhận ngưỡng cho attention (đoạn Attention).

## 4.9. Số chu kỳ và throughput

> **Mở:** Số chu kỳ của một tile và của từng Linear ở hai chế độ; đối chiếu với
> mục tiêu hiệu năng
> ([kế hoạch phần 4, đợt 6](../../notes/compute_core_part4_batches.md#đợt-6-tổng-hợp)).

> **Mở:** Số chu kỳ của QK và PV (đoạn Attention) và của LM head (đoạn
> Embedding, LM head, argmax).

## 4.10. Mặt tiếp giáp với các khối khác

> **Mở:** Hành vi ở mặt tiếp giáp với bộ nạp trước, bộ đệm activation, khối hậu
> xử lý và bộ điều phối
> ([kế hoạch phần 4, đợt 6](../../notes/compute_core_part4_batches.md#đợt-6-tổng-hợp)).

> **Mở:** Mặt tiếp giáp với KV cache (đoạn Attention).
