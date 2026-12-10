#!/usr/bin/env python3
"""A card whose text is mandatory offers no skip on its prompts.

An effect is mandatory unless its text says otherwise (Q333 "Q: Is this
effect mandatory? A: Yes." for EBP02-010 / EBP02-057; Q189 for EBP01-034 /
ESD02-003; Q596 for EBP04-039). Such a card's prompts must not offer a skip
while a legal choice exists (hunterdurbin/godzilla-sim-issue-tracker#140);
with no legal choice the card asks nothing and nothing happens.

Reads every card in scripts/cards/sets/card_set_*.gd (English description)
plus its Japanese text in translations/cards.csv, and flags a per-card
script that calls a prompt primitive with its skip enabled when no card
using that script has optional wording. Reminder text in parentheses is
ignored (<Burst>'s "(You can play this card from rank III...)" says nothing
about the card's own effects).

Optional wording:
  - EN "may", "up to", "you can" (not "you can't"), and the cost colon "：" ("Discard 1 card：
    do Y" — Q165: "For effects that say "by doing X, do Y," you may choose
    not to do X.");
  - JA てよい (may), N枚/つ/体まで (up to N), ことで (by doing X — Q165),
    できる (can).

Skip-enabled prompt calls. The skip argument of each primitive is read from
its signature in scripts/effects/effect_handler.gd: every facade function
with an `allow_skip` or `up_to` parameter is checked, a call skipping it
taking the default (some default to `true`: search_discard,
choose_discard_card, select_from_cards). Literal `false` is the only way to
turn a skip off; any other value, a variable included, counts as on. Also
flagged: `select_cards_from_pool` with a literal `min_count` of 0, and every
call of the always-optional choose_up_to_count / play_from_discard_or_skip,
and a skip offered as a choice option: a `tr("STR_..SKIP..")` string key
(STR_EFF_BTN_SKIP, STR_EFF_MOVE_BATTLE_OR_SKIP, ...) in the script.
search_deck is NOT checked: a deck search may always fail to find — rule
5.8.1.2 "If information other than the number of cards is specified, there
is no guarantee that there are cards with that information in the deck."
and Q462 "Q: If a valid card exists in the deck when searching, can you
choose not to find it? A: Yes, you may."

The check is per card, not per ability: optional wording anywhere in a card's
text clears every prompt in its script.

ALLOWED keeps the exceptions, keyed `<script>::<primitive>` or
`<script>::skip option <STR key>` (one entry
covers every such call in that script), each with its reason; an entry that
no longer matches a flagged call fails the check, so the list only shrinks.

Usage: python3 scripts/tools/check_card_mandatory_prompts.py
"""
import csv
import os
import re
import sys

from gd_ratchet import (EFFECTS_DIR, ROOT, SETS_DIR, card_scripts, cards_in,
                        paren_body, read_lines, split_top_level)

CARDS_CSV = os.path.join(ROOT, "translations", "cards.csv")
HANDLER = os.path.join(EFFECTS_DIR, "effect_handler.gd")

SKIP_PARAMS = ("allow_skip", "up_to")
# Deck searches may fail to find (5.8.1.2, Q462): not a skip of a mandatory choice.
EXEMPT = {"search_deck"}
# Optional by definition: no skip argument to turn off.
ALWAYS_OPTIONAL = ("choose_up_to_count", "play_from_discard_or_skip")
# min_count (by name) of literal 0 lets the player pick none.
POOL_PRIMITIVE = "select_cards_from_pool"

# "<script>::<primitive>" -> why the skip is right although the card text has
# no optional wording.
ALLOWED = {}

SKIP_STRING_RE = re.compile(r"\btr\(\s*\"(STR_\w*SKIP\w*)\"")
FUNC_DEF_RE = re.compile(r"^\s*(?:static\s+)?func\s+\w+\s*\(")
REMINDER_RE = re.compile(r"\([^()]*\)|（[^（）]*）")
OPTIONAL_EN = re.compile(r"\bmay\b|\bup to\b|\byou can\b(?!['’]t|not)|：", re.I)
OPTIONAL_JA = re.compile(r"てよい|[0-9０-９]+(?:枚|つ|体)まで|ことで|できる")


def is_optional(en, ja):
    """Does a card's text (EN description, JA description) have optional
    wording outside its reminder text?"""
    return bool(OPTIONAL_EN.search(REMINDER_RE.sub("", en))
                or OPTIONAL_JA.search(REMINDER_RE.sub("", ja)))


def prompt_signatures(handler_text):
    """{primitive: (index of its skip argument or None, default or "true",
    is_min_count)} from effect_handler.gd's text: every func with an
    allow_skip / up_to parameter (minus EXEMPT), the ALWAYS_OPTIONAL ones,
    and POOL_PRIMITIVE's min_count."""
    sigs = {name: (None, "true", False) for name in ALWAYS_OPTIONAL}
    for m in re.finditer(r"^func\s+(\w+)\s*\(", handler_text, re.M):
        name = m.group(1)
        body = paren_body(handler_text, m.end() - 1)
        if name in EXEMPT or body is None:
            continue
        for i, param in enumerate(split_top_level(body[0])):
            pname = param.split(":")[0].split("=")[0].strip()
            default = param.split("=", 1)[1].strip() if "=" in param else None
            if pname in SKIP_PARAMS:
                sigs[name] = (i, default or "", False)
            elif name == POOL_PRIMITIVE and pname == "min_count":
                sigs[name] = (i, default or "", True)
    return sigs


def skip_calls(text, sigs):
    """Primitive names of the skip-enabled prompt calls in comment-stripped
    script text, one per call, in order."""
    call_re = re.compile(r"\b(%s)\s*\(" % "|".join(sorted(sigs)))
    found = []
    for m in call_re.finditer(text):
        line_start = text.rfind("\n", 0, m.start()) + 1
        if FUNC_DEF_RE.match(text[line_start:m.end()]):
            continue
        body = paren_body(text, m.end() - 1)
        if body is None:
            continue
        args = split_top_level(body[0])
        name = m.group(1)
        idx, default, is_min = sigs[name]
        value = "true" if idx is None else (args[idx] if len(args) > idx else default)
        if (value == "0") if is_min else (value != "false"):
            found.append(name)
    # A skip offered as a choice option ("... or skip", a Skip button).
    found.extend("skip option " + key for key in SKIP_STRING_RE.findall(text))
    return found


def violations(cards, texts, script_calls):
    """cards: [(id, script, en)]; texts: {id: ja}; script_calls: {script:
    [primitive]}. One (script, primitive, card ids) per flagged call."""
    by_script = {}
    for card_id, script, en in cards:
        if script is not None:
            by_script.setdefault(script, []).append((card_id, en))
    found = []
    for script, calls in sorted(script_calls.items()):
        users = by_script.get(script, [])
        if any(is_optional(en, texts.get(cid, "")) for cid, en in users):
            continue
        ids = ", ".join(cid for cid, _ in users) or "no card"
        found.extend((script, name, ids) for name in calls)
    return found


def apply_allowed(found, allowed):
    """(hits not in allowed, allowed keys matching no hit)."""
    keys = {"%s::%s" % (script, name) for script, name, _ in found}
    new = [h for h in found if "%s::%s" % h[:2] not in allowed]
    stale = sorted(k for k in allowed if k not in keys)
    return new, stale


def self_test():
    ok = True

    def expect(label, got, want):
        nonlocal ok
        if got != want:
            ok = False
            print("SELF-TEST mismatch (%s): got %r, want %r" % (label, got, want))

    handler = "\n".join([
        "func select_zone_target(player_id: int, t: int, z: Array[int], prompt: String, allow_skip: bool = false, card_id: String = \"\") -> int:",
        "func search_discard(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:",
        "func search_deck(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:",
        "func select_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:",
        "func destroy_zone_targets(player_id: int, t: PlayerState, f: Callable, count: int, prompt: String, up_to: bool = false) -> Array:",
        "func select_cards_from_pool(player_id: int, m: Array, a: Array, prompt: String, min_count: int, max_count: int = -1) -> Array:",
        "func play_from_discard(player_id: int, card: Dictionary, zone: int) -> void:",
    ])
    sigs = prompt_signatures(handler)
    expect("signatures", sigs, {
        "select_zone_target": (4, "false", False), "search_discard": (3, "true", False),
        "select_hand_card": (3, "false", False), "destroy_zone_targets": (5, "false", False),
        "select_cards_from_pool": (4, "", True),
        "choose_up_to_count": (None, "true", False),
        "play_from_discard_or_skip": (None, "true", False)})

    script = "\n".join([
        "func on_enter(ctx):",
        "\tvar z = await ctx.effect_handler.select_zone_target(0, 0, zones, tr(\"P\"), true)",
        "\tvar y = await ctx.effect_handler.select_zone_target(0, 0, zones, tr(\"P\"))",
        "\tvar c = await ctx.effect_handler.search_discard(0, func(c): return f(c, 1), tr(\"P\"))",
        "\tvar d = await ctx.effect_handler.search_discard(0, f, tr(\"P\"), false)",
        "\tvar e = await ctx.effect_handler.select_hand_card(0, f, tr(\"P\"), skip)",
        "\tvar u = await ctx.effect_handler.destroy_zone_targets(0, o, f, 2, tr(\"P\"), true)",
        "\tvar p = await ctx.effect_handler.select_cards_from_pool(0, m, a, tr(\"P\"), 0, 2)",
        "\tvar q = await ctx.effect_handler.select_cards_from_pool(0, m, a, tr(\"P\"), 2)",
        "\tvar s = await ctx.effect_handler.search_deck(0, f, tr(\"P\"))",
        "\tawait ctx.effect_handler.play_from_discard_or_skip(0, card, tr(\"P\"))",
        "\tvar o = await ctx.effect_handler.select_choice(0, [tr(\"A\"), tr(\"STR_EFF_BTN_SKIP\")], tr(\"P\"))",
        "func select_zone_target(a, b, c, d, allow_skip = true):",
    ])
    expect("skip_calls", skip_calls(script, sigs), [
        "select_zone_target", "search_discard", "select_hand_card", "destroy_zone_targets",
        "select_cards_from_pool", "play_from_discard_or_skip", "skip option STR_EFF_BTN_SKIP"])

    expect("may", is_optional("You may draw 1 card.", ""), True)
    expect("up to", is_optional("Destroy up to 2 cards.", ""), True)
    expect("you can't", is_optional("You can't play this card.", ""), False)
    expect("cost colon", is_optional("Discard 1 card： draw 2.", ""), True)
    expect("mandatory", is_optional("Move 1 battle card to an unoccupied zone.", "移動させる。"), False)
    expect("reminder only", is_optional("<Burst3> (You can play this card from rank III.) Draw 1.",
                                        "<強襲Ⅲ>(これは等級Ⅲから出現できる。) １枚引く。"), False)
    expect("JA てよい", is_optional("", "破壊してよい。"), True)
    expect("JA N枚まで", is_optional("", "２枚まで手札に戻す。"), True)
    expect("JA まで advance", is_optional("", "エリア６まで前進させる。"), False)
    expect("JA ことで", is_optional("", "手札を１枚捨てることで、破壊する。"), True)
    expect("JA できない", is_optional("", "出現できない。"), False)

    cards = [("A-001", "s/a.gd", "Move 1 battle card."),       # planted violation
             ("A-002", "s/b.gd", "You may move 1 battle card."),
             ("A-003", "s/c.gd", "Move 1 battle card.")]
    calls = {"s/a.gd": ["select_zone_target"], "s/b.gd": ["select_zone_target"], "s/c.gd": []}
    found = violations(cards, {}, calls)
    expect("planted violation", found, [("s/a.gd", "select_zone_target", "A-001")])
    expect("JA optional clears it", violations(cards, {"A-001": "移動させてよい。"}, calls), [])
    expect("ALLOWED clears it, stale entry fails",
           apply_allowed(found, {"s/a.gd::select_zone_target": "r", "s/z.gd::search_discard": "r"}),
           ([], ["s/z.gd::search_discard"]))
    if not ok:
        print("SELF-TEST failed")
    return ok


def load_cards():
    cards = []
    for fname in sorted(os.listdir(SETS_DIR)):
        if fname.startswith("card_set_") and fname.endswith(".gd"):
            with open(os.path.join(SETS_DIR, fname), encoding="utf-8") as f:
                cards.extend(cards_in(f.read()))
    texts = {}
    with open(CARDS_CSV, encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            key = row["keys"]
            if key.startswith("CARD_") and key.endswith("_DESC"):
                texts[key[len("CARD_"):-len("_DESC")]] = row["ja"]
    return cards, texts


def main():
    if not self_test():
        return 1
    with open(HANDLER, encoding="utf-8") as f:
        sigs = prompt_signatures(f.read())
    cards, texts = load_cards()
    script_calls = {}
    for path in card_scripts():
        calls = skip_calls("\n".join(read_lines(path)), sigs)
        if calls:
            script_calls[path.replace(os.sep, "/")] = calls
    new, stale = apply_allowed(violations(cards, texts, script_calls), ALLOWED)
    for script, name, ids in new:
        print("%s: %s (%s): offers a skip, but the card text has no optional wording"
              % (script, name, ids))
    for k in stale:
        print("stale ALLOWED entry (no such skip-enabled call): %s" % k)
    if new or stale:
        print("\nAn effect is mandatory unless its text says \"may\" / \"up to\" (JA てよい /"
              " まで; Q333): pass allow_skip = false (up_to = false) while a legal choice"
              " exists, or add the call to ALLOWED in this script with its reason.")
        return 1
    n = sum(len(c) for c in script_calls.values())
    print("card mandatory prompts: OK (%d skip-enabled prompt calls, all on cards with"
          " optional wording or ALLOWED)" % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
