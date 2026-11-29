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

Task 5 adds the probe taps (rule f), read-only: see below.
