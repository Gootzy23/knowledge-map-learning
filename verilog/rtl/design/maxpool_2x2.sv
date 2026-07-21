module maxpool_2x2 #(
    parameter int unsigned P_CH  = 4,
    parameter int unsigned N_CH  = 16,
    parameter int unsigned N_IH  = 64,
    parameter int unsigned N_IW  = 64,
    parameter int unsigned A_BIT = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic [P_CH*A_BIT-1:0] in_data,
    input  logic                  in_valid,
    output logic                  in_ready,
    output logic [P_CH*A_BIT-1:0] out_data,
    output logic                  out_valid,
    input  logic                  out_ready
);
    localparam int unsigned FOLD = N_CH / P_CH;
    localparam int unsigned N_OW = N_IW / 2;
    localparam int unsigned W_W  = (N_IW > 1) ? $clog2(N_IW) : 1;
    localparam int unsigned F_W  = (FOLD > 1) ? $clog2(FOLD) : 1;

    logic                         row_parity;
    logic [W_W-1:0]               col;
    logic [F_W-1:0]               fold;
    logic [P_CH*A_BIT-1:0]        partial_max [0:N_OW-1][0:FOLD-1];
    logic [P_CH*A_BIT-1:0]        out_data_r;
    logic                         out_valid_r;
    logic                         in_fire;
    logic [P_CH*A_BIT-1:0]        compared;

    // 单级弹性输出寄存器：被反压时冻结整个池化时序。
    assign in_ready  = !out_valid_r || out_ready;
    assign in_fire   = in_valid && in_ready;
    assign compared  = max_vec(partial_max[col >> 1][fold], in_data);
    assign out_data  = out_data_r;
    assign out_valid = out_valid_r;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row_parity <= 1'b0;
            col         <= '0;
            fold        <= '0;
            out_data_r  <= '0;
            out_valid_r <= 1'b0;
        end else begin
            if (out_valid_r && out_ready)
                out_valid_r <= 1'b0;

            if (in_fire) begin
                // 四拍只复用一个 max：v00 保存，随后依次比较 v01/v10/v11。
                unique case ({row_parity, col[0]})
                    2'b00: partial_max[col >> 1][fold] <= in_data;
                    2'b01: partial_max[col >> 1][fold] <= compared;
                    2'b10: partial_max[col >> 1][fold] <= compared;
                    2'b11: begin
                        out_data_r  <= compared;
                        out_valid_r <= 1'b1;
                    end
                endcase

                if (fold == FOLD - 1) begin
                    fold <= '0;
                    if (col == N_IW - 1) begin
                        col         <= '0;
                        row_parity  <= ~row_parity;
                    end else begin
                        col <= col + 1'b1;
                    end
                end else begin
                    fold <= fold + 1'b1;
                end
            end
        end
    end

    function automatic logic [P_CH*A_BIT-1:0] max_vec(
        input logic [P_CH*A_BIT-1:0] a,
        input logic [P_CH*A_BIT-1:0] b
    );
        logic [A_BIT-1:0] a_ch, b_ch;
        for (int i = 0; i < P_CH; i++) begin
            a_ch = a[i*A_BIT+:A_BIT];
            b_ch = b[i*A_BIT+:A_BIT];
            max_vec[i*A_BIT+:A_BIT] = (a_ch > b_ch) ? a_ch : b_ch;
        end
    endfunction
endmodule
