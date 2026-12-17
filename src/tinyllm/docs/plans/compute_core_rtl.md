# Hiện thực lõi TinyLLM ở Chặng 5–6

**Kế hoạch Chặng 5–6.** Mốc đầu vào là Chặng 4 tại `3c119d6`,
[quyết định D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm),
[đặc tả phần 0–10](../design/compute_core/README.md) và
[hợp đồng số học v2.0](../design/numerical_contract.md). Mục tiêu và tiêu chí
thuộc [PLAN](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối). Phạm vi kết thúc
ở cổng lõi. Phần vỏ, firmware thật, MIG và tích hợp SoC thuộc các chặng sau.

Cách hiện thực RTL, kiểm tra ánh xạ tài nguyên và mô phỏng DDR theo
[D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).
Các ca và điều kiện bàn giao được bổ sung theo từng mốc trong
[kế hoạch kiểm thử](compute_core_verification.md).

## Lộ trình hoàn thiện lõi

Chuẩn bị dữ liệu và môi trường mô phỏng → làm và ghép từng khối → kiểm một
decoder layer → ghép đường chạy 30 layer → kiểm toàn lõi qua nhiều lệnh →
đối chiếu hiệu năng và tài nguyên.

Mục tiêu hiện tại là hoàn thành RTL của Chặng 5–6, RTL thật hiện thực đủ chức năng và chạy đúng theo đặc tả làm đầu ra chính, từ từng khối đến lõi 30 layer chạy đúng prefill và decode. Với mỗi mốc, ta xác định phần RTL cần bàn giao, liệt kê các mục đặc tả cần đọc kỹ và chốt những phép kiểm để tự tin ghép tiếp, phát hiện lỗi sớm và đủ để chuyển sang mốc sau. Sau đó hiện thực bằng SystemVerilog thông thường, ghép RTL thật khi các khối sẵn sàng và dùng lại khung Verilator từ 5A.
Tùy chức năng cần kiểm, mỗi ca đối chiếu với golden số học, kiểm hành vi theo đặc tả hoặc làm cả hai. Khi các phép kiểm của mốc đạt, ghi kết quả và chuyển sang mốc tiếp theo cho đến khi hoàn thành Chặng 6.

### Chặng 5 — Từ từng khối đến 30 layer

| Mốc | Việc thực hiện | Bằng chứng chính | Tình trạng |
|---|---|---|---|
| **5A** | Xây khung Verilator dùng chung để dựng, chạy và ghi kết quả. Các ca dùng chung khung và tự chọn testbench, đầu vào, điểm quan sát và phép kiểm. Làm công cụ sinh ảnh DDR đầy đủ từ bộ tham số v2.0 và mô hình DDR tại cổng bộ nhớ của lõi. | Ca mẫu xác nhận khung báo đúng kết quả đạt và lỗi. Ảnh DDR đầy đủ được đọc lại và đối chiếu với bộ tham số v2.0. Mô hình DDR xử lý đúng các giao dịch đọc, ghi, chặn luồng và trả lỗi. [Điều kiện bàn giao 5A](compute_core_verification.md#điều-kiện-bàn-giao-5a) | **Đạt** · [Tệp bàn giao và cách dùng](compute_core_verification.md#tệp-bàn-giao-và-cách-dùng) |
| **5B** | Xây gói kiểu, khung cổng, phép tính số nguyên, PE, RAM và FIFO. | Kiểm cấu hình hợp lệ và cấu hình sai, mã số học, độ trễ thực và quy tắc giữ chỗ. | Chưa ghi nhận |
| **5C** | Ghép DMA, nhận lệnh và nạp model, bộ đệm trọng số và hệ số, activation, KV cache và bộ đếm. | Dữ liệu đi đúng đích, KV ghi xuống RAM rồi đọc lại đúng từng byte và giao dịch kết thúc đúng khi bị chặn hoặc gặp lỗi. | Chưa ghi nhận |
| **5D** | Ghép mảng OS-G với nguồn dữ liệu và hậu xử lý để chạy trọn đường Linear từ DDR tới đích ghi. | Tổng cộng dồn và mã sau hậu xử lý khớp từng bit. Nhãn và mặt nạ tới đúng đích khi đổi phép hoặc xử lý tile lẻ. | Chưa ghi nhận |
| **5E** | Khép đường embedding và RMSNorm, Q/K/V và RoPE, attention, FFN, rồi LM head và chọn token. | Kiểm từng đường với golden và xác nhận các điểm ghép, gồm KV ghi xong trước QK, cặp gate/up đúng chỉ số và đầu ra khi bật hoặc tắt ghi logits. | Chưa ghi nhận |
| **5F** | Kiểm một layer thật ở 5F.1. Khi có kết quả 5F.1 và đường LM head ở 5E.5, thử chuyển 0 → 1 và 28 → 29 rồi hoàn thiện vòng 30 layer ở 5F.2. | Một layer khớp golden. Vết phát việc và xác nhận cho thấy đúng thứ tự layer, đổi nửa bộ đệm và chuyển sang LM head đúng điều kiện. | Chưa ghi nhận |

### Chặng 6 — Kiểm toàn lõi và chuẩn bị quyết định tích hợp

| Mốc | Việc thực hiện | Bằng chứng chính | Tình trạng |
|---|---|---|---|
| **6A** | Chạy đỉnh lõi với đủ 30 layer và bộ tham số thật. Bắt đầu bằng lệnh ngắn rồi kiểm các trường hợp nạp mới, dùng lại, ghi logits và các độ dài bắt buộc. | Có đối chiếu từng layer, logits, ID, KV, giao dịch và vùng DDR. | Chưa ghi nhận |
| **6B** | Sau lượt ngắn 6A, để testbench đóng vai firmware, đưa ID lõi trả về vào lệnh decode kế tiếp. | So chuỗi ID và độ dài cache. Xác nhận dừng đúng khi gặp EOS, đạt giới hạn sinh hoặc hết context. | Chưa ghi nhận |
| **6C** | Song song với 6B, thử lệnh sai, ảnh lỗi, lỗi DDR, reset và chạy lại. | Đúng mã lỗi, thu hồi giao dịch, giữ phần tiền tố còn hiệu lực và đối chiếu được lượt chạy lại. | Chưa ghi nhận |
| **6D** | Khi đường chạy ổn định, kiểm bộ đếm và hiệu chuẩn mô hình DDR rồi đo. | Có chu kỳ và số byte theo lệnh. Đối chiếu decode với B0 và báo riêng prefill, nạp lại, ghi logits. | Chưa ghi nhận |
| **6E** | Khi đủ RTL đã kiểm và XDC, tổng hợp riêng toàn lõi trên U200. Có thể chạy cùng 6D trên cùng bản RTL. | Có báo cáo cấu trúc, tài nguyên so với S4 và timing sau tổng hợp. Đích triển khai và kiểm timing sau đặt và định tuyến là VCU118. | Chưa ghi nhận |

## Đặc tả cần đọc theo mốc

Mỗi mục đặc tả xuất hiện ở mốc đầu tiên cần đọc kỹ. Các mốc sau vẫn áp dụng
quy định đã đọc khi ghép. Cột **Mục đặc tả cần đọc kỹ** chỉ ghi số và tên mục
kèm liên kết trực tiếp đến đặc tả.

### Chặng 5 — Đặc tả theo nhánh hiện thực

| Mốc | Mục đặc tả cần đọc kỹ |
|---|---|
| 5A | [§0.2.1 Quy tắc chung](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [§0.2.4 Cổng bộ nhớ](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ), [§0.2.6 Xung nhịp và reset](../design/compute_core/00-ranh-gioi.md#026-xung-nhịp-và-reset), [§0.5 Quy ước RTL chung](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung), [§1.3.2 Tham số model](../design/compute_core/01-tong-quan.md#132-tham-số-model), [§2.1 Phiên bản số học](../design/compute_core/02-so-hoc.md#21-phiên-bản-số-học), [§2.5 Cận và tràn số](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), [§3.1 Bố trí trong DDR](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr), [§3.1.7 Công cụ đóng gói](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói), [§6.2.2 Độ rộng](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng), [§6.9.2 Tạo C và S](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s), [§8.2.1 Định dạng trong DDR](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr), [§9.1 Quy ước cổng và thời gian](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian), [§10.1 Giới hạn quan sát qua cổng lõi](../design/compute_core/10-quan-sat.md#101-giới-hạn-quan-sát-qua-cổng-lõi). |

### Chặng 6 — Đặc tả theo nhánh kiểm toàn lõi

| Mốc | Mục đặc tả cần đọc kỹ |
|---|---|
| 6A | [§0.1.1 Trong lõi](../design/compute_core/00-ranh-gioi.md#011-trong-lõi), [§3.5 Các đường vận chuyển](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển). |
| 6B | [§0.1.4 Các trường hợp ở biên](../design/compute_core/00-ranh-gioi.md#014-các-trường-hợp-ở-biên), [§10.2 Hành vi KV cache qua các lượt](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt). |
| 6C | [§8.5.2 Dừng và phục hồi](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi), [§8.5.3 Mã và vị trí lỗi](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi). |
| 6D | [§0.4 Quyết định ranh giới do TinyLLM chốt](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt), [§4.9 Số chu kỳ và throughput](../design/compute_core/04-matmul-os-g.md#49-số-chu-kỳ-và-throughput), [§5.11 Thời gian nạp](../design/compute_core/05-dma.md#511-thời-gian-nạp), [§7.1.3 Khoảng dừng nhận W khi decode](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode), [§10.5 Quan hệ giữa các số đếm](../design/compute_core/10-quan-sat.md#105-quan-hệ-giữa-các-số-đếm). |
| 6E | [§3.6 Tổng tài nguyên](../design/compute_core/03-du-lieu-bo-nho.md#36-tổng-tài-nguyên). |
