# 실행 가이드 (RUNBOOK) — 막혔을 때 해당 절만 읽는다
도구 사용 요령과 로컬 환경 구성을 둔다(`<agent-kit>`은 이 저장소 루트 경로). 지금 유효한 사실만 적고, 절 번호는 다른 파일이 가리키므로 유지한다(8절은 없다).

## 1. 도구 경로·모델·검증
- hc: `hc`(Windows 기본 `$env:LOCALAPPDATA/Programs/herdr-core/hc.exe`; 에이전트용 공식 안내 확인은 `hc --skill`) / agy: `agy`(기본 `$env:LOCALAPPDATA/agy/bin/agy.exe`; 모델 조회 `agy models`)
- 템플릿 원본: `<agent-kit>/templates/` (`init.ps1`이 프로젝트에 복사하며 `<agent-kit>`·`<hc-prefix>`·`<default-*>`를 치환하고, 키트 경로 이동 시 옛 경로도 갱신한다). Git 제외 블록 원본: `git-exclude.txt`(팀·다중 PC에서 스펙·지침을 Git으로 공유할 때는 `init.ps1 -TrackSpec`).
- 고정 검증: `powershell -NoProfile -ExecutionPolicy Bypass -File <agent-kit>/verify.ps1 -Id <ID>` (Linux는 `pwsh -NoProfile -File ...`). worktree/하위 저장소는 모든 모드에 `-Project <handoff가 있는 폴더> -Repo <저장소·worktree>`를 함께 준다. 작업 ID는 영문·숫자·`-`·`_`만 쓴다(`hc --name`이 `.`을 거부하므로 `.`은 쓰지 않는다).
  - **설계자 착수 전 `-Prepare`**: 인계·명령·`review` 등급·`SPEC.md` 해시·비교 commit을 고정하고 로컬 Git 설정에 `agentkit.projectRoot`를 기록한다(`verify: -` 수동 Git 작업도 기준 고정을 위해 `-Prepare`를 실행할 수 있다). Base 우선순위는 `-Base` → 인계 `base:` → Repo의 로컬 `agentkit.base` → `origin/HEAD` → `main`/`master`.
  - **작업자 기본 실행 → 설계자 `-Accept` → 작업자 제출 직전 `-CheckAccepted`**:
    - 작업자 실행이 `handoff/<ID>/verify/runs/<실행>/`에 불변 증거(`run.json`, `summary.txt`, `output.txt`, `diff.patch`, `changed.txt`, `test-changes.txt`, 수동 증거가 있을 때만 `evidence.json`)를 남긴다. 다른 프로세스가 잡고 있어 읽지 못한 증거 파일은 `EVIDENCE` 줄에 `unreadable`로 알리고 검증을 계속한다(수동 수락 `-Accept -Manual`은 거부한다). 기준 커밋 뒤 변경이 없으면 검증 명령을 실행하지 않고 `empty diff`로 실패한다.
    - **설계자의 `-Accept`는 기본적으로 검사 명령을 중복 재실행하지 않는다.** 동일 `approval`·동일 `HEAD` 커밋의 가장 최근 작업자 실행이 `PASS`이고 워킹트리가 깨끗한지 즉시 대조해 `accepted.json`을 기록한다(다른 커밋의 실행은 보지 않는다. 검토 보고의 `검증 경로`는 같은 커밋의 이전 `PASS` 실행을 가리켜도 된다)(명령까지 강제 재실행하려면 `-Rerun` 추가).
    - `critical` 수락은 검토 보고의 `-ReviewedCommit <전체 해시>`와 `-ReviewReport <경로>`가 모두 필수이며, 보고서 안의 `판정: 진행 가능 | 높음 0`·`검토 commit`(HEAD 일치)·`검증 경로`(수락할 작업자 실행의 `OUT` 또는 수동 증거 경로 일치)를 기계적으로 검증한다. `-Accept`가 실패해도 작업자의 기존 `PASS` 기록은 보존되므로 수정 후 바로 다시 `-Accept`할 수 있다.
    - `verify: -` 수동 검증 Git 작업은 작업자 실행 시 `RESULT: NONE`(exit 3)이 나오며, 설계자가 수동 증거를 직접 확인한 뒤 `verify.ps1 -Id <ID> -Accept -Manual`을 실행하면 현재 `HEAD` 커밋과 증거 해시를 `accepted.json`에 기록해 `direct` 모드 `pre-push` 검증을 통과시킨다. `handoff/<ID>/evidence/`에 증거 파일이 하나도 없거나 기준 커밋 뒤 변경이 없으면 등급과 무관하게 거부하고, 출력의 `EVIDENCE` 줄에 HEAD 커밋보다 오래된 증거를 경고한다.
  - **설계자 직접 구현(`impl: designer`)**: 인계 머리말에 `impl: designer`를 적으면 `-Accept`가 `-ReviewReport <맥락 없는 검토 보고>`를 요구하고 보고의 판정·`검토 commit`·`검증 경로`를 `critical`과 같은 방식으로 대조한다(`-ReviewedCommit`은 선택). `critical` 작업에는 쓸 수 없다.
  - **작업을 접을 때 `-Cancel`**: 사용자가 작업을 취소·중단하기로 하면 설계자가 `verify.ps1 -Id <ID> -Cancel`로 승인·수락을 닫는다(`approvals/`·`verify/runs/` 이력은 남고, 다시 `-Prepare`하면 재개된다). 닫지 않은 미수락 작업이 남아 있으면 `direct` 저장소의 기준 브랜치 push가 계속 막힌다.
  - **캐시·0건 테스트 차단**: 바뀌지 않은 일을 건너뛰거나 테스트가 실행되지 않은 출력(Gradle `UP-TO-DATE`·`FROM-CACHE`·`SKIPPED`·`NO-SOURCE` 및 실행 태스크 0개 요약, Go 전체 `(cached)` 또는 전체 `[no test files]`, Cargo 전체 `running 0 tests`[단 다른 타겟에서 1개 이상 실행됐으면 통과], Node `# tests 0`/`# pass 0`, Maven `Tests run: 0,`, `.NET` `Total tests: 0`, Pytest 전원 skipped, Vitest 전원 skipped·todo, Turborepo `FULL TURBO`, Nx 전체 캐시 적중[`Cache: N/N hit` 또는 `N out of N tasks`. 일부만 캐시면 통과])은 실행 근거가 아니라 실패다. 출력 문구로 판정하므로 목록 밖 도구는 그대로 통과한다. 실제 도구 출력으로 맞춘 것은 Gradle·Vitest·Nx·Turborepo이고, Node·Maven·`.NET`·Pytest 문구는 실제 출력으로 확인하지 못했다(Node 24는 테스트가 없는 파일을 통과 1건으로 세어 `tests 0`이 나오지 않는다).
  - 검증 전후 미커밋·미추적 소스/skip-worktree 숨긴 변경·Git 오류·검사 중 HEAD/추적 파일 변경은 실패다(`sparse-checkout`의 정상 `S` 표시는 허용). Git direct/local 통합은 `--ff-only`, 추가 commit이 필요하면 검증·수락을 다시 한다.
  - **`-TrackSpec` 저장소**: 프로젝트 루트의 설계자 소유 지침 파일(`AGENTS.md`·`CLAUDE.md`·`SPEC.md`·`SESSION_HANDOFF.md`·`agent-roles/`)은 미커밋 상태여도 위 더티 검사에서 제외하고 개수만 `SPEC-PENDING`으로 알린다. 이 파일들을 누가 언제 커밋할지는 착수 확인에서 정해 `SPEC.md` '제약'에 적는다. `direct`에서는 기준 브랜치의 지침 커밋이 다음 수락 커밋에 실려 push되거나, 열린 작업이 없을 때 따로 push된다.
- 훅: `hooks/guard.mjs`. Claude는 플러그인(`claude plugin install agent-kit@agent-kit`, 등록 파일 `hooks/hooks.json`)이나 `install.ps1`(`~/.claude/settings.json` PreToolUse `matcher: ".*"`) 중 하나로, Codex(`~/.codex/hooks.json`, 헤드리스 검토 프로필 `~/.codex/agentkit-review.config.toml`)와 Antigravity(`~/.gemini/config/hooks.json`)는 `install.ps1 -Tools codex,agy`로 등록한다. 한 도구에 두 방법을 함께 쓰지 않는다. `hooks/pre-push`는 `init.ps1`이 `.git/hooks/pre-push`로 설치한다. 9절.
- 스킬 원본: `<agent-kit>/skills/`. Claude 플러그인은 이 폴더를 제자리에서 읽는다(스킬 이름 `agent-kit:<이름>`). `install.ps1`은 Claude(`~/.claude/skills/<이름>`)·Codex(`~/.agents/skills/<이름>`)를 정션(Windows `mklink /J`) 또는 심볼릭 링크(Linux `ln -sfn`)로 연결하고, Antigravity는 `~/.gemini/config/skills.json`의 `entries`에 `<agent-kit>/skills`를 네이티브로 등록한다. Windows 정션은 `cmd /c rmdir <정션 경로>`로만 지운다.
- 회귀 테스트 일괄 실행: `node test.mjs` (개별 실행: `node hooks/guard.test.mjs`, `node hooks/pre-push.test.mjs`, `node install.test.mjs`, `node verify.test.mjs`, `node cleanup.test.mjs`, `node update-tools.test.mjs`).

## 2. hc 대기·읽기 (대화형 작업자·브라우저 조사 전용)
- 단발성 무맥락 검토·읽기 조사는 비대화형(헤드리스 `-p` / `exec`)으로 실행한다. Herdr 안에서는 `hc run`(`--bg` 없이)으로 감싸 `<stem>` 터미널로 띄우고 그 호출이 명령이 끝날 때까지 기다리므로 `hc wait` 대기 루프를 쓰지 않는다(`SKILL.md` 4절).
- 대화형 작업자(`task-<p>-<id>`)에 대한 `hc wait`의 timeout(기본 180초, 위임 시 `--timeout 600`)은 실패가 아니다. 같은 대상을 동시에 wait하거나 `hc ls`를 반복 폴링하지 않는다.
- 작업자를 띄운 직후 응답이 없거나 이상하면 `hc get <이름> --json`에서 `first_message.sent`를 확인한다(`false`면 초기 프롬프트가 전달되지 않은 것이므로 원인을 확인한다).
- 화면은 정체 근거(blocked·error, done인데 보고 없음, 명시적 오류)가 있을 때와 timeout 확인 때만 `hc read <터미널 이름·주소> --lines 0`으로 한 번 읽는다. **상위 AI가 화면을 읽고 `hc keys <대상> enter`로 승인 창을 대리 클릭하지 않는다**(권한 확대 승인 창은 사용자에게 알린다).

## 3. hc 보고·전송·이름 규칙
- `hc run --name`은 소문자 영문·숫자·`-`·`_` 1~32자만 받는다(점 `.`과 대문자는 거부된다). 이름은 PC 전체에서 유일해야 하므로 프로젝트 약칭 `<p>`와 소문자 작업 ID를 넣는다: 작업자 `task-<p>-<id>`, 대화형 조사 `sub-<p>-<id>-research-<n>`. `<p>`는 `AGENTS.md`의 `hc 이름 약칭`이다(`init.ps1`이 자동 생성). `hc run`에는 `--env` 옵션이 없고(`hc exec` 전용) `--name`으로 역할이 자동 식별되므로 `--env`나 `env` 래퍼를 붙이지 않는다(`AGENTKIT_ROLE`은 헤드리스 실행과 `manual` 수동 터미널 전용).
- 대화형 작업자에 후속 지시를 보낼 때는 `hc send --wait <대상> "<내용>"`을 써서 전송과 해당 턴 종료 대기를 한 번에 처리한다(`hc send`는 자동으로 Enter를 입력하므로 확인 없이 `hc keys enter`를 추가로 누르지 않는다). 반대로 작업자가 자기를 띄운 부모(설계자) 터미널에 완료·막힘을 알릴 때는 상세 내용을 `handoff/<ID>-report.md`에 먼저 쓴 뒤 `--wait` 없이 `hc send <부모 주소> "<한 줄 요약과 보고 파일 경로>"`만 보내고 턴을 끝낸다(부모 터미널에서 상위 에이전트가 종료되어 일반 셸만 남았으면 가드가 차단하므로 보고 파일에만 남긴다).
- 프롬프트·작업 인계·자료 발췌에서 요청·배정·실행한 사람, 모델, 세션 ID, 별칭을 생략한다. 실행 인자·이름은 ASCII로 쓰고 한글 지시는 파일에 적어 경로를 넘긴다. 실행 명령의 `--`는 작은따옴표 `'--'`로 감싼다(Claude 가변 인자 분리 및 Codex PowerShell 파서 호환).
- 무한 루프·폭주 방지(`guard.mjs` 기록 파일: Windows `%LOCALAPPDATA%/agent-kit/hc-rate.json`, Linux `~/.cache/agent-kit/hc-rate.json`, 최근 60분 보관): 같은 이름 하위 세션 실행 10분 3회 초과·발신 세션별 `hc run` 10분 12회 초과, 발신자-대상 쌍 기준 동일 `hc send` 10분 3회째·단기 `hc send` 1분 3회/10분 8회 초과, 같은 대상 `hc keys` 2분 10회 초과 차단.

## 4. Antigravity 실행 (상세·모델·쿼터 전략은 `tools/antigravity.md`)
- 단발성 검토·읽기 조사는 `$null | agy --model <모델> --mode accept-edits --sandbox --disable-slash-commands --settings "<프로젝트 폴더>/handoff/<stem>/settings.json" --log-file "<프로젝트 폴더>/handoff/<stem>.log" -p "Read <프로젝트 폴더>/handoff/<stem>.md and follow it."`(POSIX `< /dev/null`)로 비대화형 실행한다(`-p`는 바로 뒤 인자를 프롬프트로 받는다).
- 브라우저 조작이 필요한 대화형 조사만 `hc run --bg ... agy --mode plan --sandbox -i ...`로 띄우고, 작업자(`task-<p>-<id>`)만 `--mode auto --sandbox`를 쓴다(그 밖의 `auto` 실행은 `guard.mjs`가 차단; `--agent` 커스텀 에이전트는 `4.00×` 쿼터 배수가 붙으므로 쓰지 않는다).
- 하위 세션의 허용·거부는 `--settings <파일>`(UTF-8, BOM 없음)로 그 세션에만 준다. **`read_file(*)` 전역 와일드카드는 쓰지 않고** 필요한 폴더 경로만 명시한다(`write_file` 규칙이 `edit_file`까지 포괄함).
- Windows 터미널 샌드박스(`--sandbox`)는 Herdr 로컬 파이프(`os error 5`)·원격 네트워크·`pnpm` 패키지 설치를 차단하므로, 해당 단일 명령만 `BypassSandbox: true`로 실행한다.

## 5. 병렬 Git 작업 (worktree)
- 병렬 작업은 저장소 루트의 `.worktrees/<소문자 id>`로 격리한다.
- **통합 순서**: 병렬 작업은 수락된 순서대로 하나씩 통합한다. 메인 폴더는 기준 브랜치를 체크아웃한 채로 두고, 작업자는 `git -C <프로젝트 폴더> merge --ff-only <작업 브랜치>`로 통합한다(`direct`는 이어서 `git -C <프로젝트 폴더> push`).
- **기준이 움직였을 때**(앞 작업이 먼저 통합돼 `--ff-only`가 실패하거나 `BASE-MOVED: yes`): 작업자가 worktree에서 `git rebase <기준 브랜치>`(충돌을 풀었으면 보고에 적는다) → `verify.ps1` 재실행 → 보고 갱신 → 설계자 재수락(`critical`·직접 구현 작업은 바뀐 commit의 검토 보고가 필요하다) → 통합. `verify.ps1`은 브랜치가 새 기준을 포함하면 그 기준부터 비교하므로 `diff.patch`·`changed.txt`·`test-changes.txt`에 그 작업의 변경만 남는다(`-Prepare`를 다시 하지 않는다).
- **기동 전 선행 생성**: 작업자가 메인 루트 파일을 실수로 건드리지 않도록, 작업자를 띄우기 전에 저장소 루트에서 `git worktree add .worktrees/<소문자 id> -b <브랜치>`로 worktree를 먼저 만들고 작업자를 처음부터 `--cwd <worktree 경로>`에서 시작한다(도구 네이티브 `--worktree`는 브랜치·경로 규칙이 달라 쓰지 않는다).
- `-TrackSpec`이 아닌 저장소에서는 지침·인계·보고·`handoff/<ID>/`·`SPEC.md`·`SESSION_HANDOFF.md`가 메인 프로젝트 폴더에 있으므로, 검증·대조에는 `-Project <프로젝트 폴더> -Repo <worktree 폴더>`를 함께 쓴다(Claude·Antigravity 작업자는 `--add-dir "<프로젝트 폴더>"` 추가). worktree 폴더는 작업자가 지우지 않는다(Windows는 실행 중인 터미널의 실행 폴더를 지우지 못한다). 하위 세션을 정리해 작업자 터미널이 닫힌 뒤 설계자가 메인 저장소에서 `git worktree remove .worktrees/<소문자 id>`로 지운다.

## 6. Herdr
- 패널에는 설계자와 대화형 작업자를 띄운다. 검토·조사 세션(Antigravity·Codex)은 실행하는 동안 `<stem>` 이름의 터미널로 보이고 정상 종료되면 닫는다(`SKILL.md` 4절). 사용자의 스페이스·탭·세션을 닫지 않고, 사용자 터미널에 명령을 보내지 않는다.

## 7. 도구별 전용 명세 및 핵심 제약 (`tools/*.md`)
도구마다 다른 CLI 플래그·권한 문법·모델/쿼터 정책·세션 저장 구조는 각각 전용 레퍼런스에서 단일 진실 공급원(SSOT)으로 관리하며, 작업 시 **배정된 대상 도구의 문서만** 필요할 때 읽는다:
- Claude Code: `<agent-kit>/tools/claude.md` (`--allowedTools`, `CLAUDE.md`의 `@AGENTS.md` 가림 우회, 플러그인 vs `settings.json`)
- OpenAI Codex: `<agent-kit>/tools/codex.md` (`hc run` 시 `--no-daemon`, 헤드리스 검토 프로필 `-p agentkit-review -C handoff/<stem>`, 비Git `--skip-git-repo-check`, `/hooks` 신뢰)
- Google Antigravity: `<agent-kit>/tools/antigravity.md` (`-p --mode accept-edits`, 통합 Gemini 쿼터 풀·`Orchestrator` 배정, `--agent` 4× 회피, Windows 샌드박스 예외)

## 9. 훅
- 훅은 실수를 막는 장치이지 보안 경계가 아니다. 실제 강제는 브랜치 보호, 토큰 범위, CLI 네이티브 샌드박스·권한 프로필로 한다(네이티브 Windows의 Claude Code에는 샌드박스가 없다: `tools/claude.md` 1절). `guard.mjs`는 자기 오류나 시간 초과 때 차단하지 않고 통과시킨다.
- `guard.mjs`가 막는 것(경로 검사는 같은 명령 안의 `cd`·`Set-Location` 뒤 상대 경로와 `curl -o`·`Invoke-WebRequest -OutFile` 저장 경로까지 따라간다):
  - 비밀 파일 열람·편집(`.env` 계열[`.env.example`·`.env.test`·`.env.ci` 제외], 개인키·인증서·키스토어, SSH 키, 클라우드 ADC, 셸 히스토리, `.pypirc`, `.tfstate`, 인라인 Node/Python/PowerShell/`.NET` 스크립트 및 브라우저·Lazy MCP `call_mcp_tool`·`read_resource`의 `file://`/파일 업로드 포함)
  - 테스트 계정·쿠키(`*test-accounts*.json`·`*cookies.txt`·`*.cookies`·`*storage-state*.json`) 열람·복사·기존 파일 덮어쓰기 및 `curl -v`/`-i`/`--trace` 헤더 평문 덤프
  - 저장소 정책이 막는 `git push`(`agentkit.*` 설정이 하나도 없는, 키트로 설정한 적 없는 저장소에는 push 규칙을 적용하지 않는다)와 `pre-push` 우회(`--no-verify`, `core.hooksPath`, `GIT_CONFIG_*`, `send-pack`), `git config agentkit.*` 직접 변조, 작업자의 `--match-head-commit` 없는 `gh pr merge`
  - 권한·훅 우회 플래그·환경변수(`--dangerously-*`, `bypassPermissions`, `--bare`[`CLAUDE_CODE_SIMPLE=1`], `--safe-mode`[`CLAUDE_CODE_SAFE_MODE=1`], `--restricted`, user 없거나 빈 `--setting-sources`, `-a never`, `danger-full-access`, Codex `features.[codex_]hooks=false`·`--disable [codex_]hooks`·`features disable [codex_]hooks`·`--ignore-user-config`·`--ignore-rules`·`--trust`, `--settings`의 `disableAllHooks`, `env -i/-u/-S`·`sudo` 래퍼 포함. 일반 도구도 쓰는 이름인 `--bare`·`--safe-mode`·`--restricted`·`--no-parent`·`--trust`는 명령에 에이전트 CLI 이름이 있거나 `hc run`일 때만 막는다)
  - `.git/hooks`·`.git/config`·`.git` 삭제, `handoff/<ID>/`의 승인·수락·검증 증거(상위 폴더 삭제 포함) 직접 변경, 일반 세션의 `agent-kit/**` 및 전역·로컬 에이전트 설정(`.claude/`·`.mcp.json`·`.codex/`·`.gemini/`·`.agents/`·`.agent/`·`_agents/`·`_agent/`·`hc-rate.json`) 변경, 훅 비활성화(`"enabled": false`, `"disableAllHooks": true`)
  - 하위 세션(`sub-*` 및 AGY `conversationId` 유지 스코프)의 `hc` 제어(`hc exec` 포함)·서브에이전트/워크플로 증식·`BypassSandbox`·`verify.ps1`·`init.ps1` 실행(자신 CLI의 `--help`·`models`·`changelog`·`usage` 읽기 조회만 허용), 작업자 세션의 타 작업자 실행·`-Prepare`/`-Accept`/`-Cancel`(중첩 `powershell -Command` 포함)·정책 변경·타 터미널 제어(상위 에이전트가 살아 있는 직계 부모 터미널로 보내는 `--wait` 없는 `hc send`와 직계 자식 제어만 허용).
  - 작업자·하위 세션의 설계자 소유 지침 파일(키트 프로젝트 루트의 `AGENTS.md`·`CLAUDE.md`·`SPEC.md`·`SESSION_HANDOFF.md`·`agent-roles/`) 변경, 작업자의 검토 보고서(`handoff/sub-…-review-<n>-report.md`) 작성, 다른 검토의 보고서 작성.
  - 대리 승인: 승인 대기(`blocked`) 중인 터미널에 보내는 `hc keys`·`hc send` 및 `hc send --force`(거부하는 `esc`·`ctrl+c`만 허용).
- 제출·호출 정책 설정: `init.ps1 -GitSetup -Target <저장소 루트> -Submission <pr|direct|local> [-ProtectedBranches <CSV>] [-Base <ref>] [-CrossAgentMode <auto|manual>] [-MaxVerifyFailures <int>] [-ProjectRoot <상위 폴더>] [-TrackSpec]`.

## 10. 세션·저장소 관리
- 작업자는 인계 하나에 세션 하나다. 설계자가 새 세션으로 바뀔 때는 `SPEC.md`·`SESSION_HANDOFF.md`·`handoff/<ID>-report.md`를 읽고 이어간다.
- 정리는 사용자가 요청할 때만 `skills/agent-session-cleanup/SKILL.md`와 `cleanup.ps1`로 수행한다(단발성 헤드리스 검토를 쓰면 상주 터미널과 Claude 세션 파일이 처음부터 남지 않는다).

## 11. 기존 프로젝트에 템플릿 병합
`init.ps1` 출력의 `SKIPPED` 목록에 파일이 있으면 이미 지침 파일이 있는 프로젝트다(`init.ps1 -Target <프로젝트 폴더>`만 실행해도 미치환 토큰과 옮겨진 `agent-kit` 경로는 자동 갱신된다).
- 템플릿 본문 병합은 설계자가 직접 한다(작업자·하위 세션의 지침 파일 변경은 `guard.mjs`가 막는다. Git 제외 파일의 변경이라 `verify.ps1` 수락 대상도 아니다).
- 프로젝트 자체 `AGENTS.md`가 있던 저장소: `init.ps1`은 그 파일을 고치지 않고 `AGENTS:` 줄로 `hc 이름 약칭`을 알린다. 설계자가 사용자 확인을 받아 `<agent-kit>/templates/AGENTS.md`의 본문(약칭 줄·역할 배정 표·역할 판별·공통 규칙)을 합친다. 그 파일이 Git 추적 중이면 `init.ps1 -GitSetup -Target <저장소 루트> -TrackSpec`으로 바꾼다(추적 중인 지침 파일의 미커밋 변경은 `-TrackSpec`이 아니면 `verify.ps1`을 실패시킨다).
- 프로젝트 고유 `CLAUDE.md`가 이미 있으면 상단에 `@AGENTS.md` 한 줄을 넣어 `AGENTS.md`가 함께 읽히게 하고, 래퍼 전용 `GEMINI.md`·`CLAUDE.md`는 제거해 이중 읽기를 없앤다.

## 12. 에이전트 카탈로그·역할 교체
세 도구는 세션을 시작한 프로젝트 폴더의 `AGENTS.md`를 자동으로 읽는다. 프로젝트 루트 `AGENTS.md` 역할 배정 표만 고치면 역할을 바꿀 수 있다.
- **`AGENTS.md`가 읽히지 않는 경우**(2026-11-25~26 실측): Claude는 작업 폴더나 그 상위 폴더에 `CLAUDE.md`·`CLAUDE.local.md`가 있으면 `AGENTS.md`를 읽지 않는다(그 파일에 `@AGENTS.md` 한 줄을 넣는다. `init.ps1`이 찾아서 경고한다). Claude·Codex는 지침이 Git에서 제외된 프로젝트의 worktree(`.worktrees/<id>`)에서 시작하면 메인 폴더의 `AGENTS.md`를 읽지 않는다. 그래서 인계 양식 첫 줄과 검토 작업 파일의 `역할 지침` 줄이 지침 경로를 직접 가리킨다.
- 아래 표의 `확인`은 `probes/results.md`에 실행 기록이 있는 조합이고 날짜는 가장 최근 기록이다. `기록 없음`은 안 된다는 뜻이 아니라 시험 기록이 없다는 뜻이다.

| 에이전트 | 전용 명세 | 설계자 | 작업자 | 검토자·조사 | guard 훅 | 스킬 등록 |
|---|---|---|---|---|---|---|
| Codex | `tools/codex.md` | 확인(2026-11-18, `codex --no-daemon`) | 확인(2026-11-14, 대화형 `--no-daemon`) | 확인(2026-12-13, `codex exec -p agentkit-review -C handoff/<stem>` 1회 완주. 합격선 3회는 미실시) | `~/.codex/hooks.json` (`/hooks` 신뢰) | `~/.agents/skills` 링크 |
| Claude | `tools/claude.md` | 기록 없음(`claude`) | 확인(2026-11-14, `claude --permission-mode auto`) | 확인(2026-11-25·12-01, `$null \| claude -p --permission-mode dontAsk`) | 플러그인 `hooks/hooks.json` 또는 `~/.claude/settings.json` | 플러그인(제자리) 또는 `~/.claude/skills` 링크 |
| Antigravity | `tools/antigravity.md` | 확인(2026-12-01, `agy` · Herdr 자식 제어·상태 보고 확인) | 대화형 기동·보고 확인(`agy --mode auto --sandbox`; `probes/` 미실시) | 확인(2026-11-14 대화형 · 2026-12-13 단발성 `$null \| agy --mode accept-edits --sandbox --settings ... -p` 빈틈·완료 전 검토 합격선 통과) | `~/.gemini/config/hooks.json` | `~/.gemini/config/skills.json` |

## 13. 테스트 자격증명·브라우저
- 테스트 계정·쿠키·저장 상태 파일은 `handoff/<ID>/` 안에 새로 만들고 테스트 도구의 인자로만 넘긴다(열람·복사·기존 파일 덮어쓰기 및 `curl -v`/`-i`/`--trace` 헤더 출력은 `guard.mjs`가 차단한다).
- 작업 수락·제출이 끝나면 테스트 계정·임시 컨테이너·브라우저 저장 상태를 폐기한다. 운영 사이트는 읽기 전용으로만 확인한다.

## 14. 도구가 업데이트됐을 때
`check-tools.ps1`이 `tool-versions.txt`와 설치된 버전을 비교하고 훅 설정 JSON 무결성·은퇴 모델 ID를 함께 점검한다. 사용자가 `"도구 업데이트 반영해"`라고 할 때만 아래 순서로 확인한다:
1. **해당 도구의 AI 세션이 자기 영역을 직접 조사**: 바뀐 도구의 에이전트 세션(`claude`·`codex`·`agy`)에 맡겨 자신의 `--help`(서브커맨드 `--help` 포함)·체인지로그·내장 공식 문서와 해당 `tools/<도구>.md`·`SKILL.md`·`guard.mjs`를 직접 대조하게 한다(원칙 12).
2. 키트가 쓰는 옵션·권한·훅 동작과 `tools/<도구>.md`(80줄 예산·기준 버전 포함)를 갱신하고, 도구가 새로 네이티브 지원하는 기능으로 수동 우회를 덜어낼 수 있으면 사용자에게 제안한다(원칙 2). 이어서 `node test.mjs`(6개 스위트 + `tools/*.md` 버전 동기화 검사)를 통과시킨다. 기준을 올린 에이전트 도구는 `probes/README.md`의 빈틈 검토 시험(1번 절차)을 그 도구의 헤드리스 검토 명령(`SKILL.md` 4절)으로 한 번 돌려, 보고 파일이 생기고 시험 폴더의 다른 파일이 생기거나 바뀌지 않았는지 확인한다(Git 저장소가 아닌 시험 폴더에서 Codex는 `--skip-git-repo-check`).
3. 끝나면 로컬 머신 기준만 갱신할 때는 `check-tools.ps1 -Accept`(Git 제외 파일 `tool-versions.local.txt` 기록)를 실행하고, 키트 배포판 기준 버전을 올릴 때는 `tool-versions.txt`와 해당 `tools/<도구>.md`의 기준 버전을 함께 수정해 커밋한다.

## 15. 작업별 맞춤 제약·검증과 반복 실패 시 수정
- **불변 경계**: 전역 `agent-kit` 원본, `hooks/guard.mjs`, `hooks/pre-push`, 에이전트 권한/훅 설정은 작업 중 절대 수정하지 않는다.
- **착수 전 조건부 선제 조립**(큰·`critical`·기존 테스트 부재 작업 전용): 도메인 고유 금지 함정은 별도 규칙 파일을 만들지 않고 `handoff/<ID>.md` 본문에 직접 적어 `-Prepare` 해시에 고정한다. 전용 검증 테스트·스크립트·픽스처가 필요할 때는 `handoff/<ID>/`(Git 제외 경로)에 두지 말고 **작업자가 저장소 추적 경로에 작성·커밋해 `verify`에 연결**하게 한다(`diff.patch`·`test-changes.txt`로 감시).
- **반복 실패 시 1회 수정**(원인이 같은 `verify` 실패 2회 연속, `MaxVerifyFailures` 도달, 또는 재검토 뒤에도 같은 `높음` 잔존 시):
  1. 설계자가 `handoff/<ID>/verify/runs/` 실패 출력과 `handoff/<ID>-report.md`를 읽고 코드 실수인지 인계·검증 결함(모호한 제약, 빠진 검증 픽스처, 과도한 범위, 잘못된 `verify` 명령)인지 먼저 가른다.
  2. 인계 결함이면 `handoff/<ID>.md`를 보완한다(완료 기준·인수 조건의 의미나 작업 분할이 달라지면 먼저 사용자 확인을 받고, `critical`이면 빈틈 재검토 수행). 이어서 `verify.ps1 -Id <ID> -Prepare -Base <원래 baseCommit>`으로 기준을 유지한 채 재고정하고 작업자에게 `"handoff updated, read it again"`을 전한다.
  3. **절대 상한**: 작업당 인계 수정 재고정은 **1회**까지만 한다. 이후에도 실패하면 멈추고 원인과 대안을 사용자에게 보고한다.
