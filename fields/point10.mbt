///|
/// The core of a point in formats 0 to 5. All fields but the coordinates are
/// kept as unsigned numbers; the scan angle is signed in the file format, which
/// makes no difference to arithmetic modulo 256.
priv struct Point10 {
  mut x : Int32
  mut y : Int32
  mut z : Int32
  mut intensity : Int32
  /// Return number (bits 0 to 2), number of returns (3 to 5), scan direction (6),
  /// edge of the flight line (7).
  mut returns : Int32
  mut class : Int32
  mut angle : Int32
  mut user : Int32
  mut source : Int32
}

///|
fn Point10::Point10() -> Point10 {
  {
    x: 0,
    y: 0,
    z: 0,
    intensity: 0,
    returns: 0,
    class: 0,
    angle: 0,
    user: 0,
    source: 0,
  }
}

///|
fn Point10::load(self : Point10, from : FixedArray[Byte], at : Int32) -> Unit {
  self.x = load_int(from, at)
  self.y = load_int(from, at + 4)
  self.z = load_int(from, at + 8)
  self.intensity = load_uint16(from, at + 12)
  self.returns = from[at + 14].to_int()
  self.class = from[at + 15].to_int()
  self.angle = from[at + 16].to_int()
  self.user = from[at + 17].to_int()
  self.source = load_uint16(from, at + 18)
}

///|
fn Point10::store(self : Point10, to : FixedArray[Byte], at : Int32) -> Unit {
  store_int(to, at, self.x)
  store_int(to, at + 4, self.y)
  store_int(to, at + 8, self.z)
  store_uint16(to, at + 12, self.intensity)
  to[at + 14] = self.returns.to_byte()
  to[at + 15] = self.class.to_byte()
  to[at + 16] = self.angle.to_byte()
  to[at + 17] = self.user.to_byte()
  store_uint16(to, at + 18, self.source)
}

///|
/// Version 1: every field is predicted from the previous point.
priv struct Point10V1 {
  last : Point10
  /// The point to encode; meaningless when decoding.
  now : Point10
  /// The last three steps in x and y, in a ring.
  x_steps : FixedArray[Int32]
  y_steps : FixedArray[Int32]
  mut oldest : Int32
  x : @coder.IntegerCodec
  y : @coder.IntegerCodec
  z : @coder.IntegerCodec
  intensity : @coder.IntegerCodec
  angle : @coder.IntegerCodec
  source : @coder.IntegerCodec
  changes : @coder.SymbolModel
  returns : @coder.SymbolModels
  class : @coder.SymbolModels
  user : @coder.SymbolModels
}

///|
fn Point10V1::Point10V1(for_decoding~ : Bool) -> Point10V1 {
  {
    last: Point10(),
    now: Point10(),
    x_steps: FixedArray::make(3, 0),
    y_steps: FixedArray::make(3, 0),
    oldest: 0,
    x: IntegerCodec(bits=32, for_decoding~),
    y: IntegerCodec(bits=32, contexts=20, for_decoding~),
    z: IntegerCodec(bits=32, contexts=20, for_decoding~),
    intensity: IntegerCodec(bits=16, for_decoding~),
    angle: IntegerCodec(bits=8, contexts=2, for_decoding~),
    source: IntegerCodec(bits=16, for_decoding~),
    changes: SymbolModel(64, for_decoding~),
    returns: SymbolModels(256, 256, for_decoding~),
    class: SymbolModels(256, 256, for_decoding~),
    user: SymbolModels(256, 256, for_decoding~),
  }
}

///|
fn median_of_three(v : FixedArray[Int32]) -> Int32 {
  let low = v[0].min(v[1])
  let high = v[0].max(v[1])
  v[2].max(low).min(high)
}

///|
fn[C : @coder.Coder] Point10V1::code(
  self : Point10V1,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  let { last, now, x_steps, y_steps, .. } = self
  if !C::decodes() {
    now.load(record, at)
  }
  let dx = self.x.code(coder, median_of_three(x_steps), now.x - last.x)
  let size = self.x.last_size()
  let dy = self.y.code(
    coder,
    median_of_three(y_steps),
    now.y - last.y,
    context=size.min(19),
  )
  x_steps[self.oldest] = dx
  y_steps[self.oldest] = dy
  self.oldest = (self.oldest + 1) % 3
  let size = (size + self.y.last_size()) / 2
  last.x += dx
  last.y += dy
  last.z = self.z.code(coder, last.z, now.z, context=size.min(19))
  let changes = coder.symbol(
    self.changes,
    changed(last.intensity, now.intensity, 32) |
    changed(last.returns, now.returns, 16) |
    changed(last.class, now.class, 8) |
    changed(last.angle, now.angle, 4) |
    changed(last.user, now.user, 2) |
    changed(last.source, now.source, 1),
  )
  if (changes & 32) != 0 {
    last.intensity = self.intensity.code(coder, last.intensity, now.intensity)
  }
  if (changes & 16) != 0 {
    last.returns = coder.symbol(self.returns.at(last.returns), now.returns)
  }
  if (changes & 8) != 0 {
    last.class = coder.symbol(self.class.at(last.class), now.class)
  }
  if (changes & 4) != 0 {
    let context = if size < 3 { 1 } else { 0 }
    last.angle = self.angle.code(coder, last.angle, now.angle, context~)
  }
  if (changes & 2) != 0 {
    last.user = coder.symbol(self.user.at(last.user), now.user)
  }
  if (changes & 1) != 0 {
    last.source = self.source.code(coder, last.source, now.source)
  }
  if C::decodes() {
    last.store(record, at)
  }
}

///|
/// Version 2: coordinates and intensity are predicted from points with a similar
/// position in their pulse.
priv struct Point10V2 {
  last : Point10
  /// The point to encode; meaningless when decoding.
  now : Point10
  /// By pulse class.
  last_intensity : FixedArray[Int32]
  x_steps : FixedArray[RunningMedian]
  y_steps : FixedArray[RunningMedian]
  /// By height class.
  last_z : FixedArray[Int32]
  x : @coder.IntegerCodec
  y : @coder.IntegerCodec
  z : @coder.IntegerCodec
  intensity : @coder.IntegerCodec
  source : @coder.IntegerCodec
  changes : @coder.SymbolModel
  returns : @coder.SymbolModels
  class : @coder.SymbolModels
  angle : @coder.SymbolModels
  user : @coder.SymbolModels
}

///|
fn Point10V2::Point10V2(for_decoding~ : Bool) -> Point10V2 {
  {
    last: Point10(),
    now: Point10(),
    last_intensity: FixedArray::make(16, 0),
    x_steps: FixedArray::makei(16, _ => RunningMedian()),
    y_steps: FixedArray::makei(16, _ => RunningMedian()),
    last_z: FixedArray::make(8, 0),
    x: IntegerCodec(bits=32, contexts=2, for_decoding~),
    y: IntegerCodec(bits=32, contexts=22, for_decoding~),
    z: IntegerCodec(bits=32, contexts=20, for_decoding~),
    intensity: IntegerCodec(bits=16, contexts=4, for_decoding~),
    source: IntegerCodec(bits=16, for_decoding~),
    changes: SymbolModel(64, for_decoding~),
    returns: SymbolModels(256, 256, for_decoding~),
    class: SymbolModels(256, 256, for_decoding~),
    angle: SymbolModels(2, 256, for_decoding~),
    user: SymbolModels(256, 256, for_decoding~),
  }
}

///|
fn[C : @coder.Coder] Point10V2::code(
  self : Point10V2,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  let { last, now, .. } = self
  if !C::decodes() {
    now.load(record, at)
  }
  // the intensity is compared with the last one of the pulse class instead
  let now_class = pulse_classes[now.returns & 0x3f]
  let changes = coder.symbol(
    self.changes,
    changed(last.returns, now.returns, 32) |
    changed(self.last_intensity[now_class], now.intensity, 16) |
    changed(last.class, now.class, 8) |
    changed(last.angle, now.angle, 4) |
    changed(last.user, now.user, 2) |
    changed(last.source, now.source, 1),
  )
  if (changes & 32) != 0 {
    last.returns = coder.symbol(self.returns.at(last.returns), now.returns)
  }
  let pulse_class = pulse_classes[last.returns & 0x3f]
  last.intensity = self.last_intensity[pulse_class]
  if (changes & 16) != 0 {
    last.intensity = self.intensity.code(
      coder,
      last.intensity,
      now.intensity,
      context=pulse_class.min(3),
    )
    self.last_intensity[pulse_class] = last.intensity
  }
  if (changes & 8) != 0 {
    last.class = coder.symbol(self.class.at(last.class), now.class)
  }
  if (changes & 4) != 0 {
    let direction = (last.returns >> 6) & 1
    last.angle = code_byte(
      coder,
      self.angle.at(direction),
      last.angle,
      now.angle,
    )
  }
  if (changes & 2) != 0 {
    last.user = coder.symbol(self.user.at(last.user), now.user)
  }
  if (changes & 1) != 0 {
    last.source = self.source.code(coder, last.source, now.source)
  }
  let number = last.returns & 7
  let returns = (last.returns >> 3) & 7
  let single = if returns == 1 { 1 } else { 0 }
  let steps = self.x_steps[pulse_class]
  let dx = self.x.code(coder, steps.get(), now.x - last.x, context=single)
  steps.add(dx)
  last.x += dx
  let steps = self.y_steps[pulse_class]
  let context = single + even_up_to(self.x.last_size(), 20)
  let dy = self.y.code(coder, steps.get(), now.y - last.y, context~)
  steps.add(dy)
  last.y += dy
  let size = (self.x.last_size() + self.y.last_size()) / 2
  let context = single + even_up_to(size, 18)
  let height = height_class(returns, number)
  last.z = self.z.code(coder, self.last_z[height], now.z, context~)
  self.last_z[height] = last.z
  if C::decodes() {
    last.store(record, at)
  }
}

///|
/// The largest even number that exceeds neither argument; `limit` is even.
fn even_up_to(n : Int32, limit : Int32) -> Int32 {
  n.min(limit) & -2
}
