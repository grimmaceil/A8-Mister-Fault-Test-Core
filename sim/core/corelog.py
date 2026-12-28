"""The whole-core bench's raw log (tb_core's core.log) to sim.py-format events, screens
from ANTIC's fetches, serial lines from the SIO_OUT pin and from SEROUT, and reports.

The raw log, one event a line, decimal fields; c is the Atari cycle from the reset's release:
    R k                    the reset released at clk_sys count k
    F b0 ... b39           the latched fault vector's 40 bytes (fault_config's CONFIG; 28 before .flt v2)
    E c pc                 the cartridge's entry: the first opcode fetch in $A000-$BFFF
    L c                    the Incognito's lock: the first write to $D380 with bit 7 set (T0 with --t0 lock)
    W c addr data taken    a CPU write to $D000-$D7FF; taken: the chip's faulted write enable
    D c addr raw seen      a CPU read in the reads range: the bus byte and what the CPU got
    P c pc op a x y s p    an opcode fetch in a PC window
    N k c                  snap k's window starts (one NTSC frame of ANTIC's fetches)
    A k c addr data        an ANTIC fetch in snap k's window
    S c v, C c v           SIO_OUT, SIO_CMD changed to v
    I c code               an info popup (fault_file: 1 loaded, 2 REFUSED, 3 no faults, 4 ACTIVE)
    K c code ext down      a key applied
    H c                    a heartbeat
    M addr i written dmaread peek   the DMA test
    X c pc                 the end, with the last opcode fetch's address
"""

import importlib.util
import sys
from bisect import bisect_right
from dataclasses import dataclass, field
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
from corecase import CPS, FRAME_CYCLES  # noqa: E402

# tools/sim.py's event registers (at the diag repo's 2130172, tools/sim.py:874-880), in its order:
# a write there is an event when its value differs from the last one written (:881-882)
SIMPY_REGS = (0xD01A, 0xD200, 0xD201, 0xD01F, 0xD40E, 0xD400,
              0xD402, 0xD403, 0xD302, 0xD301, 0xD017, 0xD018,
              0xD012, 0xD013, 0xD014, 0xD015, 0xD401, 0xD409,
              0xD016, 0xD019, 0xD01B, 0xD404, 0xD405,
              0xD000, 0xD001, 0xD002, 0xD003, 0xD008, 0xD009, 0xD00A, 0xD00B,
              0xD00D, 0xD00E, 0xD00F, 0xD010, 0xD011,
              0xD202, 0xD203, 0xD204, 0xD205, 0xD206, 0xD207, 0xD208)
LINE_CYCLES = 114
COLBK, DMACTL, DLISTL, DLISTH, CONSOL = 0xD01A, 0xD400, 0xD402, 0xD403, 0xD01F
AUDF3, AUDF4, SEROUT, SKCTL = 0xD204, 0xD206, 0xD20D, 0xD20F
PORTB, PBCTL = 0xD301, 0xD303


@dataclass
class CoreLog:
    reset_clk: int = None
    faults: bytes = b""
    entry: tuple = None
    lock: int = None
    end: tuple = None
    writes: list = field(default_factory=list)      # (c, addr, data, taken)
    reads: list = field(default_factory=list)       # (c, addr, raw, seen)
    pcs: list = field(default_factory=list)         # (c, pc, op, a, x, y, s, p)
    snaps: dict = field(default_factory=dict)       # k -> the window's first cycle
    antic: dict = field(default_factory=dict)       # k -> [(c, addr, data)]
    sio: list = field(default_factory=list)         # (c, v)
    cmd: list = field(default_factory=list)
    info: list = field(default_factory=list)        # (c, code)
    keys: list = field(default_factory=list)        # (c, code, ext, down)
    heartbeats: list = field(default_factory=list)
    dma: list = field(default_factory=list)         # (addr, i, written, dmaread, peek)


def parse_log(path):
    log = CoreLog()
    for line in Path(path).read_text(encoding="ascii").splitlines():
        f = line.split()
        if not f:
            continue
        k, v = f[0], [int(x) for x in f[1:]]
        if k == "R":
            log.reset_clk = v[0]
        elif k == "F":
            log.faults = bytes(v)
        elif k == "E":
            log.entry = (v[0], v[1])
        elif k == "L":
            log.lock = v[0]
        elif k == "W":
            log.writes.append(tuple(v))
        elif k == "D":
            log.reads.append(tuple(v))
        elif k == "P":
            log.pcs.append(tuple(v))
        elif k == "N":
            log.snaps[v[0]] = v[1]
        elif k == "A":
            log.antic.setdefault(v[0], []).append((v[1], v[2], v[3]))
        elif k == "S":
            log.sio.append((v[0], v[1]))
        elif k == "C":
            log.cmd.append((v[0], v[1]))
        elif k == "I":
            log.info.append((v[0], v[1]))
        elif k == "K":
            log.keys.append(tuple(v))
        elif k == "H":
            log.heartbeats.append(v[0])
        elif k == "M":
            log.dma.append(tuple(v))
        elif k == "X":
            log.end = (v[0], v[1])
        else:
            raise ValueError(f"{path}: unknown line {line!r}")
    return log


def _t0(log, t0):
    if t0 is not None:
        return t0
    return log.entry[0] if log.entry else 0


def simpy_events(log, t0=None):
    """The writes to sim.py's registers whose value differs from the last one written there:
    (line, reg, value), line = (cycle - t0) // 114, t0 the cartridge's entry by default."""
    t0 = _t0(log, t0)
    last, out = {}, []
    pbctl = 0x3C                  # sim.py's PBCTL when never written
    for c, a, d, _ in log.writes:
        if a == PBCTL:
            pbctl = d
        if a == PORTB and not pbctl & 4:
            continue              # DDRB: sim.py keeps it apart, no event (at 2130172, tools/sim.py:853-855)
        if a in SIMPY_REGS and last.get(a) != d:
            out.append(((c - t0) // LINE_CYCLES, a, d))
        last[a] = d
    return out


def _last_before(log, reg, c, default=None):
    v = default
    for wc, a, d, _ in log.writes:
        if wc >= c:
            break
        if a == reg:
            v = d
    return v


def char(c):
    """A screen byte as tools/sim.py's screen() shows it (at 2130172, tools/sim.py:1033-1075)."""
    ch = c & 0x7F
    ch = chr(ch + 32) if ch < 64 else "^v[]"[ch - 0x5C] if 0x5C <= ch < 0x60 else "~"
    if c & 0x80 and ch.isalpha():
        return ch.lower()
    if c & 0x80 and ch == " ":
        return "#"
    return ch


def screens(log, t0=None):
    """Each snap's screen from ANTIC's own fetches: (seconds from t0, COLBK, rows or a note).
    The display list from DLISTH:DLISTL as last written before the window, walked through
    the window's fetched bytes (the first fetch of each address); a byte not fetched is '?'."""
    t0 = _t0(log, t0)
    out = []
    for k in sorted(set(log.snaps) | set(log.antic)):
        fetches = log.antic.get(k, [])
        start = log.snaps.get(k, fetches[0][0] if fetches else 0)
        secs = (start - t0) / CPS
        colbk = _last_before(log, COLBK, start, 0)
        dmactl = _last_before(log, DMACTL, start, 0)
        if not dmactl & 0x20:
            out.append((secs, colbk, "(ANTIC DMA off)"))
            continue
        mem = {}
        for _, a, d in fetches:
            mem.setdefault(a, d)
        lo, hi = _last_before(log, DLISTL, start), _last_before(log, DLISTH, start)
        if lo is None or hi is None:
            out.append((secs, colbk, "(no display list written)"))
            continue
        dl = lo | hi << 8
        width = {1: 32, 2: 40, 3: 48}.get(dmactl & 3, 40)
        rows, addr = [], 0

        def peek(a):
            return mem.get(a & 0xFFFF)
        for _ in range(64):
            op = peek(dl)
            if op is None:
                rows.append(f"(display list byte ${dl:04X} not fetched)")
                break
            if op == 0x41:                       # JVB
                break
            if op & 0x0F == 0:                   # blank lines
                dl += 1
                continue
            if op & 0x0F == 1:                   # JMP
                a1, a2 = peek(dl + 1), peek(dl + 2)
                if a1 is None or a2 is None:
                    break
                dl = a1 | a2 << 8
                continue
            if op & 0x40:                        # LMS
                a1, a2 = peek(dl + 1), peek(dl + 2)
                addr = (a1 or 0) | (a2 or 0) << 8
                dl += 3
            else:
                dl += 1
            if op & 0x0F == 2:
                row = "".join("?" if peek(addr + i) is None else char(peek(addr + i)) for i in range(width))
                rows.append(row.rstrip())
                addr += width
            else:
                rows.append(f"(mode {op & 0x0F})")
        out.append((secs, colbk, rows))
    return out


def _esc(b):
    return chr(92) + f"x{b:02X}"   # a backslash, x, two hex digits: sim.py's form


def _lines(data):
    """Bytes to lines split at CR LF; a byte outside printable ASCII, or a backslash, as a backslash, x and its hex;
    a last line with no CR LF as '(cut) <text>'."""
    out, cur = [], bytearray()
    i = 0
    while i < len(data):
        if data[i] == 0x0D and i + 1 < len(data) and data[i + 1] == 0x0A:
            out.append(cur)
            cur = bytearray()
            i += 2
            continue
        cur.append(data[i])
        i += 1
    text = ["".join(chr(b) if 32 <= b < 127 and b != 0x5C else _esc(b) for b in l) for l in out]
    if cur:
        text.append("(cut) " + "".join(chr(b) if 32 <= b < 127 and b != 0x5C else _esc(b) for b in cur))
    return text


def serial_bytes_pin(log):
    """8N1 bytes from the SIO_OUT transitions: [(start cycle, byte)]. The bit time is
    2 x (AUDF4:AUDF3 + 7) cycles from the last AUDF3/AUDF4 writes before the start bit
    (the rate tools/sim.py's BADCLOCK names)."""
    if not log.sio:
        return []
    cs = [c for c, _ in log.sio]
    vs = [v for _, v in log.sio]

    def level(c):
        i = bisect_right(cs, c) - 1
        return vs[i] if i >= 0 else 1
    out, i = [], 0
    while i < len(log.sio):
        c, v = log.sio[i]
        if v != 0 or (i > 0 and vs[i - 1] == 0):
            i += 1
            continue
        f3, f4 = _last_before(log, AUDF3, c, 0), _last_before(log, AUDF4, c, 0)
        bit = 2 * ((f4 << 8 | f3) + 7)
        if level(c + bit // 2) != 0:              # a glitch, not a start bit
            i += 1
            continue
        b = sum(level(c + bit * j + bit * 3 // 2) << j for j in range(8))
        out.append((c, b))
        stop = c + bit * 9 + bit // 2
        while i < len(log.sio) and log.sio[i][0] <= stop:
            i += 1
    return out


def serial_pin(log):
    return _lines(bytes(b for _, b in serial_bytes_pin(log)))


def serial_serout(log):
    """The bytes written to SEROUT ($D20D), but not while SKCTL ($D20F) bits 1:0 are 00
    (a byte written in init mode is never sent: tools/sim.py's rule, at 2130172 :190-194)."""
    skctl, data = 0, bytearray()
    for _, a, d, _ in log.writes:
        if a == SKCTL:
            skctl = d
        elif a == SEROUT and skctl & 3:
            data.append(d)
    return _lines(bytes(data))


def load_simpy(diag):
    """<diag>/tools/sim.py as a module, with sys.dont_write_bytecode True while importing
    (no __pycache__ in the diag repo)."""
    path = Path(diag) / "tools" / "sim.py"
    old = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location("diag_sim", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
    finally:
        sys.dont_write_bytecode = old
    return mod


def screen_text(secs, colbk, rows):
    """One of screens()'s screens as text lines, as sim.py prints a screen."""
    t = f"{secs:.1f}" if abs(secs * 10 - round(secs * 10)) < 1e-3 else f"{secs:.3f}"   # sim.py's .1f when exact
    head = f"--- screen at {t} s  COLBK ${colbk:02X}"
    if isinstance(rows, str):
        return [head, rows]
    return [head] + [f"{i:2}|{r}" for i, r in enumerate(rows)]


def write_reports(log, out, simpy=None, t0=None):
    """events-simpy.txt, screens.txt, serial.txt, pc.txt, reads.txt and report.txt in out."""
    out = Path(out)
    t = _t0(log, t0)
    ev = simpy_events(log, t)
    (out / "events-simpy.txt").write_text("".join(f"{ln} {r:04X} {v:02X}\n" for ln, r, v in ev))
    scr = screens(log, t)
    (out / "screens.txt").write_text("".join(l + "\n" for s in scr for l in screen_text(*s)))
    pin, ser = serial_pin(log), serial_serout(log)
    pin_bytes = serial_bytes_pin(log)
    sl = [f"pin: {len(pin_bytes)} bytes"] + [f"pin: {l}" for l in pin]
    sl += [f"serout: {l}" for l in ser]
    (out / "serial.txt").write_text("\n".join(sl) + "\n")
    (out / "pc.txt").write_text("".join(
        f"{(p[0] - t) / CPS:.6f} ${p[1]:04X} {p[2]:02X}  A={p[3]:02X} X={p[4]:02X} Y={p[5]:02X} S={p[6]:02X} P={p[7]:02X}\n"
        for p in log.pcs))
    (out / "reads.txt").write_text("".join(
        f"{(r[0] - t) / CPS:.6f} ${r[1]:04X} bus ${r[2]:02X} cpu ${r[3]:02X}\n" for r in log.reads))
    rep = []
    case = out / "case.txt"
    if case.is_file():
        rec = [l.split() for l in case.read_text().splitlines()]
        st = sum(int(r[2]) << 16 * int(r[1]) for r in rec if r[0] == "1")
        cart = [r[1] for r in rec if r[0] == "2"]
        rep.append(f"setup: status ${st:032X} cart select {cart[0] if cart else '?'}")
    rep.append("faults: " + " ".join(f"{b:02X}" for b in log.faults))
    rep.append(f"reset released at clk_sys {log.reset_clk}")
    if log.entry:
        rep.append(f"cart entry: cycle {log.entry[0]} ({log.entry[0] / CPS:.6f} s from the release) pc ${log.entry[1]:04X}")
    else:
        rep.append("cart entry: none")
    for c, code in log.info:
        rep.append(f"info popup {code} at cycle {c}")
    rep.append(f"writes: {len(log.writes)}; sim.py events: {len(ev)}")
    if simpy is not None:
        ts = simpy.tones(ev)
        rep.append("tones: " + ", ".join(f"{s / 1000:.3f} s {n:.0f} ms AUDF {f} COLBK ${c:02X}" for s, n, f, c in ts))
        sp = simpy.speaker(ev)
        rep.append("speaker: " + ", ".join(f"{s / 1000:.3f} s {n:.0f} ms {hz:.0f} Hz" for s, n, hz in sp))
        rep.append("code: " + simpy.decode(ts))
    rep.append("serial (pin): " + " | ".join(pin))
    rep.append("serial (SEROUT): " + " | ".join(ser))
    if log.end:
        rep.append(f"end: cycle {log.end[0]} ({(log.end[0] - t) / CPS:.6f} s from T0) last opcode fetch ${log.end[1]:04X}")
    else:
        rep.append("end: none (the run did not finish)")
    timing = out / "timing.txt"
    if timing.is_file():
        marks = [l.split() for l in timing.read_text().splitlines()]
        rel = [float(m[0]) for m in marks if m[1] == "released"]
        hs = [(float(m[0]), int(m[2])) for m in marks if m[1] == "H"]
        el = [float(m[0]) for m in marks if m[1] == "elaborated"]
        if el:
            rep.append(f"speed: elaborated at {el[0]:.0f} s wall")
        if rel:
            rep.append(f"speed: released at {rel[0]:.0f} s wall (the preamble)")
        if len(hs) >= 2:
            rate = (hs[-1][0] - hs[0][0]) / ((hs[-1][1] - hs[0][1]) / CPS)
            rep.append(f"speed: {rate:.0f} s wall per Atari second (heartbeats {hs[0][1]}-{hs[-1][1]})")
    (out / "report.txt").write_text("\n".join(rep) + "\n")
