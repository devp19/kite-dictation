// One sky behind the whole page. The time of day follows the scroll; the clouds are hers, drawn once by the same shader.
import { puff, reduced } from "./kite.js";

const hex = (s) => s.split(" ").map((c) => [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16)));
/** Four colours from the top of the window to the bottom. */
const light = {
  morning: hex("#93c9ff #bcdfff #e0f1ff #fbf7ef"), noon: hex("#7cbfff #a9d7ff #d2ebff #f1f9ff"), afternoon: hex("#a9d3ff #d3e4fb #ffeadb #ffd9bd"),
  dusk: hex("#b4bdff #d3ccff #fbd6d9 #ffc9b2"), late: hex("#a5adfa #c8bcf8 #f4c4d8 #ffbda3"), evening: hex("#97a0f3 #b4acf4 #dcb9e6 #f9bfba"),
  night: hex("#070b26 #0f1745 #1c2a72 #3a4ba0"), dawn: hex("#eef6ff #f7fafd #fffbf4 #fffaf0"), clear: hex("#a4d3ff #c7e4ff #e4f2ff #fffaf0"),
};
const dark = {
  morning: hex("#0a1030 #14205a #22338a #35509f"), noon: hex("#0a1438 #11296a #1c4390 #2f62b4"), afternoon: hex("#101442 #26266c #4b3580 #774a83"),
  dusk: hex("#12123f #2c2468 #55327a #82456f"), late: hex("#10103a #28205f #4c2c70 #743d6c"), evening: hex("#0c0f35 #1d1c56 #392868 #58356f"),
  night: hex("#03051a #080d2f #101a4e #1d2b70"), dawn: hex("#0a0f2b #0a0f2b #0b112f #0c1334"), clear: hex("#0a1030 #14205a #22338a #35509f"),
};
const scheme = matchMedia("(prefers-color-scheme: dark)");
const air = document.querySelector("#air"), paper = air.getContext("2d"), stars = document.querySelector("#stars"), sun = document.querySelector("#sun");
const mix = (a, b, f) => a.map((row, i) => row.map((v, j) => v + (b[i][j] - v) * f));

// Drawn very small and stretched, which makes them soft. They keep to the sides, away from the words.
const far = [[-7, 20, 460, 0.10, 0.5, 1.7], [82, 44, 560, 0.16, 0.55, 4.1], [-12, 74, 620, 0.2, 0.45, 5.6]].map(([x, y, size, speed, opacity, time]) => {
  const canvas = document.createElement("canvas");
  canvas.className = "far";
  canvas.width = canvas.height = 200;
  canvas.style.cssText = `left:${x}%;width:min(${size}px, 58vw);opacity:${opacity}`;
  document.querySelector("#far").append(canvas);
  puff(canvas, time, 0.12 + time * 0.02);
  return { canvas, speed, size, y: y / 100 };
});

function sprinkle() {
  stars.width = innerWidth;
  stars.height = innerHeight;
  const pen = stars.getContext("2d");
  let seed = 11;
  const next = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let i = 0; i < 90; i++) {
    pen.globalAlpha = 0.25 + next() * 0.6;
    pen.fillStyle = "#fff";
    pen.beginPath();
    pen.arc(next() * stars.width, next() ** 1.5 * stars.height * 0.9, 0.6 + next() * 1.1, 0, 7);
    pen.fill();
  }
}
sprinkle();

let stops = [], drawn = "", quiet = 0, wind = 0;

export const sky = {
  hush: false,                                 // the Wi-Fi is off
  /** Every [data-sky] says what the light is like when it is in the middle of the window. */
  measure() {
    stops = [...document.querySelectorAll("[data-sky]")].flatMap((el) => {
      const box = el.getBoundingClientRect(), top = box.top + scrollY, hold = Math.max(box.height / 2 - innerHeight * 0.5, 0), middle = top + box.height / 2;
      return [{ at: middle - hold, name: el.dataset.sky }, { at: middle + hold, name: el.dataset.sky }];
    });
    if (stars.width !== innerWidth) sprinkle();
  },
  frame(y, dt) {
    quiet += ((this.hush ? 1 : 0) - quiet) * (reduced.matches ? 1 : 1 - Math.exp(-dt / 0.16));
    if (Math.abs(quiet - (this.hush ? 1 : 0)) < 0.002) quiet = this.hush ? 1 : 0;
    const middle = y + innerHeight / 2;
    let i = stops.findIndex((s) => s.at > middle);
    if (i < 0) i = stops.length - 1;
    const a = stops[Math.max(i - 1, 0)], b = stops[i];
    let f = b.at > a.at ? Math.min(Math.max((middle - a.at) / (b.at - a.at), 0), 1) : 0;
    f = f * f * (3 - 2 * f);
    const key = [a.name, b.name, f.toFixed(3), quiet.toFixed(3), scheme.matches, quiet > 0.01 && y].join();
    if (key !== drawn) {
      drawn = key;
      const set = scheme.matches ? dark : light, now = mix(mix(set[a.name], set[b.name], f), set.night, quiet);
      const fill = paper.createLinearGradient(0, 0, 0, air.height);
      now.forEach((c, n) => fill.addColorStop(n / 3, `rgb(${c.join()})`));
      paper.fillStyle = fill;
      paper.fillRect(0, 0, air.width, air.height);
      const plain = (a.name === "dawn" ? 1 - f : 0) + (b.name === "dawn" ? f : 0), night = scheme.matches ? Math.max(1 - plain, 0) : 0;
      stars.style.opacity = Math.max(quiet, night * 0.55);
      document.querySelector("#far").style.opacity = (1 - plain) * (scheme.matches ? 0.16 : 1 - 0.8 * quiet);
      // The sun stands on the right and is down by the evening. Then the moon comes up on the left, and leaves with the words.
      const day = Math.min(y / (stops.find((s) => s.name === "evening")?.at ?? 1), 1), up = quiet > 0.01, narrow = innerWidth < 760;
      sun.style.transform = up ? `translate3d(${innerWidth * 0.07}px, ${innerHeight * (0.34 - 0.24 * quiet) - Math.max(middle - (stops.findLast((s) => s.name === "evening")?.at ?? middle), 0)}px, 0)` : `translate3d(${innerWidth * ((narrow ? 0.87 : 0.8) + 0.06 * day)}px, ${innerHeight * (0.13 + 1.1 * day)}px, 0)`;
      sun.style.opacity = up ? (narrow ? 0 : quiet) : 1 - plain;   // on a phone the words need the room
    }
    if (!reduced.matches) wind += dt * (1 - quiet);
    for (const { canvas, speed, size, y: from } of far) {
      const room = innerHeight + size, down = (((from * innerHeight + size - y * speed) % room) + room) % room - size;   // out at the top, back in at the bottom
      canvas.style.transform = `translate3d(${Math.sin(wind * 0.05 + speed * 60) * 60}px, ${down}px, 0)`;
    }
  },
};
