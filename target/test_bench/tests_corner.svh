// Corner cases, included inside module tb.

// Write data is already valid when the address arrives.
task automatic test_w_before_aw();
    burst_t data;
    data[0] = $urandom;
    @(negedge clk);
    fork
        send_w(0, data, 0);
        send_aw(ADDR_DATA0, 0, 4'h8);
    join
    recv_b(4'h8, 0);
    check("data written", 128'(ctrl_data[31:0]), 128'(data[0]));
endtask

// The master is ready before the DUT raises valid.
task automatic test_ready_before_valid();
    logic [31:0] value = $urandom;
    burst_t data;
    @(negedge clk) bready = 1;
    axi_write(ADDR_DATA0, value);
    check("write with early bready", 128'(ctrl_data[31:0]), 128'(value));

    randomize_fifo_outputs();
    rready = 1;
    axi_read_burst(ADDR_DATA0, 3, 0, data);
    check_read_data(ADDR_DATA0, 3, data);
endtask

task automatic test_long_response_stall();
    burst_t data;
    data[0] = $urandom;
    send_aw(ADDR_DATA0, 0, 4'h9);
    send_w(0, data, 0);
    repeat (50) @(negedge clk);
    check("bvalid after long stall", 128'(bvalid), 128'd1);
    recv_b(4'h9, 0);

    randomize_fifo_outputs();
    send_ar(ADDR_DATA0, 3, 4'hA);
    repeat (50) @(negedge clk);
    check("rvalid after long stall", 128'(rvalid), 128'd1);
    recv_r(3, 4'hA, 0, data);
    check_read_data(ADDR_DATA0, 3, data);
endtask

task automatic test_full_in_middle_of_burst();
    burst_t data;
    for (int i = 0; i < 4; i++) data[i] = $urandom;
    send_aw(ADDR_DATA0, 3, 4'hB);
    send_beat(data[0], 0);
    send_beat(data[1], 0);
    I_full = 1;
    fork
        send_beat(data[2], 0);
        begin
            repeat (10) @(negedge clk);
            check("third word held off", 128'(ctrl_data[95:64] == data[2]), 128'd0);
            I_full = 0;
        end
    join
    send_beat(data[3], 1);
    recv_b(4'hB, 0);
    check("burst intact", ctrl_data, {data[3], data[2], data[1], data[0]});
endtask

// Full only blocks writes, empty only blocks pops.
task automatic test_flags_block_only_their_side();
    logic [31:0] value;
    int start_pushes = pushes;

    @(negedge clk) I_full = 1;
    axi_read(ADDR_FULL, value);
    check("read while full", 128'(value), 128'd1);
    clear_status();

    @(negedge clk) I_empty = 1;
    axi_write(ADDR_PUSH, 32'd0);
    repeat (2) @(negedge clk);
    check_count("push while empty", pushes - start_pushes, 1);
    clear_status();
endtask

// Each push must carry the fields written just before it.
task automatic test_back_to_back_push_pop();
    int start_pushes = pushes, start_pops = pops;
    logic [31:0] word, size, value;
    repeat (8) begin
        word = $urandom;
        size = $urandom;
        axi_write(ADDR_SIZE, size);
        axi_write(ADDR_DATA3, word);
        axi_write(ADDR_PUSH, $urandom);
        repeat (2) @(negedge clk);
        check("pushed data", pushed_data, {word, ctrl_data[95:0]});
        check("pushed size", 128'(pushed_size), 128'(size[3:0]));
    end
    check_count("one push each", pushes - start_pushes, 8);

    repeat (8) begin
        axi_read(ADDR_POP, value);
        check("pop read data", 128'(value), 128'd0);
    end
    check_count("one pop each", pops - start_pops, 8);
endtask

// A burst may start at the pop address or run past the end of the register map.
task automatic test_read_burst_edges();
    burst_t data;
    int start_pops = pops;

    randomize_status();
    I_empty = 0;
    axi_read_burst(ADDR_POP, 4, 0, data);
    check_read_data(ADDR_POP, 4, data);
    check_count("one pop per burst", pops - start_pops, 1);

    axi_read_burst(ADDR_ALMOST_EMPTY, MAX_BEATS - 1, 1, data);
    check_read_data(ADDR_ALMOST_EMPTY, MAX_BEATS - 1, data);
    clear_status();
endtask

// The stalled beat keeps its value; beats loaded later see the new FIFO data.
task automatic test_data_change_mid_burst();
    burst_t rest;
    logic [127:0] old_data;

    randomize_fifo_outputs();
    old_data = fifo_data;
    send_ar(ADDR_DATA0, 3, 4'hC);
    rready = 1;
    do @(posedge clk); while (!rvalid);
    @(negedge clk) rready = 0;
    repeat (2) @(negedge clk);
    fifo_data = ~old_data;
    repeat (2) @(negedge clk);
    recv_r(2, 4'hC, 0, rest);

    check("stalled beat", 128'(rest[0]), 128'(old_data[63:32]));
    check("next beat", 128'(rest[1]), 128'(fifo_data[95:64]));
    check("last beat", 128'(rest[2]), 128'(fifo_data[127:96]));
endtask

task automatic test_reset_with_responses_pending();
    burst_t data;
    data[0] = $urandom;
    send_aw(ADDR_DATA0, 0, 4'hD);
    send_w(0, data, 0);
    send_ar(ADDR_DATA0, 0, 4'hE);
    repeat (3) @(negedge clk);
    check("both responses pending", 128'({bvalid, rvalid}), 128'b11);

    apply_reset();
    test_reset_values();
    axi_write(ADDR_DATA0, data[0]);
    check("write after reset", 128'(ctrl_data[31:0]), 128'(data[0]));
endtask

// Targets the rdata load condition "~rvalid | rready" in the DUT, for every readable source:
//   ~rvalid : the first beat loads even though rready is still low
//   stalled : rdata does not follow its source while rvalid && !rready
//   rready  : the next beat loads when the current one is taken
task automatic check_rdata_load(input logic [7:0] addr);
    burst_t data;
    logic [31:0] first;

    randomize_fifo_outputs();
    randomize_status();
    first = expected_read(addr);
    send_ar(addr, 1, 4'hF);
    while (!rvalid) @(negedge clk);
    check($sformatf("first beat loaded, 0x%0h", addr), 128'(rdata), 128'(first));

    repeat (3) begin  // odd count, so every source ends up inverted
        {fifo_data, fifo_type, fifo_ctx_idx, fifo_encrypt, fifo_size} =
            ~{fifo_data, fifo_type, fifo_ctx_idx, fifo_encrypt, fifo_size};
        {I_full, I_almost_full, I_empty, I_almost_empty} =
            ~{I_full, I_almost_full, I_empty, I_almost_empty};
        @(negedge clk);
        check($sformatf("rdata held, 0x%0h", addr), 128'(rdata), 128'(first));
    end

    recv_r(1, 4'hF, 0, data);
    check($sformatf("stalled beat, 0x%0h", addr), 128'(data[0]), 128'(first));
    check($sformatf("next beat, 0x%0h", addr), 128'(data[1]), 128'(expected_read(addr + 8'd4)));
    clear_status();
endtask

task automatic test_rdata_load_condition();
    for (int addr = 0; addr <= int'(ADDR_EMPTY); addr += 4)
        if (addr != int'(ADDR_PUSH) && addr != int'(ADDR_POP))
            check_rdata_load(8'(addr));
endtask

task automatic run_corner_tests();
    test_w_before_aw();
    test_ready_before_valid();
    test_long_response_stall();
    test_full_in_middle_of_burst();
    test_flags_block_only_their_side();
    test_back_to_back_push_pop();
    test_read_burst_edges();
    test_data_change_mid_burst();
    test_rdata_load_condition();
    test_reset_with_responses_pending();
endtask
