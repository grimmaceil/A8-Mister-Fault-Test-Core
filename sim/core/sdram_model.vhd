---------------------------------------------------------------------------
-- sdram_model.vhd: an ideal SDR SDRAM chip for the whole-core GHDL bench
-- (the Atari800_Faults test core), on the pins of the core's own
-- sdram_statemachine (rtl/common/components/sdram_statemachine.vhdl).
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- The chip, as the bench needs it:
--   CLK       the chip's clock. On the MiSTer the altddio_out at
--             Atari800.sv:779-802 drives SDRAM_CLK with datain_h '0' and
--             datain_l '1': not clk_mem. The bench gives it not clk_mem,
--             from the same process as clk_mem and clk_sys.
--   commands  taken at CLK's rising edge with CS_N '0' and CKE '1':
--             MRS (the CAS latency A6:4, 2 or 3; the burst length A2:0,
--             1 2 4 or 8; A3 '0', sequential), ACT (opens a row in a bank),
--             READ and WRITE (the column A8:0; A10 auto-precharge), PRE (A10
--             all banks), REF, NOP and INHIBIT (nothing stored changes).
--   WRITE     a word at the command's edge and at the burst's next edges,
--             each byte lane only where its DQM is '0' (DQML 7:0, DQMH 15:8).
--   READ      at edge n: word i is driven from edge n+CL+i to edge
--             n+CL+i+1, with no delay, on all lanes (the controller picks
--             the lanes itself: sdram_statemachine.vhdl:449-453); else 'Z'.
--             The controller samples them at its clocks with delay counts 8
--             and 9 (sdram_statemachine.vhdl:448-456; CL 3, burst 2 from its
--             MRS, :396-404): half a clk_mem period after each word starts.
--   bursts    sequential, wrapping inside the burst's aligned block.
--   storage   16-bit words, word index = BA*2^22 + row*2^9 + column (the
--             controller's ADDRESS_IN(24 downto 1), :300, :433-438), in
--             64K-byte pages made on first use; a word never written reads
--             FILL.
--   MEM_FILE  loaded at time 0, the bench's memory-image format: lines
--             "w n v1 ... vn", words w..w+n-1 (word w holds bytes 2w, bits
--             7:0, and 2w+1, bits 15:8: :302-305, :449-453).
--   PEEK      PEEK_DATA is the byte at PEEK_ADDR, read without the bus.
--   asserts   (severity error) a READ or WRITE to a bank with no open row,
--             an ACT to a bank with a row open, an MRS outside the values
--             above.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity sdram_model is
generic (MEM_FILE : string := "";   -- the image, the memory-image format; "" = none
         FILL     : natural := 0);  -- the word a never-written word reads
port (CLK  : in std_logic;          -- the chip's clock: not clk_mem
      CKE, CS_N, RAS_N, CAS_N, WE_N, DQML, DQMH : in std_logic;
      BA   : in std_logic_vector(1 downto 0);
      A    : in std_logic_vector(12 downto 0);
      DQ   : inout std_logic_vector(15 downto 0);
      PEEK_ADDR : in natural := 0;    -- a byte address, read without the bus
      PEEK_DATA : out std_logic_vector(7 downto 0));
end sdram_model;

architecture sim of sdram_model is
	constant PAGE_BITS : natural := 15;                  -- 32K words = 64K bytes a page
	constant PAGES     : natural := 2 ** (24 - PAGE_BITS);
	type page_t is array (0 to 2 ** PAGE_BITS - 1) of natural range 0 to 65535;
	type page_ptr is access page_t;
	type store_t is array (0 to PAGES - 1) of page_ptr;
	type row_t is array (0 to 3) of integer;            -- -1: no row open
	constant RING_LEN : natural := 16;
	type ring_word is array (0 to RING_LEN - 1) of integer; -- a word index to drive, or -1
begin
	process
		variable store : store_t;      -- all null: every word reads FILL
		variable rows  : row_t := (others => -1);
		variable cl    : natural := 3;
		variable bl    : natural := 1;
		variable ring  : ring_word := (others => -1);
		variable edge  : natural := 0;
		-- the write burst in progress
		variable wr_left : natural := 0;
		variable wr_base, wr_col, wr_i : natural := 0;
		variable cmd   : std_logic_vector(3 downto 0);
		variable b, col, w : natural;
		variable loaded : boolean := false;
		variable driving : boolean := false;     -- DQ holds a read word
		variable peek_at : integer := -1;        -- the address PEEK_DATA shows, -1 after a write

		impure function rd(word : natural) return natural is
		begin
			if store(word / 2 ** PAGE_BITS) = null then
				return FILL;
			end if;
			return store(word / 2 ** PAGE_BITS)(word mod 2 ** PAGE_BITS);
		end function;

		procedure wr(word : natural; v : natural) is
			variable p : natural := word / 2 ** PAGE_BITS;
		begin
			if store(p) = null then
				store(p) := new page_t'(others => FILL);
			end if;
			store(p)(word mod 2 ** PAGE_BITS) := v;
			peek_at := -1;
		end procedure;

		-- a word through the byte lanes: DQML '0' takes bits 7:0, DQMH '0' bits 15:8
		procedure wr_lanes(word : natural) is
			variable old : natural := rd(word);
			variable lo, hi : natural;
		begin
			lo := old mod 256; hi := old / 256;
			if DQML = '0' then lo := to_integer(unsigned(to_x01(DQ(7 downto 0)))); end if;
			if DQMH = '0' then hi := to_integer(unsigned(to_x01(DQ(15 downto 8)))); end if;
			wr(word, hi * 256 + lo);
		end procedure;

		procedure load is
			file f : text;
			variable st : file_open_status;
			variable l : line;
			variable w0, n, v : integer;
			variable ok : boolean;
		begin
			file_open(st, f, MEM_FILE, read_mode);
			assert st = open_ok report "sdram_model: cannot open MEM_FILE " & MEM_FILE severity failure;
			while not endfile(f) loop
				readline(f, l);
				read(l, w0, ok);
				if ok then
					read(l, n);
					for i in 0 to n - 1 loop
						read(l, v);
						wr(w0 + i, v);
					end loop;
				end if;
			end loop;
			file_close(f);
		end procedure;

		procedure peek is
			variable word : natural := (PEEK_ADDR / 2) mod 2 ** 24;
			variable v : natural;
		begin
			if peek_at = PEEK_ADDR then
				return;
			end if;
			v := rd(word);
			if PEEK_ADDR mod 2 = 1 then v := v / 256; else v := v mod 256; end if;
			PEEK_DATA <= std_logic_vector(to_unsigned(v, 8));
			peek_at := PEEK_ADDR;
		end procedure;

		-- the burst's word i from the starting column, wrapping in the aligned block
		function burst_col(c, i, len : natural) return natural is
		begin
			return (c - c mod len) + (c + i) mod len;
		end function;
	begin
		if not loaded then
			if MEM_FILE /= "" then
				load;
			end if;
			loaded := true;
			DQ <= (others => 'Z');
			peek;
		end if;
		wait until rising_edge(CLK) or PEEK_ADDR'event;
		if rising_edge(CLK) then
			edge := edge + 1;
			-- the read data for this edge
			-- (DQ is assigned only when it changes: 16 resolved signals, every edge otherwise)
			if ring(edge mod RING_LEN) >= 0 then
				w := rd(ring(edge mod RING_LEN));
				DQ <= std_logic_vector(to_unsigned(w, 16));
				driving := true;
				ring(edge mod RING_LEN) := -1;
			elsif driving then
				DQ <= (others => 'Z');
				driving := false;
			end if;
			-- a write burst's next words
			if wr_left > 0 then
				wr_lanes(wr_base + burst_col(wr_col, wr_i, bl));
				wr_i := wr_i + 1;
				wr_left := wr_left - 1;
			end if;
			cmd := CS_N & RAS_N & CAS_N & WE_N;
			if CKE = '1' and CS_N = '0' then
				b := to_integer(unsigned(to_x01(BA)));
				case cmd is
				when "0000" =>   -- MRS
					assert A(3) = '0' report "sdram_model: interleaved bursts are not modelled" severity error;
					case A(6 downto 4) is
					when "010" => cl := 2;
					when "011" => cl := 3;
					when others => assert false report "sdram_model: MRS CAS latency not 2 or 3" severity error;
					end case;
					case A(2 downto 0) is
					when "000" => bl := 1;
					when "001" => bl := 2;
					when "010" => bl := 4;
					when "011" => bl := 8;
					when others => assert false report "sdram_model: MRS burst length not 1, 2, 4 or 8" severity error;
					end case;
				when "0011" =>   -- ACT
					assert rows(b) < 0 report "sdram_model: ACT to a bank with a row open" severity error;
					rows(b) := to_integer(unsigned(to_x01(A)));
				when "0101" =>   -- READ
					assert rows(b) >= 0 report "sdram_model: READ to a bank with no row open" severity error;
					if rows(b) >= 0 then
						col := to_integer(unsigned(to_x01(A(8 downto 0))));
						for i in 0 to bl - 1 loop
							ring((edge + cl + i) mod RING_LEN) := b * 2 ** 22 + rows(b) * 2 ** 9 + burst_col(col, i, bl);
						end loop;
						if A(10) = '1' then rows(b) := -1; end if;
					end if;
				when "0100" =>   -- WRITE
					assert rows(b) >= 0 report "sdram_model: WRITE to a bank with no row open" severity error;
					if rows(b) >= 0 then
						col := to_integer(unsigned(to_x01(A(8 downto 0))));
						wr_base := b * 2 ** 22 + rows(b) * 2 ** 9;
						wr_col := col;
						wr_lanes(wr_base + col);
						wr_i := 1;
						wr_left := bl - 1;
						if A(10) = '1' then rows(b) := -1; end if;
					end if;
				when "0010" =>   -- PRE
					if A(10) = '1' then rows := (others => -1); else rows(b) := -1; end if;
				when others =>   -- REF, NOP, burst stop
					null;
				end case;
			end if;
		end if;
		peek;
	end process;
end sim;
