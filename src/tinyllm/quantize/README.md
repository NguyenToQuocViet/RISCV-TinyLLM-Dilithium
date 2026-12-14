# Lượng tử hóa SmolLM2-135M

Luồng hiện hành dùng [numerical contract v2.0](../docs/design/numerical_contract.md)
với `w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`. Bộ tham số giữ smoothing đã gộp,
RoPE16 và Softmax D·E8, dùng R192 cho RMSNorm, bảng SiLU S12 sinh từ hàm thực và 8 bit lẻ khi cộng residual. Chỉ hiệu chỉnh trên tập train và chấm trên tập selection.
Giữ riêng tập heldout.

## Tìm mã nguồn

| Thư mục | Nội dung |
| --- | --- |
| [ptq/reference/](ptq/reference/) | Tải mô hình, chuẩn bị dữ liệu và chạy chuẩn FP32 |
| [ptq/calibration/](ptq/calibration/) | Mô phỏng lượng tử hóa, hiệu chỉnh và kiểm tra tham số |
| [ptq/contract/](ptq/contract/) | Số học nguyên, biên dịch bộ tham số, tìm cấu hình và chạy suy luận |
| [ptq/evaluation/](ptq/evaluation/) | Chấm điểm, kiểm tra ngưỡng, ước tính bộ nhớ và chạy Fast Eval |
| [ptq/experiments/](ptq/experiments/) | So sánh ứng viên PTQ, các biến thể A8 và smoothing dùng chung |
| [tests/](tests/) | Kiểm thử hồi quy và mô hình nhỏ dùng chung |

Mã Python nằm trong `ptq/`. Dữ liệu và đầu ra nằm ngoài gói, cùng cấp với `ptq/`.
Ví dụ, `ptq/calibration/` chứa mã hiệu chỉnh, còn `calibration/` chứa tham số đã sinh.

## Cài đặt

Chạy từ gốc kho mã trên Linux x86_64 với Python 3.12. Các lệnh tiếp theo chạy trong `quantize/`.

```bash
cd src/tinyllm/quantize
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m pip check
.venv/bin/python -m pytest -q
```

[Fast Eval](ptq/evaluation/fast.py) đọc `config.json`, `coefficients.safetensors` và `weights.safetensors`
trong [artifact_fold/](results/numerical/shared_smooth/artifact_fold/). Nếu đã có đủ ba tệp, có thể chấm ngay.

**Khi mới tải kho mã**, Git không có trọng số. Chạy `.venv/bin/python -m ptq.reference.fp32 fetch`
để tải đúng phiên bản mô hình được cố định trong [ptq/reference/fp32.py](ptq/reference/fp32.py).
Sau đó chạy bốn bước `calibrate`, `intermediate`, `--fold prepare` và `--fold structure`
theo [mục 12.1 của contract](../docs/design/numerical_contract.md#121-bộ-tham-số-và-artifact-v20).
Các bước này có thể ghi lại tệp cùng tên trong `results/numerical/shared_smooth/`.

## Chấm v2.0

Để chấm đầy đủ, chạy một lệnh. Thư mục `results/local/` dành cho kết quả cá nhân và được Git bỏ qua.

```bash
.venv/bin/python -m ptq.evaluation.fast --mode full --out results/local/v2.full.json
```

| Mốc | Cửa sổ PPL | PIQA | Kiểm tra KV cache |
| --- | ---: | ---: | --- |
| `quick4`, `quick8`, `quick16` | 4, 8 hoặc 16 | — | — |
| `screen` | 16 | 230 câu | Ca 0 và 4, mỗi ca hai độ dài |
| `full` | 64 | 919 câu | Gate KV64: 64 cửa sổ × prefill 32 và 448, decode 64 token; kiểm tra cứng trên 8 ca giải mã bằng cache |

Chỉ kết luận đạt khi `full` trả về `status=complete` và `gates.pass_v1_3=true`.
[Ngưỡng](../docs/design/numerical_contract.md#143-quality-gate-trên-selection), có từ v1.3 và giữ nguyên ở v2.0, yêu cầu PIQA **ít nhất 605/919**,
PPL và KV64 không vượt 1,05 lần FP32, mã logits và tiền tố KV khớp. Gate KV64 cần [mốc FP32](results/nonlinear/fasteval/fp32_kv64.json);
nếu thiếu, tạo bằng `--fp32-kv64`. Xem [kết quả chuẩn](results/nonlinear/fasteval/baseline_v2.json).
[Thời gian đã đo](results/nonlinear/fasteval/timing_v1.1.json) và [kết quả chuẩn v1.1](results/nonlinear/fasteval/baseline_v1.1.json) là của artifact v1.1.

Khi sàng lọc nhiều phương án, có thể chấm tăng dần và dùng lại các phép đo đã hoàn tất.

```bash
OUT=results/local
.venv/bin/python -m ptq.evaluation.fast --mode quick4 --out "$OUT/v2.quick4.json"
.venv/bin/python -m ptq.evaluation.fast --mode screen --reuse "$OUT/v2.quick4.json" --out "$OUT/v2.screen.json"
.venv/bin/python -m ptq.evaluation.fast --mode full --reuse "$OUT/v2.screen.json" --out "$OUT/v2.full.json"
```

- `--reuse` yêu cầu cùng mã nguồn, dữ liệu, bộ tham số, biến thể và cấu hình chạy.
  Sau khi chuyển sang gói `ptq`, cần chấm lại mốc đầu vì mã băm của bộ chấm đã đổi.
  Với `--variant module:factory`, đặt `--variant-key` từ lần đầu và đổi khóa khi đầu vào ngoài bộ tệp thay đổi.
  Biến thể tùy chỉnh có thể dùng `from ptq.contract.fast_runtime import FastContractRuntime`.
- `--stop-on-fail` dừng khi chắc chắn trượt PPL hoặc PIQA. Kết quả dừng sớm không dùng lại được.
- `--threads` và `--batch-size` mặc định đều là 4. Dùng `--piqa-path full` để chấm riêng từng đáp án
  nếu thuật toán phụ thuộc vào cả các vị trí bị che.
- Để kiểm tra thêm runtime tham chiếu so với runtime nhanh, sinh văn bản greedy và nạp lại bộ tham số,
  chạy `.venv/bin/python -m ptq.experiments.shared_smooth --offline --fold verify` theo mục 12.1 của contract.
- [Golden số học](ptq/contract/golden.py) xuất mã RMSNorm, SiLU và tích FFN theo tên trong `config.formats`.
  Chạy `.venv/bin/python -m pytest -q tests/test_rms_silu_v13.py` để đối chiếu các bảng và phép tính với
  kết quả độc lập. Kiểm thử này chỉ cần cấu hình và hệ số có trong Git.

## Tái hiện các thí nghiệm trước

- [Kết quả chuẩn v1.2](results/nonlinear/fasteval/baseline_v1.2.json) dùng `w8a12kv8_smoothquant_shared_fold_d_e8`
  với Newton và SiLU PWL32. Dùng mã nguồn, lệnh và bộ tham số ở `3ae63f0` trong thư mục riêng để tái lập.
- [Kết quả chuẩn v1.3](results/nonlinear/fasteval/baseline_v1.3.json) dùng `w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut`
  với 20 bit lẻ cho residual. Dùng mã nguồn, lệnh và bộ tham số ở `c8aa356` để tái lập.
  Đường dẫn `artifact_fold/` trên nhánh hiện hành chứa v2.0.

- [PTQ](plans/ptq_plan.md) có hướng dẫn riêng cho [dữ liệu và FP32](reports/ptq_stage1.md),
  [hiệu chỉnh và kiểm tra](reports/ptq_stage2.md), [chọn ứng viên](reports/ptq_stage3.md)
  và [SmoothQuant](reports/ptq_a_extensions.md). Dùng `data/` cho các lệnh cũ ghi `data/alpha_sweep_runtime`.
- [Mốc đối chiếu v1](../docs/design/numerical_contract.md#phụ-lục-a-mốc-đối-chiếu-v1) dùng thống kê từ
  [ptq/calibration/intermediate.py](ptq/calibration/intermediate.py). Chạy
  `.venv/bin/python -m ptq.contract.search --offline --output-dir results/local/v1 --stage <bước>` theo thứ tự
  `artifact-prepare`, `profile`, `artifact-baseline`, `artifact-factor-quick`, `artifact-prepare-combined`,
  `artifact-quick`, `artifact-full`. Khi PPL đạt, chạy `artifact-prepare-diagnostics` rồi `artifact-qualify`.
- [Thử nghiệm smoothing](results/numerical/shared_smooth/campaign.json) lưu cả kết quả trước khi gộp.
  Để dựng lại bộ đó sau bước `intermediate`, chạy `.venv/bin/python -m ptq.experiments.shared_smooth --offline prepare`.
- [Thử nghiệm A8](results/numerical/a8_variants/campaign.json) giữ điểm và [bảng alpha](results/numerical/a8_variants/alpha_map.json).
  Đường dẫn trong các bản ghi cũ trỏ tới đầu ra có thể tạo lại. Ví dụ sau dựng lại một biến thể
  và cập nhật thông tin chuẩn bị trong `campaign.json`.

```bash
name=c1_a050
.venv/bin/python -m ptq.experiments.a8_variants --offline calibrate --variant "$name"
.venv/bin/python -m ptq.calibration.intermediate --offline --candidate "calibration/a8_variants/$name" \
    --output-dir "results/numerical/a8_variants/$name"
.venv/bin/python -m ptq.experiments.a8_variants --offline prepare --variant "$name"
```

Riêng `r_a8sq_a090` bỏ qua `calibrate` và dùng `--candidate candidates/w8a8kv8_smoothquant_a09`.
