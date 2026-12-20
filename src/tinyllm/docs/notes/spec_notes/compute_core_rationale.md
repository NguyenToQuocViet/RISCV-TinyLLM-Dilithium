# Cơ sở lựa chọn thiết kế lõi TinyLLM

Ghi chú này giải thích các lựa chọn trong [đặc tả lõi](../../design/compute_core/README.md).
Khi viết RTL, tra quy tắc và trạng thái chốt trong từng phần. Các con số
so sánh dưới đây là ước tính, trừ kết quả đo được ghi rõ.
[Bản ghi quyết định ngày 2026-12-15](#quyết-định-sau-rà-soát-ngày-2026-12-15)
tổng hợp các thay đổi trước khi viết RTL.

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
  [S2](../../design/compute_core/00-ranh-gioi.md#03-giả-định-hệ-thống).
  Với DDR4-2400, MIG tỉ lệ 4:1 đưa 512 bit ở 300 MHz, đủ 19,2 GB/s.
  Ở 250 MHz, giới hạn 16,0 GB/s có thể làm decode chậm thêm khoảng 8%
  ở đầu cao của S2. Địa chỉ 31 bit bao phủ cả kênh.
- **Đặt mạch.** Cùng SLR với bank I/O của kênh DDR giúp tránh đường nối
  chậm qua ranh giới SLR. Theo AMD DS923, ở VCCINT 0,85 V, tần số tối đa
  (FMAX) của riêng DSP48E2 là 775 MHz, của URAM có thanh ghi đầu ra là 600 MHz.
  Ở 0,72 V, giới hạn thấp hơn khoảng 17–21%. Cần kiểm tra phiên bản board.
- **Prefill không có tiền tố.** Theo [lịch phát của mảng](../../design/compute_core/04-matmul-os-g.md#414-hệ-quả),
  với $T\ge4$ và $I=\lceil T/9\rceil$, số bước Linear là
  $29\cdot55.296I+3.456I+17.280$. Đặt
  $a(L)=64\lceil L/64\rceil+\max(L,64)$. QK và PV cần
  $29\sum_{L=1}^T a(L)+a(T)$ bước, đã tính phần kéo dài PV ngắn.
  Ở 300 MHz, $T=384$ cho $69.120.000+4.697.376$ bước, tức 246,058 ms.
  Với $T=512$ là $91.618.560+8.144.224$ bước, tức 332,543 ms.
  Đây chỉ là thời gian phát lý tưởng của decoder. Còn embedding,
  RMSNorm, kết thúc, phụ thuộc ghi, LM head, argmax, chờ dữ liệu và
  chờ nhận kết quả. Không cộng cơ học các khoảng có thể chồng lấp.
- **Decode.** Nếu giữ được luồng đọc liên tục, lấy
  [số byte mỗi token](../../design/compute_core/03-du-lieu-bo-nho.md#35-các-đường-truyền-dữ-liệu)
  chia cho băng thông S2 (13,4–17,3 GB/s) được 7,9–10,2 ms/token.
  Ở 300 MHz và 57,7 byte mỗi chu kỳ, mảng có thể ngừng nhận trọng số
  tổng cộng khoảng 43.000 chu kỳ mỗi layer nếu bộ đệm còn chỗ.

## Số học và điều khiển

- **Làm tròn.** Trong [công thức RNE](../../design/compute_core/02-so-hoc.md#231-làm-tròn-rne),
  viết $n=2^s u+r$ với $u=\lfloor n/2^s\rfloor$ và $0\le r<2^s$.
  Bit $n_s$ là bit thấp nhất của $u$. Cộng $2^{s-1}-1+n_s$ trước khi dịch
  chỉ làm thương tăng khi $r>2^{s-1}$ hoặc khi đúng nửa và $u$ lẻ.
  Điều này đúng cả với số âm.
- **Hệ số.** Tỉ số các scale dương dùng số không dấu, còn gamma có thể âm.
  Mã hóa độ lệch của số dịch giúp bộ dịch chỉ cần bao phủ khoảng thực dùng.
  Dùng trực tiếp S7 sẽ phải bao phủ cả dải từ −64 đến 63.
  Khi xả, 15 số dịch 19–33 đã cần 4 bit nên thêm 18 không tăng độ rộng.
  Toán hạng 30 bit vượt cổng nhân 27 bit của DSP48E2 (AMD UG579).
- **Điều khiển.** Một tín hiệu dừng chung phải tới hàng chục nghìn thanh
  ghi trong một chu kỳ. Chèn chu kỳ trống ở mảng và giữ chỗ trước pipeline
  giúp tránh đường này. `row_en` chỉ đổi giữa các phép. Đổi sớm có thể
  tắt hàng còn đang xả hoặc chuyển trọng số tới sai nhóm. `out_valid` cho
  phép thay đổi độ trễ mà không sửa cách nhận kết quả. Kiểm tra miền hệ số
  khi đóng gói tránh đặt mạch phát hiện tràn trên mọi đường tính.

## Bố trí và dung lượng bộ nhớ

- **Trọng số.** Căn mục theo 4 KiB cho phép DMA phát yêu cầu trọn khối.
  Cả khối layer và khối toàn cục đều có các khoảng đệm về biên bảng.
  Trong [bố trí W](../../design/compute_core/03-du-lieu-bo-nho.md#313-trọng-số-decoder),
  chuyển vị sẵn trên máy tính tránh đổi thứ tự trong lõi. Xen ba tile
  trong DDR buộc prefill đọc cách quãng hoặc giữ cả ba tile down
  (3 × 96 KiB) cùng các tile kế. Tách gate và up cho phép đổi thứ tự đọc
  giữa hai chế độ mà vẫn giữ yêu cầu trọn khối.
- **Embedding.** Mỗi hàng nằm rải trên 576 từ của một tile LM head. Đọc
  riêng bản theo hàng tốn thêm 30 MiB trong 2 GiB DDR, nhưng prefill 512
  token chỉ đọc 0,33 MB thay vì 18,9 MB, tiết kiệm khoảng 1,09–1,41 ms
  ở S2. Bản LM head 27 MiB không vừa ngân sách trên chip.
- **Nạp trước.** Dung lượng nhỏ như vậy mà dùng URAM thì 8 URAM chỉ rộng tổng
  cộng 576 bit, thiếu so với 1.536 bit mỗi chu kỳ. Ba làn BRAM độc lập tránh
  tranh cổng. Nếu chia theo chỉ số từ modulo 8, bước 576 từ giữa các tile đưa cả
  ba lần đọc vào cùng bank. Chọn mỗi làn 64 KiB, lý do ở mục DMA.
- **Activation.** Chia theo token dồn chín head cùng token vào một bank.
  Cộng thẳng $t+k$ phân tán được các head nhưng gộp các cặp có cùng
  $r+g$ ở Linear tách. Chuyển chỉ số tile thành $F(j)$ bằng đổi chỗ hai
  chữ số cơ số 3 thấp nhất. Với $j=3p+g$, độ lệch nhóm thành $3g$.
  Cộng thêm $r$ cho chín số dư khác nhau. Mỗi lần đọc hoặc ghi một
  chiều chiếm một cạnh, bỏ bộ đếm ghi bù và mặt nạ làn chưa ghi.
  O ghi xong trước RMSNorm của FFN. Up ghi tích cuối trước khi down
  bắt đầu. Hai điểm chờ này loại tranh đọc B giữa residual và FFN.
  QK cần thêm hoán vị dây cố định sau xoay. $F$ tự nghịch trên chín head
  nên không cần bảng nghịch đảo thứ hai. Không thay định dạng DDR,
  địa chỉ từ hay byte enable. Ô 16 bit giúp ghi riêng mã 12 bit.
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
- **Phát chung.** [Thí nghiệm đại diện được ghi lại ở phần 4](compute_core_part4_batches.md)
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
  giảm độ rộng từ 30 còn 16 bit mỗi kết quả, chỉ tiết kiệm khoảng 2 BRAM36
  và buộc đọc hệ số theo kịp chuỗi xả không dừng. Bộ đệm ra hấp thụ các
  chu kỳ đích chưa nhận. Gộp hàm phi tuyến khi xả giảm số tensor và lượt
  truy cập bộ nhớ.
- **Số làn.** Với ba bản nhân–dịch, mỗi mục cần ba chu kỳ, mỗi tile QK
  và PV cần ít nhất 192 chu kỳ để lấy đủ 64 mục mỗi tile. Giữ chín
  làn ở đường xả chung vì QK có thể phát một tile mỗi 64 chu kỳ.
  Chênh lệch khoảng 12 DSP48E2. Khối FFN ở phía sau có nhịp riêng.

## DMA và nạp trước

- **DMA tự sinh chuỗi đọc của cả lượt.** Chuỗi W chỉ phụ thuộc $T$ và bảng mô tả,
  nên DMA tự duyệt layer → phép → tile và chỉ dừng khi bộ đệm hết chỗ. Nạp trước
  vì vậy tự đi qua attention, RMSNorm, ranh giới layer và LM head. Phương án bộ
  điều phối ra lệnh DMA theo từng phép bị loại: muốn đọc trước qua ranh giới,
  bộ điều phối phải biết trước các phép sau, tức lặp lại đúng chuỗi duyệt này
  nhưng ở nơi khác; còn nếu không đọc trước, DDR rảnh trong mỗi khoảng chờ attention.
  Giá phải trả là vài bộ đếm vòng lặp trong DMA trùng với bộ cấp cạnh trên.
- **Luồng riêng, ưu tiên cố định.** Một chuỗi yêu cầu cố định cho mọi dữ liệu sẽ
  kẹt ở yêu cầu hệ số đang chờ nửa bộ đệm trống, và W phía sau cũng đứng theo; DDR
  rảnh dù bộ đệm W còn chỗ. Với luồng riêng, chỉ luồng thiếu chỗ phải chờ. Các luồng
  nhỏ (embedding, hệ số) được ưu tiên vì chúng nằm trên đường găng đầu lượt và đầu
  layer, còn W có bộ đệm hấp thụ. Chúng có số yêu cầu giới hạn và bị chặn bởi chỗ
  trống (hệ số tối đa một yêu cầu mỗi khoảng 1.024 chu kỳ), nên W không bị đói.
  Round-robin có trọng số không cần thiết khi luồng nhỏ đã tự giới hạn như vậy.
- **192 KiB thay cho 288 KiB.** Hai tile down chiếm đúng $2\times96$
  KiB. Với $T=512$, mảng đọc lại một tile trong $57\times1.536$ chu kỳ,
  đủ để nạp tile sau ở băng thông S2. Tăng dung lượng thêm 96 KiB tốn
  thêm hàng BRAM và bộ chọn rộng trong mỗi làn. Tăng này có thể
  giúp prefill ngắn khi $T=2,3$ và tiền tố dài, nhưng không rút ngắn
  attention. Giảm còn 96 KiB chỉ giữ vừa một tile down và mất khả năng
  nạp trước trọn tile kế. Kiểm tra riêng decode theo
  [mục 5.4.5](../../design/compute_core/05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ).
  Ước lượng cũ $(196.608-8\cdot4.096)/57{,}7$ cho khoảng 2.839 chu kỳ
  giả sử đệm trống và DDR cấp đều. Không dùng nó làm bảo đảm vì một khe
  phải giữ cả ba mẩu và dữ liệu có thể trở về liên tục ở tốc độ đỉnh.

- **Bộ đệm chuyển độ rộng bằng LUTRAM.** Một từ DDR mang 16 từ hệ số cùng một
  đoạn 64 từ, tức cùng một bank, trong khi một bank chỉ ghi được 1–2 từ mỗi chu
  kỳ; bảng SiLU (2 BRAM mỗi nửa), bộ đệm hệ số LM head (3 BRAM) và các bảng toàn
  cục còn hẹp hơn. Lõi lại không được hạ `mem_rd_ready`, vì làm vậy chặn cả W phía
  sau trên cùng kênh. Ba phương án bị loại:
  - Xếp lại khối hệ số trong DDR cho mỗi từ DDR rải 2 từ vào 8 bank: chỉ chữa được
    bộ đệm hệ số layer; ba đích còn lại vẫn cần bộ đệm, nên không bớt tài nguyên mà
    công cụ đóng gói và đặc tả phải thêm phép hoán vị có quy luật bỏ một bank.
  - 8 BRAM36: độ rộng 512 bit buộc dùng 8 khối dù chỉ cần 64 hàng; LUTRAM 32 Kbit
    tốn khoảng 600 LUT (khoảng 0,15% một SLR) và không dùng BRAM.
  - Yêu cầu ngắn (64 byte) với thanh ghi một từ: mỗi yêu cầu chịu trọn độ trễ đọc,
    một khối hệ số mất khoảng 200.000 chu kỳ, dài hơn một layer decode, và burst
    ngắn làm giảm hiệu suất DDR của cả luồng W.
- **Nạp sẵn layer 0 ở cuối lượt.** Bộ xả ghi 32 bit mỗi chu kỳ, nên một khối hệ
  số layer mất tới khoảng 14.600 chu kỳ. Từ layer 1 trở đi thời gian này nằm trong
  layer trước. Ở đầu lượt, RMSNorm của layer 0 cần hệ số sau khoảng 1.000 chu kỳ
  ghi embedding, nên mảng chờ khoảng 8.000–11.000 chu kỳ (0,3–0,5% mỗi token
  decode). Nửa 0 trống từ khi layer 28 xong, và hệ số layer 0 không phụ thuộc
  token, $T$ hay $L_{prev}$, nên dùng lại được khi model không đổi và lượt trước thành công.
  Khi đổi bảng hoặc hủy lượt, DMA vô hiệu hai nửa. Phương án ghi 72 bit mỗi chu kỳ kèm bộ đệm
  hai yêu cầu chỉ rút còn khoảng 4.000 chu kỳ chờ và tốn thêm mạch.
- **Hệ số LM head nạp từ đầu lượt.** Bộ đệm hệ số LM head không dùng cho tới LM
  head, nên đưa $W$, $F$ về 0 lúc nhận lệnh cho phép nạp ba yêu cầu đầu trong lúc
  các layer chạy. LM head không phải chờ hệ số ở vòng đầu.
- **Không nạp trước W cho lượt sau.** W của layer 0 không phụ thuộc token, nhưng
  lượt sau có thể có $T$ khác (đổi chế độ bộ đệm) hoặc bảng mô tả mới, nên phải
  có mạch hủy. Lợi chỉ là khoảng thời gian firmware gửi lệnh cộng ghi embedding,
  dưới 0,1% mỗi token.
- **Chờ bộ đệm rỗng khi đổi chế độ.** Hai chế độ xếp dữ liệu khác nhau trên cùng
  BRAM: vòng nối ba làn với tile liền nhau, hay ba FIFO có chung vị trí đọc. Nạp
  sớm phép chế độ tách khi vòng còn tile buộc DMA đổi cách đếm chỗ trống giữa hai
  dạng. Với $T\ge4$, mỗi lượt chỉ đổi một lần. Độ trễ có thể gồm cả
  chờ nhận yêu cầu, trả dữ liệu và ghi vào đệm.
- **Một cổng bộ nhớ.** S1 chỉ cấp một kênh. Hỗ trợ hai cổng buộc bố trí DDR chia W
  theo kênh và DMA chạy hai luồng W đồng bộ, mà không có phần cứng để dùng. Kênh
  thứ hai gần như giảm nửa thời gian decode nên được giữ làm hướng mở rộng.
- **Phạm vi layer cuối.** Lượt sau cần KV của mọi token. Vì vậy vẫn
  phải tạo A12 trước attention cho cả lượt. Sau lần đọc V cuối, chỉ
  token $z$ cần A12 để tạo Q và cần giữ residual cho phần còn lại.
  Với $T=512$, một layer thông thường dùng $57\cdot55.296=3.151.872$
  bước Linear. Layer cuối dùng $196.992+17.280=214.272$ bước.
  Đặt K, V trước Q để chỉ đổi bố trí W một lần. Không suy trực tiếp
  thời gian hoặc năng lượng tiết kiệm từ số bước bỏ được, vì các phép
  tách vẫn phải nạp W. Giữ cả lượt trên chip giúp giữ cam kết đọc W
  một lần và tránh thêm quy tắc ghép lượt nhỏ.
- **Bảng DSP.** Ngoài mảng, mỗi bộ nhân được đếm theo số DSP48E2 cần cho độ rộng
  toán hạng ở phần 6. Tổng khoảng 663 trên khoảng 2.280, nên DSP không giới hạn
  thiết kế. URAM vẫn là tài nguyên chật nhất.

## RMSNorm và residual

- **RMSNorm chạy thành lượt riêng.** Gộp RMSNorm vào bộ cấp cạnh trái bỏ được
  vùng đầu vào Linear, bớt 18 URAM ở $T = 512$ (90 còn 72), và bỏ được lượt
  chạy thêm. Phương án này bị loại vì nó đưa phép nhân trở lại bộ cấp, ngược
  với việc gộp smoothing vào hệ số của khối tạo A12 để bộ cấp chỉ mở rộng dấu.
  Nó còn cần khoảng 27 DSP48E2 và một bảng $(u, e)$ cạnh bộ cấp, và phải tính
  lại ở mọi tile: Q, K, V có 15 tile, gate và up có 48 tile mỗi khối token, nên
  tốn điện hơn. Điểm so với golden cũng phải lấy ở làn cấp. Với lượt riêng,
  tổng URAM là 282 trên khoảng 320. 38 khối còn lại đủ dùng, vì SiLU, argmax và
  embedding chủ yếu cần BRAM hoặc LUTRAM. Lượt riêng tốn $\lceil T/9 \rceil
  \cdot 576$ chu kỳ mỗi lần, tức khoảng 65.536 chu kỳ mỗi layer ở $T = 512$,
  khoảng 2% so với khoảng 3,15 triệu chu kỳ Linear của layer. Khi decode, 576
  chu kỳ này nằm trong khoảng DDR vẫn nạp trước trọng số.
- **Không chạy RMSNorm chồng với Linear kế.** Mỗi URAM chỉ có hai cổng. Chạy
  chồng thì mỗi bank phải đọc vùng residual, ghi vùng đầu vào Linear và cho bộ
  cấp đọc vùng đầu vào Linear trong cùng một chu kỳ, tức ba lần truy cập.
- **Residual nằm trong bộ đệm activation.** Mẫu xả của Linear (9 token cùng
  kênh, hoặc ba nhóm ở chế độ tách) trùng với cách chia bank, nên đọc và ghi
  residual không cần chuyển vị. Bộ nhớ riêng cần 27 URAM: 8.208 từ mỗi bank vượt
  8.192 nên mỗi bank cần 3 URAM. Trong bộ đệm activation, vùng này đã nằm trong
  đỉnh 38.304 từ mỗi bank. Không dùng chung vùng với tensor khác, vì residual
  sống suốt lượt, cùng lúc với đầu vào Linear, Q, context và product.
- **Đọc residual qua cổng B.** Trong O và down, cổng A đang cấp
  context hoặc product cho mảng. Đọc B ưu tiên ghi để cố định độ trễ
  sau khi lấy mục. Một lần đọc và một lần ghi cần hai cạnh phục vụ.
  Giữ khoảng nhận 6 chu kỳ vì đủ nhanh cho O (trung bình 9 chu kỳ
  mỗi mục) và down (24 chu kỳ), còn thời gian cho cộng dồn bình phương.
  Nếu cập nhật vừa đủ 6 cạnh thì chuyển tiếp tổng mới cho cùng ô.
- **Không gộp bước đổi thang của O, down vào bước căn nhánh.** Gộp bỏ được một
  lần làm tròn, một lần bão hòa S16 và một bộ nhân–dịch mỗi làn. Phương án này
  bị loại vì làn nhân–dịch phải thêm một lối ra không bão hòa rộng khoảng 30 bit
  và nới khoảng số dịch cho mọi phép (9…33 với $g = 8$). Nó cũng đổi số học và
  bỏ hai boundary `o_proj.output`, `down_proj.output`. Chủ thiết kế chọn giữ
  nguyên làn nhân–dịch (2026-12-14).
- **8 bit lẻ thay cho 20.** Làm tròn mỗi nhánh tới $g$ bit lẻ cho sai số tối đa
  $2^{-(g+1)}$ LSB. Với $g = 8$, sai số này khoảng 0,002 LSB, rất nhỏ so với
  0,5 LSB của lần làm tròn cuối. Bộ cộng và tín hiệu hẹp đi 12 bit. Mọi số dịch
  trở thành dương (1…18), nên bỏ được mạch dịch trái tới 11 bit mà $g = 20$ cần.
  Không dùng $g = 0$, tức cộng thẳng hai mã đã làm tròn: khi nhánh O nhỏ hơn
  residual hàng trăm lần, hai lần làm tròn cho sai số tới 1 LSB. Thay đổi này
  đổi số học nên được chấm trên selection rồi gộp vào contract v2.0 (2026-12-14):
  Full64 23,399 (v1.3: 23,412), KV64 32,963 và 16,546 (v1.3: 33,231 và 16,496),
  PIQA 606 (v1.3: 615; mất 34 câu, thêm 25). Đạt cả bốn ngưỡng, nhưng khoảng dư
  PIQA chỉ còn 1 câu. Thay đổi được duyệt với điều kiện đạt mọi gate. Chênh lệch
  PIQA nằm trong mức dao động đã thấy giữa các biến thể chỉ khác cách làm tròn,
  còn PPL tốt hơn.
  Mục khác biệt riêng trong phần 2 của đặc tả được bỏ: khi contract đã gồm mọi
  phép lõi tính, danh sách khác biệt chỉ lặp lại quy tắc rằng mọi thay đổi số
  học phải vào contract trước khi hiện thực.
- **Khối residual có bộ nhân riêng.** Trong O và down, làn xả rảnh phần lớn thời
  gian nên có thể chạy hai lượt cho mỗi mục để căn cả nhánh trái. Phương án này
  bị loại vì tầng lấy mục phải xen lượt, residual cũ phải được đọc đúng lúc với
  hệ số, cần thêm thanh ghi giữ kết quả lượt đầu, và khoảng dịch của làn bị nới
  cho mọi phép. Phần tiết kiệm chỉ là 9 DSP48E2, trong khi còn khoảng 1.700.
- **Tổng bình phương tính khi xả, một bản R192.** Cộng dồn ngay khi ghi residual
  tránh một lượt đọc lại vector chỉ để tính bình phương. Linear chung đặt tile ở
  vòng ngoài và khối token ở vòng trong, nên tổng của một token chỉ xong sau tile
  cuối; vì vậy bảng phải giữ đủ $T$ token. Chia bank theo $t \bmod 9$ khớp với
  làn ở chế độ chung. R192 chỉ cần một token mỗi chu kỳ, tức tối đa 512 chu kỳ
  mỗi lần chạy, nhỏ so với bước nhân gamma.
- **Bảng R192 nạp từ DDR.** Bảng không phụ thuộc model nên có thể là ROM cố định.
  Chọn nạp như bảng RoPE để đổi được bảng khi contract đổi mà không phải tổng
  hợp lại. Công cụ đóng gói đã kiểm từng mã của bảng.
- **Bố trí hệ số.** Gamma của hai RMSNorm và 6 hệ số vô hướng xếp liền từ từ
  6.144, để lại 1.856 từ liền nhau cho FFN. Bốn hệ số căn nhánh được nạp cùng
  thanh ghi hệ số theo head, vì lúc xả O, down đường xả đang đọc bộ đệm hệ số.
  Hai hệ số đổi tổng bình phương được đọc ở điểm chắn, khi đường xả không đọc.
- **Golden không xuất biến nội bộ.** Testbench tính $E$, $S$, $R$, $k$, $Q_t$ và
  $(u, e)$ từ đầu vào của khối bằng hàm tham chiếu. Xuất thêm các biến này làm
  dữ liệu và định dạng golden phức tạp hơn mà không giúp khoanh lỗi tốt hơn.

## FFN, embedding và argmax

- **Mã SiLU nằm trong vùng product.** Lịch "gate tile $j$ cho mọi khối token rồi
  up tile $j$" buộc phải giữ tới $T \times 64$ mã gate. Ghi mã SiLU vào đúng phần
  tử mà tích sẽ chiếm dùng chỗ đã có trong đỉnh 38.304 từ mỗi bank, và dùng lại
  cách đọc qua cổng B của khối residual, nên không thêm bộ nhớ hay đường đọc mới.
  Hai phương án bị loại:
  - FIFO riêng trong khối hậu xử lý: 3.648 mục × 108 bit ở $T = 512$, khoảng
    2 URAM, trong khi URAM chỉ còn khoảng 38 khối.
  - Xen gate và up theo từng khối token: FIFO chỉ cần 64 mục, nhưng phải sửa thứ
    tự tile ở phần 4, và bộ đệm nạp trước phải giữ cùng lúc tile gate và tile up
    cho mọi khối token.
- **Tra SiLU khi xả gate.** Số lần tra như khi xả up. Tra ở gate để
  `mlp.silu_output` nằm sẵn trong bộ nhớ, và lượt xả up chỉ còn một lần đọc.
- **Chờ ghi xong trước mục đầu của up.** Mục ra cuối của gate có thể còn trong bộ
  đệm ra khi mục up cùng phần tử được nhận. Chờ $n_{giu} = 0$ và bộ đệm ra rỗng tốn
  khoảng $D_{PP}$ cộng vài chu kỳ ghi cho mỗi cặp tile. FIFO xả 128 mục hấp thụ
  khoảng chờ nếu còn đủ ngăn. So địa chỉ với các lần ghi đang chờ
  tốn thêm mạch và phải kiểm cả trường hợp ghép mã chưa đủ.
- **Bảng SiLU nạp theo layer.** Khi decode, mỗi token đọc khoảng 136 MB, trong đó
  99% là trọng số. Nạp 8 KiB SiLU mỗi layer chỉ thêm 240 KiB mỗi token (0,18%,
  khoảng 15 µs trên khoảng 8 ms). Nối bảng vào cuối khối hệ số layer để dùng chung
  yêu cầu DMA và trạng thái nửa. Hai nửa tốn 3 BRAM36 tương đương.
  - Giữ cả 30 bảng trên chip cần 45 BRAM36 tương đương, giảm 0,18% lưu lượng.
  - Đặt bảng trong bộ đệm hệ số layer: bộ đệm tăng từ 18 lên 36 BRAM36 và phải
    đổi ánh xạ bank.
- **Đóng gói bảng SiLU.** Hai mã mỗi từ 32 bit, mỗi mã 16 bit như container của
  numerical contract. Ghép sát 12 bit chỉ bớt 2 KiB mỗi layer nhưng cần mạch tách
  mã. Mỗi nửa ghép 9 bit và 3 bit trên hai RAM cùng địa chỉ.
  Cả hai cổng đọc được hai mã bất kỳ hoặc ghi hai địa chỉ kề nhau.
- **Không giữ thêm bảng nào khác trên chip.** Giữ toàn bộ khối hệ số layer
  (khoảng 240 BRAM36) chỉ nhanh hơn khoảng 0,8% khi decode; bảng hệ số LM head
  (khoảng 43 BRAM36) khoảng 0,14%; bảng mũ chỉ chép 313 từ mỗi layer. Tổng dưới 1%
  nhưng tốn khoảng 40% ngân sách BRAM, vì decode bị giới hạn bởi luồng trọng số.
- **Khối FFN có bộ nhân riêng.** Matmul engine tính tích vô hướng. Đưa phép nhân
  từng phần tử lên mảng thì chỉ các PE trên đường chéo cho kết quả có ích, cạnh
  trên chỉ nhận 8 bit trong khi up là S12, và phải thêm một lượt ghi rồi đọc. Cho
  mục up đi qua làn nhân–dịch lần hai thì vừa về số học (tích S24, số dịch 20–27
  nằm trong 18–33), nhưng cần đường đưa mục quay lại đầu đường xả, phá độ trễ cố
  định và cách giữ chỗ ở mục 6.4. Dùng hai làn tính riêng, mỗi làn
  nhận liên tiếp một phần tử mỗi cạnh. Một làn cần chín cạnh, hai
  làn cần năm cạnh nên vừa khoảng nhận sáu cạnh. Từ 18 còn 4 DSP
  dự toán, đổi lại phải giữ vector và căn các cặp về cùng cạnh.
  Giữ chín mã trên giao diện, tránh phát thêm yêu cầu đọc RAM.
- **Khối ghi embedding một làn.** Mỗi token mất 576 chu kỳ: 294.912 chu kỳ ở
  $T = 512$ (khoảng 1 ms, 0,3% thời gian prefill), khoảng 0,02% thời gian decode.
  So với 9 làn, khối không cần bộ chọn 9 byte từ một cửa sổ vắt qua ranh giới từ,
  không cần cây cộng 9 bình phương. Khi nhận từ thứ mười, lưu riêng
  hệ số và bỏ 60 byte đệm mỗi bản ghi, bớt 960 bit cho hai ngăn.
  Như vậy phát được một token mỗi 576 cạnh khi ngăn kế đã đủ.
  Hai ngăn cho phép nạp trước, vẫn có thể phải chờ ở biên trang.
- **Logits một byte mỗi mã, theo ID.** Mã S8 vừa một byte, và RV32I đọc bằng lệnh
  `lb` có mở rộng dấu. Lưu 16 bit mỗi mã (96 KiB) không thêm thông tin. Không thêm
  phần đầu vì token được chọn đã ra ở cổng token, còn thang logits nằm trong bộ
  tham số. Vòng $p$ của LM head chứa đúng ID $192p \ldots 192p + 191$, nên chỉ cần
  gom một vòng. Phương án ghi logits vào bộ đệm activation trước bị loại vì cần
  thêm một vùng 48 KiB và một lượt đọc lại.
- **Hai trường lệnh của logits nằm ở phần 0.** Chúng được định nghĩa cùng các
  trường lệnh khác, không chờ phần 10, vì đường ghi logits đã được đặc tả cùng
  khối argmax.
- **Argmax so cả ID khi hòa.** Một mục xả mang ID $192p + c$, $+64$, $+128$, nên
  thứ tự đến không tăng theo ID. Logits S8 chỉ có 256 giá trị nên hòa thường gặp.

## Lịch thực thi và bộ điều phối

### Lịch và đường găng

- **Giữ tile W qua mọi khối token.** Khi $T=512$, một tile phục vụ 57
  khối token. Đưa vòng khối token ra ngoài mà không giữ được ma trận
  sẽ đọc một tile tới 57 lần. Trật tự ở [mục 7.1](../../design/compute_core/07-lich-thuc-thi.md#71-thứ-tự-và-phụ-thuộc)
  giữ lưu lượng W độc lập với $T$. Đánh đổi là phải giữ activation của cả
  lượt. Vùng product dùng lại chỗ của Q và context nên vẫn vừa ngân sách.
- **Q, K rồi V ở layer thường.** V không đi qua RoPE. Trong khi mảng tính V,
  khối RoPE xử lý K và bộ gom bắt đầu ghi K. Nếu đưa Q xuống cuối, phải
  chờ RoPE xử lý tile Q cuối trước QK. Đưa K và V lên trước cũng không
  giúp phát QK sớm khi Q chưa sẵn sàng. Ngoại lệ layer cuối đã phân tích
  ở mục DMA. Không tách lịch riêng cho decode vì cùng thứ tự dữ liệu và
  chỉ đổi số hàng tham gia.
- **Một bộ đệm điểm.** Cho QK của token kế chạy trước PV đòi giữ thêm
  một hàng điểm, max và nhãn, hoặc có thể gây chờ vòng khi FIFO E đầy.
  Phát QK kế trong lúc chuẩn hóa và ghi PV cũ đã che được một phần
  độ trễ chia mà không thêm BRAM. Chạy O trước khi ghi xong context hoặc
  down trước khi ghi xong tích cần theo dõi vùng đã ghi theo token và
  kênh. Giữ điểm chờ tại đích vì DMA vẫn nạp W trong khoảng đó.
- **Chép hệ số trong tile đầu.** Sau RMSNorm, cổng đọc hệ số đã rảnh.
  Có 576 chu kỳ phát trước khi cần xả tile đầu, trong đó 313 chu kỳ
  đủ phát hết lượt đọc hệ số theo head, residual và bảng mũ. Còn 263
  chu kỳ cho độ trễ đọc và điều khiển. Đợi tới mục xả đầu mới chép sẽ
  để RoPE khởi động muộn, trong khi nó cần đủ $32\cdot18=576$ chu kỳ
  cho một tile liên tục. Chép đồng thời với RMSNorm cần phân xử với gamma.
  Nạp sớm dùng lại một bộ thanh ghi và bảng mũ, không nhân đôi chúng.
- **Ngân sách decode.** Lấy ba vòng O làm mốc để lượng rút ròng ở
  tốc độ đỉnh lớn hơn dung lượng đệm. Với đoạn dừng dài bằng thời
  gian phát ba vòng, còn dự phòng ba khe theo cách đếm ở mục 5.4.5.
  Trong 704 chu kỳ ngoài 1.024 chu kỳ QK và PV, phân nhiều nhất cho
  đuôi K/V vì phải hoàn tất RoPE và ghi KV. Từ cuối K đến cuối V có
  576 chu kỳ phát, gần bằng nhịp xử lý một tile K. Từ lúc phát trái
  bước kết thúc tới lúc ghi cột 63 là 70 chu kỳ với cây một tầng.
  Trong mức 160 sau QK và 224 sau PV, còn lần lượt 90 và 154 chu kỳ
  cho các bước khác, gồm cả căn hàng và lấy kết quả. Các mức
  này là phân bổ để chọn độ trễ RTL. Chưa đo băng thông, timing hay
  điện năng của lõi. Không suy ra mức tăng tốc từ số chu kỳ chồng lấp.

### Điều khiển, diện tích và năng lượng

- **FSM phân cấp và một mô tả kế.** Chuỗi phép cố định, chỉ rẽ nhánh theo
  số token, layer cuối và cờ lệnh. Vi lệnh cần bộ nhớ, bộ giải mã và
  kiểm tra chương trình, trong khi đổi kích thước model đã có bộ đếm.
  Một FSM điều khiển đến từng chu kỳ của PE sẽ phải nhận mọi tín hiệu
  chờ của các bộ cấp và đường xả. Giữ vòng trong tại khối sử dụng giúp
  giảm đường điều khiển dài. Không xếp nhiều mô tả vì chỉ có một mảng
  và DMA tự nhìn trước. Đổi họ model có thể cần sửa FSM.
- **Chờ theo sự kiện.** Nếu đợi mảng báo xong sau mọi phép, phải chờ
  cả đường xả dù phép kế dùng cùng đầu vào. Nếu chỉ dựa vào xung đó
  để đọc lại kết quả, dữ liệu có thể còn trong FIFO. Các cờ ghi cuối
  đủ vì đường xả giữ thứ tự. Trả nửa hệ số ngay sau lần đọc cuối
  giúp nạp sớm mà vẫn chờ tổng bình phương trước RMSNorm.
- **Tắt phần không có việc.** Chỉ cho phép cập nhật thanh ghi điều khiển,
  cổng nhớ và đầu vào của nhánh đang dùng. Dừng toàn khối khi một nguồn
  chậm có thể giữ luôn đường trả phản hồi hoặc mục đang xả. Thêm điều
  khiển dừng cho từng tầng nhân sẽ tăng số tín hiệu cho phép và làm
  khó căn nhãn với dữ liệu. Giữ độ trễ cố định và để đường đang chạy
  đi hết. Cần so số lần bật cổng nhớ và hoạt động chuyển mạch trên cùng
  chuỗi token trước khi kết luận về năng lượng.
- **Không thêm chế độ dừng phần cứng.** Dừng giữa phép cần xử lý cả DMA
  đang đọc trước và các mục chưa ghi đích. Nhiều tensor không tồn tại
  đầy đủ trên chip. Quan sát lúc các mã đi qua trong mô phỏng giữ được
  điểm so với golden mà không thêm bộ nhớ hay đường ghi DDR.

### Nạp model và xử lý lỗi

- **Bảng 4 KiB.** 64 byte đầu và $244\cdot16$ byte bản ghi còn dư
  128 byte. Đọc được trong một yêu cầu nếu căn 4 KiB, tối đa hai nếu
  chỉ căn theo từ. Định dạng biến độ dài buộc đọc phần đầu rồi mới biết
  lượng cần giữ chỗ. Ép căn 4 KiB cho bảng sẽ thu hẹp tập địa chỉ lệnh
  đang cho phép. Bản ghi 16 byte giữ nguyên địa chỉ và chiều dài byte,
  dễ kiểm bằng các từ 32 bit. Đóng gói chặt hơn chỉ tiết kiệm ở lần
  nạp model. Đổi lại, model nhiều layer hơn có thể cần phiên bản mới.
- **Sắp bản ghi theo địa chỉ.** Chỉ cần so đầu vùng với cuối vùng trước
  và đối chiếu với chính bảng. Danh sách theo loại cố định sẽ cần so
  nhiều cặp để kiểm chồng lấp nếu vẫn cho đặt tensor tùy ý. Đổi lại
  cần 244 bit đánh dấu khi nạp. Giữ địa chỉ trang thay cả bản ghi
  giảm phần tra layer xuống 4.560 bit ở cấu hình đích. Dùng một BRAM18
  để tránh bộ chọn lớn từ hàng trăm thanh ghi. Giữ riêng bốn gốc dùng
  chung để embedding không tranh lần tra W. Phiên bản công cụ độc lập
  để sửa công cụ mà vẫn dùng được dữ liệu cùng định dạng.
- **Ranh giới kiểm tra.** Lõi kiểm địa chỉ và cấu trúc khi đọc bảng.
  Quét lại 244 mục ở mỗi lệnh bật logits chỉ để kiểm vùng do phần mềm
  cấp phát sẽ thêm lượt đọc và tranh cổng tra. Phần mềm phải bảo đảm
  vùng này riêng biệt. Đọc lại mọi byte W và bảng tra để kiểm trong
  lõi cũng tăng lưu lượng, nên giữ các kiểm tra đó ở công cụ đóng gói.
- **Trả token sau phản hồi cuối.** Nếu đưa token ra ngay lúc argmax xong,
  lỗi ghi logits muộn có thể tới sau khi bên ngoài đã nhận token và
  không thể thu hồi nó. Giữ ID trong thanh ghi argmax chỉ kéo dài đoạn
  cuối khi DMA còn việc. Phản hồi vẫn được nhận dù bên nhận token chậm.
  Khi có lỗi, giữ giao dịch đã cam kết để tránh mất nhịp trên cổng ngoài.
  Bỏ hiệu lực phần KV mới bằng độ dài tiền tố rẻ hơn sao chép hoặc xóa
  KV. Không cần giữ hai bộ tham số toàn cục để quay lui vì nạp model
  mới chỉ hợp lệ với tiền tố rỗng.

## Giao diện và giữ chỗ (phần 9)

### Độ trễ cố định và chỗ chờ

- **Bắt tay ở biên có thể chờ.** Truyền `ready` qua mọi tầng nhân,
  dịch và chọn bank tạo đường điều khiển ngược dài. Đặt FIFO ở từng
  tầng lại nhân số thanh ghi dữ liệu và bit điều khiển. Chọn giữ
  chỗ trước khi phát, căn dữ liệu theo độ trễ đã biết và chỉ đệm
  tại biên mà thời gian nhận thay đổi. Chỉ truyền `valid` trên toàn
  lõi sẽ làm mất dữ liệu khi DMA hoặc đường ghi chậm.
- **Dành hai nguồn cùng cạnh.** Nếu lấy W trước khi có activation,
  phải giữ tới 1.536 bit cho mỗi bước chờ và theo dõi hai chỉ số
  độc lập. Căn theo nguồn chậm nhất cần thanh ghi trễ trên đường
  nhanh, đổi lại không cần hàng đợi ghép cặp hay so nhãn từng tích.
  Trễ địa chỉ W tách thay cho trễ thêm dữ liệu 512 bit lần thứ hai.
  Phải tính cả thời gian căn khi đổi hàng và kiểm lại ngân sách
  chuyển phép sau khi chọn độ trễ đọc thật.
- **Giữ mốc token thực.** Suy token từ hàng PE làm mất vị trí khi
  dãy chỉ có token cuối. Với 455 trong 511 độ dài prefill từ 2 đến
  512, $(T-1)\bmod9$ khác 0. Ngay cả khi số dư bằng 0 vẫn phải chọn
  đúng khối $\lfloor(T-1)/9\rfloor$. Khởi tạo bộ đếm xoay và địa
  chỉ hiện có tránh chép riêng vector cuối hay thêm bộ chọn sau bộ
  xoay. RMSNorm ghi về làn gốc để giữ nguyên bố trí.
- **Mô tả và nhãn riêng.** Chép nguyên mô tả theo từng cột mang cả
  cận vòng lặp đã dùng xong. Dùng trạng thái hiện tại của điều phối
  lại sai khi phép mới đã phát còn phép cũ đang xả. Mã phép 4 bit
  dùng chung với vị trí lỗi. Một trường 8 bit đủ cho mọi chỉ số do
  ba loại tile, vòng và khối key loại trừ nhau. Giữ riêng bit chế độ
  để không phải suy lại từ layer, loại phép và độ dài lượt.

### Bộ nhớ xả và nhịp nhận

Với 128 mục, lưu mọi trường cần $128(288+9+6+1+27)=42.368$ bit.
Lưu nhãn và mặt nạ mỗi tile một lần, sinh cột và dấu cuối từ bộ đếm
lấy, giữ S30 cho từng làn cần $128\cdot270+2(27+9)=34.632$ bit.
Bớt 7.736 bit logic, gồm 2.304 bit nhờ thu hẹp. Không tính thanh ghi
đầu và điều khiển. Vẫn cần bốn BRAM36 vì phải cấp 270 bit mỗi cạnh.
FIFO ra 32 mục dùng LUTRAM cho 186 bit mỗi mục.

Giữ mặc định 128 mục. Một ngăn 64 mục chưa được trả khi QK cần ngăn
thứ hai. Với hai ngăn và không bị chặn, điều kiện dùng lại là
$H+D+69\le128$. Chỉ thử 256 hoặc 512 khi đo thấy `wait_drn` đáng kể.
Cùng bốn BRAM còn đủ chiều sâu nhưng phải tăng nhãn và kiểm lại con
trỏ, khoảng chờ và hủy. Thêm ngăn không sửa được lịch phát sai.

- **Đặt lịch nhận từ đầu pipeline.** Nếu đợi tới đầu ra bão hòa mới
  kiểm thanh ghi cặp, cổng B hay ngăn logits, các mục trên đường
  không thể dừng. Dịch thời điểm đặt chỗ về trước cùng một khoảng
  giữ nguyên khoảng cách 18 và 6 chu kỳ. Chặn đầu up tới khi gate
  ghi hết tránh thêm đường chuyển tiếp theo từng bank.
- **Tính chỗ trước cạnh.** Dùng lại chỗ ngay cạnh trả có thể giảm
  một mục, nhưng nối tín hiệu nhận của đích ngược về quyết định lấy.
  Với FIFO 32 mục và độ trễ 32, đến cạnh 32 vẫn chưa thấy chỗ trống
  dù QK sắp trả mục đầu. PV còn cần một cạnh chuyển từ FIFO tới đích.
  Chọn giới hạn 31 và 30 tương ứng để giữ nhịp một mục mỗi chu kỳ
  khi đích theo kịp. Nếu RTL cần nhiều tầng hơn để đạt xung nhịp,
  tăng độ sâu theo công thức mục 9.6.2 rồi kiểm lại ngân sách.
- **Giữ thứ tự.** Chỉ chờ đường cũ hết khi đường mới ngắn hơn hoặc
  có phụ thuộc ghi. Đợi sau mọi phép làm mất chồng lấp. Cho vượt
  tự do cần phân xử nhiều kết quả cùng cạnh và bộ sắp lại thứ tự.

## Quan sát và đo hiệu năng (phần 10)

- **So theo tọa độ.** Chỉ so token có thể bỏ qua sai mã chưa đổi
  argmax. So từng chu kỳ với một lịch cố định làm thất bại cả khi
  DDR chỉ thay đổi thời gian trả. Tập tọa độ độc lập phát hiện được
  cả mẫu thiếu và mẫu trùng, kể cả qua chuyển vị, ghi đè gate và
  gộp phép. Quan sát thêm tại cache và DDR tách lỗi tính khỏi lỗi
  địa chỉ. Không thêm bộ lưu vết trên chip vì các mã đã có trên
  đường tính và việc xuất chúng sẽ làm thay đổi lưu lượng cần đo.
- **Hai cách nhìn thời gian.** Các pha loại trừ nhau cho phép cộng
  lại đúng thời gian lượt. Bộ đếm sự kiện giữ riêng phần chạy song
  song. Dùng bước sắp phát để tính cho mảng có thể quy nhầm thời
  gian cho phép kế. Đếm đồng thời mọi nguyên nhân chờ lại làm tổng
  vượt thời gian dừng. Ưu tiên điều kiện nội bộ trước thiếu W để
  không quy cho DDR chu kỳ mà có thêm W vẫn chưa phát được.
- **Đo tại biên lõi.** Đếm yêu cầu thay vì dữ liệu sẽ tính cả phần
  chưa chuyển khi gặp lỗi. Cổng không chuyển dữ liệu có thể do hết
  việc, đệm đầy hoặc đang chờ trả. Tách khoảng trống khi còn yêu cầu,
  chặn do thiếu khe và chờ W để phân biệt các trường hợp. Muốn kết
  luận DRAM rảnh thực sự cần số liệu từ bộ điều khiển ngoài lõi.
- **U32 bão hòa.** Ở 300 MHz, bộ đếm chu kỳ tới giới hạn sau khoảng
  14,32 giây. Lõi cho phép chờ vô hạn nên không có độ rộng hữu hạn
  nào loại trừ tràn. U64 tăng chiều rộng bộ cộng và đường đọc, quay
  vòng âm thầm có thể tạo thời gian ngắn giả. Cờ chung tiết kiệm
  trạng thái với đánh đổi phải loại cả lượt khi có tràn.
- **Một bảng BRAM.** 330 ô cần 10.560 bit nếu giữ độc lập. Chỉ 11
  tổng của layer hiện hành cần cập nhật thường xuyên. Ghi khi đổi
  pha tránh đọc, sửa và ghi BRAM ở mọi chu kỳ QK/PV. Mặt nạ hiệu
  lực tránh quét xóa trước mỗi lượt. Đọc một chỉ số lúc rỗi hoặc
  lỗi tránh nhân đôi bảng để đọc đồng thời. Phần vỏ phải đọc xong
  trước lệnh mới. Đếm chuyển bit trên toàn bộ đường rộng bằng RTL
  sẽ tự tăng hoạt động và tải dây, nên để testbench thu thập.

## Quyết định sau rà soát ngày 2026-12-15

Áp dụng cho bản sửa của [đặc tả](../../design/compute_core/README.md).
Giữ số học v2.0, định dạng model trong DDR và các giả định S1–S6.
Không thêm chân ở biên lõi. Các quy tắc trao đổi với phần vỏ dưới đây
là điều kiện ghép lõi cần kiểm lại khi tích hợp. Việc duyệt S1–S6
không thay cho phép kiểm đó. Mã P0, P1, P2 để tra lại đợt rà soát
trên nền `0a34fe8`. Mỗi quyết định dưới đây có thể đọc độc lập.

### Lệnh, bộ nhớ và hủy

- **P0.2, P1.4.** [Phần 0](../../design/compute_core/00-ranh-gioi.md#023-cổng-token)
  dùng `st_err` làm mốc bỏ token đang chờ. Phần vỏ không thấy `kill`
  nội bộ, còn `tok_in_ready=0` cũng có thể do thiếu chỗ. Chờ tới khi
  thấy lỗi rồi bỏ cả token chưa chuyển tránh kẹt nếu xóa lỗi ngay cạnh
  đầu. Tính các bắt tay ngoài ở cạnh lỗi cho lượt cũ. Với bộ nhớ,
  yêu cầu đã đưa ra vẫn ràng buộc hai bên. Trả đọc từ cạnh sau nhận
  địa chỉ và trả ghi từ cạnh sau khi đủ địa chỉ và dữ liệu giúp dùng
  FIFO yêu cầu đồng bộ, không phải chuyển tắt metadata trên cùng cạnh.
- **P1.3.** [DMA](../../design/compute_core/05-dma.md#52-các-luồng)
  chốt lựa chọn trước khi phát, phân biệt giữ chỗ và đã được nhận.
  Chấp nhận thêm một cạnh giữa hai yêu cầu để tách phân xử khỏi
  `ready`. Một burst W dài 64 nhịp nên không cần chọn lại cùng cạnh.
  Khi lỗi, không tạo cam kết mới, vẫn đếm các nhịp đang chuyển và
  phải nhận phản hồi. Hai bit xong địa chỉ và dữ liệu xử lý được cả
  hai thứ tự. Giữ ngăn logits tới byte cuối, giữ địa chỉ tới phản hồi
  vì lỗi có thể đến sau khi tái sử dụng ngăn. Mỗi vòng 192 byte
  chia hết cho cả ba độ rộng cổng, không ghi đệm (P2.6).
- **P1.5.** DMA quản lý cả địa chỉ và chỗ trống của W. `w_take` đánh
  dấu một bước duy nhất. Khi tách, trừ cả ba luồng ngay để không cấp
  trùng nhưng trả khe theo lần đọc vật lý của nhóm 2 để không ghi đè.
  Khi chung, tách số từ mới và số từ giữ qua lần đọc lại. Giữ `repeat`
  cả lượt đọc lại, chỉ quay về đầu tile tại biên. Phép cộng trước
  modulo 3.072 cần tới 4.607 nên dùng 13 bit. Các bộ đếm cập nhật
  theo tổng biến thiên vì có thể vừa thêm vừa trả.
- **P1.6, P2.5, P2.7.** Chốt đích cùng dữ liệu đã ghép. Đầu hàng
  yêu cầu có thể đổi ngay khi nhận `last` trong khi bộ xả còn 16
  từ con. Giữ thông tin tới từ con cuối, kể cả khi tăng độ sâu FIFO.
  Từ vắt qua biên trang chỉ chiếm một chỗ. Bộ đếm mô tả ở điều phối
  tăng theo `desc_valid` nên bỏ dây chỉ số 10 bit. Toàn cục giữ vị
  trí tuyệt đối để không dịch bảng sau lỗ đệm. Trong 3.072 vị trí có
  $32+257+1.024+193+576+2=2.084$ từ cần ghi, 158 lỗ trong 2.242
  vị trí đầu và 830 từ đuôi. Vẫn phải nhận và kiểm lỗi tới cuối.
  Tương tự, ngăn embedding dành cho một ID xuyên cả hai đoạn.
- **P0.1, P2.3.** [Nửa hệ số và SiLU](../../design/compute_core/05-dma.md#55-hệ-số-layer-và-prefetch-layer-0)
  có cùng vòng đời. Chỉ yêu cầu đầu cần nửa trống, mọi lần ghi cần
  nửa đang nạp. Mở đọc sau khi ghi cặp SiLU cuối để không lẫn hai
  layer. Dùng lại trạng thái và số layer của nửa 0 khi nhận lệnh
  hợp lệ, bỏ cờ giữ riêng vốn có thể lệch khi hủy. Không dùng mốc
  6.144 để phân loại toàn bộ bảng vì hai bảng đầu đã ở 5.760 và 5.824.

### Thời điểm và quyền sở hữu dữ liệu

- **P0.4.** [RoPE](../../design/compute_core/06-hau-xu-ly.md#695-nhận-entry-lịch-phát-và-entry-ra)
  dùng chung N1 cho tích pha và $P_0$. Nếu $P_0$ trễ 5 cạnh, làn 7
  của cặp trước dùng N1 ở cạnh 19 và làn 8 ở 21. Nhận cặp kế tại 19
  làm trùng cả hai cạnh. Giữ cùng pha cho mọi lần nhận lẻ, kể cả
  qua Q và K. Nếu bị chặn tới cạnh 19 thì đợi 20. Phí nhiều nhất một
  cạnh khi mở lại, giữ nhịp 18 khi liên tục, tránh thêm một DSP hoặc
  hàng đợi phân xử. Bit dự báo ở đầu đường và thanh ghi chẵn thật ở
  cuối đường có thể khác nhau trong $P$ cạnh nên giữ cả hai.
- **P1.1, P1.2, P1.11.** [Mốc thời gian OS-G](../../design/compute_core/04-matmul-os-g.md#445-đổi-phép-và-đổi-chế-độ)
  tách cạnh dành $n$ và cạnh nạp gốc $f=n+H$. Độ lệch nhóm $g$
  cộng nắn lệch $2-g$ luôn bằng 2. Không cộng hai trường hợp xấu
  nhất của hai nhóm khác nhau. Viết cột cuối tại $f+D+66$, đổi hàng
  từ cạnh kế. `011` phải đi hết đường vì nó chép P dù không có tích.
  `000` giữ P. Khi hủy chỉ cần xóa hiệu lực ở mọi tầng, kể cả đường
  trễ và trường hợp tổ hợp. Tích đầu ghi đè P cũ nên không cần reset
  dữ liệu DSP. Cấu hình thanh ghi cascade khớp AREG và BREG, đưa
  carry không dùng về 0 để mô hình tương đương phép cộng đã chọn
  theo [AMD UG579](https://docs.amd.com/api/khub/documents/pTysoma4TYgNH95BrY1Sbw/content#page=30).
- **P0.5, P1.7, P2.1, P2.13.** [Phạm vi token](../../design/compute_core/04-matmul-os-g.md#486-layer-cuối-khi-prefill)
  dùng $C$ của phép và vị trí thật. Với $T=512$, token 511 ở làn 7
  khối 56 của norm nhưng ở hàng 0, 3, 6 của Q tách. Giữ `row_en`
  và `split` dưới dạng dây giải mã chung. Mặt nạ kết quả còn phải
  loại làn lẻ. Không thêm trường nguồn và số khối vào mô tả.
  Dùng 9 bit cho `span` vì mô tả lớn nhất mang 256 vòng LM. Số tile
  thô 768 vẫn tính trên 10 bit trước khi chia nhóm.
  QK đi bộ đệm điểm, LM đi argmax. Bỏ `mm_done` và bit cuối mô tả
  vì vào FIFO chưa xác nhận ghi và cũng không mở lần nhận kế.
  Bộ chọn đích còn giữ nhãn khi bắt tay nên nhận diện được phép hoàn
  tất dù điều phối đã chuyển bước. `emb` lấy số token từ `start`.
- **P1.7, P1.9, P2.15.** RMSNorm tự kiểm nửa hệ số vì nhận được
  trạng thái từ DMA. Điều phối giữ xác nhận residual và tổng riêng.
  Giữ hai bit nhận cho `copy` và `mm` để hai đích tiến độc lập.
  Chờ FIFO rỗng hoàn toàn trước chép có thể khóa chính mục mới đang
  chờ hệ số. Bảng tổng tự đọc–cộng–ghi. `replace` phân biệt bắt đầu
  token với tích lũy vào ô cũ. `last` đi tới lần ghi thật để xác nhận.
  Embedding lấy bình phương tại lúc tạo mã, gồm cả byte 575, tránh
  cộng lại nếu đích ghi chậm. Dùng chung đường báo xong tổng vì EMB
  và RUN loại trừ nhau.
- **P1.8, P1.10.** Mỗi chiều ghi một lần ở cạnh bắt tay nhờ ánh xạ
  bank mới. Giữ một bit cho chiều đầu của Q hoặc K vì lần hai vẫn
  có thể bị chặn. Các bank KV nhận đồng thời. K có thể cần 128 lần
  ghi, V có thể theo sau chỉ khoảng 64 lần nhận. Không dùng thời gian
  phát 576 bước của mảng làm khoảng cách giữa hai lần đầy. Mỗi bank
  xả nửa đầy cũ nhất độc lập. Hai cờ K và V cuối phân biệt hết việc
  với lúc bộ gom còn trống trước khi nhận dữ liệu.
- **P1.11.** [Bảng giới hạn pipeline](../../design/compute_core/09-giao-dien-noi-bo.md#962-thời-điểm-giải-phóng-chỗ)
  phân biệt số cạnh thực của từng đường với ngân sách của cả lịch.
  Khi FIFO đã ghi còn cần một cạnh để lấy và một cạnh để tái cấp.
  Đường chỉ trả chỗ cần ít hơn một cạnh. Độ trễ của các khối dựa trên
  số tầng thật sau tổng hợp để tránh chốt một cấu hình chưa biết timing.
  Chờ đích chỉ dừng nhận mới. Riêng PV phải lấy E trước khi có kết
  quả chia vì FIFO E có thể đầy trước khi tính được mẫu số.

### Chi phí và tính đúng của số học

| Lựa chọn | Cơ sở và điều còn phải đo |
|---|---|
| Dùng bit parity làm dữ liệu BRAM (P0.3) | Một hàng điểm cần 72 bit và FIFO cần 270 bit. Bỏ parity sẽ mất head cuối hoặc cần thêm khối. Ghi trọn từ BRAM, tắt ECC. Giữ từng byte 64 bit dữ liệu URAM ghi độc lập để bảo vệ KV tiền tố và các ô cạnh nhau. Xem [cấu hình RAM của AMD](https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Block-RAM-Library-Primitives) và [byte write enable](https://docs.amd.com/r/en-US/ug573-ultrascale-memory-resources/Byte-Write-Enable-Function). |
| W và SiLU | W cần $\lceil512/36\rceil=15$ khối mỗi làn, bỏ bộ chọn hai hàng 512 bit và bớt ba BRAM36. SiLU ghép BRAM36 và BRAM18 mỗi nửa, bớt một BRAM36 tương đương. Tổng từ 82 xuống 78. Giữ 282 URAM. Kiểm hai cổng, ánh xạ bit, độ trễ, vị trí hai BRAM18 và đường địa chỉ sau đặt mạch. |
| R192 | Hai nút kề khác tính chẵn lẻ nên một bản 2.702 bit đủ thay hai bản 5.404 bit. Đổi thứ tự hai đầu ra theo bit thấp của chỉ số. Không đổi dữ liệu nạp, không làm tròn riêng phần hiệu. |
| Cây S12 và xả S30 | Giữ S12 tới lá giảm tối đa $9\cdot8\cdot6=432$ FF dữ liệu, cần kiểm tải bit dấu. Cận lớn nhất $402.653.184<2^{29}$ cho phép giảm 1.152 FF và bit chọn ở PE, 18 FF nắn lệch. FIFO, cổng `drn_data` và đầu vào nhân–dịch cùng dùng 9 làn S30 (270 bit). P vẫn đủ 48 bit. Công cụ có thể đã loại một phần bit lặp. |
| CE chuỗi xả | Một lần nạp và 63 lần dịch dùng 11,11% cửa sổ 576 cạnh hoặc 4,17% cửa sổ 1.536 cạnh. Giá trị cũ được giữ ngoài cửa sổ này. Không ngắt xả khi thiếu W. Cần đo hoạt động chuyển mạch và tải CE để biết tác động đến công suất. |
| FFN | Hai làn tính hết chín phần tử kể cả mặt nạ thưa. Ước tính tổng DSP từ 677 xuống 663. Kiểm chi phí thanh ghi giữ dữ liệu, bộ chọn và độ trễ ghép cùng nhịp nhận 1/6 trước khi kết luận về diện tích. |

- **P1.12, P2.8, P2.9.** Giữ đầy đủ tích và phần làm tròn. Cắt bit
  cố định trước RNE sẽ làm mất khả năng phân biệt 5 và 7 khi dịch 2.
  Dùng S7 cho từ hệ số, U4 cho $s-18$ ở làn xả, U5 cho $k$ thật
  của PV. Bỏ cổng số dịch cố định để tránh vector rộng 0 bit.
  Mở rộng trước dịch và nhân để không mất dấu. Giữ sàn khi số mũ
  âm và giữ bit 18 trước chặn $w$. Mã chuẩn hóa loại trừ hệ số 0.
  Khi dữ liệu sai, dùng giá trị thay thế hữu hạn cho tìm bit cao
  và chia, bảo đảm không ảnh hưởng tiến triển. Lỗi số học với dữ liệu
  đúng phải lộ trong mô phỏng, B6 không có lỗi số học lúc chạy.
- $R$ sau căn nhánh phải có độ lớn tối đa $32.768\cdot65.535/64
  =33.553.920$, vừa S26. Nhánh trái vẫn cần S31, cộng trên S32,
  sau RNE 8 bit còn tối đa 4.325.310, vừa S24. Embedding sau dịch
  nằm trong $[-256,254]$, vừa S9. FFN sau dịch có độ lớn tối đa
  $2^{22}\cdot65.535/2^{20}=262.140$, vừa S19. Vẫn giữ tích đầu S24
  vì hai mã −2.048 cho $2^{22}$. LUT thực có cực tiểu −156 nên thử
  cực trị đó bằng kích thích tổng hợp ở bộ nhân.
- Với PV, kiểm hết $S$ cho độ lớn $U$ tối đa 524.164. Dùng cận
  65.535 cho $M$, không phụ thuộc giá trị lớn nhất 65.534 của model.
  S20 của $U$ và S39 của tích FFN bảo toàn mã S21 và S40 khi mở
  dấu. Không thay cổng golden hay thứ tự các điểm làm tròn.

### Đo, kiểm chứng và cách tra tài liệu

- **P1.13, P2.10, P2.11.** Giữ `cmd_state` tách biệt pha đếm.
  Mã nguyên nhân bằng chỉ số bộ đếm, ưu tiên điều kiện ngăn phát
  kể cả khi có đủ W. Chỉ ghi BRAM khi đã biết pha đổi hoặc kết thúc.
  Cạnh nhận mô tả thuộc pha mới, cạnh hoàn tất hoặc hủy thuộc pha
  hiện hành. Ưu tiên hủy giải quyết trường hợp trùng cạnh mà vẫn
  chỉ cần một cổng ghi. Testbench theo dõi riêng từng chỉ số chín
  head vào và ra bộ chia để bắt đảo thứ tự. Kiểm thêm trạng thái
  khởi tạo vì [Verilator chủ yếu mô phỏng hai trạng thái](https://verilator.org/guide/latest/languages.html#unknown-states).
- **P2.2, P2.4, P2.12, P2.14.** Giữ một nguồn quy tắc cho mỗi nội
  dung. Phần 1 phân biệt cận lấy từ model và hình học phần cứng,
  tránh sinh bộ nhân địa chỉ tổng quát. Phần 3 giữ bố trí và đỉnh
  truyền, kể cả up dùng 2 hoặc 6 từ. Phần 6 giữ phép tính và ca
  biên. Phần 7 giữ thời gian sống của tensor. Phần 9 giữ dây và
  độ trễ. Phần 10 giữ tên, tọa độ golden và mã thống kê. Sửa hình
  theo cùng thứ tự sự kiện và dùng thuật ngữ ngăn theo từng bộ đệm.
- **S2 và B0.** Nếu nhận tám burst ở cạnh 0 tới 14, từ đầu burst 8
  phải qua ít nhất $30+7\cdot64-14=464$ cạnh chờ. Tách thời gian
  chờ cấp yêu cầu khỏi độ trễ sau bắt tay. Với ca S2, hạn chế nhịp
  nhận ở mô hình nhớ để đạt độ trễ đã duyệt. Khi ép nghẽn, vẫn kiểm
  đúng mã và thu hồi. Đo `busy` cho decode dùng lại model và layer 0,
  tắt logits, không chặn token. B0 là mục tiêu, không phải timeout.
  Prefill báo riêng. Giữ các mốc nạp lại và bật logits để truy ra
  lưu lượng tăng thêm.
- **Đánh giá PPA.** So các cấu hình cùng FPGA, ràng buộc, seed,
  lịch chờ và chuỗi token. Đo riêng ảnh hưởng của ánh xạ bank và
  của hai làn FFN, mỗi lần chỉ đổi một lựa chọn. Kiểm mã và số lần
  truy cập trước khi so
  WNS, TNS, LUT, FF, DSP, RAM, `busy`, `wait_drn`, `drn_block`,
  `wait_w`, `w_full`, chuyển mạch và năng lượng mỗi token. Chưa có
  RTL tích hợp hoặc kết quả đặt mạch trên VCU118 cho bản sửa này.
  Các chênh lệch so với cách bố trí trước chỉ là dự toán, không dùng
  làm kết luận so sánh kiến trúc theo D08.
