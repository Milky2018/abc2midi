# abc2midi

A zero-dependency [MoonBit](https://www.moonbitlang.com) library and CLI compiler that translates **ABC music notation** (`.abc`) into playable **Standard MIDI Files** (`.mid`, SMF Format 1).

## Supported ABC Features

- **Headers & Inline Fields**: `X:`, `T:`, `C:`, `M:`, `L:`, `Q:`, `K:`, `V:`, `%%MIDI program/channel/transpose/velocity`, plus mid-tune `[K:...]`, `[M:...]`, `[L:...]`, `[Q:...]`, `[V:...]`, and multi-tune `.abc` tune books.
- **Keys & Modes**: Full circle-of-fifths key signatures across all 7 diatonic modes (`Major`, `Minor`, `Dorian`, `Phrygian`, `Lydian`, `Mixolydian`, `Locrian`), `K:none`, explicit harmonic accidentals (`K:Dm ^c`), and clef/octave transposition.
- **Accidentals**: `^`, `^^`, `_`, `__`, `=` with octave-scoped bar-local accidental memory automatically reset at bar lines.
- **Rhythm & Ornaments**: Exact 64-bit rational timing (zero cumulative tick drift), ABC 2.1 meter-dependent default `L:`, multipliers (`C2`, `C/`, `C3/2`), rests (`z`, `x`, multi-measure `Z`), broken rhythms (`>`, `>>`, `<`, `<<`), tuplets (`(3`, `(p:q:r`), grace notes (`{g}A`), and dynamics (`!pp!`..`!fff!`).
- **Ties, Chords & Polyphony**: Cross-bar and multi-note ties (`C2-C2`, `^F2-|F2`), simultaneous chords (`[CEG]2`), partial chord ties (`[CE-G][B,EG]`), repeats (`|:`, `:|`, `::`), numbered voltas (`|1`, `:|2`, `[1,3`), and multi-voice (`V:1`, `V:2`) tracks with automatic General MIDI channel allocation (skipping percussion channel 10 unless requested).

## CLI Usage

```bash
# Compile an ABC score to a playable .mid file (writes examples/ode_to_joy.mid)
moon run cmd/main -- --info examples/ode_to_joy.abc

# Specify output path, General MIDI instrument (e.g. 40 = Violin), or transposition
moon run cmd/main -- examples/bach_minuet_g.abc -o minuet.mid --program 6 --transpose 0

# List or batch-compile all tunes in a multi-tune .abc collection
moon run cmd/main -- --list songbook.abc
moon run cmd/main -- --all songbook.abc
```

## Library Usage

```mbt check
///|
test "compile multi-voice ABC score to MIDI bytes" {
  let score =
    #|X:1
    #|T:Mini Duet
    #|M:4/4
    #|L:1/4
    #|Q:1/4=120
    #|V:1 name="Flute" program=73
    #|V:2 name="Cello" clef=bass program=42
    #|K:G
    #|V:1
    #||: G A B c |1 d2 B2 :|2 d4 |]
    #|V:2
    #||: G,2 D,2 |1 G,2 G,,2 :|2 [G,,D,G,]4 |]
  let midi_bytes = @abc2midi.compile_abc_to_midi_bytes(score)
  let summary = @abc2midi.inspect_midi_bytes(midi_bytes)
  inspect(summary.format, content="1")
  inspect(summary.track_count, content="3")
  inspect(summary.note_on_count, content="20")
  debug_inspect(summary.programs, content="[73, 42]")
}
```
