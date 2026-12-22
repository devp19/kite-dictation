"""Scores engine output against the sets. Usage: score.py sets.jsonl out1.jsonl [out2.jsonl ...] [--errors]
Text is normalised with OpenAI's Whisper English normaliser (as the Open ASR leaderboard does): lower case, no punctuation,
no uh/um, contractions and numbers in one form, British and American spelling alike. WER is all errors / all words.
A name counts as heard when it appears as whole words, ignoring case and punctuation. "false" = names on the pretend screen that were written but not said."""
import json, re, sys
from pathlib import Path
import jiwer
from whisper_normalizer.english import EnglishTextNormalizer

norm = EnglishTextNormalizer()
plain = lambda s: " " + " ".join(re.sub(r"[^\w]+", " ", s.lower().replace("'s", "")).split()) + " "
files = [a for a in sys.argv[1:] if a[0] != "-"]
clips = {(r["set"], r["id"]): r for r in map(json.loads, open(files[0]))}
sets = list(dict.fromkeys(k[0] for k in clips))
print(f"{'':34}" + "".join(f"{s:>12}" for s in sets) + f"{'names':>14}{'false':>7}{'say names':>12}{'false':>7}{'ms/clip':>9}")
for f in files[1:]:
    rows = [json.loads(l) for l in open(f) if l.startswith("{")]
    cells = {}
    hit, false = {}, {}
    for s in sets:
        pairs = [(clips[s, r["id"]], r["text"]) for r in rows if r["set"] == s]
        if not pairs: continue
        refs, hyps = [norm(c["ref"]) for c, _ in pairs], [norm(t) for _, t in pairs]
        keep = [i for i, r in enumerate(refs) if r]
        cells[s] = 100 * jiwer.wer([refs[i] for i in keep], [hyps[i] for i in keep]), len(pairs)
        said = [(plain(t) in plain(h), t, c, h) for c, h in pairs for t in c["terms"]]
        if said: hit[s] = sum(x[0] for x in said), len(said)
        false[s] = sum(plain(v) in plain(h) and plain(v) not in plain(c["ref"]) for c, h in pairs for v in c["vocab"])
        if "--errors" in sys.argv:
            for ok, t, c, h in said:
                if not ok: print("  missed", t, "|", h[:160])
    line = "".join(f"{cells[s][0]:11.2f}{' ' if cells[s][1] == sum(k[0] == s for k in clips) else '*'}" if s in cells else f"{'':12}" for s in sets)
    for s, w in (("earnings", 14), ("say-jargon", 12)):
        line += f"{'%d/%d' % hit[s]:>{w}}{false[s]:7}" if s in hit else " " * (w + 7)
    print(f"{Path(f).stem:34}{line}{sorted(r['ms'] for r in rows)[len(rows) // 2]:9.0f}")
