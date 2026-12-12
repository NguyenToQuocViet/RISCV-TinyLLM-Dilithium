# Cơ sở lựa chọn thiết kế lõi TinyLLM

Ghi chú này giải thích các lựa chọn trong [đặc tả lõi](../design/compute_core/README.md).
Khi viết RTL, tra quy tắc và trạng thái chốt trong từng phần. Các con số
so sánh dưới đây là ước tính, trừ kết quả đo được ghi rõ.

## Ranh giới và hiệu năng

- **Lệnh và mô tả model.** Lượt decode tiếp theo cần token vừa chọn nên xếp
  hàng lệnh không giúp chạy chồng hai lượt. Prefill nối tiếp cho phép thêm
  câu hỏi vào hội thoại mà không tính lại prompt. Đổi model có thể làm KV cũ
  mất giá trị. Bảng mô tả chỉ vài KiB, do công cụ đóng gói tạo cùng trọng số.
  Đọc một lần cho phép DMA và bộ điều phối tự tra vị trí tensor. CPU và phần
  vỏ không phải biết cách xếp dữ liệu. Khi mở rộng model, số vòng lặp lấy từ
  bảng giúp hạn chế thay đổi ở giới hạn cấu hình.
- **Cổng bộ nhớ.** Tách AXI giúp thử lõi với bộ nhớ có độ trễ tùy ý.
  Timeout sẽ làm kết quả phụ thuộc độ trễ. Nếu chuyển AXI master vào lõi,
  cổng trừu tượng trở thành giao diện nội bộ giữa DMA và AXI master, còn
  cổng AXI4 ở biên `tinyllm_top` giữ nguyên. Reset đồng thời cả đường nhớ
  tránh nhận nhầm phản hồi cũ. Reset đồng bộ tương thích với thanh ghi
  DSP48E2 (AMD UG579). Clock enable tránh thêm miền xung và bộ đệm chặn xung.
- **DDR và xung nhịp.** Một kênh riêng tránh tranh băng thông với CPU và
  Dilithium khi đọc 128,25 MiB W mỗi token. Refresh, đổi hàng và đổi chiều
  làm giảm băng thông. Mức 8 yêu cầu chờ tạo dự phòng so với 5 yêu cầu ở
  [S2](../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống-cần-kiến-trúc-sư-soc-chốt).
  Với DDR4-2400, MIG tỉ lệ 4:1 đưa 512 bit ở 300 MHz, đủ 19,2 GB/s.
  Ở 250 MHz, giới hạn 16,0 GB/s có thể làm decode chậm thêm khoảng 8%
  ở đầu cao của S2. Địa chỉ 31 bit bao phủ cả kênh.
- **Đặt mạch.** Cùng SLR với bank I/O của kênh DDR giúp tránh đường nối
  chậm qua ranh giới SLR. Theo AMD DS923, ở VCCINT 0,85 V, tần số tối đa
  (FMAX) của riêng DSP48E2 là 775 MHz, của URAM có thanh ghi đầu ra là 600 MHz.
  Ở 0,72 V, giới hạn thấp hơn khoảng 17–21%. Cần kiểm tra phiên bản board.
- **Mốc B0.** Prefill 512 token cần khoảng 58,9 G MAC, gồm 512 × 106,17 M
  cho decoder, 28,3 M cho LM head và 4,54 G cho QK, PV có mặt nạ.
  Với 576 DSP ở 300 MHz, thời gian lý tưởng là 341 ms, khoảng 344 ms
  khi tính tile lẻ. Đây là mốc tham khảo trước khi tính thời gian chờ.
- **Prefill.** Theo [số chu kỳ của mảng](../design/compute_core/04-matmul-os-g.md#49-số-chu-kỳ-và-throughput),
  Linear của 30 layer mất $30 \lceil T/9 \rceil \cdot 55.296$ chu kỳ,
  tức 237,8 ms với $T=384$ và 315,2 ms với $T=512$ ở 300 MHz. Khi
  $T=512$ và chưa có KV, QK và PV thêm 8.424.000 chu kỳ (28,1 ms),
  gồm 2.016 chu kỳ mỗi layer để kéo dài các tile PV ngắn. Đọc 28,3 MB
  của LM head mất 1,6–2,1 ms ở băng thông S2. Tổng khoảng 344,9–345,4 ms
  chưa tính thời gian chờ, điểm chắn, xả cuối và các khối phi tuyến.
- **Decode.** Nếu giữ được luồng đọc liên tục, lấy
  [số byte mỗi token](../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-vận-chuyển)
  chia cho băng thông S2 (13,4–17,3 GB/s) được 7,8–10,1 ms/token.
  Ở 300 MHz và 57,7 byte mỗi chu kỳ, mảng có thể ngừng nhận trọng số
  tổng cộng khoảng 43.000 chu kỳ mỗi layer nếu bộ đệm còn chỗ.

## Số học và điều khiển

- **Làm tròn.** Trong [công thức RNE](../design/compute_core/02-so-hoc.md#231-làm-tròn-rne),
  viết $n=2^s u+r$ với $u=\lfloor n/2^s\rfloor$ và $0\le r<2^s$.
  Bit $n_s$ là bit thấp nhất của $u$. Cộng $2^{s-1}-1+n_s$ trước khi dịch
  chỉ làm thương tăng khi $r>2^{s-1}$ hoặc khi đúng nửa và $u$ lẻ.
  Điều này đúng cả với số âm.
- **Hệ số.** Tỉ số các scale dương dùng số không dấu, còn gamma có thể âm.
  Mã hóa độ lệch của số dịch giúp bộ dịch chỉ cần bao phủ khoảng thực dùng.
  Nếu đưa thẳng 8 bit có dấu vào, bộ dịch phải xử lý cả dải từ −128 đến 127.
  Khi xả, 15 giá trị 19–33 đã cần 4 bit nên thêm 18 không tăng độ rộng.
  Toán hạng 30 bit vượt cổng nhân 27 bit của DSP48E2 (AMD UG579).
- **Điều khiển.** Một tín hiệu dừng chung phải tới hàng chục nghìn thanh
  ghi trong một chu kỳ. Chèn chu kỳ trống ở mảng và giữ chỗ trước pipeline
  giúp tránh đường này. `row_en` chỉ đổi giữa các phép. Đổi sớm có thể
  tắt hàng còn đang xả hoặc chuyển trọng số tới sai nhóm. `out_valid` cho
  phép thay đổi độ trễ mà không sửa cách nhận kết quả. Kiểm tra miền hệ số
  khi đóng gói tránh đặt mạch phát hiện tràn trên mọi đường tính.

## Bố trí và dung lượng bộ nhớ

- **Trọng số.** Căn mục theo 4 KiB cho phép DMA phát yêu cầu trọn khối.
  Với các ma trận và bảng hiện có, chỉ khối hệ số layer cần đệm cuối.
  Trong [bố trí W](../design/compute_core/03-du-lieu-bo-nho.md#313-trọng-số-decoder),
  chuyển vị sẵn trên máy tính tránh đổi thứ tự trong lõi. Xen ba tile
  trong DDR buộc prefill đọc cách quãng hoặc giữ cả ba tile down
  (3 × 96 KiB) cùng các tile kế. Tách gate và up cho phép đổi thứ tự đọc
  giữa hai chế độ mà vẫn giữ yêu cầu trọn khối.
- **Embedding.** Mỗi hàng nằm rải trên 576 từ của một tile LM head. Đọc
  riêng bản theo hàng tốn thêm 30 MiB trong 2 GiB DDR, nhưng prefill 512
  token chỉ đọc 0,33 MB thay vì 18,9 MB, tiết kiệm khoảng 1,09–1,41 ms
  ở S2. Bản LM head 27 MiB không vừa ngân sách trên chip.
- **Nạp trước.** Với 288 KiB, 8 URAM chỉ rộng tổng cộng 576 bit, thiếu
  so với 1.536 bit mỗi chu kỳ. Ba làn BRAM độc lập tránh tranh cổng. Nếu
  chia theo chỉ số từ modulo 8, bước 576 từ giữa các tile đưa cả ba lần
  đọc vào cùng bank. Mỗi làn tăng theo bước 32 KiB. Ba làn bằng nhau
  không chia vừa 256 KiB. Hai tile down chiếm 192 KiB, nên 288 KiB còn
  một làn để nạp trước. Tile thường chỉ chiếm 36 KiB.
- **Activation.** Chia theo token sẽ dồn chín head cùng token vào một bank,
  buộc đổi thứ tự kênh Q, context và cột W của O sang $9d+h$. Cộng chỉ số
  kênh vào chỉ số token tránh xếp lại. Ô 16 bit cho mã 12 bit tốn thêm
  một phần ba dung lượng nhưng ghi lẻ không cần đọc lại byte dùng chung.
  Dự trù ban đầu cho 512 token khoảng 3 MiB.
- **KV.** Ba head đọc đồng thời cần ba bank. K được ghi một lần và đọc lại
  ở các token sau nên ưu tiên thứ tự QK cần. Bộ gom giới hạn một lần ghi
  mỗi bank mỗi chu kỳ dù tile qua hai khối key. V cần gom đủ 64 chiều
  để ghi nguyên từ.
- **Hệ số.** Gói chung hai trường dùng 4 byte thay vì 5 và chỉ cần một
  cách tách trường. Nạp theo layer tiết kiệm khoảng 1,4 MiB (46 URAM)
  với chi phí đọc thêm khoảng 1% mỗi lượt decode. Chia bank theo đoạn
  64 từ giúp PV và Linear tách không cần bộ xoay. Nhân bản toàn bộ cho
  từng làn sẽ cần 162 BRAM36. Chép bảng QK vào 9 thanh ghi mất 9 chu kỳ
  mỗi layer nhưng tránh giãn bảng thành 9 đoạn. Với LM head, ngăn 4 KiB
  tránh phải tách yêu cầu 768 byte qua biên 4 KiB của phương án đệm đôi
  2 × 192 từ trên LUTRAM.

## Mảng và đường xả

- **Kích thước.** Giữ nguyên số DSP mà giảm số cột thì phải cấp nhiều
  activation hơn mỗi chu kỳ. Với 128 cột, K và V chỉ dùng 192 trong 256
  cột của hai tile. Hàng thứ tư trong một nhóm sẽ rỗi khi decode attention.
  Ít hơn ba nhóm cần thêm vòng xử lý KV head. Nhiều hơn ba nhóm phải
  chia key và cộng tổng con PV giữa các nhóm.
- **Phát chung.** [Thí nghiệm RTL đại diện](../../rtl/exp_osg_timing/README.md#timing)
  ngày 2026-12-05 với Vivado 2023.2 trên XCKU5P-FFVB676-2-E, ngoài thiết
  kế tích hợp, đạt 400 MHz cho mảng 9 × 64 với cây một tầng. Đường từ gốc
  tới lá dư khoảng 0,73 ns. Đường cascade chỉ nối DSP kề nhau. Nếu truyền
  nối tiếp qua từng cột, cột $n$ trễ $n$ chu kỳ, cần 2.016 tầng trễ 8 bit
  mỗi luồng (khoảng 2.300 LUT dạng thanh ghi dịch SRL cho ba luồng) và 1.728
  flip-flop điều khiển. Cột $n$ ra ở chu kỳ $2n$, xả hết mất 128 chu kỳ.
  Chia đôi chuỗi để kịp QK cần thêm khoảng 9.200 flip-flop.
- **Thứ tự tile.** Đặt khối token ở vòng ngoài sẽ đọc 106,17 MB W decoder
  tới 57 lần khi $T=512$. Với tối đa ba token, chế độ tách cho phép rút
  bộ đệm nhanh hơn DDR nạp. Với 4–9 token, chế độ đó phải đọc lại W ít
  nhất hai lần, còn chế độ chung chỉ cần một khối token.
- **Hậu xử lý.** Mảng chạy một phép tại một thời điểm nên có thể dùng
  chung bộ nhân–dịch, đường ghi và điểm quan sát. Nhân–dịch trước FIFO
  giảm độ rộng từ 32 còn 16 bit mỗi kết quả, chỉ tiết kiệm khoảng 2 BRAM36
  và buộc đọc hệ số theo kịp chuỗi xả không dừng. Bộ đệm ra hấp thụ các
  chu kỳ đích chưa nhận. Gộp hàm phi tuyến khi xả giảm số tensor và lượt
  truy cập bộ nhớ.
- **Số làn.** Với ba bản nhân–dịch, mỗi mục cần ba chu kỳ, mỗi tile QK
  và PV cần ít nhất 192 chu kỳ. Prefill 512 token tăng khoảng
  $30 \cdot (294.912 + 16.320)$ chu kỳ, tức 31 ms (9%) ở 300 MHz.
  Với khoảng 2 DSP48E2 mỗi làn, chín làn dùng khoảng 18 DSP48E2,
  nhiều hơn ba làn 12 DSP48E2.
