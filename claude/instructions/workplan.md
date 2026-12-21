# Workplan check-ins

rfay runs Claude and Codex sessions on several machines and accounts at once,
and tracks them in the private repo `rfay/workplan`: one open issue per piece
of work. Keep that issue current so rfay can find the work again. Its
`AGENTS.md` has the details; this is the short form.

Every session is recorded automatically: the `workplan-checkin` hook (a
Claude Code hook, Codex's `notify`) writes its account, host, checkout,
branch, first prompt, start and last-active times and resume link to the
`sessions` branch. You don't need to do anything for that.

When rfay asks you to register or track this session in workplan, run
`~/bin/workplan-checkin --register [issue number]` in the checkout you're
working in and report what it prints. That's for sessions that started
before the hook was installed, or to show up right away. When asked to mark
this session done in workplan, run `~/bin/workplan-checkin --done` there.

What the hook can't know is what the work is and whether rfay has to act.
So for any task that changes files, makes a branch or PR, or will outlast
this reply, also keep an issue. Skip it for questions, lookups, and work on
`rfay/workplan` itself.

## Access

- Claude cloud session: attach the repo with `add_repo` (owner `rfay`, repo
  `workplan`, access `push`), then use the GitHub MCP tools or `gh` on it.
- Anywhere else: use `gh` with `-R rfay/workplan`. This allows `gh` for
  `rfay/workplan` only; for other repos the usual `gh` rule stands.
- If neither works, say so once and carry on with the task.

## When you start

1. Look for an open issue for this work: `gh issue list -R rfay/workplan
   --search "<words, branch or upstream issue/PR URL>"`, or MCP
   `list_issues`. Reuse it if found.
2. Otherwise create one. Title: what the work is, in a few words. Body: the
   goal, and links to the upstream issue or PR if any. Labels:
   `status:running`, `agent:claude` or `agent:codex`, and `host:<hostname>`
   (from `hostname`; GitHub creates the label if it's new).
3. In each checkout you work in, run `git config workplan.issue <number>`,
   so the hook links this session to the issue.

## When you hand back

Each time you stop and the next move is rfay's (a question, a review, a
push to approve, the work is done), post one comment on the issue and set
its status label, removing the previous `status:*` label:

```markdown
**<status>** · `<hostname>` · <agent>
- Checkout: `<absolute path>` on `<branch>`
- PR: <url, or none>
- Session: <https://claude.ai/code/session_... (from CLAUDE_CODE_REMOTE_SESSION_ID, cse_ → session_), the Codex task URL, or how to resume a local session>
- Next: <one line: what rfay or the next agent does>
```

Statuses: `status:running`, `status:waiting-on-me` (rfay must act),
`status:in-review` (PR open, waiting on reviewers or CI),
`status:parked` (paused on purpose). One comment per hand-back, not per
step. Close the issue (`state_reason: completed` or `not_planned`) when its
PR merges or the work is dropped.
