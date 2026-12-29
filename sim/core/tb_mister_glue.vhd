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
-- mike_saved is the status of Mike's saved settings file, ATARI800_v90.CFG:
-- its first bytes 24 00 00 00 08 00 ... are the status word's bytes from
-- bit 0 up (the diag project's mister-findings xl-mode.md, section 1):
-- bit 2 (400/800), bit 5 (NTSC), bit 35 (RAM 800 = 1, 16K).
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
	signal ram_size, ram_board, clk_conf, tape_pwm_config : std_logic_vector(2 downto 0);
	signal os_mode_800, os_800_16k, pal : std_logic;
	signal vbxe_mode : std_logic_vector(3 downto 0);
	signal clip_sides, gtia_xcolor, sio_mode, tape_pwm_invert, interlace_enable,
	       warm_reset_menu, cold_reset_menu, xe : std_logic;
begin
	clk <= not clk after 17460 ps when running;

	dut : entity work.mister_glue
	port map (CLK => clk, ARESET => areset, STATUS => status, POKEYMAX_CONFIG => pokeymax_config,
		CPU_SPEED => cpu_speed, RAM_SIZE => ram_size, RAM_BOARD => ram_board, OS_MODE_800 => os_mode_800, OS_800_16K => os_800_16k,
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
	begin
		-- mike_saved
		s := (others => '0');
		s(7 downto 0) := x"24";
		s(39 downto 32) := x"08";
		set_bits(s);
		pulse;
		assert os_mode_800 = '1' report "mike_saved: OS_MODE_800" severity failure;
		assert ram_size = "001" report "mike_saved: RAM_SIZE" severity failure;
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

		-- ram48: bits 2, 5, 35, 36
		set_bits(bit_set(2) or bit_set(5) or bit_set(35) or bit_set(36));
		pulse;
		assert ram_size = "011" report "ram48: RAM_SIZE" severity failure;
		say("ram48: PASS");

		-- xl_130xe: bits 5, 13
		set_bits(bit_set(5) or bit_set(13));
		pulse;
		assert os_mode_800 = '0' report "xl_130xe: OS_MODE_800" severity failure;
		assert ram_size = "001" report "xl_130xe: RAM_SIZE" severity failure;
		assert xe = '1' report "xl_130xe: XE" severity failure;
		assert ram_board = "000" report "xl_130xe: RAM_BOARD" severity failure;
		say("xl_130xe: PASS");

		-- ram_board (v0.9): each machine's own list, a value past it none; a board is no 130XE
		for b in 0 to 7 loop
			for m in 0 to 1 loop
				s := bit_set(5) or bit_set(13);
				s(101 downto 99) := std_logic_vector(to_unsigned(b, 3));
				if m = 1 then s(2) := '1'; end if;
				set_bits(s);
				pulse;
				if b <= 4 + 2 * m then
					assert unsigned(ram_board) = b report "ram_board: value " & integer'image(b) severity failure;
				else
					assert ram_board = "000" report "ram_board: value " & integer'image(b) & " is none's" severity failure;
				end if;
				assert (xe = '1') = (m = 0 and ram_board = "000") report "ram_board: XE" severity failure;
			end loop;
		end loop;
		s := (others => '0');                                         -- mike_saved again
		s(7 downto 0) := x"24";
		s(39 downto 32) := x"08";
		say("ram_board: PASS");

		-- latch_only_in_reset: mike_saved, then bit 36 with ARESET '0'
		set_bits(s);
		pulse;
		assert ram_size = "001" report "latch_only_in_reset: RAM_SIZE after mike_saved" severity failure;
		set_bits(s or bit_set(36));
		ticks(8);
		assert ram_size = "001" report "latch_only_in_reset: RAM_SIZE changed without ARESET" severity failure;
		pulse;
		assert ram_size = "011" report "latch_only_in_reset: RAM_SIZE after ARESET" severity failure;
		say("latch_only_in_reset: PASS");

		say("tb_mister_glue: PASS");
		running <= false;
		wait;
	end process;
end sim;
