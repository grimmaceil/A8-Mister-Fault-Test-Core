---------------------------------------------------------------------------
-- lean/large_bram.vhd: the lean build's stand-in for large_bram (VBXE's
-- 512K of video RAM), for the whole-core GHDL bench (the Atari800_Faults
-- test core): its outputs while VBXE is Disabled, without its RAM. See
-- sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is copied from
-- rtl/common/components/large_bram.vhdl:7-19 so the stand-in keeps its ports.
---------------------------------------------------------------------------
-- Its only user is VBXE (atari800core.vhd:545-555), which with VBXE
-- Disabled never requests (lean/vbxe.vhd: vram_request '0'). Then
-- (large_bram.vhdl's lines): ready is request_reg, '0' from reset and
-- following req '0' (:41-51); q (:39) is the two spram blocks' word at the
-- address VBXE holds, 0 (lean/vbxe.vhd: vram_addr 0), never written: an
-- altsyncram with no init file, powered up to 0 (rtl/bram.vhd:11-35, :76-90),
-- x"00".
-- The check: req or we '1' at a clock edge stops the run.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

ENTITY large_bram IS
   PORT
   (
      clk:      IN std_logic;
      reset_n:    IN std_logic := '1';
      data:       IN std_logic_vector(7 DOWNTO 0);
      address:    IN std_logic_vector(18 downto 0);
      req:        IN std_logic;
      we:         IN std_logic;
      ready:      OUT std_logic;
      q:          OUT std_logic_vector(7 DOWNTO 0)
   );
END large_bram;

architecture lean of large_bram is
begin
	ready <= '0';
	q <= (others => '0');

	check : process
	begin
		wait until req = '1' or we = '1';
		wait until rising_edge(clk);
		assert not (req = '1' or we = '1')
			report "lean large_bram: a VBXE RAM access; the lean build does not model VBXE in use: run the full build"
			severity failure;
	end process;
end lean;
