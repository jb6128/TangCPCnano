#!/bin/sh
# Verilator check of video2hdmi (clk32 raster -> line RAM -> 27 MHz HDMI generator). Run from TangCPC/.
# audio_clock_regeneration_packet.sv uses real arithmetic Verilator rejects in localparams: a patched copy is used.
set -e
W=${1:-/tmp/hdmi27_sim}; mkdir -p $W; V=src/video
sed "s/20'(int'(VIDEO_RATE \* int'(N) \/ 128 \/ AUDIO_RATE))/20'd27000/; s/\$clog2(20'(int'(real'(CYCLE_TIME_STAMP_COUNTER_IDEAL) \* 1.1)))/15/" $V/audio_clock_regeneration_packet.sv > $W/acr.sv
verilator --binary -j 1 --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_hdmi27 -DVERILATOR --Mdir $W/obj \
  tb/tb_hdmi27.sv $V/video2hdmi.v $V/hdmi.sv $V/vcnt.sv $V/linebuf.sv $V/serializer.sv $V/tmds_channel.sv $V/packet_assembler.sv \
  $V/packet_picker.sv $V/audio_info_frame.sv $V/audio_sample_packet.sv $W/acr.sv $V/auxiliary_video_information_info_frame.sv \
  $V/source_product_description_info_frame.sv tb/sim_stubs_hdmi27.v -o sim
$W/obj/sim
