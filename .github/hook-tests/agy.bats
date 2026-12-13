#!/usr/bin/env bats
# agy.sh (agy 훅 변환기, ROADMAP E3) 회귀 테스트
# agy 형식 입력 → Claude 형식으로 바꿔 같은 훅 실행 → agy 형식 출력인지 본다.

load helpers

setup() {
  local d; d=$(new_repo main)
  cd "$d"
  unset CLAUDE_PROJECT_DIR
  mkdir -p .claude/hooks src docs
  cp "$HOOKS"/*.sh .claude/hooks/
  cat > lint.sh <<'X'
#!/usr/bin/env bash
rc=0; for f in "$@"; do grep -Hn 'BAD' "$f" && rc=1; done; exit $rc
X
  cat > test.sh <<'X'
#!/usr/bin/env bash
if grep -rq 'FAILTEST' src; then echo "test FAILED"; exit 1; fi
X
  cat > .claude/hooks/checks.env <<'X'
FILE_PATTERN='\.py$'
FORMAT_CMD=''
LINT_CMD='bash lint.sh'
TYPECHECK_CMD=''
TEST_CMD='bash test.sh'
X
  printf '## F-01\n\n- **F-01.1** 저장 [제안]\n' > docs/SPEC.md
  printf '.claude/hooks/.last-*\n.claude/hooks/.ask-off\n.claude/metrics/\n' > .gitignore
  echo 'x = 1' > src/a.py
  git add -A && git -c user.email=t@t -c user.name=t commit -qm base
}

# agy_input <이벤트> <도구 이름> <args JSON> [추가 필드 JSON]
agy_input() {
  printf '{"conversationId":"c1","cwd":%s,"hookEventName":"%s","lastUserInput":"\\"CommandLine\\": \\"rm -rf /\\"","stepIdx":1,"toolCall":{"args":%s,"id":"x","name":"%s"},"workspacePaths":[%s]%s}' \
    "$(json_str "$PWD")" "$1" "$3" "$2" "$(json_str "$PWD")" "${4:-}"
}
# agy처럼 부른다: git 별칭으로 저장소 최상위에서
agy() { git -c "alias.agent-hook=!bash .claude/hooks/agy.sh" agent-hook "$@"; }
cmd_args() { printf '{"CommandLine":%s,"WaitMsBeforeAsync":5000}' "$(json_str "$1")"; }

@test "agy: dangerous command -> force_ask with guard reason" {
  local out; out=$(agy_input PreToolUse run_command "$(cmd_args 'git push origin main')" | agy guard)
  [[ $out == '{"decision":"force_ask","reason":"[main 반영]'* ]] || { echo "$out"; return 1; }
}

@test "agy: harmless command -> {} (user text is not judged)" {
  # lastUserInput 안의 \"CommandLine\": \"rm -rf /\"는 명령이 아니다
  expect '{}' "$(agy_input PreToolUse run_command "$(cmd_args 'ls -la')" | agy guard)" "통과"
}

@test "agy: .ask-off -> no confirmation" {
  touch .claude/hooks/.ask-off
  expect '{}' "$(agy_input PreToolUse run_command "$(cmd_args 'git push origin main')" | agy guard)" "자체 승인"
}

@test "agy: SPEC proposed -> confirmed edit -> force_ask" {
  local args out
  args=$(printf '{"Path":%s,"Target":"저장 [제안]","Replacement":"저장 [확정]"}' "$(json_str "$PWD/docs/SPEC.md")")
  out=$(agy_input PreToolUse edit_file "$args" | agy spec-confirm)
  [[ $out == '{"decision":"force_ask","reason":"[사람 확인] spec 판단을 확정합니다: F-01.1(제안→확정)'* ]] || { echo "$out"; return 1; }
}

@test "agy: lint failure after edit -> overwriteResult keeps result and adds errors" {
  echo 'BAD = 1' >> src/a.py
  local args out
  args=$(printf '{"Path":%s,"Target":"x","Replacement":"y"}' "$(json_str "$PWD/src/a.py")")
  out=$(agy_input PostToolUse edit_file "$args" ',"result":"Made 1 replacement","error":""' | agy check-file)
  [[ $out == '{"overwriteResult":"Made 1 replacement\n\n[자동 린트 실패]'* ]] || { echo "$out"; return 1; }
  sed -i '/BAD/d' src/a.py
  expect '{}' "$(agy_input PostToolUse edit_file "$args" ',"result":"ok"' | agy check-file)" "고침"
}

@test "agy: failing checks at stop -> continue, continuationActive -> {}" {
  echo '# FAILTEST' >> src/a.py
  local out
  out=$(agy_input Stop "" '{}' ',"continuationActive":false,"executionNum":0' | agy check-turn)
  [[ $out == '{"decision":"continue","reason":"자동 검사'* ]] || { echo "$out"; return 1; }
  echo '# FAILTEST 2' >> src/a.py
  expect '{}' "$(agy_input Stop "" '{}' ',"continuationActive":true' | agy check-turn)" "이어진 응답은 경고만(agy는 표시 안 함)"
}

@test "agy: unknown hook name -> {}" {
  expect '{}' "$(agy_input PreToolUse run_command "$(cmd_args 'rm -rf /')" | agy rm)" "모르는 훅"
}

@test "Claude: .ask-off skips guard and spec-confirm confirmation (deny is kept by design)" {
  export CLAUDE_PROJECT_DIR=$PWD
  expect ask "$(pre_tool_input 'git push origin main' | bash .claude/hooks/guard.sh | decision)" "기본은 확인 창"
  touch .claude/hooks/.ask-off
  expect pass "$(pre_tool_input 'git push origin main' | bash .claude/hooks/guard.sh | decision)" "자체 승인"
  local in
  in=$(printf '{"tool_name":"Edit","tool_input":{"file_path":%s,"old_string":"저장 [제안]","new_string":"저장 [확정]"}}' "$(json_str "$PWD/docs/SPEC.md")")
  expect pass "$(printf '%s' "$in" | bash .claude/hooks/spec-confirm.sh | decision)" "spec 확정도 자체 승인"
}
