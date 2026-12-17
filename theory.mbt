///|
/// Seven diatonic pitch classes in standard Western music notation.
#derive(Debug, Eq, Hash, ToJson)
pub(all) enum DiatonicStep {
  C
  D
  E
  F
  G
  A
  B
}

///|
/// Zero-based index `0..6` for `C..B`.
pub fn DiatonicStep::index(self : DiatonicStep) -> Int32 {
  match self {
    C => 0
    D => 1
    E => 2
    F => 3
    G => 4
    A => 5
    B => 6
  }
}

///|
/// Semitone offset above C within an octave.
pub fn DiatonicStep::semitone_offset(self : DiatonicStep) -> Int32 {
  match self {
    C => 0
    D => 2
    E => 4
    F => 5
    G => 7
    A => 9
    B => 11
  }
}

///|
/// Position on the circle of fifths relative to C (`F = -1`, `C = 0`, `G = 1`, ...).
pub fn DiatonicStep::fifths_index(self : DiatonicStep) -> Int32 {
  match self {
    F => -1
    C => 0
    G => 1
    D => 2
    A => 3
    E => 4
    B => 5
  }
}

///|
/// Parse an ABC pitch letter into `(step, base_octave)`, where `C..B` is octave 4
/// (Middle C = C4 = MIDI 60) and `c..b` is octave 5 (c5 = MIDI 72).
pub fn DiatonicStep::from_abc_char(ch : Char) -> (DiatonicStep, Int32)? {
  match ch {
    'C' => Some((C, 4))
    'D' => Some((D, 4))
    'E' => Some((E, 4))
    'F' => Some((F, 4))
    'G' => Some((G, 4))
    'A' => Some((A, 4))
    'B' => Some((B, 4))
    'c' => Some((C, 5))
    'd' => Some((D, 5))
    'e' => Some((E, 5))
    'f' => Some((F, 5))
    'g' => Some((G, 5))
    'a' => Some((A, 5))
    'b' => Some((B, 5))
    _ => None
  }
}

///|
/// Accidental prefix in ABC notation (`__`, `_`, `=`, `^`, `^^`, plus microtones `^/`, `_/`, `^3/2`, `_3/2`).
/// `quarters` stores the pitch offset in quarter-tones (`-4..+4`, where `2` = +1 semitone = 100 cents,
/// `1` = +50 cents quarter-tone sharp).
#derive(Debug, Eq, ToJson)
pub(all) enum Accidental {
  DoubleFlat
  ThreeQuarterFlat
  Flat
  QuarterFlat
  Natural
  QuarterSharp
  Sharp
  ThreeQuarterSharp
  DoubleSharp
}

///|
/// Nearest integer semitone shift associated with an accidental (excluding fractional quarter-tone bend).
pub fn Accidental::semitones(self : Accidental) -> Int32 {
  match self {
    DoubleFlat => -2
    ThreeQuarterFlat => -1
    Flat => -1
    QuarterFlat => 0
    Natural => 0
    QuarterSharp => 0
    Sharp => 1
    ThreeQuarterSharp => 1
    DoubleSharp => 2
  }
}

///|
/// Exact quarter-tone shift (`-4..+4`, where `1` = 50 cents).
pub fn Accidental::quarter_tones(self : Accidental) -> Int32 {
  match self {
    DoubleFlat => -4
    ThreeQuarterFlat => -3
    Flat => -2
    QuarterFlat => -1
    Natural => 0
    QuarterSharp => 1
    Sharp => 2
    ThreeQuarterSharp => 3
    DoubleSharp => 4
  }
}

///|
/// Fractional pitch-bend offset in MIDI 14-bit pitch-bend units around `8192`
/// assuming standard GM `±2` semitones (`4096` units per semitone, `2048` per quarter-tone).
pub fn Accidental::pitch_bend_value(self : Accidental) -> Int32 {
  let rem_quarters = self.quarter_tones() - self.semitones() * 2
  (8192 + rem_quarters * 2048).clamp(min=0, max=16383)
}

///|
/// Diatonic church/major/minor modes supported in ABC `K:` fields.
#derive(Debug, Eq, ToJson)
pub(all) enum Mode {
  Major
  Minor
  Dorian
  Phrygian
  Lydian
  Mixolydian
  Locrian
}

///|
/// Circle-of-fifths shift from the parallel major tonic to the relative major key.
pub fn Mode::fifths_offset(self : Mode) -> Int32 {
  match self {
    Major => 0
    Lydian => 1
    Mixolydian => -1
    Dorian => -2
    Minor => -3
    Phrygian => -4
    Locrian => -5
  }
}

///|
/// Whether the mode is minor-third based (used for SMF key signature metadata).
pub fn Mode::is_minor_like(self : Mode) -> Bool {
  match self {
    Minor | Dorian | Phrygian | Locrian => true
    Major | Lydian | Mixolydian => false
  }
}

///|
/// Key signature with precomputed per-step semitone alterations for `C..B`.
#derive(Debug, Eq, ToJson)
pub struct KeySignature {
  tonic : DiatonicStep
  tonic_accidental : Int32
  mode : Mode
  fifths : Int32
  is_none : Bool
  step_alterations : Array[Int32]
}

///|
fn build_step_alterations(fifths : Int32) -> Array[Int32] {
  let alts : Array[Int32] = [0, 0, 0, 0, 0, 0, 0]
  let sharp_order : Array[DiatonicStep] = [F, C, G, D, A, E, B]
  let flat_order : Array[DiatonicStep] = [B, E, A, D, G, C, F]
  if fifths > 0 {
    for i in 0..<fifths {
      let step = sharp_order[i % 7]
      alts[step.index()] += 1
    }
  } else if fifths < 0 {
    let count = -fifths
    for i in 0..<count {
      let step = flat_order[i % 7]
      alts[step.index()] -= 1
    }
  }
  alts
}

///|
/// Construct a `KeySignature` from tonic, accidental (`-1`, `0`, `+1`), and mode.
pub fn KeySignature::new(
  tonic : DiatonicStep,
  tonic_accidental~ : Int32 = 0,
  mode~ : Mode = Major,
) -> KeySignature {
  let fifths = tonic.fifths_index() +
    tonic_accidental * 7 +
    mode.fifths_offset()
  {
    tonic,
    tonic_accidental,
    mode,
    fifths,
    is_none: false,
    step_alterations: build_step_alterations(fifths),
  }
}

///|
/// Default key signature: C major.
pub fn KeySignature::c_major() -> KeySignature {
  KeySignature::new(C)
}

///|
/// Empty key signature (`K:none`).
pub fn KeySignature::none() -> KeySignature {
  {
    tonic: C,
    tonic_accidental: 0,
    mode: Major,
    fifths: 0,
    is_none: true,
    step_alterations: [0, 0, 0, 0, 0, 0, 0],
  }
}

///|
/// Return a copy of `self` with an explicit per-step accidental override (e.g. `K:Dm ^c`).
pub fn KeySignature::with_explicit_accidental(
  self : KeySignature,
  step : DiatonicStep,
  acc : Accidental,
) -> KeySignature {
  let alts = self.step_alterations.copy()
  alts[step.index()] = acc.semitones()
  { ..self, step_alterations: alts, }
}

///|
/// Key-signature alteration (`-2..+2` semitones) for a diatonic step.
pub fn KeySignature::alteration_for(
  self : KeySignature,
  step : DiatonicStep,
) -> Int32 {
  self.step_alterations[step.index()]
}

///|
/// Clamped SMF fifths count (`-7..+7`) for MIDI Key Signature meta events.
pub fn KeySignature::midi_fifths(self : KeySignature) -> Int32 {
  if self.fifths < -7 {
    -7
  } else if self.fifths > 7 {
    7
  } else {
    self.fifths
  }
}

///|
/// Time signature (`num / den`), or free meter when `is_free` is true.
#derive(Debug, Eq, ToJson)
pub struct Meter {
  num : Int32
  den : Int32
  is_free : Bool
}

///|
/// Common time `4/4`.
pub fn Meter::common() -> Meter {
  { num: 4, den: 4, is_free: false, }
}

///|
/// Cut time `2/2` (`C|`).
pub fn Meter::cut() -> Meter {
  { num: 2, den: 2, is_free: false, }
}

///|
/// Free meter (`M:none`), treated as `4/4` for MIDI metadata.
pub fn Meter::free() -> Meter {
  { num: 4, den: 4, is_free: true, }
}

///|
/// Duration of one full measure as a fraction of a whole note.
pub fn Meter::measure_length(self : Meter) -> Rat {
  Rat::from_ints(self.num, self.den)
}

///|
/// ABC 2.1 default unit note length `L:` derived from meter:
/// `< 3/4` -> `1/16`, `>= 3/4` or `M:none` -> `1/8`.
pub fn Meter::default_unit_length(self : Meter) -> Rat {
  if !self.is_free && self.num * 4 < self.den * 3 {
    Rat::from_ints(1, 16)
  } else {
    Rat::from_ints(1, 8)
  }
}

///|
/// Whether the meter is compound (`6/8`, `9/8`, `12/8`, etc.), affecting ABC tuplet defaults.
pub fn Meter::is_compound(self : Meter) -> Bool {
  self.den == 8 && self.num >= 6 && self.num % 3 == 0
}

///|
/// Tempo specification: `bpm` beats per minute where each beat has whole-note fraction `beat_unit`.
#derive(Debug, Eq, ToJson)
pub struct Tempo {
  beat_unit : Rat
  bpm : Int32
  label : String?
}

///|
/// Default tempo: `1/4 = 120` BPM (500,000 microseconds per quarter note).
pub fn Tempo::default() -> Tempo {
  { beat_unit: Rat::from_ints(1, 4), bpm: 120, label: None, }
}

///|
/// Convert tempo into MIDI microseconds per quarter note (`FF 51 03`).
pub fn Tempo::microseconds_per_quarter(self : Tempo) -> Int32 {
  if self.bpm <= 0 || !self.beat_unit.is_positive() {
    return 500_000
  }
  let numer = 15_000_000L * self.beat_unit.den
  let denom = self.bpm.to_int64() * self.beat_unit.num
  let us = (numer + denom / 2L) / denom
  if us <= 0L {
    1
  } else if us > 0xFF_FFFFL {
    0xFF_FFFF
  } else {
    us.to_int()
  }
}

///|
/// Map a written ABC pitch `(step, octave, accidental)` on a `clef=perc` percussion staff
/// to a General MIDI Channel 10 drum note number (`35..81`), honoring optional `drummap` overrides.
pub fn default_percussion_midi_pitch(
  step : DiatonicStep,
  octave : Int32,
  accidental : Accidental?,
) -> Int32 {
  let is_sharp = match accidental {
    Some(Sharp | DoubleSharp | QuarterSharp | ThreeQuarterSharp) => true
    _ => false
  }
  match (step, octave, is_sharp) {
    // Low bass drums
    (C, 3, _) | (D, 3, _) | (E, 3, _) => 35 // Acoustic Bass Drum
    (F, 4, _) | (C, 4, _) | (F, 3, _) => 36 // Bass Drum 1
    // Side stick & Snare
    (C, 5, true) => 37 // Side Stick
    (C, 5, false) | (E, 4, _) => 38 // Acoustic Snare
    (D, 4, true) => 39 // Hand Clap
    (E, 5, false) => 40 // Electric Snare
    // Toms
    (G, 4, false) | (A, 3, _) => 41 // Low Floor Tom
    (A, 4, false) => 45 // Low Tom
    (B, 4, false) => 47 // Low-Mid Tom
    (D, 5, false) => 48 // Hi-Mid Tom
    (F, 5, false) => 50 // High Tom
    // Hi-Hats
    (G, 5, true) | (G, 4, true) => 42 // Closed Hi-Hat
    (D, 4, false) => 44 // Pedal Hi-Hat
    (A, 5, true) => 46 // Open Hi-Hat
    // Cymbals & Auxiliary
    (A, 5, false) | (C, 6, true) => 49 // Crash Cymbal 1
    (F, 5, true) | (G, 5, false) => 51 // Ride Cymbal 1
    (B, 5, true) => 53 // Ride Bell
    (B, 5, false) => 56 // Cowbell
    _ => compute_midi_pitch(step, octave, 0).clamp(min=35, max=81)
  }
}

///|
/// Compute clamped MIDI note number `0..127` from diatonic step, octave, semitone alteration,
/// and optional transposition in semitones.
pub fn compute_midi_pitch(
  step : DiatonicStep,
  octave : Int32,
  alteration : Int32,
  transpose~ : Int32 = 0,
) -> Int32 {
  let raw = (octave + 1) * 12 + step.semitone_offset() + alteration + transpose
  if raw < 0 {
    0
  } else if raw > 127 {
    127
  } else {
    raw
  }
}
