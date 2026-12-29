---------------------------------------------------------------------------
-- mister_glue.vhd: the settings Atari800.sv derives from hps_io's status
-- word for atari800top, for the whole-core GHDL bench (the Atari800_Faults
-- test core). Each line copies the Atari800.sv line it names.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- The latched settings take their value on each clock with ARESET '1'
-- (Atari800.sv:927-938) and power up as there ('0', "000"). The buttons
-- (Atari800.sv:326, the MiSTer's own) are 0 in the bench.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mister_glue is
port (CLK, ARESET : in std_logic;
      STATUS : in std_logic_vector(127 downto 0);
      POKEYMAX_CONFIG : out std_logic_vector(38 downto 0);   -- Atari800.sv:403-447
      CPU_SPEED  : out std_logic_vector(5 downto 0);          -- :64, :731
      RAM_SIZE   : out std_logic_vector(2 downto 0);          -- ram_config, latched: :914, :934
      RAM_BOARD  : out std_logic_vector(2 downto 0);          -- ram_board (v0.9), latched beside it: menu_board, a value past the machine's list is none
      OS_MODE_800, OS_800_16K, PAL : out std_logic;           -- latched: :907-908, :915, :928-929, :935
      CLK_CONF   : out std_logic_vector(2 downto 0);          -- video_hz_config :236 (pal_hz, ntsc_hz latched :936-937)
      VBXE_MODE  : out std_logic_vector(3 downto 0);          -- :741
      CLIP_SIDES, GTIA_XCOLOR, SIO_MODE, TAPE_PWM_INVERT, INTERLACE_ENABLE,
      WARM_RESET_MENU, COLD_RESET_MENU : out std_logic;        -- :716, :717, :651, :703, :725, :737, :738 (buttons = 0)
      TAPE_PWM_CONFIG : out std_logic_vector(2 downto 0);     -- :702
      XE         : out std_logic);                            -- :646, from the live status, as there
end mister_glue;

architecture sim of mister_glue is
	signal mode800, os800_16k, pal_video, pal_hz : std_logic := '0';  -- :907, :908, :915, :916
	signal ram_config : std_logic_vector(2 downto 0) := "000";       -- :914
	signal ram_board_r, menu_board : std_logic_vector(2 downto 0) := "000";
	signal ntsc_hz : std_logic_vector(1 downto 0) := "00";           -- :917
	signal menu_mode800, menu_ntsc : std_logic;                       -- :901, :903

	-- unsigned sums of two-bit fields, as the Verilog's + on 2'b values
	function add2(a : std_logic_vector(1 downto 0); b : natural) return std_logic_vector is
	begin
		return std_logic_vector(unsigned(a) + to_unsigned(b, 2));
	end function;
	function add3(a : std_logic_vector(2 downto 0); b : natural) return std_logic_vector is
	begin
		return std_logic_vector(unsigned(a) + to_unsigned(b, 3));
	end function;
begin
	menu_mode800 <= STATUS(2);                                                 -- :901
	menu_ntsc <= STATUS(5);                                                    -- :903
	menu_board <= "000" when STATUS(101 downto 99) = "111" or (menu_mode800 = '0' and STATUS(101 downto 99) > "100") else STATUS(101 downto 99);

	process(CLK)                                                               -- :927
	begin
		if rising_edge(CLK) then
			if ARESET = '1' then
				mode800 <= menu_mode800;                                           -- :928
				os800_16k <= STATUS(110);                                          -- :929
				if menu_mode800 = '1' then                                         -- :934
					ram_config <= STATUS(37 downto 35);
				else
					ram_config <= STATUS(15 downto 13);
				end if;
				ram_board_r <= menu_board;
				pal_video <= not menu_ntsc;                                        -- :935
				pal_hz <= STATUS(113);                                             -- :936
				ntsc_hz <= STATUS(112 downto 111);                                 -- :937
			end if;
		end if;
	end process;

	OS_MODE_800 <= mode800;                                                    -- :733
	OS_800_16K <= os800_16k;                                                   -- :734
	RAM_SIZE <= ram_config;                                                    -- :732
	RAM_BOARD <= ram_board_r;
	PAL <= pal_video;                                                          -- :715
	CLK_CONF <= "10" & pal_hz when pal_video = '1' else '0' & ntsc_hz;         -- :236

	-- CPU_SPEEDS = {1, 2, 4, 8, 16, 0, 0, 0}[status[9:7]]                     -- :64, :731
	with STATUS(9 downto 7) select CPU_SPEED <=
		"000001" when "000",
		"000010" when "001",
		"000100" when "010",
		"001000" when "011",
		"010000" when "100",
		"000000" when others;

	VBXE_MODE <= STATUS(115) & not STATUS(63) & STATUS(60 downto 59);           -- :741
	CLIP_SIDES <= STATUS(34);                                                  -- :716
	GTIA_XCOLOR <= STATUS(114);                                                -- :717
	SIO_MODE <= STATUS(16);                                                    -- :651
	TAPE_PWM_CONFIG <= STATUS(66 downto 64);                                   -- :702
	TAPE_PWM_INVERT <= STATUS(67);                                             -- :703
	INTERLACE_ENABLE <= STATUS(62) or STATUS(61);                              -- :725
	WARM_RESET_MENU <= STATUS(39);                                             -- :737
	COLD_RESET_MENU <= STATUS(40);                                             -- :738 (buttons[1] = 0)
	XE <= '1' when menu_mode800 = '0' and menu_board = "000" and STATUS(15 downto 13) = "001" else '0'; -- :646

	-- pokeymax_config, :403-447 (the field order :425-447)
	process(STATUS)
		variable c : std_logic_vector(38 downto 0);
		variable s : std_logic_vector(2 downto 0);
	begin
		-- 38:36 mix_sel2 (:417)
		if unsigned(STATUS(98 downto 96)) < 4 then
			c(38 downto 36) := add3(STATUS(98 downto 96), 1);
		else
			c(38 downto 36) := add3(STATUS(98 downto 96), 2);
		end if;
		-- 35:33 mix_sel1 (:416)
		if unsigned(STATUS(94 downto 92)) < 5 then
			c(35 downto 33) := STATUS(94 downto 92);
		else
			c(35 downto 33) := add3(STATUS(94 downto 92), 1);
		end if;
		c(32 downto 31) := add2(STATUS(103 downto 102), 1);       -- psg_stereo :421
		c(30) := STATUS(104);                                     -- psg_envelope :422
		c(29 downto 28) := STATUS(106 downto 105);                -- psg_volume :423
		c(27 downto 26) := "00";                                  -- psg_freq :420 (tied in the test core: 101:99 are RAM Board's)
		-- 25:23 sid2_filter, 22:20 sid1_filter (:414-415)
		if STATUS(91) = '1' then s(2 downto 1) := STATUS(91 downto 90); else s(2 downto 1) := '0' & not STATUS(90); end if;
		s(0) := STATUS(87);
		c(25 downto 23) := s;
		if STATUS(89) = '1' then s(2 downto 1) := STATUS(89 downto 88); else s(2 downto 1) := '0' & not STATUS(88); end if;
		s(0) := STATUS(86);
		c(22 downto 20) := s;
		c(19) := not STATUS(95);                                  -- covox_restrict :418
		c(18) := '1';                                             -- psg_restrict :419 (tied too)
		c(17) := not STATUS(85);                                  -- sid_restrict :413
		-- 16:15 pokey_restrict (:409)
		if STATUS(81 downto 80) = "00" then
			c(16 downto 15) := "11";
		else
			c(16 downto 15) := std_logic_vector(unsigned(STATUS(81 downto 80)) - 1);
		end if;
		c(14) := STATUS(84);                                      -- irqs :412
		c(13) := not STATUS(82);                                  -- volume :410
		c(12) := STATUS(83);                                      -- channel_mode :411
		c(11 downto 10) := add2(STATUS(79 downto 78), 2);         -- adc_vol :408
		c(9 downto 8) := add2(STATUS(77 downto 76), 3);           -- gtia_mix :407
		c(7 downto 6) := add2(STATUS(75 downto 74), 2);           -- post_divide :406
		c(5 downto 4) := add2(STATUS(73 downto 72), 2);
		c(3) := not STATUS(33);                                   -- channel_en :404
		c(2) := not STATUS(32);
		c(1) := not STATUS(71);                                   -- mono_detect :405
		c(0) := STATUS(20);                                       -- enable :403
		POKEYMAX_CONFIG <= c;
	end process;
end sim;
