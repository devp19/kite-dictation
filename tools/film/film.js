// The film. Every frame depends on the time alone: GSAP moves the things, draw() paints Kite, the glass, the storm and the cable.
const $ = (s) => document.querySelector(s), $$ = (s) => [...document.querySelectorAll(s)];
const beat = 0.413778, bar = (n, b = 0) => 0.1054 + (n * 4 + b) * beat;   // the music's own grid
const mix = (a, b, p) => a + (b - a) * p, part = (a, b, t) => Math.min(Math.max((t - a) / (b - a), 0), 1), ease = (p) => p * p * (3 - 2 * p);
const dice = (seed) => () => (seed = seed * 16807 % 2147483647) / 2147483647;

/* Kite, from site/kite.js */
const oven = document.createElement("canvas");
oven.width = oven.height = 1080;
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
  gl.viewport(0, 1080 - side, side, side);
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

/* The page behind glass: a picture that bulges where she pushes and ripples where she went through */
const glass = $("#glass"), pane = glass.getContext("webgl2", { alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true }), sheet = pane.createProgram();
for (const [kind, source] of [[pane.VERTEX_SHADER, `#version 300 es
out vec2 at; void main() { vec2 p = vec2(gl_VertexID % 2, gl_VertexID / 2) * 4.0 - 1.0; at = vec2(p.x + 1.0, 1.0 - p.y) * vec2(960.0, 540.0); gl_Position = vec4(p, 0, 1); }`], [pane.FRAGMENT_SHADER, `#version 300 es
precision highp float; in vec2 at; out vec4 ink; uniform sampler2D page; uniform vec4 push; uniform vec4 ring[3];
vec2 slope(vec2 p) {
  vec2 d = p - push.xy; float r2 = push.w * push.w;
  vec2 g = -d * push.z * exp(-dot(d, d) / (2.0 * r2)) / push.w;
  for (int i = 0; i < 3; i++) {
    vec2 e = p - ring[i].xy; float far = max(length(e), 1.0), front = ring[i].z * 1250.0, off = far - front;
    g += e / far * sin(off / 34.0) * exp(-off * off / 26000.0) * ring[i].w * exp(-ring[i].z * 2.6) * step(0.0001, ring[i].z);
  }
  return g;
}
void main() {
  vec2 g = slope(at), size = vec2(1920.0, 1080.0);
  vec3 c = vec3(texture(page, (at + g * 1.00) / size).r, texture(page, (at + g * 1.10) / size).g, texture(page, (at + g * 1.20) / size).b);
  float light = dot(g, vec2(-0.55, -0.83)) / 60.0;
  ink = vec4(clamp(c + max(light, 0.0) * 0.3 + min(light, 0.0) * 0.15, 0.0, 1.0), 1.0);
}`]]) { const shader = pane.createShader(kind); pane.shaderSource(shader, source); pane.compileShader(shader); if (!pane.getShaderParameter(shader, pane.COMPILE_STATUS)) console.error(pane.getShaderInfoLog(shader)); pane.attachShader(sheet, shader); }
pane.linkProgram(sheet); pane.useProgram(sheet); pane.bindVertexArray(pane.createVertexArray());
const pictures = {};
async function hang(name) {
  const image = new Image();
  image.src = `assets/${name}.png`;
  await image.decode();
  pictures[name] = pane.createTexture();
  pane.bindTexture(pane.TEXTURE_2D, pictures[name]);
  pane.texImage2D(pane.TEXTURE_2D, 0, pane.RGBA, pane.RGBA, pane.UNSIGNED_BYTE, image);
  pane.generateMipmap(pane.TEXTURE_2D);
  pane.texParameteri(pane.TEXTURE_2D, pane.TEXTURE_MIN_FILTER, pane.LINEAR_MIPMAP_LINEAR);
  for (const side of [pane.TEXTURE_WRAP_S, pane.TEXTURE_WRAP_T]) pane.texParameteri(pane.TEXTURE_2D, side, pane.CLAMP_TO_EDGE);
}
const rings = [[bar(1), 960, 260, 14], [bar(3), 1000, 520, 30], [bar(4), 960, 520, 95], [bar(1, 2), 960, 260, 14], [bar(1, 3), 960, 260, 18], [bar(23), 960, 560, 95], [bar(23, 2), 960, 420, 30]];

/* What the timeline moves and draw() reads */
const k = { x: 960, y: 274, size: 335, turn: 0, squish: 0, gx: 0.1, gy: 0.1, wave: 0, loud: 0, perk: 0, light: 1, shiver: 0, talk: 1 };
const c = { x: 2010, y: 1010, s: 1, turn: 0 };                                      // the pointer: you
const g = { push: 0, x: 960, y: 540, wide: 260, fall: 0 };
const rope = { x: 278, y: 715, sag: 150, turn: 0 };

const far = [[1500, 640, 620, 5, 0.8, 4.1], [-190, 560, 560, 3, 0.7, 5.6]]
  .map(([x, y, size, speed, opacity, time]) => ({ x, speed, size, el: Object.assign(cloud($("#far"), 256, time, `position:absolute;left:0;top:${y}px;width:${size}px;height:${size}px;opacity:${opacity}`), { className: "far" }) }));
/* Clouds she falls past: far ones slowly, near ones fast and out of focus */
const passing = Array.from({ length: 15 }, (_, i) => {
  const next = dice(97 + i * 131); next(); next();
  const near = i > 11 ? 1 : 0, size = near ? 1000 + next() * 500 : 200 + (i / 11) * 520, side = i % 2 ? 1 : -1;
  const el = cloud($(near ? "#front" : "#rush"), near ? 400 : 512, i * 1.7, `width:${size}px;height:${size}px;${near ? "filter:blur(16px);opacity:.92" : `opacity:${0.45 + i / 11 * 0.5}`}`);
  return { el, size, x: near ? 960 + side * (720 + next() * 300) : next() * 2100 - 90, at: near ? 0.35 + (i - 12) * 0.36 : next() * 1.9 - 0.1, speed: near ? 4200 : 900 + (i / 11) * 1700 };
});

{ // stars
  const pen = $("#stars").getContext("2d");
  let seed = 11;
  const next = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let i = 0; i < 120; i++) { pen.globalAlpha = 0.25 + next() * 0.6; pen.fillStyle = "#fff"; pen.beginPath(); pen.arc(next() * 1920, next() ** 1.4 * 900, 0.9 + next() * 1.6, 0, 7); pen.fill(); }
}


/* What was said, word by word. A ~ marks what she leaves out. */
const said = "~high priya ~um so for saturday we need ~uh number one candles number two ~a ~lemon ~cake ~no ~wait a chocolate cake and number three ~your your big table".split(" ").map((word, i) => {
  const el = document.createElement("span"), slip = word[0] === "~", next = dice(31 + i * 977);
  el.className = slip ? "word slip" : "word"; el.textContent = word.replace("~", "");
  $("#storm").append(el); next(); next();
  return { el, slip, i, born: bar(6) + 0.03 + i * 0.0815, turn: i * 2.399, wide: 430 + (i % 4) * 95, up: ((i * 7) % 9 - 4) * 58, tilt: next() * 26 - 13, crumb: next() };
});
const slips = said.filter((w) => w.slip);

function score() {
  const tl = gsap.timeline({ paused: true });
  const to = (what, vars, when) => tl.to(what, vars, when), from = (what, a, b, when) => tl.fromTo(what, a, { ...b, immediateRender: false }, when);
  /** Is there only from one moment to another. */
  const only = (what, a, b = 99) => { tl.set(what, { visibility: a > 0 ? "hidden" : "visible" }, 0); if (a > 0) tl.set(what, { visibility: "visible" }, a); if (b < 60) tl.set(what, { visibility: "hidden" }, b); };
  /** Flies in an arc and arrives at `when`, leaning into it. */
  const fly = (when, x, y, size, long = 0.6, lean = 0) => {
    to(k, { x, duration: long, ease: "power2.inOut" }, when - long); to(k, { y, duration: long, ease: "power3.inOut" }, when - long); to(k, { size, duration: long, ease: "power2.inOut" }, when - long);
    if (lean) { to(k, { turn: lean, duration: long * 0.5, ease: "sine.out" }, when - long); to(k, { turn: 0, duration: long * 0.6, ease: "back.out(2)" }, when - long * 0.35); }
  };
  const splat = (when, force = 0.42, long = 0.95) => { to(k, { squish: force, duration: 0.05, ease: "none" }, when - 0.02); to(k, { squish: 0, duration: long, ease: "elastic.out(1.1, 0.3)" }, when + 0.03); };
  const look = (when, gx, gy) => to(k, { gx, gy, duration: 0.16, ease: "power2.out" }, when);
  const point = (when, x, y, long = 0.5, how = "power3.inOut") => to(c, { x, y, duration: long, ease: how }, when - long);
  const click = (when, s = 1) => { to(c, { s: s * 0.8, duration: 0.05, ease: "power2.out" }, when - 0.03); to(c, { s, duration: 0.3, ease: "back.out(3)" }, when + 0.05); };
  /** The whole picture takes a hit. */
  const jolt = (when, deep, long = 0.5) => { to("#shake", { y: deep, scale: 1 + Math.abs(deep) / 2600, duration: 0.04, ease: "none" }, when); to("#shake", { y: 0, scale: 1, duration: long, ease: "elastic.out(1.2, 0.28)" }, when + 0.04); };
  const wash = (when, much, long) => { tl.set("#wash", { opacity: much }, when); to("#wash", { opacity: 0, duration: long, ease: "power2.out" }, when + 0.02); };
  /** Titles land word by word, each from its own blur, and then are still. */
  const title = (sel, when, gone, dark) => {
    const el = $(sel);
    if (!el.children.length) el.innerHTML = el.textContent.split(" ").map((w) => `<span>${w}</span>`).join(" ");
    only(el, when, gone);
    [...el.querySelectorAll("span")].forEach((w, i) => { tl.set(w, { opacity: 0 }, 0); from(w, { opacity: 0, filter: "blur(14px)", scale: 1.25 }, { opacity: 1, filter: "blur(0px)", scale: 1, duration: 0.2, ease: "power3.out" }, when + i * 0.075); });
  };
  const skies = [[0, "#morning"], [bar(4), "#noon"], [bar(11, 3.6), "#dusk"], [bar(15) - 0.1, "#night"], [bar(20), "#dawn"], [bar(23), "#morning"]];
  skies.forEach(([when, sky], i) => { const end = skies[i + 1]?.[0] ?? 99; from(sky, { opacity: 0 }, { opacity: 1, duration: sky === "#dusk" ? 0.5 : 0.01, ease: "none" }, when); if (end < 60) tl.set(sky, { opacity: 0 }, end + 0.6 * (i === 1)); });
  tl.set("#morning", { opacity: 1 }, 0);
  only("#far", bar(4), bar(23)); tl.set("#far", { opacity: 0.3 }, bar(15)); tl.set("#far", { opacity: 1 }, bar(20));

  /* 0-3. The page. You poke her, she comes after you, and there is glass in the way. */
  only("#browser", 0, bar(5, 1)); tl.set("#browser", { visibility: "visible" }, bar(22, 0)); tl.set("#toolbar", { opacity: 1 }, 0);
  point(bar(0, 3), 1052, 268, 1.2, "power2.inOut"); look(bar(0, 1.4), 0.9, 0.6); look(bar(0, 3), 0.7, 0);
  for (const [when, x, y, deep] of [[bar(1), 1012, 262, 0.3], [bar(1, 2), 1006, 250, 0.32], [bar(1, 3), 998, 268, 0.44]]) {
    point(when, x, y, 0.14, "power3.in"); click(when); splat(when, deep, 0.6); to(k, { x: 960 - deep * 40, duration: 0.06 }, when); to(k, { x: 960, duration: 0.4, ease: "back.out(2)" }, when + 0.06); point(when + 0.3, x + 62, y + 16, 0.22, "power2.out");
  }
  look(bar(1, 0.6), 0.8, 0.1); look(bar(1, 3.6), 1, 0.05);
  to(k, { squish: 0.34, y: 296, perk: 0, duration: 0.42, ease: "power2.inOut" }, bar(2) - 0.1); point(bar(2, 0.8), 1130, 300, 0.4, "power2.out");
  // Round the headline: she is always a little behind.
  const chase = [[bar(2, 1), 1500, 420], [bar(2, 1.7), 1560, 720], [bar(2, 2.5), 960, 800], [bar(2, 3.2), 330, 640], [bar(2, 3.9), 560, 330]];
  chase.forEach(([when, x, y], i) => {
    const long = when - (i ? chase[i - 1][0] : bar(2, 0.8)), how = i ? "sine.inOut" : "power2.in";
    to(c, { x, duration: long, ease: i % 2 ? "sine.out" : "sine.in" }, when - long); to(c, { y, duration: long, ease: i % 2 ? "sine.in" : "sine.out" }, when - long); to(c, { turn: [20, 80, 160, 250, 360][i], duration: long, ease: "none" }, when - long);
    const late = 0.17;
    to(k, { x, duration: long, ease: i % 2 ? "sine.out" : "sine.in" }, when - long + late); to(k, { y: y - 20, duration: long, ease: i % 2 ? "sine.in" : "sine.out" }, when - long + late);
    to(k, { turn: [12, 4, -14, -6, 14][i], squish: -0.18, duration: long, ease: how }, when - long + late); look(when - long + late, [1, 0.3, -1, -0.8, 0.9][i], [0.3, 0.9, 0.2, -0.6, -0.4][i]);
  });
  tl.set(c, { turn: 0 }, bar(2, 3.9) + 0.01);
  to(c, { x: 1010, y: 540, s: 1.5, duration: 0.16, ease: "power2.in" }, bar(3) - 0.17);
  to(c, { x: 1100, y: -330, s: 4.2, duration: 0.36, ease: "power1.in" }, bar(3) - 0.01);                                     // out through the glass, past you
  to(k, { x: 960, y: 520, size: 640, squish: -0.2, duration: 0.2, ease: "power2.in" }, bar(3, 0.5) - 0.2);
  splat(bar(3, 0.5), 0.6, 0.7); jolt(bar(3, 0.5), 20, 0.4); look(bar(3, 0.3), 0.15, -0.8); to(k, { turn: 0, duration: 0.1 }, bar(3, 0.4));
  to(g, { push: 58, wide: 300, y: 540, duration: 0.05, ease: "none" }, bar(3, 0.5)); to(g, { push: 26, duration: 0.3, ease: "back.out(3)" }, bar(3, 0.5) + 0.05);
  to(k, { size: 760, squish: 0.3, duration: 0.95, ease: "power1.in" }, bar(3, 1.6)); to(g, { push: 150, wide: 330, duration: 0.95, ease: "power2.in" }, bar(3, 1.6)); to(k, { shiver: 1, duration: 0.8, ease: "power2.in" }, bar(3, 1.9)); look(bar(3, 1.6), 0, 0);
  tl.set("#browser", { transformPerspective: 1700 }, 0); to("#browser", { scale: 0.74, duration: 1.2, ease: "power2.inOut" }, bar(3, 1));
  tl.set("#morning", { opacity: 0 }, bar(3)); tl.set("#noon", { opacity: 1 }, bar(3));

  /* 4-5. Out, and down onto your Mac */
  tl.set(k, { shiver: 0 }, bar(4)); tl.set(g, { push: 0 }, bar(4)); wash(bar(4), 0.85, 0.3); jolt(bar(4), 34, 0.7);
  to(k, { size: 1180, squish: -0.35, y: 560, duration: 0.1, ease: "power2.out" }, bar(4)); to(k, { size: 330, squish: -0.24, y: 400, duration: 0.42, ease: "power2.inOut" }, bar(4) + 0.12); to(k, { perk: 1, gy: 0.9, gx: 0.1, duration: 0.2 }, bar(4, 1));
  to(k, { x: 900, turn: -14, duration: 0.55, ease: "sine.inOut" }, bar(4, 1)); to(k, { x: 1040, turn: 12, duration: 0.6, ease: "sine.inOut" }, bar(4, 2.4));
  to("#browser", { scale: 0.5, y: -1000, rotationX: 46, rotationZ: -13, duration: 0.95, ease: "power2.in" }, bar(4) + 0.02);
  to(g, { fall: 1, duration: 0.5, ease: "power1.out" }, bar(4)); to(g, { fall: 0, duration: 0.4, ease: "power2.out" }, bar(5) - 0.15);
  only("#rush", bar(4), bar(5, 3)); only("#front", bar(4), bar(5, 3));
  tl.set(c, { x: 1150, y: -260, s: 1.15, turn: -30 }, bar(4, 0.5)); to(c, { x: 1090, y: 700, turn: 380, duration: 0.75, ease: "power1.out" }, bar(4, 1)); to(c, { x: 640, y: 690, turn: 360, s: 1, duration: 0.5, ease: "power2.inOut" }, bar(5) - 0.52); tl.set(c, { turn: 0 }, bar(5) + 0.01);
  only("#talk", bar(4, 3), bar(11, 1)); from("#talk", { y: 1150 }, { y: 0, duration: 0.55, ease: "back.out(1.3)" }, bar(5) - 0.5);
  click(bar(5)); tl.set("#caret", { opacity: 0 }, 0); for (let i = 0; i < 5; i++) { tl.set("#caret", { opacity: 1 }, bar(5) + i * 0.9); tl.set("#caret", { opacity: 0 }, bar(5) + i * 0.9 + 0.5); }
  to(k, { x: 1180, y: 246, size: 330, turn: 0, duration: 0.46, ease: "power2.in" }, bar(5, 1.6) - 0.46); splat(bar(5, 1.6), 0.55, 1); to(k, { perk: 0, duration: 0.2 }, bar(5, 2)); look(bar(5, 1.8), -0.8, 0.7);
  to("#talk", { y: 22, rotation: 0.7, duration: 0.05, ease: "none" }, bar(5, 1.6)); to("#talk", { y: 0, rotation: 0, duration: 0.8, ease: "elastic.out(1.1, 0.3)" }, bar(5, 1.6) + 0.05);

  /* 6-7. Hold the key and talk */
  only("#key", bar(5, 1.6), bar(11, 0.6)); from("#key", { y: 460, rotation: -16 }, { y: 0, rotation: 0, duration: 0.5, ease: "back.out(1.6)" }, bar(5, 1.7));
  const press = (sel, down, when) => { to(`${sel} .cap`, { y: down, duration: down ? 0.06 : 0.4, ease: down ? "power2.out" : "back.out(2.8)" }, when); };
  const base = (sel, deep, round, when) => to(`${sel} .foot`, { clipPath: `inset(${deep}px 0px 0px 0px round ${round}px)`, duration: deep ? 0.06 : 0.4, ease: deep ? "power2.out" : "back.out(2.8)" }, when);
  tl.set("#key .foot", { clipPath: "inset(0px 0px 0px 0px round 60px)" }, 0); tl.set("#link .foot", { clipPath: "inset(0px 0px 0px 0px round 42px)" }, 0);
  point(bar(6) - 0.06, 196, 850, 0.7); click(bar(6)); press("#key", 42, bar(6)); base("#key", 38, 60, bar(6)); jolt(bar(6), 10, 0.3);
  title("#t-say", bar(6, 0.5), bar(8) - 0.02);
  fly(bar(6) + 0.1, 1010, 620, 400, 0.55, -10); to(k, { perk: 1, duration: 0.2, ease: "back.out(2)" }, bar(6)); look(bar(6, 0.4), 0, -0.1);
  [[0.8, 0.9, -0.5], [1.4, -0.9, -0.3], [2, 0.4, -0.9], [2.6, -0.6, 0.7], [3.2, 0.9, 0.4], [4, -0.8, -0.6], [4.6, 0.6, 0.1]].forEach(([b, x, y]) => look(bar(6, b), x, y));
  to("#mail", { scale: 0.86, y: 70, filter: "blur(7px)", opacity: 0.55, duration: 0.6, ease: "power2.inOut" }, bar(6) - 0.1);
  press("#key", 0, bar(7, 0.8)); base("#key", 0, 60, bar(7, 0.8)); click(bar(7, 0.8)); point(bar(7, 3), 330, 1190, 0.6);
  // She breathes in. Everything comes along.
  to(k, { squish: 0.3, size: 370, duration: 0.2, ease: "power2.out" }, bar(7, 0.4)); to(k, { squish: -0.22, size: 840, y: 610, perk: 1, duration: 0.86, ease: "power2.in" }, bar(7, 0.9)); to(k, { squish: 0.06, duration: 0.2, ease: "back.out(3)" }, bar(7, 3)); to(k, { shiver: 0.8, duration: 0.4 }, bar(7, 3)); look(bar(7, 1), 0, 0.2); look(bar(7, 3.1), 0.2, 0.5);
  to("#t-say", { x: 330, y: 330, scale: 0.05, opacity: 0, rotation: 14, transformOrigin: "50% 50%", duration: 0.5, ease: "power3.in" }, bar(7, 1.6));

  /* 8-10. And out, as it was meant */
  tl.set(k, { shiver: 0 }, bar(8)); jolt(bar(8), -30, 0.7); wash(bar(8), 0.5, 0.25);
  to(k, { size: 320, squish: 0.5, x: 1640, y: 330, turn: 16, duration: 0.24, ease: "power3.out" }, bar(8)); to(k, { y: 236, turn: 0, squish: 0, perk: 0, duration: 0.7, ease: "elastic.out(1, 0.5)" }, bar(8) + 0.24);
  tl.set("#mail", { filter: "none", opacity: 1 }, bar(8)); from("#mail", { scale: 0.86, y: 70 }, { scale: 1, y: 0, duration: 0.5, ease: "back.out(2)" }, bar(8));
  $$("#mail .typed .line").forEach((el, i) => {
    const when = bar(8, [0, 2, 4, 6][i]);
    tl.set(el, { opacity: 0 }, 0); from(el, { opacity: 0, scale: 2.1, backgroundColor: "#b3d7ff" }, { opacity: 1, scale: 1, duration: 0.13, ease: "power3.in" }, when - (i ? 0.11 : 0.02)); to(el, { backgroundColor: "#b3d7ff00", duration: 0.7, ease: "power1.in" }, when + 0.05);
    look(when, -0.9, 0.3 + i * 0.12); if (!i) return;
    to("#mail", { y: 16, rotation: [0, -0.6, 0.6, -0.5][i], duration: 0.04, ease: "none" }, when); to("#mail", { y: 0, rotation: 0, duration: 0.45, ease: "elastic.out(1.1, 0.35)" }, when + 0.04);
    to(k, { y: 196, squish: -0.14, duration: 0.14, ease: "power2.out" }, when - 0.02); to(k, { y: 236, squish: 0, duration: 0.3, ease: "bounce.out" }, when + 0.12);
  });
  title("#t-meant", bar(9, 3.4), bar(11) - 0.12);

  /* 11. Whips: the Mac goes past, she stays with you */
  const whip = (when, x, side = -1) => { to("#row", { x, duration: 0.5, ease: "expo.inOut" }, when - 0.25); to(k, { turn: 15 * -side, squish: -0.2, duration: 0.2, ease: "power2.in" }, when - 0.2); to(k, { turn: 0, squish: 0, duration: 0.6, ease: "elastic.out(1, 0.4)" }, when + 0.05); };
  only("#row", bar(10, 3), bar(15)); tl.set("#row", { x: 1920 }, 0);
  to("#talk", { x: -1920, duration: 0.5, ease: "expo.inOut" }, bar(11) - 0.25); to("#key", { x: -1920, duration: 0.5, ease: "expo.inOut" }, bar(11) - 0.25);
  whip(bar(11), 0); whip(bar(11, 2), -1920); whip(bar(12), -3840);
  title("#t-where", bar(11), bar(12) - 0.02); 
  for (const [sel, when] of [["#row .chat .typed", bar(11, 0.8)], ["#row .code .typed", bar(11, 2.8)]]) { tl.set(`${sel} span`, { opacity: 0 }, 0); tl.set(`${sel} span`, { opacity: 1 }, when); from(`${sel} span`, { backgroundColor: "#7db5ffcc" }, { backgroundColor: "#7db5ff00", duration: 0.6, ease: "power1.in" }, when); splat(when, 0.24, 0.5); look(when, -0.7, 0.8); }

  /* 12-14. Names */
  title("#t-names", bar(12, 0.6), bar(14, 3));
  fly(bar(12) + 0.25, 320, 600, 420, 0.5, 0); look(bar(12, 1), 0.9, 0);
  only("#heard-names", bar(12, 1), bar(13, 1)); from("#heard-names", { opacity: 0, scale: 0.7 }, { opacity: 1, scale: 1, duration: 0.3, ease: "back.out(1.8)" }, bar(12, 1));
  $$("#heard-names span").forEach((el, i) => { tl.set(el, { display: "none" }, 0); tl.set(el, { display: "inline-block" }, bar(12, 1) + i * 0.18); });
  to(k, { loud: 0.8, perk: 0.8, duration: 0.15 }, bar(12, 1)); to(k, { loud: 0, perk: 0, duration: 0.15 }, bar(13) - 0.05);
  const marks = $$("#slack .talkers mark"), gaps = $$("#slack .entry mark"), copies = $$(".name"), left = $("#names").getBoundingClientRect().left;
  marks.forEach((mark, i) => {
    const a = mark.getBoundingClientRect(), b = gaps[i].getBoundingClientRect(), when = bar(13, i), small = a.height / copies[i].offsetHeight;
    const start = { x: a.left - left - 3, y: a.top, scale: small };
    tl.set(copies[i], { opacity: 0, ...start }, 0); tl.set(copies[i], { opacity: 1 }, when);
    to(copies[i], { y: a.top - 26, scale: small * 1.5, rotation: i ? 4 : -4, duration: 0.2, ease: "back.out(2)" }, when);
    to(copies[i], { x: b.left - left - 6, duration: 0.55, ease: "power2.inOut" }, when + 0.28);
    to(copies[i], { y: b.top + (b.height - copies[i].offsetHeight) / 2, scale: 1, rotation: 0, duration: 0.55, ease: "power3.in" }, when + 0.28);
    to("#slack", { y: 10, duration: 0.04, ease: "none" }, when + 0.83); to("#slack", { y: 0, duration: 0.4, ease: "elastic.out(1.1, 0.35)" }, when + 0.87);
    to(copies[i], { backgroundColor: "#dbe8ff00", boxShadow: "0 0 0 3px #3979f600, 0 14px 30px #1b3a7800", duration: 0.4 }, bar(14, 1));
  });
  look(bar(13), 0.9, 0.2); look(bar(13, 2), 0.9, -0.3); to("#heard-names", { opacity: 0, scale: 0.8, x: 200, duration: 0.2, ease: "power2.in" }, bar(13, 0.4));
  tl.set("#slack .entry .plain", { opacity: 1 }, bar(13, 1));
  to(k, { y: 530, squish: -0.12, duration: 0.18, ease: "power2.out" }, bar(14)); to(k, { y: 600, duration: 0.18, ease: "power2.in" }, bar(14) + 0.18); splat(bar(14) + 0.36, 0.34, 0.6);
  // Into the window's own purple, which turns out to be the night
  tl.set("#row", { transformOrigin: "4675px 700px" }, bar(14, 1)); to("#row", { scale: 17, duration: 0.72, ease: "power3.in" }, bar(15) - 0.72); to(k, { x: 835, y: 700, size: 24, turn: 200, duration: 0.6, ease: "power2.in" }, bar(15) - 0.66);

  /* 15-16. The wall */
  only("#still", bar(15), bar(20)); from("#still", { scale: 1.5 }, { scale: 1, duration: 0.75, ease: "expo.out" }, bar(15)); tl.set("#main", { backgroundColor: "#4a154b" }, bar(15)); from("#night", { opacity: 0 }, { opacity: 1, duration: 0.45, ease: "power1.out" }, bar(15));
  tl.set(k, { x: 2150, y: 420, size: 330, turn: -8, gx: -0.9, gy: 0.4 }, bar(15) + 0.02); fly(bar(15, 1.4), 505, 690, 330, 0.5, -8);
  for (let i = 0; i < 2; i++) { const when = bar(15, 1.7 + i * 0.75); to(k, { x: 550, squish: -0.16, turn: 8, duration: 0.18, ease: "power2.out" }, when); to(rope, { x: 296, duration: 0.16 }, when); to(k, { x: 505, squish: 0.06, turn: 2, duration: 0.12 }, when + 0.19); to(rope, { x: 278, duration: 0.1 }, when + 0.19); }
  look(bar(15, 1.6), -0.9, 0.2); to(k, { squish: 0.22, x: 480, duration: 0.24, ease: "power2.inOut" }, bar(16) - 0.26);
  to(k, { x: 700, y: 590, turn: 14, squish: -0.25, duration: 0.26, ease: "power3.out" }, bar(16)); splat(bar(16) + 0.28, 0.36);
  to(rope, { x: 520, y: 700, sag: 90, turn: 24, duration: 0.24, ease: "power3.out" }, bar(16)); to(rope, { x: 470, y: 1000, sag: 40, duration: 0.42, ease: "bounce.out" }, bar(16) + 0.3); to(rope, { turn: -14, duration: 0.42, ease: "bounce.out" }, bar(16) + 0.3);
  tl.set("#lamp", { opacity: 0 }, bar(16)); tl.set("#dead", { opacity: 1 }, bar(16)); tl.set("#still .wifi .cut", { opacity: 1 }, bar(16) + 0.1); tl.set("#still .wifi path:first-child", { opacity: 0.4 }, bar(16) + 0.1);
  // Lights out: only her. Then the Mac, which never minded.
  [[0.02, 0.6], [0.06, 0.15], [0.11, 0.8], [0.16, 0.35], [0.22, 0.965]].forEach(([s, v]) => { tl.set("#dark", { opacity: v }, bar(16) + s); tl.set(k, { light: 1 - v * 0.42 }, bar(16) + s); });
  look(bar(16, 1.2), -1, -0.1); look(bar(16, 2), 1, -0.1); look(bar(16, 2.8), 1, 0.35);
  [[bar(17) - 0.16, 0.6], [bar(17) - 0.1, 0.92], [bar(17), 0]].forEach(([s, v]) => { tl.set("#dark", { opacity: v }, s); tl.set(k, { light: 1 - v * 0.42 }, s); }); splat(bar(17), -0.2, 0.7);
  title("#t-mac", bar(17, 0.4), bar(19, 3.6));
  fly(bar(17, 2), 1285, 140, 270, 0.6, 9); splat(bar(17, 2), 0.36); look(bar(17, 2), 0, 1);
  to(k, { loud: 0.8, perk: 0.8, duration: 0.1 }, bar(17, 2.2)); to(k, { loud: 0, perk: 0, duration: 0.15 }, bar(18) - 0.05);
  $$("#still .typed span").forEach((el, i) => { tl.set(el, { opacity: 0 }, 0); tl.set(el, { opacity: 1 }, bar(18) + i * 0.1); });
  only("#offline", bar(18, 2), bar(19, 3.6)); from("#offline", { opacity: 0, filter: "blur(10px)" }, { opacity: 1, filter: "blur(0px)", duration: 0.25 }, bar(18, 2)); look(bar(18, 2), -0.9, 0.3); splat(bar(18, 2), 0.2);
  // Into what she wrote
  const line = $("#still .typed").getBoundingClientRect(), ox = line.left + 210, oy = line.top + line.height / 2;
  tl.set("#still", { transformOrigin: `${ox}px ${oy + 60}px` }, bar(19)); to("#still", { scale: 26, duration: 1.1, ease: "power4.in" }, bar(20) - 1.1); to(["#t-mac", "#offline"], { x: -1500, duration: 0.6, ease: "power3.in" }, bar(19, 2));
  to(k, { squish: 0.3, duration: 0.3, ease: "power2.out" }, bar(19)); look(bar(19), 0, 1); to(k, { x: ox, y: oy + 60, size: 40, squish: -0.2, duration: 0.7, ease: "power3.in" }, bar(19, 1.2)); to(k, { size: 0, duration: 0.1 }, bar(19, 3));

  /* 20-21. Morning, and all of it is written */
  tl.set("#wash", { opacity: 1 }, bar(20) - 0.02); to("#wash", { opacity: 0, duration: 0.5, ease: "power2.out" }, bar(20) + 0.02); jolt(bar(20), 26, 0.8);
  only("#all", bar(20), bar(23));
  const spots = [[345, 285, 0.5, -5], [1580, 290, 0.5, 5], [325, 800, 0.47, 4], [1598, 795, 0.47, -4]];
  $$(".copy").forEach((el, i) => {
    const [x, y, scale, rotation] = spots[i], when = bar(20) + i * 0.06;
    tl.set(el, { scale: 0 }, 0); from(el, { x: 960 - 600, y: 520 - 330, scale: 0.02, rotation: rotation * 14 }, { x: x - 600, y: y - 330, scale, rotation, duration: 0.8, ease: "back.out(1.5)" }, when);
    to(el, { y: y - 330 + (i < 2 ? 14 : -14), rotation: rotation * 0.6, duration: 2.2, ease: "sine.inOut" }, when + 0.8);
    to(el, { x: 960 - 600, y: 560 - 330, scale: 0.02, rotation: rotation * -30, duration: 0.55, ease: "power3.in" }, bar(22, 1) + i * 0.07);
  });
  tl.set(k, { x: 960, y: 900, turn: 0 }, bar(20) - 0.03); to(k, { size: 470, duration: 0.35, ease: "back.out(2)" }, bar(20)); to(k, { y: 360, squish: 0, duration: 0.5, ease: "back.out(1.6)" }, bar(20)); look(bar(20), 0, 0.1); to(k, { perk: 1, duration: 0.15 }, bar(20)); to(k, { perk: 0, duration: 0.3 }, bar(21));
  $$("#talked span").forEach((el, i) => { tl.set(el, { opacity: 0 }, 0); from(el, { opacity: 0, scale: 1.7 }, { opacity: 1, scale: 1, duration: 0.14, ease: "power3.in" }, bar(20, 2 + i * 2) - 0.12); splat(bar(20, 2 + i * 2), 0.26, 0.6); jolt(bar(20, 2 + i * 2), 10, 0.35); to(el, { scale: 0, y: -80 - i * 130, opacity: 0, duration: 0.36, ease: "power3.in" }, bar(21, 3.4) + i * 0.1); });
  to(k, { turn: 360, duration: 0.7, ease: "power2.inOut" }, bar(21, 1)); to(k, { y: 250, duration: 0.35, ease: "power2.out" }, bar(21, 1)); to(k, { y: 360, duration: 0.35, ease: "power2.in" }, bar(21, 1) + 0.35); splat(bar(21, 1) + 0.7, 0.4, 0.7); tl.set(k, { turn: 0 }, bar(21, 3.2));

  /* 22-23. Home */
  tl.set(c, { x: 2000, y: 500, s: 1.1 }, bar(21)); point(bar(22, 0.6), 1190, 330, 0.7); look(bar(21, 3.4), 0.9, 0);
  tl.set("#browser", { scale: 0.02, y: 60, rotationX: 0, rotationZ: 40 }, bar(22) - 0.02); to("#browser", { scale: 0.3, rotationZ: -4, duration: 0.55, ease: "back.out(1.4)" }, bar(22, 0.4)); to("#browser", { scale: 1, y: 0, rotationZ: 0, duration: 0.8, ease: "expo.in" }, bar(23) - 0.8);
  look(bar(22, 0.4), 0, 0.8); to(k, { y: 170, squish: 0.28, duration: 0.4, ease: "power2.out" }, bar(22, 1)); to(k, { y: 570, size: 30, squish: -0.3, duration: 0.5, ease: "power3.in" }, bar(22, 2.4)); to(k, { size: 0, duration: 0.05 }, bar(22, 3.7));
  to(c, { x: 965, y: 560, s: 0.05, turn: 300, duration: 0.42, ease: "power3.in" }, bar(22, 2)); tl.set(c, { s: 0, turn: 0 }, bar(22, 3.1));
  jolt(bar(23), 22, 0.7); wash(bar(23), 0.6, 0.35);
  tl.set(k, { y: 640, x: 960 }, bar(23) + 0.02); to(k, { size: 420, duration: 0.3, ease: "back.out(2)" }, bar(23) + 0.04); to(k, { y: 170, squish: -0.2, duration: 0.42, ease: "power2.out" }, bar(23) + 0.04); to(k, { y: 402, duration: 0.3, ease: "power2.in" }, bar(23, 2) - 0.3); splat(bar(23, 2), 0.55, 1.3); look(bar(23, 1), 0, 0.9); look(bar(24), 0, 0);

  /* 24-27. What you came for */
  only("#free", bar(24)); from("#free", { opacity: 0, filter: "blur(12px)" }, { opacity: 1, filter: "blur(0px)", duration: 0.25 }, bar(24));
  only("#link", bar(24, 2)); from("#link", { y: 330, rotation: 5 }, { y: 0, rotation: 0, duration: 0.55, ease: "back.out(1.7)" }, bar(24, 2)); look(bar(24, 2), 0, 1);
  tl.set(c, { x: 1980, y: 1120, s: 1 }, bar(24)); point(bar(25, 1.8), 1218, 884, 0.8); look(bar(25, 1), 0.7, 0.8); click(bar(25, 2)); press("#link", 20, bar(25, 2)); base("#link", 18, 42, bar(25, 2)); press("#link", 0, bar(25, 2.6)); base("#link", 0, 42, bar(25, 2.6)); splat(bar(25, 2), -0.16, 0.6);
  $$(".spark").forEach((el, i) => { const a = (i - 2.5) * 0.5, x = 960 + Math.sin(a) * 330, y = 812; only(el, bar(25, 2), bar(25, 3.4)); from(el, { x, y, rotation: a * 57, scaleY: 0.3 }, { x: x + Math.sin(a) * 150, y: y - Math.cos(a) * 70, rotation: a * 57, scaleY: 1, duration: 0.16, ease: "power2.out" }, bar(25, 2)); to(el, { scaleY: 0, duration: 0.2 }, bar(25, 2) + 0.18); });
  look(bar(26), 0, 0.05); to(k, { wave: 1, duration: 0.22, ease: "sine.inOut" }, bar(26)); to(k, { wave: 0, duration: 0.25, ease: "sine.inOut" }, bar(26, 3));
  // The pointer comes too close again, and this time she pokes first.
  point(bar(26, 3.6), 1170, 380, 0.8); look(bar(26, 2.6), 0.9, 0.2);
  to(k, { x: 1010, squish: -0.24, duration: 0.1, ease: "power2.in" }, bar(27) - 0.1); splat(bar(27), 0.2, 0.7); to(k, { x: 960, duration: 0.5, ease: "back.out(2)" }, bar(27) + 0.05);
  to(c, { x: 1390, y: 330, turn: 360, duration: 0.7, ease: "power3.out" }, bar(27)); look(bar(27, 1.6), 0, 0);
  tl.set({}, {}, 47.4);
  return tl;
}

const blinks = [0.35, 5.0, 9.6, 13.0, 15.6, 17.9, 20.2, 22.5, 24.3, 27.35, 27.62, 30.2, 32.2, 35.6, 40.2, 42.6, 44.4, 46.6];
function draw(t) {
  // She talks along: syllables, with breaths between them.
  const talk = (Math.sin(t * 17) * 0.5 + 0.5) * (Math.sin(t * 2.3) > -0.7 ? 1 : 0.1);
  const lid = Math.min(1, ...blinks.map((b) => Math.abs(t - b) / 0.08)), shake = k.shiver * 9;
  if (k.size > 1) paint($("#kite"), { time: t + 1.3, level: 0.55 * talk * k.loud, squish: Math.min(Math.max(k.squish, -0.45), 0.6), open: lid, wave: k.wave, perk: k.perk, gaze: [k.gx, k.gy] });
  $("#kite").style.transform = `translate(${k.x - 320 + shake * Math.sin(t * 71)}px, ${k.y - 320 + 7 * Math.sin(t * 1.9) + shake * Math.sin(t * 93)}px) rotate(${k.turn}deg) scale(${k.size / 640})`;
  $("#kite").style.filter = k.light < 1 ? `brightness(${k.light})` : "none";
  $("#pointer").style.transform = `translate(${c.x}px, ${c.y}px) rotate(${c.turn}deg) scale(${c.s})`;
  for (const { el, x, speed, size } of far) el.style.transform = `translateX(${(x + size - speed * t + 2 * (1920 + size)) % (1920 + size) - size}px)`;
  for (const { el, x, size, at, speed } of passing) el.style.transform = `translate(${x - size / 2}px, ${1100 - speed * (t - bar(4) - at) - size * 0.2}px)`;

  // The glass
  if (t < bar(5, 1) || t >= bar(22) - 0.02) {
    const now = rings.filter(([when]) => t >= when && t < when + 1.7).slice(-3);
    pane.bindTexture(pane.TEXTURE_2D, pictures[t < bar(10) ? "page" : "page-end"]);
    pane.uniform4f(pane.getUniformLocation(sheet, "push"), g.x, g.y, g.push, g.wide);
    for (let i = 0; i < 3; i++) { const [when, x, y, much] = now[i] ?? [t, 0, 0, 0]; pane.uniform4f(pane.getUniformLocation(sheet, `ring[${i}]`), x, y, t - when, much); }
    pane.drawArrays(pane.TRIANGLES, 0, 3);
  }

  // The storm: out of your mouth, round her, into her, and the slips fall out again as crumbs.
  const mid = { x: 1010, y: 640 }, open = bar(7, 0.9);
  for (const w of said) {
    const age = t - w.born, crumbs = bar(8) + 0.02 + slips.indexOf(w) * 0.035;
    if (w.slip && t >= bar(8)) {
      const s = t - crumbs;
      if (s < 0 || s > 1.3) { w.el.style.visibility = "hidden"; continue; }
      const way = (w.crumb - 0.72) * 1500;
      w.el.style.visibility = "visible"; w.el.style.zIndex = 1; w.el.style.opacity = 1; w.el.style.filter = "none";
      w.el.style.transform = `translate(${1180 + way * s}px, ${560 - (760 + w.crumb * 420) * s + 2300 * s * s}px) translate(-50%, -50%) rotate(${way * s * 0.35}deg) scale(${0.8 + 0.3 * s})`;
      continue;
    }
    const gone = open + (w.i * 11 % 29) * 0.017, pull = part(gone, gone + 0.42, t);
    if (age < 0 || pull >= 1 || t > bar(8)) { w.el.style.visibility = "hidden"; continue; }
    const arrive = 1 - (1 - part(0, 0.5, age)) ** 3, suck = pull ** 2.4;
    const angle = w.turn + 1.25 * (t - bar(6)) + 0.55 * (t - bar(6)) ** 2 * 0.5 + suck * 4.2, wide = w.wide * (1 - suck), deep = Math.sin(angle);
    const x = mix(960, mid.x + Math.cos(angle) * wide, arrive), y = mix(1260, mid.y + deep * wide * 0.3 + w.up * (1 - suck), arrive), size = mix(2.6, 0.72 + 0.34 * deep, arrive) * (1 - suck * 0.94);
    w.el.style.visibility = "visible";
    w.el.style.zIndex = Math.round(deep * 50) + 60;
    w.el.style.opacity = mix(0.62, 1, part(-1, 0.1, deep));
    w.el.style.filter = arrive > 0.95 && deep < -0.3 ? `blur(${(-deep - 0.3) * 3.4}px)` : "none";
    w.el.style.transform = `translate(${x}px, ${y}px) translate(-50%, -50%) rotate(${w.tilt * (1 - suck) + suck * 90}deg) scale(${size})`;
  }

  const start = { x: 805, y: 958 }, plug = rope.x + 40, low = Math.min(Math.max(rope.y, start.y) + rope.sag, 1062);
  const d = `M${start.x} ${start.y}C${start.x - 120} ${low} ${plug + 190} ${low} ${plug + 30} ${rope.y}`;
  for (const path of $$("#cable path")) path.setAttribute("d", d);
  $("#plug").style.transform = `translate(${rope.x}px, ${rope.y - 27}px) rotate(${rope.turn}deg)`;
}

/* The words that land in the windows. The list is what Kite types for the sentence in the storm. */
$("#mail .typed").innerHTML = "Hi Priya, so for Saturday we need:|1. Candles|2. A chocolate cake|3. Your big table".split("|").map((l) => `<span class="line">${l}</span>`).join("") ;
$("#mail .typed").insertAdjacentHTML("afterbegin", '<i id="caret" style="position:absolute"></i>');
$("#row .chat .typed").innerHTML = "<span>The lift is stuck again, so take the stairs.</span>";
$("#row .code .typed").innerHTML = "<span>Ask three times, then wait a bit longer after each one.</span>";
$("#slack .entry").innerHTML = '<span class="plain">Ask </span><mark style="visibility:hidden">Wren Bot</mark><span class="plain"> about the </span><mark style="visibility:hidden">Plumbase</mark><span class="plain"> thing.</span>';
$("#still .typed").innerHTML = "Buy candles for Priya’s cake.".split(" ").map((w) => `<span>${w} </span>`).join("");
for (const text of ["Wren Bot", "Plumbase"]) $("#names").insertAdjacentHTML("beforeend", `<b class="name">${text}</b>`);
for (const window of ["#mail", "#row .chat", "#row .code", "#slack"]) {       // the same windows once more, finished
  const copy = document.createElement("div"), inside = $(window).cloneNode(true);
  copy.className = "copy"; inside.removeAttribute("id"); inside.querySelector("#caret")?.remove();
  for (const el of inside.querySelectorAll("mark, .plain")) el.style.cssText = "visibility:inherit;opacity:1;background:none";
  copy.append(inside); $("#all").prepend(copy);
}
{ const all = $$(".copy").reverse(); for (const el of all) $("#all").prepend(el); $("#all").prepend(...all); }
for (let i = 0; i < 6; i++) $("#shake").insertAdjacentHTML("beforeend", '<i class="spark"></i>');

window.__timelines = window.__timelines || {};
window.__hf = window.__hf || {};
(window.__hf.buildReady = window.__hf.buildReady || {}).main = Promise.all([hang("page"), hang("page-end"), ...["800 100px \"Mac UI\"", "400 36px \"Mac UI\"", "700 36px \"Mac UI\""].map((f) => document.fonts.load(f))]).then(() => document.fonts.ready).then(() => {
  const tl = score();
  window.addEventListener("hf-seek", (e) => { tl.time(e.detail.time); draw(e.detail.time); });
  window.__timelines.main = tl;
  tl.time(0); draw(0);
});
