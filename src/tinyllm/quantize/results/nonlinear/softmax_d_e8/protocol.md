# Giao thức so I · E8 và D · E8 (ghi trước khi có kết quả cuối, 2026-12-13)

Câu hỏi: chọn bảng mũ I (v1.1) hay D (tra trực tiếp) cho Softmax E8. Phần cứng hai bảng giống nhau
(128 ô × 8 bit mỗi đầu), nên chỉ quyết theo chất lượng. Chỉ dùng tập selection, không dùng heldout.

## A. Cấu hình có bị chọn theo I không

- Hiệu chỉnh thang dùng softmax FP32 (`ptq/calibration/intermediate.py`), không phụ thuộc I.
- Quyết định có I trong vòng đánh giá: sàng lọc độ rộng v1 (28 ứng viên, quick8 cửa sổ 0..7,
  quy tắc độ rộng nhỏ nhất có PPL tăng ≤ 1% so với combined_high). Chạy lại y hệt với D · P12
  (đợt cũ dùng P12). Chạy song song với I · P12 làm đối chứng, phải trùng số đã lưu.
- Nếu D chọn cùng độ rộng ở mọi nhóm: cấu hình hiện tại không thiên về I theo quy tắc chọn.
  Nếu khác: dựng thêm cấu hình theo lựa chọn của D và chấm D · E8 trên đó.
- Các bước v1.1 (smoothing chung, gộp smoothing, context/product 12 bit) là quyết định cấu trúc
  phần cứng, không chọn bằng so sánh độ chính xác giữa các phương án softmax.

## B. Chấm chính thức

- `ptq.evaluation.fast --mode full`, 4 luồng, không `--reuse`, cùng `artifact_fold`, cho
  I · P12 (phải trùng baseline v1.1), I · E8, D · P12, D · E8.
- Ngưỡng chặt v1.1 (§14.3). Báo thêm theo ngưỡng nới +8%.

## C. So theo cặp

- PPL64: hiệu NLL mỗi token theo cửa sổ (D − I), bootstrap 10.000 lần trên 64 cửa sổ, seed 1234, CI 95%.
- KV mở rộng: cả 64 cửa sổ, nạp trước 32 và 448 token, giải mã 64 token, lấy từ các hàng của lượt
  chạy đầy đủ (mã logits khi giải mã bằng cache trùng bit với lượt đầy đủ, đã kiểm trên 16 ca chuẩn).
  FP32 tính cùng cách; phải tái lập mốc FP32 của 8 ca chuẩn. Bootstrap theo cửa sổ như trên.
- PIQA: đếm câu chỉ một bên đúng, McNemar chính xác hai phía.
- Chẩn đoán: KL(FP32 ‖ biến thể) và đồng thuận top-1 trên 64 cửa sổ.

## D. Quy tắc chọn

1. Đủ điều kiện: qua mọi ngưỡng chặt chính thức (B).
2. Cả hai đủ điều kiện: chọn D chỉ khi D tốt hơn có ý nghĩa (CI 95% của D − I hoàn toàn dưới 0,
   hoặc McNemar p < 0,05 nghiêng về D) ở ít nhất một phép đo và không kém có ý nghĩa ở phép đo nào.
   Ngược lại giữ I (mốc hiện hành, phần cứng như nhau).
3. Chỉ một bên đủ điều kiện: chọn bên đó. Nếu bên trượt chỉ trượt KV 8 ca, qua KV mở rộng và CI của
   hiệu chứa 0, báo là ca sát ngưỡng để owner quyết, kèm điều 5 bước 7 của `plans/ptq_plan.md`.

## Thay đổi phạm vi theo owner (2026-12-13, trước khi có kết quả B/C)

Owner dừng đợt sàng lọc lại ở 13/29 bộ: 6/10 nhóm biên đã chạy cho cùng độ rộng với I và D, và độ
rộng đã gắn với đặc tả phần cứng. Chỉ chấm chính thức I · E8 và D · E8 (bỏ hai biến thể P12) cùng phần
so theo cặp C. Quy tắc D giữ nguyên.
