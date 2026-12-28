---------------------------------------------------------------------------
-- probe_pkg.vhd: the whole-core GHDL bench's probe signals (the
-- Atari800_Faults test core). The sim-only patched copies of
-- atari800core.vhd, cpu.vhd and cpu_65xx.vhd (sim/core/core_files.py's
-- TAP_PATCHES) assign them; tb_core reads them. They drive nothing in the
-- design.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- From atari800core (the signals of fault1's port map,
-- atari800core.vhd:748-766, and the CPU's address, :435):
--   probe_cpu_ready   MEMORY_READY_CPU     probe_antic_ready  MEMORY_READY_ANTIC
--   probe_enable_179  ANTIC_ENABLE_179     probe_write_n      R_W_N
--   probe_addr        PBI_ADDR_INT         probe_cpu_addr     CPU_ADDR
--   probe_wdata       WRITE_DATA(7:0)      probe_rdata_raw    MEMORY_DATA(7:0)
--   probe_rdata       MEMORY_DATA_F        probe_wr_*         the chips' faulted write enables
-- From cpu.vhd's cpu_65xx (its debug ports, open upstream): probe_pc, probe_a,
-- probe_x, probe_y, probe_s, probe_p. From cpu_65xx: probe_opfetch, '1' in a
-- clock whose rising edge latches an opcode (cpu_65xx.vhd:978-986).
-- The other way, the one signal the bench drives into the design (core_files.py's
-- CONTROL_PATCHES): ctl_blk_hold, '1' in the control run whose Incognito never
-- clears BLK; '0' in every other run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package core_probe_pkg is
	signal probe_cpu_ready, probe_antic_ready, probe_enable_179, probe_write_n, probe_opfetch : std_logic;
	signal probe_addr, probe_cpu_addr : std_logic_vector(15 downto 0);
	signal probe_wdata, probe_rdata_raw, probe_rdata : std_logic_vector(7 downto 0);
	signal probe_wr_gtia, probe_wr_pokey, probe_wr_pia, probe_wr_antic : std_logic;
	signal probe_pc : unsigned(15 downto 0);
	signal probe_a, probe_x, probe_y, probe_s, probe_p : unsigned(7 downto 0);
	signal ctl_blk_hold : std_logic := '0';
end core_probe_pkg;
