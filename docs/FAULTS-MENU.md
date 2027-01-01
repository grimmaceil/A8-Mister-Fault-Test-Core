# The Faults menu and faults files

This is the user's guide to the fault core's own controls: the **Faults**
page in the MiSTer's menu (the OSD), the **faults files** (`.flt`) it
loads, the sample files in `faults/`, and how to make your own.

Everything here is simulated inside the FPGA: the core makes the
*emulated* Atari misbehave, as a real machine with that fault would. It
is provided as is, and used at your own risk: see the
[disclaimer](../README.md#disclaimer) in the README.

The design behind each line is in [`faults-design.md`](faults-design.md);
the step-by-step check of a build on a MiSTer is
[`TEST-SCRIPT.txt`](TEST-SCRIPT.txt).

## Contents

1. [Before you start](#before-you-start)
2. [The Faults page](#the-faults-page) and [the Incognito board](#the-incognito-board)
3. [When a fault takes effect, and how to end it](#when-a-fault-takes-effect-and-how-to-end-it)
4. [RAM fault, RAM bank, Data bit](#ram-fault-ram-bank-data-bit), with [the extra banks](#the-extra-banks) (v0.6), [every RAM expansion](#every-ram-expansion) and [Exp RAM Weak Power](#exp-ram-weak-power) (v0.9)
5. [Chip and Chip2](#chip), with [the MMU](#the-mmu) (v0.6)
6. [Empty reads](#empty-reads)
7. [Load faults: the faults files](#load-faults-the-faults-files)
8. [The popups](#the-popups)
9. [The menu and a file together](#the-menu-and-a-file-together)
10. [The sample files (profiles)](#the-sample-files-profiles)
11. [Making your own faults file](#making-your-own-faults-file)

## Before you start

The faults were made to test the dead test of the
[A8 Atari Diag Suite](https://github.com/grimmaceil/A8-Atari-Diag-Suite-and-Dead-Test).
The results below are for its 8 Mbit cartridge,
`diag-cart-8mbit-v0.16.car`, on these settings:

- **OS ROMs:** genuine Atari ones. The dead test names chips by their
  checksum and passes only Atari's own, so the core's built-in Altirra OS
  is never a pass. The core runs the OS loaded last in the OSD: Hardware
  & OS, "OS 16K" for an XL/XE and "OS 10K (400/800)" for a 400/800. The
  MiSTer remembers each load (`config/ATARI800.f4` and `.f6`) and loads
  it again whenever the core loads. With "Use bootX.rom" Enabled, a
  `boot0.rom` (XL/XE, 16K) or `boot2.rom` (400/800 OS-B, 10K) in the
  core's home folder is loaded after it at every core load and takes its
  place. That folder is `games/ATARI800`, unless a USB drive or a network
  share (`cifs/games/ATARI800`) has one, which comes first; a copy in any
  other folder, such as `_faultcore`, is never read. To see which OS
  runs: with no fault, the dead test's OS row names it (on an XL/XE
  `OS XL/XE   REV 2` or XE OS `REV 3`, with its checksum). The fault run of
  2026-11-30 had XE OS rev 3 (CRC32 29F133F7) on the XL/XE and OS-B NTSC
  on the 400/800, both loaded in the OSD.
- **Hardware & OS:** Machine 400/800 with RAM 800 48K, or XL/XE with RAM
  XL 64K. CPU speed 1x. PBI BIOS Disabled.
- **Audio:** PokeyMax Off/Mono. **Video:** VBXE Disabled.
- **Load Cart:** the diag cartridge. With "On cart (u)mount: PwrReset"
  (the default) mounting it is a cold start.

**Protect your images.** A faulted machine can write wrong data to
whatever it has mounted: a disk image, or a flash cartridge image when
"Cart auto-save" is Enabled. Use copies, and set "Mount images R/O" to
Enabled on the "Drives Carts & Tape" page while you test. If "SIO
Connected to" is User I/O, the emulated machine talks to real SIO
devices: a faulted machine can send them wrong commands or data too.

**How the results are given.** "The dead test" is the cartridge's first
screen. On a fault it plays a beep code, round after round, and the 8
Mbit cartridge also says the fault in words:

| The fault | Long beeps | Short beeps |
|---|---|---|
| A RAM bank (the first bad one) | the bank, 1-3 | its lowest bad bit + 1 (D0 = 1) |
| An OS chip (lower tones) | 1 | 3 |
| ANTIC or GTIA / POKEY / the PIA | 7 / 6 / 4 | 1 |

The beeps and words are POKEY's (the sound chip). When POKEY fails, the
code moves to the console speaker, which is GTIA's: on a real 400/800 the
small speaker inside the machine, on the MiSTer mixed into the same audio
output. "First look" below marks a result that no simulator check has
confirmed yet: it is what to compare, not a known answer. With no RAM at
all, the dead test checks the chips a line at a time in row 9, each line
spoken. The [diag suite's user guide](https://github.com/grimmaceil/A8-Atari-Diag-Suite-and-Dead-Test/blob/main/docs/USER-GUIDE.md),
"The dead test", has its screens and words.

## The Faults page

It is the last page in the main menu, "Faults". In order:

| Line | What it is |
|---|---|
| `Test core: picks apply` / `at F10 (XL/XE: F9 too)` | a reminder, not an option: see [when a fault takes effect](#when-a-fault-takes-effect-and-how-to-end-it) |
| **Load faults** | opens the file browser for a `.flt` faults file, in `games/ATARI800` |
| **RAM fault** | None, Bit stuck at 0, Bit stuck at 1, Bank missing |
| **RAM bank** | All, 1 $0000-$3FFF, 2 $4000-$7FFF, 3 $8000-$BFFF, 4 $C000-$FFFF, Exp One Bank, Exp All Banks (the last two from v0.6). Shows only while RAM fault is not None |
| **Exp RAM Weak Power** | Off, On (v0.9): now and then a read of the added RAM has one wrong bit ([below](#exp-ram-weak-power)) |
| **Chip** | None, or one of 31 chip faults, grouped by chip; ANTIC and GTIA not there, then the MMU's six (v0.6) are the last |
| **Chip2** | a second chip fault, from the same list as Chip (from the build of 2026-12-24; "Chip 2" before v0.8) |
| **Data bit** | D0 to D7. Shows only for "Bit stuck at 0", "Bit stuck at 1" and the four "OS ... bit flaky" picks, on either Chip line |
| **Empty reads** | Like hardware, Last bus byte, $FF, Random. Shows only while RAM fault, Chip or Chip2 is not None or Exp RAM Weak Power is On |

**"Exp" marks a fault of a RAM expansion** (since v0.8): its banks, or the
logic that selects them. Every other fault is the machine's own.

The menu can have **one RAM fault and two chip faults** at a time. They
share the data bit, so a stuck RAM bit and a flaky OS bit together are the
same bit number. A faults file has no such limits.

This core has no PokeyMax PSG options on its Audio page: the RAM lines use
their place in the settings (Chip2 did before v0.10), and the PSGs stay at
their defaults. The normal core keeps those options, and its settings file
is a different one (`ATARI800.CFG`; this core's is `ATARI800_v90.CFG`), so
nothing set here changes anything there, or the other way round. The older
fault cores do share this one's settings file: [what a saved RAM setting
becomes](#a-saved-ram-setting).

The OSD's title still reads `ATARI800` (the MiSTer gives disk, cartridge,
tape and executable support only to a core with that name). The help line
along the bottom of the main page and the About page say `ATARI800 v260823
faults v0.10`: the MiSTer release the core is based on, then the fault core's
own version ([what each added](../README.md#install)).

## The Incognito board

Since v0.5 "RAM 800" on the Hardware & OS page has one more value, its last,
**Incognito**: the 800 with that memory and OS upgrade in it. It is not a
fault. [The README](../README.md#the-incognito-board) says how to set it
(you bring the board's 512K flash image and load it with "Incognito
flash" on the same page), that it models the board's logic version JED 2.0,
and what is left out. For this page:

- **The Faults page works as before**, with one limit: the "OS ... chip
  out" and "bit flaky" picks do nothing, because the OS comes from the
  board's flash and the 800's ROM chips are not in the machine. RAM bank 1
  to 4 and All act on the base 64K; since v0.6 "Exp One Bank" and "Exp
  All Banks" act on the board's 1 MB, and the MMU's six chip faults on
  the board's own bank register and its copy of port B
  ([the extra banks](#the-extra-banks), [the MMU](#the-mmu)).
- **"Empty reads"** covers the board's empty places too: $C000-$CFFF on a
  48K setting, RAM above the set size, the write-only registers.
- **The board's extra RAM (Axlon, 1024K by $CFFF) is on from the start**
  since v0.7; before, it was off. To turn it off: hold Right Alt, press and
  let go of F10, keep Right Alt down for another second, and the board's
  set-up menu opens; "Extended RAM" to "Disabled", S to save, F10. It is on
  again when the core is loaded again. Right Alt does not pause the core
  with this setting.
- **F9 resets the whole machine** with this setting, into the board's BIOS,
  as the board wires the RESET key. A pick still takes effect at F10.
- The diag cartridge starts only after the BIOS has handed over to the OS.
  The BIOS uses page 1 from its first instructions on, so with a RAM fault
  in bank 1 expect a black screen and no dead test (read from the BIOS's
  code; not tried yet).

## When a fault takes effect, and how to end it

- **A pick takes effect at the next cold reset:** F10, the OSD's "Cold
  Reset (F10)", or mounting a cartridge (with "On cart (u)mount:
  PwrReset"). **On an XL/XE, F9 applies it too**, since F9 resets the
  whole machine there. On a 400/800, F9 is the Reset key's interrupt and
  changes nothing.
- Changing the page while the Atari runs does nothing until that reset.
- **A fault stays through every reset** until you change it.
- **A pick saved with "Save settings" is cleared when the core loads,**
  so the core always starts healthy from the menu. A faults file is the
  way to have faults from the first boot.
- **To end a menu fault:** set RAM fault, Chip and Chip2 to None, then
  F10.
- **To end a file's faults:** load `none.flt`, then F10. Setting the
  page to None does not end them. (Or: open "Load faults", press
  Backspace in the file list, and load the core again.)

The worst a fault can do is what it does to a real Atari: the program
crashes, or the screen stays dark. The MiSTer's menu keeps working, so a
cold reset with no fault in force always recovers.

## RAM fault, RAM bank, Data bit

A RAM fault acts on the reads of the Atari's main 64K of RAM, in the
chosen bank (by address) or in all four. Writes go in as usual; the
fault is in what comes back.

| RAM fault | What it does to the Atari | What the dead test should show |
|---|---|---|
| **None** | nothing | |
| **Bit stuck at 0** | the Data bit reads 0 on every RAM read in the bank | **Bank 2 or 3:** that bank's row red, `BAD`, with a dark box on the bit's digit; `DEAD TEST -- FAULT`; the bank's beeps (bank 2, D4: two long, five short); "bank two bit four bad"; `ANY KEY=GO ON`, and a key goes on to the RAM test. **Bank 1 or All:** zero page, the stack and bank 1 bad; the keys row `NO RAM`: nothing goes on. **Bank 4:** the dead test reads only $0000-$9FFF, so it passes; on an XL/XE the RAM test after it fails `BANK 4 $C000-$FFFF` |
| **Bit stuck at 1** | the same, reading 1 | the same rows. Bank 1, D3 (first look): `ZERO PAGE BAD`, `STACK BAD`, bank 1 `BAD` at digit 3; one long, four short; nothing goes on |
| **Bank missing** | nothing answers in the bank: every read is an [empty read](#empty-reads), and what was written is never seen | **Bank 1:** `BANK 1 $0000-$3FFF  NO RAM` in red, zero page and the stack bad, the OS chips still named; one long, one short; "bank one no RAM"; nothing goes on. **Bank 2 or 3:** `NO RAM` in grey: the dead test counts RAM missing above bank 1 as a smaller machine, not a fault (first look). **All:** every bank `NO RAM`, `ZERO PAGE  BAD`, `STACK      BAD`, `DEAD TEST -- FAULT`, the keys row `NO RAM  SELECT=TONES  OPTION=FLASH`; then the no-RAM lines in row 9, each spoken; with no chip fault every OS line says `PASS` and each chip `OK` ("antic pass" and so on) |

- **RAM bank:** All, or one 16K bank: 1 $0000-$3FFF, 2 $4000-$7FFF, 3
  $8000-$BFFF, 4 $C000-$FFFF. The dead test numbers its banks the same
  way, but its bank 3 stops at $9FFF (the cartridge sits at
  $A000-$BFFF). "All" is these four, as it always was. With RAM 800 or
  RAM XL set to "4MB(Axlon)", bank 2 is the Axlon window and a RAM fault
  there has no effect: pick another bank, or one of the two extra-bank
  values below.
- **Data bit:** D0 (the lowest) to D7. The dead test's bank rows show the
  bits as `76543210`, with a dark box at each bad one.
- **Bit stuck in All banks** is a 64Kx1 DRAM chip failing in an 800XL:
  every bank bad in that bit, zero page and the stack bad, and nothing
  goes on (first look).
- **Bank missing, All, together with a chip fault** is how to see a chip
  fault through the dead test's no-RAM checks: the "No RAM" column of
  the next section.

### The extra banks

From v0.6. Every RAM setting above the plain sizes has extra banks that
show in a window, most of them 16K at $4000-$7FFF. The three RAM faults act
on them too, with the same Data bit, through the last two values of RAM
bank:

| RAM bank | The banks | |
|---|---|---|
| **Exp One Bank** | the third extra bank, and no other | the one bank every such setting has (a 130XE has four; a Claus board has one, and it is that) |
| **Exp All Banks** | every extra bank, and no main bank | |

Which byte selects the third bank is in [every RAM
expansion](#every-ram-expansion), column "Exp One Bank". On the Incognito:
$02 at $CFFF, Mosaic's bank 2, or port B $09 in its XL/XE map at 1088K.

- An Incognito in its XL/XE map at 576K or 320K uses the upper banks of
  its 1 MB only, so "Exp One Bank" names none of them: use "Exp All
  Banks" there.
- **Bank missing** there: the bank reads as an [empty read](#empty-reads),
  so a test that writes and reads finds no RAM, as on a machine without
  the expansion.
- The self-test ROM over an open window ($5000-$57FF on a 130XE) keeps its
  own bytes: the fault is the RAM's.
- A faults file can mix them with the main banks (`RAM_STUCK_AT`,
  `RAM_MISSING`: [the fields](#the-fields)). Flaky bits (`RAM_FLAKY_AT`)
  stay the main banks' alone.

### Every RAM expansion

Machine XL/XE has **RAM XL** and Machine 400/800 has **RAM 800**: one line,
with every size and board in it, by size (since v0.10). A pick takes effect
at the next cold reset (F10). The tables are in the menu's order.

The names say the size as the menu's others do: 256K(Rambo) is a machine
with 256K in all; 64K(Claus) and 64K(Mosaic) are 48K and the board's 16K;
the Axlon sizes and 256K(Byrd) are what the cards were sold as.

**XL/XE.** All by port B with the window at $4000-$7FFF, except
4MB(Axlon). "Banks" is the extra ones, 16K each.

| Setting | Boards it is the same as, to a program | Banks | "Exp One Bank" is | The diag v0.16.41 counts |
|---|---|---|---|---|
| 64K | 800XL, 65XE; a 600XL with a 1064 or any 64K upgrade | 0 | - | - |
| 128K | 130XE; an 800XL or 65XE changed to be one | 4, bits 3-2; ANTIC apart (bit 5) | $EB | banks 5-8 |
| 256K(Rambo) | ICD's Rambo XL: the 64K's chips changed for 256K. Its $83 $87 $8B $8F are main RAM's own four blocks | 12, bits 6 5 3 2 | $AB | 5-8 and 8 |
| 256K(Newell) | Newell's 256K XL: the same with bit 5 upside down; ANTIC always in main RAM. *Not proven: what its main group ($A3-$AF) shows; taken here as the window shut* | 12 | $8B | 5-8 and 8 |
| 320K(Compy) | Compy Shop 320K | 16, bits 7 6 3 2; ANTIC apart | $2B | 5-8 and 12 |
| 320K(Rambo) | Rambo-type 320K; Ultimate 1MB, 1088XEL/XLD and an Incognito's XL/XE map set to 320K; Peterson's 320K (where ANTIC stays in main RAM: not so here) | 16, bits 6 5 3 2 | $8B | 5-8 and 12 |
| 576K(Compy) | Compy Shop 576K; the Ultimate 1MB family at 576K | 32, bits 7 6 3 2 1; ANTIC apart | $25 | 5-8 and 28 |
| 576K(Rambo) | Rambo-type 576K | 32, bits 6 5 3 2 1 | $85 | 5-8 and 28 |
| 576K(Hias) | HIAS's 512K, Schmidt's, a Turbo Freezer 2011's RAM as a Rambo, Magna's (the last two with ANTIC in main RAM: not so here) | 32, bits 7 6 5 3 2 | $0B | 5-8 and 28 |
| 1MB | 1088K boards; the Ultimate 1MB family at 1088K | 64, bits 7 6 5 3 2 1 | $05 | 5-8 and 60 |
| 4MB(Axlon) | an Axlon-type register in an XL/XE; Antonia set to Axlon (from its owners' forum) | 256, any write to $CFFF | $02 at $CFFF | 255 |
| 4MB(Newell) | Newell's 4 MB: all eight bits are the bank and the window is always open, for ANTIC too. The OS is then always in, BASIC and the self-test out | 256 | $02 | 5-8 and 251 |

**400/800.** The register is written, never read.

| Setting | Boards it is the same as, to a program | Banks | "Exp One Bank" is | The diag v0.16.41 counts |
|---|---|---|---|---|
| 8K, 16K, 32K, 48K | Atari's own boards; 32K and 48K from Mosaic, Intec, Tara, Tiny Tek, Newell; **Claus Buchholz's 48K** (a 400) | 0 | - | - |
| 52K | Newell 52K, Tiny Tek 52K, XTRA52: 4K more at $C000 | 0 | - | - |
| 64K(Claus) | Claus Buchholz's 48K with his extra 16K: any write to $D700-$D7FF, bit 0 = 1 shows it at $4000, 0 main RAM | 1 | it | 1 |
| 64K(Mosaic) | one Mosaic 64K Select: 48K and four 4K banks at $C000-$CFFF. A write to $FFC0-$FFC3 picks one, by the address; any other write to $FFxx switches them off. Not there with a 16K OS | 4 of 4K | $FFC2 | 4 (of 4K) |
| 128K(Axlon) | Axlon RAMDisk 128K; Newell's 128K | 8; $4000 is always one of them. A write to $CFC0-$CFFF or $0FC0-$0FFF, bits 2-0 | $02 | 7 (its bank 0 is `BANK 2`) |
| 256K(Axlon) | CCP RAMCard, Super Products SuperRAM, Magna Ramcharger 256K | 16, bits 3-0 | $02 | 15 |
| 256K(Byrd) | the Atari 800 Plus (Byrd): a write to $D7xx ($D7FF by custom), 0 main RAM, 1-15 its banks at $4000. *That these are data bits 3-0 is read from its description, not from a schematic* | 15 | $02 | 15 |
| 1MB(Axlon) | 5cfab 1056K, Magna 1M | 64, bits 5-0 | $02 | 63 |
| 4MB(Axlon) | 5cfab Mega 4 | 256, bits 7-0 | $02 | 255 |
| Incognito | the Incognito, with its own BIOS ([above](#the-incognito-board)) | 64 | $02 | 64 |

- **At power-on** a real Axlon's, Claus's and Byrd's register holds
  whatever it comes up with. Here it is always 0. A Mosaic's bank 0 is in
  from the start, on the real board too.
- **Which faults act:** Exp One Bank, Exp All Banks, Exp Bank Select Stuck
  and Exp RAM Weak Power on every row that has banks, in the same way.
  "Exp Bank Select Stuck" is port B's bit 2, or bit 2 of the board's
  register; a Mosaic and a Claus have no bit 2, so it is their bit 0 (held
  at 1: a Claus's bank is always in). "Exp Bank Window Open" and "Exp ANTIC
  Bank Stuck" are port B's, so XL/XE only; on 4MB(Newell) they are two more
  bank bits.
- **The diag's count** is v0.16.41's, which finds every bank there is; the
  "5-8" are Atari's four. An older diag misses some: v0.16.39 finds none of
  64K(Claus), 64K(Mosaic), 256K(Byrd) and an XL/XE's 4MB(Axlon), and 64 of
  4MB(Newell)'s 256.
- **Not here:** two or three Mosaic boards (up to 192K), the Axlon type at
  512K (1MB(Axlon) is the same but for the count), Newell's 1 Meg by its
  other two methods, and boards whose registers we found described nowhere.
- **Truly different boards** are not modelled: the Ultimate 1MB's own
  registers ($D380-$D3FF), clock, flash and BIOS (its RAM sizes are rows
  above; the Incognito's entity is that board's relative, but its register
  map is not ours to assume without the U1MB's own chip equations and
  flash), the 65C816 boards (Rapidus, Antonia's processor), VBXE's window
  as RAM, and freezers' memory under their own registers.

#### Seen on a MiSTer

v0.10 with the diag v0.16.41, 2026-12-31. With no fault every setting of both
tables was named, had its size right, and passed the short and the long RAM test.
With a fault:

| Pick | What the diag showed |
|---|---|
| Bit stuck at 0, Exp All Banks, D0 | XL/XE: `BANKS 5-8  BAD: BANK 5 BIT 0` and `EXP. RAM   BAD: BANK $CF BIT 0 +` (the bank is the board's). 4MB(Axlon) and 4MB(Newell): the dead test already stops at `BANK 2     BAD: BIT 0`, since their window is never main RAM. 400/800: `EXP. RAM` red, a Claus as `BANK $FF` |
| Exp Bank Select Stuck | XL/XE: the dead test, `MMU        BAD: BANK SWITCH`, and a smaller size. 64K(Mosaic): `BAD: BANK SWITCH`, 56K. **Not caught, and can't be: 64K(Claus)** is then a 48K machine to any program, and 128K(Axlon) a card of half the size (96K in all). Only the size tells |
| Exp RAM Weak Power | the dead test passes and the short RAM test nearly always does; the **long** RAM test finds it, as intermittent bits. On 52K it showed in `BANK 2` |

#### A saved RAM setting

The normal core's settings file is its own, so nothing changes there. The
test cores v0.4 to v0.10 share one, and v0.10 keeps the RAM in a new place
in it: four bits a line, which the old places don't have. **So pick the RAM
once more and save.** Until then a file saved by an older test core reads:

| Saved by v0.4 to v0.9 | v0.10 shows and runs |
|---|---|
| RAM XL, any size | 64K |
| RAM 800, any size or Incognito | 8K |
| v0.9's second line set to a board | RAM XL 64K; RAM 800 16K, 32K, 48K, 52K, 64K(Claus) or 64K(Mosaic) for its values 1 to 6 |
| a Chip2 pick (number n in its list) | RAM XL's value n/2, rounded down; with n odd, RAM 800's is 8 further on |

Every other option keeps its meaning. Back on an older test core, pick the
RAM there again, and look at its Audio page's PSG options if it is older
than Chip2. A value past the end of a list, which no menu can pick, is the
first: 64K, or 8K.

### Exp RAM Weak Power

Some boards add only memory: no bank register, nothing a program can
switch. What goes wrong with those is the supply: an 800 full of old DRAM
boards, or an upgrade that takes more than the machine's +5 V has to give.
This line makes that visible to a program, on every setting.

**It is a model of the symptom, not of a supply.** No voltage is simulated,
nothing gets worse with heat or load, and a real sagging rail can do more:
crash the machine, upset the picture, or spoil writes too.

- **What it does:** about 1 in 262,144 (2^18) reads of the added RAM comes
  back with one bit wrong, any of the eight. What was written stays right,
  so the next read of the same byte is good: the error never comes back at
  the same place.
- **The added RAM** is the extra banks where a setting has them. On RAM 800
  32K, 48K and 52K, it is everything above the first 16K. On RAM 800 8K and
  16K and RAM XL 64K there is none and the line does nothing. On
  64K(Claus) and up it is the board's banks alone, not the 48K under them.
- **Why that rate:** the machine starts, since the OS reads that RAM only
  some thousand times. A RAM test reads 3 to 5 million bytes a minute, so it
  meets 12 to 20 wrong ones in a minute.
- It goes with every other pick. In a faults file it is `FLAGS1` 0x80
  (`weak-power.flt`).
- A program whose screen or code lies in that RAM shows a wrong dot for one
  frame now and then, or crashes in the end. That is the fault, too.
- `NOISE` (a faults file) is the machine's own supply: any read, not the
  added RAM alone.

## Chip

The tables below give each chip fault by itself, on either line. "With
RAM" is the machine's RAM good (RAM fault None); "No RAM" is RAM fault
"Bank missing", RAM bank "All", plus the chip fault.

**Two chip faults at once.** Pick one on Chip and one on Chip2, then
F10: both are in force. Which one is on which line doesn't matter, but for
the clashes below. The same pick on both lines is that one fault. Two
chips out are the same as the `.flt` file of that pair: POKEY out with PIA
out is `pokey-pia-out.flt`, and so on ([two chips out](#two-chips-out) has
what the dead test should show for each).

| Both lines name | What you get |
|---|---|
| two "OS ... bit flaky" parts | both parts flaky, in the one Data bit |
| two VCOUNT faults | Chip's; Chip2's is ignored |
| the PIA's A0 pin at 0 and at 1 | Chip's |
| the PIA's A1 pin twice (at 0, at 1, or "from 30s") | Chip's, with its own timing |
| anything else, the PIA's A0 and A1 pins too | both |

**One fault can hide the other.** A chip that is out answers nothing, so a
smaller fault in the same chip can't be seen beside it: "PIA out" hides
"PIA DDRs read FF", "POKEY out" hides "POKEY RANDOM+T1 dead", and "ANTIC
not there" hides the VCOUNT faults. Both are on, but the machine acts as
with the chip out alone.

**By machine.** With "Empty reads: Like hardware" a chip that is out, or
RAM that isn't there, reads a random byte on a 400/800 and on the 130XE
setup, and $FF on an XL/XE at 64K ([Empty reads](#empty-reads)), so
some rows differ by machine: each says which. A 400/800 row is for RAM
800 48K unless it says 16K.

**"Until FXn (D3)".** The rows are what the v0.16 cartridge did in the
MiSTer fault run of 2026-11-30. The diag suite fixes some of them before
v0.16 ships (its D3 step, from the run's fix list FX1 to FX13): such a
row says "until FXn (D3)" and what comes instead. FX10 is not built yet. "Until D4" means
the dead test's next phase. One change applies to every chip: after a key,
v0.16's diag tests say `ALL PASSED` even when the dead test named ANTIC,
GTIA, POKEY or the PIA bad (until FX5 (D3): their RAM summary then says
`RAM PASSED  <part> BAD`, with the part's beeps).

### The OS ROM

On a 400/800 the OS is three chips: $D800-$DFFF (2K, the floating-point
routines), $E000-$EFFF and $F000-$FFFF. On an XL/XE it is one 16K chip,
whose parts the dead test names by address.

| Chip | What it does to the Atari | With RAM | No RAM |
|---|---|---|---|
| **OS $D800 chip out** | 400/800 only (ignored on an XL/XE): the chip's reads are empty reads, as an empty socket | **Like hardware:** `OS $D800   UNKNOWN`; `DEAD TEST -- FAULT`; one long, three short; "ROM bad" (until FX7 (D3): `UNSTABLE`, "D unstable"). **Last bus byte:** `OS $D800   NOT THERE`, "ROM not there". Any key goes on, and test 1 names the chip again | **Like hardware:** `OS $D800   UNSTABLE`, "D unstable"; the $E000 and $F000 chips pass. **Last bus byte:** `OS $D800   NOT THERE`, "D not there" |
| **OS $E000 chip out** | the same for $E000-$EFFF | **Like hardware:** `OS $E000   UNKNOWN`, `OS $D800   REV A/B, ANY`; `DEAD TEST -- FAULT`; one long, three short; "ROM bad" (until FX7 (D3): `UNSTABLE`, "E unstable"). **Last bus byte:** `OS $E000   NOT THERE`, "ROM not there". Any key goes on (`FOUND: 400/800  RAM 48K`) | **Like hardware:** `OS $E000   UNSTABLE`, "E unstable". **Last bus byte:** `OS $E000   NOT THERE`, "E not there". Either way the good $F000 chip says `WRONG SET`, "F wrong set" (until FX11 (D3): `PASS`) |
| **OS $F000 chip out** | the same for $F000-$FFFF | nothing at all: no picture, no sound. The reset vector and the jump to the cartridge are in this chip (OS rev B), so the dead test never starts, as on a real 800 | the same |
| **OS $C000 bit flaky** | the Data bit reads inverted on a random half of the OS reads in $C000-$CFFF: an XL/XE's (a stock 400/800 has no ROM there) | XL/XE, D0: the chip is judged whole: `OS XL/XE   UNKNOWN` and `OS $C000   UNKNOWN`; one long, three short; "ROM bad" (until FX7 (D3): `OS XL/XE   UNSTABLE`, "C unstable"); the banks and chips `OK`; a key goes on (`FOUND: XL/XE`) | `OS $C000   UNSTABLE`, "C unstable"; `OS $D800`, `OS $E000` and `OS $F000` `UNKNOWN` (an XL/XE's chip is judged whole) |
| **OS $D800 bit flaky** | the same in $D800-$DFFF | 400/800: `OS $D800   UNKNOWN`, as $E000 below (until FX7 (D3): `UNSTABLE`, "D unstable"). XL/XE: as $C000 | 400/800: `OS $D800   UNSTABLE`, "D unstable"; the $E000 and $F000 chips pass. XL/XE: `OS $D800   UNSTABLE`, the other three `UNKNOWN` |
| **OS $E000 bit flaky** | the same in $E000-$EFFF | 400/800, D2: `OS $E000   UNKNOWN`: a fault; one long, three short; "ROM bad" (until FX7 (D3): `UNSTABLE`, "E unstable"). XL/XE: as $C000, with `OS $E000   UNKNOWN` for `OS $C000` | 400/800: `OS $E000   UNSTABLE`, "E unstable", and the good $F000 chip `WRONG SET` (until FX11 (D3): `PASS`). XL/XE: `OS $E000   UNSTABLE`, the other three `UNKNOWN` |
| **OS $F000 bit flaky** | the same in $F000-$FFFF | first look: the reset path is in this part, so the machine may crash or stay silent before the dead test shows anything. If it gets there: as $E000, for the $F000 line | first look. If it gets there: `OS $F000   UNSTABLE`, and on a 400/800 the good $E000 chip `WRONG SET` (until FX11 (D3): `PASS`) |

### POKEY

| Chip | What it does to the Atari | With RAM | No RAM |
|---|---|---|---|
| **POKEY out** | POKEY's page ($D200-$D2FF) reads empty, and POKEY is held in its reset state: no sound, no timers, no keyboard, no interrupts, no serial output (so no disk or tape) | the title and `POKEY BAD: BEEPS ON THE SPEAKER`; no words; the code on the console speaker; START or fire goes on | the same line and the beeps; no OS lines (they are timed on POKEY); nothing goes on |
| **POKEY RANDOM+T1 dead** | the random-number register reads $FF, and timer 1 never raises its interrupt; timers 2 to 4 run | `ANTIC OK  GTIA OK  POKEY BAD  PIA OK`, `DEAD TEST -- FAULT`; six long, one short; "pokey bad" (first look). The speaker check passes, so the words still work | `POKEY BAD`, `PIA OK` |
| **POKEY timer 4 dead** | timer 4 never raises its interrupt; the random numbers and timer 1 work | `POKEY BAD: BEEPS ON THE SPEAKER` over a green border, and the pass's charge on the speaker; no words; START goes on (until FX1 (D3): the border red, and the fault's doom and POKEY's beeps on the speaker in place of the charge) | the speaker line and the beeps; no OS lines |

### The PIA

The PIA (the 6520) holds the joysticks, the SIO command and motor lines,
and on an XL/XE the memory switches (port B). The dead test also keeps
its RAM results in the PIA, so a PIA fault can make the bank rows wrong.

| Chip | What it does to the Atari | With RAM | No RAM |
|---|---|---|---|
| **PIA DDRs read FF** | the two data-direction registers read $FF; the ports and control registers work | the bank results kept in the PIA read back as $FF: `ZERO PAGE OK`, `STACK OK`, every bank `NO RAM`; one long, one short; nothing goes on. Then the no-RAM lines name the PIA, `PIA        BAD`, "P I A bad", at about 41 s on a 400/800, 47-53 s on an XL/XE. The same on every machine | `PIA        BAD` (not `REGISTER SELECT`), "P I A bad" |
| **PIA out** | the PIA's page ($D300-$D3FF) reads empty, and the PIA is held in its reset state: sticks and the SIO command line dead; on an XL/XE port B stays $FF, so the OS ROM stays in and BASIC out | **XL/XE at 64K:** calm: `ZERO PAGE BAD`, `STACK BAD`, every bank `NO RAM`, then the no-RAM lines, `PIA BAD` at about 40 s; only "C pass", "D pass" and "P I A bad" spoken; nothing goes on. **400/800 or the 130XE setup** (random reads): the RAM rows flicker between `OK` and `BAD`, the screen comes and goes, one note held, nothing named or spoken; a key goes on to the diag's tests (until FX2 (D3): with the PIA bad nothing goes on). Not a core fault: the v0.16 dead test keeps its results in the PIA before it has proved it, a known gap | **XL/XE at 64K:** the OS lines and `ANTIC OK`, then `PIA BAD` at about 40 s; only C, D and the PIA spoken. **400/800** (random reads): the PIA is never named, nothing is spoken, and a key goes on with no RAM at all (until FX2 (D3)). **Last bus byte:** the OS lines and `ANTIC OK`, then `PIA BAD`; on a 400/800 only the PIA's line is spoken |
| **PIA A0 pin at 0** | the PIA's address line A0 (its pin 35, RS1) held, for reads and writes: $D300 and $D301 are one register, and $D302 and $D303 | **400/800, 48K:** `ANTIC OK  GTIA OK  POKEY OK  PIA BAD`, `DEAD TEST -- FAULT`; four long, one short; "P I A bad" (banks 1 and 2 share one result). **400/800, 16K:** bank 1 `NO RAM` (bank 2's absence lands in bank 1), then the no-RAM lines' `PIA        BAD: REGISTER SELECT` at about 35 s. **XL/XE:** the XL/XE is taken for a 400/800 and its OS read as three `UNKNOWN` chips: "ROM bad", one long, three short; `PIA BAD` shown, never spoken (until FX8 (D3): the PIA checked first, the OS row `NOT CHECKED`, "P I A bad"); a key goes on to `FOUND: 400/800  RAM 48K` and `ALL PASSED` (until FX2 and FX9 (D3)) | `PIA        BAD: REGISTER SELECT`, "P I A bad" |
| **PIA A0 pin at 1** | the same, A0 held at 1 | **XL/XE and a 48K 400/800:** `ANTIC OK  GTIA OK  POKEY OK  PIA BAD`, `DEAD TEST -- FAULT`; four long, one short; "P I A bad"; the OS named and passed (until FX8 (D3): the OS row `NOT CHECKED`). On an XL/XE a key goes on to `ALL PASSED` (until FX2 (D3)). **400/800, 16K:** as A0 at 0 | `PIA        BAD: REGISTER SELECT`, "P I A bad" |
| **PIA A1 pin at 0**, **PIA A1 pin at 1** | address line A1 (pin 36, RS0) held: $D300 and $D302 are one register, and $D301 and $D303. At 0 the control registers can't be written | never `DEAD TEST -- PASS`: a dark screen with a red border, and one note without end, on every machine. On an XL/XE a key goes on from the dark screen to `FOUND: 400/800  RAM 48K` and `ALL PASSED` (until FX2 (D3)); on a 16K 400/800 it doesn't | the banks `BAD` instead of `NO RAM`; the PIA's line comes once, `PIA        BAD: REGISTER SELECT`, "P I A bad", at about 41 s on a 400/800, 47 s on an XL/XE; then the next round stops: a still screen and one held note, no word (until D4) |
| **PIA A1 at 0 from 30s**, **PIA A1 at 1 from 30s** | as "PIA A1 pin at 0 / 1", but only from 30 seconds of machine time after the reset (30.3 s on PAL). Before that the PIA works | the dead test passes and goes on to the diag's tests by itself at about 17 s, so the fault strikes during the tests. On a 400/800 nothing shows (`ALL PASSED`, `TEST 1 PASS`). On an XL/XE "at 1" gives the summary's `7 BANK 4 $C000-$FFFF  NOT FOUND`, then test 1 fails the OS (`TEST 1 fail, ITEMS 3`) (until FX9 (D3): those rows `NOT CHECKED`). Until FX5 (D3): from it the summary, when it comes after 30 s, says `RAM PASSED  PIA BAD` | the next PIA line after 30 s catches it once, `PIA        BAD: REGISTER SELECT`; then the next round stops (until D4) |

### GTIA and ANTIC

| Chip | What it does to the Atari | With RAM | No RAM |
|---|---|---|---|
| **GTIA collisions dead** | GTIA's 16 collision registers read 0 in their low four bits | `ANTIC OK  GTIA BAD  POKEY OK  PIA OK`; seven long, one short; "G T I A bad" (first look) | `GTIA BAD`, `POKEY OK` |
| **VCOUNT stuck at 0** | ANTIC's line counter ($D40B) reads 0; ANTIC's own timing, its interrupts and the picture's timing go on | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT`; seven long, one short; "antic bad". The picture rolls and scrambles: junk in mixed modes, different at every look. After a key the diag's tests have no picture and hang (until FX3 (D3): they go on with no picture, by their sounds) | `ANTIC BAD`, "antic bad"; POKEY and the PIA pass, in words; the screen is junk, so go by the words |
| **VCOUNT stuck at 200** | the same, reading 200 | as stuck at 0 (first look) | as stuck at 0 |
| **VCOUNT tops at 128** | the line counter never reads above 128 | `ANTIC BAD GTIA --  POKEY OK  PIA OK`, `TRIES 3`, `DEAD TEST -- FAULT` | `ANTIC BAD`, `GTIA --` |
| **ANTIC not there** | ANTIC's page ($D400-$D4FF) reads empty and ANTIC stays in its reset state: no display, no line counter, no display interrupts; the core still makes the sync and the memory refresh, and the CPU runs. The same as `antic-out.flt` | as [`antic-out.flt`](#antic-outflt): a black picture; the round goes on, its words or tones still come | a black picture; the no-RAM lines' words and tones (first look) |
| **GTIA not there** | GTIA's page ($D000-$D0FF) reads empty and GTIA stays in its reset state: no picture (the sync stays), the console keys, triggers and collisions read nothing, the console speaker silent. The same as `gtia-out.flt` | as [`gtia-out.flt`](#gtia-outflt) | as `gtia-out.flt` with no RAM |

With ANTIC bad, GTIA shows `--`: its checks need ANTIC. "ANTIC not there"
and "GTIA not there" were file-only (`FLAGS1` 0x01, `FLAGS0` 0x80) until
the build of 2026-12-19; on the menu they add up with a file's faults like
any chip fault.

### The MMU

From v0.6: the six port B lines the memory controller (the MMU, and the
bank logic of a RAM expansion) reads, each held at one level **where the
MMU reads it**. The PIA itself is good: a program that reads port B back
sees what it wrote. They fill the Chip lines' list: no code is spare any
more.

| Chip | Held | What it does to the Atari |
|---|---|---|
| **Exp Bank Select Stuck** | PB2 at 1 | (a Mosaic's and a Claus's register: bit 0) two banks are one: on a 130XE port B $E3 shows the bank of $E7, and $EB that of $EF; on the larger sizes likewise, a select value with PB2 = 0 shows the bank of the same value with PB2 = 1. With "4MB(Axlon)" and on an Incognito it is bit 2 of the bank register instead: bank n is bank n + 4 |
| **Exp Bank Window Open** | PB4 at 0 | the CPU's window at $4000-$7FFF never shuts: main RAM there is never seen, a bank always is. On the 576K and 1088K sizes BASIC's switch (PB1) then never follows port B either: those sizes take PB1 only while PB4 is 1 |
| **Exp ANTIC Bank Stuck** | PB5 at 0 | ANTIC always reads the bank at $4000-$7FFF, whatever the CPU sees: the 130XE and the two Compy sizes, where ANTIC has a line of its own. On the Rambo sizes and 1088K PB5 is a bank number bit: there it is a second "select bit stuck", at 0 |
| **OS stays in** | PB0 at 1 | the OS ROM can't be switched out: the RAM beneath $C000-$FFFF is never seen |
| **BASIC stays in** | PB1 at 0 | BASIC stays at $A000-$BFFF where no cartridge is. On the 576K and 1088K sizes PB1 is a bank number bit as well |
| **Self-test stays in** | PB7 at 0 | the self-test ROM stays at $5000-$57FF while the OS is in. On the Compy sizes and 1088K PB7 is a bank number bit as well |

- **XL/XE only**, with two exceptions. A 400/800 has no MMU on port B, so
  the six do nothing there, but: "Exp Bank Select Stuck" acts on an Axlon
  card's register (RAM 800 "4MB(Axlon)") and on the Incognito's; and on an
  **Incognito in its XL/XE map** all six act on the board's own copy of
  port B's pins, which is what its logic decodes.
- "OS stays in" with `pb0.flt` (PB0 held low) loaded: low wins.
- One direction of two of them can't be told from a machine without the
  part, by any program: a window that never opens is a machine with no
  extra RAM, and an ANTIC that never sees a bank is how some expansions
  are built. So the core has only the directions above.
- A stuck select bit on a third-party expansion looks like a board of half
  the size; a 130XE's four banks must be four.
- **What the diag shows** (from v0.16.39, on the dead test, the RAM test and the
  menu): on an XL/XE the `MMU` line, `BAD: BANK SWITCH`, `BAD: OS STAYS IN`,
  `BAD: BASIC STAYS IN` or `BAD: SELF-TEST STAYS IN`; on a 400/800 the RAM
  test's `EXP. RAM   BAD: BANK SWITCH`. "Exp ANTIC Bank Stuck" has no line: the
  diag doesn't test ANTIC's own bank.
- The sample files are in [the extra banks and the MMU](#the-extra-banks-and-the-mmu-v06).

### The cartridge

| Chip | What it does to the Atari | What the diag suite should show |
|---|---|---|
| **Cart byte varies** | one byte of the cartridge image reads a new random byte each time: offset $2BEFF, bank 21's $BEFF in the diag suite's v0.16 8 Mbit image, a byte of padding that no code runs | the dead test passes; then test 1 (ROMs) fails item 6, "this program's own copy fails its CRC32", every run or nearly |

The byte was picked for the v0.16 cartridge's layout. If the cartridge
changes, use a faults file, which carries its own offset (`CART_BYTE`).

## Empty reads

An "empty read" is a read where nothing answers: a missing RAM bank, an
OS chip out, POKEY, the PIA, GTIA or ANTIC out. This line decides what
such a read returns:

| Empty reads | Returns |
|---|---|
| **Like hardware** (the default) | on a 400/800 a random byte each read (the bus floats: a real 800 with a chip out reads bits that vary); on an XL/XE $FF (its data bus has pull-ups). The 130XE setup (XL/XE with RAM XL 128K) floats, so it reads a random byte too |
| **Last bus byte** | the last byte seen on the bus: after an ordinary read of an address, usually that address's high byte |
| **$FF** | $FF |
| **Random** | a random byte each read, on both machines |

With any fault on, the core's own empty reads (no RAM above the RAM size
you set, unused I/O pages) follow this line too. While a faults file with
any field set is loaded, the file decides instead (see
[the menu and a file together](#the-menu-and-a-file-together)).

## Load faults: the faults files

A faults file (`.flt`) is a small file (48 bytes) that sets any number
of faults at once, including many the menu doesn't have:

- several RAM bits stuck at once (a 4-bit-wide DRAM chip), in chosen banks;
- RAM bits that turn flaky some seconds after a reset (a chip that fails
  warm);
- data bits stuck on every OS ROM read, every cartridge read, or every
  read;
- a cartridge data line open, or one cartridge byte that varies;
- the cartridge not seen (TRIG3 low, XL/XE);
- PORTB bit 0 held low, so the OS ROM is switched out (XL/XE);
- from v0.6: several of the MMU's port B lines held at once, and stuck
  bits or holes in the extra banks together with the main banks';
- GTIA not there, ANTIC not there;
- POKEY's serial out dead, the sound output dead, the video output dead;
- supply noise: a random bit flips now and then on any read;
- RDY held low after the first WSYNC write, so the CPU stops;
- the inputs, each with its chip answering (from the build of
  2026-12-19, file version 2): a key held, SHIFT, CONTROL or BREAK held,
  the keyboard dead (its cable out); START, SELECT or OPTION held, the
  console keys dead; fire 1 or 2 held; any direction of stick 1 or 2
  held; a worn stick, whose contacts open at random while it is pressed.

**Where to put them.** Copy the files from `faults/` to `games/ATARI800/`
or a folder inside it, such as `games/ATARI800/faults/`. "Load faults"
opens its browser in `games/ATARI800`.

**How it works:**

- **Load it** with "Load faults" on the Faults page. Nothing changes at
  the load: **its faults take effect at the next F10** (and at F9 on an
  XL/XE), like a menu pick. Until then, the faults of a file loaded
  earlier keep acting.
- **It is remembered across core loads.** The MiSTer sends the file
  again each time the core loads, before the first boot, so its faults
  are there from power-on with no key pressed. The Faults page then
  reads None, though faults are in force: the "ACTIVE" popup says so.
- **A wrong file is refused whole:** a bad header, version, length or
  checksum, or a bit the core doesn't know. A version 2 file (one that
  sets an input fault) is refused by the cores built before 2026-12-19;
  this core reads versions 1 and 2. A file that sets `MMU` or an extra
  bank's bit is refused by every core before v0.6 (those bits were not
  theirs). From the next reset the core
  runs with no file faults, and says "REFUSED" at each reset until
  another file loads.
- **An empty file, or `none.flt`, means no faults.**
- **To end a file's faults:** load `none.flt`, then F10. Or open "Load
  faults", press Backspace in the file list (the MiSTer forgets the
  file), and load the core again. Setting the Faults page to None does
  not end them.

## The popups

The popups show in the top-left corner for about 2 seconds.

| Popup | When |
|---|---|
| **Faults file loaded** | a file has just loaded, was accepted, and sets something |
| **Faults file: no faults** | a file has just loaded and sets nothing (`none.flt`, or an empty file) |
| **Faults file REFUSED** | a file has just loaded and was refused; and then at every reset, until another file loads |
| **Faults file ACTIVE** | at every reset while an accepted file that sets something is loaded |

- **"ACTIVE" at F10 is the one to look for.** The MiSTer drops a popup
  that arrives while its menu is open, and a file is loaded from the
  menu, so "loaded" is often not seen. That is not a failure.
- **No popup at F10 means no file's faults are in force.** That needs the
  menu closed when the reset ends, as it is when you press F10 on the
  keyboard. After a reset from the menu (its Cold Reset, a cartridge
  mount) a missing popup proves nothing.
- **"REFUSED" and "no faults" describe the file just loaded.** The
  faults of a file loaded earlier keep acting until the next reset.
- A file that sets only the empty-reads model shows "ACTIVE" too, though
  by itself it faults nothing.

## The menu and a file together

Both apply, at the same reset. For example (the test script's step 21),
`pia-out.flt` with Chip "VCOUNT stuck at 0" puts both faults on (and a
Chip2 pick makes three; in the table below "the menu's pick" is the two
Chip lines together): the
popup shows the file is in force, the Faults page the menu's pick. What
the dead test then names depends on the machine: on a 400/800 ("Like
hardware", random reads) PIA out by itself names nothing (the Chip
table's PIA out row), so step 21 is a first look there.

When both name the same kind of fault:

| Faults | Which one is used |
|---|---|
| a chip out or a chip's fault (POKEY, PIA, GTIA, ANTIC, the OS chips out), the output faults, a missing RAM bank, stuck bits on OS, cartridge or bus reads, a cartridge line open, flaky RAM bits | both: they add up |
| the RAM stuck bits | the file's, if the file has any; else the menu's "Bit stuck at" pick. A group is one fault, so the two are never mixed: to have both, put both in the file |
| the flaky OS bits | the file's, if the file has any; else the menu's "OS ... bit flaky" pick |
| VCOUNT; each of the PIA's two address lines | the menu's pick, if it has one; else the file's |
| the "from 30s" delay of the PIA's A1 line | the menu's, if the menu holds A1; else the file's |
| the cartridge byte's offset | the file's, if the file sets "cart byte varies"; else the menu's |
| supply noise; the RAM fault that starts warm; the inputs (keys, console keys, fire, sticks) | the file's: no menu pick sets them |
| **Empty reads** | **the file's, while a file with any field set is loaded; the menu's line is then ignored.** With `none.flt` or no file, the menu's line applies. A file that doesn't set it means "Like hardware" |

On the 130XE setup (XL/XE with RAM XL 128K), "Like hardware" reads a
random byte. With a file loaded, the menu's "$FF" can't change that: set
`EMPTY=2` in the file to have $FF there.

## The sample files (profiles)

The files in `faults/`. "Sets" is what `python sim/flt.py show
faults/<name>.flt` prints. The first nine are version 1 files, which
every build of the core reads; their "Expect" is from
[`TEST-SCRIPT.txt`](TEST-SCRIPT.txt), on the settings at the top of this
page. Load one, then F10 (and `none.flt` plus F10 between two). Where the
step was on one machine type, it is named. Then come
[the inputs](#the-inputs-version-2) and [two chips out](#two-chips-out),
added on 2026-12-19, and
[the extra banks and the MMU](#the-extra-banks-and-the-mmu-v06), for v0.6.

### `none.flt`

- **Sets:** nothing ("accepted: no faults").
- **Models:** a healthy machine. It is how to end a file's faults.
- **Expect** (steps 19, 22): no popup at F10; `DEAD TEST -- PASS`.

### `overvolt.flt`

- **Sets:** `FLAGS0 = $90` (PIA out and GTIA not there), `OS_FLAKY_AT =
  $04` with `OS_FLAKY = $01` (the OS's $E000-$EFFF part, bit D0 flaky),
  `RAM_STUCK_AT = $0F` with `RAM_STUCK0 = $08` (RAM bit D3 stuck at 0 in
  all four banks).
- **Models:** an 800XL after its power supply went over-voltage, which
  killed a RAM chip, the OS ROM, the PIA and GTIA together: a set
  reported on a real machine. Run it as an XL/XE with RAM XL 64K.
- **Expect** (step 28): with GTIA gone the picture is black and the
  console speaker silent; POKEY still makes sound. The dead test, by
  machine:
  - **XL/XE at 64K:** calm, and it never goes on, with or without a key:
    the no-RAM lines' sound, doom, one long, one short, "C unknown", "D
    unknown", "P I A bad".
  - **400/800, or the 130XE setup** (random reads): one note held (a
    buzz), and it goes on to the diag's tests with the RAM bad, at a key
    or with none (GTIA's random console keys read as a press); the tests
    then run in the dark (until FX2 (D3): nothing goes on).

  Boot an `.atr`, use "Load XEX", and load a cartridge: each loads as far
  as the sick machine can run it, and the MiSTer's menu stays usable.
  Then `none.flt` and F10: all three work as on the normal core (step
  29).

### `gtia-out.flt`

- **Sets:** `FLAGS0 = $80` (GTIA not there).
- **Models:** a dead GTIA, one of the common faults: no picture, though
  the sync may still be there; the joystick triggers, console keys and
  collisions read nothing; the console speaker is gone. In the core,
  GTIA's page reads empty and GTIA stays in its reset state.
- **Expect** (steps 13 to 16, 400/800): at F10 the popup "Faults file
  ACTIVE"; then a black picture and no speaker ticks. On an XL/XE at 64K
  the words are still spoken (they are POKEY's): "G T I A bad", each
  round. On a 400/800 or the 130XE setup a simulator model says the dead
  test goes on to the diag's tests by itself at about 2 s, before any
  word: GTIA's console keys and triggers read random bytes, which look
  like a press. Note which you see (the diag's fix FX10 waits on it).
  F10 again: the popup again. Load the core again and press nothing: the
  popup and the black picture come back by themselves, and the Faults
  page reads None.
- **With no RAM too** (RAM fault "Bank missing", All): on an XL/XE at 64K
  the no-RAM lines as usual, with `GTIA BAD`; on a random bus one note
  held and nothing named (until D4).

### `antic-out.flt`

- **Sets:** `FLAGS1 = $01` (ANTIC not there).
- **Models:** a dead ANTIC: a black screen; no display, no line counter,
  no display interrupts. In the core ANTIC's page reads empty and ANTIC
  stays in its reset state; it still makes the sync and the memory
  refresh, and the CPU runs. (A real dead ANTIC may also stop the clock
  or hold the CPU: that is silent.)
- **Expect** (step 23, 400/800): a black picture; the round goes on: the
  words or tones still come.

### `pia-out.flt`

- **Sets:** `FLAGS0 = $10` (PIA out).
- **Models:** a dead PIA, or one not making contact: the sticks dead, the
  SIO command line dead (so no disk), and on an XL/XE the memory switches
  held as at power-on (pull-ups keep the OS ROM in).
- **Expect:**
  - Step 25, XL/XE: the OS still starts and runs the dead test, which
    shows `DEAD TEST -- FAULT` and, at about 40 s, `PIA BAD`. Its bank
    rows may be wrong. A dark screen with no dead test is a failure.
  - Step 21, 400/800, with the menu's Chip "VCOUNT stuck at 0": a first
    look; the two together were never simulated. On a 400/800 "Like
    hardware" reads a random byte, and PIA out by itself names nothing
    (section 11.3; the Chip table's PIA out row): the RAM rows flicker,
    the screen comes and goes, one note held, nothing spoken. The stuck
    VCOUNT should scramble the picture too, as it does alone. Note what
    comes: `PIA BAD` or `ANTIC BAD` missing is not a failure. The popup
    shows the file is in force, the Faults page the menu's pick. A key
    going on to the diag's tests is not a failure either (PIA out alone
    does that on a 400/800, until FX2 (D3)).
  - Not a failure: `RAM: ZERO PAGE BAD`, the OS lines reading `UNKNOWN`,
    and a garbled list on the screen. The v0.16 dead test reads its
    results from the PIA before it has proved the PIA; its next phase
    closes that gap.

### `trig3.flt`

- **Sets:** `FLAGS1 = $04` (TRIG3 low: the cartridge not seen).
- **Models:** an XL/XE whose cartridge sense fails: the cartridge's RD5
  line not reaching GTIA's TRIG3, or GTIA's input dead. The machine
  boots BASIC or the self-test with the cartridge in. XL/XE only; on a
  400/800 it does nothing.
- **Expect** (step 26, XL/XE): the cartridge is not started; the OS's own
  screen comes up (BASIC or the self-test, as if no cartridge were in).
  The dead test can't report this: it never runs.

### `pb0.flt`

- **Sets:** `FLAGS1 = $08` (PORTB bit 0 held low).
- **Models:** an XL/XE whose PIA port B pin 0 is held low (a damaged
  pin), so the memory controller switches the OS ROM out: the reset
  vector comes from RAM, and the OS never runs. XL/XE only; on a 400/800
  it does nothing.
- **Expect** (step 27, XL/XE): silent: no dead-test picture, no words, no
  speaker. Note the screen colour (reddish-brown is expected on a real
  XL/XE whose OS never ran, but nothing proves it yet). Any dead-test
  screen or sound is a failure.

### `rdy.flt`

- **Sets:** `FLAGS1 = $02` (RDY held after a WSYNC write).
- **Models:** ANTIC holding the CPU's RDY line low: the CPU waits for
  ever at its first wait for the end of a line (WSYNC). A black screen, a
  dead machine.
- **Expect** (step 24, 400/800): the machine stops. `none.flt` and F10
  bring it back.

### `bad-version.flt`

- **Sets:** nothing: `flt.py show` says "refused: version 3, not 1 or 2".
  It is `overvolt.flt` with byte 4, the version, written as 3. (Until
  2026-12-19 it was written as 2, which is now a version: that old file
  loads as `overvolt.flt` on this core. Overwrite it from the repo's
  `faults/`: same name and size, byte 4 = 03. "REFUSED" at F10 = the new
  file; "ACTIVE" with the over-voltage picture = the old one still there,
  not a core fault.)
- **Models:** no fault. It is a wrong file, to check that the core
  refuses one whole.
- **Expect** (steps 17, 18): before any reset, the faults of the file
  loaded earlier keep acting. At F10 the popup "Faults file REFUSED", and
  the dead test passes with a normal picture. "REFUSED" shows at every
  reset until another file loads.

### The inputs (version 2)

Each sets one input fault with its chip answering: POKEY, GTIA and the PIA
pass their own checks, and only the line from the key, button or stick
into the chip is held (or dead), from the reset on, as if it were held
down at power-on. They need the core of 2026-12-19 or later: an older one
refuses them ("REFUSED").

What the diag v0.16.28 does with a held input (8 Mbit cartridge):

- **The dead test** samples a key, START, fire (either stick) and stick 1
  at each round's start. One held gives the friendly warning (the border
  orange, three "pew" beeps) and, with bank 1 proved, row 13 `HELD:` with
  its name (`START`, `FIRE`, `KEY`, `STICK`); that group is then not
  trusted, and row 22 names another way (`KEY=GO ON ...` with START or
  fire held, `START=GO ON ...` with a key held). SELECT, OPTION and stick
  2 are not in its sample.
- **The diag's tests** (after the pass hold, about 15 s, or a press)
  sample a key, START, SELECT, OPTION, fire and either stick for up to 2 s
  at their start. One still down then is held: the orange warning, row 21
  `HELD:` with its names on the RAM test's screen, and its group (the
  keyboard; the console keys with fire; both sticks) is ignored from then
  on. The other groups answer every prompt.
- **The input tests show the fault itself:** test 2 the keyboard
  (`BLINK=HELD`), test 3 the console keys, test 4 the sticks and fire.

The Expect column is v0.16.28's; it will be checked again against the
diag's three-ways build. "First look" marks what neither a simulator nor
a reading of the diag's code has confirmed: note what you see.

| File | Sets | Models | Expect (v0.16.28) |
|---|---|---|---|
| `held-key-space.flt` | `KEY_HELD = $A1` (on, KBCODE $21: SPACE) | a key stuck down | dead test: the warning, `HELD: KEY`, `START=GO ON ...`; the held key stops each spoken word as it starts, so a round with a fault speaks nothing (its beeps and screen as usual). Tests: `HELD: KEY`, keys ignored, START, SELECT, OPTION and the stick answer. Test 2 still runs and should find SPACE stuck at its start (first look) |
| `held-shift.flt` | `KEY_KR2 = $01` | SHIFT stuck down | no warning: SHIFT alone is no key press (SKSTAT bit 2 stays up). Keys go on and the diag's tests ignore SHIFT, but in the dead test a key no longer cuts a spoken word (that stop takes a key without SHIFT): first look. Test 2 shows SHIFT: first look |
| `held-control.flt` | `KEY_KR2 = $02` | CONTROL stuck down | nothing with hands off: the Atari can't see CONTROL on its own. In test 2 every key pressed lights with CONTROL, and `-` `=` `+` `*` come as the arrows, so their plain keys can't be had and its count may not reach 0 (first look) |
| `held-break.flt` | `KEY_KR2 = $04` | BREAK stuck down | no warning (BREAK is never a control); test 2: BREAK seen (first look: held, or pressed once) |
| `keyboard-dead.flt` | `KEY_KR2 = $08` | the keyboard's cable out, POKEY good | POKEY passes; no key ever acts: START or fire goes on, the console keys and the stick answer. Test 2 runs, sees no key, ends on a console key or fire and fails its keys-not-pressed item (first look) |
| `held-start.flt` | `GTIA_IN = $01` | START stuck down | dead test: the warning, `HELD: START`, `KEY=GO ON ...`; tests: `HELD: START`, the console keys and fire ignored. Test 3 still runs; what it shows for START: first look |
| `held-select.flt` | `GTIA_IN = $02` | SELECT stuck down | dead test: not in its sample (first look: SELECT is "tones" there, a fresh press); tests: `HELD: SELECT`, the console keys and fire ignored |
| `held-option.flt` | `GTIA_IN = $04` | OPTION stuck down | dead test: OPTION is "screen off while held" and not in its sample (first look: the screen may stay dark; the words still come); tests: `HELD: OPTION`, the console keys and fire ignored, the picture back |
| `console-dead.flt` | `GTIA_IN = $08` | the console keys' cable out, GTIA good | GTIA passes; START, SELECT and OPTION never act; a key or fire goes on (fire is a trigger line, not the console's). Test 3 sees none of the three; any other key or fire goes on and the three are marked failed; Y or N answers its speaker question (its screen: first look) |
| `held-fire1.flt` | `GTIA_IN = $10` | stick 1's fire stuck | dead test: `HELD: FIRE`, `KEY=GO ON ...`; tests: row 21 `HELD: FIRE` is the evidence, the console keys and fire ignored from then on. Test 4 reads fire only while that group is trusted, so it probably shows no fire, and a key ends it (first look) |
| `held-fire2.flt` | `GTIA_IN = $20` | stick 2's fire stuck | as fire 1 (the dead test reads both triggers) |
| `held-stick1-up.flt`, `-down`, `-left`, `-right` | `STICK_HELD = $01`, `$02`, `$04`, `$08` | stick 1 held that way | dead test: `HELD: STICK`; tests: `HELD: STICK`, both sticks ignored as controls; test 4 still runs and finds the direction stuck at its start |
| `held-stick2-up.flt`, `-down`, `-left`, `-right` | `STICK_HELD = $10`, `$20`, `$40`, `$80` | stick 2 held that way | dead test: no warning (it samples stick 1 only); tests: `HELD: STICK`, both sticks ignored as controls; test 4 finds stick 2's direction stuck |
| `worn-stick1.flt` | `STICK_WORN = $0F`, `WORN_TIME = 4` | stick 1 worn: each direction's contact opens at random while pressed, a new level every 16 ms | nothing with no hand on it. Pressed, a direction comes and goes, open half the time: test 4 shows it flicker; a held press in the menu stutters |
| `worn-stick2.flt` | `STICK_WORN = $F0`, `WORN_TIME = 4` | stick 2 worn | the same on stick 2 |
| `worn-stick1-up-held.flt` | `STICK_HELD = $01`, `STICK_WORN = $01`, `WORN_TIME = 4` | stick 1 up held through a worn contact: up comes and goes by itself | first look: each sample sees it down or up by chance: the dead test's `HELD: STICK` in about half the rounds; the tests' sample ends at the first look that reads it up, so it is mostly not marked held, and up then acts by itself (menu up, flash). Test 4 shows up flickering |

The worn contacts' levels come from a random sequence that starts again
at every reset (F10, and F9 on an XL/XE): one file gives the same flicker
from every reset, as long as the program does the same.

### Two chips out

The scout's pairs of input chips (and ANTIC) out together, with bank 1
good: what each leaves the user. They are first looks: v0.16.28's dead
test may end in its loop with some of them (the diag's three-ways plan,
its Task 2c, makes every pair go on to the tests). Note what is shown,
spoken and beeped, and whether anything goes on. Run each on a 400/800
(random reads) and on an XL/XE at 64K ($FF reads).

| File | Sets | Left to see and hear | Left to press | Expect (v0.16.28, first look) |
|---|---|---|---|---|
| `pokey-pia-out.flt` | `FLAGS0 = $11` | the picture, the speaker | the console keys | `POKEY BAD: BEEPS ON THE SPEAKER` and the code on the speaker; POKEY out loops by itself (`POKEY OUT: NO KEYS, IT LOOPS BY ITSELF`); cartridge only (no disk: no SIO) |
| `pokey-gtia-out.flt` | `FLAGS0 = $81` | nothing | the sticks | black and silent; the MiSTer's menu works. Nothing for a user: the simulator checks its flow |
| `gtia-pia-out.flt` | `FLAGS0 = $90` | POKEY's sound | the keyboard | black; POKEY's words; on an XL/XE at 64K "P I A bad" at about 40 s (as `overvolt.flt` without its RAM and OS faults) |
| `antic-pokey-out.flt` | `FLAGS0 = $01`, `FLAGS1 = $01` | the speaker | the console keys, the sticks | black; the code on the console speaker; the POKEY-out loop |
| `antic-gtia-out.flt` | `FLAGS0 = $80`, `FLAGS1 = $01` | POKEY's sound | the keyboard, the sticks | black; POKEY's words or tones each round |
| `antic-pia-out.flt` | `FLAGS0 = $10`, `FLAGS1 = $01` | POKEY's sound, the speaker | the keyboard, the console keys | black; the words and the speaker; on an XL/XE at 64K "P I A bad" at about 40 s |

The single chips are `antic-out.flt`, `gtia-out.flt`, `pia-out.flt` and
the menu's "POKEY out".

### The extra banks and the MMU (v0.6)

Each is one menu pick as a file (`tb_fault_config` holds the two to each
other), for a machine with extra banks: RAM XL 128K or more,
"4MB(Axlon)", the Incognito. They need v0.6: an older core refuses them.
"What it does" is what the benches show; what a MiSTer showed of the same menu
picks is in [Seen on a MiSTer](#seen-on-a-mister).

| File | Sets | The menu's pick | What it does |
|---|---|---|---|
| `extra-bank-d3.flt` | `RAM_STUCK_AT = $10`, `RAM_STUCK0 = $08` | Bit stuck at 0, Exp One Bank, D3 | D3 reads 0 in the third extra bank (a 130XE's at port B $EB) and nowhere else |
| `extra-banks-d3.flt` | `RAM_STUCK_AT = $20`, `RAM_STUCK0 = $08` | Bit stuck at 0, Exp All Banks, D3 | D3 reads 0 in every extra bank; the main 64K is good |
| `weak-power.flt` | `FLAGS1 = $80` | Exp RAM Weak Power: On | v0.9. 1 in 2^18 reads of the added RAM has one wrong bit |
| `extra-banks-missing.flt` | `RAM_MISSING = $20` | Bank missing, Exp All Banks | no extra bank answers: the machine looks like one without the expansion |
| `bank-select-stuck.flt` | `MMU = $04` | Chip: Exp Bank Select Stuck | two banks are one |
| `bank-window-open.flt` | `MMU = $10` | Chip: Exp Bank Window Open | the CPU's window never shuts |
| `antic-bank-on.flt` | `MMU = $20` | Chip: Exp ANTIC Bank Stuck | ANTIC always in the bank (130XE, Compy sizes) |
| `os-stays-in.flt` | `MMU = $01` | Chip: OS stays in | the OS ROM can't be switched out |
| `basic-stays-in.flt` | `MMU = $02` | Chip: BASIC stays in | BASIC can't be switched out |
| `selftest-stays-in.flt` | `MMU = $80` | Chip: Self-test stays in | the self-test ROM stays at $5000-$57FF |

## Making your own faults file

`sim/flt.py` writes and reads faults files. It needs Python 3 and
nothing else. From the repository's folder:

```
python sim/flt.py make <out.flt> [NAME=value ...] [--raw offset=value ...]
python sim/flt.py show <file.flt>
python sim/flt.py --selftest
```

- **`make`** writes a file with the named fields set and every other
  field 0. A value is decimal or `0x` hex; a name may be written with or
  without `F_`. `CART_BYTE` and `RAM_FLAKY_START` take one number of up to
  3 and 2 bytes. It exits 0 when the file is written, and 2 when it
  refuses (it says why).
- **`show`** prints what the core would do with a file and the fields
  that aren't 0. It exits 0 for a good file, 1 for a file the core
  refuses, 2 for a file it can't read, and 3 for a file the core takes
  but `make` would not write ("not canonical", with the reason).
- **`--raw offset=value`** sets one byte of the finished file (offset
  0-47) with no check and no new checksum: it is how a wrong file is
  made on purpose (`bad-version.flt` is `--raw 4=3`).
- **The version:** `make` writes version 1 when no input field is set
  (every build of the core reads it) and version 2 when one is (only the
  builds from 2026-12-19 read it). v0.6's new bits (`MMU`, and 0x10 and
  0x20 in `RAM_MISSING` and `RAM_STUCK_AT`) made no new version: they sit
  in room the format had left, and an older core refuses a file that sets
  one, by its own list of bits.

### The fields

Every field's 0 is "no fault". A mask is a set of bits: bit 0 is D0 (or
bank 1), bit 3 is D3 (or bank 4), and so on.

| Field | Values | What it does |
|---|---|---|
| `FLAGS0` | bits | 0x01 POKEY out; 0x02 POKEY RANDOM+T1 dead; 0x04 POKEY timer 4 dead; 0x08 POKEY's serial out dead; 0x10 PIA out; 0x20 PIA DDRs read FF; 0x40 GTIA collisions dead; 0x80 GTIA not there |
| `FLAGS1` | bits | 0x01 ANTIC not there; 0x02 RDY held after a WSYNC write; 0x04 TRIG3 low (XL/XE); 0x08 PORTB bit 0 low (XL/XE); 0x10 the sound output dead; 0x20 the video output dead; 0x40 the cartridge byte at `CART_BYTE` varies; 0x80 the added RAM's supply weak ([Exp RAM Weak Power](#exp-ram-weak-power), v0.9) |
| `PIA_SEL` | 0x02, 0x03, 0x08, 0x0C, or one A0 value plus one A1 value | 0x02 A0 held at 0; 0x03 A0 held at 1; 0x08 A1 held at 0; 0x0C A1 held at 1 |
| `PIA_LATE` | 1-255 | seconds after a reset before A1 is held (needs A1 in `PIA_SEL`) |
| `VCOUNT` | 1, 2, 3 | 1 stuck at 0; 2 stuck at 200; 3 tops at 128 |
| `EMPTY` | 0-3 | empty reads: 0 like hardware, 1 last bus byte, 2 $FF, 3 random |
| `OS_OUT` | 0x02, 0x04, 0x08 | OS chip out, 400/800 only: 0x02 $D800, 0x04 $E000, 0x08 $F000 |
| `OS_FLAKY_AT` | bank mask, 0x01-0x0F | where the flaky OS bits are: 0x01 $C000-$CFFF, 0x02 $D800-$DFFF, 0x04 $E000-$EFFF, 0x08 $F000-$FFFF |
| `OS_FLAKY` | bit mask | the OS data bits that are flaky there |
| `OS_STUCK0`, `OS_STUCK1` | bit mask | data bits stuck at 0, at 1, on every OS ROM read |
| `CART_STUCK0`, `CART_STUCK1` | bit mask | the same on every cartridge read |
| `CART_OPEN` | bit mask | cartridge data lines open: those bits read as an empty read's |
| `CART_BYTE` | 0-0x7FFFFF | the image offset of the byte that varies (needs `FLAGS1` 0x40). Only offsets below 4 MiB (0x400000) can match |
| `BUS_STUCK0`, `BUS_STUCK1` | bit mask | data bits stuck on every read, whatever answers |
| `NOISE` | 1-15 | supply noise: on any read, one random bit flips with a chance of 1 in 2^n |
| `RAM_MISSING` | bank mask, 0x01-0x3F | RAM banks missing: 0x01 bank 1 ($0000-$3FFF) to 0x08 bank 4; from v0.6 0x10 the third extra bank, 0x20 every extra bank ([the extra banks](#the-extra-banks)) |
| `RAM_STUCK_AT` | bank mask, 0x01-0x3F | the banks the two RAM stuck masks apply to, the same six bits |
| `RAM_STUCK0`, `RAM_STUCK1` | bit mask | RAM data bits stuck at 0, at 1 |
| `RAM_FLAKY_AT` | bank mask, 0x01-0x0F | the banks with flaky RAM bits (the main four only) |
| `RAM_FLAKY` | bit mask | the RAM data bits that flip on a random half of the reads |
| `RAM_FLAKY_START` | 0-65535 | seconds after a reset before the RAM bits turn flaky; 0 at once |
| `STICK_HELD` | bit mask | version 2. The sticks' lines held (pressed): 0x01 stick 1 up, 0x02 down, 0x04 left, 0x08 right; 0x10-0x80 the same on stick 2 |
| `STICK_WORN` | bit mask | version 2. Those lines' contacts worn: each opens at random while pressed (a worn line alone shows only under a hand; with `STICK_HELD` it comes and goes by itself) |
| `WORN_TIME` | 0-7 | version 2. n: a worn contact's level lasts 2^n ms of machine time, 1 to 128 ms (needs `STICK_WORN`) |
| `GTIA_IN` | bits | version 2. 0x01 START held; 0x02 SELECT held; 0x04 OPTION held; 0x08 the console keys dead; 0x10 fire 1 held; 0x20 fire 2 held |
| `KEY_HELD` | 0x80 + KBCODE | version 2. The key with that KBCODE held: 0x80 is "on" (KBCODE 0 is L). SPACE $21, RETURN $0C, Y $2B, N $23, T $2D, F $38, R $28, S $3E, X $16, HELP $11 (XL/XE) |
| `KEY_KR2` | bits | version 2. 0x01 SHIFT held; 0x02 CONTROL held; 0x04 BREAK held; 0x08 the keyboard dead |
| `MMU` | bits | version 2, from v0.6. Port B's lines held where the MMU reads them, bit n the line PBn ([the MMU](#the-mmu)): 0x01 the OS stays in (PB0 at 1); 0x02 BASIC stays in (PB1 at 0); 0x04 a bank select stuck (PB2 at 1; an Axlon's and an Incognito's register bit 2); 0x10 the bank window open (PB4 at 0); 0x20 ANTIC in the bank (PB5 at 0); 0x80 the self-test stays in (PB7 at 0) |

The seconds are machine time, counted from each cold reset (on an XL/XE
F9 too); a second is 1.009 s on PAL. The full format, byte by byte, is in
[`faults-design.md`](faults-design.md), sections 16.2, 17.2 (version 2)
and 19 (v0.6).

### Examples

```
python sim/flt.py make nibble.flt RAM_STUCK_AT=0x01 RAM_STUCK0=0x0F
python sim/flt.py make warm-d2.flt RAM_FLAKY_AT=0x0F RAM_FLAKY=0x04 RAM_FLAKY_START=300
python sim/flt.py make gtia-pokey.flt FLAGS0=0x81
python sim/flt.py make a1-late.flt PIA_SEL=0x08 PIA_LATE=60
python sim/flt.py make noise.flt NOISE=8
python sim/flt.py make held-y.flt KEY_HELD=0xAB
python sim/flt.py make fire-and-right.flt GTIA_IN=0x10 STICK_HELD=0x08
python sim/flt.py make xe-chip.flt RAM_STUCK_AT=0x22 RAM_STUCK1=0x40
python sim/flt.py make xe-mmu.flt MMU=0x84
python sim/flt.py show nibble.flt
```

In order: a 4-bit-wide DRAM in bank 1 with its four bits stuck at 0 (a
600XL's 16Kx4 chip); RAM bit D2 turning flaky in every bank 5 minutes
after the reset; GTIA and POKEY both out; the PIA's A1 line letting go at
0 a minute after the reset; one flipped bit in about 256 reads; Y held;
stick 1 held right with its fire; D6 stuck at 1 in main bank 2 and in
every extra bank; a bank select stuck with the self-test staying in.

### The rules `make` keeps

The core takes any file whose header, checksum and bits are right, and
does what it says. `make` is stricter: it writes only files where every
field it sets does something. It refuses:

- a value with a bit outside its field (for example `PIA_SEL=0x10`);
- a field given twice;
- `PIA_SEL` with a half that holds nothing (0x01, 0x04, 0x05, or a held
  line with a stray bit in the other half);
- the bits of a group without its "where", or the "where" without bits:
  `RAM_STUCK0`/`RAM_STUCK1` without `RAM_STUCK_AT` (or the other way
  round), `RAM_FLAKY` without `RAM_FLAKY_AT`, `OS_FLAKY` without
  `OS_FLAKY_AT`;
- a value that nothing uses: `PIA_LATE` without A1 held in `PIA_SEL`,
  `CART_BYTE` without `FLAGS1` 0x40, `RAM_FLAKY_START` without
  `RAM_FLAKY_AT`. (`EMPTY` alone is allowed: it sets the bus model for
  whatever the menu picks.)
- one data bit stuck both at 0 and at 1 in the same pair (RAM, OS,
  cartridge or bus);
- `KEY_HELD` without its 0x80 (no key held); `WORN_TIME` without
  `STICK_WORN`; a key, SHIFT, CONTROL or BREAK held with the keyboard
  dead, or START, SELECT or OPTION held with the console keys dead (dead
  wins, so the held part does nothing);
- `MMU` 0x01 (PB0 held at 1) with `FLAGS1` 0x08 (PB0 held at 0): low
  wins.

Why it matters: in the core, any field set counts as a fault, and while
a fault is on the core's own empty reads follow the file's empty-reads
model and the menu's "Empty reads" line is ignored. A file that does
nothing visible could still change those. `show` marks such a hand-made
file "not canonical" (exit 3).

A cartridge offset past the end of the image is accepted but never
matches, so the byte never varies; offsets of 4 MiB or more can never
match.
