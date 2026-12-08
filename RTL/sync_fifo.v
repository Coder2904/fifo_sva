`timescale 1ns/1ps
`default_nettype none

module sync_fifo #(
    parameter WIDTH = 8,
    parameter DEPTH = 16
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             wr_en,
    input  wire [WIDTH-1:0] wr_data,
    input  wire             rd_en,
    output reg  [WIDTH-1:0] rd_data,
    output wire             full,
    output wire             empty
);
    localparam AW = $clog2(DEPTH);

    reg [AW:0]       wr_ptr, rd_ptr;
    reg [WIDTH-1:0]  mem [0:DEPTH-1];

    assign full  = (wr_ptr[AW] != rd_ptr[AW]) && (wr_ptr[AW-1:0] == rd_ptr[AW-1:0]);
    assign empty = (wr_ptr == rd_ptr);

    wire do_wr = wr_en && !full;
    wire do_rd = rd_en && !empty;

    always @(posedge clk) begin
        if (!rst_n) begin
            wr_ptr  <= 0;
            rd_ptr  <= 0;
            rd_data <= 0;
        end else begin
            if (do_wr) mem[wr_ptr[AW-1:0]] <= wr_data;
            if (do_wr) wr_ptr <= wr_ptr + 1'b1;
            if (do_rd) rd_data <= mem[rd_ptr[AW-1:0]];
            if (do_rd) rd_ptr <= rd_ptr + 1'b1;
        end
    end
endmodule

`default_nettype wire
