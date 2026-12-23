///|
/// Size of the field before the first chunk that says where the chunk table is.
const TABLE_OFFSET_SIZE : Int32 = 8

///|
/// A row of the chunk table.
#derive(Eq, Debug)
pub struct ChunkEntry {
  /// Number of points. For the last chunk of a file with a fixed chunk size this is
  /// an upper bound.
  points : UInt32
  /// Compressed size in bytes.
  bytes : UInt32
}

///|
/// Contexts of the numbers in the chunk table.
const POINTS_CONTEXT : Int32 = 0

///|
const BYTES_CONTEXT : Int32 = 1

///|
/// Codes one row, given the one before. In files with a fixed chunk size the
/// numbers of points are not stored.
fn[C : @coder.Coder] code_entry(
  coder : C,
  codec : @coder.IntegerCodec,
  chunk_size : ChunkSize,
  last : ChunkEntry,
  now : ChunkEntry,
) -> ChunkEntry {
  fn code(last : UInt32, now : UInt32, context : Int32) {
    codec
    .code(coder, last.reinterpret_as_int(), now.reinterpret_as_int(), context~)
    .reinterpret_as_uint()
  }

  let points = match chunk_size {
    Fixed(size) => size
    Variable => code(last.points, now.points, POINTS_CONTEXT)
  }
  { points, bytes: code(last.bytes, now.bytes, BYTES_CONTEXT), }
}

///|
fn write_chunk_table(
  out : @coder.ByteSink,
  chunk_size : ChunkSize,
  entries : Array[ChunkEntry],
) -> Unit {
  out.push_uint32(0) // version
  out.push_uint32(entries.length().reinterpret_as_uint())
  if entries.is_empty() {
    return
  }
  let encoder = @coder.Encoder(out)
  let codec = @coder.IntegerCodec(bits=32, contexts=2, for_decoding=false)
  let mut last = { points: 0, bytes: 0, }
  for entry in entries {
    last = code_entry(encoder, codec, chunk_size, last, entry)
  }
  encoder.finish()
}

///|
/// The chunk table of the compressed points that start at `start` and the position
/// after it, or `None` if there is none or it cannot be read.
fn read_chunk_table(
  data : BytesView,
  start : Int32,
  chunk_size : ChunkSize,
) -> (Array[ChunkEntry], Int32)? {
  guard find_chunk_table(data, start) is Some(at) && at <= data.length() - 8 else {
    return None
  }
  let count = data.unsafe_read_uint32_le(at + 4)
  // a chunk without any bytes is pointless; this limits the memory used for
  // damaged files
  guard count <= data.length().reinterpret_as_uint() else { return None }
  let entries = []
  if count == 0 {
    return Some((entries, at + 8))
  }
  let fault = @coder.FaultFlag()
  let decoder = @coder.Decoder(data, at + 8, fault)
  let codec = @coder.IntegerCodec(bits=32, contexts=2, for_decoding=true)
  let mut last = { points: 0, bytes: 0, }
  for _ in 0U..<count {
    last = code_entry(decoder, codec, chunk_size, last, last)
    guard fault.get() is None else { return None }
    entries.push(last)
  }
  Some((entries, decoder.position()))
}

///|
/// Writers that cannot go back leave the field at the start at -1 and append the
/// position of the table to the file.
fn find_chunk_table(data : BytesView, start : Int32) -> Int32? {
  guard start >= 0 && start <= data.length() - TABLE_OFFSET_SIZE else {
    return None
  }
  let mut at = read_int64(data, start)
  if at <= start.to_int64() {
    at = read_int64(data, data.length() - TABLE_OFFSET_SIZE)
  }
  if at <= start.to_int64() || at > data.length().to_int64() {
    return None
  }
  Some(at.to_int())
}
