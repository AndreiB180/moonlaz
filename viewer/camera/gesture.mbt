///|
/// Follows the mouse or the fingers and moves the camera.
///
/// The mouse turns the cloud or, with another button, shifts it. So does one finger;
/// two fingers shift it and change its size.
pub struct Gesture {
  camera : Camera
  /// What is pressed at the moment, and where.
  priv mut pointers : Array[Pointer]
}

///|
priv struct Pointer {
  id : Int32
  shifts : Bool
  position : (Double, Double)
}

///|
pub fn Gesture::Gesture(camera : Camera) -> Gesture {
  { camera, pointers: [], }
}

///|
/// A button or a finger goes down.
pub fn Gesture::press(
  self : Gesture,
  id : Int32,
  position : (Double, Double),
  shifts~ : Bool,
) -> Unit {
  self.release(id)
  self.pointers.push({ id, shifts, position, })
}

///|
/// It goes up again.
pub fn Gesture::release(self : Gesture, id : Int32) -> Unit {
  self.pointers = self.pointers.filter(pointer => pointer.id != id)
}

///|
/// It moves. Whether the picture has changed is returned.
pub fn Gesture::move_to(
  self : Gesture,
  id : Int32,
  position : (Double, Double),
) -> Bool {
  guard self.pointers.iter().find_first(pointer => pointer.id == id)
    is Some(moved) else {
    return false
  }
  let before = moved.position
  match self.pointers {
    [_] =>
      if moved.shifts {
        self.camera.shift(before, position)
      } else {
        self.camera.turn(position.0 - before.0, position.1 - before.1)
      }
    [a, b, ..] if a.id == id || b.id == id => {
      let other = if a.id == id { b.position } else { a.position }
      let from = middle(before, other)
      let to = middle(position, other)
      self.camera.shift(from, to)
      let factor = distance(position, other) / distance(before, other)
      self.camera.zoom(factor.clamp(min=0.5, max=2), to)
    }
    _ => ()
  }
  self.pointers = self.pointers.map(pointer => {
    if pointer.id == id {
      { ..pointer, position, }
    } else {
      pointer
    }
  })
  true
}

///|
/// The wheel turns by so many pixels, down is positive.
pub fn Gesture::scroll(
  self : Gesture,
  position : (Double, Double),
  down : Double,
) -> Unit {
  let factor = @math.exp(-0.0015 * down.clamp(min=-300, max=300))
  self.camera.zoom(factor, position)
}

///|
fn middle(a : (Double, Double), b : (Double, Double)) -> (Double, Double) {
  ((a.0 + b.0) / 2, (a.1 + b.1) / 2)
}

///|
/// At least one pixel, to divide by it.
fn distance(a : (Double, Double), b : (Double, Double)) -> Double {
  let (x, y) = (a.0 - b.0, a.1 - b.1)
  (x * x + y * y).sqrt().max(1)
}
