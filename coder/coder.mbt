///|
/// One direction of the arithmetic coder.
///
/// Every operation takes the value to be coded and returns the value that was
/// coded. An `Encoder` writes its argument and returns it; a `Decoder` ignores its
/// argument and returns what it read. A field can therefore be described once, as
/// a function that rebuilds the new value from the old one and from the results of
/// these operations, and that function both compresses and decompresses. This also
/// rules out that the two directions drift apart.
///
/// Values that are only needed as arguments and are expensive to find can be left
/// out when `decodes()` is true.
///
/// No operation raises. A decoder that runs out of data, or that meets a value no
/// encoder can have written, records a `Fault` and goes on with arbitrary but
/// valid symbols; the caller looks at the fault once per point.
pub(open) trait Coder {
  fn decodes() -> Bool
  /// A symbol of the alphabet of `model`, with adaptive probabilities.
  fn symbol(Self, SymbolModel, Int32) -> Int32
  /// 0 or 1, with an adaptive probability.
  fn bit(Self, BitModel, Int32) -> Int32
  /// An unsigned number of the given number of bits, 1 to 32, all values being
  /// equally likely. Damaged data can yield a number that is one too large.
  fn bits(Self, Int32, UInt32) -> UInt32
  /// Reports that the data cannot come from an encoder.
  fn reject(Self) -> Unit
}

///|
/// Why decoding failed.
#derive(Eq, Debug)
pub(all) enum Fault {
  /// The data ends too early.
  Exhausted
  /// The data has a value that no encoder writes.
  Impossible
}

///|
/// The first fault seen by a group of decoders. The layers of a chunk share one,
/// so that a single test per point covers all of them.
struct FaultFlag {
  mut fault : Fault?
}

///|
pub fn FaultFlag::FaultFlag() -> FaultFlag {
  { fault: None, }
}

///|
/// The first fault, if there was any.
pub fn FaultFlag::get(self : FaultFlag) -> Fault? {
  self.fault
}

///|
/// Records a fault unless there already is one.
pub fn FaultFlag::set(self : FaultFlag, fault : Fault) -> Unit {
  if self.fault is None {
    self.fault = Some(fault)
  }
}

///|
/// The coding interval starts with this length …
const FULL_LENGTH : UInt32 = 0xffffffff

///|
/// … and is widened by a byte whenever it becomes shorter than this one.
const LEAST_LENGTH : UInt32 = 0x01000000

///|
/// A 32-bit word, all values being equally likely.
pub fn[C : Coder] code_word(coder : C, value : UInt32) -> UInt32 {
  let low = coder.bits(16, value & 0xffff)
  let high = coder.bits(16, value >> 16)
  if (low | high) > 0xffff {
    coder.reject()
  }
  (high << 16) | low
}

///|
/// A 64-bit word, all values being equally likely.
pub fn[C : Coder] code_word64(coder : C, value : Int64) -> Int64 {
  let low = code_word(coder, value.to_int().reinterpret_as_uint())
  let high = code_word(coder, (value >> 32).to_int().reinterpret_as_uint())
  join_words(high, low)
}

///|
/// The 64-bit integer with the given halves.
pub fn join_words(high : UInt32, low : UInt32) -> Int64 {
  ((high.to_uint64() << 32) | low.to_uint64()).reinterpret_as_int64()
}
