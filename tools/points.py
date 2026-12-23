"""Deterministic test points, reproduced bit for bit by conformance/points.mbt.

Only 32-bit xorshift and integer arithmetic are used, so that both programs can
make the same data without exchanging files.
"""

import struct

M32 = 0xFFFFFFFF
M64 = 0xFFFFFFFFFFFFFFFF

SIZES = [20, 28, 26, 34, 57, 63, 30, 36, 38, 59, 67]


class Random:
    def __init__(self, seed):
        self.x = ((seed * 0x9E3779B1) & M32) ^ 0x5BD1E995 or 1

    def next(self):
        x = self.x
        x ^= (x << 13) & M32
        x ^= x >> 17
        x ^= (x << 5) & M32
        self.x = x
        return x

    def below(self, n):
        return (self.next() >> 3) % n

    def pick(self, choices):
        return choices[self.below(len(choices))]


def i32(v):
    v &= M32
    return v - (1 << 32) if v >> 31 else v


# what the points look like
SCAN = 0  # a scanner sweeping over terrain; every field varies
FROZEN = 1  # like SCAN, but some fields never change
NOISE = 2  # every byte is random
FLICKER = 3  # each byte keeps its value with probability 7/8
CONSTANT = 4  # all points are equal

RETURNS_OLD = [1, 1, 1, 2, 2, 3, 4, 5, 7]
RETURNS_NEW = [1, 1, 1, 1, 2, 2, 3, 4, 5, 6, 8, 11, 15]


class Scanner:
    def __init__(self, r, fmt, extra):
        self.r, self.fmt, self.extra = r, fmt, extra
        self.sx, self.sy = r.below(2000000) - 1000000, r.below(2000000) - 1000000
        self.sz = r.below(100000)
        self.dir, self.edge = 1, 0
        self.left = self.ret = self.n = 0
        self.channel = r.below(4)
        self.gps = (0x41B1E1A300000000 + r.below(1 << 28)) & M64
        self.saved = [self.gps] * 4
        self.slot = 0
        self.dt = 100 + r.below(200)
        self.burst, self.event = 0, 0
        self.cls, self.flags, self.user = 2, 0, r.below(256)
        self.source = 1 + r.below(100)
        self.rgb = [r.below(65536) for _ in range(3)]
        self.wide_color = r.below(2)
        self.nir = r.below(65536)
        self.wave = [1, 60 + r.below(1000), 512]
        self.walk = 0

    def pulse(self):
        r = self.r
        if r.below(4) == 0:
            self.channel = r.below(4)
        table = RETURNS_OLD if self.fmt < 6 else RETURNS_NEW
        self.n = self.left = table[r.below(len(table))]
        self.ret = 0
        self.sx = i32(self.sx + self.dir * (60 + r.below(25)))
        self.edge = 0
        if r.below(80) == 0:
            self.dir, self.edge = -self.dir, 1
            self.sy = i32(self.sy + 130 + r.below(9))
        if self.burst > 0:
            self.burst -= 1
        else:
            self.event = r.below(16)
            self.burst = 5 if r.below(8) == 0 else 0
        e, dt = self.event, self.dt
        if e <= 8:
            step = dt + r.below(5) - 2
        elif e == 9:
            step = 0
        elif e == 10:
            step = dt * (2 + r.below(8)) + r.below(9)
        elif e == 11:
            step = dt * (10 + r.below(480)) + r.below(99)
        elif e == 12:
            step = dt * (501 + r.below(4000))
        elif e == 13:
            step = -dt * (1 + r.below(8)) + r.below(9)
        elif e == 14:
            step = -dt * (11 + r.below(500))
        elif r.below(4) == 0:
            self.saved[self.slot] = self.gps
            self.slot = (self.slot + 1) & 3
            step = (1 << 33) + r.next()
        else:
            self.saved[self.slot], self.gps = self.gps, self.saved[r.below(4)]
            step = r.below(100)
        self.gps = (self.gps + step) & M64

    def next(self):
        r, fmt = self.r, self.fmt
        if self.left == 0:
            self.pulse()
        self.ret += 1
        self.left -= 1
        if self.left > 1 and r.below(12) == 0:
            self.ret += 1
            self.left -= 1
        ret, n = self.ret, self.n
        self.sz = i32(self.sz + r.below(9) - 4)
        x = i32(self.sx + (ret - 1) * (r.below(7) - 3))
        y = i32(self.sy + r.below(11) - 5)
        z = i32(self.sz + (n - ret) * (300 + r.below(50)))
        intensity = (4800 >> ret) + r.below(90)
        if r.below(20) == 0:
            self.cls = r.below(256)
        else:
            self.cls = 2 if ret == n else 5
        if r.below(15) == 0:
            self.flags = r.below(16)
        if r.below(10) == 0:
            self.user = r.below(256)
        if r.below(40) == 0:
            self.source = r.below(65536)
        sweep = 1 if self.dir > 0 else 0
        out = struct.pack("<iiiH", x, y, z, intensity)
        if fmt < 6:
            angle = ((self.sx >> 11) + r.below(2)) & 255
            out += struct.pack(
                "<BBBBH",
                (ret & 7) | (n & 7) << 3 | sweep << 6 | self.edge << 7,
                self.cls,
                angle,
                self.user,
                self.source,
            )
        else:
            angle = ((self.sx >> 4) + r.below(3)) & 65535
            out += struct.pack(
                "<BBBBHH",
                ret | n << 4,
                self.flags | self.channel << 4 | sweep << 6 | self.edge << 7,
                self.cls,
                self.user,
                angle,
                self.source,
            )
        if fmt not in (0, 2):
            out += struct.pack("<Q", self.gps)
        if fmt in (2, 3, 5, 7, 8, 10):
            out += self.color()
        if fmt in (8, 10):
            e = r.below(6)
            if e == 0:
                self.nir = r.below(65536)
            elif e < 4:
                self.nir = (self.nir + r.below(41) - 20) & 65535
            out += struct.pack("<H", self.nir)
        if fmt in (4, 5, 9, 10):
            out += self.wavepacket()
        return out + self.extra_bytes()

    def color(self):
        r, c = self.r, self.rgb
        kind = r.below(6)
        if kind == 0:
            c[0] = c[1] = c[2] = r.below(65536)
        elif kind == 1:
            for i in range(3):
                c[i] = r.below(65536)
        elif kind < 5:
            for i in range(3):
                c[i] = (c[i] + r.below(41) - 20) & 65535
        if self.wide_color == 0:
            for i in range(3):
                c[i] &= 255
        return struct.pack("<HHH", *c)

    def wavepacket(self):
        r, w = self.r, self.wave
        if r.below(6) == 0:
            w[0] = r.below(4)
        e = r.below(10)
        if e < 6:
            w[1] = (w[1] + w[2]) & M64
        elif e == 7:
            w[1] = (w[1] + r.below(100000)) & M64
        elif e == 8:
            high = r.next()
            w[1] = high << 32 | r.next()
        elif e == 9:
            w[1] = (w[1] - r.below(5000)) & M64
        if r.below(8) == 0:
            w[2] = 100 + r.below(2000)
        out = struct.pack("<BQI", w[0], w[1], w[2])
        out += struct.pack("<I", 0x44000000 + r.below(1 << 18))
        for _ in range(3):
            sign = 0x80000000 if r.below(5) == 0 else 0
            out += struct.pack("<I", sign | 0x38000000 + r.below(4096))
        return out

    def extra_bytes(self):
        r = self.r
        self.walk = (self.walk + r.below(5) - 1) & 255
        out = bytearray()
        for i in range(self.extra):
            kind = i & 3
            if kind == 0:
                out.append(self.walk)
            elif kind == 1:
                out.append(7)
            elif kind == 2:
                out.append(r.below(256))
            else:
                out.append(self.ret)
        return bytes(out)


def make_points(r, fmt, extra, n, look):
    """`n` records of point format `fmt` with `extra` extra bytes each."""
    size = SIZES[fmt] + extra
    if look == NOISE or look == FLICKER:
        out = bytearray()
        last = bytearray(size)
        for i in range(n):
            for k in range(size):
                if look == NOISE or i == 0 or r.below(8) == 0:
                    last[k] = r.below(256)
            out += last
        return bytes(out)
    scanner = Scanner(r, fmt, extra)
    if look == CONSTANT:
        return scanner.next() * n
    if look == SCAN:
        return b"".join(scanner.next() for _ in range(n))
    # FROZEN: hold random byte pairs of the record at the value of the first point
    frozen = [k >= 12 and r.below(3) > 0 for k in range(0, size, 2)]
    first, out = None, bytearray()
    for _ in range(n):
        p = bytearray(scanner.next())
        first = first or bytes(p)
        for k in range(size):
            if frozen[k >> 1]:
                p[k] = first[k]
        out += p
    return bytes(out)
