///|
/// The number of cases whose outcome with laz-rs is known.
pub let known_cases : Int32 = expected_outcomes.length()

///|
/// Runs a case with a known outcome. Fails unless laz-rs has the same outcome.
pub fn check_case(case : Case) -> Unit raise {
  let outcome = case.run()
  let expected = expected_outcomes[case.index]
  if outcome.vlr != expected.vlr {
    fail("case \{case.index}: the laszip record differs")
  }
  if outcome.size != expected.size || outcome.packed != expected.packed {
    fail("case \{case.index}: compressed bytes differ")
  }
  if outcome.part != expected.part {
    fail("case \{case.index}: a selection of the fields differs")
  }
}
