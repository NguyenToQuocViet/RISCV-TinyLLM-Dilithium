---
title: "Sườn đặc tả lõi tính toán TinyLLM (SmolLM2-135M)"
date: 2026-11-28
---

# Mục đích và cách dùng

- Sườn này liệt kê mọi nội dung mà đặc tả lõi tính toán phải có để viết RTL không phải đoán. Khi mọi mục đã có giá trị đã quyết, hoặc là tham số kèm khoảng hợp lệ đã kiểm chứng, đặc tả đủ điều kiện cho [chặng 5 của PLAN](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối).
- Đây là **sườn, chưa phải đặc tả**. Giá trị ghi ở đây là đề xuất hoặc trỏ tới nguồn hiện có, không phải quyết định. Đặc tả được viết tại [design/compute_core/](../design/compute_core/README.md), mỗi phần ở đây ứng với một file cùng số; sườn là danh sách câu hỏi mà file đó phải trả lời.
- **Phần 0 chốt trước.** Một phần trong số 1–13 chỉ đi vào chi tiết khi các mục phần 0 mà nó phụ thuộc đã chốt.
- Phần vỏ `tinyllm_top`, tích hợp SoC và firmware không thuộc đặc tả này; các mục của chúng được theo dõi ở [PLAN chặng 7](../PLAN.md#7-chuẩn-bị-phần-mềm-và-tích-hợp-vào-soc).

Nguồn được trích: *contract §x* là [numerical contract v1](../design/numerical_contract_v1.md); *OS-G* là [os_g_matmul_engine.md](os_g_matmul_engine.md); *dataflow* là [os_g_dataflow.md](os_g_dataflow.md); D0x là [DECISIONS.md](../DECISIONS.md).

# Phần 0. Ranh giới lõi và các mục chốt trước

## 0.1. Phạm vi lõi

**Trong lõi:** embedding lookup; 30 decoder layer (RMSNorm, Q/K/V, RoPE, ghi và đọc KV cache, QK, softmax, PV, O, residual, RMSNorm, gate/up, SiLU, nhân hai nhánh, down, residual); final RMSNorm; LM head; greedy argmax. Về phần cứng, lõi gồm matmul engine OS-G, khối hậu xử lý, bộ nhớ trên chip (có KV cache), bộ máy DMA phát yêu cầu đọc/ghi và bộ điều phối.

**Ngoài lõi:** bus giao tiếp CPU và bản đồ thanh ghi, giao thức AXI, CDC, ngắt, interconnect, MIG, nạp trọng số vào DDR, firmware, tokenizer.

Phải xác định:

- Danh sách trên được chấp nhận, kể cả các trường hợp ở biên.
- Lõi phát yêu cầu bộ nhớ dạng trừu tượng (địa chỉ, độ dài) và để phần vỏ chia thành burst AXI hợp lệ, hay tự phát burst AXI. Đề xuất: dạng trừu tượng, để lõi không phụ thuộc giao thức bus.

## 0.2. Giao diện của lõi

Lõi chỉ có bốn giao diện, cộng xung nhịp và reset. Mọi chi tiết giao thức SoC nằm ở phần vỏ.

**Lệnh và cấu hình**

- Các trường của lệnh: địa chỉ gốc của bảng mô tả model (mục 3.1), $T$, $L_{prev}$, giữ hay xóa KV, chế độ chạy, số token tối đa, token EOS, chế độ gỡ lỗi, địa chỉ vùng ghi dump/logits.
- Cách nhận lệnh: bắt tay valid/ready; độ sâu hàng đợi lệnh; hành vi khi có lệnh mới lúc đang bận.
- Kiểm tra hợp lệ tối thiểu: $T \ge 1$, $L_{prev} + T \le 512$ (contract §5).
- Đề xuất: một lệnh là một lượt tính cho $T$ token bắt đầu từ vị trí $L_{prev}$. Prefill có $T$ bằng độ dài prompt, decode có $T = 1$.

**Token vào và ra**

- Token vào: luồng unsigned 16 bit (contract §5), đúng $T$ phần tử theo thứ tự vị trí; hay lõi tự đọc từ một địa chỉ bộ nhớ.
- Token ra: argmax của token cuối mỗi lượt; ở chế độ tự sinh (B1) thì là từng token được sinh.
- Đề xuất: luồng valid/ready; phần vỏ nối luồng này với bộ đệm token trên chip mà CPU đọc/ghi.

**Cổng bộ nhớ**

- Số cổng (theo S1), độ rộng dữ liệu, độ rộng địa chỉ byte (theo S6).
- Yêu cầu đọc: địa chỉ, độ dài, căn lề tối thiểu, độ dài tối đa; dữ liệu trả về theo thứ tự hay kèm nhãn; cách báo lỗi phản hồi.
- Yêu cầu ghi (dump, logits): các trường như trên, mặt nạ byte nếu cần, xác nhận đã ghi xong.
- Số yêu cầu được phép chờ cùng lúc; quy tắc giữ chỗ trong bộ đệm trước khi phát yêu cầu.
- Quy tắc bắt buộc: **lõi phải tính đúng với mọi độ trễ và mọi khoảng dừng của luồng dữ liệu**; chỉ hiệu năng được phép phụ thuộc vào băng thông.

**Trạng thái, lỗi và quan sát**

- Tín hiệu bận/xong (xung hay mức), mã lỗi kèm vị trí lỗi (layer, phép), token cuối, bộ đếm hiệu năng (phần 11), cổng đọc phục vụ gỡ lỗi.

**Xung nhịp và reset**

- Lõi chỉ có một miền xung nhịp; mọi CDC nằm ở phần vỏ.
- Kiểu reset: đồng bộ hay không đồng bộ, mức tích cực. Lõi RISC-V dùng `rst_n` đồng bộ, tích cực thấp; dự án chưa có hợp đồng clock/reset.
- Trạng thái sau reset: URAM không được reset, nên KV được coi là rỗng thông qua cache length = 0.
- Tắt hàng không dùng khi decode (OS-G): dùng clock enable hay gating trên đường xung nhịp.

## 0.3. Giả định hệ thống cần kiến trúc sư SoC chốt

| # | Mục | Ảnh hưởng tới lõi | Hiện có / đề xuất | Cách chốt |
|---|---|---|---|---|
| S1 | Số kênh DDR4 dành cho TinyLLM; dùng riêng hay chung với CPU, Dilithium, bộ nạp | Số cổng và số luồng DMA, chia trọng số giữa các kênh trong layout, $G$, bộ đệm nạp trước | OS-G: 1 kênh ≈ 8,24 ms/token, 2 kênh ≈ 4,12 ms/token. Đề xuất: ít nhất một kênh dùng riêng | Kiến trúc sư |
| S2 | Băng thông duy trì và độ trễ đọc thực | Độ sâu bộ đệm; số byte đang chờ trả về = băng thông × độ trễ | OS-G giả định 85% của 19,2 GB/s | Đo trên VCU118 (PLAN chặng 4) |
| S3 | Xung nhịp lõi; quan hệ với xung nhịp giao diện MIG và xung nhịp CPU | Số byte mỗi chu kỳ lõi $B$, độ rộng cổng ghi bộ đệm, độ sâu pipeline | OS-G: mục tiêu 250 MHz. Độ rộng và xung nhịp giao diện MIG lấy theo cấu hình thực | Kiến trúc sư; timing của RTL đại diện |
| S4 | Ngân sách DSP, URAM, BRAM, LUT, FF; SLR nào chứa bank DDR | $M$, dung lượng bộ nhớ, có giữ LM head trên chip không, cách cắt mảng qua ranh giới SLR | OS-G mục "Kích thước khởi đầu" | Kiến trúc sư |
| S5 | Chỗ đặt code/dữ liệu của CPU và bảng tokenizer | CPU không có cache: đặt trên kênh DDR của TinyLLM thì tranh băng thông S1; đặt ở BRAM thì tranh ngân sách S4 | Đề xuất: không đặt trên kênh DDR của TinyLLM | Kiến trúc sư, owner RISC-V |
| S6 | Không gian địa chỉ mà TinyLLM truy cập | Độ rộng địa chỉ của cổng bộ nhớ | Trọng số 128,25 MiB cộng hệ số (contract §13); CPU không cần thấy vùng này | Kiến trúc sư |

## 0.4. Quyết định ranh giới do TinyLLM chốt

| # | Mục | Ảnh hưởng tới lõi | Hiện có / đề xuất |
|---|---|---|---|
| B0 | Mục tiêu hiệu năng: ms/token khi decode, thời gian prefill ở $T = 512$ | Chọn $M$, $G$, kênh DDR | Lấy theo S1–S4 |
| B1 | Mức tự chủ của lõi | Bộ điều phối; đường đưa token từ argmax quay lại embedding | Đề xuất: một lệnh chạy trọn một lượt, từ embedding tới argmax. Chế độ tự sinh $N$ token tới EOS là tùy chọn; nếu chọn thì phải sửa phân chia ở [PROJECT §5](../PROJECT.md#5-phân-chia-firmwarecpu-rv32i-và-rtl), nơi firmware đang điều khiển vòng sinh |
| B2 | Ngữ nghĩa lệnh và KV | Bộ điều phối, KV cache, kiểm tra lỗi | KV giữ lại giữa các lệnh; lõi từ chối $L_{prev} + T > 512$. Còn mở: có cho prefill chia đoạn không ($L_{prev} > 0$, $T > 1$; contract §5 cho phép) |
| B3 | Chính sách chọn token | Dữ liệu lõi xuất ra | Greedy argmax, hòa thì chọn ID nhỏ nhất (contract §11). Muốn lấy mẫu kiểu khác thì lõi phải xuất logits |
| B4 | Dữ liệu xuất ngoài token | Cổng ghi, các điểm dump trong lịch chạy | Logits của token cuối, dump tensor theo tên boundary, bộ đếm. Cần để so kết quả trên board với golden (PLAN chặng 8) |
| B5 | Phạm vi tham số hóa | Kích thước bộ nhớ, độ rộng accumulator và địa chỉ | Đích: 135M, mở rộng sang 360M. Theo config Hugging Face (cần đối chiếu): 360M có KV ở 512 token ≈ 10 MiB, vừa URAM; 1.7B có 32 head KV, KV ≈ 48 MiB, không vừa 33,75 MiB URAM, và down có 8192 phép cộng, cận tổng $8192 \cdot 262144 = 2^{31}$ vượt INT32 |
| B6 | Bảng mô tả model trong DDR | DMA, bộ điều phối | Đề xuất: CPU chỉ đưa địa chỉ gốc; lõi tự đọc kích thước và địa chỉ từng tensor (mục 3.1) |
| B7 | Báo lỗi và dừng | Bộ điều phối, DMA | Danh sách lỗi: cấu hình sai, lỗi phản hồi bộ nhớ, vượt context. Lõi dừng và giữ mã lỗi tới khi được xóa |

## 0.5. Quy ước RTL chung

- Ngôn ngữ RTL, công cụ tổng hợp và mô phỏng, phiên bản công cụ.
- Reset (theo 0.2), bắt tay valid/ready: dữ liệu giữ ổn định khi valid = 1 và ready = 0.
- Little-endian (contract §12); thứ tự byte và phần tử trong một từ rộng.
- Cách đặt tên, package tham số, cách viết DSP48E2 (để công cụ tự suy ra hay khởi tạo trực tiếp).
- Cách viết assertion cho các cận overflow trong contract.

## 0.6. Điều kiện chốt phần 0

- Mọi mục từ 0.1 đến 0.5 có giá trị đã quyết hoặc khoảng hợp lệ. Đại lượng chưa đo được thì thành tham số kèm khoảng.
- Kiến trúc sư SoC chấp nhận 0.3 và các phần thuộc giao diện dùng chung (0.2, 0.5).
- Quyết định có ảnh hưởng lâu dài được ghi vào DECISIONS.md; quyết định thuộc giao diện dùng chung ghi theo [PROJECT_MANAGEMENT](../../../../docs/PROJECT_MANAGEMENT.md).

# Phần 1. Tổng quan kiến trúc lõi

Phải xác định:

- Sơ đồ khối, danh sách module và trách nhiệm từng module, các đường dữ liệu chính: activation, trọng số, KV, kết quả.
- Bảng tham số toàn cục: tham số lúc tổng hợp ($M$, $N$, $G$, kích thước model tối đa, độ sâu bộ đệm, số cổng bộ nhớ) và tham số lúc chạy (đọc từ bảng mô tả).
- Hiệu năng mục tiêu theo B0 và cấu hình S1–S4.
- Ý đồ bố trí: module nào nằm ở SLR nào, đường nào đi qua ranh giới SLR, thanh ghi đặt ở ranh giới.

Có sẵn: OS-G mục "Bức tranh tổng thể"; dataflow hình chuỗi phép của một layer.

# Phần 2. Số học

Phải xác định:

- Phiên bản contract và candidate áp dụng (hiện tại: v1, `combined_min_1pct_residual16_m16`).
- Bảng ánh xạ từ mỗi boundary trong `config.formats` sang module tạo ra và module nhận; độ rộng logic lớn nhất ở từng cổng datapath.
- Các phép tính nền dùng chung (RNE, `rshift_RNE`, saturation, requant theo cặp $M$, shift): cổng, độ rộng tích, số tầng pipeline, độ trễ, số bản sao theo throughput ở phần 6.
- Mọi chỗ phần cứng làm khác contract hiện hành, ví dụ softmax ghép $E$ và $1/S$ của OS-G: phải có phiên bản contract mới trước khi hiện thực (D05), chấm trên selection (D06).
- Accumulator: 48 bit trong DSP, 32 bit khi xả (contract §4.1); điều kiện phải mở rộng theo B5.
- Danh sách cận overflow cần assertion (contract §4.1, §6.1, §8).

Phụ thuộc: thuật toán phi tuyến chốt ở chặng 4 (D03).

# Phần 3. Dữ liệu và bộ nhớ

## 3.1. Bố trí trong DDR

Phải xác định:

- Bảng mô tả model: mã nhận dạng, phiên bản định dạng, phiên bản contract, kích thước model, địa chỉ tương đối và độ dài của từng tensor và bảng; các kiểm tra lõi thực hiện khi đọc bảng.
- Layout trọng số từng ma trận theo đúng thứ tự mảng tiêu thụ: tile 64 đầu ra, 4 nhóm khi decode, chia giữa các kênh nếu S1 là 2 kênh, căn lề, đệm 0.
- Embedding và LM head dùng chung một bản (contract §3, §11): layout phải phục vụ được cả đọc từng hàng (embedding) lẫn đọc luồng (LM head).
- Hệ số $M$/shift, gamma đã gộp, ROM RoPE, LUT softmax và RMSNorm, bảng PWL SiLU: layout theo layer.
- Vùng ghi dump/logits: layout, và ai cấp địa chỉ.
- Công cụ đóng gói trên host: có phiên bản, kiểm tra khớp với định dạng trao đổi ở contract §12.

Có sẵn: contract §12–13; OS-G mục "Chữ G và cơ chế đuổi kịp" (xếp trọng số theo thứ tự mảng dùng).

## 3.2. Bộ nhớ trên chip

Danh sách bộ nhớ và dung lượng suy ra từ bảng gộp phép ở mục 7.2: tensor nào được tính on-the-fly thì không cần bộ nhớ. Với mỗi bộ nhớ, phải xác định: mục đích; dung lượng (công thức, giá trị cho 135M và cho cấu hình tối đa ở B5); độ rộng và số cổng; cách chia bank; loại tài nguyên (URAM, BRAM, LUTRAM, FF); ai đọc, ai ghi và vào lúc nào; có đệm đôi không.

Danh sách tối thiểu:

- Bộ đệm nạp trước trọng số (OS-G mục "Kích thước khởi đầu").
- Bộ đệm activation: residual, input Linear A12 sau smoothing, Q, K/V mới trước khi ghi cache, context, gate/up, product. Dung lượng tăng theo $T$; ví dụ residual signed16 ở $T = 512$ cần 576 KiB. Phải chọn giữ cả $T$ token trên chip hay chia prefill thành đoạn (liên quan B2).
- KV cache: K lưu theo chiều trong từng khối 64 key, V lưu theo token (OS-G mục "Attention trên OS-G"); địa chỉ theo (layer, head KV, vị trí, chiều); ghi theo byte.
- Bộ đệm điểm QK của một khối hàng (để tìm max trước PV) và bộ đệm $E$.
- Hệ số và LUT: giữ sẵn trên chip hay đọc theo từng layer (PLAN chặng 4).
- Trạng thái argmax; logits nếu B4 yêu cầu.

## 3.3. Sinh địa chỉ

- Công thức địa chỉ cho từng luồng: trọng số, hàng embedding, hệ số, đọc/ghi KV, activation.
- Độ rộng bộ đếm và điều kiện biên.

## 3.4. Chuyển vị

Với mỗi chỗ thứ tự lưu khác thứ tự mảng dùng, phải xác định: làm trước trên host (lúc đóng gói) hay làm trên chip; nếu làm trên chip thì ở khối nào, cần bộ đệm bao nhiêu, cách chia bank để không xung đột.

| Dữ liệu | Thứ tự tạo ra hoặc lưu | Thứ tự mảng cần | Đề xuất |
|---|---|---|---|
| W decoder | Theo hàng `[out, in]` (contract §12) | Cạnh trên: mỗi chu kỳ 64 đầu ra của cùng một kênh vào | Làm trước trên host |
| K | Theo token, 64 chiều một lần (khi xả K) | QK: mỗi chu kỳ một chiều của 64 key | Chuyển vị lúc ghi cache, ghi theo byte (OS-G) |
| V | Theo token | PV: mỗi chu kỳ một token, 64 chiều | Không cần |
| Activation khi prefill (cả Q→QK, điểm→PV) | Mảng xả theo tile $M \times 64$ | Cạnh trái: mỗi hàng nhận vector của mình theo thời gian | Bộ đệm activation chia bank để ghi theo thứ tự xả, đọc theo thứ tự cấp |
| W embedding/LM head dùng chung | Một bản duy nhất (contract §3) | Embedding đọc một hàng 576 byte; LM head đọc theo tile | Chọn layout phục vụ LM head, tính chi phí đọc hàng embedding; không tạo bản thứ hai |

## 3.5. Các đường vận chuyển

Bảng mọi đường dữ liệu giữa DDR, bộ đệm nạp trước, bộ nhớ nội bộ, mảng và khối hậu xử lý. Mỗi đường ghi: nguồn, đích, độ rộng, băng thông cần ở prefill và ở decode, ai điều khiển.

- Bắt buộc có các đường: DDR → bộ đệm nạp trước → cạnh trên; KV cache → cạnh trên; bộ nhớ activation → bộ cấp cạnh trái; xả → hậu xử lý → bộ nhớ activation hoặc KV cache; DDR → hàng embedding; DDR → hệ số và LUT; đường ghi dump và logits.
- Ví dụ yêu cầu băng thông: khi decode QK, 4 nhóm đọc 4 khối key khác nhau, nên KV cache phải cấp 4 × 64 B/chu kỳ. Con số này quyết định cách chia bank URAM.

## 3.6. Tổng dung lượng

- Bảng ánh xạ các bộ nhớ ở 3.2 vào URAM/BRAM, so với ngân sách S4.

# Phần 4. Matmul engine OS-G

Phải xác định:

- $M$, $N$, $G$ và miền hợp lệ của chúng.
- PE: cấu hình DSP48E2 (cổng nào nhận W, cổng nào nhận A12/Q/$E$; mở rộng dấu hay mở rộng số 0; các thanh ghi pipeline; cách nạp lại accumulator khi bắt đầu tile mới); thanh ghi đệm để xả; các tín hiệu điều khiển trong PE.
- Bộ cấp cạnh trái (khối riêng): đọc bộ nhớ activation, chọn nguồn (A12, Q, $E$), mở rộng dấu hoặc số 0, tạo độ lệch thời gian giữa các hàng; các phép được gộp vào đường cấp (mục 7.2).
- Bộ cấp cạnh trên: chọn nguồn giữa bộ đệm nạp trước và KV cache cho từng nhóm.
- Truyền dữ liệu: độ lệch thời gian theo hàng và cột, cách cấp dữ liệu cạnh trái và cạnh trên, công tắc chọn nguồn trọng số cho từng nhóm, cách chuyển chế độ giữa các phép.
- Xả kết quả: thứ tự, độ rộng, số phần tử mỗi chu kỳ, chồng lấp với tile kế tiếp; mảng dừng thế nào khi khối hậu xử lý chưa nhận kịp.
- Ánh xạ từng phép (Linear, LM head, QK, PV) cho cả prefill và decode: thứ tự vòng lặp tile; chiều nào đi theo hàng, cột, thời gian; tile lẻ và mặt nạ; bỏ khối bị causal mask che; cộng 4 tổng PV khi decode.
- Ngưỡng $T$ để chọn chế độ prefill hay decode; prompt không dài hơn $M$ token vẫn bị DDR giới hạn (OS-G mục "Bẫy thường gặp").
- Cách tắt hàng không dùng (theo 0.2).
- Throughput và độ trễ mỗi tile; công thức số chu kỳ của từng phép.
- Giao diện với bộ nạp trước (cạnh trên), bộ cấp activation (cạnh trái) và khối hậu xử lý (xả).

Có sẵn: OS-G; dataflow.

# Phần 5. DMA và nạp trước

Phải xác định:

- Các luồng đọc: trọng số ($G$ luồng khi decode, 1 luồng khi prefill), hàng embedding, hệ số và LUT, bảng mô tả. Các luồng ghi: dump, logits.
- Phân xử và ưu tiên giữa các luồng trên mỗi cổng.
- Phát yêu cầu: kích thước, căn lề, số yêu cầu chờ, giữ chỗ trong bộ đệm.
- Tổ chức bộ đệm nạp trước (FIFO riêng cho từng nhóm hay vòng chung), mức đầy, điều kiện tiêu thụ; đọc trước qua ranh giới giữa các phép và các layer (đọc trước trong lúc mảng chờ attention).
- Chia luồng theo kênh khi có 2 kênh.
- Báo lỗi phản hồi lên bộ điều phối.
- Chứng minh DDR không phải dừng theo điều kiện ở OS-G: dung lượng bộ đệm $\ge B \cdot t_w$ và $G \cdot 64 > B$.

Phụ thuộc: S1–S3 và cổng bộ nhớ ở 0.2.

# Phần 6. Khối hậu xử lý và phi tuyến

Với mỗi khối, phải xác định: thuật toán (mục contract); định dạng vào/ra theo boundary; throughput (phần tử mỗi chu kỳ) và độ trễ; vị trí trong pipeline; bảng/ROM và dung lượng; số bản sao; điều kiện chặn và chờ; trạng thái giữ giữa các token.

| Khối | Contract |
|---|---|
| Requant khi xả: theo cột (W) hoặc theo hàng (head, $1/S$) | §4.2 |
| Smoothing và quantize A12 trước Linear | §4.2 |
| Cộng residual với 20 guard bit | §10 |
| RMSNorm: tổng bình phương (cần đủ vector trước khi xuất), LOD, LUT seed, một bước Newton, gamma | §6 |
| RoPE: ROM $512 \times 32$, cặp $j$ và $j+32$, chia $D_C$ có RNE | §7 |
| Quantize KV8 và ghi cache | §5 |
| Softmax: max theo hàng trên key hợp lệ, chỉ số LUT, $E$, $S$, chuẩn hóa (P12 theo v1 hoặc $E$ ghép theo OS-G, cần contract mới) | §8 |
| Causal mask và mặt nạ tile lẻ | §5, §8 |
| SiLU PWL, nhân hai nhánh, requant | §9 |
| Embedding: đọc hàng, đổi scale | §11 |
| LM head: đổi về scale logits chung; argmax với quy tắc hòa | §11 |

**Khớp tốc độ giữa mảng và hậu xử lý.** Phải có bảng theo từng phép và từng chế độ: số kết quả mảng xả mỗi chu kỳ, số kết quả khối hậu xử lý nhận được mỗi chu kỳ, số bản sao cần, hoặc mảng phải dừng bao lâu. Nhu cầu chênh nhau rất xa. Ước tính với $M = 24$:

| Phép | Số phép cộng mỗi kết quả | Kết quả xả mỗi chu kỳ (trung bình) |
|---|---|---|
| Prefill Linear (Q/K/V/O, gate/up) | 576 | $1536 / 576 \approx 2{,}7$ |
| Prefill down | 1536 | 1 |
| Prefill QK | 64 | $1536 / 64 = 24$ |
| Decode Linear, 4 nhóm × 1 hàng | 576 | $256 / 576 \approx 0{,}44$ |

Phải xác định thêm: khối hậu xử lý dùng chung giữa các phép hay mỗi phép một khối; bộ đệm giữa đường xả và hậu xử lý.

Theo D03, thuật toán phi tuyến được chọn trong chặng 4. Trước khi chọn, phải chốt chỗ dành sẵn cho từng khối: throughput, độ trễ tối đa, dung lượng bảng tối đa.

# Phần 7. Lịch thực thi

## 7.1. Thứ tự và phụ thuộc

Phải xác định:

- Thứ tự các phép trong một layer (dataflow, hình chuỗi phép) cho prefill và decode.
- Thứ tự các tile đầu ra trong mỗi phép. Ví dụ: một tile 64 cột đúng bằng một head, nên RoPE ghép được cặp $j$, $j+32$ ngay trong tile; tính K/V trước Q để attention bắt đầu sớm hơn.
- Prefill: thứ tự vòng lặp, ví dụ layer → phép → khối $M$ token → tile đầu ra → chiều vào. Phải chọn đọc lại trọng số từ DDR cho mỗi khối $M$ token hay giữ trên chip. Ở prefill, mảng dùng đúng 64 byte trọng số mỗi chu kỳ, gần bằng mức 1 kênh DDR cấp được (≈ 65 B/chu kỳ, OS-G); nếu đọc lại thì prefill cũng bị DDR giới hạn và không còn khoảng dư. Ước tính với $M = 24$, $T = 512$: 22 khối token, khoảng 2,3 GB đọc lại, ≈ 143 ms, so với ≈ 153 ms tính toán lý tưởng.
- Decode: dòng thời gian một layer gồm luồng trọng số, thời gian chờ attention và đoạn đuổi kịp (OS-G, hình đuổi kịp).
- Các điểm chắn và phụ thuộc: RMSNorm cần đủ cả vector; K/V của token mới phải vào cache trước khi QK đọc; max của hàng phải có trước PV; residual xong trước RMSNorm tiếp theo; trong prefill, LM head chỉ tính cho token cuối.
- Chồng lấp: đọc trước trọng số của layer kế tiếp; xả tile này trong lúc tính tile kế.
- Prefill chia đoạn (nếu B2 cho phép) và chế độ tự sinh (nếu B1 chọn).
- Mô hình chu kỳ: công thức tổng thời gian prefill và decode, đối chiếu với B0.

## 7.2. Gộp phép và tính on-the-fly

Mục tiêu là giảm đọc/ghi bộ nhớ. Phải có bảng ghi, cho mỗi boundary trong `config.formats`:

- Tensor được tính on-the-fly rồi dùng ngay không lưu, lưu trên chip, hay ghi DDR.
- Nếu được gộp thì gộp vào đường xả của phép trước hay đường cấp của phép sau, ở khối nào.

Ứng viên cần xét:

| Gộp | Ghi chú |
|---|---|
| Requant kèm quantize A12 ngay khi xả | |
| RoPE và quantize KV8 khi xả Q/K, ghi thẳng vào cache | Cần tile = một head (mục 7.1) |
| Gate và up xả cùng lúc để nhân ngay | Đòi xếp trọng số gate/up xen kẽ, hoặc đệm một tile gate |
| Cộng residual khi xả O/down, cộng dồn luôn tổng bình phương cho RMSNorm kế tiếp | Tổng bình phương xong khi tile cuối xả xong |
| Áp RMSNorm lúc cấp vào cạnh trái | Cần $u_1$, $k$ của cả vector trước (điểm chắn) |
| Tính $E$ từ điểm QK lúc cấp cho PV | Cần max của hàng trước |
| Argmax ngay khi xả LM head, không lưu logits | Trừ khi B4 yêu cầu xuất logits |

Quy tắc: gộp mà vẫn giữ đủ mọi bước làm tròn của contract thì số học không đổi. Gộp mà bỏ bớt hoặc đổi chỗ một bước làm tròn là đổi contract, phải có phiên bản contract mới (D05, D06).

# Phần 8. Bộ điều phối

Phải xác định:

- Phân cấp điều khiển: lệnh → lượt tính → layer → phép → tile.
- Cách hiện thực: máy trạng thái cố định, hay chương trình gồm các lệnh vi mô đọc từ bảng mô tả; nếu là chương trình thì định dạng lệnh vi mô.
- Cấu hình cho từng phép gửi tới các khối: kích thước, địa chỉ, hệ số, chế độ.
- Quan hệ với DMA: ai ra lệnh cho DMA (bộ điều phối ra lệnh theo từng đoạn, hay DMA có chương trình riêng chạy trước); DMA được đọc trước bao xa; đồng bộ bằng gì (mức đầy bộ đệm, credit); phụ thuộc nào chặn việc đọc trước (ví dụ KV của token hiện tại chưa ghi xong).
- Bắt tay bắt đầu/xong giữa bộ điều phối và các khối; cách bắt đầu phép kế tiếp chồng lên phép đang chạy.
- Phát hiện lỗi, hủy lệnh, trạng thái sau lỗi, điều kiện nhận lệnh mới (B7).
- Chế độ gỡ lỗi: dừng sau một layer hoặc một phép, chép tensor ra.
- Trạng thái giữ qua các lệnh: cache length, KV.

# Phần 9. Giao diện giữa các khối bên trong

- Bảng các liên kết, mỗi liên kết ghi: bên phát, bên nhận, dữ liệu và độ rộng, thứ tự phần tử, bắt tay, throughput, bộ đệm.
- Với mỗi module: danh sách cổng (tên, hướng, độ rộng, ý nghĩa), tham số, độ trễ.
- Tuân theo quy ước ở 0.5.

# Phần 10. Tham số hóa và mở rộng model

- Phân loại tham số lúc tổng hợp và lúc chạy; giới hạn của từng tham số; các kiểm tra khi đọc bảng mô tả.
- Bảng so sánh 135M với cấu hình mở rộng chọn ở B5: kích thước bộ nhớ, accumulator, KV.
- Những gì nằm ngoài phạm vi (ví dụ KV trong DDR, accumulator rộng hơn 32 bit) và các điểm để mở rộng sau.

# Phần 11. Quan sát, gỡ lỗi và hiệu năng

- Các điểm dump, ánh xạ tới tên boundary trong `config.formats` (D05).
- Bộ đếm hiệu năng: chu kỳ theo phép và theo layer, chu kỳ mảng chờ trọng số, số byte đọc/ghi, số chu kỳ DDR rảnh.
- Assertion: cận overflow trong contract; giao thức valid/ready; bộ đệm tràn hoặc cạn.
- Cách đọc dữ liệu quan sát ra ngoài: qua cổng ghi bộ nhớ hay qua phần vỏ.

# Phần 12. Kiểm chứng

- Golden theo khối và toàn model (D05); các điểm so khớp.
- Dữ liệu kiểm tra chọn theo phần cứng (PLAN chặng 5).
- Kiểm tra ranh giới: mô hình bộ nhớ có độ trễ và băng thông thay đổi, dừng ngẫu nhiên, lỗi phản hồi; lệnh không hợp lệ.
- Kiểm tra hiệu năng: so với mô hình chu kỳ ở phần 7.
- Môi trường testbench và simulator.

# Phần 13. Ước lượng tài nguyên và timing

- DSP, URAM, BRAM, LUT, FF theo từng module; so với S4.
- Các đường dự kiến là critical; các ranh giới SLR; kết quả timing của RTL đại diện.

# Điều kiện đặc tả đủ để viết RTL

- Phần 0 đã chốt và được chấp nhận theo 0.6.
- Mỗi module trong phần 9 có đủ: cổng, tham số, bắt tay, độ trễ và throughput, máy trạng thái, bộ nhớ, thuật toán kèm tham chiếu contract, hành vi khi reset và khi lỗi, điểm quan sát, kế hoạch kiểm tra.
- Không còn mục chưa xác định. Đại lượng chưa đo được đã thành tham số kèm khoảng đã kiểm chứng.
- Mọi khác biệt số học so với contract hiện hành đã có phiên bản contract mới, chấm trên selection.
- Mô hình chu kỳ và ước lượng tài nguyên đáp ứng B0 và S4.
