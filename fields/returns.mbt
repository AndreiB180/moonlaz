///|
/// Classes of similar pulses for formats 0 to 5, indexed by
/// `number of returns * 8 + return number`.
let pulse_classes : FixedArray[Int32] = [
  15, 14, 13, 12, 11, 10, 9, 8, 14, 0, 1, 3, 6, 10, 10, 9, 13, 1, 2, 4, 7, 11, 11,
  10, 12, 3, 4, 5, 8, 12, 12, 11, 11, 6, 7, 8, 9, 13, 13, 12, 10, 10, 11, 12, 13,
  14, 14, 13, 9, 10, 11, 12, 13, 14, 15, 14, 8, 9, 10, 11, 12, 13, 14, 15,
]

///|
/// The same with fewer classes for formats 6 to 10, indexed by
/// `number of returns * 16 + return number`.
let pulse_classes14 : FixedArray[Int32] = [
  0, 1, 2, 3, 4, 5, 3, 4, 4, 5, 5, 5, 5, 5, 5, 5, 1, 0, 1, 3, 3, 3, 3, 3, 3, 3, 3,
  3, 3, 3, 3, 3, 2, 1, 2, 4, 4, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 3, 4, 5, 4, 4,
  4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 4, 4, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 5,
  3, 4, 4, 4, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 3, 4, 4, 4, 4, 5, 4, 4, 4, 4, 4,
  4, 4, 4, 4, 4, 3, 4, 4, 4, 4, 4, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 3, 4, 4, 4, 4, 4,
  4, 5, 4, 4, 4, 4, 4, 4, 4, 5, 3, 4, 4, 4, 4, 4, 4, 4, 5, 4, 4, 4, 4, 4, 4, 5, 3,
  4, 4, 4, 4, 4, 4, 4, 4, 5, 4, 4, 4, 4, 4, 5, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5,
  4, 4, 4, 5, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 4, 4, 5, 3, 3, 4, 4, 4, 4, 4,
  4, 4, 4, 4, 5, 5, 5, 4, 5, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5, 3, 3,
  4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5,
]

///|
/// How many returns are missing after this one, at most 7. Points that have this in
/// common tend to have similar heights.
fn height_class(returns : Int32, number : Int32) -> Int32 {
  (returns - number).abs().min(7)
}
