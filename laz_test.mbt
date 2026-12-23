///|
/// Points of format 0 with increasing x.
fn line(count : Int32) -> Bytes {
  Bytes::makei(20 * count, i => {
    if i % 20 < 4 {
      ((i / 20) >> (8 * (i % 20))).to_byte()
    } else {
      b'\x07'
    }
  })
}

///|
fn message(action : () -> Unit raise @laz.LazError) -> String {
  try {
    action()
    "no error"
  } catch {
    error => "\{error}"
  }
}

///|
test "points can be written and read in portions" {
  let vlr = @laz.LazVlr::for_format(0, chunk_size=Fixed(10))
  let points = line(25)
  let writer = @laz.LazWriter(vlr)
  writer.write(points[:20 * 3])
  writer.write(points[20 * 3:20 * 3])
  writer.write(points[20 * 3:])
  let packed = writer.finish()
  assert_eq(packed, @laz.compress(vlr, points))
  let reader = @laz.LazReader(vlr, packed, count=25)
  let found = []
  while reader.remaining() > 0 {
    found.push(reader.read(7))
  }
  debug_inspect(found.map(part => part.length() / 20), content="[7, 7, 7, 4]")
  assert_eq(found.fold(init=b"", (all, part) => all + part), points)
  assert_eq(reader.read(7), b"")
}

///|
test "chunks of variable size" {
  let vlr = @laz.LazVlr::for_format(0, chunk_size=Variable)
  let writer = @laz.LazWriter(vlr)
  let points = line(6)
  writer.finish_chunk()
  writer.write(points[:20])
  writer.finish_chunk()
  writer.finish_chunk()
  writer.write(points[20:])
  let reader = @laz.LazReader(vlr, writer.finish(), count=6)
  let sizes = reader.chunk_table().unwrap().map(entry => entry.points)
  debug_inspect(sizes, content="[1, 5]")
  assert_eq(reader.read(100), points)
}

///|
test "the end is known" {
  let vlr = @laz.LazVlr::for_format(0, chunk_size=Fixed(4))
  let packed = @laz.compress(vlr, line(6))
  let reader = @laz.LazReader(vlr, packed, count=6)
  reader.seek(6)
  assert_eq(reader.read(1), b"")
  reader.seek(5)
  assert_eq(reader.read(9), line(6)[100:].to_owned())
  inspect(message(() => reader.seek(7)), content="there is no point 7")
  inspect(message(() => reader.seek(-1)), content="there is no point -1")
  // a header that promises too much
  inspect(
    message(() => @laz.decompress(vlr, packed, count=107374183) |> ignore),
    content="the points do not fit into one array",
  )
  inspect(
    message(() => @laz.decompress(vlr, packed, count=2000000000) |> ignore),
    content="the points do not fit into one array",
  )
  inspect(
    message(() => @laz.decompress(vlr, packed, count=100000000) |> ignore),
    content=(
      #|the compressed data ends at point 7
    ),
  )
}

///|
test "a reader recovers from errors by seeking" {
  let vlr = @laz.LazVlr::for_format(6, chunk_size=Fixed(5))
  let points = Bytes::makei(30 * 10, i => (i * i / 7).to_byte())
  let packed = @laz.compress(vlr, points).to_array()
  // the size of the first layer
  packed[8 + 30 + 4 + 3] = b'\xff'
  let reader = @laz.LazReader(vlr, Bytes::from_array(packed), count=10)
  let expected = "the compressed data ends at point 0"
  inspect(message(() => reader.read(1) |> ignore), content=expected)
  inspect(message(() => reader.read(1) |> ignore), content=expected)
  reader.seek(5)
  assert_eq(reader.read(5), points[150:].to_owned())
}

///|
/// Chunks of formats 6 to 10 say how many points they have.
test "a chunk with fewer points than expected" {
  let vlr = @laz.LazVlr::for_format(6, chunk_size=Fixed(5))
  let packed = @laz.compress(vlr, Bytes::make(30 * 10, 0)).to_array()
  assert_eq(packed[8 + 30], b'\x05')
  packed[8 + 30] = b'\x03'
  let reader = @laz.LazReader(vlr, Bytes::from_array(packed), count=10)
  assert_eq(reader.read(3).length(), 90)
  // the position is right, but the second chunk provides only five more points
  assert_eq(reader.read(5).length(), 150)
  inspect(
    message(() => reader.read(1) |> ignore),
    content="the compressed data ends at point 8",
  )
}

///|
test "fields that are not selected" {
  let vlr = @laz.LazVlr::for_format(6, extra_bytes=1)
  let points = Bytes::makei(
    31 * 9,
    // z and the extra byte count points; the scanner channel stays at 0
    i => if (i % 31) is (8 | 30) { (i / 31).to_byte() } else { b'\x01' },
  )
  let packed = @laz.compress(vlr, points)
  let part = @laz.decompress(vlr, packed, count=9, fields=[ExtraBytes])
  debug_inspect(
    Array::makei(9, i => (part[31 * i + 8].to_int(), part[31 * i + 30].to_int())),
    content=(
      #|[
      #|  (0, 0),
      #|  (0, 1),
      #|  (0, 2),
      #|  (0, 3),
      #|  (0, 4),
      #|  (0, 5),
      #|  (0, 6),
      #|  (0, 7),
      #|  (0, 8),
      #|]
    ),
  )
}

///|
test "a missing chunk table" {
  let points = line(9)
  let fixed = @laz.LazVlr::for_format(0, chunk_size=Fixed(4))
  let packed = @laz.compress(fixed, points)
  let at = packed[0].to_int() | (packed[1].to_int() << 8)
  let reader = @laz.LazReader(fixed, packed[:at], count=9)
  assert_true(reader.chunk_table() is None)
  // the chunk size is enough to read everything from the start
  assert_eq(reader.read(9), points)
  let missing = "the chunk table is missing or damaged"
  inspect(message(() => reader.seek(0)), content=missing)
  let variable = @laz.LazVlr::for_format(0, chunk_size=Variable)
  inspect(
    message(() => @laz.decompress(variable, packed[:at], count=9) |> ignore),
    content=missing,
  )
}

///|
/// Programs that write to a pipe cannot go back to the start.
test "the position of the chunk table at the end" {
  let vlr = @laz.LazVlr::for_format(0, chunk_size=Fixed(4))
  let points = line(9)
  let packed = @laz.compress(vlr, points).to_array()
  let position = packed[:8].to_owned()
  packed.append(position)
  for i in 0..<8 {
    packed[i] = b'\xff'
  }
  let reader = @laz.LazReader(vlr, Bytes::from_array(packed), count=9)
  reader.seek(7)
  assert_eq(reader.read(2), points[140:].to_owned())
}

///|
/// Any position that is not behind the start means that it is given at the end.
test "a position of the chunk table before the points" {
  let vlr = @laz.LazVlr::for_format(0, chunk_size=Fixed(4))
  let points = line(9)
  for position in 0..<17 {
    let file = Array::make(16, b'\xff')
    file.append(@laz.compress(vlr, points, offset=16).to_array())
    file.append(file[16:24].to_owned())
    for i in 0..<8 {
      file[16 + i] = if i == 0 { position.to_byte() } else { 0 }
    }
    let file = Bytes::from_array(file)
    let reader = @laz.LazReader(vlr, file, count=9, offset=16)
    reader.seek(7)
    assert_eq(reader.read(2), points[140:].to_owned())
  }
}

///|
test "wrong use" {
  let vlr = @laz.LazVlr::for_format(0)
  let writer = @laz.LazWriter(vlr)
  let messages = [
    message(() => writer.write(b"abc")),
    message(() => writer.finish_chunk()),
    message(() => {
      writer.finish() |> ignore
      writer.finish() |> ignore
    }),
    message(() => writer.write(b"")),
    message(() => @laz.LazVlr::for_format(11) |> ignore),
    message(() => @laz.LazVlr::for_format(3, version=3) |> ignore),
    message(() => @laz.LazVlr::for_format(6, version=2) |> ignore),
    message(() => @laz.LazVlr::for_format(0, extra_bytes=-1) |> ignore),
    message(() => @laz.LazVlr::for_format(0, extra_bytes=65516) |> ignore),
    message(() => @laz.LazVlr::for_format(0, chunk_size=Fixed(0)) |> ignore),
    message(() => @laz.LazVlr::parse(b"") |> ignore),
  ]
  inspect(
    messages.join("\n"),
    content=(
      #|3 bytes are not a whole number of records of 20 bytes
      #|a chunk of fixed size cannot be ended by hand
      #|the writer is already finished
      #|the writer is already finished
      #|there is no point format 11
      #|point format 3 cannot be compressed with version 3
      #|point format 6 cannot be compressed with version 2
      #|point records cannot have 19 bytes
      #|point records cannot have 65536 bytes
      #|chunks cannot have 0 points
      #|the laszip record ends too early
    ),
  )
}

///|
test "the laszip record" {
  let vlr = @laz.LazVlr::for_format(5, extra_bytes=2, chunk_size=Variable)
  let back = @laz.LazVlr::parse(vlr.to_bytes())
  assert_eq(back.record_size(), 65)
  assert_true(
    back.compressor is PointwiseChunked && back.chunk_size is Variable,
  )
  debug_inspect(
    back.items().map(item => (item.kind, item.version)),
    content=(
      #|[
      #|  (Point10, 2),
      #|  (GpsTime, 2),
      #|  (Rgb12, 2),
      #|  (WavePacket13, 1),
      #|  (Byte(2), 2),
      #|]
    ),
  )
  // every prefix is too short, and nothing else crashes either
  let bytes = vlr.to_bytes()
  for length in 0..<bytes.length() {
    inspect(
      message(() => @laz.LazVlr::parse(bytes[:length]) |> ignore),
      content="the laszip record ends too early",
    )
  }
  for at in 0..<bytes.length() {
    for value in 0..<256 {
      let changed = bytes.to_array()
      changed[at] = value.to_byte()
      let vlr = @laz.LazVlr::parse(Bytes::from_array(changed)) catch {
        _ => continue
      }
      try @laz.decompress(vlr, bytes, count=3) |> ignore catch {
        _ => ()
      }
    }
  }
}

///|
/// More points than the usual chunk size, and more than one chunk in one call.
test "large files" {
  for format in [0, 6] {
    let vlr = @laz.LazVlr::for_format(format)
    let size = vlr.record_size()
    let points = Bytes::makei(size * 120000, i => {
      // slowly changing bytes, but no scanner channels
      if (i % size) is (0 | 4 | 12) {
        (i / 977).to_byte()
      } else {
        b'\x01'
      }
    })
    let packed = @laz.compress(vlr, points)
    let reader = @laz.LazReader(vlr, packed, count=120000)
    assert_eq(reader.chunk_table().unwrap().length(), 3)
    assert_true(reader.read(120000) == points)
    reader.seek(110000)
    assert_true(reader.read(5)[:] == points[size * 110000:size * 110005])
  }
}

///|
test "where the points end" {
  let vlr = @laz.LazVlr::for_format(0)
  let packed = @laz.compress(vlr, line(3))
  let data = packed + b"something else"
  let reader = @laz.LazReader(vlr, data, count=3)
  assert_eq(reader.end(), Some(packed.length()))
  // without a chunk table nobody knows
  let reader = @laz.LazReader(vlr, data[:packed.length() - 1], count=3)
  assert_eq(reader.end(), None)
  // the obsolete kind of file has none
  let record = vlr.to_bytes().to_array()
  record[0] = 1
  let vlr = @laz.LazVlr::parse(Bytes::from_array(record))
  assert_eq(@laz.LazReader(vlr, data, count=0, offset=2).end(), Some(2))
  assert_eq(@laz.LazReader(vlr, data, count=3).end(), None)
}
