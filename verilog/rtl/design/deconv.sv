module deconv #(
    parameter int unsigned P_ICH      = 4,
    parameter int unsigned P_OCH      = 4,
    parameter int unsigned N_ICH      = 16,
    parameter int unsigned N_OCH      = 16,
    parameter int unsigned N_IH       = 8,
    parameter int unsigned N_IW       = 8,
    parameter int unsigned K          = 3,
    parameter int unsigned P          = 1,
    parameter int unsigned S          = 2,
    parameter int unsigned O_P        = 0,
    parameter int unsigned Z_NUM      = 8,
    parameter int unsigned A_BIT      = 8,
    parameter int unsigned W_BIT      = 8,
    parameter int unsigned B_BIT      = 32,
    parameter              W_FILE     = "",
    parameter              W_ROM_TYPE = "block"
) (
    input  logic                   clk,
    input  logic                   rst_n,
    input  logic [P_ICH*A_BIT-1:0] in_data,
    input  logic                   in_valid,
    output logic                   in_ready,
    output logic [P_OCH*B_BIT-1:0] out_data,
    output logic                   out_valid,
    input  logic                   out_ready
);
    localparam int unsigned N_OH         = (N_IH - 1) * S + K - 2 * P + O_P;
    localparam int unsigned N_OW         = (N_IW - 1) * S + K - 2 * P + O_P;
    localparam int unsigned FOLD_I       = N_ICH / P_ICH;
    localparam int unsigned FOLD_O       = N_OCH / P_OCH;
    localparam int unsigned KK           = K * K;
    localparam int unsigned INPUT_DEPTH  = N_IH * N_IW * FOLD_I;
    localparam int unsigned MAC_DEPTH    = FOLD_I * KK;
    localparam int unsigned WEIGHT_DEPTH = FOLD_O * MAC_DEPTH;
    localparam int unsigned IN_AW        = (INPUT_DEPTH > 1) ? $clog2(INPUT_DEPTH) : 1;
    localparam int unsigned MAC_AW       = (MAC_DEPTH > 1) ? $clog2(MAC_DEPTH) : 1;
    localparam int unsigned OH_AW        = (N_OH > 1) ? $clog2(N_OH) : 1;
    localparam int unsigned OW_AW        = (N_OW > 1) ? $clog2(N_OW) : 1;
    localparam int unsigned FO_AW        = (FOLD_O > 1) ? $clog2(FOLD_O) : 1;

    typedef enum logic [1:0] {ST_LOAD, ST_MAC, ST_OUT} state_t;
    state_t state;

    logic [P_ICH*A_BIT-1:0]             input_mem [0:INPUT_DEPTH-1];
    logic [P_OCH*P_ICH*W_BIT-1:0]       weight_mem [0:WEIGHT_DEPTH-1];
    logic [IN_AW-1:0]                    load_idx;
    logic [MAC_AW-1:0]                   mac_idx;
    logic [OH_AW-1:0]                    out_h;
    logic [OW_AW-1:0]                    out_w;
    logic [FO_AW-1:0]                    out_fold;
    logic signed [B_BIT-1:0]             acc [0:P_OCH-1];
    logic signed [B_BIT-1:0]             mac_sum [0:P_OCH-1];
    logic [P_OCH*B_BIT-1:0]              out_data_r;
    logic [P_OCH*P_ICH*W_BIT-1:0]        current_weight;
    logic [P_ICH*A_BIT-1:0]              current_input;
    logic                                 valid_position;
    integer fi_calc;
    integer kk_calc;
    integer kh_calc;
    integer kw_calc;
    integer h_temp;
    integer w_temp;
    integer ih_calc;
    integer iw_calc;
    integer input_addr_calc;

    initial begin
        if (W_FILE != "")
            $readmemh(W_FILE, weight_mem);
    end

    assign in_ready  = (state == ST_LOAD);
    assign out_valid = (state == ST_OUT);
    assign out_data  = out_data_r;

    always_comb begin
        fi_calc   = mac_idx / KK;
        kk_calc   = mac_idx % KK;
        kh_calc   = kk_calc / K;
        kw_calc   = kk_calc % K;
        h_temp    = out_h - kh_calc + P;
        w_temp    = out_w - kw_calc + P;
        ih_calc   = h_temp / S;
        iw_calc   = w_temp / S;
        valid_position = (h_temp >= 0) && (w_temp >= 0)
                       && (h_temp % S == 0) && (w_temp % S == 0)
                       && (ih_calc >= 0) && (ih_calc < N_IH)
                       && (iw_calc >= 0) && (iw_calc < N_IW);
        input_addr_calc = (ih_calc * N_IW + iw_calc) * FOLD_I + fi_calc;
        current_input   = valid_position ? input_mem[input_addr_calc] : '0;
        current_weight  = weight_mem[out_fold * MAC_DEPTH + mac_idx];

        for (int o = 0; o < P_OCH; o++) begin
            mac_sum[o] = acc[o];
            if (valid_position) begin
                for (int i = 0; i < P_ICH; i++) begin
                    mac_sum[o] = mac_sum[o]
                        + $signed(current_input[i*A_BIT+:A_BIT])
                        * $signed(current_weight[(o*P_ICH+i)*W_BIT+:W_BIT]);
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_LOAD;
            load_idx   <= '0;
            mac_idx    <= '0;
            out_h      <= '0;
            out_w      <= '0;
            out_fold   <= '0;
            out_data_r <= '0;
            for (int o = 0; o < P_OCH; o++)
                acc[o] <= '0;
        end else begin
            unique case (state)
                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        input_mem[load_idx] <= in_data;
                        if (load_idx == INPUT_DEPTH - 1) begin
                            load_idx <= '0;
                            mac_idx  <= '0;
                            out_h    <= '0;
                            out_w    <= '0;
                            out_fold <= '0;
                            for (int o = 0; o < P_OCH; o++)
                                acc[o] <= '0;
                            state <= ST_MAC;
                        end else begin
                            load_idx <= load_idx + 1'b1;
                        end
                    end
                end

                ST_MAC: begin
                    if (mac_idx == MAC_DEPTH - 1) begin
                        for (int o = 0; o < P_OCH; o++) begin
                            out_data_r[o*B_BIT+:B_BIT] <= mac_sum[o];
                            acc[o] <= '0;
                        end
                        mac_idx <= '0;
                        state   <= ST_OUT;
                    end else begin
                        for (int o = 0; o < P_OCH; o++)
                            acc[o] <= mac_sum[o];
                        mac_idx <= mac_idx + 1'b1;
                    end
                end

                ST_OUT: begin
                    // out_data 只在进入 ST_OUT 时写入，反压期间保持稳定。
                    if (out_ready) begin
                        if (out_fold != FOLD_O - 1) begin
                            out_fold <= out_fold + 1'b1;
                            state    <= ST_MAC;
                        end else if (out_w != N_OW - 1) begin
                            out_fold <= '0;
                            out_w    <= out_w + 1'b1;
                            state    <= ST_MAC;
                        end else if (out_h != N_OH - 1) begin
                            out_fold <= '0;
                            out_w    <= '0;
                            out_h    <= out_h + 1'b1;
                            state    <= ST_MAC;
                        end else begin
                            out_fold <= '0;
                            out_w    <= '0;
                            out_h    <= '0;
                            state    <= ST_LOAD;
                        end
                    end
                end
            endcase
        end
    end
endmodule
