module cus_fifo #(
    parameter CTX_IDX_WIDTH = 2,
    parameter FIFO_TYPE_WIDTH = 2
) (
    input clk,
    input rst,

    input [FIFO_TYPE_WIDTH-1:0] I_type,
    input I_encrypt,
    input [CTX_IDX_WIDTH-1:0] I_ctx_idx,
    input [127:0] I_data,
    input [3:0] I_size,

    output [FIFO_TYPE_WIDTH-1:0] O_type,
    output O_encrypt,
    output [CTX_IDX_WIDTH-1:0] O_ctx_idx,
    output [127:0] O_data,
    output [3:0] O_size,

    output O_full,
    output O_almost_full,
    output I_empty,
    output I_almost_empty
);

    // FIFO instances

endmodule
