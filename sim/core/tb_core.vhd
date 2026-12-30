---------------------------------------------------------------------------
-- tb_core.vhd: the whole-core GHDL bench's top (the Atari800_Faults test
-- core): atari800top with fault_config and fault_file beside it, wired as
-- Atari800.sv wires them, an SDRAM chip on the real sdram_statemachine's
-- pins, and the parts of Atari800.sv, hps_io and Main_MiSTer the core
-- needs; a trace of the run as text.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only. Mark Watson's notice:
-- "I am happy for anyone to use this for non-commercial use. If my vhdl
-- files are used commercially or otherwise sold, please contact me for
-- explicit permission at scrameta (gmail). This applies for source and
-- binary form and derived works." The Atari800_Faults .rbf is never sold,
-- or bundled with anything sold.
---------------------------------------------------------------------------
-- Generics: CASE_FILE (the case, read at elaboration), MEM_FILE (the SDRAM
-- image, sdram_model's format), LOG_FILE (the raw log). The formats are in
-- docs/superpowers/plans/2026-11-30-ghdl-whole-core-bench.md, "Formats".
--
-- The clocks: one process gives clk_mem (half period 4365 ps, 114.545
-- MHz), clk_sys (toggling with every second rising edge of clk_mem, 28.636
-- MHz: rtl/pll/pll_0002.v:36-41, both at 0 ps phase) and sdram_clk (not
-- clk_mem: Atari800.sv:779-802's altddio_out), in the same step.
--
-- The timeline, in clk_sys rising edges k from time 0:
--   0       the machine's status bits (all but 127:116 and 109:107) with
--           bit 0 '1' (Main_MiSTer's user_io_init sending the settings);
--           SET_RESET_IN and SET_PAUSE_IN '1'; RESET_N '0'
--   17      RESET_N '1' (low for the first 16 clocks)
--   4096    the .flt bytes, if any, to fault_file: DOWNLOAD '1', one WR
--           pulse each 4 clocks, then DOWNLOAD '0' (hps_io's ioctl,
--           Atari800.sv:624-626)
--   8192    the clock, if the case has one (record 12): RTC(64) toggles once, as
--           hps_io's command $22 does (sys/hps_io.sv:311, :499)
--   8192    bit 0 '0'; on STATUS_SET's rising edge the status takes
--           STATUS_IN (hps_io's status_set, fault_config.vhd:102)
--   8192 + 2^20 + 1024   the fault fields (127:116, 109:107): the OSD pick,
--           after fault_config's SETTLE_CLKS (fault_config.vhd:95)
--   + 64    SET_RESET_IN and SET_PAUSE_IN '0': the release. The R and F
--           lines at the first clock with ARESET '0'.
-- From there Main_MiSTer's poll (check_reset_pause, atari800.cpp), here every 2^15 clocks (1.1 ms), on HOT_KEYS:
-- F10 held is SET_RESET_IN, F9 held the same on an XL/XE and SET_RESET_RNMI_IN on a 400/800, and any of them or
-- the pause key held is SET_PAUSE_IN. Without its new RAM pattern at F10. c goes on through a reset, by the clock.
-- The DMA test instead: after SDRAM_READY, SET_RESET_IN '0' with
-- SET_PAUSE_IN '1' (Main_MiSTer's downloads run paused), 48 bytes written
-- through HPS_DMA_* as Atari800.sv:451-476 does it (HPS_DMA_REQ held until
-- HPS_DMA_READY), read back, and peeked in the chip: an M line each.
-- The trace is sampled at clk_sys rising edges (the values the core's
-- flops take there). c counts ANTIC_ENABLE_179 pulses from the release
-- (one Atari cycle: shared_enable.vhdl). T0 is the release or, with
-- record 4 = 1, the cartridge's entry (the E line), or with 2 the Incognito's
-- lock (the L line: the first write to $D380 with bit 7); keys, snaps, PC windows
-- and the stop count from T0. At the stop: the X line, the log closed, the
-- clock process ends.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.core_probe_pkg.all;

entity tb_core is
generic (CASE_FILE, MEM_FILE, LOG_FILE : string := "");  -- "": an empty case (the build's --no-run)
end tb_core;

architecture sim of tb_core is
	constant HALF : time := 4365 ps;
	constant SETTLE : natural := 2 ** 20;                 -- fault_config's SETTLE_CLKS (fault_config.vhd:95)
	constant K_RESET_N : natural := 17;
	constant K_FLT : natural := 4096;
	constant K_BIT0 : natural := 8192;
	constant K_PICK : natural := K_BIT0 + SETTLE + 1024;
	constant K_RELEASE : natural := K_PICK + 64;
	constant SNAP_LEN : natural := 262 * 114;             -- one NTSC frame's cycles

	-- the case (records 1-11)
	type nat_array is array (natural range <>) of natural;
	type case_t is record
		status : std_logic_vector(127 downto 0);
		cart : natural;
		nflt : natural;
		flt : nat_array(0 to 4095);
		t0 : natural;
		nkeys : natural;
		key_c, key_code, key_ext, key_down : nat_array(0 to 255);
		nsnaps : natural;
		snap : nat_array(0 to 63);
		npcs : natural;
		pc1, pc2 : nat_array(0 to 15);
		has_reads : boolean;
		rd_lo, rd_hi : natural;
		stop : natural;
		dmatest : boolean;
		heartbeat : natural;
		rtc : std_logic_vector(63 downto 0);
		blk_hold : std_logic;
	end record;

	impure function read_case(name : string) return case_t is
		file f : text;
		variable st : file_open_status;
		variable l : line;
		variable r : case_t;
		variable code, a, b, c, d : integer;
		variable ok : boolean;
	begin
		r.status := (others => '0'); r.cart := 0; r.nflt := 0; r.t0 := 0; r.nkeys := 0; r.nsnaps := 0;
		r.npcs := 0; r.has_reads := false; r.rd_lo := 0; r.rd_hi := 0; r.stop := 0; r.dmatest := false;
		r.heartbeat := 0; r.rtc := (others => '0'); r.blk_hold := '0';
		r.flt := (others => 0); r.key_c := (others => 0); r.key_code := (others => 0); r.key_ext := (others => 0);
		r.key_down := (others => 0); r.snap := (others => 0); r.pc1 := (others => 0); r.pc2 := (others => 0);
		if name = "" then
			return r;
		end if;
		file_open(st, f, name, read_mode);
		assert st = open_ok report "tb_core: cannot open CASE_FILE " & name severity failure;
		while not endfile(f) loop
			readline(f, l);
			read(l, code, ok);
			if ok then
				case code is
				when 1 => read(l, a); read(l, b);
					r.status(16 * a + 15 downto 16 * a) := std_logic_vector(to_unsigned(b, 16));
				when 2 => read(l, a); r.cart := a;
				when 3 => read(l, a); r.flt(r.nflt) := a; r.nflt := r.nflt + 1;
				when 4 => read(l, a); r.t0 := a;
				when 5 => read(l, a); read(l, b); read(l, c); read(l, d);
					r.key_c(r.nkeys) := a; r.key_code(r.nkeys) := b; r.key_ext(r.nkeys) := c; r.key_down(r.nkeys) := d;
					r.nkeys := r.nkeys + 1;
				when 6 => read(l, a); r.snap(r.nsnaps) := a; r.nsnaps := r.nsnaps + 1;
				when 7 => read(l, a); read(l, b); r.pc1(r.npcs) := a; r.pc2(r.npcs) := b; r.npcs := r.npcs + 1;
				when 8 => read(l, a); read(l, b); r.has_reads := true; r.rd_lo := a; r.rd_hi := b;
				when 9 => read(l, a); r.stop := a;
				when 10 => read(l, a); r.dmatest := a /= 0;
				when 11 => read(l, a); r.heartbeat := a;
				when 12 => read(l, a); read(l, b);
					r.rtc(16 * a + 15 downto 16 * a) := std_logic_vector(to_unsigned(b, 16));
				when 13 => read(l, a); if a /= 0 then r.blk_hold := '1'; end if;
				when others => assert false report "tb_core: unknown case record " & integer'image(code) severity failure;
				end case;
			end if;
		end loop;
		file_close(f);
		return r;
	end function;

	constant CS : case_t := read_case(CASE_FILE);

	function machine_bits(s : std_logic_vector(127 downto 0)) return std_logic_vector is
		variable v : std_logic_vector(127 downto 0) := s;
	begin
		v(127 downto 116) := (others => '0');
		v(109 downto 107) := (others => '0');
		v(0) := '1';
		return v;
	end function;

	-- the clocks
	signal clk_mem, clk_sys, sdram_clk : std_logic := '0';
	signal running : boolean := true;

	-- Atari800.sv's and hps_io's side
	signal reset_n : std_logic := '0';
	signal status : std_logic_vector(127 downto 0) := machine_bits(CS.status);
	signal set_reset, set_pause : std_logic := '1';
	signal set_rnmi : std_logic := '0';
	signal hot : std_logic_vector(2 downto 0);            -- pause, power, RESET
	signal ps2_key : std_logic_vector(10 downto 0) := (others => '0');
	signal rtc : std_logic_vector(64 downto 0) := '0' & CS.rtc;
	signal hps_dma_addr : std_logic_vector(25 downto 0) := (others => '0');
	signal hps_dma_req, hps_dma_read_enable : std_logic := '0';
	signal hps_dma_data_out : std_logic_vector(7 downto 0) := (others => '0');
	signal hps_dma_data_in : std_logic_vector(7 downto 0);
	signal hps_dma_ready, sdram_ready, areset : std_logic;
	signal ioctl_download, ioctl_wr : std_logic := '0';
	signal ioctl_dout : std_logic_vector(7 downto 0) := (others => '0');
	signal cart1_select : std_logic_vector(7 downto 0) := std_logic_vector(to_unsigned(CS.cart, 8));

	-- fault_config and fault_file
	signal fault_cfg, ffile_faults : std_logic_vector(319 downto 0);
	signal fstatus_in : std_logic_vector(127 downto 0);
	signal fstatus_set, finfo_req, xe : std_logic;
	signal finfo : std_logic_vector(7 downto 0);

	-- mister_glue
	signal pokeymax_config : std_logic_vector(38 downto 0);
	signal cpu_speed : std_logic_vector(5 downto 0);
	signal ram_size : std_logic_vector(3 downto 0);
	signal clk_conf, tape_pwm_config : std_logic_vector(2 downto 0);
	signal os_mode_800, os_800_16k, pal : std_logic;
	signal vbxe_mode : std_logic_vector(3 downto 0);
	signal clip_sides, gtia_xcolor, sio_mode, tape_pwm_invert, interlace_enable,
	       warm_reset_menu, cold_reset_menu : std_logic;

	-- the SDRAM pins
	signal sd_ba : std_logic_vector(1 downto 0);
	signal sd_a : std_logic_vector(12 downto 0);
	signal sd_dq : std_logic_vector(15 downto 0);
	signal sd_ncs, sd_nras, sd_ncas, sd_nwe, sd_dqmh, sd_dqml, sd_cke : std_logic;
	signal peek_addr : natural := 0;
	signal peek_data : std_logic_vector(7 downto 0);

	-- the outputs traced
	signal sio_out, sio_cmd : std_logic;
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

	glue : entity work.mister_glue
	port map (CLK => clk_sys, ARESET => areset, STATUS => status, POKEYMAX_CONFIG => pokeymax_config,
		CPU_SPEED => cpu_speed, RAM_SIZE => ram_size, OS_MODE_800 => os_mode_800, OS_800_16K => os_800_16k,
		PAL => pal, CLK_CONF => clk_conf, VBXE_MODE => vbxe_mode, CLIP_SIDES => clip_sides,
		GTIA_XCOLOR => gtia_xcolor, SIO_MODE => sio_mode, TAPE_PWM_INVERT => tape_pwm_invert,
		INTERLACE_ENABLE => interlace_enable, WARM_RESET_MENU => warm_reset_menu,
		COLD_RESET_MENU => cold_reset_menu, TAPE_PWM_CONFIG => tape_pwm_config, XE => xe);

	-- Atari800.sv:620-630
	ffile : entity work.fault_file
	port map (CLK => clk_sys, ARESET => areset, DOWNLOAD => ioctl_download, WR => ioctl_wr, DATA => ioctl_dout,
		FILE_FAULTS => ffile_faults, INFO_REQ => finfo_req, INFO => finfo);

	-- Atari800.sv:636-648
	fconfig : entity work.fault_config
	port map (CLK => clk_sys, ARESET => areset, STATUS => status, CONFIG => fault_cfg, STATUS_IN => fstatus_in,
		STATUS_SET => fstatus_set, MENU_MASK => open, FILE_FAULTS => ffile_faults, XE => xe, AUDIO_MUTE => open);

	-- Atari800.sv:653-760, the ports the bench plays (the plan's table)
	top : entity work.atari800top
	port map (
		CLK => clk_sys, CLK_SDRAM => clk_mem, RESET_N => reset_n, ARESET => areset,
		PAL => pal, CLIP_SIDES => clip_sides, GTIA_XCOLOR => gtia_xcolor,
		VGA_VS => open, VGA_HS => open, VGA_BLANK => open, VGA_PIXCE => open,
		VGA_B => open, VGA_G => open, VGA_R => open,
		interlace_enable => interlace_enable, interlace_field => open, interlace => open,
		HBLANK => open, VBLANK => open,
		POKEYMAX_CONFIG => pokeymax_config, AUDIO_L => open, AUDIO_R => open,
		SDRAM_BA => sd_ba, SDRAM_nCS => sd_ncs, SDRAM_nRAS => sd_nras, SDRAM_nCAS => sd_ncas,
		SDRAM_nWE => sd_nwe, SDRAM_DQMH => sd_dqmh, SDRAM_DQML => sd_dqml, SDRAM_CKE => sd_cke,
		SDRAM_A => sd_a, SDRAM_DQ => sd_dq,
		TURBOFREEZER_ROM_LOADED => '0', OSD_PAUSE => '0', SDRAM_READY => sdram_ready,
		HPS_DMA_ADDR => hps_dma_addr, HPS_DMA_REQ => hps_dma_req, HPS_DMA_READ_ENABLE => hps_dma_read_enable,
		HPS_DMA_DATA_OUT => hps_dma_data_out, HPS_DMA_DATA_IN => hps_dma_data_in, HPS_DMA_READY => hps_dma_ready,
		SET_RESET_IN => set_reset, SET_PAUSE_IN => set_pause,
		SET_FREEZER_IN => '1',            -- Main_MiSTer after a cold reboot (atari800.cpp:346)
		SET_RESET_RNMI_IN => set_rnmi, SET_OPTION_FORCE_IN => '0', SET_START_FORCE_IN => '0',
		SET_SPACE_FORCE_IN => '0',
		CART1_SELECT_IN => cart1_select, CART2_SELECT_IN => x"00",
		EMU_FLASH_REQUEST => open, EMU_FLASH_SLAVE => open, HOT_KEYS => hot,
		UART_ADDR => "00000", UART_ENABLE => '0', UART_WR => '0', UART_DATA_WRITE => x"00", UART_DATA_READ => open,
		TAPE_DATA => x"00000000", TAPE_DATA_WR => '0', TAPE_FIFO_FULL => open, TAPE_FIFO_EMPTY => open,
		TAPE_PWM_CONFIG => tape_pwm_config, TAPE_PWM_INVERT => tape_pwm_invert, TAPE_RESET => '0',
		TAPE_ACTIVE => open,
		PS2_KEY => ps2_key,
		CPU_SPEED => cpu_speed, RAM_SIZE => ram_size, OS_MODE_800 => os_mode_800, OS_800_16K => os_800_16k,
		PBI_MODE => '0', XEX_LOADER_MODE => '0', WARM_RESET_MENU => warm_reset_menu,
		COLD_RESET_MENU => cold_reset_menu, RTC => rtc, CLK_CONF => clk_conf,
		VBXE_MODE => vbxe_mode, VBXE_PALETTE_RGB => "000", VBXE_PALETTE_INDEX => x"00",
		VBXE_PALETTE_COLOR => "0000000", FAULT_CONFIG => fault_cfg,
		CPU_HALT => open,
		JOY1X => x"00", JOY1Y => x"00", JOY2X => x"00", JOY2Y => x"00",
		JOY3X => x"00", JOY3Y => x"00", JOY4X => x"00", JOY4Y => x"00",
		JOY1 => (others => '0'), JOY2 => (others => '0'), JOY3 => (others => '0'), JOY4 => (others => '0'),
		SIO_MODE => sio_mode, SIO_IN => '1', SIO_OUT => sio_out, SIO_CLKOUT => open, SIO_CLKIN => '1',
		SIO_CMD => sio_cmd, SIO_PROC => '1', SIO_MOTOR => open, SIO_IRQ => '1');

	ctl_blk_hold <= CS.blk_hold;

	chip : entity work.sdram_model
	generic map (MEM_FILE => MEM_FILE, FILL => 0)
	port map (CLK => sdram_clk, CKE => sd_cke, CS_N => sd_ncs, RAS_N => sd_nras, CAS_N => sd_ncas,
		WE_N => sd_nwe, DQML => sd_dqml, DQMH => sd_dqmh, BA => sd_ba, A => sd_a, DQ => sd_dq,
		PEEK_ADDR => peek_addr, PEEK_DATA => peek_data);

	main : process
		file log : text;
		variable st : file_open_status;
		variable l : line;
		variable k : natural := 0;                  -- clk_sys rising edges from time 0
		variable c : natural := 0;                  -- Atari cycles from the release
		variable released, logged_r : boolean := false;
		variable t0 : natural := 0;
		variable t0_known : boolean := false;
		variable entry_seen : boolean := false;
		variable rel : integer;                     -- c - t0
		variable next_key, next_snap : natural := 0;
		variable snap_k : integer := -1;            -- the snap in progress, or -1
		variable snap_end : natural := 0;
		variable last_pc : natural := 0;
		variable a, pc : natural;
		variable taken : std_logic;
		variable in_pc : boolean;
		variable old_set, old_info : std_logic := '0';
		variable old_sio, old_cmd : std_logic := 'U';
		variable flt_i : natural := 0;
		variable toggle : std_logic := '0';
		variable fv : std_logic_vector(319 downto 0);
		variable hb_next : natural;
		variable stop_cap : natural;

		procedure emit(variable ln : inout line) is
		begin
			writeline(log, ln);
		end procedure;

		function slv_nat(v : std_logic_vector) return natural is
		begin
			return to_integer(unsigned(to_x01(v)));
		end function;

		function nat_sl(n : natural) return std_logic is
		begin
			if n /= 0 then return '1'; else return '0'; end if;
		end function;

		function sl_nat(s : std_logic) return natural is
		begin
			if s = '1' then return 1; else return 0; end if;
		end function;

		procedure tick is
		begin
			wait until rising_edge(clk_sys);
			k := k + 1;
		end procedure;

		-- the DMA test: one byte through Atari800.sv's handshake (REQ until READY)
		procedure dma(addr : natural; we : boolean; d : natural; q : out natural) is
		begin
			hps_dma_addr <= std_logic_vector(to_unsigned(addr, 26));
			hps_dma_data_out <= std_logic_vector(to_unsigned(d, 8));
			if we then hps_dma_read_enable <= '0'; else hps_dma_read_enable <= '1'; end if;
			hps_dma_req <= '1';
			loop
				tick;
				exit when hps_dma_ready = '1';
			end loop;
			q := slv_nat(hps_dma_data_in);
			hps_dma_req <= '0';
			for i in 1 to 4 loop tick; end loop;
		end procedure;

		procedure dmatest is
			type block_t is array (0 to 2) of natural;
			constant BASES : block_t := (16#2000100#, 16#2701F00#, 16#28FFFF0#);
			variable q : natural;
			variable rd : nat_array(0 to 47);
		begin
			set_reset <= '0'; set_pause <= '1';
			for i in 1 to 64 loop tick; end loop;
			for b in 0 to 2 loop
				for i in 0 to 15 loop
					dma(BASES(b) + i, true, ((16 * b + i) * 37 + 5) mod 256, q);
				end loop;
			end loop;
			for b in 0 to 2 loop
				for i in 0 to 15 loop
					dma(BASES(b) + i, false, 0, q);
					rd(16 * b + i) := q;
				end loop;
			end loop;
			for b in 0 to 2 loop
				for i in 0 to 15 loop
					peek_addr <= BASES(b) + i - 16#2000000#;
					tick;
					write(l, string'("M ")); write(l, BASES(b) + i); write(l, ' '); write(l, 16 * b + i);
					write(l, ' '); write(l, ((16 * b + i) * 37 + 5) mod 256); write(l, ' '); write(l, rd(16 * b + i));
					write(l, ' '); write(l, slv_nat(peek_data));
					emit(l);
				end loop;
			end loop;
		end procedure;
	begin
		file_open(st, log, LOG_FILE, write_mode);
		assert st = open_ok report "tb_core: cannot open LOG_FILE " & LOG_FILE severity failure;
		report "case: flt " & integer'image(CS.nflt) & " keys " & integer'image(CS.nkeys) & " snaps "
			& integer'image(CS.nsnaps) & " pcs " & integer'image(CS.npcs) & " stop " & integer'image(CS.stop)
			& " t0 " & integer'image(CS.t0) & " cart " & integer'image(CS.cart);
		hb_next := CS.heartbeat;
		stop_cap := CS.stop + 2 * 1789773;          -- with T0 at the entry and no entry: give up 2 s later

		loop
			tick;

			-- hps_io's status_set: the status takes STATUS_IN at its rising edge
			if fstatus_set = '1' and old_set = '0' then
				status <= fstatus_in;
			end if;
			old_set := fstatus_set;

			-- info popups (fault_file), at any time
			if finfo_req = '1' and old_info = '0' then
				write(l, string'("I ")); write(l, c); write(l, ' '); write(l, slv_nat(finfo)); emit(l);
			end if;
			old_info := finfo_req;

			if not released then
				if k = K_RESET_N then reset_n <= '1'; end if;
				-- the .flt download
				if CS.nflt > 0 then
					if k = K_FLT then ioctl_download <= '1'; end if;
					if k > K_FLT and flt_i < CS.nflt and (k - K_FLT) mod 4 = 0 then
						ioctl_wr <= '1'; ioctl_dout <= std_logic_vector(to_unsigned(CS.flt(flt_i), 8));
						flt_i := flt_i + 1;
					else
						ioctl_wr <= '0';
					end if;
					if k = K_FLT + 4 * CS.nflt + 8 then ioctl_download <= '0'; end if;
				end if;
				if CS.dmatest then
					if sdram_ready = '1' and k > K_RESET_N then
						dmatest;
						write(l, string'("X 0 0")); emit(l);
						exit;
					end if;
				else
					if k = K_BIT0 then status(0) <= '0'; end if;
					if k = K_BIT0 and unsigned(CS.rtc) /= 0 then rtc(64) <= '1'; end if;
					if k = K_PICK then
						status(127 downto 116) <= CS.status(127 downto 116);
						status(109 downto 107) <= CS.status(109 downto 107); status(36 downto 35) <= CS.status(36 downto 35);
						status(15 downto 13) <= CS.status(15 downto 13); status(1) <= CS.status(1);   -- (1: the weak supply, v0.9)
					end if;
					-- a reset's edge, paused: atari800top's reset requests and forced START/OPTION have no start value here
					-- ('0' in an FPGA), and 'U' would reach the pause and CONSOL
					if k = K_RELEASE - 32 then set_reset <= '0'; end if;
					if k = K_RELEASE - 16 then set_reset <= '1'; end if;
					if k = K_RELEASE then
						set_reset <= '0'; set_pause <= '0';
					end if;
					if k > K_RELEASE and areset = '0' then
						released := true;
						write(l, string'("R ")); write(l, k); emit(l);
						report "R " & integer'image(k);
						fv := fault_cfg;
						write(l, string'("F"));
						for i in 0 to 39 loop
							write(l, ' '); write(l, slv_nat(fv(8 * i + 7 downto 8 * i)));
						end loop;
						emit(l);
						if CS.t0 = 0 then t0 := 0; t0_known := true; end if;
					end if;
				end if;
			end if;

			if released then
				if k mod 2 ** 15 = 0 and not CS.dmatest then
					set_reset <= hot(1) or (hot(0) and not os_mode_800);
					set_rnmi <= hot(0) and os_mode_800;
					set_pause <= hot(2) or hot(1) or hot(0);
				end if;
				if probe_enable_179 = '1' or ((set_reset = '1' or set_rnmi = '1') and k mod 16 = 0) then
					c := c + 1;
					if CS.heartbeat > 0 and c >= hb_next then
						write(l, string'("H ")); write(l, c); emit(l);
						-- VHDL-93 has no flush: close and reopen, so a run stopped early keeps its log to here
						file_close(log);
						file_open(st, log, LOG_FILE, append_mode);
						report "H " & integer'image(c);
						hb_next := hb_next + CS.heartbeat;
					end if;
				end if;
				rel := c - t0;

				-- the CPU's bus
				if probe_cpu_ready = '1' then
					a := slv_nat(probe_addr);
					if probe_write_n = '0' then
						if a >= 16#D000# and a <= 16#D7FF# then
							case a / 256 is
							when 16#D0# => taken := probe_wr_gtia;
							when 16#D2# => taken := probe_wr_pokey;
							when 16#D3# => taken := probe_wr_pia;
							when 16#D4# => taken := probe_wr_antic;
							when others => taken := '1';
							end case;
							write(l, string'("W ")); write(l, c); write(l, ' '); write(l, a); write(l, ' ');
							write(l, slv_nat(probe_wdata)); write(l, ' '); write(l, sl_nat(taken)); emit(l);
							-- the Incognito's hand-over: the BIOS sets $D380 bit 7 and the board's map is the machine's
							if CS.t0 = 2 and not t0_known and a = 16#D380# and probe_wdata(7) = '1' then
								t0 := c; t0_known := true; rel := 0;
								write(l, string'("L ")); write(l, c); emit(l);
							end if;
						end if;
					else
						if CS.has_reads and a >= CS.rd_lo and a <= CS.rd_hi then
							write(l, string'("D ")); write(l, c); write(l, ' '); write(l, a); write(l, ' ');
							write(l, slv_nat(probe_rdata_raw)); write(l, ' '); write(l, slv_nat(probe_rdata)); emit(l);
						end if;
					end if;
					if probe_opfetch = '1' then
						pc := slv_nat(probe_cpu_addr);
						if not entry_seen and pc >= 16#A000# and pc <= 16#BFFF# then
							entry_seen := true;
							write(l, string'("E ")); write(l, c); write(l, ' '); write(l, pc); emit(l);
							if CS.t0 = 1 then t0 := c; t0_known := true; rel := 0; end if;
						end if;
						if t0_known then
							in_pc := false;
							for i in 0 to CS.npcs - 1 loop
								if rel >= CS.pc1(i) and rel < CS.pc2(i) then in_pc := true; end if;
							end loop;
							if in_pc then
								write(l, string'("P ")); write(l, c); write(l, ' '); write(l, pc); write(l, ' ');
								write(l, slv_nat(probe_rdata)); write(l, ' '); write(l, to_integer(probe_a));
								write(l, ' '); write(l, to_integer(probe_x)); write(l, ' '); write(l, to_integer(probe_y));
								write(l, ' '); write(l, to_integer(probe_s)); write(l, ' '); write(l, to_integer(probe_p));
								emit(l);
							end if;
						end if;
						last_pc := pc;
					end if;
				end if;

				if t0_known then
					-- keys
					while next_key < CS.nkeys and rel >= CS.key_c(next_key) loop
						toggle := not toggle;
						ps2_key <= toggle & nat_sl(CS.key_down(next_key)) & nat_sl(CS.key_ext(next_key))
						           & std_logic_vector(to_unsigned(CS.key_code(next_key), 8));
						write(l, string'("K ")); write(l, c); write(l, ' '); write(l, CS.key_code(next_key));
						write(l, ' '); write(l, CS.key_ext(next_key)); write(l, ' '); write(l, CS.key_down(next_key));
						emit(l);
						next_key := next_key + 1;
					end loop;
					-- snaps
					if snap_k < 0 and next_snap < CS.nsnaps and rel >= CS.snap(next_snap) then
						snap_k := next_snap;
						snap_end := c + SNAP_LEN;
						next_snap := next_snap + 1;
						write(l, string'("N ")); write(l, snap_k); write(l, ' '); write(l, c); emit(l);
					end if;
				end if;
				if snap_k >= 0 then
					if c >= snap_end then
						snap_k := -1;
					elsif probe_antic_ready = '1' then
						write(l, string'("A ")); write(l, snap_k); write(l, ' '); write(l, c); write(l, ' ');
						write(l, slv_nat(probe_addr)); write(l, ' '); write(l, slv_nat(probe_rdata)); emit(l);
					end if;
				end if;

				-- serial out, the command line
				if sio_out /= old_sio then
					write(l, string'("S ")); write(l, c); write(l, ' '); write(l, sl_nat(sio_out)); emit(l);
					old_sio := sio_out;
				end if;
				if sio_cmd /= old_cmd then
					write(l, string'("C ")); write(l, c); write(l, ' '); write(l, sl_nat(sio_cmd)); emit(l);
					old_cmd := sio_cmd;
				end if;

				-- the stop
				if (t0_known and rel >= CS.stop) or (not t0_known and c >= stop_cap) then
					write(l, string'("X ")); write(l, c); write(l, ' '); write(l, last_pc); emit(l);
					exit;
				end if;
			end if;
		end loop;
		file_close(log);
		report "tb_core: done";
		running <= false;
		wait;
	end process;
end sim;
