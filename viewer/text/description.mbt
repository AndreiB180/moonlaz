///|
/// What the page says about a file.
#derive(ToJson)
pub struct Description {
  /// Names and values.
  facts : Array[(String, String)]
  /// The name of an axis, the least and the greatest coordinate.
  extent : Array[(String, String, String)]
  classes : Array[ClassRow]
  modes : Array[ModeChoice]
}

///|
#derive(ToJson)
pub struct ClassRow {
  code : Int32
  name : String
  count : String
  color : String
}

///|
#derive(ToJson)
pub struct ModeChoice {
  mode : @cloud.Mode
  name : String
}

///|
pub fn Language::describe(
  self : Language,
  report : @cloud.Report,
) -> Description {
  let words = self.words()
  let facts = [(words.points, grouped(report.count))]
  if report.shown < report.count {
    facts.push((words.shown, grouped(report.shown)))
  }
  facts.push((words.format, report.format.to_string()))
  if report.seconds is Some(seconds) {
    facts.push((words.time, self.duration(seconds)))
  }
  fn axis(name : String, scale : Double, low : Double, high : Double) {
    let digits = digits_for(scale)
    (name, fixed(low, digits), fixed(high, digits))
  }

  let { scale, low, high, .. } = report
  {
    facts,
    extent: [
      axis("X", scale.0, low.0, high.0),
      axis("Y", scale.1, low.1, high.1),
      axis("Z", scale.2, low.2, high.2),
    ],
    classes: [
      for row in report.classes => {
        let (code, count) = row
        {
          code,
          name: self.class_name(code),
          count: grouped(count),
          color: "\{@cloud.class_color(code)}",
        }
      }
    ],
    modes: [
      for mode in report.modes => { mode, name: self.mode(mode), }
    ],
  }
}

///|
fn Language::duration(self : Language, seconds : Double) -> String {
  if seconds < 1 {
    let time = seconds * 1000
    let number = fixed(time, if time < 10 { 1 } else { 0 })
    self.choose("\{number} ms", "\{number} 毫秒")
  } else {
    let number = fixed(seconds, 2)
    self.choose("\{number} s", "\{number} 秒")
  }
}

///|
/// The colors that stand for numbers, and what the first and the last one stand for.
#derive(ToJson)
pub struct Legend {
  colors : Array[String]
  low : String
  high : String
}

///|
/// `None` if the colors do not stand for numbers.
pub fn legend(report : @cloud.Report, mode : @cloud.Mode) -> Legend? {
  guard mode.scale() is Some(scale) else { return None }
  let ((low, high), digits) = match mode {
    Height => (report.heights, digits_for(report.scale.2))
    _ => (report.intensities, 0)
  }
  Some({
    colors: [
      for color in scale => "\{color}"
    ],
    low: fixed(low, digits),
    high: fixed(high, digits),
  })
}
