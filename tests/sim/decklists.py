#!/usr/bin/env python3
"""Deck name -> .deck file, as the game resolves it: the one resolver of the
sim tools that need a deck before (or without) a run: base_cache.py's key,
decks_with_cards.sh, and card_coverage.py for a pair whose runs printed no
[SimDeck] line (tests/sim/README.md § Decks).

A deck spec is what run_sim_diff.sh / the runner's --deck1= take:
  @res://<path>   a file in the repo (the runner's res://)
  @/abs/path      that file
  @<path>         a file relative to the repo
  <name>          a decklist: <sanitized name>.deck in the decklists dir,
                  root first, then the alphabetically-first folder
                  (DecklistManager.sanitize_filename / _find_decklist_path:
                  a file_exists per folder, so the filesystem's case rules
                  apply; hidden folders are not listed, so not searched).

The search dirs are the dir Godot reads (user://decklists), then
$SIM_DECKLIST_DIR when set (decks kept elsewhere, or a test's fixtures). A
name resolves in Godot's dir only, as in the game: the runner never reads
$SIM_DECKLIST_DIR, so a deck kept there is named by its @/abs/path.

  dirs                    print the search dirs, one per line
  resolve [--repo R] SPEC print the file SPEC names; exit 1 when none
  list                    print "<spec>\\t<file>" for every .deck in the
                          search dirs; <spec> is the name when the game reads
                          that file under it (resolve), else @<file>: a deck
                          only in $SIM_DECKLIST_DIR, a shadowed same-name one,
                          or a file whose name sanitize_filename changes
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
    """The dirs scanned for decks (list, the base-cache key): Godot's dir,
    then $SIM_DECKLIST_DIR. Names resolve in the first one only (resolve)."""
    env = os.environ if env is None else env
    dirs = [user_dir(env)]
    extra = env.get("SIM_DECKLIST_DIR", "")
    if extra and os.path.realpath(extra) != os.path.realpath(dirs[0]):
        dirs.append(extra)
    return dirs


def _folders(decklist_dir):
    """The dir and its folders, in os.walk order with folders sorted; hidden
    folders skipped (Godot's DirAccess does not list them)."""
    for root, dirs, _files in os.walk(decklist_dir):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        yield root


def _order(path, decklist_dir):
    """DecklistManager's preference: root, then folders by relative path."""
    folder = os.path.dirname(os.path.relpath(path, decklist_dir))
    return (folder != "", folder)


def named_matches(name, decklist_dir):
    """Every <sanitized name>.deck under the dir (root and any folder), in
    os.walk order with folders sorted. DecklistManager reads one of them
    (find_named), so a digest of all of them changes with that one."""
    target = sanitize_filename(name) + DECK_EXT
    return [os.path.join(root, target) for root in _folders(decklist_dir)
            if os.path.isfile(os.path.join(root, target))]


def find_named(name, decklist_dir):
    """The file DecklistManager._find_decklist_path picks in one dir: root,
    else the first matching folder in sorted relative-path order."""
    matches = named_matches(name, decklist_dir)
    return min(matches, key=lambda p: _order(p, decklist_dir)) if matches else None


def resolve(spec, repo=REPO, dirs=None):
    """The .deck file a deck spec names (module docstring), or None. A name
    resolves in the first dir only (Godot's, by default), as the runner's
    DecklistManager lookup does."""
    if not spec:
        return None
    if spec.startswith("@"):
        path = spec[1:]
        if path.startswith("res://"):
            path = path[len("res://"):]
        return os.path.join(repo, path)  # an absolute path stays as it is
    dirs = search_dirs() if dirs is None else dirs
    return find_named(spec, dirs[0]) if dirs else None


def list_decks(dirs=None):
    """(spec, file) for every .deck in the search dirs: the deck name when
    resolve() reads that file under it, else @<file> (a name would read
    another file, or none and go [SimFatal])."""
    dirs = search_dirs() if dirs is None else dirs
    files = []  # (name, file) for every .deck, in dir then walk order
    for d in dirs:
        for root in _folders(d):
            for f in sorted(os.listdir(root)):
                path = os.path.join(root, f)
                if f.endswith(DECK_EXT) and os.path.isfile(path):
                    files.append((f[:-len(DECK_EXT)], path))
    return [(name if resolve(name, dirs=dirs) == path else "@" + path, path) for name, path in files]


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
