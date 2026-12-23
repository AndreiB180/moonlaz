///|
/// 50000 points, one chunk of the usual size.
fn benchmark(b : @bench.T, format : Int32) -> Unit raise {
  let count = 50000
  let points = @conformance.make_points(Random(1), format, 0, count, Scan)
  let vlr = @laz.LazVlr::for_format(format)
  let packed = @laz.compress(vlr, points)
  b.bench(name="compress format \{format}", () => {
    b.keep(try! @laz.compress(vlr, points))
  })
  b.bench(name="decompress format \{format}", () => {
    b.keep(try! @laz.decompress(vlr, packed, count~))
  })
}

///|
test "format 3" (b : @bench.T) {
  benchmark(b, 3)
}

///|
test "format 7" (b : @bench.T) {
  benchmark(b, 7)
}
