///|
fn put(to : Array[Byte], at : Int32, value : Int32, bytes : Int32) -> Unit {
  for i in 0..<bytes {
    to[at + i] = (value >> (8 * i)).to_byte()
  }
}

///|
/// Three points of format 1, not compressed.
let points : Bytes = Bytes::makei(28 * 3, i => (i * i).to_byte())

///|
/// A file of version 1.4 with an unrelated record and, if `compressed`, the laszip
/// record.
fn file(compressed~ : Bool) -> Array[Byte] raise {
  let out = Array::make(375, b'\x00')
  for i, byte in b"LASF" {
    out[i] = byte
  }
  out[24] = 1
  out[25] = 4
  let vlr = @laz.LazVlr::for_format(1)
  let records = [("other", 22204, b"abc")]
  if compressed {
    records.push((@laz.VLR_USER_ID, @laz.VLR_RECORD_ID, vlr.to_bytes()))
  }
  for record in records {
    let (user, id, contents) = record
    let at = out.length()
    out.append(Array::make(54, b'\x00'))
    for i in 0..<user.length() {
      out[at + 2 + i] = user[i].to_int().to_byte()
    }
    put(out, at + 18, id, 2)
    put(out, at + 20, contents.length(), 2)
    out.append(contents.to_array())
  }
  let offset = out.length()
  put(out, 94, 375, 2)
  put(out, 96, offset, 4)
  put(out, 100, records.length(), 4)
  out[104] = if compressed { 0x81 } else { 1 }
  put(out, 105, 28, 2)
  // the 64-bit number of points is left at 0
  put(out, 107, 3, 4)
  let body = if compressed {
    @laz.compress(vlr, points, offset=offset.to_int64())
  } else {
    points
  }
  out.append(body.to_array())
  out
}

///|
fn parse(file : Array[Byte]) -> @las.LasFile raise @las.LasError {
  @las.LasFile::parse(Bytes::from_array(file))
}

///|
test "plain and compressed files" {
  for compressed in [false, true] {
    let found = parse(file(compressed~))
    assert_eq(found.format, 1)
    assert_eq(found.record_size, 28)
    assert_eq(found.count, 3)
    assert_eq(found.points(), points)
    assert_eq(found.reader() is Some(_), compressed)
  }
  // the 64-bit number wins if it is given
  let longer = file(compressed=false)
  put(longer, 247, 2, 4)
  assert_eq(parse(longer).points(), points[:56].to_owned())
  // some programs set another bit of the point format
  let marked = file(compressed=true)
  marked[104] = 0xc1
  assert_eq(parse(marked).format, 1)
  assert_eq(parse(marked).points(), points)
}

///|
test "files that cannot be read" {
  fn error(edit : (Array[Byte]) -> Unit) -> @las.LasError? raise {
    let file = file(compressed=true)
    edit(file)
    try {
      parse(file).points() |> ignore
      None
    } catch {
      error => Some(error)
    }
  }

  let errors = [
    error(file => file[0] = b'l'),
    error(file => file.truncate(300)),
    // the offset of the points
    error(file => file[99] = 1),
    // the name of the laszip record
    error(file => file[375 + 57 + 2] = b'L'),
    error(file => file[105] = 29),
    error(file => file.truncate(375 + 57 + 54 + 46 + 30)),
    // the number of points
    error(file => file[110] = 0x7f),
  ]
  debug_inspect(
    errors,
    content=(
      #|[
      #|  Some(NotLas),
      #|  Some(TruncatedFile),
      #|  Some(TruncatedFile),
      #|  Some(MissingLaszipRecord),
      #|  Some(RecordSizeMismatch(header=29, laszip=28)),
      #|  Some(Compression(Truncated(point=0))),
      #|  Some(Compression(TooLarge)),
      #|]
    ),
  )
  let plain = file(compressed=false)
  plain.truncate(plain.length() - 1)
  let result = Ok(parse(plain).points()) catch { error => Err(error) }
  assert_true(result is Err(TruncatedFile))
}
