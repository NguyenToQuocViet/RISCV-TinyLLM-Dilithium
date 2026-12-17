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
- Dùng mã mốc để liên kết ca với tiêu chí trong
  [kế hoạch kiểm thử](../docs/plans/compute_core_verification.md) và bằng
  chứng. Khi bổ sung hoặc đổi hạ tầng dùng chung, cập nhật README này với
  thành phần, cách dùng và điều kiện cần thiết.

## Môi trường

Từ `src/tinyllm`, chạy bằng [môi trường Python chung](../docs/PROJECT.md#7-môi-trường-python).
Mô phỏng cần Verilator trong `PATH` hoặc biến `VERILATOR`, GNU Make và trình
biên dịch C++17.

## Chạy các ca đã đăng ký

```bash
.venv/bin/python -m tb.run
```

Mặc định lệnh chạy mọi ca đã đăng ký. Có thể lặp `--case` để chọn nhiều ca
theo tên đã đăng ký trong [`run.py`](run.py). Các ca cần ảnh sẽ tự chạy ca
tạo và kiểm ảnh trước. Lượt chạy mặc định ghi `results.json`, nhật ký và
ảnh DDR vào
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
