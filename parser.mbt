///|
priv struct CharCursor {
  chars : Array[Char]
  mut pos : Int32
  line : Int32
}

///|
fn CharCursor::new(s : StringView, line : Int32) -> CharCursor {
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  { chars, pos: 0, line, }
}

///|
fn CharCursor::eof(self : CharCursor) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn CharCursor::peek(self : CharCursor) -> Char? {
  self.chars.get(self.pos)
}

///|
fn CharCursor::peek_at(self : CharCursor, offset : Int32) -> Char? {
  self.chars.get(self.pos + offset)
}

///|
fn CharCursor::advance(self : CharCursor) -> Char? {
  match self.chars.get(self.pos) {
    Some(ch) => {
      self.pos += 1
      Some(ch)
    }
    None => None
  }
}

///|
fn CharCursor::skip_spaces(self : CharCursor) -> Unit {
  while self.peek() is Some(' ' | '\t') {
    self.pos += 1
  }
}

///|
fn is_ascii_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}

///|
fn is_ascii_alpha(ch : Char) -> Bool {
  (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
}

///|
fn ascii_lower(s : StringView) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      let code = ch.to_int() + 32
      sb.write_char(code.unsafe_to_char())
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn CharCursor::parse_uint_opt(self : CharCursor) -> Int32? {
  if !(self.peek() is Some(first) && is_ascii_digit(first)) {
    return None
  }
  let mut acc = 0
  while self.peek() is Some(ch) && is_ascii_digit(ch) {
    acc = acc * 10 + (ch.to_int() - '0'.to_int())
    self.pos += 1
  }
  Some(acc)
}

///|
/// Parse an ABC note/rest/chord duration multiplier (`2`, `/`, `//`, `/4`, `3/2`, `3/`).
fn CharCursor::parse_duration_multiplier(self : CharCursor) -> Rat {
  let num_opt = self.parse_uint_opt()
  if self.peek() is Some('/') {
    let mut slash_count = 0
    while self.peek() is Some('/') {
      slash_count += 1
      self.pos += 1
    }
    let num = num_opt.unwrap_or(1)
    match self.parse_uint_opt() {
      Some(den) =>
        if den <= 0 {
          Rat::from_int(num)
        } else {
          let mut extra = 1
          for _ in 1..<slash_count {
            extra *= 2
          }
          Rat::from_ints(num, den * extra)
        }
      None => {
        let mut den = 1
        for _ in 0..<slash_count {
          den *= 2
        }
        Rat::from_ints(num, den)
      }
    }
  } else {
    match num_opt {
      Some(n) => if n <= 0 { Rat::one() } else { Rat::from_int(n) }
      None => Rat::one()
    }
  }
}

///|
/// Parse an optional accidental (`^`, `^^`, `_`, `__`, `=`, quarter-tones `^/`, `_/`, `^3/2`, `_3/2`,
/// or arbitrary rational microtones `^p/q`, `_p/q`, `^/q`, `_/q`).
fn CharCursor::parse_accidental_opt(self : CharCursor) -> Accidental? {
  match self.peek() {
    Some('^') => {
      self.pos += 1
      if self.peek() is Some('^') {
        self.pos += 1
        Some(DoubleSharp)
      } else if self.peek() is Some('/') {
        self.pos += 1
        let den = self.parse_uint_opt().unwrap_or(2)
        if den <= 0 {
          Some(Sharp)
        } else if den == 1 {
          Some(Sharp)
        } else if den == 2 {
          Some(QuarterSharp)
        } else {
          Some(Fractional(num=1, den~))
        }
      } else if self.peek() is Some(d) && is_ascii_digit(d) {
        let saved = self.pos
        let num = self.parse_uint_opt().unwrap_or(1)
        if self.peek() is Some('/') {
          self.pos += 1
          let den = self.parse_uint_opt().unwrap_or(2)
          if den <= 0 {
            Some(Sharp)
          } else if num == 0 {
            Some(Natural)
          } else if num == 1 && den == 2 {
            Some(QuarterSharp)
          } else if num == 3 && den == 2 {
            Some(ThreeQuarterSharp)
          } else if num == den {
            Some(Sharp)
          } else if num == 2 * den {
            Some(DoubleSharp)
          } else {
            Some(Fractional(num~, den~))
          }
        } else {
          self.pos = saved
          Some(Sharp)
        }
      } else {
        Some(Sharp)
      }
    }
    Some('_') => {
      self.pos += 1
      if self.peek() is Some('_') {
        self.pos += 1
        Some(DoubleFlat)
      } else if self.peek() is Some('/') {
        self.pos += 1
        let den = self.parse_uint_opt().unwrap_or(2)
        if den <= 0 {
          Some(Flat)
        } else if den == 1 {
          Some(Flat)
        } else if den == 2 {
          Some(QuarterFlat)
        } else {
          Some(Fractional(num=-1, den~))
        }
      } else if self.peek() is Some(d) && is_ascii_digit(d) {
        let saved = self.pos
        let num = self.parse_uint_opt().unwrap_or(1)
        if self.peek() is Some('/') {
          self.pos += 1
          let den = self.parse_uint_opt().unwrap_or(2)
          if den <= 0 {
            Some(Flat)
          } else if num == 0 {
            Some(Natural)
          } else if num == 1 && den == 2 {
            Some(QuarterFlat)
          } else if num == 3 && den == 2 {
            Some(ThreeQuarterFlat)
          } else if num == den {
            Some(Flat)
          } else if num == 2 * den {
            Some(DoubleFlat)
          } else {
            Some(Fractional(num=-num, den~))
          }
        } else {
          self.pos = saved
          Some(Flat)
        }
      } else {
        Some(Flat)
      }
    }
    Some('=') => {
      self.pos += 1
      Some(Natural)
    }
    _ => None
  }
}

///|
/// Parse a pitch (`accidental? + pitch_letter + octave_modifiers*`).
fn CharCursor::parse_pitch(self : CharCursor) -> PitchSpec raise AbcError {
  let accidental = self.parse_accidental_opt()
  guard self.advance() is Some(ch) else {
    raise ParseError(line=self.line, message="Unexpected end of line in pitch")
  }
  guard DiatonicStep::from_abc_char(ch) is Some((step, base_octave)) else {
    raise ParseError(
      line=self.line,
      message="Expected ABC note letter A-G or a-g, got '\{ch}'",
    )
  }
  let mut octave = base_octave
  while self.peek() is Some(mod_ch) {
    match mod_ch {
      '\'' => {
        octave += 1
        self.pos += 1
      }
      ',' => {
        octave -= 1
        self.pos += 1
      }
      _ => break
    }
  }
  { accidental, step, octave, }
}

///|
/// Parse a full note (`pitch + duration + optional immediate tie`).
fn CharCursor::parse_note(self : CharCursor) -> NoteSpec raise AbcError {
  let pitch = self.parse_pitch()
  let duration = self.parse_duration_multiplier()
  let tied = if self.peek() is Some('-') {
    self.pos += 1
    true
  } else {
    false
  }
  { pitch, duration, tied, }
}

///|
/// Parse ending numbers such as `1`, `2`, `1,3`, `1-3`.
fn CharCursor::parse_ending_numbers(self : CharCursor) -> Array[Int32] {
  let nums : Array[Int32] = []
  while self.parse_uint_opt() is Some(first) {
    if self.peek() is Some('-') {
      self.pos += 1
      match self.parse_uint_opt() {
        Some(last) =>
          if last >= first && last - first <= 32 {
            for k in first..<=last {
              nums.push(k)
            }
          } else {
            nums.push(first)
          }
        None => nums.push(first)
      }
    } else {
      nums.push(first)
    }
    if self.peek() is Some(',') {
      self.pos += 1
    } else {
      break
    }
  }
  nums
}

///|
fn parse_part_group(cur : CharCursor, stop_on_paren : Bool) -> Array[Char] {
  let out : Array[Char] = []
  while !cur.eof() {
    guard cur.peek() is Some(ch) else { break }
    if ch == ')' && stop_on_paren {
      cur.pos += 1
      break
    }
    if ch >= 'A' && ch <= 'Z' {
      cur.pos += 1
      let count = cur.parse_uint_opt().unwrap_or(1).clamp(min=1, max=32)
      for _ in 0..<count {
        out.push(ch)
      }
    } else if ch == '(' {
      cur.pos += 1
      let sub = parse_part_group(cur, true)
      let count = cur.parse_uint_opt().unwrap_or(1).clamp(min=1, max=32)
      for _ in 0..<count {
        for item in sub {
          out.push(item)
        }
      }
    } else {
      cur.pos += 1
    }
  }
  out
}

///|
/// Parse a header `P:` part playback order specification such as `"AABB"`, `"A.B.A"`, or `"(AB)2C"`.
pub fn parse_part_order(spec : StringView) -> Array[Char] {
  let cur = CharCursor::new(spec.trim(), 1)
  parse_part_group(cur, false)
}

///|
fn strip_comment_and_continuation(raw_line : StringView) -> (String, Bool) {
  let chars : Array[Char] = []
  for ch in raw_line {
    if ch != '\r' {
      chars.push(ch)
    }
  }
  let sb = StringBuilder()
  let mut in_quotes = false
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\\' && i + 1 < chars.length() {
      let next = chars[i + 1]
      if next == '%' || next == '"' {
        sb.write_char(next)
        i += 2
        continue
      }
    }
    if ch == '"' {
      in_quotes = !in_quotes
      sb.write_char(ch)
      i += 1
    } else if ch == '%' && !in_quotes {
      break
    } else {
      sb.write_char(ch)
      i += 1
    }
  }
  let cleaned = sb.to_string().trim().to_owned()
  if cleaned.has_suffix("\\") {
    let without_bs = cleaned[:cleaned.length() - 1].trim().to_owned()
    (without_bs, true)
  } else {
    (cleaned, false)
  }
}

///|
/// Parse a signed decimal integer string strictly.
fn parse_signed_int(s : StringView) -> Int32? {
  let trimmed = s.trim()
  let cur = CharCursor::new(trimmed, 1)
  if cur.eof() {
    return None
  }
  let sign = match cur.peek() {
    Some('-') => {
      cur.pos += 1
      -1
    }
    Some('+') => {
      cur.pos += 1
      1
    }
    _ => 1
  }
  guard cur.parse_uint_opt() is Some(mag) && cur.eof() else { return None }
  Some(sign * mag)
}

///|
fn parse_int_strict(
  s : StringView,
  line : Int32,
  what : String,
) -> Int32 raise AbcError {
  match parse_signed_int(s) {
    Some(v) => v
    None => raise ParseError(line~, message="Invalid \{what}: '\{s}'")
  }
}

///|
fn parse_signed_double(s : StringView) -> Double? {
  let trimmed = s.trim()
  let cur = CharCursor::new(trimmed, 1)
  if cur.eof() {
    return None
  }
  let sign = match cur.peek() {
    Some('-') => {
      cur.pos += 1
      -1.0
    }
    Some('+') => {
      cur.pos += 1
      1.0
    }
    _ => 1.0
  }
  let mut has_digits = false
  let mut int_part = 0.0
  while cur.peek() is Some(ch) && is_ascii_digit(ch) {
    has_digits = true
    int_part = int_part * 10.0 + (ch.to_int() - '0'.to_int()).to_double()
    cur.pos += 1
  }
  let mut frac_part = 0.0
  let mut frac_scale = 0.1
  if cur.peek() is Some('.') {
    cur.pos += 1
    while cur.peek() is Some(ch) && is_ascii_digit(ch) {
      has_digits = true
      frac_part += (ch.to_int() - '0'.to_int()).to_double() * frac_scale
      frac_scale *= 0.1
      cur.pos += 1
    }
  }
  if !has_digits || !cur.eof() {
    None
  } else {
    Some(sign * (int_part + frac_part))
  }
}

///|
fn parse_double_strict(
  s : StringView,
  line : Int32,
  what : String,
) -> Double raise AbcError {
  match parse_signed_double(s) {
    Some(v) => v
    None => raise ParseError(line~, message="Invalid \{what}: '\{s}'")
  }
}

///|
/// Parse an ABC `M:` meter specification (`4/4`, `3/4`, `6/8`, `C`, `C|`, `none`, `(2+3)/8`).
pub fn parse_meter(
  spec : StringView,
  line~ : Int32 = 1,
) -> Meter raise AbcError {
  let trimmed = spec.trim()
  if trimmed == "C" {
    return Meter::common()
  }
  if trimmed == "C|" {
    return Meter::cut()
  }
  let lowered = ascii_lower(trimmed)
  if lowered == "none" || lowered == "" {
    return Meter::free()
  }
  guard trimmed.find("/") is Some(slash_idx) else {
    raise ParseError(line~, message="Invalid meter '\{trimmed}'")
  }
  let lhs = trimmed[:slash_idx].trim()
  let rhs = trimmed[slash_idx + 1:].trim()
  let clean_lhs = StringBuilder()
  for ch in lhs {
    if ch != '(' && ch != ')' && ch != ' ' {
      clean_lhs.write_char(ch)
    }
  }
  let mut num_sum = 0
  for part in clean_lhs.to_string().split("+") {
    if part != "" {
      num_sum += parse_int_strict(part, line, "meter numerator")
    }
  }
  let cur = CharCursor::new(rhs, line)
  cur.skip_spaces()
  guard cur.parse_uint_opt() is Some(den) && num_sum > 0 && den > 0 else {
    raise ParseError(line~, message="Invalid meter '\{trimmed}'")
  }
  { num: num_sum, den, is_free: false, }
}

///|
/// Parse an ABC `L:` unit note length (`1/8`, `1/16`, `1/4`).
pub fn parse_unit_length(
  spec : StringView,
  line~ : Int32 = 1,
) -> Rat raise AbcError {
  let trimmed = spec.trim()
  if trimmed.find("/") is Some(slash_idx) {
    let num = parse_int_strict(
      trimmed[:slash_idx],
      line,
      "unit length numerator",
    )
    let cur = CharCursor::new(trimmed[slash_idx + 1:], line)
    cur.skip_spaces()
    guard cur.parse_uint_opt() is Some(den) && num > 0 && den > 0 else {
      raise ParseError(line~, message="Invalid unit length '\{trimmed}'")
    }
    Rat::from_ints(num, den)
  } else {
    let num = parse_int_strict(trimmed, line, "unit length")
    if num <= 0 {
      raise ParseError(
        line~,
        message="Unit length must be positive: '\{trimmed}'",
      )
    }
    Rat::from_int(num)
  }
}

///|
fn tempo_bpm_from_marking(label : String) -> Int32 {
  let low = ascii_lower(label)
  if low.contains("grave") || low.contains("larghissimo") {
    44
  } else if low.contains("largo") || low.contains("lento") {
    52
  } else if low.contains("adagio") {
    68
  } else if low.contains("andante") {
    84
  } else if low.contains("moderato") {
    108
  } else if low.contains("allegretto") {
    116
  } else if low.contains("allegro") {
    132
  } else if low.contains("vivace") {
    152
  } else if low.contains("presto") {
    172
  } else {
    120
  }
}

///|
/// Parse an ABC `Q:` tempo field (`120`, `1/4=120`, `3/8=80`, `"Allegro" 1/4=132`).
pub fn parse_tempo(
  spec : StringView,
  line~ : Int32 = 1,
) -> Tempo raise AbcError {
  let chars : Array[Char] = []
  for ch in spec.trim() {
    chars.push(ch)
  }
  let rest_sb = StringBuilder()
  let mut label : String? = None
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '"' {
      i += 1
      let q_sb = StringBuilder()
      while i < chars.length() && chars[i] != '"' {
        q_sb.write_char(chars[i])
        i += 1
      }
      if i < chars.length() && chars[i] == '"' {
        i += 1
      }
      label = Some(q_sb.to_string())
    } else {
      rest_sb.write_char(chars[i])
      i += 1
    }
  }
  let rest = rest_sb.to_string().trim().to_owned()
  if rest == "" {
    let bpm = match label {
      Some(lbl) => tempo_bpm_from_marking(lbl)
      None => 120
    }
    return { beat_unit: Rat::from_ints(1, 4), bpm, label, }
  }
  if rest.find("=") is Some(eq_idx) {
    let lhs = rest[:eq_idx].trim()
    let rhs = rest[eq_idx + 1:].trim()
    let mut beat_sum = Rat::zero()
    for tok in lhs.split(" ") {
      let t = tok.trim()
      if t != "" {
        beat_sum = beat_sum + parse_unit_length(t, line~)
      }
    }
    if !beat_sum.is_positive() {
      beat_sum = Rat::from_ints(1, 4)
    }
    let cur = CharCursor::new(rhs, line)
    cur.skip_spaces()
    guard cur.parse_uint_opt() is Some(bpm) && bpm > 0 else {
      raise ParseError(line~, message="Invalid tempo BPM in '\{spec}'")
    }
    { beat_unit: beat_sum, bpm, label, }
  } else {
    let cur = CharCursor::new(rest, line)
    cur.skip_spaces()
    guard cur.parse_uint_opt() is Some(bpm) && bpm > 0 else {
      raise ParseError(line~, message="Invalid tempo '\{spec}'")
    }
    { beat_unit: Rat::from_ints(1, 4), bpm, label, }
  }
}

///|
fn parse_mode_name(raw : StringView, line : Int32) -> Mode raise AbcError {
  let low = ascii_lower(raw.trim())
  if low == "" || low.has_prefix("maj") || low.has_prefix("ion") {
    Major
  } else if low == "m" || low.has_prefix("min") || low.has_prefix("aeo") {
    Minor
  } else if low.has_prefix("dor") {
    Dorian
  } else if low.has_prefix("phr") {
    Phrygian
  } else if low.has_prefix("lyd") {
    Lydian
  } else if low.has_prefix("mix") {
    Mixolydian
  } else if low.has_prefix("loc") {
    Locrian
  } else {
    raise ParseError(line~, message="Unknown mode '\{raw}' in key signature")
  }
}

///|
fn parse_clef_transpose(clef_val : StringView) -> Int32 {
  let low = ascii_lower(clef_val)
  if low.has_suffix("+8") {
    12
  } else if low.has_suffix("-8") {
    -12
  } else if low.has_suffix("+15") {
    24
  } else if low.has_suffix("-15") {
    -24
  } else {
    0
  }
}

///|
fn is_perc_clef(clef_val : StringView) -> Bool {
  let low = ascii_lower(clef_val.trim())
  low == "perc" || low == "drum" || low == "percussion"
}

///|
fn parse_key_with_perc(
  spec : StringView,
  line : Int32,
) -> (KeySignature, Int32?, Bool) raise AbcError {
  let trimmed = spec.trim()
  if trimmed == "" {
    return (KeySignature::c_major(), None, false)
  }
  let cur = CharCursor::new(trimmed, line)
  cur.skip_spaces()
  let start_pos = cur.pos
  let first_word_sb = StringBuilder()
  while cur.peek() is Some(ch) && ch != ' ' && ch != '\t' {
    first_word_sb.write_char(ch)
    cur.pos += 1
  }
  let first_word = first_word_sb.to_string()
  let first_low = ascii_lower(first_word)
  let mut is_perc = false
  let mut key = if first_low == "perc" || first_low == "drum" {
    is_perc = true
    KeySignature::none()
  } else if first_low == "none" {
    KeySignature::none()
  } else if first_word == "HP" || first_word == "Hp" {
    KeySignature::highland_bagpipe()
  } else if first_word.contains("=") {
    cur.pos = start_pos
    KeySignature::c_major()
  } else {
    cur.pos = start_pos
    guard cur.advance() is Some(tonic_ch) &&
      DiatonicStep::from_abc_char(tonic_ch) is Some((tonic, _)) else {
      raise ParseError(line~, message="Invalid key tonic in '\{spec}'")
    }
    let tonic_accidental = match cur.peek() {
      Some('#') => {
        cur.pos += 1
        1
      }
      Some('b') => {
        cur.pos += 1
        -1
      }
      _ => 0
    }
    cur.skip_spaces()
    let mode_pos = cur.pos
    let mode_sb = StringBuilder()
    while cur.peek() is Some(ch) && is_ascii_alpha(ch) {
      mode_sb.write_char(ch)
      cur.pos += 1
    }
    let mode_word = mode_sb.to_string()
    let mode = if cur.peek() is Some('=') {
      cur.pos = mode_pos
      Major
    } else if mode_word == "" {
      Major
    } else {
      let low_mode = ascii_lower(mode_word)
      if low_mode == "clef" ||
        low_mode == "transpose" ||
        low_mode == "octave" ||
        low_mode == "middle" {
        cur.pos = mode_pos
        Major
      } else if low_mode == "perc" || low_mode == "drum" {
        is_perc = true
        Major
      } else if low_mode == "treble" ||
        low_mode == "bass" ||
        low_mode == "alto" ||
        low_mode == "tenor" {
        Major
      } else {
        parse_mode_name(mode_word, line)
      }
    }
    KeySignature::new(tonic, tonic_accidental~, mode~)
  }

  let mut transpose_opt : Int32? = None
  while !cur.eof() {
    cur.skip_spaces()
    if cur.eof() {
      break
    }
    if cur.peek() is Some('^' | '_' | '=') {
      let acc = cur.parse_accidental_opt()
      if cur.advance() is Some(step_ch) &&
        DiatonicStep::from_abc_char(step_ch) is Some((step, _)) &&
        acc is Some(a) {
        key = key.with_explicit_accidental(step, a)
      }
    } else {
      let tok_sb = StringBuilder()
      while cur.peek() is Some(ch) && ch != ' ' && ch != '\t' {
        tok_sb.write_char(ch)
        cur.pos += 1
      }
      let tok = tok_sb.to_string()
      if tok.find("=") is Some(eq_idx) {
        let k = ascii_lower(tok[:eq_idx])
        let v = tok[eq_idx + 1:]
        if k == "transpose" || k == "t" {
          let t = parse_int_strict(v, line, "transpose")
          transpose_opt = Some(transpose_opt.unwrap_or(0) + t)
        } else if k == "octave" {
          let oct = parse_int_strict(v, line, "octave")
          transpose_opt = Some(transpose_opt.unwrap_or(0) + oct * 12)
        } else if k == "clef" {
          if is_perc_clef(v) {
            is_perc = true
          }
          let ct = parse_clef_transpose(v)
          if ct != 0 {
            transpose_opt = Some(transpose_opt.unwrap_or(0) + ct)
          }
        }
      } else {
        if is_perc_clef(tok) {
          is_perc = true
        }
        let ct = parse_clef_transpose(tok)
        if ct != 0 {
          transpose_opt = Some(transpose_opt.unwrap_or(0) + ct)
        }
      }
    }
  }
  if is_perc {
    key = KeySignature::none()
  }
  (key, transpose_opt, is_perc)
}

///|
/// Parse an ABC `K:` key signature field, returning `(KeySignature, optional_transpose)`.
pub fn parse_key(
  spec : StringView,
  line~ : Int32 = 1,
) -> (KeySignature, Int32?) raise AbcError {
  let (k, tr, _) = parse_key_with_perc(spec, line)
  (k, tr)
}

///|
fn parse_key_value_tokens(spec : StringView) -> Array[(String, String)] {
  let chars : Array[Char] = []
  for ch in spec {
    chars.push(ch)
  }
  let tokens : Array[String] = []
  let mut i = 0
  while i < chars.length() {
    while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
      i += 1
    }
    if i >= chars.length() {
      break
    }
    let sb = StringBuilder()
    let mut in_quotes = false
    while i < chars.length() {
      let ch = chars[i]
      if ch == '"' {
        in_quotes = !in_quotes
        i += 1
      } else if (ch == ' ' || ch == '\t') && !in_quotes {
        break
      } else {
        sb.write_char(ch)
        i += 1
      }
    }
    let tok = sb.to_string()
    if tok != "" {
      tokens.push(tok)
    }
  }
  let pairs : Array[(String, String)] = []
  for tok in tokens {
    if tok.find("=") is Some(eq_idx) {
      let k = ascii_lower(tok[:eq_idx])
      let v = tok[eq_idx + 1:].to_owned()
      pairs.push((k, v))
    } else {
      pairs.push(("", tok))
    }
  }
  pairs
}

///|
fn parse_voice_spec(
  spec : StringView,
  existing : Map[String, VoiceDef],
  line : Int32,
) -> VoiceDef raise AbcError {
  let pairs = parse_key_value_tokens(spec.trim())
  guard pairs.get(0) is Some((first_k, first_v)) else {
    raise ParseError(line~, message="Empty V: voice specification")
  }
  let id = if first_k == "" {
    first_v
  } else {
    raise ParseError(
      line~,
      message="Voice specification must start with voice ID: '\{spec}'",
    )
  }
  let base = existing.get(id).unwrap_or(VoiceDef::new(id))
  let mut name = base.name
  let mut program = base.program
  let mut channel = base.channel
  let mut transpose = base.transpose
  let mut velocity = base.velocity
  let mut percussion = base.percussion
  for idx in 1..<pairs.length() {
    let (k, v) = pairs[idx]
    if k == "name" || k == "nm" || k == "subname" || k == "snm" {
      if name is None || k == "name" || k == "nm" {
        name = Some(v)
      }
    } else if k == "program" || k == "instrument" {
      let p = parse_int_strict(v, line, "voice program")
      program = Some(p.clamp(min=0, max=127))
    } else if k == "channel" {
      let ch = parse_int_strict(v, line, "voice channel")
      let zero_based = (if ch >= 1 { ch - 1 } else { 0 }).clamp(min=0, max=15)
      channel = Some(zero_based)
      if zero_based == 9 {
        percussion = true
      }
    } else if k == "transpose" || k == "t" {
      transpose = parse_int_strict(v, line, "voice transpose")
    } else if k == "octave" {
      transpose += parse_int_strict(v, line, "voice octave") * 12
    } else if k == "velocity" {
      let vel = parse_int_strict(v, line, "voice velocity")
      velocity = Some(vel.clamp(min=1, max=127))
    } else if k == "clef" {
      if is_perc_clef(v) {
        percussion = true
        if channel is None {
          channel = Some(9)
        }
      }
      transpose += parse_clef_transpose(v)
    } else if k == "" && is_perc_clef(v) {
      percussion = true
      if channel is None {
        channel = Some(9)
      }
    }
  }
  { id, name, program, channel, transpose, velocity, percussion, }
}

///|
fn dynamic_velocity(symbol : StringView) -> Int32? {
  match ascii_lower(symbol.trim()) {
    "pppp" | "ppp" => Some(24)
    "pp" => Some(36)
    "p" => Some(50)
    "mp" => Some(64)
    "mf" => Some(80)
    "f" => Some(96)
    "ff" => Some(112)
    "fff" | "ffff" => Some(124)
    "sfz" | "fz" => Some(112)
    _ => None
  }
}

///|
fn parse_nav_text(raw : StringView) -> NavKind? {
  let sb = StringBuilder()
  for ch in ascii_lower(raw.trim()) {
    if ch != ' ' && ch != '\t' && ch != '^' && ch != '_' {
      sb.write_char(ch)
    }
  }
  match sb.to_string() {
    "segno" => Some(Segno)
    "coda" | "tocoda" => Some(Coda)
    "fine" => Some(Fine)
    "d.c." | "dacapo" => Some(DaCapo)
    "d.c.alfine" | "dacapoalfine" => Some(DaCapoAlFine)
    "d.c.alcoda" | "dacapoalcoda" => Some(DaCapoAlCoda)
    "d.s." | "dalsegno" => Some(DalSegno)
    "d.s.alfine" | "dalsegnoalfine" => Some(DalSegnoAlFine)
    "d.s.alcoda" | "dalsegnoalcoda" => Some(DalSegnoAlCoda)
    _ => None
  }
}

///|
fn parse_tempo_change_text(raw : StringView) -> TempoChangeKind? {
  let sb = StringBuilder()
  for ch in ascii_lower(raw.trim()) {
    if ch != ' ' && ch != '\t' && ch != '^' && ch != '_' && ch != '.' {
      sb.write_char(ch)
    }
  }
  match sb.to_string() {
    "rit" | "ritard" | "ritardando" | "rall" | "rallentando" => Some(Ritardando)
    "accel" | "accelerando" => Some(Accelerando)
    "atempo" => Some(ATempo)
    _ => None
  }
}

///|
fn parse_decoration_symbol(symbol : StringView) -> VoiceElement? {
  if dynamic_velocity(symbol) is Some(vel) {
    return Some(Dynamic(vel))
  }
  if parse_nav_text(symbol) is Some(nav) {
    return Some(NavMarker(nav))
  }
  if parse_tempo_change_text(symbol) is Some(tc) {
    return Some(TempoChange(tc))
  }
  match ascii_lower(symbol.trim()) {
    "." | "staccato" => Some(ArticulationMark(Staccato))
    "wedge" | "staccatissimo" => Some(ArticulationMark(Staccatissimo))
    "tenuto" => Some(ArticulationMark(Tenuto))
    "accent" | ">" | "emphasis" | "marcato" => Some(ArticulationMark(Accent))
    "fermata" | "invertedfermata" => Some(ArticulationMark(Fermata))
    "trill" | "tr" => Some(OrnamentMark(Trill))
    "mordent" | "lowermordent" => Some(OrnamentMark(LowerMordent))
    "uppermordent" | "pralltriller" => Some(OrnamentMark(UpperMordent))
    "turn" | "invertedturn" => Some(OrnamentMark(Turn))
    "roll" | "irishroll" => Some(OrnamentMark(Roll))
    "arpeggio" => Some(OrnamentMark(Arpeggio))
    "<(" | "crescendo(" => Some(Hairpin(CrescendoStart))
    "<)" | "crescendo)" => Some(Hairpin(CrescendoEnd))
    ">(" | "diminuendo(" | "decrescendo(" => Some(Hairpin(DiminuendoStart))
    ">)" | "diminuendo)" | "decrescendo)" => Some(Hairpin(DiminuendoEnd))
    "ped" | "pedal" => Some(Pedal(true))
    "ped-up" | "ped-end" | "*" => Some(Pedal(false))
    _ => None
  }
}

///|
priv enum LyricToken {
  Syllable(String)
  SkipNote
  AlignBar
}

///|
fn tokenize_abc_lyrics(raw : StringView) -> Array[LyricToken] {
  let chars : Array[Char] = []
  for ch in raw.trim() {
    chars.push(ch)
  }
  let tokens : Array[LyricToken] = []
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == ' ' || ch == '\t' {
      i += 1
    } else if ch == '|' {
      tokens.push(AlignBar)
      i += 1
    } else if ch == '*' || ch == '_' {
      tokens.push(SkipNote)
      i += 1
    } else {
      let sb = StringBuilder()
      let mut ended_with_hyphen = false
      while i < chars.length() {
        let c = chars[i]
        if c == ' ' || c == '\t' || c == '|' || c == '*' || c == '_' {
          break
        } else if c == '\\' && i + 1 < chars.length() && chars[i + 1] == '-' {
          sb.write_char('-')
          i += 2
        } else if c == '-' {
          sb.write_char('-')
          ended_with_hyphen = true
          i += 1
          break
        } else if c == '~' {
          sb.write_char(' ')
          i += 1
        } else {
          sb.write_char(c)
          i += 1
        }
      }
      let text = sb.to_string()
      if text != "" {
        if ended_with_hyphen {
          tokens.push(Syllable(text))
        } else {
          tokens.push(Syllable("\{text} "))
        }
      }
    }
  }
  tokens
}

///|
fn attach_lyrics_to_slice(
  elements : Array[VoiceElement],
  spans : Array[SourceSpan],
  start_idx : Int32,
  lyric_line : StringView,
  verse : Int32,
  lyric_line_no : Int32,
) -> Unit {
  if start_idx < 0 || start_idx >= elements.length() {
    return
  }
  let tokens = tokenize_abc_lyrics(lyric_line)
  if tokens.length() == 0 {
    return
  }
  let tail : Array[(VoiceElement, SourceSpan)] = []
  for i in start_idx..<elements.length() {
    let sp = spans.get(i).unwrap_or({ line: lyric_line_no, col: 1, })
    match elements[i] {
      VerseLyric(verse=v, text=t, ..) =>
        tail.push((VerseLyric(verse=v, total_verses=verse, text=t), sp))
      LyricSyllable(t) =>
        tail.push((VerseLyric(verse=1, total_verses=verse, text=t), sp))
      other => tail.push((other, sp))
    }
  }
  while elements.length() > start_idx {
    ignore(elements.pop())
  }
  while spans.length() > start_idx {
    ignore(spans.pop())
  }

  let lyr_span : SourceSpan = { line: lyric_line_no, col: 1, }
  let mut tok_idx = 0
  let mut prev_tied = false
  let mut in_overlay = false
  for pair in tail {
    let (elem, sp) = pair
    match elem {
      VoiceOverlay => {
        in_overlay = true
        prev_tied = false
        elements.push(VoiceOverlay)
        spans.push(sp)
      }
      BarLine => {
        in_overlay = false
        if tok_idx < tokens.length() && tokens[tok_idx] is AlignBar {
          tok_idx += 1
        }
        elements.push(BarLine)
        spans.push(sp)
      }
      Note(n) => {
        if !in_overlay && !prev_tied && tok_idx < tokens.length() {
          match tokens[tok_idx] {
            Syllable(s) => {
              elements.push(VerseLyric(verse~, total_verses=verse, text=s))
              spans.push(lyr_span)
              tok_idx += 1
            }
            SkipNote => tok_idx += 1
            AlignBar => ()
          }
        }
        if !in_overlay {
          prev_tied = n.tied
        }
        elements.push(Note(n))
        spans.push(sp)
      }
      Chord(c) => {
        if !in_overlay && !prev_tied && tok_idx < tokens.length() {
          match tokens[tok_idx] {
            Syllable(s) => {
              elements.push(VerseLyric(verse~, total_verses=verse, text=s))
              spans.push(lyr_span)
              tok_idx += 1
            }
            SkipNote => tok_idx += 1
            AlignBar => ()
          }
        }
        if !in_overlay {
          let mut all_tied = c.tied
          if !all_tied && c.notes.length() > 0 {
            all_tied = true
            for cn in c.notes {
              if !cn.tied {
                all_tied = false
                break
              }
            }
          }
          prev_tied = all_tied
        }
        elements.push(Chord(c))
        spans.push(sp)
      }
      Rest(..) => {
        prev_tied = false
        elements.push(elem)
        spans.push(sp)
      }
      _ => {
        elements.push(elem)
        spans.push(sp)
      }
    }
  }
}

///|
fn strip_verse_lyrics_from_slice(
  elements : Array[VoiceElement],
  spans : Array[SourceSpan],
  start_idx : Int32,
  target_verse : Int32,
) -> Unit {
  if start_idx < 0 || start_idx >= elements.length() {
    return
  }
  let kept : Array[(VoiceElement, SourceSpan)] = []
  for i in start_idx..<elements.length() {
    let sp = spans.get(i).unwrap_or({ line: 1, col: 1, })
    match elements[i] {
      VerseLyric(verse~, ..) if verse == target_verse => ()
      other => kept.push((other, sp))
    }
  }
  while elements.length() > start_idx {
    ignore(elements.pop())
  }
  while spans.length() > start_idx {
    ignore(spans.pop())
  }
  for pair in kept {
    let (e, sp) = pair
    elements.push(e)
    spans.push(sp)
  }
}

///|
fn is_post_note_nav(nav : NavKind) -> Bool {
  match nav {
    Segno | Coda => false
    Fine
    | DaCapo
    | DaCapoAlFine
    | DaCapoAlCoda
    | DalSegno
    | DalSegnoAlFine
    | DalSegnoAlCoda => true
  }
}

///|
fn mark_last_element_tied(elements : Array[VoiceElement]) -> Unit {
  for idx = elements.length() - 1; idx >= 0; idx = idx - 1 {
    match elements[idx] {
      Note(n) => {
        elements[idx] = Note({ ..n, tied: true, })
        break
      }
      Chord(c) => {
        elements[idx] = Chord({ ..c, tied: true, })
        break
      }
      Annotation(_)
      | Dynamic(_)
      | SlurStart
      | SlurEnd
      | ArticulationMark(_)
      | OrnamentMark(_)
      | Hairpin(_)
      | TempoChange(_)
      | Pedal(_)
      | LyricSyllable(_)
      | VerseLyric(..)
      | BrokenRhythm(..)
      | NavMarker(_) => continue
      _ => break
    }
  }
}

///|
priv struct TuneBuilder {
  strict : Bool
  mut reference : Int32
  titles : Array[String]
  mut composer : String?
  words : Array[String]
  macros : Array[MacroDef]
  user_symbols : Map[Char, String]
  mut part_order : Array[Char]
  mut meter : Meter
  mut unit_length : Rat?
  mut tempo : Tempo
  mut key : KeySignature
  mut key_transpose : Int32
  mut key_percussion : Bool
  mut in_body : Bool
  mut active_voice_id : String
  mut current_body_part : Char?
  mut last_field_tag : Char?
  voice_order : Array[String]
  voice_defs : Map[String, VoiceDef]
  voice_elements : Map[String, Array[VoiceElement]]
  voice_spans : Map[String, Array[SourceSpan]]
  voice_last_part : Map[String, Char]
  voice_last_line_start : Map[String, Int32]
  voice_last_lyric_verse : Map[String, Int32]
  voice_last_lyric_raw : Map[String, String]
  voice_pending_nav : Map[String, Array[NavKind]]
  header_fields : Array[InlineField]
  warnings : Array[AbcWarning]
  mut pending_global_program : Int32?
  mut pending_global_channel : Int32?
  mut pending_global_transpose : Int32
  mut pending_global_velocity : Int32?
}

///|
fn TuneBuilder::new(strict~ : Bool = true) -> TuneBuilder {
  {
    strict,
    reference: 1,
    titles: [],
    composer: None,
    words: [],
    macros: [],
    user_symbols: Map([]),
    part_order: [],
    meter: Meter::common(),
    unit_length: None,
    tempo: Tempo::default(),
    key: KeySignature::c_major(),
    key_transpose: 0,
    key_percussion: false,
    in_body: false,
    active_voice_id: "1",
    current_body_part: None,
    last_field_tag: None,
    voice_order: [],
    voice_defs: Map([]),
    voice_elements: Map([]),
    voice_spans: Map([]),
    voice_last_part: Map([]),
    voice_last_line_start: Map([]),
    voice_last_lyric_verse: Map([]),
    voice_last_lyric_raw: Map([]),
    voice_pending_nav: Map([]),
    header_fields: [],
    warnings: [],
    pending_global_program: None,
    pending_global_channel: None,
    pending_global_transpose: 0,
    pending_global_velocity: None,
  }
}

///|
fn TuneBuilder::emit_nav_marker(self : TuneBuilder, nav : NavKind) -> Unit {
  if is_post_note_nav(nav) {
    let q = match self.voice_pending_nav.get(self.active_voice_id) {
      Some(existing) => existing
      None => {
        let fresh : Array[NavKind] = []
        self.voice_pending_nav[self.active_voice_id] = fresh
        fresh
      }
    }
    q.push(nav)
  } else {
    self.ensure_voice(self.active_voice_id).push(NavMarker(nav))
  }
}

///|
fn TuneBuilder::flush_pending_nav(self : TuneBuilder, vid : String) -> Unit {
  if self.voice_pending_nav.get(vid) is Some(q) && q.length() > 0 {
    let elems = self.ensure_voice(vid)
    for nav in q {
      elems.push(NavMarker(nav))
    }
    q.clear()
  }
}

///|
fn TuneBuilder::started_music_voices(self : TuneBuilder) -> Array[String] {
  let out : Array[String] = []
  for vid in self.voice_order {
    if self.voice_elements.get(vid) is Some(arr) && arr.length() > 0 {
      out.push(vid)
    }
  }
  out
}

///|
fn TuneBuilder::emit_directive_field(
  self : TuneBuilder,
  f : InlineField,
  line~ : Int32 = 1,
) -> Unit {
  if self.in_body {
    self.ensure_voice(self.active_voice_id).push(Field(f))
    self.sync_all_spans(line, 1)
  } else {
    self.header_fields.push(f)
  }
}

///|
fn TuneBuilder::sync_all_spans(
  self : TuneBuilder,
  line : Int32,
  col : Int32,
) -> Unit {
  for id in self.voice_order {
    let elems_len = match self.voice_elements.get(id) {
      Some(arr) => arr.length()
      None => 0
    }
    let spans = match self.voice_spans.get(id) {
      Some(existing) => existing
      None => {
        let fresh : Array[SourceSpan] = []
        self.voice_spans[id] = fresh
        fresh
      }
    }
    while spans.length() < elems_len {
      spans.push({ line, col, })
    }
    while spans.length() > elems_len {
      ignore(spans.pop())
    }
  }
}

///|
fn parse_optional_octave_param(
  parts : ArrayView[String],
  line : Int32,
) -> Int32 raise AbcError {
  for p in parts {
    let low = ascii_lower(p)
    if low.has_prefix("octave=") {
      return parse_int_strict(p[7:], line, "MIDI program octave").clamp(
        min=-4,
        max=4,
      )
    }
  }
  0
}

///|
fn TuneBuilder::warn_or_raise(
  self : TuneBuilder,
  line : Int32,
  col : Int32,
  message : String,
) -> Unit raise AbcError {
  if self.strict {
    raise ParseError(line~, message~)
  } else {
    self.warnings.push({
      line,
      col,
      voice_id: Some(self.active_voice_id),
      bar_number: None,
      message,
    })
  }
}

///|
fn TuneBuilder::ensure_voice(
  self : TuneBuilder,
  id : String,
) -> Array[VoiceElement] {
  if !self.voice_defs.contains(id) {
    let base = VoiceDef::new(id)
    let def : VoiceDef = {
      ..base,
      program: self.pending_global_program,
      channel: if self.key_percussion && self.pending_global_channel is None {
        Some(9)
      } else {
        self.pending_global_channel
      },
      transpose: self.pending_global_transpose,
      velocity: self.pending_global_velocity,
      percussion: self.key_percussion,
    }
    self.voice_defs[id] = def
  }
  if !self.voice_order.contains(id) {
    self.voice_order.push(id)
  }
  let arr = match self.voice_elements.get(id) {
    Some(existing) => existing
    None => {
      let fresh : Array[VoiceElement] = []
      self.voice_elements[id] = fresh
      fresh
    }
  }
  if self.current_body_part is Some(part_ch) &&
    self.voice_last_part.get(id) != Some(part_ch) {
    arr.push(Field(PartLabel(part_ch)))
    self.voice_last_part[id] = part_ch
  }
  arr
}

///|
fn TuneBuilder::apply_midi_directive(
  self : TuneBuilder,
  rest : StringView,
  line : Int32,
) -> Unit raise AbcError {
  let parts : Array[String] = []
  for tok in rest.trim().split(" ") {
    let t = tok.trim().to_owned()
    if t != "" {
      parts.push(t)
    }
  }
  guard parts.get(0) is Some(cmd_raw) else { return }
  let cmd = ascii_lower(cmd_raw)
  if cmd == "program" {
    let prog_opt = if parts.length() >= 3 {
      Some(parse_int_strict(parts[2], line, "MIDI program"))
    } else if parts.length() == 2 {
      Some(parse_int_strict(parts[1], line, "MIDI program"))
    } else {
      None
    }
    if prog_opt is Some(p) {
      let clamped = p.clamp(min=0, max=127)
      if self.in_body {
        self
        .ensure_voice(self.active_voice_id)
        .push(Field(MidiProgram(clamped)))
      } else if self.voice_defs.get(self.active_voice_id) is Some(vd) {
        self.voice_defs[self.active_voice_id] = {
          ..vd,
          program: Some(clamped),
        }
      } else {
        self.pending_global_program = Some(clamped)
      }
    }
  } else if cmd == "channel" && parts.length() >= 2 {
    let ch = parse_int_strict(parts[1], line, "MIDI channel")
    let zero_based = (if ch >= 1 { ch - 1 } else { 0 }).clamp(min=0, max=15)
    if self.in_body {
      let elems = self.ensure_voice(self.active_voice_id)
      elems.push(Field(MidiChannel(zero_based)))
      if zero_based == 9 {
        elems.push(Field(PercussionMode(true)))
      }
    } else if self.voice_defs.get(self.active_voice_id) is Some(vd) {
      self.voice_defs[self.active_voice_id] = {
        ..vd,
        channel: Some(zero_based),
        percussion: vd.percussion || zero_based == 9,
      }
    } else {
      self.pending_global_channel = Some(zero_based)
    }
  } else if cmd == "transpose" && parts.length() >= 2 {
    let tr = parse_int_strict(parts[1], line, "MIDI transpose")
    if self.in_body {
      self.ensure_voice(self.active_voice_id).push(Field(MidiTranspose(tr)))
    } else if self.voice_defs.get(self.active_voice_id) is Some(vd) {
      self.voice_defs[self.active_voice_id] = { ..vd, transpose: tr, }
    } else {
      self.pending_global_transpose = tr
    }
  } else if cmd == "rtranspose" && parts.length() >= 2 {
    let dtr = parse_int_strict(parts[1], line, "MIDI rtranspose")
    if self.in_body {
      self.ensure_voice(self.active_voice_id).push(Field(MidiRTranspose(dtr)))
    } else if self.voice_defs.get(self.active_voice_id) is Some(vd) {
      self.voice_defs[self.active_voice_id] = {
        ..vd,
        transpose: vd.transpose + dtr,
      }
    } else {
      self.pending_global_transpose += dtr
    }
  } else if cmd == "c" && parts.length() >= 2 {
    let mc = parse_int_strict(parts[1], line, "MIDI c").clamp(min=0, max=127)
    self.emit_directive_field(MidiMiddleC(mc))
  } else if cmd == "velocity" && parts.length() >= 2 {
    let vel = parse_int_strict(parts[1], line, "MIDI velocity").clamp(
      min=1,
      max=127,
    )
    if self.in_body {
      self.ensure_voice(self.active_voice_id).push(Field(MidiVelocity(vel)))
    } else if self.voice_defs.get(self.active_voice_id) is Some(vd) {
      self.voice_defs[self.active_voice_id] = { ..vd, velocity: Some(vel), }
    } else {
      self.pending_global_velocity = Some(vel)
    }
  } else if cmd == "control" && parts.length() >= 3 {
    let p1 = ascii_lower(parts[1])
    if (p1 == "bass" || p1 == "chord") && parts.length() >= 4 {
      let target = if p1 == "bass" { Bass } else { Chord }
      let cc = parse_int_strict(parts[2], line, "MIDI control number").clamp(
        min=0,
        max=127,
      )
      let val = parse_int_strict(parts[3], line, "MIDI control value").clamp(
        min=0,
        max=127,
      )
      self.emit_directive_field(MidiControl(target~, controller=cc, value=val))
    } else {
      let cc = parse_int_strict(parts[1], line, "MIDI control number").clamp(
        min=0,
        max=127,
      )
      let val = parse_int_strict(parts[2], line, "MIDI control value").clamp(
        min=0,
        max=127,
      )
      self.emit_directive_field(
        MidiControl(target=Voice, controller=cc, value=val),
      )
    }
  } else if cmd == "pitchbend" && parts.length() >= 2 {
    let p1 = ascii_lower(parts[1])
    let (target, arg_idx) = if p1 == "bass" {
      (Bass, 2)
    } else if p1 == "chord" {
      (Chord, 2)
    } else {
      (Voice, 1)
    }
    if parts.length() > arg_idx + 1 {
      let hi = parse_int_strict(parts[arg_idx], line, "MIDI pitchbend high").clamp(
        min=0,
        max=127,
      )
      let lo = parse_int_strict(parts[arg_idx + 1], line, "MIDI pitchbend low").clamp(
        min=0,
        max=127,
      )
      let bend14 = ((hi << 7) | lo).clamp(min=0, max=16383)
      self.emit_directive_field(MidiPitchBend(target~, value=bend14))
    } else if parts.length() > arg_idx {
      let raw = parse_int_strict(parts[arg_idx], line, "MIDI pitchbend")
      let bend14 = if raw > 8191 {
        raw.clamp(min=0, max=16383)
      } else {
        (8192 + raw).clamp(min=0, max=16383)
      }
      self.emit_directive_field(MidiPitchBend(target~, value=bend14))
    }
  } else if cmd == "portamento" && parts.length() >= 2 {
    let last_arg = parts[parts.length() - 1]
    let p_time = parse_int_strict(last_arg, line, "MIDI portamento").clamp(
      min=0,
      max=127,
    )
    self.emit_directive_field(MidiPortamento(p_time))
  } else if cmd == "noportamento" {
    self.emit_directive_field(MidiPortamento(0))
  } else if cmd == "drummap" && parts.length() >= 3 {
    let p_cur = CharCursor::new(parts[1], line)
    let pitch = p_cur.parse_pitch()
    let midi_note = parse_int_strict(parts[2], line, "MIDI drummap note").clamp(
      min=0,
      max=127,
    )
    self.emit_directive_field(MidiDrumMap(pitch~, midi_note~))
  } else if cmd == "gchordon" {
    self.emit_directive_field(GChordEnable(true))
  } else if cmd == "gchordoff" {
    self.emit_directive_field(GChordEnable(false))
  } else if cmd == "gchord" && parts.length() >= 2 {
    self.emit_directive_field(GChordPattern(parts[1]))
  } else if cmd == "gchordbars" && parts.length() >= 2 {
    let bars = parse_int_strict(parts[1], line, "MIDI gchordbars").clamp(
      min=1,
      max=32,
    )
    self.emit_directive_field(GChordBars(bars))
  } else if cmd == "chordprog" && parts.length() >= 2 {
    let prog = parse_int_strict(parts[1], line, "MIDI chordprog").clamp(
      min=0,
      max=127,
    )
    let oct = parse_optional_octave_param(parts[2:], line)
    if oct != 0 {
      self.emit_directive_field(GChordProgramOctave(prog~, octave=oct))
    } else {
      self.emit_directive_field(GChordProgram(prog))
    }
  } else if cmd == "bassprog" && parts.length() >= 2 {
    let prog = parse_int_strict(parts[1], line, "MIDI bassprog").clamp(
      min=0,
      max=127,
    )
    let oct = parse_optional_octave_param(parts[2:], line)
    self.emit_directive_field(GChordBassProgram(prog~, octave=oct))
  } else if cmd == "bassvol" && parts.length() >= 2 {
    let vol = parse_int_strict(parts[1], line, "MIDI bassvol").clamp(
      min=0,
      max=127,
    )
    self.emit_directive_field(GChordBassVol(vol))
  } else if cmd == "chordvol" && parts.length() >= 2 {
    let vol = parse_int_strict(parts[1], line, "MIDI chordvol").clamp(
      min=0,
      max=127,
    )
    self.emit_directive_field(GChordChordVol(vol))
  } else if cmd == "chordname" && parts.length() >= 3 {
    let cname = parts[1]
    let intervals : Array[Int32] = []
    for i in 2..<parts.length() {
      intervals.push(
        parse_int_strict(parts[i], line, "MIDI chordname interval"),
      )
    }
    self.emit_directive_field(ChordName(name=cname, intervals~))
  } else if cmd == "drumon" {
    self.emit_directive_field(DrumEnable(true))
  } else if cmd == "drumoff" {
    self.emit_directive_field(DrumEnable(false))
  } else if cmd == "drumbars" && parts.length() >= 2 {
    let bars = parse_int_strict(parts[1], line, "MIDI drumbars").clamp(
      min=1,
      max=32,
    )
    self.emit_directive_field(DrumBars(bars))
  } else if cmd == "drum" && parts.length() >= 2 {
    let pat = parts[1]
    let mut hit_count = 0
    for ch in pat {
      if ch == 'd' || ch == 'D' {
        hit_count += 1
      }
    }
    let nums : Array[Int32] = []
    for i in 2..<parts.length() {
      nums.push(parse_int_strict(parts[i], line, "MIDI drum parameter"))
    }
    let drums : Array[Int32] = []
    let velocities : Array[Int32] = []
    for h in 0..<hit_count {
      let dp = nums.get(h).unwrap_or(38).clamp(min=0, max=127)
      let dv = nums.get(hit_count + h).unwrap_or(90).clamp(min=1, max=127)
      drums.push(dp)
      velocities.push(dv)
    }
    self.emit_directive_field(DrumPattern(pattern=pat, drums~, velocities~))
  } else if cmd == "droneon" {
    self.emit_directive_field(DroneEnable(true))
  } else if cmd == "droneoff" {
    self.emit_directive_field(DroneEnable(false))
  } else if cmd == "drone" && parts.length() >= 2 {
    let nums : Array[Int32] = []
    for i in 1..<parts.length() {
      nums.push(parse_int_strict(parts[i], line, "MIDI drone parameter"))
    }
    let program = nums.get(0).unwrap_or(70).clamp(min=0, max=127)
    let pitch1 = nums.get(1).unwrap_or(45).clamp(min=0, max=127)
    let pitch2 = nums.get(2).unwrap_or(33).clamp(min=0, max=127)
    let vel1 = nums.get(3).unwrap_or(80).clamp(min=1, max=127)
    let vel2 = nums.get(4).unwrap_or(80).clamp(min=1, max=127)
    self.emit_directive_field(
      DroneConfig(program~, pitch1~, pitch2~, vel1~, vel2~),
    )
  } else if cmd == "beat" && parts.length() >= 5 {
    let a = parse_int_strict(parts[1], line, "MIDI beat a").clamp(
      min=0,
      max=127,
    )
    let b = parse_int_strict(parts[2], line, "MIDI beat b").clamp(
      min=0,
      max=127,
    )
    let c = parse_int_strict(parts[3], line, "MIDI beat c").clamp(
      min=0,
      max=127,
    )
    let n = parse_int_strict(parts[4], line, "MIDI beat n").clamp(min=1, max=32)
    self.emit_directive_field(BeatConfig(a~, b~, c~, n~))
  } else if cmd == "beatstring" && parts.length() >= 2 {
    self.emit_directive_field(BeatString(parts[1]))
  } else if cmd == "beataccents" {
    self.emit_directive_field(BeatAccents(true))
  } else if cmd == "nobeataccents" {
    self.emit_directive_field(BeatAccents(false))
  } else if cmd == "beatmod" && parts.length() >= 2 {
    let dm = parse_int_strict(parts[1], line, "MIDI beatmod").clamp(
      min=-127,
      max=127,
    )
    self.emit_directive_field(BeatMod(dm))
  } else if cmd == "stressmodel" && parts.length() >= 2 {
    let sm = parse_int_strict(parts[1], line, "MIDI stressmodel").clamp(
      min=0,
      max=2,
    )
    self.emit_directive_field(StressModel(sm))
  } else if cmd == "temperamentlinear" && parts.length() >= 3 {
    let oct_c = parse_double_strict(
      parts[1],
      line,
      "MIDI temperamentlinear octave cents",
    )
    let fifth_c = parse_double_strict(
      parts[2],
      line,
      "MIDI temperamentlinear fifth cents",
    )
    self.emit_directive_field(
      TemperamentLinear(octave_cents=oct_c, fifth_cents=fifth_c),
    )
  } else if cmd == "temperamentnormal" {
    self.emit_directive_field(TemperamentNormal)
  } else if cmd == "grace" && parts.length() >= 2 {
    let frac = parse_unit_length(parts[1], line~)
    self.emit_directive_field(GraceFraction(frac))
  } else if cmd == "gracedivider" && parts.length() >= 2 {
    let div = parse_int_strict(parts[1], line, "MIDI gracedivider").clamp(
      min=1,
      max=64,
    )
    self.emit_directive_field(GraceDivider(div))
  } else if cmd == "fermatafixed" {
    self.emit_directive_field(FermataFixed(true))
  } else if cmd == "fermataproportional" || cmd == "nofermatafixed" {
    self.emit_directive_field(FermataFixed(false))
  } else if cmd == "expand" {
    self.emit_directive_field(ExpandOrnaments(true))
  } else if cmd == "noexpand" {
    self.emit_directive_field(ExpandOrnaments(false))
  } else if cmd == "gate" && parts.length() >= 2 {
    let gate = parse_int_strict(parts[1], line, "MIDI gate").clamp(
      min=1,
      max=100,
    )
    self.emit_directive_field(NormalGate(gate))
  } else if cmd == "trim" && parts.length() >= 2 {
    let frac = parse_unit_length(parts[1], line~)
    let trimmed_pct = ((frac.num * 100L + frac.den / 2L) / frac.den).to_int()
    let gate = (100 - trimmed_pct).clamp(min=10, max=100)
    self.emit_directive_field(NormalGate(gate))
  }
}

///|
fn extract_part_label_char(value : StringView) -> Char? {
  for ch in value.trim() {
    if ch >= 'A' && ch <= 'Z' {
      return Some(ch)
    }
  }
  None
}

///|
fn TuneBuilder::apply_inline_or_body_field(
  self : TuneBuilder,
  tag : Char,
  value : StringView,
  line : Int32,
  is_standalone_line~ : Bool,
) -> Unit raise AbcError {
  match tag {
    'K' => {
      let (k, tr, is_perc) = parse_key_with_perc(value, line)
      let started = self.started_music_voices()
      if is_standalone_line && !is_perc && started.length() > 1 {
        for vid in started {
          self.flush_pending_nav(vid)
          self.ensure_voice(vid).push(Field(Key(k, transpose=tr)))
        }
      } else {
        self.flush_pending_nav(self.active_voice_id)
        let elems = self.ensure_voice(self.active_voice_id)
        elems.push(Field(Key(k, transpose=tr)))
        if is_perc {
          elems.push(Field(PercussionMode(true)))
          elems.push(Field(MidiChannel(9)))
        }
      }
      self.last_field_tag = Some('K')
    }
    'M' => {
      let m = parse_meter(value, line~)
      let started = self.started_music_voices()
      if is_standalone_line && started.length() > 1 {
        for vid in started {
          self.flush_pending_nav(vid)
          self.ensure_voice(vid).push(Field(Meter(m)))
        }
      } else {
        self.flush_pending_nav(self.active_voice_id)
        self.ensure_voice(self.active_voice_id).push(Field(Meter(m)))
      }
      self.last_field_tag = Some('M')
    }
    'L' => {
      let l = parse_unit_length(value, line~)
      self.flush_pending_nav(self.active_voice_id)
      self.ensure_voice(self.active_voice_id).push(Field(UnitLength(l)))
      self.last_field_tag = Some('L')
    }
    'Q' => {
      let q = parse_tempo(value, line~)
      let started = self.started_music_voices()
      if is_standalone_line && started.length() > 1 {
        for vid in started {
          self.flush_pending_nav(vid)
          self.ensure_voice(vid).push(Field(Tempo(q)))
        }
      } else {
        self.flush_pending_nav(self.active_voice_id)
        self.ensure_voice(self.active_voice_id).push(Field(Tempo(q)))
      }
      self.last_field_tag = Some('Q')
    }
    'P' => {
      if extract_part_label_char(value) is Some(part_ch) {
        if is_standalone_line {
          self.current_body_part = Some(part_ch)
          if self.voice_order.length() == 0 {
            ignore(self.ensure_voice(self.active_voice_id))
          } else {
            for vid in self.voice_order {
              self.flush_pending_nav(vid)
              if self.voice_last_part.get(vid) != Some(part_ch) {
                if self.voice_elements.get(vid) is Some(arr) {
                  arr.push(Field(PartLabel(part_ch)))
                }
                self.voice_last_part[vid] = part_ch
              }
            }
          }
        } else {
          self.flush_pending_nav(self.active_voice_id)
          self
          .ensure_voice(self.active_voice_id)
          .push(Field(PartLabel(part_ch)))
          self.voice_last_part[self.active_voice_id] = part_ch
        }
      }
      self.last_field_tag = Some('P')
    }
    'V' => {
      self.flush_pending_nav(self.active_voice_id)
      let vd = parse_voice_spec(value, self.voice_defs, line)
      self.voice_defs[vd.id] = vd
      ignore(self.ensure_voice(vd.id))
      self.active_voice_id = vd.id
      self.last_field_tag = Some('V')
    }
    'w' => {
      if self.voice_last_line_start.get(self.active_voice_id) is Some(start_idx) &&
        self.voice_elements.get(self.active_voice_id) is Some(elems) {
        self.sync_all_spans(line, 1)
        let spans = self.voice_spans.get(self.active_voice_id).unwrap_or([])
        let verse = self.voice_last_lyric_verse
          .get(self.active_voice_id)
          .unwrap_or(0) +
          1
        self.voice_last_lyric_verse[self.active_voice_id] = verse
        self.voice_last_lyric_raw[self.active_voice_id] = value.to_owned()
        attach_lyrics_to_slice(elems, spans, start_idx, value, verse, line)
      }
      self.last_field_tag = Some('w')
    }
    'W' => {
      self.words.push(value.trim().to_owned())
      self.last_field_tag = Some('W')
    }
    '+' =>
      match self.last_field_tag {
        Some('w') =>
          if self.voice_last_line_start.get(self.active_voice_id)
            is Some(start_idx) &&
            self.voice_elements.get(self.active_voice_id) is Some(elems) {
            self.sync_all_spans(line, 1)
            let spans = self.voice_spans.get(self.active_voice_id).unwrap_or([])
            let verse = self.voice_last_lyric_verse
              .get(self.active_voice_id)
              .unwrap_or(1)
            let prev_raw = self.voice_last_lyric_raw
              .get(self.active_voice_id)
              .unwrap_or("")
            let combined = "\{prev_raw} \{value}"
            self.voice_last_lyric_raw[self.active_voice_id] = combined
            strip_verse_lyrics_from_slice(elems, spans, start_idx, verse)
            attach_lyrics_to_slice(
              elems, spans, start_idx, combined, verse, line,
            )
          }
        Some('W') =>
          if self.words.length() > 0 {
            let last = self.words.length() - 1
            let extra = value.trim().to_owned()
            self.words[last] = "\{self.words[last]} \{extra}"
          } else {
            self.words.push(value.trim().to_owned())
          }
        Some('T') =>
          if self.titles.length() > 0 {
            let last = self.titles.length() - 1
            let extra = value.trim().to_owned()
            self.titles[last] = "\{self.titles[last]} \{extra}"
          }
        _ => ()
      }
    'U' => {
      if parse_user_symbol_def(value) is Some((sym, rep)) {
        self.user_symbols[sym] = rep
      }
      self.last_field_tag = Some('U')
    }
    'm' => {
      if parse_macro_def(value) is Some(md) {
        self.macros.push(md)
      }
      self.last_field_tag = Some('m')
    }
    'I' => {
      let trimmed = value.trim()
      if ascii_lower(trimmed).has_prefix("midi ") {
        self.apply_midi_directive(trimmed[5:], line)
      }
      self.last_field_tag = Some('I')
    }
    'T' => {
      self.titles.push(value.trim().to_owned())
      self.last_field_tag = Some('T')
    }
    _ => self.last_field_tag = Some(tag)
  }
  self.sync_all_spans(line, 1)
}

///|
fn TuneBuilder::apply_user_symbol_replacement(
  self : TuneBuilder,
  rep : String,
) -> Unit {
  if rep == "" {
    return
  }
  let trimmed = rep.trim()
  let chars = string_to_chars(trimmed)
  if chars.length() >= 2 &&
    (
      (chars[0] == '!' && chars[chars.length() - 1] == '!') ||
      (chars[0] == '+' && chars[chars.length() - 1] == '+')
    ) {
    let inner = trimmed[1:trimmed.length() - 1]
    if parse_decoration_symbol(inner) is Some(de) {
      if de is NavMarker(nav) {
        self.emit_nav_marker(nav)
      } else {
        self.ensure_voice(self.active_voice_id).push(de)
      }
    }
  } else if chars.length() >= 2 &&
    chars[0] == '"' &&
    chars[chars.length() - 1] == '"' {
    let inner = trimmed[1:trimmed.length() - 1].to_owned()
    if parse_nav_text(inner) is Some(nav) {
      self.emit_nav_marker(nav)
    } else if parse_tempo_change_text(inner) is Some(tc) {
      self.ensure_voice(self.active_voice_id).push(TempoChange(tc))
    } else {
      self.ensure_voice(self.active_voice_id).push(Annotation(inner))
    }
  }
}

///|
fn TuneBuilder::parse_body_chunk(
  self : TuneBuilder,
  chunk : StringView,
  line : Int32,
) -> Unit raise AbcError {
  let start_elems = self.ensure_voice(self.active_voice_id)
  self.sync_all_spans(line, 1)
  self.voice_last_line_start[self.active_voice_id] = start_elems.length()
  self.voice_last_lyric_verse[self.active_voice_id] = 0
  self.voice_last_lyric_raw.remove(self.active_voice_id)
  let preprocessed = preprocess_abc_body_chunk(
    chunk,
    self.macros,
    self.user_symbols,
  )

  let cur = CharCursor::new(preprocessed, line)
  while !cur.eof() {
    cur.skip_spaces()
    guard cur.peek() is Some(ch) else { break }
    let tok_col = cur.pos + 1
    match ch {
      '`' => cur.pos += 1
      // Voice overlay `&` rewinds current measure timeline for temporary polyphony
      '&' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(VoiceOverlay)
      }
      // Slur open or Tuplet `(p[:q[:r]]`
      '(' => {
        cur.pos += 1
        if cur.peek() is Some(d) && d >= '2' && d <= '9' {
          let p = cur.parse_uint_opt().unwrap_or(3)
          let mut q : Int32? = None
          let mut r : Int32? = None
          if cur.peek() is Some(':') {
            cur.pos += 1
            q = cur.parse_uint_opt()
            if cur.peek() is Some(':') {
              cur.pos += 1
              r = cur.parse_uint_opt()
            }
          }
          self.ensure_voice(self.active_voice_id).push(Tuplet({ p, q, r, }))
        } else {
          self.ensure_voice(self.active_voice_id).push(SlurStart)
        }
      }
      ')' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(SlurEnd)
      }
      '-' => {
        cur.pos += 1
        mark_last_element_tied(self.ensure_voice(self.active_voice_id))
      }
      '>' | '<' => {
        let dir = if ch == '>' { DottedLeft } else { DottedRight }
        let mut dots = 0
        while cur.peek() is Some(c2) && c2 == ch {
          dots += 1
          cur.pos += 1
        }
        self.ensure_voice(self.active_voice_id).push(BrokenRhythm(dir~, dots~))
      }
      '|' | ':' => {
        let bar_sb = StringBuilder()
        while cur.peek() is Some(bc) && (bc == '|' || bc == ':' || bc == ']') {
          bar_sb.write_char(bc)
          cur.pos += 1
        }
        let bar_tok = bar_sb.to_string()
        self.flush_pending_nav(self.active_voice_id)
        let elems = self.ensure_voice(self.active_voice_id)
        elems.push(BarLine)
        if bar_tok.has_prefix(":") {
          if bar_tok.contains("|") {
            let mut leading_colons = 0
            for bc in bar_tok {
              if bc == ':' {
                leading_colons += 1
              } else {
                break
              }
            }
            if leading_colons >= 2 {
              elems.push(RepeatEndCount(leading_colons + 1))
            } else {
              elems.push(RepeatEnd)
            }
          } else {
            elems.push(RepeatEnd)
          }
        }
        if bar_tok.has_suffix(":") {
          elems.push(RepeatStart)
        }
        if cur.peek() is Some(d) && d >= '1' && d <= '9' {
          let nums = cur.parse_ending_numbers()
          if nums.length() > 0 {
            elems.push(Ending(nums))
          }
        }
      }
      '[' =>
        if cur.peek_at(1) is Some(tag) &&
          is_ascii_alpha(tag) &&
          cur.peek_at(2) is Some(':') {
          let open_col = cur.pos + 1
          cur.pos += 3
          let val_sb = StringBuilder()
          while cur.peek() is Some(ic) && ic != ']' {
            val_sb.write_char(ic)
            cur.pos += 1
          }
          if cur.peek() is Some(']') {
            cur.pos += 1
          } else {
            self.warn_or_raise(
              line,
              open_col,
              "Unclosed inline field '[\{tag}:...'",
            )
          }
          let prev_voice = self.active_voice_id
          self.apply_inline_or_body_field(
            tag,
            val_sb.to_string(),
            line,
            is_standalone_line=false,
          )
          if self.active_voice_id != prev_voice {
            let v_elems = self.ensure_voice(self.active_voice_id)
            self.voice_last_line_start[self.active_voice_id] = v_elems.length()
            self.voice_last_lyric_verse[self.active_voice_id] = 0
          }
        } else if cur.peek_at(1) is Some('|' | ']') {
          cur.pos += 1
          let bar_sb = StringBuilder()
          while cur.peek() is Some(bc) && (bc == '|' || bc == ':' || bc == ']') {
            bar_sb.write_char(bc)
            cur.pos += 1
          }
          let bar_tok = bar_sb.to_string()
          self.flush_pending_nav(self.active_voice_id)
          let elems = self.ensure_voice(self.active_voice_id)
          elems.push(BarLine)
          if bar_tok.has_suffix(":") {
            elems.push(RepeatStart)
          }
          if cur.peek() is Some(d) && d >= '1' && d <= '9' {
            let nums = cur.parse_ending_numbers()
            if nums.length() > 0 {
              elems.push(Ending(nums))
            }
          }
        } else if cur.peek_at(1) is Some(d) && d >= '1' && d <= '9' {
          cur.pos += 1
          let nums = cur.parse_ending_numbers()
          if nums.length() > 0 {
            self.flush_pending_nav(self.active_voice_id)
            self.ensure_voice(self.active_voice_id).push(Ending(nums))
          }
        } else {
          let open_col = cur.pos + 1
          cur.pos += 1
          let notes : Array[NoteSpec] = []
          let chord_decs : Array[VoiceElement] = []
          let mut closed = false
          while !cur.eof() {
            cur.skip_spaces()
            guard cur.peek() is Some(cc) else { break }
            if cc == ']' {
              cur.pos += 1
              closed = true
              break
            } else if cc == '!' || cc == '+' {
              let delim = cc
              cur.pos += 1
              let dec_sb = StringBuilder()
              while cur.peek() is Some(dc) && dc != delim {
                dec_sb.write_char(dc)
                cur.pos += 1
              }
              if cur.peek() is Some(_) {
                cur.pos += 1
              }
              if parse_decoration_symbol(dec_sb.to_string()) is Some(de) {
                chord_decs.push(de)
              }
            } else if cc == '.' {
              cur.pos += 1
              chord_decs.push(ArticulationMark(Staccato))
            } else if cc == '~' {
              cur.pos += 1
              chord_decs.push(OrnamentMark(Roll))
            } else if cc == '^' ||
              cc == '_' ||
              cc == '=' ||
              DiatonicStep::from_abc_char(cc) is Some(_) {
              notes.push(cur.parse_note())
            } else {
              self.warn_or_raise(
                line,
                cur.pos + 1,
                "Unexpected character '\{cc}' inside chord",
              )
              cur.pos += 1
            }
          }
          if !closed {
            self.warn_or_raise(line, open_col, "Unclosed chord '['")
          }
          if notes.length() == 0 {
            self.warn_or_raise(line, open_col, "Empty chord '[]'")
          } else {
            let duration = cur.parse_duration_multiplier()
            let tied = if cur.peek() is Some('-') {
              cur.pos += 1
              true
            } else {
              false
            }
            let elems = self.ensure_voice(self.active_voice_id)
            for de in chord_decs {
              if de is NavMarker(nav) {
                self.emit_nav_marker(nav)
              } else {
                elems.push(de)
              }
            }
            elems.push(Chord({ notes, duration, tied, }))
            self.flush_pending_nav(self.active_voice_id)
          }
        }
      '{' => {
        let open_col = cur.pos + 1
        cur.pos += 1
        let pitches : Array[PitchSpec] = []
        let mut closed = false
        while !cur.eof() {
          cur.skip_spaces()
          guard cur.peek() is Some(gc) else { break }
          if gc == '}' {
            cur.pos += 1
            closed = true
            break
          } else if gc == '/' {
            cur.pos += 1
          } else if gc == '^' ||
            gc == '_' ||
            gc == '=' ||
            DiatonicStep::from_abc_char(gc) is Some(_) {
            let p = cur.parse_pitch()
            ignore(cur.parse_duration_multiplier())
            pitches.push(p)
          } else {
            self.warn_or_raise(
              line,
              cur.pos + 1,
              "Unexpected character '\{gc}' inside grace note",
            )
            cur.pos += 1
          }
        }
        if !closed {
          self.warn_or_raise(line, open_col, "Unclosed grace note '{'")
        }
        if pitches.length() > 0 {
          self.ensure_voice(self.active_voice_id).push(GraceNotes(pitches))
        }
      }
      '"' => {
        let open_col = cur.pos + 1
        cur.pos += 1
        let ann_sb = StringBuilder()
        while cur.peek() is Some(ac) && ac != '"' {
          if ac == '\\' && cur.peek_at(1) is Some(escaped) {
            ann_sb.write_char(escaped)
            cur.pos += 2
          } else {
            ann_sb.write_char(ac)
            cur.pos += 1
          }
        }
        if cur.peek() is Some('"') {
          cur.pos += 1
        } else {
          self.warn_or_raise(line, open_col, "Unclosed quoted annotation")
        }
        let ann_str = ann_sb.to_string()
        if parse_nav_text(ann_str) is Some(nav) {
          self.emit_nav_marker(nav)
        } else if parse_tempo_change_text(ann_str) is Some(tc) {
          self.ensure_voice(self.active_voice_id).push(TempoChange(tc))
        } else {
          self.ensure_voice(self.active_voice_id).push(Annotation(ann_str))
        }
      }
      '!' | '+' => {
        let open_col = cur.pos + 1
        let delim = ch
        cur.pos += 1
        let dec_sb = StringBuilder()
        while cur.peek() is Some(dc) && dc != delim {
          dec_sb.write_char(dc)
          cur.pos += 1
        }
        if cur.peek() is Some(_) {
          cur.pos += 1
        } else {
          self.warn_or_raise(line, open_col, "Unclosed decoration '\{delim}'")
        }
        if parse_decoration_symbol(dec_sb.to_string()) is Some(de) {
          if de is NavMarker(nav) {
            self.emit_nav_marker(nav)
          } else {
            self.ensure_voice(self.active_voice_id).push(de)
          }
        }
      }
      'z' | 'x' => {
        cur.pos += 1
        let duration = cur.parse_duration_multiplier()
        self
        .ensure_voice(self.active_voice_id)
        .push(Rest(duration~, multi_measure=false))
        self.flush_pending_nav(self.active_voice_id)
      }
      'Z' | 'X' => {
        cur.pos += 1
        let measures = cur.parse_uint_opt().unwrap_or(1)
        let count = if measures <= 0 { 1 } else { measures }
        self
        .ensure_voice(self.active_voice_id)
        .push(Rest(duration=Rat::from_int(count), multi_measure=true))
        self.flush_pending_nav(self.active_voice_id)
      }
      'y' => {
        cur.pos += 1
        ignore(cur.parse_duration_multiplier())
      }
      '.' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(ArticulationMark(Staccato))
      }
      _ if self.user_symbols.get(ch) is Some(rep) => {
        cur.pos += 1
        self.apply_user_symbol_replacement(rep)
      }
      '~' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(OrnamentMark(Roll))
      }
      'T' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(OrnamentMark(Trill))
      }
      'M' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(OrnamentMark(LowerMordent))
      }
      'P' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(OrnamentMark(UpperMordent))
      }
      'L' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(ArticulationMark(Accent))
      }
      'H' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(ArticulationMark(Fermata))
      }
      'S' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(NavMarker(Segno))
      }
      'O' => {
        cur.pos += 1
        self.ensure_voice(self.active_voice_id).push(NavMarker(Coda))
      }
      'u' | 'v' => cur.pos += 1
      _ =>
        if ch == '^' ||
          ch == '_' ||
          ch == '=' ||
          DiatonicStep::from_abc_char(ch) is Some(_) {
          if self.strict {
            let note = cur.parse_note()
            self.ensure_voice(self.active_voice_id).push(Note(note))
            self.flush_pending_nav(self.active_voice_id)
          } else {
            let bad_col = cur.pos + 1
            let note_opt : NoteSpec? = Some(cur.parse_note()) catch {
              ParseError(message~, ..) => {
                self.warnings.push({
                  line,
                  col: bad_col,
                  voice_id: Some(self.active_voice_id),
                  bar_number: None,
                  message,
                })
                None
              }
              _ => None
            }
            if note_opt is Some(note) {
              self.ensure_voice(self.active_voice_id).push(Note(note))
              self.flush_pending_nav(self.active_voice_id)
            }
          }
        } else {
          let bad_col = cur.pos + 1
          cur.pos += 1
          self.warn_or_raise(
            line,
            bad_col,
            "Unexpected character '\{ch}' in ABC tune body",
          )
        }
    }
    self.sync_all_spans(line, tok_col)
  }
}

///|
fn TuneBuilder::build(self : TuneBuilder) -> AbcTune {
  for id in self.voice_order.copy() {
    self.flush_pending_nav(id)
  }
  self.sync_all_spans(1, 1)
  let resolved_unit = match self.unit_length {
    Some(l) => l
    None => self.meter.default_unit_length()
  }
  let voices : Array[VoiceStream] = []
  for id in self.voice_order {
    let base_def = self.voice_defs.get(id).unwrap_or(VoiceDef::new(id))
    let def = if self.key_percussion && !base_def.percussion {
      {
        ..base_def,
        percussion: true,
        channel: Some(base_def.channel.unwrap_or(9)),
      }
    } else {
      base_def
    }
    let elements = self.voice_elements.get(id).unwrap_or([])
    let spans = self.voice_spans.get(id).unwrap_or([])
    voices.push({ def, elements, spans, })
  }
  if voices.length() == 0 {
    let base_def = VoiceDef::new("1")
    let def = if self.key_percussion {
      { ..base_def, percussion: true, channel: Some(9), }
    } else {
      base_def
    }
    voices.push({ def, elements: [], spans: [], })
  }
  if self.header_fields.length() > 0 {
    for v_idx in 0..<voices.length() {
      let prefixed : Array[VoiceElement] = []
      let prefixed_spans : Array[SourceSpan] = []
      for f in self.header_fields {
        let broadcast_to_all = match f {
          MidiDrumMap(..)
          | MidiMiddleC(_)
          | BeatConfig(..)
          | BeatString(_)
          | BeatAccents(_)
          | BeatMod(_)
          | StressModel(_)
          | TemperamentLinear(..)
          | TemperamentNormal
          | GraceFraction(_)
          | GraceDivider(_)
          | FermataFixed(_)
          | ExpandOrnaments(_)
          | NormalGate(_) => true
          _ => false
        }
        if v_idx == 0 || broadcast_to_all {
          prefixed.push(Field(f))
          prefixed_spans.push({ line: 1, col: 1, })
        }
      }
      if prefixed.length() > 0 {
        for e in voices[v_idx].elements {
          prefixed.push(e)
        }
        for sp in voices[v_idx].spans {
          prefixed_spans.push(sp)
        }
        voices[v_idx] = {
          ..voices[v_idx],
          elements: prefixed,
          spans: prefixed_spans,
        }
      }
    }
  }
  {
    reference: self.reference,
    titles: self.titles,
    composer: self.composer,
    words: self.words,
    part_order: self.part_order,
    meter: self.meter,
    unit_length: resolved_unit,
    tempo: self.tempo,
    key: self.key,
    key_transpose: self.key_transpose,
    key_percussion: self.key_percussion,
    voices,
    warnings: self.warnings,
  }
}

///|
fn is_field_line(line : StringView) -> (Char, StringView)? {
  let mut i = 0
  let mut first : Char? = None
  let mut second : Char? = None
  for ch in line {
    if i == 0 {
      first = Some(ch)
    } else if i == 1 {
      second = Some(ch)
      break
    }
    i += 1
  }
  match (first, second) {
    (Some(tag), Some(':')) if is_ascii_alpha(tag) || tag == '+' =>
      Some((tag, line[2:]))
    _ => None
  }
}

///|
fn init_tune_from_file_header(
  strict : Bool,
  file_program : Int32?,
  file_channel : Int32?,
  file_transpose : Int32,
  file_velocity : Int32?,
  file_fields : ArrayView[InlineField],
  file_macros : ArrayView[MacroDef],
  file_user_symbols : Map[Char, String],
) -> TuneBuilder {
  let tb = TuneBuilder::new(strict~)
  tb.pending_global_program = file_program
  tb.pending_global_channel = file_channel
  tb.pending_global_transpose = file_transpose
  tb.pending_global_velocity = file_velocity
  for f in file_fields {
    tb.header_fields.push(f)
  }
  for m in file_macros {
    tb.macros.push(m)
  }
  file_user_symbols.each((k, v) => tb.user_symbols[k] = v)
  tb
}

///|
/// Normalize raw ABC file text by stripping a leading UTF-8 BOM (`\u{FEFF}`)
/// and converting CRLF (`\r\n`) or standalone CR (`\r`) line endings into `\n`.
fn normalize_abc_source(source : String) -> Array[String] {
  let chars : Array[Char] = []
  for ch in source {
    chars.push(ch)
  }
  let mut i = if chars.get(0) == Some('\u{FEFF}') { 1 } else { 0 }
  let lines : Array[String] = []
  let mut sb = StringBuilder()
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\r' {
      lines.push(sb.to_string())
      sb = StringBuilder()
      if chars.get(i + 1) == Some('\n') {
        i += 2
      } else {
        i += 1
      }
    } else if ch == '\n' {
      lines.push(sb.to_string())
      sb = StringBuilder()
      i += 1
    } else {
      sb.write_char(ch)
      i += 1
    }
  }
  lines.push(sb.to_string())
  lines
}

///|
/// Parse all ABC tunes contained in `source`. When `strict` is `false`, non-fatal
/// syntax issues are recorded in each `AbcTune::warnings` list and recovered cleanly.
pub fn parse_abc_all(
  source : String,
  strict~ : Bool = true,
) -> Array[AbcTune] raise AbcError {
  let tunes : Array[AbcTune] = []
  let mut current : TuneBuilder? = None
  let mut file_program : Int32? = None
  let mut file_channel : Int32? = None
  let mut file_transpose = 0
  let mut file_velocity : Int32? = None
  let file_fields : Array[InlineField] = []
  let file_macros : Array[MacroDef] = []
  let file_user_symbols : Map[Char, String] = Map([])
  let mut continued_body = StringBuilder()
  let mut continued_line = 1
  let mut has_continuation = false
  let mut continued_field_tag : Char? = None
  let mut continued_field_val = StringBuilder()
  let mut continued_field_line = 1

  let raw_lines = normalize_abc_source(source)

  for idx, raw in raw_lines {
    let line_no = idx + 1
    let trimmed_raw = raw.trim()

    if ascii_lower(trimmed_raw).has_prefix("%%midi ") {
      if has_continuation {
        if current is Some(tb) {
          tb.parse_body_chunk(continued_body.to_string(), continued_line)
        }
        continued_body = StringBuilder()
        has_continuation = false
      }
      let rest = trimmed_raw[7:]
      match current {
        Some(tb) => tb.apply_midi_directive(rest, line_no)
        None => {
          let tmp = TuneBuilder::new(strict~)
          tmp.pending_global_program = file_program
          tmp.pending_global_channel = file_channel
          tmp.pending_global_transpose = file_transpose
          tmp.pending_global_velocity = file_velocity
          tmp.apply_midi_directive(rest, line_no)
          file_program = tmp.pending_global_program
          file_channel = tmp.pending_global_channel
          file_transpose = tmp.pending_global_transpose
          file_velocity = tmp.pending_global_velocity
          for f in tmp.header_fields {
            file_fields.push(f)
          }
        }
      }
      continue
    }
    if trimmed_raw.has_prefix("%") {
      continue
    }

    let (cleaned, continues) = strip_comment_and_continuation(raw)
    if cleaned == "" {
      if continued_field_tag is Some(ftag) {
        if current is Some(tb) && tb.in_body {
          tb.apply_inline_or_body_field(
            ftag,
            continued_field_val.to_string(),
            continued_field_line,
            is_standalone_line=true,
          )
        }
        continued_field_tag = None
        continued_field_val = StringBuilder()
      }
      if has_continuation {
        if current is Some(tb) {
          tb.parse_body_chunk(continued_body.to_string(), continued_line)
        }
        continued_body = StringBuilder()
        has_continuation = false
      }
      if current is Some(tb) {
        tunes.push(tb.build())
        current = None
      }
      continue
    }

    if continued_field_tag is Some(ftag) {
      continued_field_val.write_char(' ')
      continued_field_val.write_string(cleaned)
      if !continues {
        if current is Some(tb) && tb.in_body {
          tb.apply_inline_or_body_field(
            ftag,
            continued_field_val.to_string(),
            continued_field_line,
            is_standalone_line=true,
          )
        }
        continued_field_tag = None
        continued_field_val = StringBuilder()
      }
      continue
    }

    let field_opt = is_field_line(cleaned)
    if has_continuation && field_opt is None {
      continued_body.write_char(' ')
      continued_body.write_string(cleaned)
      if !continues {
        if current is Some(tb) {
          tb.parse_body_chunk(continued_body.to_string(), continued_line)
        }
        continued_body = StringBuilder()
        has_continuation = false
      }
      continue
    }

    if field_opt is Some((tag, val)) {
      if has_continuation {
        if current is Some(tb) {
          tb.parse_body_chunk(continued_body.to_string(), continued_line)
        }
        continued_body = StringBuilder()
        has_continuation = false
      }
      // File-header `U:`, `m:`, and `I:` before any tune begins apply to all tunes in the file
      if current is None && (tag == 'U' || tag == 'm' || tag == 'I') {
        match tag {
          'U' =>
            if parse_user_symbol_def(val) is Some((sym, rep)) {
              file_user_symbols[sym] = rep
            }
          'm' => if parse_macro_def(val) is Some(md) { file_macros.push(md) }
          'I' => {
            let trimmed_v = val.trim()
            if ascii_lower(trimmed_v).has_prefix("midi ") {
              let tmp = TuneBuilder::new(strict~)
              tmp.pending_global_program = file_program
              tmp.pending_global_channel = file_channel
              tmp.pending_global_transpose = file_transpose
              tmp.pending_global_velocity = file_velocity
              tmp.apply_midi_directive(trimmed_v[5:], line_no)
              file_program = tmp.pending_global_program
              file_channel = tmp.pending_global_channel
              file_transpose = tmp.pending_global_transpose
              file_velocity = tmp.pending_global_velocity
              for f in tmp.header_fields {
                file_fields.push(f)
              }
            }
          }
          _ => ()
        }
        continue
      }

      if tag == 'X' {
        if current is Some(prev_tb) {
          tunes.push(prev_tb.build())
        }
        let tb = init_tune_from_file_header(
          strict, file_program, file_channel, file_transpose, file_velocity, file_fields,
          file_macros, file_user_symbols,
        )
        let cur = CharCursor::new(val.trim(), line_no)
        tb.reference = cur.parse_uint_opt().unwrap_or(1)
        current = Some(tb)
        continue
      }

      let tb = match current {
        Some(existing) => existing
        None => {
          let fresh = init_tune_from_file_header(
            strict, file_program, file_channel, file_transpose, file_velocity, file_fields,
            file_macros, file_user_symbols,
          )
          current = Some(fresh)
          fresh
        }
      }

      if !tb.in_body {
        match tag {
          'T' => tb.titles.push(val.trim().to_owned())
          'C' => tb.composer = Some(val.trim().to_owned())
          'W' => tb.words.push(val.trim().to_owned())
          'U' =>
            if parse_user_symbol_def(val) is Some((sym, rep)) {
              tb.user_symbols[sym] = rep
            }
          'm' => if parse_macro_def(val) is Some(md) { tb.macros.push(md) }
          'P' => tb.part_order = parse_part_order(val)
          'M' => tb.meter = parse_meter(val, line=line_no)
          'L' => tb.unit_length = Some(parse_unit_length(val, line=line_no))
          'Q' => tb.tempo = parse_tempo(val, line=line_no)
          'V' => {
            let vd = parse_voice_spec(val, tb.voice_defs, line_no)
            tb.voice_defs[vd.id] = vd
            ignore(tb.ensure_voice(vd.id))
            tb.active_voice_id = vd.id
          }
          'K' => {
            let (k, tr, is_perc) = parse_key_with_perc(val, line_no)
            tb.key = k
            tb.key_transpose = tr.unwrap_or(0)
            tb.key_percussion = is_perc
            tb.in_body = true
          }
          'I' => {
            let trimmed_v = val.trim()
            if ascii_lower(trimmed_v).has_prefix("midi ") {
              tb.apply_midi_directive(trimmed_v[5:], line_no)
            }
          }
          _ => ()
        }
      } else if continues && (tag == 'w' || tag == 'W' || tag == '+') {
        continued_field_tag = Some(tag)
        continued_field_val = StringBuilder()
        continued_field_val.write_stringview(val)
        continued_field_line = line_no
      } else {
        tb.apply_inline_or_body_field(
          tag,
          val,
          line_no,
          is_standalone_line=true,
        )
      }
    } else {
      let tb = match current {
        Some(existing) => existing
        None => {
          let fresh = init_tune_from_file_header(
            strict, file_program, file_channel, file_transpose, file_velocity, file_fields,
            file_macros, file_user_symbols,
          )
          current = Some(fresh)
          fresh
        }
      }
      tb.in_body = true
      if continues {
        continued_body = StringBuilder()
        continued_body.write_string(cleaned)
        continued_line = line_no
        has_continuation = true
      } else {
        tb.parse_body_chunk(cleaned, line_no)
      }
    }
  }

  if continued_field_tag is Some(ftag) {
    if current is Some(tb) && tb.in_body {
      tb.apply_inline_or_body_field(
        ftag,
        continued_field_val.to_string(),
        continued_field_line,
        is_standalone_line=true,
      )
    }
  }
  if has_continuation {
    if current is Some(tb) {
      tb.parse_body_chunk(continued_body.to_string(), continued_line)
    }
  }
  if current is Some(tb) {
    tunes.push(tb.build())
  }
  tunes
}

///|
/// Parse the first ABC tune in `source`.
pub fn parse_abc(
  source : String,
  strict~ : Bool = true,
) -> AbcTune raise AbcError {
  let tunes = parse_abc_all(source, strict~)
  guard tunes.get(0) is Some(first) else {
    raise ParseError(line=1, message="No ABC tune found in input")
  }
  first
}
