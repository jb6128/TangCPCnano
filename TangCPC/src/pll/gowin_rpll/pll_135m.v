//Copyright (C)2014-2023 Gowin Semiconductor Corporation.
//All rights reserved.
//File Title: IP file
//GOWIN Version: V1.9.9 Beta-2
//Part Number: GW2AR-LV18QN88C8/I7
//Device: GW2AR-18
//Device Version: C
//Created Time: Sat Aug 19 10:17:50 2023

// 96 MHz (from flash_pll) * 45 / 32 = 135.000 MHz (exact; VCO 540 MHz, PFD 3 MHz): HDMI TMDS bit clock (DDR, 5 x 27 MHz).
// The 27 MHz HDMI pixel clock is 135 MHz / 5 (Gowin_CLKDIV). Same setting as the HdmiTest pixel PLL (timing A), which ran on
// all tested sinks. (Until 228356d (v1.4) this PLL made 160 MHz = 5 x 32 MHz.)
module pll_135m (clkout, lock, clkin, reset);

output clkout;
output lock;
input clkin;
input reset;      // hold high until the input PLL (flash_pll) has locked

wire clkoutp_o;
wire clkoutd_o;
wire clkoutd3_o;
wire gw_gnd;

assign gw_gnd = 1'b0;

rPLL #(
    .FCLKIN("96"),
    .DYN_IDIV_SEL("false"),
    .IDIV_SEL(31),
    .DYN_FBDIV_SEL("false"),
    .FBDIV_SEL(44),
    .DYN_ODIV_SEL("false"),
    .ODIV_SEL(4),
    .PSDA_SEL("0000"),
    .DYN_DA_EN("true"),
    .DUTYDA_SEL("1000"),
    .CLKOUT_FT_DIR(1'b1),
    .CLKOUTP_FT_DIR(1'b1),
    .CLKOUT_DLY_STEP(0),
    .CLKOUTP_DLY_STEP(0),
    .CLKFB_SEL("internal"),
    .CLKOUT_BYPASS("false"),
    .CLKOUTP_BYPASS("false"),
    .CLKOUTD_BYPASS("false"),
    .DYN_SDIV_SEL(2),
    .CLKOUTD_SRC("CLKOUT"),
    .CLKOUTD3_SRC("CLKOUT"),
    .DEVICE("GW2AR-18C")
) rpll_inst (
    .CLKOUT(clkout),
    .LOCK(lock),
    .CLKOUTP(clkoutp_o),
    .CLKOUTD(clkoutd_o),
    .CLKOUTD3(clkoutd3_o),
    .RESET(reset),
    .RESET_P(gw_gnd),
    .CLKIN(clkin),
    .CLKFB(gw_gnd),
    .FBDSEL({gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .IDSEL({gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .ODSEL({gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .PSDA({gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .DUTYDA({gw_gnd,gw_gnd,gw_gnd,gw_gnd}),
    .FDLY({gw_gnd,gw_gnd,gw_gnd,gw_gnd})
);


endmodule //pll_135m
