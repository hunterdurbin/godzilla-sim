#!/usr/bin/env python3
"""Ratchet: no private helper copy-pasted between per-card scripts.

A private `func _name(...)` whose body is identical in two or more per-card
scripts (scripts/effects/<set>/*.gd) is a helper that belongs in one place:
CardUtils (scripts/effects/card_utils.gd) for a pure card-Dictionary
predicate, or an EffectHandler primitive / query for a board read. Copies
drift: reviewers caught the Baby/Little/Jr. trait list and
`_is_minus_zero_cost` by hand (hunterdurbin/godzilla-sim-issue-tracker#82).

"Identical" means the same after normalising what a copy-paste changes
without changing behaviour:
  - comments (`#`, `##`), blank lines and runs of spaces inside a line;
  - the names of locally bound identifiers: parameters, `var x`,
    `const x`, `for x` and lambda parameters are renamed to $0, $1, ... in binding order, so a
    copy whose loop variable was renamed is still a copy;
  - the function's own name: a copy renamed `_has_base` vs `_has_base_in_play`
    is the same helper under two names, so the name is not part of the key.
The parameter types, defaults and return type ARE part of the key (they
are behaviour), as is every free identifier, member access, literal and the
indentation (block structure). One-line helpers count: `_is_minus_zero` was
one, and a one-liner reflowed into a block is the same helper. A helper
that reads a file-local const or private func compares by that name, not
its value: two copies over different consts still match (allowlist such a
pair with its reason in the PR). Public functions (CardEffect overrides such as `on_enter`) are not
scanned — every card has its own.

Ratchet keys are `<file>: <func header>` (comment dropped, a wrapped
header joined onto one line), one per copy, grandfathered in
card_duplicate_helpers_allowlist.txt. Fixing a group (moving it to
CardUtils) makes its keys STALE, so the list only shrinks; a new copy of a
grandfathered helper is a NEW hit (gd_ratchet.py).

Usage: python3 scripts/tools/check_card_duplicate_helpers.py [--update]
"""
import collections
import os
import re
import sys

import gd_ratchet

ALLOWLIST = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                         "card_duplicate_helpers_allowlist.txt")

IDENT_RE = re.compile(r"[A-Za-z_]\w*")
# Binding sites: `var x`, `const x` (local), `for x`, and the params of a
# lambda `func(x: T, y)` or a named one `func pick(x)`.
VAR_RE = re.compile(r"\b(?:var|const|for)\s+([A-Za-z_]\w*)")
LAMBDA_RE = re.compile(r"\bfunc\s*(?:[A-Za-z_]\w*\s*)?\(")


def _code_spans(line):
    """(is_code, text) segments of a comment-free line, splitting out string
    literals so renaming never touches them."""
    out, cur, quote = [], "", None
    for i, ch in enumerate(line):
        if quote:
            cur += ch
            if ch == quote and line[i - 1] != "\\":
                out.append((False, cur))
                cur, quote = "", None
        elif ch in "\"'":
            if cur:
                out.append((True, cur))
            cur, quote = ch, ch
        else:
            cur += ch
    if cur:
        out.append((quote is None, cur))
    return out


def _param_names(params):
    return [p.split(":")[0].split("=")[0].strip() for p in params if p.strip()]


def _lambda_params(code):
    names = []
    for m in LAMBDA_RE.finditer(code):
        parsed = gd_ratchet.paren_body(code, m.end() - 1)
        if parsed:
            names += _param_names(gd_ratchet.split_top_level(parsed[0]))
    return names


def _rename(line, bound):
    """`line` with every bound local (not after a `.`) replaced by $n."""
    out = []
    for is_code, seg in _code_spans(line):
        if not is_code:
            out.append(seg)
            continue
        def sub(m, seg=seg):
            member = m.start() > 0 and seg[m.start() - 1] == "."
            if member or m.group(0) not in bound:
                return m.group(0)
            return "$%d" % bound[m.group(0)]
        out.append(IDENT_RE.sub(sub, seg))
    return "".join(out)


def canonical(header, body):
    """(header, key) of one func, or None for a header that does not parse:
    the header with its comment dropped and wrapped lines joined, and the
    normalised signature-without-name + body text. `body` is func_chunks' body
    (it ends before the next top-level line, a column-0 continuation such as
    a multi-line string's text stays in it). A header whose parameters span
    several lines takes body lines until it parses."""
    header = gd_ratchet.strip_comment(header)
    rest = body.split("\n")
    sig = gd_ratchet.func_signature(header)
    while sig is None and rest:
        header += " " + gd_ratchet.strip_comment(rest.pop(0)).strip()
        sig = gd_ratchet.func_signature(header)
    if sig is None:
        return None
    body = "\n".join(rest)
    _prefix, params, tail = sig
    ret, _, inline = tail.partition(":")
    lines = []
    if inline.strip():
        lines.append("\t" + " ".join(inline.split()))
    for line in body.split("\n"):
        line = gd_ratchet.strip_comment(line)
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip("\t"))
        lines.append("\t" * indent + " ".join(line.split()))

    bound = {}
    def bind(name):
        if name and name not in bound:
            bound[name] = len(bound)
    for name in _param_names(params):
        bind(name)
    for line in lines:
        code = "".join(s for c, s in _code_spans(line) if c)
        for m in VAR_RE.finditer(code):
            bind(m.group(1))
        for name in _lambda_params(code):
            bind(name)
    sig_text = "(%s)%s" % (", ".join(_rename(p, bound) for p in params),
                           " ".join(ret.split()))
    return header.strip(), sig_text + "\n" + "\n".join(_rename(l, bound) for l in lines)


def private_helpers(text):
    """(header, header line number, canonical key) per private top-level
    func of one script."""
    lines = text.split("\n")
    for name, (header, body, _lead) in gd_ratchet.func_chunks(text).items():
        if not name.startswith("_"):
            continue
        parsed = canonical(header, body)
        if parsed is not None:
            yield parsed[0], lines.index(header) + 1, parsed[1]


def find_duplicates(sources):
    """Hits for {path: source text}: one per copy of a private
    helper whose canonical form occurs in two or more files."""
    groups = collections.defaultdict(list)
    for path in sorted(sources):
        for header, lineno, key in private_helpers(sources[path]):
            groups[key].append((path, header, lineno))
    hits = gd_ratchet.Hits()
    for copies in groups.values():
        files = sorted({p for p, _h, _l in copies})
        if len(files) < 2:
            continue
        for path, header, lineno in copies:
            others = [f for f in files if f != path]
            hits.add("%s: %s" % (path, header),
                     "%s:%d, same body as %s" % (path, lineno, " ".join(others)))
    return hits


def self_test():
    helper = ("func _has_base(ctx: EffectContext) -> bool:\n"
              "\tfor sz_card in ctx.owner.strategy_zones:  # comment\n"
              "\t\tif not sz_card.is_empty() and sz_card.get(\"is_base\", false):\n"
              "\t\t\treturn true\n"
              "\treturn false\n")
    renamed = ("func _base_in_play(c: EffectContext) -> bool:\n"
               "\n"
               "\tfor  s in c.owner.strategy_zones:\n"
               "\t\tif not s.is_empty() and s.get(\"is_base\", false):\n"
               "\t\t\treturn true\n"
               "\treturn false\n"
               "var trailing := 1\n")
    literal = helper.replace('"is_base"', '"is_token"')
    member = helper.replace(".strategy_zones", ".zones")
    retype = helper.replace("-> bool", "-> Variant")
    wrapped = helper.replace("func _has_base(ctx: EffectContext) -> bool:",
                             "func _has_base(\n\t\tctx: EffectContext,  # the context\n) -> bool:")
    one_liner = "func _mz(card: Dictionary) -> bool: return CardUtils.has_trait(card, 3)\n"
    lambdas = ("func _pick(ctx) -> Array:\n"
               "\treturn ctx.owner.hand.filter(func(card: Dictionary) -> bool: return card.rank == 1)\n")
    lambdas2 = lambdas.replace("card", "c")
    named = "func _pick(ctx) -> Callable:\n\treturn func pick(card): return card.rank\n"
    block = "func _mz(card: Dictionary) -> bool:\n\treturn CardUtils.has_trait(card, 3)\n"
    public = helper.replace("func _has_base", "func has_base")
    text = '\tvar s := """\nfirst\n"""\n\treturn s\n'
    multiline = "func _text() -> String:\n" + text
    annotated = '@warning_ignore("unused_parameter")\n' + helper
    cases = {
        "comments, blank lines, spacing, locals and name": ({"a": helper, "b": renamed}, 2),
        "one file defines it twice": ({"a": helper + "\n" + helper.replace("_has_base", "_x")}, 0),
        "a different string literal": ({"a": helper, "b": literal}, 0),
        "a different member": ({"a": helper, "b": member}, 0),
        "a different return type": ({"a": helper, "b": retype}, 0),
        "parameters wrapped over lines": ({"a": helper, "b": wrapped}, 2),
        "one-liner copies": ({"a": one_liner, "b": one_liner, "c": one_liner}, 3),
        "lambda parameter renamed": ({"a": lambdas, "b": lambdas2}, 2),
        "named lambda parameter renamed": ({"a": named, "b": named.replace("card", "c")}, 2),
        "one-liner reflowed to a block": ({"a": one_liner, "b": block}, 2),
        "public functions": ({"a": public, "b": public}, 0),
        # #101: a column-0 line in a multi-line string is body, not the end
        # of the func; an annotation belongs to the func below it.
        "multi-line strings differ past a column-0 line": (
            {"a": multiline, "b": multiline.replace("\treturn s\n", "\treturn s + s\n")}, 0),
        "annotation above one copy": ({"a": annotated, "b": helper}, 2),
        "annotation between two helpers": (
            {"a": one_liner + '@warning_ignore("x")\n' + helper, "b": one_liner + helper}, 4),
    }
    bad = []
    for label, (sources, expect) in cases.items():
        got = sum(find_duplicates(sources).count.values())
        if got != expect:
            bad.append("%s: %d hit(s), expected %d" % (label, got, expect))
    # Keys: the whole header (wrapped lines joined), comments dropped.
    keys = sorted(find_duplicates({
        "a": helper.replace("-> bool:", "-> bool:  # note"), "b": wrapped}).count)
    want = ["a: func _has_base(ctx: EffectContext) -> bool:",
            "b: func _has_base( ctx: EffectContext, ) -> bool:"]
    if keys != want:
        bad.append("keys %r, expected %r" % (keys, want))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main(argv):
    if not self_test():
        return 1
    sources = {}
    for path in gd_ratchet.card_scripts():
        with open(os.path.join(gd_ratchet.ROOT, path), encoding="utf-8") as fh:
            sources[path] = fh.read()
    return gd_ratchet.run(
        argv, find_duplicates(sources), ALLOWLIST,
        header="Private helpers copy-pasted between per-card scripts, waiting to move to CardUtils / EffectHandler.",
        name="check_card_duplicate_helpers.py",
        new_label="NEW duplicated card helper",
        hint="Don't copy a private helper between card scripts: move it to CardUtils"
             " (scripts/effects/card_utils.gd) for a card-Dictionary predicate, or an"
             " EffectHandler primitive / query for a board read, and call it from every"
             " card (scripts/effects/README.md).")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
