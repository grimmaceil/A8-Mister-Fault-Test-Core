"""The whole-core GHDL bench's sources: the core's file list, and its sim-only patches.

The bench analyses every VHDL file files800.qip names (the files Quartus
builds the core from), then the bench's own files (BENCH_FILES). GHDL 6.0.0
at --std=93c rejects some upstream lines that Quartus takes; those files are
analysed from sim-only copies under sim/core_sim/patched/<the file's path
relative to the repo>, and the files under rtl/ are never changed (ruling FR1's
method, sim/run.py:26-35, extended by the plan's decision B3).

Each hunk is (why, old lines, new lines), sim/run.py's format: the old lines
are found by their text (white space at the ends ignored) and must appear
exactly once; each new line keeps the old line's indentation; there are as
many new lines as old ones, so a copy keeps the upstream line numbers and
GHDL's messages point at the upstream lines.

The rules (the plan's Task 1):
  (a) an expression as a port actual: a signal fsim_<n> of the port's type,
      declared on the ARCHITECTURE line, driven on the instance's label line
      (or another unique line of the same region), named as the actual;
  (b) a case with no 'when others' (VHDL-93 counts the metavalues):
      'when others => null;' (in a function, a return of the first choice's
      value) on the 'end case;' line: only metavalues reach it;
  (c) a case expression whose subtype is not locally static: qualified by a
      subtype fsim_slv<N> declared on the ARCHITECTURE line;
  (d) an indexed or sliced type conversion: resize() to the bits taken
      (resize of an unsigned keeps its low bits);
  (e) 'label : work.X' (an entity named as a component): 'label : entity work.X';
  (e2) in the LLVM build's copies only (LLVM_PATCHES), where X is declared further
      down the same file: a component instantiation of X, its component declared
      on the ARCHITECTURE line;
  (f) the probe taps (Task 5): TAP_PATCHES, assignments to core_probe_pkg's
      signals only, never a new driver of a design signal.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SIM = ROOT / "sim"
if str(SIM) not in sys.path:
    sys.path.insert(0, str(SIM))
sys.dont_write_bytecode = True
import run  # noqa: E402  sim/run.py: PATCHES, apply_patches, find_ghdl

WORKDIR = "sim/core_sim/work"
PATCHDIR = "sim/core_sim/patched"
FLAGS = ["--std=93c", "-fsynopsys", "-fexplicit", "-frelaxed"]
QIP = "files800.qip"

A8 = "rtl/common/a8core/"

# GHDL's 93c rejections, by the rules above. Lines cited are the upstream files'.
CORE_PATCHES = {
    "rtl/atari800top.vhd": [
        ("(a) atari800top.vhd:353, :434, :436, :456, :471, :486, :586, :601: the signals",
         ["ARCHITECTURE vhdl OF atari800top IS"],
         ["ARCHITECTURE vhdl OF atari800top IS signal fsim_1 : std_logic_vector(31 downto 0); "
          "signal fsim_2, fsim_3, fsim_5, fsim_6, fsim_7, fsim_8 : std_logic; "
          "signal fsim_4 : std_logic_vector(31 downto 0);"]),
        ("(a) atari800top.vhd:353: the driver",
         ["keyboard_map1 : entity work.ps2_to_atari800"],
         ["fsim_1 <= x\"000\"&\"000\"&ps2_key(9)&\"000\"&ps2_key(8)&x\"0\"&ps2_key(7 downto 0); "
          "keyboard_map1 : entity work.ps2_to_atari800"]),
        ("(a) atari800top.vhd:353: the actual",
         ["INPUT => x\"000\"&\"000\"&ps2_key(9)&\"000\"&ps2_key(8)&x\"0\"&ps2_key(7 downto 0),"],
         ["INPUT => fsim_1,"]),
        ("(a) atari800top.vhd:434, :436, :456, :471, :486: the drivers",
         ["atarixl_simple_sdram1 : entity work.atari800core_simple_sdram"],
         ["fsim_2 <= CONSOL_OPTION or option_tmp; fsim_3 <= CONSOL_START or start_tmp; "
          "fsim_4 <= x\"000000\" & HPS_DMA_DATA_OUT; fsim_5 <= VBXE_MODE(0) or VBXE_MODE(1); "
          "fsim_6 <= SET_FREEZER_IN and TURBOFREEZER_ROM_LOADED; "
          "atarixl_simple_sdram1 : entity work.atari800core_simple_sdram"]),
        ("(a) atari800top.vhd:434", ["CONSOL_OPTION => CONSOL_OPTION or option_tmp,"],
         ["CONSOL_OPTION => fsim_2,"]),
        ("(a) atari800top.vhd:436", ["CONSOL_START => CONSOL_START or start_tmp,"],
         ["CONSOL_START => fsim_3,"]),
        ("(a) atari800top.vhd:456", ["DMA_WRITE_DATA => x\"000000\" & HPS_DMA_DATA_OUT,"],
         ["DMA_WRITE_DATA => fsim_4,"]),
        ("(a) atari800top.vhd:471", ["VBXE_SWITCH => VBXE_MODE(0) or VBXE_MODE(1),"],
         ["VBXE_SWITCH => fsim_5,"]),
        ("(a) atari800top.vhd:486", ["freezer_enable => SET_FREEZER_IN and TURBOFREEZER_ROM_LOADED,"],
         ["freezer_enable => fsim_6,"]),
        ("(a) atari800top.vhd:586: the driver and the actual",
         ["simple_uart_inst : entity work.sio_handler"],
         ["fsim_7 <= RESET_N and sdram_reset_n; simple_uart_inst : entity work.sio_handler"]),
        ("(a) atari800top.vhd:586", ["RESET_N => RESET_N and sdram_reset_n,"],
         ["RESET_N => fsim_7,"]),
        ("(a) atari800top.vhd:601: the driver",
         ["tape_bridge_inst : entity work.tape_handler"],
         ["fsim_8 <= RESET_N and sdram_reset_n; tape_bridge_inst : entity work.tape_handler"]),
        ("(a) atari800top.vhd:601", ["reset_n => RESET_N and sdram_reset_n,"],
         ["reset_n => fsim_8,"]),
    ],
    A8 + "atari800core.vhd": [
        ("(a) atari800core.vhd:573, :791: the signals",
         ["ARCHITECTURE bdf_type OF atari800core IS"],
         ["ARCHITECTURE bdf_type OF atari800core IS signal fsim_1, fsim_2 : std_logic;"]),
        ("(a) atari800core.vhd:573: the driver",
         ["vbxe_board : entity work.VBXE"],
         ["fsim_1 <= gtia_interlace and not(gtia_interlace_field); vbxe_board : entity work.VBXE"]),
        ("(a) atari800core.vhd:573", ["INTERLACE_FIELD_ON => gtia_interlace and not(gtia_interlace_field),"],
         ["INTERLACE_FIELD_ON => fsim_1,"]),
        ("(a) atari800core.vhd:791: the driver",
         ["gtia1 : entity work.gtia"],
         ["fsim_2 <= VBXE_SWITCH and VBXE_COLOUR_CLOCK_OUT; gtia1 : entity work.gtia"]),
        ("(a) atari800core.vhd:791", ["COLOUR_CLOCK_VBXE => VBXE_SWITCH and VBXE_COLOUR_CLOCK_OUT,"],
         ["COLOUR_CLOCK_VBXE => fsim_2,"]),
    ],
    A8 + "atari800core_simple_sdram.vhd": [
        ("(a) atari800core_simple_sdram.vhd:505: the signal",
         ["ARCHITECTURE vhdl OF atari800core_simple_sdram IS"],
         ["ARCHITECTURE vhdl OF atari800core_simple_sdram IS signal fsim_1 : std_logic;"]),
        ("(a) atari800core_simple_sdram.vhd:505: the driver",
         ["atari800xl : entity work.atari800core"],
         ["fsim_1 <= not(RESET_RNMI); atari800xl : entity work.atari800core"]),
        ("(a) atari800core_simple_sdram.vhd:505", ["ANTIC_RNMI_N => not(RESET_RNMI),"],
         ["ANTIC_RNMI_N => fsim_1,"]),
    ],
    A8 + "pokey.vhdl": [
        ("(a) pokey.vhdl:1280, :1285: the signal",
         ["ARCHITECTURE vhdl OF pokey IS"],
         ["ARCHITECTURE vhdl OF pokey IS signal fsim_1 : std_logic;"]),
        ("(a) pokey.vhdl:1280, :1285: the driver (one for both generates, the same expression)",
         ["keyboard_scan_update <= skctl_reg(1) and enable_15;"],
         ["keyboard_scan_update <= skctl_reg(1) and enable_15; fsim_1 <= not(skctl_reg(0));"]),
        ("(a) pokey.vhdl:1280",
         ["port map (clk=>clk, reset_n=>reset_n, enable=>keyboard_scan_enable, keyboard_response=>keyboard_response, debounce_disable=>not(skctl_reg(0)), scan_enable=>skctl_reg(1), keyboard_scan=>keyboard_scan, key_held=>key_held, shift_held=>shift_held, keycode=>kbcode, other_key_irq=>other_key_irq, break_irq=>break_irq);"],
         ["port map (clk=>clk, reset_n=>reset_n, enable=>keyboard_scan_enable, keyboard_response=>keyboard_response, debounce_disable=>fsim_1, scan_enable=>skctl_reg(1), keyboard_scan=>keyboard_scan, key_held=>key_held, shift_held=>shift_held, keycode=>kbcode, other_key_irq=>other_key_irq, break_irq=>break_irq);"]),
        ("(a) pokey.vhdl:1285",
         ["port map (clk=>clk, reset_n=>reset_n, enable=>enable_15, keyboard_response=>keyboard_response, debounce_disable=>not(skctl_reg(0)), scan_enable=>skctl_reg(1), keyboard_scan=>keyboard_scan, key_held=>key_held, shift_held=>shift_held, keycode=>kbcode, other_key_irq=>other_key_irq, break_irq=>break_irq);"],
         ["port map (clk=>clk, reset_n=>reset_n, enable=>enable_15, keyboard_response=>keyboard_response, debounce_disable=>fsim_1, scan_enable=>skctl_reg(1), keyboard_scan=>keyboard_scan, key_held=>key_held, shift_held=>shift_held, keycode=>kbcode, other_key_irq=>other_key_irq, break_irq=>break_irq);"]),
    ],
    A8 + "pot_from_signed.vhdl": [
        ("(a) pot_from_signed.vhdl:60: the signal",
         ["ARCHITECTURE vhdl OF pot_from_signed IS"],
         ["ARCHITECTURE vhdl OF pot_from_signed IS signal fsim_1 : std_logic;"]),
        ("(a) pot_from_signed.vhdl:60: the driver",
         ["pot_clock_div : entity work.enable_divider"],
         ["fsim_1 <= reset_n and not(pot_reset); pot_clock_div : entity work.enable_divider"]),
        ("(a) pot_from_signed.vhdl:60",
         ["port map(clk=>clk,reset_n=>reset_n and not(pot_reset),enable_in=>enable_179,enable_out=>count_enable);"],
         ["port map(clk=>clk,reset_n=>fsim_1,enable_in=>enable_179,enable_out=>count_enable);"]),
    ],
    A8 + "gtia.vhdl": [
        ("(c) gtia.vhdl:1034, :1067: the subtype",
         ["ARCHITECTURE vhdl OF gtia IS"],
         ["ARCHITECTURE vhdl OF gtia IS subtype fsim_slv4 is std_logic_vector(3 downto 0);"]),
        ("(c) gtia.vhdl:1034", ["case an_prev_reg(1 downto 0)&an(1 downto 0) is"],
         ["case fsim_slv4'(an_prev_reg(1 downto 0)&an(1 downto 0)) is"]),
        ("(c) gtia.vhdl:1067", ["case an_prev2_reg(1 downto 0)&an_prev_reg(1 downto 0) is"],
         ["case fsim_slv4'(an_prev2_reg(1 downto 0)&an_prev_reg(1 downto 0)) is"]),
    ],
    A8 + "vbxe.vhdl": [
        ("(b) vbxe.vhdl:456 (case gtia_active_hr, its end case)",
         ["when \"11\" =>", "gtia_prior_mod(7 downto 4) <= \"1000\"; -- PF3", "end case;"],
         ["when \"11\" =>", "gtia_prior_mod(7 downto 4) <= \"1000\"; -- PF3", "when others => null; end case;"]),
        ("(b) vbxe.vhdl:499 (case xdl_map_buffer_data_out(25 downto 24), its end case)",
         ["when \"11\" => ov_prior := p3_reg;", "end case;"],
         ["when \"11\" => ov_prior := p3_reg;", "when others => null; end case;"]),
        ("(b) vbxe.vhdl:1112 (case xdl_ov_size_reg, its end case)",
         ["if gtia_hpos = x\"D0\" then xdl_field_end <= '1'; end if;", "end case;"],
         ["if gtia_hpos = x\"D0\" then xdl_field_end <= '1'; end if;", "when others => null; end case;"]),
        ("(d) vbxe.vhdl:1770",
         ["vram_addr(12) <= std_logic_vector(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)))(0);"],
         ["vram_addr(12 downto 12) <= std_logic_vector(resize(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)), 1));"]),
        ("(d) vbxe.vhdl:1772",
         ["vram_addr(13 downto 12) <= std_logic_vector(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)))(1 downto 0);"],
         ["vram_addr(13 downto 12) <= std_logic_vector(resize(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)), 2));"]),
        ("(d) vbxe.vhdl:1774 and (b) vbxe.vhdl:1767 (case memc_reg(1 downto 0), its end case)",
         ["vram_addr(14 downto 12) <= std_logic_vector(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)))(2 downto 0);",
          "end case;"],
         ["vram_addr(14 downto 12) <= std_logic_vector(resize(unsigned(memac_address(15 downto 12)) - unsigned(memc_reg(7 downto 4)), 3));",
          "when others => null; end case;"]),
    ],
    A8 + "pokeymax/pokeymax.vhdl": [
        ("(a) pokeymax.vhdl:1263, :1279, :1421, :1424: the signals",
         ["ARCHITECTURE vhdl OF pokeymax IS"],
         ["ARCHITECTURE vhdl OF pokeymax IS signal fsim_1, fsim_2 : std_logic; "
          "signal fsim_3 : std_logic_vector(7 downto 0); signal fsim_4 : std_logic_vector(3 downto 0);"]),
    ] + [
        # The actual line appears twice: one hunk per PSG, from its label line (the driver) to the actual.
        (f"(a) pokeymax.vhdl:{1263 + 16 * k}: PSG_{k + 1}, the driver and the actual",
         [f"PSG_{k + 1} : entity work.PSG_top", "port map(", "clk=>clk,", "reset_n=>reset_n,", "enable=>psg_enable,",
          "addr=>addr_in(3 downto 0),", f"write_enable=>PSG_WRITE_ENABLE({k}),", "ENVELOPE32=>not(PSG_ENVELOPE16_REG),"],
         [f"fsim_{k + 1} <= not(PSG_ENVELOPE16_REG); PSG_{k + 1} : entity work.PSG_top", "port map(", "clk=>clk,",
          "reset_n=>reset_n,", "enable=>psg_enable,", "addr=>addr_in(3 downto 0),", f"write_enable=>PSG_WRITE_ENABLE({k}),",
          f"ENVELOPE32=>fsim_{k + 1},"])
        for k in range(2)
    ] + [
        ("(a) pokeymax.vhdl:1421, :1424: the drivers", ["mixer1 : entity work.mixer"],
         ["fsim_3 <= POST_DIVIDE_REG&\"0000\"; fsim_4 <= GTIA_ENABLE_REG&\"00\"; mixer1 : entity work.mixer"]),
        ("(a) pokeymax.vhdl:1421", ["POST_DIVIDE => POST_DIVIDE_REG&\"0000\","], ["POST_DIVIDE => fsim_3,"]),
        ("(a) pokeymax.vhdl:1424", ["B_CH0_EN => GTIA_ENABLE_REG&\"00\","], ["B_CH0_EN => fsim_4,"]),
    ],
    A8 + "pokeymax/sid_data.vhdl": [
        ("(b) sid_data.vhdl:34 (function sid_q: the first choice's value)",
         ["when \"11111\" => return \"00110000000000000\";", "end case;", "end sid_q;"],
         ["when \"11111\" => return \"00110000000000000\";", "when others => return \"01011010100000101\"; end case;", "end sid_q;"]),
    ],
    A8 + "pokeymax/sample/top.vhdl": [
        ("(a) sample/top.vhdl:501-563: the signals",
         ["ARCHITECTURE vhdl OF sample_top IS"],
         ["ARCHITECTURE vhdl OF sample_top IS signal fsim_1, fsim_2, fsim_3, fsim_4, fsim_5, fsim_6, fsim_7, fsim_8, fsim_9 : std_logic;"]),
        ("(a) sample/top.vhdl:296: the driver (a cascade: found once the file's other lines analysed)",
         ["adpcm_decoder : entity work.sample_adpcm"],
         ["fsim_9 <= (ram_request_reg(1) and RAM_READY) or ram_request_reg(3); adpcm_decoder : entity work.sample_adpcm"]),
        ("(a) sample/top.vhdl:296", ["data_ready => (ram_request_reg(1) and RAM_READY) or ram_request_reg(3),"],
         ["data_ready => fsim_9,"]),
    ] + [
        (f"(a) sample/top.vhdl:{501 + 19 * k}, :{506 + 19 * k}: ch{k}_inst",
         [f"ch{k}_inst: entity work.sample_channel"],
         [f"fsim_{2 * k + 1} <= (dma_on_next({k}) xor dma_on_reg({k})); "
          f"fsim_{2 * k + 2} <= adpcm_reg({k}) or not(bits8_reg({k})); ch{k}_inst: entity work.sample_channel"])
        for k in range(4)
    ] + [
        (f"(a) sample/top.vhdl:{501 + 19 * k}", [f"syncreset => (dma_on_next({k}) xor dma_on_reg({k})),"],
         [f"syncreset => fsim_{2 * k + 1},"])
        for k in range(4)
    ] + [
        (f"(a) sample/top.vhdl:{506 + 19 * k}", [f"twocycles => adpcm_reg({k}) or not(bits8_reg({k})),"],
         [f"twocycles => fsim_{2 * k + 2},"])
        for k in range(4)
    ] + [
        ("(b) sample/top.vhdl:612 (case adpcm_channel, its end case)",
         ["ram_data_to_write_next <= std_logic_vector(AUDIO_IN3(15 downto 8));", "ram_request_next(2) <= '1';",
          "end if;", "end if;", "end case;"],
         ["ram_data_to_write_next <= std_logic_vector(AUDIO_IN3(15 downto 8));", "ram_request_next(2) <= '1';",
          "end if;", "end if;", "when others => null; end case;"]),
    ],
    A8 + "pokeymax/sample/adpcm.vhdl": [
        ("(b) adpcm.vhdl:44 (function stepadj_fn: the first choice's value)",
         ["when \"111\" => return to_signed(8,5);", "end case;"],
         ["when \"111\" => return to_signed(8,5);", "when others => return to_signed(-1,5); end case;"]),
    ],
    A8 + "pokeymax/sid/top.vhdl": [
        ("(a) sid/top.vhdl:640-694: the signals",
         ["ARCHITECTURE vhdl OF SID_top IS"],
         ["ARCHITECTURE vhdl OF SID_top IS signal fsim_1, fsim_2, fsim_3, fsim_4, fsim_5, fsim_6 : std_logic;"]),
    ] + [
        (f"(a) sid/top.vhdl:{640 + 25 * k}, :{644 + 25 * k}: wavegen_{c}",
         [f"wavegen_{c} : entity work.SID_wavegen"],
         [f"fsim_{2 * k + 1} <= not(sidtype); "
          f"fsim_{2 * k + 2} <= (osc_{c}_lfsr_enable or (control_{c}_reg(3) xor control_{c}_next(3)) or (control_{c}_reg(3) and enable)); "
          f"wavegen_{c} : entity work.SID_wavegen"])
        for k, c in enumerate("abc")
    ] + [
        # The same actual in all three: the next line (each wavegen's own RINGMOD) makes it unique.
        (f"(a) sid/top.vhdl:{640 + 25 * k}",
         ["DELAYSAWTOOTH => not(sidtype),", f"RINGMOD => control_{c}_reg(2),"],
         [f"DELAYSAWTOOTH => fsim_{2 * k + 1},", f"RINGMOD => control_{c}_reg(2),"])
        for k, c in enumerate("abc")
    ] + [
        (f"(a) sid/top.vhdl:{644 + 25 * k}",
         [f"LFSR_ENABLE => (osc_{c}_lfsr_enable or (control_{c}_reg(3) xor control_{c}_next(3)) or (control_{c}_reg(3) and enable)),"],
         [f"LFSR_ENABLE => fsim_{2 * k + 2},"])
        for k, c in enumerate("abc")
    ],
    "rtl/common/components/sdram_statemachine.vhdl": [
        ("(c) sdram_statemachine.vhdl:386: the subtype",
         ["ARCHITECTURE vhdl OF sdram_statemachine IS"],
         ["ARCHITECTURE vhdl OF sdram_statemachine IS subtype fsim_slv4 is std_logic_vector(3 downto 0);"]),
        ("(c) sdram_statemachine.vhdl:386", ["case delay_reg(5 downto 3)&delay_reg(0) is"],
         ["case fsim_slv4'(delay_reg(5 downto 3)&delay_reg(0)) is"]),
    ],
    "rtl/common/sioemu/sio_handler.vhdl": [
        ("(a) sio_handler.vhdl:433: the signal",
         ["ARCHITECTURE vhdl OF sio_handler IS"],
         ["ARCHITECTURE vhdl OF sio_handler IS signal fsim_1 : std_logic_vector(14 downto 0);"]),
        ("(e) sio_handler.vhdl:340", ["transmit_fifo : work.fifo_transmit"],
         ["transmit_fifo : entity work.fifo_transmit"]),
        ("(a) sio_handler.vhdl:433: the driver", ["receive_fifo : entity work.fifo_receive"],
         ["fsim_1 <= sio_command_count_reg&sio_data_out_reg&s2p_shift_reg(6 downto 0); receive_fifo : entity work.fifo_receive"]),
        ("(a) sio_handler.vhdl:433", ["data		=> sio_command_count_reg&sio_data_out_reg&s2p_shift_reg(6 downto 0),"],
         ["data		=> fsim_1,"]),
    ],
    "rtl/common/sioemu/tape_handler.vhdl": [
        ("(e) tape_handler.vhdl:60", ["tape_transmit_fifo : work.fifo_tape"],
         ["tape_transmit_fifo : entity work.fifo_tape"]),
        ("(b) tape_handler.vhdl:193 (function sine_quarter: the first choice's value)",
         ["when x\"f\" => return x\"f\";", "end case;"],
         ["when x\"f\" => return x\"f\";", "when others => return x\"0\"; end case;"]),
        ("(b) tape_handler.vhdl:215 (function sine_full: the first choice's value)",
         ["when \"11\" => return \"10000\" - unsigned('0' & sine_quarter(not(x(3 downto 0))));", "end case;"],
         ["when \"11\" => return \"10000\" - unsigned('0' & sine_quarter(not(x(3 downto 0))));",
          "when others => return '1' & sine_quarter(x(3 downto 0)); end case;"]),
    ],
    "rtl/bram.vhd": [
        ("(e) bram.vhd:34", ["spram_sz : work.spram_sz"], ["spram_sz : entity work.spram_sz"]),
        # Cascades, found once bram.vhd:34 analysed.
        ("(a) bram.vhd:99: the signal", ["ARCHITECTURE SYN OF spram_sz IS"],
         ["ARCHITECTURE SYN OF spram_sz IS signal fsim_1 : std_logic;"]),
        ("(a) bram.vhd:99: the driver", ["q<= q0 when cs = '1' else (others => '1');"],
         ["q<= q0 when cs = '1' else (others => '1'); fsim_1 <= wren and cs;"]),
        ("(a) bram.vhd:99", ["wren_a => wren and cs,"], ["wren_a => fsim_1,"]),
        ("(e) bram.vhd:143", ["ram : work.dpram_dif generic map(addr_width,data_width,addr_width,data_width,mem_init_file)"],
         ["ram : entity work.dpram_dif generic map(addr_width,data_width,addr_width,data_width,mem_init_file)"]),
        ("(a) bram.vhd:232, :233: the signals", ["ARCHITECTURE SYN OF dpram_dif IS"],
         ["ARCHITECTURE SYN OF dpram_dif IS signal fsim_1, fsim_2 : std_logic;"]),
        ("(a) bram.vhd:232: the driver", ["q_a<= q0 when cs_a = '1' else (others => '1');"],
         ["q_a<= q0 when cs_a = '1' else (others => '1'); fsim_1 <= wren_a and cs_a;"]),
        ("(a) bram.vhd:233: the driver", ["q_b<= q1 when cs_b = '1' else (others => '1');"],
         ["q_b<= q1 when cs_b = '1' else (others => '1'); fsim_2 <= wren_b and cs_b;"]),
        ("(a) bram.vhd:232", ["wren_a => wren_a and cs_a,"], ["wren_a => fsim_1,"]),
        ("(a) bram.vhd:233", ["wren_b => wren_b and cs_b,"], ["wren_b => fsim_2,"]),
    ],
}

# The LLVM build's copies only (run_core.py --backend llvm), after all_patches(): rule (e2).
# GHDL's LLVM backend analyses a file's units in their order: rule (e)'s 'entity work.X' at
# bram.vhd:34 and :143 names an entity declared further down the same file (spram_sz at :50,
# dpram_dif at :156), which mcode's make finds (it loads a unit when it is needed) and the LLVM
# backend's analysis does not ('unit "spram_sz" not found in library "work"'). There X is
# instantiated as a component instead, declared on the ARCHITECTURE line as its entity declares
# it, and bound to entity work.X by default at elaboration. spram's instance is labelled
# fsim_spram_sz: a label spram_sz and the component spram_sz in one region would clash. The
# mcode build, the reference, keeps rule (e).
LLVM_PATCHES = {
    "rtl/bram.vhd": [
        ("(e2) bram.vhd:34: spram_sz's component (bram.vhd:50-69)",
         ["ARCHITECTURE SYN OF spram IS"],
         ["ARCHITECTURE SYN OF spram IS component spram_sz generic (addr_width : integer := 8; "
          "data_width : integer := 8; numwords : integer := 2**8; mem_init_file : string := \" \"; "
          "mem_depth : integer := 8192; mem_name : string := \"MEM\"); port (clock : in STD_LOGIC; "
          "address : in STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0); "
          "data : in STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0'); enable : in STD_LOGIC := '1'; "
          "wren : in STD_LOGIC := '0'; q : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0); "
          "cs : in std_logic := '1'); end component;"]),
        ("(e2) bram.vhd:34", ["spram_sz : entity work.spram_sz"], ["fsim_spram_sz : spram_sz"]),
        ("(e2) bram.vhd:143: dpram_dif's component (bram.vhd:156-180)",
         ["ARCHITECTURE SYN OF dpram IS"],
         ["ARCHITECTURE SYN OF dpram IS component dpram_dif generic (addr_width_a : integer := 8; "
          "data_width_a : integer := 8; addr_width_b : integer := 8; data_width_b : integer := 8; "
          "mem_init_file : string := \" \"); port (clock : in STD_LOGIC; "
          "address_a : in STD_LOGIC_VECTOR (addr_width_a-1 DOWNTO 0); "
          "data_a : in STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0) := (others => '0'); "
          "enable_a : in STD_LOGIC := '1'; wren_a : in STD_LOGIC := '0'; "
          "q_a : out STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0); cs_a : in std_logic := '1'; "
          "address_b : in STD_LOGIC_VECTOR (addr_width_b-1 DOWNTO 0) := (others => '0'); "
          "data_b : in STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0) := (others => '0'); "
          "enable_b : in STD_LOGIC := '1'; wren_b : in STD_LOGIC := '0'; "
          "q_b : out STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0); cs_b : in std_logic := '1'); end component;"]),
        ("(e2) bram.vhd:143",
         ["ram : entity work.dpram_dif generic map(addr_width,data_width,addr_width,data_width,mem_init_file)"],
         ["ram : dpram_dif generic map(addr_width,data_width,addr_width,data_width,mem_init_file)"]),
    ],
}

# Altera's own simulation model (Quartus's eda/sim_lib/altera_mf.vhd, never in this repo):
# analysed from a sim-only copy under sim/core_sim/altera_src, made with this hunk. The core's
# block RAMs have no init file: rtl/bram.vhd:15, :55, :118, :162 default mem_init_file to " ",
# which Quartus builds as a RAM with no init file, powered up to 0 (power_up_uninitialized
# "FALSE", bram.vhd:88, :211). The model only knows "UNUSED", "NONE" and "" as "no file" and
# stops the simulation trying to open " " (ghdl: cannot open file " "). The hunk adds " ".
ALTERA_PATCHES = {
    "altera_mf.vhd": [
        ("altsyncram: \" \" is no init file, as \"\" is (the core's mem_init_file default)",
         ['if (init_file = "UNUSED" or init_file = "NONE" or init_file = "") then'],
         ['if (init_file = "UNUSED" or init_file = "NONE" or init_file = "" or init_file = " ") then']),
    ],
}

# The read-only probe taps, rule (f) (decision B3): each new line is its old line with,
# after it, only 'use work.core_probe_pkg.all;' or assignments to core_probe_pkg's
# signals; or the old line with an 'open' debug port associated with one of them.
# None adds a driver to a design signal (test_taps_read_only).
PROBE_USE = " use work.core_probe_pkg.all;"
TAP_PATCHES = {
    A8 + "atari800core.vhd": [
        ("(f) atari800core.vhd:14: the probe package", ["LIBRARY work;"], ["LIBRARY work;" + PROBE_USE]),
        ("(f) atari800core.vhd:399: the taps (fault1's signals, :748-766; the CPU's A, :435)",
         ["BEGIN"],
         ["BEGIN probe_cpu_ready <= MEMORY_READY_CPU; probe_antic_ready <= MEMORY_READY_ANTIC; "
          "probe_enable_179 <= ANTIC_ENABLE_179; probe_addr <= PBI_ADDR_INT; probe_write_n <= R_W_N; "
          "probe_wdata <= WRITE_DATA(7 downto 0); probe_rdata_raw <= MEMORY_DATA(7 downto 0); "
          "probe_rdata <= MEMORY_DATA_F; probe_wr_gtia <= GTIA_WRITE_ENABLE_F; "
          "probe_wr_pokey <= POKEY_WRITE_ENABLE_F; probe_wr_pia <= PIA_WRITE_ENABLE_F; "
          "probe_wr_antic <= ANTIC_WRITE_ENABLE_F; probe_cpu_addr <= CPU_ADDR;"]),
    ],
    A8 + "cpu.vhd": [
        ("(f) cpu.vhd:11: the probe package", ["use ieee.numeric_std.ALL;"], ["use ieee.numeric_std.ALL;" + PROBE_USE]),
        ("(f) cpu.vhd:110-115: cpu_65xx's debug ports, open upstream, to the probes",
         ["debugPc => open,", "debugA => open,", "debugX => open,", "debugY => open,", "debugS => open,",
          "debug_flags => open"],
         ["debugPc => probe_pc,", "debugA => probe_a,", "debugX => probe_x,", "debugY => probe_y,",
          "debugS => probe_s,", "debug_flags => probe_p"]),
    ],
    A8 + "cpu_65xx.vhd": [
        ("(f) cpu_65xx.vhd:20: the probe package", ["use ieee.numeric_std.ALL;"],
         ["use ieee.numeric_std.ALL;" + PROBE_USE]),
        ("(f) cpu_65xx.vhd:1011: an opcode is latched in this clock (the condition at :978-986)",
         ["debugOpcode <= theOpcode;"],
         ["debugOpcode <= theOpcode; probe_opfetch <= '1' when theCpuCycle = opcodeFetch and enable = '1' "
          "and halt = '0' else '0';"]),
    ],
}

# The one hunk that reaches into the design, for a control run (run_core.py's --blk-hold): with the bench's
# ctl_blk_hold '1' the Incognito's BLK never loads, as if the BIOS never parked its loader, and S5 stays off:
# the hand-over check must then fail on "the cartridge was never entered". The signal is '0' unless a case
# sets it, and the condition is then the file's own.
CONTROL_PATCHES = {
    A8 + "incognito.vhd": [
        ("(control) incognito.vhd:21: the probe package", ["use ieee.std_logic_1164.all;"],
         ["use ieee.std_logic_1164.all;" + PROBE_USE]),
        ("(control) incognito.vhd:104: BLK's load", ['if d(6 downto 4)="101" then blk <= not d(7); end if;'],
         ['if d(6 downto 4)="101" and ctl_blk_hold = \'0\' then blk <= not d(7); end if;']),
    ],
}

# The bench's own VHDL files, in analysis order (they follow the core's).
BENCH_FILES = ["sim/core/sdram_model.vhd", "sim/core/tb_sdram_model.vhd",
               "sim/core/mister_glue.vhd", "sim/core/tb_mister_glue.vhd",
               "sim/core/probe_pkg.vhd", "sim/core/tb_core.vhd"]

# The lean build (ruling B13; run_core.py's --lean): the blocks Mike's saved settings switch
# off (VBXE Disabled, PokeyMax Off, no disk, no tape: the diag repo's xl-mode.md section 1)
# replaced by stand-ins under sim/core/lean, each with its entity's ports and the outputs the
# real block gives then, cited there (the README's "The lean build"). Its own work library:
# the full build, the reference, is never overwritten. upstream file -> (entity, stand-in)
LEAN_WORKDIR = "sim/core_sim/work_lean"
LEAN_STANDINS = {
    A8 + "vbxe.vhdl": ("VBXE", "sim/core/lean/vbxe.vhd"),
    "rtl/common/components/large_bram.vhdl": ("large_bram", "sim/core/lean/large_bram.vhd"),
    A8 + "pokeymax/sid/top.vhdl": ("SID_top", "sim/core/lean/sid_top.vhd"),
    A8 + "pokeymax/psg/top.vhdl": ("PSG_top", "sim/core/lean/psg_top.vhd"),
    A8 + "pokeymax/sample/top.vhdl": ("sample_top", "sim/core/lean/sample_top.vhd"),
    "rtl/common/sioemu/sio_handler.vhdl": ("sio_handler", "sim/core/lean/sio_handler.vhd"),
    "rtl/common/sioemu/tape_handler.vhdl": ("tape_handler", "sim/core/lean/tape_handler.vhd"),
}


def qip_sources(root=ROOT):
    """files800.qip's VHDL_FILE paths, in its order."""
    out = []
    for line in (root / QIP).read_text(encoding="latin-1").splitlines():
        m = re.search(r"-name\s+VHDL_FILE\s+(\S+)", line)
        if m:
            out.append(m.group(1))
    return out


def all_patches(extra=None):
    """run.PATCHES, then CORE_PATCHES, then TAP_PATCHES, then CONTROL_PATCHES, then extra
    (LLVM_PATCHES for the LLVM build) if given; one hunk list per file."""
    out = {}
    for table in (run.PATCHES, CORE_PATCHES, TAP_PATCHES, CONTROL_PATCHES, extra or {}):
        for rel, hunks in table.items():
            out.setdefault(rel, []).extend(hunks)
    return out


def write_if_changed(path, text):
    """Write text (latin-1, LF) unless the file already holds it; True when written."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = text.encode("latin-1")
    if path.is_file() and path.read_bytes() == data:
        return False
    path.write_bytes(data)
    return True


def patched_sources(outdir, root=ROOT, extra=None):
    """The files to analyse: qip_sources() then BENCH_FILES. A file with patches
    (all_patches(extra)) is written to outdir/<its path relative to root> (only when its
    text changed, so GHDL's make sees no new file) and that copy is named instead."""
    patches = all_patches(extra)
    out = []
    for rel in qip_sources(root) + BENCH_FILES:
        if rel in patches:
            text = (root / rel).read_text(encoding="latin-1")
            copy = Path(outdir) / rel
            write_if_changed(copy, run.apply_patches(text, patches[rel], rel))
            out.append(copy)
        else:
            out.append(root / rel)
    return out


def lean_sources(outdir, root=ROOT, extra=None):
    """The lean build's files: patched_sources(), each LEAN_STANDINS file's stand-in in its place."""
    rels = qip_sources(root) + BENCH_FILES
    return [root / LEAN_STANDINS[rel][1] if rel in LEAN_STANDINS else path
            for rel, path in zip(rels, patched_sources(outdir, root, extra))]
