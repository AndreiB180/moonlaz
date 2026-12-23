///|
/// GPS times are IEEE doubles, but the format treats them as 64-bit integers.
/// Consecutive pulses then differ by a small and rather constant amount.
///
/// The narrow difference of two times, or `None` if it needs more than 32 bits.
fn narrow(difference : Int64) -> Int32? {
  let low = difference.to_int()
  if low.to_int64() == difference {
    Some(low)
  } else {
    None
  }
}

///|
/// Version 1: the time since the last point as a multiple of the last interval.
priv struct GpsTimeV1 {
  mut last : Int64
  /// The interval that others are compared with; 0 if there is none yet.
  mut interval : Int32
  /// Number of intervals out of the range of multiples since `interval` was set.
  mut extremes : Int32
  first_change : @coder.SymbolModel
  multiple : @coder.SymbolModel
  difference : @coder.IntegerCodec
}

///|
const V1_LARGEST_MULTIPLE : Int32 = 509

///|
const V1_ABSOLUTE : Int32 = 510

///|
const V1_SAME : Int32 = 511

///|
fn GpsTimeV1::GpsTimeV1(for_decoding~ : Bool) -> GpsTimeV1 {
  {
    last: 0,
    interval: 0,
    extremes: 0,
    first_change: SymbolModel(3, for_decoding~),
    multiple: SymbolModel(512, for_decoding~),
    difference: IntegerCodec(bits=32, contexts=6, for_decoding~),
  }
}

///|
fn[C : @coder.Coder] GpsTimeV1::code(
  self : GpsTimeV1,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  let now = if C::decodes() { 0L } else { load_int64(record, at) }
  let step = narrow(now - self.last)
  let actual = step.unwrap_or(0)
  if self.interval == 0 {
    let kind = coder.symbol(
      self.first_change,
      match step {
        Some(0) => 0
        Some(_) => 1
        None => 2
      },
    )
    if kind == 1 {
      self.interval = self.difference.code(coder, 0, actual)
      self.last += self.interval.to_int64()
    } else if kind == 2 {
      self.last = @coder.code_word64(coder, now)
    }
  } else {
    let multiple = coder.symbol(
      self.multiple,
      match step {
        Some(0) => V1_SAME
        Some(step) => v1_multiple(step, self.interval)
        None => V1_ABSOLUTE
      },
    )
    if multiple <= V1_LARGEST_MULTIPLE {
      self.last += self.code_multiple(coder, multiple, actual).to_int64()
    } else if multiple == V1_ABSOLUTE {
      self.last = @coder.code_word64(coder, now)
    }
  }
  if C::decodes() {
    store_int64(record, at, self.last)
  }
}

///|
fn v1_multiple(step : Int32, interval : Int32) -> Int32 {
  let ratio = Float::from_int(step) / Float::from_int(interval) + 0.5
  if ratio >= Float::from_int(V1_LARGEST_MULTIPLE) {
    V1_LARGEST_MULTIPLE
  } else if ratio < 1 {
    0
  } else {
    ratio.to_int()
  }
}

///|
fn[C : @coder.Coder] GpsTimeV1::code_multiple(
  self : GpsTimeV1,
  coder : C,
  multiple : Int32,
  step : Int32,
) -> Int32 {
  let (prediction, context) = match multiple {
    0 => (self.interval / 4, 2)
    1 => (self.interval, 1)
    2..<10 => (self.interval * multiple, 3)
    10..<50 => (self.interval * multiple, 4)
    _ => (self.interval * multiple, 5)
  }
  let step = self.difference.code(coder, prediction, step, context~)
  if multiple == 1 {
    self.interval = step
    self.extremes = 0
  } else if multiple == 0 || multiple == V1_LARGEST_MULTIPLE {
    self.extremes += 1
    if self.extremes > 3 {
      self.interval = step
      self.extremes = 0
    }
  }
  step
}

///|
/// Version 2 and later: up to four interleaved sequences of times, as they occur
/// when flight lines or scanner channels are merged. Each has its own interval.
///
/// The layered formats use the same scheme with one symbol less, because their
/// core item already says whether the time changed.
priv struct GpsSequences {
  times : FixedArray[Int64]
  intervals : FixedArray[Int32]
  extremes : FixedArray[Int32]
  mut current : Int32
  mut newest : Int32
  /// 1 if there is a symbol for an unchanged time, else 0.
  same : Int32
  /// Kind of change, for sequences without an interval.
  first_change : @coder.SymbolModel
  /// Multiple of the interval or other kind of change.
  multiple : @coder.SymbolModel
  difference : @coder.IntegerCodec
}

///|
/// Kinds of change. `SWITCH + i` goes to the sequence `i` places further on,
/// without giving a time.
const SAME : Int32 = 0

///|
const STEP : Int32 = 1

///|
const NEW_SEQUENCE : Int32 = 2

///|
const SWITCH : Int32 = 2

///|
const LARGEST_MULTIPLE : Int32 = 500

///|
/// Multiples -1 to -10 are coded as `LARGEST_MULTIPLE + 1` and so on.
const LEAST_MULTIPLE : Int32 = -10

///|
/// Number of codes for multiples; the kinds of change other than `STEP` follow.
const MULTIPLES : Int32 = 511

///|
fn GpsSequences::GpsSequences(
  first : Int64,
  has_same~ : Bool,
  for_decoding~ : Bool,
) -> GpsSequences {
  let times = FixedArray::make(4, 0L)
  times[0] = first
  let same = if has_same { 1 } else { 0 }
  {
    times,
    intervals: FixedArray::make(4, 0),
    extremes: FixedArray::make(4, 0),
    current: 0,
    newest: 0,
    same,
    first_change: SymbolModel(5 + same, for_decoding~),
    multiple: SymbolModel(MULTIPLES + 4 + same, for_decoding~),
    difference: IntegerCodec(bits=32, contexts=9, for_decoding~),
  }
}

///|
/// How to get to the time `now`.
fn GpsSequences::kind_of_change(self : GpsSequences, now : Int64) -> Int32 {
  let difference = now - self.times[self.current]
  if difference == 0 && self.same == 1 {
    return SAME
  }
  if narrow(difference) is Some(_) {
    return STEP
  }
  for i in 1..<4 {
    if narrow(now - self.times[(self.current + i) & 3]) is Some(_) {
      return SWITCH + i
    }
  }
  NEW_SEQUENCE
}

///|
/// Codes the time `now`. A decoder returns the time, an encoder its argument.
fn[C : @coder.Coder] GpsSequences::code(
  self : GpsSequences,
  coder : C,
  now : Int64,
) -> Int64 {
  // an encoder switches at most once; more than three times makes no sense
  for _ in 0..<4 {
    let current = self.current
    let interval = self.intervals[current]
    let kind = if C::decodes() { SAME } else { self.kind_of_change(now) }
    let step = (now - self.times[current]).to_int()
    let kind = if interval == 0 {
      let kind = coder.symbol(self.first_change, kind - 1 + self.same) +
        1 -
        self.same
      if kind == STEP {
        let step = self.difference.code(coder, 0, step)
        self.advance(step, interval=step)
      }
      kind
    } else {
      let code = coder.symbol(
        self.multiple,
        match kind {
          SAME => MULTIPLES
          STEP => multiple_code(step, interval)
          _ => MULTIPLES + self.same + kind - NEW_SEQUENCE
        },
      )
      if code < MULTIPLES {
        self.code_multiple(coder, code, step)
        STEP
      } else if code == MULTIPLES && self.same == 1 {
        SAME
      } else {
        code - MULTIPLES - self.same + NEW_SEQUENCE
      }
    }
    if kind > SWITCH {
      self.current = (current + kind - SWITCH) & 3
      continue
    }
    if kind == NEW_SEQUENCE {
      self.code_new_sequence(coder, now)
    }
    return self.times[self.current]
  }
  coder.reject()
  now
}

///|
/// The code for the rounded ratio of two intervals.
fn multiple_code(step : Int32, interval : Int32) -> Int32 {
  let ratio = Float::from_int(step) / Float::from_int(interval)
  // The sum is rounded to single precision, which matters for one ratio: the
  // largest number below 0.5 becomes 1.
  let ratio = if ratio >= 0 { ratio + 0.5 } else { ratio - 0.5 }
  if ratio >= Float::from_int(LARGEST_MULTIPLE) {
    LARGEST_MULTIPLE
  } else if ratio <= Float::from_int(LEAST_MULTIPLE) {
    LARGEST_MULTIPLE - LEAST_MULTIPLE
  } else {
    let multiple = ratio.to_int()
    if multiple >= 0 {
      multiple
    } else {
      LARGEST_MULTIPLE - multiple
    }
  }
}

///|
/// Moves the time of the current sequence. If `interval` is given it becomes the
/// one that later steps are compared with.
fn GpsSequences::advance(
  self : GpsSequences,
  step : Int32,
  interval? : Int32,
) -> Unit {
  self.times[self.current] += step.to_int64()
  if interval is Some(interval) {
    self.intervals[self.current] = interval
    self.extremes[self.current] = 0
  }
}

///|
fn[C : @coder.Coder] GpsSequences::code_multiple(
  self : GpsSequences,
  coder : C,
  code : Int32,
  step : Int32,
) -> Unit {
  let current = self.current
  let interval = self.intervals[current]
  let multiple = if code <= LARGEST_MULTIPLE {
    code
  } else {
    LARGEST_MULTIPLE - code
  }
  let context = match multiple {
    LEAST_MULTIPLE => 6
    _..<0 => 5
    0 => 7
    1 => 1
    2..<10 => 2
    LARGEST_MULTIPLE => 4
    _ => 3
  }
  let step = self.difference.code(coder, interval * multiple, step, context~)
  match multiple {
    1 => self.extremes[current] = 0
    0 | LEAST_MULTIPLE | LARGEST_MULTIPLE => {
      self.extremes[current] += 1
      if self.extremes[current] > 3 {
        self.advance(step, interval=step)
        return
      }
    }
    _ => ()
  }
  self.advance(step)
}

///|
/// Replaces the oldest sequence by one that starts with the time `now`.
fn[C : @coder.Coder] GpsSequences::code_new_sequence(
  self : GpsSequences,
  coder : C,
  now : Int64,
) -> Unit {
  let high = self.difference.code(
    coder,
    (self.times[self.current] >> 32).to_int(),
    (now >> 32).to_int(),
    context=8,
  )
  let low = @coder.code_word(coder, now.to_int().reinterpret_as_uint())
  self.newest = (self.newest + 1) & 3
  self.current = self.newest
  self.times[self.current] = @coder.join_words(high.reinterpret_as_uint(), low)
  self.intervals[self.current] = 0
  self.extremes[self.current] = 0
}
