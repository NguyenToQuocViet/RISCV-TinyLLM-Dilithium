---
trang_thai: đã chốt
ngay_chot: 2026-12-20
---

# Phần 7. Lịch thực thi

## 7.1. Thứ tự và phụ thuộc

### 7.1.1. Vòng lặp của một lượt

**DR-07-01** Chỉ số token $t$ được đánh từ 0 trong mỗi lượt. Vị trí tương ứng trong KV cache
và bảng RoPE là $L_{prev}+t$. Các ký hiệu $U$ (mọi token của lượt), $z$ (token
cuối) và $J$ (tập token mà layer phải tính từ Q trở đi) theo
[mục 4.8.6](04-matmul-os-g.md#486-layer-cuối-khi-prefill). $J$ được xác định lại
khi vào mỗi layer.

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

Với các dòng nhân ma trận, thứ tự trên là thứ tự **phát toán hạng** vào mảng.
Cùng lúc đó, đường drain, khối hậu xử lý và DMA có thể đang xử lý công việc của
những dòng khác.

**DR-07-02** Mỗi layer tạo K và V của **mọi** token trong $U$, kể cả khi chỉ tính Q cho token
cuối. Ở lượt nối tiếp ($L_{prev}>0$), lõi chỉ đọc thêm phần KV đã có (các vị trí
trước $L_{prev}$) trong KV cache, không chạy lại embedding hay Linear cho các
token đó.

| Phép | Vòng lặp từ ngoài vào trong | Số lần với model đích |
|------|----------------|---------------------|
| Linear chung | Tile $j$, khối token $i$, kênh $k$ | Mỗi tile dùng cho $\lceil T/9\rceil$ khối trước khi giải phóng chỗ |
| Linear tách | Vòng $p$, kênh $k$ | Ba tile $3p+g$ chạy song song; mọi nhóm $g$ nhận cùng dãy token |
| gate, up | $a$, nhánh, rồi các vòng bên trong tile hoặc vòng tách | $a=j=0\ldots23$ khi chung, $a=p=0\ldots7$ khi tách |
| QK | Khối key $b$, chiều sau hoán vị | $\lceil L/64\rceil$ khối, 64 chiều mỗi khối |
| PV | Key hợp lệ | $L$ tích mỗi hàng và cột, kéo dài tới ít nhất 64 chu kỳ |
| LM head | Vòng, kênh | 256 vòng tách, chỉ $z$ |

: Vòng lặp của từng loại phép. Các chỉ số đều tăng từ 0. Trong một cặp gate/up,
mỗi nhánh chỉ chạy tile hoặc vòng $a$.

**DR-07-03** Chế độ của Linear được chọn theo số token **của phép**, không theo số token của
lượt. Với $T=2,3$, K và V của layer cuối vẫn dùng $T$ hàng mỗi nhóm, còn Q chỉ
bật hàng 0 của mỗi nhóm. Với $T\ge4$, bộ đệm trọng số đổi từ chế độ chung sang
chế độ tách giữa V và Q của layer cuối.

Ở các layer trước, mảng cũng chuyển sang chế độ tách để tính QK và PV, nhưng
việc này không làm thay đổi cách chứa W trong bộ đệm trọng số. Mỗi tile W chỉ
được đọc từ DDR một lần trong lượt.

### 7.1.2. Điểm chờ và chạy chồng lấp

**DR-07-04** Mảng nhận descriptor kế tiếp từ chu kỳ kết thúc của phép trước và phát bước đầu
của nó sớm nhất ở chu kỳ sau; khi mảng đang rỗi, bước đầu phát muộn hơn cạnh nhận
một chu kỳ. Trong mục này,
một kết quả được coi là đã ghi xong tại cạnh ghi cuối **ở đích**, gồm cả lần ghi
chiều thứ hai của Q, K và lần cập nhật tổng bình phương cuối. Phép phụ thuộc vào
kết quả đó được đọc sớm nhất ở cạnh kế tiếp.

| Bước được phép chạy | Điều kiện hoặc công việc chạy đồng thời |
|----------|----------------------------------|
| Embedding và DMA | Model đã sẵn sàng. DMA đọc bản ghi kế tiếp khi còn slot trống, đồng thời nạp W và hệ số |
| Mỗi RMSNorm | Đã đủ residual, tổng bình phương và hệ số. RMSNorm dùng riêng cả hai cổng của bộ đệm activation tới khi ghi xong A12 |
| Linear đầu sau RMSNorm | RMSNorm đã báo xong. Với Linear đầu layer, bộ điều phối phát thêm lệnh chép hệ số |
| Q, K, V kế nhau | Ba phép dùng chung A12 và không cần đợi phép trước ghi xong vào đích. Khi đổi chế độ hoặc `row_en`, mảng tự chờ tới khi rỗi |
| QK đầu layer | Q sau RoPE đã ghi đủ. K và V đã được bộ gom nhận hết và [KV cache đã ghi xong](03-du-lieu-bo-nho.md#324-kv-cache) |
| PV của $t$ | Bộ điều phối giao descriptor sau khi QK của $t$ phát xong chu kỳ kết thúc. Mảng chỉ lấy cặp $E,V$ khi FIFO E có dữ liệu. Đường drain PV chờ hệ số chuẩn hóa của đúng $(\ell,t)$ |
| QK của $t+1$ | PV của $t$ đã phát xong chu kỳ kết thúc. QK này có thể chạy trong lúc bộ chia và việc ghi context của $t$ chưa xong |
| O | Context cuối của $J$ đã được ghi. Đường drain O đọc residual qua cổng B trong lúc mảng đọc context qua cổng A |
| up của $a$ | Phát ngay sau gate của $a$. Chỉ entry drain up đầu tiên phải chờ tới khi mã SiLU đã được ghi xong |
| gate kế | Phát sau up của cặp trước. Không cần chờ ghi tích của cặp trước, vì hai cặp dùng các kênh khác nhau |
| down | Tích cuối của up cuối đã được ghi. Sau down, nửa hệ số được giải phóng mà không chờ ghi đích, nhưng RMSNorm kế tiếp vẫn phải đợi ghi xong residual và tổng bình phương |
| LM head | A12 của token cuối đã được ghi. Argmax xử lý ngay trên đường drain; nếu bật ghi logits, DMA ghi từng vòng |

: **DR-07-05** Phụ thuộc giữa các bước, ngoài điều kiện nhận cục bộ của từng khối.

Các khối phải chờ bằng tín hiệu sẵn sàng thực tế, không được thay bằng bộ đếm
thời gian.

**DR-07-06** Bộ đệm điểm chỉ giữ điểm của một token. Nếu $L>32$, FIFO E với độ sâu mặc định
không chứa được cả hàng. Vì vậy, bộ điều phối **không được chờ tạo hết $E$ hoặc
chia xong rồi mới phát PV**. PV phải lấy $E$ từ đầu hàng ngay khi có $E$ và V;
chỉ đường drain PV phải đợi bộ chia.

Ví dụ với $L_{prev}=62$, $T=4$: cả 30 layer đều ghi KV tại các vị trí 62…65. Ở
29 layer đầu, bốn token lần lượt dùng 63, 64, 65, 66 key, tức 1, 1, 2, 2 khối
QK. Layer 29 chỉ chạy QK và PV của $t=3$, dùng 66 key. Ở layer này, Linear tách
chỉ bật hàng 0, 3, 6, nhưng địa chỉ activation vẫn tính với $t=3$.

### 7.1.3. Khoảng dừng nhận W khi decode

Mục này xét lượt decode ($T=1$) ở 300 MHz với cấu hình mặc định, model đã nạp,
hệ số layer 0 có sẵn từ lượt trước và không xuất logits.

**DR-07-07** Khoảng dừng là số chu kỳ trống giữa hai lần mảng lấy W liên tiếp, không tính
hai chu kỳ lấy W ở hai đầu. Thời điểm lấy W của cả ba nhóm được tính theo cạnh
issue word của nhóm 0.
Gọi $t_w$ là khoảng dừng dài nhất do **lịch bên trong** lõi gây ra khi DDR cấp
dữ liệu kịp.

- Tính vào $t_w$: thời gian chờ đường drain, đổi cấu hình hàng và
  ghi vào đích.
- Đo riêng, không tính vào $t_w$: thời gian chờ W chưa về, chờ hệ số do DMA chưa
  nạp, khởi động, chờ token và nghẽn khi ghi logits. Các khoảng này vẫn được tính
  vào thời gian cả lượt. Khi có chúng, phải kiểm tra mức đầy thực tế của bộ đệm
  trọng số.

![Một layer decode, thời gian và mức đầy đệm W chỉ minh họa. Ô nét đứt là lúc mảng chờ. Chép là nạp hệ số theo head, residual và bảng mũ. V là ghi V, C là ghi context, dấu cộng là cộng residual.](figures/build/lich_layer.svg)

**DR-07-08** Bảng dưới đây là ngân sách cho đoạn từ V tới O ở $L=512$. QK và PV được tính
theo mốc phát của mảng. Khoảng đầu tiên gồm cả độ trễ từ lúc đọc W cuối của V
tới lúc phát toán hạng. Khoảng cuối kết thúc ngay trước cạnh issue W đầu
của O, nên không gồm độ trễ đọc của W này.

| Khoảng | Cách đếm | Ngân sách chu kỳ |
|-----------|--------------------------|-------|
| Từ sau W cuối của V tới trước QK | Phần K còn lại qua RoPE, drain V, ghi KV, đổi cấu hình hàng và chuẩn bị đọc | 320 |
| QK | Từ toán hạng đầu tới toán hạng cuối, 8 khối key liên tiếp | 512 |
| Từ sau QK tới trước PV | Chu kỳ kết thúc, drain điểm cuối, chốt max, đọc điểm, tạo $E$ đầu tiên và căn chỉnh với V | 160 |
| PV | 512 cặp E và V liên tiếp | 512 |
| Từ sau PV tới trước W đầu của O | Chu kỳ kết thúc, phần chia còn lại, drain, chuẩn hóa, ghi context và đổi cấu hình hàng | 224 |

: Ngân sách chu kỳ của đoạn từ V tới O. Đây là ngân sách thiết kế, chưa phải số
đo.

Mỗi khoảng chuyển phép trong bảng không tính chu kỳ đầu của phép kế tiếp. Drain
và đổi cấu hình hàng có thể diễn ra đồng thời. Khi đó, chỉ tính khoảng thời gian
thực tế trôi qua, không cộng hai lần.

Với $L$ nhỏ hơn, hai số 512 được thay bằng $64\lceil L/64\rceil$ cho QK và
$\max(L,64)$ cho PV. Giá trị cho PV đã gồm phần kéo dài của tile ngắn, nên không
cộng thêm phần này. Mọi chu kỳ trống
phát sinh thêm trong QK hoặc PV phải được cộng vào tổng. Giới hạn cần kiểm tra
là **1.728 chu kỳ** cho cả đoạn từ V tới O. Một khoảng trong bảng được phép vượt
ngân sách của nó nếu các khoảng khác bù lại.

| Khoảng còn lại | Ngân sách chu kỳ | Thành phần chính |
|---------------|-------|----------------------|
| O → gate đầu, down → Q kế hoặc LM head | 1.280 | **DR-07-09** Drain cuối, cộng residual, tổng bình phương và RMSNorm một token |
| up cuối → down | 576 | **DR-07-10** Drain và ghi tích cuối |
| Hai phép Linear liền nhau không chờ ghi | 1 | **DR-07-11** Chu kỳ kết thúc khi nguồn sẵn sàng và FIFO đủ chỗ |

: Ngân sách của các khoảng dừng còn lại, cho cấu hình mục tiêu.

**DR-07-12** Trong cùng một Linear, mảng phải phát liên tục nếu toán hạng sẵn sàng và FIFO drain
đủ chỗ.

**DR-07-13** Khi decode, mỗi layer có 21 descriptor Linear ($3+1+16+1$). Trong các lần
chuyển phép, có 17 lần chỉ cần chu kỳ kết thúc. Tổng ngân sách dừng nội bộ của mỗi layer,
kể cả lần chuyển sang layer sau hoặc LM head, là
$17+1.728+2\cdot1.280+576=4.881$ chu kỳ. Cộng thêm 18.432 chu kỳ lấy W được
23.313 chu kỳ, vẫn nhỏ hơn 55.296 chu kỳ cần để đọc W của layer ngay cả ở tốc độ
đỉnh 64 byte mỗi chu kỳ. Vì DMA đọc W trong lúc mảng dừng, không được cộng toàn
bộ thời gian dừng này vào thời gian đọc DDR.

Các ngân sách trên là giới hạn khi chọn độ trễ pipeline của RTL. Ví dụ với mức
1.280 chu kỳ: 64 entry residual cách nhau 6 chu kỳ chiếm $1+63\cdot6=379$ chu kỳ,
tính cả hai đầu. RMSNorm nhận dữ liệu trong $1+576$ chu kỳ. Phần còn lại là 324 chu kỳ cho phần không chồng lấp của đường drain, ghi, pipeline và điều
khiển.

Phải kiểm tra ngân sách với $L=1,63,64,65,511,512$ và trong trường hợp đường drain
bị chặn. Ngân sách này không phải thời hạn để hủy lệnh.

Trong khoảng dừng, DMA tiếp tục nạp W nếu bộ đệm còn chỗ. Khi chạy O, ba vòng
tách có $3\cdot576=1.728$ lần lấy W. Mỗi lần mảng lấy 192 byte, trong khi cổng
đọc đưa vào tối đa 64 byte mỗi chu kỳ. Nếu mảng chạy liên tục, sau
$196.608/(192-64)=1.536$ chu kỳ lượng dữ liệu giảm đi đã bằng cả dung lượng bộ
đệm. Nếu bộ đệm không có đủ dữ liệu từ trước, mảng phải chờ W sớm hơn thời điểm
này.

**DR-07-14** Việc giữ chỗ trong bộ đệm phải được kiểm tra theo
[mục 5.4.5](05-dma.md#545-điều-kiện-để-ddr-không-phải-chờ), kể cả khi luồng W bị
ngắt giữa các mẩu. Với $T>1$, bộ đệm được phép đầy trong lúc chạy attention hoặc
khi đọc lại tile. Khi đó DMA chờ chỗ được giải phóng và không đọc lại W từ DDR.

## 7.2. Gộp phép và tensor không lưu

**DR-07-15** Một số phép được gộp trên cùng đường xử lý để không phải lưu tensor trung gian.
Việc gộp vẫn phải giữ đúng thứ tự requant, làm tròn và bão hòa của numerical
contract. Khi đối chiếu, chỉ so các token mà lõi thật sự tính, theo $U$, $J$,
$z$, kể cả khi golden xuất thêm token.

| Đường | Dữ liệu giữ lại |
|----------|---------------------------------|
| Embedding, O và down | Residual và tổng bình phương. O và down được cộng trực tiếp vào residual khi drain rồi ghi đè mã cũ |
| RMSNorm | A12 cho nhóm Linear kế tiếp; ở lần cuối chỉ cho token $z$. Linear đọc trực tiếp A12, không đổi scale lần nữa |
| Q, K và V | Đầu ra Q và K đi thẳng sang RoPE; chỉ Q và K sau khi quay được lưu, theo chiều sau hoán vị. KV cache lưu V theo thứ tự gốc |
| QK và PV | Một hàng điểm QK, FIFO E, tổng $S$ và cặp chuẩn hóa. PV ghi context cho O |
| Gate và up | Gate ghi mã SiLU vào vùng product. Up ghi tích đè lên cùng ô, làm đầu vào cho down |
| LM head | Argmax giữ ID được chọn tới khi token ra được nhận. Logits chỉ được gom và ghi ra DDR khi lệnh yêu cầu |

: Dữ liệu được giữ lại ở mỗi đường xử lý.

**DR-07-16** Đầu ra Q, K trước RoPE và đầu ra của các Linear trước khi cộng residual hoặc
trước khối FFN không được ghi riêng vào bộ đệm activation hay DDR.
