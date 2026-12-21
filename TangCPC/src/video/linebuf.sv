// linebuf.sv - one HDMI row (1024 x 18 bit, one BSRAM) between the clk32 video chain and the 27 MHz HDMI generator.
// Written at clk_w (column = virtual cx), read at clk_r with a registered output. Only the reader's distance to
// the writer matters (see hdmi.sv, RESET_CX), no handshake is needed.
module linebuf (
    input  logic        clk_w,
    input  logic [9:0]  wa,
    input  logic [17:0] wd,
    input  logic        clk_r,
    input  logic [9:0]  ra,
    output logic [17:0] rq
);
(* ramstyle = "no_rw_check" *) reg [17:0] mem [0:1023];
always_ff @(posedge clk_w) mem[wa] <= wd;
always_ff @(posedge clk_r) rq <= mem[ra];
endmodule
