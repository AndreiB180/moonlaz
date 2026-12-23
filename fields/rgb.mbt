///|
/// Version 1 of the color: the six bytes are coded independently.
priv struct RgbV1 {
  /// Red, green and blue of the last point.
  last : FixedArray[Int32]
  changes : @coder.SymbolModel
  /// One context per byte.
  bytes : @coder.IntegerCodec
}

///|
fn RgbV1::RgbV1(for_decoding~ : Bool) -> RgbV1 {
  {
    last: FixedArray::make(3, 0),
    changes: SymbolModel(64, for_decoding~),
    bytes: IntegerCodec(bits=8, contexts=6, for_decoding~),
  }
}

///|
/// Which of the six bytes differ, the low byte of red being bit 0.
fn changed_bytes(last : FixedArray[Int32], now : FixedArray[Int32]) -> Int32 {
  let mut mask = 0
  for i in 0..<3 {
    let difference = last[i] ^ now[i]
    mask = mask |
      changed(difference & 0xff, 0, 1 << (2 * i)) |
      changed(difference >> 8, 0, 2 << (2 * i))
  }
  mask
}

///|
fn[C : @coder.Coder] RgbV1::code(
  self : RgbV1,
  coder : C,
  now : FixedArray[Int32],
) -> Unit {
  let last = self.last
  let changes = coder.symbol(self.changes, changed_bytes(last, now))
  for context in 0..<6 {
    if (changes & (1 << context)) != 0 {
      let color = last[context / 2]
      let shift = 8 * (context % 2)
      let byte = self.bytes.code(
        coder,
        (color >> shift) & 0xff,
        (now[context / 2] >> shift) & 0xff,
        context~,
      )
      last[context / 2] = (color & (0xff00 >> shift)) | (byte << shift)
    }
  }
}

///|
/// Later versions: green and blue are expected to change like red.
priv struct RgbModels {
  /// The six bits of `changed_bytes`, and bit 6 if the color is not gray.
  changes : @coder.SymbolModel
  /// Same order as the bits of `changed_bytes`.
  bytes : FixedArray[@coder.SymbolModel]
}

///|
const NOT_GRAY : Int32 = 64

///|
fn RgbModels::RgbModels(for_decoding~ : Bool) -> RgbModels {
  {
    changes: SymbolModel(128, for_decoding~),
    bytes: FixedArray::makei(6, _ => @coder.SymbolModel(256, for_decoding~)),
  }
}

///|
/// Codes the change from `last` to `now` and updates `last`.
fn[C : @coder.Coder] RgbModels::code(
  self : RgbModels,
  coder : C,
  last : FixedArray[Int32],
  now : FixedArray[Int32],
) -> Unit {
  let gray = now[0] == now[1] && now[0] == now[2]
  let changes = coder.symbol(
    self.changes,
    changed_bytes(last, now) | (if gray { 0 } else { NOT_GRAY }),
  )
  let old_red = last[0]
  let mut red = 0
  for which in 0..<2 {
    let shift = 8 * which
    let mut byte = (old_red >> shift) & 0xff
    if (changes & (1 << which)) != 0 {
      byte = code_byte(coder, self.bytes[which], byte, now[0] >> shift)
    }
    red = red | (byte << shift)
  }
  last[0] = red
  if (changes & NOT_GRAY) == 0 {
    last[1] = red
    last[2] = red
    return
  }
  let mut green = 0
  let mut blue = 0
  for which in 0..<2 {
    let shift = 8 * which
    let red_step = ((red >> shift) & 0xff) - ((old_red >> shift) & 0xff)
    let old_green = (last[1] >> shift) & 0xff
    let mut byte = old_green
    if (changes & (4 << which)) != 0 {
      let prediction = clamp_byte(byte + red_step)
      byte = code_byte(
        coder,
        self.bytes[2 + which],
        prediction,
        now[1] >> shift,
      )
    }
    green = green | (byte << shift)
    let step = (red_step + byte - old_green) / 2
    let mut byte = (last[2] >> shift) & 0xff
    if (changes & (16 << which)) != 0 {
      let prediction = clamp_byte(byte + step)
      byte = code_byte(
        coder,
        self.bytes[4 + which],
        prediction,
        now[2] >> shift,
      )
    }
    blue = blue | (byte << shift)
  }
  last[1] = green
  last[2] = blue
}

///|
fn clamp_byte(value : Int32) -> Int32 {
  value.max(0).min(255)
}

///|
fn load_rgb(
  to : FixedArray[Int32],
  from : FixedArray[Byte],
  at : Int32,
) -> Unit {
  for i in 0..<3 {
    to[i] = load_uint16(from, at + 2 * i)
  }
}

///|
fn store_rgb(
  from : FixedArray[Int32],
  to : FixedArray[Byte],
  at : Int32,
) -> Unit {
  for i in 0..<3 {
    store_uint16(to, at + 2 * i, from[i])
  }
}
