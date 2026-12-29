#!/usr/bin/env python3
"""The reference writer and reader of a faults file (.flt, version 1 or 2)
for the Atari800_Faults test core.

    python sim/flt.py make <out.flt> [NAME=value ...] [--raw offset=value ...]
    python sim/flt.py show <file>
    python sim/flt.py --selftest

make  writes a file with the named fields set and every other field 0. A
      name is a FIELDS name, with or without "F_"; a value is decimal or
      0x hex. A field of more than one byte (CART_BYTE, RAM_FLAKY_START)
      takes one number, stored low byte first. make refuses a value with a
      bit outside the field's "may set" mask, and an encoding that is not
      canonical (see why_not_canonical()). Each --raw then sets one byte of
      the finished file, at a file offset 0-47, to a value 0-255, with no
      check and without changing the sum: it is how a wrong file is made
      on purpose (bad-version.flt is "--raw 4=3"; ruling PB18). A field or
      a --raw offset given twice is refused. If --raw makes a file the
      core takes that is not canonical, make prints the "not canonical:
      ..." line after the file's own. Its exit code: 0 for a file written;
      2 for anything refused, and for a path that can't be written.
show  prints what the core would do with the file (check()) and the fields
      that are not 0. Its exit code: 0 for a canonical file the core
      takes; 1 for a file the core refuses; 2 for a file that can't be
      read; 3 for a file the core takes that is not canonical (the reason
      is printed as "not canonical: ...").
--selftest  prints "flt: selftest OK", or stops at the first failure.

The format (the table is in rtl/common/a8core/fault_inject.vhd, and
sim/check_static.py's flt check holds this file to it): 48 bytes. An
8-byte header: "A8FL", the version (1 or 2), the body length (40), and the
16-bit sum of the 40 body bytes, low byte first. Then the body, the core's
320-bit fault vector byte for byte: the fields of FIELDS and the RESERVED
bytes, which must be 0. Version 1 has the fields in bytes 0-27 alone (its
28-39 must be 0); version 2 adds the inputs (bytes 28-32 and 34, the fault
scout's part 1) and, since the core's v0.6, the MMU's byte 33 and the extra
banks' bits (4 and 5 of RAM_MISSING and RAM_STUCK_AT), and since v0.9 the
weak supply (FLAGS1 bit 7), with no new version: an older core refuses
those by its own masks. pack() writes version 1
when bytes 28-39 are all 0, so an older core reads the file too, and
version 2 otherwise. Every field's 0 is "no fault".

check() applies the core's own rules (rtl/fault_file.vhd): the core
refuses a file whole unless it is 48 bytes with the right magic, version
(1 or 2), body length and sum, with no bit outside a byte's mask and, in
version 1, bytes 28-39 all 0. A file of no bytes is not refused: it means
"no faults".

The writer is stricter than the core (rulings PB24, PB25, PB26). The core
takes any file that passes check(), and applies whatever it says. pack()
writes canonical encodings only: why_not_canonical() has the rules. They
keep out a byte that does nothing but still counts as a fault in the core
(where any fault switches empty reads to F_EMPTY's model), a stray bit, a
value with nothing to use it, and a data bit stuck both ways. The diag repo's
mkfaults.py copies these rules.
"""

import sys

MAGIC = b"A8FL"
VERSION = 2                        # the newest; the core reads 1 too
V1_BYTES = 28                      # a version-1 file's field bytes; its 28-39 must be 0
BODY_LEN = 40
FILE_LEN = 48
HEADER_LEN = FILE_LEN - BODY_LEN   # the body's file offset
RESERVED = (35, 36, 37, 38, 39)    # body bytes that must be 0 (the scout's part 2)

# (name, idx, length, mask): the body byte it starts at, its bytes, and the
# bits it may set (a field of more than one byte: low byte first). In the
# table's order.
FIELDS = [
    ("FLAGS0",          0, 1, 0xFF),
    ("FLAGS1",          1, 1, 0xFF),     # v0.9: bit 7, the added RAM's supply weak
    ("PIA_SEL",         2, 1, 0x0F),
    ("PIA_LATE",        3, 1, 0xFF),
    ("VCOUNT",          4, 1, 0x03),
    ("EMPTY",           5, 1, 0x03),
    ("OS_OUT",          6, 1, 0x0E),
    ("OS_FLAKY_AT",     7, 1, 0x0F),
    ("OS_FLAKY",        8, 1, 0xFF),
    ("OS_STUCK0",       9, 1, 0xFF),
    ("OS_STUCK1",      10, 1, 0xFF),
    ("CART_STUCK0",    11, 1, 0xFF),
    ("CART_STUCK1",    12, 1, 0xFF),
    ("CART_OPEN",      13, 1, 0xFF),
    ("CART_BYTE",      14, 3, 0x7FFFFF),
    ("BUS_STUCK0",     17, 1, 0xFF),
    ("BUS_STUCK1",     18, 1, 0xFF),
    ("NOISE",          19, 1, 0x0F),
    ("RAM_MISSING",    20, 1, 0x3F),     # 0-3 the main 64K's banks; v0.6: 4 the third extra 16K bank, 5 every extra bank
    ("RAM_STUCK_AT",   21, 1, 0x3F),
    ("RAM_STUCK0",     22, 1, 0xFF),
    ("RAM_STUCK1",     23, 1, 0xFF),
    ("RAM_FLAKY_AT",   24, 1, 0x0F),
    ("RAM_FLAKY",      25, 1, 0xFF),
    ("RAM_FLAKY_START", 26, 2, 0xFFFF),
    # version 2: the inputs
    ("STICK_HELD",     28, 1, 0xFF),     # PORTA's lines held: 0-3 stick 1 up, down, left, right; 4-7 stick 2
    ("STICK_WORN",     29, 1, 0xFF),     # those lines' contacts open at random while pressed
    ("GTIA_IN",        30, 1, 0x3F),     # 0-2 START, SELECT, OPTION held; 3 console keys dead; 4-5 fire 1, 2 held
    ("KEY_HELD",       31, 1, 0xBF),     # bit 7 on, bits 5:0 the KBCODE held
    ("KEY_KR2",        32, 1, 0x0F),     # 0-2 SHIFT, CONTROL, BREAK held; 3 the keyboard dead
    ("MMU",            33, 1, 0xB7),     # v0.6: port B's bit n held where the MMU reads it: 0, 2 at 1; 1, 4, 5, 7 at 0
    ("WORN_TIME",      34, 1, 0x07),     # n: a worn contact's level lasts 2^n ms (1-128 ms)
]
BY_NAME = {name: (idx, length, mask) for name, idx, length, mask in FIELDS}

# The groups of rulings PB24 and PB25: (the byte that says where, the masks
# that say which bits). One without the other does nothing.
GROUPS = [
    ("OS_FLAKY_AT", ["OS_FLAKY"]),
    ("RAM_STUCK_AT", ["RAM_STUCK0", "RAM_STUCK1"]),
    ("RAM_FLAKY_AT", ["RAM_FLAKY"]),
]
# Ruling PB26: (a "value only" field, the field that uses it, the bits of
# that field that do). The value is refused unless one of those bits is set.
# EMPTY is value only too, and legal alone: it is the bus model (PB21).
NEEDS = [
    ("PIA_LATE", "PIA_SEL", 0x08),          # A1 held
    ("CART_BYTE", "FLAGS1", 0x40),          # B_CART_BYTE
    ("RAM_FLAKY_START", "RAM_FLAKY_AT", 0x0F),
    ("WORN_TIME", "STICK_WORN", 0xFF),
]
# Ruling PB26: a data bit can't be stuck at 0 and at 1.
STUCK_PAIRS = [
    ("RAM_STUCK0", "RAM_STUCK1"),
    ("OS_STUCK0", "OS_STUCK1"),
    ("CART_STUCK0", "CART_STUCK1"),
    ("BUS_STUCK0", "BUS_STUCK1"),
]


def body_masks():
    """The 40 body bytes' masks (version 2): FIELDS byte by byte, 0 for the reserved ones."""
    masks = [0] * BODY_LEN
    for _, idx, length, mask in FIELDS:
        for k in range(length):
            masks[idx + k] = (mask >> (8 * k)) & 0xFF
    return masks


def why_not_canonical(fields):
    """Why the fields ({name: value}) are not a canonical encoding, or None.

    The core doesn't refuse any of these; this writer does, and show marks
    a file that holds one (rulings PB24, PB25, PB26):
    - PIA_SEL with a half of "01": bits 1:0 are the PIA's A0 and bits 3:2
      its A1, "10" held at 0, "11" held at 1. "01" holds nothing. ($01,
      $04 and $05 hold neither line, and still count as a fault in the
      core; $06, $07, $09 and $0D hold one and carry a stray bit in the
      other half.)
    - a group's masks set while its _AT byte is 0, or its _AT byte set
      while its masks are all 0: it does nothing, and counts as a fault.
    - a "value only" field with nothing to use it: PIA_LATE without A1
      held (PIA_SEL bit 3), CART_BYTE without B_CART_BYTE (FLAGS1 bit 6),
      RAM_FLAKY_START without RAM_FLAKY_AT. EMPTY is legal alone.
    - a data bit in both the STUCK0 and the STUCK1 mask of the RAM, the OS
      ROM, the cartridge or the bus. (The core makes it "at 1" within each
      of the four pairs: tb_fault_inject's vector_direct and stuck_pairs.
      Across pairs the bus's is applied last, so the bus's "at 0" beats a
      source's "at 1"; that is no conflict and is legal.)
    - version 2: KEY_HELD's code without its on bit (bit 7) holds nothing;
      WORN_TIME without STICK_WORN; a key, SHIFT, CONTROL or BREAK held with
      the keyboard dead, or a console key held with the console keys dead:
      dead wins in the core, so the held part does nothing.
    - v0.6: MMU's bit 0 (PB0 held at 1) with FLAGS1's bit 3 (PB0 held at
      0): low wins in the core.
    """
    sel = fields.get("PIA_SEL", 0)
    if sel & 0x03 == 0x01 or sel & 0x0C == 0x04:
        return f"PIA_SEL = ${sel:02X}: a half of 01 holds nothing (10 holds at 0, 11 at 1)"
    for at, masks in GROUPS:
        where = fields.get(at, 0)
        bits = [m for m in masks if fields.get(m, 0)]
        if bits and not where:
            return f"{' and '.join(bits)} set with {at} = 0: no place to apply"
        if where and not bits:
            return f"{at} set with {' and '.join(masks)} = 0: no bit to apply"
    for value, user, bits in NEEDS:
        if fields.get(value, 0) and not fields.get(user, 0) & bits:
            return f"{value} set without {user} & ${bits:02X}: nothing uses it"
    for low, high in STUCK_PAIRS:
        both = fields.get(low, 0) & fields.get(high, 0)
        if both:
            return f"{low} and {high} share bit(s) ${both:02X}: stuck at 0 and at 1"
    key, kr2, gin = fields.get("KEY_HELD", 0), fields.get("KEY_KR2", 0), fields.get("GTIA_IN", 0)
    if key and not key & 0x80:
        return f"KEY_HELD = ${key:02X} without bit 7: no key held"
    if kr2 & 0x08 and (kr2 & 0x07 or key):
        return "the keyboard dead with a key, SHIFT, CONTROL or BREAK held: dead wins"
    if gin & 0x08 and gin & 0x07:
        return "the console keys dead with START, SELECT or OPTION held: dead wins"
    if fields.get("MMU", 0) & 0x01 and fields.get("FLAGS1", 0) & 0x08:
        return "PB0 held high and low (MMU bit 0 with FLAGS1 bit 3): low wins"
    return None


def pack(fields, raw=None):
    """The 48 bytes of a file with these fields ({name: value}; the rest 0).

    ValueError for an unknown name, a value outside its field's mask, or
    an encoding that is not canonical (why_not_canonical()). raw ({file
    offset: byte}) is applied last, with no check and no new sum.
    """
    body = bytearray(BODY_LEN)
    for name, value in fields.items():
        if name not in BY_NAME:
            raise ValueError(f"unknown field {name}; known: {', '.join(n for n, *_ in FIELDS)}")
        idx, length, mask = BY_NAME[name]
        if not isinstance(value, int) or value < 0 or value & ~mask:
            raise ValueError(f"{name} = {value!r}: outside its mask ${mask:0{2 * length}X}")
        body[idx:idx + length] = value.to_bytes(length, "little")
    why = why_not_canonical(fields)
    if why:
        raise ValueError(f"not canonical: {why}")
    version = 2 if any(body[V1_BYTES:]) else 1
    data = bytearray(MAGIC + bytes([version, BODY_LEN]) + (sum(body) & 0xFFFF).to_bytes(2, "little") + body)
    for offset, value in (raw or {}).items():
        if not 0 <= offset < FILE_LEN or not 0 <= value <= 0xFF:
            raise ValueError(f"raw {offset}={value}: the offset is 0-{FILE_LEN - 1} and the value 0-255")
        data[offset] = value
    return bytes(data)


def check(data):
    """(accepted, why), by the core's own rules (rtl/fault_file.vhd)."""
    if len(data) == 0:
        return True, "empty file: no faults"
    if len(data) != FILE_LEN:
        return False, f"refused: {len(data)} bytes, not {FILE_LEN}"
    if data[0:4] != MAGIC:
        return False, f"refused: the magic is {data[0:4].hex(' ').upper()}, not {MAGIC.hex(' ').upper()} (A8FL)"
    if data[4] not in (1, VERSION):
        return False, f"refused: version {data[4]}, not 1 or {VERSION}"
    if data[5] != BODY_LEN:
        return False, f"refused: body length {data[5]}, not {BODY_LEN}"
    body = data[HEADER_LEN:]
    for i, (b, mask) in enumerate(zip(body, body_masks())):
        if b and data[4] == 1 and i >= V1_BYTES:
            return False, f"refused: file offset {HEADER_LEN + i} (body byte {i}) is ${b:02X}: reserved in version 1"
        if b & ~mask:
            what = "a reserved byte" if not mask else f"may set ${mask:02X}"
            return False, f"refused: file offset {HEADER_LEN + i} (body byte {i}) is ${b:02X}: {what}"
    want = int.from_bytes(data[6:8], "little")
    if sum(body) & 0xFFFF != want:
        return False, f"refused: the body's sum is ${sum(body) & 0xFFFF:04X}, the header says ${want:04X}"
    if not any(body):
        return True, "accepted: no faults"
    return True, "accepted"


def unpack(data):
    """{name: value} for an accepted 48-byte file's fields, the zero ones included."""
    body = data[HEADER_LEN:]
    return {name: int.from_bytes(body[idx:idx + length], "little") for name, idx, length, _ in FIELDS}


def number(text):
    return int(text, 16) if text.lower().startswith("0x") else int(text, 10)


def cmd_make(args):
    if not args:
        print("make: no output file")
        return 2
    out, fields, raw = args[0], {}, {}
    i = 1
    try:
        while i < len(args):
            is_raw = args[i] == "--raw"
            if is_raw:
                i += 1
                if i == len(args):
                    raise ValueError("--raw: no offset=value after it")
            name, eq, value = args[i].partition("=")
            if not eq:
                raise ValueError(f"{args[i]}: expected NAME=value")
            if is_raw:
                if number(name) in raw:
                    raise ValueError(f"--raw offset {number(name)} is given twice")
                raw[number(name)] = number(value)
            else:
                name = name[2:] if name.startswith("F_") else name
                if name in fields:
                    raise ValueError(f"{name} is given twice")
                fields[name] = number(value)
            i += 1
        data = pack(fields, raw)
    except ValueError as e:
        print(f"make: {e}")
        return 2
    try:
        with open(out, "wb") as f:
            f.write(data)
    except OSError as e:
        print(f"make: {out}: {e.strerror or e}")
        return 2
    ok, why = check(data)
    print(f"{out}: {len(data)} bytes, {why}")
    if ok:   # only --raw can get one past pack()
        why = why_not_canonical(unpack(data))
        if why:
            print(f"    not canonical: {why}")
    return 0


def cmd_show(args):
    if len(args) != 1:
        print("show: one file")
        return 2
    try:
        with open(args[0], "rb") as f:
            data = f.read()
    except OSError as e:
        print(f"show: {args[0]}: {e.strerror or e}")
        return 2
    ok, why = check(data)
    print(f"{args[0]}: {len(data)} bytes, {why}")
    if ok and data:
        fields = {n: v for n, v in unpack(data).items() if v}
        for name, _, length, _ in FIELDS:
            if name in fields:
                print(f"    {name} = ${fields[name]:0{2 * length}X}")
        why = why_not_canonical(fields)
        if why:
            print(f"    not canonical: {why}")
            return 3
    return 0 if ok else 1


# the over-voltage set on an 800XL: a RAM bit D3 stuck at 0 in every bank,
# the $E000 part's D0 flaky, PIA out, GTIA not there
REFERENCE = {"FLAGS0": 0x90, "OS_FLAKY_AT": 4, "OS_FLAKY": 1, "RAM_STUCK_AT": 0x0F, "RAM_STUCK0": 8}
REFERENCE_BYTES = bytes.fromhex(
    "41 38 46 4C 01 28 AC 00"
    " 90 00 00 00 00 00 00 04 01" + " 00" * 12 + " 0F 08" + " 00" * 17)
NONE_BYTES = bytes.fromhex("41 38 46 4C 01 28 00 00" + " 00" * 40)


def wrong_files():
    """sim/tb_fault_file.vhd's wrong files: (its case, the bytes, a word of check()'s reason)."""
    ref = REFERENCE_BYTES
    again = pack(REFERENCE, {6: 0x58, 7: 0x01})   # the sum of two bodies
    return [
        ("refused_magic", pack(REFERENCE, {0: 0x40}), "magic"),
        ("refused_version", pack(REFERENCE, {4: 3}), "version"),
        ("refused_length", pack(REFERENCE, {5: 39}), "body length"),
        ("refused_short", ref[:47], "47 bytes"),
        ("refused_long", ref + b"\x00", "49 bytes"),
        ("refused_sum (the header)", pack(REFERENCE, {6: 0xAD}), "sum"),
        ("refused_sum (the body)", pack(REFERENCE, {8: 0x91}), "sum"),
        ("refused_unknown_bit (a field)", pack(REFERENCE, {10: 0x10, 6: 0xBC}), "may set $0F"),
        ("refused_unknown_bit (reserved)", pack(REFERENCE, {36: 0x01, 6: 0xAD}), "reserved"),
        # long_file, as ruling PB5 has it: files a wrapping counter would accept
        ("wrap_64", ref + bytes(16) + again, "112 bytes"),
        ("wrap_256", ref + bytes(208) + again, "304 bytes"),
    ]


def selftest():
    def refuses(fields, word):
        try:
            pack(fields)
        except ValueError as e:
            assert word in str(e), f"pack({fields}) refused with {e}, expected a reason with '{word}'"
            return
        raise AssertionError(f"pack({fields}) wasn't refused")

    # the fields and the reserved bytes tile the 40 bytes, in order; version 1's end at 28
    at = 0
    for name, idx, length, mask in FIELDS:
        while at in RESERVED:
            at += 1
        assert idx == at, f"{name} starts at {idx}, expected {at}"
        assert 0 < mask < 1 << (8 * length), f"{name}'s mask doesn't fit its {length} byte(s)"
        at += length
        assert at != V1_BYTES or name == "RAM_FLAKY_START"
    while at in RESERVED:
        at += 1
    assert at == BODY_LEN and len(FIELDS) == 32 and len(BY_NAME) == 32
    assert len(body_masks()) == BODY_LEN and not any(body_masks()[i] for i in RESERVED)
    assert HEADER_LEN == 8 and len(MAGIC) == 4 and VERSION == 2

    # the two files of the plan, byte for byte
    assert len(REFERENCE_BYTES) == FILE_LEN and len(NONE_BYTES) == FILE_LEN
    assert pack(REFERENCE) == REFERENCE_BYTES, pack(REFERENCE).hex(" ")
    assert pack({}) == NONE_BYTES, pack({}).hex(" ")
    assert check(REFERENCE_BYTES) == (True, "accepted")
    assert check(NONE_BYTES) == (True, "accepted: no faults")
    assert check(b"") == (True, "empty file: no faults")
    assert unpack(REFERENCE_BYTES) == {**{n: 0 for n, *_ in FIELDS}, **REFERENCE}

    # the testbench's wrong files, each refused for its own reason
    files = wrong_files()
    assert len(files) == 11
    for case, data, word in files:
        ok, why = check(data)
        assert not ok, f"{case}: accepted"
        assert why.startswith("refused: ") and word in why, f"{case}: '{why}', expected a reason with '{word}'"
    ok, why = check(pack(REFERENCE, {7: 0x01}))   # the sum's high byte alone
    assert not ok and "sum" in why, why

    # every bit of the body alone, the sum right: accepted if the mask has it (version 2);
    # in version 1, refused in bytes 28-39 whatever the mask
    masks = body_masks()
    for i in range(BODY_LEN):
        for bit in range(8):
            data = pack({}, {HEADER_LEN + i: 1 << bit, 6: 1 << bit, 4: 2})
            assert check(data)[0] == bool(masks[i] & (1 << bit)), f"body byte {i} bit {bit}"
            data = pack({}, {HEADER_LEN + i: 1 << bit, 6: 1 << bit})
            assert check(data)[0] == (bool(masks[i] & (1 << bit)) and i < V1_BYTES), f"version 1: body byte {i} bit {bit}"
    # every mask at once (made raw: it isn't canonical): the sum needs its high byte
    full = {name: mask for name, _, _, mask in FIELDS}
    raw = {HEADER_LEN + i: m for i, m in enumerate(masks)}
    raw.update({6: sum(masks) & 0xFF, 7: sum(masks) >> 8, 4: 2})
    data = pack({}, raw)
    assert sum(masks) > 0xFF and check(data) == (True, "accepted")
    assert unpack(data) == full and why_not_canonical(full)
    data = pack({"OS_STUCK0": 0xFF, "CART_STUCK1": 0xFF})   # and one pack() writes: $01FE
    assert data[6:8] == bytes([0xFE, 0x01]) and check(data) == (True, "accepted")

    # more than one byte: low byte first
    data = pack({"FLAGS1": 0x40, "CART_BYTE": 0x02BEFF, "RAM_FLAKY_AT": 1, "RAM_FLAKY": 2, "RAM_FLAKY_START": 0x0102})
    assert data[8 + 14:8 + 17] == bytes([0xFF, 0xBE, 0x02]) and data[8 + 26:8 + 28] == bytes([0x02, 0x01])

    # what pack refuses
    refuses({"NOPE": 1}, "unknown field")
    assert pack({"FLAGS1": 0x80})[4] == 1 and check(pack({"FLAGS1": 0x80})) == (True, "accepted")   # v0.9
    refuses({"FLAGS1": 0x100}, "outside its mask")
    refuses({"OS_OUT": 0x01}, "outside its mask")
    refuses({"CART_BYTE": 0x800000}, "outside its mask")
    refuses({"NOISE": 16}, "outside its mask")
    refuses({"VCOUNT": -1}, "outside its mask")
    for sel in range(16):  # ruling PB24: a half of 01
        if sel & 3 == 1 or (sel >> 2) & 3 == 1:
            refuses({"PIA_SEL": sel}, "not canonical: PIA_SEL")
        else:
            assert check(pack({"PIA_SEL": sel}))[0]
    assert [s for s in range(16) if why_not_canonical({"PIA_SEL": s})] == [1, 4, 5, 6, 7, 9, 13]
    refuses({"OS_FLAKY": 1}, "no place to apply")
    refuses({"OS_FLAKY_AT": 4}, "no bit to apply")
    refuses({"RAM_STUCK0": 8}, "no place to apply")
    refuses({"RAM_STUCK1": 8}, "no place to apply")
    refuses({"RAM_STUCK_AT": 1}, "no bit to apply")
    refuses({"RAM_FLAKY": 1}, "no place to apply")
    refuses({"RAM_FLAKY_AT": 1}, "no bit to apply")
    pack({"RAM_STUCK_AT": 1, "RAM_STUCK1": 8})
    # ruling PB26: a value with nothing to use it
    refuses({"PIA_LATE": 30}, "PIA_LATE set without PIA_SEL")
    refuses({"PIA_LATE": 30, "PIA_SEL": 0x02}, "PIA_LATE set without PIA_SEL")   # A0 held, A1 free
    refuses({"CART_BYTE": 5}, "CART_BYTE set without FLAGS1")
    refuses({"CART_BYTE": 5, "FLAGS1": 0x3F}, "CART_BYTE set without FLAGS1")
    refuses({"RAM_FLAKY_START": 9}, "RAM_FLAKY_START set without RAM_FLAKY_AT")
    pack({"PIA_LATE": 30, "PIA_SEL": 0x08})
    pack({"PIA_LATE": 255, "PIA_SEL": 0x0E})
    pack({"CART_BYTE": 5, "FLAGS1": 0x40})
    pack({"FLAGS1": 0x40})                      # offset 0 is an offset
    pack({"RAM_FLAKY_START": 9, "RAM_FLAKY_AT": 1, "RAM_FLAKY": 1})
    assert check(pack({"EMPTY": 3})) == (True, "accepted")   # legal alone: the bus model (PB21)
    # ruling PB26: a bit stuck both ways
    refuses({"RAM_STUCK_AT": 1, "RAM_STUCK0": 0x18, "RAM_STUCK1": 0x08}, "RAM_STUCK0 and RAM_STUCK1 share bit(s) $08")
    refuses({"OS_STUCK0": 0x80, "OS_STUCK1": 0x81}, "OS_STUCK0 and OS_STUCK1 share bit(s) $80")
    refuses({"CART_STUCK0": 0xFF, "CART_STUCK1": 0x01}, "CART_STUCK0 and CART_STUCK1 share bit(s) $01")
    refuses({"BUS_STUCK0": 0x42, "BUS_STUCK1": 0x42}, "BUS_STUCK0 and BUS_STUCK1 share bit(s) $42")
    pack({"RAM_STUCK_AT": 1, "RAM_STUCK0": 0x10, "RAM_STUCK1": 0x08, "OS_STUCK0": 0x0F, "OS_STUCK1": 0xF0,
          "CART_STUCK0": 1, "CART_STUCK1": 2, "BUS_STUCK0": 0x40, "BUS_STUCK1": 0x02})
    pack({"OS_STUCK0": 0x01, "CART_STUCK1": 0x01, "BUS_STUCK1": 0x01})   # the same bit in different pairs
    # the core doesn't refuse any of them: check() takes one made raw, and why_not_canonical() names it
    for offset, value in ((8 + 2, 0x01), (8 + 8, 0x01), (8 + 3, 30), (8 + 14, 5), (8 + 26, 9)):
        data = pack({}, {offset: value, 6: value})
        assert check(data) == (True, "accepted") and why_not_canonical(unpack(data)), offset
    data = pack({}, {8 + 17: 0x42, 8 + 18: 0x42, 6: 0x84})
    assert check(data) == (True, "accepted") and "BUS_STUCK0" in why_not_canonical(unpack(data))
    assert why_not_canonical(unpack(REFERENCE_BYTES)) is None and why_not_canonical(unpack(NONE_BYTES)) is None

    # version 2 (the inputs): pack writes 2 only when a byte 28-39 is set; the same body as
    # version 1 is the same file but for its version byte; the new rules
    data = pack({"STICK_HELD": 0x01})
    assert data[4] == 2 and data[8 + 28] == 1 and check(data) == (True, "accepted")
    assert pack(REFERENCE)[4] == 1 and pack({})[4] == 1
    assert check(pack(REFERENCE, {4: 2})) == (True, "accepted")
    ok, why = check(pack({"STICK_HELD": 0x01}, {4: 1}))
    assert not ok and "reserved in version 1" in why, why
    ok, why = check(pack({}, {8 + 35: 1, 6: 1, 4: 2}))
    assert not ok and why.endswith("a reserved byte"), why
    # v0.6: the MMU's byte (33: port B's bit n held, as the MMU sees it) and the extra banks' bits (4: the
    # third extra bank, 5: all of them) in RAM_MISSING and RAM_STUCK_AT
    data = pack({"MMU": 0xB7})
    assert data[4] == 2 and data[8 + 33] == 0xB7 and check(data) == (True, "accepted")
    refuses({"MMU": 0x08}, "outside its mask")
    refuses({"MMU": 0x40}, "outside its mask")
    refuses({"MMU": 0x01, "FLAGS1": 0x08}, "PB0 held high and low")
    pack({"MMU": 0x04, "FLAGS1": 0x08})
    data = pack({"RAM_STUCK_AT": 0x10, "RAM_STUCK0": 0x08})
    assert data[4] == 1 and data[8 + 21] == 0x10 and check(data) == (True, "accepted")
    assert check(pack({"RAM_MISSING": 0x20}))[0] and check(pack({"RAM_MISSING": 0x3F}))[0]
    refuses({"RAM_MISSING": 0x40}, "outside its mask")
    refuses({"RAM_STUCK_AT": 0x80, "RAM_STUCK0": 1}, "outside its mask")
    refuses({"RAM_FLAKY_AT": 0x10, "RAM_FLAKY": 1}, "outside its mask")   # the flaky group: the main banks only
    refuses({"RAM_STUCK_AT": 0x20}, "no bit to apply")
    for name, value in (("GTIA_IN", 0x37), ("KEY_HELD", 0xBF), ("KEY_KR2", 0x07), ("STICK_HELD", 0xFF)):
        assert check(pack({name: value}))[0], name
    pack({"KEY_KR2": 0x08})
    pack({"GTIA_IN": 0x08 | 0x30})                        # the console keys dead, fire held: no conflict
    pack({"STICK_WORN": 0x0F, "WORN_TIME": 4, "STICK_HELD": 0x01})
    refuses({"GTIA_IN": 0x40}, "outside its mask")
    refuses({"KEY_HELD": 0x40}, "outside its mask")
    refuses({"KEY_HELD": 0x21}, "without bit 7")
    refuses({"WORN_TIME": 4}, "WORN_TIME set without STICK_WORN")
    refuses({"WORN_TIME": 8, "STICK_WORN": 1}, "outside its mask")
    refuses({"KEY_KR2": 0x09}, "the keyboard dead")
    refuses({"KEY_KR2": 0x08, "KEY_HELD": 0xA1}, "the keyboard dead")
    refuses({"GTIA_IN": 0x09}, "the console keys dead")

    # the commands' exit codes: show 0, 1, 2, 3; make refuses a field or a --raw offset given twice
    import contextlib
    import io
    import os
    import tempfile
    with tempfile.TemporaryDirectory() as d, contextlib.redirect_stdout(io.StringIO()) as out:
        name = os.path.join(d, "t.flt")
        assert cmd_make([name, "FLAGS0=0x90", "OS_FLAKY_AT=4", "OS_FLAKY=1", "RAM_STUCK_AT=0x0F", "F_RAM_STUCK0=8"]) == 0
        with open(name, "rb") as f:
            assert f.read() == REFERENCE_BYTES
        assert cmd_show([name]) == 0
        assert cmd_make([name, "FLAGS0=0x90", "--raw", "4=3"]) == 0 and cmd_show([name]) == 1
        # make --raw says so when the file it was told to write is not canonical; still exit 0
        assert cmd_make([name, "--raw", "11=30", "--raw", "6=30"]) == 0
        assert out.getvalue().endswith("accepted\n    not canonical: PIA_LATE set without PIA_SEL & $08: nothing uses it\n")
        said = len(out.getvalue())
        assert cmd_show([name]) == 3 and "not canonical: PIA_LATE" in out.getvalue()[said:]
        said = len(out.getvalue())
        assert cmd_make([name, "FLAGS0=0x90", "--raw", "8=0x91"]) == 0   # refused by the core: no such line
        assert "not canonical" not in out.getvalue()[said:] and "refused" in out.getvalue()[said:]
        said = len(out.getvalue())
        assert cmd_make([name, "FLAGS0=0x90"]) == 0 and "not canonical" not in out.getvalue()[said:]
        # a path that can't be written: exit 2 and one line, no traceback
        said = len(out.getvalue())
        assert cmd_make([os.path.join(d, "no-such-dir", "t.flt"), "FLAGS0=0x90"]) == 2
        assert out.getvalue()[said:].startswith("make: ") and out.getvalue()[said:].count("\n") == 1
        assert cmd_make([d, "FLAGS0=0x90"]) == 2                          # a directory
        assert cmd_show([os.path.join(d, "missing.flt")]) == 2 and "show: " in out.getvalue()
        os.remove(name)
        assert cmd_make([name, "--raw", "4=2", "--raw", "4=3"]) == 2 and "--raw offset 4 is given twice" in out.getvalue()
        assert cmd_make([name, "--raw", "4=2", "--raw", "0x04=3"]) == 2
        assert cmd_make([name, "FLAGS0=1", "F_FLAGS0=1"]) == 2 and "FLAGS0 is given twice" in out.getvalue()
        assert cmd_make([name, "PIA_LATE=30"]) == 2 and not os.path.exists(name)

    # raw: no check, no new sum
    bad = pack(REFERENCE, {4: 3})
    assert bad[:4] + bad[5:] == REFERENCE_BYTES[:4] + REFERENCE_BYTES[5:] and bad[4] == 3
    refuses_raw = [{48: 0}, {-1: 0}, {0: 256}]
    for raw in refuses_raw:
        try:
            pack({}, raw)
        except ValueError:
            continue
        raise AssertionError(f"pack({{}}, {raw}) wasn't refused")

    print("flt: selftest OK")
    return 0


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    if argv and argv[0] == "make":
        return cmd_make(argv[1:])
    if argv and argv[0] == "show":
        return cmd_show(argv[1:])
    print(__doc__.split("\n\n")[1])
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
