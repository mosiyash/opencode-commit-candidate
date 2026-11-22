---
name: commit-candidate-flow
description: Use when preparing, previewing, or creating a Git commit with commit candidates, exact paths, compact inspection, or drift-safe commits.
---

# Commit Candidate Flow

Use the installed project helper at `.opencode/commit-candidate/commit-candidate.py`.
When the Make adapter is installed, use `make commit-inspect-paths` and `make commit-create`.

Commit is a two-phase operation and never implies push, deploy, release, amend, rebase, or hook bypass.

1. Identify the exact reviewed task paths. In one tool call, send them one per line to
   `make commit-inspect-paths`. It creates a private exact binary patch in
   `/tmp/opencode/commit-candidates/<repository-hash>/`, does not alter the ordinary
   index, and returns `COMMIT_CANDIDATE`, compact status, files, and diff stat.
2. Review the compact scope. Read `patch_file` only when the patch was not already
   reviewed, the scope is mixed, or the user requests a deep preview. In a second tool
   call, send a one-line message on stdin to
   `OPENCODE_COMMIT_CANDIDATE=<id> make commit-create`.
   `COMMIT_OK` verifies the created parent, tree, and selected worktree paths.

Without the Make adapter, use the same helper directly: pipe paths to
`python3 .opencode/commit-candidate/commit-candidate.py inspect --paths-stdin`, then
pipe the message to `OPENCODE_COMMIT_CANDIDATE=<id> python3
.opencode/commit-candidate/commit-candidate.py commit --candidate-env --message-stdin`.

`make commit-inspect` is a human preview only: it does not read stdin and selects the
entire dirty worktree. Agents must use explicit paths. An all-worktree candidate cannot
be created until a human explicitly sets `OPENCODE_COMMIT_ALLOW_ALL_WORKTREE=1`.

The helper blocks pre-existing staging, ignored paths, common secret filenames, unsafe
pathspecs, whitespace errors, stale HEAD, and changed candidate patches. It consumes
stale, tampered, hook-failed, and ambiguous candidates. Never retry a consumed candidate.
On `COMMIT_CREATED_VERIFICATION_FAILED`, `COMMIT_CREATED_HOOK_FAILED`, or
`COMMIT_CREATED_WORKTREE_CHANGED`, do not create another commit; inspect the actual HEAD
and report it. A concurrent ordinary index lock or change is preserved and reported
through `index_sync`; do not overwrite it. The helper lock does not serialize ordinary
external Git commands: an external race can only produce a structured created failure,
never a reason to retry.

## Installation

If project runtime is absent, explain the missing path. When the user explicitly asks to
install it, first run the global skill installer with `--dry-run`, report its exact
changes, then apply only after explicit installation approval. A normal commit request
must not install or modify project files silently.

For a project with an existing local commit policy, recommend `--runtime-only`: it installs
only `.opencode/commit-candidate/` and optionally the bounded Make include, without
validating or changing `.opencode/skills/workflow-commit/SKILL.md` or
`.opencode/commands/commit.md`. It composes with `--with-make` or `--without-make`.

Do not use `git add .`, `--no-verify`, force operations, push, deploy, or release as a
fallback. If the helper itself is unavailable, explain the missing runtime and the
explicit-install procedure instead of silently replacing this flow.
