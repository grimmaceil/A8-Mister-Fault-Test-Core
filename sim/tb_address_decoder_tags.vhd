---------------------------------------------------------------------------
-- tb_address_decoder_tags.vhd: self-checking testbench for READ_SOURCE,
-- the read-source tag of address_decoder (the Atari800_Faults test core).
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- Notation ($ = hex):
--   tag(a) = t   hold CPU_FETCH '1', CPU_WRITE_N '1' and CPU_ADDR a until
--                MEMORY_READY_CPU = '1': READ_SOURCE = t in that cycle.
--                No MEMORY_READY_CPU in 64 clocks fails.
--   xtag(a, x)   tag(a, "other") with READ_XRAM = x in that cycle: "01" a
--                byte of an extra 16K bank (SDRAM bank 4 up), "11" of the
--                third of them (bank 6); xnone(a, t): tag(a, t) with "00"
--   settle       4 clocks, after a change of PORTB or a mode input
-- The SDRAM answers each clock of SDRAM_REQUEST = '1' with
-- SDRAM_REQUEST_COMPLETE = '1' on the next clock, SDRAM_DATA $000000A5.
-- The decoder writes its tags as literals; t is fault_inject_pkg's SRC_x,
-- so the two can't drift apart. Inputs change just after a rising edge;
-- outputs are checked at the falling edge. The first failed check stops
-- the run (GHDL --assert-level=error); a full run ends with
-- "tb_address_decoder_tags: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_address_decoder_tags is
end tb_address_decoder_tags;

architecture sim of tb_address_decoder_tags is
	constant PERIOD : time := 10 ns;

	signal clk     : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';

	-- the bus masters: only the CPU reads
	signal CPU_ADDR    : std_logic_vector(15 downto 0) := x"0000";
	signal CPU_FETCH   : std_logic := '0';
	signal CPU_WRITE_N : std_logic := '1';

	-- the mode inputs
	signal PORTB            : std_logic_vector(7 downto 0) := x"00";
	signal atari800mode     : std_logic := '1';
	signal atari800mode_16k : std_logic := '0';
	signal ram_select       : std_logic_vector(3 downto 0) := "0011";
	signal cart_select      : std_logic_vector(7 downto 0) := x"00";
	signal DRIVE_POKEY_DATA : std_logic := '1';

	-- the SDRAM
	signal SDRAM_REQUEST          : std_logic;
	signal SDRAM_REQUEST_COMPLETE : std_logic := '0';

	-- what the tags are read with
	signal MEMORY_READY_CPU : std_logic;
	signal READ_SOURCE      : std_logic_vector(2 downto 0);
	signal READ_XRAM        : std_logic_vector(1 downto 0);

	-- "$" + hex digits, X for a nibble with a metavalue
	function hex(v : std_logic_vector) return string is
		constant n      : natural := (v'length + 3) / 4;
		constant digits : string(1 to 16) := "0123456789ABCDEF";
		variable x      : std_logic_vector(n*4-1 downto 0) := (others => '0');
		variable nib    : std_logic_vector(3 downto 0);
		variable s      : string(1 to n);
	begin
		x(v'length-1 downto 0) := v;
		for i in 0 to n-1 loop
			nib := x(4*(n-1-i)+3 downto 4*(n-1-i));
			if is_x(nib) then
				s(i+1) := 'X';
			else
				s(i+1) := digits(to_integer(unsigned(nib))+1);
			end if;
		end loop;
		return "$" & s;
	end hex;

	function bin(v : std_logic_vector) return string is
		variable s : string(1 to v'length);
		variable k : natural := 1;
	begin
		for i in v'range loop
			s(k) := std_logic'image(v(i))(2);
			k := k + 1;
		end loop;
		return s;
	end bin;

begin

	dut : entity work.address_decoder
	generic map (low_memory => 0, system => 0, sdram_start_bank => 0)
	port map (
		CLK                    => clk,
		CPU_ADDR               => CPU_ADDR,
		CPU_FETCH              => CPU_FETCH,
		CPU_WRITE_N            => CPU_WRITE_N,
		CPU_WRITE_DATA         => x"00",
		ANTIC_ADDR             => x"0000",
		ANTIC_FETCH            => '0',
		DMA_ADDR               => (others => '0'),
		DMA_FETCH              => '0',
		DMA_READ_ENABLE        => '0',
		DMA_32BIT_WRITE_ENABLE => '0',
		DMA_16BIT_WRITE_ENABLE => '0',
		DMA_8BIT_WRITE_ENABLE  => '0',
		DMA_WRITE_DATA         => (others => '0'),
		VBXE_SWITCH            => '0',
		ROM_DATA               => x"01",
		GTIA_DATA              => x"D0",
		CACHE_GTIA_DATA        => x"D0",
		POKEY_DATA             => x"D2",
		CACHE_POKEY_DATA       => x"D2",
		DRIVE_POKEY_DATA       => DRIVE_POKEY_DATA,
		ANTIC_DATA             => x"D4",
		CACHE_ANTIC_DATA       => x"D4",
		PIA_DATA               => x"D3",
		RAM_DATA               => x"0002",
		PBI_DATA               => x"03",
		ULTIME_DATA            => x"04",
		PBI_TAKEOVER           => '0',
		PBI_RELEASE            => '0',
		RAM_REQUEST_COMPLETE   => '0',
		ROM_REQUEST_COMPLETE   => '0',
		PBI_REQUEST_COMPLETE   => '0',
		PORTB                  => PORTB,
		reset_n                => reset_n,
		rom_in_ram             => '1',
		atari800mode           => atari800mode,
		atari800mode_16k       => atari800mode_16k,
		pbi_rom_mode           => '0',
		xex_loader_mode        => '0',
		cart_select            => cart_select,
		cart2_select           => x"00",
		ram_select             => ram_select,
		CART_RD5               => '0',
		PBI_MPD_N              => '1',
		MEMORY_DATA            => open,
		READ_SOURCE            => READ_SOURCE,
		READ_XRAM              => READ_XRAM,
		MEMORY_READY_ANTIC     => open,
		MEMORY_READY_DMA       => open,
		MEMORY_READY_CPU       => MEMORY_READY_CPU,
		SDRAM_REQUEST          => SDRAM_REQUEST,
		SDRAM_REQUEST_COMPLETE => SDRAM_REQUEST_COMPLETE,
		SDRAM_DATA             => x"000000A5",
		freezer_enable         => '0',
		freezer_activate       => '0'
	);

	clkgen : process
	begin
		while running loop
			clk <= '0';
			wait for PERIOD / 2;
			clk <= '1';
			wait for PERIOD / 2;
		end loop;
		wait;
	end process;

	-- each clock of SDRAM_REQUEST = '1' is answered on the next clock
	sdram : process
	begin
		wait until rising_edge(clk);
		SDRAM_REQUEST_COMPLETE <= SDRAM_REQUEST;
	end process;

	stim : process
		variable cname : line;

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure clocks(n : natural) is
		begin
			for i in 1 to n loop
				wait until rising_edge(clk);
			end loop;
		end clocks;

		procedure settle is
		begin
			clocks(4);
		end settle;

		variable xr : std_logic_vector(1 downto 0);   -- READ_XRAM in the last tag()'s cycle

		procedure tag(a : std_logic_vector(15 downto 0); t : std_logic_vector(2 downto 0)) is
			variable n : natural := 0;
		begin
			wait until rising_edge(clk);
			CPU_ADDR <= a;
			CPU_FETCH <= '1';
			CPU_WRITE_N <= '1';
			loop
				wait until falling_edge(clk);
				exit when MEMORY_READY_CPU = '1';
				n := n + 1;
				if n = 64 then
					assert false
						report cname.all & ": tag(" & hex(a) & "): no MEMORY_READY_CPU in 64 clocks"
						severity error;
					exit;
				end if;
			end loop;
			assert READ_SOURCE = t
				report cname.all & ": tag(" & hex(a) & ") expected " & bin(t) & ", saw " & bin(READ_SOURCE)
				severity error;
			xr := READ_XRAM;
			wait until rising_edge(clk);
			CPU_FETCH <= '0';
		end tag;

		procedure xnone(a : std_logic_vector(15 downto 0); t : std_logic_vector(2 downto 0)) is
		begin
			tag(a, t);
			assert xr = "00" report cname.all & ": " & hex(a) & ": READ_XRAM " & bin(xr) & ", not 00" severity error;
		end xnone;

		procedure xtag(a : std_logic_vector(15 downto 0); x : std_logic_vector(1 downto 0)) is
		begin
			tag(a, SRC_OTHER);
			assert xr = x report cname.all & ": " & hex(a) & ": READ_XRAM " & bin(xr) & ", not " & bin(x) severity error;
		end xtag;

	begin
		reset_n <= '0';
		clocks(4);
		reset_n <= '1';
		settle;

		-- the 800, 48K: RAM to $BFFF, nothing at $C000-$CFFF
		start_case("tags_800_48k");
		tag(x"0000", SRC_RAM);
		tag(x"BFFF", SRC_RAM);
		tag(x"C000", SRC_EMPTY);
		tag(x"CFFF", SRC_EMPTY);
		tag(x"D000", SRC_OTHER);  -- GTIA
		tag(x"D100", SRC_EMPTY);
		tag(x"D20A", SRC_OTHER);  -- POKEY
		tag(x"D300", SRC_OTHER);  -- PIA
		tag(x"D40B", SRC_OTHER);  -- ANTIC
		tag(x"D500", SRC_EMPTY);
		tag(x"D600", SRC_EMPTY);
		tag(x"D800", SRC_OSROM);
		tag(x"E000", SRC_OSROM);
		tag(x"FFFF", SRC_OSROM);

		-- POKEY not driving the bus: the decoder's own empty read
		start_case("tags_pokey_undriven");
		DRIVE_POKEY_DATA <= '0';
		settle;
		tag(x"D20A", SRC_EMPTY);
		DRIVE_POKEY_DATA <= '1';
		settle;

		-- the 800, 32K: nothing from $8000
		start_case("tags_800_32k");
		ram_select <= "0010";
		settle;
		tag(x"7FFF", SRC_RAM);
		tag(x"8000", SRC_EMPTY);
		tag(x"BFFF", SRC_EMPTY);

		-- the 800, 48K, an 8K cartridge at $A000 (RD5)
		start_case("tags_800_cart8k");
		ram_select <= "0011";
		cart_select <= "00000001";
		settle;
		tag(x"A000", SRC_CART);
		tag(x"BFFF", SRC_CART);
		tag(x"9FFF", SRC_RAM);
		cart_select <= x"00";
		settle;

		-- the 800, 48K, a 16K cartridge at $8000 (RD4 and RD5)
		start_case("tags_800_cart16k");
		ram_select <= "0011";
		cart_select <= "00100001";
		settle;
		tag(x"8000", SRC_CART);
		tag(x"9FFF", SRC_CART);
		tag(x"A000", SRC_CART);
		cart_select <= x"00";
		settle;

		-- an XL, 64K: PORTB picks OS ROM, self-test and BASIC or RAM
		start_case("tags_xl_64k");
		atari800mode <= '0';
		ram_select <= "0000";
		PORTB <= x"FF";
		settle;
		tag(x"0000", SRC_RAM);
		tag(x"5000", SRC_RAM);
		tag(x"A000", SRC_RAM);
		tag(x"C000", SRC_OSROM);
		tag(x"D800", SRC_OSROM);
		tag(x"E000", SRC_OSROM);
		tag(x"FFFF", SRC_OSROM);
		PORTB <= x"7F";           -- bit 7 = 0: self-test ROM at $5000
		settle;
		tag(x"5000", SRC_OSROM);
		PORTB <= x"FE";           -- bit 0 = 0: RAM under the OS ROM
		settle;
		tag(x"C000", SRC_RAM);
		tag(x"D800", SRC_RAM);
		tag(x"E000", SRC_RAM);
		PORTB <= x"FD";           -- bit 1 = 0: BASIC at $A000
		settle;
		tag(x"A000", SRC_OTHER);

		-- a 130XE, 128K: the CPU in an extended bank is not the base 64K
		start_case("tags_xe_extended");
		ram_select <= "0001";
		PORTB <= x"E3";           -- bit 4 = 0, bits 3-2 = 00: the CPU sees extended bank 0 at $4000
		settle;
		tag(x"4000", SRC_OTHER);
		tag(x"3FFF", SRC_RAM);

		-- v0.6: READ_XRAM, the extra banks' own tag. A 130XE's four are SDRAM banks 4-7 by PB3, PB2
		start_case("xram_130xe");
		xtag(x"4000", "01");      -- $E3: the first
		xtag(x"7FFF", "01");
		xnone(x"3FFF", SRC_RAM);
		xnone(x"8000", SRC_RAM);
		xnone(x"D20A", SRC_OTHER);
		xnone(x"E000", SRC_OSROM);
		PORTB <= x"EB";           -- the third: "Exp One Bank"
		settle;
		xtag(x"4000", "11");
		xtag(x"7FFF", "11");
		xnone(x"3FFF", SRC_RAM);
		PORTB <= x"EF";
		settle;
		xtag(x"4000", "01");
		PORTB <= x"FB";           -- the window shut
		settle;
		xnone(x"4000", SRC_RAM);
		PORTB <= x"6B";           -- the third bank open and the self-test in: the ROM's byte is the ROM's tag
		settle;
		tag(x"5000", SRC_OSROM);
		xtag(x"4FFF", "11");
		xtag(x"5800", "11");
		-- 320K Rambo: bank = PB6, PB5, PB3, PB2
		start_case("xram_320k");
		ram_select <= "0011";
		PORTB <= x"8B";           -- 0010: the third
		settle;
		xtag(x"4000", "11");
		PORTB <= x"AB";           -- 0110: the seventh
		settle;
		xtag(x"4000", "01");
		PORTB <= x"83";
		settle;
		xtag(x"4000", "01");
		-- 1088K: bank = PB7-PB5, PB3-PB1
		start_case("xram_1088k");
		ram_select <= "0110";
		PORTB <= x"05";           -- 000 010: the third
		settle;
		xtag(x"4000", "11");
		PORTB <= x"ED";           -- 111 110
		settle;
		xtag(x"4000", "01");
		-- no extra bank: 64K, and the plain 800
		start_case("xram_none");
		ram_select <= "0000";
		PORTB <= x"EB";
		settle;
		xnone(x"4000", SRC_RAM);
		atari800mode <= '1';
		ram_select <= "0011";
		settle;
		xnone(x"3FFF", SRC_RAM);
		tag(x"4000", SRC_RAM);    -- v0.9: above 16K it is a memory board's, "Exp RAM Weak Power"'s: "10"
		assert xr = "10" report "xram_none: a memory board's RAM isn't tagged" severity error;
		xnone(x"C000", SRC_EMPTY);
		xnone(x"E000", SRC_OSROM);

		report "tb_address_decoder_tags: PASS";
		running <= false;
		wait;
	end process;

end sim;
