#!/usr/bin/env python3
"""The core (a run_core.py run) against the diag project's tools/sim.py on the same case.

    python sim/core/compare_sim.py --core RUN_DIR --out SIM_DIR [--diag DIR] [--os FILE] [--car FILE]

It reads the run's case.txt for the machine, the RAM, the snaps and the length; runs
sim.py (python -B, its working directory --out, so nothing is written in the diag repo)
on the same cartridge and OS; and writes --out/compare.txt: SAME or DIFFERENT for the
final screen, the distinct screens in snap order, the serial lines, the code, the
speaker's beeps, COLBK's values in order and the events (their common prefix, and the
first difference with five events of context), with the times side by side. sim.py
presses START at 1 s for 0.25 s by default (its --pick START:1), so the run's case is
made with --keys START:1:0.25 --t0 cart.

--diag defaults to A8_DIAG_REPO, --os to A8_OS_800 or A8_OS_XL, --car to A8_CAR.
"""

import argparse
import os
import re
import subprocess
import sys
import zlib
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import corelog  # noqa: E402
from corecase import CPS, ST_MODE800, ST_RAM_800, ST_RAM_XL, RAM_800  # noqa: E402

SIM_RAM = {8: 0x2000, 16: 0x4000, 32: 0x8000}   # sim.py's --ram for a 400/800 below 48K (its default)


def simpy_command(diag, car, machine, ram, os_rom, seconds, snaps, events):
    """sim.py's command line for the bench's case (xl-mode.md section 4's flags)."""
    cmd = [sys.executable, "-B", str(Path(diag) / "tools" / "sim.py"), str(car)]
    if machine == "xl":
        cmd.append("--xl")
    elif machine == "xe":
        cmd += ["--xe", "--xejunk"]
    cmd += ["--osrom", str(os_rom)]
    if machine == "400800":
        if ram == 52:
            raise ValueError("sim.py has no flag for a 52K 400/800 (not checked)")
        if ram in SIM_RAM:
            cmd += ["--ram", hex(SIM_RAM[ram])]
        elif ram != 48:
            raise ValueError(f"a 400/800 with {ram}K")
    cmd += ["--until", str(seconds), "--seconds", "9999", "--snap", ",".join(str(s) for s in snaps),
            "--events", str(events)]
    return cmd


def run_simpy(cmd, out):
    """sim.py with its working directory in out; its output saved as out/simpy.txt."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    p = subprocess.run(cmd, cwd=str(out), env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    text = p.stdout.decode("utf-8", "replace").replace("\r\n", "\n")
    (out / "simpy.txt").write_text(text, encoding="utf-8", newline="\n")
    return p.returncode, text


def parse_simpy_out(text):
    """sim.py's output: screens [(t, colbk, {row: text} or a note)], final (the final screen),
    serial [lines], code, first_result (s), serial_times [s]."""
    res = dict(screens=[], final=None, serial=[], code=None, first_result=None, serial_times=[])
    cur = None
    for line in text.replace("\r", "").splitlines():
        if not line.strip():
            continue
        m = re.match(r"--- screen at ([\d.]+) s\s+COLBK \$([0-9A-F]{2})", line)
        if m:
            cur = {}
            res["screens"].append((float(m.group(1)), int(m.group(2), 16), cur))
            continue
        if line.startswith("--- final screen"):
            cur = {}
            res["final"] = cur
            continue
        m = re.match(r"\s*(\d+)\|(.*)$", line)
        if m and cur is not None:
            if m.group(2).strip():
                cur[int(m.group(1))] = m.group(2).rstrip()
            continue
        if line.startswith("(") and cur is not None and res["screens"] and res["screens"][-1][2] is cur and not cur:
            res["screens"][-1] = (res["screens"][-1][0], res["screens"][-1][1], line.strip())
            cur = None
            continue
        cur = None
        if line.startswith("serial: "):
            res["serial"].append(line[len("serial: "):])
        elif line.startswith("serial (cut): "):
            res["serial"].append("(cut) " + line[len("serial (cut): "):])
        elif line.startswith("serial port:"):
            m = re.search(r"lines at ([\d. ]+) s", line)
            if m:
                res["serial_times"] = [float(x) for x in m.group(1).split()]
        elif line.startswith("code:"):
            res["code"] = line[len("code:"):].strip()
        else:
            m = re.match(r"first result at ([\d.]+) s", line)
            if m:
                res["first_result"] = float(m.group(1))
    return res


def read_events(path):
    out = []
    for line in Path(path).read_text().splitlines():
        f = line.split()
        if len(f) == 3:
            out.append((int(f[0]), int(f[1], 16), int(f[2], 16)))
    return out


def read_case(core_out):
    """The run's machine, RAM, snaps (s) and length (s) from its case.txt."""
    rec = [list(map(int, l.split())) for l in (Path(core_out) / "case.txt").read_text().splitlines() if l.strip()]
    status = sum(r[2] << 16 * r[1] for r in rec if r[0] == 1)
    if status >> ST_MODE800 & 1:
        machine = "400800"
        code = status >> ST_RAM_800 & 15
        ram = {v: k for k, v in RAM_800.items()}[code]
    elif status >> ST_RAM_XL & 15 == 1:
        machine, ram = "xe", 128
    else:
        machine, ram = "xl", 64
    snaps = [round(r[1] / CPS, 4) for r in rec if r[0] == 6]
    stop = [r[1] for r in rec if r[0] == 9]
    t0 = [r[1] for r in rec if r[0] == 4]
    return dict(machine=machine, ram=ram, snaps=snaps, seconds=round(stop[0] / CPS, 4) if stop else 0,
                t0=t0[0] if t0 else 0)


def rows_dict(rows):
    return rows if isinstance(rows, str) else {i: r for i, r in enumerate(rows) if r.strip()}


def distinct(seq):
    out = []
    for s in seq:
        if not out or out[-1] != s:
            out.append(s)
    return out


def colbk_values(events):
    return distinct([v for _, r, v in events if r == 0xD01A])


def compare(core_out, sim_out, simpy):
    """(the report's lines, {what: SAME | DIFFERENT})."""
    core_out, sim_out = Path(core_out), Path(sim_out)
    log = corelog.parse_log(core_out / "core.log")
    sim = parse_simpy_out((sim_out / "simpy.txt").read_text(encoding="utf-8"))
    sev = read_events(sim_out / "events.txt") if (sim_out / "events.txt").is_file() else []
    cev = corelog.simpy_events(log)
    cscr = [(t, c, rows_dict(r)) for t, c, r in corelog.screens(log)]
    lines, verdicts = [], {}

    def verdict(what, a, b, show=True):
        v = "SAME" if a == b else "DIFFERENT"
        verdicts[what] = v
        lines.append(f"{what}: {v}")
        if show and v == "DIFFERENT":
            lines.append(f"    core:   {a}")
            lines.append(f"    sim.py: {b}")

    lines.append(f"core run: {core_out.name}; sim.py: {sim_out.name}")
    lines.append(f"cart entry: " + (f"${log.entry[1]:04X} at cycle {log.entry[0]}" if log.entry else "none"))
    # the final screen
    cfinal = cscr[-1][2] if cscr else None
    sfinal = sim["final"] if sim["final"] is not None else (sim["screens"][-1][2] if sim["screens"] else None)
    verdict("final screen", cfinal, sfinal, show=False)
    if verdicts["final screen"] == "DIFFERENT":
        a = cfinal if isinstance(cfinal, dict) else {0: str(cfinal)}
        b = sfinal if isinstance(sfinal, dict) else {0: str(sfinal)}
        for r in sorted(set(a) | set(b)):
            if a.get(r) != b.get(r):
                lines.append(f"    row {r:2}: core {a.get(r, '')!r}  sim.py {b.get(r, '')!r}")
    # the distinct screens
    verdict("distinct screens", distinct([s[2] for s in cscr]), distinct([s[2] for s in sim["screens"]]), show=False)
    lines.append("    screens by time (core | sim.py):")
    st = {round(t, 1): r for t, _, r in sim["screens"]}
    for t, c, r in cscr:
        s = st.get(round(t, 1))
        lines.append(f"      {t:.1f} s: {'same' if s == r else 'differ'}" + ("" if s == r else f"  core {r!r} | sim.py {s!r}"))
    # serial
    pin, ser = corelog.serial_pin(log), corelog.serial_serout(log)
    verdict("serial (pin)", pin, sim["serial"])
    verdict("serial (SEROUT)", ser, sim["serial"])
    # the code, the speaker, COLBK
    ctones = simpy.tones(cev)
    stones = simpy.tones(sev)
    verdict("code", simpy.decode(ctones), sim["code"] if sim["code"] is not None else simpy.decode(stones))
    csp, ssp = simpy.speaker(cev), simpy.speaker(sev)
    verdict("speaker", [round(hz, -1) for _, _, hz in csp], [round(hz, -1) for _, _, hz in ssp])
    verdict("COLBK values", colbk_values(cev), colbk_values(sev))
    # the events
    a, b = [(r, v) for _, r, v in cev], [(r, v) for _, r, v in sev]
    n = 0
    while n < len(a) and n < len(b) and a[n] == b[n]:
        n += 1
    verdicts["events"] = "SAME" if a == b else "DIFFERENT"
    lines.append(f"events: {verdicts['events']} (core {len(a)}, sim.py {len(b)}, common prefix {n})")
    if a != b:
        lo = max(0, n - 5)
        lines.append("    the first difference, with five events before it (line REG VAL):")
        for i in range(lo, min(n + 6, max(len(a), len(b)))):
            ca = f"{cev[i][0]:6} {cev[i][1]:04X} {cev[i][2]:02X}" if i < len(cev) else " " * 14
            sb = f"{sev[i][0]:6} {sev[i][1]:04X} {sev[i][2]:02X}" if i < len(sev) else ""
            lines.append(f"    {'>' if i == n else ' '} {i:6}  core {ca}   sim.py {sb}")
    # the times
    pinb = corelog.serial_bytes_pin(log)
    t0 = log.entry[0] if log.entry else 0
    c_ser = (pinb[0][0] - t0) / CPS if pinb else None
    s_ser = sim["serial_times"][0] if sim["serial_times"] else None
    c_tone = ctones[0][0] / 1000 if ctones else None
    s_tone = stones[0][0] / 1000 if stones else None

    def fmt(x):
        return "none" if x is None else f"{x:.3f} s"

    def ratio(x, y):
        return f"{x / y:.4f}" if x and y else "-"
    lines.append(f"times: first serial byte core {fmt(c_ser)}, sim.py's first line {fmt(s_ser)} (ratio {ratio(c_ser, s_ser)})")
    lines.append(f"times: first tone core {fmt(c_tone)}, sim.py {fmt(s_tone)} (ratio {ratio(c_tone, s_tone)})")
    lines.append(f"times: sim.py's first result at {sim['first_result']} s")
    return lines, verdicts


def crc32(path):
    return f"{zlib.crc32(Path(path).read_bytes()) & 0xFFFFFFFF:08X}"


def main(argv):
    ap = argparse.ArgumentParser(prog="compare_sim.py", description=__doc__.split("\n\n")[0])
    ap.add_argument("--core", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--diag")
    ap.add_argument("--os")
    ap.add_argument("--car")
    a = ap.parse_args(argv)
    case = read_case(a.core)
    diag = Path(a.diag or os.environ.get("A8_DIAG_REPO", ""))
    if not (diag / "tools" / "sim.py").is_file():
        raise SystemExit("no tools/sim.py: give --diag or set A8_DIAG_REPO")
    os_rom = a.os or os.environ.get("A8_OS_800" if case["machine"] == "400800" else "A8_OS_XL", "")
    car = a.car or os.environ.get("A8_CAR", "")
    if not (os_rom and car):
        raise SystemExit("give --os and --car (or A8_OS_800 / A8_OS_XL and A8_CAR)")
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    inputs = Path(a.core) / "inputs.txt"
    if inputs.is_file():
        want = dict(l.split(None, 1) for l in inputs.read_text().splitlines() if l.strip())
        for k, p in (("os", os_rom), ("car", car)):
            if want.get(k) and want[k] != crc32(p):
                raise SystemExit(f"the run's {k} had CRC32 {want[k]}, this one {crc32(p)}")
    cmd = simpy_command(diag, car, case["machine"], case["ram"], os_rom, case["seconds"], case["snaps"],
                        out / "events.txt")
    rc, _ = run_simpy(cmd, out)
    if rc:
        raise SystemExit(f"sim.py exited {rc}: see {out / 'simpy.txt'}")
    simpy = corelog.load_simpy(diag)
    lines, verdicts = compare(a.core, out, simpy)
    (out / "compare.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
