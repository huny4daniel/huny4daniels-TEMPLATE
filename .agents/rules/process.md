---
trigger: always_on
---

# 진행 절차 (agy)

AGENTS.md와 함께 세션마다 읽는다. Claude Code의 CLAUDE.md와 같은 문서를 불러온다.

@[진행 절차](../../.claude/process/PROCESS.md)

@[진행 상태](../../docs/STATUS.md)

## agy 전용

- 사람이 고를 것(선택지 있는 [질문]·[제안], [승인 요청])은 `ask_question` 도구로 묻는다. 추천안은 첫 선택지에 "(추천)", 질문 1~4개·선택지 2~4개. 절차 문서의 `AskUserQuestion`은 이 도구를 뜻한다.
- 명령(`/next`, `/wrap` 등)은 `.agents/skills/`의 skill이고, 원본은 `.claude/commands/<이름>.md`다.
- Windows에서 `bash`는 Git Bash가 아닐 수 있다(WSL). 셸 스크립트는 `git -c "alias.sh=!bash" sh <스크립트> [인자]`로 실행한다.
