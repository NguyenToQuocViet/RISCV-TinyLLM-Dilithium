---
title: "Kế hoạch viết phần 4 (matmul engine OS-G) cho đoạn Linear cơ sở"
date: 2026-12-02
---

# Mục đích

Ghi chú này chia việc viết [phần 4 của đặc tả](../design/compute_core/04-matmul-os-g.md)
cho đoạn **Linear cơ sở** thành sáu đợt. Mỗi đợt gồm các quyết định ràng buộc lẫn
nhau, được chốt và viết cùng nhau. Đây là kế hoạch làm việc, không phải đặc tả:
số liệu ở đây là ước tính hoặc kết quả kiểm tra nhanh, phải được kiểm tra lại
khi đưa vào đặc tả.

Thứ tự các đoạn tính toán và các chặng mỗi đoạn đi qua theo
[sườn đặc tả](compute_core_spec_outline.md#thứ-tự-làm-các-phần). Linear cơ sở
là đoạn đầu tiên, đi qua phần 4 trước, rồi phần 3, rồi phần 6 và mục 7.2.

# Khung mục của phần 4

Khung mục cố định. Mục chưa tới đợt giữ dòng `> **Mở:**`, ghi rõ đợt hoặc đoạn
sẽ điền. Phần 4 chỉ chốt khi cả năm đoạn đã đi qua và không còn dòng `Mở` nào.

| Mục | Đoạn Linear điền ở | Giữ chỗ cho đoạn sau |
|---|---|---|
| 4.0 Ý chính | Đợt 6 | Cập nhật khi chốt cả phần |
| 4.1 Kích thước và tham số | Đợt 1 | Kiểm tra lại $M$ với attention khi prefill (Attention) |
| 4.2 Cấu trúc mảng | Đợt 1 | — |
| 4.3 PE | Đợt 3 | Xác nhận độ rộng cổng activation khi chọn P12 hay $E$ (Attention) |
| 4.4 Truyền dữ liệu và cách dừng | Đợt 3 | Chuyển giữa Linear và attention (Attention) |
| 4.5 Bộ cấp cạnh trái | Đợt 4 | Nguồn Q, $E$ hoặc P12 (Attention); RMSNorm trên đường cấp nếu gộp (RMSNorm và residual) |
| 4.6 Bộ cấp cạnh trên | Đợt 4 | Nguồn KV cache, khối key theo nhóm (Attention) |
| 4.7 Xả kết quả | Đợt 5 | Xả QK, cộng 4 tổng PV, hệ số theo hàng (Attention); gate và up theo cặp (FFN); argmax khi xả (LM head) |
| 4.8.1 Linear | Đợt 2 | Thứ tự tile gate và up (FFN) |
| 4.8.2 QK, 4.8.3 PV | — | Attention |
| 4.8.4 LM head | — | Embedding, LM head, argmax |
| 4.8.5 Chọn chế độ theo $T$ | Đợt 2 | Xác nhận cho attention (Attention) |
| 4.9 Số chu kỳ và throughput | Đợt 6 | Hàng QK, PV (Attention); hàng LM head |
| 4.10 Mặt tiếp giáp | Đợt 6 | KV cache (Attention) |

: Khung mục phần 4 và nơi điền.

Ràng buộc mà đoạn Linear phải tôn trọng ngay, để các đoạn sau không phải sửa:

- Cổng activation của PE rộng ít nhất 13 bit signed, vì P12 là unsigned 12 bit
  (đợt 3).
- Số phần tử xả mỗi chu kỳ là tham số; QK khi prefill cần 24 phần tử mỗi chu kỳ
  (đợt 5).
- Mỗi nhóm được có nguồn cạnh trên và hệ số cạnh trái riêng (đợt 2, đợt 4).

# Các đợt

| Đợt | Nội dung | Mục điền | Phụ thuộc |
|---|---|---|---|
| 1 | Kích thước mảng | 4.1, 4.2 | Phần 0, phần 1 |
| 2 | Ánh xạ Linear lên mảng | 4.8.1, 4.8.5 | Đợt 1 |
| 3 | PE, truyền dữ liệu và cách dừng | 4.3, 4.4 | Đợt 1, 2 |
| 4 | Bộ cấp cạnh trái và cạnh trên | 4.5, 4.6 | Đợt 2, 3 |
| 5 | Xả kết quả | 4.7 | Đợt 2, 3 |
| 6 | Tổng hợp | 4.0, 4.9, 4.10 | Đợt 1–5 |

: Tóm tắt các đợt.

## Đợt 1. Kích thước mảng

**Cần chốt:**

- Lý do chọn $N = 64$. Lý do chính: $N$ bằng số chiều một head, nên một tile Q
  hoặc K là trọn một head (RoPE ghép cặp $j$, $j+32$ trong một lần xả; scale
  theo head không đổi trong tile; PV ra một head mỗi lượt). Với tổng số DSP cố
  định, $N = 64$ giữ $M$ nhỏ: ít bản nhân–dịch ở cạnh trái, bộ đệm activation
  cấp ít giá trị mỗi chu kỳ hơn. Decode cần 4 nhóm thay vì 8 với $N = 32$.
  $N = 128$ bỏ phí cột ở K và V (192 đầu ra).
- Giá trị $M$ và khoảng hợp lệ. Đề xuất ban đầu: 24.
- $G$ và số hàng mỗi nhóm. Đề xuất ban đầu: $G = 4$, 6 hàng mỗi nhóm.
- Vai trò của hàng và cột ở mỗi chế độ.
- Tắt hàng không dùng: những hàng nào, bằng clock enable của DSP48E2 và
  flip-flop (mục 0.2.6 đã chốt cách tắt).

**Vì sao đi cùng nhau:** $M$ và $G$ cùng chịu các ràng buộc: mục tiêu prefill
100–134 ms (B0); ngân sách DSP, phần còn lại cho khối hậu xử lý (S4); $M$ chia
hết cho $G$; mỗi nhóm có ít nhất 3 hàng cho attention decode.

**Số liệu để quyết** (ước tính, 300 MHz):

- $M = 24$: 1.536 DSP; prefill $\approx 58{,}9$ G MAC / (1.536 × 300 MHz)
  $\approx 128$ ms, cộng tile lẻ $\approx 134$ ms, sát cận trên của B0. Prefill
  attention xếp vừa 8 token × 3 head.
- $M = 32$: 2.048 DSP, chỉ còn $\approx 230$ DSP cho hậu xử lý; prefill
  $\approx 100$ ms; prefill attention xếp 10 token × 3 head, bỏ trống 2 hàng.

**Kết quả:** mục 4.1 và 4.2. Sau đợt này, đổi phần 1 về `rà soát` để điền $M$,
$G$ vào bảng tham số lúc tổng hợp rồi chốt lại.

## Đợt 2. Ánh xạ Linear lên mảng

**Cần chốt:**

- Thứ tự vòng lặp prefill. Đề xuất: tile đầu ra ở ngoài, khối $M$ token ở
  trong; tile W được giữ trên chip và dùng lại $\lceil T/M \rceil$ lần. Mục B2 ở
  phần 0 đã chốt mỗi trọng số chỉ đọc một lần cho mỗi layer.
- Decode: 4 nhóm chạy đồng bộ theo kênh vào $k$ hay không; có cho các nhóm làm
  tile của các Linear khác nhau không (Q/K/V chung một lượt, gate và up cùng
  lúc).
- Tile lẻ khi $T$ không chia hết cho $M$.
- Linear có số tile không chia hết cho $G$: Q, O, down có 9 tile; K, V có 3.
- Ngưỡng $T$ để chọn chế độ. Ứng viên: $T \le M/G$ chạy kiểu decode với $T$ hàng
  mỗi nhóm.

**Vì sao đi cùng nhau:** các quyết định này cùng xác định dữ liệu nào phải có ở
cạnh trái và cạnh trên tại mỗi chu kỳ, là đầu vào của đợt 3–5.

**Số liệu để quyết** (ước tính):

- Nếu đọc lại W cho mỗi khối 24 token: 22 lượt × 106,17 MB $\approx 2{,}3$ GB,
  $\approx 143$ ms ở 16,3 GB/s, vượt B0. Giữ tile W thì chỉ đọc 106 MB.
- Tile W: $64 \times 576$ = 36 KiB; down $64 \times 1536$ = 96 KiB. Giữ một tile
  down và nạp trước tile kế cần 192 KiB, vừa bộ đệm nạp trước 256 KiB.
- Số tile mỗi layer khi decode: Q 9, K 3, V 3, O 9, gate 24, up 24, down 9.
  Chia riêng từng Linear cho 4 nhóm cần 23 lượt; gộp Q/K/V và gate/up cần
  4 + 3 + 12 + 3 = 22 lượt.

**Đầu ra cho phần khác:** thứ tự tiêu thụ W (phần 3 suy ra layout trong DDR);
yêu cầu bộ đệm nạp trước cho đọc lại một tile (phần 5).

## Đợt 3. PE, truyền dữ liệu và cách dừng

**Cần chốt:**

- Cấu hình DSP48E2: cổng nhận W8, cổng nhận activation (ít nhất 13 bit signed).
- Thanh ghi pipeline trong DSP.
- Bắt đầu tile mới không mất chu kỳ: ở chu kỳ đầu của tile, DSP cộng tích với 0
  thay cho tổng cũ.
- Thanh ghi đệm 32 bit để xả.
- Truyền nối tiếp qua từng ô hay phát chung; đường đi qua bộ chọn đầu nhóm. Bộ
  chọn đổi lúc chạy nên không dùng được đường nối thẳng giữa các DSP ở ranh giới
  nhóm.
- Độ lệch thời gian theo hàng và cột.
- Cách mảng dừng. Hai phương án: bit hợp lệ đi kèm dữ liệu (PE không cộng khi
  bit bằng 0), hay clock enable chung cho cả mảng. Clock enable chung đi tới
  1.536–2.048 DSP, có fanout lớn ở 300 MHz.
- Chuyển chế độ giữa hai phép Linear.

**Vì sao đi cùng nhau:** cách dừng quyết định tín hiệu điều khiển trong PE;
cách truyền quyết định thanh ghi nào nằm trong DSP, thanh ghi nào nằm ngoài.

**Phụ thuộc timing:** độ sâu pipeline ghi thành tham số, chờ kết quả timing của
RTL đại diện (một nhóm PE có xả và nhân–dịch).

## Đợt 4. Bộ cấp cạnh trái và cạnh trên

**Cần chốt:**

- Cạnh trái: đọc $M$ giá trị mỗi chu kỳ; chọn nguồn (đợt này chỉ A12); quantize
  A12 khi cấp gồm số bản nhân–dịch khi prefill và khi decode, cách nạp hệ số
  theo kênh $k$, khoảng số dịch; mở rộng dấu; tạo độ lệch thời gian; che hàng
  của tile lẻ.
- Cạnh trên: thứ tự đọc 64 byte mỗi nhóm từ bộ đệm nạp trước; bộ chọn nguồn cho
  từng nhóm.

**Vì sao đi cùng nhau:** hai bộ cấp phải đưa dữ liệu vào cùng nhịp, theo ánh xạ
ở đợt 2 và cách dừng ở đợt 3.

**Số liệu đã kiểm tra** (2026-12-02, đọc header và dữ liệu của
`quantize/results/numerical/contract_improvement/artifacts/combined_min_1pct_residual16_m16/coefficients.safetensors`):

- Mỗi Linear có vector hệ số smoothing riêng (`*.smooth.M`, `*.smooth.shift`):
  576 cặp, down 1.536 cặp.
- Q, K, V khác nhau ở cả 30 layer; gate và up cũng vậy. Tỉ số hệ số Q/K theo
  từng kênh nằm trong 0,59–1,56 ở layer 0 và 15, nên chúng khác nhau theo kênh,
  không chỉ lệch một hằng số. Vì vậy không lưu được một bản A12 dùng chung; đây
  là lý do quantize A12 khi cấp.
- Khoảng số dịch smoothing trên 30 layer: Q 13–16, O 7–13, gate 12–17, down
  15–21. K, V, up chưa kiểm tra riêng.
- Đầu vào trước khi quantize: 12 bit (đầu ra RMSNorm, cho Q/K/V và gate/up),
  8 bit (context, cho O), 16 bit (tích hai nhánh, cho down).

## Đợt 5. Xả kết quả

**Cần chốt:**

- Thứ tự xả, số phần tử mỗi chu kỳ (tham số).
- Chồng lấp với tile kế tiếp.
- Hành vi khi khối hậu xử lý chưa nhận kịp, dùng cách dừng của đợt 3.
- Hệ số theo cột của Linear nạp một lần cho mỗi tile đầu ra.

**Ràng buộc:** Linear cần xả ít nhất $M \cdot 64 / K$ phần tử mỗi chu kỳ:
$\approx 2{,}7$ với $K = 576$ và 1 với down, khi $M = 24$.

**Đầu ra cho phần 6:** số bản nhân–dịch đầu ra cần có.

## Đợt 6. Tổng hợp

- Công thức số chu kỳ cho một tile và cho từng Linear ở hai chế độ; đối chiếu lại
  B0 với $M$ đã chọn.
- Hành vi ở mặt tiếp giáp với bộ nạp trước, bộ đệm activation, khối hậu xử lý và
  bộ điều phối.
- Viết mục 4.0.
- Hình TikZ: PE, mảng có nhóm, giản đồ thời gian độ lệch và xả, thứ tự vòng lặp
  prefill.
- Rà lại các dòng `Mở` còn lại cho các đoạn sau.

# Cách làm mỗi đợt

1. Agent trình bày các câu hỏi của đợt, kèm phương án, số liệu và đề xuất.
2. Người dùng quyết.
3. Agent viết các mục của đợt vào phần 4, xóa các dòng `Mở` đã giải quyết, chạy
   `--check`.
4. Người dùng rà bằng `Hỏi`/`Sửa`. Đợt đóng khi các mục của nó không còn đánh
   dấu nào.

Lưu ý chung:

- Số liệu trong ghi chú OS-G và sườn đặc tả tính ở 250 MHz và 65 byte mỗi chu
  kỳ. Đặc tả dùng 300 MHz: DDR cấp $\approx 45$–$58$ byte mỗi chu kỳ (S2, S3).
  Mọi con số phải tính lại trước khi đưa vào đặc tả.
- Sau đoạn Linear ở phần 4, đoạn này tiếp tục ở phần 3 (layout W theo tile, bộ
  đệm activation chia bank để đọc $M$ giá trị mỗi chu kỳ), rồi phần 6 và mục
  7.2 (nhân–dịch khi xả, quantize A12 khi cấp). Golden của khối Linear viết được
  ngay, vì số học của nó đã cố định theo numerical contract v1.
