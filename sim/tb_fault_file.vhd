---------------------------------------------------------------------------
-- tb_fault_file.vhd: self-checking testbench for fault_file, which
-- receives a faults file (.flt), refuses a wrong one whole and raises the
-- info popups (the Atari800_Faults test core).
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
--   tick           one clock: the rising edge, then the falling edge after
--                  it. Inputs change at a falling edge; outputs are
--                  checked at a falling edge.
--   send(b)        the brief's send: DOWNLOAD '1' and a clock; each byte
--                  one clock of WR '1', then 2 clocks without; DOWNLOAD
--                  '0' and 2 clocks. send(b, gap, lead) puts gap clocks
--                  between bytes; lead = 0 puts the first WR in the clock
--                  of DOWNLOAD's rise. Every send also checks: FILE_FAULTS
--                  is 0 at every clock from the one after DOWNLOAD's rise
--                  until DOWNLOAD falls, and no popup comes in that time.
--   areset_pulse   ARESET '1' 4 clocks, then '0' and 2 clocks
--   popups, highs  the hps_io model: popups counts INFO_REQ's rising edges
--                  as sys/hps_io.sv sees them (a clock with INFO_REQ '1'
--                  after one with '0'), and keeps the INFO of that clock;
--                  highs counts the clocks with INFO_REQ '1'. One popup is
--                  one edge and one clock, but for adjacent_clock's two
--                  popups in two clocks in a row: one edge, two clocks
--                  (the stim process's "merged" counts those).
--   popup(c)       exactly one more popup since the last check, its INFO c
--   no_popup       none since the last check
--   faults(v)      FILE_FAULTS = v (NONE is all zero)
--   REF            the plan's reference file, 48 bytes; REF_VEC its vector
--   file_of(v)     the 48 bytes of a right file whose 40 body bytes are v:
--                  version 1 if its bytes 28-39 are 0, else version 2
--   patch(b, at, val), fix_sum(b)   b with byte at = val; b with bytes 6-7
--                  the sum of bytes 8-47
-- Cases marked "(addition)" go beyond the brief. other_traffic is ruling
-- PB6's; wrap_64 and wrap_256 take long_file's place (ruling PB5): each is
-- a file that a byte counter which wraps (at 64, at 256) would accept.
-- The first failed check stops the run (GHDL --assert-level=error); a
-- full run ends with "tb_fault_file: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.fault_inject_pkg.all;

entity tb_fault_file is
end tb_fault_file;

architecture sim of tb_fault_file is
	constant PERIOD : time := 10 ns;
	constant NONE   : fault_vec := (others => '0');

	-- the popups (INFO)
	constant LOADED   : natural := 1;
	constant REFUSED  : natural := 2;
	constant NOFAULTS : natural := 3;
	constant ACTIVE   : natural := 4;

	signal clk     : std_logic := '0';
	signal running : boolean := true;

	signal areset      : std_logic := '0';
	signal download    : std_logic := '0';
	signal wr          : std_logic := '0';
	signal data        : std_logic_vector(7 downto 0) := x"00";
	signal file_faults : std_logic_vector(319 downto 0);
	signal info_req    : std_logic;
	signal info        : std_logic_vector(7 downto 0);

	-- the hps_io model
	signal old_req   : std_logic := '0';
	signal popups    : natural := 0;
	signal highs     : natural := 0;
	signal last_info : std_logic_vector(7 downto 0) := x"00";

	type bytes is array (natural range <>) of natural;

	-- the plan's reference file: PIA out and GTIA not there (FLAGS0 $90),
	-- the $E000 part's D0 flaky, RAM D3 stuck at 0 in every bank
	constant REF : bytes(0 to 47) := (
		16#41#, 16#38#, 16#46#, 16#4C#, 16#01#, 16#28#, 16#AC#, 16#00#,
		16#90#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#00#, 16#04#, 16#01#,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		16#0F#, 16#08#,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
	-- none.flt
	constant NONE_FILE : bytes(0 to 47) := (
		16#41#, 16#38#, 16#46#, 16#4C#, 16#01#, 16#28#, 16#00#, 16#00#,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);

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

	function zeros(n : natural) return bytes is
		constant z : bytes(0 to n - 1) := (others => 0);
	begin
		return z;
	end zeros;

	function patch(b : bytes; at, val : natural) return bytes is
		variable r : bytes(0 to b'length - 1) := b;
	begin
		assert val < 256 report "patch: the value is over 255" severity failure;
		r(at) := val;
		return r;
	end patch;

	function fix_sum(b : bytes) return bytes is
		variable r : bytes(0 to b'length - 1) := b;
		variable s : natural := 0;
	begin
		for i in 8 to 47 loop
			s := s + r(i);
		end loop;
		r(6) := s mod 256;
		r(7) := (s / 256) mod 256;
		return r;
	end fix_sum;

	function file_of(v : fault_vec) return bytes is
		variable r : bytes(0 to 47) := NONE_FILE;
	begin
		for i in 0 to 39 loop
			r(8 + i) := to_integer(unsigned(fbyte(v, i)));
			if i >= FLT_V1_BYTES and r(8 + i) /= 0 then
				r(4) := 2;
			end if;
		end loop;
		return fix_sum(r);
	end file_of;

	-- the reference file's vector
	constant REF_VEC : fault_vec := with_byte(with_byte(with_byte(with_byte(with_byte(NONE,
		F_FLAGS0, 16#90#), F_OS_FLAKY_AT, 4), F_OS_FLAKY, 1), F_RAM_STUCK_AT, 16#0F#), F_RAM_STUCK0, 8);

	-- every bit a field byte may set
	function all_masks return fault_vec is
		variable v : fault_vec;
	begin
		for i in 0 to 39 loop
			v(8 * i + 7 downto 8 * i) := byte_mask(i);
		end loop;
		return v;
	end all_masks;

begin

	dut : entity work.fault_file
	port map (
		CLK         => clk,
		ARESET      => areset,
		DOWNLOAD    => download,
		WR          => wr,
		DATA        => data,
		FILE_FAULTS => file_faults,
		INFO_REQ    => info_req,
		INFO        => info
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

	-- hps_io's uio_block: old_info <= info_req;
	-- if(~old_info & info_req) info_n <= info;
	hps_model : process(clk)
	begin
		if rising_edge(clk) then
			old_req <= info_req;
			if old_req = '0' and info_req = '1' then
				popups <= popups + 1;
				last_info <= info;
			end if;
			if info_req = '1' then
				highs <= highs + 1;
			end if;
		end if;
	end process;

	-- INFO_REQ is '0' or '1', and FILE_FAULTS has no metavalue, on every
	-- clock from power-up on
	out_mon : process
	begin
		wait until falling_edge(clk);
		assert info_req = '0' or info_req = '1'
			report "INFO_REQ is " & std_logic'image(info_req) severity error;
		assert not is_x(file_faults)
			report "FILE_FAULTS has a metavalue: " & hex(file_faults) severity error;
	end process;

	stim : process
		variable cname : line;
		variable np    : natural := 0;   -- the popups expected so far
		variable merged : natural := 0;  -- popups that came in the clock after another: no edge of their own
		variable v     : fault_vec;
		variable m     : std_logic_vector(7 downto 0);

		procedure start_case(n : string) is
		begin
			deallocate(cname);
			cname := new string'(n);
			report "case " & n;
		end start_case;

		procedure tick is
		begin
			wait until rising_edge(clk);
			wait until falling_edge(clk);
		end tick;

		procedure ticks(n : natural) is
		begin
			for i in 1 to n loop
				tick;
			end loop;
		end ticks;

		procedure faults(want : fault_vec) is
		begin
			assert file_faults = want
				report cname.all & ": FILE_FAULTS " & hex(file_faults) & ", expected " & hex(want)
				severity error;
		end faults;

		procedure popup_count is
		begin
			assert popups = np
				report cname.all & ": " & integer'image(popups) & " popups so far, expected " & integer'image(np)
				       & " (the last INFO " & hex(last_info) & ")"
				severity error;
			assert highs = np + merged
				report cname.all & ": INFO_REQ was '1' for " & integer'image(highs) & " clocks, expected "
				       & integer'image(np + merged) & " (one per popup)"
				severity error;
		end popup_count;

		procedure no_popup is
		begin
			popup_count;
		end no_popup;

		procedure popup(code : natural) is
		begin
			np := np + 1;
			popup_count;
			assert last_info = std_logic_vector(to_unsigned(code, 8))
				report cname.all & ": the popup's INFO " & hex(last_info) & ", expected "
				       & hex(std_logic_vector(to_unsigned(code, 8)))
				severity error;
		end popup;

		procedure put_byte(b : natural) is
		begin
			data <= std_logic_vector(to_unsigned(b, 8));
			wr <= '1';
		end put_byte;

		-- one clock of a download: FILE_FAULTS is 0 and no popup has come
		procedure load_tick is
		begin
			tick;
			faults(NONE);
		end load_tick;

		-- the bytes of a download, DOWNLOAD already '1': gap clocks between bytes
		procedure send_bytes(b : bytes; gap : natural) is
		begin
			for i in b'range loop
				put_byte(b(i));
				load_tick;
				wr <= '0';
				for g in 1 to gap loop
					load_tick;
				end loop;
			end loop;
			wr <= '0';
		end send_bytes;

		procedure end_download is
		begin
			no_popup;
			download <= '0';
			ticks(2);
		end end_download;

		procedure send(b : bytes; gap : natural := 2; lead : natural := 1) is
		begin
			download <= '1';
			for i in 1 to lead loop
				load_tick;
			end loop;
			send_bytes(b, gap);
			end_download;
		end send;

		procedure areset_pulse is
		begin
			areset <= '1';
			ticks(4);
			areset <= '0';
			ticks(2);
		end areset_pulse;

		-- a wrong file: refused whole, and the refusal shows at the next reset
		procedure refused_file(b : bytes; gap : natural := 2) is
		begin
			send(b, gap);
			popup(REFUSED);
			faults(NONE);
		end refused_file;

	begin
		wait until falling_edge(clk);

		-- the helpers against the plan's two files
		assert file_of(NONE) = NONE_FILE report "file_of(NONE) is not none.flt" severity failure;
		assert file_of(REF_VEC) = REF report "file_of(the reference vector) is not the reference file" severity failure;
		assert FLT_FILE_LEN = 48 and FLT_BODY_LEN = 40 and FLT_VERSION = 2 and FLT_V1_BYTES = 28
			report "the FLT_ constants are not 48, 40, 2 and 28" severity failure;
		for i in 0 to 3 loop
			assert REF(i) = to_integer(unsigned(FLT_MAGIC(8 * i + 7 downto 8 * i)))
				report "REF's magic is not FLT_MAGIC" severity failure;
		end loop;

		---------------------------------------------------------------
		start_case("power_up");
		assert info_req = '0' report "power_up: INFO_REQ is not '0'" severity error;
		faults(NONE);
		ticks(4);
		faults(NONE);
		areset_pulse;
		no_popup;
		faults(NONE);

		---------------------------------------------------------------
		start_case("accept_ref");
		send(REF);
		popup(LOADED);
		faults(REF_VEC);

		---------------------------------------------------------------
		-- ruling PB6: WR pulses for every cartridge, disk and ROM download;
		-- only a download with DOWNLOAD '1' is this block's
		start_case("other_traffic");
		for i in 0 to 199 loop
			put_byte((i * 7 + 3) mod 256);
			tick;
			faults(REF_VEC);
			if i mod 3 /= 0 then   -- two in three with a clock between
				wr <= '0';
				tick;
				faults(REF_VEC);
			end if;
		end loop;
		wr <= '0';
		-- other files' bytes, a right one and a wrong one
		for i in 0 to 47 loop
			put_byte(NONE_FILE(i));
			tick;
			faults(REF_VEC);
		end loop;
		for i in 0 to 47 loop
			put_byte(patch(REF, 0, 16#40#)(i));
			tick;
			wr <= '0';
			tick;
			faults(REF_VEC);
		end loop;
		ticks(2);
		no_popup;
		faults(REF_VEC);
		areset_pulse;
		popup(ACTIVE);
		faults(REF_VEC);

		---------------------------------------------------------------
		start_case("zero_while_loading");
		faults(REF_VEC);
		download <= '1';
		faults(REF_VEC);       -- still, until the clock that sees DOWNLOAD's rise
		load_tick;       -- 0 from the clock after the rise ...
		send_bytes(REF, 2);
		ticks(5);        -- (addition) ... and with every byte in, as long as DOWNLOAD is high
		faults(NONE);
		end_download;
		popup(LOADED);
		faults(REF_VEC);       -- then ref_vec

		---------------------------------------------------------------
		start_case("popup_at_reset");
		areset_pulse;
		popup(ACTIVE);
		areset_pulse;
		popup(ACTIVE);
		faults(REF_VEC);
		-- (addition) the popup comes at ARESET's fall, not while it is high
		areset <= '1';
		ticks(20);
		no_popup;
		areset <= '0';
		ticks(2);
		popup(ACTIVE);

		---------------------------------------------------------------
		start_case("accept_none");
		send(NONE_FILE);
		popup(NOFAULTS);
		faults(NONE);
		areset_pulse;
		no_popup;

		---------------------------------------------------------------
		start_case("empty_file");
		download <= '1';
		ticks(4);
		download <= '0';
		ticks(2);
		popup(NOFAULTS);
		faults(NONE);
		areset_pulse;   -- (addition)
		no_popup;

		---------------------------------------------------------------
		start_case("refused_magic");
		refused_file(patch(REF, 0, 16#40#));
		areset_pulse;
		popup(REFUSED);
		faults(NONE);
		-- (addition) each byte of the magic
		refused_file(patch(REF, 1, 16#39#));
		refused_file(patch(REF, 2, 16#06#));
		refused_file(patch(REF, 3, 16#CC#));

		---------------------------------------------------------------
		start_case("refused_version");
		refused_file(patch(REF, 4, 3));   -- (version 2 is read since the scout's part 1)
		refused_file(patch(REF, 4, 0));   -- (addition)
		refused_file(patch(REF, 4, 16#82#));

		---------------------------------------------------------------
		start_case("refused_length");
		refused_file(patch(REF, 5, 39));
		refused_file(patch(REF, 5, 41));  -- (addition)

		---------------------------------------------------------------
		start_case("refused_short");
		refused_file(REF(0 to 46));
		refused_file(REF(0 to 0));        -- (addition) one byte
		refused_file(REF(0 to 7));        -- (addition) the header alone
		refused_file(NONE_FILE(0 to 46)); -- (addition) no byte bad, the sums agree: the count alone

		---------------------------------------------------------------
		start_case("refused_long");
		refused_file(REF & zeros(1));
		refused_file(NONE_FILE & zeros(1)); -- (addition)

		---------------------------------------------------------------
		start_case("refused_sum");
		refused_file(patch(REF, 6, 16#AD#));
		refused_file(patch(REF, 8, 16#91#));
		refused_file(patch(REF, 7, 16#01#));  -- (addition) the sum's high byte
		refused_file(patch(NONE_FILE, 7, 16#01#));

		---------------------------------------------------------------
		start_case("refused_unknown_bit");
		refused_file(patch(patch(REF, 10, 16#10#), 6, 16#BC#));   -- F_PIA_SEL's bit 4 (F_FLAGS1 has all eight since v0.9)
		refused_file(patch(patch(REF, 36, 16#01#), 6, 16#AD#));
		refused_file(fix_sum(patch(REF, 47, 16#80#)));   -- (addition) the last reserved byte
		-- version 2's reserved bytes: 35-39 (file offset 43-47); 33 (41) is F_MMU since v0.6, bits 3 and 6 not
		refused_file(fix_sum(patch(patch(REF, 4, 2), 41, 16#08#)));
		refused_file(fix_sum(patch(patch(REF, 4, 2), 41, 16#40#)));
		refused_file(fix_sum(patch(patch(REF, 4, 2), 43, 16#01#)));
		-- the RAM bank bytes: bits 4, 5 are the extra banks' (v0.6), 6, 7 nobody's; the flaky group has no 4, 5
		refused_file(fix_sum(patch(REF, 8 + F_RAM_MISSING, 16#40#)));
		refused_file(fix_sum(patch(REF, 8 + F_RAM_STUCK_AT, 16#8F#)));
		refused_file(fix_sum(patch(REF, 8 + F_RAM_FLAKY_AT, 16#10#)));
		-- a version-2 bit outside its mask: F_GTIA_IN's bit 6, F_KEY_HELD's bit 6
		refused_file(fix_sum(patch(patch(REF, 4, 2), 8 + F_GTIA_IN, 16#40#)));
		refused_file(fix_sum(patch(patch(REF, 4, 2), 8 + F_KEY_HELD, 16#40#)));

		---------------------------------------------------------------
		-- ruling PB5. The reference file, zero bytes up to a wrap, and
		-- the reference file again with the sum of both bodies ($0158):
		-- a counter that wraps at 64 (112 bytes) or at 256 (304 bytes)
		-- sees a right header, 40 right body bytes, the right sum and a
		-- count of 48. The count stops at 63, so both are refused.
		start_case("wrap_64");
		refused_file(REF & zeros(16) & patch(patch(REF, 6, 16#58#), 7, 16#01#), 0);
		areset_pulse;
		popup(REFUSED);
		start_case("wrap_256");
		refused_file(REF & zeros(208) & patch(patch(REF, 6, 16#58#), 7, 16#01#), 0);
		-- (addition) the same with none.flt: every sum is 0
		refused_file(NONE_FILE & zeros(16) & NONE_FILE, 0);
		refused_file(NONE_FILE & zeros(208) & NONE_FILE, 0);
		-- (addition) the brief's long_file
		refused_file((0 to 299 => 16#41#), 0);

		---------------------------------------------------------------
		start_case("good_after_bad");
		send(REF);
		popup(LOADED);
		faults(REF_VEC);
		areset_pulse;
		popup(ACTIVE);

		---------------------------------------------------------------
		start_case("bad_after_good");
		refused_file(patch(REF, 0, 16#40#));
		areset_pulse;
		popup(REFUSED);
		faults(NONE);

		---------------------------------------------------------------
		-- (addition) Each bit of the 40 body bytes alone, the sum right:
		-- loaded with that one bit if byte_mask has it, refused if not.
		-- (tb_fault_inject's masks_kat holds byte_mask to the table.)
		start_case("every_bit");
		for i in 0 to 39 loop
			m := byte_mask(i);
			for b in 0 to 7 loop
				send(fix_sum(patch(patch(NONE_FILE, 4, 2), 8 + i, 2 ** b)), 0);
				if m(b) = '1' then
					popup(LOADED);
					v := NONE;
					v(8 * i + b) := '1';
					faults(v);
				else
					popup(REFUSED);
					faults(NONE);
				end if;
			end loop;
		end loop;

		---------------------------------------------------------------
		-- the scout's part 1: a version-1 file's bytes 28-39 are reserved,
		-- whatever version 2 lets them hold; version 1 and 2 headers both
		-- load the same version-1 body
		start_case("versions");
		for i in FLT_V1_BYTES to 39 loop
			refused_file(fix_sum(patch(NONE_FILE, 8 + i, 1)), 0);
		end loop;
		send(patch(REF, 4, 2));
		popup(LOADED);
		faults(REF_VEC);
		send(REF);
		popup(LOADED);
		faults(REF_VEC);
		-- the inputs: a version-2 file, and its fields arrive in place
		v := with_byte(with_byte(with_byte(NONE, F_STICK_HELD, 16#0F#), F_KEY_HELD, 16#A1#), F_WORN_TIME, 4);
		assert file_of(v)(4) = 2 report "versions: file_of(the inputs) is not version 2" severity failure;
		send(file_of(v));
		popup(LOADED);
		faults(v);
		areset_pulse;
		popup(ACTIVE);

		-- v0.6: the MMU's byte (33) makes a version-2 file; the extra banks' bits alone a version-1 one
		v := with_byte(with_byte(with_byte(NONE, F_MMU, 16#B7#), F_RAM_STUCK_AT, 16#30#), F_RAM_STUCK0, 16#08#);
		assert file_of(v)(4) = 2 report "versions: file_of(the MMU's byte) is not version 2" severity failure;
		send(file_of(v));
		popup(LOADED);
		faults(v);
		refused_file(patch(file_of(v), 4, 1), 0);   -- the same body said to be version 1
		v := with_byte(with_byte(with_byte(NONE, F_RAM_MISSING, 16#20#), F_RAM_STUCK_AT, 16#1F#), F_RAM_STUCK1, 16#80#);
		assert file_of(v)(4) = 1 report "versions: file_of(the extra banks' bits) is not version 1" severity failure;
		send(file_of(v));
		popup(LOADED);
		faults(v);
		areset_pulse;
		popup(ACTIVE);

		---------------------------------------------------------------
		-- (addition) every bit a file may set, at once: the sum is over 255
		start_case("accept_all");
		v := all_masks;
		assert file_of(v)(7) /= 0 report "accept_all: the sum's high byte is 0" severity failure;
		send(file_of(v));
		popup(LOADED);
		faults(v);
		areset_pulse;
		popup(ACTIVE);
		-- only "value only" bytes set: still a file with field bytes, so "loaded" and "active"
		v := with_byte(with_byte(NONE, F_PIA_LATE, 30), F_EMPTY, 2);
		send(file_of(v));
		popup(LOADED);
		faults(v);
		areset_pulse;
		popup(ACTIVE);

		---------------------------------------------------------------
		-- (addition) the bytes back to back, the first in the clock of
		-- DOWNLOAD's rise; and far apart
		start_case("byte_timing");
		v := with_byte(with_byte(NONE, F_RAM_MISSING, 5), F_NOISE, 9);
		send(file_of(v), 0, 0);
		popup(LOADED);
		faults(v);
		send(REF, 0, 0);
		popup(LOADED);
		faults(REF_VEC);
		send(REF, 9, 7);
		popup(LOADED);
		faults(REF_VEC);
		-- DOWNLOAD low for one clock between two files
		download <= '1';
		load_tick;
		send_bytes(patch(REF, 0, 16#40#), 0);
		download <= '0';
		tick;
		download <= '1';
		load_tick;
		popup(REFUSED);
		send_bytes(REF, 0);
		end_download;
		popup(LOADED);
		faults(REF_VEC);

		---------------------------------------------------------------
		-- (addition) Main_MiSTer's order at a core start: the file is
		-- sent, then the reset ends. ARESET is high throughout.
		start_case("core_start_order");
		areset <= '1';
		ticks(3);
		send(REF);
		popup(LOADED);
		faults(REF_VEC);      -- there for the latch while ARESET is still high
		ticks(10);
		no_popup;
		areset <= '0';
		ticks(2);
		popup(ACTIVE);

		---------------------------------------------------------------
		-- (addition) a reset that ends in the middle of a download says
		-- nothing: no file is accepted or refused yet
		start_case("reset_mid_download");
		download <= '1';
		load_tick;
		send_bytes(REF(0 to 19), 1);
		areset <= '1';
		for i in 1 to 4 loop
			load_tick;
		end loop;
		areset <= '0';
		for i in 1 to 3 loop
			load_tick;
		end loop;
		no_popup;
		send_bytes(REF(20 to 47), 1);
		end_download;
		popup(LOADED);
		faults(REF_VEC);
		-- the same in a file that will be refused
		download <= '1';
		load_tick;
		send_bytes(patch(REF, 0, 16#40#), 0);
		areset <= '1';
		load_tick;
		areset <= '0';
		load_tick;
		load_tick;
		end_download;
		popup(REFUSED);

		---------------------------------------------------------------
		-- (addition) DOWNLOAD and ARESET fall in the same clock: one
		-- popup, the download's
		start_case("same_clock");
		areset <= '1';
		download <= '1';
		load_tick;
		send_bytes(REF, 0);
		no_popup;
		download <= '0';
		areset <= '0';
		ticks(3);
		popup(LOADED);
		faults(REF_VEC);
		areset <= '1';
		download <= '1';
		load_tick;
		send_bytes(patch(REF, 4, 3), 0);
		no_popup;
		download <= '0';
		areset <= '0';
		ticks(3);
		popup(REFUSED);
		faults(NONE);

		---------------------------------------------------------------
		-- (addition, the review's) ARESET falls in the clock after
		-- DOWNLOAD's fall. The two popups are back to back: INFO_REQ is
		-- '1' for two clocks, which is one rising edge, so hps_io keeps
		-- the first code, the download's. INFO itself goes on to the
		-- reset's code in the second clock.
		start_case("adjacent_clock");
		-- an accepted file: 1, then 4 in the next clock
		areset <= '1';
		download <= '1';
		load_tick;
		send_bytes(REF, 0);
		no_popup;
		download <= '0';
		tick;            -- the clock that sees DOWNLOAD's fall
		assert info_req = '1' and info = x"01"
			report "adjacent_clock: after DOWNLOAD's fall INFO_REQ " & std_logic'image(info_req) & " INFO " & hex(info)
			severity error;
		faults(REF_VEC);
		areset <= '0';
		tick;            -- the next clock sees ARESET's fall
		assert info_req = '1' and info = x"04"
			report "adjacent_clock: after ARESET's fall INFO_REQ " & std_logic'image(info_req) & " INFO " & hex(info)
			severity error;
		tick;
		assert info_req = '0' report "adjacent_clock: INFO_REQ is still '1'" severity error;
		tick;
		merged := merged + 1;
		popup(LOADED);   -- one edge, hps_io's code 1; two clocks high
		-- a refused file: 2, then 2 again
		areset <= '1';
		download <= '1';
		load_tick;
		send_bytes(patch(REF, 4, 3), 0);
		no_popup;
		download <= '0';
		tick;
		assert info_req = '1' and info = x"02"
			report "adjacent_clock: after DOWNLOAD's fall INFO_REQ " & std_logic'image(info_req) & " INFO " & hex(info)
			severity error;
		areset <= '0';
		tick;
		assert info_req = '1' and info = x"02"
			report "adjacent_clock: after ARESET's fall INFO_REQ " & std_logic'image(info_req) & " INFO " & hex(info)
			severity error;
		tick;
		assert info_req = '0' report "adjacent_clock: INFO_REQ is still '1'" severity error;
		tick;
		merged := merged + 1;
		popup(REFUSED);
		faults(NONE);
		-- a clock between the two falls: two popups again
		areset <= '1';
		download <= '1';
		load_tick;
		send_bytes(REF, 0);
		download <= '0';
		ticks(2);
		popup(LOADED);
		areset <= '0';
		ticks(2);
		popup(ACTIVE);

		---------------------------------------------------------------
		-- (addition) an empty file ends a good file's faults and a
		-- refused file's popups
		start_case("empty_after_good");
		send(REF);
		popup(LOADED);
		download <= '1';
		load_tick;
		end_download;
		popup(NOFAULTS);
		faults(NONE);
		areset_pulse;
		no_popup;
		refused_file(patch(REF, 4, 3));
		download <= '1';
		load_tick;
		end_download;
		popup(NOFAULTS);
		areset_pulse;
		no_popup;
		faults(NONE);

		---------------------------------------------------------------
		report "tb_fault_file: PASS";
		running <= false;
		wait;
	end process;

end sim;
