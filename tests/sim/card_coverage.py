#!/usr/bin/env python3
"""Coverage of the card scripts a sim diff changed (run_sim_diff.sh).

For every changed scripts/effects/<set>/*.gd it prints, per bot matchup and
pair, base -> head counts of abilities resolved ([SimEffects]) plus passive
effects applied ([SimPassives]), summed over every matchup. Which change a
script carries decides what "exercised" means:

  effect   any change outside the cases below: exercised when its head
           total across all matchups and pairs is > 0.
  hint     only bot hooks changed (public `bot_*` / `get_bot_*` funcs; a
           `_bot_*` helper may serve the effect too, so it is an effect
           change) or a func header only gained trailing parameters (same
           body, same tail, no inline body): its counts cannot move, so it
           is exercised when a deck of some pair runs the card (a bot only
           consults a hint for a card it holds).
  inert    every changed func is a public `bot_*` hook whose body is
           unchanged and whose header only appended parameters that all have
           defaults (#95: e.g. #80 adding `_effect_handler = null` to every
           bot_can_fulfill_on_enter override, which GDScript forces on
           overrides): no caller can see a difference, so it is always
           exercised, deck or not.

Prints the UNEXERCISED card ids (space-separated) on stdout; the table on
stderr.

Usage: card_coverage.py --repo <head worktree> --base-ref <ref>
         --group <label> <log dir> [--group ...] --pairs <n>
         --decks <deck> ... (2 per pair) --changed <path> ...
       A deck is a run_sim_diff.sh deck spec (a decklist name, @<path>,
       @res://<path>; decklists.py resolves it as the game does).
"""
import argparse
import glob
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts", "tools"))
from gd_ratchet import FUNC_RE, func_chunks, paren_body, split_top_level  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import decklists  # noqa: E402

BOT_HOOK = re.compile(r"(?:bot_|get_bot_)")
PUBLIC_BOT_HOOK = re.compile(r"bot_")


def card_ids_by_script(repo):
    ids_for = {}
    for set_file in sorted(glob.glob(os.path.join(repo, "scripts/cards/sets/card_set_*.gd"))):
        last_id = None
        for line in open(set_file, encoding="utf-8"):
            m = re.search(r'"id":\s*"([^"]+)"', line)
            if m:
                last_id = m.group(1)
            m = re.search(r'"effect_script":\s*"res://([^"]+)"', line)
            if m and last_id:
                ids_for.setdefault(m.group(1), []).append(last_id)
    return ids_for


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
    """(prefix, params, tail, body) of a func_chunks (header, body) chunk;
    the parameter list may span lines (it continues into func_chunks' body).
    tail is the rest of the line after `)`; None when it does not parse."""
    header, body = chunk
    m = FUNC_RE.match(header)
    if not m:
        return None
    parsed = paren_body(header + "\n" + body, m.end() - 1)
    if parsed is None:
        return None
    inside, rest = parsed
    tail, _, after = rest.partition("\n")
    return header[:m.end() - 1], split_top_level(inside), tail, after


def gained_params(old, new):
    """The params a func's header appended when nothing else of the func
    changed (same prefix, params, tail and body; no inline body), else None."""
    a, b = split_func(old), split_func(new)
    if a is None or b is None:
        return None
    (pa, xa, ta, ba), (pb, xb, tb, bb) = a, b
    if (pa == pb and ta == tb and ba == bb and ta.strip().endswith(":")
            and len(xb) > len(xa) and xb[:len(xa)] == xa):
        return xb[len(xa):]
    return None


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
        if added is not None and PUBLIC_BOT_HOOK.match(name) and all("=" in p for p in added):
            kinds.add("inert")
        elif added is not None or BOT_HOOK.match(name):
            kinds.add("hint")
        else:
            return "effect"
    return "inert" if kinds == {"inert"} else "hint"


def deck_ids(spec, repo, dirs=None):
    """Card ids of the deck a spec names (decklists.resolve), or none."""
    ids = set()
    path = decklists.resolve(spec, repo, dirs)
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
    args = ap.parse_args(argv)

    ids_for = card_ids_by_script(args.repo)
    in_decks = set()
    for d in args.decks:
        in_decks |= deck_ids(d, args.repo)
    cols = []  # (label, [(base counts, head counts)] per pair)
    for label, gdir in args.group:
        cols.append((label, [(counts(os.path.join(gdir, "base%d.log" % i)),
                              counts(os.path.join(gdir, "head%d.log" % i)))
                             for i in range(1, args.pairs + 1)]))

    def fmt(c, cid):
        return "?" if c is None else str(c.get(cid, 0))

    head = "  ".join("%s[%d]" % (label, i + 1) for label, ps in cols for i in range(len(ps)))
    print("Changed card scripts (abilities resolved + passive effects applied, base->head): %s  total"
          % head, file=sys.stderr)
    unexercised = []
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
            flag = "" if ok else "  UNEXERCISED"
            print("  %-12s %s  %d->%d%s%s" % (cid, "  ".join(cells), base_total, head_total, note, flag),
                  file=sys.stderr)
            if not ok:
                unexercised.append(cid)
    print(" ".join(unexercised))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
