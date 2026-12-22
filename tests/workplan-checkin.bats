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
  CLAUDE_CODE_SESSION_ID=$ID run "$CHECKIN" --register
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

@test "claude: no title yet" {
  claude_checkin <<<'{"type":"user","message":{"content":"hello"}}'
  [ "$(jq -r .title "$OUT")" = "" ]
  [ "$(jq -r .task "$OUT")" = hello ]
}

codex_checkin() { # THREAD_SOURCE
  echo "{\"type\":\"session_meta\",\"payload\":{\"thread_source\":\"$1\"}}" > "$T/codex/sessions/rollout-1-$ID.jsonl"
  echo "{\"id\":\"$ID\",\"thread_name\":\"Create worktree\"}" > "$T/codex/session_index.jsonl"
  unset CLAUDE_CODE_SESSION_ID
  CODEX_THREAD_ID=$ID run "$CHECKIN" --register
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
