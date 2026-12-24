# Workplan check-ins

rfay runs many Claude and Codex sessions at once and tracks them in the
private repo `rfay/workplan`. A hook, `~/bin/workplan-checkin`, records each
session by itself. What it can't record is context: what the work is for,
where it stands, and what rfay has to do. Add that as a note.

- For a task that changes files, makes a branch or PR, or will outlast this
  reply, write a note once the goal is clear. Update it before you hand back
  if where it stands has changed. Skip it for questions and lookups.

  ```bash
  ~/bin/workplan-checkin --note - <<'EOF'
  <goal, with the issue or PR; where it stands; what's next or what rfay must do>
  EOF
  ```

  One to three sentences, 400 characters or fewer, for a reader who has
  forgotten this session. It replaces the earlier note. No secrets. If it
  fails, say so once and carry on.
- Hand work to another session, account or agent through GitHub, not a
  `HANDOFF.md`: a pushed branch and a workplan issue.
- When rfay mentions workplan, registering, checking in, tracking the work,
  handing it off, picking up `rfay/workplan#<n>`, or marking the session done,
  use the `workplan` skill (`/workplan`). Without skills, read
  `~/.agents/skills/workplan/SKILL.md`.
