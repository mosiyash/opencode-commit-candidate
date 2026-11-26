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
python3 "$installer" --project "$project" --check >"$tmp/plain-check.out" || fail 'check failed'
test "$(cat "$tmp/plain-check.out")" = 'commit-candidate-flow installation: OK' || fail 'plain check output changed'
python3 "$installer" --project "$project" --check --json >"$tmp/healthy.json" 2>"$tmp/healthy.err" || fail 'JSON healthy check failed'
test ! -s "$tmp/healthy.err" || fail 'JSON healthy check wrote stderr'
python3 - "$tmp/healthy.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["schema"] == 1
assert report["component"] == "opencode-commit-candidate"
assert report["status"] == "ok"
assert report["runtime"]["status"] == "ok"
assert all(item["status"] == "ok" for item in report["runtime"]["files"])
assert report["make"] == {"required": True, "status": "ok"}
assert report["policy"] == {"checked": True}
assert report["remediation"] is None
PY
if git -C "$root" rev-parse --verify HEAD >/dev/null 2>&1; then
    python3 - "$tmp/healthy.json" <<'PY'
import json
import re
import sys

assert re.fullmatch(r"[0-9a-f]{40}", json.load(open(sys.argv[1], encoding="utf-8"))["source_revision"])
PY
fi
rm "$project/.opencode/commit-candidate/commit-candidate.mk"
if python3 "$installer" --project "$project" --check --json >"$tmp/missing.json" 2>"$tmp/missing.err"; then fail 'missing runtime JSON check succeeded'; fi
test ! -s "$tmp/missing.err" || fail 'missing runtime JSON check wrote stderr'
python3 - "$tmp/missing.json" "$project" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["status"] == "error"
assert report["runtime"]["status"] == "missing"
assert any(item == {"path": ".opencode/commit-candidate/commit-candidate.mk", "status": "missing"} for item in report["runtime"]["files"])
assert report["remediation"] == {"action": "install", "argv": ["--project", sys.argv[2], "--with-make"]}
PY
python3 - "$tmp/missing.json" "$project" "$installer" <<'PY'
import json
import subprocess
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
subprocess.run([sys.executable, sys.argv[3], *report["remediation"]["argv"]], check=True)
PY
python3 "$installer" --project "$project" --check >/dev/null || fail 'install remediation did not heal missing runtime'
printf 'drift\n' >"$project/.opencode/commit-candidate/commit-candidate.mk"
if python3 "$installer" --project "$project" --check --json >"$tmp/drift.json" 2>"$tmp/drift.err"; then fail 'drift runtime JSON check succeeded'; fi
test ! -s "$tmp/drift.err" || fail 'drift runtime JSON check wrote stderr'
python3 - "$tmp/drift.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["runtime"]["status"] == "drift"
assert report["remediation"] == {"action": "manual", "argv": []}
PY
cp "$root/assets/commit-candidate.mk" "$project/.opencode/commit-candidate/commit-candidate.mk"
assert_fails python3 "$installer" --project "$project" --json
missing_project="$tmp/missing-project"
if python3 "$installer" --project "$missing_project" --check --json >"$tmp/missing-project.json" 2>"$tmp/missing-project.err"; then
    fail 'missing project JSON check succeeded'
else
    status=$?
fi
test "$status" -eq 2 || fail "missing project JSON check exit was $status"
test ! -s "$tmp/missing-project.err" || fail 'missing project JSON check wrote stderr'
python3 - "$tmp/missing-project.json" "$missing_project" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["status"] == "error"
assert report["project"] == sys.argv[2]
PY
python3 "$installer" --project "$project" >"$tmp/reinstall.out"
grep -F 'unchanged' "$tmp/reinstall.out" >/dev/null || fail 'install is not idempotent'
spoof="$tmp/spoof"; mkdir -p "$spoof"; git -C "$spoof" init --quiet
git -C "$spoof" config user.name Test; git -C "$spoof" config user.email test@example.invalid
printf 'spoof\n' >"$spoof/tracked.txt"; git -C "$spoof" add tracked.txt; git -C "$spoof" commit --quiet -m spoof
GIT_DIR="$spoof/.git" GIT_WORK_TREE="$spoof" python3 "$installer" --project "$project" --check --json >"$tmp/git-env.json" || fail 'Git environment JSON check failed'
python3 - "$tmp/git-env.json" "$root" <<'PY'
import json
import subprocess
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
expected = subprocess.check_output(["git", "-C", sys.argv[2], "rev-parse", "HEAD"], text=True).strip()
assert report["source_revision"] == expected
PY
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

symlink_parent="$tmp/symlink-parent"; mkdir -p "$symlink_parent" "$symlink_parent-target"; ln -s "$symlink_parent-target" "$symlink_parent/.opencode"
if python3 "$installer" --project "$symlink_parent" --runtime-only --without-make --check --json >"$tmp/symlink-parent.json" 2>"$tmp/symlink-parent.err"; then fail 'symlinked parent JSON check succeeded'; fi
test ! -s "$tmp/symlink-parent.err" || fail 'symlinked parent JSON check wrote stderr'
python3 - "$tmp/symlink-parent.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["runtime"]["status"] == "drift"
assert report["remediation"] == {"action": "manual", "argv": []}
PY
if python3 "$installer" --project "$symlink_parent" --runtime-only --without-make --check >"$tmp/symlink-parent.out" 2>"$tmp/symlink-parent-plain.err"; then fail 'symlinked parent plain check succeeded'; fi
grep -F 'unsafe symlink in install path:' "$tmp/symlink-parent-plain.err" >/dev/null || fail 'plain check did not explain symlink'
if python3 "$installer" --project "$symlink_parent" --runtime-only --without-make >"$tmp/symlink-parent-install.out" 2>"$tmp/symlink-parent-install.err"; then fail 'symlinked parent install succeeded'; fi
grep -F 'install path contains symlink:' "$tmp/symlink-parent-install.err" >/dev/null || fail 'install did not explain symlink'

symlink_leaf="$tmp/symlink-leaf"; mkdir -p "$symlink_leaf/.opencode/commit-candidate"
ln -s "$root/assets/commit-candidate.py" "$symlink_leaf/.opencode/commit-candidate/commit-candidate.py"
if python3 "$installer" --project "$symlink_leaf" --runtime-only --without-make --check --json >"$tmp/symlink-leaf.json"; then fail 'symlinked leaf JSON check succeeded'; fi
python3 - "$tmp/symlink-leaf.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["runtime"]["status"] == "drift"
PY
assert_fails python3 "$installer" --project "$symlink_leaf" --runtime-only --without-make
rm "$symlink_leaf/.opencode/commit-candidate/commit-candidate.py"
ln -s "$tmp/does-not-exist" "$symlink_leaf/.opencode/commit-candidate/commit-candidate.py"
if python3 "$installer" --project "$symlink_leaf" --runtime-only --without-make --check --json >"$tmp/dangling-symlink.json"; then fail 'dangling symlink JSON check succeeded'; fi
python3 - "$tmp/dangling-symlink.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["runtime"]["status"] == "drift"
PY
assert_fails python3 "$installer" --project "$symlink_leaf" --runtime-only --without-make

no_make="$tmp/no-make"; mkdir -p "$no_make"
python3 "$installer" --project "$no_make" >"$tmp/no-make.out"
grep -F 'manual step:' "$tmp/no-make.out" >/dev/null || fail 'missing Makefile did not produce manual step'
test -f "$no_make/.opencode/commit-candidate/commit-candidate.py" || fail 'runtime not installed without Makefile'
if python3 "$installer" --project "$no_make" --check --json >"$tmp/no-make.json"; then fail 'missing Makefile JSON check succeeded'; fi
python3 - "$tmp/no-make.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["make"] == {"required": True, "status": "missing"}
assert report["remediation"] == {"action": "manual", "argv": []}
PY

without="$tmp/without"; mkdir -p "$without"
python3 "$installer" --project "$without" --without-make --dry-run >"$tmp/without-dry-run.out"
test ! -e "$without/.opencode" || fail 'without-make dry run wrote files'
python3 "$installer" --project "$without" --without-make >/dev/null
test ! -e "$without/Makefile" || fail 'without-make created Makefile'
test -f "$without/.opencode/commands/commit.md" || fail 'without-make omitted direct workflow template'
python3 "$installer" --project "$without" --without-make --check >/dev/null || fail 'without-make check failed'
python3 "$installer" --project "$without" --without-make --check --json >"$tmp/without.json" || fail 'without-make JSON check failed'
python3 - "$tmp/without.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["status"] == "ok"
assert report["make"] == {"required": False, "status": "not-required"}
PY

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

marker_json="$tmp/marker-json"; mkdir -p "$marker_json"
python3 "$installer" --project "$marker_json" --runtime-only --without-make >/dev/null
printf '# >>> opencode-commit-candidate >>>\nwrong\n# <<< opencode-commit-candidate <<<\n' >"$marker_json/Makefile"
if python3 "$installer" --project "$marker_json" --runtime-only --with-make --check --json >"$tmp/marker.json" 2>"$tmp/marker.err"; then fail 'marker conflict JSON check succeeded'; fi
test ! -s "$tmp/marker.err" || fail 'marker conflict JSON check wrote stderr'
python3 - "$tmp/marker.json" <<'PY'
import json
import sys

report = json.load(open(sys.argv[1], encoding="utf-8"))
assert report["runtime"]["status"] == "ok"
assert report["make"] == {"required": True, "status": "conflict"}
assert report["policy"] == {"checked": False}
assert report["remediation"] == {"action": "manual", "argv": []}
PY

printf 'installer tests: OK\n'
