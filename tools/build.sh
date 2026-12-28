#!/usr/bin/env bash
# tools/build.sh [pnr|syn]   Gowin command-line build into build/<mode>
#   pnr  full build, bitstream build/pnr/impl/pnr/nes_top.fs
#   syn  nes_sys netlist only (for sim/run_sys.sh)
set -euo pipefail
GW_SH=${GW_SH:-/c/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe}
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=$(cd "$ROOT" && pwd -W); MODE=${1:-pnr}
OUT=$ROOT/build/$MODE; mkdir -p "$OUT"; cd "$OUT"
{
  echo "set_device GW1NR-LV9QN88PC6/I5 -device_version C"
  for f in "$W"/src/nes/*.v; do echo "add_file -type verilog {$f}"; done
  for f in nes_sys nes2hdmi hdmi_audio nes_palette; do echo "add_file -type verilog {$W/src/board/$f.v}"; done
  echo "set_option -verilog_std sysv2017"
  echo "set_option -include_path {$W/src/board}"
  if [ "$MODE" = pnr ]; then
    echo "add_file -type verilog {$W/src/board/nes_top.v}"
    echo "add_file -type verilog {$W/src/board/genesis_pad.v}"
    for f in "$W"/src/board/hdmi/*.vhd "$W"/src/memory/*.vhd; do echo "add_file -type vhdl {$f}"; done
    echo "add_file -type cst {$W/src/board/nes_tn9k.cst}"
    echo "add_file -type sdc {$W/src/board/nes_tn9k.sdc}"
    echo "set_option -top_module nes_top"
    echo "set_option -output_base_name nes_top"
    echo "set_option -use_sspi_as_gpio 1"
    echo "set_option -use_mspi_as_gpio 1"
    echo "set_option -timing_driven 1"
    echo "run all"
  else
    echo "set_option -top_module nes_sys"
    echo "set_option -output_base_name nes_sys"
    echo "set_option -disable_io_insertion 1"
    echo "run syn"
  fi
} > b.tcl
"$GW_SH" b.tcl > out.log 2>&1 || true
grep -E 'ERROR' out.log || true
tail -1 out.log
if [ -f impl/pnr/nes_top.rpt.txt ]; then
  grep -E '^ +(Logic|Register|BSRAM|CLS|rPLL) ' impl/pnr/nes_top.rpt.txt || true
fi
