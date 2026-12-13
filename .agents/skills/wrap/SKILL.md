---
name: wrap
description: 세션 마무리 — 진행 상태와 기록을 갱신하고 커밋 제안 (Claude Code의 /wrap 명령과 같음)
---

<!-- 원본: .claude/commands/wrap.md — 이 파일은 포장만 한다 (ROADMAP E3). 내용은 원본에서 고친다. -->

`.claude/commands/wrap.md`를 읽고 그 지시를 그대로 따른다. 사람이 함께 준 말이 있으면 참고한다.

- 지시에 `AskUserQuestion`이 나오면 에이전트의 질문 도구(agy는 `ask_question`)로, 없으면(Codex) 번호 목록으로 묻는다. 추천안은 첫 선택지에 "(추천)".
- Windows에서 `bash`는 Git Bash가 아닐 수 있다(WSL). 셸 스크립트는 `git -c "alias.sh=!bash" sh <스크립트> [인자]`로 실행한다.
