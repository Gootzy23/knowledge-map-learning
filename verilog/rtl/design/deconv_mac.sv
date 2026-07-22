module deconv_mac_array #(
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
    conv_mac_array #(
        .P_ICH(P_ICH),
        .P_OCH(P_OCH),
        .A_BIT(A_BIT),
        .W_BIT(W_BIT),
        .B_BIT(B_BIT)
    ) u_mac (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_valid (in_valid),
        .in_ready (in_ready),
        .in_first (in_first),
        .in_last  (in_last),
        .x_data   (x_data),
        .w_data   (w_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data (out_data)
    );
endmodule
