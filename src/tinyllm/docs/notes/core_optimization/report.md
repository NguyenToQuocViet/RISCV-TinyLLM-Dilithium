# Báo cáo tối ưu lõi TinyLLM

Nhánh `feature/tinyllm/core-optimization`, tách từ `tinyllm` ngày 2026-12-22.

## 1. Kết quả

Lõi đạt 300 MHz sau place & route trên U200. Mọi kết quả tính vẫn khớp golden.

| | Trước | Sau |
|---|---:|---:|
| WNS ở 300 MHz | −9,435 ns (sau synthesis) | +0,074 ns (sau route) |
| Đường vi phạm setup | 159.261 / 328.393 | 0 / 284.552 |
| Fmax suy ra | khoảng 78 MHz | 306,8 MHz |
| LUT (sau synthesis) | 122.413 | 24.489 (−80%) |
| FF (sau synthesis) | 73.883 | 41.003 (−45%) |
| DSP | 661 | 645 |
| BRAM36 quy đổi | 78 | 80,5 |
| URAM | 282 | 282 |
| Công suất động ước tính | 2,61 W | 1,74 W (−33%) |
| Decode, context 3 token | 2.500.766 chu kỳ | 2.500.791 chu kỳ (+0,001%) |
| Decode, context 511 token | 2.500.766 chu kỳ | 2.500.791 chu kỳ (+0,001%) |
| Prefill 512 token | 104.167.824 chu kỳ | 104.692.978 chu kỳ (+0,50%) |

Số chu kỳ đo với DDR 85% băng thông, độ trễ 150 chu kỳ. Ở 300 MHz, decode đạt khoảng 120 token/s và
prefill 512 token mất 349 ms. Bản cũ cần số chu kỳ gần như vậy nhưng không chạy được ở 300 MHz.

## 2. Vì sao bản cũ không đạt timing

- **Tín hiệu dừng khi có lỗi và tín hiệu bắt đầu lệnh** đi thẳng tới gần như mọi khối trong một
  chu kỳ. Đây là nguồn vi phạm chung của hầu hết các khối.
- **Một số khối tính quá nhiều trong một chu kỳ.** RMSNorm có 30 tầng logic và không đạt 300 MHz
  kể cả khi đứng riêng.
- **Dữ liệu từ URAM đi qua mux lớn bằng LUT**, trong khi 282 URAM trải rộng trên chip.

## 3. Đã tối ưu gì, ở đâu

Số LUT và FF lấy từ báo cáo synthesis của toàn lõi.

| Khối | Thay đổi | LUT trước → sau | FF trước → sau |
|---|---|---:|---:|
| KV cache | K ghi thẳng vào URAM. V chỉ gom 16 byte. URAM nối bằng dây cascade có sẵn | 43.905 → 1.123 | 28.005 → 1.985 |
| Mảng nhân ma trận | PE giữ kết quả tại chỗ và đọc qua mux, thay cho chuỗi dịch | 20.380 → 6.209 | 24.651 → 25.149 |
| Hậu xử lý (requant) | Cộng, dịch và làm tròn dùng chung phần cứng, đưa vào DSP | 17.526 → 3.317 | 4.317 → 3.492 |
| Bộ đệm activation | URAM cascade, chọn dữ liệu hai bước, thêm tầng pipeline | 10.012 → 2.497 | 287 → 2.096 |
| RMSNorm | Chia thành 18 và 21 tầng pipeline, bỏ phép chia cho 9 | 8.368 → 1.867 | 1.029 → 1.838 |
| Tổng bình phương | Chuyển từ LUT sang 3 BRAM36 và 3 DSP | 5.306 → 187 | 738 → 34 |
| Residual | 3 làn chạy 3 đợt thay cho 9 làn. DSP giảm từ 27 xuống 6 | 3.457 → 300 | 1.657 → 486 |
| DMA | Tách word ngay trong FIFO | 3.038 → 1.699 | 1.834 → 1.225 |
| Attention | 3 bộ chia chạy lặp thay cho một bộ chia pipeline dài | 1.170 → 853 | 1.991 → 1.041 |
| RoPE | Pipeline lại, dùng 5 DSP thay cho 4 | 795 → 472 | 1.936 → 469 |
| FFN | Dùng lại dữ liệu có sẵn thay cho chuỗi trễ | 838 → 357 | 2.079 → 284 |
| Hệ số | Gộp đường đọc | 1.244 → 508 | 11 → 104 |
| Bộ đếm hiệu năng | Dùng một bộ đếm và RAM nhỏ | 932 → 590 | 1.117 → 867 |
| Bộ đệm token và logits | Lưu trong LUTRAM thay cho FF | 704 → 859 | 3.128 → 348 |

Bộ đệm W, bảng model và scheduler chỉ thay đổi nhỏ.

**Cách đóng timing toàn lõi:** tín hiệu dừng, tín hiệu bắt đầu và các tín hiệu "xong" nay đi qua
thanh ghi. Đường đọc bộ nhớ có thêm tầng pipeline, nên độ trễ đọc tăng lên 12 chu kỳ. Prefill tăng
0,5% chủ yếu vì mỗi phép nhân ma trận tốn thêm khoảng 17 chu kỳ lúc bắt đầu và kết thúc.

## 4. Parameter hóa để mở rộng model

Kích thước model, mảng và context cùng các độ rộng bit nay lấy từ `rtl/tinyllm_pkg.sv`.

| Thông số | Với mảng hiện tại |
|---|---|
| Số layer | Tối đa 31 |
| FFN | 576 đến 1.920, bội của 192 |
| Từ vựng | Bội của 3.072 |
| Context | Tối đa 512 token |
| Head / KV head / hidden | Cố định 9 / 3 / 576 |

Cấu hình ngoài giới hạn dừng ngay lúc dựng mạch và báo lỗi. Cấu hình 31 layer, FFN 1.920, vocab
129.024 đã qua lint, nhưng chưa mô phỏng toàn lõi.

**Lõi chưa chạy được các model lớn hơn trong D10.** Các model đó có số head khác 9, nên phải đổi bố
trí mảng, bank nhớ và attention. Việc này cần chốt sau khi có kết quả lượng tử hóa từng model.

## 5. Thay đổi đặc tả

Danh sách đầy đủ ở [spec_changes.md](spec_changes.md). Những thay đổi chính:

| Chủ đề | Trước | Sau | Lý do |
|---|---|---|---|
| Dừng khi có lỗi | Hủy ngay tại cạnh phát hiện lỗi | Ngừng việc mới sau 1 chu kỳ, hủy sau 2 chu kỳ | Q04 |
| Ghi KV | Gom cả tile rồi ghi | K ghi thẳng, V gom 16 byte | Q05 |
| Độ trễ đọc bộ nhớ | 1 chu kỳ | 12 chu kỳ | Q06, Q15 |
| Đọc kết quả mảng | Chuỗi dịch 64 thanh ghi | Mux 64:1 hai tầng | Q07 |
| Residual và tổng bình phương | 9 làn | 3 làn, 3 đợt | Q09 |
| Chia trong attention | 1 bộ chia pipeline | 3 bộ chia chạy 3 vòng | Q11 |
| Bắt đầu phép mới | Ngay tại cạnh nhận | Chu kỳ sau, nhưng được nhận sớm hơn 1 chu kỳ | Q14 |
| Giới hạn kích thước | Chưa nêu | Liệt kê và kiểm lúc dựng mạch | Q12 |

Lý do chi tiết của từng quyết định Q01–Q15 ở [decisions.md](decisions.md).

## 6. Kiểm chứng

**Độ phủ DR.** Đặc tả có 522 DR. Trước đợt này, 59 DR chưa có trong kế hoạch kiểm chứng: 23 DR đã có
test quan sát, 19 DR được test của DR khác bao trùm và 17 DR không cần test (định nghĩa, phạm vi,
quy tắc viết RTL). Các DR đổi hành vi được đối chiếu lại với phép kiểm. Phần chỉ kiểm gián tiếp
qua dữ liệu được ghi trong [kế hoạch kiểm chứng](../../plans/compute_core_verification.md#ca-và-ma-trận-dr-bổ-sung-sau-đợt-tối-ưu-lõi).

**Test đã thêm:** số học của các đường đang dùng, ghi đè đệm W, lỗi giữa lúc ghi V, context 500,
cấu hình không hỗ trợ, độ trễ thật của lõi và reset một chu kỳ khi lõi đang bận. Năm lỗi cố ý đưa
vào bản sao RTL đều bị test bắt.

**Lỗi tìm thấy và đã sửa:**

- Độ rộng bit cố định làm sai hoặc treo lõi với model lớn hơn mặc định.
- Context tối đa không phải bội của 64 làm scheduler tính thiếu bit.
- Bộ đếm hiệu năng còn sót giá trị 1 sau reset dài một chu kỳ. Lỗi này do đợt tối ưu gây ra, được ca
  `6C-06` phát hiện ở lượt kiểm thử cuối.

**Đã chạy và đạt:** toàn bộ test khối, chuỗi lệnh ngắn, chia lệnh, sinh token, phục hồi sau lỗi, đo
decode (context 3 và 511 token) và prefill 512 token. Kết quả và hồ sơ ở
[evidence](../../verification/compute_core_evidence.md#kiểm-lại-sau-đợt-tối-ưu-lõi).

**Không chạy lại:** `core-6ab-context`, tức chuỗi 511 + 1 + 512 token liên tiếp trên cùng một lõi. Prefill
512 và decode sau 511 token đã được so với golden trong hai ca khác. Riêng việc nối các lệnh dài
trên cùng một lõi chỉ được kiểm ở độ dài ngắn hơn.

## 7. Giới hạn

- **Phần dư timing mỏng, dưới 0,1 ns.** Ba lượt route đều đạt, WNS từ +0,061 đến +0,074 ns. Kết quả là của lõi đứng riêng, chưa tính jitter của bộ tạo clock và chưa
  ràng buộc 637 chân vào, 699 chân ra. Phải kiểm lại khi ghép vào SoC.
- **Công suất chỉ để so tương đối.** Vivado ước tính sau synthesis, không dùng hoạt động thật của mạch,
  và giả định cả hai bản chạy ở 300 MHz.
- **Chưa kiểm trên VCU118 và trên board thật.** Chưa mô phỏng netlist sau route.

## 8. Việc cần chủ thiết kế quyết định

1. Chốt lại đặc tả. Phần đầu các chương vẫn ghi "đã chốt 2026-12-20" dù nội dung đã đổi.
2. D07 chưa được sửa, vì đợt này là thử nghiệm trên U200. Nếu đưa kết quả vào kế hoạch chính, D07 cần
   được cập nhật: hiện D07 chỉ cho thêm tầng pipeline khi VCU118 không đạt timing sau route.
3. Hình `figures/mem_kv_write.tex` vẽ thiết kế cũ và không chương nào dùng. Đề xuất xóa.
