#!/usr/bin/env bash
# Open-source simulator checks: no generated AMD/Xilinx IP is compiled.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project="$root/PROYECTOS/Sistema_16QAM_OFDM_REGRESION"
command -v ghdl >/dev/null || { echo "GHDL is required." >&2; exit 1; }
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
modules=(bytes_to_nibbles qam16_mapper qam16_demapper nibbles_to_bytes ofdm_frame_builder ofdm_cp_inserter ofdm_cp_remover ofdm_subcarrier_extractor)
tests=(tb_bytes_to_nibbles tb_qam16_mapper tb_qam16_demapper_bytes tb_ofdm_frame_builder tb_ofdm_cp_inserter tb_ofdm_cp_remover tb_ofdm_subcarrier_extractor)
for module in "${modules[@]}"; do
  ghdl -a --std=08 "$project/rtl/$module.vhd"
done
for test in "${tests[@]}"; do
  ghdl -a --std=08 "$project/tb/$test.vhd"
  ghdl -e --std=08 "$test"
  timeout 60s ghdl -r --std=08 "$test" --assert-level=error 2>&1 | tee "$test.log"
  grep -q SUPERADO "$test.log"
  echo "PASS: $test"
done
ghdl -a --std=08 "$root/tests/tb_cp_roundtrip.vhd"
ghdl -e --std=08 tb_cp_roundtrip
timeout 60s ghdl -r --std=08 tb_cp_roundtrip --assert-level=error 2>&1 | tee tb_cp_roundtrip.log
grep -q SUPERADO tb_cp_roundtrip.log
echo "PASS: $((${#tests[@]} + 1)) vendor-independent VHDL testbenches"
