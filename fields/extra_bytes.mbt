///|
/// Extra bytes of formats 0 to 5: each byte is predicted from the same byte of the
/// last point.
priv struct ExtraBytes {
  last : FixedArray[Int32]
  models : ExtraByteModels
}

///|
priv enum ExtraByteModels {
  /// Version 1 codes signed differences, with one context per byte.
  V1(@coder.IntegerCodec)
  V2(FixedArray[@coder.SymbolModel])
}

///|
fn ExtraBytes::ExtraBytes(
  count : Int32,
  version : Int32,
  for_decoding~ : Bool,
) -> ExtraBytes {
  {
    last: FixedArray::make(count, 0),
    models: if version == 1 {
      V1(IntegerCodec(bits=8, contexts=count, for_decoding~))
    } else {
      V2(FixedArray::makei(count, _ => @coder.SymbolModel(256, for_decoding~)))
    },
  }
}

///|
fn[C : @coder.Coder] ExtraBytes::code(
  self : ExtraBytes,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  let last = self.last
  for i in 0..<last.length() {
    let now = record[at + i].to_int()
    last[i] = match self.models {
      V1(codec) => codec.code(coder, last[i], now, context=i)
      V2(models) => code_byte(coder, models[i], last[i], now)
    }
    if C::decodes() {
      record[at + i] = last[i].to_byte()
    }
  }
}
