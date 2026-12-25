// AXI master tasks, included inside module tb.
// Signals change on the falling edge, handshakes are sampled on the rising edge.
// stall = 1 adds random delays on the valid and ready signals driven by the master.

// len is an int for the callers; only its low bits reach the bus.
/* verilator lint_off UNUSEDSIGNAL */

task automatic random_delay(input bit stall);
    if (stall) repeat ($urandom_range(3)) @(negedge clk);
endtask

task automatic send_aw(input logic [7:0] addr, input int len, input logic [ID_WIDTH-1:0] id);
    @(negedge clk);
    awaddr = addr; awlen = LEN_WIDTH'(len); awid = id; awvalid = 1;
    do @(posedge clk); while (!awready);
    @(negedge clk) awvalid = 0;
endtask

task automatic send_beat(input logic [DATA_WIDTH-1:0] value, input bit last);
    wdata = value; wlast = last; wvalid = 1;
    do @(posedge clk); while (!wready);
    @(negedge clk) begin wvalid = 0; wlast = 0; end
endtask

task automatic send_w(input int len, input burst_t data, input bit stall);
    for (int i = 0; i <= len; i++) begin
        random_delay(stall);
        send_beat(data[i], i == len);
    end
endtask

task automatic recv_b(input logic [ID_WIDTH-1:0] id, input bit stall);
    random_delay(stall);
    bready = 1;
    do @(posedge clk); while (!bvalid);
    check("bid", 128'(bid), 128'(id));
    check("bresp", 128'(bresp), 128'd0);
    @(negedge clk) bready = 0;
endtask

task automatic axi_write_burst(input logic [7:0] addr, input int len, input burst_t data,
                               input bit stall);
    logic [ID_WIDTH-1:0] id = ID_WIDTH'($urandom);
    send_aw(addr, len, id);
    send_w(len, data, stall);
    recv_b(id, stall);
endtask

task automatic axi_write(input logic [7:0] addr, input logic [DATA_WIDTH-1:0] value,
                         input bit stall = 0);
    burst_t data;
    data[0] = value;
    axi_write_burst(addr, 0, data, stall);
endtask

task automatic send_ar(input logic [7:0] addr, input int len, input logic [ID_WIDTH-1:0] id);
    @(negedge clk);
    araddr = addr; arlen = LEN_WIDTH'(len); arid = id; arvalid = 1;
    do @(posedge clk); while (!arready);
    @(negedge clk) arvalid = 0;
endtask

// Stops one beat past the expected length if rlast never comes.
task automatic recv_r(input int len, input logic [ID_WIDTH-1:0] id, input bit stall,
                      output burst_t data);
    int beats = 0;
    bit done = 0;
    while (!done && beats <= len + 1) begin
        rready = stall ? 1'($urandom) : 1'b1;
        @(posedge clk);
        if (rvalid && rready) begin
            if (beats < MAX_BEATS) data[beats] = rdata;
            check("rid", 128'(rid), 128'(id));
            check("rresp", 128'(rresp), 128'd0);
            check("rlast", 128'(rlast), 128'(beats == len));
            done = rlast;
            beats++;
        end
        @(negedge clk);
    end
    rready = 0;
    check_count("read beat count", beats, len + 1);
endtask

task automatic axi_read_burst(input logic [7:0] addr, input int len, input bit stall,
                              output burst_t data);
    logic [ID_WIDTH-1:0] id = ID_WIDTH'($urandom);
    send_ar(addr, len, id);
    recv_r(len, id, stall, data);
endtask

task automatic axi_read(input logic [7:0] addr, output logic [DATA_WIDTH-1:0] value,
                        input bit stall = 0);
    burst_t data;
    axi_read_burst(addr, 0, stall, data);
    value = data[0];
endtask

/* verilator lint_on UNUSEDSIGNAL */
