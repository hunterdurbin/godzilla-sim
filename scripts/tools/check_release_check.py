#!/usr/bin/env python3
"""Self-test of release_check.py's verdicts, on made-up tickets, versions and
CI runs (no network).

Usage: python3 scripts/tools/check_release_check.py
"""
import sys
from pathlib import Path

import release_check as rc

ROOT = Path(__file__).resolve().parents[2]


def ticket(number: int, body: str = "", *labels: str) -> dict:
    return {"number": number, "title": f"t{number}", "body": body, "labels": [{"name": n} for n in labels]}


ANY = ticket(1, "x\n\nRelease: critical for any build, it hangs.\n", "critical:unstable")
STABLE = ticket(2, "Release: critical for stable, wrong result.", "critical:stable", "ready-for-agent")
NOT = ticket(3, "Text\r\nRelease: not critical, test only.\r\n")
TRACK = ticket(4, "", "track")
PARKED = ticket(5, "Release: not critical, code tidy-up only.", "needs-triage")
LABEL_ONLY = ticket(6, "", "critical:stable")

PROJECT = 'config/name="x"\nconfig/version="0.2.0-unstable.1"\n'
PRESETS = 'application/short_version="0.2.0-unstable.1"\nversion/name="0.2.0-unstable.1"\nversion/code=4\n'
RELEASE = PROJECT.replace("unstable.1", "release"), PRESETS.replace("unstable.1", "release")

GREEN = [{"conclusion": "success", "url": ""}]


CASES = [
    ("only its own tickets hold back unstable",
     rc.ticket_problems("unstable", [STABLE, NOT, ANY, TRACK, PARKED]), ["critical: #1 t1"]),
    ("both levels hold back stable",
     rc.ticket_problems("stable", [LABEL_ONLY, STABLE, NOT, ANY]),
     ["critical: #1 t1", "critical: #2 t2", "critical: #6 t6"]),
    ("judged and not critical holds back nothing", rc.ticket_problems("stable", [NOT, TRACK, PARKED]), []),
    ("a ticket nobody judged holds back both",
     [rc.ticket_problems(k, [ticket(7, "Release notes are missing", "ready-for-agent")]) for k in rc.KINDS],
     [["not judged: #7 t7"]] * 2),
    ("no body", rc.unjudged({**ticket(8), "body": None}), "not judged"),
    ("line without its label", rc.unjudged(ticket(9, "Release: critical for stable, x.")),
     "its Release: line and its labels disagree (no label)"),
    ("label against its line", rc.unjudged(ticket(10, "Release: not critical, x.", "critical:stable")),
     "its Release: line and its labels disagree (critical:stable)"),
    ("another wording", rc.unjudged(ticket(11, "Release: maybe")), "its Release: line is not one of the three forms"),
    ("both labels", rc.unjudged(ticket(12, "", "critical:stable", "critical:unstable")), "has both critical labels"),
    ("CI passed", rc.ci_problem([{"status": "completed", "conclusion": "success"}]), ""),
    ("CI cancelled", rc.ci_problem([{"status": "completed", "conclusion": "cancelled"}]),
     "the Tests run of main's last commit: cancelled"),
    ("CI running", bool(rc.ci_problem([{"status": "queued", "conclusion": ""}])), True),
    ("no CI", bool(rc.ci_problem([])), True),
    ("new version", rc.version_problems("unstable", PROJECT, PRESETS, {"v0.1.0-release"}), []),
    ("new stable version", rc.version_problems("stable", *RELEASE, {"v0.2.0-unstable.1"}), []),
    ("released version", rc.version_problems("unstable", PROJECT, PRESETS, {"v0.2.0-unstable.1"}),
     ["version 0.2.0-unstable.1 is already released: raise it"]),
    ("version of the other kind",
     [rc.version_problems("stable", PROJECT, PRESETS, set()), rc.version_problems("unstable", *RELEASE, set())],
     [["version 0.2.0-unstable.1 is not a version for stable"], ["version 0.2.0-release is not a version for unstable"]]),
    ("hotfix version", rc.version_problems("stable", *(t.replace("release", "release-hotfix.1") for t in RELEASE), set()), []),
    ("versions the updater can't read",
     [len(rc.version_problems(k, PROJECT.replace("0.2.0-unstable.1", v), "", set()))
      for v in ("0.2.0", "0.2.0-release.hotfix.1", "0.2.0-unstable", "0.2-release") for k in rc.KINDS], [1] * 8),
    ("the last Release: line counts",
     [rc.unjudged(ticket(13, "Release: critical for stable, old.\nRelease: not critical, x.", *labels))
      for labels in ([], ["critical:stable"])],
     ["", "its Release: line and its labels disagree (critical:stable)"]),
    ("older than the last release of its kind",
     rc.version_problems("unstable", PROJECT, PRESETS, {"v0.2.0-unstable.9", "v0.2.0-unstable.10", "v0.3.0-release", "v-x"}),
     ["version 0.2.0-unstable.1 is not newer than 0.2.0-unstable.10: nobody would be offered it"]),
    ("newer hotfix", rc.version_problems("stable", *(t.replace("release", "release-hotfix.2") for t in RELEASE),
                                         {"v0.2.0-release", "v0.2.0-release-hotfix.1", "v0.2.1-unstable.3"}), []),
    ("a release after its hotfix is not newer",
     len(rc.version_problems("stable", *RELEASE, {"v0.2.0-release-hotfix.1"})), 1),
    ("every path left out of the online code exists", [p for p in rc.NOT_ONLINE if not any(ROOT.glob(p))], []),
    ("versions differ", rc.version_problems("unstable", PROJECT, PRESETS + 'version/name="0.1.9"\n', set()),
     ["version 0.2.0-unstable.1 in project.godot, 0.1.9 in export_presets.cfg"]),
    ("unstable build of a series that is out as stable",
     [len(rc.version_problems("unstable", PROJECT, PRESETS, [tag])) for tag in ("v0.2.0-release", "v0.1.9-release-hotfix.4")],
     [1, 0]),
    ("published releases, newest first",
     rc.published([{"tagName": t, "isDraft": d, "publishedAt": at} for t, d, at in (
         ("v0.1.11-release", False, "2026-03-01"), ("v0.1.12-unstable.16", False, "2026-10-17"),
         ("v0.1.13-release", True, "2026-12-01"), ("v0.1.10-unstable.9.testing", False, "2026-12-02"),
         ("sim-nightly", False, "2026-12-03"), ("preview", False, "2026-12-04"))]), ["v0.1.12-unstable.16", "v0.1.11-release"]),
    ("two machines: stable always", len(rc.steps_by_hand("stable", "v1", False, [], GREEN)), 2),
    ("two machines: unstable when online code changed",
     [len(rc.steps_by_hand("unstable", "v1", changed, [], GREEN)) for changed in (False, True)], [1, 2]),
    ("a red nightly is listed",
     ["Nightly" in rc.steps_by_hand("unstable", "v1", False, [], runs)[0]
      for runs in (GREEN, [{"conclusion": "failure", "url": "u"}], [])], [False, True, True]),
    ("the deck pick of the lobbies is online code", any("deck_builder" in p for p in rc.NOT_ONLINE), False),
    ("player reports are listed", "#5, #6" in rc.steps_by_hand("unstable", "v1", False, [{"number": 5}, {"number": 6}], GREEN)[0],
     True),
]


def main() -> int:
    bad = [(what, got, want) for what, got, want in CASES if got != want]
    for what, got, want in bad:
        print(f"check_release_check: {what}: got {got!r}, want {want!r}")
    if not bad:
        print(f"release_check self-test: OK ({len(CASES)} cases)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
