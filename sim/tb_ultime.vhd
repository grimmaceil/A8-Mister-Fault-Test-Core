---------------------------------------------------------------------------
-- tb_ultime.vhd: what the clock chip (ultime.vhdl, the DS1305 at $D3E2)
-- holds for an Incognito's BIOS at core load, read as the BIOS reads it,
-- bit by bit through the register's three lines:
--   the 16 settings bytes at $20-$2F (a valid set, or the BIOS stops in
--   its set-up menu), a clock that is a date before the MiSTer sends one,
--   a Sunday, which the MiSTer sends as weekday 0, stored as 7,
--   and settings the BIOS writes, kept through a reset (F9 and F10 are the same line here).
-- A full run ends with "tb_ultime: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_ultime is
end tb_ultime;

architecture sim of tb_ultime is
	signal clk     : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';
	signal din, dout : std_logic_vector(7 downto 0) := x"00";
	signal wr      : std_logic := '0';
	signal rtc     : std_logic_vector(64 downto 0) := (others => '0');
begin
	dut : entity work.DS1305Redux
	port map (clk => clk, reset_n => reset_n, data_in => din, wr_en => wr, data_out => dout, rtc_in => rtc, clk_conf => "000");

	process
	begin
		while running loop
			clk <= '0'; wait for 5 ns;
			clk <= '1'; wait for 5 ns;
		end loop;
		wait;
	end process;

	process
		type bytes is array (natural range <>) of std_logic_vector(7 downto 0);
		constant SETTINGS : bytes(0 to 15) := (x"10", x"52", x"08", x"03", x"00", x"20", x"1F", x"02", x"40", x"7F", x"00", x"00", x"00", x"00", x"00", x"17");
		constant DATE     : bytes(0 to 6) := (x"00", x"00", x"00", x"05", x"01", x"01", x"27");   -- s m h weekday day month year
		variable v, sum : std_logic_vector(7 downto 0);

		procedure lines(ce, sck, sdi : std_logic) is            -- one write of $D3E2
		begin
			wait until rising_edge(clk);
			din <= "00000" & sdi & sck & ce; wr <= '1';
			wait until rising_edge(clk);
			wr <= '0';
			wait until rising_edge(clk);
			wait until rising_edge(clk);
		end lines;

		procedure get(a : natural) is                            -- one byte, as a read transfer: address, then 8 bits out
			constant av : std_logic_vector(7 downto 0) := std_logic_vector(to_unsigned(a, 8));   -- bit 7 = 0: read
		begin
			lines('0', '0', '0');
			lines('1', '0', '0');
			for b in 7 downto 0 loop
				lines('1', '1', av(b));
				lines('1', '0', av(b));
			end loop;
			for b in 7 downto 0 loop
				lines('1', '1', '0');
				v(b) := dout(3);
				lines('1', '0', '0');
			end loop;
			lines('0', '0', '0');
		end get;

		procedure put(a : natural; w : std_logic_vector(7 downto 0)) is   -- one byte written, as the BIOS's menu saves
			constant av : std_logic_vector(7 downto 0) := std_logic_vector(to_unsigned(128 + a, 8));   -- bit 7 = 1: write
		begin
			lines('0', '0', '0');
			lines('1', '0', '0');
			for b in 7 downto 0 loop lines('1', '1', av(b)); lines('1', '0', av(b)); end loop;
			for b in 7 downto 0 loop lines('1', '1', w(b)); lines('1', '0', w(b)); end loop;
			lines('0', '0', '0');
		end put;

		procedure want(a : natural; w : std_logic_vector(7 downto 0); what : string) is
		begin
			get(a);
			assert v = w report what & ", register " & natural'image(a) & ": " & natural'image(to_integer(unsigned(v))) &
				", wanted " & natural'image(to_integer(unsigned(w))) severity error;
		end want;
	begin
		for n in 1 to 4 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		for n in SETTINGS'range loop want(16#20# + n, SETTINGS(n), "settings at core load"); end loop;
		sum := x"AA";                                            -- the BIOS's own check
		for n in 0 to 14 loop get(16#20# + n); sum := std_logic_vector(unsigned(sum) + unsigned(v)); end loop;
		want(16#2F#, sum, "the settings' sum");
		for n in DATE'range loop want(n, DATE(n), "the clock at core load"); end loop;
		-- the MiSTer's time: Sunday 27 December 2026, 18:30:15, weekday 0
		rtc <= '1' & x"00" & x"00" & x"26" & x"12" & x"27" & x"18" & x"30" & x"15";
		for n in 1 to 4 loop wait until rising_edge(clk); end loop;
		want(3, x"07", "Sunday");
		want(4, x"27", "Sunday's date");
		want(0, x"15", "Sunday's seconds");
		rtc <= '0' & x"00" & x"03" & x"26" & x"12" & x"30" & x"18" & x"30" & x"15";   -- a Wednesday stays 3
		for n in 1 to 4 loop wait until rising_edge(clk); end loop;
		want(3, x"03", "Wednesday");
		put(16#20#, x"00"); put(16#2F#, x"07");                  -- Axlon off, saved
		reset_n <= '0';
		for n in 1 to 4 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		want(16#20#, x"00", "a saved setting after a reset");
		want(16#2F#, x"07", "a saved sum after a reset");
		want(16#21#, x"52", "the setting beside it");
		report "tb_ultime: PASS";
		running <= false;
		wait;
	end process;
end sim;
