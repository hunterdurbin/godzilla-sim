# Lesson 15 — Keyword: Dominate

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Dominate】 abilities work only while your monster's zone number is the same
as or higher than the opponent's monster's (12.10.2). Catch up and switch one
on.

**End condition:** your counter phase counters the opponent's monster.

## Starter decks

- You (P1): **ESD03** Godzilla 2026 (ESD03-006 Godzilla(2023), rank 3 battle,
  【Dominate】 +3000; list: the list seeded by hunterdurbin/godzilla-sim-issue-tracker#154 (`DecklistManager.default_decklist_texts()` on `feat/tutorial`)).
- Opponent (P2): **ESD04** Destoroyah.

## Preset board

Turn 9. You were countered once (rank II, zone 4); the opponent is rank I in
zone 5.

Turn **9** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD03)

- Invading monster (bottom → top): ESD03-001 Godzilla(2026) → ESD03-002 Godzilla(2026); position **Zone 4**; rage **0**
- Monster deck: ESD03-003 Godzilla(2026), ESD03-004 Godzilla(2026)
- Zones: Zone 1: ESD03-006 Godzilla(2023) (battle 3, CP 2,000, inv 2); every other zone empty
- Strategy zones: both empty
- Hand (6): ESD03-008 Humanity's Crime and Punishment (strategy 7, inv 1); ESD03-007 Godzilla(2026) (battle 6, CP 5,000, inv 1); ESD03-006 Godzilla(2023) (battle 3, CP 2,000, inv 2); ESD03-006 Godzilla(2023) (battle 3, CP 2,000, inv 2); ESD03-008 Humanity's Crime and Punishment (strategy 7, inv 1); ESD03-007 Godzilla(2026) (battle 6, CP 5,000, inv 1)
- Discard pile (0): empty
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — EBP01-002 ×4, EBP01-003 ×3, EBP01-009 ×3, EBP01-029 ×2, EBP01-030 ×3, EBP01-075 ×2, ESD01-005 ×3, ESD01-012 ×4, ESD01-016 ×4, ESD03-002 ×3, ESD03-003 ×3, ESD03-004 ×3, ESD03-005 ×3, ESD03-006 ×1, ESD03-007 ×1, ESD03-008 ×1

**P2 (opponent, top board `Player2Board`)** (ESD04)

- Invading monster (bottom → top): ESD04-001 Destoroyah Juvenile Form; position **Zone 5**; rage **0**
- Monster deck: ESD04-002 Destoroyah Aggregate Form, ESD04-003 Destoroyah Flying Form, ESD04-004 Destoroyah Perfect Form
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD04-002 Destoroyah Aggregate Form (monster II, threat 10,000, inv 1); ESD04-003 Destoroyah Flying Form (monster III, threat 21,000, inv 1); ESD04-004 Destoroyah Perfect Form (monster IV, threat 35,000, inv 2); ESD04-005 Godzilla(1995) (battle 7, CP 12,000, inv 2); ESD04-002 Destoroyah Aggregate Form (monster II, threat 10,000, inv 1)
- Discard pile (0): empty
- Deck (45, top → bottom): positions 1–45: the rest of the list in card-id order — EBP01-049 ×4, EBP01-054 ×4, EBP01-059 ×2, EBP01-060 ×2, EBP01-062 ×4, EBP01-064 ×3, EBP01-065 ×2, EBP01-077 ×1, EBP02-030 ×4, EBP02-033 ×4, EBP02-034 ×4, EBP02-037 ×4, ESD04-002 ×1, ESD04-003 ×2, ESD04-004 ×1, ESD04-005 ×1, ESD04-006 ×2

## Steps

1. **explain** · card **ESD03-006 Godzilla(2023)** @ `P1.Zone1`, enlarged ·
   callouts: *counter power* (2000), *【Dominate】 text* · top
   STR_TUTORIAL_L15_STEP_01 (12.10.1, 12.10.2; JA Q647)
2. **explain** · `P1.Zone4` + `P2.Zone5` · centre
   STR_TUTORIAL_L15_STEP_02 (12.10.2, 10.3.3, 7.4.2)
3. **action** · `ActionPanel/Row2/Invade` · top
   STR_TUTORIAL_L15_STEP_03 (8.6.1)
   - Allowed action: `INVADE` discarding **ESD03-008** from hand.
4. **explain** · `P1.Zone5` + `P1.CPDisplay` · top
   STR_TUTORIAL_L15_STEP_04 (12.10.2)
5. **action** · `ActionPanel/Row2/EndMain` · top
   STR_TUTORIAL_L15_STEP_05
   - Allowed action: `PASS`.
6. **explain** · `P2.Zone5` · bottom · *waits for:* your counter check
   (reaching it lets the counter run)
   STR_TUTORIAL_L15_STEP_06 (7.4.3, 5.15.1.1, 5.15.1.2; Q88, Q91)
7. **explain** · spotlight none · centre · *waits for:* your end-phase
   advance (holds the board still through step 6, Open question 4)
   STR_TUTORIAL_L15_STEP_07

## Scripted opponent moves

None. (The opponent's rank-up has one candidate, ESD04-002, which has no
【Enter】.)

## Rules cited

- 5.15.1.1 only zones 6–8 move back; 5.15.1.2 rank-up. 7.4.2–7.4.3 counter
  phase. 8.6.1 invasion. 10.3.3 a conditional ability is inactive while its condition is not
  met. 12.10.1–12.10.2 【Dominate】: active if your monster's zone number is
  equal to or greater than the opponent monster's.
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q91: "Q: If I counter a monster card in zone 5 or before, will it retreat? A: No, it will not."
- Q647 (Japanese Q&A, `qa-ja.txt`; no English ruling on Dominate yet): 「Q: 【圧倒】のアイコンは何ですか？ A: 「あなたの怪獣カードいるエリアが、相手の怪獣カードのいるエリア以降にいれば有効になる」能力であることを示すアイコンです。 例えば相手の怪獣カードがエリア６にいる場合、あなたの怪獣カードがエリア６以降、つまり６、７、８のいずれかにいれば【圧倒】が有効になります。」

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#175); the maintainer may still
override them.

1. **Same shape as Lesson 11.** Awakening and Dominate use the same
   "invade, then counter" exercise, on purpose, to contrast them. Merge into
   one lesson, or keep two? Maintainer's call.
   **Kept both** (README § Maintainer decisions 6).
2. **ESD03 reachability.** Rank II at turn 9 means the opponent countered you
   once early; plausible but not shown. **Left as is:** the lesson does not
   narrate how the board came about.
3. **ESD03-001 under the stack.** Its 【When Invading】 is on the rank I card
   under the stack and does not apply (3.2.3.1). Fine, but the stack inspector
   will show it. **Left as is:** the invasion discards a strategy card, so
   even ESD03-001's own condition (a monster card discarded) would not be
   met; the headless test checks your rage stays 0.
4. **Rank-up narration timing** (as Lesson 11, Open question 3). **Settled
   with two waits:** step 6 waits for your counter check, and reaching it
   lets the counter run, so the step shows the countered board (rank II in
   zone 5); the goal waits for your end-phase advance, so the board stays as
   the counter left it while step 6 is read.
5. **CPDisplay live update.** Step 4 needs `P1.CPDisplay` to show 5,000 right
   after the invasion. **Already the case** (Lesson 11, Open question 2): the
   board's CP number is RulesEngine's counter sum, re-read on every board
   sync; no engine change.
6. **ESD03-007's 【Dominate】 in hand.** After the invasion your two
   Godzilla(2026) battle cards in hand show a −1 rank badge: their own
   【Dominate】 (you invaded this turn) lets them be played one rank lower.
   The lesson does not mention it, and step 5 refuses the play. A possible
   follow-up for the wording pass: name it in step 4 as a second Dominate
   ability that just switched on.
7. **Wording changed from the draft** (for the maintainer's pass; the text
   is `translations/strings.csv`): step 1 names Godzilla(2023) instead of
   "this battle card" and says "but only while your monster's zone number
   is the same as or higher than your opponent's monster's" instead of
   "while … is equal to or higher than … zone number" (an interim "in the
   same zone as your opponent's monster, or further" was dropped: each
   player has their own zones, and 12.10.2 compares zone numbers); step 2 says "You are in zone 4 and they are in zone 5" and
   "2000 counter power against their threat level of 5000"; step 3 says
   "which has a 1 in its invasion icon" instead of "(invasion icon 1)";
   step 4 says "level" instead of "equal counts" and "5000 counter power";
   step 5 adds "The counter phase comes next."; step 6 says "Their monster
   is in zone 5, so it doesn't move back, but it ranks up." instead of
   "Zone 5 doesn't move back; they rank up."; step 7 says "compares yours
   with your opponent's" instead of "compares you with your opponent".
   Steps 2, 4 and 7 bracket 【Dominate】 and 【Awakening】.
