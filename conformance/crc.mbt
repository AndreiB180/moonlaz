///|
let crc_table : FixedArray[UInt32] = FixedArray::makei(256, n => {
  let mut c = n.reinterpret_as_uint()
  for _ in 0..<8 {
    c = if (c & 1) == 1 { (c >> 1) ^ 0xedb88320 } else { c >> 1 }
  }
  c
})

///|
/// CRC-32 as in zip files.
pub fn crc32(data : BytesView) -> UInt32 {
  let mut c = 0xffffffffU
  for byte in data {
    c = crc_table[((c ^ byte.to_uint()) & 0xff).reinterpret_as_int()] ^ (c >> 8)
  }
  c ^ 0xffffffff
}
