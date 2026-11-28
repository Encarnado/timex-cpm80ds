#!/usr/bin/env python3
"""cpmfs.py - Timex FDD3000 CP/M 2.2 filesystem on a DSK/EDSK image.

Geometry presets
    cpm40    Cbios A1.1: 40 cyl x 1 side, BLS 1K, DSM 151, DRM 63, AL0 F0h, OFF 2
    cpm80ds  Cbios A1.2: 80 cyl x 2 sides, BLS 4K, DSM 157, DRM 127, AL0 80h, OFF 2,
             logical track T -> cylinder T>>1, side T&1 (TOS order)

Both use 32 128-byte records per logical track: 16 physical 256-byte
sectors, two records each (low half = even record).  The CBIOS skew table
SECTBO maps record pair r>>1 to a 1-based physical sector ID.

CLI:
    cpmfs.py [-g cpm40|cpm80ds] IMAGE ls
    cpmfs.py [-g ...] IMAGE get NAME [OUT]
    cpmfs.py [-g ...] IMAGE put FILE [NAME]
    cpmfs.py [-g ...] IMAGE era NAME
    cpmfs.py [-g ...] IMAGE df
    cpmfs.py [-g ...] IMAGE putsys SYSTEM.BIN     (8192-byte system image)
    cpmfs.py [-g ...] IMAGE getsys OUT
Names take an optional user prefix "N:NAME.EXT".  Without -g the geometry
is guessed from the image (2 sides or > 40 cylinders -> cpm80ds).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsk  # noqa: E402

SECTBO = [1, 6, 11, 16, 5, 10, 15, 4, 9, 14, 3, 8, 13, 2, 7, 12]


class Geometry:
    def __init__(self, name, bls, dsm, drm, off, mapping, al0=None, spt=32, skew=SECTBO):
        assert dsm < 256, "only 8-bit allocation maps (DSM < 256) are supported"
        self.name, self.bls, self.dsm, self.drm, self.off = name, bls, dsm, drm, off
        self.mapping, self.spt, self.skew = mapping, spt, skew
        self.exm = bls // 1024 - 1
        # blocks reserved for the directory = the 1-bits of AL0/AL1 (A1.1:
        # AL0=F0h reserves 4 x 1K although DRM=63 fills only 2)
        self.dir_blocks = al0 or ((drm + 1) * 32 + bls - 1) // bls
        self.dir_bytes = (drm + 1) * 32
        self.recs_per_block = bls // 128

    def phys(self, track):
        """Logical CP/M track -> physical (cylinder, side)."""
        if self.mapping == "fold":
            return track >> 1, track & 1
        return track, 0

    def __repr__(self):
        return "<%s BLS=%d DSM=%d DRM=%d EXM=%d OFF=%d %s>" % (
            self.name, self.bls, self.dsm, self.drm, self.exm, self.off, self.mapping)


PRESETS = {
    "cpm40": Geometry("cpm40", 1024, 151, 63, 2, "ss", al0=4),         # AL0=F0h
    "cpm80ds": Geometry("cpm80ds", 4096, 157, 127, 2, "fold", al0=1),  # AL0=80h
}


def guess(disk):
    return PRESETS["cpm80ds" if (disk.nsides > 1 or disk.ncyl > 42) else "cpm40"]


def parse_name(s):
    user = 0
    if ":" in s:
        u, s = s.split(":", 1)
        user = int(u)
    s = s.upper()
    if "." in s:
        n, e = s.split(".", 1)
    else:
        n, e = s, ""
    if not n or len(n) > 8 or len(e) > 3:
        raise ValueError("bad CP/M name %r" % s)
    return user, n.ljust(8).encode(), e.ljust(3).encode()


def fmt_name(n, e):
    n = bytes(c & 0x7F for c in n).decode("latin-1").rstrip()
    e = bytes(c & 0x7F for c in e).decode("latin-1").rstrip()
    return n + ("." + e if e else "")


class CPMFS:
    def __init__(self, disk, geom=None):
        self.disk = disk
        self.g = geom or guess(disk)

    # ---------------------------------------------------------- record I/O
    def _loc(self, track, rec):
        cyl, side = self.g.phys(track)
        R = self.g.skew[rec >> 1] - 1
        return cyl, side, R, (rec & 1) * 128

    def read_record(self, track, rec):
        cyl, side, R, o = self._loc(track, rec)
        return self.disk.read(cyl, side, R)[o:o + 128]

    def write_record(self, track, rec, data):
        assert len(data) == 128
        cyl, side, R, o = self._loc(track, rec)
        s = self.disk.find(cyl, side, R)
        if s is None:
            raise KeyError("missing sector cyl=%d side=%d R=%d" % (cyl, side, R))
        s.data[o:o + 128] = data

    def _blockrec(self, block, i):
        a = block * self.g.recs_per_block + i
        return self.g.off + a // self.g.spt, a % self.g.spt

    def read_block(self, block):
        return b"".join(self.read_record(*self._blockrec(block, i))
                        for i in range(self.g.recs_per_block))

    def write_block(self, block, data):
        data = bytes(data).ljust(self.g.bls, b"\x1A")
        for i in range(self.g.recs_per_block):
            self.write_record(*self._blockrec(block, i), data[i * 128:(i + 1) * 128])

    # ----------------------------------------------------------- directory
    def read_dir(self):
        raw = b"".join(self.read_block(b) for b in range(self.g.dir_blocks))[:self.g.dir_bytes]
        return [bytearray(raw[i * 32:(i + 1) * 32]) for i in range(self.g.drm + 1)]

    def write_dir(self, entries):
        raw = b"".join(bytes(e) for e in entries)
        nblk = (len(raw) + self.g.bls - 1) // self.g.bls
        for b in range(nblk):
            self.write_block(b, raw[b * self.g.bls:(b + 1) * self.g.bls].ljust(self.g.bls, b"\xE5"))

    def _extent_no(self, e):
        return ((e[14] & 0x3F) << 5) | (e[12] & 0x1F)

    def files(self):
        """dict (user, name8, ext3) -> sorted list of directory entries."""
        out = {}
        for e in self.read_dir():
            if e[0] == 0xE5 or e[0] > 31:
                continue
            key = (e[0], bytes(c & 0x7F for c in e[1:9]), bytes(c & 0x7F for c in e[9:12]))
            out.setdefault(key, []).append(e)
        for k in out:
            out[k].sort(key=self._extent_no)
        return out

    def _records(self, entries):
        last = entries[-1]
        x = self._extent_no(last)
        return (x // (self.g.exm + 1)) * (self.g.exm + 1) * 128 + (x & self.g.exm) * 128 + last[15]

    def ls(self):
        res = []
        for (u, n, e), ents in sorted(self.files().items()):
            res.append((u, fmt_name(n, e), self._records(ents) * 128))
        return res

    def _lookup(self, name):
        user, n, e = parse_name(name)
        ents = self.files().get((user, n, e))
        if not ents:
            raise FileNotFoundError(name)
        return ents

    def get(self, name):
        ents = self._lookup(name)
        nrec = self._records(ents)
        data = bytearray()
        for ent in ents:
            for b in ent[16:32]:
                if b:
                    data += self.read_block(b)
        return bytes(data[:nrec * 128])

    def used_blocks(self):
        used = set(range(self.g.dir_blocks))
        for e in self.read_dir():
            if e[0] != 0xE5:
                used.update(b for b in e[16:32] if b)
        return used

    def df(self):
        free_b = self.g.dsm + 1 - len(self.used_blocks())
        free_e = sum(1 for e in self.read_dir() if e[0] == 0xE5)
        return free_b * self.g.bls // 1024, free_b, free_e

    def era(self, name):
        user, n, e = parse_name(name)
        entries = self.read_dir()
        hit = 0
        for ent in entries:
            if ent[0] == user and bytes(c & 0x7F for c in ent[1:9]) == n and \
                    bytes(c & 0x7F for c in ent[9:12]) == e:
                ent[0] = 0xE5
                hit += 1
        if not hit:
            raise FileNotFoundError(name)
        self.write_dir(entries)
        return hit

    def put(self, name, data):
        user, n, e = parse_name(name)
        try:
            self.era(name)
        except FileNotFoundError:
            pass
        g = self.g
        nrec = (len(data) + 127) // 128
        nblk = (nrec * 128 + g.bls - 1) // g.bls
        used = self.used_blocks()
        free = [b for b in range(g.dir_blocks, g.dsm + 1) if b not in used]
        if len(free) < nblk:
            raise IOError("disk full")
        blocks = free[:nblk]
        data = bytes(data).ljust(nrec * 128, b"\x1A")
        for i, b in enumerate(blocks):
            self.write_block(b, data[i * g.bls:(i + 1) * g.bls])
        recs_per_entry = 16 * g.recs_per_block          # == (EXM+1)*128
        nent = max(1, (nrec + recs_per_entry - 1) // recs_per_entry)
        entries = self.read_dir()
        slots = [i for i, x in enumerate(entries) if x[0] == 0xE5]
        if len(slots) < nent:
            raise IOError("directory full")
        for j in range(nent):
            r = min(recs_per_entry, nrec - j * recs_per_entry) if nrec else 0
            k = (r - 1) // 128 if r else 0                  # last logical extent used
            x = j * (g.exm + 1) + k
            ent = bytearray(32)
            ent[0] = user
            ent[1:9], ent[9:12] = n, e
            ent[12], ent[13], ent[14] = x & 0x1F, 0, x >> 5
            ent[15] = r - k * 128 if r else 0
            bl = blocks[j * 16:(j + 1) * 16]
            ent[16:16 + len(bl)] = bytes(bl)
            entries[slots[j]] = ent
        self.write_dir(entries)

    # -------------------------------------------------------- system tracks
    def read_system(self, n_tracks=None):
        n_tracks = n_tracks or self.g.off
        out = bytearray()
        for t in range(n_tracks):
            cyl, side = self.g.phys(t)
            for s in range(16):
                out += self.disk.read(cyl, side, s)
        return bytes(out)

    def write_system(self, image):
        assert len(image) % 4096 == 0
        for t in range(len(image) // 4096):
            cyl, side = self.g.phys(t)
            for s in range(16):
                o = (t * 16 + s) * 256
                self.disk.write(cyl, side, s, image[o:o + 256])


def main(argv):
    geom = None
    if len(argv) >= 2 and argv[0] == "-g":
        geom = PRESETS[argv[1]]
        argv = argv[2:]
    if len(argv) < 2:
        print(__doc__)
        return 2
    path, cmd, args = argv[0], argv[1], argv[2:]
    d = dsk.Disk.load(path)
    fs = CPMFS(d, geom)
    dirty = False
    if cmd == "ls":
        for u, name, size in fs.ls():
            print("%2d:%-12s %8d" % (u, name, size))
    elif cmd == "get":
        data = fs.get(args[0])
        out = args[1] if len(args) > 1 else parse_name(args[0])[1].decode().strip() + "." + parse_name(args[0])[2].decode().strip()
        open(out, "wb").write(data)
    elif cmd == "put":
        name = args[1] if len(args) > 1 else os.path.basename(args[0])
        fs.put(name, open(args[0], "rb").read())
        dirty = True
    elif cmd == "era":
        fs.era(args[0])
        dirty = True
    elif cmd == "df":
        kb, blocks, ents = fs.df()
        print("%s: %dK free (%d blocks), %d directory entries free" % (fs.g, kb, blocks, ents))
    elif cmd == "putsys":
        fs.write_system(open(args[0], "rb").read())
        dirty = True
    elif cmd == "getsys":
        open(args[0], "wb").write(fs.read_system())
    else:
        print(__doc__)
        return 2
    if dirty:
        d.save(path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
