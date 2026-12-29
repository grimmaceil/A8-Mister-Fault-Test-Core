---------------------------------------------------------------------------
-- tb_decoder_boards.vhd: every RAM setting of the menu (RAM XL, RAM 800,
-- RAM Board) against its real board's documented banking, in the address
-- decoder with a memory that keeps bytes.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only (the notice in
-- tb_address_decoder_tags.vhd).
---------------------------------------------------------------------------
-- bank_of is the boards' documentation as a function: what $4000 (a
-- Mosaic's: $C000) must reach for a value of the bank register, for the
-- CPU and for ANTIC. The sources are named in docs/FAULTS-MENU.md, "The
-- RAM expansions". For each setting:
--   own byte  every one of the register's 256 values, from the top down,
--             writes its bank's own two bytes, at the window's first and
--             last cell; then all 256 are read back, as the CPU and as
--             ANTIC. A bank that is another's, or main RAM, reads wrong
--   count     the banks reached outside main RAM are the board's number
--   main RAM  $0000, $3FFF, $8000, $BFFF and (where the board has it) the
--             RAM under the window keep their bytes through all of that
--   tags      READ_XRAM: "01" an extra bank, "11" the one of "Exp One
--             Bank" (FAULTS-MENU.md says which value that is), "00" main
--   select    with "Exp Bank Select Stuck" (FAULT_PB bit 2; port B's own
--             line for the XL/XE) two banks are one: the count halves
--   self-test at $5000 with port B bit 7 at 0, for both masters
-- Then the registers' addresses, a Mosaic's off, and "10", the tag of a
-- memory board's RAM above 16K. A full run ends with
-- "tb_decoder_boards: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_decoder_boards is
end tb_decoder_boards;

architecture sim of tb_decoder_boards is
	constant PERIOD : time := 10 ns;
	signal clk     : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';

	signal cpu_a, antic_a : std_logic_vector(15 downto 0) := x"0000";
	signal cpu_f, antic_f, wr_n : std_logic := '0';
	signal cpu_d, portb, fpb : std_logic_vector(7 downto 0) := x"00";
	signal m800, m16k : std_logic := '0';
	signal ram, board : std_logic_vector(2 downto 0) := "000";
	signal rdy_c, rdy_a, sd_req, sd_we, sd_done : std_logic := '0';
	signal sd_a : std_logic_vector(24 downto 0);
	signal sd_q, md, wd : std_logic_vector(31 downto 0) := (others => '0');
	signal src : std_logic_vector(2 downto 0);
	signal xr  : std_logic_vector(1 downto 0);

	type mem_t is array (0 to 2**23 - 1) of natural range 0 to 255;   -- 8 MB: the Atari's RAM (4 MB + 64K) and the ROMs
	shared variable mem : mem_t := (others => 16#EE#);

	constant MAIN : natural := 1;                                      -- $4000-$7FFF of the main 64K is SDRAM bank 1

	-- the settings: machine, the menu line's value, RAM Board's, the extra banks, how many with a bank select stuck,
	-- the register's value that is "Exp One Bank"
	type kind_t is (K128, C320, R320, C576, R576, M1, AXXL, R256, N256, N4, H576, AX800, A128, A256, A1M, MOS, CLA, BYR);
	type set_t is record
		k : kind_t; m800 : std_logic; ram, board : natural; banks, stuck, third : natural;
	end record;
	type sets_t is array (natural range <>) of set_t;
	constant SETS : sets_t := (
		(K128,  '0', 1, 0,   4,   2, 16#EB#), (C320,  '0', 2, 0,  16,   8, 16#2B#), (R320,  '0', 3, 0,  16,   8, 16#8B#),
		(C576,  '0', 4, 0,  32,  16, 16#25#), (R576,  '0', 5, 0,  32,  16, 16#85#), (M1,    '0', 6, 0,  64,  32, 16#05#),
		(AXXL,  '0', 7, 0, 256, 128, 2),
		(R256,  '0', 0, 1,  12,   6, 16#AB#), (N256,  '0', 0, 2,  12,   6, 16#8B#), (N4,    '0', 0, 3, 256, 128, 2),
		(H576,  '0', 0, 4,  32,  16, 16#0B#),
		(AX800, '1', 5, 0, 256, 128, 2),      (MOS,   '1', 0, 1,   4,   2, 2),      (CLA,   '1', 0, 2,   1,   1, 1),
		(A128,  '1', 0, 3,   8,   4, 2),      (A256,  '1', 0, 4,  16,   8, 2),      (A1M,   '1', 0, 5,  64,  32, 2),
		(BYR,   '1', 0, 6,  15,   8, 2));     -- (Byrd's select bit 2 stuck: values 4-7 and 12-15, no main RAM)

	-- the SDRAM bank at $4000 (MOS: at $C000) for register value v: 4 + the board's bank number, or the main bank
	function bank_of(k : kind_t; v : natural; antic : boolean) return natural is
		variable b : std_logic_vector(7 downto 0);
		variable shut : boolean;
		variable n : natural;
		function num(s : std_logic_vector) return natural is
		begin
			return to_integer(unsigned(s));
		end num;
	begin
		b := std_logic_vector(to_unsigned(v, 8));
		shut := b(4) = '1';                                            -- the window by bit 4, ANTIC's with the CPU's ...
		if antic and (k = K128 or k = C320 or k = C576) then
			shut := b(5) = '1';                                        -- ... or by bit 5: Atari's 130XE and Compy Shop
		elsif antic and k = N256 then
			shut := true;                                              -- ... or never: ANTIC stays in main RAM
		end if;
		case k is
			when K128 => n := num(b(3 downto 2));
			when C320 => n := num(b(7 downto 6) & b(3 downto 2));
			when R320 => n := num(b(6 downto 5) & b(3 downto 2));
			when C576 => n := num(b(7 downto 6) & b(3 downto 1));
			when R576 => n := num(b(6 downto 5) & b(3 downto 1));
			when M1   => n := num(b(7 downto 5) & b(3 downto 1));
			when H576 => n := num(b(7 downto 5) & b(3 downto 2));
			when R256 =>                                               -- ICD: a 64K machine's chips changed for 256K ones:
				if shut then return MAIN; end if;                      -- the $8x group is the main 64K's own four blocks
				return num(b(6 downto 5) & b(3 downto 2));
			when N256 =>
				if shut or b(6 downto 5) = "01" then return MAIN; end if;   -- (its main group, $Ax: taken as shut)
				return num(b(6) & not b(5) & b(3 downto 2));           -- (4 to 15: its twelve)
			when AXXL | AX800 | N4 => return 4 + v;                    -- 256 banks, always one of them
			when A128 => return 4 + v mod 8;
			when A256 => return 4 + v mod 16;
			when A1M  => return 4 + v mod 64;
			when MOS  => return 4 + v mod 4;
			when CLA  =>
				if v mod 2 = 1 then return 6; end if;                  -- the one bank, at bank 6: "Exp One Bank"
				return MAIN;
			when BYR  =>
				if v mod 16 = 0 then return MAIN; end if;
				return 4 + v mod 16;
		end case;
		if shut then return MAIN; end if;
		return 4 + n;
	end bank_of;
begin
	dut : entity work.address_decoder
	generic map (low_memory => 0, system => 0, sdram_start_bank => 0)
	port map (CLK => clk, CPU_ADDR => cpu_a, CPU_FETCH => cpu_f, CPU_WRITE_N => wr_n, CPU_WRITE_DATA => cpu_d,
		ANTIC_ADDR => antic_a, ANTIC_FETCH => antic_f, DMA_ADDR => (others => '0'), DMA_FETCH => '0', DMA_READ_ENABLE => '0',
		DMA_32BIT_WRITE_ENABLE => '0', DMA_16BIT_WRITE_ENABLE => '0', DMA_8BIT_WRITE_ENABLE => '0', DMA_WRITE_DATA => (others => '0'),
		ROM_DATA => x"01", GTIA_DATA => x"D0", CACHE_GTIA_DATA => x"D0", POKEY_DATA => x"D2", CACHE_POKEY_DATA => x"D2",
		DRIVE_POKEY_DATA => '1', ANTIC_DATA => x"D4", CACHE_ANTIC_DATA => x"D4", PIA_DATA => x"D3", RAM_DATA => x"0002",
		PBI_DATA => x"03", ULTIME_DATA => x"04", PBI_TAKEOVER => '0', PBI_RELEASE => '0',
		RAM_REQUEST_COMPLETE => '0', ROM_REQUEST_COMPLETE => '0', PBI_REQUEST_COMPLETE => '0',
		PORTB => portb, reset_n => reset_n, rom_in_ram => '1', atari800mode => m800, atari800mode_16k => m16k,
		cart_select => x"00", cart2_select => x"00", ram_select => ram, ram_board => board, CART_RD5 => '0', PBI_MPD_N => '1',
		MEMORY_DATA => md, READ_SOURCE => src, READ_XRAM => xr, FAULT_PB => fpb,
		MEMORY_READY_ANTIC => rdy_a, MEMORY_READY_CPU => rdy_c,
		SDRAM_ADDR => sd_a, SDRAM_WRITE_EN => sd_we, SDRAM_REQUEST => sd_req, SDRAM_REQUEST_COMPLETE => sd_done,
		SDRAM_DATA => sd_q, WRITE_DATA => wd, freezer_enable => '0', freezer_activate => '0');

	clkgen : process
	begin
		while running loop
			clk <= '0'; wait for PERIOD / 2;
			clk <= '1'; wait for PERIOD / 2;
		end loop;
		wait;
	end process;

	-- the SDRAM answers one clock after the request
	process
		variable a : natural;
	begin
		wait until rising_edge(clk);
		sd_done <= sd_req;
		if sd_req = '1' then
			a := to_integer(unsigned(sd_a(22 downto 0)));
			if sd_we = '1' then mem(a) := to_integer(unsigned(wd(7 downto 0))); end if;
			sd_q <= x"000000" & std_logic_vector(to_unsigned(mem(a), 8));
		end if;
	end process;

	stim : process
		variable s : set_t;
		variable q : natural;                    -- the last read's byte, its source and its tag
		variable qs : std_logic_vector(2 downto 0);
		variable qx : std_logic_vector(1 downto 0);
		variable b, n, w : natural;
		variable seen : std_logic_vector(0 to 511);

		procedure bus_cycle(a : natural; d : integer; antic : boolean) is   -- d < 0: a read
		begin
			wait until rising_edge(clk);
			if antic then
				antic_a <= std_logic_vector(to_unsigned(a, 16)); antic_f <= '1';
			else
				cpu_a <= std_logic_vector(to_unsigned(a, 16)); cpu_f <= '1'; wr_n <= '1';
				if d >= 0 then wr_n <= '0'; cpu_d <= std_logic_vector(to_unsigned(d, 8)); end if;
			end if;
			for i in 1 to 8 loop
				wait until falling_edge(clk);
				exit when rdy_c = '1' or rdy_a = '1';
				assert i < 8 report kind_t'image(s.k) & ": no answer at " & natural'image(a) severity error;
			end loop;
			q := to_integer(unsigned(md(7 downto 0))); qs := src; qx := xr;
			wait until rising_edge(clk);
			cpu_f <= '0'; antic_f <= '0'; wr_n <= '1';
		end bus_cycle;
		procedure poke(a, d : natural) is begin bus_cycle(a, d, false); end poke;
		procedure peek(a : natural; antic : boolean := false) is begin bus_cycle(a, -1, antic); end peek;

		-- the board's register = v, as its owner's program does it
		procedure choose(v : natural) is
		begin
			case s.k is
				when AXXL => poke(16#CFFF#, v);
				when AX800 | A128 | A256 | A1M => poke(16#CFC0# + v mod 64, v);        -- $CFC0-$CFFF
				when MOS => poke(16#FFC0# + v mod 4, 255 - v);                         -- the address counts, never the data
				when CLA | BYR => poke(16#D700# + (v * 5) mod 256, v);                  -- any address of the page
				when others => portb <= std_logic_vector(to_unsigned(v, 8)) or fpb;    -- (fault_inject holds port B's own line)
			end case;
			wait until rising_edge(clk);
		end choose;
		procedure is_byte(want : natural; what : string) is
		begin
			assert q = want report kind_t'image(s.k) & ": " & what & ": read " & natural'image(q) & ", not " & natural'image(want) severity error;
		end is_byte;
		function own(bk, cell : natural) return natural is                             -- a bank's own two bytes: 260 banks,
		begin                                                                         -- so the second says the high bits too
			if cell = 0 then return bk mod 256; end if;
			return (bk / 4 + 128 * (bk mod 2) + 7) mod 256;
		end own;
		procedure mains(what : string) is
		begin
			portb <= x"FF"; wait until rising_edge(clk);                              -- (BASIC out of $A000)
			peek(16#0000#); is_byte(16#51#, what & " $0000"); peek(16#3FFF#); is_byte(16#52#, what & " $3FFF");
			peek(16#8000#); is_byte(16#53#, what & " $8000"); peek(16#BFFF#); is_byte(16#54#, what & " $BFFF");
		end mains;
		procedure init(x : set_t) is
		begin
			s := x;
			m800 <= s.m800; m16k <= '0'; ram <= std_logic_vector(to_unsigned(s.ram, 3)); board <= std_logic_vector(to_unsigned(s.board, 3));
			portb <= x"FF"; fpb <= x"00"; reset_n <= '0';
			wait until rising_edge(clk); wait until rising_edge(clk);
			reset_n <= '1';
			wait until rising_edge(clk);
		end init;
		-- the banks outside main RAM that values 0-255 reach at the window's first cell
		procedure count(want : natural; what : string) is
		begin
			seen := (others => '0');
			for v in 0 to 255 loop
				choose(v); peek(w);
				seen(to_integer(unsigned(sd_a(22 downto 14)))) := '1';
			end loop;
			n := 0;
			for i in 4 to 511 loop
				if seen(i) = '1' then n := n + 1; end if;
			end loop;
			assert n = want report kind_t'image(s.k) & ": " & what & ": " & natural'image(n) & " banks, not " & natural'image(want) severity error;
		end count;
	begin
		for i in SETS'range loop
			init(SETS(i));
			w := 16#4000#;
			if s.k = MOS then w := 16#C000#; end if;
			poke(16#0000#, 16#51#); poke(16#3FFF#, 16#52#); poke(16#8000#, 16#53#); poke(16#BFFF#, 16#54#);
			for v in 255 downto 0 loop
				b := bank_of(s.k, v, false);
				choose(v);
				if b >= 4 then                                         -- (main RAM's cells have the bytes above)
					poke(w, own(b, 0)); poke(w + 16#FFF#, own(b, 1));
					if s.k /= MOS then poke(w + 16#3FFF#, own(b, 1)); end if;
				end if;
			end loop;
			mains("main RAM after the banks' writes");
			if s.k /= AXXL and s.k /= AX800 and s.k /= A128 and s.k /= A256 and s.k /= A1M and s.k /= N4 and s.k /= MOS then
				portb <= x"FF"; if s.m800 = '1' then choose(0); end if;
				poke(16#4000#, own(MAIN, 0)); poke(16#7FFF#, own(MAIN, 1));   -- the RAM under the window
			end if;
			for v in 0 to 255 loop
				choose(v);
				for m in 0 to 1 loop
					b := bank_of(s.k, v, m = 1);
					if b >= 4 or b = MAIN then
						peek(w, m = 1); is_byte(own(b, 0), "value " & natural'image(v) & " master " & natural'image(m));
						if b = MAIN then
							assert qx = "00" and qs = "001" report kind_t'image(s.k) & ": main RAM's tag, value " & natural'image(v) severity error;
						else
							assert qs = "000" and qx(0) = '1' report kind_t'image(s.k) & ": no extra bank's tag, value " & natural'image(v) severity error;
							assert (qx(1) = '1') = (b = 6) report kind_t'image(s.k) & ": the one bank's tag, value " & natural'image(v) severity error;
						end if;
						if s.k = MOS then peek(w + 16#FFF#, m = 1); else peek(w + 16#3FFF#, m = 1); end if;
						is_byte(own(b, 1), "last cell, value " & natural'image(v) & " master " & natural'image(m));
					else                                               -- a 256K Rambo's $8x group: main RAM through the window
						peek(16#4000#, m = 1);
						if b = 0 then is_byte(16#51#, "main bank 1 in the window"); end if;
						if b = 2 then is_byte(16#53#, "main bank 3 in the window"); end if;
						assert qx = "00" and qs = "001" report kind_t'image(s.k) & ": main RAM's tag in the window" severity error;
					end if;
				end loop;
			end loop;
			choose(s.third); peek(w);
			assert qx = "11" report kind_t'image(s.k) & ": value " & natural'image(s.third) & " is not Exp One Bank" severity error;
			mains("main RAM at the end");
			count(s.banks, "the count");
			fpb <= x"04"; wait until rising_edge(clk);
			count(s.stuck, "a select stuck");
			fpb <= x"00";

			-- the self-test ROM ($5000-$57FF, bit 7 at 0, the OS in): under each combination of bits 4 and 5
			if s.m800 = '0' then
				choose(0);
				for v in 0 to 3 loop
					portb <= "00" & std_logic_vector(to_unsigned(v, 2)) & "1111";
					wait until rising_edge(clk);
					for m in 0 to 1 loop
						peek(16#5000#, m = 1);
						case s.k is
							when C320 | C576 => b := 0; if v = 3 then b := 1; end if;     -- bit 7 is a bank's: off while EITHER window is open
							when M1 | H576   => b := v mod 2;                             -- ... while the one window is open
							when N4          => b := 0;                                   -- bit 7 has no line to the MMU
							when others      => b := 1;                                   -- stock
						end case;
						assert (qs = "010") = (b = 1)
							report kind_t'image(s.k) & ": the self-test, bits 5-4 " & natural'image(v) & ", master " & natural'image(m) severity error;
					end loop;
				end loop;
			end if;
			-- a Newell 4 MB has all of port B: the OS stays in at bit 0 = 0, BASIC out at bit 1 = 0
			if s.k = N4 then
				portb <= x"00"; wait until rising_edge(clk);
				peek(16#E000#); assert qs = "010" report "N4: the OS went" severity error;
				peek(16#C000#); assert qs = "010" report "N4: the OS went at $C000" severity error;
				peek(16#A000#); assert qs = "001" report "N4: BASIC came" severity error;
			end if;
			report kind_t'image(s.k) & ": " & natural'image(s.banks) & " extra banks";
		end loop;

		-- the registers' addresses
		init(SETS(14)); assert s.k = A128 severity failure;            -- Axlon: the low copy too; $CFBF and $D7FF are nobody's
		choose(3); poke(16#0FD5#, 5); peek(16#4000#); is_byte(own(9, 0), "the register's low copy");
		poke(16#CFBF#, 1); poke(16#D7FF#, 1); peek(16#4000#); is_byte(own(9, 0), "not the register");
		init(SETS(13)); assert s.k = CLA severity failure;
		peek(16#4000#); assert qx = "00" report "Claus: main RAM isn't in after power-on" severity error;
		poke(16#CFFF#, 1); poke(16#D600#, 1); peek(16#4000#); assert qx = "00" report "Claus: a write outside $D7xx" severity error;
		init(SETS(12)); assert s.k = MOS severity failure;
		peek(16#C000#); is_byte(own(4, 0), "bank 0 in after power-on");
		for i in 0 to 4 loop                                           -- off: every other address of the page, a write again brings it in
			choose(3); peek(16#C000#); is_byte(own(7, 0), "bank 3");
			case i is when 0 => poke(16#FFE4#, 0); when 1 => poke(16#FFC4#, 0); when 2 => poke(16#FF00#, 0);
				when 3 => poke(16#FFFF#, 0); when others => poke(16#FFBF#, 0); end case;
			peek(16#C000#); assert qs = "100" report "Mosaic: a bank is in, case " & natural'image(i) severity error;
		end loop;
		choose(1); poke(16#FEC2#, 0); peek(16#FFE4#); peek(16#C000#); is_byte(own(5, 0), "a write below the page, a read in it");
		m16k <= '1'; wait until rising_edge(clk);
		peek(16#C000#); assert qs = "010" report "Mosaic: a 16K OS has no $C000" severity error;

		-- a memory board on a 400/800: "10" on its RAM above 16K; none with 8K, 16K, an XL's 64K
		for r in 0 to 4 loop
			init((AX800, '1', r, 0, 0, 0, 0));
			for a in 0 to 3 loop
				peek(a * 16#4000#);
				assert (qx = "10") = (r >= 2 and a > 0 and qs = "001")
					report "memory board, RAM 800 " & natural'image(r) & ", 16K block " & natural'image(a) severity error;
			end loop;
			peek(16#D000#); assert qx = "00" report "memory board: GTIA tagged" severity error;
		end loop;
		init((K128, '0', 0, 0, 0, 0, 0)); peek(16#4000#); assert qx = "00" report "an XL's 64K tagged" severity error;

		report "tb_decoder_boards: PASS";
		running <= false;
		wait;
	end process;
end sim;
