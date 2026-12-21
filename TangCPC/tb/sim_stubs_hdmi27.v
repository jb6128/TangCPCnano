module ELVDS_OBUF (input I, output O, output OB); assign O = I; assign OB = ~I; endmodule
// simulation stub for the Gowin OSER10 primitive (outputs nothing useful, timing test only)
module OSER10 #(parameter GSREN="false", parameter LSREN="true") (output Q, input D0,D1,D2,D3,D4,D5,D6,D7,D8,D9, input PCLK, FCLK, RESET);
assign Q = D0;
endmodule
