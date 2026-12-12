# Lesson 06 — Strategy card

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Activate a strategy card (rank no higher than *your own* monster's zone) and
see its text happen at once; it then occupies a strategy zone until your next
turn.

**End condition:** Heat Ray has resolved and the opponent's zone 8 battle
card is in their discard pile.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla (Heat Ray, ESD01-016, is in the
  ESD02 list).
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Your third turn; both monsters have advanced twice. The opponent has played
two Shinseimaru.

Turn **5** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 3**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: both empty
- Hand (6): ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-008 Battra(larva) (battle 3, CP 2,000, inv 1)
- Discard pile (1): ESD02-006 Godzilla(1995)
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×3, ESD02-009 ×3, ESD02-010 ×4, ESD02-011 ×4, ESD02-012 ×4, ESD02-013 ×2, ESD02-014 ×3, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 3**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 4: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); Zone 8: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (0): empty
- Deck (43, top → bottom): positions 1–43: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×4, ESD01-008 ×2, ESD01-009 ×4, ESD01-010 ×3, ESD01-011 ×4, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

## Steps

1. **explain** · `P1.Zone3` (your monster) · top
   "Strategy cards use **your own** monster's zone as the limit. Your monster
   is in zone 3: you may activate strategy cards of **rank 3 or lower**."
   (8.3.1; Q76)
2. **explain** · card **ESD02-015 Burning Godzilla's Rampage** @
   `Player1Hand`, enlarged · callouts: *rank* (7) · top
   "Burning Godzilla's Rampage is rank 7 and The Legend of Infant Island is
   rank 5: not yet." (8.3.1)
3. **explain** · card **ESD01-016 Heat Ray** @ `Player1Hand`, enlarged ·
   callouts: *rank* (1), *text* · top
   "Heat Ray is rank 1. Its text: destroy all of your opponent's battle cards
   in the same column as your monster card." (2.9.1)
4. **explain** · `P1.Zone3` + `P2.Zone8` · top (see Open question 2)
   "*Same column* means the zones lined up across the board. Your zone 3
   faces their zones 3 and 8. Their Shinseimaru in zone 8 is in your column;
   the one in zone 4 is not." (4.4.5.4; Q153)
5. **action** · `ActionPanel/Row1/PlayStrategy` + `P1.Strategy1` · top
   "Press **Strategy** and choose Heat Ray. Both strategy zones are free, so
   you pick one: put it in your **first strategy zone**." (10.5.2.1.3)
   - Allowed action: `PLAY_STRATEGY` **ESD01-016** from hand into
     **Strategy1** (`strategy_index` 0). With both strategy zones free the
     board asks "Select a STRATEGY ZONE…" (hunterdurbin/godzilla-sim-issue-tracker#189);
     Strategy2 is refused. Dragging the card onto Strategy1 is the same
     action.
6. **explain** · `P2.Zone8` → `P2.DiscardInfo` · bottom
   "Heat Ray's text happened as soon as it was placed: the zone 8 Shinseimaru
   is **destroyed**, sent to the discard pile. Zone 8 guards against
   invasion, so this matters later." (10.1.1.1.2, 5.12.1; Q61, Q111)
7. **explain** · `P1.Strategy1` · top
   "Heat Ray stays in your strategy zone until the start of your next turn,
   then goes to the discard pile. You have only two strategy zones: with both
   full you can't activate another." (7.2.3, 4.5.2, 8.3.2; Q103)
8. **explain** · spotlight none · centre
    "Strategy cards: check your own zone, then let the text work. Lesson
    complete."

## Scripted opponent moves

None.

## Rules cited

- 2.9.1 text. 4.4.5.4 same column (your zones 3 and 8 ↔ their zones 3 and 8).
  4.5.2 two strategy zones. 5.12.1 destroy = to the owner's discard pile.
  7.2.3 strategy cards placed before this turn are discarded at the start
  phase. 8.3.1 strategy rank ≤ your monster's zone; 8.3.2 not with both
  strategy zones full. 10.1.1.1.2 a strategy card's text resolves when it is
  placed. 10.5.2.1.3 the player indicates the strategy zone the card is
  placed in.
- Q61: "Q: If I have a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: No, they may not, zone 8 is the final line of defense against your opponent's monster card. If a battle card is present in your zone 8, your opponent will not achieve a Victory through Invasion."
- Q76: "Q: What are the conditions for using a strategy card in my hand? A: You may use a strategy card if the rank of the battle card, indicated in the upper-left corner, is equal to or lower than the number of the zone in which your monster card is in. strategy cards can be played into empty strategy zones. For example, if your monster card is in zone 4, you may use rank 1 to 4 strategy cards."
- Q103: "Q: Can I use another strategy card if there are already 2 strategy cards in the strategy zones? A: No, you may not."
- Q111: "Q: What does "Destroy" mean? A: "Destroy" means sending cards (e.g. battle cards) from a zone to the discard pile. For example,  the effect "[Destroy] 1 of your opponent's rank 4 or lower battle cards" allows you to destroy one of your opponent's rank 4 or lower battle cards in any of their zones. Your opponent will place the chosen card into their discard pile."
- Q153: "Q: What does “same column” mean? A: “Same column” refers to zones aligned vertically. For example, your Zones 3 and 8 correspond to your opponent’s Zones 8 and 3 as the same column."

## Open questions

1. **Strategy zone choice.** Resolved
   (hunterdurbin/godzilla-sim-issue-tracker#189): the player now picks the
   strategy zone when two are free (10.5.2.1.3). Both stay free on this
   board, so step 5 names the zone (Strategy1, spotlit with the Strategy
   button) instead of emptying only one: the choice is part of activating a
   strategy card, and one free zone would skip the "Select a STRATEGY
   ZONE…" step every later strategy play shows.
2. **Column highlight.** Step 4 lit three zones across both boards; on the
   desktop layout they span the board's full height, so every dialog
   position covered one of them (centre hid their zone 8). The lesson file
   lights `P1.Zone3` + `P2.Zone8` (the pair Heat Ray acts on) with the
   dialog on top; their zone 3 (their monster) is named in the text but not
   lit. A column overlay (see Lesson 01, Open question 3) would show all
   three.
3. **Q153 wording.** Q153 says "your Zones 3 and 8 correspond to your
   opponent's Zones 8 and 3", while 4.4.5.4 puts zones 3 and 8 together on
   both sides. Same meaning; the text follows the rule.
