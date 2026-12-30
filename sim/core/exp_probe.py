#!/usr/bin/env python3
"""Every RAM expansion of the menu in the whole core: the diag's own count of it, and a count by our own bytes.

    python sim/core/exp_probe.py make CAR LAB DIR      writes DIR/NAME.rom and prints each NAME; CAR and LAB as incog_probe.py's
    python sim/core/exp_probe.py check RUN NAME

NAME.rom is a program in the OS ROM's place (16K, a 400/800's the last 10K), no byte of anyone's ROM. From RESET it sets
up as the diag does, then, from low RAM,
  1 calls the diag's own count, xcount, in the diag's cartridge: X4 (Atari's four, "banks 5-8") and NXB ("EXP. RAM");
  2 writes each value V, the highest first, to the board's register and to the first byte of its window, then reads all
    back from 0 up: how many keep their own is how many different memories the register brings there, 0 for 256. (A
    Mosaic's register is an address: V 0-3, and 4, its "off", with nothing at $C000.)
The three bytes are read back at $0480: the run's reads:
    run_core.py run --lean --machine xl|400800 --exp NAME --os DIR/NAME.rom --car CAR --t0 reset --seconds 0.1 --reads 0x0480-0x0482
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from corecase import EXPANSIONS  # noqa: E402
from incog_probe import labels  # noqa: E402

ORG, RUN, OUT = 0xE100, 0x2000, 0x0480
PORTB, CFFF, D7FF, MOSAIC = 0xD301, 0xCFFF, 0xD7FF, 0xFFC0
# name: register, (X4, NXB as the diag v0.16.41 counts, different memories in the window, the main one too where it can be there)
WANT = {
    "128k": (PORTB, (4, 0, 5)), "320k-compy": (PORTB, (4, 12, 17)), "320k-rambo": (PORTB, (4, 12, 17)),
    "576k-compy": (PORTB, (4, 28, 33)), "576k-rambo": (PORTB, (4, 28, 33)), "1mb": (PORTB, (4, 60, 65)),
    "4mb-axlon-xl": (CFFF, (0, 255, 0)),
    "256k-rambo": (PORTB, (4, 8, 16)),       # ($8x is the machine's own four)
    "256k-newell": (PORTB, (4, 8, 13)), "4mb-newell": (PORTB, (4, 251, 0)), "576k-hias": (PORTB, (4, 28, 33)),
    "4mb-axlon": (CFFF, (0, 255, 0)), "128k-axlon": (CFFF, (0, 7, 8)), "256k-axlon": (CFFF, (0, 15, 16)),
    "1mb-axlon": (CFFF, (0, 63, 64)),
    "64k-mosaic": (MOSAIC, (0, 4, 4)), "64k-claus": (D7FF, (0, 1, 2)), "256k-byrd": (D7FF, (0, 15, 16)),
}


def program(name, bank, label):
    reg, xl = WANT[name][0], EXPANSIONS[name][0] == "xl"
    top, win, stx_reg = (4, 0xC000, 0x9D) if reg == MOSAIC else (255, 0x4000, 0x8E)   # STA $FFC0,X or STX reg

    def ab(op): return lambda a: bytes((op, a & 255, a >> 8))
    def im(v): return bytes((0xA9, v))
    sta, lda, cmp_ = ab(0x8D), ab(0xAD), ab(0xCD)
    main = sta(0xD500 + bank) + ab(0x20)(label["XCOUNT"])
    main += lda(label["X4"]) + sta(OUT) + lda(label["NXB"]) + sta(OUT + 1)
    main += bytes((0xA2, top)) + b"\x8A" + ab(stx_reg)(reg) + sta(win) + b"\xCA\xE0\xFF\xD0\xF4"             # V = top to 0
    main += b"\xA0\x00\xA2\x00" + b"\x8A" + ab(stx_reg)(reg) + cmp_(win) + b"\xD0\x01\xC8\xE8" + bytes((0xE0, (top + 1) & 255)) + b"\xD0\xF1"
    main += ab(0x8C)(OUT + 2) + lda(OUT) + lda(OUT + 1) + lda(OUT + 2)
    end = RUN + len(main)
    main += ab(0x4C)(end)
    code = b"\x78\xD8\xA2\xFF\x9A" + im(0) + sta(0xD40E) + sta(0xD400)
    if xl:
        code += im(0x38) + sta(0xD303) + im(0xFF) + sta(PORTB)
    code += im(0x3C) + sta(0xD303) + (im(0xFF) + sta(PORTB) if xl else b"")
    code += b"\xA2\x00\x8A" + b"\x95\x00" + b"".join(bytes((0x9D, 0, p)) for p in (3, 8, 9)) + b"\xE8\xD0\xF2"
    code += im(int(xl)) + sta(label["MACHINE"]) + im(0xC0) + sta(label["RAMTOP"])
    src = ORG + len(code) + 14 + 2
    code += b"\xA2\x00" + ab(0xBD)(src) + ab(0x9D)(RUN) + bytes((0xE8, 0xE0, len(main), 0xD0, 0xF5)) + ab(0x4C)(RUN)
    assert ORG + len(code) == src and len(main) < 256
    code += main
    image = bytearray(b"\xff" * 0x4000)
    image[ORG - 0xC000:ORG - 0xC000 + len(code)] = code
    image[0x3FFA:] = bytes((ORG & 255, ORG >> 8)) * 3
    return bytes(image if xl else image[0x1800:])


def main(a):
    if len(a) == 4 and a[0] == "make":
        bank, label, _ = labels(a[1], a[2])
        for name in WANT:
            (Path(a[3]) / f"{name}.rom").write_bytes(program(name, bank, label))
            print(name)
        return 0
    if len(a) == 3 and a[0] == "check" and a[2] in WANT:
        got = tuple(int(line.split()[5][1:], 16) for line in (Path(a[1]) / "reads.txt").read_text().splitlines()[-3:])
        want = WANT[a[2]][1]
        print(f"exp_probe {a[2]}: X4 {got[0]}, NXB {got[1]}, by our own bytes {got[2] or 256}: {'PASS' if got == want else f'FAIL, wanted {want}'}"
              if len(got) == 3 else f"exp_probe {a[2]}: FAIL, {len(got)} reads")
        return got != want
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
