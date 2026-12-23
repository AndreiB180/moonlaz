///|
/// Everything that can go wrong.
#derive(Eq, Debug)
pub(all) suberror LazError {
  /// The laszip record ends too early.
  TruncatedVlr
  /// The laszip record asks for a compressor that does not exist or, when writing,
  /// for the obsolete one without chunks (1) or for no compression (0).
  UnsupportedCompressor(Int32)
  /// The laszip record asks for an entropy coder other than 0, the arithmetic coder.
  UnsupportedCoder(Int32)
  /// The laszip record has an item that does not exist.
  UnsupportedItem(code~ : Int32, size~ : Int32, version~ : Int32)
  /// The items of the laszip record cannot occur together or do not fit the
  /// compressor.
  InvalidItems
  /// There is no such point format. Known ones are 0 to 10.
  UnsupportedFormat(Int32)
  /// The format cannot be written with this version of the compression scheme.
  UnsupportedVersion(format~ : Int32, version~ : Int32)
  /// The record would have more than 65535 bytes, or a negative number of extra
  /// bytes.
  InvalidRecordSize(Int32)
  /// A fixed chunk size of 0 or of 2^32 - 1, which mean a variable size in files.
  InvalidChunkSize(UInt32)
  /// The bytes are not a whole number of point records.
  PartialRecord(length~ : Int32, record_size~ : Int32)
  /// Chunks can be ended by hand only if their size is variable.
  FixedChunkSize
  /// The writer was used after `finish`.
  Finished
  /// The result does not fit into one array. Read fewer points at a time.
  TooLarge
  /// Seeking, or reading chunks of variable size, needs a chunk table.
  MissingChunkTable
  /// There is no point with this index.
  PointOutOfRange(Int64)
  /// The compressed data ends within or before the point with this index.
  Truncated(point~ : Int64)
  /// The compressed data cannot come from a LAZ writer. This was noticed at the
  /// point with this index; earlier ones may be wrong, too.
  Damaged(point~ : Int64)
}
