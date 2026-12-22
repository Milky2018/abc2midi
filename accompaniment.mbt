///|
/// Timeline segment for C `abc2midi` `%%MIDI drum` / `drumon` / `drumoff` / `drumbars`
/// automated percussion accompaniment on General MIDI Channel 10 (`channel = 9`).
priv struct DrumSegment {
  start_time : Rat
  cycle_anchor : Rat
  meter : Meter
  drum_bars : Int32
  enabled : Bool
  pattern : String
  drums : Array[Int32]
  velocities : Array[Int32]
}

///|
fn synthesize_drum_track(
  segments : ArrayView[DrumSegment],
  end_time : Rat,
  whole_ticks : Int32,
) -> MidiTrack? {
  let mut any_active = false
  for seg in segments {
    if seg.enabled && seg.pattern != "" {
      any_active = true
      break
    }
  }
  if !any_active {
    return None
  }

  let channel = 9
  let notes : Array[MidiNote] = []
  let events : Array[MidiEvent] = []
  let track_name = "Drum Accompaniment"
  events.push({ tick: 0, kind: TrackName(track_name), })

  for idx, seg in segments {
    let raw_end = if idx + 1 < segments.length() {
      segments[idx + 1].start_time
    } else {
      end_time
    }
    let seg_end = if raw_end < end_time { raw_end } else { end_time }
    if !seg.enabled || seg.pattern == "" || seg_end <= seg.start_time {
      continue
    }

    let (steps, total_units) = parse_weighted_pattern(seg.pattern)
    if steps.length() == 0 || total_units <= 0 {
      continue
    }
    let bars_span = seg.drum_bars.clamp(min=1, max=32)
    let cycle_len = seg.meter.measure_length() * Rat::from_int(bars_span)
    let unit_dur = cycle_len / Rat::from_int(total_units)
    if !unit_dur.is_positive() || !cycle_len.is_positive() {
      continue
    }

    let rel = seg.start_time - seg.cycle_anchor
    let cyc_rat = rel / cycle_len
    let mut cycle_idx = (cyc_rat.num / cyc_rat.den).to_int()
    if seg.cycle_anchor + Rat::from_int(cycle_idx) * cycle_len > seg.start_time {
      cycle_idx -= 1
    }

    let mut guard_cycles = 0
    while guard_cycles < 2048 {
      guard_cycles += 1
      let c_base = seg.cycle_anchor + Rat::from_int(cycle_idx) * cycle_len
      if c_base >= seg_end {
        break
      }
      for st in steps {
        let onset = c_base + Rat::from_int(st.start_unit) * unit_dur
        if onset < seg.start_time {
          continue
        }
        if onset >= seg_end {
          break
        }
        if (st.action == 'd' || st.action == 'D') && st.hit_index >= 0 {
          let h = st.hit_index
          let pitch = seg.drums.get(h).unwrap_or(38).clamp(min=0, max=127)
          let vel = seg.velocities.get(h).unwrap_or(90).clamp(min=1, max=127)
          let step_dur = Rat::from_int(st.units) * unit_dur
          let avail = seg_end - onset
          let capped = if step_dur < avail { step_dur } else { avail }
          let gated = capped * Rat::from_ints(4, 5)
          emit_note_from_rat(
            notes,
            events,
            onset,
            onset + gated,
            whole_ticks,
            channel,
            pitch,
            vel,
          )
        }
      }
      cycle_idx += 1
    }
  }

  if notes.length() == 0 {
    None
  } else {
    notes.sort_by((a, b) => {
      if a.start_tick != b.start_tick {
        a.start_tick.compare(b.start_tick)
      } else {
        a.pitch.compare(b.pitch)
      }
    })
    Some({
      name: track_name,
      channel: Some(channel),
      program: None,
      notes,
      lyrics: [],
      events,
    })
  }
}

///|
/// Timeline state change for C `abc2midi` `%%MIDI drone` / `droneon` / `droneoff`
/// continuous two-pipe bagpipe or modal drone accompaniment.
priv struct DroneSegment {
  start_time : Rat
  enabled : Bool
  program : Int32
  pitch1 : Int32
  pitch2 : Int32
  vel1 : Int32
  vel2 : Int32
  transpose : Int32
}

///|
fn synthesize_drone_track(
  segments : ArrayView[DroneSegment],
  end_time : Rat,
  used_channels : Map[Int32, Bool],
  channel_cursor : Ref[Int32],
  whole_ticks : Int32,
  tuning_bend : Int32,
) -> MidiTrack? {
  let mut any_active = false
  for seg in segments {
    if seg.enabled {
      any_active = true
      break
    }
  }
  if !any_active {
    return None
  }

  // Merge consecutive active segments with identical parameters so the drone pipes
  // sustain continuously without re-attacking across barlines or unrelated events.
  let merged : Array[(Rat, Rat, Int32, Int32, Int32, Int32, Int32)] = []
  for idx, seg in segments {
    let raw_end = if idx + 1 < segments.length() {
      segments[idx + 1].start_time
    } else {
      end_time
    }
    let seg_end = if raw_end < end_time { raw_end } else { end_time }
    if !seg.enabled || seg_end <= seg.start_time {
      continue
    }
    let prog = seg.program.clamp(min=0, max=127)
    let p1 = (seg.pitch1 + seg.transpose).clamp(min=0, max=127)
    let p2 = (seg.pitch2 + seg.transpose).clamp(min=0, max=127)
    let v1 = seg.vel1.clamp(min=1, max=127)
    let v2 = seg.vel2.clamp(min=1, max=127)
    if merged.length() > 0 {
      let last_idx = merged.length() - 1
      let (m_start, m_end, m_prog, m_p1, m_p2, m_v1, m_v2) = merged[last_idx]
      if m_end == seg.start_time &&
        m_prog == prog &&
        m_p1 == p1 &&
        m_p2 == p2 &&
        m_v1 == v1 &&
        m_v2 == v2 {
        merged[last_idx] = (m_start, seg_end, m_prog, m_p1, m_p2, m_v1, m_v2)
        continue
      }
    }
    merged.push((seg.start_time, seg_end, prog, p1, p2, v1, v2))
  }

  if merged.length() == 0 {
    return None
  }

  let channel = allocate_melodic_channel(used_channels, channel_cursor)
  let notes : Array[MidiNote] = []
  let events : Array[MidiEvent] = []
  let track_name = "Drone Accompaniment"
  let mut cur_prog = merged[0].2
  events.push({ tick: 0, kind: TrackName(track_name), })
  events.push({ tick: 0, kind: ProgramChange(channel~, program=cur_prog), })
  if tuning_bend != 8192 {
    emit_rpn_bend_sensitivity(events, channel)
    events.push({ tick: 0, kind: PitchBend(channel~, value=tuning_bend), })
  }

  for span in merged {
    let (s_start, s_end, prog, p1, p2, v1, v2) = span
    if prog != cur_prog {
      cur_prog = prog
      let tick = s_start.to_ticks(whole_ticks)
      events.push({ tick, kind: ProgramChange(channel~, program=cur_prog), })
    }
    emit_note_from_rat(
      notes, events, s_start, s_end, whole_ticks, channel, p1, v1,
    )
    if p2 != p1 {
      emit_note_from_rat(
        notes, events, s_start, s_end, whole_ticks, channel, p2, v2,
      )
    }
  }

  Some({
    name: track_name,
    channel: Some(channel),
    program: Some(cur_prog),
    notes,
    lyrics: [],
    events,
  })
}
