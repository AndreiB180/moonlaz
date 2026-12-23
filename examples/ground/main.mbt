///|
/// `wrMamba/moonlas` works with the points of LAS files but does not read LAZ. This
/// program lets it read one, keeps the points on the ground, and writes them to a
/// new LAZ file:
///
///     moon run examples/ground [LAZ file] [result]
fn main {
  let (from, to) = match @env.args() {
    [.., from, to] if from.has_suffix(".laz") => (from, to)
    _ => ("examples/data/grand-teton.laz", "_build/ground.laz")
  }
  try {
    let data = @fs.read_file_to_bytes(from)
    try {
      let _ = @moonlas.decode(data)
      println("moonlas reads \{from} by itself")
    } catch {
      error => println("moonlas alone: \{describe(error)}")
    }
    let document = @moonlas.decode(@las.LasFile::parse(data).to_las())
    println("with this library: \{document.points.length()} points")
    let ground = document.select({
      ..@moonlas.Selection::all(),
      classifications: [2],
    })
    let las = @moonlas.encode(ground)
    let laz = @las.LasFile::parse(las).to_laz()
    @fs.write_bytes_to_file(to, laz)
    println(
      "\{ground.points.length()} of them on the ground, \{las.length()} bytes as LAS, \{laz.length()} as LAZ",
    )
    // and back again
    let again = @moonlas.decode(
      @las.LasFile::parse(@fs.read_file_to_bytes(to)).to_las(),
    )
    println("read back the same: \{again.points == ground.points}")
  } catch {
    error => {
      println("failed: \{error}")
      @env.exit(1)
    }
  }
}

///|
fn describe(error : @moonlas.LasError) -> String {
  match error {
    Truncated(at) => "truncated at \{at}"
    Limit(text) | Invalid(text) | Unsupported(text) => text
  }
}
