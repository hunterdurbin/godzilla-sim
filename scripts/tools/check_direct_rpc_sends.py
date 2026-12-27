#!/usr/bin/env python3
"""A match RPC is sent through MultiplayerSync's helpers, never directly.

MultiplayerSync owns the match's RPCs and the ways to send one:
`send_to_host`, `send_to_seat`, `send_to_peers` and `send_to_peer`
(scripts/session/README.md § Sending an RPC). Each logs the send to
RpcLogger and is the one place a unit test records it. A direct
`_sync._rpc_x.rpc(...)` elsewhere hand-rolls the peer loop, goes unlogged
or unrecorded (hunterdurbin/godzilla-sim-issue-tracker#318).

Rule: outside MultiplayerSync, a script sends only the RPCs it declares
itself. In every .gd under scripts/ and scenes/ but
scripts/session/multiplayer_sync.gd (comments and strings blanked, a `\\`
continuation before a dot followed), `<x>.rpc` / `<x>.rpc_id`, called or
taken as a value (`.rpc_id.call_deferred(1)`), is flagged unless <x> is a
bare name (or `self.<name>`) of an `@rpc` func of the same file: the lobbies'
and NetworkManager's own RPCs, which live on their own nodes under their own
rules (check_rpc_sender_guard.py). So `_sync._rpc_x.rpc_id(...)`, a local
alias (`var send := _sync._rpc_x`, then `send.rpc()`) and `_sync.rpc(&"_rpc_x")`
all fail. The method named by a string is flagged too: `"rpc"` / `"rpc_id"`
in a `call` / `callv` / `call_deferred` / `Callable(` on one line.

ALLOWED names each send that can't go through a helper,
"<file>: <x>" -> the reason; none today. A stale entry fails.

tests/ is not scanned: the harness's client stands in for the board and must
reach the wire as any peer could (it sends malformed answers and RPCs that are
not its to send, which no helper is for), and branch_rpc_spike.gd is a repro
scene with a node of its own.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_direct_rpc_sends.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, blank_strings_and_comments, func_chunks, strip_comment

SYNC = "scripts/session/multiplayer_sync.gd"
SCAN_DIRS = ("scripts", "scenes")
# "<file>: <x>" -> why this send can't go through a helper.
ALLOWED = {}
RPC_LEAD_RE = re.compile(r"^@rpc\b", re.M)
_DOT = r"\s*(?:\\\s*\n\s*)?\.\s*"
# `<x>.rpc` / `<x>.rpc_id`; group 1 is <x>, a dotted name or (after a call or
# an index) its last bracket.
SEND_RE = re.compile(r"((?:[A-Za-z_]\w*%s)*[A-Za-z_]\w*|[)\]])%srpc(?:_id)?\b" % (_DOT, _DOT))
NAMED_RE = re.compile(r"\b(?:call|callv|call_deferred|Callable)\s*\(.*[\"']rpc(?:_id)?[\"']")
_SPACE_RE = re.compile(r"[\s\\]+")


def own_rpcs(text):
    """The names of the @rpc funcs a GDScript source declares."""
    return {name for name, chunk in func_chunks(text).items()
            if name and RPC_LEAD_RE.search(chunk.lead + "\n" + chunk.header)}


def sends(text):
    """(line number, <x>) per send of an RPC the source does not declare."""
    own = own_rpcs(text)
    clean = blank_strings_and_comments(text)
    found = []
    for m in SEND_RE.finditer(clean):
        target = _SPACE_RE.sub("", m.group(1))
        bare = target[len("self."):] if target.startswith("self.") else target
        # A longer expression cut at its last name: `f().x.rpc()`, `a[0].x.rpc()`.
        cut = clean[:m.start()].rstrip().endswith(".")
        if bare not in own or cut:
            found.append((clean.count("\n", 0, m.start(1)) + 1, target))
    for i, line in enumerate(text.split("\n"), 1):
        if NAMED_RE.search(strip_comment(line)):
            found.append((i, "a method named by string"))
    return sorted(found)


def self_test():
    own = '@rpc("any_peer", "call_remote", "reliable")\nfunc _rpc_own(a: int) -> void:\n\tpass\n\n\n'
    cases = {
        # another object's RPC, however it is reached
        "func f() -> void:\n\t_sync._rpc_x.rpc()\n": 1,
        "func f() -> void:\n\t_sync._rpc_x.rpc_id(1, 2)\n": 1,
        "func f() -> void:\n\tsession.sync._rpc_x.rpc_id(1)\n": 1,
        "func f() -> void:\n\tfind_sync()._rpc_x.rpc_id(1)\n": 1,
        "func f() -> void:\n\tsyncs[0]._rpc_x.rpc()\n": 1,
        'func f() -> void:\n\tget_node("S")._rpc_x.rpc()\n': 1,
        "func f() -> void:\n\t(_sync as MultiplayerSync)._rpc_x.rpc()\n": 1,
        "func f() -> void:\n\t_sync._rpc_x \\\n\t\t\t.rpc_id(1)\n": 1,
        "func f() -> void:\n\tsync._rpc_x.rpc_id.call_deferred(1)\n": 1,
        "func f() -> void:\n\t_sync._rpc_x.bind(1).rpc()\n": 1,
        "func f() -> void:\n\tvar send := _sync._rpc_x\n\tsend.rpc()\n": 1,
        'func f() -> void:\n\t_sync.rpc(&"_rpc_x")\n': 1,
        'func f() -> void:\n\t_sync.rpc_id(1, &"_rpc_x")\n': 1,
        'func f() -> void:\n\t_sync.callv(&"rpc_id", [1, &"_rpc_x"])\n': 1,
        'func f() -> void:\n\t_sync.call_deferred("rpc", "_rpc_x")\n': 1,
        "func f() -> void:\n\t_sync._rpc_x.rpc()\n\t_sync._rpc_y.rpc()\n": 2,
        # the script's own RPC, and another node's of the same name
        own + "func f() -> void:\n\t_rpc_own.rpc(1)\n\t_rpc_own.rpc_id(1, 1)\n\tself._rpc_own.rpc(1)\n": 0,
        '@rpc("any_peer") func _rpc_own() -> void: pass\nfunc f() -> void:\n\t_rpc_own.rpc()\n': 0,
        own + "func f() -> void:\n\t_sync._rpc_own.rpc(1)\n": 1,
        own + "func f() -> void:\n\tfind()._rpc_own.rpc(1)\n": 1,
        # a bare name that is no @rpc func here
        "func f() -> void:\n\t_rpc_x.rpc()\n": 1,
        # the helpers, comments, strings, annotations and lookalikes
        "func f() -> void:\n\t_sync.send_to_host(_sync._rpc_x, [1])\n\t_sync.send_to_peers(_sync._rpc_x)\n": 0,
        "## As `_sync._rpc_x.rpc()` would.\nfunc f() -> void:\n\tpass  # _sync._rpc_x.rpc()\n": 0,
        'func f() -> void:\n\tprint("_sync._rpc_x.rpc()")\n\tlog("rpc")\n': 0,
        "func f() -> void:\n\tx.rpc_name = 1\n\tx.rpcs.clear()\n": 0,
    }
    bad = ["%r -> %r" % (src, sends(src)) for src, expect in cases.items() if len(sends(src)) != expect]
    if own_rpcs(own) != {"_rpc_own"}:
        bad.append("own_rpcs: %r" % own_rpcs(own))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, dirs, files in os.walk(os.path.join(ROOT, d)):
            dirs.sort()
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT).replace(os.sep, "/")


def main():
    if not self_test():
        return 1
    found = []
    seen = set()
    for path in gd_files():
        if path == SYNC:
            continue
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        for line, target in sends(text):
            key = "%s: %s" % (path, target)
            seen.add(key)
            if key not in ALLOWED:
                found.append("%s:%d  %s" % (path, line, target))
    stale = sorted(set(ALLOWED) - seen)
    for f in found:
        print("direct RPC send  " + f)
    for key in stale:
        print("ALLOWED entry matches no send: " + key)
    if found:
        print("\nSend a match RPC through MultiplayerSync's send_to_host / send_to_seat /"
              " send_to_peers / send_to_peer (scripts/session/README.md § Sending an RPC).")
    if found or stale:
        return 1
    print("direct RPC sends: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
