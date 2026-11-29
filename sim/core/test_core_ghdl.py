"""The whole-core bench's tests that run GHDL: each skips unless GHDL and the inputs are set.

    python -m unittest sim/core/test_core_ghdl.py -v

Needs: GHDL (as sim/run.py finds it), QUARTUS_SIMLIB, A8_CAR (the diag v0.16 8 Mbit
cartridge), A8_OS_800 (400/800 OS rev B), A8_OS_XL (XL/XE OS rev 3), A8_TEST_OUT (a
folder for the runs' outputs, kept for inspection). Each run takes minutes: the
preamble alone is fault_config's 2^20 clocks.
"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import core_files  # noqa: E402

NEEDS = ("A8_CAR", "A8_OS_800", "A8_OS_XL", "QUARTUS_SIMLIB", "A8_TEST_OUT")
MISSING = [v for v in NEEDS if not os.environ.get(v)]
if core_files.run.find_ghdl()[0] is None:
    MISSING.append("GHDL")
SKIP = f"needs {', '.join(MISSING)}" if MISSING else ""

# bank 5's code from $A007 (SEI, CLD, LDA #0, ...): the writes in order, after STA $D505 at $BFE8
ENTRY_WRITES = ([(0xD505, 0x80), (0xD40E, 0), (0xD400, 0)] + [(a, 0) for a in range(0xD01F, 0xCFFF, -1)]
                + [(a, 0) for a in range(0xD20F, 0xD1FF, -1)]
                + [(0xD20F, 0x03), (0xD302, 0x3C), (0xD303, 0x3C), (0xD402, 0x0C), (0xD403, 0xB1), (0xD409, 0xBC)])
ENTRY_PCS = [0xBFE8, 0xBFEB, 0xA000, 0xA007, 0xA008, 0xA009, 0xA00B, 0xA00E, 0xA011, 0xA013]
NONE_FLT = bytes([0x41, 0x38, 0x46, 0x4C, 0x01, 0x28, 0x00, 0x00]) + bytes(40)


def run_case(name, args):
    """run_core.py run into a new folder under A8_TEST_OUT: (the folder, the raw log's lines split)."""
    base = Path(os.environ["A8_TEST_OUT"])
    base.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix=name + "-", dir=base))
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    p = subprocess.run([sys.executable, "-B", str(HERE / "run_core.py"), "run", "--out", str(out)] + args,
                       cwd=core_files.ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=6 * 3600)
    (out / "runner.txt").write_bytes(p.stdout)
    if p.returncode:
        raise AssertionError(f"run exited {p.returncode}: " + p.stdout.decode("utf-8", "replace")[-2000:])
    return out, [l.split() for l in (out / "core.log").read_text().splitlines()]


def kinds(log, k):
    return [l for l in log if l[0] == k]


@unittest.skipIf(MISSING, SKIP)
class TestCoreRuns(unittest.TestCase):
    def check_entry(self, machine, ram):
        out, log = run_case("entry-" + machine, ["--machine", machine, "--ram", str(ram), "--t0", "cart",
                                                 "--pc", "0:0.0003", "--seconds", "0.012"])
        self.assertEqual(len(kinds(log, "R")), 1)
        e = kinds(log, "E")
        self.assertEqual(len(e), 1)
        self.assertEqual(int(e[0][2]), 0xBFE8)
        f = kinds(log, "F")
        self.assertEqual(len(f), 1)
        self.assertEqual(f[0][1:], ["0"] * 28)
        at = log.index(e[0])
        w = [(int(l[1]), int(l[2]), int(l[3]), int(l[4])) for l in log[at:] if l[0] == "W"]
        self.assertEqual([(a, d) for _, a, d, _ in w[:len(ENTRY_WRITES)]], ENTRY_WRITES)
        cycles = [c for c, _, _, _ in w]
        self.assertEqual(len(cycles), len(set(cycles)), "two W lines in one cycle")
        for c, a, d, taken in w[:len(ENTRY_WRITES)]:
            if a >> 8 in (0xD0, 0xD2, 0xD3, 0xD4):
                self.assertEqual(taken, 1, f"W {c} ${a:04X} not taken")
        p = [int(l[2]) for l in kinds(log, "P")]
        self.assertEqual(p[:len(ENTRY_PCS)], ENTRY_PCS)
        return out, log

    def test_entry_800(self):
        self.check_entry("400800", 48)

    def test_entry_xl(self):
        self.check_entry("xl", 64)

    def test_pokey_out(self):
        out, log = run_case("pokey-out", ["--machine", "400800", "--ram", "48", "--fault", "pokey-out", "--t0", "cart",
                                          "--seconds", "0.012"])
        f = kinds(log, "F")[0]
        self.assertEqual(int(f[1]) & 1, 1, "F_FLAGS0 bit B_POKEY_OUT")
        w = kinds(log, "W")
        pokey = [l for l in w if int(l[2]) >> 8 == 0xD2]
        gtia = [l for l in w if int(l[2]) >> 8 == 0xD0]
        self.assertTrue(pokey and gtia)
        self.assertTrue(all(l[4] == "0" for l in pokey), "a POKEY write taken")
        self.assertTrue(all(l[4] == "1" for l in gtia), "a GTIA write not taken")

    def test_flt_none(self):
        base = Path(os.environ["A8_TEST_OUT"])
        base.mkdir(parents=True, exist_ok=True)
        flt = base / "none.flt"
        flt.write_bytes(NONE_FLT)
        out, log = run_case("flt-none", ["--machine", "400800", "--ram", "48", "--flt", str(flt), "--t0", "cart",
                                         "--seconds", "0.001"])
        kind = [l[0] for l in log]
        i = [l for l in log if l[0] == "I"]
        self.assertEqual([l[2] for l in i], ["3"])
        self.assertLess(kind.index("I"), kind.index("R"))
        self.assertEqual(kinds(log, "F")[0][1:], ["0"] * 28)

    @unittest.skipUnless(os.environ.get("A8_RUN_LONG") and os.environ.get("A8_DIAG_REPO"),
                         "needs A8_RUN_LONG and A8_DIAG_REPO: a day of GHDL at the measured speed")
    def test_validation_v1(self):
        """The first validation's V1: 400/800 48K with the 400/800 OS, 5 s from the cartridge's entry, START at 1 s;
        the final screen, the serial lines and the code as sim.py's."""
        sys.path.insert(0, str(HERE))
        import compare_sim
        import corelog
        snaps = ",".join(str(x / 2) for x in range(1, 11))
        out, log = run_case("v1-800-48k", ["--machine", "400800", "--ram", "48", "--seconds", "5", "--t0", "cart",
                                           "--keys", "START:1:0.25", "--snap", snaps, "--heartbeat", "0.1"])
        self.assertEqual(log[[l[0] for l in log].index("E")][2], str(0xBFE8))
        sim = out / "simpy"
        diag = Path(os.environ["A8_DIAG_REPO"])
        case = compare_sim.read_case(out)
        cmd = compare_sim.simpy_command(diag, os.environ["A8_CAR"], "400800", 48, os.environ["A8_OS_800"],
                                        case["seconds"], case["snaps"], sim / "events.txt")
        rc, _ = compare_sim.run_simpy(cmd, sim)
        self.assertEqual(rc, 0)
        lines, verdicts = compare_sim.compare(out, sim, corelog.load_simpy(diag))
        (sim / "compare.txt").write_text("\n".join(lines) + "\n")
        for what in ("final screen", "serial (pin)", "code"):
            self.assertEqual(verdicts[what], "SAME", "\n".join(lines))

    def test_dmatest(self):
        base = Path(os.environ["A8_TEST_OUT"])
        out = Path(tempfile.mkdtemp(prefix="dmatest-", dir=base))
        p = subprocess.run([sys.executable, "-B", str(HERE / "run_core.py"), "dmatest", "--out", str(out)],
                           cwd=core_files.ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=3600)
        self.assertEqual(p.returncode, 0, p.stdout.decode("utf-8", "replace")[-2000:])
        m = [l.split() for l in (out / "core.log").read_text().splitlines() if l.startswith("M ")]
        self.assertEqual(len(m), 48)
        for l in m:
            self.assertTrue(l[3] == l[4] == l[5], " ".join(l))


if __name__ == "__main__":
    unittest.main()
