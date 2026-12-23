///|
/// Codes numbers of every size in both directions.
fn[C : @coder.Coder] code_all(coder : C, values : FixedArray[Int32]) -> Unit {
  let for_decoding = C::decodes()
  let codec = @coder.IntegerCodec(bits=32, contexts=33, for_decoding~)
  let bit = @coder.BitModel()
  let symbol = @coder.SymbolModel(2048, for_decoding~)
  let mut last = 0
  for i in 0..<values.length() {
    let value = values[i]
    // an argument that a decoder must not look at
    let given = if for_decoding { 12345 } else { value }
    values[i] = codec.code(coder, last, given, context=codec.last_size())
    last = values[i]
    let low = coder.symbol(symbol, given & 2047)
    let odd = coder.bit(bit, given & 1)
    let raw = @coder.code_word(coder, given.reinterpret_as_uint())
    if low != (last & 2047) ||
      odd != (last & 1) ||
      raw != last.reinterpret_as_uint() {
      coder.reject()
    }
  }
}

///|
test "both directions agree" {
  let values = FixedArray::makei(3000, i => {
    let noise = (i * 1103515245 + 12345) * 1664525
    noise >> (i * 7 % 32)
  })
  values[0] = -2147483648
  values[1] = 0
  values[2] = 2147483647
  let encoder = @coder.Encoder(ByteSink())
  code_all(encoder, values.copy())
  encoder.finish()
  let bytes = encoder.sink().to_bytes()
  let fault = @coder.FaultFlag()
  let decoder = @coder.Decoder(bytes, 0, fault)
  let back = FixedArray::make(values.length(), 0)
  code_all(decoder, back)
  assert_true(back == values)
  assert_true(fault.get() is None)
  assert_eq(decoder.position(), bytes.length())
}

///|
/// The start of the interval is always below its end, so this cannot be a code.
test "a code cannot begin with four bytes of ones" {
  let fault = @coder.FaultFlag()
  let bytes = b"\xff\xff\xff\xff\x00\x00\x00\x00"
  @coder.Decoder(bytes, 0, fault) |> ignore
  assert_true(fault.get() is Some(Impossible))
}

///|
/// Decoding goes on after the end, with one fault for all decoders that share it.
test "the end of the data" {
  let fault = @coder.FaultFlag()
  let decoder = @coder.Decoder(b"\x12\x34", 0, fault)
  assert_true(fault.get() is Some(Exhausted))
  for _ in 0..<100 {
    @coder.code_word(decoder, 0) |> ignore
  }
  @coder.Coder::reject(decoder)
  assert_true(fault.get() is Some(Exhausted))
}
