#!/usr/bin/env python3
"""What a sim diff should run for the change at hand (run_sim_diff.sh
`--tier auto` / `--pairs auto`; tests/sim/README.md § Smoke tier, auto tier and pairs).

  tier   `--tier auto` is always smoke (HARD v HARD, 5 games, the changed
         cards' pairs plus control.txt); the reason also says when the change
         reaches the KAIJU planner (FULL_FILES / FULL_DIRS below), which only
         the nightly sweep (or an explicit `--tier full`) then covers.
  pairs  the deck pairs the change needs, from the files it touches. With
         --smoke (tier smoke): the changed cards' pairs plus control.txt,
         never the shared-engine sets (the nightly sweep runs those).

Both read the change as run_sim_diff.sh does: head worktree vs base commit
(tracked changes plus untracked files). Output is tab-separated lines for the
shell to print and read:

  tier\tsmoke\t<reason>
  pair\t<deckA|deckB>\t<why>
  played\t<id>\t<deck>  a --cover id that got no pair because a deck of a
                        pair already in the run plays it (--given, control.txt
                        or a set pair; a changed script's ids always get one)
  cards\t<n>            the number of changed card scripts (when any): the
                        shell's "auto added none" reason
  note\t<text>          printed before the run (an uncovered card, ...)

  cover  run_sim_diff.sh --cover's up-front check of its card ids:
         `unknown\t<id>` per id no set file declares (a bad argument), then
         the UNCOVERED note for ids no candidate deck plays. With --decks
         (explicit or default pairs: their deck specs), ids none of those
         decks plays but another deck does get a second UNCOVERED note (add
         a --pair). `pairs --cover <id>...` plans those ids like a changed
         script's (`covers <id>`).

  uncovered  every card script none of whose cards any candidate deck plays
         (`<script>\t<card id>...`), from the same deck scan as the
         UNCOVERED note; the self-test picks its uncovered card here.

Usage: sim_plan.py tier  --repo <head worktree> --base <sha>
       sim_plan.py pairs --repo <head worktree> --base <sha> [--smoke] [--cover <id>...]
                         [--given <deckA|deckB>...]
       sim_plan.py cover --repo <head worktree> --cover <id>... [--decks <deck>...]
       sim_plan.py uncovered --repo <worktree>
"""
import argparse
import glob
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import card_coverage  # noqa: E402
import decklists  # noqa: E402

# A per-set card script: the glob card_coverage's changed-card list uses.
CARD_SCRIPT = re.compile(r"^scripts/effects/[^/]+/[^/]+\.gd$")
# Files the KAIJU planner reads that no other rule catches (the planner and
# its helpers live under scripts/bot/). The planner scores boards through the
# queries and the rules engine, so a change there can move a KAIJU plan the
# HARD bot never makes.
FULL_FILES = ("scripts/effects/effect_queries.gd", "scripts/core/rules_engine.gd")
FULL_DIRS = ("scripts/bot/",)
# Generated, so every new card or CardEffect virtual changes it: not a
# shared-engine change by itself.
GENERATED = ("scripts/effects/trigger_map.gd",)
BOT_HINT = re.compile(r"bot_")  # bot_*, get_bot_*, _bot_*
CONTROL = "tests/sim/pairs/control.txt"
DECK_LINE = re.compile(r"^\s*(\d+)\s+(\S+)")
COMMITTED_DIR = "tests/sim/decks"
OPPONENT = "@tests/sim/decks/esd02_starter.deck"
OPPONENT_ALT = "@tests/sim/decks/esd01_starter.deck"


def git(repo, *args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, check=False).stdout


def changed_files(repo, base):
    """Paths differing from base in the head tree (deleted ones left out),
    and the set of them that are untracked."""
    tracked = git(repo, "diff", "--name-only", "--diff-filter=d", base).split("\n")
    untracked = git(repo, "ls-files", "--others", "--exclude-standard").split("\n")
    files = sorted({f for f in tracked + untracked if f})
    return files, {f for f in untracked if f}


def is_card_script(path):
    return bool(CARD_SCRIPT.match(path))


def is_engine(path):
    """A shared engine file: scripts/core/ or scripts/effects/ outside the
    per-set card folders (generated files left out)."""
    if path in GENERATED or not path.endswith(".gd"):
        return False
    return path.startswith("scripts/core/") or (path.startswith("scripts/effects/") and not is_card_script(path))


def touches_bot_hint(repo, base, path, untracked):
    """Does the change to a card script add or remove a `bot_*` line? Those
    hooks are the planner's card hints (a KAIJU-only reader)."""
    if path in untracked:
        text = open(os.path.join(repo, path), encoding="utf-8", errors="replace").read()
        return bool(BOT_HINT.search(text))
    for line in git(repo, "diff", "-U0", base, "--", path).split("\n"):
        if line[:1] in "+-" and line[:3] not in ("+++", "---") and BOT_HINT.search(line):
            return True
    return False


def plan_tier(repo, base):
    files, untracked = changed_files(repo, base)
    reasons = []
    for f in files:
        if f.startswith(FULL_DIRS) or f in FULL_FILES:
            reasons.append(f)
        elif is_card_script(f) and touches_bot_hint(repo, base, f, untracked):
            reasons.append(f + " (bot_* hint)")
    if reasons:
        shown = ", ".join(reasons[:4]) + (" +%d more" % (len(reasons) - 4) if len(reasons) > 4 else "")
        return "smoke", ("%d changed file%s; the KAIJU planner reads %s: smoke runs HARD only, the nightly "
                         "sweep covers KAIJU (or run --tier full)" % (len(files), "" if len(files) == 1 else "s", shown))
    return "smoke", "%d changed file%s; no change reaches the KAIJU planner" % (len(files), "" if len(files) == 1 else "s")


def deck_counts(path):
    counts = {}
    for line in open(path, encoding="utf-8", errors="replace"):
        m = DECK_LINE.match(line)
        if m:
            counts[m.group(2)] = counts.get(m.group(2), 0) + int(m.group(1))
    return counts


def candidate_decks(repo):
    """[(spec, committed, counts)]: the committed decks first (they run on
    any machine), then the user's decklists that have no committed copy."""
    decks, seen = [], []
    for f in sorted(glob.glob(os.path.join(repo, COMMITTED_DIR, "*.deck"))):
        decks.append(("@%s/%s" % (COMMITTED_DIR, os.path.basename(f)), True, deck_counts(f)))
        seen.append(open(f, "rb").read())
    for spec, path in decklists.list_decks():
        if open(path, "rb").read() in seen:
            continue
        decks.append((spec, False, deck_counts(path)))
    return decks


def read_pairs_file(repo, rel):
    out = []
    for line in open(os.path.join(repo, rel), encoding="utf-8"):
        line = line.split("#", 1)[0].strip()
        if line:
            out.append(line)
    return out


def plan_pairs(repo, base, smoke=False, cover=(), given=()):
    """Pairs and notes for the change; `cover` ids (run_sim_diff.sh --cover)
    join the changed scripts' card ids and get a deck by the same rule. A
    `cover` id a deck of a `given` pair (run_sim_diff.sh's explicit --pair /
    --pairs-file) or of a planned control / set pair plays gets none; a
    changed script's ids always get their own pair (maintainer decision,
    hunterdurbin/godzilla-sim-issue-tracker#212: a 1-copy control deck may
    never play the card in a smoke run)."""
    files, _ = changed_files(repo, base)
    cards = [f for f in files if is_card_script(f)]
    engine = [f for f in files if is_engine(f)]
    bot = [f for f in files if f.startswith(FULL_DIRS)]
    out = [("cards", str(len(cards)))] if cards else []
    sets = set_pairs(repo, smoke, engine, bot)

    if cards or cover:
        ids_for = card_coverage.card_ids_by_script(repo)
        wanted = []  # [(card id, why)]: changed scripts' ids first, then --cover
        for path in cards:
            ids = ids_for.get(path, [])
            if not ids:
                out.append(("note", "%s names no card in scripts/cards/sets/ (no deck can play it)" % path))
            wanted += [(cid, "plays %s" % cid) for cid in ids]
        wanted += [(cid, "covers %s" % cid) for cid in cover]
        decks = candidate_decks(repo)
        running = [(spec, card_coverage.deck_ids(spec, repo))
                   for pair in list(given) + [p[1] for p in sets if p[0] == "pair"]
                   for spec in pair.split("|", 1)]
        out += deck_pairs(decks, wanted, running)
    return out + sets


def set_pairs(repo, smoke, engine, bot):
    """The pairs/*.txt pairs (and their note) a change runs: control.txt in
    smoke or for a bot change; control plus every set for an engine change
    outside smoke."""
    out = []
    if smoke:
        for pair in read_pairs_file(repo, CONTROL):
            out.append(("pair", pair, "control.txt"))
        if engine or bot:
            what = ", ".join((engine + bot)[:3]) + (" +%d more" % (len(engine + bot) - 3) if len(engine + bot) > 3 else "")
            out.append(("note", "shared engine / bot change (%s): smoke runs control only; the nightly sweep "
                                "runs every pairs/*.txt set (or add --pairs-file)" % what))
    elif engine:
        sets = sorted(glob.glob(os.path.join(repo, "tests/sim/pairs/*.txt")))
        rels = [CONTROL] + [os.path.relpath(s, repo) for s in sets if os.path.relpath(s, repo) != CONTROL]
        for rel in rels:
            for pair in read_pairs_file(repo, rel):
                out.append(("pair", pair, os.path.basename(rel)))
        out.append(("note", "shared engine change (%s): control plus every pairs/*.txt set" % ", ".join(engine[:3])
                    + (" +%d more" % (len(engine) - 3) if len(engine) > 3 else "")))
    elif bot:
        for pair in read_pairs_file(repo, CONTROL):
            out.append(("pair", pair, "control.txt"))
        out.append(("note", "bot change: control pairs"))
    return out


def deck_pairs(decks, wanted, running=()):
    """One pair per (card id, why) in `wanted` that no deck chosen so far
    plays: the committed deck first, then the most copies, then the name,
    against a starter. A `covers` id a `running` deck ([(spec, card ids)]: a
    pair already in the run) plays gets a `played` line instead; a changed
    script's (`plays`) id is never skipped for a running deck. Ids no deck
    plays end in one UNCOVERED note."""
    played = played_ids(decks)
    chosen = []  # [counts]
    uncovered = []
    out = []
    seen = set()
    for cid, why in wanted:
        if cid in seen:
            continue
        seen.add(cid)
        runs = [spec for spec, ids in running if cid in ids] if why.startswith("covers ") else []
        if runs:
            out.append(("played", cid, runs[0]))
            continue
        if any(counts.get(cid) for counts in chosen):
            continue
        if cid not in played:
            uncovered.append(cid)
            continue
        best = [d for d in decks if d[2].get(cid)]
        spec, _, counts = sorted(best, key=lambda d: (not d[1], -d[2][cid], d[0]))[0]
        chosen.append(counts)
        opp = OPPONENT_ALT if spec == OPPONENT else OPPONENT
        out.append(("pair", "%s|%s" % (spec, opp), why))
    return out + uncovered_note(uncovered)


def uncovered_note(ids):
    """The UNCOVERED note for card ids no candidate deck plays (none for none)."""
    if not ids:
        return []
    return [("note", "UNCOVERED: no deck plays %s; add a tests/sim/decks/cov_*.deck "
                     "(tests/sim/README.md § Decks) before relying on this run: it will end STATUS 2"
             % " ".join(sorted(set(ids))))]


def plan_cover(repo, cover, decks=None):
    """run_sim_diff.sh --cover's up-front check: an `unknown` line per id no
    set file declares, then the UNCOVERED note for ids no deck plays. With
    `decks` (the deck specs of the pairs that will run, read as
    card_coverage.pair_deck_ids reads them), a second note for ids none of
    those decks plays though some candidate deck does."""
    known = card_coverage.all_card_ids(repo)
    played = played_ids(candidate_decks(repo))
    out = [("unknown", cid) for cid in cover if cid not in known]
    out += uncovered_note([cid for cid in cover if cid in known and cid not in played])
    if decks is not None:
        in_run = set()
        for spec in decks:
            in_run |= card_coverage.deck_ids(spec, repo)
        missed = sorted({cid for cid in cover if cid in played and cid not in in_run})
        if missed:
            out.append(("note", "UNCOVERED: no deck of this run's pairs plays %s; add a --pair whose deck "
                                "does (or use --pairs auto) before relying on this run: it will end STATUS 2"
                        % " ".join(missed)))
    return out


def played_ids(decks):
    """Card ids at least one of `decks` (candidate_decks) plays."""
    return {cid for _spec, _committed, counts in decks for cid, n in counts.items() if n}


def uncovered_scripts(repo):
    """[(script, [card ids])] for each card script none of whose cards any
    candidate deck plays, sorted by script path. Shares plan_pairs' deck scan
    (played_ids): a changed script listed here gets its UNCOVERED note."""
    played = played_ids(candidate_decks(repo))
    out = []
    for path, ids in sorted(card_coverage.card_ids_by_script(repo).items()):
        if ids and not any(cid in played for cid in ids):
            out.append((path, ids))
    return out


def main(argv):
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("cmd", choices=("tier", "pairs", "uncovered", "cover"))
    p.add_argument("--repo", required=True)
    p.add_argument("--base", help="base commit sha (required for tier and pairs)")
    p.add_argument("--smoke", action="store_true", help="pairs: changed cards plus control only")
    p.add_argument("--cover", nargs="*", default=[],
                   help="pairs: card ids to cover like changed ones; cover: the ids to check")
    p.add_argument("--given", nargs="*", default=[],
                   help="pairs: the deckA|deckB pairs already in the run (explicit --pair / --pairs-file)")
    p.add_argument("--decks", nargs="*", default=None,
                   help="cover: the deck specs of the pairs that will run (explicit or default pairs)")
    args = p.parse_args(argv)
    if args.cmd == "cover":
        for kind, *rest in plan_cover(args.repo, args.cover, args.decks):
            print("\t".join([kind] + rest))
        return 0
    if args.cmd == "uncovered":
        for path, ids in uncovered_scripts(args.repo):
            print("\t".join([path] + ids))
        return 0
    if not args.base:
        p.error("%s needs --base" % args.cmd)
    if args.cmd == "tier":
        tier, why = plan_tier(args.repo, args.base)
        print("tier\t%s\t%s" % (tier, why))
        return 0
    for kind, *rest in plan_pairs(args.repo, args.base, args.smoke, args.cover, args.given):
        print("\t".join([kind] + rest))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
