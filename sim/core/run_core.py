#!/usr/bin/env python3
"""The whole-core GHDL bench's runner.

    python sim/core/run_core.py build [--lean] [--backend mcode|llvm] [--tops T ...] [--simlib DIR]
    python sim/core/run_core.py unit TB ... [--simlib DIR]
    python sim/core/run_core.py run [--lean] [--backend mcode|llvm] --out DIR --machine 400800|xl|xe [--ram K]
        [--os FILE] [--car FILE]
        [--basic FILE] [--fault N|NAME|0xCONFIG] [--ramfault ...] [--bank all|1-4|x1|xall] [--dbit N]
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

--machine incognito: Machine 400/800 with RAM 800 = Incognito. --os (or
A8_INCOG_FLASH) is then the board's 512K flash image, your own file, at SDRAM
$1000000; --t0 lock counts from the BIOS's hand-over (its write of $D380 bit
7); --rtc sends a clock as the MiSTer does; --blk-hold is the control whose
board never lets the cartridge in. sim/core/incog_boot.py reads the verdict.

dmatest: writes 48 bytes through the core's HPS DMA port at the RAM, the BASIC
area and the cartridge's end, reads them back and peeks them in the SDRAM chip.

--lean (build, run): the lean build, with stand-ins for the blocks Mike's saved
settings switch off (core_files.LEAN_STANDINS, sim/core/lean; the README's "The
lean build"), in its own work library, sim/core_sim/work_lean. The full build
stays the reference; a run's inputs.txt says which build made it.

--backend (build, run): GHDL's mcode backend on Windows (the default), or its
LLVM backend (llvm; on Linux called directly: NativeLlvm, Debian's ghdl-llvm;
on Windows in WSL, the README's "GHDL's LLVM backend"): A8_GHDL_LLVM
names GHDL's LLVM build there (its bin/ghdl, a WSL path; ~/ for the home),
A8_WSL_DISTRO the distribution (unset: WSL's default), A8_LLVM_WORK the LLVM
build's own folder in WSL (unset: a8bench in the home), which holds its work
libraries, its patched copies and its lock: neither backend touches the other's.
GHDL in WSL reads and writes every file by its WSL path (/mnt/<drive>/...);
each top is linked into an executable, which a run starts with the generics and
options mcode's --elab-run gets. A run's inputs.txt says which backend made it.

GHDL is found as sim/run.py finds it (the GHDL environment variable, the local
sim/ghdl.path, or the PATH). The work library is sim/core_sim/work (ignored by
.gitignore's *_sim); sim/ghdl_sim, the unit benches' library, is not touched.
"""

import argparse
import os
import re
import shutil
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
STAMP = "build.stamp"                # in each work library
LOCK = "sim/core_sim/build.lock"     # one build at a time, full or lean: they share the patched copies

# GHDL's LLVM backend in WSL (--backend llvm): where it is, from the environment.
GHDL_LLVM_VAR = "A8_GHDL_LLVM"       # GHDL's LLVM build in WSL: its bin/ghdl (a WSL path; ~/ for the home)
WSL_DISTRO_VAR = "A8_WSL_DISTRO"     # the WSL distribution; unset: WSL's default
LLVM_WORK_VAR = "A8_LLVM_WORK"       # the LLVM build's folder in WSL (relative or ~/: in the home)
LLVM_WORK = "a8bench"                # its default, in the home
LLVM_OPT = ["-O2"]                   # LLVM's code generation (the README's "GHDL's LLVM backend": the speeds)


def ghdl_exe():
    exe, _ = core_files.run.find_ghdl()
    if exe is None:
        print(core_files.run.NO_GHDL)
        sys.exit(2)
    return exe


def rel(p):
    try:
        return Path(p).resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return str(p).replace("\\", "/")


def _fwd(p):
    return str(Path(p).resolve()).replace("\\", "/")


def rel_or_name(p):
    """p's path relative to the repo's root, or its name if it is outside."""
    try:
        return Path(p).resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return Path(p).name


def wsl_path(p):
    """A Windows path as WSL names it: a drive's as /mnt/<drive>/..., one in a WSL distribution's
    share (wsl.localhost or wsl$) as its own path there."""
    s = os.path.abspath(str(p)).replace("\\", "/")
    m = re.match(r"([A-Za-z]):(/.*)?$", s)
    if m:
        return "/mnt/" + m.group(1).lower() + (m.group(2) or "")
    m = re.match(r"/{2}(?:wsl\.localhost|wsl\$)/[^/]+(/.*)?$", s, re.I)
    if m:
        return m.group(1) or "/"
    raise ValueError(f"{p}: not on a drive or in a WSL distribution, so WSL has no path for it")


class Backend:
    """How a GHDL backend is called and where its build lives (MCODE, or an Llvm). workdir(lean) is a
    work library as GHDL names it; win(d) the same folder as this Python sees it; src(f) and file(f) a
    source and a run's file as GHDL names them."""

    def altera_dir(self, lean=False):
        return self.workdir(lean) + "/altera_mf"

    def wflags(self, lean=False):
        return self.flags + ["--workdir=" + self.workdir(lean), "-P" + self.altera_dir(lean)]

    def call(self, argv, timeout=3600, log=None, cwd=None):
        """Run argv from the repo root (or cwd); (exit code, output)."""
        try:
            p = subprocess.run(argv, cwd=cwd or ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               timeout=timeout)
            out = p.stdout.decode("utf-8", "replace")
            rc = p.returncode
        except subprocess.TimeoutExpired as e:
            out = (e.output or b"").decode("utf-8", "replace") + f"\n(GHDL stopped after {timeout} s)"
            rc = 124
        if log:
            Path(log).write_text(out, encoding="utf-8")
        return rc, out

    def ghdl(self, args, timeout=3600, log=None):
        return self.call(self.ghdl_argv() + args, timeout, log)

    def unique(self, files):
        """The sources as this backend analyses them: as given."""
        return files

    def describe(self):
        return self.name


class Mcode(Backend):
    """GHDL's mcode backend on Windows, run from the repo's root: the work libraries (the full build's,
    the lean build's: neither overwrites the other), the patched copies and the lock under sim/core_sim;
    --elab-run elaborates and runs a top in one step."""
    name = "mcode"
    flags = FLAGS
    patches = {}                     # no hunks beyond core_files.all_patches()
    patchdir = ROOT / PATCHDIR
    altera_src = ROOT / ALTERA_SRC
    lock = ROOT / LOCK

    def workdir(self, lean=False):
        return core_files.LEAN_WORKDIR if lean else WORKDIR

    def win(self, d):
        return ROOT / d

    def src(self, p):
        return rel(p)

    def file(self, p):
        return _fwd(p)

    def ghdl_argv(self):
        return [ghdl_exe()]

    def make(self, top, lean):
        return self.ghdl(["-m"] + self.wflags(lean) + [top])

    def elaborate(self, top, lean):
        return self.ghdl(["--elab-run"] + self.wflags(lean) + [top, "--no-run"])

    def run_argv(self, top, lean):
        return [ghdl_exe(), "--elab-run"] + self.wflags(lean) + [top]


MCODE = Mcode()


class Llvm(Backend):
    """GHDL's LLVM backend in WSL: GHDL (exe, a WSL path) run with wsl.exe in the backend's folder, root
    (a WSL path; root_win, the same folder as Windows sees it), which holds its work libraries (work,
    work_lean; altera_mf in each), its patched copies (patched), its altera_mf copy (altera_src) and its
    lock. Its copies add core_files.LLVM_PATCHES (rule (e2)) to the shared hunks: this backend's
    analysis takes a file's units in their order. A source whose name another source shares is
    analysed from a copy named by its path (unique): this backend names each object after its file.
    Every file is named by its WSL path. -m analyses and links each top into an executable in its
    library; a run starts the executable in the repo's root, as mcode runs, with the generics and
    options mcode's --elab-run gets."""
    name = "llvm"
    # one call in WSL, from the home: the folder made, its WSL and Windows paths, GHDL's path checked
    RESOLVE = ('mkdir -p -- "$1" && cd -- "$1" && pwd && wslpath -w "$PWD" && cd ~ '
               '&& g=$(realpath -e -- "$2") && [ -x "$g" ] && echo "$g"')

    def __init__(self, exe, root, root_win, distro=""):
        self.exe, self.root, self.root_win, self.distro = exe, root.rstrip("/"), Path(root_win), distro
        self.opt = list(LLVM_OPT)
        self.flags = FLAGS + self.opt
        self.patches = core_files.LLVM_PATCHES      # rule (e2), after all_patches()
        self.patchdir = self.root_win / "patched"
        self.altera_src = self.root_win / "altera_src"
        self.lock = self.root_win / "build.lock"
        self.wsl = self.wsl_in(self.root)            # GHDL's own calls: in the backend's folder

    def wsl_in(self, folder):
        """wsl.exe, to run a command in folder (a WSL path) of the distribution."""
        return ["wsl.exe"] + (["-d", self.distro] if self.distro else []) + ["--cd", folder, "--exec"]

    @classmethod
    def from_env(cls, env=None):
        """The backend A8_GHDL_LLVM, A8_WSL_DISTRO and A8_LLVM_WORK name, its folder made."""
        env = os.environ if env is None else env
        exe = env.get(GHDL_LLVM_VAR, "").strip()
        if not exe:
            raise SystemExit(f"--backend llvm: set {GHDL_LLVM_VAR} to GHDL's LLVM build in WSL, its bin/ghdl "
                             "(a WSL path; ~/ for the home): see sim/core/README.md")
        distro = env.get(WSL_DISTRO_VAR, "").strip()
        work = env.get(LLVM_WORK_VAR, "").strip() or LLVM_WORK

        def from_home(s):   # the call runs in the home: ~/x is x there
            return "." if s == "~" else s[2:] if s.startswith("~/") else s
        argv = (["wsl.exe"] + (["-d", distro] if distro else [])
                + ["--cd", "~", "--exec", "sh", "-c", cls.RESOLVE, "sh", from_home(work), from_home(exe)])
        try:
            p = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300)
        except (OSError, subprocess.TimeoutExpired) as e:
            raise SystemExit(f"--backend llvm: wsl.exe failed: {e}")
        text = p.stdout.decode("utf-16-le" if b"\0" in p.stdout else "utf-8", "replace")  # wsl.exe's own: UTF-16
        lines = text.splitlines()
        if p.returncode or len(lines) != 3:
            raise SystemExit(f"--backend llvm: WSL {distro or '(the default distribution)'} could not make the folder "
                             f"{work} or find GHDL at {exe} (an executable):\n{text}")
        return cls(lines[2], lines[0], lines[1], distro)

    def workdir(self, lean=False):
        return "work_lean" if lean else "work"

    def win(self, d):
        return self.root_win / d

    def src(self, p):
        """A file's WSL path: one in the backend's folder by its place there, any other by wsl_path()."""
        try:
            return self.root + "/" + Path(p).relative_to(self.root_win).as_posix()
        except ValueError:
            return wsl_path(p)

    file = src

    def unique(self, files):
        """The sources, each one whose file name (in any case) another shares replaced by a copy in the
        backend's folder, unique/<its path, / as __>: GHDL's LLVM backend writes each file's object
        as <its name>.o in the library, so the three top.vhdl (pokeymax's sample, sid and psg), the two
        mixer.vhdl and the two envelope.vhdl would overwrite each other's."""
        names = [Path(f).name.lower() for f in files]
        out = []
        for f, n in zip(files, names):
            if names.count(n) == 1:
                out.append(f)
                continue
            f = Path(f)
            rel = f.relative_to(self.patchdir) if f.is_relative_to(self.patchdir) else Path(rel_or_name(f))
            copy = self.root_win / "unique" / "__".join(rel.parts)
            core_files.write_if_changed(copy, f.read_bytes().decode("latin-1"))
            out.append(copy)
        return out

    def ghdl_argv(self):
        return self.wsl + [self.exe]

    def executable(self, top, lean):
        return self.workdir(lean) + "/" + top

    def make(self, top, lean):
        return self.ghdl(["-m"] + self.wflags(lean) + ["-o", self.executable(top, lean), top])

    def elaborate(self, top, lean):
        return self.call(self.run_argv(top, lean) + ["--no-run"])

    def run_argv(self, top, lean):
        # In the repo's root, as mcode runs: the core names some init files by their paths from there
        # (vbxe.vhdl:29, :673-697: rtl/vbxe/pal_*.mif). GHDL writes its reports to stdout, which a pipe would
        # hold until the end: stdbuf makes it line-buffered, so each heartbeat's progress line comes when
        # it is written.
        return self.wsl_in(wsl_path(ROOT)) + ["stdbuf", "-oL", "-eL", self.root + "/" + self.executable(top, lean)]

    def describe(self):
        return " ".join([self.name] + self.opt)


class NativeLlvm(Llvm):
    """GHDL's LLVM backend run natively on Linux (a bench server, 2026-12-11): the same patches,
    copies, flags and work libraries as Llvm, but GHDL is called directly (no wsl.exe), its own
    calls in the backend's folder, and every file named by the path this Python uses. GHDL:
    A8_GHDL_LLVM, else ghdl-llvm on the PATH (Debian's ghdl-llvm package); the folder: A8_LLVM_WORK,
    else sim/core_llvm_sim in the repo (ignored by .gitignore's *_sim)."""

    def __init__(self, exe, root):
        super().__init__(exe, str(root), root)

    def wsl_in(self, folder):
        return []

    def ghdl(self, args, timeout=3600, log=None):
        return self.call(self.ghdl_argv() + args, timeout, log, cwd=self.root)

    def src(self, p):
        return Path(p).as_posix()

    file = src

    def run_argv(self, top, lean):
        return ["stdbuf", "-oL", "-eL", self.root + "/" + self.executable(top, lean)]

    @classmethod
    def from_env(cls, env=None):
        env = os.environ if env is None else env
        exe = env.get(GHDL_LLVM_VAR, "").strip() or shutil.which("ghdl-llvm") or ""
        if not exe or not os.access(exe, os.X_OK):
            raise SystemExit("--backend llvm: no GHDL LLVM build: install ghdl-llvm (Debian) or set "
                             f"{GHDL_LLVM_VAR} to its bin/ghdl")
        root = Path(os.path.expanduser(env.get(LLVM_WORK_VAR, "").strip() or str(ROOT / "sim" / "core_llvm_sim")))
        root.mkdir(parents=True, exist_ok=True)
        return cls(exe, root.resolve())


def backend_for(name):
    """--backend's value: MCODE, or the LLVM backend: through WSL on Windows (the environment
    names it), called directly elsewhere (NativeLlvm)."""
    if name == "mcode":
        return MCODE
    return Llvm.from_env() if os.name == "nt" else NativeLlvm.from_env()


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


def altera_sources(simlib, backend=MCODE):
    """altera_mf's files to analyse, as the backend's GHDL names them: each as given, or its sim-only
    patched copy (core_files.ALTERA_PATCHES) in the backend's altera_src; (paths, changed)."""
    out, changed = [], False
    for f in ALTERA_FILES:
        src = simlib / f
        if f in core_files.ALTERA_PATCHES:
            text = src.read_text(encoding="latin-1")
            patched = core_files.run.apply_patches(text, core_files.ALTERA_PATCHES[f], f)
            changed |= core_files.write_if_changed(backend.altera_src / f, patched)
            out.append(backend.src(backend.altera_src / f))
        else:
            out.append(backend.src(src))
    return out, changed


def build_altera(simlib, lean=False, backend=MCODE):
    b = backend
    lib = b.win(b.altera_dir(lean))
    lib.mkdir(parents=True, exist_ok=True)
    files, changed = altera_sources(simlib, b)
    if (lib / "altera_mf-obj93.cf").is_file() and not changed:
        return 0, ""
    return b.ghdl(["-a"] + b.flags + ["--work=altera_mf", "--workdir=" + b.altera_dir(lean)] + files)


def _stamp(files, tops, flags=FLAGS):
    """A digest of every source's text, the flags and the tops: a build with the same one is skipped,
    so runs started together never rewrite the library one of them is reading."""
    import hashlib
    h = hashlib.sha256(" ".join(flags + sorted(tops)).encode())
    for f in files:
        h.update(str(f).encode())
        h.update(Path(f).read_bytes())
    return h.hexdigest()


def build(simlib, tops, quiet=False, lean=False, backend=MCODE):
    """Analyse and elaborate each top (in the lean build with lean; with the backend's GHDL): 0 and
    "BUILD OK", else 1 and GHDL's errors."""
    t = time.time()
    b = backend
    b.win(b.workdir(lean)).mkdir(parents=True, exist_ok=True)
    for _ in range(1200):  # one build at a time: wait for another process's
        try:
            fd = os.open(b.lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            os.close(fd)
            break
        except FileExistsError:
            time.sleep(0.5)
    else:
        print(f"{rel(b.lock)} held for 10 minutes: remove it if no build is running")
        return 1
    try:
        return _build(simlib, tops, quiet, t, lean, b)
    finally:
        b.lock.unlink()


def _build(simlib, tops, quiet, t, lean, b):
    rc, out = build_altera(simlib, lean, b)
    if rc:
        print("altera_mf: FAILED\n" + tail(out))
        return 1
    try:
        files = (core_files.lean_sources if lean else core_files.patched_sources)(b.patchdir, extra=b.patches)
    except core_files.run.PatchError as e:
        print(f"PATCH FAILED: {e}")
        return 1
    files = b.unique(files)
    what = ", ".join(tops) + ("; lean" if lean else "") + ("" if b is MCODE else "; " + b.describe())
    stamp = _stamp([b.altera_src / f for f in core_files.ALTERA_PATCHES] + files, tops, b.flags)
    stamp_file = b.win(b.workdir(lean)) / STAMP
    old = stamp_file.read_text().split() if stamp_file.is_file() else []
    if stamp in old:
        if not quiet:
            print(f"BUILD OK ({what}; up to date)")
        return 0
    rc, out = b.ghdl(["-i"] + b.flags + ["--workdir=" + b.workdir(lean)] + [b.src(f) for f in files])
    if rc:
        print("ghdl -i: FAILED\n" + tail(out))
        return 1
    for top in tops:
        rc, out = b.make(top, lean)
        if rc:
            print(f"ghdl -m {top}: FAILED\n" + tail(out))
            return 1
        rc, out = b.elaborate(top, lean)
        if rc:
            print(f"{top}: elaborating with --no-run FAILED\n" + tail(out))
            return 1
    stamp_file.write_text("\n".join((old + [stamp])[-8:]) + "\n")
    if not quiet:
        print(f"BUILD OK ({what}; {time.time() - t:.1f} s)")
    return 0


def unit(names, simlib):
    """Build those testbenches (mcode) and run each; 0 when every one prints '<tb>: PASS' and exits 0."""
    if build(simlib, names, quiet=True):
        return 1
    ok = True
    for tb in names:
        rc, out = MCODE.ghdl(["--elab-run"] + MCODE.wflags() + [tb, "--assert-level=error"])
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


OS_VAR = {"400800": "A8_OS_800", "xl": "A8_OS_XL", "xe": "A8_OS_XL", "incognito": "A8_INCOG_FLASH"}


def make_case(a):
    """(corecase.Case, the SDRAM image) from run's arguments."""
    import corecase as cc
    ram = a.ram or {"400800": 48, "xl": 64, "xe": 128, "incognito": 0}[a.machine]
    os_rom = _env_path(a.os, OS_VAR[a.machine], "OS ROM").read_bytes()
    car = _env_path(a.car, "A8_CAR", "cartridge (.car)").read_bytes()
    basic = None
    if a.basic or os.environ.get("A8_BASIC"):
        basic = _env_path(a.basic, "A8_BASIC", "BASIC ROM").read_bytes()
    os16k = a.machine == "400800" and len(os_rom) == 16384
    status = cc.machine_status(a.machine, ram, os16k) | cc.fault_status(a.fault, a.ramfault, a.bank, a.dbit, a.empty)
    if a.exp:
        status = cc.expansion_status(a.machine, status, a.exp)
    status |= a.weak << cc.ST_WEAK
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
    case = cc.Case(status=status, cart=sel, flt=flt, t0=("reset", "cart", "lock").index(a.t0),
                   rtc=cc.rtc_word(a.rtc) if a.rtc else 0, blk_hold=a.blk_hold,
                   keys=cc.parse_keys(a.keys), snaps=[sec(float(s)) for s in a.snap.split(",")] if a.snap else [],
                   pcs=pcs, reads=reads, stop=sec(a.seconds), heartbeat=sec(a.heartbeat))
    return case, image


def tb_core_argv(b, out, lean=False):
    """The command that runs tb_core on out/case.txt and out/mem.txt with the backend b: mcode's
    --elab-run, or the LLVM executable, with the same generics and options."""
    return b.run_argv("tb_core", lean) + [
        "-gCASE_FILE=" + b.file(out / "case.txt"), "-gMEM_FILE=" + b.file(out / "mem.txt"),
        "-gLOG_FILE=" + b.file(out / "core.log"), "--ieee-asserts=disable", "--assert-level=error"]


def run_ghdl(out, simlib, label, lean=False, backend=MCODE):
    """Build tb_core (the lean build with lean; with the backend's GHDL), run it on out/case.txt and
    out/mem.txt, stream the progress; GHDL's exit code."""
    import corecase as cc
    if build(simlib, ["tb_core"], quiet=True, lean=lean, backend=backend):
        return 1
    args = tb_core_argv(backend, out, lean)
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


def inputs_text(os_rom, car, lean, b):
    """inputs.txt: the OS's and the cartridge's CRC32s, the build (lean or full) and the backend."""
    import zlib
    return ("".join(f"{k} {zlib.crc32(p.read_bytes()) & 0xFFFFFFFF:08X}\n" for k, p in (("os", os_rom), ("car", car)))
            + f"build {'lean' if lean else 'full'}\nbackend {b.describe()}\n")


def cmd_run(a):
    import corecase as cc
    b = backend_for(a.backend)
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    case, image = make_case(a)
    cc.write_case(out / "case.txt", case)
    cc.write_mem(out / "mem.txt", image)
    os_rom = _env_path(a.os, OS_VAR[a.machine], "OS ROM")
    car = _env_path(a.car, "A8_CAR", "cartridge (.car)")
    (out / "inputs.txt").write_text(inputs_text(os_rom, car, a.lean, b))
    rc = run_ghdl(out, simlib_dir(a.simlib), out.name, a.lean, b)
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


def parser():
    ap = argparse.ArgumentParser(prog="run_core.py", description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    lean_help = "the lean build (stand-ins for the blocks Mike's settings switch off), in its own work library"
    backend_help = ("GHDL's mcode backend (the default) or its LLVM backend in WSL (A8_GHDL_LLVM, A8_WSL_DISTRO, "
                    "A8_LLVM_WORK), each in its own work libraries")
    b = sub.add_parser("build", help="analyse and elaborate the tops")
    b.add_argument("--tops", nargs="+", default=["atari800top"])
    b.add_argument("--lean", action="store_true", help=lean_help)
    b.add_argument("--backend", choices=["mcode", "llvm"], default="mcode", help=backend_help)
    b.add_argument("--simlib")
    u = sub.add_parser("unit", help="build and run bench unit testbenches")
    u.add_argument("names", nargs="+")
    u.add_argument("--simlib")
    r = sub.add_parser("run", help="run a case on tb_core")
    r.add_argument("--lean", action="store_true", help=lean_help)
    r.add_argument("--backend", choices=["mcode", "llvm"], default="mcode", help=backend_help)
    r.add_argument("--out", required=True)
    r.add_argument("--machine", required=True, choices=["400800", "xl", "xe", "incognito"])
    r.add_argument("--ram", type=int)
    r.add_argument("--exp", help="a RAM expansion of the menu: corecase.py's EXPANSIONS")
    r.add_argument("--weak", action="store_true", help="Exp RAM Weak Power")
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
    r.add_argument("--t0", choices=["reset", "cart", "lock"], default="cart")
    r.add_argument("--rtc", default="", help="the clock the MiSTer sends with the settings: YYMMDDhhmmssW, W 0 = Sunday")
    r.add_argument("--blk-hold", action="store_true", help="the control: the Incognito's BLK is never cleared")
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
    return ap


def main(argv):
    a = parser().parse_args(argv)
    if a.cmd == "run":
        return cmd_run(a)
    if a.cmd == "dmatest":
        return cmd_dmatest(a)
    if a.cmd == "build":
        return build(simlib_dir(a.simlib), a.tops, lean=a.lean, backend=backend_for(a.backend))
    if a.cmd == "unit":
        return unit(a.names, simlib_dir(a.simlib))
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
