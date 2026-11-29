# The whole-core GHDL bench

A GHDL simulation of the whole Atari800_Faults core: the CPU, ANTIC, GTIA,
POKEY (pokeymax), the PIA, the XL/XE MMU, the cartridge logic, `fault_inject`,
`fault_config`, `fault_file` and the SDRAM controller, the RTL the MiSTer
bitstream is built from. It runs a cartridge with an OS ROM and any Faults-page
pick and writes a trace that the diag project's `tools/sim.py` checks can read:
a third witness beside sim.py and the MiSTer.

The plan is `docs/superpowers/plans/2026-11-30-ghdl-whole-core-bench.md`.

## What you need

- GHDL 6.0.0 (the mcode backend is enough). `run_core.py` finds it as
  `sim/run.py` does: the `GHDL` environment variable, else the first line of the
  local file `sim/ghdl.path` (never committed), else `ghdl` on the PATH.
- Altera's simulation library from a Quartus install: the folder
  `quartus/eda/sim_lib`, holding `altera_mf.vhd` and `altera_mf_components.vhd`.
  Give it with `--simlib` or the `QUARTUS_SIMLIB` environment variable.
- Python 3 (the standard library only).
- For a run: an OS ROM and a cartridge (`.car`) of your own. Nothing of the kind
  is in this repo. Paths come from the command line or the environment:
  `A8_OS_800`, `A8_OS_XL`, `A8_CAR`, `A8_BASIC`; `A8_DIAG_REPO` names a checkout
  of the diag project, for its `tools/sim.py`.

## Build

```
python sim/core/run_core.py build [--lean] [--tops atari800top ...] [--simlib DIR]
```

It analyses `altera_mf` once into `sim/core_sim/work/altera_mf`, imports every
VHDL file `files800.qip` names (the files Quartus builds the core from) and the
bench's own files into `sim/core_sim/work`, makes each top and elaborates it
without running it, and prints `BUILD OK`. With `--lean` it makes the lean
build instead, in its own library, `sim/core_sim/work_lean` (below, "The lean
build"). `sim/core_sim` is ignored by
`.gitignore`'s `*_sim` pattern; `sim/ghdl_sim`, the unit benches' library, is
not touched. Every file is analysed with
`--std=93c -fsynopsys -fexplicit -frelaxed`: `-fexplicit` because
`pokeymax.vhdl`, `sid_data.vhdl` and `sid/top.vhdl` compare
`std_logic_vector`s with `std_logic_unsigned` in scope, where the explicitly
declared `=` is the one Quartus takes.

### What is patched, and why

No file in the repo is changed. GHDL 6.0.0 at `--std=93c` rejects some lines
that Quartus takes; those files are analysed from sim-only copies under
`sim/core_sim/patched/<the file's path>` (the method of `sim/run.py`'s four
patches, ruling FR1). Each hunk replaces whole lines one for one, so a copy
keeps the upstream line numbers, and a hunk is found by its lines' text: if
upstream changes them, the build stops with `PATCH FAILED`. The hunks are
`CORE_PATCHES` in `core_files.py`, each naming the upstream line it fixes, by
these rules:

- (a) an expression as a port actual (`actual expression must be globally
  static`): a signal `fsim_<n>` of the port's type, declared on the file's
  `ARCHITECTURE` line, driven on the instance's label line, named as the actual
  (VHDL-2008's meaning of an expression actual, a delta later; none of them is
  a clock);
- (b) a case with no `when others` (`missing choice(s)`; VHDL-93 counts the
  metavalues): `when others => null;` on the `end case;` line, or in a function
  a return of the first choice's value; only metavalues reach it;
- (c) a case on a concatenation (`choice subtype is not locally static`): the
  expression qualified by a 4-bit subtype `fsim_slv4` declared on the
  `ARCHITECTURE` line;
- (d) an indexed or sliced type conversion (`vbxe.vhdl:1770-1774`): `resize()`
  to the bits taken;
- (e) `label : work.X` (an entity named as a component): `label : entity work.X`.

Altera's model needs one more: the core's block RAMs default their init file
to `" "` (`rtl/bram.vhd:15`, `:55`, `:118`, `:162`), which Quartus builds as a
RAM with no init file. `altsyncram`'s model knows only `"UNUSED"`, `"NONE"` and
`""` as "no file" and stops trying to open `" "`, so `altera_mf.vhd` is
analysed from a sim-only copy (`sim/core_sim/altera_src`, never committed)
with `" "` added to that test (`ALTERA_PATCHES`).

The probe taps (rule f, `TAP_PATCHES`) are read-only: in the sim-only copies
of `atari800core.vhd`, `cpu.vhd` and `cpu_65xx.vhd` they only add
`use work.core_probe_pkg.all;`, assignments to the package's `probe_*`
signals (the signals of `fault1`'s port map, `atari800core.vhd:748-766`, and
the CPU's address), and associate `cpu_65xx`'s debug ports, `open` upstream,
with `probe_*` signals. No tap drives a design signal (`test_taps_read_only`).

## The bench

`tb_core.vhd` instantiates `atari800top` (the highest VHDL entity;
`Atari800.sv` is SystemVerilog) and, beside it, `fault_config` and
`fault_file`, wired as `Atari800.sv:620-648` wires them. It plays the parts of
`Atari800.sv`, `hps_io` and Main_MiSTer:

- the clocks: one process gives clk_mem (114.545 MHz), clk_sys (28.636 MHz,
  toggling with every second rising edge of clk_mem: `rtl/pll/pll_0002.v:36-41`)
  and the SDRAM chip's clock (not clk_mem, as `Atari800.sv:779-802`'s
  `altddio_out` drives it), in the same step (`test_clocks_one_process`);
- `mister_glue.vhd`: the settings `Atari800.sv` derives from the status word,
  each line citing the line it copies;
- `sdram_model.vhd`: an ideal SDR SDRAM chip on the real `sdram_statemachine`'s
  pins (`tb_sdram_model` tests it on the controller), loaded at time 0 with the
  bytes Main_MiSTer's downloads leave there (`corecase.sdram_image`): the 64K RAM
  pattern of its cold reboot, the $FF erase of 0x700000-0x70FFFF, the OS, the
  cartridge at 0x800000 with the `.car` header stripped;
- the status word: the machine's bits from time 0 with bit 0 high (the settings
  being sent), bit 0 low at clock 8192 (`fault_config`'s clear at core load,
  `STATUS_SET` taking `STATUS_IN`), the Faults-page fields after
  `fault_config`'s 2^20-clock settle, then the reset's release: a pick goes
  through `fault_config`'s own latch, as on the MiSTer;
- keys as `PS2_KEY` events (F6/F7/F8 for START/SELECT/OPTION);
- a `.flt` file through `fault_file` as an index-1 download.

Mike's saved settings are the only ones: NTSC, CPU 1x, PokeyMax Off/Mono, VBXE
Disabled, SIO to Emu, no joystick or paddle. `--machine 400800` (RAM 8, 16, 32,
48 or 52K), `xl` (64K) or `xe` (the 130XE, RAM XL 128K).

## Run

```
python sim/core/run_core.py run [--lean] --out DIR --machine 400800|xl|xe [--ram K] [--os FILE] [--car FILE]
    [--basic FILE] [--fault N|NAME|0xCONFIG] [--ramfault none|stuck0|stuck1|missing]
    [--bank all|1|2|3|4] [--dbit N] [--empty hw|last|ff|random] [--flt FILE]
    --seconds S [--t0 reset|cart] [--keys NAME:T[:HOLD],...] [--snap T,...]
    [--pc T1:T2,...] [--reads LO-HI] [--heartbeat S] [--diag DIR] [--simlib DIR]
python sim/core/run_core.py dmatest --out DIR [--simlib DIR]
```

`--os` defaults to `$A8_OS_800` or `$A8_OS_XL`, `--car` to `$A8_CAR`. Times are
in seconds from T0: the cartridge's entry (`--t0 cart`, the default; sim.py
starts there) or the reset's release. `--fault` takes a menu code 0-23, a name
from `corecase.CHIPS` (`fault_inject.vhd:42-65`, e.g. `pokey-out`), or a 16-bit
CONFIG word (`0x6000`); `--ramfault`, `--bank`, `--dbit` and `--empty` fill the
other fields of the Faults page. `--keys START:1:0.25` presses START at 1 s for
0.25 s. `--snap` logs ANTIC's fetches for one frame from each time. `--pc`
logs every opcode fetch in the windows, `--reads 0xD000-0xD0FF` every CPU read
there (the bus byte and the byte the CPU got through `fault_inject`).

A run writes into `--out`: `case.txt` and `mem.txt` (the bench's inputs),
`inputs.txt` (the OS's and the cartridge's CRC32s, and `build full` or
`build lean`), `core.log` (the raw
trace), `ghdl.txt` (GHDL's output), `timing.txt` (wall times of the
elaboration, the release, each heartbeat) and the reports below. It prints a
progress line at each heartbeat with the rate in wall seconds per Atari
second.

`dmatest` writes 48 bytes through the core's own HPS DMA port, as
`Atari800.sv:451-476` does (at DMA 0x2000100, the RAM; 0x2701F00, the BASIC
area; 0x28FFFF0, the cartridge's end), reads them back through it and peeks
them in the chip: it pins the backdoor layout to the core's own download path.

## The outputs

- `events-simpy.txt`: sim.py's `--events` format (`<line> <REG> <VAL>`): the
  writes to sim.py's event registers (`corelog.SIMPY_REGS`) whose value
  changed, line = cycles // 114 from the cartridge's entry.
- `screens.txt`: `--- screen at T s  COLBK $xx` and `NN|text` rows, as sim.py
  prints them, decoded from ANTIC's own fetches in the snap's frame: the
  display list walked through the fetched bytes (a byte not fetched shows `?`),
  so a fault ANTIC sees is in the screen.
- `serial.txt`: the bytes decoded from the `SIO_OUT` pin (8N1 at
  2 x (AUDF4:AUDF3 + 7) cycles a bit) and the bytes written to SEROUT (not in
  SKCTL's init mode), in lines.
- `pc.txt`, `reads.txt`: the `--pc` and `--reads` logs.
- `report.txt`: the setup, the fault vector, the entry, the tones, the code and
  the speaker (with `--diag`: sim.py's own `tones()`, `speaker()` and
  `decode()`), the serial lines, the end and the speed.

## Compare with sim.py

```
python sim/core/compare_sim.py --core RUN_DIR --out SIM_DIR [--diag DIR] [--os FILE] [--car FILE]
```

It runs sim.py (`python -B`, its working directory `SIM_DIR`: nothing is
written in the diag repo) on the run's machine, RAM, snaps and length, and
writes `SIM_DIR/compare.txt`: SAME or DIFFERENT for the final screen, the
distinct screens, the serial lines (from the pin and from SEROUT), the code,
the speaker's beeps, COLBK's values and the events, with the times side by
side. sim.py steals no DMA cycles and models the chips its own way, so the
core runs later: the comparison is by content; the time ratios are reported.
sim.py presses START at 1 s for 0.25 s by default, so make the run with
`--keys START:1:0.25`. The events follow sim.py's own rules: a register's
write is an event when its value changed, and a write to PORTB ($D301) while
PBCTL bit 2 is 0 (the data direction register) is none, as in sim.py.

## Speed (gate G1)

Measured on the development PC (GHDL 6.0.0 mcode, the plan's gate G1 and the
first runs, with other work on the machine): the elaboration and the SDRAM
image's load take about 1 s; the preamble (fault_config's 2^20 clocks and the
rest, with the Atari in reset) 6.5 to 8 minutes; running, about 17,000 to
31,000 s of wall time per Atari second, varying with the load (G1 on the
400/800 48K: 20,200 s for the first 0.05 s, 26,700 s for the next 0.05 s; run
again, 38,400 s and 20,800 s, the first with other heavy work on every core;
an XL: 30,800 s). Its events to 0.10 s are sim.py's 44.
GHDL counts 2,695 processes in the design and about 1,050 process resumes per
clk_sys period: most of the time is the core's clocked processes waking at
both edges of clk_sys.

That is above the plan's gate (3,600 s per Atari second), so the first
validation's two 5-s runs (about 24 to 43 hours each) were not started. The
coordinator's ruling (B13): the lean build, below, for the question runs; the
full build stays the reference.

## The lean build

`run_core.py build --lean` and `run --lean` make and run the bench with
stand-ins for the blocks Mike's saved settings switch off, in a work library of
their own, `sim/core_sim/work_lean`: the full build, the reference, is never
overwritten, and each run's `inputs.txt` says which build made it. The
stand-ins are `sim/core/lean/*.vhd` (`core_files.LEAN_STANDINS`):

| Stand-in | Replaces | Off because |
|---|---|---|
| `lean/vbxe.vhd` | `VBXE` (`rtl/common/a8core/vbxe.vhdl`) | VBXE Disabled: `VBXE_SWITCH` '0' |
| `lean/large_bram.vhd` | `large_bram`, VBXE's 512K of RAM | its only user is VBXE |
| `lean/sid_top.vhd` | pokeymax's two `SID_top`s | PokeyMax Off: their region is never decoded |
| `lean/psg_top.vhd` | pokeymax's two `PSG_top`s | the same |
| `lean/sample_top.vhd` | `sample_top`, the sample player and COVOX | the same, and no write at $D600-$D603 |
| `lean/sio_handler.vhd` | `sio_handler`, SIO's disk side | no disk: the HPS never touches its UART |
| `lean/tape_handler.vhd` | `tape_handler` | no tape |

Why it is valid:

- Each stand-in keeps its entity's ports (`test_lean_ports_match`) and drives
  each output to the value the real block gives in that state, cited line by
  line in its header: constants from the block's reset, GTIA's signals passed
  through as a disabled VBXE passes them, the PSGs' "changed" flag at reset,
  and the SIDs' two filter look-ups after each reset, kept clock for clock
  because they reach the SDRAM through `address_decoder`.
- An output nothing reads in that state gets the block's reset or default
  value, and its header says so: VBXE's register read and palette look-up (the
  core takes them only with `VBXE_SWITCH` '1'), the sample player's register
  read and ADPCM step index, the SIDs' `POT_RESET` and debug ports (open).
- Each stand-in stops the run (`severity failure`) at the first clock edge
  where its block would be used: VBXE enabled or written, a SID or PSG register
  accessed, the sample player or the COVOX written, the UART touched, a tape
  fed. A run the lean build cannot model fails; it does not go wrong quietly.
- The serial console is not cut: `SIO_OUT` is `atari800core`'s `SIO_TXD`
  after `fault_inject` (`atari800top.vhd:491`), which `sio_handler` only
  listens to; SEROUT's writes are on the CPU's bus.
- The identity tests (`TestLean` in `test_core_ghdl.py`): the 0.04-s case
  from the cartridge's entry with a snap at 0.02 s, on the 400/800 48K (OS rev
  B) and the XL 64K (OS rev 3), and the `pokey-out` case: the lean and the full
  build's raw traces are the same byte for byte (every write, ANTIC's fetches
  for the screen, the serial pin), and so are their events, screens and serial
  lines.

Checked once more outside the bench (a scratch build, not committed): the ten
instances, each real block and its stand-in side by side on the same inputs,
every output compared at each edge of the clock, over the preamble and the
0.04-s case on both machines. Only outputs listed above as not read differed
(VBXE's `data_out`, `r_out`, `g_out`, `b_out`; `sample_top`'s `DO`; the SIDs'
`POT_RESET` and `DEBUG_AM1`); every other output was equal at every edge, and
no stand-in's check fired.

The lean build's speed on the development PC (GHDL 6.0.0 mcode):

| Runs at once | Case | Preamble (wall) | Running: wall s per Atari s |
|---|---|---|---|
| one, no other run of the bench's | 0.04 s, 400/800 48K | 147 s | 5,120 |
| five (the identity tests, two scratch runs), other work on the PC | 0.04 s, both machines | 324-334 s | 14,970-15,300; the full build beside it 449-597 s, 21,370-21,830 |
| ten (the question runs' smoke run) | its first 0.01 s | 279-314 s | 12,100-13,500 |

## First validation

Not run (gate G1, above). A first check instead: 0.04 s from the cartridge's
entry with a snap at 0.02 s, on the 400/800 48K with OS rev B NTSC (CRC32
0E86D61D) and the diag v0.16 8 Mbit cartridge (CRC32 8EA282E9), compared with
sim.py at the diag repo's 2130172: every verdict SAME. The entry is $BFE8; the
screen is sim.py's (row 0 `#dead#test#########################v0.16`, row 2
`TESTING THE RAM`); the 44 events agree in order (sim.py has no other event
until 1.26 s); no serial byte or tone yet. The same check on the XL 64K with
the XE OS rev 3 (CRC32 29F133F7): every verdict SAME, the same screen and 44
events; the XL OS enters the cartridge 1,441 cycles after the reset's release
(the 400/800's rev B: 65).

```
python sim/core/run_core.py run --out RUN --machine 400800 --ram 48 --t0 cart --seconds 0.04 --snap 0.02 --diag DIAG
python sim/core/compare_sim.py --core RUN --out RUN/simpy --diag DIAG
```

with `A8_OS_800`, `A8_OS_XL` and `A8_CAR` set, `--machine xl` for the XL, and
`DIAG` a checkout of the diag repo at 2130172.

## The question runs

```
python sim/core/questions.py --out DIR [--smoke] [--plan] [--only NAME,...] [--jobs N]
```

`questions.py` runs the MiSTer findings' open cases (ruling B13: the first
screens and the first notes, about 3 Atari seconds each) on the lean build,
each into its own folder `DIR/<case>`, at most `--jobs` (10, the most) at
once, and waits for all; then it writes `summary.txt` in each folder and all of
them in `DIR/summary.txt`: the screen at each snap, COLBK's changes, POKEY
voice 1's notes, the serial lines (the pin and SEROUT), the last PC, and
whether the dead test handed over (its write to $D500, the cartridge's bank 0).
The inputs come from the environment as for `run_core.py` (`A8_CAR`,
`A8_OS_800`, `A8_OS_XL`, `QUARTUS_SIMLIB`). No key is pressed; times are from
the cartridge's entry; a snap logs one frame from its time, so each run goes
one frame past its last snap.

| Cases | Machine | OS | Faults page | Length, snaps (s) |
|---|---|---|---|---|
| Q1: `q1-xl64-c13` to `c16` | XL 64K | rev 3 | codes 13-16 (PIA A0 at 0, A0 at 1, A1 at 0, A1 at 1) | 3.2; 1.0, 2.0, 2.6, 2.9, 3.2 |
| Q2: `q2-800-16k-c9`, `q2-800-48k-c9`, `q2-xl64-c9` | 400/800 16K, 48K; XL 64K | rev B; rev 3 | code 9 (POKEY RANDOM+T1 dead) | 3.0; 1.5, 2.0, 2.5, 3.0 |
| Q2: `q2-800-48k-c10` | 400/800 48K | rev B | code 10 (timer 4 dead) | the same |
| Q3: `q3-800-16k-c11`, `c12` | 400/800 16K | rev B | codes 11 (PIA DDRs read FF), 12 (PIA out); Empty reads: Like hardware | 2.5; every 0.25 from 0.5 |

`--plan` prints each case's `run_core.py` command, the command for the whole
set and an estimate of its wall time; `--smoke` runs every case for 0.01 s
(the launcher's proof). The smoke run started all ten at once and all ten
finished (exit 0) in 7.5 minutes. The whole set, ten at once at the smoke
run's speed (above), is about 12 hours of wall time: a preamble of about 5
minutes, then 3.2 Atari seconds at about 13,000 s each (`--plan`; not run).

## Tests

```
python -m unittest discover -s sim/core -p "test_core_py.py"      # no GHDL, about a second
python -m unittest sim/core/test_core_ghdl.py -v                  # GHDL runs, minutes each
python sim/core/run_core.py unit tb_sdram_model tb_mister_glue
```

`test_core_ghdl.py` skips unless GHDL, `QUARTUS_SIMLIB`, `A8_CAR`, `A8_OS_800`,
`A8_OS_XL` and `A8_TEST_OUT` (a folder for the runs) are set; its
`test_validation_v1` (the first validation's 5-s 400/800 run against sim.py)
also needs `A8_RUN_LONG` and `A8_DIAG_REPO`. Its other tests take 8 to 13
minutes each (most of it the preamble) and can run at once; the lean build's
three (`TestLean`: `test_lean_identity_800`, `test_lean_identity_xl`,
`test_lean_fault_pokey_out`) run the lean build, then the full one, 23 to 42
minutes each.
