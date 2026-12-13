#!/usr/bin/env bats
# 다른 에이전트용 포장·설정 (템플릿 전용 — ROADMAP E3)
# 명령 원본은 .claude/commands/*.md 하나다. agy·Codex 공용 skill(.agents/skills/*/SKILL.md) 포장이
# 원본과 같은 목록·설명을 갖는지, 훅 설정이 있는 스크립트를 가리키는지 검사한다.

load helpers
ROOT="$BATS_TEST_DIRNAME/../.."

names_in() { # names_in <경로를 이름으로 바꾸는 sed 식> <경로...>
  local expr=$1; shift
  printf '%s\n' "$@" | sed -E "$expr" | LC_ALL=C sort | tr '\n' ' '
}

@test "E3: every command has a skill (and nothing extra)" {
  local want got
  want=$(names_in 's#.*/([^/]+)\.md$#\1#' "$ROOT"/.claude/commands/*.md)
  got=$(names_in 's#.*/([^/]+)/SKILL\.md$#\1#' "$ROOT"/.agents/skills/*/SKILL.md)
  expect "$want" "$got" "skill 목록"
}

@test "E3: skills point at their original and keep its description" {
  local f n desc sk
  for f in "$ROOT"/.claude/commands/*.md; do
    n=${f##*/}; n=${n%.md}; sk="$ROOT/.agents/skills/$n/SKILL.md"
    desc=$(sed -n 's/^description: *//p' "$f")
    grep -qF "\`.claude/commands/$n.md\`를 읽고" "$sk" || { echo "$n: 원본 참조 없음"; return 1; }
    grep -qxF "name: $n" "$sk" || { echo "$n: name 다름"; return 1; }
    grep -qF "description: $desc" "$sk" || { echo "$n: 설명이 원본과 다름"; return 1; }
  done
}

@test "E3: agy rule file has a valid always_on trigger" {
  # trigger가 없거나 틀리면 agy가 규칙을 조용히 버린다
  local f="$ROOT/.agents/rules/process.md"
  [[ $(sed -n 1p "$f") == '---' ]] && grep -qx 'trigger: always_on' "$f"
}

@test "E3: agy/Codex hook configs launch existing hooks through git alias" {
  local f c s
  # agy: agy.sh <훅> 변환기 / Codex: 훅을 직접
  while IFS= read -r c; do
    [[ $c =~ \.claude/hooks/agy\.sh\\\"\ agent-hook\ ([a-z-]+)\"$ ]] || { echo "agy 형식이 다름: $c"; return 1; }
    [[ -f $ROOT/.claude/hooks/${BASH_REMATCH[1]}.sh ]] || { echo "agy: 없는 훅 ${BASH_REMATCH[1]}"; return 1; }
  done < <(grep -oE '"command": *"[^"\\]*(\\.[^"\\]*)*"' "$ROOT/.agents/hooks.json")
  while IFS= read -r c; do
    [[ $c == *'git -c \"alias.agent-hook=!bash .claude/hooks/'*'.sh\" agent-hook"' ]] || { echo "Codex 형식이 다름: $c"; return 1; }
    s=$(sed -E 's#.*(\.claude/hooks/[a-z-]+\.sh).*#\1#' <<< "$c")
    [[ -f $ROOT/$s ]] || { echo "Codex: 없는 스크립트 $s"; return 1; }
  done < <(grep -oE '"command": *"[^"\\]*(\\.[^"\\]*)*"' "$ROOT/.codex/hooks.json")
  # agy에 네 훅이 모두 걸려 있다
  for s in guard spec-confirm check-file check-turn; do
    grep -qF "agent-hook $s\"" "$ROOT/.agents/hooks.json" || { echo "agy에 $s 없음"; return 1; }
  done
}

@test "E3: JSON configs parse" {
  local py
  py=$(command -v python3 || command -v python) || skip "python 없음"
  "$py" -c 'import json,sys; [json.load(open(p, encoding="utf-8")) for p in sys.argv[1:]]' \
    "$ROOT/.agents/hooks.json" "$ROOT/.codex/hooks.json" "$ROOT/.claude/settings.json"
}
