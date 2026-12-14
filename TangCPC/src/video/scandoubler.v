//
// scandoubler.v
// 
// Copyright (c) 2015 Till Harbaum <till@harbaum.org> 
// 
// This source file is free software: you can redistribute it and/or modify 
// it under the terms of the GNU General Public License as published 
// by the Free Software Foundation, either version 3 of the License, or 
// (at your option) any later version. 
// 
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>. 

// TODO: Delay vsync one line

module scandoubler
(
	// system interface
	input            clk_sys,
	input            bypass,
	input            ce_divider,
	output           pixel_ena,

	// shifter video interface
	input            hs_in,
	input            vs_in,
	input      [3:0] r_in,
	input      [3:0] g_in,
	input      [3:0] b_in,

	// horizontal pixel offset (shifts read position in line buffer)
	input [HCNT_WIDTH-1:0] h_offset,

	// H lock: the HDMI row grid is free running (aligned once, grid_rst). The phase of the
	// CPC HSync against that grid is measured on every line and subtracted again, so that
	// the picture keeps its place relative to HSync like on a monitor that locks to it.
	input            grid_rst,
	input            hcomp_en,

	// OSD 'Width' = 768in720: shrink 768 source pixels to 720 output pixels (16 -> 15, linear interpolation)
	input            scale,
	// green monitor: b_in[3:2] carries the two low bits of the 6 bit green (the line buffer is 4 bit per channel)
	input            mono,

	// output interface
	output reg       hs_out,
	output reg       vs_out,
	// 1 while the HDMI row repeats the CPC line of the previous HDMI row (second row of a doubled line);
	// used by top.sv for the 'Scanlines' option. Changes only in the blank end of the HDMI row (RD_SWAP).
	output reg       row_dim = 1'b0,
	output reg [5:0] r_out,
	output reg [5:0] g_out,
	output reg [5:0] b_out
);

parameter HCNT_WIDTH = 9;

// pixel clock divider
reg [1:0] i_div;
reg ce_x1, ce_x2;

always @(posedge clk_sys) begin
	reg last_hs_in;
	last_hs_in <= hs_in;
	if(last_hs_in & !hs_in) begin
		i_div <= 2'b00;
	end else begin
		i_div <= i_div + 2'd1;
	end
end

always @(*) begin
	if (!ce_divider) begin
		ce_x1 = (i_div == 2'b01);
		ce_x2 = i_div[0];
	end else begin
		ce_x1 = i_div[0];
		ce_x2 = 1'b1;
	end
end

assign pixel_ena = bypass ? ce_x1 : ce_x2;

// --------------------- create output signals -----------------
// latch everything once more to make it glitch free
// 12 bit buffer word -> 6 bit per channel (r, g, b). Composed before the interpolation, so that the green
// monitor's split 6 bit value is mixed as one number.
function automatic [17:0] to_rgb6(input [11:0] p, input m);
	to_rgb6 = { p[11:8], 2'b00,  p[7:4], (m ? p[3:2] : 2'b00),  (m ? 6'd0 : {p[3:0], 2'b00}) };
endfunction

// linear interpolation between two neighbouring source pixels, w = 0..15 sixteenths of the right one
function automatic [5:0] mix(input [5:0] a, input [5:0] c, input [3:0] w);
	reg [10:0] sum;
	begin
		sum = a * (5'd16 - {1'b0, w}) + c * {1'b0, w} + 11'd8;
		mix = sum[9:4];
	end
endfunction

wire [17:0] px_l = to_rgb6(sd_out, mono);             // the pixel of the 1:1 modes
wire [17:0] px_r = to_rgb6(sd_buffer_next, mono);     // its right neighbour (scale only)
wire [17:0] px   = !scale ? px_l : { mix(px_l[17:12], px_r[17:12], sc_w),
                                     mix(px_l[11:6],  px_r[11:6],  sc_w),
                                     mix(px_l[5:0],   px_r[5:0],   sc_w) };

always @(posedge clk_sys) begin
	if(bypass) begin
		{r_out, g_out, b_out} <= px;
		hs_out <= hs_sd;
		vs_out <= vs_sd;
	end else if(ce_x2) begin
		hs_out <= hs_sd;
		vs_out <= vs_sd;

		{r_out, g_out, b_out} <= px;
	end
end

// scan doubler output register
wire [11:0] sd_out = bypass ? sd_bypass_out : sd_buffer_out;

// ==================================================================
// ======================== the line buffers ========================
// ==================================================================

// 2 lines of 2**HCNT_WIDTH pixels 3*4 bit RGB
(* ramstyle = "no_rw_check" *) reg [11:0] sd_buffer[2*2**HCNT_WIDTH];
// second copy with the same content: gives the interpolation the right neighbour in the same clock
(* ramstyle = "no_rw_check" *) reg [11:0] sd_buffer2[2*2**HCNT_WIDTH];

// use alternating sd_buffers when storing/reading data   
reg        line_toggle;

// total hsync time (in 16MHz cycles), hs_total reaches 1024
reg  [HCNT_WIDTH-1:0] hs_max;
reg  [HCNT_WIDTH-1:0] hs_rise;
reg  [HCNT_WIDTH-1:0] hcnt;

always @(posedge clk_sys) begin
	reg hsD, vsD;

	if(ce_x1) begin
		hsD <= hs_in;

		// falling edge of hsync indicates start of line
		if(hsD && !hs_in) begin
			hs_max <= hcnt;
			hcnt <= 0;
		end else begin
			hcnt <= hcnt + 1'd1;
		end

		// save position of rising edge
		if(!hsD && hs_in) hs_rise <= hcnt;

		vsD <= vs_in;
		if(vsD != vs_in) line_toggle <= 0;

		// begin of incoming hsync
		if(hsD && !hs_in) line_toggle <= !line_toggle;

		sd_buffer[{line_toggle, hcnt}]  <= {r_in, g_in, b_in};
		sd_buffer2[{line_toggle, hcnt}] <= {r_in, g_in, b_in};
	end
end

// ==================================================================
// ==================== output timing generation ====================
// ==================================================================

reg [4*3-1:0] sd_buffer_out, sd_bypass_out;
reg [HCNT_WIDTH-1:0] sd_hcnt;
reg        hs_sd, vs_sd;

// free running 1024 clk_sys cycles (= one HDMI row); gcnt is 5 at the cycle the HDMI row
// counter restarts, which is 5 cycles after the HSync edge that triggered grid_rst
reg  [9:0] gcnt;
reg        hs_in_d;
reg  [9:0] gphase;                                    // gcnt at the last input HSync edge
reg        grid_ok = 1'b0;                            // set by the first grid_rst (before it gcnt means nothing)
wire [9:0] gcomp = (hcomp_en && grid_ok && hs_max == 10'd1023) ? gphase : 10'd0;
always @(posedge clk_sys) begin
	gcnt <= grid_rst ? 10'd5 : gcnt + 1'd1;
	if(grid_rst) grid_ok <= 1'b1;
	if(ce_x2 && hs_in_d && !hs_in) gphase <= gcnt;
end
always @(posedge clk_sys) hs_in_d <= hs_in;

// Read buffer select. It used to be ~line_toggle, i.e. it switched at the CPC HSync edge, which lies at an
// arbitrary column phi of the (free running) HDMI row. In the row that contains the HSync edge the part left
// of phi then came from the previous CPC line and the part right of it from the next one: a horizontal step
// at column phi (invisible while phi ~ 5, visible when a program moves HSync, e.g. Batman: phi ~ 220).
// Now the selection follows ~line_toggle only once per HDMI row, at a fixed grid phase in the blank end of
// the row (gcnt = RD_SWAP, i.e. HDMI column ~ 895 > 800 active columns), so every HDMI row shows one CPC line.
// (The picture moves down by at most one HDMI row compared with the old behaviour.)
localparam [9:0] RD_SWAP = 10'd900;
reg rd_sel = 1'b0;
// A CPC line normally fills two HDMI rows: rd_sel changes before the first one (row_dim = 0) and stays for the
// repetition (row_dim = 1). For a CPC line shown 1 or 3 times (R0 changed by a demo, VSync) the rule still holds.
always @(posedge clk_sys) if (gcnt == RD_SWAP) begin
	rd_sel  <= ~line_toggle;
	row_dim <= (rd_sel == ~line_toggle);
end

// 768 -> 720: output column x reads source position x * 16/15 = x + floor(x/15) + (x mod 15)/15, counted from
// the left edge of the 768 px window (top.sv passes the h_offset of the 768 px mode). sc_k = floor(x/15),
// sc_p = x mod 15 belong to the column whose pixel is being read now. The pixel reaches the HDMI encoder two
// clocks later and hdmi.sv shows the value sampled at cx = x + 1, so column x is read at cx = x - 1;
// with cx = gcnt - 5 column 0 is read when gcnt = 4.
reg [6:0] sc_k = 7'd0;
reg [3:0] sc_p = 4'd0;
reg [3:0] sc_w = 4'd0;                                // weight of the right pixel, round(sc_p * 16/15)
always @(posedge clk_sys) begin
	if(gcnt == 10'd3) begin
		sc_k <= 7'd0;
		sc_p <= 4'd0;
	end else if(sc_p == 4'd14) begin
		sc_k <= sc_k + 1'd1;
		sc_p <= 4'd0;
	end else begin
		sc_p <= sc_p + 1'd1;
	end
	sc_w <= (sc_p >= 4'd8) ? sc_p + 4'd1 : sc_p;       // same delay as the line buffer read
end

wire [HCNT_WIDTH-1:0] rd_x  = sd_hcnt + h_offset + gcomp + (scale ? sc_k : 7'd0);
wire [HCNT_WIDTH-1:0] rd_x1 = rd_x + 1'd1;
reg [11:0] sd_buffer_next;

// timing generation runs 32 MHz (twice the input signal analysis speed)
always @(posedge clk_sys) begin
	reg hsD;

	if(ce_x2) begin
		hsD <= hs_in;

		// output counter synchronous to input and at twice the rate
		sd_hcnt <= sd_hcnt + 1'd1;
		if(hsD && !hs_in)     sd_hcnt <= hs_max;
		if(sd_hcnt == hs_max) sd_hcnt <= 0;

		// replicate horizontal sync at twice the speed
		if(sd_hcnt == hs_max)  hs_sd <= 0;
		if(sd_hcnt == hs_rise) hs_sd <= 1;

		// read data from line sd_buffer (h_offset shifts image horizontally)
		sd_buffer_out  <= sd_buffer[{rd_sel, rd_x}];
		sd_buffer_next <= sd_buffer2[{rd_sel, rd_x1}];
		vs_sd <= vs_in;
	end
	if(bypass) begin
		sd_bypass_out <= {r_in, g_in, b_in };
		hs_sd <= hs_in;
		vs_sd <= vs_in;
	end
end

endmodule
