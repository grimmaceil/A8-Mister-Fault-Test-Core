#!/usr/bin/env python3
"""Run the Atari800_Faults GHDL testbenches.

    python sim/run.py [tb ...]

With no argument it runs every testbench in TESTBENCHES. For each one it
analyzes the testbench's files in order (ghdl -a), then elaborates and runs
it (ghdl --elab-run ... --assert-level=error), and prints:

    <tb>: PASS   GHDL exited 0 and its output contains "<tb>: PASS"
    <tb>: FAIL   otherwise, followed by the last 20 lines of GHDL's output
    <tb>: SKIP   the testbench's own .vhd file doesn't exist yet

The exit code is 1 if any testbench fails, else 0.

GHDL's executable is found in this order (find_ghdl()):

    1. the GHDL environment variable, if it is set;
    2. sim/ghdl.path, a local file holding one line, the executable's path.
       It is never committed: add "sim/ghdl.path" to .git/info/exclude;
    3. "ghdl" on the PATH.

If none of them gives one, run.py says so and exits 2. The work library is
sim/ghdl_sim, which .gitignore's *_sim ignores.

Ruling FR1: GHDL rejects four upstream lines (cart_logic.vhd:587,
address_decoder.vhdl:632, :1688, :1690). Those files are analyzed from
sim-only copies in sim/ghdl_sim/patched; the files under rtl/ are never
changed. Each patch replaces whole lines one for one, so a copy keeps the
upstream line numbers and GHDL's messages point at the upstream lines. A
patch is found by its source lines' text (leading and trailing white space
ignored), not by line number, so edits elsewhere in the file (Task 3's
tags) don't move it. If a patch's source lines don't appear exactly once,
the run stops that testbench with "PATCH FAILED": update PATCHES to match
the new upstream text.
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GHDL_PATH_FILE = "sim/ghdl.path"   # local, never committed (.git/info/exclude)


def find_ghdl():
    """(GHDL's executable, where that came from), or (None, None).

    The GHDL environment variable, else the first line of sim/ghdl.path,
    else ghdl on the PATH. A path is used as given: if it is wrong, the
    first GHDL call says so and names where the path came from.
    """
    env = os.environ.get("GHDL", "").strip()
    if env:
        return env, "the GHDL environment variable"
    path_file = ROOT / GHDL_PATH_FILE
    if path_file.is_file():
        lines = path_file.read_text(encoding="utf-8-sig").splitlines()
        first = lines[0].strip().strip('"') if lines else ""
        if first:
            return first, GHDL_PATH_FILE
    on_path = shutil.which("ghdl")
    if on_path:
        return on_path, "the PATH"
    return None, None


GHDL, GHDL_FROM = find_ghdl()
NO_GHDL = f"""GHDL not found. Tell run.py where ghdl's executable is, in one of these ways:
  1. set the GHDL environment variable to its path;
  2. or put its path on one line in {GHDL_PATH_FILE} (a local file: add
     "{GHDL_PATH_FILE}" to .git/info/exclude so it is never committed);
  3. or put ghdl on the PATH."""
WORKDIR = "sim/ghdl_sim"
PATCHDIR = WORKDIR + "/patched"
FLAGS = ["--std=93c", "-fsynopsys", "-frelaxed", "--workdir=" + WORKDIR, "-P" + WORKDIR]   # -P: library "base"
TAIL_LINES = 20
TIMEOUT_S = 600  # per GHDL call: a testbench that never stops its clock

FAULT_INJECT = "rtl/common/a8core/fault_inject.vhd"
DECODER_CHAIN = [  # Task 0 step 7's five files
    "rtl/common/components/generic_ram_infer.vhdl",
    "rtl/common/a8core/freezer_logic.vhd",
    "rtl/common/a8core/pbi_rom.vhdl",
    "rtl/common/a8core/cart_logic.vhd",
    "rtl/common/a8core/incognito.vhd",
    "rtl/common/a8core/address_decoder.vhdl",
]

# tb_decoder_same's other side: the decoder and its chain as they were before the Incognito's hooks, taken from
# git at BASE_REV into GHDL's library "base" (the same FR1 patches; nothing of it is kept in the tree).
BASE_REV = "57874c2fbac95bebfbdd7cd3ff706bd80b1ec6c8"
BASE_CHAIN = [f for f in DECODER_CHAIN if not f.endswith("incognito.vhd")]
WITH_BASE = ["tb_decoder_same"]

# Each testbench's files, in analysis order; the last is the testbench itself.
TESTBENCHES = {
    "tb_fault_inject": [FAULT_INJECT, "sim/tb_fault_inject.vhd"],
    # fault_inject.vhd for fault_inject_pkg's SRC_x, the codes the tags are checked against
    "tb_address_decoder_tags": [FAULT_INJECT] + DECODER_CHAIN + ["sim/tb_address_decoder_tags.vhd"],
    # fault_file.vhd for the testbench's pair, fault_file feeding fault_config
    "tb_fault_config": [FAULT_INJECT, "rtl/fault_file.vhd", "rtl/fault_config.vhd", "sim/tb_fault_config.vhd"],
    # fault_inject.vhd for fault_inject_pkg: the .flt format's constants and byte_mask
    "tb_fault_file": [FAULT_INJECT, "rtl/fault_file.vhd", "sim/tb_fault_file.vhd"],
    # the decoder with the Incognito on: each of the board's windows
    "tb_decoder_incog": [FAULT_INJECT] + DECODER_CHAIN + ["sim/tb_decoder_incog.vhd"],
    # every RAM setting against its board's documented banking, with a memory that keeps bytes
    "tb_decoder_boards": DECODER_CHAIN + ["sim/tb_decoder_boards.vhd"],
    # the clock chip's content at core load, and Sunday
    "tb_ultime": ["rtl/common/a8core/ultime.vhdl", "sim/tb_ultime.vhd"],
    # the decoder with the Incognito off: clock for clock what it was (library "base")
    "tb_decoder_same": DECODER_CHAIN + ["sim/tb_decoder_same.vhd"],
}

# FR1's sim-only patches: file -> [(why, old lines, new lines)]. Old lines
# are compared with the file's lines stripped of white space; they must
# match at exactly one place. Each new line keeps the indentation of the
# old line it replaces, and there are as many new lines as old ones.
PATCHES = {
    "rtl/common/a8core/cart_logic.vhd": [
        ("cart_logic.vhd:587: a case on std_logic_vector with no 'when others' (missing choices)",
         ['when "11" =>',
          '-- bank 2',
          'oss_bank <= "010";',
          'end case;'],
         ['when "11" =>',
          '-- bank 2',
          'oss_bank <= "010";',
          'when others => null; end case;']),
    ],
    "rtl/common/a8core/address_decoder.vhdl": [
        ("address_decoder.vhdl:632: a port actual that isn't globally static (93): its signal",
         ["ARCHITECTURE vhdl OF address_decoder IS"],
         ["ARCHITECTURE vhdl OF address_decoder IS signal fsim_freezer_rw : std_logic;"]),
        ("address_decoder.vhdl:632: a port actual that isn't globally static (93): the signal's driver",
         ["freezer: entity work.FreezerLogic"],
         ["fsim_freezer_rw <= not write_enable_freezer_next; freezer: entity work.FreezerLogic"]),
        ("address_decoder.vhdl:632: a port actual that isn't globally static (93): the actual",
         ["rw => not write_enable_freezer_next,"],
         ["rw => fsim_freezer_rw,"]),
        ("address_decoder.vhdl:1688: a type conversion sliced",
         ["SDRAM_ADDR(19 downto 16) <= std_logic_vector(unsigned('0' & bank1next & bank0next)+1)(4 downto 1);"],
         ["SDRAM_ADDR(19 downto 16) <= std_logic_vector(resize(shift_right(unsigned('0' & bank1next & bank0next)+1, 1), 4));"]),
        ("address_decoder.vhdl:1690: a type conversion sliced",
         ["RAM_ADDR(18 downto 16) <= std_logic_vector(unsigned('0' & bank1next & bank0next)+1)(3 downto 1);"],
         ["RAM_ADDR(18 downto 16) <= std_logic_vector(resize(shift_right(unsigned('0' & bank1next & bank0next)+1, 1), 3));"]),
    ],
}


class PatchError(Exception):
    pass


def apply_patches(text, hunks, name):
    """Return text with each hunk applied; PatchError if one doesn't match exactly once."""
    lines = text.replace("\r\n", "\n").split("\n")
    for why, old, new in hunks:
        if len(old) != len(new):
            raise PatchError(f"{name}: {why}: {len(old)} old lines but {len(new)} new ones")
        hits = [i for i in range(len(lines) - len(old) + 1)
                if all(lines[i + j].strip() == old[j] for j in range(len(old)))]
        if len(hits) != 1:
            raise PatchError(f"{name}: {why}: its source lines appear {len(hits)} times, not once:\n"
                             + "\n".join("    " + line for line in old))
        at = hits[0]
        for j, content in enumerate(new):
            line = lines[at + j]
            lines[at + j] = line[:len(line) - len(line.lstrip())] + content
    return "\n".join(lines)


def source_for(rel):
    """The path GHDL analyzes for rel: rel itself, or its patched sim-only copy."""
    if rel not in PATCHES:
        return rel
    text = (ROOT / rel).read_text(encoding="latin-1")
    patched = apply_patches(text, PATCHES[rel], rel)
    out = ROOT / PATCHDIR / Path(rel).name
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(patched, encoding="latin-1", newline="\n")
    return PATCHDIR + "/" + Path(rel).name


def base_library():
    """Analyze BASE_REV's decoder chain into library "base"; (rc, GHDL's output)."""
    sources = []
    for rel in BASE_CHAIN:
        p = subprocess.run(["git", "show", f"{BASE_REV}:{rel}"], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if p.returncode != 0:
            return p.returncode, f"git show {BASE_REV}:{rel}: " + p.stdout.decode("utf-8", "replace")
        text = p.stdout.decode("latin-1")
        if rel in PATCHES:
            text = apply_patches(text, PATCHES[rel], rel)
        out = ROOT / PATCHDIR / ("base_" + Path(rel).name)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="latin-1", newline="\n")
        sources.append(PATCHDIR + "/base_" + Path(rel).name)
    return ghdl(["-a"] + FLAGS + ["--work=base"] + sources)


def ghdl(args):
    try:
        p = subprocess.run([GHDL] + args, cwd=ROOT, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, timeout=TIMEOUT_S)
    except FileNotFoundError:
        return 127, f"GHDL not found at {GHDL} (the path came from {GHDL_FROM})"
    except subprocess.TimeoutExpired as e:
        out = (e.output or b"").decode("utf-8", "replace")
        return 124, out + f"\n(GHDL stopped after {TIMEOUT_S} s)"
    return p.returncode, p.stdout.decode("utf-8", "replace")


def fail(tb, out):
    print(f"{tb}: FAIL")
    for line in out.splitlines()[-TAIL_LINES:]:
        print("    " + line)
    return False


def run_tb(tb):
    files = TESTBENCHES[tb]
    if not (ROOT / files[-1]).exists():
        print(f"{tb}: SKIP")
        return True
    try:
        sources = [source_for(f) for f in files]
    except PatchError as e:
        return fail(tb, f"PATCH FAILED: {e}")
    (ROOT / WORKDIR).mkdir(parents=True, exist_ok=True)
    if tb in WITH_BASE:
        rc, out = base_library()
        if rc != 0:
            return fail(tb, out + f"\n(library base: exited {rc})")
    rc, out = ghdl(["-a"] + FLAGS + sources)
    if rc != 0:
        return fail(tb, out + f"\n(ghdl -a exited {rc})")
    rc, out = ghdl(["--elab-run"] + FLAGS + [tb, "--assert-level=error"])
    if rc == 0 and f"{tb}: PASS" in out:
        print(f"{tb}: PASS")
        return True
    return fail(tb, out + f"\n(ghdl --elab-run exited {rc})")


def main(argv):
    names = argv or list(TESTBENCHES)
    unknown = [n for n in names if n not in TESTBENCHES]
    if unknown:
        print("unknown testbench: " + ", ".join(unknown) + "; known: " + ", ".join(TESTBENCHES))
        return 1
    if GHDL is None:
        print(NO_GHDL)
        return 2
    results = [run_tb(n) for n in names]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
