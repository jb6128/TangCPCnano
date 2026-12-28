//  TangCPC.sdc — Contraintes de timing
//  Tang Nano 20K — GW2AR-18C
//  Note: GOWIN SDC ne supporte pas la continuation de ligne par backslash

// Horloge d'entrée 27 MHz
create_clock -name clk_in -period 37.037 [get_ports {clk}]

// Faux chemins entre domaines d'horloge asynchrones
// (les horloges générées sont définies automatiquement par les PLLs)
set_false_path -from [get_clocks {clk_in}] -to [get_clocks {clk_in}]

// ---------------------------------------------------------------------------
// Intended clock crossings (timing analysis aafbe36 (v1.5)). Each one is safe by design;
// without these lines they hide real violations in the report.
// ---------------------------------------------------------------------------

// CPC video chain (clk32) -> HDMI (clk27): first synchronizer stages (the line RAM has no timing path).
// Only these registers are cut, so a new signal crossing without a synchronizer still shows up.
// Do not define clk32 / clk27 here: Gowin then gives them no PLL delay and reports false violations.
set_false_path -to [get_regs {video2hdmi_inst/lb_s1*}]
set_false_path -to [get_regs {video2hdmi_inst/cy_s1*}]
set_false_path -to [get_regs {video2hdmi_inst/fl_s1*}]
set_false_path -to [get_regs {video2hdmi_inst/op_s1*}]
set_false_path -to [get_regs {video2hdmi_inst/vr_s_0*}]

// 48 kHz audio clock (a register, not a global clock): sample handover in both directions
set_false_path -to [get_regs {*packet_picker/audio_sample_word_transfer?0?*}]
set_false_path -to [get_regs {*packet_picker/audio_sample_word_transfer?1?*}]
set_false_path -from [get_regs {*packet_picker/audio_sample_word_transfer?0?*}]
set_false_path -from [get_regs {*packet_picker/audio_sample_word_transfer?1?*}]
set_false_path -from [get_regs {*packet_picker/audio_sample_word_transfer_control_s*}]
set_false_path -from [get_regs {*internal_clk_audio_counter_wrap*}]
set_false_path -from [get_regs {video2hdmi_inst/clk_audio_s*}]
set_false_path -to [get_regs {video2hdmi_inst/ca_s_0*}]

// TMDS serializer reset: released once after the PLL lock. This only takes it out of the report, the release
// time relative to clk135 stays unconstrained.
set_false_path -from [get_regs {video2hdmi_inst/ser_rst*}]

// MCU SPI (clock from the Companion): byte handover by a ready toggle, pin switch once after power-on
set_false_path -from [get_regs {spi_ext*}]
set_false_path -from [get_regs {mcu_spi_inst/spi_data_in_?_s*}]
set_false_path -from [get_regs {mcu_spi_inst/spi_data_in_ready_s*}]
set_false_path -to [get_regs {mcu_spi_inst/spi_io_dout*}]

// RGB phase: the registers on the inverted clk32 (built in a LUT, seen as a clock of its own)
set_false_path -to [get_regs {rgb_n1*}]
set_false_path -to [get_regs {rgb_n2*}]
set_false_path -from [get_regs {rgb_n1*}]

// longer lists in the timing report (affects the report only)
report_timing -setup -max_paths 500 -max_common_paths 1
report_timing -hold -max_paths 100 -max_common_paths 1

# SDRAM read data register, clocked on the falling edge of clk32. Gowin treats that
# inverted clock as an unrelated clock and reports false hold violations (the real
# path has half a clk32 cycle, 15.6 ns, to the registers that take the value).
set_false_path -from [get_regs {sdram_inst/dq_rd*}]
