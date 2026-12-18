# Kế hoạch kiểm thử lõi TinyLLM ở Chặng 5–6

Phạm vi kiểm thử theo [lộ trình hiện thực RTL](compute_core_rtl.md), từ từng
khối đến toàn lõi tại cổng lõi. Trình mô phỏng RTL duy nhất là Verilator theo
[D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).

## Cách bổ sung theo mốc

Trước khi duyệt một mốc, ghi đầu ra cần bàn giao và các ca xác nhận đầu ra đó.
Mỗi ca dùng một mã ổn định như `5A-01` và nêu kích thích, cấu hình cần kiểm,
điểm quan sát và kết quả mong đợi. Ca kiểm có thể so với golden số học, kiểm
hành vi theo đặc tả hoặc dùng cả hai.

Ma trận DR–ca kiểm nối các yêu cầu trong đặc tả với mã ca và phạm vi dự kiến
bao phủ. Một ca có thể kiểm nhiều DR. Ca tự kiểm hạ tầng có thể dùng để bàn
giao dù không có DR riêng. Cập nhật điều kiện đã duyệt khi chủ thiết kế duyệt
thay đổi tương ứng. Dùng lại mã ca để tra kết quả thực tế và hồ sơ chạy.
[Hồ sơ kiểm chứng và bàn giao](../verification/compute_core_evidence.md)

## 5A. Chuẩn bị môi trường mô phỏng và dữ liệu DDR

[Kết quả và tệp bàn giao](../verification/compute_core_evidence.md#5a-chuẩn-bị-môi-trường-mô-phỏng-và-dữ-liệu-ddr).

### Điều kiện bàn giao 5A

| Đầu ra | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| Khung mô phỏng Verilator dùng chung | Có cách dựng, chạy và ghi kết quả có thể dùng lại. Mỗi ca tự cung cấp đỉnh mô phỏng, testbench, đầu vào, điểm quan sát và cách kiểm. Một ca mẫu xác nhận khung báo đúng kết quả đạt và lỗi. Dữ liệu golden số học được các ca cần đến chuẩn bị ở mốc tương ứng. | `5A-01` |
| Công cụ đóng gói và ảnh DDR đầy đủ | Từ `config.json`, `coefficients.safetensors` và `weights.safetensors` của bộ tham số v2.0, sinh được ảnh chứa bảng mô tả và đủ 244 mục cho SmolLM2-135M. Bàn giao lệnh tạo ảnh, ảnh đã sinh, địa chỉ nạp và địa chỉ bảng mô tả để testbench có thể nạp và truy cập ảnh. Đọc lại ảnh theo đặc tả để kiểm dữ liệu gốc và chạy các ca đầu vào sai bên dưới. [Bộ tham số v2.0](../design/numerical_contract.md#121-bộ-tham-số-và-artifact-v20) · [Bố trí DDR](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) · [Bảng mô tả model](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | `5A-02`, `5A-03` |
| Mô hình DDR cho testbench | Nạp ảnh DDR và phục vụ yêu cầu đọc, ghi qua cổng bộ nhớ của lõi. Dùng nguồn yêu cầu giả để xác nhận việc đọc ảnh đầy đủ, ghi và đọc lại, chặn luồng và trả lỗi. [Giao thức cổng bộ nhớ](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | `5A-04`, `5A-05` |

### Ca kiểm tra 5A

| Mã | Đối tượng và kích thích | Kết quả mong đợi |
|---|---|---|
| `5A-01` | Dựng và chạy một mạch SystemVerilog tối giản qua khung Verilator. Testcase tự đặt giá trị và chu kỳ đầu ra mong đợi. Chạy lại với một kỳ vọng cố ý sai. | Lượt đúng báo đạt và trả mã thoát 0. Lượt sai báo phép so thất bại và trả mã thoát khác 0. |
| `5A-02` | Đối chiếu SHA-256 của ba tệp tham số với bản ghi Chặng 4, sinh ảnh đầy đủ rồi đọc lại bằng bộ giải mã độc lập với logic ghi ảnh. [Dấu vân tay tham số Chặng 4](../../quantize/results/numerical/shared_smooth/heldout_v2.json) | Bảng mô tả đúng phiên bản, kích thước, tham số model và đủ 244 bản ghi. Các vùng hợp lệ, căn lề và có phần đệm đúng đặc tả. Giải ngược trọng số, hệ số và bảng tra theo bố trí DDR để so từng mã với dữ liệu nguồn. Hai bản W dùng cho LM head và embedding giải ra cùng tensor. Ba bảng RoPE tái tạo đúng mã C và S của ROM nguồn. |
| `5A-03` | Dùng bản sao đầu vào để thử một hệ số dùng khi xả có số dịch ngoài 18–33. Dùng bản sao ảnh đã đóng gói để đổi một mã R192 hoặc SiLU rồi chạy bộ đối chiếu ảnh. | Công cụ từ chối đầu vào sai. Bộ đối chiếu phát hiện mã bị đổi và báo mục sai. |
| `5A-04` | Ở cấu hình mặc định của cổng bộ nhớ, nguồn giả phát các yêu cầu đọc có dữ liệu phân biệt, gồm yêu cầu đọc ít nhất một từ thuộc bảng mô tả từ ảnh đầy đủ. Ghi vào vùng kiểm thử bằng cách gửi địa chỉ và dữ liệu ở các cạnh khác nhau, rồi đọc lại. | Từ dữ liệu ứng với đúng địa chỉ byte và thứ tự yêu cầu. Mỗi lượt trả đủ số từ với `last` ở từ cuối. Mô hình chỉ trả phản hồi ghi sau khi đã nhận đủ địa chỉ và dữ liệu, đúng một lần cho mỗi yêu cầu. Đọc lại vùng ghi cho đúng các byte đã gửi. |
| `5A-05` | Chặn tiếp nhận yêu cầu trong vài chu kỳ rồi nhả chặn. Trì hoãn một phản hồi đã chọn và cho một giao dịch trả mã lỗi bộ nhớ `10` trong khi còn yêu cầu đã nhận cần hoàn tất. | Yêu cầu chỉ được nhận khi bắt tay thành công. Mô hình trả phản hồi sau khi đã nhận yêu cầu tương ứng, hoàn tất các giao dịch đã nhận đúng thứ tự và trả mã lỗi ở đúng phản hồi đã chọn. |

### Ma trận DR–testcase của 5A

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5A |
|---|---|---|
| [DR-03-01 đến DR-03-07, DR-03-09 đến DR-03-13](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr) | `5A-02` | Phần bố trí, thứ tự byte, căn lề, phần đệm và mã dữ liệu trong ảnh đã đóng gói. |
| [DR-08-02 và DR-08-04](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | `5A-02` | Định dạng bảng mô tả và các bản ghi mà công cụ xuất ra DDR. |
| [DR-03-15 đến DR-03-20](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | `5A-02`, `5A-03` | Đầu ra đúng với bộ tham số v2.0. Ca sai chứng minh hai điều kiện cụ thể là từ chối hệ số xả ngoài miền và phát hiện sai mã trong bảng đã đóng gói. |
| [DR-02-25](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), [DR-06-05](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng) | `5A-03` | Phần từ chối số dịch ngoài miền của hệ số dùng khi xả. |
| [DR-00-06](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [DR-00-28, DR-00-33 và DR-00-35](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | `5A-04`, `5A-05` | Phần hành vi của mô hình phía bộ nhớ khi giao dịch với nguồn giả. Bằng chứng về hành vi DMA lấy ở mốc có RTL DMA thật. |

## 5B. Nền RTL của lõi

[Kết quả và tệp bàn giao](../verification/compute_core_evidence.md#5b-nền-rtl-của-lõi).

### Điều kiện bàn giao 5B

| Đầu ra | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| Gói kiểu và đỉnh lõi | Các `package` SystemVerilog khai báo kiểu dữ liệu, hằng số và mã dùng chung, gồm kiểu có dấu, mã phép/lỗi và kiểu đóng gói mô tả phép hoặc nhãn xả. Các tín hiệu được khai báo tại cổng hoặc dây nối của module. Đỉnh dựng được với đủ cổng lệnh, token, bộ nhớ, trạng thái (gồm `perf_*`), `clk` và `rst_n` theo mục 0.2. Phần xử lý lệnh, DMA và bộ đếm được ghép ở 5C. | `5B-01` |
| Phép tính nền và PE | Hiện thực module dịch phải RNE, bão hòa và nhân–dịch theo mục 2.3. Kiểm một PE từ toán hạng qua cộng dồn tới thanh ghi đệm xả theo mục 2.4 và 4.3. Mảng OS-G được ghép ở 5D, còn cách hiện thực phép chia đặc thù và các hàm phi tuyến được kiểm cùng khối sử dụng. | `5B-02`, `5B-03`, `5B-06` |
| RAM và FIFO | Hiện thực các khối RAM đồng bộ cơ sở cho BRAM/URAM và kiểm FIFO có giữ/trả chỗ khi đầu vào đi qua đường trễ cố định. Kiểm FIFO xả theo ngăn với nguồn cột và đích giả. Giữ chỗ cho phản hồi DDR được kiểm với DMA ở 5C. Giữ chỗ gắn với lịch phát mảng và đường hậu xử lý được kiểm khi ghép ở 5D–5E. | `5B-04`, `5B-05`, `5B-06` |

### Kiểm tham số và độ trễ

Các ca dựng và mô phỏng dùng cấu hình hợp lệ theo đặc tả, gồm các độ rộng
`MEM_DW`, khoảng số dịch, độ trễ `LAT` và độ sâu FIFO được chọn cho từng ca.
Kiểm bảng mô tả model do RTL đọc lúc chạy thuộc 5C.

Trong mô phỏng, testbench đánh dấu cạnh nhận yêu cầu hoặc toán hạng và kiểm
dữ liệu, nhãn và bit hiệu lực ở cạnh trả theo độ trễ đã khai báo. Kiểm cả các
đầu vào liên tiếp và chu kỳ trống để phát hiện dữ liệu lệch với `valid` hoặc
nhãn. Khi ghép, khối nhận dùng `valid` để lấy kết quả. Độ trễ của các đoạn
đã kiểm là đầu vào để căn các đường song song và đối chiếu thời điểm trả
chỗ, độ sâu FIFO và nhịp phát theo mục 9.6.2.

### Ca kiểm tra 5B

| Mã | Đối tượng và kích thích | Kết quả mong đợi |
|---|---|---|
| `5B-01` | Dựng đỉnh theo cấu hình mặc định và các độ rộng `MEM_DW` có trong đặc tả. Kiểm các kiểu và giá trị mặc định trong gói dùng chung. | Ba cấu hình dựng được. Tên, hướng, độ rộng, dấu, mã hóa và giá trị mặc định khớp đặc tả. |
| `5B-02` | Cấp liên tiếp và xen chu kỳ trống cho các module số học. Thử số âm, điểm đúng nửa, dịch 0, dịch phải và dịch trái theo miền từng bản, cận bão hòa, cấu hình tổ hợp và có thanh ghi áp dụng được. Reset hoặc hủy khi còn dữ liệu trong pipeline. | Mã nguyên khớp từng bit với tham chiếu số nguyên độc lập. `out_valid` đến đúng `LAT` chu kỳ sau `in_valid`, giữ thứ tự và không trả mục đã hủy. |
| `5B-03` | Cấp các cặp A12×W8, Q8×K8 và E8×V8, kể cả mã cực trị, cho một PE. Thử cả năm tổ hợp `acc`, `first`, `cap`, chèn chu kỳ trống, hạ `row_en`, reset và hủy. | Tích và tổng đúng dấu, P giữ hoặc cập nhật ở đúng cạnh. Thanh ghi đệm lấy tổng cũ khi `cap` có hiệu lực và dịch theo điều khiển xả. Assertion kiểm bit dấu trước khi thu hẹp S30. |
| `5B-04` | Ghi và đọc RAM qua các cổng dùng ở khối cơ sở, gồm ghi trọn từ BRAM, ghi URAM theo mặt nạ byte và đọc liên tiếp. Kiểm reset/hủy ở đường đọc có bit hiệu lực. | Dữ liệu và hiệu lực về đúng cạnh. Byte ngoài mặt nạ giữ giá trị cũ. Mục đọc mất hiệu lực theo reset/hủy và nội dung RAM được giữ. |
| `5B-05` | Phát các mục phân biệt qua đường có độ trễ cố định tới FIFO. Chặn đích khi còn mục trên đường về, rồi nhả chặn. Với FIFO xả mặc định, giữ đủ hai ngăn, đưa yêu cầu giữ ngăn thứ ba và chặn đích ở cột 63 của ngăn đầu vài cạnh. Sau đó nhận cột 63 và đọc tiếp qua biên ngăn. Thử reset/hủy khi còn mục đã giữ chỗ. | Chỗ đã giữ tính cả mục còn trên đường về. Phía phát dừng giao dịch mới khi hết chỗ và các mục đã phát vẫn về đủ. So từng mục, cột, mặt nạ và nhãn với thứ tự mong đợi. FIFO xả giữ đầu ra ổn định khi bị chặn, trả ngăn khi bắt tay cột 63 và chỉ nhận yêu cầu giữ ngăn mới từ chu kỳ sau. Reset/hủy thu hồi hiệu lực và chỗ đã giữ. |
| `5B-06` | Dùng PE hoặc từng bản RAM đại diện làm đỉnh tổng hợp riêng (`synth_design -mode out_of_context`) trên linh kiện chọn theo [D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga). Đọc `report_utilization`, `report_ram_utilization` và kiểm cell, thuộc tính cổng và nối dây trong netlist sau tổng hợp. | Báo cáo xác nhận số lượng và loại tài nguyên. Netlist xác nhận phép nhân và cộng dồn của PE dùng cùng một DSP48E2. Các bản RAM dùng đúng loại, cấu hình cổng và kết nối cho phép ghi theo byte tại nơi yêu cầu. |

### Ma trận DR–testcase của 5B

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5B |
|---|---|---|
| [DR-00-04, DR-00-27 và các bảng cổng ở mục 0.2](../design/compute_core/00-ranh-gioi.md#02-giao-diện-của-lõi), [DR-01-08](../design/compute_core/01-tong-quan.md#131-tham-số-lúc-tổng-hợp), [DR-02-14 đến DR-02-16](../design/compute_core/02-so-hoc.md#233-nhândịch), [DR-04-20](../design/compute_core/04-matmul-os-g.md#443-thời-điểm), [DR-09-01](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) và [DR-09-10](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | `5B-01`, `5B-02` | Khai báo giao diện, kiểu, tham số tĩnh và biểu diễn số dịch ở các khối bàn giao. |
| [DR-02-05 đến DR-02-10 và DR-02-13 đến DR-02-19](../design/compute_core/02-so-hoc.md#23-phép-tính-nền), [DR-02-24](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | `5B-02` | Mã và độ trễ của các phép tính nền được hiện thực ở 5B, gồm cận trung gian và quy tắc hiệu lực. |
| [DR-02-20, DR-02-21 và DR-02-23](../design/compute_core/02-so-hoc.md#24-cộng-dồn), [DR-04-09 đến DR-04-16](../design/compute_core/04-matmul-os-g.md#43-pe) | `5B-03`, `5B-06` | Hành vi, độ trễ, thu hẹp và ánh xạ của một PE. |
| [DR-03-21 và DR-03-22](../design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách), [DR-09-04 và DR-09-06](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | `5B-04`, `5B-06` | Cổng, độ trễ, hiệu lực và mặt nạ ghi của RAM cơ sở. |
| [DR-04-30](../design/compute_core/04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile), [DR-09-35 đến DR-09-38](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ), [DR-09-44](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | `5B-05` | Giữ/trả chỗ và đọc trước ở cấp FIFO. Dùng nguồn/đích giả để kiểm chặn luồng và mục còn trên đường về. |

## 5C. Điều khiển lệnh, DMA và bộ nhớ

[Kết quả và tệp bàn giao](../verification/compute_core_evidence.md#5c-điều-khiển-lệnh-dma-và-bộ-nhớ).

### Điều kiện bàn giao 5C

| Đầu ra RTL | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| DMA đọc, ghi và bộ đệm chuyển độ rộng | DMA là bên duy nhất phát giao dịch ra cổng bộ nhớ. Kiểm năm luồng đọc, phân xử, tách yêu cầu tại biên 4 KiB, giữ chỗ trước khi phát, định tuyến dữ liệu trả về và xả từ 512 bit thành từ 32 bit đúng đích. Đường ghi gửi địa chỉ và dữ liệu độc lập, giữ địa chỉ yêu cầu tới phản hồi và kết thúc đúng khi hủy hoặc reset. | `5C-01`, `5C-07`, `5C-10`, `5C-12` |
| Điều phối cấp lệnh và bảng mô tả | Nối đỉnh 5B qua cổng lệnh, token, bộ nhớ và trạng thái. Hiện thực kiểm lệnh/ID, nạp và kiểm bảng mô tả, giữ tham số và bảng địa chỉ, dùng lại model, giữ lỗi và thu hồi. Khi nạp model mới, chỉ cho model có hiệu lực sau khi DMA đã nạp xong khối hệ số toàn cục. Kiểm đường hoàn tất lệnh, gồm chờ riêng `arg_done` và `dma_done`, giữ token khi bị chặn và cập nhật `cache_len` tại lần nhận token ra. | `5C-02`, `5C-03`, `5C-04`, `5C-10`, `5C-12` |
| Bộ đệm W, hệ số, bản ghi embedding và logits | Nối DMA với các bộ đệm thật và đường đọc dành cho bên sử dụng. W hỗ trợ ba làn ở chế độ tách và vòng dùng chung. Hệ số gồm các bảng toàn cục, hai nửa hệ số layer và SiLU, cùng vòng hệ số LM head. Bản ghi embedding và logits dùng hai ngăn với quy tắc giữ/trả chỗ tương ứng. | `5C-04` đến `5C-07`, `5C-10`, `5C-12`, `5C-13` |
| Bộ đệm activation, bộ gom và RAM KV | Activation có đủ vùng và bank, đường đọc A, đường ghi và đọc lại B. Bộ gom ghi K theo mặt nạ byte và V theo từ vào RAM KV, rồi đọc lại qua cổng dành cho bên cấp mảng. Kiểm thứ tự dữ liệu và độ trễ. Sau khi nhận đủ K và V của layer, phát `kv_done` tại cạnh ghi cuối vào RAM KV. | `5C-08`, `5C-09`, `5C-13` |
| Thống kê | Nối sự kiện thật từ cổng lõi, điều phối cấp lệnh và DMA. Kiểm các bộ đếm toàn lượt, thống kê theo layer và cổng `perf_*`. Dùng sự kiện giả tại giao diện thống kê cho các nguồn thuộc mảng và lịch phép chưa ghép. | `5C-11`, `5C-12`, `5C-13` |

**Điểm bàn giao sang 5D–5F.** 5C bàn giao đường vận chuyển và lưu trữ dữ liệu
qua các cổng đã đặc tả. Testbench dùng nguồn hoặc đích giả tại các giao diện
của mảng, hậu xử lý, embedding, RMSNorm và argmax chưa có RTL. Các nguồn và
đích này chỉ nằm trong môi trường kiểm. Kiểm đường Linear với mảng thật ở 5D,
các phép theo mô hình ở 5E và máy phát lịch decoder ở 5F. Bộ đệm bản ghi và
logits được kiểm với mã có sẵn, còn phép đổi mã embedding và chọn token được
kiểm khi ghép khối tính.

### Trình tự ghép và dữ liệu kiểm

1. Dựng DMA và kiểm giao dịch độc lập. Nối điều phối cấp lệnh, bộ đọc bảng và
   đích hệ số toàn cục. Dùng cổng lõi để kiểm từ nhận lệnh tới khi đọc được bản
   ghi embedding trên ảnh thật.
2. Ghép DMA với các bộ đệm W, hệ số layer/SiLU, hệ số LM head và ngăn logits.
   Kiểm activation và KV trước bằng các nguồn ghi và bên đọc giả qua giao diện
   thật. Ghép các đường sự kiện thống kê khi khối phát đã sẵn sàng.
3. Chạy lượt vận chuyển đủ chuỗi yêu cầu với các bên dùng dữ liệu chưa có RTL
   được mô phỏng trong testbench. Dùng ảnh v2.0 của 5A và bản sao thay đổi một
   điều kiện mỗi lần cho ca bảng sai. Với ca bảng cắt trang, đặt riêng 4 KiB
   bảng ở địa chỉ thử và giữ các địa chỉ dữ liệu model trong bảng. Đối chiếu
   giao dịch và dữ liệu đích với ảnh hoặc mẫu tham chiếu theo tọa độ, độc lập
   với con trỏ và địa chỉ của RTL.

Mô hình DDR của 5A đang cố định 512 bit, 31 bit địa chỉ và giới hạn đọc/ghi
8/2. Dùng lại ở cấu hình đó. Bổ sung phần lái kiểm thử để chạy các ca giao dịch
chọn lọc ở 128 và 256 bit theo miền hỗ trợ của cổng. Kiểm thêm giới hạn yêu cầu
chờ bằng 1 và một giá trị không phải lũy thừa hai để bắt lỗi bộ đếm và quay
vòng con trỏ. Lượt vận chuyển đầy đủ dùng cấu hình mặc định. Điều kiện độ trễ
DDR và số liệu hiệu năng của cả lượt được đối chiếu khi đo ở 6D.

### Ca kiểm tra 5C

| Mã | Đối tượng và kích thích | Kết quả mong đợi |
|---|---|---|
| `5C-01` | Ở 128/256/512 bit, đọc yêu cầu đủ 4 KiB, bảng mô tả cắt trang ở vị trí chỉ căn từ cổng và các luồng cùng đủ điều kiện. Chặn nhận địa chỉ và trì hoãn dữ liệu đọc để làm đầy hạn mức yêu cầu hoặc chỗ đích. Tạo cạnh nhận yêu cầu mới trùng cạnh trả nhịp cuối của yêu cầu trước. | Đủ địa chỉ, `len+1`, thứ tự byte và `last`. Với bảng cắt giữa từ nội bộ, ghép qua hai đoạn, chỉ giữ chỗ cho từ chung một lần và xả đủ 1.024 từ 32 bit. Chọn theo ưu tiên và giữ nguyên yêu cầu đã chọn khi chờ. Chỗ đích và một mục trong hạn mức đã bị chiếm từ cạnh chọn, kể cả khi chưa bắt tay. Chỗ vừa trả chỉ dùng từ cạnh sau. Dữ liệu về đúng đích kể cả khi đầu hàng đợi đổi. |
| `5C-02` | Từ cổng lõi, thử lệnh hợp lệ và sai theo các biên `T`, `L_prev`, `cache_len`, `model_valid`, căn lề và cuối vùng. Thử trường địa chỉ không dùng, lệnh tới lúc bận và các lỗi lệnh xảy ra cùng cạnh. Trong `EMB`, chặn phía DMA khi có ID chờ, nhả để thay ID cũ cùng cạnh, thử ID 49.151 và 49.152. | Chỉ lệnh hợp lệ khởi động DMA. Lệnh sai báo mã 1 hoặc 2 đúng thứ tự ưu tiên và giữ trạng thái đã lưu. Lõi nhận đúng số ID theo thứ tự, không mất ID khi chuyển đồng thời, và ID ngoài từ vựng báo mã 4 mà không tạo yêu cầu đọc bản ghi tương ứng. |
| `5C-03` | Nạp bảng 244 mục từ ảnh v2.0, gồm bản bảng hợp lệ cắt trang. Thử riêng lỗi magic, phiên bản, kích thước, số mục, tham số model, đệm, loại/layer, mục lặp/thiếu, chiều dài, căn lề, cộng địa chỉ tràn, thứ tự và chồng lấp. Thử riêng mục cuối có địa chỉ lệch một byte, địa chỉ căn trang nhưng cộng độ dài vượt biên và khoảng hợp lệ kết thúc đúng biên địa chỉ. | Chỉ chấp nhận sau từ 1.023 và đủ 244 mục. Tra lại đúng địa chỉ byte theo chỉ số `u` sau một cạnh, kể cả khi hệ số và W cùng tra. Bảng sai báo mã 3 và không phát yêu cầu dựa trên địa chỉ chưa được xác nhận. Khi nạp lại thất bại, model cũ mất hiệu lực. Kiểm DMA dùng tham số đã xác nhận để tính cận các vòng lặp khi nạp mới và dùng lại. |
| `5C-04` | Đọc đủ ba đoạn hệ số toàn cục, rồi nạp bản ghi embedding ở ID 6 cắt trang và các ID có mẫu phân biệt. Chặn bên đọc để giữ kín hai ngăn, sau đó đọc và trả lần lượt. | Đọc lại đúng dữ liệu của sáu bảng toàn cục, giữ nguyên chỉ số gốc khi bỏ đệm và chỉ xác nhận model sau khi xả từ 3.071. Bản ghi dùng ngăn `t mod 2`, giữ chỗ một lần cho cả hai đoạn, đủ ở từ 9 và trả sau byte mã 575. So đúng 576 mã và từ hệ số của mỗi ID. |
| `5C-05` | Cấp chuỗi lấy W theo các trường hợp tách và chung. Thử `T=3` và `T=4` quanh ngưỡng đổi chế độ, `T=10` để đọc lại tile. Cho DDR và bên đọc chặn xen kẽ, làm đầy bộ đệm, quay vòng con trỏ, chạy qua gate/up, thứ tự layer cuối và chuyển chung → tách trước Q của layer cuối. | So địa chỉ DDR, dữ liệu và cạnh hiệu lực `W_LAT` tại cổng đọc. Chế độ tách chỉ lấy khi đủ ba làn, có lệch đọc theo nhóm, trả khe sau làn 2. Chế độ chung đọc lại đúng tile mà không đọc lại DDR, chỉ trả sau `last_use`. Không ghi đè khi đầy, không đổi chế độ khi còn tile cũ và không đếm lại từ đã dành. |
| `5C-06` | Nạp hệ số layer và SiLU từ ảnh, đọc lại qua các bank, trì hoãn `half_free`, cho chuyển nửa và nạp lại layer 0. Với hệ số LM head, giữ đủ ba ngăn, đọc vòng 5 qua biên yêu cầu rồi cho quay vòng. | Hệ số vào đúng bank/nửa, SiLU tách đúng hai mã S12 mỗi từ. Chỉ đọc nửa `READY` đúng layer sau lần ghi thật cuối. Chỉ dùng lại nửa sau khi trả, và giữ layer 0 khi lệnh sau dùng lại model hợp lệ. Ngăn LM head chỉ hiện diện sau khi xả đủ, không bị ghi đè trước `lm_free`; dữ liệu qua biên vòng đúng thứ tự. |
| `5C-07` | Ghi các ngăn logits bằng 192 byte phân biệt mỗi vòng. Thử cắt trang tại vòng 21 với gốc căn 4 KiB và tại vị trí giữa từ nội bộ khi cổng hẹp. Chặn riêng kênh địa chỉ, dữ liệu và phản hồi để thử cả địa chỉ đi trước lẫn dữ liệu đi trước. Chạy cả lệnh tắt ghi. | Đúng địa chỉ, độ dài, vị trí byte và `last` cho từng đoạn. Khi chờ, địa chỉ và dữ liệu đã phát giữ ổn định. Trả ngăn sau byte thứ 192, còn địa chỉ yêu cầu được giữ tới phản hồi. Vùng ngoài đích ghi giữ nguyên và lệnh tắt ghi không tạo giao dịch ghi. |
| `5C-08` | Qua cổng thật của activation, ghi và đọc các vùng bằng tọa độ phân biệt ở biên bank, ô, kênh, khối 9 token và cuối vùng. Thử Linear chung/tách, đọc Q theo head, residual/product qua B, token cuối và mặt nạ tile lẻ. Cho đọc B trùng yêu cầu ghi, rồi nhả chặn. | Đúng thứ tự làn, giá trị S8/S12/S16 và mở rộng dấu, địa chỉ, byte được bật và cạnh hiệu lực `A_LAT`/`B_LAT`. Đọc B chiếm cổng tại cạnh xung đột và lần ghi chỉ xảy ra khi bắt tay. Các byte ngoài mặt nạ giữ nguyên. Kiểm Q/context và product lần lượt theo quyền sử dụng vùng chung. |
| `5C-09` | Dùng `collect` cấp mã K đã quay và V, một chiều mỗi lần. Thử chung và tách, tile lẻ, layer 0/29, ba head, vị trí cuối 511 và tile K qua biên 63/64. Gây đầy hai nửa, làm một bank chặn mục nhiều bank, và hủy khi còn dữ liệu đang gom hoặc đang ghi. Khởi tạo tiền tố bằng các giá trị nhận diện trước khi ghi phần mới. | So mỗi lần ghi và đọc lại qua RAM thật theo `(layer, head, vị trí, chiều)`, gồm độ trễ đọc `KV_LAT`. K chỉ bật byte của token mới, V ghi đủ từ. Mỗi tọa độ hợp lệ được ghi đúng một lần và tiền tố giữ nguyên. Các bank của một mục chỉ nhận đồng thời. `kv_done` đúng cạnh ghi vật lý cuối sau khi đủ K và V. Khi hủy, lần ghi muộn bị chặn và tiền tố đã hợp lệ được giữ. |
| `5C-10` | Tiêm phản hồi `01`, `10` hoặc `11` khi đọc bảng, nạp toàn cục hoặc đã chạy, và khi trả phản hồi ghi. Thử lỗi trong lúc còn yêu cầu đã chọn chưa bắt tay, có đoạn ghi chưa gửi hết, hoặc có bắt tay khác cùng cạnh. Thử lỗi đồng thời, `err_clr` khi đang thu hồi và reset đồng bộ khi còn giao dịch dở. | Chốt lỗi đầu và địa chỉ đầu yêu cầu, áp dụng ưu tiên nếu cùng cạnh. Dừng chọn mới ngay nhưng giữ giao dịch đã cam kết, bỏ dữ liệu đọc trong `DRAIN`, gửi nốt đoạn ghi đã chọn và chờ đủ phản hồi. Lõi vẫn bận trong `DRAIN`, chỉ báo lỗi ra cổng khi đã hết giao dịch và lần ghi nội bộ. Lệnh sau dùng lại model và tiền tố nếu còn hiệu lực, hoặc phải nạp lại đúng điều kiện. |
| `5C-11` | Đối chiếu đếm với vết theo cạnh, gồm lệnh mới hợp lệ hoặc sai, nhịp lỗi, `DRAIN`, đổi pha tại bắt tay `mm`, `attn_end`/`layer_end` và hủy trùng cạnh đổi pha. Thử cận bão hòa bằng trạng thái kiểm mô phỏng sát cận. Thử đọc khi rỗi, khi bận, cùng cạnh nhận lệnh, chỉ số trống và kết quả đang chờ khi có reset. | Đúng cửa sổ đo, lượng gia tăng, phân pha/layer, bit hợp lệ của ô BRAM và cờ bão hòa. Cổng `perf_*` trả sau đúng một chu kỳ cho yêu cầu hợp lệ, trả 0 cho ô chưa có dữ liệu và giữ kết quả đã chốt nếu nhận lệnh mới ở cạnh trả. Số đếm không điều khiển luồng dữ liệu. |
| `5C-12` | Trên cấu hình mặc định, chạy đường lệnh → DMA → các bộ đệm bằng ảnh v2.0. Dùng testbench mô phỏng các bên tiêu thụ và khối tính chưa ghép. Chạy một lượt nạp mới rồi một lượt decode dùng lại, cả hai với `T=1`. Bật ghi logits ở một trong hai lượt và trì hoãn phản hồi cuối để kiểm `dma_done`. Thử `arg_done` đến trước và sau `dma_done`, chặn nhận token ra rồi nhả. | So toàn bộ giao dịch theo luồng, dữ liệu đưa tới các cổng thật và vùng ghi DDR. Lượt decode dùng lại model, đã giữ layer 0 đọc 136.028.800 byte. Lượt nạp mới đọc thêm 61.440 byte. Lượt bật ghi ghi 49.152 byte. Chỉ trả token khi cả hai điều kiện hoàn tất, giữ `cache_len` tới cạnh nhận token ra và phát đúng một xung `st_done`. Kết quả xác nhận đường vận chuyển và điều khiển cấp lệnh với các bên dùng dữ liệu được mô phỏng. |
| `5C-13` | Tổng hợp riêng các bộ nhớ mới theo D09, ở cấu hình dùng trong lõi. Đối chiếu với cấu trúc RAM 5B và bảng tài nguyên phần 3.6.1. | Đúng loại và số lượng cho các bộ nhớ thuộc 5C, gồm 45 BRAM36 cho W, 90 URAM cho activation và 192 URAM cho KV. Cổng ghi theo byte, khả năng đọc đồng thời theo bank và ghép chiều sâu được xác nhận trong netlist. Ghi báo cáo theo đúng linh kiện dùng. |

### Ma trận DR–testcase của 5C

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5C |
|---|---|---|
| [DR-01-10](../design/compute_core/01-tong-quan.md#132-tham-số-model), [DR-08-27](../design/compute_core/08-bo-dieu-phoi.md#841-mô-tả-công-việc) | `5C-03`, `5C-05`, `5C-07` | Cận DMA theo tham số đã xác nhận và địa chỉ từng yêu cầu. |
| [DR-00-27 đến DR-00-36](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ), [DR-03-51 đến DR-03-54](../design/compute_core/03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr), [DR-05-01 đến DR-05-13](../design/compute_core/05-dma.md#51-cấu-trúc), [DR-05-26 đến DR-05-28](../design/compute_core/05-dma.md#56-bộ-đệm-chuyển-độ-rộng) | `5C-01`, `5C-04`, `5C-07`, `5C-10`, `5C-12` | Giao dịch cổng ngoài, ưu tiên, giữ chỗ và định tuyến, đổi độ rộng và cắt biên trang. |
| [DR-00-11 đến DR-00-25](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh), [DR-08-05 đến DR-08-24](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng), [DR-05-30](../design/compute_core/05-dma.md#57-bảng-mô-tả-và-khối-hệ-số-toàn-cục), [DR-09-21 và DR-09-22](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | `5C-02`, `5C-03`, `5C-04`, `5C-05`, `5C-10`, `5C-12` | Điều kiện nhận lệnh, token, đọc và kiểm bảng, lưu/tra địa chỉ và xác nhận nạp toàn cục. |
| [DR-03-24 đến DR-03-26](../design/compute_core/03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước), [DR-04-35 và DR-04-39 đến DR-04-42](../design/compute_core/04-matmul-os-g.md#481-linear), [DR-05-14 đến DR-05-21](../design/compute_core/05-dma.md#54-luồng-w-và-bộ-đệm-nạp-trước), [DR-09-26 và DR-09-29](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | `5C-05`, `5C-11`, `5C-12`, `5C-13` | Thứ tự đọc DDR, chế độ, căn thời điểm đọc từng làn và trả chỗ của đệm W. Trường hợp đầy kiểm chức năng và sự kiện `w_full`. Mục tiêu số chu kỳ bị chặn theo lịch decode thuộc 6D. |
| [DR-03-11, DR-03-12](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số), [DR-03-46 đến DR-03-49](../design/compute_core/03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số), [DR-05-22 đến DR-05-25 và DR-05-29](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0), [DR-06-88 và DR-06-89](../design/compute_core/06-hau-xu-ly.md#6133-bảng-silu) | `5C-04`, `5C-06`, `5C-10`, `5C-12`, `5C-13` | Đường nạp và đọc lại hệ số, SiLU và bảng toàn cục, quyền dùng nửa/ngăn và giữ layer 0. Việc chọn hệ số theo phép và chép sang bảng của khối tính được kiểm khi ghép đường tính. |
| [DR-06-91](../design/compute_core/06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi), [DR-06-99 đến DR-06-101](../design/compute_core/06-hau-xu-ly.md#6152-ghi-logits), [DR-05-31 đến DR-05-34](../design/compute_core/05-dma.md#58-ghi-logits), [DR-09-18 đến DR-09-20](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | `5C-04`, `5C-07`, `5C-10`, `5C-12` | Vận chuyển bản ghi embedding, phát ghi logits và vòng đời ngăn khi làm việc cùng các đầu kích thích. |
| [DR-03-27 đến DR-03-45](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation), [DR-09-23, DR-09-24 và phần độ trễ đọc của DR-09-27](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng), [DR-09-65 đến DR-09-69](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại), [DR-10-02](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt) | `5C-08`, `5C-09`, `5C-13` | Ánh xạ activation và KV, hiệu lực cổng, ghi theo byte, phần tiền tố và hoàn thành ghi KV. Các rào chờ giữa phép tính được kiểm khi ghép bên dùng thật. |
| [DR-05-35 đến DR-05-42](../design/compute_core/05-dma.md#59-lỗi-phản-hồi), [DR-08-33 đến DR-08-48](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả), [DR-09-14, DR-09-16 và DR-09-17](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | `5C-02`, `5C-03`, `5C-09`, `5C-10`, `5C-12` | Hủy, thu hồi, ưu tiên báo lỗi và hoàn tất lệnh với RTL DMA thật; xung từ các khối tính chưa ghép được testbench cấp. |
| [DR-09-76 đến DR-09-78](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo), [DR-10-04 đến DR-10-33](../design/compute_core/10-quan-sat.md#103-đếm-chu-kỳ-và-lưu-lượng) | `5C-11`, `5C-12`, `5C-13` | Cửa sổ, phân pha, đếm byte và đọc thống kê, gồm sự kiện thật ở DMA/cổng lõi. Khả năng chọn nguyên nhân đúng tại mảng được kiểm khi ghép mảng. |
| [DR-03-64](../design/compute_core/03-du-lieu-bo-nho.md#361-bộ-nhớ), [D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga) | `5C-13` | Ánh xạ các bộ nhớ bàn giao ở 5C. Tổng tài nguyên và thời gian của cả lõi được kiểm ở Chặng 6. |

## 5D. Mảng OS-G và đường Linear đến đích ghi

[Kết quả và tệp bàn giao](../verification/compute_core_evidence.md#5d-mảng-os-g-và-đường-linear-đến-đích-ghi).

### Điều kiện bàn giao 5D

| Đầu ra RTL | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| Mảng OS-G, bộ cấp và FIFO xả | Lắp 576 PE 5B thành mảng 9 × 64 với ba nhóm hàng. Nhận mô tả `mm`, cấp và căn hai toán hạng từ W, activation, KV hoặc `exp` theo phép. Hiện thực bộ đếm tile/vòng và các bước `acc`, `first`, `cap`, chu kỳ trống, kết thúc và đổi cấu hình. Nắn lệch các nhóm rồi xả đúng thứ tự, nhãn và mặt nạ qua FIFO xả 5B. | `5D-01` đến `5D-04`, `5D-08` đến `5D-10` |
| Đọc hệ số và chín làn xử lý chung | Chép hệ số đầu layer, chọn hệ số theo nhãn và vị trí, nối bộ đệm layer và LM head của 5C. Hiện thực nhân–dịch và bão hòa S8/S12/S16, gồm chuẩn hóa PV hai lần làm tròn với $(R,k)$ cấp vào. Trả `half_free` và `lm_free` tại cạnh chốt dữ liệu đọc cuối tương ứng. | `5D-04` đến `5D-08`, `5D-10` |
| Tầng lấy mục, FIFO ra và giao diện ghi đích | Giữ trước chỗ trong FIFO ra và lượt nhận của đường theo phép. Nối đường V tới `collect` của bộ gom KV và đường PV tới `write` vùng context. Kiểm các giao diện của nhánh khác với nguồn/đích theo hợp đồng trong testbench. Khi đích chặn, dừng lấy mục mới đúng lúc và cho các mục đã vào pipeline đi hết. | `5D-04`, `5D-06` đến `5D-08`, `5D-10` |
| Đường Linear hoàn chỉnh và thống kê | Ghép DMA và bộ nhớ thật 5C với mảng và hậu xử lý. So phép chiếu V từ W và hệ số trong DDR v2.0, qua tổng S30 và mã S8, tới byte V đọc lại từ RAM KV. Nối `array_event` và bắt tay `drn` thật tới bộ đếm 5C. | `5D-07` đến `5D-09` |

**Điểm bàn giao sang 5E–5F.** Phần ghép dùng giao diện nội bộ của đường vận
chuyển 5C. Testbench phát mô tả `mm`/`copy` và nạp mã A12 đầu vào qua giao diện
bộ nhớ. Các khối RoPE, xử lý điểm QK, tạo E và chia của
softmax, residual, RMSNorm, FFN, embedding và argmax thuộc 5E. Ở 5D, testbench
cấp hoặc nhận dữ liệu ở biên các khối đó theo nhịp và quy tắc giữ chỗ của đặc
tả. Với V, đường ghi dừng tại byte V đọc lại từ RAM KV. `kv_done` xác nhận đủ
cả K và V của layer. Máy phát lịch decoder được ghép ở 5F.

FIFO xả giữ **một ngăn 64 cột** khi mảng dành bước có `cap` và trả ngăn khi
tầng lấy mục nhận cột 63. FIFO ra của hậu xử lý giữ **chỗ theo từng mục** ngay
khi lấy mục xả. Chỗ đó tính cả mục còn trong pipeline và mục đang ghi dở ở
đích. Với các nhánh tiêu thụ trực tiếp như QK và LM head, chỗ được trả khi
nhánh báo đã xử lý mục. Các phép kiểm kích hoạt riêng cả hai nơi hết chỗ để
quan sát hai thời điểm dừng và chạy lại.

### Trình tự ghép và dữ liệu kiểm

1. Ghép bộ cấp, mảng và FIFO xả. Dùng toán hạng có mã phân biệt theo token,
   nhóm, kênh và khối key để kiểm thứ tự dữ liệu, dấu và thời điểm. Sau đó thay
   các nguồn W, activation và KV bằng RTL bộ nhớ của 5C.
2. Ghép FIFO xả với tầng lấy mục, bộ đọc hệ số, làn nhân–dịch và FIFO ra. Thử
   chặn ở từng biên, gồm trường hợp vừa có mục tới đích vừa trả chỗ của mục
   khác. Ghi độ trễ `A_LAT`, `W_LAT`, `KV_LAT`, `H`, `A_TREE_LAT`, `D`,
   `COEF_RD_LAT`, `COEF_LAT`, `PP_LANE_LAT` và độ sâu FIFO của cấu hình đã kiểm.
3. Kiểm đường thật từ cổng DDR qua DMA tới RAM KV bằng ảnh v2.0. Bắt đầu từ
   layer 0, phát Q và K trước V theo thứ tự của bộ sinh W. Các mục Q và K đi
   tới biên nhận RoPE do testbench mô phỏng. V dùng bộ gom và RAM thật. Kiểm
   số nguyên theo tọa độ bằng [golden từng khối](../../tb/golden/blocks.py) và
   tổng tích trên số nguyên đủ rộng. Căn tọa độ với thứ tự vật lý của W và hệ
   số, gồm hoán vị hàng Q/K. Lấy mẫu thụ động tại `drn`, `sat`, `result` và
   đích ghi theo [mục 6.8](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát).

Dùng cấu hình mặc định cho ca ghép DDR. Các ca điều khiển chọn thêm cấu hình
hợp lệ để kiểm căn đường, giữ chỗ và thời điểm dùng lại. Đối chiếu độ trễ tại
biên đã ghép với đặc tả. Cận `D_PP(QK)` và `D_PP(LM head)` cần kiểm lại với
khối nhận thật ở 5E. Tổng hợp ngoài ngữ cảnh theo D09 xác nhận ánh xạ và ghi
timing để chẩn đoán. Thời gian của cả lượt được đo ở 6D theo D07.

### Ca kiểm tra 5D

| Mã | Đối tượng và kích thích | Kết quả mong đợi |
|---|---|---|
| `5D-01` | Chạy Linear tách và chung trên mảng thật. Thử $C=1,3,4,9,10$, khối token cuối có hàng thừa, down với $K=1.536$ và một mô tả LM head có `span=256`. Dùng toán hạng có dấu phân biệt giữa các nhóm, token và kênh, gồm cực trị và tổng triệt tiêu. | Mỗi làn hợp lệ xả S30 khớp từng bit với tổng tích độc lập. Tách dùng đúng W của từng nhóm, chung dùng đúng W của tile cho mọi khối token, LM head dùng token cuối. Khối lẻ có mặt nạ đúng, hàng tắt giữ clock enable theo đặc tả và nhãn vòng cuối LM head mang `index=255`. |
| `5D-02` | Thử nguồn W, activation và ngăn xả chặn riêng. Xen chu kỳ trống giữa các bước, thử phép kế tiếp giữ cấu hình, đổi riêng `row_en` hoặc đổi chế độ. Chặn `drn_ready` ở cột 63 khi FIFO giữ hết ngăn. Dùng độ sâu xả 64 và 128, và một cấu hình `A_TREE_LAT` lớn hơn 1. | Cùng dành hoặc cùng chờ cả hai toán hạng, các bước đã phát vẫn tiến. `cap` chỉ được dành khi đủ khoảng cách và có ngăn. Mỗi chuỗi 64 cột ghi vào FIFO ở các cạnh liên tiếp, giữ đúng nhãn cũ và mặt nạ kể cả khi bắt đầu tile mới. Đầu ra FIFO giữ nguyên mục khi bị chặn. Dùng lại ngăn từ cạnh sau bắt tay cột 63. Đổi cấu hình từ lúc mảng rỗi, kể cả khi mục của phép trước còn trong FIFO. So các cạnh phát, nạp P và ghi FIFO với $H$, $D$ và độ lệch nhóm. |
| `5D-03` | Chạy QK với Q từ activation và K từ RAM KV. Thử $L=1,63,64,65,512$, đi qua biên khối key và dùng mẫu K khác nhau giữa ba KV head. Điền giá trị phân biệt ở cả cột key ngoài phạm vi. | Đọc đúng thứ tự chiều vật lý và đúng nhóm head. Cột ngoài $L$ được đưa 0 vào mảng. So đủ tổng S30 và chỉ số khối key của từng cột. Mỗi khối có 64 bước tích và nhãn token chính xác. Ca kiểm kết thúc tại tổng xả hoặc mã điểm S8 ở `sat`. |
| `5D-04` | Chạy PV với V thật từ KV, `exp` và $(R,k)$ từ testbench. Thử hàng ngắn $L=1$ và $L=63$, qua biên $64/65$ và $L=512$, có $E>127$ và V âm. Cho `exp` hoặc hệ số chuẩn hóa tới muộn, rồi thử đổi sang hệ số token sau khi mục cuối đã được lấy. | Chỉ lấy E cùng bước đọc V. E được mở rộng số 0 và tổng S30 khớp $∑ EV$. Với hàng ngắn, bước kết thúc cách bước đầu ít nhất 64 cạnh. Đường xả chờ đúng $(ℓ,t)$, giữ cặp đã chốt cho mục đang chạy và so $U$ sau lần RNE đầu, mã context S12 sau lần RNE thứ hai, cùng dữ liệu ghi/đọc lại vùng context. |
| `5D-05` | Cấp `copy` và `mm` lệch cạnh, cho mảng xả trước khi chép xong. Dùng hệ số có mẫu riêng ở từng layer/bank, thử Linear chung/tách, QK, PV, up và LM head qua biên ngăn. Thử đổi bên đọc khi dữ liệu cũ còn trên đường. | Chép đúng 25 từ hệ số và phát 288 từ bảng mũ theo thứ tự. Chỉ lấy mục decoder khi layer của nửa và `scale` khớp nhãn. QK lấy hệ số từ thanh ghi. Các phép còn lại đọc đúng 1/3/9 hệ số theo phép, thêm 1/3 hệ số tích của up và không xung đột bank. Dữ liệu trả đúng bên đã phát lệnh. Xác nhận `half_free` sau lần đọc cuối của down và `lm_free` sau lần đọc cuối của ngăn tại cạnh chốt hệ số, trước khi `sat` xuất kết quả. |
| `5D-06` | Cấp mục xả liên tiếp với tổng dương/âm, điểm đúng nửa và cận bão hòa. Trộn phép thường và PV ở biên làn. Thử số dịch ngoài miền để kiểm chặn trước khi tạo số dịch lệch. Giữ đích chậm tới khi FIFO ra hết chỗ. Mô phỏng các nhánh theo phép có độ trễ khác nhau, gồm cạnh một mục vào FIFO đồng thời với mục khác trả chỗ mà không vào FIFO. | Chín làn dùng cùng `PP_LANE_LAT`, khớp mã S8/S12/S16 với hệ số hợp lệ, giữ dấu, nhãn, cột và mặt nạ. Chỉ lấy mục sau khi giữ đủ chỗ, xét cả dữ liệu còn trong pipeline và mục ghi dở. Khi đổi sang đường ngắn hơn, chờ hết mục trên đường cũ theo đặc tả. Kiểm cập nhật đồng thời, ổn định khi chặn và trả chỗ đúng cạnh. Với PV và đích luôn nhận, độ sâu mặc định thỏa `D_PP(PV)+2 ≤ 32`. |
| `5D-07` | Nạp ảnh v2.0 qua DDR, ghi A12 vào activation, thực hiện chuỗi Q/K/V của layer 0 với $T=1$ và $T=10$. Đích Q/K được testbench tiếp nhận ở biên RoPE. Dùng DMA, bộ đệm hệ số và W, mảng, hậu xử lý, bộ gom và RAM KV thật cho V. Chèn chặn cổng DDR và tại đường lấy mục. | So tổng S30 và mã tại `sat`. Với V, so thêm `collect`, giao dịch ghi RAM và V đọc lại theo layer, head, vị trí và chiều. Mã V khớp golden v2.0 ở chế độ tách và chung, kể cả khối token lẻ. W của tile đọc lại cho khối token kế chỉ đi qua DDR một lần. Mặt nạ ngăn các làn thừa ghi đích. |
| `5D-08` | Reset hoặc hủy ở các điểm đã dành bước nhưng chưa nhận toán hạng, đang xả và đang giữ mục ở FIFO ra. Tiêm lỗi đọc DDR trong một ca ghép khi mảng hoặc hậu xử lý còn mục. Sau đó chạy công việc có mẫu nhận diện khác. | Xóa hiệu lực của toán hạng, xả, hệ số được chép và giữ chỗ, không còn ghi muộn tại đích của lượt hủy. DMA thu hồi theo hành vi 5C và giữ tiền tố hợp lệ. Công việc sau chạy lại đúng số học. |
| `5D-09` | Nối sự kiện mảng thật vào bộ đếm 5C. Gây thiếu W/E, thiếu ngăn xả, chờ khoảng cách `cap`, chờ đổi cấu hình, dành bước tích và kết thúc. Gây nhiều điều kiện chờ trùng cạnh và chặn kênh `drn`. | `array_event` chọn đúng một nguyên nhân theo ưu tiên ở mục 10.3.2. Sự kiện `issue` và `finish` tính ở cạnh dành bước. `drn_block` khớp vết bắt tay và các sự kiện bị hủy không được đếm. |
| `5D-10` | Tổng hợp ngoài ngữ cảnh mảng và hậu xử lý chung ở cấu hình mặc định theo D09. Kiểm ánh xạ FIFO xả và FIFO ra. Chạy lại các ca 5B/5C có giao diện hoặc nguồn bị ảnh hưởng sau khi ghép. | Mảng có 576 DSP48E2, mỗi PE giữ nhân và cộng dồn trong cùng DSP. FIFO xả mặc định dùng bốn bank BRAM36, FIFO ra dùng LUTRAM theo mục 3.6.1. Báo cáo cách ánh xạ hai bộ nhân trên mỗi làn, đối chiếu ước tính 18 DSP của chín làn và ghi timing sau tổng hợp. Các ca hồi quy liên quan đạt. |

### Ma trận DR–testcase của 5D

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5D |
|---|---|---|
| [DR-02-20 đến DR-02-24](../design/compute_core/02-so-hoc.md#24-cộng-dồn), [DR-04-05 đến DR-04-08](../design/compute_core/04-matmul-os-g.md#42-cấu-trúc-mảng), [DR-04-32 đến DR-04-42](../design/compute_core/04-matmul-os-g.md#48-ánh-xạ-phép), [DR-09-10 và DR-09-13](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | `5D-01` đến `5D-04`, `5D-07` | Cộng dồn, ánh xạ và vòng lặp bên trong một mô tả phép. Testbench cấp mô tả và thứ tự ở biên điều phối. |
| [DR-04-17 đến DR-04-25](../design/compute_core/04-matmul-os-g.md#44-truyền-dữ-liệu-và-cách-dừng), [DR-09-23 đến DR-09-31](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | `5D-01` đến `5D-04`, `5D-07`, `5D-08` | Nguồn toán hạng, dành bước, căn đường, chèn trống, đổi cấu hình và xóa hiệu lực. |
| [DR-04-26 đến DR-04-31](../design/compute_core/04-matmul-os-g.md#47-xả-kết-quả), [DR-09-32 đến DR-09-39](../design/compute_core/09-giao-dien-noi-bo.md#95-nhãn-và-fifo-xả) | `5D-02` đến `5D-04`, `5D-07`, `5D-08` | Xả liên tục, nắn lệch, truyền nhãn cũ cùng tổng cũ, giữ và trả ngăn FIFO khi ghép mảng. |
| [DR-06-01 đến DR-06-04 và DR-06-06 đến DR-06-10](../design/compute_core/06-hau-xu-ly.md#62-nhândịch-khi-xả), [DR-06-11 đến DR-06-17](../design/compute_core/06-hau-xu-ly.md#63-cấp-hệ-số), [DR-09-57 đến DR-09-64](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | `5D-03`, `5D-04`, `5D-05`, `5D-06`, `5D-07`, `5D-08`, `5D-10` | Chép và cấp hệ số, làm tròn, bão hòa, làm trễ nhãn và truyền mã qua chín làn. Phần tính ra $(R,k)$ và các khối dùng mã `sat` được kiểm ở 5E. |
| [DR-06-18 đến DR-06-25](../design/compute_core/06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ), [DR-09-40 đến DR-09-50](../design/compute_core/09-giao-dien-noi-bo.md#96-lấy-mục-và-điều-khiển-hậu-xử-lý), [DR-09-65 đến DR-09-69](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | `5D-04`, `5D-06` đến `5D-08` | Giữ chỗ, thứ tự đầu ra, cận độ trễ của đường ghép và ghi vật lý V/context. Cận và nhịp của các khối theo phép được kiểm lại ở 5E với RTL thật. |
| [DR-09-76 đến DR-09-78](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo), [DR-10-09, DR-10-13 và DR-10-18 đến DR-10-20](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | `5D-08`, `5D-09` | Nguồn sự kiện thật của mảng và FIFO xả, ưu tiên chọn nguyên nhân và thời điểm hủy. |
| [DR-03-21](../design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách), [DR-03-64 và DR-03-65](../design/compute_core/03-du-lieu-bo-nho.md#36-tổng-tài-nguyên), [DR-04-09](../design/compute_core/04-matmul-os-g.md#431-cấu-hình-dsp48e2), [D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga) | `5D-10` | Ánh xạ và báo cáo thời gian cấp khối, cùng hồi quy các đường 5B/5C đã ghép. |

## 5E. Khép các đường tính toán

[Kết quả và tệp bàn giao](../verification/compute_core_evidence.md#5e-khép-các-đường-tính-toán).

Phạm vi RTL và cạnh xác nhận nằm trong
[kế hoạch 5E](compute_core_rtl.md#phạm-vi-và-phụ-thuộc-5e).

### Điều kiện bàn giao 5E

| Đầu ra | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| 5E.1 · Embedding và RMSNorm | Bản ghi từ DMA tạo residual và tổng bình phương thật. RMSNorm ghi A12 đúng mã, token, kênh và loại hệ số. | `5E-01`, `5E-02` |
| 5E.2 · Q/K/V, RoPE và KV | Q và K được quay bằng bảng nạp thật. Mã Q, K và V đọc lại đúng tọa độ. Vết `q_done` và `kv_done` xác nhận đủ dữ liệu cho QK. | `5E-03` |
| 5E.3 · Attention | QK nối qua khối tạo E và bộ chia tới PV, giữ đúng hàng khi chạy chồng lấp. Context đọc lại khớp golden. | `5E-04`, `5E-05` |
| 5E.4 · Residual và FFN | Kiểm đường từ context qua O, residual, RMSNorm, gate/up và down. Đọc lại mã residual, tổng bình phương, mã SiLU và tích, kèm xác nhận theo đích thật. | `5E-06`, `5E-07` |
| 5E.5 · RMSNorm cuối, LM head và argmax | Đủ 256 vòng, logits khớp theo ID, chọn cùng token ở hai chế độ ghi và xác nhận đúng cạnh. Đọc lại đủ vùng logits khi bật ghi. | `5E-08` |
| Bảo vệ số học | Đúng quy tắc xử lý dữ liệu ngoài miền và giữ nguyên lịch. | `5E-11` |
| Đường ghép và bằng chứng cho 5F | Có vết bắt tay, thứ tự ghi, chặn, reset/hủy và chạy lại. Độ trễ và độ sâu thực tế đáp ứng đặc tả. Có báo cáo ánh xạ các khối mới và hồi quy các đường 5B–5D chịu ảnh hưởng. | `5E-09`, `5E-10` |

### Cách đối chiếu

- Dùng ảnh DDR v2.0 của 5A và [golden từng khối](../../tb/golden/blocks.py).
  Khi lấy mẫu từ [golden toàn model](../../tb/golden/model.py), dùng cùng bộ
  tham số, mã đầu vào, token, vị trí và tiền tố KV. So từng mã theo
  `config.formats`, kèm biến nội bộ cần phân biệt hai bước làm tròn hoặc sai
  địa chỉ. Ca số học nhân tạo dùng oracle số nguyên đủ rộng hoặc phân số
  độc lập theo [điều kiện kiểm chứng v2.0](../design/numerical_contract.md#141-đối-chiếu-số-nguyên).
- Quan sát `drn`, `sat`, đầu ra nhánh và lần ghi/đọc lại bằng phép lấy mẫu
  thụ động. So theo $(\ell,t,h,k)$, key, hoặc ID theo tensor. Với Q/K, đổi
  tọa độ golden sang thứ tự vật lý rồi mới so RAM. Với vùng ghi đè như
  product, lấy mẫu mã SiLU khi ghi và khi đọc cho up, rồi đọc lại tích
  trước down. Dùng dấu nhận diện ở ô bị che, tiền tố KV và biên vùng DDR
  để kiểm ghi nhầm. [§6.8](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát)
- Trong ca ghép, testbench phát mô tả qua bắt tay và dựa vào các xung thật
  để đi tiếp. Ghi riêng dữ liệu khởi tạo ở đầu nhánh và phạm vi của từng
  lượt. Ví dụ, ca nhiều token có thể chuẩn bị tiền tố KV trong RAM trước
  khi kiểm append. Việc tự phát đúng trình tự và khôi phục qua nhiều lệnh
  được kiểm ở 5F và Chặng 6.

### Ca kiểm tra 5E

| Mã | Đối tượng và kích thích | Kết quả mong đợi |
|---|---|---|
| `5E-01` | Ghi embedding từ DDR qua DMA thật. Thử ít nhất ba bản ghi có hệ số khác nhau để quay vòng hai ngăn, gồm ID 0, ID 49.151 và bản ghi cắt qua 4 KiB. Đưa ID chậm, chặn ghi activation và tạo trường hợp đổi sang token kế ngay sau byte 575. | Đủ 576 mã S8 trên mỗi token, mở rộng dấu đúng khi đọc lại residual. Tổng U40 khớp tổng bình phương mã S8 sau bão hòa và chỉ cộng một lần mỗi byte. Ngăn chỉ được dùng lại sau đọc byte 575. `emb_done` đúng một xung ở sự kiện cuối trong hai đích, kể cả khi hai đích cùng cạnh. |
| `5E-02` | Kiểm RMSNorm cả ba loại với hệ số thật. Chạy embedding → norm trước attention với $T=1$ và $T=10$, rồi kiểm phạm vi chỉ token $z$ ở norm cuối và norm trước FFN layer cuối. Thử vector 0, S16 cực trị, $s_\mu<0$, số mũ âm lẻ, cận chặn $w$ và điểm đúng nửa trong nội suy hoặc nhân gamma. | So $Q_t$, $\mu$, $(u_t,e_t)$ và A12 đọc lại theo từng token/kênh. Đọc đúng gamma và hệ số vô hướng của mỗi loại. Bước 2 chờ bước 1 ghi xong. Làn bị che giữ mã cũ, `norm_done` tại lần ghi A12 cuối và mảng chỉ đọc từ cạnh kế tiếp. |
| `5E-03` | Kiểm bảng tạo C/S với mọi $(p,j)$ của ROM v2.0. Ghép norm → Q/K/V ở chế độ tách và chung, gồm $T=10$, hoán vị Q/K, vị trí 0 và 511, và lượt ghi KV cắt biên khối key. Chặn riêng lần ghi chiều thứ hai. | So S30, `sat` trước RoPE, C/S, mã quay trước đổi thang và mã S8 sau đổi thang. Đọc lại Q, K và V từ RAM, gồm tiền tố và ô bị che. Kiểm khoảng cách cột lẻ ít nhất 18 cạnh và cùng tính chẵn lẻ xuyên qua biên tile và Q/K. `q_done` chờ lần ghi chiều thứ hai cuối. `kv_done` chờ cả K/V và lần ghi vật lý cuối. |
| `5E-04` | Nối Q/K/V thật với QK → softmax → PV. Kiểm $L=1,63,64,65,511,512$. Có ca nhiều hàng liên tiếp, chẳng hạn $L_{prev}=62$, $T=4$ ở layer thường, dùng 63, 64, 65, 66 key. Dùng các mẫu điểm toàn âm, đồng hạng hoặc một điểm trội, gồm hiệu $d=127,128,255$, V âm và E lớn hơn 127. | QK đầu chỉ đọc sau `q_done` và `kv_done`. So tổng QK S30, điểm S8, max của chín head và từng từ điểm đọc cho E. Key ngoài $L$ không cập nhật max, điểm hay tổng. So E U8, $S$ U17, từng $(R,k)$, tổng PV S30, $U$ sau RNE đầu và context S12 đọc lại từ RAM. `ctx_done` chỉ ở cột 63 của token cuối. |
| `5E-05` | Gây chặn E/V tới khi FIFO E đầy với $L>32$, trì hoãn trả quyền chuẩn hóa và chặn ghi context. Tạo trường hợp QK của token kế vào mảng trước khi PV cũ ghi xong. Ở ca bộ chia, cấp các mẫu số liền cạnh theo chín head, thử $S=255$, $130.560$ và hai phía của các mốc lũy thừa 2 trong miền hợp lệ. | PV tiêu thụ E trước khi tạo hết hàng với $L>32$. Lệnh đọc điểm dừng đúng mức giữ chỗ, pipeline đã phát vẫn tiến. So từng $(R,k)$ với phép chia RNE độc lập và kiểm độ trễ cố định. `den` gồm E cuối, `pv_ok` có hiệu lực sau kết quả thứ chín. Khối QK và PV giữ đúng $(\ell,t)$ khi chuyển hàng. Kiểm cạnh trả bộ đệm điểm và thanh ghi chuẩn hóa. Không mất/lặp mục hoặc treo khi nhả chặn. |
| `5E-06` | Ghép O và down qua đường residual thật. Thử O layer 0 với embedding mở rộng dấu, O ở layer sau với residual FFN, và down với residual sau attention. Thử hai chế độ, cả khối token lẻ, các nhánh gần triệt tiêu, đúng nửa dương/âm và bão hòa. Điều chỉnh chặn và độ trễ hợp lệ để quan sát hai thứ tự đến của xác nhận. | So O/down S30 và S16 tại `sat`, hai mã căn thang, residual S16 đọc lại và tổng U40 tính từ mã đã bão hòa. Kiểm `replace`, gộp ba phần bình phương của cùng token ở chế độ tách và chuyển tiếp khi đọc cùng ô. `res_write_done` và `sum_done` báo từ hai đích riêng. RMSNorm nhận việc sau khi cả hai đủ. `half_free` giữ đúng cạnh đọc hệ số của 5D. |
| `5E-07` | Dùng A12 của RMSNorm trước FFN và W/hệ số từ ảnh. Phát từng cặp gate/up qua hai chế độ, gồm hai cặp liên tiếp, cặp đầu/cuối, $T=10$ và lớp cuối chỉ $z$. Ép mục up đầu đã tới FIFO xả khi mã SiLU cuối còn chờ ghi. Thử các địa chỉ SiLU ứng với gate −2.048, 0 và 2.047 ở ca riêng. | So gate/up S30 và S12 tại `sat`, tra đúng nửa SiLU, so mã $\sigma$ trước và sau lần đọc của up, tích mở rộng và product S12 đọc lại. Ghép theo layer, chỉ số tile/vòng, token và kênh. Up chỉ lấy mục đầu khi cả hai số đếm giữ chỗ và mục ra đều bằng 0. Down chỉ đọc sau `product_done`. Làn thừa không đổi product. |
| `5E-08` | Chạy norm cuối → LM head cho $z$ với đầy đủ W v2.0 và hệ số theo [phạm vi 5E.5](compute_core_rtl.md#quyết-định-hiện-thực-5e). Chạy cùng đầu vào khi bật/tắt ghi. Chặn địa chỉ, dữ liệu và phản hồi DDR độc lập, làm hai ngăn đầy và chọn địa chỉ logits để có vòng cắt 4 KiB. Ca argmax có toàn điểm âm, hòa ở ứng viên tới sau có ID nhỏ hơn, và ứng viên cuối thay kết quả. | So đủ S30 và 49.152 logits S8 tại `sat` theo ID của ba làn, một ID khớp golden ở cả hai chế độ. Bật ghi cho đúng 49.152 byte đọc lại từ DDR, giữ byte canh biên, `log_full` và `log_free` đúng cạnh. Tắt ghi giữ nguyên vùng DDR và chạy qua mọi vòng dù đích ghi bị chặn. Kiểm `arg_done` và `best_id` tại các cạnh đã duyệt, kể cả khi phản hồi DDR còn chờ. |
| `5E-09` | Gây nghẽn FIFO ra và FIFO xả, đọc cổng B trùng lượt muốn ghi, đổi từ đường dài sang đường ngắn và thay cấu hình độ trễ hợp lệ. Reset hoặc hủy khi cặp RoPE mới ghi một chiều, FIFO E hoặc bộ chia còn dữ liệu, bảng tổng đang cập nhật, hay ngăn logits đang gửi. Tiêm lỗi ghi DDR ở nhánh logits rồi chạy lại với mã khác. | Dữ liệu, nhãn và mặt nạ ổn định khi chờ. Lượt nhận đã giữ đi hết đường cố định, mục mới chỉ được lấy khi đủ chỗ theo trạng thái trước cạnh. Kiểm đồng thời các sự kiện vào, rời pipeline và ghi đích. Khi hủy, xóa hiệu lực và xung cũ, giữ tiền tố KV hợp lệ. DMA hoàn tất đoạn đã chọn, giữ dữ liệu của đoạn tới lần chuyển cuối và thu hồi đúng phản hồi. Sau lỗi ghi, chạy lại tới hết LM head với ID khác. ID đầu ra và toàn vùng logits ghi lại phải khớp golden. |
| `5E-10` | Đo độ trễ, nhịp nhận và đỉnh số chỗ đã giữ với khối thật. Tổng hợp ngoài ngữ cảnh các khối mới theo D09 và chạy lại các ca 5B–5D chịu ảnh hưởng. | Đạt cận độ trễ và FIFO ở mục 9.6.2, kèm vết đo QK/PV và LM head lúc đích luôn sẵn sàng. Báo cáo DSP, BRAM, LUTRAM và timing theo linh kiện đã dùng. Các ca hồi quy đạt. |
| `5E-11` | Quét toàn miền U17 ở bộ chia. Thử bảng mũ toàn 0, embedding và epsilon bằng 0, số dịch dưới và trên cận tại các khối dùng hệ số. Chạy lại một đoạn với ảnh hỏng hệ số và cùng kích thích như ảnh đúng. | Thay tổng ngoài miền bằng 255 và dùng 10.995.116 khi μ bằng 0 trước khi tìm bit cao nhất. Chặn số dịch và chỉ số trước khi thu hẹp. Giữ lịch, lượng công việc, địa chỉ hợp lệ và yêu cầu DDR như lượt chuẩn, không phát sinh lỗi mới. Chỉ kiểm quy tắc bảo vệ và điều khiển trên dữ liệu hỏng. |

Với cấu hình 5D hiện tại, $P=8$ và `PP_OUT_DEPTH=32`, các cận ở mục 9.6.2
cho `QK_LAT` và `ARG_LAT` tối đa 23 cạnh để lấy mục liên tục khi đích đủ
chỗ. PV có $D_{PP}=8$ và cần 10 chỗ cho điều kiện này. Ghi giá trị thực tế
của `QK_LAT`, `ARG_LAT`, `SCORE_LAT`, `EG_LAT`, `DIV_LAT`, `EMB_LAT`,
`ROPE_LAT`, `P0_DELAY`, `B_LAT`, `RES_LAT`, `SQUARE_LAT`, `SUM_LAT`,
`SILU_LAT`, `MUL_LAT`, `FFN_LAT`, `N1_LAT`, `N2_LAT` và các độ sâu FIFO đã
kiểm. Đối chiếu khoảng dừng của toàn đường theo mục 7.1.3 khi có máy phát
ở 5F. [§9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) ·
[§7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode)

### Ma trận DR–testcase của 5E

| DR hoặc nhóm DR | Mã testcase | Phạm vi xác nhận ở 5E |
|---|---|---|
| [DR-02-28 đến DR-02-31](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | `5E-11` | Bảo vệ phép chia, RMSNorm và các phép dịch, kiểm lịch độc lập với giá trị nạp. |
| [DR-06-64 đến DR-06-78 và DR-06-90 đến DR-06-95](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương), [DR-09-73 đến DR-09-75](../design/compute_core/09-giao-dien-noi-bo.md#974-rmsnorm-silu-và-embedding) | `5E-01`, `5E-02`, `5E-06`, `5E-08` | Đổi mã embedding, cập nhật tổng, đọc hệ số và hai bước RMSNorm. |
| [DR-06-26 đến DR-06-42](../design/compute_core/06-hau-xu-ly.md#69-rope), [DR-06-21 đến DR-06-23](../design/compute_core/06-hau-xu-ly.md#65-ghi-đích), [DR-03-45](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | `5E-03`, `5E-09` | Số học, lịch ghép RoPE, ghi hai chiều và hoàn tất vật lý ở RAM KV. |
| [DR-06-43 đến DR-06-57](../design/compute_core/06-hau-xu-ly.md#610-softmax), [DR-09-70 đến DR-09-72](../design/compute_core/09-giao-dien-noi-bo.md#973-softmax-và-chuẩn-hóa), [DR-07-05 và DR-07-06](../design/compute_core/07-lich-thuc-thi.md#712-điểm-chờ-và-chạy-chồng-lấp) | `5E-04`, `5E-05`, `5E-09` | Ghép attention và kiểm dữ liệu sẵn sàng tại các điểm chờ. Testbench phát trình tự QK/PV. |
| [DR-06-58 đến DR-06-68](../design/compute_core/06-hau-xu-ly.md#611-cộng-residual), [DR-06-79 đến DR-06-89](../design/compute_core/06-hau-xu-ly.md#613-ffn), [DR-09-65 đến DR-09-69](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | `5E-06`, `5E-07`, `5E-09` | Residual, bình phương, tra SiLU và ghi đè đúng phần tử khi gate/up dùng chung vùng product. |
| [DR-06-96 đến DR-06-101](../design/compute_core/06-hau-xu-ly.md#615-argmax-và-logits), [DR-03-14](../design/compute_core/03-du-lieu-bo-nho.md#316-vùng-ghi-logits), [DR-05-31 đến DR-05-39](../design/compute_core/05-dma.md#58-ghi-logits), [DR-09-20](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | `5E-08`, `5E-09` | So token và logits, quyền dùng ngăn, ghi DDR và thu hồi phần ghi đã cam kết. |
| [DR-09-06](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian), [DR-09-14 và DR-09-15](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận), [DR-08-36 và DR-08-37](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | `5E-01` đến `5E-09` | Xác nhận tại cạnh ghi đích và vô hiệu khi hủy. Máy giữ cờ và phát việc tự động được kiểm ở 5F. |
| [DR-06-18 đến DR-06-25](../design/compute_core/06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ), [DR-09-40 đến DR-09-56](../design/compute_core/09-giao-dien-noi-bo.md#96-lấy-mục-và-điều-khiển-hậu-xử-lý), [DR-03-64](../design/compute_core/03-du-lieu-bo-nho.md#361-bộ-nhớ) | `5E-03` đến `5E-10` | Giữ chỗ trước, cạnh trả chỗ, độ trễ, nhịp nhận và ánh xạ phần cứng của khối đã ghép. |

## 5F. Ghép máy phát phép và chạy 30 layer

[Phạm vi hiện thực](compute_core_rtl.md#phạm-vi-và-phụ-thuộc-5f) ·
[Hai điểm đã duyệt](compute_core_rtl.md#phạm-vi-kiểm-đã-duyệt-cho-5f)

### Điều kiện bàn giao 5F

| Đầu ra | Điều kiện bàn giao | Ca kiểm |
|---|---|---|
| Máy phát phép và ca một layer (5F.1) | Máy tự phát đủ việc từ norm trước attention tới down. Mô tả, thứ tự, các điểm chờ và kết quả ghi đích layer 0 đúng cả hai chế độ Linear. | `5F-01` đến `5F-03` |
| Đỉnh lõi chạy 30 layer (5F.2) | Từ cổng lệnh, chạy đủ 30 layer, norm cuối và 256 vòng LM head. Có vết chuyển 0 → 1, 28 → 29, đúng đổi nửa hệ số và lịch đặc biệt của layer cuối. Kết quả toàn lượt khớp golden v2.0. | `5F-04`, `5F-05` |
| Hoàn tất, hủy và quan sát ở đỉnh | Token, `cache_len`, `st_done` và xung DMA đúng cạnh. Hủy tại biên lịch không để sót mô tả hay cờ. Bộ đếm khớp vết cạnh thật. | `5F-05` đến `5F-07` |
| Khoảng dừng và hồi quy | Có bằng chứng chu kỳ theo mục 7.1.3, sức chứa bộ đệm W và các ca 5B–5E chịu ảnh hưởng. | `5F-08`, `5F-09` |

### Dữ liệu và cách đối chiếu

- Dùng ảnh DDR đã đóng gói từ cùng bộ tham số v2.0 với golden. Kiểm tra địa
  chỉ theo bảng mô tả. Golden lấy biên từ [mô hình số học](../../tb/golden/model.py)
  và dùng phép tính từng khối khi cần thêm tổng bình phương, mã trung gian
  hoặc kết quả layer 0. Bộ kiểm lịch so vết mô tả với thứ tự suy từ mô tả
  model, $T$ và $L_{prev}$, độc lập với cờ và bộ đếm RTL.
- Ở layer thường, so các biên triển khai cho mọi token của lượt. Khi layer
  cuối chỉ xử lý $z$, vẫn so K/V mới ở mọi vị trí và A12 trước attention
  cho $U$. Với Q, attention và FFN, so biên theo $J$. Chỉ so score hợp lệ
  $l<L$. K và Q đối chiếu với thứ tự chiều vật lý sau hoán vị. So tổng
  bình phương từ residual đã bão hòa. Đối chiếu lần đọc từ RAM hoặc dữ liệu
  RAM quan sát trong mô phỏng, gồm các tọa độ giữ nguyên và mặt nạ ghi.
- Với ca chạy đủ lượt, bộ kiểm chỉ cấp lệnh/ID, mô hình DDR và bắt tay token
  ra qua cổng lõi. Thu vết nội bộ thụ động. Prefix của decode lấy từ lệnh
  trước đã hoàn tất thật, dùng cùng cache golden và cùng ID mới cố định.
  Ca cấp tiền tố hoặc W chuẩn bị sẵn ở biên nội bộ ghi riêng mức ghép.
- Bằng chứng bàn giao gồm vết bắt tay `emb`/`norm`/`copy`/`mm`, xung kết thúc
  và quyền cổng, đối chiếu mã theo tọa độ, vết truy cập DDR và số đếm tương
  ứng. Ghi cấu hình, phần ca đã chạy và liên kết hồ sơ theo mã trong
  [hồ sơ kiểm chứng](../verification/compute_core_evidence.md#cách-cập-nhật-theo-mốc).

### Ca kiểm tra 5F

| Mã | Kích thích và phạm vi | Kết quả mong đợi |
|---|---|---|
| `5F-01` | Kiểm riêng máy phát với đích giả. Cho `copy` nhận trước, sau và cùng cạnh `mm` đầu. Cho `q_done` và `kv_done` tới theo cả hai thứ tự, cùng cạnh, và trong khi còn chờ nhận mô tả cuối bộ ba. Cho xác nhận context, product và hai xác nhận của O/down tới trước lúc bước chờ dùng chúng. Chặn `norm`, `mm` và khi chuyển token/cặp. Hủy/reset khi còn mô tả chờ hoặc một cờ đã được đặt. | Các mô tả và mặt nạ đúng bảng. `valid` và nội dung ổn định tới bắt tay. Cạnh nhận lệnh chép hoặc mô tả đầu chỉ ghi nhận một lần. Chuyển bước dùng đúng nhóm cờ, gồm xung cùng cạnh. Kiểm assertion xung trùng, ngoài cửa sổ và mở lại nhóm chưa dùng, gồm ca cố ý vi phạm ở bộ kiểm. Mỗi lượt mới bắt đầu từ layer 0 với cờ sạch. |
| `5F-02` | Chạy layer 0 với ảnh v2.0, testbench cấp lệnh và ID, dùng `T=1,3,10`, `L_prev=0`. Chặn có kiểm soát một luồng DDR hoặc đường ghi đích. Dừng quan sát theo [phạm vi 5F.1](compute_core_rtl.md#5f1-máy-phát-phép-và-một-layer). | So embedding, A12, Q/K/V, score/context, residual và tổng sau O, mã SiLU/tích, residual và tổng sau down với golden. Đọc lại K/V và residual của layer 0. Layer phát 2 `norm`, 1 `copy` và tương ứng 23, 27, 73 `mm` cho ba giá trị T. `attn_end` và `layer_end` mỗi loại một lần tại cạnh đủ hai xác nhận. |
| `5F-03` | Ca ghép attention theo lịch thật có hàng dài hơn FIFO E, gồm `L_prev=62, T=4` với tiền tố chuẩn bị trong bộ kiểm. Chặn nguồn E/V hoặc context rồi nhả. Cho mảng có thể nhận mô tả kế trong lúc đường xả cũ đang ghi. | Vết QK/PV theo từng cặp, L lần lượt 63, 64, 65, 66, số khối QK lần lượt 1, 1, 2, 2. Mô tả PV sang mảng trước khi tạo hết E hoặc có $(R,k)$, và O đợi context cuối. Vết có lần QK kế được nhận khi PV trước chưa ghi xong. Đọc lại context và KV, xác nhận tiền tố giữ nguyên và tiến tiếp sau khi nhả chặn. |
| `5F-04` | Quan sát chuyển layer trên các lượt qua đỉnh lõi với `T=1,3,4`. Đọc vết nạp hệ số layer và W khi đi qua 0 → 1, 28 → 29, rồi sang LM head. Ép lệch thời gian dữ liệu tới giữa hai nửa. | Layer tăng đúng sau `layer_end`. `half_free` theo nhãn phép down, độc lập với quyết định chuyển layer. Mỗi `norm`/`copy` chỉ nhận lớp hệ số hợp lệ. Nửa 0 nạp lại layer 0 sau khi layer 28 trả, trong khi layer 29 dùng nửa 1. Với `T=3`, K/V layer cuối dùng mặt nạ tách ba hàng và Q đổi sang hàng 0 mỗi nhóm. Với `T=4`, luồng W đổi từ chung sang tách giữa V và Q. Cả hai chạy K → V → Q, cập nhật đủ K/V nhưng chỉ ghi residual/tổng của $z$. |
| `5F-05` | Chạy qua đỉnh lõi tới `st_done`, tái dùng các lượt của `5F-04`. Dùng ba ID đầu của ca prefill `T=4` cho lượt `T=3`, rồi nối ID thứ tư bằng decode `T=1`, `cmd_load_desc=0`, `L_prev=3`. Bật logits cho hai cách chạy để so ở cùng vị trí cuối. Với cùng đầu vào ngắn `T=1, L_prev=0`, chạy cả bật và tắt logits. Trì hoãn phản hồi ghi cuối và giữ `tok_out_ready=0` sau khi token lên. | Đủ 30 `copy`, 61 `norm`, và 691, 807, 1.793 `mm` cho `T=1,3,4`, tính cả LM head. Khớp mọi biên golden RTL tính, K/V theo 30 layer, 49.152 logit S8 và ID. Khi bật ghi, 49.152 byte đọc lại từ DDR đúng theo ID, vùng canh biên giữ nguyên. Tắt ghi tạo 0 byte ghi và trả cùng ID. W của mỗi tile được đọc một lần, kể cả W của LM head. `dma_done` chờ hết yêu cầu, nạp sẵn layer 0 và đủ phản hồi. Token giữ ổn định khi bị chặn. Một bắt tay token cập nhật `cache_len` đúng và có một `st_done` ở chu kỳ rỗi kế. Decode giữ đúng tiền tố và dùng lại hệ số layer 0 đã nạp. Cách chạy `3+1` cho cùng K/V, logits và ID ở vị trí cuối như prefill `T=4`. Đếm theo tập tọa độ kỳ vọng cho từng biên, gồm Q/K trước RoPE. Kiểm trực tiếp địa chỉ, mặt nạ và dữ liệu ghi RAM KV, cấm ghi tiền tố và yêu cầu mỗi byte mới được ghi đúng một lần. Thử bộ kiểm với giá trị sai, tọa độ lặp và thiếu. |
| `5F-06` | Qua cổng lõi, tiêm một lỗi DDR khi scheduler đang trong layer, có mô tả hoặc xác nhận nội bộ đang đến. Reset trong công việc đang chờ. Dùng ca máy phát riêng tạo lỗi trùng chuyển pha nếu ca cổng lõi chưa tạo được cạnh trùng. Xóa lỗi theo giao thức rồi chạy lại, dùng ID khác. | Lỗi thắng chuyển bước, không công nhận xác nhận bị hủy. `st_err_op`, `st_err_layer` lấy bước trước cập nhật, `st_err_addr` là yêu cầu bị lỗi. Thu hồi các giao dịch đã cam kết. `cache_len` giữ tiền tố hợp lệ qua lỗi. Lượt lỗi không trả token hay `st_done`. Lượt sau bắt đầu đúng layer 0, dùng bảng đã giữ khi hợp lệ và khớp golden. Suy ra layer và bước lỗi từ lịch kích thích độc lập với tín hiệu bước của RTL. |
| `5F-07` | Tính bộ đếm từ vết cạnh của ít nhất một lượt thành công có chặn token và lượt lỗi ở `5F-06`. Đọc qua `perf_*`. Kiểm cạnh nhận `mm`, `attn_end`, `layer_end`, nhận LM head, hủy và nhận token. | So 11 pha của từng layer, pha ngoài layer và các chỉ số toàn lượt. Tổng 30 layer cộng các pha ngoài layer bằng `busy`, `out=out_wait+1` khi thành công. Các pha lặp QK/PV/gate/up cộng dồn đúng. Cạnh `kill` thuộc pha cũ, pha chưa chạy đọc 0. Byte đọc/ghi khớp số nhịp và lượng dữ liệu theo cấu hình model. |
| `5F-08` | Đo decode cấu hình mặc định với `L=1,63,64,65,511,512` và một lượt gây chặn đường xả. Trên đường DMA thật, dùng cùng đầu vào và tiền tố như decode của `5F-05`, với DDR cấp đều và tắt ghi logits. Dùng các mốc ở phần dưới để đối chiếu độ dài quanh biên key, các lần chuyển Linear, mức đầy W và điều kiện tiến tiếp. | Đạt ngân sách nội bộ mục 7.1.3 khi dữ liệu sẵn sàng. Có vết chặn và nhả, mức giữ W hợp lệ và mục tiêu `w_full` theo mục 5.4.5 được đối chiếu trên đường DMA thật. Ghi riêng loại chờ và cấu hình từng lượt. Đo riêng down của layer 29 đến LM head khi đủ nguồn và kiểm cận 1.280 chu kỳ. |
| `5F-09` | Dựng đỉnh lõi ở `MEM_DW=128,256,512`, kiểm tham số mặc định và cách truyền tham số mảng từ đỉnh. Chạy mô phỏng toàn lượt ở cấu hình mặc định và hồi quy các ca 5B–5E chịu ảnh hưởng trên bản cuối. | Đỉnh dựng được với cổng và độ rộng giữ đúng đặc tả. Phép chạy đầy đủ, phép kiểm giao diện và hồi quy liên quan đạt. Hồ sơ nói rõ cấu hình nào chỉ dựng, cấu hình nào đã chạy. |

### Phép đo khoảng dừng 5F

Mốc bắt đầu và kết thúc của khoảng trống giữa hai lần lấy W là hai cạnh
`w_take` liên tiếp của nhóm 0. Khoảng trống bằng hiệu chỉ số cạnh trừ 1.
Dùng `T=1`, tắt logits và cấu hình mặc định. Dùng model đã giữ và nửa layer 0
sẵn sàng. Ghi các đoạn V → O, O → gate đầu, up cuối → down và down → Q kế
hoặc LM head. Kiểm cận lần lượt 1.728, 1.280, 576 và 1.280 chu kỳ, cùng
17 lần chuyển Linear còn lại có một chu kỳ kết thúc khi đủ điều kiện.
Ghi tổng theo layer để đối chiếu ngân sách 4.881 chu kỳ. Trong đoạn V → O
đếm QK và PV theo mục 7.1.3, cộng cả khoảng trống nội bộ. Kiểm tốc độ phát
trong Linear khi sẵn toán hạng và chỗ xả. [§7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode)

Với phép đo đoạn ở nhiều L, cho phép bộ kiểm nạp tiền tố vào RAM thật và cấp
W/hệ số của đoạn tại biên đầu tính toán nếu DMA không thể cấp đủ ở cạnh cần.
Hoàn tất nạp tiền tố trước khi mở cửa sổ công việc của layer. Giữ máy phát
và đường xả thật. Chỉ đối chiếu ngân sách cho đoạn có dữ liệu sẵn sàng ở
biên nguồn. Ghi riêng chờ W hoặc hệ số do DDR, khởi động và chờ token. Đếm
thời gian chồng lấp một lần. Với ca DMA thật, dùng mô hình `Ddr` hiện có
với cổng 512 bit, giới hạn đọc/ghi 8/2 và các cổng chặn của mô hình mở suốt
lượt cơ sở. Đối chiếu mức khe và nguyên nhân chặn từng cạnh theo §5.4.5.
Cận đủ của bộ đệm là mốc phân tích. Kiểm mục tiêu `w_full=0` trong lượt
decode cơ sở và xem vết chọn yêu cầu nếu có chặn. Khi đích bị chặn có chủ ý,
báo khoảng dừng thực, kiểm sức chứa và tiến tiếp sau khi nhả chặn. Đo toàn
lượt với mô hình DDR hiệu chỉnh theo S2 ở 6D.
[§5.4.5](../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ)

### Ma trận DR–ca kiểm của 5F

| DR hoặc nhóm DR | Mã ca | Phạm vi xác nhận ở 5F |
|---|---|---|
| [DR-02-32](../design/compute_core/02-so-hoc.md#261-module-tạo-và-module-nhận) | `5F-02`, `5F-05` | Đối chiếu mã và tập tọa độ tại các biên số học, gồm cả Q/K trước RoPE. |
| [DR-08-25 đến DR-08-37](../design/compute_core/08-bo-dieu-phoi.md#84-máy-phát-phép), [DR-09-09 đến DR-09-15](../design/compute_core/09-giao-dien-noi-bo.md#92-phát-công-việc-và-nhận-kết-quả) | `5F-01`, `5F-02`, `5F-03`, `5F-04`, `5F-06` | Mô tả, thứ tự, cửa sổ cờ, điểm chờ và cạnh nhận ở máy phát RTL. |
| [DR-04-35 đến DR-04-42](../design/compute_core/04-matmul-os-g.md#48-ánh-xạ-phép), [DR-07-01 đến DR-07-06](../design/compute_core/07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc) | `5F-02` đến `5F-05` | Tập token, cặp gate/up, mặt nạ causal và lịch layer cuối. |
| [DR-05-22 đến DR-05-25](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0), [DR-05-42](../design/compute_core/05-dma.md#510-reset-bắt-đầu-và-kết-thúc-lượt), [DR-10-02 và DR-10-03](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt) | `5F-04`, `5F-05`, `5F-06` | Nửa hệ số, DMA xong, append KV và đối chiếu một lượt dùng lại cache. |
| [DR-08-19 đến DR-08-21](../design/compute_core/08-bo-dieu-phoi.md#832-chuyển-trạng-thái), [DR-08-38 đến DR-08-48](../design/compute_core/08-bo-dieu-phoi.md#85-hoàn-tất-và-báo-lỗi), [DR-09-16 và DR-09-17](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | `5F-05`, `5F-06`, `5F-07` | Cổng lõi, cạnh thành công, thu hồi đại diện và vị trí lỗi theo lịch. |
| [DR-10-04 đến DR-10-08](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo), [DR-10-21 đến DR-10-33](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | `5F-06`, `5F-07` | Vết pha, đếm byte, đóng layer và điều kiện đọc bộ đếm. |
| [DR-05-21](../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ), [DR-07-07 đến DR-07-14](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | `5F-08` | Ngân sách dừng nội bộ, nguồn đủ và bộ đệm W trong ca có chặn. |
| [DR-00-06](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [DR-05-09](../design/compute_core/05-dma.md#52-các-luồng) | `5F-09` | Dựng đỉnh lõi đủ ba độ rộng cổng bộ nhớ và hồi quy đường ghép chịu ảnh hưởng. |
