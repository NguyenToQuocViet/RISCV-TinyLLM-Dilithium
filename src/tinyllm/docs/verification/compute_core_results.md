# Sổ kết quả kiểm chứng lõi TinyLLM — Chặng 5–6

Sổ ghi bằng chứng kiểm thử RTL, đo hiệu năng và tổng hợp của Chặng 5–6.
Trạng thái bàn giao nằm ở từng dòng trong [kế hoạch RTL](../plans/compute_core_rtl.md#theo-dõi-tiến-độ).
Điều kiện kiểm và liên kết DR nằm trong [kế hoạch kiểm thử](../plans/compute_core_verification.md).
Bằng chứng phần mềm Chặng 4 nằm trong [hồ sơ Chặng 4](stage4_software.md).

**Tình trạng** — [Mốc 5A đạt](#nghiệm-thu-5a) ở cấp hạ tầng, dữ liệu và nguồn giả.

## Phạm vi đã rà

Ghi riêng phạm vi đặc tả, DR, hai đầu giao diện và ca cần kiểm trước khi hiện
thực từng mốc. Ghi điểm còn mở để nối tiếp lần rà sau.

| Mốc | Bản đặc tả và phạm vi | DR, ca con và cấu hình đã rà | Điểm còn mở |
|---|---|---|---|
| 5A | Bản đặc tả rà soát Chặng 5–6. Chủ thiết kế đã duyệt [phạm vi 5A.1–5A.3](../notes/compute_core_5a_log.md#phạm-vi-5a-đã-duyệt) | CFG/PIPE trên mạch mẫu, PACK/G và V-MẪU, DMA/WRITE/FLOW/ERR trên nguồn giả | Bằng chứng trên RTL thật lấy tại các mốc dùng tương ứng. |
| 5A.1 | §0.2.1, §0.2.6, §0.5, §1.3.1, §9.1, §10.1. Đầu phát C++ giữ valid và mã qua chặn. Mạch mẫu nhận ở cạnh lên, phát kênh cố định đến hàng đợi C++ và kênh bắt tay đến bộ nhận C++ | DR-00-05–07, DR-09-03–06, quy ước DR-02-17–19. CFG hợp lệ/sai, PIPE liền/xen trống, chặn/nhả, reset/kill qua từng tầng, assertion và mẫu sai cạnh. LAT 0, 1, 3 trên mạch mẫu | CFG đầy đủ và độ trễ từng đường thật ở 5B trở đi. |
| 5A.3 | §0.2.4, §0.2.6, §5.3, §5.8–5.10. Nguồn DMA giả phát AR/AW/W và kiểm R/B. Mô hình DDR nhận ba kênh riêng, trả R/B từ đầu hàng đợi, reset cùng cạnh, giữ byte qua reset | DR-00-05–07, DR-00-27–36 và phần nợ của DR-00-40. DMA thứ tự/biên, WRITE AW trước/W trước/cùng cạnh, FLOW chặn riêng/phối hợp, ERR sớm/đảo thứ tự/thiếu-lặp last/mã 1–3/thu hồi/reset. Cổng đại diện 512/31/6, 8 đọc, 2 ghi | Cơ chế giữ chỗ và đích DMA thật, ma trận 36 cấu hình ở 5C.1. V-S2 trước 6D. |

### 5A.2 — Phạm vi đối chiếu trước hiện thực

Đối chiếu §1.3.2, §2.2–2.5, §3.1, §6.2.2, §6.8–6.9.2, §8.2.1,
§9.5.1, §10.1–10.2 và hợp đồng v2.0 §12.1 với hai kế hoạch và phạm vi đã duyệt.
PACK/G gồm DR-02-01, 03, 12, 15, 25–27; DR-03-01–07, 09–20
(gồm trường bảng và vùng logits khi xuất ảnh); DR-06-05, 29; DR-08-02–04.
Các ca con gồm hash/cấu hình, tile và byte, Q/K W và hệ số, hai bản W dùng
chung, lớp và dịch hệ số, từng LUT, bản ghi và đệm, bố trí và ảnh lỗi.
V-MẪU gồm đủ, bỏ, lặp, đảo trong một luồng, sai dấu, sai làn và lật bit.
Danh mục A-NUM lấy từng đại lượng ở §2 và §6, gắn điều kiện và mốc RTL.

Nguồn là W S8 theo hàng ra/cột vào, hệ số số nguyên và ROM gốc đã khóa hash.
Đích DDR là byte little-endian, từ 64 byte, mục căn 4096 byte, descriptor
TLLM v1 gồm 1024 U32 và 244 bản ghi với bảy tham số. Ảnh có địa chỉ gốc 0.
Bộ chạy nhận case.json v1 theo quy ước chung. Golden manifest v1 dùng đường
dẫn tương đối từ manifest, dữ liệu nguyên little-endian và metadata tên,
trục, shape, miền mã, điểm và lượt. Chỉ số dùng chiều gốc, token cục bộ kèm
vị trí tuyệt đối; áp π một lần khi giải drn_tag/cột/làn. KV tách K/V native
head, tiền tố trước và sau lệnh. Bản đồ vùng v1 chỉ định offset byte, kích
thước và quyền ghi cho mô hình DDR. Lịch chặn/tiêm lỗi theo phiên 1.

V-MẪU 5A.2 dùng mẫu phần mềm. Lấy mẫu thực theo valid/ready trước cạnh,
đọc kết quả giữ sau cập nhật; lấy bằng chứng nạp ở 5C.2/5C.3, số học
ở 5B/5D/5E, layer ở 5F.1 và toàn lõi tại 6A–6C.

## Đợt kiểm

Mỗi đợt có một mã và một hồ sơ có thể dùng để tái hiện. Ghi commit và phần sửa
chưa commit nếu có, công cụ, nguồn dựng, tham số thực, dấu vân tay dữ liệu,
lệnh, mã thoát, seed, giới hạn và nhật ký theo
[yêu cầu hồ sơ](../plans/compute_core_verification.md#đối-chiếu-tiêu-chí-cấp-chặng).
Đính [báo cáo nhận diện công cụ](rtl_toolchain.md) của máy đã chạy đợt đó và
ghi bản cài thực tế nếu khác cấu hình tham chiếu.

| Mã đợt | Phiên bản đã kiểm | Phạm vi và cấu hình | Thời điểm | Hồ sơ dựng và chạy |
|---|---|---|---|---|
| 5A1-SV | `ebd08ad` + mã 5A trong worktree, [SHA-256](../../tb/5a/evidence/source.sha256) | `pipe_sample`, LAT 0/1/3, seed 1234, 64 cạnh mỗi lượt | 2026-12-16 | [Toolchain](../../tb/5a/evidence/toolchain.log), [lệnh dựng/lint](../../tb/5a/evidence/build.log), [log](../../tb/5a/evidence/pipe.log), [VCD sai cạnh](../../tb/5a/evidence/pipe-wrong-edge.vcd) |
| 5A3-DDR | Cùng nguồn 5A1-SV | `ddr_sample`, nguồn giả, 512/31/6, hạn mức 8/2, seed 1234, bảo vệ 8192 cạnh | 2026-12-16 | [Log](../../tb/5a/evidence/ddr-local.log), [JSON](../../tb/5a/evidence/ddr-local.json), [lịch seed](../../tb/5a/evidence/ddr-seeded.schedule), [lịch thu hồi](../../tb/5a/evidence/ddr-drain.schedule), [VCD thu hồi](../../tb/5a/evidence/ddr-drain.vcd), [tệp ca lỗi](../../tb/5a/evidence/input-validation.log) |
| 5A3-JOIN | Cùng nguồn 5A1-SV, dữ liệu từ 5A.2 có hash trong JSON | `ddr_sample` và nguồn giả, mẫu nhỏ, ảnh model và tensor thật của 5A.2 | 2026-12-16 | [Lệnh chạy](../../tb/5a/README.md#dựng-sạch-và-chạy-lại), [JSON mẫu](../../tb/5a/evidence/ddr-5a2-example.json), [JSON ảnh model](../../tb/5a/evidence/ddr-5a2-packed.json), [JSON ca thật](../../tb/5a/evidence/ddr-5a2-generated.json), [VCD descriptor](../../tb/5a/evidence/ddr-5a2-generated.vcd) |
| 5A2-20261216 | `ebd08ad` + mã bàn giao trong worktree, [hash nguồn](../../tb/data5a/evidence/source-sha256.txt) | Artifact v2.0 theo `3c119d6`, CPU 4 luồng, PACK/G, V-MẪU phần mềm và ghép DDR nguồn giả 512/31/6, seed 1234 | 2026-12-16 | [Lệnh](../../tb/data5a/README.md#tái-tạo), [nguồn chuẩn](../../tb/data5a/evidence/reference-runs.log), [hash dữ liệu](../../tb/data5a/evidence/sha256.json), [toolchain](../../tb/data5a/evidence/toolchain.log), [A-NUM](compute_core_a_num.md) |
| 5A-CLOSE | `ebd08ad` + worktree có mã khớp hai bảng SHA-256 trên | Dựng sạch và lint `ddr_sample`, nguồn giả 512/31/6, hạn mức 8/2, bảo vệ 8192 cạnh. Kiểm lại hash artifact, ảnh DDR và vector | 2026-12-16 | [Lệnh và kết quả](../../tb/5a/evidence/5a-closure.log), [toolchain](../../tb/5a/evidence/5a-closure-toolchain.log) |

## Kết quả từng ca con

Ghi một dòng cho mỗi ca con ở cấp, cấu hình và phiên bản thực tế trong đợt.
Nếu chạy lại với kích thích hoặc seed khác, giữ kết quả của từng lượt.
Một lượt có thể liên kết nhiều DR trên cùng dòng. Nếu kết luận khác nhau giữa
các điều kiện kiểm trong lượt, ghi rõ điều kiện và DR tương ứng trong bằng
chứng. Hồ sơ chi tiết lưu kích thích, điều kiện đã kích hoạt, số mẫu dự kiến
và thực tế, số lần kiểm, sai lệch đầu tiên và liên kết nhật ký theo ca.

| Mã đợt | Ca con và biến thể | Cấp và cấu hình | DR và điều kiện đã kiểm | Kết luận | Bằng chứng hoặc lý do |
|---|---|---|---|---|---|
| 5A1-SV | `CFG-bad-lat--1` | B mẫu, LAT=−1 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `CFG-bad-lat-4` | B mẫu, LAT=4 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `CFG-good` | B mẫu, LAT=0 | DR-02-19, dựng mạch mẫu theo LAT | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-continuous` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-bubbles` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-stall` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-reset` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-kill` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `PIPE-assertion` | B mẫu, LAT=0 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt (bắt lỗi, mã -6) | [pipe-0.json](../../tb/5a/evidence/pipe-0.json) |
| 5A1-SV | `CFG-bad-lat--1` | B mẫu, LAT=−1 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `CFG-bad-lat-4` | B mẫu, LAT=4 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `CFG-good` | B mẫu, LAT=1 | DR-02-19, dựng mạch mẫu theo LAT | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-continuous` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-bubbles` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-stall` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-reset` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-kill` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `PIPE-assertion` | B mẫu, LAT=1 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt (bắt lỗi, mã -6) | [pipe-1.json](../../tb/5a/evidence/pipe-1.json) |
| 5A1-SV | `CFG-bad-lat--1` | B mẫu, LAT=−1 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `CFG-bad-lat-4` | B mẫu, LAT=4 | DR-02-19, dựng mạch mẫu theo LAT | Đạt (bắt lỗi, mã 1) | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `CFG-good` | B mẫu, LAT=3 | DR-02-19, dựng mạch mẫu theo LAT | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-continuous` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-bubbles` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-stall` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-reset` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-kill` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-assertion` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt (bắt lỗi, mã -6) | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A1-SV | `PIPE-wrong-edge` | B mẫu, LAT=3 | DR-00-05–07, DR-09-03–06, DR-02-17–19 trên mạch mẫu | Đạt (bắt lỗi, mã 1) | [pipe-3.json](../../tb/5a/evidence/pipe-3.json) |
| 5A3-DDR | `DMA-read-order` | DDR nguồn giả, 512/31/6 | DR-00-27–31, địa chỉ byte và nợ đọc nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `DMA-address-align` | DDR nguồn giả, 512/31/6 | DR-00-27–31, địa chỉ byte và nợ đọc nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `DMA-page-cross` | DDR nguồn giả, 512/31/6 | DR-00-27–31, địa chỉ byte và nợ đọc nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `WRITE-aw-first` | DDR nguồn giả, 512/31/6 | DR-00-32–34, địa chỉ/dữ liệu/last và phản hồi nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `WRITE-w-first` | DDR nguồn giả, 512/31/6 | DR-00-32–34, địa chỉ/dữ liệu/last và phản hồi nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `WRITE-same-edge` | DDR nguồn giả, 512/31/6 | DR-00-32–34, địa chỉ/dữ liệu/last và phản hồi nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `WRITE-missing-last` | DDR nguồn giả, 512/31/6 | DR-00-32–34, địa chỉ/dữ liệu/last và phản hồi nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `WRITE-early-last` | DDR nguồn giả, 512/31/6 | DR-00-32–34, địa chỉ/dữ liệu/last và phản hồi nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-unblocked` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-ar` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-aw` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-w` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-r` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-b` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-response-hold` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-seeded` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-seeded-replay` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-R-early` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-R-reorder` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-B-early` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-B-reorder` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-R-missing-last` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-R-repeat-last` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt (bắt lỗi, mã 1) | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-response-codes` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-drain` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `ERR-sync-reset` | DDR nguồn giả, 512/31/6 | DR-00-33, DR-00-35–36 và reset theo DR-00-40 ở nguồn giả | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-case-schedule` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `DDR-image-read` | DDR nguồn giả, 512/31/6 | DR-00-28, đọc một nhịp theo bản đồ vùng qua kênh R | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-DDR | `FLOW-replay-trace` | DDR nguồn giả, 512/31/6 | DR-00-06–07, DR-00-30–33, tiến độ khi nhả chặn | Đạt | [ddr-local.json](../../tb/5a/evidence/ddr-local.json) |
| 5A3-JOIN | `DDR-image-read/example` | DDR nguồn giả, 512/31/6 | Golden mẫu = −79 và 64 byte ảnh mẫu ở 0x0 | Đạt | [Vết giao dịch](../../tb/5a/evidence/ddr-5a2-example.log) |
| 5A3-JOIN | `DDR-image-read/packed` | DDR nguồn giả, 512/31/6 | Golden mẫu = −79 và 64 byte descriptor TLLM ở 0x0 | Đạt | [Vết giao dịch](../../tb/5a/evidence/ddr-5a2-packed.log) |
| 5A3-JOIN | `DDR-image-read/generated` | DDR nguồn giả, 512/31/6 | Golden emb_x [0,0] = −6 đọc từ tensors.bin. Giao dịch đọc 64 byte descriptor TLLM ở 0x0, AR tại cạnh 1 và R tại cạnh 2 | Đạt | [Log probe](../../tb/5a/evidence/ddr-5a2-generated.log), [log cả lượt](../../tb/5a/evidence/5a2-generated-run.log) |

Lệnh ghép dữ liệu thật chạy từ gốc repository và trả mã 0.

```bash
python3 src/tinyllm/tb/5a/run.py run --top ddr --case src/tinyllm/tb/data5a/generated/case.json
```

[Lượt thử lúc bộ xuất chưa có manifest](../../tb/5a/evidence/ddr-5a2-generated-attempt.log)
trả mã 1 ngay khi kiểm đầu vào. Lượt trên dùng manifest đã xuất xong.
Phạm vi bằng chứng là hạ tầng 5A, gồm pipeline mẫu và nguồn DDR giả.
Kiểm DMA thật với 36 cấu hình thuộc 5C.1. Hiệu chuẩn V-S2 tới hạn trước 6D.

| 5A2-20261216 | Nguồn, pytest, golden.verify | G, artifact v2.0, record 0 | DR-02-01,03. Bốn hash tệp và hai hash LUT khớp. 288 bài pytest. Golden so 453 tên ở mỗi lượt, gồm T=512, 1, 63+1+1 và 511+1 | Đạt | [Lệnh và số mã](../../tb/data5a/evidence/reference-runs.log) |
| 5A2-20261216 | Golden block/layer/chuỗi | G, 30 layer | 16 ca khối, 13 lượt, 8439 tensor. So metadata từng tên/trục/miền, logits cuối, ID và tiền tố KV. Smoke T=3+1; GEN-EOS/LIMIT/CTX và tiền tố selection thứ hai | Đạt | [Vector](../../tb/data5a/evidence/vectors.log), [đọc lại](../../tb/data5a/evidence/golden-payload.log) |
| 5A2-20261216 | PACK-tile/W8 | G, mỗi bố trí | DR-03-01,02,04–07. 162.791.424 byte W đóng gói, gồm 13.271.040 byte Q/K và 28.311.552 byte cho mỗi bản embedding/LM. Giải về tọa độ gốc | Đạt | [Số lần so theo bố trí](../../tb/data5a/evidence/pack.json) |
| 5A2-20261216 | PACK-hệ số | G, mỗi bố trí | DR-02-12,15,25; DR-03-09–13,15,18–19; DR-06-05. 353.131 cặp M/s, gồm 23.040 cặp Q/K hoán vị, epsilon, đệm và bỏ smoothing đồng nhất. Kiểm cận shift của norm và PV | Đạt | [Kết quả](../../tb/data5a/evidence/pack.json) |
| 5A2-20261216 | PACK-LUT | G, mỗi bố trí | DR-02-26–27; DR-03-11–12,16–17; DR-06-29. 32.768 C/S; 34.560 ô mũ, 270 ô 0 và 270 điểm cắt; 193 nút và 196.608 mã nội suy R192; 122.880 mã SiLU | Đạt | [Kết quả](../../tb/data5a/evidence/pack.json) |
| 5A2-20261216 | PACK-bảng/vùng | G, liền, có khe, đảo | DR-03-01–03,14–15,20; DR-08-02–04. 1.024 từ, 244 mục và chỉ số u, bảy tham số, địa chỉ, độ dài và trường dự phòng, đệm và 128 byte canh logits. Bảng lệch trang ở ảnh đảo | Đạt | [Ba bố trí và hash](../../tb/data5a/evidence/pack.json) |
| 5A2-20261216 | PACK-biên và ảnh lỗi | G, tệp/dữ liệu có tiêm lỗi | 17 điều kiện đầu vào/miền, 37 phép đổi byte trên ảnh với kết quả riêng, hai ảnh lỗi đã xuất. CMD và ERR có biến thể cấu hình. Mã tác động LOAD/BAD thiết kế cho ca sau | Đạt | [Điều kiện và chẩn đoán](../../tb/data5a/evidence/pack.json), [hash ảnh](../../tb/data5a/evidence/sha256.json) |
| 5A2-20261216 | V-MẪU sạch | Tự kiểm phần mềm | Khôi phục nhãn/cột/làn, π, bỏ làn che, chấp nhận đổi xen kẽ hai luồng độc lập | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU bỏ | Tự kiểm phần mềm | Mẫu thiếu ở cuối lượt | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU lặp | Tự kiểm phần mềm | Khóa đã nhận lặp lại | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU đảo | Tự kiểm phần mềm | Đổi thứ tự trong cùng luồng | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU sai dấu | Tự kiểm phần mềm | S8 −79 bị đọc thành U8 177 | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU sai làn | Tự kiểm phần mềm | Đổi làn 0 thành 3 | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | V-MẪU lật bit | Tự kiểm phần mềm | Đổi bit thấp của mã quan sát | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json) |
| 5A2-20261216 | Ghép 5A.1/5A.3 | Verilator 5.020, nguồn DDR giả, seed 1234 | Mẫu emb_x [0,0] = −6 đọc từ payload. TLLM ở 0x0, AR cạnh 1, R cạnh 2, đúng 64 byte, một lượt đọc | Đạt | [Log](../../tb/data5a/evidence/DDR-image-read.log), [VCD](../../tb/data5a/evidence/DDR-image-read.vcd), [ca](../../tb/data5a/generated/case.json) |
| 5A2-20261216 | Giao diện tệp thiếu/sai | Bộ chạy, trước mô phỏng | Từng đường dẫn golden, ảnh, map, lịch. Bốn tệp thiếu, ba schema sai, ảnh rỗng. Mỗi ca trả mã 1 và có chẩn đoán | Đạt | [Log](../../tb/data5a/evidence/input-validation.log) |
| 5A-CLOSE | `ddr-r-delay-1` | DDR nguồn giả, 512/31/6 | DR-00-28–33, R đầu sau 1 cạnh. Đủ 3 AR, 5 R, 2 AW, 4 W và 2 B | Đạt | [Log](../../tb/5a/evidence/5a-closure.log) |
| 5A-CLOSE | `ddr-r-delay-301` | DDR nguồn giả, 512/31/6 | DR-00-28–33, R đầu sau 301 cạnh, nợ đọc đạt 3. Đủ 3 AR, 5 R, 2 AW, 4 W và 2 B | Đạt | [Log](../../tb/5a/evidence/5a-closure.log) |
| 5A-CLOSE | `ddr-r-delay-1024` | DDR nguồn giả, 512/31/6 | DR-00-28–33, R đầu sau 1024 cạnh, nợ đọc đạt 3. Đủ 3 AR, 5 R, 2 AW, 4 W và 2 B | Đạt | [Log](../../tb/5a/evidence/5a-closure.log) |
| 5A-CLOSE | `ddr-image-contiguous` | DDR nguồn giả, 512/31/6 | DR-00-28–29, trả đúng 64 byte descriptor tại địa chỉ 0. Đọc lại trực tiếp mẫu golden `emb_x[0,0] = −6` | Đạt | [Log](../../tb/5a/evidence/5a-closure.log) |
| 5A-CLOSE | `ddr-image-reversed` | DDR nguồn giả, 512/31/6 | DR-00-28–29, trả đúng 64 byte descriptor tại địa chỉ 64 của ảnh bố trí đảo | Đạt | [Log](../../tb/5a/evidence/5a-closure.log) |

Ca ghép dùng lệnh dưới đây từ gốc repository, mã thoát 0.

```bash
python3 src/tinyllm/tb/5a/run.py run --top ddr --case src/tinyllm/tb/data5a/generated/case.json
```

Bằng chứng 5A.2 kết thúc ở dữ liệu và hạ tầng lấy mẫu. Các điểm số học trên
RTL thật, đọc đủ 4 KiB ở điều phối, kiểm vùng biên theo MEM_AW, nạp RAM,
lịch BAD và thử lỗi từ cổng thật theo [danh mục A-NUM](compute_core_a_num.md)
và các mốc 5B–6C. Phần mềm đã kiểm khôi phục độc lập toàn ảnh; ca ghép
mô hình DDR kiểm một beat descriptor. Ba cấu hình thử bố trí dùng bus
512 bit; ma trận DMA thực hiện tại 5C.1.

Dùng [quy tắc kết luận từng ca](../plans/compute_core_verification.md#kết-luận-từng-ca).
Giữ bằng chứng của lượt cũ và ghi lý do khi kết quả mất hiệu lực. Khi rà
nghiệm thu một mốc, dùng [ma trận truy vết](../plans/compute_core_verification.md#ma-trận-truy-vết)
để tìm các DR còn thiếu ca hoặc cấp kiểm bắt buộc. Ghi phần thiếu ở dòng mốc
hoặc trong hồ sơ nghiệm thu được liên kết từ dòng đó.

## Nghiệm thu 5A

Chốt 5A đạt ngày 2026-12-16 trên `ebd08ad` cùng mã trong worktree khớp hai
bảng hash nguồn. Dùng kết quả dựng sạch và các ca CFG/PIPE của 5A1-SV, kết
quả kiểm nguồn, PACK và V-MẪU của 5A2-20261216, cùng các ca nguồn giả và
ghép dữ liệu thật của 5A3-DDR và 5A3-JOIN.

Đợt 5A-CLOSE so lại bốn hash đầu vào và 15 hash đầu ra. Đợt dựng sạch DDR,
kiểm trễ 1/301/1024 cạnh và đọc descriptor từ hai ảnh thật đều kết thúc
với mã 0. Đợt chạy tuần tự với quota 25% của một CPU logic. Thời gian
1 phút 23 giây và RSS đỉnh khoảng 248 MiB. Lệnh, lịch đã giải và waveform
được lưu tại `/ssd3/workspaces-ssd/hunglnh/.tinyllm-5a-close.ZgW8F9/` trên
máy chạy. [Log xác nhận](../../tb/5a/evidence/5a-closure.log)

Bàn giao bộ chạy cho 5B.1. Kiểm XSim/UNISIM và chế độ RAM khi khối sử dụng
tương ứng được hiện thực ở 5B. Quét cấu hình với DMA thật ở 5C.1, kiểm nạp
model ở 5C.2 và hiệu chuẩn S2 trước 6D. Dùng danh mục A-NUM khi gắn từng
điểm kiểm vào RTL.

## Đo hiệu năng và tổng hợp

Ghi tính hợp lệ của phép đo và kết luận đối chiếu mục tiêu ở hai cột riêng.
Đính bảng chu kỳ và lưu lượng theo lệnh, hoặc báo cáo tài nguyên và ràng buộc
tổng hợp theo loại phép đánh giá.

| Mã đợt | Phép đo hoặc tổng hợp | Tính hợp lệ | Kết quả so với B0 hoặc S4 khi áp dụng | Báo cáo |
|---|---|---|---|---|
