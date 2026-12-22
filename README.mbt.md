# abc2midi

A zero-dependency [MoonBit](https://www.moonbitlang.com) library, CLI compiler, offline **Stereo WAV Synthesizer**, and **WebAssembly (`wasm-gc`) Browser Studio** that translates **ABC 2.1 music notation** (`.abc`) into expressive **Standard MIDI Files** (`.mid`, SMF Format 1) and **16-bit Stereo `.wav` audio**.

## Browser `wasm-gc` Studio

The `web/` directory hosts a standalone browser playground powered directly by the compiled MoonBit `wasm-gc` binary (`cmd/wasm` -> `web/abc2midi.wasm`, zero host imports) paired with a polyphonic General-MIDI & Drum-Kit Web Audio synthesizer, live Piano Roll visualizer, synced Karaoke lyrics bar, measure-length linter, per-track Mute/Solo mixer, and one-click `.wav` & `.mid` export:

```bash
# Build the wasm-gc module into web/abc2midi.wasm
bash scripts/build-web.sh

# Serve locally and open http://localhost:8765
python3 -m http.server 8765 -d web
```

## Complete Feature Matrix

- **Musical Structure, Polyphony & Macros**: Multi-tune `.abc` tune books with file-header inheritance, **`m:` static & pitch-transposing macros** (`m: ~n3 = n{o}n{m}n`), **`U:` user-definable symbols** (`U: T = !trill!`), multi-voice (`V:1`, `V:2`, `[V:...]`), intra-measure **Voice Overlay (`&`)** counterpoint, header **`P:(AB)2C` part playback order** with `[P:A]` / `P:A` sections, repeats & voltas (`|:`, `:|`, `::`, `::|`, `|1`, `:|2`, `[1,3`), and **`D.C.` / `D.S.` / `Segno` (`S`) / `Fine` / `To Coda -> Coda` (`O`)** navigation jumps.
- **Full C `abc2midi` Automated Band Accompaniment (`GChord` + `Drum` + `Drone`)**: Parses lead-sheet chord symbols and user-defined **`%%MIDI chordname`** intervals, synthesizing meter-aware or weighted multi-bar **`%%MIDI gchord` / `gchordbars`** patterns (including `f2` duration weights, `g/h/i/j` upper arpeggios, and `G/H/I/J` low-octave arpeggios), dual-channel **`%%MIDI bassprog` / `chordprog` / `bassvol` / `chordvol`** split Bass + Chord accompaniment, automated Channel 10 **`%%MIDI drum` / `drumon` / `drumbars`** drum patterns, and continuous two-pipe **`%%MIDI drone` / `droneon`** bagpipe/modal drones.
- **Articulations, Ornaments, Stress Models & Controllers**: Legato slurs `(C D E)`, configurable breathing gate (`%%MIDI gate` / `trim`), portato `(.C .D)`, staccato `.C`, staccatissimo `!wedge!`, tenuto `!tenuto!`, accents `!accent!`, proportional or fixed `!fermata!` holds (`%%MIDI fermatafixed`), **`%%MIDI grace` / `gracedivider`**, diatonic trills/mordents/turns/Celtic rolls/arpeggios (`%%MIDI expand` / `noexpand`), **`%%MIDI beat` / `beatstring` / `beatmod` / `nobeataccents`**, Phil Taylor / Barfly **`%%MIDI stressmodel 1 & 2`** (including intra-measure swing micro-timing), **`%%MIDI transpose` / `rtranspose` / `c`**, raw **`%%MIDI control` / `pitchbend` / `portamento`**, **crescendo/diminuendo hairpins (CC11)**, and **sustain pedal (CC64)**.
- **Multi-Verse Lyrics, Percussion, Microtones & Temperaments**: Multi-verse aligned **`w:` lyrics** (automatically switching verses across `|: :|` repeats, `P:` parts, and `D.C.` jumps) plus `W:` song words, **`clef=perc` & `%%MIDI drummap` Channel 10 Drum Kit**, **arbitrary rational microtones (`^/`, `_/`, `^1/3`, `_2/5` -> 14-bit `PitchBend`)** including key-signature microtones (`K:D _/B ^1/3f`), historical **`%%MIDI temperamentlinear <octave_cents> <fifth_cents>`** tuning (Pythagorean, Quarter-Comma Meantone, etc.), bidirectional **`MidiFile::from_bytes`** SMF decoding, pure-MoonBit **`MidiFile::to_wav_bytes`** stereo synthesis, **`lint_tune`**, and **`--permissive`** warning recovery.

## CLI Usage

```bash
# Compile an ABC score to both .mid and 44.1 kHz Stereo .wav, printing track summary & lint checks
moon run cmd/main -- --info --lint examples/greensleeves.abc -w examples/greensleeves.wav

# Compile messy wild internet ABC files in permissive warning-recovery mode
moon run cmd/main -- --permissive --lint wild_tune.abc

# List or batch-compile all tunes in a multi-tune .abc collection
moon run cmd/main -- --list songbook.abc
moon run cmd/main -- --all songbook.abc
```

## Library Usage

```mbt check
///|
test "compile ABC with lyrics, GChord, & overlay, and bidirectional MIDI/WAV" {
  let score =
    #|X:1
    #|T:Complete Demo
    #|M:4/4
    #|L:1/4
    #|K:C
    #|"C" (C D) .E G & C,2 E,2 |]
    #|w: Sing a-long now!
  let midi_bytes = @abc2midi.compile_abc_to_midi_bytes(score)
  let decoded = @abc2midi.MidiFile::from_bytes(midi_bytes)
  inspect(decoded.tracks.length(), content="3")
  inspect(decoded.tracks[1].lyrics.length(), content="4")
  let wav_bytes = decoded.to_wav_bytes(sample_rate=22050)
  assert_eq(wav_bytes[0:4], b"RIFF")
}
```
