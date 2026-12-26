# Lesson 13 — Keyword: Evolution

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Evolution N】【trait】: at the beginning of your main phase, a battle card
may fetch a battle card with that trait and rank N or lower from your deck and
stack it on top of itself.

**End condition:** Mothra(imago)(1992) sits on top of Mothra(larva)(1992) in
your zone 1.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla (Mothra(larva) → Mothra(imago)).
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Your fourth turn, at the **beginning of the main phase** (MAIN, sub-phase 0)
so the Evolution trigger fires when the lesson starts.

Turn **7** · turn player **P1** · phase **MAIN**, sub-phase 0 (Resolve Effects — the beginning of the main phase, 7.3.1) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 4**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: Zone 1: ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (6): ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2)
- Discard pile (0): empty
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×4, ESD02-007 ×3, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×4, ESD02-011 ×4, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×4

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 6**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (1): ESD01-007 Godzilla(2023)
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×4, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · card **ESD02-007 Mothra(larva)(1992)** @ `P1.Zone1`,
   enlarged · callouts: *counter power* (1000), *text* (【Evolution 5】
   《Mothra》) · top
   STR_TUTORIAL_L13_STEP_01
   (12.6.1, 12.6.2; Q121, Q176, Q177, Q185, Q198)
   - The Evolution search is already open (the board starts at the
     beginning of the main phase); it is parked while this step is read
     (Open question 2).
2. **action** · `P1.Zone1` (the Evolution search) · top
   STR_TUTORIAL_L13_STEP_02 (12.6.2; Q180)
   - Allowed action: the deck search pick
     `{"choice": "search_cards", "card": "ESD02-010"}`, Mothra(imago)(1992).
     Evolving is that pick; declining is the search's Skip (Open question 2).
3. **explain** · `P1.Zone1` · top
   STR_TUTORIAL_L13_STEP_03 (5.17.1, 3.2.3.1; Q54)
4. **explain** · `Player1Hand` · top
   STR_TUTORIAL_L13_STEP_04 (12.2.2; Q239)
5. **explain** · spotlight none · centre
   STR_TUTORIAL_L13_STEP_05 (Q180, Q182)

## Scripted opponent moves

None.

## Rules cited

- 3.2.3.1 only the top card of a stack counts. 5.17.1 evolve = play the new
  card on top. 12.2.2 【Enter】. 12.6.1–12.6.2 【Evolution (rank)】【(trait)】:
  at the beginning of your main phase, may search, reveal, play by stacking,
  shuffle.
- Q54: "Q: Does the Counter Power of battle cards in a stack (due to abilities such as "Evolution") add up? A: No, they do not. Only the top-most card is present in the zone, so only that card's abilities and Threat Level is considered."
- Q121: "Q: With Evolution, am I able to evolve into a lower ranked card or the same card? A: Yes, you may. For example, with Evolution 4, you may choose a rank 3 or lower card or the same card as long as the Trait conditions are met."
- Q176: "Q: What is the 【Evolution】 icon? A: This icon indicates that the card has the 【Evolution】 ability. 【Evolution】 allows the card to become a stronger battle card over time. For example, with 【Evolution 5 (Mothra)】, at the start of your Main Phase, if this card is in a zone, you may play a Rank 5 or lower “Mothra” battle card from your deck on top of it."
- Q177: "Q: With Evolution, can you choose to evolve into a lower-ranked card or the same card? A: Yes, you may. For example, with 【Evolution 4】, you may play a Rank 3 or lower card. If trait conditions are met, you may also play a card with the same name."
- Q180: "Q: Can you choose not to evolve at the start of the Main Phase? A: Yes, you may."
- Q182: "Q: Can you place an Evolution target from your hand onto an existing base card in a zone as an Evolution? A: No, you may not."
- Q185: "Q: When is “at the start of the Main Phase”? A: This timing is after the Start Phase ends and before taking actions in the Main Phase."
- Q198: "Q: Can you only evolve into the cards specified in parentheses in the text? A: No. That explanation is intended to simplify starter deck play. As long as the conditions are met, you may evolve into other valid cards."
- Q239: "Q: At the start of the Main Phase, if multiple battle cards with 【Evolution】 are resolved and one evolves into a card with an 【Enter】 ability, in what order are that 【Enter】 effect and the other Evolution (B) resolved? A: You may resolve them in any order you choose. For example, if the evolved card has an “draw 1 card” 【Enter】 ability, you may resolve that first, or resolve Evolution B first."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#173); the maintainer may still
override them.

1. **Shuffle breaks the fixed deck order.** Settled 2026-12-10
   (hunterdurbin/godzilla-sim-issue-tracker#152 amendments): shuffles in a
   lesson come from the snapshot's `game_seed` (1); Restart reloads it. No
   no-shuffle mode. The search shuffles the deck (12.6.2) and Mothra(imago)'s
   【Enter】 then draws **ESD02-014 The Legend of Infant Island**: the headless test
   pins it and checks a Restart draws it again; the board runs drew it too,
   but nothing asserts that there (the shuffle uses the global RNG, so any
   new RNG use before the pick could change it). Step 4 does not name the
   card, so the lesson does not depend on which card is drawn.
2. **Spotlight for an engine prompt.** Settled 2026-12-10
   (hunterdurbin/godzilla-sim-issue-tracker#152 row 18 amendment): the
   Evolution prompt is an action step with a fixed answer. The engine has no
   separate "evolve?" yes/no: 【Evolution】 opens the deck search at once
   (`CardMover.perform_evolution` → `search_deck`), so "yes" *is* picking a
   card; "no" is Skip (searched, nothing chosen: the deck is shuffled) or
   "Don't evolve" (no search, no shuffle: Q124;
   hunterdurbin/godzilla-sim-issue-tracker#341). The step's one game action
   is therefore the pick, `{"choice": "search_cards", "card": "ESD02-010"}`;
   Skip, "Don't evolve" and every other card are refused. The search opens as the lesson loads, while
   step 1 is shown: the lesson layer parks it and brings it back on step 2,
   where the step dialog collapses to its header (every gallery prompt does),
   so step 1's text also names the card to pick. The board's action buttons
   now start disabled until the engine first awaits an action
   (`GameBoard._ready`): they used to show enabled while a match loaded at
   the beginning of the main phase resolved its start-of-main abilities.
3. **Larva also a valid pick.** The search offers it (Q177: the same card
   is allowed), and step 1 says so; the fixed answer refuses it, as an
   action step refuses every other game action.
4. **Q198 note.** Not in the text, as drafted.
5. **No waits.** The search and its 【Enter】 resolve before the main
   phase's player actions; steps 3-5 read the board they leave, and the
   engine then waits on your first main-phase action behind the Lesson
   complete screen.
6. **Wording changed from the draft** (for the maintainer's pass): step 1
   says "stack it on top of this card" for "stack it on top", "Any such
   card works" for "Any 《Mothra》 battle card of rank 5 or lower works",
   and adds "This time, pick Mothra(imago)(1992)." (item 2: the step
   dialog collapses while the search is open); step 2 is rewritten to
   "Evolve: pick Mothra(imago)(1992) from your deck." (item 2: there is no
   yes/no, the pick is the yes); step 4 says "it was played through
   Evolution, so you draw 1 card" for "played through Evolution, you draw 1
   card"; step 5 is rewritten to "【Evolution】 works at the beginning of
   each of your main phases while the card is in a zone. It's optional, and
   the new card always comes from your deck, never from your hand." (the
   draft's "every main phase" read as both players' main phases; 12.6.2
   says "your main phase").
