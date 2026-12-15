#!/usr/bin/env python3
"""Convert raw little-endian .bin images to Verilator .hex and Vivado .coe files."""
import argparse
import pathlib
import struct


def convert(bin_path: pathlib.Path, hex_path: pathlib.Path, coe_path: pathlib.Path, total_words: int):
    data = bin_path.read_bytes() if bin_path.exists() else b""
    pad = (4 - (len(data) % 4)) % 4
    data += b"\x00" * pad

    words = [struct.unpack_from("<I", data, i)[0] for i in range(0, len(data), 4)]
    if len(words) > total_words:
        raise ValueError(f"{bin_path} has {len(words)} words, exceeds limit {total_words}")

    # Trim trailing zeros for compact .coe while keeping full .hex if needed
    hex_lines = [f"{w:08x}" for w in words]
    if not hex_lines:
        hex_lines = ["00000000"]
    hex_path.parent.mkdir(parents=True, exist_ok=True)
    hex_path.write_text("\n".join(hex_lines) + "\n", encoding="utf-8")

    coe_lines = [
        "memory_initialization_radix=16;",
        "memory_initialization_vector=",
    ]
    for idx, w in enumerate(hex_lines):
        sep = ";" if idx == len(hex_lines) - 1 else ","
        coe_lines.append(f"{w}{sep}")
    coe_path.parent.mkdir(parents=True, exist_ok=True)
    coe_path.write_text("\n".join(coe_lines) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--bin", required=True, type=pathlib.Path)
    parser.add_argument("--hex", required=True, type=pathlib.Path)
    parser.add_argument("--coe", required=True, type=pathlib.Path)
    parser.add_argument("--words", required=True, type=int)
    args = parser.parse_args()
    convert(args.bin, args.hex, args.coe, args.words)


if __name__ == "__main__":
    main()
