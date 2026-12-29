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

@test "a runner's host adds its own host.md to the copy" {
  mkdir -p "$HOME/.claude-runner" "$HOME/.agents/instructions"
  install
  ! grep -q "host.md" "$HOME/.claude/CLAUDE.md"
  echo "only on this host" > "$HOME/.agents/instructions/host.md"
  install
  [ "$(tail -1 "$HOME/.claude/CLAUDE.md")" = "only on this host" ]
  grep -q '^# Workplan check-ins' "$HOME/.claude/CLAUDE.md"
  install
  [ -z "$output" ]
  echo "changed" > "$HOME/.agents/instructions/host.md"
  install
  [ "$(tail -1 "$HOME/.claude/CLAUDE.md")" = "changed" ]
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

@test "each runner's own config directory gets copies of the skills only" {
  dirs=(.config/claude-runner/host-config .config/claude-runner/host-config-2
    .config/claude-runner/runner-3/host-config .config/claude-runner-4/host-config
    ".claude-runner/my runner/host-config")
  for dir in "${dirs[@]}"; do
    mkdir -p "$HOME/$dir/skills/other"
    echo mine > "$HOME/$dir/CLAUDE.md"
  done
  install
  echo "new step" >> "$D/claude/skills/workplan/SKILL.md"
  rm -rf "$D/claude/skills/writeup"
  install
  for dir in "${dirs[@]}"; do
    grep -q "new step" "$HOME/$dir/skills/workplan/SKILL.md"
    [ -z "$(find "$HOME/$dir" -type l)" ]
    [ ! -e "$HOME/$dir/skills/writeup" ]
    [ -d "$HOME/$dir/skills/other" ]
    [ "$(cat "$HOME/$dir/CLAUDE.md")" = mine ]
  done
  install
  [ -z "$output" ]
}

@test "a runner's config directory doesn't stop links in ~/.claude" {
  mkdir -p "$HOME/.config/claude-runner/host-config"
  install
  [ -L "$HOME/.claude/skills/workplan" ]
  [ ! -L "$HOME/.config/claude-runner/host-config/skills/workplan" ]
  [ -f "$HOME/.config/claude-runner/host-config/skills/workplan/SKILL.md" ]
}

@test "several runners that share ~/.claude, as in Coder, need nothing of their own" {
  mkdir -p "$HOME/.claude-runner/hooks/runner-"{1,2,3,4} "$HOME/.claude-runner/ddev-config/runner-"{1,2,3,4}
  install
  [ -f "$HOME/.claude/skills/workplan/SKILL.md" ]
  [ -z "$(find "$HOME/.claude" -type l)" ]
  [ -z "$(find "$HOME/.claude-runner/hooks" "$HOME/.claude-runner/ddev-config" -type f)" ]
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
