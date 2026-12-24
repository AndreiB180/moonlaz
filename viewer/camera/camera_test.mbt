///|
/// Boxes of all proportions, half their size.
let boxes : ReadOnlyArray[@camera.Vector] = [
  { x: 4, y: 55, z: 5, },
  { x: 55, y: 4, z: 5, },
  { x: 500, y: 500, z: 40, },
  { x: 1, y: 1, z: 300, },
  { x: 0, y: 0, z: 1, },
]

///|
let pictures : ReadOnlyArray[(Double, Double)] = [
  (970, 750),
  (390, 520),
  (100, 100),
  (2000, 200),
]

///|
fn corners(half : @camera.Vector) -> Array[@camera.Vector] {
  Array::makei(8, i => {
    fn side(axis : Int32, half : Double) {
      if ((i >> axis) & 1) == 0 {
        half
      } else {
        -half
      }
    }

    { x: side(0, half.x), y: side(1, half.y), z: side(2, half.z), }
  })
}

///|
/// Applies the matrix like the graphics card.
fn transform(
  matrix : FixedArray[Double],
  point : @camera.Vector,
) -> (Double, Double, Double, Double) {
  let { x, y, z, } = point
  fn row(i : Int32) {
    matrix[i] * x + matrix[4 + i] * y + matrix[8 + i] * z + matrix[12 + i]
  }

  (row(0), row(1), row(2), row(3))
}

///|
fn near(a : Double, b : Double, tolerance~ : Double = 1.0e-6) -> Bool {
  (a - b).abs() <= tolerance
}

///|
/// How far the cloud reaches from the middle of the picture to its edge. More than 1
/// means that a part is not visible.
fn reach(camera : @camera.Camera) -> Double {
  let mut most = 0.0
  for corner in corners(camera.half) {
    let (x, y) = camera.project(corner).unwrap()
    let (x, y) = (x / camera.width - 0.5, y / camera.height - 0.5)
    most = most.max(2 * x.abs()).max(2 * y.abs())
  }
  most
}

///|
test "at first, the cloud fills the picture" {
  for half in boxes {
    for size in pictures {
      let (width, height) = size
      let reach = reach(@camera.Camera(half, width~, height~))
      assert_true(reach > 0.7 && reach < 1)
    }
  }
}

///|
test "the matrix and the positions in pixels agree" {
  for half in boxes {
    let camera = @camera.Camera(half, width=970, height=750)
    camera.turn(100, -40)
    camera.zoom(1.5, (300, 300))
    let matrix = camera.matrix()
    for corner in corners(half) {
      let (x, y, z, w) = transform(matrix, corner)
      // everything lies between the two ends of the depth buffer
      assert_true(w > 0 && z.abs() <= w)
      let (right, down) = camera.project(corner).unwrap()
      assert_true(near((x / w + 1) / 2 * 970, right))
      assert_true(near((1 - y / w) / 2 * 750, down))
    }
  }
}

///|
test "directions" {
  let camera = @camera.Camera({ x: 100, y: 100, z: 10, }, width=600, height=600)
  // it looks north: east is to the right, north farther up, high above low
  let (x0, y0) = camera.project({ x: 0, y: 0, z: 0, }).unwrap()
  assert_eq((x0, y0), (300, 300))
  let (x, y) = camera.project({ x: 10, y: 0, z: 0, }).unwrap()
  assert_true(x > x0 && near(y, y0))
  let (x, y) = camera.project({ x: 0, y: 10, z: 0, }).unwrap()
  assert_true(near(x, x0) && y < y0)
  let (x, y) = camera.project({ x: 0, y: 0, z: 10, }).unwrap()
  assert_true(near(x, x0) && y < y0)
  // a strip from south to north looks larger from the side
  let camera = @camera.Camera({ x: 5, y: 100, z: 10, }, width=900, height=600)
  let (x, y) = camera.project({ x: 0, y: 10, z: 0, }).unwrap()
  assert_true(x > 450 && near(y, 300))
}

///|
test "turning" {
  let camera = @camera.Camera({ x: 100, y: 100, z: 10, }, width=600, height=600)
  let front : @camera.Vector = { x: 0, y: -50, z: 0, }
  let (x0, y0) = camera.project(front).unwrap()
  camera.turn(20, 10)
  // what is in front follows the pointer
  let (x, y) = camera.project(front).unwrap()
  assert_true(x > x0 && y > y0)
  // not farther than straight down and straight up
  camera.turn(0, 10000)
  let from_above = camera.project({ x: 0, y: 0, z: 10, }).unwrap()
  assert_true(near(from_above.0, 300) && near(from_above.1, 300))
  camera.turn(0, -10000)
  let from_below = camera.project({ x: 0, y: 0, z: 10, }).unwrap()
  assert_true(near(from_below.0, 300) && near(from_below.1, 300))
}

///|
test "what is under the pointer stays there" {
  let half : @camera.Vector = { x: 100, y: 100, z: 20, }
  // from above, from the side and from below
  for down in [0.0, 60, -150, -350] {
    let camera = @camera.Camera(half, width=800, height=600)
    camera.turn(35, down)
    let above = camera.elevation.abs() > 0.6
    // a point at the height of the target, or in the plane of the picture through it
    let point : @camera.Vector = if above {
      { x: 12, y: -7, z: 0, }
    } else {
      { x: 0, y: 0, z: 8, }
    }
    let from = camera.project(point).unwrap()
    let tolerance = if above { 1.0e-6 } else { 1.0 }
    let to = (from.0 + 25, from.1 - 14)
    camera.shift(from, to)
    let moved = camera.project(point).unwrap()
    assert_true(
      near(moved.0, to.0, tolerance~) && near(moved.1, to.1, tolerance~),
    )
    camera.zoom(1.7, moved)
    let larger = camera.project(point).unwrap()
    assert_true(
      near(larger.0, to.0, tolerance~) && near(larger.1, to.1, tolerance~),
    )
  }
}

///|
test "nobody loses the cloud" {
  let half : @camera.Vector = { x: 100, y: 60, z: 20, }
  let camera = @camera.Camera(half, width=800, height=600)
  let start = camera.distance
  for i in 0..<200 {
    camera.shift((400, 300), (400.0 + 90 * (i % 3).to_double(), 50))
    camera.turn(13, 7)
    let { x, y, z, } = camera.target
    assert_true(x.abs() <= half.x && y.abs() <= half.y && z.abs() <= half.z)
  }
  for _ in 0..<100 {
    camera.zoom(0.5, (10, 10))
  }
  assert_true(near(camera.distance, 3 * start))
  for _ in 0..<100 {
    camera.zoom(2, (700, 500))
  }
  assert_true(near(camera.distance, start / 2000))
  // still something to draw with
  assert_true(camera.matrix().iter().all(value => value.abs() < 1.0e6))
}

///|
test "another size of the picture" {
  let half : @camera.Vector = { x: 100, y: 60, z: 20, }
  let camera = @camera.Camera(half, width=800, height=600)
  for size in pictures {
    camera.resize(size.0, size.1)
    assert_true(reach(camera) > 0.7 && reach(camera) < 1)
  }
  // there and back again changes nothing, also after coming closer
  camera.resize(300, 700)
  camera.zoom(3, (150, 350))
  let before = camera.distance
  camera.resize(0, 0)
  camera.resize(300, 700)
  assert_true(near(camera.distance, before))
}

///|
test "a single point" {
  let camera = @camera.Camera({ x: 0, y: 0, z: 0, }, width=800, height=600)
  let (x, y, z, w) = transform(camera.matrix(), { x: 0, y: 0, z: 0, })
  assert_true(near(x, 0) && near(y, 0) && z.abs() < w)
  assert_true(camera.point_size(1) > 0)
}
