// Angular 20 emits LCOV paths under its temporary test output directory.
// Preserve coverage counts and map only paths that resolve to real source files.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const report = path.join(root, 'coverage/lcov.info');
let count = 0;
const normalized = fs.readFileSync(report, 'utf8').replace(/^SF:(.+)$/gm, (_, raw) => {
  const source = raw.trim().replace(/\\/g, '/').replace(/^.*?dist\/test-out\/[^/]+\/(src\/)/, '$1');
  const absolute = path.resolve(root, source);
  if (!source.startsWith('src/') || !absolute.startsWith(root + path.sep) || !fs.existsSync(absolute)) {
    throw new Error('Unresolved coverage source: ' + source);
  }
  count++;
  return 'SF:' + source;
});
if (!count) throw new Error('LCOV contains no source records');
fs.writeFileSync(report, normalized);
console.log('Validated LCOV source paths: ' + count);
