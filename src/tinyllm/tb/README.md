# Hạ tầng kiểm thử TinyLLM

## Tổ chức và mở rộng

- Đặt các thành phần dùng chung cho mô phỏng trong [`tb/sim/`](sim/). Dùng
  lại khung Verilator, bộ điều khiển cạnh xung và mô hình DDR khi giao diện
  của đối tượng kiểm thử phù hợp. Công cụ đóng gói và giải mã ảnh DDR nằm
  trong [`tools/ddr_image/`](../tools/ddr_image/).
- Nhóm các ca và dữ liệu kiểm thử trong [`tb/tests/`](tests/) theo khối hoặc
  chức năng được kiểm. Đặt tên thư mục, tệp và ca chạy theo chức năng.
  Xem các nhóm [tự kiểm khung](tests/sim_runner/), [kiểm ảnh DDR](tests/ddr_image/)
  và [kiểm cổng DDR](tests/ddr_port/) để thêm ca theo cùng cấu trúc. Đăng ký
  ca trong [`run.py`](run.py) để chạy và ghi kết quả qua khung chung.
- Dùng cùng mã ca trong [kế hoạch kiểm thử](../docs/plans/compute_core_verification.md)
  và [hồ sơ kiểm chứng](../docs/verification/compute_core_evidence.md) để
  đối chiếu tiêu chí với kết quả. Khi bổ sung hoặc đổi hạ tầng dùng chung,
  cập nhật README này với thành phần, cách dùng và điều kiện cần thiết.
- Đặt assertion dùng trong mô phỏng trong testbench hoặc tệp gắn bộ kiểm
  bằng `bind` dưới `tb/`.
- [`sim/weight_buffer_checks.sv`](sim/weight_buffer_checks.sv) gắn vào
  `tinyllm_transport` và kiểm rằng word W chưa đọc lần cuối không bị ghi đè.
  Các ca `linear-kv`, `execution` và `core-*` dịch kèm tệp này.

## Môi trường

Từ `src/tinyllm`, chạy bằng [môi trường Python chung](../docs/PROJECT.md#7-môi-trường-python).
Mô phỏng cần Verilator trong `PATH` hoặc biến `VERILATOR`, GNU Make và trình
biên dịch C++17.

## Demo sinh văn bản từ terminal

Từ gốc kho mã, chạy các lệnh sau rồi gõ văn bản tại dòng `Nhập prompt >`
và nhấn Enter.

```bash
cd src/tinyllm
.venv/bin/python -m tb.demo -n 3
```

Bạn cũng có thể truyền prompt ngay trên dòng lệnh.

```bash
.venv/bin/python -m tb.demo -n 2 "The capital of France is"
```

Demo dùng SmolLM2-135M để **viết tiếp đoạn văn**. Chương trình hiển thị
token ID đầu vào, rồi in ID, độ dài KV cache, số chu kỳ và văn bản đã sinh
sau từng token. Khi kết thúc, demo in prompt gốc và toàn bộ văn bản sau khi
nối phần sinh thêm. Lõi RTL chạy một prefill cho prompt và lấy token vừa trả
làm đầu vào cho lượt decode kế tiếp. Demo dừng theo số token tối đa, EOS
hoặc giới hạn context 512 token. Có thể chọn `-n 1` và dùng prompt tiếng
Anh ngắn để chạy thử trước. Mỗi token vẫn cần thời gian mô phỏng.

Lần đầu, demo dựng chương trình Verilator và kiểm ảnh DDR đã lưu trong bộ
nhớ đệm dùng chung. Có thể chuẩn bị trước bằng
`.venv/bin/python -m tb.demo --prepare`. Nếu Vivado nằm ngoài `PATH`,
đặt `XILINX_VIVADO` tới thư mục cài đặt để lấy mô hình RAMB36E2. Tokenizer
được lấy từ bộ nhớ đệm Hugging Face hoặc tải theo phiên bản checkpoint đã
chốt. Dùng `--tokenizer /đường/dẫn/tokenizer.json` nếu đã có tệp cục bộ.

Các lần nhập prompt dùng lại bản dựng và `model.bin`. Nhật ký từng lượt
được lưu trong `tb/out/terminal-demo/`. Nhấn Ctrl+C để dừng lượt demo.

## Chạy các ca đã đăng ký

```bash
.venv/bin/python -m tb.run
```

Mặc định lệnh chạy mọi ca đã đăng ký. Có thể lặp `--case` để chọn nhiều ca
theo tên đã đăng ký trong [`run.py`](run.py). Các ca cần ảnh dùng chung
`model.bin` và kiểm lại ảnh trước khi mô phỏng. Lượt chạy mặc định ghi
`results.json`, nhật ký và liên kết tới ảnh DDR vào
`tb/out/compute-core/`. Trước khi bắt đầu lượt mặc định tiếp theo, lệnh chuyển
thư mục của lượt cũ sang `tb/out/archive/`. Có thể dùng `--out` để chạy vào
một thư mục mới khi cần giữ nguyên lượt hiện tại. Hồ sơ bàn giao được lưu
trong [thư mục chung cho Chặng 5–6](../docs/verification/runs/).

## Dựng và chạy một mô phỏng

Để dựng một đỉnh mới, truyền các tệp RTL và testbench vào lệnh dùng chung.
Có thể lặp `--sv`, `--cpp` và truyền đối số bằng `--arg=<giá-trị>`. Ví dụ
sau tạo kết quả trong thư mục do `--out` chỉ định.

```bash
.venv/bin/python tb/sim/run.py --top pipe_sample \
  --sv tb/tests/sim_runner/pipe_sample.sv --cpp tb/tests/sim_runner/pipe.cpp \
  --out tb/out/compute-core/examples/pipe --arg=correct
```

## Tạo và kiểm ảnh DDR

Khi chạy `tb.run`, `ddr-image-roundtrip` chuẩn bị ảnh SmolLM2-135M trong
`tb/out/ddr-cache/`. Thư mục con được xác định từ SHA-256 của bộ tham số
và mã công cụ đóng gói. Ảnh được đóng gói lần đầu cho mỗi bộ đầu vào.
Các lượt chạy sau dùng lại ảnh đó, kể cả khi đổi `--out` hoặc lưu lượt cũ
vào `archive`. Trong mỗi thư mục kết quả, `ddr/model.bin` và
`ddr/model.bin.json` là symlink tới cặp tệp dùng chung. `results.json` ghi
đường dẫn ảnh, SHA-256, kết quả kiểm ảnh và lần gọi `pack` nếu có.

Dùng ảnh chung ở chế độ chỉ đọc. Ca cần sửa byte để kiểm lỗi phải sửa
bản sao tạm rồi xóa bản sao sau ca. `tb.run` kiểm lại bộ tham số, nội dung
ảnh và SHA-256 trước khi chạy các ca phụ thuộc.

Khi cần tạo ảnh riêng với địa chỉ nạp khác hoặc kiểm trực tiếp công cụ
đóng gói, chọn đường dẫn đầu ra riêng cho `pack`, rồi dùng cùng đường
dẫn cho `verify`.

```bash
.venv/bin/python -m tools.ddr_image.image pack tb/out/custom-ddr/model.bin
.venv/bin/python -m tools.ddr_image.image verify tb/out/custom-ddr/model.bin
```

Lệnh `pack` sinh thêm `model.bin.json`. Nạp tệp ảnh bắt đầu tại
`load_address` và dùng `descriptor_address` để truy cập bảng mô tả. Hai địa
chỉ mặc định đều là `0x00010000`. Dùng `--artifact` để chỉ định thư mục bộ
tham số và `--load-address` để đặt địa chỉ nạp căn 4 KiB trong không gian
31 bit. Git bỏ qua `tb/out/`, nên các đầu ra cục bộ được tạo khi chạy lệnh.

## Dùng mô hình DDR trong testbench

[`sim/ddr.hpp`](sim/ddr.hpp) hỗ trợ cấu hình cổng mặc định của lõi với từ 512 bit,
địa chỉ 31 bit, tối đa 8 yêu cầu đọc và 2 yêu cầu ghi đang chờ.
Tạo `Ddr(image_path, load_address)` để nạp ảnh. Mỗi chu kỳ gọi `drive` khi
xung ở mức thấp, để tín hiệu ổn định, gọi `commit` theo tín hiệu bắt tay
trước cạnh lên, rồi chạy cạnh lên. Dùng `Ddr::Gates` để chặn tiếp nhận
hoặc trì hoãn phản hồi, và `Ddr::Error` để chọn phản hồi báo lỗi.

Xem [testbench cổng DDR](tests/ddr_port/ddr.cpp) để biết cách nối mô hình
với tín hiệu của đỉnh mô phỏng.

## Kiểm nền RTL của lõi

```bash
.venv/bin/python -m tb.run --case core-interface --case arithmetic \
  --case pe --case ram --case fifo --out tb/out/5b-verilator
```

Ca `arithmetic` so vi sai số học của các đường hậu xử lý (làn requant, chuẩn
hóa PV, residual, FFN, ghi embedding) với số nguyên trên máy. Ca gồm vector
góc cho đúng nửa và bão hòa, cùng vài nghìn toán hạng ngẫu nhiên.

Ca `pe` và `ram` dùng mô hình chức năng DSP48E2 và URAM288 của Vivado
trong Verilator. Đặt `XILINX_VIVADO` tới thư mục cài Vivado nếu lệnh
`vivado` chưa có trong `PATH`. [unisim.py](sim/unisim.py) chuẩn bị bản sao
mô hình trong thư mục kết quả. Với các đầu vào luôn được lái như trong RTL,
bản sao bỏ xử lý dành cho tín hiệu trở kháng cao để Verilator 5.022 dựng
được mô hình. Hồ sơ ghi SHA-256 của cả hai bản.

## Kiểm ánh xạ sau tổng hợp

Chọn linh kiện theo [D09](../docs/DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).
Ví dụ chạy ngoài ngữ cảnh trên U200 từ `src/tinyllm`:

```bash
tinyllm_dir=$PWD
mkdir -p tb/out/5b-mapping
(
  cd tb/out/5b-mapping
  vivado -mode batch -source "$tinyllm_dir/tb/tests/foundation_mapping/synth.tcl" \
    -tclargs "$tinyllm_dir" xcu200-fsgd2104-2-e tinyllm_pe tinyllm_bram_sdp \
    tinyllm_bram_tdp tinyllm_bram_rope_bits tinyllm_uram_tdp
)
.venv/bin/python -m tb.tests.foundation_mapping.check tb/out/5b-mapping
```

Công cụ tạo báo cáo tài nguyên, báo cáo RAM và netlist riêng cho mỗi đỉnh.
Bộ kiểm đối chiếu loại và số lượng primitive, độ rộng cổng, cấu hình và
các dây nối điều khiển ghi. Tham số `--part` của bộ kiểm phải khớp linh kiện
đã tổng hợp.

## Kiểm đường lệnh, DMA và bộ nhớ

```bash
.venv/bin/python -m tb.run --case core-interface --case dma-bus \
  --case performance --case ram --case ram-functional --case transport \
  --out tb/out/5c-verilator
```

`dma-bus` chạy đường đọc và ghi tại ba độ rộng cổng. `performance` kiểm số
đếm theo cạnh. `transport` dùng ảnh DDR v2.0 và cùng đường vận chuyển được
nối trong `tinyllm_core`. Testbench cấp tín hiệu của các khối tính sẽ ghép ở
5D–5F. Hồ sơ ghi riêng kết quả kiểm điều khiển, bộ nhớ, decode và các lượt
prefill `T=3,4,10`. Cấu hình testbench prefill đặt các đầu kích thích
activation và KV bằng 0 để chạy đối chiếu chuỗi DMA. Các ca bộ nhớ và decode
kiểm cổng activation và KV trong cấu hình có kích thích.

`transport` và `core-interface` cần thêm mô hình `RAMB36E2` của Vivado cho
khối cuối mỗi làn W. Mô phỏng vận chuyển dùng bước nửa chu kỳ 2 ns và xử lý
sự kiện trễ của mô hình bộ nhớ giữa hai cạnh. Bản sao mô hình BRAM dùng phép
gán tức thời trong vòng ghi mảng để Verilator 5.022 cập nhật đủ các bit. Hai
cổng của khối này truy cập địa chỉ khác nhau khi ghi. Với activation và KV,
`transport` nối các cổng UltraRAM của RTL vào
[mô hình chức năng theo chu kỳ](sim/uram_functional.sv). Hai ca `ram` và
`ram-functional` chạy cùng bộ đối chiếu byte trên mô hình Vivado và mô hình
chức năng. Kiểm ánh xạ Vivado xác nhận số khối và chân ghi từng byte trên
netlist.

### Tổng hợp bộ nhớ 5C

Dùng Vivado trên U200 theo D09. Từ `src/tinyllm`, chạy trong thư mục kết quả
mới để tạo báo cáo và netlist ngoài ngữ cảnh.

```bash
tinyllm_dir=$PWD
mkdir -p tb/out/5c-mapping
(
  cd tb/out/5c-mapping
  vivado -mode batch -source "$tinyllm_dir/tb/tests/compute_memory_mapping/synth.tcl" \
    -tclargs "$tinyllm_dir" xcu200-fsgd2104-2-e tinyllm_weight_buffer \
    tinyllm_activation tinyllm_kv_cache tinyllm_coefficients tinyllm_global_tables \
    tinyllm_token_buffers tinyllm_model_table tinyllm_perf tinyllm_dma_read
)
.venv/bin/python -m tb.tests.compute_memory_mapping.check tb/out/5c-mapping
```

## Kiểm mảng OS-G và đường ghi

Chạy nhóm ca 5D sau khi vào `src/tinyllm`.

```bash
.venv/bin/python -m tb.run --case matmul --case postprocess --case linear-kv \
  --out tb/out/5d-verilator
```

`matmul` kiểm lịch dành bước, cấp toán hạng và xả của mảng 576 PE, gồm hai
cấu hình độ trễ và độ sâu xả. `postprocess` kiểm chép và chọn hệ số, hai lần
làm tròn của PV, đường xả theo phép và giữ chỗ trong FIFO ra. `linear-kv`
tạo ảnh DDR và dữ liệu đối chiếu từ bộ tham số v2.0, sau đó ghép RTL DMA
và bộ nhớ thật, mảng và hậu xử lý qua giao diện nội bộ.

Ca mảng và ca ghép dùng [mô hình chức năng MAC](sim/dsp_mac_functional.sv)
cho cấu hình DSP48E2 của PE. Ca `pe` chạy cùng bộ đối chiếu với mô hình
này và mô hình chức năng của Vivado. Ca ghép dùng RAMB36E2 từ Vivado và
[mô hình chức năng UltraRAM](sim/uram_functional.sv). Đặt `XILINX_VIVADO`
như ở mục kiểm nền RTL. Ca ghép dùng `-Wno-UNOPTFLAT` vì Verilator 5.022
phân tích phụ thuộc của các trường yêu cầu và phản hồi ở mức cả cấu trúc
đóng gói. Bộ kiểm lấy mẫu bắt tay trên từng kênh.

Các lệnh sau tổng hợp ngoài ngữ cảnh trên U200 rồi đối chiếu tài nguyên và thời gian.

```bash
tinyllm_dir=$PWD
mkdir -p tb/out/5d-mapping
(
  cd tb/out/5d-mapping
  vivado -mode batch -source "$tinyllm_dir/tb/tests/matmul_mapping/synth.tcl" \
    -tclargs "$tinyllm_dir" xcu200-fsgd2104-2-e tinyllm_matmul tinyllm_postprocess
)
.venv/bin/python -m tb.tests.matmul_mapping.check tb/out/5d-mapping tb/out/5d-mapping
```

Bộ kiểm đọc báo cáo ánh xạ DSP và RAM, kiểm số DSP của từng làn và trích
kết quả thời gian trên xung 3,333 ns. Lưu thông tin lần chạy và kết quả
theo [điều kiện bàn giao 5D](../docs/plans/compute_core_verification.md#điều-kiện-bàn-giao-5d).

## Kiểm các nhánh tính toán 5E

Chạy các ca ghép và ca riêng từ `src/tinyllm`. Ảnh DDR và dữ liệu chuẩn
được tạo từ bộ tham số v2.0 đã đóng băng.

```bash
.venv/bin/python -m tb.run --case execution --case attention --case rope \
  --case rmsnorm --case residual-ffn --case argmax --out tb/out/5e-verilator
```

`execution` dùng `tinyllm_execution` với `tinyllm_transport`, mô hình
DDR và các mô hình bộ nhớ/mảng đã dùng ở 5D. Testbench phát mô tả
`norm`, `copy` và `mm`, lấy mẫu tại các cạnh bắt tay rồi đọc lại dữ
liệu. Ca lỗi ghi logits xóa lỗi rồi chạy lại với ID mới tới hết
LM head, giữ nguyên DUT và DDR. Ca append chuẩn bị tiền tố trong RAM KV
thông qua bộ gom thật.
Ca LM head dùng 256 vòng W từ ảnh qua cổng ghi của một bộ đệm W thật
trong testbench. Hệ số LM head và đường ghi logits dùng DMA của
`tinyllm_transport`. Các ca riêng kiểm toàn bộ bảng C/S, miền số chia
của PV, RMSNorm layer cuối với độ trễ đọc khác và các trường hợp hòa
điểm của argmax.

Tổng hợp mới dùng cùng Tcl của 5D và báo cáo riêng từng đỉnh theo D09.

```bash
tinyllm_dir=$PWD
mkdir -p tb/out/5e-mapping
(
  cd tb/out/5e-mapping
  vivado -mode batch -source "$tinyllm_dir/tb/tests/matmul_mapping/synth.tcl" \
    -tclargs "$tinyllm_dir" xcu200-fsgd2104-2-e tinyllm_embedding \
    tinyllm_square_sum tinyllm_rmsnorm tinyllm_rope tinyllm_attention \
    tinyllm_pv_divide tinyllm_residual tinyllm_ffn tinyllm_argmax
)
```

## Kiểm máy phát phép và lõi 30 layer 5F

```bash
.venv/bin/python -m tb.run --out tb/out/5f --case scheduler --case core-interface --case core-segments --case core-run
```

- `scheduler` dùng đích giả để đặt cạnh nhận và cạnh xác nhận độc lập. Bộ
  kiểm cửa sổ xác nhận cũng được gắn vào mô phỏng lõi bằng `bind`. Ba ca sai
  chủ ý kiểm xung ngoài cửa sổ, xung trùng và mở lại cửa sổ đang dùng.
- `core-interface` elaboration ba độ rộng DDR và kiểm tham số tới tận mảng.
  Ca 128 bit dùng `A_TREE_LAT=2`, `DRN_FIFO_DEPTH=256` để kiểm truyền tham số.
- `core-segments` và `core-run` dùng chung bản mô phỏng cấu hình mặc định
  từ `core-build` và chạy các ca theo
  [kế hoạch 5F](../docs/plans/compute_core_verification.md#ca-kiểm-tra-5f).
  Các lượt toàn lõi dùng cổng lệnh, ID, token và DDR. Bộ kiểm đọc tín hiệu
  bên trong để theo dõi mô tả, dữ liệu ghi đích, truy cập KV và bộ đếm.
  [Bộ kiểm tọa độ](tests/core_run/coverage.hpp) lập tập cần ghi từ lệnh, gồm
  cả Q/K trước RoPE, điểm theo mặt nạ causal và từng byte ghi vào RAM KV.
  Ca đo đoạn nạp trước tiền tố vào RAM và cấp W ở biên đã căn nhóm. Ca
  chặn có chủ ý giữ đường ghi context để theo dõi DMA khi đầy khe W. Đo riêng
  down của layer cuối tới LM head trong lượt decode cơ sở qua DMA.
- `core-segments` còn chạy phần ghép của `5E-11`. Bộ kiểm đổi dữ liệu
  trong bản sao ảnh DDR rồi so vết điều khiển và yêu cầu bộ nhớ theo
  từng cạnh với lượt layer 0 dùng ảnh chuẩn. Ca `attention` kiểm riêng
  toàn miền U17 của bộ chia. Chạy cả hai để kiểm đủ `5E-11`.
- Các ca sai chủ ý `wrong-q`, `wrong-k`, `missing`, `duplicate` và
  `overwrite` chỉ đạt khi trả mã 1 kèm đúng thông báo dự kiến. Hai ca
  đầu sửa dữ liệu đối chiếu trong bộ nhớ khi mô phỏng layer 0. Ba ca
  sau đưa tọa độ trực tiếp vào bộ kiểm để thử thiếu, lặp và ghi đè
  tiền tố.
- Bộ kiểm dùng chung [ảnh DDR v2.0](#tạo-và-kiểm-ảnh-ddr),
  [điều khiển cạnh xung](sim/clock.hpp) và
  [mô hình DDR](sim/ddr.hpp). Dữ liệu đối chiếu được sinh từ
  [golden số học](golden/model.py). `results.json` ghi mã ca, lệnh, mã
  thoát, cấu hình, hàm băm đầu vào và đường dẫn log cho từng lượt.

## Kiểm toàn lõi 6A–6C

```bash
.venv/bin/python -m tb.run --out tb/out/6abc \
  --case core-6a-short --case core-6a-split --case core-6b-generate \
  --case core-6ab-context --case core-6c-recovery \
  --case core-run --case core-segments
```

Các nhóm dùng bản dựng `core-build` với cổng DDR 512 bit, đủ 30 layer.
`core-6a-short` kiểm `6A-01` trước các nhóm còn lại. Khi chạy các nhóm
độc lập song song, dùng thư mục đầu ra riêng và chia sẻ bản dựng đã kiểm.
Ví dụ, sau khi `6A-01` đạt:

```bash
.venv/bin/python -m tb.run --out tb/out/6abc-build --case core-build
.venv/bin/python -m tb.run --out tb/out/6abc-context \
  --reuse-core-build tb/out/6abc-build/results.json --case core-6ab-context
```

`--reuse-core-build` kiểm dấu vân tay nguồn, bộ tham số và các tệp đầu
vào trước khi liên kết đến ảnh DDR, bản mô phỏng và dữ liệu đối chiếu.
Mỗi nhóm ghi log và dữ liệu phát sinh trong `--out` của nhóm đó.

Nhóm `core-6ab-context` chạy prefill 511 token, decode, rồi prefill 512 token
trên cùng lõi. JSON giữ danh sách đầu vào prefill 512 để tái lập phép đo
sau này. EOS cho model là ID 0 từ
[cấu hình SmolLM2-135M đã cố định](https://huggingface.co/HuggingFaceTB/SmolLM2-135M/blob/93efa2f097d58c2a74874c7e644dbc9b0cee75a2/config.json).
Riêng `6B-02` dùng EOS 824 trong testbench.

Bộ kiểm dùng lại đối chiếu biên số học theo layer của 5F, kiểm RAM KV sau
mỗi lượt và lập các yêu cầu DDR mong đợi từ bảng mô tả, ID đầu vào và
cấu hình lệnh. Các ca lỗi giữ mô hình DDR và lõi trong cùng mô phỏng qua
lượt phục hồi. Mỗi ca con ghi mã ca, timeout, mã thoát và kết quả trong
`results.json`. Ca context dài cần thêm dung lượng cho dữ liệu đối chiếu
và thời gian mô phỏng. Giữ `prefill512_input` trong hồ sơ bàn giao để có
thể tái tạo đầu vào.

## Đo hiệu năng 6D

```bash
.venv/bin/python -m tb.run --out tb/out/6d-build --case core-6d-calibrate
for case in core-6d-decode-short core-6d-decode-long core-6d-options core-6d-prefill; do
  .venv/bin/python -m tb.run --out "tb/out/$case" --case "$case" \
    --reuse-core-build tb/out/6d-build/results.json
done
```

Có thể chạy các nhóm đo song song trong các thư mục đầu ra riêng nếu đủ
bộ nhớ. Hai nhóm ngữ cảnh dài chạy prefill thật qua cổng lõi và lưu dữ
liệu đối chiếu lớn. Ca hiệu chuẩn dùng cùng mô hình DDR như lúc đo lõi.
Mô hình giữ trước các nhịp đọc theo tỷ lệ S2 và dời bắt tay yêu cầu nếu
nhịp đầu chưa thể đến đúng độ trễ. Ca đo để các cổng ghi và phản hồi ghi
mở, trả phản hồi từ cạnh kế tiếp sau khi ghép đủ địa chỉ và dữ liệu burst.
Mỗi lần đọc bộ đếm qua `perf_*` so đủ 512 chỉ số với trace trước khi chạy
lệnh tiếp theo. Log `6D counters` ghi chỉ số theo giao diện bộ đếm.

## Tổng hợp toàn lõi 6E

[`implement.py`](tests/core_mapping/implement.py) chép `rtl/` sang một thư
mục tạm trên ổ Windows, chạy Vivado 2023.2 ngoài ngữ cảnh cho U200 rồi chép
báo cáo về `--out`. Danh sách nguồn lấy từ
[`core_sources()`](sim/rtl.py), cùng thứ tự với mô phỏng. Từ `src/tinyllm`:

```bash
# Chỉ tổng hợp
.venv/bin/python -m tb.tests.core_mapping.implement --out tb/out/6e-u200
# Tổng hợp, đặt và định tuyến với BUFGCE thật trên clk
.venv/bin/python -m tb.tests.core_mapping.implement --stage route --out tb/out/6e-u200-route
```

Thư mục đầu ra phải chưa tồn tại. `--top` và `--generic NAME=VALUE` dùng để
tổng hợp riêng một khối. `--summary` in lại tóm tắt của một lượt đã có. Một
khóa tệp bảo đảm mỗi lúc chỉ một tiến trình Vivado chạy. Đường dẫn Vivado và
thư mục tạm là hằng số ở đầu `implement.py`.

Kiểm ánh xạ toàn lõi chạy trên checkpoint sau tổng hợp `synth.dcp`.
[`inspect.tcl`](tests/core_mapping/inspect.tcl) xuất danh sách DSP, báo cáo
tài nguyên, báo cáo RAM và netlist. [`check.py`](tests/core_mapping/check.py)
đọc các tệp đó.

```bash
(
  cd tb/out/6e-u200
  vivado -mode batch -source ../../tests/core_mapping/inspect.tcl \
    -log inspect.log -journal inspect.jou -tclargs synth.dcp
)
.venv/bin/python -m tb.tests.core_mapping.check tb/out/6e-u200
```

Khi dùng Vivado Windows từ WSL cho bước kiểm ánh xạ, sao chép `synth.dcp` và
`inspect.tcl` sang một thư mục trên ổ Windows, chạy `vivado.bat` ở đó với cùng
đối số qua `cmd.exe /d /c`, rồi chép các tệp kết quả về thư mục của lượt.
