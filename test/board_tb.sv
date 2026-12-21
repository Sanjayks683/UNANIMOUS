`timescale 1ns/1ps
module board_tb;
    reg clk = 0, reset_n = 0;
    reg [3:0] buttons_n = 15;
    wire [7:0] leds;
    wire tx;
    localparam BIT_CYCLES = 8;
    splash #(.FILTER_CYCLES(4), .TICK_CYCLES(12), .SELECT_CYCLES(32),
             .BIT_CYCLES(BIT_CYCLES)) dut (.*);
    always #10 clk = ~clk;

    task automatic button(input integer index, input integer cycles);
        begin
            buttons_n[index] = 0;
            repeat (cycles) @(negedge clk);
            buttons_n[index] = 1;
            repeat (9) @(negedge clk);
        end
    endtask

    task automatic receive_frame;
        integer i, j;
        reg [7:0] symbol;
        begin
            for (i = 0; i < 36; i = i + 1) begin
                @(negedge tx);
                repeat (BIT_CYCLES / 2) @(negedge clk);
                if (tx !== 0) $fatal(1, "Missing start bit");
                for (j = 0; j < 8; j = j + 1) begin
                    repeat (BIT_CYCLES) @(negedge clk);
                    symbol[j] = tx;
                end
                repeat (BIT_CYCLES) @(negedge clk);
                if (tx !== 1) $fatal(1, "Missing stop bit");
                $write("%c", symbol);
            end
        end
    endtask

    integer scenario;
    initial begin
        repeat (5) @(negedge clk);
        reset_n = 1;
        repeat (6) @(negedge clk);
        if (leds !== 2 || tx !== 1) $fatal(1, "Idle state");
        button(0, 2);
        if (dut.running) $fatal(1, "Accepted bounce");
        for (scenario = 0; scenario <= 3; scenario = scenario + 1) begin
            button(0, 8);
            if (!dut.running || dut.done) $fatal(1, "Start failed");
            wait (dut.step == 47);
            if (scenario != 0) button(scenario, 8);
            wait (dut.done);
            receive_frame();
            if (leds[7] !== (scenario >= 2) || leds[6] !== 0)
                $fatal(1, "Wrong impact indicator");
        end
        button(0, 40);
        if (dut.initial_speed !== 30) $fatal(1, "Speed selector");
        reset_n = 0;
        repeat (4) @(negedge clk);
        if (dut.running || dut.done || tx !== 1) $fatal(1, "Reset during run");
        $finish;
    end
    initial #2000000 $fatal(1, "Board test timed out");
endmodule
