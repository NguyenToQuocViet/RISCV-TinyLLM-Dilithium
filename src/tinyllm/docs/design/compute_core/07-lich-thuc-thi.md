---
trang_thai: đã chốt
ngay_chot: 2026-12-14
---

# Phần 7. Lịch thực thi

## 7.1. Thứ tự và phụ thuộc

### 7.1.1. Vòng lặp của một lượt

Chỉ số $t$ đánh từ 0 trong lượt. Vị trí trong KV cache và bảng RoPE là
$L_{prev}+t$. Gọi $U$ là dãy $0 \ldots T-1$ và $z=T-1$. Dãy $J$ chỉ gồm
$z$ ở layer cuối khi prefill, bằng $U$ trong mọi trường hợp khác.

```text
kiểm tra lệnh, nạp model nếu được yêu cầu
ghi embedding(U)
for layer = 0 .. n_L - 1:
    RMSNorm trước attention(U)
    if layer = n_L - 1 và T > 1:
        K(U), V(U), Q(z)
    else:
        Q(U), K(U), V(U)
    for t trong J tăng dần:
        L = L_prev + t + 1
        QK(t, L), PV(t, L)
    O(J) và cộng residual
    RMSNorm trước FFN(J)
    for a theo thứ tự tăng dần:
        gate(a, J), up(a, J)
    down(J) và cộng residual
RMSNorm cuối(z)
LM head(z), argmax và ghi logits nếu được yêu cầu
trả token
```

Các dòng nhân ma trận quy định thứ tự **phát toán hạng**. Xả, hậu xử lý và DMA
có thể đang xử lý các dòng khác. Mỗi layer tạo K và V của **mọi** token
trong $U$, kể cả khi chỉ tính Q cho token cuối. Ở lượt nối tiếp, chỉ đọc thêm
tiền tố KV, không chạy lại embedding hay Linear cho tiền tố.

| Phép | Vòng lặp từ ngoài vào trong | Số lần với model đích |
|---|---|---|
| Linear chung | Tile $j$, khối token $i$, kênh $k$ | Mỗi tile dùng cho $\lceil T/9\rceil$ khối trước khi trả chỗ |
| Linear tách | Vòng $p$, kênh $k$ | Ba tile $3p+g$ song song, mỗi nhóm $g$ nhận cùng dãy token |
| gate, up | $a$, nhánh, rồi các vòng bên trong tile hoặc vòng tách | $a=j=0\ldots23$ khi chung, $a=p=0\ldots7$ khi tách |
| QK | Khối key $b$, chiều vật lý | $\lceil L/64\rceil$ khối, 64 chiều mỗi khối |
| PV | Key hợp lệ | $L$ tích mỗi hàng và cột, kéo dài tới ít nhất 64 chu kỳ |
| LM head | Vòng, kênh | 256 vòng tách, chỉ $z$ |

: Thứ tự theo [mục 4.8](04-matmul-os-g.md#48-ánh-xạ-phép). Trong một cặp
gate/up, mỗi nhánh chỉ chạy tile hoặc vòng $a$. Các chỉ số đều tăng từ 0.

Chọn chế độ Linear theo số token **của phép**. Với $T=2,3$, K và V của
layer cuối vẫn dùng $T$ hàng mỗi nhóm, Q chỉ bật hàng 0 mỗi nhóm. Với
$T\ge4$, bộ đệm W đổi từ chung sang tách giữa V và Q của layer cuối.
Việc chuyển mảng sang tách để tính QK, PV ở các layer trước không đổi
cách chứa W. Mỗi tile W chỉ đọc từ DDR một lần trong lượt.

### 7.1.2. Điểm chờ và chạy chồng lấp

Mảng nhận mô tả kế theo [mục 4.10](04-matmul-os-g.md#410-mặt-tiếp-giáp-với-các-khối-khác).
Xung *phép xong* của mảng chỉ xác nhận mục cuối đã vào FIFO xả. Các điều kiện
ghi xong dưới đây tính từ cạnh ghi cuối **tại đích**, kể cả các lần ghi
nối tiếp do trùng bank. Phép đọc phụ thuộc sớm nhất ở chu kỳ sau cạnh đó.

| Bước được phép chạy | Điều kiện hoặc công việc chạy đồng thời |
|---|---|
| Embedding và DMA | Model đã sẵn sàng. DMA đọc bản ghi kế khi còn ngăn, đồng thời nạp W và hệ số theo [mục 5.2](05-dma.md#52-các-luồng) |
| Mỗi RMSNorm | Đủ residual, tổng bình phương và hệ số theo [mục 6.12](06-hau-xu-ly.md#612-rmsnorm). RMSNorm dùng riêng hai cổng activation tới khi ghi xong A12 |
| Linear đầu sau RMSNorm | RMSNorm báo xong. Với Linear đầu layer, khởi động cả lần chép hệ số theo [mục 6.3.2](06-hau-xu-ly.md#632-thanh-ghi-hệ-số-theo-head-và-bảng-mũ) |
| Q, K, V kế nhau | Dùng chung A12. Không đợi ghi đích giữa các phép. Khi đổi chế độ hoặc mặt nạ hàng, mảng tự chờ rỗi |
| QK đầu layer | Q sau RoPE đã ghi đủ, K và V đã tới các bộ gom và [KV cache ghi xong](03-du-lieu-bo-nho.md#324-kv-cache) |
| PV của $t$ | Giao mô tả sau khi kết thúc phát QK. Chỉ lấy cặp $E,V$ khi FIFO E có dữ liệu. Xả PV chờ hệ số chuẩn hóa đúng $(\ell,t)$ |
| QK của $t+1$ | Sau khi kết thúc phát PV của $t$. Có thể chạy trong khi chia và ghi context của $t$ |
| O | Đã ghi context cuối của $J$. Đường xả O đọc residual qua cổng B trong khi mảng đọc context qua cổng A |
| up của $a$ | Phát ngay sau gate. Chỉ chặn lần lấy mục xả up đầu tiên tới khi ghi xong mã SiLU theo [mục 6.13.2](06-hau-xu-ly.md#6132-nhận-mục-đọc-và-ghi) |
| gate kế | Phát sau up, không chờ ghi tích của cặp trước vì các kênh khác nhau |
| down | Đã ghi tích cuối của up cuối. Trả nửa hệ số theo [mục 5.5](05-dma.md#55-hệ-số-layer-và-nạp-sẵn-layer-0), vẫn đợi ghi residual và tổng bình phương trước RMSNorm kế |
| LM head | A12 cuối đã ghi. Argmax xử lý cùng đường xả, DMA ghi từng vòng nếu bật logits. Điều kiện trả token ở [mục 8.5](08-bo-dieu-phoi.md#85-hoàn-tất-và-báo-lỗi) |

: Phụ thuộc ngoài điều kiện nhận cục bộ của từng khối. Không dùng bộ đếm
thời gian thay tín hiệu sẵn sàng.

Bộ đệm điểm chỉ giữ một token. Nếu $L>32$, FIFO E mặc định không chứa
được cả hàng. Vì vậy **không chờ tạo hết E hoặc chia xong mới phát PV**.
PV lấy từ đầu hàng ngay khi có E và V. Chỉ đường xả PV đợi bộ chia.
[Mục 6.10.4](06-hau-xu-ly.md#6104-thứ-tự-theo-token) quy định lúc trả
từng tài nguyên cho token sau.

Ví dụ $L_{prev}=62$, $T=4$. Ba mươi layer đều ghi KV tại 62…65.
Ở 29 layer đầu, bốn token lần lượt dùng 63, 64, 65, 66 key, tức 1, 1, 2, 2
khối QK. Layer 29 chỉ chạy QK và PV của $t=3$, dùng 66 key. Địa chỉ
activation vẫn dùng $t=3$, dù Linear tách lúc này chỉ bật hàng 0, 3, 6.

### 7.1.3. Khoảng dừng nhận W khi decode

Xét $T=1$, model đã nạp, có sẵn hệ số layer 0 từ lượt trước, không xuất
logits. Dùng cấu hình mặc định ở 300 MHz. Đo khoảng trống giữa hai lần
mảng lấy W liên tiếp, bỏ hai chu kỳ lấy W ở hai đầu. Lấy mốc nhóm 0 cho
cả ba nhóm tại lúc dành từ theo [mục 5.4.2](05-dma.md#542-chế-độ-tách). Gọi $t_w$ là khoảng dài nhất do
**lịch bên trong** khi các nguồn DDR theo kịp. Đếm cả thời gian chờ đường
xả, đổi hàng và ghi đích. Tách riêng chờ W chưa về, thiếu hệ số do DMA,
khởi động, chờ token và nghẽn ghi logits. Các khoảng này vẫn tính vào
thời gian cả lượt và phải kiểm tra mức đầy thực ở [mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ).

![Một layer decode, thời gian và mức đầy đệm W chỉ minh họa. Ô nét đứt là lúc mảng chờ. Chép là nạp hệ số theo head, residual và bảng mũ. V là ghi V, C là ghi context, dấu cộng là cộng residual.](figures/build/lich_layer.svg)

Ở $L=512$, giữa V và O, dùng mốc phát của mảng cho QK và PV.
Tính độ trễ đọc W cuối V tới lúc phát. Dừng đếm ngay trước lúc dành W
đầu O, không đếm thêm độ trễ đọc W đầu O.

| Khoảng | Cách đếm | Ngân sách chu kỳ |
|---|---|---|
| Sau W cuối V tới trước QK | K còn lại sau RoPE, xả V, ghi KV, đổi hàng và chuẩn bị đọc | 320 |
| QK | Từ toán hạng đầu tới cuối, 8 khối liên tiếp | 512 |
| Sau QK tới trước PV | Kết thúc, xả điểm cuối, chốt max, đọc điểm, tạo E đầu và căn với V | 160 |
| PV | 512 cặp E và V liên tiếp | 512 |
| Sau PV tới trước W đầu O | Kết thúc, chia phần còn lại, xả, chuẩn hóa, ghi context và đổi hàng | 224 |

: Ngân sách thiết kế, chưa phải số đo. Các khoảng chuyển phép không tính chu kỳ
đầu của phép kế. Khi xả và đổi hàng cùng chạy, chỉ đếm thời gian đã trôi qua.

Với $L$ nhỏ hơn, thay hai số 512 bằng $64\lceil L/64\rceil$ và
$\max(L,64)$, tính phần kéo dài PV một lần. Mọi chu kỳ trống phát sinh
thêm trong QK hoặc PV phải cộng vào tổng. Giới hạn kiểm tra là **1.728
chu kỳ** cho cả đoạn V → O, cho phép bù giữa các hàng trong bảng.

| Khoảng còn lại | Ngân sách chu kỳ | Thành phần chính |
|---|---|---|
| O → gate đầu, down → Q kế hoặc LM head | 1.280 | Xả cuối, cộng residual, tổng bình phương và RMSNorm một token |
| up cuối → down | 576 | Xả và ghi tích cuối |
| Hai phép Linear liền nhau không chờ ghi | 1 | Chu kỳ kết thúc khi nguồn sẵn sàng và FIFO đủ chỗ |

: Cận cho cấu hình mục tiêu. Trong cùng Linear, phát liên tục nếu toán
hạng sẵn sàng và đủ chỗ xả.

Với decode có 21 mô tả Linear mỗi layer
($3+1+16+1$), trong đó 17 lần chuyển chỉ cần chu kỳ kết thúc.
Tổng ngân sách dừng nội bộ mỗi layer, kể cả chuyển sang layer sau
hoặc LM head, là $17+1.728+2\cdot1.280+576=4.881$ chu kỳ.
Cộng 18.432 chu kỳ lấy W được 23.313 chu kỳ, nhỏ hơn 55.296 chu kỳ
cần để đọc W của layer ngay ở đỉnh 64 byte mỗi chu kỳ. Không cộng
toàn bộ thời gian dừng này vào thời gian đọc DDR.

Đối chiếu khi chọn độ trễ RTL theo [mục 4.9](04-matmul-os-g.md#49-số-chu-kỳ-và-throughput)
và [mục 6.4](06-hau-xu-ly.md#64-lấy-mục-và-giữ-chỗ). Ví dụ, 64 mục residual
cách nhau 6 chu kỳ chiếm $1+63\cdot6=379$ chu kỳ tính cả hai đầu. Sau
379 chu kỳ này và $1+576$ chu kỳ nhận dữ liệu của RMSNorm, còn 324 chu kỳ
trong mức 1.280 cho phần không chồng lấp của đường xả, ghi, pipeline và
điều khiển. Phải kiểm tra cả $L=1,63,64,65,511,512$ và trường hợp
đường xả bị chặn. Ngân sách không phải thời hạn hủy lệnh.

Trong khoảng dừng, DMA tiếp tục nạp W nếu còn chỗ. Khi chạy O, ba vòng tách có
$3\cdot576=1.728$ lần lấy W. Mỗi lần lấy 192 byte, trong khi cổng đọc
đưa vào tối đa 64 byte mỗi chu kỳ. Nếu chạy liên tục, sau
$196.608/(192-64)=1.536$
chu kỳ lượng rút ròng đã bằng cả dung lượng vật lý. Nếu không có đủ
dữ liệu, mảng chờ nguồn sớm hơn. Kiểm tra chỗ giữ theo
[mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ), kể cả khi
luồng W bị ngắt giữa các mẩu. Với $T>1$, bộ đệm được phép đầy trong
attention hoặc khi đọc lại tile. DMA chờ trả chỗ, không đọc lại W từ DDR.

## 7.2. Gộp phép và tensor không lưu

Hai phép nhân ma trận chạy nối tiếp trên cùng mảng phải lưu tensor trung gian.
Nếu hàm phi tuyến nhận kết quả ngay khi xả, có thể bỏ lần lưu này.

Gộp phép giữ nguyên số học khi giữ đủ các bước làm tròn và bão hòa đúng
thứ tự. Bỏ hoặc đổi chỗ bước làm tròn là thay đổi số học, phải vào numerical
contract trước khi hiện thực ([mục 2.1](02-so-hoc.md#21-phiên-bản-số-học)).

Ở layer cuối khi prefill ([mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill)),
lõi chỉ tạo các boundary sau RMSNorm trước attention cho token $T - 1$, trừ mã K
và V. Golden vẫn xuất các boundary này cho mọi token; testbench chỉ so token
$T - 1$.

### 7.2.1. Đầu ra của matmul engine

[Nhân–dịch và bão hòa khi xả](06-hau-xu-ly.md#62-nhândịch-khi-xả) giữ đúng
[mã từng boundary](02-so-hoc.md#261-module-tạo-và-module-nhận).
Golden so mọi đầu ra trong bảng tại [điểm quan sát](06-hau-xu-ly.md#68-điểm-quan-sát).
Với V và context, so thêm tại nơi lưu.

“Không lưu” nghĩa là không ghi vào bộ đệm activation hay DDR.
[Khối theo phép](06-hau-xu-ly.md#67-chỗ-dành-cho-khối-theo-phép) vẫn được
giữ một phần trong bộ đệm riêng.

| Tên trong bộ tham số | Nơi lưu hoặc xử lý trực tiếp |
|-------------------|-------------------------|
| `self_attn.q_proj.output` | Không lưu, chuyển vào khối RoPE |
| `self_attn.k_proj.output` | Không lưu, chuyển vào khối RoPE rồi đổi thang về mã K |
| Mã V (8 bit, ngoài danh sách boundary) | KV cache |
| `self_attn.score` | Không ghi vào bộ đệm activation. Bộ đệm điểm giữ một hàng tới khi khối tạo E đọc xong |
| `self_attn.context` | Vùng context của bộ đệm activation |
| `self_attn.o_proj.output`, `mlp.down_proj.output` | Không lưu, cộng residual |
| `mlp.gate_proj.output` | Không lưu, chuyển vào khối FFN để tra SiLU |
| `mlp.up_proj.output` | Không lưu, chuyển vào khối FFN để nhân hai nhánh |
| `lm_head.output` | Không lưu trên chip, chuyển vào khối argmax. Khi lệnh yêu cầu, ghi ra vùng ghi logits qua bộ đệm logits |

: Đầu ra khi xả. Tên theo layer lược tiền tố `model.layers.`$\ell$`.`.

Với Q và K, cột vật lý $c$ là chiều $\pi(c)$ của head
([mục 3.1.3](03-du-lieu-bo-nho.md#313-trọng-số-decoder)).

### 7.2.2. Đầu vào Linear và residual

Bộ cấp cạnh trái đọc trực tiếp A12, không thêm lượt đổi scale.
[Smoothing đã gộp vào khối tạo A12](02-so-hoc.md#22-biểu-diễn-số).

| Tensor | Nơi lưu | So với golden |
|---|---|---|
| Đầu ra RMSNorm trước attention, trước FFN | Vùng đầu vào Linear | Đầu ra bước 2 của khối RMSNorm |
| Đầu ra RMSNorm cuối | Vùng đầu vào Linear, chỉ token $T - 1$ | Đầu ra bước 2 của khối RMSNorm, chỉ token $T - 1$ |
| Residual sau attention, sau FFN | Vùng residual; phép cộng sau ghi đè tại chỗ | Đầu ra khối residual |

: Tensor của RMSNorm và residual. Điểm so ở
[mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

Tên trong bộ tham số, theo thứ tự các hàng của bảng: `input_layernorm.output` và
`post_attention_layernorm.output`; `model.norm.output`; `residual_after_attention`
và `residual_after_ffn`.

### 7.2.3. Attention

| Tensor | Nơi lưu | Điểm so |
|---|---|---|
| `self_attn.query_post_rope` | Vùng Q của bộ đệm activation, theo chiều vật lý | Đầu ra khối RoPE |
| Mã K sau RoPE (ngoài danh sách boundary) | KV cache, theo chiều vật lý | Đầu ra khối RoPE |
| Giá trị mũ $E$ | Không lưu; đi qua FIFO E tới bộ cấp cạnh trái | Đầu vào FIFO E |
| $S$, $(R, k)$ của mỗi token và head | Thanh ghi $S$ giữ, thanh ghi chuẩn hóa | Đầu vào và đầu ra bộ chia |

: Tensor của attention ngoài đầu ra khi xả. Điểm so ở
[mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

$E$, $S$, $R$, $k$ là biến nội bộ của softmax, không phải boundary, và không có
trong dữ liệu xuất của golden. Testbench tính giá trị mong đợi của chúng theo
[mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

### 7.2.4. FFN, embedding và logits

| Tensor | Nơi lưu | Điểm so |
|---|---|---|
| `mlp.silu_output` | Vùng product, từ lúc xả gate tới lúc xả up cùng tile ghi đè | Mục ra của khối FFN khi xả gate |
| `mlp.gate_product` | Vùng product, tới hết down | Mục ra của khối FFN khi xả up |
| `model.embed_tokens.output` | Vùng residual, tới khi xả O của layer 0 ghi đè | Đầu ra khối ghi embedding |
| `lm_head.output` | Không lưu trên chip; vùng ghi logits trong DDR khi lệnh yêu cầu | Đầu ra tầng bão hòa; vùng ghi logits |
| Token được chọn (ngoài danh sách boundary) | Thanh ghi của khối argmax tới khi cổng token nhận | `tok_out_id` |

: Tensor của FFN, embedding và LM head. Tên theo layer lược tiền tố
`model.layers.`$\ell$`.`. Điểm so ở [mục 6.8](06-hau-xu-ly.md#68-điểm-quan-sát).

Hai mã của FFN được so theo token và kênh, dù chúng cùng nằm ở một phần tử của
vùng product. Golden không xuất token được chọn; testbench tính argmax của logits
golden với quy tắc hòa chọn ID nhỏ nhất.
