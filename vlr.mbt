///|
/// How many points form a chunk.
#derive(Eq, Debug)
pub(all) enum ChunkSize {
  /// All chunks but the last one have this many points.
  Fixed(UInt32)
  /// The chunk table says how many points each chunk has.
  Variable
}

///|
/// The overall structure of the compressed data.
#derive(Eq, Debug)
pub enum Compressor {
  /// One code for all points. Obsolete; can be read but not written.
  Pointwise
  /// Chunks of independent points: formats 0 to 5.
  PointwiseChunked
  /// Chunks in which each field is a layer of its own: formats 6 to 10.
  LayeredChunked
}

///|
/// The laszip record, a variable length record (VLR) of a LAZ file that says how
/// the points are compressed.
pub struct LazVlr {
  compressor : Compressor
  chunk_size : ChunkSize
  priv layout : @fields.Layout
  /// Fields that are kept but have no influence.
  priv software : UInt32
  priv options : UInt32
  priv special_evlrs : (Int64, Int64)
}

///|
/// Identifies the laszip record among the variable length records of a file.
pub const VLR_USER_ID : String = "laszip encoded"

///|
/// Identifies the laszip record among the variable length records of a file.
pub const VLR_RECORD_ID : Int32 = 22204

///|
const VARIABLE_SIZE : UInt32 = 0xffffffff

///|
/// Version 2.2.0 in the byte order of the record, like laz-rs.
const SOFTWARE_VERSION : UInt32 = 0x0202

///|
/// Describes points of a format defined by the LAS standard, 0 to 10, followed by
/// `extra_bytes` further bytes per point.
///
/// `version` selects the compression scheme: 1 or 2 for formats 0 to 5, 3 or 4 for
/// formats 6 to 10. The defaults, 2 and 3, are what every reader understands.
pub fn LazVlr::for_format(
  format : Int32,
  extra_bytes~ : Int32 = 0,
  chunk_size~ : ChunkSize = Fixed(50000),
  version? : Int32,
) -> LazVlr raise LazError {
  let kinds : Array[@fields.ItemKind] = match format {
    0 => [Point10]
    1 => [Point10, GpsTime]
    2 => [Point10, Rgb12]
    3 => [Point10, GpsTime, Rgb12]
    4 => [Point10, GpsTime, WavePacket13]
    5 => [Point10, GpsTime, Rgb12, WavePacket13]
    6 => [Point14]
    7 => [Point14, Rgb14]
    8 => [Point14, RgbNir14]
    9 => [Point14, WavePacket14]
    10 => [Point14, RgbNir14, WavePacket14]
    _ => raise UnsupportedFormat(format)
  }
  let layered = format >= 6
  let version = version.unwrap_or(if layered { 3 } else { 2 })
  guard (layered && version is (3 | 4)) || (!layered && version is (1 | 2)) else {
    raise UnsupportedVersion(format~, version~)
  }
  if extra_bytes != 0 {
    kinds.push(if layered { Byte14(extra_bytes) } else { Byte(extra_bytes) })
  }
  let record_size = kinds.fold(init=0, (sum, kind) => sum + kind.size())
  guard extra_bytes >= 0 && record_size <= 0xffff else {
    raise InvalidRecordSize(record_size)
  }
  if chunk_size is Fixed(size) && (size == 0 || size == VARIABLE_SIZE) {
    raise InvalidChunkSize(size)
  }
  let items : Array[@fields.Item] = kinds.map(kind => {
    // there is no version 2 of this item, and LASzip refuses files that claim it
    let version = if kind is WavePacket13 { 1 } else { version }
    { kind, version, }
  })
  {
    compressor: if layered {
      LayeredChunked
    } else {
      PointwiseChunked
    },
    chunk_size,
    layout: check_items(items),
    software: SOFTWARE_VERSION,
    options: 0,
    special_evlrs: (-1, -1),
  }
}

///|
fn check_items(items : Array[@fields.Item]) -> @fields.Layout raise LazError {
  @fields.Layout(items) catch {
    UnsupportedItem({ kind, version, }) =>
      raise UnsupportedItem(code=kind.code(), size=kind.size(), version~)
    InvalidCombination => raise InvalidItems
  }
}

///|
/// Reads the contents of the record, without the VLR header.
pub fn LazVlr::parse(data : BytesView) -> LazVlr raise LazError {
  guard data.length() >= 34 else { raise TruncatedVlr }
  fn uint16(at : Int32) {
    data[at].to_int() | (data[at + 1].to_int() << 8)
  }

  let code = uint16(0)
  let compressor = match code {
    1 => Pointwise
    2 => PointwiseChunked
    3 => LayeredChunked
    _ => raise UnsupportedCompressor(code)
  }
  guard uint16(2) == 0 else { raise UnsupportedCoder(uint16(2)) }
  let chunk_size = match data.unsafe_read_uint32_le(12) {
    0 | VARIABLE_SIZE => Variable
    size => Fixed(size)
  }
  let count = uint16(32)
  guard data.length() >= 34 + 6 * count else { raise TruncatedVlr }
  let items : Array[@fields.Item] = Array::makei(count, i => {
    let at = 34 + 6 * i
    let (code, size, version) = (uint16(at), uint16(at + 2), uint16(at + 4))
    guard @fields.ItemKind::from_code(code, size~) is Some(kind) &&
      kind.size() == size else {
      raise UnsupportedItem(code~, size~, version~)
    }
    { kind, version, }
  })
  let layout = check_items(items)
  guard layout.record_size() <= 0xffff else {
    raise InvalidRecordSize(layout.record_size())
  }
  guard layout.is_layered() == (compressor is LayeredChunked) else {
    raise InvalidItems
  }
  {
    compressor,
    chunk_size,
    layout,
    software: data.unsafe_read_uint32_le(4),
    options: data.unsafe_read_uint32_le(8),
    special_evlrs: (read_int64(data, 16), read_int64(data, 24)),
  }
}

///|
/// The contents of the record, without the VLR header.
pub fn LazVlr::to_bytes(self : LazVlr) -> Bytes {
  let out = @coder.ByteSink()
  out.push_uint16(
    match self.compressor {
      Pointwise => 1
      PointwiseChunked => 2
      LayeredChunked => 3
    },
  )
  out.push_uint16(0)
  out.push_uint32(self.software)
  out.push_uint32(self.options)
  out.push_uint32(
    match self.chunk_size {
      Fixed(size) => size
      Variable => VARIABLE_SIZE
    },
  )
  out.push_int64(self.special_evlrs.0)
  out.push_int64(self.special_evlrs.1)
  let items = self.layout.items()
  out.push_uint16(items.length())
  for item in items {
    out.push_uint16(item.kind.code())
    out.push_uint16(item.kind.size())
    out.push_uint16(item.version)
  }
  out.to_bytes()
}

///|
/// Bytes per uncompressed point, including extra bytes.
pub fn LazVlr::record_size(self : LazVlr) -> Int32 {
  self.layout.record_size()
}

///|
/// The parts of a point record and the versions of their compression schemes.
pub fn LazVlr::items(self : LazVlr) -> ArrayView[@fields.Item] {
  self.layout.items()
}

///|
fn read_int64(data : BytesView, at : Int32) -> Int64 {
  @coder.join_words(
    data.unsafe_read_uint32_le(at + 4),
    data.unsafe_read_uint32_le(at),
  )
}
