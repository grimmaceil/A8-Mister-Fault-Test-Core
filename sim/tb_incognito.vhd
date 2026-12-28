---------------------------------------------------------------------------
-- tb_incognito.vhd: incognito.vhd driven from a list of bus cycles, its
-- outputs written out one line a cycle. sim/incog.py makes the list, runs
-- this, and compares the lines with the board's own equations (JED 2.0);
-- nothing is judged here.
--
-- A line of STIM: "AAAA DD FF" in hex: address, data, flags (bit 0 write,
-- 1 ANTIC's cycle, 2 RD4, 3 RD5, 4 RESET, 5 power-on, 6 the clock chip's
-- data out). A line of RES: 7 hex digits = io base ext rom s4 s5 drv,
-- q(7:0), fa(18:12), ra(5:0), taken before the cycle's closing edge.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_textio.all;
use std.textio.all;

entity tb_incognito is
	generic (STIM : string := "incog.stim"; RES : string := "incog.out");
end tb_incognito;

architecture sim of tb_incognito is
	signal clk, ena, power : std_logic := '0';
	signal reset_n : std_logic := '1';
	signal a : std_logic_vector(15 downto 0) := x"0000";
	signal d : std_logic_vector(7 downto 0) := x"00";
	signal f : std_logic_vector(7 downto 0) := x"00";
	signal io, base, ext, rom, s4, s5, drv : std_logic;
	signal q : std_logic_vector(7 downto 0);
	signal ra : std_logic_vector(5 downto 0);
	signal fa : std_logic_vector(18 downto 12);
begin
	dut : entity work.incognito
	port map (clk => clk, ena => ena, reset_n => reset_n, power => power,
		a => a, d => d, we => f(0), antic => f(1), rd4 => f(2), rd5 => f(3), sdo => f(6),
		io => io, base => base, ext => ext, rom => rom, s4 => s4, s5 => s5, drv => drv,
		q => q, ra => ra, fa => fa);

	process
		file fi : text open read_mode is STIM;
		file fo : text open write_mode is RES;
		variable li, lo : line;
		variable va : std_logic_vector(15 downto 0);
		variable vd, vf : std_logic_vector(7 downto 0);
	begin
		while not endfile(fi) loop
			readline(fi, li);
			hread(li, va); hread(li, vd); hread(li, vf);
			a <= va; d <= vd; f <= vf; reset_n <= not vf(4); power <= vf(5); ena <= '1';
			wait for 4 ns;
			hwrite(lo, io & base & ext & rom & s4 & s5 & drv & q & fa & ra);
			writeline(fo, lo);
			clk <= '1';
			wait for 4 ns;
			clk <= '0';
			wait for 2 ns;
		end loop;
		wait;
	end process;
end sim;
