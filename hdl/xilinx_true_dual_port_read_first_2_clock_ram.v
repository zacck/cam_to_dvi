module xilinx_true_dual_port_read_first_2_clock_ram #(
	parameter RAM_WIDTH = 18, 
	parameter RAM_DEPTH = 1024, 
	parameter RAM_PERFORMANCE = "HIGH_PERFORMANCE", 
	parameter INIT_FILE = ""
) (
	input [clogb2(RAM_DEPTH-1)-1:0] addra, 
	input [clogb2(RAM_DEPTH-1)-1:0] addrb, 
	input [RAM_WIDTH-1:0] dina, 
	input [RAM_WIDTH-1:0] dinb, 
	input clka, 
	input clkb, 
	input wea, 
	input web,
	input ena, 
	input enb, 
	input rsta, 
	input rstb, 
	input regcea,
	input regceb,
	output [RAM_WIDTH-1:0] douta, 
	output [RAM_WIDTH-1:0] doutb
);


	reg [RAM_WIDTH-1:0] BRAM [RAM_DEPTH-1:0];
	reg [RAM_WIDTH-1:0] ram_data_b = {RAM_WIDTH{1'b0}};
	reg [RAM_WIDTH-1:0] ram_data_a = {RAM_WIDTH{1'b0}};


	// For simulation 
	/*
	integer idx;
	for(idx = 0; idx < RAM_DEPTH; idx = idx+1) begin: cats 
		wire [RAM_WIDTH-1:0] tmp; 
		assign tmp = BRAM[idx];
	end
	*/

       	// Initialize the ram to 0 or some specified value
	generate 
		if(INIT_FILE !="") begin: use_init_file
			initial 
				$readmemh(INIT_FILE, BRAM, 0, RAM_DEPTH-1);
		end else begin: init_bram_to_zero
			integer ram_index; 
			initial 
				for (ram_index = 0; ram_index < RAM_DEPTH; ram_index = ram_index + 1)
					BRAM[ram_index] = {RAM_WIDTH{1'b0}};
			end
	endgenerate
	integer idx; 
	initial begin 
		for(idx = 0; idx < RAM_DEPTH; idx = idx + 1) begin 
			//$dumpvars(0, BRAM[idx]);
		end
	end
	always @(posedge clka)
		if(ena) begin 
			if(wea)  
				BRAM[addra] <= dina;
			ram_data_a <= BRAM[addra];
		end

	always @(posedge clkb)
		if(enb) begin 
			if(web)
				BRAM[addrb] <= dinb;
			ram_data_b <= BRAM[addrb];
		end
	// generate HIGH_PERFORMANCE (use output register) or LOW_LATENCY (no
	// output register)
	generate
		if(RAM_PERFORMANCE == "LOW_LATENCY") begin: no_output_register
			// 1 clock cycle read latency 
			assign douta = ram_data_a;
			assign doutb = ram_data_b; 
		end else begin: output_register 
			reg [RAM_WIDTH-1:0] douta_reg = {RAM_WIDTH{1'b0}};
			reg [RAM_WIDTH-1:0] doutb_reg = {RAM_WIDTH{1'b0}};

			always @(posedge clka)
				if(rsta)
					douta_reg <= {RAM_WIDTH{1'b0}};
				else if (regcea)
					douta_reg <= ram_data_a; 

			always @(posedge clkb)
				if(rstb)
					doutb_reg <= {RAM_WIDTH{1'b0}};
				else if (regceb)
					doutb_reg <= ram_data_b; 

			assign douta = douta_reg; 
			assign doutb = doutb_reg; 
		end
	endgenerate

	//calculate address width based on specified RAM length
	function integer clogb2;
		input integer depth;
		for(clogb2=0; depth>0; clogb2=clogb2+1)
			depth = depth >> 1; 
	endfunction
endmodule

