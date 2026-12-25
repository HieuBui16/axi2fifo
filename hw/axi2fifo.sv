// AXI to FIFO interface
// Feature:
//  + AXI4
//  + Single transaction
//  + No outstanding transaction
//  + Full strobe
//  + Full size
//  + No unalign address
// Descriptions: This module convert restricted AXI4 to a custom FIFO interface (not normal FIFO), used to read data from FIFO output and write data/config to the FIFO.
//               The FIFO interface has these input ports: I_type, I_encrypt, I_ctx_idx, I_size, I_data, I_push, I_pop
//                                      and these output ports: O_type, O_encrypt, O_ctx_idx, O_size, O_full, O_almost_full, O_empty, O_almost_empty
//               There are total 5 fifo instances to store each type of (I_type, I_encrypt, I_ctx_idx, I_size, I_data). Push and Pop of all fifo must be in the same cycle. There for FIFO status of all FIFO are the same.
//               When FIFO is not full and all the inputs are fed by AXI4 bus master via this interface, the push can be issued for one cycle to push all these data to the FIFO.
//               When FIFO is not empty, a pop can be issued to get the data via output ports (except for status ports). One cycle after pop asserted, data will be appeared on outputs.

module axi2fifo #(
    parameter DATA_WIDTH      = 32,
    parameter ID_WIDTH        = 4,
    parameter LEN_WIDTH       = 4,
    parameter CTX_IDX_WIDTH   = 2,
    parameter FIFO_TYPE_WIDTH = 2
) (
    input clk,
    input rst,

    // Write Address channel
    input [7:0] awaddr,
    input       awvalid,
    input [ID_WIDTH-1:0] awid,
    /* verilator lint_off UNUSEDSIGNAL */  // wlast ends the burst
    input [LEN_WIDTH-1:0] awlen,
    /* verilator lint_on UNUSEDSIGNAL */
    output                awready,

    // Write data channel
    input [DATA_WIDTH-1:0] wdata,
    /* verilator lint_off UNUSEDSIGNAL */  // only full-strobe writes are supported
    input [(DATA_WIDTH/8)-1:0] wstrb,
    /* verilator lint_on UNUSEDSIGNAL */
    input wvalid,
    input wlast,
    output wready,

    // Write Response Channel
    output reg [1:0] bresp,
    output reg bvalid,
    output reg [ID_WIDTH-1:0] bid,
    input bready,

    // Read Address Channel
    input [7:0] araddr,
    input arvalid,
    input [ID_WIDTH-1:0] arid,
    input [LEN_WIDTH-1:0] arlen,
    output arready,

    // Read Data Channel
    output reg [DATA_WIDTH-1:0] rdata,
    output reg [1:0] rresp,
    output reg rvalid,
    output reg [ID_WIDTH-1:0] rid,
    output rlast,
    input rready,

    // Status from FIFO
    input I_full,
    input I_almost_full,
    input I_empty,
    input I_almost_empty,

    // Data from FIFO
    input [127:0] fifo_data,
    input [FIFO_TYPE_WIDTH-1:0] fifo_type,
    input fifo_encrypt,
    input [CTX_IDX_WIDTH-1:0] fifo_ctx_idx,
    input [3:0] fifo_size,

    // Control signals to FIFO
    output [FIFO_TYPE_WIDTH-1:0] ctrl_type,
    output ctrl_encrypt,
    output [CTX_IDX_WIDTH-1:0] ctrl_ctx_idx,
    output [3:0] ctrl_size,
    output [127:0] ctrl_data,
    output ctrl_push,
    output ctrl_pop
);
    localparam FIFO_SIZE_BASE_ADDR = 0;
    localparam FIFO_CTX_BASE_ADDR = 4;
    localparam FIFO_ENC_BASE_ADDR = 8;
    localparam FIFO_TYPE_BASE_ADDR = 12;
    localparam FIFO_DATA0_BASE_ADDR = 16;
    localparam FIFO_DATA1_BASE_ADDR = 20;
    localparam FIFO_DATA2_BASE_ADDR = 24;
    localparam FIFO_DATA3_BASE_ADDR = 28;
    localparam FIFO_PUSH_BASE_ADDR = 32;
    localparam FIFO_POP_BASE_ADDR = 36;
    localparam FIFO_ALMOST_FULL_BASE_ADDR = 40;
    localparam FIFO_FULL_BASE_ADDR = 44;
    localparam FIFO_ALMOST_EMPTY_BASE_ADDR = 48;
    localparam FIFO_EMPTY_BASE_ADDR = 52;

    reg [FIFO_TYPE_WIDTH-1:0] type_r;
    reg                       encrypt_r;
    reg [CTX_IDX_WIDTH-1:0] ctx_idx_r;
    reg [3:0] size_r;
    reg push_r;
    reg [127:0] data_r;
    reg pop_r;

    assign ctrl_type = type_r;
    assign ctrl_encrypt = encrypt_r;
    assign ctrl_ctx_idx = ctx_idx_r;
    assign ctrl_size = size_r;
    assign ctrl_data = data_r;
    assign ctrl_push = push_r & ~I_full;
    assign ctrl_pop = pop_r & ~I_empty;

    // Internal signals
    reg ar_busy;
    reg aw_busy;

    // Assignments for ready signals
    assign awready = ~aw_busy;
    assign wready = aw_busy & ~bvalid & ~I_full;
    assign arready = ~ar_busy;

    reg [LEN_WIDTH:0] r_counter;
    reg [7:0] r_addr_reg;
    reg [7:0] w_addr_reg;
    reg [ID_WIDTH-1:0] w_id_reg;
    reg [ID_WIDTH-1:0] r_id_reg;

    // Address and data of the next read beat to present
    wire [7:0] r_next_addr = (rvalid & rready) ? r_addr_reg + 8'd4 : r_addr_reg;
    reg [DATA_WIDTH-1:0] r_next_data;

    // Write
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            aw_busy <= '0;
            bvalid <= '0;
            bresp <= '0;
            bid <= '0;

            type_r <= '0;
            encrypt_r <= '0;
            ctx_idx_r <= '0;
            size_r <= '0;
            push_r <= '0;
            data_r <= '0;

            w_addr_reg <= '0;
            w_id_reg <= '0;
        end
        else begin
            push_r <= '0;
            if (aw_busy) begin
                if (wvalid & wready) begin
                    w_addr_reg <= w_addr_reg + 8'd4;
                    if (wlast) begin
                        bvalid <= 1'b1;
                        bid <= w_id_reg;
                        bresp <= 2'b00; // OKEY response
                    end
                    case (w_addr_reg)
                        FIFO_SIZE_BASE_ADDR: size_r <= wdata[3:0];
                        FIFO_CTX_BASE_ADDR: ctx_idx_r <= wdata[CTX_IDX_WIDTH-1:0];
                        FIFO_ENC_BASE_ADDR: encrypt_r <= wdata[0];
                        FIFO_TYPE_BASE_ADDR: type_r <= wdata[FIFO_TYPE_WIDTH-1:0];
                        FIFO_DATA0_BASE_ADDR: data_r[31:0] <= wdata[31:0];
                        FIFO_DATA1_BASE_ADDR: data_r[63:32] <= wdata[31:0];
                        FIFO_DATA2_BASE_ADDR: data_r[95:64] <= wdata[31:0];
                        FIFO_DATA3_BASE_ADDR: data_r[127:96] <= wdata[31:0];
                        FIFO_PUSH_BASE_ADDR: push_r <= 1'b1;
                    endcase
                end
            end
            else if (awvalid & ~aw_busy) begin
                aw_busy <= 1'b1;
                w_addr_reg <= awaddr;
                w_id_reg <= awid;
            end
            if (bvalid & bready) begin
                bvalid <= 1'b0;
                aw_busy <= 1'b0;
            end
        end
    end

    // Read
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ar_busy <= 1'b0;
            rdata <= '0;
            rresp <= '0;
            rvalid <= '0;
            rid <= '0;
            r_addr_reg <= '0;
            r_id_reg <= '0;
            r_counter <= '0;
            pop_r <= '0;
        end
        else begin
            pop_r <= '0;
            // Read Address Handshake
            if (arvalid & ~ar_busy) begin
                ar_busy <= 1'b1;
                r_counter <= {1'b0, arlen} + 1'b1;
                r_addr_reg <= araddr;
                r_id_reg <= arid;
                if (araddr == FIFO_POP_BASE_ADDR)
                    pop_r <= 1'b1;
            end
            else if (ar_busy) begin
                rvalid <= 1'b1;
                rid <= r_id_reg;
                // Load only when the channel is free, so rdata holds while stalled
                if (~rvalid | rready)
                    rdata <= r_next_data;
                if (rvalid & rready) begin
                    r_addr_reg <= r_addr_reg + 8'd4;
                    rresp <= 2'b0; // OKEY response
                    if (r_counter > 1)
                        r_counter <= r_counter - 1'b1;    
                end
            end

            if (rvalid & rready && rlast) begin
                rvalid <= 1'b0;
                ar_busy <= 1'b0;
            end
        end
    end

    assign rlast = r_counter == 1;

    always_comb begin
        r_next_data = '0;
        case (r_next_addr)
            FIFO_TYPE_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_type);
            FIFO_SIZE_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_size);
            FIFO_CTX_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_ctx_idx);
            FIFO_ENC_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_encrypt);
            FIFO_FULL_BASE_ADDR: r_next_data = DATA_WIDTH'(I_full);
            FIFO_ALMOST_FULL_BASE_ADDR: r_next_data = DATA_WIDTH'(I_almost_full);
            FIFO_EMPTY_BASE_ADDR: r_next_data = DATA_WIDTH'(I_empty);
            FIFO_ALMOST_EMPTY_BASE_ADDR: r_next_data = DATA_WIDTH'(I_almost_empty);
            FIFO_DATA0_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_data[31:0]);
            FIFO_DATA1_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_data[63:32]);
            FIFO_DATA2_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_data[95:64]);
            FIFO_DATA3_BASE_ADDR: r_next_data = DATA_WIDTH'(fifo_data[127:96]);
            default: r_next_data = '0;
        endcase
    end

endmodule
