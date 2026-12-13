#!/usr/bin/env bats
# 다른 에이전트용 포장·설정 (템플릿 전용 — ROADMAP E3)
# 명령 원본은 .claude/commands/*.md 하나다. Gemini(.gemini/commands/*.toml)·Codex(.agents/skills/*/SKILL.md)
# 포장이 원본과 같은 목록·설명을 갖는지, 훅 설정이 있는 스크립트를 가리키는지 검사한다.

load helpers
ROOT="$BATS_TEST_DIRNAME/../.."

names_in() { # names_in <glob 결과를 이름으로 바꾸는 sed 식> <glob...>
  local expr=$1; shift
  printf '%s\n' "$@" | sed -E "$expr" | LC_ALL=C sort | tr '\n' ' '
}

@test "E3: every command has a Gemini command and a Codex skill (and nothing extra)" {
  local want gem cod
  want=$(names_in 's#.*/([^/]+)\.md$#\1#' "$ROOT"/.claude/commands/*.md)
  gem=$(names_in 's#.*/([^/]+)\.toml$#\1#' "$ROOT"/.gemini/commands/*.toml)
  cod=$(names_in 's#.*/([^/]+)/SKILL\.md$#\1#' "$ROOT"/.agents/skills/*/SKILL.md)
  expect "$want" "$gem" "Gemini 명령 목록"
  expect "$want" "$cod" "Codex skill 목록"
}

@test "E3: wrappers point at their original and keep its description" {
  local f n desc
  for f in "$ROOT"/.claude/commands/*.md; do
    n=${f##*/}; n=${n%.md}
    desc=$(sed -n 's/^description: *//p' "$f")
    grep -qF "@{.claude/commands/$n.md}" "$ROOT/.gemini/commands/$n.toml" || { echo "$n.toml: 원본 참조 없음"; return 1; }
    grep -qxF "description = \"$desc\"" "$ROOT/.gemini/commands/$n.toml" || { echo "$n.toml: 설명이 원본과 다름"; return 1; }
    grep -qF "\`.claude/commands/$n.md\`를 읽고" "$ROOT/.agents/skills/$n/SKILL.md" || { echo "$n SKILL.md: 원본 참조 없음"; return 1; }
    grep -qxF "name: $n" "$ROOT/.agents/skills/$n/SKILL.md" || { echo "$n SKILL.md: name 다름"; return 1; }
    grep -qF "description: $desc" "$ROOT/.agents/skills/$n/SKILL.md" || { echo "$n SKILL.md: 설명이 원본과 다름"; return 1; }
  done
}

@test "E3: Gemini/Codex hook configs launch existing hooks through git alias" {
  local f cmds c s
  for f in .gemini/settings.json .codex/hooks.json; do
    cmds=$(grep -oE '"command": *"[^"\\]*(\\.[^"\\]*)*"' "$ROOT/$f")
    [[ -n $cmds ]] || { echo "$f: 훅 명령 없음"; return 1; }
    while IFS= read -r c; do
      [[ $c == *'git -c \"alias.agent-hook=!bash .claude/hooks/'*'.sh\" agent-hook"' ]] || { echo "$f: 형식이 다름: $c"; return 1; }
      s=$(sed -E 's#.*(\.claude/hooks/[a-z-]+\.sh).*#\1#' <<< "$c")
      [[ -f $ROOT/$s ]] || { echo "$f: 없는 스크립트 $s"; return 1; }
    done <<< "$cmds"
  done
}

@test "E3: JSON configs parse" {
  local py
  py=$(command -v python3 || command -v python) || skip "python 없음"
  "$py" -c 'import json,sys; [json.load(open(p, encoding="utf-8")) for p in sys.argv[1:]]' \
    "$ROOT/.gemini/settings.json" "$ROOT/.codex/hooks.json" "$ROOT/.claude/settings.json"
}
