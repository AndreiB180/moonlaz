///|
/// A group of fields that is compressed as a unit. A point record is a sequence
/// of items; the point format decides which ones.
#derive(Eq, Debug)
pub(all) enum ItemKind {
  /// Coordinates, intensity, returns, classification, … of formats 0 to 5.
  Point10
  GpsTime
  Rgb12
  WavePacket13
  /// Extra bytes at the end of formats 0 to 5.
  Byte(Int32)
  /// The core of formats 6 to 10, including the GPS time.
  Point14
  Rgb14
  RgbNir14
  WavePacket14
  /// Extra bytes at the end of formats 6 to 10.
  Byte14(Int32)
}

///|
/// An item and the version of its compression scheme.
#derive(Eq, Debug)
pub(all) struct Item {
  kind : ItemKind
  version : Int32
}

///|
/// Number of bytes in the point record.
pub fn ItemKind::size(self : ItemKind) -> Int32 {
  match self {
    Point10 => 20
    GpsTime => 8
    Rgb12 | Rgb14 => 6
    WavePacket13 | WavePacket14 => 29
    Point14 => 30
    RgbNir14 => 8
    Byte(count) | Byte14(count) => count
  }
}

///|
/// The code that stands for the kind in the laszip record.
pub fn ItemKind::code(self : ItemKind) -> Int32 {
  match self {
    Byte(_) => 0
    Point10 => 6
    GpsTime => 7
    Rgb12 => 8
    WavePacket13 => 9
    Point14 => 10
    Rgb14 => 11
    RgbNir14 => 12
    WavePacket14 => 13
    Byte14(_) => 14
  }
}

///|
/// The kind with a code; `size` is needed for extra bytes only.
pub fn ItemKind::from_code(code : Int32, size~ : Int32) -> ItemKind? {
  match code {
    0 => Some(Byte(size))
    6 => Some(Point10)
    7 => Some(GpsTime)
    8 => Some(Rgb12)
    9 => Some(WavePacket13)
    10 => Some(Point14)
    11 => Some(Rgb14)
    12 => Some(RgbNir14)
    13 => Some(WavePacket14)
    14 => Some(Byte14(size))
    _ => None
  }
}
