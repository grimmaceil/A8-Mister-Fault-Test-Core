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
from corecase import (Case, car_payload, fault_status, machine_status, parse_keys,  # noqa: E402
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
        for f in sorted((ROOT / "sim" / "core").glob("*")):
            if f.suffix in (".py", ".vhd", ".md", ".mem") and f.name != "test_core_py.py":
                for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
                    self.assertIsNone(bad.search(line), f"{f.name}:{n}")


class TestCaseInputs(unittest.TestCase):
    def test_status_mike_saved(self):  # his ATARI800_v90.CFG: 24 00 00 00 08 (xl-mode.md section 1)
        self.assertEqual(machine_status("400800", 16), 0x24 | 0x08 << 32)

    def test_status_others(self):
        self.assertEqual(machine_status("400800", 48), 0x24 | 0x18 << 32)
        self.assertEqual(machine_status("xl", 64), 0x20)
        self.assertEqual(machine_status("xe", 128), 0x20 | 1 << 13)
        for bad in (("xl", 128), ("400800", 64), ("xe", 64), ("5200", 16)):
            self.assertRaises(ValueError, machine_status, *bad)

    def test_fault_chip(self):
        self.assertEqual(fault_status("12"), 12 << 123)
        self.assertEqual(fault_status("pia-out"), 12 << 123)
        self.assertEqual(fault_status("0x6000"), 12 << 123)

    def test_fault_ram(self):
        v = 1 << 121 | 2 << 118 | 3 << 107
        self.assertEqual(fault_status(None, "stuck0", "2", 3), v)
        self.assertEqual(fault_status("0x0298"), v)

    def test_fault_empty(self):
        self.assertEqual(fault_status(None, empty="ff"), 2 << 116)

    def test_fault_refused(self):
        for bad in (("0x0001",), ("0xC000",), ("24",)):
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
