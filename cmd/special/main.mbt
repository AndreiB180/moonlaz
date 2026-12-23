///|
/// Prints the points for which the original programs do not agree, and what this
/// library makes of them. `tools/check_special.py` tells what the original programs
/// make of the result.
fn main raise {
  for case in @suite.special_cases() {
    let (record, packed) = case.run()
    let { name, format, extra, points, .. } = case
    println(name)
    println("\{format} \{extra}")
    for bytes in [record, points, packed] {
      println(@hex.encode(bytes))
    }
  }
}
