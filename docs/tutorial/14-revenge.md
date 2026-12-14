# Lesson 14 — Keyword: Revenge

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Revenge】 happens when its card goes from the field to the discard pile —
destroyed by an effect or crushed by a monster's movement. Crush your own
Dorat on purpose to get a monster card back.

**End condition:** Dorat's Revenge has resolved and ESD05-001
King Ghidorah(1991) is back in your hand.

## Starter decks

- You (P1): **ESD05** King Ghidorah (EBP02-058 Dorat, rank 2, 【Revenge】,
  ×4 in the list seeded by hunterdurbin/godzilla-sim-issue-tracker#154 (`DecklistManager.default_decklist_texts()` on `feat/tutorial`)).
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Turn 17. You have been countered twice (rank III, zone 3). Your Dorat waits in
zone 4, right in front of your monster.

Turn **17** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD05)

- Invading monster (bottom → top): EBP02-047 King Ghidorah(1991) → EBP02-048 King Ghidorah(1991) → ESD05-001 King Ghidorah(1991); position **Zone 3**; rage **0**
- Monster deck: ESD05-002 King Ghidorah(1991)
- Zones: Zone 4: EBP02-058 Dorat (battle 2, CP 1,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (7): ESD05-004 Godzillasaurus (battle 5, CP 3,000, inv 1); ESD05-004 Godzillasaurus (battle 5, CP 3,000, inv 1); ESD05-003 Dorat (battle 3, CP 2,000, inv 1); EBP02-071 Godzilla vs. King Ghidorah (strategy 4, inv 1); ESD05-005 Constructed Future (strategy 6, inv 2); EBP02-058 Dorat (battle 2, CP 1,000, inv 1); EBP02-046 King Ghidorah(1965) (monster III, threat 23,000, inv 1)
- Discard pile (2): ESD05-001 King Ghidorah(1991); EBP02-046 King Ghidorah(1965)
- Deck (40, top → bottom): positions 1–40: the rest of the list in card-id order — EBP02-045 ×4, EBP02-046 ×2, EBP02-047 ×3, EBP02-048 ×3, EBP02-049 ×4, EBP02-058 ×2, EBP02-065 ×2, EBP02-066 ×3, EBP02-068 ×2, EBP02-071 ×2, EPR-014 ×2, ESD05-001 ×2, ESD05-002 ×2, ESD05-003 ×3, ESD05-004 ×2, ESD05-005 ×2

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023); position **Zone 6**; rage **0**
- Monster deck: ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 8: ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (0): empty
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×4, ESD01-008 ×4, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · card **EBP02-058 Dorat** @ `P1.Zone4`, enlarged · callouts:
   *text* (【Revenge】) · top
   STR_TUTORIAL_L14_STEP_01 (12.7.1, 12.7.2; Q272)
2. **explain** · `P1.Zone3` + `P1.Zone4` · top
   STR_TUTORIAL_L14_STEP_02 (11.3.3; Q40, Q272)
3. **action** · `ActionPanel/Row2/Invade` · top
   STR_TUTORIAL_L14_STEP_03
   - Allowed action: `INVADE` discarding **ESD05-004** from hand.
   - Fixed prompt answers: hand card = ESD05-004 (the action's own card);
     Revenge pick from discard = **ESD05-001** King Ghidorah(1991)
     (`search_cards`).
4. **explain** · `P1.Zone4` + `P1.DiscardInfo` · top
   STR_TUTORIAL_L14_STEP_04 (12.7.2, 5.12.1.1; Q247)
5. **explain** · `Player1Hand` · top
   STR_TUTORIAL_L14_STEP_05 (8.5.1, 8.4.1)
6. **explain** · spotlight none · centre
   STR_TUTORIAL_L14_STEP_06 (12.7.2, 12.7.3; Q245, Q246, Q273)

## Scripted opponent moves

None.

## Rules cited

- 5.12.1.1 a card leaving a zone for the discard pile is destroyed. 8.4.1
  gain rage. 8.5.1 play a monster. 11.3.3 crush. 12.7.1–12.7.2 【Revenge】:
  placed into the discard pile from the field, other than by duplicate card
  processing; 12.7.3 not when stacked underneath.
- Q40: "Q: Is a battle card considered destroyed if it is sent to the discard pile as a result of a monster card advancing or being countered? A: Yes, it is destroyed."
- Q245: "Q: Does 【Revenge】 activate during both your turn and your opponent’s turn? A: Yes, they do."
- Q246: "Q: Does 【Revenge】 also activate when a battle card is overwritten/replaced? A: No, it does not."
- Q247: "Q: If a monster advances multiple zones due to a card effect or invading, which resolves first: 【Revenge】 triggered by destroyed cards, or the monster’s advancement? A: The monster’s remaining advancement is resolved first. After all advancement is complete, resolve 【Revenge】."
- Q272: "Q: What is 【Revenge】? A: This is an ability that triggers when the card is destroyed by a card effect or by a monster’s movement. It can activate during either player’s turn, but it must be destroyed by an effect or movement. It does not activate if destroyed by replacing a battle card."
- Q273: "Q: If a card with 【Revenge】 is stacked underneath another card, and the top card is destroyed by an effect or by a monster’s movement, does the 【Revenge】 of the card underneath activate? A: No, it does not."

## Open questions

Resolved while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#174,
`assets/tutorial/lessons/14_revenge.json`):

1. **Self-crush as the lesson's trick.** Settled by the maintainer
   (`README.md` § Maintainer decisions, 7): Lesson 14 crushes your own
   Dorat, so no opponent move is scripted.
2. **Two prompts in one action.** Works as written, with no engine change:
   the invasion's crush puts Dorat's 【Revenge】 into the same check timing
   the invasion resolves in (after the whole advance, Q247), so its
   `search_cards` prompt opens before `GameEvents.action_resolved` and the
   step's fixed answer applies to it (#152 row 18 amendment: the Revenge
   pick is a fixed answer of the action step). The search offers both
   《King Ghidorah》 monster cards in the discard pile; the step allows only
   King Ghidorah(1991) (King Ghidorah(1965) and Skip are refused, and pulse
   the dialog on the board). Step 3's text names the pick, as Lesson 10
   step 4 names its Enter target.
3. **`A → B` spotlights in steps 2 and 4.** Step 2 has no event and step 4's
   (the crush and the Revenge) happens inside the action step, before it
   shows, so each lights both elements at once (as Lesson 10 step 5).
4. **Callouts.** The battle frame has one *text* anchor (`CardAnatomy`),
   so the script's *【Revenge】 text* callout is *text*.
5. **Wording changed from the draft** (for the maintainer's pass): step 1
   says "goes from the field to your discard pile, you may return 1" (the
   goal's wording; the draft's "up to 1" read oddly with a single pick);
   step 3 adds "For Dorat's 【Revenge】, take back King Ghidorah(1991)"
   (item 2); step 4 is told in the present tense as it shows after the
   pick ("King Ghidorah(1991) comes back from your discard pile to your
   hand") and brackets its "【Revenge】!"; steps 2 and 6 bracket 【Revenge】,
   and step 6 says "does not happen" instead of "does not work".
