#!/usr/bin/env python3
"""Compile & run ALL official RISC-V riscv-tests (rv32ui / rv32um) via Verilator + Spike DiffTest."""
import argparse
import pathlib
import subprocess
import sys

RV32UI_TESTS = [
    "add", "addi", "and", "andi", "auipc",
    "beq", "bge", "bgeu", "blt", "bltu", "bne",
    "jal", "jalr",
    "lb", "lbu", "lh", "lhu", "lui", "lw",
    "or", "ori",
    "sb", "sh", "sll", "slli", "slt", "slti", "sltiu", "sltu",
    "sra", "srai", "srl", "srli", "sub", "sw",
    "xor", "xori",
]

RV32UM_TESTS = [
    "div", "divu", "mul", "mulh", "mulhsu", "mulhu", "rem", "remu",
]


def run_cmd(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--suite", default="rv32ui", choices=["rv32ui", "rv32um", "all"])
    ap.add_argument("--filter", default="", help="Run single test by name (e.g. lw)")
    ap.add_argument("--isa", default="rv32i")
    args = ap.parse_args()

    root = pathlib.Path(__file__).resolve().parent.parent
    sw_dir = root / "sw"
    sim_dir = root / "sim"
    dut_bin = sim_dir / "build" / "Vjyd_core"
    upstream = sw_dir / "third_party" / "riscv-tests" / "isa"
    env_dir = sw_dir / "riscv_tests_env"
    macros_dir = upstream / "macros" / "scalar"
    link_ld = sw_dir / "common" / "link.ld"
    elf2mem = sw_dir / "scripts" / "elf2mem.py"
    difftest = sim_dir / "difftest_spike.py"
    out_root = sw_dir / "build" / "riscv_tests"
    out_root.mkdir(parents=True, exist_ok=True)

    if not dut_bin.exists():
        print(f"[ERROR] DUT binary not found: {dut_bin}. Run `make -C sim build` first.")
        return 1

    suites = []
    if args.suite in ("rv32ui", "all"):
        suites.append(("rv32ui", RV32UI_TESTS, "rv32i"))
    if args.suite in ("rv32um", "all"):
        suites.append(("rv32um", RV32UM_TESTS, "rv32im"))

    total = 0
    passed = 0
    failed = []
    total_retired = 0

    for suite_name, test_list, march in suites:
        print(f"============================================================")
        print(f"  Official RISC-V riscv-tests: {suite_name} ({len(test_list)} suites)")
        print(f"============================================================")
        for t in test_list:
            if args.filter and t != args.filter:
                continue
            total += 1
            src = upstream / suite_name / f"{t}.S"
            tdir = out_root / suite_name / t
            tdir.mkdir(parents=True, exist_ok=True)
            elf = tdir / f"{t}.elf"
            irom_bin = tdir / f"{t}_irom.bin"
            dram_bin = tdir / f"{t}_dram.bin"
            irom_hex = tdir / f"{t}_irom.hex"
            dram_hex = tdir / f"{t}_dram.hex"
            irom_coe = tdir / f"{t}_irom.coe"
            dram_coe = tdir / f"{t}_dram.coe"

            # 1. Compile official .S test
            gcc_cmd = [
                "riscv-none-elf-gcc",
                f"-march={march}", "-mabi=ilp32",
                "-nostdlib", "-nostartfiles", "-ffreestanding",
                "-I", str(env_dir),
                "-I", str(macros_dir),
                "-T", str(link_ld),
                str(src), "-o", str(elf),
            ]
            r = run_cmd(gcc_cmd)
            if r.returncode != 0:
                print(f"  {suite_name}/{t:<8s} : COMPILE FAIL\n{r.stderr}")
                failed.append(f"{suite_name}/{t}")
                continue

            # 2. Extract .text & .data into .hex/.coe
            r1 = run_cmd(["riscv-none-elf-objcopy", "-O", "binary", "-j", ".text", str(elf), str(irom_bin)])
            r2 = run_cmd(["riscv-none-elf-objcopy", "-O", "binary", "-j", ".data", str(elf), str(dram_bin)])
            if r1.returncode != 0 or r2.returncode != 0:
                print(f"  {suite_name}/{t:<8s} : OBJCOPY FAIL")
                failed.append(f"{suite_name}/{t}")
                continue

            run_cmd(["python3", str(elf2mem), "--bin", str(irom_bin), "--hex", str(irom_hex), "--coe", str(irom_coe), "--words", "16384"])
            run_cmd(["python3", str(elf2mem), "--bin", str(dram_bin), "--hex", str(dram_hex), "--coe", str(dram_coe), "--words", "65536"])

            # 3. Run Verilator + Spike 1:1 DiffTest
            dt_cmd = [
                "python3", str(difftest),
                "--dut", str(dut_bin),
                "--elf", str(elf),
                "--irom", str(irom_hex),
                "--dram", str(dram_hex),
                "--isa", args.isa if args.suite != "all" else march,
            ]
            dr = run_cmd(dt_cmd)
            if dr.returncode == 0:
                passed += 1
                # Extract retired count from output
                summary = [ln for ln in dr.stdout.splitlines() if "DIFFTEST PASS" in ln or "TB PASS" in ln]
                info = " | ".join(summary)
                print(f"  {suite_name}/{t:<8s} : PASS  ({info})")
            else:
                print(f"  {suite_name}/{t:<8s} : FAIL")
                print(dr.stdout)
                print(dr.stderr)
                failed.append(f"{suite_name}/{t}")

    print(f"============================================================")
    print(f"  OFFICIAL RISCV-TESTS RESULT: {passed}/{total} PASSED")
    print(f"============================================================")
    if failed:
        print("  FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
