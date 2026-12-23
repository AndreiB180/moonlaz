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

///|
/// A message in English.
pub impl Show for LazError with fn output(self, logger) {
  let message = match self {
    TruncatedVlr => "the laszip record ends too early"
    UnsupportedCompressor(code) => "compressor \{code} is not supported"
    UnsupportedCoder(code) => "entropy coder \{code} does not exist"
    UnsupportedItem(code~, size~, version~) =>
      "there is no item of type \{code} with \{size} bytes and version \{version}"
    InvalidItems => "the items of the laszip record do not go together"
    UnsupportedFormat(format) => "there is no point format \{format}"
    UnsupportedVersion(format~, version~) =>
      "point format \{format} cannot be compressed with version \{version}"
    InvalidRecordSize(size) => "point records cannot have \{size} bytes"
    InvalidChunkSize(size) => "chunks cannot have \{size} points"
    PartialRecord(length~, record_size~) =>
      "\{length} bytes are not a whole number of records of \{record_size} bytes"
    FixedChunkSize => "a chunk of fixed size cannot be ended by hand"
    Finished => "the writer is already finished"
    TooLarge => "the points do not fit into one array"
    MissingChunkTable => "the chunk table is missing or damaged"
    PointOutOfRange(point) => "there is no point \{point}"
    Truncated(point~) => "the compressed data ends at point \{point}"
    Damaged(point~) => "the compressed data is damaged at point \{point}"
  }
  logger.write_string(message)
}
