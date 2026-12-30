---------------------------------------------------------------------------
-- tb_decoder_same.vhd: the address decoder with the Incognito's hooks
-- against the decoder as it was before them (library "base": the file and
-- its chain from git, sim/run.py's BASE_REV), side by side on the same
-- inputs. With one of upstream's own RAM sizes (ram_select 0-7, but for a
-- 400/800's 6, the Incognito) every output must be the same on every clock.
--
-- Derived from Mark Watson's Atari800 core ((c) 2013 mark watson) and
-- under the same terms: non-commercial use only (the notice in
-- tb_address_decoder_tags.vhd).
---------------------------------------------------------------------------
-- The inputs: ACCESSES bus accesses, each held until the decoder is ready
-- (CPU reads and writes, ANTIC fetches, the loader's DMA into the Atari's
-- space and into the SDRAM, idle clocks), at addresses drawn towards the
-- pages the decoder treats apart. Every 500 accesses the settings change:
-- machine, OS type, RAM size, both cartridge types, PBI ROM, loader mode,
-- VBXE, freezer, with a reset now and then; PORTB and the chips' data
-- change all the time. The SDRAM, RAM and ROM answer a request one clock
-- later. A full run ends with "tb_decoder_same: PASS".
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
library base;

entity tb_decoder_same is
	generic (ACCESSES : natural := 300000);
end tb_decoder_same;

architecture sim of tb_decoder_same is
	constant PERIOD : time := 10 ns;
	signal clk     : std_logic := '0';
	signal running : boolean := true;
	signal reset_n : std_logic := '0';

	type ins is record
		cpu_addr, antic_addr : std_logic_vector(15 downto 0);
		cpu_fetch, cpu_write_n, antic_fetch, dma_fetch, dma_rd, dma_w32, dma_w16, dma_w8 : std_logic;
		cpu_data, portb, cart, cart2 : std_logic_vector(7 downto 0);
		dma_addr : std_logic_vector(25 downto 0);
		dma_data, sdram_data : std_logic_vector(31 downto 0);
		chip : std_logic_vector(7 downto 0);          -- the chips' data, each a twist of this byte
		drive_pokey, m800, m16k, pbi_rom, xex, rom_in_ram, cart_rd5, mpd_n, vbxe, vbxe_base, memac, frz, frz_act : std_logic;
		ram : std_logic_vector(2 downto 0);
	end record;
	signal i : ins := (cpu_addr => x"0000", antic_addr => x"0000", cpu_write_n => '1', cpu_data => x"00", portb => x"FF",
		cart => x"00", cart2 => x"00", dma_addr => (others => '0'), dma_data => (others => '0'), sdram_data => (others => '0'),
		chip => x"00", ram => "000", mpd_n => '1', rom_in_ram => '1', drive_pokey => '1', others => '0');

	type outs is record
		md, wd : std_logic_vector(31 downto 0);
		src, frz_state : std_logic_vector(2 downto 0);
		rdy_antic, rdy_dma, rdy_cpu, smp_rdy, sid_rdy, vbxe_wr, vbxe_rst, mm_wr, mm_cpu, mm_antic, mm_req, ult_wr,
			flash_req, flash_slave, gtia_wr, pokey_wr, pokey_req, antic_wr, pia_wr, pia_rd, ram_wr, rom_wr, pbi_wr, d6_wr,
			ram_req, rom_req, pbi_req, trig3, w8, w16, w32, sd_rd, sd_wr, sd_req : std_logic;
		mm_addr, pbi_addr : std_logic_vector(15 downto 0);
		mm_data : std_logic_vector(7 downto 0);
		rom_addr : std_logic_vector(21 downto 0);
		ram_addr : std_logic_vector(18 downto 0);
		sd_addr : std_logic_vector(24 downto 0);
		st : std_logic_vector(1 downto 0);
	end record;
	signal ob, nw : outs;   -- before the hooks, with them
	signal ram4 : std_logic_vector(3 downto 0);   -- bit 3: the test core's boards, off
	signal sd_done, ram_done, rom_done : std_logic := '0';
	signal clocks : natural := 0;
begin
	ram4 <= '0' & i.ram;
	-- the same port map twice: only the library and the record differ (the new decoder's POWER_RESET stays at its default)
	was : entity base.address_decoder
	generic map (low_memory => 0, system => 0, sdram_start_bank => 0)
	port map (CLK => clk, CPU_ADDR => i.cpu_addr, CPU_FETCH => i.cpu_fetch, CPU_WRITE_N => i.cpu_write_n, CPU_WRITE_DATA => i.cpu_data,
		ANTIC_ADDR => i.antic_addr, ANTIC_FETCH => i.antic_fetch, DMA_ADDR => i.dma_addr, DMA_FETCH => i.dma_fetch, DMA_READ_ENABLE => i.dma_rd,
		DMA_32BIT_WRITE_ENABLE => i.dma_w32, DMA_16BIT_WRITE_ENABLE => i.dma_w16, DMA_8BIT_WRITE_ENABLE => i.dma_w8, DMA_WRITE_DATA => i.dma_data,
		SAMPLE_RAM_READY => ob.smp_rdy, SID_ROM_READY => ob.sid_rdy,
		VBXE_SWITCH => i.vbxe, VBXE_REG_BASE => i.vbxe_base, VBXE_DATA => i.chip, CACHE_VBXE_DATA => i.chip,
		VBXE_WRITE_ENABLE => ob.vbxe_wr, VBXE_SOFT_RESET => ob.vbxe_rst,
		memac_address => ob.mm_addr, memac_write_enable => ob.mm_wr, memac_cpu_access => ob.mm_cpu, memac_antic_access => ob.mm_antic,
		memac_check => i.memac, memac_data_write => ob.mm_data, memac_data_read => i.chip, memac_request => ob.mm_req, memac_request_complete => '1',
		ROM_DATA => i.chip, GTIA_DATA => i.chip, CACHE_GTIA_DATA => i.chip, POKEY_DATA => i.chip, CACHE_POKEY_DATA => i.chip,
		DRIVE_POKEY_DATA => i.drive_pokey, ANTIC_DATA => i.chip, CACHE_ANTIC_DATA => i.chip, PIA_DATA => i.chip,
		RAM_DATA => i.sdram_data(15 downto 0), PBI_DATA => i.chip, ULTIME_DATA => i.chip, ULTIME_WR_ENABLE => ob.ult_wr,
		PBI_TAKEOVER => '0', PBI_RELEASE => '0',
		RAM_REQUEST_COMPLETE => ram_done, ROM_REQUEST_COMPLETE => rom_done, PBI_REQUEST_COMPLETE => '0',
		PORTB => i.portb, reset_n => reset_n, rom_in_ram => i.rom_in_ram,
		atari800mode => i.m800, atari800mode_16k => i.m16k, pbi_rom_mode => i.pbi_rom, xex_loader_mode => i.xex,
		cart_select => i.cart, cart2_select => i.cart2, emu_flash_request => ob.flash_req, emu_flash_slave => ob.flash_slave,
		ram_select => i.ram, CART_RD5 => i.cart_rd5, PBI_MPD_N => i.mpd_n,
		MEMORY_DATA => ob.md, READ_SOURCE => ob.src,
		MEMORY_READY_ANTIC => ob.rdy_antic, MEMORY_READY_DMA => ob.rdy_dma, MEMORY_READY_CPU => ob.rdy_cpu,
		GTIA_WR_ENABLE => ob.gtia_wr, POKEY_WR_ENABLE => ob.pokey_wr, POKEY_REQ => ob.pokey_req, ANTIC_WR_ENABLE => ob.antic_wr,
		PIA_WR_ENABLE => ob.pia_wr, PIA_RD_ENABLE => ob.pia_rd, RAM_WR_ENABLE => ob.ram_wr, ROM_WR_ENABLE => ob.rom_wr,
		PBI_WR_ENABLE => ob.pbi_wr, D6_WR_ENABLE => ob.d6_wr,
		ROM_ADDR => ob.rom_addr, RAM_ADDR => ob.ram_addr, PBI_ADDR => ob.pbi_addr,
		RAM_REQUEST => ob.ram_req, ROM_REQUEST => ob.rom_req, PBI_REQUEST => ob.pbi_req, CART_TRIG3_OUT => ob.trig3,
		WIDTH_8bit_ACCESS => ob.w8, WIDTH_16bit_ACCESS => ob.w16, WIDTH_32bit_ACCESS => ob.w32,
		SDRAM_ADDR => ob.sd_addr, SDRAM_READ_EN => ob.sd_rd, SDRAM_WRITE_EN => ob.sd_wr, SDRAM_REQUEST => ob.sd_req,
		SDRAM_REQUEST_COMPLETE => sd_done, SDRAM_DATA => i.sdram_data, WRITE_DATA => ob.wd,
		freezer_enable => i.frz, freezer_activate => i.frz_act, freezer_state_out => ob.frz_state, state_reg_out => ob.st);

	now : entity work.address_decoder
	generic map (low_memory => 0, system => 0, sdram_start_bank => 0)
	port map (CLK => clk, CPU_ADDR => i.cpu_addr, CPU_FETCH => i.cpu_fetch, CPU_WRITE_N => i.cpu_write_n, CPU_WRITE_DATA => i.cpu_data,
		ANTIC_ADDR => i.antic_addr, ANTIC_FETCH => i.antic_fetch, DMA_ADDR => i.dma_addr, DMA_FETCH => i.dma_fetch, DMA_READ_ENABLE => i.dma_rd,
		DMA_32BIT_WRITE_ENABLE => i.dma_w32, DMA_16BIT_WRITE_ENABLE => i.dma_w16, DMA_8BIT_WRITE_ENABLE => i.dma_w8, DMA_WRITE_DATA => i.dma_data,
		SAMPLE_RAM_READY => nw.smp_rdy, SID_ROM_READY => nw.sid_rdy,
		VBXE_SWITCH => i.vbxe, VBXE_REG_BASE => i.vbxe_base, VBXE_DATA => i.chip, CACHE_VBXE_DATA => i.chip,
		VBXE_WRITE_ENABLE => nw.vbxe_wr, VBXE_SOFT_RESET => nw.vbxe_rst,
		memac_address => nw.mm_addr, memac_write_enable => nw.mm_wr, memac_cpu_access => nw.mm_cpu, memac_antic_access => nw.mm_antic,
		memac_check => i.memac, memac_data_write => nw.mm_data, memac_data_read => i.chip, memac_request => nw.mm_req, memac_request_complete => '1',
		ROM_DATA => i.chip, GTIA_DATA => i.chip, CACHE_GTIA_DATA => i.chip, POKEY_DATA => i.chip, CACHE_POKEY_DATA => i.chip,
		DRIVE_POKEY_DATA => i.drive_pokey, ANTIC_DATA => i.chip, CACHE_ANTIC_DATA => i.chip, PIA_DATA => i.chip,
		RAM_DATA => i.sdram_data(15 downto 0), PBI_DATA => i.chip, ULTIME_DATA => i.chip, ULTIME_WR_ENABLE => nw.ult_wr,
		PBI_TAKEOVER => '0', PBI_RELEASE => '0',
		RAM_REQUEST_COMPLETE => ram_done, ROM_REQUEST_COMPLETE => rom_done, PBI_REQUEST_COMPLETE => '0',
		PORTB => i.portb, reset_n => reset_n, rom_in_ram => i.rom_in_ram,
		atari800mode => i.m800, atari800mode_16k => i.m16k, pbi_rom_mode => i.pbi_rom, xex_loader_mode => i.xex,
		cart_select => i.cart, cart2_select => i.cart2, emu_flash_request => nw.flash_req, emu_flash_slave => nw.flash_slave,
		ram_select => ram4, CART_RD5 => i.cart_rd5, PBI_MPD_N => i.mpd_n,
		MEMORY_DATA => nw.md, READ_SOURCE => nw.src,
		MEMORY_READY_ANTIC => nw.rdy_antic, MEMORY_READY_DMA => nw.rdy_dma, MEMORY_READY_CPU => nw.rdy_cpu,
		GTIA_WR_ENABLE => nw.gtia_wr, POKEY_WR_ENABLE => nw.pokey_wr, POKEY_REQ => nw.pokey_req, ANTIC_WR_ENABLE => nw.antic_wr,
		PIA_WR_ENABLE => nw.pia_wr, PIA_RD_ENABLE => nw.pia_rd, RAM_WR_ENABLE => nw.ram_wr, ROM_WR_ENABLE => nw.rom_wr,
		PBI_WR_ENABLE => nw.pbi_wr, D6_WR_ENABLE => nw.d6_wr,
		ROM_ADDR => nw.rom_addr, RAM_ADDR => nw.ram_addr, PBI_ADDR => nw.pbi_addr,
		RAM_REQUEST => nw.ram_req, ROM_REQUEST => nw.rom_req, PBI_REQUEST => nw.pbi_req, CART_TRIG3_OUT => nw.trig3,
		WIDTH_8bit_ACCESS => nw.w8, WIDTH_16bit_ACCESS => nw.w16, WIDTH_32bit_ACCESS => nw.w32,
		SDRAM_ADDR => nw.sd_addr, SDRAM_READ_EN => nw.sd_rd, SDRAM_WRITE_EN => nw.sd_wr, SDRAM_REQUEST => nw.sd_req,
		SDRAM_REQUEST_COMPLETE => sd_done, SDRAM_DATA => i.sdram_data, WRITE_DATA => nw.wd,
		freezer_enable => i.frz, freezer_activate => i.frz_act, freezer_state_out => nw.frz_state, state_reg_out => nw.st);

	clkgen : process
	begin
		while running loop
			clk <= '0'; wait for PERIOD / 2;
			clk <= '1'; wait for PERIOD / 2;
		end loop;
		wait;
	end process;

	-- the memories answer one clock after the request (the two decoders ask alike, or the check below has failed)
	process
	begin
		wait until rising_edge(clk);
		sd_done <= nw.sd_req; ram_done <= nw.ram_req; rom_done <= nw.rom_req;
	end process;

	-- every clock, every output
	process
	begin
		wait until falling_edge(clk);
		clocks <= clocks + 1;
		assert ob = nw
			report "clock " & natural'image(clocks) & ": the decoders differ (800 " & std_logic'image(i.m800) & ", RAM " &
				natural'image(to_integer(unsigned(i.ram))) & ", cpu $" & natural'image(to_integer(unsigned(i.cpu_addr))) & ")"
			severity failure;
	end process;

	stim : process
		variable s1 : positive := 20261227;
		variable s2 : positive := 5;
		variable x : real;
		variable wait_n, kind : natural;
		variable pages_800, pages_xl, sizes : natural := 0;       -- what was covered, for the last line

		impure function rnd(n : natural) return natural is      -- 0 to n-1
		begin
			uniform(s1, s2, x);
			return natural(floor(x * real(n)));
		end rnd;
		impure function bits(n : natural) return std_logic_vector is
		begin
			return std_logic_vector(to_unsigned(rnd(2**n), n));
		end bits;
		impure function addr return std_logic_vector is         -- towards the pages with a case of their own
			type pages is array (0 to 15) of natural;
			constant p : pages := (16#0F#, 16#40#, 16#50#, 16#57#, 16#80#, 16#9F#, 16#A0#, 16#BF#, 16#C0#, 16#CF#, 16#D0#, 16#D1#, 16#D3#, 16#D5#, 16#D8#, 16#FF#);
		begin
			case rnd(4) is
				when 0 => return bits(16);
				when 1 => return std_logic_vector(to_unsigned(16#D0# + rnd(8), 8)) & bits(8);
				when 2 => return std_logic_vector(to_unsigned(p(rnd(16)), 8)) & bits(4) & bits(4);
				when others => return std_logic_vector(to_unsigned(p(rnd(16)), 8)) & "111" & bits(5);   -- $xxE0-$xxFF: $CFFF, $0FC0+, $D5E0, $D3E2
			end case;
		end addr;
		type carts is array (0 to 7) of natural;
		constant cart_types : carts := (0, 0, 1, 16#21#, 16#0C#, 16#2A#, 16#08#, 16#23#);
	begin
		reset_n <= '0';
		for n in 1 to 4 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		for acc in 1 to ACCESSES loop
			wait until rising_edge(clk);
			if acc mod 500 = 1 then                             -- new settings; never the Incognito's
				i.m800 <= '0'; i.ram <= bits(3);
				if rnd(2) = 1 then
					i.m800 <= '1';
					loop
						kind := rnd(8);
						exit when kind /= 6;
					end loop;
					i.ram <= std_logic_vector(to_unsigned(kind, 3));
					pages_800 := pages_800 + 1;
				else
					pages_xl := pages_xl + 1;
				end if;
				i.m16k <= bits(1)(0); i.cart <= std_logic_vector(to_unsigned(cart_types(rnd(8)), 8));
				i.cart2 <= std_logic_vector(to_unsigned(cart_types(rnd(4)), 8));
				i.pbi_rom <= '0'; i.xex <= '0'; i.vbxe <= '0'; i.memac <= '0'; i.frz <= '0'; i.cart_rd5 <= '0'; i.mpd_n <= '1';
				if rnd(4) = 0 then i.pbi_rom <= '1'; end if;
				if rnd(8) = 0 then i.xex <= '1'; end if;
				if rnd(4) = 0 then i.vbxe <= '1'; i.vbxe_base <= bits(1)(0); end if;
				if rnd(8) = 0 then i.frz <= '1'; end if;
				if rnd(8) = 0 then i.cart_rd5 <= '1'; end if;
				if rnd(8) = 0 then i.mpd_n <= '0'; end if;
				i.drive_pokey <= '1';
				if rnd(8) = 0 then i.drive_pokey <= '0'; end if;
				if rnd(3) = 0 then
					reset_n <= '0';
					wait until rising_edge(clk);
					reset_n <= '1';
				end if;
				wait until rising_edge(clk);
			end if;
			i.chip <= bits(8); i.sdram_data <= bits(16) & bits(16); i.cpu_data <= bits(8);
			if rnd(8) = 0 then i.portb <= bits(8); end if;
			wait for 0 ns;                                      -- v0.9 cured one thing: a Compy Shop's self-test is off while either
			if i.m800 = '0' and (i.ram = "010" or i.ram = "100") and i.portb(7) = '0' then i.portb(5) <= i.portb(4); end if;   -- window is open (tb_decoder_boards has it)
			i.memac <= '0'; i.frz_act <= '0';
			if i.vbxe = '1' and rnd(8) = 0 then i.memac <= '1'; end if;
			if rnd(64) = 0 then i.frz_act <= '1'; end if;
			kind := rnd(20);
			if kind < 2 then                                    -- idle
				for n in 0 to rnd(3) loop wait until rising_edge(clk); end loop;
			else
				if kind < 6 then
					i.antic_addr <= addr; i.antic_fetch <= '1';
				elsif kind < 8 then                             -- the loader: the Atari's 64K, or the SDRAM itself
					i.dma_fetch <= '1'; i.dma_data <= bits(16) & bits(16);
					i.dma_addr <= "0000000000" & addr;
					if rnd(2) = 1 then i.dma_addr <= '1' & bits(5) & "0000" & bits(16); end if;
					i.dma_rd <= '0'; i.dma_w8 <= '0'; i.dma_w16 <= '0'; i.dma_w32 <= '0';
					case rnd(4) is
						when 0 => i.dma_w8 <= '1';
						when 1 => i.dma_w32 <= '1';
						when others => i.dma_rd <= '1';
					end case;
				else
					i.cpu_addr <= addr; i.cpu_fetch <= '1'; i.cpu_write_n <= '1';
					if rnd(3) = 0 then i.cpu_write_n <= '0'; end if;
				end if;
				wait_n := 0;
				loop
					wait until falling_edge(clk);
					exit when nw.rdy_cpu = '1' or nw.rdy_antic = '1' or nw.rdy_dma = '1';
					wait_n := wait_n + 1;
					exit when wait_n = 12;                      -- an access nothing answers (a ROM never loaded): give up alike
				end loop;
				wait until rising_edge(clk);
				i.cpu_fetch <= '0'; i.antic_fetch <= '0'; i.dma_fetch <= '0';
			end if;
		end loop;
		report "tb_decoder_same: " & natural'image(ACCESSES) & " accesses, " & natural'image(clocks) & " clocks, settings changed " &
			natural'image(pages_800) & " times as a 400/800 and " & natural'image(pages_xl) & " as an XL/XE: no difference";
		report "tb_decoder_same: PASS";
		running <= false;
		wait;
	end process;
end sim;
