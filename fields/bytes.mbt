///|
fn load_uint16(from : FixedArray[Byte], at : Int32) -> Int32 {
  from[at].to_int() | (from[at + 1].to_int() << 8)
}

///|
fn load_int(from : FixedArray[Byte], at : Int32) -> Int32 {
  load_uint16(from, at) | (load_uint16(from, at + 2) << 16)
}

///|
fn load_int64(from : FixedArray[Byte], at : Int32) -> Int64 {
  @coder.join_words(
    load_int(from, at + 4).reinterpret_as_uint(),
    load_int(from, at).reinterpret_as_uint(),
  )
}

///|
fn store_uint16(to : FixedArray[Byte], at : Int32, value : Int32) -> Unit {
  to[at] = value.to_byte()
  to[at + 1] = (value >> 8).to_byte()
}

///|
fn store_int(to : FixedArray[Byte], at : Int32, value : Int32) -> Unit {
  store_uint16(to, at, value)
  store_uint16(to, at + 2, value >> 16)
}

///|
fn store_int64(to : FixedArray[Byte], at : Int32, value : Int64) -> Unit {
  store_int(to, at, value.to_int())
  store_int(to, at + 4, (value >> 32).to_int())
}

///|
/// Codes a byte as its difference to a prediction, modulo 256.
fn[C : @coder.Coder] code_byte(
  coder : C,
  model : @coder.SymbolModel,
  prediction : Int32,
  value : Int32,
) -> Int32 {
  (prediction + coder.symbol(model, (value - prediction) & 0xff)) & 0xff
}

///|
/// The bit of a change mask, set if the values differ.
fn changed(a : Int32, b : Int32, bit : Int32) -> Int32 {
  if a == b {
    0
  } else {
    bit
  }
}
