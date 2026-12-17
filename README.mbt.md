# abc2midi

A zero-dependency [MoonBit](https://www.moonbitlang.com) library, CLI compiler, and **WebAssembly (`wasm-gc`) Browser Studio** that translates **ABC music notation** (`.abc`) into expressive, playable **Standard MIDI Files** (`.mid`, SMF Format 1).

## Browser `wasm-gc` Studio

The `web/` directory hosts a standalone browser playground powered directly by the compiled MoonBit `wasm-gc` binary (`cmd/wasm` -> `web/abc2midi.wasm`, ~116 KB, zero host imports) paired with a polyphonic General-MIDI-inspired Web Audio synthesizer, live Piano Roll visualizer, per-track Mute/Solo mixer, and one-click `.mid` export:

```bash
# Build the wasm-gc module into web/abc2midi.wasm
bash scripts/build-web.sh

# Serve locally and open http://localhost:8765
python3 -m http.server 8765 -d web
```

## Supported ABC & Expressive Performance Features

- **Automatic Guitar Chord Accompaniment (`GChord`)**: Parses lead-sheet chord symbols (`"C"`, `"Am7"`, `"Fmaj7"`, `"Bm7b5"`, `"D/F#"`, `"G7/B"`, `"N.C."`) while ignoring text annotations (`"^arco"`, `"D.C."`, `"Fine"`), synthesizing a dedicated accompaniment track with meter-aware patterns (`4/4` alternating root/fifth boom-chick, `3/4` waltz, `6/8` jig, `9/8`, `12/8`, or custom `%%MIDI gchord` / `%%MIDI chordprog`) and smooth voice leading.
- **Articulations & Slur Phrasing**: Distinguishes legato slurs `(C D E)` (`100%` connected sustain), normal detached breathing gate (`92%` default, configurable via `--gate` or `%%MIDI trim`/`%%MIDI gate`), portato `(.C .D)` (`72%`), staccato `.C` / `!staccato!` (`50%`), staccatissimo `!wedge!` (`25%`), tenuto `!tenuto!` (`100%`), accents `L` / `!accent!` (`+18` velocity), and synchronized conductor-tempo holds on `!fermata!` / `H`.
- **Diatonic Ornament Expansion**: Key- and bar-accidental-aware expansion for trills (`T`, `!trill!`), upper/lower mordents (`P`, `M`, `!uppermordent!`, `!mordent!`), classical turns (`!turn!`), 5-note Celtic rolls (`~`, `!roll!`), grace notes (`{g}A`), and upward-rolled arpeggio chords (`!arpeggio![CEGc]`).
- **Metrical Beat Stress & Anacrusis Detection**: Shapes note velocities according to time-signature pulse hierarchy (`4/4`, `3/4`, `6/8`, `12/8`, `5/4`, `7/8`) and automatically detects opening pickup (anacrusis) bars so upbeats are not falsely accented as downbeats.
- **Full Core ABC 2.1 Foundation**: Circle-of-fifths keys across all 7 diatonic modes, octave-scoped bar-local accidental memory, exact 64-bit rational timing (zero cumulative tick drift), broken rhythms (`>`, `>>`, `<`), tuplets `(p:q:r`, cross-bar and partial-chord ties, repeats & numbered voltas (`|:`, `:|`, `::`, `|1`, `:|2`, `[1,3`), and multi-voice (`V:1`, `V:2`) tracks skipping GM percussion channel 10.

## CLI Usage

```bash
# Compile a lead-sheet ABC score with automatic GChord accompaniment
moon run cmd/main -- --info examples/greensleeves.abc

# Customize instrument, accompaniment instrument, gate percentage, or disable GChord / beat stress
moon run cmd/main -- examples/greensleeves.abc -o out.mid --gchord-program 24 --gate 94
moon run cmd/main -- examples/bach_minuet_g.abc --no-gchord --no-stress

# List or batch-compile all tunes in a multi-tune .abc collection
moon run cmd/main -- --list songbook.abc
moon run cmd/main -- --all songbook.abc
```

## Library Usage

```mbt check
///|
test "compile lead sheet with GChord accompaniment, slurs, and trill" {
  let score =
    #|X:1
    #|T:Expressive Lead Sheet
    #|M:4/4
    #|L:1/4
    #|%%MIDI program 73
    #|%%MIDI chordprog 24
    #|K:C
    #|"C" (C D E) .G | "G7" !trill!B2 "C" c2 |]
  let midi_bytes = @abc2midi.compile_abc_to_midi_bytes(score)
  let summary = @abc2midi.inspect_midi_bytes(midi_bytes)
  inspect(summary.format, content="1")
  inspect(summary.track_count, content="3")
  debug_inspect(summary.programs, content="[73, 24]")
  assert_true(summary.note_on_count > 20)
}
```
