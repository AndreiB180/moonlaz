///|
/// In formats 6 to 10 each field is a code of its own, a layer, so that readers can
/// skip the fields they do not need. A field that never changes within a chunk has
/// an empty layer.
priv struct Layer[C] {
  coder : C
  /// When encoding: whether the field changed so far, that is, whether the layer
  /// will be stored. When decoding: whether there is a layer to decode.
  mut active : Bool
}

///|
/// The layers of the core item, in the order of the file.
const RETURNS_XY : Int32 = 0

///|
const HEIGHT : Int32 = 1

///|
const CLASS : Int32 = 2

///|
const FLAGS : Int32 = 3

///|
const INTENSITY : Int32 = 4

///|
const ANGLE : Int32 = 5

///|
const USER : Int32 = 6

///|
const SOURCE : Int32 = 7

///|
const TIME : Int32 = 8

///|
const CORE_LAYERS : Int32 = 9

///|
/// Whether the next value is part of the layer. If not, the field keeps its last
/// value. An encoder has to say whether the value differs from the last one.
fn[C : @coder.Coder] Layer::covers(self : Layer[C], differs : Bool) -> Bool {
  if C::decodes() {
    self.active
  } else {
    // unchanged values have to be coded, too: others may follow
    self.active = self.active || differs
    true
  }
}

///|
/// Number of scanner channels. Points of different channels are interleaved, and
/// each channel is predicted from its own past.
const CHANNELS : Int32 = 4

///|
/// A field other than the core item, with one past per channel.
priv struct ChannelField[V, M] {
  /// Last value of each channel that occurred, else `None`.
  last : FixedArray[V?]
  models : FixedArray[M?]
  /// The value to encode; meaningless when decoding.
  now : V
  mut channel : Int32
  /// Version 3 has an oversight that became part of the format: at the first point
  /// after a change of the channel, the last value of the previous channel is used
  /// (and replaced), unless the channel is new. Version 4 corrects this.
  corrected : Bool
  new_models : () -> M
}

///|
/// The value of a `ChannelField`.
priv trait Value {
  fn new() -> Self
  fn load(Self, FixedArray[Byte], Int32) -> Unit
  fn store(Self, FixedArray[Byte], Int32) -> Unit
  fn assign(Self, Self) -> Unit
  /// Whether the change from one value to the other must be stored.
  fn differs(Self, Self) -> Bool
}

///|
/// The first point of a chunk, which is stored as it is.
priv struct FirstPoint {
  record : FixedArray[Byte]
  at : Int32
  channel : Int32
}

///|
/// Starts a chunk. `offset` is the place of the field in the record.
fn[V : Value, M] ChannelField::new(
  first : FirstPoint,
  offset : Int32,
  version : Int32,
  new_models : () -> M,
) -> ChannelField[V, M] {
  let value = V::new()
  value.load(first.record, first.at + offset)
  let last : FixedArray[V?] = FixedArray::make(CHANNELS, None)
  last[first.channel] = Some(value)
  {
    last,
    models: FixedArray::make(CHANNELS, None),
    now: V::new(),
    channel: first.channel,
    corrected: version >= 4,
    new_models,
  }
}

///|
/// Makes `channel` the current one and returns the value that the next one has to be
/// compared with. The caller updates it.
fn[V : Value, M] ChannelField::last_for(
  self : ChannelField[V, M],
  channel : Int32,
) -> V {
  let previous = self.last[self.channel].unwrap()
  if channel == self.channel {
    return previous
  }
  self.channel = channel
  match self.last[channel] {
    Some(last) => if self.corrected { last } else { previous }
    None => {
      let last = V::new()
      last.assign(previous)
      self.last[channel] = Some(last)
      last
    }
  }
}

///|
fn[V, M] ChannelField::current_models(self : ChannelField[V, M]) -> M {
  match self.models[self.channel] {
    Some(models) => models
    None => {
      let models = (self.new_models)()
      self.models[self.channel] = Some(models)
      models
    }
  }
}

///|
/// Codes one point. `code` updates its third argument from its fourth.
fn[C : @coder.Coder, V : Value, M] ChannelField::code(
  self : ChannelField[V, M],
  layer : Layer[C],
  channel : Int32,
  record : FixedArray[Byte],
  at : Int32,
  code : (M, C, V, V) -> Unit,
) -> Unit {
  let last = self.last_for(channel)
  let now = self.now
  if !C::decodes() {
    now.load(record, at)
  }
  if layer.covers(!C::decodes() && last.differs(now)) {
    code(self.current_models(), layer.coder, last, now)
  }
  if C::decodes() {
    last.store(record, at)
  }
}
