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
/// Mid-tune context changes inside a voice stream.
#derive(Debug, Eq, ToJson)
pub(all) enum InlineField {
  Key(KeySignature, transpose~ : Int32?)
  Meter(Meter)
  UnitLength(Rat)
  Tempo(Tempo)
  MidiProgram(Int32)
  MidiChannel(Int32)
  MidiTranspose(Int32)
  MidiVelocity(Int32)
  GChordEnable(Bool)
  GChordPattern(String)
  GChordProgram(Int32)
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
  ArticulationMark(Articulation)
  OrnamentMark(Ornament)
  BarLine
  RepeatStart
  RepeatEnd
  Ending(Array[Int32])
  Dynamic(Int32)
  Annotation(String)
  Field(InlineField)
}

///|
/// Parsed music stream for a single voice.
#derive(Debug, Eq, ToJson)
pub struct VoiceStream {
  def : VoiceDef
  elements : Array[VoiceElement]
}

///|
/// Parsed ABC tune containing tune-wide headers and one or more voice streams.
#derive(Debug, Eq, ToJson)
pub struct AbcTune {
  reference : Int32
  titles : Array[String]
  composer : String?
  meter : Meter
  unit_length : Rat
  tempo : Tempo
  key : KeySignature
  key_transpose : Int32
  voices : Array[VoiceStream]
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
/// Low-level MIDI event positioned at an absolute tick within a track.
#derive(Debug, Eq, ToJson)
pub(all) enum MidiEventKind {
  TrackName(String)
  Text(String)
  Tempo(Int32)
  TimeSignature(num~ : Int32, den_pow2~ : Int32, clocks_per_click~ : Int32)
  KeySignature(fifths~ : Int32, is_minor~ : Bool)
  ProgramChange(channel~ : Int32, program~ : Int32)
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
/// A compiled MIDI track containing both structured notes and raw events.
#derive(Debug, Eq, ToJson)
pub struct MidiTrack {
  name : String
  channel : Int32?
  program : Int32?
  notes : Array[MidiNote]
  events : Array[MidiEvent]
}

///|
/// Complete Standard MIDI File (Format 1) representation in memory.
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
  tempos_us : Array[Int32]
  programs : Array[Int32]
}
