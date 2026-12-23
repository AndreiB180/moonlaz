"""Compares two outputs of the differential test with damaged data.

    python compare_damaged.py rs.txt mbt.txt
"""

import collections
import re
import sys
import zlib

from cases import Case


def verdict(index, points):
    right = "%08x" % zlib.crc32(Case(int(index)).points)
    return "correct" if points == right else "wrong"


count = collections.Counter()
for a, b in zip(open(sys.argv[1]), open(sys.argv[2]), strict=True):
    index, a = a.split(maxsplit=1)
    other, b = b.split(maxsplit=1)
    assert index == other
    a, b = a.strip(), b.strip()
    fail_a, fail_b = a in ("error", "panic"), b.startswith("error")
    if fail_a and fail_b:
        kind = "both report an error"
    elif fail_a:
        kind = "only laz-rs reports an error, " + verdict(index, b)
    elif fail_b:
        kind = "only this library reports an error: " + re.sub(r"\d+", "N", b[6:])
    else:
        kind = ("same points, " if a == b else "DIFFERENT POINTS, ") + verdict(index, b)
    count[kind] += 1
    if len(sys.argv) > 3 and sys.argv[3] in kind:
        c = Case(int(index))
        print(index, "format", c.fmt, "version", c.version, "points", c.count,
              "chunks", c.chunk_size, c.chunks, a, b)
for kind, n in sorted(count.items()):
    print("%6d  %s" % (n, kind))
if any("DIFFERENT" in kind for kind in count):
    sys.exit("both read points, but not the same")
