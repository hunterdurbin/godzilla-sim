#!/usr/bin/env python3
"""GameBoard grows no new forwarders: callers call the module node.

Modules reach each other through GameBoard's module fields (`asks`, `look`,
`input_router`, `_session.table`, ...) or through the session, never
through a GameBoard function or property that only passes the call along
(hunterdurbin/godzilla-sim-issue-tracker#280; scenes/board/modules/README.md
§ Adding a module). In scenes/board/game_board.gd the ratchet counts:

  (a) `func` — a function whose body is one statement that only:
      - calls another object's method, `[return] [await] <a>.<...>.<m>(<args>)`,
        each argument a name, a dotted name or a literal;
      - returns another object's field (`return <a>.<f>`);
      - writes a parameter into another object's field (`<a>.<f> = <param>`);
      - or calls a board func that is itself counted (`_f(<args>)`, two
        hops: `disable_action_buttons` → `_disable_all_buttons` → the
        module), its arguments simple or such calls themselves.
      A null guard is allowed: `... if <x> else <default>`,
      `<x> != null and ...`, or the statement form `if <x>:` with the call
      on `<x>` (or a field of it) as the only statement inside.
  (b) `var` — a property whose getter only reads (`get: return <a>.<f>`, or
      calls, as (a)) or whose setter only writes (`set(v): <a>.<f> = v`)
      another object's field, guards allowed as in (a).

Not counted: a call on the board itself that is not a counted func; a call
on the board's own Array / Dictionary / String data (a plain `var`, not a
property: a call on a pass-through property is a call on its module); any
other assignment; a call whose arguments compute something (an operator, a
nested call that is not a counted forwarder); a condition that is not a
null guard of the call's receiver. Nor a call on an autoload (read from
project.godot's [autoload]): an autoload is a global service, not a board
module, so "expose the module node" does not apply; such a func is the
board's handler of its own signal (`_on_rematch_deck_changed` →
DecklistManager), retired with its connection, not by its callers.

The ClientBoard / HostBoard port adapters live in
scenes/board/game_board_client_port.gd / game_board_host_port.gd, outside
this scan, so nothing exempts them: the GameBoard methods they call are
counted like any other, and the adapter calls the module instead (§ Adding
a module step 5).

Today's are grandfathered in game_board_forwarders_allowlist.txt, a ratchet
that only shrinks: each module cluster's step retires its forwarders (their
callers call the module) and takes the rows out. Keys are
`<file>: func <name>` / `<file>: var <name>`, so editing a forwarder's body
keeps its row.

Usage: python3 scripts/tools/check_game_board_forwarders.py [--update]
"""
import collections
import os
import re
import sys

from gd_ratchet import (ROOT, Hits, func_chunks, func_signature, paren_body, run,
                        split_top_level, statements, strip_comment)

BOARD = "scenes/board/game_board.gd"
PROJECT = "project.godot"
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "game_board_forwarders_allowlist.txt")

NAME = r"[A-Za-z_]\w*"
CHAIN = r"%s(?:\.%s)*" % (NAME, NAME)
MEMBER_RE = re.compile(r"^%s(?:\.%s)+$" % (NAME, NAME))  # a.b, a.b.c (a receiver + a member)
BARE_RE = re.compile(r"^%s$" % CHAIN)
LITERAL_RE = re.compile(r'^(?:-?\d+(?:\.\d+)?|true|false|null|&?"(?:[^"\\]|\\.)*"'
                        r"|&?'(?:[^'\\]|\\.)*'|\[\]|\{\})$")
PROP_RE = re.compile(r"^var\s+(%s)\b[^=]*:\s*$" % NAME)
ACCESSOR_RE = re.compile(r"^(get|set)\s*(?:\(\s*(%s)\s*\))?\s*:\s*(.*)$" % NAME)
# The board's own data: a plain var (no accessors: the declaration does not
# end in `:`) of a container / string type.
DATA_VAR_RE = re.compile(r"^(?:@onready\s+)?var\s+(%s)\s*:\s*(?:Array|Dictionary|Packed\w+|String|StringName)\b(?!.*:\s*$)" % NAME)
AUTOLOAD_RE = re.compile(r"^(%s)\s*=" % NAME)
SELF_CALL_RE = re.compile(r"^(?:self\.)?(%s)\s*\(" % NAME)
NOT_OTHER = ("self", "super")

# One property accessor: `get` / `set`, the setter's parameter ("" for a
# getter) and its body statements.
Accessor = collections.namedtuple("Accessor", "kind param statements")


def autoloads():
    """The autoload names of project.godot."""
    names, inside = set(), False
    with open(os.path.join(ROOT, PROJECT), encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line.startswith("["):
                inside = line == "[autoload]"
            elif inside:
                m = AUTOLOAD_RE.match(line)
                if m:
                    names.add(m.group(1))
    return names


class Board:
    """What the classifier needs to know about the scanned source: the
    roots that are not another object (self, the board's own data, the
    autoloads) and the board funcs counted so far (for two hops)."""

    def __init__(self, own, globals_):
        self.not_other = set(NOT_OTHER) | set(own) | set(globals_)
        self.counted = set()

    def other(self, chain):
        return chain.split(".")[0] not in self.not_other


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


def _args_ok(inside, board):
    """Every argument simple, or a call of a counted board func with simple
    arguments."""
    for a in split_top_level(inside):
        if _simple(a):
            continue
        m = SELF_CALL_RE.match(a)
        parsed = paren_body(a, m.end() - 1) if m else None
        if not (m and m.group(1) in board.counted and parsed and not parsed[1].strip()
                and all(_simple(x) for x in split_top_level(parsed[0]))):
            return False
    return True


def _other_call(expr, board):
    """Is expr `<a>.<...>.<m>(<args>)` on another object (as _args_ok), or
    `_f(<args>)` of a counted board func? The receiver chain, or ""."""
    expr = _split_guard(expr.strip())
    m = re.match(r"^(%s(?:\.%s)+)\s*\(" % (NAME, NAME), expr)
    if m and board.other(m.group(1)):
        recv = m.group(1).rsplit(".", 1)[0]
    else:
        m = SELF_CALL_RE.match(expr)
        if not m or m.group(1) not in board.counted:
            return ""
        recv = "self"
    parsed = paren_body(expr, m.end() - 1)
    if parsed is None or parsed[1].strip() or not _args_ok(parsed[0], board):
        return ""
    return recv


def _other_field(expr, board):
    """Is expr a read of another object's field, or a call as _other_call?"""
    expr = expr.strip()
    inner = _split_guard(expr)
    if MEMBER_RE.match(inner) and board.other(inner):
        return True
    return bool(_other_call(expr, board))


def _other_write(stmt, params, board):
    """Is stmt `<a>.<...>.<f> = <param>` on another object?"""
    m = re.match(r"^(%s(?:\.%s)+)\s*=\s*(%s)$" % (NAME, NAME, NAME), stmt)
    return bool(m) and board.other(m.group(1)) and m.group(2) in params


def _null_guard(cond, recv):
    """Is `if <cond>:` a null test of recv (or a prefix of it)?"""
    m = re.match(r"^(?:is_instance_valid\(\s*(%s)\s*\)|(%s)(?:\s*!=\s*null)?)$" % (CHAIN, CHAIN), cond)
    if not m or recv in ("", "self"):
        return False
    tested = m.group(1) or m.group(2)
    return recv == tested or recv.startswith(tested + ".")


def _func_body(header, body):
    """(params, body statements) of a top-level func, an inline body
    included; None when the header does not parse."""
    stmts = statements([header] + body.split("\n"))
    sig = func_signature(stmts[0]) if stmts else None
    if sig is None:
        return None
    _prefix, args, tail = sig
    params = [re.match(r"\s*(%s)" % NAME, a).group(1) for a in args if re.match(r"\s*%s" % NAME, a)]
    colon = tail.find(":")
    inline = [tail[colon + 1:].strip()] if colon >= 0 and tail[colon + 1:].strip() else []
    return params, inline + stmts[1:]


def _call_stmt(stmt, board):
    """The receiver of a `[return] [await] <call>` statement, or ""."""
    return _other_call(re.sub(r"^(?:return\s+)?(?:await\s+)?", "", stmt), board)


def _is_forwarder(params, stmts, board):
    """One statement: a call of another object's method (or a counted board
    func), a return of its field, or a write of a parameter into its field;
    or `if <null test>:` and such a call on the tested object."""
    if len(stmts) == 1:
        m = re.match(r"^if\s+(.+?)\s*:\s*(.+)$", stmts[0])
        if m:
            return _null_guard(m.group(1), _call_stmt(m.group(2), board))
        s = stmts[0]
        if s.startswith("return "):
            return _other_field(re.sub(r"^return\s+(?:await\s+)?", "", s), board)
        return bool(_call_stmt(s, board)) or _other_write(s, params, board)
    if len(stmts) == 2:
        m = re.match(r"^if\s+(.+?)\s*:$", stmts[0])
        return bool(m) and _null_guard(m.group(1), _call_stmt(stmts[1], board))
    return False


def _accessors(block):
    """[Accessor] of a property's indented block (the lines below its
    `var ...:` up to the next column-0 line)."""
    raw = []
    for line in block:
        text = strip_comment(line).strip()
        if not text:
            continue
        depth = len(line) - len(line.lstrip("\t"))
        m = ACCESSOR_RE.match(text) if depth == 1 else None
        if m:
            raw.append((m.group(1), m.group(2) or "", [m.group(3).strip()] if m.group(3).strip() else []))
        elif raw:
            raw[-1][2].append(line)
    return [Accessor(kind, param, statements(lines)) for kind, param, lines in raw]


def _pass_through(acc, board):
    if len(acc.statements) != 1:
        return False
    s = acc.statements[0]
    if acc.kind == "get":
        m = re.match(r"^return\s+(.+)$", s)
        return bool(m) and _other_field(m.group(1), board)
    return _other_write(s, [acc.param], board)


def forwarders(path, text, globals_):
    """(key, line number) per forwarding func and pass-through property."""
    lines = text.split("\n")
    own = {m.group(1) for m in map(DATA_VAR_RE.match, lines) if m}
    board = Board(own, globals_)
    bodies = {}
    for name, chunk in func_chunks(text).items():
        parsed = _func_body(chunk.header, chunk.body) if name else None
        if parsed is not None:
            bodies[name] = (chunk.header, parsed)
    # Direct forwarders first, then the two-hop ones until none is added.
    while True:
        added = {name for name, (_h, (params, stmts)) in bodies.items()
                 if name not in board.counted and _is_forwarder(params, stmts, board)}
        if not added:
            break
        board.counted |= added
    for name in sorted(board.counted):
        header = bodies[name][0]
        line = next((i for i, l in enumerate(lines, 1) if l == header), 0)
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
        if any(_pass_through(acc, board) for acc in _accessors(block)):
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
        "func f() -> void:\n\t_mod.g(a,\n\t\tb)": True,
        "func f(a: int,\n\t\tb: int) -> void:\n\t_mod.g(a, b)": True,
        "func f() -> int: return _mod.g()": True,
        "func f() -> Button:\n\treturn _menu._save_button": True,
        "func f(top: float) -> void:\n\t_stack.panel_top = top": True,
        "func f(s: int) -> Control:\n\treturn _spaces.get(s, null)": True,  # undeclared: a module
        # Statement-form null guard of the receiver.
        "func f(rows: Array) -> void:\n\tif _stack:\n\t\t_stack.show(rows)": True,
        "func f() -> void:\n\tif _a.b != null:\n\t\t_a.b.g()": True,
        "func f() -> void:\n\tif is_instance_valid(_a):\n\t\t_a.b.g()": True,
        "func f() -> void:\n\tif _a: _a.g()": True,
        "func f() -> void:\n\tif _t.kind(s) == 1:\n\t\t_end.note()": False,
        "func f() -> void:\n\tif _a:\n\t\t_b.g()": False,
        "func f() -> void:\n\tif _a:\n\t\t_a.g()\n\t\t_a.h()": False,
        # Two hops: a board func that calls a counted one.
        "func _d() -> void:\n\t_sel.d()\nfunc f() -> void:\n\t_d()": True,
        "func _p(i: int) -> int:\n\treturn _m.p(i)\nfunc _c() -> int:\n\treturn _m.c()\n"
        "func f() -> int:\n\treturn _p(_c())": True,
        "func _x() -> void:\n\t_g()\n\t_h()\nfunc f() -> void:\n\t_x()": False,
        "func f() -> void:\n\t_g()": False,
        "func f() -> void:\n\tself.g()": False,
        "func f() -> void:\n\t_mod.g()\n\t_mod.h()": False,
        "func f() -> void:\n\t_mod.x = 1": False,
        "func f() -> void:\n\t_t.set_collapsed(a.b or _e.has_rows())": False,
        "func f() -> Control:\n\treturn boards[i] if i >= 0 else null": False,
        "func f() -> void:\n\tAuto.g(a)": False,  # an autoload
        "func f() -> void:\n\t_stack.panel_top = 1.0": False,
        "func f() -> void:\n\t_x = _mod.y": False,
        "var _spaces: Dictionary[int, Control] = {}\nfunc f(s: int) -> Control:\n\treturn _spaces.get(s, null)": False,
        "var _list: Array = []\nfunc f() -> int:\n\treturn _list.size()": False,
        # A pass-through property is its module's data, not the board's.
        "var _toks: Array:\n\tget: return _log.toks\nfunc f(t: int) -> void:\n\t_toks.append(t)": True,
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
        "var x: int:\n\tget: return Auto.x": False,
        "var x: int = 3": False,
        "var x: int:\n\tget = _get_x": False,
    }
    bad = []
    for cases in (funcs, props):
        for src, expect in cases.items():
            hits = [k for k, _ in forwarders("x.gd", src + "\n", {"Auto"})]
            # A two-hop case's own helper funcs are not what it tests.
            got = any(k.endswith((" f", " x")) for k in hits)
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
    for key, line in forwarders(BOARD, text, autoloads()):
        hits.add(key, "%s:%d" % (BOARD, line))
    funcs = sum(n for k, n in hits.count.items() if ": func " in k)
    props = sum(n for k, n in hits.count.items() if ": var " in k)
    rc = run(argv, hits, ALLOWLIST,
             "GameBoard forwarders (func) and pass-through properties (var) waiting for their cluster's step (hunterdurbin/godzilla-sim-issue-tracker#280).",
             "check_game_board_forwarders.py", "NEW GameBoard forwarder",
             "Don't forward through GameBoard: expose the module node and call it directly"
             " (`_board.look.show_card_zoom(...)`; scenes/board/modules/README.md § Adding a module).")
    print("  (a) %d forwarding funcs, (b) %d pass-through properties in %s" % (funcs, props, BOARD))
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
