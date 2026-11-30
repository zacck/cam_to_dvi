//----------------------------------------------------------------------------
//  Output     Output      Phase    Duty Cycle   Pk-to-Pk     Phase
//   Clock     Freq (MHz)  (degrees)    (%)     Jitter (ps)  Error (ps)
//----------------------------------------------------------------------------
// _clk_100__100.00000______0.000______50.0______130.958_____98.575
// _clk_mig__200.00000______0.000______50.0______114.829_____98.575
// clk_camera__200.00000______0.000______50.0______114.829_____98.575
// __clk_xc__25.00000______0.000______50.0______175.402_____98.575
//
//----------------------------------------------------------------------------
// Input Clock   Freq (MHz)    Input Jitter (UI)
//----------------------------------------------------------------------------
// __primary_________100.000____________0.010

`timescale 1ps/1ps
module fast_clk_wiz
(	
	output clk_100,
	output clk_mig, 
	output clk_camera, 
	output clk_xc, 

	// CSR 
	input reset,
	output locked, 
	input clk_in1
);
	//Input buffering 
	wire clk_in1_cw_fast; 
	wire clk_in2_cw_fast; 

	IBUF clkin1_ibufg
		(
			.O(clk_in1_cw_fast), 
			.I(clk_in1)
		);

	// Clock Primitive
	wire clk_100_cw_fast; 
	wire clk_mig_cw_fast; 
	wire clk_camera_cw_fast; 
	wire clk_xc_cw_fast; 
	wire clk_out5_cw_fast; 
	wire clk_out6_cw_fast; 
	wire clk_out7_cw_fast; 


	wire [15:0] do_unused;
	wire drydy_unused;
	wire psdone_unused; 
	wire locked_int; 
	wire clkfbout_cw_fast; 
	wire clkfbout_buf_cw_fast;
	wire clkfboutb_unused; 
	wire clkout4_unused;
	wire clkout5_unused;
	wire clkout6_unused;
	wire clkfbstopped_unused; 
	wire clkinstopped_unused; 
	wire reset_high; 


	PLLE2_ADV 
	#(
		.BANDWIDTH		("OPTIMIZED"), 
		.COMPENSATION 		("ZHOLD"), 
		.STARTUP_WAIT		("FALSE"), 
		.DIVCLK_DIVIDE		(1), 
		.CLKFBOUT_MULT 		(10), 
		.CLKFBOUT_PHASE 	(0.000), 
		.CLKOUT0_DIVIDE 	(10), 
		.CLKOUT0_PHASE 		(0.000), 
		.CLKOUT0_DUTY_CYCLE 	(0.500),
		.CLKOUT1_DIVIDE		(5), 
		.CLKOUT1_PHASE 		(0.000), 
		.CLKOUT1_DUTY_CYCLE	(0.500), 
		.CLKOUT2_DIVIDE 	(5), 
		.CLKOUT2_PHASE 		(0.000), 
		.CLKOUT2_DUTY_CYCLE	(0.500), 
		.CLKOUT3_DIVIDE 	(40), 
		.CLKOUT3_PHASE		(0.000), 
		.CLKOUT3_DUTY_CYCLE	(0.500), 
		.CLKIN1_PERIOD		(10.000)
	) plle2_adv_inst (
		.CLKFBOUT		(clkfbout_cw_fast), 
		.CLKOUT0 		(clk_100_cw_fast), 
		.CLKOUT1		(clk_mig_cw_fast), 
		.CLKOUT2		(clk_camera_cw_fast), 
		.CLKOUT3		(clk_xc_cw_fast), 
		.CLKOUT4 		(clkout4_unused), 
		.CLKOUT5 		(clkout5_unused), 

		// Input
		.CLKFBIN		(clkfbout_buf_cw_fast),
		.CLKIN1			(clk_in1_cw_fast), 
		.CLKIN2			(1'b0), 

		//Select primary input 
		.CLKINSEL		(1'b1),

		//dynamic config ports
		.DADDR			(7'h0),
		.DCLK 			(1'b0),
		.DEN 			(1'b0), 
		.DI			(16'h0), 
		.DO 			(do_unused),
		.DRDY			(drydy_unused), 
		.DWE 			(1'b0), 

		//status 
		.LOCKED			(locked_int), 
		.PWRDWN 		(1'b0), 
		.RST			(reset_high)
	);

	assign reset_high = reset; 

	assign locked = locked_int; 

	//Output buffering 
	BUFG clkf_buf
	(
		.O(clkfbout_buf_cw_fast), 
		.I(clkfbout_cw_fast)
	);

	BUFG clkout1_buf
	(
		.O(clk_100), 
		.I(clk_100_cw_fast)
	);

	BUFG clkout2_buf
	(
		.O(clk_mig), 
		.I(clk_mig_cw_fast)
	);

	BUFG clkout3_buf
	(
		.O(clk_camera), 
		.I(clk_camera_cw_fast)
	);

	BUFG clkout4_buf
	(
		.O(clk_xc), 
		.I(clk_xc_cw_fast)
	);
endmodule
