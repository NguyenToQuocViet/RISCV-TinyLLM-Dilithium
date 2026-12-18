module tinyllm_command #(
    parameter int MEM_DW = tinyllm_pkg::MEM_DW,
    parameter int MEM_AW = tinyllm_pkg::MEM_AW
) (
    input logic clk, rst_n,
    input logic cmd_valid, cmd_load_desc, cmd_logits_en,
    input logic [MEM_AW-1:0] cmd_model_addr, cmd_logits_addr,
    input logic [9:0] cmd_l_prev, cmd_t,
    output logic cmd_ready,
    input logic tok_in_valid,
    input logic [15:0] tok_in_id,
    output logic tok_in_ready,
    input logic tok_out_ready,
    output logic tok_out_valid,
    output logic [15:0] tok_out_id,
    input logic err_clr,
    output logic st_busy, st_done, st_err,
    output logic [2:0] st_err_code,
    output logic [4:0] st_err_layer,
    output logic [3:0] st_err_op,
    output logic [MEM_AW-1:0] st_err_addr,
    output logic [9:0] st_cache_len,
    output logic start_valid, kill, model_ok, run_enable, draining,
    output logic [9:0] start_prev, start_count,
    output logic start_logits,
    output logic [3:0] cmd_state,
    input logic [15:0] model_vocab,
    input logic desc_ok, desc_bad, global_done, dma_done, drain_done,
    input logic rd_fault, wr_fault,
    input logic [MEM_AW-1:0] rd_addr, wr_addr,
    output logic id_valid,
    input logic id_ready,
    output logic [8:0] id_t,
    output logic [15:0] id_token,
    output logic emb_valid,
    input logic emb_ready, emb_done, head_accept, arg_done,
    input logic [15:0] best_id,
    input tinyllm_pkg::op_t run_op,
    input logic [4:0] run_layer
);
    import tinyllm_pkg::*;
    typedef enum logic [3:0] {IDLE, DESC, GLOBAL, EMB, RUN, HEAD, OUT, DRAIN, ERROR} state_t;
    state_t state;
    error_t command_error, live_error, error_code;
    logic [MEM_AW-1:0] error_addr;
    logic [4:0] error_layer;
    op_t error_op;
    logic [10:0] end_pos;
    logic [9:0] ids_received, prev_q, count_q;
    logic logits_q;
    logic emb_started, arg_seen, dma_seen, token_bad, token_fire;
    localparam logic [MEM_AW:0] LIMIT = {1'b1,{MEM_AW{1'b0}}};
    localparam int ALIGN = $clog2(MEM_DW/8);

    assign end_pos = {1'b0,cmd_l_prev} + {1'b0,cmd_t};
    always_comb begin
        command_error = ERR_NONE;
        if (cmd_t == 0 || end_pos > 11'(L_MAX) || cmd_l_prev > st_cache_len
                || (cmd_load_desc ? cmd_l_prev != 0 : !model_ok))
            command_error = ERR_CMD;
        else if ((cmd_load_desc && (cmd_model_addr[ALIGN-1:0] != 0 ||
                                    {1'b0,cmd_model_addr} > LIMIT - 4096))
              || (cmd_logits_en && (cmd_logits_addr[ALIGN-1:0] != 0 ||
                                    {1'b0,cmd_logits_addr} > LIMIT - 49152)))
            command_error = ERR_ADDR;
    end

    assign cmd_state = state;
    assign cmd_ready = state == IDLE;
    assign start_valid = rst_n && cmd_ready && cmd_valid && command_error == ERR_NONE;
    assign start_prev = start_valid ? cmd_l_prev : prev_q;
    assign start_count = start_valid ? cmd_t : count_q;
    assign start_logits = start_valid ? cmd_logits_en : logits_q;
    assign st_busy = state != IDLE && state != ERROR;
    assign st_err = state == ERROR;
    assign st_err_code = st_err ? error_code : '0;
    assign st_err_op = st_err ? error_op : '0;
    assign st_err_layer = st_err ? error_layer : '0;
    assign st_err_addr = st_err ? error_addr : '0;
    assign run_enable = state == EMB || state == RUN || state == HEAD;
    assign draining = state == DRAIN;
    assign tok_out_id = best_id;
    assign tok_out_valid = state == OUT;
    assign emb_valid = state == EMB && !emb_started;
    assign tok_in_ready = state == EMB && ids_received < start_count && (!id_valid || id_ready);
    assign token_fire = tok_in_ready && tok_in_valid;
    assign token_bad = token_fire && tok_in_id >= model_vocab;
    assign live_error = rd_fault ? ERR_READ : wr_fault ? ERR_WRITE :
                        desc_bad ? ERR_DESC : token_bad ? ERR_TOKEN : ERR_NONE;
    assign kill = rst_n && st_busy && !draining && live_error != ERR_NONE;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            st_done <= 1'b0;
            st_cache_len <= '0;
            prev_q <= '0;
            count_q <= '0;
            logits_q <= 1'b0;
            model_ok <= 1'b0;
            id_valid <= 1'b0;
            ids_received <= '0;
            emb_started <= 1'b0;
            arg_seen <= 1'b0;
            dma_seen <= 1'b0;
        end else begin
            st_done <= 1'b0;
            if (kill) begin
                error_code <= live_error;
                error_addr <= rd_fault ? rd_addr : wr_fault ? wr_addr : '0;
                error_layer <= state == RUN ? run_layer : 5'd31;
                case (state)
                    DESC: error_op <= OP_DESC;
                    GLOBAL: error_op <= OP_GLOBAL;
                    EMB: error_op <= OP_EMB;
                    RUN: error_op <= run_op;
                    default: error_op <= OP_HEAD;
                endcase
                id_valid <= 1'b0;
                emb_started <= 1'b0;
                arg_seen <= 1'b0;
                dma_seen <= 1'b0;
                state <= DRAIN;
            end else begin
                case (state)
                    IDLE: if (cmd_valid) begin
                        if (command_error != ERR_NONE) begin
                            error_code <= command_error;
                            error_addr <= '0;
                            error_layer <= 5'd31;
                            error_op <= OP_CMD;
                            state <= ERROR;
                        end else begin
                            prev_q <= cmd_l_prev;
                            count_q <= cmd_t;
                            logits_q <= cmd_logits_en;
                            st_cache_len <= cmd_l_prev;
                            ids_received <= '0;
                            id_valid <= 1'b0;
                            emb_started <= 1'b0;
                            arg_seen <= 1'b0;
                            dma_seen <= 1'b0;
                            if (cmd_load_desc) model_ok <= 1'b0;
                            state <= cmd_load_desc ? DESC : EMB;
                        end
                    end
                    DESC: if (desc_ok) state <= GLOBAL;
                    GLOBAL: if (global_done) begin
                        model_ok <= 1'b1;
                        state <= EMB;
                    end
                    EMB: begin
                        if (emb_ready && emb_valid) emb_started <= 1'b1;
                        if (id_ready) id_valid <= 1'b0;
                        if (token_fire) begin
                            id_valid <= 1'b1;
                            id_t <= ids_received[8:0];
                            id_token <= tok_in_id;
                            ids_received <= ids_received + 1'b1;
                        end
                        if (emb_done) state <= RUN;
                    end
                    RUN: if (head_accept) state <= HEAD;
                    HEAD: if ((arg_seen || arg_done) && (dma_seen || dma_done)) state <= OUT;
                    OUT: if (tok_out_ready) begin
                        st_cache_len <= start_prev + start_count;
                        st_done <= 1'b1;
                        state <= IDLE;
                    end
                    DRAIN: if (drain_done) state <= ERROR;
                    ERROR: if (err_clr) state <= IDLE;
                    default: state <= IDLE;
                endcase
                if (run_enable && dma_done) dma_seen <= 1'b1;
                if (arg_done && (state == HEAD || (state == RUN && head_accept)))
                    arg_seen <= 1'b1;
            end
        end
    end
endmodule
