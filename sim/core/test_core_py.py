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


if __name__ == "__main__":
    unittest.main()
