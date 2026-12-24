// Repeat the last completed run. A receiver can join at any byte after
// reconnecting USB, even if no host was present during the experiment.
module report_tx #(parameter BIT_CYCLES = 434) (
    input wire clk, reset, ready,
    input wire [127:0] record,
    output wire tx
);
    logic [8:0] shift;
    logic [$clog2(BIT_CYCLES)-1:0] divider;
    logic [3:0] bits_left;
    logic [5:0] index;
    logic [135:0] data;
    logic [22:0] interval;
    wire [3:0] digit = data[135:132];
    wire [7:0] hex_char = digit < 10 ? 8'd48 + digit : 8'd55 + digit;
    wire [7:0] next_byte = index == 0 ? 8'h40 : index == 35 ? 8'h0a : hex_char;
    assign tx = shift[0];

    function automatic logic [7:0] checksum(input [127:0] payload);
        integer i;
        begin
            checksum = 0;
            for (i = 0; i < 16; i = i + 1)
                checksum = checksum ^ payload[i*8 +: 8];
        end
    endfunction

    always_ff @(posedge clk) begin
        if (reset || !ready) begin
            shift <= '1;
            bits_left <= 0;
            divider <= 0;
            interval <= 0;
            index <= 0;
            data <= 0;
        end else if (bits_left != 0) begin
            if (divider == BIT_CYCLES - 1) begin
                divider <= 0;
                shift <= {1'b1, shift[8:1]};
                bits_left <= bits_left - 1'b1;
            end else divider <= divider + 1'b1;
        end else if (interval != 0) begin
            interval <= interval - 1'b1;
        end else begin
            // The high fill bit supplies the stop bit after eight data bits.
            shift <= {next_byte, 1'b0};
            bits_left <= 10;
            if (index == 0) data <= {record, checksum(record)};
            else data <= data << 4;
            if (index == 35) begin
                index <= 0;
                interval <= 5000000;
            end else index <= index + 1'b1;
        end
    end
endmodule
