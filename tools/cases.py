"""The test cases, numbered; conformance/cases.mbt has the same."""

import zlib

from points import *
from reference import *


# cases from here on have many points
LONG = 100000
LONG_COUNT = 20000


class Case:
    def __init__(self, index):
        r = Random(index)
        self.index = index
        self.fmt = index % 11
        self.version = (1 if self.fmt < 6 else 3) + index // 11 % 2
        self.look = index // 22 % 5
        # laz-rs and LASzip disagree about extra bytes in version 1
        self.extra = 0 if self.version == 1 else r.pick([0, 0, 0, 1, 2, 3, 7, 16])
        n = self.count = r.pick([0, 1, 2, 3, 10, 50, 100, 100, 250, 250, 600])
        if index >= LONG:
            n = self.count = LONG_COUNT
        self.chunk_size, self.chunks = 50000, None
        kind = r.below(4)
        if kind == 1:
            self.chunk_size = r.pick([1, 2, 10, 50, 125, 250, 500])
        elif kind == 2:
            self.chunk_size = 1 + r.below(n + 1)
        elif kind == 3:
            self.chunk_size, self.chunks = VARIABLE, []
            left = n
            while left:
                size = min(left, 1 + r.below(n // 2 + 1))
                self.chunks.append(size)
                left -= size
        self.offset = r.pick([0, 0, 227, 1000])
        self.selection = r.below(4096)
        self.points = make_points(r, self.fmt, self.extra, n, self.look)
        self.vlr = record(self.fmt, self.extra, self.version, self.chunk_size)

    def compress(self):
        return compress_rs(self.vlr, self.points, self.chunks, self.offset)

    def line(self):
        packed = self.compress()
        # laz-rs does not separate the fields of formats 0 to 5 either
        part = decompress_rs(self.vlr, packed, self.count, self.offset, self.selection)
        assert decompress_rs(self.vlr, packed, self.count, self.offset) == self.points
        return "%d %d %08x %08x %08x" % (
            self.index, len(packed),
            zlib.crc32(self.vlr), zlib.crc32(packed), zlib.crc32(part),
        )


def damage(index, packed):
    """Compressed points with a few wrong bytes or without the end."""
    r = Random(index ^ 0x40000000)
    n = len(packed)
    kind = r.below(4)
    if kind == 0:
        return packed[: r.below(n)]
    start, end = [(0, 0), (0, n), (0, min(n, 100)), (max(0, n - 40), n)][kind]
    out = bytearray(packed)
    for _ in range(1 + r.below(3)):
        at = start + r.below(end - start)
        out[at] = r.below(256)
    return bytes(out)
