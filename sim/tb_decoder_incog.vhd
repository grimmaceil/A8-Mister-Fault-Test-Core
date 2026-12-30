---------------------------------------------------------------------------
-- tb_decoder_incog.vhd: the address decoder with the Incognito on
-- (400/800, RAM 800 = Incognito): for each window of the board, where a
-- read or write of the CPU goes. incognito.vhd's own logic is proven
-- against the board's equations elsewhere (sim/incog.py); this bench is
-- about the hooks: SDRAM addresses, what is not written, what the
-- motherboard's chips still get.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only (the notice in
-- tb_address_decoder_tags.vhd).
---------------------------------------------------------------------------
-- The SDRAM as the decoder uses it: base 64K at $0000000, the board's 1 MB
-- at $0010000 (16K bank n at $10000 + n * $4000), its 512K flash image at
-- $1000000, cartridges at $0800000. The model answers every request on the
-- next clock with $A5.
--   mem(a, s, t)   a read of a makes one SDRAM read at s, tagged t
--   none(a)        a read of a asks no memory: the bus's last byte, tag "empty"
--   byte(a, v)     a read of a asks no memory and gives v
--   w(a, d)        a write
--   wmem(a, d, s)  a write that reaches the SDRAM at s;  wnone: reaches none
--   x(v)           the access before it was tagged READ_XRAM v ("01" an
--                  extra bank's byte, "11" the third extra bank's; v0.6)
--   amem(a, s)     ANTIC's read of a makes one SDRAM read at s
-- FAULT_PB is fault_inject's PB_STUCK (F_MMU): bit 2 holds the bank
-- registers' bit 2 at 1; on the board in its XL/XE map every bit holds the
-- board's copy of that port B pin (0 and 2 at 1; 1, 4, 5, 7 at 0).
-- The first failed check stops the run; a full run ends with
-- "tb_decoder_incog: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_decoder_incog is
end tb_decoder_incog;

architecture sim of tb_decoder_incog is
	constant PERIOD : time := 10 ns;
	signal clk     : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';

	signal CPU_ADDR    : std_logic_vector(15 downto 0) := x"0000";
	signal CPU_FETCH   : std_logic := '0';
	signal CPU_WRITE_N : std_logic := '1';
	signal CPU_DATA    : std_logic_vector(7 downto 0) := x"00";
	signal ram_select  : std_logic_vector(3 downto 0) := "0110";   -- RAM 800 = Incognito
	signal cart_select : std_logic_vector(7 downto 0) := x"00";

	signal SDRAM_REQUEST, SDRAM_WRITE_EN, MEMORY_READY_CPU, ULTIME_WR, PIA_RD, PIA_WR, GTIA_WR : std_logic;
	signal SDRAM_REQUEST_COMPLETE : std_logic := '0';
	signal SDRAM_ADDR  : std_logic_vector(24 downto 0);
	signal MEMORY_DATA : std_logic_vector(31 downto 0);
	signal READ_SOURCE : std_logic_vector(2 downto 0);
	signal READ_XRAM   : std_logic_vector(1 downto 0);
	signal FAULT_PB    : std_logic_vector(7 downto 0) := x"00";
	signal m800        : std_logic := '1';                           -- '0': an XL/XE, for the Axlon register there
	signal PORTB       : std_logic_vector(7 downto 0) := x"00";
	signal ANTIC_ADDR  : std_logic_vector(15 downto 0) := x"0000";
	signal ANTIC_FETCH : std_logic := '0';
	signal MEMORY_READY_ANTIC : std_logic;

	function hex(v : std_logic_vector) return string is
		constant n      : natural := (v'length + 3) / 4;
		constant digits : string(1 to 16) := "0123456789ABCDEF";
		variable x      : std_logic_vector(n*4-1 downto 0) := (others => '0');
		variable s      : string(1 to n);
	begin
		x(v'length-1 downto 0) := v;
		for i in 0 to n-1 loop
			if is_x(x(4*(n-1-i)+3 downto 4*(n-1-i))) then s(i+1) := 'X';
			else s(i+1) := digits(to_integer(unsigned(x(4*(n-1-i)+3 downto 4*(n-1-i))))+1);
			end if;
		end loop;
		return "$" & s;
	end hex;
begin

	dut : entity work.address_decoder
	generic map (low_memory => 0, system => 0, sdram_start_bank => 0)
	port map (
		CLK => clk, CPU_ADDR => CPU_ADDR, CPU_FETCH => CPU_FETCH, CPU_WRITE_N => CPU_WRITE_N, CPU_WRITE_DATA => CPU_DATA,
		ANTIC_ADDR => ANTIC_ADDR, ANTIC_FETCH => ANTIC_FETCH,
		DMA_ADDR => (others => '0'), DMA_FETCH => '0', DMA_READ_ENABLE => '0', DMA_32BIT_WRITE_ENABLE => '0',
		DMA_16BIT_WRITE_ENABLE => '0', DMA_8BIT_WRITE_ENABLE => '0', DMA_WRITE_DATA => (others => '0'),
		VBXE_SWITCH => '0',
		ROM_DATA => x"01", GTIA_DATA => x"D0", CACHE_GTIA_DATA => x"D0", POKEY_DATA => x"D2", CACHE_POKEY_DATA => x"D2",
		DRIVE_POKEY_DATA => '1', ANTIC_DATA => x"D4", CACHE_ANTIC_DATA => x"D4", PIA_DATA => x"D3", RAM_DATA => x"0002",
		PBI_DATA => x"03", ULTIME_DATA => x"08",                  -- the clock chip's data out is bit 3
		PBI_TAKEOVER => '0', PBI_RELEASE => '0',
		RAM_REQUEST_COMPLETE => '0', ROM_REQUEST_COMPLETE => '0', PBI_REQUEST_COMPLETE => '0',
		PORTB => PORTB, reset_n => reset_n, rom_in_ram => '1',
		atari800mode => m800, atari800mode_16k => '0', pbi_rom_mode => '0', xex_loader_mode => '0',
		cart_select => cart_select, cart2_select => x"00", ram_select => ram_select,
		CART_RD5 => '0', PBI_MPD_N => '1',
		MEMORY_DATA => MEMORY_DATA, READ_SOURCE => READ_SOURCE, READ_XRAM => READ_XRAM, FAULT_PB => FAULT_PB,
		MEMORY_READY_ANTIC => MEMORY_READY_ANTIC, MEMORY_READY_DMA => open, MEMORY_READY_CPU => MEMORY_READY_CPU,
		GTIA_WR_ENABLE => GTIA_WR, PIA_WR_ENABLE => PIA_WR, PIA_RD_ENABLE => PIA_RD, ULTIME_WR_ENABLE => ULTIME_WR,
		SDRAM_ADDR => SDRAM_ADDR, SDRAM_WRITE_EN => SDRAM_WRITE_EN,
		SDRAM_REQUEST => SDRAM_REQUEST, SDRAM_REQUEST_COMPLETE => SDRAM_REQUEST_COMPLETE, SDRAM_DATA => x"000000A5",
		freezer_enable => '0', freezer_activate => '0'
	);

	clkgen : process
	begin
		while running loop
			clk <= '0'; wait for PERIOD / 2;
			clk <= '1'; wait for PERIOD / 2;
		end loop;
		wait;
	end process;

	sdram : process
	begin
		wait until rising_edge(clk);
		SDRAM_REQUEST_COMPLETE <= SDRAM_REQUEST;
	end process;

	stim : process
		variable cname : line;
		variable seen, wen, ult, piard, piawr, gtiawr : boolean;   -- what the last access did
		variable sa   : std_logic_vector(24 downto 0);
		variable tag  : std_logic_vector(2 downto 0);
		variable md   : std_logic_vector(7 downto 0);
		variable xr   : std_logic_vector(1 downto 0);

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure cyc(a : std_logic_vector(15 downto 0); wr : boolean; d : std_logic_vector(7 downto 0)) is
			variable n : natural := 0;
		begin
			wait until rising_edge(clk);
			CPU_ADDR <= a; CPU_DATA <= d; CPU_FETCH <= '1';
			if wr then CPU_WRITE_N <= '0'; else CPU_WRITE_N <= '1'; end if;
			seen := false; wen := false; ult := false; piard := false; piawr := false; gtiawr := false;
			loop
				wait until falling_edge(clk);
				if SDRAM_REQUEST = '1' then
					assert not seen report cname.all & ": " & hex(a) & ": a second SDRAM request" severity error;
					seen := true; sa := SDRAM_ADDR; wen := SDRAM_WRITE_EN = '1';
				end if;
				ult := ult or ULTIME_WR = '1'; piard := piard or PIA_RD = '1'; piawr := piawr or PIA_WR = '1'; gtiawr := gtiawr or GTIA_WR = '1';
				exit when MEMORY_READY_CPU = '1';
				n := n + 1;
				assert n < 64 report cname.all & ": " & hex(a) & ": no MEMORY_READY_CPU in 64 clocks" severity failure;
			end loop;
			tag := READ_SOURCE; md := MEMORY_DATA(7 downto 0); xr := READ_XRAM;
			wait until rising_edge(clk);
			CPU_FETCH <= '0'; CPU_WRITE_N <= '1';
		end cyc;

		procedure x(v : std_logic_vector(1 downto 0)) is
		begin
			assert xr = v report cname.all & ": READ_XRAM " & hex(xr) & ", wanted " & hex(v) severity error;
		end x;

		procedure amem(a : std_logic_vector(15 downto 0); s : std_logic_vector(27 downto 0)) is
			variable n : natural := 0;
		begin
			wait until rising_edge(clk);
			ANTIC_ADDR <= a; ANTIC_FETCH <= '1';
			seen := false;
			loop
				wait until falling_edge(clk);
				if SDRAM_REQUEST = '1' then seen := true; sa := SDRAM_ADDR; end if;
				exit when MEMORY_READY_ANTIC = '1';
				n := n + 1;
				assert n < 64 report cname.all & ": ANTIC " & hex(a) & ": no MEMORY_READY_ANTIC in 64 clocks" severity failure;
			end loop;
			tag := READ_SOURCE; xr := READ_XRAM;
			assert seen and sa = s(24 downto 0)
				report cname.all & ": amem(" & hex(a) & "): wanted a read of SDRAM " & hex(s(24 downto 0)) & ", saw " & boolean'image(seen) & " " & hex(sa) severity error;
			wait until rising_edge(clk);
			ANTIC_FETCH <= '0';
		end amem;

		procedure mem(a : std_logic_vector(15 downto 0); s : std_logic_vector(27 downto 0); t : std_logic_vector(2 downto 0)) is
		begin
			cyc(a, false, x"00");
			assert seen and not wen and sa = s(24 downto 0) and tag = t and md = x"A5"
				report cname.all & ": mem(" & hex(a) & "): wanted a read of SDRAM " & hex(s(24 downto 0)) & ", saw " & boolean'image(seen) & " " & hex(sa) & " tag " & hex(tag)
				severity error;
		end mem;

		procedure none(a : std_logic_vector(15 downto 0)) is
		begin
			cyc(a, false, x"00");
			assert not seen and tag = SRC_EMPTY
				report cname.all & ": none(" & hex(a) & "): saw SDRAM " & boolean'image(seen) & " " & hex(sa) & " tag " & hex(tag) severity error;
		end none;

		procedure byte(a : std_logic_vector(15 downto 0); v : std_logic_vector(7 downto 0)) is
		begin
			cyc(a, false, x"00");
			assert not seen and md = v and tag = SRC_OTHER
				report cname.all & ": byte(" & hex(a) & "): wanted " & hex(v) & ", saw " & hex(md) & " SDRAM " & boolean'image(seen) & " tag " & hex(tag) severity error;
		end byte;

		procedure w(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
		begin
			cyc(a, true, d);
		end w;

		procedure wmem(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0); s : std_logic_vector(27 downto 0)) is
		begin
			cyc(a, true, d);
			assert seen and wen and sa = s(24 downto 0)
				report cname.all & ": wmem(" & hex(a) & "): wanted a write to SDRAM " & hex(s(24 downto 0)) & ", saw " & boolean'image(seen) & " " & hex(sa) severity error;
		end wmem;

		procedure wnone(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
		begin
			cyc(a, true, d);
			assert not seen report cname.all & ": wnone(" & hex(a) & "): a write reached SDRAM " & hex(sa) severity error;
		end wnone;

		procedure reset(n : string) is    -- the RESET key: the board's registers back, $D5E0 and the power-on flag stay
		begin
			start_case(n);
			reset_n <= '0';
			for i in 1 to 4 loop wait until rising_edge(clk); end loop;
			reset_n <= '1';
			for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		end reset;

		procedure colleen(d381, d382, d380 : std_logic_vector(7 downto 0)) is   -- the BIOS's hand-over, in its order
		begin
			w(x"D381", d381); w(x"D382", d382); w(x"D380", d380);
		end colleen;
	begin
		-- as the BIOS finds it: its own ROM at $C000-$CFFF and $D800-$FFFF, with its $5000 as the self test and
		-- SDX's bank 0 at $A000; RAM elsewhere, the board's I/O RAM under $D100-$D1BF and $D5xx-$D7xx
		reset("unlocked");
		mem(x"FFFC", x"1053FFC", SRC_OTHER);
		mem(x"C000", x"1050000", SRC_OTHER);
		mem(x"D800", x"1051800", SRC_OTHER);
		mem(x"5000", x"1051000", SRC_OTHER);
		mem(x"A000", x"1000000", SRC_OTHER);
		mem(x"0000", x"0000000", SRC_RAM);
		mem(x"4000", x"0004000", SRC_RAM);     -- the bank register is $FF, but the Axlon window needs Colleen
		x("00");
		mem(x"D100", x"000D100", SRC_RAM);
		none(x"D1C0");
		mem(x"D500", x"000D500", SRC_RAM);
		mem(x"D7FF", x"000D7FF", SRC_RAM);
		byte(x"D383", x"81");                  -- power-on flag, logic version 1
		byte(x"D384", x"80");
		byte(x"D013", x"01");                  -- TRIG3 from the board: SDX is "the cartridge"
		byte(x"D010", x"D0");                  -- GTIA itself
		byte(x"D40B", x"D4");
		none(x"D380");                         -- write only
		wnone(x"E000", x"55");                 -- the flash image is never written
		wnone(x"A000", x"55");
		wmem(x"0600", x"55", x"0000600");
		wmem(x"D100", x"55", x"000D100");
		cyc(x"D300", false, x"00");
		assert piard and md = x"D3" report "unlocked: $D300 is not the PIA" severity error;
		cyc(x"D383", false, x"00");
		assert not piard report "unlocked: a read of $D383 reached the PIA" severity error;
		cyc(x"D301", true, x"FF");
		assert piawr report "unlocked: the write of $D301 did not reach the PIA" severity error;
		cyc(x"D380", true, x"40");
		assert not piawr report "unlocked: the write of $D380 reached the PIA" severity error;
		cyc(x"D01D", true, x"00");
		assert gtiawr report "unlocked: the write of $D01D did not reach GTIA" severity error;
		-- the clock chip: the core's DS1305, here as well
		byte(x"D3E2", x"08");
		cyc(x"D3E2", true, x"01");
		assert ult and not piawr report "unlocked: the write of $D3E2 is not the clock chip's alone" severity error;
		cyc(x"D3E0", true, x"01");
		assert not ult report "unlocked: the write of $D3E0 reached the clock chip" severity error;
		w(x"D383", x"00");
		byte(x"D383", x"01");                  -- the flag cleared

		-- Colleen, 48K, everything off, locked: OS slot 0 at $D800-$FFFF, nothing at $C000
		reset("colleen_48k");
		colleen(x"00", x"20", x"92");
		mem(x"E000", x"1062000", SRC_OTHER);
		mem(x"D800", x"1061800", SRC_OTHER);
		mem(x"FFFF", x"1063FFF", SRC_OTHER);
		none(x"C000");
		none(x"CFFF");
		mem(x"5000", x"0005000", SRC_RAM);
		mem(x"A000", x"000A000", SRC_RAM);
		mem(x"BFFF", x"000BFFF", SRC_RAM);
		none(x"D100");
		none(x"D500");                         -- CCTL, no cartridge
		none(x"D600");
		none(x"D380");
		wnone(x"C000", x"55");
		wnone(x"CFFF", x"01");
		mem(x"4000", x"0004000", SRC_RAM);     -- Axlon off: the write above opens nothing
		w(x"D380", x"00");                     -- locked: dead
		w(x"D382", x"00");
		mem(x"E000", x"1062000", SRC_OTHER);
		byte(x"D384", x"90");                  -- bit 4: Colleen

		reset("colleen_slot2");
		colleen(x"00", x"20", x"9A");
		mem(x"E000", x"106A000", SRC_OTHER);
		reset("colleen_16k");
		colleen(x"00", x"20", x"90");
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		none(x"4000");
		none(x"8000");
		reset("colleen_32k");
		colleen(x"00", x"20", x"91");
		mem(x"7FFF", x"0007FFF", SRC_RAM);
		none(x"8000");
		reset("colleen_52k");
		colleen(x"00", x"20", x"93");
		mem(x"C000", x"000C000", SRC_RAM);
		mem(x"CFFF", x"000CFFF", SRC_RAM);
		reset("colleen_ioram");                -- I/O RAM left on, 52K: $D6xx-$D7xx are RAM, $D5xx still the cartridge's
		colleen(x"00", x"20", x"D3");
		mem(x"D600", x"000D600", SRC_RAM);
		none(x"D500");
		reset("colleen_ioram_48k");            -- 48K has no RAM above $BFFF, so no I/O RAM either: nothing there
		colleen(x"00", x"20", x"D2");
		none(x"D600");
		none(x"D500");

		-- Axlon: the window wakes in bank $FF (16K bank $3F of the 1 MB); $00 alone is main RAM
		reset("axlon");
		colleen(x"08", x"20", x"92");
		mem(x"4000", x"010C000", SRC_OTHER);
		x("01");
		wnone(x"CFFF", x"01");
		mem(x"4123", x"0014123", SRC_OTHER);
		x("01");
		wmem(x"7FFF", x"55", x"0017FFF");
		w(x"CFFF", x"02");                     -- the third extra bank: the one "Exp One Bank" names
		mem(x"4123", x"0018123", SRC_OTHER);
		x("11");
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		x("00");
		mem(x"E000", x"1062000", SRC_OTHER);   -- the flash is no bank
		x("00");
		w(x"CFFF", x"00");
		mem(x"4123", x"0004123", SRC_RAM);
		x("00");
		w(x"CFFF", x"40");
		mem(x"4123", x"0010123", SRC_OTHER);
		w(x"CFFE", x"01");                     -- not the register
		mem(x"4123", x"0010123", SRC_OTHER);
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		mem(x"8000", x"0008000", SRC_RAM);

		-- Mosaic: 4K at $C000 by the low six address bits of a write to $FFC0-$FFFF, banks 0-35
		reset("mosaic");
		colleen(x"00", x"30", x"92");
		none(x"C000");                         -- the register is $FF
		wnone(x"FFC5", x"00");
		mem(x"C123", x"0024123", SRC_OTHER);
		x("01");                               -- 16K bank 5 of the 1 MB (its first 4K)
		w(x"FFC2", x"00");
		mem(x"C123", x"0018123", SRC_OTHER);
		x("11");                               -- bank 2, the third
		w(x"FFC5", x"00");
		wmem(x"CFFF", x"55", x"0024FFF");
		mem(x"C123", x"0064123", SRC_OTHER);   -- $CFFF is the Axlon register's address too: its $55 is now the bank, 21
		w(x"FFE3", x"00");                     -- bank 35, the last
		mem(x"C123", x"009C123", SRC_OTHER);
		w(x"FFE4", x"00");
		none(x"C123");
		mem(x"4000", x"0004000", SRC_RAM);

		-- BASIC in Colleen mode: the flash's $5E000 where no cartridge holds RD5
		reset("basic");
		colleen(x"10", x"20", x"92");
		mem(x"A000", x"105E000", SRC_OTHER);
		mem(x"B123", x"105F123", SRC_OTHER);
		mem(x"9FFF", x"0009FFF", SRC_RAM);

		-- a cartridge, and BLK: until the BIOS has written $D0 to $D500 (loader on, I/O RAM off) S5 never comes
		reset("cart_blk");
		cart_select <= x"01";                  -- 8K at $A000
		colleen(x"00", x"20", x"92");
		mem(x"A000", x"000A000", SRC_RAM);     -- RD5 is high, BLK set: no cartridge, RAM
		reset("cart");
		w(x"D381", x"40"); w(x"D380", x"00");
		w(x"D500", x"50");
		w(x"D500", x"D0");
		colleen(x"00", x"20", x"92");
		cyc(x"A000", false, x"00");
		assert seen and sa(24 downto 13) = x"400" and tag = SRC_CART report "cart: $A000 is not the cartridge: " & hex(sa) & " tag " & hex(tag) severity error;
		cyc(x"BFFF", false, x"00");
		assert seen and sa(24 downto 13) = x"400" and sa(12 downto 0) = "1111111111111" and tag = SRC_CART report "cart: $BFFF is not the cartridge: " & hex(sa) severity error;
		mem(x"8000", x"0008000", SRC_RAM);
		cart_select <= x"21";                  -- 16K: RD4 too
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		cyc(x"8000", false, x"00");
		assert seen and sa(24 downto 14) = "01000000000" and tag = SRC_CART report "cart: $8000 is not the 16K cartridge: " & hex(sa) severity error;
		cart_select <= x"01";
		reset("cart_basic");                   -- BASIC on, cartridge in: the cartridge wins while RD5 is high
		w(x"D381", x"40"); w(x"D380", x"00"); w(x"D500", x"D0");
		colleen(x"10", x"20", x"92");
		cyc(x"A000", false, x"00");
		assert seen and sa(24 downto 13) = x"400" and tag = SRC_CART report "cart_basic: $A000 is not the cartridge: " & hex(sa) severity error;
		cart_select <= x"00";
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		mem(x"A000", x"105E000", SRC_OTHER);

		-- SpartaDOS X: its 8K bank by $D5E0, which no RESET clears; $80 = off
		reset("sdx");
		w(x"D380", x"00");
		wnone(x"D5E0", x"03");                 -- I/O RAM off: the write goes to the slot's CCTL and the register
		mem(x"A000", x"1006000", SRC_OTHER);
		byte(x"D5E0", x"03");                  -- CCTL is low for the read as well, and the board's byte is on the bus
		reset("sdx_kept");
		mem(x"B000", x"1007000", SRC_OTHER);
		w(x"D5E0", x"80");
		mem(x"A000", x"000A000", SRC_RAM);

		-- XL/XE map on the 800, 1088K: OS, self test, BASIC and banks by the board's own copy of PORTB
		reset("xl_1088k");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF");  -- all outputs, latch still 0: every pin 0 for a moment
		w(x"D303", x"04"); w(x"D301", x"FF");
		mem(x"E000", x"1072000", SRC_OTHER);
		mem(x"C000", x"1070000", SRC_OTHER);
		mem(x"D800", x"1071800", SRC_OTHER);
		mem(x"5000", x"0005000", SRC_RAM);
		mem(x"4000", x"0004000", SRC_RAM);
		byte(x"D013", x"00");                  -- no cartridge
		byte(x"D384", x"80");
		w(x"D301", x"7F");
		mem(x"5000", x"1071000", SRC_OTHER);
		w(x"D301", x"FE");
		mem(x"E000", x"000E000", SRC_RAM);
		mem(x"C000", x"000C000", SRC_RAM);
		wmem(x"E000", x"55", x"000E000");
		w(x"D301", x"FD");
		mem(x"A000", x"105E000", SRC_OTHER);
		w(x"D301", x"EF");                     -- PB4 = 0, every bank bit 1: bank $3F
		mem(x"4000", x"010C000", SRC_OTHER);
		mem(x"5000", x"010D000", SRC_OTHER);   -- no self test in an open bank: PB7 = 1 here
		x("01");
		w(x"D301", x"E3");                     -- PB3, PB2 = 0: bank $3C
		mem(x"4000", x"0100000", SRC_OTHER);
		x("01");
		w(x"D301", x"01");                     -- bank 0; PB7 = 0 is a bank bit here and switches no self test in
		mem(x"5000", x"0011000", SRC_OTHER);
		x("01");
		w(x"D301", x"09");                     -- PB3 alone: bank 2, the third
		mem(x"4000", x"0018000", SRC_OTHER);
		x("11");
		none(x"D500");                         -- CCTL (I/O RAM off)

		-- v0.6, the MMU's faults on the board. Its bank register's bit 2 held at 1 (FAULT_PB bit 2), Colleen
		-- with Axlon: bank n is bank n or 4, so 0-3 are 4-7 once more, and $00 is no longer main RAM
		FAULT_PB <= x"04";
		reset("axlon_sel_stuck");
		colleen(x"08", x"20", x"92");
		mem(x"4000", x"010C000", SRC_OTHER);   -- $FF from RESET, as without the fault
		w(x"CFFF", x"00");
		mem(x"4123", x"0020123", SRC_OTHER);   -- bank 4
		x("01");
		w(x"CFFF", x"02");
		mem(x"4123", x"0028123", SRC_OTHER);   -- bank 6, not the third
		x("01");
		w(x"CFFF", x"06");
		mem(x"4123", x"0028123", SRC_OTHER);   -- its own
		w(x"CFFF", x"40");
		mem(x"4123", x"0020123", SRC_OTHER);
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		reset("mosaic_sel_stuck");             -- Mosaic's register is the same flip-flops
		colleen(x"00", x"30", x"92");
		w(x"FFC1", x"00");
		mem(x"C123", x"0024123", SRC_OTHER);   -- bank 5, not 1
		w(x"FFC5", x"00");
		mem(x"C123", x"0024123", SRC_OTHER);
		-- the XL/XE map: the board's copy of port B's pins, each bit held
		reset("xl_sel_stuck");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"E3");                     -- PB3, PB2 = 0 asked: PB2 reads 1, bank $3D
		mem(x"4000", x"0104000", SRC_OTHER);
		w(x"D301", x"E7");
		mem(x"4000", x"0104000", SRC_OTHER);   -- the same bank: two are one
		w(x"D301", x"FF");
		mem(x"4000", x"0004000", SRC_RAM);     -- the window still closes
		FAULT_PB <= x"01";
		reset("xl_os_in");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FE");                     -- the OS asked out
		mem(x"E000", x"1072000", SRC_OTHER);
		mem(x"C000", x"1070000", SRC_OTHER);
		wnone(x"E000", x"55");                 -- and the RAM beneath can't be written
		FAULT_PB <= x"80";
		reset("xl_selftest_in");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FF");                     -- the self test asked out
		mem(x"5000", x"1071000", SRC_OTHER);
		mem(x"4FFF", x"0004FFF", SRC_RAM);
		mem(x"5800", x"0005800", SRC_RAM);
		FAULT_PB <= x"02";
		reset("xl_basic_in");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FF");                     -- BASIC asked out
		mem(x"A000", x"105E000", SRC_OTHER);
		mem(x"5000", x"0005000", SRC_RAM);
		FAULT_PB <= x"10";
		reset("xl_window_open");
		colleen(x"00", x"00", x"93");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FF");                     -- the window asked shut: bank $3F is in
		mem(x"4000", x"010C000", SRC_OTHER);
		x("01");
		w(x"D301", x"EB");                     -- and its bits still pick: bank $3E
		mem(x"4000", x"0108000", SRC_OTHER);
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		-- 576K, where ANTIC has a window of its own by PB5: without the fault first
		FAULT_PB <= x"00";
		reset("xl_576k_antic");
		colleen(x"00", x"00", x"92");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FF");
		amem(x"4000", x"0004000");
		x("00");
		w(x"D301", x"DF");                     -- PB5 = 0: ANTIC in bank $3F, the CPU in main RAM
		amem(x"4000", x"010C000");
		x("01");
		mem(x"4000", x"0004000", SRC_RAM);
		FAULT_PB <= x"20";
		reset("xl_antic_bank_on");
		colleen(x"00", x"00", x"92");
		w(x"D303", x"00"); w(x"D301", x"FF"); w(x"D303", x"04");
		w(x"D301", x"FF");                     -- ANTIC asked out of the bank
		amem(x"4000", x"010C000");
		x("01");
		mem(x"4000", x"0004000", SRC_RAM);
		FAULT_PB <= x"00";

		-- an Axlon card in the plain 800 (RAM 800 = 4MB(Axlon)): bank n of the card is SDRAM bank 4 + n
		reset("axlon_800");
		ram_select <= "0101";
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		w(x"CFFF", x"00");
		mem(x"4123", x"0010123", SRC_OTHER);
		x("01");
		w(x"CFFF", x"02");
		mem(x"4123", x"0018123", SRC_OTHER);
		x("11");
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		x("00");
		mem(x"8000", x"0008000", SRC_RAM);
		x("00");
		FAULT_PB <= x"04";                     -- the register's bit 2 held at 1
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		mem(x"4123", x"0028123", SRC_OTHER);   -- bank 6 for 2
		x("01");
		w(x"CFFF", x"00");
		mem(x"4123", x"0020123", SRC_OTHER);   -- 4 for 0
		w(x"CFFF", x"04");
		mem(x"4123", x"0020123", SRC_OTHER);
		w(x"CFFF", x"FB");
		mem(x"4123", x"040C123", SRC_OTHER);   -- $FF for $FB
		FAULT_PB <= x"B3";                     -- the other five bits are port B's, not this register's
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		w(x"CFFF", x"00");
		mem(x"4123", x"0010123", SRC_OTHER);
		FAULT_PB <= x"00";

		-- and on an XL/XE (RAM XL = 4MB(Axlon)): the register at $CFFF while the OS is in, the same bit held
		reset("axlon_xl");
		m800 <= '0';
		ram_select <= "0111";
		PORTB <= x"FF";
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		w(x"CFFF", x"02");
		mem(x"4123", x"0018123", SRC_OTHER);
		x("11");
		mem(x"3FFF", x"0003FFF", SRC_RAM);
		x("00");
		FAULT_PB <= x"04";
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		mem(x"4123", x"0028123", SRC_OTHER);
		x("01");
		w(x"CFFF", x"00");
		mem(x"4123", x"0020123", SRC_OTHER);
		FAULT_PB <= x"00";
		m800 <= '1';
		PORTB <= x"00";

		-- the control: another RAM size is the plain 800 again
		reset("incognito_off");
		ram_select <= "0011";
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		mem(x"E000", x"070A000", SRC_OSROM);
		none(x"C000");
		byte(x"D013", x"D0");
		mem(x"4000", x"0004000", SRC_RAM);
		x("10");       -- (v0.9: a memory board's RAM above 16K)

		report "tb_decoder_incog: PASS";
		running <= false;
		wait;
	end process;

end sim;
