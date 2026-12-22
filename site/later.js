// The scenes after the Mac: text that changes its mind, the numbers as toys, a chat with Kite, and a keyboard that follows yours.
import { reduced } from "./kite.js";
import { sound } from "./sound.js";
import { acts, errand, kite } from "./story.js";
import { keys, keyboard } from "./mac.js";

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const make = (tag, text, name = "") => Object.assign(document.createElement(tag), { textContent: text, className: name });
const still = () => reduced.matches;

// MARK: Text that changes its mind

const bare = (word) => word.toLowerCase().replace(/[^a-z]/g, "");
/** Turns the text in `box` into another one. Words in both walk to their new place, the rest go to Kite or come from her. */
export function morph(box, text) {
  const old = $$("span", box).map((el) => ({ el, word: bare(el.textContent), at: el.getBoundingClientRect() }));
  const lines = text.split("\n").flatMap((line, i) => [...(i ? [make("br", "")] : []), ...line.split(" ").flatMap((w) => [make("span", w), " "])]);
  box.replaceChildren(...lines);
  if (still()) return;
  const her = kite.at, ease = "cubic-bezier(.3, 1.25, .4, 1)";
  $$("span", box).forEach((el, i) => {
    const at = el.getBoundingClientRect(), match = old.find((o) => !o.used && o.word && o.word === bare(el.textContent));
    if (match) {
      match.used = true;
      el.animate({ transform: [`translate(${match.at.left - at.left}px, ${match.at.top - at.top}px)`, "none"] }, { duration: 620, delay: i * 7, easing: ease, fill: "backwards" });
    } else {
      el.classList.add("new");
      el.animate({ transform: [`translate(${her.x - at.left - at.width / 2}px, ${her.y - at.top}px) scale(.1)`, "none"], opacity: [0, 1, 1] }, { duration: 560, delay: 170 + i * 14, easing: ease, fill: "backwards" });
    }
  });
  for (const o of old) {
    if (o.used) continue;
    const ghost = make("span", o.el.textContent, "ghost");
    ghost.style.cssText = `left:${o.at.left}px;top:${o.at.top}px;font:${getComputedStyle(box).font};letter-spacing:${getComputedStyle(box).letterSpacing}`;
    document.body.append(ghost);
    ghost.animate({ transform: ["none", `translate(${her.x - o.at.left - o.at.width / 2}px, ${her.y - o.at.top}px) scale(.1) rotate(${(her.x - o.at.left) / 20}deg)`], opacity: [1, 1, 0] }, { duration: 420, delay: Math.random() * 120, easing: "ease-in", fill: "both" }).finished.then(() => ghost.remove());
  }
}

// MARK: 0.2 seconds

const beat = $("#beat"), dial = $("#dial"), result = $("#result");
const clean = result.textContent, raw = "um let’s uh let’s meet friday at ten";
result.textContent = raw;
let beats = 0;
function race(byHand) {
  const mine = ++beats, begun = performance.now();
  result.classList.remove("on");
  result.textContent = raw;
  const count = () => {
    if (mine !== beats) return;
    const t = Math.min((performance.now() - begun) / 1000, 0.2);
    dial.textContent = t.toFixed(2);
    if (t < 0.2) return requestAnimationFrame(count);
    result.classList.add("on");
    result.textContent = clean;
    if (byHand) sound.play("done");
  };
  count();
}
beat.addEventListener("click", () => race(true));
/** Runs once, a moment after `el` has come into view. */
const once = (el, does) => new IntersectionObserver((seen, watch) => { if (seen[0].isIntersecting) { watch.disconnect(); setTimeout(does, 700); } }, { threshold: 0.7 }).observe(el);
once(beat, () => { if (!beats) race(false); });

// MARK: 89 of 100 words

const heap = $("#heap");
let seed = 5;
const next = () => (seed = seed * 16807 % 2147483647) / 2147483647;
const wrong = new Set();
while (wrong.size < 11) wrong.add(Math.floor(next() * 100));
heap.append(...Array.from({ length: 100 }, (_, i) => { const el = make("i", "", wrong.has(i) ? "off" : ""); el.style.setProperty("--w", (1.6 + next() * 3.6).toFixed(2)); return el; }));
let fallen = false;
function shake(byHand) {
  fallen = !fallen;
  $("#shake .cap").textContent = fallen ? "Put them back" : "Shake it";
  if (byHand) sound.play(fallen ? "rattle" : "catch");
  if (still()) { heap.classList.toggle("fallen", fallen); return; }
  const ground = heap.getBoundingClientRect().bottom;
  for (const el of heap.children) {
    if (!el.classList.contains("off")) { if (fallen) el.animate({ transform: ["none", `translate(${next() * 6 - 3}px, ${next() * 6 - 3}px)`, `translate(${next() * 6 - 3}px, 0)`, "none"] }, { duration: 260 }); continue; }
    const drop = ground - el.getBoundingClientRect().bottom, turn = (next() - 0.5) * 50, aside = (next() - 0.5) * 60;
    if (fallen) el.animate([{ transform: "none", easing: "cubic-bezier(.5, 0, 1, .6)" }, { transform: `translate(${aside * 0.7}px, ${drop}px) rotate(${turn}deg)`, offset: 0.55, easing: "ease-out" }, { transform: `translate(${aside * 0.9}px, ${drop - 22}px) rotate(${turn * 1.3}deg)`, offset: 0.76, easing: "ease-in" }, { transform: `translate(${aside}px, ${drop}px) rotate(${turn * 1.1}deg)` }], { duration: 620 + next() * 260, delay: 120 + next() * 200, fill: "both" });
    else { const from = getComputedStyle(el).transform; el.getAnimations().forEach((a) => a.cancel()); el.animate({ transform: [from, "none"] }, { duration: 420, easing: "cubic-bezier(.3, 1.3, .4, 1)" }); }
  }
}
$("#shake").addEventListener("click", () => shake(true));
once(heap, () => { if (!fallen) shake(false); });

// MARK: What she takes, and gives back

const idle = $("#idle"), memory = $("#memory");
function rest() {
  const minutes = +idle.value, gone = minutes >= 10;
  memory.classList.toggle("free", gone);
  $("output", memory).textContent = minutes === 0 ? "Working: 1.5 GB" : gone ? "Ten idle minutes: the model is out of memory" : `Idle for ${minutes} ${minutes === 1 ? "minute" : "minutes"}: still 1.5 GB, ready to go`;
  if (kite.asleep !== gone && acts.numbers.on) { kite.poke(gone ? -0.2 : 0.3); sound.play(gone ? "off" : "on"); kite.asleep = gone; }
}
idle.addEventListener("input", () => { sound.play("tap"); rest(); });
acts.numbers = { on: false, enter() { this.on = true; rest(); }, leave() { this.on = false; kite.asleep = false; } };
rest();

// MARK: Ask her

const thread = $(".thread"), suggest = $(".suggest"), answers = $$("#faq > div").map((el) => ({ ask: $("dt", el).textContent, say: $("dd", el).innerHTML }));
let turn = 0;
function offer() {
  suggest.replaceChildren(...answers.filter((a) => !a.asked).slice(0, innerWidth < 760 ? 3 : 4).map((a) => {
    const b = make("button", a.ask);
    b.type = "button";
    b.addEventListener("click", () => ask(a));
    return b;
  }));
}
const pause = (ms) => new Promise((done) => setTimeout(done, still() ? 0 : ms));
const down = () => thread.scrollTo({ top: thread.scrollHeight, behavior: still() ? "auto" : "smooth" });
async function ask(a) {
  const mine = ++turn;
  $(".typing", thread)?.remove();
  a.asked = true;
  sound.play("send");
  thread.append(make("p", a.ask, "me"));
  offer();
  // The button that was pressed is gone, so the keyboard goes on from the next one.
  if (document.activeElement === document.body) (suggest.firstChild ?? thread).focus({ preventScroll: true });
  down();
  await pause(420);
  const dots = make("p", "", "typing");
  dots.append(make("i", ""), make("i", ""), make("i", ""));
  if (mine === turn) { thread.append(dots); kite.mode = "thinking"; down(); }
  await pause(700);
  dots.remove();
  const reply = make("p", "", "her");
  reply.innerHTML = a.say;
  thread.append(reply);
  if (mine === turn) { kite.mode = "idle"; kite.poke(0.18); sound.play("receive"); }
  down();
}
thread.append(make("p", "Hi, I’m Kite. Ask me anything.", "her"));
offer();
acts.ask = { leave() { kite.mode = "idle"; } };

// MARK: Your keyboard, on the page

const board = $(".board"), pressed = new Map();
board.style.setProperty("--ratio", keyboard.size[0] / keyboard.size[1]);
const area = (code) => `polygon(${keys[code].map(([u, v]) => `${u * 100}% ${v * 100}%`).join()})`;
function press(code) {
  if (pressed.has(code) || !keys[code]) return;
  const el = make("i", "", "pressed");
  el.style.clipPath = area(code);
  board.append(el);
  pressed.set(code, el);
  sound.play("down");
}
function release(code) {
  if (!pressed.has(code)) return;
  pressed.get(code).remove();
  pressed.delete(code);
  sound.play("up");
}
const everything = () => { for (const code of [...pressed.keys()]) release(code); };
const here = () => document.documentElement.dataset.on === "get";
addEventListener("keydown", (e) => {
  if (!here()) return;
  if (e.key === " " && e.target === document.body) e.preventDefault();   // the space bar goes down, the page doesn't
  if (!e.repeat) press(e.code);
});
addEventListener("keyup", (e) => { if (e.key === "Meta") everything(); else release(e.code); });   // with ⌘ down macOS doesn't say when other keys come up
addEventListener("blur", everything);
$(".board .glow").style.clipPath = area("MetaRight");
const at = (e) => {
  const b = board.getBoundingClientRect(), x = (e.clientX - b.left) / b.width, y = (e.clientY - b.top) / b.height;
  return Object.keys(keys).find((code) => keys[code].every(([u, v], i, q) => { const [s, t] = q[(i + 1) % 4]; return (s - u) * (y - v) - (t - v) * (x - u) >= 0; }));
};
export const talkKey = { down() {}, up() {} };
board.addEventListener("pointerdown", (e) => {
  const code = at(e);
  if (!code || e.button) return;
  board.setPointerCapture(e.pointerId);
  press(code);
  if (code === "MetaRight") talkKey.down();
});
for (const kind of ["pointerup", "pointercancel"]) board.addEventListener(kind, () => { if (pressed.has("MetaRight")) talkKey.up(); everything(); });
