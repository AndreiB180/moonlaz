///|
/// What the colors of the points tell.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) enum Mode {
  Height
  Class
  Intensity
  Color
}

///|
/// What is known about a file after reading it, without the points themselves.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Report {
  /// Point format, 0 to 10.
  format : Int32
  /// Number of points in the file.
  count : Int32
  /// Number of points that are drawn.
  shown : Int32
  /// The least step of each coordinate.
  scale : (Double, Double, Double)
  /// The extent of all points.
  low : (Double, Double, Double)
  high : (Double, Double, Double)
  /// Number of points in each class that occurs, by its code.
  classes : Array[(Int32, Int32)]
  /// The ways to color this file, the best one first. A field that is 0 in all
  /// points is not among them.
  modes : Array[Mode]
  /// Heights and intensities between which the colors change.
  heights : (Double, Double)
  intensities : (Double, Double)
  /// How long the decompression took, or `None` if the file is not compressed.
  seconds : Double?
}
