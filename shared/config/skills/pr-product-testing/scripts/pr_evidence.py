#!/usr/bin/env python3
"""Stage product-testing recordings and publish them into a pull request's body.

    pr-evidence add S1 S1.webm --title "Admin connects Okta with a pasted org URL"
    pr-evidence add S2 cli-run.mp4 cli-run.txt --title "Bad input exits 2 with a hint"
    pr-evidence status
    pr-evidence publish

``add`` records HEAD as the commit the scenario was recorded against, so commit before recording.
A full-range video (agent-browser's WebM) is re-encoded to limited-range MP4 so browsers play it in
its true colours. ``publish`` writes the PR body's ``## Product testing`` section (the scenario table,
one subsection per scenario, and a hidden metadata comment) and uploads videos and screenshots into it
with ``gh pr edit --attach``. Transcripts are inlined in collapsed blocks. Nothing is stored in the
repository; staging lives in the worktree's git directory. Publishing needs GitHub CLI 2.99 or newer.

Standard library only, Python 3.9 or newer (macOS's /usr/bin/python3). ffmpeg comes from the imageio-ffmpeg package when the pr-evidence wrapper
installs it through uv, else from PATH.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

STATE_NAME = "state.json"
BODY_NAME = "pr-body.md"
MIN_GH_VERSION = (2, 99, 0)
PLACEHOLDER = "TODO"
TABLE_COLUMNS = ("ID", "Scenario", "Steps", "Expected", "Observed")

SCENARIO_ID_RE = re.compile(r"^[A-Za-z][A-Za-z0-9-]{0,31}$")
SAFE_NAME_RE = re.compile(r"[^A-Za-z0-9._-]")
SECTION_TITLE_RE = re.compile(r"^##\s+Product testing\s*$", re.IGNORECASE)
FENCE_RE = re.compile(r"^ {0,3}(?P<fence>`{3,}|~{3,})(?P<info>[^\n]*)$")
CELL_SPLIT_RE = re.compile(r"(?<!\\)\|")
PLACEHOLDER_RE = re.compile(r"^[\s_*`]*(todo|tbd|fill (this )?in|n/?a)\b", re.IGNORECASE)
META_RE = re.compile(r"<!--\s*product_testing:\s*(?P<json>\{.*?\})\s*-->", re.DOTALL)
# VP8 cannot carry the full-range flag, so a full-range WebM plays washed out unless re-encoded.
FULL_RANGE_RE = re.compile(r"Video: .*?\byuv(j\w*|\w*\(pc\b)")

_SUFFIX_KINDS = {
    ".mp4": "videos", ".mov": "videos", ".webm": "videos", ".gif": "videos",
    ".png": "screenshots", ".jpg": "screenshots", ".jpeg": "screenshots",
    ".txt": "transcripts", ".md": "transcripts", ".json": "transcripts", ".jsonl": "transcripts",
    ".log": "transcripts",
}  # fmt: skip
# GitHub's attachment limits; transcripts are inlined into the size-limited PR body.
MAX_BYTES = {"videos": 100 * 1024 * 1024, "screenshots": 10 * 1024 * 1024, "transcripts": 20 * 1024}


class EvidenceError(RuntimeError):
    """A user-facing failure; printed without a traceback."""


# --- environment -------------------------------------------------------------------------------


def _ffmpeg() -> str | None:
    try:
        import imageio_ffmpeg  # type: ignore[import-not-found]

        return str(imageio_ffmpeg.get_ffmpeg_exe())
    except Exception:  # noqa: BLE001 - optional dependency; fall back to PATH
        return shutil.which("ffmpeg")


def _gh() -> str:
    # PR_EVIDENCE_GH points at a specific GitHub CLI, for machines where the one on PATH is too old.
    return os.environ.get("PR_EVIDENCE_GH", "gh")


def _git(*args: str, cwd: Path) -> str:
    result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, check=False)
    if result.returncode != 0:
        raise EvidenceError(f"git {' '.join(args)} failed: {result.stderr.decode(errors='replace').strip()}")
    return result.stdout.decode(errors="replace").strip()


def _run_gh(*args: str, cwd: Path) -> str:
    try:
        result = subprocess.run([_gh(), *args], cwd=cwd, capture_output=True, text=True, check=False)
    except OSError as exc:
        raise EvidenceError(f"GitHub CLI could not run: {exc}") from exc
    if result.returncode != 0:
        raise EvidenceError(f"gh {' '.join(args[:2])} failed: {result.stderr.strip()}")
    return result.stdout


def _repo_root() -> Path:
    try:
        return Path(_git("rev-parse", "--show-toplevel", cwd=Path.cwd()))
    except EvidenceError as exc:
        raise EvidenceError("run pr-evidence inside the PR's git worktree") from exc


def _staging(root: Path) -> Path:
    """This branch's staging directory inside the git directory: never committed, never dirty."""
    branch = _git("rev-parse", "--abbrev-ref", "HEAD", cwd=root)
    name = SAFE_NAME_RE.sub("_", branch) if branch != "HEAD" else "detached"
    return Path(_git("rev-parse", "--path-format=absolute", "--git-path", "product-testing", cwd=root)) / name


def _load_state(root: Path) -> dict[str, Any]:
    path = _staging(root) / STATE_NAME
    if not path.exists():
        return {"pr": None, "scenarios": {}}
    loaded = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(loaded, dict) or not isinstance(loaded.get("scenarios"), dict):
        raise EvidenceError(f"{path} is not a pr-evidence state file; run `pr-evidence reset`")
    return loaded


def _save_state(root: Path, state: dict[str, Any]) -> None:
    staging = _staging(root)
    staging.mkdir(parents=True, exist_ok=True)
    (staging / STATE_NAME).write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")


def _require_clean(root: Path) -> None:
    # Untracked files count: a recording can depend on a new file that was never committed.
    dirty = _git("status", "--porcelain", cwd=root)
    if dirty:
        raise EvidenceError(
            "commit your changes first: each scenario records the commit it was recorded against, "
            f"so recordings must come from committed code. Uncommitted:\n{dirty}"
        )


def gh_version_ok(output: str) -> bool:
    match = re.search(r"gh version (\d+)\.(\d+)\.(\d+)", output)
    return match is not None and tuple(int(part) for part in match.groups()) >= MIN_GH_VERSION


def _require_gh_attach(root: Path) -> None:
    version = _run_gh("--version", cwd=root)
    if not gh_version_ok(version):
        found = version.splitlines()[0] if version else "an unknown version"
        raise EvidenceError(
            "publishing needs GitHub CLI 2.99 or newer, which can attach recordings to a PR "
            f"(found {found}). Upgrade it and publish again."
        )


# --- artifacts ---------------------------------------------------------------------------------


def classify(path: Path) -> str | None:
    return _SUFFIX_KINDS.get(path.suffix.lower())


def _check_artifact(path: Path) -> str:
    if not path.is_file():
        raise EvidenceError(f"{path} is not a file")
    kind = classify(path)
    if kind is None:
        raise EvidenceError(
            f"{path.name} is not an accepted evidence type: use a video (.mp4/.mov/.webm/.gif), a screenshot "
            "(.png/.jpg), or a text transcript (.txt/.md/.json/.jsonl/.log)"
        )
    size = path.stat().st_size
    if size > MAX_BYTES[kind]:
        raise EvidenceError(f"{path.name} is {size} bytes; the limit for {kind} is {MAX_BYTES[kind]} bytes")
    return kind


def is_full_range(ffmpeg: str, path: Path) -> bool:
    probe = subprocess.run([ffmpeg, "-hide_banner", "-i", str(path)], capture_output=True, text=True, check=False)
    return FULL_RANGE_RE.search(probe.stderr) is not None


def _to_limited_range(ffmpeg: str, source: Path, target: Path) -> None:
    """Re-encode a full-range video as limited-range H.264, which every browser plays as recorded."""
    result = subprocess.run(
        [
            ffmpeg, "-loglevel", "error", "-y", "-i", str(source),
            # x264 needs even dimensions; the scaler maps 0-255 to 16-235 and tags the output to match.
            "-vf", "scale=w=trunc(iw/2)*2:h=trunc(ih/2)*2:in_range=pc:out_range=tv"
            ":flags=accurate_rnd+full_chroma_int,format=yuv420p",
            "-color_range", "tv", "-c:v", "libx264", "-crf", "18", "-c:a", "aac", "-movflags", "+faststart",
            str(target),
        ],
        capture_output=True,
        text=True,
        check=False,
    )  # fmt: skip
    if result.returncode != 0:
        raise EvidenceError(f"could not re-encode {source.name}: {result.stderr.strip()[:300]}")


# --- PR body format ----------------------------------------------------------------------------


def _lines(text: str) -> list[tuple[int, str, bool]]:
    """Each line's offset, text, and whether it sits in a fenced block (inlined transcripts)."""
    lines: list[tuple[int, str, bool]] = []
    open_fence: str | None = None
    offset = 0
    for raw in text.splitlines(keepends=True):
        line = raw.rstrip("\r\n")
        match = FENCE_RE.match(line)
        if open_fence is None and match:
            open_fence = match.group("fence")
            lines.append((offset, line, True))
        elif open_fence is not None:
            fence = match.group("fence") if match else ""
            if match and fence[0] == open_fence[0] and len(fence) >= len(open_fence) and not match.group("info").strip():
                open_fence = None
            lines.append((offset, line, True))
        else:
            lines.append((offset, line, False))
        offset += len(raw)
    return lines


def section_bounds(body: str) -> tuple[int, int] | None:
    """Character range of the ## Product testing section, heading included, up to the next ## heading."""
    start: int | None = None
    for offset, text, fenced in _lines(body):
        if fenced:
            continue
        if start is None and SECTION_TITLE_RE.match(text):
            start = offset
        elif start is not None and text.startswith("## "):
            return start, offset
    return (start, len(body)) if start is not None else None


def _cells(line: str) -> list[str]:
    parts = CELL_SPLIT_RE.split(line.strip())
    return parts[1:-1] if len(parts) >= 2 else parts


def parse_table(section: str) -> dict[str, dict[str, str]]:
    """The scenario table's rows keyed by scenario ID, with lower-cased column names."""
    lines = [text.strip() for _, text, fenced in _lines(section) if not fenced and text.strip().startswith("|")]
    if len(lines) < 3:
        return {}
    header = [cell.strip().lower() for cell in _cells(lines[0])]
    rows: dict[str, dict[str, str]] = {}
    for line in lines[2:]:
        cells = dict(zip(header, (cell.strip() for cell in _cells(line))))
        if cells.get("id"):
            rows[cells["id"]] = cells
    return rows


def parse_meta(section: str) -> dict[str, str]:
    """Scenario ID to the commit it was recorded at, from the section's hidden metadata comment."""
    match = META_RE.search(section)
    if not match:
        return {}
    try:
        data = json.loads(match.group("json"))
    except ValueError:
        return {}
    scenarios = data.get("scenarios") if isinstance(data, dict) else None
    if not isinstance(scenarios, dict):
        return {}
    return {sid: entry["commit"] for sid, entry in scenarios.items() if isinstance(entry, dict) and "commit" in entry}


def table_cell(value: str) -> str:
    return " ".join(value.split()).replace("|", "\\|")


def _fence(text: str) -> str:
    longest = max((len(run) for run in re.findall(r"`+", text)), default=0)
    return "`" * max(3, longest + 1)


def build_section(staging: Path, state: dict[str, Any], old_body: str) -> tuple[str, list[str]]:
    """Render the Product testing section with local recording paths, and list the files to attach.

    Steps and Expected carry over from the current body. Observed carries over only for a scenario
    recorded at the same commit as before: a new recording needs a new description.
    """
    bounds = section_bounds(old_body)
    old_section = old_body[bounds[0] : bounds[1]] if bounds else ""
    old_rows = parse_table(old_section)
    old_commits = parse_meta(old_section)

    meta: dict[str, Any] = {}
    attachments: list[str] = []
    rows: list[str] = []
    subsections: list[str] = []
    for sid, entry in state["scenarios"].items():
        commit = entry.get("commit")
        if not isinstance(commit, str):
            raise EvidenceError(f"scenario {sid} has no recorded commit; add its recordings again")
        counts = dict.fromkeys(MAX_BYTES, 0)
        parts: list[str] = []
        for name in entry["files"]:
            path = staging / sid / name
            kind = _check_artifact(path)
            counts[kind] += 1
            relative = f"{sid}/{name}"
            if kind == "videos":
                # A video renders as a player only when its reference is alone in its paragraph.
                parts.append(f"![]({relative})")
                attachments.append(relative)
            elif kind == "screenshots":
                parts.append(f"![{sid} screenshot {name}]({relative})")
                attachments.append(relative)
            else:
                text = path.read_text(encoding="utf-8", errors="replace").rstrip("\n")
                fence = _fence(text)
                parts.append(
                    f"<details><summary>{sid} transcript: {name}</summary>\n\n{fence}text\n{text}\n{fence}\n\n</details>"
                )
        if not parts:
            raise EvidenceError(f"scenario {sid} has no recordings")
        meta[sid] = {"commit": commit, **{kind: count for kind, count in counts.items() if count}}

        old_cells = old_rows.get(sid, {})
        same_recording = old_commits.get(sid) == commit

        def keep(column: str, *, allowed: bool = True, cells: dict[str, str] = old_cells) -> str:
            value = cells.get(column, "")
            return value if allowed and value and not PLACEHOLDER_RE.match(value) else PLACEHOLDER

        title = table_cell(entry["title"])
        rows.append(f"| {sid} | {title} | {keep('steps')} | {keep('expected')} | {keep('observed', allowed=same_recording)} |")
        subsections.append(f"### {sid}: {entry['title']}\n\n" + "\n\n".join(parts))
    if not meta:
        raise EvidenceError("no evidence staged; add a recording with `pr-evidence add` first")

    header = "| " + " | ".join(TABLE_COLUMNS) + " |"
    divider = "| " + " | ".join("-" * len(column) for column in TABLE_COLUMNS) + " |"
    comment = "<!-- product_testing: " + json.dumps({"version": 1, "scenarios": meta}) + " -->"
    section = "\n\n".join(["## Product testing", "\n".join([header, divider, *rows]), *subsections, comment])
    return section + "\n\n", attachments


def replace_section(body: str, section: str) -> str:
    """Put the section where the old one was, else at the end."""
    bounds = section_bounds(body)
    if bounds:
        return body[: bounds[0]] + section + body[bounds[1] :]
    return body.rstrip("\n") + "\n\n" + section


# --- commands ----------------------------------------------------------------------------------


def cmd_add(args: argparse.Namespace) -> int:
    root = _repo_root()
    if not SCENARIO_ID_RE.fullmatch(args.scenario):
        raise EvidenceError("scenario IDs are short identifiers such as S1 or S2-empty-state")
    _require_clean(root)
    state = _load_state(root)
    scenarios: dict[str, Any] = state["scenarios"]
    entry = scenarios.get(args.scenario)
    title = " ".join((args.title or (entry or {}).get("title") or "").split())
    if not title:
        raise EvidenceError(f"scenario {args.scenario} is new; give it a --title")

    files = [Path(file).resolve() for file in args.files]
    kinds = {file: _check_artifact(file) for file in files}
    ffmpeg = _ffmpeg() if "videos" in kinds.values() else None
    head = _git("rev-parse", "HEAD", cwd=root)
    target = _staging(root) / args.scenario
    if entry and entry.get("commit") != head:
        # Recordings from an older commit would be published as if they were made at HEAD.
        shutil.rmtree(target, ignore_errors=True)
        entry = None
        print(f"{args.scenario} was recorded at an earlier commit; its old recordings were dropped.")
    target.mkdir(parents=True, exist_ok=True)
    names: list[str] = list((entry or {}).get("files", []))
    for file in files:
        # Markdown paths cannot hold spaces or brackets, and gh rewrites each reference by its path.
        name = SAFE_NAME_RE.sub("_", file.name)
        mp4 = Path(name).with_suffix(".mp4").name
        # A video is staged under its own name or, re-encoded, as .mp4; a re-added one replaces either.
        variants = {name, mp4} if kinds[file] == "videos" else {name}
        if kinds[file] == "videos" and ffmpeg is None:
            print(
                f"No ffmpeg found, so {file.name} is staged as recorded; a full-range WebM may play washed out. "
                "Install uv (the wrapper then fetches ffmpeg) or ffmpeg to fix that.",
                file=sys.stderr,
            )
            shutil.copy2(file, target / name)
        elif kinds[file] == "videos" and ffmpeg and is_full_range(ffmpeg, file):
            name = mp4
            _to_limited_range(ffmpeg, file, target / name)
            print(f"Re-encoded {file.name} to limited range, so browsers play it in its true colours.")
        else:
            shutil.copy2(file, target / name)
        for earlier in variants - {name}:
            (target / earlier).unlink(missing_ok=True)
        position = next((index for index, staged in enumerate(names) if staged in variants), len(names))
        names = [staged for staged in names if staged not in variants]
        names.insert(position, name)
        print(f"Staged {args.scenario}/{name} ({kinds[file]}) at {head[:12]}")
    scenarios[args.scenario] = {"title": title, "files": names, "commit": head}
    if args.pr is not None:
        state["pr"] = args.pr
    _save_state(root, state)
    return 0


def cmd_reset(args: argparse.Namespace) -> int:
    root = _repo_root()
    staging = _staging(root)
    if not args.scenarios:
        shutil.rmtree(staging, ignore_errors=True)
        print("Cleared all staged evidence.")
        return 0
    invalid = [scenario for scenario in args.scenarios if not SCENARIO_ID_RE.fullmatch(scenario)]
    if invalid:
        # A scenario ID becomes a path below; anything else could point outside the staging directory.
        raise EvidenceError(f"not scenario IDs: {', '.join(invalid)}")
    state = _load_state(root)
    for scenario in args.scenarios:
        state["scenarios"].pop(scenario, None)
        shutil.rmtree(staging / scenario, ignore_errors=True)
        print(f"Cleared {scenario}.")
    _save_state(root, state)
    return 0


def cmd_status(_: argparse.Namespace) -> int:
    root = _repo_root()
    state = _load_state(root)
    if not state["scenarios"]:
        print("No evidence staged. Add a recording with `pr-evidence add <scenario> <file> --title ...`.")
        return 0
    for scenario, entry in state["scenarios"].items():
        print(f"{scenario}: {entry['title']} (recorded at {str(entry.get('commit', '?'))[:12]})")
        for name in entry["files"]:
            print(f"  {name} ({classify(Path(name))})")
    return 0


def _resolve_pr(root: Path, state: dict[str, Any], requested: int | None) -> int:
    if requested is not None:
        return requested
    if isinstance(state.get("pr"), int):
        return int(state["pr"])
    try:
        number = _run_gh("pr", "view", "--json", "number", "--jq", ".number", cwd=root).strip()
    except EvidenceError as exc:
        raise EvidenceError("could not find this branch's PR; open it first or pass --pr") from exc
    if not number.isdigit():
        raise EvidenceError("could not find this branch's PR; open it first or pass --pr")
    return int(number)


def cmd_publish(args: argparse.Namespace) -> int:
    root = _repo_root()
    state = _load_state(root)
    staging = _staging(root)
    pr = _resolve_pr(root, state, args.pr)
    if not args.dry_run:
        _require_gh_attach(root)
    old_body = _run_gh("pr", "view", str(pr), "--json", "body", "--jq", ".body", cwd=root)
    section, attachments = build_section(staging, state, old_body)
    new_body = replace_section(old_body, section)
    (staging / BODY_NAME).write_text(new_body, encoding="utf-8")
    if args.dry_run:
        print(new_body)
        print(f"Dry run: would attach {len(attachments)} recording(s) to #{pr}.", file=sys.stderr)
        return 0

    attach_args = [argument for path in attachments for argument in ("--attach", path)]
    # Run from the staging directory: gh rewrites each `](S1/file)` reference to the uploaded URL.
    _run_gh("pr", "edit", str(pr), "--body-file", BODY_NAME, *attach_args, cwd=staging)
    print(f"Published {len(attachments)} recording(s) to #{pr}.")
    print(
        f"Now edit the PR body and replace each {PLACEHOLDER} in the Product testing table: Steps with what "
        "was done, Expected with the planned result, and Observed with what the recording shows."
    )
    if not _git("branch", "--remotes", "--contains", "HEAD", cwd=root):
        print("Push your branch too: the tested code should be on the PR branch.", file=sys.stderr)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="pr-evidence", description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    add = commands.add_parser("add", help="stage recordings for a scenario, recorded at HEAD")
    add.add_argument("scenario", help="scenario ID, such as S1")
    add.add_argument("files", nargs="+", help="recordings: video, screenshot, or text transcript")
    add.add_argument("--title", help="what the scenario exercises; required the first time")
    add.add_argument("--pr", type=int, help="PR number, when it cannot be found from the branch")
    add.set_defaults(handler=cmd_add)

    reset = commands.add_parser("reset", help="clear staged evidence")
    reset.add_argument("scenarios", nargs="*", help="scenarios to clear; all when omitted")
    reset.set_defaults(handler=cmd_reset)

    status = commands.add_parser("status", help="list staged evidence")
    status.set_defaults(handler=cmd_status)

    publish = commands.add_parser("publish", help="write the Product testing section and attach the recordings")
    publish.add_argument("--pr", type=int, help="PR number, when it cannot be found from the branch")
    publish.add_argument("--dry-run", action="store_true", help="print the new PR body without changing the PR")
    publish.set_defaults(handler=cmd_publish)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        result: int = args.handler(args)
        return result
    except EvidenceError as exc:
        print(f"pr-evidence: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
