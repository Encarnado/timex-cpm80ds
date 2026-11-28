#!/usr/bin/env python3
"""fdd3000emu.py - TMX FDD3000 board emulator for CP/M regression tests.

Emulates what the Timex CP/M software touches on the FDD3000 board:
  * Z80A with 64 KB RAM (kosarev `z80` package)
  * FD1770 floppy controller at C0h-C3h, DRQ on port 2Fh bit 7,
    INTRQ wired to /INT (software uses IM 1 / RST 38h)
  * the 74LS273 control latch "HRD" at E0h: drive select bits 0-3 (active
    low), bit 4 SIDE1# (active low: 1 = side 0), bit 7 IN USE
  * the boot ROM, reduced to its effect: physical sector R=0 of cylinder 0,
    side 0, drive 0 is loaded at 3F00h and executed
  * the console link to the TC2068 host is NOT emulated at the nibble
    level: the BIOS console entry points are trapped instead
      - jump table CONST F606h, CONIN F609h, CONOUT F60Ch, LIST F60Fh,
        LISTST F62Dh (fixed in every CBIOS build, base F600h)
      - TXBYTE / RXBYTE (internal, used by PMSG and the disk error prompt),
        addresses taken from a z80asm label file or a dict
Disks are DSK/EDSK images (tools/dsk.py), written back with save_disks().

Library:
    m = Machine(drives={0: 'a.dsk', 1: 'b.dsk'}, labels='build/a12/cbios.lbl')
    m.boot()
    out = m.run_until()            # until the CPU waits for console input
    m.type('DIR\\r'); out = m.run_until()
    m.run_until(text='A>')        # until text appears in new output
    m.fdc.log                      # [(t, cmd, drive, cyl, side, TR, SR, status)]
    m.save_disks()                 # write images back (EDSK)

CLI:
    fdd3000emu.py --a DISK [--b DISK] [--labels LBL] [--type 'DIR\\r' ...]
                  [--until TEXT] [--max-ticks N] [--save] [--trace]
"""

import argparse
import os
import sys

import z80

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsk  # noqa: E402

A11_LABELS = {"TXBYTE": 0xFAA8, "RXBYTE": 0xFB0D}

BIOS_CONST, BIOS_CONIN, BIOS_CONOUT, BIOS_LIST, BIOS_LISTST = 0xF606, 0xF609, 0xF60C, 0xF60F, 0xF62D

TYPE1_TICKS = 2000          # restore / seek / step completion delay
XFER_DONE_TICKS = 100       # last data byte -> BUSY clear + INTRQ
TRACK_BYTES = 6250          # one revolution, MFM 250 kbit/s at 300 rpm
SEARCH_TICKS = 8000         # ID search before the first DRQ (real: up to one
                            # revolution = 800k T-states; CONFIGUR waits ~5.4k
                            # T-states between WRITE SECTOR and feeding data)
LOST_DATA_TICKS = 4000      # DRQ not serviced this long -> LOST DATA, command ends
                            # (BACKUP's write-protect probe relies on it)


class WaitingForInput(Exception):
    pass


def load_labels(path):
    labels = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if ":" not in line or "equ" not in line:
                continue
            name, rest = line.split(":", 1)
            val = rest.split("equ", 1)[1].strip()
            if val.startswith("$"):
                val = int(val[1:], 16)
            elif val.lower().endswith("h"):
                val = int(val[:-1], 16)
            else:
                val = int(val, 0)
            labels[name.strip()] = val
    return labels


# =============================================================================
# FD1770
# =============================================================================
class FD1770:
    def __init__(self, machine):
        self.m = machine
        self.tr = 0
        self.sr = 0
        self.dr = 0
        self.status = 0
        self.busy = False
        self.intrq = False
        self.drq = False
        self.type1 = True
        self.due = None             # completion time (T-states) or None
        self.cmd = None
        self.rbuf = b""             # bytes waiting to be read by the CPU
        self.rpos = 0
        self.wbuf = bytearray()     # bytes written by the CPU
        self.wneed = 0
        self.target = None          # sector being written
        self.direction = 1
        self.head = {}              # drive -> physical cylinder
        self.rot = {}               # (drive, cyl, side) -> next sector for read-address
        self.log = []
        self.unknown = []
        self.drq_since = 0
        self.drq_at = None          # first DRQ of a type II/III command

    # ------------------------------------------------------------ geometry
    def drive(self):
        return self.m.selected_drive()

    def side(self):
        return self.m.side()

    def cyl(self):
        d = self.drive()
        return self.head.get(d, 0) if d is not None else 0

    def disk(self):
        d = self.drive()
        return self.m.disks.get(d) if d is not None else None

    def track_sectors(self):
        dk = self.disk()
        if dk is None:
            return None
        return dk.tracks.get((self.cyl(), self.side()))

    def wprot(self):
        d = self.drive()
        return d is not None and self.m.write_protect.get(d, False)

    # --------------------------------------------------------------- ports
    def read_status(self):
        self.intrq = False
        if self.type1:
            s = self.status & 0x58          # RNF/seek err, CRC, WP
            if self.cyl() == 0:
                s |= 0x04                   # TR00
            if self.wprot():
                s |= 0x40
            s |= 0x20                       # spin-up complete
        else:
            s = self.status & 0x7C
            if self.drq:
                s |= 0x02
        if self.busy:
            s |= 0x01
        return s

    def read_data(self):
        if self.drq and self.rpos < len(self.rbuf):
            b = self.rbuf[self.rpos]
            self.rpos += 1
            self.dr = b
            self.drq_since = self.m.now()
            if self.rpos >= len(self.rbuf):
                self.drq = False
                self._after_read_block()
            return b
        return self.dr

    def write_data(self, v):
        self.dr = v
        if self.drq and self.wneed:
            self.wbuf.append(v)
            self.drq_since = self.m.now()
            if len(self.wbuf) >= self.wneed:
                self.drq = False
                self._after_write_block()

    # ------------------------------------------------------------ commands
    def command(self, c):
        now = self.m.now()
        self.intrq = False
        if (c & 0xF0) == 0xD0:                       # force interrupt
            self.busy = False
            self.drq = False
            self.drq_at = None
            self.due = None
            self.type1 = True
            if c & 0x08:
                self.intrq = True
            self._log(c, "force")
            return
        if self.busy:
            self.unknown.append(("cmd while busy", c))
        self.cmd = c
        self.busy = True
        self.drq = False
        self.status = 0
        self.rbuf, self.rpos, self.wbuf, self.wneed = b"", 0, bytearray(), 0
        self.drq_since = now
        self.drq_at = None
        d = self.drive()
        if c < 0x80:                                  # ---- type I
            self.type1 = True
            cyl = self.head.get(d, 0) if d is not None else 0
            op = c >> 4
            if op == 0:                               # restore
                cyl, self.tr = 0, 0
            elif op == 1:                             # seek
                step = self.dr - self.tr
                cyl = max(0, cyl + step)
                if step:
                    self.direction = 1 if step > 0 else -1
                self.tr = self.dr
            else:
                if op in (4, 5):
                    self.direction = 1
                elif op in (6, 7):
                    self.direction = -1
                cyl = max(0, cyl + self.direction)
                if op & 1:                            # u flag: update TR
                    self.tr = (self.tr + self.direction) & 0xFF
            if d is not None:
                self.head[d] = cyl
            if c & 0x04:                              # verify
                secs = self.track_sectors()
                if not secs or not any(s.C == self.tr for s in secs):
                    self.status |= 0x10
            self.due = now + TYPE1_TICKS
            self._log(c, "type1")
            return
        self.type1 = False
        if c < 0xC0:                                  # ---- type II
            if c & 0x20:                              # write sector
                if self.wprot():
                    self.status |= 0x40
                    self.due = now + 10
                    self._log(c, "wprot")
                    return
                s = self._find(self.sr)
                if s is None:
                    self.status |= 0x10
                    self.due = now + 10
                    self._log(c, "RNF")
                    return
                self.target = s
                self.wneed = len(s.data)
                self.drq_at = now + SEARCH_TICKS
                self._log(c, "write")
                return
            s = self._find(self.sr)                   # read sector
            if s is None:
                self.status |= 0x10
                self.due = now + 10
                self._log(c, "RNF")
                return
            self.rbuf = bytes(s.data)
            self.drq_at = now + SEARCH_TICKS
            self._log(c, "read")
            return
        if (c & 0xF0) == 0xC0:                        # read address
            secs = self.track_sectors()
            if not secs:
                self.status |= 0x10
                self.due = now + 10
                self._log(c, "RNF")
                return
            key = (d, self.cyl(), self.side())
            i = self.rot.get(key, 0) % len(secs)
            self.rot[key] = i + 1
            s = secs[i]
            self.rbuf = bytes([s.C, s.H, s.R, s.N, 0, 0])
            self.sr = s.C
            self.drq_at = now + SEARCH_TICKS
            self._log(c, "readaddr")
            return
        if (c & 0xF0) == 0xE0:                        # read track: unsupported
            self.unknown.append(("read track", c))
            self.status |= 0x10
            self.due = now + 10
            self._log(c, "unsupported")
            return
        # 0xF0..0xFF write track
        if self.wprot():
            self.status |= 0x40
            self.due = now + 10
            self._log(c, "wprot")
            return
        self.wneed = TRACK_BYTES
        self.drq_at = now + SEARCH_TICKS
        self._log(c, "writetrack")

    def _find(self, R):
        secs = self.track_sectors()
        if not secs:
            return None
        for s in secs:
            if s.C == self.tr and s.R == R:
                return s
        return None

    def _after_read_block(self):
        c = self.cmd
        if c is not None and 0x80 <= c < 0xA0 and (c & 0x10):     # multi-sector
            self.sr = (self.sr + 1) & 0xFF
            s = self._find(self.sr)
            if s is not None:
                self.rbuf, self.rpos, self.drq = bytes(s.data), 0, True
                return
            self.status |= 0x10
        self.due = self.m.now() + XFER_DONE_TICKS

    def _after_write_block(self):
        c = self.cmd
        if c is not None and c >= 0xF0:
            self._format_track(bytes(self.wbuf))
        elif self.target is not None:
            self.target.data[:] = self.wbuf[:len(self.target.data)]
            self.m.dirty.add(self.drive())
            if c & 0x10:                                          # multi-sector write
                self.sr = (self.sr + 1) & 0xFF
                s = self._find(self.sr)
                if s is not None:
                    self.target, self.wbuf, self.drq = s, bytearray(), True
                    return
                self.status |= 0x10
        self.target = None
        self.due = self.m.now() + XFER_DONE_TICKS

    def _format_track(self, stream):
        sectors = []
        i, sync, ident = 0, False, None
        n = len(stream)
        while i < n:
            b = stream[i]
            if b == 0xF5:
                sync = True
            elif sync and b == 0xFE and i + 4 < n:
                ident = stream[i + 1:i + 5]
                i += 4
                sync = False
            elif sync and b in (0xFB, 0xF8) and ident is not None:
                size = 128 << min(ident[3], 3)
                data = stream[i + 1:i + 1 + size]
                if len(data) == size:
                    sectors.append(dsk.Sector(ident[0], ident[1], ident[2], ident[3], data))
                ident = None
                i += size
                sync = False
            else:
                sync = False
            i += 1
        dk = self.disk()
        if dk is not None:
            dk.set_track(self.cyl(), self.side(), sectors)
            self.m.dirty.add(self.drive())
        self.m.formatted.append((self.drive(), self.cyl(), self.side(), len(sectors)))

    def tick(self, now):
        if self.drq_at is not None and now >= self.drq_at:
            self.drq_at = None
            self.drq = True
            self.drq_since = now
        if self.drq and self.due is None and now - self.drq_since > LOST_DATA_TICKS:
            self.status |= 0x04                 # LOST DATA
            self.drq = False
            self.target = None
            self.due = now
        if self.due is not None and now >= self.due:
            self.due = None
            self.busy = False
            self.drq = False
            self.intrq = True
            if self.log:
                t, c, d, cy, sd, tr, sr, _ = self.log[-1]
                self.log[-1] = (t, c, d, cy, sd, tr, sr, self.status)

    def _log(self, c, what):
        self.log.append((self.m.now(), c, self.drive(), self.cyl(), self.side(), self.tr, self.sr, what))


# =============================================================================
# Machine
# =============================================================================
class Machine:
    SLICE = 160

    def __init__(self, drives=None, labels=None, write_protect=None, trace=False):
        self.cpu = z80.Z80Machine()
        self.paths = {}
        self.disks = {}
        for n, d in (drives or {}).items():
            if isinstance(d, dsk.Disk):
                self.disks[n] = d
            else:
                self.paths[n] = d
                self.disks[n] = dsk.Disk.load(d)
        if labels is None:
            labels = dict(A11_LABELS)
        elif isinstance(labels, str):
            labels = load_labels(labels)
        self.labels = labels
        self.write_protect = dict(write_protect or {})
        self.trace = trace
        self.latch = 0xDF
        self.fdc = FD1770(self)
        self.t = 0
        self.slice_start = 0
        self.slice_len = 0
        self.output = ""
        self.printer = ""
        self.input = []
        self.waiting = False
        self.const_idle = 0
        self.dirty = set()
        self.formatted = []
        self.cpu.set_input_callback(self._in)
        self.cpu.set_output_callback(self._out)
        self.traps = {
            BIOS_CONST: self._t_const, BIOS_CONIN: self._t_conin,
            BIOS_CONOUT: self._t_conout, BIOS_LIST: self._t_list,
            BIOS_LISTST: self._t_listst,
        }
        if "TXBYTE" in labels:
            self.traps[labels["TXBYTE"]] = self._t_txbyte
        if "RXBYTE" in labels:
            self.traps[labels["RXBYTE"]] = self._t_rxbyte
        for a in self.traps:
            self.cpu.set_breakpoint(a)

    # -------------------------------------------------------------- helpers
    @property
    def mem(self):
        return self.cpu.memory

    def peek(self, a, n=1):
        return bytes(self.cpu.memory[a:a + n]) if n > 1 else self.cpu.memory[a]

    def poke(self, a, data):
        if isinstance(data, int):
            data = bytes([data])
        self.cpu.set_memory_block(a, bytes(data))

    def disk(self, n):
        return self.disks[n]

    def now(self):
        return self.slice_start + (self.slice_len - self.cpu.ticks_to_stop)

    def selected_drive(self):
        for d in range(4):
            if not (self.latch >> d) & 1:
                return d if d in self.disks else None
        return None

    def side(self):
        return 0 if self.latch & 0x10 else 1

    def save_disks(self, paths=None):
        for n, dk in self.disks.items():
            p = (paths or {}).get(n) or self.paths.get(n)
            if p:
                dk.save(p)

    def type(self, s):
        self.input.extend(s.replace("\n", "\r"))
        self.waiting = False
        self.const_idle = 0

    # ---------------------------------------------------------------- ports
    def _in(self, port):
        p = port & 0xFF
        if p == 0xC0:
            return self.fdc.read_status()
        if p == 0xC1:
            return self.fdc.tr
        if p == 0xC2:
            return self.fdc.sr
        if p == 0xC3:
            return self.fdc.read_data()
        if p == 0x2F:
            return 0x80 if self.fdc.drq else 0x00
        if p in (0x81, 0x41):
            return 0x81            # WD2123: CTS + TX ready
        return 0xFF

    def _out(self, port, v):
        p = port & 0xFF
        if p == 0xC0:
            self.fdc.command(v)
        elif p == 0xC1:
            self.fdc.tr = v
        elif p == 0xC2:
            self.fdc.sr = v
        elif p == 0xC3:
            self.fdc.write_data(v)
        elif p == 0xE0:
            self.latch = v
        elif p == 0x80:
            self.printer += chr(v)

    # ---------------------------------------------------------------- traps
    def _ret(self):
        sp = self.cpu.sp
        m = self.cpu.memory
        self.cpu.pc = m[sp] | (m[(sp + 1) & 0xFFFF] << 8)
        self.cpu.sp = (sp + 2) & 0xFFFF

    def _emit(self, ch):
        self.output += chr(ch & 0x7F)
        self.const_idle = 0

    def _t_const(self):
        if self.input:
            self.cpu.a = 0xFF
        else:
            self.cpu.a = 0x00
            self.const_idle += 1
            if self.const_idle >= 300:
                self.waiting = True
        self._ret()
        return True

    def _t_conin(self):
        if not self.input:
            self.waiting = True
            return False                    # stay on the trap
        self.cpu.a = ord(self.input.pop(0)) & 0xFF
        self.const_idle = 0
        self._ret()
        return True

    def _t_conout(self):
        self._emit(self.cpu.c)
        self._ret()
        return True

    def _t_list(self):
        self.printer += chr(self.cpu.c)
        self._ret()
        return True

    def _t_listst(self):
        self.cpu.a = 0xFF
        self._ret()
        return True

    def _t_txbyte(self):
        self._emit(self.cpu.a)
        self.cpu.a = 0
        self._ret()
        return True

    def _t_rxbyte(self):
        if not self.input:
            self.waiting = True
            return False
        self.cpu.a = ord(self.input.pop(0)) & 0xFF
        self._ret()
        return True

    # ----------------------------------------------------------------- boot
    def boot(self):
        """Boot ROM: load physical sector 0 of cyl 0 side 0, drive 0 to 3F00h."""
        d0 = self.disks[0]
        s = d0.find(0, 0, 0)
        if s is None:
            raise RuntimeError("drive A: has no boot sector (cyl 0 side 0 R=0)")
        self.poke(0x3F00, s.data)
        self.latch = 0x5E
        self.fdc.head[0] = 0
        self.fdc.tr = 0
        self.cpu.pc = 0x3F00
        self.cpu.sp = 0x3F00

    # ------------------------------------------------------------------ run
    def step(self, ticks):
        """Run about `ticks` T-states. Returns False if blocked on input."""
        end = self.t + ticks
        cpu = self.cpu
        while self.t < end:
            if self.fdc.intrq:
                cpu.on_handle_active_int()
            # z80 does not re-fire a breakpoint for the PC it starts on, so a
            # trap that blocked (CONIN with no input) is dispatched here
            f = self.traps.get(cpu.pc)
            if f is not None and not f():
                return False
            n = self.SLICE
            if self.fdc.due is not None:
                n = max(4, min(n, self.fdc.due - self.t))
            if self.fdc.drq_at is not None:
                n = max(4, min(n, self.fdc.drq_at - self.t))
            self.slice_start = self.t
            self.slice_len = n
            cpu.ticks_to_stop = n
            ev = cpu.run()
            used = n - cpu.ticks_to_stop
            self.t += used
            cpu.ticks_to_stop = 0
            self.fdc.tick(self.t)
            if ev & 2:                                  # breakpoint
                f = self.traps.get(cpu.pc)
                if f is not None and not f():
                    return False
            if self.waiting:
                return False
        return True

    def run_until(self, text=None, max_ticks=200_000_000):
        """Run until `text` appears in new output (or, with text=None, until
        the program waits for console input).  Returns the new output."""
        start = len(self.output)
        limit = self.t + max_ticks
        while self.t < limit:
            ok = self.step(20_000)
            new = self.output[start:]
            if text is not None and text in new:
                return new
            if not ok:
                if text is None:
                    return new
                raise WaitingForInput(new)
        raise TimeoutError("no %r after %d T-states; output: %r" % (
            text, max_ticks, self.output[start:][-400:]))

    def run_command(self, cmd, max_ticks=500_000_000):
        """Type a command line and return its output up to the next input wait."""
        self.type(cmd if cmd.endswith("\r") else cmd + "\r")
        return self.run_until(max_ticks=max_ticks)


def main(argv):
    ap = argparse.ArgumentParser(description="TMX FDD3000 CP/M emulator")
    for d in "abcd":
        ap.add_argument("--" + d, help="disk image for drive %s:" % d.upper())
    ap.add_argument("--labels", help="z80asm label file of the CBIOS (TXBYTE/RXBYTE)")
    ap.add_argument("--type", action="append", default=[], help="input line(s), run until input wait after each")
    ap.add_argument("--until", help="stop when this text appears")
    ap.add_argument("--max-ticks", type=int, default=500_000_000)
    ap.add_argument("--save", action="store_true", help="write modified images back")
    ap.add_argument("--trace", action="store_true", help="print the FDC command log")
    ap.add_argument("--protect", default="", help="write-protected drives, e.g. 'ab'")
    a = ap.parse_args(argv)
    drives = {i: getattr(a, d) for i, d in enumerate("abcd") if getattr(a, d)}
    wp = {"abcd".index(c): True for c in a.protect}
    m = Machine(drives, a.labels, wp)
    m.boot()
    try:
        m.run_until(max_ticks=a.max_ticks)
        for line in a.type:
            m.type(line.encode().decode("unicode_escape"))
            m.run_until(max_ticks=a.max_ticks)
        if a.until:
            m.run_until(a.until, a.max_ticks)
    except (TimeoutError, WaitingForInput) as e:
        print("\n[%s]" % type(e).__name__, file=sys.stderr)
    sys.stdout.write(m.output.replace("\r\n", "\n").replace("\r", "\n"))
    print("\n[%d T-states]" % m.t, file=sys.stderr)
    if a.trace:
        for e in m.fdc.log:
            print("t=%d cmd=%02X drv=%s cyl=%d side=%d TR=%d SR=%d %s" % e, file=sys.stderr)
    if a.save:
        m.save_disks()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
