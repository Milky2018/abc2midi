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
fn velocities_of_voice(
  midi : @abc2midi.MidiFile,
  voice_track_idx : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for n in midi.tracks[voice_track_idx].notes {
    out.push(n.velocity)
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
  assert_eq(pitches_of_voice(midi, 1), [65, 65, 73, 73, 66, 72, 66, 78, 66, 78])

  let oct_scope = @abc2midi.compile_abc_to_midi("K:C\n^F f F | F |")
  assert_eq(pitches_of_voice(oct_scope, 1), [66, 77, 66, 65])
}

///|
test "meter default L, durations, broken rhythms, tuplets, and multi-measure rests" {
  // M:2/4 (< 3/4) defaults L: to 1/16 (120 ticks at 480 PPQ when gate=100%)
  let m_short = @abc2midi.compile_abc_to_midi(
    "M:2/4\nK:C\nC D E F |",
    normal_gate_percent=100,
  )
  assert_eq(durations_of_voice(m_short, 1), [120, 120, 120, 120])

  // M:4/4 (>= 3/4) defaults L: to 1/8 (240 ticks at 480 PPQ)
  let m_common = @abc2midi.compile_abc_to_midi(
    "M:4/4\nK:C\nC2 C/ C// C3/2 | Z2 | G4 |",
    normal_gate_percent=100,
  )
  assert_eq(durations_of_voice(m_common, 1), [480, 120, 60, 360, 960])
  assert_eq(m_common.tracks[1].notes[4].start_tick, 1020 + 3840)

  // Broken rhythms: `>` (3/2, 1/2), `>>` (7/4, 1/4), `<` (1/2, 3/2) with L:1/4 (480 ticks)
  let broken = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC > D E >> F | G < A B2 |",
    normal_gate_percent=100,
  )
  assert_eq(durations_of_voice(broken, 1), [720, 240, 840, 120, 240, 720, 960])

  // Tuplets: (3CDE in L:1/8 -> 3 notes in time of 2 eighths (480 ticks total -> 160 each)
  // Plus (7:4:7 septuplet verifying zero cumulative rational drift!
  let tuplets = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/8\nK:C\n(3CDE (7:4:7CDEFGAB c2 |",
    normal_gate_percent=100,
  )
  let notes = tuplets.tracks[1].notes
  assert_eq(
    [notes[0].duration_ticks, notes[1].duration_ticks, notes[2].duration_ticks],
    [160, 160, 160],
  )
  assert_eq(notes[10].start_tick, 1440)
  assert_eq(notes[10].duration_ticks, 480)
}

///|
test "ties across bars, cross-bar accidental carry, chords, and grace notes" {
  // Multi-bar tie + cross-bar accidental tie (`^F2- | F2` in C major keeps F#4 = 66)
  let ties = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC2- C2- | C2 ^F2- | F2 G2 |",
    normal_gate_percent=100,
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

  // Partial chord tie `[CE-G]2 [B,EG]2` -> E4 sustains across both chords (1920 ticks)
  let chord_tie = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n[CE-G]2 [B,EG]2 |",
    normal_gate_percent=100,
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
  let rep1 = @abc2midi.compile_abc_to_midi("L:1/4\nK:C\nC :: D :|")
  assert_eq(pitches_of_voice(rep1, 1), [60, 60, 62, 62])

  let rep2 = @abc2midi.compile_abc_to_midi("L:1/4\nK:C\n|: C |1 D :|2 E |]")
  assert_eq(pitches_of_voice(rep2, 1), [60, 62, 60, 64])

  let rep3 = @abc2midi.compile_abc_to_midi(
    "L:1/4\nK:C\n|: C |1,3 D :|2 E :| F |]",
  )
  assert_eq(pitches_of_voice(rep3, 1), [60, 62, 60, 64, 60, 62, 65])
}

///|
test "legato slurs, staccato, portato, staccatissimo, tenuto, and fermata tempo hold" {
  // L:1/4 = 480 ticks, default normal_gate_percent = 92 (442 ticks):
  // (C D E): C & D connect 100% legato (480), E lifts at slur end (442)
  // .F: staccato 50% (240)
  // !wedge!G: staccatissimo 25% (120)
  // !tenuto!A: tenuto 100% (480)
  // (.B .c): B is portato 72% (346), c is slur-end staccato 50% (240)
  let abc =
    #|M:4/4
    #|L:1/4
    #|K:C
    #|(C D E) .F | !wedge!G !tenuto!A (.B .c) |
  let midi = @abc2midi.compile_abc_to_midi(abc)
  assert_eq(durations_of_voice(midi, 1), [
    480, 480, 442, 240, 120, 480, 346, 240,
  ])

  // Fermata stretches real playback duration via conductor tempo hold without shifting ticks
  let plain = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nQ:1/4=120\nK:C\nC4 |",
  )
  let held = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nQ:1/4=120\nK:C\n!fermata!C4 |",
  )
  assert_true(held.duration_seconds() > plain.duration_seconds() + 1.0)
}

///|
test "diatonic trill, mordent, turn, Irish roll, and arpeggiated chord expansion" {
  // In K:G (F#), !trill!E2 must trill between E4 (64) and diatonic F#4 (66), NOT F4 (65),
  // and keep the next note `G2` locked at start_tick = 960!
  let trill_midi = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:G\n!trill!E2 G2 |",
  )
  let tr_notes = trill_midi.tracks[1].notes
  assert_true(tr_notes.length() >= 8)
  assert_eq(tr_notes[0].pitch, 64)
  assert_eq(tr_notes[1].pitch, 66)
  assert_eq(tr_notes[2].pitch, 64)
  let last_note = tr_notes[tr_notes.length() - 1]
  assert_eq(last_note.pitch, 67)
  assert_eq(last_note.start_tick, 960)

  // Authentic 5-note Celtic roll `~G3` in K:G (6/8, L:1/8): G4 -> A4 cut -> G4 -> F#4 tap -> G4
  let roll_midi = @abc2midi.compile_abc_to_midi("M:6/8\nL:1/8\nK:G\n~G3 A3 |")
  assert_eq(pitches_of_voice(roll_midi, 1), [67, 69, 67, 66, 67, 69])

  // Lower mordent `M`, upper mordent `P`, and `!turn!`
  let orn_midi = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nMc Pc !turn!c2 |",
  )
  assert_eq(pitches_of_voice(orn_midi, 1), [
    72, 71, 72, 72, 74, 72, 74, 72, 71, 72,
  ])

  // Arpeggio `!arpeggio![cGEC]2` rolls upward from lowest pitch C4(60)->E4(64)->G4(67)->C5(72)
  let arp_midi = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n!arpeggio![cGEC]2 |",
  )
  let arp_notes = arp_midi.tracks[1].notes
  assert_eq(arp_notes.length(), 4)
  assert_eq(pitches_of_voice(arp_midi, 1), [60, 64, 67, 72])
  assert_true(arp_notes[0].start_tick < arp_notes[1].start_tick)
  assert_true(arp_notes[1].start_tick < arp_notes[2].start_tick)
  assert_true(arp_notes[2].start_tick < arp_notes[3].start_tick)
}

///|
test "metrical beat stress across 4/4, 3/4, 6/8, accents, and pickup anacrusis bars" {
  // 4/4 strong-weak-medium-weak (+12, -3, +6, -3 around base 80) + !accent! (+18)
  let m44 = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC D E F | C !accent!D E F |",
    default_velocity=80,
  )
  assert_eq(velocities_of_voice(m44, 1), [92, 77, 86, 77, 92, 95, 86, 77])

  // 3/4 waltz lilt (+12, -4, -6)
  let m34 = @abc2midi.compile_abc_to_midi(
    "M:3/4\nL:1/4\nK:C\nC D E |",
    default_velocity=80,
  )
  assert_eq(velocities_of_voice(m34, 1), [92, 76, 74])

  // 6/8 compound jig pulse (+12, -4, -4, +5, -4, -4)
  let m68 = @abc2midi.compile_abc_to_midi(
    "M:6/8\nL:1/8\nK:C\nC D E F G A |",
    default_velocity=80,
  )
  assert_eq(velocities_of_voice(m68, 1), [92, 76, 76, 85, 76, 76])

  // Pickup (anacrusis) bar: `G | c2 B2 |` in 4/4 -> `G` is Beat 4 upbeat (77), `c2` is Beat 1 downbeat (92)!
  let pickup = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nG | c2 B2 |",
    default_velocity=80,
  )
  assert_eq(velocities_of_voice(pickup, 1), [77, 92, 86])
}

///|
test "guitar chord parser, smooth voice leading, GChord accompaniment, N.C., and transposition" {
  // Chord symbol parser & non-chord annotation rejection
  let dm7 = @abc2midi.parse_guitar_chord("Dm7").unwrap()
  assert_eq((dm7.root_pc, dm7.bass_pc, dm7.intervals), (2, 2, [0, 3, 7, 10]))
  let slash = @abc2midi.parse_guitar_chord("D/F#").unwrap()
  assert_eq((slash.root_pc, slash.bass_pc), (2, 6))
  assert_true(@abc2midi.parse_guitar_chord("N.C.").unwrap().is_silent)
  assert_true(@abc2midi.parse_guitar_chord("^arco") is None)
  assert_true(@abc2midi.parse_guitar_chord("D.C.") is None)
  assert_true(@abc2midi.parse_guitar_chord("Fine") is None)

  // Smooth voice-led upper voicings in `[55..66]`
  assert_eq(@abc2midi.parse_guitar_chord("C").unwrap().upper_voicing(), [
    55, 60, 64,
  ])
  assert_eq(@abc2midi.parse_guitar_chord("Am").unwrap().upper_voicing(), [
    57, 60, 64,
  ])
  assert_eq(@abc2midi.parse_guitar_chord("F").unwrap().upper_voicing(), [
    57, 60, 65,
  ])
  assert_eq(@abc2midi.parse_guitar_chord("G7").unwrap().upper_voicing(), [
    55, 59, 62, 65,
  ])

  // Full GChord track synthesis with alternating fifth bass, N.C. silence, and transposition
  let lead_sheet =
    #|X:1
    #|T:Lead Sheet
    #|M:4/4
    #|L:1/4
    #|%%MIDI chordprog 24
    #|K:C
    #|"C" E F G A | "G7/B" B c "N.C." d2 |
  let midi = @abc2midi.compile_abc_to_midi(lead_sheet)
  assert_eq(midi.tracks.length(), 3)
  let acc_trk = midi.tracks[2]
  assert_eq(acc_trk.name, "GChord Accompaniment")
  assert_eq(acc_trk.program, Some(24))
  // Bar 1 ("C" fcAc): Beat 1 bass C2 (36), Beat 2 chord [55,60,64], Beat 3 alternating 5th G2 (43), Beat 4 chord [55,60,64]
  // Bar 2 ("G7/B" on beats 1-2, "N.C." on beats 3-4): Beat 1 slash bass B2 (47), Beat 2 G7 chord [55,59,62,65], Beats 3-4 silent!
  assert_eq(acc_trk.notes[0].pitch, 36)
  assert_eq(acc_trk.notes[4].pitch, 43)
  assert_eq(acc_trk.notes[8].pitch, 47)
  // Verify N.C. silenced beats 3-4 of bar 2 (no GChord note starts at or after tick 2880)
  for n in acc_trk.notes {
    assert_true(n.start_tick < 2880)
  }

  // Global transposition shifts BOTH melody and GChord harmony together (+2 semitones: C2 36 -> D2 38)
  let transposed = @abc2midi.compile_abc_to_midi(lead_sheet, global_transpose=2)
  assert_eq(transposed.tracks[2].notes[0].pitch, 38)

  // Disabling gchord omits the accompaniment track
  let no_gc = @abc2midi.compile_abc_to_midi(lead_sheet, gchord=false)
  assert_eq(no_gc.tracks.length(), 2)
}

///|
test "multi-voice synchronization, GM channels skipping channel 9, and SMF binary round-trip" {
  let sb = StringBuilder()
  sb.write_string("X:1\nT:Eleven Voices\nM:4/4\nL:1/4\n")
  for i in 1..<=11 {
    sb.write_string("V:\{i} program=\{i}\n")
  }
  sb.write_string("K:C\n")
  for i in 1..<=11 {
    sb.write_string("[V:\{i}] C D E F |\n")
  }
  let multi = @abc2midi.compile_abc_to_midi(
    sb.to_string(),
    normal_gate_percent=100,
  )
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

///|
test "voice overlay & inside a single measure and barline reunion" {
  let abc =
    #|M:4/4
    #|L:1/4
    #|K:C
    #|c2 d2 & E4 & C,4 | G4 |
  let midi = @abc2midi.compile_abc_to_midi(abc, normal_gate_percent=100)
  let notes = midi.tracks[1].notes
  // 4 notes in bar 1 (C,4 at 0; E4 at 0; c2 at 0; d2 at 960) + G4 at 1920
  assert_eq(notes.length(), 5)
  assert_eq(
    (notes[0].pitch, notes[0].start_tick, notes[0].duration_ticks),
    (48, 0, 1920),
  )
  assert_eq(
    (notes[1].pitch, notes[1].start_tick, notes[1].duration_ticks),
    (64, 0, 1920),
  )
  assert_eq(
    (notes[2].pitch, notes[2].start_tick, notes[2].duration_ticks),
    (72, 0, 960),
  )
  assert_eq(
    (notes[3].pitch, notes[3].start_tick, notes[3].duration_ticks),
    (74, 960, 960),
  )
  assert_eq(
    (notes[4].pitch, notes[4].start_tick, notes[4].duration_ticks),
    (67, 1920, 1920),
  )
}

///|
test "P: part playback order, D.C. al Fine, and D.S. al Coda navigation" {
  // P:(AB)2A -> plays A B A B A
  let parts_abc =
    #|X:1
    #|T:Parts Test
    #|P:(AB)2A
    #|M:4/4
    #|L:1/4
    #|K:C
    #|P:A
    #|C4 |
    #|P:B
    #|G4 |
  let m_parts = @abc2midi.compile_abc_to_midi(parts_abc)
  assert_eq(pitches_of_voice(m_parts, 1), [60, 67, 60, 67, 60])

  // D.C. al Fine: C | D !fine! | E !D.C.alFine! -> C D E C D
  let dc_fine = @abc2midi.compile_abc_to_midi(
    "L:1/4\nK:C\nC | D !fine! | E !D.C.alFine! |",
  )
  assert_eq(pitches_of_voice(dc_fine, 1), [60, 62, 64, 60, 62])

  // D.S. al Coda: C | !segno! D !coda! | E !D.S.alCoda! | !coda! G -> C D E D G
  let ds_coda = @abc2midi.compile_abc_to_midi(
    "L:1/4\nK:C\nC | !segno! D !coda! | E !D.S.alCoda! | !coda! G |",
  )
  assert_eq(pitches_of_voice(ds_coda, 1), [60, 62, 64, 62, 67])
}

///|
test "aligned w: lyrics across ties, melismas, and MidiFile::from_bytes round-trip" {
  let abc =
    #|X:1
    #|T:Lyric Song
    #|M:4/4
    #|L:1/4
    #|K:C
    #|C D E- E | F G A B |
    #|w: Twin-kle star, | how_ I shine!
  let bytes = @abc2midi.compile_abc_to_midi_bytes(abc)
  let decoded = @abc2midi.MidiFile::from_bytes(bytes)
  let lyr = decoded.tracks[1].lyrics
  let texts : Array[String] = []
  let ticks : Array[Int32] = []
  for item in lyr {
    texts.push(item.text)
    ticks.push(item.tick)
  }
  // `E- E` tied continuation skips consuming a syllable; `how_` underscore holds across `G`!
  // `&` overlaid bass notes (`& C,2 G,2`) must NOT steal vocal lyrics from the next bar!
  let abc_ov =
    #|X:1
    #|T:Overlay Lyric
    #|M:4/4
    #|L:1/4
    #|K:C
    #|C C G G & E,2 C2 | A A G2 |
    #|w: Twin-kle twin-kle lit-tle star
  let ov_decoded = @abc2midi.MidiFile::from_bytes(
    @abc2midi.compile_abc_to_midi_bytes(abc_ov),
  )
  let ov_texts : Array[String] = []
  for item in ov_decoded.tracks[1].lyrics {
    ov_texts.push(item.text)
  }
  assert_eq(ov_texts, [
    "Twin-", "kle ", "twin-", "kle ", "lit-", "tle ", "star ",
  ])
  assert_eq(texts, ["Twin-", "kle ", "star, ", "how ", "I ", "shine! "])
  assert_eq(ticks, [0, 480, 960, 1920, 2880, 3360])
}

///|
test "crescendo hairpins (CC11), sustain pedal (CC64), microtones (PitchBend), and percussion" {
  let expr_abc =
    #|M:4/4
    #|L:1/4
    #|K:C
    #|!p! !ped! !<(! C D E F !<)! !ff! |!*! ^/F =F _/B =B |
  let bytes = @abc2midi.compile_abc_to_midi_bytes(expr_abc, beat_stress=false)
  let decoded = @abc2midi.MidiFile::from_bytes(bytes)
  let trk = decoded.tracks[1]
  // Crescendo velocities strictly increase across C D E F
  assert_true(trk.notes[0].velocity < trk.notes[1].velocity)
  assert_true(trk.notes[1].velocity < trk.notes[2].velocity)
  assert_true(trk.notes[2].velocity < trk.notes[3].velocity)

  let mut saw_ped_down = false
  let mut saw_ped_up = false
  let mut saw_cc11 = false
  let bends : Array[Int32] = []
  for ev in trk.events {
    match ev.kind {
      ControlChange(controller=64, value=127, ..) => saw_ped_down = true
      ControlChange(controller=64, value=0, ..) => saw_ped_up = true
      ControlChange(controller=11, ..) => saw_cc11 = true
      PitchBend(value~, ..) => bends.push(value)
      _ => ()
    }
  }
  assert_true(saw_ped_down && saw_ped_up && saw_cc11)
  // ^/F -> +1 quarter-tone (10240), =F -> 8192, _/B -> -1 quarter-tone (6144), =B -> 8192
  assert_eq(bends, [10240, 8192, 6144, 8192])

  // Percussion clef & drummap on Channel 10 (0-based channel 9)
  let drum_abc =
    #|X:1
    #|T:Drums
    #|M:4/4
    #|L:1/4
    #|%%MIDI drummap g 56
    #|K:C clef=perc
    #|F ^g c g |
  let drum_midi = @abc2midi.compile_abc_to_midi(drum_abc)
  assert_eq(drum_midi.tracks[1].channel, Some(9))
  // F4 -> Bass Drum 1 (36), ^g5 -> Closed Hi-Hat (42), c5 -> Acoustic Snare (38), g5 -> custom Cowbell (56)
  assert_eq(pitches_of_voice(drum_midi, 1), [36, 42, 38, 56])
}

///|
test "pure MoonBit WAV synthesis, bar-length linter, and permissive warning recovery" {
  // Synthesize stereo WAV for melodic + drum score and verify RIFF WAVE header & non-zero audio energy
  let band_abc =
    #|X:1
    #|T:Mini WAV Test
    #|M:4/4
    #|L:1/4
    #|Q:1/4=240
    #|V:1 program=0
    #|V:2 clef=perc
    #|K:C
    #|V:1
    #|"C" C E G c |
    #|V:2
    #|F ^g c ^g |
  let wav = @abc2midi.compile_abc_to_wav_bytes(band_abc, sample_rate=22050)
  assert_eq(wav[0:4], b"RIFF")
  assert_eq(wav[8:12], b"WAVE")
  assert_true(wav.length() > 44 + 4000)
  let mut non_zero_samples = 0
  for i = 44; i + 1 < wav.length(); i = i + 2 {
    if wav[i] != 0 || wav[i + 1] != 0 {
      non_zero_samples += 1
    }
  }
  assert_true(non_zero_samples > 1000)

  // Bar-length linter: flags an incomplete 3-beat interior bar in M:4/4, while allowing valid pickup bar
  let bad_bars = @abc2midi.parse_abc(
    "M:4/4\nL:1/4\nK:C\nG | C D E F | C D E | G3 |",
  )
  let lint_warns = @abc2midi.lint_tune(bad_bars)
  assert_eq(lint_warns.length(), 1)
  assert_eq(lint_warns[0].bar_number, Some(3))

  // Permissive recovery (`strict=false`): recovers from unknown stray symbols like `$` or `@`
  let messy = @abc2midi.parse_abc("K:C\nC $ D @ E F |", strict=false)
  assert_eq(messy.warnings.length(), 2)
  let messy_midi = @abc2midi.compile_tune_to_midi(messy)
  assert_eq(pitches_of_voice(messy_midi, 1), [60, 62, 64, 65])
}

///|
test "ABC 2.1 m: static & transposing macros, U: user symbols, and file-header inheritance" {
  // File header before X:1 defines transposing macro `~n2 = (3o/n/m/ n`, static macro `Q = C E G`,
  // and custom user symbol `U: u = !staccato!` + `U: T = !none!` disabling built-in trill!
  let macro_book =
    #|m: ~n2 = (3o/n/m/ n
    #|m: Q = C E G
    #|U: u = !staccato!
    #|U: T = !none!
    #|
    #|X:1
    #|T:Tune One
    #|M:4/4
    #|L:1/4
    #|K:C
    #|~G2 ~c'2 |
    #|
    #|X:2
    #|T:Tune Two
    #|M:4/4
    #|L:1/4
    #|K:C
    #|Q uD | Tc4 |
  let tunes = @abc2midi.parse_abc_all(macro_book)
  assert_eq(tunes.length(), 2)

  // X:1: `~G2` -> `(3A/G/F/ G` ([69, 67, 65, 67]), `~c'2` -> `(3d'/c'/b/ c'` ([86, 84, 83, 84])
  let m1 = @abc2midi.compile_tune_to_midi(tunes[0])
  assert_eq(pitches_of_voice(m1, 1), [69, 67, 65, 67, 86, 84, 83, 84])

  // X:2: `Q uD` -> `C E G !staccato!D` ([60, 64, 67, 62] where D is staccato 240 ticks);
  // `Tc4` has `T` disabled by `U: T = !none!`, so it compiles to a single plain whole note `c4` (72)!
  let m2 = @abc2midi.compile_tune_to_midi(tunes[1])
  assert_eq(pitches_of_voice(m2, 1), [60, 64, 67, 62, 72])
  assert_eq(m2.tracks[1].notes[3].duration_ticks, 240)
}

///|
test "multi-verse w: lyrics across repeats, multi-colon ::|, and W: song words" {
  let song =
    #|X:1
    #|T:Multi-Verse Folk Song
    #|M:4/4
    #|L:1/4
    #|K:C
    #||: C D E F |
    #|w: One two three four,
    #|w: Five six sev'n eight,
    #|G2 c2 :|
    #|w: Sing on!
    #|W: Additional printed stanza at the bottom
  let midi = @abc2midi.compile_abc_to_midi(song)
  let texts : Array[String] = []
  for item in midi.tracks[1].lyrics {
    texts.push(item.text)
  }
  // Pass 1 sings Verse 1 + Refrain ("Sing on!"); Pass 2 switches to Verse 2 + Refrain ("Sing on!")!
  assert_eq(texts, [
    "One ", "two ", "three ", "four, ", "Sing ", "on! ", "Five ", "six ", "sev'n ",
    "eight, ", "Sing ", "on! ",
  ])

  // `::|` (2 leading colons) plays 3 passes
  let triple = @abc2midi.compile_abc_to_midi("L:1/4\nK:C\n|: C D ::|")
  assert_eq(pitches_of_voice(triple, 1), [60, 62, 60, 62, 60, 62])
}

///|
test "C abc2midi split bassprog, weighted gchord arpeggios, chordname, drum, and drone" {
  let band =
    #|X:1
    #|T:Full C abc2midi Auto-Band
    #|M:4/4
    #|L:1/4
    #|%%MIDI chordname q4 0 5 10
    #|%%MIDI bassprog 32
    #|%%MIDI chordprog 24
    #|%%MIDI bassvol 104
    #|%%MIDI chordvol 76
    #|%%MIDI gchord f2ghGH
    #|%%MIDI drum d2zd 36 38 112 94
    #|%%MIDI drumon
    #|%%MIDI drone 70 48 36 82 78
    #|%%MIDI droneon
    #|K:C
    #|"Cq4" c d e f | "G" g a b c' |
  let midi = @abc2midi.compile_abc_to_midi(band)
  // Tracks: 0=Conductor, 1=Melody, 2=GChord Accompaniment (24), 3=GChord Bass (32), 4=Drum Accompaniment (Ch 10), 5=Drone Accompaniment (70)
  assert_eq(midi.tracks.length(), 6)
  assert_eq(midi.tracks[2].name, "GChord Accompaniment")
  assert_eq(midi.tracks[2].program, Some(24))
  assert_eq(midi.tracks[3].name, "GChord Bass")
  assert_eq(midi.tracks[3].program, Some(32))
  assert_true(midi.tracks[2].channel != midi.tracks[3].channel)
  assert_eq(midi.tracks[2].notes[0].velocity, 76)
  assert_eq(midi.tracks[3].notes[0].velocity, 104)

  // Verify `Cq4` custom chord `[0, 5, 10]` -> C(0), F(5), Bb(10) -> upper voicing `[58, 60, 65]`
  // `g` plays 58, `h` plays 60 on Chord track; `G` plays 58-12=46, `H` plays 60-12=48 on Bass track!
  assert_eq(pitches_of_voice(midi, 2), [58, 60, 55, 59])
  assert_eq(pitches_of_voice(midi, 3), [36, 46, 48, 43, 43, 47])

  // Automated drum track on Channel 10 (0-based channel 9): 2 hits per bar * 2 bars = 4 hits (`36, 38, 36, 38`)
  assert_eq(midi.tracks[4].name, "Drum Accompaniment")
  assert_eq(midi.tracks[4].channel, Some(9))
  assert_eq(pitches_of_voice(midi, 4), [36, 38, 36, 38])
  assert_eq(velocities_of_voice(midi, 4), [112, 94, 112, 94])

  // Continuous drone track sustains across both bars as 2 unbroken pipes (`48` and `36`, duration = 3840 ticks)
  assert_eq(midi.tracks[5].name, "Drone Accompaniment")
  assert_eq(midi.tracks[5].program, Some(70))
  assert_eq(midi.tracks[5].notes.length(), 2)
  assert_eq(midi.tracks[5].notes[0].duration_ticks, 3840)

  // Verify `%%MIDI drum` WITHOUT `%%MIDI drumon` stays silent (exact C abc2midi rule)
  let silent_drum = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\n%%MIDI drum d2zd 36 38 100 90\nK:C\nC D E F |",
  )
  assert_eq(silent_drum.tracks.length(), 2)
}

///|
test "arbitrary rational microtones, K: key microtones, and temperamentlinear meantone tuning" {
  // Maqam-style key microtone `K:D _/B` + arbitrary rational accidentals `^1/3F` and `_2/5E`
  let maqam = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:D _/B\nB ^1/3F _2/5E =B |",
    beat_stress=false,
  )
  let bends : Array[Int32] = []
  for ev in maqam.tracks[1].events {
    if ev.kind is PitchBend(value~, ..) {
      bends.push(value)
    }
  }
  // B in K:D _/B -> -1/2 semitone (6144); ^1/3F -> +1/3 semitone (8192 + 1365 = 9557);
  // _2/5E -> -2/5 semitone (8192 - 1638 = 6554); =B -> 8192
  assert_eq(bends, [6144, 9557, 6554, 8192])

  // Quarter-comma meantone (`%%MIDI temperamentlinear 1200.0 696.5784`):
  // C4 = 0 cents (bend 8192), E4 = 4*696.5784 - 2400 = 386.3136 cents (-13.686 cents -> bend ~7631, pure 5:4 major third!)
  let meantone = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\n%%MIDI temperamentlinear 1200.0 696.5784\nK:C\nC E |",
  )
  let mt_bends : Array[Int32] = []
  for ev in meantone.tracks[1].events {
    if ev.kind is PitchBend(value~, ..) {
      mt_bends.push(value)
    }
  }
  assert_eq(mt_bends[0], 7631)
}

///|
test "beat/beatstring/beatmod, stressmodel 2 swing micro-timing, rtranspose/c, grace, and controllers" {
  // beatstring `fpmp` with custom `beat 116 96 72 1` and `beatmod 4` -> [120, 76, 100, 76]
  let bs = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\n%%MIDI beat 116 96 72 1\n%%MIDI beatstring fpmp\n%%MIDI beatmod 4\nK:C\nC D E F |",
  )
  assert_eq(velocities_of_voice(bs, 1), [120, 76, 100, 76])

  // Phil Taylor / Barfly `%%MIDI stressmodel 2`: stretches strong 8ths and compresses weak 8ths
  // while keeping Bar 2 Beat 1 locked at exact tick 1920!
  let swing = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/8\n%%MIDI stressmodel 2\nK:C\nC D E F G A B c | d4 |",
    normal_gate_percent=100,
  )
  let s_notes = swing.tracks[1].notes
  assert_true(s_notes[0].duration_ticks > s_notes[1].duration_ticks)
  assert_true(s_notes[2].duration_ticks > s_notes[3].duration_ticks)
  assert_eq(s_notes[8].start_tick, 1920)

  // `transpose 2` + `rtranspose 3` + `c 48` (-12) = net -7 semitones (C4 60 -> F3 53)
  // Plus `gracedivider 8`, `control 7 95`, `portamento 40`, `noexpand`
  let ctl_abc =
    #|M:4/4
    #|L:1/4
    #|%%MIDI transpose 2
    #|%%MIDI rtranspose 3
    #|%%MIDI c 48
    #|%%MIDI gracedivider 8
    #|%%MIDI control 7 95
    #|%%MIDI portamento 40
    #|%%MIDI noexpand
    #|K:C
    #|{d}C2 !trill!D2 |
  let ctl_midi = @abc2midi.compile_abc_to_midi(ctl_abc, normal_gate_percent=100)
  let c_notes = ctl_midi.tracks[1].notes
  // `noexpand` keeps `!trill!D2` as 1 single note; `{d}` steals L/8 = 60 ticks from `C2` (960 -> 60 + 900)
  assert_eq(c_notes.length(), 3)
  assert_eq(c_notes[0].duration_ticks, 60)
  assert_eq(c_notes[1].pitch, 53)
  assert_eq(c_notes[1].duration_ticks, 900)
  assert_eq(c_notes[2].pitch, 55)
  let mut saw_cc7 = false
  let mut saw_porta = false
  for ev in ctl_midi.tracks[1].events {
    match ev.kind {
      ControlChange(controller=7, value=95, ..) => saw_cc7 = true
      ControlChange(controller=5, value=40, ..) => saw_porta = true
      _ => ()
    }
  }
  assert_true(saw_cc7 && saw_porta)
}

///|
test "UTF-8 BOM/CRLF, K:Hp Highland Bagpipe key, cross-volta ties, and & overlay cross-bar ties" {
  // Leading UTF-8 BOM + Windows CRLF line endings + K:Hp (`^f ^c =g`, A Mixolydian)
  let bom_hp = "\u{FEFF}X:1\r\nT:Bagpipe\r\nM:4/4\r\nL:1/4\r\nK:Hp\r\nA c f g |\r\n"
  let m_hp = @abc2midi.compile_abc_to_midi(bom_hp)
  // A4=69, C#5=73 (`^c`), F#5=78 (`^f`), G5=79 (`=g` natural!)
  assert_eq(pitches_of_voice(m_hp, 1), [69, 73, 78, 79])

  // Tie into 1st and 2nd volta endings: `|: C2- |1 C2 D2 :|2 C4 |`
  let volta_tie = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n|: C2- |1 C2 D2 :|2 C4 |",
    normal_gate_percent=100,
  )
  // Pass 1: C2- + C2 = 1920 ticks, then D2 = 960 ticks; Pass 2: C2- + C4 = 2880 ticks -> 3 notes total!
  assert_eq(volta_tie.tracks[1].notes.length(), 3)
  assert_eq(durations_of_voice(volta_tie, 1), [1920, 960, 2880])

  // `&` Voice Overlay cross-bar tie in the overlaid left-hand bass voice (`c4 & E4- | g4 & E4 |`)
  let overlay_tie = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nc4 & E4- | g4 & E4 |",
    normal_gate_percent=100,
  )
  let ov_notes = overlay_tie.tracks[1].notes
  // 3 notes: E4 sustained across both bars (3840 ticks), c5 in bar 1 (1920), g5 in bar 2 (1920)
  assert_eq(ov_notes.length(), 3)
  assert_eq(
    (ov_notes[0].pitch, ov_notes[0].start_tick, ov_notes[0].duration_ticks),
    (64, 0, 3840),
  )
}

///|
test "polyphonic microtonal/meantone chord channel splitting and RPN 00 00 bend sensitivity" {
  // `[C ^/E G]` has simultaneous bend=8192 (C, G) and bend=10240 (^/E):
  // `^/E` must be automatically split onto an auxiliary channel so C & G are not bent!
  let micro_chord = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n[C ^/E G]4 |",
    normal_gate_percent=100,
  )
  let notes = micro_chord.tracks[1].notes
  assert_eq(notes.length(), 3)
  let ch_c = notes[0].channel
  let ch_e = notes[1].channel
  let ch_g = notes[2].channel
  assert_eq(ch_c, ch_g)
  assert_true(ch_e != ch_c)

  // Verify RPN 00 00 (`CC101=0, CC100=0, CC6=2`) was emitted on `ch_e`
  let mut saw_rpn_range = false
  for ev in micro_chord.tracks[1].events {
    if ev.kind is ControlChange(channel~, controller=6, value=2) &&
      channel == ch_e {
      saw_rpn_range = true
    }
  }
  assert_true(saw_rpn_range)
}

///|
test "source-located linter: exact line/col, cross-voice bar desync, mismatched ties, and unclosed slurs" {
  // 1) Exact 1-based line & col on bar-length warning + caret snippet formatter
  let src = "X:1\nM:4/4\nL:1/4\nK:C\nC D E F | C D E | G4 |"
  let tune = @abc2midi.parse_abc(src)
  let warns = @abc2midi.lint_tune(tune)
  assert_eq(warns.length(), 1)
  assert_eq(
    (warns[0].line, warns[0].col, warns[0].bar_number),
    (5, 11, Some(2)),
  )
  let snippet = @abc2midi.format_abc_diagnostic(
    src,
    warns[0].line,
    warns[0].col,
    "\{warns[0]}",
  )
  assert_true(snippet.contains("5 | C D E F | C D E | G4 |"))
  assert_true(snippet.contains("^"))

  // 2) Cross-voice pickup desync: V:1 has pickup `G |`, V:2 forgot pickup rest and starts with full `C4 |`
  let desync_abc =
    #|X:1
    #|M:4/4
    #|L:1/4
    #|V:1
    #|V:2
    #|K:C
    #|V:1
    #|G | c2 B2 | c4 |
    #|V:2
    #|C4 | G,4 | C,4 |
  let desync_warns = @abc2midi.lint_tune(@abc2midi.parse_abc(desync_abc))
  assert_eq(desync_warns.length(), 1)
  assert_true(desync_warns[0].message.contains("Cross-voice bar desync"))
  assert_eq(desync_warns[0].voice_id, Some("2"))

  // 3) Mismatched tie `C2- D2` and unclosed slur `(E F`
  let tie_slur_warns = @abc2midi.lint_tune(
    @abc2midi.parse_abc("M:4/4\nL:1/4\nK:C\nC2- D2 | (E2 F2 |"),
  )
  assert_eq(tie_slur_warns.length(), 2)
  assert_true(tie_slur_warns[0].message.contains("Mismatched tie"))
  assert_true(tie_slur_warns[1].message.contains("Unclosed slur"))
}

///|
test "SMF Format 0 merge, Running Status compression, !rit.!/!accel.!/!atempo!, and Baroque A4=415Hz tuning" {
  let score =
    #|X:1
    #|T:Format & Expressive Tempo Demo
    #|M:4/4
    #|L:1/4
    #|Q:1/4=120
    #|%%MIDI bassprog 32
    #|%%MIDI chordprog 24
    #|K:C
    #|"C" c d e f | !rit.! "G7" g f e d | !atempo! "C" c4 |]
  let midi_f1 = @abc2midi.compile_abc_to_midi(score)
  assert_true(midi_f1.tracks.length() >= 4)

  // Format 0 merges all tracks into 1 single track while preserving exact note counts & duration
  let midi_f0 = midi_f1.to_format0()
  assert_eq((midi_f0.format, midi_f0.tracks.length()), (0, 1))
  let plain_bytes = midi_f0.to_bytes(running_status=false)
  let compressed_bytes = midi_f0.to_bytes(running_status=true)
  assert_true(compressed_bytes.length() < plain_bytes.length())

  let s_plain = @abc2midi.inspect_midi_bytes(plain_bytes)
  let s_comp = @abc2midi.inspect_midi_bytes(compressed_bytes)
  assert_eq(s_plain.format, 0)
  assert_eq(s_comp.note_on_count, s_plain.note_on_count)
  assert_eq(s_comp.note_off_count, s_plain.note_off_count)
  assert_eq(s_comp.total_ticks, s_plain.total_ticks)

  // Verify `!rit.!` slowed total playback duration compared to steady 120 BPM (6.0s for 12 quarter beats)
  assert_true(midi_f1.duration_seconds() > 6.2)

  // Baroque A4 = 415 Hz (`~ -1.013` semitones below A440): shifts A4 (69) down to G#4 (68) with fine bend 8140
  let baroque = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nA4 |",
    tuning_hz=415.0,
  )
  assert_eq(baroque.tracks[1].notes[0].pitch, 68)
}

///|
test "property & fuzz invariants: zero panics and balanced NoteOn/NoteOff on randomized/wild ABC inputs" {
  let alphabet : Array[String] = [
    "C", "D", "E", "F", "G", "A", "B", "c", "d", "e", "f", "g", "^/F", "_2/5B", "z",
    "2", "/", ">", "<", "-", "(", ")", "|", "|:", ":|", "[1", "[2", "&", "!trill!",
    "!rit.!", "!ped!", "!*!", "\"Am\"", "\"G7\"", "{g}", "(3", " ", "\n", "$", "@",
  ]
  let mut seed : UInt32 = 0x1234ABCDU
  for trial in 0..<32 {
    let sb = StringBuilder()
    sb.write_string("X:\{trial + 1}\nM:4/4\nL:1/8\nK:C\n")
    for _ in 0..<48 {
      seed = seed * 1664525U + 1013904223U
      let idx = (seed >> 16).reinterpret_as_int() % alphabet.length()
      sb.write_string(alphabet[idx])
    }
    let raw_abc = sb.to_string()
    let midi_bytes = @abc2midi.compile_abc_to_midi_bytes(
      raw_abc,
      strict=false,
      running_status=trial % 2 == 1,
      format0=trial % 3 == 0,
    )
    let summary = @abc2midi.inspect_midi_bytes(midi_bytes)
    assert_eq(summary.note_on_count, summary.note_off_count)
    assert_true(summary.total_ticks >= 0)
  }
}

///|
test "cross-bar ties resolve seamlessly across changing & voice overlay layers" {
  let score =
    #|X:1
    #|T:Overlay Tie Collapse
    #|M:4/4
    #|L:1/4
    #|%%MIDI drummap d 82
    #|V:1 name="Lead" program=73
    #|V:2 name="Perc" clef=perc
    #|K:C
    #|V:1
    #|G4 & C4- | C4 |
    #|V:2
    #|d2 z2 | z2 d2 |
  let tune = @abc2midi.parse_abc(score)
  let diags = @abc2midi.lint_tune(tune)
  assert_eq(diags.length(), 0)
  let midi = @abc2midi.compile_tune_to_midi(tune, normal_gate_percent=100)
  assert_eq(midi.tracks[1].notes.length(), 2)
  let c_notes = midi.tracks[1].notes.filter(n => n.pitch == 60)
  assert_eq(c_notes.length(), 1)
  assert_eq(c_notes[0].duration_ticks, 480 * 8)
  assert_eq(midi.tracks[2].notes[0].pitch, 82)
}

///|
test "broken-rhythm ties (C>-C), interleaved w:/+: lyrics with \\ continuations, and bare U: symbols" {
  // 1) `C>-C` and `[CE]>-[CE]` tie across broken-rhythm markers into single merged notes
  let br_tie = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC>-C D<E | [CE]>-[CE] [DF]2 |",
    normal_gate_percent=100,
  )
  // Bar 1: C (960 ticks), D (240), E (720); Bar 2: C+E (960 ticks each), D+F (960 ticks each) -> 7 notes
  assert_eq(br_tie.tracks[1].notes.length(), 7)
  assert_eq(
    (
      br_tie.tracks[1].notes[0].pitch,
      br_tie.tracks[1].notes[0].duration_ticks,
      br_tie.tracks[1].notes[1].start_tick,
    ),
    (60, 960, 960),
  )

  // 2) Music `\` continuation interleaved with `w:` lyrics, plus `+:` field continuation and bare `U:`
  let lyr_abc =
    #|X:1
    #|M:4/4
    #|L:1/4
    #|U: H = staccato
    #|K:C
    #|HC D \
    #|w: do re
    #|E F |
    #|w: mi
    #|+: fa
  let lyr_midi = @abc2midi.compile_abc_to_midi(lyr_abc)
  assert_eq(pitches_of_voice(lyr_midi, 1), [60, 62, 64, 65])
  // `U: H = staccato` (without `!..!` delimiters) makes `HC` staccato (240 ticks)
  assert_eq(lyr_midi.tracks[1].notes[0].duration_ticks, 240)
  let syllables : Array[String] = []
  for item in lyr_midi.tracks[1].lyrics {
    syllables.push(item.text)
  }
  assert_eq(syllables, ["do ", "re ", "mi ", "fa "])
}

///|
test "prefix navigation markers (!fine!G4, !D.C.alfine!e4, !D.S.alcoda!f4) play decorated notes in full" {
  let dc_prefix = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC D E F | !fine!G4 | A B c d | !D.C.alfine!e4 |",
  )
  // Plays C D E F G (5) + A B c d e (5, including `e4`=76!) + D.C. -> C D E F G (5, including `G4`=67!) = 15 notes
  assert_eq(pitches_of_voice(dc_prefix, 1), [
    60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 60, 62, 64, 65, 67,
  ])

  let ds_prefix = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\nC4 | !segno!D2 E2 | !coda!A4 | B2 c2 | !D.S.alcoda!f4 | !coda!g4 |",
  )
  // Plays C(60), D(62), E(64), A(69), B(71), c(72), f(77!), then D.S. -> D(62), E(64) -> Coda g(79!)
  assert_eq(pitches_of_voice(ds_prefix, 1), [
    60, 62, 64, 69, 71, 72, 77, 62, 64, 79,
  ])
}

///|
test "interleaved multi-voice M:/K:/Q: broadcast, transpose override, chord CC11 reset, and chord tie lint" {
  // 1) Interleaved multi-voice score with standalone mid-body M:3/4, K:G, Q:1/4=90 + inline [Q:1/4=60] on V:2
  let mv_score =
    #|X:1
    #|M:4/4
    #|L:1/4
    #|Q:1/4=120
    #|V:1
    #|V:2
    #|K:C
    #|[V:1] C D E F |
    #|[V:2] C, G,, C, G,, |
    #|M:3/4
    #|K:G
    #|Q:1/4=90
    #|[V:1] F G A |
    #|[V:2] F, G, [Q:1/4=60] A, |
  let mv_tune = @abc2midi.parse_abc(mv_score)
  assert_eq(@abc2midi.lint_tune(mv_tune).length(), 0)
  let mv_midi = @abc2midi.compile_tune_to_midi(mv_tune)
  // Both V:1 (`F` -> F#4 = 66) and V:2 (`F,` -> F#3 = 54) switched to G major in bar 2
  assert_eq(pitches_of_voice(mv_midi, 1), [60, 62, 64, 65, 66, 67, 69])
  assert_eq(pitches_of_voice(mv_midi, 2), [48, 43, 48, 43, 54, 55, 57])
  let summary = @abc2midi.inspect_midi_bytes(mv_midi.to_bytes())
  assert_eq(summary.tempos_us, [500000, 666667, 1000000])

  // 2) `%%MIDI transpose` overrides prior `K:... transpose=` (matching C abc2midi), while `rtranspose` adds
  let tr_midi = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C transpose=2\nC2 |\n%%MIDI rtranspose 3\nC2 |\n%%MIDI transpose -2\nC2 |",
  )
  assert_eq(pitches_of_voice(tr_midi, 1), [62, 65, 58])

  // 3) Hairpin ending before a Chord resets CC 11 (Expression) back to 100
  let hp_chord = @abc2midi.compile_abc_to_midi(
    "M:4/4\nL:1/4\nK:C\n!>(! C D E F !>)! | [CEG]4 |",
  )
  let mut last_cc11 = -1
  for ev in hp_chord.tracks[1].events {
    if ev.kind is ControlChange(controller=11, value~, ..) {
      last_cc11 = value
    }
  }
  assert_eq(last_cc11, 100)

  // 4) Chord tie linter: `C2- [CE]2 | [CE]2- C2 |` has 0 warnings, while `C2- [DF]2 |` warns
  assert_eq(
    @abc2midi.lint_tune(
      @abc2midi.parse_abc("M:4/4\nL:1/4\nK:C\nC2- [CE]2 | [CE]2- C2 |"),
    ).length(),
    0,
  )
  assert_eq(
    @abc2midi.lint_tune(@abc2midi.parse_abc("M:4/4\nL:1/4\nK:C\nC2- [DF]2 |")).length(),
    1,
  )
}

///|
test "zero-duration NoteOn/NoteOff SMF round-trip stability and post-EOT chunk padding tolerance" {
  // Hand-crafted SMF Format 0 track containing:
  // - delta=0, NoteOn(ch=9, pitch=70, vel=85)
  // - delta=0, NoteOn(ch=9, pitch=70, vel=0)  [0-tick drum hit at tick 0!]
  // - delta=60, NoteOn(ch=9, pitch=70, vel=102)
  // - delta=25, NoteOn(ch=9, pitch=70, vel=0)
  // - delta=0, FF 2F 00 (End-of-Track)
  // - 2 trailing 0x00 padding bytes inside MTrk chunk length (17 + 2 = 19 = 0x13 bytes)
  let raw_smf : Bytes = b"MThd\x00\x00\x00\x06\x00\x00\x00\x01\x01\xe0MTrk\x00\x00\x00\x13\x00\x99\x46\x55\x00\x46\x00\x3c\x46\x66\x19\x46\x00\x00\xff\x2f\x00\x00\x00"
  let m0 = @abc2midi.MidiFile::from_bytes(raw_smf)
  assert_eq(m0.tracks[0].notes.length(), 2)
  assert_eq(
    (m0.tracks[0].notes[0].start_tick, m0.tracks[0].notes[0].duration_ticks),
    (0, 1),
  )
  assert_eq(
    (m0.tracks[0].notes[1].start_tick, m0.tracks[0].notes[1].duration_ticks),
    (60, 25),
  )

  // Re-encode with both standard and Running Status modes and verify zero note loss or pairing shift!
  let m_std = @abc2midi.MidiFile::from_bytes(m0.to_bytes(running_status=false))
  let m_rs = @abc2midi.MidiFile::from_bytes(m0.to_bytes(running_status=true))
  assert_eq(m_std.tracks[0].notes, m0.tracks[0].notes)
  assert_eq(m_rs.tracks[0].notes, m0.tracks[0].notes)
}
