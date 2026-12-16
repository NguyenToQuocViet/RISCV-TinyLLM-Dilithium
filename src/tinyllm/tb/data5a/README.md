# Dữ liệu kiểm thử 5A.2

Phiên 1/3 có thể đọc [ca mẫu](example/case.json) ngay. Lượt ghép với dữ liệu
thật dùng `tb/data5a/generated/case.json`. Cả hai có mẫu nguyên trong
`golden_manifest.samples`. Mỗi mẫu có `run`, `point`, `name`, `layer`
(null cho toàn cục), `coordinate`, `value`, `bits` và `signed`.
Với mẫu thật, `tensor` trỏ tới khóa trong `tensors`, và thứ tự
`coordinate` theo `axes` của tensor đó.

`ddr_image` chứa byte theo địa chỉ tăng dần, `address_base=0`.
Mỗi phần tử `ddr_regions.regions` có `name`, `address`, `offset`, `size`,
`writable`. Các offset dùng byte trong tệp. Map thật ghi thêm
`descriptor_address`, `logits_address`, `image_size`, `beat_bytes=64` và
`type`, `layer`, `u` cho từng bản ghi model. Với lượt ghép đọc một beat,
dùng `descriptor_address` của ảnh thật và so đủ 64 byte với ảnh nguồn.
Ca mẫu dùng địa chỉ 0. Bỏ `ddr_schedule` khi cần lịch mặc định của bộ chạy.

## Tái tạo

Dùng môi trường CPU của [quantize](../../quantize/README.md#cài-đặt) với
Python 3.12.3, PyTorch 2.6.0+cpu và safetensors 0.5.3. Bộ sinh kiểm SHA-256
toàn tệp theo bản ghi tại `3c119d6`. Dùng artifact đã khôi phục đặt tại
`quantize/results/numerical/shared_smooth/artifact_fold/`. Có thể truyền
`--artifact` khi đặt cùng ba tệp tại thư mục khác.

Nếu chỉ thiếu W8, có thể xuất lại từ checkpoint đúng revision và bộ qparams
đã đóng băng ở `candidates/w8a12kv8_smoothquant_shared/` trong checkout
`3c119d6`. Dùng bước nạp `PTQAdapter` theo `ArtifactCompiler` trong
`ptq/contract/search.py`, nạp qparams với `recompute_weights=False`, áp dụng
`full_signed_range`, chọn chế độ `quantize` rồi gọi `prepare_shared_weights`
trong thư mục riêng. Cách này đã tái tạo đúng SHA-256 toàn tệp của W8 ở 5A.
So lại toàn bộ artifact với mốc gốc trước khi dùng. Quy trình tái tạo đầy đủ
nằm trong [kế hoạch kiểm thử](../../docs/plans/compute_core_verification.md#dữ-liệu-và-ảnh-ddr).

Chạy các lệnh đối chiếu nguồn trong `src/tinyllm/quantize`.

```bash
git show 3c119d6:src/tinyllm/quantize/results/numerical/shared_smooth/heldout_v2.json | jq .protocol.artifact_sha256
sha256sum results/numerical/shared_smooth/artifact_fold/{config.json,coefficients.safetensors,weights.safetensors} data/wikitext_selection.json
.venv/bin/python -m pytest
PYTHONPATH=.:.. .venv/bin/python -u -m tb.golden.verify --threads 4
```

Chạy bộ sinh từ `src/tinyllm`. Chọn thư mục đầu ra mới khi xuất lại golden.

```bash
export PYTHONPATH=quantize
quantize/.venv/bin/python -m tb.data5a.campaign pack tb/data5a/generated
quantize/.venv/bin/python -m tb.data5a.campaign vectors tb/data5a/generated
quantize/.venv/bin/python -m tb.data5a.campaign verify tb/data5a/generated
quantize/.venv/bin/python -m tb.data5a.campaign selftest tb/data5a/generated
quantize/.venv/bin/python -m tb.data5a.campaign mutate tb/data5a/generated \
  --variant DESC-magic --variant-output tb/data5a/generated/ddr/bad-desc-magic.bin
quantize/.venv/bin/python -m tb.data5a.campaign mutate tb/data5a/generated \
  --variant BAD-post-shift-17 --variant-output tb/data5a/generated/ddr/bad-post-shift-17.bin
quantize/.venv/bin/python -m tb.data5a.campaign hashes tb/data5a/generated
```

Dữ liệu được tạo cục bộ trong [generated](generated/). Tệp JSON trong
[evidence](evidence/) lưu kết quả và dấu vân tay để so lại. Ảnh mặc định
`ddr/model.bin` có các mục liền nhau. Hai ảnh `model-gapped.bin` và
`model-reversed.bin` có bản đồ tương ứng `regions-gapped.json` và
`regions-reversed.json`. Ảnh đảo đặt descriptor lệch trang 64 byte. Cả ba
đặt logits căn từ, lệch trang, có 64 byte canh mỗi phía. Byte canh là A5
trước và 5A sau theo hệ 16. Lõi đọc bảng qua `descriptor_address`, dùng
`logits_address` cho vùng ghi.

`variants.json` chứa SHA-256 ảnh tốt, lớp xử lý đầu tiên và delta theo
địa chỉ byte, có mã cũ/mới và số bit đổi. Tạo ảnh riêng bằng `mutate`.
Biến thể lệnh CMD và lịch ERR lưu trực tiếp cấu hình cần đưa vào ca.
Kết quả dương với ảnh tốt là so từng mã. Kết quả âm với ảnh lỗi là bộ
đọc hoặc bộ kiểm đầu vào nhận ra đúng điều kiện được tiêm.
Hành vi của DUT ở DESC/LOAD/BAD và ERR lấy tại cấp ghép tương ứng.

## Đọc vector

`tensors` ánh xạ khóa đến `path`, `offset`, `size`, `dtype`, `shape`,
`axes`, miền mã và điểm lấy. `path` tính từ manifest. Đọc `size` byte từ
`offset`, rồi reshape theo thứ tự C. Cặp `bits` và `signed` mô tả độ rộng
logic bên trong ô chứa. Trục token của từng tensor bắt đầu ở
`token_origin` trong lượt, vị trí tuyệt đối là `L_prev + token`. Với key,
`key` đã là vị trí tuyệt đối. Score chỉ đối chiếu miền
`key <= L_prev + token` với RTL. Tensor bị thu gọn ở layer cuối và LM giữ
đúng tọa độ token cuối. KV trước/sau có trục `head, position, dim` và
KV mới có trục `head, token, dim`; K luôn ở chiều gốc, bộ nhận áp pi từ
chiều vật lý khi giải mẫu. Tensor rỗng hợp lệ với KV trước lệnh đầu.

`runs` giữ ID đầu vào, vị trí, nguồn đoạn selection, các biên đã cắt theo
[bảng ánh xạ tensor](../../docs/plans/compute_core_verification.md#ánh-xạ-các-tensor-có-tên-trong-configformats),
logits cuối, ID greedy, KV trước/sau và phần mới. Hai lượt smoke
có đầu vào residual, tổng bình phương và các biên theo từng layer để dùng
khi dựng bài LAY. `blocks` tham chiếu toán hạng và kết quả cấp khối.
`sequences` giữ thứ tự lượt và điều kiện dừng, gồm GEN-EOS, GEN-LIMIT,
GEN-CTX và một tiền tố selection khác. ID greedy vừa trả thuộc đầu vào
lệnh decode kế tiếp nếu còn chỗ và chưa gặp điều kiện dừng.

## Ca ghép bộ chạy

Chạy từ gốc repository với Verilator 5.020 qua launcher của project.

```bash
bash src/tinyllm/scripts/rtl_toolchain.sh info
python3 src/tinyllm/tb/5a/run.py clean-build --top ddr
python3 src/tinyllm/tb/5a/run.py run --top ddr --case src/tinyllm/tb/data5a/generated/case.json
```

Lượt ghép đọc một phần tử golden từ payload và so một từ DDR 64 byte
qua mô hình khi dùng địa chỉ descriptor. Giữ JSON kết quả ở
`generated/out/ddr/` và bản ghi đã chạy tại [evidence](evidence/).
