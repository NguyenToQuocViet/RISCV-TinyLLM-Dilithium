# Hiện thực lõi TinyLLM ở Chặng 5–6

**Kế hoạch Chặng 5–6.** Mốc đầu vào là Chặng 4 tại `3c119d6`,
[quyết định D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm),
[đặc tả phần 0–10](../design/compute_core/README.md) và
[hợp đồng số học v2.0](../design/numerical_contract.md). Mục tiêu và tiêu chí
thuộc [PLAN](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối). Phạm vi kết thúc
ở cổng lõi. Phần vỏ, firmware thật, MIG và tích hợp SoC thuộc các chặng sau.

## Lộ trình hoàn thiện lõi

Dựng môi trường kiểm thử → làm và ghép từng khối → kiểm một decoder layer →
ghép đường chạy 30 layer → kiểm toàn lõi qua nhiều lệnh → đối chiếu hiệu năng
và tài nguyên. Khi tiếp tục công việc, xem [trạng thái từng mốc](#theo-dõi-tiến-độ),
tra ca áp dụng trong [kế hoạch kiểm thử](compute_core_verification.md) và mở
bằng chứng đã ghi trong [sổ kết quả](../verification/compute_core_results.md).

### Chặng 5 — Từ từng khối đến 30 layer

| Mốc | Việc thực hiện | Bằng chứng chính |
|---|---|---|
| **5A** | Chuẩn bị bộ chạy mô phỏng, mẫu golden, ảnh DDR và mô hình DDR có thể chặn hoặc tiêm lỗi. | Bộ kiểm bắt được lỗi cài trước. Ảnh DDR giải ngược khớp dữ liệu gốc. Mô hình DDR tự kiểm được thứ tự giao dịch và phản hồi. |
| **5B** | Xây gói kiểu, khung cổng, phép tính số nguyên, PE, RAM và FIFO. | Kiểm cấu hình hợp lệ và cấu hình sai, mã số học, độ trễ thực và quy tắc giữ chỗ. |
| **5C** | Ghép DMA, nhận lệnh và nạp model, bộ đệm trọng số và hệ số, activation, KV cache và bộ đếm. | Dữ liệu đi đúng đích, KV ghi xuống RAM rồi đọc lại đúng từng byte và giao dịch kết thúc đúng khi bị chặn hoặc gặp lỗi. |
| **5D** | Ghép mảng OS-G với nguồn dữ liệu và hậu xử lý để chạy trọn đường Linear từ DDR tới đích ghi. | Tổng cộng dồn và mã sau hậu xử lý khớp từng bit. Nhãn và mặt nạ tới đúng đích khi đổi phép hoặc xử lý tile lẻ. |
| **5E** | Khép đường embedding và RMSNorm, Q/K/V và RoPE, attention, FFN, rồi LM head và chọn token. | Kiểm từng đường với golden và xác nhận các điểm ghép, gồm KV ghi xong trước QK, cặp gate/up đúng chỉ số và đầu ra khi bật hoặc tắt ghi logits. |
| **5F** | Kiểm một layer thật ở 5F.1. Khi có kết quả 5F.1 và đường LM head ở 5E.5, thử chuyển 0 → 1 và 28 → 29 rồi hoàn thiện vòng 30 layer ở 5F.2. | Một layer khớp golden. Vết phát việc và xác nhận cho thấy đúng thứ tự layer, đổi nửa bộ đệm và chuyển sang LM head đúng điều kiện. |

Ba việc 5A có thể bắt đầu cùng lúc. Khi đủ phần nền 5B và mẫu 5A.2, có thể
phát triển từng khối 5E song song với các đường cấp dữ liệu và xử lý xung quanh.
Khi hai đầu sẵn sàng, nối RTL thật và chạy `LINK` ngay. Trước 6A, chạy lại các
cấu hình cấp khối và layer từ bản dựng sạch, rồi rà bằng chứng 5.1–5.4.
Chi tiết đầu vào và phép kiểm nằm trong [bảng Chặng 5](#chặng-5).

### Chặng 6 — Kiểm toàn lõi và chuẩn bị quyết định tích hợp

| Mốc | Việc thực hiện | Bằng chứng chính |
|---|---|---|
| **6A** | Chạy đỉnh lõi với đủ 30 layer và bộ tham số thật. Bắt đầu bằng lệnh ngắn rồi kiểm các trường hợp nạp mới, dùng lại, ghi logits và các độ dài bắt buộc. | Có đối chiếu từng layer, logits, ID, KV, giao dịch và vùng DDR. |
| **6B** | Sau lượt ngắn 6A, để testbench đóng vai firmware, đưa ID lõi trả về vào lệnh decode kế tiếp. | So chuỗi ID và độ dài cache. Xác nhận dừng đúng khi gặp EOS, đạt giới hạn sinh hoặc hết context. |
| **6C** | Song song với 6B, thử lệnh sai, ảnh lỗi, lỗi DDR, reset và chạy lại. | Đúng mã lỗi, thu hồi giao dịch, giữ phần tiền tố còn hiệu lực và đối chiếu được lượt chạy lại. |
| **6D** | Khi đường chạy ổn định, kiểm `COUNT` và hiệu chuẩn mô hình DDR rồi đo. | Có chu kỳ và số byte theo lệnh. Đối chiếu decode với B0 và báo riêng prefill, nạp lại, ghi logits. |
| **6E** | Khi đủ RTL đã kiểm và XDC, tổng hợp riêng toàn lõi trên U200. Có thể chạy cùng 6D trên cùng bản RTL. | Có báo cáo cấu trúc, tài nguyên so với S4 và timing sau tổng hợp. Đích triển khai và kiểm timing sau đặt và định tuyến là VCU118. |

Dùng RTL thật bên trong lõi cho các ca toàn lõi ở [Chặng 6](#chặng-6). Trước
khi rà chuyển sang tích hợp SoC, đối chiếu 6.1 và 6.2 trên cùng phiên bản đã
kiểm và ghi rõ bằng chứng còn thiếu hoặc giới hạn của phép đo. Sau khi kiểm
thử Chặng 6 đạt, đối chiếu RTL với đặc tả để chủ thiết kế chốt theo
[D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm).

## Cách thực hiện từng mốc

1. Trước khi viết RTL và testbench cho một mốc, chủ thiết kế đọc kỹ các mục
   đặc tả cần dùng và phần phụ thuộc ở hai đầu giao diện. Rà DR và ca kiểm
   trong [ma trận](compute_core_verification.md#ma-trận-truy-vết). Xác nhận
   kiểu dữ liệu, độ trễ, quyền ghi, điều kiện giữ chỗ và cạnh kết thúc cho
   phần sắp làm. Nếu cần điều chỉnh thiết kế, cập nhật đồng bộ đặc tả, DR và
   ca kiểm bị ảnh hưởng trước khi hiện thực phần liên quan. Nếu đổi số học
   hoặc giao diện dùng chung, xử lý theo quyết định và quyền duyệt hiện hành.
   Gắn tín hiệu logic §9–10 với tín hiệu thực và chọn
   [cấu hình kiểm thử](compute_core_verification.md#môi-trường-và-cách-chạy)
   theo cấp ghép.
2. Chuẩn bị kích thích, kết quả độc lập, testbench và assertion trong `tb/`
   trước hoặc cùng lúc viết RTL. Chứng minh bộ kiểm bắt được lỗi cài trước.
   Khi chỉ có một đầu, mô phỏng phía còn thiếu theo giao diện. Khi cả hai đầu
   chạy được, nối ngay RTL thật, bỏ phía giả tại đường ghép đó và chạy LINK.
   Không đợi xong các nhánh khác để thử giao diện.
3. Dựng và kiểm tĩnh từng cấu hình, chạy ca định hướng trước rồi ca chặn,
   reset, hủy và biến thể của mốc. Đối chiếu từng mã và mọi giao dịch tới
   kết thúc. Chạy [hồi quy theo ảnh hưởng](compute_core_verification.md#hồi-quy-và-nghiệm-thu)
   sau mỗi lần ghép hoặc sửa. Lưu cả phiên bản, cấu hình và bằng chứng trước
   khi ghi đạt. Nếu thiếu dữ liệu thật, chỉ ghi kết quả phạm vi đã kiểm.
4. Các mốc cùng đủ đầu vào có thể làm song song. Dùng pipeline mặc định
   theo đặc tả. Khi chưa có giá trị mặc định, lấy độ trễ thực của đường
   đã hiện thực và kiểm các cận, độ sâu FIFO và nhịp theo §9.6.2.
   Dùng timing OOC để báo cáo và phân tích theo D07. Chỉ xem xét thêm tầng
   để cải thiện timing nếu kết quả sau đặt và định tuyến trên VCU118
   không đạt yêu cầu.
   Ước lượng tài nguyên từng khối sớm để kiểm ánh xạ, giữ lượt OOC toàn lõi
   cho cấu hình cuối. Mọi mã ca trong bảng tra tại kế hoạch kiểm thử liên kết
   ngay trước bảng.

## Theo dõi tiến độ

Cập nhật trực tiếp dòng mốc khi bàn giao công việc. Dùng **Chưa ghi nhận**
khi chưa có thông tin xác nhận, **Chưa bắt đầu** khi đã xác nhận chưa làm,
**Đang làm** khi đang chuẩn bị hoặc hiện thực, **Chờ kiểm** khi đã có sản phẩm
và còn kiểm thử hoặc rà bằng chứng, **Đạt** khi đủ tiêu chí bàn giao và bằng
chứng còn hiệu lực. Ghi điểm chặn, việc còn thiếu hoặc liên kết tới đợt kiểm
trong cột cuối. Khi ghi **Đạt**, dẫn tới hồ sơ của bản đã kiểm.

Lưu kết quả từng ca con và phạm vi rà trong [sổ kết quả](../verification/compute_core_results.md).
Ghi quyết định, việc còn mở và thông tin bàn giao giữa các phiên trong
[nhật ký hiện thực](../notes/compute_core_implementation_log.md).
Đối chiếu DR qua [ma trận truy vết](compute_core_verification.md#ma-trận-truy-vết)
và bằng chứng của ca tương ứng. Khi kết quả bị vô hiệu, cập nhật các dòng mốc
bị ảnh hưởng và ghi phép kiểm cần chạy lại.

## Chặng 5

### 5A. Chuẩn bị dữ liệu và môi trường

Đầu vào gồm mã nguồn Chặng 4, [hồ sơ phần mềm](../verification/stage4_software.md),
bảy tham số model, quy ước §0, §1, §9 và các điểm đối chiếu §6.8, §10.
Dùng 5A để chuẩn bị hạ tầng kiểm thử chung và xác định phạm vi từng mốc.
Rà chi tiết đặc tả, DR, ca con, cấu hình và assertion tương ứng trước khi làm
từng mốc. Các mục chưa đến lượt giữ trạng thái chờ rà.

**Đạt ngày 2026-12-16.** [Hồ sơ nghiệm thu 5A](../verification/compute_core_results.md#nghiệm-thu-5a)
xác nhận đủ bằng chứng cấp hạ tầng, dữ liệu và nguồn giả để bàn giao sang 5B.

| Nhánh | Sản phẩm và thời điểm phải có | Kiểm đầu vào | Trạng thái | Bằng chứng hoặc việc còn thiếu |
|---|---|---|---|---|
| 5A.1 | Bộ chạy dựng lại được, chọn đỉnh và cấu hình, đồng hồ và reset, bộ lái và nhận, giám sát bắt tay, hàng đợi tham chiếu và ghi kết quả. Có lệnh dựng sạch và ca cố ý làm trượt trước 5B | [Môi trường](compute_core_verification.md#môi-trường-và-cách-chạy), CFG và PIPE trên mạch mẫu. Kết quả của RTL thật lấy tại mốc dùng | Đạt | [5A1-SV](../verification/compute_core_results.md#đợt-kiểm). CFG/PIPE trên mạch mẫu, bắt đúng assertion và lệch cạnh. |
| 5A.2 | Lấy lại đúng W8, hệ số, LUT và token. Xuất mẫu golden từng khối, từng layer và cả chuỗi, gồm KV trước và sau. Viết công cụ đóng gói DDR, bảng model và bộ đọc độc lập. Khóa ảnh tốt, ảnh lỗi và bản đồ vùng trước khi kiểm nạp thật | [PACK](compute_core_verification.md#dữ-liệu-và-ảnh-ddr), [V-MẪU](compute_core_verification.md#đối-chiếu-theo-tọa-độ). Có thể dùng vector số nguyên tự tạo khi đang chờ ảnh | Đạt | [Đợt 5A2-20261216](../verification/compute_core_results.md#đợt-kiểm). Có vector, ba bố trí DDR, ảnh lỗi, PACK/G, V-MẪU và ca ghép 64 byte. [Danh mục A-NUM](../verification/compute_core_a_num.md) ghi các điểm lấy bằng chứng trên RTL thật. |
| 5A.3 | Mô hình DDR theo byte và hàng đợi đáp ứng, lái riêng từng kênh, lịch chặn và tiêm lỗi. Tự kiểm thứ tự và phản hồi sai trước 5C.1. Hiệu chuẩn S2 trước 6D | [DMA, WRITE, FLOW](compute_core_verification.md#ca-nền-và-giao-diện), ERR bằng nguồn giả, [V-S2](compute_core_verification.md#điều-kiện-s2-và-b0) | Đạt | [5A3-DDR và 5A3-JOIN](../verification/compute_core_results.md#đợt-kiểm). Đạt mức nguồn giả và probe dữ liệu 5A.2. Ma trận 36 cấu hình ở 5C.1, V-S2 trước 6D. |

### Nền và ghép từng cặp

Dùng [ca nền và giao diện](compute_core_verification.md#ca-nền-và-giao-diện),
[ca đường tính](compute_core_verification.md#ca-đường-tính),
[ca ghép và phục hồi](compute_core_verification.md#ca-ghép-và-phục-hồi) và
[COUNT](compute_core_verification.md#bộ-đếm-và-hiệu-năng). Từ 5B, đưa tín hiệu
reset, hủy, hiệu lực và các sự kiện đếm vào từng khối ngay khi thiết kế cổng.

| Mốc và phụ thuộc | RTL bàn giao và điểm ghép đầu tiên | Phép kiểm tại mốc | Trạng thái | Bằng chứng hoặc việc còn thiếu |
|---|---|---|---|---|
| 5B.1 sau 5A.1 | Gói kiểu và tham số §0–2, §9, trường nhãn, mặt nạ, kênh có và không có ready. Khung cổng lõi, reset, kiểm tham số tĩnh. Chốt các công thức tính trễ và độ sâu trong cấu hình | CFG, PIPE, FLOW, RST. Thử dựng cấu hình sai | Chưa ghi nhận | — |
| 5B.2 sau 5B.1 | Các phép số nguyên nền §2, đổi mã, dịch, làm tròn, bão hòa và nhân. PE DSP48E2 kèm mô hình cho mô phỏng. Ghép tích, P, thanh ghi xả một PE | NUM, MAC, BAD, PIPE, V-DSP. Kiểm cả cận và trễ thực | Chưa ghi nhận | — |
| 5B.3 sau 5B.1 | Khối nhớ cơ sở theo §3, FIFO, thanh ghi đọc trước, giữ chỗ và trả chỗ. Ghép nguồn có thể dừng với đường trễ cố định và đích có thể chặn | RAM, FIFO, PIPE, FLOW, RST, V-X. Kiểm primitive và mặt nạ sau tổng hợp thử | Chưa ghi nhận | — |
| 5C.1 sau 5A.3 và 5B.1, nối 5B.3 | Bộ phân xử DMA §5, cắt trang, đổi độ rộng, theo dõi nợ và thu hồi. Ghép ngay với mô hình DDR và đích theo luồng. Làm cả đường ghi độc lập địa chỉ và dữ liệu | DMA, WRITE, FLOW, FIFO, ERR, RST ở V. So địa chỉ và nợ trước khi ghép đích thật | Chưa ghi nhận | — |
| 5C.2 sau 5B.1, nối 5C.1 và 5A.2 | Điều phối biên §8, nhận lệnh, trạng thái, kiểm bảng, giữ địa chỉ, đọc toàn cục và phát việc. Ghép lệnh → DMA → bảng → RAM toàn cục bằng ảnh tốt rồi từng lỗi. Mô phỏng các khối nhận việc chưa xong | CMD, DESC, LOAD, LINK, ERR, RST. Xác nhận dùng lại và mất hiệu lực | Chưa ghi nhận | — |
| 5C.3 sau 5B.3, nối 5C.1 | Ba làn W và vòng giữ tile, hai nửa hệ số, đường chép, bảng và vòng hệ số LM. Ghép từng đích với DMA, dùng phía đọc giả có lịch như §4 và §7 trước khi nối mảng | WGT, COEF, FIFO, DMA, LINK, ERR, FLOW. Lặp với ảnh thật từ 5A.2 | Chưa ghi nhận | — |
| 5C.4 sau 5B.3 | Bank activation, hai cổng và phân xử, bộ gom K/V và ánh xạ KV §3. Ghép bộ gom → ghi vật lý → đọc lại ngay, trước khi có RoPE | ACT, CACHE, RAM, FLOW, LINK, ERR. So từng byte cả khi hai nửa cùng bận | Chưa ghi nhận | — |
| 5C.5 sau 5B.1, nối dần 5B.3, 5C.1–4 | Bộ đếm toàn lượt, từng layer, giải mã đọc và chọn sự kiện §9.8, §10. Gắn từ nguồn sự kiện đầu tiên, dùng chuỗi sự kiện giả cho phần thiếu | COUNT, RST, ERR. So cả sự kiện lẫn kết quả đọc. Lặp khi thêm mỗi pha | Chưa ghi nhận | — |
| 5D.1 sau 5B.2–3 | Dựng hàng PE, nhóm, mảng 9 × 64, cây cấp, căn hàng, chuyển chế độ, nắn lệch và FIFO xả §4. Nối lần lượt W từ 5C.3 và A, KV từ 5C.4 ngay khi có. Dùng nguồn E giả trước 5E.3 | MAC, ARRAY, ACT, WGT, FIFO, ATT, LINK. Bắt đầu bằng một tile rồi tile lẻ, đổi chế độ, hai mô tả nối tiếp | Chưa ghi nhận | — |
| 5D.2 sau 5B.2–3, nối 5C.3–4 và 5D.1 | Hậu xử lý chung §6.1–6.7, đọc hệ số, dự báo chỗ, đường nhân dịch, trả đích. Ghép FIFO xả → hậu xử lý → đích giả rồi từng đích thật. Khép đường Linear từ DDR tới ghi nhớ ngay khi đủ | POST, COEF, NUM, BAD, FIFO, FLOW, LINK. Đổi phép khi mục cũ còn trên đường, kiểm nhãn đến lần ghi cuối | Chưa ghi nhận | — |

### Đường tính và một layer

Dùng [đối chiếu theo tọa độ](compute_core_verification.md#đối-chiếu-theo-tọa-độ),
[ca đường tính](compute_core_verification.md#ca-đường-tính) và
[ca ghép](compute_core_verification.md#ca-ghép-và-phục-hồi). Bắt đầu từng
khối 5E từ 5B với mẫu của 5A.2. Cột phụ thuộc dưới đây dành cho lần ghép thật.

| Mốc và phụ thuộc ghép | RTL và đường phải đóng | Kiểm trước khi ghi đạt | Trạng thái | Bằng chứng hoặc việc còn thiếu |
|---|---|---|---|---|
| 5E.1 với 5C.1–4 | Ghi embedding, đọc residual cũ, cộng residual, bảng tổng bình phương, RMSNorm hai bước và chuẩn hóa cuối. Ghép token → bản ghi DDR → residual và tổng → norm → A. Nối thêm O và down khi có 5D.2 | EMB, RES, NORM, ACT, RAM, NUM, LINK, FLOW. Kiểm cả hai xác nhận cuối từng đường | Chưa ghi nhận | — |
| 5E.2 với 5C.4 và 5D | Q/K/V cùng RoPE. Nối Q vào activation, K sau quay và V vào bộ gom. Ghép đọc lại KV ngay với mảng, thử tiền tố ở hai phía biên 64 | ROPE, CACHE, ARRAY, POST, LINK, FIFO. Kiểm ghi xong thực trước QK | Chưa ghi nhận | — |
| 5E.3 với 5D, 5E.1–2 và 5C.5 | QK → điểm và max → E, tổng và chia → PV → context → O → residual và norm. Ghép hai nhánh E và chia độc lập rồi ghép lại tại chuẩn hóa PV. Đưa KV từ prefill vào decode | ATT, DIV, CACHE, BAD, POST, RES, NORM, LINK, FLOW, V-X sau ghép và COUNT cho PV ngắn | Chưa ghi nhận | — |
| 5E.4 với 5D và 5E.1 | Gate, SiLU, up, product, down và residual. Ghép cặp gate/up cùng chỉ số trước, kế đó đi từ norm qua cả FFN tới tổng cho norm kế | FFN, ACT, POST, RES, NORM, LINK, FLOW. Kiểm đổi nửa và tái dùng vùng sau attention | Chưa ghi nhận | — |
| 5E.5 với 5C.1–3, 5C.5, 5D và 5E.1 | Đường cuối từ một hàng residual đến norm cuối, LM, argmax, hai ngăn logits và DMA ghi. Ghép riêng argmax và DMA trước khi nối cả hai vào điều phối | HEAD, COEF, WRITE, FLOW, ERR, LINK, COUNT, V-X sau ghép. Kiểm đích token chậm, ghi bật và tắt | Chưa ghi nhận | — |
| 5F.1 bắt đầu từ 5C.2; nghiệm thu với 5D, 5E.1–4 và 5C.5 thật | Bộ phát lịch §7–8. Thử sớm với xác nhận giả, rồi thay lần lượt bằng khối thật. Ghép một layer từ norm đầu tới ghi residual cuối với một mảng và ảnh thật, gồm đường thu gọn layer 29 | LAY, LINK, FLOW, RST, ERR, COUNT và V-X. So từng điểm và từng giao dịch. Lặp với đầu vào và KV từ golden | Chưa ghi nhận | — |
| 5F.2 sau 5F.1 và 5E.5 | Ghép 0→1 và 28→29, sau đó hoàn thiện vòng điều khiển 30 layer, nạp trước, đổi nửa, khôi phục layer 0 và chuyển sang HEAD. Nối toàn bộ nguồn lỗi, trạng thái và số đếm | LAY, LINK, COEF, LOAD, RST, ERR, COUNT. Kiểm thứ tự 30 lần bằng vết phát việc và xác nhận, thử đường cuối. Kết quả dùng đích giả chỉ chứng minh điều khiển | Chưa ghi nhận | — |

Chỉ ghi đạt từng đường khi hai đầu cần kiểm đã là RTL thật và ca yêu cầu đã
kích hoạt điều kiện. Xác nhận O/down ở 5E.1 và đọc lại KV vật lý ở 5C.4 trước
khi dùng kết quả này làm đầu vào ghép. Trước 6A, chạy lại toàn bộ cấu hình
cấp khối và layer từ bản dựng sạch, kiểm sổ lỗi và đối chiếu
[5.1–5.4](compute_core_verification.md#đối-chiếu-tiêu-chí-cấp-chặng).
Chuyển sang kiểm toàn lõi với danh sách nguồn, cấu hình đã giải, ảnh và mốc
golden có thể tái tạo, bảng kết quả và sổ lỗi đã kiểm lại.

## Chặng 6

Dùng nguyên đường RTL 5F.2 với tham số thật. Bỏ các nguồn và đích giả bên
trong. Chỉ testbench ở biên và các điểm quan sát thụ động còn tham gia.
Chạy lại phép kiểm cũ trên mọi bản sửa, kể cả khi chỉ đổi pipeline.

| Mốc và đầu vào | Phần ghép hoặc cấu hình bàn giao | Phép kiểm và bằng chứng | Trạng thái | Bằng chứng hoặc việc còn thiếu |
|---|---|---|---|---|
| 6A sau 5F.2, PACK và đủ bằng chứng 5.1–5.4 | Đỉnh lõi hoàn chỉnh, từ nạp bảng tới trả token. Chạy một lệnh ngắn nạp mới, lệnh dùng lại và bật ghi, sau đó chạy các độ dài và KV thật trong CORE, kể cả đổi hàng riêng tại layer cuối | [LOAD, CORE, WRITE, COUNT](compute_core_verification.md#ca-ghép-và-phục-hồi). Bảng so từng layer, logit, ID, KV, hàng đợi và vùng DDR | Chưa ghi nhận | — |
| 6B sau lượt ngắn 6A | Giữ đỉnh thật qua chuỗi lệnh. Nối trình điều khiển sinh trong testbench. Chạy prefill, nhiều decode, cắt tiền tố, EOS, giới hạn sinh và giới hạn context | [CORE, GEN, FLOW](compute_core_verification.md#ca-ghép-và-phục-hồi). Lưu chuỗi ID, độ dài cache, số lệnh và lý do dừng | Chưa ghi nhận | — |
| 6C song song 6B | Dùng lại ảnh tốt, ảnh lỗi và mô hình DDR thay đổi độ trễ. Kiểm đường từ chối, thu hồi, xóa lỗi, reset và thử lại với trạng thái còn hiệu lực | [CMD, DESC, LOAD, ERR, RST, LINK](compute_core_verification.md#ca-ghép-và-phục-hồi), DMA, WRITE, FLOW. Lưu thứ tự lỗi, nợ, trạng thái và đối chiếu lượt sau | Chưa ghi nhận | — |
| 6D khi đường thật ổn định | Kiểm thống kê trên các lượt 6A–C và hiệu chuẩn [một cấu hình DDR danh định](compute_core_verification.md#điều-kiện-s2-và-b0). Sau khi COUNT và chức năng tương ứng đạt, giữ cấu hình đó cho mọi lượt đo | [COUNT, V-S2, GAP, PERF-D, PERF-P, RELOAD, PERF-W, V-HĐ](compute_core_verification.md#bộ-đếm-và-hiệu-năng). Bảng chu kỳ và lưu lượng riêng từng lệnh | Chưa ghi nhận | — |
| 6E ngay khi đủ đầu vào tổng hợp | Đóng băng danh sách RTL đã kiểm và XDC cho U200. Có thể chạy song song 6D trên cùng bản. Đối chiếu netlist, tài nguyên và cảnh báo. Nếu đổi RTL, thay thế kết quả cũ sau hồi quy | [OOC](compute_core_verification.md#tổng-hợp-ooc), CFG, RAM. Hồ sơ Vivado 2023.2 và bảng chênh S4 theo từng loại tài nguyên | Chưa ghi nhận | — |

Có thể khởi động nhánh khác khi còn ca mở. Trạng thái 6.1 chỉ đổi khi các ca
toàn lõi bắt buộc có bằng chứng, gồm GEN-EOS, lỗi ghi và phục hồi tiền tố.
Đối chiếu [6.1–6.2 và hồ sơ giai đoạn 1](compute_core_verification.md#đối-chiếu-tiêu-chí-cấp-chặng)
trên cùng mốc mã. Đưa các kết quả, giới hạn và điểm chưa đạt sang phiên rà
riêng để quyết định bước tích hợp. Đích triển khai cuối vẫn là VCU118.
