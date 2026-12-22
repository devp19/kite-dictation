// Kite, live: the shader from app/Overlay/Sprite.swift in WebGL. There is one of her, and story.js says where she is.

const vertex = `#version 300 es
out vec2 at0;
void main() {
    vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
    at0 = p; gl_Position = vec4(p, 0.0, 1.0);
}`;

const fragment = `#version 300 es
precision highp float;
in vec2 at0;
out vec4 color;
uniform float k_time, k_level, k_thinking, k_speaking, k_squish, k_body, k_open, k_pixel, k_wave, k_perk;
uniform vec2 k_gaze;

float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
float ss(float a, float b, float x) { x = sat((x - a) / (b - a)); return x * x * (3.0 - 2.0 * x); }
vec3 encode(vec3 c) { return mix(c * 12.92, 1.055 * pow(max(c, 1e-5), vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c)); }

float egg(vec3 p, vec3 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-4);
}
float egg(vec2 p, vec2 r) { return egg(vec3(p, 0.0), vec3(r, 1.0)); }
float melt(float a, float b, float k) {               // smooth union
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}
// Five puffs that drift on their own and melt together. They swell with a voice, one after the other,
// and roll around each other in thought.
float skin(vec3 p) {
    float t = k_time, roll = k_thinking, loud = k_level * (0.4 + 0.6 * k_speaking);
    p.x -= (0.030 * sin(t * 1.3) + roll * 0.05 * sin(t * 2.6)) * (p.y + 0.5);              // the top lags behind
    #define DRIFT(a, b, c) vec3(0.022 * sin(t * a + c), 0.020 * sin(t * b + c * 2.0), 0.0)
    #define SWELL(c) (1.0 + 0.09 * loud * (0.5 + 0.5 * sin(t * 9.0 - c)) + 0.012 * sin(t * 1.7 + c))
    vec3 spin = vec3(0.10 * sin(t * 3.0), 0.045 * cos(t * 3.0), 0.0) * roll;
    float d = egg(p - vec3(0.0, -0.17, 0.0), vec3(0.51, 0.30, 0.37) * SWELL(0.0));
    d = melt(d, length(p - vec3(-0.35, -0.20, 0.02) - DRIFT(1.1, 0.8, 1.0)) - 0.250 * SWELL(1.0), 0.125);
    d = melt(d, length(p - vec3(0.37, -0.19, 0.02) - DRIFT(0.9, 1.2, 4.0)) - 0.262 * SWELL(4.0), 0.125);
    d = melt(d, length(p - vec3(-0.15, 0.13, 0.0) - DRIFT(0.8, 1.1, 2.0) - spin) - 0.295 * SWELL(2.0), 0.125);
    d = melt(d, length(p - vec3(0.20, 0.07, 0.0) - DRIFT(1.2, 0.9, 3.0) + spin) - 0.255 * SWELL(3.0), 0.125);
    if (k_wave > 0.01) d = melt(d, length(p - mix(vec3(0.40, -0.05, 0.05), vec3(0.62, 0.17 + 0.05 * sin(t * 11.0), 0.08), k_wave)) - 0.125, 0.22);   // a puff says hello
    return -melt(-d, p.y + 0.50, 0.20);
}

void main() {
    const float reach = 0.84, ground = -0.56;
    float t = k_time, px = k_pixel * reach;
    vec2 p = at0 * reach + vec2(0.0, -0.02);
    // Keeps her volume: flatter is wider. Breathes, stretches to listen, bounces with a voice.
    float press = clamp(k_squish + 0.018 * sin(t * 2.1) + k_level * 0.075 * sin(t * 12.0) - 0.07 * k_perk, -0.45, 0.6);
    float grown = max(k_body, 0.001), exists = ss(0.02, 0.10, k_body);
    // Splatting, stretching or waving can take more room than the picture has. Then she is drawn a little smaller, never cut off.
    float wide = mix(0.72, 0.86, k_wave) * (1.0 + 0.8 * press) * grown, tall = 1.10 * (1.0 - press) * grown;
    float fit = max(1.0, max(wide / 0.82, tall / 1.36));
    p = vec2(p.x, p.y - ground) * fit + vec2(0.0, ground); px *= fit;
    vec2 b = vec2(p.x / (1.0 + 0.8 * press), (p.y - ground) / (1.0 - press)) / grown; b.y += ground;

    float yaw = k_gaze.x * 0.42 + k_thinking * 0.18 * sin(t * 1.7), pitch = k_gaze.y * 0.24 + k_thinking * 0.16;
    float cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch);
    mat3 turn = mat3(vec3(cy, 0.0, sy), vec3(0.0, 1.0, 0.0), vec3(-sy, 0.0, cy)) * mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cp, sp), vec3(0.0, -sp, cp));
    vec3 from = turn * vec3(b, 0.85), ray = turn * vec3(0.0, 0.0, -1.0);
    float edge = px / grown, near = 1e3, at = 0.0;
    if (exists > 0.0) {
        float z = 0.0;
        for (int i = 0; i < 48 && z < 1.5; i++) {
            float d = skin(from + ray * z);
            if (d < near) { near = d; at = z; }
            if (d < 0.0008) { near = 0.0; break; }
            z += d * 0.90;
        }
    }
    if (near > edge * 1.5) { color = vec4(0.0); return; }
    vec3 q = from + ray * at;
    vec2 e = vec2(1.0, -1.0) * 0.004;
    vec3 n = normalize(e.xyy * skin(q + e.xyy) + e.yyx * skin(q + e.yyx) + e.yxy * skin(q + e.yxy) + e.xxx * skin(q + e.xxx));
    float open = sat(skin(q + n * 0.16) / 0.16);
    vec3 v = n * turn;

    vec3 top = vec3(0.91, 0.955, 1.0), low = vec3(0.36, 0.58, 1.0), rim = vec3(0.72, 0.84, 1.0);
    // White on top, sky below, light leaking through the edges.
    vec3 sun = normalize(vec3(-0.45, 0.85, 0.60));
    float height = ss(-0.52, 0.42, q.y + 0.10 * v.y), day = ss(-0.7, 0.9, dot(v, sun));
    vec3 paint = mix(low, top, sat(height * 0.75 + day * 0.35 - 0.05));
    paint *= mix(0.72, 1.04, day) * mix(0.82, 1.0, open);
    float thin = pow(1.0 - sat(v.z), 2.2);
    paint = mix(paint, rim, 0.55 * thin * (0.45 + 0.55 * sat(0.5 - v.y)));
    paint += top * 0.16 * exp(-dot(q.xy - vec2(0.10, -0.36), q.xy - vec2(0.10, -0.36)) * 9.0);
    float shine = dot(v, normalize(vec3(-0.42, 0.66, 0.62)));
    paint = mix(paint, vec3(1.0), 0.16 * ss(0.80, 1.0, shine) + 0.70 * ss(0.9900, 0.9945, shine));

    vec2 f = q.xy + vec2(0.0, 0.02), g = vec2(abs(f.x), f.y);
    float awake = ss(0.55, 0.95, k_body) * step(0.1, q.z), ink = edge / max(v.z, 0.35);
    vec3 dark = mix(low * 0.10, vec3(0.03, 0.012, 0.03), 0.5);
    #define PAINT(c, w) paint = mix(paint, (c), sat(w) * awake)
    vec2 eyeAt = vec2(0.200, -0.070);
    vec2 blush = (g - eyeAt - vec2(0.095, -0.088)) / vec2(0.080, 0.050);
    PAINT(mix(low, vec3(1.0, 0.20, 0.35), 0.65), exp(-pow(dot(blush, blush), 1.3)) * 0.26);
    float lid = max(k_open, 0.0);
    vec2 o = g - eyeAt; vec2 s = vec2(f.x > 0.0 ? o.x : -o.x, o.y);
    float shut = max(abs(length(o - vec2(0.0, -0.030)) - 0.052) - 0.012, -(o.y + 0.018));
    float eye = lid > 0.25 ? egg(o, vec2(0.056, 0.074 * lid)) : shut;
    PAINT(dark, ss(ink, -ink, eye));
    PAINT(vec3(1.0), ss(ink, -ink, min(length(s - vec2(-0.017, 0.030)) - 0.021, length(s - vec2(0.018, -0.028)) - 0.010)) * ss(0.7, 1.0, lid));

    // A tiny smile that opens to speak and turns into an "o" in thought.
    vec2 l = f - vec2(0.0, -0.105), c = vec2(l.x, l.y);
    float smile = c.y < 0.0 ? abs(length(c) - 0.036) - 0.0095 : length(vec2(abs(c.x) - 0.036, c.y)) - 0.0095;
    float gape = 0.014 + 0.055 * k_level * k_speaking + 0.010 * k_thinking, talk = ss(0.3, 0.7, max(k_speaking, k_thinking));
    float mouth = egg(l - vec2(0.0, -0.012 - gape * 0.5), vec2(mix(0.044, 0.021, k_thinking), gape));
    PAINT(dark, ss(ink, -ink, mix(smile, mouth, talk)));
    PAINT(vec3(1.0, 0.36, 0.42), ss(ink, -ink, max(mouth + 0.007, egg(l - vec2(0.0, -0.012 - gape * 1.4), vec2(0.036, gape * 0.8)))) * k_speaking);

    float a = (1.0 - ss(0.0, edge * 1.5, near)) * exists;
    color = vec4(encode(sat(paint)) * a, a);
}`;

const uniforms = ["time", "level", "thinking", "speaking", "squish", "body", "open", "pixel", "wave", "perk", "gaze"];
export const reduced = matchMedia("(prefers-reduced-motion: reduce)");

const largest = 640;

/** The shared GPU context, or null where WebGL 2 is missing. Resolves once the shader is compiled. */
const painter = (async () => {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = largest;
  const gl = canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: false, powerPreference: "low-power" });
  if (!gl) return null;
  const parallel = gl.getExtension("KHR_parallel_shader_compile");
  const program = gl.createProgram();
  for (const [kind, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
    const shader = gl.createShader(kind);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  while (parallel && !gl.getProgramParameter(program, parallel.COMPLETION_STATUS_KHR)) await new Promise((r) => setTimeout(r, 16));
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return console.warn(gl.getProgramInfoLog(program)), null;
  gl.useProgram(program);
  gl.bindVertexArray(gl.createVertexArray());
  const at = Object.fromEntries(uniforms.map((name) => [name, gl.getUniformLocation(program, "k_" + name)]));
  return { canvas, gl, at };
})();

/** A damped spring, the same one the app uses. */
class Spring {
  constructor(damping) { this.value = 0; this.speed = 0; this.damping = damping; }
  chase(target, dt) {
    for (let i = 0; i < 4; i++) {
      this.speed += ((target - this.value) * 260 - this.speed * this.damping) * dt / 4;
      this.value += this.speed * dt / 4;
    }
  }
}

export const pointer = { x: innerWidth / 2, y: innerHeight / 3 };
addEventListener("pointermove", (e) => { pointer.x = e.clientX; pointer.y = e.clientY; }, { passive: true });
addEventListener("pointerdown", (e) => { pointer.x = e.clientX; pointer.y = e.clientY; }, { passive: true });

function render({ canvas, gl, at }, paper, side, look) {
  gl.viewport(0, canvas.height - side, side, side);
  look.pixel = 2 / side;
  for (const name of uniforms) name === "gaze" ? gl.uniform2fv(at.gaze, look.gaze) : gl.uniform1f(at[name], look[name]);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
  paper.clearRect(0, 0, side, side);
  paper.drawImage(canvas, 0, 0, side, side, 0, 0, side, side);
}

/** A cloud of the same stuff, far away and without a face. Drawn once. */
export async function puff(canvas, time, squish) {
  const kitchen = await painter;
  if (!kitchen) return false;
  render(kitchen, canvas.getContext("2d"), canvas.width, { time, squish, body: 0.55, level: 0, thinking: 0, speaking: 0, open: 1, wave: 0, perk: 0, gaze: [0, 0] });
  return true;
}

export class Kite {
  /** `canvas` holds a still picture as its background until the first frame is drawn. */
  constructor(canvas) {
    this.canvas = canvas;
    this.paper = canvas.getContext("2d");
    this.at = { x: innerWidth / 2, y: 0, size: 200 };   // her middle in the window, set by whoever moves her
    this.mode = "idle";                        // idle, listening, thinking, speaking
    this.look = null;                          // {x, y} in the window to look at instead of the pointer
    this.asleep = false;
    this.jelly = new Spring(7);
    this.perk = new Spring(7);
    this.time = Math.random() * 6;
    this.gaze = { x: 0, y: 0 };
    this.thinking = this.speaking = this.loud = this.lids = 0;
    this.blinkAt = 2;
    painter.then((kitchen) => { this.kitchen = kitchen; });
  }

  /** Above 0 squashes her, below 0 stretches her; she wobbles back by herself. */
  poke(force = 0.3) { this.jelly.value = force; this.jelly.speed = 0; }
  wave() { this.waving = 0; }

  /** Just landed: she opens her eyes, then waves. */
  land() { this.poke(0.46); this.woke = 0; }

  frame(dt) {
    const still = reduced.matches;
    const ease = (now, to, tau) => now + (to - now) * (1 - Math.exp(-dt / tau));
    const ramp = (a, b, t) => { const u = Math.min(Math.max((t - a) / (b - a), 0), 1); return u * u * (3 - 2 * u); };
    this.time += dt;
    let open = 1, wave = 0;
    if ((this.blinkAt -= dt) < -0.16) this.blinkAt = 2.2 + Math.random() * 3.3;
    if (this.blinkAt < 0 && !still) open = Math.abs(-this.blinkAt / 0.08 - 1);
    if (this.woke !== undefined) {
      open = ramp(0.6, 0.74, this.woke += dt);
      if (this.woke > 0.85) { this.woke = undefined; this.wave(); }
    }
    if (this.falling) open = 0;
    if (this.waving !== undefined) {
      const t = (this.waving += dt);
      wave = ramp(0, 0.22, t) * (1 - ramp(1.0, 1.2, t));
      if (t > 1.2) this.waving = undefined;
    }
    this.lids = ease(this.lids, this.asleep ? 1 : 0, 0.12);
    open *= 1 - this.lids;
    this.jelly.chase(0, dt);
    this.perk.chase(this.mode === "listening" ? 1 : 0, dt);
    this.thinking = ease(this.thinking, this.mode === "thinking" ? 1 : 0, 0.1);
    this.speaking = ease(this.speaking, this.mode === "speaking" ? 1 : 0, 0.06);
    // Scripted loudness: syllables, with pauses between phrases.
    const t = this.time, talk = Math.max(0, Math.sin(t * 17) * 0.5 + 0.5) * (Math.sin(t * 2.3) > -0.7 ? 1 : 0.1);
    this.loud = ease(this.loud, this.mode === "speaking" ? 0.25 + 0.6 * talk : this.mode === "listening" ? 0.5 * talk : 0, 0.045);
    const aim = this.look ?? pointer, dx = aim.x - this.at.x, dy = this.at.y - aim.y;
    const far = Math.max(Math.hypot(dx, dy), 1), pull = this.asleep ? 0 : Math.min(far / 260, 1), calm = 1 - this.thinking;
    this.gaze.x = ease(this.gaze.x, dx / far * pull, 0.07);
    this.gaze.y = ease(this.gaze.y, dy / far * pull, 0.07);
    if (!this.kitchen) return;
    // Steps of 128, so that flying from large to small is not a new canvas for every frame.
    const side = Math.min(Math.ceil(this.at.size * Math.min(devicePixelRatio, 2) / 128) * 128, largest);
    if (this.canvas.width !== side) this.canvas.width = this.canvas.height = side;
    render(this.kitchen, this.paper, side, {
      time: still ? 0.4 : t, level: still ? 0 : this.loud, thinking: this.thinking, speaking: this.speaking,
      squish: still ? 0 : Math.min(Math.max(this.jelly.value, -0.45), 0.6), body: 1, open, wave: still ? 0 : wave, perk: still ? 0 : this.perk.value,
      gaze: [this.gaze.x * calm, this.gaze.y * calm],
    });
    if (!this.live) this.canvas.classList.add("live"), this.live = true;
  }
}
