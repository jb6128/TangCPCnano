// Implementation of HDMI Spec v1.4a
// By Sameer Puri https://github.com/sameer

// The original hdmi.sv generated its own timing completely independent.
// CPCTang: this HDMI generator runs on its own 27 MHz pixel clock (864 x 624, 31250 Hz / 50.08 Hz,
// a standard 27 MHz HDMI mode that all tested sinks accept). It is NOT the clock of the CPC video chain
// (clk32): the picture comes from a one-line RAM (video2hdmi.v), and the row number of every HDMI row is
// taken from the row counter of the clk32 video chain (cy_in, sampled once per row). 864 pixels at 27 MHz
// and 1024 at 32 MHz are both 32 us, so the two row rates are identical (same crystal).

module hdmi 
#(
    // The IT content bit indicates that image samples are generated in an ad-hoc
    // manner (e.g. directly from values in a framebuffer, as by a PC video
    // card) and therefore aren't suitable for filtering or analog
    // reconstruction.  This is probably what you want if you treat pixels
    // as "squares".  If you generate a properly bandlimited signal or obtain
    // one from elsewhere (e.g. a camera), this can be turned off.
    //
    // This flag also tends to cause receivers to treat RGB values as full
    // range (0-255).
    parameter bit IT_CONTENT = 1'b1,

    // As specified in Section 7.3, the minimal audio requirements are met: 16-bit or more L-PCM audio at 32 kHz, 44.1 kHz, or 48 kHz.
    // See Table 7-4 or README.md for an enumeration of sampling frequencies supported by HDMI.
    // Note that sinks may not support rates above 48 kHz.
    parameter int AUDIO_RATE = 44100,

    // Defaults to 16-bit audio, the minmimum supported by HDMI sinks. Can be anywhere from 16-bit to 24-bit.
    parameter int AUDIO_BIT_WIDTH = 16,

    // Some HDMI sinks will show the source product description below to users (i.e. in a list of inputs instead of HDMI 1, HDMI 2, etc.).
    // If you care about this, change it below.
    parameter bit [8*8-1:0] VENDOR_NAME = {"Unknown", 8'd0}, // Must be 8 bytes null-padded 7-bit ASCII
    parameter bit [8*16-1:0] PRODUCT_DESCRIPTION = {"FPGA", 96'd0}, // Must be 16 bytes null-padded 7-bit ASCII
    parameter bit [7:0] SOURCE_DEVICE_INFORMATION = 8'h00 // See README.md or CTA-861-G for the list of valid codes
)
(
    input logic			      clk_pixel_x5,
    input logic			      clk_pixel,
    input logic			      clk_audio,
    // synchronous reset back to 0,0
    input logic			      reset,    // one clk_pixel pulse: row start moved to RESET_CX (aligns the row to the line RAM writer)
    input logic			      serializer_reset, // TMDS serializers: power-on / PLL lock loss only
    input logic [9:0]		      cy_in,    // row number of the clk32 video chain (stable for a whole row, sampled at the row start)
    input logic [9:0]		      frame_len, // HDMI frame height in rows (624 normally; V lock 'Follow' = CPC frame length)
    output logic [9:0]		      rd_addr,  // line RAM read address; rd_data is registered, so it shows column cx one clock after rd_addr = cx
    input logic [17:0]		      rd_data,  // {r[5:0], g[5:0], b[5:0]} of column cx
    input logic [1:0]		      stmode, // atari st video mode, 0=60hz ntsc, 1=50hz pal, 2=mono
    input logic			      fullscreen,
    input logic [1:0]		      screen,   // try to adopt to wide (4:3) screens
    input logic			      load_en,  // ROM load progress bar on/off
    input logic [4:0]		      load_blk, // filled cells 0..16 (25 pixels each)
    input logic [AUDIO_BIT_WIDTH-1:0] audio_sample_word [1:0],

    // These outputs go to your HDMI port
`ifdef TMDS_BY_LOGIC
    output logic [5:0] tmds,       // 6+2 pins/pmod used for hdmi
    output logic [1:0] tmds_clock
`else
   // These outputs go to your HDMI port
    output logic [2:0] tmds,
    output logic tmds_clock
`endif    
);

localparam int NUM_CHANNELS = 3;
logic hsync;
logic vsync;

logic [1:0] invert;

// stmode: 0=NTSC, 1=PAL, 2=MONO

// Atari ST in PAL outputs 840 pixels per line
// but (our) HDMI implementation expects the width to be a multiple of 16
// Also demos opening the screen can only address 832 pixels properly

// Frame height should be 625/525, but has to be 626/526 for Atari ST
// in PAL/NTSC mode

// screen mode 0 is "standard" video with either 720x480 (ntsc) or
// 720x576 (pal) pixels
wire std = (screen == 2'd0);   
   
// Atari ST mode table:
//                          frame   screen s_start   s_len
// NTSC    848x484@60Hz  aspect 1.75    
wire [43:0] htiming0  = { 11'd1016, std?11'd720:11'd848, 11'd16, 11'd62 };  
wire [39:0] vtiming0  = {  10'd526, std?10'd480:10'd484,  10'd9,  10'd6 };
wire [7:0] cea0 = 8'd2; // CEA is HDMI mode in group 1
   
// PAL     832x576@50hz  aspect 1.44   948x576@50hz
// 27 MHz: 864 px per row. 720 px: CEA blanking 12 + 64 + 68 (front porch + hsync + back porch);
// screen == 0 (OSD Width '768 px'): 768 px with 12 + 40 + 44 (narrow, not accepted by every sink).
wire [43:0] htiming1  = { 11'd864, (screen == 2'd0)?11'd768:11'd720, 11'd12, (screen == 2'd0)?11'd40:11'd64 };  
wire [39:0] vtiming1  = {  10'd624, 10'd576,  10'd5,  10'd5 };
wire [7:0] cea1 = fullscreen ? 8'd18 : 8'd17;   // 720x576p50: VIC 17 = 4:3, VIC 18 = 16:9
   
// MONO    640x400@71hz  aspect 1.6    
wire [43:0] htiming2  = { 11'd896, 11'd640, 11'd24, 11'd72 };
wire [39:0] vtiming2  = { 10'd501, 10'd400,  10'd5,  10'd5 };  
wire [7:0] cea2 = 8'd2;
   
wire [91:0]  timing0 = {  htiming0, vtiming0, cea0 };
wire [91:0]  timing1 = {  htiming1, vtiming1, cea1 };
wire [91:0]  timing2 = {  htiming2, vtiming2, cea2 };

// select timing as indicated by control signals coming for Atari ST core
wire [91:0] timing = 
            (stmode == 2'd0)?timing0:
            (stmode == 2'd1)?timing1:
            timing2;

// demux timing parameters
wire [10:0] frame_width       = timing[91:81];
wire [10:0] screen_width      = timing[80:70];
wire [10:0] hsync_pulse_start = timing[69:59];
wire [10:0] hsync_pulse_size  = timing[58:48];

reg  [9:0] frame_len_r = 10'd624;                                                 // frame_len, taken at the row start (with cy)
wire [9:0] frame_height       = (stmode == 2'd1) ? frame_len_r : timing[47:38];   // PAL timing: variable frame height (the front porch, VSync and screen height stay, the back porch is what changes)
wire [9:0] screen_height      = timing[37:28];
wire [9:0] vsync_pulse_start  = timing[27:18];
wire [9:0] vsync_pulse_size   = timing[17: 8];

wire [7:0] cea                = timing[7:0]; 
   
assign invert = 2'b11;

reg [10:0] cx = 11'd0;      // column / row counters: see below ('cy' is the row number of the clk32 chain)
reg [9:0]  cy = 10'd623;
// ROM load progress bar (start-up): 400 x 8 px box with a white frame, 16 cells of 25 px filled green.
wire [10:0] bar_x     = (screen == 2'd0) ? 11'd24 : 11'd0;    // progress bar stays centred in the 768 / 720 px window (the box itself is laid out for 720 px)
wire [10:0] bx        = cx - bar_x;
wire        bar_box   = bx >= 11'd158 && bx < 11'd562 && cy >= 10'd282 && cy < 10'd294 && cx >= bar_x;
wire        bar_inner = bx >= 11'd160 && bx < 11'd560 && cy >= 10'd284 && cy < 10'd292 && cx >= bar_x;
wire [8:0]  bar_fill  = {4'd0, load_blk} * 9'd25;
wire        bar_on    = bar_inner && ({1'b0, bx} - 12'd160) < {3'd0, bar_fill};
wire [23:0] rgb       = { rd_data[17:12], 2'b00, rd_data[11:6], 2'b00, rd_data[5:0], 2'b00 };
wire [23:0] rgb_ovl   = !load_en ? rgb : bar_on ? 24'h40FF40 : bar_box ? 24'hFFFFFF : rgb;

always_comb begin
    hsync <= invert[0] ^ (cx >= screen_width + hsync_pulse_start && cx < screen_width + hsync_pulse_start + hsync_pulse_size);
    // vsync pulses should begin and end at the start of hsync, so special
    // handling is required for the lines on which vsync starts and ends
    if (cy == screen_height + vsync_pulse_start - 1)
        vsync <= invert[1] ^ (cx >= screen_width + hsync_pulse_start);
    else if (cy == screen_height + vsync_pulse_start + vsync_pulse_size - 1)
        vsync <= invert[1] ^ (cx < screen_width + hsync_pulse_start);
    else
        vsync <= invert[1] ^ (cy >= screen_height + vsync_pulse_start && cy < screen_height + vsync_pulse_start + vsync_pulse_size);
end

localparam real VIDEO_RATE = 27E6;

// Pixel position counters indicating the pixel to be generated in THIS clock and sent out in the NEXT clock.
// cx free-runs over the 864 columns of the 27 MHz row. 'reset' (CPC video alignment, one-shot) moves the row
// start to RESET_CX columns from the wrap, i.e. the row starts 16 us after the clk32 row that feeds the line RAM:
// the reader is then always behind the writer, and the writer of the next row is still 11 us behind the reader's
// last column (768 px). cy is not counted here: it is the row number of the clk32 chain, sampled at the row start.
localparam [10:0] RESET_CX = 11'd432;       // 864 - 432 = 432 clocks = 16 us until the next row start
always_ff @(posedge clk_pixel)
begin
    if (reset)
        cx <= RESET_CX;
    else
        cx <= cx == frame_width-1'b1 ? 11'd0 : cx + 1'b1;
    if (!reset && cx == frame_width-1'b1) begin
        cy          <= cy_in;
        frame_len_r <= frame_len;
    end
end
assign rd_addr = (cx == frame_width-1'b1) ? 10'd0 : 10'(cx + 11'd1);   // the RAM output is registered: column 0 is read in the last clock of the previous row

// See Section 5.2
logic video_data_period = 0;
always_ff @(posedge clk_pixel)
begin
    if (reset)
        video_data_period <= 0;
    else
        video_data_period <= cx < screen_width && cy < screen_height;
end

logic [2:0] mode = 3'd1;
logic [23:0] video_data = 24'd0;
logic [5:0] control_data = 6'd0;
logic [11:0] data_island_data = 12'd0;

generate
    begin: true_hdmi_output
        logic video_guard = 1;
        logic video_preamble = 0;
        always_ff @(posedge clk_pixel)
        begin
            if (reset)
            begin
                video_guard <= 1;
                video_preamble <= 0;
            end
            else
            begin
                video_guard <= cx >= frame_width - 2 && cx < frame_width && (cy == frame_height - 1 || cy < screen_height - 1 /* no VG at end of last line */);
                video_preamble <= cx >= frame_width - 10 && cx < frame_width - 2 && (cy == frame_height - 1 || cy < screen_height - 1 /* no VP at end of last line */);
            end
        end

        // See Section 5.2.3.1
        int max_num_packets_alongside;
        logic [4:0] num_packets_alongside;
        always_comb
        begin
	    max_num_packets_alongside = (frame_width - screen_width  /* VD period */ - 2 /* V guard */ - 8 /* V preamble */ - 4 /* Min V control period */ - 2 /* DI trailing guard */ - 2 /* DI leading guard */ - 8 /* DI premable */ - 4 /* Min DI control period */) / 32;
            if (max_num_packets_alongside > 18)
                num_packets_alongside = 5'd18;
            else
                num_packets_alongside = 5'(max_num_packets_alongside);
        end

        logic data_island_period_instantaneous;
        assign data_island_period_instantaneous = num_packets_alongside > 0 && cx >= screen_width + 14 && cx < screen_width + 14 + num_packets_alongside * 32;
        logic packet_enable;
        assign packet_enable = data_island_period_instantaneous && 5'(cx + screen_width + 18) == 5'd0;

        logic data_island_guard = 0;
        logic data_island_preamble = 0;
        logic data_island_period = 0;
        always_ff @(posedge clk_pixel)
        begin
            if (reset)
            begin
                data_island_guard <= 0;
                data_island_preamble <= 0;
                data_island_period <= 0;
            end
            else
            begin
	        data_island_guard <= num_packets_alongside > 0 && (
                    (cx >= screen_width + 12 && cx < screen_width + 14) /* leading guard */ || 
                    (cx >= screen_width + 14 + num_packets_alongside * 32 && cx < screen_width + 14 + num_packets_alongside * 32 + 2) /* trailing guard */
                );
                data_island_preamble <= num_packets_alongside > 0 && cx >= screen_width + 4 && cx < screen_width + 12;
                data_island_period <= data_island_period_instantaneous;
            end
        end

        // See Section 5.2.3.4
        logic [23:0] header;
        logic [55:0] sub [3:0];
        logic video_field_end;
        assign video_field_end = cx == screen_width - 1'b1 && cy == screen_height - 1'b1;
        logic [4:0] packet_pixel_counter;
        packet_picker #(
            .VIDEO_RATE(VIDEO_RATE),
            .IT_CONTENT(IT_CONTENT),
            .AUDIO_RATE(AUDIO_RATE),
            .AUDIO_BIT_WIDTH(AUDIO_BIT_WIDTH),
            .VENDOR_NAME(VENDOR_NAME),
            .PRODUCT_DESCRIPTION(PRODUCT_DESCRIPTION),
            .SOURCE_DEVICE_INFORMATION(SOURCE_DEVICE_INFORMATION)
        ) packet_picker (.clk_pixel(clk_pixel), .clk_audio(clk_audio), .reset(reset), .cea(cea), .stmode(stmode), .video_field_end(video_field_end), .packet_enable(packet_enable), .packet_pixel_counter(packet_pixel_counter), .audio_sample_word(audio_sample_word), .header(header), .sub(sub));
        logic [8:0] packet_data;
        packet_assembler packet_assembler (.clk_pixel(clk_pixel), .reset(reset), .data_island_period(data_island_period), .header(header), .sub(sub), .packet_data(packet_data), .counter(packet_pixel_counter));


        always_ff @(posedge clk_pixel)
        begin
            if (reset)
            begin
                mode <= 3'd2;
                video_data <= 24'd0;
                control_data <= 6'd0;
                data_island_data <= 12'd0;
            end
            else
            begin
                mode <= data_island_guard ? 3'd4 : data_island_period ? 3'd3 : video_guard ? 3'd2 : video_data_period ? 3'd1 : 3'd0;
                video_data <= (cx < screen_width && cy < screen_height)?rgb_ovl:24'h000000;
                control_data <= {{1'b0, data_island_preamble}, {1'b0, video_preamble || data_island_preamble}, {vsync, hsync}}; // ctrl3, ctrl2, ctrl1, ctrl0, vsync, hsync
                data_island_data[11:4] <= packet_data[8:1];
                data_island_data[3] <= cx != 0;
                data_island_data[2] <= packet_data[0];
                data_island_data[1:0] <= {vsync, hsync};
            end
        end
    end
endgenerate

// All logic below relates to the production and output of the 10-bit TMDS code.
logic [9:0] tmds_internal [NUM_CHANNELS-1:0] /* verilator public_flat */ ;
genvar i;
generate
    // TMDS code production.
    for (i = 0; i < NUM_CHANNELS; i++)
    begin: tmds_gen
        tmds_channel #(.CN(i)) tmds_channel (.clk_pixel(clk_pixel), .video_data(video_data[i*8+7:i*8]), .data_island_data(data_island_data[i*4+3:i*4]), .control_data(control_data[i*2+1:i*2]), .mode(mode), .tmds(tmds_internal[i]));
    end
endgenerate

serializer #(.NUM_CHANNELS(NUM_CHANNELS)) serializer(.clk_pixel(clk_pixel), .clk_pixel_x5(clk_pixel_x5), .reset(serializer_reset), .tmds_internal(tmds_internal), .tmds(tmds), .tmds_clock(tmds_clock));
   
endmodule
