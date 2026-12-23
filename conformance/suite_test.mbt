///|
test "cases with a known outcome" {
  for index in @conformance.known_cases {
    @conformance.check_case(index)
  }
}

///|
test "files written by the original programs" {
  for fixture in @conformance.fixtures {
    fixture.check()
  }
}

///|
/// What broken files are rejected for.
test "broken files" {
  let messages = []
  for fixture in @conformance.fixtures {
    if fixture.points is None {
      try {
        @las.LasFile::parse(fixture.data()) |> ignore
        fail(fixture.name)
      } catch {
        @las.LasError::Compression(error) =>
          messages.push("\{fixture.name}: \{error}")
        error => raise error
      }
    }
  }
  inspect(
    messages.join("\n"),
    content=(
      #|broken_coder: entropy coder 15 does not exist
      #|broken_compressor: compressor 16 is not supported
      #|broken_size: there is no item of type 6 with 20 bytes and version 6
      #|broken_type: there is no item of type 22 with 8 bytes and version 1
      #|broken_version: there is no item of type 6 with 20 bytes and version 6
    ),
  )
}

///|
test "damaged data never crashes" {
  let mut noticed = 0
  for index in 0..<2200 {
    try @conformance.Case(index).run_damaged() |> ignore catch {
      _ => noticed += 1
    }
  }
  inspect(
    noticed,
    content=(
      #|1111
    ),
  )
}

///|
test "every prefix of a file is handled" {
  for fixture in @conformance.fixtures {
    guard fixture.origin is Generated else { continue }
    let data = fixture.data()
    for length in 0..<data.length() {
      let points = @las.LasFile::parse(data[:length]).points() catch {
        _ => continue
      }
      // only the chunk table is missing
      assert_eq(Some(@conformance.crc32(points)), fixture.points)
    }
  }
}

///|
/// `tools/check_special.py` shows that LASzip reads all of these files.
test "points on which the original programs disagree" {
  let mut all = b""
  for case in @conformance.special_cases() {
    let (_, packed) = case.run()
    all = all + packed
  }
  debug_inspect(
    (all.length(), @conformance.crc32(all)),
    content=(
      #|(108888, 1442027655)
    ),
  )
}

///|
test "original files as LAS and back" {
  for fixture in @conformance.fixtures {
    guard fixture.points is Some(_) else { continue }
    let file = @las.LasFile::parse(fixture.data())
    let las = file.to_las()
    let laz = @las.LasFile::parse(las).to_laz()
    assert_eq(@las.LasFile::parse(laz).to_las(), las)
    guard file.vlr is Some(vlr) && !(vlr.compressor is Pointwise) else {
      continue
    }
    let written = @las.LasFile::parse(laz)
    // the same version and chunk size as in the original program
    if written.vlr.map(vlr => vlr.items().to_owned()) ==
      Some(vlr.items().to_owned()) {
      assert_eq(laz[written.offset:], fixture.data()[file.offset:])
    }
  }
}

///|
/// In the obsolete kind of file, only decoding shows where the points end.
test "bytes after points without chunks" {
  let mut found = 0
  for fixture in @conformance.fixtures {
    guard fixture.points is Some(_) else { continue }
    let data = fixture.data()
    let file = @las.LasFile::parse(data)
    guard file.vlr is Some(vlr) && vlr.compressor is Pointwise else { continue }
    found += 1
    let las = file.to_las()
    let longer = @las.LasFile::parse(data + b"something else").to_las()
    assert_eq(longer, las + b"something else")
  }
  assert_eq(found, 1)
}
