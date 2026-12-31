#!/usr/bin/env python3
"""The one download of the Preview builds and the comment on their PR, for
preview.yml (hunterdurbin/godzilla-sim-issue-tracker#482).

Usage: preview_release.py publish <apk>   put the build up, comment on the PR
       preview_release.py remove          take the PR's build down

The release tagged `preview` holds the newest build of any PR, as
`godzilla_tcg_sim_preview_pr<PR>_<build>.apk`. Both commands ask GitHub how
things stand and do nothing when that has passed them by:
  publish  the PR is closed, lost its label or has a newer commit; or the
           release already holds a newer build, which the comment then says.
  remove   the PR is open and has its label (again); a download of another PR
           stays.
publish uploads before it deletes the older downloads, and a second run of
either command ends in the same place, so a run that broke off can be repeated.

It never makes the release: SideStore's source (update-sidestore-source.yml)
reads the first release GitHub lists, by the date of the tagged commit, so it
is made once, by hand, on the repo's first commit
(docs/agents/releasing.md § Preview builds).

Environment: GH_TOKEN for `gh`; GITHUB_REPOSITORY; PR_NUMBER; for publish also
BUILD_NUMBER, HEAD_SHA (the PR's commit it was built from) and VERSION.
Exit status: 0 = done, or nothing to do; 1 = failed.
Self-test: scripts/tools/check_preview_build.py.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

# Not `v...`: that would start release.yml, and the in-game updater reads it.
TAG = "preview"
LABEL = "preview"
MARKER = "<!-- preview-build -->"
ASSET_RE = re.compile(r"godzilla_tcg_sim_preview_pr(\d+)_(\d+)\.apk")


class Failed(Exception):
    """GitHub refused, or the environment is wrong."""


def gh(*args: str) -> str:
    proc = subprocess.run(["gh", *args], capture_output=True, text=True)
    if proc.returncode != 0:
        raise Failed(f"gh {' '.join(args[:4])}: {proc.stderr.strip()}")
    return proc.stdout


def env(name: str, form: str) -> str:
    """The export job's outputs and the event's fields, checked before use."""
    value = os.environ.get(name, "")
    if not re.fullmatch(form, value):
        raise Failed(f"{name} is not what it should be: {value!r}")
    return value


class Preview:
    def __init__(self) -> None:
        self.repo = env("GITHUB_REPOSITORY", r"[\w.-]+/[\w.-]+")
        self.pr = int(env("PR_NUMBER", r"[1-9]\d*"))
        pull = json.loads(gh("api", f"repos/{self.repo}/pulls/{self.pr}"))
        self.wanted = pull["state"] == "open" and LABEL in [label["name"] for label in pull["labels"]]
        self.head = pull["head"]["sha"]

    def assets(self) -> list[dict]:
        """The release's files, each with its `pr` and `build` (0 for a file of another kind)."""
        try:
            release = json.loads(gh("api", f"repos/{self.repo}/releases/tags/{TAG}"))
        except Failed as error:
            if "HTTP 404" in str(error):
                raise Failed(f"there is no release tagged `{TAG}`: make it once, "
                             "docs/agents/releasing.md § Preview builds") from error
            raise
        out = []
        for asset in release["assets"]:
            match = ASSET_RE.fullmatch(asset["name"])
            pr, build = map(int, match.groups()) if match else (0, 0)
            out.append({"id": asset["id"], "name": asset["name"], "pr": pr, "build": build})
        return out

    def delete(self, asset: dict) -> None:
        gh("api", "-X", "DELETE", f"repos/{self.repo}/releases/assets/{asset['id']}")
        print(f"removed {asset['name']}")

    def comment(self, text: str, create: bool = True) -> None:
        """The PR's one comment, made or updated. Only a bot's comment is
        ours: anyone may quote the marker."""
        path = f"repos/{self.repo}/issues/{self.pr}/comments"
        pages = json.loads(gh("api", "--paginate", "--slurp", path))
        ours = [c for page in pages for c in page
                if c["body"].startswith(MARKER) and c["user"]["type"] == "Bot"]
        body = f"body={MARKER}\n{text}"
        if ours:
            gh("api", "-X", "PATCH", f"repos/{self.repo}/issues/comments/{ours[0]['id']}", "-f", body)
        elif create:
            gh("api", "-X", "POST", path, "-f", body)

    def publish(self, apk: str) -> None:
        build = int(env("BUILD_NUMBER", r"[1-9]\d*"))
        sha = env("HEAD_SHA", r"[0-9a-f]{40}")
        version = env("VERSION", rf"\d+\.\d+\.\d+-preview\.{self.pr}\.{build}")
        if not self.wanted or self.head != sha:
            print(f"PR {self.pr} is closed, lost its label or has a newer commit: not published")
            return
        older = self.assets()
        newer = [a for a in older if a["build"] > build]
        if newer:
            self.comment(f"**Preview build** `{version}` of {sha} was not put up: a newer one, of "
                         f"#{newer[0]['pr']}, was there first. For this one, remove the `{LABEL}` label and add it again.")
            print(f"{newer[0]['name']} is newer: not published")
            return
        name = f"godzilla_tcg_sim_preview_pr{self.pr}_{build}.apk"
        with tempfile.TemporaryDirectory() as folder:
            gh("release", "upload", TAG, shutil.copy(apk, os.path.join(folder, name)), "--clobber", "--repo", self.repo)
        print(f"published {name}")
        for asset in older:
            if asset["name"] != name:
                self.delete(asset)
        self.comment(
            f"**Preview build** `{version}`: [download the .apk]"
            f"(https://github.com/{self.repo}/releases/download/{TAG}/{name}) (Android)\n\n"
            f"Built from {sha}, merged with the branch this PR goes into. It installs as \"Godzilla Sim Preview\", "
            "beside the other versions of the game and over an older preview. The link works until the next preview, "
            "of this PR or another, takes its place.")

    def remove(self) -> None:
        if self.wanted:
            print(f"PR {self.pr} is open and has its label: nothing removed")
            return
        for asset in self.assets():
            if asset["pr"] == self.pr:
                self.delete(asset)
        self.comment(f"The **Preview build** of this PR is no longer up. For a new one, add the `{LABEL}` label "
                     "while the PR is open.", create=False)


def main() -> int:
    try:
        if len(sys.argv) == 3 and sys.argv[1] == "publish":
            Preview().publish(sys.argv[2])
        elif sys.argv[1:] == ["remove"]:
            Preview().remove()
        else:
            raise Failed("usage: preview_release.py publish <apk> | remove")
    except Failed as error:
        prefix = "::error title=Preview build::" if os.environ.get("GITHUB_ACTIONS") == "true" else "preview_release: "
        print(prefix + str(error).replace("\n", " "))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
