"""The whole-core bench's Python tests that need no GHDL.

    python -m unittest discover -s sim/core -p "test_*.py"
"""

import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import core_files  # noqa: E402
from core_files import ROOT, run  # noqa: E402
from corecase import (EXPANSIONS, Case, expansion_status, car_payload, fault_status, machine_status, parse_keys,  # noqa: E402
                      sdram_image, seconds_to_cycles, write_case, write_mem)


class TestBuildInputs(unittest.TestCase):
    def test_qip_sources(self):
        qip = [l for l in (ROOT / "files800.qip").read_text().splitlines() if "VHDL_FILE" in l]
        src = core_files.qip_sources()
        self.assertEqual(len(src), len(qip))
        self.assertEqual(src[0], "rtl/common/a8core/atari800core.vhd")
        self.assertEqual(src[-1], "rtl/atari800top.vhd")
        self.assertIn("rtl/fault_config.vhd", src)
        self.assertIn("rtl/fault_file.vhd", src)

    def test_every_patch_applies_once(self):  # and keeps the line count
        for rel, hunks in core_files.all_patches().items():
            text = (ROOT / rel).read_text(encoding="latin-1")
            out = run.apply_patches(text, hunks, rel)  # raises PatchError unless each matches once
            self.assertEqual(out.count("\n"), text.replace("\r\n", "\n").count("\n"), rel)

    def test_patched_paths_unique(self):
        with tempfile.TemporaryDirectory() as tmp:
            paths = core_files.patched_sources(Path(tmp))
            self.assertEqual(len(paths), len(set(paths)))
            for rel in core_files.all_patches():  # each copy under its own relative path
                self.assertIn(Path(tmp) / rel, paths)
                self.assertTrue((Path(tmp) / rel).is_file())

    def test_no_local_paths(self):
        bad = re.compile(r"\b[A-Za-z]:[\\/]|(?<![:\w])//\w|\\\\\w|\b\d{1,3}(\.\d{1,3}){3}\b|[\\/]Users[\\/]")
        files = sorted((ROOT / "sim" / "core").rglob("*"))
        self.assertTrue(any(f.parent.name == "lean" for f in files), "the lean stand-ins are checked too")
        for f in files:
            if f.suffix in (".py", ".vhd", ".md", ".mem") and f.name != "test_core_py.py":
                for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
                    self.assertIsNone(bad.search(line), f"{f.relative_to(HERE)}:{n}")


def entity_decl(text, name):
    """An entity's generics and ports, comments and case dropped, white space normalised:
    ([(generic, type, default)], [(port, mode, type, default)])."""
    t = re.sub(r"--[^\n]*", "", text).lower()
    m = re.search(r"\bentity\s+" + name.lower() + r"\s+is\b(.*?)\bend\s+(?:entity\b\s*)?(?:" + name.lower()
                  + r"\s*)?;", t, re.S)
    assert m, f"entity {name} not found"
    body = m.group(1)

    def inner(text, kw):
        k = re.search(r"\b" + kw + r"\s*\(", text)
        i = j = k.end()
        depth = 1
        while depth:
            depth += {"(": 1, ")": -1}.get(text[j], 0)
            j += 1
        return text[i:j - 1]

    def decls(s):
        out, depth, cur = [], 0, ""
        for ch in s:
            depth += {"(": 1, ")": -1}.get(ch, 0)
            if ch == ";" and depth == 0:
                out.append(cur)
                cur = ""
            else:
                cur += ch
        return [d for d in out + [cur] if d.strip()]

    def norm(s):
        return " ".join(s.replace("(", " ( ").replace(")", " ) ").split())

    port_at = re.search(r"\bport\s*\(", body).start()
    gens, ports = [], []
    if re.search(r"\bgeneric\s*\(", body[:port_at]):
        for d in decls(inner(body[:port_at], "generic")):
            names, rest = d.split(":", 1)
            ty, _, dflt = rest.partition(":=")
            gens += [(n.strip(), norm(ty), norm(dflt)) for n in names.split(",")]
    for d in decls(inner(body[port_at:], "port")):
        names, rest = d.split(":", 1)
        mode, ty = rest.split(None, 1)
        ty, _, dflt = ty.partition(":=")
        ports += [(n.strip(), mode, norm(ty), norm(dflt)) for n in names.split(",")]
    return gens, ports


class TestLean(unittest.TestCase):
    def test_lean_sources(self):
        """The lean build's sources: the full build's, each stand-in in its upstream file's place."""
        self.assertEqual(len(core_files.LEAN_STANDINS), 7)
        self.assertNotEqual(core_files.LEAN_WORKDIR, core_files.WORKDIR)
        with tempfile.TemporaryDirectory() as tmp:
            full = core_files.patched_sources(Path(tmp))
            lean = core_files.lean_sources(Path(tmp))
        rels = core_files.qip_sources() + core_files.BENCH_FILES
        self.assertEqual(len(lean), len(full))
        for rel, f, l in zip(rels, full, lean):
            if rel in core_files.LEAN_STANDINS:
                self.assertEqual(l, ROOT / core_files.LEAN_STANDINS[rel][1], rel)
            else:
                self.assertEqual(l, f, rel)
        self.assertEqual(sum(rel in core_files.LEAN_STANDINS for rel in rels), 7)

    def test_lean_ports_match(self):
        """Each stand-in declares its upstream entity's generics and ports: names, modes, types, defaults."""
        for rel, (name, standin) in core_files.LEAN_STANDINS.items():
            up = entity_decl((ROOT / rel).read_text(encoding="latin-1"), name)
            st = entity_decl((ROOT / standin).read_text(encoding="utf-8"), name)
            self.assertTrue(up[1], rel)
            self.assertEqual(st, up, standin)

    def test_lean_one_entity_each(self):
        """Each upstream file the lean build leaves out holds only the entity its stand-in replaces, no package."""
        for rel, (name, _) in core_files.LEAN_STANDINS.items():
            t = re.sub(r"--[^\n]*", "", (ROOT / rel).read_text(encoding="latin-1"))
            self.assertEqual([e.lower() for e in re.findall(r"^\s*entity\s+(\w+)\s+is\b", t, re.I | re.M)],
                             [name.lower()], rel)
            self.assertIsNone(re.search(r"^\s*package\b", t, re.I | re.M), rel)


class TestCaseInputs(unittest.TestCase):
    def test_status_mike_saved(self):  # his ATARI800_v90.CFG: 24 00 00 00 08 (xl-mode.md section 1)
        self.assertEqual(machine_status("400800", 16), 0x24 | 0x08 << 32)

    def test_status_others(self):
        self.assertEqual(machine_status("400800", 48), 0x24 | 0x18 << 32)
        self.assertEqual(machine_status("xl", 64), 0x20)
        self.assertEqual(machine_status("xe", 128), 0x20 | 1 << 13)
        for bad in (("xl", 128), ("400800", 64), ("xe", 64), ("5200", 16)):
            self.assertRaises(ValueError, machine_status, *bad)

    def test_status_expansions(self):   # v0.9: the menu's own lists, word for word
        sv = (Path(__file__).resolve().parents[2] / "Atari800.sv").read_text(encoding="utf-8").split("`else")[0]
        heads = {("xl", 13): '"H1P2O[15:13],RAM XL,64K,', ("xl", 99): '"H1P2O[101:99],RAM Board,None,',
                 ("400800", 35): '"h1P2O[37:35],RAM 800,8K,', ("400800", 99): '"h1P2O[101:99],RAM Board,None,'}
        for name, (m, field, value) in EXPANSIONS.items():
            word = sv.split(heads[m, field])[1].split(';"')[0].split(",")[value - 1]
            size, board = name.split("-")[0], (name.split("-") + [""])[1]
            self.assertEqual(word.lower(), size + (f"({board})" if board else ""))
        self.assertEqual(expansion_status("400800", machine_status("400800", 48), "4mb-axlon"), 0x24 | 0x28 << 32)
        self.assertEqual(expansion_status("xl", 0x20, "576k-hias"), 0x20 | 4 << 99)
        self.assertRaises(ValueError, expansion_status, "xl", 0x20, "4mb-axlon")

    def test_fault_chip(self):
        self.assertEqual(fault_status("12"), 12 << 123)
        self.assertEqual(fault_status("pia-out"), 12 << 123)
        self.assertEqual(fault_status("0x6000"), 12 << 123)
        self.assertEqual(fault_status("bank-sel"), 26 << 123)       # v0.6: the MMU's six, 26-31
        self.assertEqual(fault_status("selftest-in"), 31 << 123)
        self.assertEqual(fault_status("0xF800"), 31 << 123)

    def test_fault_ram(self):
        v = 1 << 121 | 2 << 118 | 3 << 107
        self.assertEqual(fault_status(None, "stuck0", "2", 3), v)
        self.assertEqual(fault_status("0x0298"), v)
        self.assertEqual(fault_status(None, "stuck0", "x1", 3), 1 << 121 | 5 << 118 | 3 << 107)   # v0.6: the extra banks
        self.assertEqual(fault_status(None, "missing", "xall"), 3 << 121 | 6 << 118)

    def test_fault_empty(self):
        self.assertEqual(fault_status(None, empty="ff"), 2 << 116)

    def test_fault_refused(self):
        for bad in (("0x0001",), ("32",), ("0x03C0",), (None, "stuck0", "5")):   # no chip code is spare (v0.6); bank 7 is none
            self.assertRaises(ValueError, fault_status, *bad)
        self.assertRaises(ValueError, fault_status, "0x6000", "stuck0")

    def test_car(self):
        car = b"CART" + (75).to_bytes(4, "big") + bytes(8) + bytes(range(256)) * 4096
        sel, img = car_payload(car)
        self.assertEqual((sel, len(img), img[:2]), (0x10, 0x100000, b"\x00\x01"))
        self.assertEqual(car_payload(car[:7] + bytes([42]) + car[8:])[0], 0x03)
        self.assertRaises(ValueError, car_payload, car[:-1])
        self.assertRaises(ValueError, car_payload, car[:7] + bytes([2]) + car[8:])

    def test_image_800(self):
        im = sdram_image("400800", bytes([1]) * 10240, bytes([2]) * 0x100000)
        self.assertEqual((im[0], im[0x7FFF]), (0x00FF, 0x00FF))  # FF at even, 00 at odd
        self.assertEqual(im[0x700000 // 2], 0xFFFF)  # the erase
        self.assertEqual((im[0x709000 // 2], im[0x709800 // 2], im[0x70BFFE // 2]), (0xFFFF, 0x0101, 0x0101))
        self.assertEqual((im[0x800000 // 2], im[0x8FFFFE // 2]), (0x0202, 0x0202))

    def test_image_xl(self):
        im = sdram_image("xl", bytes([3]) * 16384, bytes([2]) * 0x100000)
        self.assertEqual((im[0x704000 // 2], im[0x707FFE // 2], im[0x708000 // 2]), (0x0303, 0x0303, 0xFFFF))

    def test_mem_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "mem.txt"
            im = {w: w & 0xFFFF for w in range(70)} | {0x380000: 0xFFFF, 0x400000: 0x0202}
            write_mem(p, im)
            recs = [list(map(int, l.split())) for l in p.read_text().splitlines()]
        self.assertTrue(all(r[1] == len(r) - 2 <= 32 for r in recs))
        self.assertEqual([r[0] for r in recs], sorted(r[0] for r in recs))
        self.assertEqual({r[0] + i: v for r in recs for i, v in enumerate(r[2:])}, im)

    def test_keys(self):
        c = seconds_to_cycles
        self.assertEqual(parse_keys("START:1:0.25,SPACE:2"),
                         [(c(1), 0x0B, 0, 1), (c(1.25), 0x0B, 0, 0), (c(2), 0x29, 0, 1), (c(2.25), 0x29, 0, 0)])

    def test_case_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "case.txt"
            write_case(p, Case(status=machine_status("400800", 48), cart=0x10, stop=seconds_to_cycles(5)))
            lines = p.read_text().splitlines()
        self.assertEqual(lines[:4], ["1 0 36", "1 1 0", "1 2 24", "1 3 0"])
        self.assertEqual(lines[8], "2 16")
        self.assertIn("9 8948863", lines)
        self.assertNotIn("10 1", lines)


KINDS_LOG = """R 1057857
F 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 2
E 65 49128
W 68 54533 128 1
D 70 53775 255 254
P 72 40960 76 128 255 0 253 0
N 0 80
A 0 81 12288 112
S 90 0
C 91 1
I 0 3
K 95 11 0 1
H 2000
M 33554688 0 5 5 5
X 3645 40979
"""


def write_log(tmp, text):
    p = Path(tmp) / "core.log"
    p.write_text(text)
    return p


def serial_transitions(text, start, bit):
    """SIO_OUT transitions for 8N1 bytes of text from cycle start: [(c, v)], idle high."""
    out, c, level = [(0, 1)], start, 1
    for b in text:
        for v in [0] + [(b >> j) & 1 for j in range(8)] + [1]:
            if v != level:
                out.append((c, v))
                level = v
            c += bit
        c += bit  # an idle bit between bytes
    return out


class TestCoreLog(unittest.TestCase):
    def test_parse_log_kinds(self):
        import corelog
        with tempfile.TemporaryDirectory() as tmp:
            log = corelog.parse_log(write_log(tmp, KINDS_LOG))
        self.assertEqual(log.reset_clk, 1057857)
        self.assertEqual((len(log.faults), log.faults[0], log.faults[27]), (28, 1, 2))
        self.assertEqual(log.entry, (65, 49128))
        self.assertEqual(log.writes, [(68, 54533, 128, 1)])
        self.assertEqual(log.reads, [(70, 53775, 255, 254)])
        self.assertEqual(log.pcs, [(72, 40960, 76, 128, 255, 0, 253, 0)])
        self.assertEqual((log.snaps, log.antic), ({0: 80}, {0: [(81, 12288, 112)]}))
        self.assertEqual((log.sio, log.cmd, log.info), ([(90, 0)], [(91, 1)], [(0, 3)]))
        self.assertEqual((log.keys, log.heartbeats), ([(95, 11, 0, 1)], [2000]))
        self.assertEqual((log.dma, log.end), ([(33554688, 0, 5, 5, 5)], (3645, 40979)))

    def test_simpy_events(self):
        import corelog
        log = corelog.CoreLog(entry=(1000, 0xBFE8), writes=[
            (1000, 0xD40E, 0, 1), (1114, 0xD40E, 0, 1), (1228, 0xD40A, 0, 1), (1342, 0xD01A, 0x0C, 1)])
        self.assertEqual(corelog.simpy_events(log), [(0, 0xD40E, 0), (3, 0xD01A, 0x0C)])

    @unittest.skipUnless(os.environ.get("A8_DIAG_REPO"), "needs A8_DIAG_REPO")
    def test_simpy_register_list(self):
        import corelog
        text = (Path(os.environ["A8_DIAG_REPO"]) / "tools" / "sim.py").read_text(encoding="utf-8")
        # the event list: the 'elif a in (' tuple whose block appends to self.events
        found = None
        for m in re.finditer(r"elif a in \(([^)]*)\):\s*\n\s*if self\.regs\.get\(a\) != v:\s*\n\s*self\.events\.append", text):
            found = tuple(int(x, 16) for x in re.findall(r"0x[0-9A-Fa-f]+", m.group(1)))
        self.assertEqual(found, corelog.SIMPY_REGS)

    def screen_log(self, dmactl=0x22, skip=None):
        import corelog
        dl = [0x70, 0x70, 0x70, 0x42, 0x00, 0x40, 0x02, 0x41, 0x00, 0x30]
        scr = [0x80, 0xA4, 0xA5, 0xA1, 0xA4] + [0] * 35 + [0x2F, 0x2B] + [0] * 38
        fetches = [(110 + i, 0x3000 + i, b) for i, b in enumerate(dl)]
        fetches += [(200 + i, 0x4000 + i, b) for i, b in enumerate(scr) if 0x4000 + i != skip]
        return corelog.CoreLog(entry=(0, 0xBFE8), writes=[(1, 0xD400, dmactl, 1), (2, 0xD402, 0x00, 1), (3, 0xD403, 0x30, 1)],
                               snaps={0: 100}, antic={0: fetches})

    def test_screen_text(self):
        import corelog
        self.assertEqual(corelog.screens(self.screen_log())[0][2], ["#dead", "OK"])

    def test_screen_unfetched(self):
        import corelog
        self.assertEqual(corelog.screens(self.screen_log(skip=0x4005))[0][2][0], "#dead?")

    def test_screen_dma_off(self):
        import corelog
        self.assertEqual(corelog.screens(self.screen_log(dmactl=0))[0][2], "(ANTIC DMA off)")

    def test_serial_pin(self):
        import corelog
        bit = 2 * (0x56 + 7)
        log = corelog.CoreLog(writes=[(10, 0xD204, 0x56, 1), (11, 0xD206, 0, 1)],
                              sio=serial_transitions(b"OK\r\n", 1000, bit))
        self.assertEqual(corelog.serial_pin(log), ["OK"])

    def test_serout_init_mode(self):
        import corelog
        w = [(1, 0xD20F, 0x00, 1), (2, 0xD20D, ord("X"), 1), (3, 0xD20F, 0x03, 1),
             (4, 0xD20D, ord("A"), 1), (5, 0xD20D, 0x0D, 1), (6, 0xD20D, 0x0A, 1)]
        self.assertEqual(corelog.serial_serout(corelog.CoreLog(writes=w)), ["A"])

    def test_load_simpy_no_bytecode(self):
        import corelog
        before = sys.dont_write_bytecode
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "tools").mkdir()
            (Path(tmp) / "tools" / "sim.py").write_text(
                "def tones(e):\n    return []\n\ndef speaker(e):\n    return []\n\ndef decode(t):\n    return ''\n")
            sys.dont_write_bytecode = False
            try:
                mod = corelog.load_simpy(Path(tmp))
                self.assertTrue(callable(mod.tones) and callable(mod.speaker) and callable(mod.decode))
                self.assertFalse(sys.dont_write_bytecode)
                self.assertEqual(list(Path(tmp).rglob("__pycache__")), [])
            finally:
                sys.dont_write_bytecode = before

    def test_reports_written(self):
        import corelog
        with tempfile.TemporaryDirectory() as tmp:
            log = corelog.parse_log(write_log(tmp, KINDS_LOG))
            corelog.write_reports(log, Path(tmp))
            for name in ("events-simpy.txt", "screens.txt", "serial.txt", "pc.txt", "reads.txt", "report.txt"):
                self.assertTrue((Path(tmp) / name).is_file(), name)
            rep = (Path(tmp) / "report.txt").read_text()
            for word in ("cart entry", "faults", "end"):
                self.assertIn(word, rep)


SIMPY_OUT = """--- screen at 3.0 s  COLBK $CC
 0|#dead#test#########################v0.16
 2|ZERO PAGE  OK
20|DEAD TEST -- PASS
serial: DEAD TEST V0.16
serial: DEAD TEST -- PASS
first result at 2.2 s, 2381725 steps, 0 VBIs, ended at 6 s, PC $B0E3, PORTB $FF
code: JJJ
"""


class FakeSim:
    """sim.py's three decoders, enough for compare()."""
    @staticmethod
    def tones(events):
        return [(ln / 15.7, 10, v, 0) for ln, r, v in events if r == 0xD200]

    @staticmethod
    def speaker(events):
        return []

    @staticmethod
    def decode(ts):
        return "J" * len(ts)


class TestCompare(unittest.TestCase):
    def test_simpy_command_800(self):
        import compare_sim
        cmd = compare_sim.simpy_command(Path("D"), Path("c.car"), "400800", 48, Path("os.rom"), 5, [1, 2], Path("o/ev.txt"))
        self.assertEqual(cmd, [sys.executable, "-B", str(Path("D") / "tools" / "sim.py"), "c.car", "--osrom", "os.rom",
                               "--until", "5", "--seconds", "9999", "--snap", "1,2", "--events", str(Path("o/ev.txt"))])
        cmd = compare_sim.simpy_command(Path("D"), Path("c.car"), "400800", 16, Path("os.rom"), 5, [1], Path("e"))
        self.assertEqual(cmd[cmd.index("--ram") + 1], "0x4000")
        self.assertIn("--xl", compare_sim.simpy_command(Path("D"), Path("c"), "xl", 64, Path("o"), 5, [1], Path("e")))
        self.assertEqual(cmd[1], "-B")
        self.assertRaises(ValueError, compare_sim.simpy_command, Path("D"), Path("c"), "400800", 52, Path("o"), 5, [1], Path("e"))

    def test_simpy_command_no_writes(self):
        import compare_sim
        seen = {}

        def fake_run(cmd, **kw):
            seen["cmd"], seen["kw"] = cmd, kw

            class P:
                returncode, stdout = 0, b""
            return P()
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "sim"
            inputs = [Path(tmp) / "in" / "c.car", Path(tmp) / "in" / "os.rom"]
            cmd = compare_sim.simpy_command(Path(tmp) / "diag", inputs[0], "400800", 48, inputs[1], 5, [1], out / "events.txt")
            old = compare_sim.subprocess.run
            compare_sim.subprocess.run = fake_run
            try:
                compare_sim.run_simpy(cmd, out)
            finally:
                compare_sim.subprocess.run = old
            self.assertEqual(seen["kw"]["cwd"], str(out))
            self.assertEqual(seen["kw"]["env"]["PYTHONDONTWRITEBYTECODE"], "1")
            for arg in seen["cmd"]:
                if "/" in arg or "\\" in arg:
                    p = Path(arg)
                    self.assertTrue(p == Path(sys.executable) or p.is_relative_to(out) or p in inputs
                                    or p == Path(tmp) / "diag" / "tools" / "sim.py", arg)

    def test_parse_simpy_out(self):
        import compare_sim
        r = compare_sim.parse_simpy_out(SIMPY_OUT)
        self.assertEqual(r["screens"], [(3.0, 0xCC, {0: "#dead#test#########################v0.16",
                                                     2: "ZERO PAGE  OK", 20: "DEAD TEST -- PASS"})])
        self.assertEqual(r["serial"], ["DEAD TEST V0.16", "DEAD TEST -- PASS"])
        self.assertEqual((r["code"], r["first_result"]), ("JJJ", 2.2))

    def test_compare_same(self):
        import compare_sim
        bit = 2 * (0x56 + 7)
        with tempfile.TemporaryDirectory() as tmp:
            core, sim = Path(tmp) / "core", Path(tmp) / "sim"
            core.mkdir()
            sim.mkdir()
            serial = serial_transitions(b"DEAD TEST -- PASS\r\n", 5000, bit)
            log = ["R 100", "F " + " ".join(["0"] * 28), "E 10 49128", "W 20 53764 86 1", "W 21 53766 0 1",
                   "W 30 54272 34 1", "W 31 54274 0 1", "W 32 54275 48 1", "W 1150 53760 81 1", "W 1160 53274 204 1",
                   "W 1170 53775 3 1"] + [f"W {1200 + i} 53773 {b} 1" for i, b in enumerate(b"DEAD TEST -- PASS" + bytes([13, 10]))]
            log += [f"S {c} {v}" for c, v in serial]
            log += ["N 0 2000"] + [f"A 0 {2000 + i} {12288 + i} {b}" for i, b in enumerate([0x70, 0x42, 0x00, 0x40, 0x41])]
            log += [f"A 0 {2100 + i} {16384 + i} {b}" for i, b in enumerate([0x2F, 0x2B] + [0] * 38)]
            log += ["X 9000 40960"]
            (core / "core.log").write_text("\n".join(log) + "\n")
            (sim / "simpy.txt").write_text("--- screen at 0.0 s  COLBK $00\n 0|OK\n--- final screen\n 0|OK\n"
                                           "serial port: 9623 baud, 8N1, 19 bytes, 1 lines at 0.00 s\n"
                                           "serial: DEAD TEST -- PASS\ncode: J\n")
            ev = [(0, 0xD204, 0x56), (0, 0xD206, 0), (0, 0xD400, 0x22), (0, 0xD402, 0), (0, 0xD403, 0x30),
                  (10, 0xD200, 0x51), (10, 0xD01A, 0xCC)]
            (sim / "events.txt").write_text("".join(f"{a} {b:04X} {c:02X}\n" for a, b, c in ev))
            lines, verdicts = compare_sim.compare(core, sim, FakeSim)
        self.assertEqual(set(verdicts.values()), {"SAME"}, "\n".join(lines))


class TestQuestions(unittest.TestCase):
    def test_question_cases(self):
        """The ten cases of ruling B13's question runs, as the task gives them."""
        import questions
        q3_snaps = tuple(0.5 + 0.25 * i for i in range(9))
        want = [("q1-xl64-c13", "xl", 64, 13, 3.2, (1.0, 2.0, 2.6, 2.9, 3.2), None),
                ("q1-xl64-c14", "xl", 64, 14, 3.2, (1.0, 2.0, 2.6, 2.9, 3.2), None),
                ("q1-xl64-c15", "xl", 64, 15, 3.2, (1.0, 2.0, 2.6, 2.9, 3.2), None),
                ("q1-xl64-c16", "xl", 64, 16, 3.2, (1.0, 2.0, 2.6, 2.9, 3.2), None),
                ("q2-800-16k-c9", "400800", 16, 9, 3.0, (1.5, 2.0, 2.5, 3.0), None),
                ("q2-800-48k-c9", "400800", 48, 9, 3.0, (1.5, 2.0, 2.5, 3.0), None),
                ("q2-xl64-c9", "xl", 64, 9, 3.0, (1.5, 2.0, 2.5, 3.0), None),
                ("q2-800-48k-c10", "400800", 48, 10, 3.0, (1.5, 2.0, 2.5, 3.0), None),
                ("q3-800-16k-c11", "400800", 16, 11, 2.5, q3_snaps, "hw"),
                ("q3-800-16k-c12", "400800", 16, 12, 2.5, q3_snaps, "hw")]
        got = [(c.name, c.machine, c.ram, c.code, c.seconds, c.snaps, c.empty) for c in questions.CASES]
        self.assertEqual(got, want)
        self.assertEqual(q3_snaps[-1], 2.5)

    def test_question_args(self):
        """Each case on the lean build from the cartridge's entry, no key; a snap logs a frame, so a run
        goes one frame past its last snap; --smoke: 0.01 s."""
        import questions
        c = questions.CASES[0]
        a = c.args()
        self.assertEqual(a[0], "--lean")
        self.assertNotIn("--keys", a)
        for flag, value in (("--machine", "xl"), ("--ram", "64"), ("--fault", "13"), ("--t0", "cart"),
                            ("--snap", "1.0,2.0,2.6,2.9,3.2"), ("--seconds", "3.217")):
            self.assertEqual(a[a.index(flag) + 1], value, flag)
        self.assertNotIn("--empty", a)
        q3 = questions.CASES[-1].args()
        self.assertEqual(q3[q3.index("--empty") + 1], "hw")
        self.assertEqual(q3[q3.index("--seconds") + 1], "2.517")
        smoke = c.args(smoke=True)
        self.assertEqual(smoke[smoke.index("--seconds") + 1], "0.01")
        self.assertTrue(all(cc.run_seconds >= max(cc.snaps) + 262 * 114 / 1789772.5 for cc in questions.CASES))

    def test_question_backend(self):
        """--backend llvm reaches each run and the build before them; mcode's commands stay as they were."""
        import questions
        c = questions.CASES[0]
        self.assertNotIn("--backend", c.args())
        self.assertEqual(c.args(backend="llvm"), c.args()[:1] + ["--backend", "llvm"] + c.args()[1:])
        cmd = questions.command(c, "OUT", backend="llvm")
        self.assertEqual(cmd[cmd.index("--backend") + 1], "llvm")
        self.assertEqual(questions.build_command("mcode")[-4:], ["build", "--lean", "--tops", "tb_core"])
        self.assertEqual(questions.build_command("llvm")[-6:], ["build", "--lean", "--tops", "tb_core",
                                                                "--backend", "llvm"])
        self.assertEqual(questions.SPEEDS["mcode"], (questions.LEAN_RATE, questions.LEAN_PREAMBLE))
        self.assertLess(questions.SPEEDS["llvm"][0], questions.LEAN_RATE)

    def test_launch_limit(self):
        """At most `limit` at once; every job started once and waited for."""
        import questions
        running, peak, started = set(), [0], []

        class Fake:
            def __init__(self, name):
                self.name, self.left = name, 3
                running.add(name)
                started.append(name)
                peak[0] = max(peak[0], len(running))

            def poll(self):
                self.left -= 1
                if self.left > 0:
                    return None
                running.discard(self.name)
                return 0 if self.name != "j7" else 1
        jobs = [f"j{i}" for i in range(23)]
        rcs = questions.launch(jobs, 10, Fake, poll=0, say=lambda s: None)
        self.assertEqual(peak[0], 10)
        self.assertEqual(sorted(started), sorted(jobs))
        self.assertEqual(rcs, {j: (1 if j == "j7" else 0) for j in jobs})
        self.assertRaises(ValueError, questions.launch, jobs, 11, Fake)

    def summary_folder(self, tmp, handover):
        import corecase
        out = Path(tmp) / "run"
        out.mkdir()
        e = 1000
        dl = [0x70, 0x70, 0x70, 0x42, 0x00, 0x40, 0x02, 0x41, 0x00, 0x30]
        scr = [0x80, 0xA4, 0xA5, 0xA1, 0xA4] + [0] * 35 + [0x2F, 0x2B] + [0] * 38
        w = [(e + 1, 0xD400, 0x22), (e + 2, 0xD402, 0x00), (e + 3, 0xD403, 0x30), (e + 4, 0xD01A, 0x00),
             (e + 5, 0xD20F, 0x03), (e + 10, 0xD01A, 0xCC), (e + 11, 0xD01A, 0xCC), (e + 12, 0xD200, 60),
             (e + 13, 0xD201, 0xAF), (e + 20, 0xD20D, ord("O")), (e + 21, 0xD20D, ord("K")), (e + 22, 0xD20D, 13),
             (e + 23, 0xD20D, 10), (e + 1789773, 0xD201, 0xA0), (e + 1789800, 0xD01A, 0xC8)]
        if handover:
            w.append((e + 2 * 1789773, 0xD500, 0))
        log = ["R 1057857", "F " + " ".join(["0"] * 28), f"E {e} 49128"] + [f"W {c} {a} {d} 1" for c, a, d in w]
        log += [f"N 0 {e + 3000}"] + [f"A 0 {e + 3010 + i} {0x3000 + i} {b}" for i, b in enumerate(dl)]
        log += [f"A 0 {e + 3100 + i} {0x4000 + i} {b}" for i, b in enumerate(scr)]
        log += [f"X {e + 3 * 1789773} {0xA0F3}"]
        (out / "core.log").write_text("\n".join(log) + "\n")
        (out / "inputs.txt").write_text("os 29F133F7\ncar 8EA282E9\nbuild lean\n")
        corecase.write_case(out / "case.txt", corecase.Case(status=corecase.machine_status("xl", 64), cart=0x10))
        return out

    def test_summary(self):
        """A run's summary: the screen at each snap, COLBK's changes, voice 1's notes, the serial lines,
        the last PC, the hand-over."""
        import questions
        with tempfile.TemporaryDirectory() as tmp:
            text = questions.summary(self.summary_folder(tmp, True), questions.CASES[0])
        for want in ("q1-xl64-c13", "build lean", "--- screen at 0.002 s  COLBK $CC", " 0|#dead", " 1|OK",
                     "COLBK: 0.000 s $00, 0.000 s $CC, 1.000 s $C8", "AUDF1 60", "1000 ms",
                     "serout: OK", "last PC $A0F3", "hand-over: yes, at 2.000 s"):
            self.assertIn(want, text, text)

    def test_summary_no_handover(self):
        import questions
        with tempfile.TemporaryDirectory() as tmp:
            text = questions.summary(self.summary_folder(tmp, False), questions.CASES[0])
        self.assertIn("hand-over: no", text, text)


def fake_llvm(root_win):
    """An LLVM backend (WSL distribution Ubuntu, root /home/u/a8bench) whose GHDL and WSL calls are recorded."""
    import run_core
    b = run_core.Llvm("/opt/ghdl/bin/ghdl", "/home/u/a8bench", Path(root_win), "Ubuntu")
    b.calls = []

    def call(argv, timeout=3600, log=None):
        b.calls.append(argv)
        return 0, ""
    b.call = call
    return b


WSL = ["wsl.exe", "-d", "Ubuntu", "--cd", "/home/u/a8bench", "--exec"]


def wsl_in_root():
    """wsl.exe for an LLVM run: in the repo's root, as mcode runs (vbxe.vhdl:673-697 name rtl/vbxe/pal_*.mif)."""
    import run_core
    return ["wsl.exe", "-d", "Ubuntu", "--cd", run_core.wsl_path(ROOT), "--exec"]


LINES = ["stdbuf", "-oL", "-eL"]     # GHDL's reports to stdout, a line at a time through the pipe


class TestBackends(unittest.TestCase):
    def test_wsl_path(self):
        import run_core
        self.assertEqual(run_core.wsl_path("C:\\work\\a b\\c.txt"), "/mnt/c/work/a b/c.txt")
        self.assertEqual(run_core.wsl_path("D:/x/y"), "/mnt/d/x/y")
        self.assertEqual(run_core.wsl_path("\\\\wsl.localhost\\Ubuntu\\home\\u\\w"), "/home/u/w")
        self.assertEqual(run_core.wsl_path("\\\\wsl$\\Ubuntu\\home"), "/home")
        self.assertRaises(ValueError, run_core.wsl_path, "\\\\server\\share\\x")

    def test_work_dirs_separate(self):
        """Each backend's libraries, patched copies, Altera copy and lock are its own; lean and full apart."""
        import run_core
        with tempfile.TemporaryDirectory() as tmp:
            m, l = run_core.MCODE, fake_llvm(tmp)
            libs = [m.win(m.workdir(False)), m.win(m.workdir(True)), l.win(l.workdir(False)), l.win(l.workdir(True))]
            self.assertEqual(len(set(libs)), 4)
            self.assertEqual(m.win(m.workdir(False)), ROOT / core_files.WORKDIR)   # mcode's as before
            self.assertEqual(m.win(m.workdir(True)), ROOT / core_files.LEAN_WORKDIR)
            for a, b in ((m.patchdir, l.patchdir), (m.altera_src, l.altera_src), (m.lock, l.lock)):
                self.assertNotEqual(a, b)
                self.assertTrue(b.is_relative_to(Path(tmp)), b)
            self.assertTrue(all(d.is_relative_to(Path(tmp)) for d in libs[2:]))

    def test_llvm_run_as_mcode(self):
        """The LLVM executable gets the generics and options mcode's --elab-run gets, its paths in WSL."""
        import run_core
        out = Path("C:\\runs\\x")
        with tempfile.TemporaryDirectory() as tmp:
            l = fake_llvm(tmp)
            for lean in (False, True):
                m = run_core.tb_core_argv(run_core.MCODE, out, lean)
                k = m.index("tb_core")
                self.assertEqual(m[1:k], ["--elab-run"] + run_core.MCODE.wflags(lean))
                v = run_core.tb_core_argv(l, out, lean)
                exe = "/home/u/a8bench/" + ("work_lean" if lean else "work") + "/tb_core"
                self.assertEqual(v[:v.index(exe) + 1], wsl_in_root() + LINES + [exe])
                tail = v[v.index(exe) + 1:]
                self.assertEqual(tail, [a.replace("C:/runs/x/", "/mnt/c/runs/x/") for a in m[k + 1:]])
                self.assertIn("-gLOG_FILE=/mnt/c/runs/x/core.log", tail)

    def test_llvm_build_commands(self):
        """The LLVM build: altera_mf and every source named by its WSL path, the patched copies under the
        backend's root; each top made and linked into its library, then elaborated with --no-run."""
        import run_core
        with tempfile.TemporaryDirectory() as tmp:
            simlib = Path(tmp) / "simlib"
            simlib.mkdir()
            (simlib / "altera_mf_components.vhd").write_text("-- components\n")
            (simlib / "altera_mf.vhd").write_text(
                'if (init_file = "UNUSED" or init_file = "NONE" or init_file = "") then\n')
            root = Path(tmp) / "root"
            l = fake_llvm(root)
            self.assertEqual(run_core.build(simlib, ["tb_core"], quiet=True, lean=True, backend=l), 0)
            self.assertTrue((root / "altera_src" / "altera_mf.vhd").is_file())
            self.assertTrue((root / "work_lean" / run_core.STAMP).is_file())
            self.assertFalse((root / "build.lock").exists())
            alt, imp, make, elab = l.calls
            self.assertTrue(all(c[:6] == WSL for c in (alt, imp, make)), l.calls)
            self.assertEqual(elab[:6], wsl_in_root())
            self.assertEqual(alt[6:8], ["/opt/ghdl/bin/ghdl", "-a"])
            self.assertEqual(alt[-2:], [run_core.wsl_path(simlib / "altera_mf_components.vhd"),
                                        "/home/u/a8bench/altera_src/altera_mf.vhd"])
            self.assertIn("--workdir=work_lean/altera_mf", alt)
            self.assertEqual(imp[6:8], ["/opt/ghdl/bin/ghdl", "-i"])
            srcs = [a for a in imp if a.endswith((".vhd", ".vhdl"))]
            self.assertEqual(len(srcs), len(core_files.qip_sources()) + len(core_files.BENCH_FILES))
            self.assertIn("/home/u/a8bench/patched/rtl/atari800top.vhd", srcs)
            self.assertIn(run_core.wsl_path(ROOT / "sim/core/lean/vbxe.vhd"), srcs)
            bram = (root / "patched" / "rtl" / "bram.vhd").read_text(encoding="latin-1")
            self.assertIn("fsim_spram_sz : spram_sz", bram)   # rule (e2), the LLVM build's copies only
            self.assertNotIn("entity work.spram_sz", bram)
            self.assertTrue(all(s.startswith(("/home/u/a8bench/patched/", "/home/u/a8bench/unique/", "/mnt/"))
                                for s in srcs), srcs)
            self.assertEqual(make[6:8], ["/opt/ghdl/bin/ghdl", "-m"])
            self.assertEqual(make[-3:], ["-o", "work_lean/tb_core", "tb_core"])
            for flag in core_files.FLAGS + run_core.LLVM_OPT + ["--workdir=work_lean", "-Pwork_lean/altera_mf"]:
                self.assertIn(flag, make)
            self.assertEqual(elab[6:], LINES + ["/home/u/a8bench/work_lean/tb_core", "--no-run"])
            # the same sources again, altera_mf made: up to date, no GHDL call
            (root / "work_lean" / "altera_mf" / "altera_mf-obj93.cf").write_text("")
            l.calls.clear()
            self.assertEqual(run_core.build(simlib, ["tb_core"], quiet=True, lean=True, backend=l), 0)
            self.assertEqual(l.calls, [])

    def test_llvm_unique_object_names(self):
        """LLVM names each unit's object after its file: the three top.vhdl, two mixer.vhdl and two envelope.vhdl
        are analysed from copies named by their paths, so no two sources share a name; mcode's are as given."""
        import run_core
        with tempfile.TemporaryDirectory() as tmp:
            simlib = Path(tmp) / "simlib"
            simlib.mkdir()
            (simlib / "altera_mf_components.vhd").write_text("-- components\n")
            (simlib / "altera_mf.vhd").write_text(
                'if (init_file = "UNUSED" or init_file = "NONE" or init_file = "") then\n')
            root = Path(tmp) / "root"
            l = fake_llvm(root)
            self.assertEqual(run_core.build(simlib, ["tb_core"], quiet=True, backend=l), 0)
            imp = l.calls[1]
            srcs = [a for a in imp if a.endswith((".vhd", ".vhdl"))]
            names = [s.rsplit("/", 1)[1].lower() for s in srcs]
            self.assertEqual(len(set(names)), len(names), sorted(names))
            sid = "/home/u/a8bench/unique/rtl__common__a8core__pokeymax__sid__top.vhdl"
            self.assertIn(sid, srcs)
            self.assertEqual((root / "unique" / sid.rsplit("/", 1)[1]).read_bytes(),
                             (root / "patched" / "rtl/common/a8core/pokeymax/sid/top.vhdl").read_bytes())
            psg = "/home/u/a8bench/unique/rtl__common__a8core__pokeymax__psg__top.vhdl"
            self.assertEqual((root / "unique" / psg.rsplit("/", 1)[1]).read_bytes(),
                             (ROOT / "rtl/common/a8core/pokeymax/psg/top.vhdl").read_bytes())
            self.assertEqual(sum("/unique/" in s for s in srcs), 7)
        self.assertEqual(run_core.MCODE.unique([Path("a/top.vhdl"), Path("b/top.vhdl")]),
                         [Path("a/top.vhdl"), Path("b/top.vhdl")])

    def test_llvm_patches(self):
        """Rule (e2), the LLVM build's copies only: each hunk applies once after all_patches(), keeping the
        line count; each component is declared as its entity (bram.vhd); mcode's copies keep rule (e)."""
        self.assertEqual(set(core_files.LLVM_PATCHES), {"rtl/bram.vhd"})
        for rel, hunks in core_files.all_patches(core_files.LLVM_PATCHES).items():
            text = (ROOT / rel).read_text(encoding="latin-1")
            out = run.apply_patches(text, hunks, rel)
            self.assertEqual(out.count("\n"), text.replace("\r\n", "\n").count("\n"), rel)
        bram = (ROOT / "rtl/bram.vhd").read_text(encoding="latin-1")
        for name in ("spram_sz", "dpram_dif"):
            decl = [n for _, _, new in core_files.LLVM_PATCHES["rtl/bram.vhd"] for n in new
                    if "component " + name in n][0]
            comp = re.search(r"component " + name + r"\b(.*)end component;", decl).group(1)
            self.assertEqual(entity_decl(f"entity {name} is{comp}end {name};", name), entity_decl(bram, name))
        with tempfile.TemporaryDirectory() as tmp:
            core_files.patched_sources(Path(tmp))
            self.assertIn("spram_sz : entity work.spram_sz",
                          (Path(tmp) / "rtl" / "bram.vhd").read_text(encoding="latin-1"))
        import run_core
        self.assertFalse(run_core.MCODE.patches)
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIs(fake_llvm(tmp).patches, core_files.LLVM_PATCHES)

    def test_llvm_needs_its_ghdl(self):
        import run_core
        with self.assertRaises(SystemExit) as e:
            run_core.Llvm.from_env({})
        self.assertIn(run_core.GHDL_LLVM_VAR, str(e.exception))

    def test_backend_option(self):
        """--backend: mcode by default, llvm on request, for build and run; inputs.txt names it."""
        import run_core
        self.assertIs(run_core.backend_for("mcode"), run_core.MCODE)
        self.assertEqual(run_core.MCODE.describe(), "mcode")
        with tempfile.TemporaryDirectory() as tmp:
            l = fake_llvm(tmp)
            self.assertEqual(l.describe(), " ".join(["llvm"] + run_core.LLVM_OPT))
            os_rom, car = Path(tmp) / "os.rom", Path(tmp) / "c.car"
            os_rom.write_bytes(b"\x01")
            car.write_bytes(b"\x02")
            for lean, b, want in ((True, l, "build lean\nbackend " + l.describe()), (False, run_core.MCODE,
                                                                                     "build full\nbackend mcode")):
                text = run_core.inputs_text(os_rom, car, lean, b)
                self.assertEqual(text, "os A505DF1B\ncar 3C0C8EA1\n" + want + "\n")
        for cmd in (["build"], ["run", "--out", "o", "--machine", "xl", "--seconds", "1"]):
            ap = run_core.parser()
            self.assertEqual(ap.parse_args(cmd).backend, "mcode")
            self.assertEqual(ap.parse_args(cmd + ["--backend", "llvm"]).backend, "llvm")


# a hand-over as tb_core logs it with --t0 lock: the BIOS parks the loader ($D500), locks ($D380 bit 7,
# OS slot 1), the OS's first fetch, the cartridge's flag and vector read, its first fetch
BOOT_LOG = """R 1057857
W 500 54656 64 1
W 600 54528 80 1
W 610 54528 208 1
W 700 54146 32 1
W 720 54144 135 1
L 720
P 722 1536 108 0 0 0 255 0
P 727 58487 120 0 0 0 255 0
D 760 49148 0 0
D 770 49149 128 128
D 775 49150 232 232
D 776 49151 191 191
P 780 49128 162 0 0 0 255 0
X 18618 49140
"""


class TestIncognito(unittest.TestCase):
    """The Incognito in the whole-core bench: the case, the image, the control's one hunk, the verdict."""

    def flash(self):
        f = bytearray(0x80000)
        f[0x64000 + 0xE477 - 0xC000] = 120                 # Colleen slot 1: the OS's first opcode
        f[0x64000 + 0x3FFC:0x64000 + 0x3FFE] = (0xE477).to_bytes(2, "little")
        return bytes(f)

    def car(self):
        c = bytearray(0x100000)
        c[0x1FE8] = 162
        return bytes(c)

    def test_status_and_image(self):
        self.assertEqual(machine_status("incognito", 0), 1 << 2 | 1 << 5 | 6 << 35)
        img = sdram_image("incognito", self.flash(), b"\x55" * 0x2000)
        self.assertEqual(img[(0x1000000 + 0x64000 + 0x2476) // 2], 120 << 8)
        self.assertEqual(img[0x704000 // 2], 0xFFFF)       # no OS ROM chips on that board
        with self.assertRaises(ValueError):
            sdram_image("incognito", b"\0" * 16384, b"")

    def test_case_records(self):
        import corecase
        self.assertEqual(corecase.rtc_word("2612271940000"), 0x00_26_12_27_19_40_00)
        self.assertEqual(corecase.rtc_word("2701011230595"), 0x05_27_01_01_12_30_59)
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "case.txt"
            write_case(p, Case(status=0, cart=0x10, t0=2, rtc=1 << 60, blk_hold=True))
            lines = p.read_text().splitlines()
            self.assertIn("4 2", lines)
            self.assertIn("12 3 4096", lines)
            self.assertIn("13 1", lines)
            write_case(p, Case(status=0, cart=0x10))
            self.assertFalse([l for l in p.read_text().splitlines() if l.split()[0] in ("12", "13")])

    def test_control_hunk(self):
        """The control changes one condition of incognito.vhd's copy and nothing else."""
        (rel, hunks), = core_files.CONTROL_PATCHES.items()
        (_, (use_old,), (use_new,)), (_, (old,), (new,)) = hunks
        self.assertEqual(rel, "rtl/common/a8core/incognito.vhd")
        self.assertEqual(use_new, use_old + " use work.core_probe_pkg.all;")
        self.assertEqual(new.replace(" and ctl_blk_hold = '0'", ""), old)
        self.assertIn(rel, core_files.all_patches())

    def test_verdict(self):
        import corelog
        import incog_boot
        with tempfile.TemporaryDirectory() as tmp:
            good = corelog.parse_log(write_log(tmp, BOOT_LOG))
            held = corelog.parse_log(write_log(tmp, BOOT_LOG.replace("P 780 49128 162 0 0 0 255 0\n", "")))
            late = corelog.parse_log(write_log(tmp, BOOT_LOG.replace("P 727 58487 120", "P 727 58487 121")))
        self.assertEqual(good.lock, 720)
        ok, lines = incog_boot.verdict(good, self.flash(), self.car())
        self.assertTrue(ok, lines)
        self.assertIn("$E477", " ".join(lines))
        self.assertIn("$BFE8", " ".join(lines))
        ok, lines = incog_boot.verdict(held, self.flash(), self.car())
        self.assertFalse(ok)
        self.assertIn("never entered", " ".join(lines))
        self.assertFalse(incog_boot.verdict(late, self.flash(), self.car())[0])   # not the slot's byte


class TestXramProbe(unittest.TestCase):
    """xram_probe.py: the probe's ROM, and its verdict on a run's reads."""

    def test_rom(self):
        import xram_probe
        rom = xram_probe.rom()
        self.assertEqual((len(rom), rom[0x3FFC:0x3FFE], rom[0x2100:0x2102]), (0x4000, b"\x00\xE1", b"\x78\xD8"))
        self.assertEqual((rom[0x1000], rom[0x2010], rom[0x0000]), (0xA5, 0xC3, 0xFF))

    def test_verdict(self):
        import contextlib
        import io
        import xram_probe
        with tempfile.TemporaryDirectory() as tmp, contextlib.redirect_stdout(io.StringIO()) as out:
            reads = [(0x4000, 0xE3, 0xE3), (0x4000, 0xE7, 0xE7), (0x4000, 0xEB, 0xE3), (0x4000, 0xEF, 0xEF),
                     (0x4000, 0x01, 0x01), (0x5000, 0xA5, 0xA5), (0x5000, 0x22, 0x22), (0x4002, 0x3C, 0x3C)]
            (Path(tmp) / "reads.txt").write_text("".join(f"0.0001 ${a:04X} bus ${b:02X} cpu ${c:02X}\n" for a, b, c in reads))
            self.assertEqual(xram_probe.check(tmp, "x1-stuck0-d3"), 0)
            self.assertEqual(xram_probe.check(tmp, "none"), 1)            # the stuck bit is seen
            self.assertIn("read 2: bus $EB cpu $E3, wanted bus $EB cpu $EB", out.getvalue())
            (Path(tmp) / "reads.txt").write_text("")
            self.assertEqual(xram_probe.check(tmp, "none"), 1)            # a run that read nothing


class TestTaps(unittest.TestCase):
    def test_taps_read_only(self):
        """Each tap line is its old line plus only the probe package's use clause or assignments
        to probe_* signals; or the old line with an 'open' port associated with a probe_* signal."""
        use = "use work.core_probe_pkg.all;"
        assign = re.compile(r"\s*probe_\w+\s*<=\s*[^;]+;")
        self.assertTrue(core_files.TAP_PATCHES)
        for rel, hunks in core_files.TAP_PATCHES.items():
            for why, old, new in hunks:
                self.assertEqual(len(old), len(new), why)
                for o, n in zip(old, new):
                    if n.startswith(o):
                        rest = n[len(o):]
                        if rest.strip() == use:
                            continue
                        self.assertTrue(rest.strip(), f"{why}: an unchanged line")
                        pos = 0
                        while pos < len(rest):
                            m = assign.match(rest, pos)
                            self.assertIsNotNone(m, f"{why}: {rest[pos:]!r} is not a probe assignment")
                            pos = m.end()
                            while pos < len(rest) and rest[pos] == " ":
                                pos += 1
                    else:
                        self.assertIn("open", o, f"{why}: {o!r}")
                        self.assertRegex(n, r"^" + re.escape(o.split("open")[0]) + r"probe_\w+"
                                         + re.escape(o.split("open")[1]) + r"$", why)


CLOCK_BENCHES = ["tb_sdram_model.vhd", "tb_core.vhd"]
CLOCKS = ("clk_mem", "clk_sys", "sdram_clk")


def vhdl_statements(text):
    """The file's statements, comments dropped: (the process label or None, text)."""
    text = re.sub(r"--[^\n]*", "", text)
    out, proc = [], None
    for stmt in text.split(";"):
        s = " ".join(stmt.split())
        m = re.search(r"(?:^|\s)(?:(\w+)\s*:\s*)?process\b", s, re.I)
        if m and not re.match(r"end process\b", s, re.I):
            proc = m.group(1) or "?"
        if re.match(r"end process\b", s, re.I):
            out.append((proc, s))
            proc = None
            continue
        out.append((proc, s))
    return out


class TestClocks(unittest.TestCase):
    def test_clocks_one_process(self):
        """Exactly one process assigns clk_mem, clk_sys and sdram_clk; nothing else assigns them."""
        for name in CLOCK_BENCHES:
            f = HERE / name
            if not f.is_file():
                continue
            assigners = {c: set() for c in CLOCKS}
            for proc, s in vhdl_statements(f.read_text(encoding="utf-8")):
                for c in CLOCKS:
                    if re.search(r"(?<![\w.])" + c + r"\s*<=", s):
                        assigners[c].add(proc)
            for c in CLOCKS:
                self.assertEqual(len(assigners[c]), 1, f"{name}: {c} assigned by {assigners[c]}")
                self.assertNotIn(None, assigners[c], f"{name}: {c} assigned outside a process")
            self.assertEqual(len(set.union(*assigners.values())), 1, f"{name}: {assigners}")


if __name__ == "__main__":
    unittest.main()
