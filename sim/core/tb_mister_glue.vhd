---------------------------------------------------------------------------
-- tb_mister_glue.vhd: self-checking testbench for mister_glue, the
-- settings Atari800.sv derives from the status word, in the whole-core
-- GHDL bench (the Atari800_Faults test core).
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- mike_saved is the status of Mike's saved settings, bit 2 (400/800), bit
-- 5 (NTSC) and RAM 800 = 1, 16K, at v0.10's place (bit 99). v09_saved is
-- the file as v0.9 and before wrote it, ATARI800_v90.CFG's first bytes 24
-- 00 00 00 08: its RAM 800 was in bits 37:35, which are "Empty reads"'
-- now, so it is an 8K machine until RAM 800 is picked once.
-- Each case starts with a 4-clock ARESET pulse; outputs are checked at a
-- falling edge. A full run ends with "tb_mister_glue: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_mister_glue is
end tb_mister_glue;

architecture sim of tb_mister_glue is
	signal clk, areset : std_logic := '0';
	signal status : std_logic_vector(127 downto 0) := (others => '0');
	signal running : boolean := true;
	signal pokeymax_config : std_logic_vector(38 downto 0);
	signal cpu_speed : std_logic_vector(5 downto 0);
	signal ram_size : std_logic_vector(3 downto 0);
	signal clk_conf, tape_pwm_config : std_logic_vector(2 downto 0);
	signal os_mode_800, os_800_16k, pal : std_logic;
	signal vbxe_mode : std_logic_vector(3 downto 0);
	signal clip_sides, gtia_xcolor, sio_mode, tape_pwm_invert, interlace_enable,
	       warm_reset_menu, cold_reset_menu, xe : std_logic;
begin
	clk <= not clk after 17460 ps when running;

	dut : entity work.mister_glue
	port map (CLK => clk, ARESET => areset, STATUS => status, POKEYMAX_CONFIG => pokeymax_config,
		CPU_SPEED => cpu_speed, RAM_SIZE => ram_size, OS_MODE_800 => os_mode_800, OS_800_16K => os_800_16k,
		PAL => pal, CLK_CONF => clk_conf, VBXE_MODE => vbxe_mode, CLIP_SIDES => clip_sides,
		GTIA_XCOLOR => gtia_xcolor, SIO_MODE => sio_mode, TAPE_PWM_INVERT => tape_pwm_invert,
		INTERLACE_ENABLE => interlace_enable, WARM_RESET_MENU => warm_reset_menu,
		COLD_RESET_MENU => cold_reset_menu, TAPE_PWM_CONFIG => tape_pwm_config, XE => xe);

	stim : process
		procedure say(s : string) is
			variable l : line;
		begin
			write(l, s);
			writeline(output, l);
		end procedure;

		procedure ticks(n : natural) is
		begin
			for i in 1 to n loop
				wait until falling_edge(clk);
			end loop;
		end procedure;

		procedure pulse is
		begin
			wait until falling_edge(clk);
			areset <= '1';
			ticks(4);
			areset <= '0';
			ticks(2);
		end procedure;

		procedure set_bits(bits : std_logic_vector(127 downto 0)) is
		begin
			status <= bits;
			wait until falling_edge(clk);
		end procedure;

		function bit_set(n : natural) return std_logic_vector is
			variable v : std_logic_vector(127 downto 0) := (others => '0');
		begin
			v(n) := '1';
			return v;
		end function;

		variable s : std_logic_vector(127 downto 0);
		type codes_t is array (0 to 1, 0 to 15) of natural;
		constant CODES : codes_t := (       -- the decoder's code for each value of RAM XL, of RAM 800
			-- 64K 128K 256R 256N 320C 320R 576C 576R 576H 1MB 4MA 4MN, none
			(0, 1, 8+1, 8+2, 2, 3, 4, 5, 8+4, 6, 7, 8+3, 0, 0, 0, 0),
			-- 8K 16K 32K 48K 52K Claus Mosaic 128A 256A Byrd 1MA 4MA Incognito, none
			(0, 1, 2, 3, 4, 8+2, 8+1, 8+3, 8+4, 8+6, 8+5, 5, 6, 0, 0, 0));
	begin
		-- mike_saved
		s := (others => '0');
		s(7 downto 0) := x"24";
		s(99) := '1';
		set_bits(s);
		pulse;
		assert os_mode_800 = '1' report "mike_saved: OS_MODE_800" severity failure;
		assert ram_size = "0001" report "mike_saved: RAM_SIZE" severity failure;
		assert os_800_16k = '0' report "mike_saved: OS_800_16K" severity failure;
		assert pal = '0' report "mike_saved: PAL" severity failure;
		assert cpu_speed = "000001" report "mike_saved: CPU_SPEED" severity failure;
		assert clk_conf = "000" report "mike_saved: CLK_CONF" severity failure;
		assert vbxe_mode = "0100" report "mike_saved: VBXE_MODE" severity failure;
		assert sio_mode = '0' report "mike_saved: SIO_MODE" severity failure;
		assert xe = '0' report "mike_saved: XE" severity failure;
		assert pokeymax_config = "001000010000001001011111010101110101110"
			report "mike_saved: POKEYMAX_CONFIG" severity failure;
		say("mike_saved: PASS");

		set_bits(bit_set(2) or bit_set(5) or bit_set(35));
		pulse;
		assert ram_size = "0000" report "v09_saved: RAM_SIZE" severity failure;
		set_bits(bit_set(5) or bit_set(13));                          -- (its 130XE, RAM XL in 15:13: an XL with 64K)
		pulse;
		assert ram_size = "0000" and xe = '0' report "v09_saved: the 130XE" severity failure;
		say("v09_saved: PASS");

		-- ram48: bits 2, 5, 99, 100
		set_bits(bit_set(2) or bit_set(5) or bit_set(99) or bit_set(100));
		pulse;
		assert ram_size = "0011" report "ram48: RAM_SIZE" severity failure;
		say("ram48: PASS");

		-- xl_130xe: bits 5, 103
		set_bits(bit_set(5) or bit_set(103));
		pulse;
		assert os_mode_800 = '0' report "xl_130xe: OS_MODE_800" severity failure;
		assert ram_size = "0001" report "xl_130xe: RAM_SIZE" severity failure;
		assert xe = '1' report "xl_130xe: XE" severity failure;
		say("xl_130xe: PASS");

		-- ram_lines (v0.10): every value of both lines, the other line at 1s; only an XL/XE's 128K is the 130XE; the PSGs stay tied
		for v in 0 to 15 loop
			for m in 0 to 1 loop
				s := bit_set(5);
				s(106 downto 99) := x"FF";
				if m = 1 then s(2) := '1'; s(102 downto 99) := std_logic_vector(to_unsigned(v, 4));
				else s(106 downto 103) := std_logic_vector(to_unsigned(v, 4)); end if;
				set_bits(s);
				pulse;
				assert unsigned(ram_size) = CODES(m, v)
					report "ram_lines: machine " & integer'image(m) & ", value " & integer'image(v) & ": " & integer'image(to_integer(unsigned(ram_size))) severity failure;
				assert (xe = '1') = (m = 0 and v = 1) report "ram_lines: XE" severity failure;
				assert pokeymax_config(32 downto 26) = "0100000" and pokeymax_config(18) = '1' report "ram_lines: a PSG option moved" severity failure;
			end loop;
		end loop;
		s := (others => '0');                                         -- mike_saved again
		s(7 downto 0) := x"24";
		s(99) := '1';
		say("ram_lines: PASS");

		-- latch_only_in_reset: mike_saved, then bit 100 with ARESET '0'
		set_bits(s);
		pulse;
		assert ram_size = "0001" report "latch_only_in_reset: RAM_SIZE after mike_saved" severity failure;
		set_bits(s or bit_set(100));
		ticks(8);
		assert ram_size = "0001" report "latch_only_in_reset: RAM_SIZE changed without ARESET" severity failure;
		pulse;
		assert ram_size = "0011" report "latch_only_in_reset: RAM_SIZE after ARESET" severity failure;
		say("latch_only_in_reset: PASS");

		say("tb_mister_glue: PASS");
		running <= false;
		wait;
	end process;
end sim;
