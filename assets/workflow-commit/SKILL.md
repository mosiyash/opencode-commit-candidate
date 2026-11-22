---
name: workflow-commit
description: Use when a project requests a commit, commit preview, or a drift-safe compact Git commit flow.
---

# Commit Workflow

Commit does not imply push, deploy, release, amend, rebase, or hook bypass.

For a requested commit, use exactly two tool calls unless a concrete blocker occurs.

1. Send reviewed explicit task paths, one per line, to `make commit-inspect-paths`.
   It returns a compact candidate and leaves normal staging untouched.
2. Send a one-line commit message on stdin to
   `OPENCODE_COMMIT_CANDIDATE=<id> make commit-create`.
   `COMMIT_OK` is sufficient success evidence.

Without the Make adapter, call `.opencode/commit-candidate/commit-candidate.py` directly:
use `inspect --paths-stdin`, then set `OPENCODE_COMMIT_CANDIDATE` and use
`commit --candidate-env --message-stdin`.

`make commit-inspect` is for human preview only. It does not read stdin and selects the
whole dirty worktree. An agent must not create its candidate by this route. A human may
explicitly opt in with `OPENCODE_COMMIT_ALLOW_ALL_WORKTREE=1`.

Do not reread a full patch when it was reviewed during the current task and compact scope
is homogeneous. Read the private `patch_file` for unreviewed, mixed, risky, or explicitly
previewed changes.

For stale HEAD or patch drift, inspect once more only if scope remains obviously intended.
For a hook failure, created-but-nonzero result, verification failure,
`COMMIT_CREATED_WORKTREE_CHANGED`, or concurrent index report, do not retry the commit;
establish actual Git state and report it. The helper lock does not serialize external Git
commands; a created race result is structured evidence, not a retry signal. Never push,
deploy, release, amend, force, reset, or bypass hooks in this workflow.
