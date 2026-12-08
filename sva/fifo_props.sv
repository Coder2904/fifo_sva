`timescale 1ns/1ps

module fifo_props #(
    parameter WIDTH = 8,
    parameter DEPTH = 16
) (
    input logic             clk,
    input logic             rst_n,
    input logic             wr_en,
    input logic             rd_en,
    input logic             full,
    input logic             empty,
    input logic [WIDTH-1:0] rd_data,
    input logic [WIDTH-1:0] head_data,   // = mem[rd_ptr slot]: oldest stored word
    input logic [31:0]      wr_ptr,      // zero-extended so the range check can
    input logic [31:0]      rd_ptr       // see an out-of-range value
);

    // P1 ---------------------------------------------------------------------
    // Cycle N: wr_en && full.  Cycle N+1: wr_ptr unchanged; and, unless a read
    // legitimately popped the head in cycle N, the head word is unchanged
    // (when full, wr slot == rd slot, so an illegal write would hit exactly
    // the oldest word).
    property p_no_write_when_full;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && full) |=> ($stable(wr_ptr) && ($past(rd_en) || $stable(head_data)));
    endproperty
    a_p_no_write_when_full: assert property (p_no_write_when_full)
        else $error("[SVA] p_no_write_when_full FAILED @%0t: write while full advanced wr_ptr or corrupted stored data", $time);

    // P2 ---------------------------------------------------------------------
    property p_no_read_when_empty;
        @(posedge clk) disable iff (!rst_n)
        (rd_en && empty) |=> ($stable(rd_ptr) && $stable(rd_data));
    endproperty
    a_p_no_read_when_empty: assert property (p_no_read_when_empty)
        else $error("[SVA] p_no_read_when_empty FAILED @%0t: read while empty advanced rd_ptr or changed rd_data", $time);

    // P3 ---------------------------------------------------------------------
    property p_no_full_and_empty;
        @(posedge clk) disable iff (!rst_n)
        !(full && empty);
    endproperty
    a_p_no_full_and_empty: assert property (p_no_full_and_empty)
        else $error("[SVA] p_no_full_and_empty FAILED @%0t: full and empty both asserted", $time);

    // P4 ---------------------------------------------------------------------
    property p_pointer_range;
        @(posedge clk) disable iff (!rst_n)
        (wr_ptr <= 2*DEPTH-1) && (rd_ptr <= 2*DEPTH-1);
    endproperty
    a_p_pointer_range: assert property (p_pointer_range)
        else $error("[SVA] p_pointer_range FAILED @%0t: wr_ptr=%0d rd_ptr=%0d (max %0d)", $time, wr_ptr, rd_ptr, 2*DEPTH-1);

    // P5 ---------------------------------------------------------------------
    // NB: needs a 4-state simulator (Riviera/Questa/VCS/Xcelium/Icarus-via-TB).
    // A 2-state simulator (e.g. Verilator) treats $isunknown as constant 0, so it cannot fail there.
    property p_no_x_propagation;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown({rd_data, full, empty});
    endproperty
    a_p_no_x_propagation: assert property (p_no_x_propagation)
        else $error("[SVA] p_no_x_propagation FAILED @%0t: X/Z on rd_data/full/empty", $time);

    // Non-vacuity covers -----------------------------------------------------
    c_write_attempt_when_full:  cover property (@(posedge clk) disable iff (!rst_n) wr_en && full);
    c_read_attempt_when_empty:  cover property (@(posedge clk) disable iff (!rst_n) rd_en && empty);
    c_simul_rw_when_full:       cover property (@(posedge clk) disable iff (!rst_n) wr_en && rd_en && full);
    c_simul_rw_when_empty:      cover property (@(posedge clk) disable iff (!rst_n) wr_en && rd_en && empty);
    c_wr_ptr_wrapped:           cover property (@(posedge clk) disable iff (!rst_n)
                                                (wr_ptr == 0) && $past(wr_ptr == 2*DEPTH-1));
    c_rd_ptr_wrapped:           cover property (@(posedge clk) disable iff (!rst_n)
                                                (rd_ptr == 0) && $past(rd_ptr == 2*DEPTH-1));
endmodule
