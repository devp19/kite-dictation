"""The film's sound: "Inventing Flight" by Bryan Teoh (FreePD, CC0) and Kite's own sounds from site/sound.js, each on what causes it.
Usage: uv run --with numpy sound.py <music.mp3> <folder with whoosh.mp3 and whoosh-short.mp3> <hyperframes project>"""
import json, pathlib, subprocess, sys
import numpy as np

music, whooshes, out = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]) / "assets"
rate, long = 48000, 38.2
site = pathlib.Path(__file__).resolve().parents[2] / "site" / "sound.js"
out.mkdir(parents=True, exist_ok=True)


def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "2", "-ar", str(rate), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2).copy()


def bar(n, b=0):
    return 0.1054 + (n * 4 + b) * 0.413778


# Kite's sounds, made by the site's own code
script = f"""globalThis.document={{addEventListener(){{}}}};const m=await import({json.dumps(site.as_uri())});
const o={{}};for(const n in m.recipes)for(const p of [1,.955,1.04])o[n+p]=[...m.samples(m.recipes[n],p,{rate})];process.stdout.write(JSON.stringify(o));"""
own = {k: np.array(v, np.float32) for k, v in json.loads(subprocess.run(["node", "--input-type=module", "-e", script], capture_output=True, check=True, text=True).stdout).items()}
air = {name: read(whooshes / f"{name}.mp3") for name in ("whoosh", "whoosh-short")}
effects, turn = np.zeros((int(rate * long), 2)), 0


def put(sound, when, loud, side=0.0, peak=False, speed=1.0):
    if sound.ndim == 1:
        sound = np.stack([sound, sound], 1)
    if speed != 1:
        x = np.arange(0, len(sound) - 1, speed)
        sound = np.stack([np.interp(x, np.arange(len(sound)), sound[:, c]) for c in (0, 1)], 1)
    sound = sound / np.abs(sound).max() * loud
    at = int(when * rate) - (int(np.abs(sound).max(1).argmax()) if peak else 0)
    cut = max(0, -at)
    piece = sound[cut:cut + len(effects) - max(at, 0)]
    effects[max(at, 0):max(at, 0) + len(piece)] += piece * [1 - max(side, 0), 1 + min(side, 0)]


def kite(name, when, loud=0.4, side=0.0):
    global turn
    put(own[name + ["1", "0.955", "1.04"][turn % 3]], when + 0.02, loud, side)
    turn += 1


for i, (n, b) in enumerate([(2, 0), (2, 2), (3, 0)]):                                    # three dives
    put(air["whoosh-short"], bar(n, b), 0.20, [-.3, .2, .1][i], True, [1.15, 1.0, 1.28][i])
    kite("poke", bar(n, b), 0.5, [-.3, .2, .1][i])
for i, n in enumerate([6, 11, 15, 18]):                                                   # four banks of clouds
    put(air["whoosh"], bar(n) + 0.03, 0.26, 0, True, [0.72, 0.8, 0.66, 0.75][i])
kite("lid", bar(4), 0.5)                                                                 # lands on the sentence
kite("down", bar(6, 2), 0.62, -.3)
kite("up", bar(9), 0.55, -.3)
kite("catch", bar(9, 1), 0.34, .2)
for i in (0, 1):
    kite("catch", bar(13, i), 0.32, .1)                                                   # a name comes off the window ...
    kite("tap", bar(13, i) + 0.92, 0.4, .1)                                               # ... and is set down
kite("poke", bar(14) + 0.4, 0.3, -.3)
kite("tap", bar(15, 2.2), 0.3, -.4)
kite("tap", bar(15, 2.95), 0.34, -.4)
kite("unplug", bar(16), 0.7, -.35)
kite("rattle", bar(16) + 0.42, 0.22, -.3)
kite("poke", bar(16, 3.2), 0.34, .2)
for i in range(5):
    kite("tap", bar(17) + i * 0.09, 0.24, .2)
kite("lid", bar(18, 2), 0.6)                                                             # lands on her name
kite("catch", bar(20), 0.34)

bed = read(music)[:int(rate * long)]
bed *= 0.135 / np.sqrt((bed ** 2).mean())
fade = int(1.7 * rate)
bed[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade))[:, None] ** 2
effects *= 1.7
# One file, held just under full scale.
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "2", "-i", "-", "-af", "alimiter=limit=0.8:level=0:attack=3:release=60", "-c:a", "aac", "-b:a", "256k", str(out / "sound.m4a")],
               input=(bed + effects).astype(np.float32).tobytes(), check=True)
def loud(x): return 20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9)
print("bed %.1f dB, over it at each landing: %s" % (loud(bed), " ".join("%.0f" % (loud(effects[int(t * rate):int(t * rate) + 2400]) - loud(bed[int(t * rate):int(t * rate) + 2400])) for t in (bar(2), bar(4) + .02, bar(6, 2) + .02, bar(9) + .02, bar(16) + .02, bar(18, 2) + .02))))
