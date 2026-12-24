// One tick is 50 ms of model time. Speed is in 0.1 m/s and gaps are
// in half millimetres, so braking at 2 m/s^2 costs exactly 5*v*v units.
module approach (
    input wire clk, reset, start, tick,
    input wire [5:0] speed,
    input wire [1:0] inject,
    output logic running, done,
    output logic [7:0] step, fault_step, vote_step, brake_step,
    output logic [1:0] fault, reason,
    output logic [5:0] initial_speed,
    output logic [13:0] vote_gap, guard_gap,
    output logic [7:0] margin, brake_age, latency,
    output logic [2:0] brake_votes
);
    localparam [7:0] NEVER = 8'hff;
    localparam [1:0] SINGLE = 1, SHARED = 2, RAW_LOSS = 3;
    logic [5:0] vote_speed, guard_speed;
    logic [13:0] frozen_gap;
    logic [7:0] sample_id;
    logic [1:0] pending;
    logic deciding;
    logic [7:0] cycles, valid_cycle;

    // Each robot travels at the initial speed until its first brake, then
    // braking is latched. Compute the stopping term once per run. The
    // supported range 10..30 bounds v^2 at 900 and 5*v^2 at 4500.
    wire [9:0] speed_squared = speed * speed;
    logic [12:0] stopping;
    wire [8:0] stride = {initial_speed, 3'b0} + {initial_speed, 1'b0};

    // A request is sampled on the next model tick. Keep the first fault
    // until restart so each log describes one reproducible experiment.
    wire [1:0] request = pending != 0 ? pending : inject;
    wire [1:0] sample_mode = fault != 0 ? fault : request;
    wire [1:0] mode = fault;
    wire frozen = mode == SHARED || mode == RAW_LOSS;
    wire [13:0] shared_gap = frozen ? frozen_gap : vote_gap;
    wire [13:0] a_gap = mode == SINGLE ? frozen_gap : shared_gap;
    wire [13:0] vote_limit = stopping + stride;
    // Controllers A, B and C keep 20, 10 and 0 mm of extra clearance.
    wire [2:0] go = {a_gap > vote_limit + 40, shared_gap > vote_limit + 20,
                     shared_gap > vote_limit};
    wire majority = (go[0] && go[1]) || (go[1] && go[2]) || (go[2] && go[0]);
    wire vote_brake = vote_step != NEVER || !majority;

    wire [7:0] age;
    wire monitor_brake;
    wire [1:0] monitor_reason;
    braking_monitor monitor (
        .step(step), .sample_id(sample_id), .raw_valid(mode != RAW_LOSS),
        .raw_gap(guard_gap), .brake_limit(vote_limit), .majority_go(majority),
        .age(age), .brake(monitor_brake), .reason(monitor_reason)
    );

    // Margin LEDs use the simulated position even during raw sensor loss.
    wire [7:0] safe_delay;
    for (genvar d = 0; d < 8; d++) begin : delays
        wire [11:0] extra = (d[0] ? {3'b0, stride} : 12'd0) +
                            (d[1] ? {2'b0, stride, 1'b0} : 12'd0) +
                            (d[2] ? {1'b0, stride, 2'b0} : 12'd0);
        assign safe_delay[d] = guard_gap > stopping + extra;
    end
    wire guard_brake = brake_step != NEVER || monitor_brake;
    // Shift and add to keep constant multipliers out of the DSP fabric.
    wire [8:0] vote_travel = {vote_speed, 3'b0} + {vote_speed, 1'b0} - (vote_brake ? 9'd5 : 9'd0);
    wire [8:0] guard_travel = {guard_speed, 3'b0} + {guard_speed, 1'b0} - (guard_brake ? 9'd5 : 9'd0);
    wire vote_finished = vote_speed == 0 || vote_gap == 0;
    wire guard_finished = guard_speed == 0 || guard_gap == 0;

    always_ff @(posedge clk) begin
        if (reset || start) begin
            running <= !reset;
            done <= 0;
            initial_speed <= speed;
            stopping <= {speed_squared, 2'b0} + speed_squared;
            vote_speed <= speed;
            guard_speed <= speed;
            vote_gap <= 12000;
            guard_gap <= 12000;
            frozen_gap <= 12000;
            step <= 0;
            fault <= 0;
            pending <= reset ? 2'd0 : inject;
            sample_id <= NEVER;
            fault_step <= NEVER;
            vote_step <= NEVER;
            brake_step <= NEVER;
            brake_votes <= 0;
            margin <= 0;
            brake_age <= 0;
            reason <= 0;
            latency <= 0;
            deciding <= 0;
            cycles <= 0;
            valid_cycle <= 0;
        end else if (running) begin
            cycles <= cycles + 1'b1;
            if (fault == 0 && pending == 0 && inject != 0)
                pending <= inject;
            if (tick && !deciding) begin
                // Freeze the delivered sequence with the distance sample.
                if (sample_mode != SHARED && sample_mode != RAW_LOSS)
                    sample_id <= step;
                valid_cycle <= cycles;
                deciding <= 1;
                if (fault == 0 && request != 0 && !(vote_finished && guard_finished)) begin
                    fault <= request;
                    fault_step <= step;
                end
            end else if (deciding) begin
                deciding <= 0;
                if (vote_finished && guard_finished) begin
                    running <= 0;
                    done <= 1;
                end else begin
                    step <= step + 1'b1;
                    if (mode == 0) frozen_gap <= vote_gap;
                    if (!vote_finished) begin
                        vote_gap <= vote_gap > vote_travel ? vote_gap - vote_travel : 0;
                        if (vote_brake) begin
                            vote_speed <= vote_speed - 1'b1;
                            if (vote_step == NEVER) vote_step <= step;
                        end
                    end
                    if (!guard_finished) begin
                        guard_gap <= guard_gap > guard_travel ? guard_gap - guard_travel : 0;
                        if (brake_step == NEVER) margin <= safe_delay;
                        if (guard_brake) begin
                            guard_speed <= guard_speed - 1'b1;
                            if (brake_step == NEVER) begin
                                brake_step <= step;
                                brake_age <= age;
                                brake_votes <= go;
                                latency <= cycles - valid_cycle;
                                reason <= monitor_reason;
                            end
                        end
                    end
                end
            end
        end
    end
endmodule
