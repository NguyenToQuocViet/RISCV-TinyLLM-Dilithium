# Numerical contract v1.1 — SmolLM2-135M / W8A12KV8 SmoothQuant, smoothing chung

**Trạng thái:** v1.1 là bản kế tiếp của [numerical contract v1](numerical_contract_v1.md). Nó gồm một thay đổi có tên `shared_smooth_fold`: Q/K/V dùng chung một vector smoothing, gate/up cũng vậy, và smoothing của mọi Linear được gộp vào khối tạo ra đầu vào của Linear đó. Mọi quy tắc không nêu ở đây giữ nguyên như v1. Candidate đạt các gate software selection của v1.1 tại §7, trong đó gate PIQA được nới so với v1. Heldout và chi phí phần cứng chưa được đánh giá; giới hạn về backend mô phỏng giống v1.

## 1. Thay đổi so với v1

| Mục v1 | v1 | v1.1 |
|---|---|---|
| §1 Tham số nguồn | Vector `s` riêng cho từng Linear | `s` chung cho (Q, K, V) và cho (gate, up); O, down giữ `s` riêng (§2) |
| §3, §4.2 Input Linear | Boundary nguồn được đổi sang A12 bằng hệ số smoothing trước mỗi Linear | Boundary nguồn đã là A12; không có bước đổi scale trước Linear (§3) |
| §6.3 Output RMSNorm | Signed 12, scale riêng của boundary | A12 của Linear nhận; `γ/s` gộp vào hệ số gamma (§4.1) |
| §8.3 Context | Signed 8 per-tensor; hệ số PV theo query head | A12 của O; hệ số PV theo (head, chiều) (§4.2) |
| §9 Tích hai nhánh FFN | Signed 16 per-tensor; hệ số vô hướng | A12 của down; hệ số theo kênh (§4.3) |
| §14.3 Gate PIQA | ≥ 607/919 | ≥ 605/919 (§6) |

Số boundary theo độ rộng: 122 signed8, 211 signed12, 120 signed16 và 30 xác suất unsigned P12, tổng 483 như v1. So với v1, 30 boundary context chuyển từ signed8 và 30 boundary tích FFN chuyển từ signed16 sang signed12.

## 2. Smoothing chung

Với nhóm Linear `G` nhận cùng một tensor đầu vào, `G ∈ {(Q, K, V), (gate, up)}` ở mỗi layer:

```text
xmax[i]   = max |x[i]| trên train, giống nhau cho mọi Linear trong G
wmax_G[i] = max_{L ∈ G} max_o |W_L[o,i]|
s_G[i]    = xmax[i]^alpha / wmax_G[i]^(1-alpha), alpha = 0.5
```

Kênh có `xmax[i] = 0` hoặc `wmax_G[i] = 0` giữ `s_G[i] = 1`. Mọi Linear trong `G` dùng cùng `s_G`. Vì đầu vào sau smoothing `x/s_G` giống nhau, scale A12 per-tensor `delta_A,G` calibrate theo MinMax cũng giống nhau cho cả nhóm. O và down có một Linear dùng mỗi đầu vào, nên `s` được tính như v1. LM head không smoothing.

Host chuẩn bị `W'_L[o,i] = W_L[o,i] * s_G[i]`. Bộ mã W8 vì vậy khác v1 ở mọi Linear có `s` đổi; embedding/LM head giữ quy tắc dùng chung một bộ mã như v1.

**Lý do:** khi một tensor cấp cho nhiều Linear, chỉ dùng chung `s` và `delta_A` mới cho phép lưu đúng một bản A12 cho cả nhóm.

## 3. Đầu vào Linear

Mỗi Linear nhận trực tiếp mã A12 signed 12, `[-2048, 2047]`, của `x/s` với scale per-tensor `delta_A`:

```text
acc[m,o] = sum_i(qA[m,i] * qW'[o,i])
```

Không có bước nhân–dịch, rounding hoặc saturation giữa boundary nguồn và MAC. Tích, accumulator INT32 và requant đầu ra giữ như v1 §4.1–4.2.

Trong artifact, mã A12 được khai báo như một boundary ở miền gốc: `bits = 12`, `scale[i] = s[i] * delta_A`, `axis = -1`. Đây là cách ghi để tên boundary vẫn chỉ tensor gốc; bản thân mã là A12 per-tensor trên `x/s`. Artifact vẫn lưu cặp `*.smooth.M/shift` cho tương thích định dạng; mọi cặp này bằng `(32768, 15)`, và `RNE(q * 32768 / 2^15) = q` với mọi mã A12.

## 4. Gộp smoothing vào khối tạo

Smoothing được gộp vào hệ số requant sẵn có của khối tạo ra đầu vào Linear. Các hệ số được compile trên host bằng FP64 theo v1 §4.2.

### 4.1. RMSNorm → Q/K/V, gate/up, LM head

Thuật toán RMSNorm giữ như v1 §6.1–6.2. Chỉ hệ số gamma đổi:

```text
c_gamma[i] = gamma[i] * delta_X / (s_G[i] * delta_A,G)
qY[i]      = sat_12(RNE(qX[i] * u1 * M_gamma[i] / 2^(s_gamma[i]+14+k)))
```

Với `model.norm`, `c_gamma[i] = gamma[i] * delta_X / delta_A,lm_head`. Hệ số gamma giữ độ chính xác `p = 24` như v1. Khoảng shift quan sát trong artifact: 15–32.

### 4.2. PV → O

QK, Softmax và P12 giữ như v1 §8.1–8.3. Requant sau PV đổi từ hệ số theo query head sang hệ số theo (head `h`, chiều `d`):

```text
c_PV[h,d] = delta_P * delta_V[h//3] / (s_O[64h+d] * delta_A,O)
qContext[h,d] = sat_12(requant(A_PV[h,d], c_PV[h,d]))
```

Bảng hệ số có shape `[9, 64]` mỗi layer, precision `p = 16`, M trong `[32770, 65534]`, shift 19–25. Ghép 9 head thành 576 phần tử theo thứ tự head rồi chiều như v1; kênh `64h+d` của `s_O` khớp với thứ tự này.

### 4.3. Tích hai nhánh FFN → down

SiLU giữ như v1 §9. Requant của tích đổi từ hệ số vô hướng sang hệ số theo kênh `j`:

```text
c_prod[j] = delta_SiLU * delta_Up / (s_down[j] * delta_A,down)
qProduct[j] = sat_12(requant(qSiLU[j] * qUp[j], c_prod[j]))
```

Bảng có 1536 hệ số mỗi layer, precision `p = 16`, M trong `[32768, 65534]`, shift 20–27.

**Lý do:** mỗi khối tạo đã có một phép nhân–dịch theo phần tử; đổi hệ số của nó thay cho một phép đổi scale riêng trước Linear. Mỗi đầu vào Linear bớt một lần rounding. Context được lưu ở A12 thay vì signed8.

## 5. Bộ tham số và artifact

| Thành phần | Vị trí |
|---|---|
| Cấu hình và qparams nguồn (scale W/A/K/V, vector `s`) | [`candidates/w8a12kv8_smoothquant_shared/`](../../quantize/candidates/w8a12kv8_smoothquant_shared/config.json) |
| Calibration trung gian (chỉ train) | `results/numerical/shared_smooth/intermediate_calibration.json` (28 MB, không lưu trong Git; sinh lại bằng lệnh `intermediate` ở dưới) và `intermediate_qparams.safetensors` |
| Artifact runtime | [`artifact_fold/config.json`](../../quantize/results/numerical/shared_smooth/artifact_fold/config.json), `coefficients.safetensors`, `weights.safetensors` trong cùng thư mục |
| Bản ghi đánh giá | [`campaign.json`](../../quantize/results/numerical/shared_smooth/campaign.json), khóa `full_result_fold`, `qualification_fold`, `structure_fold`, `contract_decision` |
| Công cụ | [`ptq_shared_smooth.py`](../../quantize/ptq_shared_smooth.py), lệnh con có `--fold` |

Độ rộng boundary, thuật toán và tham số phi tuyến, M16 cho hệ số đổi scale và M24 cho hệ số phi tuyến được lấy nguyên từ artifact v1. Scale boundary được tính lại từ calibration trung gian của candidate mới. Bộ mã W8 là riêng của v1.1 vì `W' = W * s` đổi; payload vẫn là 134479872 byte. File `coefficients.safetensors` là 2801844 byte.

Dựng lại từ `quantize/`:

```bash
.venv/bin/python -u ptq_shared_smooth.py --offline calibrate
.venv/bin/python -u ptq_shared_smooth.py --offline intermediate
.venv/bin/python -u ptq_shared_smooth.py --offline --fold prepare
.venv/bin/python -u ptq_shared_smooth.py --offline --fold structure
.venv/bin/python -u ptq_shared_smooth.py --offline --fold full
.venv/bin/python -u ptq_shared_smooth.py --offline --fold qualify
```

`calibrate` ghi vào `calibration/shared_smooth/`; bản trong `candidates/` là bản sao byte-identical của `config.json` và `qparams.safetensors`.

## 6. Quality gate

Giữ protocol, dữ liệu và các gate PPL/cache của v1 §14.3. Gate PIQA của v1.1 là **ít nhất 605/919 câu đúng**, tức giảm không quá 20 câu (0.0218 accuracy) so với FP32 `625/919`. Gate của v1 là 607/919.

Gate này được nới **sau khi** thấy candidate đạt 605/919, do owner TinyLLM quyết định ngày 2026-12-08. Lý do: PPL toàn selection tốt hơn v1, và PIQA thay đổi nhiều trong phạm vi nhiễu (hai biến thể chỉ khác cách gộp đều được 605 câu nhưng khác dự đoán ở 56 câu). Vì ngưỡng được chọn sau khi xem kết quả selection, khi xác nhận heldout theo [D06](../DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế) phải báo rõ ngưỡng PIQA nào được dùng.

## 7. Kết quả trên selection

| Phép đo | v1 | v1.1 | Gate v1.1 |
|---|---:|---:|---|
| Full64 PPL | 23.4638382551 (+3.9386%) | 23.3917105546 (+3.6191%) | ≤ 23.7034499113 |
| PIQA | 612/919 | 605/919 | ≥ 605 |
| Cache prefill 32 | 27.5900298472 | 27.3758180894 | ≤ 28.0098761234 |
| Cache prefill 448 | 12.5235182415 | 12.6102014029 (tỷ lệ 1.04915) | ≤ 12.6204101668 |

Kiểm tra cứng đều đạt: đủ coverage, 16 cache case cho mã logits khớp bit giữa full forward và cached decode, prefix cache giữ nguyên, reload artifact khớp bit, greedy hai prompt hợp lệ. Kiểm tra cấu trúc: cả 211 Linear có hệ số trước MAC bằng `(32768, 15)`, và mọi boundary nguồn của Linear là 12 bit. Không dùng heldout.

So từng cửa sổ Full64 với v1, NLL trung bình mỗi token thay đổi `-0.00308` (sai số chuẩn `0.00201`; 35/64 cửa sổ tốt hơn); chênh lệch này chưa đủ để kết luận v1.1 tốt hơn v1. Biên của cache prefill 448 chỉ còn khoảng 0.01 PPL; đây là gate dễ trượt nhất khi thêm thay đổi khác.

Biến thể dùng smoothing chung nhưng chưa gộp (vẫn đổi scale trước Linear) được đo trong cùng campaign: Full64 23.5544458978 (+4.3400%), PIQA 605/919. Gộp smoothing giảm NLL so với biến thể này `0.00693` mỗi token (sai số chuẩn `0.00265`).

## 8. Ảnh hưởng tới datapath

Đây là ước tính theo độ rộng trong contract, chưa phải số đo RTL:

- Không còn phép đổi scale A12 trước Linear; hệ số smoothing riêng của 7 Linear mỗi layer không còn cần cho suy luận.
- Bảng hệ số mới: PV `[9, 64]` và tích FFN `[1536]` mỗi layer. Số cặp hệ số nhân–dịch mỗi layer giảm từ 6154 xuống 3264.
- Context lưu 12 bit thay vì 8 bit (+144 KiB ở `T = 512`); tích FFN lưu 12 bit thay vì 16 bit (−384 KiB ở `T = 512`).
