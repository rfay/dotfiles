#!/usr/bin/env bats
#
# Tests for the title and task bin/workplan-checkin records. A fake curl
# saves the file it would write, so nothing reaches GitHub.
# Run: bats tests/workplan-checkin.bats

setup() {
  CHECKIN="$BATS_TEST_DIRNAME/../bin/workplan-checkin"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$T/bin" "$T/conf/workplan" "$T/codex/sessions" "$T/claude/projects/x"
  echo fake > "$T/conf/workplan/token"
  cat > "$T/bin/curl" <<'CURL'
#!/bin/bash
for a in "$@"; do case "$a" in @*) body=${a#@} ;; esac; done
case "$*" in
  *"-X PUT"*/refreshed*) echo x >> "$OUT.refreshed"; echo '{"commit":{}}' ;;
  *"-X PUT"*) jq -r .content "$body" | base64 --decode > "$OUT"; echo '{"commit":{}}' ;;
  *"/contents/sessions/"*) [ -s "$OLD" ] && printf '{"sha":"%040d","content":"%s"}' 0 "$(base64 < "$OLD" | tr -d '\n')" || echo '{}' ;;
  *) echo '{}' ;;
esac
CURL
  chmod +x "$T/bin/curl"
  export PATH="$T/bin:$PATH" OUT="$T/out.json" OLD="$T/old.json" TMPDIR="$T" XDG_CONFIG_HOME="$T/conf"
  export CODEX_HOME="$T/codex" CLAUDE_CONFIG_DIR="$T/claude"
  ID=11111111-2222-3333-4444-555555555555
}

claude_checkin() { # transcript on stdin
  cat > "$T/claude/projects/x/$ID.jsonl"
  CLAUDE_CODE_SESSION_ID=$ID run "$CHECKIN" --register ${ISSUE:-}
  [ "$status" -eq 0 ]
}

@test "claude: records the latest AI title, and skips injected text for the task" {
  claude_checkin <<'JSONL'
{"type":"user","isMeta":true,"message":{"content":"Base directory for this skill: /x"}}
{"type":"user","message":{"content":"fix \"it\" please"}}
{"type":"ai-title","aiTitle":"First"}
{"type":"ai-title","aiTitle":"Second \"quoted\""}
JSONL
  [ "$(jq -r .title "$OUT")" = 'Second "quoted"' ]
  [ "$(jq -r .task "$OUT")" = 'fix "it" please' ]
}

@test "claude: a name the user typed wins over the AI title" {
  claude_checkin <<'JSONL'
{"type":"custom-title","customTitle":"Mine"}
{"type":"ai-title","aiTitle":"Theirs"}
JSONL
  [ "$(jq -r .title "$OUT")" = Mine ]
}

rename_call() { # SESSION_ID TITLE IS_ERROR
  jq -nc --arg s "$1" --arg t "$2" --argjson e "$3" '
    {type: "assistant", message: {content: [{type: "tool_use", id: "t-\($t)", name: "mcp__claude-code-remote__set_session_title", input: {session_id: $s, title: $t}}]}},
    {type: "user", message: {content: [{type: "tool_result", tool_use_id: "t-\($t)", is_error: $e, content: "x"}]}}'
}

@test "claude: a name set with set_session_title wins over the AI title" {
  export CLAUDE_CODE_REMOTE_SESSION_ID=cse_abc
  { rename_call session_abc Renamed false; echo '{"type":"ai-title","aiTitle":"Theirs"}'; } > "$T/in"
  claude_checkin < "$T/in"
  [ "$(jq -r .title "$OUT")" = Renamed ]
}

@test "claude: renaming another session, or a failed rename, doesn't count" {
  export CLAUDE_CODE_REMOTE_SESSION_ID=cse_abc
  { rename_call session_other Other false; rename_call session_abc Failed true
    echo '{"type":"ai-title","aiTitle":"Theirs"}'; } > "$T/in"
  claude_checkin < "$T/in"
  [ "$(jq -r .title "$OUT")" = Theirs ]
}

@test "claude: the latest given name wins" {
  export CLAUDE_CODE_REMOTE_SESSION_ID=cse_abc
  { rename_call session_abc Renamed false; echo '{"type":"custom-title","customTitle":"Mine"}'; } > "$T/in"
  claude_checkin < "$T/in"
  [ "$(jq -r .title "$OUT")" = Mine ]
}

@test "claude: no title yet" {
  claude_checkin <<<'{"type":"user","message":{"content":"hello"}}'
  [ "$(jq -r .title "$OUT")" = "" ]
  [ "$(jq -r .task "$OUT")" = hello ]
}

codex_checkin() { # THREAD_SOURCE
  echo "{\"type\":\"session_meta\",\"payload\":{\"thread_source\":\"$1\"}}" > "$T/codex/sessions/rollout-1-$ID.jsonl"
  echo "{\"id\":\"$ID\",\"thread_name\":\"Create worktree\"}" > "$T/codex/session_index.jsonl"
  unset CLAUDE_CODE_SESSION_ID
  CODEX_THREAD_ID=$ID run "$CHECKIN" --register ${ISSUE:-}
  [ "$status" -eq 0 ]
}

@test "codex: records the thread name" {
  codex_checkin user
  [ "$(jq -r .title "$OUT")" = "Create worktree" ]
}

@test "codex: doesn't record a helper thread" {
  codex_checkin guardian_review
  [ ! -e "$OUT" ]
}

hook() { # EVENT [EXTRA_JSON_FIELDS]
  rm -f "$OUT"
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"%s","transcript_path":"%s"%s}' \
    "$ID" "$T" "$1" "$T/t.jsonl" "${2:-}" | "$CHECKIN"
}
written() { for _ in $(seq 50); do [ -s "$OUT" ] && break; sleep 0.1; done; sleep 0.3; [ -s "$OUT" ]; }

@test "claude: only a session with a title or prompt rebuilds Today" {
  : > "$T/t.jsonl"
  hook SessionStart; written
  [ ! -e "$OUT.refreshed" ]
  echo '{"type":"ai-title","aiTitle":"Now named"}' > "$T/t.jsonl"
  hook Stop; written
  [ -e "$OUT.refreshed" ]
}

@test "claude: Stop is your turn, with the last message's first prose line and PRs" {
  cat > "$T/t.jsonl" <<'JSONL'
{"type":"pr-link","prRepository":"a/old","prNumber":1}
{"type":"pr-link","prRepository":"a/b","prNumber":3}
{"type":"pr-link","prRepository":"a/b","prNumber":2}
{"type":"pr-link","prRepository":"a/b","prNumber":3}
JSONL
  hook Stop ',"last_assistant_message":"## Done\n\n**Merged** [the PR](https://x/y) with `go`.\nMore"'; written
  [ "$(jq -r .turn "$OUT")" = yours ]
  [ "$(jq -r .status "$OUT")" = "Merged the PR with go." ]
  [ "$(jq -r .prs "$OUT")" = "a/b#2 a/b#3" ]
}

@test "claude: status falls back to the transcript" {
  echo '{"type":"assistant","message":{"content":[{"type":"text","text":"All set"}]}}' > "$T/t.jsonl"
  hook Stop; written
  [ "$(jq -r .status "$OUT")" = "All set" ]
}

@test "claude: a long turn is recorded as working, a quick one isn't" {
  export WORKPLAN_WORKING_SEC=1
  : > "$T/t.jsonl"
  hook UserPromptSubmit; written
  [ "$(jq -r .turn "$OUT")" = working ]
  hook UserPromptSubmit
  hook Stop
  sleep 2.5
  [ "$(jq -r .turn "$OUT")" = yours ]
}

@test "the hook prints nothing, since Claude would read it as context" {
  : > "$T/t.jsonl"
  run hook UserPromptSubmit
  [ -z "$output" ]
}

@test "claude: a session marked done keeps its status, title and end time" {
  printf '{\n  "title": "Kept",\n  "status": "PR open",\n  "ended": "2026-01-01T00:00:00Z"\n}\n' > "$OLD"
  : > "$T/t.jsonl"
  hook Stop ',"last_assistant_message":"Marked done"'; written
  [ "$(jq -r '[.title, .status, .ended] | join("|")' "$OUT")" = "Kept|PR open|2026-01-01T00:00:00Z" ]
}

repo_on() { # BRANCH: a clone of rfay/x with that branch checked out
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git init -q -b "$1" "$T/repo"
  git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
  git -C "$T/repo" remote add origin https://github.com/rfay/x.git
  git -C "$T/repo" update-ref refs/remotes/origin/main HEAD
}
where() { # check in from the clone, and print the work repo and branch
  rm -f "$OUT"
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"Stop","transcript_path":"%s"}' "$ID" "$T/repo" "$T/t.jsonl" | "$CHECKIN"
  written
  jq -r '"\(.work_repo) \(.work_branch)"' "$OUT"
}
push_result() { # OUTPUT
  jq -nc '{type:"assistant",message:{content:[{type:"tool_use",id:"a",input:{command:"git -C /y push -u rfay b"}}]}}'
  jq -nc --arg o "$1" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:"a",content:$o}]}}'
}

@test "where: an unused claude/ branch is left out, one with commits is kept" {
  : > "$T/t.jsonl"
  repo_on claude/some-name-abc123
  [ "$(where)" = "rfay/x " ]
  git -C "$T/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
  [ "$(where)" = "rfay/x claude/some-name-abc123" ]
}

@test "where: the last branch pushed replaces a claude/ branch" {
  repo_on claude/some-name-abc123
  {
    push_result $'To github.com:rfay/other.git\n * [new branch]      20261222_rfay_fix -> 20261222_rfay_fix'
    push_result $'To github.com:rfay/other.git\n ! [rejected]        nope -> nope (fetch first)'
    printf '{"type":"assis'
  } > "$T/t.jsonl"
  [ "$(where)" = "rfay/other 20261222_rfay_fix" ]
}

@test "where: a named branch that's checked out wins over an earlier push" {
  repo_on 20261222_rfay_now
  push_result $'To https://github.com/rfay/other\n   aaa..bbb  old -> old' > "$T/t.jsonl"
  [ "$(where)" = "rfay/x 20261222_rfay_now" ]
}

@test "link: a local session with Remote Control links to claude.ai" {
  unset CLAUDE_CODE_REMOTE_SESSION_ID
  echo '{"type":"user","message":{"content":"\"bridge-session\" cse_wrong"}}' > "$T/t.jsonl"
  hook Stop; written
  [ "$(jq -r .link "$OUT")" = "claude --resume $ID" ]

  echo "{\"type\":\"bridge-session\",\"sessionId\":\"$ID\",\"bridgeSessionId\":\"cse_01Abc\"}" >> "$T/t.jsonl"
  hook Stop; written
  [ "$(jq -r .link "$OUT")" = "https://claude.ai/code/session_01Abc" ]
}

@test "link: found in the running process's file, and kept once known" {
  unset CLAUDE_CODE_REMOTE_SESSION_ID
  : > "$T/t.jsonl"
  mkdir -p "$T/claude/sessions"
  echo '{"sessionId":"other","bridgeSessionId":"session_01No"}' > "$T/claude/sessions/1.json"
  echo "{\"sessionId\":\"$ID\",\"bridgeSessionId\":\"session_01Yes\"}" > "$T/claude/sessions/2.json"
  hook Stop; written
  [ "$(jq -r .link "$OUT")" = "https://claude.ai/code/session_01Yes" ]
  cp "$OUT" "$OLD"
  rm "$T/claude/sessions/2.json"
  hook Stop; written
  [ "$(jq -r .link "$OUT")" = "https://claude.ai/code/session_01Yes" ]
}

@test "note: recorded from stdin, kept by later hooks, and replaced by a new one" {
  : > "$T/claude/projects/x/$ID.jsonl"
  export CLAUDE_CODE_SESSION_ID=$ID
  run "$CHECKIN" --register 12 --note - <<'NOTE'
Fixes "a/b#1" with `go` for $5.
  Next: rfay reviews.
NOTE
  [ "$status" -eq 0 ]
  want='Fixes "a/b#1" with `go` for $5. Next: rfay reviews.'
  [[ "$output" == *"Note: $want"* ]]
  [ "$(jq -r .note "$OUT")" = "$want" ]
  [ "$(jq -r .issue "$OUT")" = 12 ]

  cp "$OUT" "$OLD"
  : > "$T/t.jsonl"
  hook Stop; written
  [ "$(jq -r .note "$OUT")" = "$want" ]

  run "$CHECKIN" --done --note "Merged"
  [ "$(jq -r .note "$OUT")" = Merged ]
  [ "$(jq -r .ended "$OUT")" != "" ]
}

@test "options: bad ones are refused without writing" {
  export CLAUDE_CODE_SESSION_ID=$ID
  run "$CHECKIN" --note
  [ "$status" -eq 1 ]
  run "$CHECKIN" --note "  "
  [ "$status" -eq 1 ]
  run "$CHECKIN" --register abc
  [ "$status" -eq 1 ]
  run "$CHECKIN" --bogus
  [ "$status" -eq 1 ]
  run "$CHECKIN" --help
  [ "$status" -eq 0 ]
  [ ! -e "$OUT" ]
}

@test "register: prints a History row for the issue, safe in a table" {
  export ISSUE=12 WORKPLAN_ACCOUNT=me@example.com CLAUDE_CODE_REMOTE_SESSION_ID=cse_abc
  claude_checkin <<<'{"type":"custom-title","customTitle":"Fix [a] | b"}'
  row=$(printf '%s\n' "$output" | grep '^History row: ')
  [[ "$row" == *" | [Fix (a) / b](https://claude.ai/code/session_abc) | me@example.com | "*" | <event> |" ]]
  [[ "$row" =~ [0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}\ M[SD]T ]]
}

@test "register: a local session's History row says how to resume it" {
  unset CLAUDE_CODE_REMOTE_SESSION_ID
  ISSUE=12 claude_checkin <<<'{"type":"custom-title","customTitle":"Mine"}'
  [[ "$output" == *"| Mine, \`claude --resume $ID\` |"* ]]
}

@test "register: no History row without an issue" {
  claude_checkin <<<'{"type":"custom-title","customTitle":"Mine"}'
  [[ "$output" != *"History row"* ]]
}
