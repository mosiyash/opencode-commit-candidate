#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
installer="$root/scripts/install.py"
tmp=$(mktemp -d /tmp/opencode/install-test.XXXXXX)
trap 'rm -rf "$tmp"' EXIT INT TERM

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_fails() { if "$@" >/dev/null 2>&1; then fail "unexpected success: $*"; fi; }

project="$tmp/project"; mkdir -p "$project"; printf 'help:\n\t@:\n' >"$project/Makefile"
git -C "$project" init --quiet; git -C "$project" config user.name Test; git -C "$project" config user.email test@example.invalid
printf 'base\n' >"$project/tracked.txt"; git -C "$project" add Makefile tracked.txt; git -C "$project" commit --quiet -m base
python3 "$installer" --project "$project" --dry-run >"$tmp/dry-run.out"
test ! -e "$project/.opencode" || fail 'dry run wrote files'
grep -F 'update ' "$tmp/dry-run.out" >/dev/null || fail 'dry run did not plan Makefile update'
python3 "$installer" --project "$project" >"$tmp/install.out"
test -x "$project/.opencode/commit-candidate/commit-candidate.py" || fail 'helper not installed'
test -x "$project/.opencode/commit-candidate/tests/commit-candidate.test.sh" || fail 'test not installed'
grep -F '# >>> opencode-commit-candidate >>>' "$project/Makefile" >/dev/null || fail 'include marker missing'
make --no-print-directory -C "$project" help >/dev/null || fail 'Makefile include is invalid'
python3 "$installer" --project "$project" --check >/dev/null || fail 'check failed'
python3 "$installer" --project "$project" >"$tmp/reinstall.out"
grep -F 'unchanged' "$tmp/reinstall.out" >/dev/null || fail 'install is not idempotent'
printf 'changed\n' >"$project/tracked.txt"
printf '%s\n' tracked.txt | make --no-print-directory -C "$project" commit-inspect-paths >"$tmp/installed-inspect.out"
candidate=$(sed -n 's/^COMMIT_CANDIDATE //p' "$tmp/installed-inspect.out"); test -n "$candidate" || fail 'installed inspect did not return candidate'
printf '%s\n' installed-flow | OPENCODE_COMMIT_CANDIDATE="$candidate" make --no-print-directory -C "$project" commit-create >"$tmp/installed-create.out"
grep -F 'COMMIT_OK ' "$tmp/installed-create.out" >/dev/null || fail 'installed create failed'
make --no-print-directory -C "$project" test-commit-flow >/dev/null || fail 'installed flow tests failed'

conflict="$tmp/conflict"; mkdir -p "$conflict/.opencode/commit-candidate"; printf 'different\n' >"$conflict/.opencode/commit-candidate/commit-candidate.py"
assert_fails python3 "$installer" --project "$conflict" --without-make
test ! -e "$conflict/.opencode/skills/workflow-commit/SKILL.md" || fail 'file conflict caused partial install'

marker="$tmp/marker"; mkdir -p "$marker"; printf '# >>> opencode-commit-candidate >>>\nwrong\n# <<< opencode-commit-candidate <<<\n' >"$marker/Makefile"
assert_fails python3 "$installer" --project "$marker"
test ! -e "$marker/.opencode" || fail 'Makefile conflict caused partial install'

duplicate="$tmp/duplicate"; mkdir -p "$duplicate"; printf '# >>> opencode-commit-candidate >>>\ninclude .opencode/commit-candidate/commit-candidate.mk\n# <<< opencode-commit-candidate <<<\n# >>> opencode-commit-candidate >>>\ninclude .opencode/commit-candidate/commit-candidate.mk\n# <<< opencode-commit-candidate <<<\n' >"$duplicate/Makefile"
assert_fails python3 "$installer" --project "$duplicate"

non_regular="$tmp/non-regular"; mkdir -p "$non_regular/Makefile"
assert_fails python3 "$installer" --project "$non_regular"

parent_conflict="$tmp/parent-conflict"; mkdir -p "$parent_conflict"; printf x >"$parent_conflict/.opencode"
assert_fails python3 "$installer" --project "$parent_conflict" --without-make

no_make="$tmp/no-make"; mkdir -p "$no_make"
python3 "$installer" --project "$no_make" >"$tmp/no-make.out"
grep -F 'manual step:' "$tmp/no-make.out" >/dev/null || fail 'missing Makefile did not produce manual step'
test -f "$no_make/.opencode/commit-candidate/commit-candidate.py" || fail 'runtime not installed without Makefile'

without="$tmp/without"; mkdir -p "$without"
python3 "$installer" --project "$without" --without-make --dry-run >"$tmp/without-dry-run.out"
test ! -e "$without/.opencode" || fail 'without-make dry run wrote files'
python3 "$installer" --project "$without" --without-make >/dev/null
test ! -e "$without/Makefile" || fail 'without-make created Makefile'
test -f "$without/.opencode/commands/commit.md" || fail 'without-make omitted direct workflow template'
python3 "$installer" --project "$without" --without-make --check >/dev/null || fail 'without-make check failed'

printf 'installer tests: OK\n'
