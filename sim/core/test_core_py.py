"""The whole-core bench's Python tests that need no GHDL.

    python -m unittest discover -s sim/core -p "test_*.py"
"""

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


CLOCK_BENCHES = ["tb_sdram_model.vhd"]  # Task 5 adds tb_core.vhd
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
