#!/usr/bin/env python3
"""incognito.vhd against the Incognito's own logic, JED 2.0.

    python sim/incog.py EQ [--seeds N] [--states N] [--random N] [--plant]

EQ is the equations file decoded from Incognito_031021.jed (the maker's
firmware download; md5 080f446ca1b0fe6a707f5a34c73d9483). It is the board
maker's logic, so it is not in this repository: the test takes its path, or
INCOG_EQ names it. Without it the test says so and exits 2. To make it:

    python -I sim/incog_xcdec.py xc9500xl.txt Incognito_031021.jed sim/incog.pins > incog.eq

xc9500xl.txt is Project Combine's fuse database for the XC9500XL family (its
repository's databases folder; md5 d5155545886abf45bf0ec4bd747894b5 was used),
incog.pins the pin names from the board's schematic. The result's md5 is
b7166c2b28fe9c9c090840b24389b492.

What runs: one list of bus cycles (address, data, write, ANTIC's cycle, RD4,
RD5, RESET, power-on) goes to rtl/common/a8core/incognito.vhd in GHDL
(sim/tb_incognito.vhd) and to the equations, evaluated here term by term as
decoded. Every cycle's outputs are compared; "0 differences" is the pass.

    part 1  register states x a sweep of reads: each state is reached by
            writes after a RESET (so it is one the board can be in), then
            every page x 12 low bytes is read, twice with RD4, RD5 and the
            ANTIC cycle drawn anew, and $4000-$CFFF's first and last byte
            of each page with all eight;
    part 2  random cycles, half of them at the board's registers.

Both parts are made once for each seed (1 to --seeds, default 4; 60 states
and 100,000 random cycles each), and the seeds run side by side.

Compared, each cycle: IO (U7 on), CI_OUT (base RAM), nRAM0/nRAM1 with the
bank lines RAA14, P92, P93, RAA17, RAA18, nROM with ROA18-13 and P34 (the
flash's A12), S4, S5, and the CPLD's own data byte with its output enable.

Held constant in the equations, because the core has no such part (the
README's "left out" list): REF = 1 (no refresh cycles), nEXTSEL = 1, MPD = 1,
MAP = 1, $D380 bit 5 = 0 (the I/O shadow) and $D381 bit 2 = 0 (PBI/CF).
Not compared: GBA/nGBA (the data buffer towards the motherboard), nRD, nWE,
nWER (no flash writes), the CompactFlash strobes, and SDI/SCLK/SPI_CE: the
clock chip is the core's own DS1305 at the same address.
The address latches on PHI1W and the HALT latch are taken as the cycle's own
address and "ANTIC's cycle": no ns timing is modelled.

--plant runs the same list against a copy of incognito.vhd with one error
put in (BLK's write accepts D5 = 1): the pass is "found".
"""
import multiprocessing
import os
import random
import re
import subprocess
import sys
from pathlib import Path

import run   # GHDL's path, flags and work folder: one place

ROOT = run.ROOT
ENTITY = "rtl/common/a8core/incognito.vhd"
TB = "sim/tb_incognito.vhd"
INPUTS = ["A%d" % i for i in range(16)] + ["D%d" % i for i in range(8)] + \
    ["RW", "REF", "nEXTSEL", "MPD", "MAP", "nRESET", "PHI2", "PHI2W", "RD4I", "RD5I", "HALT", "SDO"]
TIED = {"q3_2": 0, "q3_11": 0}            # $D381 bit 2, $D380 bit 5: parts the core leaves out
PLANT = ("d(6 downto 4)=\"101\"", "d(6)='1' and d(4)='1'")   # BLK's condition without "D5 = 0"


def py(lit):
    """A literal of a product term as Python: /x is 1-x."""
    n = lit.lstrip("/").replace(".", "_")
    return "(1-%s)" % n if lit[0] == "/" else n


def parse(path):
    """The .eq text: name -> dict(kind, inv, terms, init, clk, ce, rst, set, oe)."""
    nodes, cur = {}, None
    for line in Path(path).read_text().splitlines():
        m = re.match(r"^(\S+)  \[FB\d+ MC\d+ pin \S+\] (comb|DFF)( init(\d))?", line)
        if m:
            cur = nodes[m[1]] = dict(kind=m[2], init=int(m[4] or 0), inv=False, terms=[],
                                     clk=None, ce=None, rst="0", set="0", oe=None)
            continue
        if cur is None:
            continue
        m = re.match(r"^   \S+ = (/?)\($", line)
        if m:
            cur["inv"] = m[1] == "/"
        elif re.match(r"^        \| ", line):
            cur["terms"].append(re.sub(r" \{..\}$", "", line[10:]).split(" & "))
        elif line.startswith("   clk = "):
            cur["clk"] = line[9:].strip()
        elif line.startswith("   ce  = "):
            cur["ce"] = line[9:].strip().split(" & ")
        elif line.startswith("   rst = "):
            m = re.match(r"   rst = (\S+)  set = (\S+)", line)
            cur["rst"], cur["set"] = m[1], m[2]
        elif line.startswith("   oe  = ") and "&" in line:
            cur["oe"] = line[9:].strip().split(" & ")
    return nodes


def compile_eq(nodes):
    """The equations as one Python function cycle(S, a, d, we, antic, rd4, rd5, sdo, reset):
    the outputs before the clock edge, then S (the flip-flops, a list) stepped."""
    dffs = [n for n in nodes if nodes[n]["kind"] == "DFF"]
    v = lambda n: n.replace(".", "_")
    sop = lambda nd: ("1-(%s)" if nd["inv"] else "(%s)") % (" | ".join(" & ".join(map(py, t)) for t in nd["terms"]) or "0")
    order, seen = [], set()

    def visit(n):                           # combinational nodes, inputs first
        if n in seen or n not in nodes or nodes[n]["kind"] == "DFF":
            return
        seen.add(n)
        for t in nodes[n]["terms"]:
            for lit in t:
                visit(lit.lstrip("/"))
        order.append(n)
    for n in nodes:
        visit(n)
        for lit in (nodes[n]["ce"] or []) + (nodes[n]["oe"] or []):
            visit(lit.lstrip("/"))

    def flat(lit):                          # an async literal down to flip-flops and inputs
        n = lit.lstrip("/")
        e = "(1-nRESET)" if n == "FSR" else v(n)
        if n in nodes and nodes[n]["kind"] == "comb":
            e = "(" + " | ".join(" & ".join(flat(x) for x in t) for t in nodes[n]["terms"]) + ")"
        return "(1-%s)" % e if lit[0] == "/" else e

    L = ["def cycle(S, a, d, we, antic, rd4, rd5, sdo, reset):"]
    L += ["    A%d = a >> %d & 1" % (i, i) for i in range(16)]
    L += ["    D%d = d >> %d & 1" % (i, i) for i in range(8)]
    L += ["    RW = 1 - we; REF = nEXTSEL = MPD = MAP = PHI2 = PHI2W = 1; nRESET = 1 - reset",
          "    RD4I = rd4; RD5I = rd5; HALT = 1 - antic; SDO = sdo",
          "    " + ", ".join(v(n) for n in dffs) + " = S"]
    asyn = []
    for n in dffs:
        for what, val in ((nodes[n]["rst"], 0), (nodes[n]["set"], 1)):
            if what != "0":
                asyn.append("    if %s: %s = %d" % (flat(what), v(n), val))
    L += asyn * 2                           # twice: one async line feeds another ($D1FF's select)
    for n in dffs:                          # the latches that open in the cycle itself
        nd = nodes[n]
        if nd["clk"] == "/PHI1W":
            L.append("    if nRESET: %s = %s" % (v(n), sop(nd)))
    L.append("    q1_1 = HALT")
    L += ["    %s = %s" % (v(n), sop(nodes[n])) for n in order]
    oe = " & ".join(map(py, nodes["D7.o"]["oe"]))
    assert all(nodes["D%d.o" % i]["oe"] == nodes["D7.o"]["oe"] for i in range(8))
    L += ["    ext = 1 - (nRAM0_o & nRAM1_o); drv = " + oe,
          "    out = ((1-IO_o) << 27 | CI_OUT_o << 26 | ext << 25 | (1-nROM_o) << 24 | (1-S4_o) << 23 | (1-S5_o) << 22 | drv << 21",
          "           | " + " | ".join("D%d_o << %d" % (i, 13 + i) for i in range(8)),
          "           | ROA18_o << 12 | ROA17_o << 11 | ROA16_o << 10 | ROA15_o << 9 | ROA14_o << 8 | ROA13_o << 7 | P34_o << 6",
          "           | (1-nRAM1_o) << 5 | RAA18_o << 4 | RAA17_o << 3 | P93_o << 2 | P92_o << 1 | RAA14_o)"]
    nxt = []
    for n in dffs:                          # every edge at the cycle's end, from the values before it
        nd = nodes[n]
        if nd["clk"] in ("/PHI2W", "/PHI2") and n != "q1_1":
            e = sop(nd)
            if nd["ce"]:
                e = "(%s) if %s else %s" % (e, " & ".join(map(py, nd["ce"])), v(n))
            nxt.append((v(n), TIED.get(n, e)))
    L.append("    " + ", ".join(n for n, _ in nxt) + " = \\\n        " + ", \\\n        ".join(str(e) for _, e in nxt))
    L += asyn * 2
    L += ["    S[:] = " + ", ".join(v(n) for n in dffs), "    return out"]
    env = {}
    exec("\n".join(L), env)
    return env["cycle"], [nodes[n]["init"] for n in dffs]


# ---- the list of cycles: (addr, data, flags); flags: 0 we, 1 antic, 2 rd4, 3 rd5, 4 reset, 5 power, 6 sdo
WE, ANTIC, RD4, RD5, RESET, POWER, SDO = 1, 2, 4, 8, 16, 32, 64
LOWS = (0x00, 0x13, 0x1D, 0x33, 0x80, 0x83, 0x84, 0xBF, 0xC0, 0xE0, 0xE2, 0xFF)
ALL8 = range(0x40, 0xD0)                # the pages whose answer hangs on RD4, RD5 or ANTIC's cycle


def setup(rnd):
    """Writes that leave the board in one state: RESET, then the registers, $D380 (and the lock) last."""
    w = lambda a, d, f=0: (a, d, WE | f)
    seq = [(0, 0, RESET | (POWER if rnd.random() < .1 else 0)), (0, 0, RESET)]
    car = rnd.choice((0, RD5, RD4 | RD5))
    seq.append(w(0xD381, rnd.choice((0x00, 0x08, 0x10, 0x18, 0x40, 0x48, 0x50, 0x20, 0x60)) | rnd.choice((0, 0, 0x80))))
    seq.append(w(0xD382, rnd.choice((0x00, 0x00, 0x20, 0x20, 0x30, 0x60, 0x10))))
    seq.append(w(0xD384, rnd.choice((0x00, 0x40))))
    if rnd.random() < .7:                                   # the SDX register, before "SDX off" can hold it
        seq.append(w(0xD5E0, rnd.choice((0x00, 0x18, 0x3F, 0x40, 0x80, 0x80, 0xC0, 0x95))))
    if rnd.random() < .6:                                   # the loader's park, as BIOS 4.2 does it
        seq += [w(0xD380, rnd.choice((0x00, 0x40))), w(0xD500, 0x50 | rnd.choice((0, 1))),
                w(0xD500, rnd.choice((0xD0, 0xD0, 0x80, 0x00, 0xF0, 0xD1)), car)]
    for _ in range(rnd.randrange(4)):                       # PORTB by its control bit: DDR, latch
        seq += [w(0xD303 + 4 * rnd.randrange(8), rnd.choice((0x00, 0x04, 0x3C, 0x38))),
                w(0xD301, rnd.choice((0xFF, 0x00, 0x7F, 0xFD, 0xFE, 0xEF, rnd.randrange(256))))]
    if rnd.random() < .5:                                   # the bank register is $CFFF alone: its neighbours must not write it
        seq.append(w(rnd.choice((0xCFFF, 0xCFFF, 0xCFFF, 0xCFFE, 0xCFEF, 0xC7FF)), rnd.choice((0x00, 0x01, 0x20, 0x3F, 0x40, 0x80, 0xFF, rnd.randrange(256)))))
    if rnd.random() < .5:
        seq.append(w(0xD01D, rnd.choice((0x00, 0x04))))
    seq.append(w(0xD380, rnd.randrange(256) & ~0x20 | rnd.choice((0, 0x80, 0x80))))
    if rnd.random() < .6:                                   # after the lock: what still writes
        seq.append(w(rnd.choice((0xCFFF, 0xCFFE, 0xFFC0 + rnd.randrange(64), 0xFFC0 + rnd.randrange(40), 0xFF80 + rnd.randrange(64), 0xD5E0, 0xD301)), rnd.randrange(256)))
        seq.append(w(0xD500, rnd.choice((0xD0, 0x50)), car))
    return seq


def sweep(rnd):
    lines = []
    for p in range(256):
        for lo in LOWS:
            combos = range(0, 16, 2) if p in ALL8 and lo in (0x00, 0xFF) else (rnd.randrange(0, 16, 2), rnd.randrange(0, 16, 2))
            lines += [(p << 8 | lo, 0, f | (SDO if rnd.random() < .5 else 0)) for f in combos]
    return lines


REGS = (0xD380, 0xD381, 0xD382, 0xD383, 0xD384, 0xD301, 0xD303, 0xD305, 0xD37F, 0xD5E0, 0xD500, 0xCFFF,
        0xD01D, 0xD03D, 0xD3E2, 0xD013, 0xD033, 0xD1FF, 0xD1BF,
        0xCFFE, 0xCFEF, 0xC7FF, 0xFFBF, 0xFF80)             # just outside the Axlon ($CFFF) and Mosaic ($FFC0-$FFFF) registers


def randoms(rnd, n):
    lines = [(0, 0, RESET | POWER), (0, 0, RESET)]
    while len(lines) < n:
        r = rnd.random()
        if r < .002:
            lines += [(0, 0, RESET | POWER)] * (rnd.random() < .1) + [(0, 0, RESET)]   # power-on comes with a RESET
            continue
        a = rnd.choice(REGS) if r < .45 else 0xFFC0 + rnd.randrange(64) if r < .5 else \
            rnd.choice((0x40, 0x50, 0x80, 0xA0, 0xC0, 0xD0, 0xD1, 0xD3, 0xD5, 0xD7, 0xD8, 0xE0)) << 8 | rnd.randrange(256) if r < .8 else rnd.randrange(65536)
        d = rnd.randrange(256)
        if a == 0xD380 and rnd.random() < .85:
            d &= 0x7F                                       # the lock ends a run of register writes: keep it rare
        if a == 0xD500 and rnd.random() < .7:
            d = rnd.choice((0x50, 0xD0, 0x51, 0xD1, 0x70, 0xF0, 0x10, 0x90, 0x40, 0xC0))   # around the one pattern BLK takes
        d &= {0xD380: ~0x20, 0xD381: ~0x04}.get(a, 0xFF)    # TIED
        f = rnd.randrange(16) | (SDO if rnd.random() < .5 else 0)
        if a not in REGS and a < 0xFFC0 and rnd.random() < .7:
            f &= ~WE
        lines.append((a, d, f))
    return lines


def reference(cycle, init, lines):
    S, out = list(init), []
    for a, d, f in lines:
        if f & POWER:
            S[:] = init
            out.append(None)
            continue
        o = cycle(S, a, d, f & 1, f >> 1 & 1, f >> 2 & 1, f >> 3 & 1, f >> 6 & 1, f >> 4 & 1)
        out.append(None if f & RESET else o)
    return out


def ghdl_run(lines, entity, tag):
    work = ROOT / run.WORKDIR
    work.mkdir(parents=True, exist_ok=True)
    stim, res = work / ("incog%s.stim" % tag), work / ("incog%s.out" % tag)
    stim.write_text("".join("%04X %02X %02X\n" % l for l in lines))
    flags = [f for f in run.FLAGS if not f.startswith("--workdir")] + ["--workdir=" + str(work / ("incog" + tag))]
    (work / ("incog" + tag)).mkdir(exist_ok=True)
    for args in (["-a"] + flags + [entity, TB],
                 ["--elab-run"] + flags + ["tb_incognito", "-gSTIM=" + stim.as_posix(), "-gRES=" + res.as_posix(), "--assert-level=error"]):
        p = subprocess.run([run.GHDL] + args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if p.returncode:
            sys.exit("GHDL failed:\n" + p.stdout.decode("utf-8", "replace")[-3000:])
    return [int(x, 16) for x in res.read_text().split()]


def describe(i, line, want, got):
    names = "io base ext rom s4 s5 drv".split()
    fl = lambda o: " ".join(n for k, n in enumerate(names) if o >> (27 - k) & 1) or "-"
    det = lambda o: "%-14s q=%02X fa=%02X ra=%02X" % (fl(o), o >> 13 & 0xFF, o >> 6 & 0x7F, o & 0x3F)
    return "  cycle %d: $%04X data $%02X flags %02X\n    equations: %s\n    entity:    %s" % (i, *line, det(want), det(got))


def one(job):
    """One seed's list through both; (cycles compared, in part 1, per-output counts, the differences as text)."""
    eq, seed, states, nrand, plant = job                  # plant: False, or (the text, the text with the error)
    cycle, init = compile_eq(parse(eq))
    rnd = random.Random(seed)
    lines = []
    for _ in range(states):
        lines += setup(rnd) + sweep(rnd)
    part1 = len(lines)
    lines += randoms(rnd, nrand)
    entity = ENTITY
    if plant:
        text = (ROOT / ENTITY).read_text()
        assert text.count(plant[0]) == 1, "the planted error's place is not there exactly once"
        entity = run.WORKDIR + "/incognito_planted%d.vhd" % seed
        (ROOT / run.WORKDIR).mkdir(parents=True, exist_ok=True)
        (ROOT / entity).write_text(text.replace(*plant))
    want = reference(cycle, init, lines)
    got = ghdl_run(lines, entity, "_%d%s" % (seed, "p" * bool(plant)))
    assert len(got) == len(lines), "the testbench wrote %d lines for %d cycles" % (len(got), len(lines))
    bad = []
    for i, (w, g) in enumerate(zip(want, got)):
        if w is None:
            continue
        mask = 0x7F << 21 | (0xFF << 13 if w >> 21 & 1 else 0) | (0x7F << 6 if w >> 24 & 1 else 0) | (0x3F if w >> 25 & 1 else 0)
        if (w ^ g) & mask:
            bad.append(i)
    seen = [sum(1 for w in want if w is not None and w >> b & 1) for b in range(27, 20, -1)]
    return (sum(w is not None for w in want), sum(w is not None for w in want[:part1]), seen, len(bad),
            ["seed %d" % seed + describe(i, lines[i], want[i], got[i]) for i in bad[:3]])


def main(argv):
    opt = {"--states": 60, "--random": 100000, "--seeds": 4}
    eq, plant = os.environ.get("INCOG_EQ"), False
    it = iter(argv)
    for a in it:
        if a == "--plant":
            plant = True
        elif a in opt:
            opt[a] = int(next(it))
        else:
            eq = a
    if not eq or not Path(eq).is_file():
        print("incog: the equations file is not given (argument, or INCOG_EQ): nothing compared")
        return 2
    if run.GHDL is None:
        print(run.NO_GHDL)
        return 2
    jobs = [(eq, seed, opt["--states"], opt["--random"], plant and PLANT) for seed in range(1, opt["--seeds"] + 1)]
    with multiprocessing.Pool(len(jobs)) as pool:        # one GHDL run a seed, side by side
        res = pool.map(one, jobs)
    n, n1, bad = sum(r[0] for r in res), sum(r[1] for r in res), sum(r[3] for r in res)
    print("incog: %d cycles compared (%d in %d register states, %d random; seeds 1-%d): %d differences"
          % (n, n1, opt["--states"] * len(jobs), n - n1, len(jobs), bad))
    print("incog: cycles with each output on: " + ", ".join(
        "%s %d" % (name, sum(r[2][k] for r in res)) for k, name in enumerate("io base ext rom s4 s5 drv".split())))
    for r in res:
        print("\n".join(r[4]), end="\n" if r[4] else "")
    if plant:
        print("incog --plant: " + ("the planted error is FOUND" if bad else "the planted error is NOT found: FAIL"))
        return 0 if bad else 1
    print("incog: " + ("PASS" if not bad else "FAIL"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
