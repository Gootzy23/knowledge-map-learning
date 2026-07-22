module mac_body #(
    parameter int unsigned A_BIT = 8,
    parameter int unsigned W_BIT = 8,
    parameter int unsigned B_BIT = 32
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    advance,
    input  logic                    in_valid,
    input  logic        [A_BIT-1:0] x,
    input  logic signed [W_BIT-1:0] w,
    input  logic signed [B_BIT-1:0] cas_in,
    output logic                    out_valid,
    output logic signed [B_BIT-1:0] cas_out
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            cas_out   <= '0;
        end else if (advance) begin
            out_valid <= in_valid;
            if (in_valid)
                cas_out <= cas_in + $signed({1'b0, x}) * $signed(w);
        end
    end
endmodule

module conv_mac_array #(
    parameter int unsigned P_ICH = 4,
    parameter int unsigned P_OCH = 4,
    parameter int unsigned A_BIT = 8,
    parameter int unsigned W_BIT = 8,
    parameter int unsigned B_BIT = 32
) (
    input  logic                              clk,
    input  logic                              rst_n,
    input  logic                              in_valid,
    output logic                              in_ready,
    input  logic                              in_first,
    input  logic                              in_last,
    input  logic [P_ICH*A_BIT-1:0]            x_data,
    input  logic [P_OCH*P_ICH*W_BIT-1:0]      w_data,
    output logic                              out_valid,
    input  logic                              out_ready,
    output logic [P_OCH*B_BIT-1:0]            out_data
);
    logic                                     advance;
    logic [P_ICH*A_BIT-1:0]                   x_pipe [0:P_ICH-1];
    logic [P_OCH*P_ICH*W_BIT-1:0]             w_pipe [0:P_ICH-1];
    logic                                     first_pipe [0:P_ICH-1];
    logic                                     last_pipe [0:P_ICH-1];
    logic                                     stage_valid [0:P_OCH-1][0:P_ICH-1];
    logic signed [B_BIT-1:0]                  stage_sum [0:P_OCH-1][0:P_ICH-1];
    logic signed [B_BIT-1:0]                  partial_sum [0:P_OCH-1];
    logic signed [B_BIT-1:0]                  accumulated [0:P_OCH-1];
    logic                                     result_valid;
    logic [P_OCH*B_BIT-1:0]                   result_data;
    logic                                     dot_valid;

    assign advance  = !result_valid || out_ready;
    assign in_ready = advance;
    assign out_valid = result_valid;
    assign out_data  = result_data;
    assign dot_valid = stage_valid[0][P_ICH-1];

    always_comb begin
        for (int o = 0; o < P_OCH; o++) begin
            if (first_pipe[P_ICH-1])
                accumulated[o] = stage_sum[o][P_ICH-1];
            else
                accumulated[o] = partial_sum[o] + stage_sum[o][P_ICH-1];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < P_ICH; i++) begin
                x_pipe[i]     <= '0;
                w_pipe[i]     <= '0;
                first_pipe[i] <= 1'b0;
                last_pipe[i]  <= 1'b0;
            end
        end else if (advance) begin
            x_pipe[0]     <= x_data;
            w_pipe[0]     <= w_data;
            first_pipe[0] <= in_valid && in_first;
            last_pipe[0]  <= in_valid && in_last;
            for (int i = 1; i < P_ICH; i++) begin
                x_pipe[i]     <= x_pipe[i-1];
                w_pipe[i]     <= w_pipe[i-1];
                first_pipe[i] <= first_pipe[i-1];
                last_pipe[i]  <= last_pipe[i-1];
            end
        end
    end

    generate
        for (genvar o = 0; o < P_OCH; o++) begin : gen_output
            for (genvar i = 0; i < P_ICH; i++) begin : gen_stage
                if (i == 0) begin : gen_first
                    mac_body #(
                        .A_BIT(A_BIT),
                        .W_BIT(W_BIT),
                        .B_BIT(B_BIT)
                    ) u_mac_body (
                        .clk      (clk),
                        .rst_n    (rst_n),
                        .advance  (advance),
                        .in_valid (in_valid),
                        .x        (x_data[i*A_BIT+:A_BIT]),
                        .w        (w_data[(o*P_ICH+i)*W_BIT+:W_BIT]),
                        .cas_in   ('0),
                        .out_valid(stage_valid[o][i]),
                        .cas_out  (stage_sum[o][i])
                    );
                end else begin : gen_rest
                    mac_body #(
                        .A_BIT(A_BIT),
                        .W_BIT(W_BIT),
                        .B_BIT(B_BIT)
                    ) u_mac_body (
                        .clk      (clk),
                        .rst_n    (rst_n),
                        .advance  (advance),
                        .in_valid (stage_valid[o][i-1]),
                        .x        (x_pipe[i-1][i*A_BIT+:A_BIT]),
                        .w        (w_pipe[i-1][(o*P_ICH+i)*W_BIT+:W_BIT]),
                        .cas_in   (stage_sum[o][i-1]),
                        .out_valid(stage_valid[o][i]),
                        .cas_out  (stage_sum[o][i])
                    );
                end
            end
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            result_valid <= 1'b0;
            result_data  <= '0;
            for (int o = 0; o < P_OCH; o++)
                partial_sum[o] <= '0;
        end else if (advance) begin
            if (result_valid && out_ready)
                result_valid <= 1'b0;

            if (dot_valid) begin
                if (last_pipe[P_ICH-1]) begin
                    for (int o = 0; o < P_OCH; o++) begin
                        result_data[o*B_BIT+:B_BIT] <= accumulated[o];
                        partial_sum[o] <= '0;
                    end
                    result_valid <= 1'b1;
                end else begin
                    for (int o = 0; o < P_OCH; o++)
                        partial_sum[o] <= accumulated[o];
                end
            end
        end
    end
endmodule
