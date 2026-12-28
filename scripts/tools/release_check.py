#!/usr/bin/env python3
"""Is `main` ready for a release? Says so for each kind, with what is left.

The rules are docs/agents/releasing.md: a ticket labelled `critical:unstable`
holds back every build, one labelled `critical:stable` only a stable release.
For each kind this prints "ready" or "not ready" and what holds it back:
  - the open release-critical tickets;
  - the open tickets nobody has judged: neither label, and no `Release:` line
    (tracks are exempt), or a line that disagrees with the label;
  - the `Tests` run of origin/main's last commit, unless it passed;
  - a version the in-game updater would offer nobody (already released, not
    newer than the last release, in a form it can't read), that differs
    between project.godot and export_presets.cfg, or that belongs to the
    other kind.
Then the steps by hand, which it can't check itself, with the open reports
from the game's Report Bug button (they land in the code repo) and a last
Nightly Sim that is red.

Reads origin/main (fetched first), not the working tree. Changes nothing.

Usage:
  python3 scripts/tools/release_check.py             both kinds
  python3 scripts/tools/release_check.py unstable    only that kind
  python3 scripts/tools/release_check.py stable

Exit status: 0 = every kind asked about is ready but for the steps by hand;
1 = one is not; 2 = usage error, or `gh` / `git` failed. Needs `gh` signed in.
Self-test: check_release_check.py.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys

TRACKER = "hunterdurbin/godzilla-sim-issue-tracker"
CODE = "hunterdurbin/godzilla-sim"
KINDS = ("unstable", "stable")
LABELS = {"unstable": "critical:unstable", "stable": "critical:stable"}
# What a `Release:` line says, by its opening words (docs/agents/releasing.md).
LINES = {"critical for any build": "critical:unstable", "critical for stable": "critical:stable",
         "not critical": ""}
RELEASE_LINE_RE = re.compile(r"^Release:[ \t]*(.*?)[ \t]*\r?$", re.MULTILINE)
VERSION_RE = re.compile(r'^(?:config/version|application/short_version|application/version|version/name)="([^"]*)"',
                        re.MULTILINE)
# The only version forms UpdateChecker.parse_version (scripts/services/update_checker.gd)
# reads: a build with another one is never offered, nor offered an update.
FORMS = {"unstable": re.compile(r"\d+\.\d+\.\d+-unstable\.\d+"),
         "stable": re.compile(r"\d+\.\d+\.\d+-release(-hotfix\.\d+)?")}
# A build that changes online code needs the match on two machines. All game
# code counts but these: online play reaches into most of the rest (prompts,
# decks, the match state, the menus' rejoin), so a list of what it uses would
# miss some.
NOT_ONLINE = ("scripts/effects/*/**", "scripts/cards/sets/**", "scripts/bot/**", "scripts/tools/**",
              "scripts/tutorial/**", "scripts/audio/**", "scripts/localization/**",
              "scenes/tutorial/**", "scenes/replay/**")
ONLINE_PATHS = ("scripts", "scenes", *(f":(exclude,glob){path}" for path in NOT_ONLINE))


class ToolError(Exception):
    """`gh` or `git` failed."""


def run(*args: str) -> str:
    proc = subprocess.run(args, capture_output=True, text=True)
    if proc.returncode != 0:
        raise ToolError(f"{' '.join(args[:3])}: {proc.stderr.strip()}")
    return proc.stdout


def name(issue: dict) -> str:
    return f"#{issue['number']} {issue['title']}"


def labels(issue: dict) -> set[str]:
    return {label["name"] for label in issue["labels"]}


def unjudged(issue: dict) -> str:
    """Why this open ticket has no usable verdict; empty when it has one."""
    have = labels(issue)
    if "track" in have:
        return ""
    critical = have & set(LABELS.values())
    if len(critical) > 1:
        return "has both critical labels"
    # The last one is the ticket's own: a line above it may be a quote.
    lines = RELEASE_LINE_RE.findall(issue["body"] or "")
    if not lines:
        return "" if critical else "not judged"
    says = next((label for words, label in LINES.items() if lines[-1].lower().startswith(words)), None)
    if says is None:
        return "its Release: line is not one of the three forms"
    if {says} - {""} != critical:
        return f"its Release: line and its labels disagree ({', '.join(critical) or 'no label'})"
    return ""


def ticket_problems(kind: str, issues: list[dict]) -> list[str]:
    counts = {LABELS["unstable"]} if kind == "unstable" else set(LABELS.values())
    issues = sorted(issues, key=lambda i: i["number"])
    out = [f"critical: {name(i)}" for i in issues if labels(i) & counts]
    return out + [f"{unjudged(i)}: {name(i)}" for i in issues if unjudged(i)]


def ci_problem(runs: list[dict]) -> str:
    """From the `Tests` runs of main's last commit, newest first."""
    if not runs:
        return "no Tests run for main's last commit"
    if runs[0]["status"] != "completed":
        return "the Tests run of main's last commit has not finished"
    if runs[0]["conclusion"] != "success":
        return f"the Tests run of main's last commit: {runs[0]['conclusion']}"
    return ""


def order(version: str) -> list[int]:
    """Sorts versions of one kind as UpdateChecker._is_newer does."""
    return ([int(n) for n in re.findall(r"\d+", version)] + [0])[:4]


def newest(kind: str, released: list[str]) -> str:
    """The highest released version of a kind; empty when there is none."""
    return max((t[1:] for t in released if t[:1] == "v" and FORMS[kind].fullmatch(t[1:])), key=order, default="")


def version_problems(kind: str, project: str, presets: str, released: list[str]) -> list[str]:
    version = (VERSION_RE.findall(project) or [""])[0]
    if not version:
        return ["no config/version in project.godot"]
    out: list[str] = []
    others = sorted(set(VERSION_RE.findall(presets)) - {version})
    if others:
        out.append(f"version {version} in project.godot, {', '.join(others)} in export_presets.cfg")
    if f"v{version}" in released:
        out.append(f"version {version} is already released: raise it")
    elif not any(form.fullmatch(version) for form in FORMS.values()):
        out.append(f"version {version}: the in-game updater can't read it (docs/agents/releasing.md)")
    elif not FORMS[kind].fullmatch(version):
        out.append(f"version {version} is not a version for {kind}")
    else:
        last, stable = newest(kind, released), newest("stable", released)
        if last and order(version) <= order(last):
            out.append(f"version {version} is not newer than {last}: nobody would be offered it")
        elif kind == "unstable" and stable and order(version)[:3] <= order(stable)[:3]:
            out.append(f"version {version}: {stable} is already out, so its X.Y.Z must be higher")
    return out


def published(releases: list[dict]) -> list[str]:
    """The tags of the published releases in a form the updater reads, newest
    first. Not `git tag`: a tag can be local, or its release have failed."""
    done = [r for r in releases if not r["isDraft"] and any(f.fullmatch(r["tagName"][1:]) for f in FORMS.values())]
    return [r["tagName"] for r in sorted(done, key=lambda r: r["publishedAt"], reverse=True)]


def steps_by_hand(kind: str, last_tag: str, online_changed: bool, reports: list[dict], nightly: list[dict]) -> list[str]:
    match = "Play a short online match on two machines, with a reconnect and rejoining after an app restart"
    out: list[str] = []
    if kind == "stable":
        out.append(match)
    elif online_changed:
        out.append(f"{match} (online code changed since {last_tag or 'the start'})")
    if reports:
        out.append(f"Read the {len(reports)} open reports in {CODE}; a real problem gets a ticket: "
                   + ", ".join(f"#{r['number']}" for r in reports))
    if not nightly or nightly[0]["conclusion"] != "success":
        out.append(f"Read the last Nightly Sim, it did not pass ({nightly[0]['url'] if nightly else 'no run'}): "
                   "only results that changed as intended, no crash or stall?")
    out.append("The rest of the checklist: docs/agents/releasing.md")
    return out


def main() -> int:
    kinds = sys.argv[1:] or list(KINDS)
    if len(kinds) > 2 or any(k not in KINDS for k in kinds):
        sys.stderr.write(__doc__)
        return 2
    try:
        # Any folder will do: git reads ONLINE_PATHS from the current one.
        os.chdir(run("git", "rev-parse", "--show-toplevel").strip())
        run("git", "fetch", "--quiet", "--no-tags", "origin", "main")
        sha = run("git", "rev-parse", "origin/main").strip()
        project = run("git", "show", f"{sha}:project.godot")
        presets = run("git", "show", f"{sha}:export_presets.cfg")
        released = published(json.loads(run("gh", "release", "list", "--repo", CODE, "--limit", "1000",
                                            "--json", "tagName,isDraft,publishedAt")))
        last_tag = released[0] if released else ""
        if last_tag:
            # Into FETCH_HEAD only: a local tag of that name may be another commit.
            run("git", "fetch", "--quiet", "--no-tags", "origin", f"refs/tags/{last_tag}")
        online_changed = not last_tag or bool(
            run("git", "diff", "--name-only", "FETCH_HEAD", sha, "--", *ONLINE_PATHS).strip())
        issues = json.loads(run("gh", "issue", "list", "--repo", TRACKER, "--state", "open", "--limit", "1000",
                                "--json", "number,title,labels,body"))
        reports = json.loads(run("gh", "issue", "list", "--repo", CODE, "--state", "open", "--limit", "1000",
                                 "--json", "number"))
        nightly = json.loads(run("gh", "run", "list", "--repo", CODE, "--workflow", "Nightly Sim", "--branch", "main",
                                 "--status", "completed", "--limit", "1", "--json", "conclusion,url"))
        runs = json.loads(run("gh", "run", "list", "--repo", CODE, "--workflow", "Tests", "--branch", "main",
                              "--commit", sha, "--json", "status,conclusion"))
    except ToolError as error:
        sys.stderr.write(f"release_check: {error}\n")
        return 2
    print(f"origin/main {sha[:8]}, last release {last_tag or 'none'}")
    ready = True
    for kind in kinds:
        problems = ticket_problems(kind, issues) + version_problems(kind, project, presets, released)
        problems += [p for p in [ci_problem(runs)] if p]
        ready = ready and not problems
        print(f"\n{kind}: {'not ready' if problems else 'ready, but for the steps by hand'}")
        for problem in problems:
            print(f"  - {problem}")
        print("  By hand:")
        for step in steps_by_hand(kind, last_tag, online_changed, reports, nightly):
            print(f"  [ ] {step}")
    return 0 if ready else 1


if __name__ == "__main__":
    sys.exit(main())
