///|
/// Points for which laz-rs and LASzip do not agree, or do not work.
pub struct Special {
  name : String
  format : Int32
  version : Int32
  extra : Int32
  points : Bytes
}

///|
/// Position of the GPS time in formats 1 and 6.
fn time_position(format : Int32) -> Int32 {
  if format < 6 {
    20
  } else {
    22
  }
}

///|
/// Points that are zero except for what `edit` changes in the point with the index
/// that it is given.
fn special(
  name : String,
  format : Int32,
  count : Int32,
  edit : (Int32, FixedArray[Byte]) -> Unit,
) -> Special {
  let out = []
  for i in 0..<count {
    let record : FixedArray[Byte] = FixedArray::make(record_sizes[format], 0)
    edit(i, record)
    for byte in record {
      out.push(byte)
    }
  }
  {
    name: "\{name}, format \{format}",
    format,
    version: if format < 6 {
      2
    } else {
      3
    },
    extra: 0,
    points: Bytes::from_array(out),
  }
}

///|
fn set(
  record : FixedArray[Byte],
  at : Int32,
  value : UInt64,
  bytes : Int32,
) -> Unit {
  for i in 0..<bytes {
    record[at + i] = (value >> (8 * i)).to_byte()
  }
}

///|
/// Points for which laz-rs and LASzip do not agree, or do not work.
pub fn special_cases() -> Array[Special] {
  let cases = []
  for format in ([7, 8, 10] : Array[Int32]) {
    cases.push(
      special("constant color that is not gray", format, 40, (_, record) => {
        set(record, 30, 0x0003_0002_0001, 6)
      }),
    )
  }
  for format in ([1, 6] : Array[Int32]) {
    cases.push(
      special("ratio of times just below one half", format, 6, (i, record) => {
        let times = [0UL, 16777215, 25165822, 41943037, 50331644, 67108859]
        set(record, time_position(format), times[i], 8)
      }),
    )
  }
  cases.push(
    special("time 0.0 and -0.0", 6, 6, (i, record) => {
      set(record, 22, (i % 2).to_uint64() << 63, 8)
    }),
  )
  cases.push(
    special("constant time NaN", 6, 6, (_, record) => {
      set(record, 22, 0x7ff8000000000000, 8)
    }),
  )
  for format in ([9, 10] : Array[Int32]) {
    let wave = record_sizes[format] - 29
    cases.push(
      special("direction 0.0 and -0.0", format, 6, (i, record) => {
        set(record, wave + 25, (i % 2).to_uint64() << 31, 4)
      }),
    )
    cases.push(
      special("constant direction NaN", format, 6, (_, record) => {
        set(record, wave + 25, 0x7fc00000, 4)
      }),
    )
    cases.push(
      special("constant location NaN", format, 6, (_, record) => {
        set(record, wave + 13, 0xffc00001, 4)
      }),
    )
  }
  for format in ([4, 5, 9, 10] : Array[Int32]) {
    let wave = record_sizes[format] - 29
    cases.push(
      special("wave packet of 4 GiB, next one 16 bytes before", format, 6, (
        i,
        record,
      ) => {
        set(record, wave + 1, (1000 - 16 * i).to_uint64(), 8)
        set(record, wave + 9, 0xfffffff0, 4)
      }),
    )
  }
  for format in 0..<6 {
    for look in looks {
      cases.push({
        name: "extra bytes in version 1, \{look_name(look)}, format \{format}",
        format,
        version: 1,
        extra: 5,
        points: make_points(Random(format), format, 5, 200, look),
      })
    }
  }
  cases
}

///|
fn look_name(look : Look) -> String {
  match look {
    Scan => "scan"
    Frozen => "frozen"
    Noise => "noise"
    Flicker => "flicker"
    Constant => "constant"
  }
}

///|
/// Where the points begin in the files that `tools/check_special.py` makes.
fn Special::offset(self : Special, vlr : Bytes) -> Int32 {
  let header = match self.format {
    0..<4 => 227
    4..<6 => 235
    _ => 375
  }
  header + 54 + vlr.length()
}

///|
/// Compresses the points and checks that they can be recovered. Returns the laszip
/// record and the compressed points.
pub fn Special::run(self : Special) -> (Bytes, Bytes) raise {
  let { format, version, extra, points, .. } = self
  let vlr = @laz.LazVlr::for_format(format, extra_bytes=extra, version~)
  let record = vlr.to_bytes()
  let packed = @laz.compress(vlr, points, offset=self.offset(record).to_int64())
  let count = points.length() / vlr.record_size()
  if @laz.decompress(vlr, packed, count~) != points {
    fail("\{self.name}: decompressed points differ")
  }
  (record, packed)
}
