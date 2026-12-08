// Attaches the property layer to every sync_fifo instance without editing it.
// Port expressions may use any signal visible inside sync_fifo (incl. internals).
bind sync_fifo fifo_props #(.WIDTH(WIDTH), .DEPTH(DEPTH)) u_props (
    .clk       (clk),
    .rst_n     (rst_n),
    .wr_en     (wr_en),
    .rd_en     (rd_en),
    .full      (full),
    .empty     (empty),
    .rd_data   (rd_data),
    .head_data (mem[rd_ptr[AW-1:0]]),
    .wr_ptr    (32'(wr_ptr)),
    .rd_ptr    (32'(rd_ptr))
);
