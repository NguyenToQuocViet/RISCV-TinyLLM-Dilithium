module tinyllm_rope (
    input logic clk, rst_n, clear,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    input logic [24:0][31:0] scale_data,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output tinyllm_pkg::pp_item_t result
);
    import tinyllm_pkg::*;
    localparam int P0_DELAY = 5, ROPE_LAT = 26;
    typedef struct packed {
        logic [3:0] lane;
        logic signed [7:0] a, b;
        logic [15:0] mul;
        logic shift;
    } lane_t;
    typedef struct packed {
        logic [17:0] fraction;
        logic negative, sine, beta;
    } phase_tag_t;

    pp_item_t even, pair_hold, pair_item, out_meta;
    logic [25:0] omega_hold, pair_omega;
    logic [4:0] position_in_pair;
    logic even_valid, odd_valid, launch, phase_valid, tau_valid, interpolation_valid, cs_valid;
    logic [3:0] lane;
    logic [4:0] head;
    logic [8:0] position;
    logic [31:0] scale;
    lane_t launched, rotation;
    logic [27:0] raw_phase, sine_phase, phase;
    logic sine, beta, sine_beta;
    logic [8:0] tau_index;
    phase_tag_t tau_tag, interp_tag, current_cs;
    logic signed [10:0] tau_difference;
    logic signed [28:0] interpolation;
    logic [16:0] tau_first;
    logic signed [35:0] z, signed_z;
    logic signed [15:0] floor_value, cs, cosine, sine_hold;
    logic correction;
    logic rotate_first, rotate_second;
    logic [3:0] rotation_lane, product_lane, rescale_lane, code_lane;
    logic signed [7:0] a, b, a_hold, n3_left;
    logic signed [16:0] n3_right;
    logic [15:0] mul_hold, product_mul;
    logic shift_hold, product_shift;
    logic signed [8:0] ab_sum;
    logic signed [16:0] cs_sum, cs_difference;
    logic signed [26:0] n1_left;
    logic signed [17:0] n1_right;
    logic signed [44:0] n1_product;
    logic signed [23:0] n3_product, p0_hold;
    logic product_valid, product_second, code_valid, scaled_valid, output_second;
    logic signed [24:0] numerator;
    logic [22:0] magnitude;
    logic [15:0] folded;
    logic signed [9:0] quotient, rounded;
    logic signed [25:0] scaled;
    logic signed [7:0] code;
    logic [8:0][15:0] pair_result;

    assign even_valid = sat_valid && !sat.col[0];
    assign odd_valid = sat_valid && sat.col[0];
    assign launch = odd_valid || (position_in_pair != 0 && !position_in_pair[0]);
    assign pair_item = odd_valid ? sat : pair_hold;
    assign lane = odd_valid ? 4'd0 : position_in_pair[4:1];
    assign head = pair_item.tag.split ? 5'(int'(pair_item.tag.index)*3 + int'(lane)/3) :
                                       5'(pair_item.tag.index);
    assign position = mem.start_prev[8:0] + linear_token(pair_item.tag,int'(lane));
    assign scale = scale_data[5'(pair_item.tag.op == OP_Q ? 9 : 18) + head];
    assign launched = '{lane, $signed(even.data[lane][7:0]),
                        $signed(pair_item.data[lane][7:0]),scale[15:0],$signed(scale[31:25]) >= 7'sd16};
    // Even-column data for lanes 1–8 must survive acceptance of the next even column.
    logic [8:0][15:0] pair_even;
    assign a = launched.a;
    assign b = launched.b;
    always_ff @(posedge clk) begin
        if (!rst_n || clear) position_in_pair <= 0;
        else begin
            if (even_valid) even <= sat;
            if (mem.omega_q_valid) omega_hold <= mem.omega_q_data;
            if (odd_valid) begin
                pair_hold <= sat;
                pair_even <= even.data;
                pair_omega <= mem.omega_q_valid ? mem.omega_q_data : omega_hold;
                position_in_pair <= 1;
            end else if (position_in_pair != 0)
                position_in_pair <= position_in_pair == 16 ? 5'd0 : position_in_pair + 1'b1;
        end
    end

    always_comb begin
        req = '0;
        req.omega_rd_valid = even_valid;
        req.omega_rd_addr = sat.col[5:1];
        req.correction_rd_valid = launch;
        req.correction_rd_addr = {position,pair_item.col[5:1]};
        req.tau_rd_en = {2{phase_valid || sine}};
        req.tau_rd_addr[0] = phase[26] ? 9'd256 - tau_index : tau_index;
        req.tau_rd_addr[1] = phase[26] ? 9'd255 - tau_index : tau_index + 1'b1;
    end

    // N1 alternates the phase product and P0. The odd P0 delay and even
    // spacing of the launches make the two uses mutually exclusive.
    assign ab_sum = 9'(rotation.a) + 9'(rotation.b);
    assign n1_left = rotate_first ? 27'(cosine) :
        $signed({1'b0,(odd_valid ? (mem.omega_q_valid ? mem.omega_q_data : omega_hold) : pair_omega)});
    assign n1_right = rotate_first ? 18'(ab_sum) : $signed({9'b0,position});
    always_ff @(posedge clk)
        if (launch || rotate_first) n1_product <= n1_left * n1_right;

    tinyllm_pipe #(.WIDTH(1), .LAT(1)) phase_tag (
        .clk, .rst_n, .kill(clear), .in_valid(launch), .in_data(1'b0),
        .out_valid(phase_valid), .out_data()
    );
    assign raw_phase = n1_product[27:0];
    always_ff @(posedge clk) begin
        if (!rst_n || clear) sine <= 0;
        else begin
            sine <= phase_valid;
            if (phase_valid) begin
                sine_phase <= raw_phase;
                sine_beta <= mem.correction_q_data[1];
            end
        end
    end
    // The cosine offset advances only the two quadrant bits, modulo four.
    assign phase = sine ? sine_phase :
        {raw_phase[27] ^ raw_phase[26],~raw_phase[26],raw_phase[25:0]};
    assign beta = sine ? sine_beta : mem.correction_q_data[0];
    assign tau_index = {1'b0,phase[25:18]};
    tinyllm_pipe #(.WIDTH($bits(phase_tag_t)), .LAT(1)) tau_read (
        .clk, .rst_n, .kill(clear), .in_valid(phase_valid || sine),
        .in_data({phase[17:0],phase[27],sine,beta}), .out_valid(tau_valid), .out_data(tau_tag)
    );
    // N2 interpolates the two phases on consecutive edges.
    assign tau_difference = 11'(mem.tau_q_data[1] - mem.tau_q_data[0]);
    tinyllm_pipe #(.WIDTH($bits(phase_tag_t)+46), .LAT(1)) interpolate (
        .clk, .rst_n, .kill(clear), .in_valid(tau_valid),
        .in_data({tau_tag,mem.tau_q_data[0],29'($signed({1'b0,tau_tag.fraction}) * tau_difference)}),
        .out_valid(interpolation_valid), .out_data({interp_tag,tau_first,interpolation})
    );
    assign z = $signed({1'b0,tau_first,18'b0}) + 36'(interpolation);
    assign signed_z = interp_tag.negative ? -z : z;
    assign floor_value = 16'(signed_z >>> 20);
    assign correction = floor_value[0] ^ interp_tag.beta;
    tinyllm_pipe #(.WIDTH($bits(phase_tag_t)+16), .LAT(1)) fix_low_bit (
        .clk, .rst_n, .kill(clear), .in_valid(interpolation_valid),
        .in_data({interp_tag,floor_value + 16'(correction)}),
        .out_valid(cs_valid), .out_data({current_cs,cs})
    );
    tinyllm_pipe #(.WIDTH($bits(lane_t)), .LAT(P0_DELAY)) rotation_inputs (
        .clk, .rst_n, .kill(clear), .in_valid(launch),
        .in_data({lane,(odd_valid ? a : pair_even[lane][7:0]),b,launched.mul,launched.shift}),
        .out_valid(rotate_first), .out_data(rotation)
    );
    assign rotation_lane = rotate_first ? rotation.lane : rescale_lane;
    assign cs_sum = 17'(cosine) + 17'(cs);
    assign cs_difference = 17'(sine_hold) - 17'(cosine);
    always_ff @(posedge clk) begin
        if (cs_valid && !current_cs.sine) cosine <= cs;
        if (!rst_n || clear) rotate_second <= 0;
        else begin
            rotate_second <= rotate_first;
            if (rotate_first) begin
                sine_hold <= cs;
                a_hold <= rotation.a;
                rescale_lane <= rotation.lane;
                mul_hold <= rotation.mul;
                shift_hold <= rotation.shift;
            end
            if (product_valid && !product_second) p0_hold <= n1_product[23:0];
        end
    end
    // N3 supplies P1 and P2 on successive cycles.
    assign n3_left = rotate_first ? rotation.b : a_hold;
    assign n3_right = rotate_first ? cs_sum : cs_difference;
    tinyllm_pipe #(.WIDTH(46), .LAT(1)) rotation_product (
        .clk, .rst_n, .kill(clear), .in_valid(rotate_first || rotate_second),
        .in_data({rotate_second,rotation_lane,(rotate_first ? rotation.mul : mul_hold),
                  (rotate_first ? rotation.shift : shift_hold),
                  24'(n3_left * n3_right)}),
        .out_valid(product_valid), .out_data({product_second,product_lane,product_mul,product_shift,n3_product})
    );
    assign numerator = product_second ? 25'(p0_hold) + 25'(n3_product) :
                       25'($signed(n1_product[23:0])) - 25'(n3_product);
    assign magnitude = 23'(numerator < 0 ? -numerator : numerator);
    assign folded = {1'b0,magnitude[14:0]} + 16'(magnitude[22:15]);
    assign quotient = 10'({1'b0,magnitude[22:15]}) + 10'(folded >= 16384);
    assign rounded = numerator < 0 ? -quotient : quotient;
    // N4 changes scale for the two coordinates.
    tinyllm_requant_datapath #(.Q_W(10), .S_MIN(15), .S_MAX(16)) rescale (
        .clk, .rst_n, .kill(clear), .in_valid(product_valid), .q(rounded),
        .mul(product_mul), .shift_offset(product_shift), .out_valid(scaled_valid), .out_data(scaled)
    );
    tinyllm_sat #(.IN_W(26), .OUT_W(8)) clip (
        .clk, .rst_n, .kill(clear), .in_valid(scaled_valid), .in_data(scaled),
        .out_valid(code_valid), .out_data(code)
    );
    tinyllm_pipe #(.WIDTH(5), .LAT(2)) result_lane (
        .clk, .rst_n, .kill(clear), .in_valid(product_valid), .in_data({product_second,product_lane}),
        .out_valid(), .out_data({output_second,code_lane})
    );
    always_ff @(posedge clk)
        if (code_valid) begin
            if (output_second) pair_result[code_lane][15:8] <= code;
            else pair_result[code_lane][7:0] <= code;
        end
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)), .LAT(ROPE_LAT)) result_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(odd_valid), .in_data(sat),
        .out_valid(result_valid), .out_data(out_meta)
    );
    assign result = '{out_meta.tag,out_meta.mask,out_meta.col,pair_result};
endmodule
