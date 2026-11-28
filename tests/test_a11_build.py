#!/usr/bin/env python3
"""Boot the disk generated for the A1.1 reference build (build/a11/cpm40.dsk).

`make verify` already proves the A1.1 binaries equal the originals; this
checks that tools/mkdisk.py lays them out as a bootable cpm40 disk that
the emulated system reads like the original one.  Exit code 0 = PASS.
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

BUILD = os.path.join(ROOT, "build", "a11")
results = []


def check(name, cond, detail=""):
    results.append(bool(cond))
    print("%s: %s%s" % ("PASS" if cond else "FAIL", name,
                        (" -- " + str(detail)[-300:]) if detail and not cond else ""))


def main():
    tmp = tempfile.mkdtemp(prefix="cpm80ds-a11b-")
    try:
        a = os.path.join(tmp, "a.dsk")
        shutil.copy(os.path.join(BUILD, "cpm40.dsk"), a)
        m = fdd3000emu.Machine({0: a}, labels=os.path.join(BUILD, "cbios.lbl"))
        m.boot()
        out = m.run_until()
        check("A1.1 build disk boots: Cbios Version A1.1", "Cbios Version A1.1" in out, out)
        out = m.run_command("STAT DSK:")
        check("STAT DSK: 152 kilobytes", re.search(r"152: Kilobyte Drive\s+Capacity", out), out)
        out = m.run_command("DIR")
        fs = cpmfs.CPMFS(dsk.Disk.load(a), cpmfs.PRESETS["cpm40"])
        names = {n.split(".")[0] for u, n, s in fs.ls()}
        check("DIR shows every file mkdisk put on the disk",
              all(n in out for n in names), (names, out))
        data = bytes(range(256)) * 8
        m.poke(0x100, data)
        m.run_command("SAVE 8 T.DAT")
        m.save_disks()
        check("SAVE through the A1.1 CBIOS reads back with cpmfs",
              cpmfs.CPMFS(dsk.Disk.load(a), cpmfs.PRESETS["cpm40"]).get("T.DAT") == data)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    ok = all(results)
    print("%s: %d/%d checks" % ("ALL PASS" if ok else "FAILURES", sum(results), len(results)))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
