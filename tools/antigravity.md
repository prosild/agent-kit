# Google Antigravity (`agy`) 전용 명세 — 필요할 때 해당 도구만 읽는다

- 확인 기준: `agy 1.5.30` (`tool-versions.txt` 동기화, Windows 기본 `$env:LOCALAPPDATA/agy/bin/agy.exe`, 2026-12-13 `agy --help`·`agy models`·`agy changelog` 1.5.27~1.5.30·내장 `agy-customizations` 문서 및 Antigravity 자체 조사 대조).
- 도움말·공식 문서에 없는 옵션은 쓰지 않는다(`PRINCIPLES.md` 12). 이 파일 갱신은 Antigravity 세션이 직접 `--help`·내장 공식 문서를 확인해 수행한다(`RUNBOOK.md` 14절).

## 1. 실행 모드·권한(`settings.json`)·샌드박스 규칙
- **단발성 헤드리스 검토·읽기 조사 (`agy -p`, `SKILL.md` 4절)**:
  - `--mode plan`은 내부적으로 `/plan` 슬래시 명령을 확장해 계획 아티팩트(`brain/<uuid>`) 작성·승인 대기를 주입하며 `--disable-slash-commands`와 함께 쓰면 무효화 경고가 난다 `[실측 2026-12-01]`. 따라서 단발성 `-p` 하위 세션은 **`--mode accept-edits --sandbox --disable-slash-commands --settings <파일> --log-file <로그>`** 조합으로 실행한다(`-p` 바로 뒤 인자가 프롬프트이며, 파이프 환경에서는 `$null | agy ...` / `< /dev/null`로 stdin을 닫는다).
  - `hc run` 터미널에 띄울 때는 `--output-format stream-json`을 더한다: 기본 `text`는 끝날 때까지 화면이 비어 있고, `stream-json`은 단계마다 `step_update`(도구 이름·경로·`ACTIVE`/`DONE`)를 한 줄씩 내보낸 뒤 `result`로 끝난다 `[실측 2026-12-13]`.
  - `handoff/<stem>/settings.json` (UTF-8, BOM 없음; 전역 `read_file(*)` 금지, `write_file(<경로>)` 하나가 `write_file`·`edit_file`을 모두 포괄하며 `edit_file(...)` 권한 문자열은 미지원 경고가 남):
    `{"permissions":{"allow":["read_file(<프로젝트 폴더>)","read_file(<agent-kit>/templates/agent-roles)","write_file(<프로젝트 폴더>/handoff/<stem>-report.md)"],"deny":["command(*)","mcp(*)","read_url(*)","execute_url(*)"]}}` `[실측 2026-12-01]`
- **대화형 브라우저 조사 (`hc run` + `agy --mode plan --sandbox -i`) 및 작업자 (`agy --mode auto --sandbox -i`)**:
  - 대화형 조사는 `--mode plan`을 유지하고 내장 `ego-browser` 스킬 / `aleph-browser` Lazy MCP를 필요한 범위만 허용한다.
  - 작업자(`task-<p>-<id>`)만 `--mode auto`를 쓴다(`1.5.16+` Auto 모드는 VCS 내부 신규 파일·append 무승인 범위가 넓어졌으므로 반드시 `--sandbox` 및 `guard.mjs`와 함께 운용하며, worktree 실행 시 `--add-dir "<프로젝트 폴더>"`를 추가한다) `[agy changelog 1.5.16]`.
  - **Windows 터미널 샌드박스(`run_command`) 예외**: `hc` 파이프 호출(`os error 5`), 원격 `git push`/`pull`/`fetch`/`gh`, Windows `pnpm` 패키지 설치/변경은 체인(`&&`, `;`) 없는 단일 리터럴 명령 + `BypassSandbox: true`로 실행한다(하위 `sub-*` 세션의 `BypassSandbox: true`는 `guard.mjs`가 차단) `[내장 <terminal_sandbox>]`.

## 2. 바뀐 모델 라인업과 통합 쿼터 최적화 전략 (`2026-12-01`)
- **정책 핵심**: ① 유료 플랜(Pro / Ultra 5x / Ultra 20x)은 5시간 리프레시 + 주간 롤링 상한의 **단일 Gemini 풀**을 API 단가 비율로 공유한다(파트너 Claude 모델은 별도 고정 한도) `[공식 문서]`. ② **`--agent` 커스텀 에이전트 호출은 `4.00×` 쿼터 배수**가 붙으므로 쓰지 않고, `AGENTS.md` + `skills.json`(`1.0×` 기본 배수)만 쓴다. ③ Always-on 규칙 예산(`20,000 tokens`, 파일당 `24,000 bytes`)을 넘기지 않도록 상세 문서는 `.agents/rules/`에 넣지 않는다 `[docs/rules.md]`.
- **역할별 권장 모델 (`agy models` 실측; 구 `gemini-4-argon-high` 단독 모델은 제거됨)**:
  - **설계자**: 일반 대화·스펙 설계 `gemini-4-carbon-high` / 작은 작업 직접 구현(`impl: designer`) 병행 시 `gemini-pro-orchestrator`
  - **작업자**: 무거운 다단계 구현·복구 **`gemini-pro-orchestrator`**(Carbon 계획 + Hydrogen 실행 분담으로 단독 Carbon 대비 쿼터 ~24% 절감·속도 ~19% 단축; 동일 모델·Effort 중복 지정 금지) / 가벼운 단일 작업 `gemini-4-neon-high`(또는 `gemini-4-hydrogen-high`) `[agy changelog 1.5.15~1.5.17]`
  - **검토·조사**: `critical` 검토 `gemini-4-carbon-high`(1턴 독해 검토는 단독 추론 모델이 유리) / 일반 검토 `gemini-4-neon-high` / 대량 읽기·브라우저 조사 세션 내 `invoke_subagent(research)` 우선, 외부 실행 시 `gemini-4-hydrogen-high`
  - **Gemini 풀 한도 소진 시 폴백**: `AGENTS.md` 표만 별도 풀인 `claude-sonnet-5-5-high` / `claude-opus-5-5-high`로 교체해 재개한다.

## 3. 훅·스킬·저장 경로와 세션 정리
- 등록: `install.ps1 -Tools agy`가 `~/.gemini/config/hooks.json`(`agent-kit-guard`)과 `skills.json`(`entries` 1단계 스캔; `~/.agents/skills` 충돌 시 `~/.gemini` 우선)에 원본 경로를 직결한다(`agy plugin install`은 캐시 복사 방식이라 미사용) `[docs/plugins.md, json_configs.md]`.
- 규칙 파일: `AGENTS.md`와 `GEMINI.md`를 모두 자동 탐색하므로 이중 로드를 막기 위해 `AGENTS.md` 단일 파일만 둔다.
- 데이터 루트 및 정리: CLI `~/.gemini/antigravity-cli/`, App `~/.gemini/antigravity/`, IDE `~/.gemini/antigravity-ide/` 아래 `conversations/<uuid>.db`·`brain/<uuid>`에 영구 저장된다(`--conversation`은 기존 대화 재개 별칭임). `-p`/`-i` 실행의 `--log-file`(`Created conversation <uuid>`)과 `guard.mjs`의 `hc-sessions/`(`conversationId` + `created_ms`) 기록으로 `cleanup.ps1`이 휴지통 이동·`accepted.json` 보고서·공유 세션 보존 정리를 수행한다(네이티브 `agy conversations clean`은 영구 삭제함) `[실측 2026-12-01]`.
- 훅 실패 동작: 1.5.25부터 사용자·워크스페이스 `PreToolUse` 훅은 실행 오류(시간 초과·잘못된 JSON 등) 때 통과시키므로, 차단은 종료 코드 0과 `{"decision":"deny"}` 출력으로만 한다(`guard.mjs`가 이 형식이다). 정적 권한 대상이 없는 도구(`invoke_subagent`·`run_workflow`·`call_mcp_tool` 등)의 `deny`는 1.5.27 전에는 조용히 허용됐고, 1.5.27부터 헤드리스 `-p`·자율 실행에서는 거부되며 대화형에서는 1회 승인 창으로 뜬다(대화형은 실측하지 않음. 상위 AI가 대신 승인하지 않는다). 허용 때 JSON을 낸다면 `decision`을 넣는다(1.5.30 전에는 `decision` 없는 JSON이 거부됐다). 쿼터는 세션 없이 `agy usage`로 조회한다(1.5.22+) `[agy changelog]`.
- `guard.mjs` 연결점: camelCase protojson(`toolCall.{name, args}`, `conversationId`, `lastUserInput`) 입력 및 `decision: "allow"|"deny"` 출력; `edit_file`은 단일 `Target`/`Replacement`와 다중 편집 배열(1.5.22+)을 모두 검사; Lazy MCP `call_mcp_tool`(`aleph-browser` 25종)·`read_resource`의 `file://` 비밀 접근과 하위 세션 `invoke_subagent`·`run_workflow`·`swarm`·`BypassSandbox`를 차단한다 `[docs/hooks.md, guard.mjs]`.
