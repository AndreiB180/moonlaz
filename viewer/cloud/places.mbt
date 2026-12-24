///|
/// Position of the intensity in the point records of all formats. The coordinates
/// come before it, four bytes each.
const INTENSITY_AT : Int32 = 12

///|
/// Where the other fields are that can be shown.
priv struct Places {
  class_at : Int32
  class_mask : Int32
  /// Red, green and blue, two bytes each.
  color_at : Int32?
}

///|
fn Places::of(format : Int32, record_size~ : Int32) -> Places raise Problem {
  let standard = @laz.LazVlr::for_format(format) catch {
    _ => raise Unsupported
  }
  guard record_size >= standard.record_size() else { raise Damaged }
  let color_at = match format {
    2 => Some(20)
    3 | 5 => Some(28)
    7 | 8 | 10 => Some(30)
    _ => None
  }
  if format < 6 {
    // the upper three bits are flags
    { class_at: 15, class_mask: 31, color_at, }
  } else {
    { class_at: 16, class_mask: 255, color_at, }
  }
}
