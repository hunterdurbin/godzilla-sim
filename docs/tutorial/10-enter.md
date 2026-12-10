# Lesson 10 — Keyword: Enter

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Enter】 is an ability that happens when its card is played. Play a monster
card whose Enter destroys an opponent's battle card.

**End condition:** Godzilla(2023)'s Enter has resolved and the opponent's
Super-X is in their discard pile.

## Starter decks

- You (P1): **ESD01** Godzilla Minus One (ESD01-006 shows Enter on a monster
  you play from hand).
- Opponent (P2): **ESD02** Heisei Series Godzilla.

## Preset board

Turn 15. You have been countered twice and are rank III in zone 4.

Turn **15** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023) → ESD01-003 Godzilla(2023); position **Zone 4**; rage **0**
- Monster deck: ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (7): ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1); ESD01-007 Godzilla(2023) (monster IV, threat 38,000, inv 2); ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-010 City of Tokyo (battle 6, CP 0, inv 1); ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2)
- Discard pile (4): ESD01-005 Godzilla(2023); ESD01-009 Reinforcements; ESD01-011 Godzilla(2023); ESD01-008 Shinseimaru
- Deck (39, top → bottom): positions 1–39: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×3, ESD01-008 ×2, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×3, ESD01-012 ×3, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

**P2 (opponent, top board `Player2Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984) → ESD02-002 Godzilla(1989); position **Zone 5**; rage **0**
- Monster deck: ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: Zone 7: ESD02-012 Mechagodzilla(1993) (battle 7, CP 5,000, inv 1); Zone 8: ESD02-009 Super-X (battle 4, CP 3,000, inv 1); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-003 Godzilla(1992) (monster III, threat 18,000, inv 1)
- Discard pile (2): ESD02-013 Destoroyah Perfect Form; ESD02-010 Mothra(imago)(1992)
- Deck (41, top → bottom): positions 1–41: the rest of the list in card-id order — ESD01-016 ×2, ESD02-003 ×2, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×4, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×3

## Steps

1. **explain** · card **ESD01-006 Godzilla(2023)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (III), *【Enter】 text*, *【Burst 2】 text* · top
   "Some cards say **【Enter】**. That ability happens when the card is
   played. This Godzilla(2023)'s Enter: destroy 1 of your opponent's battle
   cards of rank 4 or lower." (12.2.1, 12.2.2; Q150)
2. **explain** · `P2.Zone8` + `P2.Zone7` · bottom
   "Their Super-X in zone 8 is rank 4: a valid target. Their
   Mechagodzilla(1993) in zone 7 is rank 7: too high." (2.3.2.2)
3. **explain** · `P1.Zone4` · top
   "Your monster is rank III and this card is rank III with 《Godzilla》, so
   you can play it normally." (8.5.1; Q145)
4. **action** · `ActionPanel/Row2/PlayMonster` · top
   "Press **Play Monster** and play Godzilla(2023)."
   - Allowed action: `PLAY_MONSTER` **ESD01-006** from hand.
   - Fixed prompt answers: hand card = ESD01-006; Enter target = **P2 Zone 8**
     (ESD02-009 Super-X).
5. **explain** · `P2.Zone8` → `P2.DiscardInfo` · bottom
   "Enter! The Super-X is destroyed. Their zone 8 is unguarded." (5.12.1;
   Q61)
6. **explain** · `P1.RageDisplay` · top
   "Playing the monster also gave you +1 rage, as always." (8.5.1.1; Q87)
7. **explain** · spotlight none · centre
   "Enter also works when a monster arrives from your monster deck after a
   counter, or is played by another card. Lesson complete." (Q94, Q117)

## Scripted opponent moves

None.

## Rules cited

- 2.3.2.2 battle ranks. 5.12.1 destroy. 8.5.1 same rank and trait; 8.5.1.1
  +1 rage. 12.2.1–12.2.2 【Enter】 = "when this card is played, (effect)".
- Q61: "Q: If I have a battle card in zone 8, can my opponent achieve a Victory through Invasion? A: No, they may not, zone 8 is the final line of defense against your opponent's monster card. If a battle card is present in your zone 8, your opponent will not achieve a Victory through Invasion."
- Q87: "Q: What are the advantages of playing a new monster card from your hand during the Main Phase? A: Some advantages include playing monster cards with a higher Threat Level or to trigger "Enter" abilities. When a monster card is played from the hand, you'll also gain 1 Rage."
- Q94: "Q: Does a monster card's "Enter" ability trigger when it ranks up after being countered? A: Yes, they do."
- Q117: "Q: Do "Enter" abilities trigger when a card appears due to another card's ability, or from the monster deck? A: Yes, they do."
- Q145: "Q: Can a card with 【Burst】 be played normally instead of using Burst? A: Yes. If you do, it is not returned during the End Phase."
- Q150: "Q: What is the 【Enter】 icon? A: This icon indicates an ability that triggers when this card is placed in a zone."

## Open questions

1. **Burst on the same card.** ESD01-006 also has 【Burst 2】. At rank III
   it can only be played normally (Q146: "During the Main Phase, can you play
   a 【Burst】 monster with the same rank as your current monster using Burst
   instead of playing it normally? A: No, you may not."), so the engine
   should not ask. The callout mentions Burst only so it isn't a mystery;
   Lesson 12 teaches it. Alternative card with Enter and no Burst: ESD02-002
   (only reachable by rank-up) or ESD03-003 (Enter + Dominate).
2. **Target prompt during an action step.** The Enter target is a prompt the
   action opens (hunterdurbin/godzilla-sim-issue-tracker#152 row 27); fixed to P2 Zone 8.
