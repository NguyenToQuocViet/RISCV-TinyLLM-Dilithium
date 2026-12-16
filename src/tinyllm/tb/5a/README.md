# Hạ tầng mô phỏng 5A

Tệp [case.json mẫu](cases/ddr/case.json) là giao diện ghép với 5A.2.
`schema_version` là 1, `case_id` là tên ca và `seed` là số nguyên U32.
Các đường dẫn tính từ thư mục của `case.json`, kể cả `output_dir`.
Bỏ các trường dữ liệu khi ca không sử dụng chúng. Phiên 5A.2 quản lý schema
manifest, ảnh nhị phân và bản đồ vùng. Các tệp đi kèm ca DDR là dữ liệu nhỏ tự tạo.

## Lịch DDR v1

Ví dụ nằm trong [schedule.json](cases/ddr/schedule.json).
`blocks` ghi khoảng nửa mở `[start, start+cycles)` tính từ cạnh kích thích
đầu tiên (cạnh 1 sau reset). Kênh `ar`, `aw`, `w` chặn ready và `r`, `b`
trì hoãn phát valid. Khi đã phát valid thì payload giữ đến bắt tay.
`faults` chỉ mục giao dịch theo thứ tự nhận địa chỉ, bắt đầu từ 0.
Ở R, `beat` bắt đầu từ 0. B có một phản hồi cho mỗi địa chỉ.
`kind: "response"` mang `code` từ 1 đến 3. Các đột biến kiểm bộ giám sát
gồm `early`, `reorder`, `missing_last` và `repeat_last`.

`r_ready` và `b_ready` cho phép thử riêng tính ổn định của bộ phát phản hồi
với bộ nhận giả. Ca mô phỏng DMA thông thường giữ R/B sẵn sàng. Với mỗi lịch
tùy chỉnh, dùng tối đa một đột biến sai giao thức và chọn đúng giao dịch mà
kịch bản kích hoạt. Một lỗi mã phản hồi được tính riêng với lỗi giao thức.
DDR báo timeout ở cạnh 8192 của bench. Lịch có thể chặn tới cạnh 4095.

## Dựng sạch và chạy lại

Chạy từ thư mục gốc. Cần Python 3.11 trở lên và toolchain Verilator/C++ qua
launcher của TinyLLM.

```bash
r=src/tinyllm/tb/5a/run.py
bash src/tinyllm/scripts/rtl_toolchain.sh info
for lat in 0 1 3; do
  python3 "$r" clean-build --top pipe --lat "$lat"
  python3 "$r" lint --top pipe --lat "$lat"
  python3 "$r" run --top pipe --lat "$lat" --case src/tinyllm/tb/5a/cases/pipe/case.json
done
python3 "$r" clean-build --top ddr
python3 "$r" lint --top ddr
python3 "$r" run --top ddr --case src/tinyllm/tb/5a/cases/ddr/case.json
python3 "$r" run --top ddr --case src/tinyllm/tb/data5a/example/case.json
```

Lặp lại bước `run` để dùng bản dựng hiện có. Các bản dựng độc lập trong
`.build/`. Lệnh `clean-build` dọn riêng bản dựng của top và cấu hình được
chọn. Lượt chạy ghi JSON từng ca con, đếm mẫu, mã thoát, sai lệch đầu tiên,
log, lịch đã giải và VCD trong `output_dir/<cấu hình>/`. Các ca âm chỉ đạt
khi mã thoát khác 0 và có đúng chẩn đoán. Runner dùng Python MT19937 để sinh
lịch với seed của ca. Nó lấy lần lượt độ dài 0…31 cho AR, AW, W, R, B tại cạnh
1, 4, 8, rồi chạy lại cùng tệp lịch và so vết bắt tay.

Top pipeline lấy mẫu bắt tay trước cạnh và kiểm trạng thái giữ sau cạnh.
Hàng đợi C++ lưu mã cùng cạnh đến hạn. Mạch mẫu dùng flip-flop độ trễ
0, 1 hoặc 3 và một ngăn bắt tay. Top DDR đăng ký năm bit bắt tay trong SV.
Nguồn giả và mô hình DDR C++ lái từng kênh, đối chiếu bit đăng ký với các
tín hiệu trước cạnh. Hai bộ kiểm theo dõi các yêu cầu đã nhận và byte chờ
trả. Thứ tự R/B được kiểm bằng số giao dịch nội bộ của mô hình vì giao diện
ngoài không có ID. Mô hình giữ byte đã ghi qua reset, còn reset xóa hàng
đợi và phản hồi đang giữ. Hai phía đều dùng cùng cạnh reset.

Probe lấy địa chỉ descriptor trong bản đồ, hoặc địa chỉ đích đã căn đầu
tiên của vùng mẫu. Python đọc 64 byte tham chiếu từ ảnh, C++ nạp cùng vùng
qua bản đồ và trả qua giao dịch R đã bắt tay. Với manifest có tensor đi
kèm, runner đọc mã tại tọa độ của mẫu đã khai báo và so với mã trong
manifest. Các ca giao thức còn lại dùng dữ liệu nhỏ tự tạo. Bản đồ cung
cấp ánh xạ byte cho probe của 5A.

Với ảnh model do 5A.2 đóng gói, ca
[5a2-packed](cases/5a2-packed/case.json) ghép golden mẫu với ảnh và bản đồ
trong `tb/data5a/generated/ddr/`. Khi bộ vector thật đã xuất, chạy ca chung
của 5A.2 để kiểm cả tensor và ảnh thật.

```bash
python3 "$r" run --top ddr --case src/tinyllm/tb/5a/cases/5a2-packed/case.json
python3 "$r" run --top ddr --case src/tinyllm/tb/data5a/generated/case.json
```
