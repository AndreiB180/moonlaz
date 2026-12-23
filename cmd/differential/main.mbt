///|
fn hex(value : UInt32) -> String {
  value.to_string(radix=16).pad_start(8, '0')
}

///|
fn whole(case : @conformance.Case) -> String {
  let { size, vlr, packed, part, .. } = case.run() catch {
    error => return "\{error}"
  }
  "\{size} \{hex(vlr)} \{hex(packed)} \{hex(part)}"
}

///|
fn damaged(case : @conformance.Case) -> String {
  let points = case.run_damaged() catch { error => return "error \{error}" }
  hex(points)
}

///|
/// Prints one line for each of the first test cases, whose number is the first
/// argument. `tools/differential.py` prints the same lines, computed with laz-rs.
/// With `damaged` as the second argument, damaged data is decompressed.
fn main {
  let arguments = @env.args()
  let damage = arguments.last() == Some("damaged")
  let last = arguments.length() - (if damage { 2 } else { 1 })
  let cases = @string.parse_int(arguments[last]) catch { _ => 1000 }
  for index in 0..<cases {
    let case = @conformance.Case(index)
    println("\{index} \{if damage { damaged(case) } else { whole(case) }}")
  }
}
