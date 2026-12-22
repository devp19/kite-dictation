// Where everything is while you scroll: which scene is on, where Kite and her key should be, and one clock for all of it.
import { Kite, reduced } from "./kite.js";
import { sky } from "./sky.js";

const $ = (selector, root = document) => root.querySelector(selector);

/** What a scene does, by its name in data-scene. Any of: enter(), leave(), frame(progress, dt), hold(), release(). */
export const acts = {};
export const kite = new Kite($("#kite canvas"));
/** She flies here instead of to her perch, when a scene wants her somewhere: {x, y, size}. */
export const errand = { to: null };

/** Called on every frame with how far the Mac's part of the page has been scrolled. */
let film;
export const onFilm = (does) => { film = does; };

const mac = $(".stage");
const scenes = [...document.querySelectorAll("[data-scene]")].map((el) => {
  const inside = el.closest(".mac-story") ? mac : el;
  return { el, name: el.dataset.scene, perch: $(".perch", inside), slot: $(".slot", inside) };
});

/** Follows a place on the page. When the place changes, what is left of the way there is closed by a spring. */
class Traveller {
  constructor(el, pull, drag) {
    Object.assign(this, { el, pull, drag, x: 0, y: 0, size: 0, off: [0, 0, 0], speed: [0, 0, 0] });
  }
  follow(place, goal, dt, loose) {
    if (this.place !== undefined && (place !== this.place || loose)) {
      const old = this.goal;
      this.off = this.off.map((v, i) => v + old[i] - goal[i]);
      if (reduced.matches) {
        this.off = [0, 0, 0];
        if (place !== this.place) this.el.animate({ opacity: [0, 1] }, 260);
      }
    }
    this.place = place;
    this.goal = goal;
    for (let n = 0; n < 2; n++) for (let i = 0; i < 3; i++) {
      this.speed[i] += (-this.off[i] * this.pull - this.speed[i] * this.drag) * dt / 2;
      this.off[i] += this.speed[i] * dt / 2;
    }
    [this.x, this.y, this.size] = goal.map((v, i) => v + this.off[i]);
  }
}
const her = new Traveller($("#carry-kite"), 60, 12.5), key = new Traveller($("#carry-key"), 130, 19);
const pill = $("#carry-pill"), keyButton = $("#key");

export let scene = scenes[0];
let tops = [], whole = 0;
const lid = $(".lid");

function measure() {
  tops = scenes.map(({ el }) => { const box = el.getBoundingClientRect(); return { top: box.top + scrollY, height: box.height }; });
  whole = document.documentElement.scrollHeight;
  sky.measure();
}

const centre = (el) => { const b = el.getBoundingClientRect(); return [b.left + b.width / 2, b.top + b.height / 2, b.width]; };

// The first scene: she falls out of the notch.
let fall = reduced.matches || scrollY > 80 ? 1 : 0;
kite.falling = fall < 1;

let last = 0, running = false;
function tick(now) {
  if (document.hidden) { running = false; return; }
  requestAnimationFrame(tick);
  const dt = last ? Math.min((now - last) / 1000, 0.04) : 1 / 60, y = scrollY, view = innerHeight;
  last = now;

  // A scene is on from the moment its top passes the middle; at the end of the page the last one gets its turn too.
  const left = Math.max(whole - y - view, 0), line = y + view * (0.55 + 0.45 * Math.max(1 - left / (view * 0.12), 0));
  let i = tops.findLastIndex((t) => t.top <= line);
  if (i < 0) i = 0;
  if (scenes[i] !== scene) {
    acts[scene.name]?.leave?.();
    scene = scenes[i];
    errand.to = null;
    document.documentElement.dataset.on = scene.name;
    acts[scene.name]?.enter?.();
  }
  const act = acts[scene.name], { top, height } = tops[i];
  act?.frame?.(Math.min(Math.max((y - top) / Math.max(height - view, 1), 0), 1), dt);

  film?.(y - mac.parentElement.offsetTop, view, dt);

  // The sentence in the wind sways as soon as any of it can be seen.
  const wash = tops[1];
  if (scene !== scenes[1] && wash.top < y + view && wash.top + wash.height > y) acts.loose.frame(y < wash.top ? 0 : 1, dt, false);

  // Kite
  const goal = errand.to ? [errand.to.x, errand.to.y, errand.to.size] : centre(scene.perch);
  if (fall < 1) {
    if (kite.kitchen !== undefined) fall = Math.min(fall + dt / 0.38, 1);
    const drop = fall * fall;
    kite.jelly.value = -0.34 * fall;
    her.follow(scene.perch, [goal[0], -40 + (goal[1] + 40) * drop, goal[2] * (0.42 + 0.58 * drop)], dt);
    if (fall === 1) { kite.falling = false; kite.land(); acts.hero.landed?.(); }
  } else {
    her.follow(errand.to ? "errand" : scene.perch, goal, dt, errand.to);
  }
  const lean = reduced.matches ? 0 : Math.max(-14, Math.min(14, her.speed[0] * 0.012));
  her.el.style.transform = `translate3d(${her.x}px, ${her.y}px, 0) rotate(${lean}deg) scale(${Math.max(her.size, 1) / 320})`;
  pill.style.transform = `translate3d(${her.x}px, ${her.y + her.size * 0.36}px, 0)`;
  Object.assign(kite.at, { x: her.x, y: her.y, size: her.size });
  if (her.y > -her.size && her.y < view + her.size) kite.frame(dt);

  // Her key. Where there is nothing to dictate it sinks out of the window.
  const slot = scene.slot, rest = slot ? centre(slot) : [key.x || innerWidth / 2, view + 160, key.size || 100];
  key.follow(slot ?? "away", rest, dt);
  const away = !slot && key.y > view + 90;
  if (keyButton.inert !== !slot) { keyButton.inert = !slot; }
  key.el.style.visibility = away ? "hidden" : "";
  if (!away) key.el.style.transform = `translate3d(${key.x}px, ${key.y}px, 0) scale(${key.size / 148})`;

  lid.style.transform = `translate3d(0, ${-y}px, 0)`;
  sky.frame(y, dt);
}
function wake() { if (!running && !document.hidden) { running = true; last = 0; requestAnimationFrame(tick); } }

export function begin() {
  measure();
  new ResizeObserver(measure).observe(document.body);
  addEventListener("resize", measure);
  document.addEventListener("visibilitychange", wake);
  document.documentElement.dataset.on = scene.name;
  acts[scene.name]?.enter?.();
  wake();
}
