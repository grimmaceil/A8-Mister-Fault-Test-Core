---------------------------------------------------------------------------
-- lean/vbxe.vhd: the lean build's stand-in for VBXE, for the whole-core
-- GHDL bench (the Atari800_Faults test core): the outputs VBXE gives while
-- it is Disabled (VBXE_SWITCH '0'), without its processes. See
-- sim/core/README.md, "The lean build".
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold. The entity declaration is VBXE's own,
-- copied so the stand-in keeps its ports: rtl/common/a8core/vbxe.vhdl:25-109,
-- (c) 2026 Wojciech Mostowski, under the terms in that file's header.
---------------------------------------------------------------------------
-- The outputs, with ENABLE '0' and no register ever written (WR_EN is
-- VBXE_WRITE_ENABLE, which address_decoder.vhdl:1321-1322 raises only with
-- VBXE_SWITCH '1'). vbxe.vhdl's lines:
--   gtia_clip_out, gtia_xcolor_out: clip_reg and xcolor2_reg (:563-564),
--     which take gtia_clip_in and gtia_xcolor_in at the clock after they
--     change (:841-848, :1030-1031) and at reset (:940-942): the inputs, a
--     clock later.
--   gtia_highres_mod, gtia_active_hr_mod, gtia_prior_mod, map_pf0-2: GTIA's
--     own signals passed through (:399-401, :409-411, :553-554): the XDL
--     branch needs ENABLE '1' (:418) and the XCOLOR one xcolor_reg '1'
--     (:539), '0' from reset (:940).
--   pf_palette, ov_palette "00" (gtia_palette_reg :943, xdl_pf_pal_set_reg
--     :925, xdl_ov_pal_reg :923; :402-406, :559-560); ov_pixel x"00",
--     ov_pixel_active '0' (:407-408, :561-562); xcolor '0' (:558, :940).
--   irq_n '1' (:566: not(enable and ...)).
--   memac_check '0' (:633-642: mems_reg(7) and memb_reg(7 downto 6) are 0
--     from reset, :891-893); memac_data_out x"00" (:1243; :1307 only for a
--     MEMAC access); memac_request_complete '0' (:1242, :655).
--   vram_addr, vram_data, vram_request, vram_wr_en: 0 (:1235-1238; the
--     XDL, MEMAC and blitter accesses need registers written).
-- Two outputs the core reads only with VBXE_SWITCH '1' get the block's
-- default, not its value: data_out x"FF" (:859; the real one follows ADDR
-- through the register file, :856-883; read only at address_decoder.vhdl:
-- 1321-1325) and r_out, g_out, b_out x"00" (the palette RAM's lookup of
-- GTIA's colour, :629-631; atari800core.vhd:857-859 takes them only with
-- VBXE_SWITCH '1').
-- The check: ENABLE or WR_EN '1' at a clock edge stops the run (the lean
-- build does not model VBXE in use).
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity VBXE is
generic (
	cycle_length : integer := 16; -- Currently unused, but leave just in case
	atmap_bram : boolean := true;
	palette_path : string := "rtl/vbxe/"
);
port (
	clk : in std_logic;
	enable : in std_logic;
	ver_127 : in std_logic := '0';
	turbo : in std_logic := '0';
	gtia_clip_in : in std_logic := '0';
	gtia_clip_out : out std_logic;
	gtia_xcolor_in : in std_logic := '0';
	gtia_xcolor_out : out std_logic;
	soft_reset : in std_logic;
	enable_179 : in std_logic; -- Original Atari speed (based on Antic enable, always active)
	reset_n : in std_logic;
	power_reset : in std_logic := '0';
	pal : in std_logic := '1';
	interlace_field_on : in std_logic := '0';
	addr : in std_logic_vector(4 downto 0); -- 32 registers based at $D640/$D740
	data_in: in std_logic_vector(7 downto 0); -- for register write
	wr_en : in std_logic; -- reading or writing registers?
	data_out: out std_logic_vector(7 downto 0); -- for register read

	-- Palette look up interface
	palette_get_color : in std_logic_vector(7 downto 0);
	palette_get_index : in std_logic_vector(1 downto 0);
	r_out : out std_logic_vector(7 downto 0);
	g_out : out std_logic_vector(7 downto 0);
	b_out : out std_logic_vector(7 downto 0);

	-- Palette upload
	VBXE_UPLOAD_PALETTE_RGB : IN STD_LOGIC_VECTOR(2 downto 0);
	VBXE_UPLOAD_PALETTE_INDEX : IN STD_LOGIC_VECTOR(7 downto 0);
	VBXE_UPLOAD_PALETTE_COLOR : IN STD_LOGIC_VECTOR(6 downto 0);

	-- MEMAC
	memac_address : in std_logic_vector(15 downto 0);
	memac_write_enable : in std_logic;
	memac_cpu_access : in std_logic;
	memac_antic_access : in std_logic;
	memac_check : out std_logic;
	memac_data_in : in std_logic_vector(7 downto 0);
	memac_data_out : out std_logic_vector(7 downto 0);
	memac_request : in std_logic;
	memac_request_complete : out std_logic;
	-- Blitter irq
	irq_n : out std_logic;

	gtia_highres : in std_logic;
	gtia_highres_mod : out std_logic;
	gtia_active_hr : in std_logic_vector(1 downto 0);
	gtia_active_hr_mod : out std_logic_vector(1 downto 0);
	gtia_prior : in std_logic_vector(7 downto 0);
	gtia_prior_mod : out std_logic_vector(9 downto 0);
	gtia_prior_raw : in std_logic_vector(9 downto 0);
	gtia_pf0 : in std_logic_vector(7 downto 0);
	gtia_pf1 : in std_logic_vector(7 downto 0);
	gtia_pf2 : in std_logic_vector(7 downto 0);
	gtia_pf3 : in std_logic_vector(7 downto 0);
	map_pf0 : out std_logic_vector(7 downto 0);
	map_pf1 : out std_logic_vector(7 downto 0);
	map_pf2 : out std_logic_vector(7 downto 0);
	pf_palette : out std_logic_vector(1 downto 0);
	ov_palette : out std_logic_vector(1 downto 0);
	ov_pixel : out std_logic_vector(7 downto 0);
	ov_pixel_active : out std_logic;
	xcolor : out std_logic;

	video_clock_antic_highres : in std_logic;
	video_clock_antic_lowres : in std_logic;
	video_clock_vbxe : in std_logic;
	gtia_hpos : in std_logic_vector(7 downto 0);
	vsync : in std_logic;

	vram_addr : out std_logic_vector(18 downto 0);
	vram_data : out std_logic_vector(7 downto 0);
	vram_data_in : in std_logic_vector(7 downto 0);
	vram_request : out std_logic;
	vram_wr_en : out std_logic;
	vram_request_complete : in std_logic
);
end VBXE;

architecture lean of VBXE is
begin
	-- clip_reg and xcolor2_reg: the inputs at the first clock after they change
	follow : process
	begin
		wait until rising_edge(clk);
		gtia_clip_out <= gtia_clip_in;
		gtia_xcolor_out <= gtia_xcolor_in;
		wait on gtia_clip_in, gtia_xcolor_in;
	end process;

	gtia_highres_mod <= gtia_highres;
	gtia_active_hr_mod <= gtia_active_hr;
	gtia_prior_mod <= gtia_prior_raw;
	map_pf0 <= gtia_pf0;
	map_pf1 <= gtia_pf1;
	map_pf2 <= gtia_pf2;

	pf_palette <= "00";
	ov_palette <= "00";
	ov_pixel <= (others => '0');
	ov_pixel_active <= '0';
	xcolor <= '0';
	irq_n <= '1';
	memac_check <= '0';
	memac_data_out <= (others => '0');
	memac_request_complete <= '0';
	vram_addr <= (others => '0');
	vram_data <= (others => '0');
	vram_request <= '0';
	vram_wr_en <= '0';

	data_out <= x"FF";
	r_out <= (others => '0');
	g_out <= (others => '0');
	b_out <= (others => '0');

	-- wakes only when ENABLE or WR_EN changes; they are sampled at the next rising edge, as a flop takes them
	check : process
	begin
		wait until enable = '1' or wr_en = '1';
		wait until rising_edge(clk);
		assert not (enable = '1' or wr_en = '1')
			report "lean VBXE: enabled or written; the lean build does not model VBXE in use: run the full build"
			severity failure;
	end process;
end lean;
