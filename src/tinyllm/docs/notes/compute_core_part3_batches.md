---
title: "Kế hoạch viết phần 3 (dữ liệu và bộ nhớ) cho đoạn 1: matmul engine cho mọi phép"
date: 2026-12-08
---

# Mục đích

Ghi chú này chia việc viết [phần 3 của đặc tả](../design/compute_core/03-du-lieu-bo-nho.md)
trong đoạn 1 của bước 3 thành các đợt, và giữ chỗ cho các đoạn sau để chốt cả
phần. Đây là kế hoạch làm việc, không phải đặc tả: số liệu ở đây là ước tính
hoặc kết quả kiểm tra nhanh, phải kiểm tra lại khi đưa vào đặc tả.

Danh sách các đoạn của bước 3 nằm ở
[sườn đặc tả](compute_core_spec_outline.md#thứ-tự-làm-các-phần). Đoạn 1 đã đi qua
phần 4 ([compute_core_part4_batches.md](compute_core_part4_batches.md)); tiếp
theo là phần 3, rồi phần 6 và mục 7.2.

Phạm vi đoạn 1 ở phần 3: mọi bộ nhớ và layout mà matmul engine đọc hoặc ghi
(trọng số, bộ đệm nạp trước, bộ đệm activation cho đầu vào và đầu ra của các
phép nhân ma trận, KV cache) và hệ số requant khi xả. Theo yêu cầu của người
dùng, đoạn 1 chốt luôn thứ tự tile gate/up và phía ghi của KV cache, vì hai mục
này không đổi theo các đoạn sau.

# Khung mục của phần 3

Mục chưa tới đợt giữ dòng `> **Mở:**`, ghi rõ đợt hoặc đoạn sẽ điền. Phần 3 chỉ
chốt khi cả năm đoạn đã đi qua và không còn dòng `Mở` nào.

| Mục | Đoạn 1 điền ở | Giữ chỗ cho đoạn sau |
|---|---|---|
| 3.0 Ý chính | Đợt 3 | Cập nhật khi chốt cả phần |
| 3.1 Bố trí trong DDR | Đợt 1: W theo tile, thứ tự gate/up, hai bản embedding/LM head, khung bảng mô tả, khối hệ số theo layer | Nội dung khối hệ số cho RoPE, softmax, RMSNorm, SiLU (Attention; RMSNorm và residual; FFN); vùng ghi dump và logits (Embedding và argmax; phần 10); phiên bản công cụ đóng gói |
| 3.2 Bộ nhớ trên chip | Đợt 1: bộ đệm nạp trước, bộ đệm hệ số. Đợt 2: bộ đệm activation (vùng A12, Q, context, product), KV cache | Residual và $\Sigma x^2$ (RMSNorm và residual); bộ đệm điểm, $E$ hoặc P12, ROM RoPE (Attention); bộ đệm SiLU (FFN); trạng thái argmax, logits, bộ đệm hàng embedding (Embedding và argmax) |
| 3.3 Sinh địa chỉ | Đợt 1: W, hệ số. Đợt 2: activation, KV đọc và ghi | Hàng embedding, LUT, dump và logits |
| 3.4 Chuyển vị | Đợt 1: W (trên máy tính). Đợt 2: activation (bank lệch), K (gom rồi ghi theo byte), V | Cặp RoPE $(d, d+32)$ trên làn xả hay trong bộ gom K (Attention) |
| 3.5 Các đường vận chuyển | Đợt 3: các đường của matmul engine và hệ số | Đường điểm QK sang PV, embedding, dump và logits |
| 3.6 Tổng dung lượng | Đợt 3: bảng tạm | Chốt sau đoạn FFN và đoạn Embedding và argmax |

: Khung mục phần 3 và nơi điền.

Ràng buộc đoạn 1 phải tôn trọng để các đoạn sau không phải sửa:

- Bộ đệm activation chứa được tensor 8, 12 và 16 bit (ô 9 và 18 bit).
- Khối hệ số theo layer dùng một từ 32 bit mỗi cặp; cặp có $M$ tới 25 bit có
  dấu và shift tới 7 bit có dấu.
- KV cache ghi được từng byte; đường ghi có chỗ cho RoPE trước khi quantize KV8.
- Dành chỗ URAM cho residual, bộ đệm điểm và bộ đệm SiLU trong ngân sách S4.

# Các đợt

| Đợt | Nội dung | Mục điền | Ghi chú giải thích | Trạng thái |
|---|---|---|---|---|
| 1 | Đường trọng số và hệ số: layout W, DMA, gate/up, embedding/LM head, bảng mô tả, bộ đệm nạp trước, hệ số | 3.1, 3.2 (một phần), 3.3, 3.4 | [os_g_weight_layout_prefetch.pdf](os_g_weight_layout_prefetch.pdf) | Xong 2026-12-10 |
| 2 | Bộ đệm activation và KV cache (đọc và ghi) | 3.2, 3.3, 3.4 | [os_g_activation_kv_memory.pdf](os_g_activation_kv_memory.pdf) | Xong 2026-12-10 |
| 3 | Tổng hợp | 3.0, 3.5, 3.6 | — | Xong 2026-12-10 |

: Tóm tắt các đợt.

Người dùng đồng ý khung bảng mô tả (W5) ngày 2026-12-08, chốt W1–W4, W6, W7 và
A1–A6 ngày 2026-12-10, rồi yêu cầu viết trọn phần 3 của đoạn 1. Phần 3 vẫn ở
trạng thái nháp vì còn các dòng `Mở` thuộc đoạn sau, theo khung mục ở trên. Các
sửa đổi đi kèm:

- Phần 0 và phần 1 về trạng thái rà soát, chờ người dùng chốt lại: bộ đệm nạp
  trước 288 KiB, 72 BRAM36 (S2, S4, `PREFETCH_BYTES`); URAM ở S4 (KV 192,
  activation 72–90); B0 decode 7,8–10,1 ms do cộng byte hệ số.
- Phần 4: bỏ thứ tự $k'$ của O; viết thứ tự tile gate/up và xóa dòng `Mở` tương
  ứng ở mục 4.8.1; cập nhật số decode ở mục 4.0 và 4.9.
- Phụ lục thuật ngữ thêm các từ mới của phần 3.

Hai chỗ trong ghi chú đợt 2 đã được sửa khi viết vào đặc tả: số từ mỗi bank là
$\lceil T/9 \rceil \cdot K / S$ (ghi chú dùng $512 \cdot K / 9 / S$); và ở chế độ
tách với $T = 2, 3$, K cần tối đa 128 lần ghi mỗi bank.

## Đợt 1. Đường trọng số và hệ số

**Cần chốt** (đề xuất trong ghi chú, bảng cuối):

- W1. Layout tile: tile liền $64K$ byte, từ $k$ là cột $k$, ma trận căn 4 KiB.
- W2. DMA: 1 luồng ở chế độ chung, 3 luồng luân phiên mỗi 4 KiB ở chế độ tách;
  không xen tile trong DDR.
- W3. Thứ tự gate/up: prefill gate $j$ rồi up $j$; decode vòng gate $p$ rồi vòng
  up $p$; hai ma trận lưu riêng.
- W4. Embedding/LM head: hai bản cùng bộ mã; embedding theo hàng, 10 từ mỗi
  hàng gồm cặp hệ số đổi sang residual. Người dùng đề xuất hướng này.
- W5. Bảng mô tả: phần đầu bảng cộng danh sách mục (loại, layer, địa chỉ, độ
  dài). **Đã đồng ý 2026-12-08.**
- W6. Bộ đệm nạp trước: 3 làn × 96 KiB = 288 KiB, 72 BRAM36.
- W7. Hệ số: đọc theo layer, khối 36 KiB mỗi layer, đệm đôi; bỏ hệ số smoothing
  (đều bằng nhân 1 trong v1.1).

**Số liệu chính** (ước tính): W một layer 3.538.944 byte = 864 khối 4 KiB;
embedding một bản tốn 1,09–1,41 ms khi prefill 512 token; hệ số lúc chạy 8.584
từ 32 bit mỗi layer; đọc hệ số theo layer làm decode chậm thêm khoảng 1%.

**Đầu ra cho phần khác:**

- Phần 0 (đã chốt, phải mở lại): S2 và S4 ghi bộ đệm nạp trước 256 KiB, 64
  BRAM36; B0 chưa tính byte hệ số.
- Phần 1 (đã chốt, phải mở lại): `PREFETCH_BYTES`.
- Phần 4: dòng `Mở` về thứ tự tile gate/up ở mục 4.8.1 được giải quyết theo W3.
- Phần 5: luồng hệ số theo layer và luồng hệ số LM head; chính sách mức đầy của
  ba làn.
- Phần 6: bộ đệm hệ số phải cấp 1, 3 hoặc 9 cặp mỗi chu kỳ.

## Đợt 2. Bộ đệm activation và KV cache

**Cần chốt** (đề xuất trong ghi chú, bảng cuối):

- A1. Chia bank activation: bank $(t + k) \bmod 9$, địa chỉ
  $A_0 + \lfloor t/9 \rfloor K + k$; bộ xoay khi đọc, bộ chọn $9 \times 9$ khi
  ghi.
- A2. Bỏ thứ tự $k' = 9d + h$ của O (sửa mục 4.8.1).
- A3. Ô phần tử 18 bit cho dữ liệu 12 và 16 bit, 9 bit cho dữ liệu 8 bit.
- A4. KV layout: 3 bank; từ K $(\ell, b, d)$, từ V $(\ell, l)$; 192 URAM.
- A5. Ghi KV: gom một tile mỗi KV head; K ghi theo byte cho từng $d$, V ghi
  nguyên từ cho từng token.
- A6. Cập nhật ngân sách URAM ở S4.

**Đã kiểm tra:** không có xung đột bank với cách chia ở A1 cho mọi mẫu truy cập
của đoạn 1 ở $T = 512$, trừ ghi khi xả ở chế độ tách: tối đa 2 phần tử một bank
với $T = 2$, tối đa 3 với $T = 3$. Cách chia theo token xung đột 9 lần ở QK và
PV. Kiểm tra bằng script tạm, không lưu trong repository.

**Số liệu chính** (ước tính, $T = 512$): activation 72–90 URAM ở đỉnh pha FFN;
KV 192 URAM; tổng 264–282 trên khoảng 320.

**Đầu ra cho phần khác:** phần 4 (bỏ $k'$ ở mục 4.8.1; bộ xoay nằm ở bộ đệm
activation); phần 0 (S4); phần 6 (vị trí RoPE so với bộ gom K, khâu ghi tốn tối
đa 3 chu kỳ mỗi mục xả khi tách).

## Đợt 3. Tổng hợp

- Viết mục 3.0.
- Bảng đường vận chuyển (mục 3.5) cho các đường của matmul engine và hệ số.
- Bảng dung lượng tạm (mục 3.6), so với S4.
- Chuyển các hình của hai ghi chú cần cho đặc tả thành
  `design/compute_core/figures/*.tex`.
- Rà lại các dòng `Mở` cho các đoạn sau theo khung mục ở trên.

# Cách làm mỗi đợt

1. Agent trình bày các câu hỏi của đợt, kèm phương án, số liệu và đề xuất.
2. Người dùng quyết.
3. Agent viết các mục của đợt vào phần 3, xóa các dòng `Mở` đã giải quyết, sửa
   các phần khác bị ảnh hưởng theo quy trình của skill design-spec, chạy kiểm
   tra của skill.
4. Người dùng rà bằng `Hỏi`/`Sửa`. Đợt đóng khi các mục của nó không còn đánh
   dấu nào.
