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
    localparam int unsigned MAC_DEPTH    = FOLD_I * KK;
    localparam int unsigned WEIGHT_DEPTH = FOLD_O * MAC_DEPTH;
    localparam int unsigned LB_H         = S + 1;
    localparam int unsigned LB_DEPTH     = LB_H * N_IW * FOLD_I;
    localparam int unsigned LB_AW        = (LB_DEPTH > 1) ? $clog2(LB_DEPTH) : 1;
    localparam int unsigned ROW_AW       = (N_IH > 1) ? $clog2(N_IH + 1) : 1;
    localparam int unsigned MAC_AW       = (MAC_DEPTH > 1) ? $clog2(MAC_DEPTH) : 1;
    localparam int unsigned OH_AW        = (N_OH > 1) ? $clog2(N_OH) : 1;
    localparam int unsigned OW_AW        = (N_OW > 1) ? $clog2(N_OW) : 1;
    localparam int unsigned FO_AW        = (FOLD_O > 1) ? $clog2(FOLD_O) : 1;
    localparam int unsigned FI_AW        = (FOLD_I > 1) ? $clog2(FOLD_I) : 1;

    typedef enum logic [1:0] {ST_LOAD, ST_READ, ST_FEED, ST_WAIT} state_t;
    state_t state;

    logic [P_OCH*P_ICH*W_BIT-1:0] weight_mem [0:WEIGHT_DEPTH-1];
    logic                          line_buffer_we;
    logic [LB_AW-1:0]              line_buffer_waddr;
    logic [P_ICH*A_BIT-1:0]        line_buffer_wdata;
    logic                          line_buffer_re;
    logic [LB_AW-1:0]              line_buffer_raddr;
    logic [P_ICH*A_BIT-1:0]        line_buffer_rdata;

    logic [ROW_AW-1:0] rows_loaded;
    logic [OW_AW-1:0]  load_w;
    logic [FI_AW-1:0]  load_fi;
    logic [MAC_AW-1:0] feed_idx;
    logic [OH_AW-1:0]  out_h;
    logic [OW_AW-1:0]  out_w;
    logic [FO_AW-1:0]  out_fold;

    logic                          mac_in_valid;
    logic                          mac_in_ready;
    logic                          mac_out_valid;
    logic                          mac_out_ready;
    logic [P_ICH*A_BIT-1:0]        mac_input;
    logic [P_OCH*P_ICH*W_BIT-1:0] mac_weight;
    logic [P_OCH*B_BIT-1:0]        mac_out_data;
    logic                          valid_position;

    integer fi_calc;
    integer kk_calc;
    integer kh_calc;
    integer kw_calc;
    integer h_temp;
    integer w_temp;
    integer ih_calc;
    integer iw_calc;
    integer row_required;
    integer next_row_required;
    integer raddr_calc;
    integer waddr_calc;

    initial begin
        if (W_FILE != "")
            $readmemh(W_FILE, weight_mem);
    end

    ram #(
        .DWIDTH  (P_ICH * A_BIT),
        .AWIDTH  (LB_AW),
        .MEM_SIZE(LB_DEPTH)
    ) u_line_buffer (
        .clk  (clk),
        .we   (line_buffer_we),
        .waddr(line_buffer_waddr),
        .wdata(line_buffer_wdata),
        .re   (line_buffer_re),
        .raddr(line_buffer_raddr),
        .rdata(line_buffer_rdata)
    );

    assign in_ready      = (state == ST_LOAD);
    assign line_buffer_we = in_valid && in_ready;
    assign line_buffer_wdata = in_data;
    assign mac_in_valid  = (state == ST_FEED);
    assign mac_out_ready = (state == ST_WAIT) && out_ready;
    assign out_valid     = (state == ST_WAIT) && mac_out_valid;
    assign out_data      = mac_out_data;

    always_comb begin
        fi_calc = feed_idx / KK;
        kk_calc = feed_idx % KK;
        kh_calc = kk_calc / K;
        kw_calc = kk_calc % K;
        h_temp  = out_h - kh_calc + P;
        w_temp  = out_w - kw_calc + P;
        ih_calc = h_temp / S;
        iw_calc = w_temp / S;

        valid_position = (h_temp >= 0) && (w_temp >= 0)
                       && (h_temp % S == 0) && (w_temp % S == 0)
                       && (ih_calc >= 0) && (ih_calc < N_IH)
                       && (iw_calc >= 0) && (iw_calc < N_IW);

        row_required = (out_h + P) / S;
        if (row_required >= N_IH)
            row_required = N_IH - 1;

        next_row_required = (out_h + 1 + P) / S;
        if (next_row_required >= N_IH)
            next_row_required = N_IH - 1;

        waddr_calc = ((rows_loaded % LB_H) * N_IW + load_w) * FOLD_I + load_fi;
        line_buffer_waddr = waddr_calc[LB_AW-1:0];

        raddr_calc = 0;
        if (valid_position)
            raddr_calc = ((ih_calc % LB_H) * N_IW + iw_calc) * FOLD_I + fi_calc;
        line_buffer_raddr = raddr_calc[LB_AW-1:0];
        line_buffer_re = (state == ST_READ) && valid_position;

        mac_input = valid_position ? line_buffer_rdata : '0;
        mac_weight = weight_mem[out_fold * MAC_DEPTH + feed_idx];
    end

    deconv_mac_array #(
        .P_ICH(P_ICH),
        .P_OCH(P_OCH),
        .A_BIT(A_BIT),
        .W_BIT(W_BIT),
        .B_BIT(B_BIT)
    ) u_deconv_mac (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_valid (mac_in_valid),
        .in_ready (mac_in_ready),
        .in_first (feed_idx == 0),
        .in_last  (feed_idx == MAC_DEPTH - 1),
        .x_data   (mac_input),
        .w_data   (mac_weight),
        .out_valid(mac_out_valid),
        .out_ready(mac_out_ready),
        .out_data (mac_out_data)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= ST_LOAD;
            rows_loaded <= '0;
            load_w      <= '0;
            load_fi     <= '0;
            feed_idx    <= '0;
            out_h       <= '0;
            out_w       <= '0;
            out_fold    <= '0;
        end else begin
            case (state)
                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        if (load_fi == FOLD_I - 1) begin
                            load_fi <= '0;
                            if (load_w == N_IW - 1) begin
                                load_w      <= '0;
                                rows_loaded <= rows_loaded + 1'b1;
                                if (rows_loaded >= row_required)
                                    state <= ST_READ;
                            end else begin
                                load_w <= load_w + 1'b1;
                            end
                        end else begin
                            load_fi <= load_fi + 1'b1;
                        end
                    end
                end

                ST_READ: begin
                    state <= ST_FEED;
                end

                ST_FEED: begin
                    if (mac_in_valid && mac_in_ready) begin
                        if (feed_idx == MAC_DEPTH - 1) begin
                            feed_idx <= '0;
                            state    <= ST_WAIT;
                        end else begin
                            feed_idx <= feed_idx + 1'b1;
                            state    <= ST_READ;
                        end
                    end
                end

                ST_WAIT: begin
                    if (out_valid && out_ready) begin
                        if (out_fold != FOLD_O - 1) begin
                            out_fold <= out_fold + 1'b1;
                            state    <= ST_READ;
                        end else if (out_w != N_OW - 1) begin
                            out_fold <= '0;
                            out_w    <= out_w + 1'b1;
                            state    <= ST_READ;
                        end else if (out_h != N_OH - 1) begin
                            out_fold <= '0;
                            out_w    <= '0;
                            out_h    <= out_h + 1'b1;
                            if (rows_loaded <= next_row_required)
                                state <= ST_LOAD;
                            else
                                state <= ST_READ;
                        end else begin
                            state       <= ST_LOAD;
                            rows_loaded <= '0;
                            load_w      <= '0;
                            load_fi     <= '0;
                            feed_idx    <= '0;
                            out_h       <= '0;
                            out_w       <= '0;
                            out_fold    <= '0;
                        end
                    end
                end

                default: state <= ST_LOAD;
            endcase
        end
    end
endmodule
