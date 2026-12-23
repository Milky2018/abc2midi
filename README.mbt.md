# abc2midi

A zero-dependency [MoonBit](https://www.moonbitlang.com) library, CLI compiler, offline **Stereo WAV Synthesizer**, and **WebAssembly (`wasm-gc`) Browser Studio** that compiles **ABC 2.1 music notation** (`.abc`) into expressive **Standard MIDI Files** (`.mid`, SMF Format 0 & 1) and **16-bit Stereo `.wav` audio**.

- **Live Browser Studio**: [https://milky2018.github.io/abc2midi/](https://milky2018.github.io/abc2midi/)
- **Package Registry**: [Milky2018/abc2midi on mooncakes.io](https://mooncakes.io/docs/Milky2018/abc2midi)

## Installation

Add the library to an existing MoonBit module:

```bash
moon add Milky2018/abc2midi
```

Or build the standalone native CLI compiler from source:

```bash
git clone https://github.com/Milky2018/abc2midi.git
cd abc2midi
moon build --target native --release cmd/main
```

## Browser `wasm-gc` Studio

Try it directly in your browser at **[https://milky2018.github.io/abc2midi/](https://milky2018.github.io/abc2midi/)**.

The `web/` directory hosts a standalone playground powered by the compiled MoonBit `wasm-gc` binary (`cmd/wasm` -> `web/abc2midi.wasm`, ~54 KiB gzipped, zero host imports) paired with a polyphonic General-MIDI & Drum-Kit Web Audio synthesizer, live Piano Roll visualizer, synced Karaoke lyrics bar, measure-length linter, per-track Mute/Solo mixer, and one-click `.mid` & `.wav` export:

```bash
# Rebuild and size-optimize web/abc2midi.wasm
bash scripts/build-web.sh

# Serve locally at http://localhost:8765
python3 -m http.server 8765 -d web
```

## Feature Matrix

| Category | Capabilities |
| :--- | :--- |
| **Structure & Polyphony** | Multi-tune `.abc` tune books with file-header inheritance; multi-voice (`V:1`, `[V:2]`) and intra-measure `&` voice overlay; `P:(AB)2C` part order; repeats & voltas (`\|:`, `:\|`, `::`, `::\|`, `\|1`, `[1,3`); `D.C.` / `D.S.` / `Segno` (`S`) / `Fine` / `Coda` (`O`) navigation; `m:` static & pitch-transposing macros and `U:` user symbols. |
| **Auto-Accompaniment** | Full C `abc2midi`-compatible lead-sheet band: chord symbols + custom `%%MIDI chordname` intervals; meter-aware or weighted multi-bar `%%MIDI gchord` / `gchordbars` patterns (`f`, `c`, `b`, `g..j` upper & `G..J` bass arpeggios); split `bassprog` / `chordprog` / `bassvol` / `chordvol`; Channel 10 `%%MIDI drum` / `drumon` / `drumbars`; two-pipe `%%MIDI drone` / `droneon`. |
| **Articulation & Ornaments** | Legato slurs `(C D E)`, configurable `%%MIDI gate` / `trim`, portato `(.C .D)`, staccato `.C`, staccatissimo `!wedge!`, tenuto `!tenuto!`, `!accent!`, proportional or fixed `!fermata!` (`%%MIDI fermatafixed`), `{g}` grace notes (`grace` / `gracedivider`), and diatonic trills, mordents, turns, Celtic rolls & chord `!arpeggio!` (`expand` / `noexpand`). |
| **Dynamics, Stress & Tempo** | Metrical strong/weak beat accents; `%%MIDI beat` / `beatstring` / `beatmod` / `nobeataccents`; Phil Taylor / Barfly `%%MIDI stressmodel 1 & 2` (with swing micro-timing); `!pp!`..`!fff!` dynamics & `!<(!` / `!>(!` hairpins (`CC 11`); sustain pedal (`!ped!` / `!*!`, `CC 64`); gradual `!rit.!` / `!accel.!` / `!atempo!` tempo ramps; raw `control`, `pitchbend`, and `portamento`. |
| **Microtones & Tuning** | Standard & Highland Bagpipe (`K:Hp` / `K:HP`) keys; arbitrary rational microtones (`^/`, `_/`, `^1/3`, `_2/5` -> 14-bit `PitchBend`) and `%%MIDI temperamentlinear` historical temperaments with automatic polyphonic chord channel splitting + RPN `00 00` sensitivity headers; concert pitch retuning (`--tuning <Hz>`, e.g. Baroque `415 Hz`); `transpose` / `rtranspose` / `c`. |
| **Percussion & Lyrics** | Channel 10 `clef=perc` drum staff with `%%MIDI drummap` pitch remapping; multi-verse note-aligned `w:` lyrics (with `+:` & `\` continuations and automatic verse switching across repeats, `P:` parts, and `D.C.`) plus `W:` song words. |
| **SMF, WAV & Linter** | SMF Format 1 (multi-track) & Format 0 (merged single-track); MIDI 1.0 Running Status compression; bidirectional `MidiFile::from_bytes` decoder; pure-MoonBit 44.1 kHz 16-bit Stereo `MidiFile::to_wav_bytes` synthesizer; source-located `lint_tune` (measure duration, cross-voice bar sync, mismatched ties, unclosed slurs) with numbered caret snippets; `--permissive` recovery. |

## Library Usage

```mbt check
///|
test "compile ABC with lyrics, GChord, & overlay, lint validation, and MIDI/WAV round-trip" {
  let score =
    #|X:1
    #|T:Complete Demo
    #|M:4/4
    #|L:1/4
    #|K:C
    #|"C" (C D) .E G & C,2 E,2 |]
    #|w: Sing a-long now!
  let tune = @abc2midi.parse_abc(score)
  inspect(@abc2midi.lint_tune(tune).length(), content="0")

  let midi = @abc2midi.compile_tune_to_midi(tune)
  let midi_bytes = midi.to_bytes(running_status=true)
  let decoded = @abc2midi.MidiFile::from_bytes(midi_bytes)
  inspect(decoded.tracks.length(), content="3")
  inspect(decoded.tracks[1].lyrics.length(), content="4")

  let wav_bytes = decoded.to_wav_bytes(sample_rate=22050)
  assert_eq(wav_bytes[0:4], b"RIFF")
}
```

## CLI Usage

```bash
# Compile an ABC score to both .mid and 44.1 kHz Stereo .wav, printing track summary & lint checks
moon run cmd/main -- --info --lint examples/greensleeves.abc -w examples/greensleeves.wav

# Select a tune by its X: reference ID, retuned to Baroque A4=415 Hz, in SMF Format 0 with Running Status
moon run cmd/main -- -x 1 --tuning 415 --format 0 --running-status examples/greensleeves.abc -o baroque.mid

# Validate a score in CI (exits non-zero with numbered source-line caret diagnostics on any issue)
moon run cmd/main -- --check examples/twinkle_ensemble.abc

# Unix stdin/stdout pipeline mode
cat examples/greensleeves.abc | moon run cmd/main -- - -o - > piped.mid
```
