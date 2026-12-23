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
/// (or `"N.C."` / `"tacet"`), honoring optional user-defined `%%MIDI chordname` intervals
/// and returning `None` for text annotations (`"^..."`, `"Fine"`, `"D.C."`).
pub fn parse_guitar_chord(
  raw : StringView,
  custom_chords? : Map[String, Array[Int32]],
) -> GuitarChord? {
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
  let qual_str = qual_sb.to_string()
  let custom_match : (Array[Int32], Int32)? = match custom_chords {
    Some(cmap) =>
      match cmap.get(qual_str) {
        Some(ivs) => {
          let fifth = if ivs.contains(7) {
            7
          } else if ivs.contains(6) {
            6
          } else if ivs.contains(8) {
            8
          } else {
            7
          }
          Some((ivs.copy(), fifth))
        }
        None => None
      }
    None => None
  }
  let resolved = match custom_match {
    Some(pair) => Some(pair)
    None => parse_chord_quality(qual_str)
  }
  guard resolved is Some((intervals, fifth_off)) else { return None }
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
priv struct PatternStep {
  action : Char
  units : Int32
  start_unit : Int32
  hit_index : Int32
}

///|
fn parse_weighted_pattern(pat : StringView) -> (Array[PatternStep], Int32) {
  let chars = string_to_chars(pat)
  let steps : Array[PatternStep] = []
  let mut total_units = 0
  let mut hit_idx = 0
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == ' ' || ch == '\t' {
      i += 1
      continue
    }
    if is_ascii_digit(ch) {
      i += 1
      continue
    }
    i += 1
    let mut weight = 0
    let mut has_w = false
    while i < chars.length() && is_ascii_digit(chars[i]) {
      has_w = true
      weight = weight * 10 + (chars[i].to_int() - '0'.to_int())
      i += 1
    }
    let units = if has_w && weight > 0 {
      weight.clamp(min=1, max=64)
    } else {
      1
    }
    let cur_hit = if ch == 'd' || ch == 'D' {
      let h = hit_idx
      hit_idx += 1
      h
    } else {
      -1
    }
    steps.push({
      action: ch,
      units,
      start_unit: total_units,
      hit_index: cur_hit,
    })
    total_units += units
  }
  (steps, total_units)
}

///|
priv struct GChordControlEvent {
  tick : Int32
  is_bass : Bool
  cc : (Int32, Int32)?
  bend : Int32?
}

///|
priv struct GChordSegment {
  start_time : Rat
  cycle_anchor : Rat
  meter : Meter
  pattern_override : String?
  gchord_bars : Int32
  chord_program : Int32
  chord_octave : Int32
  chord_vol : Int32?
  bass_program : Int32?
  bass_octave : Int32
  bass_vol : Int32?
  base_velocity : Int32
  chord : GuitarChord
}

///|
fn count_trailing_z_units(
  steps : ArrayView[PatternStep],
  slot : Int32,
) -> Int32 {
  let mut units = 0
  let mut j = slot + 1
  while j < steps.length() && (steps[j].action == 'z' || steps[j].action == 'Z') {
    units += steps[j].units
    j += 1
  }
  units
}

///|
fn synthesize_gchord_tracks(
  segments : ArrayView[GChordSegment],
  extra_controls : ArrayView[GChordControlEvent],
  end_time : Rat,
  used_channels : Map[Int32, Bool],
  channel_cursor : Ref[Int32],
  whole_ticks : Int32,
  tuning_bend : Int32,
) -> Array[MidiTrack] {
  let mut has_active = false
  let mut split_bass = false
  for seg in segments {
    if !seg.chord.is_silent {
      has_active = true
    }
    if seg.bass_program is Some(_) {
      split_bass = true
    }
  }
  for ctl in extra_controls {
    if ctl.is_bass {
      split_bass = true
    }
  }
  if !has_active {
    return []
  }

  let chord_ch = allocate_melodic_channel(used_channels, channel_cursor)
  let bass_ch = if split_bass {
    allocate_melodic_channel(used_channels, channel_cursor)
  } else {
    chord_ch
  }

  let chord_notes : Array[MidiNote] = []
  let chord_events : Array[MidiEvent] = []
  let mut cur_chord_prog = segments[0].chord_program.clamp(min=0, max=127)
  chord_events.push({ tick: 0, kind: TrackName("GChord Accompaniment"), })
  chord_events.push({
    tick: 0,
    kind: ProgramChange(channel=chord_ch, program=cur_chord_prog),
  })
  if tuning_bend != 8192 {
    emit_rpn_bend_sensitivity(chord_events, chord_ch)
    chord_events.push({
      tick: 0,
      kind: PitchBend(channel=chord_ch, value=tuning_bend),
    })
  }

  let bass_notes : Array[MidiNote] = []
  let bass_events : Array[MidiEvent] = []
  let mut cur_bass_prog = segments[0].bass_program
    .unwrap_or(cur_chord_prog)
    .clamp(min=0, max=127)
  if split_bass {
    bass_events.push({ tick: 0, kind: TrackName("GChord Bass"), })
    bass_events.push({
      tick: 0,
      kind: ProgramChange(channel=bass_ch, program=cur_bass_prog),
    })
    if tuning_bend != 8192 {
      emit_rpn_bend_sensitivity(bass_events, bass_ch)
      bass_events.push({
        tick: 0,
        kind: PitchBend(channel=bass_ch, value=tuning_bend),
      })
    }
  }

  for ctl in extra_controls {
    if ctl.is_bass && split_bass {
      if ctl.cc is Some((controller, value)) {
        bass_events.push({
          tick: ctl.tick,
          kind: ControlChange(channel=bass_ch, controller~, value~),
        })
      }
      if ctl.bend is Some(value) {
        bass_events.push({
          tick: ctl.tick,
          kind: PitchBend(channel=bass_ch, value~),
        })
      }
    } else {
      if ctl.cc is Some((controller, value)) {
        chord_events.push({
          tick: ctl.tick,
          kind: ControlChange(channel=chord_ch, controller~, value~),
        })
      }
      if ctl.bend is Some(value) {
        chord_events.push({
          tick: ctl.tick,
          kind: PitchBend(channel=chord_ch, value~),
        })
      }
    }
  }

  let mut cached_pat_str = ""
  let mut cached_steps : Array[PatternStep] = []
  let mut cached_total_units = 0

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

    let next_c_prog = seg.chord_program.clamp(min=0, max=127)
    if next_c_prog != cur_chord_prog {
      cur_chord_prog = next_c_prog
      let tick = seg.start_time.to_ticks(whole_ticks)
      chord_events.push({
        tick,
        kind: ProgramChange(channel=chord_ch, program=cur_chord_prog),
      })
    }
    if split_bass {
      let next_b_prog = seg.bass_program
        .unwrap_or(cur_bass_prog)
        .clamp(min=0, max=127)
      if next_b_prog != cur_bass_prog {
        cur_bass_prog = next_b_prog
        let tick = seg.start_time.to_ticks(whole_ticks)
        bass_events.push({
          tick,
          kind: ProgramChange(channel=bass_ch, program=cur_bass_prog),
        })
      }
    }

    let pat_str = match seg.pattern_override {
      Some(p) if p != "" => p
      _ => default_gchord_pattern(seg.meter)
    }
    if pat_str != cached_pat_str {
      let (parsed_steps, parsed_units) = parse_weighted_pattern(pat_str)
      cached_pat_str = pat_str
      cached_steps = parsed_steps
      cached_total_units = parsed_units
    }
    let steps = cached_steps
    let total_units = cached_total_units
    if steps.length() == 0 || total_units <= 0 {
      continue
    }

    let bars_span = seg.gchord_bars.clamp(min=1, max=32)
    let cycle_len = seg.meter.measure_length() * Rat::from_int(bars_span)
    let unit_dur = cycle_len / Rat::from_int(total_units)
    if !unit_dur.is_positive() || !cycle_len.is_positive() {
      continue
    }

    let raw_upper = seg.chord.upper_voicing()
    let upper : Array[Int32] = if seg.chord_octave == 0 {
      raw_upper
    } else {
      let shifted : Array[Int32] = []
      for p in raw_upper {
        shifted.push((p + seg.chord_octave * 12).clamp(min=0, max=127))
      }
      shifted
    }
    let bass_vel_base = match seg.bass_vol {
      Some(bv) => bv.clamp(min=1, max=127)
      None => (seg.base_velocity * 78 / 100).clamp(min=24, max=112)
    }
    let chord_vel_base = match seg.chord_vol {
      Some(cv) => cv.clamp(min=1, max=127)
      None => (seg.base_velocity * 64 / 100).clamp(min=20, max=100)
    }

    let b_notes_target = if split_bass { bass_notes } else { chord_notes }
    let b_events_target = if split_bass { bass_events } else { chord_events }

    // Locate starting pattern cycle relative to `seg.cycle_anchor`
    let rel = seg.start_time - seg.cycle_anchor
    let cyc_rat = rel / cycle_len
    let mut cycle_idx = (cyc_rat.num / cyc_rat.den).to_int()
    if seg.cycle_anchor + Rat::from_int(cycle_idx) * cycle_len > seg.start_time {
      cycle_idx -= 1
    }

    // Check first grid step at or after `seg.start_time` for off-grid syncopated strike
    let mut first_grid : Rat? = None
    for c_try in cycle_idx..<=(cycle_idx + 2) {
      let c_base = seg.cycle_anchor + Rat::from_int(c_try) * cycle_len
      for st in steps {
        let st_onset = c_base + Rat::from_int(st.start_unit) * unit_dur
        if st_onset >= seg.start_time {
          first_grid = Some(st_onset)
          break
        }
      }
      if first_grid is Some(_) {
        break
      }
    }

    if first_grid is Some(fg) && seg.start_time < fg {
      let sync_end = if fg < seg_end { fg } else { seg_end }
      let sync_dur = (sync_end - seg.start_time) * Rat::from_ints(4, 5)
      if sync_dur.is_positive() {
        let bp = (seg.chord.bass_pitch(use_fifth=false) + seg.bass_octave * 12).clamp(
          min=0,
          max=127,
        )
        emit_note_from_rat(
          b_notes_target,
          b_events_target,
          seg.start_time,
          seg.start_time + sync_dur,
          whole_ticks,
          bass_ch,
          bp,
          bass_vel_base,
        )
        for up in upper {
          emit_note_from_rat(
            chord_notes,
            chord_events,
            seg.start_time,
            seg.start_time + sync_dur,
            whole_ticks,
            chord_ch,
            up,
            chord_vel_base,
          )
        }
      }
    }

    let mut is_first_pulse_of_chord = true
    let mut guard_cycles = 0
    while guard_cycles < 2048 {
      guard_cycles += 1
      let c_base = seg.cycle_anchor + Rat::from_int(cycle_idx) * cycle_len
      if c_base >= seg_end {
        break
      }
      for slot, st in steps {
        let onset = c_base + Rat::from_int(st.start_unit) * unit_dur
        if onset < seg.start_time {
          continue
        }
        if onset >= seg_end {
          break
        }
        let step_dur = Rat::from_int(st.units) * unit_dur
        let avail = seg_end - onset
        let bass_vel = if slot == 0 && seg.bass_vol is None {
          (bass_vel_base + 6).clamp(min=24, max=118)
        } else {
          bass_vel_base
        }
        let act = st.action
        match act {
          'z' | 'Z' => ()
          'f' | 'F' | 'A' | 'a' => {
            let use_fifth = (act == 'A' || act == 'a' || act == 'F') &&
              !is_first_pulse_of_chord
            let bp = (seg.chord.bass_pitch(use_fifth~) + seg.bass_octave * 12).clamp(
              min=0,
              max=127,
            )
            let extra_z = count_trailing_z_units(steps, slot)
            let bonus_units = if st.units == 1 && extra_z > 0 { 1 } else { 0 }
            let raw_span = unit_dur * Rat::from_int(st.units + bonus_units)
            let capped = if raw_span < avail { raw_span } else { avail }
            let gated = capped * Rat::from_ints(17, 20)
            emit_note_from_rat(
              b_notes_target,
              b_events_target,
              onset,
              onset + gated,
              whole_ticks,
              bass_ch,
              bp,
              bass_vel,
            )
          }
          'c' => {
            let capped = if step_dur < avail { step_dur } else { avail }
            let gated = capped * Rat::from_ints(7, 10)
            for up in upper {
              emit_note_from_rat(
                chord_notes,
                chord_events,
                onset,
                onset + gated,
                whole_ticks,
                chord_ch,
                up,
                chord_vel_base,
              )
            }
          }
          'b' => {
            let bp = (seg.chord.bass_pitch(use_fifth=false) +
            seg.bass_octave * 12).clamp(min=0, max=127)
            let capped = if step_dur < avail { step_dur } else { avail }
            let gated = capped * Rat::from_ints(4, 5)
            emit_note_from_rat(
              b_notes_target,
              b_events_target,
              onset,
              onset + gated,
              whole_ticks,
              bass_ch,
              bp,
              bass_vel,
            )
            for up in upper {
              emit_note_from_rat(
                chord_notes,
                chord_events,
                onset,
                onset + gated,
                whole_ticks,
                chord_ch,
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
                chord_notes,
                chord_events,
                onset,
                onset + gated,
                whole_ticks,
                chord_ch,
                up,
                chord_vel_base,
              )
            }
          'G' | 'H' | 'I' | 'J' =>
            if raw_upper.length() > 0 {
              let tone_idx = match act {
                'G' => 0
                'H' => 1
                'I' => 2
                _ => 3
              }
              let low_arp = (raw_upper[tone_idx % raw_upper.length()] -
              12 +
              seg.bass_octave * 12).clamp(min=0, max=127)
              let capped = if step_dur < avail { step_dur } else { avail }
              let gated = capped * Rat::from_ints(9, 10)
              emit_note_from_rat(
                b_notes_target,
                b_events_target,
                onset,
                onset + gated,
                whole_ticks,
                bass_ch,
                low_arp,
                bass_vel,
              )
            }
          _ => ()
        }
        is_first_pulse_of_chord = false
      }
      cycle_idx += 1
    }
  }

  let out : Array[MidiTrack] = []
  if chord_notes.length() > 0 {
    chord_notes.sort_by((a, b) => {
      if a.start_tick != b.start_tick {
        a.start_tick.compare(b.start_tick)
      } else {
        a.pitch.compare(b.pitch)
      }
    })
    out.push({
      name: "GChord Accompaniment",
      channel: Some(chord_ch),
      program: Some(cur_chord_prog),
      notes: chord_notes,
      lyrics: [],
      events: chord_events,
    })
  }
  if split_bass && bass_notes.length() > 0 {
    bass_notes.sort_by((a, b) => {
      if a.start_tick != b.start_tick {
        a.start_tick.compare(b.start_tick)
      } else {
        a.pitch.compare(b.pitch)
      }
    })
    out.push({
      name: "GChord Bass",
      channel: Some(bass_ch),
      program: Some(cur_bass_prog),
      notes: bass_notes,
      lyrics: [],
      events: bass_events,
    })
  }
  out
}
