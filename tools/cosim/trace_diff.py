#!/usr/bin/env python3
# trace_diff.py -- Claude-authored harness, NOT Swarneel's RTL.
#
# Diff an RTL retirement trace (proc_tb +trace=) against spike_proc's trace and
# name the first instruction where they part. Both files use the same format:
#   PPPPPPPP [xN VVVVVVVV [@AAAAAAAA]]
#
# Usage: trace_diff.py <rtl.trace> <spike.trace> [--elf prog.elf] [--context N]
# Exit 0 on an exact match, 1 on a divergence.
import argparse
import subprocess
import sys


def load(path):
    with open(path) as f:
        return [ln.strip() for ln in f if ln.strip()]


def disasm(elf):
    """pc -> 'insn  mnemonic operands' from objdump, or {} without an ELF.
    Static: self-modifying code shows the instruction as linked, not as run."""
    if not elf:
        return {}
    try:
        out = subprocess.run(["riscv64-elf-objdump", "-d", "-M", "no-aliases", elf],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return {}
    table = {}
    for ln in out.splitlines():
        parts = ln.split("\t")
        if len(parts) >= 3 and parts[0].strip().endswith(":"):
            try:
                pc = int(parts[0].strip()[:-1], 16)
            except ValueError:
                continue
            table[pc] = (parts[1].strip() + "  " + " ".join(p.strip() for p in parts[2:])).strip()
    return table


def show(line, dis):
    pc = int(line.split()[0], 16)
    return f"{line:<40} {dis.get(pc, '')}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rtl")
    ap.add_argument("spike")
    ap.add_argument("--elf")
    ap.add_argument("--context", type=int, default=6)
    a = ap.parse_args()

    rtl, ref = load(a.rtl), load(a.spike)
    dis = disasm(a.elf)

    n = min(len(rtl), len(ref))
    first = next((i for i in range(n) if rtl[i] != ref[i]), None)

    if first is None and len(rtl) == len(ref):
        print(f"MATCH: {len(rtl)} retired instructions identical")
        return 0

    if first is None:
        longer, name = (rtl, "RTL") if len(rtl) > len(ref) else (ref, "Spike")
        print(f"DIVERGE: traces agree for {n} instructions, then {name} continues "
              f"({len(rtl)} RTL vs {len(ref)} Spike). Next {name} line:")
        print("   ", show(longer[n], dis))
        return 1

    print(f"DIVERGE at retired instruction #{first} (0-based)\n")
    lo = max(0, first - a.context)
    print("  common history:")
    for i in range(lo, first):
        print("    ", show(rtl[i], dis))
    print("\n  RTL:  ", show(rtl[first], dis))
    print("  Spike:", show(ref[first], dis))
    print("\n  following (RTL | Spike):")
    for i in range(first + 1, min(first + 1 + a.context, n)):
        mark = "  " if rtl[i] == ref[i] else "!="
        print(f"  {mark} {rtl[i]:<36} | {ref[i]}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
