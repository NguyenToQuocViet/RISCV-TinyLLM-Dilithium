# Kế hoạch kiểm thử lõi TinyLLM ở Chặng 5–6

Phạm vi kiểm thử theo [lộ trình hiện thực RTL](compute_core_rtl.md), từ từng
khối đến toàn lõi tại cổng lõi. Trình mô phỏng RTL duy nhất là Verilator theo
[D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).

## Cách bổ sung theo mốc

Trước mỗi mốc, ghi đầu ra cần bàn giao, các ca cần để xác nhận đầu ra và
điều kiện đạt của từng ca. Mỗi ca có một mã gồm mã mốc và số thứ tự, như
`5A-01`. Ca kiểm có thể so với golden số học, kiểm hành vi theo đặc tả
hoặc dùng cả hai. Các mốc sau bổ sung ca theo phần RTL cần hiện thực và ghép.

Ma trận DR–testcase ghi những yêu cầu thực sự được kiểm và phần bằng chứng
mỗi ca có thể cung cấp. Một ca có thể kiểm nhiều DR. Ca tự kiểm hạ tầng có
thể dùng để bàn giao mốc dù không có DR riêng. Cột **Kết quả và bằng chứng**
ghi kết quả thực tế và dẫn đến hồ sơ có lệnh chạy, cấu hình và bằng chứng.
Khi bàn giao, ghi các ca còn thiếu theo mã.

## 5A. Chuẩn bị môi trường mô phỏng và dữ liệu DDR

### Điều kiện bàn giao 5A

| Đầu ra | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| Khung mô phỏng Verilator dùng chung | Có cách dựng, chạy và ghi kết quả có thể dùng lại. Mỗi ca tự cung cấp đỉnh mô phỏng, testbench, đầu vào, điểm quan sát và cách kiểm. Một ca mẫu xác nhận khung báo đúng kết quả đạt và lỗi. Dữ liệu golden số học được các ca cần đến chuẩn bị ở mốc tương ứng. | `5A-01` |
| Công cụ đóng gói và ảnh DDR đầy đủ | Từ `config.json`, `coefficients.safetensors` và `weights.safetensors` của bộ tham số v2.0, sinh được ảnh chứa bảng mô tả và đủ 244 mục cho SmolLM2-135M. Bàn giao lệnh tạo ảnh, ảnh đã sinh, địa chỉ nạp và địa chỉ bảng mô tả để testbench có thể nạp và truy cập ảnh. Đọc lại ảnh theo đặc tả để kiểm dữ liệu gốc và chạy các ca đầu vào sai bên dưới. [Bộ tham số v2.0](../design/numerical_contract.md#121-bộ-tham-số-và-artifact-v20) · [Bố trí DDR](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) · [Bảng mô tả model](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | `5A-02`, `5A-03` |
| Mô hình DDR cho testbench | Nạp ảnh DDR và phục vụ yêu cầu đọc, ghi qua cổng bộ nhớ của lõi. Dùng nguồn yêu cầu giả để xác nhận việc đọc ảnh đầy đủ, ghi và đọc lại, chặn luồng và trả lỗi. [Giao thức cổng bộ nhớ](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | `5A-04`, `5A-05` |

### Tệp bàn giao và cách dùng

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
  Tạo `Ddr(image_path, load_address)` để nạp ảnh. Mỗi chu kỳ gọi `drive` khi
  xung ở mức thấp, để tín hiệu ổn định, gọi `commit` theo tín hiệu bắt tay
  trước cạnh lên, rồi chạy cạnh lên. Dùng `Ddr::Gates` để chặn tiếp nhận
  hoặc trì hoãn phản hồi, và `Ddr::Error` để chọn phản hồi báo lỗi.
- [`tb/run.py`](../../tb/run.py) chạy tuần tự các ca trong
  [`tb/tests/`](../../tb/tests/). Các mẫu gồm
  [mạch và testbench tự kiểm khung](../../tb/tests/sim_runner/pipe_sample.sv)
  ([C++](../../tb/tests/sim_runner/pipe.cpp), [ca chạy](../../tb/tests/sim_runner/cases.py)),
  [ca kiểm ảnh](../../tb/tests/ddr_image/cases.py), và
  [ca kiểm cổng DDR](../../tb/tests/ddr_port/cases.py) với
  [nguồn yêu cầu giả](../../tb/tests/ddr_port/ddr.cpp) và
  [mạch lấy mẫu bắt tay](../../tb/tests/ddr_port/ddr_sample.sv).

Từ `src/tinyllm`, chạy bằng [môi trường Python chung](../PROJECT.md#7-môi-trường-python).
Mô phỏng cần Verilator trong `PATH` hoặc biến `VERILATOR`, GNU Make và trình
biên dịch C++17.

```bash
.venv/bin/python -m tb.run
```

Mặc định lệnh chạy mọi ca đã đăng ký. Có thể lặp `--case` để chọn nhiều ca
theo tên trong bảng bên dưới. Các ca cần ảnh sẽ tự chạy ca tạo và kiểm ảnh
trước. Lượt chạy mặc định ghi `results.json`, nhật ký và ảnh DDR vào
`tb/out/compute-core/`. Trước khi bắt đầu lượt mặc định tiếp theo, lệnh chuyển
thư mục của lượt cũ sang `tb/out/archive/`. Có thể dùng `--out` để chạy vào
một thư mục mới khi cần giữ nguyên lượt hiện tại. Hồ sơ bàn giao được lưu
trong [thư mục chung cho Chặng 5–6](../verification/runs/).

Để dựng một đỉnh mới, truyền các tệp RTL và testbench vào lệnh dùng chung.
Có thể lặp `--sv`, `--cpp` và truyền đối số bằng `--arg=<giá-trị>`. Ví dụ
sau tạo kết quả trong thư mục do `--out` chỉ định.

```bash
.venv/bin/python tb/sim/run.py --top pipe_sample \
  --sv tb/tests/sim_runner/pipe_sample.sv --cpp tb/tests/sim_runner/pipe.cpp \
  --out tb/out/compute-core/examples/pipe --arg=correct
```

Để tạo ảnh DDR riêng, chọn đường dẫn đầu ra cho `pack`, rồi dùng cùng
đường dẫn cho `verify`:

```bash
.venv/bin/python -m tools.ddr_image.image pack tb/out/compute-core/ddr/model.bin
.venv/bin/python -m tools.ddr_image.image verify tb/out/compute-core/ddr/model.bin
```

Lệnh `pack` sinh thêm `model.bin.json`. Nạp tệp ảnh bắt đầu tại
`load_address` và dùng `descriptor_address` để truy cập bảng mô tả. Hai địa
chỉ mặc định đều là `0x00010000`. Dùng `--artifact` để chỉ định thư mục bộ
tham số và `--load-address` để đặt địa chỉ nạp căn 4 KiB trong không gian
31 bit. Ảnh và thông tin nạp của lượt bàn giao là
`tb/out/compute-core/ddr/model.bin` và `tb/out/compute-core/ddr/model.bin.json`.
Git bỏ qua `tb/out/`, nên các đầu ra cục bộ được tạo khi chạy lệnh.

### Ca kiểm tra 5A

[Hồ sơ chạy hiện hành](../verification/runs/20261217T031450Z.json) ghi lệnh,
cấu hình, phiên bản công cụ, mã thoát và kết quả từng ca. [Lượt trước khi
tổ chức lại mã](../verification/runs/20261216T172504Z.json) lưu để đối chiếu.

| Mã | Đối tượng và kích thích | Kết quả mong đợi | Kết quả và bằng chứng |
|---|---|---|---|
| `5A-01` | Dựng và chạy một mạch SystemVerilog tối giản qua khung Verilator. Testcase tự đặt giá trị và chu kỳ đầu ra mong đợi. Chạy lại với một kỳ vọng cố ý sai. | Lượt đúng báo đạt và trả mã thoát 0. Lượt sai báo phép so thất bại và trả mã thoát khác 0. | Đạt · `sim-runner`. Lượt đúng thoát 0. Kỳ vọng sai báo sai giá trị tại cạnh 3 và thoát 1. |
| `5A-02` | Đối chiếu SHA-256 của ba tệp tham số với bản ghi Chặng 4, sinh ảnh đầy đủ rồi đọc lại bằng bộ giải mã độc lập với logic ghi ảnh. [Dấu vân tay tham số Chặng 4](../../quantize/results/numerical/shared_smooth/heldout_v2.json) | Bảng mô tả đúng phiên bản, kích thước, tham số model và đủ 244 bản ghi. Các vùng hợp lệ, căn lề và có phần đệm đúng đặc tả. Giải ngược trọng số, hệ số và bảng tra theo bố trí DDR để so từng mã với dữ liệu nguồn. Hai bản W dùng cho LM head và embedding giải ra cùng tensor. Ba bảng RoPE tái tạo đúng mã C và S của ROM nguồn. | Đạt · `ddr-image-roundtrip`. SHA-256 của ba tệp khớp Chặng 4. Giải mã đủ 244 mục và khớp từng mã nguồn. |
| `5A-03` | Dùng bản sao đầu vào để thử một hệ số dùng khi xả có số dịch ngoài 18–33. Dùng bản sao ảnh đã đóng gói để đổi một mã R192 hoặc SiLU rồi chạy bộ đối chiếu ảnh. | Công cụ từ chối đầu vào sai. Bộ đối chiếu phát hiện mã bị đổi và báo mục sai. | Đạt · `ddr-image-rejection`. Số dịch 17 bị từ chối. Đổi nút R192 đầu tiên được báo đúng vị trí. Cả hai lượt thoát 1. |
| `5A-04` | Ở cấu hình mặc định của cổng bộ nhớ, nguồn giả phát các yêu cầu đọc có dữ liệu phân biệt, gồm yêu cầu đọc ít nhất một từ thuộc bảng mô tả từ ảnh đầy đủ. Ghi vào vùng kiểm thử bằng cách gửi địa chỉ và dữ liệu ở các cạnh khác nhau, rồi đọc lại. | Từ dữ liệu ứng với đúng địa chỉ byte và thứ tự yêu cầu. Mỗi lượt trả đủ số từ với `last` ở từ cuối. Mô hình chỉ trả phản hồi ghi sau khi đã nhận đủ địa chỉ và dữ liệu, đúng một lần cho mỗi yêu cầu. Đọc lại vùng ghi cho đúng các byte đã gửi. | Đạt · `ddr-read-write`. So toàn bộ 167.501.824 byte qua cổng giả, gồm bảng mô tả. Hai yêu cầu ghi trả đúng hai phản hồi và đọc lại đúng 192 byte. |
| `5A-05` | Chặn tiếp nhận yêu cầu trong vài chu kỳ rồi nhả chặn. Trì hoãn một phản hồi đã chọn và cho một giao dịch trả mã lỗi bộ nhớ `10` trong khi còn yêu cầu đã nhận cần hoàn tất. | Yêu cầu chỉ được nhận khi bắt tay thành công. Mô hình trả phản hồi sau khi đã nhận yêu cầu tương ứng, hoàn tất các giao dịch đã nhận đúng thứ tự và trả mã lỗi ở đúng phản hồi đã chọn. | Đạt · `ddr-stalls-error`. Chặn tiếp nhận ba cạnh và trì hoãn phản hồi ba cạnh. Mã lỗi `10` đến ở từ đã chọn, sau đó trả đủ yêu cầu còn chờ. |

### Ma trận DR–testcase của 5A

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5A |
|---|---|---|
| [DR-03-01 đến DR-03-07, DR-03-09 đến DR-03-13](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) | `5A-02` | Phần bố trí, thứ tự byte, căn lề, phần đệm và mã dữ liệu trong ảnh đã đóng gói. |
| [DR-08-02 và DR-08-04](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | `5A-02` | Định dạng bảng mô tả và các bản ghi mà công cụ xuất ra DDR. |
| [DR-03-15 đến DR-03-20](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | `5A-02`, `5A-03` | Đầu ra đúng với bộ tham số v2.0. Ca sai chứng minh hai điều kiện cụ thể là từ chối hệ số xả ngoài miền và phát hiện sai mã trong bảng đã đóng gói. |
| [DR-02-25](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), [DR-06-05](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng) | `5A-03` | Phần từ chối số dịch ngoài miền của hệ số dùng khi xả. |
| [DR-00-06](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [DR-00-28, DR-00-33 và DR-00-35](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | `5A-04`, `5A-05` | Phần hành vi của mô hình phía bộ nhớ khi giao dịch với nguồn giả. Bằng chứng về hành vi DMA lấy ở mốc có RTL DMA thật. |
