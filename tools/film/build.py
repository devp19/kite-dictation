"""Puts the film together from the site: same windows, same Kite. Usage: build.py <hyperframes project>, after page.mjs"""
import pathlib, re, shutil, sys

here = pathlib.Path(__file__).parent
site, out = here.parents[1] / "site", pathlib.Path(sys.argv[1])
page, kite = (site / "index.html").read_text(), (site / "kite.js").read_text()


def block(start, source=page):
    """The element that opens with `start`, up to its own closing tag."""
    at = source.index(start)
    tag, depth = re.match(r"<(\w+)", start)[1], 0
    for m in re.finditer(rf"<(/?){tag}\b", source[at:]):
        depth += -1 if m[1] else 1
        if not depth:
            return source[at:source.index(">", at + m.end()) + 1]


def heard(m):
    return "".join(f"<span>{re.sub('~(.+?)~', r'<s>\1</s>', w.strip())} </span>" for w in m[1].split("|"))


train = block('<div data-window="train" hidden>').replace(" hidden", "")
parts = {
    "macos.css": re.sub(r"transition:[^;}]*;?|animation:[^;}]*;?", "", (site / "macos.css").read_text()).replace("system-ui", '"Mac UI", system-ui'), "film.css": (here / "film.css").read_text(), "film.js": (here / "film.js").read_text(),
    "symbols": block('<svg class="defs"'), "mail": block('<div class="window compose front">'), "slack": block('<div class="window slack front">'),
    "chat": block('<div class="window messages front">'), "code": block('<div class="window xcode front">'), "train": train, "menubar": block('<div class="menubar"').replace("<b>Mail</b>", "<b>Notes</b>").replace("8:40", "22:10"), "dock": block('<div class="dock"'),
    "vertex": kite.split("const vertex = `")[1].split("`;")[0], "fragment": kite.split("const fragment = `")[1].split("`;")[0],
}
html = re.sub(r"\{\{heard: (.+?)\}\}", heard, (here / "film.html").read_text())
for name, text in parts.items():
    html = html.replace("{{" + name + "}}", text)
(out / "assets" / "fonts").mkdir(parents=True, exist_ok=True)
(out / "index.html").write_text(html)
shutil.copytree(site / "icons", out / "icons", dirs_exist_ok=True)
for picture in ("front", "wallpaper-night"):
    shutil.copy(site / "mac" / f"{picture}.webp", out / "assets")
shutil.copy("/System/Library/Fonts/SFNS.ttf", out / "assets" / "fonts")
