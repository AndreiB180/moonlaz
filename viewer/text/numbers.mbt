///|
/// With commas between the thousands.
pub fn grouped(count : Int32) -> String {
  let digits = count.to_string()
  let out = StringBuilder()
  for i, digit in digits {
    if i > 0 && (digits.length() - i) % 3 == 0 {
      out.write_char(',')
    }
    out.write_char(digit)
  }
  out.to_string()
}

///|
/// With a fixed number of digits after the point.
pub fn fixed(value : Double, digits : Int32) -> String {
  let mut factor = 1L
  for _ in 0..<digits {
    factor *= 10
  }
  let scaled = (value.abs() * factor.to_double()).round()
  // beyond that, there are no digits after the point to speak of
  guard scaled < 9.0e15 else { return value.to_string() }
  let number = scaled.to_int64()
  let sign = if value < 0 && number > 0 { "-" } else { "" }
  let whole = "\{sign}\{number / factor}"
  if digits == 0 {
    whole
  } else {
    let rest = (number % factor).to_string().pad_start(digits, '0')
    "\{whole}.\{rest}"
  }
}

///|
/// How many digits after the point coordinates need that are multiples of `step`.
pub fn digits_for(step : Double) -> Int32 {
  let mut digits = 0
  let mut rest = step.abs()
  while digits < 9 && (rest - rest.round()).abs() > 1.0e-6 * rest {
    rest *= 10
    digits += 1
  }
  digits
}
