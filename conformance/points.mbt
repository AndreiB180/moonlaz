///|
/// What test points look like.
#derive(Eq, Debug)
pub(all) enum Look {
  /// A scanner sweeping over terrain; every field varies.
  Scan
  /// Like `Scan`, but some fields never change.
  Frozen
  /// Every byte is random.
  Noise
  /// Each byte keeps its value with probability 7/8.
  Flicker
  /// All points are equal.
  Constant
}

///|
/// Sizes of the records of the point formats.
let record_sizes : ReadOnlyArray[Int32] = [
  20, 28, 26, 34, 57, 63, 30, 36, 38, 59, 67,
]

///|
let old_returns : ReadOnlyArray[Int32] = [1, 1, 1, 2, 2, 3, 4, 5, 7]

///|
let new_returns : ReadOnlyArray[Int32] = [
  1, 1, 1, 1, 2, 2, 3, 4, 5, 6, 8, 11, 15,
]

///|
/// Little-endian numbers in a growing array.
priv struct Output(Array[Byte])

///|
fn Output::put(self : Output, value : Int32, bytes : Int32) -> Unit {
  for i in 0..<bytes {
    self.0.push((value >> (8 * i)).to_byte())
  }
}

///|
fn Output::put64(self : Output, value : UInt64) -> Unit {
  self.put(value.to_uint().reinterpret_as_int(), 4)
  self.put((value >> 32).to_uint().reinterpret_as_int(), 4)
}

///|
/// See the class of the same name in `tools/points.py`.
priv struct Scanner {
  random : Random
  format : Int32
  extra : Int32
  mut x : Int32
  mut y : Int32
  mut z : Int32
  mut direction : Int32
  mut edge : Int32
  /// Returns of the pulse that are still to come.
  mut left : Int32
  mut number : Int32
  mut returns : Int32
  mut channel : Int32
  mut time : UInt64
  saved : FixedArray[UInt64]
  mut slot : Int32
  interval : Int32
  mut burst : Int32
  mut event : Int32
  mut class : Int32
  mut flags : Int32
  mut user : Int32
  mut source : Int32
  rgb : FixedArray[Int32]
  wide_color : Bool
  mut nir : Int32
  mut descriptor : Int32
  mut wave_offset : UInt64
  mut wave_size : Int32
  mut walk : Int32
}

///|
fn Scanner::new(random : Random, format : Int32, extra : Int32) -> Scanner {
  let x = random.below(2000000) - 1000000
  let y = random.below(2000000) - 1000000
  let z = random.below(100000)
  let channel = random.below(4)
  let time = 0x41B1E1A300000000UL + random.below(1 << 28).to_uint64()
  let interval = 100 + random.below(200)
  let user = random.below(256)
  let source = 1 + random.below(100)
  let rgb = FixedArray::makei(3, _ => random.below(65536))
  let wide_color = random.below(2) == 1
  let nir = random.below(65536)
  {
    random,
    format,
    extra,
    x,
    y,
    z,
    direction: 1,
    edge: 0,
    left: 0,
    number: 0,
    returns: 0,
    channel,
    time,
    saved: FixedArray::make(4, time),
    slot: 0,
    interval,
    burst: 0,
    event: 0,
    class: 2,
    flags: 0,
    user,
    source,
    rgb,
    wide_color,
    nir,
    descriptor: 1,
    wave_offset: (60 + random.below(1000)).to_uint64(),
    wave_size: 512,
    walk: 0,
  }
}

///|
fn Scanner::pulse(self : Scanner) -> Unit {
  let r = self.random
  if r.below(4) == 0 {
    self.channel = r.below(4)
  }
  self.returns = r.pick(if self.format < 6 { old_returns } else { new_returns })
  self.left = self.returns
  self.number = 0
  self.x += self.direction * (60 + r.below(25))
  self.edge = 0
  if r.below(80) == 0 {
    self.direction = -self.direction
    self.edge = 1
    self.y += 130 + r.below(9)
  }
  if self.burst > 0 {
    self.burst -= 1
  } else {
    self.event = r.below(16)
    self.burst = if r.below(8) == 0 { 5 } else { 0 }
  }
  let interval = self.interval
  let step = match self.event {
    0..<9 => (interval + r.below(5) - 2).to_int64()
    9 => 0
    10 => {
      let step = interval * (2 + r.below(8))
      (step + r.below(9)).to_int64()
    }
    11 => {
      let step = interval * (10 + r.below(480))
      (step + r.below(99)).to_int64()
    }
    12 => (interval * (501 + r.below(4000))).to_int64()
    13 => {
      let step = -interval * (1 + r.below(8))
      (step + r.below(9)).to_int64()
    }
    14 => (-interval * (11 + r.below(500))).to_int64()
    _ =>
      if r.below(4) == 0 {
        self.saved[self.slot] = self.time
        self.slot = (self.slot + 1) & 3
        0x200000000L + r.next().to_int64()
      } else {
        // go back to a time that was left before
        let time = self.saved[r.below(4)]
        self.saved[self.slot] = self.time
        self.time = time
        r.below(100).to_int64()
      }
  }
  self.time += step.reinterpret_as_uint64()
}

///|
fn Scanner::scan(self : Scanner, out : Output) -> Unit {
  let r = self.random
  if self.left == 0 {
    self.pulse()
  }
  self.number += 1
  self.left -= 1
  if self.left > 1 && r.below(12) == 0 {
    self.number += 1
    self.left -= 1
  }
  let number = self.number
  let returns = self.returns
  self.z += r.below(9) - 4
  out.put(self.x + (number - 1) * (r.below(7) - 3), 4)
  out.put(self.y + r.below(11) - 5, 4)
  out.put(self.z + (returns - number) * (300 + r.below(50)), 4)
  out.put((4800 >> number) + r.below(90), 2)
  self.class = if r.below(20) == 0 {
    r.below(256)
  } else if number == returns {
    2
  } else {
    5
  }
  if r.below(15) == 0 {
    self.flags = r.below(16)
  }
  if r.below(10) == 0 {
    self.user = r.below(256)
  }
  if r.below(40) == 0 {
    self.source = r.below(65536)
  }
  let sweep = (if self.direction > 0 { 1 << 6 } else { 0 }) | (self.edge << 7)
  if self.format < 6 {
    let angle = (self.x >> 11) + r.below(2)
    out.put((number & 7) | ((returns & 7) << 3) | sweep, 1)
    out.put(self.class, 1)
    out.put(angle, 1)
    out.put(self.user, 1)
  } else {
    let angle = (self.x >> 4) + r.below(3)
    out.put(number | (returns << 4), 1)
    out.put(self.flags | (self.channel << 4) | sweep, 1)
    out.put(self.class, 1)
    out.put(self.user, 1)
    out.put(angle, 2)
  }
  out.put(self.source, 2)
  if !(self.format is (0 | 2)) {
    out.put64(self.time)
  }
  if self.format is (2 | 3 | 5 | 7 | 8 | 10) {
    self.color(out)
  }
  if self.format is (8 | 10) {
    match r.below(6) {
      0 => self.nir = r.below(65536)
      1..<4 => self.nir = (self.nir + r.below(41) - 20) & 0xffff
      _ => ()
    }
    out.put(self.nir, 2)
  }
  if self.format is (4 | 5 | 9 | 10) {
    self.wavepacket(out)
  }
  self.extra_bytes(out)
}

///|
fn Scanner::color(self : Scanner, out : Output) -> Unit {
  let r = self.random
  let rgb = self.rgb
  match r.below(6) {
    0 => rgb.fill(r.below(65536))
    1 =>
      for i in 0..<3 {
        rgb[i] = r.below(65536)
      }
    2..<5 =>
      for i in 0..<3 {
        rgb[i] = (rgb[i] + r.below(41) - 20) & 0xffff
      }
    _ => ()
  }
  for i in 0..<3 {
    if !self.wide_color {
      rgb[i] = rgb[i] & 0xff
    }
    out.put(rgb[i], 2)
  }
}

///|
fn Scanner::wavepacket(self : Scanner, out : Output) -> Unit {
  let r = self.random
  if r.below(6) == 0 {
    self.descriptor = r.below(4)
  }
  match r.below(10) {
    0..<6 => self.wave_offset += self.wave_size.to_uint64()
    7 => self.wave_offset += r.below(100000).to_uint64()
    8 => {
      let high = r.next().to_uint64()
      self.wave_offset = (high << 32) | r.next().to_uint64()
    }
    9 => self.wave_offset -= r.below(5000).to_uint64()
    _ => ()
  }
  if r.below(8) == 0 {
    self.wave_size = 100 + r.below(2000)
  }
  out.put(self.descriptor, 1)
  out.put64(self.wave_offset)
  out.put(self.wave_size, 4)
  out.put(0x44000000 + r.below(1 << 18), 4)
  for _ in 0..<3 {
    let sign = if r.below(5) == 0 { 1 << 31 } else { 0 }
    out.put(sign | (0x38000000 + r.below(4096)), 4)
  }
}

///|
fn Scanner::extra_bytes(self : Scanner, out : Output) -> Unit {
  self.walk = (self.walk + self.random.below(5) - 1) & 255
  for i in 0..<self.extra {
    out.put(
      match i & 3 {
        0 => self.walk
        1 => 7
        2 => self.random.below(256)
        _ => self.number
      },
      1,
    )
  }
}

///|
/// Records of `count` points of a format with `extra` extra bytes each.
pub fn make_points(
  random : Random,
  format : Int32,
  extra : Int32,
  count : Int32,
  look : Look,
) -> Bytes {
  let size = record_sizes[format] + extra
  let out = Output([])
  if look is (Noise | Flicker) {
    let last = FixedArray::make(size, 0)
    for i in 0..<count {
      for k in 0..<size {
        if look is Noise || i == 0 || random.below(8) == 0 {
          last[k] = random.below(256)
        }
        out.put(last[k], 1)
      }
    }
    return Bytes::from_array(out.0)
  }
  let scanner = Scanner::new(random, format, extra)
  match look {
    Scan =>
      for _ in 0..<count {
        scanner.scan(out)
      }
    Constant => {
      scanner.scan(out)
      let first = out.0.copy()
      out.0.clear()
      for _ in 0..<count {
        out.0.append(first)
      }
    }
    _ => {
      // hold random pairs of bytes at their first values
      let frozen = FixedArray::makei((size + 1) / 2, k => {
        k >= 6 && random.below(3) > 0
      })
      for i in 0..<count {
        scanner.scan(out)
        for k in 0..<size {
          if frozen[k / 2] {
            out.0[i * size + k] = out.0[k]
          }
        }
      }
    }
  }
  Bytes::from_array(out.0)
}
