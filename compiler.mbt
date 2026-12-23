///|
fn next_is_ending(
  elements : ArrayView[VoiceElement],
  after_idx : Int32,
) -> Int32? {
  let mut j = after_idx
  while j < elements.length() {
    match elements[j] {
      BarLine => j += 1
      Ending(_) => return Some(j)
      _ => return None
    }
  }
  None
}

///|
fn compute_section_max_passes(
  elements : ArrayView[VoiceElement],
  start : Int32,
) -> (Int32, Bool) {
  let mut max_ending = 0
  let mut saw_ending = false
  let mut max_verse_seen = 1
  let mut i = start
  while i < elements.length() {
    match elements[i] {
      RepeatStart => break
      VerseLyric(total_verses~, ..) => {
        if total_verses > max_verse_seen {
          max_verse_seen = total_verses
        }
        i += 1
      }
      Ending(nums) => {
        saw_ending = true
        for n in nums {
          if n > max_ending {
            max_ending = n
          }
        }
        i += 1
      }
      RepeatEnd =>
        match next_is_ending(elements, i + 1) {
          Some(ending_idx) => i = ending_idx
          None => {
            let base = if saw_ending && max_ending >= 2 {
              max_ending
            } else {
              2
            }
            let passes = if !saw_ending && max_verse_seen > base {
              max_verse_seen
            } else {
              base
            }
            return (passes, true)
          }
        }
      RepeatEndCount(k) =>
        match next_is_ending(elements, i + 1) {
          Some(ending_idx) => i = ending_idx
          None => {
            let base = if k >= 2 { k } else { 2 }
            let passes = if saw_ending && max_ending > base {
              max_ending
            } else {
              base
            }
            return (passes, true)
          }
        }
      _ => i += 1
    }
  }
  if saw_ending && max_ending >= 2 {
    (max_ending, true)
  } else {
    (1, false)
  }
}

///|
fn skip_current_ending(
  elements : ArrayView[VoiceElement],
  from : Int32,
) -> Int32 {
  let mut j = from + 1
  while j < elements.length() {
    match elements[j] {
      Ending(_) | RepeatStart => return j
      RepeatEnd | RepeatEndCount(_) =>
        match next_is_ending(elements, j + 1) {
          Some(ending_idx) => return ending_idx
          None => return j + 1
        }
      _ => j += 1
    }
  }
  elements.length()
}

///|
/// Expand repeat bars (`|:`, `:|`, `::`, `::|`), numbered endings (`|1`, `:|2`, `[1,3`),
/// and multi-verse `w:` lyrics inside repeated sections into a linear `VoiceElement` sequence.
pub fn expand_repeats(
  elements : ArrayView[VoiceElement],
) -> Array[VoiceElement] {
  let out : Array[VoiceElement] = []
  let mut section_start = 0
  let mut pass = 1
  let (init_max, init_rep) = compute_section_max_passes(elements, 0)
  let mut max_passes = init_max
  let mut has_repeat = init_rep
  let mut pc = 0
  let mut safety = 0
  let max_steps = (elements.length() + 1) * 32
  while pc < elements.length() && safety < max_steps {
    safety += 1
    match elements[pc] {
      RepeatStart => {
        section_start = pc + 1
        pass = 1
        let (mp, hr) = compute_section_max_passes(elements, section_start)
        max_passes = mp
        has_repeat = hr
        pc += 1
      }
      Ending(nums) =>
        if nums.contains(pass) {
          pc += 1
        } else {
          pc = skip_current_ending(elements, pc)
        }
      RepeatEnd | RepeatEndCount(_) =>
        if pass < max_passes {
          pass += 1
          out.push(BarLine)
          pc = section_start
        } else {
          match next_is_ending(elements, pc + 1) {
            Some(ending_idx) => pc = ending_idx
            None => {
              section_start = pc + 1
              pass = 1
              let (mp, hr) = compute_section_max_passes(elements, section_start)
              max_passes = mp
              has_repeat = hr
              pc += 1
            }
          }
        }
      VerseLyric(verse~, total_verses~, text~) => {
        if has_repeat {
          let target = if total_verses <= 1 {
            1
          } else if pass <= total_verses {
            pass
          } else {
            total_verses
          }
          if verse == target {
            out.push(LyricSyllable(text))
          }
        } else {
          out.push(VerseLyric(verse~, total_verses~, text~))
        }
        pc += 1
      }
      other => {
        out.push(other)
        pc += 1
      }
    }
  }
  out
}

///|
fn default_tuplet_q(p : Int32, meter : Meter) -> Int32 {
  match p {
    2 | 4 | 8 => 3
    3 | 6 => 2
    _ => if meter.is_compound() { 3 } else { 2 }
  }
}

///|
fn broken_rhythm_factors(dir : BrokenDir, dots : Int32) -> (Rat, Rat) {
  let clamped_dots = dots.clamp(min=1, max=4)
  let mut pow2 = 1
  for _ in 0..<clamped_dots {
    pow2 *= 2
  }
  let long_f = Rat::from_ints(2 * pow2 - 1, pow2)
  let short_f = Rat::from_ints(1, pow2)
  match dir {
    DottedLeft => (long_f, short_f)
    DottedRight => (short_f, long_f)
  }
}

///|
fn peek_following_broken_rhythm(
  elements : ArrayView[VoiceElement],
  after_idx : Int32,
) -> (Int32, BrokenDir, Int32)? {
  let mut j = after_idx
  while j < elements.length() {
    match elements[j] {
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
      | NavMarker(_) => j += 1
      BrokenRhythm(dir~, dots~) => return Some((j, dir, dots))
      _ => return None
    }
  }
  None
}

///|
fn count_immediate_slur_ends(
  elements : ArrayView[VoiceElement],
  after_idx : Int32,
) -> Int32 {
  let mut count = 0
  let mut j = after_idx
  while j < elements.length() {
    match elements[j] {
      SlurEnd => {
        count += 1
        j += 1
      }
      _ => break
    }
  }
  count
}

///|
fn apply_gated_end(onset : Rat, dur : Rat, gate : Rat) -> Rat {
  if !dur.is_positive() || gate >= Rat::one() {
    return onset + dur
  }
  if gate <= Rat::from_ints(3, 4) {
    onset + dur * gate
  } else {
    let raw_gap = dur * (Rat::one() - gate)
    let max_gap = Rat::from_ints(1, 32)
    let gap = if raw_gap < max_gap { raw_gap } else { max_gap }
    onset + (dur - gap)
  }
}

///|
fn meter_to_midi_time_sig(meter : Meter) -> (Int32, Int32, Int32) {
  let mut den_pow2 = 0
  let mut d = meter.den
  while d > 1 && d % 2 == 0 {
    den_pow2 += 1
    d /= 2
  }
  let clocks_per_click = if meter.is_compound() { 36 } else { 24 }
  (
    meter.num.clamp(min=1, max=255),
    den_pow2.clamp(min=0, max=8),
    clocks_per_click,
  )
}

///|
priv struct VoiceChannelSlot {
  mut channel : Int32
  mut active_bend : Int32
  mut busy_until_tick : Int32
  mut rpn_emitted : Bool
}

///|
priv struct VoiceChannelPool {
  slots : Array[VoiceChannelSlot]
  mut current_program : Int32
  mut pedal_down : Bool
  mut last_cc11 : Int32
}

///|
fn emit_rpn_bend_sensitivity(
  events : Array[MidiEvent],
  channel : Int32,
) -> Unit {
  // Standard MIDI RPN 00 00 (Pitch Bend Sensitivity) = ±2 semitones, 0 cents
  events.push({
    tick: 0,
    kind: ControlChange(channel~, controller=101, value=0),
  })
  events.push({
    tick: 0,
    kind: ControlChange(channel~, controller=100, value=0),
  })
  events.push({ tick: 0, kind: ControlChange(channel~, controller=6, value=2), })
  events.push({
    tick: 0,
    kind: ControlChange(channel~, controller=38, value=0),
  })
  events.push({
    tick: 0,
    kind: ControlChange(channel~, controller=101, value=127),
  })
  events.push({
    tick: 0,
    kind: ControlChange(channel~, controller=100, value=127),
  })
}

///|
priv struct PendingTie {
  mut overlay_layer : Int32
  step : DiatonicStep
  octave : Int32
  midi_pitch : Int32
  pitch_bend : Int32
  start_time : Rat
  mut end_time : Rat
  mut tail_gate : Rat
  channel : Int32
  velocity : Int32
  mut touched : Bool
}

///|
fn VoiceChannelPool::new(
  primary_channel : Int32,
  init_program : Int32,
) -> VoiceChannelPool {
  {
    slots: [
      {
        channel: primary_channel,
        active_bend: 8192,
        busy_until_tick: 0,
        rpn_emitted: false,
      },
    ],
    current_program: init_program,
    pedal_down: false,
    last_cc11: -1,
  }
}

///|
fn VoiceChannelPool::primary_channel(self : VoiceChannelPool) -> Int32 {
  self.slots[0].channel
}

///|
fn VoiceChannelPool::broadcast_cc(
  self : VoiceChannelPool,
  events : Array[MidiEvent],
  tick : Int32,
  controller : Int32,
  value : Int32,
) -> Unit {
  for slot in self.slots {
    events.push({
      tick,
      kind: ControlChange(channel=slot.channel, controller~, value~),
    })
  }
}

///|
fn VoiceChannelPool::broadcast_program(
  self : VoiceChannelPool,
  events : Array[MidiEvent],
  tick : Int32,
  program : Int32,
) -> Unit {
  self.current_program = program
  for slot in self.slots {
    events.push({ tick, kind: ProgramChange(channel=slot.channel, program~), })
  }
}

///|
fn VoiceChannelPool::extend_channel_busy(
  self : VoiceChannelPool,
  channel : Int32,
  end_tick : Int32,
) -> Unit {
  for slot in self.slots {
    if slot.channel == channel && end_tick > slot.busy_until_tick {
      slot.busy_until_tick = end_tick
    }
  }
}

///|
fn VoiceChannelPool::reset_all_bends(
  self : VoiceChannelPool,
  events : Array[MidiEvent],
  end_tick : Int32,
) -> Unit {
  for slot in self.slots {
    if slot.active_bend != 8192 {
      events.push({
        tick: end_tick,
        kind: PitchBend(channel=slot.channel, value=8192),
      })
      slot.active_bend = 8192
    }
  }
}

///|
fn VoiceChannelPool::acquire_for_bend(
  self : VoiceChannelPool,
  target_bend : Int32,
  start_tick : Int32,
  end_tick : Int32,
  is_percussion : Bool,
  pending_ties : ArrayView[PendingTie],
  events : Array[MidiEvent],
  used_channels : Map[Int32, Bool],
  channel_cursor : Ref[Int32],
) -> Int32 {
  if is_percussion {
    return self.slots[0].channel
  }
  // Pass 1: reuse a slot already tuned to `target_bend` with no conflicting open tie
  for slot in self.slots {
    let mut conflict = false
    for tie in pending_ties {
      if tie.channel == slot.channel && tie.pitch_bend != target_bend {
        conflict = true
        break
      }
    }
    if !conflict && slot.active_bend == target_bend {
      if target_bend != 8192 && !slot.rpn_emitted {
        emit_rpn_bend_sensitivity(events, slot.channel)
        slot.rpn_emitted = true
      }
      if end_tick > slot.busy_until_tick {
        slot.busy_until_tick = end_tick
      }
      return slot.channel
    }
  }
  // Pass 2: retune an idle existing slot whose previous notes have finished sounding
  for slot in self.slots {
    let mut conflict = false
    for tie in pending_ties {
      if tie.channel == slot.channel && tie.pitch_bend != target_bend {
        conflict = true
        break
      }
    }
    if !conflict && slot.busy_until_tick <= start_tick {
      if target_bend != 8192 && !slot.rpn_emitted {
        emit_rpn_bend_sensitivity(events, slot.channel)
        slot.rpn_emitted = true
      }
      if slot.active_bend != target_bend {
        events.push({
          tick: start_tick,
          kind: PitchBend(channel=slot.channel, value=target_bend),
        })
        slot.active_bend = target_bend
      }
      slot.busy_until_tick = end_tick
      return slot.channel
    }
  }
  // Pass 3: simultaneous polyphonic bend conflict -> allocate an auxiliary chord channel
  let aux_ch = allocate_melodic_channel(used_channels, channel_cursor)
  events.push({
    tick: 0,
    kind: ProgramChange(channel=aux_ch, program=self.current_program),
  })
  let mut rpn_done = false
  if target_bend != 8192 {
    emit_rpn_bend_sensitivity(events, aux_ch)
    rpn_done = true
  }
  if self.pedal_down {
    events.push({
      tick: start_tick,
      kind: ControlChange(channel=aux_ch, controller=64, value=127),
    })
  }
  if self.last_cc11 != -1 {
    events.push({
      tick: start_tick,
      kind: ControlChange(channel=aux_ch, controller=11, value=self.last_cc11),
    })
  }
  if target_bend != 8192 {
    events.push({
      tick: start_tick,
      kind: PitchBend(channel=aux_ch, value=target_bend),
    })
  }
  self.slots.push({
    channel: aux_ch,
    active_bend: target_bend,
    busy_until_tick: end_tick,
    rpn_emitted: rpn_done,
  })
  aux_ch
}

///|
fn emit_note_from_rat(
  notes : Array[MidiNote],
  events : Array[MidiEvent],
  start_time : Rat,
  end_time : Rat,
  whole_ticks : Int32,
  channel : Int32,
  pitch : Int32,
  velocity : Int32,
) -> Unit {
  let start_tick = start_time.to_ticks(whole_ticks)
  let end_tick_raw = end_time.to_ticks(whole_ticks)
  let end_tick = if end_tick_raw <= start_tick {
    start_tick + 1
  } else {
    end_tick_raw
  }
  let duration_ticks = end_tick - start_tick
  notes.push({ start_tick, duration_ticks, channel, pitch, velocity, })
  events.push({ tick: start_tick, kind: NoteOn(channel~, pitch~, velocity~), })
  events.push({ tick: end_tick, kind: NoteOff(channel~, pitch~, velocity=64), })
}

///|
fn flush_expired_ties(
  ties : Array[PendingTie],
  notes : Array[MidiNote],
  events : Array[MidiEvent],
  current_onset : Rat,
  whole_ticks : Int32,
  active_layer : Int32?,
  flush_all~ : Bool,
) -> Unit {
  let kept : Array[PendingTie] = []
  for tie in ties {
    let should_flush = if flush_all {
      true
    } else {
      match active_layer {
        Some(layer) =>
          tie.overlay_layer == layer &&
          !tie.touched &&
          tie.end_time <= current_onset
        None => tie.end_time < current_onset
      }
    }
    if should_flush {
      let total_dur = tie.end_time - tie.start_time
      let sound_end = apply_gated_end(tie.start_time, total_dur, tie.tail_gate)
      emit_note_from_rat(
        notes,
        events,
        tie.start_time,
        sound_end,
        whole_ticks,
        tie.channel,
        tie.midi_pitch,
        tie.velocity,
      )
    } else {
      if active_layer == Some(tie.overlay_layer) {
        tie.touched = false
      }
      kept.push(tie)
    }
  }
  ties.clear()
  for tie in kept {
    ties.push(tie)
  }
}

///|
fn drum_map_key(pitch : PitchSpec) -> (DiatonicStep, Int32, Int64, Int64) {
  let r = match pitch.accidental {
    Some(a) => a.semitone_rat()
    None => Rat::zero()
  }
  (pitch.step, pitch.octave, r.num, r.den)
}

///|
/// Resolve a written `PitchSpec` in the current measure into `(midi_pitch, pitch_bend_14bit)`.
fn resolve_pitch_and_bend_in_bar(
  pitch : PitchSpec,
  key : KeySignature,
  bar_accidentals : Map[(DiatonicStep, Int32), Int32],
  bar_micro_alts : Map[(DiatonicStep, Int32), Rat],
  transpose : Int32,
  middle_c_pitch : Int32,
  temp_oct_cents : Double,
  temp_fifth_cents : Double,
  tuning_semitones : Double,
  manual_bend_offset : Int32,
  percussion : Bool,
  drum_map : Map[(DiatonicStep, Int32, Int64, Int64), Int32],
) -> (Int32, Int32) {
  if percussion {
    if drum_map.get(drum_map_key(pitch)) is Some(mapped) {
      return (mapped, 8192)
    }
    if pitch.accidental is None &&
      drum_map.get((pitch.step, pitch.octave, 0L, 1L)) is Some(mapped0) {
      return (mapped0, 8192)
    }
    return (
      default_percussion_midi_pitch(pitch.step, pitch.octave, pitch.accidental),
      8192,
    )
  }

  let alt_rat = match pitch.accidental {
    Some(acc) => {
      let s = acc.semitones()
      let r = acc.semitone_rat()
      bar_accidentals[(pitch.step, pitch.octave)] = s
      bar_micro_alts[(pitch.step, pitch.octave)] = r
      r
    }
    None =>
      if !bar_micro_alts.is_empty() &&
        bar_micro_alts.get((pitch.step, pitch.octave)) is Some(mem_r) {
        mem_r
      } else {
        key.micro_alteration_for(pitch.step)
      }
  }
  let (midi_p, auto_bend) = resolve_tempered_midi_and_bend(
    pitch.step,
    pitch.octave,
    alt_rat,
    transpose~,
    middle_c_pitch~,
    octave_cents=temp_oct_cents,
    fifth_cents=temp_fifth_cents,
    tuning_semitones~,
  )
  let bend = (auto_bend + manual_bend_offset).clamp(min=0, max=16383)
  (midi_p, bend)
}

///|
fn schedule_or_tie_note(
  spec : NoteSpec,
  overlay_layer : Int32,
  onset : Rat,
  dur : Rat,
  tail_gate : Rat,
  ornament : Ornament?,
  expand_ornaments : Bool,
  key : KeySignature,
  bar_accidentals : Map[(DiatonicStep, Int32), Int32],
  bar_micro_alts : Map[(DiatonicStep, Int32), Rat],
  transpose : Int32,
  middle_c_pitch : Int32,
  temp_oct_cents : Double,
  temp_fifth_cents : Double,
  tuning_semitones : Double,
  manual_bend_offset : Int32,
  percussion : Bool,
  drum_map : Map[(DiatonicStep, Int32, Int64, Int64), Int32],
  pool : VoiceChannelPool,
  used_channels : Map[Int32, Bool],
  channel_cursor : Ref[Int32],
  velocity : Int32,
  is_tied_out : Bool,
  pending_ties : Array[PendingTie],
  notes : Array[MidiNote],
  events : Array[MidiEvent],
  whole_ticks : Int32,
) -> Unit {
  let mut matched_idx : Int32? = None
  let explicit_resolved : (Int32, Int32)? = match spec.pitch.accidental {
    Some(_) =>
      Some(
        resolve_pitch_and_bend_in_bar(
          spec.pitch,
          key,
          bar_accidentals,
          bar_micro_alts,
          transpose,
          middle_c_pitch,
          temp_oct_cents,
          temp_fifth_cents,
          tuning_semitones,
          manual_bend_offset,
          percussion,
          drum_map,
        ),
      )
    None => None
  }
  // Pass 1: prefer matching a pending tie in the same `&` overlay layer.
  for idx, tie in pending_ties {
    if !tie.touched &&
      tie.overlay_layer == overlay_layer &&
      tie.end_time == onset {
      match explicit_resolved {
        Some((ep, eb)) =>
          if tie.midi_pitch == ep && tie.pitch_bend == eb {
            matched_idx = Some(idx)
            break
          }
        None =>
          if tie.step == spec.pitch.step && tie.octave == spec.pitch.octave {
            matched_idx = Some(idx)
            break
          }
      }
    }
  }
  // Pass 2: allow cross-bar ties from an `&` overlay layer to resolve in another layer
  // at the exact barline onset (e.g. `| G4 & D4- | D4 |`).
  if matched_idx is None {
    for idx, tie in pending_ties {
      if !tie.touched && tie.end_time == onset {
        match explicit_resolved {
          Some((ep, eb)) =>
            if tie.midi_pitch == ep && tie.pitch_bend == eb {
              matched_idx = Some(idx)
              break
            }
          None =>
            if tie.step == spec.pitch.step && tie.octave == spec.pitch.octave {
              matched_idx = Some(idx)
              break
            }
        }
      }
    }
  }

  let note_end = onset + dur
  match matched_idx {
    Some(idx) => {
      let tie = pending_ties[idx]
      tie.overlay_layer = overlay_layer
      tie.end_time = note_end
      tie.tail_gate = tail_gate
      pool.extend_channel_busy(tie.channel, note_end.to_ticks(whole_ticks))
      if is_tied_out {
        tie.touched = true
      } else {
        let total_dur = tie.end_time - tie.start_time
        let sound_end = apply_gated_end(
          tie.start_time,
          total_dur,
          tie.tail_gate,
        )
        emit_note_from_rat(
          notes,
          events,
          tie.start_time,
          sound_end,
          whole_ticks,
          tie.channel,
          tie.midi_pitch,
          tie.velocity,
        )
        ignore(pending_ties.remove(idx))
      }
    }
    None => {
      let (midi_pitch, bend) = match explicit_resolved {
        Some(res) => res
        None =>
          resolve_pitch_and_bend_in_bar(
            spec.pitch,
            key,
            bar_accidentals,
            bar_micro_alts,
            transpose,
            middle_c_pitch,
            temp_oct_cents,
            temp_fifth_cents,
            tuning_semitones,
            manual_bend_offset,
            percussion,
            drum_map,
          )
      }
      let start_tick = onset.to_ticks(whole_ticks)
      let sound_end = apply_gated_end(onset, dur, tail_gate)
      let end_tick_est = if is_tied_out {
        note_end.to_ticks(whole_ticks)
      } else {
        let raw_et = sound_end.to_ticks(whole_ticks)
        if raw_et <= start_tick {
          start_tick + 1
        } else {
          raw_et
        }
      }
      let note_ch = pool.acquire_for_bend(
        bend, start_tick, end_tick_est, percussion, pending_ties, events, used_channels,
        channel_cursor,
      )
      let c_shift = middle_c_pitch - 60
      if !percussion &&
        expand_ornaments &&
        ornament is Some(orn) &&
        !(orn is Arpeggio) &&
        !is_tied_out {
        let upper_pitch = diatonic_neighbor_pitch(
          spec.pitch,
          1,
          key,
          bar_accidentals,
          transpose + c_shift,
        )
        let lower_pitch = diatonic_neighbor_pitch(
          spec.pitch,
          -1,
          key,
          bar_accidentals,
          transpose + c_shift,
        )
        emit_ornamented_note(
          orn, midi_pitch, upper_pitch, lower_pitch, onset, dur, tail_gate, note_ch,
          velocity, notes, events, whole_ticks,
        )
      } else if is_tied_out {
        pending_ties.push({
          overlay_layer,
          step: spec.pitch.step,
          octave: spec.pitch.octave,
          midi_pitch,
          pitch_bend: bend,
          start_time: onset,
          end_time: note_end,
          tail_gate,
          channel: note_ch,
          velocity,
          touched: true,
        })
      } else {
        emit_note_from_rat(
          notes, events, onset, sound_end, whole_ticks, note_ch, midi_pitch, velocity,
        )
      }
    }
  }
}

///|
priv struct HairpinSpan {
  start_time : Rat
  end_time : Rat
  start_vel : Int32
  end_vel : Int32
}

///|
fn scan_hairpin_span(
  elements : ArrayView[VoiceElement],
  from_idx : Int32,
  start_time : Rat,
  start_vel : Int32,
  is_cresc : Bool,
  init_meter : Meter,
  init_unit : Rat,
) -> HairpinSpan {
  let mut dur_sum = Rat::zero()
  let mut meter = init_meter
  let mut unit_length = init_unit
  let mut tuplet_rem = 0
  let mut tuplet_fac = Rat::one()
  let mut next_broken : Rat? = None
  let mut consumed = -1
  let default_end = if is_cresc {
    (start_vel + 24).clamp(min=1, max=127)
  } else {
    (start_vel - 24).clamp(min=16, max=127)
  }
  let mut end_vel = default_end
  let mut j = from_idx
  while j < elements.length() {
    if j == consumed {
      j += 1
      continue
    }
    match elements[j] {
      Hairpin(CrescendoEnd | DiminuendoEnd) => {
        // Check if an explicit dynamic immediately follows the hairpin close
        let mut k = j + 1
        while k < elements.length() {
          match elements[k] {
            Dynamic(v) => {
              end_vel = v.clamp(min=1, max=127)
              break
            }
            BarLine | SlurStart | SlurEnd | Annotation(_) => k += 1
            _ => break
          }
        }
        break
      }
      Dynamic(v) => {
        end_vel = v.clamp(min=1, max=127)
        break
      }
      Field(Meter(m)) => meter = m
      Field(UnitLength(l)) => unit_length = l
      Tuplet(spec) => {
        let p = if spec.p <= 0 { 3 } else { spec.p }
        let q = spec.q.unwrap_or(default_tuplet_q(p, meter))
        let r = spec.r.unwrap_or(p)
        tuplet_rem = if r <= 0 { p } else { r }
        tuplet_fac = Rat::from_ints(q, p)
      }
      Rest(duration~, multi_measure~) => {
        let d = if multi_measure {
          duration * meter.measure_length()
        } else {
          let mut scale = unit_length
          if tuplet_rem > 0 {
            scale = scale * tuplet_fac
            tuplet_rem -= 1
          }
          if next_broken is Some(bf) {
            scale = scale * bf
            next_broken = None
          } else if peek_following_broken_rhythm(elements, j + 1)
            is Some((b_idx, dir, dots)) {
            let (lf, rf) = broken_rhythm_factors(dir, dots)
            scale = scale * lf
            next_broken = Some(rf)
            consumed = b_idx
          }
          duration * scale
        }
        dur_sum = dur_sum + d
      }
      Note(n) => {
        let mut scale = unit_length
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, j + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed = b_idx
        }
        dur_sum = dur_sum + n.duration * scale
      }
      Chord(c) => {
        let mut scale = unit_length * c.duration
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, j + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed = b_idx
        }
        dur_sum = dur_sum + c.notes[0].duration * scale
      }
      _ => ()
    }
    j += 1
  }
  let safe_dur = if dur_sum.is_positive() {
    dur_sum
  } else {
    Rat::from_ints(1, 2)
  }
  { start_time, end_time: start_time + safe_dur, start_vel, end_vel, }
}

///|
fn interpolate_hairpin_velocity(span : HairpinSpan, now : Rat) -> Int32 {
  if now <= span.start_time {
    return span.start_vel
  }
  if now >= span.end_time {
    return span.end_vel
  }
  let elapsed = now - span.start_time
  let total = span.end_time - span.start_time
  let frac = elapsed / total
  let delta = (span.end_vel - span.start_vel).to_int64()
  let interp = span.start_vel.to_int64() + delta * frac.num / frac.den
  interp.to_int().clamp(min=1, max=127)
}

///|
priv struct TempoRampSpan {
  start_time : Rat
  end_time : Rat
  start_us : Int32
  end_us : Int32
}

///|
fn scan_tempo_ramp_span(
  elements : ArrayView[VoiceElement],
  from_idx : Int32,
  start_time : Rat,
  start_us : Int32,
  is_rit : Bool,
  init_meter : Meter,
  init_unit : Rat,
) -> TempoRampSpan {
  let mut dur_sum = Rat::zero()
  let mut meter = init_meter
  let mut unit_length = init_unit
  let mut tuplet_rem = 0
  let mut tuplet_fac = Rat::one()
  let mut next_broken : Rat? = None
  let mut consumed = -1
  let default_end_us = if is_rit {
    (start_us * 138 / 100).clamp(min=1, max=0xFF_FFFF)
  } else {
    (start_us * 74 / 100).clamp(min=1, max=0xFF_FFFF)
  }
  let mut end_us = default_end_us
  let mut j = from_idx
  while j < elements.length() {
    if j == consumed {
      j += 1
      continue
    }
    match elements[j] {
      Field(Tempo(target_q)) => {
        end_us = target_q.microseconds_per_quarter()
        break
      }
      TempoChange(_) => break
      Field(Meter(m)) => meter = m
      Field(UnitLength(l)) => unit_length = l
      Tuplet(spec) => {
        let p = if spec.p <= 0 { 3 } else { spec.p }
        let q = spec.q.unwrap_or(default_tuplet_q(p, meter))
        let r = spec.r.unwrap_or(p)
        tuplet_rem = if r <= 0 { p } else { r }
        tuplet_fac = Rat::from_ints(q, p)
      }
      Rest(duration~, multi_measure~) => {
        let d = if multi_measure {
          duration * meter.measure_length()
        } else {
          let mut scale = unit_length
          if tuplet_rem > 0 {
            scale = scale * tuplet_fac
            tuplet_rem -= 1
          }
          if next_broken is Some(bf) {
            scale = scale * bf
            next_broken = None
          } else if peek_following_broken_rhythm(elements, j + 1)
            is Some((b_idx, dir, dots)) {
            let (lf, rf) = broken_rhythm_factors(dir, dots)
            scale = scale * lf
            next_broken = Some(rf)
            consumed = b_idx
          }
          duration * scale
        }
        dur_sum = dur_sum + d
      }
      Note(n) => {
        let mut scale = unit_length
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, j + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed = b_idx
        }
        dur_sum = dur_sum + n.duration * scale
      }
      Chord(c) => {
        let mut scale = unit_length * c.duration
        if tuplet_rem > 0 {
          scale = scale * tuplet_fac
          tuplet_rem -= 1
        }
        if next_broken is Some(bf) {
          scale = scale * bf
          next_broken = None
        } else if peek_following_broken_rhythm(elements, j + 1)
          is Some((b_idx, dir, dots)) {
          let (lf, rf) = broken_rhythm_factors(dir, dots)
          scale = scale * lf
          next_broken = Some(rf)
          consumed = b_idx
        }
        dur_sum = dur_sum + c.notes[0].duration * scale
      }
      _ => ()
    }
    j += 1
  }
  let safe_dur = if dur_sum.is_positive() {
    dur_sum
  } else {
    Rat::from_ints(1, 2)
  }
  { start_time, end_time: start_time + safe_dur, start_us, end_us, }
}

///|
fn interpolate_tempo_us(span : TempoRampSpan, now : Rat) -> Int32 {
  if now <= span.start_time {
    return span.start_us
  }
  if now >= span.end_time {
    return span.end_us
  }
  let elapsed = now - span.start_time
  let total = span.end_time - span.start_time
  let frac = elapsed / total
  let delta = (span.end_us - span.start_us).to_int64()
  let interp = span.start_us.to_int64() + delta * frac.num / frac.den
  interp.to_int().clamp(min=1, max=0xFF_FFFF)
}

///|
fn push_conductor_event_dedup(
  conductor_events : Array[MidiEvent],
  tick : Int32,
  kind : MidiEventKind,
) -> Unit {
  for ev in conductor_events {
    if ev.tick == tick && ev.kind == kind {
      return
    }
  }
  conductor_events.push({ tick, kind, })
}

///|
fn allocate_melodic_channel(
  used : Map[Int32, Bool],
  cursor : Ref[Int32],
) -> Int32 {
  let pool : Array[Int32] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15]
  for _ in 0..<pool.length() {
    let ch = pool[cursor.val % pool.length()]
    cursor.val += 1
    if !used.contains(ch) {
      used[ch] = true
      return ch
    }
  }
  let fallback = pool[cursor.val % pool.length()]
  cursor.val += 1
  fallback
}

///|
/// Compile a parsed `AbcTune` into an in-memory Standard MIDI File (`MidiFile`, Format 1)
/// with Track 0 acting as the tempo/meter/key conductor track, one track per ABC voice,
/// and an optional synthesized `GChord Accompaniment` track when chord symbols are present.
pub fn compile_tune_to_midi(
  tune : AbcTune,
  ticks_per_quarter~ : Int32 = 480,
  default_program~ : Int32 = 0,
  default_velocity~ : Int32 = 80,
  global_transpose~ : Int32 = 0,
  gchord~ : Bool = true,
  gchord_program~ : Int32 = 0,
  beat_stress~ : Bool = true,
  normal_gate_percent~ : Int32 = 92,
  tuning_hz~ : Double = 440.0,
) -> MidiFile raise AbcError {
  if ticks_per_quarter <= 0 || ticks_per_quarter > 32767 {
    raise CompileError(
      message="ticks_per_quarter must be in 1..32767, got \{ticks_per_quarter}",
    )
  }
  let tuning_semitones = if tuning_hz > 20.0 &&
    (tuning_hz - 440.0).abs() > 1.0e-6 {
    12.0 * @math.ln(tuning_hz / 440.0) / @math.ln(2.0)
  } else {
    0.0
  }
  let tuning_semi_round = tuning_semitones.round().to_int()
  let tuning_bend_rem = tuning_semitones - tuning_semi_round.to_double()
  let tuning_acc_bend = (8192.0 + tuning_bend_rem * 4096.0)
    .round()
    .to_int()
    .clamp(min=0, max=16383)
  let whole_ticks = ticks_per_quarter * 4
  let conductor_events : Array[MidiEvent] = []
  conductor_events.push({ tick: 0, kind: TrackName(tune.title()), })
  if tune.composer is Some(comp) && comp != "" {
    conductor_events.push({ tick: 0, kind: Text("Composer: \{comp}"), })
  }
  for w_line in tune.words {
    if w_line != "" {
      conductor_events.push({ tick: 0, kind: Text("Words: \{w_line}"), })
    }
  }
  conductor_events.push({
    tick: 0,
    kind: Tempo(tune.tempo.microseconds_per_quarter()),
  })
  let (init_num, init_den_pow2, init_clocks) = meter_to_midi_time_sig(
    tune.meter,
  )
  conductor_events.push({
    tick: 0,
    kind: TimeSignature(
      num=init_num,
      den_pow2=init_den_pow2,
      clocks_per_click=init_clocks,
    ),
  })
  if !tune.key.is_none {
    conductor_events.push({
      tick: 0,
      kind: KeySignature(
        fifths=tune.key.midi_fifths(),
        is_minor=tune.key.mode.is_minor_like(),
      ),
    })
  }

  let used_channels : Map[Int32, Bool] = Map([])
  for v in tune.voices {
    if v.def.channel is Some(ch) {
      used_channels[ch] = true
    } else if v.def.percussion {
      used_channels[9] = true
    }
  }
  let channel_cursor = Ref(0)

  let voice_tracks : Array[MidiTrack] = []
  let clamped_default_prog = default_program.clamp(min=0, max=127)
  let clamped_default_vel = default_velocity.clamp(min=1, max=127)
  let clamped_gchord_prog = gchord_program.clamp(min=0, max=127)

  let custom_chords : Map[String, Array[Int32]] = Map([])
  let drum_map : Map[(DiatonicStep, Int32, Int64, Int64), Int32] = Map([])
  let mut pending_gchord_tracks : Array[MidiTrack] = []
  let mut pending_drum_track : MidiTrack? = None
  let mut pending_drone_track : MidiTrack? = None

  for v_idx, voice in tune.voices {
    let is_primary_voice = v_idx == 0
    let mut is_percussion = voice.def.percussion || tune.key_percussion
    let mut channel = match voice.def.channel {
      Some(ch) => ch.clamp(min=0, max=15)
      None =>
        if is_percussion {
          9
        } else {
          allocate_melodic_channel(used_channels, channel_cursor)
        }
    }
    if channel == 9 {
      is_percussion = true
    }
    let init_program = voice.def.program
      .unwrap_or(clamped_default_prog)
      .clamp(min=0, max=127)
    let mut current_program = init_program
    let mut velocity = voice.def.velocity
      .unwrap_or(clamped_default_vel)
      .clamp(min=1, max=127)
    let mut key = tune.key
    let mut meter = tune.meter
    let mut unit_length = tune.unit_length
    let mut active_tempo = tune.tempo
    let mut active_transpose = tune.key_transpose + voice.def.transpose
    let mut active_middle_c = 60
    let mut gate_percent = normal_gate_percent.clamp(min=10, max=100)
    let mut temp_oct_cents = 1200.0
    let mut temp_fifth_cents = 700.0
    let mut manual_bend_offset = 0

    let mut beat_accents_on = beat_stress
    let mut beat_mod_accum = 0
    let mut beat_cfg : (Int32, Int32, Int32, Int32)? = None
    let mut beat_string : String? = None
    let mut stress_model = 0
    let mut grace_divider = 4
    let mut grace_fraction : Rat? = None
    let mut fermata_fixed = false
    let mut expand_ornaments = true

    let mut gchord_enabled = gchord && !is_percussion
    let mut gchord_pattern_override : String? = None
    let mut gchord_bars = 1
    let mut cur_gchord_prog = clamped_gchord_prog
    let mut cur_gchord_octave = 0
    let mut cur_bass_prog : Int32? = None
    let mut cur_bass_octave = 0
    let mut cur_bass_vol : Int32? = None
    let mut cur_chord_vol : Int32? = None
    let gchord_segments : Array[GChordSegment] = []
    let gchord_controls : Array[GChordControlEvent] = []

    let mut drum_enabled = false
    let mut drum_pattern = ""
    let mut drum_pitches : Array[Int32] = []
    let mut drum_vels : Array[Int32] = []
    let mut drum_bars = 1
    let drum_segments : Array[DrumSegment] = []

    let mut drone_enabled = false
    let mut drone_prog = 70
    let mut drone_p1 = 45
    let mut drone_p2 = 33
    let mut drone_v1 = 80
    let mut drone_v2 = 80
    let drone_segments : Array[DroneSegment] = []

    let track_label = match voice.def.name {
      Some(nm) if nm != "" => nm
      _ =>
        if is_percussion {
          "Percussion \{voice.def.id}"
        } else {
          "Voice \{voice.def.id}"
        }
    }
    let events : Array[MidiEvent] = []
    let notes : Array[MidiNote] = []
    let lyrics : Array[MidiLyric] = []
    events.push({ tick: 0, kind: TrackName(track_label), })
    if !is_percussion {
      events.push({
        tick: 0,
        kind: ProgramChange(channel~, program=init_program),
      })
    }

    let expanded = expand_voice_structure(voice.elements, tune.part_order)
    let init_anacrusis = initial_anacrusis_bar_pos(expanded, meter, unit_length)
    let mut time_whole = Rat::zero()
    let mut bar_pos = init_anacrusis
    let mut current_bar_start = Rat::zero() - init_anacrusis
    let mut gchord_cycle_anchor = current_bar_start
    let mut drum_cycle_anchor = current_bar_start
    let mut overlay_anchor = Rat::zero()
    let mut overlay_anchor_bar_pos = init_anacrusis
    let mut overlay_max_time = Rat::zero()
    let mut overlay_layer = 0

    let bar_accidentals : Map[(DiatonicStep, Int32), Int32] = Map([])
    let bar_micro_alts : Map[(DiatonicStep, Int32), Rat] = Map([])
    let pending_ties : Array[PendingTie] = []
    let mut pending_grace : Array[PitchSpec] = []
    let pending_articulations : Array[Articulation] = []
    let mut pending_ornament : Ornament? = None
    let mut hairpin_span : HairpinSpan? = None
    let mut active_us_per_quarter = active_tempo.microseconds_per_quarter()
    let mut saved_a_tempo_us = active_us_per_quarter
    let mut tempo_ramp : TempoRampSpan? = None
    let pool = VoiceChannelPool::new(channel, init_program)
    let mut slur_depth = 0
    let mut tuplet_remaining = 0
    let mut tuplet_factor = Rat::one()
    let mut next_broken_factor : Rat? = None
    let mut consumed_broken_idx = -1

    for idx, elem in expanded {
      if idx == consumed_broken_idx {
        continue
      }
      match elem {
        VoiceOverlay => {
          if time_whole > overlay_max_time {
            overlay_max_time = time_whole
          }
          time_whole = overlay_anchor
          bar_pos = overlay_anchor_bar_pos
          overlay_layer += 1
          if !bar_accidentals.is_empty() {
            bar_accidentals.clear()
          }
          if !bar_micro_alts.is_empty() {
            bar_micro_alts.clear()
          }
        }
        BarLine => {
          if overlay_max_time > time_whole {
            time_whole = overlay_max_time
          }
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            time_whole,
            whole_ticks,
            None,
            flush_all=false,
          )
          if !bar_accidentals.is_empty() {
            bar_accidentals.clear()
          }
          if !bar_micro_alts.is_empty() {
            bar_micro_alts.clear()
          }
          bar_pos = Rat::zero()
          current_bar_start = time_whole
          if gchord_bars <= 1 {
            gchord_cycle_anchor = time_whole
          }
          if drum_bars <= 1 {
            drum_cycle_anchor = time_whole
          }
          overlay_anchor = time_whole
          overlay_anchor_bar_pos = Rat::zero()
          overlay_max_time = time_whole
          overlay_layer = 0
        }
        RepeatStart
        | RepeatEnd
        | RepeatEndCount(_)
        | Ending(_)
        | NavMarker(_) => ()
        SlurStart => slur_depth += 1
        SlurEnd => if slur_depth > 0 { slur_depth -= 1 }
        ArticulationMark(art) => pending_articulations.push(art)
        OrnamentMark(orn) => pending_ornament = Some(orn)
        Pedal(down) => {
          let tick = time_whole.to_ticks(whole_ticks)
          pool.pedal_down = down
          pool.broadcast_cc(events, tick, 64, if down { 127 } else { 0 })
        }
        Hairpin(hk) =>
          match hk {
            CrescendoStart =>
              hairpin_span = Some(
                scan_hairpin_span(
                  expanded,
                  idx + 1,
                  time_whole,
                  velocity,
                  true,
                  meter,
                  unit_length,
                ),
              )
            DiminuendoStart =>
              hairpin_span = Some(
                scan_hairpin_span(
                  expanded,
                  idx + 1,
                  time_whole,
                  velocity,
                  false,
                  meter,
                  unit_length,
                ),
              )
            CrescendoEnd | DiminuendoEnd => {
              if hairpin_span is Some(sp) {
                velocity = sp.end_vel
              }
              hairpin_span = None
            }
          }
        TempoChange(tc) =>
          match tc {
            Ritardando =>
              tempo_ramp = Some(
                scan_tempo_ramp_span(
                  expanded,
                  idx + 1,
                  time_whole,
                  active_us_per_quarter,
                  true,
                  meter,
                  unit_length,
                ),
              )
            Accelerando =>
              tempo_ramp = Some(
                scan_tempo_ramp_span(
                  expanded,
                  idx + 1,
                  time_whole,
                  active_us_per_quarter,
                  false,
                  meter,
                  unit_length,
                ),
              )
            ATempo => {
              tempo_ramp = None
              active_us_per_quarter = saved_a_tempo_us
              let tick = time_whole.to_ticks(whole_ticks)
              push_conductor_event_dedup(
                conductor_events,
                tick,
                Tempo(active_us_per_quarter),
              )
            }
          }
        LyricSyllable(syl) => {
          let tick = time_whole.to_ticks(whole_ticks)
          lyrics.push({ tick, text: syl, })
          events.push({ tick, kind: Lyric(syl), })
        }
        VerseLyric(verse~, text~, ..) =>
          if verse == 1 {
            let tick = time_whole.to_ticks(whole_ticks)
            lyrics.push({ tick, text, })
            events.push({ tick, kind: Lyric(text), })
          }
        Annotation(text) =>
          if gchord_enabled &&
            parse_guitar_chord(text, custom_chords~) is Some(parsed_chord) {
            let total_tr = active_transpose +
              global_transpose +
              (active_middle_c - 60) +
              tuning_semi_round
            let anchor = if gchord_bars <= 1 {
              current_bar_start
            } else {
              gchord_cycle_anchor
            }
            gchord_segments.push({
              start_time: time_whole,
              cycle_anchor: anchor,
              meter,
              pattern_override: gchord_pattern_override,
              gchord_bars,
              chord_program: cur_gchord_prog,
              chord_octave: cur_gchord_octave,
              chord_vol: cur_chord_vol,
              bass_program: cur_bass_prog,
              bass_octave: cur_bass_octave,
              bass_vol: cur_bass_vol,
              base_velocity: velocity,
              chord: parsed_chord.transpose(total_tr),
            })
          }
        Dynamic(vel) => {
          velocity = vel.clamp(min=1, max=127)
          hairpin_span = None
        }
        GraceNotes(pitches) => pending_grace = pitches
        Tuplet(spec) => {
          let p = if spec.p <= 0 { 3 } else { spec.p }
          let q = spec.q.unwrap_or(default_tuplet_q(p, meter))
          let r = spec.r.unwrap_or(p)
          tuplet_remaining = if r <= 0 { p } else { r }
          tuplet_factor = Rat::from_ints(q, p)
        }
        BrokenRhythm(..) => ()
        Field(f) => {
          let tick = time_whole.to_ticks(whole_ticks)
          match f {
            PartLabel(_) => ()
            Key(new_key, transpose=tr_opt) => {
              key = new_key
              if tr_opt is Some(tr) {
                active_transpose = tr
              }
              bar_accidentals.clear()
              bar_micro_alts.clear()
              if drone_enabled {
                drone_segments.push({
                  start_time: time_whole,
                  enabled: true,
                  program: drone_prog,
                  pitch1: drone_p1,
                  pitch2: drone_p2,
                  vel1: drone_v1,
                  vel2: drone_v2,
                  transpose: active_transpose +
                  global_transpose +
                  (active_middle_c - 60),
                })
              }
              if !new_key.is_none && !is_percussion {
                push_conductor_event_dedup(
                  conductor_events,
                  tick,
                  KeySignature(
                    fifths=new_key.midi_fifths(),
                    is_minor=new_key.mode.is_minor_like(),
                  ),
                )
              }
            }
            Meter(new_meter) => {
              if overlay_max_time > time_whole {
                time_whole = overlay_max_time
              }
              meter = new_meter
              bar_pos = Rat::zero()
              current_bar_start = time_whole
              gchord_cycle_anchor = time_whole
              drum_cycle_anchor = time_whole
              overlay_anchor = time_whole
              overlay_anchor_bar_pos = Rat::zero()
              overlay_max_time = time_whole
              if drum_enabled {
                drum_segments.push({
                  start_time: time_whole,
                  cycle_anchor: drum_cycle_anchor,
                  meter,
                  drum_bars,
                  enabled: true,
                  pattern: drum_pattern,
                  drums: drum_pitches.copy(),
                  velocities: drum_vels.copy(),
                })
              }
              let (nn, dd, cc) = meter_to_midi_time_sig(new_meter)
              push_conductor_event_dedup(
                conductor_events,
                tick,
                TimeSignature(num=nn, den_pow2=dd, clocks_per_click=cc),
              )
            }
            UnitLength(new_unit) => unit_length = new_unit
            Tempo(new_tempo) => {
              active_tempo = new_tempo
              tempo_ramp = None
              active_us_per_quarter = new_tempo.microseconds_per_quarter()
              saved_a_tempo_us = active_us_per_quarter
              push_conductor_event_dedup(
                conductor_events,
                tick,
                Tempo(active_us_per_quarter),
              )
            }
            MidiProgram(prog) => {
              current_program = prog.clamp(min=0, max=127)
              if !is_percussion {
                pool.broadcast_program(events, tick, current_program)
              } else {
                pool.current_program = current_program
              }
            }
            MidiChannel(ch) => {
              channel = ch.clamp(min=0, max=15)
              pool.slots[0].channel = channel
              if channel == 9 {
                is_percussion = true
              }
              if !is_percussion {
                events.push({
                  tick,
                  kind: ProgramChange(channel~, program=current_program),
                })
              }
            }
            MidiTranspose(tr) => {
              active_transpose = tr
              if drone_enabled {
                drone_segments.push({
                  start_time: time_whole,
                  enabled: true,
                  program: drone_prog,
                  pitch1: drone_p1,
                  pitch2: drone_p2,
                  vel1: drone_v1,
                  vel2: drone_v2,
                  transpose: active_transpose +
                  global_transpose +
                  (active_middle_c - 60),
                })
              }
            }
            MidiRTranspose(dtr) => {
              active_transpose += dtr
              if drone_enabled {
                drone_segments.push({
                  start_time: time_whole,
                  enabled: true,
                  program: drone_prog,
                  pitch1: drone_p1,
                  pitch2: drone_p2,
                  vel1: drone_v1,
                  vel2: drone_v2,
                  transpose: active_transpose +
                  global_transpose +
                  (active_middle_c - 60),
                })
              }
            }
            MidiMiddleC(mc) => {
              active_middle_c = mc.clamp(min=0, max=127)
              if drone_enabled {
                drone_segments.push({
                  start_time: time_whole,
                  enabled: true,
                  program: drone_prog,
                  pitch1: drone_p1,
                  pitch2: drone_p2,
                  vel1: drone_v1,
                  vel2: drone_v2,
                  transpose: active_transpose +
                  global_transpose +
                  (active_middle_c - 60),
                })
              }
            }
            MidiVelocity(vel) => velocity = vel.clamp(min=1, max=127)
            MidiControl(target~, controller~, value~) =>
              match target {
                Voice => pool.broadcast_cc(events, tick, controller, value)
                Bass =>
                  gchord_controls.push({
                    tick,
                    is_bass: true,
                    cc: Some((controller, value)),
                    bend: None,
                  })
                Chord =>
                  gchord_controls.push({
                    tick,
                    is_bass: false,
                    cc: Some((controller, value)),
                    bend: None,
                  })
              }
            MidiPitchBend(target~, value~) =>
              match target {
                Voice => {
                  manual_bend_offset = value - 8192
                  let pch = pool.primary_channel()
                  if value != 8192 && !pool.slots[0].rpn_emitted {
                    emit_rpn_bend_sensitivity(events, pch)
                    pool.slots[0].rpn_emitted = true
                  }
                  if pool.slots[0].active_bend != value {
                    events.push({ tick, kind: PitchBend(channel=pch, value~), })
                    pool.slots[0].active_bend = value
                  }
                }
                Bass =>
                  gchord_controls.push({
                    tick,
                    is_bass: true,
                    cc: None,
                    bend: Some(value),
                  })
                Chord =>
                  gchord_controls.push({
                    tick,
                    is_bass: false,
                    cc: None,
                    bend: Some(value),
                  })
              }
            MidiPortamento(p_time) =>
              if p_time > 0 {
                pool.broadcast_cc(events, tick, 65, 127)
                pool.broadcast_cc(events, tick, 5, p_time)
              } else {
                pool.broadcast_cc(events, tick, 65, 0)
              }
            MidiDrumMap(pitch~, midi_note~) =>
              drum_map[drum_map_key(pitch)] = midi_note.clamp(min=0, max=127)
            PercussionMode(pm) => {
              is_percussion = pm
              if pm {
                channel = 9
                pool.slots[0].channel = 9
                gchord_enabled = false
              }
            }
            GChordEnable(en) =>
              if en && !is_percussion {
                gchord_enabled = gchord
              } else {
                gchord_enabled = false
                gchord_segments.push({
                  start_time: time_whole,
                  cycle_anchor: current_bar_start,
                  meter,
                  pattern_override: gchord_pattern_override,
                  gchord_bars,
                  chord_program: cur_gchord_prog,
                  chord_octave: cur_gchord_octave,
                  chord_vol: cur_chord_vol,
                  bass_program: cur_bass_prog,
                  bass_octave: cur_bass_octave,
                  bass_vol: cur_bass_vol,
                  base_velocity: velocity,
                  chord: {
                    symbol: "N.C.",
                    root_pc: 0,
                    bass_pc: 0,
                    fifth_pc: 0,
                    intervals: [],
                    is_silent: true,
                  },
                })
              }
            GChordPattern(pat) => {
              gchord_pattern_override = Some(pat)
              gchord_cycle_anchor = current_bar_start
            }
            GChordBars(bars) => {
              gchord_bars = bars.clamp(min=1, max=32)
              gchord_cycle_anchor = current_bar_start
            }
            GChordProgram(prog) => cur_gchord_prog = prog.clamp(min=0, max=127)
            GChordProgramOctave(prog~, octave~) => {
              cur_gchord_prog = prog.clamp(min=0, max=127)
              cur_gchord_octave = octave.clamp(min=-4, max=4)
            }
            GChordBassProgram(prog~, octave~) => {
              cur_bass_prog = Some(prog.clamp(min=0, max=127))
              cur_bass_octave = octave.clamp(min=-4, max=4)
            }
            GChordBassVol(vol) => cur_bass_vol = Some(vol.clamp(min=1, max=127))
            GChordChordVol(vol) =>
              cur_chord_vol = Some(vol.clamp(min=1, max=127))
            ChordName(name~, intervals~) => custom_chords[name] = intervals
            DrumEnable(en) => {
              drum_enabled = en
              drum_cycle_anchor = current_bar_start
              drum_segments.push({
                start_time: time_whole,
                cycle_anchor: drum_cycle_anchor,
                meter,
                drum_bars,
                enabled: drum_enabled,
                pattern: drum_pattern,
                drums: drum_pitches.copy(),
                velocities: drum_vels.copy(),
              })
            }
            DrumBars(bars) => {
              drum_bars = bars.clamp(min=1, max=32)
              drum_cycle_anchor = current_bar_start
              if drum_enabled {
                drum_segments.push({
                  start_time: time_whole,
                  cycle_anchor: drum_cycle_anchor,
                  meter,
                  drum_bars,
                  enabled: true,
                  pattern: drum_pattern,
                  drums: drum_pitches.copy(),
                  velocities: drum_vels.copy(),
                })
              }
            }
            DrumPattern(pattern~, drums~, velocities~) => {
              drum_pattern = pattern
              drum_pitches = drums.copy()
              drum_vels = velocities.copy()
              drum_cycle_anchor = current_bar_start
              if drum_enabled {
                drum_segments.push({
                  start_time: time_whole,
                  cycle_anchor: drum_cycle_anchor,
                  meter,
                  drum_bars,
                  enabled: true,
                  pattern: drum_pattern,
                  drums: drum_pitches.copy(),
                  velocities: drum_vels.copy(),
                })
              }
            }
            DroneEnable(en) => {
              drone_enabled = en
              drone_segments.push({
                start_time: time_whole,
                enabled: drone_enabled,
                program: drone_prog,
                pitch1: drone_p1,
                pitch2: drone_p2,
                vel1: drone_v1,
                vel2: drone_v2,
                transpose: active_transpose +
                global_transpose +
                (active_middle_c - 60),
              })
            }
            DroneConfig(program~, pitch1~, pitch2~, vel1~, vel2~) => {
              drone_prog = program
              drone_p1 = pitch1
              drone_p2 = pitch2
              drone_v1 = vel1
              drone_v2 = vel2
              if drone_enabled {
                drone_segments.push({
                  start_time: time_whole,
                  enabled: true,
                  program: drone_prog,
                  pitch1: drone_p1,
                  pitch2: drone_p2,
                  vel1: drone_v1,
                  vel2: drone_v2,
                  transpose: active_transpose +
                  global_transpose +
                  (active_middle_c - 60),
                })
              }
            }
            BeatConfig(a~, b~, c~, n~) => beat_cfg = Some((a, b, c, n))
            BeatString(s) => beat_string = Some(s)
            BeatAccents(en) => beat_accents_on = en && beat_stress
            BeatMod(dm) =>
              beat_mod_accum = (beat_mod_accum + dm).clamp(min=-120, max=120)
            StressModel(sm) => stress_model = sm
            TemperamentLinear(octave_cents~, fifth_cents~) => {
              temp_oct_cents = octave_cents
              temp_fifth_cents = fifth_cents
            }
            TemperamentNormal => {
              temp_oct_cents = 1200.0
              temp_fifth_cents = 700.0
            }
            GraceFraction(gf) => grace_fraction = Some(gf)
            GraceDivider(gd) => {
              grace_divider = gd.clamp(min=1, max=64)
              grace_fraction = None
            }
            FermataFixed(ff) => fermata_fixed = ff
            ExpandOrnaments(eo) => expand_ornaments = eo
            NormalGate(gate) => gate_percent = gate.clamp(min=10, max=100)
          }
        }
        Rest(duration~, multi_measure~) => {
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            time_whole,
            whole_ticks,
            Some(overlay_layer),
            flush_all=false,
          )
          pending_grace = []
          pending_articulations.clear()
          pending_ornament = None
          let mut dur = if multi_measure {
            duration * meter.measure_length()
          } else {
            let mut scale = unit_length
            if tuplet_remaining > 0 {
              scale = scale * tuplet_factor
              tuplet_remaining -= 1
            }
            if next_broken_factor is Some(bf) {
              scale = scale * bf
              next_broken_factor = None
            } else if peek_following_broken_rhythm(expanded, idx + 1)
              is Some((b_idx, dir, dots)) {
              let (left_f, right_f) = broken_rhythm_factors(dir, dots)
              scale = scale * left_f
              next_broken_factor = Some(right_f)
              consumed_broken_idx = b_idx
            }
            duration * scale
          }
          if !dur.is_positive() {
            dur = Rat::zero()
          }
          time_whole = time_whole + dur
          bar_pos = bar_pos + dur
        }
        Note(note_spec) => {
          let mut scale = unit_length
          if tuplet_remaining > 0 {
            scale = scale * tuplet_factor
            tuplet_remaining -= 1
          }
          if next_broken_factor is Some(bf) {
            scale = scale * bf
            next_broken_factor = None
          } else if peek_following_broken_rhythm(expanded, idx + 1)
            is Some((b_idx, dir, dots)) {
            let (left_f, right_f) = broken_rhythm_factors(dir, dots)
            scale = scale * left_f
            next_broken_factor = Some(right_f)
            consumed_broken_idx = b_idx
          }
          let full_dur = note_spec.duration * scale
          let total_transpose = if is_percussion {
            0
          } else {
            active_transpose + global_transpose
          }
          let (eff_onset, eff_full_dur) = if stress_model == 2 && !is_percussion {
            let w0_raw = current_bar_start +
              warp_bar_offset_stressmodel2(bar_pos, meter)
            let w1_raw = current_bar_start +
              warp_bar_offset_stressmodel2(bar_pos + full_dur, meter)
            let w0 = if w0_raw.num < 0L { Rat::zero() } else { w0_raw }
            let w_dur = if w1_raw > w0 { w1_raw - w0 } else { full_dur }
            (w0, w_dur)
          } else {
            (time_whole, full_dur)
          }
          let mut main_onset = eff_onset
          let mut main_dur = eff_full_dur

          let base_vel = match hairpin_span {
            Some(sp) => {
              let hv = interpolate_hairpin_velocity(sp, time_whole)
              let cc11 = (40 + hv * 87 / 127).clamp(min=1, max=127)
              if cc11 != pool.last_cc11 {
                let tick = main_onset.to_ticks(whole_ticks)
                pool.broadcast_cc(events, tick, 11, cc11)
                pool.last_cc11 = cc11
              }
              hv
            }
            None => {
              if pool.last_cc11 != -1 && pool.last_cc11 != 100 {
                let tick = main_onset.to_ticks(whole_ticks)
                pool.broadcast_cc(events, tick, 11, 100)
                pool.last_cc11 = 100
              }
              velocity
            }
          }

          let stressed_vel = resolve_c_beat_velocity(
            base_vel, bar_pos, meter, unit_length, beat_accents_on, beat_mod_accum,
            beat_cfg, beat_string, stress_model,
          )
          let accent_delta = articulation_velocity_delta(pending_articulations)
          let note_vel = (stressed_vel + accent_delta).clamp(min=1, max=127)

          let closing_slurs = count_immediate_slur_ends(expanded, idx + 1)
          let in_legato_slur = slur_depth - closing_slurs > 0
          let tail_gate = compute_articulation_gate(
            pending_articulations,
            in_legato_slur~,
            normal_gate_percent=gate_percent,
          )

          if is_primary_voice && tempo_ramp is Some(tr_sp) {
            let interp_us = interpolate_tempo_us(tr_sp, time_whole)
            if interp_us != active_us_per_quarter {
              active_us_per_quarter = interp_us
              conductor_events.push({
                tick: time_whole.to_ticks(whole_ticks),
                kind: Tempo(interp_us),
              })
            }
          }

          if is_primary_voice &&
            has_fermata_mark(pending_articulations) &&
            full_dur.is_positive() {
            let base_us = active_us_per_quarter
            let held_us = if fermata_fixed {
              let ratio = (full_dur + unit_length) / full_dur
              ((base_us.to_int64() * ratio.num + ratio.den / 2L) / ratio.den)
              .to_int()
              .clamp(min=1, max=0xFF_FFFF)
            } else {
              (base_us * 8 / 5).clamp(min=1, max=0xFF_FFFF)
            }
            let t0 = time_whole.to_ticks(whole_ticks)
            let t1 = (time_whole + full_dur).to_ticks(whole_ticks)
            if t1 > t0 {
              conductor_events.push({ tick: t0, kind: Tempo(held_us), })
              conductor_events.push({ tick: t1, kind: Tempo(base_us), })
            }
          }

          if pending_grace.length() > 0 {
            let k = pending_grace.length()
            let g_dur = match grace_fraction {
              Some(gf) => {
                let raw_tot = eff_full_dur * gf
                let max_tot = eff_full_dur * Rat::from_ints(3, 4)
                let tot = if raw_tot < max_tot { raw_tot } else { max_tot }
                tot / Rat::from_int(k)
              }
              None => {
                let default_g = unit_length / Rat::from_int(grace_divider)
                let max_g = eff_full_dur / Rat::from_int(2 * k)
                if default_g < max_g {
                  default_g
                } else {
                  max_g
                }
              }
            }
            let g_vel = (note_vel - 6).clamp(min=1, max=127)
            for gp in pending_grace {
              let (g_pitch, g_bend) = resolve_pitch_and_bend_in_bar(
                gp, key, bar_accidentals, bar_micro_alts, total_transpose, active_middle_c,
                temp_oct_cents, temp_fifth_cents, tuning_semitones, manual_bend_offset,
                is_percussion, drum_map,
              )
              let gs_tick = main_onset.to_ticks(whole_ticks)
              let ge_tick_raw = (main_onset + g_dur).to_ticks(whole_ticks)
              let ge_tick = if ge_tick_raw <= gs_tick {
                gs_tick + 1
              } else {
                ge_tick_raw
              }
              let g_ch = pool.acquire_for_bend(
                g_bend, gs_tick, ge_tick, is_percussion, pending_ties, events, used_channels,
                channel_cursor,
              )
              emit_note_from_rat(
                notes,
                events,
                main_onset,
                main_onset + g_dur,
                whole_ticks,
                g_ch,
                g_pitch,
                g_vel,
              )
              main_onset = main_onset + g_dur
            }
            main_dur = eff_full_dur - g_dur * Rat::from_int(k)
            pending_grace = []
          }

          let orn = pending_ornament
          pending_ornament = None
          pending_articulations.clear()

          schedule_or_tie_note(
            note_spec,
            overlay_layer,
            main_onset,
            main_dur,
            tail_gate,
            orn,
            expand_ornaments,
            key,
            bar_accidentals,
            bar_micro_alts,
            total_transpose,
            active_middle_c,
            temp_oct_cents,
            temp_fifth_cents,
            tuning_semitones,
            manual_bend_offset,
            is_percussion,
            drum_map,
            pool,
            used_channels,
            channel_cursor,
            note_vel,
            note_spec.tied,
            pending_ties,
            notes,
            events,
            whole_ticks,
          )
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            main_onset,
            whole_ticks,
            Some(overlay_layer),
            flush_all=false,
          )
          time_whole = time_whole + full_dur
          bar_pos = bar_pos + full_dur
        }
        Chord(chord_spec) => {
          let mut scale = unit_length * chord_spec.duration
          if tuplet_remaining > 0 {
            scale = scale * tuplet_factor
            tuplet_remaining -= 1
          }
          if next_broken_factor is Some(bf) {
            scale = scale * bf
            next_broken_factor = None
          } else if peek_following_broken_rhythm(expanded, idx + 1)
            is Some((b_idx, dir, dots)) {
            let (left_f, right_f) = broken_rhythm_factors(dir, dots)
            scale = scale * left_f
            next_broken_factor = Some(right_f)
            consumed_broken_idx = b_idx
          }
          let advance_dur = chord_spec.notes[0].duration * scale
          let total_transpose = if is_percussion {
            0
          } else {
            active_transpose + global_transpose
          }
          let (eff_onset, eff_adv_dur) = if stress_model == 2 && !is_percussion {
            let w0_raw = current_bar_start +
              warp_bar_offset_stressmodel2(bar_pos, meter)
            let w1_raw = current_bar_start +
              warp_bar_offset_stressmodel2(bar_pos + advance_dur, meter)
            let w0 = if w0_raw.num < 0L { Rat::zero() } else { w0_raw }
            let w_dur = if w1_raw > w0 { w1_raw - w0 } else { advance_dur }
            (w0, w_dur)
          } else {
            (time_whole, advance_dur)
          }
          let warps_ratio = if advance_dur.is_positive() {
            eff_adv_dur / advance_dur
          } else {
            Rat::one()
          }
          let eff_scale = scale * warps_ratio
          let mut main_onset = eff_onset
          let mut grace_stolen = Rat::zero()

          let base_vel = match hairpin_span {
            Some(sp) => {
              let hv = interpolate_hairpin_velocity(sp, time_whole)
              let cc11 = (40 + hv * 87 / 127).clamp(min=1, max=127)
              if cc11 != pool.last_cc11 {
                let tick = main_onset.to_ticks(whole_ticks)
                pool.broadcast_cc(events, tick, 11, cc11)
                pool.last_cc11 = cc11
              }
              hv
            }
            None => {
              if pool.last_cc11 != -1 && pool.last_cc11 != 100 {
                let tick = main_onset.to_ticks(whole_ticks)
                pool.broadcast_cc(events, tick, 11, 100)
                pool.last_cc11 = 100
              }
              velocity
            }
          }

          let stressed_vel = resolve_c_beat_velocity(
            base_vel, bar_pos, meter, unit_length, beat_accents_on, beat_mod_accum,
            beat_cfg, beat_string, stress_model,
          )
          let accent_delta = articulation_velocity_delta(pending_articulations)
          let chord_vel = (stressed_vel + accent_delta).clamp(min=1, max=127)

          let closing_slurs = count_immediate_slur_ends(expanded, idx + 1)
          let in_legato_slur = slur_depth - closing_slurs > 0
          let tail_gate = compute_articulation_gate(
            pending_articulations,
            in_legato_slur~,
            normal_gate_percent=gate_percent,
          )

          if is_primary_voice && tempo_ramp is Some(tr_sp) {
            let interp_us = interpolate_tempo_us(tr_sp, time_whole)
            if interp_us != active_us_per_quarter {
              active_us_per_quarter = interp_us
              conductor_events.push({
                tick: time_whole.to_ticks(whole_ticks),
                kind: Tempo(interp_us),
              })
            }
          }

          if is_primary_voice &&
            has_fermata_mark(pending_articulations) &&
            advance_dur.is_positive() {
            let base_us = active_us_per_quarter
            let held_us = if fermata_fixed {
              let ratio = (advance_dur + unit_length) / advance_dur
              ((base_us.to_int64() * ratio.num + ratio.den / 2L) / ratio.den)
              .to_int()
              .clamp(min=1, max=0xFF_FFFF)
            } else {
              (base_us * 8 / 5).clamp(min=1, max=0xFF_FFFF)
            }
            let t0 = time_whole.to_ticks(whole_ticks)
            let t1 = (time_whole + advance_dur).to_ticks(whole_ticks)
            if t1 > t0 {
              conductor_events.push({ tick: t0, kind: Tempo(held_us), })
              conductor_events.push({ tick: t1, kind: Tempo(base_us), })
            }
          }

          if pending_grace.length() > 0 {
            let k = pending_grace.length()
            let g_dur = match grace_fraction {
              Some(gf) => {
                let raw_tot = eff_adv_dur * gf
                let max_tot = eff_adv_dur * Rat::from_ints(3, 4)
                let tot = if raw_tot < max_tot { raw_tot } else { max_tot }
                tot / Rat::from_int(k)
              }
              None => {
                let default_g = unit_length / Rat::from_int(grace_divider)
                let max_g = eff_adv_dur / Rat::from_int(2 * k)
                if default_g < max_g {
                  default_g
                } else {
                  max_g
                }
              }
            }
            let g_vel = (chord_vel - 6).clamp(min=1, max=127)
            for gp in pending_grace {
              let (g_pitch, g_bend) = resolve_pitch_and_bend_in_bar(
                gp, key, bar_accidentals, bar_micro_alts, total_transpose, active_middle_c,
                temp_oct_cents, temp_fifth_cents, tuning_semitones, manual_bend_offset,
                is_percussion, drum_map,
              )
              let gs_tick = main_onset.to_ticks(whole_ticks)
              let ge_tick_raw = (main_onset + g_dur).to_ticks(whole_ticks)
              let ge_tick = if ge_tick_raw <= gs_tick {
                gs_tick + 1
              } else {
                ge_tick_raw
              }
              let g_ch = pool.acquire_for_bend(
                g_bend, gs_tick, ge_tick, is_percussion, pending_ties, events, used_channels,
                channel_cursor,
              )
              emit_note_from_rat(
                notes,
                events,
                main_onset,
                main_onset + g_dur,
                whole_ticks,
                g_ch,
                g_pitch,
                g_vel,
              )
              main_onset = main_onset + g_dur
            }
            grace_stolen = g_dur * Rat::from_int(k)
            pending_grace = []
          }

          let is_arpeggio = !is_percussion &&
            expand_ornaments &&
            pending_ornament is Some(Arpeggio)
          let note_orn = if is_arpeggio { None } else { pending_ornament }
          pending_ornament = None
          pending_articulations.clear()

          if is_arpeggio && chord_spec.notes.length() > 1 {
            let ordered : Array[(Int32, NoteSpec)] = []
            for n in chord_spec.notes {
              let approx_alt = match n.pitch.accidental {
                Some(a) => a.semitones()
                None =>
                  bar_accidentals
                  .get((n.pitch.step, n.pitch.octave))
                  .unwrap_or(key.alteration_for(n.pitch.step))
              }
              let approx_p = compute_midi_pitch(
                n.pitch.step,
                n.pitch.octave,
                approx_alt,
                transpose=total_transpose + (active_middle_c - 60),
              )
              ordered.push((approx_p, n))
            }
            ordered.sort_by((a, b) => a.0.compare(b.0))
            let k = ordered.length()
            let d32 = Rat::from_ints(1, 32)
            let max_arp = (eff_adv_dur - grace_stolen) / Rat::from_int(2 * k)
            let arp_step = if d32 < max_arp { d32 } else { max_arp }
            for i, pair in ordered {
              let (_, n) = pair
              let raw_n_dur = n.duration * eff_scale
              let base_dur = if raw_n_dur > grace_stolen {
                raw_n_dur - grace_stolen
              } else {
                raw_n_dur / Rat::from_int(2)
              }
              let delay = arp_step * Rat::from_int(i)
              let n_onset = main_onset + delay
              let n_dur = if base_dur > delay {
                base_dur - delay
              } else {
                base_dur / Rat::from_int(2)
              }
              let tied_out = chord_spec.tied || n.tied
              schedule_or_tie_note(
                n,
                overlay_layer,
                n_onset,
                n_dur,
                tail_gate,
                None,
                expand_ornaments,
                key,
                bar_accidentals,
                bar_micro_alts,
                total_transpose,
                active_middle_c,
                temp_oct_cents,
                temp_fifth_cents,
                tuning_semitones,
                manual_bend_offset,
                is_percussion,
                drum_map,
                pool,
                used_channels,
                channel_cursor,
                chord_vel,
                tied_out,
                pending_ties,
                notes,
                events,
                whole_ticks,
              )
            }
          } else {
            for i, n in chord_spec.notes {
              let raw_n_dur = n.duration * eff_scale
              let n_dur = if raw_n_dur > grace_stolen {
                raw_n_dur - grace_stolen
              } else {
                raw_n_dur / Rat::from_int(2)
              }
              let tied_out = chord_spec.tied || n.tied
              let orn_for_n = if i == chord_spec.notes.length() - 1 {
                note_orn
              } else {
                None
              }
              schedule_or_tie_note(
                n, overlay_layer, main_onset, n_dur, tail_gate, orn_for_n, expand_ornaments,
                key, bar_accidentals, bar_micro_alts, total_transpose, active_middle_c,
                temp_oct_cents, temp_fifth_cents, tuning_semitones, manual_bend_offset,
                is_percussion, drum_map, pool, used_channels, channel_cursor, chord_vel,
                tied_out, pending_ties, notes, events, whole_ticks,
              )
            }
          }
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            main_onset,
            whole_ticks,
            Some(overlay_layer),
            flush_all=false,
          )
          time_whole = time_whole + advance_dur
          bar_pos = bar_pos + advance_dur
        }
      }
    }

    if overlay_max_time > time_whole {
      time_whole = overlay_max_time
    }
    flush_expired_ties(
      pending_ties,
      notes,
      events,
      time_whole,
      whole_ticks,
      None,
      flush_all=true,
    )
    pool.reset_all_bends(events, time_whole.to_ticks(whole_ticks))

    // When `&` voice overlay was used, sort `notes` and `lyrics` chronologically
    notes.sort_by((a, b) => {
      if a.start_tick != b.start_tick {
        a.start_tick.compare(b.start_tick)
      } else {
        a.pitch.compare(b.pitch)
      }
    })
    lyrics.sort_by((a, b) => a.tick.compare(b.tick))

    voice_tracks.push({
      name: track_label,
      channel: Some(channel),
      program: if is_percussion {
        None
      } else {
        Some(current_program)
      },
      notes,
      lyrics,
      events,
    })

    if gchord &&
      pending_gchord_tracks.length() == 0 &&
      gchord_segments.length() > 0 {
      pending_gchord_tracks = synthesize_gchord_tracks(
        gchord_segments, gchord_controls, time_whole, used_channels, channel_cursor,
        whole_ticks, tuning_acc_bend,
      )
    }
    if pending_drum_track is None && drum_segments.length() > 0 {
      pending_drum_track = synthesize_drum_track(
        drum_segments, time_whole, whole_ticks,
      )
    }
    if pending_drone_track is None && drone_segments.length() > 0 {
      pending_drone_track = synthesize_drone_track(
        drone_segments, time_whole, used_channels, channel_cursor, whole_ticks, tuning_acc_bend,
      )
    }
  }

  conductor_events.sort_by((a, b) => {
    if a.tick != b.tick {
      a.tick.compare(b.tick)
    } else {
      event_priority(a.kind).compare(event_priority(b.kind))
    }
  })

  let tracks : Array[MidiTrack] = []
  tracks.push({
    name: tune.title(),
    channel: None,
    program: None,
    notes: [],
    lyrics: [],
    events: conductor_events,
  })
  for vt in voice_tracks {
    tracks.push(vt)
  }
  for gt in pending_gchord_tracks {
    tracks.push(gt)
  }
  if pending_drum_track is Some(dt) {
    tracks.push(dt)
  }
  if pending_drone_track is Some(drt) {
    tracks.push(drt)
  }
  { format: 1, ticks_per_quarter, tracks, }
}
