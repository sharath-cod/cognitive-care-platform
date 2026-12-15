// Validates every ```mermaid block in the given Markdown files with the real Mermaid parser.
//   cd scripts/check_mermaid && npm install && node check.mjs ../../docs/*.md ../../README.md
import { JSDOM } from 'jsdom';
import fs from 'node:fs';
const dom = new JSDOM('<!doctype html><html><body></body></html>');
globalThis.window = dom.window; globalThis.document = dom.window.document;
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });
const mermaid = (await import('mermaid')).default;
const files = process.argv.slice(2);
let n = 0, bad = 0;
for (const f of files) {
  const text = fs.readFileSync(f, 'utf8');
  for (const m of text.matchAll(/```mermaid\n([\s\S]*?)```/g)) {
    n++;
    try { await mermaid.parse(m[1]); console.log('OK  ', f.split('/').slice(-2).join('/'), '-', m[1].trim().split('\n')[0]); }
    catch (e) { bad++; console.log('BAD ', f, '-', m[1].trim().split('\n')[0], '\n    ', String(e.message || e).split('\n').slice(0, 4).join(' | ')); }
  }
}
console.log(`${n} diagrams, ${bad} invalid`);
process.exit(bad ? 1 : 0);
