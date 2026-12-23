///|
/// Numbers of up to this many bits are coded as one symbol; of larger ones only
/// the leading bits are, and the rest is stored verbatim.
const MODELED_BITS : Int32 = 8

///|
/// Codes integers as corrections to a prediction.
///
/// The number of significant bits of the correction is coded first, with
/// probabilities that depend on a context given by the caller. The correction
/// follows, with probabilities that depend on its size.
struct IntegerCodec {
  sizes : SymbolModels
  unit : BitModel
  /// Indexed by the size of the correction.
  corrections : FixedArray[SymbolModel?]
  /// Values are taken modulo `1 << bits`.
  bits : Int32
  for_decoding : Bool
  mut last_size : Int32
}

///|
/// A codec for values of 8, 16 or 32 bits.
pub fn IntegerCodec::IntegerCodec(
  bits~ : Int32,
  contexts~ : Int32 = 1,
  for_decoding~ : Bool,
) -> IntegerCodec {
  {
    sizes: SymbolModels(contexts, bits + 1, for_decoding~),
    unit: BitModel(),
    corrections: FixedArray::make(bits + 1, None),
    bits,
    for_decoding,
    last_size: 0,
  }
}

///|
/// Size of the last correction in bits. A good context for related numbers.
pub fn IntegerCodec::last_size(self : IntegerCodec) -> Int32 {
  self.last_size
}

///|
/// Codes `value`, given that `prediction` is expected.
///
/// Below 32 bits the result is between 0 and `1 << bits`, even if the encoder
/// was given a negative value; the caller knows whether it has to be extended.
pub fn[C : Coder] IntegerCodec::code(
  self : IntegerCodec,
  coder : C,
  prediction : Int32,
  value : Int32,
  context~ : Int32 = 0,
) -> Int32 {
  let mut correction = 0
  let mut size = 0
  if !C::decodes() {
    correction = self.wrap(value - prediction)
    // corrections of size k > 0 are 1 - 2^k ..= -2^(k-1) and 2^(k-1) + 1 ..= 2^k
    let magnitude = if correction <= 0 { -correction } else { correction - 1 }
    size = 32 - magnitude.clz()
  }
  size = coder.symbol(self.sizes.at(context), size)
  self.last_size = size
  correction = if size == 0 {
    coder.bit(self.unit, correction)
  } else if size == 32 {
    // the only correction of this size
    0x80000000U.reinterpret_as_int()
  } else {
    self.code_correction(coder, size, correction)
  }
  let sum = prediction + correction
  if self.bits == 32 {
    sum
  } else if sum < 0 {
    sum + (1 << self.bits)
  } else if sum >= 1 << self.bits {
    sum - (1 << self.bits)
  } else {
    sum
  }
}

///|
/// Brings a difference of two values into the range of a signed number.
fn IntegerCodec::wrap(self : IntegerCodec, difference : Int32) -> Int32 {
  if self.bits == 32 {
    return difference
  }
  let half = 1 << (self.bits - 1)
  if difference < -half {
    difference + 2 * half
  } else if difference >= half {
    difference - 2 * half
  } else {
    difference
  }
}

///|
fn[C : Coder] IntegerCodec::code_correction(
  self : IntegerCodec,
  coder : C,
  size : Int32,
  correction : Int32,
) -> Int32 {
  // map the two ranges of corrections of this size onto 0 ..< 2^size
  let offset = (1 << size) - 1
  let code = if correction > 0 { correction - 1 } else { correction + offset }
  let raw_bits = (size - MODELED_BITS).max(0)
  let model = match self.corrections[size] {
    Some(model) => model
    None => {
      let model = SymbolModel(
        1 << (size - raw_bits),
        for_decoding=self.for_decoding,
      )
      self.corrections[size] = Some(model)
      model
    }
  }
  let mut result = coder.symbol(model, code >> raw_bits)
  if raw_bits > 0 {
    let raw = (code & ((1 << raw_bits) - 1)).reinterpret_as_uint()
    let raw = coder.bits(raw_bits, raw)
    result = (result << raw_bits) | raw.reinterpret_as_int()
  }
  if result >= 1 << (size - 1) {
    result + 1
  } else {
    result - offset
  }
}
