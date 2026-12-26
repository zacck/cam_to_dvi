`timescale 1ns / 1ps
`default_nettype none
module center_of_mass (
    input wire clk,
    input wire rst,
    input wire [10:0] pixel_x,
    input wire [9:0] pixel_y,
    input wire pixel_valid,
    input wire calculate,
    output logic [10:0] com_x,
    output logic [9:0] com_y,
    output logic com_valid
);

  typedef enum {
    RESET = 0,  // In ReseT
    TALLYING = 1,  // Adding Up total, xCOM, yCOM
    AVERAGING = 2,  // Running an averade
    DONE = 3  // Done with the current calc
  } com_state_e;

  com_state_e state, next_state;


  logic divide_done;
  logic [31:0] m_total;
  logic [31:0] x_com_total;
  logic [31:0] y_com_total;
  logic [31:0] final_x;
  logic [31:0] final_y;
  logic divide_x_done, divide_x_busy, divide_x_error;
  logic divide_y_done, divide_y_busy, divide_y_error;
  logic local_div_x_done, local_div_y_done;
  logic local_valid, divide_trigger;

  assign com_valid = local_valid && state == DONE;
  assign divide_trigger = calculate;

  always_comb begin
    if (rst) next_state = RESET;
    else begin
      case (state)
        RESET: next_state = !rst ? TALLYING : state;
        TALLYING: next_state = calculate ? AVERAGING : state;
        AVERAGING: next_state = divide_done ? DONE : state;
        DONE: next_state = divide_done ? state : TALLYING;
        default: next_state = RESET;
      endcase
    end
  end

  divider com_x_div (
      .clk(clk),
      .rst(rst),
      .dividend(x_com_total),
      .divisor(m_total),
      .data_in_valid(divide_trigger),
      .quotient(final_x),
      /* verilator lint_off PINCONNECTEMPTY */
      .remainder(),
      /* verilator lint_on PINCONNECTEMPTY */
      .data_out_valid(divide_x_done),
      .error(divide_x_error),
      .busy(divide_x_busy)
  );

  divider com_y_div (
      .clk(clk),
      .rst(rst),
      .dividend(y_com_total),
      .divisor(m_total),
      .data_in_valid(divide_trigger),
      .quotient(final_y),
      /* verilator lint_off PINCONNECTEMPTY */
      .remainder(),
      /* verilator lint_on PINCONNECTEMPTY */
      .data_out_valid(divide_y_done),
      .error(divide_y_error),
      .busy(divide_y_busy)
  );


  always_ff @(posedge clk) begin
    if (rst) begin
      m_total <= 0;
      x_com_total <= 0;
      y_com_total <= 0;
      local_valid <= 0;
    end else begin
      state <= next_state;

      if (state == RESET) begin
      end else if (state == TALLYING) begin
        local_valid <= 1'b0;
        if (pixel_valid) begin
          m_total <= m_total + 1;
          /* Filling the upper bit with 0  so we have 32 bits*/
          x_com_total <= x_com_total + {{(32 - 11) {1'b0}}, pixel_x};
          y_com_total <= y_com_total + {{(32 - 10) {1'b0}}, pixel_y};
        end
      end else if (state == AVERAGING) begin
        x_com_total <= '0;
        y_com_total <= '0;
        m_total <= '0;
        if (divide_x_done) local_div_x_done <= 1'b1;
        if (divide_y_done) local_div_y_done <= 1'b1;

        if (local_div_x_done && local_div_y_done) begin
          divide_done <= 1'b1;
        end
      end else if (state == DONE) begin
        local_div_x_done <= 1'b0;
        local_div_y_done <= 1'b0;
        divide_done <= 1'b0;

        if ((final_x <= 1280) && (final_y <= 780)) begin
          local_valid <= 1'b1;
          com_x <= final_x[10:0];
          com_y <= final_y[9:0];
        end
      end
    end
  end
endmodule
`default_nettype wire
