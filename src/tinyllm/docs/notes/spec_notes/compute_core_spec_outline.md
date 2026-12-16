---
title: "Sườn đặc tả lõi tính toán TinyLLM (SmolLM2-135M)"
date: 2026-11-28
---

# Mục đích và cách dùng

- Sườn này liệt kê mọi nội dung mà đặc tả lõi tính toán phải có để viết RTL không phải đoán. Khi mọi mục đã có giá trị đã quyết, hoặc là tham số kèm khoảng hợp lệ đã kiểm chứng, đặc tả đủ điều kiện cho [chặng 5 của PLAN](../../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối).
- Đây là **sườn, chưa phải đặc tả**. Giá trị ghi ở đây là đề xuất hoặc trỏ tới nguồn hiện có, không phải quyết định. Đặc tả được viết tại [design/compute_core/](../../design/compute_core/README.md), mỗi phần ở đây ứng với một file cùng số; sườn là danh sách câu hỏi mà file đó phải trả lời.
- Phần vỏ `tinyllm_top`, tích hợp SoC và firmware không thuộc đặc tả này; các mục của chúng được theo dõi ở [PLAN chặng 7](../../PLAN.md#7-chuẩn-bị-phần-mềm-và-tích-hợp-vào-soc).

Nguồn được trích: *contract §x* là [numerical contract](../../design/numerical_contract.md); *OS-G* là [os_g_matmul_engine.md](os_g_matmul_engine.md); *dataflow* là [os_g_dataflow.md](os_g_dataflow.md); D0x là [DECISIONS.md](../../DECISIONS.md).

## Thứ tự làm các phần

Các bước dưới đây ghi trình tự xác lập thiết kế ở Chặng 4. Mốc chốt chính
thức của đặc tả theo [D07](../../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm).

Các phần phụ thuộc lẫn nhau, nên không viết và chốt lần lượt theo số. Một phần chỉ đi vào chi tiết khi các mục phần 0 mà nó phụ thuộc đã chốt. Thứ tự làm:

1. **Phần 0** chốt trước.
2. **Phần 1 và phần nền của phần 2.** Phần 1 chỉ mô tả ở mức khối lớn nên chốt được sớm. Phần 2 viết trước các phép tính nền (RNE, `rshift_RNE`, saturation, requant nhân–dịch, accumulator), vì chúng đã cố định theo contract. Bảng boundary → module, số bản sao theo throughput và các chỗ khác contract hiện hành để mở; chúng được điền trong bước 3 và đóng ở cuối bước 3.
3. **Vòng thiết kế chung của phần 3, 4, 5, 6 và mục 7.2.** Các phần này quyết định lẫn nhau. Thứ tự xả của mảng (phần 4) quyết định layout và chuyển vị (phần 3). Layout và chỗ gộp phép (mục 7.2) quyết định có cần khối chuyển vị không, cần những bộ nhớ nào (mục 3.2) và khối phi tuyến đặt ở đâu (phần 6). Thuật toán và cách hiện thực hàm phi tuyến được chọn trong vòng này (D03). Trong nhóm, phần 4 đi trước vì đã có OS-G và dataflow; phần 5 ít phụ thuộc hàm phi tuyến nhất (chỉ ở chỗ nạp hệ số và LUT) nên đi sau: phần 5 không nằm trong các bước của từng đoạn bên dưới, mà được viết sau đoạn 5 và trước khi đóng bước 3, khi mọi luồng đọc và ghi đã biết.
4. **Mục 7.1** sau khi chốt bước 3. Ghép lịch của từng khối thành lịch chạy của cả lõi, gồm thứ tự vòng lặp, điểm chắn, thời điểm chờ và điều kiện chạy tiếp.
5. **Phần 8, 9 và 10.**

**Bước 3 đi theo từng đoạn tính toán, không theo từng phần.** Mỗi đoạn đi qua lần lượt:

1. Ánh xạ lên mảng (phần 4). Đoạn 1 đưa mọi phép nhân ma trận lên mảng; từ đoạn 2 trở đi chỉ điền các chỗ phần 4 đã chừa cho hàm phi tuyến.
2. Layout, chuyển vị và bộ nhớ (phần 3).
3. Khối phi tuyến và chỗ gộp phép (phần 6, mục 7.2).
4. Khi thay đổi số học, cập nhật contract v1.x, bản thực thi và phần 2. Chấm riêng từng thay đổi trên selection trước khi gộp, rồi chấm lại sau mỗi lần gộp (D03, D06).

Thứ tự các đoạn:

1. Matmul engine cho mọi phép: đưa Linear (Q/K/V/O, gate/up/down), LM head, QK và PV lên mảng ở cả prefill và decode; bộ cấp và đường xả cho mọi phép; requant khi xả theo phần 2, layout W. Chừa chỗ cho phần phụ thuộc hàm phi tuyến. Các đợt viết phần 4, phần 3 và phần 6 của đoạn này ở [compute_core_part4_batches.md](compute_core_part4_batches.md), [compute_core_part3_batches.md](compute_core_part3_batches.md) và [compute_core_part6_batches.md](compute_core_part6_batches.md).
2. Attention: RoPE, quantize KV8, chuyển vị K và layout KV cache, softmax D·E8, causal mask. Đoạn này dính chặt nhất và rủi ro nhất nên làm sớm.
3. RMSNorm R192 và residual.
4. FFN với bảng SiLU từ hàm thực, nhân hai nhánh, xả gate và up theo cặp.
5. Embedding và argmax.

Lý do gộp mọi phép nhân ma trận vào đoạn 1: yêu cầu lên bộ cấp, đường xả và cách chuyển chế độ của matmul engine đến từ mọi phép (ví dụ QK khi prefill cần xả nhiều kết quả mỗi chu kỳ hơn Linear; cách xếp hàng của prefill attention quyết định độ rộng đọc KV cache). Chỉ xét Linear rồi mới thêm các phép khác thì dễ phải sửa matmul engine ở các đoạn sau.

Một phần trong bước 3 chỉ chốt khi mọi đoạn đã đi qua nó. Cuối bước 3, khi các hàm phi tuyến và chỗ gộp phép đã chốt, đóng băng bản v1.x cuối cùng thành contract v2 (D03). Bước 3 đã khép ngày 2026-12-14: contract 2.0 là v1.3 cộng phép cộng residual với 8 bit lẻ thay cho 20 (đoạn 3). Từ đây lõi không có khác biệt số học nào so với contract; thay đổi mới phải vào contract trước, thành bản 2.x.

Trong bước 3, kiểm tra ngay hai điều sau khi chọn cách gộp phép và số bản sao của một khối.

- Nếu gộp phép và bỏ lưu tensor trung gian theo mục 7.2, xác định điểm lấy
  mẫu để so với golden trong kế hoạch kiểm thử.
- Đối chiếu dung lượng bộ nhớ và số DSP theo cấu trúc với ngân sách S4. Kiểm tra nhịp cấp, nhịp xả và độ sâu bộ đệm ở các phần 3–6.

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

- Các trường của lệnh: địa chỉ gốc của bảng mô tả model (mục 3.1), $T$, $L_{prev}$, giữ hay xóa KV, chế độ chạy, số token tối đa, token EOS, chế độ gỡ lỗi, địa chỉ vùng ghi logits.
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
- Yêu cầu ghi (logits): các trường như trên, mặt nạ byte nếu cần, xác nhận đã ghi xong.
- Số yêu cầu được phép chờ cùng lúc; quy tắc giữ chỗ trong bộ đệm trước khi phát yêu cầu.
- Quy tắc bắt buộc: **lõi phải tính đúng với mọi độ trễ và mọi khoảng dừng của luồng dữ liệu**; chỉ hiệu năng được phép phụ thuộc vào băng thông.

**Trạng thái, lỗi và quan sát**

- Tín hiệu bận/xong (xung hay mức), mã lỗi kèm vị trí lỗi (layer, phép), token
  cuối, cổng đọc bộ đếm hiệu năng và giới hạn quan sát (phần 10).

**Xung nhịp và reset**

- Lõi chỉ có một miền xung nhịp; mọi CDC nằm ở phần vỏ.
- Kiểu reset: đồng bộ hay không đồng bộ, mức tích cực. Lõi RISC-V dùng `rst_n` đồng bộ, tích cực thấp; dự án chưa có hợp đồng clock/reset.
- Trạng thái sau reset: URAM không được reset, nên KV được coi là rỗng thông qua cache length = 0.
- Tắt hàng không dùng khi decode (OS-G): dùng clock enable hay gating trên đường xung nhịp.

## 0.3. Giả định hệ thống cần kiến trúc sư SoC chốt

| # | Mục | Ảnh hưởng tới lõi | Hiện có / đề xuất | Cách chốt |
|---|---|---|---|---|
| S1 | Số kênh DDR4 dành cho TinyLLM; dùng riêng hay chung với CPU, Dilithium, bộ nạp | Số cổng và số luồng DMA, chia trọng số giữa các kênh trong layout, $G$, bộ đệm nạp trước | Đề xuất: ít nhất một kênh dùng riêng | Kiến trúc sư |
| S2 | Băng thông duy trì và độ trễ đọc thực | Độ sâu bộ đệm; số byte đang chờ trả về = băng thông × độ trễ | OS-G giả định 85% của 19,2 GB/s | Khoảng giả định, kiến trúc sư đã duyệt; không đo riêng trên board |
| S3 | Xung nhịp lõi; quan hệ với xung nhịp giao diện MIG và xung nhịp CPU | Số byte mỗi chu kỳ lõi $B$, độ rộng cổng ghi bộ đệm, độ sâu pipeline | OS-G: mục tiêu 250 MHz. Độ rộng và xung nhịp giao diện MIG lấy theo cấu hình thực | Kiến trúc sư; timing của RTL đại diện |
| S4 | Ngân sách DSP, URAM, BRAM, LUT, FF; SLR nào chứa bank DDR | $M$, dung lượng bộ nhớ, có giữ LM head trên chip không, cách cắt mảng qua ranh giới SLR | OS-G mục "Kích thước khởi đầu" | Kiến trúc sư |
| S5 | Chỗ đặt code/dữ liệu của CPU và bảng tokenizer | CPU không có cache: đặt trên kênh DDR của TinyLLM thì tranh băng thông S1; đặt ở BRAM thì tranh ngân sách S4 | Đề xuất: không đặt trên kênh DDR của TinyLLM | Kiến trúc sư, owner RISC-V |
| S6 | Không gian địa chỉ mà TinyLLM truy cập | Độ rộng địa chỉ của cổng bộ nhớ | Trọng số 128,25 MiB cộng hệ số (contract §13); CPU không cần thấy vùng này | Kiến trúc sư |

## 0.4. Quyết định ranh giới do TinyLLM chốt

| # | Mục | Ảnh hưởng tới lõi | Hiện có / đề xuất |
|---|---|---|---|
| B0 | Mục tiêu hiệu năng: ms/token khi decode, thời gian prefill ở $T = 512$ | Chọn $M$, $G$, kênh DDR | Lấy theo S1–S4 |
| B1 | Mức tự chủ của lõi | Bộ điều phối; đường đưa token từ argmax quay lại embedding | Đề xuất: một lệnh chạy trọn một lượt, từ embedding tới argmax. Chế độ tự sinh $N$ token tới EOS là tùy chọn; nếu chọn thì phải sửa phân chia ở [PROJECT §5](../../PROJECT.md#5-phân-chia-firmwarecpu-rv32i-và-rtl), nơi firmware đang điều khiển vòng sinh |
| B2 | Ngữ nghĩa lệnh và KV | Bộ điều phối, KV cache, kiểm tra lỗi | KV giữ lại giữa các lệnh; lõi từ chối $L_{prev} + T > 512$. Còn mở: có cho prefill chia đoạn không ($L_{prev} > 0$, $T > 1$; contract §5 cho phép) |
| B3 | Chính sách chọn token | Dữ liệu lõi xuất ra | Greedy argmax, hòa thì chọn ID nhỏ nhất (contract §11). Muốn lấy mẫu kiểu khác thì lõi phải xuất logits |
| B4 | Dữ liệu xuất ngoài token | Cổng ghi | Logits của token cuối, bộ đếm. Không dump tensor trung gian; boundary bên trong so với golden bằng testbench |
| B5 | Bảng mô tả model trong DDR | DMA, bộ điều phối | Đề xuất: CPU chỉ đưa địa chỉ gốc; lõi tự đọc kích thước và địa chỉ từng tensor (mục 3.1) |
| B6 | Báo lỗi và dừng | Bộ điều phối, DMA | Danh sách lỗi: cấu hình sai, lỗi phản hồi bộ nhớ, vượt context. Lõi dừng và giữ mã lỗi tới khi được xóa |

## 0.5. Quy ước RTL chung

- Ngôn ngữ RTL, công cụ tổng hợp và mô phỏng, phiên bản công cụ.
- Reset (theo 0.2), bắt tay valid/ready: dữ liệu giữ ổn định khi valid = 1 và ready = 0.
- Little-endian (contract §12); thứ tự byte và phần tử trong một từ rộng.
- Cách đặt tên, package tham số, cách viết DSP48E2 (để công cụ tự suy ra hay khởi tạo trực tiếp).

## 0.6. Điều kiện chốt phần 0

- Mọi mục từ 0.1 đến 0.5 có giá trị đã quyết hoặc khoảng hợp lệ. Đại lượng chưa đo được thì thành tham số kèm khoảng.
- Quyết định có ảnh hưởng lâu dài được ghi vào DECISIONS.md; quyết định thuộc giao diện dùng chung ghi theo [PROJECT_MANAGEMENT](../../../../../docs/PROJECT_MANAGEMENT.md).

# Phần 1. Tổng quan kiến trúc lõi

Phải xác định:

- Sơ đồ khối mức lõi: năm khối ở mục 0.1.1 và kết nối giữa chúng. Không chép lại bảng vai trò ở phần 0; cấu trúc bên trong mỗi khối thuộc phần của khối đó.
- Các đường dữ liệu chính: trọng số, activation, KV, kết quả, hệ số và LUT, logits; mỗi đường đi qua những khối nào. Độ rộng và băng thông ở mục 3.5.
- Bảng tham số toàn cục. Đây là nơi định nghĩa duy nhất của các tham số. Mỗi tham số ghi: tên, ký hiệu, ý nghĩa, loại (đặt lúc tổng hợp hay đọc từ bảng mô tả lúc chạy), giá trị cho SmolLM2-135M, khoảng hợp lệ, phần chốt giá trị.
  - Lúc tổng hợp: $M$, $N$, $G$, kích thước model tối đa (gồm context length), độ sâu bộ đệm. Tham số cổng bộ nhớ đã định nghĩa ở mục 0.2.4 thì trỏ về, không lặp lại.
  - Lúc chạy: số layer, hidden size, kích thước FFN, số head Q và KV, chiều mỗi head, vocabulary size.
- Phạm vi mở rộng: những gì nằm ngoài phạm vi (ví dụ KV trong DDR, accumulator rộng hơn 32 bit) và các điểm để mở rộng sang model lớn hơn.

# Phần 2. Số học

Phải xác định:

- Phiên bản và candidate áp dụng theo [numerical contract v2.0](../../design/numerical_contract.md). Candidate hiện hành là [`w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`](../../../quantize/results/numerical/shared_smooth/artifact_fold/config.json), dùng bộ tham số nguồn `w8a12kv8_smoothquant_shared`. Q/K/V dùng chung một vector smoothing, gate/up dùng chung một vector khác. RMSNorm dùng R192, RoPE dùng hệ số 16 bit, Softmax dùng bảng mũ trực tiếp và chuẩn hóa sau EV (E8), SiLU tra bảng sinh từ hàm thực, phép cộng residual căn hai nhánh với 8 bit lẻ.
- Bảng ánh xạ từ mỗi boundary trong `config.formats` sang module tạo ra và module nhận; độ rộng logic lớn nhất ở từng cổng datapath.
- Các phép tính nền dùng chung (RNE, `rshift_RNE`, saturation, requant theo cặp $M$, shift): cổng, độ rộng tích, số tầng pipeline, độ trễ, số bản sao theo throughput ở phần 6.
- Lõi không có khác biệt số học so với contract hiện hành. Thay đổi số học mới được cập nhật vào contract và đánh giá theo D03, D05, D06 trước khi hiện thực RTL.
- Accumulator: 48 bit trong DSP, 32 bit khi xả (contract §4.1).
- Cận của toán hạng, tích, tổng và các bước làm tròn, điều kiện thu hẹp mà không mất giá trị (contract §2.2, §4.1, §8). Phân biệt bão hòa theo công thức với tràn số. Nêu điều kiện công cụ đóng gói phải kiểm tra và hành vi của lõi khi dữ liệu nạp vi phạm cận.

Các thuật toán phi tuyến đã chốt từ v1.3; v2.0 thêm 8 bit lẻ cho residual. Mọi thay đổi số học khi gộp phép tuân theo D03.

# Phần 3. Dữ liệu và bộ nhớ

## 3.1. Bố trí trong DDR

Phải xác định:

- Bảng mô tả model: mã nhận dạng, phiên bản định dạng, kích thước model, địa chỉ tương đối và độ dài của từng tensor và bảng. Các kiểm tra khi đọc bảng thuộc phần 8.
- Layout trọng số từng ma trận theo đúng thứ tự mảng tiêu thụ: tile 64 đầu ra, 4 nhóm khi decode, chia giữa các kênh nếu S1 là 2 kênh, căn lề, đệm 0.
- Embedding và LM head dùng chung một bản (contract §3, §11): layout phải phục vụ được cả đọc từng hàng (embedding) lẫn đọc luồng (LM head).
- Bố trí hệ số $M$/shift, gamma đã gộp, bảng mũ Softmax và bảng SiLU S12 theo layer. Bảng R192 và dữ liệu tạo ROM RoPE dùng chung. Kiểm tra cách đóng gói giữ nguyên từng mã.
- Vùng ghi logits: layout.
- Công cụ đóng gói trên host: có phiên bản, kiểm tra khớp với định dạng trao đổi ở contract §12.

Có sẵn: contract §12–13; OS-G mục "Chữ G và cơ chế đuổi kịp" (xếp trọng số theo thứ tự mảng dùng).

## 3.2. Bộ nhớ trên chip

Danh sách bộ nhớ và dung lượng suy ra từ bảng gộp phép ở mục 7.2: tensor nào được tính on-the-fly thì không cần bộ nhớ. Với mỗi bộ nhớ, phải xác định: mục đích; dung lượng (công thức và giá trị cho 135M); độ rộng và số cổng; cách chia bank; loại tài nguyên (URAM, BRAM, LUTRAM, FF); ai đọc, ai ghi và vào lúc nào; có đệm đôi không.

Danh sách tối thiểu:

- Bộ đệm nạp trước trọng số (OS-G mục "Kích thước khởi đầu").
- Bộ đệm activation: residual, input Linear A12 sau smoothing, Q, K/V mới trước khi ghi cache, context, gate/up, product. Dung lượng tăng theo $T$; ví dụ residual signed16 ở $T = 512$ cần 576 KiB. Phải chọn giữ cả $T$ token trên chip hay chia prefill thành đoạn (liên quan B2).
- KV cache: K lưu theo chiều trong từng khối 64 key, V lưu theo token (OS-G mục "Attention trên OS-G"); địa chỉ theo (layer, head KV, vị trí, chiều); ghi theo byte.
- Bộ đệm điểm QK của một khối hàng (để tìm max trước PV) và bộ đệm toán hạng PV (giá trị mũ $E$ 8 bit theo contract).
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

- Bắt buộc có các đường: DDR → bộ đệm nạp trước → cạnh trên; KV cache → cạnh trên; bộ nhớ activation → bộ cấp cạnh trái; xả → hậu xử lý → bộ nhớ activation hoặc KV cache; DDR → hàng embedding; DDR → hệ số và LUT; đường ghi logits.
- Ví dụ yêu cầu băng thông: khi decode QK, 4 nhóm đọc 4 khối key khác nhau, nên KV cache phải cấp 4 × 64 B/chu kỳ. Con số này quyết định cách chia bank URAM.

## 3.6. Tổng dung lượng

- Bảng ánh xạ các bộ nhớ ở 3.2 vào URAM/BRAM, so với ngân sách S4.

# Phần 4. Matmul engine OS-G

Phải xác định:

- $M$, $N$, $G$ và miền hợp lệ của chúng.
- PE: cấu hình DSP48E2 (cổng nào nhận W, cổng nào nhận A12/Q/toán hạng PV; mở rộng dấu hay mở rộng số 0; các thanh ghi pipeline; cách nạp lại accumulator khi bắt đầu tile mới); thanh ghi đệm để xả; các tín hiệu điều khiển trong PE.
- Bộ cấp cạnh trái (khối riêng): đọc bộ nhớ activation, chọn nguồn (A12, Q, toán hạng PV), mở rộng dấu hoặc số 0, tạo độ lệch thời gian giữa các hàng; các phép được gộp vào đường cấp (mục 7.2).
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

- Các luồng đọc: trọng số ($G$ luồng khi decode, 1 luồng khi prefill), hàng embedding, hệ số và LUT, bảng mô tả. Luồng ghi: logits.
- Phân xử và ưu tiên giữa các luồng trên mỗi cổng.
- Phát yêu cầu: kích thước, căn lề, số yêu cầu chờ, giữ chỗ trong bộ đệm.
- Tổ chức bộ đệm nạp trước (FIFO riêng cho từng nhóm hay vòng chung), mức đầy, điều kiện tiêu thụ; đọc trước qua ranh giới giữa các phép và các layer (đọc trước trong lúc mảng chờ attention).
- Chia luồng theo kênh khi có 2 kênh.
- Báo lỗi phản hồi lên bộ điều phối.
- Chứng minh DDR không phải dừng theo điều kiện ở OS-G: dung lượng bộ đệm $\ge B \cdot t_w$ và $G \cdot 64 > B$.

Phụ thuộc: S1–S3 và cổng bộ nhớ ở 0.2.

# Phần 6. Khối hậu xử lý và phi tuyến

Với mỗi khối, phải xác định: thuật toán (mục contract); định dạng vào/ra theo boundary; cận và độ rộng từng biến trung gian, kể cả khi gộp phép; throughput (phần tử mỗi chu kỳ) và độ trễ; vị trí trong pipeline; bảng/ROM và dung lượng; số bản sao; điều kiện chặn và chờ; trạng thái giữ giữa các token.

| Khối | Contract |
|---|---|
| Requant khi xả theo kênh ra của Linear và LM head, theo head của QK hoặc theo head và chiều của PV | §4.2, §8.1, §8.3, §11 |
| Smoothing gộp vào hệ số requant của khối tạo đầu vào Linear | §6.3, §8.3, §9 |
| Cộng residual với 8 bit lẻ | §10 |
| RMSNorm: tổng bình phương (cần đủ vector trước khi xuất), xác định số mũ, nội suy R192, nhân gamma | §6 |
| RoPE: ROM $512 \times 32$, cặp $j$ và $j+32$, chia $D_C$ có RNE | §7 |
| Quantize KV8 và ghi cache | §5 |
| Softmax: max theo hàng trên key hợp lệ, bảng mũ theo head tra bằng hiệu điểm, $E$, $S$; $E$ đi thẳng vào PV, chuẩn hóa theo hàng bằng $R$ sau PV (E8) | §8 |
| Causal mask và mặt nạ tile lẻ | §5, §8 |
| SiLU tra bảng S12 theo layer, nhân hai nhánh, requant đã gộp smoothing của down | §9 |
| Embedding: đọc hàng, đổi scale | §11 |
| LM head: đổi về scale logits chung; argmax với quy tắc hòa | §11 |

**Khớp tốc độ giữa mảng và hậu xử lý.** Phải có bảng theo từng phép và từng chế độ: số kết quả mảng xả mỗi chu kỳ, số kết quả khối hậu xử lý nhận được mỗi chu kỳ, số bản sao cần, hoặc mảng phải dừng bao lâu.

Phải xác định thêm: khối hậu xử lý dùng chung giữa các phép hay mỗi phép một khối; bộ đệm giữa đường xả và hậu xử lý.

Với mỗi thuật toán đã chọn, kiểm tra nhịp nhận, độ trễ và dung lượng bảng so với phần đã dành cho khối. Nếu cần thay đổi số học, áp dụng D03.

# Phần 7. Lịch thực thi

## 7.1. Thứ tự và phụ thuộc

Phải xác định:

- Thứ tự các phép trong một layer (dataflow, hình chuỗi phép) cho prefill và decode.
- Thứ tự các tile đầu ra trong mỗi phép. Ví dụ: một tile 64 cột đúng bằng một head, nên RoPE ghép được cặp $j$, $j+32$ ngay trong tile; tính K/V trước Q để attention bắt đầu sớm hơn.
- Prefill: thứ tự vòng lặp, ví dụ layer → phép → khối $M$ token → tile đầu ra → chiều vào. Phải chọn đọc lại trọng số từ DDR cho mỗi khối $M$ token hay giữ trên chip.
- Decode: dòng thời gian một layer gồm luồng trọng số, thời gian chờ attention và đoạn đuổi kịp (OS-G, hình đuổi kịp).
- Các điểm chắn và phụ thuộc: RMSNorm cần đủ cả vector; K/V của token mới phải vào cache trước khi QK đọc; max của hàng phải có trước PV; residual xong trước RMSNorm tiếp theo; trong prefill, LM head chỉ tính cho token cuối.
- Chồng lấp: đọc trước trọng số của layer kế tiếp; xả tile này trong lúc tính tile kế.
- Prefill chia đoạn (nếu B2 cho phép) và chế độ tự sinh (nếu B1 chọn).
- Khoảng dừng nhận trọng số dài nhất theo lịch và dung lượng bộ đệm cần để tiếp tục nạp trước (S2).

## 7.2. Gộp phép và tính on-the-fly

Mục tiêu là giảm đọc/ghi bộ nhớ. Phải có bảng ghi, cho mỗi boundary trong `config.formats`:

- Tensor được tính on-the-fly rồi dùng ngay không lưu, lưu trên chip, hay ghi DDR.
- Nếu được gộp thì gộp vào đường xả của phép trước hay đường cấp của phép sau, ở khối nào.
- Nếu tensor không còn được lưu, xác định điểm so với golden trong kế hoạch
  kiểm thử.

Ứng viên cần xét:

| Gộp | Ghi chú |
|---|---|
| Gộp smoothing vào khối tạo A12 | Theo phần 2, áp dụng ở RMSNorm, đầu ra PV và tích hai nhánh FFN |
| RoPE và quantize KV8 khi xả Q/K, ghi thẳng vào cache | Cần tile = một head (mục 7.1) |
| Gate và up xả cùng lúc để nhân ngay | Đòi xếp trọng số gate/up xen kẽ, hoặc đệm một tile gate |
| Cộng residual khi xả O/down, cộng dồn luôn tổng bình phương cho RMSNorm kế tiếp | Tổng bình phương xong khi tile cuối xả xong |
| Áp RMSNorm lúc cấp vào cạnh trái | Cần $u_1$, $k$ của cả vector trước (điểm chắn) |
| Tính $E$ từ điểm QK lúc cấp cho PV | Cần max của hàng trước |
| Argmax ngay khi xả LM head, không lưu logits | Trừ khi B4 yêu cầu xuất logits |

Khi gộp phép, giữ nguyên các bước làm tròn và bão hòa theo đúng thứ tự của contract. Nếu bỏ hoặc đổi chỗ một bước, xử lý như thay đổi số học theo bước 3 (D03, D06).

# Phần 8. Bộ điều phối

Phải xác định:

- Phân cấp điều khiển: lệnh → lượt tính → layer → phép → tile.
- Cách hiện thực: máy trạng thái cố định, hay chương trình gồm các lệnh vi mô đọc từ bảng mô tả; nếu là chương trình thì định dạng lệnh vi mô.
- Cấu hình cho từng phép gửi tới các khối: kích thước, địa chỉ, hệ số, chế độ.
- Đọc và kiểm tra bảng mô tả model khi lệnh yêu cầu (B5): danh sách kiểm tra, đối chiếu với khoảng hợp lệ của tham số ở phần 1, hành vi khi bảng không hợp lệ.
- Quan hệ với DMA: ai ra lệnh cho DMA (bộ điều phối ra lệnh theo từng đoạn, hay DMA có chương trình riêng chạy trước); DMA được đọc trước bao xa; đồng bộ bằng gì (mức đầy bộ đệm, credit); phụ thuộc nào chặn việc đọc trước (ví dụ KV của token hiện tại chưa ghi xong).
- Bắt tay bắt đầu/xong giữa bộ điều phối và các khối; cách bắt đầu phép kế tiếp chồng lên phép đang chạy.
- Phát hiện lỗi, hủy lệnh, trạng thái sau lỗi, điều kiện nhận lệnh mới (B6).
- Gỡ lỗi theo B4 bằng điểm quan sát trong mô phỏng và bộ đếm. Không dừng phần cứng giữa phép hay chép tensor trung gian ra ngoài.
- Trạng thái giữ qua các lệnh: cache length, KV.

# Phần 9. Giao diện giữa các khối bên trong

- Bảng các liên kết, mỗi liên kết ghi: bên phát, bên nhận, dữ liệu và độ rộng, thứ tự phần tử, bắt tay, throughput, bộ đệm.
- Với mỗi module: danh sách cổng (tên, hướng, độ rộng, ý nghĩa), tham số, độ trễ.
- Tuân theo quy ước ở 0.5.

# Phần 10. Quan sát, gỡ lỗi và hiệu năng

- Các kết quả và thống kê được phép xuất qua cổng lõi.
- Quy tắc ghi KV mới, giữ tiền tố và kết quả khi chia chuỗi ID thành nhiều lệnh.
- Cửa sổ đo, bộ đếm theo lượt và theo layer, cổng đọc và quan hệ giữa các số đếm.

# Điều kiện đặc tả đủ để viết RTL

- Phần 0 đã chốt và được chấp nhận theo 0.6.
- Mỗi module trong phần 9 có đủ: cổng, tham số, bắt tay, độ trễ và throughput, máy trạng thái, bộ nhớ, thuật toán kèm tham chiếu contract, hành vi khi reset và khi lỗi, điểm quan sát và cách đối chiếu kết quả với golden nếu có đầu ra số học.
- Không còn mục chưa xác định. Đại lượng chưa đo được đã thành tham số kèm khoảng đã kiểm chứng.
- Mọi thay đổi số học đã được chấm trên selection và contract v2 đã đóng băng theo bước 3 (D03).
- Dung lượng bộ nhớ và số DSP theo cấu trúc nằm trong ngân sách S4. Lịch thực thi phù hợp với độ trễ, nhịp truyền và dung lượng bộ đệm đã chọn.
