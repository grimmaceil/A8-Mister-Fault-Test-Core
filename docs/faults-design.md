# Atari800_Faults: a fault-injection build of the MiSTer Atari800 core

Design, 2026-11-27, brought up to date on 2026-11-28 with what was built
(plan Tasks 0-7, `docs/superpowers/plans/2026-11-27-atari800-faults.md`;
rulings FR1-FR16 in `.superpowers/sdd/2026-11-27-atari800-faults/progress.md`).
Brought up to date again on 2026-11-30 with Part B, the faults file and
the new faults N1 to N14 (plan Tasks 1-7,
`docs/superpowers/plans/2026-11-29-faults-partB.md`; rulings PB1-PB29 in
`.superpowers/sdd/2026-11-29-faults-partB/progress.md`): section 16 is
new, and a paragraph marked "Part B" in an earlier section says what
Part B changed there. Part B has passed GHDL, the static checks and one
analysis and elaboration per revision. Its full Quartus builds and its
hardware checks are still to come (16.12).
Brought up to date on 2026-12-19 with the fault scout's part 1, the
inputs (section 17: the keys, console keys, triggers and sticks held,
dead or worn, as `.flt` version 2; ANTIC and GTIA not there on the menu).
Brought up to date on 2026-12-31: v0.5 to v0.10 are sections 18 to 21, and v0.10
has run on a MiSTer.
Brought up to date on 2026-12-28 with v0.6 (section 19): the RAM faults
reach the extra banks of every RAM expansion, and the MMU's port B lines
can be held (the Chip lists' last six codes, `.flt` byte 33).
Branch `faults` of a clone of
<https://github.com/MiSTer-devel/Atari800_MiSTer> at 87b8f40 ("Altirra OS
roms as default (#94)"). Published on 2026-11-28 as branch `main` of
<https://github.com/grimmaceil/A8-Mister-Fault-Test-Core>, with the
release `.rbf`, the sample faults files (`faults/`) and the hardware test
script (`docs/TEST-SCRIPT.txt`).

**For a MiSTer user,** [`FAULTS-MENU.md`](FAULTS-MENU.md) is the guide to
what this design built: every line of the Faults page with what it does
and what the dead test should show, "Load faults" and its popups, how the
menu and a file combine, the nine sample files, and `sim/flt.py make`.

File references (`file:line`) are to 87b8f40. Those in section 16, and in
a paragraph marked "Part B", are to this branch at 9c86d05: the fork's own
files, and the fork's lines in upstream's.

## 1. Why

Mike's diagnostic suite has a cartridge dead test that runs with no RAM and
names bad chips. He won't pull or swap chips on his 400, 800 and 800XL to
see how it handles faults, so faults are simulated in the suite's
`tools/sim.py`. That model has been wrong at times (POKEY's init mode is a
recent example). A second opinion that runs the real cartridge image on
the core's CPU, ANTIC, GTIA, POKEY and PIA, cycle by cycle, can catch what
the Python model gets wrong.

The result is a separately named core, `Atari800_Faults.rbf`, beside the
normal `Atari800_*.rbf` in `_Computer`. Faults are picked on a "Faults"
page in the OSD. With no fault picked it behaves as the normal core.

The core's chips are models too (Mark Watson's VHDL): closer to the
hardware than sim.py in timing, but not the hardware. Where the core and
sim.py disagree, the Altirra Hardware Reference Manual or a real machine
decides, not either model.

## 2. The design in short

- One new VHDL entity, `fault_inject`, in a new file
  `rtl/common/a8core/fault_inject.vhd`, instantiated in `atari800core.vhd`.
  It sits between the address decoder's data mux (`MEMORY_DATA`) and the
  three things that read the Atari's bus: the CPU (`cpu6502` `DI`), ANTIC
  and GTIA (`MEMORY_DATA_IN`, for display and player/missile DMA). The
  HPS's DMA keeps reading the untouched `MEMORY_DATA`.
- The block is keyed by address and machine type, plus a three-bit tag
  saying where the byte came from (RAM, OS ROM, cartridge, the decoder's
  own empty read, other). The tag is set in `address_decoder.vhdl`, one
  line under each existing data select. It is the one thing the address can't tell on an XL/XE, where
  the same address can be RAM, OS ROM, BASIC or a cartridge.
- Three kinds of fault need more than the read path, and get small taps in
  `atari800core.vhd` beside the chips' instances: no POKEY (its write
  enable held off), the POKEY timer faults (IRQEN bits cleared on the way
  in) and the PIA faults (its enables held off, or an address line forced).
  No chip's own file changes.
- Faults are chosen in the OSD with the 15 free status bits: two slots,
  one RAM fault and one chip or ROM fault at a time, so the dead test's
  no-RAM ROM phase can meet a chip fault, as most of `tools/deadtest.py`'s
  `rid-*` checks do. The choice is latched at the Atari's reset
  (`areset`), as the machine type already is, by a second small entity,
  `fault_config` (`rtl/fault_config.vhd`). It also clears a saved fault at
  core load and makes the page's menu masks (section 6).
- The core keeps the name `ATARI800` in CONF_STR (Main_MiSTer's disk,
  cartridge, tape and XEX support depends on it), gets its own settings
  file (`v,90` in CONF_STR: `ATARI800_v90.CFG`) and a marker in the OSD
  title. Only the `.rbf` name changes: a new Quartus revision,
  `Atari800_Faults`, defines a Verilog macro that switches the Faults page
  and the latch on. Without the macro the same sources build the upstream
  core: the fault config is a constant 0 and synthesis removes the block.
- **Part B (section 16).**
  - The choice is no longer 16 bits. It is a 224-bit fault vector, one
    byte field per fault, and the menu's two slots are turned into it
    (`menu_to_wide`).
  - A faults file (`.flt`, 48 bytes) loaded from the Faults page sets any
    number of faults at once. A third entity, `fault_file`
    (`rtl/fault_file.vhd`), takes it into registers and refuses a wrong
    file whole. Main_MiSTer remembers the file and sends it again at
    every core load, so a popup says when a file is in force.
  - `fault_inject` has seven more taps: the write enables of ANTIC and
    GTIA, RDY into the CPU, the PIA's port B into the MMU, GTIA's colour,
    the console speaker and POKEY's serial out. The audio mute is in
    `Atari800.sv`.
- **The scout's part 1 (section 17).** The vector is 320 bits, the whole
  `.flt` body, and version 2 of the file sets four more taps: the
  keyboard's KR1/KR2 into POKEY, the sticks into the PIA's port A, and
  the console keys and triggers into GTIA. Chip codes 24 and 25 put ANTIC
  and GTIA not there on the menu.
- **"Chip 2" (2026-12-24, section 6).** A third slot: a second chip fault
  from the menu, with the same list.

## 3. Licence

`COPYRIGHT_NOTICE`: Mark Watson's VHDL (the chips, `atari800core.vhd`,
`address_decoder.vhdl`) may be used for non-commercial purposes, in source
and binary form and in derived works; commercial use or sale needs his
permission. This fork is non-commercial: a private test tool. Peter
Wendrich's CPU files are used "as part of the Atari800 core" with his
permission; the fork doesn't touch them and stays the Atari800 core.
`Atari800.sv` and `sys/` are GPL (v2 or later), `rtl/hps_ext.v` GPL v3. The
Altirra ROMs in `altirra/` keep their own licence (`altirra/readme.html`).

So: every header and `COPYRIGHT_NOTICE` stay as they are;
`fault_inject.vhd` gets a header in the same terms (derived from Mark
Watson's Atari800 core, non-commercial use only); the `.rbf` is never sold
or bundled with anything sold.

## 4. The core as it stands

### 4.1 The read path

```
 SDRAM_DO, chip DATA_OUTs
          |
   address_decoder "mmu1" (atari800core.vhd:612)
          |  MEMORY_DATA_INT -> MEMORY_DATA (address_decoder.vhdl:1798)
          v
     MEMORY_DATA --+--> PBI_SNOOP_DATA (atari800core.vhd:387)
                   |      -> DMA_MEMORY_DATA (atari800core_simple_sdram.vhd:475)
                   |      -> HPS_DMA_DATA_IN (atari800top.vhd:520)
                   |      -> ioctl_din on dma_ready (Atari800.sv:415)
                   +--> cpu6502 DI (atari800core.vhd:414)
                   +--> antic1 MEMORY_DATA_IN (:433)
                   +--> gtia1 MEMORY_DATA_IN (:783)
```

- The decoder serves one master at a time (its state machine,
  `address_decoder.vhdl:700`): ANTIC first, then the CPU, the PokeyMax
  sample and SID engines, the HPS's DMA, cartridge flash. A read is taken
  in the cycle its ready line is high: `MEMORY_READY_CPU` (`cpu.vhd`
  enables the 6502 only then), `MEMORY_READY_ANTIC`, or `MEMORY_READY_DMA`
  (`Atari800.sv:415` takes the byte on `dma_ready`). No two are high in the
  same cycle.
- The data mux (the process ending at `:1798`) starts from RAM where
  `has_ram` (`:1145`) and a `case` on the address's high byte overrides it:
  the I/O pages $D0-$D7 (`:1189` on), the self-test ROM (`:1313`), the
  cartridge and BASIC at $8000 and $A000 (`:1345`, `:1371`), the OS ROM at
  $D800, $C000 and $E000 (`:1425`, `:1472`, `:1504`), then PBI and freezer
  takeovers (`:1539`, `:1545`). On the MiSTer the ROMs live in SDRAM
  (`ROM_IN_RAM` = 1), so RAM, ROM and cartridge bytes all arrive on
  `SDRAM_DATA`; only the branch taken tells them apart.
- Empty reads already float: where nothing answers, the decoder returns
  `last_bus_reg` (`:1156`, `:1201`, `:1217` and others), the last byte that
  crossed the bus on a CPU or ANTIC cycle (`:365-377`). After an absolute
  read that is the address's high byte, as on the real bus.
- The chips' registers:
  - GTIA: collision registers $D000-$D00F (`gtia.vhdl:1992`); GTIA decodes
    5 address bits, so they repeat every $20 up page $D0.
  - POKEY: the PokeyMax wrapper (`pokeymax/pokeymax.vhdl`, its first
    `pokey` at `:526`). With the OSD's PokeyMax "Off/Mono" (the default) all
    of $D200-$D2FF is that one POKEY, 4 address bits: RANDOM $D20A, IRQEN
    (write) and IRQST (read) $D20E.
  - PIA: `ADDR => PBI_ADDR_INT(1 downto 0)` (`atari800core.vhd:504`); 0 is
    PORTA or DDRA, 1 PORTB or DDRB, 2 PACTL, 3 PBCTL, which is what A0 on
    its RS1 (pin 35) and A1 on its RS0 (pin 36) give on the real board. Bit
    2 of a control register picks the port (1) or the direction register
    (0); after reset it is 0 (`pia.vhdl:143`).
  - ANTIC: 4 address bits; VCOUNT is $D40B.

### 4.2 Where the HPS meets the Atari's bus

- Downloads (OS and BASIC ROMs, cartridges, executables (.xex), the SDRAM
  erase at start) and uploads (cartridge flash saves) go through the
  decoder's DMA port and come back through `PBI_SNOOP_DATA`.
- PBI/HSIO disk access moves sectors between the HPS and Atari RAM through
  the same DMA port, in both directions.
- SIO and tape reach POKEY's serial pins (`sio_handler`, `tape_handler` in
  `atari800top.vhd`), not its registers.
- `hps_ext.v` carries reset, pause and cartridge selection one way and
  `atari_status1-3` the other. Main_MiSTer reads no OSD status bits for
  this core; it reads `atari_status`.

### 4.3 Machine type and reset

`Atari800.sv:839` latches the machine type, RAM size and video standard
while `areset` is high. `areset` (`atari800top.vhd:259`) is high while the
SDRAM starts and whenever the HPS resets the Atari (`set_reset`): at core
load, on "Reset (Detach All)", and on a cold reset, F10 or the OSD's "Cold
Reset (F10)", which goes to Main_MiSTer as a hot key and comes back as
`set_reset`. A cartridge mount does it too, with "On cart (u)mount:
PwrReset" (the default). A warm reset (F9) goes to Main_MiSTer as a hot
key too, and its `reboot_800` (`support/atari8bit/atari800.cpp`) picks
the register. It sends `REG_RESET_RNMI` (`set_reset_rnmi`, an RNMI that
leaves `areset` low) only while `atari_status1` bit 3 (`mode800`) is set,
and `REG_RESET` otherwise. So on a 400/800 F9 leaves `areset` low, and on
an XL/XE F9 raises it: a real reset, as the XL's own Reset key is (ruling
FR8). The fault choice is latched the same way (section 6).

### 4.4 The OSD: what is free

`status` is 128 bits. Counting every `O[...]`, `R[...]` and `status[...]`
in `Atari800.sv` (not `R[7:0]` at `:772`, which is the video mixer's red,
not a status bit), these are free:

- 1 (alone among the low bits; better left to upstream)
- 107, 108, 109
- 116 to 127

That is 15 usable bits. `status_menumask` is 16 bits and uses 0 to C; D,
E and F are free. Pages P1 to P5 are taken; P6 is free (Main_MiSTer allows
P1 to P9).

**Part B.** The Faults page took the 15 bits and the three mask bits, so
none is left: the faults file has no option line and no masked line. Its
file entry takes no status bit. It takes ioctl index 1, the one free
single-digit index (0 and 2 to 9 are taken or reserved by upstream, 7 for
the SID data; Main_MiSTer reads one index character after `FC`). Ruling
PB13 has Main_MiSTer's lines for it. Status bit 1 was still free and left
to upstream until v0.9 took it (20.2).

**The second chip line (2026-12-24).** With no bit free, "Chip 2" takes
106:102 from upstream's PokeyMax PSG options (99 to 106), in the faults
build only: section 6. v0.9 put its RAM boards on the other three. **v0.10
moved them all:** the RAM lines have 106:99, Chip2 120:116, RAM bank 15:13,
Empty reads 36:35 (section 21). One bit is left in the test core, 37.

## 5. Where each fault goes

### 5.1 The block

```vhdl
entity fault_inject is
generic (CYCLES_PER_SECOND : natural := 1789772;      -- ENABLE_179 pulses in a second (1.7897725 MHz)
         CYCLES_PER_MS     : natural := 1790);        -- ... in a millisecond (part 1: the worn sticks)
port (
  CLK, RESET_N   : in  std_logic;                     -- RESET_N is areset_n: low while areset is high
  FAULTS         : in  fault_vec;                     -- the 224-bit fault vector; all 0: no fault (16.1)
  ATARI800MODE   : in  std_logic;                     -- 1: 400/800
  ADDR           : in  std_logic_vector(15 downto 0); -- PBI_ADDR_INT (the decoder's addr_next)
  READ_SOURCE    : in  std_logic_vector(2 downto 0);  -- the tag of 5.2
  CART_OFFSET    : in  std_logic_vector(22 downto 0); -- SDRAM_ADDR on a cartridge read
  DATA_IN        : in  std_logic_vector(7 downto 0);  -- MEMORY_DATA(7 downto 0)
  DATA_OUT       : out std_logic_vector(7 downto 0);  -- to the CPU, ANTIC and GTIA
  CPU_READY      : in  std_logic;                     -- MEMORY_READY_CPU
  ANTIC_READY    : in  std_logic;                     -- MEMORY_READY_ANTIC
  ENABLE_179     : in  std_logic;                     -- ANTIC_ENABLE_179, the machine cycle: the seconds counter
  CPU_WRITE_N    : in  std_logic;                     -- R_W_N
  WRITE_DATA     : in  std_logic_vector(7 downto 0);  -- WRITE_DATA(7 downto 0), the chips' input
  POKEY_WR_IN    : in  std_logic;
  POKEY_WR_OUT   : out std_logic;
  POKEY_DATA_OUT : out std_logic_vector(7 downto 0);
  PIA_RD_IN      : in  std_logic;
  PIA_WR_IN      : in  std_logic;
  PIA_RD_OUT     : out std_logic;
  PIA_WR_OUT     : out std_logic;
  PIA_ADDR_OUT   : out std_logic_vector(1 downto 0);
  ANTIC_WR_IN    : in  std_logic;                     -- antic1's write enable
  ANTIC_WR_OUT   : out std_logic;
  GTIA_WR_IN     : in  std_logic;                     -- gtia1's write enable
  GTIA_WR_OUT    : out std_logic;
  RDY_IN         : in  std_logic;                     -- ANTIC's RDY to the CPU: '1' lets it run
  RDY_OUT        : out std_logic;
  PORTB_IN       : in  std_logic_vector(7 downto 0);  -- the PIA's port B
  PORTB_OUT      : out std_logic_vector(7 downto 0);  -- to the MMU
  COLOUR_IN      : in  std_logic_vector(7 downto 0);  -- GTIA's colour
  COLOUR_OUT     : out std_logic_vector(7 downto 0);
  SPEAKER_IN     : in  std_logic;                     -- GTIA_SOUND, the console speaker: '0' at rest
  SPEAKER_OUT    : out std_logic;
  SEROUT_IN      : in  std_logic;                     -- POKEY's serial out: '1' idle
  SEROUT_OUT     : out std_logic;
  KBD_SCAN       : in  std_logic_vector(5 downto 0);  -- part 1: POKEY's KEYBOARD_SCAN
  KBD_IN         : in  std_logic_vector(1 downto 0);  -- KEYBOARD_RESPONSE into POKEY: KR1, KR2; '0' pressed
  KBD_OUT        : out std_logic_vector(1 downto 0);
  STICK_IN       : in  std_logic_vector(7 downto 0);  -- PORTA_IN into the PIA; '0' pressed
  STICK_OUT      : out std_logic_vector(7 downto 0);
  CONSOL_IN      : in  std_logic_vector(3 downto 0);  -- CONSOL_IN into GTIA; '1' pressed
  CONSOL_OUT     : out std_logic_vector(3 downto 0);
  TRIG_IN        : in  std_logic_vector(3 downto 0);  -- GTIA_TRIG_MERGED into GTIA; '0' pressed
  TRIG_OUT       : out std_logic_vector(3 downto 0)
);
end fault_inject;
```

This is the entity as the scout's part 1 left it: 45 ports and two
generics. Its history:

- **The first build** differed from the first design in four ways. The
  tag is three bits (5.2). `ENABLE_179` and two generics,
  `CART_BYTE_OFFSET` and `LATE_CYCLES`, served the cartridge byte and the
  "from 30s" entries (section 14, answers 4 and 6). `CPU_DO` went, since a
  write's byte comes from `WRITE_DATA`, which is what the decoder's own
  `last_bus_reg` takes.
- **Part B** replaced the 16-bit `CONFIG` port with `FAULTS` (ruling PB1)
  and added the fourteen ports from `ANTIC_WR_IN` down (Part B plan,
  Task 5). Both old generics are gone, and `LATE_30S` left the package.
  The cartridge byte's offset is a field of the vector, `F_CART_BYTE`.
  One seconds counter, divided from `ENABLE_179` by `CYCLES_PER_SECOND`,
  times every late fault (16.8).
- **The scout's part 1** added the nine ports from `KBD_SCAN` down and
  the generic `CYCLES_PER_MS` (section 17).

The same file holds the package `fault_inject_pkg`: the tag and menu
codes, `make_config` and `lfsr_next`, and, from Part B, the vector's
fields, the `.flt` format's constants, `byte_mask`, `any_fault`,
`menu_to_wide` and `merge_faults` (`fault_inject.vhd:16-187`).

In `atari800core.vhd`:

- `cpu6502`: `DI => MEMORY_DATA_F`; `antic1` and `gtia1`:
  `MEMORY_DATA_IN => MEMORY_DATA_F`. `PBI_SNOOP_DATA <= MEMORY_DATA` stays
  as it is.
- `pokeym`: `WR_EN => POKEY_WRITE_ENABLE_F`, `DATA_IN => POKEY_DATA_IN_F`.
- `pia1`: `EN => PIA_READ_ENABLE_F`, `WR_EN => PIA_WRITE_ENABLE_F`,
  `ADDR => PIA_ADDR_F`.
- `SDRAM_ADDR` is an out port of `atari800core`; for `CART_OFFSET`, mmu1's
  `SDRAM_ADDR` goes to an internal signal, `SDRAM_ADDR_INT`, that drives
  the port (two lines). The block takes mmu1's combinational value, never
  a registered copy downstream. Only the cartridge fault uses it.
- **Part B's taps** (Part B plan, Task 6; the lines are in 16.7):
  `cpu6502` `RDY => ANTIC_RDY_F`; `antic1` `WR_EN =>
  ANTIC_WRITE_ENABLE_F`; `gtia1` `WR_EN => GTIA_WRITE_ENABLE_F` and
  `COLOUR_out => COLOUR_RAW`; `pokeym` `SIO_OUT1 => SIO_TXD_RAW`;
  `GTIA_SOUND_RAW <= not(CONSOL_OUT(3));`; and `PORTB_OPTIONS <=
  PORTB_OUT_F;` in the process that feeds the MMU. Seven lines stay raw
  (16.10).
- The instance is `fault1` (`atari800core.vhd:748-761`), with `RESET_N =>
  RESET_N` (the core's `areset_n`), `FAULTS => FAULT_CONFIG` and
  `ENABLE_179 => ANTIC_ENABLE_179`. It has no generic map:
  `sim/check_static.py wiring` forbids one, and checks every association
  above, all 45.
- A port, `FAULT_CONFIG : IN STD_LOGIC_VECTOR(319 downto 0) := (others =>
  '0')`, on `atari800core` (`:203`), `atari800core_simple_sdram` (`:169`)
  and `atari800top` (`:110`). It was 16 bits wide before Part B, and 224
  until the scout's part 1. It is a
  plain vector, not the package's subtype, on every port `Atari800.sv`
  touches (ruling PB11). The default keeps any other user of those
  entities compiling unchanged. (The 5200 core uses `address_decoder` but
  not `atari800core`.)

With `FAULTS` = 0 every output equals its input.

Timing: `DATA_OUT(i)` is `(DATA_IN(i) and keep(i) and not (top(i) and
DATA_IN(7))) xor flip(i)` (`fault_inject.vhd:896-898`). `keep`, `flip`
and `top` are decoded from `ADDR`, `READ_SOURCE`, `CART_OFFSET` and the
registered fields, in parallel with the decoder's own mux, so `DATA_IN`
meets one LUT as written. Quartus mapped the first build's `DATA_IN` to
`DATA_OUT` through two LUT levels, and that is accepted (ruling FR6): a
`keep` attribute would force one level, but leaves logic behind when
`FAULTS` is 0 and so breaks the rule above. The build compares the
`clk_sys` slack with a macro-off build (section 10).

**Part B.** The new read faults make the path from `ADDR`, `READ_SOURCE`
and `CART_OFFSET` into `keep` and `flip` about two LUT levels longer
(Part B Task 4's carry in the ledger). The full build of 34dbaaa measured
it, with `report_timing -setup -through` on `fault1`'s cells (10.2 has
the table):

- No path through `fault1` is short. The worst has 4.967 ns of slack,
  which is more than the clock's own worst path has (4.831 ns, upstream's
  SDRAM hand-off, not through `fault1`).
- `DATA_IN` to `DATA_OUT` is one LUT in this build (`DATA_OUT[3]`,
  0.081 ns of cell delay). The worst path through a `DATA_OUT` cell has
  8.040 ns of slack on the 34.919 ns clock. The longer decode of `keep`
  and `flip` runs beside the decoder's mux and is never the late input.
- So the carry's remedy (per-source registers for steps 3 to 5, a
  registered noise vector) was not needed and was not applied.

### 5.2 The read-source tag

A new out port on `address_decoder`:
`READ_SOURCE : out std_logic_vector(2 downto 0)`, valid in the cycle
`MEMORY_READY_CPU` or `MEMORY_READY_ANTIC` is high. It has three bits, not
the two first planned: answer 12 (section 14) needs the block to see the
decoder's own empty reads, and a two-bit tag can't carry a fifth value.

| Tag | Source | Set on |
|---|---|---|
| `000` | other | a chip's register (GTIA, POKEY, PIA, ANTIC), BASIC, the PBI ROM, the PBI and freezer takeovers, VBXE, memac, an `x"ff"` cartridge read, and RAM outside the base 64K |
| `001` | base RAM | the `has_ram` branch, as `"00" & not(or_reduce(extended_bank(8 downto 2)))`: `001` in the base 64K, `000` in the 130XE's and Axlon's extra banks |
| `010` | OS ROM | the OS ROM at $C000, $D800 and $E000-$FFFF, and the self-test ROM at $5000 |
| `011` | cartridge | `emu_cart_int_d_out`, at $8000 and at $A000 |
| `100` | the decoder's own empty read | every `last_bus_reg` read: no RAM at the address, $D1, $D5, $D6/$D7 with nothing there, and POKEY undriven |

In the data-mux process, `READ_SOURCE <= "000";` sits with the other
defaults. Then one tag line goes directly under each of the 39 byte
assignments to `MEMORY_DATA_INT` in the Atari (`system=0`) section. No
logic moved. `sim/check_static.py tags` fails on a byte assignment with no
tag under it, so a branch that upstream adds later can't slip through
(section 12). The tags are literals, with no package: `files5200.qip`
compiles the decoder without `fault_inject.vhd`. The 5200 core's instance
leaves the new port open.

**The Axlon RAM sizes.** With RAM 800 "4MB(Axlon)" or RAM XL "4MB(Axlon)",
$4000-$7FFF is the Axlon bank window and is always tagged `000`. A RAM
fault on bank 2 has no effect there. Pick another bank, or another RAM
size.

Why a tag and not the address: on an XL/XE, $A000 is a cartridge, BASIC or
RAM by RD5 and PORTB bit 1; $C000 and $D800 are OS ROM or RAM by PORTB bit
0; $5000 is self-test ROM or RAM; and the cartridge's RD4 isn't visible
outside the decoder at all. The decoder already decides all of it.
Repeating its rules a second time would drift from it.

### 5.3 The faults

"Empty read" is defined in 5.4. sim.py's bit numbers are 1-based (`BIT 5`
is D4); the OSD names bits D0-D7.

RAM slot: reads with `READ_SOURCE` = RAM, in the chosen bank (by address,
bank = `ADDR(15 downto 14)` + 1) or in all four.

| Fault (OSD) | sim.py | What the CPU, ANTIC and GTIA see | Where |
|---|---|---|---|
| Bit stuck at 0 or 1 | `--stuck BANK:BIT:LEVEL` | that bit reads 0 (or 1) on every read in the bank | read path |
| Bank missing | `--hole LO-HI`; All banks: `--ram 0` | every read in the bank is an empty read; what was written is never seen | read path |

Chip slot:

| Fault (OSD) | sim.py | What the CPU, ANTIC and GTIA see | Where |
|---|---|---|---|
| OS $D800 / $E000 / $F000 chip out | `--nochip D800`, `--nochip E000` | 400/800 only (ignored on an XL/XE): OS ROM reads in $D800-$DFFF, $E000-$EFFF or $F000-$FFFF are empty reads | read path |
| OS $C000 / $D800 / $E000 / $F000 bit flaky | `--romflaky LO-HI:BIT` | the chosen bit reads inverted on a random half of the OS ROM reads in $C000-$CFFF (an XL/XE's), $D800-$DFFF, $E000-$EFFF or $F000-$FFFF | read path |
| POKEY out | `--nopokey` | $D200-$D2FF reads are empty reads; POKEY's write enable is held off, so it keeps its reset state: no sound, no timers, no IRQ, no serial output | read path, `POKEY_WR_OUT` |
| POKEY RANDOM+T1 dead | `--pokeydead` | RANDOM ($D20A and mirrors) reads $FF; IRQEN bit 0 is cleared on its way into POKEY, so timer 1 never sets IRQST bit 0 nor raises an IRQ; timers 2 to 4 run | read path, `POKEY_DATA_OUT` |
| POKEY timer 4 dead | `--pokeyt4dead` | IRQEN bit 2 cleared on its way in: IRQST bit 2 never set, no timer 4 IRQ; RANDOM and timer 1 work | `POKEY_DATA_OUT` |
| PIA DDRs read $FF | `--piadead` | $D300 and $D301 (and mirrors) read $FF while that port's control register bit 2 is 0 (the direction register selected); the block keeps its own copy of the two bits from writes to $D302 and $D303; ports and control registers work | read path |
| PIA out | `--nopia` | $D300-$D3FF reads are empty reads; the PIA's read and write enables are held off, so it keeps its reset state (PORTB $FF: an XL/XE's OS ROM stays in, BASIC out) | read path, `PIA_RD_OUT`, `PIA_WR_OUT` |
| PIA A0 pin at 0 / 1 | `--piaa0 0`, `--piaa0 1` | the PIA's address bit 0 (A0, its RS1, pin 35) forced, for reads and writes: $D300 = $D301 and $D302 = $D303 | `PIA_ADDR_OUT` |
| PIA A1 pin at 0 / 1 | `--piaa1 0`, `--piaa1 1` | address bit 1 (A1, RS0, pin 36) forced: $D300 = $D302 and $D301 = $D303; at 0 the control registers can't be written and stay 0 from reset | `PIA_ADDR_OUT` |
| GTIA collisions dead | `--gtiadead` | the 16 collision registers ($D000-$D00F and their mirrors every $20) read 0 in their low four bits. sim.py zeroes only P0PF-P3PF (section 14) | read path |
| VCOUNT stuck at 0 / 200 | `--vcountstuck 0`, `--vcountstuck 200` | $D40B (and every $10 up the page) reads 0 or 200; ANTIC's own counter, its NMIs, WSYNC and the video timing go on | read path |
| VCOUNT tops at 128 | `--vcounttop 128` | $D40B reads the smaller of VCOUNT and 128 | read path |
| Cart byte varies | none | one byte of the cartridge image (`CART_OFFSET` and `READ_SOURCE` = cartridge) reads a new random byte each time (section 14, answer 4). The menu's offset is the constant `CART_BYTE`, 16#2BEFF#: bank 21 $BEFF. A faults file gives its own, in `F_CART_BYTE` (16.2) | read path |
| PIA A1 at 0 / 1 from 30s | `--piaa1 0 --piaaat 30`, `--piaa1 1 --piaaat 30` | as "PIA A1 pin at 0 / 1", but only once the seconds counter reads 30 (Part B; `F_PIA_LATE` = 30): 30 x 1,789,772 = 53,693,160 machine cycles (`ENABLE_179` pulses: 30 s on NTSC, 30.3 s on PAL) since the last reset that raised `areset`. That is machine time, the same at any CPU speed. Before that the PIA works (section 14, answer 6) | `PIA_ADDR_OUT` |

The POKEY and PIA taps go beyond sim.py, which has no IRQs and no PIA
outputs, toward the hardware: a real dead timer raises no IRQ, and a
missing PIA switches no banks. sim.py's register reads come out the same.

**Part B.** These two tables are the menu's faults. `menu_to_wide` turns
each pick into fields of the fault vector (`fault_inject.vhd:296-362`),
and the block acts on the fields. A faults file can set the same fields
more freely (a mask of bits, a mask of banks, several chips at once), and
the fields the menu can't reach: the faults N1 to N14 of 16.7.

### 5.4 Empty reads

The OSD's "Empty reads" decides what an empty read (RAM bank missing, an
OS chip out, POKEY out, PIA out, and from Part B "GTIA not there" and
"ANTIC not there") returns:

- **Like hardware** (the default): on a 400/800 a random byte per read
  (Mike's real 800 reads varying data in every bit where a chip is out,
  "BITS VARY 0-7"); on an XL/XE $FF (its data bus's pull-ups, the suite's
  record from Altirra's help, as sim.py's docstring has it).
- **Last bus byte**: the last byte on the bus, from the block's own copy of
  the decoder's `last_bus_reg`, kept from the faulted bus (the CPU's
  writes, and the reads as the CPU and ANTIC saw them). After an absolute
  read that is the address's high byte, sim.py's default (`--emptyread
  addr`). When ANTIC's DMA comes between the operand fetch and the read,
  it is ANTIC's last byte, as on a real bus (sim.py's `--dmabus` effect).
- **$FF**: sim.py's `--emptyread ff`.
- **Random**: a random byte per read on both machines, sim.py's
  `--emptyread noise`.

The core's own empty reads (no RAM above the configured size, unused I/O
pages; tag `100`) keep the decoder's `last_bus_reg` while no fault is on.
With any fault on they follow this setting too (section 14, answer 12;
`fault_inject.vhd:810`). The first design said they never did; answer 12
changed that before the first build.

**Part B.**
- "Any fault" is `any_fault` of the latched vector: some byte set, other
  than a "value only" one (`fault_inject.vhd:282-294`, `:677`). A flag
  that changes only an output counts (SEROUT dead, video off, PB0 low,
  RDY held, the audio mute), and so does an encoding that does nothing
  (16.9; rulings PB16, PB24).
- The setting is the vector's `F_EMPTY`. While a faults file with any
  byte set is loaded, it is the file's and the menu's line is ignored
  (16.5; ruling PB21).
- "Like hardware" reads a random byte on the 130XE configuration too
  (N13, 16.6).

### 5.5 What stays out

- ROM contents (sim.py's `--rompoke`, `--romchip`, `--swapchips`,
  `--romstuck`, `--romfill`): no RTL needed. Make the 10K or 16K image in
  Python (a byte changed, the $E000 and $F000 4K swapped, one chip from
  another set, a bit ANDed or ORed throughout) and load it on the OSD's
  Hardware & OS page ("OS 10K (400/800)" or "OS 16K"), or as
  `games/ATARI800/boot2.rom` / `boot0.rom`. The core runs the OS loaded
  last in the OSD, unless "Use bootX.rom" puts a home-folder `bootN.rom`
  in its place at the core load (11.1).
- The ROM board's wiring (`--sockets`, `--fight`), `--romalias`,
  `--mirror`, `--leak`, the 130XE's extended banks (`--stuck xN`) and a
  bit that settles (`--romflaky LO-HI:BIT:N`): not built. A fault that
  starts later was on this list. It is built: `--piaaat` as the menu's
  "from 30s" entries (section 14, answer 6), and from Part B a RAM bit
  that turns flaky after a number of seconds (N10, 16.7).
- **Part B:** a bit stuck throughout the OS ROM (`--romstuck`) no longer
  needs a made image: `F_OS_STUCK0` and `F_OS_STUCK1` in a faults file do
  it on every OS ROM read (N2, 16.7). The other ROM-content faults above
  still take an image.
- A chip failing inside rather than at its registers (a sound channel
  that won't play, ANTIC DMA that fails): sim.py has no model to compare
  with.

## 6. The OSD menu

**Part B.** This section is the menu, and it still works as written, with
three changes that the paragraphs below mark:
- The page has one more entry, "Load faults", and CONF_STR an `I` entry
  for the popups.
- What is latched is a 224-bit fault vector: the faults file's fields
  merged with the menu's picks (16.5). The 16-bit `CONFIG` survives only
  as the menu's own fields, in `make_config`'s order, on their way into
  `menu_to_wide`.
- "None" in every slot means "no menu pick", not "no faults". A loaded
  file may be in force; the popup at each reset says so (16.4).

Fields, all 0 = no fault:

| Status bits | Field | Values |
|---|---|---|
| 127:123 | Chip fault (OSD label "Chip") | 0 None; 1-3 OS $D800 / $E000 / $F000 chip out; 4-7 OS $C000 / $D800 / $E000 / $F000 bit flaky; 8 POKEY out; 9 POKEY RANDOM+T1 dead; 10 POKEY timer 4 dead; 11 PIA DDRs read FF; 12 PIA out; 13-14 PIA A0 pin at 0 / 1; 15-16 PIA A1 pin at 0 / 1; 17 GTIA collisions dead; 18 VCOUNT stuck at 0; 19 VCOUNT stuck at 200; 20 VCOUNT tops at 128; 21 Cart byte varies; 22-23 PIA A1 at 0 / 1 from 30s (section 14, answer 6); 24 ANTIC not there; 25 GTIA not there (the scout's part 1, 17.3); 26-31 spare |
| 120:116 | Second chip fault (OSD label "Chip2") | the same codes as 127:123 |
| 122:121 | RAM fault | None, Bit stuck at 0, Bit stuck at 1, Bank missing |
| 15:13 | RAM bank | All, 1 $0000-$3FFF, 2 $4000-$7FFF, 3 $8000-$BFFF, 4 $C000-$FFFF (5-7 unused, taken as All) |
| 36:35 | Empty reads | Like hardware, Last bus byte, $FF, Random |
| 109:107 | Data bit | D0 to D7: the stuck RAM bit, and the flaky OS bit |

Chip codes 1 to 25 are a fault and 26 to 31 are None (1 to 23 and 24 to
31 until the scout's part 1; since v0.6 all of 1 to 31 are faults, and RAM
bank has two more values: section 19). Since Part B it is
`menu_to_wide` that reads the codes (`fault_inject.vhd:328-357`);
`fault_inject` sees only the vector.

Three slots: one RAM fault and two chip faults at once from the menu (a
faults file has no such limit). They share the data
bit, so a stuck RAM bit and a flaky OS bit together are the same bit
number. The chip list is 26 entries long to step through; it is grouped by
chip, but for ANTIC and GTIA not there, added last (part 1) so that the
codes before them keep their numbers.

**"Chip 2" (2026-12-24; Mike: two chip error lines with the same
options).**
- **The bits.** The page's 15 were all used, so its five come from options
  this core doesn't need: the PokeyMax PSGs' (106:99; the diag's set-up is
  PokeyMax Off/Mono, where they are greyed out). It takes 106:102, next to
  the data bit (since v0.10 it has 120:116, and 106:99 are the RAM lines':
  section 21). With the macro, `Atari800.sv` leaves
  the five PSG entries out of CONF_STR and ties their signals to what
  status 0 gives, so an old saved setting can't act. Without the macro the
  source is as it was. The settings file is this core's own
  (`ATARI800_v90.CFG`, section 9), so a pick saved here never reaches the
  normal core's PSG options.
- **The logic.** `fault_config` puts each line through `menu_to_wide`,
  with the same RAM, data bit and empty-reads fields, and joins them with
  `merge_faults(Chip2's, Chip's)`, the merge a file uses (16.5) with
  "Chip" in the menu's place. Flags add up; for `F_VCOUNT` and each half
  of `F_PIA_SEL` (A1 with its `F_PIA_LATE`) "Chip" is used if it sets
  them, else "Chip2". That merge keeps one side's OS flaky group, so its
  part bits, `F_OS_FLAKY_AT`, are then ORed: the data bit is shared, so
  two flaky picks are both parts flaky in that bit. A file is merged after
  this, by 16.5's rules, with the two lines as "the menu".
- **Around it.** The clear at core load zeroes its bits too, `fault_ok`
  waits for them, and masks E and F follow either line.
- **The label.** "Chip2" with v0.8's 21-character "Exp Bank Select Stuck"
  is 27 columns: whole, but without the space after the colon (FR11,
  below). It was "Chip 2" until then, with 20 at most (19.7). The options stay
  word for word "Chip"'s; `check_static.py confstr` allows this line 27.
- **Tests.** `tb_fault_config`'s `second_chip`: each code on line 2 alone
  against line 1 alone, all 1,024 pairs, the six pairs against their
  `.flt` files, the clashes, two picks with a file, the 130XE.
  `check_static.py`'s `bits` keeps 99-106 to one build's use each, and
  holds the five tied PSG values to what status 0 gives.
- **The build** (10.1's way, `d50f2c9`): no negative slack on any clock;
  the smallest is 0.131 ns (HDMI setup, upstream's; 0.207 in part 1).
  Worst through `fault1` 5.214 ns (5.563). `Atari800_Faults_20261224.rbf`,
  4,203,468 bytes, md5 `b9d4baf91de2a0db219d7c4450353da6`, version
  `faults 261224`.

The Faults page, inside `` `ifdef ATARI800_FAULTS `` in CONF_STR (no
commas or semicolons inside a label):

```
	"P6,Faults;",
	"P6-;",
	"P6-,  Test core: picks apply;",
	"P6-,  at F10 (XL/XE: F9 too);",
	"P6-;",
	"P6FC1,FLT,Load faults;",
	"P6-;",
	"P6O[122:121],RAM fault,None,Bit stuck at 0,Bit stuck at 1,Bank missing;",
	"hDP6O[15:13],RAM bank,All,1 $0000-$3FFF,2 $4000-$7FFF,3 $8000-$BFFF,4 $C000-$FFFF;",
	"P6O[127:123],Chip,None,OS $D800 chip out,OS $E000 chip out,OS $F000 chip out,OS $C000 bit flaky,OS $D800 bit flaky,OS $E000 bit flaky,OS $F000 bit flaky,POKEY out,POKEY RANDOM+T1 dead,POKEY timer 4 dead,PIA DDRs read FF,PIA out,PIA A0 pin at 0,PIA A0 pin at 1,PIA A1 pin at 0,PIA A1 pin at 1,GTIA collisions dead,VCOUNT stuck at 0,VCOUNT stuck at 200,VCOUNT tops at 128,Cart byte varies,PIA A1 at 0 from 30s,PIA A1 at 1 from 30s,ANTIC not there,GTIA not there;",
	"P6O[120:116],Chip2,<the same options, word for word>;",
	"hEP6O[109:107],Data bit,D0,D1,D2,D3,D4,D5,D6,D7;",
	"hFP6O[36:35],Empty reads,Like hardware,Last bus byte,$FF,Random;",
```

The `FC1` line and the `I` entry are Part B's (`Atari800.sv:209`, `:227`;
16.3, 16.4). The `I` entry is not a menu line, and it is not on the page:
it sits at CONF_STR's end (below). Main_MiSTer splits CONF_STR
on `;` and takes a popup's text from the first entry whose first character
is `I`, wherever it is (`user_io.cpp:2609-2628`, `show_core_info`). So
CONF_STR may hold only one such entry, and `sim/check_static.py
confstr` checks that: one with the macro, ours, and none without it.

The note is two short lines because a `-` text line doesn't scroll: menu.cpp
writes it after one space, and the OSD shows 28 columns, so each line here
is 25. "Picks apply at F10" is short for the rule below: the next reset that
raises `areset`, and F9 too on an XL/XE (ruling FR8).

An option line has to fit too (ruling FR11). menu.cpp writes " " + label +
":", pads to 28 columns and puts the value last. Above 26 columns for
1 + label + value, the space after the colon goes; above 27, it cuts the
label (" Chip fault" with "OS $D800 chip out" showed " Chip faul:"). So the
chip slot's label is "Chip", and the late entries read "PIA A1 at 0 from
30s" and "PIA A1 at 1 from 30s". Four values tie as the widest at 20
characters ("POKEY RANDOM+T1 dead", "GTIA collisions dead" and the two
"from 30s" entries): 1 + 4 + 20 = 25. `sim/check_static.py confstr` checks
every page 6 line.

Also inside the `ifdef`, at CONF_STR's end, after upstream's `J` entry
(`Atari800.sv:222-231`): `"v,90;",` (section 9), the `I` entry, and the
last entry `"V,faults ",`BUILD_DATE` in place of `"V,v",`BUILD_DATE`.

**No non-drawn line before a drawn row** (rulings PB31, PB32). Main_MiSTer
draws the menu in one loop and maps the highlighted row back to a CONF_STR
entry in another, and the two count differently (`menu.cpp`, master). The
display loop (`:2219-2496`) draws a row only for the types it knows: `P`,
`F`, `S`, `C`, `T`, `R`, `t`, `r`, `O`, `o` and `DIP` can be picked
(`:2284`, `:2315`, `:2392`, `:2424`, `:2438`, `:2235`), and `-` is a row
that can't (`:2488`). The selection loop (`:2644-2697`) counts every entry
that is on the page, not hidden and starts with `A` or above, except `f`
(`:2679`, `:2682`, `:2694-2695`). So `v`, `I`, `J` and `V` are counted and
draw nothing, and one of them ahead of a drawn row makes every row below
it pick the wrong entry. Upstream's `J` and `V` are harmless because they
come after its last row, and MiSTer's template puts its `v,0` there too.
The first faults build had `v,90` directly after `ATARI800;;`, and Mike
saw the result on his MiSTer (2026-11-30): every pick on the main page
was one row off. Part B's `I` entry sat ahead of the three reset rows and
would have moved those as well. Both are now after the `J` entry, and
`sim/check_static.py menumap` models the two loops for the main page and
pages 1 to 9, with every mask bit clear and every mask bit set, and fails
unless drawn row k is the entry the selection loop stops at for k. Where
they sit doesn't matter to their own readers: `parse_config` looks at
every entry for `v` (`user_io.cpp:489-796`, the `v` at `:693-700`), and
the popup takes the first `I` entry (`:2609-2628`).

Where that text shows, in Main_MiSTer's `menu.cpp` (master, 2026-11-27):
- **Not in the OSD's title.** The title bar shows CONF_STR's name,
  `ATARI800`, on the main page (`user_io_get_core_name()`), and the page's
  own name, "Faults", on page 6.
- **In the help line and the About page.** The `V` text goes after the name
  only into `OsdCoreNameSet`, which feeds the help line that scrolls along
  the main page's bottom and the About page (centred, up to 30 characters).
  Both read "ATARI800 faults 261128", whole. (Since v0.4: "ATARI800
  v260823 faults v0.4", 28 characters: upstream's release, then the
  fork's own version, which alone goes up with a build.) The help line starts to
  scroll after about 10 s with no key pressed (`helptext_timeouts`,
  10000 ms), on every page of the menu.
- `OsdSetTitle`'s limit (a character starts only below column 120) would
  cut that string after "26112". It never gets the string.

Lines that show only when they apply carry `h` and a mask digit: the line
shows while that bit of `status_menumask` is 1.

The masks, the latch and the clear at core load are in
`rtl/fault_config.vhd` (entity `fault_config`), which `Atari800.sv`
instantiates inside the `ifdef`. They are VHDL so that GHDL can test them
(`sim/tb_fault_config.vhd`). The Verilog mask and latch snippets this
section first carried were never added to `Atari800.sv`.

As built with Part B (`Atari800.sv:328-345`, `:360-366`, `:617-649`,
`:662`), in short:

```verilog
`ifdef ATARI800_FAULTS
wire   [2:0] fmask;        // the menu masks F, E, D
wire [127:0] fstatus_in;   // the status with the fault fields cleared, at core load
wire         fstatus_set;
wire [223:0] fault_cfg;    // the latched fault vector
wire [223:0] ffile_faults; // the loaded file's 28 field bytes, or 0. Declared here only
wire         finfo_req;    // a popup: one clock, its number on finfo
wire   [7:0] finfo;
wire         faudio_mute;  // the latched audio mute (N8)
wire fault_file_sel = ioctl_index == 8'd1;   // the faults file's download
`else
wire   [2:0] fmask = 3'd0; // and the others tied to 0 the same way; fault_file_sel = 1'b0
`endif
// hps_io:      .status_in(fstatus_in), .status_set(fstatus_set), .info_req(finfo_req), .info(finfo),
//              .status_menumask({fmask, menu_ntsc, ...})   F, E, D = bits 15, 14, 13
// after "wire areset;", inside the ifdef:
fault_file fault_file(.CLK(clk_sys), .ARESET(areset), .DOWNLOAD(ioctl_download & fault_file_sel),
	.WR(ioctl_wr), .DATA(ioctl_dout), .FILE_FAULTS(ffile_faults), .INFO_REQ(finfo_req), .INFO(finfo));
fault_config fault_config(.CLK(clk_sys), .ARESET(areset), .STATUS(status), .CONFIG(fault_cfg),
	.STATUS_IN(fstatus_in), .STATUS_SET(fstatus_set), .MENU_MASK(fmask),
	.FILE_FAULTS(ffile_faults), .XE(~menu_mode800 & (menu_ram == 4'd1)), .AUDIO_MUTE(faudio_mute));
// atari800top: .FAULT_CONFIG(fault_cfg)
```

`ffile_faults` has no `else` line: both its users are inside the `ifdef`,
and a constant nothing reads gave the `Atari800` revision an extra warning
10036 at Part B's analysis and elaboration. Task 8b's full build has no
such warning (10.2).

What `fault_config` does:

- **The masks,** from the live `status`, so the page follows a pick at
  once:
  - D, RAM bank: the RAM slot is not None.
  - E, Data bit: a RAM bit stuck at 0 or 1, or an OS bit flaky (chip 4-7, on
    either line).
  - F, Empty reads: a slot is not None, as `fault_inject` reads it:
    the RAM slot not 0, or a chip slot 1 to 25 (ruling FR10; 1 to 23
    until the scout's part 1). It shows
    for any fault because of answer 12: with a fault on, the core's own
    empty reads follow "Empty reads" too.
- **The latch:** on each clock with `areset` high, `CONFIG` takes the
  fault vector (`fault_config.vhd:158-169`). Part B made it three steps:
  1. The menu's part: `menu_to_wide` of the five fields in the order
     below, joined with "Chip2"'s (above), or all 0 while `fault_ok` is 0.
  2. `merge_faults` of the faults file's vector with it (16.5). The file
     is not gated by `fault_ok`: the clear below is for the menu's picks
     only.
  3. N13: on the 130XE configuration a "like hardware" `F_EMPTY` becomes
     "random" (16.6).
- **The clear at core load** (section 14, answer 9): Main_MiSTer's
  `user_io_init` holds status bit 0 high while it sends the saved
  settings, then drops it. At that first fall the block raises
  `status_set` for one clock, and `hps_io` takes `status_in`: the status
  with the fault fields (127:116, 109:107, 36:35, 15:13 and 1) zeroed. Main_MiSTer writes it back, so the
  page reads None. A later pulse of bit 0 (the OSD's "Reset (Detach All)")
  clears nothing.
- **`fault_ok`** (ruling FR9) rises once the slot fields, bits 127:116
  and 1, have read zero for `SETTLE_CLKS` clocks in a row after that clear was
  asked for, and then stays 1. The default is 2^20 clocks: 36.6 ms at
  28.636 MHz. Any slot bit at 1 restarts the count. The wait is for an MGL
  `<option>`: there Main_MiSTer sends the status with bit 0 already 0 and
  the low word first, so bit 0 falls while the upper words still hold
  zeros, and the saved slots arrive a few microseconds later. Without the
  wait a saved fault could be latched. Only the slots count: with every
  slot None the other fields do nothing.

The menu's fields inside the VHDL (`menu_cfg`, `fault_config.vhd:129-130`;
before Part B this was `CONFIG` itself): 15:11 chip fault, 10:9 RAM fault,
8:6 RAM bank, 5:3 data bit, 2:1 empty reads, 0 spare. `CONFIG` is now the
224-bit vector (16.1).

So a change on the page takes effect at the next reset that raises
`areset`: F10, the OSD's "Cold Reset (F10)", a cartridge mount, and on an
XL/XE F9 too (section 4.3, ruling FR8). On a 400/800, F9 is an RNMI and
changes nothing. A fault stays through every reset until it is changed.
A faults file's faults are latched by the same resets and no others.

CONF_STR grows by 894 bytes, from 3654 to 4548: 785 for the first build
and 109 for Part B's file entry, its `P6-;` and the `I` entry
(Main_MiSTer reads up to 10 KiB, and 2 KiB per entry; the chip line is
428). The scout's part 1 adds 31 to the chip line (",ANTIC not
there,GTIA not there"): 4579. "Chip 2" adds its line and the five PSG
entries go: 4817. `hps_io` keeps CONF_STR
in logic (`CONF_STR_BRAM=0`, a byte mux). `CONF_STR_BRAM=1` is no way out
if the fit gets tight: the block RAM is full (553 of 553 blocks).

## 7. Randomness

- A 32-bit Galois LFSR in `fault_inject`, polynomial x^32 + x^22 + x^2 + x
  + 1 (maximal length), advanced 8 steps on every `clk_sys` cycle (an
  8-step look-ahead: a small XOR network).
- It is never reset. Its power-up value is a nonzero constant, and a
  compare reloads that constant if it is ever all zero (the qsf has
  `ALLOW_POWER_UP_DONT_CARE ON`, so the guard costs nothing and removes
  the doubt).
- A read takes what the LFSR holds in its cycle: the low 8 bits for a
  random byte, bit 8 for a flaky bit (inverted when 1, so half the reads).
  Reads are at least a clock apart, so each read sees at least 8 new bits.
  That is the "per access" asked for.
- **Part B** uses more of the 32 bits, kept apart so the faults stay
  independent (`fault_inject.vhd:502-504`): bits 11:9 are the data bit
  the supply noise flips, and bits 30:16 are its draw (N11). A flaky RAM
  bit (N10) inverts on bit 8, as a flaky OS bit does; no read is both a
  RAM read and an OS ROM read.
- Free-running means each run differs, as a real floating bus does. If
  Mike would rather have repeatable runs (one FPGA run against another),
  the LFSR can step on reads only and reset with the Atari: a one-line
  change (section 14).
- sim.py's noise is Python's `random` with `--seed`; the two sequences
  will never match. Compare outcomes over several runs, as `deadtest.py`'s
  `spk-nopokey-noise-s*` checks do over five seeds.

## 8. Safety

- **Read faults reach only the CPU, ANTIC and GTIA.** `MEMORY_DATA_F`
  feeds `cpu6502` `DI`, `antic1` and `gtia1` `MEMORY_DATA_IN` and nothing
  else. `PBI_SNOOP_DATA`, and through it everything the HPS reads (cartridge
  flash saves, PBI/HSIO sectors written to disk), keeps the raw
  `MEMORY_DATA`. The decoder's own `last_bus_reg`, its cartridge logic and
  the PokeyMax sample and SID engines are not on the faulted side.
- **Writes are untouched except into four chips.** The POKEY taps change
  only `pokeym`'s write enable and data in; the PIA taps only `pia1`'s
  enables and address. Part B added the write enables of `antic1` and
  `gtia1`, held off for "not there" (the first build said "two chips").
  The freezer's mirrors of ANTIC and GTIA and the decoder keep the raw
  enables (16.10). The HPS's SIO and tape bridges meet POKEY at its
  serial pins: a dead POKEY just means no serial traffic from the Atari,
  as on a real machine. A PIA fault can hold the SIO command line (PIA
  CB2) or never assert it: the drives don't answer, as with any program
  that drives CB2 wrongly. Downloads and the DMA write path are not
  touched.
- **Part B faults what the emulated machine puts out, and nothing the
  HPS reads.** Five outputs have a tap (16.7):
  - GTIA's colour, blanked to 0. Sync isn't touched.
  - The console speaker, held at rest.
  - POKEY's serial out, held idle: the Atari sends nothing, and the HPS's
    SIO bridge sees a silent line.
  - RDY into the CPU, held low. The CPU stops; `rdy_out` stays raw.
  - The PIA's port B on its way into the MMU, bit 0 low. The copy that
    loops back into the PIA stays raw, so the CPU reads back what it
    wrote.
  And the audio mute zeroes `AUDIO_L` and `AUDIO_R` in `Atari800.sv`
  (`:610-611`), beside upstream's own mute conditions.
- **Not touched at all:** `sdram_statemachine` and every `SDRAM_*` signal,
  the DMA port, `hps_ext`, the PLLs, clocks and resets, the scandoubler,
  `video_mixer` and the scaler. The first build listed "the audio output"
  and `hps_io` here too. Since Part B the audio output has the mute
  above, and `hps_io`, whose file is unchanged, has two more of its ports
  connected: `info_req` and `info`, for the popups (`Atari800.sv:524-525`).
  GTIA's speaker still reaches the output through PokeyMax's mixer, which
  runs whether POKEY's registers are written or not.
- **The faults file never reaches the DMA port or SDRAM (Part B).** Its
  download is ioctl index 1. The one `if` that raises `dma_req` is guarded
  by `!fault_file_sel` (`Atari800.sv:460`), so an index 1 download takes
  the block's `else` and asks the DMA for nothing. The bytes go to
  `fault_file`'s registers and nowhere else. Without the guard they would
  be written into SDRAM at the SID-data address. `sim/check_static.py
  loadpath` pins the guard, and 16.3 has the three harmless things an
  index 1 download still does.
- **A wrong file is refused whole (Part B).** A file with a wrong magic
  number, version, length or sum, or with a bit this core doesn't know,
  applies no fault: `FILE_FAULTS` is all 0 unless the last download was
  accepted, and all 0 from the first clock of a download (16.2).
- **Video stays standard.** ANTIC's counters aren't touched; the VCOUNT
  faults change only what the CPU reads, so the sync the scaler sees is
  the normal one. A faulted display list or screen gives a wrong picture
  in a normal frame. With "ANTIC not there" (Part B) ANTIC sits in its
  reset state and still makes its sync; the picture is blanked at GTIA's
  colour output, so the scaler sees a normal, black frame.
- **Defaults are off.** Every field's 0 is "no fault". The Faults core has
  its own settings file (section 9), so a saved fault never reaches the
  normal core's `ATARI800.CFG`. The menu has the Faults page, and its help
  line and the About page say "faults" (section 6).
  - **Part B: a loaded faults file is the one thing that comes back by
    itself.** The menu's picks are still cleared at core load. The file
    is not: Main_MiSTer remembers its name and sends it again at every
    core load, and the Faults page then reads None while faults are in
    force. That is against "a session never starts in a fault by
    surprise" (section 14, answer 9), and it is what Part B was asked
    for. The answer is the popup: "Faults file ACTIVE" at the end of
    every reset while file faults are latched (ruling PB22; 16.4).
  - An empty file, a missing file or `none.flt` means no faults.
  - The normal core has no `FC1` entry and never asks for the file.
- **Changes wait for a reset.** The vector is latched while `areset` is
  high (section 6): at F10, the OSD's Cold Reset, a cartridge mount, and
  on an XL/XE at F9 too. On a 400/800, F9 is an RNMI and latches nothing
  (section 4.3, ruling FR8: Main_MiSTer's `reboot_800`). A reset keeps
  the fault. A faults file follows the same rule: loading one changes
  nothing until the next such reset, and that holds for a refused or
  empty file too (16.4).
- **The worst case** is what the same fault does to a real Atari: the
  program crashes or the screen stays dark. A cold reset with both slots
  on None, and no faults file in force (16.3 says how to end one),
  recovers. Nothing can wedge the HPS or the MiSTer menu, because nothing
  the HPS reads or writes passes through the block.
- **The normal core is untouched.** It is a different `.rbf`, and on this
  branch its own revision (`Atari800`) builds with the fault config a
  constant 0. Part B's wires and instances in `Atari800.sv` are inside
  `` `ifdef ATARI800_FAULTS ``. Five of its lines are outside, and each
  reduces to upstream's behaviour because its wire is a constant 0 in the
  `else`:
  - `:460`, the download block's condition: `!fault_file_sel` is 1, so
    the line is upstream's.
  - `:524-525`, `hps_io`'s `.info_req(finfo_req)` and `.info(finfo)`: no
    request, ever. Upstream has no such lines: it leaves both ports
    unconnected, and Quartus ties an unconnected input to 0, which is the
    same constant.
  - `:610-611`, `faudio_mute` in the two lines that mute `AUDIO_L` and
    `AUDIO_R`: one more term that is 0.

## 9. The core's name and output

- **CONF_STR's name stays `ATARI800`.** Main_MiSTer recognises the core with
  `is_atari800()` (`support/atari8bit/atari800.cpp`), which compares the
  CONF_STR name (`user_io_get_core_name(1)`) with "Atari800". Rename it and
  Main_MiSTer drops its disk, cartridge, tape, executable (.xex) and SIO
  support for the core. The same name picks the home folder
  (`games/ATARI800`: `boot0-3.rom`, `sid_data.bin`) and the remembered OSD
  file loads (`ATARI800.f4` and so on), so the two cores share those: a
  genuine OS loaded from one OSD is loaded in the other too. Part B's
  faults file is remembered the same way, as `config/ATARI800.f1` (Part B
  plan, decision 2). The normal core has no index 1 entry, so it never
  loads it.
- **Its own settings file.** A `v` entry in CONF_STR, `"v,90;"`, at its end
  (section 6: an entry that draws no menu row must not come before one
  that does; `menu.cpp:2644-2697` counts it), makes Main_MiSTer
  load and save this core's status as `ATARI800_v90.CFG` (`user_io.cpp`,
  `user_io_create_config_name`: `_v<N>` from the `v` entry). The normal
  core has no `v` entry and keeps `ATARI800.CFG`. The Faults core
  therefore starts on default settings: set the machine, RAM and video
  once and use "Save settings". If upstream ever adds a `v` entry, keep
  this one's number different.
- **The name shown.** The OSD's title bar reads `ATARI800`, CONF_STR's name,
  as on the normal core. The help line and the About page read "ATARI800",
  upstream's release and the fork's own version (section 6).
- **The .rbf.** Quartus names it after the revision. New files:
  - `Atari800_Faults.qpf`: `QUARTUS_VERSION = "17.0"`,
    `PROJECT_REVISION = "Atari800_Faults"` (the folder already holds two
    projects, `Atari800` and `Atari5200`).
  - `Atari800_Faults.qsf`: three lines. A comment, `source Atari800.qsf`,
    and `set_global_assignment -name VERILOG_MACRO "ATARI800_FAULTS=1"`.
    Upstream changes to `Atari800.qsf` carry over by themselves. Quartus
    rewrites the file in full when it builds (10.1), so builds run in a
    copy and the repo keeps the three lines.
  - `Atari800_Faults.srf`: a copy of `Atari800.srf` (its message
    suppressions).
  - `files800.qip`: three lines. `rtl/common/a8core/fault_inject.vhd`
    (`:10`), after the `address_decoder.vhdl` line: both revisions need
    the entity to elaborate. Then `rtl/fault_file.vhd` (`:85`, Part B) and
    `rtl/fault_config.vhd` (`:86`), before the `rtl/atari800top.vhd` line:
    only the faults revision instantiates those two.
- **Output:** `output_files\Atari800_Faults.rbf`. On the MiSTer:
  `/media/fat/_Computer/Atari800_Faults_v0.<n>.rbf`, beside the normal
  `Atari800_*.rbf`. Main_MiSTer cuts a core's name at its first `_20`
  (`file_io.cpp`, the datecode), so no date here: dated builds look the same.

## 10. The build

Native Windows; WSL isn't needed. Items 1 to 6 are the first way, on
Quartus 17.0.2, and they made the upstream baseline. They stay as history.
The core Mike tests was built on Quartus 25.1: see 10.1.

1. Quartus Prime Lite 17.0.2 (17.0 Lite, the 17.0.2 update, Cyclone V
   support), the version the qsf names (`LAST_QUARTUS_VERSION`). The qsf
   says "Standard Edition"; Lite builds MiSTer cores (the 5CSEBA6U23I7 is a
   Lite device) and rewrites that line on every build. Don't commit
   that change (`git checkout -- Atari800.qsf`).
2. On branch `faults`, in `C:\Users\you\source\mister-atari800-faults`:

   ```
   C:\intelFPGA_lite\17.0\quartus\bin64\quartus_sh.exe --flow compile Atari800_Faults
   ```

   (or open `Atari800_Faults.qpf` in the Quartus GUI and run Processing,
   Start Compilation). The command line rewrites the qsf too: the baseline
   build changed `LAST_QUARTUS_VERSION` to "17.0.2 Lite Edition", so undo
   it after each build (item 1). `sys/build_id.tcl` writes `build_id.v`
   with the date on each run.
3. Time: 25 min 45 s for the upstream baseline on this machine (the flow's
   Total; 26 min 16 s on the wall clock), 21 min of it in the fitter
   (Analysis & Synthesis 3:29, Fitter 21:05, Assembler 0:31, TimeQuest
   0:40).
4. Check the Flow Summary (no errors; logic a few hundred ALMs above an
   upstream build at most) and TimeQuest: the `clk_sys` slack should be no
   worse than an upstream build's beyond noise. In TimeQuest `clk_sys`
   (the emu PLL's `outclk_0`, 28.64 MHz) is
   `emu|pll|pll_inst|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk`.
   MiSTer cores often carry a few small negative-slack paths, so compare
   with upstream rather than expect zero. The upstream numbers come from
   one build of the `Atari800` revision (`quartus_sh --flow compile
   Atari800`) with the RTL still at upstream 87b8f40 (see Builds below).
5. Copy `output_files\Atari800_Faults.rbf` to the MiSTer's `_Computer`
   folder (network share, FTP or the SD card), with the date added.
6. `clean.bat` removes `db`, `incremental_db` and `output_files` when a
   clean build is wanted. `.gitignore` already keeps the build products out
   of git.

Builds. Elapsed is min:s, the flow's Total. Slacks are the slow corner
only (the qsf has multicorner analysis off).

| build | date | Quartus | elapsed | ALMs | registers | block memory bits | DSPs | clk_sys setup slack | clk_sys hold slack |
|---|---|---|---|---|---|---|---|---|---|
| upstream Atari800 (RTL 87b8f40) | 2026-11-28 | 17.0.2 Build 602 Lite | 25:45 | 22,520 / 41,910 (54 %) | 27,615 | 4,810,754 / 5,662,720 (85 %) | 77 / 112 | 4.784 ns | 0.241 ns |
| Atari800, macro off (af7c8a7) | 2026-11-28 | 25.1std.0 Build 1129 Lite | 48:54, two builds at once | 22,354 | 27,516 | 4,810,754 | 72 | 4.791 ns | not recorded |
| Atari800_Faults (af7c8a7), seed 1: the first test build | 2026-11-28 | 25.1std.0 Build 1129 Lite | 48:54, two builds at once | 22,790 | 27,794 | 4,810,754 | 72 | 2.561 ns | not recorded |
| Atari800_Faults (af7c8a7), seed 2 | 2026-11-28 | 25.1std.0 Build 1129 Lite | 32:07 | 23,032 | not recorded | not recorded | not recorded | 3.403 ns | 0.241 ns |
| Atari800, macro off, Part B (34dbaaa) | 2026-11-28 | 25.1std.0 Build 1129 Lite | 71:10, two builds at once | 22,504 / 41,910 (54 %) | 27,526 | 4,810,754 | 72 | 4.788 ns | 0.242 ns |
| Atari800_Faults, Part B (34dbaaa): the test build now | 2026-11-28 | 25.1std.0 Build 1129 Lite | 69:49, two builds at once | 23,183 / 41,910 (55 %) | 28,538 | 4,810,754 | 72 | 4.831 ns | 0.240 ns |
| Atari800, macro off, part 1 (0839080): synthesis only | 2026-12-19 | 25.1std.0 Build 1129 Lite | 7:47 | (23,071 estimated) | 26,921 (its parent's too) | 4,810,754 | 77 (before the fitter) | | |
| Atari800_Faults, the scout's part 1 (0839080) | 2026-12-19 | 25.1std.0 Build 1129 Lite | 60:01 | 23,299 / 41,910 (56 %) | 28,583 | 4,810,754 | 72 | 4.886 ns | 0.242 ns |
| Atari800_Faults, "Chip 2" (d50f2c9) | 2026-12-24 | 25.1std.0 Build 1129 Lite | 67:21 | 23,382 / 41,910 (56 %) | 28,584 | 4,810,754 | 72 | 4.700 ns | 0.240 ns |
| Atari800_Faults, v0.4, the version text (7687f0b): the test build now | 2026-12-25 | 25.1std.0 Build 1129 Lite | 45:02 | 23,366 / 41,910 (56 %) | 28,660 | 4,810,754 | 72 | 4.113 ns | 0.240 ns |

The upstream baseline uses all 553 RAM blocks (M10K) and 3 of the 6 PLLs.
Its one negative slack is the HDMI clock's setup (`pll_hdmi` `counter[0]`,
148.5 MHz): -0.116 ns. Its reports (`Atari800.flow.rpt`, `.fit.summary`,
`.sta.summary`) are kept in `baseline\`, which `*.rpt` and `*.summary`
keep out of git.

### 10.1 Building with Quartus 25.1

Rulings FR14 to FR16. Mike asked for the core to test while Quartus 17.0.2
was out of use (an antivirus had quarantined its `quartus_map.exe`), so the
builds moved to the Quartus already installed: Quartus Prime Lite
25.1std.0 Build 1129, at `C:\altera_lite\25.1std`, with Cyclone V.

**How to build.** In the steps, `$Q25` is
`C:\altera_lite\25.1std\quartus\bin64`.

1. **Build in a clean copy, never in the repo.** Quartus 25.1 upgrades the
   project files when it opens them. Make the copies with `git archive`,
   from the repo:

   ```
   New-Item -ItemType Directory -Force C:\Users\you\source\q25build\faults, C:\Users\you\source\q25build\base
   git archive --format=tar HEAD | tar -x -C C:\Users\you\source\q25build\faults
   git archive --format=tar HEAD | tar -x -C C:\Users\you\source\q25build\base
   ```

   `\faults` builds the `Atari800_Faults` revision and `\base` the
   `Atari800` revision (the macro off), from the same commit. Delete an
   old copy first, so no stale `db` is left.
2. **Make `sys/pll_q25.qip` in each copy.** `sys/sys.qip` loads
   `pll_q<major>.qip`, by Quartus's major version, and the framework ships
   only `pll_q13.qip` and `pll_q17.qip`. Without the file, Analysis &
   Synthesis stops with five errors: `pll`, `pll_cfg`, `pll_hdmi`,
   `pll_cfg_hdmi` and `pll_audio` undefined.

   ```
   Copy-Item sys\pll_q17.qip sys\pll_q25.qip
   ```

   This is done in the copies only. Section 12 forbids `sys/` changes in
   the repo.
3. **Build both at once,** each in its own copy:

   ```
   & $Q25\quartus_sh.exe --flow compile Atari800_Faults *> C:\Users\you\source\q25build\build-faults.log
   & $Q25\quartus_sh.exe --flow compile Atari800 *> C:\Users\you\source\q25build\build-base.log
   ```

   Each log ends with `Quartus Prime Full Compilation was successful. 0
   errors`. Two in parallel took 48 min 54 s each; one alone took 32 min
   7 s.
4. **Adding a line to a `.qsf` in a copy** (a `SEED`, for example):
   Quartus rewrites the `.qsf` with no final newline. Start the added text
   with a newline, so it is on a line of its own. Otherwise it joins the
   last assignment's line.
5. **The `.rbf`** is `output_files\Atari800_Faults.rbf` in the copy. Copy
   it as `Atari800_Faults_v0.<n>.rbf` (README, "Versions").

**What to compare.** The 17.0.2 baseline isn't directly comparable with a
25.1 build, so the macro-off build on the same Quartus is the reference:

- Block memory bits, RAM blocks and DSPs equal the macro-off build's
  (ruling FR4: block RAM is full, so the fault logic may infer none).
- No negative slack on any clock.
- ALMs a few hundred above the macro-off build.
- `map.rpt` has the instances `|fault_config:` and `|fault_inject:` in the
  faults build, and since Part B `|fault_file:` too. The macro-off build
  has no `fault_config` and no `fault_file`, and its `fault_inject` is
  folded away (its fault vector is 0).

**The results of 2026-11-28,** both at commit af7c8a7:

| | Atari800_Faults | Atari800, macro off |
|---|---|---|
| ALMs | 22,790 (+436) | 22,354 |
| Registers | 27,794 | 27,516 |
| Block memory bits | 4,810,754 | 4,810,754 |
| RAM blocks | 553 / 553 | 553 / 553 |
| DSPs | 72 | 72 |
| Negative slack | none | none |
| `clk_sys` setup slack | 2.561 ns | 4.791 ns |

- Both builds: 0 errors, 34 warnings. Quartus 25.1 also closes the HDMI
  path that 17.0.2 left at -0.116 ns.
- **The `clk_sys` slack is 2.23 ns less with the faults on,** and the
  plan's rule was "the reference minus 0.2 ns at most". The 10 worst
  `clk_sys` setup paths were listed (`report_timing -setup -npaths 10`).
  All ten are register-to-register hand-offs in upstream's
  `sdram_statemachine` (`data_out_reg` to `DATA_OUT_sreg`,
  `sdram_state_reg` to `reset_client_n_reg`), launched by the SDRAM clock
  (`counter[1]`) into `clk_sys` (`counter[0]`), 8.732 ns apart. None goes
  through `fault1`.
- **Seed 2** (`SEED 2` in the copy's `.qsf` only): setup slack 3.403 ns,
  hold 0.241 ns, no negative slack, 23,032 ALMs (+678).
- **Ruling FR16:** the seed alone moves that slack by about 0.9 ns and the
  ALMs by about 240, so a 0.2 ns rule can't tell the fault logic from the
  fitter's noise. Both seeds meet every constraint. Seed 1 is the test
  build. Seed 2's `.rbf` is kept as the alternate with more margin
  (`C:\Users\you\source\q25build\faults\output_files\Atari800_Faults_20261128_seed2.rbf`).
  The cost if this is wrong: a marginal SDRAM hand-off on a hot MiSTer,
  which the macro-off core shares in kind.
- **The first test build** (10.2 has the one that replaced it):
  `Atari800_Faults_20261128.rbf`, sha256
  `55981492b6561b1d2b1a10523aab1d54ec8b55c6eb7a46b34d938318c8338904`. It is
  staged for Mike at `\\nas\share\games\ATARI800\_faultcore\`, with
  `boot0.rom` and `boot2.rom`: the genuine XL/XE rev 2 and 400/800 rev B
  OS ROMs. Main_MiSTer never reads a boot ROM from a sub-folder, so they
  are files to load in the OSD: the core runs the OS loaded last in the
  OSD (11.1).
- `LAST_QUARTUS_VERSION` in the repo's qsf still names 17.0.2. A release
  build may be made again on 17.0.2 once it is reinstalled; its baseline
  numbers above stay for that.

### 10.2 Part B: the builds of 2026-11-28

Part B plan, Task 8b. Both revisions were built on Quartus 25.1 as 10.1
says, at commit 34dbaaa (the menu fix, ruling PB31), in clean copies at
`C:\Users\you\source\q25build\partB8b-faults` and `\partB8b-base`. Seed 1,
both at once: 69 min 49 s and 71 min 10 s, slower than the first pair
(48:54). Both logs end `Quartus Prime Full Compilation was successful. 0
errors, 34 warnings`.

- **The gate** (ruling PB32). Mike's run of the first core,
  `Atari800_Faults_20261128.rbf`, counts as the basic check of its logic:
  it boots and runs the cartridge, and the dead test passes. The steps
  its menu bug blocked are Task 9's steps 1a to 1c, on this build.
- **Before it** (ruling PB10, at 5358993): one `quartus_map` per
  revision, with no fitter. The full builds confirm what it showed.

| | Atari800_Faults | Atari800, macro off | difference |
|---|---|---|---|
| ALMs | 23,183 (55 %) | 22,504 (54 %) | +679 |
| Registers | 28,538 | 27,526 | +1,012 |
| Block memory bits | 4,810,754 | 4,810,754 | 0 |
| RAM blocks | 553 / 553 | 553 / 553 | 0 |
| DSPs | 72 | 72 | 0 |
| Negative slack, any clock | none | none | |
| The smallest slack of any clock | 0.192 ns (HDMI setup) | 0.132 ns (HDMI setup) | |
| `clk_sys` setup slack | 4.831 ns | 4.788 ns | +0.043 ns |
| `clk_sys` hold slack | 0.240 ns | 0.242 ns | -0.002 ns |
| Warnings | 34 | 34 | |

- **No memory was inferred from the fault blocks.** Memory bits, RAM
  blocks and DSPs are equal. The two `map.rpt` lists of inferred
  instances are the same 19 entries (`altsyncram` and `altshift_taps`, in
  ANTIC, the freezer, VBXE, the scaler, the shadow mask, the CPU, the two
  cartridges, Hq2x, GTIA, gamma and a SID), and none is in `fault_file`,
  `fault_config` or `fault_inject`.
- **The instances.** The faults `map.rpt` has `|fault_file:fault_file|`,
  `|fault_config:fault_config|` and `|fault_inject:fault1|`. The
  macro-off `map.rpt` has no `fault_file` or `fault_config` instance (the
  two files are only compiled), and `fault_inject` has no row in its
  resource table: it is folded away.
- **The macro-off build still folds the new logic away** (ruling PB18):
  27,526 registers against the first macro-off build's 27,516 (+0.04 %).
  Its ALMs are 22,504 against 22,354, +0.67 %, which is over the plan's
  0.5 %. That is the fitter's noise, not logic: the registers are the
  count that follows the netlist, and one seed moves the ALMs by about
  240 (ruling FR16).
- **Warning 10036 is gone.** Neither log names `ffile_faults`, and
  neither has a warning 10036 (9c86d05 took the wire out of the `else`).
- **The fault logic costs 679 ALMs and 1,012 registers.** The fitter's
  own table gives the three blocks 483 ALMs and 763 registers:

  | block | ALMs needed | registers |
  |---|---|---|
  | `fault_inject:fault1` | 239.8 | 251 |
  | `fault_file` | 133.0 | 271 |
  | `fault_config` | 110.2 | 241 |

  The registers are mostly the 224-bit vector, held three times: the
  file's bytes as they arrive, the accepted file, and the latched vector.
  The other 196 ALMs and 249 registers are outside the blocks: the
  fitter's duplicates of registers and its placement noise (the same
  240). 679 is over the 600 that Task 8b was given as a mark; the device
  is 55 % used, so it costs nothing.
- **`clk_sys` is not slower with the faults on:** 4.831 ns against
  4.788 ns. In both builds all 10 worst `clk_sys` setup paths are
  upstream's `sdram_statemachine` hand-offs from the SDRAM clock (10.1),
  and none goes through `fault1`. The first build's 2.23 ns gap was the
  fitter's noise, as ruling FR16 held.

**Timing through `fault1`** (Part B Task 4's carry; 5.1).
`report_timing -setup -through` on all 3,098 pins of `fault1`'s cells,
slow corner:

| paths | worst slack | the path |
|---|---|---|
| any path through `fault1` | 4.967 ns | GTIA's `COLOUR_REG[4]`, `COLOUR_OUT[4]` (the blanking, one LUT), the palette, to `articolor`'s `mix[1]`: `clk_sys` to the video clock, 17.459 ns apart |
| the same, `clk_sys` to `clk_sys` | 7.349 ns | `speed_shift_reg[0]` (the CPU's enable), the decoder, `POKEY_WR_OUT` (one LUT), POKEY, to GTIA's `grafp1_reg[3]`: 26.907 ns of 34.919 |
| through a `DATA_OUT` cell | 8.040 ns | the same start, a POKEY read, the decoder's mux, `DATA_OUT[3]` (one LUT, 0.081 ns), to `fault1`'s `last_bus[3]`; 8.126 ns to the CPU's `doReg[3]` |
| from a `fault1` register | 6.115 ns | `blank_r` to `articolor`'s `mix[1]` |
| to a `fault1` register | 8.040 ns | `last_bus[3]`, as above |
| hold, through `fault1` | 0.422 ns | `sec[13]` to its own duplicate |

- Nothing is short, so nothing was folded into registers and no second
  build was made.
- **What the taps cost,** on the same endpoints in the macro-off build:
  `COLOUR_REG` to `mix` has 6.271 ns there (7 LUT levels against 8), and
  `speed_shift_reg[0]` to `grafp1_reg` has 11.419 ns (19 levels in both;
  the difference is placement and routing). The macro-off build's own
  worst `clk_sys` to `clk_sys` path has 7.507 ns, so the clock's longest
  path inside the Atari is 0.16 ns longer with the faults.

**The test build is now** `Atari800_Faults_20261128b.rbf`, sha256
`e44929ca79727b0ae2fcc9b78445dae11a3f240958a9b99f4c9fed34dfc72da9`,
4,195,536 bytes. The `b` keeps it apart from the first build of the same
day, `Atari800_Faults_20261128.rbf`, whose menu picks the wrong rows
(ruling PB31). Both report `faults 261128` as their version.

- On the MiSTer's SD card: `\\mister\sdcard\_faultcore\`
  (`/media/fat/_faultcore/`), beside the first build.
- A copy: `\\nas\share\games\ATARI800\_faultcore\`.
- The nine test files of Task 9 (made with `sim/flt.py`; `flt.py show`
  exits 0 for eight and 1 for `bad-version.flt`):
  `\\mister\sdcard\games\ATARI800\faults\`
  (`/media/fat/games/ATARI800/faults/`). Their sources are in
  `C:\Users\you\source\q25build\flt\`.
- Mike's own `games\ATARI800\boot0.rom` to `boot3.rom` were not touched.
  Nor were they read: with a network share mounted, the core's home
  folder is the share's, which has no `bootN.rom`, so his fault run had
  the OS loaded last in the OSD (11.1).

## 11. Testing

### 11.1 Setup on the MiSTer

- **OS ROMs.** At 87b8f40 the core's built-in default is the Altirra OS.
  The dead test names chips by CRC32 and calls a replacement OS a fault, so
  use genuine Atari ROMs. The core runs the one loaded into it last:
  - the OS loaded last in the OSD, on the Hardware & OS page ("OS 16K" for
    an XL/XE, "OS 10K (400/800)" for a 400/800). Main_MiSTer remembers
    each load in `config/ATARI800.f4` and `.f6` and sends it again at
    every core load;
  - unless "Use bootX.rom" is Enabled (the default) and the core's home
    folder holds `boot0.rom` (XL/XE) or `boot2.rom` (400/800): it is sent
    after the remembered file at every core load and takes its place
    (`atari800_init`, after `parse_config`). The home folder is
    `games/ATARI800`, but the same folder on a USB drive or a network
    share (`cifs/games/ATARI800`) comes first (`findPrefixDir`).
    Main_MiSTer never reads a boot ROM from a sub-folder such as
    `_faultcore`.

  Both are shared with the normal core (section 9). To see which OS runs:
  with no fault the dead test names it (11.2). Mike's fault run
  (2026-11-30) had XE OS rev 3 (CRC32 29F133F7) on the XL/XE and OS-B NTSC
  (0E86D61D) on the 400/800, both loaded in the OSD, and no `bootN.rom` in
  its home folder.
- **Hardware & OS:** Machine 400/800 with RAM 800 48K, or XL/XE with RAM XL
  64K. CPU speed 1x (the guide: the dead test times its rows to the scan
  line). PBI BIOS Disabled. No TurboFreezer ROM.
- **Audio:** PokeyMax Off/Mono, so all of $D2xx is the one POKEY of a stock
  machine.
- **Video:** VBXE Disabled. PAL or NTSC to match the simulator run
  (`--pal`).
- **Cartridge:** Load Cart, `carts/diag-cart-8mbit-v0.16.car` (type 75).
  With "On cart (u)mount: PwrReset" (the default) mounting it is a cold
  start.
- **A fault:** pick it on the Faults page, then Cold Reset (F10). To end
  it: both slots None, F10.
- **Part B:** these tables need no faults file. Check that none is in
  force: no "Faults file ACTIVE" popup at F10. To end one, see 16.3. Part
  B's own hardware steps are the Part B plan's Task 9.

### 11.2 Faults off: the self-check

1. Both slots None, and no faults file in force (16.3). Cold start with
   the cartridge: `DEAD TEST -- PASS` with
   the rows the official core shows. On a 400/800, NTSC: `OS $D800   REV
   A/B, ANY`, `OS $E000   REV B NTSC`, `OS $F000   REV B NTSC`, `ANTIC OK
   GTIA OK  POKEY OK  PIA OK`, `VCOUNT TOP 130  GTIA FLAG NTSC  TRIES 1`
   (`a-800`, `c-800`, `c-vcount`). On an XL/XE: `OS XL/XE   REV 2` and
   its CRC32 `$1F9CD270`, or `REV 3` and `$29F133F7` with XE OS rev 3.
   Then the RAM test and the ROM test pass as on the normal core.
2. The HPS paths: boot a disk (.atr) over SIO, load an executable (.xex)
   with "Load XEX", boot a cassette (.cas), mount a flash cartridge and
   save it, and PBI/HSIO if Mike uses it. All as on the normal core.
3. The same steps on the official `Atari800_*.rbf`, side by side: any
   difference is a bug in the fork.
4. By construction: with the fault vector 0 (`CONFIG` = 0 before Part B)
   every tap is a wire. A testbench for
   `fault_inject` alone (GHDL, or ModelSim-Intel Starter, which comes with
   Quartus Lite 17.0) drives random `ADDR`, `READ_SOURCE` and `DATA_IN`
   and checks that `DATA_OUT` = `DATA_IN` and every tap = its input; then,
   fault by fault, the table in 5.3.
5. Optional: build the branch's `Atari800` revision (no macro). Its Flow
   Summary should match an upstream build's resource counts: the fault
   logic is constant-folded away.

### 11.3 Each fault: what the dead test should show

From the user guide (`docs/USER-GUIDE.md`, "The dead test" and "With no
RAM at all"), `tools/deadtest.py`'s checks and Mike's MiSTer fault run of
2026-11-30 (its findings ran each pick sim.py can model, on both
machines), on the 8 Mbit cartridge. "First look" marks a case no
simulator check covers yet: the result there is what to compare, not a
known answer.

**Which cartridge.** The rows are for the v0.16 cartridge of that fault
run. The diag suite's fixes from the run (FX1 to FX13, in its design
`docs/superpowers/specs/2026-11-30-signals-and-mister-fixes-design.md`)
change some rows in its D3 step, before v0.16 ships: such a row says
"until FXn (D3)" and what comes instead. FX1, FX2, FX3, FX5, FX7, FX8,
FX9 and FX11 are built; FX10 is not yet. "Until D4" is the dead test's
next phase. One change covers every chip row: after a key, v0.16's suite
says `ALL PASSED` even when the dead test named ANTIC, GTIA, POKEY or the
PIA bad (until FX5 (D3): its RAM summary then says
`RAM PASSED  <part> BAD`, with the part's code, never `ALL PASSED`). The
checks named are v0.16's; a check D3 rewrote is named beside it.

**Which machine.** "Empty reads: Like hardware" (the default, and every
sample file's) reads a random byte on a 400/800 and on the 130XE
configuration (XL/XE with RAM XL 128K), and $FF on an XL/XE at 64K
(`fault_inject.vhd:782-784`; `fault_config.vhd:165-166`). A chip that is
out reads that, and so does a missing RAM bank, so several rows differ by
machine: each says which. A 400/800 row is for RAM 800 48K unless it says
16K (the fault run's saved setting); an XL/XE row for RAM XL 64K. The
XL/XE rows name the OS as sim.py's `--xl` has it, rev 2; with XE OS rev 3,
as in the fault run, read `REV 3` for `REV 2`.

**A simulator match.** "Empty reads" **Last bus byte** where the check has
no `--emptyread`; **Random** for `--emptyread noise`; **$FF** for
`--emptyread ff`. **Like hardware** on a 400/800 is `--emptyread noise
--floatnoise`. D3's sim.py reads each machine's own empty bus for
`--nopia`, `--nopokey` and `--nogtia`: $FF with `--xl`, random with
`--xe`, and on a 400/800 as `--emptyread` sets it (v0.16's `--nopia`
read $D3 on every machine). The whole-core GHDL bench
(`sim/core/README.md`, "The question runs") ran menu codes 9 to 16 on the
core's own RTL with the fault run's OS ROMs, for their first seconds:
every one agreed with sim.py.

With RAM (one slot):

| Faults page | sim.py | deadtest.py | The dead test should show |
|---|---|---|---|
| RAM: stuck at 0, bank 2, D4 | `--stuck 2:5:0` | `b-b2d4`, `show-b2d4`, `beep-b2d4`, `speak-b2d4`, `go-b2d4-key` | `BANK 2 $4000-$7FFF  BAD` with a dark box on digit 4; `DEAD TEST -- FAULT`; two long, five short; "bank two bit four bad"; `ANY KEY=GO ON`, and a key goes on to the RAM test |
| RAM: stuck at 1, bank 1, D3 | `--stuck 1:4:1` | first look (`b-zp` is zero page only) | `ZERO PAGE BAD`, `STACK BAD`, bank 1 `BAD` at digit 3; one long, four short; the keys row `NO RAM`: nothing goes on |
| RAM: missing, bank 1 | `--hole 0000-4000` | `b-hole1`, `a-hole1`, `go-hole1` | `BANK 1 $0000-$3FFF  NO RAM` (red), zero page and stack bad; the OS chips still named (`OS $E000   REV B NTSC`); one long, one short; "bank one no RAM"; START never goes on |
| RAM: missing, bank 3 (48K 400/800) | `--hole 8000-C000` | first look | bank 3 `NO RAM`, grey: the guide counts no RAM above bank 1 as a smaller machine, not a fault |
| RAM: missing, All | `--ram 0` | `b-noram`, `show-noram`, `go-noram` | every bank `NO RAM`, `ZERO PAGE  BAD`, `STACK      BAD`, `DEAD TEST -- FAULT`, `NO RAM  SELECT=TONES  OPTION=FLASH`; then the ROM phase in row 9 (with no chip fault: every OS line `PASS`, each chip `OK`, each spoken: `rid-chips`) |
| RAM: stuck, All, Dn (an 800XL's 64Kx1 chip) | `--stuck 0000-10000:n+1:L` | first look | every bank bad in that bit, zero page and stack bad; nothing goes on |
| XL/XE, RAM: stuck at 0, bank 4, D2 | `--xl --stuck 4:3:0` | `go-xl-badram` | `OS XL/XE   REV 2`, `DEAD TEST -- PASS` (the dead test reads $0000-$9FFF only); later the RAM test fails `BANK 4 $C000-$FFFF` |
| OS $E000 chip out (400/800 only: an XL/XE ignores it, `fault_inject.vhd:811`) | `--nochip E000`; Like hardware: with `--emptyread noise` | `a-nochip`; with Random: `go-noE000` | **Like hardware**: `OS $E000   unknown` with a CRC32, `OS $D800   REV A/B, ANY`; `DEAD TEST -- FAULT`; one long, three short (the ROM test's lower tones); "ROM bad" (until FX7 (D3): `OS $E000   UNSTABLE`, "e unstable", almost always: two reads of a random bus agree 1 time in 256). Any key goes on (`FOUND: 400/800  RAM 48K`), and test 1 names the chip again. **Last bus byte**: `OS $E000   NOT THERE`, "ROM not there" |
| OS $D800 chip out (400/800 only) | `--nochip D800`; Like hardware: with `--emptyread noise` | with Random: `go-noD800` | as $E000, on the `OS $D800` line: **Like hardware** `unknown`, "ROM bad" (until FX7 (D3): `UNSTABLE`); **Last bus byte** `NOT THERE`. The $E000 and $F000 chips named |
| OS $F000 chip out (400/800 only) | none | first look | no picture: the reset vector and the jump to the cartridge are in this chip, as on a real 800 with OS rev B |
| OS $D800, $E000 or $F000 bit flaky (400/800) | `--romflaky D800-E000:n+1`, `E000-F000:n+1`, `F000-10000:n+1` | $E000, D2: `sim-romflaky`; the others first look | the chip's line `unknown`, a fault; one long, three short; "ROM bad" (until FX7 (D3): `UNSTABLE`, the chip's letter and "unstable"). $F000: the OS's own reset path runs through it before the cartridge starts, which the simulator doesn't run, so the core may crash or stay silent first |
| XL/XE, OS $C000, $D800, $E000 or $F000 bit flaky, D0 | `--xl --romflaky C000-D000:1` (and so on) | `go-xl-flaky` (sim.py: $C000-$C0FF only) | the OS is one chip, judged whole: `OS XL/XE   unknown`, and the half the part is in `unknown` (`OS $C000` for $C000-$DFFF, `OS $E000` for $E000-$FFFF); one long, three short; "ROM bad" (until FX7 (D3): `OS XL/XE   UNSTABLE`); the banks and chips `OK`; a key goes on (`FOUND: XL/XE`) |
| POKEY out | `--nopokey` | `spk-nopokey-ram` | the title and `POKEY BAD: BEEPS ON THE SPEAKER`; the code on the console speaker (GTIA's, which the core mixes into its audio); START or fire goes on |
| POKEY RANDOM+T1 dead | `--pokeydead` | first look (with RAM) | `ANTIC OK  GTIA OK  POKEY BAD  PIA OK`, `DEAD TEST -- FAULT`, six long, one short, "pokey bad" (the speaker probes pass: RANDOM reads $FF with SKCTL 0 and timers 3 and 4 run) |
| POKEY timer 4 dead | `--pokeyt4dead` | `spk-t4dead-pass` (D3: `spk-t4dead-fault`) | the title and `POKEY BAD: BEEPS ON THE SPEAKER` over a green border, and the pass's charge on the speaker about every 4 s; no words; START goes on (until FX1 (D3): the border red, and doom, POKEY's code and the closer on the speaker in place of the charge) |
| PIA DDRs read FF | `--piadead` | first look (with RAM) | the bank results the dead test keeps in DDRA and DDRB read back as $FF: `ZERO PAGE OK`, `STACK OK`, every bank `NO RAM`, `DEAD TEST -- FAULT`, one long, one short, the keys row `NO RAM`; then the no-RAM round names the PIA, `PIA BAD`, "pia bad", at about 41 s on a 400/800, 47-53 s on an XL/XE. The same on every machine |
| PIA out | `--nopia` (on a 400/800 with `--emptyread noise --floatnoise`; the 130XE: `--xe`) | first look (with RAM) | **XL/XE at 64K** ($FF): calm: `ZERO PAGE BAD`, `STACK BAD`, every bank `NO RAM`, the no-RAM round, `PIA BAD` at about 40 s; only "c pass", "d pass" and "pia bad" spoken; never goes on, with or without a key. **400/800 or the 130XE configuration** (random): the RAM rows flicker between `OK` and `BAD`, the screen comes and goes, one doom note held, nothing named or spoken; a key goes on to the suite (until FX2 (D3): with the PIA bad nothing goes on). **Last bus byte**: calm, `PIA BAD`, "pia bad" |
| PIA A0 pin at 0 | `--piaa0 0` | `c-pia-a0` | **400/800, 48K**: `ANTIC OK  GTIA OK  POKEY OK  PIA BAD`, `DEAD TEST -- FAULT`, four long, one short, "pia bad" (banks 1 and 2 share one result; until FX8 (D3): from it the OS row says `NOT CHECKED` with the PIA bad). **400/800, 16K**: bank 1 `NO RAM` (bank 2's absence lands in bank 1), then the no-RAM round's `PIA BAD: REGISTER SELECT` at about 35 s. **XL/XE**: the machine test's port B write lands on port A, so the XL/XE is taken for a 400/800 and its OS read as three `unknown` chips: "ROM bad", one long, three short; `PIA BAD` shown, never spoken (until FX8 (D3): the PIA checked first, the OS row `NOT CHECKED`, "pia bad"); a key goes on to the suite's `FOUND: 400/800  RAM 48K`, `ALL PASSED` (until FX2 and FX9 (D3)) |
| PIA A0 pin at 1 | `--piaa0 1` | first look (with RAM) | **XL/XE and a 48K 400/800**: `ANTIC OK  GTIA OK  POKEY OK  PIA BAD`, `DEAD TEST -- FAULT`, four long, one short, "pia bad", the OS named and passed (until FX8 (D3): the OS row `NOT CHECKED`); on an XL/XE a key goes on to the suite's `ALL PASSED` (until FX2 (D3)). **400/800, 16K**: as A0 at 0 |
| PIA A1 pin at 0 or 1 | `--piaa1 0`, `--piaa1 1` | `c-pia-a1`, `c-pia-a1h` | never `DEAD TEST -- PASS`, no hand-over: `TESTING THE RAM`, then a dark screen with a red border and one note without end, on every machine (on an XL/XE the core's RTL shows it too). With a key: on an XL/XE it goes on from the dark screen, and the suite says `FOUND: 400/800  RAM 48K`, `ALL PASSED` (until FX2 (D3)); on a 16K 400/800 it doesn't |
| PIA A1 at 0 or at 1 from 30s | `--piaa1 0 --piaaat 30`, `--piaa1 1 --piaaat 30` | first look (with RAM) | the dead test passes and hands over by itself at about 17 s (17.39 s on a 16K 400/800, 17.72 s on an XL/XE), so it never meets the fault: the suite does. On a 400/800 nothing shows (`ALL PASSED`, `TEST 1 PASS`). On an XL/XE "at 1" gives the summary's `7 BANK 4 $C000-$FFFF  NOT FOUND` with `ALL PASSED`, then test 1 fails the OS: `OS XL/XE   unknown`, `TEST 1 fail, ITEMS 3` (until FX9 (D3): those rows `NOT CHECKED`). Until FX5 (D3): from it the summary, when it comes after 30 s (on a 48K 400/800 and an XL/XE it does), says `RAM PASSED  PIA BAD`. To see the fault in the dead test, set "RAM fault: Bank missing, All" as well (the table below) |
| GTIA collisions dead | `--gtiadead` | first look (with RAM) | `ANTIC OK  GTIA BAD  POKEY OK  PIA OK`, seven long, one short, "G T I A bad" |
| VCOUNT stuck at 0 or 200 | `--vcountstuck 0`, `200` | `wait-vc0-ram` | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT`; seven long, one short; "antic bad", every round. The picture rolls and scrambles: junk in mixed modes, different at every look (the kernel times its rows on VCOUNT, so they land out of step with the beam). After a key the suite has no picture and hangs in its frame wait (until FX3 (D3): its waits are counted, so it goes on with no picture, by its sounds) |
| VCOUNT tops at 128 | `--vcounttop 128` | `c-antic` | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT` |

With no RAM (RAM fault: Bank missing, All, plus the chip fault): the ROM
phase's lines in row 9, each spoken.

| Chip fault | sim.py (with `--ram 0`) | deadtest.py | Row 9 should show |
|---|---|---|---|
| None | | `rid-chips` | every OS line `PASS`; `ANTIC`, `GTIA`, `POKEY`, `PIA` `OK`, "antic pass" and so on |
| OS $E000 chip out (400/800 only) | `--nochip E000`; Like hardware: with `--emptyread noise` | `rid8-nochip` (Last bus byte) | **Like hardware**: `OS $E000   UNSTABLE`, "e unstable". **Last bus byte**: `OS $E000   NOT THERE`, "e not there". Either way the good $F000 chip says `REV B NTSC  WRONG SET`, "f wrong set" (until FX11 (D3): `PASS`) |
| OS $D800 chip out (400/800 only) | `--nochip D800`; Like hardware: with `--emptyread noise` | `rid8-nochip-d8` (Last bus byte) | **Like hardware**: `OS $D800   UNSTABLE`, "d unstable". **Last bus byte**: `OS $D800   NOT THERE`. The $E000 and $F000 chips `PASS` |
| OS $D800, $E000 or $F000 bit flaky (400/800) | `--romflaky D800-E000:n+1` (and so on) | $E000, D2: `rid8-flaky` | the chip's line `UNSTABLE`, its letter and "unstable". With $E000 or $F000 flaky, the good one of the two says `WRONG SET` (until FX11 (D3): `PASS`). $F000: first look (the OS's reset path, as with RAM) |
| XL/XE, OS $C000, $D800, $E000 or $F000 bit flaky, D0 | `--xl --romflaky C000-D000:1` (and so on) | $C000: `mach-xl-noise` | the flaky part `UNSTABLE`, and the other three of `OS $C000`, `$D800`, `$E000` and `$F000` `UNKNOWN` (one chip, judged whole) |
| POKEY out | `--nopokey` | `spk-nopokey-noram`; XL/XE: `spk-nopokey-xl`; Random: `spk-nopokey-noise-s*` | `POKEY BAD: BEEPS ON THE SPEAKER`, beeps, no OS lines |
| POKEY RANDOM+T1 dead | `--pokeydead` | `rid-pokey` | `POKEY` `BAD`, `PIA` `OK` |
| POKEY timer 4 dead | `--pokeyt4dead` | `spk-t4dead-noram` | the speaker line and beeps, no OS lines |
| PIA DDRs read FF | `--piadead` | `rid-pia` | `PIA` `BAD` (not `BAD: REGISTER SELECT`), "pia bad", at about 41 s on a 400/800, 47 s on an XL/XE |
| PIA out | `--nopia` (on a 400/800 with `--emptyread noise --floatnoise`) | `rid-nopia` (Last bus byte), `ridx-nopia` (XL/XE) | **XL/XE at 64K**: the OS lines and `ANTIC OK`, then `PIA` `BAD` at about 40 s; only "c pass", "d pass" and "pia bad" spoken. **400/800, random bus**: in 75 s the ROM phase never starts and the PIA is never named: the RAM rows flicker, one doom note held, nothing spoken; and a key goes on, with no RAM at all (until FX2 (D3)). **Last bus byte**: the OS lines and `ANTIC OK`, then `PIA` `BAD`; on a 400/800 only the PIA's line is spoken |
| PIA A0 pin at 0 or 1 | `--piaa0 0`, `--piaa0 1` | `rid-pia-a0`, `rid-pia-a0h`, `ridx-pia-a0` | `PIA        BAD: REGISTER SELECT`, "pia bad" |
| PIA A1 pin at 0 or 1 (or from 30s) | `--piaa1 0`, `--piaa1 1` | first look (`rid-pia-a1`, `rid-pia-a1h` add `--piaaat 30`) | the banks `BAD` instead of `NO RAM`; the PIA's line comes once, `PIA        BAD: REGISTER SELECT`, "pia bad", at about 41 s on a 400/800, 47 s on an XL/XE (from 30s: at the first PIA line after 30 s); then the next round stops for good: a still screen, one doom note held, no word (until D4) |
| GTIA collisions dead | `--gtiadead` | `rid-gtia` | `GTIA` `BAD`, `POKEY` `OK` |
| VCOUNT stuck at 0 or 200 | `--vcountstuck 0`, `200` | `wait-vc0-noram`, `wait-vc200-noram` | `ANTIC` `BAD`, "antic bad"; POKEY and the PIA pass, in words. The screen is junk (other lines, even other ROMs' names, flash by): go by the words |
| VCOUNT tops at 128 | `--vcounttop 128` | `rid-antic` | `ANTIC` `BAD`, `GTIA` `--` |

Both slots with RAM: RAM stuck at 0, bank 2, D4 with POKEY out is
`spk-nopokey-b2d4` (the RAM code on the speaker).

With a sample faults file loaded (each has "Empty reads" Like hardware).
GTIA out had no model in v0.16's sim.py, so these rows are the findings'
scratch models and first looks (D3's sim.py has `--nogtia`; on a 400/800
add `--emptyread noise --floatnoise`, for the 130XE `--xe`):

| File | sim.py (D3's) | The dead test should show |
|---|---|---|
| `overvolt.flt` (PIA out, GTIA out, the $E000 part's D0 flaky, RAM D3 stuck at 0 in every bank) | `--nopia --nogtia --stuck 0000-10000:4:0 --romflaky E000-F000:1` | a black picture (GTIA out) and no speaker. **XL/XE at 64K**: calm, never goes on, with or without a key; the no-RAM round's sound: doom, one long, one short, "c unknown", "d unknown", "pia bad". **400/800 or the 130XE configuration** (random): one doom note held (a buzz); it goes on to the suite with a key, or with none (GTIA's random console keys and trigger read as a press), the RAM bad, and the suite runs dark (until FX2 (D3): never on) |
| `gtia-out.flt` | `--nogtia` | a black picture and no speaker. **XL/XE at 64K**: the round as usual in the dark: `GTIA BAD`, seven long, one short, "gtia bad". **400/800 or the 130XE configuration**: the dead test goes on to the suite by itself at about 2 s, before any word, and the suite runs blind to `ALL PASSED` (a scratch model's result, to look for on the MiSTer: `TEST-SCRIPT.txt` step 14; FX10 is planned, not built). With "RAM fault: Bank missing, All" too: on an XL/XE at 64K the no-RAM round, `GTIA BAD`; on a random bus one note held, nothing named (until D4) |

### 11.4 Comparing with sim.py

- Run the same fault in the simulator: `python tools/deadtest.py <check>`
  for a listed check, or `python tools/sim.py carts/diag-cart-8mbit-v0.16.car
  <flags>` with the flags in the tables, `--xl` and `--pal` to match the
  core's settings.
- Set "Empty reads" as in 11.3; with Random, compare outcomes over a few
  runs, not exact bytes.
- Agreement on a "first look" row turns it into a known answer: a new
  `deadtest.py` check for it.
- A disagreement is a question, not a verdict: the core's chips are models
  too. Read the manuals (the Altirra Hardware Reference Manual first),
  then fix whichever model is wrong.

## 12. Keeping in step with upstream

The diff, as built with Part B. Sizes for upstream's files are `git diff
--stat 87b8f40..9c86d05` (lines added, lines removed):

| File | Change | Size |
|---|---|---|
| `docs/faults-design.md` | new | this file |
| `rtl/common/a8core/fault_inject.vhd` | new: the package and the block | 1 file |
| `rtl/fault_config.vhd` | new: the merge, the latch, the clear at core load, the 130XE rule, the audio mute, the menu masks | 1 file |
| `rtl/fault_file.vhd` | new (Part B): the faults file into registers, the popups | 1 file |
| `sim/` | new: `run.py`, `check_static.py`, `flt.py` (Part B), four testbenches (GHDL). No part of the build | 7 files |
| `Atari800_Faults.qpf`, `.qsf`, `.srf` | new | a few lines |
| `files800.qip` | three lines added | 3 |
| `Atari800.sv` | the Faults page, `v`, `V`, `FC1` and `I`; the wires and the `fault_file` and `fault_config` instances in `ifdef` blocks; the `hps_io`, `FAULT_CONFIG` and audio connections; the download block's condition | 91 added, 3 removed |
| `rtl/atari800top.vhd` | port, port map | 2 |
| `rtl/common/a8core/atari800core_simple_sdram.vhd` | port, port map | 2 |
| `rtl/common/a8core/atari800core.vhd` | port, signals, the block's instance, fourteen port maps and two assignments re-pointed | 57 added, 17 removed |
| `rtl/common/a8core/address_decoder.vhdl` | `READ_SOURCE` port, its default and its 39 tags | 41 |

Before Part B the same table read: `Atari800.sv` about 40, `atari800core.vhd`
about 35 with seven port maps re-pointed, `files800.qip` two lines.

No chip file (`pokey.vhdl`, `pia.vhdl`, `gtia.vhdl`, `antic.vhdl`,
`pokeymax/`) and no `sys/` file changes. The one `sys/` file a Quartus
25.1 build needs, `pll_q25.qip`, is made in the build copy (10.1).

When upstream releases a new core (Mike updates his normal core), rebase:

```
git fetch origin
git switch faults
git rebase origin/master
```

The clone is shallow; if the rebase can't find the base, run `git fetch
--unshallow origin` once. Conflicts, if any, will be in `Atari800.sv`
(CONF_STR, the menu mask list) and in the decoder's data mux.

After each rebase:

1. The status bits: list every `O[...]`, `R[...]` and `status[...]` outside
   the faults blocks (skipping `R[7:0]`, the video mixer's) and check that
   1, 107-109 and 116-127 are still free, that 13-15, 35-37 and 99-106 are
   still its RAM and PSG options alone (this core's RAM lines, RAM bank and
   Empty reads lie there), that menu mask bits D-F are free,
   and that upstream has no `v` entry with our number. If upstream took a
   bit, move the fault fields: only the faults core's own settings file is
   affected.
   - **Part B:** also that upstream took neither ioctl index 1 nor an `I`
     entry in CONF_STR (`confstr` fails on either), and that the download
     block's condition still reads as `loadpath` expects. If upstream
     takes index 1, no single-digit index is free: the faults file then
     needs another way in.
2. The decoder: a new override branch in the data mux needs its tag.
   `python sim/check_static.py` finds a missing one, and checks the bits
   of item 1 too (`bits`), the wiring and the Faults page. It runs six
   checks: `tags`, `wiring`, `confstr`, `bits`, `flt`, `loadpath`.
3. `python sim/run.py`: the four testbenches (`tb_fault_inject`,
   `tb_address_decoder_tags`, `tb_fault_config`, `tb_fault_file`). It
   patches sim-only copies of four upstream lines that GHDL rejects
   (ruling FR1), and stops with "PATCH FAILED" if upstream changed one of
   them: update its `PATCHES`.
4. Build (10.1), the faults-off check (11.2), and a few faults: bank 2 D4,
   OS $E000 chip out, POKEY out, VCOUNT stuck at 0. With Part B, a faults
   file too: load one, F10, the popup.

## 13. Approaches considered

**Where to inject.**

- **A. One block on the read path, a tag from the decoder, taps beside
  POKEY and the PIA (chosen).** Every fault lives in one new file; the
  rest is wiring and one-line tags. The faulted bus has no path to the HPS:
  safety by wiring, visible in four port maps. Faults mean what sim.py
  means (what a register or memory read returns), so the two compare one
  to one. Against: the decoder's own `last_bus_reg` still sees unfaulted
  bytes, so the block keeps its own for empty reads (5.4), and upstream's
  own empty reads just after a faulted read can differ from a real bus by
  the faulted bits. The 39 tag lines are the one place a rebase may
  conflict.
- **B. Taps at the decoder's mux inputs** (the `SDRAM_DATA` in the RAM and
  OS ROM branches replaced by faulted copies). Exact source with no tag,
  and `last_bus_reg` sees faulted bytes. But the same branches serve the
  HPS's DMA reads of Atari RAM (PBI/HSIO sector writes, uploads), so every
  tap would have to be gated by `MEMORY_READY_CPU`/`ANTIC`: safety by
  timing, not by wiring. And the fault logic spreads over six to eight
  places in a 650-line process.
- **C. Edits inside each chip** (stop POKEY's polynomial counter and
  timers in `pokey.vhdl`, DDR reads in `pia.vhdl`, collision registers in
  `gtia.vhdl`, VCOUNT in `antic.vhdl`, a RAM wrapper). The most faithful
  inside a chip (a dead timer's channel would go quiet too), but five or
  more of Mark Watson's files change, each a rebase conflict, and the
  faults stop matching sim.py's register-level models. A keeps the useful
  part: its POKEY and PIA taps act on the chips' enables, data and address
  from outside their files.
- **D. In the memory controller** (`sdram_statemachine`). Rejected: it
  also serves HPS downloads and uploads, the PokeyMax sample and SID
  engines, cartridge flash and the ROMs' loading.

**How to choose a fault.**

- **E. OSD status bits (chosen).** No Main_MiSTer change, the standard
  MiSTer way, visible on screen, saved per core. Limited to 15 bits: hence
  two slots, a shared data bit and a 24-entry chip list.
- **F. A fault file through an OSD file entry. Built in Part B, beside
  E** (section 16), as `"P6FC1,FLT,Load faults;"`. Not `FC10`, as first
  written here: Main_MiSTer reads one index character after `FC`, and 1
  was the free one. The three points against it below were answered so:
  the file is made by a tool (`sim/flt.py`, and the diag repo's
  `mkfaults.py`); a remembered file is announced by a popup at every
  reset (ruling PB22); and the download path changed by one guard, which
  `loadpath` pins (section 8).

  The first text, as considered: an entry `"P6FC10,FLT,Fault file;"`.
  Main_MiSTer already loads such a file, and remembers it for the next
  core load, so no Main_MiSTer change; the core would catch index 10 into
  a register file instead of SDRAM, as it already does the VBXE palette
  (index 2). Any number of faults, address ranges and masks, and a Python
  tool could write the file from sim.py's flags. Against: a file to edit
  for each test; a remembered file silently brings a fault back at the
  next core load (against "defaults off"); and it touches the ioctl
  download path. The way to grow if 15 bits get tight.
- **G. A hidden HPS-side config** (a file Main_MiSTer reads, or a register
  set through `hps_ext`). Needs a Main_MiSTer change. Rejected.

The pick: A with E. Part B added F.

## 14. Mike's answers (2026-11-27)

Mike approved the design: "add 4 back. and I approve". The coordinator's
proposed answers stand, except 4, which Mike put back in.

1. **Two at once** (one RAM fault, one chip or ROM fault): enough.
   *2026-12-24:* no longer. Mike asked for two chip faults from the menu,
   "two chip error lines that are the same options": "Chip 2" (section
   6).
   *Part B:* that is still the menu's limit. A faults file sets any
   number at once.
2. **The $F000 chip out**: kept, though it shows only a dark screen, as a
   real 800 would.
3. **RAM faults**: the base 64K first. The 130XE's extended banks
   (sim.py's `--stuck xN`) come later.
4. **The cartridge byte: kept** (Mike: "add 4 back").
   - The byte sits in padding that test 1's cartridge self-check reads (its
     CRC32 covers each code bank's $A000-$BEFF) and nothing executes.
   - The byte is bank 21's $BEFF: `CART_OFFSET` = 16#2BEFF#
     (`CART_BYTE` in `fault_inject_pkg`), confirmed against diag 0.16's
     8 Mbit `.car`. Bank 21 is a dead-test program bank (`rread-XC0_0`,
     code $A000-$A461); the rest up to $BEFF is padding. Each read returns
     a new random byte.
   - Not banks 0 to 2: each code bank checks its own 16-bit bank sum when
     it is entered (`romsum`, every byte of the bank). A varying byte
     there would stop the suite with a load error before test 1.
   - Test 1's `selfchk` CRC-checks banks 0 to 2 and the dead test's
     program banks 5 to 87, so bank 21 is read. Nothing sums or executes
     its padding.
   - If the cartridge's layout changes, the rule is: a bank in the
     `selfchk` range above 2 whose $BEFF is padding. Then `CART_BYTE`
     changes and the core is rebuilt.
   - *Part B:* only the menu's "Cart byte varies" needs that rebuild. A
     faults file carries the offset in `F_CART_BYTE` (16.2), so a rebuilt
     cartridge needs a new file, not a new core.
   - Expected result: test 1's item 6, "this program's own copy fails its
     CRC32", every run or nearly.
5. **"Like hardware" on an XL/XE**: $FF, from Altirra's help. It stays a
   menu choice, so other readings can be tried.
6. **A fault that starts later**: all 15 free status bits are in use
   ("Chip2"'s five, later, are the PokeyMax PSG options'), so
   the "from 30 s" variants go into the chip list's spare entries as
   "PIA A1 pin at 0 from 30 s" and "PIA A1 pin at 1 from 30 s" (sim.py's
   `--piaaat 30`). A counter in the block counts machine cycles
   (`ENABLE_179`) and starts again at every reset that raises `areset`:
   F10, the OSD's Cold Reset, a cartridge mount, and on an XL/XE F9 too
   (ruling FR8). So on an XL/XE, F9 starts the 30 s again. On the
   OSD they read "PIA A1 at 0 from 30s" and "PIA A1 at 1 from 30s", to fit
   (ruling FR11, section 6).
   *Part B:* the cycle counter became a seconds counter, 16 bits that
   stop at 65535 (`fault_inject.vhd:735-750`). The two menu entries are
   `F_PIA_LATE` = 30. A file can set any number of seconds up to 255
   there, and up to 65535 for a RAM bit that turns flaky (N10).
7. **GTIA**: all 16 collision registers read 0 in their low four bits, as
   designed. That is wider than sim.py's P0PF-P3PF; the comparison table
   says so.
8. **VCOUNT**: stuck at 0, stuck at 200, and tops at 128.
9. **A saved fault: cleared at core load** (`hps_io`'s `status_set`), so a
   session never starts in a fault by surprise. Faults are picked fresh
   each time.
   *Part B:* that holds for the menu's picks. A loaded faults file is
   remembered and comes back at every core load, as Part B was asked to
   do; a popup at every reset says so (section 8; 16.4).
10. **Random**: free-running, so each run differs, as a real floating bus
    does.
11. **POKEY's timer faults** also stop the timer's IRQ: fine, that's the
    hardware's behaviour.
12. **The core's own empty reads** (RAM above the configured size, unused
    I/O pages) follow "Empty reads" too.

## 15. Work order

Each step a commit on `faults`, never pushed:

1. `fault_inject.vhd` and its testbench: identity with `CONFIG` = 0 (now
   `FAULTS`), then
   each fault's row in 5.3.
2. The `READ_SOURCE` tags in `address_decoder.vhdl`.
3. `atari800core.vhd`: the instance and the re-pointed port maps; the
   `FAULT_CONFIG` port through `atari800core_simple_sdram.vhd` and
   `atari800top.vhd`.
4. `Atari800.sv`: the `ifdef` blocks (the Faults page, `v,90`, the `V`
   text, the menu masks, the latch) and the connection.
5. `Atari800_Faults.qpf`, `.qsf`, `files800.qip`.
6. Build, compare timing and size with upstream, copy the `.rbf`.
7. The faults-off check (11.2), then 11.3: the rows with a simulator check
   first, then the first looks.

## 16. Part B: the faults file and the new faults

Built 2026-11-29 and 2026-11-30: the Part B plan's Tasks 1 to 7 (commits
744b259 to 5358993) and Task 8a's two small code changes (9c86d05). The
spec is the diag repo's `docs/superpowers/specs/2026-11-29-fault-suite-design.md`
("Part B", and the "Core" column of "New fault models"). Rulings PB1 to
PB29 are in the ledger. File references here are to the branch at
9c86d05.

Two things were asked for:

- A small faults file (`.flt`) that sets any number of faults at once and
  comes back at every core start with no key pressed.
- The fault suite's new core faults, N1 to N14.

### 16.1 The fault vector

- The choice of faults is a 224-bit vector, `fault_vec`: 28 bytes, byte
  `idx` at bits `8*idx+7 downto 8*idx` (`fault_inject.vhd:75-78`, `:119`).
  Since the scout's part 1 it is 320 bits, 40 bytes: the whole body of a
  file (17.2).
  Each fault has its own field, and all 0 is "no fault".
- The vector is `fault_inject`'s `FAULTS` port (`:448`), `FAULT_CONFIG` on
  the three wrappers (5.1) and `fault_cfg` in `Atari800.sv` (`:332`, and
  `224'd0` in the `else`, `:341`).
- It is also the body of a faults file, byte for byte: body byte `idx` is
  file offset 8 + `idx`.
- The menu's two picks become a vector through `menu_to_wide`
  (`fault_inject.vhd:296-362`), and `merge_faults` joins the file's vector
  with it (16.5).
- `any_fault` (`:282-294`) is true when some byte is set, other than a
  "value only" one: `F_PIA_LATE`, `F_EMPTY`, `F_CART_BYTE`'s three bytes
  and `F_RAM_FLAKY_START`'s two. While it is false, `fault_inject` is a
  wire.
- No RAM or ROM may be inferred, since block RAM is full (ruling FR4). So
  the vector lives in registers: 224 for the file and 224 for the latch.
  The package's functions are compares and byte copies, with no `case`
  that returns constants (ruling PB2; `fault_inject.vhd:189-193`).

### 16.2 The `.flt` file, version 1

Version 2 (17.2) adds the inputs in body bytes 28-32 and 34; this section
is version 1, which the core still reads, and every rule here holds for
both but where 17.2 says otherwise.

48 bytes, fixed. Bytes are little-endian. `sim/flt.py` is the reference
writer and reader; the diag repo's `tools/mkfaults.py` copies its rules.
The user's version of this section, with `flt.py make`'s syntax,
examples and the nine sample files decoded, is
[`FAULTS-MENU.md`](FAULTS-MENU.md).

| Offset | Bytes | Header field | Value |
|---|---|---|---|
| 0 | 4 | magic | `41 38 46 4C` ("A8FL") |
| 4 | 1 | version | `01` |
| 5 | 1 | body length | `28` (40) |
| 6 | 2 | sum | the 40 body bytes added, mod 65536 |

The body is the 28 field bytes, then 12 reserved bytes that must be 0. A
field's 0 is "no fault". "Value only" means the byte alone is no fault.

| Offset | idx | Field | May set | Meaning | For |
|---|---|---|---|---|---|
| 8 | 0 | `F_FLAGS0` | `FF` | bit 0 `B_POKEY_OUT`; 1 `B_POKEY_RANDOM_T1`; 2 `B_POKEY_T4`; 3 `B_SEROUT_DEAD`; 4 `B_PIA_OUT`; 5 `B_PIA_DDR_FF`; 6 `B_GTIA_COLL`; 7 `B_GTIA_OUT` | menu 8-12, 17; N7; N6 |
| 9 | 1 | `F_FLAGS1` | `7F`, v0.9 `FF` (bit 7 `B_WEAK_POWER`, 20.2) | bit 0 `B_ANTIC_OUT`; 1 `B_RDY_HELD`; 2 `B_TRIG3_LOW`; 3 `B_PB0_LOW`; 4 `B_AUDIO_MUTE`; 5 `B_VIDEO_OFF`; 6 `B_CART_BYTE` | N14; N12; N4; N5; N8; N9; menu 21 |
| 10 | 2 | `F_PIA_SEL` | `0F` | bits 1:0 the PIA's A0, bits 3:2 its A1: `10` held at 0, `11` held at 1, `0x` free | menu 13-16, 22, 23 |
| 11 | 3 | `F_PIA_LATE` | `FF` | seconds after a reset before A1 is held; 0 = at once. Value only | menu 22, 23 |
| 12 | 4 | `F_VCOUNT` | `03` | 1 stuck at 0; 2 stuck at 200; 3 tops at 128 | menu 18-20 |
| 13 | 5 | `F_EMPTY` | `03` | empty reads: 0 like hardware, 1 last bus byte, 2 $FF, 3 random. Value only | 5.4; N13 |
| 14 | 6 | `F_OS_OUT` | `0E` | OS chip out, 400/800 only: bit 1 $D800, 2 $E000, 3 $F000 | menu 1-3 |
| 15 | 7 | `F_OS_FLAKY_AT` | `0F` | flaky in: bit 0 $C000-$CFFF, 1 $D800-$DFFF, 2 $E000-$EFFF, 3 $F000-$FFFF | menu 4-7 |
| 16 | 8 | `F_OS_FLAKY` | `FF` | the data bits that are flaky there | menu 4-7 |
| 17, 18 | 9, 10 | `F_OS_STUCK0`, `F_OS_STUCK1` | `FF` | data bits stuck at 0, at 1, on every OS ROM read | N2 |
| 19, 20 | 11, 12 | `F_CART_STUCK0`, `F_CART_STUCK1` | `FF` | the same on every cartridge read | N2 |
| 21 | 13 | `F_CART_OPEN` | `FF` | data lines open on cartridge reads: those bits take the empty value's bits | N3 |
| 22-24 | 14-16 | `F_CART_BYTE` | `FF FF 7F` | the image offset of the byte that varies, used with `B_CART_BYTE`. Value only | N3; menu 21 |
| 25, 26 | 17, 18 | `F_BUS_STUCK0`, `F_BUS_STUCK1` | `FF` | data bits stuck on every read the CPU and ANTIC make, whatever the source | N2 |
| 27 | 19 | `F_NOISE` | `0F` | n = 1 to 15: one bit flips on a read with chance 2^-n | N11 |
| 28 | 20 | `F_RAM_MISSING` | `0F` | banks missing: bit 0 bank 1 ($0000-$3FFF) to bit 3 bank 4 | menu |
| 29 | 21 | `F_RAM_STUCK_AT` | `0F` | the banks the two stuck masks apply to | N1 |
| 30, 31 | 22, 23 | `F_RAM_STUCK0`, `F_RAM_STUCK1` | `FF` | data bits stuck at 0, at 1 | N1 |
| 32 | 24 | `F_RAM_FLAKY_AT` | `0F` | the banks with flaky bits | N10 |
| 33 | 25 | `F_RAM_FLAKY` | `FF` | the flaky data bits | N10 |
| 34, 35 | 26, 27 | `F_RAM_FLAKY_START` | `FF FF` | seconds after a reset before they turn flaky; 0 = at once. Value only | N10 |
| 36-47 | | reserved | `00` | must be 0 | |

The table is the package's (`fault_inject.vhd:80-163`). `sim/check_static.py
flt` holds `flt.py` to it: the indexes, the lengths, the 40 "may set"
masks, and the two files below.

- **The reference file,** the over-voltage set on an 800XL (a RAM bit D3
  stuck at 0 in every bank, the $E000 part's D0 flaky, PIA out, GTIA not
  there): `41 38 46 4C 01 28 AC 00`, then the body `90 00 00 00 00 00 00
  04 01`, 12 x `00`, `0F 08`, 17 x `00`.
- **`none.flt`:** `41 38 46 4C 01 28 00 00` and 40 x `00`.

**What the core refuses** (`fault_file.vhd:140-191`). A file is taken
whole or not at all:

- A byte of the magic, the version or the body length is wrong.
- A body byte has a bit outside its "may set" mask (`byte_mask`,
  `fault_inject.vhd:261-280`). For the reserved bytes the mask is 0.
- The sum doesn't match.
- The file is not exactly 48 bytes. The core counts the bytes itself and
  doesn't read `ioctl_addr`. The count stops at 63, so a long file can't
  wrap back into byte 0 (`fault_file.vhd:84`, `:170-172`; ruling PB5).
- A download with no byte at all is an empty file. It isn't refused: it
  means "no faults", and it clears a file accepted before
  (`:131-136`, `:178-179`).

`FILE_FAULTS` is the accepted file's 28 bytes, and all 0 otherwise: from
the first clock of a download until that download is accepted (`:199`).
Bytes of other downloads are never taken, since `DOWNLOAD` is
`ioctl_download` while the index is 1 (ruling PB6; `tb_fault_file`'s
`other_traffic`).

**`F_CART_BYTE`: 22 bits can be reached.** The field's mask allows 23
(`FF FF 7F`), and the block compares all 23 with `CART_OFFSET`
(`fault_inject.vhd:693`, `:817`). `CART_OFFSET` is `SDRAM_ADDR(22 downto
0)` (`atari800core.vhd:750`), and on a cartridge read that address is
`"010"` and 22 bits of the cartridge's own address
(`address_decoder.vhdl:967`). So bit 22 is always 0 on a cartridge read,
and an offset of 4 MiB or more never matches: the file is accepted, the
byte never varies, and `B_CART_BYTE` still counts as a fault (below). A
writer should refuse an offset past the image; `mkfaults.py` is to do so
(Part B Task 4's review).

**The writer is stricter than the core** (rulings PB24 to PB26;
`flt.py:124-163`). `flt.py` writes and accepts only canonical encodings,
and `python sim/flt.py show` marks a file the core takes that isn't one
(exit 3; 1 when the core refuses the file, 2 when it can't be read). It
refuses:

- `F_PIA_SEL` with a half of `01`. `01` holds nothing.
- A group's masks set while its `_AT` byte is 0, or its `_AT` byte set
  while its masks are all 0. The groups are the RAM stuck, RAM flaky and
  OS flaky ones.
- A "value only" field with nothing to use it: `F_PIA_LATE` without A1
  held, `F_CART_BYTE` without `B_CART_BYTE`, `F_RAM_FLAKY_START` without
  `F_RAM_FLAKY_AT`. `F_EMPTY` alone is legal: it is the bus model.
- A data bit in both masks of a stuck pair.

**The core takes all of those, and an encoding that does nothing still
counts as a fault** (ruling PB24). `any_fault` looks only at whether a
byte is set. So a hand-made file with `F_PIA_SEL` = $01, $04 or $05, or
with a mask whose `_AT` byte is 0, holds no line and faults no read, yet
it puts the core's own empty reads on `F_EMPTY`'s model (5.4) and takes
"Empty reads" away from the menu (16.5). The core stays simple, and the
PC tool never writes such a file.

### 16.3 How a file loads, and how to end it

- **The entry** is `"P6FC1,FLT,Load faults;"` on the Faults page
  (`Atari800.sv:209`). It takes no status bit and no menu-mask bit.
- **Main_MiSTer does the remembering.** Four facts were read line by line
  in Main_MiSTer at 8f2fc4c before Part B's Task 1 (ruling PB13; the
  ledger has each file and line):
  1. An `FC` file is remembered (as `config/ATARI800.f1`) and sent again
     at every core load, before the settings and before the reset pulse.
     So a remembered file's faults are on from the first boot.
  2. Index 1 was unused by the core and by Main_MiSTer's Atari support.
  3. An info popup that arrives while the OSD is open is dropped.
  4. Backspace in the file browser clears the remembered name.
- **In the core** the download is ioctl index 1: `fault_file_sel`
  (`Atari800.sv:363`) gates `fault_file`'s `DOWNLOAD` (`:624`) and keeps
  the download block off the DMA (`:460`; section 8).
- **Nothing changes at the load.** The file's faults are latched at the
  next reset that raises `areset`, like a menu pick: F10, the OSD's Cold
  Reset, a cartridge mount, core load, and on an XL/XE F9 too.
- **To end it:**
  - load `none.flt` and press F10; or
  - open "Load faults", press Backspace in the file list, and load the
    core again.

  The Faults page's None doesn't end a file's faults.

Three things an index 1 download does that look wrong and aren't:

- **`LED_USER` lights during the load.** Upstream's `file_download` is
  `ioctl_download` with any index but 99 (`Atari800.sv:449`), and it
  drives the LED (`:32`). It is a 48-byte download, so the flash is
  short.
- **`HPS_DMA_ADDR` shows the SID-data address.** With index 1 the address
  mux falls through to its last branch (`:708`, `:886`). No request goes
  with it: `dma_req` is raised only inside the guarded block (`:460`), so
  the DMA does nothing with the address.
- **`fault_file_sel` stays 1 after the load,** until Main_MiSTer's next
  index command: `hps_io` changes `ioctl_index` nowhere else
  (`sys/hps_io.sv:663-666`). It does nothing while no download runs:
  `fault_file` takes a byte only while `DOWNLOAD` is 1
  (`fault_file.vhd:140`), and with no download or upload the download
  block takes its `else` in any case.

### 16.4 The popups

CONF_STR's `I` entry (`Atari800.sv:227`) holds four texts. `fault_file`
raises `INFO_REQ` for one clock with the text's number on `INFO`, and
`hps_io` keeps the number at `INFO_REQ`'s rising edge
(`sys/hps_io.sv:292-293`).

The `I` entry is CONF_STR's last but one, after every menu row. The
selection loop of `menu.cpp` counts an `I` entry and the display loop
draws no row for it (`:2644-2697`, `:2219-2496`), so anywhere above a row
it would move that row's pick: the rule is "no non-drawn line before a
drawn row" (section 6; `sim/check_static.py menumap`). The popup doesn't
mind: `show_core_info` walks the entries from index 2 and takes the
first that starts with `I` (`user_io.cpp:2609-2628`).

| `INFO` | Text | When |
|---|---|---|
| 1 | Faults file loaded | a download ends and the file is accepted, with some field byte set |
| 2 | Faults file REFUSED | a download ends and the file is refused; and at the end of every reset after that, until another file loads |
| 3 | Faults file: no faults | a download ends with an accepted file whose 28 field bytes are all 0 (`none.flt`), or with no byte at all |
| 4 | Faults file ACTIVE | at the end of every reset (`areset`'s fall) while an accepted file with some field byte set is loaded |

(`fault_file.vhd:115-124`, `:175-191`.)

- **The popup at every reset is the one to count on** (ruling PB22).
  Main_MiSTer drops a popup that arrives while the OSD is open, and a
  file is loaded from the OSD. So "loaded" is often lost, and "ACTIVE"
  at the next F10 is the one seen. Mike was told on
  2026-11-30 and may override it: showing it only at the first reset
  after a load would be one flag.
- **No popup at F10 means no file's faults were latched,** with the one
  exception of corner 1 below. That needs the OSD closed at the reset's
  end: Main_MiSTer drops a popup that arrives while the OSD is open
  (fact 3 of 16.3). F10 on the keyboard is such a reset. A reset made
  from the OSD (its "Cold Reset", a cartridge mount) may end with the OSD
  open: there a missing popup proves nothing.
- **"REFUSED" and "no faults" while the Atari runs don't mean nothing is
  in force.** They describe the file. The latched vector changes only
  while `areset` is high (`fault_config.vhd:158`), so the faults of a
  file loaded and latched earlier keep acting until the next reset. That
  reset then takes nothing from the file. The same holds for "loaded": the
  new file acts from the next reset.
- **"ACTIVE" is about the file's bytes, not `any_fault`.** A file that
  sets only a "value only" byte (say `F_EMPTY` alone) shows "loaded" and
  "ACTIVE", though by itself it faults nothing: it sets the bus model for
  whatever the menu picks (`fault_file.vhd:117`, `:182`).
- **A download's popup wins over a reset's in the same clock,** and a
  reset that ends during a download raises nothing, since `valid` and
  `refused` are both 0 then (`:44-49`).
- **Two popups in two clocks in a row are one popup.** If `areset` falls
  in the clock after a download ends, `INFO_REQ` is high for two clocks:
  one rising edge, so `hps_io` shows the first, the download's
  (`:51-54`; `tb_fault_file`'s `adjacent_clock`).

**The one-clock corners** (ruling PB27; `tb_fault_config`'s
`popup_and_latch`, `sim/tb_fault_config.vhd:1133`). `fault_file` judges
"ACTIVE" at `areset`'s fall; `fault_config` latches `FILE_FAULTS` on each
clock `areset` is high. They part in two cases, both pinned as they are
and not closed:

1. **A download starts in a reset's last clock.** The latch has the file
   as it stood. `fault_file`'s `valid` is 0 by `areset`'s fall, so no
   "ACTIVE" comes. This is the one case of a file's faults in force with
   no popup, and it lasts until the next reset.
2. **A download ends in a reset's last clock.** The reset ran with the
   file still loading, so the latch has 0. The download's popup and the
   reset's are back to back: one edge, "loaded", not "ACTIVE". Nothing is
   in force until the next reset, which says "ACTIVE".

Both err on the safe side: "ACTIVE" never shows with nothing in force.
And neither happens in use: Main_MiSTer sends an `FC` file before its
reset pulse (fact 1 of 16.3), and a load from the menu happens with the
Atari running. Only a hand-timed download during a reset gets there.

### 16.5 The menu and the file together

Both apply (ruling PB19). On each clock with `areset` high the latch
takes `merge_faults(file, menu)` (`fault_inject.vhd:364-436`;
`fault_config.vhd:164`):

| Fields | Rule |
|---|---|
| `F_FLAGS0`, `F_FLAGS1`, `F_OS_OUT`, the OS, cartridge and bus stuck masks, `F_CART_OPEN`, `F_RAM_MISSING`, `F_RAM_FLAKY_AT`, `F_RAM_FLAKY` | ORed |
| the RAM stuck group: `F_RAM_STUCK_AT`, `F_RAM_STUCK0`, `F_RAM_STUCK1` | the file's three bytes if the file's `F_RAM_STUCK_AT` is not 0, else the menu's (ruling PB20) |
| the OS flaky group: `F_OS_FLAKY_AT`, `F_OS_FLAKY` | the file's two bytes if the file's `F_OS_FLAKY_AT` is not 0, else the menu's (PB20) |
| `F_VCOUNT`; each 2-bit half of `F_PIA_SEL` | the menu's if it is not 0, else the file's |
| `F_PIA_LATE` | the menu's if the menu holds A1, else the file's |
| `F_CART_BYTE` | the file's if the file has `B_CART_BYTE`, else the menu's |
| `F_NOISE`, `F_RAM_FLAKY_START` | the file's: no menu pick sets them |
| `F_EMPTY` | the file's if the file has any byte set, else the menu's (ruling PB21) |

- **A group is one fault, so it is never mixed (PB20).** The Part B
  plan's first text ORed the RAM stuck and OS flaky bytes. That would
  have made a fault neither side named: the menu's bit in the file's
  banks. A proof must be able to name its faults, so the file's group
  replaces the menu's. To have both, put both in the file.
- **The rule is keyed on the `_AT` byte.** So a file group that does
  nothing, `F_OS_FLAKY_AT` set with `F_OS_FLAKY` 0, still overrides the
  menu's OS flaky pick (`fault_inject.vhd:394-396`), and the same for the
  RAM stuck group (`:385-388`). `flt.py` doesn't write such a group
  (16.2).
- **The menu's "Empty reads" is ignored while a file with any byte set
  is loaded (PB21).** The file owns the bus model. Mike may change the
  line and see nothing change. "Any byte" includes the "value only" ones
  and `F_EMPTY` itself (`:430`); with `none.flt`, or no file, the menu's
  line applies as before.
- **The file is not gated by `fault_ok`.** The clear at core load is for
  the menu's picks only (`fault_config.vhd:158-164`;
  `file_needs_no_fault_ok`).
- **A reset during a download latches no part of a file:**
  `FILE_FAULTS` is 0 while one loads (`reset_mid_download`).

### 16.6 N13: the 130XE's floating bus

"Like hardware" (`F_EMPTY` = 0) reads a random byte on a 400/800 and $FF
on an XL/XE (`fault_inject.vhd:782-784`). An XE's bus floats, so the
130XE configuration should read a random byte too.

- **The rule is in the latch, not in the block.** If `XE` is 1 and the
  merged `F_EMPTY` is 0, the latch stores 3, "random"
  (`fault_config.vhd:165-167`). `fault_inject` didn't change for it.
- **`XE` is "XL/XE with RAM XL at 128K"**: `~menu_mode800 &
  (status[15:13] == 3'd1)` (`Atari800.sv:646`; ruling PB23). No status
  bit is free to name the machine, and 128K is how the 130XE
  configuration is set up. An 800XL set to 128K therefore reads a
  floating bus too, unless `F_EMPTY` or the menu's "$FF" says otherwise.
- **A 130XE setup always latches `F_EMPTY` = 3, fault or no fault.** With
  no fault that changes nothing: `F_EMPTY` is "value only", `any_fault`
  stays false and the block is a wire (`xe_like_hw`, `xe_no_fault`).
- **The menu's "$FF" can't override it while a file is loaded.** With a
  file whose `F_EMPTY` is 0, the merge takes the file's 0 and ignores the
  menu's line (PB21), and then N13 turns the 0 into 3. PB23's "unless the
  menu's $FF overrides" holds only with no file, or `none.flt`. To have
  $FF on a 130XE with a file, set `F_EMPTY` = 2 in the file.

### 16.7 The new faults, N1 to N14

"Block" lines are `fault_inject.vhd`'s; "core" lines are
`atari800core.vhd`'s. Every read fault acts on the reads the CPU and
ANTIC make, and on nothing the HPS reads.

| | Fault | Field | What it does | Where |
|---|---|---|---|---|
| N1 | Several RAM bits at once (a 16Kx4 or 64Kx4 DRAM) | `F_RAM_STUCK_AT`, `F_RAM_STUCK0`, `F_RAM_STUCK1` | on a base RAM read in a bank of the mask, the bits of `STUCK0` read 0 and the bits of `STUCK1` read 1 | read path; block `:804`, `:849-856`, `:886-887` |
| N2 | A bit stuck by read source | `F_OS_STUCK0/1`, `F_CART_STUCK0/1`, `F_BUS_STUCK0/1` | the same two masks on every OS ROM read (the self-test ROM included), on every cartridge read, or on every read whatever its source | read path; block `:849-856`, `:889-890` |
| N3 | A cartridge line open; a cartridge byte that varies | `F_CART_OPEN`; `B_CART_BYTE` with `F_CART_BYTE` | on a cartridge read each bit of the mask takes that bit of the empty value; the byte at the offset reads a new random byte each time | read path; block `:848`, `:883-884`; `:817`, `:828` |
| N4 | The cartridge not seen | `B_TRIG3_LOW` | on an XL/XE only: TRIG3 ($D013, and every $20 up the page) reads bit 0 = 0 | read path; block `:834`, `:876-878` |
| N5 | PORTB bit 0 held low: the OS ROM switched out | `B_PB0_LOW` | the MMU sees PB0 = 0. The PIA's own readback is unchanged | block `:938`; core `:759`, `:769` |
| N6 | GTIA not there | `B_GTIA_OUT` | page $D0's reads are empty reads; GTIA's write enable is held off, so it keeps its reset state; the colour is 0; the speaker is held at rest | block `:814`, `:926`, `:928`, `:930`; core `:781`, `:835`, `:839`, `:760` |
| N7 | SEROUT dead | `B_SEROUT_DEAD` | POKEY's serial out is held at 1, the line's idle level. POKEY itself works | block `:939`; core `:486`, `:761` |
| N8 | The sound path dead | `B_AUDIO_MUTE` | `AUDIO_L` and `AUDIO_R` are 0: POKEY, the words and the speaker are all lost from the output | `fault_config.vhd:174`; `Atari800.sv:610-611` |
| N9 | The video buffer dead | `B_VIDEO_OFF` | the colour is 0; nothing else. The chips work | block `:717`, `:930`; core `:760` |
| N10 | A RAM fault that starts warm | `F_RAM_FLAKY_AT`, `F_RAM_FLAKY`, `F_RAM_FLAKY_START` | once the seconds counter has reached `START`: on a base RAM read in a bank of the mask, the bits of `F_RAM_FLAKY` are inverted on a random half of the reads | read path; block `:674`, `:840`, `:843` |
| N11 | Supply noise | `F_NOISE` = n | on any read, with chance 2^-n, one data bit chosen at random is inverted | read path; block `:701-703`, `:841`, `:844` |
| N12 | RDY held after a WSYNC write | `B_RDY_HELD` | after a write to WSYNC ($D40A, and every $10 up the page), RDY into the CPU is 0 until the next reset: the CPU stops | block `:770-779`, `:934`; core `:431`, `:759` |
| N13 | The XE's bus floats | (none: `XE`) | 16.6 | `fault_config.vhd:165-167` |
| N14 | ANTIC not there | `B_ANTIC_OUT` | page $D4's reads are empty reads; ANTIC's write enable is held off, so it keeps its reset state; RDY into the CPU is always 1; the colour is 0 | block `:815`, `:927`, `:934`, `:717`; core `:441`, `:431` |

Notes on single faults:

- **"Not there" is built as "POKEY out" was** (Part B plan, decision 8):
  the chip's page reads empty and its write enable is held off, so the
  chip stays in its reset state. The chip files don't change.
- **GTIA's speaker rests at 0** (ruling PB9). `GTIA_SOUND` is `not
  CONSOL_OUT(3)`, and GTIA's reset sets its CONSOL outputs to 1
  (`gtia.vhdl:677`), so the rest level is 0, and "GTIA not there" holds
  0 (`fault_inject.vhd:928`). The Part B plan's first text said 1, and
  was corrected.
- **"GTIA not there" beats the collisions and TRIG3; "ANTIC not there"
  beats VCOUNT and RDY held.** An empty read replaces the byte before a
  register's own fault is looked at (16.8), and `RDY_OUT` is 1 with
  `B_ANTIC_OUT` whatever `B_RDY_HELD` says (`:934`).
- **"ANTIC not there" is "no DMA, no NMI", with two exceptions.** With
  DMACTL and NMIEN at their reset value 0, ANTIC fetches no display data
  and raises no DLI or VBI, and never holds RDY for WSYNC. But:
  - its memory refresh cycles go on (`antic.vhdl:1099-1102`), so the CPU
    still loses those cycles on every line; and
  - on a 400/800 the Reset key's NMI still comes: `RNMI_N` reaches the
    NMI output past NMIEN (`antic.vhdl:1124`).

  So the core's cycle count per line differs from a simulator model with
  no ANTIC at all (Part B Task 5's review).
- **With VBXE on, "video off" blanks only GTIA's index.** The tap is on
  GTIA's colour output, an index, before the palette. VBXE takes the
  same faulted `COLOUR` (`atari800core.vhd:578`) and makes its own
  picture: its overlay and its palette still show. The setup of 11.1 has
  VBXE Disabled, and there the picture is black (Part B Task 6's review).
- **RDY falls one machine cycle sooner than the real ANTIC's** (ruling
  PB28). The real one lowers RDY a cycle and a half after the WSYNC
  write (`antic.vhdl:1695`); the block does it from the next clock. RDY
  then stays low for ever, so the CPU stops at the same `STA WSYNC`
  either way. RDY never stops a 6502 write cycle (`cpu.vhd:118`), so the
  CPU stops at its next read; a simulator model of N12 must do the same.
- **PB0 low changes the MMU's view only.** The tap feeds
  `PORTB_OPTIONS`, which is 0 on a 400/800 in any case
  (`atari800core.vhd:763-772`), so N5 does nothing there. `PORTB_OUT <=
  PORTB_OUT_INT` (`:913`) stays raw: in XL mode it loops back into the
  PIA's port B input (`atari800core_simple_sdram.vhd:242`), and the CPU
  must read back what it wrote.
- **`B_AUDIO_MUTE` is latched like every fault** and acts outside the
  block. Inside the block it only counts as a fault (ruling PB16).

### 16.8 Several faults on one read; time

**The order** (`fault_inject.vhd:506-519`, `:858-893`):

1. The whole byte. An empty read replaces it: a missing RAM bank, an OS
   chip out, POKEY, PIA, GTIA or ANTIC out, or the core's own empty read
   while any fault is on. Otherwise a register's own fault does: RANDOM,
   a PIA DDR, the collisions, VCOUNT, TRIG3, the cartridge byte.
2. The inversions: the flaky OS bits, the flaky RAM bits, the noise.
3. The cartridge's open lines, which take the empty value's bits.
4. The stuck masks of the read's source: RAM, OS ROM or cartridge.
5. The bus's stuck masks.

So a stuck line holds even on an empty read (`order_empty_then_stuck`).

- **A bit in both masks of a stuck pair reads 1.** "At 1" wins in all
  four pairs (`:886-887`, `:889-890`; `stuck_pairs`). The bus's pair is
  applied last, so the bus's "at 0" beats a source's "at 1". `flt.py`
  refuses a bit in both masks of one pair (16.2).
- **Noise and a flaky bit can cancel in one read.** Step 2 is an XOR of
  the three (`:842-845`). When the noise picks a bit that the flaky group
  is inverting on that same read, the bit is inverted twice and reads
  true. With one flaky bit that is one of its inverted reads in 8 x 2^n.
  It is what
  two independent flips on one line give, and no check should count on
  both showing.
- **The LFSR's bits are kept apart** so the faults stay independent
  (`lfsr_bits`, `independent_fields`; section 7).

**Time is one seconds counter** (`:733-750`; Part B plan, decision 7).

- It counts `ENABLE_179` pulses, machine cycles, so it runs at machine
  time whatever the CPU's speed. `CYCLES_PER_SECOND` is 1,789,772: a
  second on NTSC, 1.009 s on PAL.
- It has 16 bits and stops at 65535 (18.2 hours). It is 0 while
  `areset` is high and starts again at each such reset. On a 400/800, F9
  doesn't restart it.
- `F_PIA_LATE` (8 bits) and `F_RAM_FLAKY_START` (16 bits) are compared
  with it: the fault is on once the counter is at or past the value
  (`:674`, `:723-724`).
- **A large `F_RAM_FLAKY_START` looks like no fault, and isn't quite.**
  Until the start no RAM read is touched. But `F_RAM_FLAKY_AT` and
  `F_RAM_FLAKY` are set, so `any_fault` is true from the reset, and the
  core's own empty reads are already on `F_EMPTY`'s model (5.4). On a
  400/800 with "like hardware" they read random bytes from the first
  cycle, where a machine with no fault reads the last bus byte. A check
  that compares the time before the start with a no-fault run must allow
  for that.

### 16.9 What counts as a fault

One rule (ruling PB16): any byte of the vector that is not "value only"
makes `any_fault` true (`fault_inject.vhd:282-294`, `:490-495`), and
while it is true the core's own empty reads follow `F_EMPTY`'s model.
That includes:

- a flag that changes only an output: `B_SEROUT_DEAD`, `B_VIDEO_OFF`,
  `B_PB0_LOW`, `B_RDY_HELD`;
- `B_AUDIO_MUTE`, which the block doesn't act on at all;
- a fault that hasn't started yet (16.8);
- `B_CART_BYTE` with an offset no cartridge read reaches (16.2);
- `B_TRIG3_LOW` or `F_OS_OUT` on the machine type they ignore;
- an encoding that does nothing: `F_PIA_SEL` = $01, $04 or $05, or a
  mask whose `_AT` byte is 0 (ruling PB24).

One rule beats a list of exceptions, and the cost is the last line: a
hand-made file can change empty reads without faulting anything else.

### 16.10 What stays raw

The safety rule of section 8 is kept by wiring. Seven lines of
`atari800core.vhd` stay on the raw signals, and `sim/check_static.py
wiring` fails if one of them moves (ruling PB12):

| Line | Why |
|---|---|
| `PBI_SNOOP_DATA <= MEMORY_DATA;` (`:405`) | everything the HPS reads |
| `gtia_mirror` `WR_EN => GTIA_WRITE_ENABLE` (`:885`) and `antic_mirror` `WR_EN => ANTIC_WRITE_ENABLE` (`:895`) | the freezer's copies of the registers |
| `mmu1` `GTIA_WR_ENABLE` (`:705`) and `ANTIC_WR_ENABLE` (`:708`) | the decoder's own outputs |
| `PORTB_OUT <= PORTB_OUT_INT;` (`:913`) | it loops back into the PIA (16.7) |
| `rdy_out <= antic_rdy;` (`:923`) | the core's RDY output |

Every tap goes through `fault1` and nowhere else. ANTIC's and GTIA's
`RESET_N` is the same signal as POKEY's, the PIA's and `fault1`'s, so
"not there" holds from the reset that latches it (Part B Task 5's
review).

### 16.11 Checks and tests

- `python sim/run.py`: four testbenches under GHDL, `--std=93c`:
  `tb_fault_inject`, `tb_address_decoder_tags`, `tb_fault_config`,
  `tb_fault_file`.
- `python sim/check_static.py`: seven checks.
  - `tags`, `bits`: as before Part B.
  - `wiring`: 24 signals, 57 uses, `fault1`'s 36 ports, the seven raw
    lines. It reads `fault_inject`'s entity, so a port the instance
    leaves out fails here and not at elaboration.
  - `confstr`: the Faults page, the `FC1` entry as the only file entry
    with index 1, and the `I` entry. Task 8a added Main_MiSTer's own
    rule: CONF_STR split on `;` has exactly one entry whose first
    character is `I`.
  - `flt`: `flt.py` against the package and the testbenches (16.2).
  - `loadpath`: index 1 kept off the DMA; the two instances' ports; each
    new wire declared and used exactly where expected.
  - `menumap` (the menu fix, rulings PB31 and PB32): Main_MiSTer's display
    and selection loops, modelled from `menu.cpp:2219-2496` and
    `:2644-2697`. For the main page and pages 1 to 9, with every mask bit
    clear and set, drawn row k must be the entry picked for k: no
    non-drawn line before a drawn row. It reads CONF_STR with the macro
    and without it, so upstream's own string is held to the rule too.
    `confstr` pins the end of the faults string: `J`, `v,90`, `I`, `V`.
- `python sim/flt.py --selftest`.

### 16.12 Still to do

- ~~Task 8b: the full builds.~~ Done 2026-11-28, at 34dbaaa (10.2): both
  revisions on Quartus 25.1, no memory inferred, no negative slack,
  nothing short through `fault1` (5.1). The test build is
  `Atari800_Faults_20261128b.rbf`, on the MiSTer's SD card with the nine
  test files.
- **Task 9: Mike's hardware steps,** in the Part B plan. Ruling PB15
  changed its step 7 and moved its N13 bullet to Part A's checklist.
  Ruling PB32 added the first plan's Task 8 steps 4, 6 and 7 (a saved
  fault cleared at core load; the HPS paths beside the official core;
  F9 and F10 applying a pick), which the menu bug blocked on the first
  build: they are Task 9's steps 1a to 1c.
- **Results** go here once Task 9 has run.
- **The scout's part 1** (section 17): built 2026-12-19; Mike's MiSTer
  test of it is in the part 1 report. Part 2 is the rest of the scout.

## 17. The fault scout's part 1: the inputs

Built 2026-12-19 (commits 7b55949 and 0839080). Mike asked for "all faults added" from
the diag repo's fault scout,
`docs/superpowers/specs/2026-12-19-fault-core-scout.md` (74 conditions),
in two parts, each with its own build and MiSTer test. Part 1 is the
inputs and what the diag's three-ways work needs: the scout's IN1-IN7 and
IN9-IN12, A1 and G1 on the menu, and a sample file for each input fault
and each chip-out pair it keeps. The rest (IN8, IN13, IN14, the chips
lost later, POKEY's parts, the speaker alone, VCOUNT bits, the slow
flaky OS bit, the PIA's one misread, inputs from N s) is part 2. The
report, with Mike's test list: `docs/superpowers/plans/2026-12-19-fault-core-part1-report.md`.

### 17.1 The taps

Each input is a tap on its line into the chip, the chip untouched and
answering: POKEY's, GTIA's and the PIA's own registers (KBCODE, SKSTAT,
CONSOL, TRIG0-3, PORTA) read what the chip makes of the line, and no read
is faulted. A held input is held from the reset that latches it, for
ever (the scout's "inputs from N s", byte 33, is part 2).

| Scout | Fault | Field | The line | Rule |
|---|---|---|---|---|
| IN1 | a key held | `F_KEY_HELD`: bit 7 on, bits 5:0 the KBCODE | KR1 into POKEY (pin 25), `KBD_OUT(0)` | '0' while `not KEYBOARD_SCAN` is the code (ps2_to_atari800.vhdl's own matrix rule) |
| IN2 | SHIFT, CONTROL, BREAK held | `F_KEY_KR2` bits 0-2 | KR2 (pin 16), `KBD_OUT(1)` | '0' in scan groups `KEYBOARD_SCAN(5:4)` "10", "11", "00" |
| IN3 | the keyboard dead, POKEY answering | `F_KEY_KR2` bit 3 | KR1 and KR2 | '1' always: beats held (the cable out) |
| IN4 | START, SELECT, OPTION held | `F_GTIA_IN` bits 0-2 | `CONSOL_IN(2:0)` into GTIA (S0-S2, pins 12-14) | '1', pressed (`gtia.vhdl:2081` reads `not CONSOL_IN`) |
| IN5 | the console keys dead, GTIA answering | `F_GTIA_IN` bit 3 | `CONSOL_IN(2:0)` | '0' always: beats held |
| IN6, IN7 | fire 1, fire 2 held | `F_GTIA_IN` bits 4, 5 | `GTIA_TRIG_MERGED(1:0)` into GTIA (T0, T1, pins 8, 9) | '0'. TRIG2-3 pass |
| IN9, IN10 | a direction of stick 1 or 2 held | `F_STICK_HELD` bit k | `PORTA_IN(k)` into the PIA (PA0-PA7, pins 2-9): 0-3 stick 1 up, down, left, right, 4-7 stick 2 (`atari800core_simple_sdram.vhd:241`) | '0' |
| IN11, IN12 | a worn stick | `F_STICK_WORN` bit k, `F_WORN_TIME` | `PORTA_IN(k)` | '1' (open) while the line's random level is '1' |

- **The wiring** (`atari800core.vhd`): pokeym's `KEYBOARD_SCAN =>
  KEYBOARD_SCAN_INT` and `KEYBOARD_RESPONSE => KEYBOARD_RESPONSE_F`, with
  `KEYBOARD_SCAN <= KEYBOARD_SCAN_INT;` (VHDL-93 can't read an out port);
  pia1's `PORTA_IN => PORTA_IN_F`; gtia1's `CONSOL_IN => CONSOL_IN_F` and
  `TRIG => GTIA_TRIG_F`. `fault1` takes the raw `KEYBOARD_RESPONSE`,
  `PORTA_IN`, `CONSOL_IN` and `GTIA_TRIG_MERGED`; `check_static.py wiring`
  holds each to the block alone (45 ports, 34 signals).
- **One gate each** on registered flags, but the held key's 6-bit compare
  with POKEY's registered scan. With `FAULTS` = 0 every tap is a wire
  (`identity` checks all four on random inputs).
- **The worn contacts.** A level per `PORTA` line, `worn_lfsr(7:0)`, drawn
  every 2^n ms of machine time, n = `F_WORN_TIME` (0-7: 1 to 128 ms): at
  each ms of `ENABLE_179` pulses (`CYCLES_PER_MS` = 1790: 1.0001 ms on
  NTSC, 1.009 ms on PAL) whose count has its low n bits 0, the first 1 ms
  after the reset. `worn_lfsr` is a 32-bit LFSR of its own (the read
  path's polynomial, 8 steps a draw), reset to `LFSR_SEED` with `RESET_N`:
  a worn stick's run repeats from every reset that raises `areset`, as
  Mike asked ("deterministic, so it reproduces"). A contact is open half
  the draws. A worn contact never presses: worn alone shows only under a
  hand; with the same line held it comes and goes by itself.
- **Why 2^n and a free count** (commit 0839080). The first build had `n`
  ms, a countdown loaded from the field. In the `Atari800` revision
  (`FAULTS` = 0) that countdown folds to a constant, and Quartus 25.1's
  synthesis of that revision stopped with an internal error
  (`opt_arm_carry.cpp:500`, "an adder with no fanout"); its parent commit
  synthesised. Now the ms count runs free, as the seconds counter does,
  and never loads from `FAULTS`: with no fault the whole of it has no
  fanout and is swept, as the seconds counter always was. The draw rule
  is the noise field's mask rule (`noise_r`).
- **Two deviations from the scout**, both by design: the stretch is 2^n
  ms, not n ms (above); and a worn contact only opens a pressed line, it
  never presses one. The scout's IN11 had a direction come and go "with
  or without a hand on it" (`PORTA_IN and not (worn and random)`); here
  "by itself" is `STICK_HELD` with `STICK_WORN` on the same line
  (`worn-stick1-up-held.flt`). The scout and sim.py's planned
  `--joybounce` (and part 2's slow OS bit, which the scout put in the same
  byte) must follow both, or the core and sim.py won't compare.
- **A worn line can't tell a press from the PIA's own output.**
  `PORTA_IN` already holds `(not PORTA_DIR_OUT or PORTA_OUT) and` the
  sticks (`atari800core_simple_sdram.vhd:241`), so a port A bit driven 0
  as an output reads a random 1 with `STICK_WORN` set, where a real 6520
  reads 0. The diag never drives port A as outputs, so nothing shows.
- **Not tapped:** the 400/800's ports 3-4 (IN14) and the triggers dead
  (IN8), part 2; the paddles (POT), never (Mike's MiSTer has none).
- Like every fault (ruling PB16), an input fault puts the core's own
  empty reads on `F_EMPTY`'s model.

### 17.2 The `.flt` file, version 2

The vector is 320 bits at every step (`fault_vec`, `FAULT_CONFIG` on the
three wrappers, `fault_cfg` and `ffile_faults` in `Atari800.sv`): the 40
body bytes, byte for byte. The header's version byte is 1 or 2.

| Offset | idx | Field | May set | Meaning |
|---|---|---|---|---|
| 36 | 28 | `F_STICK_HELD` | `FF` | `PORTA` lines held: bit 0-3 stick 1 up, down, left, right; 4-7 stick 2 |
| 37 | 29 | `F_STICK_WORN` | `FF` | those lines' contacts worn |
| 38 | 30 | `F_GTIA_IN` | `3F` | bit 0 `B_START_HELD`; 1 `B_SELECT_HELD`; 2 `B_OPTION_HELD`; 3 `B_CONSOL_DEAD`; 4 `B_TRIG0_HELD`; 5 `B_TRIG1_HELD` |
| 39 | 31 | `F_KEY_HELD` | `BF` | bit 7 `B_KEY_ON`, bits 5:0 the KBCODE (0 is L, so the on bit) |
| 40 | 32 | `F_KEY_KR2` | `0F` | bit 0 `B_SHIFT_HELD`; 1 `B_CONTROL_HELD`; 2 `B_BREAK_HELD`; 3 `B_KBD_DEAD` |
| 41 | 33 | reserved | `00` | part 2 (the scout's "inputs from N s") |
| 42 | 34 | `F_WORN_TIME` | `07` | n: a worn contact's level lasts 2^n ms (1 to 128 ms). Value only |
| 43-47 | 35-39 | reserved | `00` | part 2 |

The scout's layout for bytes 33 and 35-39 and `F_FLAGS1` bit 7 is kept for
part 2. (v0.6 took byte 33 for `F_MMU`: 19.2. Part 2 has 35-39 and
`F_FLAGS1` bit 7 left.) The rules beside 16.2's:

- **The core reads versions 1 and 2** (`FLT_VERSION` = 2). A version-1
  file's bytes 28-39 must still be 0 (`FLT_V1_BYTES` = 28); a version-2
  file's 33 and 35-39 must be 0 (mask 0). A core built before part 1
  refuses every version-2 file ("REFUSED"): its reserved bytes.
- **`flt.py` writes version 1 when bytes 28-39 are 0**, and version 2
  otherwise. So the nine older samples and every file without an input
  are byte for byte as before, and both cores read them.
- **`bad-version.flt` is version 3 now:** 2 became a version. The old file
  (version 2) loads on this core as `overvolt.flt`.
- **`fault_file` stages all 40 body bytes ANDed with their masks**, so the
  reserved bits are constant 0 and synthesis drops their registers.
- **The merge:** the input bytes are the file's (no menu pick sets them);
  a file with any byte set still owns "Empty reads" (PB21).
- **`any_fault`** counts every byte but the value-only ones, now with
  `F_WORN_TIME`.
- **The writer's new rules** (`why_not_canonical`; the core takes them):
  `KEY_HELD` without bit 7, `WORN_TIME` without `STICK_WORN`, and a key,
  SHIFT, CONTROL or BREAK held with the keyboard dead, or a console key
  held with the console keys dead (dead wins: the held part does nothing).
- The whole-core bench's trace (`sim/core`) writes the vector's 40 bytes
  on its `F` line.

### 17.3 The menu: ANTIC and GTIA not there

Chip code 24 is "ANTIC not there" (`B_ANTIC_OUT`, N14) and 25 "GTIA not
there" (`B_GTIA_OUT`, N6), in `menu_to_wide`; 26 to 31 are spare (until
v0.6: 19.3). Each
acts as `antic-out.flt` and `gtia-out.flt` do, and ORs with a file's
flags. The F mask shows "Empty reads" for 1 to 25. They come last in the
list so that the codes before them, and every saved setting, keep their
numbers. CONF_STR grows by 31 bytes.

### 17.4 The sample files

In `faults/`, made with `flt.py make` (`FAULTS-MENU.md` has each, with
what the diag v0.16.28 should show):

- the inputs, version 2: `held-key-space`, `held-shift`, `held-control`,
  `held-break`, `keyboard-dead`, `held-start`, `held-select`,
  `held-option`, `console-dead`, `held-fire1`, `held-fire2`,
  `held-stick1-up`/`-down`/`-left`/`-right`,
  `held-stick2-up`/`-down`/`-left`/`-right`, `worn-stick1`,
  `worn-stick2` (`WORN_TIME` 4: 16 ms), `worn-stick1-up-held`;
- the scout's chip-out pairs, version 1: `pokey-pia-out`,
  `pokey-gtia-out`, `gtia-pia-out`, `antic-pokey-out`, `antic-gtia-out`,
  `antic-pia-out`;
- `bad-version.flt`, made again with `--raw 4=3`.

### 17.5 Tests

- `tb_fault_inject`: `in_key_held` (every KBCODE against every scan and
  KR1/KR2 input; the code without its on bit holds nothing),
  `in_kr2_held` (the seven SHIFT/CONTROL/BREAK mixes, and SHIFT with a
  key), `in_kbd_dead` (dead beats held), `in_console` (the 16 mixes of
  `F_GTIA_IN`'s low nibble on every `CONSOL_IN`), `in_trig`,
  `in_stick_held` (each line), `in_stick_worn` (clock for clock against a
  model of the counter and the LFSR, from two resets; a line not pressed
  never moves; stick 2 worn with up held; `WORN_TIME` 0 and 7), `in_menu_chips`,
  `in_merge`; every input case runs the other three taps on random inputs
  and the seven older output taps at both levels. `vec_layout`,
  `vec_kat`, `masks_kat`, `any_fault_kat`, `spare_codes` and
  `both_slots_none` cover the 40 bytes and the codes 24-31.
- Each input fault went RED before its logic and GREEN after (the
  report). Three wrong-bit mutants fail: the console keys' flags one bit
  up (`in_console`), stick 2's flags on stick 1 (`in_stick_held`), SHIFT
  in CONTROL's scan group (`in_kr2_held`).
- `tb_fault_file`: `versions` (a version-1 file's bytes 28-39 refused one
  by one; the same body under version 1 and 2; an input file), the
  reserved bytes and masks of version 2, `every_bit` on a version-2
  header; version 3 is the wrong version now. `tb_fault_config`: the F
  mask for 24, 25, 26.
- `check_static.py`: `wiring` (45 ports; a mutant feeding pia1 the raw
  sticks fails), `confstr` (the two labels), `flt` (FIELDS and RESERVED
  tile the 40 bytes; `FLT_V1_BYTES`). `flt.py --selftest`. The whole core
  analyses and elaborates in GHDL (`run_core.py build`, `atari800top` and
  `tb_core`), and `test_core_py` passes.

### 17.6 The build

Quartus 25.1 as 10.1 says, at `0839080`, in clean copies at
`C:\Users\you\source\q25build\part1b-faults` and `\part1b-base`. The
faults revision: 1 h 0 min, `0 errors, 34 warnings`; the macro-off
revision, synthesis only. The part 1 report has the full figures; in
short:

| | Atari800_Faults, part 1 | Part B (10.2) |
|---|---|---|
| ALMs | 23,299 (56 %) | 23,183 |
| Registers | 28,583 | 28,538 |
| Block memory bits, RAM blocks, DSPs | 4,810,754, 553 / 553, 72 | the same |
| Negative slack | none | none |
| `clk_sys` setup / hold | 4.886 / 0.242 ns | 4.831 / 0.240 ns |
| Worst path through `fault1` | 5.563 ns | 4.967 ns |

- **The macro-off revision is unchanged:** its synthesis has the same
  registers (26,921), memory bits and DSPs as its parent `0109bfe`'s, and
  `fault_inject` folds away in both. Its ALUT estimate differs by 49 of
  34,795, noise.
- **The first part 1 commit, `7b55949`, broke that revision's synthesis**
  (17.1, "Why 2^n and a free count"); `0839080` fixed it before any `.rbf`
  was made.
- The `.rbf` is `Atari800_Faults_20261219.rbf` (4,199,704 bytes, md5
  `fe7dc4cb3239e13927ef6e46adc5681c`), version `faults 261219`. Mike's
  test list for it is in the part 1 report.

## 18. The Incognito board (v0.5)

Not a fault: a second 800 for the diag to be tried on. RAM 800's value 6
(`ram_select = "110"` with `atari800mode`) makes the 800 one with an
Incognito board. The user's guide is the README's "The Incognito board".

### 18.1 The parts

| File | What |
|---|---|
| `rtl/common/a8core/incognito.vhd` | the board's CPLD, JED 2.0: registers, lock, BLK, the Axlon/Mosaic/PORTB bank register, and one gate for each thing that can answer (io, base, ext, rom, s4, s5, drv) with the RAM bank and flash address. About 70 flip-flops, no memory |
| `address_decoder.vhdl` | `incog`; the entity; `page`, the case's selector, which is 00 where the board answers for itself; one block after the case for the 1 MB, the flash, empty places and the board's own byte; `POWER_RESET` in |
| `atari800core.vhd` | `POWER_RESET` to the decoder |
| `atari800core_simple_sdram.vhd` | the RESET key (RNMI) also resets the core while `incog` |
| `ultime.vhdl` | the clock chip wakes with 16 settings bytes at $20-$2F (Axlon off until v0.6, on from v0.7: 18.6) and a date; a Sunday from the MiSTer (0) is stored as 7 |
| `Atari800.sv` | test core only: the menu value, "Incognito flash" (menu index 3, TurboFreezer's) to SDRAM $1000000; version v0.5. Normal core only: RAM 800 value 6, which its menu hasn't, is latched as 7 (6 and 7 were the same `when others` 800), so `incog` and the RESET line can't be reached there |

- **The installation's wires,** which a real board needs besides its slots:

  | Wire | In the core |
  |---|---|
  | RD4 | `address_decoder`: `inc_rd4`, the emulated cartridge's RD4, into `incognito` `rd4`: gates S4 |
  | RD5 | `inc_rd5` into `rd5`: gates S5, and takes BASIC off $A000 |
  | HALT | `antic_fetch_real_next` into `antic`: used where ANTIC's bank is its own, the XL/XE map at 576K |
  | RNMI | `RESET_N_CORE` in `atari800core_simple_sdram.vhd`: the RESET key's line (F9) resets the whole machine, as RNMI tied to the 800's COLD-RESET does |

  REF, a fifth, has no cycle to mark here: refresh is not on the core's
  bus. IRQ and RDY are for PBI cards, which are not in.
- **SDRAM.** Base 64K at 0 as ever, the board's I/O RAM being the base RAM
  at its own address. The 1 MB: `$0010000 + bank * $4000`, the place of
  the XL/XE sizes' extra banks, with the bank number the chip's own lines
  (chip select and RAA18-14), so that two register values that reach the
  same bank on the board do so here. The flash image: `$1000000`, in the
  upper 16 MB that nothing used. No block RAM.
- **Tags.** Base RAM "001" as before, so RAM faults act on it; the 1 MB,
  the flash and the board's byte "000"; an empty place "100" (the "Empty
  reads" pick applies).
- **The plain revision** has the entity too (the decoder is one file, the
  5200's as well) but no menu value that turns it on and no load line.

### 18.2 Rulings

- **The equations win over the manual and over this design's first reading.**
  E.g. Colleen at 48K has no I/O RAM (no base RAM at all from $C000);
  $D5E0 is read back from the board even while CCTL is on; a write to
  $D013 never gets base RAM.
- **Held constant** (no such part in the core): REF, EXTSEL, MPD, the MAP
  pin, $D380 bit 5 (I/O shadow), $D381 bit 2 (PBI/CF). The loader's ROM
  pages and the recovery OS bit cost nothing and are in.
- **The flash is "other", not "OS ROM",** to the fault block: an 800 with
  this board has no OS ROM chips to fail.
- **`POWER_RESET` (F10) sets the flip-flops RESET doesn't reach** ($D383's
  power-on flag, $D5E0, the ROMs' view of PB7/PB1, TRIG3) as a power-on
  does; at core load their initial values do.
- **The clock chip's initial content is in both revisions:** 16 bytes of
  its user RAM and a start date, seen by any program that reads that chip.

### 18.3 Tests

| Check | Says |
|---|---|
| `sim/incog.py EQ` | `incognito.vhd` = the chip's equations: every output on every cycle, register states x address sweep, then random cycles. `--plant`: one error in a copy is found |
| `tb_decoder_same` | with the Incognito off, the decoder is clock for clock the one before the hooks (taken from git) |
| `tb_decoder_incog` | with it on, each window reaches the right SDRAM address, the flash is not written, the motherboard's chips get what is theirs |
| `tb_ultime` | the settings bytes, the start date, Sunday as 7 |
| `check_static.py incognito` | menu value and load line are the test core's alone; the image's address; both file lists |

### 18.4 The BIOS in the whole-core bench

The board's own BIOS 4.2 (the maker's complete 512K image, the user's file,
never in this repository) in `sim/core`'s bench, the diag 8 Mbit cartridge
v0.16.34 in the slot, the clock sent as a Sunday (weekday 0). The commands,
the options and the full output are in `sim/core/README.md`, "The
Incognito's hand-over". In short:

| | Cycle from the reset | What |
|---|---|---|
| first fetch | 3 | $C024 = $78: the image's reset vector at $53FFC and its byte at $50024 |
| the clock chip read | 602,711 to 619,935 | 476 writes to $D3E2; it holds weekday 7 |
| the loader parked | 665,543 to 665,571 | $D500 takes $50, $D381 $40 (loader on), $D500 $D0: BLK cleared |
| the lock | 665,720 (0.372 s) | $D382 = $20 (Colleen), $D380 = $92 (lock, OS slot 0, 48K) |
| the OS's first fetch | +38 | $E477, the slot's reset vector, the image's byte at $62477 |
| the cartridge's first fetch | +62 | $BFE8, after the OS read $00 $80 $E8 $BF at $BFFC-$BFFF |

- **The control fails as it must.** With BLK never loaded (`--blk-hold`,
  one condition in a sim-only copy) the same run locks at the same cycle,
  the OS starts at $E477, $BFFC reads $FF and no opcode is fetched from
  the cartridge: `incog_boot: FAIL`, "the cartridge was never entered".
- **So does a second one, for the clock.** In a scratch copy with
  `ultime.vhdl`'s Sunday line taken out, the same run reads the clock chip,
  never writes $D500 and has not locked at 715,900 cycles (0.40 s), where
  it was stopped. In the real run a dump of the chip's registers shows
  weekday 7 from the clock the MiSTer's time arrives at. Without that
  line the board would stop in its BIOS every Sunday.
- **What this does not say:** whether the diag's verdicts are right on
  that board (the run ends 0.01 s after the lock), anything about another
  setting of the board, BIOS 3.02, the RESET key, or a picture.

### 18.5 The build

Quartus 25.1 as 10.1 says, at `716b0ad` (this section's commit changes
`sim/`, `docs/` and the README only), in a clean copy at
`C:\Users\you\source\q25build\v0.5-faults`: 53 minutes, `Full Compilation
was successful. 0 errors, 44 warnings`. The macro-off revision: analysis and
elaboration only, `0 errors, 1 warning` (the framework's), which is the
first compile of its side of the `ifdef`s.

| | v0.5 | v0.4 |
|---|---|---|
| ALMs | 23,458 (56 %) | 23,366 |
| Registers | 28,614 | 28,660 |
| Block memory bits | 4,809,730 | 4,810,754 |
| RAM blocks | **552 / 553** | 553 / 553 |
| DSPs, PLLs, pins | 72, 3, 145 | the same |
| Negative slack | none | none |
| `clk_sys` (pll c0, 28.6 MHz) setup / hold | 4.099 / 0.236 ns | 4.113 / 0.240 ns |
| SDRAM clock (pll c1, 114.5 MHz) setup / hold | **0.549** / 0.264 ns | 1.238 / 0.270 ns |
| pll c2 setup / hold | 3.951 / 0.259 ns | 3.995 / 0.258 ns |
| HDMI clock setup / hold | 0.268 / 0.260 ns | 0.114 / 0.261 ns |
| HPS clock (`h2f_user0_clk`) setup / hold | 1.690 / 0.336 ns | 2.048 / 0.413 ns |
| `spi_sck` setup / hold | 5.017 / 0.323 ns | 5.652 / 0.355 ns |
| Worst path through the Incognito's cells | 6.537 ns | - |

- **The Incognito:** 104 ALUTs and 55 registers, no memory.
- **One RAM block fewer** is the TurboFreezer's 128 bytes
  (`FreezerLogic:freezer|generic_ram_infer:freezer_bram`, 1024 bits): the
  test core has no load line for its ROM since "Incognito flash" took it,
  so it can never be switched on and synthesis drops it. The clock chip's
  128 bytes were and are flip-flops (1,151 registers in both builds).
- **The SDRAM clock lost 0.69 ns,** more than the five builds before
  moved it (1.121 to 1.238 ns). The path is inside `sdram_statemachine`,
  which this work does not touch: its state register to `addr_reg[8]`, two
  logic levels in both builds, 7.765 ns of data delay then and 8.626 ns
  now (in v0.4 the fitter had duplicated that register). Timing is met;
  no second seed was tried.
- The `.rbf`: 4,201,384 bytes, md5 `d68845da36cc1b66490efacc2a4a0773`,
  sha256 `be737732...`. It is not in `releases/` and the README's Install
  line still names v0.4: a release follows the MiSTer.

### 18.6 The extra RAM on, and the set-up menu's key (v0.7)

On a MiSTer v0.6 started the BIOS and the diag's cartridge, which named the
board and said its extra RAM was off in the set-up; and holding Right Alt
gave a black screen until it was let go, then a normal start, no menu.

**The settings.** Our own start settings had Axlon off. $20 is now $10: the
BIOS puts bit 4 in $D381 bit 3, the board's Axlon enable. The sum in $2F is
$AA plus $20 to $2E, each added with the carry dropped, as the BIOS adds
them at $EDE5: $17. Nothing else changed.

**The key.** BIOS 4.2 opens its set-up ($C295) for the inverse key, looked
at twice, just before the hand-over and not again: POKEY's "key down now"
bit (SKSTAT bit 2) and the key code $27 ($D874, called at $C164 and $C186).
START and SELECT do the same only when the settings say so, and ours don't.
The inverse key is Right Alt, and Right Alt was also this core's pause:
`HOT_KEYS(2)`, which Main_MiSTer reads and returns as SET_PAUSE_IN
(`check_reset_pause`, atari800.cpp). So the CPU stood still for as long as
the key was down and never came to the look with it down. With an Incognito
Right Alt is now the inverse key alone (`halt_request`, `atari800top.vhd`);
every other machine keeps the pause.

**The whole core** (`sim/core/README.md`, "The Incognito's extra RAM and its
set-up menu"; the BIOS image as it comes from the maker, 2026-12-29):

| | v0.7 | v0.6's two files |
|---|---|---|
| $D381 at the hand-over | $08 | $00 |
| Extra banks, by the diag's own count | **64** | 0 |
| Banks $40-$01 that keep a byte of their own | **64** | 0 |
| Bank 0 after them | $AA, its own | $AA |
| $D383, $D384, $D303 | $01, $90, $3C | the same |
| Right Alt held through F10 | the menu, 0.347 s after F10 is let go | the CPU stands until Right Alt is let go, then a start with no menu |
| Right Alt held through F9 | the menu, 0.063 s after F9 is let go | the CPU stands until Right Alt is let go |

**Settings and resets.** The clock chip's 128 bytes are cleared by no reset,
so what the menu saves stays through F9 and F10 and goes at the next core
load (`tb_ultime`). In a scratch bench the real `ultime.vhdl` answered the
BIOS's own traffic at $D3E2 (power-on, menu, Axlon off saved, RESET, start
again; 664 reads, 232 of them after the RESET) with no byte wrong. The menu
was not worked with keys in the whole core.

**The build** (Quartus 25.1, seed 1, 45 min): 23,754 ALMs (57 %), 552 of 553
RAM blocks, no negative slack; the SDRAM clock (pll c1) has 0.663 ns (v0.6
1.162, v0.5 0.549), the HDMI clock 0.268. The first run died in synthesis by
an internal error of Quartus (OPT, `opt_arm_carry.cpp` line 500); the same
tree from a clean folder then went through.

## 19. The extra banks and the MMU (v0.6)

The diag is to test every bank of a RAM expansion and to have an MMU line
(its design of 2026-12-28, section 13: "what the fault core must be able to
break"). v0.6 gives the core those faults, for every RAM setting with extra
banks: RAM XL 128K to 1088K, "4MB(Axlon)" on both machines, the Incognito.
The user's guide is `FAULTS-MENU.md`, "The extra banks" and "The MMU".

### 19.1 The extra banks: a tag of their own

Until now a RAM fault met a read only where `READ_SOURCE` said "base RAM"
(`extended_bank` below 4); an extra bank's byte was "other", like a chip's.

- **`READ_XRAM`**, a new 2-bit port of `address_decoder`, set in the two
  places a byte of an extra bank is put on the bus: bit 0 where
  `extended_bank(8 downto 2)` is not 0 (any XL/XE size by port B, the Axlon
  register) and where the Incognito's 1 MB answers (`inc_ext`); bit 1 where
  that bank is SDRAM bank 6 (`extended_bank` = 6, `inc_ra` = 2), the third
  extra bank. `READ_SOURCE` is not changed, so the decoder with the faults
  off is still clock for clock the one before (`tb_decoder_same` compares
  every old port).
- **Why the third bank:** it is the one bank every such setting has that is
  not the first (where a count starts) or the last (where one ends): a
  130XE's at port B $EB, an Axlon card's and an Incognito's bank 2.
- **`fault_inject`** takes the tag only with `READ_SOURCE` "other" (`is_x`).
  A source that lies over the window keeps its own tag: the self-test ROM
  at $5000 over an open bank is "OS ROM" and gets no RAM fault. Then the
  bank's read goes through steps 1 and 4 of the order (16.8) as a main
  bank's does: `miss_hit` and `stuck_hit` each got one more term.
- **The vector:** bits 4 and 5 of `F_RAM_MISSING` and `F_RAM_STUCK_AT`
  (masks `0F` to `3F`): 4 the third extra bank, 5 every extra bank. The
  two registers are 6 bits now. `F_RAM_FLAKY_AT` stays 4 bits (ruling
  EB3).
- **The menu:** RAM bank's values 5 "Exp One Bank" and 6 "Exp All
  Banks". 0, "All", is the four main banks as before; 7, which no menu
  value has, still means the same as 0.

### 19.2 The MMU: port B's lines held

`F_MMU`, body byte 33, mask `B7`. Bit n holds port B's line PBn where the
MMU reads it; `MMU_SET` (`05`) says which are held at 1.

| Bit | Line | Held at | Chip code, label | The diag's suite number |
|---|---|---|---|---|
| 2 | PB2 | 1 | 26 Exp Bank Select Stuck | N20 |
| 4 | PB4 | 0 | 27 Exp Bank Window Open | N21 |
| 5 | PB5 | 0 | 28 Exp ANTIC Bank Stuck | N21 |
| 0 | PB0 | 1 | 29 OS stays in | N19 (N5's other way) |
| 1 | PB1 | 0 | 30 BASIC stays in | N19 |
| 7 | PB7 | 0 | 31 Self-test stays in | N19 |

- **On an XL/XE** it is all in `fault_inject`'s tap on the MMU's copy of
  port B, where N5 (`B_PB0_LOW`) already was:
  `PORTB_OUT = (PORTB_IN or (mmu and 05)) and not (mmu and B2)`, then N5's
  gate, so PB0 low beats PB0 high. The decoder's own lines (the bank
  equations, `ram_c000`, BASIC's latch, the self-test) are upstream's and
  untouched. The PIA and the CPU's readback keep the true pins (ruling
  PB12 stands).
- **The two bank registers that are not port B** get the byte through a
  new decoder input, `FAULT_PB` (the block's `PB_STUCK`, `F_MMU`
  registered). The Axlon register is read through `axlon_bank`, which has
  bit 2 ORed in, at its two uses (RAM 800 and RAM XL "4MB(Axlon)"). The
  Incognito gets the whole byte (its port `f`): bit 2 sets its register's
  bit 2 on every write cycle, which is a flip-flop stuck at 1, since RESET
  gives 1 as well; and the pins the chip copies from the bus (`n`) pass
  through the same two gates as on an XL/XE, so in its XL/XE map all six
  act where the chip decodes them (`r`, and the latched PB7 and PB1). With
  `f` = 0 the entity is the chip's equations as before (`incog.py`).
- **What a line means depends on the size,** as on the real boards: PB5 is
  ANTIC's own window on the 130XE and the Compy sizes and a bank number
  bit on the Rambo sizes and 1088K; PB1 and PB7 are bank number bits on
  the larger sizes. The core holds the line; the size decides.
- **Not in the core:** ROM and RAM answering at once (the diag's N18). It
  needs a second read a cycle; the diag's simulator proves that text.
  The other direction of PB4 and PB5 (a window that never opens, ANTIC
  never in a bank): no program can tell those from a machine without the
  part, so there is nothing to test.

### 19.3 The file and the menu

- **No new `.flt` version.** Byte 33 and the two masks' bits 4 and 5 sit
  in room version 2 left. A core before v0.6 refuses a file that sets one
  of them, by its own masks, which is right; `flt.py` still writes version
  1 when bytes 28-39 are 0. `merge_faults` ORs `F_MMU` (each bit its own
  line); the RAM stuck group's rule (PB20) holds for the wider byte.
- **`flt.py`:** `MMU` (33, `B7`), `RAM_MISSING` and `RAM_STUCK_AT` `3F`;
  one more canonical rule: `MMU` bit 0 with `FLAGS1` bit 3 is PB0 held
  both ways (low wins in the core).
- **The Chip lines are full:** 32 values on five bits, on both lines
  alike. The labels were at most 20 characters ("Chip 2"'s row), so the
  diag design's "Bank select bit stuck" and "Bank window stuck open" are
  "Bank select stuck" and "Bank window open" (v0.8's words: 19.7). The F mask ("Empty reads")
  is now "a chip field is not 0".
- **Main_MiSTer's limits** (its `user_io.cpp`, master, read 2026-12-28):
  the whole string goes into `cfgstr[1024 * 10]` and one entry into
  `buffer[(1024 * 2) + 1]`. The test core's string is 5,069 characters
  (4,836 in v0.5) and its longest entry, a Chip line, 562. `check_static`
  `confstr` holds both builds to the two limits.
- **Nine sample files** (`faults/`): one for each of the six, and
  `extra-bank-d3`, `extra-banks-d3`, `extra-banks-missing`.
  `tb_fault_config` holds each to its menu pick.

### 19.4 Rulings

| # | What | Why | Cost if wrong |
|---|---|---|---|
| EB1 | The tag is a new port, not new `READ_SOURCE` codes | `tb_decoder_same` and `tb_address_decoder_tags` hold `READ_SOURCE` to what it was; every old case stays as it is | two more wires across the core |
| EB2 | "Exp One Bank" is SDRAM bank 6 on every setting | one compare in the decoder; the design's "a 130XE's bank 7, an Axlon's or Incognito's bank 2" | an Incognito's XL/XE map at 576K or 320K never shows bank 6 (it uses the 1 MB's upper banks): "Exp All Banks" there |
| EB3 | The flaky group stays the main banks' | not on the design's list, not on the menu; the fewest registers | a file can't make an extra bank fail warm: two more bits and one more term |
| EB4 | No new file version | the smallest change; an older core refuses the new bits by its masks anyway | a tool can't tell from the header that a file needs v0.6 |
| EB5 | The six act on the Incognito's XL/XE map too, on its copy of the pins | "every RAM setting with extra banks, the Incognito included"; two gates and one line in the entity, 0 when off | before its BIOS locks the board, a held pin already shows in the copy. PB4 held low then opens no window (the size bits are still 0); not tried with the BIOS |
| EB6 | N5 (`pb0.flt`) stays the XL/XE decoder's alone, not the Incognito's | every old case unchanged | PB0 low can't be shown on the Incognito's XL/XE map |
| EB7 | Labels cut to 20 characters | "Chip 2"'s row holds 20 | the words differ from the diag design's. v0.8: 21, on a row named "Chip2" (19.7) |

### 19.5 Tests

Each new case was written first and failed (the benches did not compile
without the new ports and constants; the static checks named what was
missing), then the code.

| Check | Says |
|---|---|
| `tb_fault_inject` | `x_stuck_one`, `x_stuck_all`, `x_missing`, `x_file_bits`: the tag's two bits against the vector's two, a main bank's fault touching no extra bank, the self-test's byte over the window untouched, ANTIC's read, the order "empty, then stuck"; `mmu_portb`: each of the six on the MMU's port B and on `PB_STUCK`, all six from a file, PB0 low over PB0 high; the identity runs draw the tag at random; `vec_kat`, `masks_kat`, `any_fault_kat` for the new codes, bits and masks |
| `tb_address_decoder_tags` | `READ_XRAM` on the 130XE (each bank, the window shut, the self-test over the third bank), 320K Rambo, 1088K, and "00" on a 64K XL and an 800 |
| `tb_decoder_incog` | the tag on the Incognito's Axlon and Mosaic banks and its XL/XE map; the register's bit 2 held in each of the three; the other five on its XL/XE map (ANTIC's at 576K, with an ANTIC read); an Axlon card in a plain 800 and on an XL/XE with and without bit 2 held, and the other five bits doing nothing on the 800's |
| `tb_fault_config`, `tb_fault_file` | the masks' new bits and byte 33 load and are refused as the table says; each sample file is its menu pick; two of the six on the two Chip lines add up |
| `tb_decoder_same` | untouched and passing: the decoder with the faults off is the one before the Incognito's hooks |
| `incog.py` | `incognito.vhd` with `f` = 0: 1,145,631 cycles, 0 differences from the chip's equations |
| `check_static.py` | the two new wires each from one block to the other alone; the 32 labels and their constants; the masks in three holders; CONF_STR's length |
| 20 planted errors | each one wrong line in a scratch copy of the three files; each fails its bench |
| The whole core (`sim/core/xram_probe.py`, `sim/core/README.md`) | a probe program in the OS ROM's place on the 130XE setup, sixteen runs: every pick but two shows in the bytes the CPU reads, through `fault_config`'s latch and through `fault_file`; with no fault, and with "PIA out", the log is v0.5's byte for byte |

Not proven: a MiSTer; the diag's own lines on any of these (the diag that
tests every bank is not built); "BASIC stays in" and "Exp ANTIC Bank Stuck"
in the whole core (the probe can't see them: unit benches only); the
Incognito's BIOS with a held pin.

### 19.6 The build

Quartus 25.1 as 10.1 says, at `18f909a` (the commits after it change
`sim/` and `docs/` only), in a clean copy at
`C:\Users\you\source\q25build\v0.6-faults`, seed 1: 1 h 4 min with the
GHDL benches running beside it, `Full Compilation was successful. 0
errors, 44 warnings`, no critical warning. The macro-off revision: analysis
and elaboration only, `0 errors, 1 warning` (the framework's).

| | v0.6 | v0.5 | v0.4 |
|---|---|---|---|
| ALMs | 23,361 (56 %) | 23,458 | 23,366 |
| Registers | 28,723 | 28,614 | 28,660 |
| Block memory bits | 4,809,730 | 4,809,730 | 4,810,754 |
| RAM blocks | 552 / 553 | 552 / 553 | 553 / 553 |
| DSPs, PLLs, pins | 72, 3, 145 | the same | the same |
| Negative slack | none | none | none |
| `clk_sys` (pll c0, 28.6 MHz) setup / hold | 4.671 / 0.241 ns | 4.099 / 0.236 ns | 4.113 / 0.240 ns |
| SDRAM clock (pll c1, 114.5 MHz) setup / hold | **1.162** / 0.272 ns | 0.549 / 0.264 ns | 1.238 / 0.270 ns |
| pll c2 setup / hold | 3.880 / 0.261 ns | 3.951 / 0.259 ns | 3.995 / 0.258 ns |
| HDMI clock setup / hold | 0.223 / 0.251 ns | 0.268 / 0.260 ns | 0.114 / 0.261 ns |
| HPS clock (`h2f_user0_clk`) setup / hold | 2.202 / 0.372 ns | 1.690 / 0.336 ns | 2.048 / 0.413 ns |
| `spi_sck` setup / hold | 5.226 / 0.456 ns | 5.017 / 0.323 ns | 5.652 / 0.355 ns |
| Worst path through `fault_inject`'s cells | 5.977 ns | - | - |
| Worst path through the Incognito's cells | 7.291 ns | 6.537 ns | - |

- **No block RAM:** the fault blocks hold 0 memory bits, as before; the
  design's block memory bits and RAM blocks are v0.5's to the bit.
- **What it cost:** `fault_inject` 511 ALUTs and 388 registers (510 and
  368), `fault_config` 235 and 273 (202 and 267), `fault_file` 293 and 340
  (289 and 316), the Incognito 125 and 59 (104 and 58).
- **The SDRAM clock is back at 1.162 ns** (v0.5's 0.549 was the smallest it
  had had). The fitter duplicated the SDRAM state machine's registers
  again, as in v0.4; that logic is not touched by this work or v0.5's, so
  the difference is placement. Under 0.8 ns a second fitter seed would
  have been built; it was not needed.
- The `.rbf`: 4,202,896 bytes, md5 `2406958ac21ac5931368aa8b4c5de0dd`,
  sha256 `2bce31af...`. It is not in `releases/` and the README's Install
  line still names v0.4: a release follows the MiSTer.

### 19.7 The RAM expansion's faults say "Exp" (v0.8)

Mike, 2026-12-29: what is specific to a RAM expansion starts with "Exp " on
the menu. Labels only; every code, bit and file is v0.7's.

| Line | Until v0.7 | v0.8 |
|---|---|---|
| Chip, Chip2 | Bank select stuck | Exp Bank Select Stuck |
| Chip, Chip2 | Bank window open | Exp Bank Window Open |
| Chip, Chip2 | ANTIC bank stuck on | Exp ANTIC Bank Stuck |
| RAM bank | One extra bank | Exp One Bank |
| RAM bank | All extra banks | Exp All Banks |

"OS stays in", "BASIC stays in" and "Self-test stays in" are the machine's
own and stay as they were. "Exp Bank Select Stuck" is 21 characters: on
"Chip" 26 columns, on "Chip 2" 28, where menu.cpp cuts the row's name (over
27, section 6). So that row is "Chip2" now: 27, whole, without the space
after the colon. CONF_STR is 5,082 characters, its longest entry 570.

**The build** (Quartus 25.1 at `5726d6e`, seed 2, 34 min): 23,471 ALMs
(56 %), 28,671 registers, 4,809,730 memory bits, 552 of 553 RAM blocks, 72
DSPs, no negative slack; the SDRAM clock (pll c1) has 0.860 ns, the HDMI
clock 0.173, the smallest hold 0.209. Seed 1 missed the HDMI clock's setup
by 0.207 ns (pll c1 1.087) and is not used: the copy's
`Atari800_Faults.qsf` has `SEED 2` as its last line. The `.rbf`: 4,207,100
bytes, md5 `e5f4ebf2123da4b10972ffed6bfaac2f`. Not yet run on a MiSTer.

## 20. More RAM boards and the weak supply (v0.9)

Mike, 2026-12-29: more of the popular RAM expansions, first those the core
already has proven; the faults on all of them the same "Exp" ones; and a
power fault for boards that only add memory. `FAULTS-MENU.md`, "Every RAM
expansion", is the user's table: each setting, the boards it stands for,
its banks and register.

### 20.1 The boards

- **What upstream had, and what it says of it.** Its README names the 52K
  layout's trouble with changed OS ROMs and nothing else on RAM. Its pull
  request 44 brought the Axlon register in place of a 4 MB port B mode that
  "is actually known not to work well"; issue 75 (closed) the two Axlon
  rules, an 800 card's and an XL/XE's. No list of tested sizes was found
  there or on the web. The three commits on upstream's master that this
  fork does not have (sound filter, aspect ratio, serial port) touch no RAM.
- **The proof is a bench.** `tb_decoder_boards` runs every setting, old and
  new, against its board's documented bits, with a memory that keeps each
  byte: every bank its own byte, their count, main RAM whole, the CPU's
  view against ANTIC's, the register's whole address range, and each
  expansion fault where it acts and nowhere else.
- **A fault of upstream's, cured here.** On 320K(Compy) and 576K(Compy)
  port B's bit 7 is a bank number while either window is open, so the
  self-test ROM must stay out then. Upstream looked only at the window of
  the master whose access it was: with the CPU's window open and ANTIC's
  shut, ANTIC read the self-test ROM at $5000-$57FF in the banks with bit 7
  at 0, and the CPU the other way round. The self-test now needs both
  switches off (`extended_self_test <= portb(4) and portb(5)`).
- **In the decoder** (one setting with the sizes since v0.10: section 21) a board
  is a row in the same `case` as the sizes, by the same `extended_bank`; the $D7xx
  and Mosaic registers are the Axlon's eight flip-flops with another
  address rule. So "Exp One Bank" is SDRAM bank 6 on every row (EB2).
- **A second line, not longer lists,** was v0.9's menu, to keep every saved
  setting's meaning. It was wrong: a machine has one RAM. Section 21.
- **Not taken:** the lists end where the documents do. What is inferred is
  marked in the user's table (Newell 256K's main group; Byrd's data bits).

### 20.2 Exp RAM Weak Power

`B_WEAK_POWER`, `F_FLAGS1` bit 7 (mask `FF`), status bit 1. A read of the
added RAM has one bit inverted, number `lfsr(11:9)`, when `lfsr(29:12)` is
all 0: 2^-18. It is a model of the symptom only.

- **The added RAM:** `READ_XRAM(0)` with source "other", an extra bank's
  byte; and `READ_XRAM` = "10" with source "base RAM", a new tag for a
  400/800's plain RAM from $4000 on with RAM 800 at 32K, 48K or 52K, which
  there is a board's. A machine's own 64K (XL/XE) never has it.
- **The rate.** The diag reads a 16K bank in about 0.3 s, 3.3 million bytes
  a minute: 13 wrong ones expected in a minute, and fewer than 3 in only
  one minute of 3,000. An OS start reads that RAM a few thousand times:
  1 start in 50 or so meets one, and that in a byte it is counting RAM with.
  At 2^-16 a program living there would crash within seconds.
- **No new file version** (EB4's reason). The clear at core load, `fault_ok`
  and the mask of "Empty reads" follow bit 1 as they do the slots.
- **No other new fault.** Every board's own trouble is a bank's data, a
  bank's presence or a select line, which the old names break.

### 20.3 Tests

Each case was seen to fail first: the boards against the decoder with the
bare port, the weak supply's against the block and the latch without it,
the static rules against the old menu.

| Check | Says |
|---|---|
| `tb_decoder_boards` | above |
| `tb_fault_inject` `x_weak_power` | in 2^20 clocks a wrong bit at each draw and never without one; at a draw, on the three tags of added RAM and on none of five others (main RAM, a chip, a ROM or a cartridge over it) |
| `tb_fault_config` | the pick alone and beside another, the mask, the clear at load, the wait for it |
| `tb_mister_glue` | each machine's list, a value past it is none, no board is a 130XE |
| `check_static.py`, `flt.py --selftest`, `tb_fault_file` | the two lines and the latch word for word, bits 99-101 used by nothing else; byte 1's mask in its three holders |
| The whole core, `sim/core/exp_probe.py` | the diag's own count and a count by our own bytes, on every setting with banks but RAM 800's 4MB(Axlon), whose run was cut too short (`sim/core/README.md`) |

### 20.4 The build

Quartus 25.1 at `b4fe2fa`, seed 2, 40 min: 23,493 ALMs (56 %; v0.8 23,471),
28,645 registers, 4,809,730 memory bits and 552 of 553 RAM blocks, as in
v0.8 to the bit, 72 DSPs. No negative slack: the SDRAM clock (pll c1) has
0.960 ns, `clk_sys` (pll c0) 4.668, the HDMI clock 0.236, the smallest hold
is 0.240. 0 errors, no critical warning. The `.rbf`: 4,205,784 bytes, md5
`a09897da6e5335f615c223f3278fc540`. The commits after it change `sim/` and
`docs/` only. Not yet run on a MiSTer. The macro-off revision: analysis and
elaboration only, 0 errors. It shares the decoder, so it has the Compy
self-test cure too, and nothing else of this section.

## 21. One RAM line a machine (v0.10)

Mike, 2026-12-30, on v0.9's menu: "Why did you create a second entry for
ram? The menus now allow two ram expansions. Does that make any sense?" It
does not. RAM XL and RAM 800 each list every size and board, by size, and
the second line is gone.

- **The bits.** 13 values need four bits in a row (Main_MiSTer takes one
  range a line), and neither 15:13 nor 37:35 has a neighbour that isn't
  another option's. So RAM 800 is 102:99 and RAM XL 106:103, the PSG
  options' place, and three fault fields moved: Chip2 to 120:116, RAM bank to
  15:13, Empty reads to 36:35. Faults are cleared at core load, so what an
  old file has there is never acted on; no option but the RAM changes its
  meaning. Bit 37 is spare.
- **Saved settings.** Main_MiSTer names the file by the core's name and the
  `v` entry: `ATARI800_v90.CFG` here, `ATARI800.CFG` for the normal core.
  Neither reads the other's. An older test core's file has nothing in the
  new places (its second RAM line and Chip2 aside), so it reads 64K and 8K
  and the RAM is picked once more: the table is in `FAULTS-MENU.md`, "A
  saved RAM setting". A translation at load would need a bit to say it was
  done, and logic kept for one start.
- **From the list to the decoder.** `RAM_XL` and `RAM_800` in `Atari800.sv`
  turn a line's value into the one `ram_select`, now four bits: 0 to 7 are
  upstream's sizes, so the normal core ties bit 3 to 0 and the boards fold
  away; 8 up are the boards. A list can be put in another order there
  without touching the decoder. A value past the list is the first size.
- **Less logic:** `ram_board` is gone from the four levels it passed, with
  each "and no board" beside a compare (the Incognito's enable, its RESET
  and HALT, the weak supply's plain RAM, the 130XE), and the decoder has one
  `case` a machine for two.

| Check | Says |
|---|---|
| `check_static.py ram` | all 16 values of both lines: the name in the menu, the code in the table (and in `mister_glue.vhd`'s), and that `tb_decoder_boards` proves that board under that code. Two entries swapped, in either table, or a bench set under another code, fail it |
| `tb_mister_glue` | the same 32 values through the latch, clocked; v0.9's saved settings; the 130XE |
| `tb_fault_config` | the fields' new places, the clear, and that it passes every other bit |
| `tb_decoder_boards`, `tb_decoder_same`, `tb_decoder_incog` | the boards as in v0.9; the sizes against the old decoder clock by clock |
| the whole core | one board a machine, and "Exp One Bank" (RAM bank's new bits): 576K(Hias) 4 + 28 banks, 256K(Byrd) 15, by the diag v0.16.41's count and by our own bytes (33 and 16); `xram_probe.py x1-stuck0-d3` |

### 21.1 The build

Quartus 25.1 at `47f2bd6`, seed 2, 44 min: 23,422 ALMs (56 %; v0.9 23,493),
28,700 registers, 4,809,730 memory bits and 552 of 553 RAM blocks as in
v0.9, 72 DSPs. No negative slack: the SDRAM clock (pll c1) has 0.775 ns,
`clk_sys` (pll c0) 4.132, the HDMI clock 0.225, the smallest hold is 0.242. 0
errors, no critical warning. The `.rbf`: 4,209,792 bytes, md5
`d84c7ced2fdccbc26cdf60a7a4420f93`. The commits after it change `docs/` and
`sim/core/README.md` only. On a MiSTer (2026-12-31, the diag v0.16.41) every RAM
setting of both machines was named, sized and tested right; the faults: `FAULTS-MENU.md`,
"Seen on a MiSTer". The macro-off revision:
analysis and elaboration only, 0 errors.
