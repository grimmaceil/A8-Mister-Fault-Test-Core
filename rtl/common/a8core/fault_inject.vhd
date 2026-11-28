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

	constant CART_BYTE : natural := 16#2BEFF#;     -- bank 21 $BEFF: padding that selfchk CRC-checks (diag 0.16's 8 Mbit .car)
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
-- CONFIG is decoded into flags by equality and range compares, never by a
-- case on a field: Quartus's automatic ROM recognition looks for a case
-- that sets constants.
--
-- The data path, bit by bit:
--   DATA_OUT(i) = (DATA_IN(i) and keep(i) and not (top(i) and DATA_IN(7))) xor flip(i)
-- keep and flip encode the bit's action: pass ('1', '0'), invert ('1', '1'),
-- or a value v ('0', v). top is VCOUNT's "smaller of DATA_IN and $80" on
-- bits 6-0. keep, flip and top come from ADDR, READ_SOURCE, CART_OFFSET,
-- the registered decode, the LFSR and the last-bus register, in parallel
-- with the decoder's mux, so as written DATA_IN meets one LUT of at most 5
-- inputs. (Quartus may pack some of keep's own terms in beside DATA_IN; a
-- keep attribute would stop that, but would also stop CONFIG = 0 folding
-- the block away in the Atari800 revision.) With CONFIG = 0, keep = $FF,
-- flip = $00 and top = 0, so DATA_OUT = DATA_IN, and every tap output
-- equals its input.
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

	-- CONFIG decoded, one clock behind it. The RAM slot and empty reads:
	signal ram_bank_r    : std_logic_vector(3 downto 0) := (others => '0'); -- bit k: ADDR(15:14) = k faulted (0 if RAM_NONE)
	signal ram_clr_r     : std_logic_vector(7 downto 0) := (others => '0'); -- stuck at 0: the data bit
	signal ram_set_r     : std_logic_vector(7 downto 0) := (others => '0'); -- stuck at 1: the data bit
	signal ram_missing_r : std_logic := '0';
	signal slot_on_r     : std_logic := '0'; -- the RAM or the chip slot is not None
	signal empty_last_r  : std_logic := '0'; -- empty value: last bus byte
	signal empty_rand_r  : std_logic := '0'; -- empty value: random
	signal empty_hw_r    : std_logic := '0'; -- empty value: like hardware
	-- the chip slot: one flag per entry (at most one entry is set)
	signal dbit_r      : std_logic_vector(7 downto 0) := (others => '0'); -- the data bit, one-hot (codes 4-7)
	signal os_out_r    : std_logic_vector(3 downto 1) := (others => '0'); -- codes 1-3: 1 $D800, 2 $E000, 3 $F000
	signal os_flaky_r  : std_logic_vector(3 downto 0) := (others => '0'); -- codes 4-7: 0 $C000, 1 $D800, 2 $E000, 3 $F000
	signal pokey_out_r : std_logic := '0'; -- 8
	signal pokey_t1_r  : std_logic := '0'; -- 9
	signal pokey_t4_r  : std_logic := '0'; -- 10
	signal pia_ddr_r   : std_logic := '0'; -- 11
	signal pia_out_r   : std_logic := '0'; -- 12
	signal pia_a0_r    : std_logic := '0'; -- 13, 14: PIA A0 forced
	signal pia_a1_r    : std_logic := '0'; -- 15, 16; 22, 23 once late_done: PIA A1 forced
	signal pia_level_r : std_logic := '0'; -- the level a forced PIA address bit takes (14, 16, 23: 1)
	signal gtia_r      : std_logic := '0'; -- 17
	signal vc_zero_r   : std_logic := '0'; -- 18
	signal vc_200_r    : std_logic := '0'; -- 19
	signal vc_top_r    : std_logic := '0'; -- 20
	signal cart_r      : std_logic := '0'; -- 21

	-- 22, 23: ENABLE_179 pulses since RESET_N rose, saturating at LATE_CYCLES
	signal late_cnt  : natural range 0 to LATE_CYCLES := 0;
	signal late_done : std_logic;

	-- 11: the block's copies of PACTL bit 2 and PBCTL bit 2
	signal pactl2 : std_logic := '0';
	signal pbctl2 : std_logic := '0';

	-- per access
	signal is_ram, is_os, is_cart, is_empty : std_logic;
	signal os_rng    : std_logic_vector(3 downto 0); -- ADDR in $C000-$CFFF, $D800-$DFFF, $E000-$EFFF, $F000-$FFFF
	signal page_d0, page_d2, page_d3, page_d4 : std_logic;
	signal irqen_wr  : std_logic; -- ADDR is POKEY's IRQEN, $D2xE
	signal vc_hit    : std_logic; -- ADDR is VCOUNT, $D4xB
	signal ram_hit   : std_logic;
	signal use_empty : std_logic; -- the byte is the empty value
	signal use_const : std_logic; -- the byte is const_val
	signal gtia_hit  : std_logic;
	signal flaky_hit : std_logic; -- an OS ROM read in the flaky range, with LFSR(8) = '1'
	signal top_hit   : std_logic;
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
		variable ram   : natural range 0 to 3;
		variable bank  : natural range 0 to 7;
		variable chip  : natural range 0 to 31;
		variable empty : natural range 0 to 3;
		variable dbit  : std_logic_vector(7 downto 0);
	begin
		if rising_edge(CLK) then
			chip  := to_integer(unsigned(CONFIG(15 downto 11)));
			ram   := to_integer(unsigned(CONFIG(10 downto 9)));
			bank  := to_integer(unsigned(CONFIG(8 downto 6)));
			empty := to_integer(unsigned(CONFIG(2 downto 1)));
			dbit := (others => '0');
			dbit(to_integer(unsigned(CONFIG(5 downto 3)))) := '1';

			-- the RAM slot
			for k in 0 to 3 loop
				-- bank field 1-4 is ADDR(15:14) + 1; 0 and 5-7 are All
				ram_bank_r(k) <= to_sl(ram /= RAM_NONE and (bank = k + 1 or bank = 0 or bank > 4));
			end loop;
			if ram = RAM_STUCK0 then
				ram_clr_r <= dbit;
			else
				ram_clr_r <= (others => '0');
			end if;
			if ram = RAM_STUCK1 then
				ram_set_r <= dbit;
			else
				ram_set_r <= (others => '0');
			end if;
			ram_missing_r <= to_sl(ram = RAM_MISSING);

			-- either slot not None (chip codes 24-31 are spare: None)
			slot_on_r <= to_sl(ram /= RAM_NONE or (chip >= CHIP_OS_D800_OUT and chip <= CHIP_PIA_A1_1_LATE));

			empty_hw_r   <= to_sl(empty = EMPTY_LIKE_HW);
			empty_last_r <= to_sl(empty = EMPTY_LAST_BUS);
			empty_rand_r <= to_sl(empty = EMPTY_RANDOM);    -- none of the three: EMPTY_FF

			-- the chip slot
			dbit_r <= dbit;
			for k in 1 to 3 loop
				os_out_r(k) <= to_sl(chip = CHIP_OS_D800_OUT + k - 1);
			end loop;
			for k in 0 to 3 loop
				os_flaky_r(k) <= to_sl(chip = CHIP_OS_C000_FLAKY + k);
			end loop;
			pokey_out_r <= to_sl(chip = CHIP_POKEY_OUT);
			pokey_t1_r  <= to_sl(chip = CHIP_POKEY_RANDOM_T1);
			pokey_t4_r  <= to_sl(chip = CHIP_POKEY_T4);
			pia_ddr_r   <= to_sl(chip = CHIP_PIA_DDR_FF);
			pia_out_r   <= to_sl(chip = CHIP_PIA_OUT);
			pia_a0_r    <= to_sl(chip = CHIP_PIA_A0_0 or chip = CHIP_PIA_A0_1);
			pia_a1_r    <= to_sl(chip = CHIP_PIA_A1_0 or chip = CHIP_PIA_A1_1
			                     or ((chip = CHIP_PIA_A1_0_LATE or chip = CHIP_PIA_A1_1_LATE) and late_done = '1'));
			pia_level_r <= to_sl(chip = CHIP_PIA_A0_1 or chip = CHIP_PIA_A1_1 or chip = CHIP_PIA_A1_1_LATE);
			gtia_r      <= to_sl(chip = CHIP_GTIA_COLL);
			vc_zero_r   <= to_sl(chip = CHIP_VCOUNT_0);
			vc_200_r    <= to_sl(chip = CHIP_VCOUNT_200);
			vc_top_r    <= to_sl(chip = CHIP_VCOUNT_TOP128);
			cart_r      <= to_sl(chip = CHIP_CART_BYTE);
		end if;
	end process;

	-- 22, 23 "from 30 s": machine cycles (ENABLE_179), whatever the CPU's speed
	process(CLK, RESET_N)
	begin
		if RESET_N = '0' then
			late_cnt <= 0;
		elsif rising_edge(CLK) then
			if ENABLE_179 = '1' and late_cnt /= LATE_CYCLES then
				late_cnt <= late_cnt + 1;
			end if;
		end if;
	end process;
	late_done <= to_sl(late_cnt = LATE_CYCLES);

	-- 11: PACTL ($D302) and PBCTL ($D303) bit 2 as written; 0 from reset, as in the PIA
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

	-- what an empty read gives (spec 5.4)
	empty_val <= last_bus when empty_last_r = '1' else
	             lfsr(7 downto 0) when empty_rand_r = '1' or (empty_hw_r = '1' and ATARI800MODE = '1') else
	             x"FF";

	-- the access
	is_ram   <= to_sl(READ_SOURCE = SRC_RAM);
	is_os    <= to_sl(READ_SOURCE = SRC_OSROM);
	is_cart  <= to_sl(READ_SOURCE = SRC_CART);
	is_empty <= to_sl(READ_SOURCE = SRC_EMPTY);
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

	-- the RAM slot: base RAM reads in a faulted bank
	ram_hit <= is_ram and ram_bank_r(to_integer(unsigned(ADDR(15 downto 14))));

	-- an empty read: a missing RAM bank (3), an OS chip out on a 400/800
	-- (1-3), POKEY out (8), PIA out (12), or the core's own empty read
	-- while either slot is not None
	use_empty <= (ram_hit and ram_missing_r)
	          or (is_empty and slot_on_r)
	          or (is_os and ATARI800MODE and to_sl((os_out_r and os_rng(3 downto 1)) /= "000"))
	          or (pokey_out_r and page_d2)
	          or (pia_out_r and page_d3);

	-- a byte of its own: RANDOM $FF (9), a PIA DDR $FF while its control
	-- bit 2 is 0 (11), VCOUNT $00 or $C8 (18, 19), the cartridge byte (21)
	use_const <= (pokey_t1_r and page_d2 and to_sl(ADDR(3 downto 0) = x"A"))
	          or (pia_ddr_r and page_d3 and ((to_sl(ADDR(1 downto 0) = "00") and not pactl2)
	                                      or (to_sl(ADDR(1 downto 0) = "01") and not pbctl2)))
	          or ((vc_zero_r or vc_200_r) and vc_hit)
	          or (cart_r and is_cart and to_sl(unsigned(CART_OFFSET) = to_unsigned(CART_BYTE_OFFSET, 23)));
	const_val <= lfsr(7 downto 0) when cart_r = '1' else
	             x"C8" when vc_200_r = '1' else
	             x"00" when vc_zero_r = '1' else
	             x"FF";

	gtia_hit  <= gtia_r and page_d0 and not ADDR(4);                               -- 17
	flaky_hit <= is_os and lfsr(8) and to_sl((os_flaky_r and os_rng) /= "0000");  -- 4-7
	top_hit   <= vc_top_r and vc_hit;                                              -- 20

	-- each bit's action. The masks act on different reads (base RAM, GTIA's
	-- page, OS ROM), so in the core at most one of them applies.
	process(use_empty, use_const, empty_val, const_val, ram_hit, ram_clr_r, ram_set_r, gtia_hit, flaky_hit, dbit_r)
	begin
		if use_empty = '1' then
			keep <= x"00";
			flip <= empty_val;
		elsif use_const = '1' then
			keep <= x"00";
			flip <= const_val;
		else
			keep <= x"FF";
			flip <= x"00";
			if ram_hit = '1' then
				keep <= not (ram_clr_r or ram_set_r);    -- the stuck bit: '0', and its level
				flip <= ram_set_r;
			end if;
			if gtia_hit = '1' then
				keep(3 downto 0) <= "0000";              -- DATA_IN and $F0
			end if;
			if flaky_hit = '1' then
				flip <= dbit_r;                          -- the data bit inverted
			end if;
		end if;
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

	-- the chip slot's taps on the way into POKEY and the PIA
	POKEY_WR_OUT <= POKEY_WR_IN and not pokey_out_r;                         -- 8
	POKEY_DATA_OUT(7 downto 3) <= WRITE_DATA(7 downto 3);
	POKEY_DATA_OUT(2) <= WRITE_DATA(2) and not (pokey_t4_r and irqen_wr);    -- 10: IRQEN bit 2
	POKEY_DATA_OUT(1) <= WRITE_DATA(1);
	POKEY_DATA_OUT(0) <= WRITE_DATA(0) and not (pokey_t1_r and irqen_wr);    -- 9: IRQEN bit 0
	PIA_RD_OUT <= PIA_RD_IN and not pia_out_r;                               -- 12
	PIA_WR_OUT <= PIA_WR_IN and not pia_out_r;
	PIA_ADDR_OUT(0) <= pia_level_r when pia_a0_r = '1' else ADDR(0);         -- 13, 14
	PIA_ADDR_OUT(1) <= pia_level_r when pia_a1_r = '1' else ADDR(1);         -- 15, 16, 22, 23
end vhdl;
