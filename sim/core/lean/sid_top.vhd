---------------------------------------------------------------------------
-- lean/sid_top.vhd: the lean build's stand-in for SID_top (pokeymax's two
-- SIDs), for the whole-core GHDL bench (the Atari800_Faults test core):
-- the outputs a SID gives with PokeyMax Off, never written or read,
-- without its voices and filter. See sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/a8core/pokeymax/sid/top.vhdl:17-62 ((c) 2020 mark watson) so
-- the stand-in keeps its ports.
---------------------------------------------------------------------------
-- With PokeyMax Off (INIT_CONFIG(0) '0', FANCY_ENABLE: pokeymax.vhdl:1474)
-- the SIDs' region is never decoded (:853-855), so WRITE_ENABLE and
-- READ_ENABLE stay '0' (:910-921). Then (sid/top.vhdl's lines):
--   rom_request, rom_addr: after each reset the SID looks up two filter
--     values (statevariable_q_dirty_reg and _f_dirty_reg '1' at reset,
--     :285-286): from the clock after the reset's release it requests the Q
--     word (rom_addr_mux "100") until a clock with rom_ready '1', then, a
--     clock later, the F word ("000") until rom_ready '1' (:823-901); idle,
--     the address stays the F word's (:835-837). The addresses (:940-962),
--     with the cutoff and Q registers 0 from reset (:276-278):
--     "000000010000" & sidtype & "0000" and "00000" & ('0' & sidtype) + 1 &
--     "0000000000". These go to the SDRAM through sid_data and
--     address_decoder.vhdl:754-765, so they are kept, clock for clock.
--   FILTER_F_OUT: statevariable_F_reg (:1068), 0 from reset (:277), the F
--     word's rom_data(12 downto 0) from its fetch (:866-870; the low word:
--     rom_high_word is the cutoff's bit 0, :944).
--   DO x"00", DRIVE_DO '1' (:522, :550: do_out_reg, 0 from reset :292,
--     changes only on a read :526).
--   AUDIO, FILTER_BP_OUT, FILTER_HP_OUT: 0 (:1060, :1066-1067; the voices'
--     registers 0 from reset :258-275, the volume 0 :282).
-- Outputs left open at both instances (pokeymax.vhdl:672-735) get their
-- reset values, not their values: POT_RESET '0' (potcount_reg(8), :291,
-- :1013, toggling with the SID's 1 MHz enable) and DEBUG_WV1, DEBUG_EV1,
-- DEBUG_AM1 0 (:1062-1064).
-- The check: WRITE_ENABLE or READ_ENABLE '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

ENTITY SID_top IS
	GENERIC
	(
		wave_base: std_logic_vector(16 downto 0)
	);
	PORT
	(
		CLK : in std_logic; -- >1MHz, ideally higher for more accurate filter (as long as timing met)
		RESET_N : in std_logic;

		ENABLE : in std_logic; -- Typically ~1MHz

		ADDR : in std_logic_vector(4 downto 0);
		READ_ENABLE : in std_logic;
		WRITE_ENABLE : in std_logic;

		POT_X : in std_logic;
		POT_Y : in std_logic;
		POT_RESET : out std_logic;

		DI : in std_logic_vector(7 downto 0);
		DO : out std_logic_vector(7 downto 0);
		DRIVE_DO : out std_logic;

		AUDIO : out signed(15 downto 0);

		DEBUG_WV1 : out unsigned(11 downto 0);
		DEBUG_EV1 : out unsigned(7 downto 0);
		DEBUG_AM1 : out signed(15 downto 0);

		sidtype : in std_logic; -- 0=8580 filter, 1=6581 filter
		EXT : in std_logic_vector(1 downto 0); -- 00=GND,01=digifix,10=ADC
		EXT_ADC : in unsigned(15 downto 0);

		rom_addr : out std_logic_vector(16 downto 0);
		rom_data : in std_logic_vector(31 downto 0);
		rom_request : out std_logic;
		rom_ready : in std_logic;

		FILTER_BP_OUT : out signed(17 downto 8);
		FILTER_HP_OUT : out signed(17 downto 8);
		FILTER_F_OUT : out std_logic_vector(12 downto 0);
		FILTER_F_BP : in std_logic_vector(12 downto 0);
		FILTER_F_HP : in std_logic_vector(12 downto 0)
	);
END SID_top;

architecture lean of SID_top is
	type rom_state_t is (rom_idle, rom_q, rom_f);   -- sid/top.vhdl's rom_state_init, _romrequest_statevariable_q, _f
	signal rom_state : rom_state_t := rom_idle;
	signal f_word : std_logic_vector(12 downto 0) := (others => '0');
begin
	-- the two look-ups after each reset (sid/top.vhdl:823-901); it waits on RESET_N alone once they are done
	lookups : process
	begin
		rom_state <= rom_idle;
		f_word <= (others => '0');
		if RESET_N /= '1' then
			wait until RESET_N = '1';
		end if;
		for word in 0 to 1 loop                   -- 0: Q, 1: F
			wait until rising_edge(CLK) or RESET_N = '0';
			exit when RESET_N = '0';
			if word = 0 then rom_state <= rom_q; else rom_state <= rom_f; end if;
			loop
				wait until rising_edge(CLK) or RESET_N = '0';
				exit when RESET_N = '0' or rom_ready = '1';
			end loop;
			exit when RESET_N = '0';
			if word = 1 then
				f_word <= rom_data(12 downto 0);
			end if;
			rom_state <= rom_idle;
		end loop;
		if RESET_N = '1' then
			wait until RESET_N = '0';
		end if;
	end process;

	rom_request <= '0' when rom_state = rom_idle else '1';
	rom_addr <= "000000010000" & sidtype & "0000" when rom_state = rom_q
	            else "00000" & std_logic_vector(unsigned'('0' & sidtype) + 1) & "0000000000";
	FILTER_F_OUT <= f_word;

	DO <= (others => '0');
	DRIVE_DO <= '1';
	AUDIO <= (others => '0');
	FILTER_BP_OUT <= (others => '0');
	FILTER_HP_OUT <= (others => '0');

	POT_RESET <= '0';
	DEBUG_WV1 <= (others => '0');
	DEBUG_EV1 <= (others => '0');
	DEBUG_AM1 <= (others => '0');

	check : process
	begin
		wait until WRITE_ENABLE = '1' or READ_ENABLE = '1';
		wait until rising_edge(CLK);
		assert not (WRITE_ENABLE = '1' or READ_ENABLE = '1')
			report "lean SID_top: a SID register accessed; the lean build does not model PokeyMax's SIDs: run the full build"
			severity failure;
	end process;
end lean;
