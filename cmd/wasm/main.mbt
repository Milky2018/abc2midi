///|
let input_buf : @buffer.Buffer = @buffer.Buffer(capacity=4096)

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
fn build_playback_json(
  tunes : Array[@abc2midi.AbcTune],
  selected_idx : Int32,
  midi : @abc2midi.MidiFile,
) -> Json {
  let tune = tunes[selected_idx]
  let tune_items : Array[Json] = []
  for idx, t in tunes {
    let item : Map[String, Json] = Map::from_array([
      ("index", Json::number(idx.to_double())),
      ("reference", Json::number(t.reference.to_double())),
      ("title", Json::string(t.title())),
      ("meter", Json::string("\{t.meter.num}/\{t.meter.den}")),
      ("voices", Json::number(t.voices.length().to_double())),
    ])
    tune_items.push(Json::object(item))
  }

  let tempos : Array[Json] = []
  for trk in midi.tracks {
    for ev in trk.events {
      if ev.kind is Tempo(us) {
        let obj : Map[String, Json] = Map::from_array([
          ("tick", Json::number(ev.tick.to_double())),
          ("us_per_quarter", Json::number(us.to_double())),
        ])
        tempos.push(Json::object(obj))
      }
    }
  }

  let perf_tracks : Array[Json] = []
  let mut total_notes = 0
  let mut min_pitch = 127
  let mut max_pitch = 0

  for t_idx in 1..<midi.tracks.length() {
    let trk = midi.tracks[t_idx]
    let note_arr : Array[Json] = []
    for n in trk.notes {
      total_notes += 1
      if n.pitch < min_pitch {
        min_pitch = n.pitch
      }
      if n.pitch > max_pitch {
        max_pitch = n.pitch
      }
      let n_obj : Map[String, Json] = Map::from_array([
        ("start_tick", Json::number(n.start_tick.to_double())),
        ("duration_ticks", Json::number(n.duration_ticks.to_double())),
        ("pitch", Json::number(n.pitch.to_double())),
        ("velocity", Json::number(n.velocity.to_double())),
        ("channel", Json::number(n.channel.to_double())),
      ])
      note_arr.push(Json::object(n_obj))
    }
    let trk_obj : Map[String, Json] = Map::from_array([
      ("name", Json::string(trk.name)),
      ("channel", Json::number(trk.channel.unwrap_or(0).to_double())),
      ("program", Json::number(trk.program.unwrap_or(0).to_double())),
      ("note_count", Json::number(trk.notes.length().to_double())),
      ("notes", Json::array(note_arr)),
    ])
    perf_tracks.push(Json::object(trk_obj))
  }

  if total_notes == 0 {
    min_pitch = 60
    max_pitch = 72
  }

  let root : Map[String, Json] = Map::from_array([
    ("title", Json::string(tune.title())),
    ("composer", Json::string(tune.composer.unwrap_or(""))),
    ("meter", Json::string("\{tune.meter.num}/\{tune.meter.den}")),
    ("unit_length", Json::string("\{tune.unit_length}")),
    ("bpm", Json::number(tune.tempo.bpm.to_double())),
    ("ticks_per_quarter", Json::number(midi.ticks_per_quarter.to_double())),
    ("total_ticks", Json::number(midi.total_ticks().to_double())),
    ("duration_seconds", Json::number(midi.duration_seconds())),
    ("total_notes", Json::number(total_notes.to_double())),
    ("min_pitch", Json::number(min_pitch.to_double())),
    ("max_pitch", Json::number(max_pitch.to_double())),
    ("midi_byte_length", Json::number(output_midi.val.length().to_double())),
    ("tunes", Json::array(tune_items)),
    ("tempos", Json::array(tempos)),
    ("tracks", Json::array(perf_tracks)),
  ])
  Json::object(root)
}

///|
/// Clear the UTF-8 input buffer before streaming a new ABC score from JavaScript.
#export_name("abc_reset_input")
pub fn abc_reset_input() -> Unit {
  input_buf.reset()
  output_error.val = b""
}

///|
/// Append one UTF-8 byte (`0..255`) to the ABC input buffer.
#export_name("abc_push_input_byte")
pub fn abc_push_input_byte(byte_val : Int32) -> Unit {
  input_buf.write_byte((byte_val & 0xFF).to_byte())
}

///|
/// Compile the buffered ABC text into both SMF `.mid` bytes and playback JSON.
/// Returns `0` on success, or `1` on error (read message via `abc_get_error_*`).
#export_name("abc_compile")
pub fn abc_compile(
  tune_index : Int32,
  default_program : Int32,
  gchord_program : Int32,
  default_velocity : Int32,
  normal_gate_percent : Int32,
  global_transpose : Int32,
  gchord_on : Int32,
  beat_stress_on : Int32,
) -> Int32 {
  let raw_bytes = input_buf.to_bytes()
  let source = @utf8.decode(raw_bytes) catch {
    _ => return set_error("Input is not valid UTF-8 text")
  }
  let tunes = @abc2midi.parse_abc_all(source) catch {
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
    beat_stress=beat_stress_on != 0,
  ) catch {
    err => return set_error("\{err}")
  }
  output_midi.val = midi.to_bytes()
  let payload = build_playback_json(tunes, idx, midi)
  output_json.val = @utf8.encode(payload.stringify())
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
