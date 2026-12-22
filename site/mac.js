// The MacBook: its lid opens with the scroll, the live screen lies exactly on the picture, and the camera moves in and out.
// The pictures are our own renders (tools/mac). mac.json says where the screen is in each of them.
import { reduced } from "./kite.js";

const $ = (selector) => document.querySelector(selector);
const info = await fetch("mac/mac.json").then((r) => r.json());
const { size, steps } = info.opening, last = steps.length - 1, percent = (v) => `${v * 100}%`;
const laptop = $(".laptop"), lid = $(".laptop canvas"), front = $(".laptop img"), screen = $(".screen"), notch = $(".laptop .notch"), pen = lid.getContext("2d");
[lid.width, lid.height] = size;
laptop.style.setProperty("--ratio", size[0] / size[1]);
{
  const { left, top, width, height, radius, notch: n } = info.opening.screen;
  Object.assign(screen.style, { left: percent(left), top: percent(top), width: percent(width), height: percent(height), borderRadius: `${radius[0] * 100}cqw ${radius[1] * 100}cqw 0 0` });
  Object.assign(notch.style, { left: percent((n.left - left) / width), width: percent(n.width / width), height: percent(n.height / height), borderRadius: `0 0 ${n.radius * 100}cqw ${n.radius * 100}cqw` });
}

const pictures = [];
/** Fetches the frames once the Mac is near, the ends first, so that there is always one to show. */
export function fetchFrames() {
  if (pictures.length) return;
  for (let i = 0; i <= last; i++) pictures.push(null);
  for (const i of [0, last, ...Array.from({ length: last - 1 }, (_, n) => n + 1)]) {
    const img = new Image();
    img.src = `mac/open-${String(i).padStart(2, "0")}.webp`;
    img.decode().then(() => { pictures[i] = img; drawn = -1; }, () => {});
  }
}

/** The matrix that lays a w × h box onto four corners. */
function onto(w, h, [p, q, r, s]) {
  const dx1 = q[0] - r[0], dx2 = s[0] - r[0], dx3 = p[0] - q[0] + r[0] - s[0], dy1 = q[1] - r[1], dy2 = s[1] - r[1], dy3 = p[1] - q[1] + r[1] - s[1];
  const d = dx1 * dy2 - dx2 * dy1, g = (dx3 * dy2 - dx2 * dy3) / d, k = (dx1 * dy3 - dx3 * dy1) / d;
  return `matrix3d(${[(q[0] - p[0] + g * q[0]) / w, (q[1] - p[1] + g * q[1]) / w, 0, g / w, (s[0] - p[0] + k * s[0]) / h, (s[1] - p[1] + k * s[1]) / h, 0, k / h, 0, 0, 1, 0, p[0], p[1], 0, 1].join()})`;
}

let drawn = -1, frame = 0;
/** How far the lid is open, from 0 to 1. */
export function open(amount) {
  frame = Math.round(Math.min(Math.max(amount, 0), 1) * last);
  if (drawn === frame) return;
  const near = pictures.map((p, i) => [p, Math.abs(i - frame)]).filter(([p]) => p).sort((x, y) => x[1] - y[1])[0];
  if (!near) return;
  drawn = near[1] ? -1 : frame;
  pen.clearRect(0, 0, lid.width, lid.height);
  pen.drawImage(near[0], 0, 0, lid.width, lid.height);
  const up = frame === last;
  front.style.opacity = up && front.complete ? 1 : 0;
  lid.style.opacity = up && front.complete ? 0 : 1;
  const wide = laptop.offsetWidth, high = laptop.offsetHeight, x = screen.offsetLeft, y = screen.offsetTop;
  screen.style.transform = up ? "" : onto(screen.offsetWidth, screen.offsetHeight, steps[frame].corners.map(([u, v]) => [u * wide - x, v * high - y]));
  screen.style.visibility = steps[frame].seen ? "" : "hidden";
  screen.style.opacity = Math.min(Math.max((frame / last - 0.45) / 0.3, 0), 1);
}
/** Where somebody can sit on the lid, in the window: in its middle while it is closed, on its upper edge once that is up. */
export function edge() {
  const box = laptop.getBoundingClientRect(), [p, q, r] = steps[frame].corners;
  return { x: box.left + (p[0] + q[0]) / 2 * box.width, y: box.top + Math.min(p[1], (p[1] + r[1]) / 2) * box.height };
}

/** Where the camera is: 0 looks at the whole Mac, 1 is inside its screen, and `side` moves the Mac over for the cable. */
export function camera(inside, side, lift) {
  if (reduced.matches) { inside = Math.round(inside); side = Math.round(side); }
  const wide = laptop.offsetWidth, high = laptop.offsetHeight, w = screen.offsetWidth, h = screen.offsetHeight;
  const full = innerWidth < 960 ? 1 : Math.max(innerWidth / w, innerHeight / h) * 1.03, size = (1 + (full - 1) * inside) * (1 - 0.1 * side);
  // Inside, the middle of the screen is the middle of the window.
  const cx = (screen.offsetLeft + w / 2 - wide / 2) * size, cy = laptop.offsetTop + high + (screen.offsetTop + h / 2 - high) * size;
  const x = -cx * inside + innerWidth * (innerWidth < 960 ? 0 : 0.025) * side, y = innerWidth < 960 ? 0 : (innerHeight / 2 - cy) * inside;
  laptop.style.transform = `translate(${x}px, ${y + lift}px) scale(${size})`;
}
/** Where the cable goes in: the left side of the base. */
export function port() {
  const box = laptop.getBoundingClientRect();
  return { x: Math.max(box.left + box.width * 0.07, 6), y: box.top + box.height * 0.872 };
}
export const keys = info.keys, keyboard = info.keyboard;
