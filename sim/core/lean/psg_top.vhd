---------------------------------------------------------------------------
-- lean/psg_top.vhd: the lean build's stand-in for PSG_top (pokeymax's two
-- PSGs), for the whole-core GHDL bench (the Atari800_Faults test core):
-- the outputs a PSG gives with PokeyMax Off, never written, without its
-- tone, noise and envelope generators. See sim/core/README.md, "The lean
-- build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/a8core/pokeymax/psg/top.vhdl:18-47 ((c) 2020 mark watson) so
-- the stand-in keeps its ports.
---------------------------------------------------------------------------
-- With PokeyMax Off (FANCY_ENABLE '0', pokeymax.vhdl:1474) the PSGs'
-- region is never decoded (:853-855), so WRITE_ENABLE stays '0' (:926-933)
-- and every register keeps its reset value, 0 (psg/top.vhdl:108-124).
-- Then: DO x"00" (the read of those registers and of IOA_IN, IOB_IN, open
-- at both instances: :250-316); IOA_OUT, IOB_OUT x"00", IOA_OE, IOB_OE '0'
-- (:543-546); channel_a_vol, _b_vol, _c_vol "00000" (the fixed volumes 0:
-- psg/volume.vhdl:37-38, :55-58, :67); channel_changed (:547) '1' in reset
-- (volume.vhdl:39) and '0' from the first clock after it (:51-54, the
-- volumes never change).
-- The check: WRITE_ENABLE '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

ENTITY PSG_top IS
	PORT
	(
		CLK : in std_logic;
		RESET_N : in std_logic;

		ENABLE : in std_logic;

		ENVELOPE32 : in std_logic := '1'; -- 0=16 step,1=32 step

		ADDR : in std_logic_vector(3 downto 0); --TODO: Handy to address this way, but could use the original crappy way if people prefer!
		WRITE_ENABLE : in std_logic;

		DI : in std_logic_vector(7 downto 0);
		DO : out std_logic_vector(7 downto 0);

		IOA_IN : in std_logic_vector(7 downto 0) := (others=>'0');
		IOB_IN : in std_logic_vector(7 downto 0) := (others=>'0');
		IOA_OUT : out std_logic_vector(7 downto 0);
		IOB_OUT : out std_logic_vector(7 downto 0);
		IOA_OE : out std_logic;
		IOB_OE : out std_logic;

		channel_a_vol : out std_logic_vector(4 downto 0);
		channel_b_vol : out std_logic_vector(4 downto 0);
		channel_c_vol : out std_logic_vector(4 downto 0);

		channel_changed : out std_logic
	);
END PSG_top;

architecture lean of PSG_top is
begin
	-- volume.vhdl's changed_reg, three of them or-ed: '1' in reset, '0' from the first clock after it
	changed : process
	begin
		channel_changed <= '1';
		if RESET_N /= '1' then
			wait until RESET_N = '1';
		end if;
		wait until rising_edge(CLK) or RESET_N = '0';
		if RESET_N = '1' then
			channel_changed <= '0';
			wait until RESET_N = '0';
		end if;
	end process;

	DO <= (others => '0');
	IOA_OUT <= (others => '0');
	IOB_OUT <= (others => '0');
	IOA_OE <= '0';
	IOB_OE <= '0';
	channel_a_vol <= (others => '0');
	channel_b_vol <= (others => '0');
	channel_c_vol <= (others => '0');

	check : process
	begin
		wait until WRITE_ENABLE = '1';
		wait until rising_edge(CLK);
		assert WRITE_ENABLE /= '1'
			report "lean PSG_top: a PSG register written; the lean build does not model PokeyMax's PSGs: run the full build"
			severity failure;
	end process;
end lean;
