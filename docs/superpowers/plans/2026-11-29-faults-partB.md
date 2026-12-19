# Atari800_Faults Part B Implementation Plan: the faults file and the new faults

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let `Atari800_Faults` load a small faults file (`.flt`) that sets any number of faults at once and reloads at every core start, and add the fault suite's new core faults N1 to N14.

**Architecture:** The 16-bit two-slot config becomes a 224-bit fault vector with one independent byte field per fault. A new entity, `fault_file`, catches the `.flt` download into registers and refuses a wrong file whole. `fault_config` merges the file's vector with the menu's two picks and latches the result at the Atari's reset, as today. `fault_inject` is re-keyed to the vector and gains the new read faults and seven new taps (ANTIC and GTIA write enables, RDY, PORTB, the colour, the speaker, SEROUT).

**Tech Stack:** VHDL-93 and SystemVerilog; GHDL 6.0.0 mcode through `sim/run.py`; Python 3 (`sim/check_static.py`, `sim/flt.py`); Quartus Prime Lite 25.1std.0 Build 1129 in clean copies (ruling FR14); PowerShell.

**Spec:** `C:\Users\you\source\atari-diag-cassettes\docs\superpowers\specs\2026-11-29-fault-suite-design.md`: "Part B", the "Core" column of "New fault models", the tree-proof section's MiSTer list, and "Mike's answers". This repo's `docs/faults-design.md` (called "the design" below) still binds wherever Part B doesn't change it: its sections 8 (safety), 10.1 (the 25.1 build) and 12 (the small diff). The first plan, `docs/superpowers/plans/2026-11-27-atari800-faults.md`, is "the old plan".

## Global Constraints

- Repo `C:\Users\you\source\mister-atari800-faults`, branch `faults`. Commits stay local and are never pushed. Each commit message ends with the session's `Co-Authored-By:` line, given as a second `-m`. Stage only the task's own files.
- The diag repo, `C:\Users\you\source\atari-diag-cassettes`, is read-only from here. `tools/mkfaults.py` there is Part A's and is not written by this plan.
- **Block RAM is full (553 of 553).** The file loads into registers. New logic infers no RAM and no ROM: registers and logic only (ruling FR4). The build checks the block-memory count is unchanged.
- **The status bits and menu masks are full.** No new `O`, `R` or `T` option and no new masked line. The only new menu item is the file entry, `"P6FC1,FLT,Load faults;"`. A file entry takes no status bit: it takes ioctl index 1, the one free single-digit index (0 and 2 to 9 are taken; Main_MiSTer reads one index character after `FC`, so the design's `FC10` can't be used). Status bit 1 stays free, left to upstream (the design's 4.4).
- **Safety (the design's section 8): the HPS paths stay raw.** `PBI_SNOOP_DATA <= MEMORY_DATA` stays. Faults change only what the emulated CPU, ANTIC, GTIA, POKEY and PIA see, and what the emulated machine puts out (its colour, speaker, serial out and audio). The faults file's bytes never reach the DMA port or SDRAM. Nothing in `sys/`, `sdram_statemachine`, `hps_io`, `hps_ext` or the PLLs changes.
- **No chip file changes** (`pokey.vhdl`, `pia.vhdl`, `gtia.vhdl`, `antic.vhdl`, `pokeymax/`), and no `sys/` file. Upstream files get one-line additions or one re-pointed association beside existing lines (the design's section 12).
- **With the fault vector all 0, every output of `fault_inject` equals its input.** The `Atari800` revision (no macro) still builds the upstream core: everything new in `Atari800.sv` is inside `` `ifdef ATARI800_FAULTS ``, with constant-0 wires in the `else`.
- **Defaults are off.** A field's 0 is "no fault". An empty or missing file means no faults. A file with a wrong magic number, version, length, sum, or a bit this core doesn't know is refused whole: no fault from it is ever applied.
- **Changes wait for a reset.** The file's faults, like the menu's picks, are latched only while `areset` is high: F10, the OSD's Cold Reset, a cartridge mount, core load, and on an XL/XE F9 too (ruling FR8).
- **The menu's own picks still clear at core load** (`fault_config`'s `status_set`, rulings FR9 and FR10). Only the file is remembered.
- New RTL is VHDL-93 (no `??`, no `process(all)`, no reading an `out` port). GHDL analyzes with `--std=93c`. GHDL is `C:\Users\you\tools\ghdl\bin\ghdl.exe` (ruling FR2).
- Licence: each new VHDL file, RTL or testbench, gets the header `rtl/fault_config.vhd` has (derived from Mark Watson's Atari800 core, non-commercial use only).
- LFSR use, fixed so the faults stay independent: a random byte is `LFSR(7:0)`; a flaky bit inverts when `LFSR(8)` = '1'; the noise bit number is `LFSR(11:9)`; the noise draw is `LFSR(30:16)`.
- **Quartus builds** follow ruling FR14 (the design's 10.1): Quartus 25.1 at `C:\altera_lite\25.1std`, clean `git archive` copies at `C:\Users\you\source\q25build\faults` and `\base`, `sys/pll_q25.qip` copied from `pll_q17.qip` in the copies only, an added `.qsf` line on a line of its own. Timing passes as in FR15 and FR16: every constraint met, no negative slack.
- **Gate:** no Quartus build of Part B starts until Mike's basic check of the current core (`Atari800_Faults_20261128.rbf`; the old plan's Task 8, steps 1 to 7) is recorded as passed. Tasks 1 to 7 need no Quartus and run now. **Ruling PB32 (2026-11-30):** Mike's run of that build counts as the basic check of the core's logic (it boots, runs the cartridge and passes the tests). Its main menu picked the wrong rows (ruling PB31: `v,90` ahead of the drawn rows; fixed, and held by `check_static.py menumap`), which blocked the old plan's steps 4, 6 and 7: those are now Task 9's steps 1a to 1c, on the fixed build. So Task 8b may build once the menu fix is reviewed.
- Hardware tests are Mike's: short steps, in order, last. The MiSTer checks three outputs (the screen, the words, the speaker) and never serial. No step asks him to pull or swap a chip.

## Decisions this plan makes

The fault-suite design leaves these to the builder.

1. **The `.flt` format:** 48 bytes, fixed. An 8-byte header (magic `A8FL`, version 1, body length 40, a 16-bit sum of the body) and a 40-byte body: 28 one-byte fields, then 12 reserved bytes that must be 0. Task 1's Interfaces has the table. The 28 field bytes are the 224-bit fault vector, so the file costs 224 registers, and the latch 224 more.
2. **How it loads:** the file entry `"P6FC1,FLT,Load faults;"` on the Faults page. Main_MiSTer remembers an `FC` file by itself (`config/ATARI800.f1`) and sends it again at every core start, before it sends the settings and resets the Atari. The normal core has no `FC1` entry and never asks for it.
   - To end it: load `none.flt` (a header and 40 zero bytes) and press F10; or press Backspace in the file browser, which clears the remembered name, and load the core again.
3. **How an active file is shown: an info popup,** through `hps_io`'s `info_req`, with an `I` entry in CONF_STR. A menu line that follows the file's state would need a menu-mask bit, and all 16 are taken.
   - When a download ends: "Faults file loaded", "Faults file REFUSED" or "Faults file: no faults".
   - **At the end of every reset while file faults are latched: "Faults file ACTIVE".** Main_MiSTer drops a popup that arrives while the OSD is open, so the one at reset is the one Mike can count on. After a refused file, each reset shows "Faults file REFUSED" until a good file loads.
4. **How the menu and the file combine: both apply.** The latched vector is the file's faults plus the menu's two picks. Flag and mask fields are ORed. Where both set the same value field, the menu's wins. "Empty reads" comes from the file while a file with any non-zero byte is loaded, and from the menu otherwise. So "None" on the Faults page means "no menu pick", not "no faults": the popup says when a file is active.
5. **N13, the XE's floating bus:** "Like hardware" reads a random byte on a 400/800, $FF on an XL/XE, and a random byte on an XL/XE whose RAM setting is "128K", the 130XE's. No menu option is free to name the machine, and 128K is how Mike sets up the 130XE configuration. `fault_config` does it at the latch, by turning mode 0 into mode 3; `fault_inject` doesn't change for it.
6. **The cartridge byte's offset is a field** (`F_CART_BYTE`), so a rebuilt cartridge needs a new file, not a new core. The menu's "Cart byte varies" keeps the constant `CART_BYTE` (16#2BEFF#).
7. **One seconds counter** replaces the 30 s cycle counter: `ENABLE_179` pulses divided by the generic `CYCLES_PER_SECOND` (1789772), into 16 bits that stop at 65535 and start again at each reset. "PIA A1 from 30s" is `F_PIA_LATE` = 30; N10's start is `F_RAM_FLAKY_START`.
8. **"Not there" for ANTIC and GTIA** is built as the design builds "POKEY out": the chip's reads are empty reads and its write enable is held off, so it keeps its reset state. ANTIC then has no DMA, no NMI and never holds RDY. The picture is blanked at GTIA's colour output; sync is untouched, so the scaler sees a normal frame (the design's section 8).

## Review Focus

1. **A wrong file picked by mistake** (a `.car`, a truncated or version 2 `.flt`, a bad sum, an unknown bit set, a file far longer than 48 bytes). Expected: refused whole, no fault applied, the popup says so, and a huge file can't wrap the byte counter. Pinned by Task 2's `refused_*` and `long_file` cases.
2. **A reset while a file is still arriving,** or a second file loaded over a first. Expected: the latch never takes part of a file; during a download the file's vector reads 0. Pinned by Task 2's `zero_while_loading` and Task 3's `reset_mid_download`.
3. **The remembered file at core start, with no key pressed.** Expected: its faults are on from the first boot, because Main_MiSTer sends the file before its reset pulse. GHDL can't prove Main_MiSTer's order. Pinned by Task 3's `file_needs_no_fault_ok` and by Task 9 step 4 on hardware.
4. **The faults file, or HPS traffic, on the DMA path.** Without a change, index 1 would be written into SDRAM at the SID-data address. Expected: no `dma_req` for index 1; disk, cartridge and executable loads as on the normal core with a file active. Pinned by Task 7's `python sim/check_static.py loadpath` and Task 9 step 9.
5. **The Faults page reads None while a file is active,** or the menu and the file set the same fault group. Expected: the union of decision 4, and the popup at every reset. Pinned by Task 1's `merge_*` cases and Task 2's `popup_at_reset`.

## Files

| File | Task | Responsibility |
|---|---|---|
| `rtl/common/a8core/fault_inject.vhd` | 1, 4, 5 | `fault_inject_pkg` (the vector's fields, the format's constants, `menu_to_wide`, `merge_faults`) and `fault_inject` |
| `rtl/fault_file.vhd` | 2 | receives and checks a `.flt`; the popups |
| `rtl/fault_config.vhd` | 1, 3 | the merge, the latch, the XE rule, the audio mute |
| `sim/flt.py` | 2 | the reference `.flt` writer and reader, for the test files and for `mkfaults.py` to copy |
| `sim/tb_fault_inject.vhd`, `sim/tb_fault_config.vhd`, `sim/tb_fault_file.vhd` | 1 to 5 | the testbenches |
| `sim/run.py`, `sim/check_static.py` | 1, 2, 6, 7 | the runner; the checks `wiring`, `confstr`, `flt`, `loadpath`; and `menumap`, added by the menu fix (ruling PB31) |
| `rtl/common/a8core/atari800core.vhd`, `atari800core_simple_sdram.vhd`, `rtl/atari800top.vhd` | 1, 6 | the port's width; the new taps |
| `Atari800.sv`, `files800.qip` | 1, 7 | the file entry, the popup, the download's route, the instances |
| `docs/faults-design.md` | 8, 9 | Part B as built; results |

Commands run from the repo root, in PowerShell. Testbench notation is the old plan's (`rd`, `rd_antic`, `wr`, `reset`), plus `faults(F_A = v, ...)`: `FAULTS` <= all zero with those bytes set, then 3 clocks. Unless a case says otherwise: `ATARI800MODE` = '1' and `F_EMPTY` = 2 ($FF).

---

### Task 1: The fault vector, in place of the 16-bit config

No behaviour changes. Every existing test passes on the wide vector.

**Files:**
- Modify: `rtl/common/a8core/fault_inject.vhd`, `rtl/fault_config.vhd`, `rtl/common/a8core/atari800core.vhd` (:203, :739), `rtl/common/a8core/atari800core_simple_sdram.vhd` (:169), `rtl/atari800top.vhd` (:110), `Atari800.sv` (:328, :333)
- Modify: `sim/tb_fault_inject.vhd`, `sim/tb_fault_config.vhd`, `sim/check_static.py` (`wiring`)

**Interfaces:**
- Consumes: the old plan's `fault_inject_pkg` (`make_config`, the `CHIP_x`, `RAM_x`, `EMPTY_x` codes, `CART_BYTE`).
- Produces, added to `fault_inject_pkg`:

```vhdl
subtype fault_vec is std_logic_vector(223 downto 0);   -- byte idx at bits 8*idx+7 downto 8*idx
constant F_<NAME> : natural := <idx>;                  -- one per row of the table, one per line
constant B_<NAME> : natural := <bit>;                  -- one per flag bit of F_FLAGS0 and F_FLAGS1
constant FLT_MAGIC    : std_logic_vector(31 downto 0) := x"4C463841";  -- "A8FL", first byte in bits 7:0
constant FLT_VERSION  : natural := 1;
constant FLT_BODY_LEN : natural := 40;
constant FLT_FILE_LEN : natural := 48;
function fbyte(v : fault_vec; idx : natural) return std_logic_vector;         -- 7 downto 0
function with_byte(v : fault_vec; idx, val : natural) return fault_vec;       -- for testbenches
function byte_mask(idx : natural) return std_logic_vector;  -- the bits a body byte 0..39 may set; x"00" for 28..39
function any_fault(v : fault_vec) return boolean;           -- a byte set, other than a "value only" one
function menu_to_wide(cfg : std_logic_vector(15 downto 0)) return fault_vec;
function merge_faults(file_v, menu_v : fault_vec) return fault_vec;
```

- **The `.flt` file, version 1.** `tools/mkfaults.py` in the diag repo writes these; `sim/flt.py` (Task 2) is the reference. Bytes are little-endian. Every field's 0 is "no fault". A bit outside "May set" refuses the file.

| Offset | Bytes | Header field | Value |
|---|---|---|---|
| 0 | 4 | magic | `41 38 46 4C` ("A8FL") |
| 4 | 1 | version | `01` |
| 5 | 1 | body length | `28` (40) |
| 6 | 2 | sum | the 40 body bytes added, mod 65536 |

| Offset | idx | Field | May set | Meaning | Model |
|---|---|---|---|---|---|
| 8 | 0 | `F_FLAGS0` | `FF` | bit 0 `B_POKEY_OUT`; 1 `B_POKEY_RANDOM_T1`; 2 `B_POKEY_T4`; 3 `B_SEROUT_DEAD`; 4 `B_PIA_OUT`; 5 `B_PIA_DDR_FF`; 6 `B_GTIA_COLL`; 7 `B_GTIA_OUT` | menu 8-12, 17; N7; N6 |
| 9 | 1 | `F_FLAGS1` | `7F` | bit 0 `B_ANTIC_OUT`; 1 `B_RDY_HELD`; 2 `B_TRIG3_LOW`; 3 `B_PB0_LOW`; 4 `B_AUDIO_MUTE`; 5 `B_VIDEO_OFF`; 6 `B_CART_BYTE` | N14; N12; N4; N5; N8; N9; menu 21 |
| 10 | 2 | `F_PIA_SEL` | `0F` | bits 1:0 the PIA's A0, bits 3:2 its A1: `10` held at 0, `11` held at 1, `0x` free | menu 13-16, 22, 23 |
| 11 | 3 | `F_PIA_LATE` | `FF` | seconds after a reset before A1 is held; 0 = at once. Value only | menu 22, 23 |
| 12 | 4 | `F_VCOUNT` | `03` | 1 stuck at 0; 2 stuck at 200; 3 tops at 128 | menu 18-20 |
| 13 | 5 | `F_EMPTY` | `03` | empty reads: 0 like hardware, 1 last bus byte, 2 $FF, 3 random. Value only | N13 |
| 14 | 6 | `F_OS_OUT` | `0E` | chip out, 400/800 only: bit 1 $D800, 2 $E000, 3 $F000 | menu 1-3 |
| 15 | 7 | `F_OS_FLAKY_AT` | `0F` | flaky in: bit 0 $C000-$CFFF, 1 $D800-$DFFF, 2 $E000-$EFFF, 3 $F000-$FFFF | menu 4-7 |
| 16 | 8 | `F_OS_FLAKY` | `FF` | the data bits that are flaky there | menu 4-7 |
| 17, 18 | 9, 10 | `F_OS_STUCK0`, `F_OS_STUCK1` | `FF` | data bits stuck at 0, at 1, on every OS ROM read | N2 |
| 19, 20 | 11, 12 | `F_CART_STUCK0`, `F_CART_STUCK1` | `FF` | the same on every cartridge read | N2 |
| 21 | 13 | `F_CART_OPEN` | `FF` | data lines open on cartridge reads: those bits take the empty value's bits | N3 |
| 22-24 | 14-16 | `F_CART_BYTE` | `FF FF 7F` | the image offset of the byte that varies, used with `B_CART_BYTE`. Value only | N3 |
| 25, 26 | 17, 18 | `F_BUS_STUCK0`, `F_BUS_STUCK1` | `FF` | data bits stuck on every read the CPU and ANTIC make, whatever the source | N2 "all" |
| 27 | 19 | `F_NOISE` | `0F` | n = 1 to 15: one bit flips on a read with chance 2^-n | N11 |
| 28 | 20 | `F_RAM_MISSING` | `0F` | banks missing: bit 0 bank 1 ($0000-$3FFF) to bit 3 bank 4 | menu |
| 29 | 21 | `F_RAM_STUCK_AT` | `0F` | the banks the two stuck masks apply to | N1 |
| 30, 31 | 22, 23 | `F_RAM_STUCK0`, `F_RAM_STUCK1` | `FF` | data bits stuck at 0, at 1 | N1 |
| 32 | 24 | `F_RAM_FLAKY_AT` | `0F` | the banks with flaky bits | N10 |
| 33 | 25 | `F_RAM_FLAKY` | `FF` | the flaky data bits | N10 |
| 34, 35 | 26, 27 | `F_RAM_FLAKY_START` | `FF FF` | seconds after a reset before they turn flaky; 0 = at once. Value only | N10 |
| 36-47 | | reserved | `00` | must be 0 | |

  - The reference file, the over-voltage set on an 800XL (a RAM bit D3 stuck at 0 in every bank, the $E000 part's D0 flaky, PIA out, GTIA not there): `41 38 46 4C 01 28 AC 00`, then body `90 00 00 00 00 00 00 04 01`, 12 x `00`, `0F 08`, 17 x `00`.
  - `none.flt`: `41 38 46 4C 01 28 00 00` and 40 x `00`.
- `any_fault`: some byte is non-zero among those not marked "Value only".
- `menu_to_wide`, from the 16-bit config's fields (chip, ram, bank, dbit, empty):
  - RAM stuck at 0 (1): `F_RAM_STUCK_AT` = bit bank-1, or `0F` for bank 0, 5, 6, 7; `F_RAM_STUCK0` = bit dbit (`F_RAM_STUCK1` for stuck at 1). RAM missing: `F_RAM_MISSING` = the same bank mask.
  - Chip 1-3: `F_OS_OUT` bit 1-3. Chip 4-7: `F_OS_FLAKY_AT` bit 0-3 and `F_OS_FLAKY` = bit dbit. Chip 8, 9, 10, 11, 12, 17: its flag in `F_FLAGS0`. Chip 13/14: `F_PIA_SEL` = `02`/`03`. Chip 15/16: `08`/`0C`. Chip 22/23: `08`/`0C` and `F_PIA_LATE` = 30. Chip 18-20: `F_VCOUNT` = 1-3. Chip 21: `B_CART_BYTE` and `F_CART_BYTE` = `CART_BYTE`. Chip 0 and 24-31: nothing.
  - `F_EMPTY` = empty.
- `merge_faults` (decision 4):
  - ORed: `F_FLAGS0`, `F_FLAGS1`, `F_OS_OUT`, `F_OS_FLAKY_AT`, `F_OS_FLAKY`, the eight `STUCK` bytes, `F_CART_OPEN`, `F_RAM_MISSING`, `F_RAM_STUCK_AT`, `F_RAM_FLAKY_AT`, `F_RAM_FLAKY`.
  - The menu's if it is non-zero, else the file's: `F_VCOUNT`, and each 2-bit half of `F_PIA_SEL`.
  - `F_PIA_LATE`: the menu's if the menu's A1 half is non-zero, else the file's.
  - `F_CART_BYTE`: the file's if the file has `B_CART_BYTE`, else the menu's.
  - `F_NOISE`, `F_RAM_FLAKY_START`: the file's.
  - `F_EMPTY`: the file's if `file_v` has any non-zero byte, else the menu's.
- `fault_inject`: port `CONFIG` is replaced by `FAULTS : in fault_vec`. `atari800core`, `atari800core_simple_sdram` and `atari800top`: `FAULT_CONFIG : IN STD_LOGIC_VECTOR(223 downto 0) := (others => '0')`. `fault_config`: `CONFIG : out std_logic_vector(223 downto 0)`, which the latch fills with `menu_to_wide` of what it latched before. `Atari800.sv`: `wire [223:0] fault_cfg`, and `= 224'd0` in the `else`.

- [ ] **Step 1: Write the failing tests.**
  - In `sim/tb_fault_inject.vhd`: `cfg(...)` becomes `FAULTS <= menu_to_wide(make_config(...))`, then 3 clocks; the DUT's port is `FAULTS`. Add, before `identity`:

```
vec_kat:    v = menu_to_wide(x"AAA6") (chip 21, RAM stuck at 0, bank 2, D4, random): fbyte(v, F_FLAGS1) = $40;
            F_CART_BYTE's three bytes = $FF, $BE, $02; F_RAM_STUCK_AT = $02; F_RAM_STUCK0 = $10; F_EMPTY = $03;
            every other byte $00
            menu_to_wide(x"4004"): F_FLAGS0 = $01, F_EMPTY = $02, the rest $00
            menu_to_wide(make_config(0, RAM_MISSING, 0, 0, 0)): F_RAM_MISSING = $0F, the rest $00
            make_config(22,0,0,0,0): F_PIA_SEL = $08, F_PIA_LATE = $1E.  (16,...): $0C, late $00.  (13,...): $02
            make_config(6,0,0,5,0): F_OS_FLAKY_AT = $04, F_OS_FLAKY = $20
            chip 24 to 31: menu_to_wide = all zero
merge_or:   f = the reference file's vector (F_FLAGS0 $90, F_OS_FLAKY_AT $04, F_OS_FLAKY $01, F_RAM_STUCK_AT $0F,
            F_RAM_STUCK0 $08); m = menu_to_wide(make_config(CHIP_VCOUNT_0, RAM_STUCK1, 3, 1, EMPTY_RANDOM));
            r = merge_faults(f, m): F_FLAGS0 $90, F_RAM_STUCK_AT $0F, F_RAM_STUCK0 $08, F_RAM_STUCK1 $02,
            F_VCOUNT $01, F_EMPTY $00 (the file's), F_OS_FLAKY_AT $04
merge_menu_wins: f: F_PIA_SEL $07 (A0 held at 1, A1 free), F_PIA_LATE 9, F_VCOUNT 3; m = menu_to_wide(make_config(22,0,0,0,0)):
            F_PIA_SEL = $0B (A0 the file's, A1 the menu's "10"), F_PIA_LATE = 30, F_VCOUNT = 3
merge_cart_byte: f: B_CART_BYTE with F_CART_BYTE $012345; m = chip 21: F_CART_BYTE = $012345.
            f all zero; m = chip 21: F_CART_BYTE = CART_BYTE, F_EMPTY = the menu's
any_fault_kat: all zero false; only F_EMPTY, F_PIA_LATE, F_CART_BYTE and F_RAM_FLAKY_START set: false;
            F_NOISE 1: true; F_RAM_MISSING 1: true
masks_kat:  byte_mask(F_FLAGS1) = $7F; byte_mask(F_PIA_SEL) = $0F; byte_mask(16) = $7F; byte_mask(28) = $00;
            byte_mask(39) = $00
```

  - In `sim/tb_fault_config.vhd`: each expected `CONFIG` becomes the wide value: `x"AAA6"` becomes `menu_to_wide(x"AAA6")`, `x"4004"` becomes `menu_to_wide(x"4004")`, `x"0000"` becomes all zero.
- [ ] **Step 2: Run them and see them fail.** `python sim/run.py`. Expected: `tb_fault_inject: FAIL` and `tb_fault_config: FAIL` (no `menu_to_wide`).
- [ ] **Step 3: Extend the package** per Interfaces. `byte_mask` and the decode are `case` statements and compares, not array constants indexed by a signal, so Quartus infers no ROM.
- [ ] **Step 4: Re-key `fault_inject`** from `CONFIG`'s five fields to `FAULTS`'s bytes. The registered per-fault flags stay registered; the data path stays combinational from `DATA_IN`. The RAM slot becomes two bank masks and two bit masks; the OS faults a range mask and a bit mask. The late counter stays as it is until Task 4.
- [ ] **Step 5: Widen the port** in the three wrappers, `fault_config` and `Atari800.sv`, and the `wiring` check's width.
- [ ] **Step 6: Run everything and see it pass.** `python sim/run.py` gives three `PASS` lines. `python sim/check_static.py` gives four `OK` lines.
- [ ] **Step 7: Commit.** `git add rtl/common/a8core/fault_inject.vhd rtl/fault_config.vhd rtl/common/a8core/atari800core.vhd rtl/common/a8core/atari800core_simple_sdram.vhd rtl/atari800top.vhd Atari800.sv sim/tb_fault_inject.vhd sim/tb_fault_config.vhd sim/check_static.py; git commit -m "faults: the 224-bit fault vector in place of the 16-bit config; the .flt fields (TDD)"`

### Task 2: fault_file: receive a `.flt`, refuse a wrong one, raise the popups

**Files:**
- Create: `rtl/fault_file.vhd`, `sim/tb_fault_file.vhd`, `sim/flt.py`
- Modify: `sim/run.py` (`tb_fault_file`: `fault_inject.vhd`, `rtl/fault_file.vhd`, the testbench), `sim/check_static.py` (the `flt` check)

**Interfaces:**
- Consumes: Task 1's format, `fault_vec`, `byte_mask`, `FLT_x`.
- Produces:

```vhdl
entity fault_file is
port (
  CLK         : in  std_logic;                      -- clk_sys
  ARESET      : in  std_logic;                      -- atari800top ARESET
  DOWNLOAD    : in  std_logic;                      -- ioctl_download while ioctl_index = 1
  WR          : in  std_logic;                      -- ioctl_wr
  DATA        : in  std_logic_vector(7 downto 0);   -- ioctl_dout
  FILE_FAULTS : out fault_vec;                      -- the accepted file's 28 field bytes; else all 0
  INFO_REQ    : out std_logic;                      -- one clock; hps_io acts on its rising edge
  INFO        : out std_logic_vector(7 downto 0)    -- 1 loaded, 2 refused, 3 no faults, 4 active
);
```

- Behaviour:
  - Every register has its power-up value in its declaration (all 0); there is no reset.
  - **A download** starts at `DOWNLOAD`'s rise: the byte count, the sum and the flags `valid`, `refused` and `bad` go to 0. Each clock with `DOWNLOAD` and `WR` high takes one byte at the count's position, then the count goes up, stopping at 63. The module counts bytes itself and doesn't read `ioctl_addr`.
  - **A byte is bad** if: at 0-3 it isn't the magic's byte; at 4 it isn't 1; at 5 it isn't 40; at 8-47 it has a bit outside `byte_mask(position - 8)`. Bytes 6-7 are kept as the expected sum; bytes 8-47 are added to a 16-bit sum; bytes 8-35 go into the staging registers.
  - **At `DOWNLOAD`'s fall:** count 0 is an empty file: `valid` stays 0, popup 3. Otherwise the file is accepted if the count is exactly 48, no byte was bad and the sums agree: `valid` <= '1', and popup 1, or 3 if all 28 field bytes are 0. Anything else: `refused` <= '1', popup 2.
  - `FILE_FAULTS` is the staging registers while `valid` = '1', and all 0 otherwise. So it is 0 from the first clock of a download until that download is accepted.
  - **At `ARESET`'s fall:** popup 4 if `valid` and some field byte is non-zero; else popup 2 if `refused`. A download's popup in the same clock wins.
- `sim/flt.py`: `FIELDS` (name, idx, length, mask) in the table's order; `pack(fields: dict[str, int]) -> bytes`; `check(data: bytes) -> tuple[bool, str]` with the core's own rules; the commands `python sim/flt.py make <out.flt> [NAME=value ...]` (names without `F_`, values decimal or `0x`), `python sim/flt.py show <file>`, and `python sim/flt.py --selftest`, which prints `flt: selftest OK`.

- [ ] **Step 1: Write the failing testbench** `sim/tb_fault_file.vhd`. `send(bytes)`: `DOWNLOAD` '1', each byte one clock of `WR` '1' with 2 idle clocks between, then `DOWNLOAD` '0' and 2 clocks. `ref` is the reference file's 48 bytes; `ref_vec` its vector. It records each `INFO_REQ` pulse's `INFO`. It ends with `report "tb_fault_file: PASS"`.

```
power_up:        FILE_FAULTS = 0; ARESET pulse: no popup
accept_ref:      send(ref): one popup, 1; FILE_FAULTS = ref_vec
zero_while_loading: start send(ref) again: FILE_FAULTS = 0 from the clock after DOWNLOAD rises until it falls;
                 then ref_vec
popup_at_reset:  ARESET '1' 4 clocks then '0': one popup, 4. Again: 4 again
accept_none:     send(none.flt): popup 3; FILE_FAULTS = 0; ARESET pulse: no popup
empty_file:      DOWNLOAD '1' 4 clocks with no WR, then '0': popup 3; FILE_FAULTS = 0
refused_magic:   send(ref with byte 0 = $41 -> $40): popup 2; FILE_FAULTS = 0; ARESET pulse: popup 2
refused_version: send(ref with byte 4 = 2, the sum unchanged): popup 2; FILE_FAULTS = 0
refused_length:  byte 5 = 39: popup 2.  refused_short: ref's first 47 bytes: popup 2.
                 refused_long: ref and one more $00: popup 2
refused_sum:     ref with byte 6 = $AD: popup 2.  ref with body byte 8 = $91 and the sum unchanged: popup 2
refused_unknown_bit: ref with byte 9 = $80 and the sum made right ($2C $01): popup 2.
                 ref with byte 36 = $01 and the sum $AD: popup 2
long_file:       300 bytes of $41: popup 2; FILE_FAULTS = 0 (the count stops; nothing wraps into byte 0)
good_after_bad:  send(ref): popup 1; FILE_FAULTS = ref_vec; ARESET pulse: popup 4
bad_after_good:  send(refused_magic's file): FILE_FAULTS = 0; ARESET pulse: popup 2
```

- [ ] **Step 2: Write `sim/flt.py`** per Interfaces. Its self-test asserts: `pack({"FLAGS0": 0x90, "OS_FLAKY_AT": 4, "OS_FLAKY": 1, "RAM_STUCK_AT": 0x0F, "RAM_STUCK0": 8})` equals the reference file's 48 bytes; `pack({})` equals `none.flt`; `check` accepts both and refuses each of the testbench's eight wrong files with a reason.
- [ ] **Step 3: Add the `flt` check** to `sim/check_static.py`: each `constant F_<NAME> : natural := <n>;` in `fault_inject.vhd` equals `sim/flt.py`'s `FIELDS` index for that name, with none missing on either side, and `FLT_VERSION`, `FLT_BODY_LEN` and `FLT_FILE_LEN` agree. Expected output: `flt: OK (28 bytes, 25 fields)`.
- [ ] **Step 4: Run them and see them fail.** `python sim/run.py tb_fault_file` gives `FAIL` (no `rtl/fault_file.vhd`). `python sim/flt.py --selftest` and `python sim/check_static.py flt` pass already: they don't need the entity.
- [ ] **Step 5: Implement `rtl/fault_file.vhd`** per Interfaces.
- [ ] **Step 6: Run everything and see it pass.** `python sim/run.py` gives four `PASS` lines; `python sim/check_static.py` five `OK` lines.
- [ ] **Step 7: Commit.** `git add rtl/fault_file.vhd sim/tb_fault_file.vhd sim/flt.py sim/run.py sim/check_static.py; git commit -m "faults: fault_file: the .flt file into registers, a wrong file refused whole, the popups (TDD)"`

### Task 3: fault_config: the file and the menu together, the XE's bus, the audio mute

**Files:**
- Modify: `rtl/fault_config.vhd`, `sim/tb_fault_config.vhd`

**Interfaces:**
- Consumes: `merge_faults`, `menu_to_wide`, `F_EMPTY`, `F_FLAGS1`, `B_AUDIO_MUTE` (Task 1); `FILE_FAULTS` (Task 2).
- Produces, new ports on `fault_config`:

```vhdl
  FILE_FAULTS : in  fault_vec;      -- from fault_file
  XE          : in  std_logic;      -- '1': XL/XE with RAM XL 128K (the 130XE)
  AUDIO_MUTE  : out std_logic       -- the latched B_AUDIO_MUTE (N8)
```

- Behaviour: on a clock with `ARESET` = '1', `CONFIG` takes `merge_faults(FILE_FAULTS, m)`, where m is `menu_to_wide` of the status fields if `fault_ok` = '1' and all zero if not. Then, if `XE` = '1' and that vector's `F_EMPTY` is 0, `F_EMPTY` becomes 3 (N13). The file isn't gated by `fault_ok`: the clear at core load is for the menu's picks only. The masks, the one-shot and `fault_ok` don't change.

- [ ] **Step 1: Add the failing cases** to `sim/tb_fault_config.vhd`, on a fresh instance `dut_d` with `FILE_FAULTS` and `XE` driven by the testbench.

```
file_needs_no_fault_ok (dut_d): STATUS(0) never raised; FILE_FAULTS = ref_vec; ARESET '1' 3 clocks:
      CONFIG = ref_vec
file_and_menu (dut_d): STATUS(0) '1' then '0'; wait SETTLE_CLKS + 4; fields(18,2,3,1,3) (VCOUNT stuck at 0,
      RAM stuck at 1, bank 3, D1, random); ARESET '1' 3 clocks:
      CONFIG = merge_faults(ref_vec, menu_to_wide(make_config(18,2,3,1,3)))
file_only_while_areset (dut_d): FILE_FAULTS = 0 with ARESET '0', 10 clocks: CONFIG unchanged;
      ARESET '1' 3 clocks: CONFIG = menu_to_wide(make_config(18,2,3,1,3))
reset_mid_download (dut_d): FILE_FAULTS = 0 (as fault_file gives while loading), fields zero; ARESET '1':
      CONFIG = 0; FILE_FAULTS = ref_vec, ARESET '0': CONFIG = 0 still; ARESET '1': CONFIG = ref_vec
xe_like_hw (dut_d): FILE_FAULTS = ref_vec (F_EMPTY 0), XE '1'; ARESET: fbyte(CONFIG, F_EMPTY) = $03, every
      other byte ref_vec's. XE '0'; ARESET: $00. FILE_FAULTS with F_EMPTY = 2, XE '1'; ARESET: $02
xe_no_fault (dut_d): FILE_FAULTS = 0, fields zero, XE '1'; ARESET: F_EMPTY = $03 and any_fault(CONFIG) false
audio_mute (dut_d): FILE_FAULTS with B_AUDIO_MUTE; ARESET '0': AUDIO_MUTE = '0'; ARESET '1' 3 clocks:
      AUDIO_MUTE = '1'; FILE_FAULTS = 0; ARESET: '0'
```

- [ ] **Step 2: Run it and see it fail.** `python sim/run.py tb_fault_config`. Expected: `FAIL` (no port `FILE_FAULTS`).
- [ ] **Step 3: Implement** per Interfaces. The earlier instances tie `FILE_FAULTS` to 0 and `XE` to '0'.
- [ ] **Step 4: Run everything and see it pass.** `python sim/run.py`: four `PASS` lines.
- [ ] **Step 5: Commit.** `git add rtl/fault_config.vhd sim/tb_fault_config.vhd; git commit -m "faults: fault_config: the file's faults with the menu's picks, the XE's floating bus (N13), the audio mute (N8) (TDD)"`

### Task 4: fault_inject: the new read faults (N1, N2, N3, N4, N10, N11)

**Files:**
- Modify: `rtl/common/a8core/fault_inject.vhd`, `sim/tb_fault_inject.vhd`

**Interfaces:**
- Consumes: Task 1's fields.
- Produces: generic `CYCLES_PER_SECOND : natural := 1789772` in place of `LATE_CYCLES`; `CART_BYTE_OFFSET` is dropped (the offset is `F_CART_BYTE`). `LATE_30S` leaves the package. The behaviour, for a read the CPU or ANTIC makes:

| Field | Behaviour |
|---|---|
| `F_RAM_STUCK_AT`, `F_RAM_STUCK0/1` (N1) | on a `SRC_RAM` read in a bank of the mask, the bits of `STUCK0` read 0 and the bits of `STUCK1` read 1 |
| `F_RAM_MISSING` | a `SRC_RAM` read in a bank of the mask gives the empty value |
| `F_OS_STUCK0/1`, `F_CART_STUCK0/1` (N2) | the same two masks on every `SRC_OSROM` read, on every `SRC_CART` read |
| `F_BUS_STUCK0/1` (N2) | the same on every read, whatever `READ_SOURCE` |
| `F_CART_OPEN` (N3) | on a `SRC_CART` read, each bit of the mask takes that bit of the empty value |
| `B_CART_BYTE`, `F_CART_BYTE` (N3) | a `SRC_CART` read with `CART_OFFSET` = `F_CART_BYTE(22:0)` gives `LFSR(7:0)` |
| `B_TRIG3_LOW` (N4) | only when `ATARI800MODE` = '0': reads with `ADDR(15:8)` = $D0 and `ADDR(4:0)` = $13 give bit 0 = 0 |
| `F_RAM_FLAKY_AT`, `F_RAM_FLAKY`, `F_RAM_FLAKY_START` (N10) | once the seconds counter >= `START`: on a `SRC_RAM` read in a bank of the mask, the bits of `F_RAM_FLAKY` are inverted when `LFSR(8)` = '1' |
| `F_NOISE` = n (N11) | on any read, when `LFSR(15+n downto 16)` is all 0, bit `LFSR(11:9)` is inverted |
| `F_PIA_SEL`, `F_PIA_LATE` | A1 is held once the seconds counter >= `F_PIA_LATE`; A0 at once |

  - **The seconds counter:** a divider counts `ENABLE_179` pulses to `CYCLES_PER_SECOND`, then the 16-bit seconds counter goes up, stopping at 65535. Both are 0 while `RESET_N` = '0'.
  - **The order, where several fields act on one read.** First the whole-byte faults: an empty read (RAM missing, an OS chip out, POKEY, PIA, GTIA or ANTIC out, or `SRC_EMPTY` while `any_fault`) replaces the byte; otherwise a register's own fault does (RANDOM, the PIA's DDRs, the collisions, VCOUNT, TRIG3, the cartridge byte). Then, on that result: the flaky and noise inversions, then the open cartridge lines, then the stuck masks of the read's source, then `F_BUS_STUCK0/1` last. So a stuck line holds even on an empty read.

- [ ] **Step 1: Add the failing cases** to `sim/tb_fault_inject.vhd`. The DUT's generic is `CYCLES_PER_SECOND => 4`. The old `pia_a1_late` cases change to seconds: with chip 22, `PIA_ADDR_OUT` for `ADDR` $D302 is "10" after 119 `ENABLE_179` pulses and "00" after the 120th.

```
n1_ram_masks:  faults(F_RAM_STUCK_AT = $06, F_RAM_STUCK0 = $0F): rd($4000, RAM, $FF) = $F0; rd($8000, RAM, $FF) = $F0;
               rd($0000, RAM, $FF) = $FF; rd($C000, RAM, $FF) = $FF; rd_antic($4000, RAM, $FF) = $F0
               and F_RAM_STUCK1 = $C0: rd($4000, RAM, $00) = $C0
n1_hole_and_stuck: faults(F_RAM_MISSING = $01, F_RAM_STUCK_AT = $02, F_RAM_STUCK0 = $10): rd($0100, RAM, $12) = $FF;
               rd($4000, RAM, $FF) = $EF; rd($8000, RAM, $FF) = $FF
order_empty_then_stuck: faults(F_RAM_MISSING = $01, F_RAM_STUCK_AT = $01, F_RAM_STUCK0 = $01): rd($0000, RAM, $12) = $FE
n2_cart_stuck: faults(F_CART_STUCK0 = $01, F_CART_STUCK1 = $80): rd($A000, CART, $55) = $D4; rd($A000, RAM, $55) = $55;
               rd($E000, OSROM, $55) = $55
n2_os_stuck:   faults(F_OS_STUCK0 = $02): rd($E000, OSROM, $FF) = $FD; rd($5000, OSROM, $FF) = $FD;
               rd($A000, CART, $FF) = $FF; rd($E000, RAM, $FF) = $FF
n2_bus_stuck:  faults(F_BUS_STUCK1 = $04): rd = $04 for ($1000, RAM, $00), ($E000, OSROM, $00), ($A000, CART, $00),
               ($D20A, OTHER, $00); rd_antic($1000, RAM, $00) = $04
               faults(F_BUS_STUCK0 = $04): rd($C000, SRC_EMPTY, $C0) = $FB (an empty read, then the stuck line)
n3_cart_open:  faults(F_CART_OPEN = $81): rd($A000, CART, $00) = $81; rd($A000, RAM, $00) = $00
               with F_EMPTY = 3: 256 x rd($A000, CART, $00): bits 0 and 7 each read both 0 and 1; bits 6:1 always 0
n3_cart_byte_field: faults(F_FLAGS1 = $40, F_CART_BYTE = $012345): CART_OFFSET = 16#012345#: 256 x rd($A345, CART, $FF):
               each bit both 0 and 1; CART_OFFSET = CART_BYTE: rd($BEFF, CART, $FF) = $FF
n4_trig3:      faults(F_FLAGS1 = $04), ATARI800MODE '0': rd($D013, OTHER, $FF) = $FE; rd($D033, OTHER, $FF) = $FE;
               rd($D012, OTHER, $FF) = $FF. ATARI800MODE '1': rd($D013, OTHER, $FF) = $FF
n10_ram_flaky_late: faults(F_RAM_FLAKY_AT = $01, F_RAM_FLAKY = $20, F_RAM_FLAKY_START = 2); reset; 7 ENABLE_179 pulses:
               64 x rd($1000, RAM, $00) = $00; the 8th pulse: 256 x rd($1000, RAM, $00), 3 clocks apart: each $00 or $20,
               $20 between 77 and 179 times; rd($4000, RAM, $00) = $00; reset: rd($1000, RAM, $00) = $00
               START = 0: flaky with no pulse at all
n10_counts_enable_only: the same faults; reset; 1000 clocks with ENABLE_179 '0': 64 x rd($1000, RAM, $00) = $00
n11_noise:     faults(F_NOISE = 2): 4096 x rd($E000, OSROM, $00), 3 clocks apart: every result has at most one bit set;
               between 700 and 1350 are non-zero; each of D0-D7 is seen set at least once
               faults(F_NOISE = 1, F_BUS_STUCK0 = $FF): 256 x rd($E000, OSROM, $FF) = $00
identity_values_only: faults(F_EMPTY = 3, F_PIA_LATE = 9, F_CART_BYTE = $012345, F_RAM_FLAKY_START = 5): the identity
               check for 1024 clocks; rd($C000, SRC_EMPTY, $C0) = $C0
```

- [ ] **Step 2: Run it and see it fail.** `python sim/run.py tb_fault_inject`. Expected: `FAIL`, first at the generic `CYCLES_PER_SECOND`.
- [ ] **Step 3: Implement** per Interfaces. Each select is decoded from registered flags, `ADDR` and `READ_SOURCE`; only the last AND, OR and XOR with the masks sit on the `DATA_IN` path.
- [ ] **Step 4: Run everything and see it pass.** `python sim/run.py`: four `PASS` lines, with every earlier case of `tb_fault_inject` still in it.
- [ ] **Step 5: Commit.** `git add rtl/common/a8core/fault_inject.vhd sim/tb_fault_inject.vhd; git commit -m "faults: fault_inject: bit masks, stuck bits by read source, the open cartridge line, TRIG3, warm RAM, supply noise (N1-N4, N10, N11) (TDD)"`

### Task 5: fault_inject: the new taps (N5, N6, N7, N9, N12, N14)

**Files:**
- Modify: `rtl/common/a8core/fault_inject.vhd`, `sim/tb_fault_inject.vhd`

**Interfaces:**
- Consumes: Tasks 1 and 4.
- Produces, new ports on `fault_inject`, after `PIA_ADDR_OUT`:

```vhdl
  ANTIC_WR_IN  : in  std_logic;   ANTIC_WR_OUT : out std_logic;    -- antic1's write enable
  GTIA_WR_IN   : in  std_logic;   GTIA_WR_OUT  : out std_logic;    -- gtia1's write enable
  RDY_IN       : in  std_logic;   RDY_OUT      : out std_logic;    -- ANTIC's RDY to the CPU: '1' lets it run
  PORTB_IN     : in  std_logic_vector(7 downto 0);  PORTB_OUT  : out std_logic_vector(7 downto 0);  -- to the MMU
  COLOUR_IN    : in  std_logic_vector(7 downto 0);  COLOUR_OUT : out std_logic_vector(7 downto 0);  -- GTIA's colour
  SPEAKER_IN   : in  std_logic;   SPEAKER_OUT  : out std_logic;    -- GTIA_SOUND, the console speaker
  SEROUT_IN    : in  std_logic;   SEROUT_OUT   : out std_logic     -- POKEY's serial out
```

| Flag | Behaviour (the fault-suite design's "Core" column) |
|---|---|
| `B_PB0_LOW` (N5) | `PORTB_OUT(0)` = '0': the MMU sees PB0 = 0 |
| `B_GTIA_OUT` (N6) | reads with `ADDR(15:8)` = $D0 give the empty value; `GTIA_WR_OUT` = '0'; `COLOUR_OUT` = x"00"; `SPEAKER_OUT` = '0', its rest level (ruling PB9) |
| `B_SEROUT_DEAD` (N7) | `SEROUT_OUT` = '1', the line's idle level |
| `B_VIDEO_OFF` (N9) | `COLOUR_OUT` = x"00"; nothing else |
| `B_RDY_HELD` (N12) | after a clock with `ANTIC_WR_IN` = '1' and `ADDR(3:0)` = $A (a WSYNC write), `RDY_OUT` = '0' until `RESET_N` = '0' |
| `B_ANTIC_OUT` (N14) | reads with `ADDR(15:8)` = $D4 give the empty value; `ANTIC_WR_OUT` = '0'; `RDY_OUT` = '1'; `COLOUR_OUT` = x"00" |

  - N8 (`B_AUDIO_MUTE`) acts outside the block (Task 3, Task 7). N13 is Task 3's.
  - With `B_ANTIC_OUT`, `B_RDY_HELD` does nothing: `RDY_OUT` = '1'.

- [ ] **Step 1: Add the failing cases.** `identity` and `identity_values_only` gain the seven new pairs: every `_OUT` equals its `_IN` on every clock.

```
n5_pb0:        faults(F_FLAGS1 = $08): PORTB_IN $FF gives PORTB_OUT $FE; $01 gives $00; $B2 gives $B2
n6_gtia_out:   faults(F_FLAGS0 = $80): rd($D000, OTHER, $0F) = $FF; rd($D01F, OTHER, $0F) = $FF; rd($D0FF, OTHER, $0F) = $FF;
               rd($D100, OTHER, $55) = $55; rd($D20A, OTHER, $55) = $55; GTIA_WR_IN '1' gives GTIA_WR_OUT '0';
               COLOUR_IN $94 gives COLOUR_OUT $00; SPEAKER_IN '1' gives SPEAKER_OUT '0' (ruling PB9); ANTIC_WR_OUT = ANTIC_WR_IN;
               RDY_OUT = RDY_IN; POKEY_WR_OUT = POKEY_WR_IN
               with F_EMPTY = 3: 256 x rd($D010, OTHER, $0F): each bit both 0 and 1
n6_beats_collisions: faults(F_FLAGS0 = $C0): rd($D000, OTHER, $0F) = $FF
n7_serout:     faults(F_FLAGS0 = $08): SEROUT_IN '0' gives SEROUT_OUT '1'; '1' gives '1'; POKEY_WR_OUT = POKEY_WR_IN;
               rd($D20A, OTHER, $5A) = $5A
n9_video_off:  faults(F_FLAGS1 = $20): COLOUR_IN $94 gives COLOUR_OUT $00; rd($D000, OTHER, $0F) = $0F;
               GTIA_WR_OUT = GTIA_WR_IN; SPEAKER_OUT = SPEAKER_IN
n12_rdy_held:  faults(F_FLAGS1 = $02); reset: RDY_OUT = RDY_IN for both levels;
               one clock ANTIC_WR_IN '1', ADDR $D40B: RDY_OUT = RDY_IN still;
               one clock ANTIC_WR_IN '1', ADDR $D40A: ANTIC_WR_OUT '1' in that clock; from the next clock RDY_OUT '0'
               with RDY_IN '1', for 1000 clocks; reset: RDY_OUT = RDY_IN again;
               one clock ANTIC_WR_IN '1', ADDR $D4FA (a mirror): RDY_OUT '0'
n12_needs_the_write: the same faults; reset; one clock ANTIC_WR_IN '0', ADDR $D40A: RDY_OUT = RDY_IN
n14_antic_out: faults(F_FLAGS1 = $01): rd($D40B, OTHER, $37) = $FF; rd($D4FF, OTHER, $37) = $FF; rd($D300, OTHER, $37) = $37;
               ANTIC_WR_IN '1' gives ANTIC_WR_OUT '0'; RDY_IN '0' gives RDY_OUT '1'; COLOUR_IN $94 gives COLOUR_OUT $00;
               GTIA_WR_OUT = GTIA_WR_IN
n14_beats_vcount_and_rdy: faults(F_FLAGS1 = $03, F_VCOUNT = 1): rd($D40B, OTHER, $37) = $FF; one clock ANTIC_WR_IN '1',
               ADDR $D40A: RDY_OUT '1' for 100 clocks
```

- [ ] **Step 2: Run it and see it fail.** `python sim/run.py tb_fault_inject`. Expected: `FAIL` (no port `ANTIC_WR_IN`).
- [ ] **Step 3: Implement** per Interfaces.
- [ ] **Step 4: Run everything and see it pass.** `python sim/run.py`: four `PASS` lines.
- [ ] **Step 5: Commit.** `git add rtl/common/a8core/fault_inject.vhd sim/tb_fault_inject.vhd; git commit -m "faults: fault_inject: PB0 low, GTIA and ANTIC not there, SEROUT dead, video off, RDY held (N5-N7, N9, N12, N14) (TDD)"`

### Task 6: Wiring the new taps into the core

**Files:**
- Modify: `rtl/common/a8core/atari800core.vhd` (`cpu6502` :424, `antic1` :434, `pokeym` :479, `fault1` :738, the `PORTB_OPTIONS` process :748, `gtia1` :766 and :820, `GTIA_SOUND` :824)
- Modify: `sim/check_static.py` (`wiring`)

**Interfaces:**
- Consumes: Task 5's ports.
- Produces, in `atari800core.vhd`:
  - New signals: `ANTIC_WRITE_ENABLE_F`, `GTIA_WRITE_ENABLE_F`, `ANTIC_RDY_F`, `GTIA_SOUND_RAW`, `SIO_TXD_RAW`; `PORTB_OUT_F`, `COLOUR_RAW` (7:0).
  - Re-pointed: `cpu6502` `RDY => ANTIC_RDY_F`; `antic1` `WR_EN => ANTIC_WRITE_ENABLE_F`; `gtia1` `WR_EN => GTIA_WRITE_ENABLE_F` and `COLOUR_out => COLOUR_RAW`; `pokeym` `SIO_OUT1 => SIO_TXD_RAW`; `GTIA_SOUND_RAW <= not(CONSOL_OUT(3));`; and in the process, `PORTB_OPTIONS <= PORTB_OUT_F;` with `PORTB_OUT_F` in its sensitivity list in place of `PORTB_OUT_INT`.
  - `fault1` gains: `ANTIC_WR_IN => ANTIC_WRITE_ENABLE, ANTIC_WR_OUT => ANTIC_WRITE_ENABLE_F, GTIA_WR_IN => GTIA_WRITE_ENABLE, GTIA_WR_OUT => GTIA_WRITE_ENABLE_F, RDY_IN => ANTIC_RDY, RDY_OUT => ANTIC_RDY_F, PORTB_IN => PORTB_OUT_INT, PORTB_OUT => PORTB_OUT_F, COLOUR_IN => COLOUR_RAW, COLOUR_OUT => COLOUR, SPEAKER_IN => GTIA_SOUND_RAW, SPEAKER_OUT => GTIA_SOUND, SEROUT_IN => SIO_TXD_RAW, SEROUT_OUT => SIO_TXD`, and `FAULTS => FAULT_CONFIG`.
  - **Stay raw:** `antic_mirror` and `gtia_mirror` `WR_EN` (:870, :880: the freezer's copies), `mmu1`'s `GTIA_WR_ENABLE` and `ANTIC_WR_ENABLE` (:698, :701), `rdy_out <= antic_rdy;` (:908), `PORTB_OUT <= PORTB_OUT_INT;` (:898), and `PBI_SNOOP_DATA <= MEMORY_DATA;`.

- [ ] **Step 1: Confirm three facts in upstream's files** and write each, with its file and line, into the task report. If one is false, stop and report: its fault needs a different tap.
  - `cpu.vhd`: the CPU runs while `RDY` = '1' and waits while it is '0'.
  - `antic.vhdl`: with `RESET_N` low, DMACTL and NMIEN are 0, and with no register write ANTIC makes no DMA request, raises no NMI and keeps `ANTIC_READY` at '1'.
  - `gtia.vhdl`: `CONSOL_OUT(3)` is '1' after reset (`consol_output_reg`, :677), so `GTIA_SOUND`'s rest level is '0', the level `SPEAKER_OUT` holds (ruling PB9, done in Task 5). If it is '0', change `SPEAKER_OUT`'s held level to '1' in `fault_inject.vhd` and its test, in this task.
- [ ] **Step 2: Extend the `wiring` check:**
  - Each new `_F` or `_RAW` signal is associated exactly with the two places Interfaces names (the chip's port, or the one assignment, and `fault1`).
  - `COLOUR` has one driver, `fault1`'s `COLOUR_OUT`; `SIO_TXD` one, `fault1`'s `SEROUT_OUT`; `GTIA_SOUND` one, `fault1`'s `SPEAKER_OUT`.
  - The five "stay raw" lines are present as written.
  - `fault1` has 36 ports and no generic map.
  - Expected output: `wiring: OK`, with the new counts.
- [ ] **Step 3: Run it and see it fail.** `python sim/check_static.py wiring`. Expected: `FAIL` (no `ANTIC_WRITE_ENABLE_F`).
- [ ] **Step 4: Edit `atari800core.vhd`** per Interfaces.
- [ ] **Step 5: Run the checks and testbenches.** `python sim/check_static.py`: five `OK` lines. `python sim/run.py`: four `PASS` lines.
- [ ] **Step 6: Commit.** `git add rtl/common/a8core/atari800core.vhd sim/check_static.py; git commit -m "faults: wire the ANTIC, GTIA, RDY, PORTB, colour, speaker and SEROUT taps"`

### Task 7: Atari800.sv: the file entry, the popup, the download's route

**Files:**
- Modify: `Atari800.sv` (CONF_STR :82-224; the wires :324-334; the download block :442; `hps_io` :504; `AUDIO_L/R` :591; the `fault_config` instance :600)
- Modify: `files800.qip` (`rtl/fault_file.vhd` before the `rtl/fault_config.vhd` line)
- Modify: `sim/check_static.py` (`confstr`; the new `loadpath` check)

**Interfaces:**
- Consumes: `fault_file` (Task 2), `fault_config`'s new ports (Task 3).
- Produces, in `Atari800.sv`, all inside `` `ifdef ATARI800_FAULTS `` with constant 0 in the `else`:
  - **CONF_STR:** on page 6, after the two note lines and their `"P6-;"`: `"P6FC1,FLT,Load faults;",` then `"P6-;",`. At CONF_STR's end, after the `J` entry and `"v,90;"` and before `V` (ruling PB31: Main_MiSTer's selection loop counts an `I` entry and draws no row for it, so it must not come before a drawn row; this line first said "anywhere in the faults block"): `"I,Faults file loaded,Faults file REFUSED,Faults file: no faults,Faults file ACTIVE;",`. The order of the four texts is `INFO`'s 1 to 4.
  - **Wires:** `wire fault_file_sel = ioctl_index == 8'd1;` (else `1'b0`); `wire [223:0] ffile_faults; wire finfo_req; wire [7:0] finfo; wire faudio_mute;` (else 0).
  - **The download's route:** the block's condition becomes `if(ioctl_index[5:0] != 2 && !fault_file_sel && (ioctl_download | ioctl_upload))`. An index 1 download then takes the `else`: `ioctl_wait <= 0`, and no `dma_req`.
  - **Instances:** `fault_file fault_file(.CLK(clk_sys), .ARESET(areset), .DOWNLOAD(ioctl_download & fault_file_sel), .WR(ioctl_wr), .DATA(ioctl_dout), .FILE_FAULTS(ffile_faults), .INFO_REQ(finfo_req), .INFO(finfo));` and, on `fault_config`: `.FILE_FAULTS(ffile_faults), .XE(~menu_mode800 & (status[15:13] == 3'd1)), .AUDIO_MUTE(faudio_mute)`.
  - **`hps_io`:** `.info_req(finfo_req), .info(finfo)`.
  - **Audio (N8):** `faudio_mute` joins the two muting conditions: `(cpu_halt | areset | reset | faudio_mute)`.

- [ ] **Step 1: Check Main_MiSTer's use of index 1** before taking it. Read `support/atari8bit/atari800.cpp` and `user_io.cpp` at <https://github.com/MiSTer-devel/Main_MiSTer> (master) for every `user_io_file_tx` and `user_io_set_index` the Atari800 core receives. Expected: 0 (and `1<<6` to `3<<6`) for `boot0-3.rom`, 2 to 9 from the menu, 99 for the executable loader, and no bare 1. If 1 is in use, stop and report: no single-digit index is free.
- [ ] **Step 2: Extend the checks.**
  - **`confstr`:** the `FC1` line is inside the `ifdef`, on page 6, and is the only `F` entry with index 1 in CONF_STR; its label fits 28 columns with menu.cpp's leading space and ` *.FLT`. The `I` entry is inside the `ifdef` and has exactly four texts, none over 28 characters, none holding `,` or `;`. No other line of the file starts a string with `"I,`.
  - **`loadpath`** (new):
    - `PBI_SNOOP_DATA <= MEMORY_DATA;` is in `atari800core.vhd`.
    - In `Atari800.sv`, `fault_file_sel` is `ioctl_index == 8'd1` inside the `ifdef` and `1'b0` in the `else`.
    - The one `if` that sets `dma_req <= 1` is guarded by `!fault_file_sel`.
    - `fault_file`'s `.DOWNLOAD` is `ioctl_download & fault_file_sel`.
    - `ffile_faults` is used only by `fault_file` and `fault_config`.
    - No other line of the faults blocks names `ioctl_`, `dma_` or `SDRAM`.
    - Expected output: `loadpath: OK`.
- [ ] **Step 3: Run them and see them fail.** `python sim/check_static.py confstr loadpath`. Expected: two `FAIL` lines.
- [ ] **Step 4: Edit `Atari800.sv` and `files800.qip`** per Interfaces.
- [ ] **Step 5: Run the checks and testbenches.** `python sim/check_static.py`: six `OK` lines (`tags`, `wiring`, `confstr`, `bits`, `flt`, `loadpath`). `python sim/run.py`: four `PASS` lines.
- [ ] **Step 6: Commit.** `git add Atari800.sv files800.qip sim/check_static.py; git commit -m "faults: Load faults (FC1), the popup, the faults file kept off the DMA path, the audio mute"`

### Task 8: The gate, the builds, the design doc

**Ruling PB29 split this task in two.**
- **8a, done (commits 9c86d05, 10a5b1c and its fix round):** step 8 but for the build rows: the design's section 16 and the "Part B" paragraphs in its sections 2, 4.4 and 5 to 14, with 13.F marked as built. Also two small code changes: `check_static`'s rule that CONF_STR has one entry starting with `I`, and `ffile_faults` declared inside the `ifdef` only.
- **8b, done 2026-11-28 at 34dbaaa.** The design's 10.2 has the results. The copies were `C:\Users\you\source\q25build\partB8b-faults` and `\partB8b-base`, and the `.rbf` is `Atari800_Faults_20261128b.rbf`: the `b` because the first build has the same date. It did steps 1 to 7, then in the design: the two rows of section 10's Builds table; 10.2, rewritten from "analysis and elaboration only" to the builds' results; the "Part B" timing paragraph at the end of 5.1, with the measured paths; and 16.12, with the builds struck from "Still to do". Then step 9.

**Files:**
- Modify: `docs/faults-design.md` (section 16, "Part B: the faults file and the new faults", is 8a's; section 10's Builds table, 10.2, 5.1 and 16.12 are 8b's)

**Interfaces:**
- Consumes: Tasks 1 to 7; the design's 10.1.
- Produces: `C:\Users\you\source\q25build\faults\output_files\Atari800_Faults_<yyyyMMdd>.rbf` and its sha256; the test files of step 7.

- [ ] **Step 1: The gate. Do not build before this passes.** Read the ledger (`.superpowers/sdd/2026-11-27-atari800-faults/progress.md`) for a line recording that Mike's basic check of `Atari800_Faults_20261128.rbf` passed: the old plan's Task 8, steps 1 to 7 (the core loads; a saved fault is cleared at load; faults off, the dead test passes on both machines; the HPS paths match the official core; F9 and F10 apply a pick as ruling FR8 says). **Ruling PB32:** Mike's run of 2026-11-30 is that check for steps 1 to 3 and 5; steps 4, 6 and 7 needed the menu, which picked the wrong rows on that build, and are Task 9's steps 1a to 1c. The gate is open once the menu fix (ruling PB31) is reviewed; Task 8b's build is the first with the fixed menu.
  - If the line is there: go on.
  - If it isn't, or a step failed: stop. Report `BLOCKED: Mike's basic check of the current core hasn't passed`, with the steps still open. Part B must not be built on a core with an unknown fault. Tasks 1 to 7's commits stand.
- [ ] **Step 2: Make the two clean copies** and `sys\pll_q25.qip` in each, as the design's 10.1 steps 1 and 2 say, from this branch's HEAD. Delete the old copies first.
- [ ] **Step 3: Build both at once,** in the background: `Atari800_Faults` in `\faults`, `Atari800` in `\base` (10.1 step 3). Expected: both logs end `Quartus Prime Full Compilation was successful. 0 errors`. Nothing else heavy runs meanwhile.
- [ ] **Step 4: Compare.** From each copy's `output_files\*.fit.summary`, `*.sta.summary` and `*.map.rpt`. Pass:
  - RAM blocks 553 / 553 and block memory bits 4,810,754 in both, and the DSP counts equal: no RAM or ROM was inferred.
  - No negative slack on any clock in either build (rulings FR15, FR16).
  - `Atari800_Faults.map.rpt` has the instances `|fault_file:`, `|fault_config:` and `|fault_inject:`. `Atari800.map.rpt` has no `fault_file` and no `fault_config`.
  - `Atari800.map.rpt` has no warning 10036 for `ffile_faults` (8a took the wire out of the `else`; PB10's run had the warning).
  - The macro-off build's registers are within 0.5 % of 27,516 and its ALMs within 0.5 % of 22,354 (the 2026-11-28 macro-off build; ruling PB18): the new logic folds away.
  - Record the faults build's ALMs, registers and `clk_sys` setup and hold slack. There is no ALM limit; the fitter has room (54 % used).
  - **Whatever the slack,** run `report_timing -setup -through` on `fault1`'s cells in the faults build and record the worst paths' slack (Task 4's carry: its read faults add about two LUT levels from `ADDR`, `READ_SOURCE` and `CART_OFFSET`). The 10 worst paths of the clock alone would not show them.
  - **If a slack is negative:** list the 10 worst setup paths of that clock (`quartus_sta -t` with `report_timing -setup -npaths 10`, as the old plan's Task 7 step 2).
    - If they go through `fault1`: never register `READ_SOURCE`, `ADDR` or a select made from them, since a chip's read completes in the address's clock. Fold steps 3 to 5 of the read order into per-source registers (the keep mask, the forced value, the open mask with the bus's pair merged in), which leaves one 4:1 select and an AND/OR; and register the noise's 8-bit inversion vector from `lfsr_next(lfsr)`. The `DATA_IN` to `DATA_OUT` path itself stays combinational. Then rebuild.
    - If not: add `set_global_assignment -name SEED 2` to the copy's `Atari800_Faults.qsf`, on a line of its own, and rebuild once.
- [ ] **Step 5: Make the dated copy** and its hash: `Copy-Item output_files\Atari800_Faults.rbf ("output_files\Atari800_Faults_" + (Get-Date -Format yyyyMMdd) + ".rbf")`, then `Get-FileHash -Algorithm SHA256` on it.
- [ ] **Step 6: Check the repo is untouched.** `git status --short` in the repo shows nothing from the builds.
- [ ] **Step 7: Make the test files** for Task 9, in `C:\Users\you\source\q25build\flt\`, with `python sim/flt.py make`:

| File | Fields |
|---|---|
| `none.flt` | none |
| `overvolt.flt` | `FLAGS0=0x90 OS_FLAKY_AT=4 OS_FLAKY=1 RAM_STUCK_AT=0x0F RAM_STUCK0=8` |
| `gtia-out.flt` | `FLAGS0=0x80` |
| `antic-out.flt` | `FLAGS1=0x01` |
| `pia-out.flt` | `FLAGS0=0x10` |
| `trig3.flt` | `FLAGS1=0x04` |
| `pb0.flt` | `FLAGS1=0x08` |
| `rdy.flt` | `FLAGS1=0x02` |
| `bad-version.flt` | `overvolt.flt`'s fields with `--raw 4=2`: byte 4, the version, written as `02` (ruling PB18) |

  `python sim/flt.py show` exits 0 for each of the first eight (canonical, accepted) and 1 for the last (the core refuses it; ruling PB26).
- [ ] **Step 8 (8a did all of it but the build rows): Write section 16 of the design doc:** the `.flt` table and the reference file (from Task 1's Interfaces); how it loads, how to end it, the four popups and when each shows; the merge rule; the 130XE rule; each of N1 to N14 with its mechanism and its tap; the order of the read faults; what stays raw. Add the two build rows to section 10's table. Mark the design's 13.F as built, with `FC1` in place of `FC10`.
- [ ] **Step 9 (8b): Commit.** `git add docs/faults-design.md; git commit -m "docs: faults: Part B's builds: the Builds rows, 10.2, timing through fault1"`

### Task 9: Hardware checks (Mike's)

**Files:**
- Modify: `docs/faults-design.md` (section 16, "Results"), by the coordinator

**Interfaces:**
- Consumes: Task 8's `.rbf` and test files. The full MiSTer list, with its expected results on each output, is the fault suite's (the fault-suite design's Goal 9) and comes with Part A. These steps only prove the file's path and that each new tap acts.

The coordinator sends Mike these one block at a time and relays his results. Every check is on the screen, the words or the speaker. To end a fault: load `none.flt`, then F10.

- [ ] **Step 1:** Task 8b already put both on the MiSTer's SD card: the new core is `_faultcore/Atari800_Faults_20261128b.rbf` (the one without the `b` is the first build, with the wrong menu), and the nine `.flt` files are in `games/ATARI800/faults/`. Load the core, with the settings of the design's 11.1, 400/800, and the diag cartridge. Expected: `DEAD TEST -- PASS`, and no popup.
- [ ] **Step 1a (the menu, and a saved fault; the old plan's Task 8 step 4, ruling PB32):** First the menu itself, which was wrong on the first build (ruling PB31). On the main page, try the rows from the top down: each one opens or changes what its own text says. "Faults", the last page row, opens the Faults page, and the three reset rows under it reset. Expected: no row acts as its neighbour. Then on the Faults page set Chip to "POKEY out", Save settings, and load the core again. Expected: the Faults page shows None.
- [ ] **Step 1b (faults off, the HPS paths; the old plan's Task 8 step 6):** Boot an .atr, use "Load XEX", boot a .cas, save a flash cartridge (and PBI/HSIO if you use it). Do the same on the official Atari800 core, side by side. Expected: no difference.
- [ ] **Step 1c (warm versus cold; the old plan's Task 8 step 7):** Set Hardware & OS to 400/800, then F10. Pick "VCOUNT stuck at 0", then press F9. Expected: the dead test still passes (on a 400/800, F9 is an RNMI). Then press F10. Expected: `ANTIC BAD GTIA --  POKEY OK  PIA OK`. Then set both slots None, switch to XL/XE and press F10; pick "VCOUNT stuck at 0" again and press F9. Expected: the same ANTIC fault at once (on an XL/XE, F9 is a real reset; ruling FR8). Then both slots None, 400/800, F10.
- [ ] **Step 2 (a file loads):** Faults page, "Load faults", `gtia-out.flt`. Expected: the dead test still runs untouched. A "Faults file loaded" popup may or may not show: Main_MiSTer usually drops it because the OSD is open (ruling PB22), so its absence is not a failure. Press F10. Expected: a popup, "Faults file ACTIVE"; then a black picture and no speaker tick; the words are still spoken.
- [ ] **Step 3 (visible at every reset):** Press F10 again. Expected: the popup again.
- [ ] **Step 4 (remembered, no interaction):** Load the core again from the MiSTer's menu and press nothing. Expected: the popup, and the black picture, from the first boot. The Faults page reads None for both slots.
- [ ] **Step 5 (a wrong file):** "Load faults", `bad-version.flt`. Expected before F10: the picture stays black, because the earlier `gtia-out.flt`'s faults act until the next reset. Then F10. Expected: "Faults file REFUSED", and the dead test passes with a normal picture.
- [ ] **Step 6 (ending it):** "Load faults", `none.flt`, F10. Expected: no popup at the reset; `DEAD TEST -- PASS`. Then "Load faults", press Backspace in the file list, and load the core again. Expected: no popup.
- [ ] **Step 7 (the file and the menu together; ruling PB15):** on a 400/800: `pia-out.flt`, and on the Faults page Chip "VCOUNT stuck at 0"; F10. Expected: the popup; then `DEAD TEST -- FAULT` with both faults, `ANTIC BAD` (the menu's) and `PIA BAD` (the file's), and `GTIA --` and `POKEY OK` beside them. On the MiSTer that is the screen's chip row; where a serial lead is connected, serial gives the same lines every round. One of the two `BAD`s missing is a failure. Not a core failure, and not to be recorded as one (ruling PB30, the simulator's run of `--nopia --vcountstuck 0`): `RAM: ZERO PAGE BAD` and the `OS $D800`, `$E000` and `$F000` lines reading `UNKNOWN` are a known gap of today's dead test, which reads its results from the PIA's store before it has proved the PIA (its phase 1 closes that); and the screen's list may be garbled, because with VCOUNT stuck ANTIC draws the ROM's phrase table. Then Chip None, `none.flt`, F10.
- [ ] **Step 8 (each new tap, one file at a time, F10 after each; write down the three outputs):**
  - `antic-out.flt`, 400/800: a black picture; the round goes on (the words or tones still come).
  - `rdy.flt`, 400/800: the machine stops at its first WSYNC write. F10 with `none.flt` brings it back.
  - `pia-out.flt`, XL/XE: the OS starts and goes on to the cartridge, and the dead test shows `PIA BAD` and `DEAD TEST -- FAULT`; its bank rows may be wrong. Why: a PIA held in reset leaves PORTB at $FF, so the OS ROM stays in and BASIC out (the design's 5.3; the fault suite's branch 4a). A dark screen with no dead test is a failure, and it would change the foreword's PIA row. As in step 7 (ruling PB30), `RAM: ZERO PAGE BAD` and the `OS $D800`, `$E000` and `$F000` lines reading `UNKNOWN` are the dead test's known gap, not a core failure: don't record them as one.
  - `trig3.flt`, XL/XE: the cartridge isn't started; the OS's own screen comes up.
  - `pb0.flt`, XL/XE: silent on all three outputs: no dead-test picture, no words, no speaker. Why: with PB0 low the MMU switches the OS ROM out, so the reset vector reads RAM and the OS never reaches the cartridge (the fault suite's branch 0b, N5). Any dead-test screen or sound is a failure. First look for the colour only: the research note says an XL/XE's screen stays reddish-brown when the OS never ran; record the colour seen, since nothing in the core's design fixes it.
  - (The N13 bullet, the 130XE's floating bus, moved to Part A's checklist: ruling PB15.)
- [ ] **Step 9 (the HPS paths with a file active):** with `overvolt.flt` loaded: boot an .atr, "Load XEX", and load a cartridge. Expected: each loads as far as the faulted machine can run it, the MiSTer's menu stays usable, and after `none.flt` and F10 all three work as on the official core.
- [ ] **Step 10 (coordinator):** record each step in section 16's "Results": as expected, or what Mike saw. A difference from the simulator is a question for the manuals (the design's 11.4). Commit: `git add docs/faults-design.md; git commit -m "docs: faults: Part B hardware results"`
