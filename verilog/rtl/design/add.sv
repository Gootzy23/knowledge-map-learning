module add #(
    parameter P_CH  = 4,
    parameter A_BIT = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  in1_valid,
    output logic                  in1_ready,
    input  logic [P_CH*A_BIT-1:0] in1_data,
    input  logic                  in2_valid,
    output logic                  in2_ready,
    input  logic [P_CH*A_BIT-1:0] in2_data,
    output logic                  out_valid,
    input  logic                  out_ready,
    output logic [P_CH*A_BIT-1:0] out_data
);
    logic                  pipe_valid;
    logic [P_CH*A_BIT-1:0] pipe_data;
    logic                  handshake_out;
    logic [P_CH*A_BIT-1:0] calc_result;
    logic                  in1_stored;
    logic                  in2_stored;
    logic [P_CH*A_BIT-1:0] in1_buffer;
    logic [P_CH*A_BIT-1:0] in2_buffer;
    logic                  pair_fire;

    assign handshake_out = out_valid && out_ready;
    assign in1_ready = !in1_stored;
    assign in2_ready = !in2_stored;
    assign pair_fire = in1_stored && in2_stored && (!pipe_valid || out_ready);

    always_comb begin
        for (int i = 0; i < P_CH; i++) begin
            calc_result[i*A_BIT+:A_BIT] =
                $signed(in1_buffer[i*A_BIT+:A_BIT])
              + $signed(in2_buffer[i*A_BIT+:A_BIT]);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in1_stored <= 1'b0;
            in2_stored <= 1'b0;
            in1_buffer <= '0;
            in2_buffer <= '0;
            pipe_valid <= 1'b0;
            pipe_data  <= '0;
        end else begin
            if (in1_valid && in1_ready) begin
                in1_buffer <= in1_data;
                in1_stored <= 1'b1;
            end else if (pair_fire) begin
                in1_stored <= 1'b0;
            end

            if (in2_valid && in2_ready) begin
                in2_buffer <= in2_data;
                in2_stored <= 1'b1;
            end else if (pair_fire) begin
                in2_stored <= 1'b0;
            end

            if (pipe_valid == 1'b1) begin
                if (handshake_out) begin
                    if (pair_fire)
                        pipe_valid <= 1'b1;
                    else
                        pipe_valid <= 1'b0;
                end
            end else begin
                if (pair_fire)
                    pipe_valid <= 1'b1;
            end

            if (pair_fire)
                pipe_data <= calc_result;
        end
    end
    assign out_valid = pipe_valid;
    assign out_data  = pipe_data;
endmodule
