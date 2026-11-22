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
test -f "$project/.opencode/skills/workflow-commit/SKILL.md" || fail 'default install omitted skill policy'
test -f "$project/.opencode/commands/commit.md" || fail 'default install omitted command policy'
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

runtime="$tmp/runtime-only"; mkdir -p "$runtime/.opencode/skills/workflow-commit" "$runtime/.opencode/commands"
printf 'help:\n\t@:\n' >"$runtime/Makefile"
printf 'local skill policy\n' >"$runtime/.opencode/skills/workflow-commit/SKILL.md"
printf 'local command policy\n' >"$runtime/.opencode/commands/commit.md"
cp "$runtime/.opencode/skills/workflow-commit/SKILL.md" "$tmp/runtime-skill-before"
cp "$runtime/.opencode/commands/commit.md" "$tmp/runtime-command-before"
python3 "$installer" --project "$runtime" --runtime-only --dry-run >"$tmp/runtime-dry-run.out"
cmp "$tmp/runtime-skill-before" "$runtime/.opencode/skills/workflow-commit/SKILL.md" >/dev/null || fail 'runtime-only dry run changed skill policy'
cmp "$tmp/runtime-command-before" "$runtime/.opencode/commands/commit.md" >/dev/null || fail 'runtime-only dry run changed command policy'
python3 "$installer" --project "$runtime" --runtime-only >/dev/null
cmp "$tmp/runtime-skill-before" "$runtime/.opencode/skills/workflow-commit/SKILL.md" >/dev/null || fail 'runtime-only changed skill policy'
cmp "$tmp/runtime-command-before" "$runtime/.opencode/commands/commit.md" >/dev/null || fail 'runtime-only changed command policy'
test -x "$runtime/.opencode/commit-candidate/commit-candidate.py" || fail 'runtime-only omitted helper'
grep -F '# >>> opencode-commit-candidate >>>' "$runtime/Makefile" >/dev/null || fail 'runtime-only Make include missing'
make --no-print-directory -C "$runtime" help >/dev/null || fail 'runtime-only Make include invalid'
python3 "$installer" --project "$runtime" --runtime-only --check >/dev/null || fail 'runtime-only check failed'
python3 "$installer" --project "$runtime" --runtime-only >"$tmp/runtime-reinstall.out"
grep -F 'unchanged' "$tmp/runtime-reinstall.out" >/dev/null || fail 'runtime-only is not idempotent'

runtime_without="$tmp/runtime-only-without"; mkdir -p "$runtime_without/.opencode/commands"
printf 'local command policy\n' >"$runtime_without/.opencode/commands/commit.md"
python3 "$installer" --project "$runtime_without" --runtime-only --without-make --dry-run >/dev/null
test ! -e "$runtime_without/.opencode/commit-candidate" || fail 'runtime-only without-make dry run wrote files'
python3 "$installer" --project "$runtime_without" --runtime-only --without-make >/dev/null
test ! -e "$runtime_without/Makefile" || fail 'runtime-only without-make created Makefile'
test "$(cat "$runtime_without/.opencode/commands/commit.md")" = 'local command policy' || fail 'runtime-only without-make changed policy'
python3 "$installer" --project "$runtime_without" --runtime-only --without-make --check >/dev/null || fail 'runtime-only without-make check failed'

printf 'installer tests: OK\n'
