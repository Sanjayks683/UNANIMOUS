`timescale 1ns/1ps
// Icarus drives only the configuration status used by the board logic.
module splash_init (output logic DEVICE_INIT_DONE);
    initial DEVICE_INIT_DONE = 0;
endmodule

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

    task automatic check_start_fault(input integer offset);
        begin
            buttons_n[0] = 0;
            repeat (8) @(negedge clk);
            if (offset < 0) buttons_n[2] = 0;
            @(negedge clk);
            buttons_n[0] = 1;
            if (offset == 0) buttons_n[2] = 0;
            @(negedge clk);
            buttons_n[2] = 0;
            repeat (24) @(negedge clk);
            if (dut.fault !== 2 || dut.fault_step !== 0)
                $fatal(1, "Lost SW5 at start offset %0d", offset);
            buttons_n[2] = 1;
            repeat (10) @(negedge clk);
        end
    endtask

    task automatic check_fault_priority;
        begin
            button(0, 8);
            buttons_n[3:1] = 3'b000;
            repeat (16) @(negedge clk);
            buttons_n[3:1] = 3'b111;
            if (dut.fault !== 3 || dut.fault_step !== 0)
                $fatal(1, "Simultaneous fault priority");
            repeat (10) @(negedge clk);
            button(2, 8);
            if (dut.fault !== 3 || dut.fault_step !== 0)
                $fatal(1, "Second fault replaced the first");
            button(0, 8);
            if (!dut.running || dut.done || dut.step !== 0 || dut.fault !== 0 ||
                dut.brake_step !== 255 || dut.margin !== 0 || dut.latency !== 0)
                $fatal(1, "Restart retained previous state");
        end
    endtask

    task automatic check_contact_boundary;
        begin
            // The raw timeout at tick 50 leaves exactly one stopping distance.
            wait (dut.step == 48);
            button(3, 8);
            wait (dut.done);
            @(negedge clk); // Allow the result mux to settle after done rises.
            if (dut.brake_step !== 50 || dut.brake_age !== 3 || dut.margin !== 0 ||
                dut.guard_gap !== 0 || leds !== 8'b11111011)
                $fatal(1, "Zero clearance must count as contact");
            @(negedge tx);
            repeat (3 * BIT_CYCLES) @(negedge clk);
            reset_n = 0;
            repeat (4) @(negedge clk);
            if (tx !== 1 || dut.done || dut.running || leds !== 2)
                $fatal(1, "Reset failed to interrupt UART");
            reset_n = 1;
            repeat (6) @(negedge clk);
        end
    endtask

    task automatic check_pair(input integer pause_cycles);
        begin
            buttons_n[2:1] = 2'b00;
            button(0, 8);
            buttons_n[2:1] = 2'b11;
            repeat (12) @(negedge clk);
            button(3, 8); // A manual request must not move the scheduled fault.
            wait (dut.done);
            @(negedge clk);
            if (dut.initial_speed !== 20 || dut.fault_step !== 48 || dut.fault !== 2 ||
                dut.brake_step !== 49 || dut.guard_gap !== 200 || leds !== 8'hB9)
                $fatal(1, "Shared freeze preset");
            receive_frame();
            repeat (pause_cycles) @(negedge clk);
            button(0, 8);
            wait (dut.done);
            @(negedge clk);
            if (dut.initial_speed !== 20 || dut.fault_step !== 48 || dut.fault !== 3 ||
                dut.brake_step !== 50 || dut.guard_gap !== 0 || leds !== 8'hFB)
                $fatal(1, "Raw loss preset");
            receive_frame();
        end
    endtask

    integer scenario;
    initial begin
        repeat (5) @(negedge clk);
        reset_n = 1;
        button(0, 8);
        if (dut.reset !== 1 || dut.running !== 0 || tx !== 1)
            $fatal(1, "Start accepted before device initialization");
        #3 dut.init_monitor.DEVICE_INIT_DONE = 1;
        @(negedge clk);
        if (dut.reset !== 1) $fatal(1, "Early reset release");
        @(negedge clk);
        if (dut.reset !== 0) $fatal(1, "Reset held after synchronization");
        repeat (4) @(negedge clk);
        if (leds !== 2 || tx !== 1) $fatal(1, "Idle state");
        button(0, 2);
        if (dut.running) $fatal(1, "Accepted bounce");
        check_start_fault(0);
        check_start_fault(-1);
        check_start_fault(1);
        check_fault_priority();
        check_contact_boundary();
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
        button(0, 40);
        if (dut.initial_speed !== 10) $fatal(1, "Speed wrap");
        check_pair(0);
        check_pair(250);
        button(0, 8);
        wait (dut.step == 51);
        if (dut.fault !== 0 || dut.initial_speed !== 20) $fatal(1, "Preset persisted");
        reset_n = 0;
        repeat (4) @(negedge clk);
        if (dut.running || dut.done || tx !== 1) $fatal(1, "Reset during run");
        $finish;
    end
    initial #2000000 $fatal(1, "Board test timed out");
endmodule
