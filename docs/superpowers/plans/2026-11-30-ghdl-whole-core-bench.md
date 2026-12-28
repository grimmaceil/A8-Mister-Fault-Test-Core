# The GHDL Whole-Core Bench Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Simulate the whole Atari800_Faults core in GHDL (CPU, ANTIC, GTIA, POKEY, PIA, the MMU, the cartridge logic, `fault_inject`, `fault_config`, `fault_file`, the SDRAM controller), running Mike's v0.16 cartridge with his OS ROMs and any Faults-page pick, and write a trace that the diag project's `tools/sim.py` checks can read: a third witness beside sim.py and the MiSTer.

**Architecture:** The bench's top, `tb_core`, instantiates `atari800top` (the highest VHDL entity; `Atari800.sv` is SystemVerilog) and, beside it, `fault_config` and `fault_file` wired as `Atari800.sv` wires them. The bench plays the parts of `Atari800.sv`, `hps_io` and Main_MiSTer: the clocks, the status word, the core-load clear, the OSD pick, the reset, the keys, and an ideal SDR SDRAM chip on the real `sdram_statemachine`'s pins, loaded at time 0 with the bytes Main_MiSTer's downloads would leave there. Read-only probe taps (sim-only patched copies, like ruling FR1's) carry the CPU's bus, PC and registers, the chips' write enables and ANTIC's fetches into a package, and a trace process writes them as text. A Python runner builds once, writes a case, runs GHDL and turns the raw log into sim.py-format events, screens, serial lines and tone codes.

**Tech Stack:** GHDL 6.0.0 mcode (`--std=93c -fsynopsys -fexplicit -frelaxed`), Altera's `altera_mf` simulation library from Quartus 25.1's `eda/sim_lib`, VHDL-93 (std.textio), Python 3 standard library only (unittest), and the diag repo's `tools/sim.py` (read only) for the comparison.

**Spec:** the coordinator's brief of 2026-11-30, kept in the ledger (`.superpowers/sdd/2026-11-30-ghdl-whole-core-bench/global-constraints.md`, section "The brief"), with Mike's yes (the diag repo's `.superpowers/sdd/2026-11-30-mister-findings/mike-answers.md`: "yes when findings land start building"). The inputs Mike ran: `xl-mode.md` there (sections 1, 2, 4, 5) and its `REPORT.md` "Revision 2".

Paths in this plan: `<core>` is this repo's root (every command runs from it); `<diag>` the diag repo; `<scratch>` the session's scratch folder; `<simlib>` Quartus 25.1's `quartus/eda/sim_lib`. Their real values, and the input files, are in the ledger's global-constraints.md, which is local and never committed.

## Global Constraints

- Repo `<core>`, branch `faults`. Commits stay local; never `git push` (not to `origin`, MiSTer-devel's upstream, nor to `public`, Mike's public repo), no tags. Each commit message ends with the line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`, given as a second `-m`. Stage only the task's own files, by name.
- **This repo is published.** No ROM file, no Atari ROM byte, no local path (a drive letter, a home folder, a UNC or NAS path, a host or network name, an IP address) in any committed file. ROM, cartridge and tool locations come from the command line or an environment variable: `A8_OS_800`, `A8_OS_XL`, `A8_CAR`, `A8_BASIC`, `A8_DIAG_REPO`, `QUARTUS_SIMLIB`, and `GHDL` (or `sim/ghdl.path`, found by `sim/run.py`'s `find_ghdl()`). The GHDL tests write under `A8_TEST_OUT` (`<scratch>` here); `A8_RUN_LONG` lets the hours-long ones run.
- No change to any upstream file: no RTL file, no chip file (`pokey.vhdl`, `pia.vhdl`, `gtia.vhdl`, `antic.vhdl`, `pokeymax/`), no `sys/` file, not `Atari800.sv`, not `files800.qip`, not `sim/run.py` or the other existing `sim/` files. The bench is new files under `sim/core/`. Lines GHDL rejects, and the probe taps, are changed only in sim-only copies under `sim/core_sim/patched/`, each patch replacing whole lines one for one (ruling FR1's method, `sim/run.py:26-35`).
- Each new VHDL file carries the licence header `rtl/fault_config.vhd:1-14` has, with its own first line: derived from Mark Watson's Atari800 core ((c) 2013 mark watson), under the same terms, non-commercial use only, his notice quoted.
- VHDL-93: every file, the core's and the bench's, is analysed with `--std=93c -fsynopsys -fexplicit -frelaxed` into `sim/core_sim/work` (the `*_sim` pattern in `.gitignore` ignores it; `sim/ghdl_sim`, the unit benches' library, is not touched). No `std.env`, no external names, no `process(all)`.
- The diag repo is read only. sim.py runs as `python -B <diag>/tools/sim.py ...` with its working directory in `<scratch>`; when Python imports it, `sys.dont_write_bytecode` is `True` first. Nothing is ever written under `<diag>`.
- Inputs are copied to `<scratch>` first and read from there. Never write to Mike's NAS or to the MiSTer's SD card.
- At most 12 simulator processes (GHDL or sim.py) of this work at a time.
- No downloads. If something is missing (GHDL's LLVM backend, a Python package), say what, from where and how big, and stop that line: a download needs Mike's OK.
- Every claim about the RTL cites file:line. Say "not checked" rather than guess. Never suggest that Mike pull, swap or burn a chip.
- Python: the standard library only. Tests are `unittest` files under `sim/core/`, run by `python -m unittest discover -s sim/core -p "test_*.py"`.
- NTSC, CPU 1x, PokeyMax Off/Mono, VBXE Disabled, SIO to Emu, no joystick or paddle: Mike's saved settings (`xl-mode.md` section 1). The runner refuses other settings.

## Decisions this plan makes

These need the coordinator's ruling before Task 1 (B3 at least), as FR1 and PB1-PB32 did.

- **B1. The top.** `atari800top` (`rtl/atari800top.vhd:15-138`) is the highest VHDL entity: it holds `atari800core_simple_sdram` (and in it `atari800core`: the CPU, ANTIC, GTIA, `pokeymax`, the PIA, `address_decoder` with `CartLogic`, `fault_inject`: `atari800core.vhd:408-779`), `sdram_statemachine`, `sio_handler`, `tape_handler` and `ps2_to_atari800`. `fault_config` and `fault_file` live in `Atari800.sv` (`:620-648`), so `tb_core` instantiates them beside `atari800top` and wires them as there: `fault_config.CONFIG` to `FAULT_CONFIG` (`:662`), `ARESET` to both (`:623`, `:638`), `FILE_FAULTS` from `fault_file` (`:627`, `:645`), `XE` (`:646`).
- **B2. The memory.** The real `sdram_statemachine` (inside `atari800top`, `:524-560`) on clk_mem (4 x clk_sys, `rtl/pll/pll_0002.v:36-41`, both 0 ps phase), and an ideal SDR SDRAM chip model clocked by `not clk_mem` (the `altddio_out` at `Atari800.sv:779-802` drives SDRAM_CLK with `datain_h` 0, `datain_l` 1). Every byte is loaded into the model at time 0 (a backdoor), laid out as Main_MiSTer's and `Atari800.sv`'s downloads leave it (the table below); a DMA test through the core's own HPS DMA port pins that layout (Task 5).
- **B3. Sim-only patched copies, FR1 extended.** GHDL 6.0.0 at `--std=93c` rejects about 50 more lines in 16 files (the table in Task 1). Each is patched one for one by the rules (a)-(e) there. And the probe taps (f): VHDL-93 has no way to read a signal inside the design, and `--std=08` (external names) is no way out, since the core's files don't analyse under 08 either (missing choices, sliced conversions, entity-as-component; probed at 6157224). A tap hunk only adds assignments to `probe_*` package signals, or associates an `open` debug port of `cpu_65xx` with one; it adds no driver to any design signal (pinned by `test_taps_read_only`).
- **B4. `-fexplicit`** for the bench's library: `pokeymax.vhdl`, `sid_data.vhdl` and `sid/top.vhdl` compare `std_logic_vector`s with `std_logic_unsigned` in scope (e.g. `pokeymax.vhdl:857`); `-fexplicit` takes the explicitly declared `=`, as Synopsys and Quartus do. GHDL's own Altera library script uses it for `altera_mf` too.
- **B5. The time base.** An Atari cycle is one `ANTIC_ENABLE_179` pulse (`shared_enable.vhdl:91-93`, `:216`; 16 clk_sys, `atari800top.vhd:374`), counted from the reset release (ARESET falling). Seconds are cycles / 1789772.5. sim.py's "line" is cycles // 114 from the cartridge's entry (sim.py starts the dead test there, at ($BFFE), with nothing set up: `tools/sim.py:195-196`).
- **B6. The pick goes through `fault_config`'s own latch,** with its real `SETTLE_CLKS` (2^20, `fault_config.vhd:95`): the bench replays the core-load clear (status bit 0 high, then low; `STATUS_SET` makes the status take `STATUS_IN`, `fault_config.vhd:137-176`), waits until `fault_ok` can be '1', makes the pick, then releases the reset. The menu's 16-bit CONFIG reaches `fault_inject` exactly as on the MiSTer, and a `.flt` goes through `fault_file`.
- **B7. Screens from ANTIC's own fetches.** After each snap time the bench logs every ANTIC fetch (`PBI_ADDR_INT` and `MEMORY_DATA_F` at `MEMORY_READY_ANTIC`, the pairing `fault_inject` uses: `atari800core.vhd:748-753`) for one NTSC frame's cycles (262 x 114), and Python walks the display list through those bytes: the screen as ANTIC read it, faults included, decoded as sim.py's `screen()` does (`tools/sim.py:1033-1075`).
- **B8. Serial both ways:** bytes decoded from the `SIO_OUT` pin (after `fault_inject`'s SEROUT tap, `atari800core.vhd:766`) and the bytes written to SEROUT ($D20D), as sim.py reports them.
- **B9. The comparison uses sim.py's own decoders** (`tones()`, `speaker()`, `decode()`, `tools/sim.py:1384-1452`) on the core's writes converted to sim.py's event format.
- **B10. A run starts as after Main_MiSTer's cold reboot** with the cartridge mounted (Main_MiSTer's `support/atari8bit/atari800.cpp`, called `atari800.cpp` below: `reboot_800(1, 0)`, `:275`, called at a cartridge mount when "On cart (u)mount" is PwrReset, `:721`): the 64K RAM pattern, the cartridge type, the reset. F9 and F10 and their Main_MiSTer side are not modelled.
- **B11. Words in the memory image, not bytes** (two bytes per number, half the textio reads); SDRAM never written by Main_MiSTer or the bench reads 0 (on the MiSTer: whatever the SDRAM held; not checked).

## Review Focus

1. **The two clocks a delta apart.** If clk_sys is made from clk_mem by a divider process, clk_sys's flops see clk_mem flops' new values at a shared edge (a hold race the hardware doesn't have) and `sdram_statemachine`'s crossing (`reply_sreg`, `request_sreg`, `sdram_statemachine.vhdl:247-280`) moves by a clock. Expected: one process assigns clk_mem, clk_sys and the chip clock in the same step. Pinned by Task 2's and Task 5's `test_clocks_one_process`.
2. **Patched copies with the same file name** (`pokeymax/sid/top.vhdl`, `psg/top.vhdl`, `sample/top.vhdl`; two `mixer.vhdl`, two `envelope.vhdl`). `sim/run.py`'s `source_for` keys copies by base name (`sim/run.py:166`); copied that way, one top.vhdl would stand in for the others. Expected: copies under their relative paths. Pinned by Task 1's `test_patched_paths_unique`.
3. **A write into the diag repo** (a `__pycache__` from importing sim.py, sim.py's outputs in its own folder). Expected: nothing under `<diag>` changes. Pinned by Task 6's `test_load_simpy_no_bytecode` and Task 7's `test_simpy_command_no_writes`.
4. **A local path or ROM byte in a committed file** (a default path, a test fixture, the README's commands). Expected: none. Pinned by Task 1's `test_no_local_paths` (run again in every task) and Task 7's staged-files check.
5. **A status bit off by one** (RAM 800 48K at 37:35, NTSC at 5, the 130XE at 15:13), so the bench quietly simulates another machine. Expected: Mike's saved settings file decodes to the runner's own status. Pinned by Task 3's `mike_saved` case and Task 4's `test_status_mike_saved`, both against the file's bytes `24 00 00 00 08`.

---

## What the bench supplies in place of `Atari800.sv`

A bare line number in this table is `Atari800.sv`'s.

| `atari800top` port (`atari800top.vhd:17-136`) | On the MiSTer | In the bench |
|---|---|---|
| `CLK`, `CLK_SDRAM` | clk_sys 28.636364 MHz, clk_mem 114.545456 MHz (`pll_0002.v:36-41`; NTSC rate, `Atari800.sv:236`, `:276-313`) | one process: clk_mem half period 4365 ps; clk_sys toggles with every second clk_mem rising edge (period 34.92 ns); the chip clock `not clk_mem` |
| `RESET_N` | `~reset`, the system reset (`:660`) | low for the first 16 clk_sys |
| `SET_RESET_IN`, `SET_PAUSE_IN` | `hps_ext`, from Main_MiSTer's REG_RESET and REG_PAUSE | '1' from time 0 to the release, then '0' together |
| `CART1_SELECT_IN` | REG_CART1_SELECT (`atari800.cpp:299`) | the `.car` type's mode (the SDRAM table) |
| `HPS_DMA_*` | the ioctl DMA glue (`Atari800.sv:451-476`, `:708-713`) | idle; driven only by the DMA test, as that glue does (`HPS_DMA_REQ` held until `HPS_DMA_READY`) |
| SDRAM pins | the SDRAM board | `sdram_model` |
| `PS2_KEY` | `hps_io`'s ps2_key | `{toggle, pressed, extended, code}` per key event (`ps2_to_atari800.vhdl:118-123` reads bits 7:0, 8, 9 directly) |
| `JOY1-4`, `JOY1X-4Y` | `hps_io` | 0 |
| `CONSOL` keys | the keyboard (F6 START, F7 SELECT, F8 OPTION: `ps2_to_atari800.vhdl:227-229`) | keys 0x0B, 0x83, 0x0A |
| `SIO_*` | `SIO_MODE` = status[16] = 0: Emu; `SIO_IN`, `SIO_CLKIN`, `SIO_PROC`, `SIO_IRQ` = '1' (`:651`, `:997-1000`) | the same; `SIO_OUT` and `SIO_CMD` traced |
| `UART_*`, `TAPE_*` | `hps_ext` | idle (enable and write '0', data 0) |
| `VGA_*`, `HBLANK`, `VBLANK`, `AUDIO_L/R` | the scaler, the audio | open; the screen is ANTIC's fetches, the sound the register writes |
| `CPU_SPEED`, `RAM_SIZE`, `OS_MODE_800`, `OS_800_16K`, `PAL`, `CLK_CONF`, `VBXE_*`, `POKEYMAX_CONFIG`, `CLIP_SIDES`, `GTIA_XCOLOR`, `TAPE_PWM_*`, `interlace_enable`, `WARM/COLD_RESET_MENU`, `PBI_MODE`, `XEX_LOADER_MODE`, `TURBOFREEZER_ROM_LOADED`, `OSD_PAUSE`, `SET_*_FORCE_IN`, `SET_FREEZER_IN`, `SET_RESET_RNMI_IN`, `CART2_SELECT_IN`, `RTC` | derived from the status (`:64`, `:403-447`, `:651`, `:702-703`, `:715-746`, `:907-938`) | `mister_glue` (Task 3) from the bench's status; `PBI_MODE`, `XEX_LOADER_MODE`, `TURBOFREEZER_ROM_LOADED`, `OSD_PAUSE`, the forces, RNMI, `CART2_SELECT_IN`, `RTC` = 0; `SET_FREEZER_IN` = '1' (Main_MiSTer sets it after a cold reboot, `atari800.cpp:346`; it does nothing without the freezer ROM, `atari800top.vhd:486`) |

The status word (`hps_io`'s 128 bits) is a bench signal. On `fault_config`'s `STATUS_SET` it takes `STATUS_IN` (`hps_io` acts on its rising edge: `fault_config.vhd:102`).

## The SDRAM image (byte addresses in `SDRAM_ADDR`'s space; `address_decoder.vhdl:1803-1823` puts a DMA address with bit 25 set at `DMA_ADDR(24 downto 0)`)

| Bytes | What | Source |
|---|---|---|
| 0x000000-0x00FFFF | $FF at even, $00 at odd addresses | Main_MiSTer's cold reboot, `atari800.cpp:286-296` (`SDRAM_BASE` = 0x2000000, `atari8bit_defs.h`) |
| 0x700000-0x70FFFF | $FF | `Atari800.sv:478-489` erases DMA 0x270xxxx with $FF (`:708`, `:711`) once SDRAM is ready |
| 0x700000 (8K) | BASIC, only if `--basic` | index 5, `Atari800.sv:870`, `:883`; `address_decoder.vhdl:969` |
| 0x704000 (16K) | the XL/XE OS, or a 16K 400/800 OS (then status[110] = 1) | index 4, `Atari800.sv:868`, `:881`; `address_decoder.vhdl:970-971` |
| 0x709800 (10K) | the 400/800 OS | index 6, `Atari800.sv:872`, `:882` (+14'h1800); `address_decoder.vhdl:970` |
| 0x800000 | the cartridge image, the `.car`'s 16-byte header stripped | index 8, `Atari800.sv:888`, `:896`; Main_MiSTer `atari800.cpp:642`; `address_decoder.vhdl:967` |

Cartridge types (Main_MiSTer's table, `atari800.cpp:141`, `:178-179`, `:205`; its modes `:38-42`; read from a copy of Main_MiSTer master, not Mike's 2026-09-05 binary: not checked): `.car` type 1 (8K) → `CART1_SELECT_IN` = 0x01; 41 (Atarimax 1 Mbit) → 0x02; 42 (Atarimax 8 Mbit, old) → 0x03; **75 (Atarimax 8 Mbit, new) → 0x10**, `cart_mode_atarimax8n` (`cart_logic.vhd:87`). Mike's v0.16 cartridge (CRC32 8EA282E9, 1,048,592 bytes) is type 75. Its bank 0 ends `... 00 80 E8 BF`: a diagnostic cartridge ($BFFD bit 7) entered at $BFE8.

A word in the model holds bytes 2n (bits 7:0) and 2n+1 (bits 15:8): `sdram_statemachine` takes the word address `ADDRESS_IN(24 downto 1)` (`:299`) and puts an even byte on DQ 7:0 (`:302-305`, `:310-314`).

## Formats

**The case file** (`case.txt`, written by `corecase.write_case`, read by `tb_core` at time 0): one record per line, decimal integers separated by one space. Times are Atari cycles from T0.

| Code | Fields | Meaning |
|---|---|---|
| 1 | `i v` | status bits 16i+15..16i = v (i 0-7, v 0-65535) |
| 2 | `v` | `CART1_SELECT_IN` |
| 3 | `b` | one byte of the `.flt` file, in order (at most 4096) |
| 4 | `m` | T0: 0 the reset release, 1 the cartridge entry, 2 the Incognito's lock (the `L` line) |
| 5 | `c code ext down` | a key: at cycle c, `PS2_KEY` = (down, ext, code) (at most 256) |
| 6 | `c` | a snap: log ANTIC's fetches for 29868 cycles from c (at most 64) |
| 7 | `c1 c2` | log each opcode fetch in [c1, c2) (at most 16 windows) |
| 8 | `lo hi` | log each CPU read of an address in lo..hi (one range) |
| 9 | `c` | stop at cycle c |
| 10 | `1` | the DMA test instead of a run |
| 11 | `n` | a heartbeat every n cycles |
| 12 | `i v` | the clock the MiSTer sends, `RTC` bits 16i+15..16i = v (i 0-3); `RTC(64)` toggles once at clock 8192 (added with the Incognito, 2026-12-27) |
| 13 | `1` | the control: `ctl_blk_hold`, the Incognito's BLK never loads (`core_files.CONTROL_PATCHES`) |

**The memory image** (`mem.txt`): records `w n v1 ... vn`, n ≤ 32: words w..w+n-1 (word w holds bytes 2w and 2w+1), ascending.

**The raw log** (`core.log`, written by `tb_core`): one event a line, decimal fields; c is the Atari cycle from the reset release.

| Line | When |
|---|---|
| `R k` | the reset released at clk_sys count k |
| `F b0 ... b27` | the latched fault vector's 28 bytes (`fault_config`'s CONFIG), at the release |
| `E c pc` | the cartridge's entry: the first opcode fetch in $A000-$BFFF |
| `W c addr data taken` | a CPU write to $D000-$D7FF (`MEMORY_READY_CPU` = '1', `R_W_N` = '0', as `fault_inject.vhd:907` takes it); taken is the chip's faulted write enable at that clock (`GTIA_WRITE_ENABLE_F` for $D0xx, POKEY $D2xx, PIA $D3xx, ANTIC $D4xx; 1 elsewhere) |
| `D c addr raw seen` | a CPU read in the `reads` range: `MEMORY_DATA(7 downto 0)` and `MEMORY_DATA_F` |
| `P c pc op a x y s p` | an opcode fetch in a PC window: the bus address, the byte read, the registers before it |
| `A k c addr data` | an ANTIC fetch in snap k's window |
| `S c v`, `C c v` | `SIO_OUT`, `SIO_CMD` changed to v |
| `I c code` | an info popup (`fault_file.vhd:87-90`: 1 loaded, 2 REFUSED, 3 no faults, 4 ACTIVE) |
| `K c code ext down` | a key applied |
| `L c` | with record 4 = 2: the first write to $D380 with bit 7, the Incognito's lock; T0 |
| `H c` | a heartbeat (also `report`ed, for the runner's progress line) |
| `M addr i written dmaread peek` | the DMA test: byte i at DMA address addr |
| `X c pc` | the end, with the last opcode fetch's address |

**The outputs** (`corelog.write_reports`, in the run's `--out`): `events-simpy.txt` (`<line> <REG:04X> <VAL:02X>`, sim.py's `--events` format, `tools/sim.py:1964-1965`: its registers, values that changed, `tools/sim.py:874-883`), `screens.txt` (`--- screen at T s  COLBK $xx`, then `NN|text` rows, as sim.py prints them), `serial.txt`, `pc.txt`, `reads.txt`, `report.txt` (the setup, the fault vector, the entry, tones and code, speaker, serial lines, the end PC, the speed).

## Files

| File | Task | Responsibility |
|---|---|---|
| `sim/core/core_files.py` | 1, 5 | the source list (from `files800.qip`), the sim-only patch tables, the patched copies |
| `sim/core/run_core.py` | 1, 2, 5, 6 | the CLI: `build`, `unit`, `run`, `dmatest` |
| `sim/core/sdram_model.vhd`, `sim/core/tb_sdram_model.vhd`, `sim/core/tb_sdram_model.mem` | 2 | the SDR SDRAM chip; its bench with the real controller; the bench's small image (made-up words, no ROM bytes) |
| `sim/core/mister_glue.vhd`, `sim/core/tb_mister_glue.vhd` | 3 | `Atari800.sv`'s settings logic, from the status |
| `sim/core/corecase.py` | 4 | the inputs: status bits, fault fields, keys, the `.car`, the SDRAM image, the case file |
| `sim/core/probe_pkg.vhd`, `sim/core/tb_core.vhd` | 5 | the probe signals; the bench top, its control and its trace |
| `sim/core/corelog.py` | 6 | the raw log to events, screens, serial, PC, reports |
| `sim/core/compare_sim.py` | 7 | sim.py's run of the same case, and the comparison |
| `sim/core/test_core_py.py` | 1-7 | the Python tests that need no GHDL |
| `sim/core/test_core_ghdl.py` | 5-7 | the tests that run the bench; each skips unless GHDL and the `A8_*` inputs are set |
| `sim/core/README.md` | 1-7 | build, run, compare; the first validation's results |

---

### Task 1: The whole core analyses and elaborates

**Files:**
- Create: `sim/core/core_files.py`, `sim/core/run_core.py` (`build` only), `sim/core/test_core_py.py`, `sim/core/README.md`

**Interfaces:**
- Consumes: `sim/run.py`'s `PATCHES`, `apply_patches(text, hunks, name)` and `find_ghdl()` (`sim/run.py:48-67`, `:106-157`), imported with `sim/` on `sys.path`.
- Produces:

```python
# sim/core/core_files.py
ROOT: Path                                   # the repo root
WORKDIR = "sim/core_sim/work"; PATCHDIR = "sim/core_sim/patched"
FLAGS = ["--std=93c", "-fsynopsys", "-fexplicit", "-frelaxed"]
Hunk = tuple[str, list[str], list[str]]      # (why, old lines, new lines): run.py's format
CORE_PATCHES: dict[str, list[Hunk]]          # GHDL's rejections, rules (a)-(e)
TAP_PATCHES: dict[str, list[Hunk]] = {}      # Task 5, rule (f)
BENCH_FILES: list[str] = []                  # sim/core/*.vhd in analysis order; grows in Tasks 2, 3, 5
def qip_sources(root: Path = ROOT) -> list[str]           # files800.qip's VHDL_FILE paths, in order
def all_patches() -> dict[str, list[Hunk]]                # run.PATCHES, then CORE_PATCHES, then TAP_PATCHES
def patched_sources(outdir: Path, root: Path = ROOT) -> list[Path]
    # qip_sources + BENCH_FILES; a file with patches is written to outdir/<its path relative to root>

# sim/core/run_core.py
def build(simlib: Path, tops: list[str]) -> int           # 0 and "BUILD OK", else GHDL's errors
```

`build`: analyse `<simlib>/altera_mf_components.vhd` and `altera_mf.vhd` once into `sim/core_sim/work/altera_mf` (`--work=altera_mf`, the same FLAGS; skipped when its library file exists); `ghdl -i` every `patched_sources(PATCHDIR)` file; `ghdl -m` each top with `-Psim/core_sim/work/altera_mf`; then `ghdl --elab-run ... <top> --no-run` for each top. `--simlib` defaults to `$QUARTUS_SIMLIB`.

The rejections a probe found at 6157224 (`--std=93c -fsynopsys -frelaxed`, every file analysed to a fixed point; lines in the upstream files):

| File | Lines | Rule |
|---|---|---|
| `rtl/atari800top.vhd` | 353, 434, 436, 456, 471, 486, 586, 601 | a |
| `rtl/common/a8core/atari800core.vhd` | 573, 791 (Part B Task 6's scratch analysis) | a |
| `rtl/common/a8core/atari800core_simple_sdram.vhd` | 505 (`not(RESET_RNMI)`; expected, hidden by a cascade) | a |
| `rtl/common/a8core/pokey.vhdl` | 1280, 1285 | a |
| `rtl/common/a8core/pot_from_signed.vhdl` | 60 | a |
| `rtl/common/a8core/gtia.vhdl` | 1034, 1067 | c |
| `rtl/common/a8core/vbxe.vhdl` | 456, 499, 1112, 1767; 1770, 1772, 1774 | b; d |
| `rtl/common/a8core/pokeymax/pokeymax.vhdl` | 1263, 1279, 1421, 1424 | a |
| `rtl/common/a8core/pokeymax/sid_data.vhdl` | 34 | b |
| `rtl/common/a8core/pokeymax/sample/top.vhdl` | 501, 506, 520, 525, 539, 544, 558, 563; 612 | a; b |
| `rtl/common/a8core/pokeymax/sample/adpcm.vhdl` | 44 | b |
| `rtl/common/a8core/pokeymax/sid/top.vhdl` | 640, 644, 665, 669, 690, 694 | a |
| `rtl/common/components/sdram_statemachine.vhdl` | 386 | c |
| `rtl/common/sioemu/sio_handler.vhdl` | 340; 433 | e; a |
| `rtl/common/sioemu/tape_handler.vhdl` | 60; 193, 215 | e; b |
| `rtl/bram.vhd` | 34 (and its other `label : work.X` instances) | e |

`pokeymax.vhdl:857`, `:861`, `:1056`, `:1316`, `:1352`, `:1364`, `sid_data.vhdl:85-86` and `sid/top.vhdl:1016`, `:1020` ("operator = is overloaded") go with `-fexplicit` (B4), no patch. More lines may appear once these analyse (cascades: `large_bram.vhdl:31`, `:35` waits on `bram.vhd`); each takes the matching rule.

The rules (each hunk replaces whole lines one for one; a line two fixes touch gets one hunk carrying both):
- **(a) An expression as a port actual:** a signal `fsim_<n>` of the port's type, declared on the file's `ARCHITECTURE ... IS` line (one hunk per file declaring all of them), driven on the instance's label line (`fsim_<n> <= <expression>; <label> : entity ...`), and named as the actual. This is `sim/run.py:119-127`'s fix of `address_decoder.vhdl:632`.
- **(b) A case without `when others`** (VHDL-93 counts the metavalues): `when others => null;` on the `end case;` line (`sim/run.py:108-116`); in a function, `when others => return <the first choice's value>;`. Only metavalues reach these choices, so nothing the hardware does changes.
- **(c) A case expression whose subtype isn't locally static** (a concatenation): `case fsim_slv<N>'(<expression>) is`, with `subtype fsim_slv<N> is std_logic_vector(<N-1> downto 0);` on the ARCHITECTURE line.
- **(d) An indexed or sliced type conversion:** a sim-only function on the ARCHITECTURE line that returns the converted value, indexed at the call (`fsim_<name>(<args>)(<index>)`), or `sim/run.py:128-133`'s `resize(shift_right(...))` form.
- **(e) `label : work.X`** (a component instantiation that names an entity): `label : entity work.X`.

- [ ] **Step 1: Write the failing tests** in `sim/core/test_core_py.py`:

```python
class TestBuildInputs(unittest.TestCase):
    def test_qip_sources(self):
        qip = [l for l in (ROOT / "files800.qip").read_text().splitlines() if "VHDL_FILE" in l]
        src = core_files.qip_sources()
        self.assertEqual(len(src), len(qip))
        self.assertEqual(src[0], "rtl/common/a8core/atari800core.vhd")
        self.assertEqual(src[-1], "rtl/atari800top.vhd")
        self.assertIn("rtl/fault_config.vhd", src); self.assertIn("rtl/fault_file.vhd", src)
    def test_every_patch_applies_once(self):          # and keeps the line count
        for rel, hunks in core_files.all_patches().items():
            text = (ROOT / rel).read_text(encoding="latin-1")
            out = run.apply_patches(text, hunks, rel)  # raises PatchError unless each matches once
            self.assertEqual(out.count("\n"), text.replace("\r\n", "\n").count("\n"), rel)
    def test_patched_paths_unique(self):
        with tempfile.TemporaryDirectory() as tmp:
            paths = core_files.patched_sources(Path(tmp))
            self.assertEqual(len(paths), len(set(paths)))
            for rel in core_files.all_patches():             # each copy under its own relative path
                self.assertIn(Path(tmp) / rel, paths)
                self.assertTrue((Path(tmp) / rel).is_file())
    def test_no_local_paths(self):
        bad = re.compile(r"\b[A-Za-z]:[\\/]|(?<![:\w])//\w|\\\\\w|\b\d{1,3}(\.\d{1,3}){3}\b|[\\/]Users[\\/]")
        for f in sorted((ROOT / "sim" / "core").glob("*")):
            if f.suffix in (".py", ".vhd", ".md", ".mem") and f.name != "test_core_py.py":
                for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
                    self.assertIsNone(bad.search(line), f"{f.name}:{n}")
```

- [ ] **Step 2: Run them:** `python -m unittest discover -s sim/core -p "test_*.py"`. Expected: errors, no module `core_files`.
- [ ] **Step 3: Write `core_files.py` and `run_core.py build`,** with `CORE_PATCHES` empty.
- [ ] **Step 4: Show the rejections (RED):** `python sim/core/run_core.py build --tops atari800top`. Expected: exit 1, GHDL's "actual expression must be globally static" at `rtl/atari800top.vhd:353` among the first errors.
- [ ] **Step 5: Fill `CORE_PATCHES`** from the table and the rules, rerunning `build` until it prints `BUILD OK` (the analysis, and `--elab-run atari800top --no-run`, exit 0). Record any line beyond the table in the ledger.
- [ ] **Step 6: Run the unit tests:** expected `OK`. Run `python sim/run.py` (expected: 4 PASS) and `python sim/check_static.py` (expected: every check OK): the existing benches are untouched.
- [ ] **Step 7: Write the README's "Build" section** (the env vars, `python sim/core/run_core.py build`, the workdir, what is patched and why, B3's rules).
- [ ] **Step 8: Commit:** `git add sim/core/core_files.py sim/core/run_core.py sim/core/test_core_py.py sim/core/README.md` and `git commit -m "sim/core: the whole core analyses and elaborates in GHDL: sim-only patches for 93c, -fexplicit, altera_mf" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`.

### Task 2: The SDRAM chip model, on the real controller

**Files:**
- Create: `sim/core/sdram_model.vhd`, `sim/core/tb_sdram_model.vhd`, `sim/core/tb_sdram_model.mem`
- Modify: `sim/core/core_files.py` (`BENCH_FILES`), `sim/core/run_core.py` (`unit`), `sim/core/test_core_py.py`

**Interfaces:**
- Consumes: `build(simlib, tops)`.
- Produces:

```vhdl
entity sdram_model is
generic (MEM_FILE : string := "";             -- the image, the memory-image format; "" = none
         FILL     : natural := 0);            -- the word a never-written word reads
port (CLK  : in std_logic;                    -- the chip's clock: not clk_mem
      CKE, CS_N, RAS_N, CAS_N, WE_N, DQML, DQMH : in std_logic;
      BA   : in std_logic_vector(1 downto 0);
      A    : in std_logic_vector(12 downto 0);
      DQ   : inout std_logic_vector(15 downto 0);
      PEEK_ADDR : in natural := 0;              -- a byte address, read without the bus
      PEEK_DATA : out std_logic_vector(7 downto 0));
end sdram_model;
```

```python
def unit(names: list[str]) -> int     # run_core.py: build those tops, run each; PASS when "<tb>: PASS" is printed and GHDL exits 0
```

The model: commands taken at CLK's rising edge with CS_N '0' and CKE '1'. MRS sets the CAS latency (A6:4, 2 or 3) and the burst length (A2:0, 1, 2, 4 or 8, sequential); ACT opens a row in a bank; READ and WRITE take the column (A8:0) and auto-precharge (A10); PRE (A10 = all banks), REF, NOP and INHIBIT change nothing stored. A WRITE takes a word at its edge and the burst's next edges, each byte lane only where its DQM is '0' (DQML 7:0, DQMH 15:8). A READ taken at edge n drives word i from edge n+CL+i to edge n+CL+i+1, no delay, all lanes (the controller picks the lanes itself, `sdram_statemachine.vhdl:310-314`), else 'Z'. That is what the controller's delay counts 8 and 9 sample (`sdram_statemachine.vhdl:308-317`; CL 3 and burst 2 from its MRS, `:259-262`). Words are stored sparsely: 64K-byte pages allocated on first write, word index = BA·2^22 + row·2^9 + column. The image loads at time 0. Asserts (severity error): a READ or WRITE to a bank with no open row, an ACT to an open bank, an MRS outside the values above.

`tb_sdram_model`: the real `sdram_statemachine` with `atari800top`'s generics (ADDRESS_WIDTH 24, AP_BIT 10, COLUMN_WIDTH 9, ROW_WIDTH 13; `atari800top.vhd:524-531`), the model with `MEM_FILE` = `sim/core/tb_sdram_model.mem` and `FILL` = 16#BEEF#, the three clocks from one process (the table above). Its client drives the controller as `atari800top` does: `REQUEST` for one clk_sys with the address, data, `READ_EN`/`WRITE_EN` and the width held, then waits for `COMPLETE` (`sdram_statemachine.vhdl:403-405`). `tb_sdram_model.mem` holds word 0 = 16#3412#, word 16#400000# = 16#A55A#, and 32 words at 16#380000# = 0..31.

- [ ] **Step 1: Write `tb_sdram_model.vhd`'s cases,** in this order, each printing `<case>: PASS`, then `tb_sdram_model: PASS`:
  - `init_ready`: `reset_client_n` is '1' within 3000 clk_sys of `RESET_N` rising.
  - `backdoor`: byte reads of 0x000000 → x"12", 0x000001 → x"34", 0x800000 → x"5A", 0x800001 → x"A5", 0x700000 + 2k → k (k = 0..31).
  - `fill`: a byte read of 0x123456 → x"EF", of 0x123457 → x"BE".
  - `byte_lanes`: byte writes $11 at 0x000000 and $22 at 0x000001, then a word read at 0x000000: `DATA_OUT(15 downto 0)` = x"2211".
  - `far`: bytes at 0x7FFFFF, 0x800000, 0x1FFFFFF (bank 3, row 8191, column 511) written then read back.
  - `longword`: a longword write of x"44332211" at 0x000100; byte reads of 0x100-0x103 give 11 22 33 44.
  - `refresh`: 20 `REFRESH` pulses between requests; the `far` bytes still read back.
  - `peek`: `PEEK_ADDR` 0x800001 → x"A5"; 0x000100 → x"11" (written through the controller).
  - `latency` (informative): prints `latency read <n> write <m>`, the clk_sys from `REQUEST` to `COMPLETE`.
- [ ] **Step 2: Add the static test** `test_clocks_one_process` to `test_core_py.py`: in `tb_sdram_model.vhd` (and, from Task 5, `tb_core.vhd`) exactly one process assigns all of `clk_mem`, `clk_sys` and `sdram_clk`, and no other statement assigns any of them.
- [ ] **Step 3: Run** `python sim/core/run_core.py unit tb_sdram_model`. Expected: FAIL (no `sdram_model`).
- [ ] **Step 4: Write `sdram_model.vhd`;** add it and the bench to `BENCH_FILES`.
- [ ] **Step 5: Run** `unit tb_sdram_model` and the unit tests. Expected: `tb_sdram_model: PASS`, `OK`. Record the latency line in the ledger.
- [ ] **Step 6: Show the test can fail:** with the model's read data one edge late (n+CL+1), `backdoor` fails; put it back.
- [ ] **Step 7: Commit** the five files (`git add` each by name), message `sim/core: an SDR SDRAM chip model, tested on the real sdram_statemachine` plus the Co-Authored-By line.

### Task 3: `mister_glue`, the settings `Atari800.sv` derives from the status

**Files:**
- Create: `sim/core/mister_glue.vhd`, `sim/core/tb_mister_glue.vhd`
- Modify: `sim/core/core_files.py` (`BENCH_FILES`)

**Interfaces:**
- Produces:

```vhdl
entity mister_glue is
port (CLK, ARESET : in std_logic;
      STATUS : in std_logic_vector(127 downto 0);
      POKEYMAX_CONFIG : out std_logic_vector(38 downto 0);   -- Atari800.sv:403-447
      CPU_SPEED  : out std_logic_vector(5 downto 0);          -- :64, :731
      RAM_SIZE   : out std_logic_vector(2 downto 0);          -- ram_config, latched: :914, :934
      OS_MODE_800, OS_800_16K, PAL : out std_logic;           -- latched: :907-908, :915, :928-929, :935
      CLK_CONF   : out std_logic_vector(2 downto 0);          -- video_hz_config :236 (pal_hz, ntsc_hz latched :936-937)
      VBXE_MODE  : out std_logic_vector(3 downto 0);          -- :741
      CLIP_SIDES, GTIA_XCOLOR, SIO_MODE, TAPE_PWM_INVERT, INTERLACE_ENABLE,
      WARM_RESET_MENU, COLD_RESET_MENU : out std_logic;        -- :716, :717, :651, :703, :725, :737, :738 (buttons = 0)
      TAPE_PWM_CONFIG : out std_logic_vector(2 downto 0);     -- :702
      XE         : out std_logic);                            -- :646, from the live status, as there
end mister_glue;
```

Each output's line carries the `Atari800.sv` line it copies. The latched ones take their value on each clock with ARESET '1' (`Atari800.sv:927-938`) and power up as there ('0', "000").

- [ ] **Step 1: Write `tb_mister_glue.vhd`'s cases** (each `<case>: PASS`, then `tb_mister_glue: PASS`), each with a 4-clock ARESET pulse first:
  - `mike_saved`: status = x"24" in bits 7:0 and x"08" in bits 39:32 (Mike's saved `ATARI800_v90.CFG`, `24 00 00 00 08 00 ...`, xl-mode.md section 1): `OS_MODE_800` '1', `RAM_SIZE` "001", `OS_800_16K` '0', `PAL` '0', `CPU_SPEED` "000001", `CLK_CONF` "000", `VBXE_MODE` "0100", `SIO_MODE` '0', `XE` '0', `POKEYMAX_CONFIG` = "001000010000001001011111010101110101110" (x"10812FABAE").
  - `ram48`: bits 2, 5, 35, 36: `RAM_SIZE` "011".
  - `xl_130xe`: bits 5, 13: `OS_MODE_800` '0', `RAM_SIZE` "001", `XE` '1'.
  - `latch_only_in_reset`: after `mike_saved`, set bit 36 with ARESET '0': `RAM_SIZE` stays "001" until the next ARESET pulse, then "011".
- [ ] **Step 2: Run** `python sim/core/run_core.py unit tb_mister_glue`. Expected: FAIL (no `mister_glue`).
- [ ] **Step 3: Write `mister_glue.vhd`;** add both to `BENCH_FILES`.
- [ ] **Step 4: Run** `unit tb_mister_glue tb_sdram_model` and the unit tests. Expected: two PASS, `OK`.
- [ ] **Step 5: Commit** the three files: `sim/core: mister_glue, Atari800.sv's settings from the status` plus the Co-Authored-By line.

### Task 4: The case's inputs (Python only)

**Files:**
- Create: `sim/core/corecase.py`
- Modify: `sim/core/test_core_py.py`

**Interfaces:**
- Produces:

```python
CPS = 1789772.5                     # NTSC machine cycles a second (3.579545 MHz / 2)
FRAME_CYCLES = 262 * 114
REC = dict(STATUS=1, CART=2, FLT=3, T0=4, KEY=5, SNAP=6, PC=7, READS=8, STOP=9, DMATEST=10, HEARTBEAT=11)
CHIPS: dict[str, int]               # fault_inject.vhd:42-65: CHIP_<NAME> as "<name>" lowercased, "_" -> "-": "none" 0 ... "pia-a1-1-late" 23
KEYS: dict[str, tuple[int, int]]    # name -> (PS/2 set 2 code, extended): START 0x0B, SELECT 0x83, OPTION 0x0A
                                    # (ps2_to_atari800.vhdl:227-229), SPACE 0x29, RETURN 0x5A, ESC 0x76, A-Z, 0-9 (:158-213)
def seconds_to_cycles(s: float) -> int                      # int(s * CPS + 0.5): halves round up
def machine_status(machine: str, ram: int, os16k: bool = False) -> int
def fault_status(fault: str | None = None, ramfault: str | None = None, bank: str | None = None,
                 dbit: int | None = None, empty: str | None = None) -> int
def car_payload(data: bytes) -> tuple[int, bytes]            # (CART1_SELECT_IN, the image)
def sdram_image(machine: str, os_rom: bytes, car: bytes, basic: bytes | None = None) -> dict[int, int]  # word -> value
def write_mem(path: Path, image: dict[int, int]) -> None
def parse_keys(spec: str) -> list[tuple[int, int, int, int]]   # "NAME:T[:HOLD],...": (cycle, code, ext, down), sorted
@dataclass
class Case:
    status: int; cart: int; flt: bytes = b""; t0: int = 0; keys: list = field(default_factory=list)
    snaps: list[int] = field(default_factory=list); pcs: list[tuple[int, int]] = field(default_factory=list)
    reads: tuple[int, int] | None = None; stop: int = 0; dmatest: bool = False; heartbeat: int = 178977
def write_case(path: Path, case: Case) -> None
```

- `machine_status`: "400800": bit 2 (`Atari800.sv:120`), bit 5 (NTSC, `:136`), bits 37:35 = {8: 0, 16: 1, 32: 2, 48: 3, 52: 4}[ram] (`:123`), bit 110 = os16k (`:121`); "xl": bit 5, bits 15:13 = 0, ram 64 only (`:122`); "xe": bit 5, bits 15:13 = 1, ram 128 only. Anything else: `ValueError`. Every other bit stays 0 (CPU 1x, PokeyMax Off, VBXE Disabled, SIO Emu, bootX Enabled).
- `fault_status`: `fault` is None, a chip code "0"-"23", a `CHIPS` name, or "0x" + a 16-bit CONFIG (15:11 chip, 10:9 RAM fault, 8:6 bank, 5:3 data bit, 2:1 empty reads, 0 = 0: the ledger's layout). The fields go to status 127:123, 122:121, 120:118, 109:107, 117:116, the bits `fault_config.vhd:129-130` reads back. `ramfault` none/stuck0/stuck1/missing = 0-3; `bank` all/1/2/3/4 = 0-4; `dbit` 0-7; `empty` hw/last/ff/random = 0-3. `ValueError` for: CONFIG bit 0 set, a chip code above 23, a CONFIG with any of the other four given.
- `car_payload`: magic `CART`, the type big-endian at bytes 4-7: {1: (0x01, 8K), 41: (0x02, 128K), 42: (0x03, 1M), 75: (0x10, 1M)}; the image is `data[16:]` and must have that size. Else `ValueError`.
- `sdram_image`: the SDRAM table above (OS sizes: 400800 10K or 16K, xl and xe 16K; else `ValueError`).
- `parse_keys`: HOLD defaults to 0.25 s, sim.py's (`tools/sim.py:562`).
- `write_case`: the records in `REC`'s order (the eight status words first, word 0 first), one key record per press and per release, a record 3 per `.flt` byte, record 10 only for the DMA test.

- [ ] **Step 1: Write the failing tests:**

```python
def test_status_mike_saved(self):   # his ATARI800_v90.CFG: 24 00 00 00 08 (xl-mode.md section 1)
    self.assertEqual(machine_status("400800", 16), 0x24 | 0x08 << 32)
def test_status_others(self):
    self.assertEqual(machine_status("400800", 48), 0x24 | 0x18 << 32)
    self.assertEqual(machine_status("xl", 64), 0x20)
    self.assertEqual(machine_status("xe", 128), 0x20 | 1 << 13)
    for bad in (("xl", 128), ("400800", 64), ("xe", 64), ("5200", 16)):
        self.assertRaises(ValueError, machine_status, *bad)
def test_fault_chip(self):
    self.assertEqual(fault_status("12"), 12 << 123)
    self.assertEqual(fault_status("pia-out"), 12 << 123)
    self.assertEqual(fault_status("0x6000"), 12 << 123)
def test_fault_ram(self):
    v = 1 << 121 | 2 << 118 | 3 << 107
    self.assertEqual(fault_status(None, "stuck0", "2", 3), v)
    self.assertEqual(fault_status("0x0298"), v)
def test_fault_empty(self):
    self.assertEqual(fault_status(None, empty="ff"), 2 << 116)
def test_fault_refused(self):
    for bad in (("0x0001",), ("0xC000",), ("24",)):
        self.assertRaises(ValueError, fault_status, *bad)
    self.assertRaises(ValueError, fault_status, "0x6000", "stuck0")
def test_car(self):
    car = b"CART" + (75).to_bytes(4, "big") + bytes(8) + bytes(range(256)) * 4096
    sel, img = car_payload(car)
    self.assertEqual((sel, len(img), img[:2]), (0x10, 0x100000, b"\x00\x01"))
    self.assertEqual(car_payload(car[:7] + bytes([42]) + car[8:])[0], 0x03)
    self.assertRaises(ValueError, car_payload, car[:-1])
    self.assertRaises(ValueError, car_payload, car[:7] + bytes([2]) + car[8:])
def test_image_800(self):
    im = sdram_image("400800", bytes([1]) * 10240, bytes([2]) * 0x100000)
    self.assertEqual((im[0], im[0x7FFF]), (0x00FF, 0x00FF))              # FF at even, 00 at odd
    self.assertEqual(im[0x700000 // 2], 0xFFFF)                         # the erase
    self.assertEqual((im[0x709000 // 2], im[0x709800 // 2], im[0x70BFFE // 2]), (0xFFFF, 0x0101, 0x0101))
    self.assertEqual((im[0x800000 // 2], im[0x8FFFFE // 2]), (0x0202, 0x0202))
def test_image_xl(self):
    im = sdram_image("xl", bytes([3]) * 16384, bytes([2]) * 0x100000)
    self.assertEqual((im[0x704000 // 2], im[0x707FFE // 2], im[0x708000 // 2]), (0x0303, 0x0303, 0xFFFF))
def test_mem_roundtrip(self):        # p: a file in a TemporaryDirectory
    im = {w: w & 0xFFFF for w in range(70)} | {0x380000: 0xFFFF, 0x400000: 0x0202}
    write_mem(p, im)
    recs = [list(map(int, l.split())) for l in p.read_text().splitlines()]
    self.assertTrue(all(r[1] == len(r) - 2 <= 32 for r in recs))
    self.assertEqual([r[0] for r in recs], sorted(r[0] for r in recs))
    self.assertEqual({r[0] + i: v for r in recs for i, v in enumerate(r[2:])}, im)
def test_keys(self):
    c = seconds_to_cycles
    self.assertEqual(parse_keys("START:1:0.25,SPACE:2"),
                     [(c(1), 0x0B, 0, 1), (c(1.25), 0x0B, 0, 0), (c(2), 0x29, 0, 1), (c(2.25), 0x29, 0, 0)])
def test_case_file(self):
    write_case(p, Case(status=machine_status("400800", 48), cart=0x10, stop=seconds_to_cycles(5)))
    lines = p.read_text().splitlines()
    self.assertEqual(lines[:4], ["1 0 36", "1 1 0", "1 2 24", "1 3 0"])
    self.assertEqual(lines[8], "2 16")
    self.assertIn("9 8948863", lines)
    self.assertNotIn("10 1", lines)
```

- [ ] **Step 2: Run** the unit tests. Expected: errors (no `corecase`).
- [ ] **Step 3: Write `corecase.py`.**
- [ ] **Step 4: Run** the unit tests. Expected: `OK`, `test_no_local_paths` included.
- [ ] **Step 5: Commit** `sim/core/corecase.py` and `sim/core/test_core_py.py`: `sim/core: corecase, the inputs: status bits, the Faults-page fields, keys, the .car, the SDRAM image, the case file` plus the Co-Authored-By line.

### Task 5: `tb_core`, the probe taps and the first runs

**Files:**
- Create: `sim/core/probe_pkg.vhd`, `sim/core/tb_core.vhd`, `sim/core/test_core_ghdl.py`
- Modify: `sim/core/core_files.py` (`TAP_PATCHES`, `BENCH_FILES`), `sim/core/run_core.py` (`run`, `dmatest`), `sim/core/test_core_py.py`, `sim/core/README.md`

**Interfaces:**
- Consumes: `sdram_model`, `mister_glue`, `corecase` (Tasks 2-4); `fault_config` (`rtl/fault_config.vhd:94-108`), `fault_file` (`rtl/fault_file.vhd`, ports as `Atari800.sv:620-630`).
- Produces:

```vhdl
package core_probe_pkg is
  signal probe_cpu_ready, probe_antic_ready, probe_enable_179, probe_write_n, probe_opfetch : std_logic;
  signal probe_addr, probe_cpu_addr : std_logic_vector(15 downto 0);
  signal probe_wdata, probe_rdata_raw, probe_rdata : std_logic_vector(7 downto 0);
  signal probe_wr_gtia, probe_wr_pokey, probe_wr_pia, probe_wr_antic : std_logic;
  signal probe_pc : unsigned(15 downto 0);
  signal probe_a, probe_x, probe_y, probe_s, probe_p : unsigned(7 downto 0);
end core_probe_pkg;
entity tb_core is generic (CASE_FILE, MEM_FILE, LOG_FILE : string); end tb_core;
```

```
python sim/core/run_core.py run --out DIR --machine 400800|xl|xe [--ram K] --os FILE --car FILE [--basic FILE]
    [--fault N|NAME|0xCONFIG] [--ramfault ...] [--bank ...] [--dbit N] [--empty hw|last|ff|random] [--flt FILE]
    --seconds S [--t0 reset|cart] [--keys NAME:T[:HOLD],...] [--snap T,...] [--pc T1:T2,...] [--reads LO-HI]
    [--heartbeat S] [--diag DIR] [--simlib DIR]
python sim/core/run_core.py dmatest --out DIR [--simlib DIR]
```

`--os` defaults to `$A8_OS_800` (400800) or `$A8_OS_XL`; `--car` to `$A8_CAR`; `--basic` to `$A8_BASIC` if set; `--ram` to 48, 64, 128. `run` writes `case.txt` and `mem.txt` into `--out`, builds incrementally, runs `ghdl --elab-run <FLAGS> --workdir=sim/core_sim/work -Psim/core_sim/work/altera_mf tb_core -gCASE_FILE=... -gMEM_FILE=... -gLOG_FILE=<out>/core.log --ieee-asserts=disable --assert-level=error` (forward slashes; `-g` after the unit works: a planning probe), streams GHDL's `H` reports as a progress line with the wall rate, and saves GHDL's output in `ghdl.txt`. Task 6 adds the reports.

`TAP_PATCHES` (rule f; whole lines, the old text kept and the taps appended):
- `atari800core.vhd:14` `LIBRARY work;` → `LIBRARY work; use work.core_probe_pkg.all;`
- `atari800core.vhd:399` `BEGIN` → `BEGIN probe_cpu_ready <= MEMORY_READY_CPU; probe_antic_ready <= MEMORY_READY_ANTIC; probe_enable_179 <= ANTIC_ENABLE_179; probe_addr <= PBI_ADDR_INT; probe_write_n <= R_W_N; probe_wdata <= WRITE_DATA(7 downto 0); probe_rdata_raw <= MEMORY_DATA(7 downto 0); probe_rdata <= MEMORY_DATA_F; probe_wr_gtia <= GTIA_WRITE_ENABLE_F; probe_wr_pokey <= POKEY_WRITE_ENABLE_F; probe_wr_pia <= PIA_WRITE_ENABLE_F; probe_wr_antic <= ANTIC_WRITE_ENABLE_F; probe_cpu_addr <= CPU_ADDR;` (the signals of `fault1`'s port map, `atari800core.vhd:748-766`, and the CPU's `A`, `:435`)
- `cpu.vhd`'s `use ieee.numeric_std.ALL;` line: + ` use work.core_probe_pkg.all;`; `cpu.vhd:110-115` `debugPc => open,` ... `debug_flags => open` → `probe_pc`, `probe_a`, `probe_x`, `probe_y`, `probe_s`, `probe_p`
- `cpu_65xx.vhd:20` `use ieee.numeric_std.ALL;` → + ` use work.core_probe_pkg.all;`; `cpu_65xx.vhd:1011` `debugOpcode <= theOpcode;` → + ` probe_opfetch <= '1' when theCpuCycle = opcodeFetch and enable = '1' and halt = '0' else '0';` (the opcode is latched under that condition, `:978-986`)

`tb_core`, in clk_sys clocks from time 0 (counts from the release are Atari cycles):
1. Read the case file into arrays and `report` its counts. Machine status bits (all but 127:116 and 109:107) from clock 0, with bit 0 '1'. `RESET_N` '0' for 16 clocks. `SET_RESET_IN` and `SET_PAUSE_IN` '1'. The `PS2_KEY` idle value: all '0'.
2. Clock 4096: the `.flt` bytes, if any, to `fault_file`: `DOWNLOAD` '1', one `WR` pulse each 4 clocks with `DATA`, then `DOWNLOAD` '0' (as `hps_io`'s ioctl and `Atari800.sv:624-626`).
3. Clock 8192: bit 0 '0'; `STATUS_SET` makes the status take `STATUS_IN`.
4. Clock 8192 + 2^20 + 1024: the fault fields (127:116, 109:107) from the case: the OSD pick.
5. 64 clocks later: `SET_RESET_IN` and `SET_PAUSE_IN` '0'; `R` and `F` lines once ARESET falls. With the DMA test instead: after `SDRAM_READY`, with `SET_RESET_IN` '0' and `SET_PAUSE_IN` '1' (Main_MiSTer's downloads run paused, `atari800.cpp:281-296`), 16 bytes (i·37+5 mod 256) are written through `HPS_DMA_*` at each of DMA 0x2000100, 0x2701F00 and 0x28FFFF0, read back with `HPS_DMA_READ_ENABLE` '1', and peeked in the model: an `M` line each; then the run stops.
6. Count `probe_enable_179` pulses while ARESET is '0'. T0 is the release, or with record 4 = 1 the `E` line's cycle. Keys, snaps, PC windows and the stop are counted from T0.
7. The trace (the raw log's table) on each clk_sys rising edge; heartbeat lines; at the stop the `X` line, the log closed, and the clock process ends (no more events: GHDL exits 0).

- [ ] **Step 1: Write the failing tests.** In `test_core_py.py`, `test_taps_read_only`: for every `TAP_PATCHES` hunk, each new line starts with its old line's text, and what follows is only `use work.core_probe_pkg.all;`, or assignments `probe_\w+ <= ...;`, or the old line with `open` replaced by `probe_\w+`. In `test_core_ghdl.py` (each test skips unless GHDL, `A8_CAR`, `A8_OS_800`, `A8_OS_XL` and `QUARTUS_SIMLIB` are set; outputs in a temporary folder under `$A8_TEST_OUT`, `<scratch>` here):
  - `test_entry_800`: `run --machine 400800 --ram 48 --t0 cart --pc 0:0.0003 --seconds 0.012`: one `R`, one `E` with pc 49128 ($BFE8, bank 0's $BFFE-$BFFF = E8 BF); the `F` line all 0; the first `W` after `E` is to $D505 (`STA $D505` at $BFE8), then, in order, $D40E 00, $D400 00, $D01F down to $D000 all 00 (32), $D20F down to $D200 all 00 (16), $D20F 03, $D302 3C, $D303 3C, $D402 0C, $D403 B1, $D409 BC (bank 5's code from $A007, as the image has it); no two `W` lines share a cycle; each of those GTIA, POKEY, PIA and ANTIC writes has taken 1; the `P` lines start at $BFE8, $BFEB, $A000, $A007, $A008, $A009, $A00B, $A00E, $A011, $A013.
  - `test_entry_xl`: the same with `--machine xl`.
  - `test_pokey_out`: `--machine 400800 --fault pokey-out --t0 cart --seconds 0.012`: `F`'s byte 0 (`F_FLAGS0`, `fault_inject.vhd:121`) has bit 0 (`B_POKEY_OUT`, `:148`) set; every $D2xx `W` has taken 0; every $D0xx one taken 1.
  - `test_flt_none`: `--flt` a 48-byte none.flt (`41 38 46 4C 01 28 00 00` and 40 zero bytes; the Part B plan's format): an `I` line with code 3, before `R`; `F` all 0.
  - `test_dmatest`: 48 `M` lines; written = dmaread = peek in each.
- [ ] **Step 2: Run** `python -m unittest sim/core/test_core_ghdl.py -v` with the inputs set. Expected: FAIL (no `tb_core`).
- [ ] **Step 3: Write `probe_pkg.vhd`, `TAP_PATCHES`, `tb_core.vhd`** (its clocks named `clk_mem`, `clk_sys` and `sdram_clk`, as in `tb_sdram_model`) and `run_core.py`'s `run` and `dmatest`; extend `test_clocks_one_process` to `tb_core.vhd`.
- [ ] **Step 4: Run** both test files. Expected: all pass. If `test_entry_*`'s duplicate-cycle or taken check fails, read when the decoder raises the chip enables and `notify_cpu` (`address_decoder.vhdl:1089-1093`, `:1196-1258`, `:834`, `:847`) and sample at the clock they agree on, before changing anything else.
- [ ] **Step 5: Gate G1, the speed.** Run `run --machine 400800 --ram 48 --t0 cart --seconds 0.5 --heartbeat 0.05`. Record in the ledger and the README: the elaboration (start to `R`), the preamble (2^20 clocks with the Atari in reset), and wall seconds per Atari second from the heartbeats. If that is above 3600 s per Atari second, stop and report to the coordinator, with these options: (1) GHDL's LLVM backend (a download: needs Mike's OK; name, source and size not checked); (2) a lean build with bench-only stand-ins for the SID, PSG, sample and VBXE entities, off in Mike's settings, proven equal by identical `W`, `D`, `P` and `A` lines over 0.5 s (needs a ruling: the stand-ins change the logic simulated); (3) shorter validation runs, more of them at once (12 at most).
- [ ] **Step 6: README:** the `run` and `dmatest` sections and the G1 numbers.
- [ ] **Step 7: Commit** `sim/core/probe_pkg.vhd`, `sim/core/tb_core.vhd`, `sim/core/test_core_ghdl.py`, `sim/core/core_files.py`, `sim/core/run_core.py`, `sim/core/test_core_py.py`, `sim/core/README.md`: `sim/core: tb_core, the probe taps, the trace; the cartridge entered at $BFE8 on both machines` plus the Co-Authored-By line.

### Task 6: The reports: sim.py-format events, screens, serial

**Files:**
- Create: `sim/core/corelog.py`
- Modify: `sim/core/run_core.py` (reports after a run), `sim/core/test_core_py.py`, `sim/core/README.md`

**Interfaces:**
- Consumes: the raw log; `corecase.CPS`, `FRAME_CYCLES`.
- Produces:

```python
SIMPY_REGS: tuple[int, ...]      # tools/sim.py:874-880's registers, copied in its order
@dataclass
class CoreLog:
    reset_clk: int; faults: bytes; entry: tuple[int, int] | None; end: tuple[int, int] | None
    writes: list[tuple[int, int, int, int]]; reads: list[tuple[int, int, int, int]]
    pcs: list[tuple[int, ...]]; antic: dict[int, list[tuple[int, int, int]]]
    sio: list[tuple[int, int]]; cmd: list[tuple[int, int]]; info: list[tuple[int, int]]
    keys: list[tuple[int, int, int, int]]; heartbeats: list[int]; dma: list[tuple[int, ...]]
def parse_log(path: Path) -> CoreLog
def simpy_events(log: CoreLog, t0: int | None = None) -> list[tuple[int, int, int]]   # (line, reg, value); t0 defaults to the entry
def screens(log: CoreLog, t0: int | None = None) -> list[tuple[float, int, list[str] | str]]   # (seconds, COLBK, rows or "(ANTIC DMA off)")
def serial_pin(log: CoreLog) -> list[str]
def serial_serout(log: CoreLog) -> list[str]
def load_simpy(diag: Path)       # tools/sim.py as a module, sys.dont_write_bytecode True while importing
def write_reports(log: CoreLog, out: Path, simpy=None) -> None
```

- `simpy_events`: the `W` lines to `SIMPY_REGS` registers whose value differs from the last one written there (none at first), line = (cycle - t0) // 114.
- `screens`: per snap, the display list from DLISTH:DLISTL as last written before the window, walked through the window's fetched bytes: blank-line instructions skipped, LMS taken, JVB ends; mode 2 lines give 32, 40 or 48 characters by DMACTL bits 1:0 (narrow, normal, wide), other modes `(mode N)`; a byte not fetched shows `?`. Characters as `tools/sim.py:1033-1075`: code c, ch = c & 0x7F: `chr(ch + 32)` below 64, `^v[]` for 0x5C-0x5F, else `~`; inverse letters lower case, an inverse space `#`; rows right-stripped. "(ANTIC DMA off)" when DMACTL's bit 5 is 0.
- `serial_pin`: 8N1 from the `S` transitions at the bit time 2·(AUDF4:AUDF3 + 7) cycles from the last AUDF3/AUDF4 writes (the rate sim.py's BADCLOCK names, `tools/sim.py:179-186`), lines split at CR LF, a byte outside printable ASCII or a backslash as `\xNN`.
- `serial_serout`: the bytes written to $D20D, but not while SKCTL ($D20F) bits 1:0 are 00 (sim.py's rule, `tools/sim.py:190-194`: a byte written in init mode is never sent).
- `write_reports`: the outputs listed under Formats. With `simpy`, `report.txt` adds `simpy.tones()`, `simpy.speaker()` and `code: simpy.decode(...)` computed on `simpy_events`.

- [ ] **Step 1: Write the failing tests** (synthetic logs, no GHDL):
  - `test_parse_log_kinds`: a 14-line log with one line of each kind; each field parsed.
  - `test_simpy_events`: with the entry at cycle 1000, `W` at 1000 ($D40E 00), 1114 ($D40E 00 again), 1228 ($D40A 00, not in the list), 1342 ($D01A 0C) → `[(0, 0xD40E, 0), (3, 0xD01A, 0x0C)]`.
  - `test_simpy_register_list` (skips unless `A8_DIAG_REPO`): the tuple after `elif a in (` in `<diag>/tools/sim.py`, read as text, equals `SIMPY_REGS`.
  - `test_screen_text`: DMACTL $22 and DLISTL/H $00/$30 written; fetches $3000-$3009 = 70 70 70 42 00 40 02 41 00 30, and $4000-$404F = 80 A4 A5 A1 A4, 35 x 00, 2F 2B, 38 x 00 → rows `["#dead", "OK"]`.
  - `test_screen_unfetched`: the same with $4005 not fetched → row 0 is `"#dead?"`.
  - `test_screen_dma_off`: DMACTL 0 → "(ANTIC DMA off)".
  - `test_serial_pin`: AUDF3 $56, AUDF4 0 and the transitions of "OK" CR LF at that rate → `["OK"]`.
  - `test_serout_init_mode`: SKCTL 00, SEROUT "X", SKCTL 03, SEROUT "A", CR, LF → `["A"]`.
  - `test_load_simpy_no_bytecode`: a temporary folder with `tools/sim.py` defining `tones`, `speaker`, `decode`: `load_simpy` returns it; no `__pycache__` appears there; `sys.dont_write_bytecode` is as before.
  - `test_reports_written`: `write_reports` of `test_parse_log_kinds`'s log makes the six files; `report.txt` has `cart entry`, `faults`, `end`.
- [ ] **Step 2: Run** the unit tests. Expected: errors (no `corelog`).
- [ ] **Step 3: Write `corelog.py`;** call `write_reports` at the end of `run_core.py run` (with `load_simpy(--diag or $A8_DIAG_REPO)` when given).
- [ ] **Step 4: Run** the unit tests (expected `OK`) and one integration run: `run --machine 400800 --t0 cart --seconds 1.2 --snap 1.1 --diag <diag>`; `screens.txt` starts `--- screen at 1.1 s  COLBK $`. Record its rows in the ledger (sim.py shows `TESTING THE RAM` at 1.0 s).
- [ ] **Step 5: README:** the outputs section.
- [ ] **Step 6: Commit** `sim/core/corelog.py`, `sim/core/run_core.py`, `sim/core/test_core_py.py`, `sim/core/README.md`: `sim/core: corelog: sim.py-format events, screens from ANTIC's fetches, serial from the pin and SEROUT` plus the Co-Authored-By line.

### Task 7: The comparison with sim.py, and the first validation

**Files:**
- Create: `sim/core/compare_sim.py`
- Modify: `sim/core/test_core_py.py`, `sim/core/test_core_ghdl.py`, `sim/core/README.md`

**Interfaces:**
- Consumes: `corelog` (Task 6), the run folders of `run_core.py run`.
- Produces:

```python
def simpy_command(diag: Path, car: Path, machine: str, ram: int, os_rom: Path, seconds: float,
                  snaps: list[float], events: Path) -> list[str]
def parse_simpy_out(text: str) -> dict      # screens [(t, colbk, rows)], serial [lines], code, first_result (s)
def compare(core_out: Path, sim_out: Path, simpy) -> tuple[list[str], dict[str, str]]   # the report's lines; verdicts
```

```
python sim/core/compare_sim.py --core RUN_DIR --out SIM_DIR [--diag DIR]
```

`simpy_command` = `[sys.executable, "-B", str(diag / "tools" / "sim.py"), str(car)]` + (`["--xl"]` for xl, `["--xe", "--xejunk"]` for xe) + `["--osrom", str(os_rom)]` + (`["--ram", hex(ram * 1024)]` for a 400/800 at 8K, 16K or 32K; 52K raises `ValueError`, no sim.py flag for it: not checked) + `["--until", str(seconds), "--seconds", "9999", "--snap", ",".join(...), "--events", str(events)]` (xl-mode.md section 4's flags). sim.py presses START at 1 s for 0.25 s by default (`--pick START:1`, `tools/sim.py:1568`, `:562`), so the bench's case uses `--keys START:1:0.25 --t0 cart`. `compare_sim.py` reads the bench's `case.txt` and `report.txt` for the machine and the times, runs sim.py with its working directory in `--out`, and writes `compare.txt`, verdicts SAME or DIFFERENT for: the final screen (row for row), the distinct screens in snap order, the serial lines, the code, the speaker's beeps, COLBK's values in order, and the events (their common prefix, and the first difference with five events of context); and the times side by side: the first serial line, the first tone, their ratio (the core should be later: sim.py steals no DMA cycles, `tools/sim.py:271-273`).

- [ ] **Step 1: Write the failing tests:**
  - `test_simpy_command_800`: for ("400800", 48) the exact list, with no `--ram`; for ("400800", 16), `--ram 0x4000`; for "xl" `--xl`; `-B` is element 1.
  - `test_simpy_command_no_writes`: `compare_sim`'s run passes `cwd=` the `--out` folder, and every path in the command is under `--out` or an input.
  - `test_parse_simpy_out`: this text from the planning run (sim.py at 2130172 on the v0.16 cartridge, 400/800 48K, rev B) →

```
--- screen at 3.0 s  COLBK $CC
 0|#dead#test#########################v0.16
 2|ZERO PAGE  OK
20|DEAD TEST -- PASS
serial: DEAD TEST V0.16
serial: DEAD TEST -- PASS
first result at 2.2 s, 2381725 steps, 0 VBIs, ended at 6 s, PC $B0E3, PORTB $FF
code: JJJ
```
   screens `[(3.0, 0xCC, {0: "#dead#test#########################v0.16", 2: "ZERO PAGE  OK", 20: "DEAD TEST -- PASS"})]`, serial `["DEAD TEST V0.16", "DEAD TEST -- PASS"]`, code `"JJJ"`, first_result 2.2.
  - `test_compare_same`: two synthetic folders with the same screens, serial and events → every verdict SAME.
- [ ] **Step 2: Run** the unit tests. Expected: errors (no `compare_sim`).
- [ ] **Step 3: Write `compare_sim.py`.** Run the unit tests: `OK`.
- [ ] **Step 4: Start the first validation,** both in the background (two GHDL and later two sim.py processes):
  - V1: `run --out <scratch>/runs/v1-800-48k --machine 400800 --ram 48 --seconds 5 --t0 cart --keys START:1:0.25 --snap 0.5,1,1.5,2,2.5,3,3.5,4,4.5,5 --diag <diag>` (OS rev B NTSC, CRC32 0E86D61D)
  - V2: the same with `--out <scratch>/runs/v2-xl-64k --machine xl` (XE OS rev 3, CRC32 29F133F7)
  Both with the v0.16 cartridge (CRC32 8EA282E9). Expect hours at G1's rate; check the progress line, don't poll.
- [ ] **Step 5: Compare:** `python sim/core/compare_sim.py --core <scratch>/runs/v1-800-48k --out <scratch>/runs/v1-800-48k/simpy`, and the same for V2. sim.py on the same files (planning run, 2130172) gives: V1: at 1.0 s rows 0 `#dead#test#########################v0.16` and 2 `TESTING THE RAM`; from 3.0 s the results screen (rows 2-14: zero page, stack, banks 1-3 `OK`, the three OS chips `REV A/B, ANY $6A5D766E`, `REV B NTSC $D818F3E8`, `REV B NTSC $C1690A9B`, `ANTIC OK  GTIA OK  POKEY OK  PIA OK`, `INPUT  KEY $--  CONSOL -  STICKS $--`, `VCOUNT TOP 130  GTIA FLAG NTSC  TRIES 1`; row 20 `DEAD TEST -- PASS`); 9 serial lines from 1.87 s, `DEAD TEST V0.16` to `DEAD TEST -- PASS`; the jingle AUDF 81, 60, 47, 40 from 2.218 s, `code: JJJ`; COLBK $00, then $CC and $C8 with the jingle, $C8 from 3.001 s. V2: row 9 `OS XL/XE   REV 3             $29F133F7`, rows 10-11 empty, the jingle from 2.721 s, `code: JJJ`.
  The bench passes the first validation when, for V1 and V2: the entry is $BFE8, the final screens are SAME, the serial lines are SAME and the code is SAME. A DIFFERENT verdict: first rule out the bench (superpowers:systematic-debugging, from the first differing event, with `--pc` and `--reads` around it); what remains is a difference between the core and sim.py, a finding for the coordinator, with its events. Neither model is changed here.
- [ ] **Step 6: Gate G2, the speed at length:** wall seconds per Atari second for V1 and V2, the elaboration and the preamble. Into the ledger and the README.
- [ ] **Step 7: README: "First validation":** the date, this commit, the inputs by name and CRC32 (no paths), the commands with the env vars, the verdicts and times for V1 and V2, the speed, the findings (or "none").
- [ ] **Step 8: Add `test_validation_v1` to `test_core_ghdl.py`** (skips unless `A8_RUN_LONG` is set too): V1 and its comparison; final screen, serial and code SAME.
- [ ] **Step 9: Commit** `sim/core/compare_sim.py`, `sim/core/test_core_py.py`, `sim/core/test_core_ghdl.py`, `sim/core/README.md`. First `git diff --cached --name-only`: those four only, no `.rom`, `.car`, `.bin`, `.atr`, `.cas`, `.flt` or run output. Message: `sim/core: compare_sim, the core against sim.py; the first validation (400/800 48K rev B, XL 64K rev 3)` plus the Co-Authored-By line.
- [ ] **Step 10: Report to the coordinator:** the verdicts, the findings, G1 and G2, and what the bench is ready for (Mike's fault cases: the 400/800 at 16K as saved, `--fault`, `--flt`, `--empty`, the 130XE).
