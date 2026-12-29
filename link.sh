#!/bin/bash
#
# Sets up this dotfiles repo on the current machine.
#
# Most files are symlinked directly into $HOME. The shell startup files
# (.bash_profile, .bashrc, .zshrc) are the exception: those are files a
# fresh OS install, package manager, or another tool may already own, so
# instead of replacing them outright we inject a small "source this repo"
# block into whatever is already there (backing up any pre-existing
# content first). See the "How the shell rc files are wired up" section
# of README.md for details.

set -o errexit

LINKITEMS=".gitconfig .gitconfig.linux .gitconfig-wsl2 .gitignore .oh-my-zsh .ssh/allowed_signers bin/cc-as.sh bin/cc-remote-control.sh bin/code-as.sh bin/brewlink_ddev.sh bin/relink_ddev.sh bin/switchcompose.sh bin/unlink_ddev.sh bin/wsl2setup.sh bin/git-ssh-sign bin/gh-approved bin/workplan-checkin bin/dotfiles-update"
NOLINKITEMS=".bash_sshagent"

# target (relative to $HOME) -> source (relative to this repo)
INJECTITEMS=".bash_profile:shell/bash_profile .bashrc:shell/bashrc .zshrc:shell/zshrc"

MARK_BEGIN="# >>> rfay dotfiles: do not edit between these markers, edit the repo instead >>>"
MARK_END="# <<< rfay dotfiles <<<"

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

case "$OSTYPE" in
  msys|cygwin)
    # Only login shells get this from shell/bash_profile, and without it
    # `ln -s` makes copies. Try it first: where Windows won't allow symlinks,
    # it makes `ln -s` fail, which would stop this script partway.
    probe=$(mktemp -d)
    if MSYS=winsymlinks:nativestrict ln -s "$DIR/link.sh" "$probe/link" 2>/dev/null; then
      export MSYS=winsymlinks:nativestrict
    else
      echo "WARNING: Windows won't let this shell create symlinks, so 'ln -s' below" >&2
      echo "  makes copies that go stale. Turn on Developer Mode (or use an elevated" >&2
      echo "  shell), then re-run this script. See README.md for details." >&2
      unset MSYS
    fi
    rm -f "$probe/link"
    rmdir "$probe"
    # jq and claude, used below, can fail over ssh without this.
    . "$DIR/shell/winget_path"
    ;;
esac

# Hooks don't travel with a clone, so turn on the secret-blocking
# pre-commit hook here. This repo is public.
git -C "$DIR" config core.hooksPath githooks
# The hook falls back to its own patterns without gitleaks, but gitleaks
# knows far more token formats.
if ! command -v gitleaks >/dev/null 2>&1; then
  case "$OSTYPE" in
    darwin*) gitleaks_install="brew install gitleaks" ;;
    msys|cygwin) gitleaks_install="winget install Gitleaks.Gitleaks" ;;
    *) gitleaks_install="sudo apt install gitleaks (or brew install gitleaks)" ;;
  esac
  echo "NOTE: gitleaks is not installed, so the pre-commit secret check uses" >&2
  echo "  only its built-in patterns. Install it with: $gitleaks_install" >&2
fi

mkdir -p ~/bin ~/.ssh
chmod 700 ~/.ssh
set -x
for item in $LINKITEMS; do
  # A plain copy identical to the repo's would otherwise block the link and
  # miss later edits; a copy that differs is left for the user to sort out.
  if [ -f ~/$item ] && [ ! -L ~/$item ] && cmp -s ~/$item ${DIR}/$item; then
    rm ~/$item
  fi
  # Coder's template and git itself create a real ~/.gitconfig. The Claude
  # runner keeps rewriting its own, so leave that one in place. Runners live in
  # ~/.claude-runner or ~/claude-runner.
  if [ "$item" = .gitconfig ] && [ -f ~/$item ] && [ ! -L ~/$item ]; then
    { [ -d ~/.claude-runner ] || [ -d ~/claude-runner ]; } && continue
    backup=~/$item.pre-dotfiles.bak
    [ -e "$backup" ] && backup=$backup.$(date +%Y%m%d%H%M%S)
    mv ~/$item "$backup"
    echo "Backed up existing ~/$item to $backup"
  fi
  [ ! -L ~/$item ] && ln -s ${DIR}/$item ~/$item
done
set +x

# Links to files this repo no longer has.
for item in bin/op-ssh-sign-wsl.sh; do
  if [ -L ~/$item ] && [ "$(readlink ~/$item)" = "${DIR}/$item" ]; then
    rm ~/$item
    echo "Removed ~/$item, which this repo no longer has"
  fi
done

inject() {
  local target=$1 source_rel=$2
  local target_path="$HOME/$target"
  local source_path="${DIR}/${source_rel}"

  # Migrate machines set up under the old scheme, where $target was itself
  # a symlink straight into this repo: drop the symlink so it can become a
  # real file with the sourcing block below.
  if [ -L "$target_path" ]; then
    case "$(readlink "$target_path")" in
      "$DIR"/*) rm "$target_path" ;;
    esac
  fi

  if [ -e "$target_path" ]; then
    if grep -qF "$MARK_BEGIN" "$target_path"; then
      return 0 # already injected
    fi
    cp "$target_path" "${target_path}.pre-dotfiles.bak"
    echo "Backed up existing $target_path to ${target_path}.pre-dotfiles.bak"
  else
    touch "$target_path"
  fi

  # Write $HOME rather than its expansion when the repo is under it, so the
  # block survives a moved or renamed home directory.
  local source_ref="$source_path"
  case "$source_path" in
    "$HOME"/*) source_ref="\$HOME/${source_path#"$HOME"/}" ;;
  esac

  {
    echo ""
    echo "$MARK_BEGIN"
    echo "[ -r \"$source_ref\" ] && source \"$source_ref\""
    echo "$MARK_END"
  } >> "$target_path"
  echo "Wired $target_path to source $source_path"
}

for pair in $INJECTITEMS; do
  inject "${pair%%:*}" "${pair#*:}"
done

# The 1Password SSH agent bridges are per-platform: a Parallels guest relays
# to the macOS host at 10.211.55.2:2222, and WSL2 relays to the Windows named
# pipe through npiperelay.exe. shell/bash_profile sets SSH_AUTH_SOCK to the
# socket each unit serves, so the two halves have to ship together.
install_1password_bridge() {
  local unit=$1 purpose=$2
  local unit_dir="$HOME/.config/systemd/user"
  local source_path="${DIR}/systemd/${unit}"

  if ! command -v socat >/dev/null 2>&1; then
    echo "WARNING: socat is not installed; skipping $unit. Install it" >&2
    echo "  (sudo apt install socat) and re-run this script, or ssh via the" >&2
    echo "  1Password agent will not work." >&2
    return 0
  fi

  mkdir -p "$unit_dir"

  # Migrate machines where the unit was hand-created as a real file before it
  # was tracked here, so it can become a symlink into the repo like everything
  # else. Anything that is not already our symlink gets backed up first.
  if [ -L "$unit_dir/$unit" ]; then
    [ "$(readlink "$unit_dir/$unit")" = "$source_path" ] || rm "$unit_dir/$unit"
  elif [ -e "$unit_dir/$unit" ]; then
    cp "$unit_dir/$unit" "$unit_dir/${unit}.pre-dotfiles.bak"
    echo "Backed up existing $unit_dir/$unit to $unit_dir/${unit}.pre-dotfiles.bak"
    rm "$unit_dir/$unit"
  fi

  [ -L "$unit_dir/$unit" ] || ln -s "$source_path" "$unit_dir/$unit"

  # A --user systemctl needs a session bus to talk to; it is missing in
  # things like a docker build or a plain `ssh host ./link.sh`.
  if ! systemctl --user show-environment >/dev/null 2>&1; then
    echo "Linked $unit, but no user systemd session is available to enable it."
    echo "  Run this once from a normal login session:"
    echo "    systemctl --user daemon-reload && systemctl --user enable --now $unit"
    return 0
  fi

  systemctl --user daemon-reload
  systemctl --user enable --now "$unit"
  echo "Enabled $unit ($purpose)"
}

# The WSL2 unit can't see the Windows PATH, and npiperelay.exe's real path
# contains the Windows username, so give it a fixed path in ~/bin.
link_npiperelay() {
  local target
  target=$(type -ap npiperelay.exe | grep -v "^$HOME/bin/" | head -n 1)
  if [ -z "$target" ]; then
    echo "WARNING: WSL2 detected but npiperelay.exe is not on PATH; skipping" >&2
    echo "  the 1Password bridge. Run 'winget install albertony.npiperelay' in" >&2
    echo "  PowerShell, open a new WSL2 shell, and re-run this script." >&2
    return 1
  fi
  ln -sfn "$target" ~/bin/npiperelay.exe
}

case "$(systemd-detect-virt 2>/dev/null)" in
  parallels)
    install_1password_bridge 1password-bridge.service "1Password SSH agent bridge to Parallels host"
    ;;
  wsl)
    link_npiperelay && install_1password_bridge 1password-wsl2-bridge.service "1Password SSH agent bridge to Windows"
    ;;
esac

# On Windows, 1Password's SSH agent is a named pipe that only Windows OpenSSH
# can use; git-for-windows bundles its own ssh, which can't. Point git at the
# Windows one in the machine-local config, since the shared .gitconfig is also
# used on macOS/Linux. This covers git run outside git-bash (VS Code, etc.);
# shell/bash_profile handles plain `ssh` in git-bash.
# Without 1Password there is no such pipe, so leave git's own ssh alone, and
# take back the setting if an earlier run added it.
windows_1password_installed() {
  local f localapp=""
  [ -n "$LOCALAPPDATA" ] && localapp=$(cygpath -u "$LOCALAPPDATA")
  for f in "$localapp/1Password/app/8/1Password.exe" \
           "/c/Program Files/1Password/app/8/1Password.exe" \
           "$localapp/Microsoft/WindowsApps/op-ssh-sign.exe"; do
    [ -e "$f" ] && return 0
  done
  return 1
}

configure_windows_git_ssh() {
  local win_ssh="C:/Windows/System32/OpenSSH/ssh.exe"
  case "$OSTYPE" in msys|cygwin) ;; *) return 0 ;; esac
  if ! windows_1password_installed; then
    if [ "$(git config --file ~/.gitconfig.local core.sshCommand 2>/dev/null)" = "$win_ssh" ]; then
      git config --file ~/.gitconfig.local --unset core.sshCommand
      echo "Removed core.sshCommand from ~/.gitconfig.local: 1Password isn't installed"
    fi
    return 0
  fi
  [ -x "/c/Windows/System32/OpenSSH/ssh.exe" ] || return 0
  [ "$(git config --file ~/.gitconfig.local core.sshCommand 2>/dev/null)" = "$win_ssh" ] && return 0
  git config --file ~/.gitconfig.local core.sshCommand "$win_ssh"
  echo "Set core.sshCommand=$win_ssh in ~/.gitconfig.local (1Password SSH agent)"
}

configure_windows_git_ssh

# A gpg.ssh.program can only sign or fail, so on a host where nothing can
# sign, every commit would fail. There, write ~/.gitconfig.no-signer to turn
# signing off; both global configs include it before ~/.gitconfig.local,
# which can still turn signing back on. Removed once a signer turns up.
configure_signing_fallback() {
  local target="$HOME/.gitconfig.no-signer" header="# Written by rfay dotfiles link.sh"
  if "$DIR/bin/git-ssh-sign" --check >/dev/null 2>&1; then
    if [ -f "$target" ] && grep -qF "$header" "$target"; then
      rm "$target"
      echo "Removed $target: this host can sign commits now"
    fi
    return 0
  fi
  [ -f "$target" ] && return 0
  {
    echo "$header: no 1Password signer, and no ssh-agent"
    echo "# with the signing key, when it last ran. Re-run link.sh once one exists."
    echo "[commit]"
    echo "	gpgsign = false"
  } > "$target"
  echo "Wrote $target: nothing on this host can sign, so commits are unsigned"
}

configure_signing_fallback

# On macOS, give 1Password's agent socket the same ~/.1password/agent.sock path
# it has on WSL2, so ~/.ssh/config can use one IdentityAgent line with no
# space to quote. This is the optional symlink in 1Password's setup docs.
link_macos_1password_sock() {
  local sock="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  case "$OSTYPE" in darwin*) ;; *) return 0 ;; esac
  if [ -L ~/.1password/agent.sock ] || [ -e ~/.1password/agent.sock ]; then return 0; fi
  mkdir -p ~/.1password
  ln -s "$sock" ~/.1password/agent.sock
  echo "Linked ~/.1password/agent.sock to 1Password's SSH agent socket"
}

link_macos_1password_sock

# ~/.ssh/config is also written by Coder, OrbStack, and Upsun, so rather than
# owning it, put Includes of this repo's .ssh/*.conf in a marker block at the
# top. An Include has to come before the first Host line to apply everywhere.
# .ssh/1password.conf is macOS-only; .ssh/testbots.conf is for every platform.
include_ssh_config() {
  local target="$HOME/.ssh/config" conf block current
  local confs="testbots.conf"
  case "$OSTYPE" in darwin*) confs="1password.conf testbots.conf" ;; esac
  block=""
  for conf in $confs; do
    [ -L ~/.ssh/$conf ] || [ -e ~/.ssh/$conf ] || ln -s "${DIR}/.ssh/$conf" ~/.ssh/$conf
    block="${block}Include $conf
"
  done

  if [ -e "$target" ] && grep -qF "$MARK_BEGIN" "$target"; then
    current=$(awk -v b="$MARK_BEGIN" -v e="$MARK_END" '$0 == e { exit } inside { print } $0 == b { inside = 1 }' "$target")
    [ "$current" = "$(printf '%s' "$block")" ] && return 0
    # Swap the lines between the markers for the current block.
    SSH_BLOCK="$block" awk -v b="$MARK_BEGIN" -v e="$MARK_END" '
      $0 == b { print; printf "%s", ENVIRON["SSH_BLOCK"]; skip = 1; next }
      $0 == e { skip = 0 }
      !skip { print }
    ' "$target" > "${target}.dotfiles.tmp"
  else
    if [ -e "$target" ]; then
      cp "$target" "${target}.pre-dotfiles.bak"
      echo "Backed up existing $target to ${target}.pre-dotfiles.bak"
    fi
    {
      echo "$MARK_BEGIN"
      printf "%s" "$block"
      echo "$MARK_END"
      echo ""
      [ -e "$target" ] && cat "$target"
    } > "${target}.dotfiles.tmp"
  fi
  chmod 600 "${target}.dotfiles.tmp"
  mv "${target}.dotfiles.tmp" "$target"
  echo "Wired $target to include $confs from ~/.ssh"
}

include_ssh_config

# launchd agents are copied, not symlinked, because launchd doesn't reliably
# load a symlinked plist at login. A changed plist is reloaded in place.
install_launch_agent() {
  local label=$1
  local source_path="${DIR}/launchd/${label}.plist"
  local target="$HOME/Library/LaunchAgents/${label}.plist"
  local domain="gui/$(id -u)"

  [ -f "$target" ] && cmp -s "$source_path" "$target" && return 0
  mkdir -p ~/Library/LaunchAgents
  if [ -f "$target" ]; then
    # Outside LaunchAgents, so launchd never sees the backup.
    mkdir -p ~/Library/LaunchAgents.pre-dotfiles
    cp "$target" ~/Library/LaunchAgents.pre-dotfiles/
    echo "Backed up existing $target to ~/Library/LaunchAgents.pre-dotfiles/"
  fi
  cp "$source_path" "$target"
  launchctl bootout "$domain/$label" 2>/dev/null || true
  if launchctl bootstrap "$domain" "$target"; then
    echo "Loaded launchd agent $label"
  else
    echo "WARNING: copied $target but could not load it; it will load at next login." >&2
  fi
}

case "$OSTYPE" in
  darwin*)
    install_launch_agent com.1password.SSH_AUTH_SOCK
    # The Parallels guest's bridge unit connects to this listener.
    if [ -d "/Applications/Parallels Desktop.app" ]; then
      if command -v socat >/dev/null 2>&1; then
        install_launch_agent com.1password.socat
      else
        echo "WARNING: Parallels is installed but socat is not; skipping the" >&2
        echo "  1Password bridge listener. Run 'brew install socat' and re-run." >&2
      fi
    fi
    ;;
esac

# >>> claude config >>> (tests/link-claude.bats runs this part)
# A Claude runner copies ~/.claude into each session it starts, and leaves out
# symlinks that lead outside it, so a runner's host needs real files there.
# Copies are marked, so a later run updates them and never touches others.
runner_host() { [ -d ~/.claude-runner ] || [ -d ~/claude-runner ]; }
COPY_MARK=".copied-from-rfay-dotfiles"

# A runner started with SELF_HOSTED_RUNNER_HOST_CONFIG_DIR copies that
# directory instead of ~/.claude. A host with several runners can have one for
# each, as claude-runner/host-config-2, claude-runner/runner-2/host-config or
# claude-runner-2/host-config. Prints those that exist, one per line.
runner_config_dirs() {
  local dir
  for dir in "$HOME"/.config/claude-runner*/{,*/}host-config*/ "$HOME"/.claude-runner*/{,*/}host-config*/; do
    [ ! -d "$dir" ] || echo "${dir%/}"
  done
}

# ours SOURCE TARGET: whether TARGET is free, or this script made it.
ours() {
  if [ -L "$2" ]; then [ "$(readlink "$2")" = "$1" ]; return; fi
  [ ! -e "$2" ] || [ -e "$2/$COPY_MARK" ]
}

# Each skill is installed on its own, not the whole skills directory, because
# other tools (spec-kitty, decodie) install their own skills there too.
# cc-as.sh profiles (~/.claude-<name>) get the same skills.
install_claude_skills() {
  local config_dir skill name target copy runner_dirs
  runner_dirs=$(runner_config_dirs)
  mkdir -p ~/.claude/skills
  while IFS= read -r config_dir; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    copy=""
    if runner_host || grep -qxF -- "$config_dir" <<< "$runner_dirs"; then copy=1; fi
    mkdir -p "$config_dir/skills"
    for skill in "$DIR"/claude/skills/*/; do
      skill=${skill%/}
      name=$(basename "$skill")
      target="$config_dir/skills/$name"
      if ! ours "$skill" "$target"; then
        echo "WARNING: $target exists and isn't from these dotfiles; leaving it alone." >&2
        continue
      fi
      if [ -n "$copy" ]; then
        [ ! -L "$target" ] && diff -r -x "$COPY_MARK" "$skill" "$target" >/dev/null 2>&1 && continue
        rm -rf "$target"
        cp -R "$skill" "$target"
        touch "$target/$COPY_MARK"
        echo "Copied Claude skill $name into $config_dir/skills"
      else
        [ -L "$target" ] && continue
        rm -rf "$target"
        ln -s "$skill" "$target"
        echo "Linked Claude skill $name into $config_dir/skills"
      fi
    done
    # Drop links to and copies of skills that are gone from the repo.
    for target in "$config_dir"/skills/*; do
      name=$(basename "$target")
      [ ! -d "$DIR/claude/skills/$name" ] || continue
      if [ -L "$target" ]; then
        [ "$(readlink "$target")" = "$DIR/claude/skills/$name" ] || continue
        rm -f "$target"
      elif [ -e "$target/$COPY_MARK" ]; then
        rm -rf "$target"
      else
        continue
      fi
      echo "Removed Claude skill $name from $config_dir/skills"
    done
  done < <(printf '%s\n' "$HOME/.claude" "$HOME"/.claude-*/ "$runner_dirs")
}

install_claude_skills

# Codex and other agents read the workplan skill from here.
mkdir -p ~/.agents/skills
if [ ! -e ~/.agents/skills/workplan ] && [ ! -L ~/.agents/skills/workplan ]; then
  ln -s "$DIR/claude/skills/workplan" ~/.agents/skills/workplan
  echo "Linked skill workplan into ~/.agents/skills"
fi

# Global Claude Code instructions, in the same config directories: a link, or
# on a runner's host a copy with its imports filled in. An existing file with
# the same content is replaced; one that differs is left alone, so
# instructions written on this machine aren't lost.
install_claude_md() {
  local config_dir target line file text src="$DIR/claude/CLAUDE.md"
  local mark="<!-- Copied by link.sh in rfay/dotfiles. Edit claude/CLAUDE.md there, not this file. -->"
  text=$mark
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "@~/.agents/instructions/"*)
        file="$DIR/claude/instructions/${line##*/}"
        # host.md is this machine's own file, so it isn't in the repo.
        [ -f "$file" ] || file="$HOME/.agents/instructions/${line##*/}"
        [ -f "$file" ] || continue
        line="
$(cat "$file")" ;;
    esac
    text="$text
$line"
  done < "$src"
  for config_dir in "$HOME/.claude" "$HOME"/.claude-*/; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    target="$config_dir/CLAUDE.md"
    if ! ours "$src" "$target" && ! cmp -s "$target" "$src" &&
       [ "$(head -1 "$target")" != "$mark" ]; then
      echo "WARNING: $target differs from claude/CLAUDE.md; leaving it alone." >&2
      echo "  Merge it into the repo copy, remove it, and re-run link.sh." >&2
      continue
    fi
    if runner_host; then
      [ ! -L "$target" ] && [ "$(cat "$target" 2>/dev/null)" = "$text" ] && continue
      rm -f "$target"
      printf '%s\n' "$text" > "$target"
      echo "Copied claude/CLAUDE.md into $config_dir"
    else
      [ -L "$target" ] && continue
      rm -f "$target"
      ln -s "$src" "$target"
      echo "Linked claude/CLAUDE.md into $config_dir"
    fi
  done
}

install_claude_md
# <<< claude config <<<

# Agent instructions that claude/CLAUDE.md imports with @~/.agents/instructions/.
# They live in ~/.agents, not ~/.claude, so other agents can read them too.
# An identical file is replaced by the link; a different one is left alone.
link_agent_instructions() {
  local src target
  mkdir -p ~/.agents/instructions
  for src in "$DIR"/claude/instructions/*.md; do
    [ -e "$src" ] || continue
    target="$HOME/.agents/instructions/$(basename "$src")"
    [ -L "$target" ] && continue
    if [ -e "$target" ]; then
      if ! cmp -s "$target" "$src"; then
        echo "WARNING: $target differs from claude/instructions/$(basename "$src"); leaving it alone." >&2
        echo "  Merge it into the repo copy, remove it, and re-run link.sh." >&2
        continue
      fi
      rm "$target"
    fi
    ln -s "$src" "$target"
    echo "Linked claude/instructions/$(basename "$src") into ~/.agents/instructions"
  done
}

link_agent_instructions

# claude/instructions/gopls.md needs the gopls MCP server, which Claude Code
# keeps in its own config file, so register it there rather than linking.
# Each cc-as.sh profile (~/.claude-<name>) has its own config file.
register_gopls_mcp() {
  local config_dir out
  command -v claude >/dev/null 2>&1 || return 0
  if ! command -v gopls >/dev/null 2>&1; then
    echo "NOTE: gopls is not installed, so Claude Code gets no gopls MCP server." >&2
    echo "  Install it with: go install golang.org/x/tools/gopls@latest (or brew install gopls)" >&2
    echo "  and re-run this script." >&2
    return 0
  fi
  for config_dir in "$HOME/.claude" "$HOME"/.claude-*/; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    if [ "$config_dir" = "$HOME/.claude" ]; then
      set -- env -u CLAUDE_CONFIG_DIR claude
    else
      set -- env CLAUDE_CONFIG_DIR="$config_dir" claude
    fi
    "$@" mcp get gopls >/dev/null 2>&1 && continue
    if out=$("$@" mcp add --scope user gopls -- gopls mcp 2>&1); then
      echo "Registered the gopls MCP server for $config_dir"
    else
      echo "WARNING: could not register the gopls MCP server for $config_dir:" >&2
      echo "$out" >&2
    fi
  done
}

register_gopls_mcp

# >>> ddev plugin >>> (tests/link-claude.bats runs this part)
# The ddev plugin has /ddev:review, /ddev:commit and /ddev:ci-failure, which
# claude/skills/ leaves DDEV repositories to. Each run installs or updates it,
# and turns on auto-update, off by default for this marketplace, because
# dotfiles-update runs link.sh only when the dotfiles change. A plugin or an
# auto-update that settings.json turns off stays off.
install_ddev_plugin() {
  local config_dir target before after merged out plugin="ddev@ddev-agent-skills"
  command -v claude >/dev/null 2>&1 || return 0
  for config_dir in "$HOME/.claude" "$HOME"/.claude-*/; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    # Not a config directory: a Claude runner keeps its own files there.
    [ "$config_dir" != "$HOME/.claude-runner" ] || continue
    target="$config_dir/settings.json"
    grep -Eq "\"$plugin\": *false" "$target" 2>/dev/null && continue
    if [ "$config_dir" = "$HOME/.claude" ]; then
      set -- env -u CLAUDE_CONFIG_DIR GIT_TERMINAL_PROMPT=0 claude plugin
    else
      set -- env CLAUDE_CONFIG_DIR="$config_dir" GIT_TERMINAL_PROMPT=0 claude plugin
    fi
    before=$(ddev_plugin_path "$config_dir")
    if ! out=$({ "$@" marketplace add ddev/agent-skills &&
           "$@" install "$plugin" --scope user &&
           "$@" marketplace update ddev-agent-skills &&
           "$@" update "$plugin" --scope user; } 2>&1 </dev/null); then
      echo "WARNING: could not install or update the ddev plugin for $config_dir:" >&2
      echo "$out" >&2
      echo "  Run: claude plugin install ddev --marketplace ddev/agent-skills" >&2
    fi
    after=$(ddev_plugin_path "$config_dir")
    [ "$before" = "$after" ] || echo "Installed ddev plugin ${after##*/} for $config_dir"

    if command -v jq >/dev/null 2>&1; then
      merged=$(jq 'if .extraKnownMarketplaces["ddev-agent-skills"] | . and (has("autoUpdate") | not)
        then .extraKnownMarketplaces["ddev-agent-skills"].autoUpdate = true else . end
      ' "$target" 2>/dev/null) || continue
    else
      merged=$(python3 -c '
import json, sys
settings = json.load(open(sys.argv[1]))
entry = settings.get("extraKnownMarketplaces", {}).get("ddev-agent-skills")
if entry: entry.setdefault("autoUpdate", True)
print(json.dumps(settings, indent=2))
' "$target" 2>/dev/null) || continue
    fi
    if [ -n "$merged" ] && [ "$merged" != "$(cat "$target")" ]; then
      printf '%s\n' "$merged" > "$target"
      echo "Turned on auto-update for ddev-agent-skills in $target"
    fi
  done
}

# The plugin's install directory, which is named for its version.
ddev_plugin_path() {
  sed -n 's/.*"installPath": *"\([^"]*ddev-agent-skills[^"]*\)".*/\1/p' \
    "$1/plugins/installed_plugins.json" 2>/dev/null | head -1
}

install_ddev_plugin
# <<< ddev plugin <<<

# Global Claude Code permission rules. Claude Code writes settings.json itself,
# so it can't be a link: add each rule from claude/permissions.json that the
# file lacks to its permissions.allow, and keep everything else in it.
merge_claude_permissions() {
  local config_dir target merged ok err src="$DIR/claude/permissions.json"
  if command -v jq >/dev/null 2>&1; then :
  elif command -v python3 >/dev/null 2>&1; then :
  else
    echo "WARNING: neither jq nor python3 is installed; claude/permissions.json was not applied." >&2
    return 0
  fi
  err=$(mktemp)
  for config_dir in "$HOME/.claude" "$HOME"/.claude-*/; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    target="$config_dir/settings.json"
    [ -e "$target" ] || echo '{}' > "$target"
    ok=1
    if command -v jq >/dev/null 2>&1; then
      merged=$(jq --slurpfile add "$src" '
        .permissions.allow = reduce $add[0].permissions.allow[] as $rule
          (.permissions.allow // []; if any(.[]; . == $rule) then . else . + [$rule] end)
      ' "$target" 2>"$err") || ok=0
    else
      merged=$(python3 -c '
import json, sys
settings = json.load(open(sys.argv[1]))
allow = settings.setdefault("permissions", {}).setdefault("allow", [])
allow += [r for r in json.load(open(sys.argv[2]))["permissions"]["allow"] if r not in allow]
print(json.dumps(settings, indent=2))
' "$target" "$src" 2>"$err") || ok=0
    fi
    if [ "$ok" = 0 ] || [ -z "$merged" ]; then
      echo "WARNING: could not update $target, so it was left alone:" >&2
      cat "$err" >&2
    elif [ "$merged" != "$(cat "$target")" ]; then
      # Writing in place keeps the file's permissions, and a symlink stays a symlink.
      printf '%s\n' "$merged" > "$target"
      echo "Added claude/permissions.json rules to $target"
    fi
  done
  rm -f "$err"
}

merge_claude_permissions

# Global Claude Code hooks, such as the workplan-checkin Stop hook. Merged
# into settings.json like the permissions: a hook whose command is already
# there for that event is skipped, and other hooks are kept.
merge_claude_hooks() {
  local config_dir target merged ok err src="$DIR/claude/hooks.json"
  if command -v jq >/dev/null 2>&1; then :
  elif command -v python3 >/dev/null 2>&1; then :
  else
    echo "WARNING: neither jq nor python3 is installed; claude/hooks.json was not applied." >&2
    return 0
  fi
  err=$(mktemp)
  for config_dir in "$HOME/.claude" "$HOME"/.claude-*/; do
    config_dir=${config_dir%/}
    [ -d "$config_dir" ] || continue
    target="$config_dir/settings.json"
    [ -e "$target" ] || echo '{}' > "$target"
    ok=1
    if command -v jq >/dev/null 2>&1; then
      merged=$(jq --slurpfile add "$src" '
        reduce ($add[0].hooks | to_entries[]) as $e (.;
          reduce $e.value[] as $group (.;
            if any(.hooks[$e.key][]?.hooks[]?; .command == $group.hooks[0].command)
            then . else .hooks[$e.key] = ((.hooks[$e.key] // []) + [$group]) end))
      ' "$target" 2>"$err") || ok=0
    else
      merged=$(python3 -c '
import json, sys
settings = json.load(open(sys.argv[1]))
hooks = settings.setdefault("hooks", {})
for event, groups in json.load(open(sys.argv[2]))["hooks"].items():
    have = hooks.setdefault(event, [])
    commands = [h.get("command") for g in have for h in g.get("hooks", [])]
    have += [g for g in groups if g["hooks"][0]["command"] not in commands]
print(json.dumps(settings, indent=2))
' "$target" "$src" 2>"$err") || ok=0
    fi
    if [ "$ok" = 0 ] || [ -z "$merged" ]; then
      echo "WARNING: could not update $target, so it was left alone:" >&2
      cat "$err" >&2
    elif [ "$merged" != "$(cat "$target")" ]; then
      printf '%s\n' "$merged" > "$target"
      echo "Added claude/hooks.json hooks to $target"
    fi
  done
  rm -f "$err"
}

merge_claude_hooks

# >>> coder startup >>> (tests/dotfiles-update.bats runs this part)
# A Claude runner copies ~/.claude into a session before that session's hooks
# run, so an update from the SessionStart hook comes one session late. Coder
# workspaces have no cron or user systemd, but the ddev/coder-ddev freeform
# template runs ~/.coder-startup.sh on every start, so keep a timer there. The
# block goes first: what follows may never return. Other content is kept.
install_coder_startup() {
  local target="$HOME/.coder-startup.sh" rest="" text
  [ -n "${CODER_WORKSPACE_NAME:-}" ] || return 0
  if [ -f "$target" ]; then
    rest=$(awk '/^# >>> rfay dotfiles/{skip=1} !skip && !(NR==1 && /^#!/){print} /^# <<< rfay dotfiles/{skip=0}' "$target")
  fi
  text="#!/usr/bin/env bash
$MARK_BEGIN
[ -x ~/bin/dotfiles-update ] && ~/bin/dotfiles-update --every 10 &
$MARK_END${rest:+
$rest}"
  if [ "$text" != "$(cat "$target" 2>/dev/null)" ]; then
    printf '%s\n' "$text" > "$target"
    echo "Added the dotfiles updater to $target"
  fi
  chmod +x "$target"
  # Start it now too; it exits if one is running. It must outlive the session
  # or shell that ran this, and not inherit a session's credentials.
  if [ -x ~/bin/dotfiles-update ] && command -v setsid >/dev/null 2>&1; then
    env -i HOME="$HOME" PATH="$PATH" CODER_WORKSPACE_NAME="$CODER_WORKSPACE_NAME" \
      ${SSH_AUTH_SOCK:+SSH_AUTH_SOCK="$SSH_AUTH_SOCK"} \
      setsid ~/bin/dotfiles-update --every 10 >/dev/null 2>&1 </dev/null &
  fi
}

install_coder_startup
# <<< coder startup <<<

# Codex reads ~/.codex/AGENTS.md but can't import files the way
# claude/CLAUDE.md does, so copy the preferences in claude/CLAUDE.md, less its
# imports and lines marked claude-only, and the workplan rule into a marker
# block there. Re-run link.sh after editing them. Text outside the block is
# kept, so Codex instructions written on this machine aren't lost.
inject_codex_agents() {
  local target="$HOME/.codex/AGENTS.md" block rest src
  [ -d "$HOME/.codex" ] || command -v codex >/dev/null 2>&1 || return 0
  mkdir -p "$HOME/.codex"
  block="<!-- >>> rfay dotfiles: edit claude/CLAUDE.md or claude/instructions/ in the repo, then re-run link.sh >>> -->"
  for src in "$DIR"/claude/CLAUDE.md "$DIR"/claude/instructions/workplan.md; do
    block="$block
$(grep -v -e '^@' -e '<!-- claude-only -->' "$src")
"
  done
  block="$block
<!-- <<< rfay dotfiles <<< -->"
  rest=""
  if [ -f "$target" ]; then
    rest=$(awk '/^<!-- >>> rfay dotfiles/{skip=1} !skip{print} /^<!-- <<< rfay dotfiles <<< -->/{skip=0}' "$target")
  fi
  if [ -n "$rest" ]; then
    block="$rest

$block"
  fi
  if [ ! -f "$target" ] || [ "$block" != "$(cat "$target")" ]; then
    printf '%s\n' "$block" > "$target"
    echo "Updated the rfay dotfiles block in $target"
  fi
}

inject_codex_agents

# Codex has no hooks, but runs its `notify` program after each turn, so
# point that at bin/workplan-checkin. Top-level TOML keys must come before
# any [table], so a new key goes at the top. A notify that something else
# set is left alone with a warning, since Codex takes only one.
set_codex_notify() {
  local target="$HOME/.codex/config.toml" line
  [ -d "$HOME/.codex" ] || return 0
  line="notify = [\"$HOME/bin/workplan-checkin\", \"--codex\"]"
  if [ -f "$target" ] && grep -q '^[[:space:]]*notify[[:space:]]*=' "$target"; then
    grep -q 'workplan-checkin' "$target" && return 0
    echo "WARNING: $target already sets notify; workplan-checkin was not added." >&2
    echo "  Codex runs one notify program; to keep both, have yours call: $line" >&2
    return 0
  fi
  if [ -f "$target" ]; then
    { printf '%s\n\n' "$line"; cat "$target"; } > "$target.tmp" && cat "$target.tmp" > "$target" && rm -f "$target.tmp"
  else
    printf '%s\n' "$line" > "$target"
  fi
  echo "Set Codex's notify to workplan-checkin in $target"
}

set_codex_notify

# workplan-checkin writes to rfay/workplan with this token. It isn't in the
# repo; each machine reads it from 1Password once.
if [ ! -s "${XDG_CONFIG_HOME:-$HOME/.config}/workplan/token" ]; then
  echo "NOTE: no ${XDG_CONFIG_HOME:-$HOME/.config}/workplan/token, so sessions here are only" >&2
  echo "  recorded in rfay/workplan when gh can write it. See README.md, \"Tracking agent work\"." >&2
fi

# gh only runs its own extensions, so bin/gh-approved needs an alias to be
# usable as `gh approved`. gh keeps aliases in its own config file.
register_gh_aliases() {
  command -v gh >/dev/null 2>&1 || return 0
  gh alias list 2>/dev/null | grep -q "^approved:" && return 0
  if gh alias set --shell approved 'gh-approved "$@"' >/dev/null 2>&1; then
    echo "Added the gh alias: gh approved"
  else
    echo "WARNING: could not add the gh alias 'approved'." >&2
  fi
}

register_gh_aliases

echo "Consider also adding $NOLINKITEMS"
