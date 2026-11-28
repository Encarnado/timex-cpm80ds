#!/usr/bin/env python3
"""Emulator tests of the A1.2 (80DS) build: build/a12/cpm80ds.dsk.

Everything runs on the FDD3000 emulator (tools/fdd3000emu.py) with the
real IPL, CCP, BDOS and A1.2 CBIOS, and the A1.2 utilities; results are
cross-checked against tools/cpmfs.py, an independent reader of the same
geometry.  Exit code 0 = all PASS.  Run `make` first.
"""

import os
import re
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import cpmfs        # noqa: E402
import dsk          # noqa: E402
import fdd3000emu   # noqa: E402

BUILD = os.path.join(ROOT, "build", "a12")
DISK = os.path.join(BUILD, "cpm80ds.dsk")
LABELS = os.path.join(BUILD, "cbios.lbl")
SYSTEM = open(os.path.join(BUILD, "system.bin"), "rb").read()
G = cpmfs.PRESETS["cpm80ds"]
NCYL, NSIDES = 80, 2

results = []


def check(name, cond, detail=""):
    results.append(bool(cond))
    print("%s: %s%s" % ("PASS" if cond else "FAIL", name,
                        (" -- " + str(detail)[-300:]) if detail and not cond else ""))


def machine(drives, **kw):
    m = fdd3000emu.Machine(drives, labels=LABELS, **kw)
    m.boot()
    return m, m.run_until()


def answer(m, keys, max_ticks=2_000_000_000):
    out = ""
    for k in keys:
        m.type(k)
        out = m.run_until(max_ticks=max_ticks)
    return out


def dir_names(text):
    names = set()
    for line in text.replace("\r", "\n").split("\n"):
        if line[:2] not in ("A:", "B:"):
            continue
        for part in line[2:].split(":"):
            f = part.split()
            if len(f) == 2:
                names.add(f[0] + "." + f[1])
            elif len(f) == 1:
                names.add(f[0])
    return names


def pattern(seed, n):
    return bytes(((i * 31 + seed * 17) ^ (i >> 8) ^ seed) & 0xFF for i in range(n))


def writes(m, since=0):
    return [e for e in m.fdc.log[since:] if e[1] & 0xE0 == 0xA0]


def fs_of(path):
    return cpmfs.CPMFS(dsk.Disk.load(path), G)


# ---------------------------------------------------------------------
def test_boot_and_files(tmp):
    a = os.path.join(tmp, "a.dsk")
    shutil.copy(DISK, a)
    m, out = machine({0: a})
    check("sign-on: Cbios Version A1.2 80DS", "Cbios Version A1.2 80DS" in out, out)
    check("A> after cold boot", out.rstrip().endswith("A>"), out[-80:])
    ipl = [(e[3], e[4], e[6]) for e in m.fdc.log if e[1] == 0x80][:30]
    want = [(0, 0, r) for r in range(1, 16)] + [(0, 1, r) for r in range(15)]
    check("IPL loaded cylinder 0: side 0 sectors 1-15, side 1 sectors 0-14", ipl == want, ipl)
    check("IPL never stepped (both system tracks on cylinder 0)",
          not any(e[1] & 0xE0 == 0x40 for e in m.fdc.log[:40]))

    out = m.run_command("STAT DSK:")
    print("  STAT DSK: ->", " | ".join(l.strip() for l in out.replace("\r", "\n").split("\n") if l.strip()))
    check("STAT DSK: 632 kilobyte capacity", re.search(r"632: Kilobyte Drive\s+Capacity", out), out)
    check("STAT DSK: 128 directory entries", re.search(r"128: 32\s+Byte Directory Entries", out), out)
    check("STAT DSK: 32 records per block (4 KB)", re.search(r"32: Records/\s*Block", out), out)
    check("STAT DSK: 2 reserved tracks", re.search(r"2: Reserved\s+Tracks", out), out)

    out = m.run_command("DIR")
    fs = fs_of(a)
    check("emulated DIR == cpmfs ls", dir_names(out) == {n for u, n, s in fs.ls()},
          (dir_names(out), fs.ls()))

    # Fill the disk through the BDOS/CBIOS: 50 KB files until it is full
    saved = {}
    n0 = len(m.fdc.log)
    for k in range(1, 16):
        data = pattern(k, 200 * 256)          # TPA 0100h-C8FFh, 13 blocks
        m.poke(0x0100, data)
        out = m.run_command("SAVE 200 F%d.DAT" % k)
        if "NO SPACE" in out.upper():
            break
        saved["F%d.DAT" % k] = data
    check("disk filled up (BDOS 'NO SPACE' reached)", "NO SPACE" in out.upper(), out)
    w = writes(m, n0)
    sides = {e[4] for e in w}
    maxcyl = max(e[3] for e in w) if w else -1
    check("writes went to both sides", sides == {0, 1}, sides)
    check("writes reached cylinder 79", maxcyl == 79, maxcyl)
    m.save_disks()
    fs = fs_of(a)
    bad = [n for n, d in saved.items() if fs.get(n)[:len(d)] != d]
    check("cpmfs reads back all %d saved files byte-identical" % len(saved), not bad, bad)

    # Physical placement: logical track T on cylinder T/2, side T&1
    d = dsk.Disk.load(a)
    t = 157                       # last data track = cylinder 78, side 1
    cyl, side = G.phys(t)
    used = any(s.data != b"\xE5" * 256 for s in d.tracks[(cyl, side)])
    check("CP/M track 157 is cylinder 78 side 1 and holds data", (cyl, side) == (78, 1) and used)

    # Warm boot (^C at the prompt: the BDOS jumps to 0000h): the CCP is
    # reloaded from cylinder 0, side 0 sectors 1-15 + side 1 sector 0.
    # Wreck the CCP first (the BDOS is executing, leave it alone).
    m.poke(0xE000, b"\x76" * 0x800)
    n0 = len(m.fdc.log)
    m.type("\x03")
    out = m.run_until()
    check("^C warm boot returns to A>", out.rstrip().endswith("A>"), out)
    wb = [(e[3], e[4], e[6]) for e in m.fdc.log[n0:] if e[1] == 0x80][:16]
    check("WBOOT read side 0 sectors 1-15, then side 1 sector 0 (no step)",
          wb == [(0, 0, r) for r in range(1, 16)] + [(0, 1, 0)], wb)
    check("warm boot restored the CCP code (E000h-E7A2h; CCP variables follow)",
          m.peek(0xE000, 0x7A3) == SYSTEM[0x100:0x100 + 0x7A3])
    out = m.run_command("DIR F1.DAT")
    check("CCP works after the warm boot", "F1" in out, out)
    # after the warm boot the BDOS has rebuilt its allocation vector from
    # the directory (the unclosed file SAVE gave up on is gone from it)
    out = m.run_command("STAT")
    kb = fs.df()[0]
    mm = re.search(r"A: R/W, Space: (\d+)k", out)
    check("STAT free space == cpmfs df (%dK)" % kb, mm and int(mm.group(1)) == kb, out)

    m.run_command("ERA *.DAT")
    m.save_disks()
    check("ERA freed the space again", fs_of(a).df()[0] == cpmfs.CPMFS(dsk.Disk.load(DISK), G).df()[0])
    check("no unknown FDC commands", not m.fdc.unknown, m.fdc.unknown)
    return a


# ---------------------------------------------------------------------
def test_tools(tmp, a):
    b = os.path.join(tmp, "b.dsk")
    dsk.new_unformatted(NCYL, NSIDES).save(b)
    m, out = machine({0: a, 1: b})

    # FORMAT B: -- 80 cylinders x 2 sides
    m.run_command("FORMAT")
    out = answer(m, ["B", "\r", "Y"])
    check("FORMAT B: completes", "Format completed" in out, out)
    answer(m, ["N"])
    m.save_disks()
    bd = dsk.Disk.load(b)
    ok = all(len(bd.tracks.get((c, s), [])) == 16 and
             all(x.C == c and x.H == s and x.N == 1 for x in bd.tracks[(c, s)])
             for c in range(NCYL) for s in range(NSIDES))
    check("FORMAT wrote 80 x 2 x 16 sectors, C=cylinder, H=side", ok)
    check("FORMAT sector IDs 0..15 on every track",
          all([x.R for x in bd.tracks[(c, s)]] == list(range(16)) for c in range(NCYL) for s in range(NSIDES)))
    check("FORMAT banner says Version 1.1", "Version 1.1" in m.output)

    # SYSGEN A: -> B:, then boot B:
    n0 = len(m.fdc.log)
    m.run_command("SYSGEN")
    out = answer(m, ["A", "\r", "B", "\r"])
    check("SYSGEN A: -> B:", "FUNCTION COMPLETE" in out, out)
    answer(m, ["\r"])
    seeks0 = [e for e in m.fdc.log[n0:] if e[1] == 0x15 and e[5] == 0]
    check("A1.2 SEEK accepts TR00: no seek+HOME retry storms on cylinder 0",
          len(seeks0) <= 4, "%d seeks to cylinder 0" % len(seeks0))
    m.run_command("PIP B:=A:*.COM")
    m.save_disks()
    fsa, fsb = fs_of(a), fs_of(b)
    check("SYSGEN put the A1.2 system on B:", fsb.read_system() == SYSTEM)
    same = all(fsb.get(n) == fsa.get(n) for u, n, s in fsa.ls())
    check("PIP B:=A:*.COM copied %d files byte-identical" % len(fsa.ls()), same)
    m2, out = machine({0: b})
    check("the FORMAT+SYSGEN disk boots", "Cbios Version A1.2 80DS" in out and out.rstrip().endswith("A>"), out)

    # BACKUP A: -> B: (two drives), all 160 tracks
    c = os.path.join(tmp, "c.dsk")
    dsk.new_formatted(NCYL, NSIDES).save(c)
    m3, out = machine({0: a, 1: c})
    m3.run_command("BACKUP")
    out = answer(m3, ["A", "B", "\r"], 4_000_000_000)
    check("BACKUP A: -> B: completes", "Backup completed" in out, out)
    check("BACKUP banner says Version 1.1", "Version 1.1" in m3.output)
    answer(m3, ["N"])
    m3.save_disks()
    ad, cd = dsk.Disk.load(a), dsk.Disk.load(c)
    same = all(ad.find(cy, s, r).data == cd.find(cy, s, r).data
               for cy in range(NCYL) for s in range(NSIDES) for r in range(16))
    check("BACKUP copy identical on all 80 x 2 tracks", same)

    # BACKUP B: -> B: (one drive, 6-track batches, 27 swaps)
    master = dsk.Disk.load(a)
    slave = dsk.new_formatted(NCYL, NSIDES)
    m4, out = machine({0: a, 1: master})
    m4.run_command("BACKUP")
    out = answer(m4, ["B", "B", "\r"], 4_000_000_000)
    swaps = 0
    for _ in range(200):
        tail = out[-120:]
        if "Insert Slave" in tail:
            m4.disks[1] = slave
            swaps += 1
        elif "Insert Master" in tail:
            m4.disks[1] = master
        elif "Backup completed" in m4.output[-400:] and "Another" in tail:
            break
        out = answer(m4, ["\r"], 4_000_000_000)
    check("one-drive BACKUP completes", "Backup completed" in m4.output, m4.output[-300:])
    check("one-drive BACKUP took 27 slave swaps (160 tracks / 6)", swaps == 27, swaps)
    same = all(master.find(cy, s, r).data == slave.find(cy, s, r).data
               for cy in range(NCYL) for s in range(NSIDES) for r in range(16))
    check("one-drive BACKUP copy identical on all tracks", same)

    # CONFIGUR save: ONE write, to the system sector holding SIOTAB
    lab = fdd3000emu.load_labels(LABELS)
    page = lab["SIOTAB"] & 0xFF00
    secno = (page - 0xE000) // 256 + 1
    track, sec = divmod(secno, 16)
    want = (track // 2, track % 2, sec)
    m.run_command("CONFIGUR")
    n0 = len(m.fdc.log)
    out = answer(m, ["S", "A", "\r", " ", "Y", "\r"])
    w = writes(m, n0)
    check("CONFIGUR save = one WRITE SECTOR at cyl/side/R = %s" % (want,),
          [(e[3], e[4], e[6]) for e in w] == [want], w)
    check("CONFIGUR banner says Version 1.4", "Version 1.4" in m.output)
    answer(m, ["E"])
    m.save_disks()
    sysa = fs_of(a).read_system()
    off = secno * 256 + (lab["SIOTAB"] & 0xFF)
    check("saved sector carries SIOTAB from RAM",
          sysa[off:off + 12] == m.peek(lab["SIOTAB"], 12))
    m5, out = machine({0: a})
    check("disk still boots after CONFIGUR", out.rstrip().endswith("A>"), out)

    # MOVCPM 64 * reproduces the A1.2 system tracks; SYSGEN it and boot
    m.run_command("ERA *.DAT")
    out = m.run_command("MOVCPM 64 *")
    check("MOVCPM 64 *", "CONSTRUCTING 64k" in out, out)
    out = m.run_command("SAVE 41 CPM64.COM")
    m.save_disks()
    img = fs_of(a).get("CPM64.COM")[0x800:0x800 + 8192]
    diff = [i for i in range(8192) if img[i] != SYSTEM[i]]
    check("MOVCPM 64 image == A1.2 system tracks (all 8192 bytes)", not diff,
          "first diff at %s" % (hex(min(diff)) if diff else None))
    d = os.path.join(tmp, "d.dsk")
    dsk.new_formatted(NCYL, NSIDES).save(d)
    m6, out = machine({0: a, 1: d})
    m6.run_command("MOVCPM 64 *")
    m6.run_command("SYSGEN")
    out = answer(m6, ["\r", "B", "\r"])
    check("SYSGEN from the MOVCPM image -> B:", "FUNCTION COMPLETE" in out, out)
    answer(m6, ["\r"])
    m6.save_disks()
    m7, out = machine({0: d})
    check("the MOVCPM+SYSGEN disk boots", "Cbios Version A1.2 80DS" in out and out.rstrip().endswith("A>"), out)
    for mm in (m, m2, m3, m4, m5, m6, m7):
        if mm.fdc.unknown:
            check("no unknown FDC commands", False, mm.fdc.unknown)
            break
    else:
        check("no unknown FDC commands in any run", True)


def main():
    if not os.path.exists(DISK):
        sys.exit("build/a12/cpm80ds.dsk missing: run make first")
    tmp = tempfile.mkdtemp(prefix="cpm80ds-a12-")
    try:
        a = test_boot_and_files(tmp)
        test_tools(tmp, a)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    ok = all(results)
    print("%s: %d/%d checks" % ("ALL PASS" if ok else "FAILURES", sum(results), len(results)))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
