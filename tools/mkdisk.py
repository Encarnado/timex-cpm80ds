#!/usr/bin/env python3
"""Make a bootable FDD3000 CP/M disk image (EDSK) from a build.

  mkdisk.py -g cpm80ds -s build/a12/system.bin -o build/a12/cpm80ds.dsk \
            build/a12/FORMAT.COM ref/PIP.COM ...

The disk is formatted the way FORMAT.COM formats it (16 x 256-byte
sectors, IDs 0-15, C = cylinder, H = side), the 8 KB system image goes to
CP/M tracks 0-1 in plain physical order (as SYSGEN writes it: cylinder 0
side 0 then side 1 on cpm80ds, cylinders 0 and 1 on cpm40), and the files
are copied in with the BDOS allocation rules of the geometry.

EDSK rather than standard DSK: real FDD3000 setups boot EDSK images;
the extended header also records every track size.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsk      # noqa: E402
import cpmfs    # noqa: E402

GEOMETRY = {"cpm40": (40, 1), "cpm80ds": (80, 2)}


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-g", "--geometry", choices=sorted(GEOMETRY), required=True)
    ap.add_argument("-s", "--system", help="8192-byte system image (omit: data disk)")
    ap.add_argument("-o", "--out", required=True)
    ap.add_argument("files", nargs="*", help="files to copy (name = basename, upper case)")
    a = ap.parse_args()

    ncyl, nsides = GEOMETRY[a.geometry]
    disk = dsk.new_formatted(ncyl, nsides)
    fs = cpmfs.CPMFS(disk, cpmfs.PRESETS[a.geometry])
    if a.system:
        image = open(a.system, "rb").read()
        if len(image) != 8192:
            sys.exit(f"{a.system}: {len(image)} bytes, expected 8192")
        fs.write_system(image)
    for path in a.files:
        name = os.path.basename(path).upper()
        fs.put(name, open(path, "rb").read())
    disk.save(a.out)
    kb, blocks, entries = fs.df()
    print(f"mkdisk: {a.out}: {a.geometry}, {len(a.files)} files, "
          f"{kb}K free, {entries} directory entries free")


if __name__ == "__main__":
    main()
