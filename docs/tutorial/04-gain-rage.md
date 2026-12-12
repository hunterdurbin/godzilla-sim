# Lesson 04 — Gain rage

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Gain rage by discarding a monster card, and see rage protect your monster
through your opponent's counter phase.

**End condition:** the opponent's counter phase (turn 8) checks and does
**not** counter your monster.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Your fourth turn. You have invaded once with a 2-icon card; last turn you had
1 rage, which kept the opponent's 8000 counter power off you.

Turn **7** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 6**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: both empty
- Hand (6): ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); ESD02-011 Battra(imago) (battle 6, CP 5,000, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1)
- Discard pile (2): ESD02-013 Destoroyah Perfect Form; ESD02-005 Godzilla(1993)
- Deck (42, top → bottom): positions 1–42: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×4, ESD02-011 ×3, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×4

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 4**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 1: ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); Zone 7: ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); Zone 8: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (0): empty
- Deck (42, top → bottom): 1. ESD01-007 Godzilla(2023); then positions 2–42: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×3, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×2, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · `P2.CPDisplay` · bottom
   "Your opponent has three battle cards: 3000 + 3000 + 2000 = **8000**
   counter power." (7.4.2)
2. **explain** · `P1.RageDisplay` (threat row) · top
   "Your monster's threat level is **6000**. At the end of this turn it
   advances to zone 7. In your opponent's counter phase, 8000 is at least
   6000, so they would counter it: it would be pushed back to zone 4 and
   replaced by the next rank from your monster deck."
   (7.5.2, 7.4.3, 5.15.1.1, 4.4.5.1, 5.15.1.2; Q88)
3. **explain** · card **ESD02-006 Godzilla(1995)** @ `Player1Hand`, enlarged ·
   callouts: *type* (Monster) · top
   "**Gain rage:** discard a monster card from your hand. Its rank doesn't
   matter. Each rage gives your monster +5000 threat level."
   (8.4.1, 3.4.5; Q49, Q50)
4. **action** · `ActionPanel/Row1/GainRage` · top
   "Press **Gain Rage** and discard Godzilla(1995)."
   - Allowed action: `GAIN_RAGE` discarding **ESD02-006** from hand.
   - Fixed prompt answers: hand card = ESD02-006.
5. **explain** · `P1.RageDisplay` · top
   "Rage 1: threat level 6000 + 5000 = **11000**. That beats their 8000."
   (3.4.5; Q79)
6. **explain** · `P1.RageDisplay` · top
   "Your rage stays through your opponent's whole turn. It only goes back to
   0 at the start of *your* next turn. Gain it when you need protection."
   (7.2.4)
7. **action** · `ActionPanel/Row2/EndMain` · top
   "Press **End Main**."
   - Allowed action: `PASS`.
8. **explain** · `P1.Zone7` · top · *waits for:* your end-phase advance
   "Your monster advances to zone 7, closer to the opponent." (7.5.2)
9. **explain** · `P2.CPDisplay` + `P1.RageDisplay` · centre · *waits for:*
   opponent move 1, then P2's counter check
   "Your opponent's counter phase: 8000 counter power against your 11000.
   Not enough. Your monster holds zone 7." (7.4.3)
10. **explain** · spotlight none · centre
    "Rage is your shield on your opponent's turn. Lesson complete."

## Scripted opponent moves

Turn 8 (P2):
1. Start phase runs (draws ESD01-007 Godzilla(2023)); main phase: `PASS`
   with no action. The counter phase then checks 8000 vs 11000: no counter.

## Rules cited

- 3.4.5 +5000 threat per rage. 4.4.5.1 zone 7 is in front of zone 4.
  5.15.1.1 a countered monster in zone 6–8 moves behind; 5.15.1.2 the next
  rank comes from the monster deck. 7.2.4 rage resets at the start of the
  *turn player's* start phase only. 7.4.2–7.4.3 counter phase sum and
  comparison. 7.5.2 end-phase advance. 8.4.1 gain rage.
- Q49: "Q: Is there a limit to the number of monster cards that can be discarded during the Main Phase to gain Rage? A: There is not. You can discard monster cards as long as you have them."
- Q50: "Q: When discarding monster cards during the Main Phase to gain Rage, do the monster cards discarded need to match the rank of the monster card in play? A: No. Rank does not matter."
- Q79: "Q: When checking the Threat Level of a monster card, should I include any increases from Rage or card abilities? A: Yes, they will be included."
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#164); the maintainer may still
override them.

1. **Threat display.** Step 5 relies on `RageDisplay/ThreatRow` showing the
   rage-included threat (11000) and `RageThreatLabel` the +5000. Confirm the
   board shows the total, not just the printed 6000.
   **It shows the total.** `ThreatLabel` reads `PlayerState.get_threat_level()`
   (printed threat + 5000 per rage) and `RageThreatLabel` "(+5,000)"; after
   the Gain Rage step the board reads "Threat: 11,000" and "1 (+5,000)".
2. **Waiting on engine events.** Step 8 waits for your own end-phase advance
   and step 9 for P2's counter check: engine events, not opponent moves
   (hunterdurbin/godzilla-sim-issue-tracker#152 row 26). See Lesson 03, Open question 1.
   **Settled with three moment waits** (`scripts/tutorial/README.md`
   § Waits). Step 8 waits on your `end_phase_advance`: the engine is held
   there until step 8 shows, and the advance (zone 6 → 7) runs as it does.
   Step 9 waits on P2's `counter_check` only: that moment comes after
   opponent move 1 (P2's PASS), so the scripted move needs no wait of its
   own; the check (8000 against 11000, no counter) runs as step 9 shows.
   The goal (step 10) waits on P2's `end_phase_advance`, so the board stays
   as the counter check left it through step 9 (P2's monster still in
   zone 4, your rage still 1); the rest of turn 8 runs behind the Lesson
   complete screen.
3. **One monster card in hand.** The hand holds only one monster card so the
   choice is natural; hunterdurbin/godzilla-sim-issue-tracker#152 row 27 fixes it anyway. Keep?
   **Kept.** The action step allows Gain Rage with ESD02-006 only; the board
   offers no other card (it is the hand's only monster card).
