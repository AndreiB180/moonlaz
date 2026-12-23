///|
/// The numbers of the cases whose outcome with laz-rs is known. Those with many
/// points come last.
pub let known_cases : ReadOnlyArray[Int32] = ReadOnlyArray::from_array(
  expected_outcomes.iter().map(outcome => outcome.index).collect(),
)

///|
/// Runs one of the known cases. Fails unless laz-rs has the same outcome.
pub fn check_case(index : Int32) -> Unit raise {
  guard expected_outcomes.iter().find_first(outcome => outcome.index == index)
    is Some(expected) else {
    fail("case \{index}: unknown")
  }
  let outcome = Case(index).run()
  if outcome.vlr != expected.vlr {
    fail("case \{index}: the laszip record differs")
  }
  if outcome.size != expected.size || outcome.packed != expected.packed {
    fail("case \{index}: compressed bytes differ")
  }
  if outcome.part != expected.part {
    fail("case \{index}: a selection of the fields differs")
  }
}
