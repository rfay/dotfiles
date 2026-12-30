---
name: workplan
description: Record this session's context in rfay's workplan tracker, so rfay can find the work again. Adds or updates the session's note on the Today page, links an issue, hands work off to another session, account or agent, picks it up, or marks the session done. Use for "/workplan", "workplan-checkin", "register in workplan", "check in", "track this", "update workplan", "mark this session done in workplan", "what's on my workplan", "hand this off", "write a handoff", "continue this in my other account", "pick up rfay/workplan#12".
argument-hint: "[note text | done | track [issue] | handoff | pickup <issue> | list]"
---

# Workplan

`rfay/workplan` is a private repo that tracks every Claude and Codex session
rfay runs. Its "Today" issue lists them. A hook already records each session's
host, branch, title, PRs, whose turn it is, and the first line of the last
message. It can't tell what the work is for or what happens next. You add
that, as a note.

If `~/bin/workplan-checkin` doesn't exist on this machine, say so. Handoff and
pickup still work without it; skip the steps that run it.

## Which action

| rfay says | Do |
| --- | --- |
| `/workplan`, "register", "check in", "update workplan" | [Write a note](#write-a-note) |
| `/workplan <text>` | Write a note built on that text |
| `/workplan done`, "mark this session done" | [Mark it done](#mark-it-done) |
| `/workplan track`, "keep an issue for this" | [Track an issue](#track-an-issue) |
| `/workplan handoff`, "hand this off" | [handoff.md](handoff.md#hand-off) |
| `/workplan pickup <issue>`, "pick up rfay/workplan#12" | [handoff.md](handoff.md#pick-up) |
| `/workplan list`, "what's on my workplan" | [Read Today](#read-today) |

For a handoff or a pickup, read `~/.agents/skills/workplan/handoff.md` when it
exists, not the copy next to this file. Runners copy skills when they start,
so a session's own copy can be older than the current steps.

## Write a note

Write it from the conversation; don't ask rfay for the text. Assume a reader
who has forgotten this session. In one to three sentences, 400 characters or
fewer, since Today cuts it there:

1. What the work is for, with the issue or PR it's about.
2. Where it stands: what is done, and what failed or is untested.
3. What happens next, or exactly what rfay has to decide or do.

Not "Working on the mkcert PR", but "Makes mkcert install its CA in snap and
Flatpak Firefox (ddev/mkcert#31). PR #32 is open and passing; stasadev asked
for a test on a real snap install. Next: rfay runs that on ub-2604."

Run it from the checkout you're working in. The quoted `'EOF'` keeps backticks
and `$` in the text from being run:

```bash
~/bin/workplan-checkin --note - <<'EOF'
<the note>
EOF
```

It replaces the earlier note, so include what still matters from that one. It
also registers the session and rebuilds Today. Report what it prints. Never
put a secret in a note.

## Mark it done

```bash
~/bin/workplan-checkin --done --note - <<'EOF'
<how it ended: what merged or was decided, and anything left over>
EOF
```

If this session has an open workplan issue, close it too when its PR merged or
the work was dropped.

## Track an issue

An issue is for work that outlives this session, or that several sessions
share. Keep one only when rfay asks, when you hand work off, or when this
session already has one.

Read and write issues as in [GitHub access](#github-access).

1. Search open issues for the work, and reuse one that matches.
2. Otherwise create one. Title: what the work is, in a few words. Body: the
   goal, and links to the upstream issue or PR. Labels: one `status:*`,
   `agent:claude` or `agent:codex`, and `host:<hostname>`.
3. Link it by adding `--register <number>` to the `--note` command above.
4. When you hand back, set the status label, removing the previous one, and
   post one comment:

   ```markdown
   **<status>** · `<hostname>` · <agent>
   - Checkout: `<absolute path>` on `<branch>`
   - PR: <url, or none>
   - Session: <claude.ai link, or how to resume>
   - Next: <one line: what rfay or the next agent does>
   ```

Statuses: `status:running`, `status:waiting-on-me` (rfay must act),
`status:in-review` (PR open, waiting on reviewers or CI), `status:handoff`
(ready for another session to pick up), `status:parked` (paused on purpose).
Close it as `completed` or `not_planned` when the PR merges or the work is
dropped.

## Read Today

Get the open issue labeled `digest`. Lead with the sessions on rfay's turn: what
each needs, and its link. Then the work that's ready to pick up. Say when the
page was rebuilt.

## GitHub access

These instructions allow `gh` for `rfay/workplan`; for other repos the usual
rules stand. Use `gh api`: in a cloud session the other `gh` commands, such as
`gh issue`, are refused.

```bash
gh api 'repos/rfay/workplan/issues?state=open&per_page=100' --jq '.[] | "#\(.number) \(.title) [\([.labels[].name] | join(", "))]"'
gh api 'repos/rfay/workplan/issues?state=open&labels=digest' --jq '.[0].body'
gh api repos/rfay/workplan/issues/12 --jq .body
gh api repos/rfay/workplan/issues/12/comments --jq '.[].body'
gh api repos/rfay/workplan/issues -f title='<title>' -F body=@<file> -f 'labels[]=status:running' -f 'labels[]=agent:claude'
gh api -X PATCH repos/rfay/workplan/issues/12 -F body=@<file>
gh api -X PATCH repos/rfay/workplan/issues/12 -f state=open
gh api repos/rfay/workplan/issues/12/comments -F body=@<file>
gh api repos/rfay/workplan/issues/12/labels -f 'labels[]=status:handoff'
gh api -X DELETE repos/rfay/workplan/issues/12/labels/status:running
```

Write a body to a file first, so the shell doesn't run what's in it. If `gh`
isn't logged in, a cloud session can attach the repo with `add_repo` (owner
`rfay`, repo `workplan`, access `push`) and use the GitHub MCP tools. If
neither works, say so once and carry on.
