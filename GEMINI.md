# GEMINI.md

@AGENTS.md

@.claude/process/PROCESS.md

@docs/STATUS.md

## Gemini CLI 전용

- 사람이 고를 것(선택지 있는 [질문]·[제안], [승인 요청])은 번호 목록으로 묻는다. 추천안은 1번에 "(추천)", 질문 1~4개·선택지 2~4개.
- 명령(`/next`, `/wrap` 등)은 `.claude/commands/<이름>.md`가 원본이다. 문서에 `AskUserQuestion`이 나오면 위 방식으로 묻는다.
- Windows에서 `bash`는 Git Bash가 아닐 수 있다(WSL). 셸 스크립트는 `git -c "alias.sh=!bash" sh <스크립트> [인자]`로 실행한다.
- 위험 명령·SPEC 판단 확정은 훅이 아니라 Gemini 승인 창이 확인한다(`.gemini/policies/`). 자동 승인(YOLO)으로 돌리지 않는다.
