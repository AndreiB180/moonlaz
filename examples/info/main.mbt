///|
/// Names of the classes in the LAS specification.
let class_names : ReadOnlyArray[String] = [
  "never classified", "unclassified", "ground", "low vegetation", "medium vegetation",
  "high vegetation", "building", "low point", "reserved", "water", "rail", "road surface",
  "overlap", "wire guard", "wire conductor", "transmission tower", "wire connector",
  "bridge deck", "high noise",
]

///|
/// What is counted while going through the points.
priv struct Summary {
  low : FixedArray[Int32]
  high : FixedArray[Int32]
  classes : FixedArray[Int32]
}

///|
fn Summary::add(
  self : Summary,
  points : BytesView,
  format : Int32,
  record_size : Int32,
) -> Unit {
  for at = 0; at < points.length(); at = at + record_size {
    for axis in 0..<3 {
      let value = points
        .unsafe_read_uint32_le(at + 4 * axis)
        .reinterpret_as_int()
      self.low[axis] = self.low[axis].min(value)
      self.high[axis] = self.high[axis].max(value)
    }
    // formats 0 to 5 have only five bits for the class, the others are flags
    let class = if format < 6 {
      points[at + 15].to_int() & 31
    } else {
      points[at + 16].to_int()
    }
    self.classes[class] += 1
  }
}

///|
/// Goes through all points in portions. Only the fields needed here are decoded.
fn summarize(file : @las.LasFile) -> Summary raise {
  let summary = {
    low: FixedArray::make(3, 0x7fffffff),
    high: FixedArray::make(3, -0x80000000),
    classes: FixedArray::make(256, 0),
  }
  match file.reader(fields=[Z, Classification]) {
    None => summary.add(file.points(), file.format, file.record_size)
    Some(reader) =>
      while reader.remaining() > 0 {
        summary.add(reader.read(50000), file.format, file.record_size)
      }
  }
  summary
}

///|
/// Prints the number of points, their extent and the size of each class:
///
///     moon run examples/info [LAS or LAZ file]
fn main {
  let path = match @env.args() {
    [.., last] if last.has_suffix(".laz") || last.has_suffix(".las") => last
    _ => "examples/data/grand-teton.laz"
  }
  try {
    let file = @las.LasFile::parse(@fs.read_file_to_bytes(path))
    let kind = if file.vlr is None { "not compressed" } else { "compressed" }
    println("\{path}: LAS 1.\{file.minor_version}, \{kind}")
    println(
      "\{file.count} points of format \{file.format} with \{file.record_size} bytes",
    )
    guard file.count > 0 else { return }
    let { low, high, classes, } = summarize(file)
    let scale = [file.scale.0, file.scale.1, file.scale.2]
    let origin = [file.origin.0, file.origin.1, file.origin.2]
    for axis, name in ["x", "y", "z"] {
      let from = low[axis].to_double() * scale[axis] + origin[axis]
      let to = high[axis].to_double() * scale[axis] + origin[axis]
      println("\{name} from \{round(from)} to \{round(to)}")
    }
    for class, count in classes {
      if count > 0 {
        let name = class_names.get(class).unwrap_or("other")
        println("class \{class} (\{name}): \{count}")
      }
    }
  } catch {
    error => {
      println("\{path}: \{error}")
      @env.exit(1)
    }
  }
}

///|
/// To thousandths, enough for coordinates in meters.
fn round(value : Double) -> Double {
  (value * 1000).round() / 1000
}
