`timescale 1ns/1ps

module tb;
    parameter WIDTH = 8;
    parameter DEPTH = 16;

    reg              clk = 1'b0;
    reg              rst_n = 1'b0;
    reg              wr_en = 1'b0, rd_en = 1'b0;
    reg  [WIDTH-1:0] wr_data = {WIDTH{1'b0}};
    wire [WIDTH-1:0] rd_data;
    wire             full, empty;

    sync_fifo #(.WIDTH(WIDTH), .DEPTH(DEPTH)) dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(wr_data),
        .rd_en(rd_en), .rd_data(rd_data), .full(full), .empty(empty));

    always #5 clk = ~clk;

    //--------------------------------------------------------------------------
    // Reference model / scoreboard
    //--------------------------------------------------------------------------
    reg [WIDTH-1:0] ref_q [$];
    reg             exp_vld  = 1'b0;
    reg [WIDTH-1:0] exp_data = {WIDTH{1'b0}};
    reg [WIDTH-1:0] tmp;

    integer errors = 0, checks = 0;
    integer n_wr = 0, n_rd = 0;
    integer n_wr_full = 0, n_rd_empty = 0, n_simul_full = 0, n_simul_empty = 0, n_simul_mid = 0;
    integer n_full_cyc = 0, n_empty_cyc = 0, n_wrap = 0;
    integer max_occ = 0;
    integer seed = 1;

    task fail(input [8*64-1:0] msg);
        begin
            errors = errors + 1;
            $display("  [TB-CHECK FAIL] @%0t %0s", $time, msg);
        end
    endtask

    always @(posedge clk) begin
        if (!rst_n) begin
            ref_q.delete();
            exp_vld <= 1'b0;
        end else begin
            // (1) data of the read accepted in the previous cycle
            if (exp_vld) begin
                checks = checks + 1;
                if (rd_data !== exp_data) begin
                    errors = errors + 1;
                    $display("  [TB-CHECK FAIL] @%0t DATA MISMATCH: rd_data=%0h expected=%0h", $time, rd_data, exp_data);
                end
            end
            exp_vld <= 1'b0;

            // (2) status flags must agree with the model's occupancy
            checks = checks + 2;
            if (full  !== (ref_q.size() == DEPTH)) begin errors = errors + 1; $display("  [TB-CHECK FAIL] @%0t full=%b but model occupancy=%0d", $time, full, ref_q.size()); end
            if (empty !== (ref_q.size() == 0))     begin errors = errors + 1; $display("  [TB-CHECK FAIL] @%0t empty=%b but model occupancy=%0d", $time, empty, ref_q.size()); end

            // (3) accepted operations (acceptance rule = request && !full / !empty)
            if (rd_en && !empty) begin
                n_rd = n_rd + 1;
                if (ref_q.size() == 0) begin
                    errors = errors + 1;
                    $display("  [TB-CHECK FAIL] @%0t read accepted but model queue is empty", $time);
                end else begin
                    tmp = ref_q.pop_front();
                    exp_data <= tmp;
                    exp_vld  <= 1'b1;
                end
            end
            if (wr_en && !full) begin
                n_wr = n_wr + 1;
                ref_q.push_back(wr_data);
            end

            // (4) coverage-style statistics
            if (wr_en && full)  n_wr_full  = n_wr_full  + 1;
            if (rd_en && empty) n_rd_empty = n_rd_empty + 1;
            if (wr_en && rd_en && full)  n_simul_full  = n_simul_full  + 1;
            if (wr_en && rd_en && empty) n_simul_empty = n_simul_empty + 1;
            if (wr_en && rd_en && !full && !empty) n_simul_mid = n_simul_mid + 1;
            if (full)  n_full_cyc  = n_full_cyc  + 1;
            if (empty) n_empty_cyc = n_empty_cyc + 1;
            if (ref_q.size() > max_occ) max_occ = ref_q.size();
        end
    end

    // wrap counter: wr_ptr going 2*DEPTH-1 -> 0
    reg [31:0] wr_ptr_prev = 0;
    always @(posedge clk) begin
        if (rst_n && wr_ptr_prev == 2*DEPTH-1 && dut.wr_ptr == 0) n_wrap = n_wrap + 1;
        wr_ptr_prev <= dut.wr_ptr;
    end

    //--------------------------------------------------------------------------
    // 4-state twin of p_no_x_propagation (the concurrent version in
    // sva/fifo_props.sv cannot fire under 2-state Verilator).
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst_n) begin
            checks = checks + 1;
            if ((^{rd_data, full, empty}) === 1'bx) begin   // X/Z detect (Icarus $isunknown mis-handles concatenations)
                errors = errors + 1;
                $display("  [TB-CHECK FAIL] @%0t p_no_x_propagation (4-state twin): X/Z on rd_data/full/empty  rd_data=%b full=%b empty=%b", $time, rd_data, full, empty);
            end
        end
    end

    //--------------------------------------------------------------------------
    // Stimulus helpers (inputs change on the falling edge)
    //--------------------------------------------------------------------------
    function integer rnd100(input integer dummy);
        integer r;
        begin
            r = $random(seed);
            rnd100 = (r & 32'h7fffffff) % 100;
        end
    endfunction

    task drive(input w, input r, input [WIDTH-1:0] d);
        begin
            wr_en = w; rd_en = r; wr_data = d;
            @(negedge clk);
        end
    endtask

    task idle(input integer n);
        integer k;
        begin for (k = 0; k < n; k = k + 1) drive(0, 0, $random(seed)); end
    endtask

    task do_reset(input integer n);
        integer k;
        begin
            rst_n = 1'b0; wr_en = 0; rd_en = 0;
            for (k = 0; k < n; k = k + 1) @(negedge clk);
            rst_n = 1'b1;
        end
    endtask

    task fill;                     // write until full (exactly DEPTH accepted)
        integer k;
        begin for (k = 0; k < DEPTH; k = k + 1) drive(1, 0, $random(seed)); end
    endtask

    task drain;                    // read until empty
        integer k;
        begin for (k = 0; k < DEPTH; k = k + 1) drive(0, 1, 0); end
    endtask

    task rand_phase(input integer cycles, input integer pw, input integer pr);
        integer k;
        begin
            for (k = 0; k < cycles; k = k + 1)
                drive(rnd100(0) < pw, rnd100(0) < pr, $random(seed));
        end
    endtask

    task section(input [8*72-1:0] name);
        begin $display("---- %0s", name); end
    endtask

    integer e0, k2;

    //--------------------------------------------------------------------------
    // Test sequence
    //--------------------------------------------------------------------------
    initial begin
        if ($value$plusargs("seed=%d", seed)) ;
        $display("==== tb_sync_fifo : WIDTH=%0d DEPTH=%0d seed=%0d ====", WIDTH, DEPTH, seed);
`ifdef VCD
        $dumpfile("sim/sync_fifo.vcd"); $dumpvars(0, tb);
`endif
        @(negedge clk);
        do_reset(4);
        @(negedge clk);

        // T1 ------------------------------------------------------------------
        section("T1  state after reset: empty, not full, rd_data = 0");
        e0 = errors;
        checks = checks + 3;
        if (empty !== 1'b1 || full !== 1'b0 || rd_data !== {WIDTH{1'b0}}) fail("reset state wrong");
        idle(2);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T2 ------------------------------------------------------------------
        section("T2  fill to full, drain to empty, strict order");
        e0 = errors;
        fill();  drive(0, 0, 0);
        checks = checks + 1; if (full !== 1'b1) fail("not full after DEPTH writes");
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        checks = checks + 1; if (empty !== 1'b1) fail("not empty after drain");
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T3 ------------------------------------------------------------------
        section("T3  write attempts while full (P1): contents must be intact");
        e0 = errors;
        fill();
        for (k2 = 0; k2 < DEPTH + 3; k2 = k2 + 1) drive(1, 0, 8'hA0 + k2);   // all must be ignored
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T4 ------------------------------------------------------------------
        section("T4  read attempts while empty (P2): no spurious data / pointer move");
        e0 = errors;
        for (k2 = 0; k2 < 2*DEPTH; k2 = k2 + 1) drive(0, 1, 0);
        fill(); drain();                                    // FIFO must still work
        drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T5 ------------------------------------------------------------------
        section("T5  simultaneous wr+rd: when empty, at mid level, when full");
        e0 = errors;
        drive(1, 1, 8'h5A);                                  // empty: only the write is accepted
        drive(1, 1, 8'h5B);                                  // 1 entry: both accepted
        for (k2 = 0; k2 < DEPTH + 4; k2 = k2 + 1) drive(1, 0, $random(seed));
        for (k2 = 0; k2 < 6; k2 = k2 + 1) drive(1, 1, $random(seed));   // full: read only
        for (k2 = 0; k2 < 6; k2 = k2 + 1) drive(1, 1, $random(seed));   // steady state mid level
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T6 ------------------------------------------------------------------
        section("T6  pointer wraparound: many laps with offset occupancy");
        e0 = errors;
        for (k2 = 0; k2 < 5; k2 = k2 + 1) drive(1, 0, $random(seed));   // keep 5 resident
        for (k2 = 0; k2 < 6 * DEPTH; k2 = k2 + 1) drive(1, 1, $random(seed));
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s (wr_ptr wrapped %0d times)", (errors == e0) ? "PASS" : "FAIL", n_wrap);

        // T7 ------------------------------------------------------------------
        section("T7  constrained-random traffic, several write/read pressures");
        e0 = errors;
        rand_phase(2000, 90, 10);   // mostly writes  -> hits full
        rand_phase(2000, 10, 90);   // mostly reads   -> hits empty
        rand_phase(3000, 50, 50);   // balanced
        rand_phase(2000, 100, 100); // both always requested
        rand_phase(2000, 70, 30);
        rand_phase(2000, 30, 70);
        rand_phase(1000, 100, 0);   // saturate
        rand_phase(1000, 0, 100);   // starve
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // T8 ------------------------------------------------------------------
        section("T8  reset in the middle of traffic");
        e0 = errors;
        rand_phase(40, 80, 20);
        do_reset(3);
        @(negedge clk);
        checks = checks + 2;
        if (empty !== 1'b1 || full !== 1'b0) fail("not empty after mid-traffic reset");
        rand_phase(500, 60, 60);
        drain(); drive(0, 0, 0); drive(0, 0, 0);
        $display("     %s", (errors == e0) ? "PASS" : "FAIL");

        // final ---------------------------------------------------------------
        idle(3);
        checks = checks + 1;
        if (ref_q.size() != 0) fail("model queue not empty at end of test");

        $display("---- companion checker / coverage statistics");
        $display("     accepted writes / reads        : %0d / %0d", n_wr, n_rd);
        $display("     write attempts while full      : %0d", n_wr_full);
        $display("     read attempts while empty      : %0d", n_rd_empty);
        $display("     wr+rd same cycle  full/empty/mid: %0d / %0d / %0d", n_simul_full, n_simul_empty, n_simul_mid);
        $display("     cycles full / empty            : %0d / %0d", n_full_cyc, n_empty_cyc);
        $display("     wr_ptr wraparounds             : %0d", n_wrap);
        $display("     max occupancy reached          : %0d of %0d", max_occ, DEPTH);
        if (n_wr_full == 0 || n_rd_empty == 0 || n_simul_full == 0 || n_simul_empty == 0 ||
            n_simul_mid == 0 || n_wrap == 0 || max_occ != DEPTH) begin
            errors = errors + 1;
            $display("  [TB-CHECK FAIL] a coverage bin was never hit (vacuous run)");
        end
        $display("====================================================================");
        $display(" checks executed : %0d", checks);
        $display(" errors          : %0d", errors);
        if (errors == 0) $display(" RESULT: ALL TESTS PASSED");
        else             $display(" RESULT: FAILED");
        $display("====================================================================");
        $finish;
    end

    // watchdog
    initial begin
        #50_000_000;
        $display("  [TB-CHECK FAIL] watchdog timeout");
        $finish;
    end
endmodule
