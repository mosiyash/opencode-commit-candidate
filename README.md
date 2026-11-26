# commit-candidate-flow

Safe, fast two-phase Git commit workflow for OpenCode with exact patch fingerprints, drift protection, hook handling, and compact context output.

## Purpose

The helper snapshots selected worktree paths in a temporary Git index, stores a private
binary patch, then commits exactly that patch only if HEAD and the selected patch are
unchanged. It never stages unrelated worktree changes in the ordinary index.

## Requirements

- Python 3.10 or newer
- Git and a Unix platform with Python `fcntl`
- GNU Make when using the optional Make adapter

An existing `HEAD` is required. Unborn repositories are intentionally outside this small
workflow's scope.

## Install

Clone this repository as a global OpenCode skill:

```sh
git clone https://github.com/mosiyash/opencode-commit-candidate.git \
  ~/.config/opencode/skills/commit-candidate-flow
```

Restart OpenCode after installing a global skill. Install runtime files into a project:

```sh
python3 ~/.config/opencode/skills/commit-candidate-flow/scripts/install.py --project /path/to/project
```

The default installs the Make adapter when an existing `Makefile` can be safely updated.
Use `--without-make` to install the direct-helper workflow and command templates without
changing a Makefile. Use `--dry-run` to preview or `--check` to verify an installation.
The installer never commits and never uses the network.

For a project that already owns its local commit policy, use `--runtime-only`. It installs
only `.opencode/commit-candidate/` (helper, Make adapter, and tests), optionally updates
the bounded Makefile include, and neither validates nor changes
`.opencode/skills/workflow-commit/SKILL.md` or `.opencode/commands/commit.md`:

```sh
python3 ~/.config/opencode/skills/commit-candidate-flow/scripts/install.py \
  --project /path/to/project --runtime-only --with-make
```

`--runtime-only` also composes with `--without-make`, `--dry-run`, and `--check`.

### Delegated Self-Check

After successful argument parsing, `--check --json` writes exactly one schema-1 JSON report to
stdout and exits `0` only for a healthy installation, `1` for an unhealthy installation, or `2`
for an invalid or missing project. Argument syntax errors, including `--json` without `--check`,
retain argparse's standard code `2` and stderr diagnostics. It is intended for a project-owned
delegator to inspect this package without parsing human diagnostics:

```sh
python3 scripts/install.py --project /path/to/project --check --json
```

The report identifies the package revision when this checkout has a Git `HEAD`, checks each
runtime file without trusting symlinks or non-regular files, reports Make adapter state, and
states whether policy files were checked. `remediation` is structured arguments, never a shell
command: missing-only states can offer a safe install invocation; file drift and Make markers
that conflict, differ, or are malformed require manual resolution because the installer never
overwrites. `--runtime-only` deliberately excludes project-owned policy files from the check.

## Commands

```sh
printf '%s\n' path/a path/b | make commit-inspect-paths
printf '%s\n' 'Describe completed work' | OPENCODE_COMMIT_CANDIDATE=<id> make commit-create
make commit-inspect
```

Without the Make adapter:

```sh
printf '%s\n' path/a path/b | python3 .opencode/commit-candidate/commit-candidate.py inspect --paths-stdin
printf '%s\n' 'Describe completed work' | OPENCODE_COMMIT_CANDIDATE=<id> python3 .opencode/commit-candidate/commit-candidate.py commit --candidate-env --message-stdin
```

The bare inspect command is human preview only. It does not consume stdin and creates an
all-worktree candidate. Creating it requires `OPENCODE_COMMIT_ALLOW_ALL_WORKTREE=1`.
Set `DEBUG=1` on Make commands, or `OPENCODE_COMMIT_DEBUG=1` for direct helper calls, to
write timing diagnostics to stderr.

## Security And Failure Model

Candidate metadata and patches are mode `0600`; default storage is repository-scoped at
`/tmp/opencode/commit-candidates/<stable-repository-hash>/`. The helper blocks ignored
paths and common secret-bearing filenames, unsafe pathspecs, staged changes, whitespace
errors, candidate tampering, patch drift, and HEAD drift. It uses a repository lock and
preserves a concurrent real-index lock or modification rather than overwriting it.

Hooks run normally. The helper itself does not modify unrelated worktree paths, but hooks
are trusted programs and their side effects are not rolled back. A failed hook consumes
the candidate. If Git creates the exact commit but exits nonzero, the helper reports
`COMMIT_CREATED_HOOK_FAILED` and exits nonzero: do not retry. If post-commit verification
is ambiguous, it reports `COMMIT_CREATED_VERIFICATION_FAILED`. If a hook or concurrent
process changes selected worktree paths after validation, it reports
`COMMIT_CREATED_WORKTREE_CHANGED`. Inspect actual Git state before any further action.
The helper lock does not serialize external Git commands; a HEAD race can create the
reviewed patch on an unexpected parent only as a structured created failure, never a
reason to retry.

## Limitations

Filename heuristics cannot prove a file contains no secret. The helper does not support
unborn repositories, multi-line commit messages, Windows without `fcntl`, or automatic
cleanup of old candidate files. It never pushes, deploys, releases, rebases, amends, or
bypasses hooks.

## Development

```sh
make help
make test
make syntax
make check
```

Tests create disposable repositories and temporary files only under `/tmp/opencode/`.

## License

MIT
