#!/usr/bin/env python3
"""Coverage of the card scripts a sim diff changed (run_sim_diff.sh).

For every changed scripts/effects/<set>/*.gd it prints, per bot matchup and
pair, base -> head counts of abilities resolved ([SimEffects]) plus passive
effects applied ([SimPassives]), summed over every matchup. Which change a
script carries decides what "exercised" means:

  effect   any change outside the cases below, module-level code (a
           const, var or inner class, even between two funcs) included:
           exercised when its head total across all matchups and pairs
           is > 0. A func's annotations and the comments above it count
           as part of that func (gd_ratchet.func_chunks).
  hint     only bot hooks changed (public `bot_*` / `get_bot_*` funcs; a
           `_bot_*` helper may serve the effect too, so it is an effect
           change) or a func header only gained trailing parameters (same
           body, same tail, no inline body): its counts cannot move, so it
           is exercised when a deck of some pair runs the card (a bot only
           consults a hint for a card it holds). A pair's decks are the
           files its head runs loaded (their [SimDeck] lines); a pair none
           of whose head logs has one (every run failed before any game)
           falls back to resolving its --decks specs (decklists.py).
  inert    every changed func is a public `bot_*` hook whose body and
           lead (annotations, comments above it) are unchanged and whose
           header only appended parameters that all have
           literal defaults and names the body never mentions (#95: e.g.
           #80 adding `_effect_handler = null` to every
           bot_can_fulfill_on_enter override, which GDScript forces on
           overrides): no caller can see a difference, so it is always
           exercised, deck or not (test_effect_smoke still loads every
           script, so a signature GDScript rejects fails the unit suite).

A --cover id (run_sim_diff.sh --cover: an unchanged card the change
depends on) is exercised by presence, not resolution count (a passive such
as can_play_as_monster resolves nothing): per matchup and pair, the head
games ([SimResult] lines) whose run loaded a deck holding it (its [SimDeck]
files, main or monster deck; a run that printed none falls back to its
pair's --decks specs, per run where the hint check falls back per pair),
exercised when that total
is > 0.

--evidence <file> (run_sim_diff.sh --evidence; --pair-names: the pairs' specs
as given; --not-compared: the numbers of the pairs this tree did not finish,
left out) writes {"cards": [every changed card id], "exercised": {pair: [the
ids that pair alone exercised]}}: the Nightly Sim runs its pairs in several
jobs and judges a card over all of them (nightly_sim_plan.py verdict).

Prints the UNEXERCISED card ids (space-separated, each once) on stdout; the
tables on stderr.

Usage: card_coverage.py --repo <head worktree> --base-ref <ref>
         --group <label> <log dir> [--group ...] --pairs <n>
         --decks <deck> ... (2 per pair) --changed <path> ... [--cover <id> ...]
         [--evidence <file> --pair-names <deckA|deckB> ... [--not-compared <i> ...]]
       A deck is a run_sim_diff.sh deck spec (a decklist name, @<path>,
       @res://<path>; decklists.py resolves it as the game does).
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts", "tools"))
from gd_ratchet import func_chunks, func_signature, strip_comment  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import decklists  # noqa: E402

BOT_HOOK = re.compile(r"(?:bot_|get_bot_)")
PUBLIC_BOT_HOOK = re.compile(r"bot_")
# A param with a literal default (`h = null`, `n: int = 2`, `s := ""`): a
# default is an expression run on every call that omits it, so only a literal
# one is known to have no effect.
LITERAL_DEFAULT = re.compile(
    r"([A-Za-z_]\w*)\s*(?::\s*[\w.\[\]]+\s*)?:?=\s*"
    r"(?:null|true|false|-?\d[\w.]*|\"[^\"]*\"|'[^']*'|\[\]|\{\})$")


CARD_ID = re.compile(r'"id":\s*"([^"]+)"')
EFFECT_SCRIPT = re.compile(r'"effect_script":\s*"res://([^"]+)"')


def set_file_lines(repo):
    """Per scripts/cards/sets/card_set_*.gd file, its lines (sorted by path)."""
    for set_file in sorted(glob.glob(os.path.join(repo, "scripts/cards/sets/card_set_*.gd"))):
        with open(set_file, encoding="utf-8") as f:
            yield f.readlines()


def card_ids_by_script(repo):
    ids_for = {}
    for lines in set_file_lines(repo):
        last_id = None
        for line in lines:
            m = CARD_ID.search(line)
            if m:
                last_id = m.group(1)
            m = EFFECT_SCRIPT.search(line)
            if m and last_id:
                ids_for.setdefault(m.group(1), []).append(last_id)
    return ids_for


def all_card_ids(repo):
    """Every card id the set files declare, scripted or not."""
    return {m.group(1) for lines in set_file_lines(repo) for line in lines for m in [CARD_ID.search(line)] if m}


def counts(log):
    """Abilities + passives per card id; None when the log has no counts."""
    found = {}
    try:
        lines = open(log, encoding="utf-8", errors="replace").readlines()
    except OSError:
        return None
    for line in lines:
        for tag in ("[SimEffects]", "[SimPassives]"):
            if line.startswith(tag + " "):
                parts = line.split()[1:]
                if parts != ["unavailable"]:
                    found[tag] = {k: int(v) for k, v in (p.split("=") for p in parts)}
    if "[SimEffects]" not in found:
        return None
    total = dict(found["[SimEffects]"])
    for k, v in found.get("[SimPassives]", {}).items():
        total[k] = total.get(k, 0) + v
    return total


def split_func(chunk):
    """(prefix, params, tail, body) of a func_chunks Chunk;
    the parameter list may span lines (it continues into func_chunks' body)
    and is read with comments stripped. tail is the rest of the line after
    `)`, body the raw lines after it; None when it does not parse."""
    lines = (chunk[0] + "\n" + chunk[1]).split("\n")
    stripped = "\n".join(strip_comment(line) for line in lines)
    sig = func_signature(stripped)
    if sig is None:
        return None
    prefix, params, rest = sig
    close_line = stripped[:len(stripped) - len(rest)].count("\n")
    return prefix, params, rest.partition("\n")[0], "\n".join(lines[close_line + 1:])


def gained_params(old, new):
    """The params a func's header appended when nothing else of the func
    changed (same lead, prefix, params, tail and body; no inline body), else
    None."""
    a, b = split_func(old), split_func(new)
    if a is None or b is None or old.lead != new.lead:
        return None
    (pa, xa, ta, ba), (pb, xb, tb, bb) = a, b
    if (pa == pb and ta == tb and ba == bb and ta.strip().endswith(":")
            and len(xb) > len(xa) and xb[:len(xa)] == xa):
        return xb[len(xa):]
    return None


def inert_params(added, body):
    """Every added param has a literal default and a name the (unchanged)
    body never mentions, so it cannot shadow a member the body reads."""
    words = set(re.findall(r"\w+", body))
    for p in added:
        m = LITERAL_DEFAULT.match(p)
        if not m or m.group(1) in words:
            return False
    return True


def change_kind(base_text, head_text):
    """'effect', 'hint' or 'inert' (see the module doc) for a script's change."""
    if base_text is None:
        return "effect"  # new script
    b, h = func_chunks(base_text), func_chunks(head_text)
    kinds = set()
    for name in set(b) | set(h):
        if b.get(name) == h.get(name):
            continue
        added = gained_params(b[name], h[name]) if name in b and name in h else None
        if added is not None and PUBLIC_BOT_HOOK.match(name) and inert_params(added, split_func(h[name])[3]):
            kinds.add("inert")
        elif added is not None or BOT_HOOK.match(name):
            kinds.add("hint")
        else:
            return "effect"
    return "inert" if kinds == {"inert"} else "hint"


SIM_DECK = re.compile(r"^\[SimDeck\] p[12] (.+)$")


def deck_ids(spec, repo, dirs=None):
    """Card ids of the deck a spec names (decklists.resolve), or none."""
    return deck_file_ids(decklists.resolve(spec, repo, dirs))


def logged_deck_files(log):
    """The .deck files a runner log says it loaded: its [SimDeck] lines, all
    printed before the first game (so reading stops there)."""
    files = []
    try:
        with open(log, encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith(("[SimTurn]", "[SimResult]")):
                    break
                m = SIM_DECK.match(line.rstrip("\n"))
                if m:
                    files.append(m.group(1))
    except OSError:
        pass
    return files


def loaded_deck_ids(files, specs, repo, dirs=None):
    """Card ids of the deck files head runs loaded ([SimDeck] lines), else
    (none printed) of the pair's two --decks specs resolved as the game
    would. pair_deck_ids passes a pair's files over every matchup,
    head_deck_ids one run's."""
    ids = set()
    for path in files:
        ids |= deck_file_ids(path)
    if not files:
        for spec in specs:
            ids |= deck_ids(spec, repo, dirs)
    return ids


def _pair_specs(decks, i):
    return decks[2 * (i - 1):2 * i]


def pair_deck_ids(groups, pairs, decks, repo, dirs=None):
    """Card ids of every deck some pair ran (`pairs`: how many, or a list of
    pair numbers): per pair, the files its head logs
    (one per matchup) name, falling back to its specs only when none of them
    names any (loaded_deck_ids)."""
    ids = set()
    for i in range(1, pairs + 1) if isinstance(pairs, int) else pairs:
        files = {path for _label, gdir in groups
                 for path in logged_deck_files(os.path.join(gdir, "head%d.log" % i))}
        ids |= loaded_deck_ids(files, _pair_specs(decks, i), repo, dirs)
    return ids


def head_deck_ids(groups, pairs, decks, repo, dirs=None):
    """{(label, pair number): card ids} of the decks each head run loaded:
    its own [SimDeck] files, else its pair's specs (loaded_deck_ids). Read
    once, then shared by every --cover id (head_games_with)."""
    return {(label, i): loaded_deck_ids(logged_deck_files(os.path.join(gdir, "head%d.log" % i)),
                                         _pair_specs(decks, i), repo, dirs)
            for label, gdir in groups for i in range(1, pairs + 1)}


def head_games_with(groups, pairs, cid, run_ids):
    """[(label, [games per pair])]: the head games of each matchup and pair
    whose run loaded a deck holding `cid` (run_ids: head_deck_ids)."""
    out = []
    for label, gdir in groups:
        row = []
        for i in range(1, pairs + 1):
            has = cid in run_ids[(label, i)]
            row.append(result_count(os.path.join(gdir, "head%d.log" % i)) if has else 0)
        out.append((label, row))
    return out


def result_count(log):
    """The games a runner log finished: its [SimResult] lines."""
    try:
        with open(log, encoding="utf-8", errors="replace") as f:
            return sum(1 for line in f if line.startswith("[SimResult]"))
    except OSError:
        return 0


def deck_file_ids(path):
    """Card ids of a .deck file, or none."""
    ids = set()
    if not path:
        return ids
    try:
        for line in open(path, encoding="utf-8", errors="replace"):
            parts = line.split()
            if len(parts) >= 2 and parts[0].isdigit():
                ids.add(parts[1])
    except OSError:
        pass
    return ids


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--base-ref", required=True)
    ap.add_argument("--group", nargs=2, action="append", required=True, metavar=("LABEL", "DIR"))
    ap.add_argument("--pairs", type=int, required=True)
    ap.add_argument("--decks", nargs="*", default=[])
    ap.add_argument("--changed", nargs="*", default=[])
    ap.add_argument("--cover", nargs="*", default=[])
    ap.add_argument("--evidence")
    ap.add_argument("--pair-names", nargs="*", default=[])
    ap.add_argument("--not-compared", nargs="*", type=int, default=[])
    args = ap.parse_args(argv)

    ids_for = card_ids_by_script(args.repo)
    in_decks = pair_deck_ids(args.group, args.pairs, args.decks, args.repo)
    cols = []  # (label, [(base counts, head counts)] per pair)
    for label, gdir in args.group:
        cols.append((label, [(counts(os.path.join(gdir, "base%d.log" % i)),
                              counts(os.path.join(gdir, "head%d.log" % i)))
                             for i in range(1, args.pairs + 1)]))

    def fmt(c, cid):
        return "?" if c is None else str(c.get(cid, 0))

    head = "  ".join("%s[%d]" % (label, i + 1) for label, ps in cols for i in range(len(ps)))
    unexercised = []
    judged = []  # changed card ids
    by_pair = [set() for _ in range(args.pairs)]  # ids each pair exercised
    pair_ids = []
    if args.evidence and args.changed:
        pair_ids = [pair_deck_ids(args.group, [i], args.decks, args.repo) for i in range(1, args.pairs + 1)]
    if args.cover:
        print("Covered cards (--cover; head games with the card in either deck): %s  total" % head,
              file=sys.stderr)
        run_ids = head_deck_ids(args.group, args.pairs, args.decks, args.repo)
        for cid in args.cover:
            cells = [n for _label, row in head_games_with(args.group, args.pairs, cid, run_ids) for n in row]
            total = sum(cells)
            print("  %-12s %s  %d%s" % (cid, "  ".join(str(n) for n in cells), total,
                                        "" if total else "  UNEXERCISED: in no head game's deck"), file=sys.stderr)
            if not total:
                unexercised.append(cid)
    if args.changed:
        print("Changed card scripts (abilities resolved + passive effects applied, base->head): %s  total"
              % head, file=sys.stderr)
    for path in args.changed:
        try:
            base_text = subprocess.run(["git", "-C", args.repo, "show", "%s:%s" % (args.base_ref, path)],
                                       capture_output=True, text=True, check=True).stdout
        except subprocess.CalledProcessError:
            base_text = None
        try:
            head_text = open(os.path.join(args.repo, path), encoding="utf-8").read()
        except OSError:
            continue  # deleted script
        kind = change_kind(base_text, head_text)
        for cid in ids_for.get(path, [os.path.basename(path)]):
            cells, base_total, head_total = [], 0, 0
            for _label, ps in cols:
                for b, h in ps:
                    cells.append("%s->%s" % (fmt(b, cid), fmt(h, cid)))
                    base_total += (b or {}).get(cid, 0)
                    head_total += (h or {}).get(cid, 0)
            if kind == "inert":
                ok = True
                note = "  inert: bot_* hook only gained defaulted params"
            elif kind == "hint":
                ok = cid in in_decks
                note = "  hint-only: %s" % ("in a pair's deck" if ok else "in NO pair's deck")
            else:
                ok = head_total > 0
                note = ""
            judged.append(cid)
            for i, ran in enumerate(by_pair):
                if args.evidence and (kind == "inert" or (kind == "hint" and cid in pair_ids[i])
                                      or (kind == "effect" and any((ps[i][1] or {}).get(cid, 0) for _l, ps in cols))):
                    ran.add(cid)
            flag = "" if ok else "  UNEXERCISED"
            print("  %-12s %s  %d->%d%s%s" % (cid, "  ".join(cells), base_total, head_total, note, flag),
                  file=sys.stderr)
            if not ok:
                unexercised.append(cid)
    if args.evidence:
        exercised = {}
        for i, (name, ran) in enumerate(zip(args.pair_names, by_pair), 1):
            if i in args.not_compared:
                continue
            exercised[name] = sorted(ran | set(exercised.get(name, [])))
        with open(args.evidence, "w", encoding="utf-8") as f:
            json.dump({"cards": list(dict.fromkeys(judged)), "exercised": exercised}, f)
    print(" ".join(dict.fromkeys(unexercised)))  # once each, in order
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
