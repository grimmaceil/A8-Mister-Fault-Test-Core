"""The whole-core bench's tests that run GHDL: each skips unless GHDL and the inputs are set.

    python -m unittest sim/core/test_core_ghdl.py -v

Needs: GHDL (as sim/run.py finds it), QUARTUS_SIMLIB, A8_CAR (the diag v0.16 8 Mbit
cartridge), A8_OS_800 (400/800 OS rev B), A8_OS_XL (XL/XE OS rev 3), A8_TEST_OUT (a
folder for the runs' outputs, kept for inspection). Each run takes minutes: the
preamble alone is fault_config's 2^20 clocks. The lean build's tests (TestLean) run
each case on the lean build, then on the full one, and compare the two. The LLVM
tests (TestLLVM) also need A8_GHDL_LLVM (GHDL's LLVM build in WSL: README, "GHDL's
LLVM backend"); they run each case on LLVM, then (the identity tests) on mcode.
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
    """run_core.py run into a new folder under A8_TEST_OUT (args may hold --lean): (the folder, the raw
    log's lines split)."""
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


POKEY_OUT_CASE = ["--machine", "400800", "--ram", "48", "--fault", "pokey-out", "--t0", "cart", "--seconds", "0.012"]


def check_pokey_out(test, log):
    """pokey-out (menu code 8): the fault vector's B_POKEY_OUT, every POKEY write refused, every GTIA one taken."""
    f = kinds(log, "F")[0]
    test.assertEqual(int(f[1]) & 1, 1, "F_FLAGS0 bit B_POKEY_OUT")
    w = kinds(log, "W")
    pokey = [l for l in w if int(l[2]) >> 8 == 0xD2]
    gtia = [l for l in w if int(l[2]) >> 8 == 0xD0]
    test.assertTrue(pokey and gtia)
    test.assertTrue(all(l[4] == "0" for l in pokey), "a POKEY write taken")
    test.assertTrue(all(l[4] == "1" for l in gtia), "a GTIA write not taken")


# The identity case: 0.04 s from the cartridge's entry with a snap at 0.02 s (the first
# validation's 0.04-s check), a heartbeat every 0.01 s for the speed.
IDENTITY_CASE = ["--t0", "cart", "--seconds", "0.04", "--snap", "0.02", "--heartbeat", "0.01"]
REPORTS = ("events-simpy.txt", "screens.txt", "serial.txt")


def run_lean_then_full(name, args):
    """The case on the lean build, then (if that ran) on the full one: [(folder, the raw log's text)], lean first."""
    out = []
    for build in ("lean", "full"):
        folder, _ = run_case(f"{name}-{build}", (["--lean"] if build == "lean" else []) + args)
        out.append((folder, (folder / "core.log").read_text()))
    return out


def check_identity_trace(test, folder, log_text):
    """The identity case's trace is the dead test's start: the entry at $BFE8, its writes, a frame of
    ANTIC's fetches at the snap, the end; the screen TESTING THE RAM."""
    log = [l.split() for l in log_text.splitlines()]
    test.assertEqual(int(kinds(log, "E")[0][2]), 0xBFE8)
    test.assertGreater(len(kinds(log, "W")), 40)
    test.assertGreater(len(kinds(log, "A")), 500, "a frame of ANTIC's fetches at the snap")
    test.assertEqual(len(kinds(log, "X")), 1)
    test.assertIn("TESTING THE RAM", (folder / "screens.txt").read_text())


def speed(folder):
    """(the preamble's wall s, wall s per Atari s between the first and the last heartbeat) from timing.txt."""
    marks = [l.split() for l in (folder / "timing.txt").read_text().splitlines()]
    rel = [float(m[0]) for m in marks if m[1] == "released"]
    hs = [(float(m[0]), int(m[2])) for m in marks if m[1] == "H"]
    rate = (hs[-1][0] - hs[0][0]) / ((hs[-1][1] - hs[0][1]) / 1789772.5) if len(hs) >= 2 else float("nan")
    return (rel[0] if rel else float("nan")), rate


@unittest.skipIf(MISSING, SKIP)
class TestLean(unittest.TestCase):
    """The lean build (run_core.py --lean) against the full one, the reference: identical traces."""

    def check_identity(self, name, machine, ram):
        (lean, lean_log), (full, full_log) = run_lean_then_full(name, ["--machine", machine, "--ram", str(ram)]
                                                                + IDENTITY_CASE)
        self.assertIn("build lean", (lean / "inputs.txt").read_text())
        self.assertIn("build full", (full / "inputs.txt").read_text())
        check_identity_trace(self, full, full_log)
        # event for event and byte for byte: the writes, ANTIC's fetches (the screen), the serial pin, all of it
        self.assertEqual(lean_log, full_log, f"the lean trace differs: compare {lean} with {full}")
        for r in REPORTS:
            self.assertEqual((lean / r).read_text(), (full / r).read_text(), r)
        for build, folder in (("lean", lean), ("full", full)):
            pre, rate = speed(folder)
            print(f"\n{name} {build}: preamble {pre:.0f} s wall, {rate:.0f} s wall per Atari s", file=sys.stderr)

    def test_lean_identity_800(self):
        self.check_identity("lean-id-800", "400800", 48)

    def test_lean_identity_xl(self):
        self.check_identity("lean-id-xl", "xl", 64)

    def test_lean_fault_pokey_out(self):
        (lean, lean_log), (full, full_log) = run_lean_then_full("lean-pokey-out", POKEY_OUT_CASE)
        check_pokey_out(self, [l.split() for l in lean_log.splitlines()])
        self.assertEqual(lean_log, full_log, f"the lean trace differs: compare {lean} with {full}")


def run_llvm_then_mcode(name, args):
    """The case on GHDL's LLVM backend, then (if that ran) on mcode: [(folder, the raw log's text)], LLVM first."""
    out = []
    for backend in ("llvm", "mcode"):
        folder, _ = run_case(f"{name}-{backend}", ["--backend", backend] + args)
        out.append((folder, (folder / "core.log").read_text()))
    return out


@unittest.skipIf(MISSING or not os.environ.get("A8_GHDL_LLVM"), SKIP or "needs A8_GHDL_LLVM")
class TestLLVM(unittest.TestCase):
    """GHDL's LLVM backend (run_core.py --backend llvm, in WSL) against mcode, the reference: identical traces."""

    def check_identity(self, name, machine, ram):
        (llvm, llvm_log), (mcode, mcode_log) = run_llvm_then_mcode(
            name, ["--lean", "--machine", machine, "--ram", str(ram)] + IDENTITY_CASE)
        for folder, backend in ((llvm, "backend llvm"), (mcode, "backend mcode")):
            inputs = (folder / "inputs.txt").read_text()
            self.assertIn("build lean", inputs)
            self.assertIn(backend, inputs)
        check_identity_trace(self, llvm, llvm_log)
        # event for event and byte for byte, as TestLean compares the lean build with the full one; read as
        # text, as there: the files' line ends differ (GHDL in WSL writes LF, mcode on Windows CR LF)
        self.assertEqual(llvm_log, mcode_log, f"the LLVM trace differs: compare {llvm} with {mcode}")
        self.assertEqual((llvm / "core.log").read_bytes(), (mcode / "core.log").read_bytes().replace(b"\r\n", b"\n"))
        for r in REPORTS:
            self.assertEqual((llvm / r).read_text(), (mcode / r).read_text(), r)
        for backend, folder in (("llvm", llvm), ("mcode", mcode)):
            pre, rate = speed(folder)
            print(f"\n{name} {backend}: preamble {pre:.0f} s wall, {rate:.0f} s wall per Atari s", file=sys.stderr)

    def test_llvm_identity_800(self):
        self.check_identity("llvm-id-800", "400800", 48)

    def test_llvm_identity_xl(self):
        self.check_identity("llvm-id-xl", "xl", 64)

    def test_llvm_pokey_out(self):
        """test_pokey_out's case, on the full build, on LLVM."""
        out, log = run_case("llvm-pokey-out", ["--backend", "llvm"] + POKEY_OUT_CASE)
        inputs = (out / "inputs.txt").read_text()
        self.assertIn("build full", inputs)
        self.assertIn("backend llvm", inputs)
        check_pokey_out(self, log)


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
        self.assertEqual(f[0][1:], ["0"] * 40)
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
        out, log = run_case("pokey-out", POKEY_OUT_CASE)
        check_pokey_out(self, log)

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
        self.assertEqual(kinds(log, "F")[0][1:], ["0"] * 40)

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
