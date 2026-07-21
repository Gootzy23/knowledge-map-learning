module conv #(
    parameter int unsigned P_ICH      = 4,
    parameter int unsigned P_OCH      = 4,
    parameter int unsigned N_ICH      = 16,
    parameter int unsigned N_OCH      = 16,
    parameter int unsigned K          = 3,
    parameter int unsigned A_BIT      = 8,
    parameter int unsigned W_BIT      = 8,
    parameter int unsigned B_BIT      = 32,
    parameter int unsigned N_HW       = 64,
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
    localparam int unsigned FOLD_I       = N_ICH / P_ICH;
    localparam int unsigned FOLD_O       = N_OCH / P_OCH;
    localparam int unsigned KK           = K * K;
    localparam int unsigned WINDOW_DEPTH = FOLD_I * KK;
    localparam int unsigned WEIGHT_DEPTH = FOLD_O * WINDOW_DEPTH;
    localparam int unsigned WIN_AW       = (WINDOW_DEPTH > 1) ? $clog2(WINDOW_DEPTH) : 1;
    localparam int unsigned FO_AW        = (FOLD_O > 1) ? $clog2(FOLD_O) : 1;

    typedef enum logic [1:0] {ST_LOAD, ST_MAC, ST_OUT} state_t;
    state_t state;

    logic [P_ICH*A_BIT-1:0]             window_mem [0:WINDOW_DEPTH-1];
    logic [P_OCH*P_ICH*W_BIT-1:0]       weight_mem [0:WEIGHT_DEPTH-1];
    logic [WIN_AW-1:0]                   load_idx;
    logic [WIN_AW-1:0]                   mac_idx;
    logic [FO_AW-1:0]                    out_fold;
    logic signed [B_BIT-1:0]             acc [0:P_OCH-1];
    logic signed [B_BIT-1:0]             mac_sum [0:P_OCH-1];
    logic [P_OCH*B_BIT-1:0]              out_data_r;
    logic [P_OCH*P_ICH*W_BIT-1:0]        current_weight;
    logic [P_ICH*A_BIT-1:0]              current_input;
    logic                                 input_fire;

    initial begin
        if (W_FILE != "")
            $readmemh(W_FILE, weight_mem);
    end

    assign in_ready       = (state == ST_LOAD);
    assign input_fire     = in_valid && in_ready;
    assign out_valid      = (state == ST_OUT);
    assign out_data       = out_data_r;
    assign current_input  = window_mem[mac_idx];
    assign current_weight = weight_mem[out_fold * WINDOW_DEPTH + mac_idx];

    // 一个 MAC 周期完成 P_ICH 路点积；跨 fi/kk 的部分和保存在 acc。
    always_comb begin
        for (int o = 0; o < P_OCH; o++) begin
            mac_sum[o] = acc[o];
            for (int i = 0; i < P_ICH; i++) begin
                mac_sum[o] = mac_sum[o]
                    + $signed({1'b0, current_input[i*A_BIT+:A_BIT]})
                    * $signed(current_weight[(o*P_ICH+i)*W_BIT+:W_BIT]);
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_LOAD;
            load_idx   <= '0;
            mac_idx    <= '0;
            out_fold   <= '0;
            out_data_r <= '0;
            for (int o = 0; o < P_OCH; o++)
                acc[o] <= '0;
        end else begin
            unique case (state)
                ST_LOAD: begin
                    if (input_fire) begin
                        window_mem[load_idx] <= in_data;
                        if (load_idx == WINDOW_DEPTH - 1) begin
                            load_idx <= '0;
                            mac_idx  <= '0;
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
                    if (mac_idx == WINDOW_DEPTH - 1) begin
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
                    // 反压期间 ST_OUT 不前进，out_valid/out_data 因而保持稳定。
                    if (out_ready) begin
                        if (out_fold == FOLD_O - 1) begin
                            out_fold <= '0;
                            state    <= ST_LOAD;
                        end else begin
                            out_fold <= out_fold + 1'b1;
                            mac_idx  <= '0;
                            for (int o = 0; o < P_OCH; o++)
                                acc[o] <= '0;
                            state <= ST_MAC;
                        end
                    end
                end
            endcase
        end
    end
endmodule
