///|
/// A cloud with one point per row: height, intensity, class and color.
fn cloud(
  rows : Array[(Double, Int32, Int32, (Int32, Int32, Int32))],
) -> @cloud.Cloud {
  let points = FixedArray::make(rows.length() * @cloud.RECORD_SIZE, b'\x00')
  for i, row in rows {
    let at = i * @cloud.RECORD_SIZE
    let (height, intensity, class, (red, green, blue)) = row
    let bits = Float::from_double(height).reinterpret_as_uint()
    put(points, at + 8, bits.to_uint64(), 4)
    for j, value in [intensity, red, green, blue, class] {
      put(points, at + 12 + 2 * j, value.to_uint64(), 2)
    }
  }
  let report : @cloud.Report = {
    format: 7,
    count: rows.length(),
    shown: rows.length(),
    scale: (1, 1, 1),
    // the middle is 100
    low: (0, 0, 50),
    high: (0, 0, 150),
    classes: [],
    modes: [],
    heights: (90, 110),
    intensities: (100, 300),
    seconds: None,
  }
  { report, points: Bytes::from_array(points), }
}

///|
fn colors(cloud : @cloud.Cloud, mode : @cloud.Mode) -> Array[String] raise {
  let bytes = cloud.colors(mode)
  Array::makei(bytes.length() / 4, i => {
    let color = bytes[4 * i:4 * i + 4]
    assert_eq(color[3], 255)
    "\{@cloud.Rgb::of(color[0].to_int(), color[1].to_int(), color[2].to_int())}"
  })
}

///|
test "height" {
  // relative to the middle; the colors go from -10 to 10
  let heights = [-50.0, -10, 0, 10, 50]
  let cloud = cloud(heights.map(height => (height, 0, 0, (0, 0, 0))))
  let steps = @cloud.Mode::Height.scale().unwrap()
  let (first, last) = ("\{steps[0]}", "\{steps[steps.length() - 1]}")
  assert_eq(colors(cloud, Height), [first, first, "#2aab81", last, last])
}

///|
test "intensity" {
  let intensities = [0, 100, 200, 300, 65535]
  let cloud = cloud(intensities.map(value => (0, value, 0, (0, 0, 0))))
  assert_eq(colors(cloud, Intensity), [
    "#404040", "#404040", "#9f9f9f", "#ffffff", "#ffffff",
  ])
}

///|
test "class" {
  let cloud = cloud([2, 9, 255].map(class => (0, 0, class, (0, 0, 0))))
  assert_eq(
    colors(cloud, Class),
    [
      for code in [2, 9, 255] => "\{@cloud.class_color(code)}"
    ],
  )
  // the colors can be told apart
  let known = [ for code in 0..<23 => "\{@cloud.class_color(code)}" ]
  known.sort()
  known.dedup()
  assert_eq(known.length(), 23)
}

///|
test "color with 16 and with 8 bits" {
  let deep = cloud([
    (0, 0, 0, (0xffff, 0, 0x8000)),
    (0, 0, 0, (0x12ff, 0xff, 7)),
  ])
  assert_eq(colors(deep, Color), ["#ff0080", "#120000"])
  let flat = cloud([(0, 0, 0, (255, 0, 128)), (0, 0, 0, (18, 255, 7))])
  assert_eq(colors(flat, Color), ["#ff0080", "#12ff07"])
}
