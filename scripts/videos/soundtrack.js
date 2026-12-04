/**
 * Sound for the videos: a piece of music made here note by note, so there is
 * nothing to license or credit, and a click wherever a finger taps the phone.
 *
 *   const { soundtrack, withSound } = require('./soundtrack');
 *   soundtrack({ length, cues, out: 'track.wav' });
 *   withSound('silent.mp4', 'track.wav', 'video.mp4');
 *
 * [cues] are moments in seconds from the video's first frame:
 *   tap   a finger on the glass — a click
 *   key   a letter typed — a soft tick
 *   tick  an item ticked off on a card — a note of the tune
 *   hit   a question cut in on the screen — a deep hit (the teaser)
 *   chapter  a how-to's chapter begins — a chime
 *   drop  the app appears after the opening card — the beat comes in
 *   end   the closing card — the last chord
 *
 * [style] is promo, teaser or calm (see STYLES).
 *
 * The tempo is fitted to each video, so the beat starts on [drop] and the
 * last chord lands on [end] exactly on the bar.  [music] instead takes a
 * track of your own: it is looped or cut to length and faded, and the clicks
 * go on top.
 */

const fs = require('fs');
const { execFileSync } = require('child_process');

const SR = 48000;
const sec = (s) => Math.max(1, Math.round(s * SR));
const hz = (midi) => 440 * 2 ** ((midi - 69) / 12);

/** The same noise every time for the same video. */
function random(seed) {
  let s = (seed >>> 0) || 0x9e3779b9;
  return () => {
    s ^= s << 13; s >>>= 0;
    s ^= s >>> 17;
    s ^= s << 5; s >>>= 0;
    return s / 4294967296;
  };
}

// --------------------------------------------------------------------------
// Filters and effects
// --------------------------------------------------------------------------

/** Coefficients of a second-order filter (the audio EQ cookbook's). */
function coefficients(type, freq, q) {
  const w = (2 * Math.PI * Math.min(freq, SR * 0.45)) / SR;
  const cos = Math.cos(w);
  const alpha = Math.sin(w) / (2 * q);
  let b0;
  let b1;
  let b2;
  if (type === 'lp') { b0 = (1 - cos) / 2; b1 = 1 - cos; b2 = b0; }
  else if (type === 'hp') { b0 = (1 + cos) / 2; b1 = -(1 + cos); b2 = b0; }
  else { b0 = alpha; b1 = 0; b2 = -alpha; }
  const a0 = 1 + alpha;
  return { b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: (-2 * cos) / a0, a2: (1 - alpha) / a0 };
}

/** Filter [x] in place; [freq] a number, or a function of time for a sweep. */
function filter(x, type, freq, q = 0.707) {
  let x1 = 0; let x2 = 0; let y1 = 0; let y2 = 0;
  const sweep = typeof freq === 'function';
  let c = coefficients(type, sweep ? freq(0) : freq, q);
  for (let i = 0; i < x.length; i++) {
    if (sweep && i % 32 === 0) c = coefficients(type, freq(i / SR), q);
    const x0 = x[i];
    const y0 = c.b0 * x0 + c.b1 * x1 + c.b2 * x2 - c.a1 * y1 - c.a2 * y2;
    x2 = x1; x1 = x0; y2 = y1; y1 = y0;
    x[i] = y0;
  }
  return x;
}

function scale(x, gain) {
  for (let i = 0; i < x.length; i++) x[i] *= gain;
  return x;
}

/** Warmth, and no peak past ±1. */
function saturate(x, drive) {
  const norm = 1 / Math.tanh(drive);
  for (let i = 0; i < x.length; i++) x[i] = Math.tanh(x[i] * drive) * norm;
  return x;
}

/** A room around the sound: Jezar's Freeverb, eight combs and four all-passes a side. */
function reverb(L, R, { room = 0.8, damp = 0.3 } = {}) {
  const k = SR / 44100;
  const lines = (lengths) => lengths.map((n) => ({ buf: new Float32Array(Math.round(n * k)), i: 0, low: 0 }));
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
  const passes = [556, 441, 341, 225];
  const side = [
    { combs: lines(combs), passes: lines(passes) },
    { combs: lines(combs.map((n) => n + 23)), passes: lines(passes.map((n) => n + 23)) },
  ];
  const out = [new Float32Array(L.length), new Float32Array(L.length)];
  for (let n = 0; n < L.length; n++) {
    const input = (L[n] + R[n]) * 0.015;
    for (let s = 0; s < 2; s++) {
      let y = 0;
      for (const c of side[s].combs) {
        const v = c.buf[c.i];
        c.low = v * (1 - damp) + c.low * damp;
        c.buf[c.i] = input + c.low * room;
        if (++c.i >= c.buf.length) c.i = 0;
        y += v;
      }
      for (const a of side[s].passes) {
        const v = a.buf[a.i];
        a.buf[a.i] = y + v * 0.5;
        if (++a.i >= a.buf.length) a.i = 0;
        y = v - y;
      }
      out[s][n] = y;
    }
  }
  return { L: out[0], R: out[1] };
}

/** Echoes that bounce from one side to the other. */
function pingPong(L, R, time, feedback = 0.38, mix = 0.32) {
  const n = sec(time);
  const left = new Float32Array(n);
  const right = new Float32Array(n);
  let i = 0; let dampL = 0; let dampR = 0;
  for (let j = 0; j < L.length; j++) {
    const outL = left[i];
    const outR = right[i];
    dampL = dampL * 0.45 + outL * 0.55;
    dampR = dampR * 0.45 + outR * 0.55;
    left[i] = (L[j] + R[j]) * 0.5 + dampR * feedback;
    right[i] = dampL * feedback;
    L[j] += outL * mix;
    R[j] += outR * mix;
    if (++i >= n) i = 0;
  }
}

// --------------------------------------------------------------------------
// The instruments.  Each gives the sound of one note, in mono, unless it
// says otherwise.
// --------------------------------------------------------------------------

/** Removes the click a sawtooth's jump would make (polyBLEP). */
function blep(t, dt) {
  if (t < dt) { const x = t / dt; return x + x - x * x - 1; }
  if (t > 1 - dt) { const x = (t - 1) / dt; return x * x + x + x + 1; }
  return 0;
}

function instruments(rand) {
  const noise = () => rand() * 2 - 1;
  return {
    kick() {
      const out = new Float32Array(sec(0.42));
      let phase = 0;
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        phase += (2 * Math.PI * (48 + 125 * Math.exp(-t / 0.032))) / SR;
        out[i] = Math.sin(phase) * Math.min(1, t / 0.002) * Math.exp(-t / 0.12)
          + noise() * 0.3 * Math.exp(-t / 0.0025);
      }
      return saturate(out, 1.5);
    },

    clap() {
      const out = new Float32Array(sec(0.32));
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        let env = 0.55 * Math.exp(-t / 0.075);
        for (const at of [0, 0.011, 0.023]) if (t >= at) env = Math.max(env, Math.exp(-(t - at) / 0.0055));
        out[i] = noise() * env;
      }
      filter(out, 'bp', 1900, 0.7);
      return scale(filter(out, 'hp', 500), 2.2);
    },

    hat(open = false) {
      const out = new Float32Array(sec(open ? 0.4 : 0.08));
      const decay = open ? 0.12 : 0.02;
      for (let i = 0; i < out.length; i++) out[i] = noise() * Math.exp(-(i / SR) / decay);
      return filter(out, 'hp', 8000, 0.6);
    },

    shaker() {
      const out = new Float32Array(sec(0.09));
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        out[i] = noise() * Math.min(1, t / 0.012) * Math.exp(-t / 0.03);
      }
      return filter(out, 'hp', 5500, 0.7);
    },

    bass(freq, length) {
      const out = new Float32Array(sec(length + 0.06));
      let phase = 0;
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        phase += (2 * Math.PI * freq) / SR;
        const env = Math.min(1, t / 0.004)
          * (t < length ? 1 - 0.3 * (t / length) : 0.7 * Math.max(0, 1 - (t - length) / 0.06));
        // Overtones, so the line is heard on a phone's small speaker too.
        out[i] = (0.75 * Math.sin(phase) + 0.6 * Math.sin(2 * phase) + 0.3 * Math.sin(3 * phase)) * env;
      }
      return saturate(out, 1.3);
    },

    /** A soft chord of detuned saws, a little different on each side. */
    pad(notes, length, { attack = 0.25, release = 0.8, bright = 2600 } = {}) {
      const n = sec(length + release);
      const L = new Float32Array(n);
      const R = new Float32Array(n);
      const voices = [];
      for (const note of notes) {
        for (const [cents, left] of [[-11, true], [-4, false], [5, true], [12, false]]) {
          voices.push({ dt: (hz(note) * 2 ** (cents / 1200)) / SR, phase: rand(), left });
        }
      }
      for (let i = 0; i < n; i++) {
        const t = i / SR;
        const env = Math.min(1, t / attack) * (t < length ? 1 : Math.max(0, 1 - (t - length) / release));
        let l = 0; let r = 0;
        for (const v of voices) {
          v.phase += v.dt;
          if (v.phase >= 1) v.phase -= 1;
          const s = 2 * v.phase - 1 - blep(v.phase, v.dt);
          if (v.left) l += s; else r += s;
        }
        L[i] = l * env;
        R[i] = r * env;
      }
      for (const side of [L, R]) {
        filter(side, 'lp', bright, 0.6);
        filter(side, 'lp', bright * 1.4, 0.6);
        scale(side, 1 / (notes.length * 2));
      }
      return { L, R };
    },

    /** A short, bright note that closes as it fades, like a plucked string. */
    pluck(freq, length = 0.5) {
      const out = new Float32Array(sec(length));
      const dt = freq / SR;
      let phase = 0;
      for (let i = 0; i < out.length; i++) {
        phase += dt;
        if (phase >= 1) phase -= 1;
        const saw = 2 * phase - 1 - blep(phase, dt);
        const square = (phase < 0.5 ? 1 : -1) + blep(phase, dt) - blep((phase + 0.5) % 1, dt);
        const t = i / SR;
        out[i] = (0.6 * saw + 0.4 * square) * Math.min(1, t / 0.002) * Math.exp(-t / 0.15);
      }
      return filter(out, 'lp', (t) => 1600 + 5500 * Math.exp(-t / 0.07), 0.9);
    },

    /** Wood struck with a soft mallet: the tune. */
    mallet(freq, length = 1.3) {
      const out = new Float32Array(sec(length));
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        const w = 2 * Math.PI * freq * t;
        out[i] = Math.min(1, t / 0.0015) * (
          Math.sin(w) * Math.exp(-t / 0.42)
          + 0.3 * Math.sin(w * 3.99) * Math.exp(-t / 0.06)
          + 0.1 * Math.sin(w * 9.2) * Math.exp(-t / 0.016));
      }
      return out;
    },

    crash(length = 2.8) {
      const out = new Float32Array(sec(length));
      for (let i = 0; i < out.length; i++) out[i] = noise() * Math.exp(-(i / SR) / 0.85);
      return filter(out, 'hp', 4200, 0.6);
    },

    /** A deep hit under a question cut in on the screen. */
    impact() {
      const out = new Float32Array(sec(1.8));
      let phase = 0;
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        phase += (2 * Math.PI * (40 + 90 * Math.exp(-t / 0.05))) / SR;
        out[i] = Math.min(1, t / 0.002) * (Math.sin(phase) * Math.exp(-t / 0.5)
          + 0.6 * Math.sin(phase * 2.01) * Math.exp(-t / 0.18))
          + noise() * 0.6 * Math.exp(-t / 0.035);
      }
      return saturate(filter(out, 'lp', 3000, 0.7), 1.6);
    },

    /** Rising noise into the moment the beat comes in. */
    riser(length) {
      const out = new Float32Array(sec(length));
      for (let i = 0; i < out.length; i++) {
        const x = i / out.length;
        out[i] = noise() * x * x;
      }
      return scale(filter(out, 'bp', (t) => 350 * (6000 / 350) ** (t / length), 1.4), 2.5);
    },

    /** A finger on glass: short, dry and bright. */
    click() {
      const out = new Float32Array(sec(0.05));
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        out[i] = noise() * 0.8 * Math.exp(-t / 0.0012)
          + Math.sin(2 * Math.PI * 1750 * t) * 0.55 * Math.exp(-t / 0.009)
          + Math.sin(2 * Math.PI * 520 * t) * 0.45 * Math.exp(-t / 0.006);
      }
      return filter(out, 'hp', 350);
    },

    /** A key of a phone's keyboard: smaller, and never twice the same. */
    key() {
      const out = new Float32Array(sec(0.03));
      const pitch = 2300 * (0.9 + rand() * 0.2);
      for (let i = 0; i < out.length; i++) {
        const t = i / SR;
        out[i] = noise() * 0.6 * Math.exp(-t / 0.0008)
          + Math.sin(2 * Math.PI * pitch * t) * 0.5 * Math.exp(-t / 0.005);
      }
      return filter(out, 'hp', 900);
    },
  };
}

// --------------------------------------------------------------------------
// The tune: F major, F – C – Dm – B♭, a mallet melody in the major
// pentatonic, which sits well with Ethiopian ears (tizita's major mode).
// --------------------------------------------------------------------------

const CHORDS = [
  { bass: 41, pad: [57, 60, 65, 69], arp: [65, 69, 72, 77] }, // F
  { bass: 36, pad: [55, 60, 64, 67], arp: [64, 67, 72, 76] }, // C
  { bass: 38, pad: [57, 62, 65, 69], arp: [62, 65, 69, 74] }, // Dm
  { bass: 34, pad: [58, 62, 65, 70], arp: [62, 65, 70, 74] }, // B♭
];

/** Two four-bar phrases, in eighths; null holds or rests. */
const TUNE = [
  [[72, null, 69, 72, null, null, 74, null], [72, null, null, 67, null, null, null, null],
    [74, null, 77, 74, null, null, 72, null], [74, null, 72, null, 69, null, null, null]],
  [[77, null, 74, 72, null, 69, 72, null], [79, null, null, 77, null, 74, null, null],
    [77, null, 74, null, 72, null, 74, null], [74, null, null, 72, null, null, null, null]],
];

const ARP = [0, 1, 2, 3, 2, 1, 2, 3];
const TICKS = [84, 86, 89, 91, 93, 96, 98, 101];

/**
 * How the music goes for each kind of video.
 *   promo   upbeat; the parts come in one after another
 *   teaser  upbeat from the first bar, with a hit under every question
 *   calm    under a long how-to: no drums, quieter, changing every 8 bars
 * The numbers are the bars in which each part comes in, the tempo's range
 * and aim, and the music's loudness (RMS) under the clicks.
 */
const STYLES = {
  promo: { tempo: [100, 126, 114], clap: 2, arp: 2, shaker: 4, tune: 4, level: 0.112 },
  teaser: { tempo: [100, 126, 116], clap: 0, arp: 0, shaker: 1, tune: 2, level: 0.112 },
  calm: { tempo: [84, 98, 90], level: 0.075 },
};

/** How many bars fit between the drop and the end, and so the tempo. */
function fit(span, [low, high, aim]) {
  let best = null;
  for (let bars = 2; bars <= 400; bars++) {
    const bpm = (bars * 240) / span;
    if (bpm < low || bpm > high) continue;
    // Never land the last chord straight after the same chord.
    if (bars % 4 === 1) continue;
    const score = Math.abs(bpm - aim) + (bars % 4 === 3 ? 3 : 0);
    if (!best || score < best.score) best = { bars, bpm, score };
  }
  return best || { bars: Math.max(1, Math.round(span / (240 / aim))), bpm: aim };
}

class Bus {
  constructor(n) {
    this.L = new Float32Array(n);
    this.R = new Float32Array(n);
  }

  /** [sound] (mono, or {L, R}) from [at] seconds, at [gain], [pan] -1 left to 1 right. */
  add(sound, at, gain = 1, pan = 0) {
    const start = Math.round(at * SR);
    const stereo = !(sound instanceof Float32Array);
    const gl = gain * Math.cos(((pan + 1) * Math.PI) / 4) * Math.SQRT2;
    const gr = gain * Math.sin(((pan + 1) * Math.PI) / 4) * Math.SQRT2;
    const length = stereo ? sound.L.length : sound.length;
    for (let i = 0; i < length; i++) {
      const j = start + i;
      if (j < 0) continue;
      if (j >= this.L.length) break;
      this.L[j] += (stereo ? sound.L[i] : sound[i]) * gl;
      this.R[j] += (stereo ? sound.R[i] : sound[i]) * gr;
    }
  }

  /** Into [other], at [gain]. */
  into(other, gain = 1) {
    for (let i = 0; i < this.L.length; i++) {
      other.L[i] += this.L[i] * gain;
      other.R[i] += this.R[i] * gain;
    }
  }

  /** Dips after every kick, so the kick and the rest take turns. */
  duck(kicks, depth, release = 0.14) {
    for (const at of kicks) {
      const start = Math.round(at * SR);
      const end = Math.min(this.L.length, start + sec(release * 5));
      for (let j = Math.max(0, start); j < end; j++) {
        const t = (j - start) / SR;
        const gain = 1 - depth * Math.min(1, t / 0.003) * Math.exp(-t / release);
        this.L[j] *= gain;
        this.R[j] *= gain;
      }
    }
  }
}

function compose({ length, drop, end, seed, style = 'promo', hits = [], chimes = [] }) {
  const sty = STYLES[style];
  const calm = style === 'calm';
  const rand = random(seed);
  const play = instruments(rand);
  const n = sec(length);
  const { bars, bpm } = fit(end - drop, sty.tempo);
  const beat = (end - drop) / (bars * 4);
  const at = (bar, eighth) => drop + (bar * 8 + eighth) * (beat / 2);
  const drums = new Bus(n);
  const bass = new Bus(n);
  const pads = new Bus(n);
  const plucks = new Bus(n);
  const tune = new Bus(n);
  const space = new Bus(n);
  const kicks = [];

  // Before the drop: the chord swells, and noise rises into the beat.
  pads.add(play.pad(CHORDS[0].pad, Math.max(0.3, drop - 0.1), { attack: Math.min(calm ? 2 : 1.2, drop * 0.6), release: 0.4, bright: 900 }), 0, 0.9);
  if (drop > 1 && !calm) space.add(play.riser(Math.min(2.6, drop)), drop - Math.min(2.6, drop), 0.25);
  for (const t of hits) {
    drums.add(play.impact(), t, 0.9);
    space.add(play.impact(), t, 0.3);
    space.add(play.crash(1.6), t, 0.08);
  }
  // A chime as each chapter of a how-to begins.
  for (const t of chimes) {
    tune.add(play.mallet(hz(84), 1.6), t, 0.5, -0.15);
    tune.add(play.mallet(hz(89), 1.6), t + 0.16, 0.45, 0.15);
  }
  tune.add(play.mallet(hz(72)), drop - beat, 0.5, -0.2);
  tune.add(play.mallet(hz(74)), drop - beat / 2, 0.5, 0.2);
  tune.add(play.mallet(hz(77), 2), drop, 0.6);

  for (let bar = 0; bar < bars; bar++) {
    const chord = CHORDS[bar % 4];
    const last = bar === bars - 1;
    if (calm) {
      // What plays changes every eight bars, so a long video does not drone.
      const section = Math.floor(bar / 8) % 4;
      for (let e = 1; e < 8; e += 2) drums.add(play.shaker(), at(bar, e), 0.05, -0.3);
      bass.add(play.bass(hz(chord.bass), beat * 3.5), at(bar, 0), 0.3);
      pads.add(play.pad(chord.pad, beat * 4 - 0.02, { attack: 0.5, release: 1.2, bright: 1800 }), at(bar, 0), 1);
      if ((section === 1 || section === 2) && !last) {
        for (let e = 0; e < 8; e++) plucks.add(play.pluck(hz(chord.arp[ARP[e]]), 0.6), at(bar, e), 0.6, e % 2 ? 0.3 : -0.3);
      }
      if ((section === 2 || section === 3) && !last) {
        TUNE[Math.floor(bar / 4) % 2][bar % 4].forEach((note, e) => {
          if (note !== null) tune.add(play.mallet(hz(note)), at(bar, e), 0.45, 0.1);
        });
      }
      continue;
    }
    // Drums: four on the floor, claps on two and four, hats off the beat.
    for (let b = 0; b < 4; b++) {
      const t = at(bar, b * 2);
      if (!(last && b >= 2)) { drums.add(play.kick(), t, 0.8); kicks.push(t); }
      if (bar >= sty.clap && (b === 1 || b === 3) && !(last && b === 3)) {
        const clap = play.clap();
        drums.add(clap, t, 0.42);
        space.add(clap, t, 0.25);
      }
      drums.add(play.hat(b === 3 && bar % 2 === 1), at(bar, b * 2 + 1), b === 3 && bar % 2 === 1 ? 0.2 : 0.26, 0.25);
    }
    if (bar >= sty.shaker && !last) {
      for (let s = 0; s < 16; s++) {
        drums.add(play.shaker(), drop + (bar * 16 + s) * (beat / 4), s % 2 ? 0.11 : 0.05, -0.35);
      }
    }
    if (last) {
      // A roll of claps into the last chord.
      for (let s = 8; s < 16; s++) {
        drums.add(play.clap(), drop + (bar * 16 + s) * (beat / 4), 0.12 + 0.03 * (s - 8));
      }
      space.add(play.riser(beat * 4), at(bar, 0), 0.22);
    }

    // Bass: off the beat, with an octave on the last.
    for (const eighth of last ? [1, 3] : [1, 3, 5, 7]) {
      const note = chord.bass + (eighth === 7 ? 12 : 0);
      bass.add(play.bass(hz(note), beat * 0.42), at(bar, eighth), 0.45);
    }

    // The chord, held for the bar.
    pads.add(play.pad(chord.pad, beat * 4 - 0.02), at(bar, 0), 1);

    // The plucked arpeggio, and then the tune, come in as the style says.
    if (bar >= sty.arp) {
      for (let e = 0; e < 8; e++) {
        if (last && e >= 6) break;
        plucks.add(play.pluck(hz(chord.arp[ARP[e]])), at(bar, e), 1, e % 2 ? 0.3 : -0.3);
      }
    }

    if (bar >= sty.tune && !last) {
      const phrase = TUNE[Math.floor((bar - sty.tune) / 4) % 2][bar % 4];
      phrase.forEach((note, e) => {
        if (note !== null) tune.add(play.mallet(hz(note)), at(bar, e), 0.55, 0.1);
      });
    }
  }

  // The drop and the end are marked with a cymbal.
  if (!calm) {
    space.add(play.crash(), drop, 0.18);
    space.add(play.crash(3.5), end, 0.3);
  }

  // The last chord: F with an added G, rung out.
  const ring = Math.max(1, length - end);
  if (!calm) drums.add(play.kick(), end, 1);
  bass.add(play.bass(hz(41), Math.min(1.2, ring)), end, 0.45);
  pads.add(play.pad([53, 57, 60, 67, 69], ring, { attack: 0.02, release: 0.6, bright: 2200 }), end, 1.3);
  [65, 69, 72, 79].forEach((note, i) => plucks.add(play.pluck(hz(note), 1.2), end + i * 0.018, 0.9, i % 2 ? 0.4 : -0.4));
  tune.add(play.mallet(hz(77), 2.5), end, 0.6);
  tune.add(play.mallet(hz(84), 2.5), end + 0.02, 0.35);

  bass.duck(kicks, 0.6);
  pads.duck(kicks, 0.45, 0.18);
  plucks.duck(kicks, 0.25);
  pingPong(plucks.L, plucks.R, beat * 0.75);
  pingPong(tune.L, tune.R, beat * 0.75, 0.3, 0.22);

  const sends = new Bus(n);
  pads.into(sends, 0.5);
  plucks.into(sends, 0.45);
  tune.into(sends, 0.6);
  space.into(sends, 1);
  // No lows into the room: reverberant bass is only mud.
  filter(sends.L, 'hp', 250);
  filter(sends.R, 'hp', 250);
  const room = reverb(sends.L, sends.R);

  const mix = new Bus(n);
  drums.into(mix, 1);
  bass.into(mix, 1);
  pads.into(mix, 0.85);
  plucks.into(mix, 1.3);
  tune.into(mix, 0.75);
  space.into(mix, 0.6);
  for (let i = 0; i < n; i++) {
    mix.L[i] += room.L[i] * 0.7;
    mix.R[i] += room.R[i] * 0.7;
  }
  for (const side of [mix.L, mix.R]) {
    filter(filter(side, 'hp', 40), 'hp', 40);
    const air = filter(Float32Array.from(side), 'hp', 3500, 0.6);
    for (let i = 0; i < n; i++) side[i] += air[i] * 1.0;
  }
  return { mix, bars, bpm, level: sty.level, layers: { drums, bass, pads, plucks, tune, space, room } };
}

// --------------------------------------------------------------------------

/** Someone's own track, looped or cut to [length]. */
function track(file, length) {
  const raw = execFileSync('ffmpeg', [
    '-v', 'error', '-stream_loop', '-1', '-i', file, '-t', length.toFixed(3),
    '-f', 'f32le', '-ac', '2', '-ar', String(SR), 'pipe:1',
  ], { maxBuffer: 1 << 30 });
  const all = new Float32Array(raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength));
  const mix = new Bus(sec(length));
  for (let i = 0; i < mix.L.length && i * 2 + 1 < all.length; i++) {
    mix.L[i] = all[i * 2];
    mix.R[i] = all[i * 2 + 1];
  }
  return mix;
}

function rms(bus) {
  let sum = 0;
  for (let i = 0; i < bus.L.length; i++) sum += bus.L[i] ** 2 + bus.R[i] ** 2;
  return Math.sqrt(sum / (2 * bus.L.length));
}

/** Holds peaks under ±0.85 (-1.4 dBFS) without touching anything quieter than 0.6. */
function limit(bus) {
  for (const side of [bus.L, bus.R]) {
    for (let i = 0; i < side.length; i++) {
      const a = Math.abs(side[i]);
      if (a > 0.6) side[i] = Math.sign(side[i]) * (0.6 + 0.25 * Math.tanh((a - 0.6) / 0.25));
    }
  }
}

function fade(bus, start, end, fadeIn = 0) {
  for (let i = 0; i < bus.L.length; i++) {
    const t = i / SR;
    let gain = fadeIn > 0 ? Math.min(1, t / fadeIn) : 1;
    if (t > start) gain *= Math.max(0, 1 - (t - start) / (end - start)) ** 2;
    bus.L[i] *= gain;
    bus.R[i] *= gain;
  }
}

function writeWav(file, bus, rand) {
  const n = bus.L.length;
  const out = Buffer.alloc(44 + n * 4);
  out.write('RIFF', 0);
  out.writeUInt32LE(36 + n * 4, 4);
  out.write('WAVEfmt ', 8);
  out.writeUInt32LE(16, 16);
  out.writeUInt16LE(1, 20);
  out.writeUInt16LE(2, 22);
  out.writeUInt32LE(SR, 24);
  out.writeUInt32LE(SR * 4, 28);
  out.writeUInt16LE(4, 32);
  out.writeUInt16LE(16, 34);
  out.write('data', 36);
  out.writeUInt32LE(n * 4, 40);
  const sample = (x) => Math.max(-32768, Math.min(32767, Math.round(x * 32767 + rand() - rand())));
  for (let i = 0; i < n; i++) {
    out.writeInt16LE(sample(bus.L[i]), 44 + i * 4);
    out.writeInt16LE(sample(bus.R[i]), 46 + i * 4);
  }
  fs.writeFileSync(file, out);
}

/**
 * Write the sound for a video [length] seconds long to [out] (a WAV).
 * Returns what it made, for the record.
 */
function soundtrack({ length, cues = [], out, music = null, seed = 1, style = 'promo' }) {
  const rand = random(seed + 7);
  const play = instruments(rand);
  const first = (kind) => cues.find((c) => c.kind === kind)?.t;
  const drop = Math.max(0.6, first('drop') ?? 0.6);
  let end = first('end') ?? length - 4;
  if (end - drop < 4) end = Math.max(drop + 4, length - 1);

  let mix;
  let made;
  if (music) {
    mix = track(music, length);
    made = { music };
    fade(mix, length - 2.5, length, 0.4);
  } else {
    const piece = compose({
      length, drop, end, seed, style,
      hits: cues.filter((c) => c.kind === 'hit').map((c) => c.t),
      chimes: cues.filter((c) => c.kind === 'chapter').map((c) => c.t),
    });
    mix = piece.mix;
    made = { bars: piece.bars, bpm: Math.round(piece.bpm * 10) / 10 };
    fade(mix, length - 1.6, length);
  }

  // The music sits under the clicks — about -19 dBFS, or -22.5 when calm —
  // with its peaks held.
  const level = (STYLES[style] || STYLES.promo).level / (rms(mix) || 1);
  scale(mix.L, level);
  scale(mix.R, level);
  limit(mix);

  let ticks = 0;
  for (const cue of cues) {
    if (cue.t < 0 || cue.t > length) continue;
    if (cue.kind === 'tap') mix.add(play.click(), cue.t, 0.55);
    if (cue.kind === 'key') mix.add(play.key(), cue.t, 0.22, (rand() - 0.5) * 0.3);
    if (cue.kind === 'tick') mix.add(play.mallet(hz(TICKS[ticks++ % TICKS.length]), 0.9), cue.t, 0.3);
    // With someone's own track the hits and chimes are not in the music.
    if (music && cue.kind === 'hit') mix.add(play.impact(), cue.t, 0.45);
    if (music && cue.kind === 'chapter') mix.add(play.mallet(hz(84), 1.6), cue.t, 0.3);
  }
  limit(mix);
  writeWav(out, mix, rand);
  return made;
}

/** [video] with [wav] as its sound, to [out]; chapters and title kept. */
function withSound(video, wav, out) {
  execFileSync('ffmpeg', [
    '-y', '-hide_banner', '-loglevel', 'error', '-i', video, '-i', wav,
    '-map', '0:v', '-map', '1:a', '-map_metadata', '0', '-map_chapters', '0',
    '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k', '-shortest', '-movflags', '+faststart', out,
  ], { stdio: 'inherit' });
}

module.exports = { soundtrack, withSound, compose, SR };
