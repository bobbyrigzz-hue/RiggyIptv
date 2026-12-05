'use strict';
/*
 * Samsung TVs from 2018 (Tizen 4.0) run Chromium 56; checking against 53 (as for LG) leaves margin. This fails the build if the app uses language or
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

const config = read('config.xml');
const attr = (re) => (re.exec(config) || [])[1];
const version = attr(/<widget[^>]*\sversion="([^"]+)"/);
const pkg = attr(/package="([^"]+)"/);
const appId = attr(/<tizen:application[^>]*\sid="([^"]+)"/);
const icon = attr(/<icon src="([^"]+)"/);
if (!/^\d+\.\d+\.\d+$/.test(version || '')) problems.push('config.xml: version must look like 1.0.0');
if (!/^[A-Za-z0-9]{10}$/.test(pkg || '')) problems.push('config.xml: package must be 10 letters/digits');
if (appId !== pkg + '.RiggyIPTV') problems.push('config.xml: application id must be <package>.RiggyIPTV');
if (!/<name>RiggyIPTV<\/name>/.test(config)) problems.push('config.xml: name must be RiggyIPTV (the Seller Office title)');
const shown = /R\.version = '([^']+)'/.exec(read('js/main.js'));
if (!shown || shown[1] !== version) problems.push('js/main.js: R.version does not match config.xml');

function pngSize(file) {
  const b = fs.readFileSync(file);
  return `${b.readUInt32BE(16)}x${b.readUInt32BE(20)}`;
}
[[path.join(app, icon || 'missing'), '512x423'], [path.join(app, 'img/logo.png'), '256x256']].forEach(([file, want]) => {
  if (!fs.existsSync(file)) { problems.push(`${file} is missing`); return; }
  if (pngSize(file) !== want) problems.push(`${file} is ${pngSize(file)}, expected ${want}`);
});
fs.readdirSync(path.join(app, '../store')).filter((f) => f.startsWith('screenshot')).forEach((f) => {
  const size = fs.statSync(path.join(app, '../store', f)).size;
  if (size > 500 * 1024) problems.push(`store/${f} is over 500 kB (Samsung's limit)`);
});

if (problems.length) {
  console.error(problems.join('\n'));
  process.exit(1);
}
console.log(`OK: ${present.length} scripts parse as ES2016; styles, manifest and artwork pass.`);
