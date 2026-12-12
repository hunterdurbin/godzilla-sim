# Lesson 09 — Advance, retreat and the invasion win

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Know how your monster moves (end-phase advance, invasion, retreat when
countered), clear the opponent's zone 8, and win by invading past it.

**End condition:** the game ends with **victory through invasion** for you.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Turn 13. Your monster has marched to zone 7; the opponent has been countered
once and guards their zone 8.

Turn **13** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 7**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: Zone 8: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (7): ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2); ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-011 Battra(imago) (battle 6, CP 5,000, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2)
- Discard pile (3): ESD02-006 Godzilla(1995); ESD02-012 Mechagodzilla(1993); ESD02-010 Mothra(imago)(1992)
- Deck (39, top → bottom): positions 1–39: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×3, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×3, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023); position **Zone 4**; rage **0**
- Monster deck: ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 1: ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); Zone 7: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); Zone 8: ESD01-009 Reinforcements (battle 4, CP 2,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (2): ESD01-007 Godzilla(2023); ESD01-012 Godzilla(2023)
- Deck (40, top → bottom): positions 1–40: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×3, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · `P1.Zone7` · top
   "Your monster moves forward in two ways. Every end phase it **advances**
   one zone, but never past zone 8. And once per turn you may **invade**."
   (7.5.2, 8.6.2; Q97, Q98)
2. **explain** · `P2.Zone4` (their monster) · bottom
   "It moves back only when something makes it **retreat**, most often a
   counter: a monster countered in zone 6, 7 or 8 goes back to zone 5, 4 or 3.
   Theirs was countered in zone 7 and now stands in zone 4." (5.13.2,
   5.15.1.1, 4.4.5.1; Q91)
3. **explain** · `P2.Zone8` · bottom
   "To win, invade from your zone 8 into their side **while their zone 8 has
   no battle card**. Their Reinforcements is guarding it." (1.2.1.1,
   5.13.1.1.1, 5.13.1.1.2; Q61, Q62)
4. **explain** · card **ESD02-015 Burning Godzilla's Rampage** @
   `Player1Hand`, enlarged · callouts: *rank* (7), *text* · top
   "Burning Godzilla's Rampage: choose one of their zones and destroy all of
   their battle cards in it and in the zones next to it. Rank 7: your
   monster is in zone 7, so you may activate it." (8.3.1, 4.4.5.2; Q154)
5. **action** · `ActionPanel/Row1/PlayStrategy` + `P1.Strategy1` + `P2.Zone8` · top
   "Press **Strategy** and choose Burning Godzilla's Rampage. Put it in
   your **first strategy zone**, then choose their **zone 8**." (10.5.2.1.3)
   - Allowed action: `PLAY_STRATEGY` **ESD02-015** from hand into strategy
     zone 1 (`strategy_index` 0).
   - Fixed prompt answers: opponent zone = **P2 Zone 8**.
6. **explain** · `P2.Zone8` + `P2.Zone7` · bottom
   "Their zone 8 and the zones next to it are cleared: Shinseimaru in zone 7
   is destroyed too (zone 3, also next to it, was empty). Their zone 8 is
   open." (5.12.1, 4.4.5.2; Q154)
7. **explain** · card **ESD02-013 Destoroyah Perfect Form** @ `Player1Hand`,
   enlarged · callouts: *invasion icon* (2) · top
   "**Invade:** discard any card from your hand, and your monster advances as
   many zones as its invasion icon, one zone at a time." (8.6.1, 8.6.1.1,
   8.6.1.2; Q35, Q41)
8. **explain** · `P1.Zone8` · top
   "From zone 7, a 2 takes you into zone 8 and then past it: a win. A card
   with a 1 would stop you in zone 8, and the end-phase advance never takes
   you past zone 8." (5.13.1.1.2; Q36, Q98)
9. **explain** · `P1.Zone8` (your Super-X) · top
   "One cost: your monster **destroys your own battle cards** in each zone it
   moves into. Your Super-X in zone 8 will be destroyed on the way."
   (11.3.2, 11.3.3; Q40, Q42)
10. **action** · `ActionPanel/Row2/Invade` · top
    "Press **Invade** and discard Destoroyah Perfect Form."
    - Allowed action: `INVADE` discarding **ESD02-013** from hand.
    - Fixed prompt answers: none; the discarded card is the action's own
      card (as for Gain Rage), not a separate prompt.
11. **explain** · spotlight none · centre · *waits for:* game over
    "Zone 8, then over the line: **victory through invasion!** Lesson
    complete." (1.2.1.1, 5.13.1.1.2.1)

## Scripted opponent moves

None.

## Rules cited

- 1.2.1.1 invasion win. 4.4.5.1 zone 7 is in front of zone 4. 4.4.5.2
  adjacent zones (their 8 is adjacent to their 7, their 3 and your 8).
  5.12.1 destroy. 5.13.1 advance; 5.13.1.1.1 no advance past 8 if not from
  an invasion or if their zone 8 holds a battle card; 5.13.1.1.2(.1) victory
  through invasion. 5.13.2 retreat. 5.15.1.1 counter moves 6/7/8 back.
  7.5.2 end-phase advance only from zone 7 or lower. 8.3.1 strategy rank vs
  your zone. 8.6.1–8.6.1.2 invasion advances by the discarded card's icon;
  8.6.2 once per turn. 10.5.2.1.3 the player chooses the strategy zone
  the card is placed in. 11.3.2–11.3.3 crush your battle card where your
  monster is.
- Q35: "Q: Can any card be discarded from the hand to advance? A: Yes, any card may be discarded."
- Q36: "Q: When a monster card is in zone 7 and I discard a card with 2 in its Invade Icon, do I achieve a Victory through Invasion? A: Yes, you will achieve a Victory through Invasion."
- Q40: "Q: Is a battle card considered destroyed if it is sent to the discard pile as a result of a monster card advancing or being countered? A: Yes, it is destroyed."
- Q41: "Q: When a monster card is required to advance through multiple zones, does it do so one zone at a time? A: Yes, it does."
- Q42: "Q: When a monster card advances through multiple zones, are the battle cards in those zones all destroyed? A: Yes, they will be destroyed."
- Q61: "Q: If I have a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: No, they may not, zone 8 is the final line of defense against your opponent's monster card. If a battle card is present in your zone 8, your opponent will not achieve a Victory through Invasion."
- Q62: "Q: If I have a monster card instead of a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: Yes. Only a battle card can prevent an opponent from advancing."
- Q91: "Q: If I counter a monster card in zone 5 or before, will it retreat? A: No, it will not."
- Q97: "Q: Is it required to advance during the End Phase? A: Yes."
- Q98: "Q: Can I achieve Victory through Invasion due to advancing during the End Phase? A: No, you do not. Victory through Invasion will only occur as a result of manual advancing. In such a situation, the monster card will remain in zone 8."
- Q154: "Q: What are “adjacent zones”? A: “Adjacent zones” are zones connected horizontally or vertically. For example, Zone 7 is adjacent to Zones 4, 6, and 8."

## Open questions

Resolved while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#169,
`assets/tutorial/lessons/09_advance_and_invasion_win.json`):

1. **Zone 8 adjacency in step 6.** Resolved in the text. The engine
   (`CardEffect.get_adjacent_zones`) treats their zone 8 as adjacent to
   their 7 and their 3; the card destroys only the opponent's battle cards,
   so your Super-X (in your zone 8, adjacent by 4.4.5.2) survives the
   strategy and dies to the crush instead. Step 6 now says "the zones next
   to it" and names zone 3 as empty, instead of "the zone next to it, zone
   7", which the card's own reminder text (zone 7 → 4, 6 and 8) would
   contradict. Your zone 8 is not mentioned: the card cannot touch it.
2. **Q36 vs crush order.** Checked in the engine
   (`MonsterMover._advance_steps`) and on this board (the headless test and
   the board run's log): the first step moves into your zone 8 and crushes
   your Super-X there at once (`CheckTiming.crush_now`; Q41, Q42); the
   second step finds their zone 8 without a battle card (5.13.1.1.1) and
   moves past it: victory through invasion (Q36). Log order: "moved from
   Zone 7 to Zone 8", "Super-X in your Zone 8 was crushed", "moved past
   Zone 8", game over. Steps 8, 9 and 11 already say this; no text change.
   Discarding a 1 instead (the test's wrong-action probe) stops in zone 8.
3. **Retreat has no action.** Settled 2026-12-10 (README § Maintainer
   decisions, 8): narrated only (step 2).
4. **Prompt target on the opponent's board.** Works as written: a
   `select_zone` answer lights the zone on both boards
   (`LessonTargets`), and the zone prompt itself is only on their board.
   Step 5 also lights `P2.Zone8`, so the pick is shown before it opens.
5. **Strategy zone choice** (hunterdurbin/godzilla-sim-issue-tracker#189,
   after this script was drafted). Both strategy zones are free, so the
   player picks one: step 5 names strategy zone 1 (spotlit, as in Lesson 06)
   and its text says so.
6. **Game over inside a lesson.** The goal waits on `game_over` (seat P1)
   and shows Lesson complete instead of the end-game panel (checked by
   `tests/ui/LessonPlaythroughTest.tscn` with mouse, pad and mobile).
