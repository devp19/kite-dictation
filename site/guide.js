// The steps after the download: open, drag, Done, Open Anyway. Until macOS lets Kite run she can't point at anything herself,
// so the page does it, from a small window that stays on top of the others. After that her own arrows take over.
import { sound } from "./sound.js";

const box = document.querySelector("#install"), guide = box.querySelector(".guide");
const steps = [...guide.querySelectorAll("li")], dots = [...guide.querySelectorAll(".dots i")];
const back = guide.querySelector('[data-to="-1"]'), next = guide.querySelector('[data-to="1"]'), count = guide.querySelector(".count");
let at = 0, float = null;

function show(step, focus = true) {
  at = step;
  steps.forEach((each, i) => each.classList.toggle("now", i === at));
  dots.forEach((each, i) => each.classList.toggle("on", i === at));
  const last = at === steps.length - 1;
  count.textContent = last ? "Done" : `Step ${at + 1} of ${steps.length - 1}`;
  back.disabled = at === 0;
  next.querySelector(".cap").textContent = last ? "Close" : steps[at].dataset.next;
  if (float) float.scrollTo(0, 0);
  if (focus) steps[at].querySelector("h3").focus({ preventScroll: true });
}

function home() {
  float = null;
  box.classList.remove("floating");
  box.prepend(guide);
}

/** Only Chromium has such windows. Everywhere else the steps stay on the page. */
async function lift() {
  try {
    const pip = await window.documentPictureInPicture.requestWindow({ width: 360, height: 480 });
    float = pip;
    pip.document.documentElement.className = "float js";
    pip.document.documentElement.lang = "en";
    pip.document.title = "Getting Kite running";
    for (const sheet of document.querySelectorAll("link[rel=stylesheet]")) {
      const copy = pip.document.createElement("link");
      pip.document.head.append(Object.assign(copy, { rel: "stylesheet", href: sheet.href }));
    }
    pip.document.body.append(guide);
    box.classList.add("floating");
    pip.addEventListener("pagehide", home);
  } catch { /* the steps are on the page already */ }
}

function close() {
  float?.close();
  box.close();
}

export function start() {
  if (box.open) return;
  show(0, false);
  box.showModal();
  steps[0].querySelector("h3").focus();
  lift();
}

for (const b of [back, next]) b.addEventListener("click", () => {
  const to = at + Number(b.dataset.to);
  if (to === steps.length) return close();
  sound.play(to === steps.length - 1 ? "done" : "tap");
  show(to);
});
guide.querySelector(".close").addEventListener("click", close);
box.querySelector(".away button").addEventListener("click", () => float?.close());
box.addEventListener("close", () => float?.close());
