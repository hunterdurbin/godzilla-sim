# Lesson 08 — Counter phase

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Do the counter-phase sum yourself — all your battle cards' counter power,
including card bonuses, against the opponent's threat level including rage —
and win by countering a monster that has no next rank.

**End condition:** the game ends with **victory through countering** for you.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Late game, turn 21. The opponent has been countered three times and is rank
IV with an empty monster deck; you are rank III.

Turn **21** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984) → ESD02-002 Godzilla(1989) → ESD02-003 Godzilla(1992); position **Zone 5**; rage **0**
- Monster deck: ESD02-004 Godzilla(1994)
- Zones: Zone 1: ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2); Zone 3: ESD02-010 Mothra(imago)(1992) (battle 5, CP 5,000, inv 2); Zone 4: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); Zone 8: ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (9): ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); ESD02-008 Battra(larva) (battle 3, CP 2,000, inv 1); ESD02-011 Battra(imago) (battle 6, CP 5,000, inv 1)
- Discard pile (6): ESD02-013 Destoroyah Perfect Form; ESD02-010 Mothra(imago)(1992); ESD02-009 Super-X; ESD02-011 Battra(imago); ESD02-005 Godzilla(1993); ESD02-006 Godzilla(1995)
- Deck (31, top → bottom): positions 1–31: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×2, ESD02-006 ×2, ESD02-007 ×3, ESD02-008 ×3, ESD02-009 ×2, ESD02-010 ×2, ESD02-011 ×2, ESD02-012 ×2, ESD02-014 ×3, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023) → ESD01-003 Godzilla(2023) → ESD01-004 Godzilla(2023); position **Zone 7**; rage **1**
- Monster deck: empty
- Zones: Zone 2: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); Zone 8: ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (8): ESD01-007 Godzilla(2023); ESD01-007 Godzilla(2023); ESD01-006 Godzilla(2023); ESD01-005 Godzilla(2023); ESD01-011 Godzilla(2023); ESD01-011 Godzilla(2023); ESD01-009 Reinforcements; ESD01-016 Heat Ray
- Deck (35, top → bottom): positions 1–35: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×2, ESD01-006 ×2, ESD01-007 ×2, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×2, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×1

## Steps

1. **explain** · `P2.Zone7` + `P2.MonsterInfo` · bottom
   "Your opponent's monster is rank IV and their monster deck is empty. If
   you counter it now, they have no next rank, and **you win**."
   (5.15.1.2.1, 5.15.1.2.2, 1.2.1.2; Q288)
2. **explain** · `P2.RageDisplay` · bottom
   "Their threat level: 38000, plus 1 rage = 5000 more. **43000**."
   (3.4.5; Q79)
3. **explain** · `P1.CPDisplay` · top
   "Your counter power is the total of **all your battle cards**: 13000 +
   5000 + 3000 + 10000 = **31000**. Your monster's own threat level doesn't
   count." (7.4.2, 7.4.2.1; Q93)
4. **explain** · card **ESD02-012 Mechagodzilla(1993)** @ `P1.Zone8`,
   enlarged · callouts: *counter power* (5000), *text* (both bonuses) · top
   "Why is your zone 8 Mechagodzilla worth 10000? Its text: +5000 while the
   opponent's monster is rank IV or higher, and +3000 more when it is in the
   same column as their monster." (2.9.1, 10.8.1.5)
5. **explain** · `P1.Zone2` + `P2.Zone7` · centre
   "Your zone 2 is in the same column as their zones 4 and 7. Their monster
   is in zone 7. A Mechagodzilla in your zone 2 gets both bonuses:
   **13000**." (4.4.5.4; Q153)
6. **action** · `ActionPanel/Row1/PlayBattle` · top
   "Play your second Mechagodzilla into **zone 2**. (Rank 7: their monster is
   in zone 7, so it's allowed.)"
   - Allowed action: `PLAY_BATTLE` **ESD02-012** from hand → **P1 Zone 2**.
   - Fixed prompt answers: zone = Zone 2.
   (8.2.1; Q70)
7. **explain** · `P1.CPDisplay` · top
   "31000 + 13000 = **44000**, against 43000. In any other zone it would add
   only 10000: 41000, not enough." (7.4.2, 7.4.3)
8. **action** · `ActionPanel/Row2/EndMain` · top
   "Press **End Main**."
   - Allowed action: `PASS`.
9. **explain** · `P2.Zone4` · bottom · *narrates:* your counter check (the
   lesson file holds the engine there through this step: the wait sits on
   step 10, Open question 4)
   "Counter! First their monster is pushed back from zone 7 to zone 4…"
   (7.4.3, 5.15.1.1, 4.4.5.1; Q88, Q89)
10. **explain** · `P2.MonsterInfo` · bottom · *waits for:* your counter
    check (reaching it lets the counter run, and the game ends)
    "…then they must take a rank V monster from their monster deck. There is
    none. **Victory through countering!**" (5.15.1.2, 5.15.1.2.1,
    5.15.1.2.2; Q288)
11. **explain** · spotlight none · centre · *waits for:* game over
    "Count every bonus, count their rage, and the counter phase wins games.
    Lesson complete."

## Scripted opponent moves

None.

## Rules cited

- 1.2.1.2 lose when unable to play a new monster when countered. 2.9.1 text.
  3.4.5 rage threat. 4.4.5.1 zone 7 is in front of zone 4. 4.4.5.4 your zone
  2 ↔ their zones 4 and 7. 5.15.1.1 move behind; 5.15.1.2 next rank;
  5.15.1.2.1 none → that player loses; 5.15.1.2.2 victory through
  countering. 7.4.2 sum the counter power of battle cards in your zones;
  7.4.2.1 monster threat not added; 7.4.3 counter if ≥. 8.2.1 battle rank
  vs the opponent monster's zone. 10.8.1.5 value-changing continuous effects
  apply.
- Q70: "Q: What are the conditions for using a battle card in my hand? A: You may use a battle card if the rank of the battle card, indicated in the upper-left corner, is equal to or lower than the number of the zone in which the opponent's monster card is in. For example, if the opponent's monster card is in zone 4, you may use rank 1 to 4 battle cards."
- Q79: "Q: When checking the Threat Level of a monster card, should I include any increases from Rage or card abilities? A: Yes, they will be included."
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q89: "Q: Which happens first: retreating due to being countered or ranking up due to being countered? A: Retreating will happen first."
- Q93: "Q: Will my own monster card participate in countering? A: No, it will not."
- Q153: "Q: What does “same column” mean? A: “Same column” refers to zones aligned vertically. For example, your Zones 3 and 8 correspond to your opponent’s Zones 8 and 3 as the same column."
- Q288: "Q: If your monster is countered and there are no monster cards in your Monster Deck that share a required trait to play, what happens? A: You can no longer play a monster card, so your opponent wins by Counter Victory."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#168); the maintainer may still
override them.

1. **CP preview per zone.** Step 7's "in any other zone only 10000" would be
   far clearer if the board previewed the counter power a card would add in
   each candidate zone while choosing (the snap preview exists; does it show
   CP?). Input for the board-rework scope.
   **Carried to a follow-up** (board rework,
   hunterdurbin/godzilla-sim-issue-tracker#157). The zone offer lights the
   legal zones only; `CPDisplay` shows the new total (44,000) once the card
   is in zone 2, which is what step 7 reads.
2. **Overlap with Lesson 05.** Lesson 05 already teaches a basic counter.
   This lesson adds bonuses, rage and the counter win. Keep both, or fold
   Lesson 05 into this one? Maintainer's call.
   **Both stay** (maintainer decision 5, [README](README.md#maintainer-decisions-settled-2026-12-10)).
3. **End screen vs lesson complete.** The game ends inside the lesson; the
   normal `EndGamePanel` (Rematch / Menu) must yield to the lesson-complete
   screen (hunterdurbin/godzilla-sim-issue-tracker#152 row 11). Same in Lesson 09.
   **Done by hunterdurbin/godzilla-sim-issue-tracker#190.** In a lesson
   `EndGameController.on_game_ended` disables the board's buttons and never
   shows `EndGamePanel`; Lesson complete shows when the goal is reached.
   `tests/ui/LessonPlaythroughTest` checks both on this lesson (mouse,
   controller, mobile).
4. **Counter and game over in one go (steps 9–11).** Step 9 narrates the
   counter *before* it happens, so its counter-check wait moved to step 10
   (docs/tutorial/README.md § Building a lesson file, step 3; as Lesson 05
   step 8): the engine is held at your counter check while step 9 is read
   (their monster still in zone 7, 44000 against 43000). Reaching step 10
   lets the counter run: the retreat to zone 4 and the failed rank-up
   (5.15.1.2.1) are one engine step, so step 10 shows on the ended game
   (rank IV in zone 4, monster deck empty; the log reads "GAME OVER! …
   Victory through countering"). The goal waits on `game_over` (seat P1,
   the winner), which is met by then. The board cannot hold between the
   retreat and the game over (no engine moment there), so step 9's "First…
   pushed back" is read before the retreat, with zone 4 lit as its
   destination.
