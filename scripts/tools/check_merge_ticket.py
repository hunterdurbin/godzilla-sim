#!/usr/bin/env python3
"""Self-test of scripts/tools/merge_ticket.sh's conflict handling, on a
scratch fixture repo (hunterdurbin/godzilla-sim-issue-tracker#138).

translations/*.translation are binary files Godot's CSV importer generates
from translations/*.csv, so two branches that both edit strings.csv conflict
on them even when the CSV merges cleanly. merge_ticket.sh then regenerates
them from the merged CSV (the merged tree's tests/import.sh) and completes
the merge; any other conflict, the CSV's own included, still refuses.

Each case builds a repo with a main base, a feat/x branch and a ticket/y
branch, and runs the real merge_ticket.sh there against a fake Godot: on
--import it writes translations/strings.<locale>.translation from the CSV
(gen_translation below). The fixture carries the real tests/import.sh and
stub unit-suite / run_checks scripts, so no real Godot runs (~5 s). A
TMPDIR where mktemp fails refuses with the target tree intact.
"""
import os
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
MERGE_TICKET = os.path.join(REPO, "scripts/tools/merge_ticket.sh")
FAILS = []

CSV = "translations/strings.csv"
EN = "translations/strings.en.translation"
JA = "translations/strings.ja.translation"
LOCALES = {EN: 1, JA: 2}

# Fake Godot: `--headless --path <dir> --import` writes each locale column of
# translations/strings.csv to its .translation (NUL-prefixed, so git treats
# it as binary), unless FAKE_IMPORT_SKIP names one, then prints the
# import's final step for tests/import.sh's wedge guard.
FAKE_GODOT = r'''#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
if "--import" in args:
    root = args[args.index("--path") + 1]
    rows = [line.split(",") for line in open(os.path.join(root, "translations/strings.csv"), encoding="utf-8").read().splitlines()[1:]]
    for name, col in (("en", 1), ("ja", 2)):
        path = "translations/strings.%s.translation" % name
        if os.environ.get("FAKE_IMPORT_SKIP") == path:
            continue
        with open(os.path.join(root, path), "wb") as f:
            f.write(b"\0" + "\n".join(r[col] for r in rows).encode("utf-8"))
print("[ DONE ] loading_editor_layout")
'''

STUB = "#!/bin/bash\nexit 0\n"


def gen_translation(csv_text, col):
    rows = [line.split(",") for line in csv_text.splitlines()[1:]]
    return b"\0" + "\n".join(r[col] for r in rows).encode("utf-8")


def check(label, got, want):
    if got != want:
        FAILS.append("%s: got %r, want %r" % (label, got, want))


class Fixture:
    def __init__(self, root):
        self.root = root
        self.tree = os.path.join(root, "repo")
        os.makedirs(self.tree)
        # A pre-commit hook's GIT_DIR / GIT_INDEX_FILE would point every git
        # call (ours and merge_ticket.sh's) at the real repo.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        # Nor may the user's global config (hooksPath, merge.ff, ...) shape it.
        self.env["GIT_CONFIG_GLOBAL"] = os.devnull
        self.env["GIT_CONFIG_NOSYSTEM"] = "1"
        self.env["TMPDIR"] = os.path.join(root, "tmp")
        os.makedirs(self.env["TMPDIR"])
        self.godot = os.path.join(root, "godot")
        self.write_abs(self.godot, FAKE_GODOT, executable=True)
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        os.makedirs(os.path.join(self.tree, "tests"))
        shutil.copy(os.path.join(REPO, "tests/import.sh"), os.path.join(self.tree, "tests/import.sh"))
        self.write("tests/run_unit_tests.sh", STUB, executable=True)
        self.write("scripts/tools/run_checks.sh", STUB, executable=True)

    def write_abs(self, path, text, executable=False):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(text if isinstance(text, bytes) else text.encode("utf-8"))
        if executable:
            os.chmod(path, 0o755)

    def write(self, rel, text, executable=False):
        self.write_abs(os.path.join(self.tree, rel), text, executable)

    def read(self, rel, ref):
        return subprocess.run(["git", "show", "%s:%s" % (ref, rel)], cwd=self.tree, env=self.env,
                              capture_output=True, check=True).stdout

    def git(self, *args):
        return subprocess.run(["git"] + list(args), cwd=self.tree, env=self.env,
                              capture_output=True, text=True, check=True).stdout.strip()

    def commit_csv(self, csv_text, msg, extra=None):
        """Commits a CSV and its translations as the editor would leave them."""
        self.write(CSV, csv_text)
        for path, col in LOCALES.items():
            self.write(path, gen_translation(csv_text, col))
        for rel, text in (extra or {}).items():
            self.write(rel, text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", msg)

    def merge(self, extra_env=None):
        env = dict(self.env, **(extra_env or {}))
        return subprocess.run([MERGE_TICKET, "ticket/y", self.godot], cwd=self.tree, env=env,
                              capture_output=True, text=True)


BASE_CSV = "keys,en,ja\nA,a,あ\nB,b,い\nC,c,う\nD,d,え\nE,e,お\n"
FEAT_CSV = BASE_CSV.replace("A,a,あ", "A,a2,あ2")
TICKET_CSV = BASE_CSV.replace("E,e,お", "E,e2,お2")
MERGED_CSV = FEAT_CSV.replace("E,e,お", "E,e2,お2")


def build(root, feat_csv, ticket_csv, feat_extra=None, ticket_extra=None):
    fx = Fixture(root)
    fx.commit_csv(BASE_CSV, "base", {"code.gd": "var x := 1\n"})
    fx.git("checkout", "-q", "-b", "feat/x")
    fx.commit_csv(feat_csv, "feat", feat_extra)
    fx.git("checkout", "-q", "-b", "ticket/y", "main")
    fx.commit_csv(ticket_csv, "ticket", ticket_extra)
    fx.git("checkout", "-q", "feat/x")
    return fx


def case_translation_only(root):
    """Only the generated .translation files conflict: regenerated, merged."""
    fx = build(root, FEAT_CSV, TICKET_CSV)
    feat_before = fx.git("rev-parse", "feat/x")
    res = fx.merge()
    label = "translation-only"
    check(label + ": exit", res.returncode, 0)
    if res.returncode != 0:
        FAILS.append("%s output:\n%s%s" % (label, res.stdout, res.stderr))
        return
    parents = fx.git("rev-list", "--parents", "-n", "1", "feat/x").split()[1:]
    check(label + ": merge parents", parents, [feat_before, fx.git("rev-parse", "ticket/y")])
    check(label + ": merge message", fx.git("log", "-1", "--format=%s", "feat/x"),
          "Merge branch 'ticket/y' into feat/x")
    check(label + ": csv", fx.read(CSV, "feat/x").decode("utf-8"), MERGED_CSV)
    check(label + ": en", fx.read(EN, "feat/x"), b"\0a2\nb\nc\nd\ne2")
    check(label + ": ja", fx.read(JA, "feat/x"), "\0あ2\nい\nう\nえ\nお2".encode("utf-8"))
    check(label + ": target tree clean", fx.git("status", "--porcelain", "--untracked-files=no"), "")


def refused(fx, label, extra_env=None):
    feat_before = fx.git("rev-parse", "feat/x")
    res = fx.merge(extra_env)
    check(label + ": exit", res.returncode, 1)
    check(label + ": REFUSED printed", "REFUSED" in res.stderr, True)
    check(label + ": feat/x untouched", fx.git("rev-parse", "feat/x"), feat_before)
    check(label + ": target tree clean", fx.git("status", "--porcelain", "--untracked-files=no"), "")
    check(label + ": temp worktree removed", fx.git("worktree", "list", "--porcelain").count("worktree "), 1)
    return res


def case_csv_conflict(root):
    """The CSV itself conflicts too: refused, nothing regenerated."""
    fx = build(root, FEAT_CSV, BASE_CSV.replace("A,a,あ", "A,a3,あ3"))
    res = refused(fx, "csv-conflict")
    check("csv-conflict: no regeneration", "regenerating" in res.stdout, False)


def case_code_conflict(root):
    """A code conflict next to regenerable .translation ones: refused."""
    fx = build(root, FEAT_CSV, TICKET_CSV, {"code.gd": "var x := 2\n"}, {"code.gd": "var x := 3\n"})
    res = refused(fx, "code-conflict")
    check("code-conflict: no regeneration", "regenerating" in res.stdout, False)


def case_code_conflict_alone(root):
    """A plain code conflict (no CSV edits): refused."""
    fx = build(root, BASE_CSV, BASE_CSV, {"code.gd": "var x := 2\n"}, {"code.gd": "var x := 3\n"})
    refused(fx, "code-only")


def case_regen_missing(root):
    """The import doesn't write a conflicted .translation: refused."""
    fx = build(root, FEAT_CSV, TICKET_CSV)
    res = refused(fx, "regen-missing", {"FAKE_IMPORT_SKIP": JA})
    check("regen-missing: names the file", "did not regenerate " + JA in res.stderr, True)
    check("regen-missing: says the regeneration failed", "regenerating the conflicted translations failed" in res.stderr, True)


def case_mktemp_fails(root):
    """mktemp fails (an unwritable, then a missing TMPDIR): refused before
    anything is written. A failed mktemp once left WORK = the target tree,
    which cleanup's rm -rf then deleted (hunterdurbin/godzilla-sim-issue-tracker#290)."""
    fx = build(root, FEAT_CSV, TICKET_CSV)
    for label, tmp in (("mktemp-unwritable", os.path.join(root, "ro")),
                       ("mktemp-missing", os.path.join(root, "nope"))):
        if label == "mktemp-unwritable":
            os.makedirs(tmp)
            os.chmod(tmp, 0o555)
        files_before = sorted(os.listdir(fx.tree))
        feat_before = fx.git("rev-parse", "feat/x")
        try:
            res = fx.merge({"TMPDIR": tmp})
        finally:
            if os.path.isdir(tmp):
                os.chmod(tmp, 0o755)
        if not os.path.isdir(fx.tree):
            FAILS.append("%s: the target tree was DELETED\n%s%s" % (label, res.stdout, res.stderr))
            return
        check(label + ": exit", res.returncode, 1)
        check(label + ": says why", "cannot create a temporary directory" in res.stderr, True)
        check(label + ": target tree intact", sorted(os.listdir(fx.tree)), files_before)
        check(label + ": feat/x untouched", fx.git("rev-parse", "feat/x"), feat_before)
        check(label + ": target tree clean", fx.git("status", "--porcelain", "--untracked-files=no"), "")
        check(label + ": no worktree added", fx.git("worktree", "list", "--porcelain").count("worktree "), 1)
        if os.path.isdir(tmp):
            check(label + ": nothing written to TMPDIR", os.listdir(tmp), [])


def main():
    with tempfile.TemporaryDirectory() as tmp:
        t = os.path.realpath(tmp)
        case_translation_only(os.path.join(t, "translation_only"))
        case_csv_conflict(os.path.join(t, "csv_conflict"))
        case_code_conflict(os.path.join(t, "code_conflict"))
        case_code_conflict_alone(os.path.join(t, "code_only"))
        case_regen_missing(os.path.join(t, "regen_missing"))
        case_mktemp_fails(os.path.join(t, "mktemp_fails"))
    if FAILS:
        print("check_merge_ticket: FAIL")
        for f in FAILS:
            print("  " + f)
        return 1
    print("check_merge_ticket: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
