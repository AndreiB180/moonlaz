///|
/// Why a file cannot be shown. The page has a sentence for each of these.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) suberror Problem {
  /// Some other kind of file.
  NotLas
  /// The header contradicts itself or the file ends before the points.
  Damaged
  /// The points before this one can be read, this one cannot.
  DamagedAt(Int32)
  /// A point format or a way of compression that the library does not know.
  Unsupported
  /// This many bytes do not fit into one array.
  TooBig(Double)
  /// There is nothing to draw.
  NoPoints
  /// The browser could not read the file.
  Unreadable
  /// The browser has no memory left.
  OutOfMemory
  /// The browser does not have WebGL.
  NoGraphics
}

///|
fn Problem::of_las(error : @las.LasError) -> Problem {
  match error {
    NotLas => NotLas
    TruncatedFile | MissingLaszipRecord | RecordSizeMismatch(..) => Damaged
    Compression(error) => Problem::of_laz(error)
  }
}

///|
fn Problem::of_laz(error : @laz.LazError) -> Problem {
  match error {
    UnsupportedCompressor(_)
    | UnsupportedCoder(_)
    | UnsupportedItem(..)
    | UnsupportedFormat(_) => Unsupported
    Truncated(point~) | Damaged(point~) => DamagedAt(point.to_int())
    _ => Damaged
  }
}
