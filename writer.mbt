///|
/// Compresses points one after the other.
///
/// The points are given as they are stored in LAS files: little-endian records of
/// `vlr.record_size()` bytes, without gaps.
struct LazWriter {
  vlr : LazVlr
  offset : Int64
  out : @coder.ByteSink
  table : Array[ChunkEntry]
  mut chunk : @fields.ChunkEncoder?
  mut chunk_start : Int32
  /// One point.
  record : FixedArray[Byte]
  mut finished : Bool
}

///|
/// Starts the compressed points of a file. `offset` is the position in the file
/// where they are going to be stored; the chunk table needs it.
pub fn LazWriter::LazWriter(
  vlr : LazVlr,
  offset~ : Int64 = 0,
) -> LazWriter raise LazError {
  if vlr.compressor is Pointwise {
    raise UnsupportedCompressor(1)
  }
  let out = @coder.ByteSink()
  // replaced at the end
  out.push_int64(-1)
  {
    vlr,
    offset,
    out,
    table: [],
    chunk: None,
    chunk_start: TABLE_OFFSET_SIZE,
    record: FixedArray::make(vlr.record_size(), 0),
    finished: false,
  }
}

///|
/// Adds any number of points.
pub fn LazWriter::write(
  self : LazWriter,
  points : BytesView,
) -> Unit raise LazError {
  guard !self.finished else { raise Finished }
  let record_size = self.record.length()
  guard points.length() % record_size == 0 else {
    raise PartialRecord(length=points.length(), record_size~)
  }
  for at = 0; at < points.length(); at = at + record_size {
    self.record.blit_from_bytesview(0, points[at:at + record_size])
    self.write_record()
  }
}

///|
fn LazWriter::write_record(self : LazWriter) -> Unit {
  if self.chunk is Some(chunk) &&
    self.vlr.chunk_size is Fixed(size) &&
    chunk.count() == size {
    self.end_chunk()
  }
  match self.chunk {
    Some(chunk) => chunk.write(self.record, 0)
    None =>
      self.chunk = Some(ChunkEncoder(self.vlr.layout, self.out, self.record, 0))
  }
}

///|
/// Ends the current chunk, so that the next point starts a new one. Nothing happens
/// if there is no point since the last chunk: empty chunks are useless, and some
/// readers cannot cope with them.
pub fn LazWriter::finish_chunk(self : LazWriter) -> Unit raise LazError {
  guard !self.finished else { raise Finished }
  guard self.vlr.chunk_size is Variable else { raise FixedChunkSize }
  self.end_chunk()
}

///|
fn LazWriter::end_chunk(self : LazWriter) -> Unit {
  guard self.chunk is Some(chunk) else { return }
  chunk.finish()
  let end = self.out.length()
  self.table.push({
    points: chunk.count(),
    bytes: (end - self.chunk_start).reinterpret_as_uint(),
  })
  self.chunk_start = end
  self.chunk = None
}

///|
/// Adds the chunk table and returns everything that belongs at `offset`. The writer
/// cannot be used any more.
pub fn LazWriter::finish(self : LazWriter) -> Bytes raise LazError {
  guard !self.finished else { raise Finished }
  self.end_chunk()
  self.finished = true
  self.out.patch_int64(0, self.offset + self.out.length().to_int64())
  write_chunk_table(self.out, self.vlr.chunk_size, self.table)
  self.out.to_bytes()
}

///|
/// Compresses all points at once. See `LazWriter`.
pub fn compress(
  vlr : LazVlr,
  points : BytesView,
  offset~ : Int64 = 0,
) -> Bytes raise LazError {
  let writer = LazWriter(vlr, offset~)
  writer.write(points)
  writer.finish()
}
