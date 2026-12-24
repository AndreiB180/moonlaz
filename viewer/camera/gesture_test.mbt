///|
fn start() -> (@camera.Gesture, @camera.Camera) {
  let camera = @camera.Camera({ x: 100, y: 100, z: 10, }, width=600, height=600)
  (@camera.Gesture(camera), camera)
}

///|
test "one button turns, another one shifts" {
  let (gesture, camera) = start()
  let (heading, elevation, target) = (
    camera.heading,
    camera.elevation,
    camera.target,
  )
  // nothing is pressed
  assert_false(gesture.move_to(1, (300, 300)))
  gesture.press(1, (300, 300), shifts=false)
  assert_true(gesture.move_to(1, (340, 320)))
  assert_true(camera.heading > heading && camera.elevation > elevation)
  assert_eq(camera.target, target)
  gesture.release(1)
  assert_false(gesture.move_to(1, (300, 300)))
  let (heading, elevation) = (camera.heading, camera.elevation)
  gesture.press(1, (300, 300), shifts=true)
  assert_true(gesture.move_to(1, (340, 320)))
  assert_eq((camera.heading, camera.elevation), (heading, elevation))
  assert_true(camera.target != target)
}

///|
test "two fingers" {
  let (gesture, camera) = start()
  let distance = camera.distance
  let point : @camera.Vector = { x: 10, y: 10, z: 0, }
  let (x, y) = camera.project(point).unwrap()
  // around the point, twice as far apart at the end, and 30 pixels to the right
  gesture.press(1, (x - 50, y), shifts=false)
  gesture.press(2, (x + 50, y), shifts=false)
  for i in 1..<=10 {
    let step = i.to_double()
    assert_true(gesture.move_to(1, (x - 50 - 2 * step, y)))
    assert_true(gesture.move_to(2, (x + 50 + 8 * step, y)))
  }
  assert_true(near(camera.distance, distance / 2))
  let (x2, y2) = camera.project(point).unwrap()
  assert_true(near(x2, x + 30) && near(y2, y))
  // a third one does nothing
  gesture.press(3, (0, 0), shifts=false)
  let before = (camera.heading, camera.distance, camera.target)
  gesture.move_to(3, (100, 100)) |> ignore
  assert_eq((camera.heading, camera.distance, camera.target), before)
  // without the first two, it goes on alone from where it is
  gesture.release(1)
  gesture.release(2)
  let heading = camera.heading
  gesture.move_to(3, (101, 100)) |> ignore
  assert_true(near(camera.heading, heading + 2.5 / 600))
}

///|
test "the wheel" {
  let (gesture, camera) = start()
  let distance = camera.distance
  gesture.scroll((200, 400), -100)
  assert_true(camera.distance < distance)
  gesture.scroll((200, 400), 100)
  assert_true(near(camera.distance, distance))
  // no jumps, whatever a mouse reports
  gesture.scroll((200, 400), 1.0e9)
  assert_true(camera.distance < 2 * distance)
}
