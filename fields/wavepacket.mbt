///|
/// Location of the waveform of a point. The four floating-point numbers are kept
/// as bit patterns.
priv struct Wavepacket {
  mut descriptor : Int32
  mut offset : Int64
  mut size : Int32
  mut location : Int32
  /// x, y and z.
  direction : FixedArray[Int32]
}

///|
fn Wavepacket::Wavepacket() -> Wavepacket {
  {
    descriptor: 0,
    offset: 0,
    size: 0,
    location: 0,
    direction: FixedArray::make(3, 0),
  }
}

///|
fn Wavepacket::load(
  self : Wavepacket,
  from : FixedArray[Byte],
  at : Int32,
) -> Unit {
  self.descriptor = from[at].to_int()
  self.offset = load_int64(from, at + 1)
  self.size = load_int(from, at + 9)
  self.location = load_int(from, at + 13)
  for i in 0..<3 {
    self.direction[i] = load_int(from, at + 17 + 4 * i)
  }
}

///|
fn Wavepacket::store(
  self : Wavepacket,
  to : FixedArray[Byte],
  at : Int32,
) -> Unit {
  to[at] = self.descriptor.to_byte()
  store_int64(to, at + 1, self.offset)
  store_int(to, at + 9, self.size)
  store_int(to, at + 13, self.location)
  for i in 0..<3 {
    store_int(to, at + 17 + 4 * i, self.direction[i])
  }
}

///|
/// The size, which is unsigned.
fn Wavepacket::length(self : Wavepacket) -> Int64 {
  self.size.reinterpret_as_uint().to_int64()
}

///|
priv struct WavepacketModels {
  descriptor : @coder.SymbolModel
  /// How the offset is given. The context is how the last one was given.
  offset_kinds : @coder.SymbolModels
  mut last_kind : Int32
  step : @coder.IntegerCodec
  mut last_step : Int32
  size : @coder.IntegerCodec
  location : @coder.IntegerCodec
  direction : @coder.IntegerCodec
}

///|
const SAME_OFFSET : Int32 = 0

///|
/// The packet starts at the end of the previous one.
const ADJACENT : Int32 = 1

///|
const NARROW_STEP : Int32 = 2

///|
const ABSOLUTE_OFFSET : Int32 = 3

///|
fn WavepacketModels::WavepacketModels(for_decoding~ : Bool) -> WavepacketModels {
  {
    descriptor: SymbolModel(256, for_decoding~),
    offset_kinds: SymbolModels(4, 4, for_decoding~),
    last_kind: 0,
    step: IntegerCodec(bits=32, for_decoding~),
    last_step: 0,
    size: IntegerCodec(bits=32, for_decoding~),
    location: IntegerCodec(bits=32, for_decoding~),
    direction: IntegerCodec(bits=32, contexts=3, for_decoding~),
  }
}

///|
/// Codes the change from `last` to `now` and updates `last`.
fn[C : @coder.Coder] WavepacketModels::code(
  self : WavepacketModels,
  coder : C,
  last : Wavepacket,
  now : Wavepacket,
) -> Unit {
  last.descriptor = coder.symbol(self.descriptor, now.descriptor)
  let step = narrow(now.offset - last.offset)
  let kind = match step {
    Some(0) => SAME_OFFSET
    // sizes of 2^31 and more are not adjacent for the encoder, because
    // `step` is signed; comparing the bits only would lose data
    Some(step) if step == last.size && step > 0 => ADJACENT
    Some(_) => NARROW_STEP
    None => ABSOLUTE_OFFSET
  }
  let kind = coder.symbol(self.offset_kinds.at(self.last_kind), kind)
  self.last_kind = kind
  match kind {
    SAME_OFFSET => ()
    ADJACENT => last.offset += last.length()
    NARROW_STEP => {
      self.last_step = self.step.code(coder, self.last_step, step.unwrap_or(0))
      last.offset += self.last_step.to_int64()
    }
    _ => last.offset = @coder.code_word64(coder, now.offset)
  }
  last.size = self.size.code(coder, last.size, now.size)
  last.location = self.location.code(coder, last.location, now.location)
  for i in 0..<3 {
    last.direction[i] = self.direction.code(
      coder,
      last.direction[i],
      now.direction[i],
      context=i,
    )
  }
}

///|
/// Wave packets of formats 4 and 5.
priv struct WavepacketV1 {
  last : Wavepacket
  now : Wavepacket
  models : WavepacketModels
}
