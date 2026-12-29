---------------------------------------------------------------------------
-- fault_inject.vhd: fault injection for the Atari800_Faults test core.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package fault_inject_pkg is
	-- READ_SOURCE: where the byte on the bus came from (address_decoder)
	constant SRC_OTHER : std_logic_vector(2 downto 0) := "000";
	constant SRC_RAM   : std_logic_vector(2 downto 0) := "001"; -- base 64K RAM
	constant SRC_OSROM : std_logic_vector(2 downto 0) := "010"; -- OS ROM, self-test included
	constant SRC_CART  : std_logic_vector(2 downto 0) := "011";
	constant SRC_EMPTY : std_logic_vector(2 downto 0) := "100"; -- the decoder's own empty read

	-----------------------------------------------------------------------
	-- The Faults page's two picks, as a 16-bit menu config (make_config):
	-- 15:11 chip, 10:9 RAM fault, 8:6 RAM bank, 5:3 data bit, 2:1 empty
	-- reads, 0 spare. menu_to_wide turns it into the fault vector.
	-- RAM bank: 0 (and 7) the four main banks, 1-4 one of them, 5 the third
	-- extra bank, 6 every extra bank (v0.6; the vector's bits 4, 5).
	-----------------------------------------------------------------------
	-- RAM fault, bits 10:9
	constant RAM_NONE    : natural := 0;
	constant RAM_STUCK0  : natural := 1;
	constant RAM_STUCK1  : natural := 2;
	constant RAM_MISSING : natural := 3;

	-- empty reads, bits 2:1, and the fault vector's F_EMPTY
	constant EMPTY_LIKE_HW  : natural := 0;
	constant EMPTY_LAST_BUS : natural := 1;
	constant EMPTY_FF       : natural := 2;
	constant EMPTY_RANDOM   : natural := 3;

	-- chip fault, bits 15:11, in the OSD list's order; all 32 codes used since v0.6
	constant CHIP_NONE : natural := 0;
	constant CHIP_OS_D800_OUT : natural := 1;
	constant CHIP_OS_E000_OUT : natural := 2;
	constant CHIP_OS_F000_OUT : natural := 3;
	constant CHIP_OS_C000_FLAKY : natural := 4;
	constant CHIP_OS_D800_FLAKY : natural := 5;
	constant CHIP_OS_E000_FLAKY : natural := 6;
	constant CHIP_OS_F000_FLAKY : natural := 7;
	constant CHIP_POKEY_OUT : natural := 8;
	constant CHIP_POKEY_RANDOM_T1 : natural := 9;
	constant CHIP_POKEY_T4 : natural := 10;
	constant CHIP_PIA_DDR_FF : natural := 11;
	constant CHIP_PIA_OUT : natural := 12;
	constant CHIP_PIA_A0_0 : natural := 13;
	constant CHIP_PIA_A0_1 : natural := 14;
	constant CHIP_PIA_A1_0 : natural := 15;
	constant CHIP_PIA_A1_1 : natural := 16;
	constant CHIP_GTIA_COLL : natural := 17;
	constant CHIP_VCOUNT_0 : natural := 18;
	constant CHIP_VCOUNT_200 : natural := 19;
	constant CHIP_VCOUNT_TOP128 : natural := 20;
	constant CHIP_CART_BYTE : natural := 21;
	constant CHIP_PIA_A1_0_LATE : natural := 22;
	constant CHIP_PIA_A1_1_LATE : natural := 23;
	constant CHIP_ANTIC_OUT : natural := 24;   -- B_ANTIC_OUT (N14), on the menu since the scout's part 1
	constant CHIP_GTIA_OUT : natural := 25;    -- B_GTIA_OUT (N6)
	-- v0.6, the MMU's six: each one bit of F_MMU, a port B line held where the MMU reads it
	constant CHIP_BANK_SEL : natural := 26;    -- PB2 at 1: two banks are one
	constant CHIP_BANK_OPEN : natural := 27;   -- PB4 at 0: the CPU's bank window never shuts
	constant CHIP_ANTIC_BANK : natural := 28;  -- PB5 at 0: ANTIC always in the bank (where it has a line of its own)
	constant CHIP_OS_IN : natural := 29;       -- PB0 at 1: the OS ROM stays in
	constant CHIP_BASIC_IN : natural := 30;    -- PB1 at 0: BASIC stays in
	constant CHIP_SELFTEST_IN : natural := 31; -- PB7 at 0: the self-test ROM stays in

	-- the menu's "Cart byte varies": bank 21 $BEFF, padding that selfchk CRC-checks (diag 0.16's 8 Mbit .car)
	constant CART_BYTE : natural := 16#2BEFF#;

	-- 32-bit Galois LFSR, x^32 + x^22 + x^2 + x + 1, shifting right
	constant LFSR_SEED : std_logic_vector(31 downto 0) := x"ACE1F00D";
	constant LFSR_MASK : std_logic_vector(31 downto 0) := x"80200003";

	-----------------------------------------------------------------------
	-- The fault vector: 40 bytes, one independent field per fault, all 0 =
	-- no fault. Byte idx sits at bits 8*idx+7 downto 8*idx. It is also the
	-- body of a faults file (.flt), byte for byte: body byte idx is file
	-- offset 8 + idx.
	--
	-- A .flt is 48 bytes, little-endian: "A8FL", the version (1 or 2), the
	-- body length (40), the 16-bit sum of the 40 body bytes; then the body,
	-- these 40 bytes. Version 1 has only bytes 0-27; its 28-39 must be 0.
	-- Version 2 (the fault scout's part 1, 2026-12-19) adds the inputs,
	-- bytes 28-32 and 34; 35-39 stay reserved (0) for part 2. v0.6 uses the
	-- room version 2 left, with no new version: byte 33 (the MMU) and bits
	-- 5:4 of bytes 20 and 21 (the extra banks), v0.9 bit 7 of byte 1 (the
	-- weak supply); an older core refuses such a file by its own masks. A bit outside a byte's "may set" mask
	-- (byte_mask) refuses the whole file.
	--
	-- idx, may set, meaning ("value only": the byte alone is no fault):
	--   0  F_FLAGS0           FF  the B_ flags below, bits 0-7
	--   1  F_FLAGS1           FF  the B_ flags below, bits 0-7
	--   2  F_PIA_SEL          0F  bits 1:0 the PIA's A0, bits 3:2 its A1:
	--                             "10" held at 0, "11" held at 1, "0x" free
	--   3  F_PIA_LATE         FF  seconds after a reset before A1 is held;
	--                             0 = at once. Value only
	--   4  F_VCOUNT           03  1 stuck at 0; 2 stuck at 200; 3 tops at 128
	--   5  F_EMPTY            03  empty reads, EMPTY_x. Value only
	--   6  F_OS_OUT           0E  OS chip out, 400/800 only: bit 1 $D800,
	--                             2 $E000, 3 $F000
	--   7  F_OS_FLAKY_AT      0F  flaky in: bit 0 $C000-$CFFF, 1 $D800-$DFFF,
	--                             2 $E000-$EFFF, 3 $F000-$FFFF
	--   8  F_OS_FLAKY         FF  the data bits that are flaky there
	--   9  F_OS_STUCK0        FF  data bits stuck at 0 on every OS ROM read
	--  10  F_OS_STUCK1        FF  ... stuck at 1
	--  11  F_CART_STUCK0      FF  the same on every cartridge read
	--  12  F_CART_STUCK1      FF
	--  13  F_CART_OPEN        FF  data lines open on cartridge reads
	--  14  F_CART_BYTE  FF FF 7F  3 bytes: the image offset of the byte that
	--                             varies, with B_CART_BYTE. Value only
	--  17  F_BUS_STUCK0       FF  data bits stuck on every read
	--  18  F_BUS_STUCK1       FF
	--  19  F_NOISE            0F  n: one bit flips on a read with chance 2^-n
	--  20  F_RAM_MISSING      3F  banks missing: bit 0 $0000-$3FFF to bit 3
	--                             $C000-$FFFF of the main 64K; bit 4 the
	--                             third extra 16K bank (SDRAM bank 6: a
	--                             130XE's at port B $EB, an Axlon card's
	--                             or an Incognito's bank 2), bit 5 every
	--                             extra bank (SDRAM bank 4 up)
	--  21  F_RAM_STUCK_AT     3F  the banks the two stuck masks apply to
	--  22  F_RAM_STUCK0       FF  data bits stuck at 0
	--  23  F_RAM_STUCK1       FF  data bits stuck at 1
	--  24  F_RAM_FLAKY_AT     0F  the banks with flaky bits
	--  25  F_RAM_FLAKY        FF  the flaky data bits
	--  26  F_RAM_FLAKY_START  FF FF  2 bytes: seconds after a reset before
	--                             they turn flaky. Value only
	-- version 2, the inputs, each with its chip answering (the chip's own
	-- page and logic untouched: only the lines into it):
	--  28  F_STICK_HELD       FF  PORTA's lines held low (pressed): bit 0-3
	--                             stick 1 up, down, left, right, bit 4-7
	--                             stick 2 (PA0-PA7, PIA pins 2-9)
	--  29  F_STICK_WORN       FF  those lines' contacts worn: each opens
	--                             ('1', let go) at random while pressed
	--  30  F_GTIA_IN          3F  the B_ bits below: START, SELECT, OPTION
	--                             held; the console keys dead; fire 1, 2 held
	--  31  F_KEY_HELD         BF  bit 7 on, bits 5:0 the key's KBCODE: held
	--  32  F_KEY_KR2          0F  the B_ bits below: SHIFT, CONTROL, BREAK
	--                             held; the keyboard dead
	--  33  F_MMU              B7  port B's lines held where the MMU reads
	--                             them, bit n the line PBn: 0 (the OS ROM
	--                             stays in) and 2 (a bank select) at 1; 1
	--                             (BASIC stays in), 4 (the CPU's bank
	--                             window open), 5 (ANTIC in the bank) and
	--                             7 (the self-test stays in) at 0. Bit 2
	--                             also holds bit 2 of an Axlon card's and
	--                             an Incognito's bank register; on an
	--                             Incognito in its XL/XE map all six hold
	--                             the board's own copy of the pins
	--  34  F_WORN_TIME        07  n: a worn contact's level lasts 2^n ms of
	--                             machine time (1-128 ms). Value only
	--  35-39                  00  reserved (part 2)
	-----------------------------------------------------------------------
	subtype fault_vec is std_logic_vector(319 downto 0);

	constant F_FLAGS0 : natural := 0;
	constant F_FLAGS1 : natural := 1;
	constant F_PIA_SEL : natural := 2;
	constant F_PIA_LATE : natural := 3;
	constant F_VCOUNT : natural := 4;
	constant F_EMPTY : natural := 5;
	constant F_OS_OUT : natural := 6;
	constant F_OS_FLAKY_AT : natural := 7;
	constant F_OS_FLAKY : natural := 8;
	constant F_OS_STUCK0 : natural := 9;
	constant F_OS_STUCK1 : natural := 10;
	constant F_CART_STUCK0 : natural := 11;
	constant F_CART_STUCK1 : natural := 12;
	constant F_CART_OPEN : natural := 13;
	constant F_CART_BYTE : natural := 14;
	constant F_BUS_STUCK0 : natural := 17;
	constant F_BUS_STUCK1 : natural := 18;
	constant F_NOISE : natural := 19;
	constant F_RAM_MISSING : natural := 20;
	constant F_RAM_STUCK_AT : natural := 21;
	constant F_RAM_STUCK0 : natural := 22;
	constant F_RAM_STUCK1 : natural := 23;
	constant F_RAM_FLAKY_AT : natural := 24;
	constant F_RAM_FLAKY : natural := 25;
	constant F_RAM_FLAKY_START : natural := 26;
	constant F_STICK_HELD : natural := 28;
	constant F_STICK_WORN : natural := 29;
	constant F_GTIA_IN : natural := 30;
	constant F_KEY_HELD : natural := 31;
	constant F_KEY_KR2 : natural := 32;
	constant F_MMU : natural := 33;
	constant F_WORN_TIME : natural := 34;

	-- F_FLAGS0's bits
	constant B_POKEY_OUT : natural := 0;
	constant B_POKEY_RANDOM_T1 : natural := 1;
	constant B_POKEY_T4 : natural := 2;
	constant B_SEROUT_DEAD : natural := 3;
	constant B_PIA_OUT : natural := 4;
	constant B_PIA_DDR_FF : natural := 5;
	constant B_GTIA_COLL : natural := 6;
	constant B_GTIA_OUT : natural := 7;
	-- F_FLAGS1's bits
	constant B_ANTIC_OUT : natural := 0;
	constant B_RDY_HELD : natural := 1;
	constant B_TRIG3_LOW : natural := 2;
	constant B_PB0_LOW : natural := 3;
	constant B_AUDIO_MUTE : natural := 4;
	constant B_VIDEO_OFF : natural := 5;
	constant B_CART_BYTE : natural := 6;
	constant B_WEAK_POWER : natural := 7;   -- the added RAM's supply sags: now and then a read of it has one wrong bit
	-- F_GTIA_IN's bits: CONSOL_IN 0-2 (GTIA pins 12-14, S0-S2) and TRIG0-1 (pins 8, 9, T0-T1)
	constant B_START_HELD : natural := 0;
	constant B_SELECT_HELD : natural := 1;
	constant B_OPTION_HELD : natural := 2;
	constant B_CONSOL_DEAD : natural := 3;
	constant B_TRIG0_HELD : natural := 4;
	constant B_TRIG1_HELD : natural := 5;
	-- F_KEY_HELD's on bit (bits 5:0 the KBCODE: $00 is L, so 0 alone can't mean "none")
	constant B_KEY_ON : natural := 7;
	-- F_KEY_KR2's bits: POKEY's KR2 (pin 16) low at their scan group, and the dead keyboard
	constant B_SHIFT_HELD : natural := 0;
	constant B_CONTROL_HELD : natural := 1;
	constant B_BREAK_HELD : natural := 2;
	constant B_KBD_DEAD : natural := 3;
	-- F_MMU's bits held at 1 (PB0, PB2); its other four (PB1, PB4, PB5, PB7: x"B2") are held at 0
	constant MMU_SET : std_logic_vector(7 downto 0) := x"05";

	constant FLT_MAGIC    : std_logic_vector(31 downto 0) := x"4C463841";  -- "A8FL", first byte in bits 7:0
	constant FLT_VERSION  : natural := 2;   -- the newest this core reads; it reads 1 too
	constant FLT_V1_BYTES : natural := 28;  -- a version-1 file's field bytes; its 28-39 must be 0
	constant FLT_BODY_LEN : natural := 40;
	constant FLT_FILE_LEN : natural := 48;

	-- the menu config from its fields: 15:11 chip, 10:9 ram, 8:6 bank, 5:3 dbit, 2:1 empty, 0 spare ('0')
	function make_config(chip, ram, bank, dbit, empty : natural) return std_logic_vector; -- 15 downto 0
	-- LFSR_SEED if s = 0, else s advanced 8 steps
	function lfsr_next(s : std_logic_vector(31 downto 0)) return std_logic_vector;

	-- byte idx of v
	function fbyte(v : fault_vec; idx : natural) return std_logic_vector;         -- 7 downto 0
	-- v with byte idx = val (for testbenches)
	function with_byte(v : fault_vec; idx, val : natural) return fault_vec;
	-- the bits a version-2 .flt body byte 0..39 may set; x"00" for the reserved 35..39
	function byte_mask(idx : natural) return std_logic_vector;                    -- 7 downto 0
	-- a byte is set, other than a "value only" one
	function any_fault(v : fault_vec) return boolean;
	-- the Faults page's picks as a fault vector
	function menu_to_wide(cfg : std_logic_vector(15 downto 0)) return fault_vec;
	-- the faults file's vector and the menu's, together
	function merge_faults(file_v, menu_v : fault_vec) return fault_vec;
end fault_inject_pkg;

-- Every function here that may be synthesised (byte_mask, any_fault,
-- menu_to_wide, merge_faults) is written as equality and range compares
-- that set single bits or copy bytes, never as a case that returns
-- constants or an indexed table of them: Quartus's automatic ROM
-- recognition looks for those, and block RAM is full (rulings FR4, PB2).
package body fault_inject_pkg is
	function to_sl(b : boolean) return std_logic is
	begin
		if b then
			return '1';
		else
			return '0';
		end if;
	end to_sl;

	function make_config(chip, ram, bank, dbit, empty : natural) return std_logic_vector is
		variable c : std_logic_vector(15 downto 0);
	begin
		assert chip < 32 and ram < 4 and bank < 8 and dbit < 8 and empty < 4
			report "make_config: a field is out of range" severity failure;
		c(15 downto 11) := std_logic_vector(to_unsigned(chip, 5));
		c(10 downto 9)  := std_logic_vector(to_unsigned(ram, 2));
		c(8 downto 6)   := std_logic_vector(to_unsigned(bank, 3));
		c(5 downto 3)   := std_logic_vector(to_unsigned(dbit, 3));
		c(2 downto 1)   := std_logic_vector(to_unsigned(empty, 2));
		c(0)            := '0';
		return c;
	end make_config;

	function lfsr_next(s : std_logic_vector(31 downto 0)) return std_logic_vector is
		variable r : std_logic_vector(31 downto 0);
	begin
		if s = x"00000000" then
			r := LFSR_SEED;
		else
			r := s;
			for i in 1 to 8 loop
				if r(0) = '1' then
					r := ('0' & r(31 downto 1)) xor LFSR_MASK;
				else
					r := '0' & r(31 downto 1);
				end if;
			end loop;
		end if;
		return r;
	end lfsr_next;

	function fbyte(v : fault_vec; idx : natural) return std_logic_vector is
	begin
		return v(8 * idx + 7 downto 8 * idx);
	end fbyte;

	-- v with byte idx = b
	function put(v : fault_vec; idx : natural; b : std_logic_vector(7 downto 0)) return fault_vec is
		variable r : fault_vec;
	begin
		r := v;
		r(8 * idx + 7 downto 8 * idx) := b;
		return r;
	end put;

	function with_byte(v : fault_vec; idx, val : natural) return fault_vec is
	begin
		assert idx < 40 and val < 256
			report "with_byte: the index or the value is out of range" severity failure;
		return put(v, idx, std_logic_vector(to_unsigned(val, 8)));
	end with_byte;

	-- bit by bit: bits 1:0 of every field byte but F_OS_OUT's bit 0; bit 2
	-- unless the byte is a 2-bit one; bit 3 unless it is a 2- or 3-bit one
	-- or F_MMU; bits 5:4 unless it is a 2-, 3- or 4-bit one or F_OS_OUT; bit
	-- 6 unless, besides, it is a 6-bit one (F_GTIA_IN, F_RAM_MISSING,
	-- F_RAM_STUCK_AT), F_KEY_HELD or F_MMU; bit 7 unless, besides, it is
	-- the cartridge offset's top byte or a 6-bit one. The
	-- reserved bytes are no field
	function byte_mask(idx : natural) return std_logic_vector is
		variable field, two, three, four, os_out, six, seven, mmu : boolean;
		variable m : std_logic_vector(7 downto 0);
	begin
		field  := idx <= F_WORN_TIME;
		two    := idx = F_VCOUNT or idx = F_EMPTY;
		three  := idx = F_WORN_TIME;
		four   := idx = F_PIA_SEL or idx = F_OS_FLAKY_AT or idx = F_NOISE or idx = F_RAM_FLAKY_AT or idx = F_KEY_KR2;
		os_out := idx = F_OS_OUT;
		six    := idx = F_GTIA_IN or idx = F_RAM_MISSING or idx = F_RAM_STUCK_AT;
		seven  := idx = F_CART_BYTE + 2;
		mmu    := idx = F_MMU;
		m(0) := to_sl(field and not os_out);
		m(1) := to_sl(field);
		m(2) := to_sl(field and not two);
		m(3) := to_sl(field and not two and not three and not mmu);
		m(4) := to_sl(field and not two and not three and not four and not os_out);
		m(5) := to_sl(field and not two and not three and not four and not os_out);
		m(6) := to_sl(field and not two and not three and not four and not os_out and not six and not (idx = F_KEY_HELD) and not mmu);
		m(7) := to_sl(field and not two and not three and not four and not os_out and not six and not seven);
		return m;
	end byte_mask;

	function any_fault(v : fault_vec) return boolean is
		variable hit : boolean := false;
	begin
		for i in 0 to 39 loop
			if not (i = F_PIA_LATE or i = F_EMPTY or (i >= F_CART_BYTE and i <= F_CART_BYTE + 2)
			        or i = F_RAM_FLAKY_START or i = F_RAM_FLAKY_START + 1 or i = F_WORN_TIME) then
				if v(8 * i + 7 downto 8 * i) /= x"00" then
					hit := true;
				end if;
			end if;
		end loop;
		return hit;
	end any_fault;

	function menu_to_wide(cfg : std_logic_vector(15 downto 0)) return fault_vec is
		variable v     : fault_vec := (others => '0');
		variable chip  : natural range 0 to 31;
		variable ram   : natural range 0 to 3;
		variable bank  : natural range 0 to 7;
		variable dbit  : std_logic_vector(7 downto 0) := (others => '0');
		variable banks : std_logic_vector(5 downto 0);
		variable late  : boolean;
	begin
		chip := to_integer(unsigned(cfg(15 downto 11)));
		ram  := to_integer(unsigned(cfg(10 downto 9)));
		bank := to_integer(unsigned(cfg(8 downto 6)));
		dbit(to_integer(unsigned(cfg(5 downto 3)))) := '1';
		for k in 0 to 3 loop
			-- the bank field: 1-4 is bank k + 1, 0 and 7 are all four
			banks(k) := to_sl(bank = k + 1 or bank = 0 or bank = 7);
		end loop;
		banks(4) := to_sl(bank = 5);   -- the third extra bank
		banks(5) := to_sl(bank = 6);   -- every extra bank

		-- the RAM slot
		if ram = RAM_STUCK0 or ram = RAM_STUCK1 then
			v(8 * F_RAM_STUCK_AT + 5 downto 8 * F_RAM_STUCK_AT) := banks;
		end if;
		if ram = RAM_STUCK0 then
			v(8 * F_RAM_STUCK0 + 7 downto 8 * F_RAM_STUCK0) := dbit;
		end if;
		if ram = RAM_STUCK1 then
			v(8 * F_RAM_STUCK1 + 7 downto 8 * F_RAM_STUCK1) := dbit;
		end if;
		if ram = RAM_MISSING then
			v(8 * F_RAM_MISSING + 5 downto 8 * F_RAM_MISSING) := banks;
		end if;

		-- the chip slot (0: nothing)
		for k in 1 to 3 loop
			v(8 * F_OS_OUT + k) := to_sl(chip = CHIP_OS_D800_OUT + k - 1);
		end loop;
		for k in 0 to 3 loop
			v(8 * F_OS_FLAKY_AT + k) := to_sl(chip = CHIP_OS_C000_FLAKY + k);
		end loop;
		if chip >= CHIP_OS_C000_FLAKY and chip <= CHIP_OS_F000_FLAKY then
			v(8 * F_OS_FLAKY + 7 downto 8 * F_OS_FLAKY) := dbit;
		end if;
		v(8 * F_FLAGS0 + B_POKEY_OUT)       := to_sl(chip = CHIP_POKEY_OUT);
		v(8 * F_FLAGS0 + B_POKEY_RANDOM_T1) := to_sl(chip = CHIP_POKEY_RANDOM_T1);
		v(8 * F_FLAGS0 + B_POKEY_T4)        := to_sl(chip = CHIP_POKEY_T4);
		v(8 * F_FLAGS0 + B_PIA_DDR_FF)      := to_sl(chip = CHIP_PIA_DDR_FF);
		v(8 * F_FLAGS0 + B_PIA_OUT)         := to_sl(chip = CHIP_PIA_OUT);
		v(8 * F_FLAGS0 + B_GTIA_COLL)       := to_sl(chip = CHIP_GTIA_COLL);
		v(8 * F_FLAGS1 + B_ANTIC_OUT)       := to_sl(chip = CHIP_ANTIC_OUT);
		v(8 * F_FLAGS0 + B_GTIA_OUT)        := to_sl(chip = CHIP_GTIA_OUT);
		late := chip = CHIP_PIA_A1_0_LATE or chip = CHIP_PIA_A1_1_LATE;
		v(8 * F_PIA_SEL + 1) := to_sl(chip = CHIP_PIA_A0_0 or chip = CHIP_PIA_A0_1);            -- A0 held
		v(8 * F_PIA_SEL + 0) := to_sl(chip = CHIP_PIA_A0_1);                                    -- at 1
		v(8 * F_PIA_SEL + 3) := to_sl(chip = CHIP_PIA_A1_0 or chip = CHIP_PIA_A1_1 or late);    -- A1 held
		v(8 * F_PIA_SEL + 2) := to_sl(chip = CHIP_PIA_A1_1 or chip = CHIP_PIA_A1_1_LATE);       -- at 1
		if late then
			v(8 * F_PIA_LATE + 7 downto 8 * F_PIA_LATE) := std_logic_vector(to_unsigned(30, 8));  -- "from 30 s"
		end if;
		v(8 * F_VCOUNT + 0) := to_sl(chip = CHIP_VCOUNT_0 or chip = CHIP_VCOUNT_TOP128);        -- 1, 2, 3
		v(8 * F_VCOUNT + 1) := to_sl(chip = CHIP_VCOUNT_200 or chip = CHIP_VCOUNT_TOP128);
		v(8 * F_MMU + 2) := to_sl(chip = CHIP_BANK_SEL);       -- F_MMU's bit n: PBn
		v(8 * F_MMU + 4) := to_sl(chip = CHIP_BANK_OPEN);
		v(8 * F_MMU + 5) := to_sl(chip = CHIP_ANTIC_BANK);
		v(8 * F_MMU + 0) := to_sl(chip = CHIP_OS_IN);
		v(8 * F_MMU + 1) := to_sl(chip = CHIP_BASIC_IN);
		v(8 * F_MMU + 7) := to_sl(chip = CHIP_SELFTEST_IN);
		v(8 * F_FLAGS1 + B_CART_BYTE) := to_sl(chip = CHIP_CART_BYTE);
		if chip = CHIP_CART_BYTE then
			v(8 * F_CART_BYTE + 23 downto 8 * F_CART_BYTE) := std_logic_vector(to_unsigned(CART_BYTE, 24));
		end if;

		-- empty reads
		v(8 * F_EMPTY + 1 downto 8 * F_EMPTY) := cfg(2 downto 1);
		return v;
	end menu_to_wide;

	-- Decision 4 of the Part B plan, with rulings PB19 to PB21:
	--   ORed: both flag bytes, F_OS_OUT, the OS, cartridge and bus stuck
	--     masks, F_CART_OPEN, F_RAM_MISSING, F_RAM_FLAKY_AT, F_RAM_FLAKY,
	--     F_MMU (v0.6: each bit its own line).
	--   A group is one fault, so it is never mixed (PB20): the RAM stuck
	--     group (F_RAM_STUCK_AT, _STUCK0, _STUCK1) is the file's if the
	--     file's F_RAM_STUCK_AT is not 0, else the menu's; the OS flaky
	--     group (F_OS_FLAKY_AT, F_OS_FLAKY) likewise by F_OS_FLAKY_AT.
	--   The menu's if it is not 0, else the file's: F_VCOUNT, and each
	--     2-bit half of F_PIA_SEL. F_PIA_LATE goes with the A1 half.
	--   F_CART_BYTE: the file's if the file has B_CART_BYTE, else the
	--     menu's.
	--   The file's: F_NOISE, F_RAM_FLAKY_START, which no menu pick sets.
	--     So are the inputs (bytes 28-32, 34): ORed with the menu's zeros.
	--   F_EMPTY: the file's if the file has any byte set, else the menu's
	--     (PB21).
	-- fault_config also joins the page's two Chip lines with it, "Chip2" as
	-- file_v and "Chip" as menu_v: a rule changed here changes theirs too.
	function merge_faults(file_v, menu_v : fault_vec) return fault_vec is
		constant NONE : fault_vec := (others => '0');
		variable r   : fault_vec;
		variable sel : std_logic_vector(7 downto 0);
	begin
		r := file_v or menu_v;

		if fbyte(file_v, F_RAM_STUCK_AT) /= x"00" then
			r := put(r, F_RAM_STUCK_AT, fbyte(file_v, F_RAM_STUCK_AT));
			r := put(r, F_RAM_STUCK0, fbyte(file_v, F_RAM_STUCK0));
			r := put(r, F_RAM_STUCK1, fbyte(file_v, F_RAM_STUCK1));
		else
			r := put(r, F_RAM_STUCK_AT, fbyte(menu_v, F_RAM_STUCK_AT));
			r := put(r, F_RAM_STUCK0, fbyte(menu_v, F_RAM_STUCK0));
			r := put(r, F_RAM_STUCK1, fbyte(menu_v, F_RAM_STUCK1));
		end if;
		if fbyte(file_v, F_OS_FLAKY_AT) /= x"00" then
			r := put(r, F_OS_FLAKY_AT, fbyte(file_v, F_OS_FLAKY_AT));
			r := put(r, F_OS_FLAKY, fbyte(file_v, F_OS_FLAKY));
		else
			r := put(r, F_OS_FLAKY_AT, fbyte(menu_v, F_OS_FLAKY_AT));
			r := put(r, F_OS_FLAKY, fbyte(menu_v, F_OS_FLAKY));
		end if;

		if fbyte(menu_v, F_VCOUNT) /= x"00" then
			r := put(r, F_VCOUNT, fbyte(menu_v, F_VCOUNT));
		else
			r := put(r, F_VCOUNT, fbyte(file_v, F_VCOUNT));
		end if;

		sel := fbyte(file_v, F_PIA_SEL);
		if menu_v(8 * F_PIA_SEL + 1 downto 8 * F_PIA_SEL) /= "00" then
			sel(1 downto 0) := menu_v(8 * F_PIA_SEL + 1 downto 8 * F_PIA_SEL);
		end if;
		if menu_v(8 * F_PIA_SEL + 3 downto 8 * F_PIA_SEL + 2) /= "00" then
			sel(3 downto 2) := menu_v(8 * F_PIA_SEL + 3 downto 8 * F_PIA_SEL + 2);
			r := put(r, F_PIA_LATE, fbyte(menu_v, F_PIA_LATE));
		else
			r := put(r, F_PIA_LATE, fbyte(file_v, F_PIA_LATE));
		end if;
		r := put(r, F_PIA_SEL, sel);

		if file_v(8 * F_FLAGS1 + B_CART_BYTE) = '1' then
			r(8 * F_CART_BYTE + 23 downto 8 * F_CART_BYTE) := file_v(8 * F_CART_BYTE + 23 downto 8 * F_CART_BYTE);
		else
			r(8 * F_CART_BYTE + 23 downto 8 * F_CART_BYTE) := menu_v(8 * F_CART_BYTE + 23 downto 8 * F_CART_BYTE);
		end if;

		r := put(r, F_NOISE, fbyte(file_v, F_NOISE));
		r := put(r, F_RAM_FLAKY_START, fbyte(file_v, F_RAM_FLAKY_START));
		r := put(r, F_RAM_FLAKY_START + 1, fbyte(file_v, F_RAM_FLAKY_START + 1));

		if file_v /= NONE then
			r := put(r, F_EMPTY, fbyte(file_v, F_EMPTY));
		else
			r := put(r, F_EMPTY, fbyte(menu_v, F_EMPTY));
		end if;
		return r;
	end merge_faults;
end fault_inject_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fault_inject_pkg.all;

entity fault_inject is
generic (CYCLES_PER_SECOND : natural := 1789772;      -- ENABLE_179 pulses in a second (1.7897725 MHz)
         CYCLES_PER_MS     : natural := 1790);        -- ... in a millisecond (1.0001 ms on NTSC)
port (
	CLK, RESET_N   : in  std_logic;
	FAULTS         : in  fault_vec;                     -- the fault vector; all 0: no fault
	ATARI800MODE   : in  std_logic;                     -- 1: 400/800
	ADDR           : in  std_logic_vector(15 downto 0); -- PBI_ADDR_INT (the decoder's addr_next)
	READ_SOURCE    : in  std_logic_vector(2 downto 0);  -- SRC_x
	READ_XRAM      : in  std_logic_vector(1 downto 0);  -- with SRC_OTHER: 0 the byte is an extra bank's, 1 the third one's; "10" with SRC_RAM: a memory board's
	CART_OFFSET    : in  std_logic_vector(22 downto 0); -- SDRAM_ADDR on a cartridge read
	DATA_IN        : in  std_logic_vector(7 downto 0);  -- MEMORY_DATA(7 downto 0)
	DATA_OUT       : out std_logic_vector(7 downto 0);  -- to the CPU, ANTIC and GTIA
	CPU_READY      : in  std_logic;                     -- MEMORY_READY_CPU
	ANTIC_READY    : in  std_logic;                     -- MEMORY_READY_ANTIC
	ENABLE_179     : in  std_logic;                     -- ANTIC_ENABLE_179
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
	PB_STUCK       : out std_logic_vector(7 downto 0);  -- F_MMU, registered: to the decoder's own bank registers
	COLOUR_IN      : in  std_logic_vector(7 downto 0);  -- GTIA's colour
	COLOUR_OUT     : out std_logic_vector(7 downto 0);
	SPEAKER_IN     : in  std_logic;                     -- GTIA_SOUND, the console speaker: '0' at rest
	SPEAKER_OUT    : out std_logic;
	SEROUT_IN      : in  std_logic;                     -- POKEY's serial out: '1' idle
	SEROUT_OUT     : out std_logic;
	KBD_SCAN       : in  std_logic_vector(5 downto 0);  -- POKEY's KEYBOARD_SCAN (K0-K5 inverted): the key it scans
	KBD_IN         : in  std_logic_vector(1 downto 0);  -- KEYBOARD_RESPONSE into POKEY: 0 KR1, 1 KR2; '0' pressed
	KBD_OUT        : out std_logic_vector(1 downto 0);
	STICK_IN       : in  std_logic_vector(7 downto 0);  -- PORTA_IN into the PIA: PA0-PA7; '0' pressed
	STICK_OUT      : out std_logic_vector(7 downto 0);
	CONSOL_IN      : in  std_logic_vector(3 downto 0);  -- CONSOL_IN into GTIA: 0 START, 1 SELECT, 2 OPTION; '1' pressed
	CONSOL_OUT     : out std_logic_vector(3 downto 0);
	TRIG_IN        : in  std_logic_vector(3 downto 0);  -- GTIA_TRIG_MERGED into GTIA: TRIG0-3; '0' pressed
	TRIG_OUT       : out std_logic_vector(3 downto 0)
);
end fault_inject;

-- Registers and logic only: no RAM or ROM is inferred (block RAM is full).
-- FAULTS is copied into flag and mask registers, field by field, with at
-- most an equality compare on the way, never a case on a field: Quartus's
-- automatic ROM recognition looks for a case that sets constants.
--
-- This block acts on every field of the vector but B_AUDIO_MUTE, which
-- fault_config acts on. Every byte but a "value only" one makes any_fault
-- true, and that puts the core's own empty reads on F_EMPTY's model
-- (ruling PB16): so does a flag that changes only an output here
-- (B_SEROUT_DEAD, B_VIDEO_OFF, B_PB0_LOW, B_RDY_HELD, F_MMU), and so does
-- B_AUDIO_MUTE.
--
-- The extra banks (v0.6). The decoder tags a byte of an extra 16K bank
-- (SDRAM bank 4 up: an XL/XE size's by port B, an Axlon card's, the
-- Incognito's 1 MB) on READ_XRAM, beside READ_SOURCE's "other": bit 0, and
-- bit 1 for SDRAM bank 6, the third of them, the one bank every size has
-- (a 130XE's four are 4-7). F_RAM_MISSING's and F_RAM_STUCK_AT's bit 4
-- name that bank, bit 5 all of them, and the read then takes steps 1 and 4
-- below as a main bank's does. Where another source's byte lies over the
-- window (the self-test at $5000) the tag is not "other", and no bank's.
-- The flaky group stays the main banks'.
--
-- The weak supply (v0.9). B_WEAK_POWER is a model of what a board that
-- overloads the machine's +5 V does to a program, not of the rail: a read
-- of the added RAM (an extra bank's byte, and "10", a 400/800's RAM above
-- the first 16K, which there is a board's) has one bit wrong, any of the
-- eight, once in 2^18 reads. A test reads a 16K bank in 0.2 to 0.3 s, so
-- some 3 to 5 million reads a minute: 12 to 20 wrong bytes, at places
-- that never come back. The OS's start reads that RAM a few thousand
-- times at most (its size, a screen's clear), so the machine starts.
-- Writes are never touched: the cell is right and the next read shows it.
--
-- The MMU (v0.6). F_MMU's bit n holds port B's line n on PORTB_OUT, the
-- MMU's copy alone (the PIA and the CPU's readback keep the true pin):
-- bits 0 and 2 at 1, bits 1, 4, 5, 7 at 0. B_PB0_LOW beats bit 0. The
-- registered byte also goes out as PB_STUCK: an Axlon card's and the
-- Incognito's bank registers are the decoder's, not port B.
--
-- Time is the seconds counter: ENABLE_179 pulses (machine cycles, whatever
-- the CPU's speed) divided by CYCLES_PER_SECOND, in 16 bits that stop at
-- 65535; 0 while RESET_N is low. F_PIA_LATE and F_RAM_FLAKY_START are
-- compared with it. The worn sticks' ms count runs on the same pulses
-- (CYCLES_PER_MS).
--
-- The LFSR's bits, kept apart so the faults stay independent: a random
-- byte is 7:0, a flaky bit inverts when bit 8 is 1, the noise's bit number
-- is 11:9 and its draw is 30:16; the weak supply's bit number is 11:9 too
-- and its draw 29:12. The worn sticks have an LFSR of their own
-- (worn_lfsr), reset to LFSR_SEED with RESET_N and stepped once a draw in
-- machine time, so a worn stick's run repeats from every reset. Its ms
-- count runs free, as the seconds counter does, and never loads from
-- FAULTS: with FAULTS = 0 the whole of it has no fanout and is swept. (A
-- countdown loaded from the field folded to a constant in the Atari800
-- revision and left Quartus 25.1 an adder with no fanout: internal error
-- in opt_arm_carry, 2026-12-19.)
--
-- The inputs (.flt version 2) are taps on the lines into the chips, the
-- chips themselves untouched and answering: KR1/KR2 into POKEY (a key,
-- SHIFT, CONTROL, BREAK held; the keyboard dead), port A into the PIA (a
-- stick's line held low, or worn: open at random), CONSOL_IN and TRIG
-- into GTIA (START, SELECT, OPTION held or dead; fire 1, 2 held). Each is
-- one gate on registered flags but the held key's 6-bit compare with
-- POKEY's own registered scan.
--
-- The order, where several fields act on one read:
--   1. the whole byte: an empty read (a missing RAM bank, an OS chip out,
--      POKEY, PIA, GTIA or ANTIC out, the core's own empty read while any
--      fault is on) replaces it; otherwise a register's own fault does
--      (RANDOM, a PIA DDR, the collisions, VCOUNT, TRIG3, the cartridge
--      byte). So "GTIA not there" beats the collisions and TRIG3, and
--      "ANTIC not there" beats VCOUNT
--   2. the inversions: the flaky OS and RAM bits, the weak supply, the noise
--   3. the cartridge's open lines, which take the empty value's bits
--   4. the stuck masks of the read's source (RAM, OS ROM, cartridge)
--   5. the bus's stuck masks, on every read
-- So a stuck line holds even on an empty read. Within a pair of stuck
-- masks, a bit in both reads 1 ("at 1" wins); the bus's pair, being last,
-- beats a source's.
--
-- The data path, bit by bit:
--   DATA_OUT(i) = (DATA_IN(i) and keep(i) and not (top(i) and DATA_IN(7))) xor flip(i)
-- keep and flip encode the bit's action: pass ('1', '0'), invert ('1', '1'),
-- or a value v ('0', v). top is VCOUNT's "smaller of DATA_IN and $80" on
-- bits 6-0. keep, flip and top come from ADDR, READ_SOURCE, CART_OFFSET,
-- the registered flags and masks, the LFSR and the last-bus register, in
-- parallel with the decoder's mux: the five steps above are worked out on
-- keep and flip, so as written DATA_IN meets one LUT of at most 5 inputs.
-- (Quartus may pack some of keep's own terms in beside DATA_IN; a keep
-- attribute would stop that, but would also stop FAULTS = 0 folding the
-- block away in the Atari800 revision.) With FAULTS = 0, keep = $FF, flip
-- = $00 and top = 0, so DATA_OUT = DATA_IN, and every tap output equals
-- its input.
--
-- "Not there" for a chip (POKEY, the PIA, GTIA, ANTIC): its page's reads
-- are empty reads and its write enable is held off, so the chip keeps its
-- reset state. For ANTIC that state is DMACTL = 0 and NMIEN = 0 (no DMA,
-- no NMI) and WSYNC clear (antic.vhdl: antic_ready <= not(wsync_reg));
-- for GTIA it is CONSOL's outputs at '1', which is the speaker at rest:
-- GTIA_SOUND = not CONSOL_OUT(3) = '0'. The picture goes at GTIA's
-- colour output; sync is untouched.
--
-- The output taps are one gate each, on a registered flag: an input meets
-- one LUT of at most 4 inputs (RDY's: RDY_IN, the WSYNC register, two
-- flags). RDY is '1' to let the CPU run (cpu.vhd: not_rdy <= not(rdy) and
-- not(we)); B_RDY_HELD takes it to '0' from the clock after a WSYNC write
-- (ANTIC's write enable with ADDR(3:0) = $A, the page's mirrors included)
-- until a reset. The real ANTIC lowers RDY a cycle later; a CPU that never
-- runs again can't tell.
architecture vhdl of fault_inject is
	function to_sl(b : boolean) return std_logic is
	begin
		if b then
			return '1';
		else
			return '0';
		end if;
	end to_sl;

	-- randomness (spec 7): 8 steps per clock, never reset, reloaded if all zero
	signal lfsr : std_logic_vector(31 downto 0) := LFSR_SEED;

	-- the block's own copy of the decoder's last_bus_reg, kept from the faulted bus
	signal last_bus : std_logic_vector(7 downto 0) := (others => '0');

	-- FAULTS in registers, one clock behind it. Base RAM and empty reads:
	signal ram_miss_r   : std_logic_vector(5 downto 0) := (others => '0'); -- F_RAM_MISSING: bit k, ADDR(15:14) = k; 4 the third extra bank, 5 all
	signal ram_stuck_r  : std_logic_vector(5 downto 0) := (others => '0'); -- F_RAM_STUCK_AT, the same
	signal ram_clr_r    : std_logic_vector(7 downto 0) := (others => '0'); -- F_RAM_STUCK0: the data bits stuck at 0
	signal ram_set_r    : std_logic_vector(7 downto 0) := (others => '0'); -- F_RAM_STUCK1: the data bits stuck at 1
	signal ram_flaky_r  : std_logic_vector(3 downto 0) := (others => '0'); -- F_RAM_FLAKY_AT, bit k as above
	signal ram_fbits_r  : std_logic_vector(7 downto 0) := (others => '0'); -- F_RAM_FLAKY: the flaky data bits
	signal ram_warm_r   : std_logic := '0'; -- the seconds counter >= F_RAM_FLAKY_START
	signal on_r         : std_logic := '0'; -- any_fault(FAULTS)
	signal empty_last_r : std_logic := '0'; -- empty value: last bus byte
	signal empty_rand_r : std_logic := '0'; -- empty value: random
	signal empty_hw_r   : std_logic := '0'; -- empty value: like hardware
	-- the OS ROM
	signal os_out_r    : std_logic_vector(3 downto 1) := (others => '0'); -- F_OS_OUT: 1 $D800, 2 $E000, 3 $F000
	signal os_flaky_r  : std_logic_vector(3 downto 0) := (others => '0'); -- F_OS_FLAKY_AT: 0 $C000, 1 $D800, 2 $E000, 3 $F000
	signal os_bits_r   : std_logic_vector(7 downto 0) := (others => '0'); -- F_OS_FLAKY: the flaky data bits
	signal os_clr_r    : std_logic_vector(7 downto 0) := (others => '0'); -- F_OS_STUCK0
	signal os_set_r    : std_logic_vector(7 downto 0) := (others => '0'); -- F_OS_STUCK1
	-- the cartridge
	signal cart_r      : std_logic := '0'; -- B_CART_BYTE
	signal cart_off_r  : std_logic_vector(22 downto 0) := (others => '0'); -- F_CART_BYTE: the byte's image offset
	signal cart_clr_r  : std_logic_vector(7 downto 0) := (others => '0'); -- F_CART_STUCK0
	signal cart_set_r  : std_logic_vector(7 downto 0) := (others => '0'); -- F_CART_STUCK1
	signal cart_open_r : std_logic_vector(7 downto 0) := (others => '0'); -- F_CART_OPEN
	-- every read
	signal bus_clr_r   : std_logic_vector(7 downto 0) := (others => '0'); -- F_BUS_STUCK0
	signal bus_set_r   : std_logic_vector(7 downto 0) := (others => '0'); -- F_BUS_STUCK1
	signal weak_r      : std_logic := '0'; -- B_WEAK_POWER
	signal noise_r     : std_logic_vector(14 downto 0) := (others => '0'); -- F_NOISE = n: bit k is n > k, the draw's bits that count
	-- the chips
	signal pokey_out_r : std_logic := '0'; -- B_POKEY_OUT
	signal pokey_t1_r  : std_logic := '0'; -- B_POKEY_RANDOM_T1
	signal pokey_t4_r  : std_logic := '0'; -- B_POKEY_T4
	signal pia_ddr_r   : std_logic := '0'; -- B_PIA_DDR_FF
	signal pia_out_r   : std_logic := '0'; -- B_PIA_OUT
	signal pia_a0_r    : std_logic := '0'; -- F_PIA_SEL bit 1: PIA A0 forced
	signal pia_a0_lv_r : std_logic := '0'; -- F_PIA_SEL bit 0: to this level
	signal pia_a1_r    : std_logic := '0'; -- F_PIA_SEL bit 3, and the seconds counter >= F_PIA_LATE: PIA A1 forced
	signal pia_a1_lv_r : std_logic := '0'; -- F_PIA_SEL bit 2: to this level
	signal gtia_r      : std_logic := '0'; -- B_GTIA_COLL
	signal vc_zero_r   : std_logic := '0'; -- F_VCOUNT 1
	signal vc_200_r    : std_logic := '0'; -- F_VCOUNT 2
	signal vc_top_r    : std_logic := '0'; -- F_VCOUNT 3
	signal trig3_r     : std_logic := '0'; -- B_TRIG3_LOW
	signal gtia_out_r  : std_logic := '0'; -- B_GTIA_OUT
	signal antic_out_r : std_logic := '0'; -- B_ANTIC_OUT
	signal serout_r    : std_logic := '0'; -- B_SEROUT_DEAD
	signal pb0_r       : std_logic := '0'; -- B_PB0_LOW
	signal mmu_r       : std_logic_vector(7 downto 0) := (others => '0'); -- F_MMU: bit n holds PBn
	signal blank_r     : std_logic := '0'; -- B_VIDEO_OFF, B_GTIA_OUT or B_ANTIC_OUT: no colour
	signal rdy_held_r  : std_logic := '0'; -- B_RDY_HELD
	-- the inputs (.flt version 2)
	signal key_on_r    : std_logic := '0';                                -- B_KEY_ON
	signal key_scan_r  : std_logic_vector(5 downto 0) := (others => '0'); -- not F_KEY_HELD(5:0): the scan that finds the key
	signal kr2_r       : std_logic_vector(2 downto 0) := (others => '0'); -- F_KEY_KR2 2:0: BREAK, CONTROL, SHIFT held
	signal kbd_dead_r  : std_logic := '0';                                -- B_KBD_DEAD
	signal con_held_r  : std_logic_vector(2 downto 0) := (others => '0'); -- F_GTIA_IN 2:0: OPTION, SELECT, START held
	signal con_dead_r  : std_logic := '0';                                -- B_CONSOL_DEAD
	signal trig_held_r : std_logic_vector(1 downto 0) := (others => '0'); -- F_GTIA_IN 5:4: TRIG1, TRIG0 held
	signal stick_held_r : std_logic_vector(7 downto 0) := (others => '0'); -- F_STICK_HELD: PA7-PA0 held low
	signal stick_worn_r : std_logic_vector(7 downto 0) := (others => '0'); -- F_STICK_WORN: PA7-PA0's contacts worn
	signal worn_m_r    : std_logic_vector(6 downto 0) := (others => '0'); -- F_WORN_TIME = n: bit k is n > k, the ms count's bits that must be 0 for a draw

	-- B_RDY_HELD: a WSYNC write has come since the reset
	signal rdy_stop : std_logic := '0';

	-- seconds since RESET_N rose: sec_div counts ENABLE_179 pulses to a second
	signal sec_div : natural range 0 to CYCLES_PER_SECOND - 1 := 0;
	signal sec     : unsigned(15 downto 0) := (others => '0');

	-- F_STICK_WORN: each line's level, worn_lfsr(7:0), drawn anew every
	-- 2^F_WORN_TIME ms of machine time; the LFSR is its own and starts at
	-- LFSR_SEED at each reset, so a run repeats (the read path's runs free)
	signal ms_div    : natural range 0 to CYCLES_PER_MS - 1 := 0;
	signal ms_cnt    : unsigned(6 downto 0) := (others => '0');  -- ms since the reset, wrapping at 128
	signal worn_lfsr : std_logic_vector(31 downto 0) := LFSR_SEED;

	-- B_PIA_DDR_FF: the block's copies of PACTL bit 2 and PBCTL bit 2
	signal pactl2 : std_logic := '0';
	signal pbctl2 : std_logic := '0';

	-- per access
	signal is_ram, is_os, is_cart, is_empty : std_logic;
	signal is_x      : std_logic; -- an extra bank's byte
	signal os_rng    : std_logic_vector(3 downto 0); -- ADDR in $C000-$CFFF, $D800-$DFFF, $E000-$EFFF, $F000-$FFFF
	signal page_d0, page_d2, page_d3, page_d4 : std_logic;
	signal irqen_wr  : std_logic; -- ADDR is POKEY's IRQEN, $D2xE
	signal vc_hit    : std_logic; -- ADDR is VCOUNT, $D4xB
	signal miss_hit  : std_logic; -- a RAM read in a missing bank
	signal stuck_hit : std_logic; -- a RAM read in a bank with stuck bits
	signal use_empty : std_logic; -- the byte is the empty value
	signal use_const : std_logic; -- the byte is const_val
	signal cart_hit  : std_logic; -- a cartridge read of the byte at F_CART_BYTE
	signal gtia_hit  : std_logic;
	signal trig3_hit : std_logic; -- ADDR is TRIG3, $D0x3 with ADDR(4) = '1', on an XL/XE
	signal flaky_hit : std_logic; -- an OS ROM read in the flaky range, with LFSR(8) = '1'
	signal warm_hit  : std_logic; -- a base RAM read in a flaky bank once it is warm, with LFSR(8) = '1'
	signal noise_hit : std_logic; -- the noise's draw is all 0
	signal weak_hit  : std_logic; -- the added RAM's byte, and the weak supply's draw is all 0
	signal top_hit   : std_logic;
	signal inv       : std_logic_vector(7 downto 0); -- the bits the flaky groups and the noise invert
	signal open_m    : std_logic_vector(7 downto 0); -- the cartridge's open lines, on a cartridge read
	signal clr_m     : std_logic_vector(7 downto 0); -- the read's source's bits stuck at 0
	signal set_m     : std_logic_vector(7 downto 0); -- ... at 1
	signal empty_val : std_logic_vector(7 downto 0);
	signal const_val : std_logic_vector(7 downto 0);
	signal keep      : std_logic_vector(7 downto 0);
	signal flip      : std_logic_vector(7 downto 0);
	signal top       : std_logic_vector(7 downto 0);
	signal data_out_int : std_logic_vector(7 downto 0);
begin
	process(CLK)
	begin
		if rising_edge(CLK) then
			lfsr <= lfsr_next(lfsr);
		end if;
	end process;

	process(CLK)
		variable empty : std_logic_vector(1 downto 0);
		variable vc    : std_logic_vector(1 downto 0);
	begin
		if rising_edge(CLK) then
			-- base RAM
			ram_miss_r  <= FAULTS(8 * F_RAM_MISSING + 5 downto 8 * F_RAM_MISSING);
			ram_stuck_r <= FAULTS(8 * F_RAM_STUCK_AT + 5 downto 8 * F_RAM_STUCK_AT);
			ram_clr_r   <= FAULTS(8 * F_RAM_STUCK0 + 7 downto 8 * F_RAM_STUCK0);
			ram_set_r   <= FAULTS(8 * F_RAM_STUCK1 + 7 downto 8 * F_RAM_STUCK1);
			ram_flaky_r <= FAULTS(8 * F_RAM_FLAKY_AT + 3 downto 8 * F_RAM_FLAKY_AT);
			ram_fbits_r <= FAULTS(8 * F_RAM_FLAKY + 7 downto 8 * F_RAM_FLAKY);
			ram_warm_r  <= to_sl(sec >= unsigned(FAULTS(8 * F_RAM_FLAKY_START + 15 downto 8 * F_RAM_FLAKY_START)));

			-- some fault is on: the core's own empty reads follow F_EMPTY
			on_r <= to_sl(any_fault(FAULTS));

			empty := FAULTS(8 * F_EMPTY + 1 downto 8 * F_EMPTY);
			empty_hw_r   <= to_sl(unsigned(empty) = EMPTY_LIKE_HW);
			empty_last_r <= to_sl(unsigned(empty) = EMPTY_LAST_BUS);
			empty_rand_r <= to_sl(unsigned(empty) = EMPTY_RANDOM);    -- none of the three: EMPTY_FF

			-- the OS ROM
			os_out_r   <= FAULTS(8 * F_OS_OUT + 3 downto 8 * F_OS_OUT + 1);
			os_flaky_r <= FAULTS(8 * F_OS_FLAKY_AT + 3 downto 8 * F_OS_FLAKY_AT);
			os_bits_r  <= FAULTS(8 * F_OS_FLAKY + 7 downto 8 * F_OS_FLAKY);
			os_clr_r   <= FAULTS(8 * F_OS_STUCK0 + 7 downto 8 * F_OS_STUCK0);
			os_set_r   <= FAULTS(8 * F_OS_STUCK1 + 7 downto 8 * F_OS_STUCK1);

			-- the cartridge
			cart_r      <= FAULTS(8 * F_FLAGS1 + B_CART_BYTE);
			weak_r      <= FAULTS(8 * F_FLAGS1 + B_WEAK_POWER);
			cart_off_r  <= FAULTS(8 * F_CART_BYTE + 22 downto 8 * F_CART_BYTE);
			cart_clr_r  <= FAULTS(8 * F_CART_STUCK0 + 7 downto 8 * F_CART_STUCK0);
			cart_set_r  <= FAULTS(8 * F_CART_STUCK1 + 7 downto 8 * F_CART_STUCK1);
			cart_open_r <= FAULTS(8 * F_CART_OPEN + 7 downto 8 * F_CART_OPEN);

			-- every read
			bus_clr_r <= FAULTS(8 * F_BUS_STUCK0 + 7 downto 8 * F_BUS_STUCK0);
			bus_set_r <= FAULTS(8 * F_BUS_STUCK1 + 7 downto 8 * F_BUS_STUCK1);
			for k in 0 to 14 loop
				noise_r(k) <= to_sl(unsigned(FAULTS(8 * F_NOISE + 3 downto 8 * F_NOISE)) > k);
			end loop;

			-- the chips
			pokey_out_r <= FAULTS(8 * F_FLAGS0 + B_POKEY_OUT);
			pokey_t1_r  <= FAULTS(8 * F_FLAGS0 + B_POKEY_RANDOM_T1);
			pokey_t4_r  <= FAULTS(8 * F_FLAGS0 + B_POKEY_T4);
			pia_ddr_r   <= FAULTS(8 * F_FLAGS0 + B_PIA_DDR_FF);
			pia_out_r   <= FAULTS(8 * F_FLAGS0 + B_PIA_OUT);
			gtia_r      <= FAULTS(8 * F_FLAGS0 + B_GTIA_COLL);
			trig3_r     <= FAULTS(8 * F_FLAGS1 + B_TRIG3_LOW);
			gtia_out_r  <= FAULTS(8 * F_FLAGS0 + B_GTIA_OUT);
			antic_out_r <= FAULTS(8 * F_FLAGS1 + B_ANTIC_OUT);
			serout_r    <= FAULTS(8 * F_FLAGS0 + B_SEROUT_DEAD);
			pb0_r       <= FAULTS(8 * F_FLAGS1 + B_PB0_LOW);
			mmu_r       <= FAULTS(8 * F_MMU + 7 downto 8 * F_MMU);
			blank_r     <= FAULTS(8 * F_FLAGS1 + B_VIDEO_OFF) or FAULTS(8 * F_FLAGS0 + B_GTIA_OUT)
			               or FAULTS(8 * F_FLAGS1 + B_ANTIC_OUT);
			rdy_held_r  <= FAULTS(8 * F_FLAGS1 + B_RDY_HELD);
			pia_a0_r    <= FAULTS(8 * F_PIA_SEL + 1);
			pia_a0_lv_r <= FAULTS(8 * F_PIA_SEL + 0);
			-- A1: once F_PIA_LATE seconds have gone since the reset (0: at once)
			pia_a1_r    <= FAULTS(8 * F_PIA_SEL + 3)
			               and to_sl(sec >= unsigned(FAULTS(8 * F_PIA_LATE + 7 downto 8 * F_PIA_LATE)));
			pia_a1_lv_r <= FAULTS(8 * F_PIA_SEL + 2);
			vc := FAULTS(8 * F_VCOUNT + 1 downto 8 * F_VCOUNT);
			vc_zero_r   <= to_sl(vc = "01");
			vc_200_r    <= to_sl(vc = "10");
			vc_top_r    <= to_sl(vc = "11");

			-- the inputs
			key_on_r     <= FAULTS(8 * F_KEY_HELD + B_KEY_ON);
			key_scan_r   <= not FAULTS(8 * F_KEY_HELD + 5 downto 8 * F_KEY_HELD);
			kr2_r        <= FAULTS(8 * F_KEY_KR2 + B_BREAK_HELD downto 8 * F_KEY_KR2 + B_SHIFT_HELD);
			kbd_dead_r   <= FAULTS(8 * F_KEY_KR2 + B_KBD_DEAD);
			con_held_r   <= FAULTS(8 * F_GTIA_IN + B_OPTION_HELD downto 8 * F_GTIA_IN + B_START_HELD);
			con_dead_r   <= FAULTS(8 * F_GTIA_IN + B_CONSOL_DEAD);
			trig_held_r  <= FAULTS(8 * F_GTIA_IN + B_TRIG1_HELD downto 8 * F_GTIA_IN + B_TRIG0_HELD);
			stick_held_r <= FAULTS(8 * F_STICK_HELD + 7 downto 8 * F_STICK_HELD);
			stick_worn_r <= FAULTS(8 * F_STICK_WORN + 7 downto 8 * F_STICK_WORN);
			for k in 0 to 6 loop
				worn_m_r(k) <= to_sl(unsigned(FAULTS(8 * F_WORN_TIME + 2 downto 8 * F_WORN_TIME)) > k);
			end loop;
		end if;
	end process;

	-- the seconds counter: machine cycles (ENABLE_179), whatever the CPU's
	-- speed. It stops at 65535 (18.2 hours), and the divider with it.
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			sec_div <= 0;
			sec <= (others => '0');
		elsif rising_edge(CLK) then
			if ENABLE_179 = '1' and sec /= x"FFFF" then
				if sec_div = CYCLES_PER_SECOND - 1 then
					sec_div <= 0;
					sec <= sec + 1;
				else
					sec_div <= sec_div + 1;
				end if;
			end if;
		end if;
	end process;

	-- F_STICK_WORN: a draw at each ms of ENABLE_179 pulses (machine time at
	-- any CPU speed) whose count has its low F_WORN_TIME bits 0: every 2^n
	-- ms, the first 1 ms after the reset
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			ms_div <= 0;
			ms_cnt <= (others => '0');
			worn_lfsr <= LFSR_SEED;
		elsif rising_edge(CLK) then
			if ENABLE_179 = '1' then
				if ms_div = CYCLES_PER_MS - 1 then
					ms_div <= 0;
					ms_cnt <= ms_cnt + 1;
					if (std_logic_vector(ms_cnt) and worn_m_r) = "0000000" then
						worn_lfsr <= lfsr_next(worn_lfsr);
					end if;
				else
					ms_div <= ms_div + 1;
				end if;
			end if;
		end if;
	end process;

	-- B_PIA_DDR_FF: PACTL ($D302) and PBCTL ($D303) bit 2 as written; 0 from reset, as in the PIA
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			pactl2 <= '0';
			pbctl2 <= '0';
		elsif rising_edge(CLK) then
			if PIA_WR_IN = '1' and ADDR(1 downto 0) = "10" then
				pactl2 <= WRITE_DATA(2);
			end if;
			if PIA_WR_IN = '1' and ADDR(1 downto 0) = "11" then
				pbctl2 <= WRITE_DATA(2);
			end if;
		end if;
	end process;

	-- B_RDY_HELD: set by a WSYNC write ($D4xA) while the flag is on, cleared
	-- only by a reset. (With FAULTS = 0 it is never set.)
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			rdy_stop <= '0';
		elsif rising_edge(CLK) then
			if rdy_held_r = '1' and ANTIC_WR_IN = '1' and ADDR(3 downto 0) = x"A" then
				rdy_stop <= '1';
			end if;
		end if;
	end process;

	-- what an empty read gives (spec 5.4)
	empty_val <= last_bus when empty_last_r = '1' else
	             lfsr(7 downto 0) when empty_rand_r = '1' or (empty_hw_r = '1' and ATARI800MODE = '1') else
	             x"FF";

	-- the access
	is_ram   <= to_sl(READ_SOURCE = SRC_RAM);
	is_os    <= to_sl(READ_SOURCE = SRC_OSROM);
	is_cart  <= to_sl(READ_SOURCE = SRC_CART);
	is_empty <= to_sl(READ_SOURCE = SRC_EMPTY);
	is_x     <= READ_XRAM(0) and to_sl(READ_SOURCE = SRC_OTHER);
	os_rng(0) <= to_sl(ADDR(15 downto 12) = x"C");
	os_rng(1) <= to_sl(ADDR(15 downto 11) = "11011");
	os_rng(2) <= to_sl(ADDR(15 downto 12) = x"E");
	os_rng(3) <= to_sl(ADDR(15 downto 12) = x"F");
	page_d0   <= to_sl(ADDR(15 downto 8) = x"D0");
	page_d2   <= to_sl(ADDR(15 downto 8) = x"D2");
	page_d3   <= to_sl(ADDR(15 downto 8) = x"D3");
	page_d4   <= to_sl(ADDR(15 downto 8) = x"D4");
	irqen_wr  <= page_d2 and to_sl(ADDR(3 downto 0) = x"E");
	vc_hit    <= page_d4 and to_sl(ADDR(3 downto 0) = x"B");

	-- RAM reads in a bank of each mask: the main 64K's by the address, an extra bank's by the decoder's tag
	miss_hit  <= (is_ram and ram_miss_r(to_integer(unsigned(ADDR(15 downto 14)))))
	          or (is_x and (ram_miss_r(5) or (ram_miss_r(4) and READ_XRAM(1))));
	stuck_hit <= (is_ram and ram_stuck_r(to_integer(unsigned(ADDR(15 downto 14)))))
	          or (is_x and (ram_stuck_r(5) or (ram_stuck_r(4) and READ_XRAM(1))));

	-- an empty read: a missing RAM bank, an OS chip out on a 400/800,
	-- POKEY, PIA, GTIA or ANTIC out, or the core's own empty read while
	-- any fault is on
	use_empty <= miss_hit
	          or (is_empty and on_r)
	          or (is_os and ATARI800MODE and to_sl((os_out_r and os_rng(3 downto 1)) /= "000"))
	          or (pokey_out_r and page_d2)
	          or (pia_out_r and page_d3)
	          or (gtia_out_r and page_d0)
	          or (antic_out_r and page_d4);

	cart_hit <= cart_r and is_cart and to_sl(CART_OFFSET = cart_off_r);

	-- a byte of its own: RANDOM $FF (B_POKEY_RANDOM_T1), a PIA DDR $FF
	-- while its control bit 2 is 0 (B_PIA_DDR_FF), VCOUNT $00 or $C8
	-- (F_VCOUNT 1, 2), the cartridge byte at F_CART_BYTE (B_CART_BYTE)
	use_const <= (pokey_t1_r and page_d2 and to_sl(ADDR(3 downto 0) = x"A"))
	          or (pia_ddr_r and page_d3 and ((to_sl(ADDR(1 downto 0) = "00") and not pactl2)
	                                      or (to_sl(ADDR(1 downto 0) = "01") and not pbctl2)))
	          or ((vc_zero_r or vc_200_r) and vc_hit)
	          or cart_hit;
	-- by the read, not by the flag alone: a file may set several of these
	const_val <= lfsr(7 downto 0) when cart_hit = '1' else
	             x"C8" when (vc_200_r and vc_hit) = '1' else
	             x"00" when (vc_zero_r and vc_hit) = '1' else
	             x"FF";

	gtia_hit  <= gtia_r and page_d0 and not ADDR(4);                               -- B_GTIA_COLL
	trig3_hit <= trig3_r and not ATARI800MODE and page_d0 and to_sl(ADDR(4 downto 0) = "10011"); -- B_TRIG3_LOW
	top_hit   <= vc_top_r and vc_hit;                                              -- F_VCOUNT 3

	-- the inversions: the OS flaky group; the RAM flaky group, once warm
	-- (F_RAM_FLAKY_START); the noise, one bit on one read in 2^n
	flaky_hit <= is_os and lfsr(8) and to_sl((os_flaky_r and os_rng) /= "0000");
	warm_hit  <= is_ram and lfsr(8) and ram_warm_r and ram_flaky_r(to_integer(unsigned(ADDR(15 downto 14))));
	weak_hit  <= weak_r and (is_x or (is_ram and READ_XRAM(1))) and to_sl(lfsr(29 downto 12) = "000000000000000000");
	noise_hit <= noise_r(0) and to_sl((lfsr(30 downto 16) and noise_r) = "000000000000000");
	gen_inv : for i in 0 to 7 generate
		inv(i) <= (flaky_hit and os_bits_r(i)) xor (warm_hit and ram_fbits_r(i))
		          xor ((noise_hit or weak_hit) and to_sl(unsigned(lfsr(11 downto 9)) = i));
	end generate;

	-- the masks of the read's source
	open_m <= cart_open_r when is_cart = '1' else x"00";
	clr_m  <= ram_clr_r when stuck_hit = '1' else
	          os_clr_r when is_os = '1' else
	          cart_clr_r when is_cart = '1' else
	          x"00";
	set_m  <= ram_set_r when stuck_hit = '1' else
	          os_set_r when is_os = '1' else
	          cart_set_r when is_cart = '1' else
	          x"00";

	-- each bit's action, in the order of the header's five steps
	process(use_empty, use_const, empty_val, const_val, gtia_hit, trig3_hit, inv, open_m, clr_m, set_m,
	        bus_clr_r, bus_set_r)
		variable k, f : std_logic_vector(7 downto 0);
	begin
		-- 1. the whole byte
		if use_empty = '1' then
			k := x"00";
			f := empty_val;
		elsif use_const = '1' then
			k := x"00";
			f := const_val;
		else
			k := x"FF";
			f := x"00";
			if gtia_hit = '1' then
				k(3 downto 0) := "0000";                 -- DATA_IN and $F0
			end if;
			if trig3_hit = '1' then
				k(0) := '0';                             -- DATA_IN and $FE
			end if;
		end if;
		-- 2. the inversions
		f := f xor inv;
		-- 3. the open lines: the empty value's bits
		k := k and not open_m;
		f := (f and not open_m) or (empty_val and open_m);
		-- 4. the source's stuck bits: '0', and the level; "at 1" wins
		k := k and not (clr_m or set_m);
		f := (f and not clr_m) or set_m;
		-- 5. the bus's stuck bits, the same way
		k := k and not (bus_clr_r or bus_set_r);
		f := (f and not bus_clr_r) or bus_set_r;
		keep <= k;
		flip <= f;
	end process;
	top <= (7 => '0', others => top_hit);

	gen_bit : for i in 0 to 7 generate
		data_out_int(i) <= (DATA_IN(i) and keep(i) and not (top(i) and DATA_IN(7))) xor flip(i);
	end generate;
	DATA_OUT <= data_out_int;

	-- last bus byte: a CPU write's byte, else what the CPU or ANTIC read
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			last_bus <= (others => '0');
		elsif rising_edge(CLK) then
			if CPU_READY = '1' and CPU_WRITE_N = '0' then
				last_bus <= WRITE_DATA;
			elsif CPU_READY = '1' or ANTIC_READY = '1' then
				last_bus <= data_out_int;
			end if;
		end if;
	end process;

	-- the taps on the way into POKEY and the PIA
	POKEY_WR_OUT <= POKEY_WR_IN and not pokey_out_r;                         -- B_POKEY_OUT
	POKEY_DATA_OUT(7 downto 3) <= WRITE_DATA(7 downto 3);
	POKEY_DATA_OUT(2) <= WRITE_DATA(2) and not (pokey_t4_r and irqen_wr);    -- B_POKEY_T4: IRQEN bit 2
	POKEY_DATA_OUT(1) <= WRITE_DATA(1);
	POKEY_DATA_OUT(0) <= WRITE_DATA(0) and not (pokey_t1_r and irqen_wr);    -- B_POKEY_RANDOM_T1: IRQEN bit 0
	PIA_RD_OUT <= PIA_RD_IN and not pia_out_r;                               -- B_PIA_OUT
	PIA_WR_OUT <= PIA_WR_IN and not pia_out_r;
	PIA_ADDR_OUT(0) <= pia_a0_lv_r when pia_a0_r = '1' else ADDR(0);         -- F_PIA_SEL 1:0
	PIA_ADDR_OUT(1) <= pia_a1_lv_r when pia_a1_r = '1' else ADDR(1);         -- F_PIA_SEL 3:2
	-- the taps on the way into GTIA and ANTIC, and on their outputs
	GTIA_WR_OUT  <= GTIA_WR_IN and not gtia_out_r;                           -- B_GTIA_OUT
	ANTIC_WR_OUT <= ANTIC_WR_IN and not antic_out_r;                         -- B_ANTIC_OUT
	SPEAKER_OUT  <= SPEAKER_IN and not gtia_out_r;                           -- B_GTIA_OUT: '0', the speaker at rest
	gen_colour : for i in 0 to 7 generate
		COLOUR_OUT(i) <= COLOUR_IN(i) and not blank_r;                       -- B_VIDEO_OFF, B_GTIA_OUT, B_ANTIC_OUT
	end generate;
	-- B_RDY_HELD: '0' once a WSYNC write has come. B_ANTIC_OUT: '1' always,
	-- B_RDY_HELD or not: an ANTIC that is not there never holds RDY
	RDY_OUT <= (RDY_IN and not (rdy_stop and rdy_held_r)) or antic_out_r;

	-- the taps on the PIA's port B to the MMU, and on POKEY's serial out
	PORTB_OUT <= (PORTB_IN or (mmu_r and MMU_SET)) and not (mmu_r and not MMU_SET)   -- F_MMU: PBn held, 0 and 2 at 1
	             and not ("0000000" & pb0_r);                                -- B_PB0_LOW: the OS ROM out; beats F_MMU's bit 0
	PB_STUCK <= mmu_r;
	SEROUT_OUT <= SEROUT_IN or serout_r;                                     -- B_SEROUT_DEAD: '1', the line idle

	-- The inputs, each on its way into its chip, the chip answering. The
	-- keyboard: POKEY drives the matrix scan (K0-K5, pins 23-18, inverted
	-- on KBD_SCAN) and a key answers on KR1 (pin 25) '0' when not KBD_SCAN
	-- is its KBCODE; SHIFT, CONTROL, BREAK answer on KR2 (pin 16) in scan
	-- groups "10", "11", "00" (KBD_SCAN(5:4); ps2_to_atari800.vhdl's own
	-- rule, which POKEY's scanner latches). Dead (the keyboard's cable out):
	-- KR1 and KR2 never low, whatever is held.
	KBD_OUT(0) <= (KBD_IN(0) and not (key_on_r and to_sl(KBD_SCAN = key_scan_r))) or kbd_dead_r;
	KBD_OUT(1) <= (KBD_IN(1) and not ((kr2_r(0) and KBD_SCAN(5) and not KBD_SCAN(4))
	                               or (kr2_r(1) and KBD_SCAN(5) and KBD_SCAN(4))
	                               or (kr2_r(2) and not KBD_SCAN(5) and not KBD_SCAN(4)))) or kbd_dead_r;
	-- GTIA's console keys (S0-S2, pins 12-14: CONSOL_IN '1' is pressed,
	-- gtia.vhdl reads not CONSOL_IN; bit 3 is the core's constant '1') held,
	-- or dead (the console board's cable out: never pressed; beats held);
	-- the triggers (T0, T1, pins 8, 9: '0' pressed) held. TRIG2-3 pass.
	CONSOL_OUT <= (CONSOL_IN or ('0' & con_held_r)) and not ('0' & con_dead_r & con_dead_r & con_dead_r);
	TRIG_OUT <= TRIG_IN and not ("00" & trig_held_r);
	-- The sticks into the PIA's port A (PA0-PA7, pins 2-9; '0' pressed):
	-- held low; a worn contact open ('1') while its line's level is '1'.
	-- A worn contact never presses, so worn alone shows only under a hand.
	STICK_OUT <= (STICK_IN and not stick_held_r) or (stick_worn_r and worn_lfsr(7 downto 0));
end vhdl;
