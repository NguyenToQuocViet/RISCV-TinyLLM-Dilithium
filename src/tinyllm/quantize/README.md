# Lượng tử hóa SmolLM2-135M

Luồng hiện hành dùng [numerical contract v1.1](../docs/design/numerical_contract_v1.1.md)
với W8A12KV8 và smoothing đã gộp. Chỉ hiệu chỉnh trên tập train và chấm trên tập selection.
Giữ riêng tập heldout.

## Cài đặt

Chạy từ gốc kho mã trên Linux x86_64 với Python 3.12. Các lệnh tiếp theo chạy trong `quantize/`.

```bash
cd src/tinyllm/quantize
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m pip check
.venv/bin/python -m pytest -q
```

[Fast Eval](ptq_fast_eval.py) đọc `config.json`, `coefficients.safetensors` và `weights.safetensors`
trong [artifact_fold/](results/numerical/shared_smooth/artifact_fold/). Nếu đã có đủ ba tệp, có thể chấm ngay.

**Khi mới tải kho mã**, Git không có trọng số. Chạy `.venv/bin/python fp32_reference.py fetch`
để tải đúng phiên bản mô hình được cố định trong [fp32_reference.py](fp32_reference.py).
Sau đó chạy bốn bước `calibrate`, `intermediate`, `--fold prepare` và `--fold structure`
theo [mục 5 của v1.1](../docs/design/numerical_contract_v1.1.md#5-bộ-tham-số-và-artifact).
Các bước này có thể ghi lại tệp cùng tên trong `results/numerical/shared_smooth/`.

## Chấm v1.1

Để chấm đầy đủ, chạy một lệnh. Thư mục `results/local/` dành cho kết quả cá nhân và được Git bỏ qua.

```bash
.venv/bin/python ptq_fast_eval.py --mode full --out results/local/v11.full.json
```

| Mốc | Cửa sổ PPL | PIQA | Kiểm tra KV cache |
| --- | ---: | ---: | --- |
| `quick4`, `quick8`, `quick16` | 4, 8 hoặc 16 | — | — |
| `screen` | 16 | 230 câu | Ca 0 và 4, mỗi ca hai độ dài |
| `full` | 64 | 919 câu | 8 ca × prefill 32 và 448, mỗi lượt decode 64 token |

Chỉ kết luận đạt khi `full` trả về `status=complete` và `gates.pass_v1_1=true`.
[Ngưỡng v1.1](../docs/design/numerical_contract_v1.1.md#6-quality-gate) yêu cầu PIQA **ít nhất 605/919**,
đồng thời kiểm tra PPL, mã logits và tiền tố KV. Xem [kết quả chuẩn](results/nonlinear/fasteval/baseline_v1.1.json)
và [thời gian đã đo](results/nonlinear/fasteval/timing_v1.1.json).

Khi sàng lọc nhiều phương án, có thể chấm tăng dần và dùng lại các phép đo đã hoàn tất.

```bash
OUT=results/local
.venv/bin/python ptq_fast_eval.py --mode quick4 --out "$OUT/v11.quick4.json"
.venv/bin/python ptq_fast_eval.py --mode screen --reuse "$OUT/v11.quick4.json" --out "$OUT/v11.screen.json"
.venv/bin/python ptq_fast_eval.py --mode full --reuse "$OUT/v11.screen.json" --out "$OUT/v11.full.json"
```

- `--reuse` yêu cầu cùng mã nguồn, dữ liệu, bộ tham số, biến thể và cấu hình chạy.
  Với `--variant module:factory`, đặt `--variant-key` từ lần đầu và đổi khóa khi đầu vào ngoài bộ tệp thay đổi.
- `--stop-on-fail` dừng khi chắc chắn trượt PPL hoặc PIQA. Kết quả dừng sớm không dùng lại được.
- `--threads` và `--batch-size` mặc định đều là 4. Dùng `--piqa-path full` để chấm riêng từng đáp án
  nếu thuật toán phụ thuộc vào cả các vị trí bị che.
- Để kiểm tra thêm sinh văn bản greedy và nạp lại bộ tham số, chạy `--fold full` rồi `--fold qualify`
  theo mục 5 của v1.1. Luồng này cần chạy lại bước `full` khi kết quả cũ thiếu mã băm hoặc mã băm thay đổi.

## Tái hiện các thí nghiệm trước

- [PTQ](plans/ptq_plan.md) có hướng dẫn riêng cho [dữ liệu và FP32](reports/ptq_stage1.md),
  [hiệu chỉnh và kiểm tra](reports/ptq_stage2.md), [chọn ứng viên](reports/ptq_stage3.md)
  và [SmoothQuant](reports/ptq_a_extensions.md). Dùng `data/` cho các lệnh cũ ghi `data/alpha_sweep_runtime`.
- [Contract v1](../docs/design/numerical_contract_v1.md) dùng thống kê từ
  [ptq_intermediate_calibrate.py](ptq_intermediate_calibrate.py). Chạy
  `ptq_contract_search.py --offline --output-dir results/local/v1 --stage <bước>` theo thứ tự
  `artifact-prepare`, `profile`, `artifact-baseline`, `artifact-factor-quick`, `artifact-prepare-combined`,
  `artifact-quick`, `artifact-full`. Khi PPL đạt, chạy `artifact-prepare-diagnostics` rồi `artifact-qualify`.
- [Thử nghiệm smoothing](results/numerical/shared_smooth/campaign.json) lưu cả kết quả trước khi gộp.
  Để dựng lại bộ đó sau bước `intermediate`, chạy `.venv/bin/python ptq_shared_smooth.py --offline prepare`.
- [Thử nghiệm A8](results/numerical/a8_variants/campaign.json) giữ điểm và [bảng alpha](results/numerical/a8_variants/alpha_map.json).
  Đường dẫn trong các bản ghi cũ trỏ tới đầu ra có thể tạo lại. Ví dụ sau dựng lại một biến thể
  và cập nhật thông tin chuẩn bị trong `campaign.json`.

```bash
name=c1_a050
.venv/bin/python ptq_a8_variants.py --offline calibrate --variant "$name"
.venv/bin/python ptq_intermediate_calibrate.py --offline --candidate "calibration/a8_variants/$name" \
    --output-dir "results/numerical/a8_variants/$name"
.venv/bin/python ptq_a8_variants.py --offline prepare --variant "$name"
```

Riêng `r_a8sq_a090` bỏ qua `calibrate` và dùng `--candidate candidates/w8a8kv8_smoothquant_a09`.
