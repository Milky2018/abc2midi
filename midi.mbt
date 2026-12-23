///|
/// Write a non-negative integer as a MIDI Variable-Length Quantity (7 bits per byte, MSB continuation)
/// directly into `buf` with zero heap allocations.
fn write_vlq(buf : @buffer.Buffer, value : Int32) -> Unit {
  let v = if value < 0 { 0 } else { value }
  if v < 0x80 {
    buf.write_byte(v.to_byte())
  } else if v < 0x4000 {
    buf.write_byte((((v >> 7) & 0x7F) | 0x80).to_byte())
    buf.write_byte((v & 0x7F).to_byte())
  } else if v < 0x20_0000 {
    buf.write_byte((((v >> 14) & 0x7F) | 0x80).to_byte())
    buf.write_byte((((v >> 7) & 0x7F) | 0x80).to_byte())
    buf.write_byte((v & 0x7F).to_byte())
  } else if v < 0x1000_0000 {
    buf.write_byte((((v >> 21) & 0x7F) | 0x80).to_byte())
    buf.write_byte((((v >> 14) & 0x7F) | 0x80).to_byte())
    buf.write_byte((((v >> 7) & 0x7F) | 0x80).to_byte())
    buf.write_byte((v & 0x7F).to_byte())
  } else {
    buf.write_byte((((v >> 28) & 0x07) | 0x80).to_byte())
    buf.write_byte((((v >> 21) & 0x7F) | 0x80).to_byte())
    buf.write_byte((((v >> 14) & 0x7F) | 0x80).to_byte())
    buf.write_byte((((v >> 7) & 0x7F) | 0x80).to_byte())
    buf.write_byte((v & 0x7F).to_byte())
  }
}

///|
fn event_priority(kind : MidiEventKind) -> Int32 {
  match kind {
    NoteOff(..) => 0
    TrackName(_) => 1
    Text(_) => 2
    TimeSignature(..) => 3
    KeySignature(..) => 4
    Tempo(_) => 5
    ProgramChange(..) => 6
    ControlChange(..) => 7
    PitchBend(..) => 8
    Lyric(_) => 9
    NoteOn(..) => 10
  }
}

///|
fn write_channel_status(
  buf : @buffer.Buffer,
  status : Int32,
  running_status : Ref[Int32],
  use_running : Bool,
) -> Unit {
  if use_running && running_status.val == status {
    return
  }
  buf.write_byte(status.to_byte())
  if use_running {
    running_status.val = status
  }
}

///|
fn encode_event_payload(
  buf : @buffer.Buffer,
  kind : MidiEventKind,
  running_status : Ref[Int32],
  use_running : Bool,
) -> Unit {
  match kind {
    TrackName(name) => {
      running_status.val = 0
      let utf8_bytes = @utf8.encode(name)
      buf.write_byte(0xFF)
      buf.write_byte(0x03)
      write_vlq(buf, utf8_bytes.length())
      buf.write_bytesview(utf8_bytes)
    }
    Text(text) => {
      running_status.val = 0
      let utf8_bytes = @utf8.encode(text)
      buf.write_byte(0xFF)
      buf.write_byte(0x01)
      write_vlq(buf, utf8_bytes.length())
      buf.write_bytesview(utf8_bytes)
    }
    Lyric(syllable) => {
      running_status.val = 0
      let utf8_bytes = @utf8.encode(syllable)
      buf.write_byte(0xFF)
      buf.write_byte(0x05)
      write_vlq(buf, utf8_bytes.length())
      buf.write_bytesview(utf8_bytes)
    }
    Tempo(us_per_quarter) => {
      running_status.val = 0
      let us = us_per_quarter.clamp(min=1, max=0xFF_FFFF)
      buf.write_byte(0xFF)
      buf.write_byte(0x51)
      buf.write_byte(0x03)
      buf.write_byte(((us >> 16) & 0xFF).to_byte())
      buf.write_byte(((us >> 8) & 0xFF).to_byte())
      buf.write_byte((us & 0xFF).to_byte())
    }
    TimeSignature(num~, den_pow2~, clocks_per_click~) => {
      running_status.val = 0
      buf.write_byte(0xFF)
      buf.write_byte(0x58)
      buf.write_byte(0x04)
      buf.write_byte((num & 0xFF).to_byte())
      buf.write_byte((den_pow2 & 0xFF).to_byte())
      buf.write_byte((clocks_per_click & 0xFF).to_byte())
      buf.write_byte(0x08)
    }
    KeySignature(fifths~, is_minor~) => {
      running_status.val = 0
      buf.write_byte(0xFF)
      buf.write_byte(0x59)
      buf.write_byte(0x02)
      buf.write_byte((fifths & 0xFF).to_byte())
      buf.write_byte(if is_minor { 0x01 } else { 0x00 })
    }
    ProgramChange(channel~, program~) => {
      write_channel_status(
        buf,
        0xC0 | (channel & 0x0F),
        running_status,
        use_running,
      )
      buf.write_byte((program & 0x7F).to_byte())
    }
    ControlChange(channel~, controller~, value~) => {
      write_channel_status(
        buf,
        0xB0 | (channel & 0x0F),
        running_status,
        use_running,
      )
      buf.write_byte((controller & 0x7F).to_byte())
      buf.write_byte((value & 0x7F).to_byte())
    }
    PitchBend(channel~, value~) => {
      let v = value.clamp(min=0, max=16383)
      write_channel_status(
        buf,
        0xE0 | (channel & 0x0F),
        running_status,
        use_running,
      )
      buf.write_byte((v & 0x7F).to_byte())
      buf.write_byte(((v >> 7) & 0x7F).to_byte())
    }
    NoteOn(channel~, pitch~, velocity~) => {
      write_channel_status(
        buf,
        0x90 | (channel & 0x0F),
        running_status,
        use_running,
      )
      buf.write_byte((pitch & 0x7F).to_byte())
      buf.write_byte((velocity & 0x7F).to_byte())
    }
    NoteOff(channel~, pitch~, velocity~) =>
      if use_running {
        // Under Running Status, encode NoteOff as `NoteOn(vel=0)` so consecutive
        // NoteOn/NoteOff events on the same channel omit status bytes.
        write_channel_status(buf, 0x90 | (channel & 0x0F), running_status, true)
        buf.write_byte((pitch & 0x7F).to_byte())
        buf.write_byte(0x00)
      } else {
        buf.write_byte((0x80 | (channel & 0x0F)).to_byte())
        buf.write_byte((pitch & 0x7F).to_byte())
        buf.write_byte((velocity & 0x7F).to_byte())
      }
  }
}

///|
fn encode_track_chunk(track : MidiTrack, use_running : Bool) -> Bytes {
  let events = track.events
  let n = events.length()
  let body = @buffer.Buffer(capacity=n * 4 + 32)
  let running_status = Ref(0)
  let mut last_tick = 0

  if n > 0 && n < 0x0800_0000 {
    // Pack `(tick: 31b) << 31 | (priority: 4b) << 27 | (index: 27b)` into an unboxed
    // `FixedArray[UInt64]` for zero-tuple-allocation stable sorting.
    let keys : FixedArray[UInt64] = FixedArray::make(n, 0UL)
    let mut already_sorted = true
    let mut prev_key = 0UL
    for idx, ev in events {
      let t = (if ev.tick < 0 { 0 } else { ev.tick })
        .reinterpret_as_uint()
        .to_uint64()
      let p = event_priority(ev.kind).reinterpret_as_uint().to_uint64()
      let key = (t << 31) | (p << 27) | idx.reinterpret_as_uint().to_uint64()
      keys[idx] = key
      if key < prev_key {
        already_sorted = false
      }
      prev_key = key
    }
    if !already_sorted {
      keys.sort()
    }
    for key in keys {
      let ev = events[(key & 0x07FF_FFFFUL).to_int()]
      let tick = if ev.tick < last_tick { last_tick } else { ev.tick }
      write_vlq(body, tick - last_tick)
      encode_event_payload(body, ev.kind, running_status, use_running)
      last_tick = tick
    }
  } else if n > 0 {
    let indexed : Array[(Int32, MidiEvent)] = []
    for idx, ev in events {
      indexed.push((idx, ev))
    }
    indexed.sort_by((a, b) => {
      let (idx_a, ev_a) = a
      let (idx_b, ev_b) = b
      if ev_a.tick != ev_b.tick {
        ev_a.tick.compare(ev_b.tick)
      } else {
        let pa = event_priority(ev_a.kind)
        let pb = event_priority(ev_b.kind)
        if pa != pb {
          pa.compare(pb)
        } else {
          idx_a.compare(idx_b)
        }
      }
    })
    for pair in indexed {
      let (_, ev) = pair
      let tick = if ev.tick < last_tick { last_tick } else { ev.tick }
      write_vlq(body, tick - last_tick)
      encode_event_payload(body, ev.kind, running_status, use_running)
      last_tick = tick
    }
  }

  // Standard MIDI End-of-Track meta event (`00 FF 2F 00`)
  body.write_byte(0x00)
  body.write_byte(0xFF)
  body.write_byte(0x2F)
  body.write_byte(0x00)
  body.to_bytes()
}

///|
/// Convert a multi-track Format 1 `MidiFile` into an equivalent single-track
/// SMF Format 0 `MidiFile` preserving all channels, notes, lyrics, and conductor meta events.
pub fn MidiFile::to_format0(self : MidiFile) -> MidiFile {
  if self.format == 0 && self.tracks.length() <= 1 {
    return self
  }
  let title = if self.tracks.get(0) is Some(t0) { t0.name } else { "Untitled" }
  let notes : Array[MidiNote] = []
  let lyrics : Array[MidiLyric] = []
  let events : Array[MidiEvent] = []
  let mut first_ch : Int32? = None
  let mut first_prog : Int32? = None

  for t_idx, trk in self.tracks {
    if first_ch is None && trk.channel is Some(c) {
      first_ch = Some(c)
    }
    if first_prog is None && trk.program is Some(p) {
      first_prog = Some(p)
    }
    for n in trk.notes {
      notes.push(n)
    }
    for lyr in trk.lyrics {
      lyrics.push(lyr)
    }
    for ev in trk.events {
      if t_idx > 0 && ev.kind is TrackName(_) {
        continue
      }
      events.push(ev)
    }
  }
  notes.sort_by((a, b) => {
    if a.start_tick != b.start_tick {
      a.start_tick.compare(b.start_tick)
    } else if a.channel != b.channel {
      a.channel.compare(b.channel)
    } else {
      a.pitch.compare(b.pitch)
    }
  })
  lyrics.sort_by((a, b) => a.tick.compare(b.tick))
  {
    format: 0,
    ticks_per_quarter: self.ticks_per_quarter,
    tracks: [
      {
        name: title,
        channel: first_ch,
        program: first_prog,
        notes,
        lyrics,
        events,
      },
    ],
  }
}

///|
/// Serialize this `MidiFile` into Standard MIDI File (`.mid`) binary bytes.
/// Set `running_status=true` to compress repeated channel status bytes (`~25-30%` smaller `.mid`).
pub fn MidiFile::to_bytes(
  self : MidiFile,
  running_status~ : Bool = false,
) -> Bytes {
  let mut est_events = 0
  for track in self.tracks {
    est_events += track.events.length()
  }
  let out = @buffer.Buffer(capacity=est_events * 4 + 64)
  out.write_bytesview(b"MThd")
  out.write_int_be(6)
  out.write_uint16_be(self.format.to_uint16())
  out.write_uint16_be(self.tracks.length().to_uint16())
  out.write_uint16_be(self.ticks_per_quarter.to_uint16())

  for track in self.tracks {
    let body_bytes = encode_track_chunk(track, running_status)
    out.write_bytesview(b"MTrk")
    out.write_int_be(body_bytes.length())
    out.write_bytesview(body_bytes)
  }
  out.to_bytes()
}

///|
/// Total length of the `MidiFile` in MIDI ticks across all tracks.
pub fn MidiFile::total_ticks(self : MidiFile) -> Int32 {
  let mut max_tick = 0
  for track in self.tracks {
    for ev in track.events {
      if ev.tick > max_tick {
        max_tick = ev.tick
      }
    }
  }
  max_tick
}

///|
/// Compute exact playback duration in seconds, accounting for all tempo changes.
pub fn MidiFile::duration_seconds(self : MidiFile) -> Double {
  let end_tick = self.total_ticks()
  if end_tick <= 0 || self.ticks_per_quarter <= 0 {
    return 0.0
  }
  let tempo_changes : Array[(Int32, Int32)] = []
  for track in self.tracks {
    for ev in track.events {
      if ev.kind is Tempo(us) {
        tempo_changes.push((ev.tick, us))
      }
    }
  }
  tempo_changes.sort_by((a, b) => a.0.compare(b.0))
  let tpq = self.ticks_per_quarter.to_double()
  let mut cur_tick = 0
  let mut cur_us = 500_000
  let mut total_sec = 0.0
  for change in tempo_changes {
    let (t_tick, next_us) = change
    let clamped_tick = t_tick.clamp(min=cur_tick, max=end_tick)
    if clamped_tick > cur_tick {
      let delta_ticks = (clamped_tick - cur_tick).to_double()
      total_sec += delta_ticks / tpq * (cur_us.to_double() / 1_000_000.0)
      cur_tick = clamped_tick
    }
    cur_us = next_us
  }
  if end_tick > cur_tick {
    let delta_ticks = (end_tick - cur_tick).to_double()
    total_sec += delta_ticks / tpq * (cur_us.to_double() / 1_000_000.0)
  }
  total_sec
}

///|
fn read_u16_be(data : BytesView, pos : Int32) -> Int32 raise AbcError {
  if pos + 2 > data.length() {
    raise InvalidMidiError(
      message="Unexpected EOF reading u16 at offset \{pos}",
    )
  }
  (data[pos].to_int() << 8) | data[pos + 1].to_int()
}

///|
fn read_u32_be(data : BytesView, pos : Int32) -> Int32 raise AbcError {
  if pos + 4 > data.length() {
    raise InvalidMidiError(
      message="Unexpected EOF reading u32 at offset \{pos}",
    )
  }
  (data[pos].to_int() << 24) |
  (data[pos + 1].to_int() << 16) |
  (data[pos + 2].to_int() << 8) |
  data[pos + 3].to_int()
}

///|
fn read_vlq(
  data : BytesView,
  start : Int32,
  limit : Int32,
) -> (Int32, Int32) raise AbcError {
  let mut pos = start
  let mut value = 0
  let mut count = 0
  while pos < limit && count < 4 {
    let b = data[pos].to_int()
    pos += 1
    count += 1
    value = (value << 7) | (b & 0x7F)
    if (b & 0x80) == 0 {
      return (value, pos)
    }
  }
  raise InvalidMidiError(
    message="Invalid or truncated VLQ at byte offset \{start}",
  )
}

///|
/// Decode a binary Standard MIDI File (`.mid`, SMF Format 0 or Format 1) back into a full
/// structured `MidiFile` with reconstructed `MidiEvent`s, paired `MidiNote`s, and `MidiLyric`s.
pub fn MidiFile::from_bytes(data : BytesView) -> MidiFile raise AbcError {
  if data.length() < 14 {
    raise InvalidMidiError(message="MIDI data shorter than 14-byte MThd header")
  }
  guard data[0:4] == b"MThd" else {
    raise InvalidMidiError(message="Missing 'MThd' magic header")
  }
  let hdr_len = read_u32_be(data, 4)
  if hdr_len < 6 || 8 + hdr_len > data.length() {
    raise InvalidMidiError(message="Invalid MThd header length \{hdr_len}")
  }
  let format = read_u16_be(data, 8)
  let track_count = read_u16_be(data, 10)
  let ticks_per_quarter = read_u16_be(data, 12)

  let mut pos = 8 + hdr_len
  let tracks : Array[MidiTrack] = []

  for t in 0..<track_count {
    if pos + 8 > data.length() {
      raise InvalidMidiError(message="Truncated MTrk header at track \{t}")
    }
    guard data[pos:pos + 4] == b"MTrk" else {
      raise InvalidMidiError(message="Missing 'MTrk' magic at track \{t}")
    }
    let trk_len = read_u32_be(data, pos + 4)
    let trk_start = pos + 8
    let trk_end = trk_start + trk_len
    if trk_len < 0 || trk_end > data.length() {
      raise InvalidMidiError(
        message="Track \{t} length \{trk_len} exceeds file size",
      )
    }

    let mut cur = trk_start
    let mut tick = 0
    let mut running_status = 0
    let mut saw_eot = false
    let mut trk_name = "Track \{t}"
    let mut trk_channel : Int32? = None
    let mut trk_program : Int32? = None
    let events : Array[MidiEvent] = []
    let notes : Array[MidiNote] = []
    let lyrics : Array[MidiLyric] = []
    // Active NoteOn FIFO queues keyed by `(channel, pitch)` -> `Array[(start_tick, velocity)]`
    let active_on : Map[(Int32, Int32), Array[(Int32, Int32)]] = Map([])

    while cur < trk_end {
      let (delta, next_cur) = read_vlq(data, cur, trk_end)
      tick += delta
      cur = next_cur
      if cur >= trk_end {
        raise InvalidMidiError(
          message="Unexpected end of track \{t} after delta-time",
        )
      }
      let first_byte = data[cur].to_int()
      let status = if (first_byte & 0x80) != 0 {
        cur += 1
        if first_byte < 0xF0 {
          running_status = first_byte
        }
        first_byte
      } else if running_status != 0 {
        running_status
      } else {
        raise InvalidMidiError(
          message="Data byte without running status in track \{t}",
        )
      }

      if status == 0xFF {
        if cur >= trk_end {
          raise InvalidMidiError(message="Truncated meta event in track \{t}")
        }
        let meta_type = data[cur].to_int()
        cur += 1
        let (meta_len, payload_start) = read_vlq(data, cur, trk_end)
        let payload_end = payload_start + meta_len
        if payload_end > trk_end {
          raise InvalidMidiError(
            message="Meta event payload overflows track \{t}",
          )
        }
        let payload = data[payload_start:payload_end]
        match meta_type {
          0x01 => {
            let txt = @utf8.decode(payload) catch { _ => "<non-utf8>" }
            events.push({ tick, kind: Text(txt), })
          }
          0x03 => {
            let nm = @utf8.decode(payload) catch { _ => "<non-utf8>" }
            trk_name = nm
            events.push({ tick, kind: TrackName(nm), })
          }
          0x05 => {
            let lyr = @utf8.decode(payload) catch { _ => "<non-utf8>" }
            lyrics.push({ tick, text: lyr, })
            events.push({ tick, kind: Lyric(lyr), })
          }
          0x51 if meta_len == 3 => {
            let us = (payload[0].to_int() << 16) |
              (payload[1].to_int() << 8) |
              payload[2].to_int()
            events.push({ tick, kind: Tempo(us), })
          }
          0x58 if meta_len >= 3 => {
            let nn = payload[0].to_int()
            let dd = payload[1].to_int()
            let cc = payload[2].to_int()
            events.push({
              tick,
              kind: TimeSignature(num=nn, den_pow2=dd, clocks_per_click=cc),
            })
          }
          0x59 if meta_len >= 2 => {
            let raw_sf = payload[0].to_int()
            let fifths = if raw_sf >= 128 { raw_sf - 256 } else { raw_sf }
            let is_minor = payload[1].to_int() != 0
            events.push({ tick, kind: KeySignature(fifths~, is_minor~), })
          }
          0x2F => saw_eot = true
          _ => ()
        }
        cur = payload_end
        if saw_eot {
          break
        }
      } else if status == 0xF0 || status == 0xF7 {
        let (sysex_len, payload_start) = read_vlq(data, cur, trk_end)
        let payload_end = payload_start + sysex_len
        if payload_end > trk_end {
          raise InvalidMidiError(message="SysEx overflows track \{t}")
        }
        cur = payload_end
      } else if status >= 0xF1 && status <= 0xFE {
        let skip = match status {
          0xF2 => 2
          0xF1 | 0xF3 => 1
          _ => 0
        }
        if cur + skip > trk_end {
          raise InvalidMidiError(
            message="Truncated system common message in track \{t}",
          )
        }
        cur += skip
      } else {
        let high = status & 0xF0
        let ch = status & 0x0F
        if trk_channel is None {
          trk_channel = Some(ch)
        }
        if high == 0xC0 || high == 0xD0 {
          if cur + 1 > trk_end {
            raise InvalidMidiError(
              message="Truncated 1-byte channel message in track \{t}",
            )
          }
          let d1 = data[cur].to_int()
          cur += 1
          if high == 0xC0 {
            trk_program = Some(d1)
            events.push({ tick, kind: ProgramChange(channel=ch, program=d1), })
          }
        } else {
          if cur + 2 > trk_end {
            raise InvalidMidiError(
              message="Truncated 2-byte channel message in track \{t}",
            )
          }
          let d1 = data[cur].to_int()
          let d2 = data[cur + 1].to_int()
          cur += 2
          match high {
            0x90 =>
              if d2 > 0 {
                events.push({
                  tick,
                  kind: NoteOn(channel=ch, pitch=d1, velocity=d2),
                })
                let q = match active_on.get((ch, d1)) {
                  Some(arr) => arr
                  None => {
                    let arr : Array[(Int32, Int32)] = []
                    active_on[(ch, d1)] = arr
                    arr
                  }
                }
                q.push((tick, d2))
              } else if active_on.get((ch, d1)) is Some(q) && q.length() > 0 {
                let (st, vel) = q.remove(0)
                let dur = if tick > st { tick - st } else { 1 }
                let off_tick = st + dur
                events.push({
                  tick: off_tick,
                  kind: NoteOff(channel=ch, pitch=d1, velocity=0),
                })
                notes.push({
                  start_tick: st,
                  duration_ticks: dur,
                  channel: ch,
                  pitch: d1,
                  velocity: vel,
                })
              } else {
                events.push({
                  tick,
                  kind: NoteOff(channel=ch, pitch=d1, velocity=0),
                })
              }
            0x80 =>
              if active_on.get((ch, d1)) is Some(q) && q.length() > 0 {
                let (st, vel) = q.remove(0)
                let dur = if tick > st { tick - st } else { 1 }
                let off_tick = st + dur
                events.push({
                  tick: off_tick,
                  kind: NoteOff(channel=ch, pitch=d1, velocity=d2),
                })
                notes.push({
                  start_tick: st,
                  duration_ticks: dur,
                  channel: ch,
                  pitch: d1,
                  velocity: vel,
                })
              } else {
                events.push({
                  tick,
                  kind: NoteOff(channel=ch, pitch=d1, velocity=d2),
                })
              }
            0xB0 =>
              events.push({
                tick,
                kind: ControlChange(channel=ch, controller=d1, value=d2),
              })
            0xE0 => {
              let bend = (d1 & 0x7F) | ((d2 & 0x7F) << 7)
              events.push({ tick, kind: PitchBend(channel=ch, value=bend), })
            }
            _ => ()
          }
        }
      }
    }

    if !saw_eot {
      raise InvalidMidiError(
        message="Track \{t} missing End-of-Track meta event",
      )
    }
    notes.sort_by((a, b) => {
      if a.start_tick != b.start_tick {
        a.start_tick.compare(b.start_tick)
      } else {
        a.pitch.compare(b.pitch)
      }
    })
    tracks.push({
      name: trk_name,
      channel: trk_channel,
      program: trk_program,
      notes,
      lyrics,
      events,
    })
    pos = trk_end
  }

  { format, ticks_per_quarter, tracks, }
}

///|
/// Parse and validate a binary Standard MIDI File (`.mid`), returning a structural summary.
pub fn inspect_midi_bytes(data : BytesView) -> MidiSummary raise AbcError {
  let decoded = MidiFile::from_bytes(data)
  let mut note_on_count = 0
  let mut note_off_count = 0
  let track_names : Array[String] = []
  let lyrics : Array[String] = []
  let tempos_us : Array[Int32] = []
  let programs : Array[Int32] = []

  for trk in decoded.tracks {
    for ev in trk.events {
      match ev.kind {
        TrackName(nm) => track_names.push(nm)
        Lyric(lyr) => lyrics.push(lyr)
        Tempo(us) => tempos_us.push(us)
        ProgramChange(program~, ..) => programs.push(program)
        NoteOn(..) => note_on_count += 1
        NoteOff(..) => note_off_count += 1
        _ => ()
      }
    }
  }

  {
    format: decoded.format,
    track_count: decoded.tracks.length(),
    ticks_per_quarter: decoded.ticks_per_quarter,
    note_on_count,
    note_off_count,
    total_ticks: decoded.total_ticks(),
    track_names,
    lyrics,
    tempos_us,
    programs,
  }
}
