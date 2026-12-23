///|
/// Position of the 64-bit field with the start of the waveform data, since
/// version 1.3.
const WAVEFORM_START : Int32 = 227

///|
/// Size of the header of version 1.3.
const HEADER_13 : Int32 = 235

///|
/// Position of the 64-bit field with the start of the extended variable length
/// records, since version 1.4.
const EXTENDED_START : Int32 = 235

///|
/// The same file without compression.
///
/// The header and all records are taken over, except for the laszip record, which
/// has no use there. So is whatever follows the points, like extended records.
/// Positions in the header are adapted.
///
/// If a compressed file has lost its chunk table, only the header tells where the
/// points end. Then bytes between the points and the extended records are left out.
pub fn LasFile::to_las(self : LasFile) -> Bytes raise LasError {
  let points = self.points()
  self.with_points(None, points, self.after_points())
}

///|
/// The same file with compressed points. See `LazVlr::for_format` for `chunk_size`.
///
/// Like `to_las`, this changes nothing else but adds the laszip record as the last
/// one. A file that is already compressed is compressed again.
pub fn LasFile::to_laz(
  self : LasFile,
  chunk_size? : @laz.ChunkSize,
) -> Bytes raise LasError {
  let points = self.points()
  let vlr = try {
    let plain = @laz.LazVlr::for_format(self.format)
    @laz.LazVlr::for_format(
      self.format,
      extra_bytes=self.record_size - plain.record_size(),
      chunk_size?,
    )
  } catch {
    error => raise Compression(error)
  }
  let record = laszip_record(vlr)
  let offset = self.records_end(self.kept_records()) +
    record.length() +
    self.gap().length()
  let packed = @laz.compress(vlr, points, offset=offset.to_int64()) catch {
    error => raise Compression(error)
  }
  self.with_points(Some(record), packed, self.after_points())
}

///|
/// A laszip record with its header.
fn laszip_record(vlr : @laz.LazVlr) -> Bytes {
  let contents = vlr.to_bytes()
  let record : FixedArray[Byte] = FixedArray::make(
    RECORD_HEADER + contents.length(),
    0,
  )
  fn put_text(at : Int32, text : String) {
    for i in 0..<text.length() {
      record[at + i] = text[i].to_int().to_byte()
    }
  }

  put_text(2, @laz.VLR_USER_ID)
  put(record, 18, @laz.VLR_RECORD_ID.to_uint64(), 2)
  put(record, 20, contents.length().to_uint64(), 2)
  put_text(22, "https://laszip.org")
  record.blit_from_bytesview(RECORD_HEADER, contents)
  record.unsafe_reinterpret_as_bytes()
}

///|
fn LasFile::header_size(self : LasFile) -> Int32 {
  uint16(self.data, 94)
}

///|
fn LasFile::all_records(self : LasFile) -> Array[BytesView] raise LasError {
  let count = uint32(self.data, 100)
  records(self.data[:self.offset], self.header_size(), count)
}

///|
/// All records but the laszip record.
fn LasFile::kept_records(self : LasFile) -> Array[BytesView] raise LasError {
  self.all_records().filter(record => !is_laszip(record))
}

///|
/// Position after the header and `records`.
fn LasFile::records_end(self : LasFile, records : Array[BytesView]) -> Int32 {
  records.fold(init=self.header_size(), (sum, record) => sum + record.length())
}

///|
/// Bytes of no known meaning between the records and the points.
fn LasFile::gap(self : LasFile) -> BytesView raise LasError {
  self.data[self.records_end(self.all_records()):self.offset]
}

///|
/// The positions of fields in the header that point behind the points.
fn LasFile::pointers(self : LasFile) -> Array[Int32] {
  let fields = []
  let size = self.header_size()
  if self.minor_version >= 3 && size >= HEADER_13 {
    fields.push(WAVEFORM_START)
  }
  if self.minor_version >= 4 && size >= HEADER_14 {
    fields.push(EXTENDED_START)
  }
  fields
}

///|
/// Where the points end.
fn LasFile::after_points(self : LasFile) -> Int32 raise LasError {
  let length = self.data.length()
  guard self.vlr is Some(vlr) else {
    return self.offset + self.count.to_int() * self.record_size
  }
  let reader = @laz.LazReader(
    vlr,
    self.data,
    count=self.count,
    offset=self.offset,
  )
  if vlr.compressor is Pointwise {
    while reader.remaining() > 0 {
      let _ = reader.read(10000) catch { error => raise Compression(error) }
    }
  }
  if reader.end() is Some(end) {
    return end
  }
  self
  .pointers()
  .map(field => uint64(self.data, field))
  .fold(init=length, (least, start) => {
    if start > self.offset.to_uint64() && start < least.to_uint64() {
      start.to_int()
    } else {
      least
    }
  })
}

///|
/// Puts a file together from the given points and everything else in this one.
/// `tail` is the position of what follows the points.
fn LasFile::with_points(
  self : LasFile,
  laszip : Bytes?,
  points : Bytes,
  tail : Int32,
) -> Bytes raise LasError {
  let records = self.kept_records()
  let parts = [self.data[:self.header_size()], ..records]
  if laszip is Some(record) {
    parts.push(record)
  }
  parts.push(self.gap())
  let offset = parts.fold(init=0, (sum, part) => sum + part.length())
  parts.push(points)
  parts.push(self.data[tail:])
  let size = parts.fold(init=0L, (sum, part) => sum + part.length().to_int64())
  guard size <= 0x7fffffff else { raise Compression(TooLarge) }
  let out : FixedArray[Byte] = FixedArray::make(size.to_int(), 0)
  let mut at = 0
  for part in parts {
    out.blit_from_bytesview(at, part)
    at += part.length()
  }
  put(out, 96, offset.to_uint64(), 4)
  let count = records.length() + (if laszip is None { 0 } else { 1 })
  put(out, 100, count.to_uint64(), 4)
  out[104] = (self.format | (if laszip is None { 0 } else { COMPRESSED })).to_byte()
  let shift = offset + points.length() - tail
  for field in self.pointers() {
    let start = uint64(self.data, field)
    // 0 stands for none
    if start >= tail.to_uint64() {
      put(out, field, start + shift.to_int64().reinterpret_as_uint64(), 8)
    }
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
fn put(
  to : FixedArray[Byte],
  at : Int32,
  value : UInt64,
  bytes : Int32,
) -> Unit {
  for i in 0..<bytes {
    to[at + i] = (value >> (8 * i)).to_byte()
  }
}
