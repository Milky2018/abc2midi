///|
fn default_output_path(
  input_path : String,
  ext~ : String = "mid",
  suffix~ : String = "",
) -> String {
  if input_path == "-" {
    return "-"
  }
  let base = if input_path.has_suffix(".abc") || input_path.has_suffix(".ABC") {
    input_path[:input_path.length() - 4].to_owned()
  } else {
    input_path
  }
  "\{base}\{suffix}.\{ext}"
}

///|
fn get_int_option(
  matches : @argparse.Matches,
  key : String,
  fallback : Int32,
) -> Int32 {
  match matches.values.get(key) {
    Some(arr) =>
      match arr.get(0) {
        Some(raw) => @string.parse_int(raw.trim()) catch { _ => fallback }
        None => fallback
      }
    None => fallback
  }
}

///|
fn get_double_option(
  matches : @argparse.Matches,
  key : String,
  fallback : Double,
) -> Double {
  match matches.values.get(key) {
    Some(arr) =>
      match arr.get(0) {
        Some(raw) => @string.parse_double(raw.trim()) catch { _ => fallback }
        None => fallback
      }
    None => fallback
  }
}

///|
fn format_duration(seconds : Double) -> String {
  let total_tenths = (seconds * 10.0 + 0.5).to_int()
  let mins = total_tenths / 600
  let secs = total_tenths % 600 / 10
  let tenths = total_tenths % 10
  if mins > 0 {
    let pad = if secs < 10 { "0" } else { "" }
    "\{mins}m\{pad}\{secs}.\{tenths}s"
  } else {
    "\{secs}.\{tenths}s"
  }
}

///|
async fn log_line(
  msg : String,
  to_stderr~ : Bool,
  quiet~ : Bool = false,
) -> Unit {
  if quiet {
    return
  }
  if to_stderr {
    @stdio.stderr.write(@utf8.encode("\{msg}\n")) catch {
      _ => ()
    }
  } else {
    println(msg)
  }
}

///|
async fn main {
  let cmd = @argparse.Command(
    "abc2midi",
    version="0.1.0",
    about="Compile ABC 2.1 music notation (.abc or '-' stdin) into Standard MIDI (.mid) and Stereo WAV (.wav)",
    arg_required_else_help=true,
    flags=[
      FlagArg(
        "list",
        short='l',
        long="list",
        about="List all tunes (with X: reference IDs) in the ABC input without generating MIDI",
      ),
      FlagArg(
        "all",
        short='a',
        long="all",
        about="Compile all tunes in a multi-tune ABC file into separate .mid files",
      ),
      FlagArg(
        "check",
        short='c',
        long="check",
        about="Validate syntax, ties, slurs, and cross-voice measure alignment without writing files (exits 1 on warnings)",
      ),
      FlagArg(
        "info",
        short='i',
        long="info",
        about="Print detailed MIDI track, note, lyric, and tempo summary",
      ),
      FlagArg(
        "lint",
        long="lint",
        about="Check measure-duration alignment, ties, slurs, and cross-voice sync",
      ),
      FlagArg(
        "permissive",
        long="permissive",
        about="Recover from non-fatal unknown symbols in wild ABC files with warnings",
      ),
      FlagArg(
        "running-status",
        long="running-status",
        about="Compress SMF output using MIDI 1.0 Running Status (~25-30% smaller .mid)",
      ),
      FlagArg(
        "quiet",
        short='q',
        long="quiet",
        about="Suppress non-error status output",
      ),
      FlagArg(
        "no-gchord",
        long="no-gchord",
        about="Disable automatic guitar chord (GChord) accompaniment synthesis",
      ),
      FlagArg(
        "no-stress",
        long="no-stress",
        about="Disable metrical strong/weak beat velocity stress",
      ),
    ],
    options=[
      OptionArg(
        "output",
        short='o',
        long="output",
        about="Output .mid file path, or '-' for binary stdout (defaults to <input>.mid)",
      ),
      OptionArg(
        "wav",
        short='w',
        long="wav",
        about="Also synthesize a 44.1 kHz 16-bit Stereo .wav audio file at this path",
      ),
      OptionArg(
        "tune",
        short='t',
        long="tune",
        default_values=["1"],
        about="1-based tune position in the input file (default: 1)",
      ),
      OptionArg(
        "xref",
        short='x',
        long="xref",
        about="Select tune by its ABC X:<id> reference number instead of 1-based position",
      ),
      OptionArg(
        "format",
        long="format",
        default_values=["1"],
        about="SMF output format: 1 (multi-track, default) or 0 (merged single-track)",
      ),
      OptionArg(
        "tuning",
        long="tuning",
        default_values=["440"],
        about="Concert pitch A4 frequency in Hz (default: 440; e.g. 415 Baroque, 442 Orchestral)",
      ),
      OptionArg(
        "program",
        short='p',
        long="program",
        default_values=["0"],
        about="Default General MIDI instrument 0-127 (0=Piano, 40=Violin, 73=Flute)",
      ),
      OptionArg(
        "gchord-program",
        long="gchord-program",
        default_values=["0"],
        about="Default General MIDI instrument for GChord accompaniment (default: 0=Piano, 24=Guitar)",
      ),
      OptionArg(
        "velocity",
        short='v',
        long="velocity",
        default_values=["80"],
        about="Default MIDI note velocity 1-127 (default: 80)",
      ),
      OptionArg(
        "gate",
        long="gate",
        default_values=["92"],
        about="Normal detached note gate percentage 10-100 (default: 92; slurs play 100%, staccato 50%)",
      ),
      OptionArg(
        "transpose",
        long="transpose",
        default_values=["0"],
        about="Global semitone transposition (e.g. -12 or +5)",
      ),
      OptionArg(
        "ppq",
        long="ppq",
        default_values=["480"],
        about="MIDI ticks per quarter note (default: 480)",
      ),
    ],
    positionals=[
      PositionArg(
        "input",
        about="Path to input .abc score file, or '-' for stdin",
      ),
      PositionArg(
        "refnum",
        num_args=ValueRange(lower=0, upper=1),
        about="Optional C abc2midi-compatible X:<refnum> tune reference ID",
      ),
    ],
  )

  let matches = cmd.parse(env=@env.get_env_vars())
  guard matches.values.get("input") is Some(inputs) &&
    inputs.get(0) is Some(input_path) else {
    log_line("Error: missing input .abc file path", to_stderr=true)
    @env.exit(1)
  }

  let out_path_opt : String? = match matches.values.get("output") {
    Some(arr) => arr.get(0)
    None => None
  }
  let out_is_stdout = out_path_opt == Some("-") ||
    (out_path_opt is None && input_path == "-")
  let quiet = matches.flags.get("quiet").unwrap_or(false)

  let source = if input_path == "-" {
    let stdin_bytes = @stdio.stdin.read_all() catch {
      err => {
        log_line("Failed to read stdin: \{Repr(err)}", to_stderr=true)
        @env.exit(1)
      }
    }
    @utf8.decode(stdin_bytes) catch {
      _ => {
        log_line("Error: stdin is not valid UTF-8 text", to_stderr=true)
        @env.exit(1)
      }
    }
  } else {
    @fs.read_text(input_path) catch {
      err => {
        log_line("Failed to read '\{input_path}': \{Repr(err)}", to_stderr=true)
        @env.exit(1)
      }
    }
  }

  let strict = !matches.flags.get("permissive").unwrap_or(false)
  let tunes = @abc2midi.parse_abc_all(source, strict~) catch {
    ParseError(line~, message~) => {
      let formatted = @abc2midi.format_abc_diagnostic(
        source,
        line,
        1,
        "ABC parse error at line \{line}: \{message}",
      )
      log_line(formatted, to_stderr=true)
      @env.exit(1)
    }
    err => {
      log_line("\{err}", to_stderr=true)
      @env.exit(1)
    }
  }

  if tunes.length() == 0 {
    log_line("No ABC tunes found in '\{input_path}'", to_stderr=true)
    @env.exit(1)
  }

  let is_list = matches.flags.get("list").unwrap_or(false)
  if is_list {
    log_line(
      "Found \{tunes.length()} tune(s) in \{input_path}:",
      to_stderr=out_is_stdout,
    )
    for idx, tune in tunes {
      log_line(
        "  [\{idx + 1}] X:\{tune.reference} \"\{tune.title()}\" (\{tune.voices.length()} voice(s), M:\{tune.meter.num}/\{tune.meter.den}, L:\{tune.unit_length})",
        to_stderr=out_is_stdout,
      )
    }
    return
  }

  let default_program = get_int_option(matches, "program", 0)
  let gchord_program = get_int_option(matches, "gchord-program", 0)
  let default_velocity = get_int_option(matches, "velocity", 80)
  let normal_gate_percent = get_int_option(matches, "gate", 92)
  let global_transpose = get_int_option(matches, "transpose", 0)
  let ticks_per_quarter = get_int_option(matches, "ppq", 480)
  let smf_format = get_int_option(matches, "format", 1)
  let tuning_hz = get_double_option(matches, "tuning", 440.0)
  let running_status = matches.flags.get("running-status").unwrap_or(false)
  let gchord = !matches.flags.get("no-gchord").unwrap_or(false)
  let beat_stress = !matches.flags.get("no-stress").unwrap_or(false)
  let show_info = matches.flags.get("info").unwrap_or(false)
  let check_only = matches.flags.get("check").unwrap_or(false)
  let run_lint = check_only || matches.flags.get("lint").unwrap_or(false)
  let compile_all = matches.flags.get("all").unwrap_or(false)

  // Resolve optional X:<xref> via `--xref` or positional `[refnum]`
  let xref_opt : Int32? = match matches.values.get("xref") {
    Some(arr) if arr.get(0) is Some(raw) =>
      Some(@string.parse_int(raw.trim())) catch {
        _ => None
      }
    _ =>
      match matches.values.get("refnum") {
        Some(arr) if arr.get(0) is Some(raw) =>
          Some(@string.parse_int(raw.trim())) catch {
            _ => None
          }
        _ => None
      }
  }

  if check_only && compile_all {
    let mut total_warnings = 0
    for tune in tunes {
      let diags = @abc2midi.lint_tune(tune)
      for w in diags {
        total_warnings += 1
        let formatted = @abc2midi.format_abc_diagnostic(
          source,
          w.line,
          w.col,
          "\{w}",
        )
        log_line(formatted, to_stderr=true)
      }
    }
    if total_warnings > 0 {
      @env.exit(1)
    }
    log_line(
      "Checked \{tunes.length()} tune(s): 0 warnings.",
      to_stderr=out_is_stdout,
      quiet~,
    )
    return
  }

  if compile_all {
    for idx, tune in tunes {
      let suffix = if tunes.length() > 1 { "_\{idx + 1}" } else { "" }
      let out_path = default_output_path(input_path, ext="mid", suffix~)
      let raw_midi = @abc2midi.compile_tune_to_midi(
        tune,
        ticks_per_quarter~,
        default_program~,
        default_velocity~,
        global_transpose~,
        gchord~,
        gchord_program~,
        beat_stress~,
        normal_gate_percent~,
        tuning_hz~,
      ) catch {
        err => {
          log_line("\{err}", to_stderr=true)
          @env.exit(1)
        }
      }
      let midi = if smf_format == 0 { raw_midi.to_format0() } else { raw_midi }
      let bytes = midi.to_bytes(running_status~)
      @fs.write_binary(out_path, bytes) catch {
        err => {
          log_line(
            "Failed to write '\{out_path}': \{Repr(err)}",
            to_stderr=true,
          )
          @env.exit(1)
        }
      }
      let dur = format_duration(midi.duration_seconds())
      log_line(
        "Compiled [\{idx + 1}] X:\{tune.reference} \"\{tune.title()}\" -> \{out_path} (\{bytes.length()} bytes, \{dur})",
        to_stderr=out_is_stdout,
        quiet~,
      )
    }
    return
  }

  let selected_tune : @abc2midi.AbcTune = match xref_opt {
    Some(target_x) => {
      let mut found : @abc2midi.AbcTune? = None
      for t in tunes {
        if t.reference == target_x {
          found = Some(t)
          break
        }
      }
      match found {
        Some(t) => t
        None => {
          log_line(
            "Error: no tune with X:\{target_x} found in '\{input_path}'",
            to_stderr=true,
          )
          @env.exit(1)
        }
      }
    }
    None => {
      let tune_1based = get_int_option(matches, "tune", 1)
      let tune_idx = tune_1based - 1
      guard tunes.get(tune_idx) is Some(t) else {
        log_line(
          "Error: --tune \{tune_1based} out of range (file contains \{tunes.length()} tune(s))",
          to_stderr=true,
        )
        @env.exit(1)
      }
      t
    }
  }

  if run_lint || !strict {
    let diags = if run_lint {
      @abc2midi.lint_tune(selected_tune)
    } else {
      selected_tune.warnings
    }
    for w in diags {
      let formatted = @abc2midi.format_abc_diagnostic(
        source,
        w.line,
        w.col,
        "\{w}",
      )
      log_line(formatted, to_stderr=true)
    }
    if check_only {
      if diags.length() > 0 {
        @env.exit(1)
      }
      log_line(
        "Checked X:\{selected_tune.reference} \"\{selected_tune.title()}\": 0 warnings.",
        to_stderr=out_is_stdout,
        quiet~,
      )
      return
    }
  }

  let out_path = match out_path_opt {
    Some(p) => p
    None => default_output_path(input_path, ext="mid")
  }

  let raw_midi = @abc2midi.compile_tune_to_midi(
    selected_tune,
    ticks_per_quarter~,
    default_program~,
    default_velocity~,
    global_transpose~,
    gchord~,
    gchord_program~,
    beat_stress~,
    normal_gate_percent~,
    tuning_hz~,
  ) catch {
    err => {
      log_line("\{err}", to_stderr=true)
      @env.exit(1)
    }
  }
  let midi = if smf_format == 0 { raw_midi.to_format0() } else { raw_midi }
  let bytes = midi.to_bytes(running_status~)

  if out_path == "-" {
    @stdio.stdout.write(bytes) catch {
      err => {
        log_line("Failed to write MIDI to stdout: \{Repr(err)}", to_stderr=true)
        @env.exit(1)
      }
    }
  } else {
    @fs.write_binary(out_path, bytes) catch {
      err => {
        log_line("Failed to write '\{out_path}': \{Repr(err)}", to_stderr=true)
        @env.exit(1)
      }
    }
  }

  if !quiet || show_info {
    let mut note_count = 0
    let mut lyric_count = 0
    for trk in midi.tracks {
      note_count += trk.notes.length()
      lyric_count += trk.lyrics.length()
    }
    if !quiet {
      let dur = format_duration(midi.duration_seconds())
      log_line(
        "Compiled X:\{selected_tune.reference} \"\{selected_tune.title()}\" -> \{out_path} (\{bytes.length()} bytes, \{note_count} notes, \{dur})",
        to_stderr=out_is_stdout,
      )
    }
    if show_info {
      log_line(
        "  Format: SMF Format \{midi.format}, \{midi.ticks_per_quarter} ticks/quarter",
        to_stderr=out_is_stdout,
      )
      log_line("  Tracks: \{midi.tracks.length()}", to_stderr=out_is_stdout)
      if lyric_count > 0 {
        log_line(
          "  Lyrics: \{lyric_count} synced syllable(s)",
          to_stderr=out_is_stdout,
        )
      }
      for t_idx in 0..<midi.tracks.length() {
        let trk = midi.tracks[t_idx]
        if midi.format == 1 && t_idx == 0 {
          continue
        }
        let ch_disp = trk.channel.unwrap_or(0) + 1
        let prog_label = match trk.program {
          Some(p) => "GM program \{p}"
          None => "Percussion Drum Kit"
        }
        log_line(
          "    Track \{t_idx} [\{trk.name}]: channel \{ch_disp}, \{prog_label}, \{trk.notes.length()} notes",
          to_stderr=out_is_stdout,
        )
      }
    }
  }

  if matches.values.get("wav") is Some(wav_arr) &&
    wav_arr.get(0) is Some(wav_path) {
    let wav_bytes = midi.to_wav_bytes()
    @fs.write_binary(wav_path, wav_bytes) catch {
      err => {
        log_line(
          "Failed to write WAV '\{wav_path}': \{Repr(err)}",
          to_stderr=true,
        )
        @env.exit(1)
      }
    }
    log_line(
      "Synthesized Stereo WAV -> \{wav_path} (\{wav_bytes.length()} bytes, 44.1 kHz 16-bit PCM)",
      to_stderr=out_is_stdout,
      quiet~,
    )
  }
}
