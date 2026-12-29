#!/usr/bin/env python3
"""An Incognito's extra RAM as a cartridge finds it after the real BIOS, and the BIOS's set-up menu, in the whole core.

    python sim/core/incog_probe.py make CAR LAB OUT.car     CAR: the diag's 8 Mbit cartridge, LAB: its build's cart8m-xr.lab
    python sim/core/incog_probe.py check RUN_DIR on|off     on: 64 banks (the core's start settings); off: the control, none
    python sim/core/incog_probe.py menu RUN_DIR             each start of the BIOS in the log: the set-up menu, or the lock

OUT.car is CAR with its start replaced (both 8K banks a reset can show, $BE00, 0.9 page of our own bytes): it sets up as
the diag does, then
  1 calls the diag's own count of the extra banks, xcount (xr.asm, in its own cartridge bank): X4, NXB;
  2 writes each value $40-$01 to $CFFF and to that bank's $4000, $AA to bank 0's, and reads all back: how many keep
    their own, and bank 0's byte;
  3 reads $D383, $D384 and $D303, the diag's name for the board (boardid.asm).
The seven bytes go to $0480-$0486 and are read back there, so they are the run's reads:
    run_core.py run --machine incognito --os FLASH --car OUT.car --t0 cart --seconds 0.25 --reads 0x0480-0x0486
menu reads a run with --t0 reset --pc 0:S: $C024 is BIOS 4.2's start, $C295 its set-up menu.
"""
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import corelog  # noqa: E402

ORG, RUN, OUT = 0xBE00, 0x2000, 0x0480
NAMES = ("banks 5-8 (X4)", "extra banks by xcount (NXB)", "banks by our own bytes", "bank 0's byte", "$D383", "$D384", "$D303")
ON = {0: (0,), 1: (64,), 2: (64,), 3: (0xAA,), 4: (0x01,), 5: (0x90,)}      # $D383: its number 1, the cold flag cleared; $D384: Colleen
OFF = {**ON, 1: (0,), 2: (0,)}


def labels(car, lab):
    """(xcount's cartridge bank, the .lab's labels, the .car as a bytearray); refused if the two are of two builds."""
    text = Path(lab).read_text(encoding="latin-1")
    label = {m[2]: int(m[1], 16) for m in re.finditer(r"(?m)^00\t(\w{4})\t(\w+)\r?$", text)}
    bank = int(re.search(r"XRBK=(\d+)", text)[1])
    image = bytearray(Path(car).read_bytes())
    at = 16 + bank * 0x2000 + label["XCOUNT"] - 0xA000
    if image[at:at + 8] != bytes((0xA9, 0, 0x8D, label["X4"] & 255, label["X4"] >> 8, 0x8D, label["NXB"] & 255, label["NXB"] >> 8)):
        raise SystemExit("xcount is not where the .lab says: the cartridge and the .lab are of two builds")
    return bank, label, image


def make(car, lab, out):
    bank, label, image = labels(car, lab)

    def ab(op): return lambda a: bytes((op, a & 255, a >> 8))
    def im(v): return bytes((0xA9, v))
    sta, lda, stx, cpx, jsr = ab(0x8D), ab(0xAD), ab(0x8E), ab(0xEC), ab(0x20)
    main = sta(0xD500 + bank) + jsr(label["XCOUNT"])                                      # (runs in low RAM)
    main += lda(label["X4"]) + sta(OUT) + lda(label["NXB"]) + sta(OUT + 1)
    main += b"\xA2\x40" + stx(0xCFFF) + stx(0x4000) + b"\xCA\xD0\xF7"                     # X = $40 to 1
    main += im(0) + sta(0xCFFF) + im(0xAA) + sta(0x4000)
    main += b"\xA0\x00\xA2\x40" + stx(0xCFFF) + cpx(0x4000) + b"\xD0\x01\xC8\xCA\xD0\xF4"  # Y: those that kept their own
    main += b"\x8C" + bytes(((OUT + 2) & 255, OUT >> 8)) + im(0) + sta(0xCFFF) + lda(0x4000) + sta(OUT + 3)
    for i, a in enumerate((0xD383, 0xD384, 0xD303)):
        main += lda(a) + sta(OUT + 4 + i)
    for i in range(7):
        main += lda(OUT + i)
    end = RUN + len(main)
    main += bytes((0x4C, end & 255, end >> 8))
    code = b"\x78\xD8\xA2\xFF\x9A" + im(0) + sta(0xD40E) + sta(0xD400) + im(0x3C) + sta(0xD303)   # interrupts, DMA off; PBCTL as the diag's
    code += b"\xA2\x00\x8A" + b"\x95\x00" + b"".join(bytes((0x9D, 0, p)) for p in (3, 8, 9)) + b"\xE8\xD0\xF2"
    code += im(0) + sta(label["MACHINE"]) + im(0xC0) + sta(label["RAMTOP"])               # a 400/800, 48K
    src = ORG + len(code) + 14
    code += b"\xA2\x00" + bytes((0xBD, src & 255, src >> 8, 0x9D, RUN & 255, RUN >> 8, 0xE8, 0xE0, len(main), 0xD0, 0xF5))
    code += b"\x4C\x00\x20"
    src2 = ORG + len(code)
    code = code.replace(bytes((0xBD, src & 255, src >> 8)), bytes((0xBD, src2 & 255, src2 >> 8))) + main
    for b in (16, len(image) - 0x2000):
        image[b + ORG - 0xA000:b + ORG - 0xA000 + len(code)] = code
        image[b + 0x1FFE:b + 0x2000] = bytes((ORG & 255, ORG >> 8))
    assert len(code) < 0x1E0
    Path(out).write_bytes(image)


def check(run, want):
    got = [int(line.split()[5][1:], 16) for line in (Path(run) / "reads.txt").read_text().splitlines()][-7:]   # "<t> $4000 bus $E3 cpu $E3"
    ok = len(got) == 7
    for i, v in enumerate(got):
        good = v in (ON if want == "on" else OFF).get(i, (v,)) and (i != 6 or v & 0x1F != 1)
        ok &= good
        print(f"{NAMES[i]}: {v if 0 < i < 3 or not i else f'${v:02X}'}{'' if good else '  WRONG'}")
    print(f"incog_probe {want}: {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


def menu(run):
    log = corelog.parse_log(Path(run) / "core.log")
    marks = [(c, f"the BIOS starts (${pc:04X})") for c, pc, *_ in log.pcs if pc == 0xC024]
    marks += [(c, "the set-up menu ($C295)") for c, pc, *_ in log.pcs if pc == 0xC295]
    marks += [(c, f"locked, $D380 = ${d:02X}") for c, a, d, _ in log.writes if a == 0xD380 and d & 0x80]
    marks += [(c, f"${a:04X} = ${d:02X}") for c, a, d, _ in log.writes if a in (0xD381, 0xD382)]
    for line in (Path(run) / "core.log").read_text().splitlines():
        f = line.split()
        if f[0] == "K":
            marks.append((int(f[1]), f"key ${int(f[2]):02X}{' ext' if f[3] == '1' else ''} {'down' if f[4] == '1' else 'up'}"))
    for c, what in sorted(marks):
        print(f"{c / 1789772.5:.4f} s  {what}")
    if log.pcs:
        print(f"last opcode fetch {log.pcs[-1][0] / 1789772.5:.4f} s at ${log.pcs[-1][1]:04X}; {len(log.pcs)} fetches")
    return 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 4 and a[0] == "make":
        sys.exit(make(*a[1:]))
    if len(a) == 3 and a[0] == "check" and a[2] in ("on", "off"):
        sys.exit(check(a[1], a[2]))
    if len(a) == 2 and a[0] == "menu":
        sys.exit(menu(a[1]))
    print(__doc__)
    sys.exit(2)
