# Lesson 03 — Turn flow

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Know the four phases of a turn and what the game does by itself in each:
start (draw, old strategies leave, rage resets), main (your actions), counter
(automatic check), end (advance, refill to 5).

**End condition:** your turn ends and turn 4 (the opponent's) begins.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

The start of your second turn. On turn 1 you activated Heat Ray (no target)
and discarded Godzilla(1993) for 1 rage; both monsters advanced once.

Turn **3** · turn player **P1** · phase **START**, sub-phase 0 (Resolve Effects — the very start of the turn) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 2**; rage **1**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: Strategy1: ESD01-016 Heat Ray (strategy 1, inv 1), placed turn 1
- Hand (5): ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-010 Mothra(imago)(1992) (battle 5, CP 5,000, inv 2)
- Discard pile (1): ESD02-005 Godzilla(1993)
- Deck (43, top → bottom): 1. ESD02-008 Battra(larva); then positions 2–43: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×4, ESD02-007 ×3, ESD02-008 ×3, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×4, ESD02-012 ×4, ESD02-013 ×1, ESD02-014 ×4, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 2**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (6): ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); ESD01-009 Reinforcements (battle 4, CP 2,000, inv 1)
- Discard pile (0): empty
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×4, ESD01-007 ×4, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×4, ESD01-011 ×3, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×4, ESD01-016 ×2

Build note: set **Strategy placed turn** to 1 before placing Heat Ray in
`Strategy1`, then **Save lesson…** with turn 3, P1, START, sub-phase 0,
first player P1 (no **Turn…** reload first: reloading a START board in a
solo match runs the start phase this lesson narrates). Built by
`.claude/skills/verify/scenarios/build_lesson_03_snapshot.gd`, saved as
`assets/tutorial/boards/lesson_03_turn_flow.json`; lesson file
`assets/tutorial/lessons/03_turn_flow.json`.

## Steps

1. **explain** · `TurnTracker` · centre
   "Every turn runs four phases in order: **start**, **main**, **counter**,
   **end**. Watch your turn go by." (7.1.2)
2. **explain** · `TurnTracker/P1StartDraw` + `P1.DeckInfo` · top
   "**Start phase.** First you draw cards equal to the rank of your
   *opponent's* monster. It is rank I, so you draw 1." (7.2.2; Q83)
   Runner: after Next, let the start-phase draw resolve (draws ESD02-008
   Battra(larva)).
3. **explain** · `P1.Strategy1` · top
   "Strategy cards you placed on an earlier turn now go to the discard pile.
   Your Heat Ray from turn 1 leaves, freeing the zone." (7.2.3)
   Runner: after Next, let the strategy discard resolve.
4. **explain** · `P1.RageDisplay` · top
   "Your rage goes back to 0. Rage only protects you until your next turn."
   (7.2.4, 3.4.5; Q51)
   Runner: after Next, let the rage reset resolve and the main phase begin.
5. **explain** · `TurnTracker/P1Main` + `ActionPanel` · top
   "**Main phase.** Now you act: play battle cards, activate strategy cards,
   gain rage, play a monster card, invade. Any order, as many as the rules
   allow. The next lessons teach each one." (7.3.2, 8.1.1; Q84, Q85)
6. **action** · `ActionPanel/Row2/EndMain` · top
   "This turn, just end your main phase: press **End Main**."
   - Allowed action: `PASS` (End Main).
   - Fixed prompt answers: if the "confirm main-phase pass" setting asks,
     **Confirm**.
7. **explain** · `TurnTracker/P1CounterCheck` + `P1.CPDisplay` · top
   "**Counter phase.** The game adds up the counter power of your battle
   cards and compares it with your opponent's threat level. You have none:
   0 against 6000, so nothing happens." (7.4.2, 7.4.3)
8. **explain** · `TurnTracker/P1EndAdvance` + `P1.Zone3` · top
   "**End phase.** Your monster advances one zone, from 2 to 3. It does this
   every turn while it is in zone 7 or lower. You can't skip it." (7.5.2; Q97)
9. **explain** · `TurnTracker/P1EndRefill` + `Player1Hand` · top
   "Then you draw up to 5 cards. You already have 6, so you draw none."
   (7.5.4; Q99)
   *(Lesson file: read with the engine already held at turn 4's start-phase
   draw; Open question 1.)*
10. **explain** · `TurnTracker` · centre · *waits for:* turn 4 start phase begins
    "Your opponent's turn now runs the same four phases. Lesson complete."

## Scripted opponent moves

None (the lesson ends as turn 4 begins).

## Rules cited

- 3.4.5 threat per rage. 7.1.2 phases in order. 7.2.2 draw equal to the
  opponent monster's rank. 7.2.3 strategy cards placed before this turn are
  discarded. 7.2.4 rage set to 0. 7.3.2 main-phase play timing. 7.4.2–7.4.3
  sum counter power, counter if ≥ threat. 7.5.2 advance if in zone 7 or less.
  7.5.4 draw up to 5. 8.1.1 main-phase actions.
- Q51: "Q: When Rage resets to zero during the Start Phase, do Rage Cards move to the discard pile? A: No, they do not."
- Q83: "Q: How many cards do you draw during the Start Phase? A: You draw cards based on the rank of the opponent's monster card. For example, if their monster card is rank I, draw 1 card. If it's rank 4, draw 4 cards."
- Q84: "Q: What can a player do during the Main Phase? A: During the Main Phase, a player can: 1. Play battle cards from their hand 2. Use strategy cards from their hand 3. Play monster cards from their hand 4. Gain Rage by discarding monster cards from their hand 5. Advance their monster cards by discarding a card from their hand"
- Q85: "Q: Is there a fixed order for actions that can be carried out during the Main Phase? A: No. Players may perform actions freely in any order."
- Q97: "Q: Is it required to advance during the End Phase? A: Yes."
- Q99: "Q: When drawing cards during the End Phase, can you draw if you have 5 or more cards in your hand? A: No, you may not."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#163); the maintainer may still
override them.

1. **Pausing inside your own phases.** Steps 2–4 and 7–9 narrate engine steps
   that run without any player action. hunterdurbin/godzilla-sim-issue-tracker#152 row 26 only lets an explain step wait
   for an *opponent* move. The runner needs a way to hold the engine at a
   phase step until Next. TurnManager already awaits `_await_confirmation`
   before the draw, strategy discard, rage reset, counter check, advance and
   refill when the matching auto-settings are off (`auto_draw`,
   `auto_discard_strategies`, `auto_reset_rage`, `auto_counter_check`,
   `auto_advance`): could the runner drive those hooks?
   **Settled with the runner's moment waits** (`scripts/tutorial/README.md`
   § Waits: a waiting step is shown after its event and lets the engine go
   when reached). Steps 2–4 each narrate the *next* start-phase step before
   it runs, so each one's moment is waited on by the step after it: step 3
   waits on `start_draw` (the engine is held before the draw through steps
   1–2; reaching step 3 draws Battra(larva)), step 4 on `start_discard`
   (Heat Ray still in Strategy1 while step 3 is read), step 5 on
   `start_reset_rage` (rage still 1 while step 4 is read; reaching step 5
   resets it and the main phase begins). Step 7 waits on your
   `counter_check` (it shows once End Main reaches it; nothing to counter)
   and step 8 on your `end_phase_advance` (the engine is held before the
   advance while step 7 is read; reaching step 8 moves your monster 2 → 3).
   **Deviation, step 9:** the end-phase refill is not a moment (it shares
   the `auto_draw` setting with the start draw, and only the start-phase one
   is detected), so nothing can hold the engine between the advance and
   turn 4. Step 9 is read with the engine already held at turn 4's
   start-phase draw (the goal's wait): the refill has run (still 6 cards,
   none drawn) and the turn tracker shows Player 2's start phase. A refill
   moment would need a new `LessonPlayerInput` moment (a runner change, not
   this ticket's): **carried to a follow-up** (an `end_refill` moment, so
   step 9 can read P1's end phase before turn 4 begins).
2. **Turn-4 wait.** Step 10 waits for an engine event (turn start), not an
   opponent move. Same mechanism as question 1?
   **Yes:** the goal waits on `start_draw` for P2, the first moment of
   turn 4. After the goal the engine runs on behind the Lesson complete
   screen to P2's main phase, where the scripted seat (no script) is held.
3. **No End Turn button.** hunterdurbin/godzilla-sim-issue-tracker#152 row 21 speaks of "End Turn"; the board's button is
   **End Main** (`ActionPanel/Row2/EndMain`), and the counter and end phases
   then run by themselves. Wording in the text and in hunterdurbin/godzilla-sim-issue-tracker#152 row 21 should match the
   real button.
   **Settled** (maintainer decision 10): End Main. The "confirm main-phase
   pass" answer needs nothing: a lesson never asks a phase confirmation.
4. **Draw order.** The start-phase draw reveals only to P1. Is the drawn card
   worth naming in the text (Battra(larva)), or left unmentioned?
   **Left unmentioned** in the text; the deck order still fixes it
   (Battra(larva) on top) so the board is the same on every run.
