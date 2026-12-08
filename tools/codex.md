# OpenAI Codex (`codex`) 전용 명세 — 필요할 때 해당 도구만 읽는다

- 확인 기준: `codex 0.174.0` (`tool-versions.txt` 동기화, Windows 기본 경로 `$env:LOCALAPPDATA/Programs/OpenAI/Codex/bin/codex.exe`, 2026-12-08 `codex --help` 및 Codex 자체 조사 대조).
- 도움말·공식 문서에 없는 옵션은 쓰지 않는다(`PRINCIPLES.md` 12). 이 파일 갱신은 Codex 세션이 직접 `--help`·공식 문서를 확인해 수행한다(`RUNBOOK.md` 14절).

## 1. 실행 형식과 권한 프로필
- **대화형 설계자·작업자 (`worker.md`)**:
  - `hc run`으로 띄울 때는 반드시 `codex --no-daemon [-m <모델>] "Read <프로젝트 폴더>/handoff/<ID>.md and follow it."` 형식을 쓴다 `[help: codex --help]`. `--no-daemon`이 없으면 실행 중인 공유 데몬에 붙어 `hc` 자식 프로세스 추적이 끊기므로 `guard.mjs`가 누락 호출을 차단한다.
  - 병렬 작업은 `.worktrees/<소문자 id>`와 브랜치를 먼저 만든 뒤 `hc run --cwd`로 진입한다(Codex 자체의 작업 루트 옵션은 `-C`·`--cd`다)(네이티브 `--worktree`는 관리형 별도 경로를 쓰므로 키트의 `-Project`·`-Repo` 검증 경로와 섞지 않는다).
  - 샌드박스 `-s`(`read-only`·`workspace-write`·`danger-full-access`)와 승인 정책 `-a`(`on-request`·`never`) 중 `-s danger-full-access`·`-a never`·`--yolo`는 `guard.mjs`가 차단한다 `[help: codex --help]`. `--approve-for-me`(자동 승인 심사 위임)도 사용자 직접 승인 원칙(`PRINCIPLES.md` 5)상 작업자 실행 예시에서 쓰지 않는다.
- **비대화형 검토·조사 (`codex exec`, `SKILL.md` 4절)**:
  - `handoff/<stem>/` 폴더를 먼저 만들고 보고 경로를 `handoff/<stem>/<stem>-report.md`로 둔다 `[실측 2026-11-25]`.
  - 비터미널 파이프에서 stdin 대기로 멈추지 않게 PowerShell은 `$null | codex exec ...`, POSIX는 `codex exec ... < /dev/null`로 표준 입력을 닫는다.
  - 선언적 권한 프로필(`cell_review`) 인자 — PowerShell 5.1은 인자 내부 큰따옴표를 벗기므로 TOML 작은따옴표를 쓴다:
    `-c default_permissions=cell_review -c "permissions.cell_review.filesystem={':root'='read','<프로젝트 폴더>/handoff/<stem>'='write'}" -c permissions.cell_review.network.enabled=false -c web_search=disabled`
    (POSIX `sh`/`bash`는 `-c 'permissions.cell_review.filesystem={":root"="read","<프로젝트 폴더>/handoff/<stem>"="write"}'` 사용).
  - Git 저장소가 아닌 폴더에서는 `codex exec`가 실행을 거부하므로 `--skip-git-repo-check`를 추가한다 `[실측]`.
  - `--ephemeral`로 일회성 검토 세션이 로컬 세션 목록을 오염시키지 않게 한다(코드 변경 전용 리뷰 명령인 `codex review`와 달리 스펙 빈틈·근거 대조·지정 파일 작성은 `codex exec`를 쓴다) `[help: codex --help]`.

## 2. 훅·스킬·규칙 파일
- 등록: `install.ps1 -Tools codex`가 `~/.codex/hooks.json`의 `hooks.PreToolUse`에 `guard.mjs`를 병합하고 `~/.agents/skills/<스킬명>`을 정션/심볼릭 링크로 연결한다(플러그인 설치 `codex plugin add`는 캐시 복사본을 쓰므로 키트 갱신 시 자동 반영되지 않아 기본 경로로 쓰지 않는다).
- **`/hooks` 신뢰 확인 필수**: Codex는 새로 추가·변경된 훅을 사용자가 대화창의 `/hooks`에서 신뢰(trust)해야 실제 호출한다(`check-tools.ps1`의 `TOOLS: OK`나 설치 self-test만으로는 Codex 런타임 신뢰 상태를 대신할 수 없다) `[help: codex --help]`.
- 규칙 파일: 시작 폴더와 상위 계층의 `AGENTS.md`를 읽는다. 지침이 Git 제외인 저장소의 `.worktrees/<id>`에서는 메인 폴더 `AGENTS.md`가 자동 로드되지 않으므로 인계 첫 줄이 역할 지침 경로를 직접 가리킨다.

## 3. 세션 저장·정리와 `guard.mjs` 연결점
- 저장 위치: `~/.codex/sessions` 및 `~/.codex/archived_sessions` 하위 파일. `cleanup.ps1`은 루트 `state.sqlite`와 모든 `*.sqlite*`·`auth.json`을 보호하며 휴지통으로 이동한다.
- 자식 세션 추적: `guard.mjs`가 첫 도구 호출 시 `PreToolUse`의 `session_id`를 터미널 `created_ms`와 함께 `hc-sessions/`에 기록하므로 `cleanup.ps1 -Parent`가 해당 자식의 `rollout-*-<uuid>.jsonl`까지 자동 정리한다(도구 호출 전 종료되었거나 `/hooks` 미신뢰로 미관측된 세션, 재개·공유 세션은 보존 후 안내) `[실측 2026-12-01]`.
- `codex migrate-rollouts --apply`로 페이지 단위 스레드 기록으로 이관한 세션은 `cleanup.ps1`이 찾는 JSONL과 맞지 않을 수 있다(이관 뒤 경로 미확인) `[help: codex migrate-rollouts --help]`.
- 네이티브 `archive`·`unarchive`·`delete`는 세션 ID/이름을 받으며 `delete`는 영구 삭제다 `[help: codex --help]`.
- `guard.mjs` 입출력 및 차단 우회 수단: `PreToolUse` JSON 입력에 대해 거부 시 `hookSpecificOutput.permissionDecision: "deny"`(종료 코드 0)를 출력한다. `--dangerously-bypass-approvals-and-sandbox`(`--yolo`), `--dangerously-bypass-hook-trust`, `--disable [codex_]hooks`, `features.[codex_]hooks=false`, `features disable [codex_]hooks`, `--ignore-user-config`, `--ignore-rules`, `--trust`(`--ephemeral`이어도 프로젝트 신뢰를 저장한다)를 차단한다 `[help, guard.mjs]`.
