#!/usr/bin/env python3
"""Build MOVCPM's relocatable module for a CBIOS build.

MOVCPM.COM is DRI's relocator (0100h-08FFh, src/movcpm.asm) followed by a
page-relocatable MODULE at 0900h in DRI's PRL layout:

    0800h        header page; the word at 0801h is the module length L
    0900h        IPL + CCP + BDOS + CBIOS assembled for CCP at 0000h
                 (L = 2100h: IPL 100h, CCP 800h, BDOS E00h, CBIOS A00h)
    0900h + L    relocation bitmap, one bit per module byte, MSB first:
                 a 1 means "add the target page to this byte"
    ...          bytes left over at the end of the original file

MOVCPM adds the target base page to every marked byte, which gives the
system tracks SYSGEN writes (the first 8 KB of the relocated module).

The CCP and BDOS are DRI's and identical in every build, so their bytes
and bitmap bits are taken from the original MOVCPM.COM.  The IPL and the
CBIOS come from this build, assembled twice -- for CCP at 0000h and at
0100h -- and the bitmap marks exactly the bytes that differ by one.

With the A1.1 configuration the result must equal the original module
byte for byte (`make verify`).  The A1.1 CBIOS keeps the 1986 RAM residue
in its sector buffer; TMX's MOVCPM holds different leftovers there and
in the rest of the uninitialised RAM up to FEFFh (relocated as if they
were code), so for a RESIDUE build the bytes and bits from BLBUFF to the
end of the CBIOS slot are copied from the original module.

Usage:
  mkmovcpm.py --ref ref/MOVCPM.COM --dir build/a12 --residue 0 \
              --out build/a12/movcpm_module.bin
  (expects DIR/reloc0 and DIR/reloc1 with ipl.bin, cbios.bin, cbios.lbl)
"""

import argparse
import os
import sys

IPL_OFS, CCP_OFS, BDOS_OFS, CBIOS_OFS = 0x0000, 0x0100, 0x0900, 0x1700
CBIOS_IMG = 0x900          # bytes of cbios.bin (F600h-FEFFh)


def labels(path):
    out = {}
    for line in open(path):
        if ':' in line and 'equ' in line:
            name, rest = line.split(':', 1)
            out[name.strip()] = int(rest.split('$')[1].split()[0], 16)
    return out


def reloc_bits(b0, b1, what):
    """Bits for two assemblies one page apart: 1 where b1 = b0 + 1."""
    if len(b0) != len(b1):
        sys.exit(f"{what}: assemblies differ in length")
    bits = []
    for i, (x, y) in enumerate(zip(b0, b1)):
        if x == y:
            bits.append(0)
        elif (x + 1) & 0xFF == y:
            bits.append(1)
        else:
            sys.exit(f"{what}+{i:04X}: {x:02X} vs {y:02X} is not a page relocation")
    return bits


def get_bits(bitmap, n):
    return [(bitmap[i >> 3] >> (7 - (i & 7))) & 1 for i in range(n)]


def put_bits(bits):
    out = bytearray((len(bits) + 7) // 8)
    for i, b in enumerate(bits):
        if b:
            out[i >> 3] |= 0x80 >> (i & 7)
    return bytes(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--ref', required=True, help='original MOVCPM.COM')
    ap.add_argument('--dir', required=True, help='build dir with reloc0/ reloc1/')
    ap.add_argument('--residue', type=int, default=0)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()

    ref = open(a.ref, 'rb').read()
    hdr = 0x800 - 0x100                       # file offset of the 0800h page
    L = ref[hdr + 1] | ref[hdr + 2] << 8
    mod_ofs = 0x900 - 0x100
    image = bytearray(ref[mod_ofs:mod_ofs + L])
    bits = get_bits(ref[mod_ofs + L:mod_ofs + L + L // 8], L)
    tail = ref[mod_ofs + L + L // 8:]
    if L != 0x2100:
        sys.exit(f"unexpected module length {L:04X}")

    r0, r1 = (os.path.join(a.dir, d) for d in ('reloc0', 'reloc1'))
    rd = lambda d, f: open(os.path.join(d, f), 'rb').read()

    # IPL
    ipl0, ipl1 = rd(r0, 'ipl.bin'), rd(r1, 'ipl.bin')
    image[IPL_OFS:IPL_OFS + 0x100] = ipl0
    bits[IPL_OFS:IPL_OFS + 0x100] = reloc_bits(ipl0, ipl1, 'IPL')

    # CBIOS (the image slot runs to FFFFh; the last page is RAM and keeps
    # the original bytes and bits, SYSGEN never writes it)
    cb0, cb1 = rd(r0, 'cbios.bin'), rd(r1, 'cbios.bin')
    if len(cb0) != CBIOS_IMG:
        sys.exit(f"cbios.bin is {len(cb0)} bytes, expected {CBIOS_IMG}")
    cbits = reloc_bits(cb0, cb1, 'CBIOS')
    if a.residue:
        lb = labels(os.path.join(r0, 'cbios.lbl'))
        lo, hi = lb['BLBUFF'] - 0x1600, CBIOS_IMG   # buffer, stack, spare RAM
        ref_cb = image[CBIOS_OFS:CBIOS_OFS + CBIOS_IMG]
        ref_bits = bits[CBIOS_OFS:CBIOS_OFS + CBIOS_IMG]
        cb0 = bytearray(cb0)
        cb0[lo:hi] = ref_cb[lo:hi]
        cbits[lo:hi] = ref_bits[lo:hi]
    image[CBIOS_OFS:CBIOS_OFS + CBIOS_IMG] = cb0
    bits[CBIOS_OFS:CBIOS_OFS + CBIOS_IMG] = cbits

    out = bytes(image) + put_bits(bits) + tail
    open(a.out, 'wb').write(out)
    nrel = sum(bits[IPL_OFS:IPL_OFS + 0x100]) + sum(cbits)
    print(f"mkmovcpm: {a.out}: module {L:04X}h, {nrel} IPL/CBIOS bytes relocated")


if __name__ == '__main__':
    main()
