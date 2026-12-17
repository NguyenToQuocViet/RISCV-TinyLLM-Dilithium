# Kiểm chứng phần mềm Chặng 4 TinyLLM

Phạm vi gồm golden số học và đánh giá heldout của SmolLM2-135M theo
[hợp đồng v2.0](../design/numerical_contract.md) và
[D05–D06](../DECISIONS.md#d05-golden-model-ở-mức-số-học). Bộ tham số gồm config,
hệ số, bảng tra và W8 đã xuất cho candidate
`w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`.

## Đối chiếu mã số nguyên

[Golden toàn model](../../tb/golden/model.py) ghép
[các khối số học](../../tb/golden/blocks.py). Hai đường chạy dùng cùng token
từ cửa sổ selection `wikitext2:validation:480`, vị trí tuyệt đối và tiền tố
KV cùng mã. [Trình đối chiếu](../../tb/golden/verify.py) kiểm tra đủ và duy
nhất mọi tên trong `config.formats`, kích thước, miền mã và từng phần tử.
Tại biên score, phép đối chiếu bao gồm cả mã của các key sẽ bị causal mask.
Khi lệch, trình đối chiếu báo lượt, tensor, tọa độ và hai mã.

| Lượt | Vị trí token, đánh số từ 0 | Số biên | Mã tại các biên | Mã K/V, gồm tiền tố |
| --- | --- | ---: | ---: | ---: |
| Prefill | 0–511 | 453 | 273.481.728 | 5.898.240 |
| Prefill | 0 | 453 | 396.174 | 11.520 |
| Prefill | 0–62 | 453 | 26.013.582 | 725.760 |
| Decode | 63 | 453 | 413.184 | 737.280 |
| Decode | 64 | 453 | 413.454 | 748.800 |
| Prefill | 0–510 | 453 | 272.809.614 | 5.886.720 |
| Decode | 511 | 453 | 534.144 | 5.898.240 |

Mọi lượt đều khớp. 453 biên gồm 15 biên mỗi layer trên 30 layer và ba biên
toàn model, trong đó có logits đủ 49.152 mã mỗi hàng. Đối chiếu thêm toàn
cache K/V ở lúc cập nhật mỗi layer và ID do greedy chọn ở mỗi hàng. Toàn bộ
logits và K/V tại cùng vị trí cũng khớp giữa prefill 512 token với các lượt
chia ngắn hơn. Các ca chạy này bao phủ hai phía của mốc 64 và context tối đa
512. Chúng dùng một cửa sổ selection cố định.

[Kiểm thử khối mới](../../quantize/tests/test_golden_v2.py) dùng tổng tích
Python và phân số để kiểm MAC, đổi scale theo hàng hoặc head, làm tròn tại
nửa bước có dấu, bão hòa, triệt tiêu ở residual, ưu tiên ID nhỏ khi hòa,
RoPE ở vị trí 0 và 511, nối K/V và ánh xạ GQA. Các ca attention kiểm tra mask
tách khỏi score, điểm cắt LUT, E8 và PV với hàng đều, hàng tập trung và
độ dài tới 512. [Kiểm thử RMSNorm và SiLU có sẵn](../../quantize/tests/test_rms_silu_v13.py)
được chạy lại sau khi chuyển golden.

Chạy từ `src/tinyllm/quantize` bằng môi trường dự án. Đối chiếu model dùng
CPU, PyTorch 2.6.0+cpu và 4 luồng. Trình đối chiếu kết thúc với mã 0.
Bộ pytest đạt 276 ca sau khi chuyển golden và 288 ca ở lần chạy cuối.

```bash
../.venv/bin/python -m pytest
PYTHONPATH=.:.. ../.venv/bin/python -u -m tb.golden.verify --threads 4
```

## Heldout theo D06

[Dữ liệu cố định](../../quantize/data/metadata.json) dùng seed 1234, 64 cửa
sổ WikiText-2 test dài 512 token và 919 câu PIQA validation đã dành riêng.
Đã kiểm tra 901 nhóm câu hỏi heldout sau khi chuẩn hóa chữ hoa và khoảng
trắng, với 0 nhóm trùng selection. SHA-256 của ba tệp tham số khớp hồ sơ
chọn v2.0. Mốc FP32 chạy checkpoint SmolLM2-135M đúng revision trên CPU,
attention eager và 1 luồng. Số nguyên dùng `FastContractRuntime` CPU, 4 luồng
và ghép lô PIQA 4 câu, theo cấu hình đã dùng trên selection.

- Full64 chấm 32.704 token đích. KV64 chấm 4.096 token đích ở mỗi chế độ
  prefill 32 và 448. Token đích ở vị trí `p…p+63` lấy logits hàng
  `p−1…p+62` từ full forward 512 token. Mỗi PPL đạt nếu không vượt
  `1.05 × PPL FP32` trên cùng heldout.
- Tám cửa sổ đầu theo thứ tự đã lưu được dùng để chạy cache thật ở cả hai
  chế độ. Kiểm mã logits, tiền tố K/V và NLL so với các hàng KV64 tương ứng.
- PIQA chấm tổng log-likelihood của riêng các token đáp án. Hòa chọn đáp
  án 0. Ngưỡng kết luận theo [PTQ plan](../../quantize/plans/ptq_plan.md#ptq-quality-protocol)
  là giảm tối đa 2 điểm phần trăm so với FP32 trên 919 câu, tương đương mất
  tối đa 18 câu đúng. Mức nới tối đa 20 câu dùng trên selection cũng được
  báo riêng trong hồ sơ heldout.

Cùng thư mục chạy như trên. Lệnh `--check` xác minh dữ liệu và bộ tham số,
rồi in cấu hình trước khi chấm. Lệnh thứ hai ghi lần chấm D06 của v2.0.

```bash
../.venv/bin/python -m ptq.evaluation.heldout --check
../.venv/bin/python -u -m ptq.evaluation.heldout --threads 4 --out results/numerical/shared_smooth/heldout_v2.json
```

[Hồ sơ heldout](../../quantize/results/numerical/shared_smooth/heldout_v2.json)
ghi cấu hình, lệnh, dấu vân tay đầu vào, điểm từng mẫu và kết quả từng ngưỡng.
Lần chạy kết thúc với mã 0 và đạt cả bốn ngưỡng chất lượng. Mã logits, tiền tố
K/V và NLL khớp ở cả 16 lượt kiểm cache. Phép chấm PIQA ghép lô khớp đường
chấm từng đáp án trên ba câu kiểm tra.

Khi chốt Chặng 4, chạy lại bộ pytest (288 ca đạt), đối chiếu 453 biên ở cả
bảy lượt prefill/decode và xác minh dữ liệu cùng bộ tham số bằng `--check`.
Đối soát các ngưỡng từ kết quả từng mẫu của lần chấm đã lưu, giữ nguyên
lần đánh giá heldout theo D06.
