///|
/// State of the coding of one item of formats 0 to 5.
priv enum PointwiseItem {
  Point10V1(Point10V1)
  Point10V2(Point10V2)
  GpsV1(GpsTimeV1)
  GpsV2(GpsSequences)
  RgbV1(RgbV1)
  RgbV2(last~ : FixedArray[Int32], RgbModels)
  Wave(WavepacketV1)
  Extra(ExtraBytes)
}

///|
fn PointwiseItem::new(item : Item, for_decoding~ : Bool) -> PointwiseItem {
  let first_version = item.version == 1
  match item.kind {
    Point10 if first_version => Point10V1(Point10V1(for_decoding~))
    Point10 => Point10V2(Point10V2(for_decoding~))
    GpsTime if first_version => GpsV1(GpsTimeV1(for_decoding~))
    GpsTime => GpsV2(GpsSequences(0, has_same=true, for_decoding~))
    Rgb12 if first_version => RgbV1(RgbV1(for_decoding~))
    Rgb12 => RgbV2(last=FixedArray::make(3, 0), RgbModels(for_decoding~))
    // there is only one version, but some files say 2
    WavePacket13 =>
      Wave({
        last: Wavepacket(),
        now: Wavepacket(),
        models: WavepacketModels(for_decoding~),
      })
    Byte(count) => Extra(ExtraBytes(count, item.version, for_decoding~))
    // excluded by `Layout`
    Point14 | Rgb14 | RgbNir14 | WavePacket14 | Byte14(_) => panic()
  }
}

///|
/// Takes the first point of a chunk, which is stored as it is.
fn PointwiseItem::start(
  self : PointwiseItem,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  match self {
    Point10V1(item) => item.last.load(record, at)
    Point10V2(item) => item.last.load(record, at)
    GpsV1(item) => item.last = load_int64(record, at)
    GpsV2(item) => item.times[0] = load_int64(record, at)
    RgbV1(item) => load_rgb(item.last, record, at)
    RgbV2(last~, _) => load_rgb(last, record, at)
    Wave(item) => item.last.load(record, at)
    Extra(item) =>
      for i in 0..<item.last.length() {
        item.last[i] = record[at + i].to_int()
      }
  }
}

///|
fn[C : @coder.Coder] PointwiseItem::code(
  self : PointwiseItem,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
  rgb : FixedArray[Int32],
) -> Unit {
  match self {
    Point10V1(item) => item.code(coder, record, at)
    Point10V2(item) => item.code(coder, record, at)
    GpsV1(item) => item.code(coder, record, at)
    GpsV2(item) => {
      let now = if C::decodes() { 0L } else { load_int64(record, at) }
      let time = item.code(coder, now)
      if C::decodes() {
        store_int64(record, at, time)
      }
    }
    RgbV1(item) =>
      code_rgb(coder, record, at, item.last, rgb, () => item.code(coder, rgb))
    RgbV2(last~, models) =>
      code_rgb(coder, record, at, last, rgb, () => models.code(coder, last, rgb))
    Wave({ last, now, models, }) => {
      if !C::decodes() {
        now.load(record, at)
      }
      models.code(coder, last, now)
      if C::decodes() {
        last.store(record, at)
      }
    }
    Extra(item) => item.code(coder, record, at)
  }
}

///|
/// Loads the color into `now` before `code` or stores it from `last` after it.
fn[C : @coder.Coder] code_rgb(
  _coder : C,
  record : FixedArray[Byte],
  at : Int32,
  last : FixedArray[Int32],
  now : FixedArray[Int32],
  code : () -> Unit,
) -> Unit {
  if !C::decodes() {
    load_rgb(now, record, at)
  }
  code()
  if C::decodes() {
    store_rgb(last, record, at)
  }
}
