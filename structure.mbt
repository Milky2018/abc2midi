///|
fn filter_verse_for_pass(
  elements : ArrayView[VoiceElement],
  pass : Int32,
) -> Array[VoiceElement] {
  let out : Array[VoiceElement] = []
  for elem in elements {
    match elem {
      VerseLyric(verse~, total_verses~, text~) => {
        let target = if total_verses <= 1 {
          1
        } else if pass <= total_verses {
          pass
        } else {
          total_verses
        }
        if verse == target {
          out.push(LyricSyllable(text))
        }
      }
      other => out.push(other)
    }
  }
  out
}

///|
fn expand_dc_ds_navigation(
  linear : ArrayView[VoiceElement],
) -> Array[VoiceElement] {
  let mut has_nav = false
  let mut segno_idx = 0
  let mut found_segno = false
  let coda_indices : Array[Int32] = []

  for idx, elem in linear {
    if elem is NavMarker(nav) {
      match nav {
        Segno =>
          if !found_segno {
            segno_idx = idx
            found_segno = true
          }
        Coda => coda_indices.push(idx)
        Fine => ()
        DaCapo
        | DaCapoAlFine
        | DaCapoAlCoda
        | DalSegno
        | DalSegnoAlFine
        | DalSegnoAlCoda => has_nav = true
      }
    }
  }

  if !has_nav {
    return filter_verse_for_pass(linear, 1)
  }

  let out : Array[VoiceElement] = []
  let mut pc = 0
  let mut jumped = false
  let mut stop_at_fine = false
  let mut jump_at_to_coda = false
  let mut safety = 0
  let max_steps = (linear.length() + 1) * 8

  while pc < linear.length() && safety < max_steps {
    safety += 1
    match linear[pc] {
      NavMarker(Fine) => {
        if jumped && stop_at_fine {
          break
        }
        pc += 1
      }
      NavMarker(Coda) => {
        if jumped &&
          jump_at_to_coda &&
          coda_indices.length() >= 2 &&
          pc == coda_indices[0] {
          jump_at_to_coda = false
          out.push(BarLine)
          pc = coda_indices[coda_indices.length() - 1] + 1
          continue
        }
        pc += 1
      }
      NavMarker(
        DaCapo
        | DaCapoAlFine
        | DaCapoAlCoda
        | DalSegno
        | DalSegnoAlFine
        | DalSegnoAlCoda as nav,
      ) =>
        if !jumped {
          jumped = true
          stop_at_fine = nav is (DaCapoAlFine | DalSegnoAlFine)
          jump_at_to_coda = nav is (DaCapoAlCoda | DalSegnoAlCoda)
          out.push(BarLine)
          pc = match nav {
            DalSegno | DalSegnoAlFine | DalSegnoAlCoda => segno_idx
            _ => 0
          }
        } else if jump_at_to_coda && coda_indices.length() == 1 {
          jump_at_to_coda = false
          out.push(BarLine)
          pc = coda_indices[0] + 1
        } else {
          pc += 1
        }
      VerseLyric(verse~, total_verses~, text~) => {
        let nav_pass = if jumped { 2 } else { 1 }
        let target = if total_verses <= 1 {
          1
        } else if nav_pass <= total_verses {
          nav_pass
        } else {
          total_verses
        }
        if verse == target {
          out.push(LyricSyllable(text))
        }
        pc += 1
      }
      other => {
        out.push(other)
        pc += 1
      }
    }
  }
  out
}

///|
/// Expand `P:` part playback order, `|: ... :|` repeats / voltas, and
/// `D.C.` / `D.S.` / `Segno` / `Fine` / `Coda` jumps into a linear element sequence.
pub fn expand_voice_structure(
  elements : ArrayView[VoiceElement],
  part_order : ArrayView[Char],
) -> Array[VoiceElement] {
  if part_order.length() == 0 {
    let rep = expand_repeats(elements)
    return expand_dc_ds_navigation(rep)
  }

  let intro : Array[VoiceElement] = []
  let sections : Map[Char, Array[VoiceElement]] = Map([])
  let mut current_label : Char? = None

  for elem in elements {
    if elem is Field(PartLabel(ch)) {
      current_label = Some(ch)
      if !sections.contains(ch) {
        sections[ch] = []
      }
    } else {
      match current_label {
        None => intro.push(elem)
        Some(lbl) => if sections.get(lbl) is Some(arr) { arr.push(elem) }
      }
    }
  }

  // If header had `P:...` as descriptive text without body `P:X` labels, play linearly
  if sections.length() == 0 {
    let rep = expand_repeats(elements)
    return expand_dc_ds_navigation(rep)
  }

  let assembled : Array[VoiceElement] = []
  for e in filter_verse_for_pass(expand_repeats(intro), 1) {
    assembled.push(e)
  }
  let part_play_counts : Map[Char, Int32] = Map([])
  for part_ch in part_order {
    if sections.get(part_ch) is Some(sec_elems) {
      let count = part_play_counts.get(part_ch).unwrap_or(0) + 1
      part_play_counts[part_ch] = count
      assembled.push(BarLine)
      let rep_expanded = expand_repeats(sec_elems)
      for e in filter_verse_for_pass(rep_expanded, count) {
        assembled.push(e)
      }
    }
  }
  expand_dc_ds_navigation(assembled)
}

///|
/// Format a line/column diagnostic against `source` with a numbered source snippet
/// and a `^` caret pointing to `col`.
pub fn format_abc_diagnostic(
  source : String,
  line : Int32,
  col : Int32,
  header : String,
) -> String {
  if line <= 0 {
    return header
  }
  let lines = normalize_abc_source(source)
  guard lines.get(line - 1) is Some(src_line) else { return header }
  let line_label = "\{line}"
  let pad_sb = StringBuilder()
  for _ in 0..<line_label.length() {
    pad_sb.write_char(' ')
  }
  let gutter_pad = pad_sb.to_string()
  let caret_sb = StringBuilder()
  let safe_col = if col > 1 { col - 1 } else { 0 }
  for _ in 0..<safe_col {
    caret_sb.write_char(' ')
  }
  caret_sb.write_char('^')
  "\{header}\n  \{line_label} | \{src_line}\n  \{gutter_pad} | \{caret_sb.to_string()}"
}

///|
fn lint_resolve_semitone(
  pitch : PitchSpec,
  key : KeySignature,
  bar_alts : Map[(DiatonicStep, Int32), Int32],
) -> Int32 {
  let alt = match pitch.accidental {
    Some(a) => {
      let s = a.semitones()
      bar_alts[(pitch.step, pitch.octave)] = s
      s
    }
    None =>
      bar_alts
      .get((pitch.step, pitch.octave))
      .unwrap_or(key.alteration_for(pitch.step))
  }
  compute_midi_pitch(pitch.step, pitch.octave, alt)
}

///|
/// Validate every voice of `tune` for:
/// - measure-duration alignment against active `M:` meters with exact `(line, col)` source spans,
/// - cross-voice barline cumulative-duration synchronization across multi-voice scores,
/// - mismatched or dangling ties (`C2- D2`, `C2- z2`), and unclosed slurs `(` / unmatched `)`.
pub fn lint_tune(tune : AbcTune) -> Array[AbcWarning] {
  let warnings : Array[AbcWarning] = []
  for w in tune.warnings {
    warnings.push(w)
  }

  let voice_bar_checkpoints : Array[(String, Array[(Int32, Rat, SourceSpan)])] = []
  let flagged_bars : Map[(String, Int32), Bool] = Map([])

  for voice in tune.voices {
    let mut key = tune.key
    let mut meter = tune.meter
    let mut unit_length = tune.unit_length
    let mut bar_number = 1
    let mut bar_dur = Rat::zero()
    let mut max_overlay_dur = Rat::zero()
    let mut cumulative_dur = Rat::zero()
    let mut has_music_in_bar = false
    let mut bar_start_span : SourceSpan = { line: 1, col: 1, }
    let mut is_first_music_bar = true
    let mut pickup_dur : Rat? = None
    let mut tuplet_rem = 0
    let mut tuplet_fac = Rat::one()
    let mut next_broken : Rat? = None
    let mut consumed_idx = -1
    let mut cur_layer = 0
    let mut bar_saw_note_at_zero = false

    let bar_alts : Map[(DiatonicStep, Int32), Int32] = Map([])
    let open_ties : Map[Int32, Array[(DiatonicStep, Int32, Int32, SourceSpan)]] = Map([],
    )
    let cross_bar_ties : Array[(DiatonicStep, Int32, Int32, Int32, SourceSpan)] = []
    let slur_stack : Array[SourceSpan] = []
    let checkpoints : Array[(Int32, Rat, SourceSpan)] = []

    let elems = voice.elements
    let spans = voice.spans
    for idx, elem in elems {
      if idx == consumed_idx {
        continue
      }
      let sp = spans.get(idx).unwrap_or({ line: 1, col: 1, })
      match elem {
        SlurStart => slur_stack.push(sp)
        SlurEnd =>
          if slur_stack.length() > 0 {
            ignore(slur_stack.pop())
          } else {
            warnings.push({
              line: sp.line,
              col: sp.col,
              voice_id: Some(voice.def.id),
              bar_number: Some(bar_number),
              message: "Unmatched closing slur ')'",
            })
          }
        Ending(_)
        | Field(PartLabel(_))
        | RepeatStart
        | RepeatEnd
        | RepeatEndCount(_) => {
          open_ties.clear()
          cross_bar_ties.clear()
        }
        Field(Key(new_k, ..)) => {
          key = new_k
          bar_alts.clear()
        }
        VoiceOverlay => {
          if bar_dur > max_overlay_dur {
            max_overlay_dur = bar_dur
          }
          bar_dur = Rat::zero()
          cur_layer += 1
          bar_alts.clear()
        }
        BarLine => {
          bar_alts.clear()
          cur_layer = 0
          if has_music_in_bar {
            if cross_bar_ties.length() > 0 {
              for item in cross_bar_ties {
                let (_, _, _, t_bar, t_sp) = item
                let msg = if bar_saw_note_at_zero {
                  "Mismatched tie '-': tied notes have different pitches (use '(...)' for a slur)"
                } else {
                  "Tie '-' cannot connect a note to a rest"
                }
                warnings.push({
                  line: t_sp.line,
                  col: t_sp.col,
                  voice_id: Some(voice.def.id),
                  bar_number: Some(t_bar),
                  message: msg,
                })
              }
              cross_bar_ties.clear()
            }
            open_ties.each((_, arr) => {
              for v in arr {
                let (ts, to, tsemi, tsp) = v
                cross_bar_ties.push((ts, to, tsemi, bar_number, tsp))
              }
            })
            open_ties.clear()
            bar_saw_note_at_zero = false

            let eff = if max_overlay_dur > bar_dur {
              max_overlay_dur
            } else {
              bar_dur
            }
            cumulative_dur = cumulative_dur + eff
            checkpoints.push((bar_number, cumulative_dur, bar_start_span))
            if !meter.is_free {
              let expected = meter.measure_length()
              if is_first_music_bar && eff < expected {
                pickup_dur = Some(eff)
              } else if eff != expected {
                let ratio = eff / expected
                let is_multi_bar = ratio.den == 1L && ratio.num >= 1L
                let mut has_later_music = false
                for k in (idx + 1)..<elems.length() {
                  if elems[k] is (Note(_) | Chord(_) | Rest(..)) {
                    has_later_music = true
                    break
                  }
                }
                let complements_pickup = match pickup_dur {
                  Some(p) => !has_later_music && p + eff == expected
                  None => false
                }
                if !is_multi_bar && !complements_pickup {
                  flagged_bars[(voice.def.id, bar_number)] = true
                  warnings.push({
                    line: bar_start_span.line,
                    col: bar_start_span.col,
                    voice_id: Some(voice.def.id),
                    bar_number: Some(bar_number),
                    message: "Bar \{bar_number} duration is \{eff}, expected \{expected} (M:\{meter.num}/\{meter.den})",
                  })
                }
              }
            }
            bar_number += 1
            bar_dur = Rat::zero()
            max_overlay_dur = Rat::zero()
            has_music_in_bar = false
            is_first_music_bar = false
          }
        }
        Field(Meter(new_m)) => {
          meter = new_m
          bar_dur = Rat::zero()
          max_overlay_dur = Rat::zero()
          has_music_in_bar = false
          cur_layer = 0
        }
        Field(UnitLength(new_l)) => unit_length = new_l
        Tuplet(spec) => {
          let p = if spec.p <= 0 { 3 } else { spec.p }
          let q = spec.q.unwrap_or(default_tuplet_q(p, meter))
          let r = spec.r.unwrap_or(p)
          tuplet_rem = if r <= 0 { p } else { r }
          tuplet_fac = Rat::from_ints(q, p)
        }
        Rest(duration~, multi_measure~) => {
          if !has_music_in_bar {
            bar_start_span = sp
            has_music_in_bar = true
          }
          if open_ties.get(cur_layer) is Some(arr) {
            open_ties.remove(cur_layer)
            for item in arr {
              let (_, _, _, t_sp) = item
              warnings.push({
                line: t_sp.line,
                col: t_sp.col,
                voice_id: Some(voice.def.id),
                bar_number: Some(bar_number),
                message: "Tie '-' cannot connect a note to a rest",
              })
            }
          }
          let d = if multi_measure {
            duration * meter.measure_length()
          } else {
            let mut scale = unit_length
            if tuplet_rem > 0 {
              scale = scale * tuplet_fac
              tuplet_rem -= 1
            }
            if next_broken is Some(bf) {
              scale = scale * bf
              next_broken = None
            } else if peek_following_broken_rhythm(elems, idx + 1)
              is Some((b_idx, dir, dots)) {
              let (lf, rf) = broken_rhythm_factors(dir, dots)
              scale = scale * lf
              next_broken = Some(rf)
              consumed_idx = b_idx
            }
            duration * scale
          }
          bar_dur = bar_dur + d
        }
        Note(n) => {
          if !has_music_in_bar {
            bar_start_span = sp
            has_music_in_bar = true
          }
          let cur_semi = lint_resolve_semitone(n.pitch, key, bar_alts)
          if bar_dur.is_zero() {
            bar_saw_note_at_zero = true
            let mut matched_cb : Int32? = None
            for cb_idx, item in cross_bar_ties {
              let (t_step, t_oct, t_semi, _, _) = item
              let same_written = n.pitch.accidental is None &&
                n.pitch.step == t_step &&
                n.pitch.octave == t_oct
              if same_written || cur_semi == t_semi {
                matched_cb = Some(cb_idx)
                break
              }
            }
            if matched_cb is Some(cb_idx) {
              ignore(cross_bar_ties.remove(cb_idx))
            }
          }
          if open_ties.get(cur_layer) is Some(arr) {
            open_ties.remove(cur_layer)
            if arr.length() == 1 {
              let (t_step, t_oct, t_semi, t_sp) = arr[0]
              let same_written = n.pitch.accidental is None &&
                n.pitch.step == t_step &&
                n.pitch.octave == t_oct
              if !same_written && cur_semi != t_semi {
                warnings.push({
                  line: t_sp.line,
                  col: t_sp.col,
                  voice_id: Some(voice.def.id),
                  bar_number: Some(bar_number),
                  message: "Mismatched tie '-': tied notes have different pitches (use '(...)' for a slur)",
                })
              }
            } else {
              let mut any_matched = false
              for item in arr {
                let (t_step, t_oct, t_semi, _) = item
                let same_written = n.pitch.accidental is None &&
                  n.pitch.step == t_step &&
                  n.pitch.octave == t_oct
                if same_written || cur_semi == t_semi {
                  any_matched = true
                  break
                }
              }
              if !any_matched && arr.length() > 0 {
                let (_, _, _, t_sp) = arr[0]
                warnings.push({
                  line: t_sp.line,
                  col: t_sp.col,
                  voice_id: Some(voice.def.id),
                  bar_number: Some(bar_number),
                  message: "Mismatched tie '-': tied notes have different pitches (use '(...)' for a slur)",
                })
              }
            }
          }
          if n.tied {
            open_ties[cur_layer] = [
              (n.pitch.step, n.pitch.octave, cur_semi, sp),
            ]
          }
          let mut scale = unit_length
          if tuplet_rem > 0 {
            scale = scale * tuplet_fac
            tuplet_rem -= 1
          }
          if next_broken is Some(bf) {
            scale = scale * bf
            next_broken = None
          } else if peek_following_broken_rhythm(elems, idx + 1)
            is Some((b_idx, dir, dots)) {
            let (lf, rf) = broken_rhythm_factors(dir, dots)
            scale = scale * lf
            next_broken = Some(rf)
            consumed_idx = b_idx
          }
          bar_dur = bar_dur + n.duration * scale
        }
        Chord(c) => {
          if !has_music_in_bar {
            bar_start_span = sp
            has_music_in_bar = true
          }
          let chord_semis : Array[(PitchSpec, Int32, Bool)] = []
          for cn in c.notes {
            let s = lint_resolve_semitone(cn.pitch, key, bar_alts)
            chord_semis.push((cn.pitch, s, c.tied || cn.tied))
          }
          if open_ties.get(cur_layer) is Some(arr) {
            open_ties.remove(cur_layer)
            for item in arr {
              let (t_step, t_oct, t_semi, t_sp) = item
              let mut matched = false
              for triple in chord_semis {
                let (cp, cs, _) = triple
                let same_written = cp.accidental is None &&
                  cp.step == t_step &&
                  cp.octave == t_oct
                if same_written || cs == t_semi {
                  matched = true
                  break
                }
              }
              if !matched {
                warnings.push({
                  line: t_sp.line,
                  col: t_sp.col,
                  voice_id: Some(voice.def.id),
                  bar_number: Some(bar_number),
                  message: "Mismatched tie '-': tied notes have different pitches (use '(...)' for a slur)",
                })
              }
            }
          }
          if bar_dur.is_zero() {
            bar_saw_note_at_zero = true
            for triple in chord_semis {
              let (cp, cs, _) = triple
              let mut matched_cb : Int32? = None
              for cb_idx, item in cross_bar_ties {
                let (t_step, t_oct, t_semi, _, _) = item
                let same_written = cp.accidental is None &&
                  cp.step == t_step &&
                  cp.octave == t_oct
                if same_written || cs == t_semi {
                  matched_cb = Some(cb_idx)
                  break
                }
              }
              if matched_cb is Some(cb_idx) {
                ignore(cross_bar_ties.remove(cb_idx))
              }
            }
          }
          let next_open : Array[(DiatonicStep, Int32, Int32, SourceSpan)] = []
          for triple in chord_semis {
            let (cp, s, is_t) = triple
            if is_t {
              next_open.push((cp.step, cp.octave, s, sp))
            }
          }
          if next_open.length() > 0 {
            open_ties[cur_layer] = next_open
          }
          let mut scale = unit_length * c.duration
          if tuplet_rem > 0 {
            scale = scale * tuplet_fac
            tuplet_rem -= 1
          }
          if next_broken is Some(bf) {
            scale = scale * bf
            next_broken = None
          } else if peek_following_broken_rhythm(elems, idx + 1)
            is Some((b_idx, dir, dots)) {
            let (lf, rf) = broken_rhythm_factors(dir, dots)
            scale = scale * lf
            next_broken = Some(rf)
            consumed_idx = b_idx
          }
          bar_dur = bar_dur + c.notes[0].duration * scale
        }
        _ => ()
      }
    }

    if has_music_in_bar && cross_bar_ties.length() > 0 {
      for item in cross_bar_ties {
        let (_, _, _, t_bar, t_sp) = item
        let msg = if bar_saw_note_at_zero {
          "Mismatched tie '-': tied notes have different pitches (use '(...)' for a slur)"
        } else {
          "Tie '-' cannot connect a note to a rest"
        }
        warnings.push({
          line: t_sp.line,
          col: t_sp.col,
          voice_id: Some(voice.def.id),
          bar_number: Some(t_bar),
          message: msg,
        })
      }
    }

    for open_sp in slur_stack {
      warnings.push({
        line: open_sp.line,
        col: open_sp.col,
        voice_id: Some(voice.def.id),
        bar_number: None,
        message: "Unclosed slur '('",
      })
    }
    voice_bar_checkpoints.push((voice.def.id, checkpoints))
  }

  // Cross-voice barline synchronization check against primary voice
  if voice_bar_checkpoints.length() > 1 {
    let (v0_id, v0_bars) = voice_bar_checkpoints[0]
    for k in 1..<voice_bar_checkpoints.length() {
      let (vk_id, vk_bars) = voice_bar_checkpoints[k]
      let limit = if v0_bars.length() < vk_bars.length() {
        v0_bars.length()
      } else {
        vk_bars.length()
      }
      for b in 0..<limit {
        let (bar_no, t0, _) = v0_bars[b]
        let (vk_bar_no, tk, vk_sp) = vk_bars[b]
        if t0 != tk {
          if !flagged_bars.contains((vk_id, vk_bar_no)) &&
            !flagged_bars.contains((v0_id, bar_no)) {
            warnings.push({
              line: vk_sp.line,
              col: vk_sp.col,
              voice_id: Some(vk_id),
              bar_number: Some(vk_bar_no),
              message: "Cross-voice bar desync: V:\{vk_id} reaches end of bar \{vk_bar_no} at \{tk}, while V:\{v0_id} is at \{t0}",
            })
          }
          break
        }
      }
    }
  }

  warnings
}
