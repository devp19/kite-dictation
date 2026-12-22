// Everything on the page that can be pressed: it goes down at once, springs back up, and clicks. The look is .press in style.css.
import { sound } from "./sound.js";

const held = new Map();                        // what is down, and whether it was heard going down
const find = (e) => e.target instanceof Element ? e.target.closest(".press:not([disabled])") : null;

export function push(block, loud = true) {
  if (!block || held.has(block)) return;
  held.set(block, loud);
  block.classList.add("down");
  if (loud) sound.play("down");
  if (block.classList.contains("blue")) spark(block);
}

export function lift(block) {
  if (!held.has(block)) return;
  if (held.get(block) && !block.dataset.sound) sound.play("up");
  held.delete(block);
  block.classList.remove("down");
}

/** Three short lines jump off the corner. */
function spark(block) {
  block.querySelector(".sparks")?.remove();
  const sparks = document.createElement("i");
  sparks.className = "sparks";
  sparks.append(...[1, 2, 3].map(() => document.createElement("b")));
  block.append(sparks);
  setTimeout(() => sparks.remove(), 400);
}

addEventListener("pointerdown", (e) => {
  const block = find(e);
  if (!block || e.button) return;
  // A finger may be about to scroll, so its press stays silent until it turns out to be one.
  push(block, e.pointerType !== "touch" || block.id === "key");
  if (e.pointerType === "touch") held.set(block, block.id === "key");
});
const all = () => { for (const block of [...held.keys()]) if (block.id !== "key") lift(block); };
for (const kind of ["pointerup", "pointercancel", "blur"]) addEventListener(kind, all);
addEventListener("dragstart", (e) => { if (find(e)) e.preventDefault(); });
addEventListener("click", (e) => {
  const block = find(e);
  if (block && e.pointerType === "touch" && block.id !== "key" && !block.dataset.sound) sound.play("down"), setTimeout(() => sound.play("up"), 60);
});
addEventListener("keydown", (e) => {
  const block = find(e);
  if (block && !e.repeat && block.id !== "key" && (e.key === "Enter" || e.key === " " && !block.matches("a"))) push(block);
});
addEventListener("keyup", all);
