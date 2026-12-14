# Lesson 10 — Keyword: Enter

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Enter】 is an ability that happens when its card is played. Play a monster
card whose Enter destroys an opponent's battle card.

**End condition:** Godzilla(2023)'s Enter has resolved and the opponent's
Super-X is in their discard pile.

## Starter decks

- You (P1): **ESD01** Godzilla Minus One (ESD01-006 shows Enter on a monster
  you play from hand).
- Opponent (P2): **ESD02** Heisei Series Godzilla.

## Preset board

Turn 15. You have been countered twice and are rank III in zone 4.

Turn **15** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023) → ESD01-003 Godzilla(2023); position **Zone 4**; rage **0**
- Monster deck: ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (7): ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1); ESD01-007 Godzilla(2023) (monster IV, threat 38,000, inv 2); ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2)
- Discard pile (4): ESD01-005 Godzilla(2023); ESD01-009 Reinforcements; ESD01-011 Godzilla(2023); ESD01-008 Shinseimaru
- Deck (39, top → bottom): positions 1–39: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×2, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×3, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

**P2 (opponent, top board `Player2Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984) → ESD02-002 Godzilla(1989); position **Zone 5**; rage **0**
- Monster deck: ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: Zone 7: ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); Zone 8: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-003 Godzilla(1992) (monster III, threat 18,000, inv 1)
- Discard pile (2): ESD02-013 Destoroyah Perfect Form; ESD02-010 Mothra(imago)(1992)
- Deck (41, top → bottom): positions 1–41: the rest of the list in card-id order — ESD01-016 ×2, ESD02-003 ×2, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×4, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×3

## Steps

1. **explain** · card **ESD01-006 Godzilla(2023)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (III), *text* (【Burst 2】 and 【Enter】) · top
   STR_TUTORIAL_L10_STEP_01 (12.2.1, 12.2.2; Q150)
2. **explain** · `P2.Zone8` + `P2.Zone7` · bottom
   STR_TUTORIAL_L10_STEP_02 (2.3.2.2)
3. **explain** · `P1.Zone4` · top
   STR_TUTORIAL_L10_STEP_03 (8.5.1; Q145)
4. **action** · `ActionPanel/Row2/PlayMonster` + `P2.Zone8` · top
   STR_TUTORIAL_L10_STEP_04
   - Allowed action: `PLAY_MONSTER` **ESD01-006** from hand.
   - Fixed prompt answers: hand card = ESD01-006 (the action's own card);
     Enter target = **P2 Zone 8** (ESD02-009 Super-X; `select_zone` 7).
5. **explain** · `P2.Zone8` + `P2.DiscardInfo` · bottom
   STR_TUTORIAL_L10_STEP_05 (5.12.1; Q61)
6. **explain** · `P1.RageDisplay` · top
   STR_TUTORIAL_L10_STEP_06 (8.5.1.1; Q87)
7. **explain** · spotlight none · centre
   STR_TUTORIAL_L10_STEP_07 (Q94, Q117)

## Scripted opponent moves

None.

## Rules cited

- 2.3.2.2 battle ranks. 5.12.1 destroy. 8.5.1 same rank and trait; 8.5.1.1
  +1 rage. 12.2.1–12.2.2 【Enter】 = "when this card is played, (effect)".
- Q61: "Q: If I have a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: No, they may not, zone 8 is the final line of defense against your opponent's monster card. If a battle card is present in your zone 8, your opponent will not achieve a Victory through Invasion."
- Q87: "Q: What are the advantages of playing a new monster card from your hand during the Main Phase? A: Some advantages include playing monster cards with a higher Threat Level or to trigger "Enter" abilities. When a monster card is played from the hand, you'll also gain 1 Rage."
- Q94: "Q: Does a monster card's "Enter" ability trigger when it ranks up after being countered? A: Yes, they do."
- Q117: "Q: Do "Enter" abilities trigger when a card appears due to another card's ability, or from the monster deck? A: Yes, they do."
- Q145: "Q: Can a card with 【Burst】 be played normally instead of using Burst? A: Yes. If you do, it is not returned during the End Phase."
- Q146: "Q: During the Main Phase, can you play a 【Burst】 monster with the same rank as your current monster using Burst instead of playing it normally? A: No, you may not."
- Q150: "Q: What is the 【Enter】 icon? A: This icon indicates an ability that triggers when this card is placed in a zone."

## Open questions

Resolved while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#170,
`assets/tutorial/lessons/10_enter.json`):

1. **Burst on the same card.** Checked in the engine: a Burst play is only
   detected by a rank mismatch (`RulesEngine.get_playable_monsters`,
   `PlayActions`), so at rank III ESD01-006 is played normally with no
   prompt (Q146: "During the Main Phase, can you play a 【Burst】 monster
   with the same rank as your current monster using Burst instead of
   playing it normally? A: No, you may not."); the headless test checks no
   Burst card is recorded. ESD01-006 stays. The board does offer ESD01-007
   (【Burst 3】, playable by Burst from rank III) under Play Monster; the
   step refuses it like any other game action (the test's wrong-action
   probe). Step 1's text names 【Burst 2】 in one aside, so the callout's
   second keyword isn't a mystery; Lesson 12 teaches it.
2. **Target prompt during an action step.** Works as written: the Enter's
   `select_zone` prompt opens on their board with zone 8 as its only valid
   zone (Mechagodzilla(1993) is rank 7), and the step's fixed answer
   allows only that zone (row 27). Step 4 also lights `P2.Zone8` and its
   text names the pick, as Lesson 09 step 5 does, so the target is shown
   before the prompt opens.
3. **Callouts.** The monster frame has one *text* anchor
   (`CardAnatomy`, callouts are per frame), so the script's separate
   *【Enter】 text* and *【Burst 2】 text* callouts are one *text* callout.
4. **`P2.Zone8 → P2.DiscardInfo` in step 5.** The destruction happens
   inside the action step, before step 5 shows, so there is no moment to
   move the light on: step 5 lights both at once.
5. **No waits.** The whole lesson is P1's main phase: no engine moment
   or scripted move to wait on, and nothing runs after the action.
6. **Wording changed from the draft** (for the maintainer's pass): step 1
   adds the 【Burst 2】 aside (item 1), step 4 adds "For its Enter, choose
   their zone 8" (item 2), and step 5 adds "and goes to their discard
   pile" (the spotlight's second element, item 4).
