# Fault core, part 1: the inputs (report, 2026-12-19)

Mike (2026-12-19): "all faults added", in two parts, each its own build
and MiSTer test. Part 1 is the inputs and what the diag's three-ways work
needs, from the diag repo's fault scout
(`docs/superpowers/specs/2026-12-19-fault-core-scout.md`). The design is
`docs/faults-design.md` section 17; the user's guide `docs/FAULTS-MENU.md`.

Commits on `faults` (local, not pushed):

- `0109bfe` docs: paths after the move under source (the reorg's pending
  edits, committed apart)
- `7b55949` the input taps (.flt version 2); ANTIC and GTIA not there on
  the menu
- `0839080` the worn sticks' ms count runs free; `F_WORN_TIME` n gives 2^n
  ms (the fix for Quartus's internal error, below)
- the docs, samples and this report (the commit after `0839080`)

## 1. What was added

**Input taps** in `fault_inject.vhd`, each on the line into its chip, the
chip untouched and answering (its probes pass; only the line changes):

| Scout | Fault | `.flt` v2 field | Line (pin) |
|---|---|---|---|
| IN1 | a key held, any KBCODE | `KEY_HELD` = $80 + KBCODE | POKEY KR1 (25): '0' while `not KEYBOARD_SCAN` = the code |
| IN2 | SHIFT, CONTROL, BREAK held | `KEY_KR2` bits 0, 1, 2 | POKEY KR2 (16): '0' in scan groups "10", "11", "00" |
| IN3 | the keyboard dead, POKEY answering | `KEY_KR2` bit 3 | KR1, KR2 '1' always (beats held) |
| IN4 | START, SELECT, OPTION held | `GTIA_IN` bits 0, 1, 2 | GTIA S0-S2 (12-14): `CONSOL_IN` '1' |
| IN5 | the console keys dead, GTIA answering | `GTIA_IN` bit 3 | `CONSOL_IN(2:0)` '0' always (beats held) |
| IN6, IN7 | fire 1, fire 2 held | `GTIA_IN` bits 4, 5 | GTIA T0, T1 (8, 9): '0' |
| IN9, IN10 | each direction of stick 1 and stick 2 held | `STICK_HELD` bit 0-7 | PIA PA0-PA7 (2-9): '0' |
| IN11, IN12 | a worn stick (1 or 2, any lines) | `STICK_WORN` bits, `WORN_TIME` n | PA line '1' (open) while its random level is '1': a new level every 2^n ms (1-128 ms) of machine time, from an LFSR of its own reset to the seed at each reset, so a run repeats |

Wiring (`atari800core.vhd`): pokeym `KEYBOARD_SCAN => KEYBOARD_SCAN_INT`,
`KEYBOARD_RESPONSE => KEYBOARD_RESPONSE_F` (+ `KEYBOARD_SCAN <=
KEYBOARD_SCAN_INT;`); pia1 `PORTA_IN => PORTA_IN_F`; gtia1 `CONSOL_IN =>
CONSOL_IN_F`, `TRIG => GTIA_TRIG_F`. `fault1` has 45 ports (9 new) and a
second generic, `CYCLES_PER_MS` (1790).

**The menu:** Chip codes 24 "ANTIC not there" and 25 "GTIA not there"
(`B_ANTIC_OUT`, `B_GTIA_OUT`), appended so every older code and saved
setting keeps its number; 26-31 spare; the F mask (Empty reads) follows.

**The vector** is 320 bits (40 bytes), the whole `.flt` body, at every
step (`fault_vec`, `FAULT_CONFIG` on three wrappers, `fault_cfg`,
`ffile_faults`, the whole-core bench).

## 2. The .flt version 2 layout

48 bytes as before; header version 1 or 2; body byte idx = file offset
8 + idx. Bytes 0-27 as version 1 (design 16.2). Version 2:

| Offset | idx | Field | May set | Meaning |
|---|---|---|---|---|
| 36 | 28 | `STICK_HELD` | FF | PORTA lines held: 0-3 stick 1 up, down, left, right; 4-7 stick 2 |
| 37 | 29 | `STICK_WORN` | FF | those lines' contacts worn |
| 38 | 30 | `GTIA_IN` | 3F | 0 START, 1 SELECT, 2 OPTION held; 3 console keys dead; 4 fire 1, 5 fire 2 held |
| 39 | 31 | `KEY_HELD` | BF | bit 7 on, 5:0 the KBCODE |
| 40 | 32 | `KEY_KR2` | 0F | 0 SHIFT, 1 CONTROL, 2 BREAK held; 3 the keyboard dead |
| 41 | 33 | reserved | 00 | part 2 (inputs from N s) |
| 42 | 34 | `WORN_TIME` | 07 | n: a worn level lasts 2^n ms. Value only |
| 43-47 | 35-39 | reserved | 00 | part 2 |

- The core reads versions 1 and 2; a version-1 file's bytes 28-39 must be
  0. Cores built before 2026-12-19 refuse every version-2 file.
- `flt.py` writes version 1 unless a byte 28-39 is set, so the older nine
  samples are byte for byte unchanged and every core reads them.
- `bad-version.flt` is now version 3 (2 is a version). **The copy on the
  SD card (version 2) loads on this core as `overvolt.flt`: replace it.**
- The scout's layout is kept: 33 = inputs from N s, 35 chip-out late, 36
  POKEY's parts, 37/38 VCOUNT bits, 39 the PIA misread, FLAGS1 bit 7 the
  slow OS bit (part 2). The scout's "34 stretch ms" became 2^n ms (below).

## 3. The sample files (`faults/`)

Inputs (version 2): `held-key-space`, `held-shift`, `held-control`,
`held-break`, `keyboard-dead`, `held-start`, `held-select`,
`held-option`, `console-dead`, `held-fire1`, `held-fire2`,
`held-stick1-up`, `-down`, `-left`, `-right`, `held-stick2-up`, `-down`,
`-left`, `-right`, `worn-stick1` (`STICK_WORN` $0F, 16 ms),
`worn-stick2` ($F0), `worn-stick1-up-held` (up held through a worn
contact: comes and goes by itself).

Chip-out pairs the scout keeps (version 1): `pokey-pia-out` (FLAGS0 $11),
`pokey-gtia-out` ($81), `gtia-pia-out` ($90), `antic-pokey-out`,
`antic-gtia-out`, `antic-pia-out` (FLAGS1 $01 with FLAGS0 $01, $80,
$10). And `bad-version.flt` made again (`--raw 4=3`). Every file passes
`flt.py show` (exit 0; `bad-version` exit 1, refused).

## 4. GHDL evidence (RED, then GREEN)

Each fault's case ran RED before its logic (first assertion shown), GREEN
after; `python sim/run.py`: all four benches PASS.

| Case | RED (before its logic) |
|---|---|
| `vec_kat` (menu 24, 25) | `menu_to_wide(chip 24) = $00..00, expected ..0100` |
| `in_key_held` | `KBD_SCAN 111111, KBD_IN 01: expected KBD_OUT 00, saw 01` |
| `in_kr2_held` | `KBD_SCAN 100000, KBD_IN 10: expected KBD_OUT 00, saw 10` |
| `in_kbd_dead` | `KBD_SCAN 000000, KBD_IN 00: expected KBD_OUT 11, saw 00` |
| `in_console` | `F_GTIA_IN 1, CONSOL_IN 0000: expected 0001, saw 0000` |
| `in_trig` | `F_GTIA_IN 16, TRIG_IN 0001: expected 0000, saw 0001` |
| `in_stick_held` | `PA0 held, STICK_IN $FF: saw $FF` |
| `in_stick_worn` | `STICK_IN $00 with the worn LFSR at $ACE1F00D: expected STICK_OUT $0D, saw $00` |
| `tb_fault_file` (v2 reader) | on the old reader: `accept_ref: the popup's INFO $02, expected $01` |

(`in_kr2_held`, `in_kbd_dead` and `in_trig` went GREEN in the same step
as their neighbours; their RED is from reverting that one tap alone.)

Mutants, a tap wired to the wrong bit, each FAIL:

- the console keys' held flags one bit up: `in_console: F_GTIA_IN 1,
  CONSOL_IN 0000: expected 0001, saw 0000`;
- stick 2's flags on stick 1's lines: `in_stick_held: PA0 held, STICK_IN
  $FF: saw $EF`;
- SHIFT in CONTROL's scan group: `in_kr2_held: KBD_SCAN 100000, KBD_IN 10:
  expected KBD_OUT 00, saw 10`;
- (static) pia1 fed the raw sticks: `wiring: FAIL ... PORTA_IN: a use not
  in USES: pia1 PORTA_IN => porta_in`.

Also: `identity` checks the four new taps on random inputs with no fault;
every input case runs the other taps on random inputs and the older seven
output taps at both levels; `in_stick_worn` matches a model clock for
clock from two resets (2^2, 2^1, 2^0 and 2^7 ms). `check_static.py`: all
seven OK (`wiring: 34 signals, 77 uses, fault1 45 ports`; `flt: 40 bytes,
31 fields, 6 reserved`; `menumap: 94 rows`). `flt.py --selftest` OK. The
whole core analyses and elaborates in GHDL (`run_core.py build --tops
atari800top tb_core`; a width-mismatch mutant there fails), and
`sim/core/test_core_py` passes.

## 5. The build

Quartus Prime Lite **25.1std.0 Build 1129** (the 10.1 flow: a clean
`git archive` copy, `sys/pll_q25.qip` copied from `pll_q17.qip` there
only). Quartus 17.0.2 can't build here: its `quartus_map.exe` is still
missing (design 10.1).

**The first build failed, and was fixed** (`7b55949`). The faults revision
synthesised, but the macro-off `Atari800` revision's synthesis stopped
with `Internal Error: Sub-system: OPT, File: opt_arm_carry.cpp, Line: 500,
!sutil_op_has_some_fanout (adder)`; its parent commit `0109bfe`
synthesised (same copy method). The worn timer's countdown, loaded from
the fault field, folds to a constant there (`FAULTS` = 0) and left the
optimiser an adder with no fanout. `0839080` makes the ms count run free
(as the seconds counter, never loaded from `FAULTS`) and the stretch 2^n
ms. The partial faults build of `7b55949` was stopped in its fitter.

**At `0839080`:**

- **The macro-off revision** (`quartus_map Atari800`, in
  `q25build\part1b-base`, beside the repo, 7 min 47 s): successful,
  0 errors. Against its parent `0109bfe` (`part1-base-prev`): total
  registers 26,921 and 26,921, dedicated 26,915 and 26,915, block memory
  bits 4,810,754 both, DSPs 77 both; combinational ALUTs 34,746 against
  34,795 (-49, 0.14 %) and the ALM estimate 23,071 against 23,086: noise.
  `fault_inject` has no row in either entity table: it folds away, and the
  base core is unchanged.
- **The faults revision** (`quartus_sh --flow compile Atari800_Faults`, in
  `q25build\part1b-faults`, log
  `q25build\build-part1b-faults.log`): `Full Compilation was successful.
  0 errors, 34 warnings` (as Part B's), 1 h 0 min (synthesis 7:50, fitter
  50:06, the 7-minute macro-off synthesis beside it at first).

| | Part 1 (`0839080`) | Part B (`34dbaaa`) | difference |
|---|---|---|---|
| ALMs | 23,299 / 41,910 (56 %) | 23,183 (55 %) | +116 |
| Registers | 28,583 | 28,538 | +45 |
| Block memory bits | 4,810,754 | 4,810,754 | 0 |
| RAM blocks | 553 / 553 | 553 / 553 | 0 |
| DSPs | 72 | 72 | 0 |
| Negative slack, any clock | none | none | |
| Smallest slack, any clock | 0.207 ns (HDMI setup) | 0.192 ns | |
| `clk_sys` setup / hold | 4.886 / 0.242 ns | 4.831 / 0.240 ns | +0.055 / +0.002 |
| `fault_inject` ALMs / regs (fitter) | 305.2 / 369 | 239.8 / 277 | +65 / +92 |
| `fault_file` | 157.0 / 305 | 133.0 / 321 | +24 / -16 (masked staging) |
| `fault_config` | 112.6 / 275 | 110.2 / 261 | +2 / +14 |

`cmp-timing.tcl` and `fault1-timing.tcl`, the scripts of Part B's builds
(`q25build\sta-part1b-*.log`; report files in the build copy): the
`clk_sys` worst paths are upstream's SDRAM hand-offs (4.886 ns, none
through `fault1`); worst through any of `fault1`'s 3,946 pins 5.563 ns
(GTIA's colour through the blanking to `articolor`, 4.967 before); from a
`fault1` register 5.745 ns; to one 10.655 ns; hold through `fault1`
0.418 ns. `clk_sys` to `clk_sys` worst 7.956 ns (7.349 before), not
through `fault1`. No inferred memory in the fault blocks (0 memory bits
each). Timing closes.

**The `.rbf`:**
`q25build\part1b-faults\output_files\Atari800_Faults.rbf` (the build folder beside the repo),
4,199,704 bytes, md5 `fe7dc4cb3239e13927ef6e46adc5681c`, sha256
`84716fc2ced737ed4de57e2b34b47d891e4207d7cbe708cd6ab472f6a63a094b`; the
same bytes beside it as `Atari800_Faults_20261219.rbf`. Its version string
is `faults 261219`. Not copied to the MiSTer.

## 6. Mike's MiSTer test list (part 1)

**The Expect column is v0.16.28's; it will be re-checked against the
three-ways build before Mike tests.**

**Setup.** Copy the `.rbf` (section 5) to `_faultcore/` as
`Atari800_Faults_20261219.rbf`. Copy every `faults/*.flt` to
`games/ATARI800/faults/`, from the repo's `faults/` only. **`bad-version.flt`
must be overwritten:** the new one has the same name and size (48 bytes),
byte 4 = 03; the old one on the SD card (byte 4 = 02, version 2) now loads
as `overvolt.flt`. Step 3 tells them apart. The cartridge:
`diag-cart-8mbit-v0.16.28.car`. Settings as `FAULTS-MENU.md` "Before you
start" (genuine OS, 1x, PokeyMax Off/Mono, VBXE off); a gamepad mapped as
joystick 1 and one as joystick 2 (or one, moved between them). Run the
inputs on one machine (400/800 48K is enough); the pairs on both buses
(400/800 48K, XL/XE 64K). Between two files: `none.flt`, F10.

Expect, at every F10 with a file loaded: the popup "Faults file ACTIVE".
"First look" = neither a simulator nor a reading of the diag's code has
confirmed it: write down what you see. A row's other parts are from the
diag's input code (`spkbank2.asm` `s2_hd`, `main.asm` `rd_in`,
`common/insamp.asm`, `common.asm` `ntpart`, `t_joy.asm`, `speak.asm`) and
its user guide.

| # | Do | What the diag v0.16.28 should show |
|---|---|---|
| 1 | Faults None, `none.flt`, F10 | `DEAD TEST -- PASS`; in the tests every key (test 2), START, SELECT, OPTION (test 3), fire and both sticks (test 4) work: the taps are wires with no fault |
| 2 | `pia-out.flt` (version 1), F10 | as before (ACTIVE; PIA out): the core still reads version 1 |
| 3 | `bad-version.flt` (the new one), F10 | "Faults file REFUSED"; the dead test passes: the new file (version 3). "Faults file ACTIVE" with the over-voltage picture (bank 1 bad, PIA and GTIA out, `MANY FAULTS`, no go) = the old version-2 file is still on the SD card: not a core fault; overwrite it from the repo's `faults/`, then `none.flt`, F10 |
| 4 | Chip "ANTIC not there", F10 | as `antic-out.flt`: black picture; the round's words or tones go on |
| 5 | Chip "GTIA not there", F10; then Chip None, F10 | as `gtia-out.flt`: black, no speaker ticks; XL/XE 64K: "G T I A bad" spoken. None: back to normal |
| 6 | `held-key-space.flt` | dead test: orange border, three pews; row 13 `HELD: KEY`; row 22 `START=GO ON ...`; keys don't go on, START does (or the pass goes on by itself). The held key stops each spoken word as it starts (the guide): a round with a fault speaks nothing, its beeps and screen as usual; a mute round is not a core fault. Tests: row 21 `HELD: KEY`, keys ignored, START/SELECT/OPTION and the stick answer. Test 2 still runs (`ntpart`: a held key leaves it on) and should find SPACE stuck at its start (item 1): first look |
| 7 | `held-shift.flt`, then `held-control.flt` | no warning, no `HELD:` (alone they are no key press: SKSTAT bit 2 stays up). SHIFT: keys go on and the suite ignores SHIFT (KBCODE and $3F), but in the dead test a key no longer cuts a spoken word (that stop takes SKSTAT exactly $FB, a key without SHIFT): first look; test 2 shows SHIFT: first look. CONTROL: the Atari can't see CONTROL alone (the guide; no SKSTAT bit), so hands off nothing shows anywhere. Every key pressed lights with CONTROL in test 2, and `-` `=` `+` `*` come as the arrows, so their plain keys can't be had and test 2's count may not reach 0: first look |
| 8 | `held-break.flt` | no warning; test 2 shows BREAK (first look: held or pressed once) |
| 9 | `keyboard-dead.flt` | POKEY passes; no key ever acts; START/fire go on. Test 2 runs (POKEY answers), sees no key, ends on a console key or fire (the guide), and fails item 2, the keys not pressed (its header): first look |
| 10 | `held-start.flt` | dead test: the warning, `HELD: START`, `KEY=GO ON ...`; tests: `HELD: START`, console keys and fire ignored, keys and stick answer. Test 3 still runs (`ntpart`: a held console key leaves it on); what it shows for START: first look |
| 11 | `held-select.flt` | dead test: not sampled there (first look: probably nothing; note any replayed tones); tests: `HELD: SELECT`, console keys and fire ignored |
| 12 | `held-option.flt` | dead test: first look, the screen may stay dark (OPTION = screen off while held; not sampled), words still come; tests: `HELD: OPTION`, picture back |
| 13 | `console-dead.flt` | GTIA passes; START/SELECT/OPTION never act; a key or fire goes on. Test 3 (the guide): none of the three is seen; any other key or fire goes on and the three are marked failed; its speaker question is answered by Y or N. The screen's detail: first look |
| 14 | `held-fire1.flt`, then `held-fire2.flt` | dead test `HELD: FIRE` (both triggers read), `KEY=GO ON ...`; tests: row 21 `HELD: FIRE` is the evidence, and the console keys and fire are ignored from then on. Test 4 reads fire only while that group is trusted (`t_joy.asm` `jread`, INOK bit 1), so it probably shows no fire at all, and START doesn't end it (a key does): first look. No fire in test 4 is not a core fault |
| 15 | `held-stick1-up/down/left/right.flt` (four) | dead test `HELD: STICK`; tests `HELD: STICK`, sticks ignored as controls; test 4 still runs (a held stick leaves the PIA proved, `ntpart`) and finds the direction active at its start: stuck, port 1's item |
| 16 | `held-stick2-up/down/left/right.flt` (four) | dead test: no warning (stick 1 only); tests `HELD: STICK`; test 4 finds stick 2's direction stuck (port 2's item) |
| 17 | `worn-stick1.flt`, then `worn-stick2.flt` | hands off: nothing. Hold a direction: it flickers in test 4 (open about half the time, a new level each 16 ms) |
| 18 | `worn-stick1-up-held.flt` | first look: up comes and goes by itself; dead test `HELD: STICK` in about half the rounds; the tests' 2-s sample mostly misses it, then up acts by itself (menu up, flash); test 4 shows up flickering. F10 twice: the same flicker from each reset |
| 19 | `pokey-pia-out.flt` (both buses) | first look: `POKEY BAD: BEEPS ON THE SPEAKER`, the code on the speaker, the POKEY-out loop; note any `PIA BAD` and whether anything goes on |
| 20 | `pokey-gtia-out.flt` | black and silent; the MiSTer's menu still works (nothing else to see) |
| 21 | `gtia-pia-out.flt` | first look: black; POKEY's words; XL/XE 64K "P I A bad" about 40 s |
| 22 | `antic-pokey-out.flt` | first look: black; the code on the speaker |
| 23 | `antic-gtia-out.flt` | first look: black; POKEY's words or tones each round |
| 24 | `antic-pia-out.flt` | first look: black; words and speaker; XL/XE 64K "P I A bad" about 40 s |

At v0.16.28 a pair may end in a loop without reaching the tests: the
diag's three-ways plan (Task 2c) is what makes every pair go on. That is
not a core failure. A core failure is: no ACTIVE popup with a file in
force, a fault that shows nothing at all where a row says it should, or
step 1 not passing.

## 7. Concerns

- **Quartus 17.0.2 can't build here:** its `quartus_map.exe` is still
  missing (quarantined by an antivirus, design 10.1); the build used 25.1 as
  every earlier fault build did (`q25build` logs).
- **Two deviations from the scout:** the stretch is 2^n ms, and the worn
  stick never presses by itself (both below).
- **Quartus 25.1 internal error, fixed by design:** the first build
  (`7b55949`) synthesised the faults revision but crashed synthesising the
  macro-off `Atari800` revision (`opt_arm_carry.cpp:500`, an adder with no
  fanout); its parent synthesised. The worn timer's countdown loaded from
  the field folded to a constant there. `0839080` makes the ms count run
  free (as the seconds counter), and the stretch is 2^n ms (n 0-7), not
  the scout's n ms.
- **The worn stick never presses by itself: a second deviation from the
  scout.** The scout's IN11 has a direction come and go "with or without a
  hand on it" (`PORTA_IN and not (worn and random)`: random presses with
  hands off). The core only opens a pressed line; "by itself" needs
  `STICK_HELD` on the same line (`worn-stick1-up-held.flt`). It is
  reachable and documented (design 17.1), so no RTL change; but the
  scout (its IN11 rule and byte 34's "stretch ms") must be corrected in the
  diag repo before sim.py's `--joybounce` and part 2's slow OS bit (O5, the
  same byte) are written: sim.py must take 2^n ms and "held + worn", or the
  two won't compare.
- **Every input fault counts as a fault** (ruling PB16): the core's own
  empty reads then follow "Like hardware", as with every sample.
- The worn stick's pattern repeats from each reset that raises `areset`
  (F10; F9 on an XL/XE), not across a 400/800's F9.
- The v0.16.28 expectations for SELECT, OPTION, BREAK, the worn up and the
  pairs are first looks; the rest follow the diag's input code
  (`spkbank2.asm` `s2_hd`, `main.asm` `rd_in`, `common/insamp.asm`).

## 8. Fix round 1 (the review, `2026-12-19-fault-core-part1-review.md`)

Docs only: the review approved the RTL, the benches, the samples and the
`.rbf` of `0839080`, which stands (no rebuild).

- **I1 (step 7):** CONTROL alone shows nothing anywhere (the diag's guide:
  the Atari can't see CONTROL on its own; SKSTAT has no CONTROL bit); with
  it held every key lights with CONTROL and `-` `=` `+` `*` come as
  arrows, so test 2's count may not reach 0 (first look). SHIFT: keys go
  on and the suite ignores SHIFT, but the dead test's word stop takes
  SKSTAT exactly $FB (`speak.asm`), so a key no longer cuts a spoken word
  (first look); test 2's SHIFT is a first look. Report and guide.
- **I2 (steps 14, 10, 6):** test 4 reads fire only while INOK bit 1 is set
  (`t_joy.asm` `jread`), and the boot's sample clears it for a held fire:
  row 21 `HELD: FIRE` is the evidence, test 4 probably shows no fire and
  a key ends it (first look; not a core fault). Steps 6 and 10: tests 2 and
  3 still run with a held key or console key (`common.asm` `ntpart`); what
  they show is a first look. Steps 15, 16 now say what `ntpart` and
  `t_joy.asm` give: test 4 runs and finds the direction stuck at its start.
- **M1:** the worn stick never presses by itself, named as the second
  deviation beside 2^n ms (design 17.1, concerns above), with the note
  that the scout and sim.py's `--joybounce` must follow both.
- **M2:** the report's three local build paths are relative now
  (`q25build\...`, the build folder beside the repo).
- **M3:** a note in design 17.1 (a port A bit driven 0 as an output reads
  a random 1 with `STICK_WORN` set; the diag never drives port A): docs,
  not the RTL comment, as the round is docs only.
- **M4:** `q25build\flt\bad-version.flt` (outside the repo, byte 4 = 02,
  version 2) moved to the Recycle Bin. The test list's setup and step 3 say
  how to tell the files apart: overwrite from the repo's `faults/` (byte 4
  = 03); REFUSED = the new file, ACTIVE with the over-voltage picture = the
  old one still on the SD card. The guide's `bad-version.flt` entry too.
- **M5 (step 6):** a held key stops each spoken word as it starts (the
  guide), so a round with a fault speaks nothing: not a core fault.
- **M6 (steps 9, 13):** traced from the guide and the tests' headers
  (test 2 ends on a console key or fire and fails its keys-not-pressed
  item; test 3 takes any key or fire with the three marked failed, Y/N for
  its question), the screens' detail marked first looks.
- The list now opens with "The Expect column is v0.16.28's; it will be
  re-checked against the three-ways build before Mike tests", and "first
  look" means neither a simulator nor a reading of the diag's code has
  confirmed it. The guide's inputs table says the same.
