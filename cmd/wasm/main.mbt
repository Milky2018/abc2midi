///|
let input_sb : StringBuilder = StringBuilder()

///|
let output_midi : Ref[Bytes] = Ref(b"")

///|
let output_json : Ref[Bytes] = Ref(b"")

///|
let output_error : Ref[Bytes] = Ref(b"")

///|
fn set_error(msg : String) -> Int32 {
  output_error.val = @utf8.encode(msg)
  1
}

///|
fn hex_digit(n : Int32) -> Char {
  let d = n & 0xF
  if d < 10 {
    (48 + d).unsafe_to_char()
  } else {
    (87 + d).unsafe_to_char()
  }
}

///|
fn write_json_str(sb : StringBuilder, s : String) -> Unit {
  sb.write_char('"')
  for ch in s {
    match ch {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let code = ch.to_int()
        if code < 0x20 {
          sb.write_string("\\u00")
          sb.write_char(hex_digit(code >> 4))
          sb.write_char(hex_digit(code))
        } else {
          sb.write_char(ch)
        }
      }
    }
  }
  sb.write_char('"')
}

///|
fn write_int(sb : StringBuilder, v : Int32) -> Unit {
  sb.write_string("\{v}")
}

///|
fn write_millis_as_sec(sb : StringBuilder, total_ms : Int32) -> Unit {
  let ms = if total_ms < 0 { 0 } else { total_ms }
  let whole = ms / 1000
  let frac = ms % 1000
  write_int(sb, whole)
  sb.write_char('.')
  sb.write_char((48 + frac / 100).unsafe_to_char())
  sb.write_char((48 + frac / 10 % 10).unsafe_to_char())
  sb.write_char((48 + frac % 10).unsafe_to_char())
}

///|
fn lookup_step_int(
  pts : ArrayView[(Int32, Int32)],
  tick : Int32,
  fallback : Int32,
) -> Int32 {
  let mut v = fallback
  for pt in pts {
    if pt.0 <= tick {
      v = pt.1
    } else {
      break
    }
  }
  v
}

///|
fn extend_pedal_tick(
  pedals : ArrayView[(Int32, Bool)],
  off_tick : Int32,
  max_tick : Int32,
) -> Int32 {
  let mut down = false
  let mut idx = 0
  while idx < pedals.length() && pedals[idx].0 <= off_tick {
    down = pedals[idx].1
    idx += 1
  }
  if !down {
    return off_tick
  }
  while idx < pedals.length() {
    if !pedals[idx].1 {
      return pedals[idx].0
    }
    idx += 1
  }
  max_tick
}

///|
fn build_playback_json_string(
  tunes : Array[@abc2midi.AbcTune],
  selected_idx : Int32,
  midi : @abc2midi.MidiFile,
) -> String {
  let tune = tunes[selected_idx]
  let lint_warnings = @abc2midi.lint_tune(tune)
  let max_tick = midi.total_ticks()

  let lyrics_sb = StringBuilder()
  lyrics_sb.write_char('[')
  let mut first_lyric = true

  let tracks_sb = StringBuilder()
  tracks_sb.write_char('[')
  let mut first_track = true

  let mut total_notes = 0
  let mut min_pitch = 127
  let mut max_pitch = 0

  for t_idx in 1..<midi.tracks.length() {
    let trk = midi.tracks[t_idx]
    for lyr in trk.lyrics {
      if !first_lyric {
        lyrics_sb.write_char(',')
      }
      first_lyric = false
      lyrics_sb.write_string("{\"tick\":")
      write_int(lyrics_sb, lyr.tick)
      lyrics_sb.write_string(",\"text\":")
      write_json_str(lyrics_sb, lyr.text)
      lyrics_sb.write_char('}')
    }

    let bends_by_ch : FixedArray[Array[(Int32, Int32)]] = FixedArray::makei(
      16,
      _ => [],
    )
    let cc7s : Array[(Int32, Int32)] = []
    let cc11s : Array[(Int32, Int32)] = []
    let pedals : Array[(Int32, Bool)] = []
    for ev in trk.events {
      match ev.kind {
        PitchBend(channel~, value~) =>
          if channel >= 0 && channel < 16 {
            bends_by_ch[channel].push((ev.tick, value))
          }
        ControlChange(controller=7, value~, ..) => cc7s.push((ev.tick, value))
        ControlChange(controller=11, value~, ..) => cc11s.push((ev.tick, value))
        ControlChange(controller=64, value~, ..) =>
          pedals.push((ev.tick, value >= 64))
        _ => ()
      }
    }
    for ch in 0..<16 {
      if bends_by_ch[ch].length() > 1 {
        bends_by_ch[ch].sort_by((a, b) => a.0.compare(b.0))
      }
    }
    cc7s.sort_by((a, b) => a.0.compare(b.0))
    cc11s.sort_by((a, b) => a.0.compare(b.0))
    pedals.sort_by((a, b) => a.0.compare(b.0))

    if !first_track {
      tracks_sb.write_char(',')
    }
    first_track = false
    let is_perc = trk.channel == Some(9) || trk.program is None
    tracks_sb.write_string("{\"name\":")
    write_json_str(tracks_sb, trk.name)
    tracks_sb.write_string(",\"channel\":")
    write_int(tracks_sb, trk.channel.unwrap_or(0))
    tracks_sb.write_string(",\"program\":")
    write_int(tracks_sb, trk.program.unwrap_or(0))
    tracks_sb.write_string(",\"is_percussion\":")
    tracks_sb.write_string(if is_perc { "true" } else { "false" })
    tracks_sb.write_string(",\"note_count\":")
    write_int(tracks_sb, trk.notes.length())
    tracks_sb.write_string(",\"notes\":[")

    for n_idx, n in trk.notes {
      if n_idx > 0 {
        tracks_sb.write_char(',')
      }
      total_notes += 1
      if n.pitch < min_pitch {
        min_pitch = n.pitch
      }
      if n.pitch > max_pitch {
        max_pitch = n.pitch
      }
      let raw_off = n.start_tick + n.duration_ticks
      let eff_off = if n.channel == 9 {
        raw_off
      } else {
        extend_pedal_tick(pedals, raw_off, max_tick)
      }
      let bend = if n.channel >= 0 && n.channel < 16 {
        lookup_step_int(bends_by_ch[n.channel], n.start_tick, 8192)
      } else {
        8192
      }
      let cc7 = lookup_step_int(cc7s, n.start_tick, 100)
      let cc11 = lookup_step_int(cc11s, n.start_tick, 100)
      let eff_vel = (n.velocity * cc11 / 100 * cc7 / 100).clamp(min=1, max=127)

      tracks_sb.write_string("{\"start_tick\":")
      write_int(tracks_sb, n.start_tick)
      tracks_sb.write_string(",\"duration_ticks\":")
      write_int(tracks_sb, n.duration_ticks)
      tracks_sb.write_string(",\"sound_ticks\":")
      write_int(tracks_sb, eff_off - n.start_tick)
      tracks_sb.write_string(",\"pitch\":")
      write_int(tracks_sb, n.pitch)
      tracks_sb.write_string(",\"bend\":")
      write_int(tracks_sb, bend)
      tracks_sb.write_string(",\"velocity\":")
      write_int(tracks_sb, eff_vel)
      tracks_sb.write_string(",\"channel\":")
      write_int(tracks_sb, n.channel)
      tracks_sb.write_char('}')
    }
    tracks_sb.write_string("]}")
  }
  lyrics_sb.write_char(']')
  tracks_sb.write_char(']')

  if total_notes == 0 {
    min_pitch = 60
    max_pitch = 72
  }

  let dur_ms = (midi.duration_seconds() * 1000.0).round().to_int()
  let sb = StringBuilder()
  sb.write_string("{\"title\":")
  write_json_str(sb, tune.title())
  sb.write_string(",\"composer\":")
  write_json_str(sb, tune.composer.unwrap_or(""))
  sb.write_string(",\"meter\":")
  write_json_str(sb, "\{tune.meter.num}/\{tune.meter.den}")
  sb.write_string(",\"unit_length\":")
  write_json_str(sb, "\{tune.unit_length}")
  sb.write_string(",\"bpm\":")
  write_int(sb, tune.tempo.bpm)
  sb.write_string(",\"ticks_per_quarter\":")
  write_int(sb, midi.ticks_per_quarter)
  sb.write_string(",\"total_ticks\":")
  write_int(sb, max_tick)
  sb.write_string(",\"duration_seconds\":")
  write_millis_as_sec(sb, dur_ms)
  sb.write_string(",\"total_notes\":")
  write_int(sb, total_notes)
  sb.write_string(",\"min_pitch\":")
  write_int(sb, min_pitch)
  sb.write_string(",\"max_pitch\":")
  write_int(sb, max_pitch)
  sb.write_string(",\"midi_byte_length\":")
  write_int(sb, output_midi.val.length())

  sb.write_string(",\"warnings\":[")
  for i, w in lint_warnings {
    if i > 0 {
      sb.write_char(',')
    }
    write_json_str(sb, "\{w}")
  }
  sb.write_char(']')

  sb.write_string(",\"lyrics\":")
  sb.write_string(lyrics_sb.to_string())

  sb.write_string(",\"tunes\":[")
  for idx, t in tunes {
    if idx > 0 {
      sb.write_char(',')
    }
    sb.write_string("{\"index\":")
    write_int(sb, idx)
    sb.write_string(",\"reference\":")
    write_int(sb, t.reference)
    sb.write_string(",\"title\":")
    write_json_str(sb, t.title())
    sb.write_string(",\"meter\":")
    write_json_str(sb, "\{t.meter.num}/\{t.meter.den}")
    sb.write_string(",\"voices\":")
    write_int(sb, t.voices.length())
    sb.write_char('}')
  }
  sb.write_char(']')

  sb.write_string(",\"tempos\":[")
  let mut first_tempo = true
  for trk in midi.tracks {
    for ev in trk.events {
      if ev.kind is Tempo(us) {
        if !first_tempo {
          sb.write_char(',')
        }
        first_tempo = false
        sb.write_string("{\"tick\":")
        write_int(sb, ev.tick)
        sb.write_string(",\"us_per_quarter\":")
        write_int(sb, us)
        sb.write_char('}')
      }
    }
  }
  sb.write_char(']')

  sb.write_string(",\"tracks\":")
  sb.write_string(tracks_sb.to_string())
  sb.write_char('}')
  sb.to_string()
}

///|
#export_name("abc_reset_input")
pub fn abc_reset_input() -> Unit {
  input_sb.reset()
  output_error.val = b""
}

///|
#export_name("abc_push_input_char")
pub fn abc_push_input_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    input_sb.write_char(ch)
  }
}

///|
/// Compile the buffered ABC text into both SMF `.mid` bytes and playback JSON.
/// `flags_mask`: bit 0 = `beat_stress`, bit 1 = `permissive` (`!strict`).
#export_name("abc_compile")
pub fn abc_compile(
  tune_index : Int32,
  default_program : Int32,
  gchord_program : Int32,
  default_velocity : Int32,
  normal_gate_percent : Int32,
  global_transpose : Int32,
  gchord_on : Int32,
  flags_mask : Int32,
) -> Int32 {
  let source = input_sb.to_string()
  let beat_stress = (flags_mask & 1) != 0
  let strict = (flags_mask & 2) == 0
  let tunes = @abc2midi.parse_abc_all(source, strict~) catch {
    err => return set_error("\{err}")
  }
  if tunes.length() == 0 {
    return set_error("No ABC tune found in editor")
  }
  let idx = tune_index.clamp(min=0, max=tunes.length() - 1)
  let midi = @abc2midi.compile_tune_to_midi(
    tunes[idx],
    default_program~,
    gchord_program~,
    default_velocity~,
    normal_gate_percent~,
    global_transpose~,
    gchord=gchord_on != 0,
    beat_stress~,
  ) catch {
    err => return set_error("\{err}")
  }
  output_midi.val = midi.to_bytes()
  output_json.val = @utf8.encode(build_playback_json_string(tunes, idx, midi))
  output_error.val = b""
  0
}

///|
#export_name("abc_get_midi_len")
pub fn abc_get_midi_len() -> Int32 {
  output_midi.val.length()
}

///|
#export_name("abc_get_midi_byte")
pub fn abc_get_midi_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_midi.val.length() {
    output_midi.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("abc_get_json_len")
pub fn abc_get_json_len() -> Int32 {
  output_json.val.length()
}

///|
#export_name("abc_get_json_byte")
pub fn abc_get_json_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_json.val.length() {
    output_json.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("abc_get_error_len")
pub fn abc_get_error_len() -> Int32 {
  output_error.val.length()
}

///|
#export_name("abc_get_error_byte")
pub fn abc_get_error_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_error.val.length() {
    output_error.val[index].to_int()
  } else {
    0
  }
}
