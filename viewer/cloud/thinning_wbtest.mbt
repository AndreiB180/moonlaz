///|
fn choose(count : Int32, limit : Int32) -> Array[Int32] {
  let thinning = Thinning(count~, limit~)
  let chosen = []
  while thinning.next() is Some(index) {
    chosen.push(index)
  }
  chosen
}

///|
test "all points or one from each run" {
  assert_eq(choose(5, 5), [0, 1, 2, 3, 4])
  assert_eq(choose(5, 100), [0, 1, 2, 3, 4])
  for
    sizes in [
      (6, 5),
      (1000, 999),
      (1000, 10),
      (1711112, 100000),
      (0x7fffffff, 1000),
    ] {
    let (count, limit) = sizes
    let chosen = choose(count, limit)
    assert_eq(chosen.length(), limit)
    for i, index in chosen {
      let start = i.to_int64() * count.to_int64() / limit.to_int64()
      let end = (i + 1).to_int64() * count.to_int64() / limit.to_int64()
      assert_true(index.to_int64() >= start && index.to_int64() < end)
    }
    // not the same place in every run
    if count >= 10 * limit {
      let places = chosen.map(index => index % (count / limit))
      places.sort()
      places.dedup()
      assert_true(places.length() > 5)
    }
    assert_eq(choose(count, limit), chosen)
  }
}
