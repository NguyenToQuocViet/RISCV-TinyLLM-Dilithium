# Kế hoạch sơ bộ TinyLLM: từ bản chạy chuẩn FP32 đến VCU118

## Mục tiêu và phạm vi

Theo [PROJECT.md](PROJECT.md), mục tiêu đầu tiên là chạy **đầy đủ SmolLM2-135M bằng RTL trên VCU118**, gồm xử lý prompt ban đầu (prefill) và từng lượt sinh token tiếp theo (decode). Sau khi nền tảng này đạt yêu cầu, tiếp tục với model SmolLM lớn hơn và cân nhắc họ Llama nếu còn thời gian.

Cần chọn đồng thời **quy tắc số học (numerical contract)** và cách tổ chức phần cứng. Mục tiêu là chạy nhanh hoặc dùng ít tài nguyên trong giới hạn cho phép, đồng thời giữ chất lượng model trong mức đã thống nhất.

```text
Cố định nguồn model → Chạy bằng FP32 để lấy kết quả chuẩn
                              ↓
   Thử fake-quant → Contract số học: biểu diễn, độ rộng bit, phép tính nền
                              ↓
        Chốt ranh giới lõi và giả định hệ thống với SoC
                              ↓
        Đặc tả thiết kế chi tiết ↔ Chọn thuật toán phi tuyến, cập nhật contract
        Golden số học từng khối  ↔ RTL đại diện để đo timing
                              ↓
   Chốt đặc tả và contract → Ghép golden toàn model → Xác nhận heldout
                              ↓
               Viết RTL đầy đủ và kiểm tra
                              ↓
               Ghép TinyLLM với phần mềm và SoC
                              ↓
               Tạo bitstream và chạy demo trên VCU118
```

Contract được chốt theo từng phần ([D03](DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế)). Đặc tả hoàn chỉnh đi trước RTL đầy đủ; chỉ những khối thỏa điều kiện ngoại lệ mới được viết RTL sớm hơn ([D04](DECISIONS.md#d04-hoàn-thành-đặc-tả-thiết-kế-trước-khi-viết-rtl-đầy-đủ)). Golden model kiểm tra đúng đắn số học, không mô phỏng phần cứng ([D05](DECISIONS.md#d05-golden-model-ở-mức-số-học)).

## Các chặng thực hiện

### 1. Cố định nguồn model và tạo bản chạy chuẩn FP32

**Công việc:**

- Dùng [SmolLM2-135M tại phiên bản `93efa2f097d58c2a74874c7e644dbc9b0cee75a2`](https://huggingface.co/HuggingFaceTB/SmolLM2-135M/tree/93efa2f097d58c2a74874c7e644dbc9b0cee75a2), bản **base**. Lấy `config.json`, `model.safetensors` và tokenizer từ cùng phiên bản.
- Dùng thư viện Python Transformers của Hugging Face để nạp và chạy chính model đó bằng FP32. Đặt model ở chế độ dùng cho suy luận và giữ bản này nguyên gốc để đối chiếu. Trọng số nguồn là BF16; chuyển sang FP32 để tính toán không làm bộ trọng số gốc chính xác hơn.
- Ghi lại phiên bản thư viện, cách chạy và token đầu vào để có thể chạy lại cùng phép kiểm tra.
- Chọn và ghi mức chênh lệch FP32 được chấp nhận khi so hai cách chạy.
- Kiểm tra cách dùng KV cache trên một chuỗi token cố định: so logits tại cùng vị trí khi đưa cả chuỗi vào model trong một lần với khi đưa đoạn đầu vào trước, rồi đưa từng token còn lại cùng KV cache. Thử các độ dài chuỗi khác nhau trong phạm vi hỗ trợ.
- Lưu bộ đầu vào và kết quả chuẩn cố định để dùng lại sau mỗi lần sửa mã.

**Tiêu chí hoàn thành:**

- Xác định được chính xác phiên bản model, tokenizer và thư viện đã dùng.
- Chạy lại được kết quả FP32 cho xử lý prompt (prefill) và từng lượt decode bằng KV cache.
- Logits tại cùng vị trí của hai cách chạy chuỗi token khớp nhau trong mức chênh lệch đã chọn.

### 2. Thống nhất cách đánh giá và thử lượng tử hóa

**Công việc:**

- Chia dữ liệu thành ba tập riêng: tập để tính tham số lượng tử hóa, tập để so và chọn phương án, tập để kiểm tra phương án cuối cùng. Lưu token đầu vào, cách lấy đoạn văn bản, giá trị khởi tạo bộ sinh số ngẫu nhiên (seed) và phiên bản dữ liệu.
- Thống nhất cách đo chất lượng, **mức giảm chất lượng cho phép** và phạm vi độ dài chuỗi trước khi so các phương án.
- Khảo sát sơ bộ nhu cầu bộ nhớ, tính toán và băng thông; xác định các giả định phần cứng và ngân sách sơ bộ để sàng lọc ứng viên. Mục tiêu tốc độ và ngân sách chi tiết được tinh chỉnh ở chặng 4.
- Chèn fake-quant có sẵn của PyTorch vào bản thí nghiệm dựa trên cùng model Transformers chạy FP32. Giữ nguyên kiến trúc và nguồn trọng số; dùng các phép tính gốc giữa các bước fake-quant.
- Với mỗi phương án, ghi rõ vị trí lượng tử hóa, số bit, miền giá trị, cách chia scale và zero-point. Dùng tập calibration để tính tham số; cố định các tham số lượng tử hóa tĩnh trước khi đánh giá.
- Khảo sát độ nhạy tại các điểm cần thiết để xây dựng và điều chỉnh các cấu hình kết hợp. Đánh giá chất lượng toàn model cho từng cấu hình kết hợp trên cùng tập chọn phương án.
- Đánh giá khả năng dự đoán văn bản bằng PPL (thấp hơn là tốt hơn) và điểm trên các bài kiểm tra đã chọn. Dùng thêm tỷ lệ chọn cùng token với FP32, độ lệch phân bố dự đoán (KL) và văn bản sinh ra để tìm nguyên nhân sai khác.
- Đánh giá cả prefill, decode dùng KV cache, token sinh đầu tiên và các độ dài chuỗi trong phạm vi đã chọn. Khi so sai số với FP32, dùng cùng token đầu vào.
- Nếu chất lượng chưa đạt, điều chỉnh số bit, cách chọn scale hoặc áp dụng hiệu chỉnh lượng tử hóa rồi đánh giá lại cấu hình kết hợp.
- Chọn một cấu hình lượng tử hóa nền (baseline) đạt ngưỡng chất lượng và một số ít ứng viên có lợi ích phần cứng dự kiến, xét cả dung lượng scale và thông tin đi kèm, để kiểm tra ở chặng 3–4.

**Tiêu chí hoàn thành:**

- Đủ điều kiện chuyển sang chặng 3–4 khi có cấu hình nền và danh sách ngắn ứng viên fake-quant kết hợp đạt ngưỡng chất lượng, kèm cấu hình đầy đủ, dung lượng dữ liệu dự kiến và kết quả có thể chạy lại; không yêu cầu tìm phương án tối ưu toàn cục.
- Tắt fake-quant cho kết quả khớp bản Transformers gốc theo mức chênh lệch đã chọn ở chặng 1.
- Đã kiểm tra chất lượng cho prefill và decode trong phạm vi hỗ trợ.
- Tập kiểm tra cuối chưa được dùng để chọn phương án; chỉ dùng để xác nhận sau khi chốt.

### 3. Xác định contract số học: biểu diễn, độ rộng bit và phép tính nền

Chặng này chốt phần contract mà mọi khối phần cứng dựa vào. Thuật toán phi tuyến ở chặng này là tạm thời; thuật toán chính thức được chọn ở chặng 4 theo [D03](DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế). Chặng này tạo phiên bản v1 của [numerical contract](design/numerical_contract.md). Kết quả chọn v1 được ghi ở [phụ lục A](design/numerical_contract.md#phụ-lục-a-mốc-đối-chiếu-v1).

**Công việc:**

1. **Xác định các biên dữ liệu.** Từ cấu hình và qparams chặng 2, điền bảng biểu diễn trọng số, activation, residual, KV, attention, RoPE, norm, LUT và logits trong contract. Xác định đầu vào/đầu ra của các khối phi tuyến ngay từ bước này.
2. **Định nghĩa và kiểm tra các phép tính nền.** Hoàn thiện MAC, smoothing/requantization và chuyển scale: độ rộng tích/accumulator, thứ tự cộng, hệ số nhân/dịch, rounding, saturation và overflow. Chuẩn bị W số nguyên và hệ số cần dùng; viết bản số nguyên cùng oracle độc lập cho các phép này. Đầu ra là primitive đã kiểm tra và quy tắc đủ rõ để tái hiện từng bit.
3. **Chọn thuật toán phi tuyến tạm thời.** Chọn thuật toán số nguyên cho RMSNorm, RoPE, Softmax và SiLU đủ để chạy và đánh giá contract toàn model. Ghi từng bước số nguyên, bảng tra/hệ số, độ rộng và scale; bao gồm số âm, half-step, cực trị, mask, cache và giới hạn độ dài chuỗi.
4. **Hiện thực runtime contract.** Chạy toàn model trên mã nguyên theo contract, gồm embedding và LM head dùng chung một bộ trọng số, prefill, decode và KV cache, từ bộ mã W, hệ số và LUT đã xuất. Runtime này dùng để chấm chất lượng mỗi phiên bản contract.
5. **Hoàn thiện định dạng trao đổi.** Chốt cách biểu diễn/lưu trọng số, scale, hệ số và LUT; kiểm tra lưu/nạp. Không tạo hai bản trọng số embedding/head ngoài quy tắc đã ghi. Định dạng đóng gói cho phần cứng được suy ra từ định dạng này ở chặng 4.
6. **Đánh giá toàn model.** Dùng lại protocol và scorer của chặng 2 để so FP32, fake-quant và runtime contract trên selection, gồm PPL, PIQA, prefill, token đầu tiên và hai regime decode. Ghi chất lượng, các sai khác cần điều tra và kết quả có thể chạy lại; không dùng heldout ([D06](DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế)).

**Tiêu chí hoàn thành:**

- Biểu diễn, độ rộng bit, scale và các phép tính nền đủ rõ để hai cách viết độc lập cho kết quả giống nhau tới từng bit.
- Runtime contract chạy được prefill và decode, đạt quality gate trên selection.
- Thuật toán phi tuyến được ghi rõ là tạm thời, không được coi là kiến trúc phần cứng đã chốt.

### 4. Đặc tả thiết kế chi tiết và golden số học

Đặc tả mô tả lõi tính toán của accelerator, từ embedding lookup tới chọn token và gồm cả bộ điều phối, đủ chi tiết để viết golden số học và RTL mà không phải đoán. Đặc tả được xây dần từ đầu; chỉ các phần có trạng thái đã chốt là nội dung đã quyết. Contract được cập nhật trong chặng này khi chốt thuật toán phi tuyến. Sườn đặc tả nằm tại [compute_core_spec_outline.md](notes/compute_core_spec_outline.md); đặc tả được viết tại [design/compute_core/](design/compute_core/README.md), mỗi phần một file. Phần vỏ `tinyllm_top` và tích hợp SoC được làm ở chặng 7, trong khuôn khổ ranh giới lõi chốt ở chặng này.

**Công việc:**

- **Ranh giới lõi và giả định hệ thống (làm trước).** Theo phần 0 của sườn đặc tả, chốt:
  - Phạm vi và giao diện của lõi; mức tự chủ của bộ điều phối; ngữ nghĩa lệnh và KV; dữ liệu xuất ra cho gỡ lỗi; phạm vi tham số hóa; quy ước RTL chung.
  - Từ khảo sát sơ bộ ở chặng 2: mục tiêu tốc độ, clock, ngân sách DSP/URAM/BRAM, số kênh DDR dành cho TinyLLM, phân bố trên các SLR và các miền clock.
  - Thống nhất các giả định hệ thống và giao diện dùng chung với kiến trúc sư SoC. Đại lượng chưa đo được thì chốt theo khoảng và đưa thành tham số. Lõi phải tính đúng với mọi độ trễ và băng thông bộ nhớ; chỉ hiệu năng được phụ thuộc vào chúng.
- **Kiểm tra timing bằng RTL đại diện.** Viết một nhóm PE có drain/requant và các khối phi tuyến chính, kiểm tra clock mục tiêu sau place-and-route. Có thể dùng RTL đại diện này để dựng sớm một lát cắt đầu–cuối mỏng (phần vỏ tối thiểu, lõi giả, mô hình bus và DDR) nhằm kiểm tra ranh giới lõi trước khi có lõi thật. RTL đại diện phục vụ đo, không bắt buộc giữ lại. Băng thông và độ trễ DDR dùng khoảng giả định S2 ở phần 0, không đo riêng trên board.
- **Datapath và matmul engine.** Cách chia phép nhân ma trận/vector thành tile; ánh xạ Linear, QK, PV và LM head cho prefill và decode; tile lẻ, mask và causal skip; lịch dùng lại khối tính toán qua 30 layer.
- **Bộ nhớ và dữ liệu.**
  - Phân cấp DDR → bộ đệm nạp trước → bộ nhớ nội bộ → thanh ghi.
  - Layout của trọng số, activation, KV cache và hệ số trong DDR và trên chip; chuyển vị và sinh địa chỉ.
  - Embedding và LM head dùng chung trọng số.
  - Dung lượng của từng bộ nhớ.
- **Lịch thực thi.**
  - Thứ tự vòng lặp của prefill và decode.
  - Thứ tự tính các ma trận và hàm phi tuyến.
  - Chỗ gộp phép và các điểm chắn (barrier) giữa nhân ma trận và phi tuyến, nhằm giảm đọc/ghi bộ nhớ.
  - Phụ thuộc dữ liệu, ví dụ K/V của token hiện tại vào cache trước khi QK đọc.
- **DMA.** Các luồng đọc/ghi của lõi, phân xử, số yêu cầu chờ, bộ đệm nạp trước và xử lý lỗi phản hồi, đi qua cổng bộ nhớ trừu tượng đã chốt ở phần 0. Chi tiết giao diện SoC (AXI, thanh ghi, ngắt, memory map, nạp trọng số) thuộc chặng 7.
- **Bộ điều phối.**
  - Cách điều khiển toàn bộ suy luận và định dạng lệnh/descriptor, theo mức tự chủ đã chốt ở phần 0.
  - Kích thước model là dữ liệu cấu hình, ưu tiên hoàn thành SmolLM2-135M trước.
  - Quy ước giao diện chung giữa các khối: handshake, cấu hình, báo xong, báo lỗi.
- **Hệ số, LUT và đóng gói.** Định dạng đóng gói phần cứng suy ra từ định dạng trao đổi của contract; công cụ đóng gói có version. Quyết định nạp hệ số/LUT sẵn trên chip hay stream theo layer.
- **Khối phi tuyến.** Theo D03, chọn thuật toán và kiến trúc phù hợp với thiết kế xung quanh. Sàng lọc có thể dùng fake-quant. Phương án được chọn được cập nhật vào contract và chấm bằng runtime contract trên selection.
- **Golden số học.** Khi một khối đã chốt thuật toán, viết golden của khối đó theo [D05](DECISIONS.md#d05-golden-model-ở-mức-số-học) và kiểm tra với oracle độc lập.
- **Quan sát và gỡ lỗi.** Xác định điểm lấy dữ liệu, bộ đếm hiệu năng và cách đối chiếu từng đầu ra với golden theo D05, kể cả khi gộp phép làm mất tensor trung gian.
- **Kiểm tra ngân sách khi thiết kế.** Đối chiếu số DSP và dung lượng bộ nhớ suy ra từ cấu trúc với ngân sách ở phần 0, kể cả bộ đệm, hệ số, bảng tra và phần chuyển đổi số. Nếu chất lượng chưa đạt hoặc vượt ngân sách, điều chỉnh thiết kế hoặc contract và chạy lại các kiểm chứng bị ảnh hưởng.

**Tiêu chí hoàn thành:**

- Đặc tả mô tả đủ các khối, kết nối, bộ nhớ, pipeline, lịch thực thi và điều khiển để viết RTL không phải đoán. Giao diện giữa các khối đã thống nhất; ranh giới lõi và giả định hệ thống ở phần 0 đã được kiến trúc sư SoC chấp nhận.
- Cấu trúc đã chọn phù hợp với ngân sách DSP và bộ nhớ. Có kết quả kiểm tra xung nhịp của nhóm PE và các khối phi tuyến trên RTL đại diện.
- Mọi khối tính toán có golden số học. Golden toàn model ghép từ các khối khớp chính xác từng phần tử mã số nguyên với [runtime tham chiếu](../quantize/ptq/contract/runtime.py) tại các biên tensor theo `config.formats` và ở đầu ra model. Đối chiếu cả prefill và decode với cùng token đầu vào, vị trí, trạng thái KV cache và bộ tham số v2.0.
- Phiên bản contract được chọn để viết RTL đầy đủ đạt quality gate trên selection, sau đó được xác nhận một lần trên heldout theo D06.
- Kết quả timing của RTL đại diện được ghi đúng mức: vẫn cần kiểm tra sau place-and-route của toàn thiết kế ở chặng 8.

### 5. Viết RTL và kiểm tra từng khối

RTL đầy đủ bắt đầu sau khi chốt đặc tả. Khối thỏa điều kiện ngoại lệ của [D04](DECISIONS.md#d04-hoàn-thành-đặc-tả-thiết-kế-trước-khi-viết-rtl-đầy-đủ) có thể được viết trong chặng 4.

**Công việc:**

- **Kế hoạch kiểm chứng RTL.** Lập trước khi kiểm tra RTL, riêng ngoài đặc tả, theo phạm vi chặng 5–6. Xác định môi trường mô phỏng, dữ liệu kiểm tra, điểm so khớp và tiêu chí đạt cho từng khối và toàn lõi. Lập danh sách assertion cho bắt tay valid/ready, tràn hoặc cạn bộ đệm và từng cận số học ở phần 2 và 6. Mỗi assertion số học trỏ về nơi định nghĩa cận trong đặc tả.
- Viết các khối tính toán theo đặc tả: nhân-cộng và chuyển cách biểu diễn số, embedding, RMSNorm, Q/K/V, RoPE, GQA/attention/softmax, KV cache, FFN/SiLU, cộng residual, chuẩn hóa cuối, LM head và chọn token; cùng DMA, bộ nhớ và bộ điều phối.
- Viết mã kiểm tra (testbench) trong `tb/`; so khớp từng bit với golden số học tại đầu ra từng khối.
- Chọn dữ liệu kiểm tra theo phần cứng, vì golden không biết tile: T = 1, T không chia hết cho kích thước tile, L quanh bội số kích thước khối key, L = 512, khối causal nằm trên đường chéo, decode ngay sau prefill.
- Kiểm tra cả lúc luồng dữ liệu phải chờ, lúc reset, phần tử attention bị che, giá trị bị giới hạn và địa chỉ ở biên vùng nhớ.
- Ghép thành một decoder layer, rồi thêm phần điều khiển để chạy đủ số layer.

**Tiêu chí hoàn thành:**

- Kế hoạch kiểm chứng RTL bao quát từng khối và toàn lõi.
- Các khối và một layer khớp golden số học tới từng bit.
- Bộ kiểm tra chạy lại đạt yêu cầu sau khi ghép hoặc sửa mã.
- Không còn lỗi đã biết trong việc truyền dữ liệu và điều khiển giữa các khối.

### 6. Ghép và kiểm tra toàn bộ TinyLLM

**Công việc:**

- Chạy đầy đủ từ prefill đến nhiều lượt decode, dùng trọng số và KV cache thật cùng cách chọn token đã thống nhất.
- So token, logits và các giá trị số nguyên quan sát được với golden số học toàn model.
- Kiểm tra nạp model, nhiều độ dài prompt, chuỗi gần giới hạn, token kết thúc (EOS), giới hạn số token sinh, reset và chạy lặp.
- Kiểm tra lệnh không hợp lệ tại giao diện lõi. Dùng mô hình bộ nhớ có độ trễ và băng thông thay đổi, dừng ngẫu nhiên và trả phản hồi lỗi.
- Đo thời gian prefill, tốc độ decode, lượng dữ liệu truyền và tài nguyên sử dụng. Đối chiếu với mục tiêu B0 và ngân sách S4 ở phần 0 trong cùng điều kiện. Ghi kết quả trong báo cáo kiểm tra toàn lõi.
- Nếu sửa quy tắc số học sau khi chốt, cập nhật phiên bản contract, golden và dữ liệu kiểm tra; đánh giá lại chất lượng trên selection, rồi xác nhận trên một tập heldout mới theo [D06](DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế) trước khi chốt lại. Không dùng heldout để chọn phương án.
- Với thay đổi microarchitecture giữ nguyên quy tắc số học, kiểm chứng RTL khớp golden hiện có.

**Tiêu chí hoàn thành:**

- Toàn bộ TinyLLM cho kết quả khớp golden số học theo quy tắc đã chốt.
- Có báo cáo kiểm tra, tốc độ và tài nguyên đủ để quyết định chuyển sang tích hợp SoC.

### 7. Chuẩn bị phần mềm và tích hợp vào SoC

Chặng này thiết kế phần vỏ `tinyllm_top` và làm các việc tích hợp, trong khuôn khổ ranh giới lõi đã chốt ở [phần 0 của đặc tả](design/compute_core/00-ranh-gioi.md). Nếu một mục tích hợp cần đổi ranh giới đó thì cập nhật phần 0 và đánh giá ảnh hưởng tới lõi. Thay đổi chạm tới giao diện giữa `tinyllm_top` và SoC phải được kiến trúc sư SoC chấp nhận lại; thay đổi chỉ nằm trong TinyLLM, ví dụ chuyển một khối giữa lõi và phần vỏ, do owner TinyLLM quyết.

**Công việc:**

- Thiết kế, viết RTL và kiểm tra phần vỏ `tinyllm_top` theo các mục tích hợp dưới đây.
- Hoàn thiện công cụ chạy trên máy tính để đóng gói trọng số, scale và bảng tra theo định dạng đóng gói trong đặc tả.
- Phối hợp với phần RISC-V để chuẩn bị phần mềm điều khiển, tokenizer/detokenizer, nạp dữ liệu và điều khiển các lượt prefill/decode.
- Kết nối TinyLLM với bộ nhớ, liên kết truyền dữ liệu (interconnect), clock/reset và ngắt qua giao diện đã thống nhất.
- Kiểm tra TinyLLM khi hoạt động cùng các phần khác của SoC.

**Các mục tích hợp cần quyết:**

| Mục | Thuộc về | Ghi chú và đề xuất hiện có |
| --- | --- | --- |
| CPU điều khiển TinyLLM bằng MMIO hay lệnh tùy biến (CI) | Giao diện dùng chung; kiến trúc sư quyết | Đề xuất MMIO. Mỗi lượt chỉ trao đổi vài chục lần đọc/ghi thanh ghi. Lõi RISC-V cơ sở không có phần mở rộng ISA. CI buộc TinyLLM theo timing của pipeline CPU. |
| Bản đồ thanh ghi, kiểu bus slave, địa chỉ trong memory map | Phần vỏ TinyLLM; memory map do kiến trúc sư | Các thanh ghi ánh xạ thẳng tới trường lệnh, trạng thái và bộ đếm của lõi. |
| Báo hoàn tất bằng ngắt hay hỏi vòng | Phần vỏ TinyLLM, RISC-V | Lõi RISC-V cơ sở chưa có ngắt, nên trước mắt hỏi vòng; vẫn đưa sẵn chân ngắt ra ngoài. |
| Trao đổi token với CPU | Phần vỏ TinyLLM | Đề xuất qua bộ đệm trên chip trong phần vỏ, CPU đọc/ghi bằng MMIO, không đi qua DDR. Như vậy không có vấn đề nhất quán dữ liệu, kể cả khi CPU có cache về sau. |
| Cổng DDR: chuyển mỗi yêu cầu đã chia tại lõi thành một burst AXI, CDC khi cần | Phần vỏ TinyLLM | Theo số cổng, độ rộng và số yêu cầu chờ ở phần 0. |
| Interconnect, phân xử, instance MIG, clock/reset hệ thống | SoC; kiến trúc sư | Phải giữ đúng kênh và băng thông đã cam kết ở phần 0. |
| Đường nạp trọng số từ máy tính vào DDR | SoC, board | DDR mất dữ liệu khi tắt nguồn. Riêng 128,25 MiB trọng số qua UART 115200 baud đã mất hơn 3 giờ mỗi lần, nên cần đường nhanh hơn. Bố trí dữ liệu trong DDR do đặc tả lõi quy định. |
| Firmware: tokenizer, gửi lệnh, vòng sinh token, điều kiện dừng, detokenizer, xuất kết quả | Phần mềm; phối hợp RISC-V | Theo phân chia ở [PROJECT §5](PROJECT.md#5-phân-chia-firmwarecpu-rv32i-và-rtl) và mức tự chủ của lõi ở phần 0. |
| Luồng demo chung với Dilithium | Dự án | Đi qua CPU và bộ nhớ, không chạm lõi; cần định nghĩa luồng demo. |

Mục thuộc giao diện dùng chung, sau khi được chấp nhận, được ghi tại `docs/architecture/` hoặc `docs/decisions/` ở gốc repository theo [PROJECT_MANAGEMENT](../../../docs/PROJECT_MANAGEMENT.md); bảng trên chỉ để theo dõi.

**Tiêu chí hoàn thành:**

- Có bài kiểm tra SoC từ prompt hoặc token đầu vào đến token đầu ra.
- Dữ liệu truyền và lệnh điều khiển đúng giao diện, kết quả đúng quy tắc số học.
- Mọi mục tích hợp ở bảng trên đã được quyết và ghi vào tài liệu tương ứng.
- Không còn lỗi tích hợp ngăn việc chạy demo.

### 8. Triển khai, đo và chạy demo trên VCU118

**Công việc:**

- Chạy synthesis và place-and-route; kiểm tra mạch đáp ứng clock đã đặt, đủ tài nguyên và đủ bộ nhớ. Xác nhận trên FPGA đích timing của OS-G và các khối phi tuyến đã thử trên KU5P ở chặng 4.
- Tạo bitstream và nạp lên board.
- Chạy lại bộ đầu vào chuẩn và demo sinh văn bản với model/tokenizer đã cố định phiên bản.
- So kết quả board với golden số học; đo thời gian chạy, tốc độ xử lý token và tài nguyên sử dụng. Đo điện năng nếu có phương pháp đáng tin cậy.
- Lưu phiên bản công cụ, các ràng buộc thiết kế, bitstream, log và kết quả để có thể chạy lại và đối chiếu.

**Tiêu chí hoàn thành:**

- SoC tích hợp chạy được prefill và decode trên VCU118, cho kết quả đúng theo quy tắc đã chốt.
- Mạch đáp ứng clock và các yêu cầu đã thống nhất.
- Có demo và số liệu đo thực tế.

## Tiến độ và công việc còn lại

Cập nhật ngày 2026-12-15. Chặng 1–3 đã có [mốc FP32](../quantize/reports/ptq_stage1.md), [kiểm tra hiệu chỉnh](../quantize/reports/ptq_stage2.md), [danh sách ứng viên](../quantize/reports/ptq_stage3.md) và [quy tắc số học nền](design/numerical_contract.md#phụ-lục-a-mốc-đối-chiếu-v1).

**Đã hoàn thành chặng 4.** Đã chốt và hoàn thành rà soát kỹ [đặc tả nội bộ](DECISIONS.md#d07-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm). Nếu phát hiện vấn đề khi hiện thực RTL hoặc kiểm thử, cập nhật các phần đặc tả liên quan. Đã đóng băng [số học v2.0](design/numerical_contract.md#144-kết-quả-v20-trên-selection). Kiến trúc sư SoC đã duyệt các giả định S1–S6. Thử nghiệm timing của [OS-G](../rtl/exp_osg_timing/README.md) và [các khối phi tuyến](../rtl/exp_nonlinear_timing/README.md) trên KU5P đã hoàn thành.

- [Golden từng khối](../tb/golden/blocks.py) đã được ghép thành golden toàn model. Đối chiếu đạt ở cả 453 biên tensor và đầu ra khi prefill và decode. Các ca chạy nằm trong [hồ sơ kiểm chứng phần mềm](verification/stage4_software.md#đối-chiếu-mã-số-nguyên).
- v2.0 đạt các ngưỡng trong lần [xác nhận trên heldout hiện tại](verification/stage4_software.md#heldout-theo-d06) theo [D06](DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế). Hồ sơ ghi rõ ngưỡng PIQA và giao thức KV64.

**Chặng tiếp theo là chặng 5.** Các chặng 5–8 còn gồm kế hoạch kiểm chứng (kèm kiểm tra độ trễ các đường và dung lượng FIFO theo lịch), RTL và kiểm tra từng khối, ghép và kiểm tra toàn lõi, tích hợp phần vỏ với phần mềm và SoC, rồi triển khai và đo trên VCU118. Nghiên cứu, đối chứng với baseline và lấy số đo cho paper được xét sau khi có lõi tính toán hoàn chỉnh, theo [D08](DECISIONS.md#d08-nghiên-cứu-và-lấy-số-đo-cho-paper-sau-khi-có-lõi-hoàn-chỉnh).
