///|
/// An open file: the points, and where they are looked at from.
struct View {
  cloud : @cloud.Cloud
  gesture : @camera.Gesture
}

///|
/// Shows what `load` has read in a picture of so many pixels.
#export_name("open")
pub fn open(
  report : String,
  points : Bytes,
  width : Double,
  height : Double,
) -> View {
  let report : @cloud.Report = try! @json.from_json(@json.parse(report))
  let { low, high, .. } = report
  let half : @camera.Vector = {
    x: (high.0 - low.0) / 2,
    y: (high.1 - low.1) / 2,
    z: (high.2 - low.2) / 2,
  }
  {
    cloud: { report, points, },
    gesture: Gesture(Camera(half, width~, height~)),
  }
}

///|
/// The picture has another size now.
#export_name("resize")
pub fn resize(view : View, width : Double, height : Double) -> Unit {
  view.gesture.camera.resize(width, height)
}

///|
/// A finger or a button goes down. Positions are in pixels from the upper left corner
/// of the picture.
#export_name("press")
pub fn press(
  view : View,
  id : Int32,
  x : Double,
  y : Double,
  shifts : Bool,
) -> Unit {
  view.gesture.press(id, (x, y), shifts~)
}

///|
/// The result tells whether the picture has to be drawn again.
#export_name("move")
pub fn move_to(view : View, id : Int32, x : Double, y : Double) -> Bool {
  view.gesture.move_to(id, (x, y))
}

///|
#export_name("release")
pub fn release(view : View, id : Int32) -> Unit {
  view.gesture.release(id)
}

///|
#export_name("scroll")
pub fn scroll(view : View, x : Double, y : Double, down : Double) -> Unit {
  view.gesture.scroll((x, y), down)
}

///|
/// The matrix for the graphics card, column by column.
#export_name("matrix")
pub fn matrix(view : View) -> FixedArray[Double] {
  view.gesture.camera.matrix()
}

///|
/// How large to draw a point at the distance 1, in pixels.
#export_name("pointSize")
pub fn point_size(view : View) -> Double {
  view.gesture.camera.point_size(view.cloud.report.shown)
}

///|
/// Red, green, blue and 255 for each point. `mode` is one of those that `describe`
/// lists.
#export_name("colors")
pub fn colors(view : View, mode : String) -> Bytes {
  view.cloud.colors(parse_mode(mode))
}

///|
fn parse_mode(mode : String) -> @cloud.Mode {
  try! @json.from_json(Json::string(mode))
}

///|
/// A `@text.Legend`, or `undefined` if the colors do not stand for numbers.
#export_name("legend")
pub fn legend(view : View, mode : String) -> String? {
  @text.legend(view.cloud.report, parse_mode(mode)).map(legend => {
    as_text(legend)
  })
}

///|
/// A `@text.Description` of the file. `language` is a tag like `zh-CN`.
#export_name("describe")
pub fn describe(view : View, language : String) -> String {
  as_text(@text.Language::of(language).describe(view.cloud.report))
}

///|
/// The `@text.Words` of the page.
#export_name("words")
pub fn words(language : String) -> String {
  as_text(@text.Language::of(language).words())
}

///|
/// The sentence for a problem.
#export_name("message")
pub fn message(problem : String, language : String) -> String {
  let problem : @cloud.Problem = try! @json.from_json(@json.parse(problem))
  @text.Language::of(language).problem(problem)
}
