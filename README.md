# FPGA 16-QAM OFDM Transceiver

[![Vendor-independent HDL tests](https://github.com/edmundito012/fpga-16qam-ofdm-transceiver/actions/workflows/hdl.yml/badge.svg)](https://github.com/edmundito012/fpga-16qam-ofdm-transceiver/actions/workflows/hdl.yml)

**Engineering case study:** [Results, BER and constellation plots, resource utilization, timing and reproduction guide](docs/engineering-validation.md).

**GHDL:** [8/8 vendor-independent testbenches passed](https://github.com/edmundito012/fpga-16qam-ofdm-transceiver/actions/runs/49926742926), including a new CP roundtrip test.


[![Repository verification](https://github.com/edmundito012/fpga-16qam-ofdm-transceiver/actions/workflows/verify.yml/badge.svg)](https://github.com/edmundito012/fpga-16qam-ofdm-transceiver/actions/workflows/verify.yml)

**Engineering validation status:**

| Check | Status |
|---|---|
| Static Vivado project paths | 7 projects, 346 explicit references checked |
| Archived BER evidence | Integrated trace and six AWGN scenarios recalculated |
| Continuous integration | [Verification workflow](.github/workflows/verify.yml) |
| Manual integrated Vivado/XSim regression (2026-12-17) | PASS: 1,024/1,024 bytes, 0/8,192 bit errors |
| Fresh XSim CSV traces | All 3 match archived traces exactly (SHA-256 verified) |
| Automated isolated Tcl regression | Not yet run end-to-end |
| Physical FPGA / RF validation | Not demonstrated |


**VHDL · Vivado · MATLAB · Digital Communications · FPGA Design**

An academic digital baseband communications project by **Edmundo Albarracín** (University of Alcalá, 2026). The system models an end-to-end image transmission chain using 16-QAM and OFDM, including a transmitter, receiver, pilot-assisted phase estimation, phase correction and bit-error-rate analysis.

## Architecture

```mermaid
flowchart TD
    A["32 × 32 grayscale image / ROM"] --> B["Dual-clock FIFO"]
    B --> C["Bytes to nibbles / Gray 16-QAM mapper"]
    C --> D["OFDM framing: 48 data + 4 pilots + 12 nulls"]
    D --> E["64-point IFFT"]
    E --> F["Cyclic prefix insertion"]
    F --> G["Simulated channel"]
    G --> H["CP removal / 64-point FFT"]
    H --> I["Subcarrier extraction / pilot phase estimation"]
    I --> J["CORDIC phase correction"]
    J --> K["16-QAM demapping / bytes"]
    K --> L["Reconstructed image / BER"]
```

- Payload: 1,024 bytes (8,192 bits) in 43 OFDM frames.
- Integrated cyclic prefix: 16 samples; 8- and 16-sample configurations tested separately in a modular testbench.
- AMD/Xilinx IP configurations for FIFO, FFT/IFFT and CORDIC; no generated IP implementation files are bundled.
- Testbenches for subsystem and integrated verification, with MATLAB analysis scripts.

## Simulation evidence

![Original and recovered images at 5 and 20 dB](results/rx/RX_comparacion_05_20dB.png)

The table is calculated directly from the archived CSV byte traces and reference HEX file. The AWGN tests include a simulated phase offset of +0.35 rad.

| Scenario | Incorrect bits / 8,192 | BER (%) | Different pixels |
|---|---:|---:|---:|
| Integrated reference trace | 0 | 0 | 0 |
| AWGN, 5 dB | 1,640 | 20.019531 | 855 |
| AWGN, 10 dB | 774 | 9.448242 | 569 |
| AWGN, 15 dB | 208 | 2.539062 | 177 |
| AWGN, 20 dB | 15 | 0.183105 | 13 |
| AWGN, 25 dB | 0 | 0 | 0 |
| AWGN, 30 dB | 0 | 0 | 0 |

Zero observed errors in a finite 8,192-bit test does not establish a true channel BER of zero.

![Integrated regression evidence](docs/images/REGRESION_01_BER_CERO.png)

The table above summarizes archived simulation data. On 2026-12-17 the integrated design was also reopened in Vivado 2026.1, the five IP simulation targets regenerated, and the behavioral testbench rerun manually. XSim reported 43 frames, 172 pilots, 43 phase estimates and 1,024 identical bytes (0 erroneous bits out of 8,192) for the +0.35 rad phase channel. [Sanitized console evidence](docs/evidence/xsim-regression-2026-12-17.txt). One pilot exceeded the diagnostic tolerance; the byte checks passed. All three fresh CSV files (1,024 bytes, 43 phase estimates and 2,236 corrected I/Q records) match the archived copies byte for byte; the recovered bytes were independently compared against the HEX reference. [Detailed trace verification and SHA-256 hashes](docs/engineering-validation.md#independently-verified-fresh-csv-traces). The isolated batch Tcl flow and physical FPGA/RF validation remain pending.

## Repository layout

| Path | Contents |
|---|---|
| `PROYECTOS/Sistema_16QAM_OFDM_REGRESION/` | Main integrated project, RTL, testbenches, constraints, IP settings, MATLAB, results |
| `PROYECTOS/OFDM_TX/` and `PROYECTOS/OFDM_RX/` | Separate transmitter and receiver projects |
| `PROYECTOS/Sistema_16QAM_OFDM_T5/` | IFFT–FFT loopback project |
| `PROYECTOS/OFDM_TX_ROM_CICLICA/`, `PRUEBA_ROM_CICLICA/` | Cyclic ROM test variants |
| `PROYECTOS/PRUEBA_CP_CONFIGURABLE/` | Configurable cyclic-prefix test |
| `results/` | Selected simulation data and image evidence |
| `docs/` | Screenshots and cleanup notes |
| `scripts/` | Lightweight static project and archived-evidence verification |

The original project names and relative directory structure are retained to preserve cross-project references. Some RTL copies belong to separate project snapshots and may differ; the regression project is the primary entry point.

## Verify the archived results (Python 3.9+)

From the repository root:

```bash
python scripts/check_project_files.py
python scripts/verify_evidence.py
```

These checks require no third-party packages. They verify explicit XPR source references and recalculate bit errors, but do not compile HDL.

## Reproduce the FPGA simulation

Requirements: Vivado 2026.1 (original project version), support for the target part (`xc7vx485tffg1157-1` for the integrated regression), and the applicable AMD IP licenses. MATLAB is optional for analysis.

1. Extract/clone the repository to a new directory.
2. Open [the integrated regression XPR](PROYECTOS/Sistema_16QAM_OFDM_REGRESION/Sistema_16QAM_OFDM.xpr) in Vivado.
3. Check source files and IP status. Regenerate IP output products if needed. Reset any stale synthesis or implementation runs before rebuilding.
4. Select `tb_rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top` as simulation top. Launch behavioral simulation and run to completion. The original trace recovered 1,024 bytes without bit errors.
5. The cleaned testbench file paths are relative to the simulator working directory, normally the project's `.sim/sim_1/behav/xsim/` directory. For the AWGN testbench, stage the desired `t8_awgn_XX.csv` there and set the matching `C_SNR` constant before simulation. Keep generated output separate from archived result CSVs. If a data file is not found, confirm the simulator's working directory and adjust the staging location.
6. For MATLAB, open the relevant project's `matlab/` directory. Scripts with original hardcoded project roots now derive those roots from their own file location. Copy fresh simulation output to the project root only in a working copy before analysis.

The modular CP, ROM and T5 projects should also be rerun independently from a clean extraction. See [cleanup notes](docs/cleanup.md).

## Scope and academic provenance

This is an academic course project. The explicit instructor starter and historical starter copies, original full academic report, generated vendor files, logs, backups and machine-specific helper scripts are not distributed in this candidate repository. Other files may incorporate adapted course material or depend on proprietary AMD IP. Review source authorship, course publication rules, screenshots and IP licensing before making a repository public. No open-source license is asserted here.

## Resumen en español

Transceptor digital de banda base basado en 16-QAM y OFDM, diseñado en VHDL y simulado con Vivado. Incluye procesamiento de imágenes, mapeo Gray, FFT/IFFT, inserción y eliminación de prefijo cíclico, estimación de fase por pilotos y corrección CORDIC. Los resultados archivados muestran la recuperación íntegra de 1.024 bytes en la prueba de referencia y permiten estudiar el BER frente al ruido.

**Autor:** Edmundo Albarracín · [GitHub](https://github.com/edmundito012) · [LinkedIn](https://www.linkedin.com/in/edmundo-albarracin/)
