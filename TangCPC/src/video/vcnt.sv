// vcnt.sv - row / column counter of the clk32 video chain (the "virtual" HDMI raster).
//
// This is the counter part of the old 32 MHz hdmi.sv, unchanged in behaviour: 1024 columns per row (= 32 us),
// cy rows per frame (624, or the CPC frame length with V lock 'Follow'). The scandoubler, the OSD, the scan
// lines and the V pos / V lock controller of top.sv work on this raster. The real 27 MHz HDMI generator
// (hdmi.sv) only takes the picture (line RAM) and the row number (cy) from it.
module vcnt (
    input  logic       clk,        // clk32
    input  logic       reset,      // vreset: cx = 0, cy = v_start
    input  logic [9:0] v_start,
    input  logic       cy_arm,     // load the row counter with cy_val at the next row boundary (no reset)
    input  logic [9:0] cy_val,
    input  logic [9:0] frame_len,  // rows per frame
    output logic [9:0] cx,
    output logic [9:0] cy
);
initial begin cx = 10'd0; cy = 10'd0; end
reg       cy_pv = 1'b0;     // a row-counter load is pending (applied at the next row boundary)
reg [9:0] cy_pn = 10'd0;
always_ff @(posedge clk)
begin
    if (reset)
    begin
        cx <= 10'd0;
        cy <= v_start;
        cy_pv <= 1'b0;
    end
    else
    begin
        cx <= cx + 1'b1;                       // 1024 columns: wraps by itself
        if (cy_arm) begin cy_pv <= 1'b1; cy_pn <= cy_val; end
        if (cx == 10'd1023) begin
            // a loaded value (V pos / V lock correction) replaces the normal increment, once
            cy <= cy_pv ? cy_pn : (cy >= frame_len - 1'b1 ? 10'd0 : cy + 1'b1);
            cy_pv <= 1'b0;
        end
    end
end
endmodule
