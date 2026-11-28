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
--                  224-bit fault vector; NO_FAULTS is all zero), n edges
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
	signal config_a     : std_logic_vector(223 downto 0);
	signal status_in_a  : std_logic_vector(127 downto 0);
	signal status_set_a : std_logic;
	signal mask_a       : std_logic_vector(2 downto 0);

	-- dut_b: no_saved_fault
	signal areset_b     : std_logic := '0';
	signal status_b     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_b     : std_logic_vector(223 downto 0);
	signal status_in_b  : std_logic_vector(127 downto 0);
	signal status_set_b : std_logic;
	signal mask_b       : std_logic_vector(2 downto 0);

	-- dut_c: hps_send_order
	signal areset_c     : std_logic := '0';
	signal status_c     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_c     : std_logic_vector(223 downto 0);
	signal status_in_c  : std_logic_vector(127 downto 0);
	signal status_set_c : std_logic;
	signal mask_c       : std_logic_vector(2 downto 0);

	-- dut_d: mgl_stale_fall
	signal areset_d     : std_logic := '0';
	signal status_d     : std_logic_vector(127 downto 0) := (others => '0');
	signal config_d     : std_logic_vector(223 downto 0);
	signal status_in_d  : std_logic_vector(127 downto 0);
	signal status_set_d : std_logic;
	signal mask_d       : std_logic_vector(2 downto 0);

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
		MENU_MASK  => mask_a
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
		MENU_MASK  => mask_b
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
		MENU_MASK  => mask_c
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
		MENU_MASK  => mask_d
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
		end if;
	end process;

	-- STATUS_SET is '0' or '1' on every clock, from power-up on
	set_mon : process
	begin
		wait until falling_edge(clk);
		assert (status_set_a = '0' or status_set_a = '1') and (status_set_b = '0' or status_set_b = '1')
		       and (status_set_c = '0' or status_set_c = '1') and (status_set_d = '0' or status_set_d = '1')
			report "STATUS_SET is not 0 or 1: dut_a " & std_logic'image(status_set_a) & ", dut_b "
			       & std_logic'image(status_set_b) & ", dut_c " & std_logic'image(status_set_c)
			       & ", dut_d " & std_logic'image(status_set_d)
			severity error;
	end process;

	stim : process
		variable cname : line;
		variable sa, sb, sc, sd : std_logic_vector(127 downto 0) := (others => '0');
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
		-- (addition) every (ram, chip) pair against the three rules; F's
		-- chip slot is "not None" as fault_inject reads it, codes 1-23 (FR10)
		for ram in 0 to 3 loop
			for chip in 0 to 31 loop
				if ram /= 0 then want_d := '1'; else want_d := '0'; end if;
				if ram = 1 or ram = 2 or (chip >= 4 and chip <= 7) then want_e := '1'; else want_e := '0'; end if;
				if ram /= 0 or (chip >= 1 and chip <= 23) then want_f := '1'; else want_f := '0'; end if;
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
		report "tb_fault_config: PASS";
		running <= false;
		wait;
	end process;

end sim;
