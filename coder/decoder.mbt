///|
/// The decompressing direction of the arithmetic coder.
///
/// Invariant: `value < length` after every operation, whatever the data. The
/// length never becomes zero, so no division fails.
struct Decoder {
  data : BytesView
  mut position : Int32
  mut value : UInt32
  mut length : UInt32
  fault : FaultFlag
}

///|
/// Starts reading a code at `position`. Bytes after the code are not touched.
pub fn Decoder::Decoder(
  data : BytesView,
  position : Int32,
  fault : FaultFlag,
) -> Decoder {
  let decoder = { data, position, value: 0, length: FULL_LENGTH, fault, }
  for _ in 0..<4 {
    decoder.value = (decoder.value << 8) | decoder.next_byte()
  }
  if decoder.value == FULL_LENGTH {
    fault.set(Impossible)
    decoder.value = 0
  }
  decoder
}

///|
/// A decoder without data. Using it is a fault, but creating it is not.
pub fn Decoder::empty(fault : FaultFlag) -> Decoder {
  { data: b"", position: 0, value: 0, length: FULL_LENGTH, fault, }
}

///|
/// Index of the first byte that was not read. After the last symbol of a code
/// this is the end of the code.
pub fn Decoder::position(self : Decoder) -> Int32 {
  self.position
}

///|
fn Decoder::next_byte(self : Decoder) -> UInt32 {
  if self.position < self.data.length() {
    let byte = self.data[self.position]
    self.position += 1
    byte.to_uint()
  } else {
    self.fault.set(Exhausted)
    0
  }
}

///|
fn Decoder::normalize(self : Decoder) -> Unit {
  while self.length < LEAST_LENGTH {
    self.value = (self.value << 8) | self.next_byte()
    self.length = self.length << 8
  }
}

///|
pub impl Coder for Decoder with fn decodes() {
  true
}

///|
pub impl Coder for Decoder with fn symbol(self, model, _) {
  let cumulative = model.cumulative
  let unit = self.length >> PROBABILITY_BITS
  // the symbol is the last one that starts at or before this probability
  let target = self.value / unit
  let mut low = 0
  let mut high = model.symbols
  if !model.lookup.is_empty() {
    let slot = (target >> model.lookup_shift).reinterpret_as_int()
    low = model.lookup[slot]
    high = model.lookup[slot + 1] + 1
  }
  while high - low > 1 {
    let middle = (low + high) >> 1
    if cumulative[middle] > target {
      high = middle
    } else {
      low = middle
    }
  }
  let start = cumulative[low] * unit
  let end = if low == model.symbols - 1 {
    self.length
  } else {
    cumulative[low + 1] * unit
  }
  self.value -= start
  self.length = end - start
  self.normalize()
  model.observe(low)
  low
}

///|
pub impl Coder for Decoder with fn bit(self, model, _) {
  let split = model.zero_probability * (self.length >> BIT_PROBABILITY_BITS)
  let bit = if self.value < split {
    self.length = split
    0
  } else {
    self.value -= split
    self.length -= split
    1
  }
  self.normalize()
  model.observe(bit)
  bit
}

///|
pub impl Coder for Decoder with fn bits(self, count, _) {
  if count > 19 {
    let low = Coder::bits(self, 16, 0)
    if low > 0xffff {
      Coder::reject(self)
    }
    return (Coder::bits(self, count - 16, 0) << 16) | low
  }
  self.length = self.length >> count
  // one more than the largest number if the data is damaged
  let value = self.value / self.length
  self.value -= value * self.length
  self.normalize()
  value
}

///|
pub impl Coder for Decoder with fn reject(self) {
  self.fault.set(Impossible)
}
