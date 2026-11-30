#!/usr/bin/env python3
"""The question runs (ruling B13): the MiSTer findings' open cases on the lean build.

    python sim/core/questions.py --out DIR [--smoke] [--plan] [--only NAME,...] [--jobs N]
        [--backend mcode|llvm] [--rate S] [--preamble S] [--simlib DIR]

Each case runs `run_core.py run --lean` into its own folder, DIR/<case>, at most --jobs
(10, the most) at once; when every one has finished, each folder gets summary.txt and
DIR gets summary.txt (all of them): the screen at each snap, COLBK's changes, POKEY
voice 1's notes, the serial lines, the last PC and whether the dead test handed over.
A snap logs one frame of ANTIC's fetches from its time, so each run goes on one frame
past its last snap.

--smoke runs every case for 0.01 s only (the launcher's proof). --plan prints each
case's command, the command for the whole set and an estimate of its wall time from
the lean build's speed (--rate, wall seconds per Atari second, and --preamble, wall
seconds before the release: by default as measured with ten runs at once), and runs
nothing.

--backend llvm runs them on GHDL's LLVM backend in WSL (run_core.py's --backend:
A8_GHDL_LLVM, A8_WSL_DISTRO, A8_LLVM_WORK); --plan's defaults are then its speed.

The inputs come from the environment, as run_core.py takes them: A8_CAR, A8_OS_800
(the 400/800 OS rev B), A8_OS_XL (the XL/XE OS rev 3), QUARTUS_SIMLIB; A8_DIAG_REPO,
if set, adds sim.py's tones and code to each run's report.txt.
"""

import argparse
import math
import os
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import corelog  # noqa: E402
from core_files import ROOT  # noqa: E402
from corecase import CHIPS, CPS, FRAME_CYCLES  # noqa: E402

MAX_JOBS = 10                       # GHDL processes at once (the CPU is shared)
SMOKE_SECONDS = 0.01
SMOKE_HEARTBEAT = 0.002             # a speed measurement in the smoke run too
FRAME_S = FRAME_CYCLES / CPS        # a snap's window, one NTSC frame
# The lean build's speed with ten runs at once (the smoke run on the development PC, GHDL 6.0.0
# mcode, 2026-11-29: 12,100-13,500 s per Atari second over the first 0.01 s, preambles 279-314 s):
# the defaults of --rate and --preamble.
LEAN_RATE = 13000.0                 # wall s per Atari s
LEAN_PREAMBLE = 300.0               # wall s from the start to the release
# The same on GHDL's LLVM backend (run_core.py --backend llvm, WSL, -O2), four lean runs at once beside
# four or five mcode runs, 2026-11-29: 8,300-8,500 s per Atari second, preambles 174-179 s (the README's
# "GHDL's LLVM backend"): --backend llvm's defaults.
LLVM_LEAN_RATE = 8400.0
LLVM_LEAN_PREAMBLE = 180.0
SPEEDS = {"mcode": (LEAN_RATE, LEAN_PREAMBLE), "llvm": (LLVM_LEAN_RATE, LLVM_LEAN_PREAMBLE)}

COLBK, AUDF1, AUDC1, BANK0 = 0xD01A, 0xD200, 0xD201, 0xD500
CHIP_NAMES = {v: k for k, v in CHIPS.items()}
MACHINES = {"400800": "400/800", "xl": "XL", "xe": "130XE"}


@dataclass(frozen=True)
class Case:
    name: str
    question: str
    machine: str
    ram: int
    code: int                       # the Faults page's chip fault, a menu code
    seconds: float                  # from the cartridge's entry
    snaps: tuple
    empty: str = None               # --empty; None: the field's 0, "Like hardware"

    @property
    def run_seconds(self):
        """The run's length: the case's, or one frame past the last snap, rounded up to a millisecond."""
        return math.ceil(max(self.seconds, max(self.snaps) + FRAME_S) * 1000 - 1e-9) / 1000

    def args(self, smoke=False, backend="mcode"):
        """run_core.py run's arguments for the case, but --out: the lean build, no key; --backend unless mcode."""
        a = (["--lean"] + (["--backend", backend] if backend != "mcode" else [])
             + ["--machine", self.machine, "--ram", str(self.ram), "--fault", str(self.code), "--t0", "cart",
                "--seconds", str(SMOKE_SECONDS if smoke else self.run_seconds),
                "--snap", ",".join(str(s) for s in self.snaps)])
        if self.empty:
            a += ["--empty", self.empty]
        if smoke:
            a += ["--heartbeat", str(SMOKE_HEARTBEAT)]
        return a


Q1_SNAPS = (1.0, 2.0, 2.6, 2.9, 3.2)
Q2_SNAPS = (1.5, 2.0, 2.5, 3.0)
Q3_SNAPS = tuple(0.5 + 0.25 * i for i in range(9))
CASES = ([Case(f"q1-xl64-c{c}", "Q1", "xl", 64, c, 3.2, Q1_SNAPS) for c in (13, 14, 15, 16)]
         + [Case("q2-800-16k-c9", "Q2", "400800", 16, 9, 3.0, Q2_SNAPS),
            Case("q2-800-48k-c9", "Q2", "400800", 48, 9, 3.0, Q2_SNAPS),
            Case("q2-xl64-c9", "Q2", "xl", 64, 9, 3.0, Q2_SNAPS),
            Case("q2-800-48k-c10", "Q2", "400800", 48, 10, 3.0, Q2_SNAPS)]
         + [Case(f"q3-800-16k-c{c}", "Q3", "400800", 16, c, 2.5, Q3_SNAPS, "hw") for c in (11, 12)])


def command(case, out, smoke=False, backend="mcode"):
    """The run's command line, from the repo's root."""
    return ([sys.executable, "-B", str(HERE / "run_core.py"), "run", "--out", str(Path(out) / case.name)]
            + case.args(smoke, backend))


def build_command(backend="mcode"):
    """The lean build's command, run once before the runs (each run's own build then finds it up to date)."""
    return ([sys.executable, "-B", str(HERE / "run_core.py"), "build", "--lean", "--tops", "tb_core"]
            + (["--backend", backend] if backend != "mcode" else []))


class Run:
    """A case's run_core.py, its output in the folder's runner.txt."""

    def __init__(self, case, out, smoke, backend="mcode"):
        folder = Path(out) / case.name
        folder.mkdir(parents=True, exist_ok=True)
        self.log = open(folder / "runner.txt", "wb")
        self.p = subprocess.Popen(command(case, out, smoke, backend), cwd=ROOT, stdout=self.log,
                                  stderr=subprocess.STDOUT, env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))

    def poll(self):
        rc = self.p.poll()
        if rc is not None and not self.log.closed:
            self.log.close()
        return rc


def _say(text):
    print(text, flush=True)


def launch(jobs, limit, start, poll=5.0, say=_say):
    """start(job) for each job, at most limit running at once (start returns something with poll(),
    None while it runs, then its exit code); waits for all: {job: exit code}."""
    if not 1 <= limit <= MAX_JOBS:
        raise ValueError(f"at most {MAX_JOBS} at once, not {limit}")
    pending, running, done = list(jobs), {}, {}
    t0 = time.time()
    while pending or running:
        while pending and len(running) < limit:
            job = pending.pop(0)
            running[job] = start(job)
            say(f"{time.time() - t0:7.0f} s  started {getattr(job, 'name', job)}")
        for job, p in list(running.items()):
            rc = p.poll()
            if rc is not None:
                done[job] = rc
                del running[job]
                say(f"{time.time() - t0:7.0f} s  {getattr(job, 'name', job)} exited {rc}")
        if running and poll:
            time.sleep(poll)
    return done


def estimate(cases, jobs, rate, preamble):
    """The wall seconds for the set: each run its preamble then its length at rate, in order, at most jobs at once."""
    free = [0.0] * min(jobs, len(cases))
    for c in cases:
        i = free.index(min(free))
        free[i] += preamble + c.run_seconds * rate
    return max(free) if free else 0.0


def _secs(c, t0):
    return (c - t0) / CPS


def colbk_changes(log, t0):
    """COLBK's values as GTIA took them: [(seconds from t0, value)] at each change."""
    out, last = [], None
    for c, a, d, taken in log.writes:
        if a == COLBK and taken and d != last:
            out.append((_secs(c, t0), d))
            last = d
    return out


def voice1_notes(log, t0):
    """POKEY voice 1's notes as POKEY took the writes: from AUDC1's volume (bits 3-0) going above 0
    until it is 0 again: [(start s, length s or None if still on at the end, AUDF1, AUDC1)]."""
    out, audf, on = [], 0, None
    for c, a, d, taken in log.writes:
        if not taken:
            continue
        if a == AUDF1:
            audf = d
        elif a == AUDC1:
            if d & 0x0F and on is None:
                on = (c, audf, d)
            elif not d & 0x0F and on is not None:
                out.append((_secs(on[0], t0), (c - on[0]) / CPS, on[1], on[2]))
                on = None
    if on is not None:
        out.append((_secs(on[0], t0), None, on[1], on[2]))
    return out


def handover(log):
    """The dead test's hand-over: its tail at $BFE0 selects the cartridge's bank 0, the suite, with a write
    to $D500 (the diag repo's src/deadtest/main.asm, handover; src/cart/romsum.asm, $BFE0): the cycle of the
    first such write after the entry, or None."""
    e = log.entry[0] if log.entry else None
    for c, a, d, taken in log.writes:
        if a == BANK0 and e is not None and c > e:
            return c
    return None


def summary(folder, case):
    """The run's summary text, from its core.log (so a run stopped early is summarised to its last line)."""
    folder = Path(folder)
    empty = "Like hardware" if case.empty in (None, "hw") else case.empty
    head = (f"=== {case.name} ({case.question}): {MACHINES[case.machine]} {case.ram}K, menu code {case.code} "
            f"({CHIP_NAMES.get(case.code, '?')}), empty reads {empty}, "
            f"{case.seconds} s from the cartridge's entry (run {case.run_seconds} s), "
            f"snaps at {', '.join(str(s) for s in case.snaps)} s")
    lines = [head]
    inputs = folder / "inputs.txt"
    if inputs.is_file():
        lines.append("inputs: " + ", ".join(l.strip() for l in inputs.read_text().splitlines() if l.strip()))
    if not (folder / "core.log").is_file():
        return "\n".join(lines + ["run: no core.log"]) + "\n"
    log = corelog.parse_log(folder / "core.log")
    if not log.entry:
        lines.append("run: the cartridge was never entered")
        return "\n".join(lines) + "\n"
    t0 = log.entry[0]
    if log.end:
        lines.append(f"run: finished at {_secs(log.end[0], t0):.3f} s; last PC ${log.end[1]:04X} "
                     "(the last opcode fetch)")
    else:
        last = max([c for c, *_ in log.writes] + log.heartbeats + [t0])
        lines.append(f"run: not finished; the log ends by {_secs(last, t0):.3f} s; last PC unknown")
    for s in corelog.screens(log, t0):
        lines += corelog.screen_text(*s)
    lines.append("COLBK: " + (", ".join(f"{t:.3f} s ${v:02X}" for t, v in colbk_changes(log, t0)) or "never written"))
    notes = voice1_notes(log, t0)
    lines.append(f"voice 1's notes: {len(notes)}")
    lines += [f"  {s:.3f} s " + (f"{n * 1000:.0f} ms" if n is not None else "(on at the end)")
              + f" AUDF1 {f} AUDC1 ${c:02X}" for s, n, f, c in notes]
    pin = corelog.serial_pin(log)
    lines.append(f"serial pin: {len(corelog.serial_bytes_pin(log))} bytes")
    lines += [f"  pin: {l}" for l in pin]
    lines += [f"  serout: {l}" for l in corelog.serial_serout(log)]
    h = handover(log)
    lines.append(f"hand-over: yes, at {_secs(h, t0):.3f} s (a write to $D500)" if h is not None else "hand-over: no")
    return "\n".join(lines) + "\n"


def plan(cases, out, jobs, rate, preamble, backend="mcode"):
    out = str(out).replace("\\", "/")
    print(f"The question runs (ruling B13): {len(cases)} cases on the lean build ({backend}), "
          f"at most {jobs} at once:")
    for c in cases:
        print(f"  {c.name:16s} python sim/core/run_core.py run --out {out}/{c.name} "
              + " ".join(c.args(backend=backend)))
    print(f"To launch them: python sim/core/questions.py --out {out}"
          + (f" --backend {backend}" if backend != "mcode" else ""))
    wall = estimate(cases, jobs, rate, preamble)
    longest = max(c.run_seconds for c in cases)
    measured = (f"the lean build's speed with {MAX_JOBS} at once" if backend == "mcode"
                else "the lean build's speed on LLVM with four at once")
    print(f"Estimate: about {wall / 3600:.1f} h of wall time ({preamble:.0f} s of preamble, then up to {longest} s "
          f"at {rate:.0f} s of wall time per Atari second, {measured}, unless --rate and --preamble say otherwise)")


def needs_inputs(cases):
    need = ["A8_CAR", "QUARTUS_SIMLIB"]
    need += ["A8_OS_800"] if any(c.machine == "400800" for c in cases) else []
    need += ["A8_OS_XL"] if any(c.machine != "400800" for c in cases) else []
    return [v for v in need if not os.environ.get(v)]


def main(argv):
    ap = argparse.ArgumentParser(prog="questions.py", description=__doc__.split("\n\n")[0])
    ap.add_argument("--out", required=True, help="a folder for the runs, one sub-folder each")
    ap.add_argument("--smoke", action="store_true", help=f"every case for {SMOKE_SECONDS} s only")
    ap.add_argument("--plan", action="store_true", help="print the commands and the estimate; run nothing")
    ap.add_argument("--only", default="", help="the cases to run, by name, comma-separated")
    ap.add_argument("--jobs", type=int, default=MAX_JOBS, help=f"runs at once (1-{MAX_JOBS})")
    ap.add_argument("--backend", choices=sorted(SPEEDS), default="mcode", help="run_core.py's --backend")
    ap.add_argument("--rate", type=float, help="--plan: wall s per Atari s (default: the backend's, measured)")
    ap.add_argument("--preamble", type=float, help="--plan: wall s before the release (default: the backend's)")
    ap.add_argument("--simlib")
    a = ap.parse_args(argv)
    if not 1 <= a.jobs <= MAX_JOBS:
        ap.error(f"--jobs is 1 to {MAX_JOBS}")
    names = [n for n in a.only.split(",") if n]
    unknown = [n for n in names if n not in [c.name for c in CASES]]
    if unknown:
        ap.error(f"no case {', '.join(unknown)}: the cases are {', '.join(c.name for c in CASES)}")
    cases = [c for c in CASES if not names or c.name in names]
    out = Path(a.out)
    if a.plan:
        rate, preamble = SPEEDS[a.backend]
        plan(cases, out, a.jobs, a.rate or rate, a.preamble or preamble, a.backend)
        return 0
    if a.simlib:
        os.environ["QUARTUS_SIMLIB"] = a.simlib      # for the runs too
    missing = needs_inputs(cases)
    if missing:
        raise SystemExit(f"set {', '.join(missing)} (the inputs: see sim/core/README.md)")
    out.mkdir(parents=True, exist_ok=True)
    # the lean build once, before the runs start (each run's own build then finds it up to date)
    rc = subprocess.run(build_command(a.backend), cwd=ROOT,
                        env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1")).returncode
    if rc:
        return rc
    rcs = launch(cases, a.jobs, lambda c: Run(c, out, a.smoke, a.backend))
    texts = []
    for c in cases:
        text = summary(out / c.name, c)
        (out / c.name / "summary.txt").write_text(text, encoding="utf-8")
        texts.append(text)
    (out / "summary.txt").write_text("\n".join(texts), encoding="utf-8")
    for c in cases:
        print(f"{c.name}: exited {rcs[c]}")
    print(f"summaries: {out / 'summary.txt'}")
    return 0 if all(v == 0 for v in rcs.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
