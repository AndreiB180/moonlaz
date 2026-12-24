///|
/// Bytes per point in `Cloud::points`: x, y and z relative to the middle of the cloud
/// as 32-bit floating-point numbers, ready for the graphics card; intensity, red,
/// green and blue with two bytes each; the class with one; three unused ones.
pub const RECORD_SIZE : Int32 = 24

///|
const COLOR_AT : Int32 = 14

///|
const CLASS_AT : Int32 = 20

///|
/// The points to be drawn. Until all are there, the coordinates are integers as in
/// the file.
priv struct Sample {
  points : FixedArray[Byte]
  thinning : Thinning
  /// The index in the file of the next point to be kept.
  mut next : Int32?
  /// Where it will be stored.
  mut at : Int32
}

///|
fn Sample::Sample(count~ : Int32, limit~ : Int32) -> Sample {
  let thinning = Thinning(count~, limit~)
  {
    points: FixedArray::make(thinning.shown * RECORD_SIZE, 0),
    thinning,
    next: thinning.next(),
    at: 0,
  }
}

///|
/// Keeps some of the given points, the first of which has the index `first`.
fn Sample::add(
  self : Sample,
  points : BytesView,
  first : Int32,
  record_size : Int32,
  places : Places,
) -> Unit {
  let end = first + points.length() / record_size
  while self.next is Some(index) && index < end {
    let from = (index - first) * record_size
    let to = self.at
    self.points.blit_from_bytesview(to, points[from:from + INTENSITY_AT + 2])
    if places.color_at is Some(at) {
      self.points.blit_from_bytesview(
        to + COLOR_AT,
        points[from + at:from + at + 6],
      )
    }
    let class = points[from + places.class_at].to_int() & places.class_mask
    self.points[to + CLASS_AT] = class.to_byte()
    self.at += RECORD_SIZE
    self.next = self.thinning.next()
  }
}

///|
/// Turns the coordinate number `axis` of all points into its distance from `middle`.
fn Sample::center(
  self : Sample,
  axis : Int32,
  middle : Double,
  scale : Double,
) -> Unit {
  let points = self.points.unsafe_reinterpret_as_bytes()
  for at = 4 * axis; at < points.length(); at = at + RECORD_SIZE {
    let distance = (load_int(points, at).to_double() - middle) * scale
    let bits = Float::from_double(distance).reinterpret_as_uint()
    for i in 0..<4 {
      self.points[at + i] = (bits >> (8 * i)).to_byte()
    }
  }
}

///|
/// The range of a field without the lowest and the highest hundredth of the values,
/// so that a few stray points do not use up the colors. Some thousand points are
/// enough to find it.
fn Sample::range(
  self : Sample,
  field : (BytesView, Int32) -> Int32,
) -> (Int32, Int32) {
  let count = self.points.length() / RECORD_SIZE
  let step = 1 + count / 10000
  let points = self.points.unsafe_reinterpret_as_bytes()
  let values = Array::makei((count + step - 1) / step, i => {
    field(points, i * step * RECORD_SIZE)
  })
  values.sort()
  let margin = values.length() / 100
  (values[margin], values[values.length() - 1 - margin])
}

///|
/// Whether a field is not 0 in all points.
fn Sample::uses(self : Sample, from : Int32, to : Int32) -> Bool {
  for at = 0; at < self.points.length(); at = at + RECORD_SIZE {
    for i in from..<to {
      if self.points[at + i] != 0 {
        return true
      }
    }
  }
  false
}
