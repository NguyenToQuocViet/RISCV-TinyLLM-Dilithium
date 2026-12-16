# Chọn Verilator và Vivado trên từng máy

Chạy từ thư mục gốc repository khi bắt đầu phiên có việc RTL và sau khi đổi
bản cài công cụ.

```bash
bash src/tinyllm/scripts/rtl_toolchain.sh info
```

Lệnh in tên máy, hệ điều hành, kiến trúc, đường dẫn và phiên bản của Verilator,
G++ và Vivado. Báo cáo cũng liệt kê `xsim`, `xvlog` và `xelab` trong cùng thư mục
`bin` của bản Vivado đã chọn. Công cụ thiếu được ghi là `unavailable`. Phiên làm
việc có thể tiếp tục với nhóm công cụ đang dùng được.

## Cấu hình cục bộ khi công cụ nằm ngoài PATH

Theo mặc định, bộ chọn dùng công cụ trên `PATH`. Nếu cần chọn bản cài cụ thể,
tạo `src/tinyllm/.rtl-toolchain.local.sh` **riêng trên máy đó** và đặt các dòng
cần dùng. Git bỏ qua file này. Dùng đường dẫn tuyệt đối, trỏ tới bản cài của
máy hiện tại.

```bash
TINYLLM_VERILATOR='/path/to/verilator/bin/verilator'
TINYLLM_GXX_BIN_DIR='/path/to/gcc/bin'
TINYLLM_VIVADO_SETTINGS='/path/to/Vivado/<version>/settings64.sh'
```

`TINYLLM_GXX_BIN_DIR` là thư mục chứa `g++` cho bước dựng C++ của Verilator.
Với Vivado ngoài `PATH`, dùng `settings64.sh` gốc của bản cài, cạnh thư mục
`bin`. Bộ chọn nạp môi trường đó khi gọi Vivado hoặc XSim. Sau khi sửa cấu
hình, chạy lại `info` để xác nhận đúng bản cài. Dùng cùng bộ chọn cho lệnh thực tế.

```bash
bash src/tinyllm/scripts/rtl_toolchain.sh verilator --version
bash src/tinyllm/scripts/rtl_toolchain.sh vivado -version
```

## Ghi bằng chứng khi chạy trên hai máy

- Lưu đầu ra `info` cùng hồ sơ từng đợt trong [sổ kết quả](compute_core_results.md).
  Khi đổi máy hoặc phiên bản công cụ, dùng thư mục dựng sạch và lưu hồ sơ lượt
  chạy mới. Nếu lệnh dựng chọn compiler riêng, ghi compiler thực từ log dựng.
- Cấu hình tham chiếu hiện hành là Verilator **5.020**, G++ **13.3.0** trên
  Linux x86-64, và Vivado/XSim **2023.2** theo
  [kế hoạch kiểm thử](../plans/compute_core_verification.md#môi-trường-và-cách-chạy).
  Có thể dùng bản khác để phát triển hoặc chẩn đoán. Ghi đúng công cụ, phiên bản
  và phạm vi đã kiểm. Chạy lại các ca dùng để nghiệm thu trên cấu hình tham
  chiếu nếu cấu hình thay thế chưa được chủ thiết kế chấp nhận.
- Khi đưa một cấu hình khác vào xem xét cho nghiệm thu, kiểm lại khả năng bắt
  assertion với lỗi cài trước và cách lấy mẫu theo kế hoạch. Với XSim/UNISIM,
  chạy các phép kiểm tương ứng trên chính bản cài sẽ dùng. Với OOC, giữ part,
  XDC và phạm vi thiết kế theo [kế hoạch tổng hợp](../plans/compute_core_verification.md#tổng-hợp-ooc).
