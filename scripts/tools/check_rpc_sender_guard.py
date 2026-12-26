#!/usr/bin/env python3
"""Every @rpc handler checks who sent it
(hunterdurbin/godzilla-sim-issue-tracker#204).

Every handler is `@rpc("any_peer", ...)`, so Godot lets any peer call it,
and the dedicated server relays one client's RPC to the other under the
original sender's peer id: a client seated there hears its opponent's RPCs
on every node of its tree. So every @rpc handler under scripts/ and scenes/
must say who may send it.

In scripts/session/multiplayer_sync.gd (the match's RPCs) each handler is
one of three kinds:

- client-side authority (host -> client): its first statement, after any
  `RpcLogger.log_receive(...)`, is
  `if not _from_authority(&"<its own name>"): return` (the host or server
  only, RpcSenderGuard; also drops the RPC on the host);
- host-side (client -> host): its first statement, after any
  `RpcLogger.log_receive(...)`, is `if not net.is_host()...: return`, and
  its body resolves the sender (`_sender_seat()`, `_pending_matches(` or
  `_remote_sender_id()`);
- peer-to-peer: named in PEER_TO_PEER with the reason its client side is
  open; its host side must still resolve `_sender_seat()`.

Anywhere else (NetworkManager, the lobbies) a handler's first statement is
`if not [NetworkManager.]from_authority(&"<its own name>"): return`, or it is
named in OTHER_HANDLERS ("<file>:<handler>") with the reason it needs none.

Anything else fails, as do a PEER_TO_PEER / OTHER_HANDLERS entry with no
handler and a guard naming another handler (its warning would name the
wrong RPC).

Usage: python3 scripts/tools/check_rpc_sender_guard.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, func_chunks, statements

SYNC = "scripts/session/multiplayer_sync.gd"
SCAN_DIRS = ("scripts", "scenes")
# MultiplayerSync handlers either side may send, each with why a client
# takes them from a sender other than the host: the opponent's own, relayed
# by the dedicated server (Head-to-head: a client's one other peer is its
# opponent).
PEER_TO_PEER = {
    "_rpc_receive_chat": "the opponent's chat line; the seat argument is not trusted",
    "_rpc_rematch_requested": "the opponent asked for a rematch (display only)",
    "_rpc_rematch_with_deck": "the opponent asked with a changed deck (display only)",
    "_rpc_rematch_declined": "the opponent declined the rematch (display only)",
}
_DECK_TO_HOST = ("client -> host, LAN / WebSocket relay only: gated on NetworkManager.is_host(), "
                 "whose one peer is its client; on the dedicated server no client is a host")
# Handlers outside MultiplayerSync that need no guard, each with the reason.
OTHER_HANDLERS = {
    "scenes/lobby/lan_lobby.gd:_rpc_send_deck_data": _DECK_TO_HOST,
    "scenes/lobby/online_lobby.gd:_rpc_send_deck_data": _DECK_TO_HOST,
    "scenes/lobby/public_lobby.gd:_rpc_send_deck_data": _DECK_TO_HOST,
}
RPC_RE = re.compile(r"^@rpc\(", re.M)
LOG_RE = re.compile(r"^RpcLogger\.log_receive\(")
SYNC_GUARD_RE = re.compile(r'^if not _from_authority\(&?"(\w+)"\)\s*:\s*return$')
OTHER_GUARD_RE = re.compile(r'^if not (?:NetworkManager\.)?from_authority\(&?"(\w+)"\)\s*:\s*return$')
HOST_GATE_RE = re.compile(r"^if not net\.is_host\(\)[^:]*:\s*return$")
SENDER_RE = re.compile(r"\b_sender_seat\(\)|\b_pending_matches\(|\b_remote_sender_id\(\)")


def first_statement(body_lines):
    """The handler's first statement past its RpcLogger receive line(s),
    with a one-line `if ...:` and the `return` under it joined."""
    stmts = [s for s in statements(body_lines) if not LOG_RE.match(s)]
    if not stmts:
        return ""
    if stmts[0].endswith(":") and len(stmts) > 1:
        return stmts[0] + " " + stmts[1]
    return stmts[0]


def handlers(text):
    """(name, chunk) per @rpc handler of a GDScript source."""
    for name, chunk in func_chunks(text).items():
        if name and RPC_RE.search(chunk.lead):
            yield name, chunk


def _wrong_name(guard):
    return '%s names "%s", not this handler' % (guard.group(0).split("(")[0][len("if not "):], guard.group(1))


def sync_violations(text):
    """(handler, problem) per MultiplayerSync handler that checks no sender,
    plus stale PEER_TO_PEER entries (handler "")."""
    found = []
    seen = set()
    for name, chunk in handlers(text):
        seen.add(name)
        first = first_statement(chunk.body.split("\n"))
        guard = SYNC_GUARD_RE.match(first)
        if name in PEER_TO_PEER:
            if "_sender_seat()" not in chunk.body:
                found.append((name, "peer-to-peer handler: its host side must resolve _sender_seat()"))
        elif guard:
            if guard.group(1) != name:
                found.append((name, _wrong_name(guard)))
        elif HOST_GATE_RE.match(first):
            if not SENDER_RE.search(chunk.body):
                found.append((name, "host-side handler never resolves its sender "
                               "(_sender_seat / _pending_matches / _remote_sender_id)"))
        else:
            found.append((name, "no sender check: start with "
                          '`if not _from_authority(&"%s"): return` (host -> client), '
                          "`if not net.is_host(): return` (client -> host), "
                          "or list it in PEER_TO_PEER" % name))
    for name in sorted(PEER_TO_PEER):
        if name not in seen:
            found.append(("", "PEER_TO_PEER entry %s has no @rpc handler" % name))
    return found


def other_violations(path, text):
    """(handler, problem) per handler outside MultiplayerSync with neither
    the guard nor an OTHER_HANDLERS entry; and the keys it saw."""
    found = []
    seen = set()
    for name, chunk in handlers(text):
        key = "%s:%s" % (path, name)
        seen.add(key)
        if key in OTHER_HANDLERS:
            continue
        guard = OTHER_GUARD_RE.match(first_statement(chunk.body.split("\n")))
        if not guard:
            found.append((name, "no sender check: start with "
                          '`if not NetworkManager.from_authority(&"%s"): return` (host -> client), '
                          "or list it in OTHER_HANDLERS with its reason" % name))
        elif guard.group(1) != name:
            found.append((name, _wrong_name(guard)))
    return found, seen


def self_test():
    head = '@rpc("any_peer", "call_remote", "reliable")\n'
    cases = {
        # client-side authority, guarded
        head + 'func _rpc_a() -> void:\n\tRpcLogger.log_receive("a", 0)\n'
        '\tif not _from_authority(&"_rpc_a"):\n\t\treturn\n\tclient_board.x()\n': 0,
        head + 'func _rpc_a() -> void:\n\tif not _from_authority("_rpc_a"): return\n\tx()\n': 0,
        # the old direction gate alone trusts any sender
        head + 'func _rpc_a() -> void:\n\tRpcLogger.log_receive("a", 0)\n'
        '\tif net.is_host():\n\t\treturn\n\tclient_board.x()\n': 1,
        # no gate at all
        head + 'func _rpc_a(c: String) -> void:\n\tvar r = get_node("x")\n\tr.set(c)\n': 1,
        # the guard below other work
        head + 'func _rpc_a() -> void:\n\tclient_board.x()\n'
        '\tif not _from_authority(&"_rpc_a"):\n\t\treturn\n': 1,
        # the guard naming another handler
        head + 'func _rpc_a() -> void:\n\tif not _from_authority(&"_rpc_b"):\n\t\treturn\n': 1,
        # host-side, seat-checked
        head + 'func _rpc_h() -> void:\n\tRpcLogger.log_receive("h", 0)\n'
        '\tif not net.is_host():\n\t\treturn\n\tvar seat := _sender_seat()\n': 0,
        head + 'func _rpc_h() -> void:\n\tif not net.is_host() or not _session.turn_manager:\n'
        '\t\treturn\n\tif not _pending_matches("h"):\n\t\treturn\n': 0,
        # host-side, sender never resolved
        head + 'func _rpc_h() -> void:\n\tif not net.is_host():\n\t\treturn\n\tdo_it()\n': 1,
        # a plain func is no handler
        'func _helper() -> void:\n\tclient_board.x()\n': 0,
    }
    bad = []
    for src, expect in cases.items():
        got = [v for v in sync_violations(src) if v[0]]
        if len(got) != expect:
            bad.append("%r -> %r" % (src, got))
    # peer-to-peer: open client side, seat-checked host side
    p2p = head + ('func _rpc_receive_chat(_s: int, t: String) -> void:\n'
                  '\tif not net.is_host():\n\t\tclient_board.receive_chat(t)\n\t\treturn\n'
                  '\tvar seat := _sender_seat()\n')
    if [v for v in sync_violations(p2p) if v[0]]:
        bad.append("peer-to-peer chat flagged")
    p2p_open = head + 'func _rpc_receive_chat(_s: int, t: String) -> void:\n\tclient_board.receive_chat(t)\n'
    if not [v for v in sync_violations(p2p_open) if v[0]]:
        bad.append("peer-to-peer handler with no host seat check passed")
    if len([v for v in sync_violations("") if not v[0]]) != len(PEER_TO_PEER):
        bad.append("stale PEER_TO_PEER entries not reported")
    # outside MultiplayerSync
    other = {
        head + 'func _rpc_s() -> void:\n\tif not from_authority(&"_rpc_s"):\n\t\treturn\n\tgo()\n': 0,
        head + 'func _rpc_s() -> void:\n\t# why\n\tif not NetworkManager.from_authority(&"_rpc_s"):\n'
        '\t\treturn\n\tgo()\n': 0,
        head + 'func _rpc_s() -> void:\n\tif NetworkManager.is_host():\n\t\treturn\n\tgo()\n': 1,
        head + 'func _rpc_s() -> void:\n\tif not from_authority(&"_rpc_t"):\n\t\treturn\n': 1,
        head + 'func _rpc_send_deck_data(p: String) -> void:\n\tif not NetworkManager.is_host():\n'
        '\t\treturn\n': 0,
    }
    for src, expect in other.items():
        got, _seen = other_violations("scenes/lobby/lan_lobby.gd", src)
        if len(got) != expect:
            bad.append("other %r -> %r" % (src, got))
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
    count = 0
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        if not RPC_RE.search(text):
            continue
        count += len(RPC_RE.findall(text))
        if path == SYNC:
            hits = sync_violations(text)
        else:
            hits, keys = other_violations(path, text)
            seen |= keys
        found.extend((path, name, problem) for name, problem in hits)
    for key in sorted(OTHER_HANDLERS):
        if key not in seen:
            found.append(("", "", "OTHER_HANDLERS entry %s has no @rpc handler" % key))
    for path, name, problem in found:
        print("%s%s%s" % (path + ": " if path else "", name + ": " if name else "", problem))
    if found:
        print("\nA client takes a host -> client RPC only from the host or server, the host"
              " a client's only with its seat (scripts/session/README.md § The board ports, Who may send it).")
        return 1
    print("rpc sender guard: OK (%d handlers, %d peer-to-peer, %d exempt)" % (
        count, len(PEER_TO_PEER), len(OTHER_HANDLERS)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
