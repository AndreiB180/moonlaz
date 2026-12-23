///|
/// The fields that can be left out when decoding a layered chunk. The coordinates x
/// and y, the returns and the scanner channel are always decoded.
#derive(Eq, Debug)
pub(all) enum Field {
  Z
  Classification
  /// Classification flags, scan direction and edge of the flight line.
  Flags
  Intensity
  ScanAngle
  UserData
  PointSource
  GpsTime
  Rgb
  Nir
  WavePacket
  ExtraBytes
}

///|
/// The kind of field in a layer of the core item.
fn core_field(layer : Int32) -> Field? {
  match layer {
    HEIGHT => Some(Z)
    CLASS => Some(Classification)
    FLAGS => Some(Flags)
    INTENSITY => Some(Intensity)
    ANGLE => Some(ScanAngle)
    USER => Some(UserData)
    SOURCE => Some(PointSource)
    TIME => Some(GpsTime)
    _ => None
  }
}
