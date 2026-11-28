# timex-cpm80ds — Timex FDD3000 CP/M 2.2, CBIOS A1.2 "80DS"

A buildable source tree for the TMX Portugal CP/M 2.2 of the Timex
FDD3000, in two configurations from one set of sources:

| config | what | disk | output |
|--------|------|------|--------|
| `a11`  | the original CBIOS A1.1 (3 June 1986), 40 tracks, 1 side | 160 KB | byte-identical to the original system and utilities (`make verify`) |
| `a12`  | **CBIOS A1.2 80DS**: 80 cylinders, 2 sides | 640 KB | new system, utilities and a bootable `cpm80ds.dsk` |

No 80-track double-sided CP/M was ever released for the FDD3000. A1.2 is
what the TMX system needs in order to run on one, nothing more: the CCP,
the BDOS, the DRI utilities and SYSGEN are unchanged.

```
make            # build/a11 and build/a12
make verify     # A1.1 == the original, byte for byte
make test       # verify + emulator tests (needs `pip install z80`)
```

You need `z80asm` 1.8 (Bas Wijnen: `brew install z80asm`) and python3.

## Disk format

|                    | A1.1 (cpm40)                 | A1.2 (cpm80ds)                    |
|--------------------|------------------------------|-----------------------------------|
| geometry           | 40 cyl × 1 side × 16 × 256   | 80 cyl × 2 sides × 16 × 256       |
| CP/M track T       | cylinder T                   | cylinder T/2, side T AND 1        |
| system (OFF = 2)   | cylinders 0 and 1            | cylinder 0, side 0 then side 1    |
| block size         | 1 KB (BSH 3, EXM 0)          | 4 KB (BSH 5, BLM 31, EXM 3)       |
| DSM / capacity     | 151 / 152 KB                 | 157 / 632 KB                      |
| directory          | 64 entries, AL0 = F0h        | 128 entries, AL0 = 80h            |
| skew               | 5:1 (SECTBO)                 | same                              |

The track order is the one TOS uses on double-sided media (TOS
`FDC_POSITION`: cylinder = track / 2, side = track AND 1), so a cpm80ds
disk reads in cylinder order and has the same physical layout as a TOS
80-track double-sided disk. With 4 KB blocks DSM stays below 256, so the directory keeps
8-bit block numbers and every allocation vector keeps its size.

Side select is HRD (port E0h) bit 4. It drives the Shugart SIDE1# line,
which is **active low**: 1 = side 0, 0 = side 1. The FD1770 does not
compare the H byte of a sector ID; FORMAT writes H = side anyway.

## What changed, and where

All A1.2 changes are `if NSIDES == 2` / `if REV >= 12` blocks in the
shared sources, so each one is explicit. Everything else is checked
against the original by `make verify`.

**IPL** (`src/ipl.asm`): it loads track 0 and track 1 without a BIOS. On
80DS, track 1 is the other side of cylinder 0, so Step In + HALT becomes
"drop SIDE1#" plus a short settle.

**CBIOS** (`src/cbios.asm`, A1.2 = `Cbios Version A1.2 80DS`)
- `FOLD`, called by `PREPARA` before every seek, turns the CP/M track
  into a cylinder (`BLCYL`) and latches the side, like TOS. `SEEK` goes to
  `BLCYL`.
- `WBOOT` reads sector 0 of track 1 by switching to side 1 instead of
  stepping in.
- DPB from the geometry. The check vectors grow from 16 to 32 bytes. The
  RAM areas still end below 10000h (ERRORD at FFC8h).
- SIOTAB is kept inside one page (CONFIGUR rewrites exactly one sector).
- Fixes in A1.2:
  - `SEEK` ignores TR00. A1.1 treats status bit 2 as an error, so every
    seek *to* cylinder 0 failed 10 times and only the caller's retry
    succeeded. That matters now that both system tracks are on
    cylinder 0.
  - `TXBYTE` restores BC/DE in the right order. A1.1 returns them swapped;
    that was harmless.
- Build-time checks: SIOTAB is within what the IPL loads and within one
  page, the image fits its 2304-byte slot, RAM stays under 64 KB, and
  DSM < 256.

**FORMAT 1.1**
- Formats NCYL × NSIDES side-tracks: side 0 and side 1 of a cylinder,
  then Step In. H = side.
- Verifies all 16 sectors (A1.1 checked 0–9).
- The ID's C byte advances only after a verified track. A1.1 advanced it
  before the verify, so a retried track got the wrong cylinder number.

**BACKUP 1.1**
- Counts CP/M tracks 0–159. It halves them for the track register and
  for seeks, and `SELECT_DRIVE` latches the side of the target track.
- One-drive mode still uses 6-track batches. 160 = 6n + 4, like 40, so it
  takes 27 disk swaps.

**CONFIGUR 1.4**
- Takes SIOTAB's offset and its system sector from the CBIOS label file
  (`build/*/cbios_cb.inc`).

  |                | A1.1                  | A1.2                         |
  |----------------|-----------------------|------------------------------|
  | SIOTAB offset  | WBOOT+06C7h           | WBOOT+06FDh                  |
  | system sector  | track 1 sector 13     | track 1 sector 14            |
  | physical place | cylinder 1            | cylinder 0, side 1           |

- Only immediates change, so no address in the program moves.

**MOVCPM**: the DRI relocator is unchanged. Its module (IPL + CCP + BDOS +
CBIOS for CCP at 0000h, plus the relocation bitmap) is rebuilt by
`tools/mkmovcpm.py` from this build's IPL and CBIOS, each assembled at two
bases one page apart. `MOVCPM 64 *` then reproduces the A1.2 system tracks
exactly. For A1.1 the same procedure reproduces TMX's bitmap bit for bit.

**SYSGEN, CCP, BDOS**: unchanged. SYSGEN only calls the BIOS (SETTRK 0
and 1), and the CBIOS decides where those tracks are.

## Layout

```
config/a11|a12/config.inc  the two configurations (geometry, revision)
include/cpm_equs.inc       hardware, memory map, derived DPB values
src/                       ipl, cbios (+ A1.1 RAM residue), ccp, bdos,
                           sysgen, format, backup, configur, movcpm
tools/mkmovcpm.py          MOVCPM module + relocation bitmap
tools/mkdisk.py            bootable EDSK: system tracks + files
tools/dsk.py, cpmfs.py     EDSK and CP/M filesystem (cpm40, cpm80ds)
tools/fdd3000emu.py        FDD3000 emulator for the tests (Z80, FD1770,
                           HRD latch; console trapped at the BIOS)
tests/                     test_emu_a11 (original disk), test_a11_build,
                           test_a12 (80DS)
ref/                       original binaries + CBIOS.MAC (TMX source)
build/<cfg>/               system.bin, *.COM, cpm40.dsk / cpm80ds.dsk,
                           *.lbl, cbios_cb.inc, movcpm_module.bin
```

## Tests

`make test` runs these on the emulator, with the real IPL, CCP, BDOS and
CBIOS of each build:

- **The original A1.1 disk** (needs an image of the original TMX boot
  disk: `make test CPM_REF_DISK=/path/to/disk.dsk`, skipped otherwise): DIR, STAT, SAVE/ERA, FORMAT, SYSGEN, PIP,
  BACKUP (including write protect), CONFIGUR, MOVCPM. 31 checks.
- **The A1.1 build's disk**: 4 checks.
- **The A1.2 disk**, 45 checks:
  - cold boot (IPL reads cylinder 0 on both sides, never steps), and
    `STAT DSK:` reporting 632 KB, 128 entries and 4 KB blocks;
  - the disk filled through SAVE until "NO SPACE", with writes on both
    sides up to cylinder 79, and every file read back byte-identical by
    `cpmfs`;
  - the ^C warm boot path (side 1 sector 0), with the CCP restored;
  - FORMAT (80 × 2 × 16 sectors, C = cylinder, H = side), SYSGEN plus a
    boot from the new disk, and PIP;
  - two-drive and one-drive BACKUP, with identical copies;
  - CONFIGUR writing exactly one sector at cylinder 0 / side 1 / R 14,
    and the disk still booting;
  - MOVCPM 64 * equal to the system tracks, then SYSGEN and a boot.

## Using it on real hardware (untested)

Everything above runs on the emulator; none of it has been on a real
FDD3000 yet. To try it:

- Fit the FDD3000 with an **80-track double-sided** drive (720 KB class,
  double density: 16 × 256 per track is the 3" format at 80 tracks). The
  12 ms step rate of the original code works and is just slow.
- Write `build/a12/cpm80ds.dsk` (EDSK) to a disk with an HxC, Greaseweazle
  or similar, and boot it. A1.2's FORMAT and SYSGEN can make further
  disks.
- All four drives use the same DPB. An A1.2 system cannot read A1.1
  (40-track) disks, and A1.1 cannot read cpm80ds disks.

## License and third-party material

The build system, the A1.2 changes, the tools (`tools/`) and the tests
are released under the MIT license (`LICENSE`).

The tree also contains, as original binaries in `ref/` and as
reassembled source in `src/`, material by others, which keeps its
original copyright notices:

- **Digital Research**: the CCP, BDOS, SYSGEN and MOVCPM relocator and
  the CP/M 2.2 utilities (PIP, STAT, ED, ASM, DDT, DUMP, LOAD, SUBMIT,
  XSUB). CP/M 2.2 has been freely redistributable since the 2001
  permission granted by Lineo (Caldera), successor to Digital Research.
- **TMX Portugal**: the original CBIOS A1.1 (`ref/CBIOS.MAC`), the IPL,
  FORMAT, BACKUP and CONFIGUR. TMX Portugal no longer exists; this
  material is published with the blessing of its former engineers.

The A1.2 "80DS" configuration is an unofficial derivative: TMX Portugal
never released an 80-track CP/M for the FDD3000.
