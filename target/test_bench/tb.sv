// Test bench style: blocking assignments in clocked blocks, rst sampled synchronously.
/* verilator lint_off BLKSEQ */
/* verilator lint_off SYNCASYNCNET */
module tb;

    localparam int CLK_HALF_PERIOD = 5;
    localparam int RESET_CYCLES    = 4;
    localparam int TIMEOUT_CYCLES  = 20000;

    localparam int DATA_WIDTH = 32;
    localparam int ID_WIDTH   = 4;
    localparam int LEN_WIDTH  = 4;
    localparam int MAX_BEATS  = 1 << LEN_WIDTH;

    // Register map of the DUT
    localparam logic [7:0] ADDR_SIZE         = 8'd0;
    localparam logic [7:0] ADDR_CTX          = 8'd4;
    localparam logic [7:0] ADDR_ENC          = 8'd8;
    localparam logic [7:0] ADDR_TYPE         = 8'd12;
    localparam logic [7:0] ADDR_DATA0        = 8'd16;
    localparam logic [7:0] ADDR_DATA3        = 8'd28;
    localparam logic [7:0] ADDR_PUSH         = 8'd32;
    localparam logic [7:0] ADDR_POP          = 8'd36;
    localparam logic [7:0] ADDR_ALMOST_FULL  = 8'd40;
    localparam logic [7:0] ADDR_FULL         = 8'd44;
    localparam logic [7:0] ADDR_ALMOST_EMPTY = 8'd48;
    localparam logic [7:0] ADDR_EMPTY        = 8'd52;
    localparam logic [7:0] ADDR_UNMAPPED     = 8'h80;

    typedef logic [DATA_WIDTH-1:0] burst_t [MAX_BEATS];

    logic clk = 1'b0;
    logic rst = 1'b1;
    int   errors = 0;

    always #CLK_HALF_PERIOD clk = ~clk;

    // AXI master side
    logic [7:0]            awaddr = '0, araddr = '0;
    logic                  awvalid = 0, wvalid = 0, wlast = 0, bready = 0, arvalid = 0, rready = 0;
    logic [ID_WIDTH-1:0]   awid = '0, arid = '0, bid, rid;
    logic [LEN_WIDTH-1:0]  awlen = '0, arlen = '0;
    logic [DATA_WIDTH-1:0] wdata = '0, rdata;
    logic [3:0]            wstrb = '1;
    logic                  awready, wready, bvalid, arready, rvalid, rlast;
    logic [1:0]            bresp, rresp;

    // FIFO side. There is no FIFO model: the outputs of the FIFO are random values.
    logic         I_full = 0, I_almost_full = 0, I_empty = 0, I_almost_empty = 0;
    logic [127:0] fifo_data = '0;
    logic [1:0]   fifo_type = '0, fifo_ctx_idx = '0, ctrl_type, ctrl_ctx_idx;
    logic         fifo_encrypt = 0, ctrl_encrypt, ctrl_push, ctrl_pop;
    logic [3:0]   fifo_size = '0, ctrl_size;
    logic [127:0] ctrl_data;

    axi2fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .ID_WIDTH(ID_WIDTH),
        .LEN_WIDTH(LEN_WIDTH)
    ) dut (.*);

    task automatic check(input string name, input logic [127:0] got, input logic [127:0] want);
        if (got !== want) begin
            errors++;
            $display("FAIL %s at %0t: got 0x%0h, want 0x%0h", name, $time, got, want);
        end
    endtask

    task automatic check_count(input string name, input int got, input int want);
        check(name, 128'(got), 128'(want));
    endtask

    `include "axi_master.svh"
    `include "protocol_checks.svh"
    `include "tests.svh"
    `include "tests_corner.svh"

    initial begin
        string wave_file;
        if ($value$plusargs("wave=%s", wave_file)) begin
            $dumpfile(wave_file);
            $dumpvars(0, tb);
        end
    end

    initial begin
        repeat (TIMEOUT_CYCLES) @(posedge clk);
        $fatal(1, "FAIL: timeout after %0d cycles", TIMEOUT_CYCLES);
    end

    initial begin
        apply_reset();
        run_all_tests();
        if (errors != 0) $fatal(1, "FAIL: %0d error(s)", errors);
        $display("PASS");
        $finish;
    end

endmodule
