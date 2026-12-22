///|
/// Errors raised during ABC parsing, compilation, or MIDI binary decoding.
#derive(Debug, Eq)
pub(all) suberror AbcError {
  ParseError(line~ : Int32, message~ : String)
  CompileError(message~ : String)
  InvalidMidiError(message~ : String)
}

///|
pub impl Show for AbcError with fn output(self : AbcError, logger : &Logger) -> Unit {
  match self {
    ParseError(line~, message~) =>
      logger.write_string("ABC parse error at line \{line}: \{message}")
    CompileError(message~) =>
      logger.write_string("ABC compile error: \{message}")
    InvalidMidiError(message~) =>
      logger.write_string("Invalid MIDI error: \{message}")
  }
}

///|
/// Non-fatal diagnostic warning produced during permissive parsing or bar-length linting.
#derive(Debug, Eq, ToJson)
pub struct AbcWarning {
  line : Int32
  col : Int32
  voice_id : String?
  bar_number : Int32?
  message : String
}

///|
pub impl Show for AbcWarning with fn output(self : AbcWarning, logger : &Logger) -> Unit {
  let loc = if self.line > 0 {
    if self.col > 0 {
      "line \{self.line}:\{self.col}"
    } else {
      "line \{self.line}"
    }
  } else {
    ""
  }
  match (loc != "", self.voice_id, self.bar_number) {
    (true, Some(v), Some(bar)) =>
      logger.write_string(
        "Warning [\{loc}, V:\{v}, bar \{bar}]: \{self.message}",
      )
    (false, Some(v), Some(bar)) =>
      logger.write_string("Warning [V:\{v}, bar \{bar}]: \{self.message}")
    (true, Some(v), None) =>
      logger.write_string("Warning [\{loc}, V:\{v}]: \{self.message}")
    (true, None, _) => logger.write_string("Warning [\{loc}]: \{self.message}")
    _ => logger.write_string("Warning: \{self.message}")
  }
}

///|
/// 1-based `(line, col)` source location of a parsed `VoiceElement`.
#derive(Debug, Eq, ToJson)
pub struct SourceSpan {
  line : Int32
  col : Int32
}

///|
/// Written pitch before key-signature / measure-accidental resolution.
#derive(Debug, Eq, ToJson)
pub struct PitchSpec {
  accidental : Accidental?
  step : DiatonicStep
  octave : Int32
}

///|
/// Single written note with relative multiplier against the active unit note length `L:`.
#derive(Debug, Eq, ToJson)
pub struct NoteSpec {
  pitch : PitchSpec
  duration : Rat
  tied : Bool
}

///|
/// Simultaneous chord `[CEG]` with optional outer duration multiplier and chord-wide tie.
#derive(Debug, Eq, ToJson)
pub struct ChordSpec {
  notes : Array[NoteSpec]
  duration : Rat
  tied : Bool
}

///|
/// Broken rhythm operator direction (`>` lengthens left note, `<` lengthens right note).
#derive(Debug, Eq, ToJson)
pub(all) enum BrokenDir {
  DottedLeft
  DottedRight
}

///|
/// ABC tuplet `(p:q:r`: put `p` notes into the time of `q` for the next `r` rhythmic events.
#derive(Debug, Eq, ToJson)
pub struct TupletSpec {
  p : Int32
  q : Int32?
  r : Int32?
}

///|
/// Voice-level configuration declared via `V:` or `%%MIDI` directives.
#derive(Debug, Eq, ToJson)
pub struct VoiceDef {
  id : String
  name : String?
  program : Int32?
  channel : Int32?
  transpose : Int32
  velocity : Int32?
  percussion : Bool
}

///|
/// Construct a default `VoiceDef` for voice `id`.
pub fn VoiceDef::new(id : String) -> VoiceDef {
  {
    id,
    name: None,
    program: None,
    channel: None,
    transpose: 0,
    velocity: None,
    percussion: false,
  }
}

///|
/// Articulation marks modifying a note or chord's gate (sounding duration) or accent.
#derive(Debug, Eq, ToJson)
pub(all) enum Articulation {
  Staccato
  Staccatissimo
  Tenuto
  Accent
  Fermata
}

///|
/// Melodic or harmonic ornaments expanded into expressive note sequences.
#derive(Debug, Eq, ToJson)
pub(all) enum Ornament {
  Trill
  UpperMordent
  LowerMordent
  Turn
  Roll
  Arpeggio
}

///|
/// Continuous dynamic hairpin markers (`!<(! ... !<)!` and `!>(! ... !>)!`).
#derive(Debug, Eq, ToJson)
pub(all) enum HairpinKind {
  CrescendoStart
  CrescendoEnd
  DiminuendoStart
  DiminuendoEnd
}

///|
/// Gradual tempo transition markers (`!rit.!`, `!rall.!`, `!accel.!`, `!atempo!`).
#derive(Debug, Eq, ToJson)
pub(all) enum TempoChangeKind {
  Ritardando
  Accelerando
  ATempo
}

///|
/// Score navigation markers for `D.C.`, `D.S.`, `Segno`, `Fine`, and `Coda` jumps.
#derive(Debug, Eq, ToJson)
pub(all) enum NavKind {
  Segno
  Coda
  Fine
  DaCapo
  DaCapoAlFine
  DaCapoAlCoda
  DalSegno
  DalSegnoAlFine
  DalSegnoAlCoda
}

///|
/// Target channel family for `%%MIDI control` and `%%MIDI pitchbend` directives.
#derive(Debug, Eq, ToJson)
pub(all) enum ControlTarget {
  Voice
  Bass
  Chord
}

///|
/// Mid-tune context changes and C `abc2midi` directives inside a voice stream.
#derive(Debug, Eq, ToJson)
pub(all) enum InlineField {
  Key(KeySignature, transpose~ : Int32?)
  Meter(Meter)
  UnitLength(Rat)
  Tempo(Tempo)
  PartLabel(Char)
  MidiProgram(Int32)
  MidiChannel(Int32)
  MidiTranspose(Int32)
  MidiRTranspose(Int32)
  MidiMiddleC(Int32)
  MidiVelocity(Int32)
  MidiControl(target~ : ControlTarget, controller~ : Int32, value~ : Int32)
  MidiPitchBend(target~ : ControlTarget, value~ : Int32)
  MidiPortamento(Int32)
  MidiDrumMap(pitch~ : PitchSpec, midi_note~ : Int32)
  PercussionMode(Bool)
  GChordEnable(Bool)
  GChordPattern(String)
  GChordProgram(Int32)
  GChordProgramOctave(prog~ : Int32, octave~ : Int32)
  GChordBassProgram(prog~ : Int32, octave~ : Int32)
  GChordBassVol(Int32)
  GChordChordVol(Int32)
  GChordBars(Int32)
  ChordName(name~ : String, intervals~ : Array[Int32])
  DrumEnable(Bool)
  DrumPattern(
    pattern~ : String,
    drums~ : Array[Int32],
    velocities~ : Array[Int32],
  )
  DrumBars(Int32)
  DroneEnable(Bool)
  DroneConfig(
    program~ : Int32,
    pitch1~ : Int32,
    pitch2~ : Int32,
    vel1~ : Int32,
    vel2~ : Int32,
  )
  BeatConfig(a~ : Int32, b~ : Int32, c~ : Int32, n~ : Int32)
  BeatString(String)
  BeatAccents(Bool)
  BeatMod(Int32)
  StressModel(Int32)
  TemperamentLinear(octave_cents~ : Double, fifth_cents~ : Double)
  TemperamentNormal
  GraceFraction(Rat)
  GraceDivider(Int32)
  FermataFixed(Bool)
  ExpandOrnaments(Bool)
  NormalGate(Int32)
}

///|
/// Syntactic element in a voice's ABC body stream.
#derive(Debug, Eq, ToJson)
pub(all) enum VoiceElement {
  Note(NoteSpec)
  Rest(duration~ : Rat, multi_measure~ : Bool)
  Chord(ChordSpec)
  GraceNotes(Array[PitchSpec])
  Tuplet(TupletSpec)
  BrokenRhythm(dir~ : BrokenDir, dots~ : Int32)
  SlurStart
  SlurEnd
  VoiceOverlay
  ArticulationMark(Articulation)
  OrnamentMark(Ornament)
  Hairpin(HairpinKind)
  TempoChange(TempoChangeKind)
  Pedal(Bool)
  NavMarker(NavKind)
  LyricSyllable(String)
  VerseLyric(verse~ : Int32, total_verses~ : Int32, text~ : String)
  BarLine
  RepeatStart
  RepeatEnd
  RepeatEndCount(Int32)
  Ending(Array[Int32])
  Dynamic(Int32)
  Annotation(String)
  Field(InlineField)
}

///|
/// Parsed music stream for a single voice, paired 1-to-1 with `spans` source locations.
#derive(Debug, Eq, ToJson)
pub struct VoiceStream {
  def : VoiceDef
  elements : Array[VoiceElement]
  spans : Array[SourceSpan]
}

///|
/// Parsed ABC tune containing tune-wide headers, optional `P:` part playback order,
/// voice streams, and any non-fatal parse warnings.
#derive(Debug, Eq, ToJson)
pub struct AbcTune {
  reference : Int32
  titles : Array[String]
  composer : String?
  words : Array[String]
  part_order : Array[Char]
  meter : Meter
  unit_length : Rat
  tempo : Tempo
  key : KeySignature
  key_transpose : Int32
  key_percussion : Bool
  voices : Array[VoiceStream]
  warnings : Array[AbcWarning]
}

///|
/// Main title of the tune (first `T:` line, or `"Untitled"`).
pub fn AbcTune::title(self : AbcTune) -> String {
  if self.titles.get(0) is Some(t) && t != "" {
    t
  } else {
    "Untitled"
  }
}

///|
/// Resolved note event on a MIDI timeline.
#derive(Debug, Eq, ToJson)
pub struct MidiNote {
  start_tick : Int32
  duration_ticks : Int32
  channel : Int32
  pitch : Int32
  velocity : Int32
}

///|
/// Timed lyric syllable on a MIDI timeline.
#derive(Debug, Eq, ToJson)
pub struct MidiLyric {
  tick : Int32
  text : String
}

///|
/// Low-level MIDI event positioned at an absolute tick within a track.
#derive(Debug, Eq, ToJson)
pub(all) enum MidiEventKind {
  TrackName(String)
  Text(String)
  Lyric(String)
  Tempo(Int32)
  TimeSignature(num~ : Int32, den_pow2~ : Int32, clocks_per_click~ : Int32)
  KeySignature(fifths~ : Int32, is_minor~ : Bool)
  ProgramChange(channel~ : Int32, program~ : Int32)
  ControlChange(channel~ : Int32, controller~ : Int32, value~ : Int32)
  PitchBend(channel~ : Int32, value~ : Int32)
  NoteOn(channel~ : Int32, pitch~ : Int32, velocity~ : Int32)
  NoteOff(channel~ : Int32, pitch~ : Int32, velocity~ : Int32)
}

///|
/// Timed MIDI event before delta-time encoding.
#derive(Debug, Eq, ToJson)
pub struct MidiEvent {
  tick : Int32
  kind : MidiEventKind
}

///|
/// A compiled MIDI track containing structured notes, lyrics, and raw events.
#derive(Debug, Eq, ToJson)
pub struct MidiTrack {
  name : String
  channel : Int32?
  program : Int32?
  notes : Array[MidiNote]
  lyrics : Array[MidiLyric]
  events : Array[MidiEvent]
}

///|
/// Complete Standard MIDI File (Format 0 or Format 1) representation in memory.
#derive(Debug, Eq, ToJson)
pub struct MidiFile {
  format : Int32
  ticks_per_quarter : Int32
  tracks : Array[MidiTrack]
}

///|
/// Decoded summary of a binary `.mid` file used for verification and CLI `--info`.
#derive(Debug, Eq, ToJson)
pub struct MidiSummary {
  format : Int32
  track_count : Int32
  ticks_per_quarter : Int32
  note_on_count : Int32
  note_off_count : Int32
  total_ticks : Int32
  track_names : Array[String]
  lyrics : Array[String]
  tempos_us : Array[Int32]
  programs : Array[Int32]
}
