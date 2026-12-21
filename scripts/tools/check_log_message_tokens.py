#!/usr/bin/env python3
"""log_message carries GameLog tokens only.

`TurnManager.log_message` and `EffectHandler.log_message` are declared
`(token: Dictionary)`: every listener (ReplayRecorder, the board log, the
headless server's broadcast buffer, the bot sim's [SimEvents]) takes a GameLog
token, and each viewer renders it in their own locale (`GameLog.render`). A
String emitted there -- `tr("STR_...")`, already translated on the host --
misses the typed replay listener and shows the host's language to a client
(hunterdurbin/godzilla-sim-issue-tracker#45).

Flags every `log_message.emit(` under scripts/ and scenes/ whose argument
does not start with a `GameLog.` call (the argument may sit on the next
line). A new kind of log line gets a GameLog builder + `render` case. No
allow-list -- the tree is clean. RELAYS names the re-emits of tokens built
elsewhere, by file and exact argument: ChangeFinish emits the GameLog
tokens its Change factories were handed (`token.duplicate()`, ADR 0013),
the builder call sitting at the operation; EnterZone emits an effect play's
line before its Overload from `_entry_token`, the one builder of a play's
line (the GameLog call sits there; settle logs it everywhere else);
CardMover's `_log_effect_discard` logs `_effect_discard_token`'s line by
hand for the zone operations not settled yet (T2b step 3). Any other emit
in those files is checked like everywhere else.

Usage: python3 scripts/tools/check_log_message_tokens.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

SCAN_DIRS = ("scripts", "scenes")
EMIT_RE = re.compile(r"\blog_message\s*\.\s*emit\s*\(\s*")
TOKEN_RE = re.compile(r"GameLog\s*\.\s*\w+\s*\(")
# File -> {the exact emit argument it may relay: why}.
RELAYS = {
    "scripts/effects/change_finish.gd": {
        "token.duplicate()": "settle emits the GameLog tokens a Change was built with",
    },
    "scripts/effects/enter_zone.gd": {
        "_entry_token(player.player_id,card,zone_idx,source,by_effect)":
            "an effect play onto a stack logs its line before the Overload, from the play line's one builder",
    },
    "scripts/effects/card_mover.gd": {
        "effect_discard_line": "_log_effect_discard logs _effect_discard_token's line by hand for the zone operations that do"
                " not settle yet (hunterdurbin/godzilla-sim-issue-tracker#262 T2b step 3)",
    },
}


def gd_files():
    for scan in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, scan)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def emit_argument(text, start):
    """The emit's argument text from `start` (just past `emit(`) to its
    closing parenthesis, whitespace collapsed."""
    depth = 0
    for i in range(start, len(text)):
        c = text[i]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return re.sub(r"\s+", "", text[start:i])
            depth -= 1
    return re.sub(r"\s+", "", text[start:])


def violations(path, lines):
    relayed = RELAYS.get(path, {})
    text = "\n".join(lines)
    for m in EMIT_RE.finditer(text):
        if TOKEN_RE.match(text, m.end()):
            continue
        if emit_argument(text, m.end()) in relayed:
            continue
        line_no = text.count("\n", 0, m.start()) + 1
        yield "%s:%d  %s" % (path, line_no, lines[line_no - 1].strip())


def self_test():
    cases = {
        '\tlog_message.emit(GameLog.turn_start(1, 0))': False,
        '\th.log_message.emit(GameLog.invaded(pid, cid))': False,
        '\teffect_handler.log_message.emit(\n\t\tGameLog.gained_rage(pid, 1, cid))': False,
        '\tctx.effect_handler.log_message .emit( GameLog .invade1_blocked())': False,
        '\teffect_handler.log_message.emit(tr("STR_AH_INVADE1_BLOCKED"))': True,
        '\tctx.effect_handler.log_message.emit(\n\t\ttr("STR_X_FMT") % [a, b])': True,
        '\tlog_message.emit("raw text")': True,
        '\tlog_message.emit(token)': True,
        '\tlog_message.connect(_on_log_message)': False,
        strip_comment('\tx()  # log_message.emit(tr("STR_X"))'): False,
    }
    bad = [src for src, expect in cases.items()
           if bool(list(violations("x.gd", src.split("\n")))) != expect]
    # The relay is exempt only in its file, and only for its exact argument.
    relay = "scripts/effects/change_finish.gd"
    relay_cases = [
        (relay, '\t\t\th.log_message.emit(token.duplicate())', False),
        (relay, '\t\t\th.log_message.emit( token.duplicate() )', False),
        (relay, '\th.log_message.emit(tr("STR_X"))', True),
        (relay, '\th.log_message.emit("raw text")', True),
        (relay, '\th.log_message.emit(token)', True),
        (relay, '\th.log_message.emit(token.duplicate().merged({"a": 1}))', True),
        (relay, '\th.log_message.emit(GameLog.turn_start(1, 0))', False),
        ("x.gd", '\th.log_message.emit(token.duplicate())', True),
        ("scripts/effects/enter_zone.gd",
         '\th.log_message.emit(_entry_token(player.player_id, card, zone_idx, source, by_effect))', False),
        ("scripts/effects/enter_zone.gd", '\th.log_message.emit(token.duplicate())', True),
        ("scripts/effects/enter_zone.gd", '\th.log_message.emit(_entry_token(pid, card, 0, source, true))', True),
        ("x.gd", '\th.log_message.emit(_entry_token(player.player_id, card, zone_idx, source, by_effect))', True),
        ("scripts/effects/card_mover.gd", '\t\th.log_message.emit(effect_discard_line)', False),
        ("scripts/effects/card_mover.gd", '\t\th.log_message.emit(line)', True),
        ("scripts/effects/card_mover.gd", '\t\th.log_message.emit(token)', True),
        ("x.gd", '\t\th.log_message.emit(effect_discard_line)', True),
    ]
    bad += ["%s: %s" % (path, src) for path, src, expect in relay_cases
            if bool(list(violations(path, src.split("\n")))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        found.extend(violations(path, lines))
    for v in found:
        print("LOG_MESSAGE without a GameLog token  " + v)
    if found:
        print("\nEmit a GameLog token: add a builder + render case to"
              " scripts/replay/game_log.gd (reuse the STR key; a FMT key's"
              " args become token fields).")
        return 1
    print("log_message emits: OK (all GameLog tokens)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
