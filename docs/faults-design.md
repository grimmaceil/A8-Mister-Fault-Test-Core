# Atari800_Faults: a fault-injection build of the MiSTer Atari800 core

Design, 2026-11-27, brought up to date on 2026-11-28 with what was built
(plan Tasks 0-7, `docs/superpowers/plans/2026-11-27-atari800-faults.md`;
rulings FR1-FR16 in `.superpowers/sdd/2026-11-27-atari800-faults/progress.md`).
Branch `faults` of a clone of
<https://github.com/MiSTer-devel/Atari800_MiSTer> at 87b8f40 ("Altirra OS
roms as default (#94)"). The branch is local and is not pushed.

File references (`file:line`) are to 87b8f40.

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

## 5. Where each fault goes

### 5.1 The block

```vhdl
entity fault_inject is
generic (CART_BYTE_OFFSET : natural := CART_BYTE;     -- 16#2BEFF#: bank 21 $BEFF (section 14, answer 4)
         LATE_CYCLES      : natural := LATE_30S);     -- 53693175 ENABLE_179 pulses: 30 s (answer 6)
port (
  CLK, RESET_N   : in  std_logic;                     -- RESET_N is areset_n: low while areset is high
  CONFIG         : in  std_logic_vector(15 downto 0); -- all 0: no fault (section 6)
  ATARI800MODE   : in  std_logic;                     -- 1: 400/800
  ADDR           : in  std_logic_vector(15 downto 0); -- PBI_ADDR_INT (the decoder's addr_next)
  READ_SOURCE    : in  std_logic_vector(2 downto 0);  -- the tag of 5.2
  CART_OFFSET    : in  std_logic_vector(22 downto 0); -- SDRAM_ADDR on a cartridge read
  DATA_IN        : in  std_logic_vector(7 downto 0);  -- MEMORY_DATA(7 downto 0)
  DATA_OUT       : out std_logic_vector(7 downto 0);  -- to the CPU, ANTIC and GTIA
  CPU_READY      : in  std_logic;                     -- MEMORY_READY_CPU
  ANTIC_READY    : in  std_logic;                     -- MEMORY_READY_ANTIC
  ENABLE_179     : in  std_logic;                     -- ANTIC_ENABLE_179, the machine cycle: the 30 s counter
  CPU_WRITE_N    : in  std_logic;                     -- R_W_N
  WRITE_DATA     : in  std_logic_vector(7 downto 0);  -- WRITE_DATA(7 downto 0), the chips' input
  POKEY_WR_IN    : in  std_logic;
  POKEY_WR_OUT   : out std_logic;
  POKEY_DATA_OUT : out std_logic_vector(7 downto 0);
  PIA_RD_IN      : in  std_logic;
  PIA_WR_IN      : in  std_logic;
  PIA_RD_OUT     : out std_logic;
  PIA_WR_OUT     : out std_logic;
  PIA_ADDR_OUT   : out std_logic_vector(1 downto 0)
);
end fault_inject;
```

As built, the list differs from the first design in four ways: the tag is
three bits (5.2); `ENABLE_179` and the two generics serve the cartridge
byte and the "from 30s" entries (section 14, answers 4 and 6); and
`CPU_DO` is gone, since a write's byte comes from `WRITE_DATA`, which is
what the decoder's own `last_bus_reg` takes. The same file holds the
package `fault_inject_pkg`: the tag and fault codes, `make_config` and
`lfsr_next`.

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
- The instance is `fault1`, with `RESET_N => RESET_N` (the core's
  `areset_n`) and `ENABLE_179 => ANTIC_ENABLE_179`. It has no generic map:
  `sim/check_static.py wiring` forbids one, and checks every association
  above.
- A new port, `FAULT_CONFIG : in std_logic_vector(15 downto 0) := (others
  => '0')`, on `atari800core`, `atari800core_simple_sdram` and
  `atari800top`. The default keeps any other user of those entities
  compiling unchanged. (The 5200 core uses `address_decoder` but not
  `atari800core`.)

With `CONFIG` = 0 every output equals its input.

Timing: `DATA_OUT` is `DATA_IN` through one AND/OR/XOR stage and a
select. Every select is decoded from `ADDR`, `READ_SOURCE` and the
registered config, in parallel with the decoder's own mux. Quartus maps
`DATA_IN` to `DATA_OUT` through two LUT levels, and that is accepted
(ruling FR6): a `keep` attribute would force one level, but leaves logic
behind when `CONFIG` is 0 and so breaks the rule above. The build compares
the `clk_sys` slack with a macro-off build (section 10).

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
| Cart byte varies | none | one byte of the cartridge image (a constant offset, 16#2BEFF#: bank 21 $BEFF; `CART_OFFSET` and `READ_SOURCE` = cartridge) reads a new random byte each time (section 14, answer 4) | read path |
| PIA A1 at 0 / 1 from 30s | `--piaa1 0 --piaaat 30`, `--piaa1 1 --piaaat 30` | as "PIA A1 pin at 0 / 1", but only once 53,693,175 machine cycles (`ENABLE_179` pulses: 30 s on NTSC, 30.3 s on PAL) have come since the last reset that raised `areset`. That is machine time, the same at any CPU speed. Before that the PIA works (section 14, answer 6) | `PIA_ADDR_OUT` |

The POKEY and PIA taps go beyond sim.py, which has no IRQs and no PIA
outputs, toward the hardware: a real dead timer raises no IRQ, and a
missing PIA switches no banks. sim.py's register reads come out the same.

### 5.4 Empty reads

The OSD's "Empty reads" decides what an empty read (RAM bank missing, an
OS chip out, POKEY out, PIA out) returns:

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
pages) keep the decoder's `last_bus_reg` whatever this is set to.

### 5.5 What stays out

- ROM contents (sim.py's `--rompoke`, `--romchip`, `--swapchips`,
  `--romstuck`, `--romfill`): no RTL needed. Make the 10K or 16K image in
  Python (a byte changed, the $E000 and $F000 4K swapped, one chip from
  another set, a bit ANDed or ORed throughout) and load it on the OSD's
  Hardware & OS page ("OS 10K (400/800)" or "OS 16K"), or as
  `games/ATARI800/boot2.rom` / `boot0.rom`.
- The ROM board's wiring (`--sockets`, `--fight`), `--romalias`,
  `--mirror`, `--leak`, the 130XE's extended banks (`--stuck xN`), a fault
  that starts later (`--piaaat`) and a bit that settles (`--romflaky
  LO-HI:BIT:N`): not in this first version. Some are open questions
  (section 14).
- A chip failing inside rather than at its registers (a sound channel
  that won't play, ANTIC DMA that fails): sim.py has no model to compare
  with.

## 6. The OSD menu

Fields, all 0 = no fault:

| Status bits | Field | Values |
|---|---|---|
| 127:123 | Chip fault (OSD label "Chip") | 0 None; 1-3 OS $D800 / $E000 / $F000 chip out; 4-7 OS $C000 / $D800 / $E000 / $F000 bit flaky; 8 POKEY out; 9 POKEY RANDOM+T1 dead; 10 POKEY timer 4 dead; 11 PIA DDRs read FF; 12 PIA out; 13-14 PIA A0 pin at 0 / 1; 15-16 PIA A1 pin at 0 / 1; 17 GTIA collisions dead; 18 VCOUNT stuck at 0; 19 VCOUNT stuck at 200; 20 VCOUNT tops at 128; 21 Cart byte varies; 22-23 PIA A1 at 0 / 1 from 30s (section 14, answer 6); 24-31 spare |
| 122:121 | RAM fault | None, Bit stuck at 0, Bit stuck at 1, Bank missing |
| 120:118 | RAM bank | All, 1 $0000-$3FFF, 2 $4000-$7FFF, 3 $8000-$BFFF, 4 $C000-$FFFF (5-7 unused, taken as All) |
| 117:116 | Empty reads | Like hardware, Last bus byte, $FF, Random |
| 109:107 | Data bit | D0 to D7: the stuck RAM bit, and the flaky OS bit |

`fault_inject` reads chip codes 1 to 23 as a fault and 24 to 31 as None.

Two slots: one RAM fault and one chip fault at once. They share the data
bit, so a stuck RAM bit and a flaky OS bit together are the same bit
number. The chip list is 24 entries long to step through; it is grouped by
chip.

The Faults page, inside `` `ifdef ATARI800_FAULTS `` in CONF_STR (no
commas or semicolons inside a label):

```
	"P6,Faults;",
	"P6-;",
	"P6-,  Test core: picks apply;",
	"P6-,  at F10 (XL/XE: F9 too);",
	"P6-;",
	"P6O[122:121],RAM fault,None,Bit stuck at 0,Bit stuck at 1,Bank missing;",
	"hDP6O[120:118],RAM bank,All,1 $0000-$3FFF,2 $4000-$7FFF,3 $8000-$BFFF,4 $C000-$FFFF;",
	"P6O[127:123],Chip,None,OS $D800 chip out,OS $E000 chip out,OS $F000 chip out,OS $C000 bit flaky,OS $D800 bit flaky,OS $E000 bit flaky,OS $F000 bit flaky,POKEY out,POKEY RANDOM+T1 dead,POKEY timer 4 dead,PIA DDRs read FF,PIA out,PIA A0 pin at 0,PIA A0 pin at 1,PIA A1 pin at 0,PIA A1 pin at 1,GTIA collisions dead,VCOUNT stuck at 0,VCOUNT stuck at 200,VCOUNT tops at 128,Cart byte varies,PIA A1 at 0 from 30s,PIA A1 at 1 from 30s;",
	"hEP6O[109:107],Data bit,D0,D1,D2,D3,D4,D5,D6,D7;",
	"hFP6O[117:116],Empty reads,Like hardware,Last bus byte,$FF,Random;",
```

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

Also inside the `ifdef`: `"v,90;",` after `"ATARI800;;",` (section 9), and
the last entry `"V,faults ",`BUILD_DATE` in place of `"V,v",`BUILD_DATE`.

Where that text shows, in Main_MiSTer's `menu.cpp` (master, 2026-11-27):
- **Not in the OSD's title.** The title bar shows CONF_STR's name,
  `ATARI800`, on the main page (`user_io_get_core_name()`), and the page's
  own name, "Faults", on page 6.
- **In the help line and the About page.** The `V` text goes after the name
  only into `OsdCoreNameSet`, which feeds the help line that scrolls along
  the main page's bottom and the About page (centred, up to 30 characters).
  Both read "ATARI800 faults 261128", whole. The help line starts to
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

```verilog
`ifdef ATARI800_FAULTS
wire   [2:0] fmask;       // the menu masks F, E, D
wire [127:0] fstatus_in;  // the status with the fault fields cleared, at core load
wire         fstatus_set;
wire  [15:0] fault_cfg;   // the latched fault choice
`else
wire   [2:0] fmask = 3'd0;         // and the other three tied to 0 the same way
`endif
// hps_io:      .status_in(fstatus_in), .status_set(fstatus_set),
//              .status_menumask({fmask, menu_ntsc, ...})   F, E, D = bits 15, 14, 13
// after "wire areset;", inside the ifdef:
fault_config fault_config(.CLK(clk_sys), .ARESET(areset), .STATUS(status), .CONFIG(fault_cfg),
	.STATUS_IN(fstatus_in), .STATUS_SET(fstatus_set), .MENU_MASK(fmask));
// atari800top: .FAULT_CONFIG(fault_cfg)
```

What `fault_config` does:

- **The masks,** from the live `status`, so the page follows a pick at
  once:
  - D, RAM bank: the RAM slot is not None.
  - E, Data bit: a RAM bit stuck at 0 or 1, or an OS bit flaky (chip 4-7).
  - F, Empty reads: either slot is not None, as `fault_inject` reads it:
    the RAM slot not 0, or the chip slot 1 to 23 (ruling FR10). It shows
    for any fault because of answer 12: with a fault on, the core's own
    empty reads follow "Empty reads" too.
- **The latch:** on each clock with `areset` high, `CONFIG` takes the five
  fields in the order below, or 0 while `fault_ok` is 0.
- **The clear at core load** (section 14, answer 9): Main_MiSTer's
  `user_io_init` holds status bit 0 high while it sends the saved
  settings, then drops it. At that first fall the block raises
  `status_set` for one clock, and `hps_io` takes `status_in`: the status
  with bits 127:116 and 109:107 zeroed. Main_MiSTer writes it back, so the
  page reads None. A later pulse of bit 0 (the OSD's "Reset (Detach All)")
  clears nothing.
- **`fault_ok`** (ruling FR9) rises once the slot fields, bits 127:121,
  have read zero for `SETTLE_CLKS` clocks in a row after that clear was
  asked for, and then stays 1. The default is 2^20 clocks: 36.6 ms at
  28.636 MHz. Any slot bit at 1 restarts the count. The wait is for an MGL
  `<option>`: there Main_MiSTer sends the status with bit 0 already 0 and
  the low word first, so bit 0 falls while the upper words still hold
  zeros, and the saved slots arrive a few microseconds later. Without the
  wait a saved fault could be latched. Only the slots count: with both
  slots None the other fields do nothing.

`CONFIG` inside the VHDL: 15:11 chip fault, 10:9 RAM fault, 8:6 RAM bank,
5:3 data bit, 2:1 empty reads, 0 spare.

So a change on the page takes effect at the next reset that raises
`areset`: F10, the OSD's "Cold Reset (F10)", a cartridge mount, and on an
XL/XE F9 too (section 4.3, ruling FR8). On a 400/800, F9 is an RNMI and
changes nothing. A fault stays through every reset until it is changed.

CONF_STR grows by 785 bytes, from 3654 to 4439 (Main_MiSTer reads up to
10 KiB, and 2 KiB per entry; the chip line is 428). `hps_io` keeps CONF_STR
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
- **Writes are untouched except into two chips.** The POKEY taps change only
  `pokeym`'s write enable and data in; the PIA taps only `pia1`'s enables
  and address. The HPS's SIO and tape bridges meet POKEY at its serial
  pins: a dead POKEY just means no serial traffic from the Atari, as on a
  real machine. A PIA fault can hold the SIO command line (PIA CB2) or
  never assert it: the drives don't answer, as with any program that
  drives CB2 wrongly. Downloads and the DMA write path are not touched.
- **Not touched at all:** `sdram_statemachine` and every `SDRAM_*` signal,
  the DMA port, `hps_io`, `hps_ext`, the PLLs, clocks and resets, the
  scandoubler, `video_mixer` and the scaler, the audio output. GTIA's
  speaker still reaches the output through PokeyMax's mixer, which runs
  whether POKEY's registers are written or not.
- **Video stays standard.** ANTIC's counters aren't touched; the VCOUNT
  faults change only what the CPU reads, so the sync the scaler sees is
  the normal one. A faulted display list or screen gives a wrong picture
  in a normal frame.
- **Defaults are off.** Every field's 0 is "no fault". The Faults core has
  its own settings file (section 9), so a saved fault never reaches the
  normal core's `ATARI800.CFG`. The menu has the Faults page, and its help
  line and the About page say "faults" (section 6).
- **Changes wait for a reset.** The config is latched while `areset` is
  high (section 6): at F10, the OSD's Cold Reset, a cartridge mount, and
  on an XL/XE at F9 too. On a 400/800, F9 is an RNMI and latches nothing
  (section 4.3, ruling FR8: Main_MiSTer's `reboot_800`). A reset keeps
  the fault.
- **The worst case** is what the same fault does to a real Atari: the
  program crashes or the screen stays dark. A cold reset with both slots
  on None recovers. Nothing can wedge the HPS or the MiSTer menu, because
  nothing the HPS reads or writes passes through the block.
- **The normal core is untouched.** It is a different `.rbf`, and on this
  branch its own revision (`Atari800`) builds with the fault config a
  constant 0.

## 9. The core's name and output

- **CONF_STR's name stays `ATARI800`.** Main_MiSTer recognises the core with
  `is_atari800()` (`support/atari8bit/atari800.cpp`), which compares the
  CONF_STR name (`user_io_get_core_name(1)`) with "Atari800". Rename it and
  Main_MiSTer drops its disk, cartridge, tape, executable (.xex) and SIO
  support for the core. The same name picks the home folder
  (`games/ATARI800`: `boot0-3.rom`, `sid_data.bin`) and the remembered OSD
  file loads (`ATARI800.f4` and so on), so the two cores share those: a
  genuine OS loaded from one OSD is loaded in the other too.
- **Its own settings file.** A `v` entry in CONF_STR, `"v,90;"`, makes Main_MiSTer
  load and save this core's status as `ATARI800_v90.CFG` (`user_io.cpp`,
  `user_io_create_config_name`: `_v<N>` from the `v` entry). The normal
  core has no `v` entry and keeps `ATARI800.CFG`. The Faults core
  therefore starts on default settings: set the machine, RAM and video
  once and use "Save settings". If upstream ever adds a `v` entry, keep
  this one's number different.
- **The name shown.** The OSD's title bar reads `ATARI800`, CONF_STR's name,
  as on the normal core. The help line and the About page read "ATARI800
  faults" and the build date (section 6).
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
  - `files800.qip`: two lines. `rtl/common/a8core/fault_inject.vhd`, after
    the `address_decoder.vhdl` line: both revisions need the entity to
    elaborate. And `rtl/fault_config.vhd`, before the `rtl/atari800top.vhd`
    line: only the faults revision instantiates it.
- **Output:** `output_files\Atari800_Faults.rbf`. On the MiSTer:
  `/media/fat/_Computer/Atari800_Faults_YYYYMMDD.rbf` (the menu hides the
  date), beside the normal `Atari800_*.rbf`.

## 10. The build

Native Windows; WSL isn't needed. Items 1 to 6 are the first way, on
Quartus 17.0.2, and they made the upstream baseline. They stay as history.
The core Mike tests was built on Quartus 25.1: see 10.1.

1. Quartus Prime Lite 17.0.2 (17.0 Lite, the 17.0.2 update, Cyclone V
   support), the version the qsf names (`LAST_QUARTUS_VERSION`). The qsf
   says "Standard Edition"; Lite builds MiSTer cores (the 5CSEBA6U23I7 is a
   Lite device) and rewrites that line on every build. Don't commit
   that change (`git checkout -- Atari800.qsf`).
2. On branch `faults`, in `C:\Users\you\mister-atari800-faults`:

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
| Atari800, macro off (36c3948) | 2026-11-28 | 25.1std.0 Build 1129 Lite | 48:54, two builds at once | 22,354 | 27,516 | 4,810,754 | 72 | 4.791 ns | not recorded |
| Atari800_Faults (36c3948), seed 1: the test build | 2026-11-28 | 25.1std.0 Build 1129 Lite | 48:54, two builds at once | 22,790 | 27,794 | 4,810,754 | 72 | 2.561 ns | not recorded |
| Atari800_Faults (36c3948), seed 2 | 2026-11-28 | 25.1std.0 Build 1129 Lite | 32:07 | 23,032 | not recorded | not recorded | not recorded | 3.403 ns | 0.241 ns |

The upstream baseline uses all 553 RAM blocks (M10K) and 3 of the 6 PLLs.
Its one negative slack is the HDMI clock's setup (`pll_hdmi` `counter[0]`,
148.5 MHz): -0.116 ns. Its reports (`Atari800.flow.rpt`, `.fit.summary`,
`.sta.summary`) are kept in `baseline\`, which `*.rpt` and `*.summary`
keep out of git.

### 10.1 Building with Quartus 25.1

Rulings FR14 to FR16. Mike asked for the core to test while Quartus 17.0.2
was out of use (COMODO had quarantined its `quartus_map.exe`), so the
builds moved to the Quartus already installed: Quartus Prime Lite
25.1std.0 Build 1129, at `C:\altera_lite\25.1std`, with Cyclone V.

**How to build.** In the steps, `$Q25` is
`C:\altera_lite\25.1std\quartus\bin64`.

1. **Build in a clean copy, never in the repo.** Quartus 25.1 upgrades the
   project files when it opens them. Make the copies with `git archive`,
   from the repo:

   ```
   New-Item -ItemType Directory -Force C:\Users\you\q25build\faults, C:\Users\you\q25build\base
   git archive --format=tar HEAD | tar -x -C C:\Users\you\q25build\faults
   git archive --format=tar HEAD | tar -x -C C:\Users\you\q25build\base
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
   & $Q25\quartus_sh.exe --flow compile Atari800_Faults *> C:\Users\you\q25build\build-faults.log
   & $Q25\quartus_sh.exe --flow compile Atari800 *> C:\Users\you\q25build\build-base.log
   ```

   Each log ends with `Quartus Prime Full Compilation was successful. 0
   errors`. Two in parallel took 48 min 54 s each; one alone took 32 min
   7 s.
4. **Adding a line to a `.qsf` in a copy** (a `SEED`, for example):
   Quartus rewrites the `.qsf` with no final newline. Start the added text
   with a newline, so it is on a line of its own. Otherwise it joins the
   last assignment's line.
5. **The `.rbf`** is `output_files\Atari800_Faults.rbf` in the copy. Copy
   it with the date added, `Atari800_Faults_YYYYMMDD.rbf`.

**What to compare.** The 17.0.2 baseline isn't directly comparable with a
25.1 build, so the macro-off build on the same Quartus is the reference:

- Block memory bits, RAM blocks and DSPs equal the macro-off build's
  (ruling FR4: block RAM is full, so the fault logic may infer none).
- No negative slack on any clock.
- ALMs a few hundred above the macro-off build.
- `map.rpt` has the instances `|fault_config:` and `|fault_inject:` in the
  faults build. The macro-off build has no `fault_config`, and its
  `fault_inject` is folded away (`CONFIG` is 0).

**The results of 2026-11-28,** both at commit 36c3948:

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
  (`C:\Users\you\q25build\faults\output_files\Atari800_Faults_20261128_seed2.rbf`).
  The cost if this is wrong: a marginal SDRAM hand-off on a hot MiSTer,
  which the macro-off core shares in kind.
- **The test build:** `Atari800_Faults_20261128.rbf`, sha256
  `55981492b6561b1d2b1a10523aab1d54ec8b55c6eb7a46b34d938318c8338904`. It is
  staged for Mike at `\\nas\share\games\ATARI800\_faultcore\`, with
  `boot0.rom` and `boot2.rom`: the genuine XL/XE rev 2 and 400/800 rev B
  OS ROMs (11.1).
- `LAST_QUARTUS_VERSION` in the repo's qsf still names 17.0.2. A release
  build may be made again on 17.0.2 once it is reinstalled; its baseline
  numbers above stay for that.

## 11. Testing

### 11.1 Setup on the MiSTer

- **OS ROMs.** At 87b8f40 the core's built-in default is the Altirra OS.
  The dead test names chips by CRC32 and calls a replacement OS a fault, so
  use genuine Atari ROMs: `games/ATARI800/boot2.rom` (the 10K OS-B) and
  `boot0.rom` (the XL/XE rev 2), with "Use bootX.rom" Enabled (the
  default), or load them on the Hardware & OS page. Shared with the
  normal core (section 9).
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

### 11.2 Faults off: the self-check

1. Both slots None. Cold start with the cartridge: `DEAD TEST -- PASS` with
   the rows the official core shows. On a 400/800, NTSC: `OS $D800   REV
   A/B, ANY`, `OS $E000   REV B NTSC`, `OS $F000   REV B NTSC`, `ANTIC OK
   GTIA OK  POKEY OK  PIA OK`, `VCOUNT TOP 130  GTIA FLAG NTSC  TRIES 1`
   (`a-800`, `c-800`, `c-vcount`). On an XL/XE: `OS XL/XE   REV 2`. Then
   the RAM test and the ROM test pass as on the normal core.
2. The HPS paths: boot a disk (.atr) over SIO, load an executable (.xex)
   with "Load XEX", boot a cassette (.cas), mount a flash cartridge and
   save it, and PBI/HSIO if Mike uses it. All as on the normal core.
3. The same steps on the official `Atari800_*.rbf`, side by side: any
   difference is a bug in the fork.
4. By construction: with `CONFIG` = 0 every tap is a wire. A testbench for
   `fault_inject` alone (GHDL, or ModelSim-Intel Starter, which comes with
   Quartus Lite 17.0) drives random `ADDR`, `READ_SOURCE` and `DATA_IN`
   and checks that `DATA_OUT` = `DATA_IN` and every tap = its input; then,
   fault by fault, the table in 5.3.
5. Optional: build the branch's `Atari800` revision (no macro). Its Flow
   Summary should match an upstream build's resource counts: the fault
   logic is constant-folded away.

### 11.3 Each fault: what the dead test should show

From the user guide (`docs/USER-GUIDE.md`, "The dead test" and "With no
RAM at all") and `tools/deadtest.py`'s checks, on the 8 Mbit cartridge.
"First look" marks a case no simulator check covers yet: the result there
is what to compare, not a known answer.

"Empty reads" for a simulator match: **Last bus byte** where the check has
no `--emptyread`; **Random** for `--emptyread noise`; **$FF** for
`--emptyread ff`. On an XL/XE, sim.py reads $FF for a missing POKEY on its
own, so use **Like hardware** or **$FF** there.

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
| OS $E000 chip out (400/800) | `--nochip E000` | `a-nochip`; with Random: `go-noE000` | `OS $E000   NOT THERE`, `OS $D800   REV A/B, ANY`; `DEAD TEST -- FAULT`; one long, three short (the ROM test's lower tones); "ROM not there"; any key goes on (`FOUND: 400/800  RAM 48K`) and test 1 names the chip again |
| OS $D800 chip out | `--nochip D800` | with Random: `go-noD800` | `OS $D800   NOT THERE`; the rest as above |
| OS $F000 chip out | none | first look | no picture: the reset vector and the jump to the cartridge are in this chip, as on a real 800 with OS rev B |
| OS $E000 bit flaky, D2 | `--romflaky E000-F000:3` | `sim-romflaky` | `OS $E000   unknown` |
| XL/XE, OS $C000 bit flaky, D0 | `--xl --romflaky C000-D000:1` | `go-xl-flaky` (sim.py: $C000-$C0FF only) | the `OS XL/XE` line not a pass; the banks and chips `OK`; a key goes on (`FOUND: XL/XE`) |
| POKEY out | `--nopokey` | `spk-nopokey-ram` | the title and `POKEY BAD: BEEPS ON THE SPEAKER`; the code on the console speaker (GTIA's, which the core mixes into its audio); START or fire goes on |
| POKEY RANDOM+T1 dead | `--pokeydead` | first look (with RAM) | `ANTIC OK  GTIA OK  POKEY BAD  PIA OK`, `DEAD TEST -- FAULT`, six long, one short, "pokey bad" (the speaker probes pass: RANDOM reads $FF with SKCTL 0 and timers 3 and 4 run) |
| POKEY timer 4 dead | `--pokeyt4dead` | `spk-t4dead-pass` | `POKEY BAD: BEEPS ON THE SPEAKER`; the pass's charge on the speaker; START goes on |
| PIA DDRs read FF | `--piadead` | first look (with RAM) | `PIA BAD`, four long, one short, "P I A bad"; the bank results the dead test keeps in DDRA and DDRB may read back as $FF (`NO RAM`) |
| PIA out | `--nopia` | first look (with RAM) | `PIA BAD`; the RAM results kept in the PIA are lost, so the bank rows may be wrong |
| PIA A0 pin at 0 | `--piaa0 0` | `c-pia-a0` | `ANTIC OK  GTIA OK  POKEY OK  PIA BAD`, `DEAD TEST -- FAULT`; banks 1 and 2 share one result |
| PIA A1 pin at 0 or 1 | `--piaa1 0`, `--piaa1 1` | `c-pia-a1`, `c-pia-a1h` | never `DEAD TEST -- PASS`, no hand-over; the guide: a dark screen with a red border and one note without end |
| GTIA collisions dead | `--gtiadead` | first look (with RAM) | `ANTIC OK  GTIA BAD  POKEY OK  PIA OK`, seven long, one short, "G T I A bad" |
| VCOUNT stuck at 0 | `--vcountstuck 0` | `wait-vc0-ram` | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT`, the rows out of place; "antic bad" |
| VCOUNT tops at 128 | `--vcounttop 128` | `c-antic` | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT` |

With no RAM (RAM fault: Bank missing, All, plus the chip fault): the ROM
phase's lines in row 9, each spoken.

| Chip fault | sim.py (with `--ram 0`) | deadtest.py | Row 9 should show |
|---|---|---|---|
| None | | `rid-chips` | every OS line `PASS`; `ANTIC`, `GTIA`, `POKEY`, `PIA` `OK`, "antic pass" and so on |
| OS $E000 chip out | `--nochip E000` | `rid8-nochip` | `OS $E000   NOT THERE`, "e not there" |
| OS $D800 chip out | `--nochip D800` | `rid8-nochip-d8` | `OS $D800   NOT THERE`; the $E000 chip still named |
| OS $E000 bit flaky, D2 | `--romflaky E000-F000:3` | `rid8-flaky` | `OS $E000   UNSTABLE`, "e unstable" |
| XL/XE, OS $C000 bit flaky, D0 | `--xl --romflaky C000-D000:1` | `mach-xl-noise` | `OS $C000   UNSTABLE`, `OS $F000   UNKNOWN` |
| POKEY out | `--nopokey` | `spk-nopokey-noram`; XL/XE: `spk-nopokey-xl`; Random: `spk-nopokey-noise-s*` | `POKEY BAD: BEEPS ON THE SPEAKER`, beeps, no OS lines |
| POKEY RANDOM+T1 dead | `--pokeydead` | `rid-pokey` | `POKEY` `BAD`, `PIA` `OK` |
| POKEY timer 4 dead | `--pokeyt4dead` | `spk-t4dead-noram` | the speaker line and beeps, no OS lines |
| PIA DDRs read FF | `--piadead` | `rid-pia` | `PIA` `BAD` (not `BAD: REGISTER SELECT`), "pia bad" |
| PIA out | `--nopia` | `rid-nopia`, `ridx-nopia` | the OS lines and `ANTIC OK`, then `PIA` `BAD`; on a 400/800 only the PIA's line is spoken |
| PIA A0 pin at 0 or 1 | `--piaa0 0`, `--piaa0 1` | `rid-pia-a0`, `rid-pia-a0h`, `ridx-pia-a0` | `PIA        BAD: REGISTER SELECT`, "pia bad" |
| PIA A1 pin at 0 | `--piaa1 0` | first look (`rid-pia-a1` adds `--piaaat 30`) | the banks `BAD` instead of `NO RAM`, and the PIA's line never comes (the guide) |
| GTIA collisions dead | `--gtiadead` | `rid-gtia` | `GTIA` `BAD`, `POKEY` `OK` |
| VCOUNT stuck at 0 or 200 | `--vcountstuck 0`, `200` | `wait-vc0-noram`, `wait-vc200-noram` | `ANTIC` `BAD`, "antic bad"; POKEY and PIA pass |
| VCOUNT tops at 128 | `--vcounttop 128` | `rid-antic` | `ANTIC` `BAD`, `GTIA` `--` |

Both slots with RAM: RAM stuck at 0, bank 2, D4 with POKEY out is
`spk-nopokey-b2d4` (the RAM code on the speaker).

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

The planned diff:

| File | Change | Size |
|---|---|---|
| `docs/faults-design.md` | new | this file |
| `rtl/common/a8core/fault_inject.vhd` | new: the package and the block | 1 file |
| `rtl/fault_config.vhd` | new: the latch, the clear at core load, the menu masks | 1 file |
| `sim/` | new: `run.py`, `check_static.py`, three testbenches (GHDL). No part of the build | 5 files |
| `Atari800_Faults.qpf`, `.qsf`, `.srf` | new | a few lines |
| `files800.qip` | two lines added | 2 |
| `Atari800.sv` | the Faults page, `v`, `V`, the wires and the `fault_config` instance in `ifdef` blocks; the `hps_io` and `FAULT_CONFIG` connections | about 40 |
| `rtl/atari800top.vhd` | port, port map | 2 |
| `rtl/common/a8core/atari800core_simple_sdram.vhd` | port, port map | 2 |
| `rtl/common/a8core/atari800core.vhd` | port, signals, the block's instance, seven port maps re-pointed | about 35 |
| `rtl/common/a8core/address_decoder.vhdl` | `READ_SOURCE` port, its default and its 39 tags | 41 |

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
   107-109 and 116-127 are still free, that menu mask bits D-F are free,
   and that upstream has no `v` entry with our number. If upstream took a
   bit, move the fault fields: only the faults core's own settings file is
   affected.
2. The decoder: a new override branch in the data mux needs its tag.
   `python sim/check_static.py` finds a missing one, and checks the bits
   of item 1 too (`bits`), the wiring and the Faults page.
3. `python sim/run.py`: the three testbenches. It patches sim-only copies
   of four upstream lines that GHDL rejects (ruling FR1), and stops with
   "PATCH FAILED" if upstream changed one of them: update its `PATCHES`.
4. Build (10.1), the faults-off check (11.2), and a few faults: bank 2 D4,
   OS $E000 chip out, POKEY out, VCOUNT stuck at 0.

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
- **F. A fault file through an OSD file entry** (`"P6FC10,FLT,Fault
  file;"`). Main_MiSTer already loads such a file, and remembers it for
  the next core load, so no Main_MiSTer change; the core would catch index
  10 into a register file instead of SDRAM, as it already does the VBXE
  palette (index 2). Any number of faults, address ranges and masks, and a
  Python tool could write the file from sim.py's flags. Against: a file to
  edit for each test; a remembered file silently brings a fault back at the
  next core load (against "defaults off"); and it touches the ioctl
  download path. The way to grow if 15 bits get tight.
- **G. A hidden HPS-side config** (a file Main_MiSTer reads, or a register
  set through `hps_ext`). Needs a Main_MiSTer change. Rejected.

The pick: A with E.

## 14. Mike's answers (2026-11-27)

Mike approved the design: "add 4 back. and I approve". The coordinator's
proposed answers stand, except 4, which Mike put back in.

1. **Two at once** (one RAM fault, one chip or ROM fault): enough.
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
   - Expected result: test 1's item 6, "this program's own copy fails its
     CRC32", every run or nearly.
5. **"Like hardware" on an XL/XE**: $FF, from Altirra's help. It stays a
   menu choice, so other readings can be tried.
6. **A fault that starts later**: all 15 free status bits are in use, so
   the "from 30 s" variants go into the chip list's spare entries as
   "PIA A1 pin at 0 from 30 s" and "PIA A1 pin at 1 from 30 s" (sim.py's
   `--piaaat 30`). A counter in the block counts machine cycles
   (`ENABLE_179`) and starts again at every reset that raises `areset`:
   F10, the OSD's Cold Reset, a cartridge mount, and on an XL/XE F9 too
   (ruling FR8). So on an XL/XE, F9 starts the 30 s again. On the
   OSD they read "PIA A1 at 0 from 30s" and "PIA A1 at 1 from 30s", to fit
   (ruling FR11, section 6).
7. **GTIA**: all 16 collision registers read 0 in their low four bits, as
   designed. That is wider than sim.py's P0PF-P3PF; the comparison table
   says so.
8. **VCOUNT**: stuck at 0, stuck at 200, and tops at 128.
9. **A saved fault: cleared at core load** (`hps_io`'s `status_set`), so a
   session never starts in a fault by surprise. Faults are picked fresh
   each time.
10. **Random**: free-running, so each run differs, as a real floating bus
    does.
11. **POKEY's timer faults** also stop the timer's IRQ: fine, that's the
    hardware's behaviour.
12. **The core's own empty reads** (RAM above the configured size, unused
    I/O pages) follow "Empty reads" too.

## 15. Work order

Each step a commit on `faults`, never pushed:

1. `fault_inject.vhd` and its testbench: identity with `CONFIG` = 0, then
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
