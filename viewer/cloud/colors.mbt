///|
/// A color in the way HTML writes it, 0xrrggbb.
#derive(Eq, Debug)
pub(all) struct Rgb(Int32)

///|
pub fn Rgb::of(red : Int32, green : Int32, blue : Int32) -> Rgb {
  Rgb((red << 16) | (green << 8) | blue)
}

///|
/// Red, green and blue, 0 to 255.
pub fn Rgb::parts(self : Rgb) -> (Int32, Int32, Int32) {
  let Rgb(value) = self
  (value >> 16, (value >> 8) & 255, value & 255)
}

///|
/// For the notation of style sheets.
pub impl Show for Rgb with fn output(self, logger) {
  let Rgb(value) = self
  logger.write_string("#")
  logger.write_string((value + 0x1000000).to_string(radix=16)[1:].to_owned())
}

///|
/// Colors for the heights, from low to high: viridis without its darkest quarter,
/// which would not be visible on a dark ground.
let heights : ReadOnlyArray[Rgb] = [
  Rgb(0x3e4c8a),
  Rgb(0x31688e),
  Rgb(0x26828e),
  Rgb(0x1f9e89),
  Rgb(0x35b779),
  Rgb(0x6ece58),
  Rgb(0xb5de2b),
  Rgb(0xfde725),
]

///|
let intensities : ReadOnlyArray[Rgb] = [Rgb(0x404040), Rgb(0xffffff)]

///|
/// Colors of the classes that the LAS standard defines, by their code.
let classes : ReadOnlyArray[Rgb] = [
  Rgb(0x8c8c8c), // never classified
  Rgb(0xb4b4b4), // unclassified
  Rgb(0xb58a55), // ground
  Rgb(0xa9cf6a), // low vegetation
  Rgb(0x6cae4c), // medium vegetation
  Rgb(0x2f8540), // high vegetation
  Rgb(0xd9694a), // building
  Rgb(0xd13b7a), // low point
  Rgb(0x757575), // reserved
  Rgb(0x4a90d9), // water
  Rgb(0x9173c7), // rail
  Rgb(0x7d8794), // road surface
  Rgb(0xd8cfae), // overlap
  Rgb(0xe8c547), // wire guard
  Rgb(0xf0dc7a), // wire conductor
  Rgb(0xe09f3e), // transmission tower
  Rgb(0xc98bd0), // wire connector
  Rgb(0x86b9cf), // bridge deck
  Rgb(0xff5fa8), // high noise
  Rgb(0xb0836f), // overhead structure
  Rgb(0x8a6b43), // ignored ground
  Rgb(0xe6f1f7), // snow
  Rgb(0x5f6f8a), // temporal exclusion
]

///|
pub fn class_color(code : Int32) -> Rgb {
  classes.get(code).unwrap_or(Rgb(0x757575))
}

///|
/// The colors from low to high, or `None` if they do not stand for numbers.
pub fn Mode::scale(self : Mode) -> ReadOnlyArray[Rgb]? {
  match self {
    Height => Some(heights)
    Intensity => Some(intensities)
    Class | Color => None
  }
}

///|
/// The color at a place between 0 and 1 of a scale.
fn color_at(scale : ReadOnlyArray[Rgb], place : Double) -> Rgb {
  let place = place.clamp(min=0, max=1) * (scale.length() - 1).to_double()
  let index = place.to_int().min(scale.length() - 2)
  let rest = place - index.to_double()
  let (r, g, b) = scale[index].parts()
  let (r2, g2, b2) = scale[index + 1].parts()
  fn between(from : Int32, to : Int32) {
    (from.to_double() + rest * (to - from).to_double()).round().to_int()
  }

  Rgb::of(between(r, r2), between(g, g2), between(b, b2))
}

///|
/// The colors of all points that are drawn, four bytes each: red, green, blue, 255.
pub fn Cloud::colors(self : Cloud, mode : Mode) -> Bytes {
  let { report, points, } = self
  let count = points.length() / RECORD_SIZE
  let out = FixedArray::make(4 * count, b'\xff')
  fn paint(color : (Int32) -> Rgb) {
    for i in 0..<count {
      let (red, green, blue) = color(i * RECORD_SIZE).parts()
      out[4 * i] = red.to_byte()
      out[4 * i + 1] = green.to_byte()
      out[4 * i + 2] = blue.to_byte()
    }
  }

  // the colors of a scale in 256 steps
  fn along(
    scale : ReadOnlyArray[Rgb],
    range : (Double, Double),
    value : (Int32) -> Double,
  ) {
    let steps = FixedArray::makei(256, i => color_at(scale, i.to_double() / 255))
    let (low, high) = range
    let factor = if high > low { 255.0 / (high - low) } else { 0.0 }
    paint(at => {
      let step = ((value(at) - low) * factor).clamp(min=0, max=255)
      steps[step.round().to_int()]
    })
  }

  match mode {
    Height => {
      let middle = (report.low.2 + report.high.2) / 2
      let (low, high) = report.heights
      along(heights, (low - middle, high - middle), at => {
        let bits = points[:].unsafe_read_uint32_le(at + 8)
        Float::reinterpret_from_uint(bits).to_double()
      })
    }
    Intensity =>
      along(intensities, report.intensities, at => {
        load_uint16(points, at + INTENSITY_AT).to_double()
      })
    Class => paint(at => class_color(points[at + CLASS_AT].to_int()))
    Color => {
      // some programs write numbers up to 255 only
      let shift = if self.has_deep_colors() { 8 } else { 0 }
      paint(at => {
        fn part(i : Int32) {
          load_uint16(points, at + COLOR_AT + 2 * i) >> shift
        }

        Rgb::of(part(0), part(1), part(2))
      })
    }
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Whether some red, green or blue needs more than eight bits.
fn Cloud::has_deep_colors(self : Cloud) -> Bool {
  for at = COLOR_AT; at < self.points.length(); at = at + RECORD_SIZE {
    if self.points[at + 1] != 0 ||
      self.points[at + 3] != 0 ||
      self.points[at + 5] != 0 {
      return true
    }
  }
  false
}
