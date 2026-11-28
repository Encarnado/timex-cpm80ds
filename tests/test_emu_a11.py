#!/usr/bin/env python3
"""Self-test of the test tooling against the ORIGINAL Timex CP/M A1.1 disk.

Boots an image of the original TMX boot disk (a temporary copy; path in
$CPM_REF_DISK, skipped when unset) in the FDD3000
emulator and cross-checks the emulated CP/M against tools/cpmfs.py:
sign-on, DIR, STAT, SAVE / ERA through the real BDOS + CBIOS, and
byte-identical file extraction.  Exit code 0 = all PASS.
"""

import os
import re
import shutil
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import cpmfs        # noqa: E402
import dsk          # noqa: E402
import fdd3000emu   # noqa: E402

REF_DISK = os.environ.get("CPM_REF_DISK", "")
EXTRACTED = os.path.join(HERE, "..", "ref")

results = []


def check(name, cond, detail=""):
    results.append(bool(cond))
    print("%s: %s%s" % ("PASS" if cond else "FAIL", name, (" -- " + detail) if detail and not cond else ""))


def dir_names(text):
    """Names from CP/M DIR output ('A: NAME     EXT : NAME ...')."""
    names = set()
    for line in text.replace("\r", "\n").split("\n"):
        if not line.startswith("A:"):
            continue
        for part in line[2:].split(":"):
            f = part.split()
            if len(f) == 2:
                names.add(f[0] + "." + f[1])
            elif len(f) == 1:
                names.add(f[0])
    return names


def answer(m, keys, max_ticks=400_000_000):
    out = ""
    for k in keys:
        m.type(k)
        out = m.run_until(max_ticks=max_ticks)
    return out


def tools_suite(tmp):
    """The original geometry-dependent tools, driven through the emulator."""
    a = os.path.join(tmp, "tools-a.dsk")
    b = os.path.join(tmp, "tools-b.dsk")
    shutil.copy(REF_DISK, a)
    dsk.new_unformatted(40, 1).save(b)
    system = open(os.path.join(EXTRACTED, "cpm_system_tracks.bin"), "rb").read()

    m = fdd3000emu.Machine({0: a, 1: b})
    m.boot()
    m.run_until()

    # FORMAT B: (write track x 40, side never changes)
    m.run_command("FORMAT")
    out = answer(m, ["B", "\r", "Y"])
    check("FORMAT B: completes", "Format completed" in out, out[-200:])
    answer(m, ["N"])
    m.save_disks()
    bd = dsk.Disk.load(b)
    ok = all(len(bd.tracks.get((c, 0), [])) == 16 and
             all(s.C == c and s.H == 0 and s.N == 1 for s in bd.tracks[(c, 0)])
             for c in range(40))
    check("FORMAT wrote 40 x 16 sectors, C=cyl H=0", ok)
    check("FORMAT physical sector ID order 0..15 (== dsk.SECTOR_ORDER)",
          [s.R for s in bd.tracks[(0, 0)]] == dsk.SECTOR_ORDER)

    # SYSGEN A: -> B: through the BIOS
    m.run_command("SYSGEN")
    out = answer(m, ["A", "\r", "B", "\r"])
    check("SYSGEN A: -> B:", out.count("FUNCTION COMPLETE") >= 1, out)
    answer(m, ["\r"])
    seeks0 = sum(1 for e in m.fdc.log if e[1] == 0x15 and e[5] == 0)
    print("  info: seek-to-cylinder-0 commands so far: %d (A1.1 INTRPT masks 5Ch,"
          " which includes the Type I TR00 bit, so SEEK retries 10x)" % seeks0)
    m.run_command("PIP B:=A:PIP.COM")
    m.save_disks()
    fsb = cpmfs.CPMFS(dsk.Disk.load(b))
    check("SYSGEN wrote the system tracks to B:", fsb.read_system() == system)
    check("PIP copied PIP.COM to B:", fsb.get("PIP.COM")[:7424] ==
          open(os.path.join(EXTRACTED, "PIP.COM"), "rb").read())
    m2 = fdd3000emu.Machine({0: b})
    m2.boot()
    out = m2.run_until()
    check("the SYSGEN'd disk boots", "Cbios Version A1.1" in out and out.rstrip().endswith("A>"))

    # BACKUP A: -> B: (read 16 sectors / write / verify, track by track)
    m.run_command("BACKUP")
    out = answer(m, ["A", "B", "\r"], 2_000_000_000)
    check("BACKUP completes", "Backup completed" in out, out[-200:])
    answer(m, ["N"])
    m.save_disks()
    ad, bd = dsk.Disk.load(a), dsk.Disk.load(b)
    same = all(ad.find(c, 0, r).data == bd.find(c, 0, r).data for c in range(40) for r in range(16))
    check("BACKUP copy is identical, all 40 tracks", same)

    # BACKUP onto a write-protected disk: lost-data probe + WP status
    m3 = fdd3000emu.Machine({0: a, 1: b}, write_protect={1: True})
    m3.boot()
    m3.run_until()
    m3.run_command("BACKUP")
    out = answer(m3, ["A", "B", "\r"])
    check("BACKUP detects write-protected destination", "hardware protected" in out, out[-200:])

    # CONFIGUR "S" rewrites track 1 sector 13 (RAM page FC00h, holds SIOTAB)
    m.run_command("CONFIGUR")
    n0 = len(m.fdc.log)
    out = answer(m, ["S", "A", "\r", " ", "Y", "\r"])
    writes = [e for e in m.fdc.log[n0:] if e[1] == 0xA0]
    check("CONFIGUR save = one WRITE SECTOR at cyl 1 side 0 R=13",
          [(e[3], e[4], e[6]) for e in writes] == [(1, 0, 13)], str(writes))
    answer(m, ["E"])

    # MOVCPM 64 rebuilds the system image (all but the RAM page FE00h-FEFFh)
    m.run_command("ERA CBIOS.MAC")
    out = m.run_command("MOVCPM 64 *")
    check("MOVCPM 64 *", "CONSTRUCTING 64k" in out, out)
    m.run_command("SAVE 41 CPM64.COM")
    m.save_disks()
    img = cpmfs.CPMFS(dsk.Disk.load(a)).get("CPM64.COM")[0x800:0x800 + 8192]
    diff = [i for i in range(8192) if img[i] != system[i]]
    check("MOVCPM 64 image == system tracks except FE00h-FEFFh",
          diff and min(diff) >= 0x1F00, "first diff %s" % (hex(min(diff)) if diff else None))
    check("tools suite: no unknown FDC commands", not m.fdc.unknown, str(m.fdc.unknown))


def main():
    if not os.path.isfile(REF_DISK):
        print("SKIP: set CPM_REF_DISK to an image of the original TMX CP/M boot disk")
        return 0
    tmp = tempfile.mkdtemp(prefix="cpm80ds-a11-")
    try:
        disk = os.path.join(tmp, "a11.dsk")
        shutil.copy(REF_DISK, disk)

        m = fdd3000emu.Machine({0: disk})
        m.boot()
        t0 = time.time()
        out = m.run_until()
        dt = time.time() - t0
        print("boot: %d T-states (%.2f s at 4 MHz), %.2f s wall" % (m.t, m.t / 4e6, dt))
        check("sign-on shows Cbios A1.1", "Cbios Version A1.1" in out, repr(out[-200:]))
        check("A> prompt after boot", out.rstrip().endswith("A>"), repr(out[-80:]))

        out = m.run_command("DIR")
        emu_names = dir_names(out)
        fs = cpmfs.CPMFS(dsk.Disk.load(disk))
        fs_names = {n for u, n, s in fs.ls() if u == 0}
        check("DIR lists PIP.COM and STAT.COM", {"PIP.COM", "STAT.COM"} <= emu_names, out)
        check("emulated DIR == cpmfs ls", emu_names == fs_names,
              "emu-only %s cpmfs-only %s" % (emu_names - fs_names, fs_names - emu_names))

        out = m.run_command("STAT")
        print("  STAT ->", " | ".join(l.strip() for l in out.replace("\r", "\n").split("\n") if l.strip()))
        kb, blocks, ents = fs.df()
        mm = re.search(r"A: R/W, Space: (\d+)k", out)
        check("STAT free space == cpmfs df (%dK)" % kb, mm and int(mm.group(1)) == kb, out)

        out = m.run_command("STAT DSK:")
        check("STAT DSK: 152 kilobyte capacity", re.search(r"152: Kilobyte Drive\s+Capacity", out), out)
        check("STAT DSK: 64 directory entries", re.search(r"64: 32\s+Byte Directory Entries", out), out)

        # SAVE writes 4 pages of TPA (1 KB) through BDOS -> CBIOS WRITE
        m.poke(0x0100, bytes((i * 7 + 3) & 0xFF for i in range(1024)))
        m.run_command("SAVE 4 T.COM")
        out = m.run_command("DIR T.COM")
        check("SAVE 4 T.COM appears in DIR", "T        COM" in out, out)
        m.save_disks()
        fs = cpmfs.CPMFS(dsk.Disk.load(disk))
        data = fs.get("T.COM")
        check("cpmfs reads T.COM written by the emulated CP/M",
              data == bytes((i * 7 + 3) & 0xFF for i in range(1024)), "len %d" % len(data))

        m.run_command("ERA T.COM")
        out = m.run_command("DIR T.COM")
        check("ERA T.COM", "NO FILE" in out.upper(), out)
        m.save_disks()
        fs = cpmfs.CPMFS(dsk.Disk.load(disk))
        check("cpmfs agrees T.COM is gone", "T.COM" not in {n for u, n, s in fs.ls()})

        # warm boot (^C at the prompt) reloads CCP via the polled WBOOT path
        m.type("\x03")
        out = m.run_until()
        check("^C warm boot returns to A>", out.rstrip().endswith("A>"), repr(out))

        # cpmfs extraction byte-identical with the canonical extracts
        bad = []
        for u, n, size in fs.ls():
            p = os.path.join(EXTRACTED, n)
            if os.path.exists(p):
                ref = open(p, "rb").read()
                got = fs.get(n)
                if got[:len(ref)] != ref or len(got) != (len(ref) + 127) // 128 * 128:
                    bad.append(n)
        check("cpmfs get == ref/ (all files)", not bad, str(bad))
        check("cpmfs get PIP.COM byte-identical",
              fs.get("PIP.COM")[:7424] == open(os.path.join(EXTRACTED, "PIP.COM"), "rb").read())
        check("system tracks == cpm_system_tracks.bin",
              fs.read_system() == open(os.path.join(EXTRACTED, "cpm_system_tracks.bin"), "rb").read())

        # EDSK round trip of the modified image
        d = dsk.Disk.load(disk)
        check("EDSK write/read round trip", dsk.Disk.from_bytes(d.to_bytes()).to_bytes() == d.to_bytes())
        check("no unknown FDC commands", not m.fdc.unknown, str(m.fdc.unknown))
        print("total emulated: %d T-states" % m.t)

        tools_suite(tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    ok = all(results)
    print("%s: %d/%d checks" % ("ALL PASS" if ok else "FAILURES", sum(results), len(results)))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
