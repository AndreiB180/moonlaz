///|
/// Finds the points in LAS and LAZ files.
///
/// Only the parts of the header are interpreted that are needed to reach the points.
/// The records are returned as they are; see the LAS specification for their fields.
pub struct LasFile {
  /// The second part of the version of the LAS format, 4 for 1.4.
  minor_version : Int32
  /// Point format, 0 to 10 in the standard.
  format : Int32
  /// Bytes per point, including extra bytes.
  record_size : Int32
  /// Number of points.
  count : Int64
  /// Position of the point data.
  offset : Int32
  /// What the integer coordinates x, y and z have to be multiplied by.
  scale : (Double, Double, Double)
  /// What has to be added after that.
  origin : (Double, Double, Double)
  /// How the points are compressed, or `None` in LAS files.
  vlr : @laz.LazVlr?
  priv data : BytesView
}

///|
/// What can go wrong with a file.
#derive(Eq, Debug)
pub(all) suberror LasError {
  /// The file does not start with `LASF`.
  NotLas
  /// The file ends within the header, the variable length records or, if it is not
  /// compressed, the points.
  TruncatedFile
  /// The point format says that the file is compressed, but not how.
  MissingLaszipRecord
  /// The header and the laszip record disagree about the size of a point.
  RecordSizeMismatch(header~ : Int32, laszip~ : Int32)
  /// The laszip record or the compressed points are at fault.
  Compression(@laz.LazError)
}

///|
/// Bit of the point format that marks compressed files.
const COMPRESSED : Int32 = 0x80

///|
/// Size of the header up to version 1.2.
const LEAST_HEADER : Int32 = 227

///|
/// Size of the header of version 1.4, which has a 64-bit number of points.
const HEADER_14 : Int32 = 375

///|
const RECORD_HEADER : Int32 = 54

///|
/// Reads the header of a file. `data` is the whole file.
pub fn LasFile::parse(data : BytesView) -> LasFile raise LasError {
  guard data is [.. b"LASF", ..] else { raise NotLas }
  guard data.length() >= LEAST_HEADER else { raise TruncatedFile }
  let header_size = uint16(data, 94)
  let offset = uint32(data, 96)
  guard header_size >= LEAST_HEADER &&
    header_size.to_int64() <= offset &&
    offset <= data.length().to_int64() else {
    raise TruncatedFile
  }
  let code = data[104].to_int()
  let compressed = (code & COMPRESSED) != 0
  let record_size = uint16(data, 105)
  let legacy_count = uint32(data, 107)
  let count = if data[25].to_int() >= 4 && header_size >= HEADER_14 {
    guard data.length() >= HEADER_14 else { raise TruncatedFile }
    let count = uint32(data, 247) | (uint32(data, 251) << 32)
    if count == 0 {
      legacy_count
    } else {
      count
    }
  } else {
    legacy_count
  }
  guard count >= 0 else { raise TruncatedFile }
  let vlr = if compressed {
    let vlr = find_vlr(data, header_size, uint32(data, 100))
    guard vlr.record_size() == record_size else {
      raise RecordSizeMismatch(header=record_size, laszip=vlr.record_size())
    }
    Some(vlr)
  } else {
    None
  }
  // compressors used to set the next bit, too
  let format = code & 0x3f
  fn vector(at : Int32) {
    (float64(data, at), float64(data, at + 8), float64(data, at + 16))
  }

  {
    minor_version: data[25].to_int(),
    format,
    record_size,
    count,
    offset: offset.to_int(),
    scale: vector(131),
    origin: vector(155),
    vlr,
    data,
  }
}

///|
fn uint16(data : BytesView, at : Int32) -> Int32 {
  data[at].to_int() | (data[at + 1].to_int() << 8)
}

///|
fn uint32(data : BytesView, at : Int32) -> Int64 {
  uint16(data, at).to_int64() | (uint16(data, at + 2).to_int64() << 16)
}

///|
fn uint64(data : BytesView, at : Int32) -> UInt64 {
  (uint32(data, at) | (uint32(data, at + 4) << 32)).reinterpret_as_uint64()
}

///|
fn float64(data : BytesView, at : Int32) -> Double {
  uint64(data, at).reinterpret_as_double()
}

///|
/// Looks for the laszip record among `count` records from `start` on.
fn find_vlr(
  data : BytesView,
  start : Int32,
  count : Int64,
) -> @laz.LazVlr raise LasError {
  for record in records(data, start, count) {
    if is_laszip(record) {
      return @laz.LazVlr::parse(record[RECORD_HEADER:]) catch {
        error => raise Compression(error)
      }
    }
  }
  raise MissingLaszipRecord
}

///|
/// The variable length records with their headers.
fn records(
  data : BytesView,
  start : Int32,
  count : Int64,
) -> Array[BytesView] raise LasError {
  let records = []
  let mut at = start
  for _ in 0L..<count {
    guard at <= data.length() - RECORD_HEADER else { raise TruncatedFile }
    let end = at + RECORD_HEADER + uint16(data, at + 20)
    guard end <= data.length() else { raise TruncatedFile }
    records.push(data[at:end])
    at = end
  }
  records
}

///|
fn is_laszip(record : BytesView) -> Bool {
  uint16(record, 18) == @laz.VLR_RECORD_ID && has_user_id(record[2:18])
}

///|
/// Whether a field padded with zeros is the user of the laszip record.
fn has_user_id(field : BytesView) -> Bool {
  let id = @laz.VLR_USER_ID
  for i, byte in field {
    let expected = if i < id.length() { id[i].to_int() } else { 0 }
    if byte.to_int() != expected {
      return false
    }
  }
  true
}

///|
/// A reader for the points of a compressed file, or `None` if the file is not
/// compressed. `fields` is explained at `LazReader`.
pub fn LasFile::reader(
  self : LasFile,
  fields? : Array[@fields.Field],
) -> @laz.LazReader? {
  guard self.vlr is Some(vlr) else { return None }
  let { count, offset, .. } = self
  Some(LazReader(vlr, self.data, count~, offset~, fields?))
}

///|
/// All point records, decompressed if necessary.
pub fn LasFile::points(self : LasFile) -> Bytes raise LasError {
  let size = self.count.min(0x7fffffff) * self.record_size.to_int64()
  guard size <= 0x7fffffff else { raise Compression(TooLarge) }
  guard self.reader() is Some(reader) else {
    guard size <= (self.data.length() - self.offset).to_int64() else {
      raise TruncatedFile
    }
    return self.data[self.offset:self.offset + size.to_int()].to_owned()
  }
  reader.read(self.count.to_int()) catch {
    error => raise Compression(error)
  }
}

///|
/// A message in English.
pub impl Show for LasError with fn output(self, logger) {
  match self {
    NotLas => logger.write_string("this is not a LAS file")
    TruncatedFile => logger.write_string("the file ends too early")
    MissingLaszipRecord => logger.write_string("the laszip record is missing")
    RecordSizeMismatch(header~, laszip~) =>
      logger.write_string(
        "points have \{header} bytes in the header but \{laszip} in the laszip record",
      )
    Compression(error) => logger.write_string("\{error}")
  }
}
