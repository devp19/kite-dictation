// node write.mjs <eval program> <models> [tune|check|all]: runs writing.mjs through the real session and scores it strictly:
// the words must be the right words. How a number is written, and light punctuation, is free.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { edits, spoken } from './writing.mjs';

const small = { zero: 0, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12, thirteen: 13, fourteen: 14, fifteen: 15, sixteen: 16, seventeen: 17, eighteen: 18, nineteen: 19 };
const tens = { twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, seventy: 70, eighty: 80, ninety: 90 };
const nth = { first: '1st', second: '2nd', third: '3rd', fourth: '4th', fifth: '5th', sixth: '6th', seventh: '7th', eighth: '8th', ninth: '9th', tenth: '10th', eleventh: '11th', twelfth: '12th', thirteenth: '13th', fourteenth: '14th', fifteenth: '15th', twentieth: '20th', thirtieth: '30th' };

/// Words only, in lower case; numbers as digits; a line break is the word "¶".
function words(text) {
  let s = text.normalize('NFC').replace(/[‘’]/g, "'").replace(/[“”«»]/g, '"').toLowerCase().replace(/ *\n */g, ' ¶ ').replace(/¶/g, ' ¶ ')
    .replace(/([$€£])\s?([\d.,]*\d)/g, (_, c, n) => `${n} ${{ $: 'dollars', '€': 'euros', '£': 'pounds' }[c]}`)
    .replace(/(\d),(?=\d{3}\b)/g, '$1').replace(/%/g, ' percent').replace(/(\d)[:](\d)/g, '$1 $2').replace(/\b([ap])\.m\b\.?/g, '$1m').replace(/(\d)([ap]m)\b/g, '$1 $2')
    .replace(/'/g, '').replace(/\bokay\b/g, 'ok').replace(/\bmister\b/g, 'mr').replace(/\bdoctor\b(?= )/g, 'dr').replace(/\be-mail/g, 'email');
  const out = [];
  for (let w of s.split(/\s+/)) {
    w = w.replace(/^[^\p{L}\p{N}¶@#+\-(]+|[^\p{L}\p{N}¶)]+$/gu, '').replace(/^\((?=.)|(?<=.)\)$/g, '');
    if (!/[@/_]|^--/.test(w)) for (const part of w.split(/(?<=\p{L})-(?=\p{L})|[—–]|(?<=\d)-(?=\d)/u)) push(out, part); else push(out, w);
  }
  return out;
}
function push(out, w) {
  if (!w || w === '-') return;
  const last = out.at(-1);
  if (w in tens) { out.push(String(tens[w])); out.tens = out.length; return; } // "twenty", which "five" may follow
  if (w in small) { if (out.tens === out.length && small[w] > 0 && small[w] < 10) out[out.length - 1] = String(+last + small[w]); else out.push(String(small[w])); return; }
  if (w in nth) { if (out.tens === out.length && parseInt(nth[w]) < 10) out[out.length - 1] = last[0] + nth[w]; else out.push(nth[w]); return; }
  out.push(w);
}

/// "[so ]it {works|runs}" -> every sentence it stands for.
function golds(g) {
  const m = g.match(/\[([^[\]{}]*)\]|\{([^[\]{}]*)\}/);
  if (!m) return [g];
  return (m[1] !== undefined ? ['', m[1]] : m[2].split('|')).flatMap((x) => golds(g.slice(0, m.index) + x + g.slice(m.index + m[0].length)));
}

function common(a, b) { // which words of a and b are in their longest common subsequence
  const t = Array.from({ length: a.length + 1 }, () => new Uint16Array(b.length + 1));
  for (let i = a.length - 1; i >= 0; i--) for (let j = b.length - 1; j >= 0; j--) t[i][j] = a[i] === b[j] ? t[i + 1][j + 1] + 1 : Math.max(t[i + 1][j], t[i][j + 1]);
  const ka = new Set(), kb = new Set();
  for (let i = 0, j = 0; i < a.length && j < b.length;) if (a[i] === b[j]) { ka.add(i++); kb.add(j++); } else if (t[i + 1][j] >= t[i][j + 1]) i++; else j++;
  return [ka, kb];
}
const light = new Set('a an the so and well like just ok oh um uh you know that then ¶ anyway please to of'.split(' '));

function dictation(heard, gold, out) {
  const o = words(out), h = new Set(words(heard)), why = [];
  let best;
  for (const g of golds(gold ?? heard)) {
    const w = words(g), [ko, kw] = common(o, w), lost = w.filter((_, i) => !kw.has(i)), extra = o.filter((_, i) => !ko.has(i));
    if (!best || lost.length + extra.length < best.lost.length + best.extra.length) best = { g, n: w.length, lost, extra };
  }
  if (best.lost.length) why.push(`lost: ${best.lost.join(' ')}`);
  if (best.extra.length) why.push(`extra: ${best.extra.join(' ')}`);
  if (/\?$/.test(best.g) && !/\?["”)]?$/.test(out.trim())) why.push('not a question any more');
  if (/[.!?]$/.test(heard) && !/\d\. .*$/.test(best.g.split('¶').at(-1)) && out.trim() && !/[.!?…"”)]$/.test(out.trim())) why.push('no full stop');
  if (/^\p{Lu}/u.test(heard) && /^\p{Ll}/u.test(out.trim())) why.push('no capital');
  if (/^["“].*["”]$/.test(out.trim())) why.push('in quotes');
  if (/\b[1-9](st|nd|rd|th) (is|one|draft|hour|day|page|click|thing)\b/.test(out)) why.push('1st for first');
  return { right: !why.length, why, n: best.n, lost: best.lost.length, invented: best.extra.filter((w) => !h.has(w)).length, meaning: [...best.lost, ...best.extra].some((w) => !light.has(w)) };
}

function rewrite(ask, text, rule, out) {
  const why = [], o = words(out), t = words(text), known = new Set([...t, ...words(ask)]);
  if (rule.is && !golds(rule.is).some((g) => words(g).join(' ') === o.join(' '))) why.push('not the one right answer');
  if (rule.is && /\?$/.test(rule.is) && !/\?$/.test(out)) why.push('not a question');
  if (rule.exact && out !== rule.exact) why.push(`not "${rule.exact}"`);
  for (const r of rule.has ?? []) if (!r.test(out)) why.push(`misses ${r}`);
  for (const r of rule.not ?? []) if (r.test(out)) why.push(`has ${r}`);
  const len = o.length / t.length;
  if (rule.len && (len < rule.len[0] || len > rule.len[1])) why.push(`length x${len.toFixed(2)}`);
  if (/^(sure|here('s| is)|certainly|of course)\b|^(request|text):/i.test(out)) why.push('talks about it');
  const numbers = out.replace(/^\s*\d+[.)] /gm, '').match(/\d+/g) ?? [], had = [...known].join(' ');
  if (!rule.has?.some((r) => r.source.includes('14')) && numbers.some((n) => !had.includes(n))) why.push('made up a number');
  return { right: !why.length, why };
}

const [program, models, set = 'all'] = process.argv.slice(2);
const wanted = ([s]) => set === 'all' || s === set;
const jobs = [
  ...spoken.filter(wanted).map(([, kind, heard, gold]) => ({ kind, show: heard, line: ['write', heard, ''], score: (o) => dictation(heard, gold, o) })),
  ...edits.filter(wanted).map(([, kind, ask, text, rule]) => ({ kind: `rewrite ${kind}`, show: `${ask} <- ${text}`, line: ['write', `Kite, ${ask}`, text], score: (o) => rewrite(ask, text, rule, o) })),
];
const dir = mkdtempSync(join(tmpdir(), 'kite-writing-')), file = join(dir, 'cases.tsv');
writeFileSync(file, jobs.map((j) => j.line.map((s) => s.replace(/\n/g, '\\n')).join('\t')).join('\n') + '\n');
const lines = execFileSync(program, [models, file], { encoding: 'utf8', maxBuffer: 1e8 }).replace(/\n$/, '').split('\n');
rmSync(dir, { recursive: true });
if (lines.length !== jobs.length) throw new Error(`${lines.length} answers to ${jobs.length} cases`);

const kinds = {}, all = { right: 0, n: 0, words: 0, lost: 0, invented: 0, meaning: 0 }, re = { right: 0, n: 0 }, times = [[], []];
jobs.forEach((j, i) => {
  const [ms, escaped] = lines[i].split('\t'), out = JSON.parse(`"${escaped}"`), s = j.score(out), edit = j.line[2] !== '';
  const k = (kinds[j.kind] ??= [0, 0]), t = edit ? re : all;
  k[0] += s.right; k[1]++; t.right += s.right; t.n++; times[+edit].push(+ms);
  if (!edit) { all.words += s.n; all.lost += s.lost; all.invented += s.invented; all.meaning += s.meaning; }
  if (!s.right) console.log(`${j.kind} | ${j.show}\n     -> ${out}\n     [${s.why.join('; ')}]`.replace(/\n(?! {5})/g, ' / '));
});
const at = (t, q) => t.sort((a, b) => a - b)[Math.floor(t.length * q)];
console.log(Object.entries(kinds).map(([k, [a, b]]) => `${k} ${a}/${b}`).join('  '));
console.log(`clean-up ${all.right}/${all.n}, words kept ${(100 - 100 * all.lost / all.words).toFixed(2)}%, words invented ${all.invented}, meaning changed ${all.meaning}, half within ${at(times[0], 0.5)} ms, nine in ten within ${at(times[0], 0.9)} ms`);
console.log(`rewriting ${re.right}/${re.n}, half within ${at(times[1], 0.5)} ms`);
