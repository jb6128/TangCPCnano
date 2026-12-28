`timescale 1ns/1ps
// 27 MHz HDMI generator + line RAM crossing from the clk32 raster (video2hdmi). Prints PASS.
// Run (Verilator 5): see tb/run_hdmi27.sh. audio_clock_regeneration_packet.sv needs constants for the simulation (IDEAL 27000, WIDTH 15).
module tb_hdmi27;
reg clk32 = 0, clk27 = 0, clk135 = 0;
always #15.625 clk32 = ~clk32;
always #18.5185185 clk27 = ~clk27;
always #3.7037037 clk135 = ~clk135;
reg vreset = 0, cy_arm = 0; reg [9:0] cy_val = 0, v_start = 568, flen = 624; reg [1:0] screen = 2'd2;
wire [9:0] cx, cy; wire [2:0] td; wire tc, tcn, tcp; wire [2:0] tdn, tdp;
wire [5:0] r = cx[5:0], g = {2'b0, cx[9:6]}, b = cy[5:0];
reg [15:0] aud [1:0]; initial begin aud[0]=0; aud[1]=16'h8000; end
// audio input changes in every clk32 cycle, like logic that never settles; left and right stay distinguishable
always @(posedge clk32) begin aud[0] <= (aud[0] + 16'd1) & 16'h7FFF; aud[1] <= ((aud[1] + 16'd1) & 16'h7FFF) | 16'h8000; end
reg lock = 0;
video2hdmi dut (.clk_pixel_x5(clk135), .clk_pixel(clk27), .clk_sys(clk32), .pll_lock(lock), .vreset(vreset), .v_start(v_start), .cy_arm(cy_arm), .cy_val(cy_val),
  .frame_len(flen), .cx_o(cx), .cy_o(cy), .load_en(1'b0), .load_blk(5'd0), .vmode(2'd1), .screen(screen), .fullscreen(1'b0),
  .r(r), .g(g), .b(b), .audio(aud), .tmds_clk_n(tcn), .tmds_clk_p(tcp), .tmds_d_n(tdn), .tmds_d_p(tdp));

wire [10:0] hx = dut.hdmi.cx; wire [9:0] hy = dut.hdmi.cy;
integer errors = 0, checks = 0, rowsbad = 0;
reg aligned = 0;
wire [10:0] sw = (screen == 2'd0) ? 11'd768 : 11'd720;
// check: at cx (clk27) < screen width and cy < 576 the RAM word is the pixel of column cx of virtual row cy
always @(posedge clk27) if (aligned && hx < sw && hy < 10'd576) begin
    checks = checks + 1;
    if (dut.rd_data !== {hx[5:0], 2'b00, hx[9:6], hy[5:0]}) begin
        errors = errors + 1;
        if (errors < 8) $display("MISMATCH t=%0t cx=%0d cy=%0d got %h exp %h", $time, hx, hy, dut.rd_data, {hx[5:0], 2'b00, hx[9:6], hy[5:0]});
    end
end
// sync checks, counted per frame (hsync = tmds control: use the generator's internal signals)
integer hs_edges = 0, vs_edges = 0; reg hs_q = 1, vs_q = 1; integer f27 = 0, lastvs = 0, per = 0, vpers = 0, pcnt = 0;
reg [31:0] clk27cnt = 0;
always @(posedge clk27) begin
    clk27cnt <= clk27cnt + 1;
    hs_q <= dut.hdmi.hsync; vs_q <= dut.hdmi.vsync;
    if (aligned && hs_q && !dut.hdmi.hsync) hs_edges = hs_edges + 1;
    if (aligned && vs_q && !dut.hdmi.vsync) begin
        vs_edges = vs_edges + 1;
        if (lastvs != 0) begin per = clk27cnt - lastvs; if (pcnt < 6) $display("vsync period %0d clk27 (frame rows %0d -> exp %0d)", per, flen, flen*864); pcnt = pcnt + 1; end
        lastvs = clk27cnt;
    end
end
// audio handover: at a rising edge of clk_audio hdmi gets the held pair (same left / right order as the input ports),
// and that pair has been stable for > 5 us although the audio input changes every clk32 cycle
integer achecks = 0, aerrors = 0; time achange = 0, amin = 1000000000;
reg [31:0] aprev = 0;
always @(posedge clk32) if ({dut.audio_l_hold, dut.audio_r_hold} != aprev) begin aprev <= {dut.audio_l_hold, dut.audio_r_hold}; achange = $time; end
always @(posedge dut.clk_audio) if ($time > 100000) begin
    achecks = achecks + 1;
    if ($time - achange < amin) amin = $time - achange;
    if ($time - achange < 5000 || dut.hdmi.audio_sample_word[1] !== dut.audio_l_hold || dut.hdmi.audio_sample_word[0] !== dut.audio_r_hold
        || dut.audio_l_hold[15] === dut.audio_r_hold[15]) aerrors = aerrors + 1;
end
// serializer reset: held without PLL lock and for 2^16 clocks after it, one release, not touched by vreset
integer srel = 0, sass = 0, scnt = 0, serrors = 0;
always @(negedge dut.ser_rst) begin srel = srel + 1; if (clk27cnt - scnt < 65536) serrors = serrors + 1; end
always @(posedge dut.ser_rst) if ($time > 0) sass = sass + 1;
// row-length check of the clk27 raster: hx wraps every 864
integer span, maxspan = 0;
initial begin
    repeat (20) @(posedge clk32);
    if (dut.ser_rst !== 1'b1) serrors = serrors + 1;
    lock = 1; scnt = clk27cnt;
    @(posedge clk32); vreset = 1; @(posedge clk32); vreset = 0;
    repeat (200) @(posedge clk27);
    aligned = 1;
    // 3 frames at 624 rows
    repeat (3 * 624 * 864) @(posedge clk27);
    $display("624 rows: checks %0d errors %0d", checks, errors);
    // V pos load (jump of the row counter), as the V controller does
    @(posedge clk32); cy_val = 10'd100; cy_arm = 1; @(posedge clk32); cy_arm = 0;
    repeat (700 * 864) @(posedge clk27);
    $display("after cy_arm jump: checks %0d errors %0d", checks, errors);
    // shorter frame (V lock Follow)
    flen = 600;
    repeat (3 * 600 * 864) @(posedge clk27);
    $display("600 rows: checks %0d errors %0d  vsync edges %0d", checks, errors, vs_edges);
    // narrow 768 option
    screen = 2'd0; repeat (3000) @(posedge clk27);
    repeat (2 * 600 * 864) @(posedge clk27);
    $display("768 px: checks %0d errors %0d", checks, errors);
    // a second vreset (re-alignment) in the middle of the run
    aligned = 0; flen = 624; screen = 2'd2;
    @(posedge clk32); v_start = 10'd10; vreset = 1; @(posedge clk32); vreset = 0;
    repeat (3000) @(posedge clk27); aligned = 1;
    repeat (2 * 624 * 864) @(posedge clk27);
    $display("second vreset: checks %0d errors %0d", checks, errors);
    $display("audio: checks %0d errors %0d, min age of the sample %0d ns", achecks, aerrors, amin);
    if (srel != 1 || sass != 0 || dut.ser_rst !== 1'b0) serrors = serrors + 1;
    lock = 0; repeat (10) @(posedge clk27);        // lock lost: reset again at once
    if (dut.ser_rst !== 1'b1) serrors = serrors + 1;
    lock = 1; scnt = clk27cnt; repeat (70000) @(posedge clk27);
    if (dut.ser_rst !== 1'b0 || srel != 2) serrors = serrors + 1;
    $display("serializer reset: releases %0d errors %0d", srel, serrors);
    if (errors == 0 && checks > 1000000 && aerrors == 0 && achecks > 1000 && serrors == 0) $display("PASS"); else $display("FAIL");
    $finish;
end
endmodule
