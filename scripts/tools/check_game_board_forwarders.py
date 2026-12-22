#!/usr/bin/env python3
"""GameBoard grows no new forwarders: callers call the module node.

Modules reach each other through GameBoard's module fields (`asks`, `look`,
`input_router`, `_session.table`, ...) or through the session, never
through a GameBoard function or property that only passes the call along
(hunterdurbin/godzilla-sim-issue-tracker#280; scenes/board/modules/README.md
§ Adding a module). In scenes/board/game_board.gd the ratchet counts:

  (a) `func` — a function whose body is one statement that only calls
      another object's method: `[return] [await] <a>.<b>...<m>(<args>)`,
      each argument a name, a dotted name or a literal, optionally behind a
      null guard (`... if <x> else <default>`, `<x> != null and ...`); or
      that only returns another object's field (`return <a>.<f>`) or writes
      a parameter into one (`<a>.<f> = <param>`). A call on the board itself
      (`_other()`) or on its own Array / Dictionary / String data, any other
      assignment, or a call whose arguments compute something (an operator,
      a nested call) is not one.
  (b) `var` — a property whose getter only reads (`get: return <a>.<f>`, or
      such a call) or whose setter only writes (`set(v): <a>.<f> = v`) a field
      of another object, guards allowed as in (a).

Today's are grandfathered in game_board_forwarders_allowlist.txt, a ratchet
that only shrinks: each module cluster's ticket retires its forwarders
(their callers call the module) and takes the rows out. Keys are
`<file>: func <name>` / `<file>: var <name>`, so editing a forwarder's body
keeps its row.

Exempt by name: the ClientBoard / HostBoard port methods (read from
scripts/session/client_board.gd and host_board.gd). The port adapters
(GameBoardClientPort / GameBoardHostPort) are not forwarders, and should a
port method ever be implemented on GameBoard itself it is not counted. The
GameBoard methods the adapters call today are counted like any other: the
adapter can call the module, as `§ Adding a module` step 5 says.

Usage: python3 scripts/tools/check_game_board_forwarders.py [--update]
"""
import os
import re
import sys

from gd_ratchet import (ROOT, Hits, _continued, func_chunks, paren_body, run,
                        split_top_level, strip_comment)

BOARD = "scenes/board/game_board.gd"
PORTS = ("scripts/session/client_board.gd", "scripts/session/host_board.gd")
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "game_board_forwarders_allowlist.txt")

NAME = r"[A-Za-z_]\w*"
CHAIN_RE = re.compile(r"^%s(?:\.%s)+$" % (NAME, NAME))  # a.b, a.b.c (a receiver + a member)
BARE_RE = re.compile(r"^(?:%s(?:\.%s)*)$" % (NAME, NAME))
LITERAL_RE = re.compile(r'^(?:-?\d+(?:\.\d+)?|true|false|null|&?"(?:[^"\\]|\\.)*"'
                        r"|&?'(?:[^'\\]|\\.)*'|\[\]|\{\})$")
PORT_FUNC_RE = re.compile(r"^func\s+(%s)\s*\(" % NAME, re.M)
PROP_RE = re.compile(r"^var\s+(%s)\b[^=]*:\s*$" % NAME)
ACCESSOR_RE = re.compile(r"^(get|set)\s*(?:\(\s*(%s)\s*\))?\s*:\s*(.*)$" % NAME)
NOT_OTHER = ("self", "super")
# The board's own data: a call on one of these (`_hand_spaces.get(seat)`) is
# a container method, not another object's.
DATA_VAR_RE = re.compile(r"^(?:@onready\s+)?var\s+(%s)\s*:\s*(?:Array|Dictionary|Packed\w+|String|StringName)\b" % NAME)


def _simple(arg):
    return bool(BARE_RE.match(arg) or LITERAL_RE.match(arg))


def _split_guard(expr):
    """The guarded expression of `X if C else D` / `C and X`, else expr."""
    m = re.match(r"^(.*?)\s+if\s+(.+?)\s+else\s+(.+)$", expr)
    if m and _simple(m.group(3)):
        return m.group(1).strip()
    m = re.match(r"^(.+?)\s+and\s+(.+)$", expr)
    if m and " or " not in m.group(1):
        return m.group(2).strip()
    return expr


def _other(chain, own):
    """Does a dotted chain start at another object (not self / super / the
    board's own data)?"""
    return chain.split(".")[0] not in NOT_OTHER + tuple(own)


def _other_call(expr, own):
    """Is expr `<a>.<...>.<m>(<simple args>)` on another object?"""
    expr = _split_guard(expr.strip())
    m = re.match(r"^(%s(?:\.%s)+)\s*\(" % (NAME, NAME), expr)
    if not m or not _other(m.group(1), own):
        return False
    parsed = paren_body(expr, m.end() - 1)
    if parsed is None or parsed[1].strip():
        return False
    return all(_simple(a) for a in split_top_level(parsed[0]))


def _other_field(expr, own):
    """Is expr a read of another object's field, or a call as _other_call?"""
    expr = expr.strip()
    inner = _split_guard(expr)
    if CHAIN_RE.match(inner) and _other(inner, own):
        return True
    return _other_call(expr, own)


def _other_write(stmt, params, own):
    """Is stmt `<a>.<...>.<f> = <param>` on another object?"""
    m = re.match(r"^(%s(?:\.%s)+)\s*=\s*(%s)$" % (NAME, NAME, NAME), stmt)
    return bool(m) and _other(m.group(1), own) and m.group(2) in params


def _statements(lines):
    """Logical statements of lines: comments stripped, blank lines dropped,
    continuation lines joined to the statement they continue."""
    out = []
    for line, cont in zip(lines, _continued(lines)):
        s = strip_comment(line).strip()
        if cont and out:
            out[-1] += " " + s
        elif s:
            out.append(s)
    return out


def _func_body(header, body):
    """(params, body statements) of a top-level func (an inline body
    included)."""
    stmts = _statements([header] + body.split("\n"))
    if not stmts:
        return [], []
    head = stmts[0]
    m = re.match(r"^(?:static\s+)?func\s+%s\s*\(" % NAME, head)
    parsed = paren_body(head, m.end() - 1) if m else None
    inline, params = [], []
    if parsed is not None:
        params = [re.match(r"\s*(%s)" % NAME, a).group(1)
                  for a in split_top_level(parsed[0]) if re.match(r"\s*%s" % NAME, a)]
        tail = parsed[1]
        colon = tail.find(":")
        if colon >= 0 and tail[colon + 1:].strip():
            inline = [tail[colon + 1:].strip()]
    return params, inline + stmts[1:]


def _is_forwarder(params, stmts, own):
    """One statement: a call of another object's method, a return of its
    field, or a write of a parameter into its field."""
    if len(stmts) != 1:
        return False
    s = stmts[0]
    if s.startswith("return "):
        return _other_field(re.sub(r"^return\s+(?:await\s+)?", "", s), own)
    return _other_call(re.sub(r"^await\s+", "", s), own) or _other_write(s, params, own)


def _pass_through(kind, param, stmts, own):
    if len(stmts) != 1:
        return False
    s = stmts[0]
    if kind == "get":
        m = re.match(r"^return\s+(.+)$", s)
        return bool(m) and _other_field(m.group(1), own)
    return _other_write(s, [param], own)


def port_methods():
    names = set()
    for p in PORTS:
        with open(os.path.join(ROOT, p), encoding="utf-8") as fh:
            names.update(PORT_FUNC_RE.findall(fh.read()))
    return names


def forwarders(path, text, exempt):
    """(key, line number) per forwarding func and pass-through property."""
    lines = text.split("\n")
    own = {m.group(1) for m in map(DATA_VAR_RE.match, lines) if m}
    for name, chunk in func_chunks(text).items():
        if name and name not in exempt and _is_forwarder(*_func_body(chunk.header, chunk.body), own):
            line = next((i for i, l in enumerate(lines, 1) if l == chunk.header), 0)
            yield "%s: func %s" % (path, name), line
    for i, line in enumerate(lines):
        m = PROP_RE.match(strip_comment(line).rstrip())
        if not m:
            continue
        block = []
        for nxt in lines[i + 1:]:
            if nxt.strip() and nxt[0] not in " \t":
                break
            block.append(nxt)
        accs = []
        cur = None
        for b in block:
            text_b = strip_comment(b).strip()
            if not text_b:
                continue
            depth = len(b) - len(b.lstrip("\t"))
            am = ACCESSOR_RE.match(text_b) if depth == 1 else None
            if am:
                cur = [am.group(1), am.group(2) or "", [am.group(3).strip()] if am.group(3).strip() else []]
                accs.append(cur)
            elif cur is not None:
                cur[2].append(b)
        if any(_pass_through(k, p, _statements(s), own) for k, p, s in accs):
            yield "%s: var %s" % (path, m.group(1)), i + 1


def self_test():
    funcs = {
        "func f() -> void:\n\t_mod.g()": True,
        "func f(a: int) -> int:\n\treturn _mod.g(a, 1, \"x\")": True,
        "func f() -> void:\n\t# why\n\t_session.match_host.begin()": True,
        "func f(a: int) -> void:\n\t_s.h.g.call_deferred(_p.id, a)": True,
        "func f() -> void:\n\tawait _mod.g()": True,
        "func f() -> Control:\n\treturn _nav.cursor_control() if _nav else null": True,
        "func f() -> bool:\n\treturn _nav != null and _nav.any_open()": True,
        "func f() -> void:\n\tAutoload.g(a,\n\t\tb)": True,
        "func f() -> int: return _mod.g()": True,
        "func f() -> void:\n\t_g()": False,
        "func f() -> void:\n\tself.g()": False,
        "func f() -> void:\n\t_mod.g()\n\t_mod.h()": False,
        "func f() -> void:\n\t_mod.x = 1": False,
        "func f() -> void:\n\t_t.set_collapsed(a.b or _e.has_rows())": False,
        "func f() -> Control:\n\treturn boards[i] if i >= 0 else null": False,
        "func f() -> void:\n\tif _mod:\n\t\t_mod.g()": False,
        "func show_choice() -> void:\n\t_mod.g()": False,  # a port method: exempt
        "func f() -> Button:\n\treturn _menu._save_button": True,
        "func f(top: float) -> void:\n\t_stack.panel_top = top": True,
        "func f() -> void:\n\t_stack.panel_top = 1.0": False,
        "func f() -> void:\n\t_x = _mod.y": False,
        "func f(s: int) -> Control:\n\treturn _spaces.get(s, null)": True,  # undeclared: a module
        "var _spaces: Dictionary[int, Control] = {}\nfunc f(s: int) -> Control:\n\treturn _spaces.get(s, null)": False,
        "var _list: Array = []\nfunc f() -> int:\n\treturn _list.size()": False,
    }
    props = {
        "var x: T:\n\tget: return _session.x": True,
        "var x: T:\n\tget: return _s.x\n\tset(v): _s.x = v": True,
        "var x: T:\n\tset(v): _s.x = v": True,
        "var x: bool:\n\tget: return _m != null and _m.x\n\tset(v): _m.x = v": True,
        "var x: Label:\n\tget: return _m._x if _m else null": True,
        "var x: T:\n\tget:\n\t\treturn _s.x": True,
        "var x: int:\n\tget: return _s.t.viewer()": True,
        "var x: int:\n\tget: return _x": False,
        "var x: int:\n\tset(v): _x = v": False,
        "var x: int:\n\tset(v): _s.x = v + 1": False,
        "var x: int:\n\tget: return _a.x + _b.y": False,
        "var x: int = 3": False,
        "var x: int:\n\tget = _get_x": False,
    }
    exempt = {"show_choice"}
    bad = []
    for cases in (funcs, props):
        for src, expect in cases.items():
            got = any(True for _ in forwarders("x.gd", src + "\n", exempt))
            if got != expect:
                bad.append(src.replace("\n", "\\n"))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main(argv):
    if not self_test():
        return 1
    with open(os.path.join(ROOT, BOARD), encoding="utf-8") as fh:
        text = fh.read()
    hits = Hits()
    for key, line in forwarders(BOARD, text, port_methods()):
        hits.add(key, "%s:%d" % (BOARD, line))
    funcs = sum(n for k, n in hits.count.items() if ": func " in k)
    props = sum(n for k, n in hits.count.items() if ": var " in k)
    rc = run(argv, hits, ALLOWLIST,
             "GameBoard forwarders (func) and pass-through properties (var) waiting for their cluster's step (hunterdurbin/godzilla-sim-issue-tracker#280).",
             "check_game_board_forwarders.py", "NEW GameBoard forwarder",
             "Don't forward through GameBoard: expose the module node and call it directly"
             " (`_board.look.open_viewer(...)`; scenes/board/modules/README.md § Adding a module).")
    print("  (a) %d forwarding funcs, (b) %d pass-through properties in %s" % (funcs, props, BOARD))
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
