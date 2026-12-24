// Test cases, included inside module tb.

task automatic apply_reset();
    @(negedge clk);
    rst = 1;
    awvalid = 0; wvalid = 0; wlast = 0; bready = 0; arvalid = 0; rready = 0;
    repeat (RESET_CYCLES) @(negedge clk);
    rst = 0;
endtask

// Random FIFO outputs that never equal what was written to the FIFO inputs.
task automatic randomize_fifo_outputs();
    @(negedge clk);
    for (int i = 0; i < 4; i++) begin
        logic [31:0] word = $urandom;
        fifo_data[32*i +: 32] = (word == ctrl_data[32*i +: 32]) ? ~word : word;
    end
    fifo_type    = 2'($urandom);
    fifo_ctx_idx = 2'($urandom);
    fifo_encrypt = 1'($urandom);
    fifo_size    = 4'($urandom);
    if (fifo_type == ctrl_type) fifo_type = ~fifo_type;
    if (fifo_ctx_idx == ctrl_ctx_idx) fifo_ctx_idx = ~fifo_ctx_idx;
    if (fifo_encrypt == ctrl_encrypt) fifo_encrypt = ~fifo_encrypt;
    if (fifo_size == ctrl_size) fifo_size = ~fifo_size;
endtask

task automatic randomize_status();
    @(negedge clk);
    {I_full, I_almost_full, I_empty, I_almost_empty} = 4'($urandom);
endtask

task automatic clear_status();
    @(negedge clk);
    {I_full, I_almost_full, I_empty, I_almost_empty} = '0;
endtask

function automatic logic [DATA_WIDTH-1:0] expected_read(input logic [7:0] addr);
    case (addr)
        ADDR_SIZE:         return 32'(fifo_size);
        ADDR_CTX:          return 32'(fifo_ctx_idx);
        ADDR_ENC:          return 32'(fifo_encrypt);
        ADDR_TYPE:         return 32'(fifo_type);
        8'd16:             return fifo_data[31:0];
        8'd20:             return fifo_data[63:32];
        8'd24:             return fifo_data[95:64];
        ADDR_DATA3:        return fifo_data[127:96];
        ADDR_ALMOST_FULL:  return 32'(I_almost_full);
        ADDR_FULL:         return 32'(I_full);
        ADDR_ALMOST_EMPTY: return 32'(I_almost_empty);
        ADDR_EMPTY:        return 32'(I_empty);
        default:           return '0;
    endcase
endfunction

task automatic check_read_data(input logic [7:0] addr, input int len, input burst_t data);
    for (int i = 0; i <= len; i++)
        check($sformatf("rdata at 0x%0h", addr + 8'(4 * i)), 128'(data[i]),
              128'(expected_read(addr + 8'(4 * i))));
endtask

task automatic check_fifo_inputs_zero(input string when_);
    check({when_, ": ctrl fields"},
          128'({ctrl_size, ctrl_ctx_idx, ctrl_encrypt, ctrl_type}), 128'd0);
    check({when_, ": ctrl_data"}, ctrl_data, 128'd0);
    check({when_, ": valids"}, 128'({bvalid, rvalid, ctrl_push, ctrl_pop}), 128'd0);
endtask

task automatic test_reset_values();
    @(negedge clk);
    check_fifo_inputs_zero("after reset");
    check("awready/arready after reset", 128'({awready, arready}), 128'b11);
    check("wready after reset", 128'(wready), 128'd0);
endtask

// Every writable register with random values and random bus delays.
task automatic test_register_writes();
    logic [31:0] value;
    repeat (20) begin
        value = $urandom; axi_write(ADDR_SIZE, value, 1); check("size", 128'(ctrl_size), 128'(value[3:0]));
        value = $urandom; axi_write(ADDR_CTX, value, 1);  check("ctx", 128'(ctrl_ctx_idx), 128'(value[1:0]));
        value = $urandom; axi_write(ADDR_ENC, value, 1);  check("encrypt", 128'(ctrl_encrypt), 128'(value[0]));
        value = $urandom; axi_write(ADDR_TYPE, value, 1); check("type", 128'(ctrl_type), 128'(value[1:0]));
        for (int i = 0; i < 4; i++) begin
            value = $urandom;
            axi_write(ADDR_DATA0 + 8'(4 * i), value, 1);
            check("data word", 128'(ctrl_data[32*i +: 32]), 128'(value));
        end
    end
endtask

// Every address, including write-only and unmapped ones, which read as zero.
task automatic test_register_reads();
    logic [31:0] value;
    repeat (10) begin
        randomize_fifo_outputs();
        randomize_status();
        for (int addr = 0; addr <= int'(ADDR_EMPTY); addr += 4) begin
            if (addr == int'(ADDR_POP)) continue;
            axi_read(8'(addr), value, 1);
            check($sformatf("read 0x%0h", addr), 128'(value), 128'(expected_read(8'(addr))));
        end
        axi_read(ADDR_UNMAPPED, value, 1);
        check("read unmapped", 128'(value), 128'd0);
    end
    clear_status();
endtask

// Every burst length, from a random start address.
task automatic test_read_bursts();
    burst_t data;
    for (int len = 0; len < MAX_BEATS; len++) begin
        for (int stall = 0; stall < 2; stall++) begin
            logic [7:0] addr = 8'(4 * $urandom_range(13));
            randomize_fifo_outputs();
            axi_read_burst(addr, len, stall[0], data);
            check_read_data(addr, len, data);
        end
    end
endtask

// One burst that fills every field and ends on the push register.
task automatic test_write_burst_and_push();
    burst_t data;
    repeat (8) begin
        int start_pushes = pushes;
        for (int i = 0; i < MAX_BEATS; i++) data[i] = $urandom;
        axi_write_burst(ADDR_SIZE, int'(ADDR_PUSH) / 4, data, 1'($urandom));
        repeat (2) @(negedge clk);
        check("burst size", 128'(ctrl_size), 128'(data[0][3:0]));
        check("burst ctx/enc/type", 128'({ctrl_ctx_idx, ctrl_encrypt, ctrl_type}),
              128'({data[1][1:0], data[2][0], data[3][1:0]}));
        check("burst data", ctrl_data, {data[7], data[6], data[5], data[4]});
        check("one push per push write", 128'(pushes - start_pushes), 128'd1);
    end
endtask

// A full FIFO stalls the write. The push happens once, after the FIFO has room.
task automatic test_full_stalls_write();
    int start_pushes = pushes;
    @(negedge clk) I_full = 1;
    fork
        axi_write(ADDR_PUSH, $urandom);
        begin
            repeat (10) @(negedge clk);
            check("wready low while full", 128'(wready), 128'd0);
            check("no response while full", 128'(bvalid), 128'd0);
            check("no push while stalled", 128'(pushes - start_pushes), 128'd0);
            I_full = 0;
        end
    join
    repeat (2) @(negedge clk);
    check("push after full clears", 128'(pushes - start_pushes), 128'd1);
endtask

task automatic test_pop();
    logic [31:0] value;
    burst_t data;
    int start_pops = pops;

    axi_read(ADDR_POP, value);
    check("pop read data", 128'(value), 128'd0);
    check("one pop per pop read", 128'(pops - start_pops), 128'd1);

    @(negedge clk) I_empty = 1;
    axi_read(ADDR_POP, value);
    check("no pop when empty", 128'(pops - start_pops), 128'd1);
    clear_status();

    // Only a read that starts at the pop address pops.
    axi_read_burst(ADDR_PUSH, 3, 0, data);
    check("burst across pop address", 128'(pops - start_pops), 128'd1);

    // Data that appears after the pop is what the next reads return.
    axi_read(ADDR_POP, value, 1);
    randomize_fifo_outputs();
    axi_read_burst(ADDR_SIZE, 7, 1, data);
    check_read_data(ADDR_SIZE, 7, data);
endtask

// Writes to read-only and unmapped addresses are accepted and change nothing.
task automatic test_ignored_writes();
    logic [127:0] data_before = ctrl_data;
    logic [8:0]   fields_before = {ctrl_size, ctrl_ctx_idx, ctrl_encrypt, ctrl_type};
    int start_pushes = pushes, start_pops = pops;

    axi_write(ADDR_POP, $urandom);
    axi_write(ADDR_FULL, $urandom);
    axi_write(ADDR_EMPTY, $urandom);
    axi_write(ADDR_UNMAPPED, $urandom);

    check("data unchanged", ctrl_data, data_before);
    check("fields unchanged", 128'({ctrl_size, ctrl_ctx_idx, ctrl_encrypt, ctrl_type}),
          128'(fields_before));
    check("no push or pop", 128'((pushes - start_pushes) + (pops - start_pops)), 128'd0);
endtask

// A second address is held on the bus while the first transaction is open.
task automatic test_single_outstanding();
    burst_t data;
    logic [31:0] value = $urandom;
    logic [31:0] inverted = ~value;

    send_aw(ADDR_DATA0, 0, 4'h1);
    fork
        send_aw(ADDR_DATA3, 0, 4'h2);
        begin
            data[0] = inverted;
            send_w(0, data, 0);
            repeat (5) @(negedge clk);
            recv_b(4'h1, 0);
        end
    join
    data[0] = value;
    send_w(0, data, 0);
    recv_b(4'h2, 0);
    check("first write", 128'(ctrl_data[31:0]), 128'(inverted));
    check("second write", 128'(ctrl_data[127:96]), 128'(value));

    send_ar(ADDR_DATA0, 3, 4'h3);
    fork
        send_ar(ADDR_DATA3, 0, 4'h4);
        recv_r(3, 4'h3, 1, data);
    join
    recv_r(0, 4'h4, 0, data);
    check_read_data(ADDR_DATA3, 0, data);
endtask

task automatic test_concurrent_read_write();
    burst_t wr, rd;
    repeat (20) begin
        int len = $urandom_range(3);
        for (int i = 0; i <= len; i++) wr[i] = $urandom;
        randomize_fifo_outputs();
        fork
            axi_write_burst(ADDR_DATA0, len, wr, 1);
            axi_read_burst(ADDR_DATA0, len, 1, rd);
        join
        check_read_data(ADDR_DATA0, len, rd);
        for (int i = 0; i <= len; i++)
            check("concurrent write", 128'(ctrl_data[32*i +: 32]), 128'(wr[i]));
    end
endtask

// The FIFO status can change while the master is not ready. rdata must not.
task automatic test_status_change_during_stall();
    send_ar(ADDR_FULL, 0, 4'h5);
    while (!rvalid) @(negedge clk);
    @(negedge clk) I_full = 1;  // after one stalled cycle has been seen
    repeat (3) @(negedge clk);
    rready = 1;
    @(negedge clk) rready = 0;
    clear_status();
endtask

task automatic test_reset_during_transfer();
    burst_t data;
    logic [31:0] value = $urandom;

    send_aw(ADDR_DATA0, 3, 4'h6);
    data[0] = $urandom;
    send_w(0, data, 0);
    send_ar(ADDR_DATA0, 7, 4'h7);
    repeat (3) @(negedge clk);
    apply_reset();
    test_reset_values();

    axi_write(ADDR_DATA0, value);
    check("write after reset", 128'(ctrl_data[31:0]), 128'(value));
    randomize_fifo_outputs();
    axi_read_burst(ADDR_DATA0, 3, 0, data);
    check_read_data(ADDR_DATA0, 3, data);
endtask

task automatic run_all_tests();
    test_reset_values();
    test_register_writes();
    test_register_reads();
    test_read_bursts();
    test_write_burst_and_push();
    test_full_stalls_write();
    test_pop();
    test_ignored_writes();
    test_single_outstanding();
    test_concurrent_read_write();
    test_status_change_during_stall();
    test_reset_during_transfer();
endtask
