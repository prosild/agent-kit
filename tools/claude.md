# Claude Code (`claude`) 전용 명세 — 필요할 때 해당 도구만 읽는다

- 확인 기준: `claude 2.1.332` (`tool-versions.txt` 동기화, 2026-12-08 `claude --help` 및 Claude 자체 조사 대조).
- 도움말·공식 문서에 없는 옵션은 쓰지 않는다(`PRINCIPLES.md` 12). 이 파일 갱신은 Claude 세션이 직접 `--help`·공식 문서를 확인해 수행한다(`RUNBOOK.md` 14절).

## 1. 실행 형식과 권한 규칙
- 기본 문법: `claude [options] [command] [prompt]` `[help]`. 가변 인자 옵션(`--add-dir`·`--allowedTools`·`--disallowedTools`·`--tools`·`--mcp-config`·`--betas`·`--file`)이 뒤의 프롬프트를 삼키지 않게 프롬프트 앞에 `'--'`를 둔다.
- `--permission-mode`: `acceptEdits`·`auto`·`bypassPermissions`·`manual`·`dontAsk`·`plan` `[help]`. `bypassPermissions`는 `guard.mjs`가 차단한다.
- `--effort`: `low`·`medium`·`high`·`xhigh`·`max` `[help]`. `--model`: 별칭(`opus`·`sonnet`·`fable`) 또는 전체 모델 ID `[help]`.
- **대화형 작업자 (`worker.md`)**:
  `claude --model <모델> --permission-mode auto --allowedTools "Bash(git *),Bash(powershell *verify.ps1*),Bash(pwsh *verify.ps1*)" [--add-dir "<프로젝트 폴더>"] '--' "Read <프로젝트 폴더>/handoff/<ID>.md and follow it."` `[실측 2026-11-14]`
  - 병렬 작업은 `.worktrees/<소문자 id>`를 먼저 만든다. 네이티브 `-w/--worktree`는 브랜치명을 지정할 수 없고 `.claude/worktrees/` 경로를 써서 키트 검증 경로와 어긋나므로 쓰지 않는다 `[help]`.
  - 폴더 신뢰 확인은 저장소마다 처음 한 번 뜨며 worktree는 메인 폴더 신뢰를 따른다(상위 AI 대리 클릭 금지).
  - 네이티브 Windows에는 Claude Code 샌드박스가 없다(macOS·Linux·WSL2만 지원). 작업자의 셸 명령은 `auto` 모드 분류기와 `guard.mjs`만 거치며 둘 다 격리 경계가 아니다 `[공식 문서 sandboxing·permission-modes, 2026-12-13]`. 이 키트의 작업자 명령 가운데 샌드박스 안에서 도는 것은 Antigravity(`--sandbox`)와 Codex다. Linux·WSL2에서 Claude 샌드박스를 켜는 설정은 확인하지 않았다.
- **비대화형 검토·조사 (`SKILL.md` 4절)**:
  - 비터미널 파이프에서 표준 입력이 열려 있으면 약 3초 대기 경고가 뜨므로 PowerShell은 `$null | claude -p ...`, POSIX는 `claude -p ... < /dev/null`로 닫는다 `[실측 2026-12-01]`.
  - `-p`는 폴더 신뢰 확인을 건너뛰며, 문법이 깨진 설정 파일을 경고 없이 무시하므로 `check-tools.ps1`로 JSON 유효성을 점검한다 `[help]`.
  - `--permission-mode dontAsk --permission-prompts none`(`-p` 전용): 승인 창이 뜰 호출을 모두 자동 거부한다 `[help]`.
  - `--tools "Read,Glob,Grep,Write,Edit"`: `Bash`·`PowerShell`·`Skill` 도구를 원천 제외한다 `[실측 2026-12-01]`. 읽기 조사만 `WebSearch`를 추가한다.
  - `--allowedTools`에 `Read`·`Glob`·`Grep`을 넣으면 PC 전체 읽기가 열리므로 넣지 않는다(외부 폴더는 `--add-dir` 사용). 쓰기 허용은 `Edit(<보고경로>)`가 `Write`까지 함께 덮는다(`Write(<경로>)` 단독은 미적용) `[실측 2026-11-25]`.
  - `--strict-mcp-config`(`--mcp-config` 미지정 시 MCP 0개) + `--no-session-persistence`(세션 파일 미저장) + `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`(자동 메모리 차단, `--bare` 도움말 참조)을 함께 쓴다 `[help]`.
  - `hc run` 터미널에 띄울 때는 환경변수를 넘길 수 없으므로 `--settings "<agent-kit>/tools/claude-review.settings.json"`(`autoMemoryEnabled: false`, 그 세션에만 적용)으로 자동 메모리를 끄고, `--output-format stream-json --verbose`로 단계별 진행(도구 호출과 결과)을 화면에 내보낸다. 기본 `text`는 마지막 답만 나온다 `[공식 문서 memory·settings·headless, 실측 2026-12-14]`.

## 2. 훅·플러그인·규칙 파일
- 등록(둘 중 하나만 사용; 이중 등록은 `check-tools.ps1`이 경고):
  1. **플러그인**: `claude plugin marketplace add <agent-kit>` → `claude plugin install agent-kit@agent-kit` (`hooks/hooks.json`, 스킬명 `agent-kit:<이름>`). 로컬 마켓플레이스는 `<agent-kit>` 원본을 직접 참조한다.
  2. **`install.ps1`**: `~/.claude/settings.json` `PreToolUse`(`matcher: ".*"`)에 `guard.mjs`를 등록하고 `~/.claude/skills/<이름>` 정션/심볼릭 링크 및 `cleanupPeriodDays: 36500`을 설정한다.
- **`AGENTS.md` 가림 현상**: 작업 폴더나 상위 폴더에 `CLAUDE.md`·`CLAUDE.local.md`·`.claude/CLAUDE.md`가 있으면 `AGENTS.md`를 읽지 않는다 `[실측 2026-11-25~26]`. `init.ps1`이 이를 감지해 `@AGENTS.md` 한 줄짜리 `CLAUDE.md`를 생성·안내한다.
- 하위 폴더 파일을 읽으면 그 폴더의 `AGENTS.md`가 문맥에 자동 주입되며, Git 제외 지침이 있는 저장소의 `.worktrees/<id>`에서는 메인 `AGENTS.md`가 자동 로드되지 않아 인계 첫 줄에서 직접 가리킨다 `[실측 2026-12-01]`.

## 3. 세션 저장·정리와 `guard.mjs` 연결점
- 저장 위치: `~/.claude/projects/<경로치환>/<세션ID>.jsonl`(및 동명 폴더), `~/.claude/file-history/<세션ID>`, `~/.claude/session-env/<세션ID>` (`cleanup.ps1`이 `memory`·`settings.json`을 보호하며 휴지통으로 정리).
- 자식 세션 추적: 명령줄에 `--session-id`를 수동 주입하지 않고(3사 비호환·명령 치환 승인 마찰 방지), `guard.mjs`가 `PreToolUse`의 `session_id`를 `hc` 터미널 `created_ms`와 함께 `hc-sessions/`에 기록해 `cleanup.ps1 -Parent`가 정확히 정리한다(재개·공유 세션 보존, 미관측 옛 세션만 첫 프롬프트 폴백).
- 네이티브 `claude purge [path]`는 세션 단위가 아니라 프로젝트 전체 데이터와 `~/.claude.json` 신뢰 항목까지 지우므로 키트 기본 정리에 쓰지 않는다 `[help]`.
- `guard.mjs` 차단 우회 수단: `--dangerously-skip-permissions`, `--allow-dangerously-skip-permissions`, `bypassPermissions`, `--bare`(`CLAUDE_CODE_SIMPLE=1`), `--safe-mode`(`CLAUDE_CODE_SAFE_MODE=1`), `--restricted`, `user`가 빠지거나 빈 `--setting-sources`, `disableAllHooks: true` `[help, guard.mjs]`.
