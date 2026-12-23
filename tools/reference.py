"""Access to the two reference implementations through their Python bindings:
laz-rs (package lazrs) and LASzip (package laszip)."""

import io
import struct
import subprocess

import laszip
import lazrs

from points import SIZES

VARIABLE = 0xFFFFFFFF

# item types of the laszip record: (type, size)
POINT10, GPSTIME11, RGB12, WAVE13 = (6, 20), (7, 8), (8, 6), (9, 29)
POINT14, RGB14, RGBNIR14, WAVE14 = (10, 30), (11, 6), (12, 8), (13, 29)
ITEMS = [
    [POINT10],
    [POINT10, GPSTIME11],
    [POINT10, RGB12],
    [POINT10, GPSTIME11, RGB12],
    [POINT10, GPSTIME11, WAVE13],
    [POINT10, GPSTIME11, RGB12, WAVE13],
    [POINT14],
    [POINT14, RGB14],
    [POINT14, RGBNIR14],
    [POINT14, WAVE14],
    [POINT14, RGBNIR14, WAVE14],
]


def record(fmt, extra, version, chunk_size, wave_version=1):
    """The payload of the laszip record that describes the compression."""
    items = list(ITEMS[fmt])
    if extra:
        items.append((0 if fmt < 6 else 14, extra))
    out = struct.pack(
        "<HHBBHIIqqH",
        2 if fmt < 6 else 3, 0, 2, 2, 0, 0, chunk_size, -1, -1, len(items),
    )
    for kind, size in items:
        out += struct.pack("<HHH", kind, size, wave_version if kind == 9 else version)
    return out


def las_file(fmt, extra, points, vlr=None, body=None):
    """A LAS file, or a LAZ file if `vlr` and the compressed `body` are given.
    `body` may be a function of the offset at which it will be stored."""
    size = SIZES[fmt] + extra
    n = len(points) // size
    minor, header = (2, 227) if fmt < 4 else (3, 235) if fmt < 6 else (4, 375)
    records = b""
    if vlr is not None:
        records = struct.pack(
            "<H16sHH32s", 0, b"laszip encoded", 22204, len(vlr), b"https://laszip.org"
        ) + vlr
    offset = header + len(records)
    h = bytearray(header)
    h[0:4] = b"LASF"
    h[24], h[25] = 1, minor
    h[58:69] = b"test points"
    legacy = n if fmt < 6 else 0
    struct.pack_into(
        "<HIIBHI", h, 94, header, offset, 1 if vlr else 0,
        fmt | (128 if vlr else 0), size, legacy,
    )
    struct.pack_into("<6d", h, 131, 0.01, 0.01, 0.01, 0, 0, 0)
    if fmt >= 6:
        struct.pack_into("<Q", h, 247, n)
    if callable(body):
        body = body(offset)
    return bytes(h) + records + (points if vlr is None else body)


def compress_rs(vlr, points, chunks=None, base=0):
    """Compressed points as they appear in a file from offset `base` on. For
    variable-size chunks, `chunks` lists the number of points of each."""
    out = io.BytesIO(b"\0" * base)
    out.seek(base)
    v = lazrs.LazVlr(vlr)
    c = lazrs.LasZipCompressor(out, v)
    if chunks is None:
        c.compress_many(points)
    else:
        at = 0
        for n in chunks:
            c.compress_many(points[at : at + n * v.item_size()])
            c.finish_current_chunk()
            at += n * v.item_size()
        assert at == len(points)
    c.done()
    return out.getvalue()[base:]


def decompress_rs(vlr, data, n, base=0, selection=None):
    src = io.BytesIO(b"\0" * base + data)
    src.seek(base)
    args = () if selection is None else (lazrs.DecompressionSelection(selection),)
    d = lazrs.LasZipDecompressor(src, vlr, *args)
    out = bytearray(n * d.vlr().item_size())
    d.decompress_many(out)
    return bytes(out)


def compress_cpp(fmt, extra, points):
    """A whole LAZ file written by LASzip with its default settings."""
    las = las_file(fmt, extra, b"")
    out = io.BytesIO()
    z = laszip.LasZipper(out, las)
    z.compress(points)
    z.done()
    return out.getvalue()


def decompress_cpp(laz):
    fmt, size = laz[104] & 63, struct.unpack_from("<H", laz, 105)[0]
    n = struct.unpack_from("<Q", laz, 247)[0] if fmt >= 6 else struct.unpack_from("<I", laz, 107)[0]
    u = laszip.LasUnZipper(io.BytesIO(laz))
    out = bytearray(n * size)
    u.decompress_into(out)
    return bytes(out)


def split(laz):
    """(offset of the point data, laszip record, point data)"""
    header, offset, count = struct.unpack_from("<HII", laz, 94)
    at = header
    for _ in range(count):
        user, rid, length = struct.unpack_from("<16sHH", laz, at + 2)
        if rid == 22204:
            vlr = laz[at + 54 : at + 54 + length]
        at += 54 + length
    return offset, vlr, laz[offset:]


def run_laszip(program, fmt, extra, version, points, base=0, chunks=()):
    """The laszip record and the compressed points, made by tools/laszip_chunks.cpp."""
    arguments = [fmt, SIZES[fmt] + extra, version, base, *chunks]
    out = subprocess.run(
        [program, *map(str, arguments)], input=points, stdout=subprocess.PIPE, check=True
    ).stdout
    end = 4 + struct.unpack_from("<I", out)[0]
    return out[4:end], out[end:]
