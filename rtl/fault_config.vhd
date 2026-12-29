---------------------------------------------------------------------------
-- fault_config.vhd: the faults in force in the Atari800_Faults test
-- core: the latch at reset of the faults file's vector with the Faults
-- page's picks, the clear of a saved pick at core load, the 130XE's
-- floating bus, the audio mute, and the menu masks.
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
-- no fault: 127:123 chip fault, 106:102 the second chip fault ("Chip2",
-- the same codes; upstream's PokeyMax PSG options have those bits in the
-- normal core, and Atari800.sv leaves them out here), 122:121 RAM fault,
-- 120:118 RAM bank (5 and 6: the extra banks, v0.6), 117:116 empty reads,
-- 109:107 data bit, 1 the added RAM's weak supply (v0.9: a line of its
-- own, so it goes with any other pick). The chip fields' 32 codes are all faults but 0
-- (v0.6: 26-31 are the MMU's six).
--
-- The latch: on each clock with ARESET '1', CONFIG takes a 320-bit fault
-- vector (fault_inject_pkg's fault_vec), made in three steps.
--   1. The menu's part: menu_to_wide of the fields in make_config's order
--      (15:11 chip, 10:9 RAM, 8:6 bank, 5:3 data bit, 2:1 empty reads, 0
--      spare '0'), or all zero while fault_ok is '0'. "Chip2" goes
--      through the same decoder, with the same other fields, and
--      merge_faults(its vector, "Chip"'s) joins the two: the flags add up,
--      and where both lines set one thing two ways (VCOUNT; the PIA's A0;
--      its A1, delay and all) "Chip" is used. Its flaky OS group is one
--      line's, never both, so the parts are ORed here: two flaky picks
--      share the data bit, and both parts are flaky.
--   2. merge_faults(FILE_FAULTS, the menu's part). FILE_FAULTS is
--      fault_file's: the loaded .flt file's 40 body bytes, or all zero
--      (no file, a refused one, or one still loading). The two are ORed
--      (ruling PB19), but where the file sets a RAM stuck or an OS flaky
--      group the menu's is ignored (PB20), and a file with any byte set
--      owns "Empty reads" (PB21); the rules are at merge_faults. The file
--      is not gated by fault_ok: Main_MiSTer sends a remembered file
--      again at each core load, and the clear below is for the menu's
--      picks only.
--   3. N13, the 130XE's floating bus: if XE is '1' and the merged F_EMPTY
--      is 0 ("like hardware"), F_EMPTY becomes 3 (random), with or
--      without a fault. fault_inject's "like hardware" is random on a
--      400/800 and $FF on an XL/XE; a 130XE's bus floats. XE is '1' for
--      an XL/XE with RAM XL at 128K, the setting only the 130XE
--      configuration uses (PB23): no status bit is free to name the
--      machine. F_EMPTY alone is no fault (any_fault doesn't read it), so
--      a 130XE with no fault still has fault_inject as a wire.
-- AUDIO_MUTE (N8) is bit B_AUDIO_MUTE of the latched vector's F_FLAGS1:
-- like every fault it changes only at a reset. Atari800.sv mutes the
-- audio with it. In fault_inject the bit only counts as a fault: empty
-- reads follow F_EMPTY's model, as with any fault (ruling PB16).
-- The ports Atari800.sv connects are plain std_logic_vector, not the
-- package's subtype (ruling PB11).
-- ARESET is atari800top's areset, high when Main_MiSTer resets the Atari
-- through REG_RESET (set_reset): at core load, F10, the OSD's Cold Reset,
-- a cartridge mount, and on an XL/XE F9 too. Main_MiSTer's reboot_800
-- (support/atari8bit/atari800.cpp) sends REG_RESET_RNMI, which leaves
-- ARESET low, only for a warm reset of a 400/800 (atari_status1 bit 3,
-- mode800); an XL/XE's F9 is a real reset, as its Reset key is (ruling
-- FR8). So a pick takes effect at the next F10, or F9 on an XL/XE, and
-- stays through every reset until it is changed.
--
-- The clear at core load (design section 14, answer 9): Main_MiSTer's
-- user_io_init holds status bit 0 at '1' while it sends the saved
-- settings, then drops it. A one-shot waits for bit 0 to rise (state 0),
-- then to fall (state 1). At that fall it moves to state 2 and holds
-- STATUS_SET '1' for one clock: hps_io takes STATUS_IN, the status with
-- the fault fields zeroed, and Main_MiSTer writes it back.
-- fault_ok turns '1' in state 2 once the slot fields (127:121, 106:102 and
-- 1, the RAM, the two chip and the weak supply's slot) have read zero for SETTLE_CLKS clocks in
-- a row; any slot bit at '1' restarts the count. Then it stays '1'. Until then the latch
-- takes 0 for the menu's part, so a pick saved in the settings file is
-- never latched.
-- The wait (ruling FR9): with an MGL <option>, Main_MiSTer sends the
-- status between loading the settings and sending them, bit 0 = 0 and
-- word 1 (bits 15:0) first. Bit 0 then falls while words 2-8 still hold
-- the earlier zeros, and the saved slots arrive a few microseconds later;
-- atari800_init's REG_RESET pulse can follow at once. The default, 2^20
-- clocks (about 37 ms at 28.6 MHz), spans that send. Only the slots count:
-- with every slot None the other fields do nothing (fault_inject is a
-- wire), so one left non-zero must not hold fault_ok back.
-- A later pulse of bit 0 (the OSD's Reset (Detach All)) clears nothing.
--
-- The menu masks (status_menumask D, E, F), from the live status, so the
-- page follows a pick at once:
--   D (RAM bank)    the RAM slot is not None
--   E (data bit)    a RAM bit stuck at 0 or 1, or an OS bit flaky (chip 4-7,
--                   on either line)
--   F (empty reads) a slot is not None, as fault_inject reads it: the RAM
--                   slot not 0, a chip slot not 0, or the weak supply on
--                   (ruling FR10)
--
-- Every register has its power-up value in its declaration; there is no
-- reset. Registers and logic only: no RAM or ROM (FR4); the package's
-- functions used here are compares and byte copies (ruling PB2).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fault_inject_pkg.all;

entity fault_config is
generic (SETTLE_CLKS : positive := 2**20);                 -- slot fields zero this long before fault_ok
port (
	CLK        : in  std_logic;                        -- clk_sys
	ARESET     : in  std_logic;                        -- atari800top ARESET: latch while high
	STATUS     : in  std_logic_vector(127 downto 0);   -- hps_io status
	CONFIG     : out std_logic_vector(319 downto 0);   -- the fault vector, to atari800top FAULT_CONFIG
	STATUS_IN  : out std_logic_vector(127 downto 0);   -- to hps_io status_in
	STATUS_SET : out std_logic;                        -- to hps_io status_set (hps_io acts on its rising edge)
	MENU_MASK  : out std_logic_vector(2 downto 0);     -- 2: F empty reads, 1: E data bit, 0: D bank
	FILE_FAULTS : in std_logic_vector(319 downto 0);   -- from fault_file: the loaded file's faults, or all 0
	XE         : in  std_logic;                        -- '1': XL/XE with RAM XL 128K and no RAM Board (the 130XE)
	AUDIO_MUTE : out std_logic                         -- the latched B_AUDIO_MUTE (N8)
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
	signal settle     : natural range 0 to SETTLE_CLKS - 1 := 0;  -- clocks in state 2 with the slots zero
	signal config_reg : fault_vec := (others => '0');
	signal menu_cfg   : std_logic_vector(15 downto 0);            -- the fields, in make_config's order

	alias chip : std_logic_vector(4 downto 0) is STATUS(127 downto 123);
	alias chip2 : std_logic_vector(4 downto 0) is STATUS(106 downto 102);
	alias ram  : std_logic_vector(1 downto 0) is STATUS(122 downto 121);
	alias weak : std_logic is STATUS(1);

	signal slots_zero : boolean;
begin
	slots_zero <= STATUS(127 downto 121) = "0000000" and chip2 = "00000" and weak = '0';
	menu_cfg   <= STATUS(127 downto 123) & STATUS(122 downto 121) & STATUS(120 downto 118)
	            & STATUS(109 downto 107) & STATUS(117 downto 116) & '0';

	process(CLK)
		variable chip_v, chip2_v : fault_vec;   -- each Chip line's vector, the RAM slot in both
		variable menu_v : fault_vec;   -- the menu's part
		variable v      : fault_vec;   -- the vector to latch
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
				if not slots_zero then
					settle <= 0;
				elsif settle = SETTLE_CLKS - 1 then
					fault_ok <= '1';  -- the SETTLE_CLKS-th clock in a row
				else
					settle <= settle + 1;
				end if;
			end case;

			if ARESET = '1' then
				if fault_ok = '1' then
					chip_v  := menu_to_wide(menu_cfg);
					chip2_v := menu_to_wide(chip2 & menu_cfg(10 downto 0));
					menu_v  := merge_faults(chip2_v, chip_v);   -- "Chip" wins a clash
					menu_v(8 * F_OS_FLAKY_AT + 7 downto 8 * F_OS_FLAKY_AT) :=
						fbyte(chip_v, F_OS_FLAKY_AT) or fbyte(chip2_v, F_OS_FLAKY_AT);   -- both parts
					menu_v(8 * F_FLAGS1 + B_WEAK_POWER) := weak;
				else
					menu_v := (others => '0');
				end if;
				v := merge_faults(FILE_FAULTS, menu_v);
				if XE = '1' and fbyte(v, F_EMPTY) = x"00" then
					v(8 * F_EMPTY + 7 downto 8 * F_EMPTY) := std_logic_vector(to_unsigned(EMPTY_RANDOM, 8));   -- N13: the package's 3
				end if;
				config_reg <= v;
			end if;
		end if;
	end process;

	CONFIG     <= config_reg;
	AUDIO_MUTE <= config_reg(8 * F_FLAGS1 + B_AUDIO_MUTE);
	STATUS_SET <= set_reg;
	STATUS_IN  <= x"000" & STATUS(115 downto 110) & x"00" & STATUS(101 downto 2) & '0' & STATUS(0);

	MENU_MASK(0) <= '1' when unsigned(ram) /= 0 else '0';                                    -- D
	MENU_MASK(1) <= '1' when unsigned(ram) = 1 or unsigned(ram) = 2
	                      or (unsigned(chip) >= 4 and unsigned(chip) <= 7)
	                      or (unsigned(chip2) >= 4 and unsigned(chip2) <= 7) else '0';         -- E
	MENU_MASK(2) <= '1' when weak = '1' or unsigned(ram) /= 0 or unsigned(chip) /= 0 or unsigned(chip2) /= 0 else '0';   -- F
end rtl;
