// Regression test for status.ps1 (running headless review/research sessions, read from an injected process list).
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync, mkdirSync, utimesSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
const KIT = dirname(fileURLToPath(import.meta.url));
const IS_WIN = process.platform === 'win32';
const PWSH = IS_WIN ? 'powershell' : 'pwsh';
const PWSH_BASE = IS_WIN ? ['-NoProfile', '-ExecutionPolicy', 'Bypass'] : ['-NoProfile'];
const TMP = mkdtempSync(join(tmpdir(), 'statustest-'));
process.on('exit', () => { try { rmSync(TMP, { recursive: true, force: true }); } catch {} });

const NOW = Date.now();
const ago = (sec) => NOW - sec * 1000;
const touch = (file, sec) => { const t = new Date(ago(sec)); utimesSync(file, t, t); };
const fwd = (p) => p.replace(/\\/g, '/');

// One project with three review tasks.
const P = join(TMP, 'proj'), H = join(P, 'handoff');
mkdirSync(H, { recursive: true });
const task = (stem, title, purpose) => writeFileSync(join(H, `${stem}.md`), `# ${title}\n- 목적: ${purpose}\n- 보고 파일: x\n`);
task('sub-shop-t01-review-1', 'T01 빈틈 검토', '인계 파일을 착수 전에 검토한다.');
task('sub-shop-t02-review-1', 'T02 완료 전 검토', '작업 결과를 수락 전에 검토한다.');
task('sub-shop-t03-research-1', 'T03 조사', '로그를 요약한다.');
// t01 (Antigravity): log written 5 seconds ago, a report left by an earlier run of the same name
writeFileSync(join(H, 'sub-shop-t01-review-1.log'), 'log'); touch(join(H, 'sub-shop-t01-review-1.log'), 5);
writeFileSync(join(H, 'sub-shop-t01-review-1-report.md'), '판정: 중단 | 높음 9\n'); touch(join(H, 'sub-shop-t01-review-1-report.md'), 7200);
// a finished review of another task
writeFileSync(join(H, 'sub-shop-t09-review-1-report.md'), '판정: 진행 가능 | 높음 0 | 중간 1 | 낮음 0\n'); touch(join(H, 'sub-shop-t09-review-1-report.md'), 600);
mkdirSync(join(H, 'sub-shop-t08-review-1'));
writeFileSync(join(H, 'sub-shop-t08-review-1', 'sub-shop-t08-review-1-report.md'), '판정: 수정 후 진행 | 높음 1 | 중간 0 | 낮음 0\n'); touch(join(H, 'sub-shop-t08-review-1', 'sub-shop-t08-review-1-report.md'), 1200);
writeFileSync(join(H, 'sub-shop-t07-review-1-report.md'), '판정: 진행 가능 | 높음 0\n'); touch(join(H, 'sub-shop-t07-review-1-report.md'), 3 * 86400);

const agyCmd = `"C:\\bin\\agy.exe" --model gemini-x-high --mode accept-edits --sandbox --settings ${fwd(H)}/sub-shop-t01-review-1/settings.json -p "Read ${fwd(H)}/sub-shop-t01-review-1.md and follow it."`;
const codexCmd = `"C:\\bin\\codex.exe" exec --ephemeral -m gpt-x -p agentkit-review -C ${fwd(H)}/sub-shop-t02-review-1 "Read ${fwd(H)}/sub-shop-t02-review-1.md and follow it."`;
const claudeCmd = `claude -p --model sonnet --permission-mode dontAsk -- "Read handoff/sub-shop-t03-research-1.md and follow it."`;
const proc = (Id, Parent, Name, Cmd, startSec, CpuMs = 0, Io = 0) => ({ Id, Parent, Name, Cmd, StartMs: ago(startSec), CpuMs, Io });

let n = 0;
function run(first, second, args = [], cwd = TMP) {
  const f = join(TMP, `snap${++n}.json`);
  writeFileSync(f, JSON.stringify({ nowMs: NOW, first, second }));
  const r = spawnSync(PWSH, [...PWSH_BASE, '-File', join(KIT, 'status.ps1'), ...args], { cwd, encoding: 'utf8', env: { ...process.env, AGENTKIT_STATUS_SNAPSHOTS: f } });
  return { status: r.status, out: r.stdout || '', err: r.stderr || '' };
}
const block = (out, stem) => { const i = out.indexOf(stem); if (i < 0) return ''; const j = out.indexOf('\n[', i); return out.slice(i, j < 0 ? out.length : j); };

const cases = [
  ['세션이 없으면 "없음"만 낸다', () => {
    const r = run([proc(10, 1, 'powershell.exe', 'powershell -File x.ps1', 30)], []);
    return r.status === 0 && /실행 중인 검토·조사 세션: 없음/.test(r.out) && !/\[1\]/.test(r.out);
  }],
  ['도구 프로세스만 세고(명령을 감싼 셸·도우미 프로세스 제외) 도구·모델·일·명령을 보여 준다', () => {
    const first = [
      proc(100, 1, 'powershell.exe', `powershell -Command "$null | agy ${agyCmd}"`, 62),
      proc(101, 100, 'agy.exe', agyCmd, 60, 1000, 5000),
      proc(102, 101, 'agy.exe', agyCmd + ' --type=helper', 59, 500, 100000),
      proc(200, 1, 'codex.exe', codexCmd, 700, 2000, 9000),
    ];
    const second = [first[0], proc(101, 100, 'agy.exe', agyCmd, 60, 1010, 5000), proc(102, 101, 'agy.exe', agyCmd, 59, 500, 900000), first[3]];
    const r = run(first, second);
    const a = block(r.out, 'sub-shop-t01-review-1'), c = block(r.out, 'sub-shop-t02-review-1');
    return r.status === 0 && /세션: 2개/.test(r.out)
      && /\| agy gemini-x-high \| PID 101 \| 1분 0초째/.test(a) && /일:\s+T01 빈틈 검토 — 인계 파일을 착수 전에 검토한다\./.test(a)
      && /명령: .*--mode accept-edits --sandbox/.test(a)
      && /\| codex gpt-x \| PID 200 \| 11분 40초째/.test(c) && /일:\s+T02 완료 전 검토/.test(c)
      // codex comes first: sessions are listed oldest first
      && r.out.indexOf('sub-shop-t02-review-1') < r.out.indexOf('sub-shop-t01-review-1');
  }],
  ['움직임: 도우미 프로세스의 입출력까지 합쳐 "움직이는 중", 기록도 움직임도 없으면 "조용함"', () => {
    const first = [proc(101, 1, 'agy.exe', agyCmd, 60, 1000, 5000), proc(102, 101, 'agy.exe', 'agy helper', 59, 500, 100000), proc(200, 1, 'codex.exe', codexCmd, 700, 2000, 9000)];
    const second = [first[0], proc(102, 101, 'agy.exe', 'agy helper', 59, 500, 900000), first[2]];
    const r = run(first, second);
    return /상태: 움직이는 중 \(확인하는 동안 CPU 0초, 입출력 781KB\)/.test(block(r.out, 'sub-shop-t01-review-1'))
      && /상태: 조용함 — 11분 40초 동안 기록이 없음/.test(block(r.out, 'sub-shop-t02-review-1'));
  }],
  ['기록이 방금 있었으면 움직임이 없어도 "진행 중으로 보임", 이전 실행의 보고서는 세지 않는다', () => {
    const first = [proc(101, 1, 'agy.exe', agyCmd, 60, 1000, 5000)];
    const r = run(first, first);
    const a = block(r.out, 'sub-shop-t01-review-1');
    return /기록: 로그 5초 전, 보고서 아직 없음/.test(a) && /상태: 진행 중으로 보임 \(기록이 5초 전/.test(a);
  }],
  ['확인하는 사이 프로세스가 사라졌으면 "방금 끝남"', () => {
    const r = run([proc(200, 1, 'codex.exe', codexCmd, 100)], []);
    return /상태: 방금 끝남/.test(block(r.out, 'sub-shop-t02-review-1'));
  }],
  ['시작 문장이 상대경로면 -Project(또는 그 폴더에서 실행)로 작업 파일을 찾고, 없으면 찾지 못했다고 알린다', () => {
    const first = [proc(300, 1, 'claude.exe', claudeCmd, 20)];
    const withProject = run(first, first, ['-Project', P]);
    const inFolder = run(first, first, [], P);
    const nowhere = run(first, first);
    return /\| claude sonnet \|/.test(withProject.out) && /일:\s+T03 조사 — 로그를 요약한다\./.test(withProject.out)
      && /일:\s+T03 조사/.test(inFolder.out) && /일:\s+작업 파일을 찾지 못함/.test(nowhere.out);
  }],
  ['최근 24시간 보고서: 두 위치를 모두 보고, 실행 중인 세션과 오래된 보고서는 뺀다', () => {
    const r = run([proc(101, 1, 'agy.exe', agyCmd, 60)], [proc(101, 1, 'agy.exe', agyCmd, 60)], ['-Project', P]);
    const tail = r.out.slice(r.out.indexOf('최근 24시간'));
    return /10분 0초 전\s+sub-shop-t09-review-1\s+판정: 진행 가능 \| 높음 0 \| 중간 1 \| 낮음 0/.test(tail)
      && /20분 0초 전\s+sub-shop-t08-review-1\s+판정: 수정 후 진행/.test(tail)
      && !/sub-shop-t07-review-1/.test(tail) && !/sub-shop-t01-review-1/.test(tail);
  }],
  ['-SampleSeconds 0: 움직임을 재지 않고 기록만으로 판단한다', () => {
    const r = run([proc(200, 1, 'codex.exe', codexCmd, 700)], [], ['-SampleSeconds', '0']);
    return r.status === 0 && /세션: 1개/.test(r.out) && !/방금 끝남/.test(r.out);
  }],
];

let bad = 0;
for (const [name, fn] of cases) {
  let ok = false, note = '';
  try { ok = fn(); } catch (e) { note = '\n  ' + String(e.message || e); }
  if (!ok) bad++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${note}`);
}
console.log(bad ? `${bad} FAIL` : 'ALL PASS');
process.exit(bad ? 1 : 0);
