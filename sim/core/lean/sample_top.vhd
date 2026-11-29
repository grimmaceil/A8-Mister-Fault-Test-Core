---------------------------------------------------------------------------
-- lean/sample_top.vhd: the lean build's stand-in for sample_top
-- (pokeymax's sample player and COVOX), for the whole-core GHDL bench (the
-- Atari800_Faults test core): the outputs it gives with PokeyMax Off,
-- never written, without its channels and ADPCM decoder. See
-- sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/a8core/pokeymax/sample/top.vhdl:17-56 ((c) 2020 mark watson)
-- so the stand-in keeps its ports.
---------------------------------------------------------------------------
-- WRITE_ENABLE is '0' while the program writes neither the sample region
-- (never decoded with PokeyMax Off, FANCY_ENABLE '0': pokeymax.vhdl:853-855,
-- :922-925) nor the COVOX mirror at $D600-$D603 (:890; address_decoder.vhdl:
-- 1319-1320). Then every register keeps its reset value (sample/top.vhdl:
-- 676-717): no channel's DMA (dma_on_reg 0), no recording, no interrupt.
-- The outputs (sample/top.vhdl's lines):
--   AUDIO0, AUDIO1: 0 (:570-582: the channels' values 0 from reset).
--   IRQ '0' (:764, irq_active_reg 0 from reset :705, set only for an
--     enabled channel :357).
--   RAM_ADDR x"0000", RAM_REQUEST '0', RAM_WRITE_ENABLE '0', RAM_WRITE_DATA
--     x"00" (:669-672: the request register is set only by a channel's DMA,
--     a recording or a CPU write to the sample RAM, :591-662).
--   ADPCM_STEP_REQUEST '0' (:311, with dma_on 0).
-- Two outputs the core never takes in this state get their reset values,
-- not their values: DO x"00" (the register read, :166-214, follows ADDR and
-- RAM_DATA; pokeymax takes it only for the sample region, :922-925, never
-- decoded here) and ADPCM_STEP_ADDR "0000000" (the decoder's step index,
-- :299, stepping through the channels; it reaches only sample_top's own
-- ADPCM_STEP_VALUE, pokeymax.vhdl:616-622).
-- The check: WRITE_ENABLE '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

ENTITY sample_top IS
	GENERIC
	(
		enable_record : integer := 0
	);
	PORT
	(
		CLK : in std_logic;
		RESET_N : in std_logic;

		ENABLE : in std_logic;  -- end of cycle
		REQUEST : in std_logic; -- read request, provide data next cycle

		WRITE_ENABLE : in std_logic;
		ADDR : in std_logic_vector(4 downto 0);
		DI : in std_logic_vector(7 downto 0);

		DO : out std_logic_vector(7 downto 0);
		AUDIO0 : out signed(15 downto 0);
		AUDIO1 : out signed(15 downto 0);
		IRQ : out std_logic;

		AUDIO_IN0 : in signed(15 downto 0);
		AUDIO_IN1 : in signed(15 downto 0);
		AUDIO_IN2 : in signed(15 downto 0);
		AUDIO_IN3 : in signed(15 downto 0);

		RAM_ADDR : out std_logic_vector(15 downto 0);
		RAM_REQUEST : out std_logic;
		RAM_WRITE_ENABLE : out std_logic;
		RAM_READY : in std_logic;
		RAM_DATA : in std_logic_vector(7 downto 0);
		RAM_WRITE_DATA : out std_logic_vector(7 downto 0);

		ADPCM_STEP_ADDR : out std_logic_vector(6 downto 0);
		ADPCM_STEP_REQUEST : out std_logic;
		ADPCM_STEP_READY : in std_logic;
		ADPCM_STEP_VALUE : in std_logic_vector(14 downto 0)
	);
END sample_top;

architecture lean of sample_top is
begin
	AUDIO0 <= (others => '0');
	AUDIO1 <= (others => '0');
	IRQ <= '0';
	RAM_ADDR <= (others => '0');
	RAM_REQUEST <= '0';
	RAM_WRITE_ENABLE <= '0';
	RAM_WRITE_DATA <= (others => '0');
	ADPCM_STEP_REQUEST <= '0';

	DO <= (others => '0');
	ADPCM_STEP_ADDR <= (others => '0');

	check : process
	begin
		wait until WRITE_ENABLE = '1';
		wait until rising_edge(CLK);
		assert WRITE_ENABLE /= '1'
			report "lean sample_top: the sample player or the COVOX at $D600 written; the lean build does not model it: run the full build"
			severity failure;
	end process;
end lean;
