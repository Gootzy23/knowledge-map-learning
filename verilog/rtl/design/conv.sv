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

    typedef enum logic [1:0] {ST_LOAD, ST_FEED, ST_WAIT} state_t;
    state_t state;

    logic [P_ICH*A_BIT-1:0]             window_mem [0:WINDOW_DEPTH-1];
    logic [P_OCH*P_ICH*W_BIT-1:0]       weight_mem [0:WEIGHT_DEPTH-1];
    logic [WIN_AW-1:0]                   load_idx;
    logic [WIN_AW-1:0]                   feed_idx;
    logic [FO_AW-1:0]                    out_fold;
    logic                                 mac_in_valid;
    logic                                 mac_in_ready;
    logic                                 mac_out_valid;
    logic                                 mac_out_ready;
    logic [P_OCH*B_BIT-1:0]              mac_out_data;
    logic [P_OCH*P_ICH*W_BIT-1:0]        mac_weight;

    initial begin
        if (W_FILE != "")
            $readmemh(W_FILE, weight_mem);
    end

    assign in_ready      = (state == ST_LOAD);
    assign mac_in_valid  = (state == ST_FEED);
    assign mac_weight    = weight_mem[out_fold * WINDOW_DEPTH + feed_idx];
    assign mac_out_ready = (state == ST_WAIT) && out_ready;
    assign out_valid     = (state == ST_WAIT) && mac_out_valid;
    assign out_data      = mac_out_data;

    conv_mac_array #(
        .P_ICH(P_ICH),
        .P_OCH(P_OCH),
        .A_BIT(A_BIT),
        .W_BIT(W_BIT),
        .B_BIT(B_BIT)
    ) u_conv_mac (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_valid (mac_in_valid),
        .in_ready (mac_in_ready),
        .in_first (feed_idx == 0),
        .in_last  (feed_idx == WINDOW_DEPTH - 1),
        .x_data   (window_mem[feed_idx]),
        .w_data   (mac_weight),
        .out_valid(mac_out_valid),
        .out_ready(mac_out_ready),
        .out_data (mac_out_data)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= ST_LOAD;
            load_idx <= '0;
            feed_idx <= '0;
            out_fold <= '0;
        end else begin
            case (state)
                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        window_mem[load_idx] <= in_data;
                        if (load_idx == WINDOW_DEPTH - 1) begin
                            load_idx <= '0;
                            feed_idx <= '0;
                            out_fold <= '0;
                            state    <= ST_FEED;
                        end else begin
                            load_idx <= load_idx + 1'b1;
                        end
                    end
                end

                ST_FEED: begin
                    if (mac_in_valid && mac_in_ready) begin
                        if (feed_idx == WINDOW_DEPTH - 1) begin
                            feed_idx <= '0;
                            state    <= ST_WAIT;
                        end else begin
                            feed_idx <= feed_idx + 1'b1;
                        end
                    end
                end

                ST_WAIT: begin
                    if (out_valid && out_ready) begin
                        if (out_fold == FOLD_O - 1) begin
                            out_fold <= '0;
                            state    <= ST_LOAD;
                        end else begin
                            out_fold <= out_fold + 1'b1;
                            feed_idx <= '0;
                            state    <= ST_FEED;
                        end
                    end
                end
            endcase
        end
    end
endmodule
