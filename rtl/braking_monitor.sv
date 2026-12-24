// Source IDs and the local tick share an 8-bit sequence space. A run
// finishes within 160 ticks, so subtraction also covers a freeze at tick 0.
module braking_monitor (
    input wire [7:0] step, sample_id,
    input wire raw_valid,
    input wire [13:0] raw_gap, brake_limit,
    input wire majority_go,
    output wire [7:0] age,
    output wire brake,
    output wire [1:0] reason
);
    assign age = step - sample_id;
    wire timeout = age >= 3;
    wire envelope = raw_valid && raw_gap <= brake_limit;
    assign brake = timeout || envelope || !majority_go;
    // The serial record has room for one reason. Report timeouts first.
    assign reason = timeout ? (raw_valid ? 2'd2 : 2'd3) : brake ? 2'd1 : 2'd0;
endmodule
