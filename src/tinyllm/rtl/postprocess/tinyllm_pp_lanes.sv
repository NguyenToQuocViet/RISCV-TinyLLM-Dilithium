// Fixed-latency requantization of one column. PV rows are normalized first.
// Both roundings add half inside the DSP, shift, and clear the low bit on a tie.
module tinyllm_pp_lanes #(
    parameter int ROWS = tinyllm_pkg::ARR_ROWS,
    localparam int LAT = tinyllm_pkg::PP_LANE_LAT
) (
    input logic clk, rst_n, clear, valid,
    input tinyllm_pkg::op_t op,
    input logic [ROWS-1:0][29:0] acc,
    input logic [ROWS-1:0][15:0] mul,
    input logic [ROWS-1:0][3:0] shift,
    input logic [ROWS-1:0][16:0] recip,
    input logic [ROWS-1:0][4:0] power,
    output logic sat_valid,
    output logic [ROWS-1:0][15:0] sat
);
    import tinyllm_pkg::*;
    // en[n] loads stage n+1. Data registers move only for a valid item.
    logic [LAT-1:0] en;
    logic [LAT-1:1] en_q;
    // Item kind along the pipeline: PV, 16-bit result, 8-bit result.
    logic [10:0] pv, wide, narrow;
    logic [10:1] pv_q, wide_q, narrow_q;
    assign en = {en_q,valid};
    assign pv = {pv_q,op == OP_PV};
    assign wide = {wide_q,op == OP_O || op == OP_DOWN};
    assign narrow = {narrow_q,!(op inside {OP_O,OP_DOWN,OP_GATE,OP_UP,OP_PV})};
    always_ff @(posedge clk) begin
        en_q <= rst_n && !clear ? en[LAT-2:0] : '0;
        sat_valid <= rst_n && !clear && en[LAT-1];
        pv_q <= pv[9:0];
        wide_q <= wide[9:0];
        narrow_q <= narrow[9:0];
    end

    for (genvar m = 0; m < ROWS; ++m) begin : g_lane
        logic signed [24:0] left_a;
        logic [16:0] right_a;
        logic [4:0] bias_index;
        logic [3:0] norm_1, norm_2, norm_3;
        logic [1:0] norm_4;
        logic [32:0] bias_a;
        logic signed [42:0] mul_a;
        (* use_dsp = "yes" *) logic signed [42:0] product_a;
        logic signed [22:0] coarse_a;
        logic tie_a, zero_a4, zero_a5;
        logic [16:0] carry_4, carry_5;
        logic signed [19:0] normalized, next_normalized;
        logic [15:0] mul_b;
        logic signed [36:0] m_b;
        logic [32:0] c_b;
        (* use_dsp = "yes" *) logic signed [36:0] product_b;
        logic zero_a6, zero_a7;
        logic signed [29:0] value;
        logic value_zero;
        logic signed [18:0] coarse, fine;
        logic negative_9, negative_10, high_9, high_10, tie_9;
        logic overflow;
        logic [15:0] mul_d;
        logic signed [12:0] high_acc;
        logic [3:0] shift_5, shift_8, shift_9;

        tinyllm_delay #(.WIDTH(16), .LAT(4)) mul_delay (.clk, .in_data(mul[m]), .out_data(mul_d));
        tinyllm_delay #(.WIDTH(13), .LAT(3)) acc_delay (.clk, .in_data(acc[m][29:17]), .out_data(high_acc));
        tinyllm_delay #(.WIDTH(4), .LAT(5)) shift_first (.clk, .in_data(shift[m]), .out_data(shift_5));
        tinyllm_delay #(.WIDTH(4), .LAT(3)) shift_second (.clk, .in_data(shift_5), .out_data(shift_8));

        // The first product is accumulator times reciprocal, or the low half of
        // accumulator times multiplier. The bias is half of the coming shift.
        always_ff @(posedge clk) begin
            if (en[0]) begin
                left_a <= {acc[m][24:17] & {8{pv[0]}},acc[m][16:0]};
                right_a <= pv[0] ? recip[m] : {1'b0,mul[m]};
                bias_index <= pv[0] ? power[m] - 5'd12 : 5'(shift[m]) + 5'd6;
            end
            norm_1 <= pv[0] ? 4'(power[m] - 5'd12) : 4'd12;
            norm_2 <= norm_1;
            norm_3 <= norm_2;
            norm_4 <= norm_3[1:0];
            // Free-running, else synthesis splits the adder from the multiplier. The held
            // operands keep these registers still between items.
            mul_a <= left_a * $signed({1'b0,right_a});
            for (int b = 11; b < 33; ++b) bias_a[b] <= bias_index == 5'(b-11);
            product_a <= mul_a + $signed({10'b0,bias_a[32:11],11'b0});
        end

        // Shift by 12, 16 or 20, then by 0 to 3. The free leg carries the high
        // accumulator half of ordinary items to the second multiplier.
        always_comb begin
            next_normalized = 20'(coarse_a >>> norm_4);
            if (tie_a)
                case (norm_4)
                    2'd0: next_normalized[0] = 0;
                    2'd1: next_normalized[0] = coarse_a[1] && coarse_a[0];
                    2'd2: next_normalized[0] = coarse_a[2] && |coarse_a[1:0];
                    default: next_normalized[0] = coarse_a[3] && |coarse_a[2:0];
                endcase
        end
        always_ff @(posedge clk) begin
            if (en[3]) begin
                case (norm_3[3:2])
                    2'd0: coarse_a <= product_a[34:12];
                    2'd1: coarse_a <= product_a[38:16];
                    2'd2: coarse_a <= product_a[42:20];
                    default: coarse_a <= 23'(high_acc);
                endcase
                tie_a <= pv[3] && product_a[11:0] == 0 &&
                         (norm_3[3:2] == 0 || product_a[15:12] == 0) &&
                         (!norm_3[3] || product_a[19:16] == 0);
                carry_4 <= product_a[33:17];
                zero_a4 <= product_a[16:0] == 0;
            end
            if (en[4]) begin
                normalized <= next_normalized;
                mul_b <= mul_d;
                carry_5 <= carry_4;
                zero_a5 <= zero_a4;
            end
            // Second product: the low part arrives as a carry-in at bit 17.
            if (en[5]) begin
                m_b <= normalized * $signed({1'b0,mul_b});
                c_b[16:0] <= pv[5] ? 17'd0 : carry_5;
                for (int b = 0; b < 16; ++b) c_b[17+b] <= pv[5] && shift_5 == 4'(b);
                zero_a6 <= zero_a5;
            end
            if (en[6]) begin
                product_b <= m_b + $signed({4'b0,c_b});
                zero_a7 <= zero_a6;
            end
            if (en[7]) begin
                value <= pv[7] ? 30'(product_b >>> 17) : 30'(product_b);
                value_zero <= pv[7] ? product_b[16:0] == 0 : zero_a7;
            end
            shift_9 <= shift_8;
        end

        // Bits lost above the 19-bit window only matter for saturation.
        always_ff @(posedge clk) begin
            if (en[8]) begin
                case (shift_8[3:2])
                    2'd0: coarse <= 19'(value >>> 1);
                    2'd1: coarse <= 19'(value >>> 5);
                    2'd2: coarse <= 19'(value >>> 9);
                    default: coarse <= 19'(value >>> 13);
                endcase
                negative_9 <= value[29];
                high_9 <= (shift_8[3:2] == 0 && value[22:19] != {4{value[29]}}) ||
                          (!shift_8[3] && value[26:23] != {4{value[29]}}) ||
                          (shift_8[3:2] != 3 && value[28:27] != {2{value[29]}});
                tie_9 <= value_zero && !value[0] && (shift_8[3:2] == 0 || value[4:1] == 0) &&
                         (!shift_8[3] || value[8:5] == 0) && (shift_8[3:2] != 3 || value[12:9] == 0);
            end
            if (en[9]) begin
                fine <= coarse >>> shift_9[1:0];
                if (tie_9)
                    case (shift_9[1:0])
                        2'd0: fine[0] <= 0;
                        2'd1: fine[0] <= coarse[1] && coarse[0];
                        2'd2: fine[0] <= coarse[2] && |coarse[1:0];
                        default: fine[0] <= coarse[3] && |coarse[2:0];
                    endcase
                negative_10 <= negative_9;
                high_10 <= high_9;
            end
            if (en[10])
                for (int b = 0; b < 16; ++b)
                    sat[m][b] <= !overflow ? fine[b] :
                        negative_10 ^ (b < 7 || (b < 11 && !narrow[10]) || (b < 15 && wide[10]));
        end
        assign overflow = high_10 || fine[18:15] != {4{negative_10}} ||
            (!wide[10] && fine[14:11] != {4{negative_10}}) ||
            (narrow[10] && fine[10:7] != {4{negative_10}});
    end
endmodule
