"""Hand-made inputs on which laz-rs and LASzip might disagree, found by reading
both sources. Prints what each of them does."""

import struct

from points import SIZES, Random, make_points
from reference import *


def report(name, fmt, points):
    cpp = compress_cpp(fmt, 0, points)
    offset, vlr, body = split(cpp)
    n = len(points) // SIZES[fmt]
    rs = compress_rs(vlr, points, base=offset)
    print(
        f"{name}: same bytes {rs == body} (sizes {len(rs)}, {len(body)});",
        f"laz-rs lossless {decompress_rs(vlr, rs, n, offset) == points},",
        f"LASzip lossless {decompress_cpp(cpp) == points}",
    )


def f64(x):
    return struct.unpack("<Q", struct.pack("<d", x))[0]


def gps_points(fmt, times):
    """Points that differ in the GPS time only; `times` are bit patterns."""
    one = make_points(Random(3), fmt, 0, 1, 0)
    at = 20 if fmt < 6 else 22
    return b"".join(one[:at] + struct.pack("<Q", t) + one[at + 8 :] for t in times)


def wave_points(fmt, floats):
    one = make_points(Random(3), fmt, 0, 1, 0)
    at = SIZES[fmt] - 12
    return b"".join(one[:at] + struct.pack("<I", x) + one[at + 4 :] for x in floats)


T = f64(1.0e8)
for fmt in (1, 6):
    report(f"format {fmt}, GPS steps in the ratio 8388607:16777215", fmt,
           gps_points(fmt, [T, T + 16777215, T + 16777215 + 8388607]))
    report(f"format {fmt}, GPS steps in the ratio -8388607:16777215", fmt,
           gps_points(fmt, [T, T + 16777215, T + 16777215 - 8388607]))
    big = (1 << 31) - 1
    report(f"format {fmt}, huge GPS steps", fmt,
           gps_points(fmt, [T, T + 1, T + 1 + big, T, T - 1, T - 1 + big, T - 1]))
    report(f"format {fmt}, GPS time 0.0, -0.0", fmt,
           gps_points(fmt, [0, 1 << 63, 0, 0, 1 << 63]))
    report(f"format {fmt}, GPS time NaN", fmt,
           gps_points(fmt, [0x7FF8000000000000] * 9))
for fmt in (4, 9, 10):
    report(f"format {fmt}, wave dx 0.0, -0.0", fmt, wave_points(fmt, [0, 1 << 31, 0]))
    report(f"format {fmt}, wave dx NaN", fmt, wave_points(fmt, [0x7FC00000] * 9))
one = make_points(Random(3), 7, 0, 1, 0)
for rgb in ((9, 9, 9), (9, 9, 8)):
    report(f"format 7, constant color {rgb}", 7, (one[:30] + struct.pack("<HHH", *rgb)) * 9)
for fmt in (1, 6):
    for n in (0, 1, 2):
        report(f"format {fmt}, {n} points", fmt, make_points(Random(5), fmt, 0, n, 0))

print("\nFiles written by laz-rs, read by LASzip:")
for fmt, version, wave in ((3, 1, 1), (5, 1, 1), (4, 2, 1), (4, 2, 2), (10, 3, 3), (10, 4, 4)):
    for chunks in (None, [10, 90, 1, 399]):
        p = make_points(Random(8), fmt, 3, 500, 0)
        vlr = record(fmt, 3, version, 100 if chunks is None else VARIABLE, wave)
        laz = las_file(fmt, 3, p, vlr, lambda at: compress_rs(vlr, p, chunks, at))
        try:
            what = "ok" if decompress_cpp(laz) == p else "WRONG POINTS"
        except Exception as e:
            what = f"error: {e}"
        print(f"  format {fmt} items version {version} wavepacket version {wave}",
              "variable chunks" if chunks else "fixed chunks", what)

print("\nEmpty chunk in a variable-size file (laz-rs reading its own output):")
for fmt in (1, 6):
    p = make_points(Random(8), fmt, 0, 20, 0)
    vlr = record(fmt, 0, 2 if fmt < 6 else 3, VARIABLE)
    c = compress_rs(vlr, p, [10, 0, 10])
    try:
        print("  format", fmt, decompress_rs(vlr, c, 20) == p)
    except Exception as e:
        print("  format", fmt, "error:", e)
print(bytes(lazrs.LazVlr.new_for_compression(4, 2).record_data()).hex(" ", 2))
