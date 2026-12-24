`timescale 1ns/1ps
module sweep;
    reg clk = 0, reset = 1, start = 0, tick = 0;
    reg [5:0] speed;
    reg [1:0] inject = 0;
    wire running, done;
    wire [7:0] step, fault_step, vote_step, brake_step, margin, brake_age, latency;
    wire [1:0] fault, reason;
    wire [5:0] initial_speed;
    wire [13:0] vote_gap, guard_gap;
    wire [2:0] brake_votes;
    approach dut (.*);
    always #10 clk = !clk;
    integer scenario, at_step, ticks;
    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        for (speed = 10; speed <= 30; speed = speed + 1) begin
            for (scenario = 0; scenario <= 3; scenario = scenario + 1) begin
                for (at_step = 0; at_step <= (scenario == 0 ? 0 : 130); at_step = at_step + 1) begin
                    start = 1;
                    @(negedge clk);
                    start = 0;
                    ticks = 0;
                    while (!done && ticks < 160) begin
                        inject = ticks == at_step ? scenario : 0;
                        tick = 1;
                        @(negedge clk);
                        inject = 0;
                        tick = 0;
                        repeat (2) @(negedge clk);
                        ticks = ticks + 1;
                    end
                    if (!done || running) $fatal(1, "Run failed to terminate");
                    $display("%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                        initial_speed, scenario, at_step, step, fault, fault_step, vote_step,
                        brake_step, reason, brake_votes, brake_age, margin, latency, vote_gap, guard_gap);
                end
            end
        end
        $finish;
    end
endmodule
