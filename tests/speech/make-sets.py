"""Cuts the recordings that run.sh plays. Usage: make-sets.py <downloads folder> <out folder>"""
import io, json, random, subprocess, sys
from pathlib import Path
import numpy as np, pyarrow.parquet as pq, soundfile as sf, soxr

src, out = Path(sys.argv[1]), Path(sys.argv[2])
rows = []

def add(set_, id_, audio, rate, ref, terms=(), vocab=()):
    path = out / set_ / f"{id_}.wav"
    path.parent.mkdir(parents=True, exist_ok=True)
    if audio.ndim > 1: audio = audio.mean(axis=1)
    if rate != 16000: audio = soxr.resample(audio, rate, 16000)
    sf.write(path, audio, 16000, subtype="PCM_16")
    rows.append(dict(set=set_, id=id_, wav=str(path), ref=ref, terms=list(terms), vocab=list(vocab), seconds=round(len(audio) / 16000, 2)))

def pick(items, n): return random.Random(1).sample(items, min(n, len(items)))

for name, part in [("ls-clean", "test-clean"), ("ls-other", "test-other")]:
    lines = [(f.parent, *l.split(" ", 1)) for f in sorted((src / name).rglob("*.trans.txt")) for l in f.read_text().splitlines()]
    for folder, id_, text in pick(lines, 150):
        add(name, id_, *sf.read(folder / f"{id_}.flac"), text)

ami = [r for r in pq.read_table(src / "ami/test0.parquet").to_pylist() if 4 <= r["end_time"] - r["begin_time"] <= 25]
for r in pick(ami, 150): add("ami", r["audio_id"], *sf.read(io.BytesIO(r["audio"]["bytes"])), r["text"])

edacc = []
for i, r in enumerate(pq.read_table(src / "edacc/test4.parquet").to_pylist()):
    if "<" in r["text"]: continue  # laughter, overlap and foreign words are tagged; keep clean speech only
    audio, rate = sf.read(io.BytesIO(r["audio"]["bytes"]))
    if 4 <= len(audio) / rate <= 25: edacc.append((f"{i:04}-{r['accent'].split()[0]}", audio, rate, r["text"]))
for r in pick(edacc, 120): add("edacc", *r)

calls = [r for r in pq.read_table(src / "ctxe22/test.parquet").to_pylist() if not r["is_flagged"] and "inaudible" not in r["text"].lower()]
for r in pick(calls, 200):
    add("earnings", r["file_id"], *sf.read(io.BytesIO(r["audio"]["bytes"])), r["text"], r["dictionary"], r["keywords"])

# Made-up sentences read by the Mac's own voices: only good for names and jargon, not for judging accuracy on people.
jargon = [l.split("|") for l in (Path(__file__).parent / "jargon.txt").read_text().splitlines() if l and l[0] != "#"]
decoys = "Inbox Sidebar Preview Settings Archive Marcus Priya Dashboard Quarterly Invoice Berlin Terminal Workspace Drafts Notion Linear Slack Changelog Roadmap Onboarding".split()
everything = [t.strip() for _, terms in jargon for t in terms.split(",")]
for i, (text, terms) in enumerate(jargon):
    voice = ["Samantha", "Daniel", "Karen", "Rishi", "Moira"][i % 5]
    aiff = out / "tmp.aiff"
    subprocess.run(["say", "-v", voice, "-o", aiff, text], check=True)
    mine = [t.strip() for t in terms.split(",")]
    # What a screen would offer: the right words, 20 other names, 20 everyday ones.
    vocab = mine + pick([t for t in everything if t not in mine], 20) + decoys
    random.Random(i).shuffle(vocab)
    add("say-jargon", f"{i:02}-{voice}", *sf.read(aiff), text, mine, vocab)
aiff.unlink()

# One long dictation out of short ones, to see that nothing is lost.
parts = [r for r in rows if r["set"] == "ls-clean"][20:100]
audio = np.concatenate([np.append(sf.read(r["wav"])[0], np.zeros(4800)) for r in parts])
add("ten-minutes", "ten", audio, 16000, " ".join(r["ref"] for r in parts))

(out / "sets.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
for s in dict.fromkeys(r["set"] for r in rows):
    mine = [r for r in rows if r["set"] == s]
    print(s, len(mine), "clips", round(sum(r["seconds"] for r in mine) / 60, 1), "min", sum(len(r["ref"].split()) for r in mine), "words", sum(len(r["terms"]) for r in mine), "terms")
