///|
/// Exact rational number `num / den` with `den > 0` and `gcd(|num|, den) == 1`.
/// Used to represent musical durations and timestamps as exact fractions of a
/// whole note so cumulative tick conversion never suffers from drift.
#derive(Debug, Eq, ToJson)
pub struct Rat {
  num : Int64
  den : Int64
}

///|
fn gcd64(a : Int64, b : Int64) -> Int64 {
  let x = if a < 0L { -a } else { a }
  let y = if b < 0L { -b } else { b }
  for u = x, v = y; v != 0L; {
    continue v, u % v
  } nobreak {
    if u == 0L {
      1L
    } else {
      u
    }
  }
}

///|
/// Construct a normalized rational `num / den`. Panics if `den == 0`.
pub fn Rat::new(num : Int64, den : Int64) -> Rat {
  if den == 0L {
    abort("Rat::new: zero denominator")
  }
  if num == 0L {
    return { num: 0L, den: 1L, }
  }
  if den == 1L {
    return { num, den: 1L, }
  }
  let (n, d) = if den < 0L { (-num, -den) } else { (num, den) }
  if d == 1L {
    return { num: n, den: 1L, }
  }
  let g = gcd64(n, d)
  { num: n / g, den: d / g, }
}

///|
/// Construct a normalized rational from 32-bit integers.
pub fn Rat::from_ints(num : Int32, den : Int32) -> Rat {
  Rat::new(num.to_int64(), den.to_int64())
}

///|
/// Construct an integer as a rational `n / 1`.
pub fn Rat::from_int(n : Int32) -> Rat {
  { num: n.to_int64(), den: 1L, }
}

///|
/// Zero rational `0 / 1`.
pub fn Rat::zero() -> Rat {
  { num: 0L, den: 1L, }
}

///|
/// Unit rational `1 / 1`.
pub fn Rat::one() -> Rat {
  { num: 1L, den: 1L, }
}

///|
pub fn Rat::is_zero(self : Rat) -> Bool {
  self.num == 0L
}

///|
pub fn Rat::is_positive(self : Rat) -> Bool {
  self.num > 0L
}

///|
/// Convert rational value to `Double`.
pub fn Rat::to_double(self : Rat) -> Double {
  self.num.to_double() / self.den.to_double()
}

///|
/// Convert a whole-note fraction to integer MIDI ticks (rounded to nearest).
pub fn Rat::to_ticks(self : Rat, whole_note_ticks : Int32) -> Int32 {
  let scaled = self.num * whole_note_ticks.to_int64()
  let rounded = if scaled >= 0L {
    (scaled + self.den / 2L) / self.den
  } else {
    (scaled - self.den / 2L) / self.den
  }
  rounded.to_int()
}

///|
pub impl Add for Rat with fn add(self : Rat, other : Rat) -> Rat {
  if other.num == 0L {
    return self
  }
  if self.num == 0L {
    return other
  }
  if self.den == other.den {
    return Rat::new(self.num + other.num, self.den)
  }
  Rat::new(self.num * other.den + other.num * self.den, self.den * other.den)
}

///|
pub impl Sub for Rat with fn sub(self : Rat, other : Rat) -> Rat {
  if other.num == 0L {
    return self
  }
  if self.den == other.den {
    return Rat::new(self.num - other.num, self.den)
  }
  Rat::new(self.num * other.den - other.num * self.den, self.den * other.den)
}

///|
pub impl Mul for Rat with fn mul(self : Rat, other : Rat) -> Rat {
  if (other.num == 1L && other.den == 1L) || self.num == 0L {
    return self
  }
  if (self.num == 1L && self.den == 1L) || other.num == 0L {
    return other
  }
  Rat::new(self.num * other.num, self.den * other.den)
}

///|
pub impl Div for Rat with fn div(self : Rat, other : Rat) -> Rat {
  if other.num == 1L && other.den == 1L {
    return self
  }
  Rat::new(self.num * other.den, self.den * other.num)
}

///|
pub impl Compare for Rat with fn compare(self : Rat, other : Rat) -> Int32 {
  let lhs = self.num * other.den
  let rhs = other.num * self.den
  if lhs < rhs {
    -1
  } else if lhs > rhs {
    1
  } else {
    0
  }
}

///|
pub impl Show for Rat with fn output(self : Rat, logger : &Logger) -> Unit {
  if self.den == 1L {
    logger.write_string("\{self.num}")
  } else {
    logger.write_string("\{self.num}/\{self.den}")
  }
}
