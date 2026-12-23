///|
/// Counts how often something works and prints what does not.
priv struct Tally {
  mut passed : Int32
  mut total : Int32
}

///|
fn Tally::run(self : Tally, check : () -> Unit raise) -> Unit {
  self.total += 1
  try {
    check()
    self.passed += 1
  } catch {
    error => println("  \{error}")
  }
}

///|
/// Compares this library with laz-rs and LASzip and prints one line per point format
/// and kind of file. Exits with status 1 if anything differs.
fn main {
  let tallies = []
  fn section(title : String, run : (Tally) -> Unit) {
    let tally = { passed: 0, total: 0, }
    run(tally)
    println("\{title}: \{tally.passed} of \{tally.total}")
    tallies.push(tally)
  }

  println(
    "Random points: compressed bytes, laszip record, all points, a selection of fields",
  )
  println("and points after seeking agree with laz-rs")
  for format in 0..<11 {
    section("  point format \{format}", tally => {
      for index = format; index < @suite.known_cases; index = index + 11 {
        tally.run(() => @suite.check_case(@suite.Case(index)))
      }
    })
  }
  println("Files: points and compressed bytes agree, broken files are rejected")
  for
    group in (
      [
        (LazRs, "test data of laz-rs"),
        (Generated, "written by LASzip, formats 0 to 10"),
        (LasZip, "broken files of LASzip"),
      ] : Array[(@suite.Origin, String)]) {
    let (origin, title) = group
    section("  \{title}", tally => {
      for fixture in @suite.fixtures {
        if fixture.origin == origin {
          tally.run(() => fixture.check())
        }
      }
    })
  }
  let mut noticed = 0
  for index in 0..<@suite.known_cases {
    try @suite.Case(index).run_damaged() |> ignore catch {
      _ => noticed += 1
    }
  }
  println(
    "Damaged data: \{@suite.known_cases} cases without a crash, \{noticed} noticed",
  )
  if tallies.any(tally => tally.passed != tally.total) {
    println("FAILED")
    @env.exit(1)
  }
}
