# Numerical contract v1.2 — SmolLM2-135M / W8A12KV8 SmoothQuant, smoothing chung

**Trạng thái v1.2:** Candidate `w8a12kv8_smoothquant_shared_fold_d_e8` đạt các gate software selection (§14). So với v1.1, chỉ Softmax thay đổi: bảng mũ trực tiếp theo head (§8.2) và chuẩn hóa sau EV (§8.3). Gate decode được chấm trên 64 cửa sổ (KV64), và ngưỡng PIQA giữ mức 605 câu đúng của v1.1; cả hai đều được owner quyết định sau khi xem kết quả selection (§14.3). Q/K/V dùng chung một vector smoothing, gate/up cũng vậy. Smoothing của mọi Linear decoder được gộp vào khối tạo đầu vào của Linear đó. Artifact runtime tính trên mã nguyên với GEMM FP64 chính xác trong cận ở §14.2. Chưa có kernel số nguyên native hoặc bằng chứng RTL/synthesis. Heldout và chi phí phần cứng chưa được đánh giá. Softmax đã chốt theo [D03](../DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế); RMSNorm, RoPE và SiLU vẫn là phương án tạm thời.

## 1. Model và bộ tham số

| Thuộc tính | Quy định |
| --- | --- |
| Model | SmolLM2-135M base, revision `93efa2f097d58c2a74874c7e644dbc9b0cee75a2`; nguồn và môi trường trong [README quantize](../../quantize/README.md). |
| Cấu hình nền | [W8A12KV8 SmoothQuant dùng smoothing chung, alpha 0.5](../../quantize/candidates/w8a12kv8_smoothquant_shared/config.json), theo [D02](../DECISIONS.md#d02-phát-triển-datapath-số-nguyên-theo-smoothquant). |
| Tham số nguồn | [Qparams và vector SmoothQuant](../../quantize/candidates/w8a12kv8_smoothquant_shared/qparams.safetensors), gồm scale W/A/K/V và vector `s`. |
| Calibration trung gian | Scale boundary được tính lại từ số đo train của candidate mới (§12.1). |
| Batch / context | Batch 1, không padding, tổng context `1..512`; hỗ trợ prefill và decode dùng KV cache. |
| Decoder | 30 layer, hidden 576, FFN 1536, vocabulary 49152; Linear không bias. |
| Attention | 9 query head, 3 KV head, head dimension 64. |
| RMSNorm / RoPE | Epsilon nguồn `1e-5`; theta `100000`, split-half, không RoPE scaling. |

Host chuẩn bị mã W, hệ số và LUT. Đường tính model được đặc tả bằng số nguyên; chuyển logits sang số thực chỉ diễn ra tại scorer. Dung lượng và độ rộng logic trong tài liệu không phải số liệu diện tích, timing hoặc số DSP đã đo bằng RTL.

## 2. Quy ước biểu diễn và số học

### 2.1. Giá trị, mã và miền hợp lệ

`v` là giá trị thực, `q` là mã số nguyên, `delta > 0` là scale. Giá trị tái dựng là `v_hat = delta * (q - z)`. Miền mã hợp lệ do định dạng quy định; min/max trên calibration là miền quan sát, không thay thế miền hợp lệ.

Signed bù hai `b` bit có miền `[-2^(b-1),2^(b-1)-1]`; unsigned `b` bit có miền `[0,2^b-1]`. W8/KV8 dùng đủ `[-128,127]`, A12 dùng đủ `[-2048,2047]`. Độ rộng logic độc lập với container lưu/nạp.

### 2.2. Rounding, saturation và phép toán mở rộng

`RNE` là làm tròn tới số nguyên gần nhất, trường hợp đúng nửa chọn số chẵn. Ví dụ `RNE(0.5)=0`, `RNE(1.5)=2`, `RNE(-0.5)=0`, `RNE(-1.5)=-2`.

Với tử signed `n` và mẫu nguyên dương `d`, phép chia RNE được định nghĩa độc lập với ngôn ngữ lập trình:

1. Đặt `a=abs(n)`, `u=a//d`, `r=a-u*d`.
2. Tăng `u` thêm 1 nếu `2*r>d`, hoặc nếu `2*r=d` và `u` lẻ.
3. Trả `u` khi `n>=0`, ngược lại trả `-u`.

`rshift_RNE(n,s)` với `s>=0` là phép chia trên với `d=2^s`. Dịch trái là nhân chính xác với `2^s`, không làm tròn. Không dùng phép dịch phải số âm của ngôn ngữ để thay RNE.

Saturation `sat_b` được áp dụng sau rounding về miền đích. Tích và tổng trước bước thu hẹp phải giữ đủ độ rộng; không wrap-around. Một phép toán vượt miền đã chứng minh là lỗi hiện thực, không phải một kết quả suy luận hợp lệ.

**Lý do:** cùng một quy tắc cho số âm và trường hợp đúng nửa giúp bản phần mềm và RTL tạo cùng mã.

### 2.3. Boundary format và biến nội bộ

**Boundary** là tensor mã hóa được một phép toán xuất ra và phép toán kế tiếp nhận vào. Định dạng của từng boundary được quy định theo tên tensor trong `config.formats` của candidate xuất; §14.4 chỉ tổng hợp số lượng theo độ rộng, không thay thế danh sách này. Các trường trong entry có ý nghĩa:

| Trường | Ý nghĩa |
| --- | --- |
| `bits`, `signed`, `code_range` | Độ rộng logic, signedness và miền mã hợp lệ. |
| `scale`, `zero_point`, `axis` | Quy tắc giải mã `v = scale * (q-zero_point)`. `scale` là scalar khi `axis=null`, hoặc là vector được đánh chỉ mục theo `axis`. |
| `container_bits` | Độ rộng lưu/nạp; có thể lớn hơn `bits` và không làm thay đổi miền logic. |
| `real_range` | Min/max thực biểu diễn tại hai mã hợp lệ biên, tính từ `code_range × scale`; không phải min/max quan sát của calibration hoặc bảo đảm cho dữ liệu đầu vào. |

Ví dụ các entry của candidate:

| Boundary | Format |
| --- | --- |
| `model.layers.0.self_attn.query_post_rope` | Signed8, `axis=1` với scale theo query head; miền mã `[-128,127]`, container8. |
| `model.layers.0.self_attn.score` | Signed8, `axis=1` với scale theo query head; miền mã `[-128,127]`, container8. |
| `model.layers.0.residual_after_attention` | Signed16, `axis=null`; miền mã `[-32768,32767]`, container16. |

Danh sách đầy đủ 453 boundary format của candidate, gồm scale, axis và miền mã của từng tensor, nằm trong [`artifact_fold/config.json`](../../quantize/results/numerical/shared_smooth/artifact_fold/config.json), khóa `formats`. [`combined_high`](../../quantize/results/numerical/contract_search/combined_high/config.json) là cấu hình tham chiếu trước đó. Các intermediate như `u0`, `a`, `b`, `u1` trong §6.2 là biến số học bên trong RMSNorm; bảng của chúng cho biết cận/độ rộng cần thiết trong thuật toán, không phải boundary format độc lập. Các hàm nonlinear khác cũng có biến nội bộ riêng, được đặc tả trong các mục tương ứng; chỉ tensor vào/ra của chúng có entry `formats` khi nó là boundary giữa các phép toán.

## 3. Trọng số và input Linear

| Dữ liệu | Biểu diễn | Scale / zero-point |
| --- | --- | --- |
| W decoder | Signed 8, `[-128,127]`; shape `[out,in]` | Per-output-row sau SmoothQuant; scale nguồn; `z=0`. |
| W embedding/LM head | Signed 8, `[-128,127]`; dùng chung một bộ mã | Per-vocabulary-row; không smoothing; `z=0`. |
| Input Q/K/V/O, gate/up/down | Signed 12, `[-2048,2047]` | Per-tensor trên `x/s`, dùng chung scale trong mỗi nhóm Q/K/V và gate/up; `z=0`. |
| Input LM head | Signed 12, `[-2048,2047]` | Per-tensor, không smoothing; scale nguồn; `z=0`. |

### 3.1. Smoothing chung và bộ mã W8

Với nhóm Linear `G` nhận cùng một tensor đầu vào, `G ∈ {(Q, K, V), (gate, up)}` ở mỗi layer:

```text
xmax[i]   = max |x[i]| trên train, giống nhau cho mọi Linear trong G
wmax_G[i] = max_{L ∈ G} max_o |W_L[o,i]|
s_G[i]    = xmax[i]^alpha / wmax_G[i]^(1-alpha), alpha = 0.5
```

Kênh có `xmax[i] = 0` hoặc `wmax_G[i] = 0` giữ `s_G[i] = 1`. Mọi Linear trong `G` dùng cùng `s_G`. Vì đầu vào sau smoothing `x/s_G` giống nhau, scale A12 per-tensor `delta_A,G` calibrate theo MinMax cũng giống nhau cho cả nhóm. O và down tính `s` riêng, với cùng công thức cho nhóm chỉ gồm một Linear. LM head không smoothing.

Host chuẩn bị `W'[o,i]=W[o,i]*s[i]`; đầu vào decoder tương ứng là `x'[i]=x[i]/s[i]`. Bộ mã W8 v1.1 khác v1 ở các Linear có `s` đổi. Embedding và LM head đọc cùng một tensor W8 trong artifact (§12.1).

Bộ mã được xuất từ frozen fake-quant FP32 của candidate với miền signed đầy đủ, rồi khôi phục mã theo scale hàng đã biết. Không tính lại W bằng phép chia FP64 khác với phép chuẩn bị đã dùng khi đánh giá; các trường hợp sát half-step có thể khác mã. Việc chuẩn bị này chỉ chạy trên host; suy luận đọc trực tiếp W8 đã xuất.

**Lý do:** khi một tensor cấp cho nhiều Linear, chỉ dùng chung `s` và `delta_A` mới cho phép lưu đúng một bản A12 cho cả nhóm.

## 4. Linear và chuyển scale

### 4.1. Tích và accumulator

`acc[m,o]=sum_i(qA[m,i]*qW[o,i])`, với scale `delta_acc[o]=delta_A*delta_W[o]`, zero-point 0. Mỗi tích được tính chính xác và sign-extend trước khi cộng. Accumulator Linear là signed INT32.

| Linear | Shape W | Reduction |
| --- | --- | --- |
| Q, O | `[576,576]` | 576 |
| K, V | `[192,576]` | 576 |
| Gate, up | `[1536,576]` | 576 |
| Down | `[576,1536]` | 1536 |
| LM head | `[49152,576]` | 576 |

| Đại lượng | Cận mã chính xác | Số bit signed tối thiểu |
| --- | --- | --- |
| Một tích A12 × W8 | `[-262016,262144]` | 20 |
| Tổng 576 tích | `[-150921216,150994944]` | 29 |
| Tổng 1536 tích | `[-402456576,402653184]` | 30 |

Với mọi partial sum có `n<=1536` tích, cận tuyệt đối `n*262144` nằm trong INT32. Không rounding hoặc saturation trong reduction. Đổi thứ tự cộng không đổi kết quả khi mỗi partial sum được giữ đủ rộng.

**Lý do:** INT32 chứa được cả trường hợp hai mã âm nhỏ nhất nhân nhau; không cần bỏ mã `-128` hoặc `-2048`.

Mỗi Linear nhận trực tiếp mã A12 từ khối tạo đầu vào, không có bước nhân–dịch, rounding hoặc saturation giữa boundary nguồn và MAC. Các boundary đã gộp smoothing được khai báo ở miền gốc trong artifact với `bits = 12`, `scale[i] = s[i] * delta_A`, `axis = -1`. Bản thân mã vẫn là A12 per-tensor trên `x/s`. LM head không smoothing và dùng scale scalar. Artifact giữ các cặp `*.smooth.M/shift` vì tương thích định dạng. Mọi cặp bằng `(32768, 15)`, cho `RNE(q * 32768 / 2^15) = q` với mọi mã A12.

<a id="requantization"></a>
### 4.2. Hệ số nhân–dịch và requantization

Host compile hệ số thực `c` bằng FP64; runtime chỉ nhận mã `M` và shift nguyên `s`. Với precision mantissa `p`:

```text
c = f*2^e, 0.5<=abs(f)<1 khi c!=0
M = RNE(f*2^p)
s = p-e
nếu abs(M)==2^p: M=M/2; s=s-1
nếu c==0: M=0; s=0
requant(q,c) = RNE(q*M/2^s)
```

Nếu `s<0`, dịch trái tích chính xác. Nếu `s>=0`, giữ toàn bộ tích rồi chia RNE. Không làm tròn tích trước khi dịch và không saturation trước bước đã chỉ định tại consumer.

`p` giới hạn trị tuyệt đối mantissa, không bao gồm bit dấu: `abs(M)<2^p`. Hệ số có dấu cần signed `p+1` bit; trường luôn không âm có thể dùng unsigned `p` bit. Giá trị shift được lưu có dấu. Độ rộng tích phải bao gồm độ rộng của cả mã input và M, cùng phần dịch trái nếu có.

Sau Linear, hệ số per-output-row là `delta_A*delta_W[o]/delta_target[o]`. Smoothing nằm trong hệ số requant của khối tạo A12 (§6.3, §8.3, §9), do host compile theo cùng quy tắc nhân–dịch. Hệ số chuyển scale dùng `p=16` và hệ số phi tuyến giữ `p=24`.

**Lý do:** mỗi khối tạo đã có một phép nhân–dịch theo phần tử. Gộp smoothing vào hệ số của khối đó bớt một lần rounding ở mỗi đầu vào Linear decoder.

## 5. KV cache, GQA và vị trí

K sau RoPE và V sau projection được quantize một lần về signed 8, zero-point 0, scale nguồn per-native-KV-head ở mỗi layer. Cache lưu mã `[B,Hkv,L,D]`, không lưu thêm bản nhân rộng theo query head.

Query head `h` dùng KV head `h//3`. Với cache cũ dài `L_prev` và block mới `T`, token mới thứ `j` có vị trí `p=L_prev+j`, `0<=j<T`; yêu cầu `L_prev+T<=512`. Decode một token dùng `p=L_prev`, với `L_prev<=511`. Append giữ nguyên mã và scale của prefix cũ.

Key hợp lệ khi `key_position<=query_position`. Mask là điều kiện hợp lệ riêng; phần tử bị che không tham gia tìm max hoặc tổng Softmax và có giá trị mũ `E=0`. Với batch 1, không padding và causal self-attention hợp lệ, mỗi hàng có ít nhất một key. Hàng không có key hợp lệ là lỗi đầu vào.

| Đại lượng | Miền | Biểu diễn tối thiểu |
| --- | --- | --- |
| Token ID | `0..49151` | Unsigned 16 |
| Position | `0..511` | Unsigned 9 |
| Cache length | `0..512` | Unsigned 10 |

**Lý do:** mask riêng tránh phải dành một mã score làm âm vô cùng; giữ cache cũ nguyên trạng tránh sai số tăng theo số lượt decode.

## 6. RMSNorm

Input được biểu diễn bằng mã `qX` và một scale chung `delta_X` cho vector 576 phần tử. Candidate hiện tại dùng residual signed16 per-tensor nên RMSNorm nhận trực tiếp mã residual và scale scalar tương ứng; không có bước align per-channel trước reduction.

### 6.1. Square, reduction và epsilon

Đặt `Q=sum_i(qX[i]^2)`. Cộng chính xác, không rounding trong reduction. Candidate có input RMSNorm tối đa signed16, nên `Q<=576*2^30<2^40`; unsigned 40 bit đủ chứa tổng. Mã được sign-extend trước phép bình phương.

Biểu diễn `t = mean(x*x)+epsilon` bằng mã unsigned, scale `2^-F_t`. `F_t` là số fractional bit của cấu hình norm:

```text
c_t = delta_X^2 * 2^F_t / 576
(M_t, s_t) = compile(c_t)
epsilon_code = max(1,RNE(1e-5*2^F_t))
t_code = RNE(Q*M_t / 2^s_t) + epsilon_code
```

Nếu `s_t<0`, dịch trái tử thay cho dịch phải. `epsilon_code` lần lượt là `168`, `42950`, `10995116` cho `F_t=24,32,40`; nó dương và không mất epsilon tại vector 0. Độ rộng tích `Q*M_t` và mã `t` được tính từ định dạng input và hệ số từng norm; không ép các scalar rộng này về INT32/INT64 trước khi rounding.

### 6.2. LOD, LUT và một bước Newton

```text
ell = bit_length(t_code) - 1 - F_t
k = floor(ell/2)
m = clip(RNE(t_code / 2^(F_t+2*k-16)), 65536, 262143)
j = floor((m-65536)*B_seed / 196608)
u0 = seed_lut[j]
a = u0*u0
b = RNE(m*a / 2^28)
u1 = RNE(u0*(196608-b) / 2^17)
```

`k` dùng phép chia lấy floor, kể cả khi âm; các phép chia có ký hiệu RNE dùng quy tắc §2. `m` có scale `2^-16`, miền mã `[65536,262143]`; `j` unsigned 5 bit với LUT32 hoặc 6 bit với LUT64. Giá trị seed được chuẩn bị trên host:

```text
seed_lut[j] = RNE(2^14 / sqrt(1 + 3*(j+0.5)/B_seed)), j=0..B_seed-1
```

Seed và `u1` có scale `2^-14`. Với các bước trên, cận mã là:

| Trung gian | Miền mã LUT32 | Miền mã LUT64 | Số bit unsigned đủ chứa |
| --- | --- | --- | --- |
| `u0` | `[8240,16013]` | `[8216,16195]` | 14 |
| `a` | `[67897600,256416169]` | `[67502656,262278025]` | 28 |
| `b` | `[62602,68470]` | `[64033,67033]` | 17 |
| `196608-b` | `[128138,134006]` | `[129575,132575]` | 18 |
| `u0*(196608-b)` | `[1073688480,2145838078]` | `[1073732608,2147052125]` | 31 |
| `u1` | `[8192,16371]` | `[8192,16381]` | 14 |

Các cận này xét toàn miền mantissa, không lấy min/max từ calibration. Payload logic LUT32/LUT64 tương ứng 56/112 byte; container unsigned 16 dùng 64/128 byte. Cấu hình quy định một giá trị `B_seed` cụ thể, không tự đổi bảng giữa các lượt chạy.

### 6.3. Nhân gamma và output

Host gộp gamma và smoothing vào một hệ số per-feature. Với RMSNorm cấp Q/K/V hoặc gate/up:

```text
c_gamma[i] = gamma[i] * delta_X / (s_G[i] * delta_A,G)
qY[i]      = sat_12(RNE(qX[i] * u1 * M_gamma[i] / 2^(s_gamma[i]+14+k)))
```

Với `model.norm` cấp LM head, `c_gamma[i] = gamma[i] * delta_X / delta_A,lm_head`. Host compile thành `(M_gamma[i],s_gamma[i])` với `p=24`. Khoảng shift quan sát trong artifact là 15–32. Đường suy luận dùng hệ số nguyên đã gộp, không cần tensor gamma số thực.

Giữ tích đủ rộng trước bước RNE duy nhất của biểu thức output. Mỗi vector tính một `u1,k`, dùng chung cho mọi feature. Vector input toàn 0 tạo output toàn 0. Mã output là A12 của Linear nhận.

**Lý do:** LUT nhỏ đưa reciprocal square root về miền hẹp; một bước Newton cải thiện seed mà không cần sqrt hoặc phép chia số thực lúc suy luận. Định dạng `t` giữ epsilon ngay cả khi input bằng 0.

## 7. RoPE

ROM dùng position `p=0..511`, pair index `j=0..31`:

```text
omega[j] = 100000^(-2*j/64)
C[p,j] = RNE(D_C*cos(p*omega[j]))
S[p,j] = RNE(D_C*sin(p*omega[j]))
D_C = 2^(b_C-1)-1
```

ROM có 32768 hệ số; `b_C` là độ rộng được khảo sát/chọn trong cấu hình. Scale hệ số là `1/D_C`, zero-point 0; mã sinh được nằm trong `[-D_C,D_C]`. Head và layer dùng chung ROM. Position 0 có `C=D_C,S=0`, nên quay là phép đồng nhất chính xác trước requant output.

Q/K trước quay dùng scale chung trong mỗi head. Với cặp split-half `a=qX[j]`, `b=qX[j+32]`:

```text
n0 = a*C - b*S
n1 = b*C + a*S
qRot[j]    = RNE(n0/D_C)
qRot[j+32] = RNE(n1/D_C)
```

Tích và tổng được giữ chính xác; chỉ rounding sau cộng/trừ. Mã `qRot` giữ scale input, có thể vượt miền mã input; không clip nó trước bước requant sang Q sau RoPE hoặc K cache. Với input signed `b_X`, cận bảo thủ của mỗi tử là `abs(n)<=2*2^(b_X-1)*D_C`; dùng độ rộng signed chứa cả hai đầu cận này.

K đi trực tiếp tới KV8 sau quay; Q chuyển sang định dạng input QK. Chia cho `D_C` là phép chia nguyên có RNE với hằng số ROM đã biết, không thay bằng phép chia xấp xỉ không được đặc tả.

**Lý do:** ROM loại bỏ việc tính sin/cos lúc suy luận. Scale này biểu diễn chính xác hệ số 1 tại position 0; chi phí phép chia hằng số được xét riêng với phép chia biến thiên của Softmax.

## 8. Attention

### 8.1. QK và score

Mỗi head có một scale Q chung cho 64 feature, K dùng scale cache của KV head `h//3`:

```text
A_QK = sum_d(qQ[d]*qK[d])
c_score[h] = delta_Q[h]*delta_K[h//3] / (8*delta_score[h])
qScore = sat_score(requant(A_QK,c_score[h]))
```

Dot-product có 64 tích. Candidate dùng Q signed8 và K signed8, mỗi mã trong `[-128,127]`. Một tích nằm trong `[-16256,16384]`; tổng 64 tích nằm trong `[-1040384,1048576]`, cần signed22 bit. Container accumulator là 32 bit. Scaling thực `1/sqrt(64)=1/8` đã gộp vào hệ số. Áp mask bằng tập key hợp lệ ở §5; không quantize một sentinel số thực.

### 8.2. Softmax bảng mũ trực tiếp

Với score cùng scale trên một hàng và các key hợp lệ:

```text
m = max(qScore[i]) trên key hợp lệ
d[i] = m-qScore[i]                             unsigned 8
E[i] = T_h[d[i]] nếu key hợp lệ và d[i]<128; ngược lại 0
S = sum(E[i])
```

Mỗi query head `h` có một bảng 128 ô, sinh offline từ scale score của head đó:

```text
T_h[d] = RNE(255*exp(-delta_score[h]*d)), d=0..127
```

Host tính bảng trong FP64 rồi lưu vào artifact. Bảng đã lưu là dữ liệu chuẩn; runtime, golden và RTL không tính lại hàm mũ. Khi chuẩn bị, host kiểm tra `T_h[0]=255` và `RNE(255*exp(-delta_score[h]*128))=0`, nên mọi `d>=128` đều cho 0; với bộ tham số hiện hành, ô khác 0 cuối cùng nằm ở `d=118`. Bảng là U8, shape `[9,128]` mỗi layer, tên `model.layers.{l}.self_attn.softmax_exp`. Contract v1.2 không còn hệ số `score_to_index` và LUT mũ dùng chung.

`E` unsigned 8. Có ít nhất một key ở max và `E=255`, nên `255<=S<=512*255=130560`; tổng cần unsigned 17. Mọi phép cộng tổng chính xác. Không có denominator 0 trên hàng hợp lệ.

**Lý do:** mũ chỉ làm tròn một lần từ hàm mũ thực (sai số tối đa 0,5 mã, so với 30,8 mã của LUT32 qua chỉ số ở v1.1), không cần nhân hệ số chỉ số trên đường tra và không có tham số cắt miền. Dung lượng bảng bằng bảng ghép của LUT32. Bằng chứng chọn nằm ở §14.3–14.4.

### 8.3. Chuẩn hóa sau EV (E8) và PV

Softmax không lưu xác suất. `E` đi thẳng vào PV, `S` được cộng song song, rồi mỗi hàng dùng một hệ số chuẩn hóa chung cho 64 chiều của head:

```text
A[h,d] = sum_i(E[i]*qV[i,d])                    signed 25, |A|<=128*S<=16711680
k = floor(log2(S))+5                            12..21
R = RNE(4095*2^k/S)                             unsigned 17, 65521<=R<=131040
U[h,d] = rshift_RNE(A[h,d]*R, k)                |A*R|<2^41, |U|<=524164, signed 21
```

`floor(log2(S))` là vị trí bit 1 cao nhất của `S`. Key bị che có `E=0`. `U` giữ thang của xác suất 12 bit (`delta_P=1/4095`): `U` xấp xỉ `4095*A/S`. Vì vậy requant sau PV giữ nguyên dạng của v1.1 và gộp smoothing của O projection theo query head `h` và chiều `d`:

```text
c_PV[h,d] = delta_P * delta_V[h//3] / (s_O[64h+d] * delta_A,O)
qContext[h,d] = sat_12(requant(U[h,d], c_PV[h,d]))
```

Bảng hệ số có shape `[9, 64]` mỗi layer, precision `p = 16`, M trong `[32770, 65534]`, shift 19–25. Ghép 9 head thành 576 phần tử theo thứ tự head rồi chiều. Kênh `64h+d` của `s_O` khớp với thứ tự này. Context được lưu ở A12 và đưa thẳng vào O projection. Output O được chuyển về scale residual trước khi cộng.

**Lý do:** toán hạng PV là `E` 8 bit thay cho xác suất 12 bit, và chỉ cần một phép chia mỗi hàng thay cho một phép chia mỗi key. Đổi vị trí làm tròn làm mã context khác v1.1; chất lượng được chấm lại ở §14.4.

## 9. FFN và SiLU

Gate/up projection dùng chung đầu vào A12 sau smoothing; output chuyển sang định dạng của từng nhánh. SiLU dùng PWL không đều với hai nhánh ngoài miền:

```text
qGate < B[0]       : qSiLU = 0
B[j]<=qGate<B[j+1] : qSiLU = sat_SiLU(RNE((qGate*A[j]+Beta[j])/2^s[j]))
qGate >= B[M]      : qSiLU = sat_SiLU(requant(qGate,delta_gate/delta_SiLU))
```

Breakpoint là mã nguyên; tại breakpoint nội bộ chọn đoạn bên phải. Các bảng `B,A,Beta,s` được compile theo scale input/output của từng layer. Hai số hạng affine dùng cùng shift trong một đoạn và được cộng chính xác trước RNE; không làm tròn riêng slope term và intercept term.

Hệ số tham chiếu được fit offline trên lưới có dấu `4097` điểm trong `[-T,T]`. Phân đoạn không đều được chọn bằng cải thiện sai số sau lượng tử hóa hệ số; không dùng selection để fit hệ số. `T`, số đoạn và độ chính xác hệ số lấy từ cấu hình cụ thể. LUT/hệ số runtime là các bảng nguyên đã compile; không tính sigmoid/exp hoặc fit lại khi suy luận.

Sau SiLU, tích hai nhánh là phép nhân số nguyên chính xác trước requant. Requant gộp smoothing của down projection theo kênh `j`:

```text
c_prod[j] = delta_SiLU * delta_Up / (s_down[j] * delta_A,down)
qProduct[j] = sat_12(requant(qSiLU[j] * qUp[j], c_prod[j]))
```

Bảng có 1536 hệ số mỗi layer, precision `p = 16`, M trong `[32768, 65534]`, shift 20–27. Mã A12 của tích được đưa thẳng vào down projection. Output down được chuyển về scale residual rồi cộng.

**Lý do:** PWL tính trực tiếp SiLU bằng một nhân–cộng và tìm đoạn; các đoạn không đều dành độ phân giải cho vùng cong thay vì tăng bảng trên toàn miền.

## 10. Residual

Định dạng residual có thể khác định dạng nhánh O/down. Để cộng về target scale `delta_R`, dùng 20 guard fractional bit:

```text
qL_guard = requant(qL,delta_L/delta_R * 2^20)
qR_guard = requant(qR,delta_right/delta_R * 2^20)
qResidual = sat_residual(RNE((qL_guard+qR_guard)/2^20))
```

Mỗi bước align có RNE tại độ chính xác guard; cộng hai mã guard chính xác, rồi RNE và saturation một lần về output. Độ rộng guard được tính theo hệ số và miền nguồn của từng nhánh; không mặc định 48 bit khi dùng scale per-channel. Bản mô phỏng dùng container INT64 cho mã guard và tổng, với cận đã kiểm tra để không clipping trung gian hoặc overflow. Scale per-channel được broadcast theo feature; hai nhánh phải được đưa về cùng target scale tại mỗi feature trước phép cộng.

Các scale residual của candidate là scalar per-tensor và giữ nguyên giữa prefill/decode. Hai nhánh được requantize theo scale scalar target trước phép cộng; guard giữ 20 bit phần lẻ.

**Lý do:** scale riêng theo channel có thể giữ chi tiết của các feature nhỏ khi một feature có outlier lớn. Guard bit giảm sai số khi hai nhánh gần triệt tiêu nhau.

## 11. Embedding, logits và chọn token

Embedding đọc `qW[token_id,:]`, scale hàng `delta_W[token_id]`. Chuyển về định dạng residual đầu tiên bằng hệ số `delta_W[token_id]/delta_embedding`; không coi scale của các hàng khác nhau là cùng scale.

LM head dùng chính bộ mã W đó, input A12 không smoothing, INT32 accumulator như §4. Raw logits có scale per-vocabulary-row `delta_A_lm_head*delta_W[o]`. Chuyển tất cả về scale logits chung trước khi so mã hoặc trả scorer.

Greedy argmax chọn mã logits lớn nhất; khi hòa chọn token ID nhỏ nhất. Scorer nhận giá trị tái dựng theo scale logits chung. Không so trực tiếp các raw accumulator đang có scale khác nhau.

**Lý do:** dùng chung mã W giữ quan hệ embedding/head; scale logits chung làm phép so token có cùng đơn vị.

## 12. Định dạng lưu/nạp

Tất cả giá trị nhiều byte dùng little-endian. Ma trận W row-major `[out,in]`; vector hệ số theo thứ tự output hoặc input feature được ghi trong mapping; cache theo `[B,Hkv,L,D]` native head. Padding bằng 0, không chèn phần tử padding vào reduction logic.

| Định dạng logic | Container chuẩn để trao đổi/lưu |
| --- | --- |
| Mã signed ≤8, gồm W8/K8/V8 | Signed int8 |
| Mã unsigned ≤8 | Unsigned int8 |
| Mã signed 9–16, gồm A12 | Signed int16, sign-extend đúng từ độ rộng logic |
| Mã unsigned 9–16 | Unsigned int16 |
| Mã signed/unsigned 17–32 | Container 32 bit tương ứng |
| Trung gian signed/unsigned 33–64 | Container 64 bit tương ứng |
| Trung gian rộng hơn 64 | Số nguyên đủ rộng; không cắt bớt trước bước rounding/thu hẹp đã quy định |
| Token ID | Unsigned int16 |
| Position/cache length | Unsigned int16; miền logic theo §5 |
| Multiplier `M` | Signed INT32; `p` là số bit giới hạn trị tuyệt đối, thêm một bit dấu |
| Shift `s` | Signed INT8 nếu toàn bộ giá trị trong `[-128,127]`, nếu không Signed INT16 |
| RoPE ROM | Signed int8 cho `b_C=8`, nếu không Signed int16; shape `[512,32]` cho mỗi bảng |
| RMS seed LUT | UQ0.14, lưu trong Signed INT16; epsilon code Signed INT32 |
| Bảng mũ Softmax | Unsigned INT8, shape `[9,128]` mỗi layer; tổng `S` là unsigned 17 bit |
| SiLU PWL | Breakpoint, slope và intercept Signed INT32; shift Signed INT8 nếu vừa miền, ngược lại Signed INT16; một bộ compile cho mỗi layer |

Các container trong bảng là quy ước trao đổi gọn theo độ rộng logic, không phải phép đo bộ nhớ chạy thực tế. Artifact runner Python hiện dùng INT16 cho một số đầu ra Linear cả khi format logic là ≤8 bit, và dùng INT64 cho nhiều phép tính trung gian/residual; các carrier này không phải dự báo thanh ghi/SRAM RTL, RSS hay mức dùng bộ nhớ đỉnh. Bố trí buffer RTL phải dựa trên lịch thực thi và thiết kế datapath cụ thể. Packing này cũng không quy định bus hoặc thanh ghi SoC. Độ rộng logic dùng để thiết kế datapath vẫn là số bit trong contract, kể cả khi container trao đổi rộng hơn. Các bảng hệ số/LUT phải được nạp nguyên vẹn; không lượng tử hóa lần nữa lúc load.

### 12.1. Bộ tham số và artifact v1.2

| Thành phần | Vị trí |
| --- | --- |
| Cấu hình và qparams nguồn (scale W/A/K/V, vector `s`) | [`candidates/w8a12kv8_smoothquant_shared/`](../../quantize/candidates/w8a12kv8_smoothquant_shared/config.json) |
| Calibration trung gian (chỉ train) | `results/numerical/shared_smooth/intermediate_calibration.json` (28 MB, không lưu trong Git; sinh lại bằng lệnh `intermediate` ở dưới) và `intermediate_qparams.safetensors` |
| Artifact runtime | [`artifact_fold/config.json`](../../quantize/results/numerical/shared_smooth/artifact_fold/config.json), `coefficients.safetensors`, `weights.safetensors` trong cùng thư mục |
| Mốc FP32 của gate KV64 | [`fp32_kv64.json`](../../quantize/results/nonlinear/fasteval/fp32_kv64.json) |
| Bản ghi đánh giá | [`baseline_v1.2.json`](../../quantize/results/nonlinear/fasteval/baseline_v1.2.json) (kết quả gate đầy đủ); [`campaign.json`](../../quantize/results/numerical/shared_smooth/campaign.json), khóa `structure_fold`, `verify_v1_2`, `contract_decision_v1_2`. Các khóa `full_result_fold`, `qualification_fold`, `contract_decision` là bản ghi v1.1 |
| Bằng chứng chọn Softmax | [`softmax_d_e8/`](../../quantize/results/nonlinear/softmax_d_e8/campaign.json) |
| Công cụ | [`ptq/experiments/shared_smooth.py`](../../quantize/ptq/experiments/shared_smooth.py), lệnh con có `--fold`; [`ptq/evaluation/fast.py`](../../quantize/ptq/evaluation/fast.py) chấm gate |

Tensor `.M`/`.shift` cùng tiền tố là một cặp cho phép chuyển biểu diễn; thứ tự phần tử theo axis trong `formats`. Bundle hệ số chứa các cặp multiplier–shift, ROM RoPE, LUT RMS, bảng mũ Softmax và bảng PWL theo layer. Qparams frozen được tham chiếu từ candidate nguồn, không chép lại vào bundle. Bundle lưu sẵn được artifact runtime nạp trực tiếp.

`config.json` giữ scale dạng số thực làm metadata; nó không chứa bảng SiLU tham chiếu. Khi chuẩn bị artifact, host lấy segmentation SiLU đã đóng băng từ [`contract_search/combined_high/config.json`](../../quantize/results/numerical/contract_search/combined_high/config.json), biên dịch bảng PWL theo scale của candidate, rồi lưu breakpoint, slope, intercept và shift nguyên trong [`coefficients.safetensors`](../../quantize/results/numerical/shared_smooth/artifact_fold/coefficients.safetensors). Datapath chỉ dùng mã, hệ số nguyên và bảng đã xuất. Artifact runner dùng `ptq/contract/runtime.py`, nạp các multiplier, shift, ROM và LUT từ bundle đã serialize; không tính lại hệ số trong lúc suy luận. `ContractAdapter` vẫn được dùng cho chuẩn bị trên host và các oracle số học, không phải backend của các lần chấm artifact.

V1.1 kế thừa độ rộng của các boundary còn lại, thuật toán và tham số phi tuyến, M16 cho hệ số đổi scale và M24 cho hệ số phi tuyến từ artifact v1 (Phụ lục A); scale boundary được tính lại từ calibration trung gian của candidate mới. V1.2 giữ nguyên mọi thứ của v1.1 trừ Softmax: so với v1.1, bundle bỏ `softmax.exp_lut` và 30 cặp `score_to_index`, thêm 30 bảng `softmax_exp`; `formats` bỏ 30 boundary xác suất P12; mọi tensor khác giống từng bit. Candidate là `w8a12kv8_smoothquant_shared_fold_d_e8`. File `coefficients.safetensors` của v1.2 có 2831646 byte.

Dựng lại từ `quantize/`:

```bash
.venv/bin/python -u -m ptq.experiments.shared_smooth --offline calibrate
.venv/bin/python -u -m ptq.experiments.shared_smooth --offline intermediate
.venv/bin/python -u -m ptq.experiments.shared_smooth --offline --fold prepare
.venv/bin/python -u -m ptq.experiments.shared_smooth --offline --fold structure
.venv/bin/python -u -m ptq.evaluation.fast --fp32-kv64
.venv/bin/python -u -m ptq.evaluation.fast --mode full --out results/local/v12.full.json
.venv/bin/python -u -m ptq.evaluation.fast --write-baseline results/local/v12.full.json
.venv/bin/python -u -m ptq.experiments.shared_smooth --offline --fold verify
```

`--fp32-kv64` chỉ cần khi chưa có mốc FP32. `--write-baseline` lưu kết quả gate làm mốc so cặp cho các lần chấm sau. Với `--fold`, lệnh `full` và `qualify` của v1.1 bị chặn; artifact không gộp vẫn dùng chúng.

`calibrate` ghi vào `calibration/shared_smooth/`; bản trong `candidates/` là bản sao byte-identical của `config.json` và `qparams.safetensors`.

## 13. Dung lượng dữ liệu cố định

| Payload | Dung lượng logic |
| --- | --- |
| W8 decoder | `30*(2*576*576+2*192*576+3*1536*576)=106168320` byte |
| W8 embedding/head dùng chung | `49152*576=28311552` byte |
| Tổng W8 | `134479872` byte = `128.25 MiB` |
| K/V một layer, context 512 | `2*3*512*64=196608` byte |
| K/V 30 layer, context 512 | `5898240` byte = `5.625 MiB` |

Các số này không gồm hệ số, gamma, LUT, padding/alignment hoặc buffer. Bộ W8 của v1.1 và v1.2 gồm 211 ma trận INT8; `weights.safetensors` có payload mã 134479872 byte và file serialize 134502896 byte. Thay độ rộng trung gian không làm giảm payload W/KV đã cố định.

### 13.1. Ảnh hưởng của gộp smoothing tới datapath

Đây là ước tính theo độ rộng trong contract, chưa phải số đo RTL:

- Không còn phép đổi scale A12 trước Linear; hệ số smoothing riêng của 7 Linear mỗi layer không còn cần cho suy luận.
- Bảng hệ số mới: PV `[9, 64]` và tích FFN `[1536]` mỗi layer. Số cặp hệ số nhân–dịch mỗi layer giảm từ 6154 xuống 3264.
- Context lưu 12 bit thay vì 8 bit (+144 KiB ở `T = 512`); tích FFN lưu 12 bit thay vì 16 bit (−384 KiB ở `T = 512`).

## 14. Điều kiện kiểm chứng

### 14.1. Đối chiếu số nguyên

- Golden integer và RTL thực hiện cùng bộ mã W, hệ số, LUT và quy tắc trong cấu hình được chọn phải khớp từng mã tại các biên quan sát.
- Full forward và prefill/decode cho cùng token/vị trí phải tạo cùng mã logits. Không dùng scale chung cho cả prompt hoặc dữ liệu tương lai để chọn định dạng của token hiện tại.
- Cache append giữ nguyên prefix K/V; mỗi token mới được quantize đúng một lần. Masked key không góp vào max hoặc tổng normalization.
- Oracle số học dùng số nguyên đủ rộng hoặc phân số độc lập, gồm số âm, half-step, saturation, cực trị, cancellation, vị trí 0/511, PWL breakpoint, vector norm 0, attention uniform/peaked và độ dài 512.
- Load/save không thay mã W/hệ số/LUT hoặc thứ tự feature/head. Greedy dùng cùng quy tắc hòa điểm ở §11.

### 14.2. Bằng chứng từ backend khảo sát

Phép đo riêng từng biên và từng hàm khi chọn v1 dùng frozen fake-quant làm nền. Campaign cũ lưu các phép đo 483 boundary và các phép thử phi tuyến trong [campaign.json](../../quantize/results/numerical/contract_search/campaign.json). Đợt cải thiện lưu 28 factor Quick8, cấu hình được chọn và toàn bộ phép đo qualification trong [campaign.json](../../quantize/results/numerical/contract_improvement/campaign.json). Quick8 chỉ để xếp hạng; Full64 PPL mới kiểm gate PPL trên selection.

Các cấu hình kết hợp dùng phép toán nguyên cho requant, residual, nonlinear và các bước thu hẹp. MAC lớn được mô phỏng bằng GEMM FP64 trên mã nguyên. Cận **tổng trị tuyệt đối các tích**, không chỉ cận tổng sau triệt tiêu, nằm dưới `2^53`:

| Reduction | Cận đủ dùng |
| --- | --- |
| Linear A12×W8, tối đa 1536 tích | `1536*2048*128=402653184` |
| Q8×K8, 64 tích | `64*128*128=2^20` |
| EV, 512 tích | `512*255*128=16711680<2^24` |

Vì từng tích và mọi partial sum đều là số nguyên biểu diễn chính xác, FP64 GEMM cho cùng accumulator như reduction số nguyên trong các miền này. Với candidate hiện tại, RMSNorm nhận tối đa mã signed16 nên square/reduction `Q<=576*2^30<2^40`; runner cộng Q bằng số nguyên, không dựa vào FP64 để cộng chính xác.

Đây là backend mô phỏng mã, chưa phải phần mềm golden integer thuần kernel số nguyên hoặc bằng chứng RTL/synthesis. Bản phần mềm số nguyên được hiện thực từ contract vẫn cần regression với bộ mã đã xuất.

### 14.3. Quality gate trên selection

Dùng [protocol PTQ hiện có](../../quantize/plans/ptq_plan.md#ptq-quality-protocol), trừ gate decode: từ v1.2, decode được chấm trên cả 64 cửa sổ selection (KV64) thay cho 8 cửa sổ.

| Phép đo | Dữ liệu | Điều kiện |
| --- | --- | --- |
| PPL full | 64 cửa sổ selection × 512 token, 32704 target | Tỷ lệ PPL không quá `1.05` so với FP32 PPL `22.574714201210707` (ngưỡng `23.703449911271242`). |
| PIQA | 919 câu selection; chấm tổng LL phần đáp án | Ít nhất **605/919 câu đúng**, tức giảm không quá 20 câu (0.0218 accuracy) so với FP32 `625/919`. |
| Decode KV64, prefill 32 | 64 cửa sổ × 64 target (vị trí 32–95) | Tỷ lệ PPL không quá `1.05` so với FP32 PPL `32.031451066417056` (ngưỡng `33.63302361973791`). |
| Decode KV64, prefill 448 | 64 cửa sổ × 64 target (vị trí 448–511) | Tỷ lệ PPL không quá `1.05` so với FP32 PPL `15.957305091950328` (ngưỡng `16.755170346547846`). |
| Giải mã bằng cache | 8 cửa sổ × prefill 32 và 448 | Kiểm tra cứng: mã logits khi giải mã bằng KV cache khớp từng bit với full forward; prefix cache giữ nguyên. |

64 target decode bao gồm token đầu ngay sau prompt. Gate KV64 lấy NLL từ các hàng logits của full forward trên cửa sổ 512 token: target ở vị trí `p..p+63` dùng hàng `p-1..p+62`. Cách này cho cùng kết quả với giải mã bằng cache vì hai đường cho cùng mã logits; kiểm tra cứng trên 8 cửa sổ chạy giải mã bằng cache thật trong mỗi lần chấm. Mốc FP32 tính cùng cách trong [`fp32_kv64.json`](../../quantize/results/nonlinear/fasteval/fp32_kv64.json); trên 8 cửa sổ chuẩn nó tái lập mốc cũ `26.676072498453824` và `12.019438254052904` với sai lệch tương đối dưới `3e-7`. Gate áp dụng PPL tổng hợp riêng từng regime, không áp một ngưỡng mới cho từng cửa sổ lẻ. KL và top-1 agreement là phép đo chẩn đoán, không thay thế các gate này. Heldout chỉ dùng khi xác nhận phương án đã chốt theo [kế hoạch TinyLLM](../PLAN.md) và [D06](../DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế).

Gate PIQA được nới **sau khi** thấy candidate v1.1 đạt 605/919, do owner TinyLLM quyết định ngày 2026-12-08. Lý do: PPL toàn selection tốt hơn v1, và PIQA thay đổi nhiều trong phạm vi nhiễu (hai biến thể chỉ khác cách gộp đều được 605 câu nhưng khác dự đoán ở 56 câu). Vì ngưỡng được chọn sau khi xem kết quả selection, khi xác nhận heldout theo [D06](../DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế) phải báo rõ ngưỡng PIQA nào được dùng.

Gate decode chuyển từ 8 cửa sổ sang KV64 **sau khi** xem kết quả so Softmax, do owner TinyLLM quyết định ngày 2026-12-13. Với gate 8 cửa sổ, bảng mũ trực tiếp (D · E8) trượt prefill 448 (tỷ lệ `1.0538`) còn bảng LUT32 của v1.1 (I · E8) qua (`1.0472`). Trên KV64, cả hai đều qua (D `1.0394`, I `1.0406`); hiệu NLL mỗi token D − I có khoảng tin cậy 95% bootstrap theo cửa sổ chứa 0 ở PPL64, KV64 prefill 32 và 448; PIQA hòa 612–612 (29 câu chỉ một bên đúng mỗi phía). Owner chọn D · E8 vì dễ đặc tả và kiểm chứng hơn, phần cứng như nhau. 64 cửa sổ KV64 là các cửa sổ selection đã dùng cho PPL, không phải dữ liệu validation mới. Khi xác nhận heldout phải báo rõ gate decode nào được dùng. Bằng chứng và giao thức ghi trước nằm trong [`softmax_d_e8/`](../../quantize/results/nonlinear/softmax_d_e8/campaign.json).

### 14.4. Kết quả v1.2 trên selection

Trong 453 boundary format, v1.2 có 122 signed8, 211 signed12 và 120 signed16. So với v1.1, 30 boundary xác suất unsigned P12 không còn; các boundary khác giữ nguyên độ rộng và scale. Cấu hình dùng RMS seed64, RoPE16, Softmax bảng mũ trực tiếp với chuẩn hóa E8, SiLU PWL32 đoạn với ngưỡng 8, guard20.

| Phép đo | v1.1 | v1.2 | Gate v1.2 |
| --- | ---: | ---: | --- |
| Full64 PPL | 23.3917105546 (tỷ lệ 1.03619) | 23.4265626307 (tỷ lệ 1.03773) | ≤ 23.7034499113 |
| PIQA | 605/919 | 612/919 | ≥ 605 |
| KV64, prefill 32 | 33.2297735810 (tỷ lệ 1.03741) | 33.0496937492 (tỷ lệ 1.03179) | ≤ 33.6330236197 |
| KV64, prefill 448 | 16.5626447836 (tỷ lệ 1.03793) | 16.5863133542 (tỷ lệ 1.03942) | ≤ 16.7551703465 |
| Cache 8 cửa sổ, prefill 32 (tham khảo) | 27.3758180894 | 27.4646935299 | — |
| Cache 8 cửa sổ, prefill 448 (tham khảo) | 12.6102014029 | 12.6656207120 | — |

Kiểm tra cứng đều đạt: 16 lượt giải mã bằng cache cho mã logits khớp bit với full forward và giữ nguyên prefix; runtime tham chiếu `runtime.py` và runtime nhanh cho cùng mã logits trên hai cửa sổ; nạp lại artifact khớp bit; greedy hai prompt hợp lệ. Kiểm tra cấu trúc: cả 211 Linear có hệ số trước MAC bằng `(32768, 15)`, và mọi boundary nguồn của Linear là 12 bit. Không dùng heldout. Kết quả đầy đủ nằm trong [`baseline_v1.2.json`](../../quantize/results/nonlinear/fasteval/baseline_v1.2.json); quyết định, khoảng dư và số của v1.1 trên KV64 nằm trong [`campaign.json`](../../quantize/results/numerical/shared_smooth/campaign.json), khóa `contract_decision_v1_2`.

Chấm riêng từng thay đổi theo [D03](../DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế), trên cùng bộ tham số v1.1:

| Thay đổi | Full64 PPL | PIQA | KV64 prefill 32 | KV64 prefill 448 |
| --- | ---: | ---: | ---: | ---: |
| Chỉ E8, giữ bảng LUT32 | 23.4751081759 | 612 | 33.2635028707 (1.03846) | 16.6053815414 (1.04061) |
| Chỉ bảng mũ trực tiếp, giữ P12 | 23.4136 | 610 | chưa đo | chưa đo |
| Cả hai (v1.2) | 23.4265626307 | 612 | 33.0496937492 (1.03179) | 16.5863133542 (1.03942) |

Phép đo "chỉ bảng mũ trực tiếp" được đo ngày 2026-12-12 với gate 8 cửa sổ (cache `26.6861` và `12.3462`, đều đạt) trong [ghi chú attention](../notes/attention_softmax_rope.md); owner quyết định không đo lại trên KV64.

So từng cửa sổ Full64 với v1.1, NLL trung bình mỗi token tăng `0.00149` (sai số chuẩn `0.00210`; 30/64 cửa sổ tốt hơn); chênh lệch này chưa đủ để kết luận v1.2 khác v1.1. PIQA thêm 33 câu đúng và mất 26 câu. Gate có khoảng dư nhỏ nhất là KV64 prefill 448: tỷ lệ `1.03942`, còn khoảng 0.169 PPL tới ngưỡng.

## Phụ lục A. Mốc đối chiếu v1

V1 chọn candidate `combined_min_1pct_residual16_m16`, dùng [W8A12KV8 SmoothQuant alpha 0.5](../../quantize/candidates/w8a12kv8_smoothquant/config.json), [qparams và vector smoothing riêng từng Linear](../../quantize/candidates/w8a12kv8_smoothquant/qparams.safetensors) và [số đo calibration trung gian chỉ từ train](../../quantize/results/numerical/intermediate_calibration.json). Bundle đã đánh giá gồm [config](../../quantize/results/numerical/contract_improvement/artifacts/combined_min_1pct_residual16_m16/config.json), [hệ số](../../quantize/results/numerical/contract_improvement/artifacts/combined_min_1pct_residual16_m16/coefficients.safetensors) và [bộ mã W8 dùng chung trong campaign v1](../../quantize/results/numerical/contract_improvement/weights.safetensors). Cách tái lập đợt khảo sát nằm trong [README quantize](../../quantize/README.md#tái-hiện-các-thí-nghiệm-trước).

Ở v1, output RMSNorm là signed12 theo scale riêng của boundary, context là signed8 per-tensor với hệ số PV theo query head, và tích FFN là signed16 per-tensor với hệ số vô hướng. Trước MAC, từng Linear đổi boundary nguồn sang A12 bằng hệ số per-input-feature `delta_source[i]/(s[i]*delta_A)`. LM head bỏ thành phần `s[i]`.

### A.1. Kết quả lựa chọn v1 trên selection

Gate PIQA của v1 cho phép accuracy giảm tối đa 0.02 so với FP32 `625/919`, tương đương ít nhất 607 câu đúng. PPL và hai gate decode dùng cùng ngưỡng ở §14.3.

Cấu hình được đề xuất là `combined_min_1pct_residual16_m16`. Trong 483 điểm format, nó dùng 152 boundary signed8, 151 signed12, 150 signed16 và 30 xác suất unsigned P12; tất cả 60 residual đều signed16 per-tensor. Product FFN và nhánh O/down cũng giữ 16 bit. Độ chính xác hệ số chuyển scale là `p=16`; hệ số phi tuyến giữ `p=24`. W8A12KV8 SmoothQuant và toàn bộ thuật toán/hàm phi tuyến của `combined_high` được giữ nguyên: RMS seed64, RoPE16, Softmax LUT32 với `c=8` và P12 rời rạc, SiLU PWL32 đoạn với ngưỡng8, guard20. Scale từng điểm và axis nằm trong candidate `config.formats`.

| Candidate | Full PPL / gate 23.7034499113 | PIQA / gate ≥607 | Cache32 / gate 28.0098761234 | Cache448 / gate 12.6204101668 | Kết quả |
| --- | ---: | ---: | ---: | ---: | --- |
| `combined_high` | 22.8212126292 (+1.0919% so FP32) | 612/919; giảm 0.014146 | 26.8071147129 | 12.1201981256 | Đạt mọi gate |
| `combined_min_1pct_residual16_m16` | 23.4638382551 (+3.9386%; đạt) | 612/919; giảm 0.014146 (đạt) | 27.5900298472 (đạt) | 12.5235182415 (đạt) | Đạt mọi gate selection |
| `combined_mixed` | 26.4760330739 (+17.2818%) | Không chạy sau khi trượt PPL | Không chạy sau khi trượt PPL | Không chạy sau khi trượt PPL | Loại: trượt PPL |
| `combined_guarded_fused` | 25.6511196453 (+13.6277%) | Không chạy sau khi trượt PPL | Không chạy sau khi trượt PPL | Không chạy sau khi trượt PPL | Loại: trượt PPL |

PPL full dùng 64 cửa sổ selection, 32704 target; PIQA dùng 919 câu. Cache mỗi regime tổng hợp 8 lượt, 512 target; cả hai tỷ lệ PPL đều dưới 1.05 so với FP32. Cả 16 cache case giữ nguyên prefix và cho mã logits khớp bit giữa full forward và cached decode. Greedy 2 prompt và reload artifact cũng qua kiểm tra. Candidate đạt các gate software selection trên selection; campaign không dùng heldout để lựa chọn.

### A.2. So sánh tài nguyên các candidate v1

| Candidate | Trạng thái gate | Boundary payload / container ở context 512 (byte) | Coefficient tensors, gồm bảng / file serialize (byte) | ROM/LUT/RMS/PWL subset (byte) | Phép normalize Softmax trong dense shape 512 |
| --- | --- | ---: | ---: | ---: | ---: |
| `combined_high` | Đạt | 670826496 / 723910656 | 2279200 / 2485984 | 78540 | 2359296, P12 rời rạc |
| `combined_min_1pct_residual16_m16` | Đạt mọi gate selection | 483016704 / 562790400 | 2279200 / 2485984 | 78540 | 2359296, P12 rời rạc |
| `combined_mixed` | Trượt PPL | 451215360 / 533299200 | 2668348 / 2881060 | 36348 | 2359296, P12 rời rạc |
| `combined_guarded_fused` | Trượt PPL | 432733056 / 485683200 | 2679858 / 2893066 | 36348 | 294912, E8+S17 ghép |

Boundary payload cộng tất cả tensor tại context512; hai số này không phải peak SRAM hoặc carrier Python thực tế. Phép normalize là số đếm theo dense software shape; causal mask có thể giảm công việc đã schedule. Cột coefficient tensor cộng cả bảng; cột ROM/LUT/RMS/PWL nêu riêng phần bảng nên là số tham khảo nằm trong cột tổng, không cộng thêm. So với prepared `combined_high`, candidate giảm boundary payload khoảng 28.0% và container bytes khoảng 22.3%; coefficient tensor payload và file serialize không đổi. Precision M16 chưa giảm kích thước file vì tensor M vẫn dùng container INT32. Bảng so sánh hai cấu hình này lấy bundle từ cùng campaign. Bundle chung không gồm 134479872 byte W và 5898240 byte KV ở context512.

`combined_mixed` và `combined_guarded_fused` có payload boundary nhỏ hơn nhưng trượt PPL. Payload cộng qua các biên chỉ là proxy dung lượng/traffic của graph, không phải peak SRAM hoặc diện tích FPGA. Kết quả còn phụ thuộc lịch streaming và cách dùng lại datapath. Chưa có số liệu synthesis area, timing hoặc power.
