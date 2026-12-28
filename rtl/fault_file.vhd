---------------------------------------------------------------------------
-- fault_file.vhd: receives a faults file (.flt) for the Atari800_Faults
-- test core, refuses a wrong one whole, and raises the info popups.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- The file (fault_inject_pkg has the table; sim/flt.py writes one): 48
-- bytes. "A8FL", the version (1 or 2), the body length (40), the 16-bit
-- sum of the body, low byte first; then the 40 body bytes: the fault
-- vector, byte for byte. Version 1 has 28 field bytes and 12 reserved
-- ones that must be 0; version 2 adds the inputs in 28-32 and 34 and, since
-- v0.6, the MMU's byte 33 (35-39 still reserved), so this core reads both.
--
-- A download is the time DOWNLOAD is '1': Atari800.sv gives ioctl_download
-- while ioctl_index is 1, so no other file's bytes are taken (WR is raw
-- ioctl_wr, and pulses for every cartridge, disk and ROM). At DOWNLOAD's
-- rise the byte count, the sum and the flags valid, refused and bad go to
-- 0. Each clock with DOWNLOAD and WR '1' takes DATA as the byte at the
-- count's position, the clock of the rise included; then the count goes
-- up, and stops at 63, so a long file can't wrap back into byte 0. The
-- block counts the bytes itself and doesn't read ioctl_addr.
--
-- A byte is bad if: at 0-3 it isn't the magic's byte; at 4 it isn't 1
-- or 2 (the version); at 5 it isn't the body length; at 8-47 it has a bit
-- outside byte_mask(position - 8), which is 0 for the reserved bytes; at
-- 36-47 of a version-1 file it isn't 0. Bytes 6-7 are kept as the
-- expected sum, bytes 8-47 are added up and go into the staging
-- registers, ANDed with their mask (a reserved byte's registers are
-- constant 0, and synthesis drops them).
--
-- At DOWNLOAD's fall:
--   no byte came         an empty file: no faults. valid stays '0'.
--                        Popup 3.
--   48 bytes, none bad,  accepted: valid <= '1'. Popup 1, or 3 if all 40
--   the sums agree       body bytes are 0.
--   anything else        refused <= '1'. Popup 2.
-- FILE_FAULTS is the staging registers while valid is '1' and all 0
-- otherwise: 0 from the first clock of a download until that download is
-- accepted, so a file is applied whole or not at all. fault_config takes
-- it at the Atari's reset, with the menu's picks.
--
-- At ARESET's fall (the end of each reset of the Atari): popup 4 if valid
-- is '1' and some field byte is not 0; else popup 2 if refused is '1'.
-- Main_MiSTer drops a popup that arrives while the OSD is open, so the
-- one at the reset is the one that is seen (ruling PB22). A download's
-- popup in the same clock wins; valid and refused are both '0' during a
-- download, so a reset that ends in one raises nothing.
--
-- A popup is INFO_REQ '1' for one clock with its code on INFO (1 loaded,
-- 2 refused, 3 no faults, 4 active): hps_io keeps INFO at INFO_REQ's
-- rising edge. Two popups in two clocks in a row (ARESET falling in the
-- clock after DOWNLOAD falls) would be one edge, the first one's.
--
-- FILE_FAULTS is a plain std_logic_vector, not the package's fault_vec:
-- Atari800.sv connects it (ruling PB11).
--
-- Every register has its power-up value in its declaration (all 0); there
-- is no reset. Registers and logic only: no RAM or ROM (FR4). The checks
-- are equality and range compares, with no case on the position and no
-- table of constants (ruling PB2).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.fault_inject_pkg.all;

entity fault_file is
port (
	CLK         : in  std_logic;                        -- clk_sys
	ARESET      : in  std_logic;                        -- atari800top ARESET
	DOWNLOAD    : in  std_logic;                        -- ioctl_download while ioctl_index = 1
	WR          : in  std_logic;                        -- ioctl_wr
	DATA        : in  std_logic_vector(7 downto 0);     -- ioctl_dout
	FILE_FAULTS : out std_logic_vector(319 downto 0);   -- the accepted file's 40 body bytes; else all 0
	INFO_REQ    : out std_logic;                        -- one clock; hps_io acts on its rising edge
	INFO        : out std_logic_vector(7 downto 0)      -- 1 loaded, 2 refused, 3 no faults, 4 active
);
end fault_file;

architecture rtl of fault_file is
	constant NO_FAULTS : fault_vec := (others => '0');
	constant COUNT_MAX : natural := 63;                         -- where the byte count stops
	constant BODY_AT   : natural := FLT_FILE_LEN - FLT_BODY_LEN; -- the body's first byte, 8

	constant INFO_LOADED   : std_logic_vector(7 downto 0) := x"01";
	constant INFO_REFUSED  : std_logic_vector(7 downto 0) := x"02";
	constant INFO_NOFAULTS : std_logic_vector(7 downto 0) := x"03";
	constant INFO_ACTIVE   : std_logic_vector(7 downto 0) := x"04";

	signal download_old : std_logic := '0';
	signal areset_old   : std_logic := '0';
	signal count        : unsigned(5 downto 0) := (others => '0');   -- the bytes taken so far, up to 63
	signal sum          : unsigned(15 downto 0) := (others => '0');  -- of bytes 8-47
	signal sum_want     : unsigned(15 downto 0) := (others => '0');  -- bytes 6-7
	signal bad          : std_logic := '0';                          -- a byte of this download was bad
	signal v1           : std_logic := '0';                          -- this download is a version-1 file
	signal valid        : std_logic := '0';                          -- the last download was accepted
	signal refused      : std_logic := '0';                          -- the last download was refused
	signal stage        : fault_vec := (others => '0');              -- bytes 8-47, masked
	signal req_reg      : std_logic := '0';
	signal info_reg     : std_logic_vector(7 downto 0) := (others => '0');
begin
	process(CLK)
		variable c   : unsigned(5 downto 0);
		variable s   : unsigned(15 downto 0);
		variable b   : std_logic;
		variable pos : natural range 0 to COUNT_MAX;
	begin
		if rising_edge(CLK) then
			download_old <= DOWNLOAD;
			areset_old   <= ARESET;
			req_reg      <= '0';

			-- the end of a reset: say what is in force
			if ARESET = '0' and areset_old = '1' then
				if valid = '1' and stage /= NO_FAULTS then
					req_reg  <= '1';
					info_reg <= INFO_ACTIVE;
				elsif refused = '1' then
					req_reg  <= '1';
					info_reg <= INFO_REFUSED;
				end if;
			end if;

			c := count;
			s := sum;
			b := bad;

			-- a download starts
			if DOWNLOAD = '1' and download_old = '0' then
				c := (others => '0');
				s := (others => '0');
				b := '0';
				valid   <= '0';
				refused <= '0';
			end if;

			-- a byte of it
			if DOWNLOAD = '1' and WR = '1' then
				pos := to_integer(c);
				for k in 0 to 3 loop
					if pos = k and DATA /= FLT_MAGIC(8 * k + 7 downto 8 * k) then
						b := '1';
					end if;
				end loop;
				if pos = 4 then
					if unsigned(DATA) = 0 or unsigned(DATA) > FLT_VERSION then
						b := '1';
					end if;
					v1 <= not DATA(1);   -- 1 or 2 (any other refuses the file): bit 1 tells them apart
				end if;
				if pos = 5 and unsigned(DATA) /= FLT_BODY_LEN then
					b := '1';
				end if;
				if pos = 6 then
					sum_want(7 downto 0) <= unsigned(DATA);
				end if;
				if pos = 7 then
					sum_want(15 downto 8) <= unsigned(DATA);
				end if;
				if pos >= BODY_AT and pos < FLT_FILE_LEN then
					if (DATA and not byte_mask(pos - BODY_AT)) /= x"00"
					   or (v1 = '1' and pos >= BODY_AT + FLT_V1_BYTES and DATA /= x"00") then
						b := '1';
					end if;
					s := s + unsigned(DATA);
				end if;
				for k in 0 to FLT_BODY_LEN - 1 loop
					if pos = BODY_AT + k then
						stage(8 * k + 7 downto 8 * k) <= DATA and byte_mask(k);
					end if;
				end loop;
				if c /= COUNT_MAX then
					c := c + 1;
				end if;
			end if;

			-- it ends: accepted whole, or refused whole
			if DOWNLOAD = '0' and download_old = '1' then
				req_reg <= '1';
				if c = 0 then
					info_reg <= INFO_NOFAULTS;
				elsif c = FLT_FILE_LEN and b = '0' and s = sum_want then
					valid <= '1';
					if stage = NO_FAULTS then
						info_reg <= INFO_NOFAULTS;
					else
						info_reg <= INFO_LOADED;
					end if;
				else
					refused  <= '1';
					info_reg <= INFO_REFUSED;
				end if;
			end if;

			count <= c;
			sum   <= s;
			bad   <= b;
		end if;
	end process;

	FILE_FAULTS <= stage when valid = '1' else NO_FAULTS;
	INFO_REQ    <= req_reg;
	INFO        <= info_reg;
end rtl;
