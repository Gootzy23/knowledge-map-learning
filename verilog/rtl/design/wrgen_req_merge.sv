module wrgen_req_merge #(
    parameter int MERGE_NUM  = 2,
    parameter int DATA_WIDTH = 512,
    parameter int MASK_WIDTH = 64,
    parameter int ADDR_WIDTH = 34,
    parameter int ADDR_STEP  = 64
) (
    input  logic                                    clk,
    input  logic                                    rst_n,
    // Input Interface
    input  logic                                    in_vld,
    input  logic [ADDR_WIDTH-1:0]                   in_addr,
    input  logic [DATA_WIDTH-1:0]                   in_dat,
    input  logic [MASK_WIDTH-1:0]                   in_msk,
    input  logic                                    in_lst,
    output logic                                    in_rdy,
    // Output Interface
    output logic                                    out_vld,
    output logic [ADDR_WIDTH-1:0]                   out_addr,
    output logic [MERGE_NUM*DATA_WIDTH-1:0]         out_dat,
    output logic [MERGE_NUM*MASK_WIDTH-1:0]         out_msk,
    output logic                                    out_lst,
    input  logic                                    out_rdy
);

    localparam int COUNT_WIDTH = (MERGE_NUM < 2) ? 1 : $clog2(MERGE_NUM + 1);

    logic [DATA_WIDTH-1:0] buffer_dat [0:MERGE_NUM-1];
    logic [MASK_WIDTH-1:0] buffer_msk [0:MERGE_NUM-1];
    logic [ADDR_WIDTH-1:0] first_addr;
    logic [ADDR_WIDTH-1:0] last_addr;
    logic [COUNT_WIDTH-1:0] count;
    logic                    continuous;

    always_comb begin
        continuous = (in_addr == last_addr + ADDR_STEP);

        in_rdy  = 1'b0;
        out_vld = 1'b0;
        out_addr = first_addr;
        out_dat  = '0;
        out_msk  = '0;
        out_lst  = 1'b0;

        for (int lane = 0; lane < MERGE_NUM; lane = lane + 1) begin
            if (lane < count) begin
                out_dat[lane*DATA_WIDTH +: DATA_WIDTH] = buffer_dat[lane];
                out_msk[lane*MASK_WIDTH +: MASK_WIDTH] = buffer_msk[lane];
            end
        end

        if (count == 0) begin
            if (in_vld && in_lst) begin
                out_vld = 1'b1;
                out_addr = in_addr;
                out_dat[0 +: DATA_WIDTH] = in_dat;
                out_msk[0 +: MASK_WIDTH] = in_msk;
                out_lst = 1'b1;
                in_rdy = out_rdy;
            end else begin
                in_rdy = 1'b1;
            end
        end else if (in_vld && !continuous) begin
            // 地址不连续时先送出已经缓存的数据
            out_vld = 1'b1;
            out_lst = 1'b0;
            in_rdy = 1'b0;
        end else if (in_vld && (in_lst || count == MERGE_NUM-1)) begin
            out_vld = 1'b1;
            out_dat[count*DATA_WIDTH +: DATA_WIDTH] = in_dat;
            out_msk[count*MASK_WIDTH +: MASK_WIDTH] = in_msk;
            out_lst = in_lst;
            in_rdy = out_rdy;
        end else begin
            in_rdy = 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            first_addr <= '0;
            last_addr <= '0;
            count <= '0;
            for (int lane = 0; lane < MERGE_NUM; lane = lane + 1) begin
                buffer_dat[lane] <= '0;
                buffer_msk[lane] <= '0;
            end
        end else if (count != 0 && in_vld && !continuous) begin
            if (out_rdy)
                count <= '0;
        end else if (in_vld && in_rdy) begin
            if (count == 0) begin
                if (!in_lst) begin
                    first_addr <= in_addr;
                    last_addr <= in_addr;
                    buffer_dat[0] <= in_dat;
                    buffer_msk[0] <= in_msk;
                    count <= 1;
                end
            end else if (in_lst || count == MERGE_NUM-1) begin
                count <= '0;
            end else begin
                buffer_dat[count] <= in_dat;
                buffer_msk[count] <= in_msk;
                last_addr <= in_addr;
                count <= count + 1'b1;
            end
        end
    end
endmodule
