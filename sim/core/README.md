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
  local file `sim/ghdl.path` (never committed), else `ghdl` on the PATH. For
  `--backend llvm`, GHDL 6.0.0's LLVM build in WSL (below, "GHDL's LLVM
  backend").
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
python sim/core/run_core.py build [--lean] [--backend mcode|llvm] [--tops atari800top ...] [--simlib DIR]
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
declared `=` is the one Quartus takes. With `--backend llvm` it builds on
GHDL's LLVM backend in WSL instead, in that build's own folder there (below,
"GHDL's LLVM backend").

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
- (e) `label : work.X` (an entity named as a component): `label : entity work.X`
  (the LLVM build's copies add rule (e2) to two of them: below, "GHDL's LLVM
  backend").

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
python sim/core/run_core.py run [--lean] [--backend mcode|llvm] --out DIR --machine 400800|xl|xe [--ram K]
    [--os FILE] [--car FILE]
    [--basic FILE] [--fault N|NAME|0xCONFIG] [--ramfault none|stuck0|stuck1|missing]
    [--bank all|1|2|3|4|x1|xall] [--dbit N] [--empty hw|last|ff|random] [--flt FILE]
    --seconds S [--t0 reset|cart] [--keys NAME:T[:HOLD],...] [--snap T,...]
    [--pc T1:T2,...] [--reads LO-HI] [--heartbeat S] [--diag DIR] [--simlib DIR]
python sim/core/run_core.py dmatest --out DIR [--simlib DIR]
```

`--os` defaults to `$A8_OS_800` or `$A8_OS_XL`, `--car` to `$A8_CAR`. Times are
in seconds from T0: the cartridge's entry (`--t0 cart`, the default; sim.py
starts there) or the reset's release. `--fault` takes a menu code 0-31, a name
from `corecase.CHIPS` (`fault_inject.vhd`'s `CHIP_` names, e.g. `pokey-out`,
`bank-sel`), or a 16-bit CONFIG word (`0x6000`); `--ramfault`, `--bank` (`x1`
the third extra bank, `xall` every extra bank), `--dbit` and `--empty` fill the
other fields of the Faults page. `--keys START:1:0.25` presses START at 1 s for
0.25 s. `--snap` logs ANTIC's fetches for one frame from each time. `--pc`
logs every opcode fetch in the windows, `--reads 0xD000-0xD0FF` every CPU read
there (the bus byte and the byte the CPU got through `fault_inject`).

A run writes into `--out`: `case.txt` and `mem.txt` (the bench's inputs),
`inputs.txt` (the OS's and the cartridge's CRC32s, `build full` or
`build lean`, and `backend mcode` or `backend llvm -O2`), `core.log` (the raw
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
full build stays the reference. GHDL's LLVM backend (below) runs about four
times as fast as mcode.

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

## GHDL's LLVM backend

`--backend llvm` (for `run_core.py build` and `run`, and `questions.py`) runs
the same bench on GHDL's LLVM backend, which compiles the design to machine
code, in WSL; mcode, on Windows, stays the default and the reference.

What it needs, beside the mcode build's inputs (`QUARTUS_SIMLIB`, `A8_OS_800`,
`A8_OS_XL`, `A8_CAR`, given as Windows paths as before):

- WSL with Ubuntu 24.04, and in it GHDL 6.0.0's LLVM build for that
  release, `ghdl-llvm-6.0.0-ubuntu24.04-x86_64.tar.gz` from GHDL's v6.0.0
  release on GitHub, unpacked anywhere in WSL, with the packages its
  `ubuntu.requirements` names (libgnat-13, libllvm18, gcc, libc-dev,
  zlib1g-dev).
- `A8_GHDL_LLVM`: that build's `bin/ghdl`, as a WSL path (`~/` for the WSL
  home), e.g. `~/ghdl-llvm/ghdl-llvm-6.0.0-ubuntu24.04-x86_64/bin/ghdl`.
- `A8_WSL_DISTRO`: the distribution's name, as `wsl -l` lists it, when it is
  not WSL's default.
- `A8_LLVM_WORK` (optional): the LLVM build's own folder in WSL, a path
  relative to the WSL home or absolute; by default `a8bench` in the home.
  WSL's own file system is faster than a Windows drive's `/mnt/...` for the
  libraries.

```
python sim/core/run_core.py build --backend llvm [--lean] [--tops tb_core ...]
python sim/core/run_core.py run --backend llvm [--lean] --out DIR --machine ...   (as for mcode)
python sim/core/questions.py --backend llvm --out DIR [...]
```

How it differs from the mcode build, and nothing else:

- Its own folder, `A8_LLVM_WORK`: the work libraries `work` and `work_lean`
  (with `altera_mf` in each), the sim-only copies `patched` and `altera_src`
  (made by `core_files` from the same hunks as mcode's), `unique` (below) and
  its own `build.lock`. Neither backend reads or writes the other's.
- GHDL runs in WSL (`wsl.exe --exec`), and every file it reads or writes is
  named by its WSL path: the repo's sources, the simulation library, the case,
  the memory image and the log under `/mnt/<drive>/...`, its copies in its
  folder. The runs' outputs land in `--out` on Windows, as with mcode.
- `-m` analyses each top and links it into an executable in its library
  (`work/tb_core`, `work_lean/tb_core`); a run starts that executable with the
  generics and options mcode's `--elab-run` gets (`-gCASE_FILE`, `-gMEM_FILE`,
  `-gLOG_FILE`, `--ieee-asserts=disable`, `--assert-level=error`), in the repo's
  root as mcode's runs are (VBXE's palette RAMs name their init files from
  there, `rtl/vbxe/pal_r.mif` and the rest: `vbxe.vhdl:29`, `:673-697`), under
  `stdbuf -oL -eL`: GHDL writes its reports to stdout, which the pipe would
  otherwise hold until the end, so the heartbeats' progress lines come as they
  are written.
- The LLVM code generator's `-O2` (`run_core.LLVM_OPT`; the speeds below).
- Two things the LLVM backend needs that mcode does not, both in how the
  sources are given, not in what they say. (1) It analyses a file's units in
  their order, strictly: rule (e)'s `entity work.spram_sz` at `bram.vhd:34`
  and `entity work.dpram_dif` at `:143` name entities declared further down
  the same file, which mcode's make finds when it needs them and the LLVM
  analysis does not (`unit "spram_sz" not found in library "work"`). Its
  copies alone add rule (e2) (`core_files.LLVM_PATCHES`): there the entity is
  instantiated as a component, declared on the `ARCHITECTURE` line as the
  entity declares it, bound to the entity by default at elaboration (spram's
  instance is labelled `fsim_spram_sz`: a label and a component both called
  `spram_sz` would clash). (2) It writes each file's object as `<its
  name>.o`, so files sharing a name (pokeymax's three `top.vhdl`, the two
  `mixer.vhdl`, the two `envelope.vhdl`) would overwrite each other's (the
  link fails: `multiple definition of work__psg_top__...`): those seven are
  analysed from copies in `unique`, named by their paths.
- A run's `inputs.txt` says `backend llvm -O2` (mcode's: `backend mcode`).

The identity proof (`TestLLVM` in `test_core_ghdl.py`): the identity case of
the lean build's tests, 0.04 s from the cartridge's entry with a snap at
0.02 s, on the lean build, on the 400/800 48K (OS rev B) and the XL 64K (OS
rev 3), on LLVM and then on mcode: the raw traces are the same line for line
and, but for their line ends, byte for byte (every write, ANTIC's fetches for
the screen, the serial pin), and so are
their events, screens and serial lines (`test_llvm_identity_800`,
`test_llvm_identity_xl`). `test_llvm_pokey_out` runs `test_pokey_out`'s case
(the full build) on LLVM with its checks. The two backends' logs differ only
in their line ends (GHDL in WSL writes LF, mcode on Windows CR LF): the tests
read them as text, as `TestLean` does, and also compare the bytes with mcode's
CR LF made LF. Checked also outside the tests, on every run measured below:
each trace is mcode's (the earlier tests' logs), line for line: the lean build
at `-O2`, `-O3` and with no `-O`, the full build at `-O2` and `-O3`, on the
400/800 48K and (at `-O2`) the XL 64K, and the full build's `pokey-out` case.

### Its speed

Measured on the development PC (an AMD Ryzen AI 9 HX 370: 4 Zen 5 and 8 Zen 5c
cores, 24 threads; Windows' Balanced plan; WSL 2 with Ubuntu 24.04) with the
identity case (0.04 s from the cartridge's entry, a snap at 0.02 s, a heartbeat
every 0.01 s; the rate between the first and the last heartbeat), on
2026-11-29, with other work on the PC throughout: until 21:24 the bench's mcode
question runs (eight, then fewer), the diag project's `sim.py` runs (up to
four), a Quartus window busy on one core and the antivirus agent; after 21:24
Quartus, one to eight node processes of other sessions and the antivirus agent;
from about 22:10 other sessions' test suites (some fifteen Python and eight node
processes).

| Build | Runs at once (of the bench's) | Beside them | Preamble (wall) | Running: wall s per Atari s |
|---|---|---|---|---|
| lean, LLVM `-O2` | one | seven mcode runs, four `sim.py`, Quartus | 150 s | 3,273 |
| lean, LLVM `-O2` | one | Quartus, node | 63 s | 4,260 |
| full, LLVM `-O2` | one | Quartus, node | 117 s | 4,533 |
| lean, LLVM `-O2`; `-O3`; mcode | three, at the same time | four to three mcode runs | 75 s; 75 s; 235 s | 3,377; 3,410; 13,696 |
| lean, LLVM `-O2` | four (two 400/800, two XL) | five to four mcode runs | 174-179 s | 8,300-8,513 |
| full, LLVM `-O2` | four (two 400/800, two XL) | four mcode runs | 224-236 s | 7,693-7,907 |
| lean, LLVM `-O2` | four (two 400/800, two XL) | other sessions' suites, Quartus | 295-518 s | 13,426-19,650 |
| lean, LLVM `-O3` | one | six mcode runs, one `sim.py` | 62 s | 2,427 |
| lean, LLVM `-O3` | one | Quartus, node | 89 s | 3,693 |
| full, LLVM `-O3` | one | Quartus, node | 99 s | 5,287 |
| lean, LLVM, no `-O` | one | six mcode runs, one `sim.py` | 103 s | 3,847 |
| lean, LLVM, no `-O` | one | Quartus, node | 130 s | 4,780 |
| lean, mcode | one | Quartus, node, then other sessions' suites | 264 s | 22,490 |

- LLVM runs about four times as fast as mcode at the same moment (the row with
  three at once: 3,377 against 13,696 s per Atari second; the preamble 75 s
  against 235 s). mcode's own best, alone on a quiet PC (the lean build's
  table above), was 5,120.
- One run's rate moves with the PC's state more than with the option (2,427 to
  4,260 for the lean build alone): which kind of core a run lands on is not
  controlled. Four at once cost each run about twice an alone run's rate,
  three to four times with the PC busy with other work.
- `-O2` and `-O3` were equal at the same moment (3,377 and 3,410), and
  otherwise within that spread (`-O3` ahead twice, behind once on the full
  build); both traces are mcode's. No `-O` (the default) was 12-18% slower
  than `-O2` under like loads. `-O2` is used. GHDL's run options are mcode's;
  the one its help lists for speed, `--activity=none`, it marks unsafe: not
  used, not measured.
- The full build ran at about the lean build's speed on LLVM (4,533 against
  4,260 alone, 7,700-7,900 against 8,300-8,500 four at once), where on mcode
  it was about 1.4 times slower.

### The long question cases: estimates (not run)

From the lean build's LLVM rates above: one run alone, 63-150 s of preamble
then 3,270-4,260 s per Atari second; four at once, about 180 s then about
8,400 s per Atari second each (with mcode, about four times as long):

| Case | Atari seconds | One run alone | Each of four at once |
|---|---|---|---|
| Q1 and Q2: the first spoken word (eight cases) | about 12 | 11-14 h | about 28 h |
| `overvolt.flt`'s self hand-over, the 400/800 and the 130XE setting (two cases) | 60-98 | 2.3-4.8 days | 5.8-9.5 days |
| VCOUNT stuck at 0, no key | 120 | 4.5-5.9 days | about 11.7 days |

The eight word cases four at once are two rounds, about 2.3 days; one at a
time, 3.6-4.7 days. `questions.py --plan --backend llvm` estimates its ten
cases with the four-at-once rate (`--rate`, `--preamble` to change it); more
than four at once was not measured.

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
python sim/core/questions.py --out DIR [--smoke] [--plan] [--only NAME,...] [--jobs N] [--backend mcode|llvm]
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
The ten ran so, ten at once, in about 14 hours. `--backend llvm` runs them on
GHDL's LLVM backend (below); `--plan` then estimates with its speed four at
once.

## The Incognito's extra RAM and its set-up menu

`incog_probe.py make` puts a small program in the start of a diag 8 Mbit
cartridge: after the BIOS it calls the diag's own count of the extra banks
(`xcount`), counts again with a byte of its own in each of banks $40 to $01
and bank 0, and reads the board's name bytes. `check` reads the seven
results from the run, `menu` lists each start of the BIOS, the set-up menu's
opening ($C295) and the hand-over.

```
python sim/core/incog_probe.py make CAR LAB PROBE.car
python sim/core/run_core.py run --lean --backend llvm --machine incognito --os FLASH --car PROBE.car \
    --t0 lock --seconds 0.11 --pc 0:0.001 --reads 0x0480-0x0486 --rtc 2612290010002 --out RUN
python sim/core/incog_probe.py check RUN on
python sim/core/run_core.py run --lean --backend llvm --machine incognito --os FLASH --car PROBE.car \
    --t0 reset --seconds 0.42 --pc 0:0.42 --keys RALT:0.004:0.5,F10:0.006:0.004 --rtc 2612290010002 --out RUN2
python sim/core/incog_probe.py menu RUN2
```

Keys F9, F10, RALT, UP and DOWN came with it, and Main_MiSTer's side of them:
from the release the bench does what `check_reset_pause` (atari800.cpp) does
with `HOT_KEYS`, every 2^15 clocks. F10 is the reset, F9 the RESET line on a
400/800, and each of them and the pause key also stops the CPU while held.
For that `atari800top` needs one reset's edge before the release (its request
registers have no start value; an FPGA's are 0), which the bench now gives.

**The runs** (2026-12-29, six at once, about an hour): `check on` 64 and 64
banks, `PASS`; the control, the same with v0.6's `ultime.vhdl` and
`atari800top.vhd`, `check off` 0 and 0, `PASS`. The menu, v0.7:

```
0.0000 s  the BIOS starts ($C024)
0.0040 s  key $11 ext down
0.0060 s  key $09 down
0.0100 s  key $09 up
0.0111 s  the BIOS starts ($C024)
0.3580 s  the set-up menu ($C295)
```

and with v0.6's two files, Right Alt let go at 0.1 s: no fetch from the BIOS
until 0.1004 s, then the hand-over at 0.4832 s and no menu. F9 in F10's place
(`--seconds 0.50`, `RALT:0.385:0.2,F9:0.387:0.004`): the BIOS starts again at
0.3910 s and opens the menu at 0.4543 s.

## The Incognito's hand-over

`--machine incognito` is Machine 400/800 with RAM 800 = Incognito
(`docs/faults-design.md`, section 18). `--os` (or `A8_INCOG_FLASH`) is then
the board's 512K flash image, your own file: it goes to SDRAM $1000000,
where the test core's "Incognito flash" load puts it, and no OS ROM is
loaded. Three options came with it:

- `--t0 lock`: times count from the BIOS's hand-over, its first write to
  $D380 with bit 7 set (the `L` line). The cartridge's entry can't be T0
  there: the BIOS runs for 0.37 s first.
- `--rtc YYMMDDhhmmssW`: the clock as Main_MiSTer sends it with the
  settings (W is its weekday, 0 = Sunday), `RTC(64)` toggling once at clock
  8192. Without it the bench sends no clock, as before.
- `--blk-hold`: the control. `core_files.CONTROL_PATCHES`, one condition in
  the sim-only copy of `incognito.vhd`, keeps the board's BLK bit from ever
  loading, as if the BIOS never parked its loader. It is the only hunk that
  reaches into the design; `ctl_blk_hold` is '0' in every other run and the
  condition is then the file's own (`test_control_hunk`).

```
python sim/core/run_core.py run --lean --backend llvm --machine incognito --os FLASH --car CAR \
    --t0 lock --seconds 0.01 --pc 0:0.01 --reads 0xBFFC-0xBFFF --rtc 2612271940000 --out RUN
python sim/core/incog_boot.py RUN FLASH CAR
```

`incog_boot.py` prints what the log shows and `PASS`, or the first thing
missing and `FAIL`: (1) the lock, with the board's registers as the BIOS
left them; (2) the OS's first fetch, the first opcode from $D800 up after
the lock, which must be the image's byte in the OS slot the BIOS picked;
(3) the cartridge's first fetch, at the address the CPU read from
$BFFE/$BFFF, which must be the cartridge's own byte.

**The run** (2026-12-27; the lean build, GHDL 5.0.1's LLVM backend on a
Linux server, 6,250 s of wall time per Atari second, 42 minutes; BIOS 4.2
from the maker's complete 512K image, the diag 8 Mbit cartridge v0.16.34;
the clock sent as Sunday 2026-12-27 19:40:00, weekday 0):

```
1 locked at cycle 665720 (0.372 s from the reset): $D380 = $92, $D381 = $00, $D382 = $20; $D500 took $50 $D0
2 the OS's first fetch: $E477 = $4C, 38 cycles after the lock; the image has $4C at $62477, its reset vector is $E477
3 the cartridge's first fetch: $BFE8 = $8D, 62 cycles after the OS's; $BFFC-$BFFF read as $00 $80 $E8 $BF
incog_boot: PASS
```

The same with `--blk-hold`, side by side:

```
1 locked at cycle 665720 (0.372 s from the reset): $D380 = $92, $D381 = $00, $D382 = $20; $D500 took $50 $D0
2 the OS's first fetch: $E477 = $4C, 38 cycles after the lock; the image has $4C at $62477, its reset vector is $E477
FAIL: the cartridge was never entered ($BFFC-$BFFF read as $FF -- -- --; last opcode fetch $F140)
incog_boot: FAIL
```

- The BIOS's first fetch after reset is $C024 = $78, the image's reset
  vector and byte at $50024 (a 0.003 s run from the reset).
- Its register writes come at the cycles a scratch model of the board's
  rules gave, to within 0.1 %: $D383 at 89,883 (model 89,878), the lock at
  665,720 (model 665,059).
- The clock: a dump of the clock chip's registers shows the start date
  (Friday 2027-01-01) until clock 8192 and 26-12-27 19:40:00 with weekday
  **7** from there, a million clocks before the reset's release; the BIOS
  reads the chip 0.34 s after the release (476 writes to $D3E2) and goes on.
- A second control, in a scratch copy with `ultime.vhdl`'s Sunday line taken
  out (weekday 0 reaches the chip as 0): the BIOS reads the clock, writes
  $D380 = $00, $40 and $D381 = $00 at cycle 624,246 on, never writes $D500
  and has not locked at 715,900 cycles (0.40 s), where the run was stopped:
  `FAIL: the BIOS never locked the board`. So the hand-over above is owed
  to that line, on a Sunday.
- Not shown: anything after the cartridge's first 0.01 s, any picture, any
  other setting of the board (XL/XE map, Axlon, Mosaic, BASIC, SDX), BIOS
  3.02, the RESET key.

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
The LLVM tests (`TestLLVM`: `test_llvm_identity_800`, `test_llvm_identity_xl`,
`test_llvm_pokey_out`) also need `A8_GHDL_LLVM` (and `A8_WSL_DISTRO` when it is
not WSL's default; above, "GHDL's LLVM backend"); the identity tests run the
lean build on LLVM, then on mcode: 12 to 26 minutes each, five at once with
other work on the PC.

## The extra banks and the MMU (v0.6)

`xram_probe.py` is a whole-core check that needs nobody's ROM: `make DIR`
writes a 16K probe program for the OS ROM's place and an 8K cartridge of
$FF, and `check RUN CASE` judges a run's `reads.txt`. On the 130XE setup
the program writes each of the four extra banks its own port B byte ($E3,
$E7, $EB, $EF) at $4000 and $01 to main RAM and reads them back, reads
$5000 with the self-test asked in and out, and from page 6 asks the OS out
and reads $E010. Eight reads, each the bus byte and the byte the CPU got
through `fault_inject`:

```
python sim/core/xram_probe.py make DIR
python sim/core/run_core.py run --lean --backend llvm --out RUN --machine xe --os DIR/probe-os.rom \
    --car DIR/blank.car --t0 reset --seconds 0.002 --reads 0x4000-0x50FF --ramfault stuck0 --bank x1 --dbit 3
python sim/core/xram_probe.py check RUN x1-stuck0-d3
```

**The runs** (2026-12-28; the lean build, GHDL 5.0.1's LLVM backend on a
Linux server, sixteen side by side, 183 s each, 167 s of it the preamble):

| Pick | The eight reads, bus > CPU where they differ | |
|---|---|---|
| none | E3 E7 EB EF 01, A5 22, 3C | the same `core.log`, byte for byte, as v0.5's core gives |
| PIA out (an old fault) | 01 01 01 01 01, 22 22, C3: port B never switches | the same `core.log` as v0.5's |
| Bit stuck at 0, Exp One Bank, D3 | EB > E3 | the third bank alone; the same from `extra-bank-d3.flt` |
| Bit stuck at 1, Exp All Banks, D4 | E3 > F3, E7 > F7, EB > FB, EF > FF | main RAM's 01 stays |
| Bank missing, Exp All Banks, empty reads $FF | E3, E7, EB, EF > FF | main RAM's 01 stays |
| Bit stuck at 0, bank 2, D0 | 01 > 00 | a main bank's fault touches no extra bank |
| Exp Bank Select Stuck | E7 E7 EF EF: two banks are one | the same from `bank-select-stuck.flt` |
| Exp Bank Window Open | E3 E7 EB 01 01: main RAM's write went into $EF's bank | |
| Self-test stays in | A5 A5 | |
| OS stays in | C3: the ROM's byte, not the RAM's 3C | |
| BASIC stays in, Exp ANTIC Bank Stuck | as none | this program can't see them: the bench has a cartridge at $A000 and the program shows no picture |

## Every RAM expansion

`run_core.py run --exp NAME` sets a RAM expansion of the menu (RAM XL or
RAM 800; the names are `corecase.py`'s `EXPANSIONS`), `--weak` is
"Exp RAM Weak Power". `exp_probe.py` counts each of them twice: with the
diag's own `xcount`, from its cartridge, and by our own bytes. Its program
lies in the OS ROM's place, so nobody's ROM is needed.

```
python sim/core/exp_probe.py make CAR LAB DIR
python sim/core/run_core.py run --lean --backend llvm --machine 400800 --exp 128k-axlon --os DIR/128k-axlon.rom --car CAR \
    --t0 reset --seconds 0.12 --reads 0x0480-0x0482 --out RUN
python sim/core/exp_probe.py check RUN 128k-axlon
```

**The runs** (the core's v0.9, 2026-12-29, 24 side by side, 13 minutes; the diag v0.16.39's
cartridge, and in brackets what v0.16.41 counts where that differs). `X4` is Atari's four ("banks 5-8"), `NXB` the "EXP. RAM" count,
"own" how many different memories our bytes find in the window, the main one
included where the register can show it:

| `--exp` | X4 | NXB | own |
|---|---|---|---|
| 128k | 4 | 0 | 5 |
| 320k-compy, 320k-rambo | 4 | 12 | 17 |
| 576k-compy, 576k-rambo, 576k-hias | 4 | 28 | 33 |
| 1mb | 4 | 60 | 65 |
| 256k-rambo | 4 | 8 | 16 (12 and main RAM's four) |
| 256k-newell | 4 | 8 | 13 |
| 4mb-newell | 4 | 60 (251) | 256 |
| 4mb-axlon-xl | 0 | 0 (255) | 256 |
| 128k-axlon, 256k-axlon, 1mb-axlon | 0 | 7, 15, 63 | 8, 16, 64 |
| 64k-mosaic | 0 | 0 (4, of 4K) | 4 |
| 64k-claus | 0 | 0 (1) | 2 |
| 256k-byrd | 0 | 0 (15) | 16 |
| 64k-claus with "Exp Bank Select Stuck" | 0 | 0 | 1 |
| 576k-hias with it | 2 | 14 | 17 |

The core's v0.10 (one RAM line, the diag v0.16.41), one a machine: 576k-hias
4, 28, 33 in 0.2 s; 256k-byrd 0, 15, 16, at 0.218 s: that diag asks $CFFF's 255
values before $D7FF, so give a 400/800 board 0.25.

RAM 800's 4mb-axlon has no row: with 0.12 s and with 0.215 s the diag's walk of
255 banks had not ended (give it 0.28). `tb_decoder_boards` has all its 256.

**The weak supply** can't be waited for here: 1 read in 2^18 is minutes. In a
scratch copy with its draw cut to three bits (1 in 8), 0.02 s, `--reads
0x0480-0xBFFF`: of the window's reads 55 of 401 were wrong on RAM 800 48K, 55
of 372 on 128k-axlon, 33 of 352 on 576k-hias (main RAM is in the window for
part of them) and 0 of 430 on 64k-claus while its bank was out; 0 of some 18,000
below $4000 and in the cartridge on each; without `--weak` 0 of all.
