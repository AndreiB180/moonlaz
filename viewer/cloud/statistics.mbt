///|
/// What is counted while going through all points.
priv struct Statistics {
  /// The least and the greatest x, y and z as they are stored.
  low : FixedArray[Int32]
  high : FixedArray[Int32]
  classes : FixedArray[Int32]
}

///|
fn Statistics::Statistics() -> Statistics {
  {
    low: FixedArray::make(3, 0x7fffffff),
    high: FixedArray::make(3, -0x80000000),
    classes: FixedArray::make(256, 0),
  }
}

///|
/// Takes some more points into account.
fn Statistics::add(
  self : Statistics,
  points : BytesView,
  record_size : Int32,
  places : Places,
) -> Unit {
  let { class_at, class_mask, .. } = places
  for at = 0; at < points.length(); at = at + record_size {
    for axis in 0..<3 {
      let value = load_int(points, at + 4 * axis)
      if value < self.low[axis] {
        self.low[axis] = value
      }
      if value > self.high[axis] {
        self.high[axis] = value
      }
    }
    self.classes[points[at + class_at].to_int() & class_mask] += 1
  }
}

///|
fn load_int(from : BytesView, at : Int32) -> Int32 {
  from.unsafe_read_uint32_le(at).reinterpret_as_int()
}

///|
fn load_uint16(from : BytesView, at : Int32) -> Int32 {
  from[at].to_int() | (from[at + 1].to_int() << 8)
}
