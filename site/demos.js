// The scenes on this page. They are scripted: every word is written here, nothing is listening.
import { reduced } from "./kite.js";
import { sound } from "./sound.js";
import { sky } from "./sky.js";
import { push, lift } from "./press.js";
import { acts, begin, errand, kite, onFilm, scene } from "./story.js";
import * as mac from "./mac.js";
import * as cord from "./cable.js";
import { wake } from "./dock.js";
import { morph, talkKey } from "./later.js";
import * as guide from "./guide.js";

/** The public repository, and the one command for Terminal. */
const source = "https://github.com/devp19/kite-dictation", install = `curl -fsSL ${source}/releases/latest/download/install.sh | sh`;

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const make = (tag, text, name = "") => Object.assign(document.createElement(tag), { textContent: text, className: name });

// MARK: Getting her

for (const a of $$("[data-source]")) Object.assign(a, { href: source, hidden: false });
$(".command code").textContent = install;

/** GitHub counts every download. The disk image and the Terminal command are people getting her; Kite.zip is also her own updates. */
async function tally() {
  const releases = await fetch(`https://api.github.com/repos/${source.split(".com/")[1]}/releases?per_page=100`).then((r) => r.ok ? r.json() : []);
  const count = releases.flatMap((r) => r.assets).filter((a) => a.name === "Kite.dmg" || a.name === "install.sh").reduce((sum, a) => sum + a.download_count, 0);
  if (count) Object.assign($("#tally"), { textContent: `${count.toLocaleString("en")} ${count === 1 ? "download" : "downloads"} so far`, hidden: false });
}
new IntersectionObserver(([seen], watch) => { if (seen.isIntersecting) { watch.disconnect(); tally().catch(() => {}); } }, { rootMargin: "100%" }).observe($("#get"));

const film = $("#film video"), play = $("#play");
film.controls = play.hidden = false;
play.addEventListener("click", () => { film.controls = true; film.play(); film.focus(); });
film.addEventListener("play", () => { play.hidden = true; });
film.addEventListener("ended", () => { play.hidden = false; play.firstChild.textContent = "Play it again"; });

// MARK: One script at a time, and it can be stopped at any moment

class Stopped extends Error {}
let run = 0, busy = false, loud = false;       // loud: a person started this, so it may be heard

async function start(script, byPerson) {
  const mine = ++run;
  tidyAway();
  busy = true;
  loud = byPerson;
  try {
    await script();
  } catch (e) {
    if (!(e instanceof Stopped)) throw e;
  }
  if (mine === run) busy = false;
}
function stop() { run++; busy = false; tidyAway(); }

/** Without motion nothing is acted out, but waiting for a person still takes as long as it takes. */
function wait(ms, always = false) {
  const mine = run;
  return new Promise((done, fail) => setTimeout(() => mine === run ? done() : fail(new Stopped()), reduced.matches && !always ? 0 : ms));
}
const hear = (name) => { if (loud) sound.play(name); };

const pill = $(".pill");
let calm;
/** What her pill says. With `ms`, only for that long. */
function tell(text, ms) {
  clearTimeout(calm);
  if (text) pill.textContent = text;
  pill.classList.toggle("on", text !== "");
  if (ms) calm = setTimeout(() => tell(""), ms);
}
function mood(mode) {
  if (kite.mode !== mode && mode !== "idle") kite.poke(-0.22);
  kite.mode = mode;
  tell({ idle: "", listening: "Listening", thinking: "Tidying up", speaking: "" }[mode]);
}
function say(text) {
  for (const p of $$(".says")) { p.className = text ? "says said" : "says"; p.textContent = text; }
}
const says = () => $(".says", scene.el) ?? $(".screen .says");

let forget = () => {};
function tidyAway() {
  held = false;
  lift(key);
  mood("idle");
  kite.look = null;
  say("");
  forget();
}

/** Adds text a word at a time, spaces and line breaks included. */
async function words(into, text, pace, heard = true) {
  for (const word of text.match(/\s*\S+\s*/g)) {
    into.append(make("span", word));
    if (heard) hear("tap");
    await wait(pace + word.length * 5);
  }
}

// MARK: The key. Hold it and she listens until you let go; a short press plays the whole thing.

const key = $("#key");
let held = false, since = 0;

function down() {
  if (held || !acts[scene.name]?.hold) return;
  since = performance.now();
  acts[scene.name].hold(true);
  held = true;
  push(key, !!scene.slot);                      // on the last scene the drawn keyboard clicks instead
}
function up() {
  if (!held) return;
  held = false;
  lift(key);
  if (performance.now() - since < 250) brief = true;
}
let brief = false;                             // the key was only tapped: play on as if it were still held
const listening = () => held || brief;

key.addEventListener("pointerdown", (e) => { if (e.button) return; key.setPointerCapture(e.pointerId); down(); });
for (const kind of ["pointerup", "pointercancel"]) key.addEventListener(kind, up);
key.addEventListener("contextmenu", (e) => e.preventDefault());
key.addEventListener("keydown", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); if (!e.repeat) down(); } });
key.addEventListener("keyup", (e) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); up(); } });
key.addEventListener("click", (e) => { if (e.detail === 0 && !busy) { down(); up(); } });   // screen readers press without holding

// The real key works too. With another key it is a shortcut, so she leaves; Esc stops everything, as in the app.
addEventListener("keydown", (e) => {
  if (e.code === "MetaRight") { if (!e.repeat) down(); }
  else if (held && e.metaKey || e.key === "Escape" && busy) stop();
});
addEventListener("keyup", (e) => { if (e.code === "MetaRight") up(); });
addEventListener("blur", up);

/**
 * One dictation. `phrases` pair what is said with what she makes of it, so you can let go early. ~Words like these~ are dropped,
 * *names like these* come off the window. `type` puts the result somewhere; without it she types into `into`.
 */
async function dictate({ phrases, into, type, stay = 500 }, byHand) {
  const said = [], whole = !byHand;
  brief = false;
  mood("listening");
  await wait(350, byHand);
  const line = says();
  line.classList.add("said");
  for (const phrase of phrases) {
    if (!whole && !listening() && said.length) break;
    said.push(phrase);
    for (const word of ((said.length > 1 ? " " : "") + phrase[0].replaceAll("~", "")).match(/\s*\S+/g)) {
      line.append(make("span", word));
      await wait(whole || listening() ? 90 + word.length * 7 : 14);   // what was already said still arrives after the key is up
    }
  }
  brief = false;
  while (byHand && held) await wait(40, true);
  await wait(260);
  mood("thinking");
  await wait(440);
  if (type) await type(); else await write(into, said.map((p) => p[1]).join(" ").replace(/,?$/, "").replace(/([^.?])$/, "$1."));
  hear("done");
  crossOut(said.map((p) => p[0]).join(" "));
  mood("idle");
  kite.poke(0.16);
  await wait(stay, true);
  say("");
}

async function write(into, text) {
  for (const part of text.split("*").map((t, i) => [t, i % 2]).filter(([t]) => t)) {
    if (part[1]) await fetchName(into, part[0]); else await words(into, part[0], 26);
  }
}

/** Beside the key: what was said, with the words she left out crossed out. */
const heard = $(".heard"), invitation = heard.textContent;
function crossOut(text) {
  heard.replaceChildren(make("span", "What was said, with the words Kite dropped marked as deleted: ", "aside"), "“",
    ...text.split("~").map((part, i) => i % 2 ? make("s", part) : part), "”");
}

// MARK: 1. Hello

const pokes = ["That tickles", "Careful, I’m mostly water", "Hold my key and talk", "Hello again"], line = $(".hero .says");
let poked = 0;
$("#kite").addEventListener("click", () => {
  if (reduced.matches) tell(pokes[poked++ % pokes.length], 2200);
  kite.poke(0.36);
  sound.play("poke");
  if (!busy && !reduced.matches) tell(pokes[poked++ % pokes.length], 2200);
});
acts.hero = {
  landed() { tell("Hello", 3200); },
  enter() { if (reduced.matches) tell("Hello"); },
  hold(byPerson) {
    start(() => dictate({
      phrases: [["~um~ is this", "Is this"], ["~uh is this~ thing on", "thing on?"]],
      async type() {
        say("");
        line.classList.add("typed", "caret");
        await words(line, "Is this thing on? It is.", 60);
        kite.wave();
      },
      stay: 3400,
    }, true), byPerson);
  },
  leave() { stop(); },
};

// MARK: 2. A sentence in the wind

const wash = $(".line"), flying = $(".flying"), strings = $$(".flying path"), svg = $(".flying svg");
/** [word, when she takes it] or [word, how it ends up]. */
const spoken = [["um", 0.1], ["let’s", 0.24], ["uh", 0.31], ["let’s", "Let’s"], ["meet", "meet"], ["thursday", 0.46], ["no", 0.54], ["wait", 0.6], ["friday", "Friday"], ["at", "at"], ["ten", "10."]];
const neat = 0.72;
const pegs = spoken.map(([text, end]) => {
  const el = make("span", text);
  flying.append(el);
  return { el, text, end, drop: typeof end === "number" ? end : null, x: 0, y: 0, r: 0, s: 1, vx: 0, vy: 0, vs: 0, state: "hang" };
});
const loose = 0.74;                            // said, the words are smaller than written
let rows = 1, high = 0, font = 40, breeze = 0, byKey = null, wideWash = 0, slack = 1;

function hang() {
  const box = wash.getBoundingClientRect(), wide = innerWidth - 2 * Math.max(18, innerWidth * 0.035);
  wideWash = innerWidth;
  font = parseFloat(getComputedStyle(flying).fontSize);
  for (const p of pegs) {
    p.el.textContent = p.text;
    p.w = p.el.offsetWidth * loose;
    if (p.drop !== null) continue;
    p.el.textContent = p.end;
    p.cw = p.el.offsetWidth;
    if (p.state !== "clean") p.el.textContent = p.text;
  }
  /** Rows of about the same length. `x` and `row` name where the result goes. */
  const lay = (list, width, gap, step, x, row) => {
    const fill = (room) => {
      const lines = [[]];
      let w = 0;
      for (const p of list) {
        if (w && w + p[width] > room) { lines.push([]); w = 0; }
        lines.at(-1).push(p);
        w += p[width] + gap;
      }
      return lines;
    };
    let room = wide, lines = fill(room);
    while (lines.length > 1 && room > 160 && fill(room - 8).length === lines.length) lines = fill(room -= 8);
    lines.forEach((l, n) => {
      let at = innerWidth / 2 - l.reduce((sum, p) => sum + p[width] + gap, -gap) / 2;
      for (const p of l) { p[x] = at + p[width] / 2; p[row] = n; at += p[width] + gap; }
    });
    return { count: lines.length, top: box.height * (innerWidth < 760 ? 0.66 : 0.56) - (lines.length - 1) * step / 2, step };
  };
  hang.messy = lay(pegs, "w", font * loose * 0.42, font * loose * 1.9, "hx", "hrow");
  hang.clean = lay(pegs.filter((p) => p.drop === null), "cw", font * 0.25, font * 1.5, "cx", "crow");
  rows = hang.messy.count;
  high = box.height;
  svg.setAttribute("viewBox", `0 0 ${innerWidth} ${Math.max(high, 1)}`);
}
/** The height of a line at `x`: it sags, and the wind runs along it. */
const sag = (x, row) => {
  const u = x / wideWash, swing = Math.min(font * 0.22, 16);
  return slack * ((1 - (2 * u - 1) ** 2) * font * 0.4 + swing * Math.sin(u * 7 - breeze * 1.7 + row * 1.9) + swing * 0.4 * Math.sin(u * 17 - breeze * 2.9 + row));
};

let told = spoken.length, taken = 0;
acts.loose = {
  enter() { hang(); told = spoken.length; byKey = null; },
  leave() { stop(); byKey = null; told = spoken.length; },
  /** Also runs while the section is only coming into view; `on` says whether Kite is here. */
  frame(progress, dt, on = true) {
    if (reduced.matches) return;
    if (wideWash !== innerWidth) hang();
    breeze += dt;
    const box = wash.getBoundingClientRect(), p = byKey ?? Math.min(Math.max((progress - 0.1) / 0.66, 0), 1), clean = p >= neat;
    slack += ((clean ? 0 : 1) - slack) * (1 - Math.exp(-dt / 0.09));

    // She goes from one stray word to the next.
    const next = pegs.find((w) => w.drop !== null && p < w.drop), size = Math.min(font * 2, 190);
    const row = (w) => hang.messy.top + w.hrow * hang.messy.step;
    if (!on) { /* she is somewhere else */ } else if (p > 0.005 && !clean && next) errand.to = { x: next.hx, y: box.top + row(next) - size * 0.36, size };
    else if (p > 0.005 && !clean) errand.to = { x: innerWidth / 2, y: box.top + hang.messy.top - size * 0.7, size };
    else errand.to = null;
    if (on) kite.look = !clean && next && p > 0.005 ? { x: next.hx, y: box.top + row(next) + 60 } : null;

    const from = key.getBoundingClientRect(), gone = pegs.filter((w) => w.state === "gone").length;
    pegs.forEach((w, i) => {
      const was = w.state;
      w.state = i >= told ? "unsaid" : w.drop !== null && p >= w.drop ? "gone" : clean && w.drop === null ? "clean" : "hang";
      let x, y, r = 0, s = loose;
      if (w.state === "hang") {
        x = w.hx; y = row(w) + sag(x, w.hrow);
        r = (sag(x + 30, w.hrow) - sag(x - 30, w.hrow)) / 60 * 45 + slack * 5 * Math.sin(breeze * 2.3 - x * 0.012);
      } else if (w.state === "gone") { x = kite.at.x; y = kite.at.y - box.top - font * 0.3; s = 0; }
      else if (w.state === "unsaid") { x = from.left + from.width / 2; y = from.top - box.top; s = 0; }
      else { x = w.cx; y = hang.clean.top + w.crow * hang.clean.step - font * 1.26; s = 1; }   // tidy, they stand on the line
      if (was !== w.state) {
        if (w.drop === null) w.el.textContent = w.state === "clean" ? w.end : w.text;
        if (w.state === "gone") { hear("catch"); kite.poke(0.2); kite.mode = "speaking"; taken = 0.2; }
        if (was === "unsaid") Object.assign(w, { x: from.left + from.width / 2, y: from.top - box.top, s: 0.2 }), hear("tap");
        w.el.classList.toggle("tidy", w.state === "clean");
      }
      const pull = w.state === "gone" ? 210 : 120, drag = w.state === "gone" ? 24 : 15;
      if (!w.placed) Object.assign(w, { x, y, s, placed: true });
      for (let n = 0; n < 2; n++) {
        const h = dt / 2;
        w.vx += ((x - w.x) * pull - w.vx * drag) * h; w.x += w.vx * h;
        w.vy += ((y - w.y) * pull - w.vy * drag) * h; w.y += w.vy * h;
        w.vs += ((s - w.s) * 190 - w.vs * 20) * h; w.s += w.vs * h;
      }
      w.r += (r - w.r) * (1 - Math.exp(-dt / 0.08));
      w.el.style.transform = `translate3d(${w.x}px, ${w.y}px, 0) translateX(-50%) rotate(${w.r}deg) scale(${Math.max(w.s, 0)})`;
      w.el.style.opacity = Math.min(Math.max(w.s * 2.2 - 0.2, 0), 1);
    });
    if (taken > 0 && (taken -= dt) <= 0) kite.mode = busy && listening() ? "listening" : "idle";

    const lines = clean ? hang.clean : hang.messy;
    strings.forEach((path, row) => {
      const tight = row < rows && (!clean || row < hang.clean.count);
      path.style.opacity = tight ? 1 : 0;
      if (row >= rows) return;
      path.base = path.base === undefined ? hang.messy.top + row * hang.messy.step : path.base + ((tight ? lines.top + row * lines.step : path.base) - path.base) * (1 - Math.exp(-dt / 0.07));
      let d = "";
      for (let n = 0; n <= 32; n++) { const x = -20 + (innerWidth + 40) * n / 32; d += `${n ? "L" : "M"}${x.toFixed(1)} ${(path.base + sag(x, row)).toFixed(1)}`; }
      path.setAttribute("d", d);
    });
  },
  hold(byPerson) {
    start(async () => {
      if (reduced.matches) { mood("listening"); brief = false; while (held) await wait(40, true); mood("idle"); tell("Let’s meet Friday at 10.", 3000); hear("done"); return; }
      brief = false;
      byKey = 0;
      told = 0;
      mood("listening");
      await wait(260);
      while (told < spoken.length) { told++; await wait(listening() ? 170 : 45); }
      brief = false;
      while (held) await wait(40, true);
      await wait(520);
      mood("idle");
      const begun = performance.now();
      while (byKey < 0.7) { await wait(16); byKey = Math.min((performance.now() - begun) / 3000, 0.7); }
      byKey = 1;
      await wait(180);
      hear("done");
      kite.poke(0.2);
    }, byPerson);
  },
};

// MARK: 3. The Mac

const stage = $(".stage"), story = $(".mac-story"), screen = $(".screen"), clock = $("time", screen), dock = $$("[data-app]"), shows = $$("[data-window]", screen);
for (const div of $$(".chapter > div")) { div.className = "words"; div.dataset.words = div.parentElement.dataset.scene; stage.append(div); }
const bounce = wake($(".dock"));
function show(name, app, time, launched) {
  $(".menubar b").textContent = app;
  clock.textContent = time;
  for (const w of shows) w.hidden = w.dataset.window !== name;
  for (const b of dock) b.setAttribute("aria-pressed", b.dataset.app === name);
  if (launched) bounce(name);
}
const field = (name) => $(`[data-window=${name}] .typed`);
/** A scene plays by itself once you stay for a moment, and stays finished until you leave. */
function settle(script) {
  const mine = ++run;
  setTimeout(() => { if (mine === run) start(script, false); }, reduced.matches ? 0 : 420);
}
function blank() {
  heard.textContent = invitation;
  screen.classList.remove("seen");
  for (const each of $$(".typed", screen)) { each.replaceChildren(); each.classList.add("caret"); }
}

/** The lid opens over the first stretch, the camera goes in for the names and comes out again at night. */
const smooth = (a, b, v) => { const t = Math.min(Math.max((v - a) / (b - a), 0), 1); return t * t * (3 - 2 * t); };
const openAt = 0.24;                           // of the first chapter
let lidUp = false;
onFilm((y, view, dt) => {
  const tall = story.offsetHeight;
  if (y < -view * 2 || y > tall) return cord.frame(dt, 0);
  mac.fetchFrames();
  const [one, two, three] = $$(".chapter").map((c) => c.offsetTop), first = two - one;
  const lid = reduced.matches ? 1 : smooth(-view * 0.35, first * openAt - view * 0.1, y);
  mac.open(lid);
  if (lidUp !== lid > 0.97) { lidUp = !lidUp; if (Math.abs(y) < first) sound.play("lid"); }
  const inside = smooth(two - view * 0.5, two + view * 0.15, y) * (1 - smooth(three - view * 0.75, three - view * 0.1, y)), side = smooth(three - view * 0.6, three, y);
  mac.camera(inside, side, 0);
  stage.style.setProperty("--in", innerWidth < 960 ? 0 : inside);   // on a phone the camera stays outside
  cord.frame(dt, side * (1 - smooth(tall - view, tall - view * 0.7, y)));   // it leaves with the Mac
});

const speeches = {
  mail: ["Mail", "8:40", [
    ["~um~ hey priya", "Hey Priya,"],
    ["saturday at eleven works for me", "Saturday at 11 works for me,"],
    ["and ~uh i’ll~ i’ll bring the cake", "and I’ll bring the cake."]]],
  chat: ["Messages", "12:15", [
    ["so basically ~the~ the lift is stuck again", "So basically, the lift is stuck again,"],
    ["so ~um~ take the stairs", "so take the stairs,"],
    ["and ~and~ somebody please tell the framer", "and somebody please tell the framer."]]],
  code: ["Xcode", "16:50", [
    ["~um~ ask three times", "Ask three times,"],
    ["then wait ~uh~ a bit longer after each one", "then wait a bit longer after each one,"],
    ["~and then~ and then give up", "and then give up."]]],
  notes: ["Notes", "18:05", [
    ["~uh~ buy netting for the lettuce", "Buy netting for the lettuce"],
    ["on ~thursday no wait~ friday", "on Friday"],
    ["and ask next door about the beans", "and ask next door about the beans."]]],
};
const apps = Object.keys(speeches);
let app = "mail", step = -1;
const talk = (byHand) => () => dictate({ phrases: speeches[app][2], into: field(app) }, byHand);
function open(name) { app = name; show(name, speeches[name][0], speeches[name][1], true); }

acts.anywhere = {
  enter() { forget = blank; step = -2; },
  frame(progress) {
    if (progress < openAt && !reduced.matches) {   // she rides up on the lid
      const at = mac.edge(), size = Math.min(innerWidth * 0.3, 150);
      errand.to = { x: at.x, y: at.y - size * 0.3, size };
      if (step !== -1) { stop(); show("", "Finder", "8:39"); step = -1; }
      return;
    }
    errand.to = null;
    const now = Math.min(Math.floor(Math.max(progress - openAt, 0) / (1 - openAt) * apps.length), apps.length - 1);
    if (now === step) return;
    step = now;
    stop();
    open(apps[now]);
    settle(talk(false));
  },
  hold(byPerson) { start(talk(true), byPerson); },
  leave() { stop(); forget = () => {}; },
};
for (const each of dock) each.addEventListener("click", () => {
  sound.play("tap");
  if (scene.name !== "anywhere" || !speeches[each.dataset.app]) return void $(each.dataset.app === "names" ? "#names" : "#anywhere").scrollIntoView();
  stop();
  open(each.dataset.app);
  start(talk(false), true);
});

const look = $("#look"), checked = (el) => el.getAttribute("aria-checked") === "true";
const flip = (el) => { el.setAttribute("aria-checked", !checked(el)); sound.play(checked(el) ? "on" : "off"); };
const askRen = (byHand) => async () => {
  const sees = checked(look);
  if (sees) {
    const names = $("[data-window=names] .talkers").getBoundingClientRect();
    kite.look = { x: names.left + 90, y: names.top + names.height / 2 };
    await wait(200);
    screen.classList.add("seen");
  }
  await dictate({ phrases: sees
    ? [["ask ren bought about", "Ask *Wren Bot* about"], ["the plum base thing", "the *Plumbase* thing."]]
    : [["ask ren bought about", "Ask Ren bought about"], ["the plum base thing", "the plum base thing."]], into: field("names") }, byHand);
};
/** A name leaves its place in the window and flies into the text. */
async function fetchName(into, name) {
  const source = $$("[data-window=names] .talkers mark").find((m) => m.textContent === name), mark = make("mark", name);
  into.append(mark);
  if (reduced.matches) return;
  const a = source.getBoundingClientRect(), b = mark.getBoundingClientRect();
  mark.animate({ translate: [`${a.left - b.left}px ${a.top - b.top}px`, `${(a.left - b.left) * 0.4}px ${(a.top - b.top) * 0.6 - 26}px`, "0 0"] }, { duration: 420, easing: "cubic-bezier(.4, 0, .2, 1)" });
  await wait(420);
  hear("tap");
}
acts.names = {
  enter() { forget = blank; stop(); show("names", "Slack", "19:20"); settle(askRen(false)); },
  hold(byPerson) { start(askRen(true), byPerson); },
  leave() { stop(); forget = () => {}; },
};
look.addEventListener("click", () => { flip(look); if (scene.name === "names") start(askRen(false), true); });

const offline = (byHand) => () => dictate({ phrases: [["~um~ no signal out here", "No signal out here,"], ["~but~ but i can still write this down", "but I can still write this down."]], into: field("train") }, byHand);
let chosen = false;                            // somebody pulled the plug, so scrolling leaves it alone
cord.cable.changed = (on, byHand) => {
  sky.hush = !on;
  document.documentElement.classList.toggle("night", !on);
  screen.classList.toggle("offline", !on);
  if (byHand) chosen = true;
  if (scene.name !== "private") return;
  if (on) stop(); else { kite.poke(0.3); if (byHand) start(offline(false), true); else settle(offline(false)); }
};
acts.private = {
  enter() { forget = blank; stop(); chosen = false; show("train", "Notes", "22:10"); },
  frame(progress) { if (!chosen && cord.cable.in !== progress <= 0.6) cord.plugIn(progress <= 0.6); },
  hold(byPerson) { start(offline(true), byPerson); },
  leave() { stop(); cord.plugIn(true); forget = () => {}; },
};

// MARK: 4. Text that changes its mind

const letter = $(".letter"), choices = $$("[data-ask]"), blunt = letter.textContent;
const asks = {
  friendlier: ["make this sound friendlier", "Hey there! Let’s tidy up the kitchen together. If someone used the oven, they should clean it, pick up some flour, and put the tins back before Friday. Thanks!"],
  shorter: ["make it shorter", "The kitchen is a mess. Clean the oven, buy flour, and return tins before Friday."],
  list: ["turn this into a list", "- The kitchen is a mess again.\n- Whoever used the oven needs to clean it.\n- Buy more flour.\n- Put the tins back before Friday."],
};
let changed = false;
const original = () => { if (changed) morph(letter, blunt); changed = false; };
const change = (byHand) => async () => {
  const [ask, answer] = asks[choices.find((b) => b.getAttribute("aria-pressed") === "true").dataset.ask];
  if (changed) { original(); await wait(800); }
  letter.classList.add("selected");
  await wait(byHand ? 0 : 350);
  await dictate({ phrases: [[ask, ""]], async type() { letter.classList.remove("selected"); morph(letter, answer); changed = true; hear("catch"); await wait(700); } }, byHand);
};
acts.rewrite = {
  enter() { forget = () => letter.classList.remove("selected"); stop(); settle(change(false)); },
  hold(byPerson) { start(change(true), byPerson); },
  leave() { stop(); forget = () => {}; },
};
morph(letter, blunt);
for (const b of choices) b.addEventListener("click", () => {
  for (const each of choices) each.setAttribute("aria-pressed", each === b);
  if (scene.name === "rewrite") start(change(false), true);
});

// MARK: 5. The comparison

const rivals = $$("[data-rival]");
for (const b of rivals) b.addEventListener("click", () => {
  $("table").dataset.show = b.dataset.rival;
  for (const each of rivals) each.setAttribute("aria-pressed", each === b);
});

// MARK: 6. The last key

const yours = $("#get .says");
acts.get = {
  enter() { kite.wave(); },
  hold(byPerson) {
    start(() => dictate({ phrases: [["~um~ okay", "Okay,"], ["your turn", "your turn."]], async type() { say(""); yours.classList.add("typed", "caret"); await words(yours, "Okay, your turn.", 60); kite.wave(); }, stay: 3000 }, true), byPerson);
  },
  leave() { stop(); tell(""); },
};
Object.assign(talkKey, { down, up });
$("#soon").addEventListener("click", () => { sound.play("done"); guide.start(); });
$("#steps").addEventListener("click", guide.start);
for (const [button, label] of [[$("#copy"), $("#copy .cap span")], [$("#line"), $("#line span")]]) button.addEventListener("click", async () => {
  try {
    // The steps may be in a window of their own, and only the window in front may copy.
    await button.ownerDocument.defaultView.navigator.clipboard.writeText(install);
    label.textContent = "Copied. Paste it in Terminal";
    sound.play("done");
    kite.poke(0.3);
    tell("See you on your Mac", 3000);
  } catch {
    if (button.id === "copy") getSelection().selectAllChildren($(".command code"));
    label.textContent = button.id === "copy" ? "Selected. Press ⌘C" : "Couldn’t copy. It’s on the page";
  }
  setTimeout(() => { label.textContent = "Copy the command"; }, 3000);
});
acts.end = { enter() { kite.asleep = true; }, leave() { kite.asleep = false; } };

// MARK: Sound

const speaker = $("#sound");
speaker.setAttribute("aria-pressed", sound.on);
speaker.addEventListener("click", () => {
  sound.on = !sound.on;
  speaker.setAttribute("aria-pressed", sound.on);
  sound.play("on");
});

blank();
begin();
