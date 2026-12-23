"""Prints the lines of cmd/differential, computed with laz-rs.

    python differential.py 5000 > rs.txt
    moon run --release cmd/differential 5000 > mbt.txt
    cmp rs.txt mbt.txt

With a second argument, `damaged`, the compressed points are damaged before they are
decompressed. Use compare_damaged.py for the results.
"""

import sys
import zlib

from cases import Case, damage
from reference import decompress_rs


def damaged_line(index):
    case = Case(index)
    packed = damage(index, case.compress())
    try:
        points = decompress_rs(case.vlr, packed, case.count, case.offset)
    except BaseException as error:  # a panic is not an Exception
        if isinstance(error, KeyboardInterrupt):
            raise
        kind = "panic" if "Panic" in type(error).__name__ else "error"
        return "%d %s" % (index, kind)
    return "%d %08x" % (index, zlib.crc32(points))


for index in range(int(sys.argv[1])):
    print(damaged_line(index) if len(sys.argv) > 2 else Case(index).line())
