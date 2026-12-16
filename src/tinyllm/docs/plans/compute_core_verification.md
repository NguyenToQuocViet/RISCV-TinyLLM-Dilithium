# Kiểm thử và đánh giá lõi TinyLLM ở Chặng 5–6

**Kế hoạch Chặng 5–6.** Mốc phần mềm là `3c119d6`. Các ca RTL, assertion và lượt đo
dưới đây là nội dung dự kiến. Bằng chứng Chặng 4 ghi riêng trong [hồ sơ phần mềm](../verification/stage4_software.md).
[Trình tự ghép](compute_core_rtl.md)
quy định khi nào cần từng phép kiểm. Mục tiêu và quyền quyết định chuyển chặng
theo [PLAN](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối) và [D04–D08](../DECISIONS.md#d04-hoàn-thành-đặc-tả-thiết-kế-trước-khi-viết-rtl-đầy-đủ).
Ghi tóm tắt kết quả Chặng 5–6 và liên kết tới bằng chứng trong
[sổ kết quả](../verification/compute_core_results.md).
Xem trạng thái bàn giao từng mốc tại [kế hoạch RTL](compute_core_rtl.md#theo-dõi-tiến-độ).

- [Môi trường và dữ liệu](#môi-trường-và-cách-chạy) · [Đóng gói](#dữ-liệu-và-ảnh-ddr) · [Đối chiếu](#đối-chiếu-theo-tọa-độ)
- [Ca nền](#ca-nền-và-giao-diện) · [Đường tính](#ca-đường-tính) · [Ghép và phục hồi](#ca-ghép-và-phục-hồi)
- [Đo](#bộ-đếm-và-hiệu-năng) · [Tổng hợp](#tổng-hợp-ooc) · [Nghiệm thu](#hồi-quy-và-nghiệm-thu) · [Ma trận](#ma-trận-truy-vết)

## Môi trường và cách chạy

Theo [§0.5](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung), dùng SystemVerilog
và Verilator. Cấu hình hồi quy dùng Verilator 5.020, G++ 13.3.0 trên Linux x86-64,
trình điều khiển C++ và assertion SystemVerilog. Ở mốc 5A phải xác nhận phiên bản
thực tế với phép kiểm nhỏ có chủ ý làm trượt assertion và kiểm lấy mẫu hai phía
cạnh. Nếu một thuộc tính không được hỗ trợ, viết bộ theo dõi tương đương, kiểm
lại bằng lỗi cài trước. Lưu phiên bản đầy đủ, tùy chọn biên dịch và danh sách
assertion đã bật. Dùng XSim của Vivado 2023.2 để kiểm bốn trạng thái và
thư viện UNISIM để đối chiếu DSP48E2. Dùng Vivado **2023.2** cho OOC.

Trước khi chạy trên mỗi máy, dùng [bộ chọn công cụ cục bộ](../verification/rtl_toolchain.md)
để xác nhận đường dẫn và phiên bản thực, rồi lưu báo cáo cùng hồ sơ đợt kiểm.
Nếu dùng bản khác cấu hình tham chiếu, ghi rõ phạm vi của kết quả và kiểm lại
theo thủ tục trong hướng dẫn trước khi dùng bằng chứng để nghiệm thu.

| Mã | Cấu hình dùng trong ma trận |
|---|---|
| G | Công cụ trên máy tính và bộ tham số gốc, ảnh tốt và từng biến thể hỏng |
| B | Khối hoặc hai đầu ghép thật đang kiểm, phần còn thiếu do testbench lái. Dùng giá trị mặc định và biến thể nêu ở ca |
| V | Như B. Ở 5C.1 với DMA thật, quét 36 cấu hình theo độ rộng/độ dài (128/8, 256/7, 512/6), `MEM_AW` 28 hoặc 31, hạn mức đọc 1, 3 hoặc 8 và ghi 1 hoặc 2. Bổ sung ca địa chỉ rộng và độ sâu đệm theo CFG/DESC |
| L | Một decoder layer thật, lần lượt dùng chỉ số 0, 1, 29 và dữ liệu tương ứng. Kiểm thêm ghép hai layer kề |
| C | Toàn lõi 30 layer với ảnh gốc đã kiểm và cấu hình mặc định bên dưới, trừ các biến thể ghi rõ ở bảng ca toàn lõi. Kiểm nguồn và đích luôn sẵn sàng rồi thử có chặn. Chỉ LOAD/BAD chức năng dùng ảnh thử riêng có dấu nhận dạng |
| S | C ở 300 MHz giả định với [lịch DDR danh định](#điều-kiện-s2-và-b0) đã hiệu chuẩn. Chặn và tiêm lỗi để kiểm chức năng được chạy riêng |
| U | Toàn lõi cùng bộ tham số tổng hợp của C, Vivado OOC trên U200 |

Cấu hình gốc theo [§1.3](../design/compute_core/01-tong-quan.md#13-tham-số-toàn-cục)
và [§0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ).
Dùng (N_LAYER, D_MODEL, D_FF, N_HEAD, N_KV_HEAD, D_HEAD, VOCAB) =
(30, 576, 1536, 9, 3, 64, 49152), batch 1, context 512, mảng 9 × 64,
3 nhóm × 3 hàng,
đệm W 196608 byte, `DMA_STAGE_WORDS=64`, cổng 512/31/6 bit, hạn mức 8/2,
`A_TREE_LAT=1`, `DRN_FIFO_DEPTH=128`, `PP_OUT_DEPTH=EG_FIFO_DEPTH=32`,
`EMB_FIFO_DEPTH=EMB_LAT+2`. Mỗi lần dựng xuất giá trị thực
của mọi `LAT`, `*_LAT`, `P0_DELAY`, `S_MIN/MAX`, độ sâu và tùy chọn primitive.
Theo [DR-02-19](../design/compute_core/02-so-hoc.md#234-hiện-thực-các-phép-tính-nền),
dùng pipeline mặc định và kiểm `LAT` khai báo với số tầng thực. Nếu đặc tả
không ấn định giá trị mặc định, chọn độ trễ phù hợp
[§9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ).
Dùng cùng độ trễ đã kiểm ở mô phỏng và OOC. Thực hiện quyết định về timing
trong [D07](../DECISIONS.md#d07-thời-điểm-chốt-đặc-tả-nội-bộ-lõi-tính-toán-tinyllm).

**Trình tự dự kiến** từ `src/tinyllm/`. Chưa có bộ chạy hoặc danh sách tệp RTL
hoàn chỉnh. Dưới đây là mẫu lệnh khi đã có đầu vào. `FILES` là danh sách
nguồn theo thứ tự package, mô hình thiết bị, RTL và bộ kiểm mô phỏng, gồm
tùy chọn tham số. `TOP` là tên khối kiểm, `DRIVER` là đường dẫn tuyệt đối
tới mã C++, `BUILD` tách theo cấu hình. Bộ chạy dự kiến đọc một tệp cấu hình ca
qua đối số đầu tiên, gồm cả đường dẫn dữ liệu, lịch chặn và chỗ ghi kết quả.

```bash
bash scripts/rtl_toolchain.sh info
bash scripts/rtl_toolchain.sh verilator --lint-only --assert -Wall --top-module "$TOP" -f "$FILES"
bash scripts/rtl_toolchain.sh verilator --cc --exe --build --assert --top-module "$TOP" \
  --Mdir "$BUILD" -f "$FILES" "$DRIVER"
"$BUILD/V$TOP" "$CASE_FILE"
```

1. Khôi phục đúng mã nguồn và dữ liệu theo hồ sơ chạy. Chạy kiểm cấu hình,
   kiểm tĩnh, dựng sạch, chạy riêng từng biến thể rồi tổng hợp theo DR. Lưu
   cả mã thoát từng bước. Phân tích cảnh báo mất bit, dấu, chốt và vòng tổ hợp.
2. Dùng **một seed cố định 1234** cho phần ngẫu nhiên của mỗi ca. Một lần
   chạy tạo cả chuỗi khoảng chặn. Lái các kênh độc lập, ghi thuật toán sinh,
   thứ tự lấy số hoặc cách tách luồng từ seed chung. Chỉ bổ sung seed khi
   thiếu tình huống cần kiểm hoặc cần tái hiện lỗi. Ghi lý do và lưu
   chuỗi sự kiện bên ngoài để phát lại. Thử không chặn, chặn 1, 2, 63, 64,
   65 cạnh và chuỗi ngẫu nhiên 0…31 cạnh, độc lập rồi đồng thời. Nhả mọi
   chặn có kế hoạch. Đo số giao dịch còn thiếu và cạnh tiến triển cuối cùng.
3. Giới hạn bảo vệ của testbench đề xuất cho mỗi biến thể B/V là 50 triệu
   cạnh, L là 100 triệu, C/S là 1 tỷ **mỗi lệnh**, kể cả phần thu hồi.
   Đếm từ cạnh bắt đầu kích thích, ghi cả thời gian chờ lệnh. Chốt giá trị
   sau lượt thử nhỏ và trước hồi quy, ghi lý do nếu thay. Ca chủ ý im lặng
   giữ một phản hồi 4096 cạnh rồi trả hoặc reset. Lõi không có timeout.
   Tính giới hạn từng ca từ số nhịp, độ trễ, chặn và thời gian thu hồi theo
   lịch đã chọn. Ví dụ, ở cổng 128 bit, nếu truyền đủ 136.028.800 byte với
   sáu cạnh trống mỗi nhịp, riêng dữ liệu đọc đã cần 59.512.600 cạnh.
   Ca như vậy phải có giới hạn riêng lớn hơn tổng thời gian dự kiến.
   Nếu quá hạn, lưu trạng thái, nợ và nguyên nhân chờ trước khi chẩn đoán.
4. Khi tái hiện, dựng từ cùng danh sách và tham số, dùng lại tệp ca và lịch
   đã lưu, đối chiếu lỗi đầu hoặc số mẫu, mã và đếm chu kỳ của lượt tốt.
   Gắn mã con cho từng tổ hợp đầu vào, cấu hình, loại chặn, cạnh lỗi và seed.
5. Trước mốc sử dụng, lưu lệnh chạy sạch với `FILES`, `TOP`, `DRIVER`, `BUILD`,
   `CASE_FILE` và tham số đã giải. Lưu ánh xạ tín hiệu nội bộ theo cạnh, cả
   tín hiệu dễ bị trình mô phỏng tối ưu. Ở 5A–5B bổ sung lệnh Verilator, XSim
   với UNISIM, đóng gói, giải ngược, xuất vector và tổng hợp thử RAM. Tự thử
   lỗi assertion, mẫu sai cạnh, X ở làn dùng và làn che, CE/OPMODE/P và byte mask
   trước khi dùng kết quả của bộ kiểm tương ứng.

## Dữ liệu và ảnh DDR

**PACK** kiểm điều kiện đầu vào, đóng gói và giải ngược. Dùng [hợp đồng v2.0 §12.1](../design/numerical_contract.md#121-bộ-tham-số-và-artifact-v20)
và [hồ sơ Chặng 4](../verification/stage4_software.md#đối-chiếu-mã-số-nguyên).
Trong `src/tinyllm/quantize/`, dùng [môi trường CPU](../../quantize/README.md#cài-đặt)
Python 3.12.3, PyTorch 2.6.0+cpu, safetensors 0.5.3, 4 luồng cho golden.
Lấy `data/wikitext_selection.json` từ mốc gốc, bản ghi 0
`wikitext2:validation:480`, trường `input_ids`. Lưu dãy ID thực, chỉ số đoạn
và SHA-256 tệp. Thêm ID định hướng và các tiền tố selection khác cho vòng sinh.
Không lấy mẫu heldout làm dữ liệu phát triển.

1. Tìm `results/numerical/shared_smooth/artifact_fold/` gồm `config.json`,
   `coefficients.safetensors` và `weights.safetensors`. W8 không có trong Git.
   Ưu tiên bản lưu khớp dấu vân tay. Nếu thiếu, dùng bản làm việc riêng tại
   `3c119d6` để tránh ghi đè hồ sơ. Chạy `.venv/bin/python -m ptq.reference.fp32 fetch`
   cho SmolLM2-135M base và tokenizer revision `93efa2f097d58c2a74874c7e644dbc9b0cee75a2`.
   Chạy bốn lệnh đầu §12.1 theo thứ tự `calibrate`, `intermediate`,
   `--fold prepare`, `--fold structure`. Không ghi lại baseline hay chấm lại heldout.
2. So SHA-256 **toàn tệp** với `protocol.artifact_sha256` trong [bản ghi cố định](../../quantize/results/numerical/shared_smooth/heldout_v2.json)
   lấy từ mốc gốc, tách khỏi thư mục tái tạo. Dùng `sha256sum results/numerical/shared_smooth/artifact_fold/{config.json,coefficients.safetensors,weights.safetensors} data/wikitext_selection.json`.
   Dấu vân tay tệp token gốc là `12c706626b23b68e701d84d2be25892ff0936e666eda68dac8e2729cdb4d541c`.
   Kiểm `contract_version=2.0`, tên `w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8`,
   cấu hình g8, RoPE16, direct_e8, R192, SiLU và từng tên, trục, miền mã trong 453 định dạng.
   Kiểm riêng `table_sha256` trên 193 nút và chuỗi 30 bảng SiLU INT16 little-endian,
   bỏ tiêu đề. Sai bất kỳ dấu nào thì dừng dùng bộ đó, giữ chênh lệch và tìm lại
   đúng bản. Từ `quantize/`, chạy `.venv/bin/python -m pytest` và
   `PYTHONPATH=.:.. .venv/bin/python -u -m tb.golden.verify --threads 4`
   theo hồ sơ Chặng 4. Dùng đúng các tệp vừa kiểm cho cả hai nhánh.
3. Sinh ảnh theo [§3.1](../design/compute_core/03-du-lieu-bo-nho.md#31-bố-trí-trong-ddr)
   từ 211 ma trận W8, hệ số và LUT đã xuất. Kiểm §2.5 và §3.1.7 trước khi ghi.
   Xếp tile 64 hàng, hoán vị cả W và hệ số ra Q/K, giữ kênh O.
   Tạo hai mục LM và embedding từ `shared_embedding_lm_head.weight`.
   Ghi từng khối layer, bảng LM và khối toàn cục theo offset quy định.
   Tạo Ω, τ và bit sửa từ nguồn RoPE theo §6.9.2. Tránh lượng tử hóa lại.
4. Sinh [bảng phiên bản 1](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr)
   đúng 4096 byte, `TLLM`, 244 bản ghi sắp theo địa chỉ, đủ bảy tham số.
   Đặt vùng logits riêng, có byte canh hai đầu. Thử bố trí liền, có khoảng trống,
   đảo vị trí các mục rồi sắp lại bản ghi, bảng và logits lệch trang nhưng căn từ.
   Phần mềm bảo đảm không chồng vùng logits và giữ model bất biến tới khi nạp lại.
5. Bộ đọc độc lập đi từ byte DDR và bảng, không gọi lại hàm ánh xạ của công cụ
   ghi. Khôi phục từng tensor theo tọa độ gốc. So mọi byte W, hai bản dùng chung,
   từng M và dịch có dấu, đệm, LUT, epsilon, mọi cặp C/S, đủ miền nội suy R192,
   mọi ô SiLU và mũ. Tính lại từng ô mũ bằng FP64 từ scale gốc, kiểm riêng ô 0 và điểm cắt 128. Lưu phiên bản
   công cụ, bản đồ vùng, dấu vân tay nguồn và ảnh, số mã từng loại và sai khác.
6. Tạo bản lỗi từ bản tốt, mỗi bản ghi vị trí, bit cũ/mới và lý do mong đợi.
   Thử cả scale làm mã mũ tại 128 khác 0. Phân biệt lỗi bị từ chối khi đóng gói, lỗi bảng kích `DESC`, dữ liệu sai miền
   cố ý bỏ qua công cụ để chạy `BAD` và lỗi phản hồi do mô hình DDR tạo.
   Không coi ảnh hỏng là dữ liệu hợp lệ để đo.

Dùng một bộ tạo biến thể cho PACK, CMD, DESC, LOAD, BAD và ERR. Ghi lớp
xử lý đầu tiên, địa chỉ byte, dữ liệu gốc, dữ liệu thử và dự đoán riêng.
CMD kiểm từ chối trước phát DMA, DESC kiểm bảng qua cổng thật, PACK kiểm
từ chối hệ số hoặc LUT, BAD kiểm hành vi RTL sau khi cố ý bỏ qua PACK và
ERR tiêm lỗi phản hồi qua cổng bộ nhớ. Giữ kết quả riêng cho từng lớp.

## Đối chiếu theo tọa độ

Theo [D05](../DECISIONS.md#d05-golden-model-ở-mức-số-học), dùng [golden khối](../../tb/golden/blocks.py)
và [GoldenModel.forward](../../tb/golden/model.py) với
`forward(ids, positions, cache, observe=collect)`. Ở đây `collect(name, codes)`
là hàm ghi mẫu của testbench. Lấy `logit_codes`, `token_ids` và `cache`
từ kết quả. Cắt trục vị trí của K và V về `L_prev` trước khi gọi.
Nạp trực tiếp bộ tham số gốc đã xác minh. Không lấy mã mong đợi từ ảnh đã
đóng gói, đầu ra RTL hoặc lịch của mảng. Ở cấp khối dùng toán hạng đã biết và
hàm số học tương ứng. Với layer, cắt dữ liệu đầu vào và kết quả từng biên từ
lượt golden đầy đủ, gồm residual, tổng bình phương và KV cũ. Với toàn lõi, cấp
cùng ID và vị trí tăng từ tiền tố đã cắt. Giữ bản KV chuẩn độc lập qua lệnh.

### Lấy mẫu và báo sai lệch

**Kiểm bộ đối chiếu V-MẪU.** Dùng các điểm quan sát ở
[§6.8](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát),
[bảng ánh xạ tensor](#ánh-xạ-các-tensor-có-tên-trong-configformats) và
[bảng đối chiếu KV, biến nội bộ và kết quả lệnh](#đối-chiếu-kv-biến-nội-bộ-và-kết-quả-lệnh).
Testbench quan sát tín hiệu nội bộ trong mô phỏng theo
[DR-10-01](../design/compute_core/10-quan-sat.md#101-giới-hạn-quan-sát-qua-cổng-lõi).
Trước khi ghép, cố ý bỏ, lặp, đảo, sai dấu, sai làn và đổi một bit của mẫu.
Bộ đối chiếu phải phát hiện từng loại lỗi.

| Điểm quan sát | Khi nào lấy mẫu |
|---|---|
| Nhóm tín hiệu bắt tay | Một mẫu ở mỗi cạnh lên có cả `valid` và `ready` bằng 1 ngay trước khi thanh ghi cập nhật. |
| Nhóm tín hiệu có độ trễ cố định | Một mẫu ở mỗi cạnh lên có `valid = 1` ngay trước khi thanh ghi cập nhật. |
| Xung | Đọc giá trị xung trước khi thanh ghi cập nhật ở cạnh lên. |
| Cổng ghi bộ nhớ | Lấy mẫu ở từng lần ghi vật lý theo tín hiệu và byte bật ghi trước khi thanh ghi cập nhật. |
| Kết quả trong thanh ghi | Đọc giá trị sau cạnh cập nhật cuối. |

Nếu golden chưa có dữ liệu khi RTL phát mẫu, testbench lưu mẫu để so sau.
Testbench không làm chậm RTL để chờ golden. Với sai lệch đầu tiên, ghi chu kỳ,
lượt, tọa độ logic, mã mong đợi và mã thực tế. Với dữ liệu trên đường xả,
ghi thêm nhãn, cột và làn. Với lần ghi bộ nhớ, ghi thêm bank, địa chỉ và
mặt nạ byte.

Khi lấy mẫu ở `drn`, `lane`, `sat`, `result` hoặc `out`, dùng
[nhãn đi cùng mục](../design/compute_core/09-giao-dien-noi-bo.md#951-mã-hóa),
mặt nạ, cột $c$ và làn $m=3g+r$. Nhãn xác định tensor ngay cả khi bộ điều
phối đã chuyển sang phép khác. Ở chế độ chung, token bằng token trong nhãn
cộng $m$, còn kênh là $64j+c$. Ở chế độ tách, token bằng token trong nhãn cộng
$r$, còn kênh là $64(3p+g)+c$. Với LM head chỉ xét các làn 0, 3 và 6. So cả
tổng, hệ số và mã trước và sau khối, kể cả đường không lưu. Với đường không
tạo `result`, lấy mẫu trực tiếp tại khối nhận.

Đánh số lượt tại cạnh nhận lệnh. Lưu $L_{prev}$, $T$, trạng thái model,
tiền tố KV và dãy ID đã nhận. RTL và golden dùng cùng mã trọng số, hệ số và
bảng tra. Từ lệnh, kích thước model và
[phạm vi tính ở §7.1.1](../design/compute_core/07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt),
lập trước tập khóa `(lượt, điểm, tên, layer, t, k hoặc head và chiều/key)`
theo [bảng ánh xạ tensor](#ánh-xạ-các-tensor-có-tên-trong-configformats)
cho từng lần tạo và từng lần lưu riêng. Vị trí token tuyệt đối là $L_{prev}+t$.
Khôi phục tọa độ từ tín hiệu RTL và ghép với mẫu golden theo khóa tương ứng.
Dùng phạm vi token ở bảng ánh xạ. Mỗi mã hợp lệ phải khớp từng bit theo độ
rộng logic và dấu quy định. Kiểm riêng các bit mở rộng. Xóa khóa đúng một
lần. Bắt tọa độ ngoài tập, thừa, thiếu,
trùng và sai thứ tự từng kênh, không ép thứ tự giữa luồng độc lập. Khi giao
token phải hết mọi khóa, hàng đợi và nợ của lượt. Kiểm tiếp xung done, lệnh
kế và không có ghi muộn. Khi reset hoặc hủy, giữ sai lệch đã phát hiện và bỏ
yêu cầu đủ mẫu cho lượt bị ngắt. Kiểm tra rằng lõi không báo thành công cho
lượt đó và tiếp tục kiểm các giao dịch cổng bộ nhớ còn phải thu hồi. Khi lõi
báo lỗi, kiểm tra mã và vị trí lỗi theo
[§8.5.3](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi).
Kiểm tra riêng tiền tố KV theo mục đối chiếu KV. Sau lỗi, dùng đúng tiền tố
còn hiệu lực. Reset làm mất hiệu lực toàn bộ tiền tố.

### Ánh xạ các tensor có tên trong config.formats

Trong bảng, các tên được viết lược tiền tố `model.layers.`$\ell$`.`. Riêng ba
tên bắt đầu bằng `model.` hoặc `lm_head.` là tên đầy đủ.

| Điểm và điều kiện | Tên trong `formats` | Chỉ số so sau token |
|--------------------------|---------------------------------------------|--------------------------|
| `emb_x`, trước mở rộng dấu | `model.embed_tokens.output` | $k$ |
| `norm_y`, trước attention | `input_layernorm.output` | $k$ |
| `sat` của Q, K | `self_attn.q_proj.output`, `self_attn.k_proj.output` | $64h+\pi(c)$ |
| `result` của Q | `self_attn.query_post_rope` | $h,\pi(c-1)$ và $h,\pi(c)$ |
| `sat` của QK | `self_attn.score` | $m,64b+c$ nếu key hợp lệ |
| `sat` của PV và ghi context | `self_attn.context` | $64m+c$ |
| `sat` của O | `self_attn.o_proj.output` | Kênh ra |
| `result` của O | `residual_after_attention` | Kênh ra |
| `norm_y`, trước FFN | `post_attention_layernorm.output` | $k$ |
| `sat` của gate, up | `mlp.gate_proj.output`, `mlp.up_proj.output` | Kênh ra |
| `result` của gate, up | `mlp.silu_output`, `mlp.gate_product` | Kênh ra |
| `sat` của down | `mlp.down_proj.output` | Kênh ra |
| `result` của down | `residual_after_ffn` | Kênh ra |
| `norm_y`, cuối | `model.norm.output` | $k$ |
| `sat` của LM head và ghi DDR nếu bật | `lm_head.output` | $192p+64g+c$ |

Có 15 tên mỗi layer và 3 tên toàn cục, tổng $30\cdot15+3=453$.

Mỗi tên trong bảng ứng với một tập tọa độ riêng. Khi đối chiếu thêm ở nơi lưu dữ
liệu, lập một tập thứ hai. Trước khi so, testbench phải kiểm tra tập tên và định
dạng có khớp với bộ tham số đã nạp hay không; chỉ kiểm tra số lượng tên là chưa
đủ.

- Chiều gốc của Q và K được khôi phục bằng $\pi$ ở
  [§3.1.3](../design/compute_core/03-du-lieu-bo-nho.md#313-trọng-số-decoder). Với K, $h$ là KV head.
  Với Q sau RoPE, byte thấp ứng với cột $c-1$ (cột chẵn) và byte cao ứng với
  cột $c$. V và context giữ nguyên thứ tự chiều.
- Các làn bị che không được so. Với QK, khi key nằm ngoài phạm vi, testbench chỉ
  kiểm tra rằng điểm vật lý bằng 0; điểm này không được so với điểm hữu ích và
  không được tính vào max hay tổng. Kiểm tra QK không phát khối sau đường chéo.
  Mỗi query head của token $t$ có đúng
  $L_{prev}+t+1$ điểm.
- Với prefill ở layer cuối, RMSNorm trước attention, K và V vẫn được so cho đủ
  $T$ token. Các tensor còn lại, từ Q tới residual sau FFN, chỉ được so ở token
  $T-1$. RMSNorm cuối và LM head luôn chỉ có token $T-1$.
- Ví dụ, với $T=512$, xét mục xả Q ở vòng đầu của layer 29, cột 1, làn 3. Mục
  này ứng với token 511, head 1, chiều gốc 32. Vì vậy phải so kênh 96 trước
  RoPE, và hai chiều 0, 32 của head 1 sau RoPE.

### Đối chiếu KV, biến nội bộ và kết quả lệnh

| Nơi kiểm | Quy tắc đối chiếu |
|----------|----------------------------------|
| `result` của K, `sat` của V | So mã K sau RoPE và mã V theo thang KV8 của golden. Hai tập này tách khỏi danh sách 453 tên |
| `collect`, `kv_wr`, `kv_q` | Giải mã bank là KV head theo [§3.3.4](../design/compute_core/03-du-lieu-bo-nho.md#334-kv-cache) và kiểm từng byte được bật. Với K, lấy vị trí từ khối key và chỉ số byte. Với V, lấy vị trí từ địa chỉ và chiều từ chỉ số byte. So cả giá trị đọc lại với KV của golden. |
| `eg` và `exp` | So chín mã $E$ theo thứ tự key ở cả đầu vào và đầu ra FIFO. Với mỗi token có tính attention, mỗi bên phải có đúng $L$ lần chuyển |
| `row` | So max từng head, nhãn hàng và số key hữu ích với giá trị tính từ điểm chuẩn. |
| `den`, `div_in`, `div_out` và `pv` | Tính lại $S$ và $(R,k)$ từ điểm chuẩn và bảng mũ. So theo từng head ở hai đầu bộ chia và lúc chốt cặp chuẩn hóa cho mục PV. Mỗi hàng phải có đủ chín tổng và chín cặp chuẩn hóa. |
| `square`, `sum_q`, `norm_u` | Tính độc lập phần đóng góp của từng bank, tổng $Q_t$ và cặp $(u_t,e_t)$ từ residual chuẩn, kể cả với embedding |
| Argmax và cổng token | Tính trên đủ 49.152 logit S8 cùng thang và lấy ID nhỏ nhất khi bằng nhau. So cả logit tốt nhất và ID đang giữ, rồi so ID tại cạnh bắt tay |
| Ghi logits | Nếu bật, ghép các byte từ những lần chuyển dữ liệu theo thứ tự yêu cầu, kể cả khi dữ liệu đi trước địa chỉ. So từ địa chỉ gốc tới byte 49.151 và kiểm tra phản hồi. Nếu tắt, không được có giao dịch ghi nào |

Không được tạo tên giả trong `formats` cho các điểm này. Giá trị mong đợi của
các biến bên trong phải được tính bằng hàm tham chiếu số học độc lập với lịch
RTL. Phải so từng mã nguyên, không dùng sai số số thực và không chỉ so token
cuối.

Với `eg`, `exp` và hai đầu bộ chia, testbench giữ các chỉ số riêng theo thứ tự
hàng, key và head. Mỗi chỉ số chỉ tăng ở lần chuyển thực tế trên chính đường đó.
Reset hoặc hủy lượt xóa các chỉ số của lượt.

Testbench dùng một mô hình địa chỉ riêng theo
[§3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation)
để kiểm tra bank, ô và mặt nạ tại từng lần ghi activation. Kiểm cả hai lần
ghi chiều của Q và các tổng bình phương đã gộp theo token.

Đối chiếu mỗi loại K và V theo [DR-10-02](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt).
Với SmolLM2-135M, mỗi layer có $3 \times T \times 64$ byte mới cho mỗi loại.
Kiểm tra từng tọa độ mới được ghi đúng một lần và không có lần ghi lên tiền tố.
Khi lệnh thành công, cập nhật bản KV chuẩn tới $L_{prev}+T$. Nếu lệnh rút ngắn
cache, bỏ phần đuôi cũ. Ở lượt nối tiếp, đối chiếu dữ liệu KV đọc ra và còn
hợp lệ với bản chuẩn, kể cả key hai phía biên 64. Lấy mã mong đợi từ mô hình
số học độc lập thay vì từ kết quả ghi của RTL.

### Kiểm tra dữ liệu chưa khởi tạo và DSP

**V-X và V-DSP.** Giữ bản đồ hiệu lực độc lập tới từng byte và từng tầng,
lặp với khởi tạo 0, 1 và giả ngẫu nhiên. Phải kiểm tra giá trị X trên các làn
hợp lệ bằng mô phỏng bốn trạng thái hoặc chứng minh tương đương về khởi tạo
và hiệu lực. Báo lỗi ngay nếu gặp X trên làn hợp lệ. Ca V-X dùng mô phỏng
bốn trạng thái trong XSim để kiểm X trên làn dùng, địa chỉ, điều khiển và xung.
Lặp khi ghép hai đầu thật và khi vùng RAM được tái dùng. Kiểm giá trị chưa
khởi tạo, làn che và việc bỏ khóa sau hủy mà vẫn giữ lỗi đã thấy trước đó.
Đối chiếu mô hình DSP48E2 từng tầng của Verilator với primitive trong XSim
dùng cùng kích thích `MAC`, cùng CE, OPMODE và P qua trống, đổi hàng và hủy.
Lưu phạm vi, số mẫu và chênh lệch từng cạnh. Nếu thiếu thư viện hoặc chưa chạy
đối chứng, ghi rõ phạm vi chưa kiểm.

## Ca nền và giao diện

Mỗi mã dưới đây là một nhóm ca bắt buộc. Mỗi điều kiện phân biệt trong dòng
là một ca con cần ghi kết quả riêng. Một lượt có thể kiểm nhiều ca con khi
bộ kiểm ghi riêng điều kiện đã trúng, kết luận và sai lệch đầu tiên. Các ca
con dùng chung mã đợt, bản kê cấu hình và log. Tự kiểm hạ tầng 5A bằng cấu
hình đại diện trên mạch mẫu hoặc nguồn giả. Dùng dữ liệu nhận dạng theo chỉ
số để bắt đảo thứ tự ngay từ khối, sau đó dùng ảnh thật ở các mốc ghép.

| Mã | Kích thích và phép kiểm |
|---|---|
| CFG | Đối chiếu từng cổng, trường, package, miền tham số và số bản sao với §0–4, §9. Thử `MEM_AW=27`, sai cặp độ rộng/độ dài, hạn mức 0, `DMA_STAGE_WORDS=63,64,65` và FIFO xả 64,128,129. Thử ngay hai phía từng cận §9.6.2. Cấu hình sai phải bị phát hiện khi dựng. Kiểm tĩnh đường đưa cận lặp từ bảng đã kiểm vào bộ sinh địa chỉ |
| PIPE | Dòng liên tiếp rồi xen trống, reset và kill tại từng tầng, LAT=0 nếu được phép, 1 và trễ thực. So hàng đợi có cạnh đến hạn, cả xung sát nhau và dữ liệu cũ khác 0. Đối chiếu LAT khai báo với số tầng thực và kiểm độ trễ toàn đường theo §9.6.2 |
| FLOW | Lần lượt làm đói nguồn, giữ đích, rồi phối hợp. Chặn đầu, giữa, cuối, khi đổi phép, qua hai lệnh và khi chờ lỗi. Không ép dừng đường cố định. Kiểm tiến độ đến hết việc sau khi nhả, lặp cùng đầu vào không chặn |
| RAM | Điền giá trị khác nhau theo bank, từ và byte. Đọc đầu, cuối, hai phía biên ghép độ sâu, thử từng mặt nạ, đọc đồng thời ghi địa chỉ khác, kiểm byte không bật. So chế độ bộ nhớ trên netlist |
| FIFO | Thử rỗng, gần đầy, đầy, trả và giữ cùng cạnh, quấn nhiều vòng. FIFO xả 64 và 128 mục, chặn cột 0,1,62,63 và đọc trước qua ngăn. Kiểm riêng thanh ghi đầu u,v theo §9.5.2. Quét FIFO E và embedding tại trễ +1,+2,+3. Với N=32, (PV,QK)=(30,31) đạt, (30,32) sai QK, (31,32) sai cả hai. Kiểm riêng biểu thức hoặc lý do từ chối. Với QK_LAT≥1, cận QK kéo theo cận PV. Thử H+D+69 hai phía 64B và nhiều tile liên tục theo §4.7.4 |
| ACT | Mọi vùng, t=0,8,9,511, k quanh 63/64 và cuối vùng, đọc Q gắn mã riêng theo head và chiều, tách ba token, ưu tiên đọc B, tái dùng vùng product qua hai pha |
| CACHE | K sau quay và V dồn liên tiếp khi (L_prev,T)=(63,2),(62,3),(63,9),(510,2). Cả hai nửa đầy, một bank chậm, hai chế độ, layer 0 và 29. Kiểm số lần ghi vật lý, địa chỉ, mặt nạ, đọc lại và kv_done |
| DMA | Kích từng luồng rồi tranh trong nhóm được phép đồng thời theo §5.2. Kiểm riêng tranh cổng tra trang giữa hệ số và W, giữ yêu cầu chưa thắng, giữ gốc khi gate/up chưa xong cặp. Chặn sau chọn, đổi ưu tiên, thêm và bỏ mục cùng cạnh. Đọc một từ, trọn trang, bảng bắt đầu cách biên một từ ngoài, ghép qua hai yêu cầu. Đối chiếu sang từ 512 bit rồi từng từ con 32 bit. Hủy ở từ con 0 và 15 |
| WGT | Cấp W có nhãn phân biệt qua các tile 576 và 1536 từ. Thiếu một làn ngay trước lần lấy cuối, bao vòng 1024 và 3072, đọc lại, chuyển chung sang tách. So từng lần chọn, giữ, ghi, dành, đọc trễ nhóm 2 và trả |
| COEF | Theo dõi đổi yêu cầu 8,9,10, SiLU cuối, đọc hai nửa chéo layer, đủ 313 lần chép. Đổi chủ và trễ đọc, hủy khi đang trả. Kiểm 48 yêu cầu LM, vòng 5,10,15,255, hệ số chưa về, trả ngăn đúng cột |
| WRITE | Bật và tắt logits, gốc căn trang và lệch. Với gốc căn trang, vòng 21 tách 64+128 byte và vòng 42 tách 128+64 byte. Dời gốc 64 byte để vòng 21 bắt đầu đúng biên trang, dùng làm đối chứng. Ở 128/256 bit, thử cắt giữa từ nội bộ 512 bit. Đối chiếu số byte, địa chỉ, `last`, ngăn khóa và số phản hồi từng đoạn. Dùng cùng bộ lái với bảng hủy ghi bên dưới |

**Mô hình bộ nhớ.** Dùng mảng byte độc lập có bản đồ vùng và hiệu lực, một
kênh đọc và một kênh ghi theo [§0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ).
Tạo trước dãy địa chỉ, kích thước và đích **theo luồng** từ bảng đã giải độc lập
và vòng lặp logic. Kiểm thứ tự phân xử theo điều kiện sẵn sàng trước cạnh.
Đưa yêu cầu được nhận vào hàng đợi, trả đủ từng nhịp theo thứ tự, `last` đúng
vị trí. Đọc sớm nhất từ cạnh sau nhận yêu cầu. Ghép hai hàng đợi địa chỉ và
dữ liệu ghi theo thứ tự, phản hồi sớm nhất sau cạnh đủ cả địa chỉ và nhịp cuối.
Giữ cả hai `ready` thấp trước khi nguồn phát `valid`, rồi kiểm riêng địa chỉ
được nhận trước, dữ liệu được nhận trước, và cùng cạnh. Bộ kiểm của mô hình
phải bắt được phản hồi sớm, sai thứ tự, thiếu hoặc lặp `last`. Mỗi phản hồi
đúng một lần. Tách số đã chọn
khỏi số đã bắt tay để kiểm hạn mức. Khi lỗi vẫn phục vụ đủ phần cam kết.
Reset đồng bộ cả hai phía mới được xóa nợ. Vi phạm của mô hình làm mất hiệu lực
lượt kiểm. Chạy thêm độ trễ 1, 301 và 1024 cạnh, dừng ngẫu nhiên và dồn hàng
đợi ngoài S2 để kiểm chức năng. Không dùng các lượt đó so B0.

## Ca đường tính

**A-NUM** kiểm **mỗi đại lượng** có cận bắt buộc, kể cả trong công thức, danh
sách và bảng mà mã đứng ở đoạn dẫn. Có thể dùng chung một assertion hoặc bộ
theo dõi cho các cận cùng cách kiểm khi kết quả được ghi riêng cho từng đại
lượng. Với đầu vào hợp lệ, kiểm miền toán hạng và kết quả mỗi khi tầng có
hiệu lực. Đối chiếu
giá trị **trước cắt bit** bằng số nguyên rộng độc lập. Kiểm bit cao trước thu
hẹp, dấu, số bit nhớ, thứ tự RNE và bão hòa. Ghi cận nào đã kích hoạt, số mẫu
và min/max. Cận phụ thuộc bộ tham số được kiểm thêm ở PACK. Các con số quan sát
trên bộ hiện hành không thay cho miền bắt buộc.

Danh mục 5A ghi từng mã DR, kênh hoặc biểu thức, tầng, miền đầu vào, điều kiện
valid/mask/kill, giá trị trước và sau thu hẹp, ca con, cấp ghép và số lần kích
hoạt. Các điểm tối thiểu cần tách riêng gồm A, AR, U, UM ở DR-06-08, U70,
số mũ âm, w=262144 trước chặn và RNE ở DR-06-73, mở S39 sang S40 ở DR-06-81.
Kiểm `|AR|=1099251518720` với S=130430, A=−128S và `|U|=524164` với S=485
tại khối phù hợp. Quét DIV với tất cả S hợp lệ. Kiểm RNE đúng nửa bằng NUM
trên toán hạng định hướng, vì phép chia của DIV trong miền này không có ca hòa.

| Mã | Đầu vào và đầu ra phải kiểm | Nguồn cận |
|---|---|---|
| NUM | Hai dấu, min, max, 0, thương chẵn và lẻ, dư ngay dưới, đúng và ngay trên nửa. Dịch trái, 0, 1, W−1, W, W+1 ở bản hỗ trợ. Thử M ở hai đầu mỗi lớp, đầu ra ngay trong và ngoài cả hai cận S8/S12/S16. So từng bước với chia số nguyên và phân số | [§2.3](../design/compute_core/02-so-hoc.md#23-phép-tính-nền), [§2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) |
| MAC | Cực trị cùng dấu, trái dấu và triệt tiêu cho Linear, QK, PV. Với 1536 cặp (−2048,−128) phải được 402653184. Kiểm riêng cận cấu hình 2047/2048, mọi mã điều khiển hợp lệ, giữ P, chép P cũ và mở dấu S30 | [§2.4](../design/compute_core/02-so-hoc.md#24-cộng-dồn), [§4.3](../design/compute_core/04-matmul-os-g.md#43-pe) |
| ARRAY | T=1,2,3,4,8,9,10,511,512. Cây 1 và 2 tầng, đổi riêng từng trễ A,W,KV và chỉ row_en. Gắn mã từng bước, trống hai bên 111, kết 011. Đo cạnh P, cột 63, nhãn cũ và quyền đổi cấu hình | [§4.4](../design/compute_core/04-matmul-os-g.md#44-truyền-dữ-liệu-và-cách-dừng), §4.7–4.9 |
| POST | Mỗi loại phép và cả hai chế độ áp dụng. Thử biên lát thấp 17 bit, tích cao âm, PV sát cận, đường dài sang ngắn, hai sự kiện kết thúc trùng cạnh và chặn hữu hạn. Cho cột chẵn tới cùng cạnh cặp cũ vào FIFO, kiểm `a=0` làm `n_giu` giảm 2 và trường hợp có `w` cùng cạnh. Kiểm đầy trước cạnh, đổi K→V khi còn mục K. Với up đầu, tách `n_giu>0`, `n_ra>0`, rồi cả hai bằng 0. Ghi trễ thực, nhãn và số lần trúng | [§6.2](../design/compute_core/06-hau-xu-ly.md#62-nhândịch-khi-xả), §6.3–6.7, §9.6 |
| ROPE | Quét 512 × 32 cặp C/S. Vị trí 0,511, j=0,31, a,b thuộc −128,127. So ba tích với phép quay trực tiếp, chia cả hai dấu quanh z=16384,32767. Thử cột lẻ cách 18,19,20 qua biên tile và phép. Ở khoảng 19 phải chờ tới cạnh hợp lệ. Chặn giữa hai chiều, hủy rồi ghép lại | [§6.9.2–6.9.5](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) |
| ATT | L=1,31,32,33,63,64,65,127,128,129,511,512. Điểm đều, tập trung, cực đại đầu/cuối và đổi max ở hai cột kề, tất cả âm và cột thừa 0. So GQA, điểm, E, tổng, EV, hai lần RNE, context và O. Tại B dùng bảng với δ=ln(510)/127,5 và điểm `[127,0,-1,-128]` để kiểm d=0,127,128,255 cho E=`[255,1,0,0]`, S=256, kể cả chọn byte và hai phía FIFO E. PACK kiểm riêng việc từ chối bảng có mã tại 128 khác 0. Ở 5E.3 và L chạy L=33 và 512 với FIFO E sâu 32, chia chậm, lấy E/V trước khi xong hàng và chia. Chặn xả PV ở cột 63, giữ cặp cũ tới khi xử lý xong rồi mới dùng lại. Kiểm tiến độ với K/V thật ở C | [§6.10](../design/compute_core/06-hau-xu-ly.md#610-softmax), [§6.2.4](../design/compute_core/06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv) |
| DIV | Quét toàn bộ S từ 255 đến 130560. Kiểm số dư từng bước, thương, R và k bằng chia nguyên độc lập. Làm chậm bộ chia bằng cấu hình trễ hợp lệ, kiểm thứ tự chín head và việc tái dùng thanh ghi | [§6.10.3](../design/compute_core/06-hau-xu-ly.md#6103-bộ-chia-và-thanh-ghi-chuẩn-hóa) |
| RES | Cả O và down, nhánh trái embedding S8 tại layer 0 và S16 ở layer sau. Triệt tiêu, dư 127/128/129 hai dấu, bão hòa hai phía. Quét T=1,2,3,4,8,9,10,512. Ba làn −32768 đóng góp 3221225472, tổng cũ khác 0, lặp ô cách sáu cạnh với SUM_LAT=6 | [§6.11.1–6.11.3](../design/compute_core/06-hau-xu-ly.md#611-cộng-residual) |
| NORM | Cả 61 vị trí, vector 0, toàn −32768, số mũ âm lẻ, giá trị w trước chặn 262144. Quét 196608 mã w ở khối nội suy. So u,e và gamma từng kênh. Token cuối ở làn 0,7,8. Đủ 32832 lần phát bước hai cho T=512 khi tính mọi token | [§6.12.1–6.12.2](../design/compute_core/06-hau-xu-ly.md#612-rmsnorm) |
| FFN | Quét 4096 mã gate mỗi layer, nhất là −2048,−1,0,2047. Tạo riêng σ=−2048 cho bộ nhân và up ở hai cực trị, cả nửa bước và bão hòa. Thử chung và tách cho T=1,2,3,4,9,10,512, ba nhóm có hệ số khác nhau, đổi hai nửa, chặn ghi gate trước up | [§6.13.1–6.13.3](../design/compute_core/06-hau-xu-ly.md#613-ffn) |
| EMB | ID 0,6,7,49151 và lặp ID. Chỉ byte 575 khác 0, hai hàng có hệ số khác nhau, chặn khi FIFO đầy. So mã từng kênh, tổng mới và hai xác nhận cuối | [§6.14.1–6.14.3](../design/compute_core/06-hau-xu-ly.md#614-khối-ghi-embedding) |
| HEAD | LM đủ 768 tile. Cực đại tại ID 0 hoặc 49151, toàn −128 và hòa ID 74 rồi 11. So kể cả cập nhật cuối và token giữ khi chờ DMA. Bật, tắt và bật lại ghi | [§6.15](../design/compute_core/06-hau-xu-ly.md#615-argmax-và-logits) |
| BAD | PACK phải loại gamma 0, LUT sai, dịch sai từng loại. Tiêm riêng vào khối sau đóng gói, thử S và μ sai miền, số dịch xả 17/18/33/34 và FFN 19/20/27/28. Kiểm thay thế, chặn trước trừ để ra lần lượt 0,0,15,15 và 0,0,7,7. Kiểm lịch, địa chỉ và kết thúc như lượt hợp lệ. Không so mã suy luận ngoài miền | [§2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số), §6.3.1, §9.7.1 |

## Ca ghép và phục hồi

| Mã | Kịch bản, điều kiện kết thúc và bằng chứng riêng |
|---|---|
| LINK | Ghép ngay từng cặp theo [kế hoạch RTL](compute_core_rtl.md#chặng-5). Kiểm kênh §9 kể cả khi gộp trong module. Đảo thứ tự hoặc cho trùng copy và mm, Q và KV, ghi và tổng ở EMB/O/down. Tách xung DMA giả ở B khỏi giao dịch có thật ở C theo bảng dưới. Thử hủy đồng thời và kiểm bộ giám sát bắt được xung lặp |
| CMD | T=0,1,512,513,1023, tổng 512,513 và vượt 10 bit. Tiền tố ngắn hơn, bằng và lớn hơn cache_len, thiếu model, nạp với tiền tố khác 0. Sai căn, vừa khít, vượt một từ ở từng vùng. Bỏ qua địa chỉ tắt. Thử lỗi kép và lệnh kế khi đang bận |
| DESC | Đổi riêng từng trường §8.2, bảy kích thước, từ cuối, bit dự phòng, loại, layer, độ dài, thứ tự, lặp, thiếu, chồng bảng hoặc mục trước. Thử A+S vừa khít, thêm một trang, bit 63 và tràn U64. Sai định dạng vẫn xét hết bảng, không đọc theo mục sai |
| LOAD | Nạp tốt, dùng lại, nạp ảnh bố trí khác, nạp lỗi rồi thử dùng lại. Theo dõi 3072 vị trí toàn cục, chỉ 2084 ghi hữu ích trong 2242 vị trí đầu. Kiểm lỗi đầu, giữa, cuối và cả đệm. Kiểm đường giá trị nạp tới nơi dùng với ảnh chức năng LOAD-DATA/C bên dưới |
| LAY | Một layer với dữ liệu thật cho T=1,2,3,4,9,10,512, thêm (63,2). Đối chiếu đến residual sau FFN, đủ 15 tên theo phạm vi, KV và các đường ghi. Lặp layer cuối thu gọn. Ghép 0→1 và 28→29, kiểm đổi nửa và bộ điều phối, cùng một mảng |
| CORE | Dùng đủ 30 layer. Chạy liền 512, lượt mới T=1, 63+1+1 và 511+1 theo Chặng 4. Chạy liền 65 làm đối chứng cho 63+2 và 62+3, liền 66 cho 62+4. Thêm 63+9 và 9+1, so với lượt liền có cùng điểm cuối. So logits, ID và toàn KV tại mốc chung. Thử cắt tiền tố rồi nối nhánh khác, từ chối vượt 512 và chạy lặp |
| GEN | Testbench đóng vai firmware. Prefill, nhận ID sau lệnh thành công, đối chiếu với greedy của golden, rồi đưa chính ID nhận được vào lệnh T=1 tiếp theo. Cập nhật tiền tố theo số token **đã xử lý**. Chạy ít nhất ba decode liên tiếp với prompt đủ chỗ. Dừng trước lệnh kế nếu nhận EOS, đạt giới hạn sinh hoặc hết context |
| RST | Reset đồng bộ khi rỗi và từng trạng thái §8.3.2, cả khi còn giao dịch, FIFO đầy, chờ token ra hoặc trả bộ đếm. Xóa hiệu lực hai phía, không đợi phản hồi cũ. Thử dùng lại model phải bị từ chối, sau đó xóa lỗi và nạp mới chạy đúng |
| ERR | ID 49152,65535 ở đầu, giữa, cuối. Tiêm 01,10,11 vào từng luồng đọc ở nhịp đầu, giữa, cuối và phản hồi ghi. Kết hợp với chặn riêng hai kênh ghi, đọc trễ, chia, xả, đổi pha và ghi đích. Kiểm ưu tiên, thu hồi rồi chạy lại theo quy trình dưới |

Các ca con sau cần kết quả riêng. B dùng đầu vào khối khi cần tạo sự kiện
phòng vệ. C dùng đủ RTL và cổng ngoài thật.

| Ca con và cấp | Kích thích và kết quả cần thấy |
|---|---|
| LINK-HEAD/B | Cho DMA xong trước HEAD, cùng cạnh vào HEAD, trước, trùng và sau argmax. Thử hủy cùng cạnh xác nhận. Kiểm mở cờ từ start, hợp xung mới với cờ cũ và xóa đúng một lần. Với đệm W 196.608 byte và LM cần 28.311.552 byte, DMA không thể hoàn tất trước HEAD qua cổng lõi thật |
| CORE-HEAD/C | Tắt ghi logits để DMA có thể xong khi mảng còn tính. Bật ghi, giữ phản hồi cuối để argmax xong trước DMA. Kiểm đủ W, hai xác nhận, đúng một OUT và một ID. Tạo tình huống bằng cổng bộ nhớ và token |
| LINK-COPY/B và L | Thử mm trước, copy trước, cả hai cùng cạnh và từng bên chờ. Tách copy nhận lệnh khỏi copy xong. Cho phép chuyển sang phép hai khi cả hai lệnh đã nhận và các điều kiện khác đủ. Chỉ lấy mục cần hệ số mới sau copy_done. Lặp với bộ ba đầu thường và layer cuối. Với EMB, nhận cấu hình khi bản ghi chưa có. Với NORM, thử từng điều kiện chưa sẵn và nguồn hệ số của norm cuối |
| CORE-LAST/C | Với 63+2 và 62+3, ở layer 29 theo dõi K/V của mọi token, A12 và Q của token cuối, đổi số hàng mỗi nhóm 2→1 hoặc 3→1 sau khi mảng rỗi và giữ W tách. Với 62+4, kiểm W chung→tách đúng một lần sau khi trả hết. Kiểm tổng hàng cũ được xả trước khi đổi, layer 29 không ghi residual, so logits và KV với lượt liền. Giữ ca LAY/L để định vị |
| FLOW-CE/B và C | Ở B, so khối cuối chế độ chung T=10 (chín hàng bật, một hàng hữu ích) với T=1 chế độ tách (hàng 0,3,6 bật). Để cây còn dữ liệu hoặc đường xả còn dịch khi nguồn đứng. Thử lần lượt còn mục, còn nợ, kết quả bị chặn, rồi rỗng và có việc lại. Kiểm CE, mask, kill/reset thắng giữ và phản hồi vẫn về khi bộ sinh đã xong. Ở C, quan sát tiến độ; phép đo chuyển mạch thuộc V-HĐ/S |
| LOAD-DATA/C | Giữ một lượt ảnh v2.0 gốc. Với mỗi lớp hệ số hoặc LUT, tạo ảnh thử chức năng riêng, đổi một mục kiểm được là có sử dụng và vẫn nằm trong miền chấp nhận. Giữ RTL và cấu hình C. Theo dõi mã từ DDR qua RAM tới làn, đối chiếu kết quả thay đổi bằng phép tính độc lập. Ảnh thử chỉ dùng kiểm chức năng |
| BAD-LỊCH/C và B | Tạo cặp ảnh chỉ khác một hệ số hoặc LUT nằm ngoài miền số, giữ nguyên bảng mô tả, địa chỉ, ID, lịch đáp ứng và chặn. Cấp ảnh kiểm qua mô hình bộ nhớ. So từng bước, thứ tự và chỉ số, yêu cầu DDR, loại lỗi và điều kiện kết thúc; dùng mã số học chỉ cho ảnh tốt. Với S thấp/cao, μ=0, chỉ số hoặc số dịch không tạo được bằng cổng hợp lệ, kiểm đường chặn ở B và ghi lý do tách cấp |

| Ca toàn lõi ngoài cấu hình mặc định | Bộ tham số `MEM_DW/MEM_LEN_W/MEM_AW` và hạn mức đọc/ghi | Lượt bắt buộc |
|---|---|---|
| WRITE và ERR cổng 128 bit | 128/8/28, 1/1 | Ảnh tốt ghi qua trang, đoạn cắt giữa từ 512 bit. Lặp với lỗi đọc khi ghi mới đã chọn. Theo dõi từng đoạn và chạy lại |
| WRITE và ERR cổng 256 bit | 256/7/31, 3/2 | Ảnh tốt ghi qua trang. Lặp với phản hồi ghi trước gây lỗi trong khi đoạn sau đã chọn và còn nợ, nếu vết chứng minh cả hai giao dịch đã được mở |
| WRITE và ERR cổng 512 bit | 512/6/31, 8/2 | C mặc định. Thử 64+128 và 128+64 byte ở gốc căn trang, cùng ca đối chứng gốc lệch. Chạy lại bật rồi tắt ghi sau lỗi hợp lệ ở cổng |

DESC/B,V có thêm `MEM_AW=32` với vùng hợp lệ trên 2 GiB. Dùng mô hình địa
chỉ thưa để thử `MEM_AW=64` và 65, bit 63, cộng rộng theo DR-08-09 và mở
0. Tại AW=64, thử vùng vừa khít đến $2^{64}$ và vượt cận. Tại AW=65, giữ
đúng 64 bit gốc của mục trong bảng và không mất carry khi cộng offset. Tách
thiếu khả năng dựng một cấu hình khỏi kết quả từ chối hợp lệ.

Với GEN, kiểm lại EOS (`<|endoftext|>`, ID 0) trong cấu hình model và
tokenizer của đúng phiên bản đã nêu ở PACK. Đếm riêng số ID **đã trả** từ
lệnh prefill trở đi và số vị trí **đã xử lý** trong KV. ID vừa trả chỉ
chiếm một vị trí KV khi lệnh sau nhận và xử lý nó. Trước khi phát lệnh tiếp,
testbench kiểm cả ba điều kiện dừng. Lưu số lệnh, dãy ID, `st_cache_len`,
lý do dừng và kiểm không có lệnh thừa.

| Ca con | Dữ liệu chọn trước bằng golden | Kết quả cần thấy |
|---|---|---|
| GEN-EOS | `[504, 1977, 436, 690, 30, 198, 15964, 36588]` là mã token của `The story was over.\nTHE END` theo tokenizer đã pin, với `\n` là xuống dòng. Giới hạn sinh 4. GoldenModel và runtime nhanh v2.0 cho cùng hàng logit cuối, chọn ID 0, mã logit tại ID 0 bằng 60 | Một prefill T=8 trả ID 0, KV dài 8 và không phát lệnh tiếp. Ca đã có dữ liệu phần mềm, kết quả C lấy từ đầu ra RTL thật |
| GEN-LIMIT | 100 token đầu của `wikitext2:validation:480`, giới hạn sinh 4. Golden cho `[260,3018,6958,282]` | Một prefill và ba decode, trả 4 ID, KV dài 103. Thử thêm giới hạn 1, chỉ prefill, trả ID 260, KV dài 100 |
| GEN-CTX | 511 token đầu của cùng bản ghi selection, giới hạn sinh 4. Golden cho `[691,404]` | Một prefill và một decode, trả 2 ID, KV dài 512. Dừng trước lệnh vượt giới hạn context |

Ca thử bộ lái với ID giả chỉ kiểm trình điều khiển. GEN-EOS toàn lõi dùng
ID thực do RTL trả. Với CORE, dùng ID cố định khi đối chiếu hai cách chia,
kể cả khi khác token greedy.

**Hủy ghi và ưu tiên lỗi.** Dùng chung bộ lái WRITE, FLOW và ERR. Ở V, xác
nhận trạng thái đúng cạnh lỗi cho từng biến thể gồm chưa chuyển kênh nào, chỉ
địa chỉ, chuyển một phần dữ liệu, đủ dữ liệu trước địa chỉ, và cả hai đã
xong còn chờ phản hồi. Nhánh dữ liệu một phần cần đoạn nhiều nhịp. Đoạn 64
byte trên cổng 512 bit có một nhịp. Khi giữ phản hồi ghi trước và mở đoạn mới,
cần hạn mức 2. Dùng lỗi đọc trên nợ thật hoặc lỗi phản hồi ghi trước khi có
hai nợ thật. Kiểm không chọn đoạn mới ngay cạnh lỗi, gửi hết đoạn đã chọn,
`last` đúng, giữ ngăn tới nhịp cuối và không đợi `log_free` của vòng dở.
Tiếp tục phục vụ phần đã cam kết. Khi vào ERROR, hai ngăn rỗng, không ghi
nội bộ muộn, không done hay giao ID. Lặp ở C bằng các giao dịch có thật.

| Ca con ERR | Cấp và điều kiện cần quan sát |
|---|---|
| ERR-ƯU-TIÊN | Ở B, kiểm tổ hợp không thể kích từ ngoài và kết quả thành công trùng kill. Ở V/C, tạo lỗi đọc cùng cạnh ID sai trong EMB và lỗi đọc cùng phản hồi ghi lỗi trong HEAD khi còn cả hai nợ. Kiểm mã 5 thắng 4 hoặc 6, cả hai bắt tay ngoài vẫn tính và địa chỉ lỗi là gốc yêu cầu cũ. Lỗi định dạng 3 kiểm riêng tại DESC. Bảng sai kết luận trước EMB và ghi logits, nên chỉ kiểm tổ hợp mã 3 với 4 hoặc 6 tại B |
| ERR-CÙNG-CẠNH | Kiểm yêu cầu cũ đã chọn nhận cùng cạnh last của yêu cầu khác, thay ID mới khi DMA lấy ID cũ nếu giao diện cho phép, lỗi trùng đổi pha, chờ bộ ba và xác nhận cuối. Lưu vết trước cạnh và số lần kích hoạt. Reset đồng bộ, có thể xóa nợ hai phía, là ca riêng với kill còn phải trả nợ |

**Phục hồi cache và model.** Tạo trạng thái ban đầu có model hợp lệ, nửa 0
chứa hệ số layer 0 và cache dài 70. Bắt đầu mỗi nhánh sau từ cùng trạng thái.

| Ca trên C | Kích thích | Kết quả cần thấy |
|---|---|---|
| CMD-TỪ-CHỐI | Lệnh nạp có `L_prev=1` và địa chỉ sai; đối chứng chỉ sai địa chỉ | Lỗi 1 ưu tiên 2. Thử mã 2 riêng. Giữ `cache_len=70`, mọi byte KV, model và trạng thái nửa 0. Không start, DMA hay DRAIN. Đọc thống kê bằng 0 |
| LOAD-MẤT-MODEL | Lệnh nạp hợp lệ, rồi sai bảng, lỗi đọc bảng hoặc lỗi ở từ đệm GLOBAL | `cache_len=0`, không khôi phục model cũ. Sau xóa lỗi, lệnh dùng lại trả mã 1, sau đó nạp tốt và chạy lại đạt |
| ERR-GIỮ-TIỀN-TỐ | Lệnh dùng lại `(L_prev,T)=(63,2)`, bật ghi logits và gây lỗi muộn sau ghi KV tại 63 và 64 | Giữ `cache_len=63` và mọi byte tiền tố `[0,63)`, giữ model, vô hiệu hai nửa hệ số, bỏ logits dở. Sau xóa lỗi, lệnh `L_prev=64` bị từ chối. Lệnh `L_prev=63` với ID khác phải nạp layer 0 và khớp golden. Chạy lần kế khi tắt ghi để bắt kết quả còn sót |
| ERR-XÓA | Tách xóa sớm trong DRAIN, xóa ở cạnh ERROR đầu và xóa trễ sau nhiều chu kỳ | Xóa sớm bị bỏ. Bốn trường lỗi bằng 0 ngoài ERROR và giữ lỗi đầu trong ERROR dù có lỗi thứ hai. Bộ lái bỏ token đang giữ khi thấy `st_err`, kể cả cạnh xóa đầu tiên. Lệnh kế chỉ dùng ID mới |

## Bộ đếm và hiệu năng

**COUNT** là điều kiện trước khi dùng số liệu. Theo [§9.8](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo)
và [§10.3–10.4](../design/compute_core/10-quan-sat.md#103-đếm-chu-kỳ-và-lưu-lượng),
dựng bộ đếm tham chiếu từ các cạnh cổng, quyết định dành bước và xác nhận thực.
Không lấy `array_event`, `w_full` hay xung cuối pha làm chân lý. Tính lại từ
điều kiện nguồn, quyền, chỗ và lần ghi. Đối chiếu cả dây sự kiện và kết quả đọc.

- Xóa logic lúc nhận lệnh kể cả sai. Bắt đầu từ cạnh kế, tính mọi cạnh có
  `st_busy` trước cập nhật, gồm cạnh giao token hoặc kết thúc DRAIN. Loại thời
  gian rỗi, done và chờ xóa lỗi. Đọc hết các chỉ số cần dùng trước khi phát
  lệnh kế. COUNT-ĐỌC ở B, V và C đọc hết 512 chỉ số trước lệnh kế. Với
  COUNT-SÁT, chạy một lượt lặp riêng, nhận lệnh vào cạnh rỗi đầu, lấy mẫu thụ
  động và kiểm yêu cầu đọc bị bỏ. Để thử mẫu cũ, nhận `perf_req` ở cạnh
  trước, nhận lệnh mới ở cạnh trả và so cả cờ tràn cũ.
- So từng chỉ số 0…21, 30 × 11 ô ở `32+16ℓ+o` với o=4…14 và các ô chưa
  dùng. Kiểm thứ tự chọn khi có nhiều lý do chờ, hủy trùng chuyển pha, chặn
  xả, đầy W và bắt tay ngoài, DRAIN dài và lỗi thứ hai. Khi không tràn,
  [đối soát các số đếm và tổng byte](#kiểm-tra-tính-nhất-quán-của-bộ-đếm).
- Thử đọc liền, khi bận, ERROR, trùng nhận lệnh và trùng trả kết quả cũ, reset
  giữa hỏi và trả. Ép từng loại bộ đếm sát trần ở cấp khối. Thử vừa bằng trần,
  vượt một, vượt nhiều byte, đọc lại sau xóa lỗi và lệnh mới. Theo dõi số lần
  ghi BRAM tại từng cạnh, so cả chỉ số và dữ liệu. Thử ô RAM còn dữ liệu lệnh
  cũ nhưng ô hiện chưa dùng, kill trùng nhận `mm` hoặc cuối O/down, đếm pha
  lặp sát tràn ở B, cộng nhiều byte sát tràn ở V. Tạo đồng thời dữ liệu đọc
  và ghi rồi dừng riêng đọc để phân biệt `data_idle` và `rd_gap`. Chạy lại
  kiểm đếm trên lượt thật trước đo.

### Kiểm tra tính nhất quán của bộ đếm

Trong COUNT và PERF, kiểm [DR-10-32 và DR-10-33](../design/compute_core/10-quan-sat.md#105-quan-hệ-giữa-các-số-đếm)
ở cấp S khi bộ đếm không tràn. Đối chiếu số byte với các giao dịch thực tế.
Ví dụ, lượt decode dùng lại model và hệ số layer 0 đọc 136.028.800 byte,
ghi 0 hoặc 49.152 byte tùy cấu hình ghi logits.

Cộng 11 ô của mỗi layer để lấy thời gian layer đó. Cộng các ô cùng mã phép
qua tất cả layer để lấy tổng theo phép. Không cộng thêm thời gian chờ hay
`rd_gap` vào `busy`.

**Ý nghĩa của các bộ đếm chờ.** `drn_block` đo việc bị chặn ngay trước khối hậu
xử lý, còn `wait_drn` chỉ đo phần chặn đã lan tới mảng. `data_idle` đo cổng dữ
liệu trống tại biên lõi; không được suy ra trạng thái vật lý của DRAM từ tín
hiệu này.

Số chu kỳ theo pha biểu thị thời gian trôi qua theo lịch. Ví dụ, khi mảng
đang phát V trong lúc K còn xả, chu kỳ được tính cho V. Nếu lượt bị hủy,
số chu kỳ của pha đang chạy chỉ tính tới cạnh phát hiện lỗi.

**PV ngắn trong ATT và COUNT.** Theo [§4.7.4](../design/compute_core/04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile)
và [DR-10-09](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt),
ghi cạnh nhận cặp E,V đầu tiên làm mốc 0. Đặt lần `cap` trước cách mốc này
hơn 64 cạnh, đủ ngăn xả, cấp liên tục và không hủy. Kiểm tại đầu đường căn
hàng. Dot-product vẫn có `k_len=L`; tile PV có thời gian tối thiểu
`max(L,64)` cạnh. Hai `cap` liên tiếp cách nhau ít nhất 64 cạnh. Bước đầu PV
không mang `cap`; `spacing` tính khi bước kết thúc đang được xét và chưa đủ
khoảng cách. Kiểm hành vi ở giao diện, để ngỏ cách dùng điều kiện chung cho
mọi tile trong hiện thực RTL.

| L | Số lần `issue` | Số lần `spacing` | Cạnh `finish` duy nhất |
|---:|---:|---:|---:|
| 1 | 1 | 63 | 64 |
| 63 | 63 | 1 | 64 |
| 64 | 64 | 0 | 64 |
| 65 | 65 | 0 | 65 |

Ở cấp khối, dùng testbench lái nguồn E và tín hiệu còn ngăn xả để kiểm
thứ tự ưu tiên. Với L=63, ngắt E một cạnh sau bước đầu. Phải có đúng một
`wait_e`, không còn `spacing` và vẫn kết thúc ở cạnh 64. Với L=1, báo hết
ngăn xả đến hết cạnh 64 rồi báo còn chỗ. Cạnh 1…63 vẫn tính `spacing`,
cạnh 64 tính `wait_drn`, cạnh 65 tính `finish`. Không cộng thời gian chờ
hai lần vào `busy` hoặc đoạn V tới O.

### Điều kiện S2 và B0

Theo [S1–S6](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống),
dùng một kênh riêng, đỉnh 19,2 GB/s, 64 byte mỗi nhịp dữ liệu lõi.
Chỉ dùng **một cấu hình danh định** cho mọi lượt đo hiệu năng ở Chặng 6.
Xung giả định 300 MHz, cổng 512 bit, băng thông duy trì 85% đỉnh
(16,32 GB/s), trễ đọc 550 ns (165 cạnh) từ cạnh nhận yêu cầu tới cạnh
chuyển từ đầu. Đây là điểm mô phỏng trong khoảng S2. Kết quả chỉ đại diện
cho điểm này. Các ca chặn, thay đổi độ trễ và lỗi của DMA, FLOW và ERR
vẫn kiểm chức năng riêng, không dùng so B0.

1. Dùng vị trí pha 0…19, bỏ 6, 13 và 19, lấy pha 0 tại cạnh reset mô hình.
   Giữ pha tiến liên tục và lưu pha tại cạnh nhận từng lệnh. Chỉ nhận yêu cầu
   đọc ở cạnh n khi xếp được từ đầu ở n+165 và các từ sau theo thứ tự, giữ
   `ready` thấp nếu chưa xếp được. Không tích lũy nhịp chưa dùng. Lưu lịch đặt
   và dùng khe để phát lại.
2. **V-S2** hiệu chuẩn bằng luồng đọc đủ tải, ít nhất 64 burst 4 KiB và giới
   hạn tám yêu cầu chờ. Tách pha làm đầy và đuôi, kiểm 17 lần chuyển trên
   từng cửa sổ 20 cạnh trọn lịch khi nguồn có đủ yêu cầu và trễ đúng 165
   cạnh từng yêu cầu đã nhận. Kiểm cả nhịp nợ tối đa tám và lỗ do mô hình.
   Ghi riêng thời gian chờ từ valid đến nhận, trễ tới từ đầu và thông lượng
   thực toàn lượt. Tách thời gian thiếu yêu cầu từ lõi. Nếu mô hình sai lịch,
   loại lượt khỏi đối chiếu B0, giữ kết quả chức năng hợp lệ và đo lại.
3. Dùng chung 17 vị trí dữ liệu cho lượt bật ghi. Giữ các nhịp đọc đã hẹn.
   Khi có dữ liệu ghi đang chờ, cấp khe chưa hẹn sớm nhất theo thứ tự nhịp
   ghi trước khi hẹn thêm đọc.
   Phản hồi ghi ở cạnh sau khi đủ địa chỉ và dữ liệu. Ghi lại lịch phân xử.
   S2 quy định cách đo băng thông trên luồng đọc dài.
4. Chạy ca chức năng ở biên 30/300 cạnh và 70/90% ngoài lượt đo danh định.
   Ghi riêng ca dồn hàng và trễ 301/1024 cạnh. Các ca này chỉ kiểm chức năng.

| Lượt | Điều kiện, bắt đầu một cửa sổ mới cho từng lệnh | Kiểm lưu lượng và kết quả |
|---|---|---|
| PERF-D | T=1, L=1,63,64,65,511,512. Chuẩn bị tiền tố và giữ model, nửa 0 chứa layer 0 từ lượt trước. L=1 dùng lại với tiền tố cắt về 0. Tắt logits, token vào và đích ra luôn sẵn | 136028800 byte đọc, 0 ghi. So từng điểm với [B0](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) 7,9–10,2 ms/token |
| PERF-P | T=512, tiền tố 0, cùng trạng thái nạp sẵn, lịch DDR và token như trên | Đọc 136355840 byte gồm 512 bản ghi embedding, ghi 0. Báo thời gian cả lượt, B0 chưa có ngưỡng prefill |
| RELOAD | Đối chứng PERF-D tại L=1 với nạp bảng và khối toàn cục. Thêm lượt dùng lại model hợp lệ sau hủy làm mất nửa 0 | Lượt thiếu nửa 0 thêm 45056 byte. Nạp lại còn thêm 4096+12288 byte. Báo riêng phần chu kỳ DESC, GLOBAL và chênh toàn lượt |
| PERF-W | Lặp PERF-D cùng ID, KV và lịch cấp, chỉ bật logits. Thử gốc căn trang và lệch trang | Đọc như PERF-D, ghi 49152 byte. Đo từ chọn đoạn đầu tới phản hồi cuối và chênh busy, không cộng phần chồng lấp |

Với mỗi lượt, ghi $T$, $L_{prev}$, độ rộng cổng bộ nhớ, trạng thái nạp model
và hệ số layer 0, cờ ghi logits, cách cấp token, điều kiện nhận kết quả và
lịch đáp ứng bộ nhớ. Báo `busy`, byte đọc và ghi ở cạnh chuyển thật, chu kỳ
theo pha, chờ nguồn, chờ bộ đệm, tràn và trạng thái đối chiếu mã.
Với tần số $f$ Hz, thời gian lượt là `busy` $/f$ giây. Với decode một lệnh
mỗi token, tốc độ riêng của lõi là $f/$ `busy` token/s. Thay $f=300.000.000$
cho lượt đo danh định và ghi **300 MHz giả định**. Dùng số cạnh của RTL để
quy đổi thời gian. Tách điểm trong khoảng, nhanh hơn và chậm hơn B0, giải
thích chênh theo độ dài context và trạng thái đầu lệnh. Không tự đặt
ngưỡng mới. Không báo tốc độ từ lượt lỗi, tràn, sai mã, thiếu mẫu hoặc
COUNT chưa đạt.

**GAP** đo trực tiếp ở đầu đường căn hàng, cho mọi L của PERF-D. Giữ dãy
cạnh `w_take` nhóm 0 và loại phép. Mỗi khoảng là hiệu hai cạnh liên tiếp trừ
một. Tìm khoảng dài nhất trực tiếp từ dãy cạnh này. Phân loại từng cạnh theo
[§7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode).
Tách thiếu W, thiếu hệ số do DMA, khởi động, token và nghẽn ghi khỏi dừng nội
bộ. Nếu nhiều lý do chồng nhau, ghi từng cờ, đếm thời gian thực một lần và thử
lại ở B hoặc L với nguồn có sẵn để xác định phần nội bộ. GAP/S chỉ lấy mẫu
thụ động trên lượt danh định. Ghi khoảng dài nhất, vị trí, từng đoạn V→O,
các chuyển phép còn lại và tổng từng layer theo DR-07-07…14. Với cả sáu L,
kiểm giới hạn 1728 cạnh V→O, hai cận 1280 và 576 cạnh, 17 chuyển ngắn và tổng
4881 cạnh theo định nghĩa §7.1.3. Tại L=512 phân rã 320/512/160/512/224 cạnh,
cho phép bù trong 1728. Với L ngắn dùng độ dài QK và PV theo đặc tả; chỉ tính
spacing của PV một lần. Dùng ca B/L riêng để chặn xả hữu hạn. Tính các mốc
đầu và cuối theo §7.1.3, không đếm trùng cạnh.

Theo [§5.4.5](../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ),
ghi số khe trước mỗi cạnh, đỉnh, số mẩu hoàn tất và nợ kể cả yêu cầu giữ valid.
Kiểm trực tiếp cạnh mà chỉ riêng thiếu khe ngăn chọn nhóm 0, đối chiếu với
`w_full`, mục tiêu 0 khi decode đúng điều kiện. Không suy trượt từ cận đủ.
Kiểm thêm số bước phát [§4.9](../design/compute_core/04-matmul-os-g.md#49-số-chu-kỳ-và-throughput)
và phần dừng theo tốc độ cấp đã hiệu chuẩn, 54,4 byte/cạnh ở S, không lấy
byte/busy của lõi đang nghẽn làm cận. Đối chiếu từng cạnh chỉ bị chặn vì
thiếu khe, kể cả khi điều kiện đủ về n₀ hoặc f₀ không thỏa. Prefill được
phép đầy nhưng phải tránh ghi đè hoặc đọc lại từ DDR.

### Đo hoạt động chuyển mạch

**V-HĐ.** Trong cùng cửa sổ mô phỏng, đếm số hàng hoạt động, tích hữu ích và
số lần bật đọc và ghi ở từng bank. Với QK, loại các cột bị che khỏi số tích
hữu ích. Khi cần chẩn đoán, đếm thêm số bit đổi giữa hai cạnh trên các đường
W, activation, xả và điều khiển. Ghi thời gian chờ, tổng số đếm và số đếm trên
mỗi token. Chỉ so các lượt có cùng chuỗi ID, tiền tố, cấu hình và lịch đáp ứng
bộ nhớ. Chỉ báo năng lượng mỗi token khi có phép đo hoặc ước tính công suất,
kèm phương pháp và cửa sổ đo.

## Tổng hợp OOC

**OOC** dùng Vivado 2023.2, Alveo U200, `xcu200-fsgd2104-2-e`. Đầu vào là
toàn bộ lõi đã qua kiểm chức năng, cùng cấu hình C. Gồm điều phối, DMA, mảng,
hậu xử lý, mọi RAM và thống kê. Loại testbench, mô hình hành vi, điểm dò mô phỏng,
vỏ SoC và MIG. Giữ cổng lệnh, token, bộ nhớ và trạng thái thật. Không buộc hằng
các đầu vào để giảm diện tích. Dùng primitive hoặc RAM suy ra như thiết kế thật.

Quy trình Tcl dự kiến chạy bằng bộ chọn công cụ cục bộ với đối số
`vivado -mode batch -source "$SCRIPT"` trong thư mục kết quả riêng. Tệp nguồn,
tên đỉnh, generic và XDC sẽ lấy từ cấu hình
đã kiểm. Đọc XDC **trước** tổng hợp, có `create_clock -name clk -period 3.333 [get_ports clk]`
(mục tiêu 300 MHz, làm tròn ns). Ghi rõ ràng buộc I/O giả định nếu có,
báo các đường chưa ràng buộc, không đặt ngoại lệ để che đường nội bộ.

```tcl
set part xcu200-fsgd2104-2-e
foreach f $sources {read_verilog -sv $f}
read_xdc $xdc
synth_design -top $top -part $part -mode out_of_context -flatten_hierarchy rebuilt -generic $generics
if {[llength [get_clocks -quiet clk]] != 1} {error "Missing or ambiguous core clock"}
report_clocks -file clocks.rpt
check_timing -verbose -file check_timing.rpt
report_utilization -file utilization.rpt
report_utilization -hierarchical -file hierarchy.rpt
report_timing_summary -file timing_synth.rpt
write_checkpoint post_synth.dcp
```

- Lưu phiên bản và bản dựng, part thực, thứ tự đọc, tham số và định nghĩa,
  XDC, chiến lược, Tcl, lệnh, log, mã thoát và báo cáo. Kiểm tên đỉnh, các
  khối còn đủ, không hộp đen, đường dữ liệu bị cắt, RAM bị tối ưu mất hoặc
  cảnh báo chưa giải thích. Kiểm netlist cho phép ghi byte, parity, ECC,
  chiều rộng, chiều sâu, cổng, tầng trễ và CE. Đối chiếu cả RAM suy ra thành
  thanh ghi hoặc LUT ngoài dự kiến.
- Đối chiếu từng dòng [§3.6](../design/compute_core/03-du-lieu-bo-nho.md#36-tổng-tài-nguyên)
  bằng báo cáo phân cấp và thống kê primitive theo instance. Tách activation
  9 × 10 và KV 3 × 8 × 8 URAM, đệm W, hệ số, LUT, FIFO, bảng địa chỉ và
  thống kê. Thử nghiệm mẫu 282 URAM trên U200 đã xác nhận đường công cụ.
  Khi bàn giao, dùng báo cáo toàn lõi từ đúng danh sách nguồn, tham số và XDC
  của bản đã kiểm để đối chiếu S4, kể cả tài nguyên ngoài hai cụm URAM.
- So cấu hình pipeline và độ trễ với bản đã mô phỏng. Không quét số tầng
  hoặc thêm thanh ghi để xử lý timing trong Chặng 5–6. Nếu OOC báo đường
  chậm, lưu đường đó và độ dư thời gian. Chỉ xem xét chỉnh pipeline khi
  kết quả sau đặt và định tuyến trên VCU118 không đạt yêu cầu theo
  [S3](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống).
- Báo LUT tổng và phần làm bộ nhớ, FF, DSP48E2, RAMB36 và RAMB18 riêng,
  BRAM36 tương đương (số RAMB36 + số RAMB18/2, tránh cộng trùng
  với tổng tile), URAM288. Ghi thực dùng, dự kiến, chênh lệch, nguyên nhân và phần
  dư so [S4](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống)
  khoảng 2280 DSP, 720 BRAM36, 320 URAM của một SLR XCVU9P. LUT và FF
  chưa có trần S4. So cả dự toán 576 DSP mảng, khoảng 663 DSP toàn lõi,
  78 BRAM36 và 282 URAM. Phân biệt lệch dự toán, sai cấu trúc bắt buộc và
  vượt ngân sách. Ghi WNS sau tổng hợp như thông tin chẩn đoán.
- Nếu thiếu khối hoặc sai cấu hình, lượt OOC không hợp lệ. Nếu vượt ngân sách,
  khoanh theo phân cấp, sửa và chạy lại hồi quy cùng OOC trước khi kiến nghị
  chuyển chặng. Chưa kết luận đặt vừa một SLR hoặc đạt timing sau định tuyến.
  [Chặng 8](../PLAN.md#8-triển-khai-đo-và-chạy-demo-trên-vcu118) vẫn triển khai VCU118.

**Phạm vi của phép thử 282 URAM.** Vivado 2023.2 đã tổng hợp thành công
mẫu Verilog có 282 RAM độc lập, mỗi RAM 4096 × 72 bit với `ram_style="ultra"`.
Mỗi RAM có đường cho phép ghi riêng và đầu đọc quan sát được. Lệnh thử là
`synth_design -top probe -part xcu200-fsgd2104-2-e -mode out_of_context`,
sau khi đọc nguồn mẫu. Bộ đếm cell `URAM288*` và `report_utilization` cùng
cho 282 trên tổng 960. Hồ sơ Chặng 6 phải ghi báo cáo trên RTL toàn lõi.

## Hồi quy và nghiệm thu

Mỗi lần ghép, chạy ngay LINK hai đầu, ca của khối vừa đổi, ca của mọi bên dùng
trực tiếp và các đường đã ghép đi qua chỗ đổi. Chạy cả cấu hình không chặn và
chặn, kiểm reset và hủy giữa đường. Thêm ca tái hiện tối thiểu của mỗi lỗi
vào bộ kiểm chung trong `tb/`. Chạy lại từ trạng thái sạch trước mỗi lần
nghiệm thu. Khi một phép kiểm dùng chung thay đổi, mọi kết quả dựa trên phiên
bản cũ của phép kiểm đó cần được xác minh lại.

| Thay đổi | Nhóm phải chạy lại ngoài ca cục bộ |
|---|---|
| Bố trí DDR, công cụ đóng gói, tham số thật, mô hình bộ nhớ | PACK, DESC, LOAD, DMA, các luồng WGT/COEF/EMB/WRITE, ERR, LAY, CORE, GEN, COUNT và hiệu chuẩn lại V-S2 trước đo |
| Giao diện, FIFO, độ trễ, RAM, lịch hoặc phân xử | CFG, PIPE, FLOW, FIFO, RAM, ACT, CACHE, LINK, ARRAY, POST và mọi đường tính dùng chỗ đổi. Thêm RST, ERR, LAY, CORE, COUNT, GAP |
| Điều phối, trạng thái qua lệnh, xử lý lỗi | CMD, DESC, LOAD, LINK, FLOW, WRITE, RST, ERR, LAY, CORE, GEN và COUNT |
| Phép tính, dấu, bề rộng, ánh xạ DSP | NUM, MAC, BAD, V-DSP nếu đổi mảng, toàn bộ ca đường tính bị ảnh hưởng, LAY, CORE, GEN và V-MẪU tại điểm thay đổi |
| Thống kê, lịch DDR hoặc ràng buộc tổng hợp | COUNT, V-S2, GAP, PERF, RELOAD, V-HĐ theo phần ảnh hưởng. Dựng lại OOC khi đổi RTL, cấu hình hoặc XDC. Nếu sửa RTL để đạt mục tiêu, kiểm lại cả chức năng |

Giữ nguyên golden khi chỉ đổi kiến trúc thực thi. Nếu phải sửa số học, dừng
dùng kết quả cũ để nghiệm thu phiên bản mới. Theo [D03](../DECISIONS.md#d03-chốt-contract-theo-từng-phần-hàm-phi-tuyến-chọn-trong-lúc-thiết-kế)
và [D06](../DECISIONS.md#d06-dùng-selection-và-heldout-trong-giai-đoạn-thiết-kế),
cần quyết định đổi phiên bản v2.x, cập nhật hợp đồng, golden, đặc tả và dữ
liệu, đánh giá trên selection rồi xác nhận bằng heldout mới độc lập sau chốt.
Tạo lại ảnh, kết quả chuẩn và chạy lại toàn bộ. Không chỉnh dung sai.

### Kết luận từng ca

- **Đạt** khi đã chạy đủ biến thể bắt buộc, đúng mọi kết quả, kích hoạt các
  điều kiện cần kiểm, đủ giao dịch và kết thúc đúng hạn. Ca âm phải thấy đúng
  lỗi, thời điểm, trạng thái sau lỗi và khả năng chạy lại như đã chỉ định.
- **Trượt** khi có sai lệch, assertion sai, mất tiến độ được chứng minh hoặc
  kết thúc thiếu mẫu. Giữ sai lệch đầu tiên dù sau đó quá hạn.
- **Quá hạn** khi hết chu kỳ cho phép mà chưa kết thúc và chưa xác định lỗi
  cụ thể. Lưu cạnh cuối có tiến triển và hàng đợi chưa rỗng.
- **Chưa chạy** khi chưa thực thi ca. Ghi riêng lý do **bị chặn** nếu thiếu
  đầu vào hoặc còn quyết định mở.
- **Chưa trúng** khi lượt chạy hợp lệ nhưng điều kiện cần kiểm chưa xảy ra.
  **Vô hiệu** khi lỗi dựng hoặc hạ tầng làm mất giá trị bằng chứng. Giữ cả
  lượt đã thử và nguyên nhân để tái hiện.

Ghi từng ca con, kể cả các lượt bổ sung seed nếu có. Tách tình trạng
**phép đo hợp lệ** và **đạt mục tiêu thiết kế**. Một phép đo hợp lệ có thể
cho thấy vượt ngân sách. Bất kỳ tiêu chí chưa đủ bằng chứng nào đều phải
nêu rõ khi xin quyết định, không gộp vào số đạt.

### Đối chiếu tiêu chí cấp chặng

Các số sau dấu chấm là thứ tự gạch đầu dòng trong mục tiêu chí hoàn thành
của [Chặng 5](../PLAN.md#5-viết-rtl-và-kiểm-tra-từng-khối) và
[Chặng 6](../PLAN.md#6-ghép-và-kiểm-tra-toàn-bộ-tinyllm).

| Tiêu chí | Cách xác nhận và hồ sơ tối thiểu |
|---|---|
| 5.1 | Rà hai chiều đặc tả ↔ DR ↔ ca theo từng mốc trước khi hiện thực mốc đó, gồm cận, cổng, điểm so và hai đầu giao diện. Ghi phạm vi đã rà, cấu hình được chọn và điểm mở. Khi nghiệm thu mỗi chặng, đối chiếu ma trận với toàn bộ phạm vi nghiệm thu của chặng đó |
| 5.2 | G, B, V, L tại các mốc [Chặng 5](compute_core_rtl.md#chặng-5). PACK, V-MẪU, V-X, V-DSP, các khối và LAY có bảng số mẫu dự kiến bằng số mẫu quan sát và không có sai khác tại từng điểm. Ghi cả ca biên và trường hợp rút gọn |
| 5.3 | Chạy lại toàn bộ ca áp dụng ở 5 trên cùng bản ghép, gồm LINK và ca tái hiện lỗi. Đính danh sách ca, seed, phiên bản và kết quả sau sửa |
| 5.4 | Đối soát mọi kênh §0 và §9 tới đích, đủ kích thích chờ, reset, hủy, phục hồi và chuyển layer. Không còn lỗi truyền dữ liệu hay điều khiển đã biết. Đối chiếu sổ lỗi với lượt xác nhận từng bản sửa |
| 6.1 | C chạy lại chức năng từ biên ngoài, gồm CMD, DESC, LOAD, CORE, GEN, WRITE, FLOW, RST và ERR. Đủ ID, KV, logits, mã quan sát, phục hồi và kết thúc, gồm EOS thật. Liên kết kết quả 5 còn hiệu lực trên cùng phiên bản |
| 6.2 | Báo cáo kiểm chứng 5–6, COUNT đã kiểm, V-S2, PERF, RELOAD, GAP, V-HĐ và OOC. Đối chiếu B0, S4, nêu chênh lệch, giới hạn, lỗi còn mở và kiến nghị để chủ thiết kế quyết định về tích hợp |

| Phép kiểm | Nguồn và tiêu chí | Ca, cấp và hồ sơ kết quả |
|---|---|---|
| V-MẪU | [§6.8](../design/compute_core/06-hau-xu-ly.md#68-điểm-quan-sát), [ánh xạ tensor](#ánh-xạ-các-tensor-có-tên-trong-configformats), [lấy mẫu](#lấy-mẫu-và-báo-sai-lệch), 5.2, 5.4, 6.1 | LINK và các đường số học ở B, LAY/L, CORE/C. Bảng khóa dự kiến/thực tế cho từng điểm, kể cả đường gộp, nhãn cũ, không có `result`, mẫu trước/sau cạnh, K/V riêng, hai phía E, lần ghi vật lý và khóa bị hủy. Giữ sai lệch đầu trước kill |
| V-X | [Kiểm tra X](#kiểm-tra-dữ-liệu-chưa-khởi-tạo-và-dsp), 5.2, 5.4, 6.1 | RST, RAM, LINK ở B và L; CORE/C tại đường ghép và tái dùng RAM. Bản ghi trạng thái X và mặt nạ hiệu lực theo cạnh, làn và bank |
| V-DSP | [§4.3](../design/compute_core/04-matmul-os-g.md#43-pe), [đối chiếu DSP](#kiểm-tra-dữ-liệu-chưa-khởi-tạo-và-dsp), 5.2 | MAC/B có đối chiếu UNISIM. Ghi CE, OPMODE và P theo cạnh. LAY/L và CORE/C dẫn về cùng bản primitive đã đối chiếu |
| V-S2 | [§0.3](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống), 6.2 | Hiệu chuẩn mô hình DDR bằng bộ cấp đủ tải trước khi chạy PERF, RELOAD và GAP ở S. Lưu lịch bắt tay, nhịp, nợ và trễ từng yêu cầu |
| V-HĐ | [Đo hoạt động chuyển mạch](#đo-hoạt-động-chuyển-mạch), 6.2 | PERF ở S, kèm số hàng hoạt động, tích hữu ích và lượt đọc/ghi theo bank trong đúng cửa sổ đo |

**Hồ sơ giai đoạn 1.** Mỗi đợt có một mã và một bản kê chung gồm commit và
phần sửa chưa commit nếu có, phiên bản công cụ, giá trị thực của từng tham số, tệp ca, dấu
vân tay, lệnh, mã thoát, giới hạn, seed, thời gian, đường dẫn kết quả và nhật
ký cần để tái hiện. Bảng kiểm chứng ghi DR, mã con, cấp ghép, kích thích, số
mẫu, số lần kiểm, lỗi đầu (cạnh, tọa độ, nhãn, cột, làn hoặc bank, địa chỉ,
mặt nạ byte, mong đợi, thực tế theo đường liên quan), trạng thái và
liên kết hồ sơ. Lưu đoạn tín hiệu quanh lỗi nếu cần, ưu tiên bản tóm tắt có
thể kiểm lại cho lượt tốt. Bảng chu kỳ và lưu lượng có một dòng mỗi lệnh ở
cấu hình danh định, ghi T, L_prev, nạp lại, giữ layer 0, bật ghi, độ rộng cổng, lịch
cấp và nhận token, trễ và băng thông thực. Bảng tài nguyên dẫn về báo cáo toàn lõi và phân cấp cùng ràng buộc.
Tách dữ liệu mô phỏng, ước tính sau tổng hợp và phép đo trên board về sau.
So sánh kiến trúc phục vụ bài báo nằm ngoài phạm vi theo
[D08](../DECISIONS.md#d08-nghiên-cứu-và-lấy-số-đo-cho-paper-sau-khi-có-lõi-hoàn-chỉnh).

Truy vết từ [sổ kết quả](../verification/compute_core_results.md) qua mã đợt
tới hồ sơ chứa `(DR, ca con, cấp, cấu hình, phiên bản)` và kết luận từng ca
con. Gộp tóm tắt các ca liên quan trong sổ, giữ từng kết quả và bằng chứng
biến thể trong hồ sơ chạy. Ghi phạm vi đã rà và điểm còn mở riêng với kết
quả thực thi. Trong hồ sơ chạy, phân biệt hiện thực bộ kiểm, lệnh chạy,
lượt đã thử, tính hợp lệ, điều kiện đã trúng và kết luận. Một lượt dùng
chung được đếm một lần, dù liên kết nhiều DR. Nếu điều kiện bất khả thi ở
một cấp, ghi lý do và cấp thay thế. Kết quả cấp thay thế chỉ chứng minh
phạm vi đã kích thích. Vô hiệu kết quả bị ảnh hưởng khi RTL, bộ kiểm,
tham số, dữ liệu, lịch hoặc cấu hình dựng thay đổi.

## Ma trận truy vết

Đọc từ mã trong [đặc tả](../design/compute_core/README.md) sang dòng cùng
mã, hoặc lọc cột ca để lấy toàn bộ DR một ca phải kiểm. Nguồn liên kết tới
mục chứa mã. Chỉ tiêu trong bảng tóm tắt kết quả cần kiểm, chi tiết và cận
theo nguyên văn tại nguồn. Lập ca con cho từng điều kiện phân biệt, kể cả
quy định trong đoạn dẫn, công thức, danh sách và từng dòng bảng, dù mã đặt ở
chú thích hay ở đoạn trước bảng. Giữ từng trường, toán hạng và loại phép.
Một DR có nhiều ca thì cần đủ các ca. Cột cấu hình nêu nơi lấy bằng chứng.
Dấu / yêu cầu đủ các cấp áp dụng cho nhóm ca. Khi các ca chạy ở cấp khác
nhau, cột chỉ tiêu ghi cụ thể từng cặp. Ca PACK luôn cần G, các ca
cấp thấp chạy tại khối trước khi lặp ở cấp ghép đã ghi. **PERF** gồm PERF-D,
PERF-P, PERF-W. Đọc cùng RELOAD để báo đủ bốn trường hợp.

Cách đọc ngược có thể thử ngay với WRITE. Lọc cột ca theo đúng từ WRITE
để lấy các dòng về chia trang, giữ ngăn, độc lập kênh và hủy. Với từng dòng
đó, lần theo mã tới quy định gốc và lập đủ ca con. Mỗi lần sửa, kiểm lại mã
duy nhất ở nguồn, đúng một dòng ma trận, mọi ca và họ kiểm đã định nghĩa,
đúng mục liên kết và đủ hồ sơ. Các phép kiểm môi trường V-MẪU, V-X, V-DSP,
V-S2 và V-HĐ truy về tiêu chí 5.2 hoặc 6.2 và mục nguồn nêu ở phần tương ứng.

### Mã đã chuyển về nguồn chính

Giữ lịch sử mã dưới đây và dùng mã đích khi ghi kết quả mới. Gộp mã chỉ đổi
nơi truy vết. Các phép kiểm riêng theo cấp và hành vi vẫn giữ.

| Mã cũ | Mã đích | Bằng chứng chuyển theo |
|---|---|---|
| DR-00-16 | DR-08-17 | CMD/C kiểm từ chối ngay và giữ `cache_len` cùng mọi byte KV |
| DR-00-39 | DR-10-01 | CFG/B kiểm các cổng. CORE/C đối chiếu vết DDR và OOC/U kiểm cấu trúc |
| DR-01-02 | DR-05-01 | LINK/C, CORE/C kiểm DMA là nguồn phát ngoài duy nhất. DMA và LINK/V kiểm tự sinh chuỗi |
| DR-01-07 | DR-02-28 | CFG/B kiểm assertion chỉ ở mô phỏng. BAD/B và C giữ phạm vi kiểm ngoài miền tương ứng |
| DR-01-13 | DR-03-06 | PACK/G, EMB/B và HEAD/B giải mã hai bản của W dùng chung theo ID |
| DR-03-57 | DR-03-36 | CACHE/B kiểm đủ 15 bit, hai miền địa chỉ, byte K và V và tính duy nhất |

### Phạm vi đã rà

| Phần | Số DR | Phân biệt quy định và nội dung bổ trợ |
|---|---:|---|
| [0](#phần-0-ranh-giới-lõi-và-các-mục-chốt-trước) | 48 | Biên lõi, cổng và B0–B6. §0.1.2 là phần ngoài lõi, §0.1.3 triển khai ở §0.2.4. S1–S6 đặt điều kiện môi trường. Kiểm giả định của phía vỏ trong mô hình. Không quy lỗi vỏ cho lõi |
| [1](#phần-1-tổng-quan-kiến-trúc-lõi) | 10 | Đường dữ liệu §1.2.2 nối qua DR-05-01, DR-01-03/04 cho DDR, DR-02-32 và §9 cho biên nội bộ, DR-03-61 cho KV và §0.2.3 cho token. Loại hướng mở rộng §1.4.2 |
| [2](#phần-2-số-học) | 34 | Quy tắc phần cứng và miền số. [Hợp đồng v2.0](../design/numerical_contract.md) giữ công thức. Các ví dụ tính là dữ liệu đối chiếu |
| [3](#phần-3-dữ-liệu-và-bộ-nhớ) | 64 | Đóng gói, địa chỉ, cổng, bộ nhớ và số byte. Ước tính tài nguyên §3.6 dùng đối chiếu, tách khỏi số primitive bắt buộc |
| [4](#phần-4-matmul-engine-os-g) | 44 | PE, cấp cạnh, xả, lịch và số bước. Phần dẫn §4.5 cụ thể hóa ở các mục con và §9. Các phép suy ra thời gian dùng để so |
| [5](#phần-5-dma-và-nạp-trước) | 43 | Phân xử, giữ chỗ, nợ, nạp và ghi. Cận đủ §5.4.5 hỗ trợ phân tích GAP |
| [6](#phần-6-khối-hậu-xử-lý-và-phi-tuyến) | 101 | Từng đường tính, miền, nhịp và giao nhận. Đoạn dẫn RoPE, residual, embedding theo các mục con. §6.8 là yêu cầu lấy mẫu V-MẪU |
| [7](#phần-7-lịch-thực-thi) | 16 | Thứ tự, chồng lấp, dừng và gộp. Ví dụ lịch minh họa không ấn định mọi chu kỳ |
| [8](#phần-8-bộ-điều-phối) | 51 | Kiểm lệnh, bảng, trạng thái, phát việc, lỗi và khôi phục. Trách nhiệm firmware được lái ở GEN |
| [9](#phần-9-giao-diện-giữa-các-khối-bên-trong) | 78 | Kênh, trường, thời điểm, quyền và giới hạn tham số. Tên tín hiệu logic được ánh xạ tới RTL thực trong LINK |
| [10](#phần-10-quan-sát-gỡ-lỗi-và-hiệu-năng) | 33 | Giới hạn cổng quan sát, hành vi KV qua các lượt, bộ đếm, cổng đọc và quan hệ giữa các số đếm. |

### Phép kiểm và hồ sơ

Mã phép kiểm chỉ các họ assertion hoặc bộ đối chiếu chính. Đặt tên từng phép
bằng `họ/DR/kênh-hoặc-đại-lượng/tầng`. Lưu cả số lần điều kiện kích hoạt.
Áp dụng thêm A-HS, A-LAT, A-CAP, A-SEQ và A-KILL cho **mọi** kênh thích hợp,
A-NUM cho **mọi** cận §2 và §6 kể cả khi bảng ghi họ chính khác.

| Họ | Thuộc tính kiểm |
|---|---|
| A-PORT | Kiểm tĩnh kiểu, dấu, thứ tự bit, nguồn và đích, số bản sao, tham số và cấu trúc sau dựng |
| A-CLK | Chỉ cập nhật ở cạnh quy định, reset đồng bộ và CE đúng hàng, đối chiếu cây clock |
| A-HS | Khi chờ, valid và mọi trường giữ nguyên tới chuyển hoặc ngoại lệ được phép. Nguồn phát độc lập ready. Mỗi bắt tay lấy đúng một mục |
| A-LAT | Đưa cả khoảng trống vào hàng đợi theo cạnh đến hạn. So valid, nhãn và dữ liệu đúng cạnh, kể cả LAT=0, cấm chặn đường cố định |
| A-CAP | Tính độc lập số ô trống, đã giữ, đã ghi và đọc trước. Kiểm quyền trước cạnh, cập nhật cả giữ và trả đồng thời, không mượn chỗ trả cùng cạnh nếu bị cấm. Không đọc khi rỗng, ghi khi hết chỗ hoặc làm mất chỗ đã giữ |
| A-SEQ | Mô hình trạng thái và hàng đợi công việc độc lập. Đúng quyền, thứ tự, số lần, xung cuối, không dư nợ, có tiến độ tới kết thúc sau nhả |
| A-KILL | Kiểm ưu tiên reset, lỗi, giữ phần đã cam kết, xóa hiệu lực đúng cạnh và cấm tác dụng phụ trễ |
| A-ADDR | Giải ngược chỉ số, byte, mặt nạ, phạm vi và biên trang bằng số nguyên rộng |
| A-BUS | Đối chiếu từng kênh với hàng đợi địa chỉ, dữ liệu, phản hồi, loại luồng, last và số byte |
| A-RAM | So nội dung với bộ nhớ tham chiếu sau từng ghi, kiểm tranh cổng, đọc lại, cấu trúc primitive và chế độ ghi |
| A-KV | Theo dõi từng byte, layer, head, vị trí, độ dài công bố và hiệu lực qua lệnh |
| A-BIT | So mã tại điểm tạo và đích theo tọa độ với golden hoặc dữ liệu nguồn độc lập |
| A-NUM | Kiểm từng cận, trước và sau thu hẹp, bằng số nguyên rộng theo [ca đường tính](#ca-đường-tính) |
| A-TIME | Đếm cạnh độc lập, đối soát cửa sổ, khoảng cách, ngân sách và báo cáo trễ tương ứng |

Mọi dòng có nhật ký và kết luận ca con. **J** thêm vết sự kiện, số lần kiểm
và số dư hàng đợi. **D** thêm dãy địa chỉ, giao dịch hoặc bank và mặt nạ.
**I** là dấu vân tay và báo cáo giải gói hoặc lý do từ chối. **M** là bảng
đối chiếu theo điểm và số sai khác. **H** là kết quả dựng, kiểm cấu trúc và
báo cáo tổng hợp khi có OOC. **P** là bảng chu kỳ, byte và đối soát bộ đếm.
Giữ cả hồ sơ riêng của từng ca thành phần khi một dòng có nhiều phép kiểm.

### Phần 0. Ranh giới lõi và các mục chốt trước

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-00-01 | [0.1.1](../design/compute_core/00-ranh-gioi.md#011-trong-lõi) | CORE, GEN | A-SEQ | C | Một lệnh đi đúng 30 layer rồi chọn đúng một ID ở hàng cuối | M |
| DR-00-02 | [0.1.1](../design/compute_core/00-ranh-gioi.md#011-trong-lõi) | CORE | A-BUS | C | DDR chỉ có các loại đọc cho phép và ghi logits khi bật | D |
| DR-00-03 | [0.1.4](../design/compute_core/00-ranh-gioi.md#014-các-trường-hợp-ở-biên) | LOAD | A-ADDR | C | Đổi ảnh khi nạp lại thay đúng hệ số và LUT trong cùng RTL | D |
| DR-00-04 | [0.2](../design/compute_core/00-ranh-gioi.md#02-giao-diện-của-lõi) | CFG | A-PORT | B | Bốn giao diện đúng tên, hướng và độ rộng theo các bảng §0.2 | H |
| DR-00-05 | [0.2.1](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung) | CFG, RST | A-CLK | B | Một miền clk, mọi cập nhật ở cạnh lên | H |
| DR-00-06 | [0.2.1](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung) | FLOW | A-HS | B | Chỉ chuyển tại bắt tay ngoài reset | J |
| DR-00-07 | [0.2.1](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung) | FLOW | A-HS | B | Có dữ liệu phải phát độc lập ready và giữ trọn gói khi chờ | J |
| DR-00-08 | [0.2.1](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung) | CORE, FLOW | A-BIT | C | Mọi lịch chờ hữu hạn cho cùng mã với lượt thông suốt | M |
| DR-00-09 | [0.2.1](../design/compute_core/00-ranh-gioi.md#021-quy-tắc-chung) | FLOW, RST | A-SEQ | C | Thiếu phản hồi kéo dài vẫn bận đến khi trả hoặc reset | J |
| DR-00-10 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD, CORE | A-SEQ | C | T=1 chạy decode, T>1 chạy prefill kể cả nối đoạn, vị trí tuyệt đối đúng | J |
| DR-00-11 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD | A-ADDR | B | Chỉ kiểm vùng bật, căn từ và không tràn cả vùng | D |
| DR-00-12 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD | A-SEQ | B | T=0 bị từ chối | J |
| DR-00-13 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD | A-SEQ | B | Tổng rộng tới 512 được phép, lớn hơn bị từ chối | J |
| DR-00-14 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD | A-KV | B | Từ chối tiền tố vượt cache_len | J |
| DR-00-15 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD, LOAD | A-SEQ | B | Dùng lại cần bảng hợp lệ, nạp mới cần tiền tố rỗng | J |
| DR-00-17 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CORE | A-KV | C | Lệnh hợp lệ cắt về tiền tố và chỉ ghi trong đoạn mới | M |
| DR-00-18 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CORE, GEN | A-KV | C | Thành công công bố đúng độ dài mới khi giao token | M |
| DR-00-19 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | ERR | A-KV | C | Lỗi trong lượt giữ độ dài và toàn bộ mã tiền tố | M |
| DR-00-20 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | DESC, LOAD | A-SEQ | C | Nạp bảng hỏng không trở về bảng cũ | J |
| DR-00-21 | [0.2.2](../design/compute_core/00-ranh-gioi.md#022-cổng-lệnh) | CMD, FLOW | A-HS | C | Chỉ rỗi mới nhận lệnh, không nhận trước | J |
| DR-00-22 | [0.2.3](../design/compute_core/00-ranh-gioi.md#023-cổng-token) | CORE, FLOW | A-HS | C | Nhận đủ T ID theo thứ tự, không nhận thừa | J |
| DR-00-23 | [0.2.3](../design/compute_core/00-ranh-gioi.md#023-cổng-token) | ERR | A-SEQ | C | ID từ 49152 gây lỗi | J |
| DR-00-24 | [0.2.3](../design/compute_core/00-ranh-gioi.md#023-cổng-token) | ERR, FLOW | A-HS | C | Tính bắt tay cạnh phát hiện, dừng nhận từ cạnh sau. Bộ lái bỏ token đang giữ khi thấy st_err | J |
| DR-00-25 | [0.2.3](../design/compute_core/00-ranh-gioi.md#023-cổng-token) | CORE, GEN | A-BIT | C | Đúng một đầu ra bằng argmax hàng cuối | M |
| DR-00-26 | [0.2.3](../design/compute_core/00-ranh-gioi.md#023-cổng-token) | EMB, CORE | A-BUS | C | Không phát truy cập DDR hay địa chỉ bộ đệm của vỏ để nhận ID | D |
| DR-00-27 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | CFG, DMA | A-PORT | V | Đúng miền tham số, độ rộng len biểu diễn đủ một trang | H |
| DR-00-28 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | DMA | A-ADDR | V | Địa chỉ byte căn từ, đúng len+1 và thứ tự byte | D |
| DR-00-29 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | DMA | A-ADDR | V | Không yêu cầu nào vượt biên 4 KiB | D |
| DR-00-30 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | DMA, FLOW | A-CAP | V | Giữ đủ cả yêu cầu trước phát và luôn sẵn sàng nhận khi còn nợ | D |
| DR-00-31 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | DMA | A-CAP | V | Số đọc đang chờ không vượt hạn mức | D |
| DR-00-32 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | WRITE, FLOW | A-HS | V | Địa chỉ và dữ liệu ghi phát độc lập, dữ liệu đúng thứ tự | D |
| DR-00-33 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | WRITE, ERR | A-BUS | V | Luôn nhận phản hồi, chỉ kết sổ khi đủ phản hồi theo thứ tự | D |
| DR-00-34 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | WRITE | A-BUS | V | Ghi trọn từ, last riêng từng đoạn và đúng 49152 byte khi bật thành công | D |
| DR-00-35 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | ERR | A-BUS | V | Nhận diện 01, 10, 11 ở cả hai kênh | D |
| DR-00-36 | [0.2.4](../design/compute_core/00-ranh-gioi.md#024-cổng-bộ-nhớ) | ERR | A-KILL | V | Ngừng phát mới, nhận đủ phần đã cam kết trước báo lỗi | J |
| DR-00-37 | [0.2.5](../design/compute_core/00-ranh-gioi.md#025-cổng-trạng-thái) | CMD, ERR | A-SEQ | C | Đúng bộ ba busy, err, ready ở từng trạng thái và cạnh xóa | J |
| DR-00-38 | [0.2.5](../design/compute_core/00-ranh-gioi.md#025-cổng-trạng-thái) | CORE, FLOW | A-SEQ | C | Chỉ xuất sau argmax và DMA sạch, done một chu kỳ sau giao | J |
| DR-00-40 | [0.2.6](../design/compute_core/00-ranh-gioi.md#026-xung-nhịp-và-reset) | RST | A-KILL | C | Reset đồng bộ lõi và mô hình, hủy nợ hai phía. Lõi về rỗi, mất hiệu lực bảng và KV, số đếm về 0 | J |
| DR-00-41 | [0.2.6](../design/compute_core/00-ranh-gioi.md#026-xung-nhịp-và-reset) | RST, OOC | A-RAM | B/U | RAM không có đường xóa nội dung khi reset | H |
| DR-00-42 | [0.2.6](../design/compute_core/00-ranh-gioi.md#026-xung-nhịp-và-reset) | ARRAY, OOC | A-CLK | B/U | Hàng nghỉ dùng CE, không chặn clk | H |
| DR-00-43 | [0.4](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) | PERF, RELOAD | A-TIME | S | Decode chuẩn trong 7,9–10,2 ms ở 300 MHz hoặc báo lệch B0. Đo riêng prefill 512 | P |
| DR-00-44 | [0.4](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) | LOAD | A-BUS | C | Chỉ đọc lại bảng khi có yêu cầu | D |
| DR-00-45 | [0.4](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) | ATT, CORE | A-BIT | C | Tại token t chỉ dùng các key đến L_prev+t kể cả khi nối đoạn | M |
| DR-00-46 | [0.4](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) | ACT, CORE | A-RAM | C | Tới T=512, không chia nhỏ lượt hoặc đưa activation ra DDR | D |
| DR-00-47 | [0.4](../design/compute_core/00-ranh-gioi.md#04-quyết-định-ranh-giới-do-tinyllm-chốt) | WGT, CORE | A-BUS | C | Mỗi địa chỉ W Linear chỉ được đọc một lần trong lượt kể cả khi lặp tile | D |
| DR-00-48 | [0.5](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung) | CFG, OOC | A-PORT | B/U | SystemVerilog dựng được trên Verilator và tổng hợp bằng Vivado | H |
| DR-00-49 | [0.5](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung) | FLOW, PIPE | A-LAT | B | Luồng chờ dùng bắt tay, đường cố định và xung luôn có đích nhận | J |
| DR-00-50 | [0.5](../design/compute_core/00-ranh-gioi.md#05-quy-ước-rtl-chung) | DMA, LINK | A-PORT | V | Mọi phần tử chỉ số thấp nằm ở bit thấp | D |

### Phần 1. Tổng quan kiến trúc lõi

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-01-01 | [1.1](../design/compute_core/01-tong-quan.md#11-sơ-đồ-khối) | ARRAY, ATT | A-ADDR | B | Đúng cặp nguồn theo Linear, LM, QK và PV | D |
| DR-01-03 | [1.2.1](../design/compute_core/01-tong-quan.md#121-quy-tắc-chung) | DMA, LINK, LOAD | A-BUS | V/C | Dữ liệu qua bộ chuyển độ rộng tới đúng đích, desc_valid tới điều phối | D |
| DR-01-04 | [1.2.1](../design/compute_core/01-tong-quan.md#121-quy-tắc-chung) | LINK, WRITE | A-BUS | C | Mọi nhịp ghi xuất phát từ ngăn logits tương ứng trên chip | D |
| DR-01-05 | [1.2.1](../design/compute_core/01-tong-quan.md#121-quy-tắc-chung) | LINK, LAY | A-SEQ | L | Không bỏ qua hậu xử lý khi dùng kết quả | J |
| DR-01-06 | [1.2.3](../design/compute_core/01-tong-quan.md#123-đường-điều-khiển) | LINK, ERR | A-SEQ | B | Đúng chủ phát cấu hình, xác nhận và báo lỗi | J |
| DR-01-08 | [1.3.1](../design/compute_core/01-tong-quan.md#131-tham-số-lúc-tổng-hợp) | CFG | A-PORT | B | Đúng ràng buộc mảng, context, đệm W và chuyển độ rộng | H |
| DR-01-09 | [1.3.2](../design/compute_core/01-tong-quan.md#132-tham-số-model) | DESC | A-SEQ | B | Sai riêng từng tham số model đều bị từ chối | J |
| DR-01-10 | [1.3.2](../design/compute_core/01-tong-quan.md#132-tham-số-model) | CFG, LINK, CORE | A-ADDR | B/C | CFG/B kiểm cận lặp lấy từ bảng và stride. LINK và CORE/C kiểm vết nguồn, đích và thứ tự | D/H |
| DR-01-11 | [1.3.2](../design/compute_core/01-tong-quan.md#132-tham-số-model) | CMD, ARRAY | A-CAP | B | Cộng và chia lên không mất bit tại 512 | J |
| DR-01-12 | [1.4.1](../design/compute_core/01-tong-quan.md#141-ngoài-phạm-vi) | CORE | A-KV | C | Một chuỗi, một cache và một độ dài, đúng giới hạn model | M |

### Phần 2. Số học

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-02-01 | [2.1](../design/compute_core/02-so-hoc.md#21-phiên-bản-số-học) | PACK, CORE | A-BIT | G/C | Đúng bộ tham số v2.0 và mã từng biên có phát | M |
| DR-02-02 | [2.1](../design/compute_core/02-so-hoc.md#21-phiên-bản-số-học) | CFG, LOAD | A-PORT | B/C | CFG/B kiểm độ rộng tổng hợp. LOAD-DATA/C đổi mã hợp lệ qua DDR và quan sát đúng làn dùng | H |
| DR-02-03 | [2.2](../design/compute_core/02-so-hoc.md#22-biểu-diễn-số) | NUM, PACK | A-NUM | G/B | Mã bù hai hoặc không dấu đúng miền và giữ nguyên khi đổi ô chứa | M |
| DR-02-04 | [2.2](../design/compute_core/02-so-hoc.md#22-biểu-diễn-số) | LAY, HEAD, CORE | A-BIT | B/L/C | LAY/L kiểm A12 vào MAC và smoothing đúng nhóm. HEAD/B và CORE/C kiểm LM không smoothing | M |
| DR-02-05 | [2.3.1](../design/compute_core/02-so-hoc.md#231-làm-tròn-rne) | NUM | A-NUM | B | Chia làm tròn đúng cả hai dấu, hòa chọn chẵn | M |
| DR-02-06 | [2.3.1](../design/compute_core/02-so-hoc.md#231-làm-tròn-rne) | NUM | A-NUM | B | Dịch trái chính xác, dịch phải RNE kể cả s=0 và s≥W | M |
| DR-02-07 | [2.3.1](../design/compute_core/02-so-hoc.md#231-làm-tròn-rne) | NUM | A-NUM | B | Trị tuyệt đối của số âm nhỏ nhất và hai lần dư đều đủ bit | M |
| DR-02-08 | [2.3.1](../design/compute_core/02-so-hoc.md#231-làm-tròn-rne) | NUM | A-NUM | B | Tổng bù và kết quả dịch không mất bit nhớ | M |
| DR-02-09 | [2.3.2](../design/compute_core/02-so-hoc.md#232-bão-hòa) | NUM | A-NUM | B | Bão hòa đúng miền sau RNE, giữ đủ bit trước chặn | M |
| DR-02-10 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | NUM | A-NUM | B | Nhân nguyên chính xác trước dịch, không tự chặn | M |
| DR-02-11 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | CFG, OOC | A-PORT | B/U | Dùng toán tử nhân, ghi ánh xạ DSP | H |
| DR-02-12 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | PACK | A-NUM | G | Đúng lớp M và số dịch từng nơi dùng, bỏ cặp đồng nhất | I |
| DR-02-13 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | NUM | A-NUM | B | Tích và dịch trái đủ rộng cho cả hai lớp | M |
| DR-02-14 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | CFG, NUM | A-PORT | B | Khoảng dịch phủ các hệ số và bỏ cổng khi hai cận bằng nhau | H |
| DR-02-15 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | NUM, PACK | A-NUM | G/B | Giải đúng s có dấu từ S7 và độ lệch từng bản | M |
| DR-02-16 | [2.3.3](../design/compute_core/02-so-hoc.md#233-nhândịch) | NUM, NORM | A-NUM | B | Mở rộng dấu và 0 đúng, đường không dấu giữ bit nhớ | M |
| DR-02-17 | [2.3.4](../design/compute_core/02-so-hoc.md#234-hiện-thực-các-phép-tính-nền) | PIPE | A-LAT | B | Nhận liên tiếp, trả đúng LAT kể cả 0, đúng thứ tự và khoảng trống | J |
| DR-02-18 | [2.3.4](../design/compute_core/02-so-hoc.md#234-hiện-thực-các-phép-tính-nền) | PIPE, RST | A-KILL | B | Reset và kill xóa hiệu lực, chặn cả đường tổ hợp | J |
| DR-02-19 | [2.3.4](../design/compute_core/02-so-hoc.md#234-hiện-thực-các-phép-tính-nền) | PIPE, CFG, OOC | A-LAT | B/U | Cấu hình mặc định theo D07, LAT khớp số tầng thực và cận §9.6.2; timing OOC dùng phân tích | H |
| DR-02-20 | [2.4](../design/compute_core/02-so-hoc.md#24-cộng-dồn) | MAC | A-NUM | B | Từng tích và tổng con P48 chính xác theo từng dòng bảng | M |
| DR-02-21 | [2.4](../design/compute_core/02-so-hoc.md#24-cộng-dồn) | MAC | A-NUM | B | Xả S30 khôi phục đúng S32 | M |
| DR-02-22 | [2.4](../design/compute_core/02-so-hoc.md#24-cộng-dồn) | CFG, MAC | A-CAP | B | Cận cấu hình xả qua 2047, loại 2048 | H |
| DR-02-23 | [2.4](../design/compute_core/02-so-hoc.md#24-cộng-dồn) | MAC, ATT | A-NUM | B | E không dấu, từng tổng con PV đúng cận theo S | M |
| DR-02-24 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | NUM, LAY | A-NUM | L | Mọi lần thu hẹp bảo toàn giá trị ngoài bước bão hòa | M |
| DR-02-25 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | PACK | A-NUM | G | Loại M sai lớp, gamma 0, dịch trực tiếp hoặc dẫn xuất sai miền | I |
| DR-02-26 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | PACK | A-NUM | G | Tái tạo RoPE và kiểm đủ bảng mũ, cả điểm cắt | I |
| DR-02-27 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | PACK | A-NUM | G | R192 đúng toàn miền, SiLU khôi phục đủ mã mỗi layer | I |
| DR-02-28 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | CFG, BAD | A-PORT, A-SEQ | B/C | CFG/B kiểm assertion chỉ ở mô phỏng. BAD-LỊCH/C so lịch, địa chỉ, kết thúc và loại lỗi | H/J |
| DR-02-29 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | BAD | A-NUM | B | S sai miền được thay trước đếm bit và chia | M |
| DR-02-30 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | BAD | A-NUM | B | Thay μ bằng epsilon nếu bằng 0 | M |
| DR-02-31 | [2.5](../design/compute_core/02-so-hoc.md#25-cận-và-tràn-số) | BAD | A-NUM | B | Chặn trước khi lập chỉ số, trừ độ lệch hoặc dịch | M |
| DR-02-32 | [2.6.1](../design/compute_core/02-so-hoc.md#261-module-tạo-và-module-nhận) | LAY, CORE | A-BIT | L/C | LAY/L và CORE/C kiểm nguồn, đích và mẫu tại từng biên áp dụng, kể cả K cache, E và ID | M |
| DR-02-33 | [2.6.2](../design/compute_core/02-so-hoc.md#262-độ-rộng-ở-cổng-datapath) | CFG, LINK | A-PORT | B | Kiểm dấu và độ rộng từng cổng datapath | H |
| DR-02-34 | [2.6.3](../design/compute_core/02-so-hoc.md#263-bản-phép-tính-nền) | CFG, PIPE | A-PORT | B | Đủ bản sao, dải dịch và nhịp từng dòng | H |

### Phần 3. Dữ liệu và bộ nhớ

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-03-01 | [3.1.1](../design/compute_core/03-du-lieu-bo-nho.md#311-quy-tắc-chung) | PACK | A-ADDR | G | Mục căn và dài theo trang, đệm 0, little-endian | I |
| DR-03-02 | [3.1.1](../design/compute_core/03-du-lieu-bo-nho.md#311-quy-tắc-chung) | LOAD | A-ADDR | C | Đảo vị trí mục vẫn tìm đúng qua bảng | D |
| DR-03-03 | [3.1.2](../design/compute_core/03-du-lieu-bo-nho.md#312-bảng-mô-tả-model) | DESC, LOAD, CFG, OOC | A-ADDR | B/V/C/U | DESC/V và LOAD/C đọc đủ 1024 từ khi yêu cầu, gốc logits riêng. CFG/B và OOC/U kiểm chỉ giữ trường theo DR-08-13 | D/H |
| DR-03-04 | [3.1.3](../design/compute_core/03-du-lieu-bo-nho.md#313-trọng-số-decoder) | PACK, WGT | A-ADDR | G/B | Khôi phục đủ tile W từng ma trận, cột đầu vào giữ nguyên | I |
| DR-03-05 | [3.1.3](../design/compute_core/03-du-lieu-bo-nho.md#313-trọng-số-decoder) | PACK, ROPE | A-ADDR | G/B | Chỉ Q và K hoán vị hàng theo π | I |
| DR-03-06 | [3.1.4](../design/compute_core/03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding) | PACK, EMB, HEAD | A-BIT | G/B | PACK/G giải ngược 49152 hàng từng byte. EMB, HEAD/B kiểm mã theo ID ở hai đường đọc | I/M |
| DR-03-07 | [3.1.4](../design/compute_core/03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding) | PACK, EMB | A-ADDR | G/B | Bản ghi 640 byte đúng mã, hệ số và đệm | I |
| DR-03-08 | [3.1.4](../design/compute_core/03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding) | EMB, DMA | A-ADDR | V | Mỗi token đọc đúng một bản ghi, tách tại biên trang | D |
| DR-03-09 | [3.1.4](../design/compute_core/03-du-lieu-bo-nho.md#314-bộ-mã-w-dùng-chung-lm-head-và-embedding) | PACK, HEAD | A-ADDR | G/B | Đủ hệ số LM đúng hàng | I |
| DR-03-10 | [3.1.5](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số) | PACK | A-NUM | G | Khôi phục từng M và s có dấu đúng vị trí bit | I |
| DR-03-11 | [3.1.5](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số) | PACK, COEF | A-ADDR | G/B | Đúng offset toàn khối layer, kể cả π, bảng mũ, SiLU và khe đệm | I |
| DR-03-12 | [3.1.5](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số) | PACK, COEF | A-ADDR | G/B | Đúng bảng toàn cục, bit sửa, epsilon, phần trống và độ dài | I |
| DR-03-13 | [3.1.5](../design/compute_core/03-du-lieu-bo-nho.md#315-hệ-số) | PACK | A-PORT | G | Không tồn tại mục smoothing riêng | I |
| DR-03-14 | [3.1.6](../design/compute_core/03-du-lieu-bo-nho.md#316-vùng-ghi-logits) | WRITE, CORE | A-BIT | C | Byte v tại gốc lệnh đúng logit S8 của ID v, ngoài vùng không đổi | D |
| DR-03-15 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-ADDR | G | Từ chối sai căn, lệch hai bản W hoặc hệ số không vừa | I |
| DR-03-16 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-NUM | G | Loại RoPE sai độ rộng, sai một mã, sai dịch hoặc ô mũ đầu | I |
| DR-03-17 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-BIT | G | Sai một mã R192 hoặc SiLU sau giải gói phải bị loại | I |
| DR-03-18 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-NUM | G | Loại lớp, bit cao hoặc số dịch sai ở tích FFN và embedding | I |
| DR-03-19 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-NUM | G | Chỉ nhận căn nhánh g8 và miền dịch từng nhánh, gamma, tổng bình phương | I |
| DR-03-20 | [3.1.7](../design/compute_core/03-du-lieu-bo-nho.md#317-công-cụ-đóng-gói) | PACK | A-ADDR | G | Bản ghi tăng theo địa chỉ, không chồng hoặc vượt vùng | I |
| DR-03-21 | [3.2.1](../design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách) | RAM, OOC | A-RAM | B/U | BRAM đúng chế độ, parity, đệm cao, ECC và cách ghép FIFO | H |
| DR-03-22 | [3.2.1](../design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách) | RAM, OOC | A-RAM | B/U | URAM đúng BWE độc lập, giữ byte ngoài mặt nạ | H |
| DR-03-23 | [3.2.1](../design/compute_core/03-du-lieu-bo-nho.md#321-danh-sách) | RAM, LINK | A-PORT | B | Đúng chủ đọc ghi từng bộ nhớ | H |
| DR-03-24 | [3.2.2](../design/compute_core/03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước) | WGT, OOC | A-RAM | B/U | Ba làn đọc đồng thời với ghi không đụng địa chỉ, đủ 192 KiB | H |
| DR-03-25 | [3.2.2](../design/compute_core/03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước) | WGT | A-ADDR | B | Tách đúng nhóm và mẩu, đọc cùng vị trí lệch g cạnh | D |
| DR-03-26 | [3.2.2](../design/compute_core/03-du-lieu-bo-nho.md#322-bộ-đệm-nạp-trước) | WGT | A-CAP | B | Chung quay vòng, giữ tile đến hết lần đọc cuối, cho ghi trước | D |
| DR-03-27 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT | A-ADDR | B | Mỗi kiểu truy cập đúng bộ tọa độ, kể cả chỉ token cuối | D |
| DR-03-28 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT | A-ADDR | B | Đúng bank và địa chỉ cho từng vùng | D |
| DR-03-29 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT | A-RAM | B | Đúng ô, mở dấu và byte enable, bảo toàn ô kề | D |
| DR-03-30 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT | A-ADDR | B | A xoay đúng token mốc và mặt nạ, head QK đúng sau đổi thứ tự | D |
| DR-03-31 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT, FLOW | A-LAT | B | B đọc lại ưu tiên, đúng làn sau B_LAT, không xung đột bank | J |
| DR-03-32 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT | A-HS | B | B chỉ ghi đủ các làn hợp lệ khi bắt tay | D |
| DR-03-33 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT, LAY | A-RAM | L | Gốc cố định, residual tại chỗ, product chỉ dùng sau Q và context | D |
| DR-03-34 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | ACT, ATT | A-ADDR | B | Q lưu theo chiều vật lý đồng bộ K | D |
| DR-03-35 | [3.2.3](../design/compute_core/03-du-lieu-bo-nho.md#323-bộ-đệm-activation) | RAM, OOC | A-RAM | B/U | Activation dùng 90 URAM, mỗi bank sâu mười khối | H |
| DR-03-36 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE | A-RAM, A-ADDR | B | Quét địa chỉ 15 bit theo layer, head, vị trí và chiều. Kiểm bank, byte K/V và hai miền không alias | D |
| DR-03-37 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | RAM, OOC | A-RAM | B/U | KV dùng 192 URAM theo ba bank, đúng chiều rộng và chiều sâu | H |
| DR-03-38 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE, ATT | A-LAT | B | Đọc ba bank song song đúng nguồn và trễ | J |
| DR-03-39 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE | A-ADDR | B | Gom đúng cặp K đã quay và cột V theo hai chế độ | D |
| DR-03-40 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE | A-CAP | B | Chọn nửa 0 khi cùng rỗng, đầy mới xả, cũ nhất trước và không xen | J |
| DR-03-41 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE, FLOW | A-HS | B | Tách nhận nguyên mục hoặc chờ, cổng ghi vẫn tiến | J |
| DR-03-42 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE, ERR | A-KILL | B | Hủy cả hai nửa | J |
| DR-03-43 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE | A-KV | B | K ghi 64 hoặc 128 lần đúng byte theo chiều rồi khối, giữ tiền tố | D |
| DR-03-44 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE | A-KV | B | V ghi nguyên từ theo token, không ghi hàng tắt hoặc quá một từ mỗi bank | D |
| DR-03-45 | [3.2.4](../design/compute_core/03-du-lieu-bo-nho.md#324-kv-cache) | CACHE, LAY | A-SEQ | B/L/C | CACHE/B kiểm sáu nửa và ghi vật lý. LAY/L và CORE/C chỉ báo đủ sau lần ghi cuối | J |
| DR-03-46 | [3.2.5](../design/compute_core/03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số) | COEF | A-CAP | B | Nạp trước nửa kia, không đè nửa đang dùng, chuẩn bị layer 0 cuối lượt | J |
| DR-03-47 | [3.2.5](../design/compute_core/03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số) | COEF | A-ADDR | B | Ánh xạ chín bank, đọc song song đúng và không tranh gamma | D |
| DR-03-48 | [3.2.5](../design/compute_core/03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số) | COEF, HEAD | A-ADDR | B | Vòng LM ba ngăn đọc đúng ba hệ số mỗi cột | D |
| DR-03-49 | [3.2.5](../design/compute_core/03-du-lieu-bo-nho.md#325-bộ-đệm-hệ-số) | COEF, HEAD | A-CAP | B | W và F khởi tạo, chặn đọc sớm và ghi đè tới khi đọc xong | J |
| DR-03-50 | [3.3](../design/compute_core/03-du-lieu-bo-nho.md#33-sinh-địa-chỉ) | CFG | A-PORT | B | Sinh địa chỉ bằng ghép bit hoặc cộng dồn | H |
| DR-03-51 | [3.3.1](../design/compute_core/03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr) | DMA, WGT | A-ADDR | V | Đúng dãy yêu cầu và độ rộng chỉ số từng luồng đọc | D |
| DR-03-52 | [3.3.1](../design/compute_core/03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr) | WRITE | A-ADDR | V | Mỗi vòng 192 byte tăng dần, tách đúng biên | D |
| DR-03-53 | [3.3.1](../design/compute_core/03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr) | DMA, DESC | A-ADDR | V | Bảng lệch trang đọc hai phần đúng thứ tự | D |
| DR-03-54 | [3.3.1](../design/compute_core/03-du-lieu-bo-nho.md#331-đọc-và-ghi-ddr) | DMA, COEF | A-ADDR | V | Toàn cục ba trang, chỉ ghi từ hữu ích | D |
| DR-03-55 | [3.3.2](../design/compute_core/03-du-lieu-bo-nho.md#332-bộ-đệm-nạp-trước) | WGT | A-ADDR | B | Vòng tách và chung quay đúng cận, đọc lại từ đầu tile | D |
| DR-03-56 | [3.3.3](../design/compute_core/03-du-lieu-bo-nho.md#333-bộ-đệm-activation) | ACT | A-ADDR | B | Bộ đếm đủ rộng, nạp lại modulo tại mỗi biên 64 | D |
| DR-03-58 | [3.3.5](../design/compute_core/03-du-lieu-bo-nho.md#335-bộ-nhớ-của-attention) | ROPE, ATT | A-ADDR | B | Đúng độ rộng và địa chỉ điểm, Ω, τ, bit sửa và bảng mũ | D |
| DR-03-59 | [3.3.6](../design/compute_core/03-du-lieu-bo-nho.md#336-bộ-nhớ-của-ffn-embedding-và-argmax) | FFN, EMB, HEAD | A-ADDR | B | Đúng chỉ số SiLU, ngăn và byte embedding, logits | D |
| DR-03-60 | [3.4](../design/compute_core/03-du-lieu-bo-nho.md#34-chuyển-vị) | LINK, LAY | A-ADDR | L | Chỉ chuyển vị tại các chỗ trong bảng, giữ kênh O và cặp gate/up | D |
| DR-03-61 | [3.5](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển) | LINK, CORE | A-PORT | C | Kiểm độ rộng, chủ và số phần tử vận chuyển từng đường ở cả hai chế độ | J |
| DR-03-62 | [3.5](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển) | PERF | A-BUS | S | Tổng đọc chuẩn 136028800 byte, ghi tùy cờ | P |
| DR-03-63 | [3.5](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển) | RELOAD | A-BUS | S | Tách phần thiếu layer 0 và phần nạp lại theo byte thực | P |
| DR-03-64 | [3.6.1](../design/compute_core/03-du-lieu-bo-nho.md#361-bộ-nhớ) | OOC | A-RAM | U | Đối chiếu từng bộ nhớ với cấu trúc, báo chênh và so S4 | H |
| DR-03-65 | [3.6.2](../design/compute_core/03-du-lieu-bo-nho.md#362-dsp48e2) | OOC | A-PORT | U | Xác nhận 576 DSP mảng, báo tổng và chênh S4 | H |

### Phần 4. Matmul engine OS-G

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-04-01 | [4.1.1](../design/compute_core/04-matmul-os-g.md#411-giá-trị) | MAC, OOC | A-PORT | B/U | Mỗi PE giữ một kết quả tại chỗ, đủ mảng 9 × 64 | H |
| DR-04-02 | [4.1.2](../design/compute_core/04-matmul-os-g.md#412-cột-và-head) | ARRAY, ROPE | A-ADDR | B | Một head trọn tile, cặp đúng cột liền kề | D |
| DR-04-03 | [4.1.3](../design/compute_core/04-matmul-os-g.md#413-nhóm-hàng) | ATT | A-BIT | B | GQA ba nhóm, tổng PV không lẫn head | M |
| DR-04-04 | [4.1.4](../design/compute_core/04-matmul-os-g.md#414-hệ-quả) | ARRAY | A-LAT | B | Cấp được 192 byte mỗi bước tách | J |
| DR-04-05 | [4.2.1](../design/compute_core/04-matmul-os-g.md#421-hàng-cột-và-nhóm) | ARRAY | A-ADDR | B | Mỗi hàng nhận riêng activation, mỗi cột chia W đúng nhóm | D |
| DR-04-06 | [4.2.2](../design/compute_core/04-matmul-os-g.md#422-hai-chế-độ) | ARRAY | A-SEQ | B | Chế độ chung cho ba nhóm và giữ suốt phép | J |
| DR-04-07 | [4.2.2](../design/compute_core/04-matmul-os-g.md#422-hai-chế-độ) | ARRAY | A-ADDR | B | Vai trò hàng cột đúng cho đủ năm dòng ánh xạ | D |
| DR-04-08 | [4.2.3](../design/compute_core/04-matmul-os-g.md#423-tắt-hàng) | ARRAY, FLOW, RST | A-CLK | B | FLOW-CE/B phân biệt T=10 có hàng thừa vẫn bật và T=1 chỉ bật 0,3,6. Đối chiếu CE, mask và reset | J |
| DR-04-09 | [4.3.1](../design/compute_core/04-matmul-os-g.md#431-cấu-hình-dsp48e2) | MAC, OOC | A-PORT | B/U | Đúng thuộc tính và nối chân DSP cùng thanh ghi đệm ngoài | H |
| DR-04-10 | [4.3.1](../design/compute_core/04-matmul-os-g.md#431-cấu-hình-dsp48e2) | MAC | A-NUM | B | A và B đúng nguồn, dấu Q và mở 0 cho E | M |
| DR-04-11 | [4.3.2](../design/compute_core/04-matmul-os-g.md#432-điều-khiển-và-bắt-đầu-tile-mới) | MAC | A-SEQ | B | Chỉ năm mã hợp lệ, P giữ ở bước trống và nạp tích đầu | J |
| DR-04-12 | [4.3.2](../design/compute_core/04-matmul-os-g.md#432-điều-khiển-và-bắt-đầu-tile-mới) | MAC | A-SEQ | B | Thêm đúng một bước kết thúc chép P cũ và đưa P về 0 | J |
| DR-04-13 | [4.3.2](../design/compute_core/04-matmul-os-g.md#432-điều-khiển-và-bắt-đầu-tile-mới) | MAC | A-PORT | B | OPMODE đúng bit và cùng tích | J |
| DR-04-14 | [4.3.3](../design/compute_core/04-matmul-os-g.md#433-thanh-ghi-đệm) | MAC | A-LAT | B | Nạp đồng thời rồi dịch đủ 63 cạnh kể cả trống, không ghi đè | J |
| DR-04-15 | [4.3.3](../design/compute_core/04-matmul-os-g.md#433-thanh-ghi-đệm) | MAC, RST | A-KILL | B | Xóa hiệu lực, chặn nạp và dịch | J |
| DR-04-16 | [4.3.3](../design/compute_core/04-matmul-os-g.md#433-thanh-ghi-đệm) | MAC | A-NUM | B | Mọi P hữu ích có bit 47…30 lặp bit 29 trước cap | M |
| DR-04-17 | [4.4.1](../design/compute_core/04-matmul-os-g.md#441-đường-activation) | ARRAY | A-LAT | B | Cây phát đúng tầng, tải và ba bit đi kèm | J |
| DR-04-18 | [4.4.2](../design/compute_core/04-matmul-os-g.md#442-đường-trọng-số-và-bộ-chọn-nhóm) | ARRAY | A-LAT | B | Cả hai chế độ đưa W tới nhóm g trễ g | J |
| DR-04-19 | [4.4.3](../design/compute_core/04-matmul-os-g.md#443-thời-điểm) | ARRAY | A-LAT | B | AREG và BREG cùng k, điều khiển khớp M và P tại f+D+g | J |
| DR-04-20 | [4.4.3](../design/compute_core/04-matmul-os-g.md#443-thời-điểm) | CFG | A-PORT | B | Từ chối cây hoặc độ sâu xả ngoài miền | H |
| DR-04-21 | [4.4.4](../design/compute_core/04-matmul-os-g.md#444-cách-dừng) | ARRAY, FLOW | A-SEQ | B | Thiếu một nguồn hoặc thiếu điều kiện cap chèn 000, không lặp, phần đã phát vẫn tiến | J |
| DR-04-22 | [4.4.5](../design/compute_core/04-matmul-os-g.md#445-đổi-phép-và-đổi-chế-độ) | ARRAY | A-LAT | B | Cấu hình giữ nguyên cho phép nối sớm, đổi riêng hàng cũng chờ f+D+67 | J |
| DR-04-23 | [4.5.1](../design/compute_core/04-matmul-os-g.md#451-nguồn-theo-phép) | ARRAY, ACT | A-ADDR | B | Nguồn trái và thứ tự k đúng, tách đọc một lần, chờ E khi cạn | D |
| DR-04-24 | [4.6.1](../design/compute_core/04-matmul-os-g.md#461-nguồn-và-thứ-tự-đọc) | ARRAY, WGT | A-ADDR | B | Nguồn trên đúng từng byte và số lần đọc lại | D |
| DR-04-25 | [4.6.2](../design/compute_core/04-matmul-os-g.md#462-cột-key-không-hợp-lệ) | ATT | A-BIT | B | Cột sau L nhận K bằng 0 | M |
| DR-04-26 | [4.7.1](../design/compute_core/04-matmul-os-g.md#471-chuỗi-xả-theo-cột) | ARRAY | A-LAT | B | Lấy cột c sau nạp đúng 1+c cạnh | J |
| DR-04-27 | [4.7.2](../design/compute_core/04-matmul-os-g.md#472-nắn-lệch-và-fifo-xả) | ARRAY, FIFO | A-LAT | B | Nắn lệch 2−g, FIFO nhận cột cuối tại f+D+66 | J |
| DR-04-28 | [4.7.3](../design/compute_core/04-matmul-os-g.md#473-nội-dung-một-mục-xả) | FIFO, LINK | A-HS | B | Dữ liệu, mask, cột, last và nhãn cũ cùng mục, ổn định đến nhận | J |
| DR-04-29 | [4.7.4](../design/compute_core/04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile) | ARRAY | A-CAP | B | Hai lần dành cap cách ít nhất 64 kể cả khác phép | J |
| DR-04-30 | [4.7.4](../design/compute_core/04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile) | FIFO | A-CAP | B | Giữ trọn ngăn cho cap, xả không dừng, chỉ trả sau lấy cột 63 | J |
| DR-04-31 | [4.7.4](../design/compute_core/04-matmul-os-g.md#474-điều-kiện-bắt-đầu-tile) | ATT | A-LAT | B | PV ngắn vẫn cách bước đầu ít nhất 64 cạnh | J |
| DR-04-32 | [4.8.1](../design/compute_core/04-matmul-os-g.md#481-linear) | ARRAY | A-SEQ | B | Chung duyệt tile rồi khối token rồi k | J |
| DR-04-33 | [4.8.1](../design/compute_core/04-matmul-os-g.md#481-linear) | ARRAY | A-BIT | B | Khối lẻ đủ K, hàng thừa nhận 0, không ghi | M |
| DR-04-34 | [4.8.1](../design/compute_core/04-matmul-os-g.md#481-linear) | ARRAY | A-SEQ | B | Tách ba tile cùng phép, đúng số vòng và token gốc | J |
| DR-04-35 | [4.8.1](../design/compute_core/04-matmul-os-g.md#481-linear) | FFN, LAY | A-SEQ | L | Gate và up xen cùng chỉ số, kết thúc riêng từng mô tả | J |
| DR-04-36 | [4.8.2](../design/compute_core/04-matmul-os-g.md#482-qk) | ATT | A-SEQ | B | QK đủ khối đến đường chéo, bỏ trọn khối sau p, mỗi khối đủ 64 chiều | J |
| DR-04-37 | [4.8.3](../design/compute_core/04-matmul-os-g.md#483-pv) | ATT | A-BIT | B | PV đúng L tích mỗi hàng trước chuẩn hóa | M |
| DR-04-38 | [4.8.3](../design/compute_core/04-matmul-os-g.md#483-pv) | ATT | A-SEQ | B | QK rồi PV theo token tăng, chờ E sau max | J |
| DR-04-39 | [4.8.4](../design/compute_core/04-matmul-os-g.md#484-lm-head) | HEAD | A-SEQ | B | Đúng 256 vòng của token cuối, hàng 0, 3, 6 | J |
| DR-04-40 | [4.8.5](../design/compute_core/04-matmul-os-g.md#485-chọn-chế-độ-theo-số-token-của-phép) | ARRAY | A-SEQ | B | Chọn theo C tại 3 và 4, attention và LM luôn tách | J |
| DR-04-41 | [4.8.6](../design/compute_core/04-matmul-os-g.md#486-layer-cuối-khi-prefill) | LAY, CORE | A-SEQ | L/C | LAY/L và CORE-LAST/C kiểm đủ norm đầu, K/V của layer cuối và chỉ J ở phần còn lại | J |
| DR-04-42 | [4.8.6](../design/compute_core/04-matmul-os-g.md#486-layer-cuối-khi-prefill) | LAY, CORE | A-KV | L/C | LAY/L và CORE-LAST/C kiểm K,V,Q, giữ A12 cuối, xả tổng cũ và giữ residual cùng tổng hàng trước | M |
| DR-04-43 | [4.9](../design/compute_core/04-matmul-os-g.md#49-số-chu-kỳ-và-throughput) | ARRAY, HEAD | A-LAT | B | Đếm bước từng phép theo bảng, tách chờ, kết thúc và xả | J |
| DR-04-44 | [4.9](../design/compute_core/04-matmul-os-g.md#49-số-chu-kỳ-và-throughput) | GAP | A-TIME | S | Khoảng dừng nội bộ mỗi layer theo cận B, tách chờ W | P |

### Phần 5. DMA và nạp trước

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-05-01 | [5.1](../design/compute_core/05-dma.md#51-cấu-trúc) | DMA, LINK, CORE | A-SEQ, A-BUS | V/C | DMA và LINK/V kiểm chuỗi tự sinh. CORE/C và LINK qua cổng lõi kiểm DMA là nguồn phát ngoài duy nhất | D/J |
| DR-05-02 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA | A-SEQ | V | Chỉ luồng đủ điều kiện, đúng ưu tiên 1…5 | J |
| DR-05-03 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA | A-CAP | V | Chỉ chọn khi thanh ghi rỗng và còn hạn mức, cấm chọn khi hủy | J |
| DR-05-04 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA, EMB | A-CAP | V | Giữ đích và hạn mức đúng một lần, giữ cả bản ghi ngay khi nhận ID | J |
| DR-05-05 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA, ERR | A-HS | V | Phát từ chu kỳ sau, giữ qua đổi ưu tiên và hủy | J |
| DR-05-06 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA | A-BUS | V | Bắt tay thêm một mục, không chọn mới cùng cạnh | D |
| DR-05-07 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | FIFO, DMA | A-CAP | V | Cộng trừ đồng thời đủ bit, tái cấp cạnh sau, vòng sâu 1 và 3 đúng | J |
| DR-05-08 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA | A-CAP | V | len cực đại đếm đủ 256 nhịp | D |
| DR-05-09 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DMA, WRITE | A-BUS | V | Ghép và tách đúng 512 bit, last riêng từng yêu cầu | D |
| DR-05-10 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | DESC, DMA | A-CAP | V | Giữ từ chung hai đoạn một lần và ghép đủ byte | D |
| DR-05-11 | [5.2](../design/compute_core/05-dma.md#52-các-luồng) | WRITE | A-ADDR | V | Đoạn sau bắt đầu đúng tại byte kế tiếp của cùng vòng | D |
| DR-05-12 | [5.3](../design/compute_core/05-dma.md#53-dữ-liệu-trả-về) | DMA | A-BUS | V | Luôn sẵn sàng ngoài reset, lấy đầu cũ và bỏ đúng tại last | D |
| DR-05-13 | [5.3](../design/compute_core/05-dma.md#53-dữ-liệu-trả-về) | DMA | A-LAT | V | Ghi sau đủ từ một cạnh theo đích đã chốt, chỉ đếm ghi thật | D |
| DR-05-14 | [5.4.1](../design/compute_core/05-dma.md#541-thứ-tự-đọc) | WGT, CORE | A-SEQ | C | Đọc trước đúng thứ tự cả qua attention và đổi layer | D |
| DR-05-15 | [5.4.1](../design/compute_core/05-dma.md#541-thứ-tự-đọc) | WGT | A-LAT | B | w_take dùng địa chỉ trước cạnh ngay cả khi bước sau dừng | J |
| DR-05-16 | [5.4.2](../design/compute_core/05-dma.md#542-chế-độ-tách) | WGT | A-CAP | B | Giữ một khe khi chọn nhóm 0, nhóm 1 và 2 dùng tiếp | J |
| DR-05-17 | [5.4.2](../design/compute_core/05-dma.md#542-chế-độ-tách) | WGT | A-CAP | B | Cả ba có dữ liệu mới cùng giảm một lần, trả khe ở lần đọc cuối nhóm 2 | J |
| DR-05-18 | [5.4.3](../design/compute_core/05-dma.md#543-chế-độ-chung) | WGT | A-CAP | B | Chung giữ theo mẩu, chỉ trừ từ mới ở lần đầu | J |
| DR-05-19 | [5.4.3](../design/compute_core/05-dma.md#543-chế-độ-chung) | WGT | A-ADDR | B | repeat và last_use đúng, trả K đúng lần, cộng vòng 13 bit | D |
| DR-05-20 | [5.4.4](../design/compute_core/05-dma.md#544-đổi-chế-độ) | WGT, CORE | A-SEQ | B/C | WGT/B kiểm bộ đệm. CORE-LAST/C giữ W tách với T=2,3, đổi chung sang tách một lần sau trả hết với T=4 | J |
| DR-05-21 | [5.4.5](../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ) | GAP | A-TIME | S | Đếm từng cạnh đủ mọi điều kiện trừ khe, mục tiêu không chặn | P |
| DR-05-22 | [5.5](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0) | COEF | A-SEQ | B | Hai bộ nhớ cùng trạng thái, chỉ READY khi ghi SiLU 2047 | J |
| DR-05-23 | [5.5](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0) | COEF | A-CAP | B | Trả sau chốt đọc down cuối, cạnh sau mới dùng lại | J |
| DR-05-24 | [5.5](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0) | COEF, LAY | A-SEQ | L | Đủ 11 trang theo layer và nửa, chỉ đọc READY đúng layer | J |
| DR-05-25 | [5.5](../design/compute_core/05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0) | LOAD, ERR | A-SEQ | C | Giữ layer 0 đúng điều kiện, từ chối lệnh không đổi hai nửa | J |
| DR-05-26 | [5.6.1](../design/compute_core/05-dma.md#561-cấu-trúc-và-giữ-chỗ) | DMA, FIFO | A-CAP | V | Đủ chỗ trước chọn, trả khi chuyển sang thanh ghi xả | J |
| DR-05-27 | [5.6.1](../design/compute_core/05-dma.md#561-cấu-trúc-và-giữ-chỗ) | DMA | A-LAT | V | Nhãn đi hết tới từ con 15. Khi nhận mục mới trùng xả cũ hoặc nhận ở cạnh sau, thứ tự vẫn đúng | D |
| DR-05-28 | [5.6.2](../design/compute_core/05-dma.md#562-bộ-xả) | DMA, COEF | A-ADDR | V | Xả liên tục đúng chỉ số từng đích, toàn cục chỉ ghi 2084 từ | D |
| DR-05-29 | [5.6.3](../design/compute_core/05-dma.md#563-hệ-số-lm-head) | COEF, HEAD | A-CAP | B | 48 yêu cầu theo F, W tăng ở từ hẹp cuối | J |
| DR-05-30 | [5.7](../design/compute_core/05-dma.md#57-bảng-mô-tả-và-khối-hệ-số-toàn-cục) | DESC, LOAD | A-SEQ | C | Chờ bảng hợp lệ rồi hết toàn cục kể cả đệm trước các luồng khác | J |
| DR-05-31 | [5.8](../design/compute_core/05-dma.md#58-ghi-logits) | WRITE | A-BUS | V | Chỉ ghi ngăn đầy khi bật, độc lập đọc | D |
| DR-05-32 | [5.8](../design/compute_core/05-dma.md#58-ghi-logits) | WRITE | A-CAP | V | Chọn khi đủ hạn mức và cả hai kênh trước xong, lưu địa chỉ đến phản hồi | J |
| DR-05-33 | [5.8](../design/compute_core/05-dma.md#58-ghi-logits) | WRITE | A-HS | V | Phát từ cạnh sau, con trỏ chỉ theo bắt tay dữ liệu | J |
| DR-05-34 | [5.8](../design/compute_core/05-dma.md#58-ghi-logits) | WRITE | A-CAP | V | Trả ngăn ở byte 192 dù địa chỉ hoặc phản hồi còn chờ | J |
| DR-05-35 | [5.9](../design/compute_core/05-dma.md#59-lỗi-phản-hồi) | ERR | A-BUS | V | Báo ngay mã và gốc từ đầu FIFO, vẫn đếm nhịp lỗi | D |
| DR-05-36 | [5.9](../design/compute_core/05-dma.md#59-lỗi-phản-hồi) | ERR | A-KILL | V | Không chọn mới tại lỗi, giữ mọi yêu cầu đã chọn | J |
| DR-05-37 | [5.9](../design/compute_core/05-dma.md#59-lỗi-phản-hồi) | ERR | A-KILL | V | Nhận và bỏ tới last, hủy cả ghi đích trên đường | J |
| DR-05-38 | [5.9](../design/compute_core/05-dma.md#59-lỗi-phản-hồi) | ERR, WRITE | A-KILL | V/C | Kiểm trạng thái hai kênh tại cạnh lỗi, hoàn tất đoạn đã chọn và khóa ngăn tới nhịp cuối | D |
| DR-05-39 | [5.9](../design/compute_core/05-dma.md#59-lỗi-phản-hồi) | ERR, WRITE | A-KILL | V/C | Chỉ xong khi sạch nợ, không chờ log_free của vòng dở, cả hai ngăn sạch khi ERROR | J |
| DR-05-40 | [5.10](../design/compute_core/05-dma.md#510-reset-bắt-đầu-và-kết-thúc-lượt) | RST, DMA | A-KILL | V | Mọi đệm và đếm DMA rỗng sau reset | J |
| DR-05-41 | [5.10](../design/compute_core/05-dma.md#510-reset-bắt-đầu-và-kết-thúc-lượt) | LOAD | A-SEQ | C | Khởi tạo bộ sinh, chỉ mở luồng 2…5 từ EMB khi model hợp lệ | J |
| DR-05-42 | [5.10](../design/compute_core/05-dma.md#510-reset-bắt-đầu-và-kết-thúc-lượt) | CORE, WRITE | A-SEQ | C | CORE-HEAD/C đủ W, nạp sẵn layer 0, xả hết và hết nợ. Kiểm cả bật và tắt ghi | J |
| DR-05-43 | [5.11](../design/compute_core/05-dma.md#511-thời-gian-nạp) | LINK, COEF, EMB | A-LAT | B | Chỉ dùng dữ liệu khi đủ từ cuối, phát khi nguồn sẵn. Thời gian ước tính dùng đối chiếu | J |

### Phần 6. Khối hậu xử lý và phi tuyến

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-06-01 | [6.1](../design/compute_core/06-hau-xu-ly.md#61-cấu-trúc) | POST | A-PORT | B | Đường chung chín làn đúng thứ tự tầng, tối đa một mục mỗi cạnh | H |
| DR-06-02 | [6.1](../design/compute_core/06-hau-xu-ly.md#61-cấu-trúc) | POST | A-LAT | B | D_PP cố định theo đường kể cả mục không có đầu ra | J |
| DR-06-03 | [6.2.1](../design/compute_core/06-hau-xu-ly.md#621-phép-tính) | POST | A-NUM | B | Đúng hệ số, số lần RNE, bão hòa và mở dấu S16 theo phép | M |
| DR-06-04 | [6.2.2](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng) | POST | A-NUM | B | Từng bước từ S30 qua tích và tổng bù đúng cận bảng | M |
| DR-06-05 | [6.2.2](../design/compute_core/06-hau-xu-ly.md#622-độ-rộng) | PACK | A-NUM | G | Loại M hoặc s xả ngoài miền phần cứng | I |
| DR-06-06 | [6.2.3](../design/compute_core/06-hau-xu-ly.md#623-số-bản) | POST | A-LAT | B | Chín làn nhận liên tiếp kể cả QK | J |
| DR-06-07 | [6.2.4](../design/compute_core/06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv) | ATT | A-NUM | B | Chuẩn hóa từng head trước đổi context, hai lần RNE và không chặn U | M |
| DR-06-08 | [6.2.4](../design/compute_core/06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv) | ATT | A-NUM | B | Đúng cận A, R, k, AR, U, UM, mở S20 về S21 | M |
| DR-06-09 | [6.2.4](../design/compute_core/06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv) | POST | A-NUM | B | Hai bộ nhân ghép đúng tích cao có dấu và thấp không dấu hoặc nối tiếp PV | M |
| DR-06-10 | [6.2.4](../design/compute_core/06-hau-xu-ly.md#624-chuẩn-hóa-hàng-của-pv) | POST | A-LAT | B | PP_LANE_LAT như nhau cho mọi phép | J |
| DR-06-11 | [6.3.1](../design/compute_core/06-hau-xu-ly.md#631-hệ-số-của-từng-làn) | COEF, POST | A-ADDR | B | Đúng bank và số từ từng làn, kể cả sáu bank up và chín bank PV | D |
| DR-06-12 | [6.3.1](../design/compute_core/06-hau-xu-ly.md#631-hệ-số-của-từng-làn) | BAD, POST | A-NUM | B | Giải M và chặn s trước trừ 18 | M |
| DR-06-13 | [6.3.2](../design/compute_core/06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ) | COEF | A-BIT | B | Khôi phục đúng 25 hệ số thanh ghi và 288 từ mũ của cùng layer | M |
| DR-06-14 | [6.3.2](../design/compute_core/06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ) | COEF | A-SEQ | B | Nhận copy đúng ba điều kiện dù FIFO có mục mới, xóa nhãn và ghép cặp cũ | J |
| DR-06-15 | [6.3.2](../design/compute_core/06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ) | COEF | A-LAT | B | 313 lần đọc liên tiếp đúng thứ tự, chỉ mở từ sau ghi cuối | J |
| DR-06-16 | [6.3.2](../design/compute_core/06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ) | COEF, ERR | A-KILL | B | Hủy, nạp lại hoặc start làm mất hiệu lực layer cũ | J |
| DR-06-17 | [6.3.3](../design/compute_core/06-hau-xu-ly.md#633-hệ-số-chưa-sẵn-sàng) | POST, COEF | A-SEQ | B | Đợi đúng nửa và nhãn decoder, LM chỉ cần đủ vòng, PV đúng cặp | J |
| DR-06-18 | [6.4](../design/compute_core/06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ) | FIFO, POST | A-CAP | B | Đếm cả chỗ giữ và mục ra, không lấy khi thiếu một điều kiện | J |
| DR-06-19 | [6.4](../design/compute_core/06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ) | POST | A-LAT | B | Đường ngắn hơn đợi hết mục đang xử lý, không vượt trước | J |
| DR-06-20 | [6.4](../design/compute_core/06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ) | POST | A-CAP | B | Dự báo lượt nhận tại sat gồm cả mục trên đường | J |
| DR-06-21 | [6.5](../design/compute_core/06-hau-xu-ly.md#65-ghi-đích) | POST, LINK | A-ADDR | B | Ghi đúng đích, tọa độ và độ rộng từng phép, QK và LM không tạo mục ra | D |
| DR-06-22 | [6.5](../design/compute_core/06-hau-xu-ly.md#65-ghi-đích) | POST | A-HS | B | Mỗi chiều ghi một lần đủ làn, giữ nguyên khi chờ | J |
| DR-06-23 | [6.5](../design/compute_core/06-hau-xu-ly.md#65-ghi-đích) | POST, ERR | A-KILL | B | Hai bắt tay Q và K theo thứ tự, chỉ bỏ mục sau lần hai hoặc hủy | J |
| DR-06-24 | [6.6](../design/compute_core/06-hau-xu-ly.md#66-khớp-tốc-độ) | POST | A-LAT | B | Đủ nhịp từng đường khi nguồn và đích sẵn | J |
| DR-06-25 | [6.7](../design/compute_core/06-hau-xu-ly.md#67-chỗ-dành-cho-khối-theo-phép) | POST | A-LAT | B | Nhận đúng lịch, trễ cố định tối đa 64, không nhân đôi mục | J |
| DR-06-26 | [6.9.1](../design/compute_core/06-hau-xu-ly.md#691-ghép-cặp-bằng-hoán-vị) | ROPE | A-ADDR | B | Ghép split-half đúng cột, Q và K giữ thứ tự vật lý | D |
| DR-06-27 | [6.9.2](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) | ROPE | A-BIT | B | Sinh đúng toàn bộ C và S từ ba bảng | M |
| DR-06-28 | [6.9.2](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) | ROPE | A-NUM | B | Pha, gương, nội suy có dấu và sửa bit đúng từng bước | M |
| DR-06-29 | [6.9.2](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) | PACK | A-NUM | G | Sinh đúng Ω, τ và bit sửa, kiểm g với từng mã đích | I |
| DR-06-30 | [6.9.2](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) | ROPE | A-NUM | B | Đủ độ rộng và cận mọi trung gian tạo C và S | M |
| DR-06-31 | [6.9.2](../design/compute_core/06-hau-xu-ly.md#692-tạo-c-và-s) | RAM, ROPE | A-RAM | B | Đúng cổng và cách nạp, giữ ba bảng tới lần nạp kế | H |
| DR-06-32 | [6.9.3](../design/compute_core/06-hau-xu-ly.md#693-quay-và-chia) | ROPE | A-NUM | B | Ba tích cho đúng hai tử, mọi tổng và tích trong cận | M |
| DR-06-33 | [6.9.3](../design/compute_core/06-hau-xu-ly.md#693-quay-và-chia) | ROPE | A-NUM | B | Chia hai dấu đúng cả khi z vượt mẫu | M |
| DR-06-34 | [6.9.4](../design/compute_core/06-hau-xu-ly.md#694-đổi-thang-về-s8) | ROPE | A-NUM | B | Đổi theo head đúng một lần sau quay, giữ cận tích và trước bão hòa | M |
| DR-06-35 | [6.9.4](../design/compute_core/06-hau-xu-ly.md#694-đổi-thang-về-s8) | ROPE | A-ADDR | B | Đúng head, token, vị trí tuyệt đối và modulo cho làn tắt | D |
| DR-06-36 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-SEQ | B | Chẵn chờ lẻ cùng nhãn và mask, chỉ xuất khi đủ cặp | J |
| DR-06-37 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-LAT | B | Khoảng lẻ tới lẻ chẵn và ít nhất 18 qua cả biên phép | J |
| DR-06-38 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE, RST | A-KILL | B | Xóa lịch khi reset, kill hoặc copy mới, giữ khi đổi Q và K | J |
| DR-06-39 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-LAT | B | Mỗi làn hai chu kỳ kể cả bị che, mọi tích và bit sửa cùng làn | J |
| DR-06-40 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-CAP | B | P0_DELAY lẻ dương đủ chờ C, không trùng N1, đúng lượt N2…N4 và τ | J |
| DR-06-41 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-NUM | B | Mở rộng τ trước dịch, cộng tích có dấu trên S36, không mất bit | M |
| DR-06-42 | [6.9.5](../design/compute_core/06-hau-xu-ly.md#695-nhận-mục-lịch-phát-và-mục-ra) | ROPE | A-LAT | B | Ra cùng cạnh ROPE_LAT từ cột lẻ, đúng byte và nhãn kể cả làn 8 tắt | J |
| DR-06-43 | [6.10](../design/compute_core/06-hau-xu-ly.md#610-softmax) | ATT | A-BIT | B | E trực tiếp vào PV, chuẩn hóa sau tích, không lưu xác suất | M |
| DR-06-44 | [6.10.1](../design/compute_core/06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm) | ATT | A-KV | B | Chỉ key hợp lệ tham gia, loại cả điểm 0 bị che | M |
| DR-06-45 | [6.10.1](../design/compute_core/06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm) | ATT | A-NUM | B | Khởi tạo max từ key 0, cập nhật đúng từng head | M |
| DR-06-46 | [6.10.1](../design/compute_core/06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm) | ATT | A-ADDR | B | Mỗi điểm hợp lệ ghi đúng byte, không đọc vùng ngoài L | D |
| DR-06-47 | [6.10.1](../design/compute_core/06-hau-xu-ly.md#6101-khối-qk-mặt-nạ-max-và-bộ-đệm-điểm) | ATT | A-HS | B | Giữ hàng sẵn sàng sau cột 63 cuối tới khi E nhận | J |
| DR-06-48 | [6.10.2](../design/compute_core/06-hau-xu-ly.md#6102-khối-tạo-e) | ATT | A-SEQ | B | Chỉ mở hàng khi thanh ghi tổng trống, xét key tăng dần | J |
| DR-06-49 | [6.10.2](../design/compute_core/06-hau-xu-ly.md#6102-khối-tạo-e) | ATT | A-NUM | B | Bảng định hướng có T[127]=1, kiểm hiệu đủ bit, chọn byte và cắt từ 128 | M |
| DR-06-50 | [6.10.2](../design/compute_core/06-hau-xu-ly.md#6102-khối-tạo-e) | ATT | A-NUM | B | Tổng U17 trong cận gồm cả E cuối, đúng chín head | M |
| DR-06-51 | [6.10.2](../design/compute_core/06-hau-xu-ly.md#6102-khối-tạo-e) | ATT, FIFO | A-CAP | B | Giữ chỗ từ lúc đọc, cấp đủ L phần tử có thứ tự và đúng nhịp | J |
| DR-06-52 | [6.10.2](../design/compute_core/06-hau-xu-ly.md#6102-khối-tạo-e) | COEF, ATT, LOAD | A-ADDR | B/C | COEF và ATT/B kiểm nạp và chọn byte của từng head. LOAD-DATA/C đưa giá trị đã đổi qua RAM tới làn | D/M |
| DR-06-53 | [6.10.3](../design/compute_core/06-hau-xu-ly.md#6103-bộ-chia-và-thanh-ghi-chuẩn-hóa) | DIV | A-NUM | B | Quét toàn miền S, đúng 17 bước, dư và thương, RNE và cận bảng | M |
| DR-06-54 | [6.10.3](../design/compute_core/06-hau-xu-ly.md#6103-bộ-chia-và-thanh-ghi-chuẩn-hóa) | DIV | A-LAT | B | Nhận liên tiếp và trả sau DIV_LAT | J |
| DR-06-55 | [6.10.3](../design/compute_core/06-hau-xu-ly.md#6103-bộ-chia-và-thanh-ghi-chuẩn-hóa) | DIV, ATT | A-SEQ | B | Phát chín tổng, chỉ hợp lệ sau cặp cuối, giữ đúng token tới lấy PV cột 63 | J |
| DR-06-56 | [6.10.4](../design/compute_core/06-hau-xu-ly.md#6104-thứ-tự-theo-token) | ATT | A-CAP | B | Không chồng quyền giữ từng tài nguyên qua hai token | J |
| DR-06-57 | [6.10.4](../design/compute_core/06-hau-xu-ly.md#6104-thứ-tự-theo-token) | ATT, RST | A-KILL | B | Xóa trạng thái hàng, tổng, chuẩn hóa và FIFO E | J |
| DR-06-58 | [6.11.1](../design/compute_core/06-hau-xu-ly.md#6111-phép-tính) | RES | A-NUM | B | Căn riêng g8, tổng chính xác, đúng cận từng bước và bão hòa cuối | M |
| DR-06-59 | [6.11.1](../design/compute_core/06-hau-xu-ly.md#6111-phép-tính) | RES | A-BIT | B | Nhánh trái đúng nguồn theo layer và phép, nhánh phải sau sat | M |
| DR-06-60 | [6.11.2](../design/compute_core/06-hau-xu-ly.md#6112-phần-tử-đọc-và-ghi) | RES, FFN | A-ADDR | B | Đúng token và kênh, làn tắt không đọc ghi hay góp tổng | D |
| DR-06-61 | [6.11.2](../design/compute_core/06-hau-xu-ly.md#6112-phần-tử-đọc-và-ghi) | RES | A-LAT | B | Cách nhận ít nhất sáu, đọc cổng B đúng B_LAT | J |
| DR-06-62 | [6.11.2](../design/compute_core/06-hau-xu-ly.md#6112-phần-tử-đọc-và-ghi) | RES | A-BIT | B | Ghi đè đúng phần tử đã đọc với hệ số của phép đang chạy | M |
| DR-06-63 | [6.11.2](../design/compute_core/06-hau-xu-ly.md#6112-phần-tử-đọc-và-ghi) | RES | A-LAT | B | Từ nhận đến ra đúng RES_LAT | J |
| DR-06-64 | [6.11.3](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương) | RES | A-ADDR | B | Cộng đúng bank, gộp ba làn khi tách | D |
| DR-06-65 | [6.11.3](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương) | RES | A-LAT | B | square theo SQUARE_LAT từ sat độc lập ghi đích, đúng replace và last | J |
| DR-06-66 | [6.11.3](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương) | RES | A-LAT | B | Ghi sau SUM_LAT với chuyển tiếp mới nhất, chỉ done ở lần ghi cuối | J |
| DR-06-67 | [6.11.3](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương) | EMB, RES | A-SEQ | B | Embedding thay trọn ô, đúng chủ nhận sum_done | J |
| DR-06-68 | [6.11.3](../design/compute_core/06-hau-xu-ly.md#6113-bảng-tổng-bình-phương) | RES | A-NUM | B | Kiểm bình phương, đóng góp ba làn U32 và tổng U40 | M |
| DR-06-69 | [6.12](../design/compute_core/06-hau-xu-ly.md#612-rmsnorm) | NORM | A-ADDR | B | Đúng nguồn, hệ số và tập token của cả ba loại | D |
| DR-06-70 | [6.12](../design/compute_core/06-hau-xu-ly.md#612-rmsnorm) | NORM | A-SEQ | B | Đủ ghi và tổng, đủ hệ số, độc quyền đọc, xong tại ghi cuối bước hai | J |
| DR-06-71 | [6.12.1](../design/compute_core/06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa) | NORM | A-NUM | B | Đổi tổng, cộng epsilon và lấy sàn số mũ đúng cả khi âm | M |
| DR-06-72 | [6.12.1](../design/compute_core/06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa) | NORM | A-NUM | B | Chặn w trước thu hẹp, tính số dịch có dấu đủ rộng | M |
| DR-06-73 | [6.12.1](../design/compute_core/06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa) | NORM | A-NUM | B | R192 làm tròn cả tử một lần, cận mọi biến từ Q tới u đúng bảng | M |
| DR-06-74 | [6.12.1](../design/compute_core/06-hau-xu-ly.md#6121-bước-1-hệ-số-chuẩn-hóa) | NORM | A-LAT | B | Một hệ số đầu lượt, một token mỗi cạnh, ghi đúng bank u và e | J |
| DR-06-75 | [6.12.2](../design/compute_core/06-hau-xu-ly.md#6122-bước-2-nhân-gamma) | NORM | A-SEQ | B | Chỉ sau bước một, phát đủ 576 kênh mỗi khối, mask đúng token cuối | J |
| DR-06-76 | [6.12.2](../design/compute_core/06-hau-xu-ly.md#6122-bước-2-nhân-gamma) | NORM | A-NUM | B | Gamma cùng kênh khớp u và e, hai tích đủ cận, RNE một lần trước sat | M |
| DR-06-77 | [6.12.2](../design/compute_core/06-hau-xu-ly.md#6122-bước-2-nhân-gamma) | NORM | A-ADDR | B | Chỉ ghi làn bật cùng tọa độ, mở dấu A12 | D |
| DR-06-78 | [6.12.3](../design/compute_core/06-hau-xu-ly.md#6123-bảng-và-thanh-ghi) | NORM, RAM | A-RAM | B | Đúng bank chẵn lẻ, đọc hai nút liền và giữ cấu hình cuối | H |
| DR-06-79 | [6.13](../design/compute_core/06-hau-xu-ly.md#613-ffn) | FFN | A-SEQ | B | Gate ghi SiLU, up đọc rồi ghi đè cùng ô, làn tắt không tra | J |
| DR-06-80 | [6.13.1](../design/compute_core/06-hau-xu-ly.md#6131-phép-tính) | FFN | A-NUM | B | Đúng chỉ số và mã SiLU theo layer | M |
| DR-06-81 | [6.13.1](../design/compute_core/06-hau-xu-ly.md#6131-phép-tính) | FFN | A-NUM | B | Đúng hệ số từng kênh, cận P và PM, mở S39 thành S40, RNE và sat | M |
| DR-06-82 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN | A-CAP | B | Khoảng nhận ít nhất sáu, up đầu đợi cả hai đếm về 0 | J |
| DR-06-83 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN | A-LAT | B | Năm lượt hai làn không dồn, không ghi đè mục dở | J |
| DR-06-84 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN | A-LAT | B | Gate dùng đúng nửa và SILU_LAT | J |
| DR-06-85 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN | A-LAT | B | Up ghép đúng mã và hệ số theo B_LAT và MUL_LAT | J |
| DR-06-86 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN | A-LAT | B | Gom đủ chín mã mở dấu, nhãn và mask cùng mục ở FFN_LAT | J |
| DR-06-87 | [6.13.2](../design/compute_core/06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) | FFN, LAY | A-SEQ | L | Down đợi ghi up cuối | J |
| DR-06-88 | [6.13.3](../design/compute_core/06-hau-xu-ly.md#6133-bảng-silu) | FFN, OOC | A-RAM | B/U | Ghép đúng 9+3 bit TDP, hai mã mỗi cạnh cho nửa hợp lệ | H |
| DR-06-89 | [6.13.3](../design/compute_core/06-hau-xu-ly.md#6133-bảng-silu) | FFN, ERR | A-KILL | B | Nửa đang nạp chỉ ghi đúng layer, mất hiệu lực khi reset hoặc hủy | J |
| DR-06-90 | [6.14.1](../design/compute_core/06-hau-xu-ly.md#6141-phép-tính) | EMB | A-NUM | B | Hệ số theo ID, đúng mã S8 và cận mọi bước tới tổng U24 | M |
| DR-06-91 | [6.14.2](../design/compute_core/06-hau-xu-ly.md#6142-bộ-đệm-bản-ghi) | EMB | A-CAP | B | Hai ngăn luân phiên, đủ mười từ mới phát, trả sau byte 575 | J |
| DR-06-92 | [6.14.3](../design/compute_core/06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương) | EMB | A-LAT | B | Phát liền kề qua token khi đủ điều kiện, hệ số đi cùng byte | J |
| DR-06-93 | [6.14.3](../design/compute_core/06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương) | EMB, FIFO | A-CAP | B | Giữ đủ FIFO cho cả pipeline, ghi S16 đúng vị trí | J |
| DR-06-94 | [6.14.3](../design/compute_core/06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương) | EMB | A-NUM | B | Chỉ cộng khi emb_x_valid, gửi tổng mới gồm kênh cuối | M |
| DR-06-95 | [6.14.3](../design/compute_core/06-hau-xu-ly.md#6143-ghi-và-tổng-bình-phương) | EMB | A-SEQ | B | Chờ cả hai lần ghi, không tranh với norm hoặc đường xả | J |
| DR-06-96 | [6.15](../design/compute_core/06-hau-xu-ly.md#615-argmax-và-logits) | HEAD | A-ADDR | B | Ba ID mỗi cột đúng làn và thang | D |
| DR-06-97 | [6.15.1](../design/compute_core/06-hau-xu-ly.md#6151-chọn-token) | HEAD | A-BIT | B | Khởi tạo từ ứng viên đầu, chọn lớn nhất có dấu và ID nhỏ nhất khi hòa | M |
| DR-06-98 | [6.15.1](../design/compute_core/06-hau-xu-ly.md#6151-chọn-token) | HEAD, FLOW | A-HS | B | Tính cả mục cuối, giữ ID đến giao hoặc hủy, không tạo mục ra | J |
| DR-06-99 | [6.15.2](../design/compute_core/06-hau-xu-ly.md#6152-ghi-logits) | HEAD, WRITE | A-CAP | B | Khi bật giữ ngăn trống từ cột 0, ghi ba nhóm, đầy sau cột 63 | J |
| DR-06-100 | [6.15.2](../design/compute_core/06-hau-xu-ly.md#6152-ghi-logits) | WRITE | A-RAM | B | DMA đọc đủ 64 byte song song ghi ngăn kia | D |
| DR-06-101 | [6.15.2](../design/compute_core/06-hau-xu-ly.md#6152-ghi-logits) | HEAD | A-SEQ | B | Khi tắt không ghi hoặc đợi ngăn | J |

### Phần 7. Lịch thực thi

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-07-01 | [7.1.1](../design/compute_core/07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt) | LAY, CORE | A-SEQ | L/C | LAY/L và CORE/C kiểm chuỗi phát, phạm vi U, J, z và khởi tạo lại lúc sang layer | J |
| DR-07-02 | [7.1.1](../design/compute_core/07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt) | CORE | A-KV | C | Nối đoạn chỉ tính token mới, đủ K và V ở cả 30 layer | M |
| DR-07-03 | [7.1.1](../design/compute_core/07-lich-thuc-thi.md#711-vòng-lặp-của-một-lượt) | LAY, CORE | A-SEQ | L/C | LAY/L và CORE-LAST/C kiểm T=2,3 đổi hàng và T=4 đổi W đúng một lần sau trả hết | J |
| DR-07-04 | [7.1.2](../design/compute_core/07-lich-thuc-thi.md#712-điểm-chờ-và-chạy-chồng-lấp) | LAY, LINK | A-SEQ | L | Đọc phụ thuộc từ sau ghi cuối tại đích, không dùng mốc phát thay thế | J |
| DR-07-05 | [7.1.2](../design/compute_core/07-lich-thuc-thi.md#712-điểm-chờ-và-chạy-chồng-lấp) | LAY, LINK | A-SEQ | L | Kiểm từng cặp chạy chồng và điểm chờ trong bảng bằng tín hiệu thực | J |
| DR-07-06 | [7.1.2](../design/compute_core/07-lich-thuc-thi.md#712-điểm-chờ-và-chạy-chồng-lấp) | ATT, LAY, CORE | A-SEQ | B/L/C | ATT/B kiểm lấy E trước hết hàng và chia. LAY/L kiểm đường ghép. CORE/C kiểm tiến độ với K/V và E/V thật | J |
| DR-07-07 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | Đếm cạnh trống giữa hai w_take nhóm 0, tách nguyên nhân ngoài lịch | P |
| DR-07-08 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | V tới O không quá 1728 cho từng L quy định, cho bù giữa năm đoạn | P |
| DR-07-09 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | O tới gate và down tới Q hoặc LM không quá 1280 cạnh | P |
| DR-07-10 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | Up cuối tới down không quá 576 cạnh | P |
| DR-07-11 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | Giữa hai Linear không phụ thuộc ghi chỉ có một cạnh kết thúc nếu đủ nguồn và ngăn | P |
| DR-07-12 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | Trong Linear không hụt nhịp khi đủ nguồn và chỗ | P |
| DR-07-13 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | GAP | A-TIME | S | Mỗi layer decode 18432 bước W và dừng nội bộ ≤4881 | P |
| DR-07-14 | [7.1.3](../design/compute_core/07-lich-thuc-thi.md#713-khoảng-dừng-nhận-w-khi-decode) | WGT, GAP | A-CAP | B/S | Theo dõi khe từng cạnh kể cả đứt mẩu, prefill đầy chỉ chờ | P |
| DR-07-15 | [7.2](../design/compute_core/07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu) | LAY, CORE | A-BIT | L/C | Đường gộp giữ thứ tự làm tròn, bão hòa và đúng tensor lưu | M |
| DR-07-16 | [7.2](../design/compute_core/07-lich-thuc-thi.md#72-gộp-phép-và-tensor-không-lưu) | LAY, CORE | A-ADDR | L/C | Không ghi riêng các đầu ra trước RoPE, cộng residual hoặc FFN | D |

### Phần 8. Bộ điều phối

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-08-01 | [8.1](../design/compute_core/08-bo-dieu-phoi.md#81-phân-cấp-điều-khiển) | LINK, LAY | A-SEQ | L | Đúng chủ cập nhật, từng bộ duyệt W có vị trí độc lập | J |
| DR-08-02 | [8.2.1](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | PACK, DESC | A-ADDR | G/V | Luôn đọc 1024 từ theo định dạng 1 kể cả khai sai độ dài | I |
| DR-08-03 | [8.2.1](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | PACK | A-PORT | G | Ghi riêng phiên bản đóng gói và phiên bản định dạng | I |
| DR-08-04 | [8.2.1](../design/compute_core/08-bo-dieu-phoi.md#821-định-dạng-trong-ddr) | PACK, DESC | A-ADDR | G/B | Đúng từng trường bốn từ, loại, kích thước và ánh xạ u của 244 mục | I |
| DR-08-05 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-LAT | V | Chỉ tăng chỉ số khi có từ, liên tục qua trang | J |
| DR-08-06 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-SEQ | B | Xóa hiệu lực và dấu cũ khi bắt đầu nạp hợp lệ | J |
| DR-08-07 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-SEQ | B | So toàn bộ đầu bảng, tham số, bit dự phòng và đệm | J |
| DR-08-08 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-ADDR | B | Kiểm loại và layer trước tra, phát hiện lặp | D |
| DR-08-09 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-ADDR | V | So độ dài, căn trang và cuối vùng đủ rộng, cho phép vừa khít | D |
| DR-08-10 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-ADDR | V | Không đè bảng hoặc mục trước, cho phép khoảng trống | D |
| DR-08-11 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC | A-SEQ | V | Chỉ kết luận sau từ cuối và đủ kiểm tra, không dùng bảng sai | J |
| DR-08-12 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | LOAD, ERR | A-SEQ | C | Chỉ hợp lệ khi xả xong toàn cục, kể cả từ đệm. LOAD-MẤT-MODEL kiểm từ chối dùng lại trước khi nạp tốt | J |
| DR-08-13 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DESC, OOC | A-RAM | B/U | Giữ đủ bit trang và tham số, đúng BRAM và thanh ghi | H |
| DR-08-14 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | DMA | A-ADDR | V | Tra một chu kỳ, ưu tiên hệ số, giữ yêu cầu còn lại | D |
| DR-08-15 | [8.2.2](../design/compute_core/08-bo-dieu-phoi.md#822-kiểm-tra-và-giữ-bảng) | WGT | A-SEQ | B | Tra trước, đổi gốc sau nhận cuối, giữ cặp gate và up | D |
| DR-08-16 | [8.3.1](../design/compute_core/08-bo-dieu-phoi.md#831-nhận-lệnh) | CMD | A-SEQ | V | Xét trạng thái cũ, tổng 11 bit, đúng ưu tiên điều kiện rồi địa chỉ | J |
| DR-08-17 | [8.3.1](../design/compute_core/08-bo-dieu-phoi.md#831-nhận-lệnh) | CMD | A-SEQ, A-KV | C | CMD-TỪ-CHỐI giữ model, nửa 0, cache_len và KV; không start, DMA hay DRAIN; lỗi 1 ưu tiên 2 | J/M |
| DR-08-18 | [8.3.1](../design/compute_core/08-bo-dieu-phoi.md#831-nhận-lệnh) | CMD | A-HS | C | Lệnh đúng chốt trường và khởi động đúng một lần | J |
| DR-08-19 | [8.3.2](../design/compute_core/08-bo-dieu-phoi.md#832-chuyển-trạng-thái) | LINK, CORE | A-SEQ | B/C | LINK-HEAD/B thử DMA sớm bằng xung giả. CORE-HEAD/C kiểm cả hai thứ tự có thể tới, đúng một OUT | J |
| DR-08-20 | [8.3.2](../design/compute_core/08-bo-dieu-phoi.md#832-chuyển-trạng-thái) | LOAD, CORE | A-SEQ | C | Đúng chuyển và giữ trạng thái từ IDLE qua nạp hoặc dùng lại tới HEAD | J |
| DR-08-21 | [8.3.2](../design/compute_core/08-bo-dieu-phoi.md#832-chuyển-trạng-thái) | RST | A-SEQ | C | Về IDLE, cờ và ID chờ không sót sang lượt mới | J |
| DR-08-22 | [8.3.3](../design/compute_core/08-bo-dieu-phoi.md#833-nhận-token) | EMB, FLOW, LINK | A-HS | B | Chỉ nhận trong EMB nếu còn thiếu và có chỗ. Giữ thứ tự khi thay cùng cạnh hoặc chờ | J |
| DR-08-23 | [8.3.3](../design/compute_core/08-bo-dieu-phoi.md#833-nhận-token) | EMB, ERR | A-SEQ | B | ID sai không tới DMA, đúng mã và cạnh báo lỗi | J |
| DR-08-24 | [8.3.3](../design/compute_core/08-bo-dieu-phoi.md#833-nhận-token) | EMB, FLOW, LINK | A-HS | B | Giữ đúng cặp t và ID ở ngăn chẵn lẻ. Xử lý được trước khi nhận đủ T | J |
| DR-08-25 | [8.4.1](../design/compute_core/08-bo-dieu-phoi.md#841-mô-tả-công-việc) | LINK | A-HS | B | Một mô tả chờ ổn định, đích chép cấu hình tại nhận | J |
| DR-08-26 | [8.4.1](../design/compute_core/08-bo-dieu-phoi.md#841-mô-tả-công-việc) | LINK | A-SEQ | B | Xung một cạnh luôn được bắt dù dùng muộn | J |
| DR-08-27 | [8.4.1](../design/compute_core/08-bo-dieu-phoi.md#841-mô-tả-công-việc) | LINK | A-ADDR | B | Cấu hình đúng từng đích, định tuyến theo nhãn riêng | D |
| DR-08-28 | [8.4.1](../design/compute_core/08-bo-dieu-phoi.md#841-mô-tả-công-việc) | LINK, LAY | A-SEQ | L | Nguồn, cận và chỉ số đầu đúng từng loại mô tả | J |
| DR-08-29 | [8.4.2](../design/compute_core/08-bo-dieu-phoi.md#842-bước-và-bộ-đếm) | LAY | A-SEQ | L | Đúng chuyển bước RUN khi đủ xác nhận và bắt tay | J |
| DR-08-30 | [8.4.2](../design/compute_core/08-bo-dieu-phoi.md#842-bước-và-bộ-đếm) | LINK | A-HS | B/L | LINK-COPY/B,L kiểm hai bắt tay độc lập trước phép thứ hai. Chỉ dùng hệ số sau copy_done | J |
| DR-08-31 | [8.4.2](../design/compute_core/08-bo-dieu-phoi.md#842-bước-và-bộ-đếm) | LINK | A-CAP | B | Đúng cận và độ rộng mọi bộ đếm, L không tăng quá cuối | J |
| DR-08-32 | [8.4.2](../design/compute_core/08-bo-dieu-phoi.md#842-bước-và-bộ-đếm) | FLOW | A-SEQ | B | Không tăng chỉ số bị chặn, không đổi nhãn theo phép kế | J |
| DR-08-33 | [8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | LINK | A-SEQ | B/L | Mở và xóa cờ đúng cạnh. LINK-HEAD/B kiểm cờ mở từ start | J |
| DR-08-34 | [8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | LINK, ERR | A-SEQ | B/C | LINK/B thử OR xung giả và kill. CORE-HEAD/C thử tín hiệu thật và dùng rồi xóa đúng một lần | J |
| DR-08-35 | [8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | LINK, RST | A-KILL | B | Xóa mọi cờ khi reset hoặc kill, cấm mở lại khi đang chờ và cấm xung trùng hoặc ngoài việc | J |
| DR-08-36 | [8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | LAY, LINK | A-SEQ | L | Mỗi xác nhận đúng nhãn ở sự kiện cuối thực, gồm hai chiều Q và đủ KV | J |
| DR-08-37 | [8.4.3](../design/compute_core/08-bo-dieu-phoi.md#843-xác-nhận-kết-quả) | LAY | A-LAT | L | Dữ liệu xác nhận dùng sớm nhất từ cạnh sau | J |
| DR-08-38 | [8.5.1](../design/compute_core/08-bo-dieu-phoi.md#851-trả-token) | CORE, FLOW | A-HS | C | OUT tự phát, giữ ID, busy và cache_len đến bắt tay | J |
| DR-08-39 | [8.5.1](../design/compute_core/08-bo-dieu-phoi.md#851-trả-token) | GEN, CMD | A-SEQ | C | done đúng chu kỳ rỗi đầu, nhận được lệnh mới, không done sau lỗi | J |
| DR-08-40 | [8.5.2](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi) | ERR, RST | A-KILL | C | Reset thắng lỗi, lỗi thắng thành công, chỉ nhận xóa trong ERROR | J |
| DR-08-41 | [8.5.2](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi) | ERR | A-HS | C | Giữ bắt tay ngoài cạnh lỗi, không vòng tổ hợp qua kill | J |
| DR-08-42 | [8.5.2](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi) | ERR | A-KILL | C | Hủy việc và ghi nội bộ ngay, chỉ giữ phần cần thu hồi | J |
| DR-08-43 | [8.5.2](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi) | ERR | A-SEQ | C | ERROR ngay khi hết nợ và ghi, không đợi đủ lượt tốt | J |
| DR-08-44 | [8.5.2](../design/compute_core/08-bo-dieu-phoi.md#852-dừng-và-phục-hồi) | ERR, LOAD | A-KV | C | ERR-GIỮ-TIỀN-TỐ giữ 63 sau lỗi muộn, mất hai nửa, giữ model đã nạp, nối lại bằng ID khác | M |
| DR-08-45 | [8.5.3](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi) | ERR | A-SEQ | C | Chốt đủ mã, layer, bước và gốc yêu cầu, ngoài lỗi nhớ địa chỉ 0 | J |
| DR-08-46 | [8.5.3](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi) | ERR | A-SEQ | C | ERR-XÓA giữ bốn trường lỗi tới khi xóa hợp lệ, ngoài ERROR bằng 0 | J |
| DR-08-47 | [8.5.3](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi) | CMD, ERR | A-SEQ | B/V/C | CMD/C thử 1 trước 2. ERR/V,C thử 5 trước 4 hoặc 6 trên cùng cạnh. Tổ hợp mã 3 với 4 hoặc 6 chỉ kiểm ở B; lỗi bảng đơn kiểm tại C | J |
| DR-08-48 | [8.5.3](../design/compute_core/08-bo-dieu-phoi.md#853-mã-và-vị-trí-lỗi) | ERR | A-SEQ | C | Mã bước theo điều phối lúc lỗi, đúng khi chờ bộ ba hoặc LM đọc trước | J |
| DR-08-49 | [8.6](../design/compute_core/08-bo-dieu-phoi.md#86-cho-phép-hoạt-động-theo-khối) | FLOW, RST | A-CLK | B | CE giữ dữ liệu không dùng, chỉ bật đúng bank, vẫn dịch hiệu lực | J |
| DR-08-50 | [8.6](../design/compute_core/08-bo-dieu-phoi.md#86-cho-phép-hoạt-động-theo-khối) | FLOW | A-CLK | B | Chỉ nghỉ khi sạch việc, đánh thức ngay, không dừng cây và xả | J |
| DR-08-51 | [8.6](../design/compute_core/08-bo-dieu-phoi.md#86-cho-phép-hoạt-động-theo-khối) | CFG | A-PORT | B | Kiểm không có lệnh dừng giữa phép. DR-10-01 quy định giới hạn cổng quan sát | H |

### Phần 9. Giao diện giữa các khối bên trong

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-09-01 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | CFG, LINK | A-PORT | B | Từng kênh đúng chiều, trường, độ rộng, dấu và thứ tự phần tử | H |
| DR-09-02 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | LINK | A-PORT | B | Trường mô tả và nhãn không dùng bằng 0, làn bị che không cập nhật | J |
| DR-09-03 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | LINK, FLOW | A-HS | B | Đúng điều kiện từng loại kênh, tối đa một bộ mỗi cạnh | J |
| DR-09-04 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | PIPE, LINK | A-LAT | B | Mỗi đọc cố định trả đúng một kết quả kèm chỉ số và mask sau D | J |
| DR-09-05 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | FLOW | A-SEQ | B | Dùng trạng thái trước cạnh, dữ liệu vô hiệu không gây tác dụng | J |
| DR-09-06 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | ERR, RST | A-KILL | B | kill một chu kỳ xóa cả đọc chưa về, trừ thu hồi và thống kê | J |
| DR-09-07 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | CFG | A-PORT | B | Cổng ngoài đúng chủ và tham số kể cả khi ghép module | H |
| DR-09-08 | [9.1](../design/compute_core/09-giao-dien-noi-bo.md#91-quy-ước-cổng-và-thời-gian) | LINK | A-CAP | B | Kiểm chủ và thời gian giữ từng trạng thái dùng chung | J |
| DR-09-09 | [9.2.1](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | LINK | A-PORT | B | Đủ kênh cấu hình, start trùng nhận, model chỉ dùng khi ok | J |
| DR-09-10 | [9.2.1](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | LINK | A-CAP | B | Đúng mm, base và span kể cả 256, cộng đủ rộng | J |
| DR-09-11 | [9.2.1](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | LINK, NORM, EMB | A-HS | B | EMB/B nhận khi rỗi kể cả chưa có bản ghi. NORM/B thử từng lý do chưa sẵn và hệ số toàn cục của norm cuối | J |
| DR-09-12 | [9.2.1](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | LINK | A-HS | B | LINK-COPY/B kiểm copy bắt tay độc lập mm. DR-08-24 kiểm cặp ID từ thanh ghi | J |
| DR-09-13 | [9.2.1](../design/compute_core/09-giao-dien-noi-bo.md#921-cấu-hình) | ARRAY | A-HS | B | Giữ cấu hình cũ tới lúc rỗi. Thử dành ngay bước đầu hoặc chờ thêm khi được phép | J |
| DR-09-14 | [9.2.2](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | LINK | A-SEQ | B | Từng xung đúng chủ, trường, một lần trên công việc không hủy | J |
| DR-09-15 | [9.2.2](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | LINK | A-LAT | B | norm, emb, kv và arg đúng cạnh cuối, dùng best_id mới từ cạnh sau | J |
| DR-09-16 | [9.2.2](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | DMA, ERR | A-LAT | V/C | DMA và ERR/V kiểm done đúng cạnh và hủy. CORE-HEAD/C kiểm xác nhận thật | J |
| DR-09-17 | [9.2.2](../design/compute_core/09-giao-dien-noi-bo.md#922-xác-nhận) | ERR | A-LAT | V | drain_done tại giao dịch cuối hoặc cạnh DRAIN đầu khi sạch, hai fault độc lập | J |
| DR-09-18 | [9.3](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | LINK, DMA | A-PORT | V | Từng đường DMA đúng loại, đích và trường, cổng ghi riêng | D |
| DR-09-19 | [9.3](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | EMB | A-CAP | B | record đủ ở từ 9, chỉ trả khi đọc byte cuối | J |
| DR-09-20 | [9.3](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | WRITE, ERR | A-HS | V/C | Giữ log_sel qua chặn và chỉ log_free khi đủ vòng. ERR kiểm hoàn tất đoạn đã chọn rồi bỏ vòng dở | D |
| DR-09-21 | [9.3](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | COEF | A-ADDR | B | param đúng bốn loại, chỉ số tuyệt đối không dồn, half_ok đúng nửa | D |
| DR-09-22 | [9.3](../design/compute_core/09-giao-dien-noi-bo.md#93-dma-và-các-bộ-đệm) | DESC | A-SEQ | B | Giữ root từ desc_ok đến nạp lại, bảng sai phát kill | J |
| DR-09-23 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | LINK, ARRAY | A-PORT | B | Đủ trường hai nhánh ghép, đúng thứ tự làn và head | H |
| DR-09-24 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | ACT | A-ADDR | B | Mã vùng, first và mask trước nhân bản, act_q hoán vị đúng một lần | D |
| DR-09-25 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | ARRAY | A-HS | B | Dành nguyên cặp act_a với W hoặc K, exp với V, đủ quyền và chỗ | J |
| DR-09-26 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | WGT | A-HS | B | present và w_take đúng chế độ, repeat và last_use đúng cả lần đọc đơn | J |
| DR-09-27 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | ARRAY | A-LAT | B | Căn H cho mọi nguồn và kết thúc, bù cây và g đúng một lần | J |
| DR-09-28 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | ARRAY | A-SEQ | B | Trống 000 và kết thúc 011 không lấy dữ liệu, xét cap từ đầu đường | J |
| DR-09-29 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | WGT | A-LAT | B | Dịch en cùng địa chỉ riêng qua khoảng trống, valid đúng làn và W_LAT | J |
| DR-09-30 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | ARRAY | A-LAT | B | left_valid theo acc hoặc cap, top chỉ khi acc, nhãn kết thúc đúng | J |
| DR-09-31 | [9.4](../design/compute_core/09-giao-dien-noi-bo.md#94-ghép-hai-toán-hạng) | RST, ERR | A-KILL | B | Hủy sạch đọc trễ, cap, nắn lệch và ghi, tile mới bỏ P cũ | J |
| DR-09-32 | [9.5.1](../design/compute_core/09-giao-dien-noi-bo.md#951-mã-hóa) | FIFO | A-ADDR | B | Nhãn 27 bit cố định 64 cột, token tương đối, chỉ số tối đa 255 | D |
| DR-09-33 | [9.5.1](../design/compute_core/09-giao-dien-noi-bo.md#951-mã-hóa) | ARRAY | A-ADDR | B | Khôi phục tọa độ đúng bảng sau xét mask và key | D |
| DR-09-34 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO | A-SEQ | B | Chốt mới vẫn đẩy tổng và nhãn cũ | J |
| DR-09-35 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO | A-CAP | B | Giữ ngăn và đếm từ riêng, nhãn ghi một lần | J |
| DR-09-36 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO | A-LAT | B | Đọc trước đúng u và v, kể cả thay đầu, không đọc từ vừa ghi | J |
| DR-09-37 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO | A-HS | B | Qua cột 63 đúng nhãn, tái cấp từ cạnh sau | J |
| DR-09-38 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO, RST | A-KILL | B | Hủy trả hết ngăn, xóa con trỏ và hiệu lực đọc trước | J |
| DR-09-39 | [9.5.2](../design/compute_core/09-giao-dien-noi-bo.md#952-lưu-và-trả-chỗ) | FIFO | A-LAT | B | Dùng lại sớm nhất n+H+D+69, đủ điều kiện thì QK liên tục | J |
| DR-09-40 | [9.6.1](../design/compute_core/09-giao-dien-noi-bo.md#961-máy-trạng-thái) | POST | A-SEQ | B | Chờ không giữ thêm, chỉ cập nhật phép và đọc hệ số khi lấy | J |
| DR-09-41 | [9.6.1](../design/compute_core/09-giao-dien-noi-bo.md#961-máy-trạng-thái) | POST | A-LAT | B | Tất cả đường tới sat ở n+P kể cả đọc thanh ghi | J |
| DR-09-42 | [9.6.1](../design/compute_core/09-giao-dien-noi-bo.md#961-máy-trạng-thái) | POST | A-CAP | B | Đúng điều kiện giữ trước từng phép, kể cả khóa năm chu kỳ và lượt cổng B | J |
| DR-09-43 | [9.6.1](../design/compute_core/09-giao-dien-noi-bo.md#961-máy-trạng-thái) | FLOW | A-LAT | B | Đang chờ vẫn tiến đường cũ, bộ đếm khoảng cách và DMA | J |
| DR-09-44 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | POST, FIFO | A-CAP | B | Hai bộ đếm cập nhật đúng mọi tổ hợp khả thi của a,e,f,w, gồm e=f=1. Không đi tắt | J |
| DR-09-45 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | POST, FIFO | A-CAP | B | Không có hai sự kiện ghi FIFO ra cùng cạnh kể cả khi đổi phép | J |
| DR-09-46 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | POST | A-LAT | B | Từng đường trả e hoặc f đúng D_PP, so đường dài nhất khi đổi phép | J |
| DR-09-47 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, POST | A-CAP | B | Kiểm cận QK và PV theo N, tái cấp đúng cạnh | H |
| DR-09-48 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, PIPE | A-LAT | B | Kiểm độ trễ nguyên và cố định, mặc định FIFO đúng cấu hình | H |
| DR-09-49 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, POST | A-LAT | B | Miền COEF_RD_LAT, COEF_LAT và PP_LANE_LAT; cận PV/QK kiểm ở DR-09-47 | H |
| DR-09-50 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, ATT, HEAD | A-LAT | B | ATT/B kiểm max mới ở hai cột kề. HEAD/B kiểm ID, trễ và điều kiện lấy liền | H |
| DR-09-51 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, FIFO | A-CAP | B | Đủ độ sâu cho E và embedding theo trễ đọc tới ghi cộng hai | H |
| DR-09-52 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, DIV | A-LAT | B | DIV_LAT dương và nhận chín head liên tiếp | H |
| DR-09-53 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, ROPE | A-LAT | B | ROPE_LAT chứa đủ làn cuối và ghép, không vượt 64 | H |
| DR-09-54 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, RES | A-LAT | B | Trễ đọc, cộng, bình phương và nhịp sáu cạnh đúng giới hạn | H |
| DR-09-55 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, FFN | A-LAT | B | FFN_LAT bao phủ cả hai đường và ghép, không vượt 64 | H |
| DR-09-56 | [9.6.2](../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-trả-chỗ) | CFG, NORM | A-LAT | B | Hai bước tính đủ trễ đọc và nhận liên tục | H |
| DR-09-57 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | LINK, POST | A-PORT | B | Từng trường hệ số, lane, sat, prod, pv, result và out đúng bảng | H |
| DR-09-58 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | POST | A-NUM | B | shift là độ lệch, power là k thật, chỉ trừ tại bản chuẩn hóa | M |
| DR-09-59 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | FFN, BAD | A-LAT | B | prod_valid trùng sat của up, chặn dịch rồi trừ, phân nhóm đúng | M |
| DR-09-60 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | POST | A-HS | B | Hai byte RoPE, out_ready chỉ khi xong cả mục | J |
| DR-09-61 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | ATT | A-SEQ | B | Chốt cặp PV cả cột cuối, không đọc lại sau khi trả | J |
| DR-09-62 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | COEF | A-LAT | B | Trả đúng chủ, mask và chỉ số qua COEF_RD_LAT kể cả đổi chủ | J |
| DR-09-63 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | COEF | A-LAT | B | half_free và lm_free đúng cạnh chốt cuối, không đợi sat | J |
| DR-09-64 | [9.7.1](../design/compute_core/09-giao-dien-noi-bo.md#971-hệ-số-và-các-làn) | COEF | A-ADDR | B | lut_wr đúng 0…287, scale_ok chỉ sau ghi cuối | D |
| DR-09-65 | [9.7.2](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | ACT, RES, CACHE, NORM, EMB | A-PORT | B | Đọc ghi từng trường. CACHE kiểm collect/kv_wr, NORM kiểm sum_rd/sum_q, EMB/RES kiểm square | D |
| DR-09-66 | [9.7.2](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | ACT, POST | A-HS | B | Mỗi bắt tay write hoặc collect mang đúng một chiều | J |
| DR-09-67 | [9.7.2](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | ACT | A-LAT | B | Khi đọc B chặn ghi, trả old đúng B_LAT | J |
| DR-09-68 | [9.7.2](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | EMB, NORM | A-PORT | B | Embedding làn 0, norm dùng riêng hai cổng | J |
| DR-09-69 | [9.7.2](../design/compute_core/09-giao-dien-noi-bo.md#972-ghi-và-đọc-lại) | CACHE | A-HS | B | collect nguyên nhóm và giữ nửa qua chiều 63 | J |
| DR-09-70 | [9.7.3](../design/compute_core/09-giao-dien-noi-bo.md#973-softmax-và-chuẩn-hóa) | ATT | A-LAT | B | row, score, eg, den và chia đúng trường, SCORE_LAT và EG_LAT | J |
| DR-09-71 | [9.7.3](../design/compute_core/09-giao-dien-noi-bo.md#973-softmax-và-chuẩn-hóa) | ATT | A-LAT | B | row sau cột cuối một cạnh, đọc sau nhận, den trùng eg cuối | J |
| DR-09-72 | [9.7.3](../design/compute_core/09-giao-dien-noi-bo.md#973-softmax-và-chuẩn-hóa) | DIV, ATT | A-SEQ | B | Đủ chín kết quả mới pv_ok, exp độc lập chia | J |
| DR-09-73 | [9.7.4](../design/compute_core/09-giao-dien-noi-bo.md#974-rmsnorm-silu-và-embedding) | NORM, FFN, EMB | A-LAT | B | Kiểm mọi trường và mốc trễ của sáu đường cố định | J |
| DR-09-74 | [9.7.4](../design/compute_core/09-giao-dien-noi-bo.md#974-rmsnorm-silu-và-embedding) | NORM | A-LAT | B | Đủ vô hướng trước đọc tổng, căn ba nguồn sau norm_u cuối | J |
| DR-09-75 | [9.7.4](../design/compute_core/09-giao-dien-noi-bo.md#974-rmsnorm-silu-và-embedding) | EMB, NORM | A-NUM | B | Dữ liệu ghi mở dấu chính xác lên S16 | M |
| DR-09-76 | [9.8](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo) | COUNT | A-PORT | B | Thống kê thụ động đúng dây sự kiện, không ready hay đường dữ liệu rộng | H |
| DR-09-77 | [9.8](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo) | COUNT | A-SEQ | B | cmd_state và hai xung kết pha đúng mã và cạnh | P |
| DR-09-78 | [9.8](../design/compute_core/09-giao-dien-noi-bo.md#98-tín-hiệu-đo) | COUNT | A-BUS | V | Kiểm array_event theo ưu tiên, pending trước cạnh và fire theo bắt tay | P |

### Phần 10. Quan sát, gỡ lỗi và hiệu năng

| DR | Nguồn | Ca hoặc lượt đo | Phép kiểm | Cấu hình | Tiêu chí đạt | Hồ sơ |
|---|---|---|---|---|---|---|
| DR-10-01 | [10.1](../design/compute_core/10-quan-sat.md#101-giới-hạn-quan-sát-qua-cổng-lõi) | CFG, CORE, OOC | A-PORT | B/C/U | CFG/B kiểm cổng, CORE/C kiểm vết DDR và OOC/U kiểm không có mạch quan sát phụ | H/D |
| DR-10-02 | [10.2](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt) | CACHE, CORE | A-KV | C | Mỗi byte KV mới đúng một lần, không ghi tiền tố dù mã giống nhau | M |
| DR-10-03 | [10.2](../design/compute_core/10-quan-sat.md#102-hành-vi-kv-cache-qua-các-lượt) | CORE | A-BIT | C | Chia lệnh và chạy liền cùng mã ở vị trí cuối | M |
| DR-10-04 | [10.3.1](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo) | COUNT | A-TIME | B | Xóa khi reset hoặc nhận lệnh cả lệnh sai, giữ qua xóa lỗi | P |
| DR-10-05 | [10.3.1](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo) | COUNT | A-TIME | B | busy tính tới giao token hoặc hết DRAIN, loại rỗi và done | P |
| DR-10-06 | [10.3.1](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo) | COUNT, CMD | A-TIME | C | Đọc đủ mọi chỉ số sau từ chối, tất cả bằng 0 | P |
| DR-10-07 | [10.3.1](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo) | COUNT | A-NUM | B | Từng bộ đếm bão hòa U32, cờ chung chỉ khi vượt và giữ tới reset hoặc lệnh | P |
| DR-10-08 | [10.3.1](../design/compute_core/10-quan-sat.md#1031-cửa-sổ-đo) | COUNT, CFG | A-PORT | B | Không có đường điều khiển ngược từ số đếm, tràn không ngắt lệnh hoặc báo lỗi | H |
| DR-10-09 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT, ATT | A-TIME | B | Đếm spacing khi chưa đủ khoảng cách giữa hai cap. Khi chỉ chờ kết thúc PV, đếm spacing lần lượt 63,1,0,0 ở L=1,63,64,65 nếu nguồn liên tục và đủ ngăn | P |
| DR-10-10 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-BUS | V | data_idle khi cả hai kênh dữ liệu không chuyển | P |
| DR-10-11 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-BUS | V | rd_gap chỉ tính nợ đọc đã nhận trước cạnh khi thiếu nhịp | P |
| DR-10-12 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT, GAP | A-CAP | S | w_full chỉ khi thiếu khe là lý do duy nhất | P |
| DR-10-13 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-HS | B | drn_block theo bắt tay xả, tách khỏi wait_drn | P |
| DR-10-14 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-HS | B | out_wait chỉ khi token ra đang chờ | P |
| DR-10-15 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT, ERR | A-TIME | C | drain đếm cả cạnh kết thúc thu hồi | P |
| DR-10-16 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT, LOAD | A-TIME | C | Chỉ số 16…18 đúng trạng thái nạp và embedding kể cả chờ ID | P |
| DR-10-17 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-TIME | C | Chỉ số 19…21 tách Norm cuối, LM và OUT | P |
| DR-10-18 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-TIME | B/V/C | Kiểm các ô 0–4, 6–9, 17–18, 20–21 theo sự kiện. Các ô đã có DR riêng truy theo bảng nguồn | P |
| DR-10-19 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT, ERR | A-KILL | V | Dừng nhóm nội bộ ngay cạnh hủy, tiếp tục 8…11 qua DRAIN | P |
| DR-10-20 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-SEQ | B | Chọn duy nhất theo thứ tự 6,5,3,7,2 hoặc 4,1 khi áp dụng | P |
| DR-10-21 | [10.3.2](../design/compute_core/10-quan-sat.md#1032-chỉ-số-toàn-lượt) | COUNT | A-BUS | V | Chỉ cộng nhịp dữ liệu thật, gồm đệm, lỗi và thu hồi | P |
| DR-10-22 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-TIME | C | Mỗi cạnh thuộc đúng một pha, đúng mốc bắt đầu từng layer | P |
| DR-10-23 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-TIME | C | Nhận mm tính ngay, các đoạn lặp cùng phép cộng dồn | P |
| DR-10-24 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-TIME | C | Norm từ sau đủ hai xác nhận, head từ cạnh nhận LM | P |
| DR-10-25 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT, ERR | A-TIME | C | Hủy giữ pha cũ tại cạnh lỗi và chuyển DRAIN từ chu kỳ sau | P |
| DR-10-26 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-ADDR | C | Đúng 11 ô mỗi layer, cộng dồn các đoạn cùng loại | P |
| DR-10-27 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-SEQ | B | Tối đa một ghi BRAM, ưu tiên hủy rồi cuối O hoặc down rồi mm | P |
| DR-10-28 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT, OOC | A-RAM | B/U | Một BRAM36 đúng kích thước và mask 11 bit cho layer hiện hành | H |
| DR-10-29 | [10.3.3](../design/compute_core/10-quan-sat.md#1033-phân-thời-gian-theo-phép-và-layer) | COUNT | A-RAM | B | Ô chưa ghi trả 0 dù RAM còn dữ liệu cũ | P |
| DR-10-30 | [10.4](../design/compute_core/10-quan-sat.md#104-đọc-bộ-đếm) | COUNT | A-HS | B | Chỉ nhận lúc không bận và không nhận lệnh, trả sau một cạnh, reset hủy | P |
| DR-10-31 | [10.4](../design/compute_core/10-quan-sat.md#104-đọc-bộ-đếm) | COUNT | A-LAT | B | Trả mẫu cũ nếu trùng lệnh mới, chỉ bật RAM khi ô có hiệu lực | P |
| DR-10-32 | [10.5](../design/compute_core/10-quan-sat.md#105-quan-hệ-giữa-các-số-đếm) | COUNT, PERF | A-TIME | S | Không tràn thì tổng pha bằng busy, tổng 1…7 không vượt busy | P |
| DR-10-33 | [10.5](../design/compute_core/10-quan-sat.md#105-quan-hệ-giữa-các-số-đếm) | COUNT, PERF | A-TIME | S | Lượt thành công có out bằng out_wait cộng một, lưu lượng khớp cấu hình | P |
