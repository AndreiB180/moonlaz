"""Writes conformance/checksums.mbt and conformance/fixtures.mbt.

    python make_references.py <laz-rs checkout> <LASzip checkout>
"""

import base64
import pathlib
import sys
import zlib

from cases import LONG, Case
from points import *
from reference import *

CASES = 1100
LONG_CASES = 110
here = pathlib.Path(__file__).parent.parent / "conformance"
laz_rs, laszip_ = map(pathlib.Path, sys.argv[1:])


def checksums():
    out = open(here / "checksums.mbt", "w")
    out.write(
        "///|\n/// Outcomes of cases with laz-rs, the first ones and those from"
        " `LONG` on.\n/// Made by `tools/make_references.py`.\n"
        "/// Index, size, and the checksums of an `Outcome`.\n"
        "let expected_outcomes : ReadOnlyArray[(Int, Int, UInt, UInt, UInt)] = [\n"
    )
    for index in [*range(CASES), *range(LONG, LONG + LONG_CASES)]:
        _, size, vlr, packed, part = Case(index).line().split()
        out.write(f"  ({index}, {size}, 0x{vlr}, 0x{packed}, 0x{part}),\n")
    out.write("]\n")


def fixture(out, name, origin, laz, points):
    """`points` is None if the file is broken."""
    state = "None" if points is None else f"Some(0x{zlib.crc32(points):08x})"
    out.write(f'  {{\n    name: "{name}",\n    origin: {origin},\n')
    out.write(f"    points: {state},\n    text: (\n")
    text = base64.b64encode(laz).decode()
    for at in range(0, len(text), 2000):
        out.write(f"      #|{text[at:at + 2000]}\n")
    out.write("    ),\n  },\n")


def fixtures():
    out = open(here / "fixtures.mbt", "w")
    out.write(
        "///|\n/// Files written by the original programs. Made by"
        " `tools/make_references.py`.\n"
        "pub let fixtures : ReadOnlyArray[Fixture] = [\n"
    )
    for path in sorted((laz_rs / "tests/data").glob("*.laz")):
        las = path.with_suffix(".las").read_bytes()
        offset, size = struct.unpack_from("<I", las, 96)[0], struct.unpack_from("<H", las, 105)[0]
        points = las[offset : offset + size * struct.unpack_from("<I", las, 107)[0]]
        fixture(out, path.stem, "LazRs", path.read_bytes(), points)
    for path in sorted((laszip_ / "data").glob("broken_*.laz")):
        fixture(out, path.stem, "LasZip", path.read_bytes(), None)
    for fmt in range(11):
        points = make_points(Random(fmt), fmt, 3, 120, SCAN)
        laz = compress_cpp(fmt, 3, points)
        assert decompress_cpp(laz) == points
        fixture(out, f"format-{fmt}", "Generated", laz, points)
    out.write("]\n")


checksums()
fixtures()
