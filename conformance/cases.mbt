///|
/// A way to compress some points. `tools/cases.py` makes the same cases.
pub struct Case {
  index : Int32
  format : Int32
  version : Int32
  look : Look
  extra : Int32
  count : Int32
  chunk_size : @laz.ChunkSize
  /// Numbers of points per chunk if the size is variable.
  chunks : Array[Int32]
  offset : Int32
  fields : Array[@fields.Field]
  points : Bytes
}

///|
/// The fields in the order of their bits in the selections of laz-rs.
let all_fields : ReadOnlyArray[@fields.Field] = [
  Z,
  Classification,
  Flags,
  Intensity,
  ScanAngle,
  UserData,
  PointSource,
  GpsTime,
  Rgb,
  Nir,
  WavePacket,
  ExtraBytes,
]

///|
let looks : ReadOnlyArray[Look] = [Scan, Frozen, Noise, Flicker, Constant]

///|
/// Cases from this one on have many points.
const LONG : Int32 = 100000

///|
const LONG_COUNT : Int32 = 20000

///|
/// The point format of the case with the given number.
pub fn format_of_case(index : Int32) -> Int32 {
  index % 11
}

///|
/// The case with the given number.
pub fn Case::Case(index : Int32) -> Case {
  let r = Random(index)
  let format = format_of_case(index)
  let version = (if format < 6 { 1 } else { 3 }) + index / 11 % 2
  let look = looks[index / 22 % 5]
  // laz-rs and LASzip disagree about extra bytes in version 1
  let extra = if version == 1 { 0 } else { r.pick([0, 0, 0, 1, 2, 3, 7, 16]) }
  let count = r.pick([0, 1, 2, 3, 10, 50, 100, 100, 250, 250, 600])
  let count = if index >= LONG { LONG_COUNT } else { count }
  let chunks = []
  let chunk_size : @laz.ChunkSize = match r.below(4) {
    0 => Fixed(50000)
    1 => Fixed(r.pick([1, 2, 10, 50, 125, 250, 500]))
    2 => Fixed((1 + r.below(count + 1)).reinterpret_as_uint())
    _ => {
      let mut left = count
      while left > 0 {
        let size = left.min(1 + r.below(count / 2 + 1))
        chunks.push(size)
        left -= size
      }
      Variable
    }
  }
  let offset = r.pick([0, 0, 227, 1000])
  let selection = r.below(4096)
  let fields = Array::makei(12, i => i)
    .filter(i => ((selection >> i) & 1) == 1)
    .map(i => all_fields[i])
  let points = make_points(r, format, extra, count, look)
  {
    index,
    format,
    version,
    look,
    extra,
    count,
    chunk_size,
    chunks,
    offset,
    fields,
    points,
  }
}

///|
pub fn Case::vlr(self : Case) -> @laz.LazVlr raise @laz.LazError {
  @laz.LazVlr::for_format(
    self.format,
    extra_bytes=self.extra,
    chunk_size=self.chunk_size,
    version=self.version,
  )
}

///|
/// The compressed points.
pub fn Case::compress(self : Case) -> Bytes raise @laz.LazError {
  let writer = @laz.LazWriter(self.vlr(), offset=self.offset.to_int64())
  if self.chunk_size is Variable {
    let record_size = self.vlr().record_size()
    let mut at = 0
    for count in self.chunks {
      let end = at + count * record_size
      writer.write(self.points[at:end])
      writer.finish_chunk()
      at = end
    }
  } else {
    writer.write(self.points)
  }
  writer.finish()
}

///|
/// What two implementations have to agree on.
#derive(Eq, Debug)
pub(all) struct Outcome {
  /// Number of the case.
  index : Int32
  /// Number of compressed bytes.
  size : Int32
  /// Checksum of the laszip record.
  vlr : UInt32
  /// Checksum of the compressed points.
  packed : UInt32
  /// Checksum of the points after decompressing only some of the fields.
  part : UInt32
}

///|
/// Compresses the points, checks that they can be recovered, whole and in parts, and
/// returns the numbers to be compared with those of the reference.
pub fn Case::run(self : Case) -> Outcome raise {
  let vlr = self.vlr()
  let packed = self.compress()
  // the reader must not look at what is before the points
  let file = Bytes::make(self.offset, b'\xaa') + packed
  let { offset, count, points, fields, .. } = self
  if @laz.LazVlr::parse(vlr.to_bytes()).to_bytes() != vlr.to_bytes() {
    fail("case \{self.index}: the laszip record changes when parsed")
  }
  if @laz.decompress(vlr, file, count~, offset~) != points {
    fail("case \{self.index}: decompressed points differ")
  }
  let reader = @laz.LazReader(vlr, file, count=count.to_int64(), offset~)
  let r = Random(self.index + 1)
  for _ in 0..<3 {
    let point = r.below(count + 1)
    reader.seek(point.to_int64())
    let found = reader.read(1 + r.below(50))
    let start = point * vlr.record_size()
    if found[:] != points[start:start + found.length()] ||
      (found.length() == 0 && point < count) {
      fail("case \{self.index}: points after seeking to \{point} differ")
    }
  }
  let part = @laz.decompress(vlr, file, count~, offset~, fields~)
  {
    index: self.index,
    size: packed.length(),
    vlr: crc32(vlr.to_bytes()),
    packed: crc32(packed),
    part: crc32(part),
  }
}

///|
/// Compressed points with a few wrong bytes or without the end.
fn damage(index : Int32, packed : Bytes) -> Bytes {
  let r = Random(index ^ 0x40000000)
  let n = packed.length()
  let (start, end) = match r.below(4) {
    0 => return packed[:r.below(n)].to_owned()
    1 => (0, n)
    2 => (0, n.min(100))
    _ => ((n - 40).max(0), n)
  }
  let out = packed.to_array()
  for _ in 0..<(1 + r.below(3)) {
    let at = start + r.below(end - start)
    out[at] = r.below(256).to_byte()
  }
  Bytes::from_array(out)
}

///|
/// Decompresses damaged data. Returns a checksum of the points if nothing was
/// noticed. What matters most is that this ends at all, and without a crash.
pub fn Case::run_damaged(self : Case) -> UInt32 raise @laz.LazError {
  let { offset, count, .. } = self
  let packed = damage(self.index, self.compress())
  let file = Bytes::make(offset, b'\x00') + packed
  crc32(@laz.decompress(self.vlr(), file, count~, offset~))
}
