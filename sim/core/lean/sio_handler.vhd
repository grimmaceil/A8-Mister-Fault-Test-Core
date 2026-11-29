---------------------------------------------------------------------------
-- lean/sio_handler.vhd: the lean build's stand-in for sio_handler (the
-- disk side of the MiSTer's SIO emulation: Main_MiSTer's drives through
-- the UART registers), for the whole-core GHDL bench (the Atari800_Faults
-- test core): its outputs with no disk, the HPS never touching it. See
-- sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/sioemu/sio_handler.vhdl:24-47 ((c) 2017 mark watson) so the
-- stand-in keeps its ports.
---------------------------------------------------------------------------
-- The serial console is not cut: SIO_OUT, the pin the bench traces, is
-- atari800core's SIO_TXD after fault_inject (atari800top.vhd:491), and
-- sio_handler only listens to it (SIO_DATA_OUT => emu_sio_rxd, :495, :592);
-- SEROUT's writes are traced on the CPU's bus.
-- With EN and WR_EN '0' (the bench's UART_ENABLE and UART_WR: no HPS
-- access) the outputs are (sio_handler.vhdl's lines):
--   SIO_DATA_IN '1': p2s_transmit_reg (:501), '1' from reset (:160), changed
--     only by a byte from the transmit FIFO (:365-371), which only a write
--     with WR_EN at address 0 fills (:195-197). It is the Atari's serial
--     input (sio_rxd, atari800top.vhd:507-510, SIO Emu), idle high.
--   DATA_OUT x"0000": data_out_reg (:502), 0 from reset (:161), changed only
--     with EN '1' (:252).
-- The check: EN or WR_EN '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

ENTITY sio_handler IS
PORT
(
	CLK : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(4 DOWNTO 0);
	CPU_DATA_IN : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
	EN : IN STD_LOGIC;
	WR_EN : IN STD_LOGIC;

	RESET_N : IN STD_LOGIC;

	-- clock for pokey
	POKEY_ENABLE : in std_logic;

	-- ATARI interface (in future we can also turbo load by directly hitting memory...)
	SIO_DATA_IN  : out std_logic;
	SIO_COMMAND : in std_logic;
	SIO_DATA_OUT : in std_logic;
	SIO_CLK_OUT : in std_logic;

	-- CPU interface
	DATA_OUT : OUT STD_LOGIC_VECTOR(15 DOWNTO 0)
);
END sio_handler;

architecture lean of sio_handler is
begin
	SIO_DATA_IN <= '1';
	DATA_OUT <= (others => '0');

	check : process
	begin
		wait until EN = '1' or WR_EN = '1';
		wait until rising_edge(CLK);
		assert not (EN = '1' or WR_EN = '1')
			report "lean sio_handler: the HPS's UART accessed; the lean build does not model a disk: run the full build"
			severity failure;
	end process;
end lean;
