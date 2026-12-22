///|
/// Compile an ABC notation string into an in-memory `MidiFile`.
///
/// Use `tune_index` (`0`-based) to select a specific tune from a multi-tune `.abc` file,
/// and set `strict=false` for permissive recovery on non-standard wild ABC scores.
///
/// # Example
/// ```mbt check
/// test {
///   let abc =
///     #|X:1
///     #|T:C Major Triad
///     #|M:4/4
///     #|L:1/4
///     #|K:C
///     #|C E G [CEG] |
///   let midi = @abc2midi.compile_abc_to_midi(abc)
///   inspect(midi.tracks.length(), content="2")
///   inspect(midi.tracks[1].notes.length(), content="6")
/// }
/// ```
pub fn compile_abc_to_midi(
  source : String,
  tune_index~ : Int32 = 0,
  ticks_per_quarter~ : Int32 = 480,
  default_program~ : Int32 = 0,
  default_velocity~ : Int32 = 80,
  global_transpose~ : Int32 = 0,
  gchord~ : Bool = true,
  gchord_program~ : Int32 = 0,
  beat_stress~ : Bool = true,
  normal_gate_percent~ : Int32 = 92,
  tuning_hz~ : Double = 440.0,
  strict~ : Bool = true,
) -> MidiFile raise AbcError {
  let tunes = parse_abc_all(source, strict~)
  if tunes.length() == 0 {
    raise ParseError(line=1, message="No ABC tune found in input")
  }
  guard tunes.get(tune_index) is Some(tune) else {
    raise CompileError(
      message="Tune index \{tune_index} out of range (found \{tunes.length()} tunes)",
    )
  }
  compile_tune_to_midi(
    tune,
    ticks_per_quarter~,
    default_program~,
    default_velocity~,
    global_transpose~,
    gchord~,
    gchord_program~,
    beat_stress~,
    normal_gate_percent~,
    tuning_hz~,
  )
}

///|
/// Compile an ABC notation string directly into Standard MIDI File (`.mid`) binary bytes.
///
/// # Example
/// ```mbt check
/// test {
///   let bytes = @abc2midi.compile_abc_to_midi_bytes("K:C\nC D E F | G4 |")
///   let summary = @abc2midi.inspect_midi_bytes(bytes)
///   inspect(summary.note_on_count, content="5")
///   inspect(summary.note_off_count, content="5")
/// }
/// ```
pub fn compile_abc_to_midi_bytes(
  source : String,
  tune_index~ : Int32 = 0,
  ticks_per_quarter~ : Int32 = 480,
  default_program~ : Int32 = 0,
  default_velocity~ : Int32 = 80,
  global_transpose~ : Int32 = 0,
  gchord~ : Bool = true,
  gchord_program~ : Int32 = 0,
  beat_stress~ : Bool = true,
  normal_gate_percent~ : Int32 = 92,
  tuning_hz~ : Double = 440.0,
  running_status~ : Bool = false,
  format0~ : Bool = false,
  strict~ : Bool = true,
) -> Bytes raise AbcError {
  let midi = compile_abc_to_midi(
    source,
    tune_index~,
    ticks_per_quarter~,
    default_program~,
    default_velocity~,
    global_transpose~,
    gchord~,
    gchord_program~,
    beat_stress~,
    normal_gate_percent~,
    tuning_hz~,
    strict~,
  )
  let target_midi = if format0 { midi.to_format0() } else { midi }
  target_midi.to_bytes(running_status~)
}

///|
/// Compile an ABC notation string directly into 16-bit Stereo Linear PCM `.wav` audio bytes.
pub fn compile_abc_to_wav_bytes(
  source : String,
  tune_index~ : Int32 = 0,
  sample_rate~ : Int32 = 44100,
  default_program~ : Int32 = 0,
  default_velocity~ : Int32 = 80,
  global_transpose~ : Int32 = 0,
  gchord~ : Bool = true,
  gchord_program~ : Int32 = 0,
  beat_stress~ : Bool = true,
  normal_gate_percent~ : Int32 = 92,
  tuning_hz~ : Double = 440.0,
  strict~ : Bool = true,
) -> Bytes raise AbcError {
  let midi = compile_abc_to_midi(
    source,
    tune_index~,
    default_program~,
    default_velocity~,
    global_transpose~,
    gchord~,
    gchord_program~,
    beat_stress~,
    normal_gate_percent~,
    tuning_hz~,
    strict~,
  )
  midi.to_wav_bytes(sample_rate~)
}
