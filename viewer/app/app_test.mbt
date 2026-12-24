///|
/// Reads a file like the worker: the report and the points, or the problem.
fn load(data : Bytes, limit : Int32) -> Result[(String, Bytes), String] raise {
  let results = []
  let mut time = 0.0
  @app.load(
    data,
    limit,
    () => {
      time += 1500
      time
    },
    _ => (),
    (report, points) => results.push(Ok((report, points))),
    problem => results.push(Err(problem)),
  )
  // exactly one of the two functions is called, and only once
  guard results is [result] else { fail("\{results.length()} results") }
  result
}

///|
fn stored_file(name : String) -> Bytes raise {
  for fixture in @conformance.fixtures {
    if fixture.name == name {
      return fixture.data()
    }
  }
  fail("no file \{name}")
}

///|
test "from the file to the picture" {
  guard load(stored_file("format-7"), 20) is Ok((report, points)) else {
    fail("the file was not read")
  }
  let view = @app.open(report, points, 800, 600)
  assert_eq(points.length() % 20, 0)
  let description = @app.describe(view, "zh-CN")
  assert_true(description.contains("[\"抽稀后显示\",\"20\"]"))
  // the clock goes on by 1.5 s whenever it is asked
  assert_true(description.contains("[\"解压用时\",\"1.50 秒\"]"))
  for mode in ["Color", "Height", "Class", "Intensity"] {
    assert_true(description.contains("\"mode\":\"\{mode}\""))
    assert_eq(@app.colors(view, mode).length(), 4 * 20)
    assert_eq(
      @app.legend(view, mode) is Some(_),
      mode is ("Height" | "Intensity"),
    )
  }
  assert_true(@app.point_size(view) > 0)

  // every way to move leads to another matrix
  let mut matrix = @app.matrix(view)
  assert_eq(matrix.length(), 16)
  fn has_moved() {
    let before = matrix
    matrix = @app.matrix(view)
    matrix != before
  }

  assert_false(@app.move_to(view, 1, 10, 10))
  assert_false(has_moved())
  @app.press(view, 1, 10, 10, false)
  assert_true(@app.move_to(view, 1, 20, 10))
  assert_true(has_moved())
  @app.release(view, 1)
  @app.scroll(view, 400, 300, -50)
  assert_true(has_moved())
  @app.resize(view, 300, 600)
  assert_true(has_moved())
}

///|
test "from the problem to the sentence" {
  guard load(b"something else", 20) is Err(problem) else { fail("was read") }
  assert_eq(@app.message(problem, "en"), "This is not a LAS or LAZ file.")
  let problems = [
    @app.unreadable(),
    @app.out_of_memory(),
    @app.no_graphics(),
    @app.too_big(2147483648).unwrap(),
  ]
  for problem in problems {
    assert_true(@app.message(problem, "zh").has_suffix("。"))
  }
  assert_true(@app.too_big(2147483647) is None)
}

///|
test "words" {
  assert_true(@app.words("en-GB").contains("\"open\":\"Open file\""))
  assert_true(@app.words("zh").contains("\"open\":\"打开文件\""))
}
