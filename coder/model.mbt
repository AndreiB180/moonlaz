///|
/// Precision of the probabilities in a `SymbolModel`, in bits.
const PROBABILITY_BITS : Int32 = 15

///|
/// Precision of the probability in a `BitModel`, in bits.
const BIT_PROBABILITY_BITS : Int32 = 13

///|
/// Adaptive probabilities of the symbols `0 ..< symbols`.
///
/// Every coded symbol is counted. The probabilities follow the counts only every
/// few symbols, in growing intervals, because recomputing them is expensive.
struct SymbolModel {
  symbols : Int32
  counts : FixedArray[UInt32]
  /// Cumulative probabilities: symbol `s` owns `cumulative[s] ..< cumulative[s + 1]`
  /// of `1 << PROBABILITY_BITS`; the last symbol owns the rest.
  cumulative : FixedArray[UInt32]
  mut total : UInt32
  mut interval : Int32
  mut until_update : Int32
  /// For decoding large alphabets: `lookup[p >> lookup_shift]` is a symbol at or
  /// just below the one that owns the probability `p`. Empty if not needed.
  lookup : FixedArray[Int32]
  lookup_shift : Int32
}

///|
/// A model of 2 to 2048 equally likely symbols. `for_decoding` adds the lookup
/// table that `Decoder` uses; it has no influence on the probabilities.
pub fn SymbolModel::SymbolModel(
  symbols : Int32,
  for_decoding~ : Bool,
) -> SymbolModel {
  let (lookup_size, lookup_shift) = if for_decoding && symbols > 16 {
    let mut bits = 3
    while symbols > 1 << (bits + 2) {
      bits += 1
    }
    // two more entries than there are values of `p >> lookup_shift`
    ((1 << bits) + 2, PROBABILITY_BITS - bits)
  } else {
    (0, 0)
  }
  let model = {
    symbols,
    counts: FixedArray::make(symbols, 1U),
    cumulative: FixedArray::make(symbols, 0U),
    total: 0,
    interval: symbols,
    until_update: 0,
    lookup: FixedArray::make(lookup_size, 0),
    lookup_shift,
  }
  model.update()
  model.interval = (symbols + 6) >> 1
  model.until_update = model.interval
  model
}

///|
/// Counts a symbol that was just coded.
fn SymbolModel::observe(self : SymbolModel, symbol : Int32) -> Unit {
  self.counts[symbol] += 1
  self.until_update -= 1
  if self.until_update == 0 {
    self.update()
  }
}

///|
fn SymbolModel::update(self : SymbolModel) -> Unit {
  let counts = self.counts
  // halve the counts before the total exceeds the precision
  self.total += self.interval.reinterpret_as_uint()
  if self.total > 1U << PROBABILITY_BITS {
    self.total = 0
    for i in 0..<self.symbols {
      let halved = (counts[i] + 1) >> 1
      counts[i] = halved
      self.total += halved
    }
  }
  let scale = 0x80000000U / self.total
  let mut sum = 0U
  for i in 0..<self.symbols {
    self.cumulative[i] = (scale * sum) >> (31 - PROBABILITY_BITS)
    sum += counts[i]
  }
  self.update_lookup()
  let longest = (self.symbols + 6) << 3
  self.interval = ((5 * self.interval) >> 2).min(longest)
  self.until_update = self.interval
}

///|
fn SymbolModel::update_lookup(self : SymbolModel) -> Unit {
  let lookup = self.lookup
  if lookup.is_empty() {
    return
  }
  // entry 0 always belongs to symbol 0
  let mut filled = 1
  for symbol in 1..<self.symbols {
    let slot = (self.cumulative[symbol] >> self.lookup_shift).reinterpret_as_int()
    while filled <= slot {
      lookup[filled] = symbol - 1
      filled += 1
    }
  }
  while filled < lookup.length() {
    lookup[filled] = self.symbols - 1
    filled += 1
  }
}

///|
/// Adaptive probability of a binary event.
struct BitModel {
  mut zeros : UInt32
  mut total : UInt32
  /// Probability of a zero, scaled by `1 << BIT_PROBABILITY_BITS`.
  mut zero_probability : UInt32
  mut interval : Int32
  mut until_update : Int32
}

///|
/// A model in which both outcomes are equally likely.
pub fn BitModel::BitModel() -> BitModel {
  {
    zeros: 1,
    total: 2,
    zero_probability: 1U << (BIT_PROBABILITY_BITS - 1),
    interval: 4,
    until_update: 4,
  }
}

///|
fn BitModel::observe(self : BitModel, bit : Int32) -> Unit {
  if bit == 0 {
    self.zeros += 1
  }
  self.until_update -= 1
  if self.until_update > 0 {
    return
  }
  self.total += self.interval.reinterpret_as_uint()
  if self.total > 1U << BIT_PROBABILITY_BITS {
    self.total = (self.total + 1) >> 1
    self.zeros = (self.zeros + 1) >> 1
    if self.zeros == self.total {
      self.total += 1
    }
  }
  let scale = 0x80000000U / self.total
  self.zero_probability = (self.zeros * scale) >> (31 - BIT_PROBABILITY_BITS)
  self.interval = ((5 * self.interval) >> 2).min(64)
  self.until_update = self.interval
}

///|
/// A family of models selected by a context, created when first used.
struct SymbolModels {
  models : FixedArray[SymbolModel?]
  symbols : Int32
  for_decoding : Bool
}

///|
/// One model of `symbols` symbols for each of `contexts` contexts.
pub fn SymbolModels::SymbolModels(
  contexts : Int32,
  symbols : Int32,
  for_decoding~ : Bool,
) -> SymbolModels {
  { models: FixedArray::make(contexts, None), symbols, for_decoding, }
}

///|
/// The model of one context.
pub fn SymbolModels::at(self : SymbolModels, context : Int32) -> SymbolModel {
  match self.models[context] {
    Some(model) => model
    None => {
      let model = SymbolModel(self.symbols, for_decoding=self.for_decoding)
      self.models[context] = Some(model)
      model
    }
  }
}
