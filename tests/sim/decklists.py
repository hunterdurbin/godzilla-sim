#!/usr/bin/env python3
"""Deck name -> .deck file, as the game resolves it: the one resolver of the
sim tools (card_coverage.py, base_cache.py, decks_with_cards.sh,
run_sim_diff.sh; tests/sim/README.md § Decks).

A deck spec is what run_sim_diff.sh / the runner's --deck1= take:
  @res://<path>   a file in the repo (the runner's res://)
  @/abs/path      that file
  @<path>         a file relative to the repo
  <name>          a decklist: <sanitized name>.deck in the decklists dir,
                  root first, then the alphabetically-first folder
                  (DecklistManager.sanitize_filename / _find_decklist_path).

Named decks are looked up in the dir Godot reads (user://decklists) and then
$SIM_DECKLIST_DIR when set (decks kept elsewhere, or a test's fixtures).

  dirs                    print the search dirs, one per line
  resolve [--repo R] SPEC print the file SPEC names; exit 1 when none
  list                    print "<spec>\\t<file>" for every .deck in the
                          search dirs; <spec> is the name when it resolves to
                          that file, else @<file> (a same-name deck shadows it)
"""
import argparse
import os
import sys

APP_NAME = "Unofficial Godzilla Sim"  # project.godot config/name
REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
DECK_EXT = ".deck"
# DecklistManager.sanitize_filename: characters illegal in Windows names and
# what it writes for each (scripts/tools/check_sim_decklists.py pins this).
SANITIZE = {"\\": "_", "/": "_", ":": "-", "*": "_", "?": "_", '"': "'",
            "<": "_", ">": "_", "|": "_"}


def sanitize_filename(name):
    return "".join(SANITIZE.get(c, c) for c in name)


def user_dir(env=None):
    """The decklists dir Godot reads (user://decklists) on macOS / Linux."""
    env = os.environ if env is None else env
    home = env.get("HOME", os.path.expanduser("~"))
    mac = os.path.join(home, "Library", "Application Support", "Godot", "app_userdata", APP_NAME, "decklists")
    if os.path.isdir(mac):
        return mac
    data = env.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")
    return os.path.join(data, "godot", "app_userdata", APP_NAME, "decklists")


def search_dirs(env=None):
    """Where named decks are looked up: Godot's dir, then $SIM_DECKLIST_DIR."""
    env = os.environ if env is None else env
    dirs = [user_dir(env)]
    extra = env.get("SIM_DECKLIST_DIR", "")
    if extra and extra not in dirs:
        dirs.append(extra)
    return dirs


def named_matches(name, decklist_dir):
    """Every <sanitized name>.deck under the dir (root and any folder), in
    os.walk order with folders sorted. DecklistManager reads one of them
    (find_named), so a digest of all of them changes with that one."""
    target = sanitize_filename(name) + DECK_EXT
    found = []
    for root, dirs, files in os.walk(decklist_dir):
        dirs.sort()
        if target in files:
            found.append(os.path.join(root, target))
    return found


def find_named(name, decklist_dir):
    """The file DecklistManager._find_decklist_path picks in one dir: root,
    else the first matching folder in sorted relative-path order."""
    matches = named_matches(name, decklist_dir)
    if not matches:
        return None
    return min(matches, key=lambda p: (os.path.dirname(os.path.relpath(p, decklist_dir)) != "",
                                       os.path.dirname(os.path.relpath(p, decklist_dir))))


def resolve(spec, repo=REPO, dirs=None):
    """The .deck file a deck spec names (module docstring), or None."""
    if not spec:
        return None
    if spec.startswith("@"):
        path = spec[1:]
        if path.startswith("res://"):
            path = path[len("res://"):]
        return os.path.join(repo, path)  # an absolute path stays as it is
    for d in search_dirs() if dirs is None else dirs:
        path = find_named(spec, d)
        if path:
            return path
    return None


def list_decks(dirs=None):
    """(spec, file) for every .deck in the search dirs."""
    dirs = search_dirs() if dirs is None else dirs
    out = []
    for d in dirs:
        for root, sub, files in os.walk(d):
            sub.sort()
            for f in sorted(files):
                if f.endswith(DECK_EXT):
                    path = os.path.join(root, f)
                    name = f[:-len(DECK_EXT)]
                    out.append((name if resolve(name, dirs=dirs) == path else "@" + path, path))
    return out


def main(argv):
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("dirs")
    r = sub.add_parser("resolve")
    r.add_argument("--repo", default=REPO)
    r.add_argument("spec")
    sub.add_parser("list")
    args = p.parse_args(argv)
    if args.cmd == "dirs":
        for d in search_dirs():
            print(d)
        return 0
    if args.cmd == "resolve":
        path = resolve(args.spec, args.repo)
        if path is None:
            return 1
        print(path)
        return 0
    for spec, path in list_decks():
        print("%s\t%s" % (spec, path))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
