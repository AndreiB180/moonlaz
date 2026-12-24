///|
fn put(
  to : FixedArray[Byte],
  at : Int32,
  value : UInt64,
  bytes : Int32,
) -> Unit {
  for i in 0..<bytes {
    to[at + i] = (value >> (8 * i)).to_byte()
  }
}

///|
/// A LAS file with nothing but a header and points.
fn las_file(
  format : Int32,
  points : Bytes,
  record_size : Int32,
  scale~ : Double = 0.01,
  origin~ : Double = 5000,
) -> FixedArray[Byte] {
  let modern = format >= 6
  let size = if modern { 375 } else { 227 }
  let count = (points.length() / record_size).to_uint64()
  let file = FixedArray::make(size + points.length(), b'\x00')
  for i, byte in b"LASF" {
    file[i] = byte
  }
  file[24] = 1
  file[25] = if modern { 4 } else { 2 }
  put(file, 94, size.to_uint64(), 2)
  put(file, 96, size.to_uint64(), 4)
  file[104] = format.to_byte()
  put(file, 105, record_size.to_uint64(), 2)
  if modern {
    put(file, 247, count, 8)
  } else {
    put(file, 107, count, 4)
  }
  for axis in 0..<3 {
    put(file, 131 + 8 * axis, scale.reinterpret_as_uint64(), 8)
    put(file, 155 + 8 * axis, origin.reinterpret_as_uint64(), 8)
  }
  file.blit_from_bytes(size, points, 0, points.length())
  file
}

///|
fn compressed(las : FixedArray[Byte]) -> Bytes raise {
  @las.LasFile::parse(Bytes::from_array(las)).to_laz()
}

///|
fn load(
  data : Bytes,
  limit~ : Int32 = 1000000,
) -> @cloud.Cloud raise @cloud.Problem {
  let mut time = 0.0
  fn clock() {
    time += 0.5
    time
  }

  @cloud.load(data, limit~, clock~, progress=_ => ())
}

///|
/// Sizes of the records of the point formats in the LAS specification.
let record_sizes : ReadOnlyArray[Int32] = [
  20, 28, 26, 34, 57, 63, 30, 36, 38, 59, 67,
]

///|
/// Where red, green and blue are in them.
let colors_at : ReadOnlyArray[Int32?] = [
  None,
  None,
  Some(20),
  Some(28),
  None,
  Some(28),
  None,
  Some(30),
  Some(30),
  None,
  Some(30),
]

///|
/// Points like those of a scanner, with three extra bytes.
fn some_points(format : Int32, count : Int32) -> (Bytes, Int32) {
  let points = @conformance.make_points(Random(format), format, 3, count, Scan)
  (points, record_sizes[format] + 3)
}

///|
fn int32(bytes : BytesView, at : Int32) -> Double {
  bytes.unsafe_read_uint32_le(at).reinterpret_as_int().to_double()
}

///|
fn float(bytes : BytesView, at : Int32) -> Double {
  Float::reinterpret_from_uint(bytes.unsafe_read_uint32_le(at)).to_double()
}

///|
test "all point formats, compressed or not" {
  for format in 0..<=10 {
    let count = 3000
    let (points, size) = some_points(format, count)
    let las = las_file(format, points, size)
    for data in [Bytes::from_array(las), compressed(las)] {
      let cloud = load(data)
      let { report, .. } = cloud
      assert_eq(
        (report.format, report.count, report.shown),
        (format, count, count),
      )
      // the clock goes on by half a second whenever it is asked
      let is_compressed = data.length() < las.length()
      assert_eq(report.seconds, if is_compressed { Some(0.5) } else { None })

      // extent and classes, counted in another way
      let low = [report.low.0, report.low.1, report.low.2]
      let high = [report.high.0, report.high.1, report.high.2]
      let middle = []
      for axis in 0..<3 {
        let values = Array::makei(count, i => int32(points, i * size + 4 * axis))
        values.sort()
        let (least, greatest) = (values[0], values[count - 1])
        middle.push((least + greatest) / 2)
        assert_true((low[axis] - (least * 0.01 + 5000)).abs() < 1.0e-6)
        assert_true((high[axis] - (greatest * 0.01 + 5000)).abs() < 1.0e-6)
      }
      fn class_of(i : Int32) {
        if format < 6 {
          points[i * size + 15].to_int() % 32
        } else {
          points[i * size + 16].to_int()
        }
      }

      let classes = [
        for code in 0..<256 if (0).until(count).any(i => class_of(i) == code) => {
          (code, (0).until(count).filter(i => class_of(i) == code).count())
        }
      ]
      assert_eq(report.classes, classes)
      assert_eq(report.modes.contains(Color), colors_at[format] is Some(_))

      // every point
      for i in 0..<count {
        let (from, to) = (i * size, i * @cloud.RECORD_SIZE)
        for axis in 0..<3 {
          let expected = (int32(points, from + 4 * axis) - middle[axis]) * 0.01
          let found = float(cloud.points, to + 4 * axis)
          assert_true((found - expected).abs() <= 1.0e-6 * expected.abs())
        }
        assert_eq(cloud.points[to + 12:to + 14], points[from + 12:from + 14])
        assert_eq(cloud.points[to + 20].to_int(), class_of(i))
        if colors_at[format] is Some(at) {
          let color = points[from + at:from + at + 6]
          assert_eq(cloud.points[to + 14:to + 20], color)
        }
      }
    }
  }
}

///|
test "more points than wanted, in several portions" {
  let (points, size) = some_points(7, 120000)
  let data = compressed(las_file(7, points, size))
  let progress = []
  let all = @cloud.load(data, limit=1000000, clock=() => 0, progress=done => {
    progress.push(done)
  })
  assert_eq(progress, [50000.0 / 120000, 100000.0 / 120000, 1])
  let some = load(data, limit=7000)
  assert_eq((some.report.count, some.report.shown), (120000, 7000))
  assert_eq(some.points.length(), 7000 * @cloud.RECORD_SIZE)
  // what does not depend on the choice
  assert_eq(some.report.classes, all.report.classes)
  assert_eq(some.report.low, all.report.low)
  assert_eq(some.report.high, all.report.high)
  // these are some of the points, in the same order
  let mut at = 0
  for i in 0..<7000 {
    let point = some.points[i * @cloud.RECORD_SIZE:(i + 1) * @cloud.RECORD_SIZE]
    while all.points[at:at + @cloud.RECORD_SIZE] != point {
      at += @cloud.RECORD_SIZE
    }
    at += @cloud.RECORD_SIZE
  }
}

///|
/// What is wrong with a file, if anything.
fn problem(data : FixedArray[Byte]) -> @cloud.Problem? {
  try {
    load(Bytes::from_array(data)) |> ignore
    None
  } catch {
    problem => Some(problem)
  }
}

///|
test "problems" {
  let (points, size) = some_points(3, 100)
  let las = las_file(3, points, size)
  let laz = compressed(las).to_fixedarray()
  fn change(file : FixedArray[Byte], edit : (FixedArray[Byte]) -> Unit) {
    let file = file.copy()
    edit(file)
    problem(file)
  }

  fn start(file : FixedArray[Byte], length : Int32) {
    problem(FixedArray::makei(length, i => file[i]))
  }

  debug_inspect(
    [
      problem([]),
      problem([80, 75, 3, 4]),
      start(las, 100),
      // the size of a point
      change(las, file => file[105] = 33),
      change(las, file => file[104] = 11),
      // the compressor
      change(laz, file => file[227 + 54] = 9),
      change(las, file => put(file, 107, 0, 4)),
      change(las, file => put(file, 107, 0xffffffff, 4)),
      change(las, file => put(file, 131, 0, 8)),
      change(las, file => put(file, 163, (0.0 / 0.0).reinterpret_as_uint64(), 8)),
      change(las, file => put(file, 171, 1.0e300.reinterpret_as_uint64(), 8)),
      // the last point is missing
      start(las, las.length() - 1),
      start(laz, 227 + 100),
      start(laz, laz.length() / 2),
    ],
    content=(
      #|[
      #|  Some(NotLas),
      #|  Some(NotLas),
      #|  Some(Damaged),
      #|  Some(Damaged),
      #|  Some(Unsupported),
      #|  Some(Unsupported),
      #|  Some(NoPoints),
      #|  Some(Damaged),
      #|  Some(Damaged),
      #|  Some(Damaged),
      #|  Some(Damaged),
      #|  Some(DamagedAt(99)),
      #|  Some(Damaged),
      #|  Some(DamagedAt(35)),
      #|]
    ),
  )
}

///|
test "damaged files never crash" {
  for fixture in @conformance.fixtures {
    let data = fixture.data()
    match fixture.points {
      None => assert_true(problem(data.to_fixedarray()) is Some(_))
      Some(_) => {
        let { report, points, } = load(data)
        assert_eq(points.length(), report.shown * @cloud.RECORD_SIZE)
        assert_eq(
          report.classes.fold(init=0, (sum, row) => sum + row.1),
          report.count,
        )
      }
    }
  }
  let (points, size) = some_points(8, 60)
  let data = compressed(las_file(8, points, size)).to_fixedarray()
  for length in 0..<data.length() {
    let part = FixedArray::makei(length, i => data[i])
    // the end is the chunk table, which is not needed
    if length < data.length() - 20 {
      assert_true(problem(part) is Some(_))
    }
    let changed = data.copy()
    changed[length] = changed[length] ^ 0x5a
    problem(changed) |> ignore
  }
}

///|
test "reports and problems survive as JSON" {
  let (points, size) = some_points(2, 100)
  let { report, .. } = load(Bytes::from_array(las_file(2, points, size)))
  for report in [report, { ..report, seconds: Some(0.25), }] {
    let text = @json.to_json(report).stringify()
    let again : @cloud.Report = @json.from_json(@json.parse(text))
    assert_eq(again, report)
  }
  let problems : Array[@cloud.Problem] = [NotLas, DamagedAt(3), TooBig(3.0e9)]
  for problem in problems {
    let text = @json.to_json(problem).stringify()
    let again : @cloud.Problem = @json.from_json(@json.parse(text))
    assert_eq(again, problem)
  }
}
