///|
/// Parsed ABC 2.1 `m:` macro definition (either static text substitution or
/// pitch-relative transposing macro parameterized by `n` using `h..z` offsets).
priv struct MacroDef {
  replacement : String
  is_transposing : Bool
  prefix : Array[Char]
  suffix : Array[Char]
}

///|
fn string_to_chars(s : StringView) -> Array[Char] {
  let out : Array[Char] = []
  for ch in s {
    out.push(ch)
  }
  out
}

///|
fn parse_macro_def(spec : StringView) -> MacroDef? {
  let trimmed = spec.trim()
  guard trimmed.find("=") is Some(eq_idx) else { return None }
  let lhs = trimmed[:eq_idx].trim().to_owned()
  let rhs = trimmed[eq_idx + 1:].trim().to_owned()
  if lhs == "" {
    return None
  }
  match lhs.find("n") {
    Some(n_idx) => {
      let pre = lhs[:n_idx]
      let suf = lhs[n_idx + 1:]
      Some({
        replacement: rhs,
        is_transposing: true,
        prefix: string_to_chars(pre),
        suffix: string_to_chars(suf),
      })
    }
    None =>
      Some({
        replacement: rhs,
        is_transposing: false,
        prefix: string_to_chars(lhs),
        suffix: [],
      })
  }
}

///|
fn parse_user_symbol_def(spec : StringView) -> (Char, String)? {
  let trimmed = spec.trim()
  guard trimmed.find("=") is Some(eq_idx) else { return None }
  let lhs = trimmed[:eq_idx].trim()
  let rhs = trimmed[eq_idx + 1:].trim()
  let lhs_chars = string_to_chars(lhs)
  if lhs_chars.length() != 1 {
    return None
  }
  let sym = lhs_chars[0]
  // ABC 2.1 §4.16: user-redefinable symbols are `H..W`, `h..w`, and `~`
  let valid = sym == '~' ||
    (sym >= 'H' && sym <= 'W') ||
    (sym >= 'h' && sym <= 'w')
  if !valid {
    return None
  }
  let low_rhs = ascii_lower(rhs)
  let rhs_chars = string_to_chars(rhs)
  let has_delims = rhs_chars.length() >= 2 &&
    (
      (rhs_chars[0] == '!' && rhs_chars[rhs_chars.length() - 1] == '!') ||
      (rhs_chars[0] == '+' && rhs_chars[rhs_chars.length() - 1] == '+') ||
      (rhs_chars[0] == '"' && rhs_chars[rhs_chars.length() - 1] == '"')
    )
  let rep = if low_rhs == "!nil!" ||
    low_rhs == "!none!" ||
    low_rhs == "+nil+" ||
    low_rhs == "+none+" ||
    low_rhs == "nil" ||
    low_rhs == "none" {
    ""
  } else if !has_delims && parse_decoration_symbol(rhs) is Some(_) {
    "!\{rhs}!"
  } else {
    rhs.to_owned()
  }
  Some((sym, rep))
}

///|
fn format_diatonic_abc_pitch(step : DiatonicStep, octave : Int32) -> String {
  let sb = StringBuilder()
  if octave <= 4 {
    let ch = match step {
      C => 'C'
      D => 'D'
      E => 'E'
      F => 'F'
      G => 'G'
      A => 'A'
      B => 'B'
    }
    sb.write_char(ch)
    for _ in 0..<(4 - octave) {
      sb.write_char(',')
    }
  } else {
    let ch = match step {
      C => 'c'
      D => 'd'
      E => 'e'
      F => 'f'
      G => 'g'
      A => 'a'
      B => 'b'
    }
    sb.write_char(ch)
    for _ in 0..<(octave - 5) {
      sb.write_char('\'')
    }
  }
  sb.to_string()
}

///|
fn expand_transposing_replacement(
  replacement : String,
  base_step : DiatonicStep,
  base_octave : Int32,
) -> String {
  let steps : Array[DiatonicStep] = [C, D, E, F, G, A, B]
  let base_diatonic = base_octave * 7 + base_step.index()
  let chars = string_to_chars(replacement)
  let sb = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '"' {
      sb.write_char(ch)
      i += 1
      while i < chars.length() {
        let c = chars[i]
        sb.write_char(c)
        i += 1
        if c == '"' {
          break
        }
      }
    } else if ch == '!' {
      sb.write_char(ch)
      i += 1
      while i < chars.length() {
        let c = chars[i]
        sb.write_char(c)
        i += 1
        if c == '!' {
          break
        }
      }
    } else if ch == '[' &&
      i + 2 < chars.length() &&
      is_ascii_alpha(chars[i + 1]) &&
      chars[i + 2] == ':' {
      while i < chars.length() {
        let c = chars[i]
        sb.write_char(c)
        i += 1
        if c == ']' {
          break
        }
      }
    } else if ch >= 'h' && ch <= 'z' {
      let delta = ch.to_int() - 'n'.to_int()
      let target = base_diatonic + delta
      let mut oct = target / 7
      let mut rem = target % 7
      if rem < 0 {
        rem += 7
        oct -= 1
      }
      sb.write_string(format_diatonic_abc_pitch(steps[rem], oct))
      i += 1
    } else {
      sb.write_char(ch)
      i += 1
    }
  }
  sb.to_string()
}

///|
fn chars_match_at(
  chars : ArrayView[Char],
  pos : Int32,
  pattern : ArrayView[Char],
) -> Bool {
  if pos + pattern.length() > chars.length() {
    return false
  }
  for k in 0..<pattern.length() {
    if chars[pos + k] != pattern[k] {
      return false
    }
  }
  true
}

///|
fn try_apply_macro_at(
  chars : ArrayView[Char],
  pos : Int32,
  m : MacroDef,
) -> (String, Int32)? {
  if !chars_match_at(chars, pos, m.prefix) {
    return None
  }
  if !m.is_transposing {
    let end_pos = pos + m.prefix.length()
    if m.prefix.length() > 0 {
      let last_c = m.prefix[m.prefix.length() - 1]
      if (is_ascii_digit(last_c) || last_c == '/') &&
        end_pos < chars.length() &&
        (is_ascii_digit(chars[end_pos]) || chars[end_pos] == '/') {
        return None
      }
    }
    return Some((m.replacement, end_pos))
  }

  // Match target pitch `n` (an ABC note letter + optional octave modifiers `'` / `,`)
  let p_pos = pos + m.prefix.length()
  guard chars.get(p_pos) is Some(pitch_ch) &&
    DiatonicStep::from_abc_char(pitch_ch) is Some((step, base_oct)) else {
    return None
  }
  let mut oct = base_oct
  let mut cur = p_pos + 1
  while cur < chars.length() {
    match chars[cur] {
      '\'' => {
        oct += 1
        cur += 1
      }
      ',' => {
        oct -= 1
        cur += 1
      }
      _ => break
    }
  }
  if !chars_match_at(chars, cur, m.suffix) {
    return None
  }
  let end_pos = cur + m.suffix.length()
  // Prevent matching `~n2` against `~G23` or `~G2/3`
  if m.suffix.length() > 0 &&
    end_pos < chars.length() &&
    (is_ascii_digit(chars[end_pos]) || chars[end_pos] == '/') {
    return None
  }
  let expanded = expand_transposing_replacement(m.replacement, step, oct)
  Some((expanded, end_pos))
}

///|
/// Preprocess a raw ABC body chunk by expanding `m:` macros first and `U:` user
/// symbols second, leaving quoted strings, `!..!` decorations, and `[X:...]` inline
/// fields untouched.
fn preprocess_abc_body_chunk(
  chunk : StringView,
  macros : ArrayView[MacroDef],
  user_symbols : Map[Char, String],
) -> String {
  if macros.length() == 0 && user_symbols.length() == 0 {
    return chunk.to_owned()
  }

  // Sort macro candidates from most specific (longest fixed pattern) to least specific
  let ordered_macros : Array[MacroDef] = []
  for m in macros {
    ordered_macros.push(m)
  }
  ordered_macros.sort_by((a, b) => {
    let len_a = a.prefix.length() + a.suffix.length()
    let len_b = b.prefix.length() + b.suffix.length()
    if len_a != len_b {
      len_b.compare(len_a)
    } else if !a.is_transposing && b.is_transposing {
      -1
    } else if a.is_transposing && !b.is_transposing {
      1
    } else {
      0
    }
  })

  // Pass 1: expand `m:` macros
  let after_macros = if ordered_macros.length() == 0 {
    chunk.to_owned()
  } else {
    let chars = string_to_chars(chunk)
    let sb = StringBuilder()
    let mut i = 0
    while i < chars.length() {
      let ch = chars[i]
      if ch == '"' {
        sb.write_char(ch)
        i += 1
        while i < chars.length() {
          let c = chars[i]
          sb.write_char(c)
          i += 1
          if c == '\\' && i < chars.length() {
            sb.write_char(chars[i])
            i += 1
          } else if c == '"' {
            break
          }
        }
      } else if ch == '!' || ch == '+' {
        let delim = ch
        sb.write_char(ch)
        i += 1
        while i < chars.length() {
          let c = chars[i]
          sb.write_char(c)
          i += 1
          if c == delim {
            break
          }
        }
      } else if ch == '[' &&
        i + 2 < chars.length() &&
        is_ascii_alpha(chars[i + 1]) &&
        chars[i + 2] == ':' {
        while i < chars.length() {
          let c = chars[i]
          sb.write_char(c)
          i += 1
          if c == ']' {
            break
          }
        }
      } else {
        let mut matched = false
        for m in ordered_macros {
          if try_apply_macro_at(chars, i, m) is Some((rep, next_i)) {
            sb.write_string(rep)
            i = next_i
            matched = true
            break
          }
        }
        if !matched {
          sb.write_char(ch)
          i += 1
        }
      }
    }
    sb.to_string()
  }

  // Pass 2: expand `U:` user-definable single-character symbols
  if user_symbols.length() == 0 {
    return after_macros
  }
  let chars2 = string_to_chars(after_macros)
  let sb2 = StringBuilder()
  let mut j = 0
  while j < chars2.length() {
    let ch = chars2[j]
    if ch == '"' {
      sb2.write_char(ch)
      j += 1
      while j < chars2.length() {
        let c = chars2[j]
        sb2.write_char(c)
        j += 1
        if c == '\\' && j < chars2.length() {
          sb2.write_char(chars2[j])
          j += 1
        } else if c == '"' {
          break
        }
      }
    } else if ch == '!' || ch == '+' {
      let delim = ch
      sb2.write_char(ch)
      j += 1
      while j < chars2.length() {
        let c = chars2[j]
        sb2.write_char(c)
        j += 1
        if c == delim {
          break
        }
      }
    } else if ch == '[' &&
      j + 2 < chars2.length() &&
      is_ascii_alpha(chars2[j + 1]) &&
      chars2[j + 2] == ':' {
      while j < chars2.length() {
        let c = chars2[j]
        sb2.write_char(c)
        j += 1
        if c == ']' {
          break
        }
      }
    } else if user_symbols.get(ch) is Some(rep) {
      sb2.write_string(rep)
      j += 1
    } else {
      sb2.write_char(ch)
      j += 1
    }
  }
  sb2.to_string()
}
