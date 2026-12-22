// The internet, as a cable you can pull out of the wall. A rope of points, each kept at its distance from the next.
import { reduced } from "./kite.js";
import { sound } from "./sound.js";
import { port } from "./mac.js";

const svg = document.querySelector(".cable"), paths = [...svg.querySelectorAll("path")], plug = document.querySelector("#plug"), socket = document.querySelector(".socket");
const count = 18, points = Array.from({ length: count }, () => ({ x: 0, y: 0, px: 0, py: 0 }));
let inWall = true, drag = null, ready = false, moved = false;

export const cable = { changed: (inWall, byHand) => {}, get in() { return inWall; } };
const hole = () => { const b = socket.getBoundingClientRect(); return { x: b.left + b.width / 2, y: b.top + b.height / 2 }; };

export function plugIn(on, byHand = false) {
  if (inWall === on) return;
  inWall = on;
  plug.setAttribute("aria-pressed", on);
  socket.classList.toggle("live", on);
  if (byHand) sound.play(on ? "plug" : "unplug");
  if (!on) {
    socket.classList.remove("zap"); void socket.offsetWidth; socket.classList.add("zap");
    if (!drag) for (const [i, p] of points.entries()) { const f = i / count; p.px = p.x - 26 * f; p.py = p.y + 14 * f; }
  }
  cable.changed(on, byHand);
}

plug.addEventListener("pointerdown", (e) => { if (e.button) return; plug.setPointerCapture(e.pointerId); drag = { x: e.clientX, y: e.clientY }; moved = false; });
plug.addEventListener("pointermove", (e) => {
  if (!drag) return;
  const h = hole(), far = Math.hypot(e.clientX - h.x, e.clientY - h.y);
  if (Math.hypot(e.clientX - drag.x, e.clientY - drag.y) > 6) moved = true;
  Object.assign(drag, { x: e.clientX, y: e.clientY });
  if (moved && inWall && far > 70) plugIn(false, true);
  else if (moved && !inWall && far < 34) { plugIn(true, true); drag = null; }
});
for (const kind of ["pointerup", "pointercancel"]) plug.addEventListener(kind, () => { drag = null; });
plug.addEventListener("click", (e) => { if (!moved || e.detail === 0) plugIn(!inWall, true); moved = false; });

/** `seen` from 0 to 1: how much of the cable has come into view. */
export function frame(dt, seen) {
  svg.style.opacity = plug.style.opacity = socket.style.opacity = seen;
  plug.inert = seen < 0.5;
  if (seen <= 0) { ready = false; return; }
  const from = port(), wall = hole(), floor = innerHeight - 26, long = Math.hypot(from.x - wall.x, from.y - wall.y) * 1.16 / (count - 1);
  if (!ready) { points.forEach((p, i) => { p.x = p.px = from.x + (wall.x - from.x) * i / (count - 1); p.y = p.py = from.y + (wall.y - from.y) * i / (count - 1); }); ready = true; }
  const step = Math.min(dt, 1 / 50), rounds = reduced.matches ? 60 : 1;
  for (let r = 0; r < rounds; r++) {
    for (const p of points) {
      const vx = (p.x - p.px) * 0.965, vy = (p.y - p.py) * 0.965;
      p.px = p.x; p.py = p.y;
      p.x += vx; p.y += vy + 2300 * step * step;
      if (p.y > floor) { p.y = floor; p.px = p.x - vx * 0.5; }
    }
    for (let n = 0; n < 24; n++) {
      Object.assign(points[0], from);
      if (inWall && !drag) Object.assign(points[count - 1], wall);
      else if (drag) Object.assign(points[count - 1], inWall ? { x: wall.x + (drag.x - wall.x) * 0.35, y: wall.y + (drag.y - wall.y) * 0.35 } : drag);
      for (let i = 1; i < count; i++) {
        const p = points[i - 1], q = points[i], dx = q.x - p.x, dy = q.y - p.y, d = Math.hypot(dx, dy) || 1, off = (d - long) / d / 2;
        p.x += dx * off; p.y += dy * off; q.x -= dx * off; q.y -= dy * off;
      }
    }
  }
  let d = `M${from.x} ${from.y}`;
  for (let i = 1; i < count - 1; i++) { const p = points[i], q = points[i + 1]; d += `Q${p.x.toFixed(1)} ${p.y.toFixed(1)} ${((p.x + q.x) / 2).toFixed(1)} ${((p.y + q.y) / 2).toFixed(1)}`; }
  const end = points[count - 1], before = points[count - 3];
  d += `L${end.x.toFixed(1)} ${end.y.toFixed(1)}`;
  for (const path of paths) path.setAttribute("d", d);
  const turn = inWall && !drag ? 180 : Math.atan2(end.y - before.y, end.x - before.x) * 180 / Math.PI;
  plug.style.transform = `translate(${end.x}px, ${end.y}px) rotate(${turn}deg)`;
}
