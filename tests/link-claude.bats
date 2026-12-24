#!/usr/bin/env bats
#
# Tests for how link.sh installs Claude skills and CLAUDE.md. They run only
# that part of link.sh, in a throwaway home. Run: bats tests/link-claude.bats

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  D="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$HOME/.claude" "$D"
  cp -R "$BATS_TEST_DIRNAME/../claude" "$D/claude"
  {
    echo 'set -o errexit'
    echo "DIR=$D"
    sed -n '/^# >>> claude config >>>/,/^# <<< claude config <<</p' "$BATS_TEST_DIRNAME/../link.sh"
  } > "$BATS_TEST_TMPDIR/part.sh"
}

install() { run bash "$BATS_TEST_TMPDIR/part.sh"; [ "$status" -eq 0 ]; }

@test "links on an ordinary machine, and a second run changes nothing" {
  install
  [ -L "$HOME/.claude/CLAUDE.md" ]
  [ -L "$HOME/.claude/skills/workplan" ]
  [ -f "$HOME/.agents/skills/workplan/SKILL.md" ]
  install
  [ -z "$output" ]
}

@test "a runner's host gets real files in place of the links" {
  install
  mkdir "$HOME/.claude-runner"
  install
  [ -z "$(find "$HOME/.claude" "$HOME/.claude-runner" -type l)" ]
  [ -f "$HOME/.claude/skills/workplan/SKILL.md" ]
  grep -q '^# Workplan check-ins' "$HOME/.claude/CLAUDE.md"
  ! grep -q '^@~/.agents' "$HOME/.claude/CLAUDE.md"
  # The sources the links pointed at are untouched.
  diff -r "$BATS_TEST_DIRNAME/../claude" "$D/claude"
  install
  [ -z "$output" ]
}

@test "copies follow edits and removals in the repo" {
  mkdir "$HOME/.claude-runner"
  install
  echo "new rule" >> "$D/claude/instructions/workplan.md"
  echo "new step" >> "$D/claude/skills/workplan/SKILL.md"
  rm -rf "$D/claude/skills/writeup"
  install
  grep -q "new rule" "$HOME/.claude/CLAUDE.md"
  grep -q "new step" "$HOME/.claude/skills/workplan/SKILL.md"
  [ ! -e "$HOME/.claude/skills/writeup" ]
}

@test "files and links that aren't ours are left alone" {
  mkdir -p "$HOME/.claude-runner" "$HOME/.claude/skills/workplan" "$HOME/.claude/skills/other" "$HOME/elsewhere"
  echo mine > "$HOME/.claude/skills/workplan/SKILL.md"
  echo mine > "$HOME/.claude/CLAUDE.md"
  ln -s "$HOME/elsewhere" "$HOME/.claude/skills/writeup"
  install
  [[ "$output" == *WARNING* ]]
  [ "$(cat "$HOME/.claude/skills/workplan/SKILL.md")" = mine ]
  [ "$(cat "$HOME/.claude/CLAUDE.md")" = mine ]
  [ "$(readlink "$HOME/.claude/skills/writeup")" = "$HOME/elsewhere" ]
  [ -d "$HOME/.claude/skills/other" ]
}

@test "links to skills gone from the repo are removed, others are kept" {
  ln -s "$HOME/gone" "$BATS_TEST_TMPDIR/dangling"
  install
  mv "$BATS_TEST_TMPDIR/dangling" "$HOME/.claude/skills/other"
  rm -rf "$D/claude/skills/writeup"
  install
  [ ! -L "$HOME/.claude/skills/writeup" ]
  [ -L "$HOME/.claude/skills/other" ]
  [ -L "$HOME/.claude/skills/workplan" ]
  install
  [ -z "$output" ]
}

# Runs the ddev plugin part with a stub claude that logs its arguments and
# exits with $1.
plugin() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\necho "${CLAUDE_CONFIG_DIR:-default} $*" >> "%s"\nexit %s\n' "$BATS_TEST_TMPDIR/calls" "$1" \
    > "$BATS_TEST_TMPDIR/bin/claude"
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  {
    echo 'set -o errexit'
    sed -n '/^# >>> ddev plugin >>>/,/^# <<< ddev plugin <<</p' "$BATS_TEST_DIRNAME/../link.sh"
  } > "$BATS_TEST_TMPDIR/plugin.sh"
  : > "$BATS_TEST_TMPDIR/calls"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" bash "$BATS_TEST_TMPDIR/plugin.sh"
  [ "$status" -eq 0 ]
}

@test "the ddev plugin is installed and updated, except where it is disabled" {
  mkdir "$HOME/.claude-work" "$HOME/.claude-runner"
  echo '{"enabledPlugins": {"ddev@ddev-agent-skills": false}}' > "$HOME/.claude/settings.json"
  plugin 0
  [ "$(cat "$BATS_TEST_TMPDIR/calls")" = "$HOME/.claude-work plugin marketplace add ddev/agent-skills
$HOME/.claude-work plugin install ddev@ddev-agent-skills --scope user
$HOME/.claude-work plugin marketplace update ddev-agent-skills
$HOME/.claude-work plugin update ddev@ddev-agent-skills --scope user" ]
}

@test "auto-update is turned on once, and stays off where it was turned off" {
  mkdir "$HOME/.claude-work"
  echo '{"model": "x", "extraKnownMarketplaces": {"ddev-agent-skills": {"source": {}}, "b": {"autoUpdate": false}}}' > "$HOME/.claude/settings.json"
  echo '{"extraKnownMarketplaces": {"ddev-agent-skills": {"autoUpdate": false}}}' > "$HOME/.claude-work/settings.json"
  plugin 0
  jq -e '.model == "x" and .extraKnownMarketplaces["ddev-agent-skills"].autoUpdate and (.extraKnownMarketplaces.b.autoUpdate | not)' "$HOME/.claude/settings.json"
  jq -e '.extraKnownMarketplaces["ddev-agent-skills"].autoUpdate == false' "$HOME/.claude-work/settings.json"
  plugin 0
  [ -z "$output" ]
}

@test "a failed ddev plugin install only warns" {
  plugin 1
  [[ "$output" == *"WARNING: could not install or update the ddev plugin"* ]]
}
