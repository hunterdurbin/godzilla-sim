# Lesson 05 — Battle card

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Play a battle card (rank no higher than the zone of your opponent's monster)
and counter the opponent's monster with your total counter power.

**End condition:** your counter phase counters the opponent's monster and
their rank II monster becomes their invading monster.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Lesson file: `assets/tutorial/lessons/05_battle_card.json`
(hunterdurbin/godzilla-sim-issue-tracker#165). Saved snapshot:
`assets/tutorial/boards/lesson_05_battle_card.json` (F4 Save lesson…;
rebuilt by `.claude/skills/verify/scenarios/build_lesson_05_snapshot.gd`).

Your fourth turn. The opponent invaded 2 zones once and now stands in zone 6.
You played a Super-X earlier.

Turn **7** · turn player **P1** · phase **MAIN**, sub-phase 0 (sub-phase 0 runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 4**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: Zone 1: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (6): ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2); ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD01-016 Heat Ray (strategy 1, inv 1)
- Discard pile (1): ESD02-006 Godzilla(1995)
- Deck (42, top → bottom): positions 1–42: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×4, ESD02-009 ×2, ESD02-010 ×4, ESD02-011 ×4, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×4

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 6**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (1): ESD01-007 Godzilla(2023)
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×4, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · `P2.Zone6` (their Godzilla(2023)) · bottom
   "Your opponent's monster is in **zone 6**. That number is your limit: you
   may play battle cards of **rank 6 or lower**." (8.2.1; Q70)
2. **explain** · card **ESD02-012 Mechagodzilla(1993)** @ `Player1Hand`,
   enlarged · callouts: *rank* (7) · top
   "Mechagodzilla is rank 7 and Destoroyah Perfect Form is rank 8: too high
   for now. They become playable when the opponent comes closer." (8.2.1)
3. **explain** · card **ESD02-009 Super-X** @ `Player1Hand`, enlarged ·
   callouts: *rank* (4), *counter power* (3000) · top
   "Super-X is rank 4, so you can play it. It adds 3000 counter power."
   (8.2.1, 2.7.1)
4. **explain** · `P1.Zone1` + `P1.CPDisplay` · top
   "You already have a Super-X in zone 1: 3000. The opponent's threat level
   is 6000. A second Super-X makes **6000**, and equal is enough to counter."
   (7.4.2, 7.4.3; Q88)
5. **action** · `ActionPanel/Row1/PlayBattle` · top
   "Play Super-X into **zone 2**, behind your monster. (Your monster destroys
   your own battle cards in the zones it moves into, so zones behind it are
   safe.)"
   - Allowed action: `PLAY_BATTLE` **ESD02-009** from hand → **P1 Zone 2**
     (Play Battle → card → zone, or drag the card onto `P1.Zone2`).
   - Fixed prompt answers: zone = Zone 2.
   (10.5.2.1.2, 11.3.3; Q42, Q75)
6. **explain** · `P1.CPDisplay` · top
   "Your counter power is now 6000." (7.4.2)
7. **action** · `ActionPanel/Row2/EndMain` · top
   "Press **End Main**. The counter phase comes next."
   - Allowed action: `PASS`.
8. **explain** · `P1.CPDisplay` + `P2.RageDisplay` · centre · *narrates:*
   your counter check (the lesson file holds the engine there through this
   step: the wait sits on step 9, Open question 3)
   "**Counter!** 6000 counter power against 6000 threat. A counter is not
   optional: whenever you have enough, it happens." (7.4.3; Q88, Q92)
9. **explain** · `P2.Zone5` · bottom · *waits for:* your counter check
   (reaching it lets the counter run)
   "A monster countered in zone 6, 7 or 8 is pushed back to the zone behind.
   Zone 6 → zone 5." (5.15.1.1, 4.4.5.1; Q89)
10. **explain** · `P2.Zone5` (now Godzilla(2023) rank II) + `P2.MonsterInfo` · bottom
    "Then their next rank comes out of their monster deck and goes on top.
    Rank II, threat 8000. They have two ranks left." (5.15.1.2, 4.7.2; Q55, Q90)
11. **explain** · spotlight none · centre · *waits for:* your end-phase
    advance (holds the board still through steps 9–10)
    "Battle cards win the counter phase. Lesson complete."

## Scripted opponent moves

None. (The opponent's only choice, the rank II monster, has one candidate:
ESD01-002.)

## Rules cited

- 2.7.1 counter power. 4.4.5.1 zone 6 is in front of zone 5. 4.7.2 the new
  invading monster goes on top. 5.15.1.1 countered in 6–8 moves behind.
  5.15.1.2 next rank, same trait, from the monster deck. 7.4.2–7.4.3 sum and
  compare. 8.2.1 battle rank ≤ opponent monster's zone. 10.5.2.1.2 a battle
  card goes to a zone your monster does not occupy. 11.3.3 crush.
- Q42: "Q: When a monster card advances through multiple zones, are the battle cards in those zones all destroyed? A: Yes, they will be destroyed."
- Q55: "Q: When a monster card is countered, can you play a higher ranked monster card from the hand instead of the Monster Deck? A: No, you may not."
- Q70: "Q: What are the conditions for using a battle card in my hand? A: You may use a battle card if the rank of the battle card, indicated in the upper-left corner, is equal to or lower than the number of the zone in which the opponent's monster card is in. For example, if the opponent's monster card is in zone 4, you may use rank 1 to 4 battle cards."
- Q75: "Q: When playing a battle card, can I place it in any zone? A: Yes, you may. However, you cannot place it in a zone with a monster card present."
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q89: "Q: Which happens first: retreating due to being countered or ranking up due to being countered? A: Retreating will happen first."
- Q90: "Q: After a successful counter and the ranking up of the opponent's monster card, can I immediately counter the new monster card as well? A: No, you may not."
- Q92: "Q: Can I choose not to counter the opponent's monster card even if my Counter Power is high enough? A: No, you may not."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#165); the maintainer may still
override them.

1. **Super-X's Enter.** Super-X has 【Awakening 4】【Enter】 "If this card is
   in zone 8, reduce your opponent's rage by 1". Played into zone 2 it does
   nothing, but the engine may still log the trigger. Acceptable noise, or
   pick a vanilla card? (ESD02 has no vanilla rank ≤6 battle card; ESD01's
   Shinseimaru is vanilla but the player deck would change.)
   **Kept Super-X.** The engine opens no prompt; the log shows one line,
   "Super-X · Enter · Awakening 4 (no effect)", under the play.
2. **Fixed zone vs teaching choice.** hunterdurbin/godzilla-sim-issue-tracker#152 row 27 fixes the zone (zone 2). Zone 3
   would also be safe this turn (behind the monster's zone 4); only zones 5–8
   would be crushed later. Fine to fix zone 2?
   **Fixed to zone 2** (row 27): the action step allows Super-X into zone 2
   only; zone 3 is refused like any other zone.
3. **Rank-up narration timing.** Steps 9–10 narrate engine results inside
   your counter phase (Lesson 03, Open question 1).
   **Settled with two waits** (the runner shows a waiting step after its
   event and lets the engine go when the step is reached;
   `scripts/tutorial/README.md` § Waits). Step 8 narrates the counter
   before it happens, so its counter-check wait moved to step 9: the engine
   is held at the counter check while step 8 is read (threat still 6000)
   and the counter runs as step 9 shows. The goal waits for your end-phase
   advance, so the board stays as the counter left it (rank II in zone 5,
   your monster still in zone 4) through steps 9–10; the advance runs
   behind the Lesson complete screen, up to the opponent's main phase.
