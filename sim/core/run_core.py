#!/usr/bin/env python3
"""The whole-core GHDL bench's runner.

    python sim/core/run_core.py build [--tops T ...] [--simlib DIR]
    python sim/core/run_core.py unit TB ... [--simlib DIR]

build: analyses Altera's altera_mf simulation library once (from --simlib, by
default the QUARTUS_SIMLIB environment variable: Quartus's quartus/eda/sim_lib),
imports every core file (sim/core/core_files.py: files800.qip's list, with the
sim-only patched copies) and the bench's files, makes each top and elaborates
it without running it. It prints "BUILD OK" and exits 0, or prints GHDL's
errors and exits 1.

unit: builds the named testbenches and runs each; "<tb>: PASS" when GHDL exits
0 and prints "<tb>: PASS".

GHDL is found as sim/run.py finds it (the GHDL environment variable, the local
sim/ghdl.path, or the PATH). The work library is sim/core_sim/work (ignored by
.gitignore's *_sim); sim/ghdl_sim, the unit benches' library, is not touched.
"""

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import core_files  # noqa: E402
from core_files import ROOT, WORKDIR, PATCHDIR, FLAGS  # noqa: E402

ALTERA_DIR = WORKDIR + "/altera_mf"
ALTERA_SRC = "sim/core_sim/altera_src"
ALTERA_FILES = ["altera_mf_components.vhd", "altera_mf.vhd"]
TAIL_LINES = 40


def ghdl_exe():
    exe, _ = core_files.run.find_ghdl()
    if exe is None:
        print(core_files.run.NO_GHDL)
        sys.exit(2)
    return exe


def ghdl(args, timeout=3600, log=None):
    """Run GHDL from the repo root; (exit code, output)."""
    try:
        p = subprocess.run([ghdl_exe()] + args, cwd=ROOT, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, timeout=timeout)
        out = p.stdout.decode("utf-8", "replace")
        rc = p.returncode
    except subprocess.TimeoutExpired as e:
        out = (e.output or b"").decode("utf-8", "replace") + f"\n(GHDL stopped after {timeout} s)"
        rc = 124
    if log:
        Path(log).write_text(out, encoding="utf-8")
    return rc, out


def wflags():
    return FLAGS + ["--workdir=" + WORKDIR, "-P" + ALTERA_DIR]


def simlib_dir(arg):
    s = arg or os.environ.get("QUARTUS_SIMLIB", "")
    if not s:
        print("no Altera simulation library: give --simlib or set QUARTUS_SIMLIB "
              "(Quartus's quartus/eda/sim_lib, holding altera_mf.vhd)")
        sys.exit(2)
    d = Path(s)
    for f in ALTERA_FILES:
        if not (d / f).is_file():
            print(f"{f} not found in the simulation library folder given")
            sys.exit(2)
    return d


def tail(out, n=TAIL_LINES):
    lines = out.splitlines()
    errs = [l for l in lines if "error" in l.lower()]
    show = errs[:n] if errs else lines[-n:]
    return "\n".join("    " + l for l in show)


def altera_sources(simlib):
    """altera_mf's files to analyse: each as given, or its sim-only patched copy
    (core_files.ALTERA_PATCHES) under sim/core_sim/altera_src; (paths, changed)."""
    out, changed = [], False
    for f in ALTERA_FILES:
        src = simlib / f
        if f in core_files.ALTERA_PATCHES:
            text = src.read_text(encoding="latin-1")
            patched = core_files.run.apply_patches(text, core_files.ALTERA_PATCHES[f], f)
            changed |= core_files.write_if_changed(ROOT / ALTERA_SRC / f, patched)
            out.append(ALTERA_SRC + "/" + f)
        else:
            out.append(str(src).replace("\\", "/"))
    return out, changed


def build_altera(simlib):
    (ROOT / ALTERA_DIR).mkdir(parents=True, exist_ok=True)
    files, changed = altera_sources(simlib)
    if (ROOT / ALTERA_DIR / "altera_mf-obj93.cf").is_file() and not changed:
        return 0, ""
    return ghdl(["-a"] + FLAGS + ["--work=altera_mf", "--workdir=" + ALTERA_DIR] + files)


def rel(p):
    try:
        return Path(p).resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return str(p).replace("\\", "/")


def build(simlib, tops, quiet=False):
    """Analyse and elaborate each top: 0 and "BUILD OK", else 1 and GHDL's errors."""
    t = time.time()
    rc, out = build_altera(simlib)
    if rc:
        print("altera_mf: FAILED\n" + tail(out))
        return 1
    try:
        files = core_files.patched_sources(ROOT / PATCHDIR)
    except core_files.run.PatchError as e:
        print(f"PATCH FAILED: {e}")
        return 1
    rc, out = ghdl(["-i"] + FLAGS + ["--workdir=" + WORKDIR] + [rel(f) for f in files])
    if rc:
        print("ghdl -i: FAILED\n" + tail(out))
        return 1
    for top in tops:
        rc, out = ghdl(["-m"] + wflags() + [top])
        if rc:
            print(f"ghdl -m {top}: FAILED\n" + tail(out))
            return 1
        rc, out = ghdl(["--elab-run"] + wflags() + [top, "--no-run"])
        if rc:
            print(f"ghdl --elab-run {top} --no-run: FAILED\n" + tail(out))
            return 1
    if not quiet:
        print(f"BUILD OK ({', '.join(tops)}; {time.time() - t:.1f} s)")
    return 0


def unit(names, simlib):
    """Build those testbenches and run each; 0 when every one prints '<tb>: PASS' and exits 0."""
    if build(simlib, names, quiet=True):
        return 1
    ok = True
    for tb in names:
        rc, out = ghdl(["--elab-run"] + wflags() + [tb, "--assert-level=error"])
        for line in out.splitlines():
            if ": PASS" in line or ": FAIL" in line or "latency" in line:
                print("    " + line.split("(report note): ")[-1])
        if rc == 0 and f"{tb}: PASS" in out:
            print(f"{tb}: PASS")
        else:
            ok = False
            print(f"{tb}: FAIL (GHDL exited {rc})\n" + "\n".join("    " + l for l in out.splitlines()[-TAIL_LINES:]))
    return 0 if ok else 1


def main(argv):
    ap = argparse.ArgumentParser(prog="run_core.py", description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="analyse and elaborate the tops")
    b.add_argument("--tops", nargs="+", default=["atari800top"])
    b.add_argument("--simlib")
    u = sub.add_parser("unit", help="build and run bench unit testbenches")
    u.add_argument("names", nargs="+")
    u.add_argument("--simlib")
    a = ap.parse_args(argv)
    if a.cmd == "build":
        return build(simlib_dir(a.simlib), a.tops)
    if a.cmd == "unit":
        return unit(a.names, simlib_dir(a.simlib))
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
