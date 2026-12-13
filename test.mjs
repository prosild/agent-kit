// Unified regression test runner for agent-kit (runs all 7 zero-dependency test suites + per-tool reference sync check).
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = dirname(fileURLToPath(import.meta.url));
const SUITES = [
  'hooks/guard.test.mjs',
  'hooks/pre-push.test.mjs',
  'install.test.mjs',
  'verify.test.mjs',
  'cleanup.test.mjs',
  'update-tools.test.mjs',
  'status.test.mjs',
];

function checkToolDocsSync() {
  const vers = Object.fromEntries(
    readFileSync(join(ROOT, 'tool-versions.txt'), 'utf8')
      .split(/\r?\n/)
      .map((l) => l.trim().split(/\s+/))
      .filter((p) => p.length >= 2)
  );
  const docs = [
    ['claude', 'tools/claude.md'],
    ['codex', 'tools/codex.md'],
    ['agy', 'tools/antigravity.md'],
  ];
  const errs = [];
  for (const [key, rel] of docs) {
    const p = join(ROOT, rel);
    if (!existsSync(p)) { errs.push(`missing ${rel}`); continue; }
    const text = readFileSync(p, 'utf8');
    const lines = text.replace(/\r?\n$/, '').split(/\r?\n/).length;
    if (lines > 80) errs.push(`${rel} exceeds 80-line on-demand budget (${lines} lines)`);
    if (vers[key] && !text.includes(vers[key])) errs.push(`${rel} version header out of sync with tool-versions.txt (${key} ${vers[key]})`);
  }
  return errs;
}

const filter = process.argv[2] ? process.argv[2].toLowerCase() : '';
const targets = filter ? SUITES.filter((s) => s.toLowerCase().includes(filter)) : SUITES;
if (!targets.length && (!filter || !'tools'.includes(filter))) {
  console.error(`No suite matched filter: ${filter}`);
  process.exit(2);
}

let failed = 0;
const tStart = Date.now();
for (const suite of targets) {
  const s0 = Date.now();
  const r = spawnSync(process.execPath, [join(ROOT, suite)], { cwd: ROOT, encoding: 'utf8' });
  const elapsed = ((Date.now() - s0) / 1000).toFixed(1);
  const ok = r.status === 0;
  if (!ok) failed++;
  console.log(`[${ok ? 'PASS' : 'FAIL'}] ${suite} (${elapsed}s)`);
  if (!ok) {
    if (r.stdout) process.stdout.write(r.stdout);
    if (r.stderr) process.stderr.write(r.stderr);
  }
}

if (!filter || 'tools'.includes(filter)) {
  const docErrs = checkToolDocsSync();
  const ok = docErrs.length === 0;
  if (!ok) failed++;
  console.log(`[${ok ? 'PASS' : 'FAIL'}] tools/*.md sync & budget check`);
  for (const e of docErrs) console.error(`  - ${e}`);
}

const totalCount = targets.length + (!filter || 'tools'.includes(filter) ? 1 : 0);
const totalSec = ((Date.now() - tStart) / 1000).toFixed(1);
console.log(failed ? `\nSUITES FAILED: ${failed}/${totalCount} (${totalSec}s)` : `\nALL ${totalCount} SUITES PASSED (${totalSec}s)`);
process.exit(failed ? 1 : 0);
