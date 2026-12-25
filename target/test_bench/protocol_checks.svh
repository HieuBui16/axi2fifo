// Always-on bus protocol checks, included inside module tb.

// Transactions in flight, as seen on the bus
bit write_open = 0, wlast_done = 0, read_open = 0;

// Values of the previous cycle, for "hold until ready" checks
bit b_stalled = 0, r_stalled = 0;
logic [ID_WIDTH+1:0]            b_held;
logic [DATA_WIDTH+ID_WIDTH+2:0] r_held;

// Number of cycles each FIFO strobe was high
int pushes = 0, pops = 0;

// What the FIFO would have stored at the last push
logic [127:0] pushed_data;
logic [3:0]   pushed_size;

always @(posedge clk) begin
    if (rst) begin
        write_open = 0; wlast_done = 0; read_open = 0;
        b_stalled = 0; r_stalled = 0;
    end else begin
        check_write_channels();
        check_read_channels();
        check_fifo_strobes();
    end
end

task automatic check_write_channels();
    if (b_stalled) begin
        check("bvalid held until bready", 128'(bvalid), 128'd1);
        check("bid/bresp stable", 128'({bid, bresp}), 128'(b_held));
    end
    if (bvalid) check("bvalid only after wlast", 128'(wlast_done), 128'd1);
    if (write_open) check("awready low while write open", 128'(awready), 128'd0);
    else            check("wready low without address", 128'(wready), 128'd0);

    b_stalled = bvalid && !bready;
    b_held = {bid, bresp};
    if (awvalid && awready) write_open = 1;
    if (wvalid && wready && wlast) wlast_done = 1;
    if (bvalid && bready) begin
        write_open = 0;
        wlast_done = 0;
    end
endtask

task automatic check_read_channels();
    if (r_stalled) begin
        check("rvalid held until rready", 128'(rvalid), 128'd1);
        check("rdata/rid/rresp/rlast stable", 128'({rdata, rid, rresp, rlast}), 128'(r_held));
    end
    if (rvalid) check("rvalid only after AR", 128'(read_open), 128'd1);
    if (read_open) check("arready low while read open", 128'(arready), 128'd0);

    r_stalled = rvalid && !rready;
    r_held = {rdata, rid, rresp, rlast};
    if (arvalid && arready) read_open = 1;
    if (rvalid && rready && rlast) read_open = 0;
endtask

task automatic check_fifo_strobes();
    if (ctrl_push) begin
        pushes++;
        pushed_data = ctrl_data;
        pushed_size = ctrl_size;
        check("no push while full", 128'(I_full), 128'd0);
    end
    if (ctrl_pop) begin
        pops++;
        check("no pop while empty", 128'(I_empty), 128'd0);
    end
endtask
