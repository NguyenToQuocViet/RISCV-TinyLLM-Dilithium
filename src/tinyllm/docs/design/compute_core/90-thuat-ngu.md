---
trang_thai: nháp
ngay_chot:
---

# Phụ lục. Thuật ngữ

Mỗi thuật ngữ được giải thích ở lần đầu xuất hiện trong một phần và được ghi
tại đây. Phần khác trỏ về đây thay vì giải thích lại.

| Thuật ngữ | Nghĩa trong đặc tả này | Xuất hiện lần đầu |
|---|---|---|
| Lõi tính toán (lõi) | Khối RTL thực hiện một lượt suy luận, từ embedding lookup tới chọn token, gồm cả bộ điều phối | 0.1 |
| Phần vỏ (`tinyllm_top`) | Khối bao quanh lõi, nối lõi với CPU và bộ nhớ của SoC; không thuộc đặc tả này | 0.1 |
| DMA | Khối tự chép dữ liệu giữa bộ nhớ ngoài và bộ nhớ trên chip, không cần CPU điều khiển từng lần chép | 0.1.1 |
| Dump | Bản chép một tensor trung gian từ bộ nhớ trên chip ra DDR, để so với golden khi gỡ lỗi | 0.1.1 |
| MMIO | Cách CPU đọc/ghi thanh ghi của một khối như đọc/ghi một địa chỉ bộ nhớ | 0.1.2 |
| AXI4, AXI master | Giao thức bus của AMD/Arm; AXI master là bên phát yêu cầu đọc/ghi trên bus này | 0.1.2 |
| Burst | Một lần gửi địa chỉ trên AXI kèm một chuỗi nhịp dữ liệu liên tiếp | 0.1.2 |
| CDC | Chuyển tín hiệu an toàn giữa hai miền xung nhịp | 0.1.2 |
| Interconnect | Mạng nối các khối của SoC với nhau và với bộ điều khiển bộ nhớ | 0.1.2 |
| MIG | Bộ điều khiển DDR4 do AMD cung cấp | 0.1.2 |
| Bắt tay valid/ready | Cách truyền dữ liệu: một lần chuyển xảy ra ở cạnh lên có `valid = 1` và `ready = 1`; bên phát giữ dữ liệu cho tới lúc đó | 0.2.1 |
| Lệnh | Một lần chuyển trên cổng lệnh của lõi, yêu cầu chạy một lượt; không phải lệnh máy của CPU | 0.2.2 |
| Lượt | Một lần lõi chạy cho $T$ token liên tiếp, bắt đầu từ vị trí $L_{prev}$, theo một lệnh | 0.2.2 |
| Độ dài cache (`cache_len`) | Số vị trí đầu của KV cache đang chứa dữ liệu hợp lệ | 0.2.2 |
| Từ (cổng bộ nhớ) | Đơn vị dữ liệu `MEM_DW` bit truyền trong một lần chuyển của cổng bộ nhớ | 0.2.4 |
| Yêu cầu bộ nhớ trừu tượng | Yêu cầu đọc/ghi gồm địa chỉ byte và độ dài, không gắn với giao thức bus | 0.1.3 |
| SLR | Một mảnh silicon của FPGA; XCVU9P ghép ba SLR, tín hiệu qua ranh giới SLR chậm hơn | 0.3 |
| Bảng mô tả model | Bảng trong DDR ghi kích thước model, địa chỉ và kích thước từng tensor; lõi đọc khi lệnh yêu cầu | 0.1.1 |
| Prefill, decode | Lượt có $T > 1$ token; lượt có $T = 1$ token | 0.2.2 |
| `ui_clk` | Xung nhịp ở giao diện người dùng của MIG | 0.3 |
| Băng thông duy trì | Băng thông đo trên một lần đọc dài, đã trừ thời gian DRAM refresh, đổi hàng, đổi chiều đọc/ghi | 0.3 |
| Độ trễ đọc | Thời gian từ lúc phát yêu cầu đọc tới lúc nhận từ dữ liệu đầu tiên | 0.3 |
| FMAX | Tần số tối đa của một khối phần cứng riêng lẻ | 0.3 |
| Matmul engine | Khối thực hiện mọi phép nhân ma trận của lõi: Linear, LM head, QK, PV | 0.1.1 |
| Bộ đệm nạp trước | Bộ nhớ trên chip giữ trọng số mà DMA đã đọc từ DDR, chờ matmul engine dùng | 0.1.1 |
| Bộ đệm activation | Nhóm bộ nhớ trên chip giữ các tensor trung gian của một lượt, trừ K và V | 0.1.1 |
| KV cache | Bộ nhớ trên chip giữ K và V của mọi vị trí đã tính, giữ lại giữa các lượt | 0.1.1 |
| Bảng tra (LUT) | Bảng giá trị tính trước trên máy tính; phần cứng đọc giá trị theo chỉ số thay vì tính hàm | 0.1.1 |
| Toán hạng trọng số, toán hạng activation | Hai đầu vào của mỗi phép nhân ma trận: W, K hoặc V; và đầu vào Linear, Q hoặc xác suất softmax | 1.1 |
| Xả | Đưa các tổng đã cộng xong ra khỏi matmul engine | 1.1 |
| Mảng nhân–cộng | Lưới $M \times N$ phần tử nhân–cộng trong matmul engine | 1.3.1 |
| Tham số lúc tổng hợp | Tham số cố định khi tổng hợp mạch; đổi giá trị phải tổng hợp lại | 1.3.1 |
| Tham số model | Kích thước model mà lõi đọc từ bảng mô tả model lúc chạy | 1.3.2 |
| Golden số học | Phần mềm tính đúng số học nguyên của bộ tham số và xuất mã của từng boundary; RTL phải khớp từng bit với nó | 2.1 |
| Mã, scale | Giá trị thực $v$ được biểu diễn bằng mã nguyên $q$ và scale $\delta > 0$: $v = \delta \cdot q$ | 2.2 |
| Boundary | Tensor mà một phép xuất ra và phép kế tiếp nhận vào; có tên, định dạng và scale cố định | 2.2 |
| Smoothing | Chia mỗi kênh activation vào Linear cho một hệ số riêng, bù bằng trọng số đã nhân trước; trong lõi nằm sẵn trong hệ số nhân–dịch | 2.2 |
| RNE | Làm tròn tới số nguyên gần nhất; khi đúng nửa thì chọn số chẵn | 2.3.1 |
| Bão hòa | Đưa giá trị ngoài miền mã về cận gần nhất của miền | 2.3.2 |
| Nhân–dịch (requant) | Đổi mã sang scale khác: nhân với hệ số nguyên $M$ rồi dịch $s$ bit có làm tròn RNE | 2.3.3 |
| Phép tính nền | Module con dùng chung: RNE, bão hòa, nhân–dịch; pipeline độ trễ cố định, không có clock enable và bắt tay | 2.3.4 |

> **Mở:** Bổ sung thuật ngữ khi viết các phần.
