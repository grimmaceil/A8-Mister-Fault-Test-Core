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
python sim/core/run_core.py build [--tops atari800top ...] [--simlib DIR]
```

It analyses `altera_mf` once into `sim/core_sim/work/altera_mf`, imports every
VHDL file `files800.qip` names (the files Quartus builds the core from) and the
bench's own files into `sim/core_sim/work`, makes each top and elaborates it
without running it, and prints `BUILD OK`. `sim/core_sim` is ignored by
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
python sim/core/run_core.py run --out DIR --machine 400800|xl|xe [--ram K] [--os FILE] [--car FILE]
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
`inputs.txt` (the OS's and the cartridge's CRC32s), `core.log` (the raw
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

## Tests

```
python -m unittest discover -s sim/core -p "test_core_py.py"      # no GHDL, under a second
python -m unittest sim/core/test_core_ghdl.py -v                  # GHDL runs, minutes each
python sim/core/run_core.py unit tb_sdram_model tb_mister_glue
```

`test_core_ghdl.py` skips unless GHDL, `QUARTUS_SIMLIB`, `A8_CAR`, `A8_OS_800`,
`A8_OS_XL` and `A8_TEST_OUT` (a folder for the runs) are set.
