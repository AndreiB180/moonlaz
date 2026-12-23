"""Do laz-rs and LASzip produce the same bytes? Writes one line per case."""

import sys
from points import *
from reference import *


def show(laz):
    return laz.hex(" ", 2)


def main(points, seeds):
    bad = 0
    for fmt in range(11):
        for look in range(5):
            for seed in range(seeds):
                for extra in (0, 5):
                    r = Random(seed * 1000 + fmt * 10 + look)
                    p = make_points(r, fmt, extra, points, look)
                    cpp = compress_cpp(fmt, extra, p)
                    offset, vlr, body = split(cpp)
                    rs = compress_rs(vlr, p, base=offset)
                    same = rs == body
                    back_cpp = decompress_cpp(cpp) == p
                    back_rs = decompress_rs(vlr, body, points, offset) == p
                    ok = same and back_cpp and back_rs
                    bad += not ok
                    if not ok or seed == extra == 0:
                        print(fmt, "look", look, "seed", seed, "extra", extra,
                              len(p), "->", len(body), "same bytes:", same,
                              "back:", back_cpp, back_rs, flush=True)
    print("different:", bad)


main(int(sys.argv[1]), int(sys.argv[2]))
