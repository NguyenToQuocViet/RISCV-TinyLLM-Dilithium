module pipe_sample #(
    parameter int LAT = 3
) (
    input logic clk, rst_n, kill,
    input logic in_valid, output logic in_ready,
    input logic [15:0] in_data,
    input logic out_ready, output logic out_valid,
    output logic [15:0] out_data,
    output logic fixed_valid,
    output logic [15:0] fixed_data,
    input logic inject_assertion
);
    if (LAT < 0 || LAT > 3) begin : invalid_cfg
        $error("CFG_LAT_RANGE");
    end

    logic accepted;
    assign in_ready = !out_valid || out_ready;
    assign accepted = in_valid && in_ready;

    always_ff @(posedge clk) begin
        if (!rst_n || kill)
            out_valid <= 0;
        else if (in_ready)
            out_valid <= in_valid;
        if (rst_n && !kill && accepted)
            out_data <= in_data;
    end

    if (LAT == 0) begin : direct
        assign fixed_valid = rst_n && !kill && accepted;
        assign fixed_data = in_data ^ 16'h5ac3;
    end else if (LAT > 0) begin : delayed
        logic [LAT-1:0] valid;
        logic [15:0] data [LAT];
        always_ff @(posedge clk) begin
            if (!rst_n || kill)
                valid <= '0;
            else begin
                valid[0] <= accepted;
                for (int i = 1; i < LAT; i++) valid[i] <= valid[i-1];
            end
            data[0] <= in_data ^ 16'h5ac3;
            for (int i = 1; i < LAT; i++) data[i] <= data[i-1];
        end
        assign fixed_valid = valid[LAT-1];
        assign fixed_data = data[LAT-1];
    end else begin : bad
        assign fixed_valid = 0;
        assign fixed_data = '0;
    end

    A_SAMPLE_ASSERTION: assert property (@(posedge clk) !rst_n || !inject_assertion)
        else $fatal(1, "A_SAMPLE_ASSERTION");
endmodule
