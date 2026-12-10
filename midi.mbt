///|
/// Write a non-negative integer as a MIDI Variable-Length Quantity (7 bits per byte, MSB continuation).
pub fn write_vlq(buf : @buffer.Buffer, value : Int32) -> Unit {
  let v = if value < 0 { 0 } else { value }
  let bytes : Array[Byte] = [(v & 0x7F).to_byte()]
  let mut rem = v >> 7
  while rem > 0 {
    bytes.push(((rem & 0x7F) | 0x80).to_byte())
    rem = rem >> 7
  }
  for i = bytes.length() - 1; i >= 0; i = i - 1 {
    buf.write_byte(bytes[i])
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
    NoteOn(..) => 7
  }
}

///|
fn encode_event_payload(buf : @buffer.Buffer, kind : MidiEventKind) -> Unit {
  match kind {
    TrackName(name) => {
      let utf8_bytes = @utf8.encode(name)
      buf.write_byte(0xFF)
      buf.write_byte(0x03)
      write_vlq(buf, utf8_bytes.length())
      buf.write_bytesview(utf8_bytes)
    }
    Text(text) => {
      let utf8_bytes = @utf8.encode(text)
      buf.write_byte(0xFF)
      buf.write_byte(0x01)
      write_vlq(buf, utf8_bytes.length())
      buf.write_bytesview(utf8_bytes)
    }
    Tempo(us_per_quarter) => {
      let us = us_per_quarter.clamp(min=1, max=0xFF_FFFF)
      buf.write_byte(0xFF)
      buf.write_byte(0x51)
      buf.write_byte(0x03)
      buf.write_byte(((us >> 16) & 0xFF).to_byte())
      buf.write_byte(((us >> 8) & 0xFF).to_byte())
      buf.write_byte((us & 0xFF).to_byte())
    }
    TimeSignature(num~, den_pow2~, clocks_per_click~) => {
      buf.write_byte(0xFF)
      buf.write_byte(0x58)
      buf.write_byte(0x04)
      buf.write_byte((num & 0xFF).to_byte())
      buf.write_byte((den_pow2 & 0xFF).to_byte())
      buf.write_byte((clocks_per_click & 0xFF).to_byte())
      buf.write_byte(0x08)
    }
    KeySignature(fifths~, is_minor~) => {
      buf.write_byte(0xFF)
      buf.write_byte(0x59)
      buf.write_byte(0x02)
      buf.write_byte((fifths & 0xFF).to_byte())
      buf.write_byte(if is_minor { 0x01 } else { 0x00 })
    }
    ProgramChange(channel~, program~) => {
      buf.write_byte((0xC0 | (channel & 0x0F)).to_byte())
      buf.write_byte((program & 0x7F).to_byte())
    }
    NoteOn(channel~, pitch~, velocity~) => {
      buf.write_byte((0x90 | (channel & 0x0F)).to_byte())
      buf.write_byte((pitch & 0x7F).to_byte())
      buf.write_byte((velocity & 0x7F).to_byte())
    }
    NoteOff(channel~, pitch~, velocity~) => {
      buf.write_byte((0x80 | (channel & 0x0F)).to_byte())
      buf.write_byte((pitch & 0x7F).to_byte())
      buf.write_byte((velocity & 0x7F).to_byte())
    }
  }
}

///|
fn encode_track_chunk(track : MidiTrack) -> Bytes {
  let indexed : Array[(Int32, MidiEvent)] = []
  for idx, ev in track.events {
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

  let body = @buffer.Buffer(capacity=indexed.length() * 6 + 16)
  let mut last_tick = 0
  for pair in indexed {
    let (_, ev) = pair
    let tick = if ev.tick < last_tick { last_tick } else { ev.tick }
    let delta = tick - last_tick
    write_vlq(body, delta)
    encode_event_payload(body, ev.kind)
    last_tick = tick
  }
  // Standard MIDI End-of-Track meta event (`00 FF 2F 00`)
  body.write_byte(0x00)
  body.write_byte(0xFF)
  body.write_byte(0x2F)
  body.write_byte(0x00)
  body.to_bytes()
}

///|
/// Serialize this `MidiFile` into Standard MIDI File (`.mid`) binary bytes.
pub fn MidiFile::to_bytes(self : MidiFile) -> Bytes {
  let out = @buffer.Buffer(capacity=1024)
  // Header chunk `MThd`
  out.write_bytesview(b"MThd")
  out.write_int_be(6)
  out.write_uint16_be(self.format.to_uint16())
  out.write_uint16_be(self.tracks.length().to_uint16())
  out.write_uint16_be(self.ticks_per_quarter.to_uint16())

  // Track chunks `MTrk`
  for track in self.tracks {
    let body_bytes = encode_track_chunk(track)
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
/// Parse and validate a binary Standard MIDI File (`.mid`), returning a structural summary.
pub fn inspect_midi_bytes(data : BytesView) -> MidiSummary raise AbcError {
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
  let mut note_on_count = 0
  let mut note_off_count = 0
  let mut total_ticks = 0
  let track_names : Array[String] = []
  let tempos_us : Array[Int32] = []
  let programs : Array[Int32] = []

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
        if meta_type == 0x03 {
          let name = @utf8.decode(data[payload_start:payload_end]) catch {
            _ => "<non-utf8>"
          }
          track_names.push(name)
        } else if meta_type == 0x51 && meta_len == 3 {
          let us = (data[payload_start].to_int() << 16) |
            (data[payload_start + 1].to_int() << 8) |
            data[payload_start + 2].to_int()
          tempos_us.push(us)
        } else if meta_type == 0x2F {
          saw_eot = true
        }
        cur = payload_end
      } else if status == 0xF0 || status == 0xF7 {
        let (sysex_len, payload_start) = read_vlq(data, cur, trk_end)
        cur = payload_start + sysex_len
      } else {
        let high = status & 0xF0
        if high == 0xC0 || high == 0xD0 {
          if cur + 1 > trk_end {
            raise InvalidMidiError(
              message="Truncated 1-byte channel message in track \{t}",
            )
          }
          let d1 = data[cur].to_int()
          cur += 1
          if high == 0xC0 {
            programs.push(d1)
          }
        } else {
          if cur + 2 > trk_end {
            raise InvalidMidiError(
              message="Truncated 2-byte channel message in track \{t}",
            )
          }
          let _pitch = data[cur].to_int()
          let vel = data[cur + 1].to_int()
          cur += 2
          if high == 0x90 {
            if vel > 0 {
              note_on_count += 1
            } else {
              note_off_count += 1
            }
          } else if high == 0x80 {
            note_off_count += 1
          }
        }
      }
    }

    if !saw_eot {
      raise InvalidMidiError(
        message="Track \{t} missing End-of-Track meta event",
      )
    }
    if tick > total_ticks {
      total_ticks = tick
    }
    pos = trk_end
  }

  {
    format,
    track_count,
    ticks_per_quarter,
    note_on_count,
    note_off_count,
    total_ticks,
    track_names,
    tempos_us,
    programs,
  }
}
