module tb;

    localparam int CLK_HALF_PERIOD = 5;
    localparam int RESET_CYCLES    = 4;
    localparam int TIMEOUT_CYCLES  = 1000;

    logic clk = 1'b0;
    logic rst = 1'b1;
    int   errors = 0;

    always #CLK_HALF_PERIOD clk = ~clk;

    // Instantiate the DUT here.

    task automatic check(input string name, input logic [127:0] got, input logic [127:0] want);
        if (got !== want) begin
            errors++;
            $display("FAIL %s: got 0x%0h, want 0x%0h", name, got, want);
        end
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

        // Add tests here.

        if (errors != 0) $fatal(1, "FAIL: %0d error(s)", errors);
        $display("PASS");
        $finish;
    end

endmodule
