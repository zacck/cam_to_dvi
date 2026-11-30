`timescale 1ns / 1ps
`default_nettype none

module top_level(
	input wire clk_100mhz, 
	input wire [15:0] sw, 
	input wire [3:0] btn, 
	output logic [5:0] led,
	// HDMI PORT
	output logic [2:0] hdmi_tx_p, 
	output logic [2:0] hdmi_tx_n, 
	output logic hdmi_clk_n, hdmi_clk_p,

	// CAM BUS
	input wire [7:0] camera_d,
	output logic cam_xclk,
	input wire cam_h_sync,
	input wire cam_v_sync, 
	input wire cam_pclk,
	inout wire i2c_scl, 
	inout wire i2c_sda,
	
	//Indicators
	output logic [2:0] rgb0,
	output logic [6:0] ss0_c,
	output logic [3:0] ssc0_an,
	output logic [3:0] ssc1_an
);

	// camera commands initiator FILE 
	localparam CAMERA_SETTINGS_FILE  = "rom.mem";
	
	// system reset
	logic sys_rst; 
	assign sys_rst = btn[0];

	//Clocking 
	logic clk_pixel, clk_5x;
	logic locked; 

	// generate hdmi clock
	hdmi_clk_wiz_720p hdmicw (
		.clk_pixel(clk_pixel), 
		.clk_tmds(clk_5x),
		.reset(0), 
		.locked(locked), 
		.clk_ref(clk_100mhz)
	);

	// video signals 
	logic [10:0] h_count; 
	logic [9:0] v_count; 
	logic v_sync; 
	logic h_sync; 
	logic active_draw; 
	logic new_frame; 
	logic [5:0] frame_count; 


	// video signal generator
	video_sig_gen vsg(
		.pixel_clk(clk_pixel),
		.rst(sys_rst), 
		.h_count(h_count), 
		.v_count(v_count), 
		.h_sync(h_sync), 
		.v_sync(v_sync), 
		.active_draw(active_draw),
		.frame_count(frame_count)
	); 

	logic [7:0] img_red, img_blue, img_green;

	// Debounce btn 1
	logic sig_btn_1;
	debounce btn1_db(
		.clk(clk_pixel), 
		.rst(sys_rst),
		.in(btn[1]),
		/* verilator lint_off PINCONNECTEMPTY */
		.out(),
		/* verilator lint_on PINCONNECTEMPTY */
		.on_up(sig_btn_1)
	assign channel_sel = sw[3:1]; 
	// * 3'b000: green
	// * 3'b001: red
	// * 3'b010: blue
	// * 3'b011: not valid
	// * 3'b100: y (luminance)
	// * 3'b101: Cr (Chroma Red)
	// * 3'b110: Cb (Chroma Blue)
	// * 3'b111: not valid
	//Channel Select: Takes in the full RGB and YCrCb inew_frameormation and
	// chooses one of them to output as an 8 bit value
	channel_select mcs(
		.select(channel_sel),
		.r(fb_red), 
		.g(fb_green),
		.b(fb_blue), 
		.y(y),
		.cr(cr), 
		.cb(cb), 
		.selected_channel(selected_channel)
	);

	// threshold values 
	assign lower_threshold = {sw[11:8], 4'b0};
	assign upper_threshold = {sw[15:12],4'b0};


	// update center of mass  

	// Indicate masks and channels using seven segment
	logic [6:0] ss_c; 

	cam_to_dvi_ssc mctds(
		.clk(clk_pixel), 
		.rst(sys_rst_pixel), 
		.lower_threshold(lower_threshold),
		.upper_threshold(upper_threshold), 
		.channel_select(channel_sel),
		.cathode(ss_c), 
		.anode({ssc0_an, ssc1_an})
	);
	assign ss0_c = ss_c;

	always_ff @(posedge clk_pixel) begin
		if(sys_rst) begin
			x_com <= 0; 
			y_com <= 0; 
		end if(sig_btn_1) begin
			popl <= v_count[3] && h_count[1];

			if(active_draw && h_count < 1024 && v_count < 464) begin 
				x_com <= h_count; 
				y_com <= v_count;
			end
		end 
	end


	// popcat
	logic [10:0] sprite_x; 
	logic [9:0] sprite_y; 

	// check bounds 
	assign sprite_x = x_com > 128 ? x_com-128 : 0;
	assign sprite_y = y_com > 128 ? y_com-128 : 0;

	image_sprite #(
		.WIDTH(256), 
		.HEIGHT(256)
	)
	com_sprite_m (
		.pixel_clk(clk_pixel),
		.rst(sys_rst),
		.h_count(h_count), 
		.v_count(v_count),	
		.x(sprite_x), 
		.y(sprite_y), 
		.pop(popl),
		.pixel_red(img_red), 
		.pixel_green(img_green), 
		.pixel_blue(img_blue)
	);


	logic [7:0] red, green, blue; 
	
	assign red = img_red; 
	assign green = img_green; 
	assign blue = img_blue;

	logic [9:0] tmds_10b [0:2]; 
	logic tmds_signal [2:0]; 

	// assign tmds_encoders 
    	tmds_encoder tmds_red(
        	.clk(clk_pixel),
        	.rst(sys_rst),
        	.video_data(red),
        	.control(2'b0),
        	.video_enable(active_draw),
        	.tmds(tmds_10b[2]));

    	tmds_serializer red_ser(
        	.clk_pixel(clk_pixel),
        	.clk_5x(clk_5x),
        	.rst(sys_rst),
       		.tmds_in(tmds_10b[2]),
        	.tmds_out(tmds_signal[2]));

    	tmds_encoder tmds_green(
 		.clk(clk_pixel),
        	.rst(sys_rst),
        	.video_data(green),
        	.control(2'b0),
        	.video_enable(active_draw),
        	.tmds(tmds_10b[1]));

    	tmds_serializer green_ser(
		.clk_pixel(clk_pixel),
		.clk_5x(clk_5x),
		.rst(sys_rst),
		.tmds_in(tmds_10b[1]),
		.tmds_out(tmds_signal[1]));

    
	tmds_encoder tmds_blue(
		.clk(clk_pixel),
		.rst(sys_rst),
		.video_data(blue),
		.control({v_sync, h_sync}),
		.video_enable(active_draw),
		.tmds(tmds_10b[0]));

    	tmds_serializer blue_ser(
		.clk_pixel(clk_pixel),
		.clk_5x(clk_5x),
		.rst(sys_rst),
		.tmds_in(tmds_10b[0]),
		.tmds_out(tmds_signal[0]));

    	//output buffers generating differential signal:
    	OBUFDS OBUFDS_blue (.I(tmds_signal[0]), .O(hdmi_tx_p[0]), .OB(hdmi_tx_n[0]));
    	OBUFDS OBUFDS_green(.I(tmds_signal[1]), .O(hdmi_tx_p[1]), .OB(hdmi_tx_n[1]));
    	OBUFDS OBUFDS_red  (.I(tmds_signal[2]), .O(hdmi_tx_p[2]), .OB(hdmi_tx_n[2]));
    	OBUFDS OBUFDS_clock(.I(clk_pixel), .O(hdmi_clk_p), .OB(hdmi_clk_n));

	// Send Controls to Camera 
	logic busy, bus_active; 
	logic cr_init_valid, cr_init_ready; 
	logic show_req_led;

	logic request_config; 
	localparam DELAY_CLOCK_CYCLES = 200_000_000 * 1; 
	logic [$clog2(DELAY_CLOCK_CYCLES):0] count_delay; 

	logic [1:0] camera_setup_btn_buf;

	always_ff @(posedge clk_camera) begin
		camera_setup_btn_buf <= {btn[2] , camera_setup_btn_buf[1]}; 
		

		//delay init i2c command seq 
		if(sys_rst_camera) begin 
			request_config <= 1'b0; 
			cr_init_valid <= 1'b0; 
			count_delay <= 'b0; 
			show_req_led <= 1'b0;
		end else if(camera_setup_btn_buf[0]) begin 
			request_config <= 1'b1; 
			cr_init_valid <= 1'b0; 
			count_delay <= 'b0;
			show_req_led <= 1'b1;
		end else if(request_config) begin
			if(count_delay >= DELAY_CLOCK_CYCLES) begin
				cr_init_valid <= 1'b1; 
				request_config <= 1'b0;
				count_delay <= 'b0; 
			end else begin 
				count_delay <= count_delay + 1;
			end
		end else if(cr_init_valid && cr_init_ready) begin 
			cr_init_valid <= 1'b0; 
			count_delay <= 'b0; 
		end
	end 

	logic [23:0] bram_dout;
	logic [7:0] bram_addr; 


	// ROM with camera settings 
	xilinx_single_port_ram_read_first
	#(
		.RAM_WIDTH(24), 
		.RAM_DEPTH(256), 
		.RAM_PERFORMANCE("HIGH_PERFORMANCE"), 
		.INIT_FILE(CAMERA_SETTINGS_FILE)
	) registers (
		.addra(bram_addr), 
		.dina(24'b0), 
		.clka(clk_camera), 
		.wea(1'b1), 
		.ena(1'b1), 
		.rsta(sys_rst_camera), 
		.regcea(1'b1), 
		.douta(bram_dout)
	);

	logic[23:0] registers_dout; 
	logic[7:0] registers_addr;

	assign registers_dout = bram_dout; 
	assign bram_addr = registers_addr;

	logic con_scl_i, con_scl_o, con_scl_t; 
	logic con_sda_i, con_sda_o, con_sda_t;

	logic c_r;

	// using tristate pins for i2c
	IOBUF IOBUF_scl(.I(con_scl_o), .IO(i2c_scl), .O(con_scl_i), .T(con_scl_t));
	IOBUF IOBUF_sda(.I(con_sda_o), .IO(i2c_sda), .O(con_sda_i), .T(con_sda_t)); 
	

	
	// BRAM -> I2C
	camera_registers crw
	(
		.clk_in(clk_camera), 
		.rst_in(sys_rst_camera), 
		.init_valid(cr_init_valid), 
		.init_ready(cr_init_ready), 
		.scl_i(con_scl_i), 
		.scl_o(con_scl_o), 
		.scl_t(con_scl_t), 
		.sda_i(con_sda_i), 
		.sda_o(con_sda_o),  
		.sda_t(con_sda_t), 
		.bram_out(registers_dout), 
		.bram_addr(registers_addr),
		.c_ready(c_r)
	);

	

	// debug signals 
	//assign rgb0[0] = crw.bus_active; 
	assign rgb0[2] = ~clk_camera_locked; 
	assign rgb0[1] = 0; 

	assign led[0] = ~cam_h_sync_buf[0];
	assign led[1] = ~cam_v_sync_buf[0];
	assign led[2] = cam_pclk_buf[0]; 
	assign led[3] = cr_init_valid;
	assign led[4] = cr_init_ready;
	assign led[5] = c_r;
endmodule 
`default_nettype wire
