# TinyLLM — Danh mục A-NUM

Danh mục 5A.2 theo [§2](../design/compute_core/02-so-hoc.md) và
[§6](../design/compute_core/06-hau-xu-ly.md). Các mốc ở cột cuối là nơi
lấy bằng chứng trên RTL thật theo [kế hoạch RTL](../plans/compute_core_rtl.md#chặng-5).
Kết quả phần mềm xem trong [sổ kết quả](compute_core_results.md).

Lấy khi valid và làn hữu ích trước cạnh; đọc giá trị giữ sau cạnh cập nhật.
Với P48, tổng bình phương và tổng E, lấy mỗi lần cập nhật, kể cả số hạng
cuối. Mỗi lần thu hẹp giữ giá trị cần mở rộng lại và so bit cao theo
DR-02-24. Với RNE, clamp và sat, so cả toán hạng rộng lẫn kết quả theo
đúng toán tử. Ghi đấu nối tín hiệu cụ thể vào hồ sơ khi chạy RTL tại mốc.
LAY/5F.1 lặp lại kiểm tra dùng chung với nhãn và mặt nạ thực của layer.

| DR | Tầng, đại lượng | Miền và điều kiện hiệu lực | Giá trị trước → sau thu hẹp hoặc đổi kiểu | Ca con, mốc, điểm lấy |
|---|---|---|---|---|
| DR-02-03,16,32–33 | Biên mã và ô chứa | Mỗi cổng hợp lệ, S8/S12/S16, E U8 và ID U16 | S8/S12 → S16 mở dấu; U8 → S12 mở 0; cổng cùng độ rộng giữ mã | NUM/5B.2 và EMB/NORM/FFN/ATT/HEAD 5E tại cổng nhận |
| DR-02-05,07 | RNE chia, abs(n), dư | d>0, cả hai dấu, min âm, dưới/hòa/trên nửa, thương chẵn/lẻ | n S(W) → abs U(W); r<d → 2r đủ bit; thương + carry → đặt lại dấu | NUM/5B.2, DIV/5E.3 tại so dư và kết quả |
| DR-02-06,08 | RNE dịch, bias và kết quả | s<0, s=0, 1≤s<W, s≥W, n nguyên có dấu | Dịch trái thêm −s bit; tổng n+bias+bit s ở S(max(W,s)+1) → S(W−s+1) nếu 1≤s<W; 0 nếu s≥W | NUM/5B.2, nửa âm/dương, carry, cực trị |
| DR-02-09 | Bão hòa | Sau RNE, tại min/max và vượt một mã hai phía | Đầu vào rộng để so cận → S8/S12/S16 | NUM/5B.2 và POST/5D.2, trước clamp và sat |
| DR-02-10,12–16 | M, s, s′, tích requant | M U16 [32768,65535] hoặc S25 với 2^23≤abs(M)<2^24; s theo bản | DDR S25/S7 → kiểu đúng; s′ U → phục hồi s có dấu; tích S(Wq+16/24), thêm −s bit khi dịch trái | PACK/G; NUM/5B.2, COEF/5C.3, giải mã và ngõ nhân/dịch |
| DR-02-16,30 | RMS unsigned và thay μ | Q, Mμ hợp lệ; thử μ=0 | Q×Mμ U64, dịch logic có carry; μ=0 → epsilon trước bitlen | NUM/5B.2; NORM/BAD 5E.1 |
| DR-02-20–22 | Tích Linear, P48, xả | A12×W8, 576/1536 tích; tích [−262016,262144]; tổng [−150921216,150994944]/[−402456576,402653184] | Tích → mở dấu vào từng lần cộng P48 → S30 → S32 giữ mã | MAC/5B.2 tại PE, ARRAY/5D.1 tại drn |
| DR-02-20–21 | Tích QK và P48 | Q8×K8, 64 tích; tích [−16256,16384]; tổng [−1040384,1048576] | Tích → P48 → S30 → S32 | MAC/5B.2; ATT/5E.3 tại drn |
| DR-02-20–21,23 | Tích PV và P48 | E8 U×V8 S; tích [−32640,32385]; tối đa 512 tích; abs(tổng con)≤128S | E mở 0; tích → P48 → S30 → S25 | MAC/5B.2; ATT/5E.3 tại drn |
| DR-02-24–28 | Cận nạp và thu hẹp | Dữ liệu hợp lệ theo từng dòng. Với BAD, theo dõi lịch | Rộng → mở lại và so giữ mã; kiểm LUT và s dẫn xuất theo từng bảng | PACK/G; LAY/5F.1; BAD-LỊCH/6C, từng bước và địa chỉ |
| DR-02-29,31 | Chặn phòng vệ | S=254/255/130560/130561; s xả 17/18/33/34, FFN 19/20/27/28; chỉ số ngoài miền | S sai →255; chặn s trước trừ 18/20 →0,0,15,15 hoặc 0,0,7,7; chặn trước cắt chỉ số | BAD/5D.2 và 5E.1/3/4 trước chia/nhân/tra bảng |
| DR-06-03–05,12 | Làn xả a, M, s′, aM, bias và y | a S30; M U16; s 18…33 | s S7 → U4; tích S46 → bias S47 → RNE S29 → sat S8/S12/S16 → S16 | PACK/G; POST/BAD 5D.2 từ lane đến sat |
| DR-06-09 | Tích cao và thấp khi xả | a_lo U17, phần cao có dấu, M U16 | Tích cao mở dấu khi dịch 17, thấp mở 0; tổng → aM S46 | POST/5D.2 trước RNE, ATT/5E.3 cho PV nối tiếp |
| DR-06-07–09 | A, R, k của PV | −128S≤A≤127S; R 65521…131040; k 12…21 | A S30 → S25 với bit cao là dấu; R U17 và k U5, offset k−12 | ATT/5E.3, đúng head/token tại lane và norm |
| DR-06-07–08 | AR, U, UM và context | abs(AR)≤1099251518720; abs(U)≤524164; abs(UM)≤34351087740 | AR S41 → RNE U_m S20 → S21 khi so; UM S36 → RNE → sat S12 → S16 | ATT/5E.3, từng RNE, context tại sat và ghi |
| DR-06-28–30 | Ω, τ, β, pΩ | p 0…511, j 0…31; Ω U26 [612,42722830]; τ U17 [0,131068]; β 1 bit mỗi C/S | pΩ U35 → pha U28; C cộng 2^26 lấy 28 bit thấp | PACK/G; ROPE/5E.2 pha tại N1 |
| DR-06-28,30 | σ, μ, i, f, i0/i1 | Cả bốn phần tư, biên gương, f≤262143 | Pha U28 → σ/μ hai bit, i U8 và f U18; địa chỉ τ 0…256 | ROPE/5E.2 trước cổng bảng |
| DR-06-28,30,41 | Δτ, fΔτ, Z, ±Z, g, C/S | Δτ [−805,805]; tích [−210691040,210687396]; Z≤34358689792 | S11×U18 → S29; τ mở rộng trước dịch; cộng S36 → Z U35; ±Z S36 → floor S16 g → g hoặc g+1 | ROPE/5E.2 tại N2, nội suy và bit sửa; PACK/G mọi vị trí |
| DR-06-32 | a+b, C+S, S−C, P0–P2 và tử | a+b [−256,254]; abs(C±S)≤65534; abs(Pi)≤8388352 | S9/S17 → từng P S24; P0−P1 hoặc P0+P2 S25 → n S24 | ROPE/5E.2 tại N1/N3 và tử, hai dấu và cực trị |
| DR-06-33 | abs(n), h, z, r | abs(n)≤8388352; z 0…33022; xét 16383/16384/32767 | abs U23 → h U8, z U16 → thương S10 abs≤256 | ROPE/5E.2 tại chia cả hai dấu |
| DR-06-34 | rM, s, y | M U16 đúng head, s 15…16; abs(rM)<2^24 | Tích S25 → RNE S11 → sat S8 của Q/K | ROPE/5E.2 tại N4 và result |
| DR-06-45 | Score và max | Key hợp lệ; hàng toàn âm, max đầu/cuối, loại cột đệm | S8 → max S8 theo từng cập nhật | ATT/5E.3 row và bộ đệm điểm |
| DR-06-49–50 | d, E, tổng E | d=0/127/128/255; key≤L_prev+t; S cuối 255…130560 | Hiệu S9 → U8; d<128 mới tra; E U8 → tổng rộng → U17 | ATT/5E.3 eg/exp/den, hai phía FIFO và E cuối |
| DR-06-53 | k, tử, dư và q | Mọi S hợp lệ; 17 bước; dư<S | bitlen → k U5; tử U33; dư dịch/trừ so U18 → U17; q U17 [65520,131040] | DIV/5E.3 div_in và từng tầng |
| DR-06-53 | 2 dư và R | Nhỏ/hòa/lớn hơn S, theo bit thấp q | 2 dư U18; q+carry → R U17 [65521,131040] | DIV/5E.3 div_out rồi ghép PV |
| DR-06-58 | Nhánh residual, tổng và y | qL/qR S16; embedding mở dấu S8; M U16; s trái 1…15, phải 6…18 | qM S32 → L S31, R S26 → tổng S32 → RNE g8 S24 → sat S16 | RES/5E.1/3/4 trước và sau từng bước |
| DR-06-68 | Bình phương, đóng góp bank, Q_t | y S16; y²≤2^30; tối đa 3 làn/bank và 576 kênh/token | y² U31 → đóng góp U32 → Q_t U40 ≤576·2^30 | RES/5E.1 square và sum_q, kênh cuối và mask |
| DR-06-71 | Q_t, Mμ, sμ, tích, μ | Q_t U40, Mμ U24 dương, sμ −6…19, epsilon=10995116 | Tích U64 → dịch có carry → cộng epsilon U70 với μ≥epsilon | NORM/5E.1 đầu bước 1 và trước bitlen |
| DR-06-71–72 | bitlen, e, s_w, w | μ hợp lệ, e âm lấy sàn; w rộng có thể bằng 262144 | bitlen−41 có dấu → e S5 [−9,14]; 24+2e tính S8 → [6,52]; ứng viên U19 → clamp U18 [65536,262143] | NORM/5E.1 trước và sau clamp |
| DR-06-73 | h, f, v, Δv, Δv f, tử và u | h 0…191, f 0…1023, v U14, Δv 16…126 | h U8/f U10; Δv U7; tích U17; tử U24 → một RNE → u U14 [8192,16383] | PACK/G toàn w; NORM/5E.1 địa chỉ và norm_u |
| DR-06-76 | qu, quMγ, sγ+14+e, y | q S16, u U14, Mγ S25 chuẩn hóa; s hiệu lực 20…60 | qu S30 → tích S54; s tính S8 → trừ 20 U6; RNE rộng → sat S12 → S16 | NORM/5E.1 norm_y và write, đúng token/kênh |
| DR-06-80 | qg, qu, i_SiLU và σ | S12; chọn đúng LUT layer, i 0…4095, làn bật | qg đảo bit 11 → U12; S12 mở dấu vào ô S16 | PACK/G SiLU; FFN/5E.4 đọc bảng và ghi product |
| DR-06-81 | P, PM, dịch và y FFN | P [−2048·2047,2048²], M U16, s 20…27 | P S24 → PM S39 → mở S40 trước RNE; s S7 → U3; sat S12 → S16 | FFN/BAD 5E.4 tại nhân, offset và write |
| DR-06-90 | W, Mv, sv, tích và x | W S8 đúng ID/k; M U16; s 15…18 | s S7 → U2; tích S24 → RNE S9 [−256,254] → sat S8 → S16 | EMB/5E.1 từ bản ghi tới emb_x và write |
| DR-06-90,94 | x² và Q_t embedding | emb_x_valid; x²≤2^14; tính cả kênh cuối | Bình phương U15 → Q_t U24 ≤576·2^14 → mở 0 U40 | EMB/5E.1 emb_x, square và sum_q |
