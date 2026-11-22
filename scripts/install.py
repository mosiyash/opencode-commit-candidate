#!/usr/bin/env python3
"""Install commit-candidate-flow into a local project without overwriting conflicts."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
MARKER_START = "# >>> opencode-commit-candidate >>>"
MARKER_END = "# <<< opencode-commit-candidate <<<"
INCLUDE_BLOCK = f"{MARKER_START}\ninclude .opencode/commit-candidate/commit-candidate.mk\n{MARKER_END}\n"
RUNTIME_FILES = {
    ROOT / "assets/commit-candidate.py": Path(".opencode/commit-candidate/commit-candidate.py"),
    ROOT / "assets/commit-candidate.mk": Path(".opencode/commit-candidate/commit-candidate.mk"),
    ROOT / "tests/commit-candidate.test.sh": Path(".opencode/commit-candidate/tests/commit-candidate.test.sh"),
}
POLICY_FILES = {
    ROOT / "assets/workflow-commit/SKILL.md": Path(".opencode/skills/workflow-commit/SKILL.md"),
    ROOT / "assets/commands/commit.md": Path(".opencode/commands/commit.md"),
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, type=Path, help="target project directory")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--with-make", dest="with_make", action="store_true", default=True,
                      help="install a bounded Makefile include (default)")
    mode.add_argument("--without-make", dest="with_make", action="store_false",
                      help="do not update the project Makefile")
    parser.add_argument("--runtime-only", action="store_true",
                        help="install runtime files without changing local skill or command policy")
    parser.add_argument("--dry-run", action="store_true", help="show changes without writing")
    parser.add_argument("--check", action="store_true", help="verify installed files without writing")
    return parser.parse_args()


def same_file(source: Path, destination: Path) -> bool:
    return destination.exists() and destination.is_file() and source.read_bytes() == destination.read_bytes()


def atomic_write(destination: Path, content: bytes, mode: int) -> None:
    descriptor, temporary_name = tempfile.mkstemp(prefix=f".{destination.name}.", dir=destination.parent)
    temporary = Path(temporary_name)
    try:
        os.fchmod(descriptor, mode)
        with os.fdopen(descriptor, "wb") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, destination)
        directory = os.open(destination.parent, os.O_RDONLY)
        try:
            os.fsync(directory)
        finally:
            os.close(directory)
    finally:
        temporary.unlink(missing_ok=True)


def selected_files(runtime_only: bool) -> dict[Path, Path]:
    return RUNTIME_FILES if runtime_only else RUNTIME_FILES | POLICY_FILES


def validate(project: Path, with_make: bool, runtime_only: bool) -> list[str]:
    problems = []
    for source, relative in selected_files(runtime_only).items():
        destination = project / relative
        if not same_file(source, destination):
            problems.append(f"missing or changed: {relative}")
    if with_make:
        makefile = project / "Makefile"
        if not makefile.is_file() or INCLUDE_BLOCK not in makefile.read_text(encoding="utf-8"):
            problems.append("missing marker-bounded Makefile include")
    return problems


def install_file(source: Path, destination: Path, dry_run: bool) -> None:
    if destination.exists():
        if same_file(source, destination):
            print(f"unchanged {destination}")
            return
        raise RuntimeError(f"conflict: refusing to overwrite {destination}")
    print(f"install {destination}")
    if not dry_run:
        destination.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
        atomic_write(destination, source.read_bytes(), 0o755 if source.suffix in {".py", ".sh"} else 0o644)


def preflight(project: Path, with_make: bool, runtime_only: bool) -> None:
    """Reject every conflict before copying the first runtime file."""
    for source, relative in selected_files(runtime_only).items():
        destination = project / relative
        for parent in destination.parents:
            if parent == project.parent:
                break
            if parent.exists() and not parent.is_dir():
                raise RuntimeError(f"conflict: install parent is not a directory: {parent}")
        if destination.exists() and not same_file(source, destination):
            raise RuntimeError(f"conflict: refusing to overwrite {destination}")
    if not with_make:
        return
    makefile = project / "Makefile"
    if makefile.exists() and not makefile.is_file():
        raise RuntimeError(f"conflict: Makefile is not a regular file: {makefile}")
    if makefile.is_file():
        text = makefile.read_text(encoding="utf-8")
        starts, ends = text.count(MARKER_START), text.count(MARKER_END)
        if starts != ends or starts > 1:
            raise RuntimeError("conflict: malformed or duplicate commit-candidate Makefile markers")
        if starts == 1 and INCLUDE_BLOCK not in text:
            raise RuntimeError("conflict: existing commit-candidate Makefile block differs")


def update_makefile(project: Path, dry_run: bool) -> None:
    makefile = project / "Makefile"
    if not makefile.exists():
        print("manual step: create or choose the project Makefile, then add exactly:")
        print(INCLUDE_BLOCK, end="")
        return
    if not makefile.is_file():
        raise RuntimeError(f"conflict: Makefile is not a regular file: {makefile}")
    text = makefile.read_text(encoding="utf-8")
    starts, ends = text.count(MARKER_START), text.count(MARKER_END)
    if starts != ends or starts > 1:
        raise RuntimeError("conflict: malformed or duplicate commit-candidate Makefile markers")
    if starts == 1:
        if INCLUDE_BLOCK not in text:
            raise RuntimeError("conflict: existing commit-candidate Makefile block differs")
        print(f"unchanged {makefile}")
        return
    print(f"update {makefile}")
    if not dry_run:
        suffix = "" if text.endswith("\n") or not text else "\n"
        atomic_write(makefile, (text + suffix + INCLUDE_BLOCK).encode("utf-8"), makefile.stat().st_mode & 0o777)


def main() -> int:
    args = parse_args()
    project = args.project.resolve()
    if not project.is_dir():
        print(f"error: project directory does not exist: {project}", file=sys.stderr)
        return 2
    if args.check:
        problems = validate(project, args.with_make, args.runtime_only)
        if problems:
            for problem in problems:
                print(f"error: {problem}", file=sys.stderr)
            return 1
        print("commit-candidate-flow installation: OK")
        return 0
    try:
        preflight(project, args.with_make, args.runtime_only)
        for source, relative in selected_files(args.runtime_only).items():
            install_file(source, project / relative, args.dry_run)
        if args.with_make:
            update_makefile(project, args.dry_run)
    except RuntimeError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    print("dry-run complete" if args.dry_run else "installation complete")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
