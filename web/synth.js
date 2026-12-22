// Polyphonic General-MIDI-inspired Web Audio Synthesizer, Offline WAV Exporter & Lookahead Scheduler
// Zero external dependencies; renders Piano, Harpsichord, Guitar, Strings, Flute, Organ & Brass
// with velocity-sensitive filtering, stereo concert-hall convolution reverb, and exact tempo-map timing.

const GM_NAMES = {
  0: "Acoustic Grand Piano",
  6: "Harpsichord",
  8: "Celesta",
  19: "Church Organ",
  24: "Acoustic Guitar (Nylon)",
  25: "Acoustic Guitar (Steel)",
  40: "Violin / Fiddle",
  42: "Cello",
  45: "Pizzicato Strings",
  46: "Orchestral Harp",
  48: "String Ensemble",
  56: "Trumpet",
  71: "Clarinet",
  73: "Flute",
};

export function gmProgramName(prog) {
  if (GM_NAMES[prog] !== undefined) return GM_NAMES[prog];
  if (prog < 8) return `Piano (${prog})`;
  if (prog < 16) return `Chromatic Perc (${prog})`;
  if (prog < 24) return `Organ (${prog})`;
  if (prog < 32) return `Guitar (${prog})`;
  if (prog < 40) return `Bass (${prog})`;
  if (prog < 56) return `Strings (${prog})`;
  if (prog < 64) return `Brass (${prog})`;
  if (prog < 80) return `Woodwind (${prog})`;
  return `GM Program ${prog}`;
}

function midiToFreq(pitch, bend = 8192) {
  const bendSemis = ((bend ?? 8192) - 8192) / 4096;
  return 440 * Math.pow(2, (pitch + bendSemis - 69) / 12);
}

// Build a piece-wise linear tick <-> seconds timeline from the conductor Tempo Map
export function buildTempoTimeline(score) {
  const tpq = score.ticks_per_quarter || 480;
  const raw = Array.isArray(score.tempos) && score.tempos.length > 0
    ? [...score.tempos].sort((a, b) => a.tick - b.tick)
    : [{ tick: 0, us_per_quarter: 500000 }];

  const segments = [];
  let curTick = 0;
  let curSec = 0;
  let curUs = 500000;

  for (const item of raw) {
    const t = Math.max(curTick, item.tick);
    if (t > curTick) {
      const dt = t - curTick;
      const dSec = (dt / tpq) * (curUs / 1_000_000);
      segments.push({
        startTick: curTick,
        endTick: t,
        startSec: curSec,
        endSec: curSec + dSec,
        us: curUs,
      });
      curSec += dSec;
      curTick = t;
    }
    curUs = item.us_per_quarter;
  }

  const endTick = Math.max(curTick, score.total_ticks || 0);
  const tailSec = ((endTick - curTick) / tpq) * (curUs / 1_000_000);
  segments.push({
    startTick: curTick,
    endTick: endTick + tpq * 4,
    startSec: curSec,
    endSec: curSec + tailSec + (4 * curUs) / 1_000_000,
    us: curUs,
  });
  const totalSec = curSec + tailSec;

  function tickToSec(tick) {
    if (tick <= 0) return 0;
    for (const seg of segments) {
      if (tick <= seg.endTick) {
        return seg.startSec + ((tick - seg.startTick) / tpq) * (seg.us / 1_000_000);
      }
    }
    const last = segments[segments.length - 1];
    return last.startSec + ((tick - last.startTick) / tpq) * (last.us / 1_000_000);
  }

  function secToTick(sec) {
    if (sec <= 0) return 0;
    for (const seg of segments) {
      if (sec <= seg.endSec) {
        const dSec = sec - seg.startSec;
        return seg.startTick + (dSec / (seg.us / 1_000_000)) * tpq;
      }
    }
    return endTick;
  }

  return { tickToSec, secToTick, totalSec };
}

function createHallImpulseBuffer(audioCtx, durationSec, decay) {
  const rate = audioCtx.sampleRate;
  const len = Math.floor(rate * durationSec);
  const buf = audioCtx.createBuffer(2, len, rate);
  for (let ch = 0; ch < 2; ch++) {
    const data = buf.getChannelData(ch);
    let seed = ch === 0 ? 0x1234567 : 0x7654321;
    for (let i = 0; i < len; i++) {
      seed = (seed * 1664525 + 1013904223) >>> 0;
      const white = (seed / 0xffffffff) * 2 - 1;
      const env = Math.pow(1 - i / len, decay);
      data[i] = white * env * 0.5;
    }
  }
  return buf;
}

function createSynthBus(audioCtx, volumeValue = 1.0, withAnalyser = false) {
  const comp = audioCtx.createDynamicsCompressor();
  comp.threshold.value = -12;
  comp.knee.value = 14;
  comp.ratio.value = 3.5;
  comp.attack.value = 0.003;
  comp.release.value = 0.16;

  // Keep a single static routing graph (critical for macOS Safari WebKit, which incurs
  // buffer/partition latency spikes when ConvolverNodes are dynamically recreated).
  const voiceGate = audioCtx.createGain();
  voiceGate.gain.value = 1.0;

  const masterGain = audioCtx.createGain();
  masterGain.gain.value = volumeValue;

  const dryBus = audioCtx.createGain();
  dryBus.gain.value = 0.92;

  const reverbSend = audioCtx.createGain();
  reverbSend.gain.value = 0.18;

  const convolver = audioCtx.createConvolver();
  convolver.buffer = createHallImpulseBuffer(audioCtx, 0.85, 2.8);

  const reverbReturn = audioCtx.createGain();
  reverbReturn.gain.value = 1.0;

  dryBus.connect(comp);
  reverbSend.connect(convolver);
  convolver.connect(reverbReturn);
  reverbReturn.connect(comp);
  comp.connect(voiceGate);
  voiceGate.connect(masterGain);

  let analyser = null;
  if (withAnalyser) {
    analyser = audioCtx.createAnalyser();
    analyser.fftSize = 256;
    masterGain.connect(analyser);
    analyser.connect(audioCtx.destination);
  } else {
    masterGain.connect(audioCtx.destination);
  }

  return {
    masterGain,
    dryBus,
    reverbSend,
    reverbReturn,
    voiceGate,
    analyser,
  };
}

function createNoiseBuffer(audioCtx, durationSec = 0.8) {
  const rate = audioCtx.sampleRate;
  const len = Math.floor(rate * durationSec);
  const buf = audioCtx.createBuffer(1, len, rate);
  const data = buf.getChannelData(0);
  let seed = 0x517cc1b7;
  for (let i = 0; i < len; i++) {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    data[i] = (seed / 0xffffffff) * 2 - 1;
  }
  return buf;
}

function scheduleDrumOnBus(ctx, dryBus, reverbSend, noiseBuf, pitch, velocity, when) {
  const velNorm = Math.max(0.1, Math.min(1.0, velocity / 127));
  const peak = Math.pow(velNorm, 1.15) * 0.58;
  const envGain = ctx.createGain();
  const sources = [];

  if (pitch === 35 || pitch === 36) {
    // Bass Drum: rapid exponential pitch drop 155 Hz -> 46 Hz
    const osc = ctx.createOscillator();
    osc.type = "sine";
    osc.frequency.setValueAtTime(155, when);
    osc.frequency.exponentialRampToValueAtTime(46, when + 0.055);

    envGain.gain.setValueAtTime(peak * 1.35, when);
    envGain.gain.exponentialRampToValueAtTime(0.0001, when + 0.24);

    osc.connect(envGain);
    envGain.connect(dryBus);
    osc.start(when);
    osc.stop(when + 0.25);
    sources.push(osc);
  } else if (pitch === 38 || pitch === 40 || pitch === 39 || pitch === 37) {
    // Snare / Clap / Rimshot: filtered noise burst + 185 Hz shell body
    const noise = ctx.createBufferSource();
    noise.buffer = noiseBuf;
    const bp = ctx.createBiquadFilter();
    bp.type = "highpass";
    bp.frequency.setValueAtTime(750, when);

    const bodyOsc = ctx.createOscillator();
    bodyOsc.type = "triangle";
    bodyOsc.frequency.setValueAtTime(188, when);
    const bodyGain = ctx.createGain();
    bodyGain.gain.setValueAtTime(peak * 0.55, when);
    bodyGain.gain.exponentialRampToValueAtTime(0.0001, when + 0.09);

    envGain.gain.setValueAtTime(peak * 0.85, when);
    envGain.gain.exponentialRampToValueAtTime(0.0001, when + 0.19);

    noise.connect(bp);
    bp.connect(envGain);
    bodyOsc.connect(bodyGain);
    bodyGain.connect(dryBus);
    envGain.connect(dryBus);
    envGain.connect(reverbSend);

    noise.start(when);
    noise.stop(when + 0.21);
    bodyOsc.start(when);
    bodyOsc.stop(when + 0.11);
    sources.push(noise, bodyOsc);
  } else if (pitch === 42 || pitch === 44 || pitch === 46 || pitch === 49 || pitch === 51 || pitch === 53) {
    // Hi-Hats & Cymbals
    const dur = pitch === 42 || pitch === 44 ? 0.085 : pitch === 46 ? 0.32 : 0.65;
    const noise = ctx.createBufferSource();
    noise.buffer = noiseBuf;
    const hp = ctx.createBiquadFilter();
    hp.type = "highpass";
    hp.frequency.setValueAtTime(5200, when);

    envGain.gain.setValueAtTime(peak * 0.52, when);
    envGain.gain.exponentialRampToValueAtTime(0.0001, when + dur);

    noise.connect(hp);
    hp.connect(envGain);
    envGain.connect(dryBus);
    envGain.connect(reverbSend);

    noise.start(when);
    noise.stop(when + dur + 0.02);
    sources.push(noise);
  } else {
    // Toms & general percussion
    const baseF = 85 + Math.max(0, Math.min(30, pitch - 41)) * 6.5;
    const osc = ctx.createOscillator();
    osc.type = "sine";
    osc.frequency.setValueAtTime(baseF * 1.45, when);
    osc.frequency.exponentialRampToValueAtTime(baseF, when + 0.06);

    envGain.gain.setValueAtTime(peak * 0.95, when);
    envGain.gain.exponentialRampToValueAtTime(0.0001, when + 0.24);

    osc.connect(envGain);
    envGain.connect(dryBus);
    envGain.connect(reverbSend);
    osc.start(when);
    osc.stop(when + 0.26);
    sources.push(osc);
  }
  return { oscs: sources, gain: envGain, panner: envGain };
}

// Schedule a single note onto any AudioContext or OfflineAudioContext with strictly monotonic envelope times
function scheduleVoiceOnBus(ctx, dryBus, reverbSend, noiseBuf, channel, program, pitch, bend, velocity, when, rawDur, trackIdx) {
  if (channel === 9) {
    return scheduleDrumOnBus(ctx, dryBus, reverbSend, noiseBuf, pitch, velocity, when);
  }
  const dur = Math.max(0.018, rawDur);
  const freq = midiToFreq(pitch, bend);
  const velNorm = Math.max(0.1, Math.min(1.0, velocity / 127));

  const panner = ctx.createStereoPanner();
  const regPan = ((pitch - 60) / 48) * 0.22;
  const trkPan = trackIdx === 0 ? -0.08 : trackIdx % 2 === 1 ? 0.15 : -0.15;
  panner.pan.setValueAtTime(Math.max(-0.65, Math.min(0.65, regPan + trkPan)), when);

  const filter = ctx.createBiquadFilter();
  filter.type = "lowpass";

  const envGain = ctx.createGain();
  envGain.gain.setValueAtTime(0.0001, when);

  const oscs = [];
  // Full-bodied studio level (~3x louder than before while protected by DynamicsCompressor)
  const peak = Math.pow(velNorm, 1.2) * 0.52;
  let stopAt = when + dur + 0.16;

  if (program >= 6 && program <= 7) {
    // Harpsichord: plucked quill sawtooth + 4' upper octave stop
    const o1 = ctx.createOscillator();
    o1.type = "sawtooth";
    o1.frequency.setValueAtTime(freq, when);

    const o2 = ctx.createOscillator();
    o2.type = "triangle";
    o2.frequency.setValueAtTime(freq * 2, when);
    const g2 = ctx.createGain();
    g2.gain.value = 0.28;

    const tAttack = when + 0.004;
    const tDecay = Math.max(tAttack + 0.004, when + Math.min(dur, 0.32));
    const tEnd = Math.max(tDecay + 0.002, when + dur);
    const release = 0.09;

    filter.frequency.setValueAtTime(2400 + velNorm * 2800, when);
    filter.frequency.exponentialRampToValueAtTime(1000 + velNorm * 700, tDecay);

    o1.connect(filter);
    o2.connect(g2);
    g2.connect(filter);

    const sustain = Math.max(0.001, peak * 0.34);
    envGain.gain.linearRampToValueAtTime(peak * 0.92, tAttack);
    envGain.gain.exponentialRampToValueAtTime(sustain, tDecay);
    envGain.gain.setValueAtTime(sustain, tEnd);
    envGain.gain.exponentialRampToValueAtTime(0.0001, tEnd + release);

    oscs.push(o1, o2);
    stopAt = tEnd + release + 0.02;
  } else if ((program >= 24 && program <= 39) || program === 45 || program === 46) {
    // Plucked Acoustic Guitar / Harp / Pizzicato
    const o1 = ctx.createOscillator();
    o1.type = "triangle";
    o1.frequency.setValueAtTime(freq, when);

    const o2 = ctx.createOscillator();
    o2.type = "sawtooth";
    o2.frequency.setValueAtTime(freq, when);
    o2.detune.setValueAtTime(2.5, when);
    const g2 = ctx.createGain();
    g2.gain.value = 0.38;

    const tAttack = when + 0.005;
    const tDecay = Math.max(tAttack + 0.005, when + Math.min(dur, 0.42));
    const tEnd = Math.max(tDecay + 0.002, when + dur);
    const release = 0.14;

    filter.frequency.setValueAtTime(2000 + velNorm * 2300, when);
    filter.frequency.exponentialRampToValueAtTime(580 + velNorm * 450, when + 0.16);
    filter.Q.value = 1.1;

    o1.connect(filter);
    o2.connect(g2);
    g2.connect(filter);

    const decayTarget = Math.max(0.001, peak * 0.22);
    envGain.gain.linearRampToValueAtTime(peak * 1.05, tAttack);
    envGain.gain.exponentialRampToValueAtTime(decayTarget, tDecay);
    envGain.gain.setValueAtTime(decayTarget, tEnd);
    envGain.gain.exponentialRampToValueAtTime(0.0001, tEnd + release);

    oscs.push(o1, o2);
    stopAt = tEnd + release + 0.02;
  } else if (program >= 40 && program <= 55) {
    // Bowed Strings (Violin / Fiddle / Cello / Ensemble) with delayed vibrato
    const o1 = ctx.createOscillator();
    o1.type = "sawtooth";
    o1.frequency.setValueAtTime(freq, when);
    o1.detune.setValueAtTime(-4, when);

    const o2 = ctx.createOscillator();
    o2.type = "sawtooth";
    o2.frequency.setValueAtTime(freq, when);
    o2.detune.setValueAtTime(4, when);
    const g2 = ctx.createGain();
    g2.gain.value = 0.78;

    if (dur > 0.22) {
      const lfo = ctx.createOscillator();
      const lfoGain = ctx.createGain();
      lfo.frequency.setValueAtTime(5.6, when);
      lfoGain.gain.setValueAtTime(0.0, when);
      lfoGain.gain.linearRampToValueAtTime(9.0, when + 0.22);
      lfo.connect(lfoGain);
      lfoGain.connect(o1.detune);
      lfoGain.connect(o2.detune);
      oscs.push(lfo);
    }

    filter.frequency.setValueAtTime(1600 + velNorm * 2100, when);
    filter.Q.value = 0.8;

    o1.connect(filter);
    o2.connect(g2);
    g2.connect(filter);

    const attack = Math.max(0.005, Math.min(0.032, dur * 0.28));
    const tAttack = when + attack;
    const tEnd = Math.max(tAttack + 0.003, when + dur);
    const release = 0.11;

    envGain.gain.linearRampToValueAtTime(peak * 0.78, tAttack);
    envGain.gain.setValueAtTime(peak * 0.72, tEnd);
    envGain.gain.exponentialRampToValueAtTime(0.0001, tEnd + release);

    oscs.push(o1, o2);
    stopAt = tEnd + release + 0.02;
  } else if (program >= 64 && program <= 79) {
    // Flute & Woodwinds: warm airy fundamental + 2nd harmonic + gentle vibrato
    const o1 = ctx.createOscillator();
    o1.type = "sine";
    o1.frequency.setValueAtTime(freq, when);

    const o2 = ctx.createOscillator();
    o2.type = "triangle";
    o2.frequency.setValueAtTime(freq, when);
    const g2 = ctx.createGain();
    g2.gain.value = program === 73 ? 0.45 : 0.68;

    if (dur > 0.2) {
      const lfo = ctx.createOscillator();
      const lfoGain = ctx.createGain();
      lfo.frequency.setValueAtTime(5.1, when);
      lfoGain.gain.setValueAtTime(0.0, when);
      lfoGain.gain.linearRampToValueAtTime(7.5, when + 0.2);
      lfo.connect(lfoGain);
      lfoGain.connect(o1.detune);
      lfoGain.connect(o2.detune);
      oscs.push(lfo);
    }

    filter.frequency.setValueAtTime(1800 + velNorm * 1900, when);
    o1.connect(filter);
    o2.connect(g2);
    g2.connect(filter);

    const attack = Math.max(0.005, Math.min(0.026, dur * 0.25));
    const tAttack = when + attack;
    const tEnd = Math.max(tAttack + 0.003, when + dur);
    const release = 0.09;

    envGain.gain.linearRampToValueAtTime(peak * 0.96, tAttack);
    envGain.gain.setValueAtTime(peak * 0.9, tEnd);
    envGain.gain.exponentialRampToValueAtTime(0.0001, tEnd + release);

    oscs.push(o1, o2);
    stopAt = tEnd + release + 0.02;
  } else {
    // Acoustic Grand Piano & general keyboard default
    const o1 = ctx.createOscillator();
    o1.type = "triangle";
    o1.frequency.setValueAtTime(freq, when);

    const o2 = ctx.createOscillator();
    o2.type = "sawtooth";
    o2.frequency.setValueAtTime(freq, when);
    o2.detune.setValueAtTime(1.8, when);
    const g2 = ctx.createGain();
    g2.gain.value = 0.28;

    const o3 = ctx.createOscillator();
    o3.type = "sine";
    o3.frequency.setValueAtTime(freq * 2, when);
    const g3 = ctx.createGain();
    g3.gain.setValueAtTime(0.26 * velNorm, when);
    g3.gain.exponentialRampToValueAtTime(0.02, when + 0.14);

    const tAttack = when + 0.005;
    const tDecay = Math.max(tAttack + 0.005, when + Math.min(dur, 0.5));
    const tEnd = Math.max(tDecay + 0.002, when + dur);
    const release = 0.13;

    filter.frequency.setValueAtTime(1300 + velNorm * 2900, when);
    filter.frequency.exponentialRampToValueAtTime(800 + velNorm * 950, tDecay);

    o1.connect(filter);
    o2.connect(g2);
    g2.connect(filter);
    o3.connect(g3);
    g3.connect(filter);

    const sustainLevel = Math.max(0.001, peak * 0.36);
    envGain.gain.linearRampToValueAtTime(peak * 1.05, tAttack);
    envGain.gain.exponentialRampToValueAtTime(sustainLevel, tDecay);
    envGain.gain.setValueAtTime(sustainLevel, tEnd);
    envGain.gain.exponentialRampToValueAtTime(0.0001, tEnd + release);

    oscs.push(o1, o2, o3);
    stopAt = tEnd + release + 0.02;
  }

  filter.connect(envGain);
  envGain.connect(panner);
  panner.connect(dryBus);
  panner.connect(reverbSend);

  for (const osc of oscs) {
    osc.start(when);
    osc.stop(stopAt);
  }
  return { oscs, gain: envGain, panner };
}

function encodeAudioBufferToWavBlob(audioBuffer) {
  const numChannels = audioBuffer.numberOfChannels;
  const sampleRate = audioBuffer.sampleRate;
  const numFrames = audioBuffer.length;
  const bytesPerSample = 2;
  const blockAlign = numChannels * bytesPerSample;
  const dataSize = numFrames * blockAlign;
  const buffer = new ArrayBuffer(44 + dataSize);
  const view = new DataView(buffer);

  function writeAscii(offset, str) {
    for (let i = 0; i < str.length; i++) {
      view.setUint8(offset + i, str.charCodeAt(i));
    }
  }

  writeAscii(0, "RIFF");
  view.setUint32(4, 36 + dataSize, true);
  writeAscii(8, "WAVE");
  writeAscii(12, "fmt ");
  view.setUint32(16, 16, true); // PCM chunk size
  view.setUint16(20, 1, true); // AudioFormat = 1 (Linear PCM)
  view.setUint16(22, numChannels, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * blockAlign, true);
  view.setUint16(32, blockAlign, true);
  view.setUint16(34, 16, true); // 16-bit PCM
  writeAscii(36, "data");
  view.setUint32(40, dataSize, true);

  const channels = [];
  for (let c = 0; c < numChannels; c++) {
    channels.push(audioBuffer.getChannelData(c));
  }

  let offset = 44;
  for (let i = 0; i < numFrames; i++) {
    for (let c = 0; c < numChannels; c++) {
      const s = Math.max(-1, Math.min(1, channels[c][i]));
      view.setInt16(offset, s < 0 ? s * 0x8000 : s * 0x7fff, true);
      offset += 2;
    }
  }

  return new Blob([buffer], { type: "audio/wav" });
}

export class WebMidiSynth {
  constructor() {
    this.ctx = null;
    this.silentBuf = null;
    this.masterGain = null;
    this.voiceGate = null;
    this.reverbReturn = null;
    this.dryBus = null;
    this.reverbSend = null;
    this.noiseBuf = null;
    this.analyser = null;
    this.meterBuf = new Float32Array(256);
    this.activeNodes = new Set();

    this.score = null;
    this.timeline = null;
    this.flatNotes = [];
    this.trackStates = []; // [{ muted: false, solo: false }]

    this.volume = 1.0;
    this.isPlaying = false;
    this.speed = 1.0;
    this.playOffsetSec = 0;
    this.audioStartTime = 0;
    this._mutedAtCtxTime = -10;
    this.noteCursor = 0;
    this.timerId = null;
    this.onEnded = null;
  }

  // Must be invoked synchronously inside a trusted `click` or `keydown` handler:
  // Safari WebKit requires AudioContext creation/unlock + silent buffer kickstart
  // in the synchronous gesture call stack (without `pointerdown` or `await resume()`).
  _initAndUnlockSync() {
    if (!this.ctx) {
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      if (!AudioCtx) return false;
      try {
        this.ctx = new AudioCtx({ latencyHint: "interactive" });
      } catch (_) {
        this.ctx = new AudioCtx();
      }
      const bus = createSynthBus(this.ctx, this.volume, true);
      this.masterGain = bus.masterGain;
      this.voiceGate = bus.voiceGate;
      this.reverbReturn = bus.reverbReturn;
      this.dryBus = bus.dryBus;
      this.reverbSend = bus.reverbSend;
      this.noiseBuf = createNoiseBuffer(this.ctx);
      this.silentBuf = this.ctx.createBuffer(1, 1, this.ctx.sampleRate);
      this.analyser = bus.analyser;
    }

    if (this.ctx.state !== "running") {
      try {
        const kick = this.ctx.createBufferSource();
        kick.buffer = this.silentBuf;
        kick.connect(this.ctx.destination);
        kick.start(0);
      } catch (_) {}
      this.ctx.resume().catch(() => {});
    }
    return true;
  }

  setVolume(vol) {
    this.volume = Math.max(0, Math.min(2.0, vol));
    if (this.masterGain && this.ctx) {
      this.masterGain.gain.setTargetAtTime(this.volume, this.ctx.currentTime, 0.015);
    }
  }

  // Return instantaneous normalized audio output level 0..1 for the live VU meter
  getOutputLevel() {
    if (!this.analyser || !this.isPlaying) return 0;
    this.analyser.getFloatTimeDomainData(this.meterBuf);
    let sumSq = 0;
    for (let i = 0; i < this.meterBuf.length; i++) {
      const v = this.meterBuf[i];
      sumSq += v * v;
    }
    const rms = Math.sqrt(sumSq / this.meterBuf.length);
    return Math.min(1, rms * 4.2);
  }

  loadScore(score, preservePosition = true) {
    const prevSec = preservePosition ? this.getCurrentScoreSec() : 0;
    const wasPlaying = this.isPlaying;
    if (wasPlaying) {
      this.pause();
    }

    this.score = score;
    this.timeline = buildTempoTimeline(score);

    if (this.trackStates.length !== score.tracks.length) {
      this.trackStates = score.tracks.map(() => ({ muted: false, solo: false }));
    }

    const notes = [];
    score.tracks.forEach((trk, trackIdx) => {
      const program = trk.program || 0;
      const trackCh = trk.channel ?? 0;
      for (const n of trk.notes) {
        const startSec = this.timeline.tickToSec(n.start_tick);
        const soundTicks = n.sound_ticks ?? n.duration_ticks;
        const endSec = this.timeline.tickToSec(n.start_tick + soundTicks);
        notes.push({
          trackIdx,
          channel: n.channel ?? trackCh,
          program,
          pitch: n.pitch,
          bend: n.bend ?? 8192,
          velocity: n.velocity,
          startTick: n.start_tick,
          endTick: n.start_tick + n.duration_ticks,
          startSec,
          durSec: Math.max(0.02, endSec - startSec),
        });
      }
    });
    notes.sort((a, b) => a.startSec - b.startSec || a.pitch - b.pitch);
    this.flatNotes = notes;

    this.playOffsetSec = Math.min(prevSec, this.timeline.totalSec);
    if (wasPlaying && this.playOffsetSec < this.timeline.totalSec) {
      this._startPlaybackSync();
    }
  }

  isTrackAudible(trackIdx) {
    const anySolo = this.trackStates.some((s) => s.solo);
    const st = this.trackStates[trackIdx];
    if (!st) return true;
    if (anySolo) return st.solo;
    return !st.muted;
  }

  setSpeed(newSpeed) {
    const clamped = Math.max(0.4, Math.min(2.0, newSpeed));
    if (this.isPlaying && this.ctx) {
      this.playOffsetSec = this.getCurrentScoreSec();
      this.speed = clamped;
      this.silenceAllActiveNodes();
      this._reopenStaticVoiceGate();
      this.audioStartTime = this.ctx.currentTime + 0.005;
      this.seekCursorTo(this.playOffsetSec);
      this.scheduleSustainingNotesAt(this.playOffsetSec);
      this.scheduleWindow();
      return;
    }
    this.speed = clamped;
  }

  getCurrentScoreSec() {
    if (!this.timeline) return 0;
    if (!this.isPlaying || !this.ctx) {
      return this.playOffsetSec;
    }
    const elapsedWall = Math.max(0, this.ctx.currentTime - this.audioStartTime);
    return Math.min(this.timeline.totalSec, this.playOffsetSec + elapsedWall * this.speed);
  }

  // Hardware-compensated playback position for UI playhead & lyrics so visual cursor
  // aligns with what reaches speakers/Bluetooth headphones instead of leading by outputLatency.
  getVisualScoreSec() {
    if (!this.timeline) return 0;
    if (!this.isPlaying || !this.ctx) {
      return this.playOffsetSec;
    }
    let playoutCtxTime = this.ctx.currentTime;
    if (typeof this.ctx.getOutputTimestamp === "function") {
      const ts = this.ctx.getOutputTimestamp();
      if (ts && typeof ts.contextTime === "number" && ts.contextTime > 0) {
        playoutCtxTime = ts.contextTime;
      } else if (typeof this.ctx.outputLatency === "number" && this.ctx.outputLatency > 0) {
        playoutCtxTime = Math.max(0, this.ctx.currentTime - this.ctx.outputLatency);
      }
    } else if (typeof this.ctx.outputLatency === "number" && this.ctx.outputLatency > 0) {
      playoutCtxTime = Math.max(0, this.ctx.currentTime - this.ctx.outputLatency);
    }
    const elapsedAudible = Math.max(0, playoutCtxTime - this.audioStartTime);
    return Math.min(this.timeline.totalSec, this.playOffsetSec + elapsedAudible * this.speed);
  }

  getCurrentTick() {
    if (!this.timeline) return 0;
    return this.timeline.secToTick(this.getCurrentScoreSec());
  }

  getVisualTick() {
    if (!this.timeline) return 0;
    return this.timeline.secToTick(this.getVisualScoreSec());
  }

  seekToSec(targetSec) {
    if (!this.timeline) return;
    const clamped = Math.max(0, Math.min(this.timeline.totalSec, targetSec));
    this.playOffsetSec = clamped;
    if (this.isPlaying && this.ctx) {
      this.silenceAllActiveNodes();
      this._reopenStaticVoiceGate();
      this.audioStartTime = this.ctx.currentTime + 0.005;
      this.seekCursorTo(clamped);
      this.scheduleSustainingNotesAt(clamped);
      this.scheduleWindow();
    }
  }

  seekCursorTo(scoreSec) {
    let lo = 0;
    let hi = this.flatNotes.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (this.flatNotes[mid].startSec < scoreSec - 0.005) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    this.noteCursor = lo;
  }

  // Immediately sound any pitched notes that started before `scoreSec` and are still sustaining
  // across `scoreSec`, eliminating the 500ms-1000ms silent gap when resuming mid-note.
  scheduleSustainingNotesAt(scoreSec) {
    if (!this.ctx || scoreSec <= 0.005) return;
    const limit = Math.min(this.noteCursor, this.flatNotes.length);
    const when = Math.max(this.ctx.currentTime, this.audioStartTime);
    for (let i = 0; i < limit; i++) {
      const note = this.flatNotes[i];
      if (note.channel === 9) continue; // skip one-shot percussion hits already struck in the past
      const remScoreSec = note.startSec + note.durSec - scoreSec;
      if (remScoreSec <= 0.025) continue;
      if (!this.isTrackAudible(note.trackIdx)) continue;

      const remWallDur = remScoreSec / this.speed;
      const resumeVel = Math.max(16, Math.round(note.velocity * 0.88));
      const record = scheduleVoiceOnBus(
        this.ctx,
        this.dryBus,
        this.reverbSend,
        this.noiseBuf,
        note.channel,
        note.program,
        note.pitch,
        note.bend,
        resumeVel,
        when,
        remWallDur,
        note.trackIdx,
      );
      record.when = when;
      this.activeNodes.add(record);
      record.oscs[0].onended = () => {
        this.activeNodes.delete(record);
        try {
          record.panner.disconnect();
        } catch (_) {}
      };
    }
  }

  _reopenStaticVoiceGate() {
    if (!this.ctx || !this.voiceGate) return;
    const now = this.ctx.currentTime;
    try {
      this.voiceGate.gain.cancelScheduledValues(now);
      this.voiceGate.gain.setValueAtTime(this.voiceGate.gain.value, now);
      this.voiceGate.gain.linearRampToValueAtTime(1.0, now + 0.004);
      if (this.reverbSend && this.reverbReturn) {
        const tailWait = Math.max(0, 0.42 - Math.max(0, now - this._mutedAtCtxTime));
        this.reverbSend.gain.cancelScheduledValues(now);
        this.reverbSend.gain.setValueAtTime(0.18, now + tailWait * 0.5);
        this.reverbReturn.gain.cancelScheduledValues(now);
        if (tailWait > 0.01) {
          this.reverbReturn.gain.setValueAtTime(0.0, now);
          this.reverbReturn.gain.setValueAtTime(0.0, now + tailWait);
          this.reverbReturn.gain.linearRampToValueAtTime(1.0, now + tailWait + 0.12);
        } else {
          this.reverbReturn.gain.setValueAtTime(this.reverbReturn.gain.value, now);
          this.reverbReturn.gain.linearRampToValueAtTime(1.0, now + 0.02);
        }
      }
    } catch (_) {}
  }

  _startPlaybackSync() {
    if (!this.score || !this.timeline || !this.ctx) return;
    if (this.playOffsetSec >= this.timeline.totalSec - 0.02) {
      this.playOffsetSec = 0;
    }
    this._reopenStaticVoiceGate();
    this.audioStartTime = this.ctx.currentTime + 0.005;
    this.seekCursorTo(this.playOffsetSec);
    this.isPlaying = true;
    if (this.timerId) clearInterval(this.timerId);
    this.scheduleSustainingNotesAt(this.playOffsetSec);
    this.scheduleWindow();
    this.timerId = setInterval(() => this.scheduleWindow(), 20);
  }

  play() {
    if (!this.score || !this.timeline) return;
    if (!this._initAndUnlockSync()) return;
    this._startPlaybackSync();
  }

  pause() {
    if (!this.isPlaying) return;
    this.playOffsetSec = this.getVisualScoreSec();
    this.isPlaying = false;
    if (this.timerId) {
      clearInterval(this.timerId);
      this.timerId = null;
    }
    this.silenceAllActiveNodes();
  }

  stop() {
    this.isPlaying = false;
    if (this.timerId) {
      clearInterval(this.timerId);
      this.timerId = null;
    }
    this.playOffsetSec = 0;
    this.noteCursor = 0;
    this.silenceAllActiveNodes();
  }

  silenceAllActiveNodes() {
    if (!this.ctx) return;
    const now = this.ctx.currentTime;
    const fadeSec = 0.010;
    this._mutedAtCtxTime = now;

    // Immediately ramp static voiceGate & reverb buses to 0 in 10ms without reconstructing ConvolverNode
    if (this.voiceGate) {
      try {
        this.voiceGate.gain.cancelScheduledValues(now);
        this.voiceGate.gain.setValueAtTime(this.voiceGate.gain.value, now);
        this.voiceGate.gain.linearRampToValueAtTime(0.0, now + fadeSec);
      } catch (_) {}
    }
    if (this.reverbSend && this.reverbReturn) {
      try {
        this.reverbSend.gain.cancelScheduledValues(now);
        this.reverbSend.gain.setValueAtTime(0.0, now);
        this.reverbReturn.gain.cancelScheduledValues(now);
        this.reverbReturn.gain.setValueAtTime(this.reverbReturn.gain.value, now);
        this.reverbReturn.gain.linearRampToValueAtTime(0.0, now + fadeSec);
      } catch (_) {}
    }

    for (const item of this.activeNodes) {
      try {
        item.gain.gain.cancelScheduledValues(now);
        item.gain.gain.setValueAtTime(item.gain.gain.value, now);
        item.gain.gain.linearRampToValueAtTime(0.0001, now + fadeSec);
        const stopTime = item.when !== undefined && item.when > now ? now : now + fadeSec + 0.004;
        for (const osc of item.oscs) {
          osc.stop(stopTime);
        }
      } catch (_) {}
    }
    this.activeNodes.clear();
  }

  scheduleWindow() {
    if (!this.isPlaying || !this.ctx || !this.timeline) return;
    const lookaheadWall = 0.08;
    const curScoreSec = this.getCurrentScoreSec();
    const horizonScoreSec = curScoreSec + lookaheadWall * this.speed;

    while (this.noteCursor < this.flatNotes.length) {
      const note = this.flatNotes[this.noteCursor];
      if (note.startSec > horizonScoreSec) break;
      this.noteCursor++;
      if (!this.isTrackAudible(note.trackIdx)) continue;

      const wallWhen = this.audioStartTime + (note.startSec - this.playOffsetSec) / this.speed;
      const wallDur = note.durSec / this.speed;
      if (wallWhen + wallDur < this.ctx.currentTime) continue;

      const startAt = Math.max(this.ctx.currentTime, wallWhen);
      const record = scheduleVoiceOnBus(
        this.ctx,
        this.dryBus,
        this.reverbSend,
        this.noiseBuf,
        note.channel,
        note.program,
        note.pitch,
        note.bend,
        note.velocity,
        startAt,
        wallDur,
        note.trackIdx,
      );
      record.when = startAt;
      this.activeNodes.add(record);
      record.oscs[0].onended = () => {
        this.activeNodes.delete(record);
        try {
          record.panner.disconnect();
        } catch (_) {}
      };
    }

    if (curScoreSec >= this.timeline.totalSec && this.noteCursor >= this.flatNotes.length) {
      this.stop();
      if (this.onEnded) this.onEnded();
    }
  }

  // Render the entire score offline at high speed into a standard 44.1 kHz 16-bit Stereo WAV Blob
  // so macOS Finder QuickLook, QuickTime Player, and Apple Music can play it directly!
  async renderToWavBlob() {
    if (!this.score || !this.timeline) return null;
    const sampleRate = 44100;
    const renderDuration = Math.max(0.5, this.timeline.totalSec / this.speed + 1.1);
    const totalFrames = Math.ceil(renderDuration * sampleRate);
    const OfflineCtx = window.OfflineAudioContext || window.webkitOfflineAudioContext;
    const offCtx = new OfflineCtx(2, totalFrames, sampleRate);
    const bus = createSynthBus(offCtx, this.volume, false);
    const offNoise = createNoiseBuffer(offCtx);

    for (const note of this.flatNotes) {
      if (!this.isTrackAudible(note.trackIdx)) continue;
      scheduleVoiceOnBus(
        offCtx,
        bus.dryBus,
        bus.reverbSend,
        offNoise,
        note.channel,
        note.program,
        note.pitch,
        note.bend,
        note.velocity,
        0.03 + note.startSec / this.speed,
        note.durSec / this.speed,
        note.trackIdx,
      );
    }

    const renderedBuffer = await offCtx.startRendering();
    return encodeAudioBufferToWavBlob(renderedBuffer);
  }
}
