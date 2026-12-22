// The dock at the bottom of the Mac: icons grow under the pointer, bounce when an app opens, and keep a dot while it runs.
import { reduced } from "./kite.js";

/** Brings a .dock to life. Returns open(name): call it when the app with that data-app comes up. */
export function wake(dock) {
  const icons = [...dock.querySelectorAll(".app")], near = icons.map(() => 0);
  const reach = 2.6;                           // how many icons away the pointer is still felt
  let pointer = null, running = false, last = 0;

  function tick(now) {
    const dt = Math.min((now - last) / 1000, 0.04), box = dock.getBoundingClientRect();
    last = now;
    // Distances are measured on the dock at rest, or the icons would run away from the pointer that grows them.
    const gap = parseFloat(getComputedStyle(dock).columnGap);
    const size = parseFloat(getComputedStyle(dock).height) * (42 / 54), step = size + gap;
    const start = box.left + box.width / 2 - (icons.length * step - gap) / 2, end = pointer === null ? 0 : pointer - start;
    let moving = false;
    icons.forEach((icon, i) => {
      const away = Math.abs(end - (i * step + size / 2)) / step;
      const goal = pointer === null || away > reach ? 0 : (1 + Math.cos(Math.PI * away / reach)) / 2;
      near[i] += (goal - near[i]) * (1 - Math.exp(-dt / 0.055));
      if (Math.abs(goal - near[i]) < 0.002) near[i] = goal; else moving = true;
      icon.style.setProperty("--near", near[i].toFixed(3));
    });
    running = moving;
    if (moving) requestAnimationFrame(tick);
  }
  function move(x) {
    pointer = x;
    if (running) return;
    running = true;
    last = performance.now();
    requestAnimationFrame(tick);
  }
  dock.addEventListener("pointermove", (e) => { if (e.pointerType === "mouse" && !reduced.matches) move(e.clientX); });
  dock.addEventListener("pointerleave", () => move(null));
  for (const icon of icons) icon.addEventListener("animationend", () => icon.classList.remove("bounce"));

  return function open(name) {
    const icon = icons.find((each) => each.dataset.app === name);
    if (!icon) return;
    if (!icon.classList.contains("running") && !reduced.matches) icon.classList.add("bounce");
    icon.classList.add("running");
  };
}
