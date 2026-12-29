#!/bin/bash
# Runs a command. If it fails, its errors also appear on the run's summary page.
log=$(mktemp)
"$@" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
if [ "$code" -ne 0 ]; then
  errors=$(grep -E 'error:|Failing tests|^	.*\(\)$' "$log" | sort -u | head -n 60 | cut -c1-500)
  [ -n "$errors" ] || errors=$(tail -n 40 "$log" | cut -c1-500)
  errors=${errors//'%'/'%25'}
  echo "::error title=$1 failed::${errors//$'\n'/%0A}"
fi
exit "$code"
