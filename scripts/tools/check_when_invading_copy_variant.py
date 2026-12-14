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


def reads_step(text):
    """True when the source's on_when_invading reads its zone params or
    ctx.metadata."""
    chunk = gd_ratchet.func_chunks(text).get("on_when_invading")
    if chunk is None:
        return False
    sig = gd_ratchet.func_signature(chunk.header)
    if sig is None:
        return False
    names = [PARAM_RE.match(p).group(1) for p in sig[1][1:] if PARAM_RE.match(p)]
    if any(not n.startswith("_") for n in names):
        return True
    body = "\n".join(gd_ratchet.strip_comment(l) for l in chunk.body.split("\n"))
    return bool(METADATA_RE.search(body))


def flagged(text):
    return reads_step(text) and "func when_invading_copy_variant(" not in text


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
    cases = {"alike": (alike, False), "zone": (zone, True), "metadata": (meta, True),
             "declared": (declared, False), "none": (head + "func on_enter(_ctx) -> void:\n\tpass\n", False)}
    bad = ["%s -> %s" % (name, not want) for name, (src, want) in cases.items() if flagged(src) != want]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    for path in gd_ratchet.card_scripts():
        with open(os.path.join(gd_ratchet.ROOT, path), encoding="utf-8") as fh:
            if flagged(fh.read()):
                found.append(path)
    for path in found:
        print("WHEN INVADING READS ITS STEP  %s  (override when_invading_copy_variant:"
              " what makes this copy play differently)" % path)
    if found:
        return 1
    print("when invading copy variants: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
