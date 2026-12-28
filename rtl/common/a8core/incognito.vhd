---------------------------------------------------------------------------
-- incognito.vhd: the Incognito board's CPLD (XC95144XL, logic "JED 2.0",
-- Incognito_031021.jed) as the Atari 800 sees it: the registers at
-- $D380-$D384, $D500, $D5E0, the Axlon/Mosaic/PORTB bank register, and
-- what answers at each address.
--
-- Written from the chip's decoded equations and checked against them cycle
-- by cycle (sim/incog.py); a name in brackets is the equation's macrocell.
-- Where the board's manual says otherwise, the equations win.
--
-- One cycle of the bus = one clk with ena: the registers load there, where
-- the chip's load on PHI2's (or the one-shot PHI2W's) fall. The outputs are
-- plain gates of the address in front of them, as on the board. No ns here.
--
-- Not in here: flash writes, CompactFlash/PBI ($D1FF selects nothing, $D381
-- bit 2 and bits 1:0 are not kept), the I/O shadow ($D380 bit 5), EXTSEL,
-- ANTIC's refresh cycles (REF). The clock chip at $D3E2 is the core's own
-- DS1305: only its data bit passes through (sdo).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity incognito is
port (
	clk     : in std_logic;
	ena     : in std_logic;                       -- the cycle's last clk (PHI2 falls)
	reset_n : in std_logic;                       -- the board's /RESET: every RESET, warm too
	power   : in std_logic;                       -- power-on: the flip-flops RESET doesn't reach
	a       : in std_logic_vector(15 downto 0);
	d       : in std_logic_vector(7 downto 0);    -- the byte written
	we      : in std_logic;
	antic   : in std_logic;                       -- ANTIC's cycle (HALT low)
	rd4     : in std_logic;                       -- the cartridge's lines
	rd5     : in std_logic;
	sdo     : in std_logic;                       -- the DS1305's data out
	-- faults (the test core's F_MMU; 0 on the board): bit 2 holds the bank register's bit 2 at 1 in every map; in
	-- the XL/XE map bit n holds the copy of port B's pin n, 0 and 2 at 1, the rest (1, 4, 5, 7) at 0
	f       : in std_logic_vector(7 downto 0) := x"00";
	-- what answers this cycle, each its own gate as on the board (two can be on at once before the lock)
	io      : out std_logic;                      -- U7 on: the motherboard's chip, CCTL for $D5xx [IO]
	base    : out std_logic;                      -- the 64K base RAM at its own address [CI_OUT]
	ext     : out std_logic;                      -- the 1 MB: 16K bank ra [nRAM0, nRAM1]
	rom     : out std_logic;                      -- the flash, address fa & a(11:0) [nROM]
	s4      : out std_logic;                      -- the cartridge, $8000 and $A000
	s5      : out std_logic;
	drv     : out std_logic;                      -- the CPLD's own byte q (reads only)
	q       : out std_logic_vector(7 downto 0);
	ra      : out std_logic_vector(5 downto 0);   -- chip & RAA18..14
	fa      : out std_logic_vector(18 downto 12)  -- ROA18..13 & the flash's A12
);
end incognito;

architecture vhdl of incognito is
	-- $D380, $D381, $D382: dead once lock is set; RESET clears all (ioram and axlon to 1)
	signal lock, sdxoff, ldr, rec, basic, colleen, mosaic : std_logic;  -- [q3_15 q2_2 q6_9 q7_4 q3_9 q3_12 q3_3]
	signal ioram, axlon : std_logic;                                    -- [q6_12 q7_6]
	signal slot, size : std_logic_vector(1 downto 0);                   -- [q7_2 q7_3] [q3_4 q3_5]
	signal blk, lb, m36, gl, cr2 : std_logic;                           -- [q3_6 q3_7 q1_14 q2_4 q2_3]
	-- the bank register, one set of flip-flops for three uses: Axlon ($CFFF's byte), Mosaic (A5-A0 of a write
	-- to $FFC0-$FFFF) and the copy of PORTB's pins, there with bits 6 and 5 crossed: r(6) = PB5, r(5) = PB6.
	-- RESET sets it to $FF: an Axlon window wakes in bank $FF, not in main RAM.
	signal r : std_logic_vector(7 downto 0);             -- [q5_16 q5_17 q5_9 q1_15 q1_16 q1_17 q5_12 q5_15]
	signal ddr, pbl : std_logic_vector(7 downto 0);      -- the copy of the PIA's port B: direction, latch
	-- RESET doesn't reach these (power-on values)
	signal cold : std_logic := '1';                      -- $D383 bit 7 [q7_5]
	signal e6 : std_logic := '0';                        -- $D382 bit 6 (EXTSEL mode): only read back [q6_15]
	signal x : std_logic_vector(7 downto 0) := x"00";    -- $D5E0: 0x SDX's bank in, 10 the cartridge, 11 neither
	signal st : std_logic := '0';                        -- PB7 and PB1 as the ROMs see them: held while a 576K/1088K
	signal bas : std_logic := '1';                       -- bank is open (PB4 = 0), where the two are bank bits [q0_10 q0_11]
	signal t3 : std_logic := '0';                        -- TRIG3 as the board makes it [q0_12]

	signal cl, cv, d0, a0, c8, cfg, pb, os, bs, lr, sx, r_ext, r_rom, r_io, s4_i, s5_i : std_logic;
	signal n, nb : std_logic_vector(7 downto 0);
begin
	cl <= colleen and lock;                                               -- an 800's map [q0_4]
	cv <= x(7) and (x(6) or (not rd5 and not (ldr and blk)));             -- nothing of a cartridge at $A000
	d0 <= '1' when a(15 downto 11) = "11010" else '0';                    -- $D000-$D7FF
	a0 <= '1' when a(15 downto 13) = "101" else '0';                      -- $A000-$BFFF
	c8 <= '1' when a(15 downto 14) = "11" and d0 = '0' else '0';          -- $C000-$CFFF, $D800-$FFFF
	cfg <= '1' when a(15 downto 2) = x"D38" & "00" and lock = '0' else '0';  -- $D380-$D383, until the lock
	pb <= '1' when a(15 downto 7) = x"D3" & '0' and a(0) = '1' else '0';  -- the PIA's port B and its control, all mirrors
	-- PORTB's pins after this write, from the bus alone: an output shows its latch, an input reads 1
	nb <= (d or not ddr) when cr2 = '1' else (not d or pbl);
	n <= (nb or (f and x"05")) and not (f and x"B2");                    -- faults: a pin held (f = 0: n = nb)

	process(clk, reset_n)
	begin
		if reset_n = '0' then
			lock <= '0'; sdxoff <= '0'; ldr <= '0'; rec <= '0'; basic <= '0'; colleen <= '0'; mosaic <= '0';
			ioram <= '1'; axlon <= '1'; slot <= "00"; size <= "00";
			blk <= '1'; lb <= '0'; m36 <= '0'; gl <= '0'; cr2 <= '1';
			r <= x"FF"; ddr <= x"00"; pbl <= x"00";
		elsif rising_edge(clk) then
			if ena = '1' and we = '1' then
				if cfg = '1' then
					case a(1 downto 0) is
						when "00" => lock <= d(7); ioram <= d(6); sdxoff <= d(4); slot <= d(3 downto 2); size <= d(1 downto 0);
						when "01" => ldr <= d(6); rec <= d(5); basic <= d(4); axlon <= d(3);
						when "10" => colleen <= d(5); mosaic <= d(4);
						when others => null;
					end case;
				end if;
				if a = x"D384" then m36 <= d(6); end if;
				-- BLK keeps S5 from the cartridge until the BIOS parks the built-in loader: exactly D6 = 1,
				-- D5 = 0, D4 = 1 (BIOS 4.2 writes $D0), and only with the loader on and the I/O RAM off
				if a = x"D500" and ioram = '0' and ldr = '1' then
					lb <= d(0);
					if d(6 downto 4)="101" then blk <= not d(7); end if;
				end if;
				if a(15 downto 8) = x"D0" and a(4 downto 0) = "11101" then gl <= d(2); end if;  -- GRACTL: the trigger latch
				if pb = '1' then
					if a(1) = '1' then
						cr2 <= d(2);
					elsif cl = '0' then                                        -- XL/XE map, or not yet locked
						r <= n(7) & n(5) & n(6) & n(4 downto 0);
						if cr2 = '1' then pbl <= d; else ddr <= d; end if;
					end if;
				end if;
				if cl = '1' then
					if a = x"CFFF" then r <= d; end if;                        -- Axlon: this one address
					if mosaic = '1' and a(15 downto 6) = "1111111111" then r <= "00" & a(5 downto 0); end if;
				end if;
				if f(2) = '1' then r(2) <= '1'; end if;                        -- faults: the flip-flop stuck (RESET gives 1 too)
			end if;
		end if;
	end process;

	process(clk)
	begin
		if rising_edge(clk) then
			if power = '1' then
				cold <= '1'; e6 <= '0'; x <= x"00"; st <= '0'; bas <= '1'; t3 <= '0';
			elsif ena = '1' then
				-- TRIG3 (read in the XL/XE map): 1 = something at $A000 that isn't RAM or BASIC; GRACTL's latch holds a 0
				t3 <= not cv and (t3 or not gl);
				if we = '1' then
					if cfg = '1' then
						if a(1 downto 0) = "10" then e6 <= d(6); end if;
						if a(1 downto 0) = "11" then cold <= d(7); end if;
						if a(1 downto 0) = "00" and d(4) = '1' then x <= x"80"; end if;  -- "SDX off" holds $D5E0 at $80
					end if;
					if a = x"D5E0" and sdxoff = '0' then x <= d; end if;       -- never locked, no RESET
					if pb = '1' and a(1) = '0' and cl = '0' and (size(1) = '0' or n(4) = '1') then
						st <= n(7); bas <= n(1);
					end if;
				end if;
			end if;
		end if;
	end process;

	-- the 1 MB. Colleen: $4000-$7FFF once the Axlon byte isn't 0 (all 8 bits: $40 shows bank 0, only $00 main
	-- RAM), or Mosaic's 4K at $C000 (banks 0-35, Axlon off). XL/XE: by PB4, as 320K Rambo, 576K Compy (ANTIC
	-- by PB5) or 1088K.
	r_ext <= '1' when a(15 downto 14) = "01" and
	             ((colleen = '1' and axlon = '1' and r /= x"00") or
	              (colleen = '0' and ((r(4) = '0' and (size(0) = '1' or (size(1) = '1' and antic = '0'))) or
	                                  (antic = '1' and size = "10" and r(6) = '0'))))
	    else '1' when a(15 downto 12) = x"C" and colleen = '1' and mosaic = '1' and axlon = '0' and r(7) = '0' and
	             (r(5) = '0' or r(6 downto 2) = "01000")
	    else '0';
	ra <= r(5 downto 0)                           when colleen = '1' else
	      r(5) & r(1) & r(7) & r(6) & r(3) & r(2) when size = "11" else
	      r(5) & '1'  & r(7) & r(3) & r(2) & r(1) when size = "10" else
	      r(5) & "11" & r(3) & r(2) & r(6);

	-- the flash. os: the BIOS until the lock ($C000-$CFFF too), then the OS slot: Colleen $D800-$FFFF, XL/XE by
	-- PB0 with the self test at $5000 by PB7. bs: BASIC, only where no cartridge holds RD5. sx: SpartaDOS X.
	-- lr: the built-in loader.
	os <= c8 and (not lock or (not colleen and r(0)) or (colleen and (a(13) or a(12)))) when a(15) = '1'
	      else not st and not cl and r(0) when a(15 downto 11) = "01010" else '0';
	bs <= a0 and lock and cv and ((colleen and basic) or (not colleen and not bas));
	sx <= a0 and not x(7);
	lr <= a0 and not x(6) and blk and ldr;
	r_rom <= os or bs or sx or lr;
	fa <= '1' & (lock and not rec) & not (cl and not rec) & (lock and slot(1) and not rec) & (lock and (rec or slot(0))) & a(13 downto 12)
	          when os = '1' else                  -- $50000 BIOS, $54000 the recovery copy, $60000 Colleen slots, $70000 XL/XE slots
	      "101111" & a(12) when bs = '1' else     -- $5E000
	      "110" & lb & a(12) & "00" when (x(7) and lock) = '1' else  -- lr, locked (sx has x(7) = 0): its 4K pages, in the Colleen slots' unused starts
	      x(5 downto 0) & a(12);                  -- SDX's 8K bank

	-- the cartridge: selected by $D5E0 = 10xxxxxx, and RD4/RD5 must be high first (not so on a stock 800)
	s4_i <= '1' when a(15 downto 13) = "100" and rd4 = '1' and x(7 downto 6) = "10" else '0';
	s5_i <= a0 and rd5 and x(7) and not x(6) and not blk;

	-- the motherboard's $D0xx-$D7xx: not $D380-$D3FF; $D5xx-$D7xx only with the I/O RAM off (Colleen: $D5xx
	-- always); $D100-$D1BF not before the lock; in the XL/XE map not the reads of TRIG3 below $D080
	r_io <= '0' when d0 = '0' else
	        not ioram or (colleen and not a(9)) when a(10) = '1' and a(9 downto 8) /= "00" else
	        not a(7) when a(9 downto 8) = "11" else
	        lock or colleen or (a(7) and a(6)) when a(9 downto 8) = "01" else
	        '0' when a(10 downto 7) = "0000" and a(4 downto 0) = "10011" and we = '0' and colleen = '0' else '1';

	-- base RAM is what is left: Colleen has none above its size (16, 32, 48, 52K), nothing lies under the
	-- registers' half page, and TRIG3's own address gets none (a write there is GTIA's anyway)
	base <= '0' when r_rom = '1' or r_io = '1' or r_ext = '1' or s4_i = '1' or s5_i = '1' or
	                 (cl = '1' and ((a(15) = '1' and (size(1) = '0' or (a(14) = '1' and size(0) = '0'))) or (a(14) = '1' and size = "00"))) or
	                 a(15 downto 7) = x"D3" & '1' or a = x"D013"
	   else '1';

	-- the CPLD's own byte
	drv <= '1' when we = '0' and (a = x"D383" or a = x"D384" or a = x"D3E2" or a = x"D5E0" or (a = x"D013" and colleen = '0')) else '0';
	q <= cold & e6 & ldr & "00001"        when a(10 downto 0) = "01110000011" else  -- $D383: the power-on flag; the low nibble is the logic's number
	     '1' & m36 & '0' & colleen & x"0" when a(10 downto 0) = "01110000100" else  -- $D384: bit 7 = RESET is over
	     "0000" & sdo & "000"             when a(10 downto 0) = "01111100010" else  -- $D3E2
	     x                                when a(10) = '1' else                      -- $D5E0
	     "0000000" & t3;                                                             -- $D013

	io <= r_io; ext <= r_ext; rom <= r_rom; s4 <= s4_i; s5 <= s5_i;
end vhdl;
