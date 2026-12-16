#!/usr/bin/env python3
"""Validate stored simulation byte traces without Vivado or MATLAB."""
import csv
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "PROYECTOS" / "Sistema_16QAM_OFDM_REGRESION"
reference = [int(value, 16) for value in (PROJECT / "matlab/imagen_32x32.hex").read_text().split()]
assert len(reference) == 1024 and all(0 <= value <= 255 for value in reference)

def verify(path, expected_errors):
    with path.open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    assert len(rows) == len(reference), path
    observed = 0
    pixels = 0
    for i, (row, original) in enumerate(zip(rows, reference)):
        assert int(row["Indice"]) == i, (path, i)
        if "Esperado" in row:
            assert int(row["Esperado"]) == original, (path, i)
        received = int(row["Recibido"] if "Recibido" in row else row["Byte"])
        assert 0 <= received <= 255, (path, i)
        errors = bin(original ^ received).count("1")
        if "Bits_errados" in row:
            assert int(row["Bits_errados"]) == errors, (path, i)
        observed += errors
        pixels += original != received
    assert observed == expected_errors, (path, observed, expected_errors)
    print(f"{path.name}: {observed}/{len(reference)*8} bits; BER={100*observed/(len(reference)*8):.6f}%; {pixels} differing pixels")

verify(PROJECT / "bytes_rx_cordic_ip_vivado.csv", 0)
for snr, expected in [(5, 1640), (10, 774), (15, 208), (20, 15), (25, 0), (30, 0)]:
    verify(PROJECT / f"t8_bytes_cordic_ip_{snr:02d}.csv", expected)
for snr, expected in [(5, 1640), (20, 15)]:
    verify(ROOT / "results/rx" / f"t8_bytes_cordic_ip_{snr:02d}.csv", expected)
print("All stored byte traces verified. This is not a new RTL simulation.")
