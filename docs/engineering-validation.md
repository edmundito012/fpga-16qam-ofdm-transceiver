# Engineering validation and resource analysis

> This page documents archived reports and test data. Manual integrated XSim simulation after cleanup passed on 2026-12-17; the isolated Tcl flow and fresh synthesis/implementation are still pending. No physical-board or RF validation is claimed.

## Reproduced integrated XSim regression — 2026-12-17

**PASS (manual GUI flow, Vivado 2026.1).** The cleaned project was opened and simulation products regenerated for FIFO, FFT/IFFT and the two CORDIC IPs. The behavioral testbench executed with `run all` and stopped at 338.929488 µs simulated time.

- 43 OFDM frames, 172 pilots, 43 phase estimates; +0.35 rad channel rotation.
- 2,048 nibbles reconstructed into 1,024 bytes identical to IMAGE_ROM; 0/8,192 bit errors.
- One diagnostic pilot exceeded the ±24 tolerance (frame 14, maximum deviation 28); the byte assertions still passed.
- The independent-clock FIFO behavioral model does not model synchronizer delays; this is not physical CDC or board verification.

[Sanitized Vivado console excerpt](evidence/xsim-regression-2026-12-17.txt).

### Independently verified fresh CSV traces

The three files supplied from the new simulation were compared against the repository's original archived copies **byte for byte**; all three matched exactly. They remain at their canonical paths, avoiding duplicate datasets. The counts, frame/position indices and 0-bit-error result were independently checked against the reference HEX.

| Trace | Verified rows | SHA-256 (fresh and archived identical) |
|---|---:|---|
| [Recovered bytes](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/bytes_rx_cordic_ip_vivado.csv) | 1,024 | `38d478f67ef560942f706895f7167b9b7f2baf1c89f782cd554c5f12d0719f6b` |
| [Phase estimates Q16](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/fases_cordic_ip_035_vivado.csv) | 43 | `34aea5fe559c1f34501ac834d898bd11f27d0b7590958ec43490c7311feade1d` |
| [Corrected I/Q subcarriers](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/subportadoras_cordic_ip_035_vivado.csv) | 2,236 | `bf97d1c2e0387f563555d82ef7f1cef6c7f74a333e895304a2e28a360963e34f` |

The corrected stream contains 52 positions per frame (43 × 52 = 2,236), four pilot entries per frame (172 total) and 2,064 data entries including padding. Q16 phase estimates span 0.295532–0.436646 rad (mean 0.366841 rad). Bit-exact trace agreement establishes reproducibility of this simulated scenario, not general channel performance.

The isolated batch Tcl flow remains to be run end to end; fresh synthesis/routing and physical FPGA validation also remain pending.

## Reproduce from a fresh clone

1. Clone the private repository and use the exact Vivado 2026.1 version, with the original target device and applicable AMD IP licenses.
2. Run the portable static and data checks: `python scripts/check_project_files.py` and `python scripts/verify_evidence.py`.
3. From the repository root, run `vivado -mode batch -source scripts/run_vivado_regression.tcl`. This copies the integrated project into a unique sibling `ofdm-vivado-runs` directory, regenerates IP output products, starts behavioral simulation and checks the **fresh** output against the 1,024-byte HEX reference. The archived reference trace is removed only from the isolated copy first. A 0-error trace is necessary for PASS.
4. Save the console output and inspect the Vivado simulator log if a run fails. If the Tcl flow needs adaptation for a different version/IP license, record the change and re-run; do not overwrite archived evidence.
5. The standalone CSV verifier can also be run with plain Tcl: `tclsh scripts/run_vivado_regression.tcl --verify CSV_PATH HEX_PATH`.

### Vendor-independent VHDL

Install GHDL and Bash (Ubuntu or WSL), then run `bash scripts/run_ghdl_tests.sh`. The suite compiles only the selected pure-VHDL RTL and seven existing component testbenches. A new CP roundtrip test streams two frames through the actual TX insertion and RX removal blocks, checks 128 recovered samples, 160 intermediate samples, TLAST, output stability under backpressure, protocol flags, and a timeout. No FFT, FIFO or CORDIC vendor IP is loaded. These simulation checks are separate from the archived BER verification and the integrated Vivado flow.

## BER and constellation evidence

![MATLAB reference BER against AWGN SNR](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/t8_ber_matlab.png)

The plotted archived MATLAB reference uses 1/8192 as the display floor for zero-error points (logarithmic scale). The original CSVs contain the actual 0 values. The simulation includes +0.35 rad phase rotation. Archived byte traces yield the following comparison (same 8,192-bit payload per scenario):

| Target SNR (dB) | Measured SNR (dB), MATLAB | VHDL errors | MATLAB errors | VHDL BER (%) | MATLAB BER (%) |
|---:|---:|---:|---:|---:|---:|
| 5 | 4.94 | 1640 | 1633 | 20.0195 | 19.9341 |
| 10 | 9.89 | 774 | 771 | 9.4482 | 9.4116 |
| 15 | 14.80 | 208 | 210 | 2.5391 | 2.5635 |
| 20 | 19.95 | 15 | 14 | 0.1831 | 0.1709 |
| 25 | 24.47 | 0 | 0 | 0 | 0 |
| 30 | 28.93 | 0 | 0 | 0 | 0 |

Zero observed errors is not proof of zero underlying BER. Source: [MATLAB summary](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/t8_resumen_matlab.csv) and [VHDL byte traces](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/).

| After phase rotation | After VHDL CORDIC correction |
|---|---|
| ![Rotated constellation](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/constelacion_con_canal_035.png) | ![Recovered constellation](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/constelacion_cordic_035.png) |

These are the archived constellation images for the phase-correction experiment; the plotted CORDIC VHDL stage is not a new run of the official IP variant.

## FPGA resource usage

Target: xc7vx485tffg1157-1. Values from the archived Vivado 2026.1 reports for the integrated design.

| Resource | Synthesized | Routed | Available | Routed utilization |
|---|---:|---:|---:|---:|
| Slice LUTs | 6,959 | 6,571 | 303,600 | 2.16% |
| Slice registers | 9,585 | 9,612 | 607,200 | 1.58% |
| Block RAM tiles | 3 | 3 | 1,030 | 0.29% |
| DSPs | 20 | 20 | 2,800 | 0.71% |

Sources: [synthesis utilization](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/resultados/utilizacion_sintesis_final.rpt) · [routed utilization](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/resultados/utilizacion_implementacion_final.rpt).

## Timing

| Archived metric | Synthesized | Routed |
|---|---:|---:|
| Setup WNS (ns) | +0.667 | +0.194 |
| Setup TNS (ns) | 0.000 | 0.000 |
| Setup failing endpoints | 0 | 0 |
| Hold WHS (ns) | Not in synthesis summary | +0.042 |
| Hold THS (ns) | Not in synthesis summary | 0.000 |
| Pulse width WPWS (ns) | +1.425 | +1.425 |

Clock constraints: processing clock 4.717 ns (~212 MHz), ROM clock 17.857 ns (~56 MHz). These are **constrained frequencies**, not independently determined maximum frequency or measured hardware performance.

The routed report states that user-specified timing constraints are met. However, check_timing flags **2 input ports without input delay and 113 output ports without output delay**. This is not a complete board-interface timing sign-off. The report lists zero unconstrained internal endpoints. Add external I/O constraints only when the actual board/interface requirements are known.

Sources: [synthesis timing](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/resultados/timing_sintesis_final.rpt) · [routed timing](../PROYECTOS/Sistema_16QAM_OFDM_REGRESION/resultados/timing_implementacion_final.rpt).

## Remaining sign-off

- [x] Manual integrated XSim run with fresh trace, 43 frames and zero bit errors.
- [x] Compare all three newly generated CSVs against archived traces.
- [ ] Execute integrated Tcl runner from an isolated fresh clone.
- [ ] Independently re-run configurable CP, cyclic ROM and IFFT/FFT test projects.
- [ ] Fresh synthesis and routing; review timing and methodology reports.
- [ ] Complete external timing constraints for the selected board/interface.
- [ ] Confirm course material authorship and AMD IP terms before public release.
