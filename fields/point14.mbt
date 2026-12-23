///|
/// The core of a point in formats 6 to 10. All fields but the coordinates and the
/// time are kept as unsigned numbers.
priv struct Point14 {
  mut x : Int32
  mut y : Int32
  mut z : Int32
  mut intensity : Int32
  /// Return number.
  mut number : Int32
  /// Number of returns.
  mut returns : Int32
  /// Classification flags (bits 0 to 3), scan direction (4), edge of the flight
  /// line (5).
  mut flags : Int32
  mut channel : Int32
  mut class : Int32
  mut user : Int32
  mut angle : Int32
  mut source : Int32
  mut time : Int64
  /// Whether the time differs from the point before. Not part of the record.
  mut time_changed : Bool
}

///|
fn Point14::Point14() -> Point14 {
  {
    x: 0,
    y: 0,
    z: 0,
    intensity: 0,
    number: 0,
    returns: 0,
    flags: 0,
    channel: 0,
    class: 0,
    user: 0,
    angle: 0,
    source: 0,
    time: 0,
    time_changed: false,
  }
}

///|
fn Point14::load(self : Point14, from : FixedArray[Byte], at : Int32) -> Unit {
  self.x = load_int(from, at)
  self.y = load_int(from, at + 4)
  self.z = load_int(from, at + 8)
  self.intensity = load_uint16(from, at + 12)
  let returns = from[at + 14].to_int()
  self.number = returns & 15
  self.returns = returns >> 4
  let flags = from[at + 15].to_int()
  self.flags = (flags & 15) | ((flags >> 2) & 0x30)
  self.channel = (flags >> 4) & 3
  self.class = from[at + 16].to_int()
  self.user = from[at + 17].to_int()
  self.angle = load_uint16(from, at + 18)
  self.source = load_uint16(from, at + 20)
  self.time = load_int64(from, at + 22)
}

///|
fn Point14::store(self : Point14, to : FixedArray[Byte], at : Int32) -> Unit {
  store_int(to, at, self.x)
  store_int(to, at + 4, self.y)
  store_int(to, at + 8, self.z)
  store_uint16(to, at + 12, self.intensity)
  to[at + 14] = (self.number | (self.returns << 4)).to_byte()
  let flags = (self.flags & 15) |
    (self.channel << 4) |
    ((self.flags & 0x30) << 2)
  to[at + 15] = flags.to_byte()
  to[at + 16] = self.class.to_byte()
  to[at + 17] = self.user.to_byte()
  store_uint16(to, at + 18, self.angle)
  store_uint16(to, at + 20, self.source)
  store_int64(to, at + 22, self.time)
}

///|
/// What is known about one scanner channel.
priv struct ChannelState {
  last : Point14
  /// By echo class and whether the time changed.
  last_intensity : FixedArray[Int32]
  /// By pulse class and whether the time changed.
  x_steps : FixedArray[RunningMedian]
  y_steps : FixedArray[RunningMedian]
  /// By height class.
  last_z : FixedArray[Int32]
  times : GpsSequences
  x : @coder.IntegerCodec
  y : @coder.IntegerCodec
  z : @coder.IntegerCodec
  intensity : @coder.IntegerCodec
  angle : @coder.IntegerCodec
  source : @coder.IntegerCodec
  changes : @coder.SymbolModels
  channel : @coder.SymbolModel
  returns : @coder.SymbolModels
  number : @coder.SymbolModels
  number_same_time : @coder.SymbolModel
  class : @coder.SymbolModels
  flags : @coder.SymbolModels
  user : @coder.SymbolModels
}

///|
/// Starts a channel. `last` is the last point of any channel.
fn ChannelState::new(last : Point14, for_decoding~ : Bool) -> ChannelState {
  {
    last: { ..last, time_changed: false, },
    last_intensity: FixedArray::make(8, last.intensity),
    x_steps: FixedArray::makei(12, _ => RunningMedian()),
    y_steps: FixedArray::makei(12, _ => RunningMedian()),
    last_z: FixedArray::make(8, last.z),
    times: GpsSequences(last.time, has_same=false, for_decoding~),
    x: IntegerCodec(bits=32, contexts=2, for_decoding~),
    y: IntegerCodec(bits=32, contexts=22, for_decoding~),
    z: IntegerCodec(bits=32, contexts=20, for_decoding~),
    intensity: IntegerCodec(bits=16, contexts=4, for_decoding~),
    angle: IntegerCodec(bits=16, contexts=2, for_decoding~),
    source: IntegerCodec(bits=16, for_decoding~),
    changes: SymbolModels(8, 128, for_decoding~),
    channel: SymbolModel(3, for_decoding~),
    returns: SymbolModels(16, 16, for_decoding~),
    number: SymbolModels(16, 16, for_decoding~),
    number_same_time: SymbolModel(13, for_decoding~),
    class: SymbolModels(64, 256, for_decoding~),
    flags: SymbolModels(64, 64, for_decoding~),
    user: SymbolModels(64, 256, for_decoding~),
  }
}

///|
/// Bits of the change mask. The two lowest bits are the change of the return
/// number: 0 for none, 1 for the next, 2 for the previous, 3 for any other.
const CHANNEL_CHANGED : Int32 = 64

///|
const SOURCE_CHANGED : Int32 = 32

///|
const TIME_CHANGED : Int32 = 16

///|
const ANGLE_CHANGED : Int32 = 8

///|
const RETURNS_CHANGED : Int32 = 4

///|
/// The original compares times as floating-point numbers. As in
/// `Wavepacket::differs`, a NaN is therefore always new, and -0.0 is told from 0.0
/// although the original does not and loses the sign.
fn time_differs(last : Int64, now : Int64) -> Bool {
  last != now || (now & 0x7fffffffffffffffL) > 0x7ff0000000000000L
}

///|
/// The change mask without `CHANNEL_CHANGED`.
fn Point14::changes_to(self : Point14, now : Point14) -> Int32 {
  let number = match (now.number - self.number) & 15 {
    0 => 0
    1 => 1
    15 => 2
    _ => 3
  }
  let time = if time_differs(self.time, now.time) { TIME_CHANGED } else { 0 }
  number |
  time |
  changed(self.source, now.source, SOURCE_CHANGED) |
  changed(self.angle, now.angle, ANGLE_CHANGED) |
  changed(self.returns, now.returns, RETURNS_CHANGED)
}

///|
priv struct Point14Field {
  channels : FixedArray[ChannelState?]
  mut channel : Int32
  /// The point to encode; meaningless when decoding.
  now : Point14
  corrected : Bool
  for_decoding : Bool
}

///|
fn Point14Field::new(
  record : FixedArray[Byte],
  at : Int32,
  version : Int32,
  for_decoding~ : Bool,
) -> Point14Field {
  let now = Point14::Point14()
  now.load(record, at)
  let channels : FixedArray[ChannelState?] = FixedArray::make(CHANNELS, None)
  channels[now.channel] = Some(ChannelState::new(now, for_decoding~))
  {
    channels,
    channel: now.channel,
    now,
    corrected: version >= 4,
    for_decoding,
  }
}

///|
/// Codes one point. Returns the channel to be used for the other fields.
fn[C : @coder.Coder] Point14Field::code(
  self : Point14Field,
  layers : ArrayView[Layer[C]],
  record : FixedArray[Byte],
  at : Int32,
) -> Int32 {
  let now = self.now
  if !C::decodes() {
    now.load(record, at)
  }
  let coder = layers[RETURNS_XY].coder
  let state = self.channels[self.channel].unwrap()
  let mut changes = 0
  if !C::decodes() {
    let reference = match self.channels[now.channel] {
      Some(state) => state.last
      None => state.last
    }
    changes = reference.changes_to(now) |
      changed(self.channel, now.channel, CHANNEL_CHANGED)
  }
  changes = coder.symbol(state.changes.at(state.last.change_context()), changes)
  let state = if (changes & CHANNEL_CHANGED) != 0 {
    let distance = coder.symbol(
      state.channel,
      (now.channel - self.channel - 1) & 3,
    )
    self.switch_to((self.channel + distance + 1) & 3)
  } else {
    state
  }
  state.code_position(layers, now, changes)
  state.code_attributes(layers, now, changes)
  if C::decodes() {
    state.last.store(record, at)
  }
  // Version 3 forgets the channel when it does not change, and the other fields go
  // back to channel 0.
  if self.corrected || (changes & CHANNEL_CHANGED) != 0 {
    self.channel
  } else {
    0
  }
}

///|
fn Point14Field::switch_to(
  self : Point14Field,
  channel : Int32,
) -> ChannelState {
  let state = match self.channels[channel] {
    Some(state) => state
    None => {
      let last = self.channels[self.channel].unwrap().last
      let state = ChannelState::new(last, for_decoding=self.for_decoding)
      state.last.channel = channel
      self.channels[channel] = Some(state)
      state
    }
  }
  self.channel = channel
  state
}

///|
/// Context for the change mask of the next point.
fn Point14::change_context(self : Point14) -> Int32 {
  (if self.number == 1 { 1 } else { 0 }) |
  (if self.number >= self.returns { 2 } else { 0 }) |
  (if self.time_changed { 4 } else { 0 })
}

///|
/// 2 for a first return, plus 1 for a last one.
fn Point14::echo_class(self : Point14) -> Int32 {
  (if self.number == 1 { 2 } else { 0 }) |
  (if self.number >= self.returns { 1 } else { 0 })
}

///|
/// Returns, x, y and z.
fn[C : @coder.Coder] ChannelState::code_position(
  self : ChannelState,
  layers : ArrayView[Layer[C]],
  now : Point14,
  changes : Int32,
) -> Unit {
  let last = self.last
  let coder = layers[RETURNS_XY].coder
  let time_changed = (changes & TIME_CHANGED) != 0
  if (changes & RETURNS_CHANGED) != 0 {
    last.returns = coder.symbol(self.returns.at(last.returns), now.returns)
  }
  last.number = match changes & 3 {
    0 => last.number
    1 => (last.number + 1) & 15
    2 => (last.number - 1) & 15
    _ if time_changed => coder.symbol(self.number.at(last.number), now.number)
    _ => {
      let distance = (now.number - last.number - 2) & 15
      let distance = coder.symbol(self.number_same_time, distance)
      (last.number + distance + 2) & 15
    }
  }
  let pulse_class = pulse_classes14[last.returns * 16 + last.number]
  let steps_index = pulse_class * 2 + (if time_changed { 1 } else { 0 })
  let single = if last.returns == 1 { 1 } else { 0 }
  let steps = self.x_steps[steps_index]
  let dx = self.x.code(coder, steps.get(), now.x - last.x, context=single)
  steps.add(dx)
  last.x += dx
  let steps = self.y_steps[steps_index]
  let context = single + even_up_to(self.x.last_size(), 20)
  let dy = self.y.code(coder, steps.get(), now.y - last.y, context~)
  steps.add(dy)
  last.y += dy
  if layers[HEIGHT].covers(true) {
    let size = (self.x.last_size() + self.y.last_size()) / 2
    let context = single + even_up_to(size, 18)
    let height = height_class(last.returns, last.number)
    last.z = self.z.code(
      layers[HEIGHT].coder,
      self.last_z[height],
      now.z,
      context~,
    )
    self.last_z[height] = last.z
  }
}

///|
/// Everything that is neither returns nor position.
fn[C : @coder.Coder] ChannelState::code_attributes(
  self : ChannelState,
  layers : ArrayView[Layer[C]],
  now : Point14,
  changes : Int32,
) -> Unit {
  let last = self.last
  let echo = last.echo_class()
  let time_changed = (changes & TIME_CHANGED) != 0
  let new_time = if time_changed { 1 } else { 0 }
  if layers[CLASS].covers(last.class != now.class) {
    let context = (last.class & 31) * 2 + (if echo == 3 { 1 } else { 0 })
    last.class = layers[CLASS].coder.symbol(self.class.at(context), now.class)
  }
  if layers[FLAGS].covers(last.flags != now.flags) {
    last.flags = layers[FLAGS].coder.symbol(
      self.flags.at(last.flags),
      now.flags,
    )
  }
  if layers[INTENSITY].covers(last.intensity != now.intensity) {
    let index = echo * 2 + new_time
    last.intensity = self.intensity.code(
      layers[INTENSITY].coder,
      self.last_intensity[index],
      now.intensity,
      context=echo,
    )
    self.last_intensity[index] = last.intensity
  }
  if (changes & ANGLE_CHANGED) != 0 && layers[ANGLE].covers(true) {
    last.angle = self.angle.code(
      layers[ANGLE].coder,
      last.angle,
      now.angle,
      context=new_time,
    )
  }
  if layers[USER].covers(last.user != now.user) {
    last.user = layers[USER].coder.symbol(self.user.at(last.user / 4), now.user)
  }
  if (changes & SOURCE_CHANGED) != 0 && layers[SOURCE].covers(true) {
    last.source = self.source.code(
      layers[SOURCE].coder,
      last.source,
      now.source,
    )
  }
  if time_changed && layers[TIME].covers(true) {
    last.time = self.times.code(layers[TIME].coder, now.time)
  }
  last.time_changed = time_changed
}
