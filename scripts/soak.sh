#!/bin/bash
# Run after launching the updated release. Does not launch or modify the app.
set -eu
hours=${1:-24}
case "$hours" in 24|48|72) ;; *) echo 'Usage: bash scripts/soak.sh [24|48|72]' >&2; exit 2 ;; esac
umask 077
out=$(mktemp "${TMPDIR:-/tmp}/neighbor-soak.XXXXXX")
echo "Recording performance logs for ${hours}h in $out (Ctrl-C to stop)."
/usr/bin/log stream --style compact --timeout "${hours}h" --predicate 'subsystem == "dev.local.YabaiNeighborBar" AND category == "performance"' > "$out"
awk '
/footprintKiB=/ {
  n++
  for(i=1;i<=NF;i++) {
    split($i,a,"="); k=a[1]; v=a[2]+0
    if (k=="footprintKiB" && n==1) first=v
    if (k=="footprintKiB") last=v
    if (v>peak[k]) peak[k]=v
    sum[k]+=v
  }
}
/Main queue unresponsive/ { stalls++ }
END {
  if (!n) { print "No samples. Check that the updated app is running."; exit 1 }
  printf "samples=%d footprintDeltaKiB=%d peakFD=%d peakCPU=%.3f%% failures=%d timeouts=%d stalls=%d\n", n,last-first,peak["fd"],peak["cpuPct"],sum["failures"],sum["timeouts"],stalls
}' "$out"
