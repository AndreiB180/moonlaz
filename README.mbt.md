# LAZ for MoonBit

Reads and writes the compressed points of LAZ files, the usual format for LiDAR point
clouds. This is a MoonBit implementation of the format of
[LASzip](https://github.com/LASzip/LASzip), based on its Rust translation
[laz-rs](https://github.com/laz-rs/laz-rs). It is not a binding: it runs on the native,
wasm, wasm-gc and js backends without C code, and gives the same bytes on all of them.

Status: draft. Point formats 0 to 10 can be compressed and decompressed. Parallel
execution is not included, and neither is writing the header of a LAS file.

## Use

Points go in and come out as they are stored in LAS files: little-endian records
without gaps.

```mbt check
///|
test "readme" {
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
  let reader = @laz.LazReader(vlr, packed, count=3)
  assert_eq(reader.read(1), points[:20].to_owned())
  reader.seek(2)
  assert_eq(reader.read(1), points[40:].to_owned())
}
```

The package `las` finds the points in a whole file:

```moonbit nocheck
///|
let file = @las.LasFile::parse(bytes)

///|
let everything = file.points()

///|
let heights_only = file.reader(fields=[Z])
```

- `LazWriter` takes points in portions. With `chunk_size=Variable`, `finish_chunk`
  decides where chunks end.
- `LazReader` reads in portions, goes to any point with the help of the chunk table,
  and in formats 6 to 10 decodes only the fields asked for.
- Everything that can go wrong with the data is a `LazError`. Damaged files never abort
  the program. As the format has no checksums, damage can go unnoticed.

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

The reference is laz-rs 0.14.0 and, where noted, LASzip 3.5.0, both through their Python
packages `lazrs` 0.9.0 and `laszip` 0.3.0.

- `cmd/differential` and `tools/differential.py` make the same random points and
  compress them: all formats, both versions of each, five kinds of data from realistic
  scans to noise, 0 to 600 points, fixed and variable chunks. In 13200 of 13200 cases the
  compressed bytes, the laszip record, the decompressed points and a random selection of
  fields are identical, on native, wasm-gc and js.
- `cmd/conformance` needs nothing but this repository. It checks 1100 of these cases and
  110 with 20000 points against stored checksums, the six test files of laz-rs, eleven
  files written by LASzip, and the five broken files of LASzip, which must be rejected.
  All pass on native, wasm, wasm-gc and js.
- Damaged data: 13200 compressed cases were truncated or got some wrong bytes. None
  crashes or hangs. In 6692 cases both this library and laz-rs report an error, in 4076
  both return the same points. In 2430 only laz-rs fails, because it does not
  open files with a damaged chunk table (almost half of these have no points at all), and
  in 2 only this library does. There is no case in which
  both succeed with different points.
- 64 deliberate mistakes were made in the code, one at a time. The tests catch 63. The
  other one weakens a limit on memory, which changes no result.

    moon test --release
    moon run --release cmd/conformance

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
  LASzip. laz-rs codes them differently and does not understand such files.
- Chunks without points are not written, because laz-rs cannot read them.
- An entropy coder other than 0 in the laszip record is an error, as in LASzip.
- If the chunk table is damaged and the chunk size fixed, the points can still be read
  from the start.

## License

Apache-2.0. The format and the algorithms are the work of Martin Isenburg (LASzip); the
Rust translation is by Thomas Montaigu (laz-rs). See `LICENSE` and `NOTICE`.
