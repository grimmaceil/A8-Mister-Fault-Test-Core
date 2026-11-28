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

	stim : process
		variable cname : line;
		variable s1    : positive := 19771127;
		variable s2    : positive := 800;

		variable r16  : std_logic_vector(15 downto 0);
		variable r8   : std_logic_vector(7 downto 0);
		variable r23  : std_logic_vector(22 downto 0);
		variable r1   : std_logic_vector(0 downto 0);
		variable rsrc : natural;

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

		procedure bus_idle is
		begin
			CPU_READY <= '0';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '1';
		end bus_idle;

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
		for i in 1 to 4096 loop
			rnd(r16);  ADDR <= r16;
			rnd_int(5, rsrc);  READ_SOURCE <= std_logic_vector(to_unsigned(rsrc, 3));
			rnd(r8);   DATA_IN <= r8;
			rnd(r8);   WRITE_DATA <= r8;
			rnd(r23);  CART_OFFSET <= r23;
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
				report cname.all & ": clock " & integer'image(i) & ", ADDR " & hex(ADDR) & ", READ_SOURCE "
				       & bin(READ_SOURCE) & ": DATA_OUT " & hex(DATA_OUT) & " /= DATA_IN " & hex(DATA_IN)
				severity error;
			assert POKEY_WR_OUT = POKEY_WR_IN
				report cname.all & ": clock " & integer'image(i) & ": POKEY_WR_OUT /= POKEY_WR_IN" severity error;
			assert POKEY_DATA_OUT = WRITE_DATA
				report cname.all & ": clock " & integer'image(i) & ": POKEY_DATA_OUT " & hex(POKEY_DATA_OUT)
				       & " /= WRITE_DATA " & hex(WRITE_DATA)
				severity error;
			assert PIA_RD_OUT = PIA_RD_IN
				report cname.all & ": clock " & integer'image(i) & ": PIA_RD_OUT /= PIA_RD_IN" severity error;
			assert PIA_WR_OUT = PIA_WR_IN
				report cname.all & ": clock " & integer'image(i) & ": PIA_WR_OUT /= PIA_WR_IN" severity error;
			assert PIA_ADDR_OUT = ADDR(1 downto 0)
				report cname.all & ": clock " & integer'image(i) & ", ADDR " & hex(ADDR) & ": PIA_ADDR_OUT "
				       & bin(PIA_ADDR_OUT)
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
		report "tb_fault_inject: PASS";
		running <= false;
		wait;
	end process;

end sim;
