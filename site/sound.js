// Small sounds, made here from a few fading waves. There are no files. The key sounds are the app's own (app/Welcome/Sound.swift).

/** A part of a sound: a tone that slides from one pitch to another, or noise without a pitch. `fade` in seconds, `loud` from 0 to 1. */
const chord = (notes, loud) => notes.flatMap(([at, pitch]) => [
  { at, from: pitch, to: pitch, fade: 0.17, loud }, { at, from: pitch * 2, to: pitch * 2, fade: 0.07, loud: loud * 0.3 }, { at, from: pitch / 2, to: pitch / 2, fade: 0.12, loud: loud * 0.4 }]);
export const recipes = {
  down: [0.09, [{ fade: 0.0016, loud: 0.15 }, { from: 210, to: 130, fade: 0.016, loud: 0.32 }, { from: 1250, to: 1000, fade: 0.0035, loud: 0.1 }, { at: 0.004, fade: 0.001, loud: 0.06 }]],
  up: [0.07, [{ fade: 0.0009, loud: 0.17 }, { from: 460, to: 520, fade: 0.008, loud: 0.22 }, { from: 2300, to: 2500, fade: 0.0028, loud: 0.13 }]],
  on: [0.12, [{ fade: 0.001, loud: 0.14 }, { from: 330, to: 300, fade: 0.01, loud: 0.2 }, { at: 0.045, fade: 0.001, loud: 0.12 }, { at: 0.045, from: 560, to: 620, fade: 0.012, loud: 0.2 }]],
  off: [0.12, [{ fade: 0.001, loud: 0.14 }, { from: 560, to: 500, fade: 0.01, loud: 0.2 }, { at: 0.045, fade: 0.001, loud: 0.12 }, { at: 0.045, from: 310, to: 250, fade: 0.014, loud: 0.24 }]],
  poke: [0.26, [{ fade: 0.02, loud: 0.05 }, { from: 420, to: 170, fade: 0.03, loud: 0.24 }, { at: 0.07, from: 180, to: 330, fade: 0.035, loud: 0.17 }]],
  tap: [0.05, [{ fade: 0.0008, loud: 0.09 }, { from: 720, to: 640, fade: 0.006, loud: 0.09 }]],
  catch: [0.1, [{ from: 260, to: 560, fade: 0.022, loud: 0.2 }, { fade: 0.002, loud: 0.05 }]],
  lid: [0.3, [{ fade: 0.004, loud: 0.12 }, { from: 150, to: 95, fade: 0.05, loud: 0.3 }, { at: 0.05, from: 620, to: 660, fade: 0.05, loud: 0.05 }]],
  unplug: [0.4, [{ fade: 0.003, loud: 0.3 }, { from: 240, to: 70, fade: 0.05, loud: 0.34 }, { at: 0.03, fade: 0.012, loud: 0.12 }, { at: 0.075, fade: 0.005, loud: 0.1 }, { at: 0.12, fade: 0.003, loud: 0.07 }]],
  plug: [0.2, [{ fade: 0.002, loud: 0.2 }, { from: 190, to: 150, fade: 0.02, loud: 0.3 }, { at: 0.06, from: 880, to: 900, fade: 0.05, loud: 0.09 }]],
  rattle: [0.6, [0, 0.05, 0.11, 0.3, 0.36, 0.41, 0.47].map((at, i) => ({ at, from: 700 + i * 130 % 420, to: 600 + i * 130 % 420, fade: 0.009, loud: 0.13 }))],
  send: [0.2, [{ fade: 0.018, loud: 0.06 }, { from: 380, to: 900, fade: 0.035, loud: 0.17 }]],
  receive: [0.25, [{ from: 740, to: 620, fade: 0.03, loud: 0.15 }, { at: 0.06, from: 990, to: 930, fade: 0.045, loud: 0.13 }]],
  done: [0.9, chord([[0, 659.3], [0.11, 987.8]], 0.17)],
};
const volume = 0.6;

export function samples([length, waves], pitch, rate) {
  const count = Math.floor(length * rate), out = new Float32Array(count);
  let seed = 7;
  for (const { at = 0, from = 0, to = 0, fade, loud } of waves) {
    let phase = 0, low = 0;
    for (let i = Math.floor(at * rate); i < count; i++) {
      const t = i / rate - at, shape = Math.exp(-t / fade) * Math.min(Math.max(t, 0) / 0.0006, 1) * loud;
      if (from) {
        phase += 2 * Math.PI * pitch * (to + (from - to) * Math.exp(-t / 0.012)) / rate;
        out[i] += Math.sin(phase) * shape;
      } else {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        low += (seed / 0xffffffff * 2 - 1 - low) * 0.45;    // softened, or it hisses
        out[i] += low * shape;
      }
    }
  }
  for (let i = 0; i < Math.min(200, count); i++) out[count - 1 - i] *= i / 200;
  return out;
}

/** Starts one sound on any context, also one that only renders. */
export function start(context, name, when = 0, pitch = 1) {
  const data = samples(recipes[name], pitch, context.sampleRate), buffer = context.createBuffer(1, data.length, context.sampleRate);
  buffer.copyToChannel(data, 0);
  play(context, buffer, when);
  return buffer;
}
function play(context, buffer, when) {
  const source = new AudioBufferSourceNode(context, { buffer }), gain = new GainNode(context, { gain: volume });
  source.connect(gain).connect(context.destination);
  source.start(when);
}

let context, on = true;
try { on = localStorage.getItem("sound") !== "off"; } catch {}
const takes = {}, shifts = [1, 0.955, 1.04, 0.98, 1.02];   // a touch apart, so that no two presses in a row sound the same

export const sound = {
  get on() { return on; },
  set on(value) {
    on = value;
    try { localStorage.setItem("sound", on ? "on" : "off"); } catch {}
  },
  /** Only ever called for something a person just did. */
  play(name) {
    if (!on || !navigator.userActivation?.hasBeenActive && navigator.userActivation) return;
    context ??= new AudioContext({ latencyHint: "interactive" });
    if (context.state !== "running") context.resume();
    const mine = takes[name] ??= { turn: 0, buffers: [] }, i = mine.turn++ % shifts.length;
    if (mine.buffers[i]) play(context, mine.buffers[i], 0); else mine.buffers[i] = start(context, name, 0, shifts[i]);
  },
};
document.addEventListener("visibilitychange", () => { if (context) document.hidden ? context.suspend() : context.resume(); });
