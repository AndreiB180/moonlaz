///|
fn hex(value : UInt32) -> String {
  value.to_string(radix=16).pad_start(8, '0')
}

///|
/// Prints one line for each of the first test cases, whose number is the argument.
/// `tools/differential.py` prints the same lines, computed with laz-rs.
fn main {
  let arguments = @env.args()
  let cases = @string.parse_int(arguments[arguments.length() - 1]) catch {
    _ => 1000
  }
  for index in 0..<cases {
    let { size, vlr, packed, part, } = @conformance.Case(index).run() catch {
      error => {
        println("\{index} \{error}")
        continue
      }
    }
    println("\{index} \{size} \{hex(vlr)} \{hex(packed)} \{hex(part)}")
  }
}
