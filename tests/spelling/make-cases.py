"""Makes cases.tsv: has the voices of macOS say said.tsv and unsaid.tsv into files (nothing is played) and
Apple's recogniser write down what it hears. python3 -I make-cases.py <empty folder> [heard.tsv from before]

said.tsv    set, term, how to say it if a voice would not know, a sentence with it
unsaid.tsv  set, term on screen, a sentence that sounds a little like it but does not mean it
cases.tsv   + or -, set, term, heard, wanted, words the recogniser was unsure of
Sets: tune was tuned on; held was kept back, then looked at once; fresh was made after that and never tuned on."""
import re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

here, out = Path(__file__).parent, Path(sys.argv[1]).resolve()
rows = lambda p: [l.split("\t") for l in Path(p).read_text().splitlines()]
voices = ["Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa"]
said, unsaid = rows(here / "said.tsv"), rows(here / "unsaid.tsv")

lines = {f"s{i}-{k}": (voices[(i + 2 * k) % 6], s.replace(t, say or t)) for i, (_, t, say, s) in enumerate(said) for k in range(3)}
lines |= {f"u{i}": (voices[i % 6], s) for i, (_, _, s) in enumerate(unsaid)}
if len(sys.argv) > 2:
    heard = rows(sys.argv[2])
else:
    say = lambda k: subprocess.run(["say", "-v", lines[k][0], "-o", out / f"{k}.wav", "--data-format=LEI16@22050", lines[k][1]], check=True)
    with ThreadPoolExecutor(8) as pool: list(pool.map(say, lines))
    (out / "list.tsv").write_text("".join(f"{k}\t{out / k}.wav\n" for k in lines))
    subprocess.run(["swiftc", "-O", "-parse-as-library", "-o", out / "hear", here / "hear.swift"], check=True)
    text = subprocess.run([out / "hear", out / "list.tsv"], check=True, capture_output=True, text=True).stdout
    (out / "heard.tsv").write_text(text)
    heard = rows(out / "heard.tsv")

plain = lambda w: re.sub(r"[^\w']", "", w.lower())
cases, seen, right, lost = [], set(), 0, 0
for key, text, unsure in heard:
    if key[0] == "u":
        part, term, _ = unsaid[int(key[1:])]
        cases.append(("-", part, term, text, text, unsure))
        continue
    part, term, _, sentence = said[int(key[1:].split("-")[0])]
    if term in text: right += 1; continue
    # What stands between the words before and after the term is what was made of it.
    before, after = ([plain(w) for w in s.split()] for s in sentence.split(term, 1))
    words = text.split()
    n = [plain(w) for w in words]
    start, end = len(before), len(n) - len(after)
    if n[:start] != before or n[end:] != after or not 0 < end - start < 6: lost += 1; continue
    middle = " ".join(words[start:end])
    if (term, plain(middle)) in seen: continue
    seen.add((term, plain(middle)))
    wanted = " ".join(words[:start] + [term + re.search(r"[^\w]*$", middle).group()] + words[end:])
    cases.append(("+", part, term, text, wanted, unsure))
(here / "cases.tsv").write_text("".join("\t".join(c) + "\n" for c in cases))
print(f"{len(cases)} cases; {right} were heard right, {lost} left out because the words around the term were misheard too")
