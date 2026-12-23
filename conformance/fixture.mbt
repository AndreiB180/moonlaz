///|
/// Where a file comes from.
#derive(Eq, Debug)
pub(all) enum Origin {
  /// Test data of laz-rs.
  LazRs
  /// Test data of LASzip, damaged on purpose.
  LasZip
  /// Points of `make_points`, compressed with LASzip.
  Generated
}

///|
/// A whole LAZ file.
pub struct Fixture {
  name : String
  origin : Origin
  /// Checksum of the points, or `None` if reading the file has to fail.
  points : UInt32?
  /// The file in base 64.
  text : String
}

///|
/// The contents of the file.
pub fn Fixture::data(self : Fixture) -> Bytes raise {
  @base64.decode(self.text, ignore_whitespace=true)
}

///|
/// Decompresses the file, and compresses the points again. Fails unless the points
/// and the compressed bytes are those of the original program.
pub fn Fixture::check(self : Fixture) -> Unit raise {
  let data = self.data()
  guard self.points is Some(expected) else {
    let points = @las.LasFile::parse(data).points() catch { _ => return }
    fail("\{self.name}: read \{points.length()} bytes of a broken file")
  }
  let file = @las.LasFile::parse(data)
  let points = file.points()
  if crc32(points) != expected {
    fail("\{self.name}: decompressed points differ")
  }
  guard file.vlr is Some(vlr) else { fail("\{self.name}: not compressed") }
  // this kind can only be read
  if vlr.compressor is Pointwise {
    return
  }
  let offset = file.offset
  let packed = @laz.compress(vlr, points, offset=offset.to_int64())
  if packed[:] != data[offset:] {
    fail("\{self.name}: compressed bytes differ")
  }
}
