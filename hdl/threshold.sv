`timescale 1ns / 1ps
`default_nettype none

// checks if an 8 bit pixel is within 2 thresholds 
//
module threshold (
    input wire clk,
    input wire rst,
    input wire [7:0] pixel,
    input wire [7:0] lower_bound,
    upper_bound,
    output logic mask
);

  always_ff @(posedge clk) begin
    if (rst) begin
      mask <= 0;
    end else begin
      mask <= (pixel > lower_bound) && (pixel <= upper_bound);
    end
  end
endmodule

`default_nettype wire
