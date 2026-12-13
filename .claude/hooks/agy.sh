#!/usr/bin/env bash
# agy(Antigravity CLI) 훅 변환기 (ROADMAP E3): agy.sh <훅 이름>
# agy의 훅 입력·출력 형식이 Claude Code와 달라, 입력을 Claude 형식으로 바꿔 같은 훅을 실행하고 결과를 agy 형식으로 되돌린다.
# 훅 판정 로직은 그대로 두고, 에이전트별 차이는 이 파일에만 둔다.
#
#   입력: toolCall.args의 Path·CommandLine·Target·Replacement·Content → file_path·command·old_string·new_string·content,
#         continuationActive → stop_hook_active, conversationId → session_id
#   출력: 확인 창(ask) → {"decision":"force_ask"} (세션 중 "항상 허용"으로 넘어가지 않게), 거부 → {"decision":"deny"},
#         파일 수정 뒤 차단(block) → {"overwriteResult": 원래 결과 + 린트 오류} (agy PostToolUse는 막지 못하고 결과만 바꾼다),
#         응답 끝 차단(block) → {"decision":"continue"} (reason이 시스템 메시지로 들어가 다시 일한다),
#         경고(systemMessage)·통과 → {} (agy는 늘 JSON 객체를 기대한다)
# 부르는 법(.agents/hooks.json): git -c "alias.agent-hook=!bash .claude/hooks/agy.sh" agent-hook <훅>
#   git 별칭은 어느 셸에서든 Git Bash(Windows)·시스템 bash로, 저장소 최상위 폴더에서 실행된다.

IFS= read -r -d '' input || true
lib="${BASH_SOURCE[0]%/*}"; [[ $lib == "${BASH_SOURCE[0]}" ]] && lib=.
# shellcheck source=lib.sh
. "$lib/lib.sh" 2>/dev/null || { printf '{}'; exit 0; }
hook=${1:-}
[[ $hook =~ ^(guard|spec-confirm|check-file|check-turn)$ && -f $lib/$hook.sh ]] || { printf '{}'; exit 0; }
hook_root; export CLAUDE_PROJECT_DIR=${CLAUDE_PROJECT_DIR:-$REPLY}

# ---------- 입력 변환 ----------
field() { local v; v="$(json_field "$1")" && printf ',"%s":%s' "$2" "$(json_quote "$v")"; }
args="$(field Path file_path)$(field CommandLine command)$(field Target old_string)$(field Replacement new_string)$(field Content content)"
sid="$(json_field conversationId)" || sid=''
active=false; json_bool continuationActive && active=true
event="$(json_field hookEventName)" || event=''
claude_input="{\"session_id\":$(json_quote "$sid"),\"hook_event_name\":$(json_quote "$event"),\"stop_hook_active\":$active,\"tool_input\":{${args#,}}}"

out="$(printf '%s' "$claude_input" | bash "$lib/$hook.sh" 2>/dev/null)"

# ---------- 출력 변환 ----------
# shellcheck disable=SC2034  # $input은 lib.sh의 json_field가 읽는다
reason() { input=$out; json_field permissionDecisionReason || json_field reason; }
if [[ $out == *'"permissionDecision":"ask"'* ]]; then
  printf '{"decision":"force_ask","reason":%s}\n' "$(json_quote "$(reason)")"
elif [[ $out == *'"permissionDecision":"deny"'* ]]; then
  printf '{"decision":"deny","reason":%s}\n' "$(json_quote "$(reason)")"
elif [[ $out == *'"decision":"block"'* && $hook == check-file ]]; then
  result="$(json_field result)" || result=''
  printf '{"overwriteResult":%s}\n' "$(json_quote "${result:+$result

}$(reason)")"
elif [[ $out == *'"decision":"block"'* && $hook == check-turn ]]; then
  printf '{"decision":"continue","reason":%s}\n' "$(json_quote "$(reason)")"
else
  printf '{}\n'
fi
exit 0
