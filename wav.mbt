///|
priv struct TempoSegment {
  start_tick : Int32
  end_tick : Int32
  start_sec : Double
  us_per_quarter : Int32
}

///|
fn build_tempo_segments(midi : MidiFile) -> (Array[TempoSegment], Double) {
  let tpq = if midi.ticks_per_quarter > 0 {
    midi.ticks_per_quarter
  } else {
    480
  }
  let raw : Array[(Int32, Int32)] = []
  for trk in midi.tracks {
    for ev in trk.events {
      if ev.kind is Tempo(us) {
        raw.push((ev.tick, us))
      }
    }
  }
  raw.sort_by((a, b) => a.0.compare(b.0))

  let segs : Array[TempoSegment] = []
  let mut cur_tick = 0
  let mut cur_sec = 0.0
  let mut cur_us = 500_000
  let tpq_f = tpq.to_double()

  for item in raw {
    let (t_raw, next_us) = item
    let t = if t_raw > cur_tick { t_raw } else { cur_tick }
    if t > cur_tick {
      let dt = (t - cur_tick).to_double()
      let d_sec = dt / tpq_f * (cur_us.to_double() / 1_000_000.0)
      segs.push({
        start_tick: cur_tick,
        end_tick: t,
        start_sec: cur_sec,
        us_per_quarter: cur_us,
      })
      cur_sec += d_sec
      cur_tick = t
    }
    cur_us = next_us
  }

  let end_tick_raw = midi.total_ticks()
  let end_tick = if end_tick_raw > cur_tick { end_tick_raw } else { cur_tick }
  let tail_sec = (end_tick - cur_tick).to_double() /
    tpq_f *
    (cur_us.to_double() / 1_000_000.0)
  segs.push({
    start_tick: cur_tick,
    end_tick: end_tick + tpq * 16,
    start_sec: cur_sec,
    us_per_quarter: cur_us,
  })
  (segs, cur_sec + tail_sec)
}

///|
fn tick_to_seconds(
  segs : ArrayView[TempoSegment],
  tpq : Int32,
  tick : Int32,
) -> Double {
  if tick <= 0 || segs.length() == 0 {
    return 0.0
  }
  let tpq_f = tpq.to_double()
  for seg in segs {
    if tick <= seg.end_tick {
      let dt = (tick - seg.start_tick).to_double()
      return seg.start_sec +
        dt / tpq_f * (seg.us_per_quarter.to_double() / 1_000_000.0)
    }
  }
  let last = segs[segs.length() - 1]
  let dt = (tick - last.start_tick).to_double()
  last.start_sec + dt / tpq_f * (last.us_per_quarter.to_double() / 1_000_000.0)
}

///|
priv struct SynthEvent {
  start_sec : Double
  dur_sec : Double
  channel : Int32
  program : Int32
  pitch : Int32
  bend : Int32
  velocity : Int32
  cc11 : Int32
  track_idx : Int32
}

///|
fn lookup_step_value(
  points : ArrayView[(Int32, Int32)],
  tick : Int32,
  default_val : Int32,
) -> Int32 {
  let mut result = default_val
  for pt in points {
    if pt.0 <= tick {
      result = pt.1
    } else {
      break
    }
  }
  result
}

///|
fn extend_for_pedal(
  pedal_events : ArrayView[(Int32, Bool)],
  note_off_tick : Int32,
  max_tick : Int32,
) -> Int32 {
  let mut ped_down = false
  let mut idx = 0
  while idx < pedal_events.length() && pedal_events[idx].0 <= note_off_tick {
    ped_down = pedal_events[idx].1
    idx += 1
  }
  if !ped_down {
    return note_off_tick
  }
  while idx < pedal_events.length() {
    if !pedal_events[idx].1 {
      return pedal_events[idx].0
    }
    idx += 1
  }
  max_tick
}

///|
fn extract_synth_events(
  midi : MidiFile,
  segs : ArrayView[TempoSegment],
) -> Array[SynthEvent] {
  let tpq = if midi.ticks_per_quarter > 0 {
    midi.ticks_per_quarter
  } else {
    480
  }
  let max_tick = midi.total_ticks()
  let out : Array[SynthEvent] = []

  for t_idx, trk in midi.tracks {
    if trk.notes.length() == 0 {
      continue
    }
    let bends_by_ch : Map[Int32, Array[(Int32, Int32)]] = Map([])
    let cc7s : Array[(Int32, Int32)] = []
    let cc11s : Array[(Int32, Int32)] = []
    let progs : Array[(Int32, Int32)] = []
    let pedals : Array[(Int32, Bool)] = []
    let base_prog = trk.program.unwrap_or(0)

    for ev in trk.events {
      match ev.kind {
        PitchBend(channel~, value~) => {
          let arr = match bends_by_ch.get(channel) {
            Some(existing) => existing
            None => {
              let fresh : Array[(Int32, Int32)] = []
              bends_by_ch[channel] = fresh
              fresh
            }
          }
          arr.push((ev.tick, value))
        }
        ControlChange(controller=7, value~, ..) => cc7s.push((ev.tick, value))
        ControlChange(controller=11, value~, ..) => cc11s.push((ev.tick, value))
        ControlChange(controller=64, value~, ..) =>
          pedals.push((ev.tick, value >= 64))
        ProgramChange(program~, ..) => progs.push((ev.tick, program))
        _ => ()
      }
    }
    bends_by_ch.each((_, arr) => arr.sort_by((a, b) => a.0.compare(b.0)))
    cc7s.sort_by((a, b) => a.0.compare(b.0))
    cc11s.sort_by((a, b) => a.0.compare(b.0))
    progs.sort_by((a, b) => a.0.compare(b.0))
    pedals.sort_by((a, b) => a.0.compare(b.0))

    for n in trk.notes {
      let raw_off = n.start_tick + n.duration_ticks
      let eff_off = if n.channel == 9 {
        raw_off
      } else {
        extend_for_pedal(pedals, raw_off, max_tick)
      }
      let s0 = tick_to_seconds(segs, tpq, n.start_tick)
      let s1 = tick_to_seconds(segs, tpq, eff_off)
      let dur_sec = if s1 - s0 > 0.018 { s1 - s0 } else { 0.018 }
      let bend = match bends_by_ch.get(n.channel) {
        Some(b_arr) => lookup_step_value(b_arr, n.start_tick, 8192)
        None => 8192
      }
      let cc7 = lookup_step_value(cc7s, n.start_tick, 100)
      let cc11 = lookup_step_value(cc11s, n.start_tick, 100)
      let combined_expr = (cc11 * cc7 / 100).clamp(min=1, max=127)
      let prog = lookup_step_value(progs, n.start_tick, base_prog)
      out.push({
        start_sec: s0,
        dur_sec,
        channel: n.channel,
        program: prog,
        pitch: n.pitch,
        bend,
        velocity: n.velocity,
        cc11: combined_expr,
        track_idx: t_idx,
      })
    }
  }
  out
}

///|
fn render_drum_voice(
  left_buf : FixedArray[Double],
  right_buf : FixedArray[Double],
  total_frames : Int32,
  sr : Double,
  sin_tab : FixedArray[Double],
  ev : SynthEvent,
) -> Unit {
  let start_frame = (ev.start_sec * sr).to_int().clamp(min=0, max=total_frames)
  let amp = ev.velocity.to_double() /
    127.0 *
    (ev.cc11.to_double() / 100.0) *
    0.34
  let p = ev.pitch

  if p == 35 || p == 36 {
    // Bass Drum: rapid exponential pitch sweep 155 Hz -> 46 Hz + punchy decay
    let dur_frames = (0.24 * sr).to_int()
    let end_frame = (start_frame + dur_frames).clamp(min=0, max=total_frames)
    let mut phase = 0.0
    let mut env = amp * 1.35
    let env_mul = @math.exp(-1.0 / (0.065 * sr))
    let mut sweep = 110.0
    let sweep_mul = @math.exp(-1.0 / (0.018 * sr))
    for i in start_frame..<end_frame {
      let freq = 46.0 + sweep
      sweep *= sweep_mul
      phase += freq / sr
      if phase >= 1.0 {
        phase -= 1.0
      }
      let idx = (phase * 4096.0).to_int() & 4095
      let sample = sin_tab[idx] * env
      env *= env_mul
      left_buf[i] += sample
      right_buf[i] += sample
    }
  } else if p == 38 || p == 40 || p == 39 || p == 37 {
    // Snare / Hand Clap / Side Stick: crisp noise burst + membrane tone
    let dur_frames = (0.22 * sr).to_int()
    let end_frame = (start_frame + dur_frames).clamp(min=0, max=total_frames)
    let mut phase = 0.0
    let mut tone_env = amp * 0.65
    let tone_mul = @math.exp(-1.0 / (0.035 * sr))
    let mut noise_env = amp * 0.95
    let noise_mul = @math.exp(-1.0 / (0.055 * sr))
    let mut rng : UInt32 = 0x9E3779B9U ^ start_frame.reinterpret_as_uint()
    for i in start_frame..<end_frame {
      rng = rng * 1664525U + 1013904223U
      let white = rng.to_double() / 2147483648.0 - 1.0
      phase += 186.0 / sr
      if phase >= 1.0 {
        phase -= 1.0
      }
      let tone = sin_tab[(phase * 4096.0).to_int() & 4095] * tone_env
      let sample = tone + white * noise_env
      tone_env *= tone_mul
      noise_env *= noise_mul
      left_buf[i] += sample * 0.96
      right_buf[i] += sample * 1.04
    }
  } else if p == 42 || p == 44 || p == 46 || p == 49 || p == 51 || p == 53 {
    // Hi-Hats & Cymbals: high-passed metallic noise shimmer
    let (tau, max_t, gain_s) = if p == 42 || p == 44 {
      (0.022, 0.09, 0.55)
    } else if p == 46 {
      (0.095, 0.35, 0.6)
    } else {
      (0.22, 0.75, 0.65)
    }
    let dur_frames = (max_t * sr).to_int()
    let end_frame = (start_frame + dur_frames).clamp(min=0, max=total_frames)
    let mut env = amp * gain_s
    let env_mul = @math.exp(-1.0 / (tau * sr))
    let mut rng : UInt32 = 0x517CC1B7U ^ start_frame.reinterpret_as_uint()
    let mut prev_w = 0.0
    for i in start_frame..<end_frame {
      rng = rng * 1664525U + 1013904223U
      let white = rng.to_double() / 2147483648.0 - 1.0
      // Simple 1st-order high-pass difference filter for crisp cymbal sheen
      let hp = (white - prev_w) * 0.7
      prev_w = white
      let sample = hp * env
      env *= env_mul
      left_buf[i] += sample * 1.08
      right_buf[i] += sample * 0.92
    }
  } else {
    // Toms & general pitched percussion
    let base_f = 85.0 + (p - 41).clamp(min=0, max=30).to_double() * 6.5
    let dur_frames = (0.26 * sr).to_int()
    let end_frame = (start_frame + dur_frames).clamp(min=0, max=total_frames)
    let mut phase = 0.0
    let mut env = amp * 1.05
    let env_mul = @math.exp(-1.0 / (0.075 * sr))
    let mut sweep = base_f * 0.45
    let sweep_mul = @math.exp(-1.0 / (0.025 * sr))
    for i in start_frame..<end_frame {
      let freq = base_f + sweep
      sweep *= sweep_mul
      phase += freq / sr
      if phase >= 1.0 {
        phase -= 1.0
      }
      let sample = sin_tab[(phase * 4096.0).to_int() & 4095] * env
      env *= env_mul
      left_buf[i] += sample
      right_buf[i] += sample
    }
  }
}

///|
fn render_melodic_voice(
  left_buf : FixedArray[Double],
  right_buf : FixedArray[Double],
  total_frames : Int32,
  sr : Double,
  sin_tab : FixedArray[Double],
  ev : SynthEvent,
) -> Unit {
  let start_frame = (ev.start_sec * sr).to_int().clamp(min=0, max=total_frames)
  let bend_semis = (ev.bend - 8192).to_double() / 4096.0
  let pitch_f = ev.pitch.to_double() + bend_semis
  let freq = 440.0 * @math.pow(2.0, (pitch_f - 69.0) / 12.0)
  if freq <= 15.0 || freq >= sr * 0.45 {
    return
  }

  let vel_norm = ev.velocity.clamp(min=1, max=127).to_double() /
    127.0 *
    (ev.cc11.clamp(min=1, max=127).to_double() / 100.0)
  let peak = @math.pow(vel_norm, 1.2) * 0.20

  let prog = ev.program
  let is_harpsichord = prog >= 6 && prog <= 7
  let is_plucked = (prog >= 24 && prog <= 39) || prog == 45 || prog == 46
  let is_bowed = prog >= 40 && prog <= 55
  let is_wind = prog >= 64 && prog <= 79

  let attack_sec = if is_harpsichord {
    0.003
  } else if is_plucked {
    0.004
  } else if is_bowed {
    0.032
  } else if is_wind {
    0.025
  } else {
    0.005
  }
  let release_sec = if is_plucked { 0.13 } else { 0.10 }

  let hold_frames = (ev.dur_sec * sr).to_int().clamp(min=1, max=total_frames)
  let rel_frames = (release_sec * sr).to_int().clamp(min=1, max=total_frames)
  let attack_frames = (attack_sec * sr).to_int().clamp(min=1, max=hold_frames)
  let end_frame = (start_frame + hold_frames + rel_frames).clamp(
    min=0,
    max=total_frames,
  )

  // Harmonic weights (h1..h4) adapted to instrument family and velocity brightness
  let bright = 0.45 + vel_norm * 0.55
  let (w1, w2, w3, w4) = if is_harpsichord {
    (0.70, 0.52 * bright, 0.36 * bright, 0.24 * bright)
  } else if is_plucked {
    (0.88, 0.44 * bright, 0.22 * bright, 0.10 * bright)
  } else if is_bowed {
    (0.82, 0.42 * bright, 0.26 * bright, 0.15 * bright)
  } else if is_wind {
    (0.95, 0.24 * bright, 0.06 * bright, 0.02)
  } else {
    // Acoustic Piano
    (0.90, 0.36 * bright, 0.16 * bright, 0.09 * bright)
  }

  // Nyquist guard for upper harmonics
  let nyq = sr * 0.44
  let g2 = if freq * 2.0 < nyq { w2 } else { 0.0 }
  let g3 = if freq * 3.0 < nyq { w3 } else { 0.0 }
  let g4 = if freq * 4.0 < nyq { w4 } else { 0.0 }

  let sustain_mul = if is_plucked {
    @math.exp(-1.0 / (0.38 * sr))
  } else if is_harpsichord {
    @math.exp(-1.0 / (0.55 * sr))
  } else if is_bowed || is_wind {
    1.0
  } else {
    @math.exp(-1.0 / (0.95 * sr))
  }
  let overtone_damp_mul = if is_plucked || is_harpsichord {
    @math.exp(-1.0 / (0.14 * sr))
  } else if is_bowed || is_wind {
    1.0
  } else {
    @math.exp(-1.0 / (0.28 * sr))
  }
  let rel_mul = @math.exp(-1.0 / (0.028 * sr))

  // Stereo pan (-0.55 .. +0.55)
  let reg_pan = (pitch_f - 60.0) / 48.0 * 0.22
  let trk_pan = if ev.track_idx % 2 == 1 { -0.14 } else { 0.14 }
  let pan = (reg_pan + trk_pan).clamp(min=-0.6, max=0.6)
  let gain_l = 0.72 * (1.0 - pan * 0.5)
  let gain_r = 0.72 * (1.0 + pan * 0.5)

  let use_vibrato = (is_bowed || is_wind) && ev.dur_sec > 0.22
  let vib_delay_frames = (0.18 * sr).to_int()
  let vib_step = 5.3 / sr
  let mut vib_phase = 0.0

  let base_step = freq / sr
  let mut phase = 0.0
  let mut env = 0.0
  let attack_inc = peak / attack_frames.to_double()
  let mut ot_env = 1.0

  for i in start_frame..<end_frame {
    let rel_i = i - start_frame
    if rel_i < attack_frames {
      env += attack_inc
    } else if rel_i < hold_frames {
      env *= sustain_mul
    } else {
      env *= rel_mul
    }

    let step = if use_vibrato && rel_i > vib_delay_frames {
      vib_phase += vib_step
      if vib_phase >= 1.0 {
        vib_phase -= 1.0
      }
      let vib_val = sin_tab[(vib_phase * 4096.0).to_int() & 4095]
      base_step * (1.0 + vib_val * 0.0038)
    } else {
      base_step
    }

    phase += step
    if phase >= 1.0 {
      phase -= 1.0
    }
    let idx1 = (phase * 4096.0).to_int() & 4095
    let idx2 = (idx1 * 2) & 4095
    let idx3 = (idx1 * 3) & 4095
    let idx4 = (idx1 * 4) & 4095

    let wave = w1 * sin_tab[idx1] +
      (g2 * sin_tab[idx2] + g3 * sin_tab[idx3] + g4 * sin_tab[idx4]) * ot_env
    ot_env *= overtone_damp_mul

    let s = wave * env
    left_buf[i] += s * gain_l
    right_buf[i] += s * gain_r
  }
}

///|
/// Synthesize this `MidiFile` into standard 16-bit Stereo Linear PCM `.wav` bytes
/// purely in MoonBit (honoring Tempo maps, GM instruments, Channel 10 Percussion drums,
/// CC64 sustain pedal, CC11 expression hairpins, and 14-bit microtonal PitchBend).
pub fn MidiFile::to_wav_bytes(
  self : MidiFile,
  sample_rate~ : Int32 = 44100,
) -> Bytes {
  let sr_int = sample_rate.clamp(min=8000, max=96000)
  let sr = sr_int.to_double()
  let (segs, score_sec) = build_tempo_segments(self)
  let render_sec = if score_sec > 0.05 { score_sec + 0.45 } else { 0.25 }
  let total_frames = (render_sec * sr).to_int().clamp(min=64, max=sr_int * 600)

  let sin_tab = FixedArray::make(4096, 0.0)
  let two_pi = 2.0 * @math.PI
  for i in 0..<4096 {
    sin_tab[i] = @math.sin(i.to_double() * two_pi / 4096.0)
  }

  let left_buf = FixedArray::make(total_frames, 0.0)
  let right_buf = FixedArray::make(total_frames, 0.0)

  let events = extract_synth_events(self, segs)
  for ev in events {
    if ev.channel == 9 {
      render_drum_voice(left_buf, right_buf, total_frames, sr, sin_tab, ev)
    } else {
      render_melodic_voice(left_buf, right_buf, total_frames, sr, sin_tab, ev)
    }
  }

  // Lightweight stereo room ambience (37ms L -> R, 53ms R -> L cross-delay at 14% wet)
  let d_l = (0.037 * sr).to_int().clamp(min=1, max=4096)
  let d_r = (0.053 * sr).to_int().clamp(min=1, max=8192)
  for i in 0..<total_frames {
    if i >= d_l {
      right_buf[i] += left_buf[i - d_l] * 0.13
    }
    if i >= d_r {
      left_buf[i] += right_buf[i - d_r] * 0.13
    }
  }

  // Encode RIFF WAVE 16-bit Stereo PCM
  let data_bytes = total_frames * 4
  let out = @buffer.Buffer(capacity=44 + data_bytes)
  out.write_bytesview(b"RIFF")
  out.write_int_le(36 + data_bytes)
  out.write_bytesview(b"WAVE")
  out.write_bytesview(b"fmt ")
  out.write_int_le(16)
  out.write_uint16_le(1) // AudioFormat = 1 (PCM)
  out.write_uint16_le(2) // NumChannels = 2 (Stereo)
  out.write_int_le(sr_int) // SampleRate
  out.write_int_le(sr_int * 4) // ByteRate
  out.write_uint16_le(4) // BlockAlign
  out.write_uint16_le(16) // BitsPerSample = 16
  out.write_bytesview(b"data")
  out.write_int_le(data_bytes)

  for i in 0..<total_frames {
    let raw_l = left_buf[i] * 1.45
    let raw_r = right_buf[i] * 1.45
    // Smooth soft-clipping limiter
    let lim_l = @math.tanh(raw_l)
    let lim_r = @math.tanh(raw_r)
    let pcm_l = (lim_l * 32760.0).to_int().clamp(min=-32767, max=32767)
    let pcm_r = (lim_r * 32760.0).to_int().clamp(min=-32767, max=32767)
    out.write_uint16_le((pcm_l & 0xFFFF).to_uint16())
    out.write_uint16_le((pcm_r & 0xFFFF).to_uint16())
  }
  out.to_bytes()
}
