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
) -> Int32 {
  let mut max_ending = 0
  let mut saw_ending = false
  let mut i = start
  while i < elements.length() {
    match elements[i] {
      RepeatStart => break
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
          None =>
            return if saw_ending && max_ending >= 2 { max_ending } else { 2 }
        }
      _ => i += 1
    }
  }
  if saw_ending && max_ending >= 2 {
    max_ending
  } else {
    2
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
      RepeatEnd =>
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
/// Expand repeat bars (`|:`, `:|`, `::`) and numbered endings (`|1`, `:|2`, `[1,3`)
/// into a linear performance sequence of `VoiceElement`s.
pub fn expand_repeats(
  elements : ArrayView[VoiceElement],
) -> Array[VoiceElement] {
  let out : Array[VoiceElement] = []
  let mut section_start = 0
  let mut pass = 1
  let mut max_passes = compute_section_max_passes(elements, 0)
  let mut pc = 0
  let mut safety = 0
  let max_steps = (elements.length() + 1) * 32
  while pc < elements.length() && safety < max_steps {
    safety += 1
    match elements[pc] {
      RepeatStart => {
        section_start = pc + 1
        pass = 1
        max_passes = compute_section_max_passes(elements, section_start)
        pc += 1
      }
      Ending(nums) =>
        if nums.contains(pass) {
          pc += 1
        } else {
          pc = skip_current_ending(elements, pc)
        }
      RepeatEnd =>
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
              max_passes = compute_section_max_passes(elements, section_start)
              pc += 1
            }
          }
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
      Annotation(_) | Dynamic(_) => j += 1
      BrokenRhythm(dir~, dots~) => return Some((j, dir, dots))
      _ => return None
    }
  }
  None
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
priv struct PendingTie {
  step : DiatonicStep
  octave : Int32
  midi_pitch : Int32
  start_time : Rat
  mut end_time : Rat
  channel : Int32
  velocity : Int32
  mut touched : Bool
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
  flush_all~ : Bool,
) -> Unit {
  let kept : Array[PendingTie] = []
  for tie in ties {
    if flush_all || (!tie.touched && tie.end_time <= current_onset) {
      emit_note_from_rat(
        notes,
        events,
        tie.start_time,
        tie.end_time,
        whole_ticks,
        tie.channel,
        tie.midi_pitch,
        tie.velocity,
      )
    } else {
      tie.touched = false
      kept.push(tie)
    }
  }
  ties.clear()
  for tie in kept {
    ties.push(tie)
  }
}

///|
fn resolve_pitch_in_bar(
  pitch : PitchSpec,
  key : KeySignature,
  bar_accidentals : Map[(DiatonicStep, Int32), Int32],
  transpose : Int32,
) -> Int32 {
  let alteration = match pitch.accidental {
    Some(acc) => {
      let s = acc.semitones()
      bar_accidentals[(pitch.step, pitch.octave)] = s
      s
    }
    None =>
      match bar_accidentals.get((pitch.step, pitch.octave)) {
        Some(mem) => mem
        None => key.alteration_for(pitch.step)
      }
  }
  compute_midi_pitch(pitch.step, pitch.octave, alteration, transpose~)
}

///|
fn schedule_or_tie_note(
  spec : NoteSpec,
  onset : Rat,
  dur : Rat,
  key : KeySignature,
  bar_accidentals : Map[(DiatonicStep, Int32), Int32],
  transpose : Int32,
  channel : Int32,
  velocity : Int32,
  is_tied_out : Bool,
  pending_ties : Array[PendingTie],
  notes : Array[MidiNote],
  events : Array[MidiEvent],
  whole_ticks : Int32,
) -> Unit {
  // Check whether this note continues an active tie ending at `onset`
  let mut matched_idx : Int32? = None
  let explicit_pitch : Int32? = match spec.pitch.accidental {
    Some(_) =>
      Some(resolve_pitch_in_bar(spec.pitch, key, bar_accidentals, transpose))
    None => None
  }
  for idx, tie in pending_ties {
    if !tie.touched && tie.end_time == onset && tie.channel == channel {
      match explicit_pitch {
        Some(ep) =>
          if tie.midi_pitch == ep {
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

  let note_end = onset + dur
  match matched_idx {
    Some(idx) => {
      let tie = pending_ties[idx]
      tie.end_time = note_end
      if is_tied_out {
        tie.touched = true
      } else {
        emit_note_from_rat(
          notes,
          events,
          tie.start_time,
          tie.end_time,
          whole_ticks,
          tie.channel,
          tie.midi_pitch,
          tie.velocity,
        )
        ignore(pending_ties.remove(idx))
      }
    }
    None => {
      let midi_pitch = match explicit_pitch {
        Some(ep) => ep
        None =>
          resolve_pitch_in_bar(spec.pitch, key, bar_accidentals, transpose)
      }
      if is_tied_out {
        pending_ties.push({
          step: spec.pitch.step,
          octave: spec.pitch.octave,
          midi_pitch,
          start_time: onset,
          end_time: note_end,
          channel,
          velocity,
          touched: true,
        })
      } else {
        emit_note_from_rat(
          notes, events, onset, note_end, whole_ticks, channel, midi_pitch, velocity,
        )
      }
    }
  }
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
/// with Track 0 acting as the tempo/meter/key conductor track and one track per ABC voice.
pub fn compile_tune_to_midi(
  tune : AbcTune,
  ticks_per_quarter~ : Int32 = 480,
  default_program~ : Int32 = 0,
  default_velocity~ : Int32 = 80,
  global_transpose~ : Int32 = 0,
) -> MidiFile raise AbcError {
  if ticks_per_quarter <= 0 || ticks_per_quarter > 32767 {
    raise CompileError(
      message="ticks_per_quarter must be in 1..32767, got \{ticks_per_quarter}",
    )
  }
  let whole_ticks = ticks_per_quarter * 4
  let conductor_events : Array[MidiEvent] = []
  conductor_events.push({ tick: 0, kind: TrackName(tune.title()), })
  if tune.composer is Some(comp) && comp != "" {
    conductor_events.push({ tick: 0, kind: Text("Composer: \{comp}"), })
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
    }
  }
  let channel_cursor = Ref(0)

  let voice_tracks : Array[MidiTrack] = []
  let clamped_default_prog = default_program.clamp(min=0, max=127)
  let clamped_default_vel = default_velocity.clamp(min=1, max=127)

  for v_idx, voice in tune.voices {
    let is_primary_voice = v_idx == 0
    let mut channel = match voice.def.channel {
      Some(ch) => ch.clamp(min=0, max=15)
      None => allocate_melodic_channel(used_channels, channel_cursor)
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
    let mut key_transpose = tune.key_transpose
    let mut voice_transpose = voice.def.transpose

    let track_label = match voice.def.name {
      Some(nm) if nm != "" => nm
      _ => "Voice \{voice.def.id}"
    }
    let events : Array[MidiEvent] = []
    let notes : Array[MidiNote] = []
    events.push({ tick: 0, kind: TrackName(track_label), })
    events.push({
      tick: 0,
      kind: ProgramChange(channel~, program=init_program),
    })

    let expanded = expand_repeats(voice.elements)
    let mut time_whole = Rat::zero()
    let bar_accidentals : Map[(DiatonicStep, Int32), Int32] = Map([])
    let pending_ties : Array[PendingTie] = []
    let mut pending_grace : Array[PitchSpec] = []
    let mut tuplet_remaining = 0
    let mut tuplet_factor = Rat::one()
    let mut next_broken_factor : Rat? = None
    let mut consumed_broken_idx = -1

    for idx, elem in expanded {
      if idx == consumed_broken_idx {
        continue
      }
      match elem {
        BarLine => bar_accidentals.clear()
        RepeatStart | RepeatEnd | Ending(_) | Annotation(_) => ()
        Dynamic(vel) => velocity = vel.clamp(min=1, max=127)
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
            Key(new_key, transpose=tr_opt) => {
              key = new_key
              if tr_opt is Some(tr) {
                key_transpose = tr
              }
              bar_accidentals.clear()
              if is_primary_voice && !new_key.is_none {
                conductor_events.push({
                  tick,
                  kind: KeySignature(
                    fifths=new_key.midi_fifths(),
                    is_minor=new_key.mode.is_minor_like(),
                  ),
                })
              }
            }
            Meter(new_meter) => {
              meter = new_meter
              if is_primary_voice {
                let (nn, dd, cc) = meter_to_midi_time_sig(new_meter)
                conductor_events.push({
                  tick,
                  kind: TimeSignature(num=nn, den_pow2=dd, clocks_per_click=cc),
                })
              }
            }
            UnitLength(new_unit) => unit_length = new_unit
            Tempo(new_tempo) =>
              if is_primary_voice {
                conductor_events.push({
                  tick,
                  kind: Tempo(new_tempo.microseconds_per_quarter()),
                })
              }
            MidiProgram(prog) => {
              current_program = prog.clamp(min=0, max=127)
              events.push({
                tick,
                kind: ProgramChange(channel~, program=current_program),
              })
            }
            MidiChannel(ch) => {
              channel = ch.clamp(min=0, max=15)
              events.push({
                tick,
                kind: ProgramChange(channel~, program=current_program),
              })
            }
            MidiTranspose(tr) => voice_transpose = tr
            MidiVelocity(vel) => velocity = vel.clamp(min=1, max=127)
          }
        }
        Rest(duration~, multi_measure~) => {
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            time_whole,
            whole_ticks,
            flush_all=false,
          )
          pending_grace = []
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
          let total_transpose = key_transpose +
            voice_transpose +
            global_transpose
          let mut main_onset = time_whole
          let mut main_dur = full_dur

          if pending_grace.length() > 0 {
            let k = pending_grace.length()
            let default_g = unit_length / Rat::from_int(4)
            let max_g = full_dur / Rat::from_int(2 * k)
            let g_dur = if default_g < max_g { default_g } else { max_g }
            for gp in pending_grace {
              let g_pitch = resolve_pitch_in_bar(
                gp, key, bar_accidentals, total_transpose,
              )
              emit_note_from_rat(
                notes,
                events,
                main_onset,
                main_onset + g_dur,
                whole_ticks,
                channel,
                g_pitch,
                velocity,
              )
              main_onset = main_onset + g_dur
            }
            main_dur = full_dur - g_dur * Rat::from_int(k)
            pending_grace = []
          }

          schedule_or_tie_note(
            note_spec,
            main_onset,
            main_dur,
            key,
            bar_accidentals,
            total_transpose,
            channel,
            velocity,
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
            flush_all=false,
          )
          time_whole = time_whole + full_dur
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
          let total_transpose = key_transpose +
            voice_transpose +
            global_transpose
          let mut main_onset = time_whole
          let mut grace_stolen = Rat::zero()

          if pending_grace.length() > 0 {
            let k = pending_grace.length()
            let default_g = unit_length / Rat::from_int(4)
            let max_g = advance_dur / Rat::from_int(2 * k)
            let g_dur = if default_g < max_g { default_g } else { max_g }
            for gp in pending_grace {
              let g_pitch = resolve_pitch_in_bar(
                gp, key, bar_accidentals, total_transpose,
              )
              emit_note_from_rat(
                notes,
                events,
                main_onset,
                main_onset + g_dur,
                whole_ticks,
                channel,
                g_pitch,
                velocity,
              )
              main_onset = main_onset + g_dur
            }
            grace_stolen = g_dur * Rat::from_int(k)
            pending_grace = []
          }

          for n in chord_spec.notes {
            let raw_n_dur = n.duration * scale
            let n_dur = if raw_n_dur > grace_stolen {
              raw_n_dur - grace_stolen
            } else {
              raw_n_dur / Rat::from_int(2)
            }
            let tied_out = chord_spec.tied || n.tied
            schedule_or_tie_note(
              n, main_onset, n_dur, key, bar_accidentals, total_transpose, channel,
              velocity, tied_out, pending_ties, notes, events, whole_ticks,
            )
          }
          flush_expired_ties(
            pending_ties,
            notes,
            events,
            main_onset,
            whole_ticks,
            flush_all=false,
          )
          time_whole = time_whole + advance_dur
        }
      }
    }

    flush_expired_ties(
      pending_ties,
      notes,
      events,
      time_whole,
      whole_ticks,
      flush_all=true,
    )
    voice_tracks.push({
      name: track_label,
      channel: Some(channel),
      program: Some(current_program),
      notes,
      events,
    })
  }

  let tracks : Array[MidiTrack] = []
  tracks.push({
    name: tune.title(),
    channel: None,
    program: None,
    notes: [],
    events: conductor_events,
  })
  for vt in voice_tracks {
    tracks.push(vt)
  }
  { format: 1, ticks_per_quarter, tracks, }
}
