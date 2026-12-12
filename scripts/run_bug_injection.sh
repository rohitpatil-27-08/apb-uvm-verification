#!/usr/bin/env bash
# Runs the directed testbench once per planted bug (see docs/spec.md section 7)
# and checks that each bug is detected.
# BUG_PSLVERR_IDLE is expected to pass here: only the SVA checks in the UVM
# testbench can see it (it happens while the bus is idle).
set -u
cd "$(dirname "$0")/.."
mkdir -p build

BUGS="BUG_RO_NO_ERR BUG_DATA3_ALIAS BUG_EXTRA_WAIT BUG_SCRATCH_RESET BUG_PSLVERR_IDLE BUG_UNALIGNED_OK"
SVA_ONLY="BUG_PSLVERR_IDLE"
status=0

printf "%-18s %-10s %s\n" "BUG" "RESULT" "DIRECTED TB SUMMARY"
for bug in $BUGS; do
  iverilog -g2012 -D"$bug" -o build/sim_bug rtl/apb_slave.sv tb/directed/tb_apb_slave.sv || exit 1
  summary=$(vvp -n build/sim_bug | grep "transfers=")
  errors=$(echo "$summary" | sed -n 's/.*errors=\([0-9]*\).*/\1/p')
  if [ "$bug" = "$SVA_ONLY" ]; then
    if [ "$errors" -eq 0 ]; then result="SVA-only"; else result="caught"; fi
  elif [ "$errors" -gt 0 ]; then
    result="caught"
  else
    result="MISSED"; status=1
  fi
  printf "%-18s %-10s %s\n" "$bug" "$result" "$summary"
done

if [ $status -eq 0 ]; then echo "Bug injection: all expected bugs detected"; else echo "Bug injection: a bug was MISSED"; fi
exit $status
