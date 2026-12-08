#!/usr/bin/env bash
# Configurations x seeds on both simulators.   scripts/regress.sh
set -u
cd "$(dirname "$0")/.."
fail=0
echo "== sync_fifo regression =="
for cfg in "8 16" "8 2" "8 4" "32 8" "16 64" "1 32"; do
  set -- $cfg; W=$1; D=$2
  for seed in 1 7 42; do
    out=$(scripts/run.sh all $seed $W $D 2>&1)
    nv=$(echo "$out" | grep -c "ALL TESTS PASSED")
    chk=$(echo "$out" | sed -n 's/.*checks executed : *//p' | head -1)
    if [ "$nv" -eq 2 ]; then printf "  PASS  WIDTH=%-3s DEPTH=%-3s seed=%-3s (verilator+SVA, icarus)  checks=%s\n" $W $D $seed "$chk"
    else printf "  FAIL  WIDTH=%s DEPTH=%s seed=%s\n" $W $D $seed; echo "$out" | grep -E "FAIL|Error" | head -3; fail=1; fi
  done
done
[ $fail -eq 0 ] && echo "== ALL CONFIGURATIONS PASSED ==" || echo "== FAILURES ABOVE =="
exit $fail
