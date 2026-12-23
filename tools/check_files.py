"""Converts whole files with examples/convert and checks them with laz-rs, LASzip and
laspy. Run it at the top of the repository:

    python tools/check_files.py synthetic [backend]
    python tools/check_files.py real [backend]
    python tools/check_files.py variable <program> [backend]

`synthetic` uses LAS files of all point formats with records before and after the
points. `real` downloads the files listed below. `variable` uses chunks of variable size
written by LASzip; tools/laszip_chunks.cpp is the program.
"""

import hashlib
import io
import pathlib
import struct
import subprocess
import sys
import urllib.request

import laspy

from cases import Case
from points import *
from reference import *

FOLDER = pathlib.Path("_build/files")
PDAL = (
    "https://raw.githubusercontent.com/PDAL/PDAL/"
    "0f3cc5d740d8baed0fd7dbf522aa30c63c9e024a/test/data/"
)
USGS = (
    "https://rockyweb.usgs.gov/vdelivery/Datasets/Staged/Elevation/LPC/Projects/"
    "WY_GrandTetonNP_D22/WY_GrandTetonNP_1_D22/LAZ/"
)
# name, address, SHA-256, point format, number of points
REAL = [
    ("usgs", USGS + "USGS_LPC_WY_GrandTetonNP_D22_12WTP270840.laz",
     "8437d88083d0e5082e7bb0d4d3f70457409df592262baebd497a0a91b8cf32bb", 6, 1711112),
    ("lone-star", PDAL + "copc/lone-star.copc.laz",
     "b512d9516a03167e1187bbd26fe73a50f531b98d413ce7de99467bb03ddacc0e", 6, 518862),
    ("extra-bytes", PDAL + "laz/las_with_several_extra_byte_bloc.laz",
     "4acb579c77e2b8eb07136d55857481122d87991490aa7c875893341005e043e7", 8, 697721),
]


def convert(target, pairs):
    """Runs the example on many files at once."""
    for at in range(0, len(pairs), 100):
        paths = [str(path) for pair in pairs[at : at + 100] for path in pair]
        for path in paths[1::2]:
            pathlib.Path(path).unlink(missing_ok=True)
        subprocess.run(
            ["moon", "run", "--release", "--target", target, "examples/convert", *paths],
            check=True, stdout=subprocess.DEVNULL,
        )


def count_of(file):
    legacy = struct.unpack_from("<I", file, 107)[0]
    return (file[25] >= 4 and struct.unpack_from("<Q", file, 247)[0]) or legacy


def points_of(las):
    offset, size = struct.unpack_from("<I", las, 96)[0], struct.unpack_from("<H", las, 105)[0]
    points = las[offset : offset + size * count_of(las)]
    assert len(points) == size * count_of(las)
    return points


def as_laspy(file, backend=None):
    las = laspy.read(io.BytesIO(file), laz_backend=backend)
    header = las.header
    # laspy cannot give back the bytes of the COPC records, and it keeps the laszip
    # record of files without points
    records = [
        (v.user_id, v.record_id, v.description, v.user_id == "copc" or v.record_data_bytes())
        for v in header.vlrs if v.record_id != 22204
    ]
    extended = [
        (v.user_id, v.record_id, v.user_id == "copc" or v.record_data_bytes())
        for v in las.evlrs or []
    ]
    return (
        las.points.array.tobytes(), str(header.version), header.point_format.id,
        header.point_count, tuple(header.scales), tuple(header.offsets),
        str(header.uuid), header.system_identifier, records, extended,
    )


def check_laz(laz, las):
    """`laz` was made from `las` by this library."""
    points = points_of(las)
    offset, vlr, body = split(laz)
    assert decompress_cpp(laz) == points, "LASzip reads other points"
    assert decompress_rs(vlr, body, count_of(las), offset) == points, "laz-rs reads other points"
    expected = compress_rs(vlr, points, base=offset)
    assert body[: len(expected)] == expected, "laz-rs writes other bytes"
    tail = las[struct.unpack_from("<I", las, 96)[0] + len(points) :]
    assert body[len(expected) :] == tail, "the end of the file differs"
    plain = as_laspy(las)
    for backend in (laspy.LazBackend.Laszip, laspy.LazBackend.Lazrs):
        assert as_laspy(laz, backend) == plain, f"laspy with {backend} reads something else"


def there_and_back(target, names):
    """a.las -> a.laz -> a.back.las for each name, all checked"""
    paths = [[FOLDER / (name + end) for end in (".las", ".laz", ".back.las")] for name in names]
    convert(target, [(las, laz) for las, laz, _ in paths])
    convert(target, [(laz, back) for _, laz, back in paths])
    for las, laz, back in paths:
        las = las.read_bytes()
        assert back.read_bytes() == las, "not the same file after both conversions"
        check_laz(laz.read_bytes(), las)


def file_record(user, number, contents, extended=False):
    return struct.pack(
        "<H16sHQ32s" if extended else "<H16sHH32s", 0, user, number, len(contents), b"about it"
    ) + contents


def synthetic_file(fmt, extra, count):
    """A LAS file with everything a conversion could lose."""
    random = Random(100 * fmt + 10 * extra + count)
    points = make_points(random, fmt, extra, count, SCAN)
    las = las_file(fmt, extra, points)
    offset = len(las) - len(points)
    header = bytearray(las[:offset])
    before = file_record(b"somebody", 1, b"first record") + file_record(b"laszip encoded", 7, b"another one")
    gap = b"not a record"
    waveform = fmt in (4, 5, 9, 10)
    start = offset + len(before) + len(gap) + len(points)
    after = b"not a record either"
    if waveform or fmt >= 6:
        user, number = (b"LASF_Spec", 65535) if waveform else (b"somebody", 2)
        after = file_record(user, number, bytes(range(200)), True)
    header[4:24] = bytes(range(20))
    struct.pack_into("<II", header, 96, offset + len(before) + len(gap), 2)
    if waveform:
        struct.pack_into("<Q", header, 227, start)
    if fmt >= 6:
        struct.pack_into("<QI", header, 235, start, 1)
    return bytes(header) + before + gap + points + after


def synthetic(target):
    names = []
    for fmt in range(11):
        for extra in (0, 5):
            for count in (0, 1, 3000):
                name = f"format-{fmt}-{extra}-{count}"
                (FOLDER / (name + ".las")).write_bytes(synthetic_file(fmt, extra, count))
                names.append(name)
    there_and_back(target, names)
    print(f"{len(names)} synthetic files, {target}: the same again after both conversions,")
    print("  read back by LASzip, laz-rs and laspy, compressed to the bytes of laz-rs")


def real(target):
    for name, address, digest, fmt, count in REAL:
        path = FOLDER / (name + ".original.laz")
        if not path.exists():
            with urllib.request.urlopen(address, timeout=120) as response:
                path.write_bytes(response.read())
        laz = path.read_bytes()
        assert hashlib.sha256(laz).hexdigest() == digest, f"{address} has changed"
        las_path = FOLDER / (name + ".las")
        convert(target, [(path, las_path)])
        las = las_path.read_bytes()
        assert (las[104], count_of(las)) == (fmt, count)
        offset, vlr, body = split(laz)
        assert points_of(las) == decompress_rs(vlr, body, count, offset), "laz-rs reads other points"
        assert points_of(las) == decompress_cpp(laz), "LASzip reads other points"
        assert as_laspy(las) == as_laspy(laz), "laspy reads something else"
        there_and_back(target, [name])
        again = split((FOLDER / (name + ".laz")).read_bytes())[2]
        same = "" if again != body else ", the compressed points of the original file"
        print(f"{name}, {target}: {count} points of format {fmt}, all the same, "
              f"{len(las)} -> {len(again)} bytes{same}")


def variable_file(program, case, extra, points, chunks):
    """A LAZ file made by LASzip, and the point data in it."""
    made = []

    def body(offset):
        made.extend(run_laszip(program, case.fmt, extra, case.version, points, offset, chunks))
        return made[1]

    # the record has the same length whatever it contains
    length = len(record(case.fmt, extra, case.version, VARIABLE))
    laz = bytearray(las_file(case.fmt, extra, points, bytes(length), body))
    vlr, packed = made
    offset = len(laz) - len(packed)
    laz[offset - length : offset] = vlr
    return bytes(laz), packed


def variable(target, program, cases=4400):
    """Files with chunks of variable size, written by LASzip."""
    pairs, expected, compared, same = [], [], 0, 0

    def add(name, laz, points):
        path = FOLDER / f"variable-{name}.laz"
        path.write_bytes(laz)
        pairs.append((path, path.with_suffix(".las")))
        expected.append(points)

    for index in range(cases):
        case = Case(index)
        if not case.chunks:
            continue
        laz, packed = variable_file(program, case, case.extra, case.points, case.chunks)
        assert decompress_cpp(laz) == case.points
        offset = len(laz) - len(packed)
        compared += 1
        if packed == compress_rs(case.vlr, case.points, case.chunks, offset):
            same += 1
        else:
            # colors that do not change but are not gray
            assert case.fmt in (7, 8, 10)
        add(index, laz, case.points)
        if index % 4 == 0:
            # an empty chunk, at the end or, where LASzip can write that, between others
            at = len(case.chunks) if case.fmt >= 6 else index // 4 % (len(case.chunks) + 1)
            chunks = case.chunks[:at] + [0] + case.chunks[at:]
            laz, _ = variable_file(program, case, case.extra, case.points, chunks)
            add(f"{index}-empty", laz, case.points)
        if case.version == 1:
            # which laz-rs does not support
            points = make_points(Random(index), case.fmt, 4, case.count, case.look)
            laz, _ = variable_file(program, case, 4, points, case.chunks)
            add(f"{index}-extra", laz, points)
    convert(target, pairs)
    for (_, las), points in zip(pairs, expected):
        assert points_of(las.read_bytes()) == points, f"{las}: other points"
    print(f"{len(pairs)} files with variable chunks of LASzip, {target}: all points right")
    print(f"  {same} of {compared} have the bytes of laz-rs, the others differ in constant colors")


def main():
    FOLDER.mkdir(parents=True, exist_ok=True)
    kind, *arguments = sys.argv[1:]
    target = arguments.pop() if arguments and arguments[-1] in (
        "native", "wasm", "wasm-gc", "js") else "native"
    globals()[kind](target, *arguments)


main()
