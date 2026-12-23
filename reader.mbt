///|
/// Decompresses points, from the start or from any point on.
struct LazReader {
  vlr : LazVlr
  data : BytesView
  start : Int32
  count : Int64
  selected : (@fields.Field) -> Bool
  table : Array[ChunkEntry]?
  /// Position after the chunk table.
  table_end : Int32?
  /// Index of the next point.
  mut next : Int64
  /// The chunk of the last point that was read.
  mut chunk : @fields.ChunkDecoder?
  /// Number of points left in it.
  mut left : UInt32
  /// Index and position of the chunk to be read after that one. The position is
  /// known only if `chunk` is `None`.
  mut next_chunk : Int32
  mut position : Int32
  mut error : LazError?
}

///|
/// Prepares to read `count` points, a number found in the header of the file.
///
/// `data` is the whole file and `offset` the position of the point data, also from
/// the header. If only the point data is at hand, `offset` can be left out provided
/// that it was compressed with the offset 0.
///
/// With `fields`, only these fields are decoded, which is faster. The coordinates x
/// and y, the returns and the scanner channel always are; other fields repeat the
/// value of the first point of their chunk. This has no effect on formats 0 to 5,
/// where all fields share a code.
///
/// Creating a reader never fails. Whatever is wrong is reported when reading.
pub fn LazReader::LazReader(
  vlr : LazVlr,
  data : BytesView,
  count~ : Int64,
  offset~ : Int32 = 0,
  fields? : Array[@fields.Field],
) -> LazReader {
  let (table, table_end) = match vlr.compressor {
    Pointwise => (None, None)
    _ =>
      match read_chunk_table(data, offset, vlr.chunk_size) {
        Some((table, end)) => (Some(table), Some(end))
        None => (None, None)
      }
  }
  let reader = {
    vlr,
    data,
    start: offset,
    count: count.max(0),
    selected: match fields {
      None => _ => true
      Some(fields) => field => fields.contains(field)
    },
    table,
    table_end,
    next: 0,
    chunk: None,
    left: 0,
    next_chunk: 0,
    position: 0,
    error: None,
  }
  reader.go_to_chunk(0, 0)
  reader
}

///|
/// Number of points that are left to read.
pub fn LazReader::remaining(self : LazReader) -> Int64 {
  self.count - self.next
}

///|
/// The chunk table, if the file has one.
pub fn LazReader::chunk_table(self : LazReader) -> ArrayView[ChunkEntry]? {
  self.table.map(table => table[:])
}

///|
/// Position in `data` after everything that belongs to the points, which includes
/// the chunk table. `None` if there should be a chunk table but there is none, and
/// for files of the obsolete kind without chunks until all points are read.
pub fn LazReader::end(self : LazReader) -> Int32? {
  match (self.vlr.compressor, self.chunk) {
    (Pointwise, _) if self.count == 0 => Some(self.start)
    (Pointwise, Some(chunk)) if self.next == self.count => Some(chunk.end())
    _ => self.table_end
  }
}

///|
/// Makes the chunk `index` the next one; it starts `bytes` after the first one.
fn LazReader::go_to_chunk(
  self : LazReader,
  index : Int32,
  bytes : Int64,
) -> Unit {
  let header = if self.vlr.compressor is Pointwise {
    0
  } else {
    TABLE_OFFSET_SIZE
  }
  let position = self.start.to_int64() + header.to_int64() + bytes
  self.chunk = None
  self.left = 0
  self.next_chunk = index
  // beyond the end is as good as anywhere beyond the end
  self.position = position.min(self.data.length().to_int64()).to_int()
}

///|
/// Decompresses the next points, `limit` or as many as are left.
///
/// After an error, only `seek` makes the reader usable again.
pub fn LazReader::read(self : LazReader, limit : Int32) -> Bytes raise LazError {
  let points = self.remaining().min(limit.max(0).to_int64())
  let record_size = self.vlr.record_size()
  let size = points * record_size.to_int64()
  guard size <= 0x7fffffff else { raise TooLarge }
  let size = size.to_int()
  // grow step by step, in case the number of points is wrong
  let mut out : FixedArray[Byte] = FixedArray::make(size.min(1 << 20), 0)
  for at = 0; at < size; at = at + record_size {
    if out.length() - at < record_size {
      let grown : FixedArray[Byte] = FixedArray::make(
        size.min(if out.length() > 1 << 29 { size } else { 2 * out.length() }),
        0,
      )
      out.blit_to(grown, len=at)
      out = grown
    }
    self.read_record(out, at)
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
fn LazReader::read_record(
  self : LazReader,
  out : FixedArray[Byte],
  at : Int32,
) -> Unit raise LazError {
  if self.error is Some(error) {
    raise error
  }
  let point = self.next
  let chunk = match self.chunk {
    Some(chunk) if self.left > 0 => {
      chunk.read(out, at)
      chunk
    }
    _ => self.start_chunk(out, at)
  }
  match chunk.fault() {
    None => ()
    Some(Exhausted) => self.fail(Truncated(point~))
    Some(Impossible) => self.fail(Damaged(point~))
  }
  self.left -= 1
  self.next += 1
}

///|
/// Raises an error now and whenever the reader is used again.
fn[T] LazReader::fail(self : LazReader, error : LazError) -> T raise LazError {
  self.error = Some(error)
  raise error
}

///|
/// Starts the next chunk and reads its first point.
fn LazReader::start_chunk(
  self : LazReader,
  out : FixedArray[Byte],
  at : Int32,
) -> @fields.ChunkDecoder raise LazError {
  if self.chunk is Some(chunk) {
    self.position = chunk.end()
  }
  let promised = self.points_in_next_chunk()
  let chunk = @fields.ChunkDecoder(
    self.vlr.layout,
    self.data,
    self.position,
    out,
    at,
    selects=self.selected,
  )
  self.next_chunk += 1
  self.chunk = Some(chunk)
  self.left = match (promised, chunk.count()) {
    (Some(promised), None) => promised
    // the last chunk has less than the fixed size
    (Some(promised), Some(counted)) => promised.min(counted)
    (None, Some(counted)) => counted
    (None, None) => self.fail(MissingChunkTable)
  }
  if self.left == 0 && chunk.fault() is None {
    self.fail(Damaged(point=self.next))
  }
  chunk
}

///|
/// The number of points of the chunk to be read, as far as it follows from the
/// chunk size or the chunk table.
fn LazReader::points_in_next_chunk(self : LazReader) -> UInt32? raise LazError {
  if self.vlr.compressor is Pointwise {
    // everything is one chunk, and `count` limits it
    return Some(0xffffffff)
  }
  match (self.vlr.chunk_size, self.table) {
    (Fixed(size), _) => Some(size)
    (Variable, None) => None
    (Variable, Some(table)) => {
      // some writers leave empty chunks, which may have a few bytes
      while self.next_chunk < table.length() &&
            table[self.next_chunk].points == 0 {
        let bytes = table[self.next_chunk].bytes.to_int64()
        let position = self.position.to_int64() + bytes
        self.position = position.min(self.data.length().to_int64()).to_int()
        self.next_chunk += 1
      }
      guard self.next_chunk < table.length() else {
        self.fail(Truncated(point=self.next))
      }
      Some(table[self.next_chunk].points)
    }
  }
}

///|
/// Continues with the point `point`, 0 being the first one. Needs a chunk table.
/// The chunk of the point is decoded up to the point. Going to the end is allowed.
pub fn LazReader::seek(self : LazReader, point : Int64) -> Unit raise LazError {
  guard point >= 0 && point <= self.count else { raise PointOutOfRange(point) }
  guard self.table is Some(table) else { raise MissingChunkTable }
  self.error = None
  let mut first = 0L
  let mut bytes = 0L
  let mut index = 0
  while index < table.length() {
    let end = first + table[index].points.to_int64()
    if point < end {
      break
    }
    first = end
    bytes += table[index].bytes.to_int64()
    index += 1
  }
  if index == table.length() && point < self.count {
    raise Truncated(point~)
  }
  self.go_to_chunk(index, bytes)
  self.next = if point == self.count { point } else { first }
  let record : FixedArray[Byte] = FixedArray::make(self.vlr.record_size(), 0)
  while self.next < point {
    self.read_record(record, 0)
  }
}

///|
/// Decompresses all points at once. See `LazReader`.
pub fn decompress(
  vlr : LazVlr,
  data : BytesView,
  count~ : Int32,
  offset~ : Int32 = 0,
  fields? : Array[@fields.Field],
) -> Bytes raise LazError {
  LazReader(vlr, data, count=count.to_int64(), offset~, fields?).read(count)
}
