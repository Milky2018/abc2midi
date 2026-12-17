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

- **Musical Structure & Polyphony**: Multi-tune `.abc` tune books, multi-voice (`V:1`, `V:2`, `[V:...]`), intra-measure **Voice Overlay (`&`)** temporary counterpoint, header **`P:(AB)2C` part playback order** with `[P:A]` / `P:A` sections, repeats & voltas (`|:`, `:|`, `::`, `|1`, `:|2`, `[1,3`), and **`D.C.` / `D.S.` / `Segno` (`S`) / `Fine` / `To Coda -> Coda` (`O`)** navigation jumps.
- **Automatic Guitar Chord Accompaniment (`GChord`)**: Parses lead-sheet chord symbols (`"C"`, `"Am7"`, `"Fmaj7"`, `"Bm7b5"`, `"D/F#"`, `"G7/B"`, `"N.C."`) while ignoring text annotations, synthesizing meter-aware accompaniment patterns (`4/4` alternating root/fifth, `3/4` waltz, `6/8` jig, `9/8`, `12/8`, or custom `%%MIDI gchord` / `%%MIDI chordprog`) with smooth `[55..66]` voice leading.
- **Articulations, Ornaments, Pedals & Hairpins**: Legato slurs `(C D E)` (`100%` sustain), normal detached breathing gate (`92%` default), portato `(.C .D)` (`72%`), staccato `.C` (`50%`), staccatissimo `!wedge!` (`25%`), tenuto `!tenuto!`, accents `!accent!`, conductor-tempo `!fermata!` holds, diatonic trills (`T`, `!trill!`), mordents (`P`, `M`), turns (`!turn!`), 5-note Celtic rolls (`~`, `!roll!`), upward arpeggios (`!arpeggio![CEGc]`), **crescendo/diminuendo hairpins (`!<(! ... !<)!` -> MIDI CC11)**, and **sustain pedal (`!ped! ... !*!` -> MIDI CC64)**.
- **Lyrics, Percussion, Microtones & Linting**: Aligned **`w:` lyrics** (`FF 05` MIDI Lyric Meta Events honoring ties, `-` syllables, `_`/`*` skips, and `|` bar alignment), **`clef=perc` & `%%MIDI drummap` Channel 10 Drum Kit**, **quarter-tone microtonal accidentals (`^/`, `_/`, `^3/2`, `_3/2` -> 14-bit `PitchBend`)**, full bidirectional **`MidiFile::from_bytes`** SMF decoding, pure-MoonBit **`MidiFile::to_wav_bytes`** stereo synthesis, **`lint_tune`** bar-length validation, and **`strict=false` (`--permissive`)** warning recovery for wild ABC files.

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
