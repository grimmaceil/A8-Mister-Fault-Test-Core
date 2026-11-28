---------------------------------------------------------------------------
-- fault_config.vhd: the Faults page's settings for the Atari800_Faults
-- test core: the latch at cold reset, the clear of a saved fault at core
-- load, and the menu masks.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- The Faults page's fields in hps_io's status (design section 6), all 0 =
-- no fault: 127:123 chip fault, 122:121 RAM fault, 120:118 RAM bank,
-- 117:116 empty reads, 109:107 data bit.
--
-- The latch: on each clock with ARESET '1', CONFIG takes the fields in
-- fault_inject's order (15:11 chip, 10:9 RAM, 8:6 bank, 5:3 data bit,
-- 2:1 empty reads, 0 spare '0'), or x"0000" while fault_ok is '0'. ARESET
-- is atari800top's areset, high only for a cold reset (core load, F10,
-- the OSD's Cold Reset, a cartridge mount); a warm reset (F9) is an RNMI
-- and leaves it low. So a pick takes effect at the next cold reset and
-- stays through warm and cold resets until it is changed.
--
-- The clear at core load (design section 14, answer 9): Main_MiSTer's
-- user_io_init holds status bit 0 at '1' while it sends the saved
-- settings, then drops it. A one-shot waits for bit 0 to rise (state 0),
-- then to fall (state 1). At that fall it moves to state 2 and holds
-- STATUS_SET '1' for one clock: hps_io takes STATUS_IN, the status with
-- the fault fields zeroed, and Main_MiSTer writes it back. fault_ok turns
-- '1' in state 2 once the fields read zero, and stays '1'. Until then the
-- latch takes 0, so a fault saved in the settings file is never latched.
-- A later pulse of bit 0 (the OSD's Reset (Detach All)) clears nothing.
--
-- The menu masks (status_menumask D, E, F), from the live status, so the
-- page follows a pick at once:
--   D (RAM bank)    the RAM slot is not None
--   E (data bit)    a RAM bit stuck at 0 or 1, or an OS bit flaky (chip 4-7)
--   F (empty reads) either slot is not None
--
-- Every register has its power-up value in its declaration; there is no
-- reset. Registers and logic only: no RAM or ROM (FR4).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fault_config is
port (
	CLK        : in  std_logic;                        -- clk_sys
	ARESET     : in  std_logic;                        -- atari800top ARESET: latch while high
	STATUS     : in  std_logic_vector(127 downto 0);   -- hps_io status
	CONFIG     : out std_logic_vector(15 downto 0);    -- to atari800top FAULT_CONFIG
	STATUS_IN  : out std_logic_vector(127 downto 0);   -- to hps_io status_in
	STATUS_SET : out std_logic;                        -- to hps_io status_set (hps_io acts on its rising edge)
	MENU_MASK  : out std_logic_vector(2 downto 0)      -- 2: F empty reads, 1: E data bit, 0: D bank
);
end fault_config;

architecture rtl of fault_config is
	-- the clear at load's one-shot
	constant LOAD_WAIT : std_logic_vector(1 downto 0) := "00"; -- state 0: bit 0 not yet raised
	constant LOAD_SEND : std_logic_vector(1 downto 0) := "01"; -- state 1: bit 0 high, the saved settings arrive
	constant LOAD_DONE : std_logic_vector(1 downto 0) := "10"; -- state 2: the clear has been asked for

	signal load_state : std_logic_vector(1 downto 0) := LOAD_WAIT;
	signal set_reg    : std_logic := '0';
	signal fault_ok   : std_logic := '0';
	signal config_reg : std_logic_vector(15 downto 0) := x"0000";

	alias chip : std_logic_vector(4 downto 0) is STATUS(127 downto 123);
	alias ram  : std_logic_vector(1 downto 0) is STATUS(122 downto 121);

	signal fields_zero : boolean;
begin
	fields_zero <= STATUS(127 downto 116) = x"000" and STATUS(109 downto 107) = "000";

	process(CLK)
	begin
		if rising_edge(CLK) then
			set_reg <= '0';
			case load_state is
			when LOAD_WAIT =>
				if STATUS(0) = '1' then
					load_state <= LOAD_SEND;
				end if;
			when LOAD_SEND =>
				if STATUS(0) = '0' then
					load_state <= LOAD_DONE;
					set_reg <= '1';
				end if;
			when others =>  -- LOAD_DONE
				if fields_zero then
					fault_ok <= '1';
				end if;
			end case;

			if ARESET = '1' then
				if fault_ok = '1' then
					config_reg <= STATUS(127 downto 123) & STATUS(122 downto 121) & STATUS(120 downto 118)
					            & STATUS(109 downto 107) & STATUS(117 downto 116) & '0';
				else
					config_reg <= x"0000";
				end if;
			end if;
		end if;
	end process;

	CONFIG     <= config_reg;
	STATUS_SET <= set_reg;
	STATUS_IN  <= x"000" & STATUS(115 downto 110) & "000" & STATUS(106 downto 0);

	MENU_MASK(0) <= '1' when unsigned(ram) /= 0 else '0';                                    -- D
	MENU_MASK(1) <= '1' when unsigned(ram) = 1 or unsigned(ram) = 2
	                      or (unsigned(chip) >= 4 and unsigned(chip) <= 7) else '0';           -- E
	MENU_MASK(2) <= '1' when unsigned(ram) /= 0 or unsigned(chip) /= 0 else '0';             -- F
end rtl;
