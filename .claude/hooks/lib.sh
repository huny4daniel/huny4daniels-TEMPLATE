#!/usr/bin/env bash
# 훅 공용 함수. 각 훅이 `. lib.sh`로 불러온다 (jq 등 외부 도구 없이, 프로세스 생성 없이).
# 호출하는 쪽에서 훅 입력 JSON을 $input에 담아 둔다.
# shellcheck disable=SC2154  # $input은 불러오는 훅이 채운다

# json_field <키>: $input에서 첫 번째 "<키>": "<문자열>" 값을 디코딩해 출력. 없으면 1을 돌려준다.
#   처리하는 이스케이프: \\ \" \/ \n \t \r  (\uXXXX는 처리하지 않음 — Claude Code는 UTF-8을 그대로 보낸다)
#   이스케이프된 따옴표(\") 안의 가짜 키는 매칭되지 않는다.
json_field() {
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"(([^\"\\\\]|\\\\.)*)\""
  [[ $input =~ $re ]] || return 1
  local v="${BASH_REMATCH[1]}"
  v="${v//\\\\/$'\x01'}"
  v="${v//\\\"/\"}"
  v="${v//\\\//\/}"
  v="${v//\\n/$'\n'}"
  v="${v//\\t/$'\t'}"
  v="${v//\\r/$'\r'}"
  v="${v//$'\x01'/\\}"
  printf '%s' "$v"
}

# json_bool <키>: $input에서 "<키>": true 이면 0, 아니면 1
json_bool() {
  local re="\"$1\"[[:space:]]*:[[:space:]]*true"
  [[ $input =~ $re ]]
}

# json_escape: 표준 입력을 JSON 문자열 본문으로 (ANSI 색 코드 제거, 줄바꿈은 \n)
json_escape() {
  sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/\\t/g' -e 's/\r//g' \
    | awk 'BEGIN{ORS="\\n"} {print}'
}

# json_quote <문자열>: JSON 문자열 리터럴(따옴표 포함)로 (bash 내장만 — 프로세스 생성 없음)
json_quote() {
  local s=$1
  s=${s//\\/\\\\}; s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}; s=${s//$'\t'/\\t}; s=${s//$'\r'/\\r}
  printf '"%s"' "$s"
}

# to_posix_path <경로>: Windows 경로(C:\a\b)를 bash에서 쓸 수 있는 형태로 (Git Bash면 cygpath)
to_posix_path() {
  local p="${1//\\//}"
  if [[ $p =~ ^[A-Za-z]:/ ]] && command -v cygpath >/dev/null 2>&1; then
    cygpath -u "$p" 2>/dev/null || printf '%s' "$p"
  else
    printf '%s' "$p"
  fi
}

# hook_root: 프로젝트 루트를 REPLY에 담는다.
#   훅 파일 위치(<루트>/.claude/hooks)에서 정한다 — Claude는 "$CLAUDE_PROJECT_DIR/.claude/hooks/…"로,
#   agy·Codex는 git 별칭으로 저장소 최상위에서 ".claude/hooks/…"로 부른다.
#   환경 변수보다 위치를 먼저 보는 이유: 다른 에이전트가 넣는 프로젝트 폴더 값은 세션을 연 하위 폴더일 수 있다.
#   위치로 알 수 없으면(훅을 다른 곳에서 직접 부른 경우) CLAUDE_PROJECT_DIR, 그것도 없으면 현재 폴더.
hook_root() {
  local d="${BASH_SOURCE[0]%/*}"
  d=${d//\\//}
  if [[ $d == .claude/hooks ]]; then REPLY=.
  elif [[ $d == */.claude/hooks ]]; then REPLY=${d%/.claude/hooks}
  else REPLY=${CLAUDE_PROJECT_DIR:-.}
  fi
}

# log_event <훅> <결과> [분류] [소요ms]: 훅 판정을 .claude/metrics/events.jsonl에 한 줄 남긴다 (ROADMAP C1).
#   명령 원문·파일 내용은 남기지 않는다(비밀 값이 섞일 수 있음) — 분류 이름만.
#   기록 실패는 조용히 넘어간다(판정에 영향 없음). 날짜·세션 ID는 bash 내장으로 얻어 프로세스를 만들지 않는다.
#   HOOK_EVENT_LOG=0이면 기록하지 않는다.
log_event() {
  [[ ${HOOK_EVENT_LOG:-1} == 0 ]] && return 0
  local dir="${CLAUDE_PROJECT_DIR:-.}/.claude/metrics" ts sid='' c=${3:-} re='"session_id"[[:space:]]*:[[:space:]]*"([^"\]*)"'
  [[ -d $dir ]] || mkdir -p "$dir" 2>/dev/null || return 0
  printf -v ts '%(%Y-%m-%dT%H:%M:%S%z)T' -1
  [[ $input =~ $re ]] && sid=${BASH_REMATCH[1]}
  c=${c//\"/}; c=${c//\/}
  {
    printf '{"ts":"%s","session":"%s","hook":"%s","result":"%s"' "$ts" "$sid" "$1" "$2"
    [[ -n $c ]] && printf ',"cat":"%s"' "$c"
    [[ -n ${4:-} ]] && printf ',"ms":%s' "$4"
    printf '}\n'
  } >> "$dir/events.jsonl" 2>/dev/null || true
}
