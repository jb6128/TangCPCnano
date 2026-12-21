// video2hdmi.v
//
// CPC video chain (clk_sys = clk32, 1024 virtual columns per row) -> one-line RAM -> 27 MHz HDMI generator.
//   clk_sys domain : vcnt (virtual cx / cy raster used by scandoubler, OSD and V controller), line RAM writer
//   clk_pixel domain (27 MHz): hdmi.sv (864 x 624, TMDS at clk_pixel_x5 = 135 MHz), line RAM reader, 48 kHz audio clock
// Crossings: vreset (toggle + 3 FF), cy / frame_len / load / width options (2 FF, stable over a row; cy changes at
// the virtual row boundary, the clock domain samples it 16 us later), pixel data (line RAM, distance >= 11 us).

module video2hdmi (
          input clk_pixel_x5,   // 135 MHz HDMI clock
          input clk_pixel,      // 27 MHz HDMI pixel clock
          input clk_sys,        // 32 MHz CPC video chain (pixel data, raster counters)

          // video control inputs (clk_sys)
          input        vreset,   // top/left pixel reached
          input  [9:0] v_start,  // row counter value loaded by vreset (vertical picture position)
          input        cy_arm,   // load the row counter with cy_val at the next row boundary (no reset)
          input  [9:0] cy_val,
          input  [9:0] frame_len, // HDMI frame height in rows (624, or the CPC frame length with V lock 'Follow')
          output [9:0] cx_o,     // virtual column / row counter (for OSD and the V pos / V lock controller)
          output [9:0] cy_o,
          input        load_en,  // show the ROM load progress bar
          input  [4:0] load_blk, // bar cells filled (0..16)
          input [1:0]  vmode,    // Atari ST video mode
          input [1:0]  screen,   // active width: 0 = 768 px (narrow blanking), 1 / 2 / 3 = 720 px
          input        fullscreen, // 1: tell the display 16:9 (VIC 18), 0: 4:3 (VIC 17)

          input [5:0]  r,        // pixel of virtual column cx_o (clk_sys)
	  input [5:0]  g,
	  input [5:0]  b,

          // audio is encoded into the video
          input [15:0] audio[2],

	  // hdmi/tdms
	  output       tmds_clk_n,
	  output       tmds_clk_p,
	  output [2:0] tmds_d_n,
	  output [2:0] tmds_d_p  
);

parameter          PIXEL_CLOCK = 27_000_000;   

/* -------------------- clk_sys domain -------------------- */

wire [9:0] cx, cy;
vcnt vcnt_i (
    .clk(clk_sys), .reset(vreset), .v_start(v_start), .cy_arm(cy_arm), .cy_val(cy_val),
    .frame_len(frame_len), .cx(cx), .cy(cy)
);
assign cx_o = cx;
assign cy_o = cy;

wire [9:0]  rd_addr;
wire [17:0] rd_data;
linebuf linebuf_i (
    .clk_w(clk_sys), .wa(cx), .wd({r, g, b}),       // column cx holds the pixel of virtual column cx (like the old hdmi.sv sampled it)
    .clk_r(clk_pixel), .ra(rd_addr), .rq(rd_data)
);

reg vreset_tgl = 1'b0;
always @(posedge clk_sys) if (vreset) vreset_tgl <= ~vreset_tgl;

/* -------------------- clk_pixel domain -------------------- */

reg [2:0] vr_s = 3'b000;
reg [9:0] cy_s1 = 10'd0, cy_s2 = 10'd0;
reg [9:0] fl_s1 = 10'd624, fl_s2 = 10'd624;
reg [5:0] lb_s1 = 6'd0, lb_s2 = 6'd0;          // {load_en, load_blk}
reg [3:0] op_s1 = 4'd0, op_s2 = 4'd0;          // {screen, fullscreen, vmode[0] (unused)}
always @(posedge clk_pixel) begin
    vr_s  <= {vr_s[1:0], vreset_tgl};
    cy_s1 <= cy;          cy_s2 <= cy_s1;
    fl_s1 <= frame_len;   fl_s2 <= fl_s1;
    lb_s1 <= {load_en, load_blk};  lb_s2 <= lb_s1;
    op_s1 <= {screen, fullscreen, vmode[0]};  op_s2 <= op_s1;
end
wire reset27 = vr_s[2] ^ vr_s[1];

// generate 48khz audio clock, exact on average (27 MHz is not a multiple of 96 kHz)
reg clk_audio = 1'b0;
reg [25:0] aacc = 26'd0;
always @(posedge clk_pixel) begin
    if (aacc + 26'd96000 >= PIXEL_CLOCK) begin
        aacc <= aacc + 26'd96000 - PIXEL_CLOCK;
        clk_audio <= ~clk_audio;
    end else
        aacc <= aacc + 26'd96000;
end

wire [2:0] tmds;
wire tmds_clock;

hdmi #(
    .AUDIO_RATE(48000), .AUDIO_BIT_WIDTH(16),
    .VENDOR_NAME( { "MiSTle", 16'd0} ),
    .PRODUCT_DESCRIPTION( {"Atari ST", 64'd0} )
) hdmi(
  .clk_pixel_x5(clk_pixel_x5),
  .clk_pixel(clk_pixel),
  .clk_audio(clk_audio),
  .audio_sample_word( { audio[0], audio[1] } ),
  .tmds(tmds),
  .tmds_clock(tmds_clock),

  // video input
  .stmode(2'd1),     // PAL timing (the only one left)
  .screen(op_s2[3:2]),
  .fullscreen(op_s2[1]),
  .reset(reset27),   // signal to synchronize HDMI
  .cy_in(cy_s2),
  .frame_len(fl_s2),
  .rd_addr(rd_addr),
  .rd_data(rd_data),
  .load_en(lb_s2[5]),
  .load_blk(lb_s2[4:0])
);

// differential output
ELVDS_OBUF tmds_bufds [3:0] (
        .I({tmds_clock, tmds}),
        .O({tmds_clk_p, tmds_d_p}),
        .OB({tmds_clk_n, tmds_d_n})
);

endmodule
