# A8 MiSTer Fault Test Core (Atari800_Faults)

Atari800_Faults is a fault-injection build of the
[MiSTer Atari800 core](https://github.com/MiSTer-devel/Atari800_MiSTer).
It makes the emulated Atari act like a sick machine: a stuck RAM bit, a
missing OS chip, a dead POKEY, a PIA, GTIA or ANTIC that isn't there, a
flaky cartridge byte, and more. You pick the faults in the MiSTer's menu
(the OSD) or load them from a small faults file.

It was built to test the dead test of the
[A8 Atari Diag Suite](https://github.com/grimmaceil/A8-Atari-Diag-Suite-and-Dead-Test)
without pulling chips out of real machines. The dead test runs on the
core's own CPU, ANTIC, GTIA, POKEY and PIA, cycle by cycle, so it is a
second opinion beside the diag suite's Python simulator. The core's chips
are still models (Mark Watson's VHDL), not the hardware: where the two
disagree, a real machine or the Altirra Hardware Reference Manual decides.

With no fault picked and no faults file loaded, it behaves as the normal
Atari800 core. It is a separate core with its own name, so it sits beside
your normal Atari800 core and doesn't replace it.

## Disclaimer

- **No warranty.** The core, the faults files, the tools and the
  documentation are provided as is, with no warranty of any kind,
  express or implied.
- **Use at your own risk.** The authors are not responsible for any
  damage or loss, to hardware, SD cards, data or anything else.
- **The faults are simulated inside the FPGA only,** but they
  deliberately make the emulated machine misbehave. A misbehaving machine
  can write wrong data to the disk and cartridge images it has mounted,
  and, with SIO on User I/O, send wrong commands to real devices. Use
  copies of your images.
- **The A8 Atari Diag Suite** that this core tests runs on real Atari
  hardware. Running it there is at your own risk too.
- **Trademarks.** Atari is a trademark of its owners. This project is not
  affiliated with or endorsed by them.

This repository is a fork of MiSTer-devel/Atari800_MiSTer. Branch `main`
holds the fault work on top of upstream commit 87b8f40. The upstream
README follows below, under "Upstream README".

## Install

1. Copy `releases/Atari800_Faults_v0.10.rbf` to the SD card's
   `_Computer` folder, or any folder whose name starts with `_` (for
   example `_faultcore`). Its sha256 starts `67c82886`.
2. Copy the faults files from `faults/` to `games/ATARI800/`, or a folder
   inside it such as `games/ATARI800/faults/`. "Load faults" opens its
   file browser in `games/ATARI800`.
3. For the diag suite's dead test, use genuine Atari OS ROMs (they are
   not included here). The core's built-in default is the Altirra OS, and
   the dead test names chips by their checksum, so it reports a
   replacement OS as unknown. The core runs the OS loaded last in the
   OSD: Hardware & OS, "OS 16K" for an XL/XE and "OS 10K (400/800)" for a
   400/800, which the MiSTer loads again at every core load. With "Use
   bootX.rom" Enabled, a `boot0.rom` (XL/XE, 16K) or `boot2.rom`
   (400/800 OS-B, 10K) in the core's home folder (`games/ATARI800`, on a
   USB drive or network share first if one has it) is loaded after it at
   every core load and takes its place; one in any other folder is never
   read. With no fault, the dead test's OS row names the OS that runs.

The fault core shares `games/ATARI800` and the OSD's remembered loads
with the normal core, so the two use the same OS ROMs. It keeps its own
settings file (`ATARI800_v90.CFG`), so it starts on default settings: set
the machine, RAM and video once and use "Save settings".

The OSD's title still reads `ATARI800`: Main_MiSTer gives disk, cartridge,
tape and .xex support only to a core with that name. The help line and
the About page say `ATARI800 v260823 faults v0.10`: upstream's release this
fork is based on, then the fork's own version.

What each version added: v0.5 the Incognito board; v0.6 faults in a RAM
expansion's banks and on the MMU's lines; v0.7 the Incognito's extra RAM on
from the start; v0.8 "Exp" before a RAM expansion's faults; v0.9 ten more RAM
boards and Exp RAM Weak Power; v0.10 one RAM line a machine. The older builds
stay in `releases/`.

## The Faults page

**The full guide to the page, the faults files and the sample files,
with what the dead test should show for each fault, is
[`docs/FAULTS-MENU.md`](docs/FAULTS-MENU.md).**

The last page in the main menu is "Faults". Its options:

| Option | Values |
|---|---|
| Load faults | a `.flt` faults file (see below) |
| RAM fault | None, Bit stuck at 0, Bit stuck at 1, Bank missing |
| RAM bank | All, 1 $0000-$3FFF, 2 $4000-$7FFF, 3 $8000-$BFFF, 4 $C000-$FFFF; from v0.6 Exp One Bank, Exp All Banks (the banks of a RAM expansion: RAM XL 128K and up, 4MB(Axlon), the Incognito) |
| Chip | None; OS $D800, $E000 or $F000 chip out; OS $C000, $D800, $E000 or $F000 bit flaky; POKEY out; POKEY RANDOM+T1 dead; POKEY timer 4 dead; PIA DDRs read FF; PIA out; PIA A0 pin at 0 or 1; PIA A1 pin at 0 or 1; GTIA collisions dead; VCOUNT stuck at 0; VCOUNT stuck at 200; VCOUNT tops at 128; Cart byte varies; PIA A1 at 0 or 1 from 30s; ANTIC not there; GTIA not there; from v0.6 the MMU's six: Exp Bank Select Stuck; Exp Bank Window Open; Exp ANTIC Bank Stuck; OS stays in; BASIC stays in; Self-test stays in |
| Exp RAM Weak Power | Off, On (v0.9): 1 in 2^18 reads of the added RAM has one wrong bit |
| Chip2 | a second chip fault: the same list as Chip (from the build of 2026-12-24; "Chip 2" before v0.8) |
| Data bit | D0 to D7: the stuck RAM bit, and the flaky OS bit |
| Empty reads | what a read of nothing returns: Like hardware, Last bus byte, $FF, Random |

- **"Exp" marks a fault of a RAM expansion** (from v0.8): its banks, or the
  logic that selects them. Every other fault is the machine's own.
- The menu can have one RAM fault and two chip faults at a time: Chip and
  Chip2 both apply. This core has no PokeyMax PSG options: the RAM lines
  use their place in the settings.
  "RAM bank", "Data bit" and "Empty reads" show only when a pick uses
  them.
- **A pick takes effect at the next cold reset (F10).** On an XL/XE the
  warm reset (F9) applies it too, since F9 resets the whole machine
  there. Mounting a cartridge is a cold reset too, with the core's
  default "On cart (u)mount: PwrReset".
- **A pick saved with "Save settings" is cleared when the core loads,** so
  the core always starts healthy from the menu. A faults file is the way
  to have faults from the first boot.
- To end a menu fault: set RAM fault, Chip and Chip2 to None and press
  F10.

**RAM expansions.** The machine's one RAM line on the Hardware & OS page, RAM
XL or RAM 800, lists every size and board, by size (v0.10), with the popular
boards the normal core lacks: 256K(Rambo), 256K(Newell), 576K(Hias) and
4MB(Newell) on an XL/XE; 64K(Claus), 64K(Mosaic), 128K, 256K and 1MB(Axlon)
and 256K(Byrd) on a 400/800. **Coming from an older test core, pick the RAM
once more and save:** the lines have a new place in the settings file.
Every one of them ran on a MiSTer with the diag v0.16.41 (2026-12-31): named,
its size right, the short and the long RAM test passed.
[`docs/FAULTS-MENU.md`](docs/FAULTS-MENU.md#every-ram-expansion) has every
setting: the real boards it stands for, its banks, and which faults act.

## Faults files (.flt)

A faults file is 48 bytes and can set any number of faults at once,
including many the menu doesn't have:

- several RAM bits stuck at once (a 4-bit-wide DRAM chip), in chosen banks;
- RAM bits that turn flaky some seconds after a reset (a chip that fails warm);
- data bits stuck on every OS ROM read, every cartridge read, or every read;
- a cartridge data line open, or one cartridge byte that varies;
- the cartridge not seen (TRIG3 low, XL/XE);
- PORTB bit 0 held low, so the OS ROM is switched out (XL/XE);
- GTIA not there, ANTIC not there;
- POKEY's serial out dead, the sound output dead, the video output dead;
- supply noise: a random bit flips now and then on any read;
- RDY held low after the first WSYNC write, so the CPU stops;
- the inputs, with their chips answering (file version 2, from
  2026-12-19): a key, SHIFT, CONTROL or BREAK held, the keyboard dead;
  START, SELECT or OPTION held, the console keys dead; fire 1 or 2 held;
  any direction of stick 1 or 2 held; a worn stick;
- from v0.6: a RAM expansion's banks with stuck bits or missing, together
  with the main banks'; several of the MMU's port B lines held at once;
- from v0.9: the added RAM's supply weak.

How it works:

- **Load it** from the Faults page with "Load faults". Its faults take
  effect at the next reset, like a menu pick.
- **It is remembered across core loads.** Main_MiSTer sends the file again
  each time the core loads, before the first boot, so its faults are
  there from power-on with no key pressed.
- **A popup says when a file is in force.** "Faults file ACTIVE" shows in
  the top-left corner for about 2 seconds after every reset while a file
  with faults is loaded. Other popups: "Faults file loaded", "Faults file:
  no faults" and "Faults file REFUSED". The MiSTer drops a popup that
  arrives while its menu is open, so the "loaded" one is often not seen;
  "ACTIVE" at the next F10 is the one to look for.
- **A wrong file is refused whole** (a bad header, version, length,
  checksum or field value). From the next reset the core runs with no
  file faults, and the "REFUSED" popup shows at each reset until another
  file loads.
- **A file and the menu's picks both apply.**
- **To end a file's faults:** load `none.flt` and press F10, or open "Load
  faults", press Backspace in the file list, and load the core again.
  Setting the Faults page to None doesn't end them.

The sample files in `faults/`:

| File | Faults |
|---|---|
| `none.flt` | none: loads to end a file's faults |
| `overvolt.flt` | an over-voltage set on an 800XL: RAM bit D3 stuck at 0 in every bank, the $E000 OS part's D0 flaky, PIA out, GTIA not there |
| `gtia-out.flt` | GTIA not there |
| `antic-out.flt` | ANTIC not there |
| `pia-out.flt` | PIA out |
| `trig3.flt` | the cartridge not seen (TRIG3 low; XL/XE only) |
| `pb0.flt` | PORTB bit 0 held low: the OS ROM switched out (XL/XE only) |
| `rdy.flt` | RDY held after a WSYNC write: the CPU stops |
| `bad-version.flt` | `overvolt.flt` with a wrong version byte (3): the core must refuse it |
| `held-key-space.flt`, `held-shift.flt`, `held-control.flt`, `held-break.flt`, `keyboard-dead.flt` | a key (SPACE), SHIFT, CONTROL or BREAK held; the keyboard dead with POKEY answering (version 2) |
| `held-start.flt`, `held-select.flt`, `held-option.flt`, `console-dead.flt`, `held-fire1.flt`, `held-fire2.flt` | a console key or a fire button held; the console keys dead with GTIA answering (version 2) |
| `held-stick1-up.flt` to `held-stick2-right.flt` (eight) | one direction of stick 1 or 2 held (version 2) |
| `worn-stick1.flt`, `worn-stick2.flt`, `worn-stick1-up-held.flt` | a worn stick: its contacts open at random while pressed; the last with up held, so up comes and goes by itself (version 2) |
| `pokey-pia-out.flt`, `pokey-gtia-out.flt`, `gtia-pia-out.flt`, `antic-pokey-out.flt`, `antic-gtia-out.flt`, `antic-pia-out.flt` | two chips out together |
| `extra-bank-d3.flt`, `extra-banks-d3.flt`, `extra-banks-missing.flt` | v0.6, for a machine with a RAM expansion: D3 stuck at 0 in the third extra bank, in every extra bank; every extra bank missing |
| `weak-power.flt` | v0.9: the added RAM's supply weak, one wrong bit in 1 of 2^18 of its reads |
| `bank-select-stuck.flt`, `bank-window-open.flt`, `antic-bank-on.flt`, `os-stays-in.flt`, `basic-stays-in.flt`, `selftest-stays-in.flt` | v0.6, the MMU: one of its port B lines held (PB2 at 1; PB4, PB5 at 0; PB0 at 1; PB1, PB7 at 0) |

Make your own with `sim/flt.py` (Python 3, no other packages):

```
python sim/flt.py make my-faults.flt RAM_STUCK_AT=0x0F RAM_STUCK0=0x08
python sim/flt.py show my-faults.flt
```

[`docs/FAULTS-MENU.md`](docs/FAULTS-MENU.md) has each field, more
examples and the rules `flt.py` keeps; the file format, byte by byte, is
in `docs/faults-design.md`, sections 16.2, 17.2 (version 2) and 19
(v0.6's byte and bits).

## The Incognito board

From v0.5 the test core can be an Atari 800 with an **Incognito** board in
it (the 800's memory and OS upgrade: 1 MB of RAM, a 512K flash with its own
BIOS, OS slots, BASIC and SpartaDOS X). It is there to try a program
against that board's memory map without owning one.

**Status.** It works on a MiSTer: with v0.7 the board's BIOS starts, its
set-up menu opens, the diag cartridge starts from it and finds and tests the
1 MB, and its faults show as they should (2026-12-29). The board's logic
and its hooks pass their GHDL benches (below). In the whole-core GHDL
bench the board's own BIOS 4.2 starts from reset, reads the clock chip,
locks the board and hands over to the 800's OS, and a cartridge in the
slot is entered from there; with the board's cartridge bit never cleared
the same check fails, as it must (`sim/core/README.md`, "The Incognito's
hand-over"). v0.5 fits and meets timing in Quartus
(`docs/faults-design.md`, 18.5), v0.7 too (18.6). In the same bench, with
v0.7's settings, a program in the cartridge slot finds the 64 extra banks
through $CFFF, and none with v0.6's.

**To set it**

1. Hardware & OS: Machine = 400/800, **RAM 800 = Incognito**.
2. Same page, **Incognito flash**: load the board's flash image. The MiSTer
   remembers the file and loads it again with the core.
3. F10.

- **You bring the image.** It is the 512K file (524,288 bytes) that is in
  the board's flash chip, as its maker's firmware download has it. None is
  in this repository and none will be: the BIOS is freeware that may not be
  passed on or changed.
- **The first start needs no set-up.** The board keeps its settings in its
  clock chip's memory. The core's clock chip starts with a valid set: an
  800 ("Colleen"), 48K, **Axlon 1024K on** (from v0.7; off before), with
  Mosaic, BASIC, SpartaDOS X and the splash screen off.
- **The set-up menu (from v0.7): hold Right Alt, press and let go of F10,
  and keep Right Alt down for another second.** F9 in F10's place does it
  too. To turn the extra RAM off: cursor down to "Extended RAM", Return,
  cursor to "Disabled", Return, then S to save, and F10. Settings saved
  there stay through F9 and F10, until the core is loaded again; then the
  set above is back.
- **Right Alt does not pause the core with this setting.** On every other
  machine here it is the pause and the Atari's inverse key at once. In v0.5
  and v0.6 it paused the Incognito too, before its BIOS had looked at the
  key: the menu could not be opened.
- **F9 is the RESET key as that board wires it:** a reset of the whole
  machine, into the BIOS first. F10 is the power-on.
- **The wires of the real board's installation are in the core:** RD4 and
  RD5 (the cartridge's lines), HALT (ANTIC's cycles, for a bank of its own
  at 576K) and RNMI (the RESET key). `docs/faults-design.md`, 18.1.
- With another RAM 800 value the core is the plain 800 it was: the decoder
  is compared with its old self clock by clock (`tb_decoder_same`).
- The TurboFreezer has no load line in the test core: "Incognito flash" has
  its place. The normal core keeps it.
- The normal core has no Incognito, and its settings are a file of their
  own, so a saved "RAM 800 = Incognito" never reaches it.

**What is modelled** is the board's CPLD, logic version **JED 2.0** (the
maker's file `Incognito_031021.jed`), written from the chip's decoded
equations and compared with them cycle by cycle (`sim/incog.py`):

- the registers at $D380-$D384 with the lock, $D500 (the built-in
  loader's, with the bit that keeps the cartridge off until the BIOS
  clears it), $D5E0 (SpartaDOS X's bank, and whether the cartridge slot is
  on);
- the 800 map (16, 32, 48 or 52K, OS at $D800) and the XL/XE map on an 800
  (64K, 320K, 576K, 1088K by the board's own copy of PORTB; self test,
  BASIC, TRIG3 from the board);
- Axlon banks by $CFFF (the window wakes in bank $FF after every RESET, and
  only $00 is main RAM), Mosaic's 4K banks at $C000;
- the cartridge: S4 and S5 only while RD4/RD5 are high and the slot is
  selected, CCTL as the board passes it on; BASIC only where no cartridge
  holds RD5;
- the board's I/O RAM under $D1xx and $D5xx-$D7xx.

**What is left out**

- Writing the flash: the BIOS's updater and UFLASH do nothing here.
- CompactFlash, the PBI BIOS and SIDE: there is no hard disk.
- The I/O shadow ($D380 bit 5) and EXTSEL.
- "Load XEX" and "Boot D1" of the MiSTer menu: their loader's ROM at $D800
  can't be reached while the board is on. Load programs from a disk image.
- VBXE: its registers lie under the board's I/O RAM, and its MEMAC window is
  not in the board's map. Leave VBXE off with the Incognito.
- **Everything electrical and all timing in ns.** This is the board's
  logic on the core's ideal bus: it says nothing about a real cartridge's
  levels or the moment its lines are looked at.
- Other logic versions (the first production one, the experimental ones of
  2021-2023) and what a BIOS other than 4.2 does with this one.
- Faults: the OS ROM faults do nothing here, since the OS is in the flash.
  (From v0.6 the RAM faults reach the 1 MB through "Exp One Bank" and
  "Exp All Banks", and the MMU's six act on the board's bank register
  and, in its XL/XE map, on its copy of port B.)

The board's 1 MB and its flash image lie in the SDRAM the core already
uses (a 32 MB module is enough): nothing else is needed.

## The hardware test script

[`docs/TEST-SCRIPT.txt`](docs/TEST-SCRIPT.txt) is the step-by-step check
of the `20261128b` build on a MiSTer, with the diag suite's 8 Mbit cartridge
(`diag-cart-8mbit-v0.16.car`). Each step says what to do and what to
expect on the screen and the speaker. It covers the menu, the normal
paths with faults off, warm and cold reset, the faults file and its
popups, a file and a menu pick together, each new fault on its own, and
disks, executables and cartridges with a fault active. It uses the first
nine sample files.

Status: the first build booted and ran the diag cartridge on a MiSTer and
the dead test passed with no faults. `20261128b` fixed that build's menu,
which was one row off; the script is its full check. `20261224` adds the
second chip fault ("Chip2"), ANTIC and GTIA not there on the menu, and
the input faults with their sample files; the script doesn't cover those yet.
v0.4 is the same core with the new version text and name. v0.5, the
Incognito board, and v0.6, the extra banks' and the MMU's faults
(`docs/faults-design.md`, section 19), are not covered by it either, nor is
v0.7, the Incognito's extra RAM on from the start (section 18.6). v0.8
changes the menu's words only (section 19.7). v0.9, more RAM boards and the
weak supply, is section 20; v0.10, one RAM line a machine, section 21. None
of these is in the script. What was seen of them on a MiSTer is in
[`docs/FAULTS-MENU.md`](docs/FAULTS-MENU.md#seen-on-a-mister).

## Building

The release `.rbf` was built with Quartus Prime Lite 25.1 (25.1std.0
Build 1129) with Cyclone V support. `docs/faults-design.md`, section
10.1, has the details. In short (PowerShell):

1. **Build in a clean copy, never in the repository.** Quartus 25.1
   upgrades the project files when it opens them.

   ```
   New-Item -ItemType Directory -Force C:\build\faults
   git archive --format=tar HEAD | tar -x -C C:\build\faults
   ```

2. **In the copy, make `sys/pll_q25.qip`** from `pll_q17.qip`. The
   framework's `sys/sys.qip` loads `pll_q<Quartus major version>.qip` and
   ships only the 13 and 17 files; without it, synthesis stops with the
   PLLs undefined.

   ```
   Copy-Item sys\pll_q17.qip sys\pll_q25.qip
   ```

3. **Build the `Atari800_Faults` revision** in the copy:

   ```
   quartus_sh --flow compile Atari800_Faults
   ```

   The result is `output_files\Atari800_Faults.rbf`. Copy it to the MiSTer
   as `Atari800_Faults_v0.<n>.rbf`.

**Versions.** Upstream's release number stays as it is until newer upstream
code is merged in. The fork's own version comes after it and goes up by one
with each fault build. The `V` line of `Atari800.sv` has both, `v260823
faults v0.10`, and the core's menu shows it. The `.rbf`'s name has the fork's
own alone, `Atari800_Faults_v0.10.rbf`, so that the MiSTer's core list tells
the builds apart: the list hides a date in a name (it cuts at the first
`_20`). The builds before v0.4 have dates as names; `20261224` was the third.

The `Atari800` revision builds the normal core from the same sources:
the fault code sits behind the Verilog macro `ATARI800_FAULTS`, which only
`Atari800_Faults.qsf` sets. Without it the fault logic is folded away.

Tests that run without Quartus (Python 3; GHDL for the testbenches):

```
python sim/flt.py --selftest      # the faults file writer and reader
python sim/check_static.py        # static checks of the sources and the menu
python sim/run.py                 # the GHDL testbenches
python sim/incog.py EQ            # the Incognito's logic against its chip's equations
python -m unittest discover -s sim/core -p "test_core_py.py"   # the whole-core bench's own tools
```

`incog.py` needs the equations decoded from `Incognito_031021.jed` (EQ, or
the `INCOG_EQ` environment variable). That file is the board maker's
logic and is not in this repository; without it the check says so and
compares nothing. `--plant` puts one error into a copy of the logic and
passes when the comparison finds it.

`run.py` finds GHDL from the `GHDL` environment variable, else from a
local file `sim/ghdl.path` holding the executable's path on one line
(add `sim/ghdl.path` to `.git/info/exclude` so it is never committed),
else from `ghdl` on the PATH.

## Documentation

- [`docs/FAULTS-MENU.md`](docs/FAULTS-MENU.md): the user's guide to the
  Faults page, "Load faults" and the popups, the sample files, and
  making your own faults file.
- [`docs/faults-design.md`](docs/faults-design.md): the design, kept up
  to date with what was built: where each fault goes in the core, the
  menu, the faults file, the build and its timing results, testing, and
  how to keep in step with upstream.
- [`docs/kit/README.txt`](docs/kit/README.txt): the test kit's README,
  the copy that sits beside the core on the SD card: what to copy, and
  which OS the core runs.
- The plans, in [`docs/superpowers/plans/`](docs/superpowers/plans/):
  [`2026-11-27-atari800-faults.md`](docs/superpowers/plans/2026-11-27-atari800-faults.md)
  (the core and its Faults page) and
  [`2026-11-29-faults-partB.md`](docs/superpowers/plans/2026-11-29-faults-partB.md)
  (the faults file and the new faults).
- The design and plans cite rulings (FR1 and on, PB1 and on) from working
  ledgers that are not in this repository; each ruling's outcome is
  written into the design where it applies.
- The [A8 Atari Diag Suite](https://github.com/grimmaceil/A8-Atari-Diag-Suite-and-Dead-Test):
  the diagnostic programs and the dead test this core was made to check.

## Credits and licence

- **The Atari800 core:** Mark Watson's Atari 800XL core
  ([eclaireXL](http://www.64kib.com/redmine/projects/eclairexl)), as ported
  to the MiSTer in [MiSTer-devel/Atari800_MiSTer](https://github.com/MiSTer-devel/Atari800_MiSTer),
  with its contributors' work.
- **The MiSTer framework** (`sys/`) from the
  [MiSTer project](https://github.com/MiSTer-devel/Main_MiSTer/wiki).
- **The fault code** by Michael Grimm, written with Claude (Anthropic's AI).

`COPYRIGHT_NOTICE` and every upstream file header are unchanged. The
fault code added here (`rtl/common/a8core/fault_inject.vhd`,
`rtl/fault_config.vhd`, `rtl/fault_file.vhd` and the tools in `sim/`) is
derived from Mark Watson's Atari800 core and is under the same terms:
**non-commercial use**, per `COPYRIGHT_NOTICE`. Don't sell the core or
its `.rbf`, or bundle them with anything sold. Upstream's files keep
their own licences, the fork's changes in them included: `Atari800.sv`
and `sys/` are GPL (version 2 or later), `rtl/hps_ext.v` is GPL version 3,
and the Altirra ROMs in `altirra/` have their own licence
(`altirra/readme.html`).

---

# Upstream README

# Atari [5200](https://en.wikipedia.org/wiki/Atari_5200) and [Atari 800/800XL/65XE/130XE](https://en.wikipedia.org/wiki/Atari_8-bit_family) for [MiSTer Platform](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

### This is the port of [Atari 800XL core by Mark Watson](http://www.64kib.com/redmine/projects/eclairexl)

## Usage notes

### System ROMs (Atari800)
*Note:* With the introduction of the VBXE implementation the core no longer has built-in ROM data and ROM files have to be supplied by the user as detailed here.
This also means that the OS built-in HSIO functionality presence depends on which particular OS ROMs you use/install (the HSIO used to be part of the built-in OS ROM), if you use a plain stock OS ROM, the HSIO can be used through the PBI BIOS (see below).
As of November 2026, the OS ROM files shipped with the core (including the one integrated in the 5200 core) are the current versions of Atari OS and Basic developed by Avery Lee for the Altirra emulator, see the altirra folder for more information and the license information and also https://www.virtualdub.org/altirra.html. Note that some titles might not be compatible with Altirra OS in which case you may need to install genuine Atari ROM files (see next).

You should supply XL/XE OS ROM as games/ATARI800/boot0.rom, or load a corresponding file through OSD (this file should be 16K in size). **Note:** this ROM file also applies to the 400/800 machine type when the 16K option is selected for the 400/800 ROM type (the original 400/800 needs a special board for that, the 16K option enables an equivalent of such a board).
Supply XL/XE Basic ROM as games/ATARI800/boot1.rom, or load it through OSD (this file should be 8K in size).
Supply the "classic" A400/A800 OS-A or OS-B ROM as games/ATARI800/boot2.rom, or load it through OSD (this file should be 10K in size). 
Then, you can provide the PBI BIOS file as games/ATARI800/boot3.rom (8K in size), here there is no OSD menu option as the only file that is usable for this is distributed with the core (check the releases folder).
Finally, you can load the TurboFreezer ROM (which will also enable it, the activation key is then Del or Scroll-Lock) through the OSD, here there is no corresponding bootX.rom file.

All OSD ROM loads are permanent (use Backspace when loading to clear them) for the next core load(s).
There is also an OSD option to ignore bootX.rom files to prevent any confusion as to which file (bootX.rom or menu selected one) is loaded on core start.

### Disks (Atari800)
After mounting the disk, press F10 to boot.
Some games don't like the Basic ROM. Keep F8(Option) pressed while pressing F10 to skip the Basic.
You can also boot a disk directly from the D1: drive using the first menu entry, the F10 Reset and F8 Option keys are applied automatically, any mounted carts are unmounted.
For ATX disk titles that are timing sensitive, you may also want to try to change the emulated drive timing between the older 810 disk drive, and the XL line 1050 one (this does not apply at all to non-ATX titles, the option has no effect). Moreover, some ATX titles will only load on the PAL or NTSC machine only, depending on which system they were designed for.
**Note:** Disk images inside ZIP containers are not writable, software that relies on being able to write to the disk might fail (sometimes ungracefully). Writing to disks is supported for disk images outside containers, yet this can also be forced to be read-only with a menu option that makes all mounts write-protected. With the recent MiSTer main updates (after March 2026), the ATX images are also writable, with the limitation that only pre-existing sectors in the image can be updated, no new sectors for tracks missing ones can be created.

### Executable files (Atari800)
There is an entry to directly load the Atari OS executable files (the so called XEX files) using an ultra-speed direct memory access loader. This loader is fully "invisible" to the Atari OS, so memory range wise it should not conflict with any existing titles, nevertheless, there are no guarantees that all XEX files would load with it, nor that the loader is compatible with all OS-es (it was tested with the stock OS and the Altirra OS). If a file fails to load you can always try loading it using the disk option (it will be slower though).

### Tapes (Atari800)
The core supports CAS files of all flavors, including turbo / PWM ones, the system to use for turbo is selectable in the menu (some notes here: the first option assumes the tape is connected directly to usual SIO inputs, SIO/Cmd is the common system for most Turbo 2000 and similar systems where the data is connected to SIO and the motor is controlled through the SIO command line, K.S.O. 2 is different from K.S.O. in that it does not use the joystick 2 port for motor control and otherwise accounts for very sluggish loaders that turn the motor off with a huge delay, the other systems should be self explanatory). The Boot Tape option performs the complete tape boot procedure with START/OPTION pressed and the space key to trigger loading, this is very useful for non-Basic games. For manual tape loading (for example, for turbo systems) the Load Tape option should be used. For the impatient, the F11 key temporarily splashes the tape progress (this is only responsive once meaningful progress is registered since last check), the emulated tape sounds can be turned off in the Audio sub-menu by setting the volume to 0x. Finally, it is the nature of the tape emulation to get an exclusive hold of the SIO lines during transmission, a suspended / interrupted loading process (including tapes that start programs before the tape is fully read) can result in an unresponsive SIO system with no access to emulated disk drives, the first line of defense is to unmount the tape image (Backspace in the tape loading menu), then a hard reset (the last one in the menu) is the next option to unlock it, and then a full core reload in the worst case. There are no provisions to move around (partly rewind or fast-forward) the tape from the menu, only full tape rewind is possible by re-loading the image file.

### Video options (Atari800)
Some require a tiny bit of clarification. The PAL/NTSC setting is currently not immediate and requires an Atari reboot (Warm F9 or Cold F10) to take effect. When VBXE is enabled you can load an alternative color palette from an ACT file (Adobe Color Table, 768 bytes in size), this setting is permanent (to remove, use Backspace when loading the palette), an example file with an NTSC palette is distributed with the core. The Interlace hack option tries to discover an exploitation of a known ANTIC bug to trigger a pseudo interlaced mode (240p becomes "somewhat of a" 480i) and adjust the video output accordingly. Currently there is a handful (literally) of regular or VBXE titles that do this, three simple demos and two games. When enabled, two deinterlacing modes for the HDMI output are available, if in doubt it is better to have this option disabled (as this is really just a hack and does not even always work on the original hardware, it should be considered experimental at best, and it's meant mostly for the digital HDMI output, not the analog/CRT one). Finally, NTSC artifacting options are disabled when VBXE is in use.

### PokeyMax (Atari800)
One of the recent additions to the 800 core is the full integration of the PokeyMax implementation by Mark Watson. When disabled, the system behaves as if there are no extra Pokeys or sound devices, PokeyMax does not identify itself to the Atari, however, basic sound settings and mixing are still configurable. In general, the PokeyMax infrastrucutre is fully responsible for stereo (detection), channel selection and levels, mixing, etc. The top-level option from the main system additionally allows to define stereo mix (something that PokeyMax does not support). When enabled, all devices (4 Pokeys, 2 SIDs, 2 PSGs, Covox with a DMA sample engine) from the full PokeyMax config are available. Two feature details are different, there are only two output channels available (channels 3 and 4 for digital left and right, there are no analog channels 1 and 2, nor SPDIF channel 5 provided by PokeyMax itself relying on the one provided by the main system), according registers are ignored / fixed, and there is no Flash memory support (but the persistent PokeyMax options are configurable from the OSD menu). For compatibility with the older core and for software that does not allow COVOX address configuration, the writes to COVOX basic channels are mirrored at D600. Finally, the SID chip emulation in PokeyMax requires the SID specific data from the sid_data.bin file placed along other system ROM files in the core home directory, once there the file is loaded automatically upon core start.

### Classic Atari 400/800 mode
In the Hardware/OS menu you can select the type of the machine for the core to work in the classic Atari 800 (or 400) mode (reset required to take effect), in which case a different OS ROM file is used (see above) and different memory layouts are available / activated. Note that the 52KB memory layout is not compatible with some modded 800 OS-A/B ROMs, and it can freeze the boot process. This is not a core bug, but an Atari 800 legacy. To remedy this make sure to load the genuine OS-A/B ROM file.
Additionally, in the classic 800 mode there are 4 controllers available to the Atari (as the original hardware had it), 4 controllers are also available in the 5200 core.
Note also, that at least in this mode, the XEX loader is not really bulletproof when loading subsequent XEX files (due to the nature of OS-A/B and the construction of the XEX loader), a manual cold reset (F10) might be sometimes required in-between loading of two (different) XEX files in the classic 800 mode.

### Cartridges
With the newer version of the core the database of supported cartridge types have been extended and the ability to "stack" cartridges have been added (through the option "Second Cart"). The stacking is only working or is useful when the first cartridge is a pass-thru type, these are the different kinds of SpartaDOSX cartridges. Moreover, now the selected distributions of SDX provided by the SpartaDOSX project are supported, you can use the ROM files for Ultimate 1MB or SuperCart directly with the core. When stacking, the size of the primary cartridge is limited to 1MB (this is only partly checked) when normally cartridges up to 4MB in size are supported. This, however, is not an actual limitation as all SDX releases are under 1MB. In the classic 800 mode, see above, the second cartridge functions as the right cartridge slot of Atari 800 and the actual stacking for SDX is not supported.
With the recent core releases (starting March 2026) the 800 core also supports writing to the Flash cartridges (AtariMax, SIC!, DCart, J(atari)Cart, MegaCart 4MB), the changes are either saved automatically (look in the OSD for the option), or the save has to be triggered manually. In both cases, the original CAR/ROM/BIN file is overwritten with the changes made to the cart Flash memory by the running Atari software. The active option to mount images read-only prevents and cartridge image file updates.

### Special ROMs (Atari800)
When loading a raw cartridge image, two types of files are treated specifically to their purpose: SpartaDOSX images for Ultimate 1MB and pass-thru SIDE2 (SuperCart) are treated as described below.

### PBI BIOS (Atari800)

The PBI BIOS enables accessing ATR images in a fast DMA-based fashion (works only with "friendly" images), provides an OS independent HSIO implementation, and provides basic support for HDD image emulation for SpartaDOSX. To enable the PBI BIOS first make sure that the boot3.rom file is placed in the games/ATARI800 folder on your SD card, and then you should be able to activate it in the OSD menu. No in-depth explanations of how SDX deals with hard drives or the general mechanics of PBI are given here, plenty of resources for this out there, but just some details particular to this PBI implementation. The splash options will make the Atari OS flash the PBI information during system boot, this is a non-interactive, information only screen (good as a reminder that PBI is turned on). The boot drive option essentially tells SDX where to end up after boot (currently selected drive) and where to search for the CONFIG.SYS and AUTOEXEC.BAT files. In the drives menu you can select how each particular emulated drive should behave against PBI probing, but there are internal overriding exceptions to this, for example, PBI mode is always on for XEX files mounted as disk drives, or ATX files are always handled as Stock/OS. Moreover, regardless of the drive settings, if an HDD partition is mounted at a particular drive it is always handled with PBI/DMA (obviously). For HDD images, only raw IMG files are supported (so no true VHD, fixed size or otherwise) and there can be be only one image mounted (so only one HDD device is emulated) at the moment, even though the SDX / Atari can cater for more. Finally, the PBI driver does not support dynamic partition or FAT hosted ATR files mounting, the PBI BIOS ID is fixed to 0, and the implementation also assumes there would be no other PBI devices in the system (rather impossible on a MiSTer), this allows to speed up some "PBI decisions" as well. Really final note - some Atari titles may not like this PBI BIOS implementation.

Practically, to use an HDD image with SDX you would first turn on the PBI, set the PBI boot drive to APT, then mount the HDD image, and then load the SDX Ultimate 1MB ROM image as a cart, this should boot the Atari into SDX with the HDD. To create an empty HDD image you can get into the Linux console, find the games/ATARI800 folder, and run `dd if=/dev/zero of=sdx_hdd.img bs=1M count=X` where X is your desired image size in MB. Finally, note that if you want to use an image created earlier on a PC and mounted in Altirra and formatted with an SDX running there you may get skewed up partition geometry (due to a bug / feature in Altirra, it would be already skewed there, problem reported to the author and fixed in the recent versions of Altirra).

### Differences from original version
* Joystick/Paddle mode switched by joystick. Press **Paddle1/2** to switch to paddle mode (analog X/Y). Press **Fire** to switch to joystick mode (digital X/Y).
* Use ` key as a **Break** on reduced keyboards.
* The original core used the Win key for pausing, right Alt(Gr) does this instead (not with the Incognito board, above).
* Cursor keys are mapped to Atari cursor keys.
* PAL/NTSC mode switch in settings menu (A800)
* Video aspect ratio switch in settings menu
* Switchable side clipping of the video output to hide the GTIA "garbage". 
* An option to turn off the hi-res Antic extension from the original core, which brakes some titles.
* Some optimizations and tweaks in file selector and settings menu navigation.
* Standard OSD menu for cartridge/disk selection.
* Mouse emulates analog joystick(Atari 5200) and paddles(Atari 800).
* Fire 2 and Fire 3 on joystick.

### Disable Basic ROM by Joystick.
Fire 2 on joystick acts as an OPTION key while reboot. It's valid only 2 seconds after reboot. After that Fire 2 doesn't affect the OPTION key.

### More info
See more info in original [instructions](https://github.com/MiSTer-devel/Atari800_MiSTer/tree/master/instructions.txt)
and original [manual](https://github.com/MiSTer-devel/Atari800_MiSTer/tree/master/manual.pdf).

## Download precompiled binaries
Go to [releases](https://github.com/MiSTer-devel/Atari800_MiSTer/tree/master/releases) folder.
