---------------------------------------------------------------------------
-- tb_fault_inject.vhd: self-checking testbench for fault_inject, the
-- fault-injection block of the Atari800_Faults test core.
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
--   rd(a, src, d) = v  one clock with CPU_READY '1', CPU_WRITE_N '1',
--                      ADDR a, READ_SOURCE src, DATA_IN d: DATA_OUT = v
--   rd_antic(...)      the same with ANTIC_READY '1', CPU_READY '0'
--   rdx(x, a, src, d) = v  rd with READ_XRAM x for that clock ("01" an
--                      extra bank's byte, "11" the third extra bank's)
--   wr(a, d)           one clock with CPU_READY '1', CPU_WRITE_N '0',
--                      ADDR a, WRITE_DATA d
--   cfg(...)           FAULTS <= menu_to_wide(make_config(...)), then 3 clocks
--   set_faults(v)      FAULTS <= v, then 3 clocks. v is f1(F_A, a) to
--                      f4(F_A, a, .., F_D, d): all zero but those bytes and
--                      F_EMPTY = 2 ($FF), unless F_EMPTY is one of them
--   reset              RESET_N '0' for 2 clocks
--   taps(what)         one clock: each of the seven output taps (ANTIC's and
--                      GTIA's write enables, RDY, PORTB, the colour, the
--                      speaker, SEROUT) equals its input, but those named
--                      in the T_ mask, which the case checks itself
--   antic_wr(a, w)     one CPU write clock with ADDR a and ANTIC_WR_IN w
-- Inputs change just after a rising edge; outputs are checked at the
-- falling edge. The first failed check stops the run (GHDL
-- --assert-level=error); a full run ends with "tb_fault_inject: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_fault_inject is
end tb_fault_inject;

architecture sim of tb_fault_inject is
	constant PERIOD : time := 10 ns;

	signal clk     : std_logic := '0';
	signal running : boolean := true;

	signal RESET_N        : std_logic := '1';
	signal FAULTS         : fault_vec := (others => '0');
	signal ATARI800MODE   : std_logic := '1';
	signal ADDR           : std_logic_vector(15 downto 0) := x"0000";
	signal READ_SOURCE    : std_logic_vector(2 downto 0) := SRC_OTHER;
	signal READ_XRAM      : std_logic_vector(1 downto 0) := "00";
	signal CART_OFFSET    : std_logic_vector(22 downto 0) := (others => '0');
	signal DATA_IN        : std_logic_vector(7 downto 0) := x"00";
	signal DATA_OUT       : std_logic_vector(7 downto 0);
	signal CPU_READY      : std_logic := '0';
	signal ANTIC_READY    : std_logic := '0';
	signal ENABLE_179     : std_logic := '0';
	signal CPU_WRITE_N    : std_logic := '1';
	signal WRITE_DATA     : std_logic_vector(7 downto 0) := x"00";
	signal POKEY_WR_IN    : std_logic := '0';
	signal POKEY_WR_OUT   : std_logic;
	signal POKEY_DATA_OUT : std_logic_vector(7 downto 0);
	signal PIA_RD_IN      : std_logic := '0';
	signal PIA_WR_IN      : std_logic := '0';
	signal PIA_RD_OUT     : std_logic;
	signal PIA_WR_OUT     : std_logic;
	signal PIA_ADDR_OUT   : std_logic_vector(1 downto 0);
	signal ANTIC_WR_IN    : std_logic := '0';
	signal ANTIC_WR_OUT   : std_logic;
	signal GTIA_WR_IN     : std_logic := '0';
	signal GTIA_WR_OUT    : std_logic;
	signal RDY_IN         : std_logic := '1';
	signal RDY_OUT        : std_logic;
	signal PORTB_IN       : std_logic_vector(7 downto 0) := x"FF";
	signal PORTB_OUT      : std_logic_vector(7 downto 0);
	signal PB_STUCK       : std_logic_vector(7 downto 0);
	signal COLOUR_IN      : std_logic_vector(7 downto 0) := x"00";
	signal COLOUR_OUT     : std_logic_vector(7 downto 0);
	signal SPEAKER_IN     : std_logic := '0';
	signal SPEAKER_OUT    : std_logic;
	signal SEROUT_IN      : std_logic := '1';
	signal SEROUT_OUT     : std_logic;
	signal KBD_SCAN       : std_logic_vector(5 downto 0) := "000000";
	signal KBD_IN         : std_logic_vector(1 downto 0) := "11";
	signal KBD_OUT        : std_logic_vector(1 downto 0);
	signal STICK_IN       : std_logic_vector(7 downto 0) := x"FF";
	signal STICK_OUT      : std_logic_vector(7 downto 0);
	signal CONSOL_IN      : std_logic_vector(3 downto 0) := "1000";
	signal CONSOL_OUT     : std_logic_vector(3 downto 0);
	signal TRIG_IN        : std_logic_vector(3 downto 0) := x"F";
	signal TRIG_OUT       : std_logic_vector(3 downto 0);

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

	-- the identity checks' "hot" addresses: the chip slot's I/O pages, and
	-- the low nibbles its faults key on
	type page_list is array (natural range <>) of std_logic_vector(7 downto 0);
	type nib_list is array (natural range <>) of std_logic_vector(3 downto 0);
	constant HOT_PAGE : page_list(0 to 3) := (x"D0", x"D2", x"D3", x"D4");
	constant HOT_NIB  : nib_list(0 to 7) := (x"0", x"1", x"2", x"3", x"A", x"B", x"E", x"F");

	-- the OS ROM ranges of codes 4-7 (and 1-3 from $D800): first and last address
	type addr_list is array (natural range <>) of std_logic_vector(15 downto 0);
	constant OS_FIRST : addr_list(0 to 3) := (x"C000", x"D800", x"E000", x"F000");
	constant OS_LAST  : addr_list(0 to 3) := (x"CFFF", x"DFFF", x"EFFF", x"FFFF");

	-- the .flt body's "May set" column, bytes 0 to 39 (masks_kat)
	type nat_list is array (natural range <>) of natural;
	constant MAY_SET : nat_list(0 to 39) := (
		16#FF#, 16#FF#, 16#0F#, 16#FF#, 16#03#, 16#03#, 16#0E#, 16#0F#,   -- flags 0, 1 (v0.9: all eight); PIA sel, late; VCOUNT; empty; OS out, flaky at
		16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#,   -- OS flaky, stuck 0, 1; cart stuck 0, 1; open; cart byte
		16#7F#, 16#FF#, 16#FF#, 16#0F#, 16#3F#, 16#3F#, 16#FF#, 16#FF#,   -- cart byte's top; bus stuck 0, 1; noise; RAM missing, stuck at (v0.6: the extra banks' bits 4, 5), 0, 1
		16#0F#, 16#FF#, 16#FF#, 16#FF#,                                   -- RAM flaky at, flaky, start
		16#FF#, 16#FF#, 16#3F#, 16#BF#, 16#0F#, 16#B7#, 16#07#,           -- v2: sticks held, worn; GTIA in; key; KR2; the MMU (v0.6); worn time
		0, 0, 0, 0, 0);                                                   -- reserved (part 2)

	-- pia_ddr_ff: PIA_RD_OUT = PIA_RD_IN and PIA_WR_OUT = PIA_WR_IN on every clock
	signal pia_pass_chk : boolean := false;

	-- lfsr_bits: the block's LFSR, clock for clock (it starts as LFSR_SEED,
	-- steps once a clock and is never reset)
	signal lfsr_model : std_logic_vector(31 downto 0) := LFSR_SEED;

begin

	dut : entity work.fault_inject
	generic map (CYCLES_PER_SECOND => 4, CYCLES_PER_MS => 2)
	port map (
		CLK            => clk,
		RESET_N        => RESET_N,
		FAULTS         => FAULTS,
		ATARI800MODE   => ATARI800MODE,
		ADDR           => ADDR,
		READ_SOURCE    => READ_SOURCE,
		READ_XRAM      => READ_XRAM,
		CART_OFFSET    => CART_OFFSET,
		DATA_IN        => DATA_IN,
		DATA_OUT       => DATA_OUT,
		CPU_READY      => CPU_READY,
		ANTIC_READY    => ANTIC_READY,
		ENABLE_179     => ENABLE_179,
		CPU_WRITE_N    => CPU_WRITE_N,
		WRITE_DATA     => WRITE_DATA,
		POKEY_WR_IN    => POKEY_WR_IN,
		POKEY_WR_OUT   => POKEY_WR_OUT,
		POKEY_DATA_OUT => POKEY_DATA_OUT,
		PIA_RD_IN      => PIA_RD_IN,
		PIA_WR_IN      => PIA_WR_IN,
		PIA_RD_OUT     => PIA_RD_OUT,
		PIA_WR_OUT     => PIA_WR_OUT,
		PIA_ADDR_OUT   => PIA_ADDR_OUT,
		ANTIC_WR_IN    => ANTIC_WR_IN,
		ANTIC_WR_OUT   => ANTIC_WR_OUT,
		GTIA_WR_IN     => GTIA_WR_IN,
		GTIA_WR_OUT    => GTIA_WR_OUT,
		RDY_IN         => RDY_IN,
		RDY_OUT        => RDY_OUT,
		PORTB_IN       => PORTB_IN,
		PORTB_OUT      => PORTB_OUT,
		PB_STUCK       => PB_STUCK,
		COLOUR_IN      => COLOUR_IN,
		COLOUR_OUT     => COLOUR_OUT,
		SPEAKER_IN     => SPEAKER_IN,
		SPEAKER_OUT    => SPEAKER_OUT,
		SEROUT_IN      => SEROUT_IN,
		SEROUT_OUT     => SEROUT_OUT,
		KBD_SCAN       => KBD_SCAN,
		KBD_IN         => KBD_IN,
		KBD_OUT        => KBD_OUT,
		STICK_IN       => STICK_IN,
		STICK_OUT      => STICK_OUT,
		CONSOL_IN      => CONSOL_IN,
		CONSOL_OUT     => CONSOL_OUT,
		TRIG_IN        => TRIG_IN,
		TRIG_OUT       => TRIG_OUT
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

	lfsr_mod : process(clk)
	begin
		if rising_edge(clk) then
			lfsr_model <= lfsr_next(lfsr_model);
		end if;
	end process;

	pia_pass_mon : process
	begin
		wait until falling_edge(clk);
		if pia_pass_chk then
			assert PIA_RD_OUT = PIA_RD_IN and PIA_WR_OUT = PIA_WR_IN
				report "pia_ddr_ff: PIA_RD_IN " & std_logic'image(PIA_RD_IN) & " gave PIA_RD_OUT "
				       & std_logic'image(PIA_RD_OUT) & ", PIA_WR_IN " & std_logic'image(PIA_WR_IN)
				       & " gave PIA_WR_OUT " & std_logic'image(PIA_WR_OUT)
				severity error;
		end if;
	end process;

	stim : process
		variable cname : line;
		variable s1    : positive := 19771127;
		variable s2    : positive := 800;

		variable r16  : std_logic_vector(15 downto 0);
		variable r8   : std_logic_vector(7 downto 0);
		variable r23  : std_logic_vector(22 downto 0);
		variable r1   : std_logic_vector(0 downto 0);
		variable rsrc : natural;
		variable pick, code, bnk, dbt, emp : natural;
		variable nflip : natural;

		constant Z : fault_vec := (others => '0');
		variable wv, we, wf, wm : fault_vec;   -- a vector, the expected one, a file's, the menu's
		variable bmask : natural;

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure rnd(r : out std_logic_vector) is
			variable x : real;
		begin
			for i in r'range loop
				uniform(s1, s2, x);
				if x < 0.5 then
					r(i) := '0';
				else
					r(i) := '1';
				end if;
			end loop;
		end rnd;

		-- 0 to n-1
		procedure rnd_int(n : positive; r : out natural) is
			variable x : real;
			variable k : natural;
		begin
			uniform(s1, s2, x);
			k := integer(trunc(x * real(n)));
			if k > n - 1 then
				k := n - 1;
			end if;
			r := k;
		end rnd_int;

		-- a random address; half of them in a HOT_PAGE with a HOT_NIB low nibble
		procedure rnd_addr(r : out std_logic_vector(15 downto 0)) is
			variable x : std_logic_vector(15 downto 0);
			variable n : natural;
		begin
			rnd(x);
			rnd_int(2, n);
			if n = 1 then
				rnd_int(4, n);  x(15 downto 8) := HOT_PAGE(n);
				rnd_int(8, n);  x(3 downto 0) := HOT_NIB(n);
			end if;
			r := x;
		end rnd_addr;

		procedure bus_idle is
		begin
			CPU_READY <= '0';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '1';
		end bus_idle;

		-- the seven output taps' inputs at their rest levels
		procedure taps_idle is
		begin
			ANTIC_WR_IN <= '0';
			GTIA_WR_IN <= '0';
			RDY_IN <= '1';
			PORTB_IN <= x"FF";
			COLOUR_IN <= x"00";
			SPEAKER_IN <= '0';
			SEROUT_IN <= '1';
		end taps_idle;

		-- at a falling edge: each of the seven output taps equals its input,
		-- but those with their T_ bit in skip
		constant T_ANTIC_WR : natural := 1;
		constant T_GTIA_WR  : natural := 2;
		constant T_RDY      : natural := 4;
		constant T_PORTB    : natural := 8;
		constant T_COLOUR   : natural := 16;
		constant T_SPEAKER  : natural := 32;
		constant T_SEROUT   : natural := 64;

		procedure taps_equal(what : string; skip : natural) is
			constant s : std_logic_vector(6 downto 0) := std_logic_vector(to_unsigned(skip, 7));
		begin
			assert s(0) = '1' or ANTIC_WR_OUT = ANTIC_WR_IN
				report cname.all & ": " & what & ": ANTIC_WR_IN " & std_logic'image(ANTIC_WR_IN)
				       & " gave ANTIC_WR_OUT " & std_logic'image(ANTIC_WR_OUT) severity error;
			assert s(1) = '1' or GTIA_WR_OUT = GTIA_WR_IN
				report cname.all & ": " & what & ": GTIA_WR_IN " & std_logic'image(GTIA_WR_IN)
				       & " gave GTIA_WR_OUT " & std_logic'image(GTIA_WR_OUT) severity error;
			assert s(2) = '1' or RDY_OUT = RDY_IN
				report cname.all & ": " & what & ": RDY_IN " & std_logic'image(RDY_IN)
				       & " gave RDY_OUT " & std_logic'image(RDY_OUT) severity error;
			assert s(3) = '1' or PORTB_OUT = PORTB_IN
				report cname.all & ": " & what & ": PORTB_IN " & hex(PORTB_IN)
				       & " gave PORTB_OUT " & hex(PORTB_OUT) severity error;
			assert s(4) = '1' or COLOUR_OUT = COLOUR_IN
				report cname.all & ": " & what & ": COLOUR_IN " & hex(COLOUR_IN)
				       & " gave COLOUR_OUT " & hex(COLOUR_OUT) severity error;
			assert s(5) = '1' or SPEAKER_OUT = SPEAKER_IN
				report cname.all & ": " & what & ": SPEAKER_IN " & std_logic'image(SPEAKER_IN)
				       & " gave SPEAKER_OUT " & std_logic'image(SPEAKER_OUT) severity error;
			assert s(6) = '1' or SEROUT_OUT = SEROUT_IN
				report cname.all & ": " & what & ": SEROUT_IN " & std_logic'image(SEROUT_IN)
				       & " gave SEROUT_OUT " & std_logic'image(SEROUT_OUT) severity error;
		end taps_equal;

		-- the input taps' inputs at rest: no key, no console key, no fire, the sticks centred
		procedure inputs_idle is
		begin
			KBD_SCAN <= "000000";
			KBD_IN <= "11";
			STICK_IN <= x"FF";
			CONSOL_IN <= "1000";
			TRIG_IN <= x"F";
		end inputs_idle;

		-- at a falling edge: each input tap's output equals its input
		procedure inputs_equal(what : string) is
		begin
			assert KBD_OUT = KBD_IN and STICK_OUT = STICK_IN and CONSOL_OUT = CONSOL_IN and TRIG_OUT = TRIG_IN
				report cname.all & ": " & what & ": KBD_SCAN " & bin(KBD_SCAN) & ", KBD_IN " & bin(KBD_IN)
				       & " gave " & bin(KBD_OUT) & "; STICK_IN " & hex(STICK_IN) & " gave " & hex(STICK_OUT)
				       & "; CONSOL_IN " & bin(CONSOL_IN) & " gave " & bin(CONSOL_OUT) & "; TRIG_IN " & bin(TRIG_IN)
				       & " gave " & bin(TRIG_OUT)
				severity error;
		end inputs_equal;

		-- n clocks of random inputs, with FAULTS as it stands: every clock,
		-- every output equals its input. A quarter of the clocks have
		-- CART_OFFSET = CART_BYTE. Ends with the bus idle, the older taps'
		-- inputs 0 and the seven output taps' inputs at their rest levels.
		procedure identity_check(n : positive) is
			variable m : natural;
		begin
			for i in 1 to n loop
				rnd_addr(r16);  ADDR <= r16;
				rnd_int(5, rsrc);  READ_SOURCE <= std_logic_vector(to_unsigned(rsrc, 3));
				rnd(r8);   DATA_IN <= r8;
				rnd(r8);   WRITE_DATA <= r8;  READ_XRAM <= r8(1 downto 0) xor r8(3 downto 2);
				rnd_int(4, m);
				if m = 0 then
					CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
				else
					rnd(r23);  CART_OFFSET <= r23;
				end if;
				rnd(r1);   CPU_READY <= r1(0);
				rnd(r1);   ANTIC_READY <= r1(0);
				rnd(r1);   CPU_WRITE_N <= r1(0);
				rnd(r1);   POKEY_WR_IN <= r1(0);
				rnd(r1);   PIA_RD_IN <= r1(0);
				rnd(r1);   PIA_WR_IN <= r1(0);
				rnd(r1);   ATARI800MODE <= r1(0);
				rnd(r1);   ENABLE_179 <= r1(0);
				rnd(r1);   ANTIC_WR_IN <= r1(0);
				rnd(r1);   GTIA_WR_IN <= r1(0);
				rnd(r1);   RDY_IN <= r1(0);
				rnd(r8);   PORTB_IN <= r8;
				rnd(r8);   COLOUR_IN <= r8;
				rnd(r1);   SPEAKER_IN <= r1(0);
				rnd(r1);   SEROUT_IN <= r1(0);
				rnd(r8);   KBD_SCAN <= r8(5 downto 0);  KBD_IN <= r8(7 downto 6);
				rnd(r8);   STICK_IN <= r8;
				rnd(r8);   CONSOL_IN <= r8(3 downto 0);  TRIG_IN <= r8(7 downto 4);
				wait until falling_edge(clk);
				inputs_equal("FAULTS " & hex(FAULTS) & ", clock " & integer'image(i));
				taps_equal("FAULTS " & hex(FAULTS) & ", clock " & integer'image(i) & ", ADDR " & hex(ADDR), 0);
				assert DATA_OUT = DATA_IN
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ", READ_SOURCE " & bin(READ_SOURCE) & ", CART_OFFSET " & hex(CART_OFFSET)
					       & ": DATA_OUT " & hex(DATA_OUT) & " /= DATA_IN " & hex(DATA_IN)
					severity error;
				assert PB_STUCK = x"00"
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i)
					       & ": PB_STUCK " & hex(PB_STUCK) severity error;
				assert POKEY_WR_OUT = POKEY_WR_IN
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i)
					       & ": POKEY_WR_OUT /= POKEY_WR_IN" severity error;
				assert POKEY_DATA_OUT = WRITE_DATA
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ": POKEY_DATA_OUT " & hex(POKEY_DATA_OUT) & " /= WRITE_DATA " & hex(WRITE_DATA)
					severity error;
				assert PIA_RD_OUT = PIA_RD_IN
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i)
					       & ": PIA_RD_OUT /= PIA_RD_IN" severity error;
				assert PIA_WR_OUT = PIA_WR_IN
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i)
					       & ": PIA_WR_OUT /= PIA_WR_IN" severity error;
				assert PIA_ADDR_OUT = ADDR(1 downto 0)
					report cname.all & ": FAULTS " & hex(FAULTS) & ", clock " & integer'image(i) & ", ADDR "
					       & hex(ADDR) & ": PIA_ADDR_OUT " & bin(PIA_ADDR_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
			bus_idle;
			POKEY_WR_IN <= '0';
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '0';
			ENABLE_179 <= '0';
			CART_OFFSET <= (others => '0');
			ATARI800MODE <= '1';
			READ_XRAM <= "00";
			taps_idle;
			inputs_idle;
		end identity_check;

		procedure clocks(n : natural) is
		begin
			for i in 1 to n loop
				wait until rising_edge(clk);
			end loop;
		end clocks;

		procedure cfg(chip, ram, bank, dbit, empty : natural) is
		begin
			FAULTS <= menu_to_wide(make_config(chip, ram, bank, dbit, empty));
			clocks(3);
		end cfg;

		procedure reset is
		begin
			RESET_N <= '0';
			clocks(2);
			RESET_N <= '1';
		end reset;

		-- one read clock; returns DATA_OUT as seen in that clock
		procedure rd_sample(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                    d : std_logic_vector(7 downto 0); antic : boolean;
		                    seen : out std_logic_vector(7 downto 0)) is
		begin
			if antic then
				CPU_READY <= '0';
				ANTIC_READY <= '1';
			else
				CPU_READY <= '1';
				ANTIC_READY <= '0';
			end if;
			CPU_WRITE_N <= '1';
			ADDR <= a;
			READ_SOURCE <= src;
			DATA_IN <= d;
			wait until falling_edge(clk);
			seen := DATA_OUT;
			wait until rising_edge(clk);
			bus_idle;
		end rd_sample;

		procedure rd_check(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                   d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0);
		                   antic : boolean) is
			variable seen : std_logic_vector(7 downto 0);
		begin
			rd_sample(a, src, d, antic, seen);
			if antic then
				assert seen = v
					report cname.all & ": rd_antic(" & hex(a) & ", " & bin(src) & ", " & hex(d) & ") expected "
					       & hex(v) & ", saw " & hex(seen)
					severity error;
			else
				assert seen = v
					report cname.all & ": rd(" & hex(a) & ", " & bin(src) & ", " & hex(d) & ") expected "
					       & hex(v) & ", saw " & hex(seen)
					severity error;
			end if;
		end rd_check;

		procedure rd(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		             d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0)) is
		begin
			rd_check(a, src, d, v, false);
		end rd;

		-- rd with the decoder's extra-bank tag x on that clock; "00" after it
		procedure rdx(x : std_logic_vector(1 downto 0); a : std_logic_vector(15 downto 0);
		              src : std_logic_vector(2 downto 0); d, v : std_logic_vector(7 downto 0)) is
		begin
			READ_XRAM <= x;
			rd_check(a, src, d, v, false);
			READ_XRAM <= "00";
		end rdx;

		procedure rd_antic(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                   d : std_logic_vector(7 downto 0); v : std_logic_vector(7 downto 0)) is
		begin
			rd_check(a, src, d, v, true);
		end rd_antic;

		procedure wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			wait until rising_edge(clk);
			bus_idle;
		end wr;

		-- n reads, 3 clocks apart: each of D0-D7 must read both 0 and 1
		procedure varies(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                 d : std_logic_vector(7 downto 0); n : positive) is
			variable seen  : std_logic_vector(7 downto 0);
			variable ones  : std_logic_vector(7 downto 0) := x"00";
			variable zeros : std_logic_vector(7 downto 0) := x"00";
		begin
			for i in 1 to n loop
				rd_sample(a, src, d, false, seen);
				ones := ones or seen;
				zeros := zeros or not seen;
				clocks(2);
			end loop;
			assert ones = x"FF" and zeros = x"FF"
				report cname.all & ": " & integer'image(n) & " x rd(" & hex(a) & ", " & bin(src) & ", " & hex(d)
				       & "): bits never 1: " & hex(not ones) & ", bits never 0: " & hex(not zeros)
				severity error;
		end varies;

		-- n reads, 3 clocks apart: each must be d or d xor flip; flips counts the second
		procedure flaky_reads(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                      d : std_logic_vector(7 downto 0); n : positive; flip : std_logic_vector(7 downto 0);
		                      flips : out natural) is
			variable seen : std_logic_vector(7 downto 0);
			variable cnt  : natural := 0;
		begin
			for i in 1 to n loop
				rd_sample(a, src, d, false, seen);
				if seen = (d xor flip) then
					cnt := cnt + 1;
				else
					assert seen = d
						report cname.all & ": read " & integer'image(i) & " of " & integer'image(n) & ", rd(" & hex(a)
						       & ", " & bin(src) & ", " & hex(d) & ") expected " & hex(d) & " or " & hex(d xor flip)
						       & ", saw " & hex(seen)
						severity error;
				end if;
				clocks(2);
			end loop;
			flips := cnt;
		end flaky_reads;

		-- one CPU write clock with POKEY_WR_IN '1': POKEY_DATA_OUT = v, POKEY_WR_OUT = wr_v
		procedure pokey_wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0);
		                   v : std_logic_vector(7 downto 0); wr_v : std_logic) is
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			POKEY_WR_IN <= '1';
			wait until falling_edge(clk);
			assert POKEY_DATA_OUT = v and POKEY_WR_OUT = wr_v
				report cname.all & ": a POKEY write of " & hex(d) & " at " & hex(a) & ": expected POKEY_DATA_OUT "
				       & hex(v) & " and POKEY_WR_OUT " & std_logic'image(wr_v) & ", saw " & hex(POKEY_DATA_OUT)
				       & " and " & std_logic'image(POKEY_WR_OUT)
				severity error;
			wait until rising_edge(clk);
			POKEY_WR_IN <= '0';
			bus_idle;
		end pokey_wr;

		-- one CPU write clock with PIA_WR_IN '1' (and PIA_RD_IN '0'); PIA_RD_IN is then as before
		procedure pia_wr(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0)) is
			variable rd_was : std_logic;
		begin
			rd_was := PIA_RD_IN;
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			WRITE_DATA <= d;
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '1';
			wait until rising_edge(clk);
			PIA_WR_IN <= '0';
			PIA_RD_IN <= rd_was;
			bus_idle;
		end pia_wr;

		-- one clock with PIA_RD_IN, PIA_WR_IN as given: PIA_RD_OUT = rd_v, PIA_WR_OUT = wr_v
		procedure pia_en(rd_in, wr_in, rd_v, wr_v : std_logic) is
		begin
			PIA_RD_IN <= rd_in;
			PIA_WR_IN <= wr_in;
			wait until falling_edge(clk);
			assert PIA_RD_OUT = rd_v and PIA_WR_OUT = wr_v
				report cname.all & ": PIA_RD_IN " & std_logic'image(rd_in) & ", PIA_WR_IN " & std_logic'image(wr_in)
				       & ": expected PIA_RD_OUT " & std_logic'image(rd_v) & ", PIA_WR_OUT " & std_logic'image(wr_v)
				       & ", saw " & std_logic'image(PIA_RD_OUT) & ", " & std_logic'image(PIA_WR_OUT)
				severity error;
			wait until rising_edge(clk);
			PIA_RD_IN <= '0';
			PIA_WR_IN <= '0';
		end pia_en;

		-- one clock with ADDR a: PIA_ADDR_OUT = v
		procedure pia_addr(a : std_logic_vector(15 downto 0); v : std_logic_vector(1 downto 0)) is
		begin
			ADDR <= a;
			wait until falling_edge(clk);
			assert PIA_ADDR_OUT = v
				report cname.all & ": ADDR " & hex(a) & ": expected PIA_ADDR_OUT " & bin(v) & ", saw "
				       & bin(PIA_ADDR_OUT)
				severity error;
			wait until rising_edge(clk);
		end pia_addr;

		-- n ENABLE_179 pulses, one clock in four; with chk, PIA_ADDR_OUT = v on every clock
		procedure pulses(n : natural; chk : boolean; v : std_logic_vector(1 downto 0)) is
		begin
			for i in 1 to n loop
				for j in 0 to 3 loop
					if j = 0 then
						ENABLE_179 <= '1';
					else
						ENABLE_179 <= '0';
					end if;
					wait until falling_edge(clk);
					assert not chk or PIA_ADDR_OUT = v
						report cname.all & ": pulse " & integer'image(i) & ", ADDR " & hex(ADDR)
						       & ": expected PIA_ADDR_OUT " & bin(v) & ", saw " & bin(PIA_ADDR_OUT)
						severity error;
					wait until rising_edge(clk);
				end loop;
			end loop;
			ENABLE_179 <= '0';
		end pulses;


		-- the package's functions (no clock): got = want, bit for bit
		procedure vec_is(what : string; got, want : fault_vec) is
		begin
			assert got = want
				report cname.all & ": " & what & " = " & hex(got) & ", expected " & hex(want)
				severity error;
		end vec_is;

		procedure byte_is(what : string; got : std_logic_vector(7 downto 0); want : natural) is
		begin
			assert got = std_logic_vector(to_unsigned(want, 8))
				report cname.all & ": " & what & " = " & hex(got) & ", expected "
				       & hex(std_logic_vector(to_unsigned(want, 8)))
				severity error;
		end byte_is;

		-- menu_to_wide of a chip code alone (RAM None, "Empty reads" 0):
		-- bytes i1 and i2 hold v1 and v2, every other byte $00
		procedure chip_kat(chip, i1, v1, i2, v2 : natural) is
		begin
			vec_is("menu_to_wide(chip " & integer'image(chip) & ")",
			       menu_to_wide(make_config(chip, RAM_NONE, 0, 0, 0)),
			       with_byte(with_byte(Z, i1, v1), i2, v2));
		end chip_kat;

		-- the vector of set_faults(): all zero but F_EMPTY = 2 ($FF) and the bytes given
		constant E : fault_vec := with_byte(Z, F_EMPTY, EMPTY_FF);

		function f1(i1, v1 : natural) return fault_vec is
		begin
			return with_byte(E, i1, v1);
		end f1;

		function f2(i1, v1, i2, v2 : natural) return fault_vec is
		begin
			return with_byte(f1(i1, v1), i2, v2);
		end f2;

		function f3(i1, v1, i2, v2, i3, v3 : natural) return fault_vec is
		begin
			return with_byte(f2(i1, v1, i2, v2), i3, v3);
		end f3;

		function f4(i1, v1, i2, v2, i3, v3, i4, v4 : natural) return fault_vec is
		begin
			return with_byte(f3(i1, v1, i2, v2, i3, v3), i4, v4);
		end f4;

		procedure set_faults(v : fault_vec) is
		begin
			FAULTS <= v;
			clocks(3);
		end set_faults;

		-- one clock with the seven output taps' inputs as they stand: each
		-- output equals its input, but those in skip
		procedure taps(what : string; skip : natural) is
		begin
			wait until falling_edge(clk);
			taps_equal(what, skip);
			wait until rising_edge(clk);
		end taps;

		-- one clock with every output tap's input at each level in turn
		-- (bytes: $00, $FF, $94, $6B): each output equals its input, but
		-- those in skip
		procedure taps_both(what : string; skip : natural) is
		begin
			ANTIC_WR_IN <= '1';  GTIA_WR_IN <= '1';  RDY_IN <= '0';  SPEAKER_IN <= '1';  SEROUT_IN <= '0';
			PORTB_IN <= x"00";  COLOUR_IN <= x"94";
			taps(what, skip);
			ANTIC_WR_IN <= '0';  GTIA_WR_IN <= '0';  RDY_IN <= '1';  SPEAKER_IN <= '0';  SEROUT_IN <= '1';
			PORTB_IN <= x"FF";  COLOUR_IN <= x"6B";
			taps(what, skip);
			PORTB_IN <= x"94";  COLOUR_IN <= x"FF";
			taps(what, skip);
			PORTB_IN <= x"6B";  COLOUR_IN <= x"00";
			taps(what, skip);
			taps_idle;
		end taps_both;

		-- one clock each
		procedure portb(d, v : std_logic_vector(7 downto 0)) is
		begin
			PORTB_IN <= d;
			wait until falling_edge(clk);
			assert PORTB_OUT = v
				report cname.all & ": PORTB_IN " & hex(d) & ": expected PORTB_OUT " & hex(v) & ", saw " & hex(PORTB_OUT)
				severity error;
			wait until rising_edge(clk);
		end portb;

		procedure colour(d, v : std_logic_vector(7 downto 0)) is
		begin
			COLOUR_IN <= d;
			wait until falling_edge(clk);
			assert COLOUR_OUT = v
				report cname.all & ": COLOUR_IN " & hex(d) & ": expected COLOUR_OUT " & hex(v) & ", saw " & hex(COLOUR_OUT)
				severity error;
			wait until rising_edge(clk);
		end colour;

		procedure speaker(d, v : std_logic) is
		begin
			SPEAKER_IN <= d;
			wait until falling_edge(clk);
			assert SPEAKER_OUT = v
				report cname.all & ": SPEAKER_IN " & std_logic'image(d) & ": expected SPEAKER_OUT " & std_logic'image(v)
				       & ", saw " & std_logic'image(SPEAKER_OUT)
				severity error;
			wait until rising_edge(clk);
		end speaker;

		procedure serout(d, v : std_logic) is
		begin
			SEROUT_IN <= d;
			wait until falling_edge(clk);
			assert SEROUT_OUT = v
				report cname.all & ": SEROUT_IN " & std_logic'image(d) & ": expected SEROUT_OUT " & std_logic'image(v)
				       & ", saw " & std_logic'image(SEROUT_OUT)
				severity error;
			wait until rising_edge(clk);
		end serout;

		procedure gtia_wr_tap(d, v : std_logic) is
		begin
			GTIA_WR_IN <= d;
			wait until falling_edge(clk);
			assert GTIA_WR_OUT = v
				report cname.all & ": GTIA_WR_IN " & std_logic'image(d) & ": expected GTIA_WR_OUT " & std_logic'image(v)
				       & ", saw " & std_logic'image(GTIA_WR_OUT)
				severity error;
			wait until rising_edge(clk);
			GTIA_WR_IN <= '0';
		end gtia_wr_tap;

		-- one clock with RDY_IN d: RDY_OUT = v
		procedure rdy(d, v : std_logic) is
		begin
			RDY_IN <= d;
			wait until falling_edge(clk);
			assert RDY_OUT = v
				report cname.all & ": RDY_IN " & std_logic'image(d) & ": expected RDY_OUT " & std_logic'image(v)
				       & ", saw " & std_logic'image(RDY_OUT)
				severity error;
			wait until rising_edge(clk);
		end rdy;

		-- RDY_OUT = RDY_IN at both levels (two clocks); RDY_IN is then '1'
		procedure rdy_passes is
		begin
			rdy('0', '0');
			rdy('1', '1');
		end rdy_passes;

		-- one CPU write clock with ADDR a and ANTIC_WR_IN w: ANTIC_WR_OUT =
		-- wr_v and RDY_OUT = rdy_v in that clock (RDY_IN as it stands)
		procedure antic_wr(a : std_logic_vector(15 downto 0); w, wr_v, rdy_v : std_logic) is
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '0';
			ADDR <= a;
			ANTIC_WR_IN <= w;
			wait until falling_edge(clk);
			assert ANTIC_WR_OUT = wr_v and RDY_OUT = rdy_v
				report cname.all & ": an ANTIC write at " & hex(a) & " with ANTIC_WR_IN " & std_logic'image(w)
				       & ": expected ANTIC_WR_OUT " & std_logic'image(wr_v) & " and RDY_OUT " & std_logic'image(rdy_v)
				       & ", saw " & std_logic'image(ANTIC_WR_OUT) & " and " & std_logic'image(RDY_OUT)
				severity error;
			wait until rising_edge(clk);
			ANTIC_WR_IN <= '0';
			bus_idle;
		end antic_wr;

		-- n clocks: RDY_OUT = v on each (RDY_IN as it stands)
		procedure rdy_stays(n : positive; v : std_logic) is
		begin
			for i in 1 to n loop
				wait until falling_edge(clk);
				assert RDY_OUT = v
					report cname.all & ": clock " & integer'image(i) & " of " & integer'image(n) & " with RDY_IN "
					       & std_logic'image(RDY_IN) & ": expected RDY_OUT " & std_logic'image(v) & ", saw "
					       & std_logic'image(RDY_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
		end rdy_stays;

		-- n ENABLE_179 pulses on n clocks in a row
		procedure fast_pulses(n : natural) is
		begin
			ENABLE_179 <= '1';
			clocks(n);
			ENABLE_179 <= '0';
		end fast_pulses;

		-- how many bits of v are '1'
		function ones_in(v : std_logic_vector) return natural is
			variable n : natural := 0;
		begin
			for i in v'range loop
				if v(i) = '1' then
					n := n + 1;
				end if;
			end loop;
			return n;
		end ones_in;

		variable acc1, acc0 : std_logic_vector(7 downto 0);
		-- the inputs (.flt version 2)
		variable k2, w2 : std_logic_vector(1 downto 0);
		variable k4, w4 : std_logic_vector(3 downto 0);
		variable worn_m : std_logic_vector(31 downto 0);   -- the worn contacts' LFSR, as the block's
		variable ms_cnt, ms_div, draws : natural;

		-- the input taps (I_ bits name them): one clock with these inputs;
		-- each output equals its input, but those in skip
		constant I_KBD    : natural := 1;
		constant I_STICK  : natural := 2;
		constant I_CONSOL : natural := 4;
		constant I_TRIG   : natural := 8;
		procedure in_taps(what : string; skip : natural) is
			constant m : std_logic_vector(3 downto 0) := std_logic_vector(to_unsigned(skip, 4));
		begin
			wait until falling_edge(clk);
			assert m(0) = '1' or KBD_OUT = KBD_IN
				report cname.all & ": " & what & ": KBD_SCAN " & bin(KBD_SCAN) & ", KBD_IN " & bin(KBD_IN) & " gave "
				       & bin(KBD_OUT) severity error;
			assert m(1) = '1' or STICK_OUT = STICK_IN
				report cname.all & ": " & what & ": STICK_IN " & hex(STICK_IN) & " gave " & hex(STICK_OUT) severity error;
			assert m(2) = '1' or CONSOL_OUT = CONSOL_IN
				report cname.all & ": " & what & ": CONSOL_IN " & bin(CONSOL_IN) & " gave " & bin(CONSOL_OUT) severity error;
			assert m(3) = '1' or TRIG_OUT = TRIG_IN
				report cname.all & ": " & what & ": TRIG_IN " & bin(TRIG_IN) & " gave " & bin(TRIG_OUT) severity error;
			wait until rising_edge(clk);
		end in_taps;

		-- 256 clocks of random inputs on the four input taps: each output
		-- equals its input, but those in skip; then the inputs at rest
		procedure in_rand(what : string; skip : natural) is
		begin
			for i in 1 to 256 loop
				rnd(r8);  KBD_SCAN <= r8(5 downto 0);  KBD_IN <= r8(7 downto 6);
				rnd(r8);  STICK_IN <= r8;
				rnd(r8);  CONSOL_IN <= r8(3 downto 0);  TRIG_IN <= r8(7 downto 4);
				in_taps(what, skip);
			end loop;
			inputs_idle;
		end in_rand;

		-- one clock: KBD_OUT for this scan and KBD_IN is want
		procedure kbd(scan : natural; kin, want : std_logic_vector(1 downto 0)) is
		begin
			KBD_SCAN <= std_logic_vector(to_unsigned(scan, 6));
			KBD_IN <= kin;
			wait until falling_edge(clk);
			assert KBD_OUT = want
				report cname.all & ": KBD_SCAN " & bin(std_logic_vector(to_unsigned(scan, 6))) & ", KBD_IN " & bin(kin)
				       & ": expected KBD_OUT " & bin(want) & ", saw " & bin(KBD_OUT)
				severity error;
			wait until rising_edge(clk);
		end kbd;

		-- every scan and every KBD_IN: KR1 low where the scan is key's (0-63;
		-- 64 none), KR2 low in the scan groups of grp (bit 0 "10" SHIFT, 1 "11"
		-- CONTROL, 2 "00" BREAK); dead: both high throughout
		procedure kbd_sweep(key, grp : natural; dead : boolean) is
			constant g : std_logic_vector(2 downto 0) := std_logic_vector(to_unsigned(grp, 3));
			variable sg : std_logic_vector(5 downto 0);
		begin
			for sc in 0 to 63 loop
				sg := std_logic_vector(to_unsigned(sc, 6));
				for k in 0 to 3 loop
					k2 := std_logic_vector(to_unsigned(k, 2));
					w2 := k2;
					if sc = 63 - key then              -- not KBD_SCAN = the KBCODE
						w2(0) := '0';
					end if;
					if (g(0) = '1' and sg(5 downto 4) = "10") or (g(1) = '1' and sg(5 downto 4) = "11")
					   or (g(2) = '1' and sg(5 downto 4) = "00") then
						w2(1) := '0';
					end if;
					if dead then
						w2 := "11";
					end if;
					kbd(sc, k2, w2);
				end loop;
			end loop;
			inputs_idle;
		end kbd_sweep;

		-- one clock with every ENABLE_179 as given, the worn contacts' model
		-- (worn_m, ms_div, ms_cnt, CYCLES_PER_MS 2, F_WORN_TIME wt) stepped
		-- as the block steps: STICK_OUT = (STICK_IN and not held) or (worn
		-- and the model's bits 7:0), checked before the clock's edge; a draw
		-- at each ms whose count is a multiple of 2^wt
		procedure worn_clock(en : std_logic; held, worn : std_logic_vector(7 downto 0); wt : natural) is
		begin
			ENABLE_179 <= en;
			wait until falling_edge(clk);
			assert STICK_OUT = ((STICK_IN and not held) or (worn and worn_m(7 downto 0)))
				report cname.all & ": STICK_IN " & hex(STICK_IN) & " with the worn LFSR at " & hex(worn_m)
				       & ": expected STICK_OUT " & hex((STICK_IN and not held) or (worn and worn_m(7 downto 0)))
				       & ", saw " & hex(STICK_OUT)
				severity error;
			wait until rising_edge(clk);
			if en = '1' then
				if ms_div = 1 then
					ms_div := 0;
					if ms_cnt mod 2 ** wt = 0 then
						worn_m := lfsr_next(worn_m);
						draws := draws + 1;
					end if;
					ms_cnt := (ms_cnt + 1) mod 128;
				else
					ms_div := ms_div + 1;
				end if;
			end if;
		end worn_clock;

		-- a reset, and the model with it: the seed, the counters 0
		procedure worn_reset is
		begin
			ENABLE_179 <= '0';
			reset;
			worn_m := LFSR_SEED;
			ms_div := 0;
			ms_cnt := 0;
			draws := 0;
		end worn_reset;

		-- one read clock, checked against the LFSR's own bits (lfsr_model):
		-- kind 0: d with bit LFSR(11:9) inverted when LFSR(15 + n downto 16) is all 0 (the noise, F_NOISE = n)
		-- kind 1: d xor m when LFSR(8) = '1' (a flaky group with mask m)
		-- kind 2: LFSR(7:0) (a random byte)
		-- hits counts the reads the LFSR changed
		procedure rd_lfsr(a : std_logic_vector(15 downto 0); src : std_logic_vector(2 downto 0);
		                  d : std_logic_vector(7 downto 0); kind : natural; n : natural;
		                  m : std_logic_vector(7 downto 0); hits : inout natural) is
			variable want : std_logic_vector(7 downto 0);
			variable draw : std_logic_vector(14 downto 0);
		begin
			CPU_READY <= '1';
			ANTIC_READY <= '0';
			CPU_WRITE_N <= '1';
			ADDR <= a;
			READ_SOURCE <= src;
			DATA_IN <= d;
			wait until falling_edge(clk);
			want := d;
			if kind = 0 then
				draw := (others => '0');
				draw(n - 1 downto 0) := lfsr_model(15 + n downto 16);
				if draw = "000000000000000" then
					want(to_integer(unsigned(lfsr_model(11 downto 9)))) := not d(to_integer(unsigned(lfsr_model(11 downto 9))));
					hits := hits + 1;
				end if;
			elsif kind = 1 then
				if lfsr_model(8) = '1' then
					want := d xor m;
					hits := hits + 1;
				end if;
			else
				want := lfsr_model(7 downto 0);
				hits := hits + 1;
			end if;
			assert DATA_OUT = want
				report cname.all & ": rd(" & hex(a) & ", " & bin(src) & ", " & hex(d) & ") with the LFSR at "
				       & hex(lfsr_model) & ": expected " & hex(want) & ", saw " & hex(DATA_OUT)
				severity error;
			wait until rising_edge(clk);
			bus_idle;
		end rd_lfsr;

	begin
		wait until rising_edge(clk);
		reset;

		---------------------------------------------------------------
		start_case("lfsr_kat");
		assert lfsr_next(x"00000001") = x"DB36C002"
			report cname.all & ": lfsr_next($00000001) expected $DB36C002, saw " & hex(lfsr_next(x"00000001"))
			severity error;
		assert lfsr_next(x"FFFFFFFF") = x"49EDBFFE"
			report cname.all & ": lfsr_next($FFFFFFFF) expected $49EDBFFE, saw " & hex(lfsr_next(x"FFFFFFFF"))
			severity error;
		assert lfsr_next(x"00000000") = LFSR_SEED
			report cname.all & ": lfsr_next($00000000) expected " & hex(LFSR_SEED) & ", saw "
			       & hex(lfsr_next(x"00000000"))
			severity error;

		---------------------------------------------------------------
		-- the vector's layout: byte idx at bits 8*idx+7 downto 8*idx
		start_case("vec_layout");
		assert fault_vec'length = 320 report cname.all & ": fault_vec is not 40 bytes" severity error;
		wv := with_byte(Z, 39, 16#A5#);
		assert wv(319 downto 312) = x"A5" and wv(311 downto 0) = Z(311 downto 0)
			report cname.all & ": with_byte(0, 39, $A5) = " & hex(wv) severity error;
		wv := with_byte(wv, 0, 16#3C#);
		assert wv(7 downto 0) = x"3C" and wv(319 downto 312) = x"A5" and wv(311 downto 8) = Z(311 downto 8)
			report cname.all & ": with_byte(.., 0, $3C) = " & hex(wv) severity error;
		byte_is("fbyte(wv, 39)", fbyte(wv, 39), 16#A5#);
		byte_is("fbyte(wv, 0)", fbyte(wv, 0), 16#3C#);
		byte_is("fbyte(wv, 1)", fbyte(wv, 1), 0);
		vec_is("with_byte(wv, 39, 0) then (wv, 0, 0)", with_byte(with_byte(wv, 39, 0), 0, 0), Z);
		wv := with_byte(Z, 27, 16#A5#);
		assert wv(223 downto 216) = x"A5" report cname.all & ": with_byte(0, 27, $A5) = " & hex(wv) severity error;
		assert FLT_MAGIC(7 downto 0) = x"41" and FLT_MAGIC(15 downto 8) = x"38"
		       and FLT_MAGIC(23 downto 16) = x"46" and FLT_MAGIC(31 downto 24) = x"4C"
			report cname.all & ": FLT_MAGIC isn't A8FL with its first byte in bits 7:0: " & hex(FLT_MAGIC)
			severity error;
		assert FLT_VERSION = 2 and FLT_V1_BYTES = 28 and FLT_BODY_LEN = 40 and FLT_FILE_LEN = 48
			report cname.all & ": FLT_VERSION, FLT_V1_BYTES, FLT_BODY_LEN or FLT_FILE_LEN" severity error;
		assert F_STICK_HELD = 28 and F_STICK_WORN = 29 and F_GTIA_IN = 30 and F_KEY_HELD = 31 and F_KEY_KR2 = 32
		       and F_WORN_TIME = 34 and F_MMU = 33
			report cname.all & ": version 2's field indexes" severity error;

		---------------------------------------------------------------
		start_case("vec_kat");
		-- chip 21, RAM bit stuck at 0, bank 2, D4, random
		wv := menu_to_wide(x"AAA6");
		byte_is("AAA6: F_FLAGS1", fbyte(wv, F_FLAGS1), 16#40#);
		byte_is("AAA6: F_CART_BYTE", fbyte(wv, F_CART_BYTE), 16#FF#);
		byte_is("AAA6: F_CART_BYTE + 1", fbyte(wv, F_CART_BYTE + 1), 16#BE#);
		byte_is("AAA6: F_CART_BYTE + 2", fbyte(wv, F_CART_BYTE + 2), 16#02#);
		byte_is("AAA6: F_RAM_STUCK_AT", fbyte(wv, F_RAM_STUCK_AT), 16#02#);
		byte_is("AAA6: F_RAM_STUCK0", fbyte(wv, F_RAM_STUCK0), 16#10#);
		byte_is("AAA6: F_EMPTY", fbyte(wv, F_EMPTY), 16#03#);
		we := with_byte(Z, F_FLAGS1, 16#40#);
		we := with_byte(we, F_CART_BYTE, 16#FF#);
		we := with_byte(we, F_CART_BYTE + 1, 16#BE#);
		we := with_byte(we, F_CART_BYTE + 2, 16#02#);
		we := with_byte(we, F_RAM_STUCK_AT, 16#02#);
		we := with_byte(we, F_RAM_STUCK0, 16#10#);
		we := with_byte(we, F_EMPTY, 16#03#);
		vec_is("menu_to_wide($AAA6)", wv, we);              -- every other byte $00
		-- POKEY out, $FF
		vec_is("menu_to_wide($4004)", menu_to_wide(x"4004"),
		       with_byte(with_byte(Z, F_FLAGS0, 16#01#), F_EMPTY, 16#02#));
		vec_is("menu_to_wide(RAM missing, all banks)", menu_to_wide(make_config(0, RAM_MISSING, 0, 0, 0)),
		       with_byte(Z, F_RAM_MISSING, 16#0F#));
		-- every chip code alone
		chip_kat(0, 0, 0, 0, 0);
		chip_kat(CHIP_OS_D800_OUT, F_OS_OUT, 16#02#, F_OS_OUT, 16#02#);
		chip_kat(CHIP_OS_E000_OUT, F_OS_OUT, 16#04#, F_OS_OUT, 16#04#);
		chip_kat(CHIP_OS_F000_OUT, F_OS_OUT, 16#08#, F_OS_OUT, 16#08#);
		chip_kat(CHIP_OS_C000_FLAKY, F_OS_FLAKY_AT, 16#01#, F_OS_FLAKY, 16#01#);
		chip_kat(CHIP_OS_D800_FLAKY, F_OS_FLAKY_AT, 16#02#, F_OS_FLAKY, 16#01#);
		chip_kat(CHIP_OS_E000_FLAKY, F_OS_FLAKY_AT, 16#04#, F_OS_FLAKY, 16#01#);
		chip_kat(CHIP_OS_F000_FLAKY, F_OS_FLAKY_AT, 16#08#, F_OS_FLAKY, 16#01#);
		chip_kat(CHIP_POKEY_OUT, F_FLAGS0, 16#01#, F_FLAGS0, 16#01#);
		chip_kat(CHIP_POKEY_RANDOM_T1, F_FLAGS0, 16#02#, F_FLAGS0, 16#02#);
		chip_kat(CHIP_POKEY_T4, F_FLAGS0, 16#04#, F_FLAGS0, 16#04#);
		chip_kat(CHIP_PIA_DDR_FF, F_FLAGS0, 16#20#, F_FLAGS0, 16#20#);
		chip_kat(CHIP_PIA_OUT, F_FLAGS0, 16#10#, F_FLAGS0, 16#10#);
		chip_kat(CHIP_PIA_A0_0, F_PIA_SEL, 16#02#, F_PIA_SEL, 16#02#);
		chip_kat(CHIP_PIA_A0_1, F_PIA_SEL, 16#03#, F_PIA_SEL, 16#03#);
		chip_kat(CHIP_PIA_A1_0, F_PIA_SEL, 16#08#, F_PIA_LATE, 16#00#);
		chip_kat(CHIP_PIA_A1_1, F_PIA_SEL, 16#0C#, F_PIA_LATE, 16#00#);
		chip_kat(CHIP_GTIA_COLL, F_FLAGS0, 16#40#, F_FLAGS0, 16#40#);
		chip_kat(CHIP_VCOUNT_0, F_VCOUNT, 1, F_VCOUNT, 1);
		chip_kat(CHIP_VCOUNT_200, F_VCOUNT, 2, F_VCOUNT, 2);
		chip_kat(CHIP_VCOUNT_TOP128, F_VCOUNT, 3, F_VCOUNT, 3);
		chip_kat(CHIP_PIA_A1_0_LATE, F_PIA_SEL, 16#08#, F_PIA_LATE, 16#1E#);
		chip_kat(CHIP_PIA_A1_1_LATE, F_PIA_SEL, 16#0C#, F_PIA_LATE, 16#1E#);
		chip_kat(CHIP_ANTIC_OUT, F_FLAGS1, 16#01#, F_FLAGS1, 16#01#);   -- the scout's part 1: N14 on the menu
		chip_kat(CHIP_GTIA_OUT, F_FLAGS0, 16#80#, F_FLAGS0, 16#80#);    -- N6
		assert CHIP_ANTIC_OUT = 24 and CHIP_GTIA_OUT = 25 report cname.all & ": chip codes 24, 25" severity error;
		-- v0.6, the MMU's six: F_MMU's bit n is port B's bit n as the MMU sees it
		chip_kat(CHIP_BANK_SEL, F_MMU, 16#04#, F_MMU, 16#04#);
		chip_kat(CHIP_BANK_OPEN, F_MMU, 16#10#, F_MMU, 16#10#);
		chip_kat(CHIP_ANTIC_BANK, F_MMU, 16#20#, F_MMU, 16#20#);
		chip_kat(CHIP_OS_IN, F_MMU, 16#01#, F_MMU, 16#01#);
		chip_kat(CHIP_BASIC_IN, F_MMU, 16#02#, F_MMU, 16#02#);
		chip_kat(CHIP_SELFTEST_IN, F_MMU, 16#80#, F_MMU, 16#80#);
		assert CHIP_BANK_SEL = 26 and CHIP_BANK_OPEN = 27 and CHIP_ANTIC_BANK = 28 and CHIP_OS_IN = 29
		       and CHIP_BASIC_IN = 30 and CHIP_SELFTEST_IN = 31 report cname.all & ": chip codes 26-31" severity error;
		-- chip 4-7 take the data bit; with no RAM fault it goes nowhere else
		vec_is("menu_to_wide(chip 6, D5)", menu_to_wide(make_config(6, 0, 0, 5, 0)),
		       with_byte(with_byte(Z, F_OS_FLAKY_AT, 16#04#), F_OS_FLAKY, 16#20#));
		-- both slots None with the other fields set: nothing but "Empty reads" (no chip code is spare since v0.6)
		for b in 0 to 7 loop
			vec_is("menu_to_wide(chip 0, bank " & integer'image(b) & ", D7, random)",
			       menu_to_wide(make_config(0, 0, b, 7, 3)), with_byte(Z, F_EMPTY, 3));
		end loop;
		vec_is("menu_to_wide(chip 0, bank 3, D6, last bus)", menu_to_wide(make_config(0, 0, 3, 6, 1)),
		       with_byte(Z, F_EMPTY, 1));
		-- the RAM slot: bank 1-4 is one bank, 0 and 7 are all four; v0.6: 5 is the third extra bank (bit 4),
		-- 6 every extra bank (bit 5); the data bit is a mask
		for b in 0 to 7 loop
			if b >= 1 and b <= 6 then
				bmask := 2 ** (b - 1);
			else
				bmask := 16#0F#;
			end if;
			for d in 0 to 7 loop
				vec_is("menu_to_wide(RAM stuck at 0, bank " & integer'image(b) & ", D" & integer'image(d) & ")",
				       menu_to_wide(make_config(0, RAM_STUCK0, b, d, 0)),
				       with_byte(with_byte(Z, F_RAM_STUCK_AT, bmask), F_RAM_STUCK0, 2 ** d));
				vec_is("menu_to_wide(RAM stuck at 1, bank " & integer'image(b) & ", D" & integer'image(d) & ")",
				       menu_to_wide(make_config(0, RAM_STUCK1, b, d, 0)),
				       with_byte(with_byte(Z, F_RAM_STUCK_AT, bmask), F_RAM_STUCK1, 2 ** d));
				vec_is("menu_to_wide(RAM missing, bank " & integer'image(b) & ", D" & integer'image(d) & ")",
				       menu_to_wide(make_config(0, RAM_MISSING, b, d, 0)),
				       with_byte(Z, F_RAM_MISSING, bmask));
			end loop;
		end loop;

		---------------------------------------------------------------
		-- the file's vector and the menu's (decision 4; rulings PB19-PB21).
		-- wf is the reference file: a RAM bit D3 stuck at 0 in every bank,
		-- the $E000 part's D0 flaky, PIA out, GTIA not there.
		start_case("merge_or");
		wf := with_byte(Z, F_FLAGS0, 16#90#);
		wf := with_byte(wf, F_OS_FLAKY_AT, 16#04#);
		wf := with_byte(wf, F_OS_FLAKY, 16#01#);
		wf := with_byte(wf, F_RAM_STUCK_AT, 16#0F#);
		wf := with_byte(wf, F_RAM_STUCK0, 16#08#);
		wm := menu_to_wide(make_config(CHIP_VCOUNT_0, RAM_STUCK1, 3, 1, EMPTY_RANDOM));
		-- the file's RAM stuck group stands alone (PB20: no D1 stuck at 1
		-- in every bank, which neither asked for); VCOUNT is the menu's;
		-- "Empty reads" is the file's (PB21)
		vec_is("merge_faults(reference, VCOUNT 0 + RAM stuck at 1)", merge_faults(wf, wm), with_byte(wf, F_VCOUNT, 1));
		byte_is("F_FLAGS0", fbyte(merge_faults(wf, wm), F_FLAGS0), 16#90#);
		byte_is("F_RAM_STUCK_AT", fbyte(merge_faults(wf, wm), F_RAM_STUCK_AT), 16#0F#);
		byte_is("F_RAM_STUCK0", fbyte(merge_faults(wf, wm), F_RAM_STUCK0), 16#08#);
		byte_is("F_RAM_STUCK1", fbyte(merge_faults(wf, wm), F_RAM_STUCK1), 0);
		byte_is("F_VCOUNT", fbyte(merge_faults(wf, wm), F_VCOUNT), 1);
		byte_is("F_EMPTY", fbyte(merge_faults(wf, wm), F_EMPTY), 0);
		byte_is("F_OS_FLAKY_AT", fbyte(merge_faults(wf, wm), F_OS_FLAKY_AT), 16#04#);
		-- flags OR: the menu's POKEY out joins the file's PIA and GTIA
		wm := menu_to_wide(make_config(CHIP_POKEY_OUT, RAM_MISSING, 2, 0, EMPTY_FF));
		we := with_byte(wf, F_FLAGS0, 16#91#);
		we := with_byte(we, F_RAM_MISSING, 16#02#);
		vec_is("merge_faults(reference, POKEY out + RAM missing bank 2)", merge_faults(wf, wm), we);
		-- nothing from the menu: the file as it is; nothing from the file: the menu as it is
		vec_is("merge_faults(reference, 0)", merge_faults(wf, Z), wf);
		wm := menu_to_wide(x"AAA6");
		vec_is("merge_faults(0, $AAA6)", merge_faults(Z, wm), wm);
		vec_is("merge_faults(0, 0)", merge_faults(Z, Z), Z);
		-- every ORed byte, a bit from each side
		for i in 0 to 27 loop
			if i = F_FLAGS0 or i = F_FLAGS1 or i = F_OS_OUT or i = F_OS_STUCK0 or i = F_OS_STUCK1
			   or i = F_CART_STUCK0 or i = F_CART_STUCK1 or i = F_CART_OPEN or i = F_BUS_STUCK0
			   or i = F_BUS_STUCK1 or i = F_RAM_MISSING or i = F_RAM_FLAKY_AT or i = F_RAM_FLAKY then
				byte_is("merge_faults: ORed byte " & integer'image(i),
				        fbyte(merge_faults(with_byte(Z, i, 16#02#), with_byte(Z, i, 16#08#)), i), 16#0A#);
			end if;
		end loop;

		---------------------------------------------------------------
		-- (PB20) a group the file sets is the file's alone; one it leaves
		-- unset is the menu's
		start_case("merge_groups");
		wf := with_byte(Z, F_FLAGS0, 16#10#);             -- a file with no RAM stuck and no OS flaky group
		wm := menu_to_wide(make_config(CHIP_OS_D800_FLAKY, RAM_STUCK1, 3, 1, 0));
		we := with_byte(wf, F_RAM_STUCK_AT, 16#04#);
		we := with_byte(we, F_RAM_STUCK1, 16#02#);
		we := with_byte(we, F_OS_FLAKY_AT, 16#02#);
		we := with_byte(we, F_OS_FLAKY, 16#02#);
		vec_is("merge_faults(PIA out, OS $D800 D1 flaky + RAM bank 3 D1 stuck at 1)", merge_faults(wf, wm), we);
		wf := with_byte(wf, F_OS_FLAKY_AT, 16#04#);        -- the file's own OS flaky group: $E000, D0
		wf := with_byte(wf, F_OS_FLAKY, 16#01#);
		we := with_byte(wf, F_RAM_STUCK_AT, 16#04#);
		we := with_byte(we, F_RAM_STUCK1, 16#02#);
		vec_is("merge_faults(file OS flaky, menu OS flaky)", merge_faults(wf, wm), we);
		wf := with_byte(Z, F_RAM_STUCK_AT, 16#01#);       -- the file's own RAM stuck group: bank 1, D7 at 1
		wf := with_byte(wf, F_RAM_STUCK1, 16#80#);
		wm := menu_to_wide(make_config(0, RAM_STUCK0, 0, 2, 0));
		vec_is("merge_faults(file RAM stuck, menu RAM stuck)", merge_faults(wf, wm), wf);
		-- the menu's RAM missing is no part of the stuck group: it still joins
		wm := menu_to_wide(make_config(0, RAM_MISSING, 4, 2, 0));
		vec_is("merge_faults(file RAM stuck, menu RAM missing)", merge_faults(wf, wm), with_byte(wf, F_RAM_MISSING, 16#08#));

		---------------------------------------------------------------
		start_case("merge_menu_wins");
		wf := with_byte(Z, F_PIA_SEL, 16#07#);            -- A0 held at 1, A1 free
		wf := with_byte(wf, F_PIA_LATE, 9);
		wf := with_byte(wf, F_VCOUNT, 3);
		wm := menu_to_wide(make_config(CHIP_PIA_A1_0_LATE, 0, 0, 0, 0));
		wv := merge_faults(wf, wm);
		byte_is("F_PIA_SEL", fbyte(wv, F_PIA_SEL), 16#0B#);   -- A0 the file's, A1 the menu's "10"
		byte_is("F_PIA_LATE", fbyte(wv, F_PIA_LATE), 30);
		byte_is("F_VCOUNT", fbyte(wv, F_VCOUNT), 3);
		we := with_byte(wf, F_PIA_SEL, 16#0B#);
		we := with_byte(we, F_PIA_LATE, 30);
		vec_is("merge_faults(A0 at 1 late 9 VCOUNT 3, A1 at 0 from 30 s)", wv, we);
		-- the menu's A1 "at once" beats the file's late A1: late 0, not the file's 9
		wf := with_byte(Z, F_PIA_SEL, 16#0C#);
		wf := with_byte(wf, F_PIA_LATE, 9);
		wv := merge_faults(wf, menu_to_wide(make_config(CHIP_PIA_A1_0, 0, 0, 0, 0)));
		byte_is("F_PIA_SEL", fbyte(wv, F_PIA_SEL), 16#08#);
		byte_is("F_PIA_LATE", fbyte(wv, F_PIA_LATE), 0);
		-- the menu's A0 leaves the file's A1 and its delay alone
		wv := merge_faults(wf, menu_to_wide(make_config(CHIP_PIA_A0_1, 0, 0, 0, 0)));
		byte_is("F_PIA_SEL", fbyte(wv, F_PIA_SEL), 16#0F#);
		byte_is("F_PIA_LATE", fbyte(wv, F_PIA_LATE), 9);
		-- the menu's A0 replaces the file's A0 half: "10" over "11" is "10", not the two ORed
		wf := with_byte(Z, F_PIA_SEL, 16#03#);
		wv := merge_faults(wf, menu_to_wide(make_config(CHIP_PIA_A0_0, 0, 0, 0, 0)));
		byte_is("F_PIA_SEL", fbyte(wv, F_PIA_SEL), 16#02#);
		-- the menu's VCOUNT beats the file's
		wf := with_byte(Z, F_VCOUNT, 3);
		wv := merge_faults(wf, menu_to_wide(make_config(CHIP_VCOUNT_200, 0, 0, 0, 0)));
		byte_is("F_VCOUNT", fbyte(wv, F_VCOUNT), 2);
		-- the file's alone: F_NOISE and F_RAM_FLAKY_START
		wf := with_byte(Z, F_NOISE, 5);
		wf := with_byte(wf, F_RAM_FLAKY_START, 16#34#);
		wf := with_byte(wf, F_RAM_FLAKY_START + 1, 16#12#);
		wm := with_byte(Z, F_NOISE, 2);                   -- (no menu pick gives these: a made-up menu vector)
		wm := with_byte(wm, F_RAM_FLAKY_START, 16#FF#);
		wm := with_byte(wm, F_RAM_FLAKY_START + 1, 16#FF#);
		vec_is("merge_faults: F_NOISE and F_RAM_FLAKY_START", merge_faults(wf, wm), wf);

		---------------------------------------------------------------
		start_case("merge_cart_byte");
		wf := with_byte(Z, F_FLAGS1, 16#40#);
		wf := with_byte(wf, F_CART_BYTE, 16#45#);
		wf := with_byte(wf, F_CART_BYTE + 1, 16#23#);
		wf := with_byte(wf, F_CART_BYTE + 2, 16#01#);
		wm := menu_to_wide(make_config(CHIP_CART_BYTE, 0, 0, 0, EMPTY_RANDOM));
		wv := merge_faults(wf, wm);
		vec_is("merge_faults(cart byte $012345, chip 21)", wv, wf);   -- the offset and "Empty reads" the file's
		-- no file: the menu's offset and the menu's "Empty reads"
		wv := merge_faults(Z, wm);
		byte_is("F_CART_BYTE", fbyte(wv, F_CART_BYTE), CART_BYTE mod 256);
		byte_is("F_CART_BYTE + 1", fbyte(wv, F_CART_BYTE + 1), (CART_BYTE / 256) mod 256);
		byte_is("F_CART_BYTE + 2", fbyte(wv, F_CART_BYTE + 2), CART_BYTE / 65536);
		byte_is("F_EMPTY", fbyte(wv, F_EMPTY), 3);
		byte_is("F_FLAGS1", fbyte(wv, F_FLAGS1), 16#40#);
		-- a file without B_CART_BYTE but with an offset: the menu's offset
		wf := with_byte(wf, F_FLAGS1, 16#00#);
		wv := merge_faults(wf, wm);
		byte_is("F_CART_BYTE", fbyte(wv, F_CART_BYTE), 16#FF#);
		byte_is("F_CART_BYTE + 1", fbyte(wv, F_CART_BYTE + 1), 16#BE#);
		byte_is("F_CART_BYTE + 2", fbyte(wv, F_CART_BYTE + 2), 16#02#);
		byte_is("F_EMPTY", fbyte(wv, F_EMPTY), 0);        -- the file has a non-zero byte: its "Empty reads"
		-- "Empty reads": the file's whenever the file has any non-zero byte, a "value only" one included
		for i in 0 to 39 loop
			wv := merge_faults(with_byte(Z, i, 16#01#), with_byte(Z, F_EMPTY, 2));
			if i = F_EMPTY then
				byte_is("F_EMPTY, file byte " & integer'image(i), fbyte(wv, F_EMPTY), 1);
			else
				byte_is("F_EMPTY, file byte " & integer'image(i), fbyte(wv, F_EMPTY), 0);
			end if;
		end loop;

		---------------------------------------------------------------
		start_case("any_fault_kat");
		assert not any_fault(Z) report cname.all & ": any_fault(0) is true" severity error;
		wv := with_byte(Z, F_EMPTY, 16#FF#);
		wv := with_byte(wv, F_PIA_LATE, 16#FF#);
		wv := with_byte(wv, F_CART_BYTE, 16#FF#);
		wv := with_byte(wv, F_CART_BYTE + 1, 16#FF#);
		wv := with_byte(wv, F_CART_BYTE + 2, 16#FF#);
		wv := with_byte(wv, F_RAM_FLAKY_START, 16#FF#);
		wv := with_byte(wv, F_RAM_FLAKY_START + 1, 16#FF#);
		assert not any_fault(wv)
			report cname.all & ": any_fault is true with only the value-only bytes set" severity error;
		assert any_fault(with_byte(Z, F_NOISE, 1)) report cname.all & ": any_fault(F_NOISE 1) is false" severity error;
		assert any_fault(with_byte(Z, F_RAM_MISSING, 1))
			report cname.all & ": any_fault(F_RAM_MISSING 1) is false" severity error;
		-- each bit of each byte alone: false for the eight "value only" bytes, true for the other 32
		for i in 0 to 39 loop
			for b in 0 to 7 loop
				assert any_fault(with_byte(Z, i, 2 ** b))
				       = not (i = F_EMPTY or i = F_PIA_LATE or (i >= F_CART_BYTE and i <= F_CART_BYTE + 2)
				              or i = F_RAM_FLAKY_START or i = F_RAM_FLAKY_START + 1 or i = F_WORN_TIME)
					report cname.all & ": any_fault with byte " & integer'image(i) & " bit " & integer'image(b)
					severity error;
			end loop;
		end loop;
		-- every menu pick: any_fault is "either slot is not None" (chip 1-31, or a RAM fault)
		for c in 0 to 31 loop
			for r in 0 to 3 loop
				assert any_fault(menu_to_wide(make_config(c, r, 5, 3, 3))) = (c /= 0 or r /= RAM_NONE)
					report cname.all & ": any_fault(menu_to_wide(chip " & integer'image(c) & ", RAM "
					       & integer'image(r) & "))"
					severity error;
			end loop;
		end loop;

		---------------------------------------------------------------
		start_case("masks_kat");
		byte_is("byte_mask(F_FLAGS1)", byte_mask(F_FLAGS1), 16#FF#);
		byte_is("byte_mask(F_PIA_SEL)", byte_mask(F_PIA_SEL), 16#0F#);
		byte_is("byte_mask(16)", byte_mask(16), 16#7F#);
		byte_is("byte_mask(28)", byte_mask(28), 16#FF#);
		byte_is("byte_mask(F_GTIA_IN)", byte_mask(F_GTIA_IN), 16#3F#);
		byte_is("byte_mask(F_KEY_HELD)", byte_mask(F_KEY_HELD), 16#BF#);
		byte_is("byte_mask(F_RAM_MISSING)", byte_mask(F_RAM_MISSING), 16#3F#);
		byte_is("byte_mask(F_RAM_STUCK_AT)", byte_mask(F_RAM_STUCK_AT), 16#3F#);
		byte_is("byte_mask(F_RAM_FLAKY_AT)", byte_mask(F_RAM_FLAKY_AT), 16#0F#);
		byte_is("byte_mask(F_MMU)", byte_mask(F_MMU), 16#B7#);
		byte_is("byte_mask(35)", byte_mask(35), 16#00#);
		byte_is("byte_mask(F_WORN_TIME)", byte_mask(F_WORN_TIME), 16#07#);
		byte_is("byte_mask(39)", byte_mask(39), 16#00#);
		-- all 40 body bytes, in the .flt table's order
		for i in 0 to 39 loop
			byte_is("byte_mask(" & integer'image(i) & ")", byte_mask(i), MAY_SET(i));
		end loop;
		-- no menu pick sets a bit a file may not
		for c in 0 to 31 loop
			for r in 0 to 3 loop
				wv := menu_to_wide(make_config(c, r, c mod 8, (c + r) mod 8, r));
				for i in 0 to 39 loop
					assert (fbyte(wv, i) and not byte_mask(i)) = x"00"
						report cname.all & ": menu_to_wide(chip " & integer'image(c) & ", RAM " & integer'image(r)
						       & ") byte " & integer'image(i) & " = " & hex(fbyte(wv, i)) & " is outside byte_mask"
						severity error;
				end loop;
			end loop;
		end loop;

		---------------------------------------------------------------
		start_case("identity");
		FAULTS <= (others => '0');
		clocks(3);
		identity_check(4096);

		---------------------------------------------------------------
		start_case("core_empty_off");
		cfg(0, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");

		---------------------------------------------------------------
		start_case("ram_stuck0_bank2_d4");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_LAST_BUS);
		rd(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"7FFF", SRC_RAM, x"FF", x"EF");
		rd_antic(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"3FFF", SRC_RAM, x"FF", x"FF");
		rd(x"8000", SRC_RAM, x"FF", x"FF");
		rd(x"4000", SRC_OTHER, x"FF", x"FF");

		---------------------------------------------------------------
		start_case("ram_stuck1_bank1_d3");
		cfg(0, RAM_STUCK1, 1, 3, EMPTY_LAST_BUS);
		rd(x"0000", SRC_RAM, x"00", x"08");
		rd(x"3FFF", SRC_RAM, x"00", x"08");
		rd(x"4000", SRC_RAM, x"00", x"00");

		---------------------------------------------------------------
		start_case("ram_stuck_all_banks");
		for b in 0 to 1 loop
			cfg(0, RAM_STUCK0, 7 * b, 0, EMPTY_LAST_BUS);   -- bank 0, and 7 (5 and 6 are the extra banks' since v0.6)
			rd(x"0000", SRC_RAM, x"FF", x"FE");
			rd(x"4000", SRC_RAM, x"FF", x"FE");
			rd(x"8000", SRC_RAM, x"FF", x"FE");
			rd(x"C000", SRC_RAM, x"FF", x"FE");
			rdx("11", x"4000", SRC_OTHER, x"FF", x"FF");    -- "All" is the four main banks, as it was: no extra bank
		end loop;

		---------------------------------------------------------------
		start_case("ram_fault_other_sources");
		cfg(0, RAM_STUCK0, 0, 7, EMPTY_FF);
		rd(x"A000", SRC_CART, x"FF", x"FF");
		rd(x"A000", SRC_OTHER, x"FF", x"FF");
		rd(x"E000", SRC_OSROM, x"FF", x"FF");
		rd(x"C000", SRC_OSROM, x"FF", x"FF");   -- an XL's OS in
		rd(x"C000", SRC_RAM, x"FF", x"7F");     -- the OS out: bank 4

		---------------------------------------------------------------
		start_case("ram_missing_bank1_ff");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_FF);
		rd(x"0100", SRC_RAM, x"12", x"FF");
		rd(x"3FFF", SRC_RAM, x"12", x"FF");
		rd(x"4000", SRC_RAM, x"12", x"12");

		---------------------------------------------------------------
		start_case("ram_missing_like_hw");
		ATARI800MODE <= '0';
		cfg(0, RAM_MISSING, 0, 0, EMPTY_LIKE_HW);
		for i in 1 to 16 loop
			rd(x"1000", SRC_RAM, x"12", x"FF");
		end loop;
		ATARI800MODE <= '1';
		clocks(3);
		varies(x"1000", SRC_RAM, x"12", 256);

		---------------------------------------------------------------
		start_case("ram_missing_random");
		ATARI800MODE <= '0';
		cfg(0, RAM_MISSING, 0, 0, EMPTY_RANDOM);
		varies(x"1000", SRC_RAM, x"12", 256);
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("ram_missing_last_bus");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		reset;
		rd(x"0000", SRC_RAM, x"12", x"00");
		wr(x"4000", x"5A");
		rd(x"0000", SRC_RAM, x"12", x"5A");
		rd(x"4123", SRC_RAM, x"AB", x"AB");
		rd(x"0000", SRC_RAM, x"12", x"AB");
		rd_antic(x"9000", SRC_RAM, x"91", x"91");
		rd(x"0000", SRC_RAM, x"12", x"91");
		-- one idle clock: the register holds
		CPU_READY <= '0';
		ANTIC_READY <= '0';
		ADDR <= x"4000";
		DATA_IN <= x"77";
		clocks(1);
		rd(x"0000", SRC_RAM, x"12", x"91");

		---------------------------------------------------------------
		start_case("core_empty_follows");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(0, RAM_STUCK0, 2, 4, EMPTY_LAST_BUS);
		wr(x"D01A", x"33");
		rd(x"C000", SRC_EMPTY, x"C0", x"33");

		---------------------------------------------------------------
		-- beyond the brief's list: the chip slot's side of the rule above,
		-- which no case before pins. Codes 1-31 are faults (not None): none
		-- is spare since v0.6.
		start_case("core_empty_chip_slot");
		cfg(CHIP_OS_D800_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(CHIP_PIA_A1_1_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(CHIP_GTIA_OUT, RAM_NONE, 0, 0, EMPTY_FF);            -- 25: the last fault
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(CHIP_BANK_SEL, RAM_NONE, 0, 0, EMPTY_FF);            -- 26-31: the MMU's (v0.6)
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		cfg(CHIP_SELFTEST_IN, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		-- (Task 1 review, M1) both slots None, the other fields set: the
		-- block is a wire whatever the bank, data bit and empty-reads fields
		-- hold. Chip 0, RAM_NONE, the rest random; 128 settings of 32 clocks
		-- each. (Until v0.6 chip 26-31 were spare codes and drawn here too.)
		start_case("both_slots_none");
		for j in 1 to 128 loop
			code := CHIP_NONE;
			rnd_int(8, bnk);
			rnd_int(8, dbt);
			rnd_int(4, emp);
			cfg(code, RAM_NONE, bnk, dbt, emp);
			identity_check(32);
		end loop;

		---------------------------------------------------------------
		-- (Task 1 review, M2) the last-bus register's write priority needs
		-- CPU_READY: an ANTIC read while a CPU write waits (CPU_READY '0',
		-- CPU_WRITE_N '0') puts ANTIC's byte on the bus, not the write's.
		start_case("last_bus_antic_during_write");
		cfg(0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		reset;
		CPU_READY <= '0';
		ANTIC_READY <= '1';
		CPU_WRITE_N <= '0';
		WRITE_DATA <= x"EE";
		ADDR <= x"9000";
		READ_SOURCE <= SRC_RAM;
		DATA_IN <= x"91";
		wait until falling_edge(clk);
		assert DATA_OUT = x"91"
			report cname.all & ": ANTIC's read of $9000 under a waiting write: expected $91, saw " & hex(DATA_OUT)
			severity error;
		wait until rising_edge(clk);
		bus_idle;
		rd(x"0000", SRC_RAM, x"12", x"91");

		---------------------------------------------------------------
		-- Task 2: the chip slot. ATARI800MODE '1', EMPTY_FF and RAM_NONE
		-- unless a case says otherwise.
		start_case("os_chip_out");
		cfg(CHIP_OS_D800_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D800", SRC_OSROM, x"4C", x"FF");
		rd(x"DFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"E000", SRC_OSROM, x"4C", x"4C");
		rd(x"D7FF", SRC_OSROM, x"4C", x"4C");   -- beyond the brief: the range is 2K
		rd(x"D800", SRC_RAM, x"4C", x"4C");
		cfg(CHIP_OS_E000_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"E000", SRC_OSROM, x"4C", x"FF");
		rd(x"EFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"F000", SRC_OSROM, x"4C", x"4C");
		rd(x"DFFF", SRC_OSROM, x"4C", x"4C");   -- beyond the brief: the range's lower edge
		rd(x"E000", SRC_RAM, x"4C", x"4C");
		cfg(CHIP_OS_F000_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"F000", SRC_OSROM, x"4C", x"FF");
		rd(x"FFFF", SRC_OSROM, x"4C", x"FF");
		rd(x"EFFF", SRC_OSROM, x"4C", x"4C");
		rd(x"F000", SRC_RAM, x"4C", x"4C");

		---------------------------------------------------------------
		start_case("os_chip_out_xl_ignored");
		ATARI800MODE <= '0';
		for c in 1 to 3 loop
			cfg(CHIP_OS_D800_OUT + c - 1, RAM_NONE, 0, 0, EMPTY_FF);
			rd(OS_FIRST(c), SRC_OSROM, x"4C", x"4C");
		end loop;
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("os_chip_out_like_hw_800");
		cfg(CHIP_OS_E000_OUT, RAM_NONE, 0, 0, EMPTY_LIKE_HW);
		varies(x"E000", SRC_OSROM, x"4C", 256);

		---------------------------------------------------------------
		start_case("os_flaky_e000_d2");
		cfg(CHIP_OS_E000_FLAKY, RAM_NONE, 0, 2, EMPTY_FF);
		flaky_reads(x"E123", SRC_OSROM, x"00", 1000, x"04", nflip);
		assert nflip >= 400 and nflip <= 600
			report cname.all & ": 1000 x rd($E123, OSROM, $00): $04 came " & integer'image(nflip)
			       & " times, not 400 to 600"
			severity error;
		for i in 1 to 100 loop
			rd(x"D800", SRC_OSROM, x"00", x"00");
		end loop;
		for i in 1 to 100 loop
			rd(x"E123", SRC_RAM, x"00", x"00");
		end loop;

		---------------------------------------------------------------
		start_case("os_flaky_ranges");
		ATARI800MODE <= '0';
		for c in 0 to 3 loop
			cfg(CHIP_OS_C000_FLAKY + c, RAM_NONE, 0, 0, EMPTY_FF);
			flaky_reads(OS_FIRST(c), SRC_OSROM, x"00", 64, x"01", nflip);
			assert nflip >= 1
				report cname.all & ": code " & integer'image(CHIP_OS_C000_FLAKY + c) & ": 64 x rd("
				       & hex(OS_FIRST(c)) & ", OSROM, $00) never gave $01"
				severity error;
			flaky_reads(OS_LAST(c), SRC_OSROM, x"00", 64, x"01", nflip);
			assert nflip >= 1
				report cname.all & ": code " & integer'image(CHIP_OS_C000_FLAKY + c) & ": 64 x rd("
				       & hex(OS_LAST(c)) & ", OSROM, $00) never gave $01"
				severity error;
			if c = 0 then
				for i in 1 to 64 loop
					rd(x"D800", SRC_OSROM, x"00", x"00");
				end loop;
				for i in 1 to 64 loop
					rd(x"BFFF", SRC_OSROM, x"00", x"00");
				end loop;
			end if;
		end loop;
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		start_case("pokey_out");
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D20A", SRC_OTHER, x"55", x"FF");
		rd(x"D2FF", SRC_OTHER, x"55", x"FF");
		rd(x"D200", SRC_EMPTY, x"55", x"FF");
		rd(x"D30A", SRC_OTHER, x"55", x"55");
		pokey_wr(x"D200", x"A5", x"A5", '0');
		-- (fix round 1, FR7) the reads are empty reads, not a fixed $FF
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_RANDOM);
		varies(x"D20A", SRC_OTHER, x"55", 256);
		cfg(CHIP_POKEY_OUT, RAM_NONE, 0, 0, EMPTY_LAST_BUS);
		wr(x"4000", x"5A");
		rd(x"D20A", SRC_OTHER, x"55", x"5A");

		---------------------------------------------------------------
		start_case("pokey_random_t1");
		cfg(CHIP_POKEY_RANDOM_T1, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D20A", SRC_OTHER, x"5A", x"FF");
		rd(x"D21A", SRC_OTHER, x"5A", x"FF");
		rd(x"D209", SRC_OTHER, x"5A", x"5A");
		pokey_wr(x"D20E", x"C7", x"C6", '1');
		pokey_wr(x"D21E", x"C7", x"C6", '1');
		pokey_wr(x"D20D", x"C7", x"C7", '1');
		pokey_wr(x"D30E", x"C7", x"C7", '1');

		---------------------------------------------------------------
		start_case("pokey_t4");
		cfg(CHIP_POKEY_T4, RAM_NONE, 0, 0, EMPTY_FF);
		pokey_wr(x"D20E", x"C7", x"C3", '1');
		pokey_wr(x"D20E", x"FF", x"FB", '1');
		rd(x"D20A", SRC_OTHER, x"5A", x"5A");

		---------------------------------------------------------------
		start_case("pia_ddr_ff");
		cfg(CHIP_PIA_DDR_FF, RAM_NONE, 0, 0, EMPTY_FF);
		pia_pass_chk <= true;
		reset;
		PIA_RD_IN <= '1';
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		rd(x"D302", SRC_OTHER, x"12", x"12");
		rd(x"D304", SRC_OTHER, x"12", x"FF");
		-- beyond the brief: a CPU write to $D302 without PIA_WR_IN changes no copy
		wr(x"D302", x"04");
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		pia_wr(x"D302", x"04");
		rd(x"D300", SRC_OTHER, x"12", x"12");
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		pia_wr(x"D303", x"3C");
		rd(x"D301", SRC_OTHER, x"12", x"12");
		pia_wr(x"D302", x"00");
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		reset;
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		PIA_RD_IN <= '0';
		pia_pass_chk <= false;

		---------------------------------------------------------------
		start_case("pia_out");
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		rd(x"D3FF", SRC_OTHER, x"12", x"FF");
		rd(x"D200", SRC_OTHER, x"12", x"12");
		pia_en('1', '0', '0', '0');
		pia_en('0', '1', '0', '0');
		-- (fix round 1, FR7) the reads are empty reads, not a fixed $FF
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_LAST_BUS);
		wr(x"4000", x"5A");
		rd(x"D300", SRC_OTHER, x"12", x"5A");
		cfg(CHIP_PIA_OUT, RAM_NONE, 0, 0, EMPTY_RANDOM);
		varies(x"D300", SRC_OTHER, x"12", 256);

		---------------------------------------------------------------
		start_case("pia_a0");
		cfg(CHIP_PIA_A0_0, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "00");
		pia_addr(x"D301", "00");
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "10");
		cfg(CHIP_PIA_A0_1, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "01");
		pia_addr(x"D301", "01");
		pia_addr(x"D302", "11");
		pia_addr(x"D303", "11");

		---------------------------------------------------------------
		start_case("pia_a1");
		cfg(CHIP_PIA_A1_0, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "00");
		pia_addr(x"D301", "01");
		pia_addr(x"D302", "00");
		pia_addr(x"D303", "01");
		cfg(CHIP_PIA_A1_1, RAM_NONE, 0, 0, EMPTY_FF);
		pia_addr(x"D300", "10");
		pia_addr(x"D301", "11");
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "11");

		---------------------------------------------------------------
		-- "from 30 s" is F_PIA_LATE = 30 on the seconds counter;
		-- CYCLES_PER_SECOND = 4 here, so the 120th pulse
		start_case("pia_a1_late");
		cfg(CHIP_PIA_A1_0_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ADDR <= x"D302";
		pulses(119, true, "10");
		pia_addr(x"D302", "10");
		pulses(1, false, "10");
		pia_addr(x"D302", "00");
		pia_addr(x"D303", "01");
		reset;
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "11");
		cfg(CHIP_PIA_A1_1_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ADDR <= x"D300";
		pulses(119, true, "00");
		pia_addr(x"D300", "00");
		pulses(1, false, "00");
		pia_addr(x"D300", "10");
		-- beyond the brief: the field's own value counts, not only "not 0";
		-- and A0 is held at once while A1 waits
		set_faults(f2(F_PIA_SEL, 16#0E#, F_PIA_LATE, 1));     -- A1 at 1 from 1 s, A0 at 0
		reset;
		ADDR <= x"D301";
		pulses(3, true, "00");
		pulses(1, false, "00");
		pia_addr(x"D301", "10");

		---------------------------------------------------------------
		start_case("pia_a1_late_counts_enable_only");
		cfg(CHIP_PIA_A1_0_LATE, RAM_NONE, 0, 0, EMPTY_FF);
		reset;
		ENABLE_179 <= '0';
		clocks(1000);
		pia_addr(x"D302", "10");

		---------------------------------------------------------------
		start_case("gtia_coll");
		cfg(CHIP_GTIA_COLL, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D000", SRC_OTHER, x"FF", x"F0");
		rd(x"D00F", SRC_OTHER, x"FF", x"F0");
		rd(x"D020", SRC_OTHER, x"FF", x"F0");
		rd(x"D0EF", SRC_OTHER, x"FF", x"F0");
		rd(x"D010", SRC_OTHER, x"FF", x"FF");
		rd(x"D01F", SRC_OTHER, x"FF", x"FF");
		-- (fix round 1, FR7) DATA_IN and $F0, not a fixed $F0
		rd(x"D000", SRC_OTHER, x"A5", x"A0");

		---------------------------------------------------------------
		start_case("vcount");
		cfg(CHIP_VCOUNT_0, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"00");
		rd(x"D41B", SRC_OTHER, x"37", x"00");
		rd(x"D4FB", SRC_OTHER, x"37", x"00");
		rd(x"D40A", SRC_OTHER, x"37", x"37");
		cfg(CHIP_VCOUNT_200, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"C8");
		cfg(CHIP_VCOUNT_TOP128, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"37");
		rd(x"D40B", SRC_OTHER, x"80", x"80");
		rd(x"D40B", SRC_OTHER, x"81", x"80");
		rd(x"D40B", SRC_OTHER, x"9B", x"80");

		---------------------------------------------------------------
		start_case("cart_byte");
		cfg(CHIP_CART_BYTE, RAM_NONE, 0, 0, EMPTY_FF);
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
		varies(x"BEFF", SRC_CART, x"FF", 256);
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE + 1, 23));
		rd(x"BF00", SRC_CART, x"FF", x"FF");
		-- (fix round 1) the same $BEFF in another bank is a plain read: the
		-- byte must stay in bank 21 (banks 0-2 are romsum-checked on entry)
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE - 16#2000#, 23));   -- bank 20
		rd(x"BEFF", SRC_CART, x"FF", x"FF");
		CART_OFFSET <= std_logic_vector(to_unsigned(16#01EFF#, 23));              -- bank 0
		rd(x"BEFF", SRC_CART, x"FF", x"FF");
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
		rd(x"BEFF", SRC_RAM, x"FF", x"FF");
		CART_OFFSET <= (others => '0');

		---------------------------------------------------------------
		-- v0.6: a data bit stuck in the third extra bank (RAM bank 5: F_RAM_STUCK_AT bit 4). The decoder
		-- tags an extra bank's byte READ_XRAM "01", the third bank's "11", with READ_SOURCE "other"
		start_case("x_stuck_one");
		cfg(0, RAM_STUCK0, 5, 4, EMPTY_FF);
		rdx("11", x"4000", SRC_OTHER, x"FF", x"EF");
		rdx("11", x"7FFF", SRC_OTHER, x"FF", x"EF");
		rdx("01", x"4000", SRC_OTHER, x"FF", x"FF");      -- another extra bank
		rdx("00", x"4000", SRC_RAM, x"FF", x"FF");        -- main RAM
		rdx("11", x"5000", SRC_OSROM, x"FF", x"FF");      -- the self-test over the open window: the ROM's byte
		rdx("11", x"4000", SRC_EMPTY, x"FF", x"FF");      -- an empty read is no bank's
		READ_XRAM <= "11";
		rd_antic(x"4000", SRC_OTHER, x"FF", x"EF");       -- ANTIC in the bank
		READ_XRAM <= "00";
		rd(x"D20A", SRC_OTHER, x"FF", x"FF");             -- a chip
		cfg(0, RAM_STUCK1, 5, 0, EMPTY_FF);
		rdx("11", x"4000", SRC_OTHER, x"00", x"01");
		rdx("01", x"4000", SRC_OTHER, x"00", x"00");

		-- every extra bank (RAM bank 6: bit 5), and no main bank
		start_case("x_stuck_all");
		cfg(0, RAM_STUCK1, 6, 7, EMPTY_FF);
		rdx("01", x"4000", SRC_OTHER, x"00", x"80");
		rdx("11", x"4000", SRC_OTHER, x"00", x"80");
		rdx("01", x"C123", SRC_OTHER, x"00", x"80");      -- a Mosaic 4K bank of the Incognito
		rdx("00", x"4000", SRC_RAM, x"00", x"00");
		rdx("00", x"0000", SRC_RAM, x"00", x"00");
		cfg(0, RAM_STUCK0, 6, 0, EMPTY_FF);
		rdx("01", x"4000", SRC_OTHER, x"FF", x"FE");
		rdx("11", x"4000", SRC_OTHER, x"FF", x"FE");

		-- v0.9, "Exp RAM Weak Power": a read of the added RAM (an extra bank's, or "10", a 400/800 memory board's
		-- above 16K) takes one wrong bit, LFSR(11:9), when LFSR(29:12) is all 0: 1 read in 2^18. Nothing else does
		start_case("x_weak_power");
		cfg(0, RAM_NONE, 0, 0, EMPTY_FF);
		rdx("10", x"8000", SRC_RAM, x"5A", x"5A");
		set_faults(f1(F_FLAGS1, 2**B_WEAK_POWER));
		CPU_READY <= '1'; CPU_WRITE_N <= '1'; ADDR <= x"4000"; DATA_IN <= x"5A";
		READ_XRAM <= "01"; READ_SOURCE <= SRC_OTHER;
		nflip := 0;
		for i in 1 to 2**20 loop                          -- (about 4 draws)
			wait until falling_edge(clk);
			if lfsr_model(29 downto 12) = "000000000000000000" then
				nflip := nflip + 1;
				r8 := x"5A";
				r8(to_integer(unsigned(lfsr_model(11 downto 9)))) := not r8(to_integer(unsigned(lfsr_model(11 downto 9))));
				for k in 0 to 7 loop                      -- the added RAM: the third bank, another, a memory board
					case k is
						when 0 => READ_XRAM <= "11"; READ_SOURCE <= SRC_OTHER;
						when 1 => READ_XRAM <= "10"; READ_SOURCE <= SRC_RAM;
						when 2 => READ_XRAM <= "01"; READ_SOURCE <= SRC_OTHER;
						when 3 => READ_XRAM <= "00"; READ_SOURCE <= SRC_RAM;      -- not: the machine's own RAM,
						when 4 => READ_XRAM <= "00"; READ_SOURCE <= SRC_OTHER;    -- a chip,
						when 5 => READ_XRAM <= "11"; READ_SOURCE <= SRC_OSROM;    -- a ROM over the window,
						when 6 => READ_XRAM <= "10"; READ_SOURCE <= SRC_CART;     -- a cartridge over the board's RAM,
						when others => READ_XRAM <= "10"; READ_SOURCE <= SRC_OTHER;   -- BASIC there
					end case;
					wait for 1 ps;
					assert (k <= 2 and DATA_OUT = r8) or (k > 2 and DATA_OUT = x"5A")
						report cname.all & ": source " & natural'image(k) & " read " & hex(DATA_OUT) severity error;
				end loop;
				READ_XRAM <= "01"; READ_SOURCE <= SRC_OTHER;
			else
				assert DATA_OUT = x"5A" report cname.all & ": a wrong bit without the draw" severity error;
			end if;
		end loop;
		assert nflip >= 1 and nflip <= 12 report cname.all & ": " & natural'image(nflip) & " draws in 2^20" severity error;
		wait until rising_edge(clk);
		READ_XRAM <= "00";
		bus_idle;

		-- "Bank missing" there: the read is empty
		start_case("x_missing");
		cfg(0, RAM_MISSING, 5, 0, EMPTY_FF);
		rdx("11", x"4000", SRC_OTHER, x"12", x"FF");
		rdx("01", x"4000", SRC_OTHER, x"12", x"12");
		rdx("00", x"4000", SRC_RAM, x"12", x"12");
		cfg(0, RAM_MISSING, 6, 0, EMPTY_LAST_BUS);
		wr(x"D01A", x"33");
		rdx("01", x"4000", SRC_OTHER, x"12", x"33");
		wr(x"D01A", x"34");
		rdx("11", x"4000", SRC_OTHER, x"12", x"34");
		rdx("00", x"8000", SRC_RAM, x"12", x"12");

		-- a file's own mix: main bank 2 and the third extra bank share the masks; a hole in every extra bank
		start_case("x_file_bits");
		set_faults(f2(F_RAM_STUCK_AT, 16#12#, F_RAM_STUCK0, 16#81#));
		rdx("00", x"4000", SRC_RAM, x"FF", x"7E");
		rdx("11", x"4000", SRC_OTHER, x"FF", x"7E");
		rdx("01", x"4000", SRC_OTHER, x"FF", x"FF");
		rdx("00", x"0000", SRC_RAM, x"FF", x"FF");
		set_faults(f3(F_RAM_MISSING, 16#20#, F_RAM_STUCK_AT, 16#20#, F_RAM_STUCK1, 16#01#));   -- order: empty, then stuck
		rdx("01", x"4000", SRC_OTHER, x"12", x"FF");
		set_faults(f3(F_RAM_MISSING, 16#20#, F_RAM_STUCK_AT, 16#20#, F_RAM_STUCK0, 16#01#));
		rdx("01", x"4000", SRC_OTHER, x"12", x"FE");
		-- the flaky group is the main banks' alone: its bits 4, 5 are no file's (byte_mask), and do nothing
		set_faults(f2(F_RAM_FLAKY_AT, 16#30#, F_RAM_FLAKY, 16#FF#));
		for i in 1 to 64 loop
			rdx("11", x"4000", SRC_OTHER, x"5A", x"5A");
		end loop;

		-- v0.6: the MMU's six (chip 26-31; F_MMU): port B as the MMU sees it, bit n of the byte holding
		-- bit n, 0 and 2 at 1, the rest at 0; the byte itself goes out for the decoder's bank registers
		start_case("mmu_portb");
		cfg(CHIP_BANK_SEL, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"00", x"04");  portb(x"FF", x"FF");  portb(x"E3", x"E7");  portb(x"EB", x"EF");
		assert PB_STUCK = x"04" report cname.all & ": PB_STUCK " & hex(PB_STUCK) & ", not $04" severity error;
		cfg(CHIP_BANK_OPEN, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"FF", x"EF");  portb(x"00", x"00");  portb(x"B3", x"A3");
		assert PB_STUCK = x"10" report cname.all & ": PB_STUCK " & hex(PB_STUCK) & ", not $10" severity error;
		cfg(CHIP_ANTIC_BANK, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"FF", x"DF");  portb(x"00", x"00");
		cfg(CHIP_OS_IN, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"FE", x"FF");  portb(x"00", x"01");  portb(x"FF", x"FF");
		cfg(CHIP_BASIC_IN, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"FF", x"FD");  portb(x"00", x"00");
		cfg(CHIP_SELFTEST_IN, RAM_NONE, 0, 0, EMPTY_FF);
		portb(x"FF", x"7F");  portb(x"00", x"00");
		assert PB_STUCK = x"80" report cname.all & ": PB_STUCK " & hex(PB_STUCK) & ", not $80" severity error;
		PORTB_IN <= x"FF";
		-- nothing else moves; the core's own empty reads are on F_EMPTY's model, as with any fault
		taps_both("self-test stays in", T_PORTB);
		rd(x"D301", SRC_OTHER, x"A5", x"A5");
		rd(x"5000", SRC_OSROM, x"A5", x"A5");
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		-- a file's byte with all six; and with N5, PB0 low: low wins there
		set_faults(f1(F_MMU, 16#B7#));
		portb(x"FF", x"4D");  portb(x"00", x"05");  portb(x"4A", x"4D");
		assert PB_STUCK = x"B7" report cname.all & ": PB_STUCK " & hex(PB_STUCK) & ", not $B7" severity error;
		set_faults(f2(F_MMU, 16#01#, F_FLAGS1, 16#08#));
		portb(x"FF", x"FE");  portb(x"00", x"00");
		PORTB_IN <= x"FF";

		---------------------------------------------------------------
		start_case("both_slots");
		cfg(CHIP_POKEY_OUT, RAM_STUCK0, 2, 4, EMPTY_FF);
		rd(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"D200", SRC_OTHER, x"55", x"FF");
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		start_case("last_bus_faulted");
		cfg(CHIP_VCOUNT_0, RAM_MISSING, 1, 0, EMPTY_LAST_BUS);
		rd(x"D40B", SRC_OTHER, x"37", x"00");
		rd(x"0000", SRC_RAM, x"12", x"00");

		---------------------------------------------------------------
		-- (Part B Task 1's review) the vector driven directly, in ways no
		-- menu pick gives. The rule for a data bit in both F_RAM_STUCK0 and
		-- F_RAM_STUCK1: it reads 1 ("at 1" wins). flt.py never writes such
		-- a file (ruling PB26); the core takes a hand-made one this way.
		start_case("vector_direct");
		-- a stuck mask over two banks and two bits: banks 1 and 3, D0 and D5 at 0
		wv := with_byte(Z, F_EMPTY, EMPTY_FF);
		wv := with_byte(wv, F_RAM_STUCK_AT, 16#05#);
		wv := with_byte(wv, F_RAM_STUCK0, 16#21#);
		FAULTS <= wv;
		clocks(3);
		rd(x"0000", SRC_RAM, x"FF", x"DE");
		rd(x"3FFF", SRC_RAM, x"FF", x"DE");
		rd(x"8000", SRC_RAM, x"FF", x"DE");
		rd(x"BFFF", SRC_RAM, x"A5", x"84");
		rd(x"4000", SRC_RAM, x"FF", x"FF");
		rd(x"C000", SRC_RAM, x"FF", x"FF");
		rd(x"0000", SRC_OTHER, x"FF", x"FF");
		-- a bit in both masks reads 1: D3 here; D4 only at 0, D6 only at 1
		wv := with_byte(Z, F_EMPTY, EMPTY_FF);
		wv := with_byte(wv, F_RAM_STUCK_AT, 16#01#);
		wv := with_byte(wv, F_RAM_STUCK0, 16#18#);
		wv := with_byte(wv, F_RAM_STUCK1, 16#48#);
		FAULTS <= wv;
		clocks(3);
		rd(x"0000", SRC_RAM, x"FF", x"EF");
		rd(x"0000", SRC_RAM, x"00", x"48");
		rd(x"0000", SRC_RAM, x"B7", x"EF");
		rd(x"4000", SRC_RAM, x"00", x"00");
		-- a multi-bit OS flaky mask: D2, D5 and D7 at $E000 invert together or not at all
		wv := with_byte(Z, F_EMPTY, EMPTY_FF);
		wv := with_byte(wv, F_OS_FLAKY_AT, 16#04#);
		wv := with_byte(wv, F_OS_FLAKY, 16#A4#);
		FAULTS <= wv;
		clocks(3);
		flaky_reads(x"E123", SRC_OSROM, x"00", 256, x"A4", nflip);
		assert nflip >= 77 and nflip <= 179
			report cname.all & ": 256 x rd($E123, OSROM, $00): $A4 came " & integer'image(nflip)
			       & " times, not 77 to 179"
			severity error;
		flaky_reads(x"E123", SRC_OSROM, x"FF", 64, x"A4", nflip);
		assert nflip >= 1
			report cname.all & ": 64 x rd($E123, OSROM, $FF) never gave $5B" severity error;
		for i in 1 to 64 loop
			rd(x"F123", SRC_OSROM, x"00", x"00");
		end loop;
		-- A0 and A1 held together at different levels
		wv := with_byte(Z, F_EMPTY, EMPTY_FF);
		FAULTS <= with_byte(wv, F_PIA_SEL, 16#0B#);       -- A1 at 0, A0 at 1
		clocks(3);
		pia_addr(x"D300", "01");
		pia_addr(x"D301", "01");
		pia_addr(x"D302", "01");
		pia_addr(x"D303", "01");
		FAULTS <= with_byte(wv, F_PIA_SEL, 16#0E#);       -- A1 at 1, A0 at 0
		clocks(3);
		pia_addr(x"D300", "10");
		pia_addr(x"D301", "10");
		pia_addr(x"D302", "10");
		pia_addr(x"D303", "10");

		---------------------------------------------------------------
		-- Part B Task 4: the new read faults. ATARI800MODE '1' and
		-- F_EMPTY = 2 ($FF) unless a case says otherwise.
		start_case("n1_ram_masks");
		set_faults(f2(F_RAM_STUCK_AT, 16#06#, F_RAM_STUCK0, 16#0F#));
		rd(x"4000", SRC_RAM, x"FF", x"F0");
		rd(x"8000", SRC_RAM, x"FF", x"F0");
		rd(x"0000", SRC_RAM, x"FF", x"FF");
		rd(x"C000", SRC_RAM, x"FF", x"FF");
		rd_antic(x"4000", SRC_RAM, x"FF", x"F0");
		set_faults(f3(F_RAM_STUCK_AT, 16#06#, F_RAM_STUCK0, 16#0F#, F_RAM_STUCK1, 16#C0#));
		rd(x"4000", SRC_RAM, x"00", x"C0");

		---------------------------------------------------------------
		start_case("n1_hole_and_stuck");
		set_faults(f3(F_RAM_MISSING, 16#01#, F_RAM_STUCK_AT, 16#02#, F_RAM_STUCK0, 16#10#));
		rd(x"0100", SRC_RAM, x"12", x"FF");
		rd(x"4000", SRC_RAM, x"FF", x"EF");
		rd(x"8000", SRC_RAM, x"FF", x"FF");

		---------------------------------------------------------------
		start_case("order_empty_then_stuck");
		set_faults(f3(F_RAM_MISSING, 16#01#, F_RAM_STUCK_AT, 16#01#, F_RAM_STUCK0, 16#01#));
		rd(x"0000", SRC_RAM, x"12", x"FE");

		---------------------------------------------------------------
		start_case("n2_cart_stuck");
		set_faults(f2(F_CART_STUCK0, 16#01#, F_CART_STUCK1, 16#80#));
		rd(x"A000", SRC_CART, x"55", x"D4");
		rd(x"A000", SRC_RAM, x"55", x"55");
		rd(x"E000", SRC_OSROM, x"55", x"55");

		---------------------------------------------------------------
		start_case("n2_os_stuck");
		set_faults(f1(F_OS_STUCK0, 16#02#));
		rd(x"E000", SRC_OSROM, x"FF", x"FD");
		rd(x"5000", SRC_OSROM, x"FF", x"FD");   -- the self-test's window: every OS ROM read
		rd(x"A000", SRC_CART, x"FF", x"FF");
		rd(x"E000", SRC_RAM, x"FF", x"FF");
		-- beyond the brief: the "at 1" mask
		set_faults(f1(F_OS_STUCK1, 16#40#));
		rd(x"E000", SRC_OSROM, x"00", x"40");
		rd(x"E000", SRC_OTHER, x"00", x"00");

		---------------------------------------------------------------
		start_case("n2_bus_stuck");
		set_faults(f1(F_BUS_STUCK1, 16#04#));
		rd(x"1000", SRC_RAM, x"00", x"04");
		rd(x"E000", SRC_OSROM, x"00", x"04");
		rd(x"A000", SRC_CART, x"00", x"04");
		rd(x"D20A", SRC_OTHER, x"00", x"04");
		rd_antic(x"1000", SRC_RAM, x"00", x"04");
		set_faults(f1(F_BUS_STUCK0, 16#04#));
		rd(x"C000", SRC_EMPTY, x"C0", x"FB");   -- an empty read, then the stuck line
		rd(x"1000", SRC_RAM, x"FF", x"FB");

		---------------------------------------------------------------
		-- beyond the brief: a bit in both masks of a pair reads 1, in every
		-- pair, as vector_direct pins for the RAM's (flt.py says so of all
		-- four); and the bus pair, applied last, beats a source's pair
		start_case("stuck_pairs");
		set_faults(f2(F_OS_STUCK0, 16#0C#, F_OS_STUCK1, 16#18#));       -- D3 in both
		rd(x"E000", SRC_OSROM, x"FF", x"FB");
		rd(x"E000", SRC_OSROM, x"00", x"18");
		set_faults(f2(F_CART_STUCK0, 16#0C#, F_CART_STUCK1, 16#18#));
		rd(x"A000", SRC_CART, x"FF", x"FB");
		rd(x"A000", SRC_CART, x"00", x"18");
		set_faults(f2(F_BUS_STUCK0, 16#0C#, F_BUS_STUCK1, 16#18#));
		rd(x"1000", SRC_RAM, x"FF", x"FB");
		rd(x"D20A", SRC_OTHER, x"00", x"18");
		set_faults(f2(F_CART_STUCK1, 16#01#, F_BUS_STUCK0, 16#01#));
		rd(x"A000", SRC_CART, x"FF", x"FE");
		set_faults(f2(F_CART_STUCK0, 16#01#, F_BUS_STUCK1, 16#01#));
		rd(x"A000", SRC_CART, x"00", x"01");
		set_faults(f4(F_RAM_STUCK_AT, 16#01#, F_RAM_STUCK1, 16#01#, F_BUS_STUCK0, 16#01#, F_OS_STUCK1, 16#02#));
		rd(x"0000", SRC_RAM, x"FF", x"FE");     -- the bus's "at 0" over the RAM's "at 1"; the OS mask not on RAM
		rd(x"E000", SRC_OSROM, x"00", x"02");

		---------------------------------------------------------------
		start_case("n3_cart_open");
		set_faults(f1(F_CART_OPEN, 16#81#));
		rd(x"A000", SRC_CART, x"00", x"81");
		rd(x"A000", SRC_RAM, x"00", x"00");
		set_faults(f2(F_CART_OPEN, 16#81#, F_EMPTY, EMPTY_RANDOM));
		acc1 := x"00";
		acc0 := x"00";
		for i in 1 to 256 loop
			rd_sample(x"A000", SRC_CART, x"00", false, r8);
			acc1 := acc1 or r8;
			acc0 := acc0 or not r8;
			clocks(2);
		end loop;
		assert acc1 = x"81" and acc0 = x"FF"
			report cname.all & ": 256 x rd($A000, CART, $00): bits seen 1: " & hex(acc1) & " (expected $81), bits seen 0: "
			       & hex(acc0) & " (expected $FF)"
			severity error;
		-- beyond the brief: an open line, then a stuck one
		set_faults(f2(F_CART_OPEN, 16#81#, F_CART_STUCK0, 16#01#));
		rd(x"A000", SRC_CART, x"00", x"80");

		---------------------------------------------------------------
		start_case("n3_cart_byte_field");
		set_faults(f4(F_FLAGS1, 16#40#, F_CART_BYTE, 16#45#, F_CART_BYTE + 1, 16#23#, F_CART_BYTE + 2, 16#01#));
		CART_OFFSET <= std_logic_vector(to_unsigned(16#012345#, 23));
		varies(x"A345", SRC_CART, x"FF", 256);
		rd(x"A345", SRC_RAM, x"FF", x"FF");
		CART_OFFSET <= std_logic_vector(to_unsigned(CART_BYTE, 23));
		rd(x"BEFF", SRC_CART, x"FF", x"FF");
		-- beyond the brief: every bit of the offset counts
		for b in 0 to 22 loop
			r23 := std_logic_vector(to_unsigned(16#012345#, 23));
			r23(b) := not r23(b);
			CART_OFFSET <= r23;
			rd(x"A345", SRC_CART, x"FF", x"FF");
		end loop;
		CART_OFFSET <= (others => '0');

		---------------------------------------------------------------
		start_case("n4_trig3");
		ATARI800MODE <= '0';
		set_faults(f1(F_FLAGS1, 16#04#));
		rd(x"D013", SRC_OTHER, x"FF", x"FE");
		rd(x"D033", SRC_OTHER, x"FF", x"FE");
		rd(x"D012", SRC_OTHER, x"FF", x"FF");
		rd(x"D003", SRC_OTHER, x"FF", x"FF");   -- beyond the brief: ADDR(4) counts
		rd(x"D113", SRC_OTHER, x"FF", x"FF");   -- and the page
		rd(x"D013", SRC_OTHER, x"00", x"00");
		ATARI800MODE <= '1';
		clocks(1);
		rd(x"D013", SRC_OTHER, x"FF", x"FF");
		-- (ruling PB16) any flag puts the core's own empty reads on F_EMPTY's model
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		start_case("n10_ram_flaky_late");
		set_faults(f4(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#, F_RAM_FLAKY_START, 2, F_RAM_FLAKY_START + 1, 0));
		reset;
		pulses(7, false, "00");
		for i in 1 to 64 loop
			rd(x"1000", SRC_RAM, x"00", x"00");
		end loop;
		pulses(1, false, "00");
		flaky_reads(x"1000", SRC_RAM, x"00", 256, x"20", nflip);
		assert nflip >= 77 and nflip <= 179
			report cname.all & ": 256 x rd($1000, RAM, $00): $20 came " & integer'image(nflip) & " times, not 77 to 179"
			severity error;
		for i in 1 to 64 loop
			rd(x"4000", SRC_RAM, x"00", x"00");
		end loop;
		for i in 1 to 64 loop
			rd(x"1000", SRC_OTHER, x"00", x"00");   -- beyond the brief: base RAM reads only
		end loop;
		reset;
		for i in 1 to 64 loop
			rd(x"1000", SRC_RAM, x"00", x"00");
		end loop;
		-- START = 0: flaky with no pulse at all
		set_faults(f2(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#));
		reset;
		flaky_reads(x"1000", SRC_RAM, x"00", 256, x"20", nflip);
		assert nflip >= 77 and nflip <= 179
			report cname.all & ": START 0: 256 x rd($1000, RAM, $00): $20 came " & integer'image(nflip)
			       & " times, not 77 to 179"
			severity error;
		-- beyond the brief: the inversion acts on the read's result, here a
		-- missing bank's $FF (DATA_IN $FF stands in for it in flaky_reads)
		set_faults(f3(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#, F_RAM_MISSING, 16#01#));
		flaky_reads(x"1000", SRC_RAM, x"FF", 256, x"20", nflip);
		assert nflip >= 77 and nflip <= 179
			report cname.all & ": a missing bank: $DF came " & integer'image(nflip) & " times, not 77 to 179"
			severity error;
		for i in 1 to 64 loop
			rd_sample(x"1000", SRC_RAM, x"12", false, r8);
			assert r8 = x"FF" or r8 = x"DF"
				report cname.all & ": rd($1000, RAM, $12) in a missing, flaky bank: expected $FF or $DF, saw " & hex(r8)
				severity error;
			clocks(2);
		end loop;

		---------------------------------------------------------------
		start_case("n10_counts_enable_only");
		set_faults(f4(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#, F_RAM_FLAKY_START, 2, F_RAM_FLAKY_START + 1, 0));
		reset;
		ENABLE_179 <= '0';
		clocks(1000);
		for i in 1 to 64 loop
			rd(x"1000", SRC_RAM, x"00", x"00");
		end loop;

		---------------------------------------------------------------
		-- beyond the brief: the start is 16 bits (256 s = 1024 pulses, where
		-- an 8-bit compare would start at once), and the seconds counter
		-- stops at 65535 (262140 pulses) instead of wrapping to 0
		start_case("n10_seconds_16_bits");
		set_faults(f4(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#, F_RAM_FLAKY_START, 0, F_RAM_FLAKY_START + 1, 1));
		reset;
		fast_pulses(1023);
		clocks(2);
		for i in 1 to 64 loop
			rd(x"1000", SRC_RAM, x"00", x"00");
		end loop;
		fast_pulses(1);
		clocks(2);
		flaky_reads(x"1000", SRC_RAM, x"00", 64, x"20", nflip);
		assert nflip >= 1
			report cname.all & ": START 256: never flaky after 1024 pulses" severity error;
		set_faults(f4(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#20#, F_RAM_FLAKY_START, 16#FF#, F_RAM_FLAKY_START + 1, 16#FF#));
		reset;
		fast_pulses(262139);
		clocks(2);
		for i in 1 to 64 loop
			rd(x"1000", SRC_RAM, x"00", x"00");
		end loop;
		fast_pulses(1);
		clocks(2);
		flaky_reads(x"1000", SRC_RAM, x"00", 64, x"20", nflip);
		assert nflip >= 1
			report cname.all & ": START 65535: never flaky after 262140 pulses" severity error;
		fast_pulses(1000);                       -- 250 s more: still 65535
		clocks(2);
		flaky_reads(x"1000", SRC_RAM, x"00", 64, x"20", nflip);
		assert nflip >= 1
			report cname.all & ": START 65535: not flaky 1000 pulses after 65535 s (the counter wrapped)" severity error;

		---------------------------------------------------------------
		start_case("n11_noise");
		set_faults(f1(F_NOISE, 2));
		acc1 := x"00";
		nflip := 0;
		for i in 1 to 4096 loop
			rd_sample(x"E000", SRC_OSROM, x"00", false, r8);
			assert ones_in(r8) <= 1
				report cname.all & ": read " & integer'image(i) & ", rd($E000, OSROM, $00) saw " & hex(r8)
				       & ": more than one bit flipped"
				severity error;
			if r8 /= x"00" then
				nflip := nflip + 1;
			end if;
			acc1 := acc1 or r8;
			clocks(2);
		end loop;
		assert nflip >= 700 and nflip <= 1350
			report cname.all & ": F_NOISE 2: " & integer'image(nflip) & " of 4096 reads flipped, not 700 to 1350"
			severity error;
		assert acc1 = x"FF"
			report cname.all & ": F_NOISE 2: bits never flipped: " & hex(not acc1) severity error;
		set_faults(f2(F_NOISE, 1, F_BUS_STUCK0, 16#FF#));
		for i in 1 to 256 loop
			rd(x"E000", SRC_OSROM, x"FF", x"00");
			clocks(2);
		end loop;
		-- beyond the brief: on any read, whatever its source; and the rate
		-- halves with each step of n (n = 4: 1 in 16; n = 15: 1 in 32768)
		set_faults(f1(F_NOISE, 1));
		for src in 0 to 4 loop
			nflip := 0;
			for i in 1 to 64 loop
				rd_sample(x"1000", std_logic_vector(to_unsigned(src, 3)), x"FF", false, r8);
				if r8 /= x"FF" then
					nflip := nflip + 1;
				end if;
				clocks(2);
			end loop;
			assert nflip >= 1
				report cname.all & ": F_NOISE 1: READ_SOURCE " & integer'image(src) & " never flipped in 64 reads"
				severity error;
		end loop;
		set_faults(f1(F_NOISE, 4));
		nflip := 0;
		for i in 1 to 4096 loop
			rd_sample(x"E000", SRC_OSROM, x"00", false, r8);
			if r8 /= x"00" then
				nflip := nflip + 1;
			end if;
			clocks(2);
		end loop;
		assert nflip >= 160 and nflip <= 360
			report cname.all & ": F_NOISE 4: " & integer'image(nflip) & " of 4096 reads flipped, not 160 to 360"
			severity error;
		set_faults(f1(F_NOISE, 15));
		nflip := 0;
		for i in 1 to 4096 loop
			rd_sample(x"E000", SRC_OSROM, x"00", false, r8);
			if r8 /= x"00" then
				nflip := nflip + 1;
			end if;
			clocks(2);
		end loop;
		assert nflip <= 4
			report cname.all & ": F_NOISE 15: " & integer'image(nflip) & " of 4096 reads flipped, more than 4"
			severity error;

		---------------------------------------------------------------
		-- beyond the brief: a file can set what the menu's one chip slot
		-- never set together. Each register's fault keeps its own value.
		start_case("independent_fields");
		-- RANDOM $FF, the PIA's DDRs $FF, the cartridge byte, VCOUNT at 200
		set_faults(f3(F_FLAGS0, 16#22#, F_FLAGS1, 16#40#, F_VCOUNT, 2));
		reset;
		rd(x"D20A", SRC_OTHER, x"5A", x"FF");
		rd(x"D300", SRC_OTHER, x"12", x"FF");
		rd(x"D40B", SRC_OTHER, x"37", x"C8");
		for i in 1 to 16 loop
			rd(x"D40B", SRC_OTHER, x"37", x"C8");
			rd(x"D20A", SRC_OTHER, x"5A", x"FF");
			clocks(2);
		end loop;
		-- VCOUNT at 0 beside them
		set_faults(f3(F_FLAGS0, 16#22#, F_FLAGS1, 16#40#, F_VCOUNT, 1));
		rd(x"D40B", SRC_OTHER, x"37", x"00");
		rd(x"D20A", SRC_OTHER, x"5A", x"FF");
		rd(x"D301", SRC_OTHER, x"12", x"FF");
		-- and the collisions, TRIG3 and VCOUNT's top beside a stuck bus line
		ATARI800MODE <= '0';
		set_faults(f4(F_FLAGS0, 16#40#, F_FLAGS1, 16#04#, F_VCOUNT, 3, F_BUS_STUCK1, 16#80#));
		rd(x"D000", SRC_OTHER, x"7F", x"F0");
		rd(x"D013", SRC_OTHER, x"7F", x"FE");
		rd(x"D40B", SRC_OTHER, x"37", x"B7");
		rd(x"D40B", SRC_OTHER, x"9B", x"80");
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		-- beyond the brief: which LFSR bits each fault uses (fixed, so the
		-- faults stay independent): a random byte is 7:0, a flaky bit
		-- inverts when bit 8 is 1, the noise's bit number is 11:9 and its
		-- draw is 30:16. Every read is checked against lfsr_model.
		start_case("lfsr_bits");
		set_faults(f1(F_NOISE, 3));
		nflip := 0;
		for i in 1 to 2048 loop
			rd_lfsr(x"1000", SRC_RAM, x"00", 0, 3, x"00", nflip);
			rd_lfsr(x"E000", SRC_OSROM, x"FF", 0, 3, x"00", nflip);
		end loop;
		assert nflip >= 384 and nflip <= 640
			report cname.all & ": F_NOISE 3: the model flipped " & integer'image(nflip) & " of 4096 reads, not 384 to 640"
			severity error;
		set_faults(f1(F_NOISE, 9));
		nflip := 0;
		for i in 1 to 16384 loop
			rd_lfsr(x"1000", SRC_RAM, x"00", 0, 9, x"00", nflip);
		end loop;
		assert nflip >= 12 and nflip <= 60
			report cname.all & ": F_NOISE 9: the model flipped " & integer'image(nflip) & " of 16384 reads, not 12 to 60"
			severity error;
		set_faults(f1(F_NOISE, 15));
		nflip := 0;
		for i in 1 to 16384 loop
			rd_lfsr(x"1000", SRC_RAM, x"00", 0, 15, x"00", nflip);
		end loop;
		-- the RAM flaky group (START 0) and the OS flaky group: bit 8
		set_faults(f4(F_RAM_FLAKY_AT, 16#02#, F_RAM_FLAKY, 16#81#, F_OS_FLAKY_AT, 16#08#, F_OS_FLAKY, 16#18#));
		reset;
		clocks(2);
		nflip := 0;
		for i in 1 to 512 loop
			rd_lfsr(x"4000", SRC_RAM, x"3C", 1, 0, x"81", nflip);
			rd_lfsr(x"F000", SRC_OSROM, x"3C", 1, 0, x"18", nflip);
		end loop;
		assert nflip >= 384 and nflip <= 640
			report cname.all & ": the flaky groups: the model flipped " & integer'image(nflip) & " of 1024 reads"
			severity error;
		-- the cartridge byte and a random empty read: bits 7:0
		set_faults(f4(F_FLAGS1, 16#40#, F_CART_BYTE, 16#45#, F_RAM_MISSING, 16#01#, F_EMPTY, EMPTY_RANDOM));
		CART_OFFSET <= std_logic_vector(to_unsigned(16#000045#, 23));
		for i in 1 to 256 loop
			rd_lfsr(x"A045", SRC_CART, x"3C", 2, 0, x"00", nflip);
			rd_lfsr(x"1000", SRC_RAM, x"3C", 2, 0, x"00", nflip);
			rd_lfsr(x"C000", SRC_EMPTY, x"3C", 2, 0, x"00", nflip);
		end loop;
		CART_OFFSET <= (others => '0');

		---------------------------------------------------------------
		-- beyond the brief: the inversions come before the open lines and
		-- before a source's stuck mask, not only before the bus's
		start_case("order_inversions_first");
		set_faults(f2(F_NOISE, 1, F_OS_STUCK0, 16#FF#));
		for i in 1 to 256 loop
			rd(x"E000", SRC_OSROM, x"FF", x"00");
		end loop;
		set_faults(f2(F_NOISE, 1, F_CART_OPEN, 16#FF#));
		for i in 1 to 256 loop
			rd(x"A000", SRC_CART, x"00", x"FF");
		end loop;
		set_faults(f4(F_RAM_FLAKY_AT, 16#01#, F_RAM_FLAKY, 16#FF#, F_RAM_STUCK_AT, 16#01#, F_RAM_STUCK1, 16#F0#));
		reset;
		clocks(2);
		flaky_reads(x"1000", SRC_RAM, x"F0", 256, x"0F", nflip);    -- D7-D4 stuck at 1 ($F0 or $FF); D3-D0 still flaky
		assert nflip >= 77 and nflip <= 179
			report cname.all & ": flaky under a stuck mask: $FF came " & integer'image(nflip) & " times, not 77 to 179"
			severity error;

		---------------------------------------------------------------
		-- N5: PORTB bit 0 held low: the MMU sees PB0 = 0, the OS ROM out
		start_case("n5_pb0");
		set_faults(f1(F_FLAGS1, 16#08#));
		portb(x"FF", x"FE");
		portb(x"01", x"00");
		portb(x"B2", x"B2");
		PORTB_IN <= x"FF";
		-- beyond the brief: nothing else moves; (ruling PB16) but the core's
		-- own empty reads are on F_EMPTY's model, as with any flag
		taps_both("PB0 low", T_PORTB);
		rd(x"D300", SRC_OTHER, x"FF", x"FF");
		rd(x"D301", SRC_OTHER, x"A5", x"A5");
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		-- N6: GTIA not there: its page reads empty, its writes are lost,
		-- no colour, the speaker at rest, which is '0' (ruling PB9:
		-- GTIA_SOUND = not CONSOL_OUT(3), and gtia.vhdl resets
		-- consol_output_reg to all '1')
		start_case("n6_gtia_out");
		set_faults(f1(F_FLAGS0, 16#80#));
		rd(x"D000", SRC_OTHER, x"0F", x"FF");
		rd(x"D01F", SRC_OTHER, x"0F", x"FF");
		rd(x"D0FF", SRC_OTHER, x"0F", x"FF");
		rd(x"D100", SRC_OTHER, x"55", x"55");
		rd(x"D20A", SRC_OTHER, x"55", x"55");
		rd_antic(x"D000", SRC_OTHER, x"0F", x"FF");   -- beyond the brief: on ANTIC's read too
		gtia_wr_tap('1', '0');
		gtia_wr_tap('0', '0');
		colour(x"94", x"00");
		colour(x"FF", x"00");
		COLOUR_IN <= x"00";
		speaker('1', '0');
		speaker('0', '0');
		taps_both("GTIA out", T_GTIA_WR + T_COLOUR + T_SPEAKER);   -- ANTIC's write enable, RDY, PORTB, SEROUT
		pokey_wr(x"D200", x"A5", x"A5", '1');
		pia_en('1', '1', '1', '1');
		-- the reads are empty reads, not a fixed $FF
		set_faults(f2(F_FLAGS0, 16#80#, F_EMPTY, EMPTY_RANDOM));
		varies(x"D010", SRC_OTHER, x"0F", 256);
		set_faults(f2(F_FLAGS0, 16#80#, F_EMPTY, EMPTY_LAST_BUS));
		wr(x"4000", x"5A");
		rd(x"D010", SRC_OTHER, x"0F", x"5A");

		---------------------------------------------------------------
		-- the empty read wins over the collisions' "and $F0" and TRIG3's "and $FE"
		start_case("n6_beats_collisions");
		set_faults(f1(F_FLAGS0, 16#C0#));
		rd(x"D000", SRC_OTHER, x"0F", x"FF");
		ATARI800MODE <= '0';
		set_faults(f2(F_FLAGS0, 16#80#, F_FLAGS1, 16#04#));
		rd(x"D013", SRC_OTHER, x"00", x"FF");
		ATARI800MODE <= '1';

		---------------------------------------------------------------
		-- N7: SEROUT dead: the line at its idle level, '1' (pokey.vhdl
		-- resets sio_out_reg to '1')
		start_case("n7_serout");
		set_faults(f1(F_FLAGS0, 16#08#));
		serout('0', '1');
		serout('1', '1');
		pokey_wr(x"D20D", x"A5", x"A5", '1');
		rd(x"D20A", SRC_OTHER, x"5A", x"5A");
		rd(x"D20D", SRC_OTHER, x"5A", x"5A");
		taps_both("SEROUT dead", T_SEROUT);
		-- (ruling PB16) the core's own empty reads are on F_EMPTY's model
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");

		---------------------------------------------------------------
		-- N9: the video buffer dead: no colour; the chips fine. (Ruling
		-- PB16) it is a fault as any other, so the core's own empty reads
		-- are on F_EMPTY's model
		start_case("n9_video_off");
		set_faults(f1(F_FLAGS1, 16#20#));
		colour(x"94", x"00");
		colour(x"FF", x"00");
		COLOUR_IN <= x"00";
		rd(x"D000", SRC_OTHER, x"0F", x"0F");
		rd(x"D40B", SRC_OTHER, x"37", x"37");
		taps_both("video off", T_COLOUR);                        -- GTIA's write enable and the speaker among them
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");
		set_faults(f2(F_FLAGS1, 16#20#, F_EMPTY, EMPTY_LAST_BUS));
		wr(x"4000", x"5A");
		rd(x"C000", SRC_EMPTY, x"C0", x"5A");

		---------------------------------------------------------------
		-- N12: RDY held after a WSYNC write: RDY '1' lets the CPU run
		-- (cpu.vhd: not_rdy <= not(rdy) and not(we)), so '0' from the clock
		-- after the write, until a reset
		start_case("n12_rdy_held");
		set_faults(f1(F_FLAGS1, 16#02#));
		reset;
		rdy_passes;
		antic_wr(x"D40B", '1', '1', '1');
		rdy_passes;
		antic_wr(x"D40E", '1', '1', '1');                        -- beyond the brief: NMIEN, DMACTL, DLISTL, CHBASE
		antic_wr(x"D400", '1', '1', '1');
		antic_wr(x"D402", '1', '1', '1');
		antic_wr(x"D409", '1', '1', '1');
		rdy_passes;
		antic_wr(x"D40A", '1', '1', '1');                        -- the write goes through, RDY still '1' in its clock
		rdy_stays(1000, '0');
		rdy('0', '0');
		rdy('1', '0');
		taps_both("RDY held", T_RDY);
		antic_wr(x"D40A", '1', '1', '0');                        -- ANTIC's writes still pass
		reset;
		rdy_passes;
		rdy_stays(100, '1');
		antic_wr(x"D4FA", '1', '1', '1');                        -- a mirror
		rdy_stays(100, '0');
		-- beyond the brief: the reset's own clocks let RDY through, and a
		-- WSYNC write during the reset does not count
		RESET_N <= '0';
		clocks(1);
		rdy_passes;
		antic_wr(x"D40A", '1', '1', '1');
		RESET_N <= '1';
		clocks(1);
		rdy_passes;
		rdy_stays(100, '1');
		-- beyond the brief: ANTIC's own reads are untouched
		rd(x"D40B", SRC_OTHER, x"37", x"37");
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");                    -- (ruling PB16)

		---------------------------------------------------------------
		start_case("n12_needs_the_write");
		set_faults(f1(F_FLAGS1, 16#02#));
		reset;
		antic_wr(x"D40A", '0', '0', '1');
		rdy_passes;
		rdy_stays(100, '1');
		-- beyond the brief: nor does another chip's write at a $xA address
		pokey_wr(x"D20A", x"00", x"00", '1');
		GTIA_WR_IN <= '1';
		wr(x"D00A", x"00");
		GTIA_WR_IN <= '0';
		rdy_passes;
		-- beyond the brief: held, then the flag gone with no reset: RDY passes
		antic_wr(x"D40A", '1', '1', '1');
		rdy_stays(10, '0');
		set_faults(Z);
		rdy_passes;
		identity_check(64);
		-- beyond the brief: a WSYNC write with the flag off does not count
		-- once the flag is on (in the core the vector changes only in a reset)
		reset;
		antic_wr(x"D40A", '1', '1', '1');
		set_faults(f1(F_FLAGS1, 16#02#));
		rdy_passes;
		rdy_stays(10, '1');
		antic_wr(x"D40A", '1', '1', '1');
		rdy_stays(10, '0');

		---------------------------------------------------------------
		-- N14: ANTIC not there: its page reads empty, its writes are lost
		-- (so no DMA and no NMI: DMACTL and NMIEN stay 0 from reset), RDY
		-- never held, no colour
		start_case("n14_antic_out");
		set_faults(f1(F_FLAGS1, 16#01#));
		reset;
		rd(x"D40B", SRC_OTHER, x"37", x"FF");
		rd(x"D4FF", SRC_OTHER, x"37", x"FF");
		rd(x"D400", SRC_OTHER, x"37", x"FF");
		rd(x"D300", SRC_OTHER, x"37", x"37");
		rd(x"D500", SRC_OTHER, x"37", x"37");
		rd_antic(x"D40B", SRC_OTHER, x"37", x"FF");
		antic_wr(x"D400", '1', '0', '1');
		antic_wr(x"D40A", '1', '0', '1');
		antic_wr(x"D40A", '0', '0', '1');
		rdy('0', '1');
		rdy('1', '1');
		colour(x"94", x"00");
		colour(x"FF", x"00");
		COLOUR_IN <= x"00";
		taps_both("ANTIC out", T_ANTIC_WR + T_RDY + T_COLOUR);  -- GTIA's write enable, PORTB, the speaker, SEROUT
		pokey_wr(x"D200", x"A5", x"A5", '1');
		-- the reads are empty reads, not a fixed $FF
		set_faults(f2(F_FLAGS1, 16#01#, F_EMPTY, EMPTY_RANDOM));
		varies(x"D40B", SRC_OTHER, x"37", 256);

		---------------------------------------------------------------
		start_case("n14_beats_vcount_and_rdy");
		set_faults(f2(F_FLAGS1, 16#03#, F_VCOUNT, 1));
		reset;
		rd(x"D40B", SRC_OTHER, x"37", x"FF");
		antic_wr(x"D40A", '1', '0', '1');
		rdy_stays(50, '1');
		RDY_IN <= '0';
		rdy_stays(50, '1');
		RDY_IN <= '1';
		set_faults(f2(F_FLAGS1, 16#01#, F_VCOUNT, 3));
		rd(x"D40B", SRC_OTHER, x"9B", x"FF");
		-- beyond the brief: both chips out, and the video off with them
		set_faults(f2(F_FLAGS0, 16#80#, F_FLAGS1, 16#21#));
		rd(x"D000", SRC_OTHER, x"0F", x"FF");
		rd(x"D40B", SRC_OTHER, x"37", x"FF");
		colour(x"94", x"00");
		COLOUR_IN <= x"00";
		taps_both("GTIA and ANTIC out", T_ANTIC_WR + T_GTIA_WR + T_RDY + T_COLOUR + T_SPEAKER);

		---------------------------------------------------------------
		-- the "value only" bytes alone are no fault
		start_case("identity_values_only");
		wv := with_byte(Z, F_EMPTY, 3);
		wv := with_byte(wv, F_PIA_LATE, 9);
		wv := with_byte(wv, F_CART_BYTE, 16#45#);
		wv := with_byte(wv, F_CART_BYTE + 1, 16#23#);
		wv := with_byte(wv, F_CART_BYTE + 2, 16#01#);
		wv := with_byte(wv, F_RAM_FLAKY_START, 5);
		wv := with_byte(wv, F_WORN_TIME, 7);
		set_faults(wv);
		identity_check(1024);
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");
		CART_OFFSET <= std_logic_vector(to_unsigned(16#012345#, 23));
		rd(x"A345", SRC_CART, x"5A", x"5A");
		CART_OFFSET <= (others => '0');

		---------------------------------------------------------------
		-- The scout's part 1: the inputs (.flt version 2), each tapped on
		-- its way into the chip, the chip answering. A key held: KR1 low
		-- exactly while POKEY scans its code (ps2_to_atari800.vhdl: a key
		-- answers when not KEYBOARD_SCAN is its KBCODE); KR2 and every
		-- other tap untouched
		start_case("in_key_held");
		for code in 0 to 63 loop
			set_faults(f1(F_KEY_HELD, 16#80# + code));
			kbd_sweep(code, 0, false);
		end loop;
		set_faults(f1(F_KEY_HELD, 16#80# + 16#21#));        -- SPACE
		in_rand("SPACE held", I_KBD);
		taps_both("SPACE held", 0);
		rd(x"D209", SRC_OTHER, x"21", x"21");                   -- KBCODE: POKEY's own, untouched
		rd(x"C000", SRC_EMPTY, x"C0", x"FF");                   -- (ruling PB16) a fault like any other
		-- without B_KEY_ON nothing is held (code 0 is L, a key)
		set_faults(f1(F_KEY_HELD, 16#21#));
		kbd_sweep(64, 0, false);

		---------------------------------------------------------------
		-- SHIFT, CONTROL, BREAK held: KR2 low in their scan group
		-- (KBD_SCAN(5:4) "10", "11", "00": ps2_to_atari800.vhdl's rule)
		start_case("in_kr2_held");
		for g in 1 to 7 loop
			set_faults(f1(F_KEY_KR2, g));
			kbd_sweep(64, g, false);
		end loop;
		set_faults(f2(F_KEY_HELD, 16#80# + 16#3F#, F_KEY_KR2, 16#01#));   -- SHIFT+A
		kbd_sweep(16#3F#, 1, false);
		set_faults(f1(F_KEY_KR2, 16#07#));
		in_rand("SHIFT, CONTROL, BREAK held", I_KBD);

		---------------------------------------------------------------
		-- the keyboard dead, POKEY answering: KR1 and KR2 never low, a held
		-- key or SHIFT with it or not (the cable out: nothing reaches POKEY)
		start_case("in_kbd_dead");
		set_faults(f1(F_KEY_KR2, 16#08#));
		kbd_sweep(64, 0, true);
		set_faults(f2(F_KEY_HELD, 16#80# + 16#21#, F_KEY_KR2, 16#0F#));
		kbd_sweep(16#21#, 7, true);
		in_rand("keyboard dead", I_KBD);
		taps_both("keyboard dead", 0);
		pokey_wr(x"D20E", x"C0", x"C0", '1');                   -- POKEY itself untouched

		---------------------------------------------------------------
		-- START, SELECT, OPTION held: CONSOL_IN '1' (pressed: gtia.vhdl
		-- reads not CONSOL_IN); the console keys dead: "000", GTIA
		-- answering; bit 3 untouched. Dead beats held
		start_case("in_console");
		for b in 0 to 15 loop
			set_faults(f1(F_GTIA_IN, b));
			for c in 0 to 15 loop
				k4 := std_logic_vector(to_unsigned(c, 4));
				w4 := k4 or ('0' & std_logic_vector(to_unsigned(b mod 8, 3)));
				if b >= 8 then
					w4(2 downto 0) := "000";
				end if;
				CONSOL_IN <= k4;
				wait until falling_edge(clk);
				assert CONSOL_OUT = w4
					report cname.all & ": F_GTIA_IN " & integer'image(b) & ", CONSOL_IN " & bin(k4) & ": expected "
					       & bin(w4) & ", saw " & bin(CONSOL_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
			inputs_idle;
			if b > 0 then
				in_rand("F_GTIA_IN " & integer'image(b), I_CONSOL);   -- the triggers among them
			end if;
		end loop;
		set_faults(f1(F_GTIA_IN, 16#0F#));
		taps_both("console", 0);
		rd(x"D01F", SRC_OTHER, x"07", x"07");                   -- CONSOL's read: GTIA's own

		---------------------------------------------------------------
		-- fire 1, fire 2 held: TRIG0, TRIG1 '0'; TRIG2-3 and the console untouched
		start_case("in_trig");
		for b in 0 to 3 loop
			set_faults(f1(F_GTIA_IN, 16 * b));
			for c in 0 to 15 loop
				k4 := std_logic_vector(to_unsigned(c, 4));
				w4 := k4 and not ("00" & std_logic_vector(to_unsigned(b, 2)));
				TRIG_IN <= k4;
				wait until falling_edge(clk);
				assert TRIG_OUT = w4
					report cname.all & ": F_GTIA_IN " & integer'image(16 * b) & ", TRIG_IN " & bin(k4) & ": expected "
					       & bin(w4) & ", saw " & bin(TRIG_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
			inputs_idle;
			if b > 0 then
				in_rand("F_GTIA_IN " & integer'image(16 * b), I_TRIG);
			end if;
		end loop;

		---------------------------------------------------------------
		-- a stick held: PORTA's line low (PA0-3 stick 1 up, down, left,
		-- right; PA4-7 stick 2), every other line as it comes
		start_case("in_stick_held");
		for k in 0 to 7 loop
			set_faults(f1(F_STICK_HELD, 2 ** k));
			for i in 1 to 64 loop
				rnd(r8);
				if i = 1 then r8 := x"FF"; elsif i = 2 then r8 := x"00"; end if;
				STICK_IN <= r8;
				wait until falling_edge(clk);
				assert STICK_OUT = (r8 and not std_logic_vector(to_unsigned(2 ** k, 8)))
					report cname.all & ": PA" & integer'image(k) & " held, STICK_IN " & hex(r8) & ": saw " & hex(STICK_OUT)
					severity error;
				wait until rising_edge(clk);
			end loop;
			in_rand("PA" & integer'image(k) & " held", I_STICK);
		end loop;
		set_faults(f1(F_STICK_HELD, 16#0F#));                   -- stick 1, every way
		STICK_IN <= x"FF";
		wait until falling_edge(clk);
		assert STICK_OUT = x"F0" report cname.all & ": stick 1 held: saw " & hex(STICK_OUT) severity error;
		wait until rising_edge(clk);
		inputs_idle;
		taps_both("stick held", 0);
		rd(x"D300", SRC_OTHER, x"FF", x"FF");                   -- PORTA's read: the PIA's own

		---------------------------------------------------------------
		-- a worn stick: a pressed line's contact opens ('1') at random, a
		-- level drawn per line every 2^F_WORN_TIME ms of machine time (ms: CYCLES_PER_MS
		-- ENABLE_179 pulses) from an LFSR of its own that starts at LFSR_SEED
		-- at each reset: clock for clock against the model, so a run repeats
		start_case("in_stick_worn");
		set_faults(f2(F_STICK_WORN, 16#FF#, F_WORN_TIME, 2));
		worn_reset;
		STICK_IN <= x"00";                                      -- every line pressed
		acc1 := x"00";
		acc0 := x"00";
		for i in 1 to 400 loop
			if i mod 3 = 0 then
				worn_clock('0', x"00", x"FF", 2);
			else
				worn_clock('1', x"00", x"FF", 2);
				acc1 := acc1 or STICK_OUT;
				acc0 := acc0 or not STICK_OUT;
			end if;
		end loop;
		assert acc1 = x"FF" and acc0 = x"FF" and draws >= 30
			report cname.all & ": the contacts: never open " & hex(not acc1) & ", never closed " & hex(not acc0)
			       & ", " & integer'image(draws) & " draws"
			severity error;
		-- again from a reset: the same sequence (the model starts at the seed again)
		worn_reset;
		for i in 1 to 100 loop
			worn_clock('1', x"00", x"FF", 2);
		end loop;
		-- a line not pressed stays '1': a worn contact never presses
		STICK_IN <= x"FF";
		for i in 1 to 100 loop
			worn_clock('1', x"00", x"FF", 2);
		end loop;
		-- worn on stick 2 only, held on stick 1's up and stick 2's up: stick 2's up comes and goes by itself
		set_faults(f3(F_STICK_WORN, 16#F0#, F_WORN_TIME, 1, F_STICK_HELD, 16#11#));
		worn_reset;
		for i in 1 to 100 loop
			rnd(r8);
			STICK_IN <= r8;
			worn_clock('1', x"11", x"F0", 1);
		end loop;
		-- F_WORN_TIME 0: every ms; 7: every 128 ms, the count's whole wrap
		set_faults(f1(F_STICK_WORN, 16#0F#));
		worn_reset;
		STICK_IN <= x"00";
		for i in 1 to 100 loop
			worn_clock('1', x"00", x"0F", 0);
		end loop;
		assert draws = 50 report cname.all & ": F_WORN_TIME 0: " & integer'image(draws) & " draws in 100 pulses" severity error;
		set_faults(f2(F_STICK_WORN, 16#0F#, F_WORN_TIME, 7));
		worn_reset;
		for i in 1 to 600 loop
			worn_clock('1', x"00", x"0F", 7);
		end loop;
		assert draws = 3 report cname.all & ": F_WORN_TIME 7: " & integer'image(draws) & " draws in 300 ms" severity error;
		ENABLE_179 <= '0';
		inputs_idle;
		in_rand("stick 1 worn", I_STICK);
		taps_both("stick worn", 0);

		---------------------------------------------------------------
		-- ANTIC and GTIA not there from the menu (chip codes 24, 25): the files' N14 and N6
		start_case("in_menu_chips");
		cfg(CHIP_ANTIC_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D40B", SRC_OTHER, x"37", x"FF");
		antic_wr(x"D400", '1', '0', '1');
		cfg(CHIP_GTIA_OUT, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D01F", SRC_OTHER, x"07", x"FF");
		gtia_wr_tap('1', '0');
		cfg(CHIP_NONE, RAM_NONE, 0, 0, EMPTY_FF);
		rd(x"D01F", SRC_OTHER, x"07", x"07");
		rd(x"C000", SRC_EMPTY, x"C0", x"C0");                   -- no fault

		---------------------------------------------------------------
		-- the inputs' bytes in a file join the menu's picks: the file's
		start_case("in_merge");
		wf := with_byte(Z, F_STICK_HELD, 16#01#);
		wf := with_byte(wf, F_STICK_WORN, 16#10#);
		wf := with_byte(wf, F_GTIA_IN, 16#3F#);
		wf := with_byte(wf, F_KEY_HELD, 16#A1#);
		wf := with_byte(wf, F_KEY_KR2, 16#0F#);
		wf := with_byte(wf, F_WORN_TIME, 4);
		wm := menu_to_wide(make_config(CHIP_GTIA_OUT, RAM_STUCK0, 2, 4, EMPTY_RANDOM));
		we := wf or wm;
		we := with_byte(we, F_EMPTY, 0);                        -- (PB21) the file's "Empty reads"
		vec_is("merge_faults(the inputs, GTIA out + RAM stuck)", merge_faults(wf, wm), we);
		vec_is("merge_faults(the inputs, 0)", merge_faults(wf, Z), wf);

		---------------------------------------------------------------
		report "tb_fault_inject: PASS";
		running <= false;
		wait;
	end process;

end sim;
