#!/usr/bin/env python3
"""Pick the next ticket from a track on the issue tracker.

A track is a parent issue labelled `track` in
hunterdurbin/godzilla-sim-issue-tracker; its sub-issues are the queue, worked
in sub-issue order (drag them on the parent to reorder). The next ticket is
the first open sub-issue that is labelled `ready-for-agent`, has no open
blocker (native issue dependencies only: a `Blocked by:` body line is not
read) and no assignee.
See docs/agents/issue-tracker.md § Tracks.

Usage:
  python3 scripts/tools/next_ticket.py                 list the open tracks
  python3 scripts/tools/next_ticket.py <track>         the track's next ticket
  python3 scripts/tools/next_ticket.py <track> --claim ...and assign it to you
  <track>  the parent's issue number, or a case-insensitive piece of its title
           ("bot", "tutorial")

Exit status: 0 = a ticket (or the track list) printed; 1 = the track has no
ticket ready for an agent (each open ticket is printed with why it waits);
2 = usage error or unknown track. Needs `gh` signed in.
"""
from __future__ import annotations

import json
import subprocess
import sys

REPO = "hunterdurbin/godzilla-sim-issue-tracker"
READY = "ready-for-agent"
TRACKS_URL = f"https://github.com/{REPO}/issues?q=is%3Aissue+is%3Aopen+label%3Atrack"


def gh_json(args: list[str]) -> list | dict:
    """Run `gh` and parse its JSON output; exit 2 when gh fails."""
    proc = subprocess.run(["gh", *args], capture_output=True, text=True)
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr)
        sys.exit(2)
    return json.loads(proc.stdout)


def open_tracks() -> list[dict]:
    """Open issues labelled `track`, oldest first."""
    tracks = gh_json(["issue", "list", "--repo", REPO, "--label", "track",
                      "--state", "open", "--limit", "1000", "--json", "number,title"])
    return sorted(tracks, key=lambda t: t["number"])


def open_children(parent: int) -> list[dict]:
    """The parent's open sub-issues, in the order set on the parent."""
    pages = gh_json(["api", "--paginate", "--slurp",
                     f"repos/{REPO}/issues/{parent}/sub_issues?per_page=100"])
    return [c for page in pages for c in page if c["state"] == "open"]


def wait_reason(child: dict) -> str:
    """Why an agent can't take this ticket yet; empty when it can."""
    labels = [label["name"] for label in child["labels"]]
    if child["assignees"]:
        return "claimed by " + ", ".join(a["login"] for a in child["assignees"])
    blockers = (child.get("issue_dependencies_summary") or {}).get("blocked_by", 0)
    if blockers:
        return f"{blockers} open blocker(s)"
    if READY not in labels:
        triage = [n for n in labels if n.startswith(("needs-", "ready-for-")) or n == "wontfix"]
        return "not " + READY + (f" ({', '.join(triage)})" if triage else " (untriaged)")
    return ""


def resolve_track(arg: str, tracks: list[dict]) -> dict:
    """Match a track by number or title piece; exit 2 when none or several match."""
    if arg.lstrip("#").isdigit():
        hits = [t for t in tracks if t["number"] == int(arg.lstrip("#"))]
    else:
        hits = [t for t in tracks if arg.lower() in t["title"].lower()]
    if len(hits) != 1:
        what = "No open track" if not hits else "Several tracks"
        sys.stderr.write(f"{what} match '{arg}'. Open tracks:\n")
        for t in tracks:
            sys.stderr.write(f"  #{t['number']}  {t['title']}\n")
        sys.exit(2)
    return hits[0]


def list_tracks(tracks: list[dict]) -> None:
    print(f"Open tracks ({TRACKS_URL}):")
    for t in tracks:
        children = open_children(t["number"])
        ready = next((c for c in children if not wait_reason(c)), None)
        nxt = f"next #{ready['number']} {ready['title']}" if ready else "nothing ready"
        print(f"  #{t['number']:<4} {t['title']}  [{len(children)} open] {nxt}")


def main() -> int:
    args = [a for a in sys.argv[1:] if a != "--claim"]
    claim = "--claim" in sys.argv[1:]
    if len(args) > 1 or any(a.startswith("-") for a in args) or (claim and not args):
        sys.stderr.write(__doc__)
        return 2
    tracks = open_tracks()
    if not args:
        list_tracks(tracks)
        return 0
    track = resolve_track(args[0], tracks)
    children = open_children(track["number"])
    for child in children:
        if not wait_reason(child):
            print(f"#{child['number']} {child['title']}")
            print(f"  {child['html_url']}")
            if claim:
                proc = subprocess.run(["gh", "issue", "edit", str(child["number"]), "--repo", REPO,
                                       "--add-assignee", "@me"], capture_output=True, text=True)
                if proc.returncode != 0:
                    sys.stderr.write("claim failed: " + proc.stderr)
                    return 2
                print("  claimed (assigned to you)")
            return 0
    print(f"Track #{track['number']} {track['title']}: no ticket ready for an agent.")
    for child in children:
        print(f"  #{child['number']} {child['title']}: {wait_reason(child)}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
