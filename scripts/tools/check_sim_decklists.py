#!/usr/bin/env python3
"""Self-test of tests/sim/decklists.py, the one deck-name -> .deck file
resolver of the sim tools (run_sim_diff.sh's coverage step via
card_coverage.py, base_cache.py's key, decks_with_cards.sh).

A sim names a deck the way the game looks one up
(DecklistManager._find_decklist_path: the sanitized name, root first, then
the alphabetically-first folder); a tool that resolves it differently reads
another deck, or none, and judges coverage or caches a base run on the wrong
contents. These cases pin the mapping against the GDScript source, the
lookup order, and each caller's use of it.
"""
import glob
import hashlib
import os
import re
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tests", "sim"))
import base_cache  # noqa: E402
import card_coverage  # noqa: E402
import decklists  # noqa: E402

FAILS = []


def check(label, got, want):
    if got != want:
        FAILS.append("%s: got %r, want %r" % (label, got, want))


def gd_sanitize_pairs():
    """The (from, to) replace() pairs of DecklistManager.sanitize_filename."""
    src = open(os.path.join(REPO, "scripts/cards/decklist_manager.gd"), encoding="utf-8").read()
    m = re.search(r"static func sanitize_filename\(.*?\n(?=\S)", src, re.S)
    if not m:
        return None
    pairs = re.findall(r'\.replace\("((?:\\.|[^"\\])*)", "((?:\\.|[^"\\])*)"\)', m.group(0))
    unescape = lambda s: re.sub(r"\\(.)", r"\1", s)  # noqa: E731
    return [(unescape(a), unescape(b)) for a, b in pairs]


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def committed_specs():
    """run_sim_diff.sh's default deck specs and every deck of every
    tests/sim/pairs/*.txt set (the runner's export defaults:
    test_sim_runner_decks.gd). The nightly sweep runs each set on a CI
    runner with no user decklists
    (hunterdurbin/godzilla-sim-issue-tracker#105)."""
    sh = open(os.path.join(REPO, "tests/sim/run_sim_diff.sh"), encoding="utf-8").read()
    specs = re.findall(r'DECK[12]="\$\{[67]:-([^}]*)\}"', sh)
    check("run_sim_diff.sh default deck specs found", len(specs), 2)
    pairs_files = sorted(glob.glob(os.path.join(REPO, "tests/sim/pairs/*.txt")))
    check("tests/sim/pairs/*.txt found", bool(pairs_files), True)
    for path in pairs_files:
        # Parsed as sim_plan.read_pairs_file parses a pairs file: a `#`
        # starts a comment, whole-line or trailing.
        for line in open(path, encoding="utf-8"):
            line = line.split("#", 1)[0].strip()
            if line:
                specs += line.split("|")
    return specs


def main():
    # The mapping is DecklistManager's, character for character.
    pairs = gd_sanitize_pairs()
    check("sanitize_filename parsed from decklist_manager.gd", bool(pairs), True)
    if pairs:
        check("sanitize table == GDScript replace() pairs", dict(pairs), decklists.SANITIZE)
    check("':' -> '-'", decklists.sanitize_filename("Rush: X"), "Rush- X")
    check("'\"' -> \"'\"", decklists.sanitize_filename('a"b'), "a'b")
    check("'/' and '?' -> '_'", decklists.sanitize_filename("A/B?"), "A_B_")

    with tempfile.TemporaryDirectory() as t:
        t = os.path.realpath(t)
        user = os.path.join(t, "user")
        sim = os.path.join(t, "sim")
        write(os.path.join(user, "Root.deck"), "4 EBP01-001\n")
        write(os.path.join(user, "Iterations", "Rush- X.deck"), "3 TST90-002\n")
        write(os.path.join(user, "Zeta", "Both.deck"), "1 EBP03-003\n")
        write(os.path.join(user, "Alpha", "Both.deck"), "1 EBP03-004\n")
        write(os.path.join(user, "Alpha", "Nested", "Deep.deck"), "1 EBP03-005\n")
        write(os.path.join(user, "Dup.deck"), "1 EBP04-001\n")
        write(os.path.join(user, "A", "Dup.deck"), "1 TST90-004\n")
        write(os.path.join(user, ".hidden", "Hidden.deck"), "1 EBP04-003\n")
        write(os.path.join(user, "Q?.deck"), "1 EBP04-004\n")  # hand-placed: the game reads "Q?" as Q_.deck
        write(os.path.join(sim, "OnlySim.deck"), "2 EBP05-001\n")
        write(os.path.join(sim, "Root.deck"), "9 EBP09-009\n")
        write(os.path.join(t, "repo", "tests", "sim", "decks", "cov_x.deck"), "1 EBP06-001\n")
        repo = os.path.join(t, "repo")
        dirs = [user, sim]

        # Lookup order (DecklistManager._find_decklist_path).
        r = lambda spec: decklists.resolve(spec, repo, dirs)  # noqa: E731
        check("root deck", r("Root"), os.path.join(user, "Root.deck"))
        check("sanitized name in a folder", r("Rush: X"), os.path.join(user, "Iterations", "Rush- X.deck"))
        check("already-sanitized name", r("Rush- X"), os.path.join(user, "Iterations", "Rush- X.deck"))
        check("alphabetically-first folder", r("Both"), os.path.join(user, "Alpha", "Both.deck"))
        check("nested folder", r("Deep"), os.path.join(user, "Alpha", "Nested", "Deep.deck"))
        check("root before a folder", r("Dup"), os.path.join(user, "Dup.deck"))
        check("user dir before $SIM_DECKLIST_DIR", r("Root"), os.path.join(user, "Root.deck"))
        # The runner never reads $SIM_DECKLIST_DIR: a name there names nothing
        # (hunterdurbin/godzilla-sim-issue-tracker#102); its @/abs/path does.
        check("$SIM_DECKLIST_DIR-only name: none", r("OnlySim"), None)
        check("$SIM_DECKLIST_DIR deck by @path", r("@" + os.path.join(sim, "OnlySim.deck")),
              os.path.join(sim, "OnlySim.deck"))
        check("missing name", r("Nope"), None)
        check("hidden folder not searched (DirAccess skips it)", r("Hidden"), None)
        if os.path.isfile(os.path.join(user, "ROOT.deck")):  # case-insensitive filesystem
            check("filesystem case rules (file_exists)", r("root") is not None, True)
        check("@relative", r("@tests/sim/decks/cov_x.deck"), os.path.join(repo, "tests/sim/decks/cov_x.deck"))
        check("@res://", r("@res://tests/sim/decks/cov_x.deck"), os.path.join(repo, "tests/sim/decks/cov_x.deck"))
        check("@/abs", r("@" + os.path.join(sim, "Root.deck")), os.path.join(sim, "Root.deck"))
        check("empty spec", r(""), None)

        # Search dirs: Godot's user dir, then $SIM_DECKLIST_DIR (deduped).
        env = {"HOME": t, "SIM_DECKLIST_DIR": sim, "XDG_DATA_HOME": os.path.join(t, "xdg")}
        got = decklists.search_dirs(env)
        check("search_dirs: user dir then $SIM_DECKLIST_DIR", got[1:], [sim])
        check("search_dirs: user dir is Godot's", got[0].endswith(
            os.path.join("app_userdata", decklists.APP_NAME, "decklists")), True)
        env["SIM_DECKLIST_DIR"] = got[0] + "/"
        check("search_dirs: same dir spelled differently searched once", len(decklists.search_dirs(env)), 1)
        env["SIM_DECKLIST_DIR"] = ""
        check("search_dirs: empty $SIM_DECKLIST_DIR ignored", len(decklists.search_dirs(env)), 1)

        # card_coverage: a named deck's card ids come from the file the game reads.
        cov = lambda spec: card_coverage.deck_ids(spec, repo, dirs)  # noqa: E731
        check("coverage: sanitized folder deck", cov("Rush: X"), {"TST90-002"})
        check("coverage: @res:// deck", cov("@res://tests/sim/decks/cov_x.deck"), {"EBP06-001"})
        check("coverage: no deck", cov(""), set())
        # ... and a pair's decks are the files its head runs loaded ([SimDeck],
        # #100, printed before game 1: a later look-alike line is not read),
        # over every matchup; a pair with none (failed before any game)
        # resolves its specs instead.
        g1, g2 = os.path.join(t, "KAIJU-KAIJU"), os.path.join(t, "HARD-HARD")
        write(os.path.join(g1, "head1.log"), "[SimDeck] p1 %s\n[SimDeck] p2 %s\n[SimResult] game=1\n"
              "[SimDeck] p1 %s\n" % (os.path.join(user, "Dup.deck"), os.path.join(user, "A", "Dup.deck"),
                                     os.path.join(sim, "OnlySim.deck")))
        write(os.path.join(g2, "head1.log"), "[SimDeck] p1 %s\n" % os.path.join(user, "Root.deck"))
        write(os.path.join(g1, "head2.log"), "[SimFatal] deck1 \"Nope\" names no .deck file\n")
        groups = [("KAIJU-KAIJU", g1), ("HARD-HARD", g2)]
        check("coverage: [SimDeck] files of every matchup",
              card_coverage.pair_deck_ids(groups, 1, ["Nope", "Nope"], repo, dirs),
              {"EBP04-001", "TST90-004", "EBP01-001"})
        check("coverage: no [SimDeck] line -> the pair's specs",
              card_coverage.pair_deck_ids(groups, 2, ["Nope", "Nope", "Rush: X", "@" + os.path.join(sim, "OnlySim.deck")],
                                           repo, dirs),
              {"EBP04-001", "TST90-004", "EBP01-001", "TST90-002", "EBP05-001"})
        # ... per pair, not per run: a pair one matchup's head log names decks
        # for takes those only, though another matchup's printed none.
        write(os.path.join(g1, "head3.log"), "[SimDeck] p1 %s\n" % os.path.join(user, "Root.deck"))
        write(os.path.join(g2, "head3.log"), "[SimFatal] import failed\n")
        specs3 = ["Nope", "Nope", "Nope", "Nope", "Rush: X", "Rush: X"]
        check("coverage: a pair some matchup logged decks for -> no spec fallback",
              card_coverage.pair_deck_ids(groups, 3, specs3, repo, dirs) - card_coverage.pair_deck_ids(
                  groups, 2, specs3[:4], repo, dirs), set())
        # ... while a --cover id's head games fall back per run (hunterdurbin/godzilla-sim-issue-tracker#212).
        write(os.path.join(g1, "head3.log"), "[SimDeck] p1 %s\n[SimResult] game=1\n" % os.path.join(user, "Root.deck"))
        write(os.path.join(g2, "head3.log"), "[SimResult] game=1\n[SimResult] game=2\n")
        runs = card_coverage.head_deck_ids(groups, 3, specs3, repo, dirs)
        check("coverage: head games per run, spec fallback per run",
              [row[2] for _label, row in card_coverage.head_games_with(groups, 3, "TST90-002", runs)], [0, 2])

        # base_cache: every <sanitized>.deck in a dir, walk order, relpath=sha256.
        def digest(path):
            return hashlib.sha256(open(path, "rb").read()).hexdigest()
        check("base_cache: folder deck digests", base_cache._named_deck_digests("Rush: X", user),
              ["Iterations/Rush- X.deck=" + digest(os.path.join(user, "Iterations", "Rush- X.deck"))])
        check("base_cache: every match, walk order", base_cache._named_deck_digests("Both", user),
              ["Alpha/Both.deck=" + digest(os.path.join(user, "Alpha", "Both.deck")),
               "Zeta/Both.deck=" + digest(os.path.join(user, "Zeta", "Both.deck"))])
        check("base_cache: missing", base_cache._named_deck_digests("Nope", user), ["missing"])

        # decks_with_cards.sh: a folder deck is listed under a name that resolves
        # to it; a shadowed same-name deck under its @path.
        env = dict(os.environ, HOME=os.path.join(t, "home"), XDG_DATA_HOME=os.path.join(t, "xdg"),
                   SIM_DECKLIST_DIR=user)
        out = subprocess.run([os.path.join(REPO, "tests/sim/decks_with_cards.sh"), "TST90-002", "TST90-004"],
                             env=env, capture_output=True, text=True).stdout
        names = [line.split(None, 2)[2] for line in out.splitlines() if not line.startswith("NOT IN")]
        # Here every deck is in $SIM_DECKLIST_DIR only (HOME is fresh), which
        # the game never reads: each is listed as @/abs/path
        # (hunterdurbin/godzilla-sim-issue-tracker#102).
        check("decks_with_cards: $SIM_DECKLIST_DIR-only decks as @/abs/path", names,
              ["@" + os.path.join(user, "Iterations", "Rush- X.deck"), "@" + os.path.join(user, "A", "Dup.deck")])

        # list: a name only for the file the game reads under it (Godot's dir,
        # dirs[0]); a deck only in $SIM_DECKLIST_DIR, or shadowed, as @/abs/path.
        listed = dict((path, spec) for spec, path in decklists.list_decks(dirs))
        check("list: Godot-dir deck by name", listed[os.path.join(user, "Root.deck")], "Root")
        check("list: folder deck by name", listed[os.path.join(user, "Iterations", "Rush- X.deck")], "Rush- X")
        check("list: shadowed folder deck as @path", listed[os.path.join(user, "A", "Dup.deck")],
              "@" + os.path.join(user, "A", "Dup.deck"))
        check("list: $SIM_DECKLIST_DIR deck a Godot-dir one shadows as @path", listed[os.path.join(sim, "Root.deck")],
              "@" + os.path.join(sim, "Root.deck"))
        check("list: a file sanitize_filename renames as @path", listed[os.path.join(user, "Q?.deck")],
              "@" + os.path.join(user, "Q?.deck"))
        check("list: $SIM_DECKLIST_DIR-only deck as @path", listed[os.path.join(sim, "OnlySim.deck")],
              "@" + os.path.join(sim, "OnlySim.deck"))

        # run_sim_diff.sh's default decks and every pairs set's
        # decks name committed files: they resolve with no user decklists at
        # all, as on a fresh machine
        # (hunterdurbin/godzilla-sim-issue-tracker#102).
        empty = os.path.join(t, "empty")
        os.makedirs(empty)
        for spec in committed_specs():
            path = decklists.resolve(spec, REPO, [empty])
            check("committed spec %r resolves with no user decklists" % spec,
                  bool(spec.startswith("@") and path and os.path.isfile(path)), True)

    for line in FAILS:
        print("sim decklists: " + line)
    if FAILS:
        print("sim decklists: FAILED (%d case(s); tests/sim/decklists.py)" % len(FAILS))
        return 1
    print("sim decklists: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
