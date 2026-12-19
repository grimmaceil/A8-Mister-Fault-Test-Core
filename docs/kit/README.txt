Atari800_Faults test kit (2026-11-28; the OS lines corrected 2026-11-30;
the scout's part 1, the inputs, 2026-12-19)

Copy to the MiSTer SD card:
  Atari800_Faults_20261219.rbf  ->  /media/fat/_Computer/ (or _faultcore/)
  (part 1: the input faults, file version 2, and ANTIC and GTIA not there
  on the menu; Atari800_Faults_20261128b.rbf is the build before it, which
  refuses version-2 files)
  faults/*.flt  ->  /media/fat/games/ATARI800/faults/
  (replace bad-version.flt: the old one is version 2, which this build
  reads, so it would load as overvolt.flt; the new one is version 3)

The OS ROMs. The core runs the OS loaded last in the OSD: Hardware & OS,
"OS 16K" for an XL/XE and "OS 10K (400/800)" for a 400/800. The MiSTer
remembers each load (config/ATARI800.f4 and .f6) and loads it again at
every core load. The dead test names the OS by its checksum and passes
only Atari's own, so load genuine ones there, such as the two in this kit:
  boot0.rom  (Atari XL/XE OS rev 2, 16K, CRC 1F9CD270)  as "OS 16K"
  boot2.rom  (Atari 400/800 OS rev B NTSC, 10K, CRC 0E86D61D)  as "OS 10K (400/800)"
The MiSTer never reads boot0.rom or boot2.rom in this folder. It reads
them only from the core's home folder, games/ATARI800 (one on a USB drive
or a network share, such as cifs/games/ATARI800, comes first), and only
while "Use bootX.rom" is Enabled: then each is loaded after the OSD's file
at every core load and takes its place, in the normal Atari800 core too
(the two cores share that folder and the OSD's loads).

To see which OS runs: with no fault, the dead test's OS row names it. On
an XL/XE: OS XL/XE  REV 2  $1F9CD270, or REV 3  $29F133F7 for XE OS rev 3.
The fault run of 2026-11-30 had XE OS rev 3 on the XL/XE and OS rev B
NTSC on the 400/800, both loaded in the OSD.
