#!/usr/bin/env bats
# check-file.sh (PostToolUse) · check-turn.sh (Stop) 회귀 테스트

load helpers

setup() {
  export CLAUDE_PROJECT_DIR
  CLAUDE_PROJECT_DIR=$(new_repo main)
  cd "$CLAUDE_PROJECT_DIR"
  mkdir -p .claude/hooks src
  cp "$HOOKS"/*.sh .claude/hooks/
  # 가짜 린터: BAD가 있으면 실패 / 가짜 테스트: FAILTEST가 있으면 실패, 실행 횟수 기록
  cat > lint.sh <<'EOF'
#!/usr/bin/env bash
rc=0; for f in "$@"; do grep -Hn 'BAD' "$f" && rc=1; done; exit $rc
EOF
  cat > test.sh <<'EOF'
#!/usr/bin/env bash
echo run >> .test-runs
[ "$1" = "-m" ] && [ "$2" = "not slow" ] || { echo "ARGS BROKEN: [$1] [$2]"; exit 1; }
if grep -rq 'FAILTEST' src; then echo "test FAILED"; exit 1; fi
echo ok
EOF
  cat > .claude/hooks/checks.env <<'EOF'
FILE_PATTERN='\.py$'
FORMAT_CMD=''
LINT_CMD='bash lint.sh'
TYPECHECK_CMD=''
TEST_CMD='bash test.sh -m "not slow" && echo chained'
EOF
  printf '.claude/hooks/.last-*\n.test-runs\n' > .gitignore
  echo 'x = 1' > src/a.py
  git add -A && git -c user.email=t@t -c user.name=t commit -qm base
}

turn() { stop_input "$1" | bash .claude/hooks/check-turn.sh | decision; }
runs() { [[ -f .test-runs ]] && wc -l < .test-runs | tr -d ' ' || echo 0; }

# ---------- check-turn.sh ----------

# check-turn: 코드 변경 없음 → 검사 안 함
@test "check-turn: no code change -> no checks" {
  expect pass "$(turn false)" "변경 없음"
  expect 0 "$(runs)" "테스트 실행 횟수"
}

# check-turn: 통과 → .last-pass 기록, 같은 상태는 재실행 생략
@test "check-turn: pass -> .last-pass saved, same state skipped" {
  echo 'y = 2' >> src/a.py
  expect pass "$(turn false)" "첫 통과"
  [[ -f .claude/hooks/.last-pass ]]
  expect pass "$(turn false)" "재실행"
  expect 1 "$(runs)" "같은 상태 재실행 생략"
}

# check-turn: 첫 실패 → block, 같은 상태 재실패 → warn
@test "check-turn: first failure -> block, same failure again -> warn" {
  echo '# FAILTEST' >> src/a.py
  expect block "$(turn false)" "첫 실패"
  expect warn "$(turn false)" "같은 실패"
}

# check-turn: 실패 내용이 바뀌면 다시 block
@test "check-turn: changed failure -> block again" {
  echo '# FAILTEST' >> src/a.py
  turn false >/dev/null
  echo '# FAILTEST 2' >> src/a.py
  expect block "$(turn false)" "바뀐 실패"
}

# check-turn: stop_hook_active → warn (무한 반복 방지)
@test "check-turn: stop_hook_active -> warn (no infinite loop)" {
  echo '# FAILTEST' >> src/a.py
  expect warn "$(turn true)" "stop_hook_active"
}

# check-turn: 고친 뒤 같은 실패가 재발하면 다시 block
@test "check-turn: same failure after a fix -> block again" {
  echo 'y = 2' >> src/a.py; turn false >/dev/null
  echo '# FAILTEST' >> src/a.py; turn false >/dev/null
  sed -i '/FAILTEST/d' src/a.py
  expect pass "$(turn false)" "고침"
  echo '# FAILTEST' >> src/a.py
  expect block "$(turn false)" "재발"
}

# check-turn: 셸로 만든 파일의 린트 오류도 잡는다
@test "check-turn: lint errors in files written by shell" {
  printf 'BAD = 1\n' > src/b.py
  expect block "$(turn false)" "린트"
}

# check-turn: 캐시 파일이 git에 추적돼도 같은 실패를 새 실패로 보지 않는다
@test "check-turn: tracked cache files do not turn the same failure into a new one" {
  : > .gitignore
  echo '# FAILTEST' >> src/a.py
  turn false >/dev/null
  git add -f .claude/hooks/.last-fail && git -c user.email=t@t -c user.name=t commit -qm cache
  echo '# FAILTEST 2' >> src/a.py
  expect block "$(turn false)" "첫 실패"
  expect warn "$(turn false)" "같은 실패"
}

# check-turn: 설정이 비어 있으면 아무것도 하지 않음
@test "check-turn: empty config does nothing" {
  printf "FILE_PATTERN='\\\\.py\$'\nLINT_CMD=''\nTYPECHECK_CMD=''\nTEST_CMD=''\n" > .claude/hooks/checks.env
  echo '# FAILTEST' >> src/a.py
  expect pass "$(turn false)" "빈 설정"
}

# ---------- check-file.sh ----------

# 판정: block(린트 실패, JSON으로 되돌림) / pass. 종료 코드는 늘 0 (PowerShell이 2를 1로 바꾸므로 쓰지 않음)
edit() { post_edit_input "$1" | bash .claude/hooks/check-file.sh | decision; }

# check-file: 린트 오류 → block(종료 코드 0), 고치면 pass
@test "check-file: lint error -> block (exit 0), fixed -> pass" {
  echo 'BAD = 1' >> src/a.py
  expect block "$(edit "$PWD/src/a.py")" "린트 오류"
  post_edit_input "$PWD/src/a.py" | bash .claude/hooks/check-file.sh >/dev/null || { echo "종료 코드가 0이 아님"; return 1; }
  sed -i '/BAD/d' src/a.py
  expect pass "$(edit "$PWD/src/a.py")" "고침"
}

# check-file: 대상이 아닌 파일·없는 파일은 건너뜀
@test "check-file: non-target and missing files are skipped" {
  echo BAD > notes.md
  expect pass "$(edit "$PWD/notes.md")" "대상 아님"
  expect pass "$(edit "$PWD/src/none.py")" "없는 파일"
}

# check-file: 공백이 들어간 경로
@test "check-file: path with spaces" {
  mkdir -p "src/my dir"; echo BAD > "src/my dir/c.py"
  expect block "$(edit "$PWD/src/my dir/c.py")" "공백 경로"
}

# ---------- A3: file_path JSON 파싱 ----------

is_windows() { [[ $(uname -s) == MINGW* || $(uname -s) == MSYS* || $(uname -s) == CYGWIN* ]]; }

# A3: 한글·공백이 들어간 경로
@test "A3: path with Korean and spaces" {
  mkdir -p "src/한글 폴더"; echo BAD > "src/한글 폴더/모듈 1.py"
  expect block "$(edit "$PWD/src/한글 폴더/모듈 1.py")" "한글·공백 경로"
}

# A3: 따옴표가 들어간 경로 (Windows는 파일 이름에 따옴표 불가 → 건너뜀)
@test "A3: path with quotes (skipped on Windows)" {
  is_windows && skip "Windows 파일 이름에는 따옴표를 쓸 수 없음"
  mkdir -p 'src/say "hi"'; echo BAD > 'src/say "hi"/q.py'
  expect block "$(edit "$PWD/src/say \"hi\"/q.py")" "따옴표 경로"
}

# A3: JSON 이스케이프된 Windows 경로 (C:\\a\\b)
@test "A3: JSON-escaped Windows path" {
  is_windows || skip "Windows 경로 변환은 Git Bash에서만"
  mkdir -p "src/win dir"; echo BAD > "src/win dir/w.py"
  expect block "$(edit "$(cygpath -w "$PWD/src/win dir/w.py")")" "Windows 경로"
}

# A3: json_field 이스케이프 처리
@test "A3: json_field unescaping" {
  source "$HOOKS/lib.sh"
  input='{"a":"x","description":"\"command\": \"rm -rf /\"","command":"echo \"q\" \\ \/ 한글\tt"}'
  expect $'echo "q" \\ / 한글\tt' "$(json_field command)" "디코딩"
  input='{"file_path": "C:\\work\\a \"b\".py"}'
  expect 'C:\work\a "b".py' "$(json_field file_path)" "공백 있는 키 구분자·따옴표"
  input='{"x":"y"}'
  ! json_field command
}

# A3: json_bool
@test "A3: json_bool" {
  source "$HOOKS/lib.sh"
  input='{"stop_hook_active": true}'; json_bool stop_hook_active
  input='{"stop_hook_active":false,"m":"\"stop_hook_active\": true"}'; ! json_bool stop_hook_active
}

# ---------- E3: Gemini CLI · Codex ----------

# Codex apply_patch의 PostToolUse 입력 (tool_input.command에 패치 본문, 경로는 cwd 기준 상대 경로)
codex_patch_input() {
  printf '{"session_id":"test","turn_id":"t","cwd":%s,"hook_event_name":"PostToolUse","tool_name":"apply_patch","tool_input":{"command":%s},"tool_response":"ok"}' \
    "$(json_str "$1")" "$(json_str "$2")"
}
patch_edit() { codex_patch_input "$1" "$2" | bash .claude/hooks/check-file.sh | decision; }

# E3: Codex 패치의 추가·수정 파일을 모두 린트한다
@test "E3: codex apply_patch -> lint every added/updated file" {
  echo 'BAD = 1' > src/b.py
  local p=$'*** Begin Patch\n*** Update File: src/a.py\n@@\n-x = 1\n+x = 2\n*** Add File: src/b.py\n+BAD = 1\n*** End Patch'
  expect block "$(patch_edit "$PWD" "$p")" "두 번째 파일 린트 오류"
  sed -i '/BAD/d' src/b.py
  expect pass "$(patch_edit "$PWD" "$p")" "고침"
}

# E3: 패치의 상대 경로는 입력 cwd 기준, 삭제 파일은 건너뜀
@test "E3: codex patch paths are relative to cwd, deleted files skipped" {
  mkdir -p src/sub; echo 'BAD = 1' > src/sub/c.py
  local p=$'*** Begin Patch\n*** Update File: c.py\n@@\n+BAD = 1\n*** Delete File: gone.py\n*** End Patch'
  expect block "$(patch_edit "$PWD/src/sub" "$p")" "cwd 기준 경로"
}

# E3: 패치가 아닌 command(셸 명령 등)는 무시
@test "E3: non-patch command input is ignored" {
  echo 'BAD = 1' >> src/a.py
  expect pass "$(patch_edit "$PWD" 'cat src/a.py')" "패치 아님"
}

# E3: Gemini·Codex는 git 별칭으로 저장소 최상위에서 부른다 — 하위 폴더에서 불러도,
#     CLAUDE_PROJECT_DIR이 하위 폴더(Gemini가 세션 폴더를 넣음)여도 최상위의 checks.env를 쓴다
@test "E3: git alias launcher runs hooks from repo root" {
  echo 'BAD = 1' >> src/a.py
  local d
  d=$(cd src && post_edit_input "$CLAUDE_PROJECT_DIR/src/a.py" \
    | CLAUDE_PROJECT_DIR="$CLAUDE_PROJECT_DIR/src" git -c "alias.agent-hook=!bash .claude/hooks/check-file.sh" agent-hook | decision)
  expect block "$d" "별칭으로 부른 check-file"
  echo '# FAILTEST' >> src/a.py
  d=$(cd src && stop_input false | git -c "alias.agent-hook=!bash .claude/hooks/check-turn.sh" agent-hook | decision)
  expect block "$d" "별칭으로 부른 check-turn"
}
