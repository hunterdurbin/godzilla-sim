#!/usr/bin/env python3
"""Self-test of scripts/tools/check_each_commit.sh, on a scratch fixture repo
(hunterdurbin/godzilla-sim-issue-tracker#290).

check_each_commit.sh runs each commit's own scripts/tools/run_checks.sh in
one temporary worktree. The fixture's commits carry a stub run_checks.sh
(its --help lists --skip and ::group::, so it runs in GitHub Actions mode)
whose check_b fails while a file named `broken` exists, and a stub
tests/import.sh; each records its arguments and the Godot it can see in
$CEC_RECORD. A clean range passes; a broken middle commit is named, with
check_b's output; --stop-on-fail stops there; a run_checks.sh without --help
(pre-hunterdurbin/godzilla-sim-issue-tracker#46) gets its whole log printed;
with no <godot> argument the checks see no Godot ($GODOT_BIN emptied, the
`godot` on PATH hidden while the rest of its directory stays reachable);
with one, every commit gets its own user:// (a stub tests/agent_user_dir.sh;
without one Godot never runs and each commit fails) and is imported first;
the tooling self-test row is skipped at a commit that leaves scripts/tools/
alone, unless --all. A TMPDIR where mktemp fails exits 2 and touches nothing
(the repo, its worktree list and files intact). Every run leaves no worktree
behind. No real check or Godot runs (~3 s).
"""
import os
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
SCRIPT = os.path.join(REPO, "scripts/tools/check_each_commit.sh")
FAILS = []

# Its CHECKS table names one tooling self-test row, check_run_checks.py.
RUN_CHECKS_GHA = r'''#!/bin/bash
CHECKS=('check_a.py' 'check_b.py' 'check_run_checks.py')
case "${1:-}" in
	-h|--help) echo "Usage: run_checks.sh [--skip <check>]... [<godot>]  (::group:: per check under GitHub Actions)"; exit 0 ;;
esac
echo "rc args=$* gb=${GODOT_BIN:-} cv=$(command -v godot) py=$(cec_tool && echo yes) gha=${GITHUB_ACTIONS:-}" >> "$CEC_RECORD"
cd "$(dirname "$0")/../.."
echo "::group::check_a"; echo "check_a: OK"; echo "::endgroup::"
echo "::group::check_b"
if [ -f broken ]; then
	echo "check_b: broken:1: the file is broken"
	echo "::endgroup::"
	echo "::error title=check_b::check_b failed"
	echo "run_checks: FAILED: check_b"
	exit 1
fi
echo "check_b: OK"; echo "::endgroup::"
'''

RUN_CHECKS_PLAIN = r'''#!/bin/bash
cd "$(dirname "$0")/../.."
echo "check_a: OK"
if [ -f broken ]; then
	echo "check_b: broken:1: the file is broken"
	echo "run_checks: FAILED: check_b"
	exit 1
fi
'''

IMPORT = r'''#!/bin/bash
echo "import $1" >> "$CEC_RECORD"
'''

# Stub of tests/agent_user_dir.sh (hunterdurbin/godzilla-sim-issue-tracker#306):
# records that the temporary tree got its own user:// and lost it at exit.
AGENT_USER_DIR = r'''agent_user_dir_ensure() {
	case "$1" in */check_each_commit.*/tree) echo "userdir ${AGENT_USER_DIR:-}" >> "$CEC_RECORD" ;; *) return 1 ;; esac
}
agent_user_dir_remove() {
	echo "userdir-remove" >> "$CEC_RECORD"
}
'''


def check(label, cond, detail=""):
    if not cond:
        FAILS.append("%s%s" % (label, ("\n" + detail) if detail else ""))


class Fixture:
    def __init__(self, root, run_checks, user_dir=True):
        self.root = os.path.join(root, "repo")
        self.tmp = os.path.join(root, "tmp")
        self.record = os.path.join(root, "record.txt")
        os.makedirs(self.tmp)
        os.makedirs(os.path.join(self.root, "scripts/tools"))
        os.makedirs(os.path.join(self.root, "tests"))
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith("GIT_") and not k.startswith("GITHUB_")}
        self.env["GIT_CEILING_DIRECTORIES"] = root
        self.env["TMPDIR"] = self.tmp
        self.env["CEC_RECORD"] = self.record
        # A Godot the no-Godot run must hide: on PATH and in $GODOT_BIN. Its
        # directory also holds cec_tool, which must stay reachable (as
        # python3 and git beside a Homebrew godot must).
        bindir = os.path.join(root, "bin")
        os.makedirs(bindir)
        self.godot = os.path.join(bindir, "godot")
        self.write(self.godot, "#!/bin/bash\nexit 0\n", 0o755, base=bindir)
        self.write("cec_tool", "#!/bin/bash\nexit 0\n", 0o755, base=bindir)
        self.env["PATH"] = bindir + os.pathsep + self.env.get("PATH", "")
        self.env["GODOT_BIN"] = self.godot
        self.git("init", "-q")
        self.write("scripts/tools/run_checks.sh", run_checks, 0o755)
        self.write("tests/import.sh", IMPORT, 0o755)
        if user_dir:
            self.write("tests/agent_user_dir.sh", AGENT_USER_DIR)
        self.commit("base")
        self.base = self.head()
        self.write("a.txt", "one\n")
        self.commit("one")
        self.write("a.txt", "two\n")
        self.write("scripts/tools/notes.txt", "touches scripts/tools/\n")
        self.commit("two")
        self.clean_tip = self.head()
        self.write("broken", "x\n")
        self.commit("break it")
        os.remove(os.path.join(self.root, "broken"))
        self.commit("fix it")
        self.tip = self.head()

    def write(self, rel, text, mode=0o644, base=None):
        path = os.path.join(base or self.root, rel)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(path, mode)

    def git(self, *args):
        return subprocess.run(["git", "-C", self.root, "-c", "user.name=t", "-c", "user.email=t@t",
                               *args], check=True, env=self.env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout

    def commit(self, msg):
        self.git("add", "-A")
        self.git("commit", "-q", "--no-verify", "-m", msg)

    def head(self):
        return self.git("rev-parse", "HEAD").strip()

    def run(self, *args):
        if os.path.exists(self.record):
            os.remove(self.record)
        p = subprocess.run(["bash", SCRIPT, *args], cwd=self.root, env=self.env, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        record = open(self.record).read() if os.path.exists(self.record) else ""
        return p.returncode, p.stdout, record

    def leftovers(self, label, out):
        """No worktree but the fixture's own, no check_each_commit.* dir but a
        named logs dir (removed here)."""
        check(label + ": worktree removed", self.git("worktree", "list").count("\n") == 1,
              self.git("worktree", "list"))
        for name in os.listdir(self.tmp):
            if name.startswith("check_each_commit_logs.") and name in out:
                shutil.rmtree(os.path.join(self.tmp, name))
                continue
            check(label + ": %s left in TMPDIR" % name, False)


def main():
    root = tempfile.mkdtemp(prefix="check_each_commit_test.")
    try:
        fx = Fixture(os.path.join(root, "gha"), RUN_CHECKS_GHA)

        rc, out, rec = fx.run("%s..%s" % (fx.base, fx.clean_tip))
        check("clean range: exit 0", rc == 0, out)
        check("clean range: both commits pass",
              "[1/2] PASS" in out and "[2/2] PASS" in out and "all 2 commit(s) pass" in out, out)
        lines = rec.splitlines()
        check("no Godot: the checks see none, cec_tool beside it stays",
              len(lines) == 2 and all(" gb= cv= py=yes gha=true" in l for l in lines)
              and "import" not in rec, rec)
        check("self-test row skipped only where scripts/tools/ is untouched",
              lines[:1] == ["rc args=--skip check_gdscript_warnings.py --skip check_run_checks.py gb= cv= py=yes gha=true"]
              and lines[1:] == ["rc args=--skip check_gdscript_warnings.py gb= cv= py=yes gha=true"]
              and "[1/2] PASS" in out and "skipped 1 tooling self-test(s)" in out.splitlines()[1], rec + out)

        rc, out, rec = fx.run("--all", "%s..%s" % (fx.base, fx.clean_tip))
        check("--all: no self-test skipped",
              rc == 0 and rec.count("--skip check_run_checks.py") == 0 and rec.count("rc ") == 2, rec + out)
        fx.leftovers("--all", out)
        fx.leftovers("clean range", out)

        rc, out, rec = fx.run("%s..%s" % (fx.base, fx.tip))
        check("broken middle: exit 1", rc == 1, out)
        check("broken middle: names it",
              "[3/4] FAIL" in out and "break it: check_b" in out and "[4/4] PASS" in out, out)
        check("broken middle: prints check_b's output, not check_a's",
              "--- check_b" in out and "check_b: broken:1: the file is broken" in out
              and "check_a: OK" not in out, out)
        check("broken middle: first failing commit per check",
              "First failing commit per check:" in out and "  check_b: " in out
              and out.rstrip().splitlines()[-2].endswith("break it"), out)
        fx.leftovers("broken middle", out)

        rc, out, rec = fx.run("--stop-on-fail", "%s..%s" % (fx.base, fx.tip))
        check("--stop-on-fail: exit 1, stops at the failure",
              rc == 1 and "[3/4] FAIL" in out and "[4/4]" not in out
              and "1 later commit(s) not checked" in out, out)
        fx.leftovers("--stop-on-fail", out)

        rc, out, rec = fx.run("%s..%s" % (fx.base, fx.clean_tip), fx.godot)
        check("with Godot: exit 0", rc == 0, out)
        lines = rec.splitlines()
        check("with Godot: each commit isolated, imported, then checked with Godot; user:// removed",
              lines == ["userdir 1", "import " + fx.godot,
                        "rc args=--skip check_run_checks.py %s gb=%s cv=%s py=yes gha=true" % (fx.godot, fx.godot, fx.godot),
                        "userdir 1", "import " + fx.godot,
                        "rc args=%s gb=%s cv=%s py=yes gha=true" % (fx.godot, fx.godot, fx.godot),
                        "userdir-remove"],
              rec)
        fx.leftovers("with Godot", out)

        for label, args in (("no range", []), ("not a range", ["HEAD"]),
                            ("bad range", ["nope..HEAD"]), ("empty range", ["HEAD..HEAD"]),
                            ("unknown option", ["--bogus", "HEAD~1..HEAD"])):
            rc, out, rec = fx.run(*args)
            check("%s: exit 2" % label, rc == 2 and rec == "", out)
        fx.leftovers("usage errors", "")

        # mktemp fails: an unwritable and a missing TMPDIR. A failed mktemp
        # once left WORK = the repo, which cleanup then deleted.
        for label, tmp in (("unwritable TMPDIR", os.path.join(root, "ro")),
                           ("missing TMPDIR", os.path.join(root, "nope"))):
            if label.startswith("unwritable"):
                os.makedirs(tmp)
                os.chmod(tmp, 0o555)
            before = fx.git("status", "--porcelain", "--ignored")
            env_tmp = fx.env["TMPDIR"]
            fx.env["TMPDIR"] = tmp
            try:
                rc, out, rec = fx.run("%s..%s" % (fx.base, fx.tip))
            finally:
                fx.env["TMPDIR"] = env_tmp
            check("%s: exit 2, nothing run" % label,
                  rc == 2 and rec == "" and "cannot create a temporary directory" in out, out)
            check("%s: the repo is untouched" % label,
                  os.path.isfile(os.path.join(fx.root, "a.txt"))
                  and fx.git("status", "--porcelain", "--ignored") == before
                  and fx.head() == fx.tip, out)
            fx.leftovers(label, "")
            if os.path.isdir(tmp):
                check("%s: nothing written there" % label, os.listdir(tmp) == [], str(os.listdir(tmp)))
                os.chmod(tmp, 0o755)

        fx = Fixture(os.path.join(root, "plain"), RUN_CHECKS_PLAIN, user_dir=False)
        rc, out, rec = fx.run("%s..%s" % (fx.base, fx.tip))
        check("plain run_checks: the whole log is printed",
              rc == 1 and "[3/4] FAIL" in out and "    check_a: OK" in out
              and "    check_b: broken:1: the file is broken" in out, out)
        fx.leftovers("plain run_checks", out)

        rc, out, rec = fx.run("%s..%s" % (fx.base, fx.clean_tip), fx.godot)
        check("no tests/agent_user_dir.sh: Godot never runs, the commits fail",
              rc == 1 and rec == "" and "[1/2] FAIL" in out and "(no user:// isolation" in out
              and "  (no user:// isolation" in out, rec + out)
        fx.leftovers("no user-dir isolation", out)
    finally:
        shutil.rmtree(root, ignore_errors=True)

    if FAILS:
        for f in FAILS:
            print("check_each_commit: FAIL %s" % f)
        return 1
    print("check_check_each_commit: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
