"""The whole-core bench's inputs: the status word, the Faults-page fields, keys,
the cartridge, the SDRAM image and the case file tb_core reads.

Nothing here reads a path of its own: ROMs and cartridges are given by the
caller (run_core.py takes them from the command line or the environment).
"""

from dataclasses import dataclass, field
from pathlib import Path

CPS = 1789772.5                     # NTSC machine cycles a second (3.579545 MHz / 2)
FRAME_CYCLES = 262 * 114            # one NTSC frame
REC = dict(STATUS=1, CART=2, FLT=3, T0=4, KEY=5, SNAP=6, PC=7, READS=8, STOP=9, DMATEST=10, HEARTBEAT=11,
           RTC=12, BLKHOLD=13)

# fault_inject.vhd's CHIP_<NAME>, lowercased, "_" as "-" (26-31: v0.6, the MMU's six)
CHIPS = {
    "none": 0, "os-d800-out": 1, "os-e000-out": 2, "os-f000-out": 3, "os-c000-flaky": 4,
    "os-d800-flaky": 5, "os-e000-flaky": 6, "os-f000-flaky": 7, "pokey-out": 8,
    "pokey-random-t1": 9, "pokey-t4": 10, "pia-ddr-ff": 11, "pia-out": 12, "pia-a0-0": 13,
    "pia-a0-1": 14, "pia-a1-0": 15, "pia-a1-1": 16, "gtia-coll": 17, "vcount-0": 18,
    "vcount-200": 19, "vcount-top128": 20, "cart-byte": 21, "pia-a1-0-late": 22, "pia-a1-1-late": 23,
    "antic-out": 24, "gtia-out": 25, "bank-sel": 26, "bank-open": 27, "antic-bank": 28,
    "os-in": 29, "basic-in": 30, "selftest-in": 31,
}
CHIP_MAX = 31

# PS/2 set 2 codes (code, extended), as ps2_to_atari800.vhdl maps them: the console
# keys F6 F7 F8 (:227-229), F9 and F10 (RESET, power), RALT (inverse), UP, DOWN, SPACE, RETURN, ESC and the letters and digits (:158-213).
KEYS = {"START": (0x0B, 0), "SELECT": (0x83, 0), "OPTION": (0x0A, 0),
        "F9": (0x01, 0), "F10": (0x09, 0), "RALT": (0x11, 1), "UP": (0x75, 1), "DOWN": (0x72, 1),
        "SPACE": (0x29, 0), "RETURN": (0x5A, 0), "ESC": (0x76, 0)}
KEYS.update(zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ",
                ((c, 0) for c in (0x1C, 0x32, 0x21, 0x23, 0x24, 0x2B, 0x34, 0x33, 0x43, 0x3B, 0x42, 0x4B, 0x3A,
                                  0x31, 0x44, 0x4D, 0x15, 0x2D, 0x1B, 0x2C, 0x3C, 0x2A, 0x1D, 0x22, 0x35, 0x1A))))
KEYS.update(zip("0123456789", ((c, 0) for c in (0x45, 0x16, 0x1E, 0x26, 0x25, 0x2E, 0x36, 0x3D, 0x3E, 0x46))))
KEY_HOLD_S = 0.25                   # sim.py's hold for a key (tools/sim.py:562)

# Atari800.sv's status bits (CONF_STR, :120-123, :136)
ST_MODE800 = 2                      # O[2] Machine: XL/XE, 400/800
ST_WEAK = 1                         # O[1] Exp RAM Weak Power (v0.9)
ST_NTSC = 5                         # O[5] Video mode: PAL, NTSC
ST_RAM_XL = 13                      # O[15:13] RAM XL: 64K, 128K, ...
ST_RAM_800 = 35                     # O[37:35] RAM 800: 8K 16K 32K 48K 52K 4MB
ST_RAM_BOARD = 99                   # O[101:99] RAM Board (v0.9), one field, each machine its own list
ST_OS800_16K = 110                  # O[110] 400/800 OS ROM type: 10KB, 16KB
RAM_800 = {8: 0, 16: 1, 32: 2, 48: 3, 52: 4}
# Every RAM expansion of the menu but the Incognito: --exp's name -> (machine, field, value)
EXPANSIONS = {
    **{n: ("xl", ST_RAM_XL, i + 1) for i, n in enumerate(("128k", "320k-compy", "320k-rambo", "576k-compy", "576k-rambo", "1mb", "4mb-axlon-xl"))},
    **{n: ("xl", ST_RAM_BOARD, i + 1) for i, n in enumerate(("256k-rambo", "256k-newell", "4mb-newell", "576k-hias"))},
    "4mb-axlon": ("400800", ST_RAM_800, 5),
    **{n: ("400800", ST_RAM_BOARD, i + 1) for i, n in enumerate(("64k-mosaic", "64k-claus", "128k-axlon", "256k-axlon", "1mb-axlon", "256k-byrd"))},
}

# The Faults page's fields in the status (fault_config.vhd:129-130) and in the CONFIG word
# (15:11 chip, 10:9 RAM fault, 8:6 bank, 5:3 data bit, 2:1 empty reads, 0 spare):
# (status low bit, CONFIG low bit, width)
F_CHIP, F_RAM, F_BANK, F_DBIT, F_EMPTY = (123, 11, 5), (121, 9, 2), (118, 6, 3), (107, 3, 3), (116, 1, 2)
RAMFAULTS = {"none": 0, "stuck0": 1, "stuck1": 2, "missing": 3}
BANKS = {"all": 0, "1": 1, "2": 2, "3": 3, "4": 4, "x1": 5, "xall": 6}   # x1: the third extra bank; xall: every extra bank
EMPTIES = {"hw": 0, "last": 1, "ff": 2, "random": 3}

# .car types (Main_MiSTer's table, support/atari8bit/atari800.cpp:141, :178-179, :205; its modes
# :38-42; read from a copy of master, not Mike's 2026-09-05 binary: not checked):
# type -> (CART1_SELECT_IN, the image's size)
CAR_TYPES = {1: (0x01, 8 * 1024), 41: (0x02, 128 * 1024), 42: (0x03, 1024 * 1024), 75: (0x10, 1024 * 1024)}

# The SDRAM image's byte addresses (the plan's SDRAM table)
SD_RAM, SD_RAM_LEN = 0x000000, 0x10000      # Main_MiSTer's cold reboot, atari800.cpp:286-296
SD_ERASE, SD_ERASE_LEN = 0x700000, 0x10000  # Atari800.sv:478-489 erases DMA 0x270xxxx with $FF
SD_BASIC = 0x700000                          # index 5, Atari800.sv:870, :883
SD_OS16 = 0x704000                           # index 4, Atari800.sv:868, :881
SD_OS10 = 0x709800                           # index 6, Atari800.sv:872, :882 (+14'h1800)
SD_CART = 0x800000                           # index 8, Atari800.sv:888, :896
SD_FLASH, SD_FLASH_LEN = 0x1000000, 0x80000  # index 3 in the test core: the Incognito's flash, rom_upload_addr


def seconds_to_cycles(s):
    """Atari cycles in s seconds: int(s * CPS + 0.5), halves round up."""
    return int(s * CPS + 0.5)


def machine_status(machine, ram, os16k=False):
    """The status word's machine bits for Mike's saved settings (NTSC, CPU 1x, PokeyMax
    Off, VBXE Disabled, SIO Emu, bootX Enabled: every other bit 0)."""
    if machine == "incognito":       # Machine 400/800, RAM 800 = Incognito (value 6): the board has its own sizes
        return 1 << ST_MODE800 | 1 << ST_NTSC | 6 << ST_RAM_800
    if machine == "400800":
        if ram not in RAM_800:
            raise ValueError(f"RAM 800 is 8, 16, 32, 48 or 52K, not {ram}")
        return 1 << ST_MODE800 | 1 << ST_NTSC | RAM_800[ram] << ST_RAM_800 | int(bool(os16k)) << ST_OS800_16K
    if os16k:
        raise ValueError("os16k is a 400/800 setting")
    if machine == "xl":
        if ram != 64:
            raise ValueError(f"the XL is 64K, not {ram}")
        return 1 << ST_NTSC
    if machine == "xe":
        if ram != 128:
            raise ValueError(f"the 130XE is 128K, not {ram}")
        return 1 << ST_NTSC | 1 << ST_RAM_XL
    raise ValueError(f"machine is 400800, xl or xe, not {machine!r}")


def expansion_status(machine, status, exp):
    """status with the expansion exp's field set."""
    m, field, value = EXPANSIONS[exp]
    if m != machine:
        raise ValueError(f"{exp} is for --machine {m}, not {machine}")
    return status & ~(7 << field) | value << field


def _code(table, name, what):
    if name is None:
        return 0
    key = str(name).lower()
    if key not in table:
        raise ValueError(f"{what} is one of {', '.join(table)}, not {name!r}")
    return table[key]


def fault_status(fault=None, ramfault=None, bank=None, dbit=None, empty=None):
    """The Faults page's status bits: 127:123 chip, 122:121 RAM fault, 120:118 bank,
    109:107 data bit, 117:116 empty reads. fault is None, a chip code "0"-"31", a CHIPS
    name, or "0x" and a 16-bit CONFIG word (then the other four must be None)."""
    fields = {F_CHIP: 0, F_RAM: 0, F_BANK: 0, F_DBIT: 0, F_EMPTY: 0}
    if fault is not None and str(fault).lower().startswith("0x"):
        if any(v is not None for v in (ramfault, bank, dbit, empty)):
            raise ValueError("a CONFIG word gives every field: no --ramfault, --bank, --dbit or --empty with it")
        cfg = int(str(fault), 16)
        if not 0 <= cfg <= 0xFFFF:
            raise ValueError(f"CONFIG is 16 bits, not {fault}")
        if cfg & 1:
            raise ValueError("CONFIG bit 0 is spare and 0")
        for f in fields:
            fields[f] = cfg >> f[1] & ((1 << f[2]) - 1)
    else:
        if fault is not None:
            s = str(fault).lower()
            fields[F_CHIP] = int(s) if s.isdigit() else _code(CHIPS, s, "the chip fault")
        fields[F_RAM] = _code(RAMFAULTS, ramfault, "the RAM fault")
        fields[F_BANK] = _code(BANKS, bank, "the RAM bank")
        if dbit is not None:
            if not 0 <= int(dbit) <= 7:
                raise ValueError(f"the data bit is 0-7, not {dbit}")
            fields[F_DBIT] = int(dbit)
        fields[F_EMPTY] = _code(EMPTIES, empty, "empty reads")
    if fields[F_CHIP] > CHIP_MAX:
        raise ValueError(f"chip faults go to {CHIP_MAX}, not {fields[F_CHIP]}")
    if fields[F_BANK] > 6:
        raise ValueError(f"the RAM bank is 0-6, not {fields[F_BANK]}")
    return sum(v << f[0] for f, v in fields.items())


def car_payload(data):
    """(CART1_SELECT_IN, the image) from a .car file's bytes: the 16-byte header
    stripped (Main_MiSTer atari800.cpp:642), the type big-endian at bytes 4-7."""
    if data[:4] != b"CART":
        raise ValueError("not a .car file (no CART magic)")
    t = int.from_bytes(data[4:8], "big")
    if t not in CAR_TYPES:
        raise ValueError(f".car type {t} is not one the bench maps (1, 41, 42, 75)")
    sel, size = CAR_TYPES[t]
    img = bytes(data[16:])
    if len(img) != size:
        raise ValueError(f".car type {t} is {size} bytes, this one {len(img)}")
    return sel, img


def _put(image, addr, data):
    """Bytes at a byte address into the word image (word w: bytes 2w bits 7:0, 2w+1 bits 15:8)."""
    if addr % 2 or len(data) % 2:
        raise ValueError("the image takes whole words")
    for i in range(0, len(data), 2):
        image[(addr + i) // 2] = data[i] | data[i + 1] << 8


def sdram_image(machine, os_rom, car, basic=None):
    """The words Main_MiSTer's downloads and Atari800.sv's erase leave in SDRAM: word -> value."""
    image = {}
    _put(image, SD_RAM, bytes([0xFF, 0x00]) * (SD_RAM_LEN // 2))
    _put(image, SD_ERASE, b"\xff" * SD_ERASE_LEN)
    if basic is not None:
        if len(basic) != 8192:
            raise ValueError(f"BASIC is 8K, this one {len(basic)} bytes")
        _put(image, SD_BASIC, basic)
    n = len(os_rom)
    if machine == "incognito":       # no OS ROM chips on that board: os_rom is its 512K flash image, BIOS and OS slots
        if n != SD_FLASH_LEN:
            raise ValueError(f"an Incognito's flash image is 512K, this one {n} bytes")
        _put(image, SD_FLASH, os_rom)
    elif machine == "400800" and n == 10240:
        _put(image, SD_OS10, os_rom)
    elif machine in ("400800", "xl", "xe") and n == 16384:
        _put(image, SD_OS16, os_rom)
    else:
        raise ValueError(f"an OS ROM for {machine} is " + ("10K or 16K" if machine == "400800" else "16K")
                         + f", this one {n} bytes")
    _put(image, SD_CART, car)
    return image


def write_mem(path, image):
    """The memory image as records 'w n v1 ... vn' (n <= 32, contiguous words, ascending)."""
    lines = []
    words = sorted(image)
    i = 0
    while i < len(words):
        j = i
        while j + 1 < len(words) and words[j + 1] == words[j] + 1 and j + 1 - i < 32:
            j += 1
        lines.append(f"{words[i]} {j - i + 1} " + " ".join(str(image[w]) for w in words[i:j + 1]))
        i = j + 1
    Path(path).write_text("\n".join(lines) + "\n", encoding="ascii", newline="\n")


def rtc_word(s):
    """'YYMMDDhhmmssW' (W the weekday as Main_MiSTer sends it, 0 = Sunday) to hps_io's RTC[55:0], BCD:
    7:0 s, 15:8 min, 23:16 h, 31:24 day, 39:32 month, 47:40 year, 55:48 weekday (ultime.vhdl's rtc_in)."""
    if len(s) != 13 or not s.isdigit():
        raise ValueError(f"the clock is YYMMDDhhmmssW, not {s!r}")
    return int(s[12] + s[:12], 16)


def parse_keys(spec):
    """'NAME:T[:HOLD],...' to (cycle, code, ext, down) events, sorted. T and HOLD in seconds
    (HOLD defaults to sim.py's 0.25 s)."""
    out = []
    if not spec:
        return out
    for item in spec.split(","):
        parts = item.strip().split(":")
        if len(parts) not in (2, 3):
            raise ValueError(f"a key is NAME:T[:HOLD], not {item!r}")
        name = parts[0].upper()
        if name not in KEYS:
            raise ValueError(f"key {parts[0]!r} is not one of {', '.join(KEYS)}")
        t = float(parts[1])
        hold = float(parts[2]) if len(parts) == 3 else KEY_HOLD_S
        code, ext = KEYS[name]
        out.append((seconds_to_cycles(t), code, ext, 1))
        out.append((seconds_to_cycles(t + hold), code, ext, 0))
    return sorted(out)


@dataclass
class Case:
    status: int
    cart: int
    flt: bytes = b""
    t0: int = 0                      # 0: the reset release, 1: the cartridge's entry, 2: the Incognito's lock
    rtc: int = 0                     # hps_io's RTC[63:0], sent once (bit 64 toggled) with the settings; 0: never sent
    blk_hold: bool = False           # the control: the Incognito's BLK is never cleared
    keys: list = field(default_factory=list)
    snaps: list = field(default_factory=list)
    pcs: list = field(default_factory=list)
    reads: tuple = None
    stop: int = 0
    dmatest: bool = False
    heartbeat: int = 178977


def write_case(path, case):
    """The case file: one record a line, decimal integers, in REC's order."""
    r = REC
    lines = [f"{r['STATUS']} {i} {case.status >> 16 * i & 0xFFFF}" for i in range(8)]
    lines.append(f"{r['CART']} {case.cart}")
    if len(case.flt) > 4096:
        raise ValueError("a .flt file is at most 4096 bytes here")
    lines += [f"{r['FLT']} {b}" for b in case.flt]
    lines.append(f"{r['T0']} {case.t0}")
    if len(case.keys) > 256:
        raise ValueError("at most 256 key events")
    lines += [f"{r['KEY']} {c} {code} {ext} {down}" for c, code, ext, down in case.keys]
    if len(case.snaps) > 64:
        raise ValueError("at most 64 snaps")
    lines += [f"{r['SNAP']} {c}" for c in case.snaps]
    if len(case.pcs) > 16:
        raise ValueError("at most 16 PC windows")
    lines += [f"{r['PC']} {a} {b}" for a, b in case.pcs]
    if case.reads is not None:
        lines.append(f"{r['READS']} {case.reads[0]} {case.reads[1]}")
    lines.append(f"{r['STOP']} {case.stop}")
    if case.dmatest:
        lines.append(f"{r['DMATEST']} 1")
    lines.append(f"{r['HEARTBEAT']} {case.heartbeat}")
    if case.rtc:
        lines += [f"{r['RTC']} {i} {case.rtc >> 16 * i & 0xFFFF}" for i in range(4)]
    if case.blk_hold:
        lines.append(f"{r['BLKHOLD']} 1")
    Path(path).write_text("\n".join(lines) + "\n", encoding="ascii", newline="\n")
