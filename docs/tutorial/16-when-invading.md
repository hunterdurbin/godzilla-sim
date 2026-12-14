# Lesson 16 — Keyword: When Invading

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson (a keyword a starter deck shows well, per
hunterdurbin/godzilla-sim-issue-tracker#152 row 8). Conventions:
[README](README.md#conventions).

## Goal

【When Invading】 abilities happen after your monster advances by invading —
once for each zone invaded when the card says so. Strip the opponent's rage
and counter them.

**End condition:** your counter phase counters the opponent's monster.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla (ESD02-005 Godzilla(1993)).
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Turn 17. You have been countered twice and played Godzilla(1993) from your
hand on an earlier turn; the opponent has 2 rage.

Turn **17** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984) → ESD02-002 Godzilla(1989) → ESD02-003 Godzilla(1992) → ESD02-005 Godzilla(1993); position **Zone 3**; rage **0**
- Monster deck: ESD02-004 Godzilla(1994)
- Zones: Zone 1: ESD02-010 Mothra(imago)(1992) (battle 5, CP 5,000, inv 2); Zone 2: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (7): ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); ESD02-008 Battra(larva) (battle 3, CP 2,000, inv 1)
- Discard pile (2): ESD02-012 Mechagodzilla(1993); ESD02-011 Battra(imago)
- Deck (38, top → bottom): positions 1–38: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×3, ESD02-008 ×3, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×3, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023); position **Zone 6**; rage **2**
- Monster deck: ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1); ESD01-014 Godzilla Emerges (strategy 6, inv 1)
- Discard pile (2): ESD01-005 Godzilla(2023); ESD01-007 Godzilla(2023)
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×4, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×1, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · `P2.RageDisplay` + `P1.CPDisplay` · centre
   STR_TUTORIAL_L16_STEP_01 (3.4.5, 7.4.2; Q79)
2. **explain** · card **ESD02-005 Godzilla(1993)** @ `P1.Zone3`, enlarged ·
   callouts: *【When Invading】 text* · top
   STR_TUTORIAL_L16_STEP_02 (12.3.1, 12.3.2; Q136, Q137)
3. **action** · `ActionPanel/Row2/Invade` · top
   STR_TUTORIAL_L16_STEP_03
   - Allowed action: `INVADE` discarding **ESD02-013** from hand.
4. **explain** · `P1.Zone5` + `P2.RageDisplay` · top
   STR_TUTORIAL_L16_STEP_04 (12.3.2, 3.4.4; Q45, Q382)
5. **action** · `ActionPanel/Row2/EndMain` · top
   STR_TUTORIAL_L16_STEP_05
   - Allowed action: `PASS`.
6. **explain** · `P2.Zone5` · bottom · *waits for:* your counter check
   (reaching it lets the counter run)
   STR_TUTORIAL_L16_STEP_06 (7.4.3, 5.15.1.1, 5.15.1.2; Q88, Q89)
7. **explain** · spotlight none · centre · *waits for:* your end-phase
   advance (holds the board still through step 6, Open question 4)
   STR_TUTORIAL_L16_STEP_07 (12.3.1, 12.3.2.1; Q32, JA Q140)

## Scripted opponent moves

None. (Their rank-up has one candidate, ESD01-003, which has no 【Enter】.)

## Rules cited

- 3.4.4 rage never goes below 0. 3.4.5 rage threat. 5.15.1.1 zone 6 moves
  back to 5; 5.15.1.2 rank-up. 7.4.2–7.4.3 counter phase. 12.3.1–12.3.2
  【When invading】 = "when this invading monster advances from an invasion";
  12.3.2.1 no trigger if it could not advance.
- Q32: "Q: If an advancement is stopped for any reason, does the "When Invading" effect still activate? A: No, the effect does not activate. An invasion will always result in advancing."
- Q45: "Q: When advancing two zones, do abilities resolve after advancing into the first of the two zones? A: No, they do not. The ability will activate after advancing through all the required zones."
- Q79: "Q: When checking the Threat Level of a monster card, should I include any increases from Rage or card abilities? A: Yes, they will be included."
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q89: "Q: Which happens first: retreating due to being countered or ranking up due to being countered? A: Retreating will happen first."
- Q136: "Q: What is the 【When Invading】 icon? A: This icon indicates an ability that triggers after this monster card advances as a result of invading."
- Q137: "Q: Which resolves first: the 【When Invading】 effect, or the monster card’s advancement from invading? A: Monster card effects that activate as a result of advancing will activate first."
- Q140 (Japanese original, `qa-ja.txt`; the English answer does not answer the question): 「Q: エンドフェイズの前進やカードの効果による前進でも【進攻時】は発動しますか？ A: いいえ、発動しません。 あくまでも進攻によって前進する必要があります。」
- Q381: "Q: For an ability that triggers “each time 【Rage】 increases,” if Rage increases by 3 at once, can you resolve the effect three times together? A: No, you may not. In general, effects are resolved one at a time. If the effect can be shortcut, it may be, but if each resolution changes the outcome (such as discarding cards from the top of the deck), you must resolve them one at a time."
- Q382: "Q: For abilities like 【When Invading】 or “When this advances,” if a monster advances multiple zones at once, can you resolve the multiple triggered effects together? A: No, you may not. In general, effects are resolved one at a time. If the effect can be shortcut, it may be, but if each resolution changes the outcome, you must resolve them individually."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#176); the maintainer may still
override them.

1. **Q140: English answer is mistranslated.** EN Q140: "Q: Does 【When
   Invading】 also trigger from advancement during the End Phase or from card
   effects? A: Resolve all advancement first, then resolve the 【When
   Invading】 ability." The Japanese original says no (quoted under Rules
   cited), matching 12.3.1. Step 7 cites the Japanese ruling; flag if the
   maintainer prefers rule numbers only.
   **Kept as written:** step 7 cites JA Q140 next to 12.3.1 and 12.3.2.1
   (CLAUDE.md § Game rules: the Japanese original settles the wording).
2. **Extra lesson or not.** When Invading is not in hunterdurbin/godzilla-sim-issue-tracker#152 row 8's list; it is added
   because ESD01 and ESD02 both lean on it. Keep, drop, or move earlier
   (it's the most common keyword in ESD01/ESD02)? Maintainer's call.
   **Kept as the optional last lesson** (README § Maintainer decisions 1).
   As the last lesson, its Lesson complete screen has no Continue, only
   Lessons.
3. **RageDisplay live update.** Step 4 needs `P2.RageDisplay` to show
   rage 0 and threat 8,000 right after the invasion resolves, not only in
   the counter phase. **Already the case:** the rage display is re-read on
   every board sync after the 【When Invading】 reductions; no engine change.
4. **Counter narration timing.** Step 6 narrates the counter's results
   inside your counter phase (as Lesson 11, Open question 3). **Settled with
   two waits:** step 6 waits for your counter check, and reaching it lets
   the counter run, so the step shows the countered board (rank III in zone
   5); the goal waits for your end-phase advance, so the board stays as the
   counter left it while step 6 is read.
5. **Order prompt between the two copies.** Step 3's invade 2 puts two
   copies of Godzilla(1993)'s 【When Invading】 in standby, and the engine
   asked the player which to resolve first: two identical options, which
   the action step refused. **Engine fix (maintainer decision):** copies of
   one 【When Invading】 ability that play alike share a copy key and
   resolve in step order with no prompt (Q381's copy policy; Q382 "If the
   effect can be shortcut, it may be"); copies that play differently
   (`CardEffect.when_invading_copy_variant`: EBP05-002's step into zone 6,
   EBP01-007's crush) still prompt. Guarded by
   `scripts/tools/check_when_invading_copy_variant.py`.
6. **Wording changed from the draft** (for the maintainer's pass; the text
   is `translations/strings.csv`): step 1 says "Their monster's threat
   level is 8000, plus 2 rage (10000): 18000" instead of "Their monster:
   threat 8000 + 2 rage (10000) = 18000"; step 4 says "Their threat level is
   back to 8000" instead of "Their threat is back"; step 5 adds "The counter
   phase comes next."; step 6 says "Their monster goes back from zone 6 to
   zone 5, and it ranks up." instead of "Zone 6 → zone 5, and they rank
   up."; step 7 says "happens" instead of "fires". Steps 4 and 7 bracket
   【When Invading】.
