///|
/// A growing sequence of bytes.
struct ByteSink {
  mut bytes : FixedArray[Byte]
  mut length : Int32
}

///|
pub fn ByteSink::ByteSink(capacity~ : Int32 = 256) -> ByteSink {
  { bytes: FixedArray::make(capacity.max(16), 0), length: 0, }
}

///|
/// Number of bytes written so far.
pub fn ByteSink::length(self : ByteSink) -> Int32 {
  self.length
}

///|
fn ByteSink::reserve(self : ByteSink, count : Int32) -> Unit {
  let needed = self.length + count
  if needed > self.bytes.length() {
    let grown = FixedArray::make((self.bytes.length() * 2).max(needed), b'\x00')
    self.bytes.blit_to(grown, len=self.length)
    self.bytes = grown
  }
}

///|
pub fn ByteSink::push(self : ByteSink, byte : Byte) -> Unit {
  if self.length == self.bytes.length() {
    self.reserve(1)
  }
  self.bytes[self.length] = byte
  self.length += 1
}

///|
/// Appends `count` bytes of `from`, starting at `offset`.
pub fn ByteSink::push_bytes(
  self : ByteSink,
  from : FixedArray[Byte],
  offset : Int32,
  count : Int32,
) -> Unit {
  self.reserve(count)
  from.blit_to(self.bytes, len=count, src_offset=offset, dst_offset=self.length)
  self.length += count
}

///|
/// Appends the contents of another sink.
pub fn ByteSink::push_sink(self : ByteSink, other : ByteSink) -> Unit {
  self.push_bytes(other.bytes, 0, other.length)
}

///|
/// Appends an integer in little-endian order.
pub fn ByteSink::push_uint16(self : ByteSink, value : Int32) -> Unit {
  self.push(value.to_byte())
  self.push((value >> 8).to_byte())
}

///|
/// Appends an integer in little-endian order.
pub fn ByteSink::push_uint32(self : ByteSink, value : UInt32) -> Unit {
  self.reserve(4)
  self.bytes.unsafe_write_uint32_le(self.length, value)
  self.length += 4
}

///|
/// Appends an integer in little-endian order.
pub fn ByteSink::push_int64(self : ByteSink, value : Int64) -> Unit {
  self.push_uint32(value.reinterpret_as_uint64().to_uint())
  self.push_uint32((value >> 32).reinterpret_as_uint64().to_uint())
}

///|
/// Replaces eight bytes at `offset`, which must have been written before.
pub fn ByteSink::patch_int64(
  self : ByteSink,
  offset : Int32,
  value : Int64,
) -> Unit {
  guard! offset >= 0 && offset <= self.length - 8
  let value = value.reinterpret_as_uint64()
  self.bytes.unsafe_write_uint32_le(offset, value.to_uint())
  self.bytes.unsafe_write_uint32_le(offset + 4, (value >> 32).to_uint())
}

///|
/// A copy of the contents.
pub fn ByteSink::to_bytes(self : ByteSink) -> Bytes {
  let out = FixedArray::make(self.length, b'\x00')
  self.bytes.blit_to(out, len=self.length)
  out.unsafe_reinterpret_as_bytes()
}
