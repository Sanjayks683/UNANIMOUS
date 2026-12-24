`timescale 1ns/1ps
module monitor_tb;
    logic [7:0] step, sample_id;
    logic raw_valid, majority_go;
    logic [13:0] raw_gap, brake_limit;
    wire [7:0] age;
    wire brake;
    wire [1:0] reason;
    braking_monitor dut (.*);

    task automatic check(input integer ticks, input integer code);
        begin
            #1;
            if (age !== ticks || reason !== code || brake !== (code != 0))
                $fatal(1, "step=%d id=%d age=%d brake=%b reason=%d", step, sample_id, age, brake, reason);
        end
    endtask

    initial begin
        majority_go = 1;
        raw_valid = 1;
        brake_limit = 2200;
        raw_gap = 8200;
        // Constant distance and advancing IDs are fresh.
        for (int i = 16; i < 20; i++) begin
            step = i;
            sample_id = i;
            check(0, 0);
        end
        // An old ID must trip even as independent range data changes.
        for (int i = 1; i <= 3; i++) begin
            step = 19 + i;
            raw_gap = 8200 - i * 200;
            check(i, i == 3 ? 2 : 0);
        end
        raw_gap = brake_limit;
        check(3, 2);
        raw_valid = 0;
        check(3, 3);
        sample_id = step;
        check(0, 0);
        majority_go = 0;
        check(0, 1);
        majority_go = 1;
        raw_valid = 1;
        check(0, 1);
        raw_gap = brake_limit + 1;
        check(0, 0);
        // A stale 140 cm reading labelled fresh, with no trustworthy raw
        // path, can leave the monitor at GO through contact at tick 60.
        raw_gap = 2800;
        for (int i = 47; i <= 60; i++) begin
            step = i;
            sample_id = i;
            raw_valid = 0;
            check(0, 0);
            raw_valid = 1;
            check(0, 0);
        end
        step = 2;
        sample_id = 255;
        check(3, 2);
        $finish;
    end
endmodule
