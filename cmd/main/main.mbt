///|
fn default_output_path(input_path : String, suffix~ : String = "") -> String {
  let base = if input_path.has_suffix(".abc") {
    input_path[:input_path.length() - 4].to_owned()
  } else if input_path.has_suffix(".ABC") {
    input_path[:input_path.length() - 4].to_owned()
  } else {
    input_path
  }
  "\{base}\{suffix}.mid"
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
        Some(raw) => @abc2midi.parse_signed_int(raw).unwrap_or(fallback)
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
async fn main {
  let cmd = @argparse.Command(
    "abc2midi",
    version="0.2.0",
    about="Compile ABC music notation (.abc) into playable Standard MIDI Files (.mid)",
    arg_required_else_help=true,
    flags=[
      FlagArg(
        "list",
        short='l',
        long="list",
        about="List all tunes in the ABC file without generating MIDI",
      ),
      FlagArg(
        "all",
        short='a',
        long="all",
        about="Compile all tunes in a multi-tune ABC file into separate .mid files",
      ),
      FlagArg(
        "info",
        short='i',
        long="info",
        about="Print detailed MIDI track, note, and tempo summary",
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
        about="Output .mid file path (defaults to <input>.mid)",
      ),
      OptionArg(
        "tune",
        short='t',
        long="tune",
        default_values=["1"],
        about="1-based tune index to compile from the input file (default: 1)",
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
    positionals=[PositionArg("input", about="Path to input .abc score file")],
  )

  let matches = cmd.parse(env=@env.get_env_vars())
  guard matches.values.get("input") is Some(inputs) &&
    inputs.get(0) is Some(input_path) else {
    println("Error: missing input .abc file path")
    @env.exit(1)
  }

  let source = @fs.read_text(input_path) catch {
    err => {
      println("Failed to read '\{input_path}': \{Repr(err)}")
      @env.exit(1)
    }
  }

  let tunes = @abc2midi.parse_abc_all(source) catch {
    err => {
      println("\{err}")
      @env.exit(1)
    }
  }

  if tunes.length() == 0 {
    println("No ABC tunes found in '\{input_path}'")
    @env.exit(1)
  }

  let is_list = matches.flags.get("list").unwrap_or(false)
  if is_list {
    println("Found \{tunes.length()} tune(s) in \{input_path}:")
    for idx, tune in tunes {
      println(
        "  [\{idx + 1}] X:\{tune.reference} \"\{tune.title()}\" (\{tune.voices.length()} voice(s), M:\{tune.meter.num}/\{tune.meter.den}, L:\{tune.unit_length})",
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
  let gchord = !matches.flags.get("no-gchord").unwrap_or(false)
  let beat_stress = !matches.flags.get("no-stress").unwrap_or(false)
  let show_info = matches.flags.get("info").unwrap_or(false)
  let compile_all = matches.flags.get("all").unwrap_or(false)

  if compile_all {
    for idx, tune in tunes {
      let suffix = if tunes.length() > 1 { "_\{idx + 1}" } else { "" }
      let out_path = default_output_path(input_path, suffix~)
      let midi = @abc2midi.compile_tune_to_midi(
        tune,
        ticks_per_quarter~,
        default_program~,
        default_velocity~,
        global_transpose~,
        gchord~,
        gchord_program~,
        beat_stress~,
        normal_gate_percent~,
      ) catch {
        err => {
          println("\{err}")
          @env.exit(1)
        }
      }
      let bytes = midi.to_bytes()
      @fs.write_binary(out_path, bytes) catch {
        err => {
          println("Failed to write '\{out_path}': \{Repr(err)}")
          @env.exit(1)
        }
      }
      let dur = format_duration(midi.duration_seconds())
      println(
        "Compiled [\{idx + 1}] \"\{tune.title()}\" -> \{out_path} (\{bytes.length()} bytes, \{dur})",
      )
    }
    return
  }

  let tune_1based = get_int_option(matches, "tune", 1)
  let tune_idx = tune_1based - 1
  guard tunes.get(tune_idx) is Some(tune) else {
    println(
      "Error: --tune \{tune_1based} out of range (file contains \{tunes.length()} tune(s))",
    )
    @env.exit(1)
  }

  let out_path = match matches.values.get("output") {
    Some(arr) =>
      match arr.get(0) {
        Some(p) => p
        None => default_output_path(input_path)
      }
    None => default_output_path(input_path)
  }

  let midi = @abc2midi.compile_tune_to_midi(
    tune,
    ticks_per_quarter~,
    default_program~,
    default_velocity~,
    global_transpose~,
    gchord~,
    gchord_program~,
    beat_stress~,
    normal_gate_percent~,
  ) catch {
    err => {
      println("\{err}")
      @env.exit(1)
    }
  }
  let bytes = midi.to_bytes()
  @fs.write_binary(out_path, bytes) catch {
    err => {
      println("Failed to write '\{out_path}': \{Repr(err)}")
      @env.exit(1)
    }
  }

  let summary = @abc2midi.inspect_midi_bytes(bytes) catch {
    err => {
      println("\{err}")
      @env.exit(1)
    }
  }
  let dur = format_duration(midi.duration_seconds())
  println(
    "Compiled \"\{tune.title()}\" -> \{out_path} (\{bytes.length()} bytes, \{summary.note_on_count} notes, \{dur})",
  )

  if show_info {
    println(
      "  Format: SMF Format \{summary.format}, \{summary.ticks_per_quarter} ticks/quarter",
    )
    println(
      "  Tracks: \{summary.track_count} (1 conductor + \{midi.tracks.length() - 1} performance track(s))",
    )
    for t_idx in 1..<midi.tracks.length() {
      let trk = midi.tracks[t_idx]
      let ch_disp = trk.channel.unwrap_or(0) + 1
      let prog_disp = trk.program.unwrap_or(0)
      println(
        "    Track \{t_idx} [\{trk.name}]: channel \{ch_disp}, GM program \{prog_disp}, \{trk.notes.length()} notes",
      )
    }
  }
}
