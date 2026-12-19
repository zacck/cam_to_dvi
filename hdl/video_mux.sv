`timescale 1ns / 1ps
`default_nettype none

module video_mux (
    input wire [1:0] background_choice,
    input wire [1:0] target_choice,
    input wire [23:0] camera_pixel,
    input wire [7:0] camera_y_channel,
    input wire [7:0] selected_channel,
    input wire thresholded_pixel,
    input wire [23:0] com_sprite_pixel,
    input wire [23:0] crosshair,
    output logic [23:0] muxed_pixel
);


  /*
  * 00: camera out
  * 01: greyscale
  * 10: thresholded channel
  * 11: y in magenta
  *
  * upper bits
  * 00: nothing
  * 01: crosshair
  * 10: sprite
  * 11: test
  * */



  logic [23:0] l_1;
  always_comb begin
    case (background_choice)
      2'b00: l_1 = camera_pixel;
      2'b01: l_1 = {selected_channel, selected_channel, selected_channel};
      2'b10: l_1 = (thresholded_pixel != 0) ? 24'hFFFFFF : 24'h000000;
      2'b11:
      l_1 = (thresholded_pixel != 0) ? 24'hFF77AA : {camera_y_channel, camera_y_channel, camera_y_channel};
    endcase
  end

  logic [23:0] l_2;
  always_comb begin
    case (target_choice)
      2'b00: l_2 = l_1;
      2'b01: l_2 = crosshair > 0 ? crosshair : l_1;
      2'b10: l_2 = (com_sprite_pixel > 0) ? com_sprite_pixel : l_1;
      2'b11: l_2 = 24'hFF7700;  // test color
    endcase
  end

  assign muxed_pixel = l_2;
endmodule
`default_nettype wire
