'use strict';
/*
 * webOS TV 4.x (2018-19 TVs) runs Chromium 53. This fails the build if the app uses language or
 * layout features that engine doesn't have, and checks the package manifest and artwork sizes.
 * Needs the "acorn" parser: npm install acorn
 */
const fs = require('fs');
const path = require('path');
const acorn = require('acorn');

const app = path.join(__dirname, '../app');
const problems = [];
const read = (p) => fs.readFileSync(path.join(app, p), 'utf8');
const stripComments = (s) => s.replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, ' '));

const JS_BANNED = [
  [/Object\.(entries|values|fromEntries|getOwnPropertyDescriptors)\b/, 'Object.entries/values'],
  [/\.(padStart|padEnd|trimStart|trimEnd|replaceAll|flatMap|matchAll)\(/, 'newer string/array method'],
  [/\.(finally|allSettled)\(/, 'newer Promise method'],
  [/\.(append|prepend|replaceChildren|toggleAttribute|scrollIntoViewIfNeeded)\(/, 'newer DOM method'],
  [/\.closest\([^)]*\)\?/, 'optional chaining'],
  [/\b(AbortController|ResizeObserver|IntersectionObserver|queueMicrotask|globalThis\.(?!crypto))/, 'newer browser API'],
  [/innerHTML|insertAdjacentHTML|document\.write|\beval\(|new Function\(/, 'unsafe HTML or code insertion']
];
const CSS_BANNED = [
  [/display:\s*(inline-)?grid|grid-template/, 'CSS grid'],
  [/(^|[;{\s])(row-|column-)?gap\s*:/, 'flex gap'],
  [/aspect-ratio\s*:|(^|[;{\s])inset\s*:/, 'aspect-ratio / inset'],
  [/\b(min|max|clamp)\(/, 'CSS min/max/clamp'],
  [/:focus-visible|:focus-within|position:\s*sticky/, 'newer selector or positioning']
];

function scan(file, text, rules) {
  stripComments(text).split('\n').forEach((line, i) => {
    const code = file.endsWith('.js') ? line.replace(/(^|[^:'"])\/\/.*$/, '$1') : line;
    rules.forEach(([re, why]) => { if (re.test(code)) problems.push(`${file}:${i + 1}: ${why}: ${line.trim()}`); });
  });
}

const html = read('index.html');
const scripts = Array.from(html.matchAll(/<script([^>]*)>/g), (m) => m[1]);
if (scripts.some((a) => /type=["']module["']/.test(a))) problems.push('index.html: module scripts do not load from file://');
const listed = scripts.map((a) => (/src="([^"]+)"/.exec(a) || [])[1]).filter(Boolean);
const present = fs.readdirSync(path.join(app, 'js')).filter((f) => f.endsWith('.js')).map((f) => 'js/' + f);
present.forEach((f) => { if (!listed.includes(f)) problems.push(`index.html does not load ${f}`); });

present.forEach((file) => {
  const text = read(file);
  try {
    acorn.parse(text, { ecmaVersion: 2016, sourceType: 'script' });
  } catch (e) {
    problems.push(`${file}: not ES2016: ${e.message}`);
  }
  scan(file, text, JS_BANNED);
});
scan('css/app.css', read('css/app.css'), CSS_BANNED);

const info = JSON.parse(read('appinfo.json'));
['id', 'version', 'vendor', 'type', 'main', 'title', 'icon', 'largeIcon'].forEach((k) => { if (!info[k]) problems.push(`appinfo.json: ${k} is missing`); });
if (!/^\d+\.\d+\.\d+$/.test(info.version)) problems.push('appinfo.json: version must look like 1.0.0');
const shown = /R\.version = '([^']+)'/.exec(read('js/main.js'));
if (!shown || shown[1] !== info.version) problems.push('js/main.js: R.version does not match appinfo.json');

function pngSize(file) {
  const b = fs.readFileSync(file);
  return `${b.readUInt32BE(16)}x${b.readUInt32BE(20)}`;
}
[[path.join(app, info.icon), '80x80'], [path.join(app, info.largeIcon), '130x130'], [path.join(app, info.splashBackground), '1920x1080'],
  [path.join(app, '../store/store-icon-400.png'), '400x400']].forEach(([file, want]) => {
  if (pngSize(file) !== want) problems.push(`${file} is ${pngSize(file)}, expected ${want}`);
});

if (problems.length) {
  console.error(problems.join('\n'));
  process.exit(1);
}
console.log(`OK: ${present.length} scripts parse as ES2016; styles, manifest and artwork pass.`);
