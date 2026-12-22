///|
fn diatonic_neighbor_pitch(
  pitch : PitchSpec,
  delta_steps : Int32,
  key : KeySignature,
  bar_accidentals : Map[(DiatonicStep, Int32), Int32],
  transpose : Int32,
) -> Int32 {
  let steps : Array[DiatonicStep] = [C, D, E, F, G, A, B]
  let raw = pitch.step.index() + delta_steps
  let mut oct = pitch.octave
  let mut idx = raw
  while idx >= 7 {
    idx -= 7
    oct += 1
  }
  while idx < 0 {
    idx += 7
    oct -= 1
  }
  let neighbor_step = steps[idx]
  let alteration = match bar_accidentals.get((neighbor_step, oct)) {
    Some(mem) => mem
    None => key.alteration_for(neighbor_step)
  }
  compute_midi_pitch(neighbor_step, oct, alteration, transpose~)
}

///|
/// Compute the sounding duration ratio (`0 < gate <= 1`) for a note or chord
/// from active articulations, slur state, and `normal_gate_percent`.
pub fn compute_articulation_gate(
  articulations : ArrayView[Articulation],
  in_legato_slur~ : Bool,
  normal_gate_percent~ : Int32,
) -> Rat {
  let mut has_tenuto_or_fermata = false
  let mut has_staccatissimo = false
  let mut has_staccato = false
  for a in articulations {
    match a {
      Tenuto | Fermata => has_tenuto_or_fermata = true
      Staccatissimo => has_staccatissimo = true
      Staccato => has_staccato = true
      Accent => ()
    }
  }
  if has_tenuto_or_fermata {
    Rat::one()
  } else if has_staccatissimo {
    Rat::from_ints(1, 4)
  } else if has_staccato {
    if in_legato_slur {
      // Portato (mezzo-staccato) when staccato dots sit under a slur
      Rat::from_ints(18, 25)
    } else {
      Rat::from_ints(1, 2)
    }
  } else if in_legato_slur {
    Rat::one()
  } else {
    Rat::from_ints(normal_gate_percent.clamp(min=10, max=100), 100)
  }
}

///|
fn articulation_velocity_delta(
  articulations : ArrayView[Articulation],
) -> Int32 {
  for a in articulations {
    if a is Accent {
      return 18
    }
  }
  0
}

///|
fn has_fermata_mark(articulations : ArrayView[Articulation]) -> Bool {
  for a in articulations {
    if a is Fermata {
      return true
    }
  }
  false
}

///|
fn emit_ornamented_note(
  ornament : Ornament,
  main_pitch : Int32,
  upper_pitch : Int32,
  lower_pitch : Int32,
  onset : Rat,
  dur : Rat,
  tail_gate : Rat,
  channel : Int32,
  velocity : Int32,
  notes : Array[MidiNote],
  events : Array[MidiEvent],
  whole_ticks : Int32,
) -> Unit {
  let aux_vel = (velocity - 5).clamp(min=1, max=127)
  let seq : Array[(Int32, Rat, Int32)] = []

  match ornament {
    Trill | Arpeggio => {
      let step_dur = Rat::from_ints(1, 32)
      if dur >= step_dur * Rat::from_int(4) {
        let q = dur / step_dur
        let total_steps = (q.num / q.den).to_int().clamp(min=4, max=64)
        let raw_osc = total_steps - 1
        let osc = if raw_osc % 2 == 0 { raw_osc } else { raw_osc - 1 }
        let safe_osc = if osc < 2 { 2 } else { osc }
        for i in 0..<safe_osc {
          if i % 2 == 0 {
            seq.push((main_pitch, step_dur, velocity))
          } else {
            seq.push((upper_pitch, step_dur, aux_vel))
          }
        }
        let rem = dur - step_dur * Rat::from_int(safe_osc)
        seq.push((main_pitch, rem, velocity))
      } else {
        let sub = dur / Rat::from_int(3)
        let rem = dur - sub - sub
        seq.push((main_pitch, sub, velocity))
        seq.push((upper_pitch, sub, aux_vel))
        seq.push((main_pitch, rem, velocity))
      }
    }
    UpperMordent => {
      let d32 = Rat::from_ints(1, 32)
      let q4 = dur / Rat::from_int(4)
      let orn = if d32 < q4 { d32 } else { q4 }
      let rem = dur - orn - orn
      seq.push((main_pitch, orn, velocity))
      seq.push((upper_pitch, orn, aux_vel))
      seq.push((main_pitch, rem, velocity))
    }
    LowerMordent => {
      let d32 = Rat::from_ints(1, 32)
      let q4 = dur / Rat::from_int(4)
      let orn = if d32 < q4 { d32 } else { q4 }
      let rem = dur - orn - orn
      seq.push((main_pitch, orn, velocity))
      seq.push((lower_pitch, orn, aux_vel))
      seq.push((main_pitch, rem, velocity))
    }
    Turn => {
      let d24 = Rat::from_ints(1, 24)
      let q4 = dur / Rat::from_int(4)
      let orn = if d24 < q4 { d24 } else { q4 }
      let rem = dur - orn * Rat::from_int(3)
      seq.push((upper_pitch, orn, aux_vel))
      seq.push((main_pitch, orn, velocity))
      seq.push((lower_pitch, orn, aux_vel))
      seq.push((main_pitch, rem, velocity))
    }
    Roll =>
      if dur >= Rat::from_ints(3, 16) {
        // Authentic 5-note Celtic roll: main -> upper cut -> main -> lower tap -> main
        let p1 = dur / Rat::from_int(3)
        let p2 = dur / Rat::from_int(3)
        let p3 = dur - p1 - p2
        let d32 = Rat::from_ints(1, 32)
        let p2_third = p2 / Rat::from_int(3)
        let cut = if d32 < p2_third { d32 } else { p2_third }
        seq.push((main_pitch, p1, velocity))
        seq.push((upper_pitch, cut, aux_vel))
        seq.push((main_pitch, p2 - cut, velocity))
        seq.push((lower_pitch, cut, aux_vel))
        seq.push((main_pitch, p3 - cut, velocity))
      } else {
        let d32 = Rat::from_ints(1, 32)
        let q4 = dur / Rat::from_int(4)
        let orn = if d32 < q4 { d32 } else { q4 }
        let rem = dur - orn - orn
        seq.push((main_pitch, orn, velocity))
        seq.push((upper_pitch, orn, aux_vel))
        seq.push((main_pitch, rem, velocity))
      }
  }

  let mut cur = onset
  let last_idx = seq.length() - 1
  for idx, item in seq {
    let (p, sub_dur, vel) = item
    if !sub_dur.is_positive() {
      continue
    }
    let sound_dur = if idx == last_idx { sub_dur * tail_gate } else { sub_dur }
    emit_note_from_rat(
      notes,
      events,
      cur,
      cur + sound_dur,
      whole_ticks,
      channel,
      p,
      vel,
    )
    cur = cur + sub_dur
  }
}

///|
/// Compute the expressive MIDI velocity delta (`-8..+12`) for a note starting at
/// whole-note offset `bar_pos` inside a measure of `meter`.
pub fn compute_beat_stress_delta(bar_pos : Rat, meter : Meter) -> Int32 {
  if meter.is_free || meter.num <= 0 || meter.den <= 0 {
    return 0
  }
  let meas_len = meter.measure_length()
  if !meas_len.is_positive() {
    return 0
  }
  // Wrap `bar_pos` modulo `meas_len` in case a tune omits barlines
  let mut pos = bar_pos
  if pos >= meas_len {
    let q = pos / meas_len
    let bars = q.num / q.den
    pos = pos - Rat::new(bars * meas_len.num, meas_len.den)
  }
  if pos.is_zero() {
    return 12
  }
  // Convert `pos` into `meter.den` beat units
  let beats = pos * Rat::from_int(meter.den)
  let on_grid = beats.den == 1L
  if !on_grid {
    return -7
  }
  let pulse = beats.num.to_int()
  if meter.is_compound() {
    // Compound meters: 6/8, 9/8, 12/8
    if meter.num == 12 && pulse == 6 {
      7
    } else if pulse % 3 == 0 {
      5
    } else {
      -4
    }
  } else if meter.num == 4 {
    match pulse {
      2 => 6
      _ => -3
    }
  } else if meter.num == 3 {
    match pulse {
      1 => -4
      _ => -6
    }
  } else if meter.num == 2 {
    -4
  } else if (meter.num == 5 || meter.num == 7) && pulse == 3 {
    5
  } else {
    -3
  }
}

///|
/// Return `(velocities, duration_multipliers)` per equal subdivision of a measure
/// for Phil Taylor / Barfly's `%%MIDI stressmodel` (`1` = velocity only, `2` = velocity + swing duration).
/// The duration multipliers in every table sum to the exact segment count `N`,
/// guaranteeing zero cumulative barline drift.
fn barfly_stress_table(meter : Meter) -> (Array[Int32], Array[Rat])? {
  if meter.is_free || meter.num <= 0 || meter.den <= 0 {
    return None
  }
  if (meter.num == 4 && meter.den == 4) || (meter.num == 2 && meter.den == 2) {
    Some(
      (
        [110, 80, 95, 80, 102, 80, 95, 80],
        [
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
        ],
      ),
    )
  } else if meter.num == 2 && meter.den == 4 {
    Some(
      (
        [110, 80, 98, 80],
        [
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
        ],
      ),
    )
  } else if meter.num == 6 && meter.den == 8 {
    Some(
      (
        [112, 78, 88, 104, 78, 88],
        [
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::one(),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::one(),
        ],
      ),
    )
  } else if meter.num == 9 && meter.den == 8 {
    Some(
      (
        [112, 78, 88, 102, 78, 88, 100, 78, 88],
        [
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::one(),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::one(),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::one(),
        ],
      ),
    )
  } else if meter.num == 12 && meter.den == 8 {
    Some(
      (
        [112, 78, 88, 100, 78, 88, 106, 78, 88, 100, 78, 88],
        [
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::one(),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::one(),
          Rat::from_ints(23, 20),
          Rat::from_ints(17, 20),
          Rat::one(),
          Rat::from_ints(22, 20),
          Rat::from_ints(18, 20),
          Rat::one(),
        ],
      ),
    )
  } else if meter.num == 3 && (meter.den == 4 || meter.den == 2) {
    Some(
      (
        [110, 82, 92, 78, 88, 76],
        [
          Rat::from_ints(22, 20),
          Rat::one(),
          Rat::from_ints(19, 20),
          Rat::from_ints(19, 20),
          Rat::one(),
          Rat::one(),
        ],
      ),
    )
  } else {
    None
  }
}

///|
/// Monotonic piecewise-linear intra-measure time warp for `%%MIDI stressmodel 2`.
/// Maps unwarped offset `bar_pos` to warped offset inside the measure while fixing
/// `0 -> 0` and `meas_len -> meas_len`.
fn warp_bar_offset_stressmodel2(bar_pos : Rat, meter : Meter) -> Rat {
  guard barfly_stress_table(meter) is Some((_, weights)) else { return bar_pos }
  let meas_len = meter.measure_length()
  let n = weights.length()
  if !meas_len.is_positive() || n <= 0 {
    return bar_pos
  }
  let mut whole_bars = 0L
  let mut rem = bar_pos
  if rem >= meas_len {
    let q = rem / meas_len
    whole_bars = q.num / q.den
    rem = rem - Rat::new(whole_bars * meas_len.num, meas_len.den)
  } else if rem.num < 0L {
    return bar_pos
  }
  let seg_dur = meas_len / Rat::from_int(n)
  let seg_q = rem / seg_dur
  let seg_idx = (seg_q.num / seg_q.den).to_int().clamp(min=0, max=n - 1)
  let local_in_seg = rem - seg_dur * Rat::from_int(seg_idx)
  let mut warped = Rat::new(whole_bars * meas_len.num, meas_len.den)
  for k in 0..<seg_idx {
    warped = warped + seg_dur * weights[k]
  }
  warped + local_in_seg * weights[seg_idx]
}

///|
/// Compute the effective base+stress velocity under C `abc2midi` `beat`, `beatstring`,
/// `beataccents`/`nobeataccents`, `beatmod`, and `stressmodel`.
fn resolve_c_beat_velocity(
  base_vel : Int32,
  bar_pos : Rat,
  meter : Meter,
  unit_length : Rat,
  beat_accents : Bool,
  beat_mod : Int32,
  beat_cfg : (Int32, Int32, Int32, Int32)?,
  beat_string : String?,
  stress_model : Int32,
) -> Int32 {
  if !beat_accents {
    return (base_vel + beat_mod).clamp(min=1, max=127)
  }
  let meas_len = meter.measure_length()
  let mut pos = bar_pos
  if meas_len.is_positive() && pos >= meas_len {
    let q = pos / meas_len
    let bars = q.num / q.den
    pos = pos - Rat::new(bars * meas_len.num, meas_len.den)
  }

  if stress_model > 0 {
    if barfly_stress_table(meter) is Some((vels, _)) && meas_len.is_positive() {
      let n = vels.length()
      let seg_dur = meas_len / Rat::from_int(n)
      let seg_q = pos / seg_dur
      let on_grid = seg_q.den == 1L
      let idx = (seg_q.num / seg_q.den).to_int().clamp(min=0, max=n - 1)
      let raw_v = if on_grid { vels[idx] } else { vels[idx] - 8 }
      return (raw_v + beat_mod).clamp(min=1, max=127)
    }
  }

  if beat_string is Some(bstr) && bstr != "" && meas_len.is_positive() {
    let chars = string_to_chars(bstr)
    let n = chars.length()
    if n > 0 {
      let (va, vb, vc, _) = beat_cfg.unwrap_or((105, 95, 80, 1))
      let step_dur = meas_len / Rat::from_int(n)
      let q = pos / step_dur
      let raw_v = if q.den == 1L {
        let slot = (q.num.to_int() % n + n) % n
        match chars[slot] {
          'f' | 'F' => va
          'm' | 'M' => vb
          _ => vc
        }
      } else {
        vc
      }
      return (raw_v + beat_mod).clamp(min=1, max=127)
    }
  }

  if beat_cfg is Some((va, vb, vc, group_n)) {
    let raw_v = if pos.is_zero() {
      va
    } else {
      let beat_step = unit_length * Rat::from_int(group_n.clamp(min=1, max=32))
      if beat_step.is_positive() {
        let q = pos / beat_step
        if q.den == 1L {
          vb
        } else {
          vc
        }
      } else {
        vc
      }
    }
    return (raw_v + beat_mod).clamp(min=1, max=127)
  }

  (base_vel + compute_beat_stress_delta(bar_pos, meter) + beat_mod).clamp(
    min=1,
    max=127,
  )
}

///|
/// Detect an opening pickup / anacrusis bar (where the music before the first `BarLine`
/// is shorter than one full measure) and return the initial measure offset so the pickup
/// lands on the upbeat and the first barline lands cleanly on Beat 1.
fn initial_anacrusis_bar_pos(
  elements : ArrayView[VoiceElement],
  init_meter : Meter,
  init_unit : Rat,
) -> Rat {
  if init_meter.is_free {
    return Rat::zero()
  }
  let meas_len = init_meter.measure_length()
  let mut sum = Rat::zero()
  let mut saw_bar = false
  let mut tuplet_rem = 0
  let mut tuplet_fac = Rat::one()
  let mut next_broken : Rat? = None
  let mut consumed_idx = -1

  for idx, elem in elements {
    if idx == consumed_idx {
      continue
    }
    match elem {
      BarLine => {
        saw_bar = true
        break
      }
      Field(Meter(_)) | Field(UnitLength(_)) => return Rat::zero()
      Tuplet(spec) => {
        let p = if spec.p <= 0 { 3 } else { spec.p }
        let q = spec.q.unwrap_or(default_tuplet_q(p, init_meter))
        let r = spec.r.unwrap_or(p)
        tuplet_rem = if r <= 0 { p } else { r }
        tuplet_fac = Rat::from_ints(q, p)
      }
      Rest(duration~, multi_measure~) =>
        if multi_measure {
          sum = sum + duration * meas_len
        } else {
          let mut scale = init_unit
          if tuplet_rem > 0 {
            scale = scale * tuplet_fac
            tuplet_rem -= 1
          }
          if next_broken is Some(bf) {
            scale = scale * bf
            next_broken = None
          } else if peek_following_broken_rhythm(elements, idx + 1)
            is Some((b_idx, dir, dots)) {
            let (lf, rf) = broken_rhythm_factors(dir, dots)
            scale = scale * lf
            next_broken = Some(rf)
            consumed_idx = b_idx
          }
          sum = sum + duration * scale
        }
      Note(n) => {
        let mut scale = init_unit
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, idx + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed_idx = b_idx
        }
        sum = sum + n.duration * scale
      }
      Chord(c) => {
        let mut scale = init_unit * c.duration
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, idx + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed_idx = b_idx
        }
        sum = sum + c.notes[0].duration * scale
      }
      _ => ()
    }
  }

  if saw_bar && sum.is_positive() && sum < meas_len {
    meas_len - sum
  } else {
    Rat::zero()
  }
}
