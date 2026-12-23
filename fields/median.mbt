///|
/// Approximate median of the last few differences of a coordinate.
///
/// Holds five values in ascending order. New values push out the largest one until
/// one arrives that is not below the median; from then on they push out the
/// smallest one until one arrives that is not above the median; and so on.
priv struct RunningMedian {
  values : FixedArray[Int32]
  mut drop_largest : Bool
}

///|
fn RunningMedian::RunningMedian() -> RunningMedian {
  { values: FixedArray::make(5, 0), drop_largest: true, }
}

///|
fn RunningMedian::get(self : RunningMedian) -> Int32 {
  self.values[2]
}

///|
fn RunningMedian::add(self : RunningMedian, value : Int32) -> Unit {
  let v = self.values
  if self.drop_largest {
    let mut at = 4
    let least = if value < v[2] { 0 } else { 3 }
    while at > least && value < v[at - 1] {
      v[at] = v[at - 1]
      at -= 1
    }
    v[at] = value
    if least == 3 {
      self.drop_largest = false
    }
  } else {
    let mut at = 0
    let greatest = if v[2] < value { 4 } else { 1 }
    while at < greatest && v[at + 1] < value {
      v[at] = v[at + 1]
      at += 1
    }
    v[at] = value
    if greatest == 1 {
      self.drop_largest = true
    }
  }
}
