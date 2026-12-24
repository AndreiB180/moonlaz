///|
/// Looks at a cloud from any side. The camera turns around a point that never leaves
/// the box around the cloud, so that nobody can lose the cloud.
pub struct Camera {
  /// Half the extent of the cloud.
  half : Vector
  /// Size of the picture in pixels.
  mut width : Double
  mut height : Double
  /// The direction of view on a compass, in radians: 0 is north, a quarter turn east.
  mut heading : Double
  /// The height of the camera over the horizon: 0 at the side, a quarter turn above.
  mut elevation : Double
  /// The point in the middle of the picture, and how far away it is.
  mut target : Vector
  mut distance : Double
  /// The heading at the start, and the distance from which all of the cloud is
  /// visible then.
  priv side : Double
  priv mut overview : Double
}

///|
/// Tangent of half the angle of view along the shorter side of the picture.
const OPENING : Double = 0.4

///|
const QUARTER_TURN : Double = 1.5707963267948966

///|
/// The elevation at the start.
const SLOPE : Double = 0.7

///|
/// The three directions of the picture: to the right, up, and out of it towards the
/// camera.
priv struct Axes {
  right : Vector
  up : Vector
  back : Vector
}

///|
fn Axes::Axes(heading : Double, elevation : Double) -> Axes {
  let (sin, cos) = (@math.sin(heading), @math.cos(heading))
  let (above, level) = (@math.sin(elevation), @math.cos(elevation))
  let ahead = { x: sin, y: cos, z: 0, }
  {
    right: { x: cos, y: -sin, z: 0, },
    up: ahead.times(above) + { x: 0, y: 0, z: level, },
    back: ahead.times(-level) + { x: 0, y: 0, z: above, },
  }
}

///|
/// A camera that sees all of the cloud. It looks north or, if the cloud then fills
/// more of the picture, west.
pub fn Camera::Camera(
  half : Vector,
  width~ : Double,
  height~ : Double,
) -> Camera {
  // a single point has no extent
  let half = if half.length() > 0 { half } else { { x: 1, y: 1, z: 1, } }
  // a hidden window has no size
  let (width, height) = (width.max(1), height.max(1))
  let opening = opening(width, height)
  let north = overview(half, 0, opening)
  let west = overview(half, -QUARTER_TURN, opening)
  let side = if north <= west { 0.0 } else { -QUARTER_TURN }
  {
    half,
    width,
    height,
    heading: side,
    elevation: SLOPE,
    target: { x: 0, y: 0, z: 0, },
    distance: north.min(west),
    side,
    overview: north.min(west),
  }
}

///|
/// The size of the picture has changed. Who saw all of the cloud still does.
pub fn Camera::resize(self : Camera, width : Double, height : Double) -> Unit {
  let (width, height) = (width.max(1), height.max(1))
  let overview = overview(self.half, self.side, opening(width, height))
  self.distance *= overview / self.overview
  self.overview = overview
  self.width = width
  self.height = height
}

///|
/// The distance from which a camera that looks at the middle of the cloud can see all
/// corners of the box around it, with a small margin.
fn overview(
  half : Vector,
  heading : Double,
  opening : (Double, Double),
) -> Double {
  let { right, up, back, } = Axes(heading, SLOPE)
  let mut distance = 0.0
  for x in [-half.x, half.x] {
    for y in [-half.y, half.y] {
      for z in [-half.z, half.z] {
        let corner = { x, y, z, }
        let aside = (corner.dot(right) / opening.0).abs()
        let above = (corner.dot(up) / opening.1).abs()
        distance = distance.max(corner.dot(back) + aside.max(above))
      }
    }
  }
  1.05 * distance
}

///|
/// How far a camera can see to the side and up at the distance 1.
fn opening(width : Double, height : Double) -> (Double, Double) {
  let least = width.min(height)
  (OPENING * width / least, OPENING * height / least)
}

///|
fn Camera::axes(self : Camera) -> Axes {
  Axes(self.heading, self.elevation)
}

///|
/// The matrix that takes the points to the coordinates of WebGL, column by column.
pub fn Camera::matrix(self : Camera) -> FixedArray[Double] {
  let { right, up, back, } = self.axes()
  let (wide, high) = opening(self.width, self.height)
  let eye = self.target + back.times(self.distance)
  // the depth buffer has to reach from the front of the cloud to its back
  let (middle, radius) = (eye.dot(back), self.half.length())
  let near = (0.99 * (middle - radius)).max(0.01 * self.distance)
  let far = 1.01 * (middle + radius)
  let depth = -(far + near) / (far - near)
  fn row(axis : Vector, factor : Double, last : Double) {
    let { x, y, z, } = axis.times(factor)
    [x, y, z, last - factor * axis.dot(eye)]
  }

  let rows = [
    row(right, 1 / wide, 0),
    row(up, 1 / high, 0),
    row(back, depth, -2 * far * near / (far - near)),
    row(back, -1, 0),
  ]
  FixedArray::makei(16, i => rows[i % 4][i / 4])
}

///|
/// Pixels per unit of length at the distance 1.
pub fn Camera::focal_length(self : Camera) -> Double {
  self.width.min(self.height) / 2 / OPENING
}

///|
/// How many pixels a point needs at the distance 1 to touch its neighbors, if `count`
/// points are spread evenly over the largest side of the box around the cloud.
pub fn Camera::point_size(self : Camera, count : Int32) -> Double {
  let { x, y, z, } = self.half
  let area = 4.0 * (x * y).max(x * z).max(y * z)
  self.focal_length() * (area / count.to_double()).sqrt()
}

///|
/// Where a point is in the picture, in pixels from the upper left corner, or `None`
/// if it is behind the camera.
pub fn Camera::project(self : Camera, point : Vector) -> (Double, Double)? {
  let { right, up, back, } = self.axes()
  let from = point - self.target
  let depth = self.distance - from.dot(back)
  guard depth > 0 else { return None }
  let scale = self.focal_length() / depth
  Some(
    (
      self.width / 2 + scale * from.dot(right),
      self.height / 2 - scale * from.dot(up),
    ),
  )
}

///|
/// The point under a pixel, taken for one at the height of the target. If the camera
/// is too low for that, it is taken for one as far away as the target.
fn Camera::point_at(self : Camera, x : Double, y : Double) -> Vector {
  let { right, up, back, } = self.axes()
  let focal = self.focal_length()
  // at the distance 1
  let ray = right.times((x - self.width / 2) / focal) +
    up.times((self.height / 2 - y) / focal) -
    back
  let above = back.z
  let distance = if above.abs() < 0.5 {
    self.distance
  } else {
    // towards the horizon, nothing is farther than ten times the target
    let down = if above > 0 {
      (-ray.z).max(0.1 * above)
    } else {
      (-ray.z).min(0.1 * above)
    }
    self.distance * above / down
  }
  self.target + back.times(self.distance) + ray.times(distance)
}

///|
/// Turns the cloud as if the pointer had moved it by so many pixels.
pub fn Camera::turn(self : Camera, right : Double, down : Double) -> Unit {
  let step = 2.5 / self.width.min(self.height)
  self.heading += right * step
  self.elevation = (self.elevation + down * step).clamp(
    min=-QUARTER_TURN,
    max=QUARTER_TURN,
  )
}

///|
/// Moves the cloud so that what was under the pointer at `from` is now at `to`.
pub fn Camera::shift(
  self : Camera,
  from : (Double, Double),
  to : (Double, Double),
) -> Unit {
  let moved = self.point_at(from.0, from.1) - self.point_at(to.0, to.1)
  self.look_at(self.target + moved)
}

///|
/// Makes everything `factor` times as large. What is under the pointer stays there.
pub fn Camera::zoom(
  self : Camera,
  factor : Double,
  at : (Double, Double),
) -> Unit {
  let distance = (self.distance / factor).clamp(
    min=self.overview / 2000,
    max=self.overview * 3,
  )
  let fixed = self.point_at(at.0, at.1)
  let target = fixed + (self.target - fixed).times(distance / self.distance)
  self.distance = distance
  self.look_at(target)
}

///|
fn Camera::look_at(self : Camera, target : Vector) -> Unit {
  let { half, .. } = self
  self.target = {
    x: target.x.clamp(min=-half.x, max=half.x),
    y: target.y.clamp(min=-half.y, max=half.y),
    z: target.z.clamp(min=-half.z, max=half.z),
  }
}
