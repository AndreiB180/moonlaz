///|
/// Counts how often something works and prints what does not.
priv struct Tally {
  mut passed : Int32
  mut total : Int32
}

///|
const DAMAGED_CASES : Int32 = 1100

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
      for index in @suite.known_cases {
        if @suite.format_of_case(index) == format {
          tally.run(() => @suite.check_case(index))
        }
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
  for index in 0..<DAMAGED_CASES {
    try @suite.Case(index).run_damaged() |> ignore catch {
      _ => noticed += 1
    }
  }
  println(
    "Damaged data: \{DAMAGED_CASES} cases without a crash, \{noticed} noticed",
  )
  if tallies.any(tally => tally.passed != tally.total) {
    println("FAILED")
    @env.exit(1)
  }
}
