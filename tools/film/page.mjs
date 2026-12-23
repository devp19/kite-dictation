// Photographs the home page for the film, without the things that move. Usage: page.mjs <hyperframes project> <folder with playwright-core in node_modules> [address]
import { createRequire } from "node:module";
const [out, tools, address = "https://heykite.vercel.app/"] = process.argv.slice(2);
const { chromium } = createRequire(tools + "/")("playwright-core");
const browser = await chromium.launch({ executablePath: process.env.CHROME, args: ["--mute-audio"] });
const page = await browser.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: 1.8, colorScheme: "light" });
await page.goto(address);
await page.waitForTimeout(4000);
const at = (s) => page.evaluate((s) => { const b = document.querySelector(s).getBoundingClientRect(); return [b.left, b.top, b.width, b.height].map((v) => Math.round(v * 1.2)); }, s);
console.log({ kite: await at("#kite canvas"), key: await at("#key"), title: await at("h1"), get: await at(".bar .press") });
const hide = (s) => page.addStyleTag({ content: `${s} { visibility: hidden !important; }` });
await hide("#carry-kite, #carry-kite *, #carry-pill, #sound, #sound *, .says");
await page.screenshot({ path: `${out}/assets/page.png` });
await hide("#carry-key, #carry-key *, .lead, .hint");
await page.screenshot({ path: `${out}/assets/page-end.png` });
await browser.close();
