///|
/// Chooses `shown` of `count` points: one from each of `shown` runs of nearly the
/// same length, at a random place in the run. Every n-th point would be simpler, but
/// can leave stripes where the pattern of the scanner meets the n.
priv struct Thinning {
  count : Double
  shown : Int32
  /// How many were chosen so far.
  mut chosen : Int32
  /// The random numbers are always the same, and so is the choice.
  mut random : UInt32
}

///|
fn Thinning::Thinning(count~ : Int32, limit~ : Int32) -> Thinning {
  { count: count.to_double(), shown: count.min(limit), chosen: 0, random: 1, }
}

///|
/// The index of the next chosen point, or `None` after the last one.
fn Thinning::next(self : Thinning) -> Int32? {
  guard self.chosen < self.shown else { return None }
  let start = self.start(self.chosen)
  self.chosen += 1
  let length = self.start(self.chosen) - start
  // a xorshift generator
  self.random = self.random ^ (self.random << 13)
  self.random = self.random ^ (self.random >> 17)
  self.random = self.random ^ (self.random << 5)
  Some(
    start + (self.random % length.reinterpret_as_uint()).reinterpret_as_int(),
  )
}

///|
/// Where the run `index` starts. The products are below 2^53 and thus exact.
fn Thinning::start(self : Thinning, index : Int32) -> Int32 {
  (index.to_double() * self.count / self.shown.to_double()).to_int()
}
