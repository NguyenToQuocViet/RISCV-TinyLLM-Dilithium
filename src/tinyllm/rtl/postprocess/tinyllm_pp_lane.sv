// Fixed-latency stages shared by ordinary requantization and PV.
module tinyllm_pp_lane (
    input logic clk, rst_n, kill, valid,
    input tinyllm_pkg::op_t op,
    input tinyllm_pkg::s30_t acc,
    input logic [15:0] mul,
    input logic [3:0] shift,
    input logic [16:0] recip,
    input logic [4:0] power,
    output logic sat_valid,
    output tinyllm_pkg::s16_t sat,
    output logic signed [19:0] normalized
);
    import tinyllm_pkg::*;
    typedef struct packed {
        op_t op;
        logic signed [12:0] high_acc;
        logic [15:0] mul;
        logic [3:0] shift;
    } factor_t;
    factor_t in_factor, a_factor, norm_factor, b_factor;
    logic pv, a_valid, norm_valid, b_valid;
    logic signed [24:0] a_left;
    logic signed [17:0] a_right;
    (* use_dsp = "yes" *) logic signed [42:0] mul_a;
    logic signed [40:0] a_product;
    logic [4:0] a_power;
    logic signed [40:0] norm_rne;
    logic signed [19:0] b_left;
    (* use_dsp = "yes" *) logic signed [36:0] mul_b;
    logic signed [35:0] b_product;
    logic [32:0] low_product, low_norm;
    logic signed [45:0] full_product, product_q, rounded;
    logic product_valid, rounded_valid;
    op_t product_op, rounded_op;
    logic [3:0] product_shift;
    s16_t clipped;
    logic signed [45:0] min_code, max_code;
    logic [5:0] amount;

    assign pv = op == OP_PV;
    assign in_factor = '{op:op, high_acc:$signed(acc[29:17]), mul:mul, shift:shift};
    assign a_left = pv ? $signed(acc[24:0]) : $signed({8'b0,acc[16:0]});
    assign a_right = pv ? $signed({1'b0,recip}) : $signed({2'b0,mul});
    assign mul_a = a_left * a_right;
    tinyllm_pipe #(.WIDTH($bits(factor_t)+41+5)) first_product (
        .clk, .rst_n, .kill, .in_valid(valid), .in_data({in_factor,mul_a[40:0],power}),
        .out_valid(a_valid), .out_data({a_factor,a_product,a_power})
    );
    tinyllm_rshift_rne #(.WIDTH(41), .SHIFT_W(5)) first_round (
        .clk, .rst_n, .kill, .in_valid(a_valid), .in_data(a_product),
        .shift(a_power), .out_valid(), .out_data(norm_rne)
    );
    tinyllm_pipe #(.WIDTH($bits(factor_t)+33+20)) align_products (
        .clk, .rst_n, .kill, .in_valid(a_valid), .in_data({a_factor,a_product[32:0],norm_rne[19:0]}),
        .out_valid(norm_valid), .out_data({norm_factor,low_norm,normalized})
    );
    assign b_left = norm_factor.op == OP_PV ? normalized : 20'(norm_factor.high_acc);
    assign mul_b = b_left * $signed({1'b0,norm_factor.mul});
    tinyllm_pipe #(.WIDTH($bits(factor_t)+33+36)) second_product (
        .clk, .rst_n, .kill, .in_valid(norm_valid), .in_data({norm_factor,low_norm,mul_b[35:0]}),
        .out_valid(b_valid), .out_data({b_factor,low_product,b_product})
    );

    assign full_product = b_factor.op == OP_PV ? 46'(b_product) :
                          (46'(b_product) <<< 17) + $signed({13'b0,low_product});
    tinyllm_pipe #(.WIDTH(46+$bits(op_t)+4)) combine_product (
        .clk, .rst_n, .kill, .in_valid(b_valid),
        .in_data({full_product,b_factor.op,b_factor.shift}),
        .out_valid(product_valid), .out_data({product_q,product_op,product_shift})
    );
    assign amount = 6'd18 + 6'(product_shift);
    tinyllm_rshift_rne #(.WIDTH(46), .SHIFT_W(6), .LAT(1)) second_round (
        .clk, .rst_n, .kill, .in_valid(product_valid), .in_data(product_q),
        .shift(amount), .out_valid(rounded_valid), .out_data(rounded)
    );
    tinyllm_pipe #(.WIDTH($bits(op_t))) round_op (
        .clk, .rst_n, .kill, .in_valid(product_valid), .in_data(product_op),
        .out_valid(), .out_data(rounded_op)
    );
    always_comb begin
        case (rounded_op)
            OP_O, OP_DOWN: begin min_code = -32768; max_code = 32767; end
            OP_GATE, OP_UP, OP_PV: begin min_code = -2048; max_code = 2047; end
            default: begin min_code = -128; max_code = 127; end
        endcase
        if (rounded < min_code) clipped = 16'(min_code);
        else if (rounded > max_code) clipped = 16'(max_code);
        else clipped = 16'(rounded);
    end
    tinyllm_pipe #(.WIDTH(16)) sat_register (
        .clk, .rst_n, .kill, .in_valid(rounded_valid), .in_data(clipped), .out_valid(sat_valid), .out_data(sat)
    );
endmodule
