#!/usr/bin/env python3
"""The whole-core GHDL bench's runner.

    python sim/core/run_core.py build [--lean] [--tops T ...] [--simlib DIR]
    python sim/core/run_core.py unit TB ... [--simlib DIR]
    python sim/core/run_core.py run [--lean] --out DIR --machine 400800|xl|xe [--ram K] --os FILE --car FILE
        [--basic FILE] [--fault N|NAME|0xCONFIG] [--ramfault ...] [--bank ...] [--dbit N]
        [--empty hw|last|ff|random] [--flt FILE] --seconds S [--t0 reset|cart] [--keys NAME:T[:HOLD],...]
        [--snap T,...] [--pc T1:T2,...] [--reads LO-HI] [--heartbeat S] [--diag DIR] [--simlib DIR]
    python sim/core/run_core.py dmatest --out DIR [--simlib DIR]

build: analyses Altera's altera_mf simulation library once (from --simlib, by
default the QUARTUS_SIMLIB environment variable: Quartus's quartus/eda/sim_lib),
imports every core file (sim/core/core_files.py: files800.qip's list, with the
sim-only patched copies) and the bench's files, makes each top and elaborates
it without running it. It prints "BUILD OK" and exits 0, or prints GHDL's
errors and exits 1.

unit: builds the named testbenches and runs each; "<tb>: PASS" when GHDL exits
0 and prints "<tb>: PASS".

run: writes the case (case.txt) and the SDRAM image (mem.txt) into --out, builds
tb_core, runs it (the raw log core.log, GHDL's output ghdl.txt, the wall times
timing.txt) and prints a progress line at each heartbeat. --os defaults to
A8_OS_800 (400800) or A8_OS_XL, --car to A8_CAR, --basic to A8_BASIC if set;
--ram to 48, 64 or 128. Times are seconds; with --t0 cart (the default) they
count from the cartridge's entry, else from the reset's release.

dmatest: writes 48 bytes through the core's HPS DMA port at the RAM, the BASIC
area and the cartridge's end, reads them back and peeks them in the SDRAM chip.

--lean (build, run): the lean build, with stand-ins for the blocks Mike's saved
settings switch off (core_files.LEAN_STANDINS, sim/core/lean; the README's "The
lean build"), in its own work library, sim/core_sim/work_lean. The full build
stays the reference; a run's inputs.txt says which build made it.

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


def workdir(lean=False):
    """The work library: the full build's, or the lean build's (its own: neither overwrites the other)."""
    return core_files.LEAN_WORKDIR if lean else WORKDIR


def altera_dir(lean=False):
    return workdir(lean) + "/altera_mf"


def wflags(lean=False):
    return FLAGS + ["--workdir=" + workdir(lean), "-P" + altera_dir(lean)]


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


def build_altera(simlib, lean=False):
    (ROOT / altera_dir(lean)).mkdir(parents=True, exist_ok=True)
    files, changed = altera_sources(simlib)
    if (ROOT / altera_dir(lean) / "altera_mf-obj93.cf").is_file() and not changed:
        return 0, ""
    return ghdl(["-a"] + FLAGS + ["--work=altera_mf", "--workdir=" + altera_dir(lean)] + files)


def rel(p):
    try:
        return Path(p).resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return str(p).replace("\\", "/")


STAMP = "build.stamp"                # in each work library
LOCK = "sim/core_sim/build.lock"     # one build at a time, full or lean: they share the patched copies


def _stamp(files, tops):
    """A digest of every source's text, the flags and the tops: a build with the same one is skipped,
    so runs started together never rewrite the library one of them is reading."""
    import hashlib
    h = hashlib.sha256(" ".join(FLAGS + sorted(tops)).encode())
    for f in files:
        h.update(str(f).encode())
        h.update(Path(f).read_bytes())
    return h.hexdigest()


def build(simlib, tops, quiet=False, lean=False):
    """Analyse and elaborate each top (in the lean build with lean): 0 and "BUILD OK", else 1 and GHDL's errors."""
    t = time.time()
    (ROOT / workdir(lean)).mkdir(parents=True, exist_ok=True)
    lock = ROOT / LOCK
    for _ in range(1200):  # one build at a time: wait for another process's
        try:
            fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            os.close(fd)
            break
        except FileExistsError:
            time.sleep(0.5)
    else:
        print(f"{LOCK} held for 10 minutes: remove it if no build is running")
        return 1
    try:
        return _build(simlib, tops, quiet, t, lean)
    finally:
        lock.unlink()


def _build(simlib, tops, quiet, t, lean):
    rc, out = build_altera(simlib, lean)
    if rc:
        print("altera_mf: FAILED\n" + tail(out))
        return 1
    try:
        files = (core_files.lean_sources if lean else core_files.patched_sources)(ROOT / PATCHDIR)
    except core_files.run.PatchError as e:
        print(f"PATCH FAILED: {e}")
        return 1
    what = ", ".join(tops) + ("; lean" if lean else "")
    stamp = _stamp([ROOT / ALTERA_SRC / f for f in core_files.ALTERA_PATCHES] + files, tops)
    stamp_file = ROOT / workdir(lean) / STAMP
    old = stamp_file.read_text().split() if stamp_file.is_file() else []
    if stamp in old:
        if not quiet:
            print(f"BUILD OK ({what}; up to date)")
        return 0
    rc, out = ghdl(["-i"] + FLAGS + ["--workdir=" + workdir(lean)] + [rel(f) for f in files])
    if rc:
        print("ghdl -i: FAILED\n" + tail(out))
        return 1
    for top in tops:
        rc, out = ghdl(["-m"] + wflags(lean) + [top])
        if rc:
            print(f"ghdl -m {top}: FAILED\n" + tail(out))
            return 1
        rc, out = ghdl(["--elab-run"] + wflags(lean) + [top, "--no-run"])
        if rc:
            print(f"ghdl --elab-run {top} --no-run: FAILED\n" + tail(out))
            return 1
    stamp_file.write_text("\n".join((old + [stamp])[-8:]) + "\n")
    if not quiet:
        print(f"BUILD OK ({what}; {time.time() - t:.1f} s)")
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


# ---------------------------------------------------------------- run, dmatest

def _env_path(arg, var, what):
    s = arg or (os.environ.get(var, "") if var else "")
    if not s:
        raise SystemExit(f"no {what}: give it on the command line" + (f" or set {var}" if var else ""))
    p = Path(s)
    if not p.is_file():
        raise SystemExit(f"{what} not found: {s}")
    return p


def _fwd(p):
    return str(Path(p).resolve()).replace("\\", "/")


def make_case(a):
    """(corecase.Case, the SDRAM image) from run's arguments."""
    import corecase as cc
    ram = a.ram or {"400800": 48, "xl": 64, "xe": 128}[a.machine]
    os_rom = _env_path(a.os, "A8_OS_800" if a.machine == "400800" else "A8_OS_XL", "OS ROM").read_bytes()
    car = _env_path(a.car, "A8_CAR", "cartridge (.car)").read_bytes()
    basic = None
    if a.basic or os.environ.get("A8_BASIC"):
        basic = _env_path(a.basic, "A8_BASIC", "BASIC ROM").read_bytes()
    os16k = a.machine == "400800" and len(os_rom) == 16384
    status = cc.machine_status(a.machine, ram, os16k) | cc.fault_status(a.fault, a.ramfault, a.bank, a.dbit, a.empty)
    sel, img = cc.car_payload(car)
    image = cc.sdram_image(a.machine, os_rom, img, basic)
    flt = _env_path(a.flt, "", ".flt file").read_bytes() if a.flt else b""
    sec = cc.seconds_to_cycles
    pcs = []
    for w in (a.pc.split(",") if a.pc else []):
        t1, t2 = w.split(":")
        pcs.append((sec(float(t1)), sec(float(t2))))
    reads = None
    if a.reads:
        lo, hi = a.reads.split("-")
        reads = (int(lo, 16), int(hi, 16))
    case = cc.Case(status=status, cart=sel, flt=flt, t0=1 if a.t0 == "cart" else 0,
                   keys=cc.parse_keys(a.keys), snaps=[sec(float(s)) for s in a.snap.split(",")] if a.snap else [],
                   pcs=pcs, reads=reads, stop=sec(a.seconds), heartbeat=sec(a.heartbeat))
    return case, image


def run_ghdl(out, simlib, label, lean=False):
    """Build tb_core (the lean build with lean), run it on out/case.txt and out/mem.txt, stream the
    progress; GHDL's exit code."""
    import corecase as cc
    if build(simlib, ["tb_core"], quiet=True, lean=lean):
        return 1
    args = [ghdl_exe(), "--elab-run"] + wflags(lean) + ["tb_core",
            "-gCASE_FILE=" + _fwd(out / "case.txt"), "-gMEM_FILE=" + _fwd(out / "mem.txt"),
            "-gLOG_FILE=" + _fwd(out / "core.log"), "--ieee-asserts=disable", "--assert-level=error"]
    t0 = time.time()
    marks = []                     # (wall s, what, value)
    first_h = None
    with open(out / "ghdl.txt", "w", encoding="utf-8") as save:
        p = subprocess.Popen(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        for raw in p.stdout:
            line = raw.decode("utf-8", "replace").rstrip()
            save.write(line + "\n")
            save.flush()
            note = line.split("(report note): ")
            if len(note) < 2:
                continue
            msg = note[1]
            w = time.time() - t0
            if msg.startswith("case:"):
                marks.append((w, "elaborated", 0))
            elif msg.startswith("R "):
                marks.append((w, "released", int(msg.split()[1])))
                print(f"{label}: released at {w:.0f} s wall", flush=True)
            elif msg.startswith("H "):
                c = int(msg.split()[1])
                marks.append((w, "H", c))
                if first_h is None:
                    first_h = (w, c)
                    rate = ""
                else:
                    rate = f", {(w - first_h[0]) / ((c - first_h[1]) / cc.CPS):.0f} s wall per Atari s"
                print(f"{label}: {c / cc.CPS:.3f} Atari s at {w:.0f} s wall{rate}", flush=True)
            elif msg.startswith("tb_core: done"):
                marks.append((w, "done", 0))
        rc = p.wait()
    total = time.time() - t0
    with open(out / "timing.txt", "w", encoding="utf-8") as f:
        for w, what, v in marks:
            f.write(f"{w:.1f} {what} {v}\n")
        f.write(f"{total:.1f} exit {rc}\n")
    print(f"{label}: GHDL exited {rc} after {total:.0f} s wall", flush=True)
    return rc


def cmd_run(a):
    import corecase as cc
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    case, image = make_case(a)
    cc.write_case(out / "case.txt", case)
    cc.write_mem(out / "mem.txt", image)
    import zlib
    os_rom = _env_path(a.os, "A8_OS_800" if a.machine == "400800" else "A8_OS_XL", "OS ROM")
    car = _env_path(a.car, "A8_CAR", "cartridge (.car)")
    (out / "inputs.txt").write_text("".join(f"{k} {zlib.crc32(p.read_bytes()) & 0xFFFFFFFF:08X}\n"
                                            for k, p in (("os", os_rom), ("car", car)))
                                    + f"build {'lean' if a.lean else 'full'}\n")
    rc = run_ghdl(out, simlib_dir(a.simlib), out.name, a.lean)
    if rc == 0:
        write_reports_for(out, a)
    return rc


def write_reports_for(out, a):
    """corelog's reports for a finished run, with sim.py's decoders when --diag or A8_DIAG_REPO is given."""
    import corelog
    log = corelog.parse_log(out / "core.log")
    diag = a.diag or os.environ.get("A8_DIAG_REPO", "")
    simpy = corelog.load_simpy(Path(diag)) if diag and (Path(diag) / "tools" / "sim.py").is_file() else None
    corelog.write_reports(log, out, simpy)
    print((out / "report.txt").read_text(), end="")


def cmd_dmatest(a):
    import corecase as cc
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    cc.write_case(out / "case.txt", cc.Case(status=cc.machine_status("400800", 48), cart=0, dmatest=True, heartbeat=0))
    cc.write_mem(out / "mem.txt", {})
    rc = run_ghdl(out, simlib_dir(a.simlib), "dmatest")
    if rc == 0:
        lines = [l.split() for l in (out / "core.log").read_text().splitlines() if l.startswith("M ")]
        bad = [l for l in lines if not (l[3] == l[4] == l[5])]
        print(f"dmatest: {len(lines)} bytes, {len(bad)} wrong" + ("" if bad or len(lines) != 48 else ": PASS"))
        for l in bad[:8]:
            print("    " + " ".join(l))
        return 0 if len(lines) == 48 and not bad else 1
    return rc


def main(argv):
    ap = argparse.ArgumentParser(prog="run_core.py", description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    lean_help = "the lean build (stand-ins for the blocks Mike's settings switch off), in its own work library"
    b = sub.add_parser("build", help="analyse and elaborate the tops")
    b.add_argument("--tops", nargs="+", default=["atari800top"])
    b.add_argument("--lean", action="store_true", help=lean_help)
    b.add_argument("--simlib")
    u = sub.add_parser("unit", help="build and run bench unit testbenches")
    u.add_argument("names", nargs="+")
    u.add_argument("--simlib")
    r = sub.add_parser("run", help="run a case on tb_core")
    r.add_argument("--lean", action="store_true", help=lean_help)
    r.add_argument("--out", required=True)
    r.add_argument("--machine", required=True, choices=["400800", "xl", "xe"])
    r.add_argument("--ram", type=int)
    r.add_argument("--os")
    r.add_argument("--car")
    r.add_argument("--basic")
    r.add_argument("--fault")
    r.add_argument("--ramfault")
    r.add_argument("--bank")
    r.add_argument("--dbit", type=int)
    r.add_argument("--empty")
    r.add_argument("--flt")
    r.add_argument("--seconds", type=float, required=True)
    r.add_argument("--t0", choices=["reset", "cart"], default="cart")
    r.add_argument("--keys", default="")
    r.add_argument("--snap", default="")
    r.add_argument("--pc", default="")
    r.add_argument("--reads", default="")
    r.add_argument("--heartbeat", type=float, default=0.1)
    r.add_argument("--diag")
    r.add_argument("--simlib")
    d = sub.add_parser("dmatest", help="the DMA test: the SDRAM layout through the core's own HPS DMA port")
    d.add_argument("--out", required=True)
    d.add_argument("--simlib")
    a = ap.parse_args(argv)
    if a.cmd == "run":
        return cmd_run(a)
    if a.cmd == "dmatest":
        return cmd_dmatest(a)
    if a.cmd == "build":
        return build(simlib_dir(a.simlib), a.tops, lean=a.lean)
    if a.cmd == "unit":
        return unit(a.names, simlib_dir(a.simlib))
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
