# LAZ for MoonBit

[中文说明](README.zh.md)

Reads and writes the compressed points of LAZ files, the usual format for LiDAR point
clouds. This is a MoonBit implementation of the format of
[LASzip](https://github.com/LASzip/LASzip), based on its Rust translation
[laz-rs](https://github.com/laz-rs/laz-rs). It is not a binding: it runs on the native,
wasm, wasm-gc and js backends without C code, and gives the same bytes on all of them.

[![CI](https://github.com/AndreiB180/moonlaz/actions/workflows/ci.yml/badge.svg)](https://github.com/AndreiB180/moonlaz/actions/workflows/ci.yml)

Point formats 0 to 10 can be compressed and decompressed, in both versions that exist of
each. Whole files can be converted between LAS and LAZ.

## Viewer

<https://andreib180.github.io/moonlaz/> opens LAS and LAZ files in the browser. This
library, compiled to JavaScript, decompresses them there; they are not uploaded. The
source is in [viewer](https://github.com/AndreiB180/moonlaz/tree/main/viewer), a module
of its own. The page starts with a small part of the first of the real files listed below;
the picture shows all of it.

![Trees on both sides of a river, colored by height. Next to them are the number of points, the point format, the extent and the classes.](https://raw.githubusercontent.com/AndreiB180/moonlaz/main/viewer/screenshot.png)

## Installation

```
moon add AndreiB180/laz
```

Then import the packages you need in `moon.pkg`:

```
import {
  "AndreiB180/laz",
  "AndreiB180/laz/las",
}
```

The library itself has no dependencies. It was developed with version 1.0.0-rc3 of the
MoonBit compiler, which the continuous integration also uses.

## Whole files

The package `las` finds the points in a file. `bytes` is the whole file, LAS or LAZ:

```mbt check
///|
fn shortest_example(bytes : Bytes) -> Bytes raise {
  let file = @las.LasFile::parse(bytes)
  println("\{file.count} points of format \{file.format}")
  // the point records, decompressed if necessary
  let points = file.points()
  println("\{points.length()} bytes")
  // the same file, compressed; to_las does the opposite
  file.to_laz()
}

///|
test "whole file" {
  // the smallest possible LAS file: a header and no points
  let header = Array::make(227, b'\x00')
  for i, byte in b"LASF" {
    header[i] = byte
  }
  header[25] = 2 // version 1.2
  header[94] = 227 // size of the header
  header[96] = 227 // position of the points
  header[105] = 20 // size of a point
  let las = Bytes::from_array(header)
  let laz = shortest_example(las)
  assert_eq(@las.LasFile::parse(laz).to_las(), las)
}
```

`to_laz` and `to_las` take over the header, all records and whatever else the file
contains, and adapt the positions in the header. Going to LAZ and back gives the
original file, byte for byte.

## Points

Without the package `las`, points go in and come out as they are stored in LAS files:
little-endian records without gaps.

```mbt check
///|
test "write and read" {
  // three points of format 0: x, y, z and eight bytes of other fields
  let points = b"\x01\x00\x00\x00\x05\x00\x00\x00\x09\x00\x00\x00\x40\x00\x09\x02\x00\x00\x01\x00" +
    b"\x02\x00\x00\x00\x05\x00\x00\x00\x09\x00\x00\x00\x41\x00\x09\x02\x00\x00\x01\x00" +
    b"\x03\x00\x00\x00\x06\x00\x00\x00\x08\x00\x00\x00\x3f\x00\x09\x02\x00\x00\x01\x00"
  let vlr = @laz.LazVlr::for_format(0)
  // belongs into the header of the file, as a variable length record
  let record = vlr.to_bytes()
  let packed = @laz.compress(vlr, points)

  // later, from the file
  let vlr = @laz.LazVlr::parse(record)
  assert_eq(@laz.decompress(vlr, packed, count=3), points)
}
```

### Any point, and some of the fields

`LazReader` reads in portions and goes to any point with the help of the chunk table. In
formats 6 to 10 it can leave out fields, which saves the time to decode them. The
others then have the value of the first point of their chunk. `LasFile::reader` returns
a `LazReader` for a file and takes the same argument.

```mbt check
///|
test "some fields from some points" {
  // 1000 points of format 6; x, y, z and the intensity count up
  let points = Bytes::makei(30 * 1000, i => {
    let point = i / 30
    match i % 30 {
      0 | 4 | 8 | 12 => point.to_byte()
      1 | 5 | 9 | 13 => (point >> 8).to_byte()
      _ => 0
    }
  })
  let vlr = @laz.LazVlr::for_format(6, chunk_size=Fixed(100))
  let packed = @laz.compress(vlr, points)
  let reader = @laz.LazReader(vlr, packed, count=1000, fields=[Z])
  // decodes one chunk, not the seven before it
  reader.seek(750)
  let point = reader.read(1)
  assert_eq(point[:12], points[30 * 750:30 * 750 + 12])
  // the intensity is that of point 700, where the chunk starts
  assert_eq(point[12:14], points[30 * 700 + 12:30 * 700 + 14])
}
```

`LazWriter` takes points in portions. With `chunk_size=Variable`, `finish_chunk` decides
where chunks end.

Everything that can go wrong with the data is a `LazError` or a `LasError`. Damaged files
never abort the program. As the format has no checksums, damage can go unnoticed.

## Examples

The directory `examples` is a module of its own, so that its dependencies do not become
those of the library. Run these at the top of the repository, after one `moon update`:

- `moon run examples/info [file]` prints the number of points of a LAS or LAZ file, their
  extent, and how many belong to each class:

  ```
  examples/data/grand-teton.laz: LAS 1.4, compressed
  6416 points of format 6 with 30 bytes
  x from 509992.1 to 509999.99
  y from 4872673.31 to 4872782.26
  z from 2679.89 to 2688.99
  class 1 (unclassified): 529
  class 2 (ground): 5887
  ```

- `moon run examples/convert <from> <to>` compresses a LAS file or decompresses a LAZ
  file. The continuous integration reads its results with LASzip, laz-rs and laspy.
- `moon run examples/ground [LAZ file] [result]` uses
  [`wrMamba/moonlas`](https://mooncakes.io/docs/wrMamba/moonlas), which analyses and
  edits LAS files but does not read LAZ. Two calls close the gap:

  ```
  let document = @moonlas.decode(@las.LasFile::parse(data).to_las())
  let laz = @las.LasFile::parse(@moonlas.encode(document)).to_laz()
  ```

  The program picks the points on the ground and writes them to a new LAZ file.

## Design

- **One description for both directions.** The encoder and the decoder implement the
  same trait `Coder`. Each of its operations takes the value to be coded and returns the
  value that was coded; the decoder ignores the argument. A field is one function,
  `last = codec.code(last, now)`, which both compresses and decompresses. The originals
  have two for every field and version, which have to be kept in step by hand.
- **Fields know nothing of layers and channels.** `ChannelField` handles the four
  scanner channels of formats 6 to 10 for color, infrared, wave packets and extra bytes
  alike, including the oversight of version 3 that became part of the format.
- **Faults are sticky.** A decoder that runs out of data notes that and goes on with
  zeros. One check per point is enough, and the coder needs no error handling.
- **A `Layout` is checked when it is made.** Items that do not go together, or versions
  that do not exist, cannot reach the codecs. A reader knows the number of points, so
  that it never returns more than there are.

| Package | Contents |
| --- | --- |
| `laz` | laszip record, reader, writer, chunk table |
| `laz/las` | finds the points in LAS and LAZ files |
| `laz/fields` | codecs of the fields, chunks |
| `laz/coder` | arithmetic coder, adaptive models, integer codec |
| `laz/conformance` | test points, known outcomes, files of the originals |

## Conformance

The reference is laz-rs 0.14.0 and, where noted, LASzip, through their Python packages
`lazrs` 0.9.0 and `laszip` 0.3.0. The continuous integration repeats everything in this
section except for the deliberate mistakes.

- **Random points.** All formats, both versions of each, five kinds of data from realistic
  scans to noise, 0 to 600 points, fixed and variable chunks. In 13200 of 13200 cases the
  compressed bytes, the laszip record, the decompressed points and a random selection of
  fields are those of laz-rs, on all four backends.
- **Known outcomes.** `cmd/conformance` needs nothing but this repository. It checks 1100
  of these cases and 110 with 20000 points against stored checksums, the six test files of
  laz-rs, eleven files written by LASzip, and the five broken files of LASzip, which must
  be rejected.
- **Real files.** Decompressed, the points are those of laz-rs and LASzip. Compressed
  again, the bytes are those of laz-rs.

  | File | Points | Written by |
  | --- | --- | --- |
  | Terrain in Grand Teton National Park, format 6 | 1711112 | LAStools |
  | `lone-star.copc.laz`, format 6, chunks of variable size | 518862 | a COPC writer |
  | `las_with_several_extra_byte_bloc.laz`, format 8, extra bytes | 697721 | TerraScan |

  For the first and the last one, the compressed points are also those of the original
  file, byte for byte.
- **Conversion.** 66 files of all point formats with records before and after the points,
  and the real files, are the same again after LAS to LAZ to LAS. LASzip, laz-rs and
  laspy, the latter with both of them, read the LAZ files correctly.
- **Variable chunks.** 1430 files with chunks of variable size were written with the C++
  code of LASzip, some with empty chunks or in the obsolete version 1. All are read
  correctly.
- **Damaged data.** 13200 compressed cases were truncated or got some wrong bytes. None
  crashes or hangs. In 6692 cases both this library and laz-rs report an error, in 4076
  both return the same points. In 2430 only laz-rs fails, because it does not open files
  with a damaged chunk table (almost half of these have no points at all), and in 2 only
  this library does. There is no case in which both succeed with different points.
- **Deliberate mistakes.** 81 were made in the code, one at a time. The tests catch 80. The
  other one weakens a limit on memory, which changes no result.

### Running the checks

These need only MoonBit:

    moon test --release
    moon run --release cmd/conformance

The others need Python 3.13 and the originals. Run them at the top of the repository:

    pip install lazrs==0.9.0 laszip==0.3.0 laspy==2.7.0 numpy==2.5.5
    mkdir -p _build

    # random points, then damaged ones
    python tools/differential.py 13200 > _build/rs.txt
    moon run --release cmd/differential 13200 > _build/mbt.txt
    cmp _build/rs.txt _build/mbt.txt
    python tools/differential.py 13200 damaged > _build/rs.txt
    moon run --release cmd/differential 13200 damaged > _build/mbt.txt
    python tools/compare_damaged.py _build/rs.txt _build/mbt.txt

    # conversion; the second one downloads 13 MB
    python tools/check_files.py synthetic
    python tools/check_files.py real

    # with the C++ code of LASzip; tools/laszip_chunks.cpp tells how to compile it
    python tools/check_files.py variable _build/laszip_chunks
    moon run --release cmd/special | python tools/check_special.py _build/laszip_chunks

`--target wasm-gc` and so on after `moon run`, or the name of the backend as the last
argument of `check_files.py`, chooses another backend.

### Speed

One chunk of 50000 points of format 7 (1.8 MB) takes this many milliseconds, on one core
of an Apple M6. laz-rs was called from Python.

| | laz-rs | native | wasm-gc | js |
| --- | --- | --- | --- | --- |
| compress | 7 | 9 | 12 | 24 |
| decompress | 12 | 14 | 17 | 29 |

## How this port was made

The first version was written in one evening with AI coding tools. Nothing here is
trusted because it was reviewed; it is trusted because the comparisons with both
originals agree. [docs/porting-notes.zh.md](docs/porting-notes.zh.md) (Chinese) records
what those checks caught and what they did not.

## Limitations

- A file is read into memory as a whole, and results are, too. Neither can have more than
  2 GB.
- Everything runs in one thread. laz-rs can also work in parallel.
- There is no editing of headers or points; this is the task of libraries like moonlas.
- [COPC](https://copc.io) files are read like other LAZ files. Converting one keeps its
  records, but the index in them is no longer right, so the result is not a COPC file.
- LAS 1.4 points that LASzip has hidden in older point formats ("compatibility mode")
  are returned in the older format.

## Differences from the originals

laz-rs and LASzip themselves do not always write the same bytes. This library writes
those of laz-rs, except where they lose information or LASzip cannot read them.
`cmd/special` and `tools/check_special.py` show that LASzip reads what this library
writes in the first two cases below and in the fourth.

- In formats 6 to 10, laz-rs and LASzip do not notice when 0.0 becomes -0.0 in the GPS
  time, and laz-rs does not in wave packets either. If nothing else changes in that
  field, the sign is lost. Here it is kept.
- Both originals take a wave packet for adjacent to the last one if the difference of
  their offsets equals the size modulo 2^32. For sizes from 2^31 on, the offset can come
  back wrong. Here it is right.
- laz-rs marks wave packets of formats 4 and 5 with a version that LASzip rejects. Here
  they get version 1.
- Extra bytes in version 1, an obsolete scheme of formats 0 to 5, are coded as in
  LASzip, to the same bytes. laz-rs codes them differently and does not understand such
  files.
- Chunks without points are not written, because neither of the originals can read them
  in all cases. They are skipped when reading.
- An entropy coder other than 0 in the laszip record is an error, as in LASzip.
- If the chunk table is damaged and the chunk size fixed, the points can still be read
  from the start.

## Test data

- `examples/data/grand-teton.laz` and the first of the real files are unchanged tiles
  (`12WTP090720` and `12WTP270840`) of the lidar project WY_GrandTetonNP_D22. Map services
  and data available from U.S. Geological Survey, National Geospatial Program. They are
  in the [public domain](https://www.usgs.gov/faqs/what-are-terms-uselicensing-map-services-and-data-national-map).
  `viewer/data/grand-teton-river.laz` has the points of the second one from 230 by 200
  metres, without those classified as noise, compressed by this library.
- The other two real files are test data of [PDAL](https://github.com/PDAL/PDAL),
  copyright Hobu, Inc., under the BSD license. They are downloaded for the tests and not
  part of this repository.
- `conformance/fixtures.mbt` contains test files of laz-rs and LASzip, see `NOTICE`.

## License

Apache-2.0. The format and the algorithms are the work of Martin Isenburg (LASzip); the
Rust translation is by Thomas Montaigu (laz-rs). See `LICENSE` and `NOTICE`.
