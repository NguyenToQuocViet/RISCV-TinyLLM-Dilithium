# Hiện thực lõi TinyLLM ở Chặng 5–6

**Kế hoạch Chặng 5–6.** Mốc đầu vào là Chặng 4 tại `3c119d6`,
[quyết định D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm),
[đặc tả phần 0–10](../design/compute_core/README.md) và
[hợp đồng số học v2.0](../design/numerical_contract.md). Mục tiêu và tiêu chí
thuộc [PLAN](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối). Phạm vi kết thúc
ở cổng lõi. Phần vỏ, firmware thật, MIG và tích hợp SoC thuộc các chặng sau.

## Quy ước hiện thực

Cách hiện thực RTL, kiểm tra ánh xạ tài nguyên và mô phỏng DDR theo
[D09](../DECISIONS.md#d09-hiện-thực-rtl-và-ánh-xạ-tài-nguyên-fpga).

Người đặt tham số tĩnh chọn giá trị theo miền hợp lệ trong đặc tả. RTL coi
cấu hình hợp lệ là điều kiện đầu vào và dùng trực tiếp các giá trị đã chọn.

Các ca và điều kiện bàn giao được bổ sung theo từng mốc trong
[kế hoạch kiểm thử](compute_core_verification.md). Chi tiết hành vi RTL nằm
trong đặc tả. Phạm vi theo mốc ghi phần cần ghép, đầu ra bàn giao và các
lựa chọn kiểm thử. Kết quả và tệp bàn giao
được ghi ở [hồ sơ kiểm chứng](../verification/compute_core_evidence.md).

## Lộ trình hoàn thiện lõi

Chuẩn bị dữ liệu và môi trường mô phỏng → làm và ghép từng khối → kiểm một
decoder layer → ghép đường chạy 30 layer → kiểm toàn lõi qua nhiều lệnh →
đối chiếu hiệu năng và tài nguyên.

Mục tiêu hiện tại là hoàn thành RTL của Chặng 5–6, RTL thật hiện thực đủ chức năng và chạy đúng theo đặc tả làm đầu ra chính, từ từng khối đến lõi 30 layer chạy đúng prefill và decode. Với mỗi mốc, ta xác định phần RTL cần bàn giao, liệt kê các mục đặc tả cần đọc kỹ và chốt những phép kiểm để tự tin ghép tiếp, phát hiện lỗi sớm và đủ để chuyển sang mốc sau. Sau đó hiện thực bằng SystemVerilog thông thường, ghép RTL thật khi các khối sẵn sàng và dùng lại khung Verilator từ 5A.
Tùy chức năng cần kiểm, mỗi ca đối chiếu với golden số học, kiểm hành vi theo đặc tả hoặc làm cả hai. Khi các phép kiểm của mốc đạt, ghi kết quả và chuyển sang mốc tiếp theo cho đến khi hoàn thành Chặng 6.

### Chặng 5 — Từ từng khối đến 30 layer

[Kết quả bàn giao Chặng 5](../verification/compute_core_evidence.md#kết-quả-bàn-giao-chặng-5)
ghi phạm vi hồi quy 5A–5F, cấu hình toàn lõi đã chạy và giới hạn của phép đo timing.

| Mốc | Việc thực hiện | Bằng chứng chính | Tình trạng |
|---|---|---|---|
| **5A** | Xây khung Verilator dùng chung để dựng, chạy và ghi kết quả. Các ca dùng chung khung và tự chọn testbench, đầu vào, điểm quan sát và phép kiểm. Làm công cụ sinh ảnh DDR đầy đủ từ bộ tham số v2.0 và mô hình DDR tại cổng bộ nhớ của lõi. | Ca mẫu xác nhận khung báo đúng kết quả đạt và lỗi. Ảnh DDR đầy đủ được đọc lại và đối chiếu với bộ tham số v2.0. Mô hình DDR xử lý đúng các giao dịch đọc, ghi, chặn luồng và trả lỗi. [Điều kiện bàn giao 5A](compute_core_verification.md#điều-kiện-bàn-giao-5a) | **Đạt** · [Hồ sơ bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5a) |
| **5B** | Khai báo kiểu và tham số dùng chung, dựng đỉnh lõi đủ cổng ngoài. Hiện thực các phép tính nền, một PE, RAM cơ sở và FIFO có giữ chỗ. | Dựng các cấu hình hợp lệ để đối chiếu cổng, kiểu và giá trị mặc định. Mô phỏng để so mã nguyên, kiểm đúng cạnh trả dữ liệu và kiểm giữ/trả chỗ khi đích chặn. Tổng hợp riêng PE và RAM để kiểm ánh xạ DSP48E2, BRAM và URAM. [Phạm vi và điều kiện bàn giao 5B](compute_core_verification.md#5b-nền-rtl-của-lõi) | **Đạt** · [Hồ sơ bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5b) |
| **5C** | Ghép nhận lệnh, DMA và nạp model vào đỉnh 5B. Hiện thực các bộ đệm W, hệ số, bản ghi embedding và logits, bộ đệm activation, bộ gom và RAM KV, cùng bộ đếm qua `perf_*`. | Đối chiếu giao dịch ở cổng lõi và mã tại đích. Kiểm giữ/trả chỗ, đọc lại RAM, thu hồi sau lỗi, nạp lại và dùng lại model, số đếm và ánh xạ bộ nhớ. [Phạm vi và điều kiện bàn giao 5C](compute_core_verification.md#5c-điều-khiển-lệnh-dma-và-bộ-nhớ) | **Đạt** · [Hồ sơ bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5c) |
| **5D** | Ghép mảng OS-G 9 × 64, hai bộ cấp, FIFO xả và đường hậu xử lý chung với DMA và bộ nhớ 5C. Khép đường chiếu V từ DDR tới RAM KV. | So tổng S30, mã sau nhân–dịch và dữ liệu ghi đích. Kiểm căn toán hạng, đổi phép, nhãn/mặt nạ, giữ chỗ, chặn và hủy lượt. Đối chiếu ánh xạ mảng và đường xả. [Phạm vi và điều kiện bàn giao 5D](compute_core_verification.md#5d-mảng-os-g-và-đường-linear-đến-đích-ghi) | **Đạt** · [Hồ sơ bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5d) |
| **5E** | Ghép RTL theo năm nhánh, từ embedding và RMSNorm đến LM head và argmax. Testbench phát việc qua giao diện nội bộ của bộ điều phối. [Phạm vi và phụ thuộc 5E](#phạm-vi-và-phụ-thuộc-5e) | Khớp từng mã nguyên v2.0 tại biên tính toán và khi đọc lại RAM hoặc DDR. Kiểm cạnh xác nhận, giữ chỗ và chặn luồng với khối nhận thật. [Điều kiện bàn giao và ca kiểm 5E](compute_core_verification.md#5e-khép-các-đường-tính-toán) | **Đạt** · [Hồ sơ bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5e) |
| **5F** | Hiện thực máy phát phép, kiểm một layer thật ở 5F.1 rồi nối vào `tinyllm_core` và chạy đủ 30 layer ở 5F.2. [Phạm vi 5F](#phạm-vi-và-phụ-thuộc-5f) | Đúng mô tả và cạnh chuyển bước, khớp golden qua toàn lõi và đúng điều kiện DMA, token, cache và bộ đếm. [Điều kiện bàn giao 5F](compute_core_verification.md#5f-ghép-máy-phát-phép-và-chạy-30-layer) | **Đạt** · [Hồ sơ 5F](../verification/compute_core_evidence.md#5f-ghép-máy-phát-phép-và-chạy-30-layer) |

### Chặng 6 — Kiểm toàn lõi và chuẩn bị quyết định tích hợp

| Mốc | Việc thực hiện | Bằng chứng chính | Tình trạng |
|---|---|---|---|
| **6A** | Chạy prefill và decode đủ 30 layer với SmolLM2-135M trên cổng bộ nhớ 512 bit. Kiểm nạp và dùng lại model, ghi logits và context đến 512 token. | So với golden và kiểm các giao dịch DDR theo [ca 6A](compute_core_verification.md#ca-kiểm-tra-6a). | **Đạt** · [Hồ sơ 6A](../verification/compute_core_evidence.md#kết-quả-6a) |
| **6B** | Sau ca ngắn 6A, dùng testbench để chạy vòng sinh token. Mỗi lệnh decode nhận token ID do lệnh trước trả về. | So chuỗi token ID, KV cache và lý do dừng theo [ca 6B](compute_core_verification.md#ca-kiểm-tra-6b). | **Đạt** · [Hồ sơ 6B](../verification/compute_core_evidence.md#kết-quả-6b) |
| **6C** | Thử lệnh sai, lỗi khi nạp model, token ngoài từ vựng, lỗi DDR và reset khi đang chạy. | Kiểm mã lỗi, các giao dịch DDR còn lại và kết quả chạy lại theo [ca 6C](compute_core_verification.md#ca-kiểm-tra-6c). | **Đạt** · [Hồ sơ 6C](../verification/compute_core_evidence.md#kết-quả-6c) |
| **6D** | Hiệu chuẩn mô hình DDR theo S2, kiểm bộ đếm rồi đo decode và prefill 512 token. | Đối chiếu decode với B0, báo riêng chi phí nạp lại model và ghi logits theo [ca 6D](compute_core_verification.md#ca-kiểm-tra-6d). | **Đạt** · [Hồ sơ 6D](../verification/compute_core_evidence.md#kết-quả-6d) |
| **6E** | Tổng hợp OOC `tinyllm_core` trên U200 theo D09, với XDC cho clock 300 MHz. | Kiểm ánh xạ DSP/BRAM/URAM, đối chiếu S4 và ghi timing sau tổng hợp theo [ca 6E](compute_core_verification.md#ca-kiểm-tra-6e). | **Đạt** · [Hồ sơ 6E](../verification/compute_core_evidence.md#kết-quả-6e) |

Thực hiện 6A–6C trong một phiên với [testbench toàn lõi của 5F](../../tb/tests/core_run/).
Bàn giao RTL và hồ sơ hồi quy theo [điều kiện 6A–6C](compute_core_verification.md#điều-kiện-bàn-giao-6a6c).
Số đo 6D và báo cáo 6E dùng cùng bản RTL đã đạt 6A–6C.
[Điều kiện bàn giao 6D–6E](compute_core_verification.md#điều-kiện-bàn-giao-6d6e)

## Phạm vi và phụ thuộc 5E

5E nối các khối tính toán vào đường mảng, DMA và RAM của 5C–5D. Ca ghép
5D đã kiểm V tới RAM KV và context đọc lại từ activation. Testbench còn
cấp A12, mô phỏng biên RoPE và cấp E cùng $(R,k)$. 5E chuyển các đường
này sang RTL thật, ghép embedding, RMSNorm, residual, FFN và argmax.
Testbench phát việc qua giao diện nội bộ của bộ điều phối.
[Kết quả 5D](../verification/compute_core_evidence.md#kết-quả-5d) ·
[Ca kiểm 5E](compute_core_verification.md#ca-kiểm-tra-5e)

### Quyết định hiện thực 5E

- Khi bật ghi logits, “ghi đủ ngăn logits cuối” là ghi nội bộ cột 63 và
  phát `log_full`, cùng cạnh cập nhật argmax cuối. Cạnh báo `arg_done` và
  điều kiện trả token theo đặc tả. [§8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) ·
  [§9.2.2](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) ·
  [§8.3.2](../design/compute_core/08-bo-dieu-phoi.md#832-chuyển-trạng-thái)
- Trong ca riêng 5E.5, bộ kiểm nạp W của LM head từ ảnh v2.0 qua cổng ghi
  bộ đệm W. Mảng, đường cấp hệ số, argmax và DMA ghi logits chạy bằng RTL
  thật. DMA đọc W của LM head qua cổng lõi thuộc ca toàn lượt 5F.2.

### Bàn giao từ 5E sang 5F

[Đường tính toán 5E](../../rtl/tinyllm_execution.sv) bàn giao giao diện phát
việc và các xung ghi đích thật cho máy phát phép. Hồ sơ 5E ghi cấu hình đã
kiểm và các biên mà testbench còn điều khiển.
[Tệp bàn giao](../verification/compute_core_evidence.md#tệp-bàn-giao-5e) ·
[Cấu hình 5E](../verification/compute_core_evidence.md#cấu-hình-rtl-5e)

## Phạm vi và phụ thuộc 5F

5F ghép máy phát phép vào đường tính toán 5E và đỉnh lõi. Lịch, trường mô tả,
cờ hoàn tất và cạnh chuyển pha theo danh sách đọc của 5F. Dùng cấu hình
pipeline 5E làm mốc ghép và áp dụng D07 khi đánh giá timing.
[Đặc tả cần đọc cho 5F](#đặc-tả-cần-đọc-theo-mốc)

### 5F.1. Máy phát phép và một layer

Máy phát dùng `norm_desc_t` và `mm_desc_t` hiện có. Máy trạng thái lệnh 5C
vẫn sở hữu lệnh, `emb`, nhận ID, trả token và thu hồi lỗi. Trong ca ghép,
testbench cấp lệnh hợp lệ và ảnh v2.0. DMA, bộ nhớ, mảng và phi tuyến chạy
bằng RTL thật. Kết thúc quan sát tại `layer_end` của layer 0. Dùng ca riêng
với đích giả để điều khiển chính xác cạnh nhận và cạnh xác nhận.
[Gói kiểu](../../rtl/tinyllm_pkg.sv) · [Điều kiện bàn giao](compute_core_verification.md#điều-kiện-bàn-giao-5f)

### 5F.2. Ghép đỉnh lõi và chạy 30 layer

Nối cùng máy phát phép với `tinyllm_execution` và `tinyllm_transport` tại
`tinyllm_core` qua `compute_req_t`/`compute_rsp_t`. Truyền `A_TREE_LAT` và
`DRN_FIFO_DEPTH` từ đỉnh tới mảng. Nối `attn_end`/`layer_end` của máy phát
vào bộ đếm khi O/down hoàn tất theo §10.3.3. Dùng cổng lõi để chạy thật từ
lệnh đến token, gồm DMA đọc W cho LM head và tiền tố KV do lệnh trước tạo.
Kiểm chuyển 0 → 1 và 28 → 29 trong các lượt đủ 30 layer.
[Đỉnh lõi](../../rtl/tinyllm_core.sv) · [§10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer)

### Phạm vi kiểm đã duyệt cho 5F

- Ca một layer dừng ở biên quan sát của layer 0. Ca đủ 30 layer kiểm các
  lần chuyển layer và hoàn tất lệnh bằng cùng máy phát RTL.
- 5F kiểm ngân sách chu kỳ nội bộ với nguồn sẵn sàng và sức chứa khi chặn.
  Ca đo đoạn được chuẩn bị tiền tố KV tại biên kiểm thử như 5E. 6D đo hiệu
  năng toàn lượt với mô hình DDR hiệu chỉnh theo S2.
  [Phép đo khoảng dừng 5F](compute_core_verification.md#phép-đo-khoảng-dừng-5f)

## Đặc tả cần đọc theo mốc

Mỗi mục đặc tả xuất hiện ở mốc đầu tiên cần đọc kỹ. Các mốc sau vẫn áp dụng
quy định đã đọc khi ghép. Cột **Mục đặc tả cần đọc kỹ** chỉ ghi số và tên mục
kèm liên kết trực tiếp đến đặc tả.

### Chặng 5 — Đặc tả theo nhánh hiện thực

| Mốc | Mục đặc tả cần đọc kỹ |
|---|---|
| 5A | [§0.2.1 Quy tắc chung](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [§0.2.4 Cổng bộ nhớ](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ), [§0.2.6 Xung nhịp và reset](../design/compute_core/00-ranh-gioi.md#026-xung-nhịp-và-reset), [§0.5 Quy ước RTL chung](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung), [§1.3.2 Tham số model](../design/compute_core/01-tong-quan.md#132-tham-số-model), [§2.1 Phiên bản số học](../design/compute_core/02-so-hoc.md#21-phiên-bản-số-học), [§2.5 Cận và tràn số](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), [§3.1 Bố trí trong DDR](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr), [§3.1.7 Công cụ đóng gói](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói), [§6.2.2 Độ rộng](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng), [§6.9.2 Tạo C và S](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s), [§8.2.1 Định dạng trong DDR](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr), [§9.1 Quy ước cổng và thời gian](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian), [§10.1 Giới hạn quan sát qua cổng lõi](../design/compute_core/10-quan-sat.md#101-giới-hạn-quan-sát-qua-cổng-lõi). |
| 5B | [§0.2 Giao diện của lõi](../design/compute_core/00-ranh-gioi.md#02-giao-diện-của-lõi), [§1.3.1 Tham số lúc tổng hợp](../design/compute_core/01-tong-quan.md#131-tham-số-lúc-tổng-hợp), [§2.2 Biểu diễn số](../design/compute_core/02-so-hoc.md#22-biểu-diễn-số), [§2.3 Phép tính nền](../design/compute_core/02-so-hoc.md#23-phép-tính-cơ-bản), [§2.4 Cộng dồn](../design/compute_core/02-so-hoc.md#24-cộng-dồn), [§3.2 Bộ nhớ trên chip](../design/compute_core/03-du-lieu-bo-nho.md#32-bộ-nhớ-trên-chip), [§4.3 PE](../design/compute_core/04-matmul-os-g.md#43-pe), [§9.2.1 Cấu hình](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình), [§9.5 Nhãn và FIFO xả](../design/compute_core/09-giao-dien-noi-bo.md#95-tag-và-fifo-drain), [§9.6.2 Thời điểm giải phóng chỗ](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-giải-phóng-chỗ). |
| 5C · Lệnh và model | [§8.2 Bảng mô tả model](../design/compute_core/08-bo-dieu-phoi.md#82-bảng-mô-tả-model), [§8.3 Máy trạng thái của lệnh](../design/compute_core/08-bo-dieu-phoi.md#83-máy-trạng-thái-của-lệnh), [§8.4.3 Xác nhận kết quả](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả), [§8.5 Hoàn tất và báo lỗi](../design/compute_core/08-bo-dieu-phoi.md#85-hoàn-tất-và-báo-lỗi), [§9.2.2 Xác nhận](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận). |
| 5C · DMA và bộ đệm | [§3.1.5 Hệ số](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số), [§3.3 Sinh địa chỉ](../design/compute_core/03-du-lieu-bo-nho.md#33-sinh-địa-chỉ), [§4.8.1 Linear](../design/compute_core/04-matmul-os-g.md#481-linear), [§4.8.5 Chọn chế độ theo số token của phép](../design/compute_core/04-matmul-os-g.md#485-chọn-chế-độ-theo-số-token-của-phép), [§4.8.6 Layer cuối khi prefill](../design/compute_core/04-matmul-os-g.md#486-layer-cuối-khi-prefill), [Phần 5 DMA và nạp trước](../design/compute_core/05-dma.md), [§6.13.3 Bảng SiLU](../design/compute_core/06-hau-xu-ly.md#6133-bảng-silu), [§6.14.2 Bộ đệm bản ghi](../design/compute_core/06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi), [§6.15.2 Ghi logits](../design/compute_core/06-hau-xu-ly.md#6152-ghi-logits), [§9.3 DMA và các bộ đệm](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm). |
| 5C · Activation, KV và thống kê | [§3.2.3 Bộ đệm activation](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation), [§3.2.4 KV cache](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache), [§3.6.1 Bộ nhớ](../design/compute_core/03-du-lieu-bo-nho.md#361-bộ-nhớ), [§8.6 Clock enable theo khối](../design/compute_core/08-bo-dieu-phoi.md#86-clock-enable-theo-khối), [§9.4 Ghép hai toán hạng](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng), [§9.7.2 Ghi và đọc lại](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại), [§9.8 Tín hiệu đo](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo), [§10.3 Đếm chu kỳ và lưu lượng](../design/compute_core/10-quan-sat.md#103-đếm-chu-kỳ-và-lưu-lượng), [§10.4 Đọc bộ đếm](../design/compute_core/10-quan-sat.md#104-đọc-bộ-đếm). |
| 5D · Mảng và cấp/xả | [§4.2 Cấu trúc mảng](../design/compute_core/04-matmul-os-g.md#42-cấu-trúc-mảng), [§4.4 Truyền dữ liệu và cách dừng](../design/compute_core/04-matmul-os-g.md#44-truyền-dữ-liệu-và-cách-dừng), [§4.5 Bộ cấp cạnh trái](../design/compute_core/04-matmul-os-g.md#45-bộ-cấp-activation), [§4.6 Bộ cấp cạnh trên](../design/compute_core/04-matmul-os-g.md#46-bộ-cấp-trọng-số), [§4.7 Xả kết quả](../design/compute_core/04-matmul-os-g.md#47-drain-kết-quả), [§4.8.2 QK](../design/compute_core/04-matmul-os-g.md#482-qk), [§4.8.3 PV](../design/compute_core/04-matmul-os-g.md#483-pv), [§4.8.4 LM head](../design/compute_core/04-matmul-os-g.md#484-lm-head). |
| 5D · Hậu xử lý và ghi đích | [§2.6 Boundary và module](../design/compute_core/02-so-hoc.md#26-boundary-và-module), [§3.6.2 DSP48E2](../design/compute_core/03-du-lieu-bo-nho.md#362-dsp48e2), [§6.1 Cấu trúc](../design/compute_core/06-hau-xu-ly.md#61-cấu-trúc), [§6.2 Nhân–dịch khi xả](../design/compute_core/06-hau-xu-ly.md#62-requant-khi-drain), [§6.3 Cấp hệ số](../design/compute_core/06-hau-xu-ly.md#63-cấp-hệ-số), [§6.4 Lấy mục và giữ chỗ](../design/compute_core/06-hau-xu-ly.md#64-lấy-entry-và-giữ-chỗ), [§6.5 Ghi đích](../design/compute_core/06-hau-xu-ly.md#65-ghi-đích), [§6.6 Khớp tốc độ](../design/compute_core/06-hau-xu-ly.md#66-khớp-tốc-độ), [§6.7 Chỗ dành cho khối chuyên dụng](../design/compute_core/06-hau-xu-ly.md#67-chỗ-dành-cho-khối-chuyên-dụng), [§6.8 Điểm quan sát](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát), [§9.6.1 Máy trạng thái](../design/compute_core/09-giao-dien-noi-bo.md#961-máy-trạng-thái), [§9.7.1 Hệ số và các làn](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn). |
| 5E.1 · Embedding và RMSNorm | [§6.11.3 Bảng tổng bình phương](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương), [§6.12 RMSNorm](../design/compute_core/06-hau-xu-ly.md#612-rmsnorm), [§6.14 Khối ghi embedding](../design/compute_core/06-hau-xu-ly.md#614-khối-ghi-embedding), [§9.7.4 RMSNorm, SiLU và embedding](../design/compute_core/09-giao-dien-noi-bo.md#974-rmsnorm-silu-và-embedding). |
| 5E.2 · Q/K/V và RoPE | [§6.9 RoPE](../design/compute_core/06-hau-xu-ly.md#69-rope), [§7.1.2 Điểm chờ và chạy chồng lấp](../design/compute_core/07-lich-thuc-thi.md#712-điểm-chờ-và-chạy-chồng-lấp). |
| 5E.3 · Attention | [§6.10 Softmax](../design/compute_core/06-hau-xu-ly.md#610-softmax), [§9.7.3 Softmax và chuẩn hóa](../design/compute_core/09-giao-dien-noi-bo.md#973-softmax-và-chuẩn-hóa). |
| 5E.4 · Residual và FFN | [§6.11 Cộng residual](../design/compute_core/06-hau-xu-ly.md#611-cộng-residual), [§6.13 FFN](../design/compute_core/06-hau-xu-ly.md#613-ffn), [§7.2 Gộp phép và tensor không lưu](../design/compute_core/07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu). |
| 5E.5 · LM head và argmax | [§6.15 Argmax và logits](../design/compute_core/06-hau-xu-ly.md#615-argmax-và-logits). |
| 5F · Máy phát phép | [§7.1.1 Vòng lặp của một lượt](../design/compute_core/07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt), [§7.1.3 Khoảng dừng nhận W khi decode](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode), [§8.4 Máy phát phép](../design/compute_core/08-bo-dieu-phoi.md#84-scheduler), [§10.3.3 Phân thời gian theo phép và layer](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer). |

### Chặng 6 — Đặc tả theo nhánh kiểm toàn lõi

| Mốc | Mục đặc tả cần đọc kỹ |
|---|---|
| 6A | [§0.2.2 Cổng lệnh](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh), [§0.2.4 Cổng bộ nhớ](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ), [§3.5 Các đường truyền dữ liệu](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-truyền-dữ-liệu), [§5.2 Các luồng](../design/compute_core/05-dma.md#52-các-luồng). |
| 6B | [§0.1.4 Các trường hợp ở biên](../design/compute_core/00-ranh-gioi.md#014-các-trường-hợp-ở-biên), [§8.5.1 Trả token](../design/compute_core/08-bo-dieu-phoi.md#851-trả-token), [§10.2 Hành vi KV cache qua các lượt](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt). |
| 6C | [§8.2.2 Kiểm tra và giữ bảng](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng), [§8.3.1 Nhận lệnh](../design/compute_core/08-bo-dieu-phoi.md#831-nhận-lệnh), [§8.5.2 Dừng và phục hồi](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi), [§8.5.3 Mã và vị trí lỗi](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi), [§5.9 Lỗi phản hồi](../design/compute_core/05-dma.md#59-lỗi-phản-hồi). |
| 6D | [§0.3 S2–S3](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống), [§0.4 B0](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt), [§3.5 Lưu lượng DDR](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-truyền-dữ-liệu), [§5.4.5 Điều kiện để DDR không phải chờ](../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ), [§10.3–10.5 Bộ đếm](../design/compute_core/10-quan-sat.md#103-đếm-chu-kỳ-và-lưu-lượng). |
| 6E | [§0.3 S3–S4](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống), [§3.6 Tổng tài nguyên](../design/compute_core/03-du-lieu-bo-nho.md#36-tổng-tài-nguyên), [§4.3.1 DSP48E2](../design/compute_core/04-matmul-os-g.md#431-cấu-hình-dsp48e2). |
