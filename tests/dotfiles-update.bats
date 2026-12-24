#!/usr/bin/env bats
#
# Tests for bin/dotfiles-update and the ~/.coder-startup.sh block link.sh
# writes, in a throwaway home with local repos. Run: bats tests/dotfiles-update.bats

setup() {
  T="$BATS_TEST_TMPDIR"
  export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$HOME"
  printf '[user]\n\tname = t\n\temail = t@example.com\n' > "$HOME/.gitconfig"
  git init -q -b main "$T/up"
  mkdir "$T/up/bin"
  cp "$BATS_TEST_DIRNAME/../bin/dotfiles-update" "$T/up/bin/"
  printf '#!/bin/bash\necho linked >> "$HOME/linked"\n' > "$T/up/link.sh"
  chmod +x "$T/up/link.sh"
  git -C "$T/up" add -A
  git -C "$T/up" commit -q -m one
  git clone -q "$T/up" "$T/dot"
  U="$T/dot/bin/dotfiles-update"
}

teardown() {
  if [ -f "$HOME/.cache/dotfiles-update.pid" ]; then
    pid=$(cat "$HOME/.cache/dotfiles-update.pid")
    pkill -P "$pid" || true
    kill "$pid" 2>/dev/null || true
  fi
}

push_change() { git -C "$T/up" commit -q --allow-empty -m "$1"; }

@test "updates and re-runs link.sh, and only when something changed" {
  run "$U"
  [[ "$output" == *"up to date"* ]]
  [ ! -e "$HOME/linked" ]
  push_change two
  run "$U"
  [[ "$output" == *"updated"* ]]
  [ -e "$HOME/linked" ]
}

@test "falls back to the public URL when origin can't be reached" {
  push_change two
  git -C "$T/dot" remote set-url origin "$T/nowhere"
  DOTFILES_UPDATE_URL="$T/up" run "$U"
  [[ "$output" == *"updated"* ]]
  [ "$(git -C "$T/dot" log -1 --format=%s)" = two ]
}

@test "--every updates at once, and a second one exits" {
  push_change two
  "$U" --every 10 >/dev/null 2>&1 3>&- &
  for _ in $(seq 50); do [ -e "$HOME/linked" ] && break; sleep 0.1; done
  [ -e "$HOME/linked" ]
  first=$(cat "$HOME/.cache/dotfiles-update.pid")
  run timeout 5 "$U" --every 10
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.cache/dotfiles-update.pid")" = "$first" ]
}

@test "--every needs a number" {
  run "$U" --every
  [ "$status" -eq 2 ]
  run "$U" --every 0
  [ "$status" -eq 2 ]
}

startup() { # run link.sh's block, without ~/bin so no updater starts
  {
    grep -E '^MARK_(BEGIN|END)=' "$BATS_TEST_DIRNAME/../link.sh"
    sed -n '/^# >>> coder startup >>>/,/^# <<< coder startup <<</p' "$BATS_TEST_DIRNAME/../link.sh"
  } > "$T/part.sh"
  run bash "$T/part.sh"
  [ "$status" -eq 0 ]
}

@test "coder startup: keeps the user's script, and a second run changes nothing" {
  export CODER_WORKSPACE_NAME=x
  printf '#!/usr/bin/env bash\ncd ~/my-site && ddev start\n' > "$HOME/.coder-startup.sh"
  startup
  [ -x "$HOME/.coder-startup.sh" ]
  bash -n "$HOME/.coder-startup.sh"
  [ "$(grep -c '^#!' "$HOME/.coder-startup.sh")" -eq 1 ]
  [ "$(tail -1 "$HOME/.coder-startup.sh")" = 'cd ~/my-site && ddev start' ]
  before=$(cat "$HOME/.coder-startup.sh")
  startup
  [ -z "$output" ]
  [ "$(cat "$HOME/.coder-startup.sh")" = "$before" ]
}

@test "coder startup: does nothing off Coder" {
  unset CODER_WORKSPACE_NAME
  startup
  [ ! -e "$HOME/.coder-startup.sh" ]
}
