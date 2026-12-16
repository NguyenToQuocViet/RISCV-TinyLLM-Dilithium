# Sổ kết quả kiểm chứng lõi TinyLLM — Chặng 5–6

Sổ ghi bằng chứng kiểm thử RTL, đo hiệu năng và tổng hợp của Chặng 5–6.
Trạng thái bàn giao nằm ở từng dòng trong [kế hoạch RTL](../plans/compute_core_rtl.md#theo-dõi-tiến-độ).
Điều kiện kiểm và liên kết DR nằm trong [kế hoạch kiểm thử](../plans/compute_core_verification.md).
Bằng chứng phần mềm Chặng 4 nằm trong [hồ sơ Chặng 4](stage4_software.md).

**Tình trạng** — [Mốc 5A đạt](#nghiệm-thu-5a) ở cấp hạ tầng, dữ liệu và nguồn giả.

## Phạm vi đã rà

Ghi riêng phạm vi đặc tả, DR, hai đầu giao diện và ca cần kiểm trước khi hiện
thực từng mốc. Ghi điểm còn mở để nối tiếp lần rà sau.

Các số mục §10.1–10.2 trong hồ sơ 5A dưới đây theo bản đặc tả tại
`5a29e1c`. Quy tắc
[lấy mẫu](../plans/compute_core_verification.md#lấy-mẫu-và-báo-sai-lệch) và
[ánh xạ tensor](../plans/compute_core_verification.md#ánh-xạ-các-tensor-có-tên-trong-configformats)
hiện nằm trong kế hoạch kiểm thử.

| Mốc | Bản đặc tả và phạm vi | DR, ca con và cấu hình đã rà | Điểm còn mở |
|---|---|---|---|
| 5A | Bản đặc tả rà soát Chặng 5–6. Chủ thiết kế đã duyệt phạm vi 5A.1–5A.3 ngày 2026-12-16 | CFG/PIPE trên mạch mẫu, PACK/G và V-MẪU, DMA/WRITE/FLOW/ERR trên nguồn giả | Bằng chứng trên RTL thật lấy tại các mốc dùng tương ứng. |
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

Hồ sơ chạy giữ kết quả từng ca con theo DR, cấp, cấu hình và phiên bản, cùng
kích thích, số mẫu, số lần kiểm và sai lệch đầu tiên. Mỗi dòng tóm tắt bên dưới
dẫn tới hồ sơ tương ứng. Dùng [quy tắc kết luận từng ca](../plans/compute_core_verification.md#kết-luận-từng-ca)
khi ghi và rà kết quả. Giữ kết quả cũ cùng lý do khi mất hiệu lực.

| Đợt | Phạm vi đã chứng minh | Kết luận | Chi tiết |
|---|---|---|---|
| 5A1-SV | CFG/PIPE trên mạch mẫu ở LAT 0, 1 và 3. Phát hiện LAT −1 và 4, bắt lỗi assertion và lấy mẫu sai cạnh | Đạt | [LAT 0](../../tb/5a/evidence/pipe-0.json), [LAT 1](../../tb/5a/evidence/pipe-1.json), [LAT 3](../../tb/5a/evidence/pipe-3.json) |
| 5A3-DDR | Thứ tự và biên DMA, ba thứ tự nhận kênh ghi, chặn, phát lại lịch, phản hồi, thu hồi và reset ở cổng 512 bit với nguồn giả | Đạt | [Kết quả từng ca](../../tb/5a/evidence/ddr-local.json), [tệp vào sai](../../tb/5a/evidence/input-validation.log) |
| 5A3-JOIN | Bộ chạy đọc đúng mẫu golden và 64 byte qua mô hình DDR, gồm mẫu phần mềm, ảnh model và tensor thật | Đạt | [Mẫu](../../tb/5a/evidence/ddr-5a2-example.json), [ảnh model](../../tb/5a/evidence/ddr-5a2-packed.json), [ca thật](../../tb/5a/evidence/ddr-5a2-generated.json) |
| 5A2-20261216 | Xác minh artifact v2.0. 288 bài pytest và đối chiếu 453 biên số học mỗi lượt prefill/decode. Xuất 16 ca khối, 13 lượt và 8.439 tensor | Đạt | [Ca chuẩn](../../tb/data5a/evidence/reference-runs.log), [vector](../../tb/data5a/evidence/vectors.log), [đọc lại](../../tb/data5a/evidence/golden-payload.log) |
| 5A2-20261216 | PACK/G giải ngược độc lập ba bố trí DDR. Kiểm tile W8, hệ số, LUT, bảng model, vùng và phần đệm. Ghi 17 điều kiện đầu vào/miền và 37 phép đổi byte trên ảnh | Đạt | [Kết quả PACK](../../tb/data5a/evidence/pack.json), [hash ảnh](../../tb/data5a/evidence/sha256.json) |
| 5A2-20261216 | V-MẪU trên phần mềm và bắt đủ sáu lỗi cài trước. Ca ghép thật đọc mã `emb_x[0,0] = −6` và 64 byte descriptor | Đạt | [V-MẪU](../../tb/data5a/evidence/v-mau.json), [ca ghép](../../tb/data5a/evidence/ddr-3.json), [tệp vào sai](../../tb/data5a/evidence/input-validation.log) |
| 5A-CLOSE | Dựng sạch DDR, kiểm trễ đọc 1, 301 và 1024 cạnh, descriptor ở địa chỉ 0 và 64, và 19 SHA-256 | Đạt | [Log xác nhận](../../tb/5a/evidence/5a-closure.log) |

Bảng truy vết từng ca con của 5A trước khi gộp có trong
`git show 5a29e1c:src/tinyllm/docs/verification/compute_core_results.md`.
Khi chốt mốc tiếp theo, đối chiếu phạm vi DR qua
[ma trận truy vết](../plans/compute_core_verification.md#ma-trận-truy-vết)
và hồ sơ ca tương ứng.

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
