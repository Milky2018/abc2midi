///|
fn pitches_of_voice(
  midi : @abc2midi.MidiFile,
  voice_track_idx : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for n in midi.tracks[voice_track_idx].notes {
    out.push(n.pitch)
  }
  out
}

///|
fn durations_of_voice(
  midi : @abc2midi.MidiFile,
  voice_track_idx : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for n in midi.tracks[voice_track_idx].notes {
    out.push(n.duration_ticks)
  }
  out
}

///|
test "pitches, octaves, and circle-of-fifths key signatures" {
  let octaves_abc =
    #|K:C
    #|C,, C, C c c' c'' |
  let m1 = @abc2midi.compile_abc_to_midi(octaves_abc)
  assert_eq(pitches_of_voice(m1, 1), [36, 48, 60, 72, 84, 96])

  // G major (F#), Bb major (Bb, Eb), E Dorian (F#, C#), F# minor (F#, C#, G#)
  let g_maj = @abc2midi.compile_abc_to_midi("K:G\nF G B c |")
  assert_eq(pitches_of_voice(g_maj, 1), [66, 67, 71, 72])

  let bb_maj = @abc2midi.compile_abc_to_midi("K:Bb\nB, C D E |")
  assert_eq(pitches_of_voice(bb_maj, 1), [58, 60, 62, 63])

  let e_dor = @abc2midi.compile_abc_to_midi("K:Edor\nE F G A B c d |")
  assert_eq(pitches_of_voice(e_dor, 1), [64, 66, 67, 69, 71, 73, 74])

  // Explicit harmonic minor accidental in K: field (`K:Dm ^c`)
  let d_harm_min = @abc2midi.compile_abc_to_midi("K:Dm ^c\nD E F G A B c d |")
  assert_eq(pitches_of_voice(d_harm_min, 1), [62, 64, 65, 67, 69, 70, 73, 74])
}

///|
test "bar-local accidental memory, octave scoping, and barline reset" {
  let abc =
    #|M:4/4
    #|L:1/4
    #|K:G
    #|=F F ^c c | F c | ^F f F f |
  let midi = @abc2midi.compile_abc_to_midi(abc)
  // Bar 1: =F (65), F remembers 65, ^c (73), c remembers 73
  // Bar 2: reset to G major -> F is F#4 (66), c is C5 (72)
  // Bar 3: ^F (66), f in octave 5 is unaffected and uses G major f#5 (78);
  //        let's test in K:C for strict octave scoping too:
  assert_eq(pitches_of_voice(midi, 1), [65, 65, 73, 73, 66, 72, 66, 78, 66, 78])

  let oct_scope = @abc2midi.compile_abc_to_midi("K:C\n^F f F | F |")
  assert_eq(pitches_of_voice(oct_scope, 1), [66, 77, 66, 65])
}

///|
test "meter default L, durations, broken rhythms, tuplets, and multi-measure rests" {
  // M:2/4 (< 3/4) defaults L: to 1/16 (120 ticks at 480 PPQ)
  let m_short = @abc2midi.compile_abc_to_midi("M:2/4\nK:C\nC D E F |")
  assert_eq(durations_of_voice(m_short, 1), [120, 120, 120, 120])

  // M:4/4 (>= 3/4) defaults L: to 1/8 (240 ticks at 480 PPQ)
  let m_common = @abc2midi.compile_abc_to_midi(
    "M:4/4\nK:C\nC2 C/ C// C3/2 | Z2 | G4 |",
  )
  assert_eq(durations_of_voice(m_common, 1), [480, 120, 60, 360, 960])
  // Z2 in 4/4 advances 2 full bars = 2 * 1920 = 3840 ticks after the first 1020 ticks
  assert_eq(m_common.tracks[1].notes[4].start_tick, 1020 + 3840)

  // Broken rhythms: `>` (3/2, 1/2), `>>` (7/4, 1/4), `<` (1/2, 3/2) with L:1/4 (480 ticks)
  let broken = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC > D E >> F | G < A B2 |",
  )
  assert_eq(durations_of_voice(broken, 1), [720, 240, 840, 120, 240, 720, 960])

  // Tuplets: (3CDE in L:1/8 -> 3 notes in time of 2 eighths (480 ticks total -> 160 each)
  // Plus (7:4:7 septuplet verifying zero cumulative rational drift!
  let tuplets = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/8\nK:C\n(3CDE (7:4:7CDEFGAB c2 |",
  )
  let notes = tuplets.tracks[1].notes
  assert_eq(
    [notes[0].duration_ticks, notes[1].duration_ticks, notes[2].duration_ticks],
    [160, 160, 160],
  )
  // Final note `c2` must start at exact tick 480 + 960 = 1440 despite 7-tuplet!
  assert_eq(notes[10].start_tick, 1440)
  assert_eq(notes[10].duration_ticks, 480)
}

///|
test "ties across bars, cross-bar accidental carry, chords, and grace notes" {
  // Multi-bar tie + cross-bar accidental tie (`^F2- | F2` in C major keeps F#4 = 66)
  let ties = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC2- C2- | C2 ^F2- | F2 G2 |",
  )
  let t_notes = ties.tracks[1].notes
  assert_eq(t_notes.length(), 3)
  assert_eq(
    (t_notes[0].pitch, t_notes[0].start_tick, t_notes[0].duration_ticks),
    (60, 0, 2880),
  )
  assert_eq(
    (t_notes[1].pitch, t_notes[1].start_tick, t_notes[1].duration_ticks),
    (66, 2880, 1920),
  )
  assert_eq(
    (t_notes[2].pitch, t_notes[2].start_tick, t_notes[2].duration_ticks),
    (67, 4800, 960),
  )

  // Partial chord tie `[CE-G]2 [B,EG]2` -> E4 sustains across both chords (1920 ticks), outer voices re-strike
  let chord_tie = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n[CE-G]2 [B,EG]2 |",
  )
  let c_notes = chord_tie.tracks[1].notes
  assert_eq(c_notes.length(), 5)
  let mut sustained_e = 0
  for n in c_notes {
    if n.pitch == 64 && n.start_tick == 0 && n.duration_ticks == 1920 {
      sustained_e += 1
    }
  }
  assert_eq(sustained_e, 1)

  // Grace notes `{g}A2 B2` keep barline phase-locked at tick 960 for `B2`
  let grace = @abc2midi.compile_abc_to_midi("M:4/4\nL:1/4\nK:C\n{g}A2 B2 |")
  let g_notes = grace.tracks[1].notes
  assert_eq(g_notes.length(), 3)
  assert_eq(g_notes[0].pitch, 79)
  assert_eq(g_notes[1].pitch, 69)
  assert_eq(g_notes[2].pitch, 71)
  assert_eq(g_notes[2].start_tick, 960)
}

///|
test "repeats, double repeat ::, and 1st/2nd/3rd volta endings" {
  // Simple repeat + double repeat `::`
  let rep1 = @abc2midi.compile_abc_to_midi("L:1/4\nK:C\nC :: D :|")
  assert_eq(pitches_of_voice(rep1, 1), [60, 60, 62, 62])

  // 1st and 2nd endings `|: C |1 D :|2 E |]` -> C D C E
  let rep2 = @abc2midi.compile_abc_to_midi("L:1/4\nK:C\n|: C |1 D :|2 E |]")
  assert_eq(pitches_of_voice(rep2, 1), [60, 62, 60, 64])

  // Compound endings `|: C |1,3 D :|2 E :| F` -> C D C E C D F
  let rep3 = @abc2midi.compile_abc_to_midi(
    "L:1/4\nK:C\n|: C |1,3 D :|2 E :| F |]",
  )
  assert_eq(pitches_of_voice(rep3, 1), [60, 62, 60, 64, 60, 62, 65])
}

///|
test "multi-voice synchronization, GM channels skipping channel 9, and SMF binary round-trip" {
  // Create 11 voices without explicit channels and verify none is assigned GM drum channel 9
  let sb = StringBuilder()
  sb.write_string("X:1\nT:Eleven Voices\nM:4/4\nL:1/4\n")
  for i in 1..<=11 {
    sb.write_string("V:\{i} program=\{i}\n")
  }
  sb.write_string("K:C\n")
  for i in 1..<=11 {
    sb.write_string("[V:\{i}] C D E F |\n")
  }
  let multi = @abc2midi.compile_abc_to_midi(sb.to_string())
  assert_eq(multi.tracks.length(), 12)
  for t_idx in 1..<=11 {
    let ch = multi.tracks[t_idx].channel.unwrap()
    assert_true(ch != 9)
  }

  let bytes = multi.to_bytes()
  let summary = @abc2midi.inspect_midi_bytes(bytes)
  assert_eq(summary.format, 1)
  assert_eq(summary.track_count, 12)
  assert_eq(summary.ticks_per_quarter, 480)
  assert_eq(summary.note_on_count, 44)
  assert_eq(summary.note_off_count, 44)
  assert_eq(summary.total_ticks, 1920)
}

///|
test "error reporting on malformed ABC and invalid MIDI binary" {
  try @abc2midi.compile_abc_to_midi("K:C\n[CEG") catch {
    ParseError(line~, message~) => {
      assert_eq(line, 2)
      assert_true(message.contains("Unclosed chord"))
    }
    _ => fail("Expected ParseError")
  } noraise {
    _ => fail("Expected unclosed chord to raise ParseError")
  }

  try @abc2midi.inspect_midi_bytes(b"NOT_A_MIDI_FILE") catch {
    InvalidMidiError(message~) => assert_true(message.contains("MThd"))
    _ => fail("Expected InvalidMidiError")
  } noraise {
    _ => fail("Expected invalid MIDI bytes to raise InvalidMidiError")
  }
}
