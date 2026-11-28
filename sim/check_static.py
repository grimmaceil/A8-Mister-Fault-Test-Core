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

wiring  (Task 5; spec 5.1, 8; the plan's review focus 4) In atari800core.vhd
      an instance runs from "<label> : entity work.<name>" through its
      "port map (" to the closing ");" (parentheses matched). Every use of
      a signal is an association's actual (formal and actual compared with
      case and spacing free) or a statement; declarations don't count.
      - fault1 is a work.fault_inject with no generic map, and its port map
        is exactly FAULT1_MAP, the brief's instance: RESET_N is the core's
        RESET_N and CART_OFFSET is mmu1's own SDRAM_ADDR(22 downto 0), not a
        registered copy.
      - Each signal in USES is used exactly where USES says and nowhere
        else. So "PBI_SNOOP_DATA <= MEMORY_DATA;" is present and the HPS
        reads the raw bus; the only association with MEMORY_DATA(7 downto
        0) is fault1's DATA_IN; MEMORY_DATA_F feeds cpu6502 DI and antic1's
        and gtia1's MEMORY_DATA_IN and nothing else; the five write taps
        reach only pokeym (WR_EN, DATA_IN) and pia1 (EN, WR_EN, ADDR). A
        new reader of MEMORY_DATA (an upstream change) fails the check
        until someone decides which side of the block it belongs on.
      - PBI_SNOOP_DATA has no other driver.
      - FAULT_CONFIG : in std_logic_vector(15 downto 0) := (others => '0')
        is a port of atari800core, atari800core_simple_sdram and
        atari800top, and each wrapper passes it straight down
        (FAULT_CONFIG => FAULT_CONFIG). The default would otherwise hide a
        missing link: the faults would silently stay off.
"""

import bisect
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


CORE = "rtl/common/a8core/atari800core.vhd"
WRAPPERS = [  # (file, the entity its instance must pass FAULT_CONFIG down to)
    ("rtl/common/a8core/atari800core_simple_sdram.vhd", "atari800core"),
    ("rtl/atari800top.vhd", "atari800core_simple_sdram"),
]

INSTANCE = re.compile(r"^[ \t]*(\w+)[ \t]*:[ \t]*entity[ \t]+work\.(\w+)", re.I | re.M)
PORT_MAP = re.compile(r"\bport\s+map\s*\(", re.I)
GENERIC_MAP = re.compile(r"\bgeneric\s+map\b", re.I)
DECL = re.compile(r"^\s*(signal\b|[\w\s,]+:\s*(in|out|inout|buffer)\b)", re.I)
FAULT_CONFIG_PORT = re.compile(r"^\s*FAULT_CONFIG\s*:\s*in\s+std_logic_vector\s*\(\s*15\s+downto\s+0\s*\)"
                               r"\s*:=\s*\(\s*others\s*=>\s*'0'\s*\)\s*;?\s*$", re.I)
SNOOP = "PBI_SNOOP_DATA <= MEMORY_DATA;"

# The brief's fault1 instance, formal => actual.
FAULT1_MAP = {
    "CLK": "CLK", "RESET_N": "RESET_N", "CONFIG": "FAULT_CONFIG", "ATARI800MODE": "ATARI800MODE",
    "ADDR": "PBI_ADDR_INT", "READ_SOURCE": "READ_SOURCE", "CART_OFFSET": "SDRAM_ADDR_INT(22 downto 0)",
    "DATA_IN": "MEMORY_DATA(7 downto 0)", "DATA_OUT": "MEMORY_DATA_F",
    "CPU_READY": "MEMORY_READY_CPU", "ANTIC_READY": "MEMORY_READY_ANTIC", "ENABLE_179": "ANTIC_ENABLE_179",
    "CPU_WRITE_N": "R_W_N", "WRITE_DATA": "WRITE_DATA(7 downto 0)",
    "POKEY_WR_IN": "POKEY_WRITE_ENABLE", "POKEY_WR_OUT": "POKEY_WRITE_ENABLE_F",
    "POKEY_DATA_OUT": "POKEY_DATA_IN_F",
    "PIA_RD_IN": "PIA_READ_ENABLE", "PIA_WR_IN": "PIA_WRITE_ENABLE",
    "PIA_RD_OUT": "PIA_READ_ENABLE_F", "PIA_WR_OUT": "PIA_WRITE_ENABLE_F", "PIA_ADDR_OUT": "PIA_ADDR_F",
}

# signal -> its only uses: (instance, formal, actual) for an association,
# (None, None, statement) for a statement.
USES = {
    # the raw bus: the decoder drives it, the HPS reads it (spec 8), the block takes byte 0
    "MEMORY_DATA": [("mmu1", "MEMORY_DATA", "MEMORY_DATA"),
                    ("fault1", "DATA_IN", "MEMORY_DATA(7 downto 0)"),
                    (None, None, SNOOP)],
    "PBI_SNOOP_DATA": [(None, None, SNOOP)],
    # the faulted byte: the CPU, ANTIC and GTIA only
    "MEMORY_DATA_F": [("fault1", "DATA_OUT", "MEMORY_DATA_F"),
                      ("cpu6502", "DI", "MEMORY_DATA_F"),
                      ("antic1", "MEMORY_DATA_IN", "MEMORY_DATA_F"),
                      ("gtia1", "MEMORY_DATA_IN", "MEMORY_DATA_F")],
    # the write taps: into pokeym and pia1 only
    "POKEY_WRITE_ENABLE_F": [("fault1", "POKEY_WR_OUT", "POKEY_WRITE_ENABLE_F"),
                             ("pokeym", "WR_EN", "POKEY_WRITE_ENABLE_F")],
    "POKEY_DATA_IN_F": [("fault1", "POKEY_DATA_OUT", "POKEY_DATA_IN_F"),
                        ("pokeym", "DATA_IN", "POKEY_DATA_IN_F")],
    "PIA_READ_ENABLE_F": [("fault1", "PIA_RD_OUT", "PIA_READ_ENABLE_F"),
                          ("pia1", "EN", "PIA_READ_ENABLE_F")],
    "PIA_WRITE_ENABLE_F": [("fault1", "PIA_WR_OUT", "PIA_WRITE_ENABLE_F"),
                           ("pia1", "WR_EN", "PIA_WRITE_ENABLE_F")],
    "PIA_ADDR_F": [("fault1", "PIA_ADDR_OUT", "PIA_ADDR_F"),
                   ("pia1", "ADDR", "PIA_ADDR_F")],
    # the decoder's combinational outputs, in the clock they describe
    "SDRAM_ADDR_INT": [("mmu1", "SDRAM_ADDR", "SDRAM_ADDR_INT"),
                       ("fault1", "CART_OFFSET", "SDRAM_ADDR_INT(22 downto 0)"),
                       (None, None, "SDRAM_ADDR <= SDRAM_ADDR_INT;")],
    "READ_SOURCE": [("mmu1", "READ_SOURCE", "READ_SOURCE"),
                    ("fault1", "READ_SOURCE", "READ_SOURCE")],
}


def norm(s):
    """VHDL text compared with case and spacing free."""
    s = re.sub(r"\s+", " ", s.strip())
    s = re.sub(r"\s*(=>|<=|[()=;,])\s*", r"\1", s)
    return s.replace("<=", " <= ").replace("=>", " => ").lower()


class VhdlFile:
    """A VHDL file's code (comments removed) and its entity instances."""

    def __init__(self, rel):
        self.name = Path(rel).name
        self.lines = read_lines(rel)
        self.text = "\n".join(code(l) for l in self.lines)
        self.starts = [0]
        for l in self.lines[:-1]:
            self.starts.append(self.starts[-1] + len(code(l)) + 1)
        self.instances = {}  # label -> dict(entity, line, generic, assocs: formal -> (actual, start, end))
        self.spans = []      # (start, end, label, formal, actual start)
        self.problems = []
        self._parse()

    def lineno(self, pos):
        return bisect.bisect_right(self.starts, pos)

    def _parse(self):
        heads = list(INSTANCE.finditer(self.text))
        for k, m in enumerate(heads):
            label, entity = m.group(1), m.group(2)
            limit = heads[k + 1].start() if k + 1 < len(heads) else len(self.text)
            pm = PORT_MAP.search(self.text, m.end(), limit)
            if pm is None:
                self.problems.append(f"{self.name}:{self.lineno(m.start())}: {label}: no 'port map ('")
                continue
            depth, i, close = 1, pm.end(), None
            while i < len(self.text):
                c = self.text[i]
                if c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
                    if depth == 0:
                        close = i
                        break
                i += 1
            if close is None or not self.text[close + 1:].lstrip().startswith(";"):
                self.problems.append(f"{self.name}:{self.lineno(m.start())}: {label}: "
                                     f"its port map has no closing ');'")
                continue
            inst = {"entity": entity.lower(), "line": self.lineno(m.start()),
                    "generic": bool(GENERIC_MAP.search(self.text, m.end(), pm.start())),
                    "assocs": {}}
            self.instances[label.lower()] = inst
            start, depth = pm.end(), 0
            for j in range(pm.end(), close + 1):
                c = self.text[j]
                if c == "(":
                    depth += 1
                elif c == ")" and j < close:
                    depth -= 1
                elif (c == "," and depth == 0) or j == close:
                    self._assoc(label, inst, start, j)
                    start = j + 1

    def _assoc(self, label, inst, start, end):
        piece = self.text[start:end]
        if not piece.strip():
            return
        arrow = piece.find("=>")
        if arrow < 0:
            formal, a_start = None, start
        else:
            formal, a_start = norm(piece[:arrow]), start + arrow + 2
        actual = norm(self.text[a_start:end])
        if formal is not None:
            inst["assocs"][formal] = (actual, a_start, end)
        self.spans.append((start, end, label.lower(), formal, a_start))

    def uses(self, word):
        """Each use of the signal word: (instance, formal, actual) or (None, None, statement), with its line."""
        found = []
        for m in re.finditer(r"\b" + re.escape(word) + r"\b", self.text, re.I):
            pos = m.start()
            span = next((s for s in self.spans if s[0] <= pos < s[1]), None)
            n = self.lineno(pos)
            if span is not None:
                start, end, label, formal, a_start = span
                if pos < a_start:
                    continue  # a formal: the other entity's port, not this signal
                found.append(((label, formal, norm(self.text[a_start:end])), n))
            elif DECL.match(code(self.lines[n - 1])):
                continue
            else:
                found.append(((None, None, norm(code(self.lines[n - 1]))), n))
        return found


def fault_config_port(f, problems):
    if not any(FAULT_CONFIG_PORT.match(code(l)) for l in f.lines):
        problems.append(f"{f.name}: no port \"FAULT_CONFIG : in std_logic_vector(15 downto 0) "
                        f":= (others => '0')\"")


def check_wiring():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    problems = []
    core = VhdlFile(CORE)
    problems += core.problems
    fault_config_port(core, problems)

    fault1 = core.instances.get("fault1")
    if fault1 is None:
        problems.append(f"{core.name}: no instance 'fault1 : entity work.fault_inject'")
    else:
        if fault1["entity"] != "fault_inject":
            problems.append(f"{core.name}:{fault1['line']}: fault1 is a {fault1['entity']}, not a fault_inject")
        if fault1["generic"]:
            problems.append(f"{core.name}:{fault1['line']}: fault1 has a generic map; "
                            f"the core uses the generics' defaults")
        want = {norm(k): norm(v) for k, v in FAULT1_MAP.items()}
        got = {k: v[0] for k, v in fault1["assocs"].items()}
        for formal in sorted(want):
            if formal not in got:
                problems.append(f"{core.name}: fault1: no {formal.upper()} => {FAULT1_MAP[formal.upper()]}")
            elif got[formal] != want[formal]:
                problems.append(f"{core.name}: fault1: {formal.upper()} => {got[formal]}, "
                                f"expected {FAULT1_MAP[formal.upper()]}")
        for formal in sorted(set(got) - set(want)):
            problems.append(f"{core.name}: fault1: an association not in the brief: {formal} => {got[formal]}")

    total = 0
    for word, expected in USES.items():
        want = {(i, norm(f) if f else None, norm(a)) for i, f, a in expected}
        found = core.uses(word)
        total += len(found)
        seen = {u for u, _ in found}
        for u in sorted(want - seen, key=str):
            where = f"{u[0]} {u[1].upper()} => {u[2]}" if u[0] else f"the statement '{u[2]}'"
            problems.append(f"{core.name}: {word}: missing: {where}")
        for u, n in found:
            if u not in want:
                where = f"{u[0]} {(u[1] or '?').upper()} => {u[2]}" if u[0] else u[2]
                problems.append(f"{core.name}:{n}: {word}: a use not in USES: {where}")
        dups = {u for u, _ in found if sum(1 for v, _ in found if v == u) > 1}
        for u in sorted(dups, key=str):
            problems.append(f"{core.name}: {word}: used twice: {u}")

    for rel, child in WRAPPERS:
        f = VhdlFile(rel)
        problems += f.problems
        fault_config_port(f, problems)
        insts = [i for i in f.instances.values() if i["entity"] == child]
        if len(insts) != 1:
            problems.append(f"{f.name}: {len(insts)} instances of {child}, not 1")
            continue
        actual = insts[0]["assocs"].get("fault_config", (None,))[0]
        if actual != "fault_config":
            problems.append(f"{f.name}:{insts[0]['line']}: the {child} instance: "
                            f"FAULT_CONFIG => {actual or '(none)'}, expected FAULT_CONFIG => FAULT_CONFIG")

    return not problems, f"{len(USES)} signals, {total} uses, fault1 {len(FAULT1_MAP)} ports", problems


CHECKS = {
    "tags": check_tags,
    "wiring": check_wiring,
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
