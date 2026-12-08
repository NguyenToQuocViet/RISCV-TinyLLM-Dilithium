---
title: "Kế hoạch viết phần 4 (matmul engine OS-G) cho đoạn 1: matmul engine cho mọi phép"
date: 2026-12-04
---

# Mục đích

Ghi chú này chia việc viết [phần 4 của đặc tả](../design/compute_core/04-matmul-os-g.md)
trong đoạn 1 của bước 3 thành các đợt. Mỗi đợt gồm các quyết định ràng buộc lẫn
nhau, được chốt và viết cùng nhau. Đây là kế hoạch làm việc, không phải đặc tả:
số liệu ở đây là ước tính hoặc kết quả kiểm tra nhanh, phải được kiểm tra lại
khi đưa vào đặc tả.

Danh sách các đoạn của bước 3 và lý do gộp mọi phép nhân ma trận vào đoạn 1 nằm
ở [sườn đặc tả](compute_core_spec_outline.md#thứ-tự-làm-các-phần). Đoạn 1 đi qua
phần 4 trước, rồi phần 3, rồi phần 6 và mục 7.2.

Phạm vi đoạn 1 ở phần 4: Linear (Q/K/V/O, gate/up/down), LM head, QK và PV, ở cả
prefill và decode. Phần phụ thuộc hàm phi tuyến chỉ được chừa chỗ, chưa chốt.

# Khung mục của phần 4

Khung mục cố định. Mục chưa tới đợt giữ dòng `> **Mở:**`, ghi rõ đợt hoặc đoạn
sẽ điền. Phần 4 chỉ chốt khi cả năm đoạn đã đi qua và không còn dòng `Mở` nào.

| Mục | Đoạn 1 điền ở | Giữ chỗ cho đoạn sau |
|---|---|---|
| 4.0 Ý chính | Đợt 6 | Cập nhật khi chốt cả phần |
| 4.1 Kích thước và tham số | Đợt 1 (xong) | — |
| 4.2 Cấu trúc mảng | Đợt 1 (xong); vai trò hàng khi prefill attention và chế độ LM head ở đợt 2b, 2a | — |
| 4.3 PE | Đợt 3 | Xác nhận độ rộng cổng activation khi chọn P12 hay $E$ (Attention) |
| 4.4 Truyền dữ liệu và cách dừng | Đợt 3, gồm chuyển giữa Linear và attention | — |
| 4.5 Bộ cấp cạnh trái | Đợt 4: A12, Q, chỗ cho $E$ hoặc P12 | Chọn $E$ hay P12 (Attention); RMSNorm trên đường cấp nếu gộp (RMSNorm và residual) |
| 4.6 Bộ cấp cạnh trên | Đợt 4: bộ đệm nạp trước và KV cache | Layout KV cache (Attention, ở phần 3) |
| 4.7 Xả kết quả | Đợt 5: Linear, LM head, QK, PV | Hệ số theo hàng $1/S$ hay P12 (Attention); gate và up theo cặp (FFN); argmax khi xả (Embedding và argmax) |
| 4.8.1 Linear | Đợt 2a | Thứ tự tile gate và up nếu xả theo cặp (FFN) |
| 4.8.2 QK, 4.8.3 PV | Đợt 2b | — |
| 4.8.4 LM head | Đợt 2a | — |
| 4.8.5 Chọn chế độ theo $T$ | Đợt 2a (Linear), 2b (attention) | — |
| 4.9 Số chu kỳ và throughput | Đợt 6, mọi phép | — |
| 4.10 Mặt tiếp giáp | Đợt 6, gồm KV cache | — |

: Khung mục phần 4 và nơi điền.

Các dòng `Mở` hiện có trong phần 4 còn ghi tên đoạn theo cách chia cũ (ví dụ
"đoạn Attention" cho ánh xạ QK, PV). Chúng được sửa theo bảng trên khi viết các
đợt 2–5.

Ràng buộc đoạn 1 phải tôn trọng để các đoạn sau không phải sửa:

- Cổng activation của PE rộng ít nhất 13 bit signed, vì P12 là unsigned 12 bit
  (đợt 3).
- Số phần tử xả mỗi chu kỳ đủ cho QK (đợt 5).
- Đường xả có chỗ cho hệ số theo hàng và cho argmax (đợt 5).
- Bộ cấp cạnh trái có chỗ cho nguồn $E$ hoặc P12 (đợt 4).

# Các đợt

| Đợt | Nội dung | Mục điền | Phụ thuộc | Trạng thái |
|---|---|---|---|---|
| 1 | Kích thước mảng | 4.1, 4.2 | Phần 0, phần 1 | Xong 2026-12-03 |
| 2a | Ánh xạ Linear và LM head | 4.8.1, 4.8.4, 4.8.5 | Đợt 1 | Xong 2026-12-08 |
| 2b | Ánh xạ QK và PV | 4.8.2, 4.8.3, 4.8.5, vai trò hàng ở 4.2.2 | Đợt 1 | Xong 2026-12-08 (cách B) |
| 3 | PE, truyền dữ liệu và cách dừng | 4.3, 4.4 | Đợt 2a, 2b | Xong 2026-12-08 (phát chung, `A_TREE_LAT` = 1 theo timing) |
| 4 | Bộ cấp cạnh trái và cạnh trên | 4.5, 4.6 | Đợt 2a, 2b, 3 | Xong 2026-12-08 (bỏ quantize A12 khi cấp theo contract v1.1) |
| 5 | Xả kết quả | 4.7 | Đợt 2a, 2b, 3 | Xong 2026-12-08 (xả theo cột) |
| 6 | Tổng hợp | 4.0, 4.9, 4.10 | Đợt 1–5 | Xong 2026-12-08 |

: Tóm tắt các đợt.

Người dùng chốt cách B cho prefill attention và xả theo cột (2026-12-05), rồi
yêu cầu viết trọn phần 4 của đoạn 1. Các lựa chọn còn lại của đợt 2a–6 do agent
đề xuất và viết thẳng vào phần 4; người dùng đã rà và chấp nhận (2026-12-08).
Phần 4 vẫn ở trạng thái nháp vì còn 4 dòng `Mở` thuộc các đoạn sau (P12 hay $E$,
RMSNorm trên đường cấp, mã hóa `drn_tag`, thứ tự tile gate/up):

- Activation phát chung tới 64 cột qua cây thanh ghi; trọng số phát chung trong
  nhóm; các nhóm lệch 1 chu kỳ (4.4). Người dùng chốt phát chung sau khi RTL đại
  diện đạt 400 MHz trên XCKU5P với cây một tầng
  ([exp_osg_timing](../../rtl/exp_osg_timing/README.md)).
- Dừng bằng chu kỳ trống (`acc = 0`), không có clock enable chung; 3 nhóm chạy
  cùng chỉ số $k$ ở chế độ tách (4.4.4).
- Mã điều khiển `acc`, `first`, `cap`; chu kỳ kết thúc ở cuối mỗi phép (4.3.2).
- Chuỗi xả đẩy về cột 0 mỗi chu kỳ, không dừng giữa tile; FIFO xả 128 mục; tile
  mới có `cap = 1` cách ít nhất 64 chu kỳ và cần 64 mục trống (4.7).
- Chế độ tách cho Linear khi $T \le 3$ (hàng $r < T$), chế độ chung khi
  $T \ge 4$ (4.8.5); mỗi vòng chỉ chứa tile của một Linear (4.8.1).
- Thứ tự kênh vào của O là $k' = 9d + h$ (4.8.1); cột key không hợp lệ được đưa
  0 ở bộ cấp cạnh trên (4.6.2).

## Đợt 1. Kích thước mảng

Đã chốt và viết vào mục 4.1, 4.2; phần 0 (B0, S4) và phần 1 (mục 1.3.1, 1.4.2)
đã sửa theo.

- $N = d_h = 64$, $G = n_{kv} = 3$, $R = n_h / n_{kv} = 3$, $M = 9$; 576 DSP.
- Hai chế độ: chung (một luồng trọng số cho cả mảng) và tách (mỗi nhóm một
  luồng). Linear khi decode tắt hàng 1 và 2 của mỗi nhóm.
- Prefill $T = 512$ ước tính 344 ms ở 300 MHz; decode vẫn bị DDR giới hạn.

## Đợt 2a. Ánh xạ Linear và LM head

**Cần chốt:**

- Thứ tự vòng lặp prefill. Đề xuất: tile đầu ra ở ngoài, khối 9 token ở trong;
  tile W giữ trên chip và dùng lại $\lceil T/9 \rceil$ lần (B2 ở phần 0: mỗi
  trọng số chỉ đọc một lần cho mỗi layer).
- Decode: 3 nhóm chạy đồng bộ theo kênh vào $k$ hay không; cách gán tile cho
  nhóm; có cho các nhóm làm tile của các Linear khác nhau trong một lượt không
  (gate và up cùng lượt có lợi cho đoạn FFN).
- Tile lẻ khi $T$ không chia hết cho 9.
- LM head: chế độ tách, cả khi prefill (chỉ token cuối).
- Ngưỡng $T$ chọn chế độ. Ứng viên: $T \le 3$ chạy chế độ tách với $T$ hàng mỗi
  nhóm.

**Số liệu để quyết** (ước tính, 300 MHz):

- Đọc lại W cho mỗi khối token thay vì giữ tile: $\lceil 512/9 \rceil = 57$
  lượt × 106,17 MB, vượt xa thời gian tính. Giữ tile thì chỉ đọc 106 MB.
- Tile W: $64 \times 576$ = 36 KiB; down $64 \times 1536$ = 96 KiB. Giữ một tile
  down và nạp trước tile kế cần 192 KiB, vừa bộ đệm nạp trước 256 KiB.
- Prefill bị DDR giới hạn khi $\lceil T/9 \rceil \cdot K < 64K / B$, tức khoảng
  $T \lesssim 10$–13 token.
- Số tile mỗi layer khi decode: Q 9, K 3, V 3, O 9, gate 24, up 24, down 9; đều
  chia hết cho 3, nên chia riêng từng Linear cũng đủ 27 lượt, không nhóm nào
  ngồi không.
- LM head: 768 tile, 256 lượt; bị DDR giới hạn (28,3 MB mỗi token).

**Đầu ra cho phần khác:** thứ tự tiêu thụ W (phần 3 suy ra layout trong DDR);
yêu cầu bộ đệm nạp trước cho đọc lại một tile (phần 5).

## Đợt 2b. Ánh xạ QK và PV

**Cần chốt:**

- Decode: nhóm $g$ làm head K/V $g$ (đã có ở 4.2.2). Còn chốt: thứ tự khối key,
  khối key lẻ khi $L$ không chia hết cho 64, mặt nạ cột.
- Prefill: chọn cách xếp hàng.
  - Cách A, chế độ chung: 9 hàng = 3 token × 3 head câu hỏi của một head K/V; 3
    head K/V chạy lần lượt.
  - Cách B, chế độ tách như decode: nhóm $g$ là head K/V $g$, 9 hàng = 9 head
    câu hỏi của một token; token chạy lần lượt.
- Bỏ khối key bị causal mask che hết; prefill với $L_{prev} > 0$ (B2).
- Chỗ chừa cho softmax: điểm QK đi vào bộ đệm tìm max; $E$ hoặc P12 vào cạnh
  trái của PV.

**Số liệu để quyết** (ước tính, 300 MHz, 30 layer):

| | Cách A | Cách B |
|---|---|---|
| QK + PV, $T = 512$ | 28,1 ms | 27,9 ms |
| Đọc KV cache | 64 byte mỗi chu kỳ | 192 byte mỗi chu kỳ, bằng decode |
| Ánh xạ | Thêm một cách riêng | Dùng lại ánh xạ decode |
| $Q$ cấp mỗi lượt | 3 token, 3 head của một head K/V | 9 head của một token |

: Hai cách xếp hàng khi prefill attention. Hình so sánh ở
[os_g_dataflow.pdf](os_g_dataflow.pdf), mục prefill attention.

**Đầu ra cho phần khác:** độ rộng đọc KV cache và layout K, V (phần 3); thứ tự
cấp Q và cách lưu Q trong bộ đệm activation (phần 3).

## Đợt 3. PE, truyền dữ liệu và cách dừng

**Cần chốt:**

- Cấu hình DSP48E2: cổng nhận W8, K, V; cổng nhận activation (ít nhất 13 bit
  signed).
- Thanh ghi pipeline trong DSP.
- Bắt đầu tile mới không mất chu kỳ: chu kỳ đầu của tile cộng tích với 0 thay
  cho tổng cũ.
- Thanh ghi đệm 32 bit để xả.
- Truyền nối tiếp qua từng ô hay phát chung; đường đi qua bộ chọn nhóm. Bộ chọn
  đổi lúc chạy nên không dùng được đường nối thẳng giữa các DSP ở ranh giới
  nhóm.
- Độ lệch thời gian theo hàng và cột.
- Cách mảng dừng: bit hợp lệ đi kèm dữ liệu (PE không cộng khi bit bằng 0), hay
  clock enable chung cho cả mảng.
- Chuyển chế độ giữa hai phép, gồm Linear sang attention và ngược lại.

**Phụ thuộc timing:** độ sâu pipeline ghi thành tham số, chờ kết quả timing của
RTL đại diện (một nhóm PE có xả và nhân–dịch).

## Đợt 4. Bộ cấp cạnh trái và cạnh trên

**Cần chốt:**

- Cạnh trái: đọc 9 giá trị mỗi chu kỳ; chọn nguồn A12, Q, và chỗ cho $E$ hoặc
  P12; quantize A12 khi cấp (số bản nhân–dịch khi prefill và khi decode, cách
  nạp hệ số theo kênh $k$, khoảng số dịch); mở rộng dấu hoặc số 0; tạo độ lệch
  thời gian; che hàng của tile lẻ.
- Cạnh trên: thứ tự đọc 64 byte mỗi nhóm; nguồn bộ đệm nạp trước hoặc KV cache
  cho từng nhóm; 1.536 bit mỗi chu kỳ khi decode.

**Đã thay thế (2026-12-08):** numerical contract v1.1 dùng smoothing chung cho
Q/K/V và gate/up, gộp smoothing vào khối tạo đầu vào Linear; mục 4.5.2 (quantize
A12 khi cấp) đã bị xóa. Số liệu dưới đây là của v1, giữ lại làm lịch sử.

**Số liệu đã kiểm tra** (2026-12-02, đọc header và dữ liệu của
`quantize/results/numerical/contract_improvement/artifacts/combined_min_1pct_residual16_m16/coefficients.safetensors`):

- Mỗi Linear có vector hệ số smoothing riêng (`*.smooth.M`, `*.smooth.shift`):
  576 cặp, down 1.536 cặp.
- Q, K, V khác nhau ở cả 30 layer; gate và up cũng vậy. Tỉ số hệ số Q/K theo
  từng kênh nằm trong 0,59–1,56 ở layer 0 và 15. Vì vậy không lưu được một bản
  A12 dùng chung; đây là lý do quantize A12 khi cấp.
- Khoảng số dịch smoothing trên 30 layer: Q 13–16, O 7–13, gate 12–17, down
  15–21. K, V, up chưa kiểm tra riêng.
- Đầu vào trước khi quantize: 12 bit (đầu ra RMSNorm, cho Q/K/V và gate/up),
  8 bit (context, cho O), 16 bit (tích hai nhánh, cho down).

## Đợt 5. Xả kết quả

**Cần chốt:** thứ tự xả, số phần tử mỗi chu kỳ, chồng lấp với tile kế tiếp,
hành vi khi khối hậu xử lý chưa nhận kịp, hệ số theo cột cho Linear, chỗ cho hệ
số theo hàng và argmax.

**Số kết quả mảng tạo ra mỗi chu kỳ** (trung bình, $M = 9$):

| Phép | Kết quả mỗi tile | Chu kỳ mỗi tile | Kết quả mỗi chu kỳ |
|---|---|---|---|
| Linear prefill, $K = 576$ | $9 \times 64$ | 576 | 1,0 |
| Linear prefill, down | $9 \times 64$ | 1.536 | 0,375 |
| Linear, LM head decode | $3 \times 64$ | 576 | 0,33 |
| QK (prefill hoặc decode) | $9 \times 64$ | 64 | 9 |
| PV decode, $L = 512$ | $9 \times 64$ | 512 | 1,1 |

: Nhu cầu xả. QK quyết định đường xả.

**Đầu ra cho phần 6:** số bản nhân–dịch đầu ra cần có.

## Đợt 6. Tổng hợp

- Công thức số chu kỳ cho mọi phép ở hai chế độ; đối chiếu B0.
- Hành vi ở mặt tiếp giáp với bộ nạp trước, KV cache, bộ đệm activation, khối
  hậu xử lý và bộ điều phối.
- Viết mục 4.0.
- Hình TikZ còn thiếu: prefill attention (sau đợt 2b), PE, giản đồ thời gian độ
  lệch và xả, thứ tự vòng lặp prefill.
- Rà lại các dòng `Mở` còn lại cho các đoạn sau.

# Cách làm mỗi đợt

1. Agent trình bày các câu hỏi của đợt, kèm phương án, số liệu và đề xuất.
2. Người dùng quyết.
3. Agent viết các mục của đợt vào phần 4, xóa các dòng `Mở` đã giải quyết, chạy
   kiểm tra của skill design-spec.
4. Người dùng rà bằng `Hỏi`/`Sửa`. Đợt đóng khi các mục của nó không còn đánh
   dấu nào.

Lưu ý chung:

- Đặc tả dùng 300 MHz: DDR cấp khoảng 45–58 byte mỗi chu kỳ (S2, S3).
  [os_g_matmul_engine.md](os_g_matmul_engine.md) vẫn tính ở 250 MHz với mảng
  $24 \times 64$, 4 nhóm; [os_g_dataflow.md](os_g_dataflow.md) đã theo kích thước
  hiện tại.
- Sau phần 4, đoạn 1 tiếp tục ở phần 3 (layout W theo tile, bộ đệm activation,
  KV cache), rồi phần 6 và mục 7.2 (nhân–dịch khi xả, đã gộp smoothing theo
  numerical contract v1.1). Golden của khối Linear viết được ngay, vì số học của
  nó đã cố định theo numerical contract v1.1.
