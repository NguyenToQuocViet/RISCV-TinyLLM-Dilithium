# Nhật ký mốc 5A của lõi TinyLLM

[Nhật ký hiện thực](compute_core_implementation_log.md) lưu tóm tắt bàn giao.
[Sổ kết quả](../verification/compute_core_results.md) lưu hồ sơ từng ca.

## 2026-12-16 — Chuẩn bị 5A

### Phạm vi 5A đã duyệt

| Nhánh | Mục đọc và yêu cầu cần rà | Bằng chứng 5A |
|---|---|---|
| 5A.1 | [§0.2.1, §0.2.6 và §0.5](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung), [§9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian), [§10.1](../design/compute_core/10-quan-sat.md#101-lấy-mẫu-trong-mô-phỏng). Rà DR-00-05–07 và DR-09-03–06 về cạnh lấy mẫu, bắt tay, kênh cố định, reset và hủy. Mạch mẫu pipeline dùng quy ước của DR-02-17–19. Xem §1.3.1 để chọn cấu hình đại diện. | CFG/PIPE trên mạch mẫu, có cấu hình hợp lệ, cấu hình sai, dòng liên tiếp và xen trống, chặn rồi nhả, reset/kill khi còn dữ liệu. Bộ kiểm bắt lỗi assertion và lỗi lấy mẫu sai phía cạnh. |
| 5A.2 | [§2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), [§3.1](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr), [§6.8–6.9.2](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát), [§8.2.1](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr), [§10.1–10.2](../design/compute_core/10-quan-sat.md#101-lấy-mẫu-trong-mô-phỏng) và [hợp đồng số học §12.1](../design/numerical_contract.md#121-bộ-tham-số-và-artifact-v20). Rà các dòng PACK ở §2, §3, §6 và §8 của ma trận, gồm cận hệ số, tile và byte, hoán vị Q/K, W dùng chung, LUT và bảng model. Dùng §1.3.2 cho bảy trường tham số và §9.5.1 khi xác định khóa tọa độ từ nhãn. | PACK/G trên dữ liệu gốc đã xác minh, ảnh hợp lệ và biến thể lỗi. V-MẪU tự kiểm bằng mẫu bỏ, lặp, đảo, sai dấu, sai làn và lật bit. Có mẫu cấp khối, layer, prefill/decode và KV trước/sau. Lập danh mục A-NUM theo từng đại lượng và gắn mốc kiểm RTL tương ứng. |
| 5A.3 | [§0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) và §0.2.6. Rà DR-00-27–36 về địa chỉ byte, độ dài, biên 4 KiB, thứ tự giao dịch, hạn mức và lỗi, cùng quy tắc bắt tay và reset chung. Đọc §5 theo đường đang kiểm khi ghép DMA thật ở 5C.1. | DMA/WRITE/FLOW/ERR với nguồn giả. Kiểm đọc đúng thứ tự, ba thứ tự nhận địa chỉ và dữ liệu ghi, phản hồi sớm nhất đúng cạnh, sai thứ tự, thiếu/lặp `last`, chặn độc lập, lỗi phản hồi, thu hồi nợ và reset đồng bộ. Ghi rõ phép kiểm mô hình và cấp ghép. V-S2 tới hạn trước 6D. |

Tra ca con trong [kế hoạch kiểm thử](../plans/compute_core_verification.md)
và bắt đầu từ [ma trận truy vết](../plans/compute_core_verification.md#ma-trận-truy-vết)
khi cần kiểm chính xác một DR. Mỗi phiên rà các cổng của hai đầu đang dùng
và ghi phạm vi đã rà trước khi hiện thực. Với DR thuộc DUT thật, ghi nơi
sẽ lấy bằng chứng khi ghép khối. Chủ thiết kế đã duyệt phạm vi 5A.

### Cách kiểm và ghi hồ sơ đã duyệt

- Giữ các phép kiểm bắt lỗi độc lập, đối chiếu từng bit, thử các biên có ý
  nghĩa, kiểm hồi quy theo ảnh hưởng và chạy sạch khi nghiệm thu.
- Một lượt có thể kích hoạt nhiều điều kiện. Để bộ chạy tự xuất từng mã
  ca con, trạng thái, số lần trúng và sai lệch đầu tiên. Tái dùng mã đợt,
  log và bản kê cấu hình chung cho các DR được cùng lượt chứng minh.
  Giữ waveform ngắn quanh sai lệch hoặc một giao dịch minh họa.
- Thử các đường và cấu hình đại diện khi tự kiểm hạ tầng 5A. Đặt ma trận
  36 tổ hợp tham số DMA ở 5C.1, nơi có DUT thật. Chọn cấu hình các bài toàn
  lõi theo bảng ca tương ứng. Theo dõi từng cận A-NUM bằng bộ kiểm tái dùng
  khi có cùng cơ chế kiểm và tín hiệu quan sát phù hợp.
- Ở 6D, V-HĐ dùng số hàng hoạt động, tích hữu ích và lượt đọc/ghi từng bank.
  Đếm chuyển bit là phép chẩn đoán tùy chọn. Điều kiện cửa sổ đo theo
  [§10.5](../design/compute_core/10-quan-sat.md#105-đối-chiếu-hiệu-năng-và-hoạt-động-chuyển-mạch).

### Máy chạy và nguồn W8

- Baseline làm việc tại `ebd08ad` trên `tinyllm`. Dùng `3c119d6` làm
  mốc tái tạo, đối chiếu hash với bản ghi cố định ở commit đó.
- Máy `vsi.es` dùng Verilator 5.020 và G++ 13.3.0. Đã xác nhận Vivado
  2024.2 build 5239630, cùng các trình `xsim`, `xvlog`, `xelab`.
  Cấu hình cục bộ trỏ tới `/ssd3/tools/Vivado/2024.2/settings64.sh`.
  Đã chạy thử `xvlog -sv probe.sv`, `xelab probe -s probe_sim` và
  `xsim probe_sim -runall` qua [launcher](../verification/rtl_toolchain.md).
  Cả ba lệnh có mã thoát 0, mô phỏng nhận đúng bit X trong mạch mẫu.
  Đây là phép thử công cụ. 2023.2 là bản tham chiếu hiện hành.
  Việc dùng bằng chứng 2024.2 để nghiệm thu cần chủ thiết kế chấp nhận
  sau các ca kiểm backend tương ứng.
- **W8 đã khôi phục và khớp từng byte theo SHA-256.** Trong checkout riêng
  tại `3c119d6`, nạp checkpoint cache ở revision
  `93efa2f097d58c2a74874c7e644dbc9b0cee75a2` và qparams đóng băng tại
  `candidates/w8a12kv8_smoothquant_shared/`. Dùng cùng bước khởi tạo
  `PTQAdapter` và hàm `prepare_shared_weights` của mã gốc để xuất W8.
  Bản xuất và tệp đã đặt vào `results/numerical/shared_smooth/artifact_fold/`
  đều có SHA-256
  `c7cb6163c8c9b83a2d7b944566e6c363effa3d49bc25fa562ce0c83b58534d10`.
  `config.json`, `coefficients.safetensors` và token selection cũng khớp
  các hash tham chiếu. Đọc lại được 211 tensor INT8 với 134.479.872 byte mã,
  gồm ma trận dùng chung cho embedding và LM head kích thước 49.152 × 576.
- Hồ sơ cục bộ ở `/ssd3/workspaces-ssd/hunglnh/.tinyllm-5a-w8.z7q7wI/`.
  `recovery.log` ghi lượt hiệu chuẩn lại đã dừng sớm (mã thoát 143).
  `frozen-qparams-export.log` ghi lượt xuất trực tiếp đầu tiên gặp lỗi
  import PyTorch (mã thoát 1). `frozen-qparams-retry.log` ghi lượt đổi
  thứ tự import theo entry point gốc thành công (mã thoát 0), kèm hash
  gốc và hash thực. Có thể chạy lại bằng `export_frozen_weights.py`
  và `check_recovery.py` trong cùng thư mục. Lượt này xác minh dữ liệu đầu
  vào. Phiên 5A.2 tiếp tục xuất mẫu golden, PACK và V-MẪU.
- Với safetensors 0.5.3, thử ghi 32 lần cùng tensor INT8 nhỏ và cùng hai khóa
  metadata mà bộ xuất W8 dùng. Kết quả có hai header và hai SHA-256 toàn
  tệp, trong khi tất cả mã tensor đọc lại đều giống nhau. Nếu W8 tái tạo
  khác hash, lưu hash thực và hash gốc, kiểm header, tên, kiểu, hình dạng
  và từng byte tensor trước khi kết luận nguyên nhân. So với tệp gốc hoặc
  dấu vân tay nội dung chuẩn được tạo từ bản gốc. Một cách xác minh khác là
  thử lại cách tuần tự hóa metadata và kiểm SHA-256 toàn tệp với mốc gốc.
  Nếu kết quả vẫn khác, đánh dấu dữ liệu chưa đủ điều kiện PACK và giữ nguyên
  hash lịch sử. Hai máy đọc hồ sơ theo đúng hash của artifact thực sự đã chạy.
  W8 khôi phục trong lượt này đã khớp hash gốc ngay ở bản xuất.

## 2026-12-16 — Bàn giao phiên 1, 5A.1 và 5A.3

Trên `tinyllm` tại `ebd08ad` cùng thay đổi chưa commit, Verilator 5.020 và
G++ 13.3.0 đã dựng sạch và lint mạch mẫu ở LAT 0/1/3 cùng top DDR 512/31/6.
Bộ chạy mở `case.json` v1, giải đường dẫn từ thư mục tệp ca và tự ghi kết
quả từng ca con. Lịch chặn/lỗi lưu cùng chứng cứ để phát lại. Ca ghép 5A.2
đọc mã emb_x −6 từ tensor thật và so đúng 64 byte descriptor qua kênh R.

Xem [lệnh chạy](../../tb/5a/README.md#dựng-sạch-và-chạy-lại) và
[sổ kết quả](../verification/compute_core_results.md#đợt-kiểm). Bằng chứng
5A dùng mạch mẫu và nguồn giả. Nối DMA thật và chạy ma trận 36 cấu hình ở
5C.1. Hiệu chuẩn V-S2 trước 6D.

## 2026-12-16 — Bàn giao phiên 2, 5A.2

Trên `tinyllm` tại `ebd08ad` cùng thay đổi chưa commit, bốn SHA-256
đầu vào khớp `3c119d6`. Pytest qua 288 bài và golden.verify khớp mã
integer cho prefill/decode. Đã xuất vector cấp khối, layer và chuỗi
với logits, ID, KV trước/sau. Bộ ghi và đọc DDR dùng hai ánh xạ độc lập,
qua PACK/G ở ba bố trí; bộ đối chiếu phát hiện đủ sáu lỗi V-MẪU.

Bàn giao tại [tb/data5a](../../tb/data5a/README.md), gồm lệnh tái tạo,
[hash](../../tb/data5a/evidence/sha256.json) và
[ca ghép](../../tb/data5a/generated/case.json). Ca mô hình DDR đọc mã
emb_x −6 từ payload và so đúng 64 byte descriptor ở địa chỉ 0.
Phạm vi và kết quả chi tiết nằm trong [sổ kết quả](../verification/compute_core_results.md#đợt-kiểm).
Lấy bằng chứng tại DUT theo [danh mục A-NUM](../verification/compute_core_a_num.md)
và các mốc 5B–6C.
