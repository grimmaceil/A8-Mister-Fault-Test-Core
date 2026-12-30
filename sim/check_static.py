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

wiring  (Task 5, Part B Task 6; spec 5.1, 8; the plan's review focus 4) In atari800core.vhd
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
      - Part B's Task 6, the taps of Task 5. fault1's port map names every
        port of the entity fault_inject, read from fault_inject.vhd (47:
        45 since the scout's part 1, the four input taps; v0.6's READ_XRAM
        and PB_STUCK):
        a port the instance leaves out fails here, not at elaboration.
        The entity's whole port list is read and split on ';' (Part B's
        Task 7), so two ports on one line are two ports, and a piece that
        can't be read as a port fails.
        Each new _F or _RAW signal is in two places, the block and one
        chip port or assignment: ANTIC_WRITE_ENABLE_F (antic1 WR_EN),
        GTIA_WRITE_ENABLE_F (gtia1 WR_EN), ANTIC_RDY_F (cpu6502 RDY),
        COLOUR_RAW (gtia1 COLOUR_out), SIO_TXD_RAW (pokeym SIO_OUT1),
        GTIA_SOUND_RAW ("GTIA_SOUND_RAW <= not(CONSOL_OUT(3));").
        The scout's part 1: the inputs reach their chips only through the
        block. KEYBOARD_RESPONSE and PORTA_IN (the core's in ports),
        CONSOL_IN and GTIA_TRIG_MERGED (made in the core) go into fault1
        alone; KEYBOARD_RESPONSE_F, PORTA_IN_F, CONSOL_IN_F and GTIA_TRIG_F
        go from fault1 to pokeym, pia1 and gtia1 alone; pokeym's scan is
        KEYBOARD_SCAN_INT, read by fault1 and driven out as KEYBOARD_SCAN.
        PORTB_OUT_F is in three (ruling PB12): the block, "PORTB_OPTIONS
        <= PORTB_OUT_F;" and that process's sensitivity list. COLOUR,
        GTIA_SOUND and SIO_TXD have one driver each, the block.
        v0.6: READ_XRAM (the decoder's tag of an extra bank's byte) goes
        from mmu1 to fault1 alone, and PB_STUCK (F_MMU, the port B bits
        held) from fault1 to mmu1's FAULT_PB alone, for the decoder's own
        bank registers (the Axlon card's, the Incognito's).
      - Seven lines stay raw (STAY_RAW; ruling PB12): antic_mirror's and
        gtia_mirror's WR_EN (the freezer's copies), mmu1's GTIA_WR_ENABLE
        and ANTIC_WR_ENABLE, "rdy_out <= antic_rdy;", "PORTB_OUT <=
        PORTB_OUT_INT;" and "PBI_SNOOP_DATA <= MEMORY_DATA;". PORTB_OUT is
        never tapped: atari800core_simple_sdram loops it back into the
        PIA's PORTB_IN on an XL/XE, so the CPU's readback of PORTB would
        change.
      - In Atari800.sv, ".CONFIG(fault_cfg)" and ".FAULT_CONFIG(fault_cfg)"
        are each there exactly once, and ".FAULT_CONFIG(" nowhere else.
      - FAULT_CONFIG : in std_logic_vector(319 downto 0) := (others => '0')
        is a port of atari800core, atari800core_simple_sdram and
        atari800top, and each wrapper passes it straight down
        (FAULT_CONFIG => FAULT_CONFIG). The default would otherwise hide a
        missing link: the faults would silently stay off.
      - The fault vector is 320 bits (224 until the scout's part 1) at
        every step of the way (Part B's Task 1): fault_inject_pkg's
        fault_vec, fault_inject's FAULTS port, fault_config's CONFIG port
        and Atari800.sv's fault_cfg wire, on both sides of its `ifdef. The
        ports Atari800.sv touches are plain std_logic_vector(319 downto 0),
        not the package's subtype (ruling PB11).

confstr  (Task 6; spec 6, 9) Atari800.sv's CONF_STR, read twice through its
      `ifdef ATARI800_FAULTS blocks: with the macro (the Atari800_Faults
      revision) and without it (Atari800). Comments don't count. Its string
      literals, in order:
      - Both builds: the first is "ATARI800;;" (the name Main_MiSTer
        recognises the core by stays ATARI800).
      - With the macro, there is one "v," entry, "v,90;", from inside the
        `ifdef (the Faults core's own ATARI800_v90.CFG). Without it, there
        is no "v," entry at all.
      - With the macro, the last is "V,v<upstream's release, yymmdd> faults
        v0.<n>" (FORKVER; at most 21 characters after "V,", so that the About
        page shows it whole behind the name), from inside the `ifdef; without
        it, "V,v" followed by `BUILD_DATE, from its `else. Each build has one "V," entry.
      - With the macro, CONF_STR ends: the "J," entry, "v,90;", INFO_ENTRY,
        the "V," one. Main_MiSTer draws no menu row for v and I but counts
        them when it maps a picked row to its entry, so they come after
        every row (the menumap check; rulings PB31, PB32). parse_config
        reads a v entry wherever it is (user_io.cpp:693-700, in its loop
        over every entry, 489-796), and the popup's text comes from the
        first I entry wherever it is (show_core_info, 2609-2628).
      - With the macro, the Faults page P6_PAGE (spec 6's lines as fixed
        copy) follows "P5O[6],Mouse Y,Normal,Inverted;" directly, each line
        from inside the `ifdef; no other entry is on page 6. Without it, no
        entry is on page 6. A page 6 entry may carry mask prefixes (h, H, d
        or D and a digit 0-9 or A-V, Main_MiSTer's range).
      - Both builds: the whole string is at most CONF_STR_MAX characters
        and each entry at most CONF_ENTRY_MAX, Main_MiSTer's two buffers
        (v0.8, whose Chip lines are 569 and 570 characters).
      - Every page 6 line fits the OSD, as menu.cpp draws it (ruling FR11):
        - a "-," text line, masked or not, with the space menu.cpp puts
          before it, is at most OSD_TEXT_COLS characters: a text line
          doesn't scroll, so wider text is cut;
        - an option (O) line, masked or not: for each value,
          1 + len(label) + len(value) <= OPTION_COLS (CHIP2_COLS, one
          more, for "Chip2": see below). menu.cpp writes
          " " + label + ":", pads to 28 columns and puts the value last; when
          " " + label + value is over 27 it cuts the label (a long value
          turns " Chip fault" into " Chip faul" or " C"), and over 26 the
          space after the colon goes. "Chip2" with the 21-character
          "Exp Bank Select Stuck" is 27: it shows whole, without that
          space ("Chip 2" would be cut).
      - The menu mask's order (ruling FR13). hps_io's status_menumask is 16
        bits ([15:0] in sys/hps_io.sv). Atari800.sv's
        ".status_menumask({ ... })" lists fmask first, then upstream's 13
        bits (C down to 0), so fmask is bits 15:13. fmask is "wire [2:0]"
        in both branches, the fault_config instance maps
        ".MENU_MASK(fmask)", and fault_config.vhd's port is
        "MENU_MASK : out std_logic_vector(2 downto 0)" (2 F, 1 E, 0 D, which
        tb_fault_config pins). So F is bit 15, E 14 and D 13, as the page's
        hF, hE and hD expect. A swapped or moved mask would pass Quartus and
        every other check, and show the wrong lines.
      - The values after the label in the P6O[127:123] line (CHIP_HEAD)
        are CHIP_ORDER: None, spec 6's 21 faults, the two "from 30s"
        entries (answer 6), ANTIC and GTIA not there (the scout's part 1),
        then the MMU's six (v0.6), which fill the five bits: 32 values.
        P6_PAGE holds the "Chip2" line, P6O[106:102], to the same list
        (Task C2). Its "RAM bank" line has the two extra-bank values.
      - Each "constant CHIP_<NAME> : natural := <n>;" in fault_inject.vhd
        names, through CHIP_LABELS, the label at index n, and every name in
        CHIP_LABELS has its constant. So the menu and the block agree on
        every code.

      - Part B's Task 7, the faults file's entry and the popups.
        - Page 6 holds LOAD_ENTRY, "P6FC1,FLT,Load faults;", after the two
          note lines and their "P6-;", and a "P6-;" after it (P6_PAGE). An
          FC entry takes no status bit: Main_MiSTer remembers the file's
          name itself and sends the file again at each core load.
        - Every file entry (F, FS, FC) of CONF_STR names its index: one
          with none takes its place in the menu as its index. With the
          macro, the only one with index 1 is LOAD_ENTRY, from inside the
          `ifdef; without it, none.
        - Its line fits the OSD: " " + the label + " *.FLT" (as menu.cpp
          writes it) is at most OSD_TEXT_COLS columns.
        - Exactly one string of the whole file starts "I,": INFO_ENTRY, in
          CONF_STR, inside the `ifdef. It has four texts, each 1 to 28
          characters with no ',' or ';' inside, in the order of
          fault_file.vhd's INFO codes: INFO_LOADED = 1, INFO_REFUSED = 2,
          INFO_NOFAULTS = 3, INFO_ACTIVE = 4 (read from the file).
        - Main_MiSTer's own rule (Part B's Task 8a): it splits CONF_STR on
          ';' and takes a popup's text from the first entry whose first
          character is 'I', whatever follows the 'I'. So CONF_STR's
          strings, joined and split on ';', hold exactly one such entry
          with the macro, INFO_ENTRY, and none without it. An "Ixyz" entry
          ahead of ours would give its texts to our popups.

menumap  (the menu fix; rulings PB31, PB32) Main_MiSTer draws the core's menu
      in one loop and maps the highlighted row back to a CONF_STR entry in
      another, and the two don't count the same entries. This check models
      both (menu.cpp, master: the display loop at 2219-2496 in
      MENU_GENERIC_MAIN2, the selection loop at 2644-2697 in
      MENU_GENERIC_MAIN3) and holds CONF_STR to: drawn row k is the entry
      the selection loop stops at for menusub k, for every k.
      - The entries: CONF_STR's strings joined (`BUILD_DATE as six digits),
        split on ';', read from index 2 to the first empty one
        (user_io_get_confstr, user_io.cpp:2995-3017).
      - Both loops: "DIP" and "DEFMRA," entries apart, the mask prefixes
        (h, H, d, D and one character, while the entry is longer than 2)
        come off first; h and H may hide the entry. Then "Pn" not followed
        by ',' puts the entry on page n (and off the main page) and comes
        off; "Pn," is the main page's row for page n.
      - The display loop draws a row that can be picked for P, F, S, C (two
        with a manual), T, R, t, r, O, o and, with DIP switches, "DIP"; a
        row that can't be picked for '-'; and nothing for anything else (v,
        I, J, V, f, DEFMRA).
      - The selection loop counts every entry on the page, not hidden, whose
        first character is 'A' or above, but 'f' (C twice with a manual).
        So it counts v, I, J, V and DEFMRA, which draw nothing, and skips
        '-'.
      - So an entry that is counted and not drawn moves every pick below it
        by one: the rule is "no non-drawn line before a drawn row". Such
        entries (v, I, J, V) go at the end of CONF_STR.
      Each page 0-9 is walked with every mask bit clear, with every bit
      set, and with nothing hidden at all, each with and without DIP
      switches and a manual. "Nothing hidden" stands for every mix of mask
      bits at once: a mix only hides entries, so a counted, undrawn entry
      ahead of a drawn row in some mix is ahead of it with nothing hidden
      too, whatever h or H prefixes the two carry (MENUMAP_MIXED has a
      string that only this walk catches). Both builds are checked:
      with the macro and without it (upstream's own string). The model is
      first run on MENUMAP_SELFTEST's strings, whose answers are known.
      The summary is "<rows> rows that can be picked, <pages> pages", with
      the macro and every mask bit clear.
      Not modelled: flat mode (menu.cpp's "flat" flag, which draws every
      page's entries in one list), a running MGL, a pending MRA
      (mra_pending_target), and scrolling. The Atari800 core uses none of
      the first three; scrolling changes which rows show, not which entry
      a row picks.

bits  (Task 6; spec 4.4) Outside every `ifdef ATARI800_FAULTS block of
      Atari800.sv (its `else counts as outside), comments aside, nothing
      touches the Faults page's status bits, 1, 107-109 and 116-127:
      - no O[..], R[..] or T[..], or their lowercase forms, in a string
        literal (the CONF_STR options; ranges expanded; the old letter
        notation reaches only bits 0-63);
      - no status[..] (ranges expanded; an index that isn't a number fails,
        as it can't be checked);
      - no use of the whole status but its declaration and hps_io's
        .status(status).
      The bits of upstream's RAM XL and RAM 800 (13-15, 35-37) and of its
      PokeyMax PSG options (99-106) are upstream's without the macro and
      other options' with it (v0.10): the same three rules hold for them in
      every line both builds compile, and inside the `ifdef only OWN_LINES,
      held word for word, name them. And each of the five
      pokeymax_psg_* wires is tied, inside the `ifdef, to what its `else
      line gives with status 0 (PokeyMax's defaults).
      An upstream change that takes one of these bits fails the check.

flt  (Part B's Task 2; ruling PB7) The faults file's format has three
      holders: fault_inject.vhd's package (the core), sim/flt.py (the
      reference writer, which the diag repo's mkfaults.py copies) and the
      testbenches. This check holds flt.py to the other two:
      - Each "constant F_<NAME> : natural := <n>;" in fault_inject.vhd is
        a flt.py FIELDS entry <NAME> with idx n, and each FIELDS entry has
        its constant: none missing on either side, none twice.
      - FIELDS is in idx order and, with flt.py's RESERVED bytes, tiles
        the body's 40 bytes with no gap or overlap; each field ends where
        the package's next F_ constant or a reserved byte starts: that is
        its length.
      - FLT_VERSION, FLT_V1_BYTES, FLT_BODY_LEN and FLT_FILE_LEN equal
        flt.py's VERSION, V1_BYTES, BODY_LEN and FILE_LEN, and FLT_MAGIC
        (first byte in bits 7:0) is flt.py's MAGIC.
      - The 40 body bytes' "may set" masks, flt.py's body_masks(), equal
        tb_fault_inject.vhd's MAY_SET table, the one its masks_kat case
        holds byte_mask to. So flt.py writes no bit the core refuses, and
        refuses none the core takes.
      - tb_fault_file.vhd's REF and NONE_FILE, the two files the core is
        tested with, are flt.py's REFERENCE_BYTES and NONE_BYTES, and
        flt.py packs and accepts both.
      The summary is "<body bytes> bytes, <fields> fields, <reserved> reserved".

loadpath  (Part B's Task 7) The faults file's way in: ioctl index 1's bytes
      reach fault_file and never the HPS DMA or the SDRAM, and the Atari800
      revision (no macro) is upstream. In Atari800.sv, comments aside and
      with spacing free:
      - "PBI_SNOOP_DATA <= MEMORY_DATA;" is in atari800core.vhd, once: the
        HPS reads the raw bus.
      - The instances "fault_file fault_file ( ... );" and "fault_config
        fault_config ( ... );" are each there once, every line inside the
        `ifdef, and their connections are exactly FAULT_FILE_MAP and
        FAULT_CONFIG_MAP. Each names every port of its entity, read from
        the .vhd file: a port left out fails here, not at elaboration. So
        DOWNLOAD is "ioctl_download & fault_file_sel" and XE is
        "~menu_mode800 & (menu_ram == 4'd1)", the bits mode800 and ram_config latch while areset is high (ruling PB23).
      - Each wire of LOAD_WIRES is declared once inside an `ifdef and once
        in its `else, there as a constant 0: fault_file_sel ("ioctl_index
        == 8'd1" with the macro), finfo_req, finfo, faudio_mute.
        ffile_faults is declared inside the `ifdef only, and named nowhere
        outside one (Part B's Task 8a): both its users are instances of
        the faults blocks, so a constant in the `else would be a wire
        nothing reads (Quartus's warning 10036 in the Atari800 revision).
      - Each is used exactly where LOAD_USES says and nowhere else.
        ffile_faults: fault_file's and fault_config's FILE_FAULTS only.
        fault_file_sel: fault_file's DOWNLOAD and the download block's
        condition. finfo_req and finfo: fault_file and hps_io's info_req
        and info. faudio_mute: fault_config's AUDIO_MUTE and the two lines
        that mute AUDIO_L and AUDIO_R.
      - The download block's condition is DMA_GUARD, once and outside every
        `ifdef, and no other line holds "(ioctl_download | ioctl_upload)".
        Every "dma_req <=" is inside that if's begin ... end, exactly one
        of them "dma_req <= 1;", and the DMA's request is still
        ".HPS_DMA_REQ(sdram_erased ? dma_req : sdram_erase_req),". So an
        index 1 download takes the block's else (ioctl_wait <= 0) and asks
        the DMA for nothing.
      - No line inside an `ifdef names ioctl_, dma_ or sdram (any case),
        but for HPS_ALLOWED: the select's declaration, fault_file's
        DOWNLOAD, WR and DATA, and the Incognito image's select (menu index
        3 in TurboFreezer's place; the incognito check has its lines).
      - files800.qip compiles rtl/fault_file.vhd, once, ahead of
        rtl/fault_config.vhd.
"""

import bisect
import re
import sys
import types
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
FAULT_CONFIG_PORT = re.compile(r"^\s*FAULT_CONFIG\s*:\s*in\s+std_logic_vector\s*\(\s*319\s+downto\s+0\s*\)"
                               r"\s*:=\s*\(\s*others\s*=>\s*'0'\s*\)\s*;?\s*$", re.I)
# the vector's width along the way: (file, what the message calls it, the one line it must have)
VECTOR_WIDTHS = [
    ("rtl/common/a8core/fault_inject.vhd", "subtype fault_vec is std_logic_vector(319 downto 0);",
     re.compile(r"^\s*subtype\s+fault_vec\s+is\s+std_logic_vector\s*\(\s*319\s+downto\s+0\s*\)\s*;\s*$", re.I)),
    ("rtl/common/a8core/fault_inject.vhd", "FAULTS : in fault_vec;",
     re.compile(r"^\s*FAULTS\s*:\s*in\s+fault_vec\s*;\s*$", re.I)),
    ("rtl/fault_config.vhd", "CONFIG : out std_logic_vector(319 downto 0);",
     re.compile(r"^\s*CONFIG\s*:\s*out\s+std_logic_vector\s*\(\s*319\s+downto\s+0\s*\)\s*;\s*$", re.I)),
    ("Atari800.sv", "wire [319:0] fault_cfg;",
     re.compile(r"^\s*wire\s*\[\s*319\s*:\s*0\s*\]\s*fault_cfg\s*;\s*$")),
    ("Atari800.sv", "wire [319:0] fault_cfg = 320'd0;",
     re.compile(r"^\s*wire\s*\[\s*319\s*:\s*0\s*\]\s*fault_cfg\s*=\s*320'd0\s*;\s*$")),
]
ENTITY_PORT = re.compile(r"^\s*(\w+(?:\s*,\s*\w+)*)\s*:\s*(in|out|inout|buffer)\b", re.I)
SV_COMMENT = re.compile(r"//.*$")
SNOOP = "PBI_SNOOP_DATA <= MEMORY_DATA;"

# The brief's fault1 instance, formal => actual.
FAULT1_MAP = {
    "CLK": "CLK", "RESET_N": "RESET_N", "FAULTS": "FAULT_CONFIG", "ATARI800MODE": "ATARI800MODE",
    "ADDR": "PBI_ADDR_INT", "READ_SOURCE": "READ_SOURCE", "CART_OFFSET": "SDRAM_ADDR_INT(22 downto 0)",
    "DATA_IN": "MEMORY_DATA(7 downto 0)", "DATA_OUT": "MEMORY_DATA_F",
    "CPU_READY": "MEMORY_READY_CPU", "ANTIC_READY": "MEMORY_READY_ANTIC", "ENABLE_179": "ANTIC_ENABLE_179",
    "CPU_WRITE_N": "R_W_N", "WRITE_DATA": "WRITE_DATA(7 downto 0)",
    "POKEY_WR_IN": "POKEY_WRITE_ENABLE", "POKEY_WR_OUT": "POKEY_WRITE_ENABLE_F",
    "POKEY_DATA_OUT": "POKEY_DATA_IN_F",
    "PIA_RD_IN": "PIA_READ_ENABLE", "PIA_WR_IN": "PIA_WRITE_ENABLE",
    "PIA_RD_OUT": "PIA_READ_ENABLE_F", "PIA_WR_OUT": "PIA_WRITE_ENABLE_F", "PIA_ADDR_OUT": "PIA_ADDR_F",
    # Part B's Task 6: the taps of Task 5
    "ANTIC_WR_IN": "ANTIC_WRITE_ENABLE", "ANTIC_WR_OUT": "ANTIC_WRITE_ENABLE_F",
    "GTIA_WR_IN": "GTIA_WRITE_ENABLE", "GTIA_WR_OUT": "GTIA_WRITE_ENABLE_F",
    "RDY_IN": "ANTIC_RDY", "RDY_OUT": "ANTIC_RDY_F",
    "PORTB_IN": "PORTB_OUT_INT", "PORTB_OUT": "PORTB_OUT_F",
    "COLOUR_IN": "COLOUR_RAW", "COLOUR_OUT": "COLOUR",
    "SPEAKER_IN": "GTIA_SOUND_RAW", "SPEAKER_OUT": "GTIA_SOUND",
    "SEROUT_IN": "SIO_TXD_RAW", "SEROUT_OUT": "SIO_TXD",
    # the scout's part 1: the inputs on their way into POKEY, the PIA and GTIA
    "KBD_SCAN": "KEYBOARD_SCAN_INT", "KBD_IN": "KEYBOARD_RESPONSE", "KBD_OUT": "KEYBOARD_RESPONSE_F",
    "STICK_IN": "PORTA_IN", "STICK_OUT": "PORTA_IN_F",
    "CONSOL_IN": "CONSOL_IN", "CONSOL_OUT": "CONSOL_IN_F",
    "TRIG_IN": "GTIA_TRIG_MERGED", "TRIG_OUT": "GTIA_TRIG_F",
    # v0.6: the extra banks' tag in, the MMU's held port B bits out
    "READ_XRAM": "READ_XRAM", "PB_STUCK": "PB_STUCK",
}
FAULT1_PORTS = 47  # the brief's count: 22 before Part B's Task 6, its 14, the scout's part 1's 9, v0.6's 2

# The lines that stay raw (ruling PB12: seven). Each is also one of its signal's uses in USES.
RDY_RAW = "rdy_out <= antic_rdy;"
PORTB_RAW = "PORTB_OUT <= PORTB_OUT_INT;"
STAY_RAW = [
    ("antic_mirror", "WR_EN", "ANTIC_WRITE_ENABLE"),   # the freezer's copies see every write
    ("gtia_mirror", "WR_EN", "GTIA_WRITE_ENABLE"),
    ("mmu1", "ANTIC_WR_ENABLE", "ANTIC_WRITE_ENABLE"),  # the decoder drives the raw enables
    ("mmu1", "GTIA_WR_ENABLE", "GTIA_WRITE_ENABLE"),
    (None, None, RDY_RAW),    # the core's rdy_out port
    (None, None, PORTB_RAW),  # the core's PORTB_OUT port: simple_sdram loops it back into the PIA's PORTB_IN
    (None, None, SNOOP),      # the HPS's view of the bus
]
# the one process that reads the faulted port B (the MMU's PORTB_OPTIONS), and its assignment
PORTB_PROCESS = "process(ATARI800MODE,GTIA_TRIG,PORTB_OUT_F,CART_TRIG3_OUT)"
PORTB_ASSIGN = "PORTB_OPTIONS <= PORTB_OUT_F;"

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
    "READ_XRAM": [("mmu1", "READ_XRAM", "READ_XRAM"),
                  ("fault1", "READ_XRAM", "READ_XRAM")],
    # F_MMU's bits: the block holds port B's itself (PORTB_OUT_F); the decoder's own bank registers get the byte
    "PB_STUCK": [("fault1", "PB_STUCK", "PB_STUCK"),
                 ("mmu1", "FAULT_PB", "PB_STUCK")],
    # Part B's Task 6. A raw signal: its driver, the block's input, and the lines that stay raw.
    # A faulted or _RAW one: the block and the one chip port or assignment.
    "ANTIC_WRITE_ENABLE": [("mmu1", "ANTIC_WR_ENABLE", "ANTIC_WRITE_ENABLE"),
                           ("fault1", "ANTIC_WR_IN", "ANTIC_WRITE_ENABLE"),
                           ("antic_mirror", "WR_EN", "ANTIC_WRITE_ENABLE")],
    "ANTIC_WRITE_ENABLE_F": [("fault1", "ANTIC_WR_OUT", "ANTIC_WRITE_ENABLE_F"),
                             ("antic1", "WR_EN", "ANTIC_WRITE_ENABLE_F")],
    "GTIA_WRITE_ENABLE": [("mmu1", "GTIA_WR_ENABLE", "GTIA_WRITE_ENABLE"),
                          ("fault1", "GTIA_WR_IN", "GTIA_WRITE_ENABLE"),
                          ("gtia_mirror", "WR_EN", "GTIA_WRITE_ENABLE")],
    "GTIA_WRITE_ENABLE_F": [("fault1", "GTIA_WR_OUT", "GTIA_WRITE_ENABLE_F"),
                            ("gtia1", "WR_EN", "GTIA_WRITE_ENABLE_F")],
    "ANTIC_RDY": [("antic1", "ANTIC_READY", "ANTIC_RDY"),
                  ("fault1", "RDY_IN", "ANTIC_RDY"),
                  (None, None, RDY_RAW)],
    "ANTIC_RDY_F": [("fault1", "RDY_OUT", "ANTIC_RDY_F"),
                    ("cpu6502", "RDY", "ANTIC_RDY_F")],
    # port B: the PIA's own output goes raw to the core's port (and back into the PIA); only the MMU's
    # copy is faulted. PORTB_OUT_F is in three places: the block, the assignment, the sensitivity list.
    "PORTB_OUT_INT": [("pia1", "PORTB_OUT", "PORTB_OUT_INT"),
                      ("fault1", "PORTB_IN", "PORTB_OUT_INT"),
                      (None, None, PORTB_RAW)],
    "PORTB_OUT_F": [("fault1", "PORTB_OUT", "PORTB_OUT_F"),
                    (None, None, PORTB_ASSIGN),
                    (None, None, PORTB_PROCESS)],
    # the outputs: one driver each, the block (COLOUR_OUT, SPEAKER_OUT, SEROUT_OUT)
    "COLOUR_RAW": [("gtia1", "COLOUR_out", "COLOUR_RAW"),
                   ("fault1", "COLOUR_IN", "COLOUR_RAW")],
    "COLOUR": [("fault1", "COLOUR_OUT", "COLOUR"),
               ("vbxe_board", "PALETTE_GET_COLOR", "COLOUR"),
               ("palette4", "ATARI_COLOUR", "COLOUR"),
               (None, None, "VIDEO_B_GTIA <= COLOUR;")],
    "GTIA_SOUND_RAW": [(None, None, "GTIA_SOUND_RAW <= not(CONSOL_OUT(3));"),
                       ("fault1", "SPEAKER_IN", "GTIA_SOUND_RAW")],
    "GTIA_SOUND": [("fault1", "SPEAKER_OUT", "GTIA_SOUND"),
                   ("pokeym", "GTIA_SOUND", "GTIA_SOUND")],
    "SIO_TXD_RAW": [("pokeym", "SIO_OUT1", "SIO_TXD_RAW"),
                    ("fault1", "SEROUT_IN", "SIO_TXD_RAW")],
    "SIO_TXD": [("fault1", "SEROUT_OUT", "SIO_TXD")],
    # the scout's part 1: each input into its chip through the block only
    "KEYBOARD_SCAN_INT": [("pokeym", "KEYBOARD_SCAN", "KEYBOARD_SCAN_INT"),
                          ("fault1", "KBD_SCAN", "KEYBOARD_SCAN_INT"),
                          (None, None, "KEYBOARD_SCAN <= KEYBOARD_SCAN_INT;")],
    "KEYBOARD_SCAN": [(None, None, "KEYBOARD_SCAN <= KEYBOARD_SCAN_INT;")],
    "KEYBOARD_RESPONSE": [("fault1", "KBD_IN", "KEYBOARD_RESPONSE")],
    "KEYBOARD_RESPONSE_F": [("fault1", "KBD_OUT", "KEYBOARD_RESPONSE_F"),
                            ("pokeym", "KEYBOARD_RESPONSE", "KEYBOARD_RESPONSE_F")],
    "PORTA_IN": [("fault1", "STICK_IN", "PORTA_IN")],
    "PORTA_IN_F": [("fault1", "STICK_OUT", "PORTA_IN_F"),
                   ("pia1", "PORTA_IN", "PORTA_IN_F")],
    "CONSOL_IN": [(None, None, "CONSOL_IN <= '1'&CONSOL_OPTION&CONSOL_SELECT&CONSOL_START;"),
                  ("fault1", "CONSOL_IN", "CONSOL_IN")],
    "CONSOL_IN_F": [("fault1", "CONSOL_OUT", "CONSOL_IN_F"),
                    ("gtia1", "CONSOL_IN", "CONSOL_IN_F")],
    "GTIA_TRIG_MERGED": [(None, None, "GTIA_TRIG_MERGED <= (others=>'0');"),
                         (None, None, "GTIA_TRIG_MERGED <= (cart_trig3_out and GTIA_TRIG(3)) & GTIA_TRIG(2 downto 0);"),
                         (None, None, "GTIA_TRIG_MERGED <= GTIA_TRIG(3 downto 0);"),
                         ("fault1", "TRIG_IN", "GTIA_TRIG_MERGED")],
    "GTIA_TRIG_F": [("fault1", "TRIG_OUT", "GTIA_TRIG_F"),
                    ("gtia1", "TRIG", "GTIA_TRIG_F")],
}
# Atari800.sv: the vector's two ends, each on exactly one line (the pattern), and the formal nowhere else
SV_ONCE = [
    (".CONFIG(fault_cfg)", re.compile(r"\.CONFIG\s*\(\s*fault_cfg\s*\)"), None),
    (".FAULT_CONFIG(fault_cfg)", re.compile(r"\.FAULT_CONFIG\s*\(\s*fault_cfg\s*\)"),
     re.compile(r"\.FAULT_CONFIG\s*\(")),
]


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


def entity_ports(rel, entity, problems):
    """The entity's ports, name -> direction, from its declaration (lower case).

    The whole port list is read, from "port (" to its matching ")", and split
    on ';': two ports on one line are two ports. A piece that isn't
    "<names> : <direction> ..." is a problem, never skipped."""
    name = Path(rel).name
    text = "\n".join(code(l) for l in read_lines(rel))
    head = re.search(r"^[ \t]*entity\s+" + entity + r"\s+is\b", text, re.I | re.M)
    if head is None:
        return {}
    stop = re.compile(r"^[ \t]*end\b", re.I | re.M).search(text, head.end())
    limit = stop.start() if stop else len(text)
    pm = re.compile(r"\bport\s*\(", re.I).search(text, head.end(), limit)
    if pm is None:
        return {}
    depth, close = 1, None
    for i in range(pm.end(), limit):
        depth += (text[i] == "(") - (text[i] == ")")
        if depth == 0:
            close = i
            break
    if close is None:
        problems.append(f"{name}: entity {entity}: its port list has no closing ')'")
        return {}
    ports = {}
    for piece in text[pm.end():close].split(";"):
        if not piece.strip():
            continue
        m = ENTITY_PORT.match(piece)
        if m is None:
            problems.append(f"{name}: entity {entity}: a port that can't be read: {' '.join(piece.split())!r}")
            continue
        for port in m.group(1).split(","):
            port = port.strip().lower()
            if port in ports:
                problems.append(f"{name}: entity {entity}: port {port.upper()} is declared twice")
            ports[port] = m.group(2).lower()
    return ports


def fault_config_port(f, problems):
    if not any(FAULT_CONFIG_PORT.match(code(l)) for l in f.lines):
        problems.append(f"{f.name}: no port \"FAULT_CONFIG : in std_logic_vector(223 downto 0) "
                        f":= (others => '0')\"")


def vector_widths(problems):
    for rel, what, pattern in VECTOR_WIDTHS:
        if rel.endswith(".sv"):
            lines = [SV_COMMENT.sub("", l) for l in read_lines(rel)]
        else:
            lines = [code(l) for l in read_lines(rel)]
        hits = sum(1 for l in lines if pattern.match(l))
        if hits != 1:
            problems.append(f"{Path(rel).name}: the line \"{what}\" appears {hits} times, not once")


def sv_once(problems):
    lines = [SV_COMMENT.sub("", l) for l in read_lines("Atari800.sv")]
    for what, pattern, formal in SV_ONCE:
        hits = sum(len(pattern.findall(l)) for l in lines)
        if hits != 1:
            problems.append(f"Atari800.sv: \"{what}\" appears {hits} times, not once")
        if formal is not None:
            n = sum(len(formal.findall(l)) for l in lines)
            if n != 1:
                problems.append(f"Atari800.sv: \"{what.split('(')[0]}(\" appears {n} times, not once")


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
        # the entity itself: a port the instance leaves out must fail here, not at elaboration
        ports = entity_ports(FAULT_INJECT, "fault_inject", problems)
        if not ports:
            problems.append(f"{Path(FAULT_INJECT).name}: no 'entity fault_inject is' with ports")
        for name in ports:
            if name not in got and name in want:
                continue  # said above, as "no X => Y"
            if name not in got:
                problems.append(f"{core.name}: fault1: fault_inject's port {name.upper()} ({ports[name]}) "
                                f"has no association")
            if name not in want:
                problems.append(f"check_static.py: FAULT1_MAP has no {name.upper()}, "
                                f"a port of fault_inject ({ports[name]})")
        for formal in sorted(set(want) - set(ports)):
            problems.append(f"check_static.py: FAULT1_MAP's {formal.upper()} is not a port of fault_inject")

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

    for u in STAY_RAW:
        want = (u[0], norm(u[1]) if u[1] else None, norm(u[2]))
        word = re.match(r"\w+", u[2] if u[0] else u[2].split("<=")[1].strip()).group(0)
        if want not in {v for v, _ in core.uses(word)}:
            where = f"{u[0]} {u[1]} => {u[2]}" if u[0] else f"the statement '{u[2]}'"
            problems.append(f"{core.name}: a line that must stay raw is not there: {where}")
    if len(FAULT1_MAP) != FAULT1_PORTS:
        problems.append(f"check_static.py: FAULT1_MAP has {len(FAULT1_MAP)} ports, not {FAULT1_PORTS}")

    vector_widths(problems)
    sv_once(problems)

    return (not problems, f"{len(USES)} signals, {total} uses, fault1 {len(FAULT1_MAP)} ports, "
            f"{len(STAY_RAW)} raw lines", problems)


SV = "Atari800.sv"
FAULT_INJECT = "rtl/common/a8core/fault_inject.vhd"
MACRO = "ATARI800_FAULTS"
RESERVED = {1} | set(range(107, 110)) | set(range(116, 128))  # the Faults page's status bits (spec 4.4, 6; v0.9: 1)
# upstream's RAM sizes and PokeyMax PSG options: theirs only without the macro. With it (v0.10) RAM bank, Empty reads and
# the two RAM lines, four bits each, have them, on these lines alone
SHARED = {13, 14, 15, 35, 36, 37} | set(range(99, 107))
RAM_LINES = {   # machine -> its menu line
    "xl": '"H1P2O[106:103],RAM XL,64K,128K,256K(Rambo),256K(Newell),320K(Compy),320K(Rambo),576K(Compy),576K(Rambo),576K(Hias),1MB,4MB(Axlon),4MB(Newell);",',
    "800": '"h1P2O[102:99],RAM 800,8K,16K,32K,48K,52K,64K(Claus),64K(Mosaic),128K(Axlon),256K(Axlon),256K(Byrd),1MB(Axlon),4MB(Axlon),Incognito;",',
}
RAM_CODES = {"xl": "RAM_XL", "800": "RAM_800"}   # -> the table from the line's value to the decoder's ram_select
# what each menu name must reach: ram_select's code, and tb_decoder_boards' name of the board it proves behind that code
# (None: a plain size, or the Incognito, which tb_decoder_incog has)
RAM_BOARDS = {
    "xl": {"64K": (0, None), "128K": (1, "K128"), "256K(Rambo)": (9, "R256"), "256K(Newell)": (10, "N256"),
           "320K(Compy)": (2, "C320"), "320K(Rambo)": (3, "R320"), "576K(Compy)": (4, "C576"), "576K(Rambo)": (5, "R576"),
           "576K(Hias)": (12, "H576"), "1MB": (6, "M1"), "4MB(Axlon)": (7, "AXXL"), "4MB(Newell)": (11, "N4")},
    "800": {"8K": (0, None), "16K": (1, None), "32K": (2, None), "48K": (3, None), "52K": (4, None), "64K(Claus)": (10, "CLA"),
            "64K(Mosaic)": (9, "MOS"), "128K(Axlon)": (11, "A128"), "256K(Axlon)": (12, "A256"), "256K(Byrd)": (14, "BYR"),
            "1MB(Axlon)": (13, "A1M"), "4MB(Axlon)": (5, "AX800"), "Incognito": (6, None)},
}
MENU_RAM = "wire [3:0] menu_ram = menu_mode800 ? RAM_800[status[102:99]] : RAM_XL[status[106:103]];"
OWN_LINES = [
    *RAM_LINES.values(), MENU_RAM,
    '"hDP6O[15:13],RAM bank,All,1 $0000-$3FFF,2 $4000-$7FFF,3 $8000-$BFFF,4 $C000-$FFFF,Exp One Bank,Exp All Banks;",',
    '"hFP6O[36:35],Empty reads,Like hardware,Last bus byte,$FF,Random;",',
]
OSD_TEXT_COLS = 28  # the OSD's width for a "-," text line; menu.cpp writes " " + the text
OPTION_COLS = 26    # an O line: 1 + label + value; over 26 loses the space after ':', over 27 cuts the label
CHIP2_COLS = 27     # "Chip2" may lose that space: the 21-character value is "Chip"'s own, word for word
HPS_IO = "sys/hps_io.sv"
FAULT_CONFIG = "rtl/fault_config.vhd"
MENU_BITS = 13      # upstream's status_menumask bits, C down to 0
CONF_STR_MAX = 1024 * 10 - 1   # Main_MiSTer reads the whole string into cfgstr[1024 * 10]; `BUILD_DATE is 6 more
CONF_ENTRY_MAX = 1024 * 2      # and one entry into buffer[(1024 * 2) + 1]

P5_LAST = "P5O[6],Mouse Y,Normal,Inverted;"
CHIP_HEAD = "P6O[127:123],Chip,"
CHIP2_HEAD = "P6O[120:116],Chip2,"

# The Chip fault labels, in code order (spec 6; answer 6 for 22 and 23).
CHIP_ORDER = [
    "None",
    "OS $D800 chip out", "OS $E000 chip out", "OS $F000 chip out",
    "OS $C000 bit flaky", "OS $D800 bit flaky", "OS $E000 bit flaky", "OS $F000 bit flaky",
    "POKEY out", "POKEY RANDOM+T1 dead", "POKEY timer 4 dead",
    "PIA DDRs read FF", "PIA out", "PIA A0 pin at 0", "PIA A0 pin at 1",
    "PIA A1 pin at 0", "PIA A1 pin at 1",
    "GTIA collisions dead", "VCOUNT stuck at 0", "VCOUNT stuck at 200", "VCOUNT tops at 128",
    "Cart byte varies",
    "PIA A1 at 0 from 30s", "PIA A1 at 1 from 30s",
    "ANTIC not there", "GTIA not there",
    # v0.6, the MMU's six; v0.8: "Exp" marks a RAM expansion's. 21 characters at most ("Chip2"'s row)
    "Exp Bank Select Stuck", "Exp Bank Window Open", "Exp ANTIC Bank Stuck",
    "OS stays in", "BASIC stays in", "Self-test stays in",
]

# fault_inject.vhd's CHIP_<NAME> -> the label its code must have.
CHIP_LABELS = {
    "CHIP_NONE": "None",
    "CHIP_OS_D800_OUT": "OS $D800 chip out",
    "CHIP_OS_E000_OUT": "OS $E000 chip out",
    "CHIP_OS_F000_OUT": "OS $F000 chip out",
    "CHIP_OS_C000_FLAKY": "OS $C000 bit flaky",
    "CHIP_OS_D800_FLAKY": "OS $D800 bit flaky",
    "CHIP_OS_E000_FLAKY": "OS $E000 bit flaky",
    "CHIP_OS_F000_FLAKY": "OS $F000 bit flaky",
    "CHIP_POKEY_OUT": "POKEY out",
    "CHIP_POKEY_RANDOM_T1": "POKEY RANDOM+T1 dead",
    "CHIP_POKEY_T4": "POKEY timer 4 dead",
    "CHIP_PIA_DDR_FF": "PIA DDRs read FF",
    "CHIP_PIA_OUT": "PIA out",
    "CHIP_PIA_A0_0": "PIA A0 pin at 0",
    "CHIP_PIA_A0_1": "PIA A0 pin at 1",
    "CHIP_PIA_A1_0": "PIA A1 pin at 0",
    "CHIP_PIA_A1_1": "PIA A1 pin at 1",
    "CHIP_GTIA_COLL": "GTIA collisions dead",
    "CHIP_VCOUNT_0": "VCOUNT stuck at 0",
    "CHIP_VCOUNT_200": "VCOUNT stuck at 200",
    "CHIP_VCOUNT_TOP128": "VCOUNT tops at 128",
    "CHIP_CART_BYTE": "Cart byte varies",
    "CHIP_PIA_A1_0_LATE": "PIA A1 at 0 from 30s",
    "CHIP_PIA_A1_1_LATE": "PIA A1 at 1 from 30s",
    "CHIP_ANTIC_OUT": "ANTIC not there",
    "CHIP_GTIA_OUT": "GTIA not there",
    "CHIP_BANK_SEL": "Exp Bank Select Stuck",
    "CHIP_BANK_OPEN": "Exp Bank Window Open",
    "CHIP_ANTIC_BANK": "Exp ANTIC Bank Stuck",
    "CHIP_OS_IN": "OS stays in",
    "CHIP_BASIC_IN": "BASIC stays in",
    "CHIP_SELFTEST_IN": "Self-test stays in",
}

# The Faults page, spec 6's lines as fixed copy (CONF_STR entries, in order).
P6_PAGE = [
    "P6,Faults;",
    "P6-;",
    "P6-,  Test core: picks apply;",
    "P6-,  at F10 (XL/XE: F9 too);",
    "P6-;",
    "P6FC1,FLT,Load faults;",   # Part B's Task 7: the faults file, ioctl index 1; it takes no status bit
    "P6-;",
    "P6O[122:121],RAM fault,None,Bit stuck at 0,Bit stuck at 1,Bank missing;",
    "hDP6O[15:13],RAM bank,All,1 $0000-$3FFF,2 $4000-$7FFF,3 $8000-$BFFF,4 $C000-$FFFF,Exp One Bank,Exp All Banks;",
    "P6O[1],Exp RAM Weak Power,Off,On;",   # v0.9
    CHIP_HEAD + ",".join(CHIP_ORDER) + ";",
    CHIP2_HEAD + ",".join(CHIP_ORDER) + ";",   # Task C2: the same options
    "hEP6O[109:107],Data bit,D0,D1,D2,D3,D4,D5,D6,D7;",
    "hFP6O[36:35],Empty reads,Like hardware,Last bus byte,$FF,Random;",
]

# Part B's Task 7. The faults file's entry, and the info popups' texts in INFO's order, 1 to 4
# (fault_file.vhd's INFO_LOADED, INFO_REFUSED, INFO_NOFAULTS, INFO_ACTIVE).
LOAD_ENTRY = "P6FC1,FLT,Load faults;"
LOAD_INDEX = 1
INFO_TEXTS = ["Faults file loaded", "Faults file REFUSED", "Faults file: no faults", "Faults file ACTIVE"]
INFO_ENTRY = "I," + ",".join(INFO_TEXTS) + ";"
INFO_CONSTS = ["INFO_LOADED", "INFO_REFUSED", "INFO_NOFAULTS", "INFO_ACTIVE"]
INFO_CONST = re.compile(r'^\s*constant\s+(INFO_\w+)\s*:\s*std_logic_vector\s*\(\s*7\s+downto\s+0\s*\)\s*:=\s*'
                        r'x"([0-9A-F]{2})"\s*;', re.I)
FAULT_FILE = "rtl/fault_file.vhd"
# a file entry: F, FS or FC, its index, its extensions, its label (Main_MiSTer: no index = the menu's position)
FILE_ENTRY = re.compile(r"^(?:[dDhH][0-9A-V])*(?:P\d+)?F([SC]?)(\d*),([^,;]*)(?:,([^,;]*))?")

STRING = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
DIRECTIVE = re.compile(r"^\s*`(ifdef|ifndef|elsif|else|endif)\b\s*(\w*)")
CONF_STR_START = re.compile(r"\blocalparam\s+CONF_STR\s*=\s*\{")
MASKS = r"(?:[dDhH][0-9A-V])*"  # Main_MiSTer's hide/disable prefixes: a mask digit 0-9 or A-V
PAGE6 = re.compile(r"^" + MASKS + r"P6")
TEXT6 = re.compile(r"^" + MASKS + r"P6-,([^;]*);")
OPTION6 = re.compile(r"^" + MASKS + r"P6[Oo]X?\[[^\]]*\],([^,;]*),([^;]*);")
MENUMASK = re.compile(r"\.status_menumask\s*\(\s*\{")
FMASK_DECL = re.compile(r"^\s*wire\s*\[\s*2\s*:\s*0\s*\]\s*fmask\b")
MENU_MASK_MAP = re.compile(r"\.MENU_MASK\s*\(([^()]*)\)")
MENU_MASK_PORT = re.compile(r"^\s*MENU_MASK\s*:\s*out\s+std_logic_vector\s*\(\s*2\s+downto\s+0\s*\)", re.I)
HPS_MENUMASK = re.compile(r"^\s*input\s+\[\s*15\s*:\s*0\s*\]\s*status_menumask\s*,", re.M)
BUILD_DATE = re.compile(r"^,\s*`BUILD_DATE\b")
FORKVER = re.compile(r"V,(?=.{1,21}$)v\d{6} faults v0\.\d+")
CHIP_CONST = re.compile(r"^\s*constant\s+(CHIP_\w+)\s*:\s*natural\s*:=\s*(\d+)\s*;", re.I)
OPTION = re.compile(r"[ORTort]\[(\d+)(?::(\d+))?\]")
STATUS_INDEX = re.compile(r"(?<![\w.$])status\s*\[([^\]]*)\]")
PSG_WIRE = re.compile(r"^\s*wire\s*(?:\[(\d+):0\])?\s*(pokeymax_psg_\w+)\s*=\s*([^;]*);")
STATUS_WHOLE = re.compile(r"(?<![\w.$])status\b(?!\s*\[)")
STATUS_WHOLE_OK = [re.compile(r"^\s*wire\s*\[\s*127\s*:\s*0\s*\]\s*status\s*;\s*$"),
                   re.compile(r"\.status\s*\(\s*status\s*\)")]


def sv_code(text):
    """SystemVerilog text with its comments blanked; strings and newlines kept, so line numbers hold."""
    out, i, n = [], 0, len(text)
    while i < n:
        if text[i] == '"':
            j = i + 1
            while j < n and text[j] not in '"\n':
                j += 2 if text[j] == "\\" else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append("".join(c if c == "\n" else " " for c in text[i:j]))
            i = j
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def sv_sides(lines, problems):
    """Each line's side of `ifdef ATARI800_FAULTS: "faults" (built only with the macro), "plain"
    (only without it), "dead" (never), None (both), or "directive"."""
    stack, sides = [], []
    for n, l in enumerate(lines, 1):
        m = DIRECTIVE.match(l)
        if m is None:
            on = {side for macro, side in stack if macro == MACRO}
            sides.append(None if not on else "faults" if on == {True} else "plain" if on == {False} else "dead")
            continue
        kind, macro = m.groups()
        if kind in ("ifdef", "ifndef"):
            stack.append([macro, kind == "ifdef"])
        elif not stack:
            problems.append(f"{SV}:{n}: `{kind} with no `ifdef")
        elif kind == "else":
            stack[-1][1] = not stack[-1][1]
        elif kind == "elsif":
            if MACRO in (macro, stack[-1][0]):
                problems.append(f"{SV}:{n}: `elsif with {MACRO}: not handled; use `ifdef/`else")
            stack[-1] = [macro, True]
        else:
            stack.pop()
        sides.append("directive")
    if stack:
        problems.append(f"{SV}: {len(stack)} `ifdef with no `endif")
    return sides


def read_sv(problems):
    text = (ROOT / SV).read_text(encoding="latin-1")
    lines = sv_code(text).splitlines()
    return lines, sv_sides(lines, problems)


def check_confstr():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    problems = []
    lines, sides = read_sv(problems)
    start = next((i for i, l in enumerate(lines) if CONF_STR_START.search(l)), None)
    end = None if start is None else next(
        (i for i in range(start + 1, len(lines)) if lines[i].strip().startswith("}")), None)
    if start is None or end is None:
        return False, None, problems + [f"{SV}: no 'localparam CONF_STR = {{ ... }};'"]

    # (line, literal, side, the code after it on its line)
    lits = [(n + 1, m.group(1), sides[n], lines[n][m.end():].strip())
            for n in range(start, end + 1) for m in STRING.finditer(lines[n])]
    views = {"with": [x for x in lits if x[2] in (None, "faults")],
             "without": [x for x in lits if x[2] in (None, "plain")]}
    fv, pv = views["with"], views["without"]
    inside = f"inside `ifdef {MACRO}"

    # Main_MiSTer's buffers (user_io.cpp, master, read 2026-12-28): cfgstr[1024 * 10] for the whole string,
    # buffer[(1024 * 2) + 1] for one entry; a value goes through menu.cpp's s[256]
    for view, seq in views.items():
        whole = "".join(x[1] for x in seq)
        if len(whole) + 6 > CONF_STR_MAX or max(len(e) for e in whole.split(";")) > CONF_ENTRY_MAX:
            problems.append(f"{SV}: {view} {MACRO}, CONF_STR is {len(whole) + 6} characters, its longest entry "
                            f"{max(len(e) for e in whole.split(';'))}: over {CONF_STR_MAX} or {CONF_ENTRY_MAX}")
    for view, seq in views.items():
        if not seq or seq[0][1] != "ATARI800;;":
            got = repr(seq[0][1]) if seq else "nothing"
            problems.append(f"{SV}: {view} {MACRO}, CONF_STR starts {got}, not \"ATARI800;;\"")
        vs = [x for x in seq if x[1].startswith("V,")]
        if len(vs) != 1:
            problems.append(f"{SV}: {view} {MACRO}, {len(vs)} \"V,\" entries, not 1")

    vs = [x for x in fv if x[1].startswith("v,")]
    if len(vs) != 1 or vs[0][1] != "v,90;" or vs[0][2] != "faults":
        got = ", ".join(f"{SV}:{x[0]}: {x[1]!r}" for x in vs) or "none"
        problems.append(f"with {MACRO}, the \"v,\" entries are {got}; expected one, \"v,90;\" {inside}")
    # the end: J, v, I, V. v and I draw no menu row, so they follow every row (the menumap check)
    tail = fv[-4:]
    if (len(tail) < 4 or not tail[0][1].startswith("J,") or tail[1][1] != "v,90;"
            or tail[2][1] != INFO_ENTRY or not tail[3][1].startswith("V,")):
        got = ", ".join(repr(x[1][:12]) for x in tail)
        problems.append(f"{SV}: with {MACRO}, CONF_STR ends {got}; expected the \"J,\" entry, \"v,90;\", "
                        f"the \"I,\" entry and the \"V,\" one (v and I after every menu row)")
    for n, text, _, _ in pv:
        if text.startswith("v,"):
            problems.append(f"{SV}:{n}: without {MACRO}, a \"v,\" entry: {text!r} "
                            f"(the normal core keeps ATARI800.CFG)")

    for view, seq, want, side, where in (("with", fv, FORKVER.pattern, "faults", inside),
                                         ("without", pv, "V,v", "plain", "in its `else")):
        last = seq[-1] if seq else None
        if (last is None or not re.fullmatch(want, last[1]) or last[2] != side
                or bool(BUILD_DATE.match(last[3])) != (side == "plain")):
            got = f"{SV}:{last[0]}: {last[1]!r} {last[3]}" if last else "nothing"
            problems.append(f"{view} {MACRO}, CONF_STR ends {got}, "
                            f"not \"{want}\"{',`BUILD_DATE' * (side == 'plain')} {where}")

    after = [i for i, x in enumerate(fv) if x[1] == P5_LAST]
    if len(after) != 1:
        problems.append(f"{SV}: {len(after)} entries {P5_LAST!r}, not 1")
        block = []
    else:
        block = fv[after[0] + 1:after[0] + 1 + len(P6_PAGE)]
        for i, want in enumerate(P6_PAGE):
            got = block[i] if i < len(block) else None
            if got is None or got[1] != want:
                g = f"{SV}:{got[0]}: {got[1]!r}" if got else "nothing"
                problems.append(f"page 6, entry {i + 1} after {P5_LAST!r}: {g}, expected {want!r}")
            elif got[2] != "faults":
                problems.append(f"{SV}:{got[0]}: {want!r} is not {inside}")
    for x in fv:
        if PAGE6.match(x[1]) and x not in block:
            problems.append(f"{SV}:{x[0]}: a page 6 entry outside the Faults page's block: {x[1]!r}")
        t = TEXT6.match(x[1])
        if t and 1 + len(t.group(1)) > OSD_TEXT_COLS:
            problems.append(f"{SV}:{x[0]}: text wider than {OSD_TEXT_COLS} columns "
                            f"with the menu's leading space: {x[1]!r}")
        o = OPTION6.match(x[1])
        if o:
            label = o.group(1)
            cols = CHIP2_COLS if x[1].startswith(CHIP2_HEAD) else OPTION_COLS
            for value in o.group(2).split(","):
                if 1 + len(label) + len(value) > cols:
                    problems.append(f"{SV}:{x[0]}: {label!r}: value {value!r}: 1 + {len(label)} + "
                                    f"{len(value)} = {1 + len(label) + len(value)} columns, over "
                                    f"{cols} (27 loses the space after ':', more cuts the label)")
    for x in pv:
        if PAGE6.match(x[1]):
            problems.append(f"{SV}:{x[0]}: without {MACRO}, a page 6 entry: {x[1]!r}")

    chip = [x for x in fv if x[1].startswith(CHIP_HEAD)]
    labels = None
    if len(chip) != 1:
        problems.append(f"{SV}: with {MACRO}, {len(chip)} lines starting {CHIP_HEAD!r}, not 1")
    elif not chip[0][1].endswith(";"):
        problems.append(f"{SV}:{chip[0][0]}: the Chip fault line doesn't end with ';'")
    else:
        n = chip[0][0]
        labels = chip[0][1][len(CHIP_HEAD):-1].split(",")
        if len(labels) != len(CHIP_ORDER):
            problems.append(f"{SV}:{n}: {len(labels)} Chip fault labels, expected {len(CHIP_ORDER)}")
        for i in range(max(len(labels), len(CHIP_ORDER))):
            got = labels[i] if i < len(labels) else None
            want = CHIP_ORDER[i] if i < len(CHIP_ORDER) else None
            if got != want:
                problems.append(f"{SV}:{n}: Chip fault label {i}: {got!r}, expected {want!r}")

    name = Path(FAULT_INJECT).name
    consts = []
    for n, l in enumerate(read_lines(FAULT_INJECT), 1):
        m = CHIP_CONST.match(code(l))
        if m:
            consts.append((n, m.group(1).upper(), int(m.group(2))))
    for c in sorted(set(CHIP_LABELS) - {c for _, c, _ in consts}):
        problems.append(f"{name}: no 'constant {c} : natural := <n>;'")
    seen = {}
    for n, c, v in consts:
        if c in seen:
            problems.append(f"{name}:{n}: {c} declared again (first at line {seen[c]})")
            continue
        seen[c] = n
        if c not in CHIP_LABELS:
            problems.append(f"{name}:{n}: {c} = {v}: not in check_static's CHIP_LABELS")
        elif labels is not None and (v >= len(labels) or labels[v] != CHIP_LABELS[c]):
            got = repr(labels[v]) if v < len(labels) else "no label"
            problems.append(f"{name}:{n}: {c} = {v}: the menu's label {v} is {got}, "
                            f"expected {CHIP_LABELS[c]!r}")
    values = [v for _, _, v in consts]
    for v in sorted({v for v in values if values.count(v) > 1}):
        problems.append(f"{name}: two CHIP_ constants = {v}")

    menu_mask_order(lines, sides, problems)
    load_and_info(lines, sides, start, end, fv, pv, problems)
    return not problems, f"{len(labels or [])} entries", problems


def load_and_info(lines, sides, start, end, fv, pv, problems):
    """Part B's Task 7: the faults file's entry (FC, index 1) and the info popups' entry."""
    inside = f"inside `ifdef {MACRO}"
    # every file entry names its index; index 1 is the faults file's alone
    ones = []
    for view, seq in (("with", fv), ("without", pv)):
        for n, text, side, _ in seq:
            m = FILE_ENTRY.match(text)
            if m is None:
                continue
            if not m.group(2):
                problems.append(f"{SV}:{n}: {text!r}: a file entry with no index takes its place in the "
                                f"menu as its index, which could be {LOAD_INDEX}")
            elif int(m.group(2)) == LOAD_INDEX and (n, text, side) not in ones:
                ones.append((n, text, side))
    if len(ones) != 1 or ones[0][1] != LOAD_ENTRY or ones[0][2] != "faults":
        got = ", ".join(f"{SV}:{n}: {t!r}" for n, t, _ in ones) or "none"
        problems.append(f"the file entries with index {LOAD_INDEX}: {got}; expected only {LOAD_ENTRY!r} {inside}")
    m = FILE_ENTRY.match(LOAD_ENTRY)
    if m.group(1) != "C" or m.group(4) is None:
        problems.append(f"check_static.py: LOAD_ENTRY {LOAD_ENTRY!r} isn't an FC entry with a label")
    else:
        # menu.cpp: " " + the label, then " *." + the extension, in the OSD's 28 columns
        shown = " " + m.group(4) + " *." + m.group(3)
        if len(shown) > OSD_TEXT_COLS:
            problems.append(f"{LOAD_ENTRY!r}: {shown!r} is {len(shown)} columns, over {OSD_TEXT_COLS}")

    # the info entry: one in the whole file, in CONF_STR, inside the `ifdef, four texts
    infos = [(n + 1, m.group(1), sides[n]) for n, l in enumerate(lines) for m in STRING.finditer(l)
             if m.group(1).startswith("I,")]
    if len(infos) != 1:
        got = ", ".join(f"{SV}:{n}: {t!r}" for n, t, _ in infos) or "none"
        problems.append(f"{SV}: {len(infos)} strings starting \"I,\", not 1: {got}")
    # Main_MiSTer's rule: CONF_STR split on ';'; the popups' texts are the first entry whose first
    # character is 'I'. So one such entry with the macro, ours, and none without.
    for view, seq, want in (("with", fv, [INFO_ENTRY[:-1]]), ("without", pv, [])):
        entries = [e for e in "".join(x[1] for x in seq).split(";") if e[:1] == "I"]
        if entries != want:
            got = ", ".join(repr(e) for e in entries) or "none"
            problems.append(f"{SV}: {view} {MACRO}, CONF_STR's entries (split on ';') that start with 'I': "
                            f"{got}; expected {', '.join(repr(e) for e in want) or 'none'} "
                            f"(Main_MiSTer takes a popup's text from the first one)")
    for n, text, side in infos:
        if side != "faults" or not start < n - 1 <= end:
            problems.append(f"{SV}:{n}: {text!r} is not in CONF_STR {inside}")
        if not text.endswith(";") or text.count(";") != 1:
            problems.append(f"{SV}:{n}: the info entry doesn't end with its one ';': {text!r}")
            continue
        texts = text[2:-1].split(",")
        if len(texts) != len(INFO_TEXTS):
            problems.append(f"{SV}:{n}: {len(texts)} info texts, not {len(INFO_TEXTS)} "
                            f"(a ',' inside a text makes two)")
        for i, t in enumerate(texts):
            if not t or len(t) > OSD_TEXT_COLS:
                problems.append(f"{SV}:{n}: info text {i + 1} {t!r} is {len(t)} characters "
                                f"(1 to {OSD_TEXT_COLS})")
        if text != INFO_ENTRY:
            problems.append(f"{SV}:{n}: the info entry is {text!r}, expected {INFO_ENTRY!r}")
    # the texts' order is INFO's codes, 1 to 4
    name = Path(FAULT_FILE).name
    codes = {}
    for l in read_lines(FAULT_FILE):
        m = INFO_CONST.match(code(l))
        if m:
            codes[m.group(1).upper()] = int(m.group(2), 16)
    for i, c in enumerate(INFO_CONSTS, 1):
        if codes.get(c) != i:
            problems.append(f"{name}: {c} is {codes.get(c)}, not {i}: info text {i} is {INFO_TEXTS[i - 1]!r}")
    for c in sorted(set(codes) - set(INFO_CONSTS)):
        problems.append(f"{name}: {c} = {codes[c]} has no info text in check_static's INFO_TEXTS")


def menu_mask_order(lines, sides, problems):
    """Ruling FR13: fmask is status_menumask's bits 15:13, F E D from the top."""
    starts = [i for i, l in enumerate(lines) if MENUMASK.search(l)]
    if len(starts) != 1:
        problems.append(f"{SV}: {len(starts)} '.status_menumask({{', not 1")
    else:
        # the concatenation's text, with the macro, from its '{' to the matching '}'
        i = starts[0]
        text = "\n".join(lines[j] for j in range(i, len(lines)) if sides[j] in (None, "faults"))
        k, depth, items, cur = MENUMASK.search(text).end(), 1, [], ""
        while k < len(text) and depth:
            c = text[k]
            depth += (c in "({[") - (c in ")}]")
            if depth == 0 or (c == "," and depth == 1):
                items.append(" ".join(cur.split()))
                cur = ""
            else:
                cur += c
            k += 1
        if depth or not items or items[0] != "fmask" or len(items) != 1 + MENU_BITS:
            problems.append(f"{SV}:{i + 1}: status_menumask is {{{', '.join(items[:3])}, ...}} "
                            f"({len(items)} items); expected {{fmask, menu_ntsc, ...}}: fmask first, "
                            f"then upstream's {MENU_BITS} bits, so F E D are bits 15 14 13")
    for side in ("faults", "plain"):
        if not any(FMASK_DECL.match(l) for l, s in zip(lines, sides) if s == side):
            problems.append(f"{SV}: no 'wire [2:0] fmask' "
                            f"{'inside' if side == 'faults' else 'in the `else of'} `ifdef {MACRO}")
    maps = [(n + 1, m.group(1).strip(), s) for n, (l, s) in enumerate(zip(lines, sides))
            for m in MENU_MASK_MAP.finditer(l)]
    if len(maps) != 1 or maps[0][1] != "fmask" or maps[0][2] != "faults":
        got = ", ".join(f"{SV}:{n}: .MENU_MASK({a})" for n, a, _ in maps) or "none"
        problems.append(f"fault_config's mask: {got}; expected one '.MENU_MASK(fmask)' inside `ifdef {MACRO}")
    if not any(MENU_MASK_PORT.match(code(l)) for l in read_lines(FAULT_CONFIG)):
        problems.append(f"{Path(FAULT_CONFIG).name}: no 'MENU_MASK : out std_logic_vector(2 downto 0)'")
    if not HPS_MENUMASK.search((ROOT / HPS_IO).read_text(encoding="latin-1")):
        problems.append(f"{HPS_IO}: no 'input [15:0] status_menumask,'")


def bit_range(lo, hi):
    lo, hi = int(lo), int(hi if hi is not None else lo)
    return set(range(min(lo, hi), max(lo, hi) + 1))


def check_bits():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    problems = []
    lines, sides = read_sv(problems)
    options = indexes = 0
    psg = {}   # wire -> {side: its value with status 0}
    for n, (l, side) in enumerate(zip(lines, sides), 1):
        if side in ("dead", "directive"):
            continue
        # the bits a line may not name: the page's own in an `else, the shared ones too in a line both builds
        # have, the shared ones inside the `ifdef (OWN_LINES apart)
        taken = SHARED if side == "faults" else RESERVED if side == "plain" else RESERVED | SHARED
        if side == "faults" and l.split("//")[0].strip() in OWN_LINES:
            continue
        where = ("inside" if side == "faults" else "outside") + f" `ifdef {MACRO}"
        for s in STRING.finditer(l):
            for m in OPTION.finditer(s.group(1)):
                options += 1
                hit = bit_range(*m.groups()) & taken
                if hit:
                    problems.append(f"{SV}:{n}: {m.group(0)} in {s.group(0)} takes bit(s) "
                                    f"{sorted(hit)} {where}")
        w = PSG_WIRE.match(l)
        if w:   # status[..] is 0, 2'b01 a number; Python's ~ and + cut to the wire's width
            v = re.sub(r"\d+'b([01]+)", r"0b\1", STATUS_INDEX.sub("0", w.group(3)))
            psg.setdefault(w.group(2), {})[side] = eval(v) & (2 << int(w.group(1) or 0)) - 1
        bare = STRING.sub(lambda m: " " * len(m.group(0)), l)
        for m in STATUS_INDEX.finditer(bare):
            indexes += 1
            r = re.fullmatch(r"\s*(\d+)\s*(?::\s*(\d+)\s*)?", m.group(1))
            if r is None:
                problems.append(f"{SV}:{n}: {m.group(0)}: not a constant index, can't be checked")
                continue
            hit = bit_range(*r.groups()) & taken
            if hit:
                problems.append(f"{SV}:{n}: {m.group(0)} takes bit(s) {sorted(hit)} {where}")
        if side != "faults" and STATUS_WHOLE.search(bare) and not any(p.search(bare) for p in STATUS_WHOLE_OK):
            problems.append(f"{SV}:{n}: the whole status used outside `ifdef {MACRO}: {l.strip()}")
    if len(psg) != 5:
        problems.append(f"{SV}: {len(psg)} pokeymax_psg_ wires, not 5")
    for name, v in psg.items():
        if set(v) != {"faults", "plain"} or v["faults"] != v["plain"]:
            problems.append(f"{SV}: {name} with status 0: {v}; the `ifdef's constant must equal the `else's value")
    if options == 0 or indexes == 0:
        problems.append(f"{SV}: {options} options and {indexes} status[..] seen outside `ifdef {MACRO}: "
                        f"the file wasn't read as expected")
    return not problems, None, problems


FLT_PY = "sim/flt.py"
TB_INJECT = "sim/tb_fault_inject.vhd"
TB_FILE = "sim/tb_fault_file.vhd"
F_CONST = re.compile(r"^\s*constant\s+F_(\w+)\s*:\s*natural\s*:=\s*(\d+)\s*;", re.I)
FLT_CONST = re.compile(r"^\s*constant\s+(FLT_(?:VERSION|V1_BYTES|BODY_LEN|FILE_LEN))\s*:\s*natural\s*:=\s*(\d+)\s*;", re.I)
FLT_MAGIC = re.compile(r'^\s*constant\s+FLT_MAGIC\s*:\s*std_logic_vector\s*\(\s*31\s+downto\s+0\s*\)\s*:=\s*'
                       r'x"([0-9A-F]{8})"\s*;', re.I)
VHDL_NUMBER = re.compile(r"16#([0-9A-F]+)#|\b(\d+)\b", re.I)


def vhdl_table(rel, name, length, problems):
    """The numbers of 'constant <name> : <type>(0 to <length-1>) := ( ... );' in rel, or None."""
    lines = read_lines(rel)
    head = re.compile(rf"^\s*constant\s+{name}\s*:\s*\w+\s*\(\s*0\s+to\s+{length - 1}\s*\)\s*:=\s*\(", re.I)
    starts = [i for i, l in enumerate(lines) if head.search(code(l))]
    if len(starts) != 1:
        problems.append(f"{Path(rel).name}: 'constant {name} : ...(0 to {length - 1}) := (' appears "
                        f"{len(starts)} times, not once")
        return None
    text = head.sub("", code(lines[starts[0]]))
    i = starts[0]
    while ");" not in text and i + 1 < len(lines):
        i += 1
        text += " " + code(lines[i])
    body = text.split(");", 1)[0]
    values = [int(m.group(1), 16) if m.group(1) else int(m.group(2)) for m in VHDL_NUMBER.finditer(body)]
    if "=>" in body or len(values) != length:
        problems.append(f"{Path(rel).name}:{starts[0] + 1}: {name} isn't {length} plain numbers "
                        f"({len(values)} read)")
        return None
    return values


def check_flt():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    problems = []
    # flt.py run from its source, never from a cached .pyc: the check must see the file as it is now
    flt = types.ModuleType("flt")
    try:
        exec(compile((ROOT / FLT_PY).read_text(encoding="utf-8"), str(ROOT / FLT_PY), "exec"), flt.__dict__)
    except Exception as e:  # a broken flt.py is this check's failure, not a traceback
        return False, None, [f"{FLT_PY}: can't be run: {e!r}"]
    name = Path(FAULT_INJECT).name

    # the F_ constants against FIELDS
    consts, seen = {}, {}
    magic = None
    for n, l in enumerate(read_lines(FAULT_INJECT), 1):
        m = F_CONST.match(code(l))
        if m:
            if m.group(1) in consts:
                problems.append(f"{name}:{n}: F_{m.group(1)} is declared twice")
            consts[m.group(1)] = (int(m.group(2)), n)
        m = FLT_CONST.match(code(l))
        if m:
            seen[m.group(1).upper()] = (int(m.group(2)), n)
        m = FLT_MAGIC.match(code(l))
        if m:
            magic = (bytes.fromhex(m.group(1))[::-1], n)
    names = [f[0] for f in flt.FIELDS]
    for f in sorted(set(names), key=names.index):
        if names.count(f) != 1:
            problems.append(f"{FLT_PY}: FIELDS has {f} {names.count(f)} times")
    for fname, idx, length, mask in flt.FIELDS:
        if fname not in consts:
            problems.append(f"{FLT_PY}: FIELDS has {fname}, but {name} has no constant F_{fname}")
        elif consts[fname][0] != idx:
            problems.append(f"{name}:{consts[fname][1]}: F_{fname} is {consts[fname][0]}, "
                            f"{FLT_PY}'s FIELDS says {idx}")
    for cname, (value, n) in consts.items():
        if cname not in names:
            problems.append(f"{name}:{n}: F_{cname} = {value} has no entry in {FLT_PY}'s FIELDS")

    # FIELDS and RESERVED tile the body, in order; a field ends where the core's next one or a reserved byte starts
    at = 0
    for fname, idx, length, mask in flt.FIELDS:
        while at in flt.RESERVED:
            at += 1
        if idx != at or length < 1:
            problems.append(f"{FLT_PY}: {fname} is at {idx} with {length} byte(s); the bytes before it end at {at}")
        if not 0 < mask < 1 << (8 * max(length, 1)):
            problems.append(f"{FLT_PY}: {fname}'s mask ${mask:X} doesn't fit {length} byte(s), or is 0")
        at = idx + length
    while at in flt.RESERVED:
        at += 1
    if at != flt.BODY_LEN:
        problems.append(f"{FLT_PY}: FIELDS and RESERVED end at byte {at}, not BODY_LEN = {flt.BODY_LEN}")
    stops = sorted([v[0] for v in consts.values()] + list(flt.RESERVED))
    for fname, idx, length, mask in flt.FIELDS:
        later = [i for i in stops if i > idx]
        end = later[0] if later else flt.BODY_LEN
        if fname in consts and consts[fname][0] == idx and idx + length != end:
            problems.append(f"{FLT_PY}: {fname} has {length} byte(s), but the next field or reserved byte starts at {end}")

    # the header's constants
    for cname, mine in (("FLT_VERSION", flt.VERSION), ("FLT_V1_BYTES", flt.V1_BYTES), ("FLT_BODY_LEN", flt.BODY_LEN),
                        ("FLT_FILE_LEN", flt.FILE_LEN)):
        if cname not in seen:
            problems.append(f"{name}: no 'constant {cname} : natural := <n>;'")
        elif seen[cname][0] != mine:
            problems.append(f"{name}:{seen[cname][1]}: {cname} is {seen[cname][0]}, {FLT_PY} says {mine}")
    if magic is None:
        problems.append(f"{name}: no 'constant FLT_MAGIC : std_logic_vector(31 downto 0) := x\"........\";'")
    elif magic[0] != flt.MAGIC:
        problems.append(f"{name}:{magic[1]}: FLT_MAGIC's bytes are {magic[0]!r}, {FLT_PY}'s MAGIC is {flt.MAGIC!r}")
    if flt.FILE_LEN - flt.BODY_LEN != flt.HEADER_LEN or flt.V1_BYTES > flt.BODY_LEN:
        problems.append(f"{FLT_PY}: FILE_LEN, BODY_LEN, HEADER_LEN and V1_BYTES don't fit together")

    # all 40 masks against the table byte_mask is held to
    may_set = vhdl_table(TB_INJECT, "MAY_SET", 40, problems)
    masks = flt.body_masks()
    if may_set is not None:
        if len(masks) != len(may_set):
            problems.append(f"{FLT_PY}: body_masks() has {len(masks)} bytes, MAY_SET has {len(may_set)}")
        for i, (mine, theirs) in enumerate(zip(masks, may_set)):
            if mine != theirs:
                problems.append(f"body byte {i}: {FLT_PY}'s mask is ${mine:02X}, "
                                f"{Path(TB_INJECT).name}'s MAY_SET (byte_mask) says ${theirs:02X}")

    # the two files the core is tested with
    for table, mine, fields in (("REF", flt.REFERENCE_BYTES, flt.REFERENCE), ("NONE_FILE", flt.NONE_BYTES, {})):
        theirs = vhdl_table(TB_FILE, table, 48, problems)
        if theirs is not None and theirs != list(mine):
            problems.append(f"{Path(TB_FILE).name}: {table} isn't {FLT_PY}'s bytes: "
                            f"{' '.join(f'{b:02X}' for b in theirs)} against {mine.hex(' ').upper()}")
        try:
            packed = flt.pack(fields)
        except ValueError as e:
            problems.append(f"{FLT_PY}: pack({fields}) is refused: {e}")
            continue
        if packed != mine:
            problems.append(f"{FLT_PY}: pack({fields}) is {packed.hex(' ').upper()}, not {mine.hex(' ').upper()}")
        if not flt.check(mine)[0]:
            problems.append(f"{FLT_PY}: check() refuses its own {table}: {flt.check(mine)[1]}")

    return not problems, f"{flt.BODY_LEN} bytes, {len(flt.FIELDS)} fields, {len(flt.RESERVED)} reserved", problems


QIP = "files800.qip"
# Atari800.sv's two instances, formal -> actual (compared with spacing free)
FAULT_FILE_MAP = {
    "CLK": "clk_sys", "ARESET": "areset", "DOWNLOAD": "ioctl_download & fault_file_sel",
    "WR": "ioctl_wr", "DATA": "ioctl_dout",
    "FILE_FAULTS": "ffile_faults", "INFO_REQ": "finfo_req", "INFO": "finfo",
}
FAULT_CONFIG_MAP = {
    "CLK": "clk_sys", "ARESET": "areset", "STATUS": "status", "CONFIG": "fault_cfg",
    "STATUS_IN": "fstatus_in", "STATUS_SET": "fstatus_set", "MENU_MASK": "fmask",
    "FILE_FAULTS": "ffile_faults", "XE": "~menu_mode800 & (menu_ram == 4'd1)",
    "AUDIO_MUTE": "faudio_mute",
}
# the new wires: (name, its line inside the `ifdef, its line in the `else), spacing free. None for the
# `else: the wire is declared inside the `ifdef only, and any line of an `else that names it fails
LOAD_WIRES = [
    ("fault_file_sel", "wire fault_file_sel = ioctl_index == 8'd1;", "wire fault_file_sel = 1'b0;"),
    ("ffile_faults", "wire [319:0] ffile_faults;", None),
    ("finfo_req", "wire finfo_req;", "wire finfo_req = 1'b0;"),
    ("finfo", "wire [7:0] finfo;", "wire [7:0] finfo = 8'd0;"),
    ("faudio_mute", "wire faudio_mute;", "wire faudio_mute = 1'b0;"),
]
# each wire's uses beside its two declarations: (where, the text, spacing free). "fault_file" and
# "fault_config" are the instances; None is a line outside every `ifdef, so both revisions have it.
DMA_GUARD = "if(ioctl_index[5:0] != 2 && !fault_file_sel && (ioctl_download | ioctl_upload)) begin"
AUDIO_LINES = ["assign AUDIO_L = (cpu_halt | areset | reset | faudio_mute) ? 16'b0000000000000000 : laudio;",
               "assign AUDIO_R = (cpu_halt | areset | reset | faudio_mute) ? 16'b0000000000000000 : raudio;"]
LOAD_USES = {
    "fault_file_sel": [("fault_file", ".DOWNLOAD(ioctl_download & fault_file_sel)"), (None, DMA_GUARD)],
    "ffile_faults": [("fault_file", ".FILE_FAULTS(ffile_faults)"), ("fault_config", ".FILE_FAULTS(ffile_faults)")],
    "finfo_req": [("fault_file", ".INFO_REQ(finfo_req)"), (None, ".info_req(finfo_req),")],
    "finfo": [("fault_file", ".INFO(finfo)"), (None, ".info(finfo),")],
    "faudio_mute": [("fault_config", ".AUDIO_MUTE(faudio_mute)"), (None, AUDIO_LINES[0]), (None, AUDIO_LINES[1])],
}
DMA_REQ_PORT = ".HPS_DMA_REQ(sdram_erased ? dma_req : sdram_erase_req),"
HPS_NAMES = re.compile(r"ioctl_|dma_|sdram", re.I)
# the only HPS names a faults block may hold: the select and fault_file's three inputs
HPS_ALLOWED = ["wire fault_file_sel = ioctl_index == 8'd1;",
               ".DOWNLOAD(ioctl_download & fault_file_sel)", ".WR(ioctl_wr)", ".DATA(ioctl_dout)",
               "wire incognito_rom_index = ioctl_index[5:0] == 3;"]


def squeeze(s):
    """SystemVerilog text compared with spacing free."""
    return "".join(s.split())


def sv_instance(lines, sides, module, problems):
    """Atari800.sv's instance "<module> <module> ( ... );": (formal -> actual, first line, last line), 0-based."""
    text = "\n".join(lines)
    heads = list(re.finditer(r"^[ \t]*" + module + r"\s+" + module + r"\s*\(", text, re.M))
    if len(heads) != 1:
        problems.append(f"{SV}: {len(heads)} instances '{module} {module} (', not 1")
        return None
    depth, close, assocs = 1, None, {}
    i = heads[0].end()
    while i < len(text):
        c = text[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                close = i
                break
        elif c == "." and depth == 1:
            m = re.compile(r"\.(\w+)\s*\(").match(text, i)
            if m:
                d, j = 1, m.end()
                while j < len(text) and d:
                    d += (text[j] == "(") - (text[j] == ")")
                    j += 1
                if m.group(1) in assocs:
                    problems.append(f"{SV}: {module}: .{m.group(1)} is connected twice")
                assocs[m.group(1)] = text[m.end():j - 1]
                i = j
                continue
        i += 1
    if close is None or not text[close + 1:].lstrip().startswith(";"):
        problems.append(f"{SV}: {module}: its port list has no closing ');'")
        return None
    first, last = text.count("\n", 0, heads[0].start()), text.count("\n", 0, close)
    for n in range(first, last + 1):
        if sides[n] != "faults":
            problems.append(f"{SV}:{n + 1}: the {module} instance is not inside `ifdef {MACRO}")
            break
    return assocs, first, last


def instance_ports(module, rel, want, inst, problems):
    """The instance's port map is exactly want, and names every port of the entity."""
    ports = entity_ports(rel, module, problems)
    if not ports:
        problems.append(f"{Path(rel).name}: no 'entity {module} is' with ports")
    if inst is None:
        return
    got = {k.lower(): v for k, v in inst[0].items()}
    exp = {k.lower(): v for k, v in want.items()}
    for formal in sorted(exp):
        if formal not in got:
            problems.append(f"{SV}: {module}: no .{formal.upper()}({exp[formal]})")
        elif squeeze(got[formal]) != squeeze(exp[formal]):
            problems.append(f"{SV}: {module}: .{formal.upper()}({' '.join(got[formal].split())}), "
                            f"expected .{formal.upper()}({exp[formal]})")
    for formal in sorted(set(got) - set(exp)):
        problems.append(f"{SV}: {module}: a connection not in the brief: .{formal.upper()}({got[formal]})")
    for name in ports:
        if name not in got and name not in exp:
            problems.append(f"{SV}: {module}: the entity's port {name.upper()} ({ports[name]}) has no connection")
        if name not in exp:
            problems.append(f"check_static.py: the {module} map has no {name.upper()}, "
                            f"a port of the entity ({ports[name]})")
    for formal in sorted(set(exp) - set(ports)):
        problems.append(f"check_static.py: the {module} map's {formal.upper()} is not a port of the entity")


def check_loadpath():
    """Returns (ok, summary, problems); line numbers are 1-based."""
    problems = []
    lines, sides = read_sv(problems)
    sq = [squeeze(l) for l in lines]

    # the HPS's view of the bus stays raw
    core = [norm(code(l)) for l in read_lines(CORE)]
    if core.count(norm(SNOOP)) != 1:
        problems.append(f"{Path(CORE).name}: the line '{SNOOP}' appears {core.count(norm(SNOOP))} times, not once")

    # the two instances, whole, inside the `ifdef
    insts = {}
    for module, rel, want in (("fault_file", FAULT_FILE, FAULT_FILE_MAP),
                              ("fault_config", FAULT_CONFIG, FAULT_CONFIG_MAP)):
        insts[module] = sv_instance(lines, sides, module, problems)
        instance_ports(module, rel, want, insts[module], problems)

    def where(n):
        for module, inst in insts.items():
            if inst is not None and inst[1] <= n <= inst[2]:
                return module
        return sides[n]

    # each new wire: its two declarations, and its uses exactly
    for name, in_faults, in_else in LOAD_WIRES:
        word = re.compile(r"(?<![\w.$])" + name + r"\b")
        decl = {"faults": squeeze(in_faults)}
        if in_else is not None:
            decl["plain"] = squeeze(in_else)
        seen = {"faults": 0, "plain": 0}
        uses = []
        for n, l in enumerate(lines):
            if not word.search(l):
                continue
            if sides[n] in decl and sq[n] == decl[sides[n]] and where(n) == sides[n]:
                seen[sides[n]] += 1
            else:
                uses.append((n, where(n)))
        for side, text in (("faults", in_faults), ("plain", in_else)):
            if text is None:
                continue  # no declaration there; a line that names the wire is a use, and fails below
            if seen[side] != 1:
                problems.append(f"{SV}: the line \"{text}\" appears {seen[side]} times "
                                f"{'inside' if side == 'faults' else 'in the `else of'} `ifdef {MACRO}, not once")
        want = [(w, squeeze(t)) for w, t in LOAD_USES[name]]
        got = []
        for n, w in uses:
            hit = next(((ww, t) for ww, t in want if ww == w and
                        (t in sq[n] if w is not None else t == sq[n])), None)
            if hit is None:
                problems.append(f"{SV}:{n + 1}: {name}: a use not in LOAD_USES: {lines[n].strip()}")
            else:
                got.append(hit)
        for (w, t), (_, text) in zip(want, LOAD_USES[name]):
            if got.count((w, t)) != 1:
                place = f"in the {w} instance" if w else "outside every `ifdef"
                problems.append(f"{SV}: {name}: \"{text}\" appears {got.count((w, t))} times {place}, not once")

    # the one way into the HPS DMA: every dma_req assignment is inside the guarded if
    guard = [n for n, s in enumerate(sq) if s == squeeze(DMA_GUARD)]
    conds = [n for n, s in enumerate(sq) if squeeze("(ioctl_download | ioctl_upload)") in s]
    sets = [n for n, l in enumerate(lines) if re.search(r"\bdma_req\s*<=", l)]
    ones = [n for n in sets if re.search(r"\bdma_req\s*<=\s*1\s*;", lines[n])]
    if len(guard) != 1 or conds != guard or sides[guard[0]] is not None:
        problems.append(f"{SV}: the download block's condition must be, once and outside every `ifdef: {DMA_GUARD}")
    else:
        depth, last = 0, None
        for n in range(guard[0], len(lines)):
            depth += len(re.findall(r"\bbegin\b", lines[n])) - len(re.findall(r"\bend\b", lines[n]))
            if depth == 0:
                last = n
                break
        if last is None:
            problems.append(f"{SV}:{guard[0] + 1}: the guarded block has no end")
        for n in sets:
            if last is not None and not guard[0] < n < last:
                problems.append(f"{SV}:{n + 1}: dma_req is set outside the block guarded by !fault_file_sel: "
                                f"{lines[n].strip()}")
    if len(ones) != 1:
        problems.append(f"{SV}: {len(ones)} lines set 'dma_req <= 1;', not 1")
    if sq.count(squeeze(DMA_REQ_PORT)) != 1:
        problems.append(f"{SV}: the line \"{DMA_REQ_PORT}\" appears {sq.count(squeeze(DMA_REQ_PORT))} times, "
                        f"not once: the DMA's request has another source")

    # no other line of the faults blocks touches the HPS's download, the DMA or the SDRAM
    allowed = [squeeze(t) for t in HPS_ALLOWED]
    for n, s in enumerate(sq):
        if sides[n] != "faults":
            continue
        rest = s
        for t in allowed:
            rest = rest.replace(t, "")
        if HPS_NAMES.search(STRING.sub("", rest)):
            problems.append(f"{SV}:{n + 1}: a faults block names ioctl_, dma_ or SDRAM: {lines[n].strip()}")

    # files800.qip: fault_file.vhd is compiled, ahead of fault_config.vhd
    qip = [" ".join(l.split()) for l in read_lines(QIP)]
    at = {}
    for rel in (FAULT_FILE, FAULT_CONFIG):
        hits = [i for i, l in enumerate(qip) if l == f"set_global_assignment -name VHDL_FILE {rel}"]
        if len(hits) != 1:
            problems.append(f"{QIP}: 'set_global_assignment -name VHDL_FILE {rel}' appears {len(hits)} times, not once")
        else:
            at[rel] = hits[0]
    if len(at) == 2 and at[FAULT_FILE] > at[FAULT_CONFIG]:
        problems.append(f"{QIP}:{at[FAULT_FILE] + 1}: {FAULT_FILE} comes after {FAULT_CONFIG}")

    return not problems, None, problems


MENU_PICK = "PFSCTRtrOo"  # the first characters menu.cpp's display loop draws a row for that can be picked
MENU_DATE = "000000"      # `BUILD_DATE's place in the string
# (CONF_STR, the first row that maps wrong on the main page or None, the same on page 1)
MENUMAP_SELFTEST = [
    ("X;;-;O[1],A,B,C;R[0],Reset;J,A,B;v,0;V,v000000", None, None),      # MiSTer's template: v at the end
    ("X;;v,0;-;O[1],A,B,C;R[0],Reset;J,A,B;V,v000000", 0, None),         # v first: every pick is one off
    ("X;;O[1],A,B,C;I,one,two;R[0],Reset;V,v000000", 1, None),           # an info entry ahead of a row
    ("X;;O[1],A,B,C;P1,Page;P1O[2],C,D,E;P1I,x;R[0],Reset", None, None), # not drawn, but page 1's last
    ("X;;P1,Page;P1J,x;P1O[2],C,D,E;P1T[3],Go;R[0],Reset", None, 0),     # not drawn, ahead of page 1's rows
    ("X;;F1,BIN;f1,TXT,Extra;S0,IMG;-,text;h0O[3],A,B,C;T[4],Go", None, None),  # f and '-' count in neither
    ("X;;O[1],A,B,C;h0I,x;H0J,x;R[0],Reset", 1, None),                   # hidden or not, by the mask
]
# Wrong only with a mix of mask bits (here bit 0 set and bit 1 clear): the walks with every
# bit clear and every bit set find nothing, and the walk with nothing hidden must.
MENUMAP_MIXED = [
    "X;;O[1],A,B,C;h0I,x;H1R[0],Reset",
    "X;;P1,Page;H0P1v,0;h1P1O[2],C,D,E;R[0],Reset",
]


def menu_entries(seq):
    """CONF_STR as user_io_get_confstr hands it out from index 2: [(text, line)], to the first empty one."""
    items, cur = [], []
    for n, text, _, after in seq:
        for c in text + (MENU_DATE if BUILD_DATE.match(after) else ""):
            if c == ";":
                items.append(cur)
                cur = []
            else:
                cur.append((c, n))
    items.append(cur)
    out = []
    for it in items[2:]:
        if not it:
            break
        out.append(("".join(c for c, _ in it), it[0][1]))
    return out


def menu_prefix(p, page, flg, strip):
    """Both loops' start: the mask prefixes, then the page prefix. Returns (p, hidden, in the page).

    flg is every mask bit's state; None hides nothing (it stands for every mix of bits)."""
    h, inpage = False, not page
    if strip:
        while p[0] in "HDhd" and len(p) > 2:  # menu.cpp:2251-2259, 2657-2665
            if p[0] == "H" and flg is not None:
                h = h or flg
            if p[0] == "h" and flg is not None:
                h = h or not flg
            p = p[2:]
    if p[:1] == "P" and p[2:3] != ",":  # 2261-2268, 2668-2677 (flat off, no MGL running)
        n = ord(p[1:2] or "\0") - ord("0")
        if page and page == n:
            inpage = True
        if not page and n:
            inpage = False
        p = p[2:]
    return p, h, inpage


def menu_drawn(entries, page, flg, dips, manual):
    """menu.cpp's display loop (2219-2496): the rows that can be picked, in order, as (entry, what)."""
    rows = []
    for i, (text, _) in enumerate(entries):
        if text == "DIP":  # 2235-2247
            if not page and dips:
                rows.append((i, "row"))
            continue
        # 2232: a "DEFMRA," entry's prefixes aren't read; its 'D' draws nothing
        p, h, inpage = menu_prefix(text, page, flg, not text.startswith("DEFMRA,"))
        if h or not inpage:  # 2282 (no MRA pending)
            continue
        if p[:1] == "C" and manual:  # 2392-2402
            rows.append((i, "manual"))
        if p[:1] and p[0] in MENU_PICK:  # 2284, 2315, 2392, 2424, 2438; '-' (2488) can't be picked
            rows.append((i, "row"))
    return rows


def menu_counted(entries, page, flg, dips, manual):
    """menu.cpp's selection loop (2644-2697): what menusub 0, 1, ... stop at, as (entry, what)."""
    slots = []
    for i, (text, _) in enumerate(entries):
        h, strip = False, False
        if text == "DIP":  # 2653
            h = bool(page) or not dips
        elif not text.startswith("DEFMRA,"):  # 2654
            strip = True
        p, hm, inpage = menu_prefix(text, page, flg, strip)
        if not inpage or h or hm or p[:1] < "A":  # 2679
            continue
        if p[0] == "f":  # 2682-2686
            continue
        if p[0] == "C" and manual:  # 2688-2692
            slots.append((i, "manual"))
        slots.append((i, "row"))  # 2694-2695
    return slots


def menu_first_wrong(drawn, counted):
    """The first row k whose menusub k is another entry, or None."""
    return next((k for k, d in enumerate(drawn) if counted[k:k + 1] != [d]), None)


def menu_faults(entries):
    """What is wrong with one CONF_STR: {(line, message)}, and the rows and pages seen with every bit clear."""
    found, rows0, pages = {}, 0, set()
    for page in range(10):
        for flg in (False, True, None):
            for dips in (False, True):
                for manual in (False, True):
                    drawn = menu_drawn(entries, page, flg, dips, manual)
                    counted = menu_counted(entries, page, flg, dips, manual)
                    if drawn and flg is False and not dips and not manual:
                        pages.add(page)
                        rows0 += len(drawn)
                    name = "the main page" if not page else f"page {page}"
                    # the rule: a counted entry that draws nothing, with a drawn row after it
                    for i in sorted({i for i, _ in counted} - {i for i, _ in drawn}):
                        below = [d for d in drawn if d[0] > i]
                        if below:
                            text, line = entries[i]
                            first = entries[below[0][0]]
                            found.setdefault(
                                (line, f"{text[:40]!r} draws no row on {name}, but the selection loop counts "
                                       f"it: the rows after it, from {first[0][:40]!r} (line {first[1]}) on, "
                                       f"each pick an entry above their own"), None)
                    # the assertion itself: row k is menusub k's entry
                    k = menu_first_wrong(drawn, counted)
                    if k is not None:
                        d, got = drawn[k], counted[k] if k < len(counted) else None
                        g = "nothing" if got is None else repr(entries[got[0]][0][:40])
                        found.setdefault(
                            (entries[d[0]][1], f"{name}, row {k} ({entries[d[0]][0][:40]!r}) picks {g}"), None)
    return found, rows0, len(pages)


def check_menumap():
    """Returns (ok, summary, problems): Main_MiSTer's two menu loops agree on every row."""
    problems = []
    for text, want0, want1 in MENUMAP_SELFTEST:
        entries = menu_entries([(0, text, None, "")])
        for page, want in ((0, want0), (1, want1)):
            got = menu_first_wrong(menu_drawn(entries, page, False, False, False),
                                   menu_counted(entries, page, False, False, False))
            if got != want:
                problems.append(f"check_static.py: the model on {text!r}, page {page}: the first wrong row "
                                f"is {got}, expected {want}")
        if bool(menu_faults(entries)[0]) != (want0 is not None or want1 is not None):
            problems.append(f"check_static.py: the model on {text!r}: menu_faults disagrees")
    for text in MENUMAP_MIXED:
        entries = menu_entries([(0, text, None, "")])
        for page in range(10):
            for flg in (False, True):
                if menu_first_wrong(menu_drawn(entries, page, flg, False, False),
                                    menu_counted(entries, page, flg, False, False)) is not None:
                    problems.append(f"check_static.py: the model on {text!r}, page {page}: wrong with every "
                                    f"bit {'set' if flg else 'clear'}, so it doesn't test the mixed walk")
        if not menu_faults(entries)[0]:
            problems.append(f"check_static.py: the model on {text!r}: the walk with nothing hidden finds nothing")

    lines, sides = read_sv(problems)
    start = next((i for i, l in enumerate(lines) if CONF_STR_START.search(l)), None)
    end = None if start is None else next(
        (i for i in range(start + 1, len(lines)) if lines[i].strip().startswith("}")), None)
    if start is None or end is None:
        return False, None, problems + [f"{SV}: no 'localparam CONF_STR = {{ ... }};'"]
    lits = [(n + 1, m.group(1), sides[n], lines[n][m.end():].strip())
            for n in range(start, end + 1) for m in STRING.finditer(lines[n])]
    summary = None
    for view, keep in (("with", "faults"), ("without", "plain")):
        entries = menu_entries([x for x in lits if x[2] in (None, keep)])
        if not entries:
            problems.append(f"{SV}: {view} {MACRO}, CONF_STR has no entry after its first two")
            continue
        found, rows, pages = menu_faults(entries)
        if view == "with":
            summary = f"{rows} rows that can be picked, {pages} pages"
        for line, msg in sorted(found):
            problems.append(f"{SV}:{line}: {view} {MACRO}: {msg}")
    return not problems, summary, problems


# the Incognito (README, "The Incognito board"): (the line's code, the side of `ifdef ATARI800_FAULTS it is on)
INCOG_SV = [
    ('"H1P2O[15:13],RAM XL,64K,128K,320K(Compy),320K(Rambo),576K(Compy),576K(Rambo),1MB,4MB(Axlon);",', "plain"),
    ('"h1P2O[37:35],RAM 800,8K,16K,32K,48K,52K,4MB(Axlon);",', "plain"),
    ('"P2FC3,ROMBIN,Incognito flash;",', "faults"),                                     # in TurboFreezer's place
    ('"P2FC3,ROMBIN,TurboFreezer;",', "plain"),
    ("wire incognito_rom_index = ioctl_index[5:0] == 3;", "faults"),
    ("wire turbofreezer_rom_index = 1'b0;", "faults"),
    ("wire incognito_rom_index = 1'b0;", "plain"),
    ("wire turbofreezer_rom_index = ioctl_index[5:0] == 3;", "plain"),
    ("incognito_rom_index ? {7'b1100000, ioctl_addr[18:0]} :", None),                   # SDRAM $1000000, 512K
    # a 6 (no menu value there) is latched as 7 in the plain core, the same 800: incog and RESET_N_CORE can't be reached
    ("ram_config <= menu_ram;", "faults"),
    ("ram_config <= menu_mode800 ? (status[37:35] | (status[37:36] == 2'b11)) : status[15:13];", "plain"),
    # the test core's own lines on bits that are upstream's in the plain one; the setting's one way into the core
    *((l, "faults") for l in OWN_LINES),
    (".RAM_SIZE(ram_config),", None),
]
GLUE, TB_BOARDS = "sim/core/mister_glue.vhd", "sim/tb_decoder_boards.vhd"
SDRAM_CORE = "rtl/common/a8core/atari800core_simple_sdram.vhd"
INCOG_RESET = 'RESET_N_CORE <= RESET_N and not(RESET_RNMI and ATARI800MODE and not(RAM_SELECT(3)) and RAM_SELECT(2) and RAM_SELECT(1) and not(RAM_SELECT(0)));'
INCOG_ON = """incog <= '1' when atari800mode = '1' and ram_select = "0110" else '0';"""
INCOG_ROM = 'SDRAM_ADDR <= "100000" & inc_fa & addr_next(11 downto 0);'


def check_incognito():
    """The Incognito's menu value and load line are the test core's alone, the image goes where the decoder
    reads it, and both file lists name the entity (the 5200's decoder is the same file)."""
    problems = []
    lines, sides = read_sv(problems)
    for want, side in INCOG_SV:
        hits = [n + 1 for n, l in enumerate(lines) if l.strip() == want]
        if len(hits) != 1:
            problems.append(f"{SV}: {want!r} is there {len(hits)} times, not once")
        elif sides[hits[0] - 1] != side:
            problems.append(f"{SV}:{hits[0]}: {want!r} is on side {sides[hits[0] - 1]}, not {side}")
    dec = [l.split("--")[0].strip() for l in read_lines(DECODER)]
    for want in (INCOG_ON, INCOG_ROM):
        if dec.count(want) != 1:
            problems.append(f"{DECODER}: {want!r} is there {dec.count(want)} times, not once")
    top = [l.split("--")[0].strip() for l in read_lines(SDRAM_CORE)]
    if top.count(INCOG_RESET) != 1 or sum("RESET_N_CORE <=" in l for l in top) != 1:   # = RESET_N unless RAM_SELECT is 0110
        problems.append(f"{SDRAM_CORE}: RESET_N_CORE is not the one line {INCOG_RESET!r}")
    for qip in ("files800.qip", "files5200.qip"):
        if "VHDL_FILE rtl/common/a8core/incognito.vhd" not in (ROOT / qip).read_text(encoding="latin-1"):
            problems.append(f"{qip}: incognito.vhd is not named")
    return not problems, None, problems


def check_ram():
    """Each menu value of both RAM lines, index by index: the name in CONF_STR, through the table Atari800.sv latches it
    with (mister_glue.vhd's copy too), must reach RAM_BOARDS' ram_select, under which tb_decoder_boards proves that board.
    The values past a list are 0, the plain size the OSD shows for them. The plain build has no table: bit 3 stays 0."""
    problems = []
    lines, sides = read_sv(problems)
    glue = "\n".join(code(l) for l in read_lines(GLUE))
    bench = "".join("\n".join(code(l) for l in read_lines(TB_BOARDS)).split())
    total = 0
    for m, line in RAM_LINES.items():
        want = [v[0] for v in RAM_BOARDS[m].values()] + [0] * (16 - len(RAM_BOARDS[m]))
        names = line.split(";")[0].split(",")[2:]
        if names != list(RAM_BOARDS[m]):
            problems.append(f"check_static.py: RAM_LINES and RAM_BOARDS differ for {m}")
        t = RAM_CODES[m]
        for where, found in ((SV, [l for l, s in zip(lines, sides) if s == "faults" and l.startswith(f"wire [3:0] {t}[16]")]),
                             (GLUE, re.findall(rf"constant {t} : codes_t := \([^)]*\)", glue))):
            got = [int(x) for x in re.findall(r"(?:4'd|\b)(\d+)\b(?!')", found[0].split("=", 1)[1].split("//")[0])] if len(found) == 1 else []
            if len(got) != 16:
                problems.append(f"{where}: {t}: {len(found)} tables, {len(got)} values, not one of 16")
                continue
            for i, (g, w) in enumerate(zip(got, want)):
                total += 1
                if g != w:
                    problems.append(f"{where}: {t}[{i}], {(names + ['(no value)'] * 16)[i]}: ram_select {g}, not {w}")
        for name, (c, kind) in RAM_BOARDS[m].items():
            if kind and f"({kind},'{int(m == '800')}',{c}," not in bench:
                problems.append(f"{TB_BOARDS}: {name} ({kind}) isn't proven as machine {m}, ram_select {c}")
    return not problems, f"{total} values", problems


CHECKS = {
    "ram": check_ram,
    "tags": check_tags,
    "wiring": check_wiring,
    "confstr": check_confstr,
    "bits": check_bits,
    "flt": check_flt,
    "loadpath": check_loadpath,
    "menumap": check_menumap,
    "incognito": check_incognito,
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
            print(f"{n}: OK ({summary})" if summary else f"{n}: OK")
        else:
            all_ok = False
            print(f"{n}: FAIL")
            for p in problems:
                print("    " + p)
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
