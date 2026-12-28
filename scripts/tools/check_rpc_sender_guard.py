#!/usr/bin/env python3
"""Every @rpc handler checks who sent it
(hunterdurbin/godzilla-sim-issue-tracker#204).

Every handler is `@rpc("any_peer", ...)`, so Godot lets any peer call it,
and the dedicated server relays one client's RPC to the other under the
original sender's peer id: a client seated there hears its opponent's RPCs
on every node of its tree. So every @rpc handler under scripts/ and scenes/
must say who may send it. tests/ is not scanned (the harness's historical
spike_sync.gd RPC is a repro scene, never in a game).

In scripts/session/multiplayer_sync.gd (the match's RPCs) each handler is
one of three kinds:

- client-side authority (host -> client): its first statement, after any
  `RpcLogger.log_receive(...)`, is
  `if not _from_authority(&"<its own name>"): return` (the host or server
  only, RpcSenderGuard; also drops the RPC on the host);
- host-side (client -> host): its first statement, after any
  `RpcLogger.log_receive(...)`, is `if not net.is_host()...: return`, and
  it resolves the sender's seat (`_sender_seat()`);
- peer-to-peer: named in PEER_TO_PEER with the reason its client side is
  open; its host side must still resolve `_sender_seat()`.

Anywhere else (NetworkManager, the lobbies) a handler's first statement is
`if not [NetworkManager.]from_host_only(&"<its own name>"): return` (host ->
client), or, for a handler in TWO_WAY, `if not
[NetworkManager.]from_authority(&"<its own name>"): return`, or, for one in
TO_HOST (client -> host), `if not
[NetworkManager.]from_seated_client(&"<its own name>"): return`; or it is named in
OTHER_HANDLERS ("<file>:<handler>") with the reason it needs none, and its
first statement is still `if not NetworkManager.is_host(): return`.

Statements are read with comments stripped. Anything else fails, as do a
PEER_TO_PEER / TWO_WAY / TO_HOST / OTHER_HANDLERS entry with no handler, a guard
naming another handler (its warning would name the wrong RPC), and an
`@rpc(` line in a file that is not attached to a func this check read.

Usage: python3 scripts/tools/check_rpc_sender_guard.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, func_chunks, statements, strip_comment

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
# Handlers outside MultiplayerSync both sides send: the host takes its
# client's, a client only the host's (from_authority, not from_host_only).
TWO_WAY = {
    "scripts/net/network_manager.gd:_rpc_exchange_version": "each side sends its version on connect",
    "scripts/net/network_manager.gd:_rpc_peer_leaving": "either side announces it is leaving",
}
# Handlers outside MultiplayerSync the host takes from its seated client only
# (from_seated_client).
TO_HOST = {
    "scripts/net/network_manager.gd:_rpc_board_ready": "the client's board is ready for the match",
}
_DECK_TO_HOST = ("client -> host, LAN / WebSocket relay only: gated on NetworkManager.is_host(), "
                 "whose one peer is its client; on the dedicated server no client is a host")
# Handlers outside MultiplayerSync that need no guard, each with the reason.
OTHER_HANDLERS = {
    "scenes/lobby/lobby_decks.gd:_rpc_send_deck_data": _DECK_TO_HOST,
}
RPC_LEAD_RE = re.compile(r"^@rpc\(", re.M)
RPC_LINE_RE = re.compile(r"^\s*@rpc\(")
LOG_RE = re.compile(r"^RpcLogger\.log_receive\(")
SYNC_GUARD_RE = re.compile(r'^if not (_from_authority)\(&?"(\w+)"\)\s*:\s*return$')
OTHER_GUARD_RE = re.compile(r'^if not (?:NetworkManager\.)?(from_host_only|from_authority|from_seated_client)\(&?"(\w+)"\)\s*:\s*return$')
HOST_GATE_RE = re.compile(r"^if not net\.is_host\(\)[^:]*:\s*return$")
EXEMPT_GATE_RE = re.compile(r"^if not NetworkManager\.is_host\(\)\s*:\s*return$")
SEAT_RE = re.compile(r"\b_sender_seat\(\)")


def body_statements(chunk):
    """The handler's statements, comments stripped."""
    return statements(chunk.body.split("\n"))


def first_statement(stmts):
    """The first statement past the RpcLogger receive line(s), with a
    one-line `if ...:` and the `return` under it joined."""
    stmts = [s for s in stmts if not LOG_RE.match(s)]
    if not stmts:
        return ""
    if stmts[0].endswith(":") and len(stmts) > 1:
        return stmts[0] + " " + stmts[1]
    return stmts[0]


def handlers(text):
    """(name, chunk) per @rpc handler of a GDScript source."""
    for name, chunk in func_chunks(text).items():
        if name and RPC_LEAD_RE.search(chunk.lead):
            yield name, chunk


def rpc_line_count(text):
    """`@rpc(` annotation lines outside comments."""
    return sum(1 for line in text.split("\n") if RPC_LINE_RE.match(strip_comment(line)))


def _wrong_name(guard):
    return '%s names "%s", not this handler' % (guard.group(1), guard.group(2))


def sync_violations(text):
    """(handler, problem) per MultiplayerSync handler that checks no sender,
    plus stale PEER_TO_PEER entries (handler "")."""
    found = []
    seen = set()
    for name, chunk in handlers(text):
        seen.add(name)
        stmts = body_statements(chunk)
        code = "\n".join(stmts)
        first = first_statement(stmts)
        guard = SYNC_GUARD_RE.match(first)
        if name in PEER_TO_PEER:
            if "_sender_seat()" not in code:
                found.append((name, "peer-to-peer handler: its host side must resolve _sender_seat()"))
        elif guard:
            if guard.group(2) != name:
                found.append((name, _wrong_name(guard)))
        elif HOST_GATE_RE.match(first):
            if not SEAT_RE.search(code):
                found.append((name, "host-side handler never resolves the sender's seat "
                               "(_sender_seat())"))
        else:
            found.append((name, "no sender check: start with "
                          '`if not _from_authority(&"%s"): return` (host -> client), '
                          "`if not net.is_host(): return` (client -> host), "
                          "or list it in PEER_TO_PEER" % name))
    for name in sorted(PEER_TO_PEER):
        if name not in seen:
            found.append(("", "PEER_TO_PEER entry %s has no @rpc handler" % name))
    return found + _reconcile(text, len(seen))


def other_violations(path, text):
    """(handler, problem) per handler outside MultiplayerSync with the wrong
    or no guard; and the keys it saw."""
    found = []
    seen = set()
    for name, chunk in handlers(text):
        key = "%s:%s" % (path, name)
        seen.add(key)
        first = first_statement(body_statements(chunk))
        if key in OTHER_HANDLERS:
            if not EXEMPT_GATE_RE.match(first):
                found.append((name, "exempt handler lost its `if not NetworkManager.is_host(): return` "
                              "first statement"))
            continue
        guard = OTHER_GUARD_RE.match(first)
        kind, want = "host -> client", "from_host_only"
        if key in TWO_WAY:
            kind, want = "two-way", "from_authority"
        elif key in TO_HOST:
            kind, want = "client -> host", "from_seated_client"
        if not guard:
            found.append((name, "no sender check: start with "
                          '`if not NetworkManager.%s(&"%s"): return`, '
                          "or list it in OTHER_HANDLERS with its reason" % (want, name)))
        elif guard.group(2) != name:
            found.append((name, _wrong_name(guard)))
        elif guard.group(1) != want:
            found.append((name, "uses %s; a %s handler uses %s" % (
                guard.group(1), kind, want)))
    return found + _reconcile(text, len(seen)), seen


def _reconcile(text, read):
    """An `@rpc(` line no handler this check read owns (e.g. indented, in an
    inner class, or above something that isn't a func)."""
    lines = rpc_line_count(text)
    if lines != read:
        return [("", "%d @rpc( lines but %d handlers read: an @rpc is not attached to a checked func"
                 % (lines, read))]
    return []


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
        '\t\treturn\n\tprompts.answer(&"h", _sender_seat(), [])\n': 0,
        # host-side, sender never resolved; a mention in a comment or the
        # bare sender id is not a seat check
        head + 'func _rpc_h() -> void:\n\tif not net.is_host():\n\t\treturn\n\tdo_it()\n': 1,
        head + 'func _rpc_h() -> void:\n\tif not net.is_host():\n\t\treturn\n\tdo_it()  # _sender_seat()\n': 1,
        head + 'func _rpc_h() -> void:\n\tif not net.is_host():\n\t\treturn\n\tdo_it(_remote_sender_id())\n': 1,
        # a plain func is no handler
        'func _helper() -> void:\n\tclient_board.x()\n': 0,
        # an @rpc no checked func owns
        'class Inner:\n\t@rpc("any_peer")\n\tfunc _rpc_x() -> void:\n\t\tpass\n': 1,
        # a commented-out @rpc is no annotation
        '# @rpc("any_peer")\nfunc _helper() -> void:\n\tpass\n': 0,
    }
    bad = []
    for src, expect in cases.items():
        got = [v for v in sync_violations(src) if v[1].find("PEER_TO_PEER entry") < 0]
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
    nm = "scripts/net/network_manager.gd"
    other = {
        (nm, head + 'func _rpc_s() -> void:\n\tif not from_host_only(&"_rpc_s"):\n\t\treturn\n\tgo()\n'): 0,
        (nm, head + 'func _rpc_s() -> void:\n\t# why\n\tif not NetworkManager.from_host_only(&"_rpc_s"):\n'
         '\t\treturn\n\tgo()\n'): 0,
        (nm, head + 'func _rpc_s() -> void:\n\tif NetworkManager.is_host():\n\t\treturn\n\tgo()\n'): 1,
        (nm, head + 'func _rpc_s() -> void:\n\tif not from_host_only(&"_rpc_t"):\n\t\treturn\n'): 1,
        # a host -> client handler on the two-way gate, and the reverse
        (nm, head + 'func _rpc_s() -> void:\n\tif not from_authority(&"_rpc_s"):\n\t\treturn\n'): 1,
        (nm, head + 'func _rpc_exchange_version(v: String) -> void:\n'
         '\tif not from_authority(&"_rpc_exchange_version"):\n\t\treturn\n'): 0,
        (nm, head + 'func _rpc_exchange_version(v: String) -> void:\n'
         '\tif not from_host_only(&"_rpc_exchange_version"):\n\t\treturn\n'): 1,
        # a client -> host handler on its own gate, and on another's
        (nm, head + 'func _rpc_board_ready() -> void:\n'
         '\tif not from_seated_client(&"_rpc_board_ready"):\n\t\treturn\n'): 0,
        (nm, head + 'func _rpc_board_ready() -> void:\n'
         '\tif not from_authority(&"_rpc_board_ready"):\n\t\treturn\n'): 1,
        (nm, head + 'func _rpc_s() -> void:\n\tif not from_seated_client(&"_rpc_s"):\n\t\treturn\n'): 1,
        # an exempt handler keeps its is_host gate
        ("scenes/lobby/lobby_decks.gd", head + 'func _rpc_send_deck_data(p: String) -> void:\n'
         '\tif not NetworkManager.is_host():\n\t\treturn\n'): 0,
        ("scenes/lobby/lobby_decks.gd", head + 'func _rpc_send_deck_data(p: String) -> void:\n\tgo(p)\n'): 1,
    }
    for (path, src), expect in other.items():
        got, _seen = other_violations(path, src)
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
        n = rpc_line_count(text)
        if not n:
            continue
        count += n
        if path == SYNC:
            hits = sync_violations(text)
        else:
            hits, keys = other_violations(path, text)
            seen |= keys
        found.extend((path, name, problem) for name, problem in hits)
    for key in sorted(set(OTHER_HANDLERS) | set(TWO_WAY) | set(TO_HOST)):
        if key not in seen:
            found.append(("", "", "OTHER_HANDLERS / TWO_WAY / TO_HOST entry %s has no @rpc handler" % key))
    for path, name, problem in found:
        print("%s%s%s" % (path + ": " if path else "", name + ": " if name else "", problem))
    if found:
        print("\nA client takes a host -> client RPC only from the host or server, the host"
              " a client's only with its seat (scripts/session/README.md § The board ports,"
              " Who may send it).")
        return 1
    print("rpc sender guard: OK (%d handlers, %d peer-to-peer, %d two-way, %d to the host, %d exempt)" % (
        count, len(PEER_TO_PEER), len(TWO_WAY), len(TO_HOST), len(OTHER_HANDLERS)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
