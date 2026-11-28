#!/usr/bin/env python3
"""dsk.py - read/write Amstrad CPC DSK / EDSK images (FDD3000 geometry helpers).

A disk is held as `Disk.tracks`: dict (cyl, side) -> list of Sector in stored
(physical) order.  A missing key means "unformatted track".

Standard "MV - CPC" and "EXTENDED CPC DSK" images are read; EDSK is written.
Weak-sector copies (EDSK data_size a
multiple of the sector size) keep the first copy.

CLI:
    dsk.py info IMAGE
    dsk.py new IMAGE NCYL NSIDES [--unformatted]
"""

import sys

# Physical sector order written by TMX FORMAT.COM: 0,1,...,15.  Its ID table
# reads 01..0F,00,FFh, but each header is sent before R is updated, so
# sector k carries table[k-1] (sector 0 keeps the initial R=0).
SECTOR_ORDER = list(range(16))


class Sector:
    __slots__ = ("C", "H", "R", "N", "st1", "st2", "data")

    def __init__(self, C, H, R, N=1, data=None, st1=0, st2=0):
        self.C, self.H, self.R, self.N = C, H, R, N
        self.st1, self.st2 = st1, st2
        size = 128 << N
        self.data = bytearray(data if data is not None else b"\xE5" * size)

    def __repr__(self):
        return "Sector(C=%d,H=%d,R=%d,N=%d,%dB)" % (self.C, self.H, self.R, self.N, len(self.data))


class Disk:
    def __init__(self, ncyl=0, nsides=1, creator="timex-cpm80ds"):
        self.ncyl = ncyl
        self.nsides = nsides
        self.creator = creator
        self.tracks = {}

    # ---------------------------------------------------------------- access
    def track(self, cyl, side):
        return self.tracks.get((cyl, side))

    def find(self, cyl, side, R, C=None):
        """Sector with ID R (and C if given) on physical (cyl, side), or None."""
        t = self.tracks.get((cyl, side))
        if not t:
            return None
        for s in t:
            if s.R == R and (C is None or s.C == C):
                return s
        return None

    def read(self, cyl, side, R):
        s = self.find(cyl, side, R)
        if s is None:
            raise KeyError("missing sector cyl=%d side=%d R=%d" % (cyl, side, R))
        return bytes(s.data)

    def write(self, cyl, side, R, data):
        s = self.find(cyl, side, R)
        if s is None:
            raise KeyError("missing sector cyl=%d side=%d R=%d" % (cyl, side, R))
        assert len(data) == len(s.data)
        s.data[:] = data

    def set_track(self, cyl, side, sectors):
        self.tracks[(cyl, side)] = sectors
        self.ncyl = max(self.ncyl, cyl + 1)
        self.nsides = max(self.nsides, side + 1)

    # ------------------------------------------------------------------ load
    @classmethod
    def load(cls, path):
        with open(path, "rb") as f:
            raw = f.read()
        return cls.from_bytes(raw)

    @classmethod
    def from_bytes(cls, raw):
        ext = raw.startswith(b"EXTENDED CPC DSK")
        if not ext and not raw.startswith(b"MV - CPC"):
            raise ValueError("not a DSK/EDSK image")
        d = cls(raw[0x30], raw[0x31], raw[0x22:0x30].rstrip(b"\0").decode("latin-1"))
        ntracks = raw[0x30] * raw[0x31]
        std_size = raw[0x32] | (raw[0x33] << 8)
        off = 256
        for rec in range(ntracks):
            size = raw[0x34 + rec] * 256 if ext else std_size
            if size == 0:
                continue
            if off + 256 > len(raw):
                break
            th = raw[off:off + 256]
            if not th.startswith(b"Track-Info"):
                off += size
                continue
            cyl, side = th[0x10], th[0x11]
            nsec = th[0x15]
            std_n = th[0x14]
            data_off = off + 256
            sectors = []
            for i in range(nsec):
                e = th[0x18 + 8 * i:0x20 + 8 * i]
                C, H, R, N, st1, st2 = e[0], e[1], e[2], e[3], e[4], e[5]
                ssize = 128 << min(N, 6)
                stored = (e[6] | (e[7] << 8)) if ext else (128 << std_n)
                blob = raw[data_off:data_off + stored]
                data_off += stored
                if stored == 0:
                    continue                    # ID without data
                if stored >= ssize:
                    blob = blob[:ssize]         # weak copies: keep the first
                else:
                    blob = blob + b"\xE5" * (ssize - stored)
                sectors.append(Sector(C, H, R, N, blob, st1, st2))
            d.tracks[(cyl, side)] = sectors
            off += size
        return d

    # ------------------------------------------------------------------ save
    def to_bytes(self):
        hdr = bytearray(256)
        hdr[0:34] = b"EXTENDED CPC DSK File\r\nDisk-Info\r\n"
        c = self.creator.encode("latin-1")[:14]
        hdr[0x22:0x22 + len(c)] = c
        hdr[0x30] = self.ncyl
        hdr[0x31] = self.nsides
        body = bytearray()
        for cyl in range(self.ncyl):
            for side in range(self.nsides):
                rec = cyl * self.nsides + side
                secs = self.tracks.get((cyl, side))
                if not secs:
                    hdr[0x34 + rec] = 0
                    continue
                th = bytearray(256)
                th[0:12] = b"Track-Info\r\n"
                th[0x10], th[0x11] = cyl, side
                th[0x14] = secs[0].N
                th[0x15] = len(secs)
                th[0x16] = 0x4E
                th[0x17] = 0xE5
                data = bytearray()
                for i, s in enumerate(secs):
                    n = len(s.data)
                    th[0x18 + 8 * i:0x20 + 8 * i] = bytes(
                        [s.C, s.H, s.R, s.N, s.st1, s.st2, n & 0xFF, n >> 8])
                    data += s.data
                blk = th + data
                if len(blk) % 256:
                    blk += b"\0" * (256 - len(blk) % 256)
                hdr[0x34 + rec] = len(blk) // 256
                body += blk
        return bytes(hdr + body)

    def save(self, path):
        with open(path, "wb") as f:
            f.write(self.to_bytes())


def fdd3000_track(cyl, side, fill=0xE5):
    return [Sector(cyl, side, r, 1, bytes([fill]) * 256) for r in SECTOR_ORDER]


def new_formatted(ncyl, nsides, fill=0xE5):
    d = Disk(ncyl, nsides)
    for cyl in range(ncyl):
        for side in range(nsides):
            d.tracks[(cyl, side)] = fdd3000_track(cyl, side, fill)
    return d


def new_unformatted(ncyl, nsides):
    return Disk(ncyl, nsides)


def main(argv):
    if len(argv) >= 2 and argv[0] == "info":
        d = Disk.load(argv[1])
        print("creator %r  cylinders %d  sides %d" % (d.creator, d.ncyl, d.nsides))
        for (cyl, side) in sorted(d.tracks):
            secs = d.tracks[(cyl, side)]
            ids = " ".join("%X" % s.R for s in secs)
            hs = sorted({s.H for s in secs})
            cs = sorted({s.C for s in secs})
            print("cyl %2d side %d: %2d sectors  C=%s H=%s  R: %s" % (cyl, side, len(secs), cs, hs, ids))
        return 0
    if len(argv) >= 4 and argv[0] == "new":
        ncyl, nsides = int(argv[2]), int(argv[3])
        d = new_unformatted(ncyl, nsides) if "--unformatted" in argv else new_formatted(ncyl, nsides)
        d.save(argv[1])
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
