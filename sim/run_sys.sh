#!/usr/bin/env bash
# sim/run_sys.sh frames [pad@from-to ...]   (pad in hex: 01 A 02 B 04 Select
# 08 Start 10 U 20 D 40 L 80 R). Synthesizes nes_sys, turns the netlist into
# C++ and runs it; pictures in build/sim. SKIP_SYN=1 reuses the netlist.
set -euo pipefail
export PATH=/c/msys64/ucrt64/bin:$PATH
ROOT=$(cd "$(dirname "$0")/.." && pwd); O=$ROOT/build/sim; mkdir -p "$O"; cd "$O"
if [ "${SKIP_SYN:-0}" = 0 ]; then
  bash "$ROOT/tools/build.sh" syn
  python "$ROOT/sim/netlist2cpp.py" "$ROOT/build/syn/impl/gwsynthesis/nes_sys.vg" nes_sys netlist.h
  { echo 'static const unsigned short pal[64]={'; grep -oE "15'h[0-9a-f]+" "$ROOT/src/board/nes_palette.v" | sed "s/15'h/0x/;s/$/,/"; echo '};'; } > pal.h
  g++ -O1 -I. -o sim_sys "$ROOT/sim/sim_sys.cpp"
fi
rm -f ./*.ppm
./sim_sys "$1" . "${@:2}"
for f in *.ppm; do ffmpeg -v error -y -i "$f" -vf scale=512:480:flags=neighbor "${f%.ppm}.png"; done
