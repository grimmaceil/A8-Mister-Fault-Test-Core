---------------------------------------------------------------------------
-- tb_sdram_model.vhd: self-checking testbench for sdram_model, the
-- whole-core GHDL bench's SDRAM chip, run on the core's own
-- sdram_statemachine with atari800top's generics (the Atari800_Faults test
-- core).
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- The clocks: one process gives clk_mem (half period 4365 ps, the PLL's
-- 114.545 MHz: rtl/pll/pll_0002.v:36-41), clk_sys (toggling with every
-- second rising edge of clk_mem: 28.636 MHz, zero phase) and sdram_clk
-- (not clk_mem, as Atari800.sv:779-802's altddio_out drives SDRAM_CLK), in
-- the same step.
-- The client drives the controller as atari800top does (through
-- atari800core_simple_sdram): from clk_sys registers, REQUEST '1' for one
-- clock with the address, data, READ_EN or WRITE_EN and the width, then it
-- waits for COMPLETE (sdram_statemachine.vhdl:543-544), sampled at clk_sys
-- rising edges.
-- The image (tb_sdram_model.mem, made-up words): word 0 = $3412, word
-- $400000 = $A55A, 32 words at $380000 = 0..31; FILL = $BEEF.
-- The cases print "<case>: PASS"; a full run ends with
-- "tb_sdram_model: PASS". The first failed check stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_sdram_model is
end tb_sdram_model;

architecture sim of tb_sdram_model is
	constant HALF : time := 4365 ps;

	signal clk_mem, clk_sys, sdram_clk : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';

	signal data_in, data_out : std_logic_vector(31 downto 0) := (others => '0');
	signal address_in : std_logic_vector(24 downto 0) := (others => '0');
	signal read_en, write_en, request, byte_access, word_access, longword_access, refresh : std_logic := '0';
	signal complete, reset_client_n : std_logic;

	signal s_addr : std_logic_vector(12 downto 0);
	signal s_dq : std_logic_vector(15 downto 0);
	signal s_ba : std_logic_vector(1 downto 0);
	signal s_cke, s_cs_n, s_ras_n, s_cas_n, s_we_n, s_ldqm, s_udqm : std_logic;
	signal peek_addr : natural := 0;
	signal peek_data : std_logic_vector(7 downto 0);

	function hex(v : std_logic_vector) return string is
		constant digits : string(1 to 16) := "0123456789ABCDEF";
		variable u : unsigned(v'length - 1 downto 0) := unsigned(to_x01(v));
		variable s : string(1 to (v'length + 3) / 4);
		variable d : natural;
	begin
		for i in s'range loop
			d := to_integer(u(3 downto 0));
			s(s'length + 1 - i) := digits(d + 1);
			u := shift_right(u, 4);
		end loop;
		return s;
	end function;
begin
	clocks : process
		variable k : natural := 0;
		variable sys : std_logic := '0';
	begin
		while running loop
			clk_mem <= '1'; sdram_clk <= '0';
			if k mod 2 = 0 then sys := not sys; clk_sys <= sys; end if;
			wait for HALF;
			clk_mem <= '0'; sdram_clk <= '1';
			wait for HALF;
			k := k + 1;
		end loop;
		wait;
	end process;

	ctrl : entity work.sdram_statemachine
	generic map (ADDRESS_WIDTH => 24, AP_BIT => 10, COLUMN_WIDTH => 9, ROW_WIDTH => 13)
	port map (CLK_SYSTEM => clk_sys, CLK_SDRAM => clk_mem, RESET_N => reset_n,
		READ_EN => read_en, WRITE_EN => write_en, REQUEST => request,
		BYTE_ACCESS => byte_access, WORD_ACCESS => word_access, LONGWORD_ACCESS => longword_access,
		REFRESH => refresh, ADDRESS_IN => address_in, DATA_IN => data_in,
		SDRAM_DQ => s_dq, COMPLETE => complete,
		SDRAM_BA0 => s_ba(0), SDRAM_BA1 => s_ba(1), SDRAM_CKE => s_cke, SDRAM_CS_N => s_cs_n,
		SDRAM_RAS_N => s_ras_n, SDRAM_CAS_N => s_cas_n, SDRAM_WE_N => s_we_n,
		SDRAM_ldqm => s_ldqm, SDRAM_udqm => s_udqm, DATA_OUT => data_out, SDRAM_ADDR => s_addr,
		reset_client_n => reset_client_n);

	chip : entity work.sdram_model
	generic map (MEM_FILE => "sim/core/tb_sdram_model.mem", FILL => 16#BEEF#)
	port map (CLK => sdram_clk, CKE => s_cke, CS_N => s_cs_n, RAS_N => s_ras_n, CAS_N => s_cas_n,
		WE_N => s_we_n, DQML => s_ldqm, DQMH => s_udqm, BA => s_ba, A => s_addr, DQ => s_dq,
		PEEK_ADDR => peek_addr, PEEK_DATA => peek_data);

	stim : process
		variable l : line;
		variable lat_read, lat_write : natural := 0;
		variable n : natural;
		variable v : std_logic_vector(31 downto 0);

		procedure say(s : string) is
			variable ln : line;
		begin
			write(ln, s);
			writeline(output, ln);
		end procedure;

		-- one request as the core makes it; the clocks from REQUEST to COMPLETE
		procedure mem(addr : natural; we : boolean; width : natural; d : std_logic_vector(31 downto 0);
		              q : out std_logic_vector(31 downto 0); clocks : out natural) is
			variable c : natural := 0;
		begin
			wait until rising_edge(clk_sys);
			request <= '1';
			address_in <= std_logic_vector(to_unsigned(addr, 25));
			data_in <= d;
			if we then read_en <= '0'; write_en <= '1'; else read_en <= '1'; write_en <= '0'; end if;
			byte_access <= '0'; word_access <= '0'; longword_access <= '0';
			case width is
			when 8 => byte_access <= '1';
			when 16 => word_access <= '1';
			when others => longword_access <= '1';
			end case;
			wait until rising_edge(clk_sys);
			request <= '0';
			loop
				c := c + 1;
				exit when complete = '1';
				assert c < 100 report "no COMPLETE within 100 clocks" severity failure;
				wait until rising_edge(clk_sys);
			end loop;
			q := data_out;
			clocks := c;
		end procedure;

		procedure rd8(addr : natural; expect : std_logic_vector(7 downto 0); what : string) is
			variable q : std_logic_vector(31 downto 0);
			variable c : natural;
		begin
			mem(addr, false, 8, (others => '0'), q, c);
			lat_read := c;
			assert q(7 downto 0) = expect
				report what & ": byte read of $" & hex(std_logic_vector(to_unsigned(addr, 28))) & " gave $" & hex(q(7 downto 0)) &
				       ", expected $" & hex(expect) severity failure;
		end procedure;

		procedure wr8(addr : natural; d : std_logic_vector(7 downto 0)) is
			variable q : std_logic_vector(31 downto 0);
			variable c : natural;
		begin
			mem(addr, true, 8, x"000000" & d, q, c);
			lat_write := c;
		end procedure;

		procedure far_check(what : string) is
		begin
			rd8(16#7FFFFF#, x"C1", what);
			rd8(16#800000#, x"C2", what);
			rd8(16#1FFFFFF#, x"C3", what);
		end procedure;
	begin
		-- init_ready
		for i in 1 to 16 loop wait until rising_edge(clk_sys); end loop;
		reset_n <= '1';
		n := 0;
		while reset_client_n /= '1' loop
			wait until rising_edge(clk_sys);
			n := n + 1;
			assert n <= 3000 report "init_ready: reset_client_n not '1' within 3000 clk_sys" severity failure;
		end loop;
		say("init_ready: PASS (" & integer'image(n) & " clk_sys)");

		-- backdoor
		rd8(16#000000#, x"12", "backdoor");
		rd8(16#000001#, x"34", "backdoor");
		rd8(16#800000#, x"5A", "backdoor");
		rd8(16#800001#, x"A5", "backdoor");
		for k in 0 to 31 loop
			rd8(16#700000# + 2 * k, std_logic_vector(to_unsigned(k, 8)), "backdoor");
		end loop;
		say("backdoor: PASS");

		-- fill
		rd8(16#123456#, x"EF", "fill");
		rd8(16#123457#, x"BE", "fill");
		say("fill: PASS");

		-- byte_lanes
		wr8(16#000000#, x"11");
		wr8(16#000001#, x"22");
		mem(16#000000#, false, 16, (others => '0'), v, n);
		assert v(15 downto 0) = x"2211" report "byte_lanes: word read gave $" & hex(v(15 downto 0)) severity failure;
		say("byte_lanes: PASS");

		-- far (bank 3, row 8191, column 511 at the top)
		wr8(16#7FFFFF#, x"C1");
		wr8(16#800000#, x"C2");
		wr8(16#1FFFFFF#, x"C3");
		far_check("far");
		say("far: PASS");

		-- longword
		mem(16#000100#, true, 32, x"44332211", v, n);
		rd8(16#100#, x"11", "longword");
		rd8(16#101#, x"22", "longword");
		rd8(16#102#, x"33", "longword");
		rd8(16#103#, x"44", "longword");
		say("longword: PASS");

		-- refresh: 20 REFRESH pulses between requests
		for i in 1 to 20 loop
			wait until rising_edge(clk_sys);
			refresh <= '1';
			wait until rising_edge(clk_sys);
			refresh <= '0';
			for j in 1 to 30 loop wait until rising_edge(clk_sys); end loop;
			far_check("refresh");
		end loop;
		say("refresh: PASS");

		-- peek
		peek_addr <= 16#800001#;
		wait for 1 ns;
		assert peek_data = x"A5" report "peek: $800001 gave $" & hex(peek_data) severity failure;
		peek_addr <= 16#000100#;
		wait for 1 ns;
		assert peek_data = x"11" report "peek: $000100 gave $" & hex(peek_data) severity failure;
		say("peek: PASS");

		-- latency (informative)
		rd8(16#000100#, x"11", "latency");
		wr8(16#000200#, x"5A");
		say("latency read " & integer'image(lat_read) & " write " & integer'image(lat_write));

		say("tb_sdram_model: PASS");
		running <= false;
		wait;
	end process;
end sim;
