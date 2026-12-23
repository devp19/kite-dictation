"""The film's sound: "Inventing Flight" by Bryan Teoh (FreePD, CC0) cut on its own phrases, Kite's own sounds from site/sound.js, and air.
Usage: uv run --with numpy sound.py <music.mp3> <folder with the effects> <hyperframes project>"""
import json, pathlib, subprocess, sys
import numpy as np

music, folder, out = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]) / "assets"
rate, long = 48000, 47.4
site = pathlib.Path(__file__).resolve().parents[2] / "site" / "sound.js"
out.mkdir(parents=True, exist_ok=True)


def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "2", "-ar", str(rate), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2).copy()


def bar(n, b=0):
    return 0.1054 + (n * 4 + b) * 0.413778


def at(t):
    return int(t * rate)


# Kite's sounds, made by the site's own code
script = f"""globalThis.document={{addEventListener(){{}}}};const m=await import({json.dumps(site.as_uri())});
const o={{}};for(const n in m.recipes)for(const p of [1,.955,1.04])o[n+p]=[...m.samples(m.recipes[n],p,{rate})];process.stdout.write(JSON.stringify(o));"""
own = {k: np.array(v, np.float32) for k, v in json.loads(subprocess.run(["node", "--input-type=module", "-e", script], capture_output=True, check=True, text=True).stdout).items()}
air = {name: read(folder / f"{name}.mp3") for name in ("whoosh", "whoosh-short", "whoosh-cinematic", "impact-bass-1", "impact-bass-2", "pop", "riser", "sparkle")}
effects, turn = np.zeros((at(long), 2)), 0


def faster(sound, speed):
    x = np.arange(0, len(sound) - 1, speed)
    return np.stack([np.interp(x, np.arange(len(sound)), sound[:, c]) for c in (0, 1)], 1)


def put(sound, when, loud, side=0.0, peak=False, speed=1.0):
    """Side is -1 (left) to 1. With `peak` its loudest moment lands on `when`."""
    if sound.ndim == 1:
        sound = np.stack([sound, sound], 1)
    if speed != 1:
        sound = faster(sound, speed)
    sound = sound / np.abs(sound).max() * loud
    start = at(when) - (int(np.abs(sound).max(1).argmax()) if peak else 0)
    cut = max(0, -start)
    piece = sound[cut:cut + len(effects) - max(start, 0)]
    effects[max(start, 0):max(start, 0) + len(piece)] += piece * [1 - max(side, 0), 1 + min(side, 0)]


def hit(when, level, name="impact-bass-1", speed=1.0):
    """A deep one, straight on its peak, so that it doesn't give itself away. `level` in dB over its first tenth of a second."""
    sound = faster(air[name], speed)
    top = int(np.abs(sound).max(1).argmax())
    sound = sound[max(0, top - at(0.012)):].copy()
    sound[:at(0.008)] *= np.linspace(0, 1, at(0.008))[:, None]
    sound *= np.exp(-np.arange(len(sound)) / rate / 0.45)[:, None]
    now = np.sqrt((sound[:4800] ** 2).mean())
    put(sound, when, np.abs(sound).max() * 10 ** (level / 20) / now)


def kite(name, when, loud=0.4, side=0.0, speed=1.0):
    global turn
    put(own[name + ["1", "0.955", "1.04"][turn % 3]], when + 0.015, loud * 1.6, side, speed=speed)
    turn += 1


def rush(end, long, loud, speed=1.0):
    """Air drawn in: a whoosh backwards, loudest at `end` and then gone."""
    sound = faster(air["whoosh-cinematic"], speed)
    top = int(np.abs(sound).max(1).argmax())
    sound = sound[top:top + at(long)][::-1].copy()
    sound *= np.linspace(0, 1, len(sound))[:, None] ** 1.5
    put(sound, end - len(sound) / rate, loud)


def climb(end, long, loud, speed=1.0):
    sound = faster(air["riser"], speed)
    top = int(np.abs(sound).max(1).argmax())
    sound = sound[max(0, top - at(long)):top].copy()
    sound *= np.linspace(0, 1, len(sound))[:, None] ** 1.2
    put(sound, end - len(sound) / rate, loud)


# The page: three pokes, a chase, the glass
for i, (b, loud) in enumerate([(0, 0.42), (2, 0.46), (3, 0.56)]):
    kite("tap", bar(1, b), 0.3, .1)
    kite("poke", bar(1, b), loud, .05, [1, 1.06, 1.14][i])
kite("catch", bar(2, 0.2), 0.26, .1, 0.7)
for i, (b, side) in enumerate([(1, .5), (1.9, .5), (2.7, 0), (3.4, -.6)]):
    put(air["whoosh-short"], bar(2, b), 0.2, side, True, [1.25, 1.05, 1.35, 1.12][i])
put(air["whoosh-short"], bar(3) + 0.05, 0.3, 0, True, 0.8)
hit(bar(3, 0.5), -13, speed=1.25)
kite("lid", bar(3, 0.5), 0.6)
climb(bar(4), 1.35, 0.34)
# Out
hit(bar(4), -8.5, "impact-bass-2")
put(air["pop"], bar(4), 0.6, 0, True, 0.72)
put(air["whoosh-cinematic"], bar(4, 1.6), 0.34, 0, True, 1.15)
put(air["whoosh"], bar(4, 3.4), 0.2, .3, True, 0.9)
kite("tap", bar(5), 0.42, -.2)
kite("lid", bar(5, 1.6), 0.62, .1)
kite("rattle", bar(5, 1.7), 0.1, 0)
kite("down", bar(6), 0.72, -.4)
# Words: a tick for each, going up
for i in range(29):
    kite("tap", bar(6) + 0.03 + i * 0.0815, 0.15 + 0.004 * i, [-.4, .3, 0, .5, -.2][i % 5], 0.8 + i * 0.022)
kite("up", bar(7, 0.8), 0.6, -.4)
rush(bar(7, 3), 1.0, 0.55, 0.9)
kite("catch", bar(7, 3), 0.3, 0, 0.6)
# And out, as it was meant
hit(bar(8), -8, "impact-bass-2")
put(air["whoosh"], bar(8) + 0.05, 0.3, -.1, True, 0.8)
for i in range(3):
    hit(bar(8, 2 + 2 * i), -14, speed=1.5 + i * 0.14)
    kite("down", bar(8, 2 + 2 * i), 0.5, -.15, 1 + i * 0.06)
for i in range(6):
    kite("tap", bar(8, 0.5) + i * 0.05, 0.14, [.3, -.2, .1][i % 3], 0.7)
for i, (n, b) in enumerate([(11, 0), (11, 2), (12, 0)]):
    put(air["whoosh"], bar(n, b), 0.36, [-.2, .2, 0][i], True, [0.95, 1.12, 0.85][i])
kite("catch", bar(11, 0.8), 0.42, .1)
kite("catch", bar(11, 2.8), 0.42, .1, 1.08)
for i in range(6):
    kite("tap", bar(12, 1) + i * 0.18, 0.18, -.4)
for i in (0, 1):
    put(air["pop"], bar(13, i), 0.2, .1 + i * .3, True, 1.25 + i * 0.12)
    kite("down", bar(13, i) + 0.83, 0.44, i * .4)
kite("poke", bar(14) + 0.36, 0.36, -.5)
put(air["whoosh-cinematic"], bar(15) - 0.03, 0.4, 0, True, 1.4)
# The wall
kite("tap", bar(15, 1.7), 0.4, -.5)
kite("rattle", bar(15, 1.75), 0.2, -.5)
kite("tap", bar(15, 2.45), 0.44, -.5)
kite("rattle", bar(15, 2.5), 0.24, -.5)
kite("unplug", bar(16), 0.9, -.4)
hit(bar(16) + 0.02, -12, speed=0.8)
kite("rattle", bar(16) + 0.42, 0.24, -.4)
kite("on", bar(17) - 0.05, 0.4, .3)
kite("poke", bar(17, 2), 0.36, .3)
for i in range(5):
    kite("tap", bar(18) + i * 0.1, 0.3, .3, 1 + i * 0.03)
climb(bar(20), 1.5, 0.4, 1.1)
rush(bar(20), 0.8, 0.4, 1.1)
# Morning
hit(bar(20), -8, "impact-bass-2")
put(air["sparkle"], bar(20, 0.4), 0.14)
for i in range(4):
    put(air["whoosh-short"], bar(20) + 0.1 + i * 0.07, 0.16, [-.6, .6, -.6, .6][i], True, 1 + i * 0.09)
for i in (0, 1):
    hit(bar(20, 2 + 2 * i), -13, speed=1.3)
put(air["whoosh"], bar(21, 1.8), 0.22, 0, True, 1.2)
kite("lid", bar(21, 1) + 0.7, 0.4)
rush(bar(23), 1.25, 0.5, 1.0)
for i in range(4):
    kite("catch", bar(22, 1) + 0.5 + i * 0.07, 0.24, 0, 0.8 + i * 0.12)
# Home
hit(bar(23), -9, "impact-bass-2", 1.1)
put(air["pop"], bar(23) + 0.05, 0.5, 0, True, 0.6)
kite("lid", bar(23, 2), 0.7)
kite("catch", bar(24, 2.4), 0.3)
kite("down", bar(25, 2), 0.72, .1)
kite("up", bar(25, 2.6), 0.55, .1)
kite("catch", bar(26), 0.24, .1)
kite("poke", bar(27), 0.55, .2)
put(air["whoosh-short"], bar(27) + 0.12, 0.16, .5, True, 1.2)

# The music, in the film's order: (from bar, to bar, bar of the music)
whole, bed, seam = read(music), np.zeros((at(long), 2)), at(0.03)
for a, b, m in [(0, 7.62, 0), (8, 16, 20), (16.02, 20, 52), (20, 29, 36)]:
    start, stop = at(bar(a)) if a else 0, min(at(bar(b)), len(bed))
    first = at(bar(m + a % 1)) if a else 0
    piece = whole[first:first + stop - start + seam].copy()
    piece[:seam if a else 1] *= np.linspace(0, 1, seam if a else 1)[:, None]
    piece[-seam:] *= np.linspace(1, 0, seam)[:, None]
    piece = piece[:len(bed) - start]
    bed[start:start + len(piece)] += piece


def gain(points):
    t, v = zip(*points)
    return np.interp(np.arange(len(bed)) / rate, t, v)[:, None]


def muffled(sound, cut):
    """Low-pass whose corner follows `cut` (Hz, one value a sample)."""
    y, out_, k = np.zeros(2), np.empty_like(sound), 1 - np.exp(-2 * np.pi * cut / rate)
    z = np.zeros(2)
    for i in range(len(sound)):
        y += k[i] * (sound[i] - y)
        z += k[i] * (y - z)
        out_[i] = z
    return out_


# She breathes in and it goes quiet. The plug comes out and the music winds down, then plays on from inside the Mac.
stop, down = at(bar(16)), at(0.5)
source = whole[at(bar(28)):at(bar(28)) + down + 10]
place = np.cumsum(np.linspace(1, 0, down) ** 1.3).astype(int)
bed[stop:stop + down] = source[np.minimum(place, len(source) - 1)] * np.linspace(1, 0.2, down)[:, None]
bed[stop + down:at(bar(17))] = 0
a, b = at(bar(17)), at(bar(20))
bed[a:b] = muffled(bed[a:b], np.geomspace(500, 9000, b - a))
bed *= gain([(0, 1.7), (bar(3), 1.7), (bar(4) - 0.02, 1.0), (bar(4), 1), (bar(7, 0.9), 1), (bar(7, 2.4), 0), (bar(8) - 0.01, 0), (bar(8), 1), (bar(16), 1), (bar(17), 1), (bar(17) + .01, 1.5), (bar(19, 2), 1.5), (bar(20) - .02, 0.5), (bar(20), 0.86), (bar(27), 0.86), (long - 0.05, 0), (long, 0)])
bed *= 0.135 / np.sqrt((bed ** 2).mean())
# It makes room for the hits.
hits = np.zeros(len(bed))
for t in (bar(3, 0.5), bar(4), bar(8), bar(20), bar(23)):
    hits[at(t):at(t) + at(0.35)] = np.maximum(hits[at(t):at(t) + at(0.35)], np.linspace(1, 0, at(0.35)))
bed *= (1 - 0.45 * hits)[:, None]
# One file, held just under full scale.
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "2", "-i", "-", "-af", "alimiter=limit=0.8:level=0:attack=3:release=60", "-c:a", "aac", "-b:a", "256k", str(out / "sound.m4a")],
               input=(bed + effects).astype(np.float32).tobytes(), check=True)


def level(x):
    return 20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9)


for name, t in [("poke", bar(1)), ("glass", bar(3, .5)), ("out", bar(4)), ("key", bar(6)), ("silence", bar(7, 3.2)), ("meant", bar(8)), ("two", bar(9)), ("name", bar(13) + .83), ("unplug", bar(16)), ("dark", bar(16, 2)), ("typed", bar(18)), ("morning", bar(20)), ("home", bar(23)), ("press", bar(25, 2)), ("poke back", bar(27))]:
    s = slice(at(t), at(t) + 4800)
    print(f"{name:10} {t:5.2f}s  music {level(bed[s]):6.1f}  effects {level(effects[s]):6.1f}")
