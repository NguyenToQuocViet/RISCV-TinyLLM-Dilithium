# Các quyết định kỹ thuật TinyLLM

## D01. Dùng FP32 làm chuẩn và nền tính toán cho fake-quant

**Chặng áp dụng:** [Chặng 1 — Cố định nguồn model và tạo bản chạy chuẩn FP32](PLAN.md#1-cố-định-nguồn-model-và-tạo-bản-chạy-chuẩn-fp32) và [chặng 2 — Thống nhất cách đánh giá và thử lượng tử hóa](PLAN.md#2-thống-nhất-cách-đánh-giá-và-thử-lượng-tử-hóa).

**Quyết định:** Nạp trọng số BF16 của checkpoint đã chọn, chuyển sang FP32 để chạy bản chuẩn và làm nền tính toán cho các thí nghiệm fake-quant. Trên nền này, thêm các bước lượng tử hóa hoặc tính xấp xỉ theo phương án cần khảo sát.

**Lý do:** FP32 giảm ảnh hưởng của sai số tính toán nền so với BF16, giúp đánh giá rõ hơn sai số do phương án lượng tử hóa hoặc xấp xỉ. Chấp nhận dùng nhiều bộ nhớ hơn BF16 để thí nghiệm dễ kiểm soát hơn.

**Giới hạn:**

- Chuyển trọng số BF16 sang FP32 giữ nguyên giá trị đã lưu, không khôi phục độ chính xác đã mất trong trọng số nguồn.
- Fake-quant vẫn có thể thực hiện trên BF16; FP32 là lựa chọn cho quy trình này, không phải điều kiện bắt buộc của fake-quant.

## D02. Phát triển datapath số nguyên theo SmoothQuant

**Chặng áp dụng:** chặng 3–4 của [kế hoạch TinyLLM](PLAN.md).

**Quyết định:**

- Chọn W8A12KV8 SmoothQuant làm cấu hình chính để xây numerical contract hiện tại, dựa trên candidate alpha 0.5 đã qua quality gate. Giữ A8 làm hướng tối ưu sau; W8A16 per-tensor là đối chứng phần mềm. Chưa đưa A10 vào phạm vi ban đầu.
- Host lựa chọn `alpha` và tính vector `s`, trọng số đã biến đổi `W'[o,i] = W[o,i] * s[i]` cùng các tham số lượng tử hóa tương ứng. RTL nhận bộ trọng số và hệ số đã xuất đồng bộ; `alpha` là tham số hiệu chỉnh trên host. Đổi `s` phải xuất lại bộ tham số tương ứng, đồng thời bảo toàn quan hệ dùng chung trọng số embedding/LM head.
- Hiện thực smoothing bằng số nguyên/fixed-point: ưu tiên gộp phép chia activation cho `s` với quantization thành phép nhân hệ số, dịch, làm tròn và saturation. Giữ đủ độ chính xác trước smoothing. Chỉ thay bộ hệ số mà giữ nguyên RTL khi các giá trị nằm trong miền biểu diễn đã quy định.
- Parameterize độ rộng A8/A12 lúc synthesis, ưu tiên hoàn thiện cấu hình A12 trước. Khả năng đổi độ rộng lúc chạy chỉ được bổ sung sau khi đánh giá chi phí; datapath rộng 12 bit không tự giảm diện tích khi chạy chế độ A8.
- Nếu PTQ A8 chưa đủ chất lượng, xem xét QAT theo numerical contract của datapath, gồm các điểm quantize, quy tắc làm tròn/giới hạn và sai số hệ số nhân/dịch. QAT là phương án cần đánh giá, chưa phải bảo đảm chất lượng A8 hay công việc huấn luyện đã được triển khai.

**Lý do:** Tách hiệu chỉnh model trên host khỏi datapath để tái sử dụng RTL với các bộ tham số và model khác nhau. Sau smoothing, scale A per-tensor thuận lợi cho dot-product số nguyên. A12 đã có bằng chứng chất lượng để bắt đầu bản số nguyên, trong khi A8 SmoothQuant chưa qua gate; giảm bit tiếp tục được xét theo chất lượng và chi phí phần cứng.

**Giới hạn:** Numerical contract v1 cho candidate giảm bit `combined_min_1pct_residual16_m16` đã qua các gate software selection; bằng chứng nằm trong [kết quả lựa chọn v1](design/numerical_contract.md#a1-kết-quả-lựa-chọn-v1-trên-selection). Đây là đầu vào cho công việc hiện thực số nguyên và khảo sát chi phí RTL, chưa phải chốt số học phần cứng vì chưa đánh giá heldout hoặc tài nguyên phần cứng. Ngưỡng và thời điểm dùng heldout vẫn theo [PTQ plan](../quantize/plans/ptq_plan.md).
  
## D03. Chốt contract theo từng phần; hàm phi tuyến chọn trong lúc thiết kế

**Chặng áp dụng:** chặng 3–4 của [kế hoạch TinyLLM](PLAN.md).

**Quyết định:**

- Phiên bản v1 của [numerical contract](design/numerical_contract.md) chốt biểu diễn, độ rộng bit, scale và các phép tính nền: MAC, requantization, smoothing, residual và các bước thu hẹp.
- Thuật toán phi tuyến trong v1 (RMSNorm, RoPE, Softmax, SiLU) chỉ là tạm thời, dùng để đánh giá contract hoàn chỉnh.
- Thuật toán và kiến trúc của các hàm phi tuyến được chọn dần ở chặng 4, cùng lúc với việc thiết kế các thành phần xung quanh (matmul engine, bộ nhớ, dataflow), để phù hợp với các thành phần đó. Sàng lọc có thể dùng fake-quant. Phương án được chọn được cập nhật trực tiếp trong contract và chấm bằng runtime contract.
- Tối ưu hàm phi tuyến xét cả đường tính quanh hàm đó, không chỉ chọn một thuật toán xấp xỉ cho từng hàm rồi chạy tuần tự từng bước. Các hướng cần xét gồm: tính on-the-fly/online trong lúc dữ liệu đi qua; gộp phép affine hoặc hệ số vào hệ số requant hay trọng số của phép nhân ma trận kề; đặt phép trên đường xả hoặc đường cấp của mảng thay vì chạy một lượt riêng. Đây là các hướng ban đầu, chưa chốt kỹ thuật nào; mỗi kỹ thuật được chọn theo thiết kế xung quanh và chi phí đo hoặc ước tính.
- Trong chặng 4, contract thay đổi dần qua các phiên bản v1.1, v1.2, …: thuật toán phi tuyến, độ rộng vào/ra của khối phi tuyến, các bước làm tròn bị gộp hoặc đổi chỗ. Chỉ duy trì một tệp contract đầy đủ tại `design/numerical_contract.md`. Khi nâng phiên bản, cập nhật số phiên bản trong tiêu đề và sửa trực tiếp các mục liên quan trong tệp này. Tra cứu các phiên bản trước qua lịch sử Git. Mỗi thay đổi có tên riêng và được chấm riêng trên selection trước khi gộp với các thay đổi khác; sau mỗi lần gộp, chấm lại và ghi khoảng dư so với ngưỡng gate. Phiên bản v1.1 dùng smoothing chung cho Q/K/V và gate/up, đồng thời gộp smoothing vào khối tạo đầu vào Linear.
- Ngày 2026-12-13, chủ thiết kế TinyLLM duyệt R192 cho RMSNorm và bảng SiLU sinh từ hàm thực. [Contract v1.3](design/numerical_contract.md) giữ RoPE16 và Softmax D·E8 của v1.2. Kết quả từng thay đổi và sau khi gộp ở [kết quả v1.3](design/numerical_contract.md#kết-quả-v13-trên-selection). Quyết định này chỉ chốt số học. Cách đóng gói, tổ chức bộ nhớ và lịch thực thi thuộc đặc tả lõi.
- Khi mọi hàm phi tuyến và chỗ gộp phép đã chốt, phiên bản cuối của chuỗi v1.x được đóng băng thành **contract v2**; heldout chạy sau đó theo D06. Thay đổi số học sau khi đóng băng tạo phiên bản v2.x.
- Ngày 2026-12-14, chủ thiết kế TinyLLM duyệt đóng băng [contract v2.0](design/numerical_contract.md): v1.3 cộng phép cộng residual với 8 bit lẻ thay cho 20, với điều kiện đạt mọi gate trên selection. Kết quả đạt cả bốn ngưỡng, khoảng dư PIQA còn 1 câu ([mục 14.4](design/numerical_contract.md#144-kết-quả-v20-trên-selection)). Đặc tả lõi thống nhất với contract về số học. Kết quả xác nhận sau khi đóng băng nằm trong [hồ sơ heldout](verification/stage4_software.md#heldout-theo-d06).

**Lý do:** Tìm kiến trúc tối ưu cho từng hàm phi tuyến tốn nhiều thời gian. Chọn trong lúc thiết kế phần xung quanh giúp không chặn các phần việc khác, đồng thời bảo đảm kiến trúc được chọn phù hợp với dataflow. Chi phí của hàm phi tuyến phụ thuộc cả vào đọc/ghi bộ nhớ, điểm chắn và số lần làm tròn giữa các phép, không chỉ vào mạch tính hàm. Chấm riêng từng thay đổi giúp biết thay đổi nào làm giảm chất lượng: `combined_guarded_fused` đổi nhiều thứ cùng lúc và trượt PPL mà không tách được nguyên nhân.

**Giới hạn:**

- Fake-quant không mô phỏng đúng rounding, saturation và cách gộp hệ số, nên không thay được việc chấm trên runtime contract.
- Khi thiết kế phần xung quanh, cần dành chỗ cho khối phi tuyến: vị trí trong pipeline, throughput, độ trễ và dung lượng bảng. Nếu không, phạm vi thuật toán có thể chọn sẽ bị thu hẹp.
- Gộp phép có thể làm mất tensor boundary dùng để so khớp với golden (D05). Mỗi lần gộp phải ghi cách so khớp thay thế.
- Gộp vào trọng số bị ràng buộc bởi các quy tắc của contract, ví dụ trọng số embedding và LM head dùng chung một bộ mã.

## D04. Hoàn thành đặc tả thiết kế trước khi viết RTL đầy đủ

**Chặng áp dụng:** chặng 4–5 của [kế hoạch TinyLLM](PLAN.md).

**Quyết định:**

- Viết đặc tả thiết kế chi tiết cho toàn accelerator trước khi viết RTL đầy đủ. Bản đã rà soát ở Chặng 4 là căn cứ viết RTL. Thời điểm chốt đặc tả theo [D07](#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm).
- Ngoại lệ: một khối được viết RTL trước khi đặc tả hoàn thành khi cả thuật toán lẫn giao diện (port, thứ tự dữ liệu, handshake, throughput) đã cố định và không phụ thuộc vào khối lân cận hoặc bộ điều phối còn chưa quyết. Ví dụ: phần tử RNE và requant nhân–dịch, PE/DSP, cộng residual, bộ so sánh argmax.
- RTL đại diện để đo timing của nhóm PE và các khối phi tuyến được viết trong chặng 4. Nó không bắt buộc được giữ lại.

**Lý do:** Tránh xung đột giao diện và phải sửa giữa chừng khi ghép các khối. Ngoại lệ giúp không lãng phí thời gian với các khối đã cố định.

**Giới hạn:** Trước khi áp dụng ngoại lệ cho một khối, phải xét giao diện của khối đó, không chỉ phần bên trong. Khối đã viết theo ngoại lệ vẫn phải sửa nếu đặc tả sau đó đổi giao diện của nó.

## D05. Golden model ở mức số học

**Chặng áp dụng:** chặng 4–6 của [kế hoạch TinyLLM](PLAN.md).

**Quyết định:**

- Golden model kiểm tra đúng đắn số học theo contract. Nó không mô phỏng từng bước phần cứng (tile, lịch, bộ đệm, địa chỉ). Không xây mô hình kiến trúc riêng.
- Khi một khối đã chốt thuật toán, viết golden cho khối đó dựa trên primitive và runtime contract hiện có, rồi kiểm tra với oracle độc lập. Khi đủ các khối, ghép golden toàn model và kiểm tra nó cho cùng mã với runtime contract.
- Golden xuất các tensor boundary theo tên trong `config.formats` của contract. RTL so khớp từng bit tại đầu ra từng khối và đầu ra model.

**Lý do:** Golden độc lập với cách tổ chức phần cứng nên không sai cùng kiểu với RTL. Phép cộng số nguyên đủ rộng không phụ thuộc thứ tự, nên phần cứng được tự do chọn dataflow.

**Giới hạn:**

- Mọi chỗ phần cứng làm thay đổi kết quả số, như thứ tự rounding hay vị trí chuẩn hóa, phải được ghi vào contract trước khi hiện thực.
- Golden không biết tile, nên dữ liệu kiểm tra phải được chọn theo phần cứng: tile lẻ, độ dài quanh bội số kích thước tile, L = 512, khối causal trên đường chéo, decode ngay sau prefill.
- Khi có sai lệch, golden chỉ khoanh được tới đầu ra của khối. Lỗi địa chỉ hoặc lịch bên trong khối được tìm bằng cách so sánh tensor.

## D06. Dùng selection và heldout trong giai đoạn thiết kế

**Chặng áp dụng:** chặng 3–6 của [kế hoạch TinyLLM](PLAN.md).

**Quyết định:**

- Mỗi lần cập nhật contract, ví dụ khi chốt thuật toán của một khối phi tuyến, chạy lại quality gate trên selection bằng runtime contract.
- Mỗi phiên bản contract được chọn để viết RTL đầy đủ chạy heldout một lần, trước khi viết RTL. v2.0 dùng tập heldout hiện tại. Các bản thử trung gian chỉ chấm trên selection. Không dùng kết quả heldout để chọn giữa các phương án.
- Phiên bản sau được chọn để viết RTL dùng một tập heldout mới, không trùng mẫu với calibration, selection và các tập heldout trước. Cố định nguồn, cách lấy mẫu, seed và ngưỡng trước khi chạy; không lấy mẫu lại cho tới khi đạt. Chấm lại FP32 trên tập mới để làm mốc.
- Ghi lại kết quả mọi lần chạy heldout, kể cả lần trượt.
- Theo dõi khoảng dư giữa kết quả selection và ngưỡng gate qua các phiên bản contract, để giảm rủi ro trượt heldout.

**Lý do:** Candidate được chọn từ nhiều phương án trên selection nên điểm selection lạc quan hơn thực tế. Heldout chưa được dùng cho ước lượng không bị lệch. Chạy heldout nhiều lần rồi sửa theo kết quả sẽ biến nó thành một tập selection thứ hai.

**Giới hạn:**

- Nếu sửa contract sau khi đã xem kết quả heldout, tập đó không còn độc lập với phiên bản mới và chỉ dùng để tham khảo.
- WikiText-2 test còn 531 trong 595 block chưa dùng. Các block khác nhau có thể thuộc cùng bài viết nên các tập lấy từ đây không độc lập hoàn toàn.
- PIQA validation đã chia hết cho selection và heldout. Tập mới cần nguồn khác, dự kiến là PIQA train, sau khi kiểm tra trùng câu hỏi.

Ngưỡng và protocol theo [PTQ plan](../quantize/plans/ptq_plan.md).

## D07. Thời điểm chốt đặc tả nội bộ lõi tính toán TinyLLM

**Đã chốt đặc tả nội bộ ngày 2026-12-20.** Chủ thiết kế TinyLLM chấp nhận phần 0–10 và phụ lục của [đặc tả lõi](design/compute_core/README.md) sau khi đạt các tiêu chí bàn giao [Chặng 5](verification/compute_core_evidence.md#kết-quả-bàn-giao-chặng-5) và [Chặng 6](plans/compute_core_rtl.md#chặng-6--kiểm-toàn-lõi-và-chuẩn-bị-quyết-định-tích-hợp). Các tiêu chí đó gồm mô phỏng chức năng, đo hiệu năng trong mô phỏng với mô hình DDR và kiểm ánh xạ tài nguyên bằng tổng hợp OOC trên U200. Timing 300 MHz trên VCU118 cần được kiểm sau đặt và định tuyến.

Chặng 4 hoàn thành tại `3c119d6`. Bản đã rà soát của đặc tả là căn cứ hiện thực RTL và kiểm thử Chặng 5–6 trước khi chốt. Khi cần sửa đặc tả đã chốt, đối chiếu các phần bị ảnh hưởng với RTL, cập nhật các phép kiểm liên quan và chạy lại các ca bị ảnh hưởng trước khi chốt lại.

Trong Chặng 5–6, dùng pipeline mặc định theo [DR-02-19](design/compute_core/02-so-hoc.md#234-hiện-thực-các-phép-tính-cơ-bản) và tuân thủ các cận độ trễ và FIFO. Quy tắc này thay cách chọn `LAT` theo số tầng tối thiểu đạt 300 MHz khi tổng hợp ở bản Chặng 4. Dùng timing OOC để báo cáo và chẩn đoán. Chỉ xem xét thêm tầng để cải thiện timing khi kết quả sau đặt và định tuyến trên VCU118 không đạt yêu cầu. Mục tiêu xung và các giả định S1–S6 giữ theo đặc tả.

Thiết kế dùng SmolLM2-135M theo [số học v2.0 đã đóng băng](design/numerical_contract.md). Mỗi lệnh xử lý một lượt, giữ tiền tố KV trên chip, trả token theo greedy argmax và cho phép ghi logits cuối. Firmware điều khiển vòng sinh. Ranh giới và mục tiêu hiệu năng theo [mục 0.4](design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt).

Dùng chung mảng OS-G cho Linear, attention và LM head, giữ chỗ trước các đường không dừng, đối chiếu mã nội bộ trong mô phỏng và đo hiệu năng qua bộ đếm. [Ghi chú thiết kế](notes/spec_notes/compute_core_rationale.md) trình bày chi phí và các phương án đã cân nhắc.

Phạm vi quyết định thuộc TinyLLM. [Các giả định S1–S6](design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống) đã được kiến trúc sư SoC duyệt, ghi nhận ngày 2026-12-15. Băng thông và độ trễ DDR giữ theo khoảng S2, không đo riêng trên VCU118. Số đo trên phần cứng và các tiêu chí còn lại theo [kế hoạch](PLAN.md#tiến-độ-và-công-việc-còn-lại).

## D08. Nghiên cứu và lấy số đo cho paper sau khi có lõi hoàn chỉnh

**Chặng áp dụng:** sau khi có phiên bản lõi tính toán hoàn chỉnh theo [kế hoạch TinyLLM](PLAN.md).

**Quyết định:** Ngày 2026-12-15, chủ thiết kế TinyLLM quyết định chưa so sánh kiến trúc với baseline ở giai đoạn hiện tại. Việc nghiên cứu, gồm chọn baseline, làm đối chứng và lấy số đo cho paper, được xét sau khi có phiên bản lõi tính toán hoàn chỉnh. Đây không phải điều kiện hoàn thành các chặng 4–8.

**Lý do:** Mục tiêu trước mắt là hoàn thành lõi chạy đúng, chưa cần tới so sánh này.

**Giới hạn:** Chưa chốt baseline. Cho tới khi có đối chứng, các lợi ích của OS-G so với phương án khác chỉ là ước tính.

## D09. Hiện thực RTL và ánh xạ tài nguyên FPGA

Trong Chặng 5–6, hiện thực lõi bằng SystemVerilog thông thường. Để Vivado
suy diễn DSP48E2, BRAM và URAM từ RTL, rồi đối chiếu ánh xạ sau tổng hợp.
Chỉ điều chỉnh cách hiện thực các tài nguyên này nếu kết quả tổng hợp
không đáp ứng yêu cầu ánh xạ.

Verilator là trình mô phỏng RTL duy nhất dùng trong Chặng 5–6.

Khi giấy phép Vivado chưa cho phép tổng hợp trên VCU118, mặc định dùng
AMD Alveo U200 (`xcu200-fsgd2104-2-e`) để tổng hợp ngoài ngữ cảnh và kiểm
ánh xạ tài nguyên. Mỗi lượt ghi rõ linh kiện đã dùng. VCU118 vẫn là đích
triển khai, đặt và định tuyến, kiểm thời gian trên thiết kế triển khai và
chạy trên bo mạch. [Mã linh kiện U200 trong Vivado (AMD UG1289)](https://docs.amd.com/r/en-US/ug1289-u200-u250-reconfig-accel/UltraScale-Device)

- **DSP48E2.** Trong mỗi PE của mảng OS-G, phép nhân và cộng dồn phải nằm
  trong cùng một DSP48E2. Đối chiếu cấu hình phần cứng đích theo
  [đặc tả PE](design/compute_core/04-matmul-os-g.md#431-cấu-hình-dsp48e2).
- **BRAM và URAM.** Mô tả RAM đồng bộ với số cổng, độ trễ đọc và chế độ ghi
  theo đặc tả. Với URAM, giữ nguyên các byte nằm ngoài mặt nạ ghi. Sau tổng
  hợp, kiểm tra loại, số lượng khối nhớ và cấu hình cổng, gồm khả năng ghi
  theo byte ở những nơi cần dùng. Xem
  [quy định bộ nhớ trên chip](design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách).
- **DDR.** Hiện thực DMA và logic đọc/ghi phía lõi bằng SystemVerilog. Khi
  mô phỏng bằng Verilator, testbench giữ ảnh DDR, trả dữ liệu theo yêu cầu
  đọc, cập nhật ảnh nhớ theo yêu cầu ghi và trả phản hồi qua cổng bộ nhớ của
  lõi. Testbench có thể thay đổi độ trễ hoặc trả lỗi để kiểm hành vi DMA.
  Khi triển khai trên bo mạch, phần vỏ SoC nối cổng lõi qua AXI tới bộ điều
  khiển và PHY của MIG để truy cập DDR4 ngoài chip. Xem
  [cổng bộ nhớ của lõi](design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) và
  [phạm vi tích hợp SoC](PLAN.md#7-chuẩn-bị-phần-mềm-và-tích-hợp-vào-soc).

## D10. Hướng tới một bitstream chạy sáu model cùng kiểu kiến trúc Llama

**Chặng áp dụng:** phát triển song song với [chặng 7](PLAN.md#7-chuẩn-bị-phần-mềm-và-tích-hợp-vào-soc) của kế hoạch TinyLLM.

**Quyết định:** Ngày 2026-12-22, chủ thiết kế TinyLLM chọn hướng mở rộng lõi thành một bitstream chạy được nhiều model. Khi đổi model chỉ nạp trọng số, bảng hệ số và bảng mô tả model tương ứng, không tổng hợp lại.

| Model | Điều kiện giữ trong phạm vi |
| --- | --- |
| SmolLM2-135M, SmolLM2-360M, Llama-3.2-1B, Qwen2.5-1.5B | Chốt được numerical contract cho model |
| SmolLM3-3B, Llama-3.2-3B | Như trên, đồng thời dùng được W4 hoặc có thêm kênh DDR thứ hai |

- Chặng 7 tiếp tục hoàn thành SoC trên nền SmolLM2-135M với lõi và [contract v2.0](design/numerical_contract.md) hiện tại. Việc mở rộng model không phải điều kiện hoàn thành chặng 7.
- Loại hai model 3B nếu cả W4 lẫn kênh DDR thứ hai đều không khả thi.
- Trước khi chốt kiến trúc lõi mở rộng, lượng tử hóa bằng phần mềm để xác định model nào chốt được numerical contract và model nào dùng được W4.

**Lý do:** Các model này có luồng tính toán gần giống nhau, nên có thể dùng chung phần lớn phần cứng. Theo ước tính, decode bị giới hạn bởi băng thông DDR, nên lõi dùng chung gần như không chậm hơn lõi dành riêng cho một model. Trọng số W8 của model 3B chiếm khoảng 3 GiB, vượt 2 GiB của kênh DDR đang cấp cho TinyLLM.

**Giới hạn:**

- Đây là hướng phát triển, chưa phải xác nhận lõi hỗ trợ các model trên. Chưa chốt kích thước mảng, buffer, context tối đa và số học của lõi mở rộng.
- Mới có kết quả chất lượng lượng tử hóa cho SmolLM2-135M. Ngưỡng chất lượng của các model còn lại phải được cố định trước khi chấm.
- Qwen2.5-1.5B cần thêm bias cho Q/K/V. SmolLM3-3B có một số layer không dùng RoPE.
- Kênh DDR thứ hai thay đổi các giả định [S1 và S5](design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống), nên cần kiến trúc sư SoC duyệt.
