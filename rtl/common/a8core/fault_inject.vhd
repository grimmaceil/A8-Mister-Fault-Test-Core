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

	-- RAM fault, CONFIG(10 downto 9)
	constant RAM_NONE    : natural := 0;
	constant RAM_STUCK0  : natural := 1;
	constant RAM_STUCK1  : natural := 2;
	constant RAM_MISSING : natural := 3;

	-- empty reads, CONFIG(2 downto 1)
	constant EMPTY_LIKE_HW  : natural := 0;
	constant EMPTY_LAST_BUS : natural := 1;
	constant EMPTY_FF       : natural := 2;
	constant EMPTY_RANDOM   : natural := 3;

	-- chip fault, CONFIG(15 downto 11), in the OSD list's order; 24-31 spare = no fault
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

	constant CART_BYTE : natural := 16#2BEFF#;     -- bank 21 $BEFF (Task 2 step 1 confirms it)
	constant LATE_30S  : natural := 53693175;      -- 30 s of ENABLE_179 at 1.7897725 MHz

	-- 32-bit Galois LFSR, x^32 + x^22 + x^2 + x + 1, shifting right
	constant LFSR_SEED : std_logic_vector(31 downto 0) := x"ACE1F00D";
	constant LFSR_MASK : std_logic_vector(31 downto 0) := x"80200003";

	-- CONFIG from its fields: 15:11 chip, 10:9 ram, 8:6 bank, 5:3 dbit, 2:1 empty, 0 spare ('0')
	function make_config(chip, ram, bank, dbit, empty : natural) return std_logic_vector; -- 15 downto 0
	-- LFSR_SEED if s = 0, else s advanced 8 steps
	function lfsr_next(s : std_logic_vector(31 downto 0)) return std_logic_vector;
end fault_inject_pkg;

package body fault_inject_pkg is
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
end fault_inject_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fault_inject_pkg.all;

entity fault_inject is
generic (CART_BYTE_OFFSET : natural := CART_BYTE; LATE_CYCLES : natural := LATE_30S);
port (
	CLK, RESET_N   : in  std_logic;
	CONFIG         : in  std_logic_vector(15 downto 0); -- all 0: no fault
	ATARI800MODE   : in  std_logic;                     -- 1: 400/800
	ADDR           : in  std_logic_vector(15 downto 0); -- PBI_ADDR_INT (the decoder's addr_next)
	READ_SOURCE    : in  std_logic_vector(2 downto 0);  -- SRC_x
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
	PIA_ADDR_OUT   : out std_logic_vector(1 downto 0)
);
end fault_inject;

-- Registers and logic only: no RAM or ROM is inferred (block RAM is full).
-- The data path is DATA_IN through one AND/OR/XOR stage and a select; the
-- masks and selects come from ADDR, READ_SOURCE and the registered decode
-- of CONFIG, so with CONFIG = 0 every output equals its input.
architecture vhdl of fault_inject is
	-- randomness (spec 7): 8 steps per clock, never reset, reloaded if all zero
	signal lfsr : std_logic_vector(31 downto 0) := LFSR_SEED;

	-- the block's own copy of the decoder's last_bus_reg, kept from the faulted bus
	signal last_bus : std_logic_vector(7 downto 0) := (others => '0');

	-- CONFIG decoded, one clock behind it
	signal ram_bank_r    : std_logic_vector(3 downto 0) := (others => '0'); -- bit k: ADDR(15:14) = k faulted (0 if RAM_NONE)
	signal ram_clr_r     : std_logic_vector(7 downto 0) := (others => '0'); -- stuck at 0: the data bit
	signal ram_set_r     : std_logic_vector(7 downto 0) := (others => '0'); -- stuck at 1: the data bit
	signal ram_missing_r : std_logic := '0';
	signal slot_on_r     : std_logic := '0'; -- the RAM or the chip slot is not None
	signal empty_last_r  : std_logic := '0'; -- empty value: last bus byte
	signal empty_rand_r  : std_logic := '0'; -- empty value: random
	signal empty_hw_r    : std_logic := '0'; -- empty value: like hardware

	signal empty_val    : std_logic_vector(7 downto 0);
	signal ram_hit      : std_logic;
	signal use_empty    : std_logic;
	signal and_mask     : std_logic_vector(7 downto 0);
	signal or_mask      : std_logic_vector(7 downto 0);
	signal xor_mask     : std_logic_vector(7 downto 0);
	signal data_out_int : std_logic_vector(7 downto 0);
begin
	process(CLK)
	begin
		if rising_edge(CLK) then
			lfsr <= lfsr_next(lfsr);
		end if;
	end process;

	process(CLK)
		variable ram   : natural range 0 to 3;
		variable bank  : natural range 0 to 7;
		variable chip  : natural range 0 to 31;
		variable dbit  : std_logic_vector(7 downto 0);
	begin
		if rising_edge(CLK) then
			chip := to_integer(unsigned(CONFIG(15 downto 11)));
			ram  := to_integer(unsigned(CONFIG(10 downto 9)));
			bank := to_integer(unsigned(CONFIG(8 downto 6)));
			dbit := (others => '0');
			dbit(to_integer(unsigned(CONFIG(5 downto 3)))) := '1';

			for k in 0 to 3 loop
				-- bank field 1-4 is ADDR(15:14) + 1; 0 and 5-7 are All
				if ram /= RAM_NONE and (bank = k + 1 or bank = 0 or bank > 4) then
					ram_bank_r(k) <= '1';
				else
					ram_bank_r(k) <= '0';
				end if;
			end loop;

			ram_clr_r <= (others => '0');
			ram_set_r <= (others => '0');
			ram_missing_r <= '0';
			case ram is
				when RAM_STUCK0 => ram_clr_r <= dbit;
				when RAM_STUCK1 => ram_set_r <= dbit;
				when RAM_MISSING => ram_missing_r <= '1';
				when others => null;
			end case;

			if ram /= RAM_NONE or (chip >= CHIP_OS_D800_OUT and chip <= CHIP_PIA_A1_1_LATE) then
				slot_on_r <= '1';
			else
				slot_on_r <= '0';
			end if;

			empty_last_r <= '0';
			empty_rand_r <= '0';
			empty_hw_r <= '0';
			case to_integer(unsigned(CONFIG(2 downto 1))) is
				when EMPTY_LIKE_HW => empty_hw_r <= '1';
				when EMPTY_LAST_BUS => empty_last_r <= '1';
				when EMPTY_RANDOM => empty_rand_r <= '1';
				when others => null; -- EMPTY_FF
			end case;
		end if;
	end process;

	-- what an empty read gives (spec 5.4)
	empty_val <= last_bus when empty_last_r = '1' else
	             lfsr(7 downto 0) when empty_rand_r = '1' or (empty_hw_r = '1' and ATARI800MODE = '1') else
	             x"FF";

	-- the RAM slot: base RAM reads in a faulted bank
	ram_hit <= '1' when READ_SOURCE = SRC_RAM and ram_bank_r(to_integer(unsigned(ADDR(15 downto 14)))) = '1' else '0';

	use_empty <= '1' when (ram_hit = '1' and ram_missing_r = '1')
	                   or (READ_SOURCE = SRC_EMPTY and slot_on_r = '1') else '0';
	and_mask <= not ram_clr_r when ram_hit = '1' else x"FF";
	or_mask  <= ram_set_r when ram_hit = '1' else x"00";
	xor_mask <= x"00";

	data_out_int <= empty_val when use_empty = '1' else
	                ((DATA_IN and and_mask) or or_mask) xor xor_mask;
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

	-- the chip slot's taps: wires until Task 2
	POKEY_WR_OUT <= POKEY_WR_IN;
	POKEY_DATA_OUT <= WRITE_DATA;
	PIA_RD_OUT <= PIA_RD_IN;
	PIA_WR_OUT <= PIA_WR_IN;
	PIA_ADDR_OUT <= ADDR(1 downto 0);
end vhdl;
