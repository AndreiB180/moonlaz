///|
/// Pseudorandom numbers, the same as in `tools/points.py`.
struct Random {
  mut state : UInt32
}

///|
pub fn Random::Random(seed : Int32) -> Random {
  let state = (seed.reinterpret_as_uint() * 0x9e3779b1) ^ 0x5bd1e995
  { state: if state == 0 { 1 } else { state }, }
}

///|
fn Random::next(self : Random) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
/// A number from 0 to `limit - 1`.
fn Random::below(self : Random, limit : Int32) -> Int32 {
  ((self.next() >> 3) % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// An element.
fn[T] Random::pick(self : Random, choices : ReadOnlyArray[T]) -> T {
  choices[self.below(choices.length())]
}
