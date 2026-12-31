#!/usr/bin/env python3
"""Self-test of the Preview builds (hunterdurbin/godzilla-sim-issue-tracker#482):
.github/scripts/preview_stamp.sh, .github/scripts/preview_release.py and
preview.yml.

The stamp runs on copies of project.godot and export_presets.cfg. The release
script runs against a fake `gh` that keeps a PR, a release and comments in a
file. Of preview.yml it checks what keeps an unmerged change away from the
project's key and from a writing token. ~2 s; no network.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

import release_check
from check_android_signing import jobs_of

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
STAMP = os.path.join(REPO, ".github/scripts/preview_stamp.sh")
RELEASE = os.path.join(REPO, ".github/scripts/preview_release.py")
SHA, NEXT_SHA = "a" * 40, "b" * 40
FAILS = []

# Keeps its state in $FAKE_GH, a JSON file. "breaks": a call that starts with
# this fails.
FAKE_GH = r'''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ["FAKE_GH"]) as f:
    state = json.load(f)
state["calls"].append(" ".join(args[:4]))

def end(out="", error=""):
    with open(os.environ["FAKE_GH"], "w") as f:
        json.dump(state, f)
    print(out)
    sys.exit(error or 0)

if state.get("breaks") and " ".join(args).startswith(state["breaks"]):
    end(error="gh: broken (HTTP 502)")
if args[:3] == ["release", "upload", "preview"]:
    name = os.path.basename(args[3])
    assert "--clobber" in args and os.path.isfile(args[3])
    state["assets"] = [a for a in state["assets"] if a["name"] != name] + [{"id": 1 + max([99] + [a["id"] for a in state["assets"]]), "name": name}]
    end()
assert args[0] == "api", args
method = args[args.index("-X") + 1] if "-X" in args else "GET"
path = next(a for a in args[1:] if a.startswith("repos/o/r/"))[len("repos/o/r/"):]
body = args[args.index("-f") + 1].split("=", 1)[1] if "-f" in args else None
if (method, path) == ("GET", "pulls/7"):
    end(json.dumps(state["pull"]))
if (method, path) == ("GET", "releases/tags/preview"):
    if state["assets"] is None:
        end(error="gh: Not Found (HTTP 404)")
    end(json.dumps({"assets": state["assets"]}))
if (method, path) == ("GET", "issues/7/comments"):
    end(json.dumps([[c] for c in state["comments"]] or [[]]))
if (method, path) == ("POST", "issues/7/comments"):
    state["comments"].append({"id": 50, "body": body, "user": {"type": "Bot"}})
    end()
if method == "PATCH" and path.startswith("issues/comments/"):
    next(c for c in state["comments"] if c["id"] == int(path.split("/")[-1]))["body"] = body
    end()
if method == "DELETE" and path.startswith("releases/assets/"):
    state["assets"] = [a for a in state["assets"] if a["id"] != int(path.split("/")[-1])]
    end()
sys.exit("fake gh: unexpected call: %s" % args)
'''


def check(label, cond, detail=""):
    if not cond:
        FAILS.append("%s%s" % (label, ("\n" + str(detail)) if detail else ""))


def read(path):
    with open(os.path.join(REPO, path), encoding="utf-8") as f:
        return f.read()


def test_stamp(root):
    files = ("project.godot", "export_presets.cfg")
    before = {name: read(name) for name in files}

    def run(*args, **changed):
        for name in files:
            with open(os.path.join(root, name), "w", encoding="utf-8") as f:
                f.write(changed.get(name.split(".")[0], before[name]))
        p = subprocess.run(["bash", STAMP, *args], cwd=root, text=True, capture_output=True)
        after = {}
        for name in files:
            with open(os.path.join(root, name), encoding="utf-8") as f:
                after[name] = f.read()
        return p, after

    version = re.search(r'^config/version="(\d+\.\d+\.\d+)-', before["project.godot"], re.M).group(1) + "-preview.482.7"
    p, after = run("482", "7")
    check("stamp: prints the version alone", (p.returncode, p.stdout) == (0, version + "\n"), p)
    changed = {name: [(a, b) for a, b in zip(before[name].splitlines(), after[name].splitlines()) if a != b]
               for name in files}
    check("stamp: one line of project.godot changes",
          [b for _, b in changed["project.godot"]] == ['config/version="%s"' % version], changed)
    presets = after["export_presets.cfg"]
    check("stamp: the files keep their length", all(len(before[n].splitlines()) == len(after[n].splitlines()) for n in files))
    check("stamp: only the preview preset gets the version",
          presets.count(version) == 1 and presets.index('name="Android Preview"') < presets.index(version), changed)
    check("stamp: the updater and release_check read no release in it",
          not any(form.fullmatch(version) for form in release_check.FORMS.values()))

    # A PR may carry any code; the installed preview's must never be higher.
    low = before["export_presets.cfg"].replace("version/code=1\n", "version/code=9\n")
    p, after = run("482", "7", export_presets=low)
    options = after["export_presets.cfg"].split('name="Android Preview"')[1]
    check("stamp: every preview has the same version code", "\nversion/code=1\n" in options, p)
    check("stamp: the other presets keep theirs",
          after["export_presets.cfg"].count("version/code=9\n") == low.count("version/code=9\n") - 1)

    for label, args, changes in (
            ("no numbers", (), {}), ("not a number", ("482", "7;id"), {}), ("zero", ("0", "7"), {}),
            ("no preset", ("482", "7"), {"export_presets": before["export_presets.cfg"].replace("Android Preview", "Other")}),
            ("no version", ("482", "7"), {"project": "[application]\n"})):
        p, after = run(*args, **changes)
        check("stamp, %s: fails" % label, p.returncode == 1 and p.stdout == "" and p.stderr != "", p)
        check("stamp, %s: changes nothing" % label, "-preview." not in "".join(after.values()))


def test_release(root):
    fake = os.path.join(root, "bin")
    os.makedirs(fake)
    with open(os.path.join(fake, "gh"), "w") as f:
        f.write(FAKE_GH)
    os.chmod(os.path.join(fake, "gh"), 0o755)
    apk, state_file = os.path.join(root, "preview.apk"), os.path.join(root, "state.json")
    with open(apk, "w") as f:
        f.write("app")

    def asset(number, pr, build):
        return {"id": number, "name": "godzilla_tcg_sim_preview_pr%d_%d.apk" % (pr, build)}

    def pull(*labels, state="open", sha=SHA):
        return {"state": state, "labels": [{"name": n} for n in labels], "head": {"sha": sha}}

    def run(*args, state=None, env=None, **fields):
        if state is None:
            state = dict({"pull": pull("preview", "bug"), "assets": [], "comments": []}, **fields)
        state["calls"] = []
        with open(state_file, "w") as f:
            json.dump(state, f)
        p = subprocess.run([sys.executable, RELEASE, *args], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           env={**os.environ, "PATH": fake + os.pathsep + os.environ["PATH"], "FAKE_GH": state_file,
                                "GITHUB_ACTIONS": "", "GITHUB_REPOSITORY": "o/r", "PR_NUMBER": "7", "BUILD_NUMBER": "30",
                                "HEAD_SHA": SHA, "VERSION": "0.1.12-preview.7.30", **(env or {})})
        with open(state_file) as f:
            return p.returncode, p.stdout, json.load(f)

    def names(state):
        return [a["name"] for a in state["assets"]]

    ours = "godzilla_tcg_sim_preview_pr7_30.apk"
    others = [asset(1, 7, 28), asset(2, 9, 29), {"id": 3, "name": "stray.zip"}]
    quote = {"id": 40, "body": "<!-- preview-build -->\nquoted", "user": {"type": "User"}}

    rc, out, state = run("publish", apk, assets=others, comments=[quote])
    check("publish: the release holds this build alone", (rc, names(state)) == (0, [ours]), out)
    calls = state["calls"]
    order = ["upload" if c.startswith("release upload") else "delete" for c in calls if "upload" in c or "DELETE" in c]
    check("publish: uploads before it deletes", order == ["upload", "delete", "delete", "delete"], calls)
    comment = state["comments"][-1]["body"] if state["comments"] else ""
    check("publish: one new comment, a person's is left alone", len(state["comments"]) == 2 and state["comments"][0] == quote)
    check("publish: the comment links the build and names version and commit",
          all(part in comment for part in ("https://github.com/o/r/releases/download/preview/" + ours,
                                           "0.1.12-preview.7.30", SHA)), comment)

    again = {"BUILD_NUMBER": "31", "VERSION": "0.1.12-preview.7.31", "HEAD_SHA": NEXT_SHA}
    state["pull"] = pull("preview", sha=NEXT_SHA)
    rc, out, state = run("publish", apk, state=state, env=again)
    check("the next push: replaces the build", (rc, names(state)) == (0, ["godzilla_tcg_sim_preview_pr7_31.apk"]), out)
    check("the next push: updates the comment", len(state["comments"]) == 2 and NEXT_SHA in state["comments"][-1]["body"])
    rc, out, state = run("publish", apk, state=state, env=again)
    check("the same run repeated: ends the same", (rc, len(state["assets"]), len(state["comments"])) == (0, 1, 2), out)

    for label, now in (("closed", pull("preview", state="closed")), ("without the label", pull("bug")),
                       ("with a newer commit", pull("preview", sha=NEXT_SHA))):
        rc, out, state = run("publish", apk, pull=now, assets=others)
        check("publish, PR %s: changes nothing" % label, (rc, state["assets"], state["comments"]) == (0, others, []), out)
    rc, out, state = run("publish", apk, assets=[asset(1, 9, 31)])
    check("publish, a newer build is up: it stays", (rc, state["assets"]) == (0, [asset(1, 9, 31)]), out)
    check("publish, a newer build is up: the comment says whose",
          [("#9" in c["body"], "releases/download" in c["body"]) for c in state["comments"]] == [(True, False)])

    rc, out, state = run("publish", apk, assets=others, breaks="release upload")
    check("publish, the upload fails: the old build stays, no comment",
          (rc, state["assets"], state["comments"]) == (1, others, []), out)
    rc, out, state = run("publish", apk, assets=others, breaks="api -X DELETE")
    state["breaks"] = ""
    rc_again, out, state = run("publish", apk, state=state)
    check("publish, broken off before the deletes: a second run finishes", (rc, rc_again, names(state)) == (1, 0, [ours]), out)
    rc, out, state = run("publish", apk, assets=None)
    check("no release yet: fails and points at the docs", rc == 1 and "releasing.md" in out, out)
    for name, value in (("PR_NUMBER", "7/../8"), ("BUILD_NUMBER", "x"), ("HEAD_SHA", "main"),
                        ("VERSION", "0.1.12-preview.8.30"), ("VERSION", "0.1.12-preview.7.30](http://x)")):
        rc, out, state = run("publish", apk, env={name: value}, assets=others)
        check("publish, %s=%s: refused" % (name, value), rc == 1 and state["assets"] == others and not state["comments"], out)

    up = {"id": 50, "body": "<!-- preview-build -->\nlink", "user": {"type": "Bot"}}
    for label, now in (("closed", pull("preview", state="closed")), ("without the label", pull())):
        rc, out, state = run("remove", pull=now, assets=[asset(1, 7, 30), asset(2, 9, 29)], comments=[dict(up)])
        check("remove, PR %s: its build goes, another PR's stays" % label, (rc, state["assets"]) == (0, [asset(2, 9, 29)]), out)
        check("remove, PR %s: the comment says so" % label,
              len(state["comments"]) == 1 and "no longer up" in state["comments"][0]["body"])
    rc, out, state = run("remove", assets=[asset(1, 7, 30)], comments=[dict(up)])
    check("remove, the label is back: changes nothing", (rc, state["assets"], state["comments"]) == (0, [asset(1, 7, 30)], [up]), out)
    rc, out, state = run("remove", pull=pull(state="closed"))
    check("remove, a PR that never had a preview: no comment", (rc, state["comments"]) == (0, []), out)
    rc, out, state = run("bogus")
    check("an unknown command: fails", rc == 1 and "usage" in out, out)


def test_presets():
    presets, project = read("export_presets.cfg"), read("project.godot")
    check("release_check: every preset carries the project's version",
          not any("export_presets.cfg" in p for kind in release_check.KINDS
                  for p in release_check.version_problems(kind, project, presets, [])))
    apps = dict(re.findall(r'^name="(Android[^"]*)"\n(?:.*\n)*?package/unique_name="([^"]*)"', presets, re.M))
    check("the preview is an app of its own", len(apps) == 3 and len(set(apps.values())) == 3, apps)


def test_workflow():
    text = read(".github/workflows/preview.yml")
    code = re.sub(r"^\s*#.*\n", "", text, flags=re.M)
    jobs = jobs_of(code)
    check("preview.yml: its jobs", sorted(jobs) == ["export", "publish", "remove"], sorted(jobs))
    check("preview.yml: never pull_request_target", "pull_request_target" not in code)
    check("preview.yml: no permission but a job's own", "\npermissions: {}\n" in code)
    check("preview.yml: the project's key is out of reach", not re.search(r"secrets\.(?!PREVIEW_KEYSTORE_)", code))
    check("preview.yml: no checkout keeps the token",
          code.count("actions/checkout@") == code.count("persist-credentials: false") == 3)
    for script in re.findall(r"^ +run: (?:\|\n((?: {10}.*\n|\n)+)|(.*)\n)", code, re.M):
        check("preview.yml: no ${{ }} inside a script", "${{" not in "".join(script), script)
    for field in ("title", "body", "head.ref", "head.label"):
        check("preview.yml: does not read the PR's %s" % field, "pull_request.%s " % field not in code)

    export = jobs.get("export", "")
    check("preview.yml: export may only read", re.findall(r"^      ([\w-]+: \w+)$", export.split("permissions:")[1].split("container:")[0], re.M)
          == ["contents: read"])
    steps = ["preview_stamp.sh", "android_signing.sh restore", '--export-debug "Android Preview"',
             "android_signing.sh check-apk", "actions/upload-artifact"]
    at = [export.find(step) for step in steps]
    check("preview.yml: export stamps, restores the key, exports, checks, then uploads", -1 not in at and at == sorted(at), at)
    project_cert = re.search(r"ANDROID_CERT_SHA256: (\w+)", read(".github/workflows/release.yml")).group(1)
    check("preview.yml: refuses the project's certificate", "ANDROID_CERT_NOT_SHA256: %s\n" % project_cert in export)
    check("preview.yml: export's secrets are for single steps", "secrets." not in export.split("    steps:")[0])
    for name in ("publish", "remove"):
        job = jobs.get(name, "")
        check("preview.yml: %s runs main's scripts" % name, job.count("ref: main\n") == job.count("actions/checkout@") == 1)
        check("preview.yml: %s has no secret" % name, "secrets." not in job)
        check("preview.yml: %s waits its turn and is never stopped" % name,
              "group: preview-release\n      cancel-in-progress: false\n      queue: max\n" in job)
    for name in ("export", "remove"):
        check("preview.yml: %s runs for this repo's own PRs only" % name,
              "github.event.pull_request.head.repo.full_name == github.repository && (" in jobs.get(name, ""))
    check("preview.yml: publish waits for export", "    needs: export\n" in jobs.get("publish", ""))
    tag = re.search(r'^TAG = "(.*)"$', read(".github/scripts/preview_release.py"), re.M).group(1)
    check("the release's tag does not start release.yml", not tag.startswith("v"))


def main():
    root = tempfile.mkdtemp(prefix="check_preview_build.")
    try:
        test_presets()
        test_workflow()
        test_stamp(root)
        test_release(root)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    if FAILS:
        for f in FAILS:
            print("check_preview_build: FAIL %s" % f)
        return 1
    print("check_preview_build: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
