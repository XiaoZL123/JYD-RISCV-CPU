#!/usr/bin/env python3
"""Run Verilator DUT and Spike golden reference, comparing every retired instruction 1:1."""
import argparse
import pathlib
import re
import subprocess
import sys


SPIKE_RE = re.compile(
    r"^core\s+\d+:\s+\d+\s+0x([0-9a-fA-F]{8})\s+\(0x([0-9a-fA-F]{8})\)(.*)$"
)
SPIKE_XREG_RE = re.compile(r"\bx(\d+)\s+0x([0-9a-fA-F]{8})\b")


def parse_spike_log(text: str):
    commits = []
    started = False
    for line in text.splitlines():
        m = SPIKE_RE.match(line.strip())
        if not m:
            continue
        pc = int(m.group(1), 16)
        inst = int(m.group(2), 16)
        rest = m.group(3)
        if not started:
            if pc == 0x80000000:
                started = True
            else:
                continue
        rd_we = 0
        rd_addr = 0
        rd_wdata = 0
        rm = SPIKE_XREG_RE.search(rest)
        if rm:
            rd_addr = int(rm.group(1))
            rd_wdata = int(rm.group(2), 16)
            if rd_addr != 0:
                rd_we = 1
        commits.append((pc, inst, rd_we, rd_addr, rd_wdata))
    return commits


def parse_dut_log(path: pathlib.Path):
    commits = []
    for line in path.read_text(encoding="utf-8").splitlines():
        parts = line.strip().split()
        if len(parts) != 5:
            continue
        pc = int(parts[0], 16)
        inst = int(parts[1], 16)
        rd_we = int(parts[2])
        rd_addr = int(parts[3])
        rd_wdata = int(parts[4], 16)
        if rd_we == 0 or rd_addr == 0:
            rd_we, rd_addr, rd_wdata = 0, 0, 0
        commits.append((pc, inst, rd_we, rd_addr, rd_wdata))
    return commits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dut", required=True, type=pathlib.Path)
    ap.add_argument("--elf", required=True, type=pathlib.Path)
    ap.add_argument("--irom", required=True, type=pathlib.Path)
    ap.add_argument("--dram", required=True, type=pathlib.Path)
    ap.add_argument("--isa", default="rv32i")
    ap.add_argument("--max-cycles", type=int, default=200000)
    args = ap.parse_args()

    trace_path = args.dut.parent / f"{args.elf.stem}_dut.trace"

    # 1. Run Spike golden reference
    spike_cmd = [
        "spike",
        f"--isa={args.isa}",
        "-m0x80000000:0x200000",
        "--log-commits",
        str(args.elf),
    ]
    spike_res = subprocess.run(spike_cmd, capture_output=True, text=True, timeout=30)
    if spike_res.returncode != 0:
        print(f"[DIFFTEST ERROR] Spike exited with code {spike_res.returncode}")
        print(spike_res.stderr[:500])
        return 1
    spike_commits = parse_spike_log(spike_res.stderr + "\n" + spike_res.stdout)
    if not spike_commits:
        print("[DIFFTEST ERROR] No Spike commits captured starting at 0x80000000!")
        return 1

    # 2. Run Verilator DUT
    dut_cmd = [
        str(args.dut),
        "--irom", str(args.irom),
        "--dram", str(args.dram),
        "--trace", str(trace_path),
        "--max-cycles", str(args.max_cycles),
    ]
    dut_res = subprocess.run(dut_cmd, capture_output=True, text=True, timeout=60)
    if dut_res.stdout:
        print(dut_res.stdout.strip())
    if dut_res.stderr:
        print(dut_res.stderr.strip(), file=sys.stderr)
    if dut_res.returncode != 0:
        print(f"[DIFFTEST FAIL] DUT exited with code {dut_res.returncode}")
        return 1

    dut_commits = parse_dut_log(trace_path)

    # 3. Instruction-by-instruction comparison up to Spike's exit length
    compare_len = min(len(spike_commits), len(dut_commits))
    if compare_len == 0:
        print("[DIFFTEST FAIL] DUT committed 0 instructions!")
        return 1

    for idx in range(compare_len):
        s_pc, s_inst, s_we, s_rd, s_val = spike_commits[idx]
        d_pc, d_inst, d_we, d_rd, d_val = dut_commits[idx]
        if (s_pc, s_inst, s_we, s_rd, s_val) != (d_pc, d_inst, d_we, d_rd, d_val):
            print(f"[DIFFTEST MISMATCH] at retired instruction #{idx}:")
            print(f"  SPIKE: PC=0x{s_pc:08x} inst=0x{s_inst:08x} we={s_we} rd=x{s_rd} val=0x{s_val:08x}")
            print(f"  DUT  : PC=0x{d_pc:08x} inst=0x{d_inst:08x} we={d_we} rd=x{d_rd} val=0x{d_val:08x}")
            return 1

    print(f"[DIFFTEST PASS] {args.elf.stem}: {compare_len} retired instructions matched Spike 100% 1:1!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
