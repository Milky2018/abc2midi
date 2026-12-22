import { WebMidiSynth, gmProgramName } from "./synth.js";

const PRESETS = {
  greensleeves: `X:1
T:Greensleeves (Lead Sheet with GChord, Slurs & Ornaments)
C:Traditional English (16th Century)
M:6/8
L:1/8
Q:3/8=58
%%MIDI program 73
%%MIDI chordprog 24
K:Am
A | "Am" (c2 d) (e>f e) | "G" (d2 B) (G>A B) | "Am" (c2 A) (A>^G A) | "E7" .B2 ^G E2 A |
"Am" (c2 d) (e>f e) | "G" (d2 B) (G>A B) | "Am" (c>B A) "E7" (!trill!^G>^F G) | "Am" A3 A3 ||
"C" (g3 g>^f e) | "G" (d2 B) (G>A B) | "Am" (c2 A) (A>^G A) | "E7" .B2 ^G E3 |
"C" (g3 g>^f e) | "G" (d2 B) (G>A B) | "Am" (c>B A) "E7" (!trill!^G>^F G) | "Am" !fermata!A6 |]`,

  full_band: `X:1
T:Twinkle Ensemble (w: Lyrics + & Overlay + P:ABA + Drums + Pedal)
C:Traditional / MoonBit v1.0 Showcase
P:ABA
M:4/4
L:1/4
Q:1/4=112
V:1 name="Piano & Vocal (& Overlay)" program=0 velocity=86
V:drums name="Drum Kit" clef=perc velocity=76
K:C
P:A
V:1
!ped! "C" C C G G & E,2 C2 |!*! "F" A A "C" G2 & F,2 E,2 |!<(! "F" F F "C" E E!<)! | "G7" D D "C" C2 |]
w: Twin-kle twin-kle lit-tle star, how I won-der what you are!
V:drums
F ^g c ^g | F ^g c ^g | F ^g c ^g | F c [F^a]2 |]
P:B
V:1
!mf! "C" G G "F" F F | "C" E E "G7" D2 |!>(! "C" G G "F" F F!>)! | "C" E E "G7" D2 ||
w: Up a-bove the world so high, like a dia-mond in the sky,
V:drums
F ^g c ^g | F ^g c ^g | F ^g c ^g | F c ^a2 ||`,

  ode_to_joy: `X:1
T:Ode to Joy
C:Ludwig van Beethoven
M:4/4
L:1/4
Q:"Allegro assai" 1/4=124
V:1 name="Melody" program=0 velocity=92
V:2 name="Bass & Harmony" clef=bass program=0 velocity=70
K:D
V:1
!mf! F F G A | A G F E | D D E F |1 F>E E2 :|2 E>D D2 ||
!f! E E F D | (E F/G/) F D | (E F/G/) F E | D E A,2 |
!ff! F F G A | A G F E | D D E F | E>D !arpeggio![DFAd]2 |]
V:2
[D,A,]2 [D,A,]2 | [A,,A,]2 [D,A,]2 | [D,A,]2 [A,,G,]2 |1 [D,A,]2 [A,,A,]2 :|2 [A,,G,]2 [D,F,]2 ||
[A,,A,]2 [D,A,]2 | [A,,A,]2 [D,A,]2 | [A,,A,]2 [^G,,E,]2 | [A,,F,] [A,,G,] [A,,E,]2 |
[D,A,]2 [D,A,]2 | [A,,A,]2 [D,A,]2 | [D,A,]2 [G,,B,]2 | [A,,G,]2 [D,,D,]2 |]`,

  bach_minuet: `X:1
T:Minuet in G Major (BWV Anh. 114)
C:Christian Petzold / J.S. Bach Notebook
M:3/4
L:1/8
Q:1/4=116
V:1 name="Right Hand" program=6 velocity=86
V:2 name="Left Hand" clef=bass program=6 velocity=74
K:G
V:1
|: d2 (GABC) | .d2 .G2 .G2 | e2 (cdef) | .g2 .G2 .G2 |
   c2 (dcBA) | B2 (cBAG) | F2 (GABG) |1 A6 :|2 A6 |
|: B2 (GABG) | A2 .D2 .D2 | B2 (GABG) | ^c4 (Bc) |
   d2 =c2 B2 | A2 G2 F2 | G2 {B}A2 !trill!F2 | G6 :|
V:2
|: [G,B,D]4 A,2 | B,4 G,2 | C6 | B,2 (A,G, A,B,) |
   A,4 F,2 | G,4 E,2 | D,2 B,,2 G,,2 |1 D,2 (C,B,, A,,G,,) :|2 D,2 A,,2 D,,2 |
|: G,4 E,2 | F,4 D,2 | G,4 E,2 | A,,2 (B,,^C, D,E,) |
   F,4 G,2 | C,4 D,2 | B,,2 C,2 D,2 | G,2 D,2 G,,2 :|`,

  irish_jig: `X:1
T:The Kesh Jig
C:Traditional Irish
R:Jig
M:6/8
L:1/8
Q:3/8=116
V:1 name="Fiddle" program=40 velocity=92
V:2 name="Acoustic Guitar" clef=bass program=24 velocity=68
K:G
V:1
|: ~G3 (GAB) | ~A3 (ABd) | edd gdd | edB (dBA) |
   ~G3 (GAB) | ~A3 (ABd) | edd gdB |1 AGF G2D :|2 AGF G2A ||
|: ~B3 (dBd) | (ege) dBA | ~B3 dBG | ABA AGA |
   B3 dBd | (ege) dBd | (3efg f edB |1 AGF G2A :|2 AGF !fermata!G3 |]
V:2
|: [G,D]3 [G,B,]3 | [D,A,]3 [D,F,]3 | [G,B,]3 [B,D]3 | [C,G,]3 [D,A,]3 |
   [G,D]3 [G,B,]3 | [D,A,]3 [D,F,]3 | [C,G,]3 [D,A,]3 |1 [D,F,]3 [G,,G,]3 :|2 [D,F,]3 [G,,G,]3 ||
|: [G,D]3 [B,D]3 | [C,G,]3 [D,A,]3 | [G,D]3 [G,B,]3 | [A,,E,]3 [D,A,]3 |
   [G,D]3 [B,D]3 | [C,G,]3 [G,B,]3 | [C,G,]3 [D,A,]3 |1 [D,F,]3 [G,,G,]3 :|2 [D,F,]3 [G,,G,]3 |]`,

  ornament_lab: `X:1
T:Ornament, Articulation & GChord Jazz Lab
C:MoonBit Wasm-GC Demo
M:4/4
L:1/4
Q:1/4=104
%%MIDI program 0
%%MIDI chordprog 24
K:C
"Cmaj7" (C D E G) | "Am7" .A .G (.E .C) | "Dm7" !turn!F2 !uppermordent!E D | "G7" !trill!D2 G2 |
"Fmaj7" (A c B A) | "Bm7b5" G F "E7" ^G B | "Am7" c A "D9" ^F d | "G7" B2 "Cmaj7" !arpeggio![CEGB]2 |]`,
};

const TRACK_COLORS = [
  "#f5a623", // warm amber
  "#38bdf8", // sky blue
  "#34d399", // emerald
  "#fb7185", // coral rose
  "#a78bfa", // violet
  "#facc15", // yellow
];

const utf8Enc = new TextEncoder();
const utf8Dec = new TextDecoder();
const synth = new WebMidiSynth();

let wasmExports = null;
let currentScore = null;
let currentMidiBytes = null;
let selectedTuneIndex = 0;
let compileTimer = null;

// DOM references
const wasmBadge = document.getElementById("wasm-badge");
const wasmStatusText = document.getElementById("wasm-status-text");
const presetSelect = document.getElementById("preset-select");
const tuneSelectWrap = document.getElementById("tune-select-wrap");
const tuneSelect = document.getElementById("tune-select");
const downloadWavBtn = document.getElementById("download-wav-btn");
const downloadBtn = document.getElementById("download-btn");
const playBtn = document.getElementById("play-btn");
const stopBtn = document.getElementById("stop-btn");
const vuBar = document.getElementById("vu-bar");
const volumeSlider = document.getElementById("volume-slider");
const currentTimeEl = document.getElementById("current-time");
const totalTimeEl = document.getElementById("total-time");
const seekSlider = document.getElementById("seek-slider");
const defaultProgEl = document.getElementById("default-prog");
const gchordProgEl = document.getElementById("gchord-prog");
const gchordToggle = document.getElementById("gchord-toggle");
const stressToggle = document.getElementById("stress-toggle");
const permissiveToggle = document.getElementById("permissive-toggle");
const gateSlider = document.getElementById("gate-slider");
const gateVal = document.getElementById("gate-val");
const transposeSlider = document.getElementById("transpose-slider");
const transposeVal = document.getElementById("transpose-val");
const speedSlider = document.getElementById("speed-slider");
const speedVal = document.getElementById("speed-val");
const editor = document.getElementById("abc-editor");
const gutter = document.getElementById("line-gutter");
const compileMetrics = document.getElementById("compile-metrics");
const warningBanner = document.getElementById("warning-banner");
const errorBanner = document.getElementById("error-banner");
const lyricBar = document.getElementById("lyric-bar");
const scoreTitle = document.getElementById("score-title");
const scoreMeta = document.getElementById("score-meta");
const midiBytesInfo = document.getElementById("midi-bytes-info");
const trackListEl = document.getElementById("track-list");
const rollWrap = document.getElementById("roll-wrap");
const canvas = document.getElementById("piano-roll");
const ctx2d = canvas.getContext("2d");

function formatTime(sec) {
  const s = Math.max(0, sec);
  const mins = Math.floor(s / 60);
  const rem = s - mins * 60;
  const whole = Math.floor(rem);
  const tenths = Math.floor((rem - whole) * 10);
  const pad = whole < 10 ? "0" : "";
  return `${mins}:${pad}${whole}.${tenths}`;
}

function updateLineNumbers() {
  const lineCount = editor.value.split("\n").length;
  const lines = [];
  for (let i = 1; i <= lineCount; i++) lines.push(i);
  gutter.textContent = lines.join("\n");
}

function readWasmBytes(lenFn, byteFn) {
  const len = lenFn();
  const arr = new Uint8Array(len);
  for (let i = 0; i < len; i++) {
    arr[i] = byteFn(i);
  }
  return arr;
}

function compileCurrentAbc(preservePosition = true) {
  if (!wasmExports) return;
  const t0 = performance.now();
  const srcBytes = utf8Enc.encode(editor.value);

  wasmExports.abc_reset_input();
  for (let i = 0; i < srcBytes.length; i++) {
    wasmExports.abc_push_input_byte(srcBytes[i]);
  }

  const flagsMask =
    (stressToggle.checked ? 1 : 0) | (permissiveToggle.checked ? 2 : 0);
  const rc = wasmExports.abc_compile(
    selectedTuneIndex,
    parseInt(defaultProgEl.value, 10),
    parseInt(gchordProgEl.value, 10),
    80,
    parseInt(gateSlider.value, 10),
    parseInt(transposeSlider.value, 10),
    gchordToggle.checked ? 1 : 0,
    flagsMask,
  );
  const elapsedMs = (performance.now() - t0).toFixed(2);

  if (rc !== 0) {
    const errBytes = readWasmBytes(
      wasmExports.abc_get_error_len,
      wasmExports.abc_get_error_byte,
    );
    const errMsg = utf8Dec.decode(errBytes);
    errorBanner.textContent = errMsg;
    errorBanner.classList.remove("hidden");
    compileMetrics.textContent = `Error · ${elapsedMs} ms`;
    return;
  }

  errorBanner.classList.add("hidden");
  currentMidiBytes = readWasmBytes(
    wasmExports.abc_get_midi_len,
    wasmExports.abc_get_midi_byte,
  );
  const jsonBytes = readWasmBytes(
    wasmExports.abc_get_json_len,
    wasmExports.abc_get_json_byte,
  );
  currentScore = JSON.parse(utf8Dec.decode(jsonBytes));

  compileMetrics.textContent = `Wasm-GC · ${elapsedMs} ms · ${currentScore.total_notes} notes`;
  scoreTitle.textContent = currentScore.title;
  const compText = currentScore.composer ? `${currentScore.composer} · ` : "";
  scoreMeta.textContent = `${compText}M:${currentScore.meter} · L:${currentScore.unit_length} · ${currentScore.bpm} BPM`;
  midiBytesInfo.textContent = `SMF Format 1 · ${currentMidiBytes.length} bytes · ${currentScore.ticks_per_quarter} PPQ`;

  if (Array.isArray(currentScore.warnings) && currentScore.warnings.length > 0) {
    warningBanner.textContent = currentScore.warnings.join(" | ");
    warningBanner.classList.remove("hidden");
  } else {
    warningBanner.classList.add("hidden");
  }

  renderLyricsBar();

  // Update multi-tune selector if input contains > 1 tune
  if (Array.isArray(currentScore.tunes) && currentScore.tunes.length > 1) {
    tuneSelectWrap.classList.remove("hidden");
    tuneSelect.innerHTML = "";
    for (const t of currentScore.tunes) {
      const opt = document.createElement("option");
      opt.value = String(t.index);
      opt.textContent = `X:${t.reference} ${t.title}`;
      if (t.index === selectedTuneIndex) opt.selected = true;
      tuneSelect.appendChild(opt);
    }
  } else {
    tuneSelectWrap.classList.add("hidden");
  }

  synth.loadScore(currentScore, preservePosition);
  totalTimeEl.textContent = formatTime(synth.timeline.totalSec);
  currentTimeEl.textContent = formatTime(synth.getCurrentScoreSec());
  playBtn.disabled = false;
  stopBtn.disabled = false;
  downloadBtn.disabled = false;
  downloadWavBtn.disabled = false;

  renderTrackMixer();
  drawPianoRoll();
}

function renderTrackMixer() {
  trackListEl.innerHTML = "";
  if (!currentScore) return;

  currentScore.tracks.forEach((trk, idx) => {
    const color = TRACK_COLORS[idx % TRACK_COLORS.length];
    const st = synth.trackStates[idx] || { muted: false, solo: false };

    const card = document.createElement("div");
    card.className = "track-card";

    const swatch = document.createElement("div");
    swatch.className = "track-swatch";
    swatch.style.background = color;

    const info = document.createElement("div");
    info.className = "track-info";
    const nm = document.createElement("div");
    nm.className = "track-name";
    nm.textContent = trk.name;
    const sub = document.createElement("div");
    sub.className = "track-sub";
    const instLabel = trk.is_percussion ? "Percussion Drum Kit" : gmProgramName(trk.program);
    sub.textContent = `${instLabel} · Ch ${trk.channel + 1} · ${trk.note_count} notes`;
    info.append(nm, sub);

    const btns = document.createElement("div");
    btns.className = "track-btns";

    const muteBtn = document.createElement("button");
    muteBtn.type = "button";
    muteBtn.className = `mini-btn ${st.muted ? "active-mute" : ""}`;
    muteBtn.textContent = "M";
    muteBtn.title = "Mute track";
    muteBtn.addEventListener("click", () => {
      synth.trackStates[idx].muted = !synth.trackStates[idx].muted;
      renderTrackMixer();
      drawPianoRoll();
    });

    const soloBtn = document.createElement("button");
    soloBtn.type = "button";
    soloBtn.className = `mini-btn ${st.solo ? "active-solo" : ""}`;
    soloBtn.textContent = "S";
    soloBtn.title = "Solo track";
    soloBtn.addEventListener("click", () => {
      synth.trackStates[idx].solo = !synth.trackStates[idx].solo;
      renderTrackMixer();
      drawPianoRoll();
    });

    btns.append(muteBtn, soloBtn);
    card.append(swatch, info, btns);
    trackListEl.appendChild(card);
  });
}

function resizeCanvas() {
  const dpr = window.devicePixelRatio || 1;
  const rect = rollWrap.getBoundingClientRect();
  const w = Math.max(100, Math.floor(rect.width));
  const h = Math.max(100, Math.floor(rect.height));
  if (canvas.width !== w * dpr || canvas.height !== h * dpr) {
    canvas.width = w * dpr;
    canvas.height = h * dpr;
  }
  ctx2d.setTransform(dpr, 0, 0, dpr, 0, 0);
  return { w, h };
}

function getViewportTicks(w, rulerWidth) {
  const totalTicks = Math.max(1920, currentScore ? currentScore.total_ticks : 1920);
  const tpq = currentScore ? currentScore.ticks_per_quarter : 480;
  // Show up to ~16 quarter beats per view on longer pieces, scrolling smoothly with playhead
  const visibleWindow = Math.min(totalTicks, tpq * 24);
  const curTick = synth.getCurrentTick();
  let startTick = 0;
  if (totalTicks > visibleWindow) {
    startTick = Math.max(
      0,
      Math.min(totalTicks - visibleWindow, curTick - visibleWindow * 0.32),
    );
  }
  return { startTick, visibleWindow, totalTicks, plotW: w - rulerWidth };
}

function drawPianoRoll() {
  const { w, h } = resizeCanvas();
  ctx2d.fillStyle = "#0c1017";
  ctx2d.fillRect(0, 0, w, h);

  if (!currentScore) return;

  const rulerW = 44;
  const minP = Math.max(21, currentScore.min_pitch - 3);
  const maxP = Math.min(108, Math.max(minP + 12, currentScore.max_pitch + 3));
  const pitchSpan = maxP - minP + 1;
  const rowH = h / pitchSpan;

  const { startTick, visibleWindow, plotW } = getViewportTicks(w, rulerW);
  const endTick = startTick + visibleWindow;
  const curTick = synth.getCurrentTick();

  // Horizontal pitch lanes & C octave guides
  for (let p = minP; p <= maxP; p++) {
    const y = h - (p - minP + 1) * rowH;
    const pc = p % 12;
    const isBlack = pc === 1 || pc === 3 || pc === 6 || pc === 8 || pc === 10;
    ctx2d.fillStyle = isBlack ? "#0f141e" : "#121824";
    ctx2d.fillRect(rulerW, y, plotW, rowH);

    if (pc === 0) {
      ctx2d.strokeStyle = "rgba(139, 152, 175, 0.22)";
      ctx2d.beginPath();
      ctx2d.moveTo(rulerW, y + rowH);
      ctx2d.lineTo(w, y + rowH);
      ctx2d.stroke();
    }
  }

  // Vertical quarter-note beat grid lines
  const tpq = currentScore.ticks_per_quarter || 480;
  const firstBeat = Math.floor(startTick / tpq) * tpq;
  for (let bt = firstBeat; bt <= endTick; bt += tpq) {
    if (bt < startTick) continue;
    const x = rulerW + ((bt - startTick) / visibleWindow) * plotW;
    const isBarApprox = (bt / tpq) % 4 === 0;
    ctx2d.strokeStyle = isBarApprox
      ? "rgba(139, 152, 175, 0.18)"
      : "rgba(139, 152, 175, 0.07)";
    ctx2d.beginPath();
    ctx2d.moveTo(x, 0);
    ctx2d.lineTo(x, h);
    ctx2d.stroke();
  }

  // Draw notes for each track
  currentScore.tracks.forEach((trk, idx) => {
    const audible = synth.isTrackAudible(idx);
    const baseColor = TRACK_COLORS[idx % TRACK_COLORS.length];

    for (const n of trk.notes) {
      const nEnd = n.start_tick + n.duration_ticks;
      if (nEnd < startTick || n.start_tick > endTick) continue;

      const x0 = Math.max(
        rulerW,
        rulerW + ((n.start_tick - startTick) / visibleWindow) * plotW,
      );
      const x1 = Math.min(
        w,
        rulerW + ((nEnd - startTick) / visibleWindow) * plotW,
      );
      const nw = Math.max(2.5, x1 - x0);
      const y = h - (n.pitch - minP + 1) * rowH;
      const nh = Math.max(3, rowH - 1.2);

      const isActive =
        synth.isPlaying && audible && curTick >= n.start_tick && curTick <= nEnd;

      const velAlpha = 0.42 + (n.velocity / 127) * 0.56;
      ctx2d.globalAlpha = audible ? (isActive ? 1.0 : velAlpha) : 0.16;
      ctx2d.fillStyle = isActive ? "#ffffff" : baseColor;

      ctx2d.beginPath();
      ctx2d.roundRect(x0, isActive ? y - 1 : y, nw, isActive ? nh + 2 : nh, 2.5);
      ctx2d.fill();

      if (isActive) {
        ctx2d.strokeStyle = baseColor;
        ctx2d.lineWidth = 1.6;
        ctx2d.stroke();
      }
    }
  });
  ctx2d.globalAlpha = 1.0;

  // Left keyboard pitch ruler
  ctx2d.fillStyle = "#111622";
  ctx2d.fillRect(0, 0, rulerW, h);
  ctx2d.strokeStyle = "#263044";
  ctx2d.beginPath();
  ctx2d.moveTo(rulerW, 0);
  ctx2d.lineTo(rulerW, h);
  ctx2d.stroke();

  ctx2d.font = "10px monospace";
  ctx2d.textAlign = "right";
  ctx2d.textBaseline = "middle";
  for (let p = minP; p <= maxP; p++) {
    if (p % 12 === 0) {
      const y = h - (p - minP + 0.5) * rowH;
      if (y < 7 || y > h - 7) continue;
      const oct = Math.floor(p / 12) - 1;
      ctx2d.fillStyle = "#94a3b8";
      ctx2d.fillText(`C${oct}`, rulerW - 6, y);
    }
  }

  // Playhead cursor line
  if (curTick >= startTick && curTick <= endTick) {
    const px = rulerW + ((curTick - startTick) / visibleWindow) * plotW;
    ctx2d.strokeStyle = "#f5a623";
    ctx2d.lineWidth = 2;
    ctx2d.beginPath();
    ctx2d.moveTo(px, 0);
    ctx2d.lineTo(px, h);
    ctx2d.stroke();
    ctx2d.lineWidth = 1;
  }
}

function updatePlayButtonUI() {
  if (synth.isPlaying) {
    playBtn.textContent = "⏸ 暂停";
    playBtn.classList.add("playing");
  } else {
    playBtn.textContent = "▶ 播放";
    playBtn.classList.remove("playing");
  }
}

let lyricSpans = [];
let lastActiveLyricIdx = -1;

function renderLyricsBar() {
  lyricBar.innerHTML = "";
  lyricSpans = [];
  lastActiveLyricIdx = -1;
  if (!currentScore || !Array.isArray(currentScore.lyrics) || currentScore.lyrics.length === 0) {
    lyricBar.classList.add("hidden");
    return;
  }
  lyricBar.classList.remove("hidden");
  for (const item of currentScore.lyrics) {
    const sp = document.createElement("span");
    sp.className = "lyric-syl";
    sp.textContent = item.text;
    lyricBar.appendChild(sp);
    lyricSpans.push({ tick: item.tick, el: sp });
  }
}

function updateActiveLyric(curTick) {
  if (lyricSpans.length === 0) return;
  let activeIdx = -1;
  for (let i = 0; i < lyricSpans.length; i++) {
    if (lyricSpans[i].tick <= curTick + 8) {
      activeIdx = i;
    } else {
      break;
    }
  }
  for (let i = 0; i < lyricSpans.length; i++) {
    const el = lyricSpans[i].el;
    el.classList.toggle("active", i === activeIdx && synth.isPlaying);
    el.classList.toggle("sung", i < activeIdx);
  }
  if (synth.isPlaying && activeIdx >= 0 && activeIdx !== lastActiveLyricIdx) {
    lastActiveLyricIdx = activeIdx;
    lyricSpans[activeIdx].el.scrollIntoView({ block: "nearest" });
  }
}

function animationLoop() {
  if (currentScore && synth.timeline) {
    const curSec = synth.getCurrentScoreSec();
    const totSec = synth.timeline.totalSec;
    currentTimeEl.textContent = formatTime(curSec);
    if (totSec > 0) {
      seekSlider.value = String(Math.round((curSec / totSec) * 1000));
    }
    updateActiveLyric(synth.getCurrentTick());
    if (synth.isPlaying) {
      const lvl = Math.round(synth.getOutputLevel() * 100);
      vuBar.style.width = `${lvl}%`;
      drawPianoRoll();
    } else if (vuBar.style.width !== "0%") {
      vuBar.style.width = "0%";
    }
  }
  requestAnimationFrame(animationLoop);
}

// Event bindings
editor.addEventListener("scroll", () => {
  gutter.scrollTop = editor.scrollTop;
});

editor.addEventListener("input", () => {
  updateLineNumbers();
  if (compileTimer) clearTimeout(compileTimer);
  compileTimer = setTimeout(() => compileCurrentAbc(true), 70);
});

editor.addEventListener("keydown", async (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === "Enter") {
    e.preventDefault();
    if (synth.isPlaying) {
      synth.pause();
      updatePlayButtonUI();
    } else {
      const p = synth.play();
      updatePlayButtonUI();
      await p;
      updatePlayButtonUI();
    }
    drawPianoRoll();
  }
});

presetSelect.addEventListener("change", () => {
  const key = presetSelect.value;
  if (PRESETS[key]) {
    synth.stop();
    updatePlayButtonUI();
    selectedTuneIndex = 0;
    editor.value = PRESETS[key];
    updateLineNumbers();
    compileCurrentAbc(false);
  }
});

tuneSelect.addEventListener("change", () => {
  selectedTuneIndex = parseInt(tuneSelect.value, 10) || 0;
  synth.stop();
  updatePlayButtonUI();
  compileCurrentAbc(false);
});

for (const el of [defaultProgEl, gchordProgEl, gchordToggle, stressToggle, permissiveToggle]) {
  el.addEventListener("change", () => compileCurrentAbc(true));
}

gateSlider.addEventListener("input", () => {
  gateVal.textContent = `${gateSlider.value}%`;
  compileCurrentAbc(true);
});

transposeSlider.addEventListener("input", () => {
  const v = parseInt(transposeSlider.value, 10);
  transposeVal.textContent = v > 0 ? `+${v}` : String(v);
  compileCurrentAbc(true);
});

speedSlider.addEventListener("input", () => {
  const mult = parseInt(speedSlider.value, 10) / 100;
  speedVal.textContent = `${mult.toFixed(2).replace(/0$/, "")}×`;
  synth.setSpeed(mult);
});

volumeSlider.addEventListener("input", () => {
  synth.setVolume(parseInt(volumeSlider.value, 10) / 100);
});
synth.setVolume(parseInt(volumeSlider.value, 10) / 100);

// Pre-unlock audio context on pointerdown (~50-80ms before click fires)
playBtn.addEventListener("pointerdown", () => {
  if (!synth.isPlaying) {
    synth.unlock();
  }
});

playBtn.addEventListener("click", async () => {
  if (synth.isPlaying) {
    synth.pause();
    updatePlayButtonUI();
    drawPianoRoll();
  } else {
    const p = synth.play();
    updatePlayButtonUI();
    drawPianoRoll();
    await p;
    updatePlayButtonUI();
    drawPianoRoll();
  }
});

stopBtn.addEventListener("click", () => {
  synth.stop();
  updatePlayButtonUI();
  drawPianoRoll();
});

synth.onEnded = () => {
  updatePlayButtonUI();
  drawPianoRoll();
};

seekSlider.addEventListener("input", () => {
  if (!synth.timeline) return;
  const frac = parseInt(seekSlider.value, 10) / 1000;
  synth.seekToSec(frac * synth.timeline.totalSec);
  drawPianoRoll();
});

canvas.addEventListener("pointerdown", (e) => {
  if (!currentScore || !synth.timeline) return;
  const rect = canvas.getBoundingClientRect();
  const rulerW = 44;
  const x = e.clientX - rect.left;
  if (x <= rulerW) return;
  const { startTick, visibleWindow, plotW } = getViewportTicks(rect.width, rulerW);
  const clickedTick = startTick + ((x - rulerW) / plotW) * visibleWindow;
  synth.seekToSec(synth.timeline.tickToSec(clickedTick));
  drawPianoRoll();
});

window.addEventListener("resize", () => drawPianoRoll());

function safeScoreFilename(ext) {
  const safeName = (currentScore?.title || "score")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "") || "score";
  return `${safeName}.${ext}`;
}

downloadBtn.addEventListener("click", () => {
  if (!currentMidiBytes || !currentScore) return;
  const blob = new Blob([currentMidiBytes], { type: "audio/midi" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = safeScoreFilename("mid");
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
});

downloadWavBtn.addEventListener("click", async () => {
  if (!currentScore) return;
  const origLabel = downloadWavBtn.textContent;
  downloadWavBtn.disabled = true;
  downloadWavBtn.textContent = "⏳ 渲染中…";
  try {
    const wavBlob = await synth.renderToWavBlob();
    if (wavBlob) {
      const url = URL.createObjectURL(wavBlob);
      const a = document.createElement("a");
      a.href = url;
      a.download = safeScoreFilename("wav");
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
    }
  } finally {
    downloadWavBtn.disabled = false;
    downloadWavBtn.textContent = origLabel;
  }
});

async function bootWasmGc() {
  editor.value = PRESETS.greensleeves;
  updateLineNumbers();

  try {
    const resp = await fetch("./abc2midi.wasm");
    if (!resp.ok) {
      throw new Error(`HTTP ${resp.status} loading abc2midi.wasm`);
    }
    const wasmBytes = await resp.arrayBuffer();
    const { instance } = await WebAssembly.instantiate(wasmBytes, {});
    wasmExports = instance.exports;

    const kb = (wasmBytes.byteLength / 1024).toFixed(1);
    wasmBadge.classList.remove("loading");
    wasmBadge.classList.add("ready");
    wasmStatusText.textContent = `wasm-gc · ${kb} KB`;

    compileCurrentAbc(false);
    setTimeout(() => synth.warmup(), 0);
    requestAnimationFrame(animationLoop);
  } catch (err) {
    wasmBadge.classList.remove("loading");
    wasmBadge.classList.add("error");
    wasmStatusText.textContent = "wasm-gc Error";
    errorBanner.textContent = `Failed to instantiate MoonBit wasm-gc module (requires a Wasm-GC capable browser): ${err.message}`;
    errorBanner.classList.remove("hidden");
  }
}

bootWasmGc();
