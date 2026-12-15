#!/bin/zsh
# Measures CPU and memory of Prism vs the two reference apps on this Mac.
# Each app runs alone (Razer apps fight over the USB devices), settles, then is sampled once a second.
#   CPU = mean of `top` samples, summed over all of the app's processes (Electron has several).
#   RAM = physical footprint (what Activity Monitor calls "Memory"), summed over all processes.
# usage: Tools/bench.sh [seconds]       results go to stdout as Markdown table rows
set -u
SECS=${1:-30}
SETTLE=12
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PRISM="$ROOT/build/Prism.app"
RAZER="/Applications/Razer macOS.app"
SCROLL="/Applications/Scroll Reverser.app"
TMP=$(mktemp -d)

pids_of() { pgrep -f "$1" | tr '\n' ' '; }

measure() { # label pattern
  local label=$1 pat=$2
  sleep $SETTLE
  local pids=($(pids_of "$pat"))
  if (( ${#pids} == 0 )); then echo "| $label | not running | | |"; return; fi
  local args=(); for p in $pids; do args+=(-pid $p); done
  # top prints one block per sample; sum %CPU per block, drop the first (it has no delta), average the rest.
  local cpu=$(top -l $((SECS + 1)) -s 1 -stats pid,cpu $args 2>/dev/null | awk -v n=${#pids} '
    /^PID/ {blk++; next}
    blk>1 && $1 ~ /^[0-9]+$/ {sum[blk]+=$2}
    END {t=0; c=0; for (b in sum) {t+=sum[b]; c++}; if (c==0) c=1; printf "%.1f", t/c}')
  local mem=0
  for p in $pids; do
    local m=$(footprint $p 2>/dev/null | awk '/phys_footprint:/ {v=$2; u=$3; if (u=="KB") v/=1024; if (u=="GB") v*=1024; print v; exit}')
    mem=$(echo "$mem + ${m:-0}" | bc)
  done
  printf "| %s | %s %% | %.0f MB | %d |\n" "$label" "$cpu" "$mem" ${#pids}
}

quit_all() {
  osascript -e 'quit app "Prism"' -e 'quit app "Razer macOS"' -e 'quit app "Scroll Reverser"' >/dev/null 2>&1
  sleep 3
  pkill -x Prism 2>/dev/null; true
}

cfg() { # name json-effect-layers lightingOn
  cat > "$TMP/$1.json" <<EOF
{"effects":[{"id":"00000000-0000-0000-0000-000000000001","name":"bench","layers":$2}],
 "activeEffect":"00000000-0000-0000-0000-000000000001","lightingOn":$3,"fps":30,"brightness":1,
 "devices":{},"scroll":{"mouseVertical":true,"mouseHorizontal":false,"trackpadVertical":false,"trackpadHorizontal":false}}
EOF
  echo "$TMP/$1.json"
}
L='"id":"00000000-0000-0000-0000-00000000000A","enabled":true,"speed":1,"angle":0,"size":1,"opacity":1,"blend":"normal","masks":{},"paint":{}'
STATIC=$(cfg static "[{$L,\"kind\":\"solid\",\"colors\":[{\"r\":0,\"g\":255,\"b\":60}],\"rainbow\":false}]" true)
WAVE=$(cfg wave "[{$L,\"kind\":\"wave\",\"colors\":[{\"r\":0,\"g\":230,\"b\":255}],\"rainbow\":true}]" true)
FIRE=$(cfg fire "[{$L,\"kind\":\"fire\",\"colors\":[{\"r\":0,\"g\":0,\"b\":0},{\"r\":255,\"g\":0,\"b\":0},{\"r\":255,\"g\":110,\"b\":0},{\"r\":255,\"g\":220,\"b\":0}],\"rainbow\":false}]" true)
OFF=$(cfg off "[{$L,\"kind\":\"solid\",\"colors\":[{\"r\":0,\"g\":0,\"b\":0}],\"rainbow\":false}]" false)

run_prism() { # label config [--studio]
  quit_all
  PRISM_CONFIG=$2 "$PRISM/Contents/MacOS/Prism" ${3:-} >/dev/null 2>&1 &
  measure "$1" "$PRISM/Contents/MacOS/Prism"
}

echo "| App / state | CPU | RAM | processes |"
echo "|---|---|---|---|"
run_prism "Prism: static colour (firmware)" $STATIC
run_prism "Prism: rainbow wave (firmware)" $WAVE
run_prism "Prism: fire, streamed 30 fps (custom effect)" $FIRE
run_prism "Prism: fire + Studio window open" $FIRE --studio
run_prism "Prism: lighting off, scroll reversal only" $OFF
quit_all
open -g "$RAZER"; measure "Razer macOS 0.4.10 (Electron), saved state, window closed" "Razer macOS.app/Contents"
quit_all
open -g "$SCROLL"; measure "Scroll Reverser 2.1.1, idle" "Scroll Reverser.app/Contents"
quit_all
rm -rf "$TMP"
