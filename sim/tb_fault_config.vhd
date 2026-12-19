---------------------------------------------------------------------------
-- tb_fault_config.vhd: self-checking testbench for fault_config, the
-- Faults page's latch, clear at core load and menu masks (the
-- Atari800_Faults test core).
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- Notation ($ = hex):
--   fields_a(chip, ram, bank, dbit, empty)  the brief's fields(): sets the
--                  five fault fields of dut_a's STATUS (127:123, 122:121,
--                  120:118, 109:107, 117:116); fields_b to fields_d the
--                  same for dut_b to dut_d
--   bit_a(i, v)    dut_a's STATUS(i) <= v (bit_b to bit_d the same)
--   edges          the rising edges of STATUS_SET as hps_io sees them: a
--                  clock with STATUS_SET '1' after one with '0'. At each,
--                  the model keeps STATUS_IN (hps_io's status_req) and the
--                  STATUS of that clock.
--   chk_a(c, n)    at the next falling edge: dut_a's CONFIG = c (the
--                  320-bit fault vector; NO_FAULTS is all zero), n edges
--                  so far, and STATUS_SET '1' for n clocks so far (one
--                  per edge); chk_b, chk_c, chk_d the same
--   SETTLE         every instance's SETTLE_CLKS: fault_ok rises once the
--                  slot fields (127:121) have read zero for SETTLE clocks
--                  in a row in state 2 (ruling FR9)
-- dut_a runs the load sequence case after case; dut_b runs no_saved_fault.
-- dut_c (an addition to the brief) runs hps_send_order, Main_MiSTer's own
-- order: bit 0 rises with the fields still zero, the saved fields arrive
-- while it is high, and ARESET is high throughout. Then it runs
-- fault_ok_waits_for_the_slots and latch_each_bit, which walk one field
-- bit at a time. dut_d (FR9) runs mgl_stale_fall: bit 0 falls while the
-- fields are still stale zeros, and the saved slots arrive just after.
-- dut_a to dut_d have FILE_FAULTS all zero and XE '0': the menu alone.
-- dut_e (Part B's Task 3; ruling PB8) has FILE_FAULTS and XE driven here:
-- the file with the menu's picks, the XE's floating bus (N13) and the
-- audio mute (N8). Its first case, file_needs_no_fault_ok, runs before
-- its STATUS(0) has ever risen. chk_e also holds AUDIO_MUTE to bit
-- B_AUDIO_MUTE of the expected vector.
-- ff_f and dut_f (an addition; Task 2's review) are fault_file feeding
-- fault_config, as Atari800.sv is to wire them: popup_and_latch sets each
-- popup beside what the latch took, the two one-clock corners included.
--   popup          a rising edge of ff_f's INFO_REQ, as hps_io sees it;
--                  the model keeps INFO at that edge
-- Lines marked "(addition)" go beyond the brief's cases.
-- Inputs change just after a rising edge; outputs are checked at the
-- falling edge. The first failed check stops the run (GHDL
-- --assert-level=error); a full run ends with "tb_fault_config: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_fault_config is
end tb_fault_config;

architecture sim of tb_fault_config is
	constant PERIOD : time := 10 ns;
	constant SETTLE : positive := 16;

	signal clk     : std_logic := '0';
	signal running : boolean := true;

	-- dut_a: the load sequence
	signal areset_a     : std_logic := '0';
	signal status_a     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_a     : std_logic_vector(319 downto 0);
	signal status_in_a  : std_logic_vector(127 downto 0);
	signal status_set_a : std_logic;
	signal mask_a       : std_logic_vector(2 downto 0);

	-- dut_b: no_saved_fault
	signal areset_b     : std_logic := '0';
	signal status_b     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_b     : std_logic_vector(319 downto 0);
	signal status_in_b  : std_logic_vector(127 downto 0);
	signal status_set_b : std_logic;
	signal mask_b       : std_logic_vector(2 downto 0);

	-- dut_c: hps_send_order
	signal areset_c     : std_logic := '0';
	signal status_c     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_c     : std_logic_vector(319 downto 0);
	signal status_in_c  : std_logic_vector(127 downto 0);
	signal status_set_c : std_logic;
	signal mask_c       : std_logic_vector(2 downto 0);

	-- dut_d: mgl_stale_fall
	signal areset_d     : std_logic := '0';
	signal status_d     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_d     : std_logic_vector(319 downto 0);
	signal status_in_d  : std_logic_vector(127 downto 0);
	signal status_set_d : std_logic;
	signal mask_d       : std_logic_vector(2 downto 0);

	-- dut_e: the file and the menu together
	signal areset_e     : std_logic := '0';
	signal status_e     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_e     : std_logic_vector(319 downto 0);
	signal status_in_e  : std_logic_vector(127 downto 0);
	signal status_set_e : std_logic;
	signal mask_e       : std_logic_vector(2 downto 0);
	signal file_e       : std_logic_vector(319 downto 0) := (others => '0');
	signal xe_e         : std_logic := '0';
	signal mute_e       : std_logic;
	signal old_set_e    : std_logic := '0';
	signal edges_e, highs_e : natural := 0;

	-- ff_f into dut_f: fault_file feeding fault_config; dut_f's STATUS is
	-- all zero for the whole run, so its fault_ok never rises
	signal areset_f     : std_logic := '0';
	signal download_f   : std_logic := '0';
	signal wr_f         : std_logic := '0';
	signal data_f       : std_logic_vector(7 downto 0) := (others => '0');
	signal file_f       : std_logic_vector(319 downto 0);
	signal info_req_f   : std_logic;
	signal info_f       : std_logic_vector(7 downto 0);
	signal config_f     : std_logic_vector(319 downto 0);
	signal mute_f       : std_logic;
	signal old_req_f    : std_logic := '0';
	signal popups_f     : natural := 0;                                    -- INFO_REQ's rising edges
	signal last_info_f  : std_logic_vector(7 downto 0) := (others => '0');  -- INFO at the last one
	constant STATUS_NONE : std_logic_vector(127 downto 0) := (others => '0');

	-- the hps_io model: STATUS_SET's edges, and what the last one took;
	-- highs counts the clocks with STATUS_SET '1' (one per edge)
	signal old_set_a, old_set_b, old_set_c, old_set_d : std_logic := '0';
	signal edges_a, edges_b, edges_c, edges_d : natural := 0;
	signal highs_a, highs_b, highs_c, highs_d : natural := 0;
	signal req_a, req_b, req_c : std_logic_vector(127 downto 0) := (others => '0');  -- STATUS_IN
	signal req_st_a, req_st_b, req_st_c : std_logic_vector(127 downto 0) := (others => '0');  -- STATUS

	-- "$" + hex digits, X for a nibble with a metavalue
	function hex(v : std_logic_vector) return string is
		constant n      : natural := (v'length + 3) / 4;
		constant digits : string(1 to 16) := "0123456789ABCDEF";
		variable x      : std_logic_vector(n*4-1 downto 0) := (others => '0');
		variable nib    : std_logic_vector(3 downto 0);
		variable s      : string(1 to n);
	begin
		x(v'length-1 downto 0) := v;
		for i in 0 to n-1 loop
			nib := x(4*(n-1-i)+3 downto 4*(n-1-i));
			if is_x(nib) then
				s(i+1) := 'X';
			else
				s(i+1) := digits(to_integer(unsigned(nib))+1);
			end if;
		end loop;
		return "$" & s;
	end hex;

	function bin(v : std_logic_vector) return string is
		variable s : string(1 to v'length);
		variable k : natural := 1;
	begin
		for i in v'range loop
			s(k) := std_logic'image(v(i))(2);
			k := k + 1;
		end loop;
		return s;
	end bin;

	-- a fault field's bit: 127:116 or 109:107
	function is_field(i : natural) return boolean is
	begin
		return i >= 116 or (i >= 107 and i <= 109);
	end is_field;

	constant NO_FAULTS : fault_vec := (others => '0');

	-- the plan's reference file's vector (tb_fault_file's REF_VEC): GTIA
	-- not there, PIA out, the $E000 part's D0 flaky, RAM D3 stuck at 0 in
	-- every bank; F_EMPTY 0
	constant REF_VEC : fault_vec := with_byte(with_byte(with_byte(with_byte(with_byte(NO_FAULTS,
		F_FLAGS0, 16#90#), F_OS_FLAKY_AT, 4), F_OS_FLAKY, 1), F_RAM_STUCK_AT, 16#0F#), F_RAM_STUCK0, 8);
	-- a file with the audio mute alone
	constant MUTE_VEC : fault_vec := with_byte(NO_FAULTS, F_FLAGS1, 2**B_AUDIO_MUTE);

	-- byte i (0-47) of the .flt file that holds v: "A8FL", version 2,
	-- body length 40, the body's 16-bit sum low byte first, the 40 body
	-- bytes
	function file_byte(v : fault_vec; i : natural) return std_logic_vector is
		variable sum : natural := 0;
		variable r   : natural := 0;
	begin
		for k in 0 to 39 loop
			sum := sum + to_integer(unsigned(fbyte(v, k)));
		end loop;
		if i < 4 then
			return FLT_MAGIC(8 * i + 7 downto 8 * i);
		elsif i = 4 then
			r := FLT_VERSION;
		elsif i = 5 then
			r := FLT_BODY_LEN;
		elsif i = 6 then
			r := sum mod 256;
		elsif i = 7 then
			r := sum / 256;
		else
			return fbyte(v, i - 8);
		end if;
		return std_logic_vector(to_unsigned(r, 8));
	end file_byte;

	-- the 16-bit menu config (make_config's layout) for STATUS field bit i
	-- alone: 127:118 -> 15:6, 117:116 -> 2:1, 109:107 -> 5:3
	function config_bit(i : natural) return std_logic_vector is
		variable v : std_logic_vector(15 downto 0) := x"0000";
	begin
		if i >= 118 then
			v(i - 112) := '1';
		elsif i >= 116 then
			v(i - 115) := '1';
		else
			v(i - 104) := '1';
		end if;
		return v;
	end config_bit;

begin

	dut_a : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_a,
		STATUS     => status_a,
		CONFIG     => config_a,
		STATUS_IN  => status_in_a,
		STATUS_SET => status_set_a,
		MENU_MASK  => mask_a,
		FILE_FAULTS => NO_FAULTS,
		XE         => '0',
		AUDIO_MUTE => open
	);

	dut_b : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_b,
		STATUS     => status_b,
		CONFIG     => config_b,
		STATUS_IN  => status_in_b,
		STATUS_SET => status_set_b,
		MENU_MASK  => mask_b,
		FILE_FAULTS => NO_FAULTS,
		XE         => '0',
		AUDIO_MUTE => open
	);

	dut_c : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_c,
		STATUS     => status_c,
		CONFIG     => config_c,
		STATUS_IN  => status_in_c,
		STATUS_SET => status_set_c,
		MENU_MASK  => mask_c,
		FILE_FAULTS => NO_FAULTS,
		XE         => '0',
		AUDIO_MUTE => open
	);

	dut_d : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_d,
		STATUS     => status_d,
		CONFIG     => config_d,
		STATUS_IN  => status_in_d,
		STATUS_SET => status_set_d,
		MENU_MASK  => mask_d,
		FILE_FAULTS => NO_FAULTS,
		XE         => '0',
		AUDIO_MUTE => open
	);

	dut_e : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_e,
		STATUS     => status_e,
		CONFIG     => config_e,
		STATUS_IN  => status_in_e,
		STATUS_SET => status_set_e,
		MENU_MASK  => mask_e,
		FILE_FAULTS => file_e,
		XE         => xe_e,
		AUDIO_MUTE => mute_e
	);

	ff_f : entity work.fault_file
	port map (
		CLK         => clk,
		ARESET      => areset_f,
		DOWNLOAD    => download_f,
		WR          => wr_f,
		DATA        => data_f,
		FILE_FAULTS => file_f,
		INFO_REQ    => info_req_f,
		INFO        => info_f
	);

	dut_f : entity work.fault_config
	generic map (SETTLE_CLKS => SETTLE)
	port map (
		CLK        => clk,
		ARESET     => areset_f,
		STATUS     => STATUS_NONE,
		CONFIG     => config_f,
		STATUS_IN  => open,
		STATUS_SET => open,
		MENU_MASK  => open,
		FILE_FAULTS => file_f,
		XE         => '0',
		AUDIO_MUTE => mute_f
	);

	clkgen : process
	begin
		while running loop
			clk <= '0';
			wait for PERIOD / 2;
			clk <= '1';
			wait for PERIOD / 2;
		end loop;
		wait;
	end process;

	-- hps_io's uio_block: old_status_set <= status_set;
	-- if(~old_status_set & status_set) status_req <= status_in;
	hps_model : process(clk)
	begin
		if rising_edge(clk) then
			old_set_a <= status_set_a;
			if old_set_a = '0' and status_set_a = '1' then
				edges_a <= edges_a + 1;
				req_a <= status_in_a;
				req_st_a <= status_a;
			end if;
			if status_set_a = '1' then
				highs_a <= highs_a + 1;
			end if;
			old_set_b <= status_set_b;
			if old_set_b = '0' and status_set_b = '1' then
				edges_b <= edges_b + 1;
				req_b <= status_in_b;
				req_st_b <= status_b;
			end if;
			if status_set_b = '1' then
				highs_b <= highs_b + 1;
			end if;
			old_set_c <= status_set_c;
			if old_set_c = '0' and status_set_c = '1' then
				edges_c <= edges_c + 1;
				req_c <= status_in_c;
				req_st_c <= status_c;
			end if;
			if status_set_c = '1' then
				highs_c <= highs_c + 1;
			end if;
			old_set_d <= status_set_d;
			if old_set_d = '0' and status_set_d = '1' then
				edges_d <= edges_d + 1;
			end if;
			if status_set_d = '1' then
				highs_d <= highs_d + 1;
			end if;
			old_set_e <= status_set_e;
			if old_set_e = '0' and status_set_e = '1' then
				edges_e <= edges_e + 1;
			end if;
			if status_set_e = '1' then
				highs_e <= highs_e + 1;
			end if;
			-- hps_io's info popup: if(~old_info_req & info_req) keeps info
			old_req_f <= info_req_f;
			if old_req_f = '0' and info_req_f = '1' then
				popups_f <= popups_f + 1;
				last_info_f <= info_f;
				-- active_mon: "ACTIVE" (4) only with a fault in force
				assert info_f /= x"04" or config_f /= NO_FAULTS
					report "active_mon: an ACTIVE popup with no fault latched in dut_f"
					severity error;
			end if;
		end if;
	end process;

	-- STATUS_SET is '0' or '1' on every clock, from power-up on
	set_mon : process
	begin
		wait until falling_edge(clk);
		assert (status_set_a = '0' or status_set_a = '1') and (status_set_b = '0' or status_set_b = '1')
		       and (status_set_c = '0' or status_set_c = '1') and (status_set_d = '0' or status_set_d = '1')
		       and (status_set_e = '0' or status_set_e = '1')
			report "STATUS_SET is not 0 or 1: dut_a " & std_logic'image(status_set_a) & ", dut_b "
			       & std_logic'image(status_set_b) & ", dut_c " & std_logic'image(status_set_c)
			       & ", dut_d " & std_logic'image(status_set_d) & ", dut_e " & std_logic'image(status_set_e)
			severity error;
	end process;

	stim : process
		variable cname : line;
		variable sa, sb, sc, sd, se : std_logic_vector(127 downto 0) := (others => '0');
		variable np_f : natural := 0;   -- the popups expected so far from ff_f
		variable menu_e : fault_vec;
		variable want_d, want_e, want_f : std_logic;
		variable base : std_logic_vector(15 downto 0);

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure clocks(n : natural) is
		begin
			for i in 1 to n loop
				wait until rising_edge(clk);
			end loop;
		end clocks;

		procedure set_fields(v : inout std_logic_vector(127 downto 0); chip, ram, bank, dbit, empty : natural) is
		begin
			v(127 downto 123) := std_logic_vector(to_unsigned(chip, 5));
			v(122 downto 121) := std_logic_vector(to_unsigned(ram, 2));
			v(120 downto 118) := std_logic_vector(to_unsigned(bank, 3));
			v(117 downto 116) := std_logic_vector(to_unsigned(empty, 2));
			v(109 downto 107) := std_logic_vector(to_unsigned(dbit, 3));
		end set_fields;

		procedure fields_a(chip, ram, bank, dbit, empty : natural) is
		begin
			set_fields(sa, chip, ram, bank, dbit, empty);
			status_a <= sa;
		end fields_a;

		procedure fields_b(chip, ram, bank, dbit, empty : natural) is
		begin
			set_fields(sb, chip, ram, bank, dbit, empty);
			status_b <= sb;
		end fields_b;

		procedure fields_c(chip, ram, bank, dbit, empty : natural) is
		begin
			set_fields(sc, chip, ram, bank, dbit, empty);
			status_c <= sc;
		end fields_c;

		procedure bit_a(i : natural; v : std_logic) is
		begin
			sa(i) := v;
			status_a <= sa;
		end bit_a;

		procedure bit_b(i : natural; v : std_logic) is
		begin
			sb(i) := v;
			status_b <= sb;
		end bit_b;

		procedure bit_c(i : natural; v : std_logic) is
		begin
			sc(i) := v;
			status_c <= sc;
		end bit_c;

		procedure fields_d(chip, ram, bank, dbit, empty : natural) is
		begin
			set_fields(sd, chip, ram, bank, dbit, empty);
			status_d <= sd;
		end fields_d;

		procedure bit_d(i : natural; v : std_logic) is
		begin
			sd(i) := v;
			status_d <= sd;
		end bit_d;

		procedure chk(dut : string; config, c : fault_vec; edges, highs, n : natural) is
		begin
			assert config = c
				report cname.all & ": " & dut & " CONFIG " & hex(config) & ", expected " & hex(c)
				severity error;
			assert edges = n
				report cname.all & ": " & dut & " saw " & integer'image(edges) & " STATUS_SET edges, expected "
				       & integer'image(n)
				severity error;
			assert highs = n
				report cname.all & ": " & dut & " STATUS_SET was '1' for " & integer'image(highs)
				       & " clocks, expected " & integer'image(n) & " (one per edge)"
				severity error;
		end chk;

		procedure chk_a(c : fault_vec; n : natural) is
		begin
			wait until falling_edge(clk);
			chk("dut_a", config_a, c, edges_a, highs_a, n);
			wait until rising_edge(clk);
		end chk_a;

		procedure chk_b(c : fault_vec; n : natural) is
		begin
			wait until falling_edge(clk);
			chk("dut_b", config_b, c, edges_b, highs_b, n);
			wait until rising_edge(clk);
		end chk_b;

		procedure chk_c(c : fault_vec; n : natural) is
		begin
			wait until falling_edge(clk);
			chk("dut_c", config_c, c, edges_c, highs_c, n);
			wait until rising_edge(clk);
		end chk_c;

		procedure chk_d(c : fault_vec; n : natural) is
		begin
			wait until falling_edge(clk);
			chk("dut_d", config_d, c, edges_d, highs_d, n);
			wait until rising_edge(clk);
		end chk_d;

		procedure fields_e(chip, ram, bank, dbit, empty : natural) is
		begin
			set_fields(se, chip, ram, bank, dbit, empty);
			status_e <= se;
		end fields_e;

		procedure bit_e(i : natural; v : std_logic) is
		begin
			se(i) := v;
			status_e <= se;
		end bit_e;

		-- dut_e's CONFIG = c, and AUDIO_MUTE is c's B_AUDIO_MUTE bit
		procedure chk_e(c : fault_vec; n : natural) is
		begin
			wait until falling_edge(clk);
			chk("dut_e", config_e, c, edges_e, highs_e, n);
			assert mute_e = c(8 * F_FLAGS1 + B_AUDIO_MUTE)
				report cname.all & ": dut_e AUDIO_MUTE " & std_logic'image(mute_e) & ", expected "
				       & std_logic'image(c(8 * F_FLAGS1 + B_AUDIO_MUTE))
				severity error;
			wait until rising_edge(clk);
		end chk_e;

		-- a reset of dut_e: ARESET '1' for 3 clocks
		procedure reset_e is
		begin
			areset_e <= '1';
			clocks(3);
			areset_e <= '0';
		end reset_e;

		-- the pair: dut_f's CONFIG = c, AUDIO_MUTE its bit, ff_f's FILE_FAULTS
		-- = f, and np_f popups so far, the last with INFO = code
		procedure chk_f(c, f : fault_vec; code : natural) is
		begin
			wait until falling_edge(clk);
			assert config_f = c
				report cname.all & ": dut_f CONFIG " & hex(config_f) & ", expected " & hex(c)
				severity error;
			assert mute_f = c(8 * F_FLAGS1 + B_AUDIO_MUTE)
				report cname.all & ": dut_f AUDIO_MUTE " & std_logic'image(mute_f)
				severity error;
			assert file_f = f
				report cname.all & ": ff_f FILE_FAULTS " & hex(file_f) & ", expected " & hex(f)
				severity error;
			assert popups_f = np_f
				report cname.all & ": " & integer'image(popups_f) & " popups so far, expected "
				       & integer'image(np_f) & " (the last INFO " & hex(last_info_f) & ")"
				severity error;
			assert last_info_f = std_logic_vector(to_unsigned(code, 8))
				report cname.all & ": the last popup's INFO " & hex(last_info_f) & ", expected "
				       & hex(std_logic_vector(to_unsigned(code, 8)))
				severity error;
			wait until rising_edge(clk);
		end chk_f;

		-- the 48 bytes of v's file into ff_f, DOWNLOAD already '1': one
		-- clock with WR '1', one without, per byte
		procedure bytes_f(v : fault_vec) is
		begin
			for i in 0 to 47 loop
				data_f <= file_byte(v, i);
				wr_f <= '1';
				clocks(1);
				wr_f <= '0';
				clocks(1);
			end loop;
		end bytes_f;

		-- STATUS_IN as the last edge took it: the fields 0, every other bit
		-- equal to STATUS in that clock
		procedure chk_req(dut : string; req, st : std_logic_vector(127 downto 0)) is
		begin
			assert req(127 downto 116) = x"000" and req(109 downto 107) = "000"
				report cname.all & ": " & dut & " STATUS_IN fields not zeroed: 127:116 " & bin(req(127 downto 116))
				       & ", 109:107 " & bin(req(109 downto 107))
				severity error;
			for i in 0 to 127 loop
				if not is_field(i) then
					assert req(i) = st(i)
						report cname.all & ": " & dut & " STATUS_IN(" & integer'image(i) & ") "
						       & std_logic'image(req(i)) & " /= STATUS(" & integer'image(i) & ") "
						       & std_logic'image(st(i))
						severity error;
				end if;
			end loop;
		end chk_req;

		-- (ram, chip) -> MENU_MASK, once with bank, data bit and empty
		-- reads 0 and once with them all 1s, which the masks don't read
		procedure chk_mask(ram, chip : natural; m : std_logic_vector(2 downto 0)) is
		begin
			for other in 0 to 1 loop
				if other = 0 then
					fields_a(chip, ram, 0, 0, 0);
				else
					fields_a(chip, ram, 7, 7, 3);
				end if;
				wait until falling_edge(clk);
				assert mask_a = m
					report cname.all & ": ram " & integer'image(ram) & ", chip " & integer'image(chip)
					       & ", other fields " & integer'image(other) & ": MENU_MASK " & bin(mask_a)
					       & ", expected " & bin(m)
					severity error;
				wait until rising_edge(clk);
			end loop;
		end chk_mask;

	begin
		clocks(2);

		---------------------------------------------------------------
		start_case("masks");
		chk_mask(0, 0, "000");
		chk_mask(1, 0, "111");
		chk_mask(2, 0, "111");
		chk_mask(3, 0, "101");
		chk_mask(0, 3, "100");
		chk_mask(0, 4, "110");
		chk_mask(0, 7, "110");
		chk_mask(0, 8, "100");
		chk_mask(0, 21, "100");
		chk_mask(0, 23, "100");
		chk_mask(0, 24, "100");       -- ANTIC not there (the scout's part 1)
		chk_mask(0, 25, "100");       -- GTIA not there
		chk_mask(0, 26, "000");       -- spare
		-- (addition) every (ram, chip) pair against the three rules; F's
		-- chip slot is "not None" as fault_inject reads it, codes 1-25 (FR10)
		for ram in 0 to 3 loop
			for chip in 0 to 31 loop
				if ram /= 0 then want_d := '1'; else want_d := '0'; end if;
				if ram = 1 or ram = 2 or (chip >= 4 and chip <= 7) then want_e := '1'; else want_e := '0'; end if;
				if ram /= 0 or (chip >= 1 and chip <= 25) then want_f := '1'; else want_f := '0'; end if;
				chk_mask(ram, chip, want_f & want_e & want_d);
			end loop;
		end loop;
		fields_a(0, 0, 0, 0, 0);
		chk_a(NO_FAULTS, 0);

		---------------------------------------------------------------
		start_case("no_latch_before_load");
		-- (addition) fields zero before bit 0 has risen, longer than SETTLE:
		-- still no fault_ok (the count runs only in state 2)
		fields_a(0, 0, 0, 0, 0);
		clocks(2 * SETTLE);
		fields_a(21, 1, 2, 4, 3);
		areset_a <= '1';
		clocks(3);
		areset_a <= '0';
		chk_a(NO_FAULTS, 0);

		---------------------------------------------------------------
		start_case("saved_fault_cleared_at_load");
		fields_a(21, 1, 2, 4, 3);
		bit_a(2, '1');
		bit_a(110, '1');
		bit_a(0, '1');
		clocks(10);
		chk_a(NO_FAULTS, 0);
		bit_a(0, '0');
		clocks(3);
		chk_a(NO_FAULTS, 1);
		assert req_a(110) = '1' and req_a(2) = '1' and req_a(0) = '0'
			report cname.all & ": STATUS_IN(110), (2), (0) = " & std_logic'image(req_a(110)) & ", "
			       & std_logic'image(req_a(2)) & ", " & std_logic'image(req_a(0)) & ", expected '1', '1', '0'"
			severity error;
		chk_req("dut_a", req_a, req_st_a);
		assert req_st_a = sa
			report cname.all & ": the STATUS at the edge " & hex(req_st_a) & " /= the testbench's " & hex(sa)
			severity error;
		clocks(10);
		chk_a(NO_FAULTS, 1);   -- still exactly one
		areset_a <= '1';     -- the fields are still in STATUS
		clocks(3);
		areset_a <= '0';
		chk_a(NO_FAULTS, 1);
		fields_a(0, 0, 0, 0, 0);   -- the HPS's write-back
		clocks(2);
		areset_a <= '1';
		clocks(3);
		areset_a <= '0';
		chk_a(NO_FAULTS, 1);
		clocks(SETTLE);            -- (FR9) the settle time after the write-back

		---------------------------------------------------------------
		start_case("latch_only_while_areset");
		assert make_config(21, 1, 2, 4, 3) = x"AAA6"
			report cname.all & ": make_config(21, 1, 2, 4, 3) = " & hex(make_config(21, 1, 2, 4, 3))
			severity error;
		fields_a(21, 1, 2, 4, 3);
		clocks(10);
		chk_a(NO_FAULTS, 1);
		areset_a <= '1';
		clocks(3);
		areset_a <= '0';
		chk_a(menu_to_wide(x"AAA6"), 1);
		fields_a(0, 0, 0, 0, 0);
		clocks(10);
		chk_a(menu_to_wide(x"AAA6"), 1);
		areset_a <= '1';
		clocks(3);
		areset_a <= '0';
		chk_a(NO_FAULTS, 1);

		---------------------------------------------------------------
		start_case("clear_once");
		bit_a(0, '1');   -- the OSD's Reset (Detach All)
		clocks(10);
		bit_a(0, '0');
		clocks(10);
		chk_a(NO_FAULTS, 1);
		-- (addition) fault_ok stays '1': a Reset (Detach All) with a fault
		-- picked, ARESET high while bit 0 is, keeps the fault; STATUS(0)
		-- at '1' as it latches adds nothing to the vector
		fields_a(21, 1, 2, 4, 3);
		areset_a <= '1';
		bit_a(0, '1');
		clocks(10);
		areset_a <= '0';
		chk_a(menu_to_wide(x"AAA6"), 1);
		bit_a(0, '0');
		clocks(10);
		chk_a(menu_to_wide(x"AAA6"), 1);

		---------------------------------------------------------------
		start_case("no_saved_fault");
		assert make_config(8, 0, 0, 0, 2) = x"4004"
			report cname.all & ": make_config(8, 0, 0, 0, 2) = " & hex(make_config(8, 0, 0, 0, 2))
			severity error;
		-- fields zero; (addition) the other bits from 1 to 115 an irregular
		-- pattern, which STATUS_IN must pass bit for bit
		for i in 1 to 115 loop
			if not is_field(i) and (i * 37) mod 11 < 5 then
				sb(i) := '1';
			end if;
		end loop;
		status_b <= sb;
		clocks(2);
		chk_b(NO_FAULTS, 0);
		bit_b(0, '1');
		clocks(10);
		chk_b(NO_FAULTS, 0);
		bit_b(0, '0');
		clocks(3);
		chk_b(NO_FAULTS, 1);
		chk_req("dut_b", req_b, req_st_b);
		assert req_b = sb
			report cname.all & ": STATUS_IN at the edge " & hex(req_b) & " /= STATUS " & hex(sb)
			severity error;
		clocks(SETTLE);            -- (FR9) the settle time
		fields_b(8, 0, 0, 0, 2);
		areset_b <= '1';
		clocks(3);
		areset_b <= '0';
		chk_b(menu_to_wide(x"4004"), 1);

		---------------------------------------------------------------
		-- (addition) Main_MiSTer's user_io_init: "send a reset" sets bit 0
		-- with the fields still zero, the saved settings follow with bit 0
		-- still '1', then bit 0 falls; ARESET is high throughout (the core
		-- load's reset). Nothing may latch, before or after the clear.
		-- The saved settings are all 1s, so STATUS_IN must zero each field
		-- bit and pass each other bit's '1'.
		start_case("hps_send_order");
		areset_c <= '1';
		bit_c(0, '1');             -- "send a reset": the fields still zero
		clocks(10);
		chk_c(NO_FAULTS, 0);
		for i in 1 to 127 loop     -- the saved settings: every bit '1'
			sc(i) := '1';
		end loop;
		status_c <= sc;
		clocks(10);
		chk_c(NO_FAULTS, 0);
		bit_c(0, '0');
		clocks(3);
		chk_c(NO_FAULTS, 1);
		chk_req("dut_c", req_c, req_st_c);
		assert req_st_c = sc
			report cname.all & ": the STATUS at the edge " & hex(req_st_c) & " /= the testbench's " & hex(sc)
			severity error;
		clocks(10);
		chk_c(NO_FAULTS, 1);
		areset_c <= '0';

		---------------------------------------------------------------
		-- (addition) dut_c, continued (FR9): one slot bit still '1' (each
		-- of 127:121 in turn) keeps fault_ok '0' however long it stays;
		-- the other fields, all 1s here, play no part
		start_case("fault_ok_waits_for_the_slots");
		for i in 121 to 127 loop
			fields_c(0, 0, 7, 7, 3);
			bit_c(i, '1');
			clocks(SETTLE + 2);
			areset_c <= '1';
			clocks(3);
			areset_c <= '0';
			chk_c(NO_FAULTS, 1);
		end loop;
		-- the slots zero and the other fields left at 1s: fault_ok after
		-- SETTLE clocks, and the latch takes the fields as they are
		fields_c(0, 0, 7, 7, 3);
		clocks(SETTLE);
		areset_c <= '1';
		clocks(3);
		areset_c <= '0';
		-- (with both slots None only "Empty reads" shows in the vector)
		assert menu_to_wide(make_config(0, 0, 7, 7, 3)) = with_byte(NO_FAULTS, F_EMPTY, 3)
			report cname.all & ": menu_to_wide(make_config(0, 0, 7, 7, 3)) = "
			       & hex(menu_to_wide(make_config(0, 0, 7, 7, 3)))
			severity error;
		chk_c(menu_to_wide(make_config(0, 0, 7, 7, 3)), 1);
		fields_c(21, 1, 2, 4, 3);  -- a pick after the load latches at the next reset
		clocks(5);
		chk_c(menu_to_wide(make_config(0, 0, 7, 7, 3)), 1);
		areset_c <= '1';
		clocks(3);
		areset_c <= '0';
		chk_c(menu_to_wide(x"AAA6"), 1);

		---------------------------------------------------------------
		-- (addition) dut_c, continued: each of the 15 field bits reaches
		-- the latch, and in its own place. A bank bit or a data bit alone
		-- gives an all-zero vector (no slot uses it), so those six are
		-- set on top of "RAM bit stuck at 0" (ruling PB3): every bit then
		-- changes the vector, and the vector is menu_to_wide of the same
		-- 16 bits.
		start_case("latch_each_bit");
		for i in 0 to 127 loop
			if is_field(i) then
				if (i >= 118 and i <= 120) or (i >= 107 and i <= 109) then
					base := make_config(0, RAM_STUCK0, 0, 0, 0);
					fields_c(0, RAM_STUCK0, 0, 0, 0);
				else
					base := x"0000";
					fields_c(0, 0, 0, 0, 0);
				end if;
				areset_c <= '1';
				clocks(3);
				areset_c <= '0';
				chk_c(menu_to_wide(base), 1);
				assert menu_to_wide(base or config_bit(i)) /= menu_to_wide(base)
					report cname.all & ": STATUS(" & integer'image(i) & ") doesn't change the vector: "
					       & hex(menu_to_wide(base))
					severity error;
				bit_c(i, '1');
				areset_c <= '1';
				clocks(3);
				areset_c <= '0';
				chk_c(menu_to_wide(base or config_bit(i)), 1);
			end if;
		end loop;

		---------------------------------------------------------------
		-- (FR9) dut_d: Main_MiSTer with an MGL <option>. mgl_apply_options
		-- sends the status between FileLoadConfig and the config send,
		-- with bit 0 = 0 and word 1 first: bit 0 falls while words 2-8
		-- still hold the "send a reset" zeros, and the saved slot fields
		-- arrive a few clocks later. atari800_init's REG_RESET pulse can
		-- come at once. Nothing may latch until the slots have read zero
		-- for SETTLE clocks in a row.
		start_case("mgl_stale_fall");
		bit_d(0, '1');             -- "send a reset": the fields zero
		clocks(2 * SETTLE);        -- longer than SETTLE: state 1 doesn't count
		chk_d(NO_FAULTS, 0);
		bit_d(0, '0');             -- the option's send, word 1: bit 0 falls
		clocks(3);
		fields_d(21, 1, 2, 4, 3);  -- words 7-8: the saved fields
		chk_d(NO_FAULTS, 1);
		areset_d <= '1';           -- the REG_RESET pulse
		clocks(3);
		areset_d <= '0';
		chk_d(NO_FAULTS, 1);
		bit_d(0, '1');             -- the config send ([0]=1), then [0]=0
		clocks(10);
		bit_d(0, '0');
		clocks(3);
		chk_d(NO_FAULTS, 1);
		-- the write-back, then a pick one clock short of the settle time
		fields_d(0, 0, 0, 0, 0);
		clocks(SETTLE - 1);
		fields_d(21, 1, 2, 4, 3);
		areset_d <= '1';
		clocks(3);
		areset_d <= '0';
		chk_d(NO_FAULTS, 1);
		-- zero again; a slot bit for one clock restarts the count, so
		-- SETTLE - 1 clocks on each side of it are not enough
		fields_d(0, 0, 0, 0, 0);
		clocks(SETTLE - 1);
		bit_d(127, '1');
		clocks(1);
		bit_d(127, '0');
		clocks(SETTLE - 1);
		fields_d(21, 1, 2, 4, 3);
		areset_d <= '1';
		clocks(3);
		areset_d <= '0';
		chk_d(NO_FAULTS, 1);
		-- zero for SETTLE clocks: fault_ok, and a pick latches
		fields_d(0, 0, 0, 0, 0);
		clocks(SETTLE);
		fields_d(21, 1, 2, 4, 3);
		areset_d <= '1';
		clocks(3);
		areset_d <= '0';
		chk_d(menu_to_wide(x"AAA6"), 1);

		---------------------------------------------------------------
		-- dut_e (Part B's Task 3; ruling PB8). The file's faults are
		-- latched whether or not fault_ok is up: the clear at core load is
		-- for the menu's picks only. STATUS(0) has never risen here.
		start_case("file_needs_no_fault_ok");
		chk_e(NO_FAULTS, 0);
		file_e <= REF_VEC;
		clocks(5);
		chk_e(NO_FAULTS, 0);       -- (addition) not before a reset
		reset_e;
		chk_e(REF_VEC, 0);
		-- (addition) a menu pick is still held back, however long it has
		-- been there: the file alone
		fields_e(18, 2, 3, 1, 3);
		clocks(2 * SETTLE);
		reset_e;
		chk_e(REF_VEC, 0);
		fields_e(0, 0, 0, 0, 0);
		-- (the review's) N13 doesn't wait for fault_ok either: a 130XE
		-- setup's core load, with a remembered file and with none
		xe_e <= '1';
		reset_e;
		chk_e(with_byte(REF_VEC, F_EMPTY, 3), 0);
		file_e <= NO_FAULTS;
		reset_e;
		chk_e(with_byte(NO_FAULTS, F_EMPTY, 3), 0);
		xe_e <= '0';
		file_e <= REF_VEC;
		reset_e;
		chk_e(REF_VEC, 0);

		---------------------------------------------------------------
		-- the menu's picks join the file's faults (PB19). The menu: VCOUNT
		-- stuck at 0, RAM D1 stuck at 1 in bank 3, empty reads random.
		-- The file has a RAM stuck group, so the menu's is ignored (PB20);
		-- the file is loaded, so the menu's "Empty reads" is too (PB21).
		start_case("file_and_menu");
		bit_e(0, '1');
		clocks(10);
		bit_e(0, '0');
		clocks(SETTLE + 4);
		fields_e(18, 2, 3, 1, 3);
		menu_e := menu_to_wide(make_config(18, 2, 3, 1, 3));
		assert menu_e = with_byte(with_byte(with_byte(with_byte(NO_FAULTS,
		                F_VCOUNT, 1), F_RAM_STUCK_AT, 4), F_RAM_STUCK1, 2), F_EMPTY, 3)
			report cname.all & ": menu_to_wide(make_config(18, 2, 3, 1, 3)) = " & hex(menu_e)
			severity error;
		assert merge_faults(REF_VEC, menu_e) = with_byte(REF_VEC, F_VCOUNT, 1)
			report cname.all & ": merge_faults(the reference, the menu) = " & hex(merge_faults(REF_VEC, menu_e))
			severity error;
		-- (the pair tells merge_faults(file, menu) from (menu, file))
		assert merge_faults(menu_e, REF_VEC) /= merge_faults(REF_VEC, menu_e)
			report cname.all & ": merge_faults gives the same either way round"
			severity error;
		reset_e;
		chk_e(merge_faults(REF_VEC, menu_e), 1);
		-- (the review's) a union of flags: the menu's "POKEY out" beside
		-- the file's "GTIA not there" and "PIA out" in F_FLAGS0
		fields_e(CHIP_POKEY_OUT, 0, 0, 0, 0);
		reset_e;
		assert with_byte(REF_VEC, F_FLAGS0, 16#91#) /= REF_VEC
		       and menu_to_wide(make_config(CHIP_POKEY_OUT, 0, 0, 0, 0)) = with_byte(NO_FAULTS, F_FLAGS0, 16#01#)
			report cname.all & ": POKEY out is not F_FLAGS0 bit 0 alone"
			severity error;
		chk_e(with_byte(REF_VEC, F_FLAGS0, 16#91#), 1);
		fields_e(18, 2, 3, 1, 3);
		reset_e;
		chk_e(merge_faults(REF_VEC, menu_e), 1);

		---------------------------------------------------------------
		start_case("file_only_while_areset");
		file_e <= NO_FAULTS;
		clocks(10);
		chk_e(with_byte(REF_VEC, F_VCOUNT, 1), 1);
		reset_e;
		chk_e(menu_e, 1);          -- the menu alone: its RAM group and its "Empty reads" count again

		---------------------------------------------------------------
		-- fault_file gives 0 while a file is loading: a reset in that time
		-- takes no file, and the loaded file waits for the next reset
		start_case("reset_mid_download");
		fields_e(0, 0, 0, 0, 0);
		reset_e;
		chk_e(NO_FAULTS, 1);
		file_e <= REF_VEC;
		clocks(10);
		chk_e(NO_FAULTS, 1);
		reset_e;
		chk_e(REF_VEC, 1);

		---------------------------------------------------------------
		-- N13 (ruling PB23): with XE '1' (XL/XE, RAM XL 128K), empty reads
		-- "like hardware" (0) are latched as random (3); nothing else moves
		start_case("xe_like_hw");
		xe_e <= '1';
		clocks(5);
		chk_e(REF_VEC, 1);         -- (addition) XE is read at the reset only
		reset_e;
		chk_e(with_byte(REF_VEC, F_EMPTY, 3), 1);
		assert fbyte(config_e, F_EMPTY) = x"03"
			report cname.all & ": F_EMPTY " & hex(fbyte(config_e, F_EMPTY)) & ", expected $03"
			severity error;
		xe_e <= '0';
		clocks(5);
		chk_e(with_byte(REF_VEC, F_EMPTY, 3), 1);
		reset_e;
		chk_e(REF_VEC, 1);
		-- a file that names its bus model keeps it (the brief's 2;
		-- (addition) 1 and 3)
		xe_e <= '1';
		for e in 1 to 3 loop
			file_e <= with_byte(REF_VEC, F_EMPTY, e);
			reset_e;
			chk_e(with_byte(REF_VEC, F_EMPTY, e), 1);
		end loop;
		-- (addition) the menu alone, a fault picked: "Like hardware" turns
		-- random; "Last bus byte" (1) and "$FF" (2) stay as picked
		file_e <= NO_FAULTS;
		fields_e(18, 0, 0, 0, 0);
		reset_e;
		chk_e(with_byte(with_byte(NO_FAULTS, F_VCOUNT, 1), F_EMPTY, 3), 1);
		for e in 1 to 2 loop
			fields_e(18, 0, 0, 0, e);
			reset_e;
			chk_e(with_byte(with_byte(NO_FAULTS, F_VCOUNT, 1), F_EMPTY, e), 1);
		end loop;
		-- (addition) the rule comes after the merge: a loaded file with
		-- F_EMPTY 0 owns the bus model, the menu's "$FF" is ignored (PB21),
		-- and the 0 that is left turns random
		file_e <= REF_VEC;
		reset_e;
		chk_e(with_byte(with_byte(REF_VEC, F_VCOUNT, 1), F_EMPTY, 3), 1);
		xe_e <= '0';
		reset_e;
		chk_e(with_byte(REF_VEC, F_VCOUNT, 1), 1);

		---------------------------------------------------------------
		-- no fault at all on the 130XE: F_EMPTY is 3, and it is still no
		-- fault (fault_inject stays a wire while any_fault is false)
		start_case("xe_no_fault");
		file_e <= NO_FAULTS;
		fields_e(0, 0, 0, 0, 0);
		xe_e <= '1';
		reset_e;
		chk_e(with_byte(NO_FAULTS, F_EMPTY, 3), 1);
		assert not any_fault(config_e)
			report cname.all & ": any_fault(" & hex(config_e) & ") is true"
			severity error;
		xe_e <= '0';
		reset_e;
		chk_e(NO_FAULTS, 1);

		---------------------------------------------------------------
		-- N8: AUDIO_MUTE is the latched vector's B_AUDIO_MUTE, so it turns
		-- on and off at a reset, like every other fault (chk_e holds it to
		-- the expected vector's bit each time)
		start_case("audio_mute");
		file_e <= MUTE_VEC;
		clocks(10);
		chk_e(NO_FAULTS, 1);       -- ARESET '0': not yet
		assert mute_e = '0' report cname.all & ": AUDIO_MUTE before the reset" severity error;
		reset_e;
		chk_e(MUTE_VEC, 1);
		assert mute_e = '1' report cname.all & ": AUDIO_MUTE not '1' after the reset" severity error;
		file_e <= NO_FAULTS;
		clocks(10);
		chk_e(MUTE_VEC, 1);        -- (addition) and on until the next one
		reset_e;
		chk_e(NO_FAULTS, 1);
		assert mute_e = '0' report cname.all & ": AUDIO_MUTE still '1'" severity error;
		-- (addition) it is that bit and no other: every other flag of both
		-- flag bytes without it, then all of them
		file_e <= with_byte(with_byte(NO_FAULTS, F_FLAGS0, 16#FF#), F_FLAGS1, 16#6F#);
		reset_e;
		chk_e(with_byte(with_byte(NO_FAULTS, F_FLAGS0, 16#FF#), F_FLAGS1, 16#6F#), 1);
		assert mute_e = '0' report cname.all & ": AUDIO_MUTE from another flag" severity error;
		file_e <= with_byte(with_byte(NO_FAULTS, F_FLAGS0, 16#FF#), F_FLAGS1, 16#7F#);
		reset_e;
		chk_e(with_byte(with_byte(NO_FAULTS, F_FLAGS0, 16#FF#), F_FLAGS1, 16#7F#), 1);
		assert mute_e = '1' report cname.all & ": AUDIO_MUTE not '1' among the other flags" severity error;
		file_e <= NO_FAULTS;
		reset_e;
		chk_e(NO_FAULTS, 1);

		---------------------------------------------------------------
		-- (addition; Task 2's review) ff_f into dut_f, both on one ARESET:
		-- each popup beside what the latch took. fault_file judges
		-- "ACTIVE" at ARESET's fall; fault_config latches FILE_FAULTS on
		-- each clock ARESET is high. They part in two one-clock corners,
		-- pinned below as they are. active_mon holds the rule that has no
		-- exception: an "ACTIVE" popup comes only with a fault in force.
		start_case("popup_and_latch");
		chk_f(NO_FAULTS, NO_FAULTS, 0);
		-- a file loaded while the Atari runs: "loaded" (1); nothing is in
		-- force yet
		download_f <= '1';
		clocks(1);
		bytes_f(REF_VEC);
		download_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(NO_FAULTS, REF_VEC, 1);
		-- the reset takes it, and its end says so: "ACTIVE" (4)
		areset_f <= '1';
		clocks(3);
		areset_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(REF_VEC, REF_VEC, 4);
		-- a second file, the audio mute alone, no reset: the first one is
		-- still in force
		download_f <= '1';
		clocks(1);
		bytes_f(MUTE_VEC);
		download_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(REF_VEC, MUTE_VEC, 1);
		-- corner 1: a download starts in the reset's last clock. The latch
		-- has the file as it stood, the mute; fault_file's valid is '0' by
		-- ARESET's fall, so no "ACTIVE" popup comes: the one case of a
		-- file in force without it.
		areset_f <= '1';
		clocks(2);
		download_f <= '1';
		clocks(1);                 -- this clock sees DOWNLOAD's rise, ARESET still '1'
		areset_f <= '0';
		clocks(3);                 -- and the next ARESET's fall
		chk_f(MUTE_VEC, NO_FAULTS, 1);   -- no new popup; the last is still the load's
		-- that download is none.flt: "no faults" (3) at its end, while the
		-- mute stays in force until the next reset
		bytes_f(NO_FAULTS);
		download_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(MUTE_VEC, NO_FAULTS, 3);
		-- corner 2: a download ends in the reset's last clock. The reset
		-- ran with the file still loading, so the latch has 0. The two
		-- popups, the load's and the reset's, are back to back: one edge
		-- for hps_io, the load's "loaded" (1), not "ACTIVE".
		areset_f <= '1';
		download_f <= '1';
		clocks(1);
		bytes_f(REF_VEC);
		chk_f(NO_FAULTS, NO_FAULTS, 3);
		download_f <= '0';
		clocks(1);                 -- this clock sees DOWNLOAD's fall, ARESET still '1'
		areset_f <= '0';
		clocks(3);                 -- and the next ARESET's fall
		np_f := np_f + 1;
		chk_f(NO_FAULTS, REF_VEC, 1);
		-- the next reset takes the file: "ACTIVE"
		areset_f <= '1';
		clocks(3);
		areset_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(REF_VEC, REF_VEC, 4);
		-- a wrong file (one byte): "REFUSED" (2); the old file stays in
		-- force until the reset, which takes nothing and says "REFUSED"
		download_f <= '1';
		clocks(1);
		data_f <= x"00";
		wr_f <= '1';
		clocks(1);
		wr_f <= '0';
		download_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(REF_VEC, NO_FAULTS, 2);
		areset_f <= '1';
		clocks(3);
		areset_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(NO_FAULTS, NO_FAULTS, 2);
		-- none.flt: "no faults" (3) at its load, and a reset with nothing
		-- in force says nothing
		download_f <= '1';
		clocks(1);
		bytes_f(NO_FAULTS);
		download_f <= '0';
		clocks(2);
		np_f := np_f + 1;
		chk_f(NO_FAULTS, NO_FAULTS, 3);
		areset_f <= '1';
		clocks(3);
		areset_f <= '0';
		clocks(2);
		chk_f(NO_FAULTS, NO_FAULTS, 3);

		---------------------------------------------------------------
		report "tb_fault_config: PASS";
		running <= false;
		wait;
	end process;

end sim;
