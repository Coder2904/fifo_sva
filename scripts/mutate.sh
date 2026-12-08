#!/usr/bin/env bash
# Mutation proof: each mutant is a ONE-LINE edit of a COPY of rtl/sync_fifo.v
# (the real file is never touched).  Each mutant must be caught; the log shows
# WHICH check caught it (an SVA property, or the companion data checker).
#   scripts/mutate.sh            -> sim/mutation.log (+ per-mutant raw output in sim/mutants/)
set -u
cd "$(dirname "$0")/.."
OUT=sim/mutants; rm -rf $OUT; mkdir -p $OUT
VFLAGS="--binary --timing --assert -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-DECLFILENAME -Wno-INITIALDLY"
killed=0; total=0

#  id | tool | sed expression | description
MUTANTS=(
"M1|v|s/wire do_wr = wr_en \&\& !full;/wire do_wr = wr_en;/|full-check removed: write allowed to proceed when full"
"M2|v|s/wire do_rd = rd_en \&\& !empty;/wire do_rd = rd_en;/|empty-check removed: read allowed to proceed when empty"
"M3|v|s/assign full  = (wr_ptr\[AW\] != rd_ptr\[AW\]) \&\& /assign full  = /|full ignores wrap bit (full asserted together with empty)"
"M4|v|s/reg \[AW:0\]       wr_ptr, rd_ptr;/reg [AW+1:0]     wr_ptr, rd_ptr;/|pointers 1 bit too wide, never wrap at 2*DEPTH"
"M5|v|s/if (do_wr) mem\[/if (wr_en) mem[/|memory write not guarded by full (pointer is): oldest word corrupted"
"M6|v|s/if (do_rd) rd_data <= /if (rd_en) rd_data <= /|rd_data loaded on read-while-empty (spurious value, pointer still guarded)"
"M7|v|s/rd_data <= mem\[rd_ptr\[AW-1:0\]\]/rd_data <= mem[wr_ptr[AW-1:0]-1'b1]/|LIFO instead of FIFO order (only the companion checker can see this)"
"M8|i|s/rd_data <= 0;//|rd_data not reset: X on rd_data after reset (4-state simulator)"
)

printf "%-4s %-72s %s\n" ID MUTATION "CAUGHT BY"
printf "%s\n" "--------------------------------------------------------------------------------------------------------------"
for m in "${MUTANTS[@]}"; do
  IFS='|' read -r id tool sedx desc <<<"$m"
  total=$((total+1))
  d=$OUT/$id; mkdir -p $d
  sed "$sedx" rtl/sync_fifo.v > $d/sync_fifo.v
  if cmp -s rtl/sync_fifo.v $d/sync_fifo.v; then echo "$id: sed did not change the RTL"; exit 3; fi
  diff rtl/sync_fifo.v $d/sync_fifo.v | grep '^[<>]' > $d/diff.txt
  if [ "$tool" = v ]; then
    verilator $VFLAGS --top-module tb -Mdir $d/obj -o sim_v $d/sync_fifo.v sva/fifo_props.sv sva/fifo_bind.sv tb/tb_sync_fifo.sv >$d/build.log 2>&1 || { echo "$id build failed"; tail $d/build.log; exit 2; }
    bash -c "./$d/obj/sim_v >$d/run.log 2>&1" 2>/dev/null
  else
    iverilog -g2012 -o $d/t.vvp $d/sync_fifo.v tb/tb_sync_fifo.sv >$d/build.log 2>&1 || { echo "$id build failed"; cat $d/build.log; exit 2; }
    vvp $d/t.vvp >$d/run.log 2>&1
  fi
  who=$(grep -o 'a_p_[a-z_]*' $d/run.log | head -1 | sed 's/^a_//')
  [ -z "$who" ] && who=$(grep -o 'p_no_x_propagation (4-state twin)' $d/run.log | head -1)
  [ -z "$who" ] && grep -q 'TB-CHECK FAIL' $d/run.log && who="companion data checker (scoreboard)"
  extra=""
  # also note if the scoreboard fired too
  if grep -q 'TB-CHECK FAIL' $d/run.log && [ "$who" != "companion data checker (scoreboard)" ]; then extra=" (+ scoreboard)"; fi
  if [ -n "$who" ]; then killed=$((killed+1)); printf "%-4s %-72s %s%s\n" "$id" "$desc" "$who" "$extra";
  else printf "%-4s %-72s %s\n" "$id" "$desc" "** SURVIVED **"; fi
done
printf "%s\n" "--------------------------------------------------------------------------------------------------------------"
echo "mutants: $total   caught: $killed   survived: $((total-killed))"
[ $killed -eq $total ]
