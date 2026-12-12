# Lesson 11 — Keyword: Awakening

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Awakening N】 abilities work only while your monster is in zone N or
beyond. Invade to switch one on and win the counter.

**End condition:** your counter phase counters the opponent's monster.

## Starter decks

- You (P1): **ESD01** Godzilla Minus One (ESD01-009 Reinforcements,
  【Awakening 4】).
- Opponent (P2): **ESD04** Destoroyah (the list seeded by hunterdurbin/godzilla-sim-issue-tracker#154 (`DecklistManager.default_decklist_texts()` on `feat/tutorial`)).

## Preset board

Your third turn. The opponent invaded 2 zones on their first turn.

Turn **5** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 3**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 1: ESD01-009 Reinforcements (battle 4, CP 2,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (6): ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1)
- Discard pile (0): empty
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×4, ESD01-007 ×4, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

**P2 (opponent, top board `Player2Board`)** (ESD04)

- Invading monster (bottom → top): ESD04-001 Destoroyah Juvenile Form; position **Zone 5**; rage **0**
- Monster deck: ESD04-002 Destoroyah Aggregate Form, ESD04-003 Destoroyah Flying Form, ESD04-004 Destoroyah Perfect Form
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD04-002 Destoroyah Aggregate Form (monster II, threat 10,000, inv 1); ESD04-003 Destoroyah Flying Form (monster III, threat 21,000, inv 1); ESD04-004 Destoroyah Perfect Form (monster IV, threat 35,000, inv 2); ESD04-005 Godzilla(1995) (battle 7, CP 12,000, inv 2); ESD04-002 Destoroyah Aggregate Form (monster II, threat 10,000, inv 1)
- Discard pile (1): ESD04-005 Godzilla(1995)
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — EBP01-049 ×4, EBP01-054 ×4, EBP01-059 ×2, EBP01-060 ×2, EBP01-062 ×4, EBP01-064 ×3, EBP01-065 ×2, EBP01-077 ×1, EBP02-030 ×4, EBP02-033 ×4, EBP02-034 ×4, EBP02-037 ×4, ESD04-002 ×1, ESD04-003 ×2, ESD04-004 ×1, ESD04-006 ×2

## Steps

1. **explain** · card **ESD01-009 Reinforcements** @ `P1.Zone1`, enlarged ·
   callouts: *counter power* (2000), *【Awakening 4】 text* · top
   "Reinforcements has **【Awakening 4】**: +3000 counter power, but only
   while your monster is in zone 4 or beyond." (12.4.1, 12.4.2; Q152)
2. **explain** · `P1.Zone3` + `P1.CPDisplay` · top
   "Your monster is in zone 3, so it's asleep: 2000 counter power. Their
   monster's threat level is 5000." (7.4.2)
3. **explain** · card **ESD01-015 Operation Wadatsumi** @ `Player1Hand`,
   enlarged · callouts: *invasion icon* (1) · top
   "Invade one zone: discard a card with a 1." (8.6.1)
4. **action** · `ActionPanel/Row2/Invade` · top
   "Press **Invade** and discard Operation Wadatsumi."
   - Allowed action: `INVADE` discarding **ESD01-015** from hand.
5. **explain** · `P1.Zone4` + `P1.CPDisplay` · top
   "Zone 4: Reinforcements awakens. 2000 + 3000 = **5000**." (12.4.2, 10.3.3)
6. **action** · `ActionPanel/Row2/EndMain` · top
   "Press **End Main**."
   - Allowed action: `PASS`.
7. **explain** · `P2.Zone5` · bottom · *waits for:* your counter check
   "5000 against 5000: **countered**. Their monster is in zone 5, so it
   doesn't move back, but it ranks up." (7.4.3, 5.15.1.1, 5.15.1.2; Q88, Q91)
8. **explain** · spotlight none · centre
   "Awakening rewards moving forward. Lesson complete."

## Scripted opponent moves

None. (The opponent's rank-up has one candidate, ESD04-002.)

## Rules cited

- 5.15.1.1 only zones 6–8 move back; 5.15.1.2 rank-up. 7.4.2–7.4.3 counter
  phase. 8.6.1 invasion. 10.3.3 an ability active under a condition is
  inactive while the condition is not met. 12.4.1–12.4.2 【Awakening (N)】
  active only while your monster's zone number is N or greater.
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q91: "Q: If I counter a monster card in zone 5 or before, will it retreat? A: No, it will not."
- Q152: "Q: What is the 【Awakening】 icon? A: This icon indicates an ability that becomes active when your monster card is in or beyond a specified zone. For example, with 【Awakening 6】, it is active if your monster is in Zone 6, 7, or 8."

## Open questions

1. **ESD04 as a second opponent deck.** ESD04 is used because its rank II
   (ESD04-002) has no 【Enter】, so the opponent's rank-up doesn't hit your
   board. Keep, or use ESD02 (whose rank II 【Enter】 would destroy
   Reinforcements)? Maintainer's call.
2. **CPDisplay live update.** Step 5 needs `P1.CPDisplay` to refresh right
   after the invasion (continuous effect), not only in the counter phase.
