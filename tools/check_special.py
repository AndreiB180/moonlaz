"""Where laz-rs and LASzip differ: what do they make of our files?

    moon run --release cmd/special | python check_special.py [program]

The program is tools/laszip_chunks.cpp. It is needed for the obsolete version 1, which
the Python package of LASzip cannot write.
"""

import sys

from reference import *


def attempt(action):
    try:
        return action()
    except Exception as error:
        return error


def verdict(result, expected):
    if isinstance(result, Exception):
        return "error"
    return "yes" if result == expected else "NO"


failed = False
columns = "%-66s %11s %11s %11s %11s"
print(columns % ("", "laz-rs", "", "LASzip", ""))
print(columns % ("", "reads ours", "same bytes", "reads ours", "same bytes"))
while name := sys.stdin.readline().strip():
    fmt, extra = map(int, sys.stdin.readline().split())
    vlr, points, packed = (bytes.fromhex(sys.stdin.readline()) for _ in range(3))
    n = len(points) // (SIZES[fmt] + extra)
    offsets = []
    laz = las_file(fmt, extra, points, vlr, lambda at: offsets.append(at) or packed)
    base = offsets[0]
    rs = attempt(lambda: decompress_rs(vlr, packed, n, base))
    rs_bytes = attempt(lambda: compress_rs(vlr, points, base=base))
    cpp = attempt(lambda: decompress_cpp(laz))
    cpp_bytes = attempt(lambda: split(compress_cpp(fmt, extra, points))[2])
    old = "version 1" in name
    if old:
        cpp_bytes = packed if len(sys.argv) < 2 else run_laszip(
            sys.argv[1], fmt, extra, 1, points, base)[1]
        failed |= cpp_bytes != packed
    # laz-rs does not know the scheme of LASzip for version 1 of the extra bytes
    failed |= cpp != points or (rs != points and not old)
    # does the original recover its own output?
    lossy = "" if old or attempt(lambda: decompress_rs(vlr, rs_bytes, n, base)) == points else " loses data"
    lossy_cpp = "" if old or attempt(
        lambda: decompress_cpp(compress_cpp(fmt, extra, points))) == points else " loses data"
    print(columns % (name, verdict(rs, points), verdict(rs_bytes, packed) , verdict(cpp, points),
                     "-" if old and len(sys.argv) < 2 else verdict(cpp_bytes, packed)),
          ("| laz-rs" + lossy if lossy else "") + ("| LASzip" + lossy_cpp if lossy_cpp else ""))
sys.exit("our points were not read back" if failed else 0)
