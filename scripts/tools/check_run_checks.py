#!/usr/bin/env python3
"""Self-test of scripts/tools/run_checks.sh's reporting
(hunterdurbin/godzilla-sim-issue-tracker#46).

Locally run_checks.sh prints each check's own output and a closing
`run_checks: FAILED: …` line. Under GitHub Actions (GITHUB_ACTIONS=true) it
wraps each check in `::group::<check>` / `::endgroup::` and emits
`::error title=<check>::…` per failure, so the run summary names the failing
check; `--skip <check>` drops a check (CI skips check_gdscript_warnings.py,
which its Unit Tests job runs with Godot), and there a missing Godot binary
fails that check instead of printing the local skip message.

Each case copies the real run_checks.sh into a scratch tree whose
scripts/tools/ holds a stub for every script named in its CHECKS table (read
from the copy, so new rows are covered): the stub prints `<name> ran` and its
arguments, and exits 1 when STUB_FAIL names it. No real check runs (~3 s).
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
RUN_CHECKS = os.path.join(REPO, "scripts/tools/run_checks.sh")
GD_WARN = "check_gdscript_warnings.py"
SKIP_MSG = "run_checks: no Godot binary"
FAILS = []

STUB = '''import os, sys
name = os.path.basename(__file__)
print("%s ran %s%s" % (name, " ".join(sys.argv[1:]),
                       " env=" + os.environ["GODOT_BIN"] if os.environ.get("GODOT_BIN") else ""))
sys.exit(1 if os.environ.get("STUB_FAIL") == name else 0)
'''


def check_names(script_text):
    """The check script of every CHECKS row, in order."""
    body = re.search(r"^CHECKS=\(\n(.*?)^\)", script_text, re.M | re.S)
    if not body:
        return []
    return [line.strip().strip("'").rsplit("|", 1)[-1]
            for line in body.group(1).splitlines() if line.strip().startswith("'")]


def expect(label, ok, out):
    if not ok:
        # Indented, so a captured `::error` line can't become a workflow
        # command when this self-test itself runs under GitHub Actions.
        FAILS.append("%s\n%s" % (label, "\n".join("    | " + l for l in out.splitlines())))


class Fixture:
    ROOT = ""

    def __init__(self, root):
        self.root = root
        Fixture.ROOT = root
        tools = os.path.join(root, "scripts", "tools")
        os.makedirs(tools)
        text = open(RUN_CHECKS, encoding="utf-8").read()
        self.script = os.path.join(tools, "run_checks.sh")
        with open(self.script, "w", encoding="utf-8") as f:
            f.write(text)
        self.checks = check_names(text)
        for name in self.checks:
            with open(os.path.join(tools, name), "w", encoding="utf-8") as f:
                f.write(STUB)
        # A PATH holding only the tools run_checks.sh calls, and no `godot`
        # (a distro package may put one in /usr/bin), so "no binary" holds
        # on any machine.
        bindir = os.path.join(root, "bin")
        os.makedirs(bindir)
        os.symlink(sys.executable, os.path.join(bindir, "python3"))
        for tool in ("dirname", "sed", "git", "grep"):
            os.symlink(shutil.which(tool), os.path.join(bindir, tool))
        self.path = bindir
        self.bash = shutil.which("bash")

    @staticmethod
    def clean_env():
        """This environment minus GIT_* (a pre-commit hook sets GIT_DIR /
        GIT_INDEX_FILE for the real repo; the fixture is its own repo)."""
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        # Never find an enclosing repo above the scratch tree.
        env["GIT_CEILING_DIRECTORIES"] = os.path.dirname(Fixture.ROOT)
        return env

    def git(self, *args):
        subprocess.run(["git", "-C", self.root, *args], check=True, env=self.clean_env(),
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def stage(self, *paths):
        """A fresh index holding exactly <paths> (a git repo on first use)."""
        if not os.path.isdir(os.path.join(self.root, ".git")):
            self.git("init", "-q")
        self.git("rm", "-r", "-q", "--cached", "--ignore-unmatch", ".")
        for rel in paths:
            full = os.path.join(self.root, rel)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "a", encoding="utf-8") as f:
                f.write("x\n")
            self.git("add", "-f", rel)

    def run(self, *args, gha=False, fail=None, godot_env=None):
        env = {k: v for k, v in self.clean_env().items() if not k.startswith("GITHUB_")}
        env.pop("GODOT_BIN", None)
        env.pop("STUB_FAIL", None)
        env["PATH"] = self.path
        if gha:
            env["GITHUB_ACTIONS"] = "true"
        if fail:
            env["STUB_FAIL"] = fail
        if godot_env:
            env["GODOT_BIN"] = godot_env
        p = subprocess.run([self.bash, self.script, *args], env=env, cwd=self.root,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        return p.returncode, p.stdout


def groups_well_formed(out):
    """[(check, body lines)] if every line sits in exactly one group (or is an
    ::error after one), else None."""
    groups, cur = [], None
    for line in out.splitlines():
        if line.startswith("::group::"):
            if cur is not None:
                return None
            cur = (line[len("::group::"):], [])
        elif line == "::endgroup::":
            if cur is None:
                return None
            groups.append(cur)
            cur = None
        elif cur is not None:
            cur[1].append(line)
    return groups if cur is None else None


def main():
    root = tempfile.mkdtemp(prefix="check_run_checks_")
    try:
        fx = Fixture(root)
        if len(fx.checks) < 2 or GD_WARN not in fx.checks:
            print("check_run_checks: could not read CHECKS from run_checks.sh")
            return 1
        others = [c for c in fx.checks if c != GD_WARN]
        planted = others[0]

        # Local, all pass, no Godot: plain output, the skip message, exit 0.
        rc, out = fx.run()
        expect("local pass: exit 0", rc == 0, out)
        expect("local pass: no workflow commands", "::" not in out, out)
        expect("local pass: skip message", SKIP_MSG in out, out)
        expect("local pass: every other check ran",
               all("%s ran" % c in out for c in others), out)

        # Local, a planted failure: named in the last line, no annotation.
        rc, out = fx.run(fail=planted)
        expect("local fail: exit 1", rc == 1, out)
        expect("local fail: last line names it",
               out.splitlines()[-1:] == ["run_checks: FAILED: %s" % planted], out)
        expect("local fail: no workflow commands", "::" not in out, out)

        # Local with a Godot binary: check_gdscript_warnings.py gets it.
        rc, out = fx.run("/fake/godot")
        expect("local godot: exit 0", rc == 0, out)
        expect("local godot: binary passed",
               "%s ran /fake/godot" % GD_WARN in out and SKIP_MSG not in out, out)

        # GitHub Actions, --skip check_gdscript_warnings.py (the CI call), a
        # planted failure: one group per run check, in CHECKS order, holding
        # its output; one ::error naming the failed check; no skip message.
        rc, out = fx.run("--skip", GD_WARN, gha=True, fail=planted)
        expect("gha fail: exit 1", rc == 1, out)
        groups = groups_well_formed(out)
        expect("gha fail: groups well formed", groups is not None, out)
        if groups is not None:
            expect("gha fail: one group per run check",
                   [g[0] for g in groups] == others, out)
            expect("gha fail: each group holds its check's output",
                   all(any(l.startswith("%s ran" % g[0]) for l in g[1]) for g in groups), out)
        errors = [l for l in out.splitlines() if l.startswith("::error")]
        expect("gha fail: one annotation naming the check",
               errors == ["::error title=%s::%s failed" % (planted, planted)], out)
        expect("gha fail: skipped check silent",
               SKIP_MSG not in out and "%s ran" % GD_WARN not in out, out)
        expect("gha fail: last line names it",
               out.splitlines()[-1:] == ["run_checks: FAILED: %s" % planted], out)

        # GitHub Actions, all pass, skip: exit 0, no annotation.
        rc, out = fx.run("--skip", GD_WARN, gha=True)
        expect("gha pass: exit 0", rc == 0, out)
        expect("gha pass: no annotation", "::error" not in out, out)

        # GitHub Actions without a binary and without --skip: a misconfigured
        # job fails, annotated, instead of skipping quietly.
        rc, out = fx.run(gha=True)
        expect("gha no binary: exit 1", rc == 1, out)
        expect("gha no binary: annotated",
               any(l.startswith("::error title=%s::" % GD_WARN) for l in out.splitlines())
               and SKIP_MSG not in out, out)

        # --skip works locally too, and is repeatable.
        rc, out = fx.run("--skip", planted, "--skip", GD_WARN, fail=planted)
        expect("local skip: exit 0", rc == 0, out)
        expect("local skip: neither ran nor skip message",
               "%s ran" % planted not in out and SKIP_MSG not in out, out)

        # Bad --skip: an unknown name or a missing one refuses (exit 2).
        rc, out = fx.run("--skip", "check_nope.py")
        expect("unknown skip: exit 2", rc == 2 and "check_nope.py" in out, out)
        rc, out = fx.run("--skip")
        expect("bare skip: exit 2", rc == 2, out)

        # --staged (pre-commit, hunterdurbin/godzilla-sim-issue-tracker#47):
        # every check runs; only the Godot-backed parts wait for a staged
        # file their gate matches.
        ability = "check_ability_declarations.py"
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged outside a repo: git fails, exit 2, nothing ran",
               rc == 2 and " ran" not in out, out)
        fx.stage()
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged nothing: exit 0, nothing ran", rc == 0 and " ran" not in out, out)
        fx.stage("docs/README.md")
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged README: exit 0", rc == 0, out)
        expect("staged README: every other check ran",
               all("%s ran" % c in out for c in others), out)
        expect("staged README: no Godot part",
               "%s ran" % GD_WARN not in out and "%s ran /fake/godot" % ability not in out
               and SKIP_MSG not in out, out)
        # GODOT_BIN in the environment (what the hook advises) must not
        # reopen a closed gate: the check falls back to it.
        rc, out = fx.run("--staged", godot_env="/env/godot")
        expect("staged README, GODOT_BIN set: no Godot part",
               rc == 0 and "%s ran" % GD_WARN not in out
               and "%s ran \n" % ability in out + "\n", out)
        fx.stage("scripts/core/x.gd")
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged .gd: Godot parts get the binary",
               rc == 0 and "%s ran /fake/godot" % GD_WARN in out
               and "%s ran /fake/godot" % ability in out, out)
        expect("staged .gd: every other check ran too",
               all("%s ran" % c in out for c in others), out)
        fx.stage("scripts/tools/gdscript_warnings_allowlist.txt")
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged warnings allowlist: warnings check runs, ability validation doesn't",
               rc == 0 and "%s ran /fake/godot" % GD_WARN in out
               and "%s ran /fake/godot" % ability not in out
               and all("%s ran" % c in out for c in others), out)
        fx.stage("project.godot")
        rc, out = fx.run("--staged", "/fake/godot")
        expect("staged project.godot: warnings check runs",
               rc == 0 and "%s ran /fake/godot" % GD_WARN in out, out)

        # --help prints the header comment, through the exit-status line.
        rc, out = fx.run("--help")
        lines = out.splitlines()
        expect("help: the whole header",
               rc == 0 and lines[:1] == ["# Run every mechanical check in scripts/tools/ — the one list that"]
               and any(l.startswith("# Usage:") and "--skip" in l for l in lines)
               and lines[-1:] == ["# --skip for it, as its Unit Tests job runs it with Godot."], out)
    finally:
        shutil.rmtree(root, ignore_errors=True)

    if FAILS:
        print("check_run_checks: %d case(s) failed:" % len(FAILS))
        for f in FAILS:
            print("  " + f)
        return 1
    print("check_run_checks: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
