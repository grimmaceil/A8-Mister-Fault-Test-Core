---------------------------------------------------------------------------
-- tb_fault_inject.vhd: self-checking testbench for fault_inject, the
-- fault-injection block of the Atari800_Faults test core.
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
--   rd(a, src, d) = v  one clock with CPU_READY '1', CPU_WRITE_N '1',
--                      ADDR a, READ_SOURCE src, DATA_IN d: DATA_OUT = v
--   rd_antic(...)      the same with ANTIC_READY '1', CPU_READY '0'
--   wr(a, d)           one clock with CPU_READY '1', CPU_WRITE_N '0',
--                      ADDR a, WRITE_DATA d
--   cfg(...)           CONFIG <= make_config(...), then 3 clocks
--   reset              RESET_N '0' for 2 clocks
-- Inputs change just after a rising edge; outputs are checked at the
-- falling edge. The first failed check stops the run (GHDL
-- --assert-level=error); a full run ends with "tb_fault_inject: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_fault_inject is
end tb_fault_inject;

architecture sim of tb_fault_inject is
	constant PERIOD : time := 10 ns;

	signal clk     : std_logic := '0';
	signal running : boolean := true;

	signal RESET_N        : std_logic := '1';
	signal CONFIG         : std_logic_vector(15 downto 0) := x"0000";
	signal ATARI800MODE   : std_logic := '1';
	signal ADDR           : std_logic_vector(15 downto 0) := x"0000";
	signal READ_SOURCE    : std_logic_vector(2 downto 0) := SRC_OTHER;
	signal CART_OFFSET    : std_logic_vector(22 downto 0) := (others => '0');
	signal DATA_IN        : std_logic_vector(7 downto 0) := x"00";
	signal DATA_OUT       : std_logic_vector(7 downto 0);
	signal CPU_READY      : std_logic := '0';
	signal ANTIC_READY    : std_logic := '0';
	signal ENABLE_179     : std_logic := '0';
	signal CPU_WRITE_N    : std_logic := '1';
	signal WRITE_DATA     : std_logic_vector(7 downto 0) := x"00";
	signal POKEY_WR_IN    : std_logic := '0';
	signal POKEY_WR_OUT   : std_logic;
	signal POKEY_DATA_OUT : std_logic_vector(7 downto 0);
	signal PIA_RD_IN      : std_logic := '0';
	signal PIA_WR_IN      : std_logic := '0';
	signal PIA_RD_OUT     : std_logic;
	signal PIA_WR_OUT     : std_logic;
	signal PIA_ADDR_OUT   : std_logic_vector(1 downto 0);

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

	-- the identity checks' "hot" addresses: the chip slot's I/O pages, and
	-- the low nibbles its faults key on
	type page_list is array (natural range <>) of std_logic_vector(7 downto 0);
	type nib_list is array (natural range <>) of std_logic_vector(3 downto 0);
	constant HOT_PAGE : page_list(0 to 3) := (x"D0", x"D2", x"D3", x"D4");
	constant HOT_NIB  : nib_list(0 to 7) := (x"0", x"1", x"2", x"3", x"A", x"B", x"E", x"F");

	-- the OS ROM ranges of codes 4-7 (and 1-3 from $D800): first and last address
	type addr_list is array (natural range <>) of std_logic_vector(15 downto 0);
	constant OS_FIRST : addr_list(0 to 3) := (x"C000", x"D800", x"E000", x"F000");
	constant OS_LAST  : addr_list(0 to 3) := (x"CFFF", x"DFFF", x"EFFF", x"FFFF");

	-- pia_ddr_ff: PIA_RD_OUT = PIA_RD_IN and PIA_WR_OUT = PIA_WR_IN on every clock
	signal pia_pass_chk : boolean := false;

begin

	dut : entity work.fault_inject
	generic map (LATE_CYCLES => 100)
	port map (
		CLK            => clk,
		RESET_N        => RESET_N,
		CONFIG         => CONFIG,
		ATARI800MODE   => ATARI800MODE,
		ADDR           => ADDR,
		READ_SOURCE    => READ_SOURCE,
		CART_OFFSET    => CART_OFFSET,
		DATA_IN        => DATA_IN,
		DATA_OUT       => DATA_OUT,
		CPU_READY      => CPU_READY,
		ANTIC_READY    => ANTIC_READY,
		ENABLE_179     => ENABLE_179,
		CPU_WRITE_N    => CPU_WRITE_N,
		WRITE_DATA     => WRITE_DATA,
		POKEY_WR_IN    => POKEY_WR_IN,
		POKEY_WR_OUT   => POKEY_WR_OUT,
		POKEY_DATA_OUT => POKEY_DATA_OUT,
		PIA_RD_IN      => PIA_RD_IN,
		PIA_WR_IN      => PIA_WR_IN,
		PIA_RD_OUT     => PIA_RD_OUT,
		PIA_WR_OUT     => PIA_WR_OUT,
		PIA_ADDR_OUT   => PIA_ADDR_OUT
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

	pia_pass_mon : process
	begin
		wait until falling_edge(clk);
		if pia_pass_chk then
			assert PIA_RD_OUT = PIA_RD_IN and PIA_WR_OUT = PIA_WR_IN
				report "pia_ddr_ff: PIA_RD_IN " & std_logic'image(PIA_RD_IN) & " gave PIA_RD_OUT "
				       & std_logic'image(PIA_RD_OUT) & ", PIA_WR_IN " & std_logic'image(PIA_WR_IN)
				       & " gave PIA_WR_OUT " & std_logic'image(PIA_WR_OUT)
				severity error;
		end if;
	end process;

	stim : process
		variable cname : line;
		variable s1    : positive := 19771127;
		variable s2    : positive := 800;

		variable r16  : std_logic_vector(15 downto 0);
		variable r8   : std_logic_vector(7 downto 0);
		variable r23  : std_logic_vector(22 downto 0);
		variable r1   : std_logic_vector(0 downto 0);
		variable rsrc : natural;
		variable pick, code, bnk, dbt, emp : natural;
		variable nflip : natural;

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure rnd(r : out std_logic_vector) is
			variable x : real;
		begin
			for i in r'range loop
				uniform(s1, s2, x);
				if x < 0.5 then
					r(i) := '0';
				else
					r(i) := '1';
				end if;
			end loop;
		end rnd;

		-- 0 to n-1
		procedure rnd_int(n : positive; r : out natural) is
			variable x : real;
			variable k : natural;
		begin
			uniform(s1, s2, x);
			k := integer(trunc(x * real(n)));
			if k > n - 1 then
				k := n - 1;
			end if;
			r := k;
		end rnd_int;

		-- a random address; half of them in a HOT_PAGE with a HOT_NIB low nibble
		procedure rnd_addr(r : out std_logic_vector(15 downto 0)) is
			variable x : std_logic_vector(15 downto 0);
			variable n : natural;
		begin
			rnd(x);
			rnd_int(2, n);
			if n = 1 then
				rnd_int(4, n);  x(15 downto 8) := HOT_PAGE(n);
				rnd_int(8, n);  x(3 downto 0) := HOT_NIB(n);
			end if;
			r := x;
		end rnd_addr;

		procedure bus_idle is
		begin
			CPU_READY <= '0';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '1';
		end bus_idle;

		-- n clocks of random inputs, with CONFIG as it stands: every clock,
		-- every output equals its input. A quarter of the clocks have
		-- CART_OFFSET = CART_BYTE. Ends with the bus idle and the taps' inputs 0.
		procedure identity_check(n : positive) is
			variable m : natural;
		begin
			for i in 1 to n loop
				rnd_addr(r16);  ADDR <= r16;
				rnd_int(5, rsrc);  READ_SOURCE <= std_logic_vector(to_unsigned(rsrc, 3));
				rnd(r8);   DATA_IN <= r8;
				rnd(r8);   WRITE_DATA <= r8;
				rnd_int(4, m);
				if m = 0 then
					CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
				else
					rnd(r23);  CART_OFFSET <= r23;
				end if;
				rnd(r1);   CPU_READY <= r1(0);
				rnd(r1);   ANTIC_READY <= r1(0);
				rnd(r1);   CPU_WRITE_N <= r1(0);
				rnd(r1);   POKEY_WR_IN <= r1(0);
				rnd(r1);   PIA_RD_IN <= r1(0);
				rnd(r1);   PIA_WR_IN <= r1(0);
				rnd(r1);   ATARI800MODE <= r1(0);
				rnd(r1);   ENABLE_179 <= r1(0);
				wait until falling_edge(clk);
				assert DATA_OUT = DATA_IN
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ", READ_SOURCE " & bin(READ_SOURCE) & ", CART_OFFSET " & hex(CART_OFFSET)
					       & ": DATA_OUT " & hex(DATA_OUT) & " /= DATA_IN " & hex(DATA_IN)
					severity error;
				assert POKEY_WR_OUT = POKEY_WR_IN
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i)
					       & ": POKEY_WR_OUT /= POKEY_WR_IN" severity error;
				assert POKEY_DATA_OUT = WRITE_DATA
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ": POKEY_DATA_OUT " & hex(POKEY_DATA_OUT) & " /= WRITE_DATA " & hex(WRITE_DATA)
					severity error;
				assert PIA_RD_OUT = PIA_RD_IN
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i)
					       & ": PIA_RD_OUT /= PIA_RD_IN" severity error;
				assert PIA_WR_OUT = PIA_WR_IN
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i)
					       & ": PIA_WR_OUT /= PIA_WR_IN" severity error;
				assert PIA_ADDR_OUT = ADDR(1 downto 0)
					report cname.all & ": CONFIG " & hex(CONFIG) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ": PIA_ADDR_OUT " & bin(PIA_ADDR_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
			bus_idle;
			POKEY_WR_IN <= '0';
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '0';
			ENABLE_179 <= '0';
			CART_OFFSET <= (others => '0');
			ATARI800MODE <= '1';
		end identity_check;

		procedure clocks(n : natural) is
		begin
			for i in 1 to n loop
				wait until rising_edge(clk);
			end loop;
		end clocks;

		procedure cfg(chip, ram, bank, dbit, empty : natural) is
		begin
			CONFIG <= make_config(chip, ram, bank, dbit, empty);
			clocks(3);
		end cfg;

		procedure reset is
		begin
			RESET_N <= '0';
			clocks(2);
			RESET_N <= '1';
		end reset;

		-- one read clock; returns DATA_OUT as seen in that clock
		procedure rd_sample(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                    d : std_logic_vector(7 downto 0); antic : boolean;
		                    seen : out std_logic_vector(7 downto 0)) is
		begin
			if antic then
				CPU_READY <= '0';
				ANTIC_READY <= '1';
			else
				CPU_READY <= '1';
				ANTIC_READY <= '0';
			end if;
			CPU_WRITE_N <= '1';
			ADDR <= a;
			READ_SOURCE <= src;
			DATA_IN <= d;
			wait until falling_edge(clk);
			seen := DATA_OUT;
			wait until rising_edge(clk);
			bus_idle;
		end rd_sample;

		procedure rd_check(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                   d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0);
		                   antic : boolean) is
			variable seen : std_logic_vector(7 downto 0);
		begin
			rd_sample(a, src, d, antic, seen);
			if antic then
				assert seen = v
					report cname.all & ": rd_antic(" & hex(a) & ", " & bin(src) & ", " & hex(d) & ") expected "
					       & hex(v) & ", saw " & hex(seen)
					severity error;
			else
				assert seen = v
					report cname.all & ": rd(" & hex(a) & ", " & bin(src) & ", " & hex(d) & ") expected "
					       & hex(v) & ", saw " & hex(seen)
					severity error;
			end if;
		end rd_check;

		procedure rd(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		             d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0)) is
		begin
			rd_check(a, src, d, v, false);
		end rd;

		procedure rd_antic(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                   d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0)) is
		begin
			rd_check(a, src, d, v, true);
		end rd_antic;

		procedure wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			wait until rising_edge(clk);
			bus_idle;
		end wr;

		-- n reads, 3 clocks apart: each of D0-D7 must read both 0 and 1
		procedure varies(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                 d : std_logic_vector(7 downto 0); n : positive) is
			variable seen  : std_logic_vector(7 downto 0);
			variable ones  : std_logic_vector(7 downto 0) := x"00";
			variable zeros : std_logic_vector(7 downto 0) := x"00";
		begin
			for i in 1 to n loop
				rd_sample(a, src, d, false, seen);
				ones := ones or seen;
				zeros := zeros or not seen;
				clocks(2);
			end loop;
			assert ones = x"FF" and zeros = x"FF"
				report cname.all & ": " & integer'image(n) & " x rd(" & hex(a) & ", " & bin(src) & ", " & hex(d)
				       & "): bits never 1: " & hex(not ones) & ", bits never 0: " & hex(not zeros)
				severity error;
		end varies;

		-- n reads, 3 clocks apart: each must be d or d xor flip; flips counts the second
		procedure flaky_reads(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                      d : std_logic_vector(7 downto 0); n : positive; flip : std_logic_vector(7 downto 0);
		                      flips : out natural) is
			variable seen : std_logic_vector(7 downto 0);
			variable cnt  : natural := 0;
		begin
			for i in 1 to n loop
				rd_sample(a, src, d, false, seen);
				if seen = (d xor flip) then
					cnt := cnt + 1;
				else
					assert seen = d
						report cname.all & ": read " & integer'image(i) & " of " & integer'image(n) & ", rd(" & hex(a)
						       & ", " & bin(src) & ", " & hex(d) & ") expected " & hex(d) & " or " & hex(d xor flip)
						       & ", saw " & hex(seen)
						severity error;
				end if;
				clocks(2);
			end loop;
			flips := cnt;
		end flaky_reads;

		-- one CPU write clock with POKEY_WR_IN '1': POKEY_DATA_OUT = v, POKEY_WR_OUT = wr_v
		procedure pokey_wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0);
		                   v : std_logic_vector(7 downto 0); wr_v : std_logic) is
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			POKEY_WR_IN <= '1';
			wait until falling_edge(clk);
			assert POKEY_DATA_OUT = v and POKEY_WR_OUT = wr_v
				report cname.all & ": a POKEY write of " & hex(d) & " at " & hex(a) & ": expected POKEY_DATA_OUT "
				       & hex(v) & " and POKEY_WR_OUT " & std_logic'image(wr_v) & ", saw " & hex(POKEY_DATA_OUT)
				       & " and " & std_logic'image(POKEY_WR_OUT)
				severity error;
			wait until rising_edge(clk);
			POKEY_WR_IN <= '0';
			bus_idle;
		end pokey_wr;

		-- one CPU write clock with PIA_WR_IN '1' (and PIA_RD_IN '0'); PIA_RD_IN is then as before
		procedure pia_wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
			variable rd_was : std_logic;
		begin
			rd_was := PIA_RD_IN;
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '1';
			wait until rising_edge(clk);
			PIA_WR_IN <= '0';
			PIA_RD_IN <= rd_was;
			bus_idle;
		end pia_wr;

		-- one clock with PIA_RD_IN, PIA_WR_IN as given: PIA_RD_OUT = rd_v, PIA_WR_OUT = wr_v
		procedure pia_en(rd_in, wr_in, rd_v, wr_v : std_logic) is
		begin
			PIA_RD_IN <= rd_in;
			PIA_WR_IN <= wr_in;
			wait until falling_edge(clk);
			assert PIA_RD_OUT = rd_v and PIA_WR_OUT = wr_v
				report cname.all & ": PIA_RD_IN " & std_logic'image(rd_in) & ", PIA_WR_IN " & std_logic'image(wr_in)
				       & ": expected PIA_RD_OUT " & std_logic'image(rd_v) & ", PIA_WR_OUT " & std_logic'image(wr_v)
				       & ", saw " & std_logic'image(PIA_RD_OUT) & ", " & std_logic'image(PIA_WR_OUT)
				severity error;
			wait until rising_edge(clk);
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '0';
		end pia_en;

		-- one clock with ADDR a: PIA_ADDR_OUT = v
		procedure pia_addr(a : std_logic_vector(15 downto 0); v : std_logic_vector(1 downto 0)) is
		begin
			ADDR <= a;
			wait until falling_edge(clk);
			assert PIA_ADDR_OUT = v
				report cname.all & ": ADDR " & hex(a) & ": expected PIA_ADDR_OUT " & bin(v) & ", saw "
				       & bin(PIA_ADDR_OUT)
				severity error;
			wait until rising_edge(clk);
		end pia_addr;

		-- n ENABLE_179 pulses, one clock in four; with chk, PIA_ADDR_OUT = v on every clock
		procedure pulses(n : natural; chk : boolean; v : std_logic_vector(1 downto 0)) is
		begin
			for i in 1 to n loop
				for j in 0 to 3 loop
					if j = 0 then
						ENABLE_179 <= '1';
					else
						ENABLE_179 <= '0';
					end if;
					wait until falling_edge(clk);
					assert not chk or PIA_ADDR_OUT = v
						report cname.all & ": pulse " & integer'image(i) & ", ADDR " & hex(ADDR)
						       & ": expected PIA_ADDR_OUT " & bin(v) & ", saw " & bin(PIA_ADDR_OUT)
						severity error;
					wait until rising_edge(clk);
				end loop;
			end loop;
			ENABLE_179 <= '0';
		end pulses;

	begin
		wait until rising_edge(clk);
		reset;

		---------------------------------------------------------------
		start_case("lfsr_kat");
		assert lfsr_next(x"00000001") = x"DB36C002"
			report cname.all & ": lfsr_next($00000001) expected $DB36C002, saw " & hex(lfsr_next(x"00000001"))
			severity error;
		assert lfsr_next(x"FFFFFFFF") = x"49EDBFFE"
			report cname.all & ": lfsr_next($FFFFFFFF) expected $49EDBFFE, saw " & hex(lfsr_next(x"FFFFFFFF"))
			severity error;
		assert lfsr_next(x"00000000") = LFSR_SEED
			report cname.all & ": lfsr_next($00000000) expected " & hex(LFSR_SEED) & ", saw "
			       & hex(lfsr_next(x"00000000"))
			severity error;

		---------------------------------------------------------------
		start_case("identity");
		CONFIG <= x"0000";
		clocks(3);
		identity_check(4096);

		---------------------------------------------------------------
		start_case("core_empty_off");
		cfg(0, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");

		---------------------------------------------------------------
		start_case("ram_stuck0_bank2_d4");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_LAST_BUS);
		rd(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"7FFF", SRC_RAM, x"FF", x"EF");
		rd_antic(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"3FFF", SRC_RAM, x"FF", x"FF");
		rd(x"8000", SRC_RAM, x"FF", x"FF");
		rd(x"4000", SRC_OTHER, x"FF", x"FF");

		---------------------------------------------------------------
		start_case("ram_stuck1_bank1_d3");
		cfg(0, RAM_STUCK1, 1, 3, EMPTY_LAST_BUS);
		rd(x"0000", SRC_RAM, x"00", x"08");
		rd(x"3FFF", SRC_RAM, x"00", x"08");
		rd(x"4000", SRC_RAM, x"00", x"00");

		---------------------------------------------------------------
		start_case("ram_stuck_all_banks");
		for b in 0 to 3 loop
			if b = 0 then
				cfg(0, RAM_STUCK0, 0, 0, EMPTY_LAST_BUS);
			else
				cfg(0, RAM_STUCK0, 4 + b, 0, EMPTY_LAST_BUS);   -- banks 5, 6, 7
			end if;
			rd(x"0000", SRC_RAM, x"FF", x"FE");
			rd(x"4000", SRC_RAM, x"FF", x"FE");
			rd(x"8000", SRC_RAM, x"FF", x"FE");
			rd(x"C000", SRC_RAM, x"FF", x"FE");
		end loop;

		---------------------------------------------------------------
		start_case("ram_fault_other_sources");
		cfg(0, RAM_STUCK0, 0, 7, EMPTY_FF);
		rd(x"A000", SRC_CART, x"FF", x"FF");
		rd(x"A000", SRC_OTHER, x"FF", x"FF");
		rd(x"E000", SRC_OSROM, x"FF", x"FF");
		rd(x"C000", SRC_OSROM, x"FF", x"FF");   -- an XL's OS in
		rd(x"C000", SRC_RAM, x"FF", x"7F");     -- the OS out: bank 4

		---------------------------------------------------------------
		start_case("ram_missing_bank1_ff");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_FF);
		rd(x"0100", SRC_RAM, x"12", x"FF");
		rd(x"3FFF", SRC_RAM, x"12", x"FF");
		rd(x"4000", SRC_RAM, x"12", x"12");

		---------------------------------------------------------------
		start_case("ram_missing_like_hw");
		ATARI800MODE <= '0';
		cfg(0, RAM_MISSING, 0, 0, EMPTY_LIKE_HW);
		for i in 1 to 16 loop
			rd(x"1000", SRC_RAM, x"12", x"FF");
		end loop;
		ATARI800MODE <= '1';
		clocks(3);
		varies(x"1000", SRC_RAM, x"12", 256);

		---------------------------------------------------------------
		start_case("ram_missing_random");
		ATARI800MODE <= '0';
		cfg(0, RAM_MISSING, 0, 0, EMPTY_RANDOM);
		varies(x"1000", SRC_RAM, x"12", 256);
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("ram_missing_last_bus");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		reset;
		rd(x"0000", SRC_RAM, x"12", x"00");
		wr(x"4000", x"5A");
		rd(x"0000", SRC_RAM, x"12", x"5A");
		rd(x"4123", SRC_RAM, x"AB", x"AB");
		rd(x"0000", SRC_RAM, x"12", x"AB");
		rd_antic(x"9000", SRC_RAM, x"91", x"91");
		rd(x"0000", SRC_RAM, x"12", x"91");
		-- one idle clock: the register holds
		CPU_READY <= '0';
		ANTIC_READY <= '0';
		ADDR <= x"4000";
		DATA_IN <= x"77";
		clocks(1);
		rd(x"0000", SRC_RAM, x"12", x"91");

		---------------------------------------------------------------
		start_case("core_empty_follows");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_LAST_BUS);
		wr(x"D01A", x"33");
		rd(x"C000", SRC_EMPTY, x"C0", x"33");

		---------------------------------------------------------------
		-- beyond the brief's list: the chip slot's side of the rule above,
		-- which no case before pins. Codes 1-23 are faults (not None);
		-- 24-31 are spare, i.e. None.
		start_case("core_empty_chip_slot");
		cfg(CHIP_OS_D800_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(CHIP_PIA_A1_1_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(24, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");
		cfg(31, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");

		---------------------------------------------------------------
		-- (Task 1 review, M1) both slots None, the other fields set: the
		-- block is a wire whatever the bank, data bit and empty-reads fields
		-- hold. Chip 0 or 24-31, RAM_NONE, the rest random; 128 settings of
		-- 32 clocks each.
		start_case("both_slots_none");
		for j in 1 to 128 loop
			rnd_int(9, pick);
			if pick = 0 then
				code := CHIP_NONE;
			else
				code := 23 + pick;
			end if;
			rnd_int(8, bnk);
			rnd_int(8, dbt);
			rnd_int(4, emp);
			cfg(code, RAM_NONE, bnk, dbt, emp);
			identity_check(32);
		end loop;

		---------------------------------------------------------------
		-- (Task 1 review, M2) the last-bus register's write priority needs
		-- CPU_READY: an ANTIC read while a CPU write waits (CPU_READY '0',
		-- CPU_WRITE_N '0') puts ANTIC's byte on the bus, not the write's.
		start_case("last_bus_antic_during_write");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		reset;
		CPU_READY <= '0';
		ANTIC_READY <= '1';
		CPU_WRITE_N <= '0';
		WRITE_DATA <= x"EE";
		ADDR <= x"9000";
		READ_SOURCE <= SRC_RAM;
		DATA_IN <= x"91";
		wait until falling_edge(clk);
		assert DATA_OUT = x"91"
			report cname.all & ": ANTIC's read of $9000 under a waiting write: expected $91, saw " & hex(DATA_OUT)
			severity error;
		wait until rising_edge(clk);
		bus_idle;
		rd(x"0000", SRC_RAM, x"12", x"91");

		---------------------------------------------------------------
		-- Task 2: the chip slot. ATARI800MODE '1', EMPTY_FF and RAM_NONE
		-- unless a case says otherwise.
		start_case("os_chip_out");
		cfg(CHIP_OS_D800_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D800", SRC_OSROM, x"4C", x"FF");
		rd(x"DFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"E000", SRC_OSROM, x"4C", x"4C");
		rd(x"D7FF", SRC_OSROM, x"4C", x"4C");   -- beyond the brief: the range is 2K
		rd(x"D800", SRC_RAM, x"4C", x"4C");
		cfg(CHIP_OS_E000_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"E000", SRC_OSROM, x"4C", x"FF");
		rd(x"EFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"F000", SRC_OSROM, x"4C", x"4C");
		rd(x"DFFF", SRC_OSROM, x"4C", x"4C");   -- beyond the brief: the range's lower edge
		rd(x"E000", SRC_RAM, x"4C", x"4C");
		cfg(CHIP_OS_F000_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"F000", SRC_OSROM, x"4C", x"FF");
		rd(x"FFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"EFFF", SRC_OSROM, x"4C", x"4C");
		rd(x"F000", SRC_RAM, x"4C", x"4C");

		---------------------------------------------------------------
		start_case("os_chip_out_xl_ignored");
		ATARI800MODE <= '0';
		for c in 1 to 3 loop
			cfg(CHIP_OS_D800_OUT + c - 1, RAM_NONE, 0, 0, EMPTY_FF);
			rd(OS_FIRST(c), SRC_OSROM, x"4C", x"4C");
		end loop;
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("os_chip_out_like_hw_800");
		cfg(CHIP_OS_E000_OUT, RAM_NONE, 0, 0, EMPTY_LIKE_HW);
		varies(x"E000", SRC_OSROM, x"4C", 256);

		---------------------------------------------------------------
		start_case("os_flaky_e000_d2");
		cfg(CHIP_OS_E000_FLAKY, RAM_NONE, 0, 2, EMPTY_FF);
		flaky_reads(x"E123", SRC_OSROM, x"00", 1000, x"04", nflip);
		assert nflip >= 400 and nflip <= 600
			report cname.all & ": 1000 x rd($E123, OSROM, $00): $04 came " & integer'image(nflip)
			       & " times, not 400 to 600"
			severity error;
		for i in 1 to 100 loop
			rd(x"D800", SRC_OSROM, x"00", x"00");
		end loop;
		for i in 1 to 100 loop
			rd(x"E123", SRC_RAM, x"00", x"00");
		end loop;

		---------------------------------------------------------------
		start_case("os_flaky_ranges");
		ATARI800MODE <= '0';
		for c in 0 to 3 loop
			cfg(CHIP_OS_C000_FLAKY + c, RAM_NONE, 0, 0, EMPTY_FF);
			flaky_reads(OS_FIRST(c), SRC_OSROM, x"00", 64, x"01", nflip);
			assert nflip >= 1
				report cname.all & ": code " & integer'image(CHIP_OS_C000_FLAKY + c) & ": 64 x rd("
				       & hex(OS_FIRST(c)) & ", OSROM, $00) never gave $01"
				severity error;
			flaky_reads(OS_LAST(c), SRC_OSROM, x"00", 64, x"01", nflip);
			assert nflip >= 1
				report cname.all & ": code " & integer'image(CHIP_OS_C000_FLAKY + c) & ": 64 x rd("
				       & hex(OS_LAST(c)) & ", OSROM, $00) never gave $01"
				severity error;
			if c = 0 then
				for i in 1 to 64 loop
					rd(x"D800", SRC_OSROM, x"00", x"00");
				end loop;
				for i in 1 to 64 loop
					rd(x"BFFF", SRC_OSROM, x"00", x"00");
				end loop;
			end if;
		end loop;
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("pokey_out");
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D20A", SRC_OTHER, x"55", x"FF");
		rd(x"D2FF", SRC_OTHER, x"55", x"FF");
		rd(x"D200", SRC_EMPTY, x"55", x"FF");
		rd(x"D30A", SRC_OTHER, x"55", x"55");
		pokey_wr(x"D200", x"A5", x"A5", '0');
		-- (fix round 1, FR7) the reads are empty reads, not a fixed $FF
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_RANDOM);
		varies(x"D20A", SRC_OTHER, x"55", 256);
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_LAST_BUS);
		wr(x"4000", x"5A");
		rd(x"D20A", SRC_OTHER, x"55", x"5A");

		---------------------------------------------------------------
		start_case("pokey_random_t1");
		cfg(CHIP_POKEY_RANDOM_T1, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D20A", SRC_OTHER, x"5A", x"FF");
		rd(x"D21A", SRC_OTHER, x"5A", x"FF");
		rd(x"D209", SRC_OTHER, x"5A", x"5A");
		pokey_wr(x"D20E", x"C7", x"C6", '1');
		pokey_wr(x"D21E", x"C7", x"C6", '1');
		pokey_wr(x"D20D", x"C7", x"C7", '1');
		pokey_wr(x"D30E", x"C7", x"C7", '1');

		---------------------------------------------------------------
		start_case("pokey_t4");
		cfg(CHIP_POKEY_T4, RAM_NONE, 0, 0, EMPTY_FF);
		pokey_wr(x"D20E", x"C7", x"C3", '1');
		pokey_wr(x"D20E", x"FF", x"FB", '1');
		rd(x"D20A", SRC_OTHER, x"5A", x"5A");

		---------------------------------------------------------------
		start_case("pia_ddr_ff");
		cfg(CHIP_PIA_DDR_FF, RAM_NONE, 0, 0, EMPTY_FF);
		pia_pass_chk <= true;
		reset;
		PIA_RD_IN <= '1';
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		rd(x"D302", SRC_OTHER, x"12", x"12");
		rd(x"D304", SRC_OTHER, x"12", x"FF");
		-- beyond the brief: a CPU write to $D302 without PIA_WR_IN changes no copy
		wr(x"D302", x"04");
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		pia_wr(x"D302", x"04");
		rd(x"D300", SRC_OTHER, x"12", x"12");
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		pia_wr(x"D303", x"3C");
		rd(x"D301", SRC_OTHER, x"12", x"12");
		pia_wr(x"D302", x"00");
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		reset;
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		PIA_RD_IN <= '0';
		pia_pass_chk <= false;

		---------------------------------------------------------------
		start_case("pia_out");
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		rd(x"D3FF", SRC_OTHER, x"12", x"FF");
		rd(x"D200", SRC_OTHER, x"12", x"12");
		pia_en('1', '0', '0', '0');
		pia_en('0', '1', '0', '0');
		-- (fix round 1, FR7) the reads are empty reads, not a fixed $FF
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_LAST_BUS);
		wr(x"4000", x"5A");
		rd(x"D300", SRC_OTHER, x"12", x"5A");
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_RANDOM);
		varies(x"D300", SRC_OTHER, x"12", 256);

		---------------------------------------------------------------
		start_case("pia_a0");
		cfg(CHIP_PIA_A0_0, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "00");
		pia_addr(x"D301", "00");
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "10");
		cfg(CHIP_PIA_A0_1, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "01");
		pia_addr(x"D301", "01");
		pia_addr(x"D302", "11");
		pia_addr(x"D303", "11");

		---------------------------------------------------------------
		start_case("pia_a1");
		cfg(CHIP_PIA_A1_0, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "00");
		pia_addr(x"D301", "01");
		pia_addr(x"D302", "00");
		pia_addr(x"D303", "01");
		cfg(CHIP_PIA_A1_1, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "10");
		pia_addr(x"D301", "11");
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "11");

		---------------------------------------------------------------
		-- LATE_CYCLES = 100 here
		start_case("pia_a1_late");
		cfg(CHIP_PIA_A1_0_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ADDR <= x"D302";
		pulses(99, true, "10");
		pia_addr(x"D302", "10");
		pulses(1, false, "10");
		pia_addr(x"D302", "00");
		pia_addr(x"D303", "01");
		reset;
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "11");
		cfg(CHIP_PIA_A1_1_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ADDR <= x"D300";
		pulses(99, true, "00");
		pia_addr(x"D300", "00");
		pulses(1, false, "00");
		pia_addr(x"D300", "10");

		---------------------------------------------------------------
		start_case("pia_a1_late_counts_enable_only");
		cfg(CHIP_PIA_A1_0_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ENABLE_179 <= '0';
		clocks(1000);
		pia_addr(x"D302", "10");

		---------------------------------------------------------------
		start_case("gtia_coll");
		cfg(CHIP_GTIA_COLL, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D000", SRC_OTHER, x"FF", x"F0");
		rd(x"D00F", SRC_OTHER, x"FF", x"F0");
		rd(x"D020", SRC_OTHER, x"FF", x"F0");
		rd(x"D0EF", SRC_OTHER, x"FF", x"F0");
		rd(x"D010", SRC_OTHER, x"FF", x"FF");
		rd(x"D01F", SRC_OTHER, x"FF", x"FF");
		-- (fix round 1, FR7) DATA_IN and $F0, not a fixed $F0
		rd(x"D000", SRC_OTHER, x"A5", x"A0");

		---------------------------------------------------------------
		start_case("vcount");
		cfg(CHIP_VCOUNT_0, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"00");
		rd(x"D41B", SRC_OTHER, x"37", x"00");
		rd(x"D4FB", SRC_OTHER, x"37", x"00");
		rd(x"D40A", SRC_OTHER, x"37", x"37");
		cfg(CHIP_VCOUNT_200, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"C8");
		cfg(CHIP_VCOUNT_TOP128, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"37");
		rd(x"D40B", SRC_OTHER, x"80", x"80");
		rd(x"D40B", SRC_OTHER, x"81", x"80");
		rd(x"D40B", SRC_OTHER, x"9B", x"80");

		---------------------------------------------------------------
		start_case("cart_byte");
		cfg(CHIP_CART_BYTE, RAM_NONE, 0, 0, EMPTY_FF);
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
		varies(x"BEFF", SRC_CART, x"FF", 256);
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE + 1, 23));
		rd(x"BF00", SRC_CART, x"FF", x"FF");
		-- (fix round 1) the same $BEFF in another bank is a plain read: the
		-- byte must stay in bank 21 (banks 0-2 are romsum-checked on entry)
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE - 16#2000#, 23));   -- bank 20
		rd(x"BEFF", SRC_CART, x"FF", x"FF");
		CART_OFFSET <= std_logic_vector(to_unsigned(16#01EFF#, 23));              -- bank 0
		rd(x"BEFF", SRC_CART, x"FF", x"FF");
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
		rd(x"BEFF", SRC_RAM, x"FF", x"FF");
		CART_OFFSET <= (others => '0');

		---------------------------------------------------------------
		start_case("spare_codes");
		for c in 24 to 31 loop
			cfg(c, RAM_NONE, 0, 0, EMPTY_FF);
			identity_check(256);
		end loop;

		---------------------------------------------------------------
		start_case("both_slots");
		cfg(CHIP_POKEY_OUT, RAM_STUCK0, 2, 4, EMPTY_FF);
		rd(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"D200", SRC_OTHER, x"55", x"FF");
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		start_case("last_bus_faulted");
		cfg(CHIP_VCOUNT_0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		rd(x"D40B", SRC_OTHER, x"37", x"00");
		rd(x"0000", SRC_RAM, x"12", x"00");

		---------------------------------------------------------------
		report "tb_fault_inject: PASS";
		running <= false;
		wait;
	end process;

end sim;
