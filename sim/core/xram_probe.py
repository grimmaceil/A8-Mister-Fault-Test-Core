#!/usr/bin/env python3
"""The extra banks and the MMU in the whole core (v0.6): a probe program of our own bytes and its verdict.

    python sim/core/xram_probe.py make DIR         writes DIR/probe-os.rom and DIR/blank.car
    python sim/core/xram_probe.py check RUN CASE   RUN: a run_core.py run's --out folder; CASE: a name below

The run, on the 130XE setup, from the reset, 0.002 s, with one Faults-page pick or .flt file:

    python sim/core/run_core.py run --lean --out RUN --machine xe --os DIR/probe-os.rom --car DIR/blank.car
        --t0 reset --seconds 0.002 --reads 0x4000-0x50FF [--ramfault F --bank x1|xall --dbit N | --fault NAME | --flt FILE]

probe-os.rom is 16K in the OS ROM's place, no byte of anyone's ROM: from RESET it makes port B all outputs,
writes each of the 130XE's four banks its own port B byte at $4000 ($E3 $E7 $EB $EF) and $01 to main RAM, and
reads the five back; writes $22 to $5000 and reads it with the self-test asked in ($7F) and out ($FF); then,
from page 6, asks the OS out ($FE), writes $3C to $E010, reads it, keeps it at $4002, asks the OS in and reads
$4002. The ROM has $A5 at the self-test's first byte and $C3 at $E010. So the run's reads.txt has eight reads,
each the bus byte and the byte the CPU got through fault_inject; CASES has what each must be.
Not seen by this program: BASIC (the bench always has a cartridge at $A000) and ANTIC's own bank line (no
display): those two picks must read as "none" here. tb_fault_inject and tb_decoder_incog have them.
"""
import sys
from pathlib import Path

ORG = 0xE100
GOOD = [(0xE3, 0xE3), (0xE7, 0xE7), (0xEB, 0xEB), (0xEF, 0xEF), (0x01, 0x01), (0xA5, 0xA5), (0x22, 0x22), (0x3C, 0x3C)]
CASES = {  # name -> {read number: (bus, cpu)} where it differs from GOOD
    "none": {}, "basic-in": {}, "antic-bank": {},
    "x1-stuck0-d3": {2: (0xEB, 0xE3)},                                     # the third extra bank alone
    "xall-stuck1-d4": {0: (0xE3, 0xF3), 1: (0xE7, 0xF7), 2: (0xEB, 0xFB), 3: (0xEF, 0xFF)},
    "xall-missing-ff": {0: (0xE3, 0xFF), 1: (0xE7, 0xFF), 2: (0xEB, 0xFF), 3: (0xEF, 0xFF)},
    "bank2-stuck0-d0": {4: (0x01, 0x00)},                                  # a main bank's fault: no extra bank's
    "bank-sel": {0: (0xE7, 0xE7), 2: (0xEF, 0xEF)},                        # $E3 is $E7's bank, $EB is $EF's
    "bank-open": {3: (0x01, 0x01)},                                        # main RAM's write went to $EF's bank
    "selftest-in": {6: (0xA5, 0xA5)},
    "os-in": {7: (0xC3, 0xC3)},
}


def rom():
    code, labels, fix = bytearray(), {}, []

    def b(*v): code.extend(v)
    def lab(n): labels[n] = ORG + len(code)
    def to(op, n, rel=False): b(op, *([0] if rel else [0, 0])); fix.append((len(code) - (1 if rel else 2), n, rel))
    def lda_i(v): b(0xA9, v)
    def sta(a): b(0x8D, a & 255, a >> 8)
    def lda(a): b(0xAD, a & 255, a >> 8)
    def portb(v): lda_i(v); sta(0xD301)
    b(0x78, 0xD8, 0xA2, 0xFF, 0x9A)                        # SEI CLD LDX #$FF TXS
    lda_i(0x38); sta(0xD303); portb(0xFF)                  # PBCTL: the direction register; all outputs
    lda_i(0x3C); sta(0xD303); portb(0xFF)                  # PBCTL: the data register
    b(0xA2, 0x03)                                          # LDX #3
    lab("w"); to(0xBD, "tab"); sta(0xD301); sta(0x4000)    # LDA tab,X  STA PORTB  STA $4000
    b(0xCA); to(0x10, "w", True)                           # DEX  BPL w
    portb(0xFF); lda_i(0x01); sta(0x4000)
    b(0xA2, 0x03)
    lab("r"); to(0xBD, "tab"); sta(0xD301); lda(0x4000)
    b(0xCA); to(0x10, "r", True)
    portb(0xFF); lda(0x4000)
    lda_i(0x22); sta(0x5000); portb(0x7F); lda(0x5000); portb(0xFF); lda(0x5000)
    b(0xA2, 0x00)                                          # the stub to page 6
    lab("c"); to(0xBD, "stub"); b(0x9D, 0x00, 0x06, 0xE8, 0xE0, 0x20); to(0xD0, "c", True)
    b(0x4C, 0x00, 0x06)
    lab("stub"); portb(0xFE); lda_i(0x3C); sta(0xE010); lda(0xE010); sta(0x4002); portb(0xFF); to(0x4C, "cont")
    lab("cont"); lda(0x4002)
    lab("end"); to(0x4C, "end")
    lab("tab"); b(0xEF, 0xEB, 0xE7, 0xE3)
    lab("rti"); b(0x40)
    for at, n, rel in fix:
        t = labels[n]
        code[at:at + (1 if rel else 2)] = [(t - (ORG + at + 1)) & 255] if rel else [t & 255, t >> 8]
    assert labels["cont"] - labels["stub"] <= 0x20
    image = bytearray(b"\xff" * 0x4000)
    image[ORG - 0xC000:ORG - 0xC000 + len(code)] = code
    image[0x1000] = 0xA5                                   # the image's $D000: the self-test's $5000
    image[0x2010] = 0xC3                                   # $E010
    for v, t in ((0xFFFA, labels["rti"]), (0xFFFC, ORG), (0xFFFE, labels["rti"])):
        image[v - 0xC000:v - 0xC000 + 2] = [t & 255, t >> 8]
    return bytes(image)


def check(run, case):
    want = [CASES[case].get(i, g) for i, g in enumerate(GOOD)]
    got = []
    for line in (Path(run) / "reads.txt").read_text().splitlines():   # "<t> $4000 bus $E3 cpu $E3"
        f = line.split()
        got.append((int(f[3][1:], 16), int(f[5][1:], 16)))
    for i, (w, g) in enumerate(zip(want, got)):
        if w != g:
            print(f"FAIL: read {i}: bus ${g[0]:02X} cpu ${g[1]:02X}, wanted bus ${w[0]:02X} cpu ${w[1]:02X}")
    ok = want == got
    if len(got) != len(want):
        print(f"FAIL: {len(got)} reads, not {len(want)}")
    print(f"xram_probe {case}: {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


def main(argv):
    if len(argv) == 2 and argv[0] == "make":
        d = Path(argv[1])
        (d / "probe-os.rom").write_bytes(rom())
        (d / "blank.car").write_bytes(b"CART" + (1).to_bytes(4, "big") + bytes(8) + b"\xff" * 8192)
        return 0
    if len(argv) == 3 and argv[0] == "check" and argv[2] in CASES:
        return check(argv[1], argv[2])
    print(__doc__.split("\n\n")[1] + "\n\ncases: " + ", ".join(CASES))
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
