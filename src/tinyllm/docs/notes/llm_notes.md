# Các file nguồn của SmolLM2-135M

`source.lock.json` ghi lại phiên bản model và mã kiểm tra (SHA-256) của từng file để biết bộ nguồn đang dùng có đúng phiên bản đã chọn hay không.

| File                        | Công dụng                                                                      |
| --------------------------- | -------------------------------------------------------------------------------- |
| `config.json`             | Chứa cấu hình và kích thước các thành phần của model.                 |
| `generation_config.json`  | Chứa thiết lập mặc định khi model sinh token.                              |
| `model.safetensors`       | Chứa các trọng số đã huấn luyện mà model dùng để tính toán.        |
| `merges.txt`              | Chứa quy tắc ghép các mảnh chữ khi tách văn bản thành token.           |
| `vocab.json`              | Ánh xạ các token với mã số tương ứng.                                   |
| `tokenizer.json`          | Chứa dữ liệu tokenizer để chuyển văn bản thành token và ngược lại.  |
| `tokenizer_config.json`   | Chứa thiết lập tokenizer, như cách xử lý văn bản và token đặc biệt. |
| `special_tokens_map.json` | Ghi tên và cách nhận diện các token đặc biệt, như token kết thúc.    |

# Các Ghi chú quan trọng

## Smoothing và requantization trong numerical contract

Phần này giải thích các công thức ở [§4.2 — Hệ số nhân–dịch và requantization](../design/numerical_contract_v1.md#numerical-contract-v1-4-2).

### Hệ số tham chiếu trước quantize A

SmoothQuant biến đổi activation và trọng số theo `x'[i] = x[i] / s[i]`, `W'[o,i] = W[o,i] * s[i]`. Trước lượng tử hóa, hai hệ số `s[i]` triệt tiêu trong từng tích nên kết quả Linear được bảo toàn.

Gọi `q_in[i]` là mã số nguyên đầu vào, `delta_in` là scale và `z_in` là zero-point. Giá trị thực mà mã đầu vào biểu diễn là `x[i]`. Sau smoothing, giá trị này được lượng tử hóa thành A với scale đích `delta_A`:

```text
Giá trị thực được biểu diễn:  x[i]  = delta_in * (q_in[i] - z_in)
Sau smoothing:               x'[i] = x[i] / s[i]
Đổi sang đơn vị mã A:        u[i]  = x'[i] / delta_A
```

Thay hai dòng đầu vào dòng cuối:

```text
u[i] = (q_in[i] - z_in) * delta_in / (s[i] * delta_A)
     = (q_in[i] - z_in) * c[i]

c[i] = delta_in / (s[i] * delta_A)
```

Do đó, `c[i]` là hệ số nhân lý tưởng để đưa mã đầu vào sang đơn vị mã A sau smoothing, trước rounding và clipping:

```text
qA[i] = clip(RNE(c[i] * (q_in[i] - z_in)), -2048, 2047)
```

Trong công thức này, `delta_in` chuyển mã đầu vào thành giá trị thực; chia `s[i]` thực hiện smoothing; chia `delta_A` chuyển giá trị sau smoothing sang đơn vị mã A12. `RNE` là làm tròn về số nguyên gần nhất, trường hợp chính giữa chọn số chẵn. Nếu scale đầu vào thay đổi theo feature thì dùng `delta_in[i]` thay cho `delta_in` trong hệ số tương ứng.

Ví dụ với `q_in=100`, `z_in=0`, `delta_in=0.02`, `s=4`, `delta_A=0.01`:

```text
x  = 100 * 0.02 = 2
x' = 2 / 4 = 0.5
qA = RNE(0.5 / 0.01) = 50

c  = 0.02 / (4 * 0.01) = 0.5
qA = RNE(100 * 0.5) = 50
```

Gọi là **hệ số tham chiếu** vì `c[i]` là tỷ lệ toán học cần thực hiện. Trong datapath số nguyên, hệ số được biểu diễn bằng multiplier–shift, chẳng hạn `c[i] ≈ M[i] / 2^r[i]`. Độ rộng `M`, miền dịch, độ rộng tích và vị trí rounding được quy định trong [§4.2 của numerical contract v1](../design/numerical_contract_v1.md#numerical-contract-v1-4-2); công thức tham chiếu không tự quyết định các thông số đó.

### Requantization và chuyển scale

**Requantization là chuyển một giá trị đã có biểu diễn số nguyên sang một biểu diễn số nguyên khác**, thường có scale hoặc số bit khác. Với zero-point bằng 0 ở cả đầu vào và đầu ra:

```text
q_out = clip(RNE(q_in * delta_in / delta_out), qmin_out, qmax_out)
```

Mục tiêu là giữ gần đúng giá trị thực đã biểu diễn:

```text
delta_out * q_out ≈ delta_in * q_in
```

Vì vậy, requantization không chỉ là ép kiểu hoặc cắt bit; hệ số chuyển đổi phải xét tỷ lệ giữa hai scale. Sai khác có thể phát sinh từ rounding, clipping và việc xấp xỉ hệ số bằng multiplier–shift.

Riêng accumulator Linear có scale `delta_A * delta_W[o]` và zero-point 0, nên hệ số chuyển sang scale output là:

```text
c_out[o] = delta_A * delta_W[o] / delta_out[o]
q_out[o] = clip(RNE(acc[o] * c_out[o]), qmin_out, qmax_out)
```

Smoothing rồi quantize A có thêm phép chia `s[i]` so với chuyển scale thông thường, vì vậy hệ số `c[i]` có thêm `s[i]` ở mẫu số. Gộp các hệ số này giúp hiện thực đường chuyển đổi bằng nhân và dịch số nguyên, thay vì phải tái dựng giá trị thực tại runtime.

## MIG: bộ điều khiển DDR4 trên FPGA AMD

Nguồn: kiến thức chung; cần đối chiếu tài liệu AMD PG150 (Memory IP cho UltraScale) và cấu hình MIG thực tế của board.

**MIG** (Memory Interface Generator) là IP của AMD sinh ra bộ điều khiển DDR cho FPGA. Logic người dùng không nói chuyện trực tiếp với chip DDR4 mà đi qua MIG. MIG làm ba việc:

- **Điều khiển chip DRAM:** mở và đóng hàng (activate, precharge), phát lệnh đọc/ghi, làm tươi định kỳ (refresh), và hiệu chỉnh thời gian tín hiệu lúc khởi động (calibration).
- **Đổi bus hẹp và nhanh thành bus rộng và chậm.** Chip DDR4 truyền 64 bit mỗi lần, 2400 triệu lần mỗi giây (DDR4-2400). Ở phía người dùng, MIG thường đưa ra bus 512 bit chạy ở xung nhịp giao diện `ui_clk` 300 MHz, tức bằng 1/4 xung nhịp bộ nhớ 1200 MHz.
- **Đưa ra giao diện người dùng:** giao diện riêng của MIG (native), hoặc giao diện AXI4 slave.

Băng thông đỉnh tính ở hai phía bằng nhau:

```text
Phía chip DDR4:     64 bit  × 2400 MT/s / 8 = 19,2 GB/s
Phía người dùng:   512 bit  ×  300 MHz  / 8 = 19,2 GB/s
```

Băng thông duy trì thấp hơn đỉnh vì refresh, đổi hàng khi truy cập nhảy cóc, và chuyển hướng giữa đọc và ghi. Dự án đang giả định khoảng 85% (16,3 GB/s) cho đọc tuần tự dài; con số thật phải đo trên board.

### Băng thông qua ba chặng: chip DDR, MIG, lõi

Băng thông = độ rộng × tần số. Dữ liệu đi qua ba chặng nối tiếp: chip DDR → MIG → lõi. Chặng hẹp nhất quyết định tốc độ.

- **Chip DDR:** 64 bit × 2400 MT/s = 19,2 GB/s. Đây là giới hạn trên.
- **MIG:** chạy chậm hơn chip 4 lần (300 MHz so với 1200 MHz). Chip truyền 2 lần mỗi chu kỳ của nó, nên MIG đưa ra bus rộng hơn 4 × 2 = 8 lần (512 bit) để giữ nguyên 19,2 GB/s.
- **Lõi:** nhận `MEM_DW` bit mỗi chu kỳ ở tần số `f_lõi`. Phải có `MEM_DW × f_lõi ≥ băng thông duy trì`, tức phần DDR thực sự cấp được, khoảng 70–90% của 19,2 GB/s.

Nếu `f_lõi` bằng tần số MIG thì `MEM_DW = 512` khớp hoàn toàn, không cần CDC. Nếu `f_lõi` thấp hơn thì phải thêm CDC, và chọn một trong hai cách: tăng `MEM_DW` (ví dụ 1024 bit), hoặc giữ 512 bit và chấp nhận trần thấp hơn (512 bit × 250 MHz = 16,0 GB/s).

Hệ quả cho lõi TinyLLM:

- `ui_clk` của MIG (300 MHz) khác xung nhịp lõi (mục tiêu 250 MHz), nên giữa MIG và lõi cần CDC. Việc này nằm ngoài lõi.
- Cổng 512 bit ở 250 MHz chỉ cho 16,0 GB/s, thấp hơn một chút so với 16,3 GB/s nói trên. Vì vậy độ rộng cổng bộ nhớ của lõi hoặc xung nhịp lõi phải được chọn theo băng thông đo được.

## Chia prefill thành đợt để giảm bộ đệm activation

Nguồn: *ước tính* từ dung lượng trọng số ở contract §13; xung nhịp 300 MHz, một kênh DDR4 đạt 16,3 GB/s; mảng $M \times 64$ PE. Chưa có số đo.

Để mỗi trọng số chỉ đọc từ DDR một lần cho mỗi layer, lõi phải giữ activation của **mọi** token trong lượt. Ở $T = 512$, bộ đệm activation cần khoảng 3 MiB (≈ 90 khối URAM). Cách giảm: chia prompt thành các đợt $C$ token. Mỗi đợt đọc lại trọng số, và bộ đệm chỉ cần chứa $C$ token.

| Đại lượng | Phép tính | Kết quả |
| --- | --- | --- |
| Đọc trọng số decoder một lần | 106.168.320 B / 16,3 GB/s | ≈ 6,5 ms |
| Tính một token qua mọi Linear | 106,17 M MAC / ($M \cdot 64 \cdot 300$ MHz) | ≈ 0,23 ms ($M = 24$); ≈ 0,17 ms ($M = 32$) |
| Số token tối thiểu mỗi đợt để tính lâu hơn đọc | 6,5 / 0,23; 6,5 / 0,17 | ≈ 28 ($M = 24$); ≈ 38 ($M = 32$) |
| Bộ đệm activation với $C = 64$ | 3 MiB × 64 / 512 | ≈ 0,4 MiB (≈ 11 khối URAM) |
| Byte DDR đọc thêm với $C = 64$ | (512 / 64 − 1) × 106 MB | ≈ 0,74 GB mỗi prompt 512 token |

: Cái giá của việc chia prefill thành đợt.

Kết luận:

- Khi $C \ge 40$, thời gian tính một đợt dài hơn thời gian đọc trọng số của đợt đó. DMA đọc trước trong lúc mảng tính, nên **thời gian prefill gần như không đổi**.
- Cái giá thật là **năng lượng**: DDR đọc lại trọng số $512 / C$ lần thay vì một lần.
- Nên chọn $C$ là bội của $M$ để không có tile lẻ, ví dụ $C = 72$ với $M = 24$, hoặc $C = 64$ với $M = 32$.
- Attention của đợt sau dùng K/V của các đợt trước đã nằm trong KV cache trên chip, giống như một lệnh có $L_{prev} > 0$, nên không cần thêm bộ nhớ.
- LM head chỉ tính cho token cuối, tức chỉ ở đợt cuối.

## Burst và nhịp trong AXI4

Nguồn: kiến thức chung về đặc tả AMBA AXI của Arm.

- **Nhịp** (beat) là một lần chuyển dữ liệu bằng đúng độ rộng bus dữ liệu. Với bus 512 bit, một nhịp chở 64 byte.
- **Burst** là một lần gửi địa chỉ kèm một chuỗi nhịp dữ liệu liên tiếp. Master gửi địa chỉ đầu và số nhịp; slave tự tính địa chỉ các nhịp sau. Nhờ vậy bus không phải gửi địa chỉ cho từng nhịp.
- Trường độ dài burst `AxLEN` (`ARLEN` cho đọc, `AWLEN` cho ghi) rộng 8 bit và mang giá trị số nhịp trừ 1. Vì vậy một burst kiểu INCR (địa chỉ tăng dần) có từ 1 đến 256 nhịp. AXI3 chỉ cho tối đa 16 nhịp. Hai kiểu burst còn lại là FIXED và WRAP, và chỉ được tối đa 16 nhịp.
- Một burst **không được vượt ranh giới 4 KiB**, tức các byte của nó phải nằm trọn trong một khối 4096 byte có địa chỉ đầu chia hết cho 4096.

Hai giới hạn cùng áp dụng. Số nhịp tối đa trong một khối 4 KiB phụ thuộc độ rộng bus:

| Độ rộng bus | Byte mỗi nhịp | Số nhịp cho 4 KiB | Một burst chứa trọn 4 KiB? |
| --- | --- | --- | --- |
| 64 bit | 8 | 512 | Không, vượt 256 nhịp; phải tách thành 2 burst |
| 128 bit | 16 | 256 | Có, vừa đúng giới hạn |
| 256 bit | 32 | 128 | Có |
| 512 bit | 64 | 64 | Có |

Đặc tả lõi TinyLLM dùng điều này như sau: lõi chỉ phát yêu cầu nằm trọn trong một khối 4 KiB và bus rộng ít nhất 128 bit. Khi đó mỗi yêu cầu của lõi ứng với đúng một burst AXI4, nên AXI master không phải chia yêu cầu.

### Độ rộng trường độ dài `MEM_LEN_W`

- `len` là trường độ dài của một yêu cầu bộ nhớ của lõi, mang giá trị **số từ trừ 1** (giống `AxLEN`). `MEM_LEN_W` là số bit của trường này.
- Một yêu cầu dài nhất 4 KiB, vì burst AXI4 không được vượt ranh giới 4 KiB. 4 KiB = 4096 byte × 8 = **32768 bit**.
- Số từ tối đa trong một yêu cầu là `32768 / MEM_DW`, nên `MEM_LEN_W = log2(32768 / MEM_DW)`.
- Ví dụ `MEM_DW = 512`: tối đa 64 từ, `len` chạy từ 0 tới 63, cần `log2(64) = 6` bit.

Con số 32768 không phải tùy chọn: nó chính là 4 KiB tính bằng bit.

### Chia một vùng dài thành các yêu cầu không vượt 4 KiB

Coi DDR là chuỗi các trang 4096 byte: `0x0000–0x0FFF`, `0x1000–0x1FFF`, … Mỗi yêu cầu chỉ được nằm trong một trang. Ví dụ ghi 10 000 byte:

| Địa chỉ gốc | Các yêu cầu (địa chỉ: độ dài) |
| --- | --- |
| `0x2000`, ở đầu trang | `0x2000`: 4096 · `0x3000`: 4096 · `0x4000`: 1808 |
| `0x2F80`, căn theo từ 64 byte nhưng ở giữa trang | `0x2F80`: **128** · `0x3000`: 4096 · `0x4000`: 4096 · `0x5000`: 1680 |

Khi địa chỉ gốc ở giữa trang, yêu cầu đầu chỉ được lấy phần còn lại của trang đó. Từ yêu cầu thứ hai trở đi, địa chỉ đã ở đầu trang nên cắt đều 4096. Một công thức dùng được cho mọi bước:

```text
độ dài yêu cầu = min(số byte còn lại, 4096 - (địa chỉ mod 4096))
```

`địa chỉ mod 4096` là 12 bit thấp của địa chỉ. Khi địa chỉ ở đầu trang, 12 bit này bằng 0 và công thức cho 4096. Vì vậy cùng một mạch (lấy 12 bit thấp, một phép trừ, một phép so sánh) xử lý được cả hai trường hợp.

Bắt địa chỉ gốc vùng ghi căn theo 4 KiB không bỏ được mạch này. Phía đọc vẫn cần nó, vì hàng embedding 576 byte nằm ở vị trí bất kỳ và có thể vắt qua hai trang. Phía ghi dùng chung mạch đó, nên đề xuất chỉ yêu cầu địa chỉ gốc vùng ghi căn theo từ (chưa chốt; chốt cùng các trường dữ liệu xuất của lệnh).
