///|
priv struct Rgb(FixedArray[Int32])

///|
impl Value for Rgb with fn new() {
  Rgb(FixedArray::make(3, 0))
}

///|
impl Value for Rgb with fn load(self, from, at) {
  load_rgb(self.0, from, at)
}

///|
impl Value for Rgb with fn store(self, to, at) {
  store_rgb(self.0, to, at)
}

///|
impl Value for Rgb with fn assign(self, other) {
  other.0.blit_to(self.0, len=3)
}

///|
impl Value for Rgb with fn differs(self, other) {
  self.0 != other.0
}

///|
/// Near infrared.
priv struct Nir {
  mut value : Int32
}

///|
impl Value for Nir with fn new() {
  { value: 0, }
}

///|
impl Value for Nir with fn load(self, from, at) {
  self.value = load_uint16(from, at)
}

///|
impl Value for Nir with fn store(self, to, at) {
  store_uint16(to, at, self.value)
}

///|
impl Value for Nir with fn assign(self, other) {
  self.value = other.value
}

///|
impl Value for Nir with fn differs(self, other) {
  self.value != other.value
}

///|
priv struct NirModels {
  /// Which bytes changed, the low one being bit 0.
  changes : @coder.SymbolModel
  low : @coder.SymbolModel
  high : @coder.SymbolModel
}

///|
fn NirModels::NirModels(for_decoding~ : Bool) -> NirModels {
  {
    changes: SymbolModel(4, for_decoding~),
    low: SymbolModel(256, for_decoding~),
    high: SymbolModel(256, for_decoding~),
  }
}

///|
fn[C : @coder.Coder] NirModels::code(
  self : NirModels,
  coder : C,
  last : Nir,
  now : Nir,
) -> Unit {
  let difference = last.value ^ now.value
  let changes = coder.symbol(
    self.changes,
    changed(difference & 0xff, 0, 1) | changed(difference >> 8, 0, 2),
  )
  let mut low = last.value & 0xff
  let mut high = last.value >> 8
  if (changes & 1) != 0 {
    low = code_byte(coder, self.low, low, now.value)
  }
  if (changes & 2) != 0 {
    high = code_byte(coder, self.high, high, now.value >> 8)
  }
  last.value = (high << 8) | low
}

///|
/// One extra byte. Each has a layer of its own.
priv struct ExtraByte {
  mut value : Int32
}

///|
impl Value for ExtraByte with fn new() {
  { value: 0, }
}

///|
impl Value for ExtraByte with fn load(self, from, at) {
  self.value = from[at].to_int()
}

///|
impl Value for ExtraByte with fn store(self, to, at) {
  to[at] = self.value.to_byte()
}

///|
impl Value for ExtraByte with fn assign(self, other) {
  self.value = other.value
}

///|
impl Value for ExtraByte with fn differs(self, other) {
  self.value != other.value
}

///|
fn[C : @coder.Coder] code_extra_byte(
  model : @coder.SymbolModel,
  coder : C,
  last : ExtraByte,
  now : ExtraByte,
) -> Unit {
  last.value = code_byte(coder, model, last.value, now.value)
}

///|
impl Value for Wavepacket with fn new() {
  Wavepacket()
}

///|
impl Value for Wavepacket with fn load(self, from, at) {
  self.load(from, at)
}

///|
impl Value for Wavepacket with fn store(self, to, at) {
  self.store(to, at)
}

///|
impl Value for Wavepacket with fn assign(self, other) {
  self.descriptor = other.descriptor
  self.offset = other.offset
  self.size = other.size
  self.location = other.location
  other.direction.blit_to(self.direction, len=3)
}

///|
/// The original compares floating-point numbers, so a NaN differs from itself.
/// That is harmless and kept, to get the same bytes. But 0.0 equals -0.0 there,
/// which loses the sign if nothing else changes in a chunk; here they differ.
impl Value for Wavepacket with fn differs(self, other) {
  fn is_nan(bits : Int32) {
    (bits & 0x7fffffff) > 0x7f800000
  }

  self.descriptor != other.descriptor ||
  self.offset != other.offset ||
  self.size != other.size ||
  self.location != other.location ||
  self.direction != other.direction ||
  is_nan(other.location) ||
  other.direction.iter().any(is_nan)
}
