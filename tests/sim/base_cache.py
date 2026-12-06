#!/usr/bin/env python3
"""Cache of run_sim_diff.sh's base-side sim logs (tests/sim/README.md
§ Base cache).

A base run's log depends only on what goes into it, so it is keyed by
every such input and replayed from the cache instead of from Godot:

  key   --base SHA --runner FILE --godot BIN --work DIR --decklist-dir DIR
        -- <runner args after `--`>
        Print the key (sha256 hex) of one base run. It hashes: FORMAT, the
        base commit, the runner script's contents (the snapshot's
        bot_simulation_runner.gd, copied into the base), the Godot binary
        (resolved path, size, mtime), the runner args (games, seed, p1/p2,
        decks, --only-game / --trace) with the run's temp dir masked, the
        contents of each deck they name (an @/abs file, or every
        <name>.deck under the decklists dir, as DecklistManager looks one up
        there; @res:// decks are in the base commit) and the env vars the
        game reads (ENV_VARS).
  has   --cache DIR --key KEY
        Exit 0 when the entry exists.
  restore --cache DIR --key KEY --work DIR --out FILE
        Write the entry to FILE with this run's temp dir put back; exit 0,
        or 1 on a miss.
  store --cache DIR --key KEY --work DIR --log FILE --want N
        Store LOG when it is a complete run (N [SimResult] lines, the
        closing [SimEffects] line, no TIMEOUT) and exit 0; else exit 1.

An entry is <KEY>.log, written to a temp file in DIR and renamed into place,
so a killed run leaves at most a .tmp.* file that no read looks at, and two
runs storing the same key concurrently each rename a complete file (the
same bytes: the run is deterministic).
Logs carry the run's temp dir (deck paths in the snapshot), so it is stored
masked (both its given and its resolved spelling) and put back on restore.
"""
import argparse
import hashlib
import os
import re
import shutil
import sys
import tempfile

# Bump when the entry layout or the key's meaning changes.
FORMAT = "1"
# Environment the game reads that changes its output (kaiju_planner.gd).
ENV_VARS = ("KAIJU_DEBUG",)
WORK_MASK = b"@SIMDIFF_WORK@"
WORK_REAL_MASK = b"@SIMDIFF_WORK_REAL@"
# DecklistManager.sanitize_filename: characters illegal in Windows names.
_ILLEGAL = re.compile(r'[\\/:*?"<>|]')


def _file_digest(path):
    try:
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()
    except OSError:
        return "missing"


def _named_deck_digests(name, decklist_dir):
    """Every <name>.deck under the decklists dir (root and any folder): the
    one DecklistManager._find_decklist_path picks is among them, so any edit
    to the deck it reads changes the key."""
    target = _ILLEGAL.sub("", name) + ".deck"
    found = []
    for root, dirs, files in os.walk(decklist_dir):
        dirs.sort()
        if target in files:
            path = os.path.join(root, target)
            found.append("%s=%s" % (os.path.relpath(path, decklist_dir), _file_digest(path)))
    return found or ["missing"]


def _deck_part(value, decklist_dir):
    if value.startswith("@res://"):
        return []  # in the base commit
    if value.startswith("@"):
        return [_file_digest(value[1:])]
    return _named_deck_digests(value, decklist_dir)


def _mask_text(text, work):
    real = os.path.realpath(work)
    if real != work:
        text = text.replace(real, WORK_REAL_MASK.decode())
    return text.replace(work, WORK_MASK.decode())


def key(args):
    godot = os.path.realpath(shutil.which(args.godot) or args.godot)
    st = os.stat(godot)
    lines = [
        "format=" + FORMAT,
        "base=" + args.base,
        "runner=" + _file_digest(args.runner),
        "godot=%s %d %d" % (godot, st.st_size, st.st_mtime_ns),
    ]
    for a in args.runner_args:
        lines.append("arg=" + _mask_text(a, args.work))
        m = re.match(r"--deck[12]=(.*)", a, re.S)
        if m:
            lines.extend("deck=" + d for d in _deck_part(m.group(1), args.decklist_dir))
    for var in ENV_VARS:
        lines.append("env %s=%s" % (var, os.environ.get(var, "")))
    print(hashlib.sha256("\n".join(lines).encode()).hexdigest())
    return 0


def _entry(cache, k):
    if not re.fullmatch(r"[0-9a-f]{64}", k):
        raise SystemExit("base_cache.py: bad key %r" % k)
    return os.path.join(cache, k + ".log")


def has(args):
    return 0 if os.path.isfile(_entry(args.cache, args.key)) else 1


def restore(args):
    try:
        with open(_entry(args.cache, args.key), "rb") as f:
            data = f.read()
    except OSError:
        return 1
    work = os.fsencode(args.work)
    data = data.replace(WORK_REAL_MASK, os.fsencode(os.path.realpath(args.work)))
    data = data.replace(WORK_MASK, work)
    with open(args.out, "wb") as f:
        f.write(data)
    return 0


def store(args):
    try:
        with open(args.log, "rb") as f:
            data = f.read()
    except OSError:
        return 1
    results = len(re.findall(rb"\[SimResult\]", data))
    if (results < args.want or not re.search(rb"(?m)^\[SimEffects\]", data)
            or re.search(rb"(?m)^TIMEOUT", data)):
        return 1
    work = os.fsencode(args.work)
    real = os.fsencode(os.path.realpath(args.work))
    if real != work:
        data = data.replace(real, WORK_REAL_MASK)
    data = data.replace(work, WORK_MASK)
    fd, tmp = tempfile.mkstemp(prefix=".tmp.", dir=args.cache)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, _entry(args.cache, args.key))
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return 0


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    k = sub.add_parser("key")
    for opt in ("--base", "--runner", "--godot", "--work", "--decklist-dir"):
        k.add_argument(opt, required=True)
    k.add_argument("runner_args", nargs=argparse.REMAINDER)
    h = sub.add_parser("has")
    r = sub.add_parser("restore")
    s = sub.add_parser("store")
    for sp in (h, r, s):
        sp.add_argument("--cache", required=True)
        sp.add_argument("--key", required=True)
    for sp in (r, s):
        sp.add_argument("--work", required=True)
    r.add_argument("--out", required=True)
    s.add_argument("--log", required=True)
    s.add_argument("--want", type=int, required=True)
    args = p.parse_args()
    if args.cmd == "key":
        if args.runner_args[:1] == ["--"]:
            args.runner_args = args.runner_args[1:]
        return key(args)
    return {"has": has, "restore": restore, "store": store}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
