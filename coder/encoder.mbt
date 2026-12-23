///|
/// The compressing direction of the arithmetic coder.
struct Encoder {
  out : ByteSink
  mut base : UInt32
  mut length : UInt32
}

///|
/// Starts a code at the end of `out`.
pub fn Encoder::Encoder(out : ByteSink) -> Encoder {
  { out, base: 0, length: FULL_LENGTH, }
}

///|
/// The sink given to the constructor.
pub fn Encoder::sink(self : Encoder) -> ByteSink {
  self.out
}

///|
/// Moves the start of the interval up. If that overflows, the carry goes into the
/// bytes already written. It never reaches the bytes before the code: the code
/// is a fraction below one.
fn Encoder::advance(self : Encoder, distance : UInt32) -> Unit {
  let base = self.base + distance
  if base < distance {
    let bytes = self.out.bytes
    for at = self.out.length - 1; ; at = at - 1 {
      if bytes[at] == 0xff {
        bytes[at] = 0
      } else {
        bytes[at] = (bytes[at].to_int() + 1).to_byte()
        break
      }
    }
  }
  self.base = base
}

///|
/// Writes the bytes of the start of the interval that are settled except for a
/// carry, until the interval is long enough again.
fn Encoder::normalize(self : Encoder) -> Unit {
  while self.length < LEAST_LENGTH {
    self.out.push((self.base >> 24).to_byte())
    self.base = self.base << 8
    self.length = self.length << 8
  }
}

///|
/// Completes the code. A decoder reads exactly the bytes that were written.
pub fn Encoder::finish(self : Encoder) -> Unit {
  let long = self.length > 2 * LEAST_LENGTH
  if long {
    self.advance(LEAST_LENGTH)
    self.length = LEAST_LENGTH >> 1
  } else {
    self.advance(LEAST_LENGTH >> 1)
    self.length = LEAST_LENGTH >> 9
  }
  self.normalize()
  // the decoder is four bytes ahead of the encoder
  for _ in 0..<(if long { 3 } else { 2 }) {
    self.out.push(0)
  }
}

///|
pub impl Coder for Encoder with fn decodes() {
  false
}

///|
pub impl Coder for Encoder with fn symbol(self, model, value) {
  let unit = self.length >> PROBABILITY_BITS
  let start = model.cumulative[value] * unit
  self.length = if value == model.symbols - 1 {
    self.length - start
  } else {
    model.cumulative[value + 1] * unit - start
  }
  self.advance(start)
  self.normalize()
  model.observe(value)
  value
}

///|
pub impl Coder for Encoder with fn bit(self, model, value) {
  let split = model.zero_probability * (self.length >> BIT_PROBABILITY_BITS)
  if value == 0 {
    self.length = split
  } else {
    self.length -= split
    self.advance(split)
  }
  self.normalize()
  model.observe(value)
  value
}

///|
pub impl Coder for Encoder with fn bits(self, count, value) {
  if count > 19 {
    // more than the interval can hold in one step
    Coder::bits(self, 16, value & 0xffff) |> ignore
    Coder::bits(self, count - 16, value >> 16) |> ignore
  } else {
    self.length = self.length >> count
    self.advance(value * self.length)
    self.normalize()
  }
  value
}

///|
/// Never called: an encoder does not meet impossible values.
pub impl Coder for Encoder with fn reject(_) {

}
