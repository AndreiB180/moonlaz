///|
/// A point or a direction. x is east, y is north and z is up, in the unit of the
/// file, and 0 is the middle of the cloud.
#derive(Eq, Debug)
pub(all) struct Vector {
  x : Double
  y : Double
  z : Double
}

///|
pub impl Add for Vector with fn add(self, other) {
  { x: self.x + other.x, y: self.y + other.y, z: self.z + other.z, }
}

///|
pub impl Sub for Vector with fn sub(self, other) {
  { x: self.x - other.x, y: self.y - other.y, z: self.z - other.z, }
}

///|
pub fn Vector::times(self : Vector, factor : Double) -> Vector {
  { x: self.x * factor, y: self.y * factor, z: self.z * factor, }
}

///|
pub fn Vector::dot(self : Vector, other : Vector) -> Double {
  self.x * other.x + self.y * other.y + self.z * other.z
}

///|
pub fn Vector::length(self : Vector) -> Double {
  self.dot(self).sqrt()
}
