///|
/// Parsed guitar chord symbol (e.g. `"Am7"`, `"G7/B"`, `"Fmaj7"`, `"N.C."`)
/// used to synthesize automatic rhythmic accompaniment (`GChord`).
#derive(Debug, Eq, ToJson)
pub struct GuitarChord {
  symbol : String
  root_pc : Int32
  bass_pc : Int32
  fifth_pc : Int32
  intervals : Array[Int32]
  is_silent : Bool
}

///|
fn parse_chord_pitch_class(chars : ArrayView[Char]) -> (Int32, Int32)? {
  guard chars.get(0) is Some(letter) else { return None }
  let base : Int32 = match letter {
    'C' => 0
    'D' => 2
    'E' => 4
    'F' => 5
    'G' => 7
    'A' => 9
    'B' => 11
    _ => return None
  }
  match chars.get(1) {
    Some('#' | '♯') => Some(((base + 1) % 12, 2))
    Some('b' | '♭') => Some(((base + 11) % 12, 2))
    _ => Some((base, 1))
  }
}

///|
fn parse_chord_quality(qual : String) -> (Array[Int32], Int32)? {
  match qual {
    "" | "M" | "maj" | "Maj" => Some(([0, 4, 7], 7))
    "m" | "min" | "Min" | "-" => Some(([0, 3, 7], 7))
    "7" | "dom7" => Some(([0, 4, 7, 10], 7))
    "M7" | "maj7" | "Maj7" | "ma7" | "Δ" | "Δ7" => Some(([0, 4, 7, 11], 7))
    "m7" | "min7" | "-7" => Some(([0, 3, 7, 10], 7))
    "mM7" | "mmaj7" | "m(maj7)" => Some(([0, 3, 7, 11], 7))
    "dim" | "o" => Some(([0, 3, 6], 6))
    "dim7" | "o7" => Some(([0, 3, 6, 9], 6))
    "m7b5" | "ø" | "ø7" => Some(([0, 3, 6, 10], 6))
    "aug" | "+" => Some(([0, 4, 8], 8))
    "aug7" | "+7" | "7#5" | "7+5" => Some(([0, 4, 8, 10], 8))
    "7b5" => Some(([0, 4, 6, 10], 6))
    "sus" | "sus4" => Some(([0, 5, 7], 7))
    "sus2" => Some(([0, 2, 7], 7))
    "7sus" | "7sus4" => Some(([0, 5, 7, 10], 7))
    "7sus2" => Some(([0, 2, 7, 10], 7))
    "6" | "maj6" | "M6" => Some(([0, 4, 7, 9], 7))
    "m6" | "min6" => Some(([0, 3, 7, 9], 7))
    "6/9" | "69" => Some(([0, 4, 7, 9, 2], 7))
    "5" => Some(([0, 7], 7))
    "9" => Some(([0, 4, 7, 10, 2], 7))
    "m9" | "min9" => Some(([0, 3, 7, 10, 2], 7))
    "maj9" | "M9" => Some(([0, 4, 7, 11, 2], 7))
    "add9" | "add2" | "2" => Some(([0, 4, 7, 2], 7))
    "madd9" | "madd2" => Some(([0, 3, 7, 2], 7))
    "11" => Some(([0, 4, 7, 10, 5], 7))
    "m11" => Some(([0, 3, 7, 10, 5], 7))
    "13" => Some(([0, 4, 7, 10, 9], 7))
    "7b9" => Some(([0, 4, 7, 10, 1], 7))
    "7#9" => Some(([0, 4, 7, 10, 3], 7))
    _ => None
  }
}

///|
/// Parse an ABC quoted string into a `GuitarChord` if it is a valid chord symbol
/// (or `"N.C."` / `"tacet"`), returning `None` for text annotations (`"^..."`, `"Fine"`, `"D.C."`).
pub fn parse_guitar_chord(raw : StringView) -> GuitarChord? {
  let trimmed = raw.trim()
  if trimmed == "" {
    return None
  }
  let chars : Array[Char] = []
  for ch in trimmed {
    chars.push(ch)
  }
  let first = chars[0]
  if first == '^' ||
    first == '_' ||
    first == '<' ||
    first == '>' ||
    first == '@' {
    return None
  }
  let low = ascii_lower(trimmed)
  if low == "n.c." || low == "nc" || low == "tacet" || low == "none" {
    return Some({
      symbol: trimmed.to_owned(),
      root_pc: 0,
      bass_pc: 0,
      fifth_pc: 0,
      intervals: [],
      is_silent: true,
    })
  }
  guard parse_chord_pitch_class(chars[:]) is Some((root_pc, consumed)) else {
    return None
  }
  let rest = chars[consumed:]
  // Check for slash bass `/X` where `X` is an uppercase pitch letter `A..G`
  let mut slash_pos : Int32? = None
  for idx, ch in rest {
    if ch == '/' &&
      rest.get(idx + 1) is Some(b_ch) &&
      b_ch >= 'A' &&
      b_ch <= 'G' {
      slash_pos = Some(idx)
      break
    }
  }
  let (qual_chars, bass_pc) = match slash_pos {
    Some(sp) => {
      let bass_slice = rest[sp + 1:]
      guard parse_chord_pitch_class(bass_slice) is Some((b_pc, b_len)) &&
        b_len == bass_slice.length() else {
        return None
      }
      (rest[:sp], b_pc)
    }
    None => (rest, root_pc)
  }
  let qual_sb = StringBuilder()
  for ch in qual_chars {
    if ch != ' ' {
      qual_sb.write_char(ch)
    }
  }
  guard parse_chord_quality(qual_sb.to_string()) is Some((intervals, fifth_off)) else {
    return None
  }
  let fifth_pc = (root_pc + fifth_off) % 12
  Some({
    symbol: trimmed.to_owned(),
    root_pc,
    bass_pc,
    fifth_pc,
    intervals,
    is_silent: false,
  })
}

///|
/// Return a transposed copy of `self` shifted by `semitones`.
pub fn GuitarChord::transpose(
  self : GuitarChord,
  semitones : Int32,
) -> GuitarChord {
  if self.is_silent || semitones == 0 {
    return self
  }
  let shift = (semitones % 12 + 12) % 12
  {
    ..self,
    root_pc: (self.root_pc + shift) % 12,
    bass_pc: (self.bass_pc + shift) % 12,
    fifth_pc: (self.fifth_pc + shift) % 12,
  }
}

///|
/// Compute compact smooth-voice-led MIDI chord pitches in `[55..66]` (`G3..F#4`).
pub fn GuitarChord::upper_voicing(self : GuitarChord) -> Array[Int32] {
  let pitches : Array[Int32] = []
  for iv in self.intervals {
    let pc = (self.root_pc + iv) % 12
    // Place pitch class into `[55..66]` (`55` = G3, pitch class `7`)
    let p = 55 + (pc - 7 + 12) % 12
    if !pitches.contains(p) {
      pitches.push(p)
    }
  }
  pitches.sort_by((a, b) => a.compare(b))
  pitches
}

///|
/// Compute bass MIDI pitch in `[36..47]` (`C2..B2`), optionally using alternating fifth.
pub fn GuitarChord::bass_pitch(self : GuitarChord, use_fifth~ : Bool) -> Int32 {
  let pc = if use_fifth && self.bass_pc == self.root_pc {
    self.fifth_pc
  } else {
    self.bass_pc
  }
  36 + (pc % 12 + 12) % 12
}

///|
/// Default meter-adapted `gchord` pattern string (`f`=root bass, `A`=alternating fifth bass,
/// `c`=upper chord, `b`=bass+chord, `g`/`h`/`i`=arpeggio tones, `z`=rest).
pub fn default_gchord_pattern(meter : Meter) -> String {
  if meter.is_free {
    return "fcAc"
  }
  if meter.den == 8 && meter.num == 6 {
    "fzcAzc"
  } else if meter.den == 8 && meter.num == 9 {
    "fzcfzcfzc"
  } else if meter.den == 8 && meter.num == 12 {
    "fzcAzcfzcAzc"
  } else if meter.num == 3 {
    "fcc"
  } else if meter.num == 2 {
    "fcAc"
  } else if meter.num == 4 {
    "fcAc"
  } else if meter.num == 5 {
    "fccAc"
  } else if meter.num == 7 && meter.den == 8 {
    "fzcfzcz"
  } else {
    let sb = StringBuilder()
    let n = meter.num.clamp(min=1, max=16)
    sb.write_char('f')
    for _ in 1..<n {
      sb.write_char('c')
    }
    sb.to_string()
  }
}

///|
priv struct GChordSegment {
  start_time : Rat
  bar_start : Rat
  meter : Meter
  pattern_override : String?
  program : Int32
  base_velocity : Int32
  chord : GuitarChord
}

///|
fn count_trailing_z(pat_chars : ArrayView[Char], slot : Int32) -> Int32 {
  let mut count = 0
  let mut j = slot + 1
  while j < pat_chars.length() && pat_chars[j] == 'z' {
    count += 1
    j += 1
  }
  count
}

///|
fn synthesize_gchord_track(
  segments : ArrayView[GChordSegment],
  end_time : Rat,
  channel : Int32,
  init_program : Int32,
  whole_ticks : Int32,
) -> MidiTrack? {
  let mut has_active = false
  for seg in segments {
    if !seg.chord.is_silent {
      has_active = true
      break
    }
  }
  if !has_active {
    return None
  }

  let notes : Array[MidiNote] = []
  let events : Array[MidiEvent] = []
  let track_name = "GChord Accompaniment"
  let mut cur_prog = init_program.clamp(min=0, max=127)
  events.push({ tick: 0, kind: TrackName(track_name), })
  events.push({ tick: 0, kind: ProgramChange(channel~, program=cur_prog), })

  for idx, seg in segments {
    let raw_seg_end = if idx + 1 < segments.length() {
      segments[idx + 1].start_time
    } else {
      end_time
    }
    let seg_end = if raw_seg_end < end_time { raw_seg_end } else { end_time }
    if seg.chord.is_silent || seg_end <= seg.start_time {
      continue
    }

    if seg.program != cur_prog {
      cur_prog = seg.program.clamp(min=0, max=127)
      let tick = seg.start_time.to_ticks(whole_ticks)
      events.push({ tick, kind: ProgramChange(channel~, program=cur_prog), })
    }

    let pat_str = match seg.pattern_override {
      Some(p) if p != "" => p
      _ => default_gchord_pattern(seg.meter)
    }
    let pat_chars : Array[Char] = []
    for ch in pat_str {
      pat_chars.push(ch)
    }
    let pat_len = pat_chars.length()
    if pat_len == 0 {
      continue
    }

    let meas_len = seg.meter.measure_length()
    let step_dur = meas_len / Rat::from_int(pat_len)
    if !step_dur.is_positive() {
      continue
    }

    let upper = seg.chord.upper_voicing()
    let bass_vel_base = (seg.base_velocity * 78 / 100).clamp(min=24, max=112)
    let chord_vel_base = (seg.base_velocity * 64 / 100).clamp(min=20, max=100)

    // Find first pulse index `k` relative to `seg.bar_start`
    let rel = seg.start_time - seg.bar_start
    let q_rat = rel / step_dur
    let mut k = (q_rat.num / q_rat.den).to_int()
    while seg.bar_start + Rat::from_int(k) * step_dur < seg.start_time {
      k += 1
    }

    // If chord starts off-grid between pulses, strike a crisp syncopated block chord
    let first_grid = seg.bar_start + Rat::from_int(k) * step_dur
    if seg.start_time < first_grid {
      let sync_end = if first_grid < seg_end { first_grid } else { seg_end }
      let sync_dur = (sync_end - seg.start_time) * Rat::from_ints(4, 5)
      if sync_dur.is_positive() {
        let bp = seg.chord.bass_pitch(use_fifth=false)
        emit_note_from_rat(
          notes,
          events,
          seg.start_time,
          seg.start_time + sync_dur,
          whole_ticks,
          channel,
          bp,
          bass_vel_base,
        )
        for up in upper {
          emit_note_from_rat(
            notes,
            events,
            seg.start_time,
            seg.start_time + sync_dur,
            whole_ticks,
            channel,
            up,
            chord_vel_base,
          )
        }
      }
    }

    let mut is_first_pulse_of_chord = true
    let mut guard_steps = 0
    while guard_steps < 4096 {
      guard_steps += 1
      let onset = seg.bar_start + Rat::from_int(k) * step_dur
      if onset >= seg_end {
        break
      }
      let slot = (k % pat_len + pat_len) % pat_len
      let act = pat_chars[slot]
      let avail = seg_end - onset
      let bass_vel = if slot == 0 {
        (bass_vel_base + 6).clamp(min=24, max=118)
      } else {
        bass_vel_base
      }

      match act {
        'z' => ()
        'f' | 'F' | 'A' | 'a' => {
          let use_fifth = (act == 'A' || act == 'a' || act == 'F') &&
            !is_first_pulse_of_chord
          let bp = seg.chord.bass_pitch(use_fifth~)
          let extra_z = count_trailing_z(pat_chars, slot)
          let span_steps = 1 + (if extra_z > 0 { 1 } else { 0 })
          let raw_span = step_dur * Rat::from_int(span_steps)
          let capped = if raw_span < avail { raw_span } else { avail }
          let gated = capped * Rat::from_ints(17, 20)
          emit_note_from_rat(
            notes,
            events,
            onset,
            onset + gated,
            whole_ticks,
            channel,
            bp,
            bass_vel,
          )
        }
        'c' => {
          let capped = if step_dur < avail { step_dur } else { avail }
          let gated = capped * Rat::from_ints(7, 10)
          for up in upper {
            emit_note_from_rat(
              notes,
              events,
              onset,
              onset + gated,
              whole_ticks,
              channel,
              up,
              chord_vel_base,
            )
          }
        }
        'b' => {
          let bp = seg.chord.bass_pitch(use_fifth=false)
          let capped = if step_dur < avail { step_dur } else { avail }
          let gated = capped * Rat::from_ints(4, 5)
          emit_note_from_rat(
            notes,
            events,
            onset,
            onset + gated,
            whole_ticks,
            channel,
            bp,
            bass_vel,
          )
          for up in upper {
            emit_note_from_rat(
              notes,
              events,
              onset,
              onset + gated,
              whole_ticks,
              channel,
              up,
              chord_vel_base,
            )
          }
        }
        'g' | 'h' | 'i' | 'j' =>
          if upper.length() > 0 {
            let tone_idx = match act {
              'g' => 0
              'h' => 1
              'i' => 2
              _ => 3
            }
            let up = upper[tone_idx % upper.length()]
            let capped = if step_dur < avail { step_dur } else { avail }
            let gated = capped * Rat::from_ints(9, 10)
            emit_note_from_rat(
              notes,
              events,
              onset,
              onset + gated,
              whole_ticks,
              channel,
              up,
              chord_vel_base,
            )
          }
        _ => ()
      }
      is_first_pulse_of_chord = false
      k += 1
    }
  }

  if notes.length() == 0 {
    None
  } else {
    Some({
      name: track_name,
      channel: Some(channel),
      program: Some(cur_prog),
      notes,
      lyrics: [],
      events,
    })
  }
}
