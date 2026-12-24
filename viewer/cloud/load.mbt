///|
/// The points that are drawn, and what is known about the file.
pub(all) struct Cloud {
  report : Report
  /// `report.shown` records of `RECORD_SIZE` bytes.
  points : Bytes
}

///|
/// Number of points that are decompressed at a time.
const PORTION : Int32 = 50000

///|
/// Reads a LAS or LAZ file. All points are counted and measured, at most `limit` of
/// them are kept to be drawn.
///
/// `clock` gives the time in seconds. `progress` is called every now and then with a
/// number between 0 and 1.
pub fn load(
  data : BytesView,
  limit~ : Int32,
  clock~ : () -> Double,
  progress~ : (Double) -> Unit,
) -> Cloud raise Problem {
  let file = @las.LasFile::parse(data) catch {
    error => raise Problem::of_las(error)
  }
  let { record_size, offset, .. } = file
  let places = Places::of(file.format, record_size~)
  guard is_usable(file.scale.0, file.origin.0) &&
    is_usable(file.scale.1, file.origin.1) &&
    is_usable(file.scale.2, file.origin.2) else {
    raise Damaged
  }
  guard file.count > 0 else { raise NoPoints }
  // there is no room for more points in a file of this size
  guard file.count <= 0x7fffffff else { raise Damaged }
  let count = file.count.to_int()
  // other fields are not decompressed if the format allows to skip them
  let reader = file.reader(fields=[Z, Classification, Intensity, Rgb])
  if reader is None {
    let present = (data.length() - offset) / record_size
    guard present >= count else { raise DamagedAt(present) }
  }
  let statistics = Statistics()
  let sample = Sample(count~, limit~)
  let mut seconds = 0.0
  for first = 0; first < count; first = first + PORTION {
    let length = PORTION.min(count - first)
    let points = match reader {
      Some(reader) => {
        let start = clock()
        let points = reader.read(length) catch {
          error => raise Problem::of_laz(error)
        }
        seconds += clock() - start
        points[:]
      }
      None => {
        let start = offset + first * record_size
        data[start:start + length * record_size]
      }
    }
    statistics.add(points, record_size, places)
    sample.add(points, first, record_size, places)
    progress((first + length).to_double() / count.to_double())
  }
  let seconds = if reader is None { None } else { Some(seconds) }
  finish(file, statistics, sample, seconds)
}

///|
fn finish(
  file : @las.LasFile,
  statistics : Statistics,
  sample : Sample,
  seconds : Double?,
) -> Cloud {
  let scale = [file.scale.0, file.scale.1, file.scale.2]
  let origin = [file.origin.0, file.origin.1, file.origin.2]
  let ends = Array::makei(3, axis => {
    let a = statistics.low[axis].to_double() * scale[axis] + origin[axis]
    let b = statistics.high[axis].to_double() * scale[axis] + origin[axis]
    // a scale can be negative
    (a.min(b), a.max(b))
  })
  let heights = sample.range((points, at) => load_int(points, at + 8))
  let intensities = sample.range((points, at) => {
    load_uint16(points, at + INTENSITY_AT)
  })
  let modes : Array[Mode] = []
  if sample.uses(COLOR_AT, COLOR_AT + 6) {
    modes.push(Color)
  }
  modes.push(Height)
  if sample.uses(CLASS_AT, CLASS_AT + 1) {
    modes.push(Class)
  }
  if sample.uses(INTENSITY_AT, INTENSITY_AT + 2) {
    modes.push(Intensity)
  }
  for axis in 0..<3 {
    let low = statistics.low[axis].to_double()
    let high = statistics.high[axis].to_double()
    sample.center(axis, (low + high) / 2, scale[axis])
  }
  fn height(value : Int32) {
    value.to_double() * scale[2] + origin[2]
  }

  let report = {
    format: file.format,
    count: file.count.to_int(),
    shown: sample.thinning.shown,
    scale: file.scale,
    low: (ends[0].0, ends[1].0, ends[2].0),
    high: (ends[0].1, ends[1].1, ends[2].1),
    classes: [
      for code, count in statistics.classes if count > 0 => (code, count)
    ],
    modes,
    heights: (height(heights.0), height(heights.1)),
    intensities: (intensities.0.to_double(), intensities.1.to_double()),
    seconds,
  }
  { report, points: sample.points.unsafe_reinterpret_as_bytes(), }
}

///|
/// Whether all coordinates in a file are different numbers of a reasonable size. In a
/// damaged header, the scale and the origin can be anything.
fn is_usable(scale : Double, origin : Double) -> Bool {
  // this is also false if one of them is not a number
  scale != 0 && scale.abs() * 2147483648 + origin.abs() < 1.0e30
}
