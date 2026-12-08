#!/usr/bin/env bash
# Clean run of the real RTL.   scripts/run.sh [verilator|icarus|all] [seed] [WIDTH] [DEPTH]
#   verilator : 2-state, runs ALL SVA properties (P1-P4 + covers) + scoreboard
#   icarus    : 4-state, runs scoreboard + 4-state twin of p_no_x_propagation
set -u
cd "$(dirname "$0")/.."
mode=${1:-all}; seed=${2:-1}; W=${3:-8}; D=${4:-16}
mkdir -p sim
rc=0
VFLAGS="--binary --timing --assert -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-DECLFILENAME -Wno-INITIALDLY"

if [ "$mode" = verilator ] || [ "$mode" = all ]; then
  echo "##### Verilator (SVA on) #####"
  verilator $VFLAGS -GWIDTH=$W -GDEPTH=$D --top-module tb -Mdir sim/obj -o sim_v \
      rtl/sync_fifo.v sva/fifo_props.sv sva/fifo_bind.sv tb/tb_sync_fifo.sv >sim/verilator_build.log 2>&1 || { tail sim/verilator_build.log; exit 2; }
  ./sim/obj/sim_v +seed=$seed | tee sim/run_verilator.log
  [ "${PIPESTATUS[0]}" -eq 0 ] && grep -q "ALL TESTS PASSED" sim/run_verilator.log || rc=1
fi
if [ "$mode" = icarus ] || [ "$mode" = all ]; then
  echo "##### Icarus (4-state) #####"
  iverilog -g2012 -Ptb.WIDTH=$W -Ptb.DEPTH=$D -o sim/tb_icarus.vvp rtl/sync_fifo.v tb/tb_sync_fifo.sv || exit 2
  vvp sim/tb_icarus.vvp +seed=$seed | tee sim/run_icarus.log
  grep -q "ALL TESTS PASSED" sim/run_icarus.log || rc=1
fi
exit $rc
