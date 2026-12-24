module tb;

    localparam int CLK_HALF_PERIOD = 5;
    localparam int RESET_CYCLES    = 4;
    localparam int TIMEOUT_CYCLES  = 1000;

    logic clk = 1'b0;
    logic rst = 1'b1;
    int   errors = 0;

    always #CLK_HALF_PERIOD clk = ~clk;

    localparam int DATA_WIDTH = 32;
    localparam int ID_WIDTH   = 4;
    localparam int LEN_WIDTH  = 4;

    // FIFO register addresses used by the tests
    localparam logic [7:0] ADDR_SIZE  = 8'd0;
    localparam logic [7:0] ADDR_DATA0 = 8'd16;
    localparam logic [7:0] ADDR_PUSH  = 8'd32;

    // AXI master side
    logic [7:0]            awaddr = '0, araddr = '0;
    logic                  awvalid = 0, wvalid = 0, wlast = 0, bready = 0, arvalid = 0, rready = 0;
    logic [ID_WIDTH-1:0]   awid = '0, arid = '0, bid, rid;
    logic [LEN_WIDTH-1:0]  awlen = '0, arlen = '0;
    logic [DATA_WIDTH-1:0] wdata = '0, rdata;
    logic [3:0]            wstrb = '1;
    logic                  awready, wready, bvalid, arready, rvalid, rlast;
    logic [1:0]            bresp, rresp;

    // FIFO side
    logic         I_full = 0, I_almost_full = 0, I_empty = 0, I_almost_empty = 0;
    logic [127:0] fifo_data = 128'h44444444_33333333_22222222_11111111;
    logic [1:0]   fifo_type = '0, fifo_ctx_idx = '0, ctrl_type, ctrl_ctx_idx;
    logic         fifo_encrypt = 0, ctrl_encrypt, ctrl_push, ctrl_pop;
    logic [3:0]   fifo_size = '0, ctrl_size;
    logic [127:0] ctrl_data;

    int pushes = 0;
    always @(posedge clk) if (ctrl_push) pushes++;

    axi2fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .ID_WIDTH(ID_WIDTH),
        .LEN_WIDTH(LEN_WIDTH)
    ) dut (.*);

    // Single-beat write. Signals change on the falling edge, handshakes are sampled on the rising edge.
    task automatic axi_write(input logic [7:0] addr, input logic [DATA_WIDTH-1:0] data);
        @(negedge clk) begin awaddr = addr; awvalid = 1; end
        do @(posedge clk); while (!awready);
        @(negedge clk) begin awvalid = 0; wdata = data; wlast = 1; wvalid = 1; end
        do @(posedge clk); while (!wready);
        @(negedge clk) begin wvalid = 0; wlast = 0; bready = 1; end
        do @(posedge clk); while (!bvalid);
        check("bresp", 128'(bresp), 128'd0);
        @(negedge clk) bready = 0;
    endtask

    // Burst read. Stops one beat past the expected length if rlast never comes.
    task automatic axi_read(input logic [7:0] addr, input logic [LEN_WIDTH-1:0] len,
                            output int beats, output logic [DATA_WIDTH-1:0] first);
        bit done = 0;
        beats = 0;
        @(negedge clk) begin araddr = addr; arlen = len; arvalid = 1; end
        do @(posedge clk); while (!arready);
        @(negedge clk) begin arvalid = 0; rready = 1; end
        while (!done && beats <= int'(len) + 1) begin
            @(posedge clk);
            if (rvalid) begin
                if (beats == 0) first = rdata;
                beats++;
                done = rlast;
            end
        end
        @(negedge clk) rready = 0;
    endtask

    task automatic check(input string name, input logic [127:0] got, input logic [127:0] want);
        if (got !== want) begin
            errors++;
            $display("FAIL %s: got 0x%0h, want 0x%0h", name, got, want);
        end
    endtask

    task automatic test_write_push();
        int start_pushes = pushes;
        axi_write(ADDR_SIZE, 32'd5);
        check("size", 128'(ctrl_size), 128'd5);
        axi_write(ADDR_DATA0, 32'hcafe_f00d);
        check("data0", 128'(ctrl_data[31:0]), 128'hcafe_f00d);
        axi_write(ADDR_PUSH, 32'd1);
        repeat (2) @(posedge clk);
        check("push count", 128'(pushes - start_pushes), 128'd1);
    endtask

    // Write data must not be accepted unless an address is waiting for it.
    task automatic test_w_waits_for_aw();
        @(negedge clk);
        check("wready before AW", 128'(wready), 128'd0);
        awaddr = ADDR_DATA0; awvalid = 1;
        do @(posedge clk); while (!awready);
        @(negedge clk) begin awvalid = 0; wdata = 32'h1; wlast = 1; wvalid = 1; end
        do @(posedge clk); while (!wready);
        @(negedge clk) begin wvalid = 0; wlast = 0; end
        check("wready while response pending", 128'(wready), 128'd0);
        bready = 1;
        do @(posedge clk); while (!bvalid);
        @(negedge clk) bready = 0;
    endtask

    task automatic test_read_burst(input logic [LEN_WIDTH-1:0] len);
        int beats;
        logic [DATA_WIDTH-1:0] first;
        axi_read(ADDR_DATA0, len, beats, first);
        check("read beats", 128'(beats), 128'(int'(len) + 1));
        check("first beat", 128'(first), 128'h11111111);
    endtask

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
        repeat (RESET_CYCLES) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        test_w_waits_for_aw();
        test_write_push();
        test_read_burst(4'd3);
        test_read_burst(4'd15);

        if (errors != 0) $fatal(1, "FAIL: %0d error(s)", errors);
        $display("PASS");
        $finish;
    end

endmodule
