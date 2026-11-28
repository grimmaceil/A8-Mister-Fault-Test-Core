#!/usr/bin/env python3
"""Static checks of the Atari800_Faults sources.

    python sim/check_static.py [check ...]

With no argument it runs every check in CHECKS. Each one prints

    <check>: OK (...)    the check holds
    <check>: FAIL        followed by what is wrong, with line numbers

The exit code is 1 if any check fails, else 0.

Checks:

tags  (Task 3; spec 5.2; the plan's review focus 3) In address_decoder.vhdl,
      the Atari section of the data mux runs from the first line containing
      "if (atari_dma_access = '1' )" to the first after it containing
      "if system=10 then". There, every line whose code (the text before
      "--") assigns MEMORY_DATA_INT's byte 0 must have, as its next
      non-blank line, a line whose code starts "READ_SOURCE <=". A byte-0
      assignment is "MEMORY_DATA_INT(7 downto 0) <=", and also, so a future
      upstream branch can't slip past in another form, any
      "MEMORY_DATA_INT(n downto 0) <=" or a whole "MEMORY_DATA_INT <=";
      case and spacing are free. A branch with no tag would keep an earlier
      tag (has_ram's "001"), and a RAM fault would then hit a chip's read.
      Also: the port "READ_SOURCE : out std_logic_vector(2 downto 0)"
      exists; the default 'READ_SOURCE <= "000";' is in the data-mux
      process ahead of the section (after its 'MEMORY_DATA_INT <= (others
      => '1');'); and no READ_SOURCE assignment in the section stands
      anywhere but alone at the start of the line directly under a byte-0
      assignment.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DECODER = "rtl/common/a8core/address_decoder.vhdl"

SECTION_START = "if (atari_dma_access = '1' )"
SECTION_END = "if system=10 then"
BYTE0_ASSIGN = re.compile(r"\bMEMORY_DATA_INT\s*(\(\s*\d+\s+downto\s+0\s*\))?\s*<=", re.I)
TAG = re.compile(r"^\s*READ_SOURCE\s*<=", re.I)
TAG_ANY = re.compile(r"\bREAD_SOURCE\s*<=", re.I)
PORT = re.compile(r"^\s*READ_SOURCE\s*:\s*out\s+std_logic_vector\s*\(\s*2\s+downto\s+0\s*\)", re.I)
DEFAULT_TAG = re.compile(r'^\s*READ_SOURCE\s*<=\s*"000"\s*;', re.I)
MUX_DEFAULT = re.compile(r"^\s*MEMORY_DATA_INT\s*<=\s*\(\s*others\s*=>\s*'1'\s*\)\s*;", re.I)


def code(line):
    """A VHDL line's code: the text before its comment."""
    return line.split("--", 1)[0]


def read_lines(rel):
    return (ROOT / rel).read_text(encoding="latin-1").splitlines()


def next_nonblank(lines, i):
    """The index of the first non-blank line after i, or None."""
    for j in range(i + 1, len(lines)):
        if lines[j].strip():
            return j
    return None


def check_tags():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    name = Path(DECODER).name
    lines = read_lines(DECODER)
    problems = []

    start = next((i for i, l in enumerate(lines) if SECTION_START in l), None)
    end = None
    if start is not None:
        end = next((i for i in range(start + 1, len(lines)) if SECTION_END in lines[i]), None)
    if start is None or end is None:
        missing = SECTION_START if start is None else SECTION_END
        return False, None, [f"{name}: no line containing {missing!r}: the Atari section can't be found"]

    if not any(PORT.match(code(l)) for l in lines):
        problems.append(f"{name}: no port 'READ_SOURCE : out std_logic_vector(2 downto 0)'")

    mux = next((i for i, l in enumerate(lines[:start]) if MUX_DEFAULT.match(code(l))), None)
    if mux is None:
        problems.append(f"{name}: no \"MEMORY_DATA_INT <= (others => '1');\" ahead of line {start + 1}")
    elif not any(DEFAULT_TAG.match(code(lines[i])) for i in range(mux + 1, start)):
        problems.append(f"{name}: no 'READ_SOURCE <= \"000\";' between line {mux + 1} "
                        f"(MEMORY_DATA_INT's default) and line {start + 1} (the Atari section)")

    tagged, untagged, paired = 0, [], set()
    for i in range(start, end):
        if not BYTE0_ASSIGN.search(code(lines[i])):
            continue
        j = next_nonblank(lines, i)
        if j is not None and j < end and TAG.match(code(lines[j])):
            tagged += 1
            paired.add(j)
        else:
            untagged.append(i)
    for i in untagged:
        problems.append(f"{name}:{i + 1}: untagged: {lines[i].strip()}")
    for i in range(start, end):
        if TAG_ANY.search(code(lines[i])) and i not in paired:
            problems.append(f"{name}:{i + 1}: a READ_SOURCE assignment not directly under "
                            f"a MEMORY_DATA_INT byte-0 assignment: {lines[i].strip()}")
    if tagged + len(untagged) == 0:
        problems.append(f"{name}: no MEMORY_DATA_INT byte-0 assignment between lines "
                        f"{start + 1} and {end + 1}")
    if untagged:
        problems.append(f"{len(untagged)} of {tagged + len(untagged)} untagged")
    return not problems, f"{tagged} tagged", problems


CHECKS = {
    "tags": check_tags,
}


def main(argv):
    names = argv or list(CHECKS)
    unknown = [n for n in names if n not in CHECKS]
    if unknown:
        print("unknown check: " + ", ".join(unknown) + "; known: " + ", ".join(CHECKS))
        return 1
    all_ok = True
    for n in names:
        ok, summary, problems = CHECKS[n]()
        if ok:
            print(f"{n}: OK ({summary})")
        else:
            all_ok = False
            print(f"{n}: FAIL")
            for p in problems:
                print("    " + p)
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
