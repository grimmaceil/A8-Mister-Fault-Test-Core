#!/usr/bin/env python3
"""The verdict on an Incognito hand-over run of the whole-core bench.

    python sim/core/incog_boot.py RUN_DIR FLASH CAR

RUN_DIR holds the core.log of
    run_core.py run --machine incognito --os FLASH --car CAR --t0 lock --pc 0:S --reads 0xBFFC-0xBFFF --seconds S
FLASH is the board's 512K image and CAR the cartridge the run was given (your own files). It prints what
the log shows and PASS, or the first thing missing and FAIL (exit 1):
  1 the BIOS locks the board: a write to $D380 with bit 7, after it parked the loader ($D500);
  2 the OS's first fetch: the first opcode fetched from $D800 up after the lock is the byte the image holds
    there in the OS slot the BIOS picked ($D380 bits 3:2; $D382 bit 5 Colleen, flash $60000, else $70000);
  3 the cartridge's first fetch: the next opcode fetched in $A000-$BFFF is at the address the CPU read from
    $BFFE/$BFFF and is the cartridge's own byte (its first or its last 8K bank).
With --blk-hold the board never clears BLK and 3 must fail: "the cartridge was never entered".
"""

import sys
from pathlib import Path

sys.dont_write_bytecode = True
import corecase  # noqa: E402
import corelog  # noqa: E402


def verdict(log, flash, car):
    """(passed, lines) from a parsed log, the flash image and the cartridge's image (no .car header)."""
    out = []
    if log.lock is None:
        return False, ["FAIL: the BIOS never locked the board (no write to $D380 with bit 7)"
                       + (f"; last opcode fetch ${log.end[1]:04X} at cycle {log.end[0]}" if log.end else "")]
    reg = {}                                             # the board's registers as the BIOS left them at the lock
    for c, a, d, _ in log.writes:
        if c <= log.lock:
            reg[a] = d
    blk = [f"${d:02X}" for c, a, d, _ in log.writes if a == 0xD500 and c <= log.lock]
    base = (0x60000 if reg.get(0xD382, 0) & 0x20 else 0x70000) + (reg[0xD380] >> 2 & 3) * 0x4000
    out.append(f"1 locked at cycle {log.lock} ({log.lock / corecase.CPS:.3f} s from the reset): $D380 = ${reg[0xD380]:02X}, "
               f"$D381 = ${reg.get(0xD381, 0):02X}, $D382 = ${reg.get(0xD382, 0):02X}; $D500 took {' '.join(blk) or 'nothing'}")
    first = next(((c, pc, op) for c, pc, op, *_ in log.pcs if c > log.lock and pc >= 0xD800), None)
    if first is None:
        return False, out + ["FAIL: no opcode fetched from $D800 up after the lock"]
    c, pc, op = first
    vec = int.from_bytes(flash[base + 0x3FFC:base + 0x3FFE], "little")
    out.append(f"2 the OS's first fetch: ${pc:04X} = ${op:02X}, {c - log.lock} cycles after the lock; the image has "
               f"${flash[base + pc - 0xC000]:02X} at ${base + pc - 0xC000:05X}, its reset vector is ${vec:04X}")
    if op != flash[base + pc - 0xC000]:
        return False, out + ["FAIL: that is not the OS slot's byte"]
    cart = next(((k, p, o) for k, p, o, *_ in log.pcs if k > c and 0xA000 <= p <= 0xBFFF), None)
    seen = {a: s for k, a, _, s in log.reads if k > c and (cart is None or k < cart[0])}
    flags = " ".join(f"${seen[a]:02X}" if a in seen else "--" for a in range(0xBFFC, 0xC000))
    if cart is None:
        return False, out + [f"FAIL: the cartridge was never entered ($BFFC-$BFFF read as {flags}; "
                             f"last opcode fetch ${log.end[1]:04X})"]
    k, p, o = cart
    out.append(f"3 the cartridge's first fetch: ${p:04X} = ${o:02X}, {k - c} cycles after the OS's; $BFFC-$BFFF read as {flags}")
    if p != seen.get(0xBFFE, -1) | seen.get(0xBFFF, -1) << 8 or o not in (car[p - 0xA000], car[len(car) - 0x2000 + p - 0xA000]):
        return False, out + ["FAIL: not the vector the CPU read at $BFFE, or not the cartridge's byte"]
    return True, out


if __name__ == "__main__":
    run, flash, car = (Path(x) for x in sys.argv[1:4])
    ok, lines = verdict(corelog.parse_log(run / "core.log"), flash.read_bytes(), corecase.car_payload(car.read_bytes())[1])
    print("\n".join(lines + ["incog_boot: " + ("PASS" if ok else "FAIL")]))
    sys.exit(0 if ok else 1)
