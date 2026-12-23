// The film. Every frame depends on the time alone: GSAP moves the things, draw() paints Kite and the cable from where they are.
const $ = (s) => document.querySelector(s), $$ = (s) => [...document.querySelectorAll(s)];
const beat = 0.413778, bar = (n, b = 0) => 0.1054 + (n * 4 + b) * beat;   // the music's own grid

/* Kite, from site/kite.js */
const oven = document.createElement("canvas");
oven.width = oven.height = 640;
const gl = oven.getContext("webgl2", { alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true });
const program = gl.createProgram();
for (const [kind, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
  const shader = gl.createShader(kind);
  gl.shaderSource(shader, source); gl.compileShader(shader); gl.attachShader(program, shader);
}
gl.linkProgram(program); gl.useProgram(program); gl.bindVertexArray(gl.createVertexArray());
const inputs = ["time", "level", "thinking", "speaking", "squish", "body", "open", "pixel", "wave", "perk"];
const at = Object.fromEntries([...inputs, "gaze"].map((n) => [n, gl.getUniformLocation(program, "k_" + n)]));
function paint(canvas, look) {
  const side = canvas.width, pen = canvas.getContext("2d");
  gl.viewport(0, 640 - side, side, side);
  const all = { level: 0, thinking: 0, speaking: 0, squish: 0, body: 1, open: 1, wave: 0, perk: 0, gaze: [0, 0], ...look, pixel: 2 / side };
  for (const n of inputs) gl.uniform1f(at[n], all[n]);
  gl.uniform2fv(at.gaze, all.gaze);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
  pen.clearRect(0, 0, side, side);
  pen.drawImage(oven, 0, 0, side, side, 0, 0, side, side);
}
function cloud(parent, size, time, css) {        // the same stuff without a face
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  canvas.style.cssText = css;
  parent.append(canvas);
  paint(canvas, { time, squish: 0.12 + time * 0.02, body: 0.55 });
  return canvas;
}

/* What the timeline moves and draw() reads */
const k = { x: 1500, y: 300, size: 470, turn: 0, squish: 0, gx: -0.7, gy: -0.5, wave: 0, loud: 1, perk: 0.9, happy: 0 };
const rope = { x: 278, y: 715, sag: 150, turn: 0 };

const far = [[1700, -110, 340, 5, 0.6, 2.9], [1560, 790, 560, 5, 0.8, 4.1], [-140, 800, 520, 3, 0.7, 5.6]]
  .map(([x, y, size, speed, opacity, time]) => ({ x, speed, size, el: Object.assign(cloud($("#far"), 256, time, `position:absolute;left:0;top:${y}px;width:${size}px;height:${size}px;opacity:${opacity}`), { className: "far" }) }));
{ // a bank of clouds wide enough to change the scenery behind it: puffs all along both edges, and some in the middle
  const pen = $("#bank").getContext("2d"), shapes = [1.2, 3.4, 5.1, 0.4].map((time) => cloud(document.createElement("i"), 640, time, "")), fill = pen.createLinearGradient(0, 0, 0, 1080);
  fill.addColorStop(0, "#f3f9ff"); fill.addColorStop(1, "#cfe0fb"); pen.fillStyle = fill; pen.fillRect(560, 0, 2400, 1080);
  let seed = 5;
  const next = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let y = -80, i = 0; y < 1260; y += 74, i++) for (const x of [560, 2960, 900 + next() * 1700]) { const size = 700 + next() * 620; pen.drawImage(shapes[Math.floor(next() * 4)], x - size / 2 + (next() - 0.5) * 340, y - size * 0.62, size, size); }
}

{ // stars
  const pen = $("#stars").getContext("2d");
  let seed = 11;
  const next = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let i = 0; i < 120; i++) { pen.globalAlpha = 0.25 + next() * 0.6; pen.fillStyle = "#fff"; pen.beginPath(); pen.arc(next() * 1920, next() ** 1.4 * 900, 0.9 + next() * 1.6, 0, 7); pen.fill(); }
}

function score() {
  const tl = gsap.timeline({ paused: true });
  const to = (what, vars, when) => tl.to(what, vars, when), from = (what, a, b, when) => tl.fromTo(what, a, { ...b, immediateRender: false }, when);
  const show = (what, when, vars = {}) => tl.fromTo(what, { opacity: 0, y: 46, scale: 0.94, ...vars }, { opacity: 1, y: 0, x: 0, scale: 1, duration: 0.42, ease: "back.out(1.7)" }, when);
  /** Flies in an arc and arrives at `when`, leaning into it. */
  const fly = (when, x, y, size, long = 0.6, lean = 0) => {
    to(k, { x, duration: long, ease: "power2.inOut" }, when - long); to(k, { y, duration: long, ease: "power3.inOut" }, when - long); to(k, { size, duration: long, ease: "power2.inOut" }, when - long);
    if (lean) { to(k, { turn: lean, duration: long * 0.5, ease: "sine.out" }, when - long); to(k, { turn: 0, duration: long * 0.6, ease: "back.out(2)" }, when - long * 0.35); }
  };
  const splat = (when, force = 0.42, long = 0.95) => { to(k, { squish: force, duration: 0.05, ease: "none" }, when - 0.02); to(k, { squish: 0, duration: long, ease: "elastic.out(1.1, 0.3)" }, when + 0.03); };
  const look = (when, gx, gy) => to(k, { gx, gy, duration: 0.22, ease: "power2.out" }, when);

  /* Skies change behind the bank of clouds */
  const cuts = [[bar(6), "#morning"], [bar(11), "#dusk"], [bar(15), "#night"], [bar(18), "#dawn"]];
  tl.set("#noon", { opacity: 1 }, 0);
  tl.set("#bank", { x: 1960 }, 0);
  for (const [when, sky] of cuts) {
    tl.set(sky, { opacity: 1 }, when); tl.set("#far", { opacity: sky === "#night" ? 0.3 : 1 }, when);
    from("#bank", { x: 1960 }, { x: -3560, duration: 0.92, ease: "none" }, when - 0.46);
  }

  /* 1. The sentence */
  const spoken = $$("#messy > *"), kept = $$("#messy > span"), wrong = $$("#messy > s"), target = $$("#clean > span");
  const home = kept.map((el) => el.getBoundingClientRect()), goal = target.map((el) => el.getBoundingClientRect());
  [0.2, 0.62, 0.95, 1.5, 1.85, 2.55, 2.85, 3.0].forEach((when, i) => {
    to(spoken[i], { y: -16, scale: 1.05, duration: 0.12, ease: "power2.out" }, when);
    to(spoken[i], { y: 0, scale: 1, duration: 0.3, ease: "back.out(2)" }, when + 0.12);
    if (spoken[i].tagName === "S") to(spoken[i], { color: "#d8402a", duration: 0.2 }, when + 0.05);
  });
  look(0.95, -0.9, -0.55); look(1.9, -0.5, -0.8);
  to(k, { loud: 0, perk: 0, duration: 0.2 }, 3.0);
  to(k, { x: 1600, y: 190, turn: 9, squish: 0.2, duration: 0.3, ease: "power2.out" }, 2.86);
  // Three dives, one for every slip. Each word leaves the way she pushed it.
  const middle = (el) => { const b = el.getBoundingClientRect(); return [b.left + b.width / 2, b.top + b.height / 2]; };
  [[bar(2), 0, -1, -640, -26], [bar(2, 2), 1, 1, 900, 24], [bar(3), 2, 1, 1000, 18]].forEach(([hit, i, way, push, spin]) => {
    const [x, y] = middle(wrong[i]), wide = wrong[i].offsetWidth;
    const start = hit - 0.24;
    to(k, { x: x - way * wide * 0.3, y: y - 20, size: 400, turn: way * 16, gx: way * 0.9, gy: -0.1, squish: -0.2, duration: 0.24, ease: "power2.in" }, start);
    splat(hit, 0.36, 0.5);
    to(k, { x: x + (i ? way * 120 : 190), y: y - 230, turn: -way * 6, duration: hit === bar(3) ? 0.42 : 0.3, ease: "power2.out" }, hit + 0.03);
    to(wrong[i], { x: push, rotation: spin * 3, duration: 0.95, ease: "power1.out" }, hit);
    to(wrong[i], { y: -150, duration: 0.24, ease: "power2.out" }, hit);
    to(wrong[i], { y: 1100, duration: 0.7, ease: "power2.in" }, hit + 0.24);
  });
  kept.forEach((el, i) => {
    const when = 5.62 + (4 - i) * 0.05, size = goal[i].height / home[i].height;
    to(el, { x: goal[i].left + goal[i].width / 2 - home[i].left - home[i].width / 2, y: goal[i].top + goal[i].height / 2 - home[i].top - home[i].height / 2, scale: size, duration: 0.74, ease: "power3.inOut" }, when);
  });
  tl.set("#clean", { opacity: 1 }, 6.6); tl.set(kept, { opacity: 0 }, 6.6);           // the real line, with its capital and its full stop
  fly(6.3, 960, 150, 430, 0.62, 10); look(6.0, 0, -0.7);
  to(k, { y: 384, squish: -0.2, duration: 0.3, ease: "power2.in" }, bar(4) - 0.3); splat(bar(4), 0.5, 1.2);
  to("#clean", { y: 22, scaleY: 0.93, duration: 0.07, ease: "none" }, bar(4)); to("#clean", { y: 0, scaleY: 1, duration: 0.8, ease: "elastic.out(1, 0.35)" }, bar(4) + 0.07);
  show("#promise", bar(4, 2)); look(bar(4, 2), 0, -0.2); look(bar(5, 1), 0, -0.9); look(bar(5, 3), -0.6, -0.1);

  /* 2. One key */
  const cap = "#key .cap", steps = $$(".step"), press = (what, down, when) => to(what, { y: down, duration: down ? 0.07 : 0.4, ease: down ? "power2.out" : "back.out(2.6)" }, when);
  tl.set(steps, { opacity: 0 }, 0);
  [[bar(6), bar(7)], [bar(7), bar(9)], [bar(9), 40]].forEach(([a, b], i) => {
    if (i) from(steps[i], { opacity: 0, y: 60, scale: 0.92 }, { opacity: 1, y: 0, scale: 1, duration: 0.36, ease: "back.out(1.9)" }, a); else tl.set(steps[i], { opacity: 1 }, a);
    if (i < 2) tl.set(steps[i], { opacity: 0 }, b);
  });
  to(k, { x: -420, y: 420, duration: 0.44, ease: "power1.in" }, bar(6) - 0.44);          // she leads the clouds out ...
  tl.set(k, { x: 2250, y: 260, size: 330, turn: -10, gx: -0.8, gy: -0.3 }, bar(6) + 0.02); // ... and is back before them
  fly(bar(6, 1.6), 1300, 150, 330, 0.62, -8); splat(bar(6, 1.6), 0.24);
  look(bar(6, 1.8), -0.9, -0.6);
  const base = (deep, when) => to("#key .foot", { clipPath: `inset(${deep}px 0px 0px 0px round 68px)`, duration: deep ? 0.07 : 0.4, ease: deep ? "power2.out" : "back.out(2.6)" }, when);
  tl.set("#key .foot", { clipPath: "inset(0px 0px 0px 0px round 68px)" }, 0); base(44, bar(6, 2)); base(0, bar(9));
  press(cap, 48, bar(6, 2)); to(k, { perk: 1, duration: 0.2, ease: "back.out(2)" }, bar(6, 2)); look(bar(6, 3), -0.2, -0.4);
  to("#heard-mail", { opacity: 1, scale: 1, duration: 0.3, ease: "back.out(1.8)" }, bar(7) - 0.12);
  tl.set("#heard-mail", { opacity: 0, scale: 0.7 }, 0);
  const say = (box, start, gap) => $$(`${box} span`).forEach((el, i) => { tl.set(el, { display: "none" }, 0); tl.set(el, { display: "inline-block" }, start + i * gap); });
  say("#heard-mail", bar(7), 0.36);
  to(k, { loud: 1, duration: 0.1 }, bar(7)); to(k, { loud: 0, perk: 0, duration: 0.16 }, bar(9));
  press(cap, 0, bar(9));
  to("#heard-mail", { opacity: 0, scale: 0.8, y: 120, duration: 0.2, ease: "power2.in" }, bar(9, 0.4));
  look(bar(9, 0.4), 0, -1); splat(bar(9, 1), 0.2);
  tl.set("#mail .typed", { opacity: 0 }, 0); tl.set("#mail .typed", { opacity: 1 }, bar(9, 1));
  from("#mail .typed span", { backgroundColor: "#b3d7ff" }, { backgroundColor: "#b3d7ff00", duration: 0.7, ease: "power1.in" }, bar(9, 1));

  /* 3. Names */
  tl.set("#heard-names", { opacity: 0, scale: 0.7 }, 0);
  fly(bar(11) + 0.02, -420, 420, 330, 0.44);
  tl.set(k, { x: 2250, y: 500, size: 400, gx: 0.6, gy: -0.1 }, bar(11) + 0.04);
  fly(bar(11, 1.8), 320, 560, 420, 0.7, -9); splat(bar(11, 1.8), 0.2); look(bar(11, 1.8), 0.9, 0);
  to(k, { loud: 0.8, perk: 0.8, duration: 0.15 }, bar(11, 2)); to(k, { loud: 0, perk: 0, duration: 0.15 }, bar(13) - 0.05);
  to("#heard-names", { opacity: 1, scale: 1, duration: 0.3, ease: "back.out(1.8)" }, bar(11, 1.8));
  say("#heard-names", bar(11, 2), 0.2);
  const marks = $$("#slack .talkers mark"), gaps = $$("#slack .entry mark"), copies = $$(".name");
  marks.forEach((mark, i) => {
    const a = mark.getBoundingClientRect(), b = gaps[i].getBoundingClientRect(), when = bar(13, i), small = a.height / copies[i].offsetHeight;
    const start = { x: a.left - 3, y: a.top, scale: small };
    tl.set(copies[i], { opacity: 0, ...start }, 0);
    tl.set(copies[i], { opacity: 1 }, when);
    to(copies[i], { y: a.top - 18, scale: small * 1.25, duration: 0.2, ease: "back.out(2)" }, when);
    to(copies[i], { x: b.left - 6, duration: 0.62, ease: "power2.inOut" }, when + 0.3);
    to(copies[i], { y: b.top + (b.height - copies[i].offsetHeight) / 2, scale: 1, duration: 0.62, ease: "power3.in" }, when + 0.3);
    to(copies[i], { backgroundColor: "#dbe8ff00", boxShadow: "0 0 0 3px #3979f600, 0 14px 30px #1b3a7800", duration: 0.5 }, bar(14, 1.6));
  });
  look(bar(13), 0.9, 0.2); look(bar(13, 2), 0.9, -0.3);
  to("#heard-names", { opacity: 0, scale: 0.8, x: 200, duration: 0.22, ease: "power2.in" }, bar(13, 0.6));
  tl.set("#slack .entry .plain", { opacity: 1 }, bar(13, 1.2));
  to(k, { y: 505, duration: 0.2, ease: "power2.out" }, bar(14)); to(k, { y: 560, duration: 0.2, ease: "power2.in" }, bar(14) + 0.2); splat(bar(14) + 0.4, 0.3); look(bar(14), 0.4, 0);

  /* 4. The wall */
  tl.set("#offline", { opacity: 0 }, 0);
  fly(bar(15) + 0.02, -420, 500, 330, 0.44);
  tl.set(k, { x: 2250, y: 760, size: 330, gx: -0.9, gy: -0.2, turn: -8 }, bar(15) + 0.04);
  fly(bar(15, 2), 500, 690, 330, 0.7, -8);
  for (let i = 0; i < 2; i++) { to(k, { x: 545, squish: -0.16, turn: 8, duration: 0.18, ease: "power2.out" }, bar(15, 2.2 + i * 0.75)); to(rope, { x: 296, duration: 0.16 }, bar(15, 2.2 + i * 0.75)); to(k, { x: 500, squish: 0.06, turn: 2, duration: 0.12 }, bar(15, 2.65 + i * 0.75)); to(rope, { x: 278, duration: 0.1 }, bar(15, 2.65 + i * 0.75)); }
  to(k, { x: 660, y: 600, turn: 14, squish: -0.25, duration: 0.26, ease: "power3.out" }, bar(16)); splat(bar(16) + 0.28, 0.32);
  to(rope, { x: 520, y: 700, sag: 90, turn: 24, duration: 0.24, ease: "power3.out" }, bar(16));
  to(rope, { x: 470, y: 1000, sag: 40, duration: 0.42, ease: "bounce.out" }, bar(16) + 0.3); to(rope, { turn: -14, duration: 0.42, ease: "bounce.out" }, bar(16) + 0.3);
  tl.set("#lamp", { opacity: 0 }, bar(16)); tl.set("#dead", { opacity: 1 }, bar(16)); tl.set("#still .wifi .cut", { opacity: 1 }, bar(16) + 0.1); tl.set("#still .wifi path:first-child", { opacity: 0.4 }, bar(16) + 0.1);
  show("#offline", bar(16, 1)); look(bar(16, 1), -0.8, 0.5);
  fly(bar(16, 3.2), 1285, 148, 270, 0.62, 9); splat(bar(16, 3.2), 0.36); look(bar(16, 3.2), 0, -1);
  to(k, { loud: 0.8, perk: 0.8, duration: 0.1 }, bar(16, 3.3)); to(k, { loud: 0, perk: 0, duration: 0.15 }, bar(17));
  $$("#still .typed span").forEach((el, i) => { tl.set(el, { opacity: 0 }, 0); tl.set(el, { opacity: 1 }, bar(17) + i * 0.09); });
  look(bar(17, 2), 0, 0); splat(bar(17, 2), 0.24);

  /* 5. The end */
  const letters = $$("#mark span");
  fly(bar(18) + 0.02, -420, 420, 330, 0.44);
  tl.set(k, { x: 960, y: -330, size: 470, gx: 0, gy: -0.9, turn: 0 }, bar(18) + 0.1);
  to(k, { y: 250, squish: -0.24, duration: 0.42, ease: "power2.in" }, bar(18, 2) - 0.42); splat(bar(18, 2), 0.55, 1.4);
  letters.forEach((el, i) => { const near = 1 - Math.abs(i - 1.5) * 0.25; to(el, { scaleY: 1 - 0.2 * near, scaleX: 1 + 0.07 * near, duration: 0.06, ease: "none" }, bar(18, 2)); to(el, { scaleY: 1, scaleX: 1, duration: 1, ease: "elastic.out(1.1, 0.32)" }, bar(18, 2) + 0.06); });
  look(bar(18, 3), 0, 0);
  show("#line", bar(19)); show("#free", bar(19, 2), { y: 30 });
  show("#link", bar(20), { y: 90, scale: 0.9 }); look(bar(20), 0, -0.9); look(bar(20, 2.5), 0, 0.05);
  to(k, { wave: 1, duration: 0.22, ease: "sine.inOut" }, bar(21)); to(k, { wave: 0, duration: 0.25, ease: "sine.inOut" }, bar(21, 3.4));
  tl.set({}, {}, 38.2);
  return tl;
}

const blinks = [2.3, 7.3, 9.1, 11.2, 13.6, 16.6, 19.9, 23.8, 27.3, 29.3, 32.4, 34.2, 37.1];
function draw(t) {
  // She talks along: syllables, with breaths between them.
  const talk = (Math.sin(t * 17) * 0.5 + 0.5) * (Math.sin(t * 2.3) > -0.7 ? 1 : 0.1);
  const lid = Math.min(1, ...blinks.map((b) => Math.abs(t - b) / 0.08));
  paint($("#kite"), { time: t + 1.3, level: 0.55 * talk * k.loud, squish: Math.min(Math.max(k.squish, -0.45), 0.6), open: lid, wave: k.wave, perk: k.perk, gaze: [k.gx, k.gy] });
  $("#kite").style.transform = `translate(${k.x - 320}px, ${k.y - 320 + 7 * Math.sin(t * 1.9)}px) rotate(${k.turn}deg) scale(${k.size / 640})`;
  for (const { el, x, speed, size } of far) el.style.transform = `translateX(${(x + size - speed * t + 2 * (1920 + size)) % (1920 + size) - size}px)`;
  const from = { x: 805, y: 958 }, plug = rope.x + 40, low = Math.min(Math.max(rope.y, from.y) + rope.sag, 1062);
  const d = `M${from.x} ${from.y}C${from.x - 120} ${low} ${plug + 190} ${low} ${plug + 30} ${rope.y}`;
  for (const path of $$("#cable path")) path.setAttribute("d", d);
  $("#plug").style.transform = `translate(${rope.x}px, ${rope.y - 27}px) rotate(${rope.turn}deg)`;
}

/* The words that land in the windows */
$("#mail .typed").innerHTML = "<span>Hey Priya, Saturday at 11 works for me, and I’ll bring the cake.</span>";
$("#slack .entry").innerHTML = '<span class="plain">Ask </span><mark style="visibility:hidden">Wren Bot</mark><span class="plain"> about the </span><mark style="visibility:hidden">Plumbase</mark><span class="plain"> thing.</span>';
$("#still .typed").innerHTML = "Buy candles for Priya’s cake.".split(" ").map((w) => `<span>${w} </span>`).join("");
for (const text of ["Wren Bot", "Plumbase"]) $("#names").insertAdjacentHTML("beforeend", `<b class="name">${text}</b>`);

window.__timelines = window.__timelines || {};
window.__hf = window.__hf || {};
(window.__hf.buildReady = window.__hf.buildReady || {}).main = Promise.all(["900 100px Nunito", "800 40px Nunito", "400 36px \"Mac UI\"", "700 36px \"Mac UI\""].map((f) => document.fonts.load(f))).then(() => document.fonts.ready).then(() => {
  const tl = score();
  window.addEventListener("hf-seek", (e) => { tl.time(e.detail.time); draw(e.detail.time); });
  window.__timelines.main = tl;
  tl.time(0); draw(0);
});
