# rfay's dotfiles

Here are the bash, zsh, gitconfig, related dotfiles for rfay.

## Setup

1. Clone this repository
2. Run `./link.sh` to create symlinks and wire up shell startup files
3. Create `~/.bash_secrets` with your API tokens/secrets (see `.bash_secrets.example`)
4. Optionally create `~/.shell-extra` and `~/.gitconfig.local` for
   per-machine settings (see `.shell-extra.example` and
   `.gitconfig.local.example`)

In a Coder workspace, `coder dotfiles -y https://github.com/rfay/dotfiles` does
steps 1 and 2: it clones to `~/.config/coderv2/dotfiles` and runs `install.sh`,
which only runs `link.sh`. If the workspace already has a clone somewhere else,
keep using that one, because its links stay in place.

This repo is public. `link.sh` sets `core.hooksPath` so that
`githooks/pre-commit` refuses commits that add token-shaped strings, private
keys, or files such as `.claude.json`. It also runs `gitleaks` when that is
installed, and `link.sh` says how to install it when it isn't;
`.gitleaks.toml` excludes the vendored `.oh-my-zsh`. For a false positive,
commit with `--no-verify`.

`link.sh` is safe to re-run any time (e.g. after `git pull`, or after adding a
new item to `LINKITEMS`) — it never overwrites something it doesn't recognize
without backing it up first, and it skips anything already set up correctly.

This repo targets bash (including macOS's stock bash 3.2), zsh, and
git-bash on Windows. On git-bash specifically, `ln -s` only creates a real
NTFS symlink if `MSYS=winsymlinks:nativestrict` is set *and* the process
has permission to create symlinks (Windows Developer Mode enabled, or an
elevated shell). Without the variable, `ln -s` silently copies files.
`link.sh` sets it for itself, and `shell/bash_profile` exports it for login
shells. If Windows won't allow symlinks, `link.sh` warns and makes copies;
turn on Developer Mode, then re-run it.

Over ssh, Windows can refuse to run the symlinks winget makes for `jq`,
`claude`, and other portable programs (`Permission denied`).
`shell/winget_path` puts the real programs' directories ahead of winget's
`Links` directory on PATH, for login shells and for `link.sh`.

## Clones from before October 20, 2026

On October 20, 2026 this repo's history was replaced with a single new commit
on `main`, because the old history contained leaked credentials. The old
history is kept privately as `rfay/dotfiles.old`. On a clone made before then,
`git pull` fails with one of these:

```text
fatal: refusing to merge unrelated histories
Your configuration specifies to merge with the ref 'refs/heads/master'
from the remote, but no such ref was fetched.
```

To bring that clone up to date:

```bash
cd ~/workspace/dotfiles                   # wherever the clone lives
git log --oneline --branches --not --remotes   # commits never pushed
git status --short                        # uncommitted changes
```

Copy aside anything either command lists that you want to keep, because the
next steps discard it. Then:

```bash
git fetch --prune origin
git checkout -f -B main origin/main
git branch -D master
git stash clear
git reflog expire --expire=now --all && git gc --prune=now
./link.sh
```

The `reflog`/`gc` step deletes the old history, credentials included, from
that machine. `link.sh` turns on the pre-commit hook that came with the new
history. The links it made before still point to the same paths, so nothing
else changes.

## How the shell rc files are wired up

Most files in this repo (`.gitconfig`, `.oh-my-zsh`, the scripts in `bin/`,
etc.) are plain symlinks into `$HOME` — safe, because nothing else on the
machine expects to own those filenames. A plain copy of one that matches the
repo's file is replaced by the symlink; a copy that differs is left alone.

`~/.bash_profile`, `~/.bashrc`, and `~/.zshrc` are different: a fresh OS
install, package manager, or another tool may already have opinions about
those exact files. Symlinking over them would silently destroy whatever was
there. So instead, this repo's shell content lives in non-canonical
filenames (`shell/bash_profile`, `shell/bashrc`, `shell/zshrc`), and
`link.sh` appends a small block to your *actual* `~/.bash_profile` /
`~/.bashrc` / `~/.zshrc` that sources the matching repo file:

```bash
# >>> rfay dotfiles: do not edit between these markers, edit the repo instead >>>
[ -r "$HOME/workspace/dotfiles/shell/bashrc" ] && source "$HOME/workspace/dotfiles/shell/bashrc"
# <<< rfay dotfiles <<<
```

The path is written as `$HOME/...` when the repo is under your home directory,
and as an absolute path otherwise. Blocks injected by older versions of
`link.sh` hold the absolute path; both forms work.

Whatever was already in that file (Debian's default `.bashrc` skeleton, a
Homebrew installer's append, a corporate profile script, ...) is left alone
above that block. If the file had real content before `link.sh` ever
touched it, that content is copied to e.g. `~/.bashrc.pre-dotfiles.bak`
first, so nothing is ever lost. Re-running `link.sh` is idempotent — it
detects the marker block and leaves an already-wired file untouched.

### Migrating a machine set up before this change

Older versions of this repo (`baselink.sh` / `relink.sh`) symlinked
`~/.bash_profile`, `~/.bashrc`, and `~/.zshrc` **directly** into the repo,
so on any machine set up that way those three files are themselves
symlinks. After pulling this update:

```bash
git pull
./link.sh
```

`link.sh` detects that the old symlink points into this repo, removes it,
and replaces it with a real file containing the source block above — no
manual steps needed. Until you re-run it, those three files are dangling
symlinks (pointing at filenames that no longer exist at the repo root,
since the content moved to `shell/`), which just means your shell startup
silently no-ops rather than erroring — it's safe to leave for a bit, but
run `./link.sh` on each such machine when convenient.

## Secrets

`~/.bash_secrets` holds machine-local secrets and API tokens that should
never be committed — see `.bash_secrets.example` for the template. It is:
- NOT committed to git (listed in `.gitignore`)
- sourced automatically by both `shell/bashrc` and `shell/zshrc`

```bash
cp .bash_secrets.example ~/.bash_secrets
# edit ~/.bash_secrets and fill in your actual tokens
```

## Commit signing

Commits are signed with the SSH key in `user.signingkey`. Git runs
`bin/git-ssh-sign` (linked as `~/bin/git-ssh-sign`) to sign, which tries,
in order:

1. 1Password's signer: `op-ssh-sign` on macOS, Windows, and Linux, or
   `op-ssh-sign-wsl.exe` on WSL2. If 1Password doesn't answer within 30
   seconds (set `GIT_SSH_SIGN_TIMEOUT` to change that), it moves on.
2. `ssh-keygen`, which signs when an ssh-agent holds the key.

If neither works, the commit fails with a message saying why and how to
commit unsigned once: `git -c commit.gpgsign=false commit ...`.

On a machine where nothing can sign, `link.sh` writes
`~/.gitconfig.no-signer`, which turns signing off so commits work. Re-run
`link.sh` after installing 1Password and it removes the file. To decide
for yourself, set `commit.gpgsign` in `~/.gitconfig.local`, which wins
over both. `~/bin/git-ssh-sign --check` reports what can sign.

## SSH agent (optional)

`.bash_sshagent` auto-launches (and reuses across shells) an `ssh-agent`
process — handy on a plain Linux/WSL box with no agent already running.
It's deliberately left out of `link.sh`'s symlinks (`NOLINKITEMS` in the
script) because most machines already have an agent going some other way
(1Password SSH agent, macOS Keychain, the 1Password bridges described
below), and auto-linking it everywhere would fight with those.

`shell/zshrc` sources it if present; `shell/bash_profile` has the
equivalent line commented out, since bash setups more often already have
an agent. To opt in on a machine that needs it:

```bash
ln -s ~/dotfiles/.bash_sshagent ~/.bash_sshagent
```

(adjust the path to wherever you cloned this repo), and uncomment the
matching line in `shell/bash_profile` if you're using bash.

## 1Password SSH agent on macOS

1Password serves the agent itself at
`~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock` once
**Settings** > **Developer** > **Use the SSH agent** is on. On macOS,
`link.sh` points three kinds of client at it:

- **`ssh`**, through `IdentityAgent ~/.1password/agent.sock` in
  `.ssh/1password.conf`. `link.sh` symlinks that into `~/.ssh` and adds
  an `Include` of it, inside a marker block, at the top of
  `~/.ssh/config`. It doesn't own the rest of that file, because Coder,
  OrbStack, and Upsun write to it too. `~/.1password/agent.sock` is a
  symlink `link.sh` makes to the real socket, the optional step in
  1Password's setup docs, so the path matches Linux and WSL2 and has no
  space to quote. The `IdentityAgent` line sits in a `Match exec` that skips
  it when that socket is missing, as on a test runner without 1Password,
  and in an ssh login. There `ssh` uses `SSH_AUTH_SOCK`, so the agent
  forwarded by `ssh -A` reaches GitHub.
- **Shells**: `shell/ssh_agent` sets `SSH_AUTH_SOCK` for bash and zsh,
  which `ssh-add`, DDEV, and other agent clients read.
- **GUI apps launched from the Dock or Finder**, which never read shell
  startup files: the `com.1password.SSH_AUTH_SOCK` launchd agent from
  1Password's compatibility docs, in `launchd/`. At login it replaces
  launchd's own `SSH_AUTH_SOCK` socket with a symlink to 1Password's.

Without these, `SSH_AUTH_SOCK` is launchd's empty built-in agent and
`ssh-add -l` reports no identities even though `ssh` works.

`link.sh` copies launchd plists into `~/Library/LaunchAgents` rather
than symlinking them, since launchd doesn't reliably load a symlinked plist
at login, and reloads any that changed. A replaced plist is backed up to
`~/Library/LaunchAgents.pre-dotfiles/`.

To check, in a new shell:

```bash
echo $SSH_AUTH_SOCK        # ends in com.1password/t/agent.sock
ssh-add -l                 # should list your 1Password keys
ls -l "$(launchctl getenv SSH_AUTH_SOCK)"   # symlink to 1Password's socket
```

## 1Password SSH agent on a Parallels guest

On a Linux guest running under Parallels on a Mac, ssh keys come from the
1Password SSH agent on the host. That is wired up in two halves, and both
have to be present or ssh fails:

- **The socket bridge**, `systemd/1password-bridge.service`: a `socat`
  user unit relaying `~/.1password-agent.sock` to the host's agent on
  `10.211.55.2:2222`.
- **The environment variable**, set in `shell/ssh_agent`: points
  `SSH_AUTH_SOCK` at that socket, but only when the host port answers.

`link.sh` installs and enables the unit automatically, but **only when
`systemd-detect-virt` reports `parallels`** — the hardcoded `10.211.55.2`
is the Parallels shared-network gateway and means nothing on WSL2, bare
metal, or macOS. Everywhere else the step is a silent no-op. It needs
`socat` (`sudo apt install socat`); if that's missing the script warns and
carries on rather than failing.

The Mac side is the `com.1password.socat` launchd agent in `launchd/`: a
`socat` listener on `10.211.55.2:2222` relaying to 1Password's socket.
`link.sh` installs it on a Mac with Parallels Desktop and `socat`
(`brew install socat`). Any guest on the Parallels shared network can
reach that port, and through it your agent.

To check it's healthy:

```bash
systemctl --user status 1password-bridge.service
ssh-add -l                 # should list your 1Password keys
ssh -T git@github.com      # should greet you by username
```

### If `ssh-add -l` says "Connection refused"

`SSH_AUTH_SOCK` is set but nothing is serving the socket, i.e. the bridge
is down. Check `systemctl --user status 1password-bridge.service` first.

The failure worth recognizing is a crash loop logging:

```text
E "/home/rfay/.1password-agent.sock" exists
```

`socat`'s `UNIX-LISTEN` will not bind over an existing socket file, and a
suspended or hard-killed VM leaves one behind. With `Restart=always` the
service then retries forever and never recovers on its own. The
`unlink-early` option in the unit exists to prevent exactly this by
clearing the stale socket before binding — if you ever edit that
`ExecStart` line, keep it. To recover a machine still stuck this way:

```bash
rm -f ~/.1password-agent.sock
systemctl --user restart 1password-bridge.service
```

If instead `SSH_AUTH_SOCK` is empty, the host port wasn't reachable when
your shell started — check 1Password is running on the Mac, then open a
new login shell.

## 1Password SSH agent on WSL2

On WSL2, 1Password runs on Windows and listens only on the named pipe
`\\.\pipe\openssh-ssh-agent`. Linux programs can't open a Windows pipe,
so a bridge serves it as a Unix socket, `~/.1password/agent.sock`, and
Linux `ssh`, `ssh-add`, git, and DDEV's containers all use that socket.
Again two halves, both required:

- **The socket bridge**, `systemd/1password-wsl2-bridge.service`: a
  `socat` user unit that runs `npiperelay.exe` for each connection to
  relay it to the Windows pipe.
- **The environment variable**, set in `shell/ssh_agent`: under WSL2,
  points `SSH_AUTH_SOCK` at the socket, but only if it exists.

The socket has its own directory, not `~/.ssh` or `$HOME` itself,
because DDEV mounts the socket's directory into its `ddev-ssh-agent`
container.

### Setting it up on a new machine

1. In the Windows 1Password app, turn on **Settings** > **Developer** >
   **Use the SSH agent**. 1Password takes over the pipe, so the Windows
   **OpenSSH Authentication Agent** service must be stopped and disabled.
2. WSL2 needs systemd; `/etc/wsl.conf` must contain:

   ```ini
   [boot]
   systemd=true
   ```

   Run `wsl --shutdown` in PowerShell after changing it.
3. Install the two halves of the relay. `npiperelay` is x64-only; Windows
   on Arm runs it under emulation.

   ```bash
   sudo apt install socat                    # in WSL2
   winget install albertony.npiperelay       # in PowerShell
   ```

4. Open a new WSL2 shell (so `npiperelay.exe` is on PATH) and run
   `./link.sh`. Under WSL2 it symlinks `~/bin/npiperelay.exe` to the
   winget copy, because systemd units don't get the Windows PATH and the
   real path contains the Windows username. Then it links and enables the
   unit. It warns and skips the unit if `socat` or `npiperelay.exe` is
   missing.
5. Open a new shell and check:

   ```bash
   systemctl --user status 1password-wsl2-bridge.service
   echo $SSH_AUTH_SOCK        # ~/.1password/agent.sock
   ssh-add -l                 # should list your 1Password keys
   ssh -T git@github.com      # should greet you by username
   ```

6. For DDEV, relay its containers to the same agent once:

   ```bash
   ddev config global --ssh-agent-upstream=$HOME/.1password/agent.sock
   ddev auth ssh              # lists the keys containers can use
   ```

Commit signing on WSL2 uses 1Password's Windows `op-ssh-sign-wsl.exe`,
which talks to 1Password directly and doesn't need the bridge. Git reaches
it through `bin/git-ssh-sign`, which hands signature checks
(`git log --show-signature`, `git verify-commit`) to Linux `ssh-keygen`,
because the Windows program can't open `~/.ssh/allowed_signers`. See
[Commit signing](#commit-signing).

If `ssh-add -l` fails, check the unit first. `journalctl --user -u
1password-wsl2-bridge.service` shows its log; a unit that runs but can't
reach 1Password usually means 1Password is locked or its SSH agent is
off. Restarting the unit doesn't disturb DDEV, which reconnects on its own.

### Unwinding the old `ssh.exe` setup

Before the bridge, WSL2 used the Windows OpenSSH programs directly, which
work with 1Password but give Linux programs and DDEV no socket. On a
machine set up that way:

1. Remove the symlinks that put Windows OpenSSH first on PATH:

   ```bash
   ls -l /usr/local/bin/ssh /usr/local/bin/ssh-add   # -> .../System32/OpenSSH/*.exe
   sudo rm /usr/local/bin/ssh /usr/local/bin/ssh-add
   ```

2. `git pull` this repo. `.gitconfig-wsl2` no longer sets
   `core.sshCommand = ssh.exe`, so git uses Linux `ssh` through the bridge.
   If `git config --show-origin core.sshCommand` still prints anything,
   remove that setting.
3. Follow the setup steps above, then check that `type -a ssh` shows
   `/usr/bin/ssh` first and that `ssh -T git@github.com` works.

## 1Password SSH agent on Windows (git-bash)

On Windows, the 1Password SSH agent listens on the named pipe
`\\.\pipe\openssh-ssh-agent`, which only Windows' own OpenSSH
(`C:\Windows\System32\OpenSSH`) can talk to. Git for Windows ships its own
`ssh` in `/usr/bin`, which can't, so with that one first on PATH
`ssh git@github.com` fails with `Permission denied (publickey)`. This
comes back after any Git reinstall that picks the bundled OpenSSH.

Two pieces handle it:

- `shell/bash_profile` puts `/c/Windows/System32/OpenSSH` ahead of Git's
  ssh on PATH inside git-bash, for `ssh`, `ssh-add`, and `scp`.
- `link.sh` sets `core.sshCommand = C:/Windows/System32/OpenSSH/ssh.exe`
  in `~/.gitconfig.local`, so git uses it everywhere, including from
  VS Code and PowerShell. It goes there rather than in the shared
  `.gitconfig` because that file is also used on macOS and Linux.

Check it with `ssh -T git@github.com` in a new git-bash window.

## DDEV test runners over ssh

`.ssh/testbots.conf` sets `User testbot` for the DDEV test runners on
Tailscale (`tb-*`, `macos-claude`, `macstadium-m1-1`, `rfay-lenovo`), so
`ssh tb-macos-arm64-4` works without `testbot@`. On every platform, `link.sh`
symlinks it into `~/.ssh` and adds its `Include` to the marker block at the
top of `~/.ssh/config`, next to `1password.conf` on macOS. When the repo's
list of included files changes, re-running `link.sh` rewrites the lines
inside the marker block and leaves the rest of the file alone.

### Read-only access for Claude Code: tb-read

`bin/tb-read` lets Claude Code read a test runner without a prompt, while
anything that could change one still asks:

```bash
tb-read tb-macos-arm64-4 tail -n 50 '~/tmp/socktainer.log'
tb-read tb-win11-06 Get-Content -Tail 50 'C:\buildkite-agent\buildkite-agent.log'
tb-read --wsl tb-wsl-12 cat /etc/os-release
tb-read tb-macos-arm64-4 --probe job-status
tb-read --dry-run tb-macos-arm64-4 ls '~/tmp'   # show what would be sent
```

It runs one command from a fixed list per platform, and refuses options that
write or never exit, such as `tail -f` or `find -exec`. It builds the command
here and sends it base64-encoded, with `sh` on macOS and Linux and
`powershell -EncodedCommand` on Windows. So the runner's shell never parses
an argument: `;`, `$(...)` and quotes arrive as text. Only path globs such as
`~/tmp/*.log` stay unquoted. Pipes run locally:
`tb-read HOST cat FILE | grep x`.

For reads that need several commands, `testbot-probes/` holds reviewed
scripts, run with `--probe NAME`. Every run is logged to
`~/.local/state/tb-read.log`.

Install it owned by root after reviewing a change. It goes under
`/usr/local/share/tb-read/`, where every directory is root-owned, so neither
the program nor the probes can be changed or replaced without sudo:

```bash
sudo bin/tb-read-install
```

Then allow `Bash(/usr/local/share/tb-read/bin/tb-read *)` in Claude Code's
settings. The rule names the installed path on purpose: a copy elsewhere, or
an edit in this checkout, gets no free pass. `bats tests/tb-read.bats` checks that shell
syntax in arguments is never executed and that writes are refused.

## Approved PRs: gh approved

```bash
gh approved                # open, non-draft approved PRs in ddev/ddev
gh approved ddev/ddev-gui  # another repo
```

It prints each approved PR with its author, approvers, and a CI summary
(passing, N pending, or the failing check names). GitHub's `review:approved`
filter is empty in repos that don't require approvals, so `bin/gh-approved`
checks each reviewer's latest non-comment review instead. `link.sh` links it
into `~/bin` and adds the `gh approved` alias, since gh doesn't run scripts
from PATH as subcommands.

## Multiple Claude Code logins

Claude Code keeps its credentials, config, and history under `~/.claude` and
`~/.claude.json` by default, and honors `CLAUDE_CONFIG_DIR` to relocate that
whole directory elsewhere. `bin/cc-as.sh` uses this to run `claude` under an
isolated config dir per named profile, so two (or more) logins can run at
the same time on one machine without one clobbering the other's
credentials:

```bash
cc-as.sh work           # runs claude with CLAUDE_CONFIG_DIR=~/.claude-work
cc-as.sh personal        # a separate login, ~/.claude-personal
```

The first time you use a new profile, log in under it — either run
`cc-as.sh work` and `/login` inside the interactive session, or
non-interactively: `cc-as.sh work auth login`. Either way this creates
`~/.claude-work` with its own credentials, settings, and history.

To run a profile as a named, re-attachable background session (via
`bin/cc-remote-control.sh`'s tmux + `claude --remote-control` wrapper), pass
the profile as a third argument:

```bash
cc-remote-control.sh work-session ~/code/work-repo work
```

This creates (or re-attaches to) a tmux session named `work-session`, cd'd
into `~/code/work-repo`, running `claude --remote-control` under the `work`
profile's config dir. Omit the profile argument to use the default
`~/.claude` config, same as before.

### VS Code

The Claude Code VS Code extension reads `CLAUDE_CONFIG_DIR` from its own
process environment too, not just from integrated terminals — so a whole
VS Code window can be pinned to a profile (chat sidebar and inline diffs
included, not just terminals inside it) by launching it with that variable
already set. `bin/code-as.sh` does this:

```bash
code-as.sh work ~/code/work-repo
```

This opens VS Code on `~/code/work-repo` with `CLAUDE_CONFIG_DIR=~/.claude-
work` set, so the extension's own Claude usage in that window authenticates
as the `work` profile — no need to touch the extension's built-in account
switcher. Launch another window with `code-as.sh personal ...` to run a
second login side by side.

## Claude Code skills

`claude/skills/` holds global Claude Code skills, built from the requests
rfay makes most often across projects:

| Skill | For |
| --- | --- |
| `commit-pr` | Outside DDEV repos: committing with a repo's PR template, then `gh pr create` from the `rfay` fork |
| `pr-review` | Outside DDEV repos: reviewing a PR or branch against `upstream/main`, with optional manual testing |
| `gh-comment` | Posting a labeled Claude comment on an issue or PR |
| `writeup` | Writing a status or findings summary to `~/tmp/<date>_<topic>.md` |
| `workplan` | Adding a note about the session to rfay/workplan, tracking an issue, handing work off or picking it up, or marking it done |

`link.sh` symlinks each skill directory into `~/.claude/skills/`, and into
the `skills/` of any `cc-as.sh` profile directory (`~/.claude-<name>`) that
already exists; re-run it after creating a new profile. Skills are linked one
by one because spec-kitty and decodie install their own skills in the same
directory. A real directory with the same name as one of these is left alone
with a warning.

On a machine that hosts Claude runners (`~/.claude-runner` or
`~/claude-runner` exists), `link.sh` copies the skills and `CLAUDE.md`
instead. A runner gives each session a copy of `~/.claude` without the
symlinks that lead outside it, and says so in its log (`host config snapshot:
left out ...`). Each run of `link.sh` updates the copies, so edit the repo,
not them. In the copied `CLAUDE.md` the imported files are filled in.

A runner started with `SELF_HOSTED_RUNNER_HOST_CONFIG_DIR` copies that
directory instead of `~/.claude`. `link.sh` copies the skills, but not
`CLAUDE.md`, into every `host-config*` directory in `~/.config/claude-runner*`
or `~/.claude-runner*`, or one level further down, so each of several runners
can have its own. A runner takes its copy when it starts, so it sees an update
only after it restarts, which it normally does after each session.

A repo's own skills and `AGENTS.md` take precedence. DDEV repositories use the
`ddev` plugin from [ddev/agent-skills](https://github.com/ddev/agent-skills):
`/ddev:review`, `/ddev:commit` and `/ddev:ci-failure`, which reads Buildkite
logs with `bk`. When `claude` is installed, `link.sh` installs or updates the
plugin in each config directory, and turns on auto-update for its marketplace,
so Claude Code also updates it between runs of `link.sh`. To go without the
plugin on one machine, disable it with
`claude plugin disable ddev@ddev-agent-skills`; uninstalled, it comes back.
Auto-update turned off under `/plugin` stays off too.

To add a skill, create `claude/skills/<name>/SKILL.md` and re-run `link.sh`.
Edits to existing skills take effect immediately through the symlink, or on
a runner's host at the next `link.sh`, which also removes the links and copies
of skills deleted from the repo.

`claude/CLAUDE.md` holds global instructions for every project, such as the
branch naming convention and pushing ddev branches to the `rfay` fork.
`link.sh` links it as `CLAUDE.md` in the same config directories. An existing
`CLAUDE.md` with the same content is replaced by the link. One that differs
is left alone with a warning: merge it into `claude/CLAUDE.md`, remove it,
and re-run `link.sh`. Codex gets the same preferences, copied by `link.sh` into
`~/.codex/AGENTS.md`; end a line with `<!-- claude-only -->` to leave it out.

For instructions that apply to one machine, write
`~/.agents/instructions/host.md` there. `claude/CLAUDE.md` imports it last, and
Claude Code ignores the import where the file doesn't exist. On a runner's host,
re-run `link.sh` after editing it, because the copied `CLAUDE.md` includes its
text. Codex doesn't get it.

`claude/instructions/` holds instruction files that `claude/CLAUDE.md`
imports with `@~/.agents/instructions/<file>`, such as `gopls.md` for Go work
through the gopls MCP server. `link.sh` links each one into
`~/.agents/instructions/`, where other agents can read it too, with the same
rule for an existing file as `CLAUDE.md`.

`link.sh` also registers `gopls mcp` as a user-scope MCP server named `gopls`
in each config directory, with `claude mcp add`, when `claude` and `gopls` are
both installed. It prints how to install gopls when it's missing. To drop the
server on one machine, run `claude mcp remove gopls -s user`; re-running
`link.sh` adds it back.

`claude/permissions.json` holds global Claude Code permission rules, such as
allowing the Playwright container on DDEV's `ddev_default` network for browser
checks of DDEV sites. Claude Code writes `settings.json` itself, so `link.sh`
doesn't link it: it adds any rule the file lacks to `permissions.allow` and
keeps everything else. It needs `jq` or `python3`. To add a rule, put it in
`claude/permissions.json` and re-run `link.sh`. Removing a rule from the repo
doesn't remove it from `settings.json`; delete it there by hand.

## Keeping machines current: dotfiles-update

`bin/dotfiles-update` fast-forwards this checkout to `origin/main` and re-runs
`link.sh` when that brought in anything. Claude Code runs it in the
background at the start of every session, at most once an hour (from
`claude/hooks.json`), and `workplan-checkin` does the same after a Codex turn, so any machine where you start sessions keeps up on
its own. Run it by hand to update now; it prints what it did, and the
background runs log to `~/.cache/dotfiles-update.log`.

On a Coder workspace `link.sh` also adds `dotfiles-update --every 10` to
`~/.coder-startup.sh`, which the freeform template runs on every start, and
starts it right away. That keeps the copies a Claude runner hands to new
sessions at most 10 minutes old, on each workspace separately.

It only fast-forwards: it does nothing when the checkout isn't on `main`,
has uncommitted changes to tracked files, or has commits `origin/main`
lacks. Sort those out by hand.

## Tracking agent work: rfay/workplan

Claude and Codex sessions on every machine record their work in the private
repo `rfay/workplan`, one issue per piece of work. That repo's `README.md`
covers the labels and saved searches; these files here put the pieces on
each machine:

- `claude/skills/workplan` is the `/workplan` skill: it writes a note about the
  session, links an issue, hands work to another session, account or agent
  (`handoff.md`), picks it up, marks the session done, or reads Today. `link.sh`
  also links it into `~/.agents/skills/` for Codex.
- `claude/instructions/workplan.md` is the check-in rule. `claude/CLAUDE.md`
  imports it, and `link.sh` copies it into a marker block in
  `~/.codex/AGENTS.md` when Codex is installed, because Codex can't import
  files. Re-run `link.sh` after editing it.
- `bin/workplan-checkin` records every session, Claude or Codex, as one JSON
  file on the `sessions` branch of `rfay/workplan`: account, client (web,
  desktop, CLI), host, checkout, repo and branch, the title Claude or Codex
  gave the session (or the one you or an agent gave it), first prompt, start,
  last-active and end times, and the link or command to resume it. The
  sweep turns these into the Sessions table of the Today issue. It runs
  as a Claude Code `SessionStart`, `UserPromptSubmit`, `Stop` and
  `SessionEnd` hook, and as Codex's `notify` program. It also records whose
  turn it is, the repo and branch last pushed (a cloud session's generated
  `claude/...` branch usually isn't where the work is), the start of the agent's last message, and linked PRs. It
  writes when a turn ends, and when one has run for 45 seconds, and asks for
  a rebuild of the Today issue at most every 15 minutes over all machines.
  A session can also register itself with `workplan-checkin --register
  [issue]`, which writes in the foreground, reports the result and prints the
  session's row for the issue's History table, and add
  context for Today with `--note "<text>"`; tell a
  session "register in workplan" and the check-in rule has it do that.
  `workplan-checkin --done` ("mark this session done in workplan") marks it
  ended, so it leaves the Active table before you archive it. The sweep
  deletes session files with no activity for 14 days.
- `claude/hooks.json` registers the hook. `link.sh` merges it into each
  config directory's `settings.json` the same way as `claude/permissions.json`,
  and sets `notify` in `~/.codex/config.toml` when `~/.codex` exists.

The hook writes with `~/.config/workplan/token`, a fine-grained GitHub token
that can write only `rfay/workplan`'s contents, kept in 1Password as
`op://workplan/WORKPLAN_HOOK_TOKEN/credential`. Without it the hook falls back
to `gh`, which works on a machine where you're logged in to `gh`, but not
in Claude cloud sessions on the runners: their GitHub proxy refuses file
writes. Put the token on each machine once:

```bash
mkdir -p ~/.config/workplan
op read --account <account> --out-file ~/.config/workplan/token op://workplan/WORKPLAN_HOOK_TOKEN/credential
chmod 600 ~/.config/workplan/token
```

`<account>` is the 1Password account that holds the `workplan` vault, as
`op account list` shows it (its shorthand, or its user ID when it has no
shorthand). On a machine without `op`, read the token on one that has it
and pipe it over ssh:

```bash
op read --account <account> op://workplan/WORKPLAN_HOOK_TOKEN/credential | ssh <host> 'umask 077; mkdir -p ~/.config/workplan; cat > ~/.config/workplan/token'
```

If the account can't be detected on a machine (it can in Claude cloud
sessions and the Claude app), set it in `~/.config/workplan/env`, for
example `WORKPLAN_ACCOUNT=rfay@example.com`.

On a new machine, `git pull` and `./link.sh` apply all three. Run
`gh auth login` where the hook should post from a local session; Claude cloud
sessions use the session's own `gh` once `rfay/workplan` is attached.

## Prerequisites

Consider installing:
* Build essentials: `sudo apt install build-essential ccache jq python3-pip`
* Golang: `brew install golang` or `sudo snap install --classic go`
* Utilities: `sudo apt install -y autojump nsis unzip zip`
* Homebrew: `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
* Dev tools: `brew install -y golangci-lint nodejs npm`
* Markdown linter: `sudo npm install -g markdownlint-cli`
* MkDocs: `sudo pip3 install -r docs/mkdocs-pip-requirements`
* 1Password on WSL2: see [1Password SSH agent on WSL2](#1password-ssh-agent-on-wsl2)
* NSIS: `sudo ../ddev/.ci-scripts/nsis_setup.sh /usr/share/nsis`
