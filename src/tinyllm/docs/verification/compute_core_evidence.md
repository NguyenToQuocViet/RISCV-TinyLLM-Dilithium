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
  liệu cùng bit hiệu lực. [`tinyllm_rshift_rne.sv`](../../rtl/common/tinyllm_rshift_rne.sv) ·
  [`tinyllm_sat.sv`](../../rtl/common/tinyllm_sat.sv) · [`tinyllm_requant_fixed.sv`](../../rtl/common/tinyllm_requant_fixed.sv) ·
  [`tinyllm_requant.sv`](../../rtl/common/tinyllm_requant.sv) ·
  [`tinyllm_requant_datapath.sv`](../../rtl/common/tinyllm_requant_datapath.sv) · [`tinyllm_pipe.sv`](../../rtl/common/tinyllm_pipe.sv)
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
  [làn số học](../../rtl/postprocess/tinyllm_pp_lane.sv).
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
