`timescale 1ns / 1ps
`default_nettype none

module top_level (
    input wire clk_100mhz,
    input wire [15:0] sw,
    input wire [3:0] btn,
    output logic [5:0] led,
    // HDMI PORT
    output logic [2:0] hdmi_tx_p,
    output logic [2:0] hdmi_tx_n,
    output logic hdmi_clk_n,
    hdmi_clk_p,

    // CAM BUS
    input wire [7:0] camera_d,
    output logic cam_xclk,
    input wire cam_h_sync,
    input wire cam_v_sync,
    input wire cam_pclk,
    output wire cam_rst,
    output wire cam_pwdn,
    inout wire i2c_scl,
    inout wire i2c_sda,

    //Indicators
    output logic [2:0] rgb0,
    output logic [6:0] ss0_c,
    output logic [3:0] ssc0_an,
    output logic [3:0] ssc1_an
);

  // camera commands initiator FILE
  localparam CAMERA_SETTINGS_FILE = "rom.mem";

  // system reset
  logic sys_rst_camera;
  logic sys_rst_pixel;

  //Clocking 
  logic clk_pixel, clk_5x;
  logic locked;
  logic clk_camera;
  logic clk_xc;
  logic clk_camera_locked;
  logic clk_100_passthrough;

  // generate hdmi clock
  hdmi_clk_wiz_720p hdmicw (
      .clk_pixel(clk_pixel),
      .clk_tmds(clk_5x),
      .reset(0),
      .locked(locked),
      .clk_ref(clk_100_passthrough)
  );

  //generate camera clocking 
  //200MHz for sampling cameras 50MHZ pclk
  fast_clk_wiz camcw (
      .clk_in1(clk_100mhz),
      .clk_camera(clk_camera),
      .locked(clk_camera_locked),
      .clk_xc(clk_xc),
      .clk_100(clk_100_passthrough),
      .reset(0)
  );

  // Drive camera xclk
  assign cam_xclk = clk_xc;
  // Input from the Camera
  // Use synchronizers for metastability
  logic [7:0] camera_d_buf[1:0];
  logic cam_h_sync_buf[1:0];
  logic cam_v_sync_buf[1:0];
  logic cam_pclk_buf[1:0];
  logic sys_rst_camera_buf[1:0];
  logic sys_rst_pixel_buf[1:0];

  always_ff @(posedge clk_pixel) begin
    sys_rst_pixel_buf <= {btn[0], sys_rst_pixel_buf[1]};
  end

  assign sys_rst_pixel = sys_rst_pixel_buf[0];

  always_ff @(posedge clk_camera) begin
    camera_d_buf <= {camera_d, camera_d_buf[1]};
    cam_pclk_buf <= {cam_pclk, cam_pclk_buf[1]};
    cam_h_sync_buf <= {cam_h_sync, cam_h_sync_buf[1]};
    cam_v_sync_buf <= {cam_v_sync, cam_v_sync_buf[1]};
    sys_rst_camera_buf <= {btn[0], sys_rst_camera_buf[1]};
  end



  /*
  fake_camera fc (
      .clk(clk_camera),
      .rst(sys_rst_camera),
      .camera_hsync(cam_h_sync_buf[0]),
      .camera_vsync(cam_v_sync_buf[0]),
      .camera_data(camera_d_buf[0]),
      .camera_pclk(cam_pclk_buf[0])
  );
  */


  assign sys_rst_camera = sys_rst_camera_buf[0] || !clk_camera_locked;

  logic [10:0] camera_h_count;
  logic [9:0] camera_v_count;
  logic [15:0] camera_pixel;
  logic camera_valid;

  //Hook up pixel reconstructor
  pixel_reconstruct b2p (
      .clk(clk_camera),
      .rst(sys_rst_camera),
      .camera_pclk(cam_pclk_buf[0]),
      .camera_h_sync(cam_h_sync_buf[0]),
      .camera_v_sync(cam_v_sync_buf[0]),
      .camera_data(camera_d_buf[0]),
      .pixel_valid(camera_valid),
      .pixel_h_count(camera_h_count),
      .pixel_v_count(camera_v_count),
      .pixel_data(camera_pixel)
  );


  // RAM for a frame buffer
  // To allow for separation of clock domains 
  // To make it easier to downsample the image
  localparam FB_DEPTH = 320 * 180;
  localparam FB_SIZE  = $clog2(FB_DEPTH);
  logic [FB_SIZE-1:0] addra;  // write addr for FB  

  logic valid_camera_mem;  //enable pixel data to FB 
  logic [15:0] camera_mem;  // actual pixel data to FB

  //Down sample data
  // only take pixels that are a factor of 4 
  // to reduce image to 320 * 180
  always_ff @(posedge clk_camera) begin
    if (sys_rst_camera) begin
      valid_camera_mem <= 1'b0;
      addra <= '0;
    end else begin
      valid_camera_mem <= camera_valid && (camera_h_count[1:0] == 2'b00) &&
      (camera_v_count[1:0] == 2'b00) && (camera_h_count <= 1280) && (camera_v_count < 720);

      camera_mem <= camera_pixel;
      addra <= (camera_v_count >> 2) * 320 + (camera_h_count >> 2) - 1;
    end
  end


  //RAM to write to FrameBuffer
  xilinx_true_dual_port_read_first_2_clock_ram #(
      .RAM_WIDTH(16),
      .RAM_DEPTH(FB_DEPTH)
  ) frame_buffer (
      .addra(addra),
      .clka(clk_camera),
      .wea(valid_camera_mem),
      .dina(camera_mem),
      .ena(1'b1),
      .regcea(1'b1),
      .rsta(sys_rst_camera),
      .douta(),  // we dont read from this side
      .addrb(addrb),  // lookup pixel
      .dinb(16'b0),
      .clkb(clk_pixel),
      .web(1'b0),
      .enb(1'b1),
      .rstb(sys_rst_pixel),
      .regceb(1'b1),
      .doutb(frame_buff_raw)
  );


  // Read out of the FrameBuffer for the screen 
  logic [15:0] frame_buff_raw;  // 565 pixel 
  logic [FB_SIZE-1:0] addrb;  //what address to read from 
  logic good_addrb;  // is the read address valid

  // video signal counts 
  logic [10:0] h_count;
  logic [9:0] v_count;


  // scale pixel location from FB to hdmi
  always_ff @(posedge clk_pixel) begin
    if (btn[1]) begin
      addrb <= h_count + (320 * v_count);
      good_addrb <= (h_count < 320) && (v_count < 180);
    end else if (!sw[0]) begin  /*2X Scaling*/
      addrb <= (h_count >> 1) + (320 * (v_count >> 1));
      good_addrb <= (h_count < 640) && (v_count < 360);
    end else begin  /*4x Scaling*/
      addrb <= (h_count >> 2) + (320 * (v_count >> 2));
      good_addrb <= (h_count < 1280) && (v_count < 720);
    end
  end


  // split 565 pixel into 3 8bit colors
  logic [7:0] fb_red, fb_green, fb_blue;
  always_ff @(posedge clk_pixel) begin
    fb_red   <= good_addrb ? {frame_buff_raw[15:11], 3'b0} : 8'b0;
    fb_green <= good_addrb ? {frame_buff_raw[10:5], 2'b0} : 8'b0;
    fb_blue  <= good_addrb ? {frame_buff_raw[4:0], 3'b0} : 8'b0;
  end

  // Process pixels before hdmi
  // RGB to YCrCb
  logic [9:0] y_full, cr_full, cb_full;

  // bottom of y, cr, cb
  logic [7:0] y, cr, cb;
  rgb_to_ycrcb rgbtoycrcb_m (
      .clk(clk_pixel),
      .r  (fb_red),
      .g  (fb_green),
      .b  (fb_blue),
      .y  (y_full),
      .cr (cr_full),
      .cb (cb_full)
  );

  //lower 8s 
  assign y  = y_full[7:0];
  assign cr = {!cr_full[7], cr_full[6:0]};
  assign cb = {!cb_full[7], cb_full[6:0]};


  // channel display selection
  logic [2:0] channel_sel;
  logic [7:0] selected_channel;  // could contain any of the six colors

  //threshold to check pixels
  logic [7:0] lower_threshold;
  logic [7:0] upper_threshold;
  logic mask;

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
  channel_select mcs (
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
  assign upper_threshold = {sw[15:12], 4'b0};


  // thresholder  takes in channel and checks if its 
  // in upper and lower and produces a mask
  threshold mt (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .pixel(selected_channel),
      .lower_bound(lower_threshold),
      .upper_bound(upper_threshold),
      .mask(mask)
  );

  // Indicate masks and channels using seven segment
  logic [6:0] ss_c;

  cam_to_dvi_ssc mctds (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .lower_threshold(lower_threshold),
      .upper_threshold(upper_threshold),
      .channel_select(channel_sel),
      .cathode(ss_c),
      .anode({ssc0_an, ssc1_an})
  );
  assign ss0_c = ss_c;


  // tally masked pixels and find their center of mass
  logic [10:0] x_com, x_com_calc;
  logic [9:0] y_com, y_com_calc;
  logic new_com;

  center_of_mass com_m (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .pixel_x(h_count),
      .pixel_y(v_count),
      .pixel_valid(mask),
      .calculate((new_frame)),
      .com_x(x_com_calc),
      .com_y(y_com_calc),
      .com_valid(new_com)
  );

  // update center of mass  based on new_com signal
  always_ff @(posedge clk_pixel) begin
    if (sys_rst_pixel) begin
      x_com <= 0;
      y_com <= 0;
    end
    if (new_com) begin
      x_com <= x_com_calc;
      y_com <= y_com_calc;
    end
  end


  // popcat
  logic [10:0] sprite_x;
  logic [ 9:0] sprite_y;

  // check bounds 
  assign sprite_x = x_com > 128 ? x_com - 128 : 0;
  assign sprite_y = y_com > 128 ? y_com - 128 : 0;
  image_sprite #(
      .WIDTH (256),
      .HEIGHT(256)
  ) com_sprite_m (
      .pixel_clk(clk_pixel),
      .rst(sys_rst_pixel),
      .h_count(h_count),
      .v_count(v_count),
      .x(sprite_x),
      .y(sprite_y),
      .pop(1'b0),
      .pixel_red(img_red),
      .pixel_green(img_green),
      .pixel_blue(img_blue)
  );

  //cross hair output
  logic [7:0] ch_red, ch_green, ch_blue;

  //create crosshair on center of mass 
  always_comb begin
    ch_red   = ((v_count == y_com) || (h_count == x_com)) ? 8'hFF : 8'h00;
    ch_green = ((v_count == y_com) || (h_count == x_com)) ? 8'hFF : 8'h00;
    ch_blue  = ((v_count == y_com) || (h_count == x_com)) ? 8'hFF : 8'h00;
  end

  // video signals 
  logic v_sync;
  logic h_sync;
  logic active_draw;

  logic new_frame;
  logic [5:0] frame_count;


  // video signal generator
  video_sig_gen vsg (
      .pixel_clk(clk_pixel),
      .rst(sys_rst_pixel),
      .h_count(h_count),
      .v_count(v_count),
      .h_sync(h_sync),
      .v_sync(v_sync),
      .active_draw(active_draw),
      .new_frame(new_frame),
      .frame_count(frame_count)
  );

  logic [7:0] img_red, img_blue, img_green;

  // video mux
  logic [1:0] background_choice;
  logic [1:0] target_choice;
  logic [7:0] red, green, blue;

  assign background_choice = sw[5:4];
  assign target_choice = sw[7:6];

  //choose what background from the camera:
  // * 'b00:  normal camera out
  // * 'b01:  selected channel image in grayscale
  // * 'b10:  masked pixel (all on if 1, all off if 0)
  // * 'b11:  chroma channel with mask overtop as magenta
  //
  //then choose what to use with center of mass:
  // * 'b00: nothing
  // * 'b01: crosshair
  // * 'b10: sprite on top
  // * 'b11: nothing

  video_mux mvm (
      .background_choice(background_choice),
      .target_choice(target_choice),
      .camera_pixel({fb_red, fb_green, fb_blue}),
      .camera_y_channel(y),
      .selected_channel(selected_channel),
      .thresholded_pixel(mask),
      .crosshair({ch_red, ch_green, ch_blue}),
      .com_sprite_pixel({img_red, img_green, img_blue}),
      .muxed_pixel({red, green, blue})
  );

  logic [9:0] tmds_10b[0:2];
  logic tmds_signal[2:0];

  // assign tmds_encoders 
  tmds_encoder tmds_red (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .video_data(red),
      .control(2'b0),
      .video_enable(active_draw),
      .tmds(tmds_10b[2])
  );

  tmds_serializer red_ser (
      .clk_pixel(clk_pixel),
      .clk_5x(clk_5x),
      .rst(sys_rst_pixel),
      .tmds_in(tmds_10b[2]),
      .tmds_out(tmds_signal[2])
  );

  tmds_encoder tmds_green (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .video_data(green),
      .control(2'b0),
      .video_enable(active_draw),
      .tmds(tmds_10b[1])
  );

  tmds_serializer green_ser (
      .clk_pixel(clk_pixel),
      .clk_5x(clk_5x),
      .rst(sys_rst_pixel),
      .tmds_in(tmds_10b[1]),
      .tmds_out(tmds_signal[1])
  );


  tmds_encoder tmds_blue (
      .clk(clk_pixel),
      .rst(sys_rst_pixel),
      .video_data(blue),
      .control({v_sync, h_sync}),
      .video_enable(active_draw),
      .tmds(tmds_10b[0])
  );

  tmds_serializer blue_ser (
      .clk_pixel(clk_pixel),
      .clk_5x(clk_5x),
      .rst(sys_rst_pixel),
      .tmds_in(tmds_10b[0]),
      .tmds_out(tmds_signal[0])
  );

  //output buffers generating differential signal:
  OBUFDS OBUFDS_blue (
      .I (tmds_signal[0]),
      .O (hdmi_tx_p[0]),
      .OB(hdmi_tx_n[0])
  );
  OBUFDS OBUFDS_green (
      .I (tmds_signal[1]),
      .O (hdmi_tx_p[1]),
      .OB(hdmi_tx_n[1])
  );
  OBUFDS OBUFDS_red (
      .I (tmds_signal[2]),
      .O (hdmi_tx_p[2]),
      .OB(hdmi_tx_n[2])
  );
  OBUFDS OBUFDS_clock (
      .I (clk_pixel),
      .O (hdmi_clk_p),
      .OB(hdmi_clk_n)
  );

  // Send Controls to Camera 
  logic busy, bus_active;
  logic cr_init_valid, cr_init_ready;
  logic show_req_led;

  logic request_config;
  localparam DELAY_CLOCK_CYCLES = 200_000_000 * 1;
  logic [$clog2(DELAY_CLOCK_CYCLES):0] count_delay;

  logic [1:0] camera_setup_btn_buf;

  always_ff @(posedge clk_camera) begin
    camera_setup_btn_buf <= {btn[2], camera_setup_btn_buf[1]};


    //delay init i2c command seq 
    if (sys_rst_camera) begin
      request_config <= 1'b0;
      cr_init_valid <= 1'b0;
      count_delay <= 'b0;
      show_req_led <= 1'b0;
    end else if (camera_setup_btn_buf[0]) begin
      request_config <= 1'b1;
      cr_init_valid <= 1'b0;
      count_delay <= 'b0;
      show_req_led <= 1'b1;
    end else if (request_config) begin
      if (count_delay >= DELAY_CLOCK_CYCLES) begin
        cr_init_valid <= 1'b1;
        request_config <= 1'b0;
        count_delay <= 'b0;
      end else begin
        count_delay <= count_delay + 1;
      end
    end else if (cr_init_valid && cr_init_ready) begin
      cr_init_valid <= 1'b0;
      count_delay   <= 'b0;
    end
  end

  logic [23:0] bram_dout;
  logic [ 7:0] bram_addr;


  // ROM with camera settings 
  xilinx_single_port_ram_read_first #(
      .RAM_WIDTH(24),
      .RAM_DEPTH(256),
      .RAM_PERFORMANCE("HIGH_PERFORMANCE"),
      .INIT_FILE(CAMERA_SETTINGS_FILE)
  ) registers (
      .addra(bram_addr),
      .dina(24'b0),
      .clka(clk_camera),
      .wea(1'b0),
      .ena(1'b1),
      .rsta(sys_rst_camera),
      .regcea(1'b1),
      .douta(bram_dout)
  );

  logic [23:0] registers_dout;
  logic [ 7:0] registers_addr;

  assign registers_dout = bram_dout;
  assign bram_addr = registers_addr;

  logic con_scl_i, con_scl_o, con_scl_t;
  logic con_sda_i, con_sda_o, con_sda_t;

  logic c_r;

  // using tristate pins for i2c
  IOBUF IOBUF_scl (
      .I (con_scl_o),
      .IO(i2c_scl),
      .O (con_scl_i),
      .T (con_scl_t)
  );
  IOBUF IOBUF_sda (
      .I (con_sda_o),
      .IO(i2c_sda),
      .O (con_sda_i),
      .T (con_sda_t)
  );



  // BRAM -> I2C
  camera_registers crw (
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
  assign rgb0[0] = crw.bus_active; //crw/sccb_c/bus_active_reg_i_1_n_0 crw/sccb_c/bus_active_reg_reg_0 
  assign rgb0[2] = ~clk_camera_locked;

  //green latches on missed acks 
  logic nack_seen;
  always_ff @(posedge clk_camera) begin
    if (sys_rst_camera || camera_setup_btn_buf[0]) nack_seen <= 1'b0;
    else if (crw.missed_ack) nack_seen <= 1'b1;
  end
  assign rgb0[1] = nack_seen;

  //blink led 2 with pclk
  logic pclk_d;
  logic [24:0] pclk_cnt = '0;
  always_ff @(posedge clk_camera) begin
    pclk_d <= cam_pclk_buf[0];
    if (cam_pclk_buf[0] && !pclk_d) pclk_cnt <= pclk_cnt + 1;
  end

  logic [9:0] nack_cnt;
  always_ff @(posedge clk_camera) begin
    if (sys_rst_camera || camera_setup_btn_buf[0]) nack_cnt <= '0;
    else if (crw.missed_ack && nack_cnt != '1) nack_cnt <= nack_cnt + 1;
  end

  logic [22:0] cam_rst_cnt = '0;
  always_ff @(posedge clk_camera) begin
    if (!clk_camera_locked) cam_rst_cnt <= '0;
    else if (!cam_rst_cnt[22]) cam_rst_cnt <= cam_rst_cnt + 1;
  end
  assign cam_rst  = cam_rst_cnt[22];
  assign cam_pwdn = ~cam_rst_cnt[21] && ~cam_rst_cnt[22];

  assign led[0]   = ~cam_h_sync_buf[0];
  assign led[1]   = ~cam_v_sync_buf[0];
  assign led[2]   = pclk_cnt[24];
  assign led[3]   = (nack_cnt >= 908);
  assign led[4]   = cr_init_ready;
  assign led[5]   = c_r;
endmodule
`default_nettype wire
