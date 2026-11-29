---------------------------------------------------------------------------
-- lean/tape_handler.vhd: the lean build's stand-in for tape_handler (the
-- MiSTer's cassette player), for the whole-core GHDL bench (the
-- Atari800_Faults test core): its outputs with no tape, never fed, without
-- its FIFO and wave generators. See sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/sioemu/tape_handler.vhdl:11-38 ((c) 2026 Wojciech Mostowski)
-- so the stand-in keeps its ports.
---------------------------------------------------------------------------
-- With wr_en '0' (the bench's TAPE_DATA_WR: no tape) the FIFO stays empty,
-- so the registers keep their reset values (tape_handler.vhdl:64-69:
-- pins_out_reg "01", pwm_out_reg '0', active_reg '0'; :94 needs a word in
-- the FIFO). The outputs (tape_handler.vhdl's lines):
--   fifo_empty '1', fifo_full '0' (:317, the empty scfifo of fifo_tape.vhd).
--   fsk_active, pwm_active '0' (:309-310, :315-316: active_reg '0').
--   fsk_out '1' (:307, :313: pins_out_reg(0)).
--   pwm_out: pwm_invert (:308, :314: pins_out_reg(1) '0' xor pwm_invert).
--   audio_out x"00" (:300-303: neither output active).
-- The check: wr_en '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

ENTITY tape_handler IS
GENERIC
(
	wave_sound: integer := 1
);
PORT
(
	clk : in std_logic;
	reset_n : in std_logic;

	data_in : in std_logic_vector(31 downto 0);
	wr_en : in std_logic;

	fifo_reset : in std_logic;
	fifo_empty : out std_logic;
	fifo_full : out std_logic;

	fsk_active : out std_logic;
	pwm_active : out std_logic;
	fsk_out : out std_logic;
	pwm_out : out std_logic;
	pwm_invert : in std_logic;
	fsk_motor : in std_logic;
	pwm_motor : in std_logic;
	tape_sound_en : in std_logic;
	audio_out : out std_logic_vector(7 downto 0)
);
END tape_handler;

architecture lean of tape_handler is
begin
	fifo_empty <= '1';
	fifo_full <= '0';
	fsk_active <= '0';
	pwm_active <= '0';
	fsk_out <= '1';
	pwm_out <= pwm_invert;
	audio_out <= (others => '0');

	check : process
	begin
		wait until wr_en = '1';
		wait until rising_edge(clk);
		assert wr_en /= '1'
			report "lean tape_handler: a tape fed; the lean build does not model the tape: run the full build"
			severity failure;
	end process;
end lean;
