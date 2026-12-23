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

///|
/// A file of version 1.4 with an unknown gap before the points and an extended
/// record after them, to which two positions in the header point.
fn file_with_everything() -> Array[Byte] raise {
  let file = file(compressed=false)
  let points = file.length() - 28 * 3
  let out = file[:points].to_owned()
  out.append([1, 2, 3])
  put(out, 96, points + 3, 4)
  out.append(file[points:].to_owned())
  for field in [227, 235] {
    put(out, field, out.length(), 4)
  }
  put(out, 243, 1, 4)
  out.append(Array::makei(60 + 5, i => if i == 20 { b'\x05' } else { b'\x09' }))
  out
}

///|
test "conversion changes nothing but the points" {
  let las = Bytes::from_array(file_with_everything())
  for chunk_size in ([Fixed(2), Fixed(50000), Variable] : Array[@laz.ChunkSize]) {
    let laz = @las.LasFile::parse(las).to_laz(chunk_size~)
    let file = @las.LasFile::parse(laz)
    assert_eq(file.points(), points)
    // three bytes before the points, and the extended record at the new place
    assert_eq(laz[file.offset - 3:file.offset], b"\x01\x02\x03"[:])
    let tail = laz.length() - 65
    for field in [227, 235] {
      assert_eq(laz.unsafe_read_uint32_le(field), tail.reinterpret_as_uint())
    }
    assert_eq(laz[tail:], las[las.length() - 65:])
    assert_eq(file.to_las(), las)
    // converting to what it already is
    assert_eq(file.to_laz(chunk_size~), laz)
  }
  assert_eq(@las.LasFile::parse(las).to_las(), las)
}

///|
test "a lost chunk table" {
  let las = Bytes::from_array(file_with_everything())
  let laz = @las.LasFile::parse(las).to_laz().to_array()
  let offset = parse(laz).offset
  for i in 0..<8 {
    laz[offset + i] = b'\xff'
  }
  // the header still tells where the extended record is
  assert_eq(parse(laz).to_las(), las)
}

///|
test "damaged files do not crash a conversion" {
  let las = file_with_everything()
  let laz = @las.LasFile::parse(Bytes::from_array(las)).to_laz().to_array()
  let mut converted = 0
  for file in [las, laz] {
    let tries : Array[Array[Byte]] = []
    for at in 0..<file.length() {
      tries.push(file[:at].to_owned())
      for value in ([0, 1, 0x7f, 0x80, 0xff] : Array[Byte]) {
        let changed = file.copy()
        changed[at] = value
        tries.push(changed)
      }
    }
    for damaged in tries {
      let file = parse(damaged) catch { _ => continue }
      try {
        let _ = file.to_las()
        let _ = file.to_laz()
        converted += 1
      } catch {
        _ => ()
      }
    }
  }
  assert_true(converted > 1000)
}

///|
test "formats that cannot be compressed" {
  let las = file(compressed=false)
  las[104] = 11
  let result = Ok(parse(las).to_laz()) catch { error => Err(error) }
  assert_true(result is Err(Compression(UnsupportedFormat(11))))
  // less than the fields of the format need
  las[104] = 3
  let result = Ok(parse(las).to_laz()) catch { error => Err(error) }
  assert_true(result is Err(Compression(InvalidRecordSize(_))))
}

///|
test "messages" {
  let errors : Array[@las.LasError] = [
    NotLas,
    TruncatedFile,
    MissingLaszipRecord,
    RecordSizeMismatch(header=20, laszip=28),
    Compression(TooLarge),
  ]
  inspect(
    errors.map(error => "\{error}").join("\n"),
    content=(
      #|this is not a LAS file
      #|the file ends too early
      #|the laszip record is missing
      #|points have 20 bytes in the header but 28 in the laszip record
      #|the points do not fit into one array
    ),
  )
}
