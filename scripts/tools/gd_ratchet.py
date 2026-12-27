"""Shared plumbing for the scripts/tools/check_*.py source checks.

A *ratchet* grandfathers today's hits in an allowlist file and fails on a new
hit AND on an allowlisted hit that no longer exists, so the list only shrinks.
Keys are `<file>: <code>` strings with no line numbers (stable across edits);
the allowlist holds one line per occurrence, so a second identical line in an
allowlisted file is still a new hit.
"""
import collections
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
EFFECTS_DIR = os.path.join(ROOT, "scripts", "effects")


def card_scripts():
    """Repo-relative paths of the per-card scripts: scripts/effects/<set>/*.gd
    (the modules in scripts/effects/*.gd ARE the engine and are not yielded)."""
    for entry in sorted(os.listdir(EFFECTS_DIR)):
        set_dir = os.path.join(EFFECTS_DIR, entry)
        if not os.path.isdir(set_dir):
            continue
        for f in sorted(os.listdir(set_dir)):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(set_dir, f), ROOT)


SETS_DIR = os.path.join(ROOT, "scripts", "cards", "sets")
_CARD_ID_RE = re.compile(r'^\s*"id"\s*:\s*"([^"]+)"', re.M)
_CARD_SCRIPT_RE = re.compile(r'"effect_script"\s*:\s*"res://([^"]+)"')
_CARD_DESC_RE = re.compile(r'"description"\s*:\s*"((?:[^"\\]|\\.)*)"')


def cards_in(text):
    """(id, effect_script path or None, description) per card entry of a
    scripts/cards/sets/card_set_*.gd file's text: an entry runs from its
    "id" line to the next one."""
    starts = list(_CARD_ID_RE.finditer(text))
    for i, m in enumerate(starts):
        end = starts[i + 1].start() if i + 1 < len(starts) else len(text)
        chunk = text[m.start():end]
        script = _CARD_SCRIPT_RE.search(chunk)
        desc = _CARD_DESC_RE.search(chunk)
        yield (m.group(1), script.group(1) if script else None,
               desc.group(1) if desc else "")


def read_lines(path):
    """A repo-relative file's lines, trailing comments stripped."""
    with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
        return [strip_comment(l.rstrip("\n")) for l in fh]


def strip_comment(line):
    """Drop a trailing `# ...` that is outside a string literal."""
    quote = None
    for i, ch in enumerate(line):
        if quote:
            if ch == quote and line[i - 1] != "\\":
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "#":
            return line[:i]
    return line


def split_top_level(args):
    """Split on commas outside brackets and strings."""
    parts, depth, quote, cur = [], 0, None, ""
    for i, ch in enumerate(args):
        if quote:
            cur += ch
            if ch == quote and args[i - 1] != "\\":
                quote = None
            continue
        if ch in "\"'":
            quote = ch
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append(cur.strip())
            cur = ""
            continue
        cur += ch
    if cur.strip():
        parts.append(cur.strip())
    return parts


def paren_body(text, open_idx):
    """(inside, rest) for the `(` at open_idx; None if unbalanced."""
    depth, quote = 0, None
    for i in range(open_idx, len(text)):
        ch = text[i]
        if quote:
            if ch == quote and text[i - 1] != "\\":
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return text[open_idx + 1:i], text[i + 1:]
    return None


# A top-level (unindented) func header: `func name(` or `static func name(`.
FUNC_RE = re.compile(r"^(?:static\s+)?func\s+([A-Za-z_]\w*)\s*\(")


# A func header as a top-level item: FUNC_RE, after any annotations written
# on the same line (`@rpc("any_peer") func f(`).
_ITEM_FUNC_RE = re.compile(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:static\s+)?func\s+([A-Za-z_]\w*)\s*\(")

# An annotation with nothing after it on its line (`@warning_ignore("x")`,
# `@rpc(` opening args that wrap): it applies to the declaration below it.
# The script- and region-level ones (`@tool`, `@export_group`,
# `@warning_ignore_start`, ...) do not, and stay module-level code
# (`@abstract` is either: it leads a func when one follows it).
_STANDALONE_ANNOTATION_RE = re.compile(
    r"^@(?!(?:tool|icon|static_unload|export_group|export_subgroup|export_category"
    r"|warning_ignore_start|warning_ignore_restore)\b)\w+\s*(?:\(.*\)\s*|\([^)]*)?$")


def _continued(lines):
    """Per line, whether it continues the statement above it: it starts
    inside brackets or a multi-line string, or after a trailing `\\`."""
    out, depth, triple, backslash = [], 0, None, False
    for line in lines:
        out.append(depth > 0 or triple is not None or backslash)
        comment, quote, i = False, None, 0
        while i < len(line):
            if triple:
                if line.startswith(triple, i):
                    i, triple = i + 3, None
                    continue
                i += 2 if line[i] == "\\" else 1
                continue
            ch = line[i]
            if quote:
                if ch == "\\":
                    i += 1
                elif ch == quote:
                    quote = None
            elif line.startswith('"""', i) or line.startswith("'''", i):
                triple = line[i:i + 3]
                i += 3
                continue
            elif ch in "\"'":
                quote = ch
            elif ch == "#":
                comment = True
                break
            elif ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth = max(0, depth - 1)
            i += 1
        backslash = not comment and triple is None and line.rstrip().endswith("\\")
    return out


def _line_parts(lines):
    """Per line, (owner, part): owner is the top-level func the line belongs
    to, "" for module-level code; part is "lead" (the annotations and the
    comment lines touching them or the func header, above it), "header",
    "body" or "module".

    A top-level item starts at a column-0 line that is not a comment and does
    not continue the line above (a wrapped call's `)`, a multi-line string's
    text). A func runs from its header to the next item, minus the column-0
    comment lines right above that item (no blank line between), which go
    with it; an annotation standing alone on its line goes with the item
    below it. Blank lines stay with the chunk above them, so a file's
    header comment block stays module-level."""
    cont = _continued(lines)
    items = [i for i, line in enumerate(lines)
             if not cont[i] and line.strip() and line[0] not in " \t#"]

    def comment(i):
        return not cont[i] and lines[i].startswith("#")

    owners, funcs = {}, set()
    for i in items:
        m = _ITEM_FUNC_RE.match(lines[i])
        if m:
            owners[i] = m.group(1)
            funcs.add(i)
        elif _STANDALONE_ANNOTATION_RE.match(strip_comment(lines[i]).rstrip()):
            owners[i] = None  # the owner of the next item that is not one
        else:
            owners[i] = ""
    below = ""
    for i in reversed(items):
        if owners[i] is None:
            owners[i] = below
        else:
            below = owners[i]

    parts = [("", "module")] * len(lines)
    starts = set(items)
    for n, i in enumerate(items):
        owner = owners[i]
        is_func = i in funcs
        lead_part = "lead" if owner else "module"
        j = i - 1
        while j >= 0 and j not in starts and comment(j):
            parts[j] = (owner, lead_part)
            j -= 1
        if is_func:
            parts[i] = (owner, "header")
            own = "body"
        else:
            parts[i] = (owner, lead_part)
            own = lead_part
        end = items[n + 1] if n + 1 < len(items) else len(lines)
        for k in range(i + 1, end):
            parts[k] = (owner, own)
    return parts


def line_owners(lines):
    """Per line of a GDScript source, the top-level func it belongs to (its
    lead, header or body; see func_chunks), "" for module-level code."""
    return [owner for owner, _part in _line_parts(lines)]


# One top-level func: its first header line, the lines after it (a wrapped
# header's other lines, then the body) and its lead (the annotations and
# doc comments above the header).
Chunk = collections.namedtuple("Chunk", "header body lead")


def func_chunks(text):
    """{name: Chunk(header, body, lead)} per top-level func of a GDScript
    source. "" keys the module-level code (header and lead ""): everything
    outside a func, including a const, var or inner class between two funcs.
    A func ends at the next column-0 line that is not a comment or a
    continuation (a wrapped call's `)`, a multi-line string's text); an
    annotation standing alone above a func and the comment lines right above
    the header or an annotation (no blank line between) are that func's
    lead; blank lines stay with the chunk above them, but a func's body
    drops its trailing ones (appending a func after it is no change to it)."""
    lines = text.split("\n")
    acc = collections.defaultdict(lambda: {"header": "", "body": [], "lead": []})
    acc.setdefault("", {"header": "", "body": [], "lead": []})
    for line, (owner, part) in zip(lines, _line_parts(lines)):
        if part == "header":
            acc[owner]["header"] = line
        else:
            acc[owner]["lead" if part == "lead" else "body"].append(line)
    for name, c in acc.items():
        while name and c["body"] and not c["body"][-1].strip():
            c["body"].pop()
    return {name: Chunk(c["header"], "\n".join(c["body"]), "\n".join(c["lead"]))
            for name, c in acc.items()}


def statements(lines):
    """The logical statements of GDScript source lines: trailing comments
    stripped, blank lines dropped, and a line that continues the one above
    it (inside brackets or a multi-line string, after a trailing `\\`)
    joined to it with a space. Indentation is not kept."""
    return [text for _first, text in indexed_statements(lines)]


def indexed_statements(lines):
    """statements(lines), each as (first line index, text): the 0-based
    index of the line the statement starts on, for reporting."""
    out = []
    for i, (line, cont) in enumerate(zip(lines, _continued(lines))):
        s = strip_comment(line).strip()
        if cont and out:
            out[-1][1].append(s)
        elif s:
            out.append((i, [s]))
    return [(i, " ".join(parts)) for i, parts in out]


def blank_strings_and_comments(text):
    """`text` with string contents (single, double, triple quoted) and
    comments replaced by spaces; newlines and quote characters are kept, so
    line numbers, columns and brackets stay where they were."""
    out, i, n = [], 0, len(text)
    quote = None
    while i < n:
        ch = text[i]
        if quote:
            if text.startswith(quote, i):
                out.append(quote)
                i += len(quote)
                quote = None
                continue
            if ch == "\\" and i + 1 < n:
                out.append("  " if text[i + 1] != "\n" else " \n")
                i += 2
                continue
            out.append("\n" if ch == "\n" else " ")
            i += 1
            continue
        if text.startswith('"""', i) or text.startswith("'''", i):
            quote = text[i:i + 3]
            out.append(quote)
            i += 3
            continue
        if ch in "\"'":
            quote = ch
            out.append(ch)
            i += 1
            continue
        if ch == "#":
            while i < n and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def private_reads(text, receiver, after_dot=False):
    """(line number, receiver, member name) per private member (`_name`)
    reached through a receiver in a GDScript source, in source order.
    `receiver` is a regex with no groups, matched as a whole name;
    `after_dot` also takes it as another object's member (`board.<receiver>`).
    Counted:
      - `<receiver>._<name>` (a read, a write or a call), comments and
        strings stripped, also through a cast `(<receiver> as T)._x` and with
        a `\\` line continuation before the dot;
      - on the text with its strings kept (comments stripped), a member named
        by string: `<receiver>.get / set / call / callv / has_method /
        get_indexed("_x" ...)` and `<receiver>["_x"]`."""
    start = r"(?<!\w)" if after_dot else r"(?<![\w.])"
    read_re = re.compile(
        start + r"(?:\(\s*(%s)\s+as\s+[A-Za-z_]\w*\s*\)|(%s))" % (receiver, receiver)
        + r"\s*(?:\\\s*\n\s*)?\.\s*(_[A-Za-z]\w*)")
    named_re = re.compile(
        start + r"(%s)" % receiver
        + r"\s*(?:\.\s*(?:get|set|call|callv|has_method|get_indexed)\s*\(|\[)"
        + r"\s*&?[\"'](_[A-Za-z]\w*)[\"':]")
    out = []
    clean = blank_strings_and_comments(text)
    for m in read_re.finditer(clean):
        out.append((clean.count("\n", 0, m.start()) + 1, m.group(1) or m.group(2), m.group(3)))
    for i, line in enumerate(text.split("\n"), 1):
        for m in named_re.finditer(strip_comment(line)):
            out.append((i, m.group(1), m.group(2)))
    return sorted(out)


def func_signature(header):
    """(prefix, params, tail) of a one-line func header: params split at
    top-level commas, tail is what follows `)` (return type and `:`, plus an
    inline body for a one-liner). None when the header does not parse."""
    m = FUNC_RE.match(header)
    if not m:
        return None
    parsed = paren_body(header, m.end() - 1)
    if parsed is None:
        return None
    inside, tail = parsed
    return header[:m.end() - 1], split_top_level(inside), tail


class Hits:
    """Occurrences of ratchet keys plus where each one was seen."""

    def __init__(self):
        self.count = collections.Counter()
        self.where = collections.defaultdict(list)

    def add(self, key, location):
        self.count[key] += 1
        self.where[key].append(location)


def read_allowlist(path):
    allowed = collections.Counter()
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line and not line.startswith("#"):
                    allowed[line] += 1
    return allowed


def run(argv, hits, allowlist, header, name, new_label, hint):
    """Standard ratchet main: `--update` rewrites the allowlist from `hits`,
    otherwise report NEW / STALE keys. Returns the process exit status."""
    rel = os.path.relpath(allowlist, ROOT)
    if "--update" in argv:
        with open(allowlist, "w", encoding="utf-8") as fh:
            fh.write("# %s\n" % header)
            fh.write("# Generated by %s --update; only ever shrink it.\n" % name)
            for key in sorted(hits.count):
                for _ in range(hits.count[key]):
                    fh.write(key + "\n")
        print("Wrote %d entries to %s" % (sum(hits.count.values()), rel))
        return 0

    allowed = read_allowlist(allowlist)
    new = hits.count - allowed
    stale = allowed - hits.count
    width = max(len(new_label), len("STALE allowlist entry"))
    for key in sorted(new):
        print("%-*s  %s  (%s)" % (width, new_label, key, ", ".join(hits.where[key])))
    for key in sorted(stale):
        print("%-*s  %s  (remove %d line(s) from %s)" % (width, "STALE allowlist entry", key, stale[key], rel))
    if new:
        print("\n" + hint)
    if new or stale:
        return 1
    print("%s: OK (%d grandfathered)" % (name, sum(allowed.values())))
    return 0
