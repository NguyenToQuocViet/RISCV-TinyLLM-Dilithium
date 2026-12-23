# Hồ sơ kiểm chứng và bàn giao lõi TinyLLM ở Chặng 5–6

Mỗi mốc ghi tệp bàn giao, cấu hình đã kiểm, kết quả hiện hành theo mã ca và
các giới hạn ảnh hưởng đến bàn giao. Tiêu chí đạt và phạm vi dự kiến của từng
mã nằm trong [kế hoạch kiểm thử](../plans/compute_core_verification.md).

## Kết quả bàn giao Chặng 5

**Đạt 5A–5F trong phạm vi mô phỏng chức năng của Chặng 5.** Lõi chạy
SmolLM2-135M với ảnh DDR và golden số học v2.0. Không thay đổi đặc tả,
quy tắc số học hay giao diện ngoài của lõi.

| Bằng chứng hiện hành | Phạm vi đã kiểm |
|---|---|
| [Hồi quy Verilator 5.022](runs/20261217T160113Z-5-handoff.json) | 5A–5F, 27 nhóm gồm các ca chuẩn bị. Dựng giao diện và kiểm bus DMA ở 128/256/512 bit. Chạy 30 layer ở 512 bit. |
| [Chạy lại đường ghép 5E](runs/20261217T165228Z-5-execution-handoff.json) | `execution` sau khi tách tên nhật ký 5E khỏi `append-62` của 5F. Chỉ đổi tên nhật ký. Kết quả cả tám ca con trùng với lượt toàn bộ. Xem `simulation_output` trong JSON khi đối chiếu hai ca cùng tên ở lượt trước. |
| [Tổng hợp từng khối trên U200](runs/20261217T152644Z-5-final-mapping.json) và [kiểm lại hai khối](runs/20261217T155329Z-5-final-declarations.json) | 5D-10 và 5E-10. Dùng lượt sau cho RMSNorm và attention sau khi chuyển khai báo lên trước chỗ dùng. Các khối không đổi giữ bằng chứng ánh xạ tại từng mốc. |

Các liên kết tới lượt cũ ở từng mốc dùng để truy vết. [Lượt dừng khi
kiểm độ trễ](runs/20261217T154915Z-5-timing-filter.json) phát hiện bộ kiểm
bỏ qua ghi embedding ở pha nạp trong các ca đo đoạn. Sau khi sửa điều kiện
quan sát, cả sáu ca đều đạt trong lượt hồi quy toàn bộ.

Các ca có 511/512 key dùng tiền tố chuẩn bị trước. Phạm vi nhiều lượt
decode liên tiếp và tổng hợp toàn lõi thuộc [Chặng 6](../PLAN.md#6-ghép-và-kiểm-tra-toàn-bộ-tinyllm).
Chưa xác nhận timing sau đặt và định tuyến trên VCU118.

**Sau đợt tối ưu lõi.** RTL đã đổi từ sau các mốc trên, còn số học giữ
nguyên. Vì vậy kết quả mô phỏng, ánh xạ và tổng hợp ở các mục 5A–6E là
lịch sử của RTL cũ. Phần đã kiểm lại nằm ở mục
[Kiểm lại sau đợt tối ưu lõi](#kiểm-lại-sau-đợt-tối-ưu-lõi).

## Cách cập nhật theo mốc

- Khi có kết quả kiểm hoặc hồi quy, cập nhật mục của mốc bị ảnh hưởng.
  Ghi kết quả theo mã ca, mức ghép thực tế, cấu hình và phần còn thiếu nếu
  có. Dẫn tới hồ sơ chạy cho từng ca hoặc nhóm ca dùng chung hồ sơ.
- Lưu bằng chứng từng lần chạy trong [`runs/`](runs/), gồm phiên bản nguồn,
  lệnh, phiên bản công cụ, cấu hình, ca con, mã thoát và kết quả. Giữ các
  lượt trước để truy vết. Khi thay đổi làm bằng chứng hết hiệu lực, đánh
  dấu các kết quả bị ảnh hưởng tại đây và cập nhật sau khi chạy lại.
- Khi bàn giao, liên kết tới RTL, bộ kiểm, hướng dẫn chạy và đầu ra cần để
  tái tạo kết quả. Ghi trạng thái tổng hợp và liên kết tới mục bàn giao ở
  [lộ trình RTL](../plans/compute_core_rtl.md#lộ-trình-hoàn-thiện-lõi).

## 5A. Chuẩn bị môi trường mô phỏng và dữ liệu DDR

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5a-chuẩn-bị-môi-trường-mô-phỏng-và-dữ-liệu-ddr).

### Tệp bàn giao 5A

- [`tb/sim/run.py`](../../tb/sim/run.py) dựng và chạy một đỉnh SystemVerilog
  với testbench C++. [`clock.hpp`](../../tb/sim/clock.hpp) hỗ trợ điều khiển
  cạnh xung. [`case.py`](../../tb/sim/case.py) đối chiếu mã thoát và thông báo
  mong đợi khi gọi công cụ hoặc chạy mô phỏng.
- [`tools/ddr_image/image.py`](../../tools/ddr_image/image.py) cung cấp lệnh
  `pack` và `verify`. [`source.py`](../../tools/ddr_image/source.py) đọc bộ tham
  số v2.0. [`pack.py`](../../tools/ddr_image/pack.py) ghi ảnh và
  [`verify.py`](../../tools/ddr_image/verify.py) giải mã độc lập từ bảng mô tả.
- [`tb/sim/ddr.hpp`](../../tb/sim/ddr.hpp) cung cấp mô hình cổng DDR mặc định
  512 bit, địa chỉ 31 bit, tối đa 8 yêu cầu đọc và 2 yêu cầu ghi đang chờ.
- [`tb/run.py`](../../tb/run.py) chạy tuần tự các ca trong
  [`tb/tests/`](../../tb/tests/). Các mẫu gồm
  [mạch và testbench tự kiểm khung](../../tb/tests/sim_runner/pipe_sample.sv)
  ([C++](../../tb/tests/sim_runner/pipe.cpp), [ca chạy](../../tb/tests/sim_runner/cases.py)),
  [ca kiểm ảnh](../../tb/tests/ddr_image/cases.py), và
  [ca kiểm cổng DDR](../../tb/tests/ddr_port/cases.py) với
  [nguồn yêu cầu giả](../../tb/tests/ddr_port/ddr.cpp) và
  [mạch lấy mẫu bắt tay](../../tb/tests/ddr_port/ddr_sample.sv).

- Ảnh DDR và thông tin nạp của lượt 5A nằm tại
  `tb/out/compute-core/ddr/model.bin` và `tb/out/compute-core/ddr/model.bin.json`.

Xem [hướng dẫn sử dụng hạ tầng kiểm thử](../../tb/README.md) để chạy các ca,
tạo ảnh DDR và dùng mô hình bộ nhớ trong testbench mới.

### Kết quả 5A

[Hồ sơ chạy ở mốc 5A](runs/20261217T031450Z.json) ghi lệnh,
cấu hình, phiên bản công cụ, mã thoát và kết quả từng ca. [Lượt trước khi
tổ chức lại mã](runs/20261216T172504Z.json) lưu để đối chiếu.

| Mã | Kết quả và bằng chứng |
|---|---|
| `5A-01` | Đạt · `sim-runner`. Lượt đúng thoát 0. Kỳ vọng sai báo sai giá trị tại cạnh 3 và thoát 1. |
| `5A-02` | Đạt · `ddr-image-roundtrip`. SHA-256 của ba tệp khớp Chặng 4. Giải mã đủ 244 mục và khớp từng mã nguồn. |
| `5A-03` | Đạt · `ddr-image-rejection`. Số dịch 17 bị từ chối. Đổi nút R192 đầu tiên được báo đúng vị trí. Cả hai lượt thoát 1. |
| `5A-04` | Đạt · `ddr-read-write`. So toàn bộ 167.501.824 byte qua cổng giả, gồm bảng mô tả. Hai yêu cầu ghi trả đúng hai phản hồi và đọc lại đúng 192 byte. |
| `5A-05` | Đạt · `ddr-stalls-error`. Chặn tiếp nhận ba cạnh và trì hoãn phản hồi ba cạnh. Mã lỗi `10` đến ở từ đã chọn, sau đó trả đủ yêu cầu còn chờ. |

## 5B. Nền RTL của lõi

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5b-nền-rtl-của-lõi).

### Tệp bàn giao 5B

- Gói kiểu, mã phép, mã lỗi và tham số mặc định cùng đỉnh khai báo các cổng
  ngoài. [`tinyllm_pkg.sv`](../../rtl/tinyllm_pkg.sv) · [`tinyllm_core.sv`](../../rtl/tinyllm_core.sv)
- Các phép dịch phải RNE, bão hòa và nhân–dịch với số dịch cố định hoặc thay
  đổi. Các bản nhân–dịch dùng chung đường tính và dùng tầng trễ để truyền dữ
  liệu cùng bit hiệu lực. `tinyllm_rshift_rne.sv` (đã xóa) ·
  `tinyllm_sat.sv` (đã xóa) · `tinyllm_requant_fixed.sv` (đã xóa) ·
  `tinyllm_requant.sv` (đã xóa) ·
  `tinyllm_requant_datapath.sv` (đã xóa) · [`tinyllm_pipe.sv`](../../rtl/common/tinyllm_pipe.sv)
- PE và thanh ghi đệm xả, FIFO giữ chỗ từng mục và FIFO xả giữ chỗ theo ngăn.
  [`tinyllm_pe.sv`](../../rtl/matmul/tinyllm_pe.sv) · [`tinyllm_reserved_fifo.sv`](../../rtl/common/tinyllm_reserved_fifo.sv) ·
  [`tinyllm_drain_fifo.sv`](../../rtl/matmul/tinyllm_drain_fifo.sv)
- RAM đồng bộ gồm BRAM SDP, BRAM TDP, BRAM có cổng bất đối xứng cho bit sửa
  RoPE và URAM TDP hỗ trợ ghi theo byte. [`tinyllm_bram_sdp.sv`](../../rtl/common/tinyllm_bram_sdp.sv) ·
  [`tinyllm_bram_tdp.sv`](../../rtl/common/tinyllm_bram_tdp.sv) ·
  [`tinyllm_bram_rope_bits.sv`](../../rtl/common/tinyllm_bram_rope_bits.sv) · [`tinyllm_uram_tdp.sv`](../../rtl/common/tinyllm_uram_tdp.sv)
- Bộ kiểm 5B-01 đến 5B-05 chạy qua `tb/run.py`. Các ca PE và RAM dùng mô hình
  AMD qua hạ tầng mô phỏng chung. Các assertion nằm cùng bộ kiểm. [Giao diện](../../tb/tests/core_interface/) ·
  [Số học](../../tb/tests/arithmetic/) · [PE](../../tb/tests/pe/) · [RAM](../../tb/tests/ram/) ·
  [FIFO](../../tb/tests/fifo/) · [Hướng dẫn chạy Verilator](../../tb/README.md#kiểm-nền-rtl-của-lõi)
- Tệp Tcl tổng hợp riêng PE và RAM cùng bộ kiểm báo cáo và netlist cho
  5B-06. [`synth.tcl`](../../tb/tests/foundation_mapping/synth.tcl) ·
  [`check.py`](../../tb/tests/foundation_mapping/check.py) ·
  [Hướng dẫn tổng hợp và kiểm ánh xạ](../../tb/README.md#kiểm-ánh-xạ-sau-tổng-hợp)
- Nhật ký Verilator nằm trong `tb/out/20261217T061142Z-5b-verilator/`.
  Báo cáo tài nguyên, báo cáo RAM và netlist U200 nằm trong
  `tb/out/20261217T061142Z-5b-mapping/`. Các đường dẫn tính từ `src/tinyllm`.
  [Hồ sơ các lượt kiểm](#kết-quả-5b)

### Kết quả 5B

Các lượt ở mốc 5B kiểm 5B-01 đến 5B-05 bằng Verilator và kiểm 5B-06 trên
U200 sau khi bỏ kiểm tra tham số tĩnh trong RTL. [Lượt Verilator](runs/20261217T061142Z.json) ·
[Hồ sơ ánh xạ trên U200](runs/20261217T061142Z-5b-mapping.json)
Sau khi nối đỉnh 5C, ca `core-interface` kiểm lại cả ba chiều rộng và
các ca hồi quy 5B-02 đến 5B-05 đều đạt.
[Hồ sơ hồi quy khi ghép 5C](runs/20261217T071404Z-5c-regression.json) · [Lượt kiểm giao diện khi ghép 5C](runs/20261217T074350Z-5c-interface.json)

Các lượt trước lưu kết quả hồi quy 5A và bằng chứng trước khi bỏ kiểm tra
tham số tĩnh. [Lượt mô phỏng và hồi quy 5A](runs/20261217T040656Z.json) ·
[Lượt kiểm lại giao diện và RAM](runs/20261217T040846Z.json) ·
[Hồ sơ ánh xạ ban đầu](runs/20261217T041038Z-5b-mapping.json) ·
[Lượt Verilator sau khi chuyển assertion](runs/20261217T055901Z.json) ·
[Lượt ánh xạ và đối chiếu suy diễn PE](runs/20261217T055901Z-5b-mapping.json)

| Mã | Kết quả và bằng chứng |
|---|---|
| `5B-01` | Đạt · `core-interface`. So đủ 50 cổng cho `MEM_DW` = 128, 256, 512 và các kiểu, hằng số trong gói dùng chung. |
| `5B-02` | Đạt · `arithmetic`. So từng bit 360.472 kết quả, gồm mọi mã S8 với mọi số dịch phải 7 bit, bão hòa S8/S12/S16 và hai lớp hệ số. Kiểm `LAT` = 0/1/2/3, chu kỳ trống, reset và hủy. |
| `5B-03` | Đạt · `pe`. Mô hình DSP48E2 chạy đủ năm tổ hợp điều khiển, ba lớp toán hạng và 63 cạnh dịch. Ca cố ý vượt S30 dừng tại assertion trong `pe_tb.sv` ở cạnh nạp thanh ghi xả. |
| `5B-04` | Đạt · `ram`. Kiểm BRAM SDP 72 bit, TDP 36 bit, cổng bit sửa RoPE 32 → 2 và URAM ghi theo byte trên cả hai cổng. So dữ liệu và hiệu lực ở độ trễ 1 và 3 theo cấu hình, kể cả reset và hủy. |
| `5B-05` | Đạt · `fifo`. Kiểm FIFO giữ chỗ với đường trễ 3 cạnh và FIFO xả 1/2/4 ngăn. Cấu hình mặc định giữ mục ổn định qua 10 cạnh chặn ở cột 63 khi cả hai ngăn đã được giữ. Yêu cầu tiếp theo được nhận từ cạnh sau lần trả ngăn. |
| `5B-06` | Đạt trên U200 theo D09. PE dùng một DSP48E2 cho tích và cộng dồn. Ba bản BRAM đại diện dùng một RAMB36E2 mỗi bản. URAM dùng một URAM288_BASE, hai cổng đọc/ghi 4.096 × 64 bit và tám bit cho phép ghi từng byte ở mỗi cổng. |

Vivado 2023.2 trên U200 suy diễn PE ban đầu thành hai DSP48E2. Biến thể
chặn toán hạng trước bộ nhân dùng một DSP48E2, đặt activation ở cổng A,
trọng số ở cổng B và có `OPMODE` khác DR-04-13. Suy diễn RAM có mặt nạ byte
tạo tám BRAM. Hai khối dùng trực tiếp primitive AMD để đạt cấu hình đã
đặc tả và được kiểm chức năng với mô hình tương ứng trong Verilator.

## 5C. Điều khiển lệnh, DMA và bộ nhớ

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5c-điều-khiển-lệnh-dma-và-bộ-nhớ).

### Tệp bàn giao 5C

- [Đỉnh lõi](../../rtl/tinyllm_core.sv) nối
  [đường vận chuyển](../../rtl/tinyllm_transport.sv) qua các cổng lệnh,
  token, trạng thái và bộ nhớ. [Điều phối cấp lệnh, bộ đọc bảng và bộ
  đếm](../../rtl/control/) giữ trạng thái của lượt.
- [DMA](../../rtl/dma/) tạo giao dịch đọc và ghi.
  [Các bộ đệm và bộ nhớ](../../rtl/memory/) cung cấp cổng đọc cho W,
  hệ số, bản ghi embedding, activation và KV.
- [Kiểm cổng DMA](../../tb/tests/dma_bus/), [kiểm vận chuyển trên ảnh
  v2.0](../../tb/tests/transport/), [kiểm thống kê](../../tb/tests/performance/)
  và [kiểm ánh xạ bộ nhớ](../../tb/tests/compute_memory_mapping/) chạy theo
  [hướng dẫn 5C](../../tb/README.md#kiểm-đường-lệnh-dma-và-bộ-nhớ).

### Kết quả 5C

[Hồ sơ Verilator ở mốc 5C](runs/20261217T073011Z-5c-verilator.json) ghi cấu hình, lệnh và kết quả của
`dma-bus`, `performance` và các lượt vận chuyển trên ảnh v2.0.
[Kiểm lại activation và KV](runs/20261217T074352Z-5c-storage.json) bổ sung đọc product qua cổng B.
[Hồ sơ tổng hợp U200](runs/20261217T074436Z-5c-mapping.json) ghi linh kiện, mã băm nguồn,
đường dẫn báo cáo và kết quả đối chiếu netlist.

Đầu ra mô phỏng ở `tb/out/20261217T073011Z-5c-final-verilator` và `tb/out/20261217T074352Z-5c-storage`.
Báo cáo tài nguyên và netlist U200 ở `tb/out/5c-mapping-t5590s`.
Các đường dẫn tính từ `src/tinyllm`.

| Mã | Kết quả và bằng chứng |
|---|---|
| `5C-01` | Đạt · `dma-bus`. Kiểm cổng 128/256/512 bit với giới hạn đọc 1/3/8. So thứ tự phân xử, giữ chỗ, yêu cầu cắt trang và 3.072 từ hẹp. Ở cấu hình 256 và 512 bit có cạnh nhận yêu cầu trùng cạnh trả nhịp cuối. |
| `5C-02` | Đạt · `transport-commands`, `transport-decode` và prefill. Kiểm ưu tiên lỗi lệnh, địa chỉ bỏ qua khi không dùng, lệnh tới lúc bận, ID chờ khi kín hai ngăn và biên ID 49.151/49.152. |
| `5C-03` | Đạt · `transport-commands`. Kiểm bảng 244 mục, bảng cắt trang, khoảng kết thúc đúng biên và 17 biến thể sai. Hai ca riêng ở mục cuối tách lỗi lệch một byte và lỗi cộng độ dài vượt biên dù địa chỉ căn trang. So địa chỉ trả sau một cạnh trong các lượt vận chuyển. Nạp lại sai làm mất hiệu lực model. |
| `5C-04` | Đạt · Các lượt vận chuyển. So toàn bộ dữ liệu hữu ích của sáu bảng, hai cổng bảng τ và bảng R192. So 576 byte và hệ số từng bản ghi, gồm ID 6 cắt trang và hai ngăn giữ dữ liệu. |
| `5C-05` | Đạt · `transport-decode`, `transport-prefill-3`, `transport-prefill-4`, `transport-prefill-10`. So dữ liệu W và địa chỉ DDR toàn lượt, lệch cạnh của từng làn, vòng đệm, đọc lại tile và đổi sang chế độ tách trước Q của layer cuối. Kiểm tham số model đã xác nhận và các cận layer, tile, trang W và hệ số LM head khi nạp mới và dùng lại. |
| `5C-06` | Đạt · Các lượt vận chuyển. So dữ liệu hệ số qua chín bank, hai nửa SiLU, quyền đọc theo layer và hệ số LM head qua biên yêu cầu. Lượt dùng lại đọc đúng lượng dữ liệu khi giữ layer 0. |
| `5C-07` | Đạt · `dma-bus` và `transport-decode`. So thứ tự hai kênh ghi, ổn định khi chặn, nhịp cuối mỗi đoạn, trả ngăn và giữ địa chỉ tới phản hồi. Kiểm cận 256 vòng ghi suy từ kích thước từ vựng. Lượt bật ghi so đủ 49.152 byte và địa chỉ từng đoạn. |
| `5C-08` | Đạt · `transport-storage`. So tọa độ các vùng và làn, độ trễ A/B, mở rộng dấu và mặt nạ. Đọc lại residual và product qua B, kiểm đọc B được ưu tiên trước ghi. |
| `5C-09` | Đạt · `transport-storage` và `transport-decode`. So các lần ghi vật lý và dữ liệu đọc lại KV tại layer 0/29, qua cả ba head, biên 63/64 và vị trí 511. Kiểm giữ tiền tố, chặn đồng thời nhiều bank, hủy và cạnh `kv_done`. |
| `5C-10` | Đạt · `transport-commands`. Kiểm lỗi đọc bảng, nạp toàn cục, lúc chạy và lỗi ghi. Tiêm lỗi đồng thời, giữ địa chỉ và dữ liệu đã cam kết, chờ phản hồi và kiểm reset đồng bộ. |
| `5C-11` | Đạt · `performance` và `transport-decode`. So số đếm với vết theo cạnh, chuyển pha và hủy, bão hòa, ô chưa ghi và thời điểm trả `perf_*`. Số byte khớp giao dịch thực trong lượt vận chuyển. |
| `5C-12` | Đạt · `transport-decode`. Hai lượt `T=1` đọc lần lượt 136.090.240 và 136.028.800 byte. Lượt nạp mới ghi 49.152 byte logits. Kiểm cả hai thứ tự hoàn tất, phản hồi ghi đến muộn và cập nhật cache khi nhận token. |
| `5C-13` | Đạt trên U200 · 45 BRAM36 cho W, 90 URAM cho activation và 192 URAM cho KV. Kiểm loại và số khối của các bộ nhớ còn lại, chân cho phép ghi từng byte, cổng đọc theo bank và ghép chiều sâu. |

## 5D. Mảng OS-G và đường Linear đến đích ghi

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5d-mảng-os-g-và-đường-linear-đến-đích-ghi).

### Tệp bàn giao 5D

- RTL [mảng và hai bộ cấp](../../rtl/matmul/tinyllm_matmul.sv),
  [FIFO xả](../../rtl/matmul/tinyllm_drain_fifo.sv),
  [khối hậu xử lý](../../rtl/postprocess/tinyllm_postprocess.sv) và
  [làn số học](../../rtl/postprocess/tinyllm_pp_lanes.sv).
- [Đường ghép tính toán](../../rtl/tinyllm_compute_datapath.sv) kết nối
  với [đường vận chuyển](../../rtl/tinyllm_transport.sv). Giao diện ngoài
  của lõi được dùng trong ca ghép. Mô tả `mm`, `copy` và các biên phép phi
  tuyến do testbench cấp hoặc nhận theo phạm vi trên.
- Ca [mảng](../../tb/tests/matmul/), [hậu xử lý](../../tb/tests/postprocess/),
  [ghép DDR, activation và KV](../../tb/tests/linear_kv/) và
  [kiểm ánh xạ](../../tb/tests/matmul_mapping/). Lệnh dựng, kiểm và vị trí
  đầu ra cục bộ theo [hướng dẫn kiểm thử](../../tb/README.md#kiểm-mảng-os-g-và-đường-ghi).
- [Hồ sơ Verilator ban đầu](runs/20261217T085222Z-5d-verilator.json)
  ghi các ca 5D và hồi quy 5B/5C ở bản hậu xử lý bốn tầng.
  [Hồ sơ hồi quy sau khi thêm hai tầng](runs/20261217T093210Z-5d-timing-verilator.json)
  ghi kết quả khối hậu xử lý, ảnh DDR v2.0 và ca ghép Q/K/V, QK/PV cùng
  ca lỗi DDR. Ca hậu xử lý kiểm một mục PV mỗi cạnh khi đích sẵn sàng và
  hủy hoặc reset khi mục đang ở hai tầng mới.
- [Hồ sơ tổng hợp U200 của mảng và bản hậu xử lý bốn tầng](runs/20261217T084223Z-5d-mapping.json).
  Mảng dùng 576 DSP48E2 và bốn BRAM36 cho FIFO xả. Với chu kỳ 3,333 ns, WNS
  của mảng là +0,993 ns. WNS của hậu xử lý bốn tầng là −1,568 ns, trên
  đường từ bộ nhân thứ hai tới thanh ghi bão hòa.
- [Hồ sơ tổng hợp U200 của hậu xử lý sáu tầng ở mốc 5D](runs/20261217T092713Z-5d-timing-mapping.json).
  Hai tầng mới chốt dữ liệu sau ghép tích và sau làm tròn RNE lần cuối.
  Với chu kỳ 3,333 ns, WNS là +0,621 ns và WHS là +0,077 ns, với 0 điểm
  cuối vi phạm setup hoặc hold. Đường tới hạn chuyển sang lần làm tròn
  đầu của PV. Hậu xử lý dùng 18 DSP48E2 và FIFO ra dùng 108 LUTRAM.
  Lượt triển khai trên VCU118 dừng ở bước tổng hợp vì Vivado thiếu giấy
  phép cho XCVU9P. Timing sau đặt và định tuyến trên VCU118 còn chờ phép đo.

### Cấu hình RTL 5D

| Ca | `A_LAT` | `W_LAT` | `KV_LAT` | $H$ | `A_TREE_LAT` | $D$ | FIFO xả | `COEF_RD_LAT` | `COEF_LAT` | `PP_LANE_LAT` | FIFO ra |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Mảng mặc định và ca ghép | 1 | 1 | 1 | 1 | 1 | 4 | 128 | 1 | 2 | 6 | 32 |
| Mảng có thêm tầng và một ngăn xả | 3 | 2 | 4 | 4 | 2 | 5 | 64 | — | — | — | — |
| Khối hậu xử lý | — | — | — | — | — | — | — | 2 | 3 | 6 | 32 |

Đường PV mặc định vào FIFO ra sau $P = 8$ cạnh. Với đích luôn nhận,
điều kiện giữ chỗ để lấy mục liên tục là $D_{PP}(\mathrm{PV})+2=10\le32$.

### Kết quả 5D

| Mã | Kết quả và bằng chứng |
|---|---|
| `5D-01` | Đạt · Hai cấu hình `matmul`. Khớp S30 ở C=1, 3, 4, 9, 10, down K=1.536 và LM head đủ 256 vòng. |
| `5D-02` | Đạt · Kiểm từng cạnh dành bước, nạp tổng cũ và ghi cột. Thử hai độ sâu FIFO, cây hai tầng, đổi cấu hình, cột 63 bị chặn và trả ngăn. |
| `5D-03` | Đạt · QK từ RAM KV ở L=1, 63, 64, 65, 512. So từng tổng S30 và mã S8, gồm cột ngoài L. |
| `5D-04` | Đạt · PV từ RAM KV với năm độ dài trên. So tổng S30, mã U sau lần làm tròn đầu và 576 mã context ghi rồi đọc lại ở mỗi độ dài. |
| `5D-05` | Đạt · So 25 hệ số và 288 từ bảng mũ ở hai layer. Kiểm đọc theo bank, đổi bên đọc, xả trước khi chép, `half_free` và `lm_free` ở cạnh chốt dữ liệu. |
| `5D-06` | Đạt · So mã S8/S12/S16 và độ trễ từng đường. FIFO đạt 32 mục đã giữ, có cạnh vào FIFO đồng thời với trả chỗ của mục khác. |
| `5D-07` | Đạt · T=1 và T=10 khớp 320 và 1.920 cột S30 và mã bão hòa. So 192 và 1.920 byte V khi gom, ghi và đọc RAM. T=10 có 8.640 bước đọc lại W, mỗi địa chỉ DDR chỉ được yêu cầu một lần. |
| `5D-08` | Đạt · Reset và hủy tại mảng và FIFO ra. Lỗi DDR khi FIFO ra còn mục được thu hồi. So lại 192 byte V đã ghi và chạy lại đúng với model đã nạp. |
| `5D-09` | Đạt · So ưu tiên sự kiện theo từng cạnh ở cả hai cấu hình. So bộ đếm thật và kết quả đọc qua `perf_*` sau thu hồi lỗi DDR. |
| `5D-10` | Đạt · Đã hồi quy 5B–5D và tổng hợp lại hậu xử lý sáu tầng. Xem [bảng kết quả mới](#tổng-hợp-từng-khối-5d-và-5e). |

## 5E. Khép các đường tính toán

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5e-khép-các-đường-tính-toán).

### Tệp bàn giao 5E

- [Đường tính toán đã ghép](../../rtl/tinyllm_execution.sv) nhận mô tả
  `norm`, `copy` và `mm`, nhận `emb` và trao đổi với DMA, RAM qua
  [giao diện vận chuyển](../../rtl/tinyllm_transport.sv).
  [Các kiểu dữ liệu và mô tả](../../rtl/tinyllm_pkg.sv) dùng chung ở biên này.
- [Embedding](../../rtl/postprocess/tinyllm_embedding.sv),
  [RMSNorm](../../rtl/postprocess/tinyllm_rmsnorm.sv) và
  [bảng tổng bình phương](../../rtl/postprocess/tinyllm_square_sum.sv)
  tạo residual ban đầu, hệ số chuẩn hóa và A12 cho các Linear.
- [RoPE](../../rtl/postprocess/tinyllm_rope.sv),
  [đường QK và tạo E](../../rtl/postprocess/tinyllm_attention.sv),
  [bộ chia](../../rtl/postprocess/tinyllm_pv_divide.sv),
  [residual](../../rtl/postprocess/tinyllm_residual.sv),
  [FFN](../../rtl/postprocess/tinyllm_ffn.sv) và
  [argmax](../../rtl/postprocess/tinyllm_argmax.sv) nhận mã từ đường xả.
- [Ca ghép](../../tb/tests/execution/), các ca riêng
  [RMSNorm](../../tb/tests/rmsnorm/), [RoPE](../../tb/tests/rope/),
  [attention](../../tb/tests/attention/), [residual và FFN](../../tb/tests/residual_ffn/)
  và [argmax](../../tb/tests/argmax/) dùng
  [hướng dẫn dựng, chạy và tổng hợp](../../tb/README.md#kiểm-các-nhánh-tính-toán-5e).
  Ảnh DDR, bộ mã chuẩn và nhật ký cục bộ nằm trong thư mục `--out` của từng lượt.
- [Hồ sơ hiện hành](#kết-quả-bàn-giao-chặng-5) ghi kết quả các ca ghép, ca riêng và tổng hợp lại.
  Các lượt ở mốc 5E gồm [ca ghép](runs/20261217T105009Z-5e-execution.json),
  [ca riêng và hồi quy](runs/20261217T110140Z-5e-blocks-regression.json)
  và [ánh xạ U200](runs/20261217T110139Z-5e-mapping.json).

### Kết quả 5E

| Mã | Kết quả và bằng chứng |
|---|---|
| `5E-01` | Đạt · T=1, 4, 10 và các ID 0, 49.151, 6 qua DMA thật. T=10 đổi ngăn liền cạnh 9 lần. Kiểm mã, tổng, chặn ghi và cạnh ghi cuối trùng cạnh cập nhật tổng. |
| `5E-02` | Đạt · So tổng, $\mu$, $(u,e)$ và A12 của cả ba loại, gồm layer 29 và ghi riêng $z$. Ca riêng thử 0, cực trị S16, dịch âm, $w$ làm tròn tới 262.144 và đúng nửa khi nội suy. |
| `5E-03` | Đạt · So S30, S8 trước quay, mã quay và Q/K/V đọc lại. Bao phủ 16.384 tọa độ ROM, vị trí 511, append qua biên key và chặn ghi chiều thứ hai. |
| `5E-04` | Đạt · Ghép Q/K/V → QK → E → PV với $L=1,63,64,65,66,511,512$. So từng từ điểm đọc từ RAM khi tạo E, max, E, S, $(R,k)$, S30, $U$ và context đọc lại. Ca riêng kiểm điểm âm, đồng hạng và các hiệu 127, 128, 255. |
| `5E-05` | Đạt · FIFO E đầy 32 chỗ, giữ quyền chuẩn hóa khi hàng sau đã sinh E. QK của token kế vào mảng khi PV trước còn chờ ghi. So toàn bộ 130.306 mẫu số trong miền hợp lệ với oracle chia RNE. |
| `5E-06` | Đạt · O và down ở cả hai chế độ, thấy cả hai thứ tự xác nhận. Ca riêng dùng hệ số layer 1, kiểm đúng nửa hai dấu, bão hòa và chuyển tiếp U40 khi đọc tại cạnh ghi. |
| `5E-07` | Đạt · Gate/up chờ ghi SiLU, khớp mã SiLU khi ghi và khi up đọc lại, kiểm cả tích đọc từ RAM. Ca riêng kiểm SiLU tại −2.048, 0 và 2.047, tích mở rộng và mặt nạ chỉ $z$ ở layer 29. |
| `5E-08` | Đạt · Cùng ID 198 ở hai chế độ. Đối chiếu 49.152 mã và lượt ghi DDR qua 264 đoạn khi bật. Hai ngăn cùng đầy, đã thử trì hoãn phản hồi cuối, hòa điểm và ứng viên cuối thay kết quả. |
| `5E-09` | Đạt · Đủ 32 chỗ FIFO ra và thấy mảng chờ chỗ xả. Hủy sau một chiều RoPE giữ đúng 62 token KV. Hủy khi còn E, phép chia hoặc cập nhật tổng ở ca riêng. Sau lỗi ghi logits, DMA thu hồi đoạn đã cam kết. Bộ kiểm chạy lại đường ghép 5E trên cùng RTL và DDR, không reset. Đầu vào ID 6 khớp golden đến hết LM head, trả ID 40.604 và ghi đúng 49.152 byte qua 264 đoạn. |
| `5E-10` | Đạt · QK lấy liền tới 512 mục. PV và LM head lấy đủ 64 mục liền cạnh. Có ánh xạ và timing từng khối ngoài ngữ cảnh, cùng hồi quy các đường 5B–5D. |
| `5E-11` | Đạt · `attention` quét đủ 131.072 mẫu số U17, gồm 766 mẫu ngoài miền được thay bằng 255, và thử hàng một key có giá trị mũ bằng 0 trên cả chín head. `core-segments/invalid-numerics` kiểm trực tiếp bảo vệ của embedding, RMSNorm (kể cả μ bằng 0), RoPE, bộ chia và residual. Ảnh chuẩn và ảnh bị sửa dữ liệu số cho cùng vết điều khiển và yêu cầu DDR trong 76.915 chu kỳ ở layer 0, T=1. Không dùng kết quả số của ảnh hỏng để xác nhận độ chính xác model. |

### Cấu hình RTL 5E

| Đường | Độ trễ mặc định theo cạnh | Dung lượng |
|---|---|---|
| Đọc hệ số và làn bão hòa | `COEF_RD_LAT=1`, `COEF_LAT=2`, `PP_LANE_LAT=6`, $P=8$ | FIFO xả 128 mục và FIFO ra 32 mục |
| Embedding | `EMB_LAT=4` từ lệnh đọc byte tới FIFO ra | 6 mục |
| RoPE | `P0_DELAY=5`, `ROPE_LAT=26` | Mỗi cặp dùng hai lần ghi đích |
| QK, tạo E, bộ chia và PV | `QK_LAT=1`, `SCORE_LAT=1`, `EG_LAT=3`, `DIV_LAT=19`, $D_{PP}(\mathrm{PV})=8$ | Bộ đệm điểm 512 từ, FIFO E 32 mục |
| Residual và tổng | `B_LAT=1`, `RES_LAT=5`, `SQUARE_LAT=7`, `SUM_LAT=1` | 9 bank tổng U40 |
| FFN | `SILU_LAT=1`, `MUL_LAT=3`, `FFN_LAT=9` | Hai làn tính |
| RMSNorm | `N1_LAT=5`, `N2_LAT=4` | 6 mục ghi và 9 bank hệ số $(u,e)$ |
| Argmax | `ARG_LAT=1` | Hai ngăn logits, mỗi ngăn 192 byte |

Trong cấu hình riêng, `B_LAT=2` tăng `RES_LAT` lên 6, `SQUARE_LAT`
lên 8 và `FFN_LAT` lên 10. Ca RMSNorm dùng `A_LAT=2` và
`COEF_RD_LAT=3` có `N2_LAT=6`. Ca riêng QK và argmax dùng độ trễ 3
cạnh ở mỗi đường.

Với cấu hình mặc định, mỗi đường QK, PV và LM head cần 10 chỗ để nhận
liên tục khi đích đủ chỗ. FIFO ra có 32 chỗ. FIFO E có 32 chỗ so với
cận tối thiểu `EG_LAT+2=5`, còn FIFO embedding có đúng
`EMB_LAT+2=6` chỗ.

### Tổng hợp từng khối 5D và 5E

Vivado 2023.2, U200, chu kỳ 3,333 ns. Mỗi dòng là một lần tổng hợp
riêng. Attention đã bao gồm bộ chia PV.

| Khối | DSP48E2 | BRAM36 | WNS (ns) | WHS (ns) |
|---|---:|---:|---:|---:|
| Hậu xử lý chung | 18 | 0 | +0,326 | +0,077 |
| Embedding | 1 | 0 | +0,224 | +0,067 |
| RMSNorm | 31 | 0 | −1,616 | +0,081 |
| RoPE | 4 | 0 | −1,675 | +0,077 |
| Attention | 0 | 1 | +1,206 | +0,038 |
| Bộ chia PV | 0 | 0 | +1,876 | +0,065 |
| Residual | 27 | 0 | +0,997 | +0,076 |

FIFO ra giữ 108 LUTRAM, bộ đệm điểm dùng một BRAM36. Hai làn FFN
giữ kết quả 4 DSP48E2 ở mốc 5E. RoPE và RMSNorm còn vi phạm setup
sau tổng hợp. Theo [D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm),
cần đánh giá đường tới hạn khi triển khai trên VCU118.

## 5F. Ghép máy phát phép và chạy 30 layer

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#5f-ghép-máy-phát-phép-và-chạy-30-layer).

### Tệp bàn giao 5F

- [Máy phát phép](../../rtl/control/tinyllm_scheduler.sv) phát lịch theo
  layer, token và cặp gate/up. Mỗi nhóm xác nhận được giữ riêng cho tới
  cạnh chuyển bước. [Đỉnh lõi](../../rtl/tinyllm_core.sv) nối máy phát với
  đường thực thi và vận chuyển. [Máy lệnh](../../rtl/control/tinyllm_command.sv)
  sở hữu trạng thái lệnh, trả token và thu hồi sau lỗi.
- [Bộ kiểm máy phát](../../tb/tests/scheduler/) dùng đích giả và kiểm cửa sổ
  xác nhận. [Bộ kiểm toàn lõi](../../tb/tests/core_run/) dùng cùng máy phát
  với đích thật, ảnh DDR v2.0 và golden số học, gồm cấu hình chạy một layer
  và đủ 30 layer. [Lệnh chạy](../../tb/README.md#kiểm-máy-phát-phép-và-lõi-30-layer-5f).

### Cấu hình và hồi quy 5F

[Hồi quy Chặng 5](#kết-quả-bàn-giao-chặng-5) dùng cấu hình 512 bit,
giới hạn đọc/ghi 8/2 và mô hình `Ddr`. Các ca `short-commands`,
`four-logits` và `three-and-append` chạy qua cổng lõi. Riêng các ca
đo đoạn có tiền tố dùng ảnh RAM K/V nạp trước cạnh nhận lệnh.
Ca dựng giao diện 128 bit đặt `A_TREE_LAT=2`, `DRN_FIFO_DEPTH=256` và
kiểm tham số tại đỉnh lõi, đường tính toán và mảng.

| Ca | Kết quả |
|---|---|
| `5F-01` | Đạt các thứ tự bắt tay với đích giả ở `T=1,3,4`, gồm `L=512`, các cạnh hủy/reset và ba ca assertion sai chủ ý. |
| `5F-02` | Layer 0 khớp golden v2.0 ở `T=1,3,10`, phát lần lượt 23, 27, 73 mô tả `mm`. Đối chiếu cả Q/K trước RoPE, các biên ghi, tổng bình phương, KV đọc từ RAM và residual cuối layer. |
| `5F-03` | Với `L_prev=62, T=4`, kiểm đúng 1, 1, 2, 2 khối QK và bốn mô tả PV. Có lần nhận QK kế khi context cũ chưa ghi xong. Quan sát 125 chu kỳ nghẽn ở đường ghi context, sau đó đối chiếu context đọc từ RAM và cả tiền tố lẫn phần KV mới. |
| `5F-04` | Đạt chuyển layer và kiểm nửa hệ số ở `T=1,3,4`. Các lượt có chặn phản hồi riêng ở đoạn cuối của hai khối hệ số layer 1 và 29. Khớp lịch K → V → Q, mặt nạ ghi và đổi chế độ chứa W tại layer 29. |
| `5F-05` | Đủ 30 `copy`, 61 `norm` và 691, 807, 1.793 mô tả `mm` tương ứng. Kiểm toàn cache KV, logits và số lần đọc W theo ảnh. Prefill 4 và prefill 3 nối decode 1 khớp KV, 49.152 mã logit và ID 30. Bật và tắt logits cùng trả ID 198 ở lượt một token ngắn. Bật ghi đủ 49.152 byte, tắt ghi 0 byte. Xung DMA cùng cạnh nhận phản hồi ghi cuối đã trì hoãn. Token giữ qua 13 cạnh chặn và chỉ cập nhật cache ở cạnh bắt tay. |
| `5F-06` | Hủy lệnh ở layer 0 bằng reset và bằng lỗi đọc DDR. Ca lỗi giữ `L_{prev}=1`, báo mã 5, layer 0, bước 4 và địa chỉ `0x14000`. Bộ kiểm xác định trước bước RMSNorm đầu layer 0 theo lịch tiêm lỗi và lấy địa chỉ từ hàng đợi yêu cầu đọc. Sau khi xóa lỗi, dùng lại bảng đã giữ, chạy ID 17 và trả ID 76 khớp golden. Ca máy phát kiểm hủy trùng cạnh nhận mô tả cuối bộ ba. |
| `5F-07` | Đọc 512 chỉ số và đối chiếu với vết cạnh ở lượt thành công và lượt lỗi. Khớp các pha trong/ngoài layer, chu kỳ chờ token, chu kỳ thu hồi và byte đọc/ghi. |
| `5F-08` | Đạt cả sáu độ dài trong phép đo có sẵn toán hạng. Lượt decode cơ sở qua DMA đạt `w_full=0`. Từ lần lấy W cuối của down layer 29 tới lần lấy W đầu của LM head có 994 chu kỳ trống, trong cận 1.280, không chờ W đầu. Ca chặn đạt 16 khe và tiếp tục sau khi nhả. |
| `5F-09` | Dựng đủ ba độ rộng cổng. Chạy toàn lượt ở 512 bit. Hồi quy đường lệnh, bộ nhớ, bộ đếm, Linear/KV và đường tính toán 5E đạt theo hồ sơ trên. |

Ở `5F-05`, bộ kiểm dựng tập tọa độ theo lệnh, hình dạng tensor, mặt nạ
causal và quy tắc chỉ tính token cuối ở một số phép của layer 29.
Với `T=4`, đã so 90.432 mã Q/K trước RoPE và xác nhận ghi đúng một lần
từng byte trong 46.080 byte K/V mới ở RAM. Kiểm cả địa chỉ, mặt nạ và
dữ liệu. Lượt append cấm ghi vào tiền tố kể cả khi giá trị giữ nguyên.

Hai ca đổi giá trị chuẩn Q hoặc K trước RoPE đều dừng ở phần tử sai đầu
tiên khi chạy RTL. Ba ca riêng của [bộ kiểm tọa độ](../../tb/tests/core_run/coverage.hpp)
phát hiện thiếu phần tử, ghi lặp và ghi vào tiền tố. Cả năm ca đều yêu
cầu mã thoát 1 và đúng thông báo lỗi dự kiến.

Ở `5F-08`, decode dùng lại model từ prefill 3, tắt logits, DDR cấp đều,
đạt `w_full=0` với mức giữ cao nhất 9 khe. Cùng đầu vào và tiền tố, khi
chặn ghi context, mức giữ đạt 16 khe trong giới hạn cấu hình. Có 6.694 chu
kỳ yêu cầu W chờ hết khe theo điều kiện chọn yêu cầu. Đường ghi context
bị chặn 8.830 chu kỳ và đoạn V → O dài 9.214 chu kỳ. Bộ kiểm xác nhận tiến
tiếp tới hết layer 0 sau khi nhả chặn.

### Chu kỳ khi nguồn W sẵn sàng

Đơn vị là chu kỳ trống giữa hai cạnh `w_take`. Cả sáu đoạn có 17 lần
chuyển Linear liền nhau, mỗi lần mất một chu kỳ kết thúc. Trong từng
Linear, số cạnh lấy W liên tiếp khớp số toán hạng. Tổng cộng gồm cả lần
chuyển từ down của layer 0 sang Q của layer 1.

| $L$ | V → O | O → gate | up → down | down → Q kế | Tổng |
|---|---:|---:|---:|---:|---:|
| 1 | 402 | 995 | 407 | 995 | 2.816 |
| 63 | 418 | 995 | 407 | 995 | 2.832 |
| 64 | 419 | 995 | 407 | 995 | 2.833 |
| 65 | 484 | 995 | 407 | 995 | 2.898 |
| 511 | 1.314 | 995 | 407 | 995 | 3.728 |
| 512 | 1.315 | 995 | 407 | 995 | 3.729 |
| Cận | 1.728 | 1.280 | 576 | 1.280 | 4.881 |

## 6A–6C. Kiểm chức năng toàn lõi

[Điều kiện bàn giao và ca kiểm](../plans/compute_core_verification.md#6a6c-kiểm-chức-năng-toàn-lõi)
đều **Đạt** với SmolLM2-135M và golden v2.0, 30 layer, cổng DDR 512 bit, địa chỉ
31 bit và tối đa 8 yêu cầu đọc, 2 yêu cầu ghi đang chờ.
[Bộ kiểm toàn lõi](../../tb/tests/core_run/) mở rộng các phép so 5F để đọc
lại toàn bộ KV cache hợp lệ sau mỗi lệnh, kiểm giao dịch DDR và kiểm phục
hồi qua các lệnh. [Lệnh chạy và cách chia sẻ bản dựng](../../tb/README.md#kiểm-toàn-lõi-6a6c).

### Kết quả 6A

| Ca | Kết quả | Bằng chứng |
|---|---|---|
| `6A-01` | Cả ba lượt trả token 28 và khớp từng bit. Lượt dùng lại giữ hệ số layer 0, đọc 136.028.800 byte. Hai lượt nạp đọc 136.090.240 byte. Bản sao bảng ở `0x11000fc0` chia 1 + 63 nhịp, bản ghi ID 6 chia 4 + 6 nhịp và hai đoạn logits đầu chia 1 + 2 nhịp. Lượt tắt ghi giữ nguyên vùng đích. Hai lượt bật ghi khớp đủ 49.152 byte và giữ nguyên hai đầu vùng. | [Log tb.run được khôi phục](runs/20261218T124356Z-6a-recovered.json) |
| `6A-03` | Prefill 65 và 62 + 3 cùng trả token 17, khớp 748.800 byte KV và 49.152 logit. Lệnh nối dùng 63, 64, 65 key, trì hoãn token giữa 87 cạnh. Trace có 8.663 cạnh chặn địa chỉ đọc, 1 cạnh chặn địa chỉ ghi, 1 cạnh chặn dữ liệu ghi và 285 cạnh trì hoãn phản hồi ghi. Quan sát đủ hai thứ tự bắt tay địa chỉ và dữ liệu ghi. | [Log tb.run được khôi phục](runs/20261218T124356Z-6a-recovered.json) |
| `6A-04` | Prefill 512 và prefill 511 nối decode đều trả ID 19, khớp 5.898.240 byte KV và 49.152 logit. Decode ghi K/V mới ở index 511. Prefill 512 dùng lại model và hệ số layer 0, nhận đủ 512 token và phát một xung hoàn tất. JSON lưu `prefill512_input` của lượt đã kiểm. | [Kết quả tb.run](runs/20261218T165014Z-6abc-context-depth.json) |

Lượt `tb.run` đầu dừng sau hai ca trên. Hồ sơ khôi phục chỉ ghi các ca
có thông báo đạt và mã thoát 0. Đã đối chiếu 47 tệp RTL với bảng phụ
thuộc bản dựng Verilator, đối chiếu SHA-256 ảnh DDR với kết quả kiểm ảnh
và sinh lại bốn tệp golden để xác nhận chúng trùng từng byte. Trường
`source_sha256` của hồ sơ khôi phục bao gồm phạm vi RTL đã xác minh.

Lượt context đầu dừng ở phép đọc lại residual tại token 252, kênh 256
của layer 0. Địa chỉ từ 4.096 bị cắt còn 12 bit trong bộ kiểm 5F.
Bộ kiểm đã dùng đủ địa chỉ để chọn đúng bank độ sâu và địa chỉ trong bank.
[Lượt phát hiện lỗi bộ kiểm](runs/20261218T162921Z-6abc-context.json).

### Kết quả 6B

| Ca | Kết quả | Bằng chứng |
|---|---|---|
| `6B-01` | Ba lệnh trả `[30, 824, 31]`, cache dài 3, 4 và 5. Dừng theo giới hạn 3 token. EOS của model là ID 0. | [Kết quả tb.run](runs/20261218T162921Z-6abc-generation.json) |
| `6B-02` | Hai lệnh trả `[30, 824]`, cache dài 3 và 4. Dừng theo EOS 824 do testbench đặt. | [Kết quả tb.run](runs/20261218T162921Z-6abc-generation.json) |
| `6B-03` | Prefill 511 trả ID 198. Decode nhận ID 198 và trả ID 19, cache đạt 512. Dừng theo độ dài context sau hai lệnh với EOS 0 và giới hạn 3 token. | [Kết quả tb.run](runs/20261218T165014Z-6abc-context-depth.json) |

### Kết quả 6C

Cả sáu ca đạt. Mỗi lỗi đang chạy được kiểm từ cạnh phát hiện đến khi vào
`ERROR`. Lượt phục hồi khớp từng bit với golden và giữ phần KV còn hợp lệ.
JSON ghi chu kỳ phát hiện, danh sách giao dịch phải hoàn tất, bốn trường
lỗi và các lệnh phục hồi. [Kết quả tb.run](runs/20261218T162921Z-6abc-recovery.json).

| Ca | Kết quả |
|---|---|
| `6C-01` | Bảy lệnh sai báo đúng mã 1/2 và thứ tự ưu tiên. DMA không phát yêu cầu. Cache giữ 3 token và lượt decode dùng lại hệ số layer 0. |
| `6C-02` | Padding sai báo mã 3, layer 31, bước 1. Lỗi đọc hệ số báo mã 5, layer 31, bước 2, địa chỉ 167.555.072. Model mất hiệu lực ở cả hai ca và lệnh dùng lại bị từ chối. Hai lượt nạp đúng sau lỗi đều trả ID 198. |
| `6C-03` | ID 49.152 báo mã 4, layer 31, bước 3. Token thứ ba không được nhận. Cache giữ 2 token, model còn hiệu lực và lượt decode nạp lại hệ số layer 0. |
| `6C-04` | Lỗi đọc tại cạnh 2.197.942, mã 5, layer 1, bước K, địa chỉ 3.674.112. Bảy yêu cầu đã nhận và một địa chỉ còn chờ đều hoàn tất. Xóa lỗi sớm bị bỏ qua. Lượt decode nạp lại hệ số layer 0, giữ ba token trước và trả ID 48. |
| `6C-05` | Lỗi ghi tại cạnh 3.822.862, mã 6, layer 31, bước 15, địa chỉ 268.439.488. Tám yêu cầu đọc và hai phản hồi ghi được xử lý hết. Đoạn ghi thứ hai giữ đúng dữ liệu và độ dài. Lượt chạy lại ghi đủ 49.152 byte logit vào cùng vùng, khớp golden và giữ nguyên hai đầu vùng. |
| `6C-06` | Reset đồng bộ tại cạnh 3.822.862 với hai giao dịch ghi còn chờ. Cache logic và bộ đếm về 0, hàng đợi DDR rỗng. Lệnh dùng lại bị từ chối. Nạp lại rồi chạy từ `L_prev=0` khớp golden. |

### Hồi quy liên quan

Các ca DDR đọc/ghi, chặn và lỗi DDR, DMA ở 128/256/512 bit, bộ đếm và
đường vận chuyển 5C đều đạt. [Kết quả tb.run](runs/20261218T162921Z-6abc-5c.json).

Máy phát phép, dựng ba độ rộng cổng và các ca toàn lõi 5F đều đạt.
[Kết quả tb.run](runs/20261218T162921Z-6abc-5f.json).

Đường Linear/KV, thực thi 5E và residual/FFN đều đạt sau khi cập nhật bộ
đọc trường bit dùng chung. [Kết quả tb.run](runs/20261218T170309Z-6abc-shared-regression.json).

`core-run` và `core-segments` đạt khi chạy lại với phép đọc bank độ sâu
đã sửa. [Kết quả tb.run](runs/20261218T165014Z-6abc-5f-depth.json).

## 6D–6E. Hiệu năng và tổng hợp toàn lõi

Cấu hình mặc định của `tinyllm_core` gồm 30 layer, cổng DDR 512 bit, địa
chỉ 31 bit, tối đa 8 yêu cầu đọc và 2 yêu cầu ghi đang chờ. Đã đối chiếu
SHA-256 của đủ 47 tệp RTL trong checkout và bản sao đưa vào Vivado với
[hồ sơ bàn giao 6A–6C](runs/20261218T165014Z-6abc-context-depth.json).
[Kế hoạch kiểm thử](../plans/compute_core_verification.md#6d6e-đo-hiệu-năng-và-tổng-hợp-toàn-lõi)

### Kết quả 6D

[Bộ đo và hiệu chuẩn DDR](../../tb/tests/core_run/ddr_timing.hpp) dùng
[tập ca toàn lõi](../../tb/README.md#đo-hiệu-năng-6d). Chỉ đổi cấu hình DDR
khi hàng đợi đã rỗng. Kênh ghi dùng phản hồi mặc định và mở liên tục các
cổng địa chỉ, dữ liệu và phản hồi ghi. Số chu kỳ đổi sang thời gian ở
300 MHz theo B0.

**6D-01 · Đạt.** Nguồn liên tục phát yêu cầu 4 KiB, đích luôn nhận.
Cửa sổ đếm gồm 10.000 cạnh sau 1.000 cạnh khởi động. Đã kiểm dữ liệu,
thứ tự, `last` và độ trễ nhịp đầu của mọi yêu cầu, kể cả khi xả hàng đợi.
[Lượt hiệu chuẩn Verilator 5.022](runs/20261219T012402Z-6d-calibrate.json)

| Tỷ lệ đọc | Độ trễ (chu kỳ) | Nhịp trong cửa sổ | Yêu cầu hoàn tất | Cạnh chờ `ready` | Yêu cầu chờ lớn nhất |
|---:|---:|---:|---:|---:|---:|
| 70% | 300 | 7.000 | 121 | 10.879 | 5 |
| 85% | 150 | 8.500 | 147 | 10.853 | 3 |
| 90% | 30 | 9.000 | 155 | 10.845 | 2 |
| 90% | 300 | 9.000 | 155 | 10.845 | 6 |

Hồi quy mô hình DDR mặc định đạt cả đọc/ghi và chặn/trả lỗi trên
Verilator. [Hồ sơ hồi quy](runs/20261219T012737Z-6d-ddr-regression.json)

**6D-02 · Đạt.** Cả 12 lượt đo đọc 512 chỉ số qua `perf_*` sau khi lệnh
kết thúc và so với trace theo cạnh xung. `perf_overflow=0`, tổng các pha
bằng `busy`, tổng chỉ số 1–7 không vượt `busy` và `out=out_wait+1`.
Các hồ sơ bên dưới giữ số đếm theo pha cho từng lệnh.

**6D-03 · Đạt với `L_prev=3` và `L_prev=511`.** Prefill qua cổng lõi trả ID 30 và tạo KV tiền tố.
Bốn lượt decode dùng ID 30, đều trả ID 824, khớp golden, đọc
136.028.800 byte, ghi 0 byte và có `out_wait=0`. Mỗi lượt kiểm độ trễ
nhịp đầu của 33.210 yêu cầu dài và một yêu cầu ngắn.
[Hồ sơ decode với tiền tố 3 token](runs/20261219T013316Z-6d-decode-l3.json)

| DDR / độ trễ (chu kỳ) | `busy` | ms/token | token/s | `wait_w` | `rd_gap` | `w_full` | Đỉnh khe W | So với B0 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| 70% / 300 | 3.036.743 | 10,122 | 98,79 | 2.250.726 | 911.205 | 0 | 6 | Trong khoảng |
| 85% / 150 | 2.500.766 | 8,336 | 119,96 | 1.714.917 | 375.228 | 0 | 7 | Trong khoảng |
| 90% / 30 | 2.361.728 | 7,872 | 127,03 | 1.576.004 | 236.190 | 0 | 6 | Nhanh hơn |
| 90% / 300 | 2.361.998 | 7,873 | 127,01 | 1.576.004 | 236.460 | 0 | 8 | Nhanh hơn |

Ở `L_prev=511`, prefill 511 token qua cổng lõi trả ID 198. Bốn lượt decode
dùng ID này, đều trả ID 19, khớp golden và giữ nguyên 511 token tiền tố
trong KV. Mỗi lượt đọc 136.028.800 byte, ghi 0 byte, có `out_wait=0` và
kiểm độ trễ nhịp đầu của 33.210 yêu cầu dài cùng hai yêu cầu ngắn.
[Hồ sơ decode với tiền tố 511 token](runs/20261219T014053Z-6d-decode-l511.json)

| DDR / độ trễ (chu kỳ) | `busy` | ms/token | token/s | `wait_w` | `rd_gap` | `w_full` | Đỉnh khe W | So với B0 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| 70% / 300 | 3.036.743 | 10,122 | 98,79 | 2.223.336 | 911.205 | 0 | 7 | Trong khoảng |
| 85% / 150 | 2.500.766 | 8,336 | 119,96 | 1.687.527 | 375.228 | 0 | 7 | Trong khoảng |
| 90% / 30 | 2.361.728 | 7,872 | 127,03 | 1.548.614 | 236.190 | 0 | 7 | Nhanh hơn |
| 90% / 300 | 2.361.998 | 7,873 | 127,01 | 1.548.614 | 236.460 | 0 | 8 | Nhanh hơn |

Hai cấu hình 90% nhanh hơn cận dưới của B0. Hai cấu hình còn lại nằm
trong khoảng B0. Cả tám lượt đạt mục tiêu `w_full=0`.

**6D-04 · Đạt.** Cả ba lượt danh định trả ID 198 và khớp golden.
Cả ba lượt đã đối chiếu bộ đếm với trace theo 6D-02, gồm 512 chỉ số,
`perf_overflow=0` và `out=out_wait+1`. Lượt ghi logits khớp đủ
49.152 byte. [Hồ sơ Verilator](runs/20261219T015514Z-6d-options.json)

| Lệnh tại `T=1, L_prev=0` | `busy` (chu kỳ) | Chênh so với dùng lại, tắt logits | Byte đọc | Byte ghi |
|---|---:|---:|---:|---:|
| Dùng lại, tắt logits | 2.500.766 | 0 | 136.028.800 | 0 |
| Dùng lại, bật logits | 2.500.771 | +5 | 136.028.800 | 49.152 |
| Nạp lại, tắt logits | 2.516.654 | +15.888 | 136.090.240 | 0 |

**6D-05 · Đạt.** Prefill danh định dùng lại model và hệ số layer 0, tắt
logits và nhận đủ 512 ID từ tệp đối chiếu đã xác minh SHA-256 với 6A-04.
Lõi trả ID 19, khớp golden và đọc lại đủ 5.898.240 byte KV. Lõi đọc DDR
136.355.840 byte và ghi 0 byte. `busy` là 104.167.824 chu kỳ, tương ứng
347,226 ms ở 300 MHz. Bộ đếm từng pha có trong hồ sơ, cùng kết quả đối
chiếu 512 chỉ số với trace và kiểm `perf_overflow=0` của 6D-02.
[Hồ sơ prefill 512 token](runs/20261219T014051Z-6d-prefill.json)

### Kết quả 6E

[Runner tổng hợp](../../tb/tests/core_mapping/implement.py) (thay cho
`synth.tcl` đã dùng ở lượt này),
[XDC](../../tb/tests/core_mapping/core.xdc) và
[lệnh tái chạy](../../tb/README.md#tổng-hợp-toàn-lõi-6e) dùng cùng thứ tự
nguồn với mô phỏng. Lượt tổng hợp chạy Vivado 2023.2 trên Windows, OOC
cho `xcu200-fsgd2104-2-e`. Nhật ký ghi nhận Vivado làm tròn chu kỳ
3,333333333 ns thành 3,333 ns theo độ phân giải 1 ps.

**6E-01 · Đạt.** Vivado tổng hợp toàn lõi và không còn hộp đen. Kiểm
netlist xác nhận 576 PE, mỗi PE có đúng một DSP48E2 dùng bộ nhân và hồi
tiếp cộng dồn qua `OPMODE`, bật thanh ghi M/P. Đệm W dùng 45 RAMB36E2 với
42 mảnh 1.024 × 36 bit và ba mảnh đuôi 1.024 × 8 bit, cổng A ghi và cổng B
đọc. Activation dùng 9 × 10 URAM, KV dùng 3 × 8 × 8 URAM. Mỗi primitive
dùng 4.096 × 64 bit. Cổng A đọc và cổng B có tám bit cho phép ghi byte.
Cổng B của activation đọc hoặc ghi, còn cổng B của KV ghi.

Báo cáo RAM xác nhận 23 BRAM36 và 2 BRAM18 cho hệ số layer, LM head và
SiLU cộng lại. Bảng toàn cục dùng 2 BRAM36 và 1 BRAM18, gồm RAM RoPE
1.024 × 32 bit khi ghi và 16.384 × 2 bit khi đọc. Bảng địa chỉ dùng một
BRAM18. Bộ đệm điểm, thống kê và FIFO drain dùng lần lượt 1, 1 và 4
BRAM36. FIFO drain dùng 128 địa chỉ. Các phần đệm nhỏ của DMA và token
dùng LUTRAM.

**6E-02 · Đạt.** Tổng 661 DSP48E2, 282 URAM288, 76 RAMB36E2, 4 RAMB18E2,
122.413 LUT và 73.883 FF. Quy đổi được 78 BRAM36. Số DSP, URAM và BRAM
lần lượt chiếm 29,0%, 88,1% và 10,8% ngân sách một SLR theo S4.
BRAM và URAM khớp tổng dự tính §3.6. DSP giảm hai so với ước tính do
RMSNorm dùng 31 và embedding dùng một DSP.

| Phân cấp | DSP48E2 | URAM | RAMB36E2 | RAMB18E2 | LUT | FF |
|---|---:|---:|---:|---:|---:|---:|
| `tinyllm_core` | 661 | 282 | 76 | 4 | 122.413 | 73.883 |
| `execution` | 661 | 0 | 5 | 0 | 58.475 | 38.645 |
| `transport` | 0 | 282 | 71 | 4 | 63.681 | 35.192 |
| `scheduler` | 0 | 0 | 0 | 0 | 266 | 46 |

Setup WNS −9,435 ns, TNS −298.615,625 ns với 159.261/328.393 endpoint vi
phạm. Đường xấu nhất đi từ chỉ số serializer DMA qua logic kiểm mô tả
model tới cổng dữ liệu ghi của activation, có 48 tầng logic và trễ
12,471 ns, gồm 8,857 ns trễ nối dây ước tính. Hold WHS +0,045 ns,
THS 0,000 ns và 0/328.393 endpoint vi phạm. Đường hold thấp nhất đi từ
thanh ghi căn lệch mảng tới đầu ghi BRAM của FIFO drain.

Có 0 endpoint nội bộ thiếu constraint. 637 bit vào và 699 bit ra thiếu
I/O delay theo phạm vi OOC đã duyệt. `HD.CLK_SRC` chưa gán vì vị trí bộ
đệm xung do thiết kế SoC xác định. Theo D07, slack OOC dùng để chẩn
đoán. Kiểm timing 300 MHz sau đặt và định tuyến thực hiện trên VCU118.

[Hồ sơ Vivado và bộ kiểm ánh xạ](runs/20261219T013853Z-6e-u200.json) ·
[Báo cáo tài nguyên](../../tb/out/6e-u200-serial/hierarchy.rpt) ·
[Báo cáo RAM](../../tb/out/6e-u200-serial/ram.rpt) ·
[Báo cáo timing](../../tb/out/6e-u200-serial/timing.rpt) ·
[Kiểm ràng buộc](../../tb/out/6e-u200-serial/check_timing.rpt)

## Kiểm lại sau đợt tối ưu lõi

RTL sau tối ưu gồm các commit đến `ad19244`. Đợt này đổi độ trễ, thời điểm
bắt đầu phép và nhiều tầng thanh ghi, nhưng không đổi số học. Đặc tả đã cập
nhật đến `0755d39`. Các phép kiểm thêm cho đợt này nằm trong
[kế hoạch kiểm chứng](../plans/compute_core_verification.md#ca-và-ma-trận-dr-bổ-sung-sau-đợt-tối-ưu-lõi).

### Mô phỏng khối và đường ghép

Các ca dưới đây chạy bằng Verilator 5.022 trên RTL của `456009a` với bộ kiểm
ở commit `9769af7`. Mọi ca đạt. Phần lớn lượt chạy trên cây làm việc
trước khi commit, nên `git_head` trong hồ sơ có thể là commit cũ hơn;
`source_sha256` ghi nội dung tệp đã chạy.

| Ca | Nội dung được kiểm lại | Hồ sơ |
|---|---|---|
| 5B-02 (`arithmetic`) | So số học của làn requant, PV, residual, FFN, embedding và tổng bình phương với số nguyên trên máy. | [hồ sơ](runs/20261223T010349Z-opt-arithmetic.json) |
| `matmul`, `rmsnorm`, `residual-ffn` | Độ trễ mặc định của testbench lấy từ `tinyllm_pkg`. | [hồ sơ](runs/20261223T010435Z-opt-latency.json) |
| `postprocess` | Khóa 5 chu kỳ sau mỗi entry `o`, `down`, `gate`, `up`. | [hồ sơ](runs/20261223T021113Z-opt-postprocess.json) |
| `core-interface` | Latency mặc định là 12; `L_MAX = 576` dừng elaboration. | [hồ sơ](runs/20261223T021819Z-opt-interface.json) |
| `scheduler` | Cấu hình mặc định và `L_MAX = 500`. | [hồ sơ](runs/20261223T012257Z-opt-scheduler.json) |
| `ram`, `ram-functional` | URAM đăng ký 4 tầng. | [hồ sơ](runs/20261223T011639Z-opt-ram.json) |
| `transport` | Mask ghi V thẳng hàng 16 byte; `kill` giữa một chunk V. | [hồ sơ](runs/20261223T011630Z-opt-transport.json) |
| `linear-kv` | Đường ghép có bộ kiểm word W chưa đọc không bị ghi đè. | [hồ sơ](runs/20261223T014134Z-opt-linear-kv.json) |
| `execution` | Đường thực thi có cùng bộ kiểm đệm W. | [hồ sơ](runs/20261223T015450Z-opt-execution.json) |

Lượt `transport` trong hồ sơ dùng `transport.cpp` trước khi thêm phép kiểm
12 cạnh ngay sau `kill`. Kịch bản `storage` đã chạy lại và đạt với tệp ở
`9769af7`; lượt chạy lại này không có hồ sơ riêng.

Ca `arithmetic` mới thay kết quả 5B-02 cũ. Kết quả cũ kiểm các module
requant dùng chung đã không còn được lõi sử dụng, nên các module đó đã được
xóa. Ca mới kiểm số học của các đường hậu xử lý đang dùng.

### Hồi quy cuối

Mọi ca dưới đây đạt ở lượt chạy được ghi.

| Ca | Kết quả | Hồ sơ |
|---|---|---|
| `pe`, `fifo`, `dma-bus`, `rope`, `attention`, `argmax`, `performance`, `sim-runner`, `ddr-*` | Đạt | [hồ sơ](runs/20261223T021934Z-opt-blocks.json) |
| `core-segments` | Đạt, có bộ kiểm đệm W | [hồ sơ](runs/20261223T023130Z-opt-segments.json) |
| `core-run` | Đạt chuỗi lệnh ngắn, bốn lượt logits và prefill nối thêm token | [hồ sơ](runs/20261223T023324Z-opt-core-run.json) |
| 6A-01, 6D-03 với `L_prev=3` | Khớp golden, decode trả ID 824 ở cả bốn cấu hình DDR | [hồ sơ](runs/20261223T003323Z-opt-decode-l3.json) |
| 6A-03 | Prefill 65 token một lượt và chia 62 + 3 khớp nhau và khớp golden | [hồ sơ](runs/20261223T031616Z-opt-6a-split.json) |
| 6B-01, 6B-02 | Chuỗi ID 30, 824, 31 và dừng theo EOS | [hồ sơ](runs/20261223T042207Z-opt-6b-generate.json) |
| 6C-01 đến 6C-06 | Mã lỗi, phục hồi, reset và lượt chạy lại khớp golden | [hồ sơ](runs/20261223T062355Z-opt-6c-recovery.json) |
| 6D-04 | Ba lượt đo tùy chọn trả ID 198 | [hồ sơ](runs/20261223T060242Z-opt-6d-options.json) |
| 6D-05 | Prefill 512 token trả ID 19, khớp golden và KV | [hồ sơ](runs/20261223T010604Z-opt-6d-prefill.json) |
| 6D-03 với `L_prev=511` | Prefill 511 token trả ID 198. Bốn lượt decode trả ID 19, khớp golden, đọc 136.028.800 byte | [hồ sơ](runs/20261223T054320Z-opt-decode-l511.json) |

Ở lượt đầu trên `ce7f837`, ca 6C-06 không đạt: bộ đếm `busy` còn giá trị 1 sau reset dài một chu kỳ
khi lõi đang bận, trái với DR-10-04. `ad19244` sửa lỗi này và thêm tình huống đó vào ca `performance`.
Phép kiểm mới không đạt trên RTL cũ. Nhóm 6C, `performance` và `core-interface` đã chạy lại trên
`ad19244`. Các ca khác trong bảng chạy trên commit trước đó. RTL của các commit đó chỉ khác bản cuối ở lệnh
reset trên, ở các module không dùng đã xóa và ở độ rộng `BLOCK_W`, vốn không đổi với `L_MAX` = 512.

6A-04 và 6B-03 (`core-6ab-context`) không chạy lại. 6D-05 và 6D-03 với `L_prev=511` đã đối chiếu
prefill 512, prefill 511 và decode sau 511 token với golden. Phần chưa kiểm lại là chạy liên
tiếp các lệnh dài đó trên cùng một lõi.

| Số đo, DDR 85% / 150 chu kỳ | Trước tối ưu | Sau tối ưu |
|---|---:|---:|
| Decode, `L_prev=3` | 2.500.766 | 2.500.791 |
| Decode, `L_prev=511` | 2.500.766 | 2.500.791 |
| Decode, bật logits, `L_prev=0` | 2.500.771 | 2.500.800 |
| Decode, nạp lại model, `L_prev=0` | 2.516.654 | 2.516.845 |
| Prefill 512 token | 104.167.824 | 104.692.978 |

### Đặt và định tuyến trên U200

Ba lượt place & route của `tinyllm_core` (OOC, `xcu200-fsgd2104-2-e`, chu kỳ
3,333 ns, Vivado 2023.2) đều chèn một `BUFGCE` thật và đi dây clock. Hai lượt
đầu dùng cùng RTL ở `6364e22` và khác vị trí bộ đệm. Lượt cuối dùng RTL cuối ở
`ad19244`. Lệnh chạy nằm trong
[hướng dẫn](../../tb/README.md#tổng-hợp-toàn-lõi-6e).

| Số đo sau route | `6364e22`, `BUFGCE_X0Y288` | `6364e22`, `BUFGCE_X1Y240` | `ad19244`, `BUFGCE_X0Y288` |
|---|---:|---:|---:|
| WNS / WHS (ns) | +0,061 / +0,012 | +0,068 / +0,010 | +0,074 / +0,009 |
| Vi phạm setup / hold | 0 / 0 | 0 / 0 | 0 / 0 |
| Fmax suy ra (MHz) | 305,6 | 306,3 | 306,8 |
| LUT / FF | 23.909 / 41.782 | 23.909 / 41.583 | 23.876 / 41.687 |

Cả ba lượt dùng 78 BRAM36, 5 BRAM18, 282 URAM và 645 DSP, không có dây lỗi
và không có dây qua SLR. Công suất ước tính của lượt cuối là 4,28 W khi không
có vector hoạt động. `check.py` cùng `inspect.tcl` đạt trên netlist sau tổng
hợp của lượt cuối: 576 PE, 645 DSP48E2, 282 URAM288, không có hộp đen.

Để so với bản trước tối ưu, công suất động được ước tính sau tổng hợp cho cả hai
netlist ở 300 MHz, không dùng vector: 2,605 W trước và 1,744 W sau. Bản trước
không đạt tần số này, nên hai số chỉ dùng để so tương đối.

Giới hạn của kết quả này:

- Mức dư 0,06 đến 0,07 ns là mỏng. Clock uncertainty chỉ là 0,035 ns mặc định,
  chưa tính jitter của MMCM.
- Lõi đứng riêng và nằm trong một SLR. Khi ghép hệ thống phải kiểm lại.
- 637 chân vào và 699 chân ra chưa có ràng buộc trễ.
- Chưa mô phỏng netlist sau route.

Bản `7caf5df`, trước bước đóng timing toàn lõi, cho WNS −0,330 ns khi clock được đi dây.
Số WNS dương trước đó của cùng netlist được đo với clock lý tưởng.
