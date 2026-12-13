#!/usr/bin/env bash
# PostToolUse 훅 (Claude Write|Edit|MultiEdit, Codex apply_patch, agy write_file|edit_file — agy.sh가 변환):
# 수정된 파일에 포매터·린터를 바로 실행한다.
# 린트 오류가 남으면 {"decision":"block","reason":…}으로 에이전트에게 되돌려 즉시 고치게 한다.
# exit 2 대신 JSON을 쓰는 이유: 다른 에이전트는 Windows에서 PowerShell 등을 거쳐 훅을 실행해 종료 코드가 바뀔 수 있다
# (PowerShell -Command는 2를 1로 바꿔 차단이 경고가 된다). JSON 판정은 Claude·Codex가 같은 뜻으로 읽고, agy.sh가 변환한다.
# 설정: .claude/hooks/checks.env (비어 있으면 아무것도 하지 않음)

# shellcheck disable=SC2034  # $input은 lib.sh의 json_field가 읽는다
IFS= read -r -d '' input || true
lib="${BASH_SOURCE[0]%/*}"; [[ $lib == "${BASH_SOURCE[0]}" ]] && lib=.
# shellcheck source=lib.sh
. "$lib/lib.sh" 2>/dev/null || exit 0
hook_root; root=$REPLY; export CLAUDE_PROJECT_DIR=$root
conf="$root/.claude/hooks/checks.env"
[ -f "$conf" ] || exit 0
# shellcheck disable=SC1090
. "$conf"
[ -n "$FORMAT_CMD$LINT_CMD" ] || exit 0

# 수정된 파일 목록 (lib.sh: JSON 이스케이프 디코딩 → Windows 경로는 bash 경로로 변환)
#   Claude·agy(agy.sh 변환): tool_input.file_path 하나
#   Codex apply_patch: tool_input.command의 패치 본문에서 "*** Add File:"·"*** Update File:"·"*** Move to:" 줄
#   (패치의 상대 경로는 입력의 cwd 기준)
files=()
if f="$(json_field file_path)"; then
  files+=("$f")
elif patch="$(json_field command)" && [[ $patch == *'*** Begin Patch'* ]]; then
  base="$(json_field cwd)" || base=$root
  base="$(to_posix_path "$base")"
  re='^\*\*\* (Add File|Update File|Move to): (.+)$'
  while IFS= read -r line; do
    line=${line%$'\r'}
    [[ $line =~ $re ]] || continue
    f=${BASH_REMATCH[2]}
    [[ $f == /* || $f =~ ^[A-Za-z]:[\\/] ]] || f="$base/$f"
    files+=("$f")
  done <<< "$patch"
fi

cd "$root" || exit 0

# 명령 문자열은 셸로 해석해 실행한다 (따옴표·&& 사용 가능). 파일 경로는 마지막 인자로 붙는다.
run_on_file() { bash -c "$1 \"\$1\"" _ "$2"; }

report=""
for file in "${files[@]}"; do
  file="$(to_posix_path "$file")"
  [[ -n $file && -f $file ]] || continue
  [[ $file =~ $FILE_PATTERN ]] || continue

  if [ -n "$FORMAT_CMD" ]; then
    run_on_file "$FORMAT_CMD" "$file" >/dev/null 2>&1
  fi

  if [ -n "$LINT_CMD" ]; then
    out="$(run_on_file "$LINT_CMD" "$file" 2>&1)"
    if [ $? -ne 0 ]; then
      report+="[자동 린트 실패] $file"$'\n'"$(printf '%s\n' "$out" | tail -n 40)"$'\n'
    fi
  fi
done

if [[ -n $report ]]; then
  log_event check-file lint-fail
  printf '{"decision":"block","reason":"%s"}\n' "$(printf '%s위 오류를 고치세요. (설정: .claude/hooks/checks.env)' "$report" | json_escape)"
fi

exit 0
