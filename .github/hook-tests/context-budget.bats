#!/usr/bin/env bats
# 컨텍스트 예산 (템플릿 전용 — ROADMAP D3)
# 세션마다 자동 로드되는 문서(CLAUDE.md, agy의 .agents/rules/process.md가 불러오는 것)가 템플릿 상태에서 상한을 넘지 않는지 검사한다.
# 규칙을 추가해 상한을 넘으면: 상세는 .claude/process/ 단계 문서로 옮기고 PROCESS.md에는 한 줄과 링크만 둔다.
# 상한을 올려야 한다면 이유를 ROADMAP D3에 적는다.

ROOT="$BATS_TEST_DIRNAME/../.."

# 바이트 기준 (한글은 UTF-8로 3바이트)
TOTAL_MAX=17408  # ROADMAP D3 "상한 조정" — 에이전트마다(진입 파일 + 불러오는 문서) 합계
declare -gA FILE_MAX=(
  [CLAUDE.md]=1024
  [.agents/rules/process.md]=1024
  [AGENTS.md]=5120
  [.claude/process/PROCESS.md]=10240
  [docs/STATUS.md]=2560
)
ENTRIES=(CLAUDE.md .agents/rules/process.md)   # 에이전트별 진입 파일. 같은 문서를 불러온다 (agy는 AGENTS.md를 스스로 읽는다)

size_of() { wc -c < "$ROOT/$1" | tr -d ' '; }
# imports_of <진입 파일>: 불러오는 문서를 저장소 경로로. Claude는 `@경로`, agy는 `@[이름](진입 파일 기준 상대 경로)`.
#   agy는 AGENTS.md를 스스로 읽으므로 agy 진입 파일에는 AGENTS.md를 더한다.
imports_of() {
  local f=$1 dir
  dir=$(dirname "$f")
  {
    grep -oE '^@[^[[:space:]][^[:space:]]*' "$ROOT/$f" | sed 's/^@//'
    grep -oE '^@\[[^]]*\]\([^)]+\)' "$ROOT/$f" | sed -E 's/^@\[[^]]*\]\(([^)]+)\)/\1/' \
      | while IFS= read -r p; do realpath -m --relative-to="$ROOT" "$ROOT/$dir/$p"; done
    [[ $f == .agents/* ]] && echo AGENTS.md
  } | LC_ALL=C sort | tr '\n' ' '
}

@test "each auto-loaded file stays under its budget" {
  local over=""
  for f in "${!FILE_MAX[@]}"; do
    local n; n=$(size_of "$f")
    if (( n > FILE_MAX[$f] )); then over+="$f: ${n} > ${FILE_MAX[$f]} bytes"$'\n'; fi
  done
  [[ -z $over ]] || { printf '자동 로드 문서 예산 초과:\n%s' "$over"; return 1; }
}

@test "auto-loaded total stays under budget (per agent)" {
  local e f total over=""
  for e in "${ENTRIES[@]}"; do
    total=$(size_of "$e")
    for f in $(imports_of "$e"); do total=$(( total + $(size_of "$f") )); done
    (( total <= TOTAL_MAX )) || over+="$e: 합계 ${total} > ${TOTAL_MAX} bytes"$'\n'
  done
  [[ -z $over ]] || { printf '%s' "$over"; return 1; }
}

@test "each agent entry file loads exactly the budgeted files" {
  # 자동 로드 대상이 늘면 이 예산 표도 함께 늘려야 한다 (SPEC.md는 필요할 때만 읽는다 — 크기가 프로젝트마다 크게 다름)
  # 정렬 순서가 로캘마다 달라지지 않도록 C 로캘로 양쪽을 정렬해 비교한다
  local e imports want
  want=$(printf '%s\n' "${!FILE_MAX[@]}" | grep -vxF -e CLAUDE.md -e .agents/rules/process.md | LC_ALL=C sort | tr '\n' ' ')
  for e in "${ENTRIES[@]}"; do
    imports=$(imports_of "$e")
    [[ $imports == "$want" ]] || { echo "$e import: $imports / 예산 표: $want"; return 1; }
  done
}
