# Lesson 01 — Board tour

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Wording is a
placeholder for the maintainer to rewrite (hunterdurbin/godzilla-sim-issue-tracker#152 row 28).
Conventions (spotlight names, action notation, board notation): [README](README.md#conventions).

## Goal

Name every area of the board and know the two ways a game ends
(hunterdurbin/godzilla-sim-issue-tracker#152 row 20).

**End condition:** the player presses Next on the last step. The lesson has no
action step (see Open questions).

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

The opening position of a game: both monsters start in zone 1 with 0 rage,
each player has 5 cards plus your first draw (6.3.1.5–6.3.1.7, 7.2.2; Q82).

Turn **1** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 1**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: both empty
- Hand (6): ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1); ESD02-013 Destoroyah Perfect Form (battle 8, CP 13,000, inv 2)
- Discard pile (0): empty
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×4, ESD02-007 ×3, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×4, ESD02-011 ×4, ESD02-012 ×4, ESD02-013 ×1, ESD02-014 ×4, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 1**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2)
- Discard pile (0): empty
- Deck (45, top → bottom): positions 1–45: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×4, ESD01-007 ×4, ESD01-008 ×3, ESD01-009 ×4, ESD01-010 ×4, ESD01-011 ×3, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×4, ESD01-016 ×2

## Steps

1. **explain** · spotlight none · centre
   "Welcome! This is a game between two monsters. Each of you has a monster
   that marches across a row of zones toward the other side. This tour shows
   you the board." (1.1.1)
2. **explain** · `P1.Zone1` (your Godzilla(1984)) · top
   "This is your monster card, the *invading monster*. It is always in one of
   your zones; the game starts with your rank I monster in zone 1."
   (3.3.1, 3.3.3, 6.3.1.6, 6.3.1.6.1)
3. **explain** · `P1.Zone1`…`P1.Zone8` (whole zone row) · top
   "You have 8 zones, numbered 1 to 8. Your monster moves forward through
   them, from zone 1 toward zone 8. Your *battle cards* are also placed in
   these zones." (4.4.1–4.4.3, 5.13.1)
4. **explain** · `P1.Zone8` · top
   "Zone 8 touches your opponent's zone 8. From your zone 8 your monster can
   invade straight into your opponent's side." (4.4.5.2; Q128)
5. **explain** · `P2.Zone1`…`P2.Zone8` · bottom
   "Your opponent has the same 8 zones, mirrored. Their monster marches toward
   you the same way." (4.1.1, 4.4.2)
6. **explain** · `P1.MonsterInfo` · top
   "This is your *monster deck*: the rank II, III and IV versions of your
   monster, kept face down. When your monster is *countered*, the next rank
   comes from here." (4.6.1, 4.6.2, 6.1.1.1, 5.15.1.2)
7. **explain** · `P1.Strategy1` + `P1.Strategy2` · top
   "These are your two strategy zones. A strategy card you activate goes here
   and does its effect." (4.5.1, 4.5.2, 10.1.1.1.2)
8. **explain** · `P1.RageDisplay` · top
   "This is your monster's *rage*. Each point of rage gives your monster +5000
   threat level, which makes it harder to counter. Rage goes back to 0 at the
   start of each of your turns." (3.4.1, 3.4.5, 7.2.4)
9. **explain** · `P1.DeckInfo` · top
   "Your deck: 50 cards, face down, in a fixed order. You draw from the top."
   (4.8.1, 4.8.2, 5.4.1, 6.1.1.2)
10. **explain** · `P1.DiscardInfo` · top
    "Your discard pile. Used and destroyed cards go here, face up; anyone may
    look at it." (4.10.1, 4.10.2)
11. **explain** · `Player1Hand` · top
    "Your hand. Only you can see it. There is no hand size limit." (4.9.1,
    4.9.2; Q30)
12. **explain** · `TurnTracker` · centre
    "Each turn has four phases: start, main, counter and end. The next lesson
    walks through them." (7.1.2)
13. **explain** · `P2.Zone8` · bottom
    "**How you win (1):** invade past your zone 8 into your opponent's side
    while their zone 8 has no battle card. That is *victory through
    invasion*." (1.2.1.1, 5.13.1.1.2, 5.13.1.1.2.1; Q61)
14. **explain** · `P2.MonsterInfo` · bottom
    "**How you win (2):** counter your opponent's monster when their monster
    deck has no next rank to play. That is *victory through countering*. The
    same is true for you: protect your monster deck." (1.2.1.2, 5.15.1.2.1,
    5.15.1.2.2; Q288)
15. **explain** · spotlight none · centre
    "That's the board. Next: the three kinds of cards." (Recap; lesson
    complete.)

## Scripted opponent moves

None.

## Rules cited

- 1.1.1 two players. 1.2.1.1 invasion win; 1.2.1.2 lose when unable to play a
  new monster when countered. 3.3.1, 3.3.3 the invading monster and its
  position. 3.4.1, 3.4.5 rage, +5000 threat per rage. 4.1.1 each player has
  their own areas. 4.4.1–4.4.3 zones 1–8; 4.4.5.2 zone 8 adjacent to the
  opponent's zone 8. 4.5.1–4.5.2 two strategy zones. 4.6.1–4.6.2 monster deck
  zone. 4.8.1–4.8.2 deck. 4.9.1–4.9.2 hand. 4.10.1–4.10.2 discard pile.
  5.4.1 draw. 5.13.1, 5.13.1.1.2(.1) advance; victory through invasion.
  5.15.1.2, 5.15.1.2.1–.2 counter, rank-up, victory through countering.
  6.1.1.1 monster deck I–IV; 6.1.1.2 50-card deck. 6.3.1.5–6.3.1.7 setup.
  7.1.2 phase order. 7.2.2 start-phase draw. 7.2.4 rage reset.
  10.1.1.1.2 strategy text is an automatic ability on placement.
- Q30: "Q: Is there a limit to the maximum number of cards in a player's hand? A: No, there is not."
- Q61: "Q: If I have a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: No, they may not, zone 8 is the final line of defense against your opponent's monster card. If a battle card is present in your zone 8, your opponent will not achieve a Victory through Invasion."
- Q82: "Q: Does the first player also draw a card during the Start Phase on their first turn? A: Yes, they do."
- Q128: "Q: Are the opponent's zones considered as adjacent zones? A: No, they are not. However, zone 8 is adjacent to the opponent's side, so a Monster Card in zone 8 can reach the opponent's zones by advancing."
- Q288: "Q: If your monster is countered and there are no monster cards in your Monster Deck that share a required trait to play, what happens? A: You can no longer play a monster card, so your opponent wins by Counter Victory."

## Open questions

1. **No action step.** hunterdurbin/godzilla-sim-issue-tracker#152 row 12 ends a lesson "when its goal is met"; a tour has
   no game action to wait for. Draft ends on Next. Alternative: one UI action
   step, "Click your monster deck" (`P1.MonsterInfo` opens
   `MonsterDeckViewOverlay`), but that is a UI event, not an engine action:
   the runner would need to recognise UI actions too.
2. **Rule 4.4.5.2 vs Q128.** The rule makes the two zone 8s *adjacent*; Q128
   says the opponent's zones are not adjacent "However, zone 8 is adjacent to
   the opponent's side". Step 4 avoids the word "adjacent" for that reason.
3. **Multi-element spotlights.** Steps 3, 5 and 7 spotlight a group (the zone
   row, both strategy slots). hunterdurbin/godzilla-sim-issue-tracker#152 row 18 says "one board element". Either the
   runner allows a named group, or `LayoutContainer` (the whole playmat) is
   spotlit with an arrow.
4. **Strategy3.** `PlayerBoard` renders a third strategy slot (hidden unless
   an effect grants a third zone, EBP03-013). The tour must not show it; the
   board rework should confirm it stays hidden here.
5. **Where rage is shown.** Rage and threat share `RageDisplay` (`RageRow` and
   `ThreatRow`); there are no physical rage cards (3.4.2). Fine to spotlight
   `RageDisplay` as a whole?

## Built as (hunterdurbin/godzilla-sim-issue-tracker#161)

Lesson file `assets/tutorial/lessons/01_board_tour.json`, board
`assets/tutorial/boards/lesson_01_board_tour.json` (built by
`.claude/skills/verify/scenarios/build_lesson_01_snapshot.gd`; Lesson 02
reuses it), test `tests/unit/tutorial/test_lesson_01_board_tour.gd`.
Resolutions of the questions above:

1. **No action step:** settled (README decision 3); the lesson ends on
   Next at step 15, which is the goal. No runner change was needed.
2. **4.4.5.2 vs Q128:** step 4 keeps avoiding "adjacent", as drafted.
3. **Group spotlights:** the runner takes them: `P1.Zone1…P1.Zone8` (the
   numbered run) and `P1.Strategy1` + `P1.Strategy2` (two names) in
   `spotlight`. `LessonPlaythroughTest` resolves names with `controls_of`
   so a group counts as shown.
4. **Strategy3:** not named in any step; it stays hidden on this board.
5. **Rage:** `P1.RageDisplay` as a whole is spotlit (step 8).

Step text carries no rule citations, as in Lesson 05; the citations stay in
this script.
