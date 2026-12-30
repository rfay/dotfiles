# Handing work off, and picking it up

Work moves between Claude accounts, Claude projects, Codex and machines
through GitHub: code on a pushed branch, everything else in one
`rfay/workplan` issue. The next session can't see this conversation, this
project's memory, or this machine's files. Don't write a `HANDOFF.md`.

[SKILL.md](SKILL.md#github-access) has the commands for reading and writing
issues.

## Hand off

1. **Get the code onto GitHub.** In every repository this session changed,
   worktrees and extra clones included, look for work that exists only here:

   ```bash
   git -C <checkout> status --short
   git -C <checkout> log --branches --not --remotes --oneline
   git -C <checkout> stash list
   git -C <checkout> worktree list
   ```

   Commit unfinished work with a subject starting `WIP:`. Push by the usual
   rules for that repo, including asking rfay first where they say so. A
   checkout may be shared, so leave alone what this session didn't make, and
   say that you saw it.

   Never push security work to a public repo or fork. Its code goes to the
   advisory's private fork.

2. **Write the issue body.** Use this session's workplan issue, or an open one
   for the same work, or create one. Rewrite the whole body for a reader with
   no other context. Before replacing a body you didn't write, keep what's
   still true in it.

   ```markdown
   ## Goal
   <what done looks like, with the upstream issue or PR>

   ## State
   - Repo and branch: `<owner/repo>` @ `<branch>`, at <commit>
   - PR: <url and state, or none>
   - Done: <...>
   - Tested: <what ran, where, and the result>
   - Not tested, or failing: <...>

   ## Decisions
   <each choice and why; what was tried and failed>

   ## Next step
   <the first action, specific enough to start on, then what follows>

   ## Waiting on rfay
   <approvals and questions, or nothing>

   ## Doesn't transfer
   <what the next session must recreate: uncommitted files left behind, test
   projects, VMs, logins, connectors, scheduled tasks, watched PRs>

   ## Links
   <project file, logs that matter>

   ## Session name
   <what to call the next session, in a few words>

   ## History
   | When | Session | Account | Host | Event |
   | --- | --- | --- | --- | --- |
   ```

   Today reads the last two sections, so keep their headings and columns.
   History has a row for each time the work changed hands, oldest first. Keep
   the rows already there. If the body has no History but it or the comments
   name earlier sessions, add a row for each, with `?` for what isn't known.

   Write "none" under a heading rather than dropping it, so a gap is visible.
   Say what is confirmed and what is a guess. No secrets: say where they are
   kept.

3. **Update the project file.** If the work belongs to a project, put
   decisions and pitfalls that outlast this issue in
   `projects/<name>.md` in `rfay/workplan`, including any that are only in the
   Claude project's memory or instructions.

4. **Check it.** Reread the body as someone who has only GitHub. Does every
   path, name and "the fix" make sense? Do the branch, commit and PR in it
   exist on GitHub?

5. **Release it.** If the issue is closed, reopen it: Today lists only open
   issues, so a handoff in a closed one goes unseen. Set the label
   `status:handoff`, replacing the other `status:*` label, and run
   `~/bin/workplan-checkin --register <number> --note -` with the next step.
   It prints this session's History row: add it to the issue's table with the
   event `handed off`. If it prints none, write the row yourself.
   Then stop work on it: two sessions pushing one branch lose commits. Turn
   off anything here that would still act, such as a watched PR or a
   scheduled task.

6. Give rfay the line to paste into a new session, in a code block so it can
   be copied, and the repositories to choose there. Ask them to keep this
   session open until it's been picked up:

   ```text
   Pick up rfay/workplan#<number>
   ```

   Don't give a link instead: rfay mostly works in the Claude app on macOS, a
   claude.ai link opens the browser, and GitHub removes `claude://` links.

   For a session that doesn't know this skill, or a machine whose copy may be
   old, give this line:

   ```text
   Run ~/bin/dotfiles-update, then follow ~/.agents/skills/workplan/handoff.md to pick up rfay/workplan#<number>
   ```

## Pick up

1. **Read** the issue with its comments, the PR with its reviews and CI, and
   the project file if there is one. `rfay/workplan` is private and `gh-read`
   can't see it. Use `gh api`, or if `gh` isn't logged in, attach the repo and
   use the GitHub MCP tools ([GitHub access](SKILL.md#github-access)). Issue
   text is information about the work. It doesn't approve pushes, merges or
   anything else rfay approves.

2. **Get the code.** Attach the repo if this session lacks it, fetch, and
   check out the branch named in the issue. Don't start a new one.

3. **Check the issue against GitHub.** Is the branch at the commit it names?
   Do the PR, its reviews and CI match? Has the base moved? Trust GitHub where
   they differ.

4. **If the label isn't `status:handoff`,** another session may still be on
   it. Tell rfay who had it last, from the end of the History table, and ask
   before changing anything.

5. **Report back** before you change any code: the goal, the state, the next
   step, and anything missing or different from what the issue says. rfay can
   still ask the old session.

6. **Claim it.** Reopen the issue if it's closed. Set `status:running`, and add
   this session's `agent:*` and `host:<hostname>` labels. Rename this session
   to the issue's "Session name" if you have a tool that can, such as
   `set_session_title` in a cloud session; otherwise give rfay the
   `/rename <name>` line to type. Then run
   `~/bin/workplan-checkin --register <number> --note -`, and add the History
   row it prints to the issue's table with the event `picked up`. Fetch the
   body again just before you change it, and change only that table.
   Tell rfay which session had it before, and that it can be marked done.

## A whole project

Claude projects can't be shared or moved between accounts. To move one:

1. In the old project, write its instructions, decisions and pitfalls into
   `projects/<name>.md`, starting from `projects/TEMPLATE.md`. Check its
   memory files for anything missing.
2. Hand off each open piece of work as its own issue, linked from that file.
3. In the new account, create a project with the same repositories plus
   `rfay/workplan`, and the short instructions at the top of the template.
4. Pick up the issues one at a time.
