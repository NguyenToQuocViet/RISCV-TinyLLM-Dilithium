---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phụ lục. Thuật ngữ

| Thuật ngữ | Nghĩa trong đặc tả này | Mục liên quan |
|-------------|-----------------------------|--------|
| Lõi tính toán (lõi) | Khối RTL thực hiện một lượt suy luận, từ embedding lookup tới chọn token, gồm cả bộ điều phối | 0.1 |
| Wrapper (`tinyllm_top`) | Khối bao quanh lõi, nối lõi với CPU và bộ nhớ của SoC; không thuộc đặc tả này | 0.1 |
| DMA | Khối tự chép dữ liệu giữa bộ nhớ ngoài và bộ nhớ trên chip, không cần CPU điều khiển từng lần chép | 0.1.1 |
| MMIO | Cách CPU đọc/ghi thanh ghi của một khối như đọc/ghi một địa chỉ bộ nhớ | 0.1.2 |
| AXI4, AXI master | Giao thức bus của AMD/Arm; AXI master là bên phát yêu cầu đọc/ghi trên bus này | 0.1.3 |
| Burst | Một lần gửi địa chỉ trên AXI kèm một chuỗi beat dữ liệu liên tiếp | 0.1.3 |
| CDC | Chuyển tín hiệu an toàn giữa hai miền xung nhịp | 0.1.4 |
| Interconnect | Mạng nối các khối của SoC với nhau và với bộ điều khiển bộ nhớ | 0.1.4 |
| MIG | Bộ điều khiển DDR4 do AMD cung cấp | 0.1.4 |
| Handshake valid/ready | Cách truyền dữ liệu có handshake: một lần chuyển xảy ra ở cạnh lên có `valid = 1` và `ready = 1`; bên phát giữ dữ liệu cho tới lúc đó | 0.2.1 |
| Lệnh | Một lần chuyển trên cổng lệnh của lõi, yêu cầu chạy một lượt; không phải lệnh máy của CPU | 0.2.2 |
| Lượt | Một lần lõi chạy cho $T$ token liên tiếp, bắt đầu từ vị trí $L_{prev}$, theo một lệnh | 0.2.2 |
| Cạnh | Cạnh lên của `clk`. Hai phía của mảng MAC được gọi là "phía trái" và "phía trên" để không nhầm với cạnh xung nhịp | 0.2.1, 4.2.1 |
| Độ dài cache (`cache_len`) | Số vị trí đầu của KV cache đang chứa dữ liệu hợp lệ | 0.2.2 |
| Word (cổng bộ nhớ) | Đơn vị dữ liệu `MEM_DW` bit truyền trong một lần chuyển của cổng bộ nhớ | 0.2.4 |
| Yêu cầu bộ nhớ trừu tượng | Yêu cầu đọc/ghi gồm địa chỉ byte và độ dài, không gắn với giao thức bus | 0.1.3 |
| SLR | Một mảnh silicon của FPGA; XCVU9P ghép ba SLR, tín hiệu qua ranh giới SLR chậm hơn | 0.3 |
| Bảng mô tả model | Bảng trong DDR ghi kích thước model, địa chỉ và kích thước từng tensor; lõi đọc khi lệnh yêu cầu | 0.1.1 |
| Prefill, decode | Lượt có $T > 1$ token; lượt có $T = 1$ token | 0.2.2 |
| `ui_clk` | Xung nhịp ở giao diện người dùng của MIG | 0.3 |
| Băng thông duy trì | Băng thông đo trên một lần đọc dài, đã trừ thời gian DRAM refresh, đổi hàng, đổi chiều đọc/ghi | 0.3 |
| Độ trễ đọc | Thời gian từ lúc cổng nhận yêu cầu đọc tới lúc nhận word dữ liệu đầu tiên | 0.3 |
| Matmul engine | Khối thực hiện mọi phép nhân ma trận của lõi: Linear, LM head, QK, PV | 0.1.1 |
| Bộ đệm trọng số, prefetch | Bộ nhớ trên chip giữ trọng số mà DMA đã đọc trước (prefetch) từ DDR, chờ matmul engine dùng | 0.1.1 |
| Bộ đệm activation | Nhóm bộ nhớ trên chip giữ các tensor trung gian của một lượt, trừ K và V | 0.1.1 |
| KV cache | Bộ nhớ trên chip giữ K và V của mọi vị trí đã tính, giữ lại giữa các lượt | 0.1.1 |
| Bảng tra (LUT) | Bảng giá trị tính trước trên máy tính; phần cứng đọc giá trị theo chỉ số thay vì tính hàm | 0.1.1 |
| Toán hạng trọng số, toán hạng activation | Hai đầu vào của mỗi phép nhân ma trận: W, K hoặc V; và đầu vào Linear, Q hoặc giá trị mũ $E$ của softmax | 1.1 |
| Drain | Đẩy các tổng đã cộng xong ra khỏi mảng, qua FIFO drain sang khối hậu xử lý | 1.1 |
| Mảng MAC | Lưới $M \times N$ PE nhân–cộng dồn (multiply–accumulate) trong matmul engine | 1.3.1 |
| Tham số lúc tổng hợp | Tham số cố định khi tổng hợp mạch; đổi giá trị phải tổng hợp lại | 1.3.1 |
| Tham số model | Kích thước model mà lõi đọc từ bảng mô tả model lúc chạy | 1.3.2 |
| Golden model | Phần mềm tham chiếu tính đúng số học nguyên của bộ tham số và xuất mã của từng boundary; RTL phải khớp từng bit với nó | 2.1 |
| Mã, scale | Giá trị thực $v$ được biểu diễn bằng mã nguyên $q$ và scale $\delta > 0$: $v = \delta \cdot q$ | 2.2 |
| Boundary | Tensor mà một phép xuất ra và phép kế tiếp nhận vào; có tên, định dạng và scale cố định | 2.2 |
| Smoothing | Chia mỗi kênh activation vào Linear cho một hệ số riêng, bù bằng trọng số đã nhân trước; trong lõi nằm sẵn trong hệ số requant | 2.2 |
| R192 | Phép xấp xỉ nghịch căn của RMSNorm bằng nội suy tuyến tính trên 192 đoạn | 6.12.1 |
| RNE | Làm tròn tới số nguyên gần nhất, chọn số chẵn khi giá trị nằm đúng giữa hai số nguyên (round to nearest, ties to even) | 2.3.1 |
| Bão hòa | Đưa giá trị ngoài miền mã về cận gần nhất của miền | 2.3.2 |
| Requant | Đổi mã sang scale khác: nhân với hệ số nguyên $M$ rồi dịch $s$ bit có làm tròn RNE | 2.3.3 |
| Phép tính cơ bản | Module con dùng chung cho RNE, bão hòa và requant; là pipeline có độ trễ cố định, không dùng handshake. Bit valid tiến một tầng mỗi cạnh; thanh ghi dữ liệu có thể giữ giá trị cũ khi tầng trống | 2.3.4 |
| Output-stationary | Cách tính trong đó mỗi PE giữ và cộng dồn một phần tử kết quả tại chỗ cho tới khi xong | 4.1.1 |
| Cascade (DSP48E2) | Đường nối riêng giữa hai DSP kề nhau trong cùng một cột DSP của chip | 4.3.1 |
| PE | Một phần tử của mảng MAC: một DSP48E2 cộng dồn và một thanh ghi drain | 4.3.1 |
| Nhóm, bộ chọn nhóm | $R$ hàng liền nhau của mảng; bộ chọn ở đầu nhóm lấy trọng số từ nhóm trên hoặc từ luồng riêng | 4.2.1 |
| Chế độ chung, chế độ tách | Một luồng trọng số cho cả mảng; mỗi nhóm một luồng trọng số | 4.2.2 |
| Tile đầu ra | 64 phần tử đầu ra liền nhau của một Linear, tính từ 64 hàng của W | 4.2.2 |
| Khối token | 9 token liền nhau của lượt, chiếm 9 hàng của mảng ở chế độ chung | 4.2.2 |
| Khối key | 64 key liền nhau trong QK | 4.2.2 |
| Vòng | Một nhóm ba tile chạy song song ở Linear tách hoặc LM head, gồm $K$ bước phát | 4.2.2 |
| Chu kỳ trống (bubble) | Chu kỳ không phát toán hạng, với `acc, first, cap` bằng `000`; PE giữ nguyên tổng | 4.3.2 |
| Chu kỳ kết thúc | Chu kỳ cuối của một phép, với `acc, first, cap` bằng `011`: chép tổng của tile cuối vào thanh ghi drain và đưa P về 0 | 4.3.2 |
| Thanh ghi drain | Thanh ghi S30 ở mỗi PE giữ tổng của tile vừa xong để drain trong lúc PE tính tile kế | 4.3.3 |
| Làn drain | Đầu ra của bộ chọn cột trên các thanh ghi drain của một hàng | 4.3.3 |
| Bộ cấp activation, bộ cấp trọng số | Hai module đưa toán hạng vào mảng: toán hạng activation từ phía trái, toán hạng trọng số (W, K, V) từ phía trên | 4.5, 4.6 |
| Làn cấp | Một trong 9 đường tính toán hạng activation của bộ cấp activation | 4.5 |
| Cây broadcast | Cây thanh ghi đưa toán hạng activation của một hàng tới 64 cột trong cùng chu kỳ | 4.4.1 |
| Đường căn chỉnh | Các tầng trễ làm hai toán hạng của một bước tới mảng cùng lúc, có độ trễ $H$ | 9.4 |
| Issue (một bước) | Quyết định đưa một bước toán hạng hoặc chu kỳ kết thúc vào đầu đường căn chỉnh. Tại cạnh này, mảng giữ chỗ trong FIFO drain và tăng bộ đếm | 4.4.3, 9.4 |
| Mốc phát | Cạnh mà bộ cấp activation đưa toán hạng của một bước ra; muộn hơn cạnh issue của bước đó $H$ chu kỳ | 4.4.3 |
| Deskew, FIFO drain | Khâu làm trễ các làn drain để 9 làn ra cùng chu kỳ; hàng đợi giữa đường drain và khối hậu xử lý | 4.7.2 |
| Mục DDR | Một ma trận, khối hệ số hoặc bảng trong DDR; bảng mô tả model ghi loại, địa chỉ và độ dài của nó | 3.1.1 |
| Chiều sau hoán vị | Thứ tự chiều của Q và K sau khi công cụ đóng gói xếp lại hàng W: cột $c$ chứa chiều $\pi(c)$, với $\pi(2j) = j$, $\pi(2j + 1) = j + 32$ | 3.1.3 |
| Bản ghi embedding | 640 byte trong DDR chứa một hàng của bộ mã W dùng chung và hệ số đổi hàng đó sang mã S8 của đầu ra embedding | 3.1.4 |
| Word hệ số | Word 32 bit chứa một cặp requant $(M, s)$ | 3.1.5 |
| Khối hệ số | Các word hệ số của một layer (khối hệ số layer) hoặc của mọi layer (khối hệ số toàn cục) | 3.1.5 |
| BRAM36 | Khối nhớ 36 Kb của FPGA; dạng $512 \times 72$ có một cổng đọc và một cổng ghi | 3.2.1 |
| URAM288 | Khối nhớ 288 Kb của FPGA, $4.096 \times 72$ bit, hai cổng; ghi được từng byte | 3.2.1 |
| Làn (bộ đệm trọng số) | Một phần rộng 512 bit của bộ đệm trọng số, có cổng đọc và cổng ghi riêng; ở chế độ tách nhóm $g$ đọc làn $g$ | 3.2.2 |
| Bank | Một bộ nhớ có cổng riêng trong một nhóm bộ nhớ; truy cập ở các bank khác nhau không tranh cổng | 3.2.3 |
| Ô phần tử | Phần 1 hoặc 2 byte của một word URAM chứa một phần tử activation | 3.2.3 |
| Bộ gom KV | Khối ghi K và V sau requant vào KV cache theo word: K được ghi thẳng, V được gom 16 chiều của mỗi hàng rồi mới ghi | 3.2.4 |
| Đoạn 64 word | 64 word liền nhau của khối hệ số layer, bắt đầu ở chỉ số chia hết cho 64; đơn vị chia bank của bộ đệm hệ số | 3.2.5 |
| Slot | Đơn vị giữ chỗ của một bộ đệm. Mỗi slot chứa 1.024 word ở bộ đệm hệ số LM head, 64 cột ở FIFO drain, một bản ghi ở bộ đệm bản ghi, 192 mã ở bộ đệm logits, và 64 vị trí ở cả ba làn của bộ đệm trọng số khi ở chế độ tách | 3.2.5, 9.5.2, 6.14, 6.15, 5.4.2 |
| Entry | Một phần tử của FIFO hoặc của hàng đợi; chữ "mục" chỉ dùng cho mục của đặc tả và mục DDR | 4.7.2 |
| Entry drain | Kết quả cộng dồn S30 của 9 PE cùng cột, kèm mask hàng, chỉ số cột, cờ cột cuối và tag tile | 4.7.3 |
| Khối hậu xử lý | Khối nhận mọi kết quả của matmul engine, đổi về mã của boundary, tính hàm phi tuyến sau phép nhân ma trận và ghi kết quả vào bộ nhớ | 6.1 |
| Đường hậu xử lý | Pipeline 9 làn dùng chung cho mọi phép trong khối hậu xử lý; làn $m$ xử lý kết quả của hàng $m$ | 6.1 |
| Khối chuyên dụng | Phần của đường hậu xử lý tính hàm phi tuyến của phép đang drain, ngay sau bước bão hòa | 6.1 |
| Bộ đệm ra | FIFO ở cuối đường hậu xử lý, giữ entry đã tính xong tới khi đích nhận | 6.1 |
| Giữ chỗ (reserve) | Dành trước chỗ ở đích trước khi phát công việc. Ví dụ, tầng lấy entry chỉ lấy một entry drain khi đã giữ được cho nó một chỗ trong bộ đệm ra | 6.4 |
| Thanh ghi hệ số theo head | 25 thanh ghi giữ hệ số QK, Q và K sau RoPE cùng bốn hệ số đổi scale nhánh residual | 6.3.2 |
| Khối RoPE | Khối chuyên dụng cho Q và K: quay cặp chiều $(j, j + 32)$ theo vị trí rồi đổi scale về S8 | 6.9 |
| Bộ tạo C, S | Mạch tính lại mã cos, sin của ROM RoPE từ bảng $\Omega$, bảng $\tau$ và bảng bit sửa | 6.9.2 |
| Khối QK | Khối chuyên dụng cho QK: bỏ key bị che, tìm max của hàng, ghi bộ đệm điểm | 6.10.1 |
| Bộ đệm điểm | Bộ nhớ giữ điểm QK của một token, 9 head, tới khi khối tạo E đọc xong | 6.10.1 |
| Khối tạo E | Khối đọc điểm, tra bảng mũ, cấp giá trị mũ $E$ cho PV và cộng tổng $S$ | 6.10.2 |
| Bảng mũ | Bảng $T_h$ 128 ô U8 mỗi query head. $E=T_h[d]$ khi $d<128$, bằng 0 khi $d\ge128$ | 6.10.2 |
| Hệ số chuẩn hóa $(R, k)$ | Hệ số của một hàng softmax, tính từ $S$; làn drain PV dùng nó để đưa tổng PV về scale xác suất 12 bit | 6.10.3 |
| Điểm quan sát | Nơi testbench lấy mẫu mã, tọa độ và hiệu lực để so với golden | 10.2 |
| Vùng residual | Vùng của bộ đệm activation giữ vector residual của mọi token suốt lượt; mỗi phép cộng residual ghi đè tại chỗ | 3.2.3 |
| Khối residual | Khối chuyên dụng cho O và down: cộng residual và cộng dồn bình phương cho RMSNorm kế | 6.11 |
| Hệ số đổi scale nhánh | Hệ số requant đưa một nhánh của phép cộng residual về scale residual với 8 bit phần lẻ | 6.11.1 |
| Bảng tổng bình phương | Bảng giữ tổng bình phương 576 mã residual của mỗi token, cho RMSNorm kế | 6.11.3 |
| Khối RMSNorm | Khối ngoài đường drain: tính hệ số chuẩn hóa của mỗi token rồi nhân gamma, ghi vùng đầu vào Linear | 6.12 |
| Hệ số chuẩn hóa $(u, e)$ | Mã nghịch căn U14 và số mũ của một token trong RMSNorm | 6.12.1 |
| Tensor không lưu | Boundary không được ghi vào bộ đệm activation hay DDR, mà đi thẳng vào khối chuyên dụng | 7.2 |
| Vùng product | Vùng của bộ đệm activation giữ mã SiLU, rồi tích hai nhánh FFN, của mọi token; đầu vào của down | 3.2.3 |
| Khối FFN | Khối chuyên dụng cho gate và up: tra bảng SiLU khi drain gate; nhân hai nhánh và đổi scale khi drain up | 6.13 |
| Bảng SiLU | Bảng 4.096 mã S12 của mỗi layer; mã SiLU là ô ở vị trí mã gate cộng 2.048 | 6.13.3 |
| Hệ số tích | Hệ số requant của mỗi kênh FFN, đưa tích hai nhánh về mã S12 đầu vào của down | 6.13.1 |
| Khối ghi embedding | Khối ngoài đường drain: đổi hàng bộ mã W của token vào sang mã S8, ghi vùng residual và tính tổng bình phương | 6.14 |
| Bộ đệm bản ghi | Hai slot giữ mã và hệ số embedding của hai token liền nhau | 6.14.2 |
| Khối argmax | Khối chuyên dụng cho LM head: chọn token có logit lớn nhất, khi bằng nhau thì chọn ID nhỏ nhất; gom logits khi lệnh yêu cầu | 6.15 |
| Bộ đệm logits | Bộ đệm hai slot, mỗi slot 192 byte, gom logits của một vòng LM head để DMA ghi ra DDR | 6.15.2 |
| Vùng ghi logits | Vùng DDR do lệnh chỉ định, nhận logits S8 của token cuối theo thứ tự ID | 3.1.6 |
| Luồng (DMA) | Chuỗi yêu cầu đọc hoặc ghi cùng loại dữ liệu và cùng đích, do một bộ sinh luồng tạo | 5.2 |
| Bảng yêu cầu đang chờ | FIFO trong DMA giữ đích, địa chỉ và vị trí của mỗi yêu cầu đọc đã được nhận mà chưa nhận đủ dữ liệu | 5.1 |
| FIFO chuyển độ rộng | FIFO $64 \times 512$ bit trong DMA, nhận dữ liệu của các luồng hẹp; bộ tách word ở đầu ra ghi 32 bit mỗi chu kỳ vào đích | 5.6 |
| Bộ tách word | Đầu ra của FIFO chuyển độ rộng, tách mỗi word 512 bit thành 16 word 32 bit và ghi lần lượt vào đích | 5.6.2 |
| Giải phóng nửa hệ số | Sự kiện xảy ra khi tầng đọc hệ số đọc xong hệ số cho entry drain cuối của down trong layer; từ đó nửa hệ số của layer được dùng lại | 5.5 |
| Giữ layer 0 | Khi nhận lệnh dùng lại model, DMA không xóa hiệu lực nửa 0 nếu nửa này đang `READY` với hệ số layer 0 đã prefetch ở cuối lượt trước. Sau khi layer 0 chạy xong, nửa này được giải phóng để nạp layer 2 | 5.5 |
| Điểm chờ | Điều kiện dữ liệu hoặc tài nguyên phải thỏa trước khi bước kế tiếp được chạy | 7.1.2 |
| Descriptor | Cấu hình cho một lần chạy của mảng, gồm loại phép, dãy token, chế độ, cận vòng lặp và nguồn toán hạng | 8.4.1 |
| Scheduler | Phần của bộ điều phối phát lần lượt các descriptor và lệnh của từng bước trong lượt | 8.4 |
| Bước hoàn tất giao dịch | Ngừng chọn yêu cầu mới, gửi nốt phần còn lại của các yêu cầu đã chọn và nhận hết phản hồi trước khi báo lỗi | 8.5.2 |
| Tag, tag drain `drn_tag` | Thông tin đi kèm kết quả của một tile: layer, phép, chế độ, token đầu khối và chỉ số tile, vòng hoặc khối key | 9.5.1 |
| Pha đo | Khoảng thời gian được tính cho một bước của lịch, kể cả khi khối khác đang chạy chồng lấp | 10.3.3 |
| Bộ đếm bão hòa | Bộ đếm giữ nguyên giá trị lớn nhất khi tràn, có cờ báo tràn chung | 10.3.1 |
