#!/usr/bin/env python3
"""A <When Invading> card script that reads its step declares how.

An invade 2 triggers <When Invading> once per zone (12.3.2). Copies that
play alike resolve in step order with no order prompt; a copy that plays
differently (its zones, its step's crush in ctx.metadata) must still be
offered for ordering (Q382; hunterdurbin/godzilla-sim-issue-tracker#176).
The engine tells them apart only through CardEffect.when_invading_copy_variant,
so a per-card script whose on_when_invading reads `from_zone`, `to_zone` (a
parameter without its leading `_`) or `ctx.metadata` must override it.

Usage: python3 scripts/tools/check_when_invading_copy_variant.py
"""
import os
import re
import sys

import gd_ratchet

PARAM_RE = re.compile(r"^\s*(\w+)")
METADATA_RE = re.compile(r"\bmetadata\b")


class UnparsedHeader(Exception):
    """An on_when_invading header that does not parse, even joined with the
    lines it wraps onto: the guard cannot tell what it reads."""


def signature_and_body(chunk):
    """(signature, body lines) of a func chunk; a header whose parameters
    wrap onto several lines takes body lines until it parses."""
    header = gd_ratchet.strip_comment(chunk.header)
    rest = chunk.body.split("\n")
    sig = gd_ratchet.func_signature(header)
    while sig is None and rest:
        header += " " + gd_ratchet.strip_comment(rest.pop(0)).strip()
        sig = gd_ratchet.func_signature(header)
    if sig is None:
        raise UnparsedHeader(chunk.header.strip())
    return sig, rest


def reads_step(chunks):
    """True when the func chunks' on_when_invading reads its zone params or
    ctx.metadata. Raises UnparsedHeader for a header that does not parse."""
    chunk = chunks.get("on_when_invading")
    if chunk is None:
        return False
    sig, rest = signature_and_body(chunk)
    names = [PARAM_RE.match(p).group(1) for p in sig[1][1:] if PARAM_RE.match(p)]
    if any(not n.startswith("_") for n in names):
        return True
    # sig[2] holds a one-liner's inline body after the `:`.
    body = "\n".join([gd_ratchet.strip_comment(sig[2])] + [gd_ratchet.strip_comment(l) for l in rest])
    return bool(METADATA_RE.search(body))


def flagged(text):
    chunks = gd_ratchet.func_chunks(text)
    return reads_step(chunks) and "when_invading_copy_variant" not in chunks


def self_test():
    head = "extends CardEffect\n\n\n"
    alike = head + ("func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:\n"
                    "\tctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)\n")
    zone = head + ("func on_when_invading(ctx: EffectContext, _from_zone: int, to_zone: int) -> void:\n"
                   "\tif to_zone != 6:\n\t\treturn\n")
    meta = head + ("func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:\n"
                   "\tif ctx.metadata.get(\"crush_destroyed_battle_card\", false):\n\t\tpass\n")
    declared = zone + ("\n\nfunc when_invading_copy_variant(_ctx: EffectContext, _from_zone: int,"
                       " to_zone: int) -> String:\n\treturn str(to_zone)\n")
    wrapped_zone = head + ("func on_when_invading(ctx: EffectContext, _from_zone: int,\n"
                           "\t\tto_zone: int) -> void:\n\tif to_zone != 6:\n\t\treturn\n")
    wrapped_meta = head + ("func on_when_invading(ctx: EffectContext,\n\t\t_from_zone: int,"
                           " _to_zone: int) -> void:\n"
                           "\tif ctx.metadata.get(\"crush_destroyed_battle_card\", false):\n\t\tpass\n")
    commented = zone + ("\n\n# func when_invading_copy_variant(_ctx: EffectContext, _from_zone: int,"
                        " to_zone: int) -> String:\n#\treturn str(to_zone)\n")
    cases = {"alike": (alike, False), "zone": (zone, True), "metadata": (meta, True),
             "declared": (declared, False), "none": (head + "func on_enter(_ctx) -> void:\n\tpass\n", False),
             "wrapped header, to_zone": (wrapped_zone, True),
             "wrapped header, metadata": (wrapped_meta, True),
             "commented-out override": (commented, True)}
    bad = ["%s -> %s" % (name, not want) for name, (src, want) in cases.items() if flagged(src) != want]
    unparsed = head + "func on_when_invading(ctx: EffectContext, _from_zone: int,\n"
    try:
        flagged(unparsed)
        bad.append("unparseable header -> no error")
    except UnparsedHeader:
        pass
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found, unparsed = [], []
    for path in gd_ratchet.card_scripts():
        with open(os.path.join(gd_ratchet.ROOT, path), encoding="utf-8") as fh:
            try:
                if flagged(fh.read()):
                    found.append(path)
            except UnparsedHeader as err:
                unparsed.append((path, str(err)))
    for path in found:
        print("WHEN INVADING READS ITS STEP  %s  (override when_invading_copy_variant:"
              " what makes this copy play differently)" % path)
    for path, header in unparsed:
        print("UNPARSED on_when_invading HEADER  %s  %s  (the guard cannot tell what it reads)"
              % (path, header))
    if found or unparsed:
        return 1
    print("when invading copy variants: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
