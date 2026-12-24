module splash #(
    parameter TICK_CYCLES = 7500000,
    parameter FILTER_CYCLES = 500000,
    parameter SELECT_CYCLES = 30000000,
    parameter BIT_CYCLES = 434
) (
    input wire clk, reset_n,
    input wire [3:0] buttons_n,
    output wire [7:0] leds,
    output wire tx
);
    wire device_ready;
    splash_init init_monitor (.DEVICE_INIT_DONE(device_ready));

    // Both configuration and SW2 must release before the two-clock synchronizer.
    wire async_reset_n = device_ready && reset_n;
    logic [1:0] release_sync;
    always_ff @(posedge clk or negedge async_reset_n) begin
        if (!async_reset_n) release_sync <= 0;
        else release_sync <= {release_sync[0], 1'b1};
    end
    wire reset = !release_sync[1];
    logic [3:0] meta, synced, pressed, previous;
    logic [$clog2(FILTER_CYCLES)-1:0] stable [0:3];
    integer b;
    always_ff @(posedge clk) begin
        if (reset) begin
            meta <= 0;
            synced <= 0;
            pressed <= 0;
            previous <= 0;
            for (b = 0; b < 4; b = b + 1) stable[b] <= 0;
        end else begin
            meta <= ~buttons_n;
            synced <= meta;
            previous <= pressed;
            for (b = 0; b < 4; b = b + 1) begin
                if (synced[b] == pressed[b]) stable[b] <= 0;
                else if (stable[b] == FILTER_CYCLES - 1) begin
                    pressed[b] <= synced[b];
                    stable[b] <= 0;
                end else stable[b] <= stable[b] + 1'b1;
            end
        end
    end
    wire start = previous[0] && !pressed[0];
    // Sample held faults on release of SW3, then accept only fresh presses.
    wire [3:1] requests = start ? pressed[3:1] : pressed[3:1] & ~previous[3:1];
    wire [1:0] manual_fault = requests[3] ? 3 : requests[2] ? 2 : requests[1] ? 1 : 0;
    wire running, done;
    wire [7:0] step;
    localparam [1:0] SHARED = 2, RAW_LOSS = 3;
    logic [1:0] preset;
    // SW4 + SW5 arms the pair on release of SW3. Keep each result until restart.
    wire first_run = pressed[3:1] == 3'b011;
    wire second_run = done && preset == SHARED && pressed[3:1] == 0;
    wire start_preset = start && (first_run || second_run);
    always_ff @(posedge clk) begin
        if (reset) preset <= 0;
        else if (start) preset <= first_run ? SHARED : second_run ? RAW_LOSS : 0;
    end
    // Schedule only the fault. The motion model samples it on the selected tick.
    wire [1:0] scheduled_fault = step == 48 ? preset : 0;
    wire [1:0] start_fault = start_preset ? 0 : manual_fault;
    wire [1:0] run_fault = preset != 0 ? scheduled_fault : manual_fault;
    wire [1:0] inject = start ? start_fault : run_fault;
    logic [$clog2(SELECT_CYCLES)-1:0] select_count;
    logic [1:0] choice;
    logic [$clog2(TICK_CYCLES)-1:0] clock_count;
    wire tick = clock_count == TICK_CYCLES - 1;
    wire [5:0] selected_speed = choice == 0 ? 10 : choice == 1 ? 20 : 30;
    wire [5:0] speed = start_preset ? 20 : selected_speed;
    always_ff @(posedge clk) begin
        if (reset || start_preset) choice <= 1;
        else if (pressed[0] && select_count == SELECT_CYCLES - 1)
            choice <= choice == 2 ? 0 : choice + 1'b1;
        if (reset || !pressed[0] || select_count == SELECT_CYCLES - 1) select_count <= 0;
        else select_count <= select_count + 1'b1;
        if (reset || start || tick) clock_count <= 0;
        else clock_count <= clock_count + 1'b1;
    end

    wire [7:0] fault_step, vote_step, brake_step, margin, brake_age, latency;
    wire [1:0] fault, reason;
    wire [5:0] initial_speed;
    wire [13:0] vote_gap, guard_gap;
    wire [2:0] brake_votes;
    approach model (
        .clk(clk), .reset(reset), .start(start), .tick(tick), .speed(speed), .inject(inject),
        .running(running), .done(done), .step(step), .fault_step(fault_step),
        .vote_step(vote_step), .brake_step(brake_step), .fault(fault), .reason(reason),
        .initial_speed(initial_speed), .vote_gap(vote_gap), .guard_gap(guard_gap),
        .margin(margin), .brake_age(brake_age), .latency(latency), .brake_votes(brake_votes)
    );
    wire [7:0] result = {vote_gap == 0, guard_gap == 0, brake_votes, 1'b0, reason};
    assign leds = pressed[0] || (!running && !done) ? (8'd1 << choice) : done ? result : margin;
    wire [127:0] record = {8'h01, 2'b0, initial_speed, 6'b0, fault, fault_step, step,
        vote_step, brake_step, 6'b0, reason, 5'b0, brake_votes, brake_age, margin,
        latency, 2'b0, vote_gap, 2'b0, guard_gap};
    report_tx #(.BIT_CYCLES(BIT_CYCLES)) uart (
        .clk(clk), .reset(reset), .ready(done), .record(record), .tx(tx)
    );
endmodule
