---
description: Create a reviewed ordinary commit with the compact candidate flow
agent: build
subtask: false
---

Load and follow the `workflow-commit` skill. This command explicitly authorizes one
ordinary commit. Optional context: $ARGUMENTS

Do not edit files, run unrelated checks, push, deploy, release, amend, force, or bypass
hooks. Unless blocked, use exactly two calls: send exact reviewed paths to
`make commit-inspect-paths`, then send a one-line message to
`OPENCODE_COMMIT_CANDIDATE=<id> make commit-create`. If the adapter is absent, use the installed direct
helper fallback described by `workflow-commit`. Do not use bare `make commit-inspect` as
an agent.
