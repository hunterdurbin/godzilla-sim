# Lesson 07 — Monster card and rank-up

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Play a monster card from your hand (same rank, shared trait: +1 rage), and
learn that a monster only *ranks up* when it is countered, taking the next
rank from the monster deck — and that an empty monster deck means the next
counter loses the game.

**End condition:** after the opponent's counter, your invading monster is
ESD02-004 Godzilla(1994) (rank IV) in zone 4.

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Late game, turn 15. You have been countered twice (rank I → II → III); the
opponent once.

Turn **15** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984) → ESD02-002 Godzilla(1989) → ESD02-003 Godzilla(1992); position **Zone 6**; rage **0**
- Monster deck: ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: both empty
- Hand (7): ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1); ESD02-004 Godzilla(1994) (monster IV, threat 35,000, inv 1); ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD01-016 Heat Ray (strategy 1, inv 1); ESD02-007 Mothra(larva)(1992) (battle 2, CP 1,000, inv 1)
- Discard pile (6): ESD02-013 Destoroyah Perfect Form; ESD02-010 Mothra(imago)(1992); ESD02-011 Battra(imago); ESD02-012 Mechagodzilla(1993); ESD02-008 Battra(larva); ESD02-015 Burning Godzilla's Rampage
- Deck (37, top → bottom): positions 1–37: the rest of the list in card-id order — ESD01-016 ×1, ESD02-003 ×3, ESD02-004 ×2, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×3, ESD02-008 ×3, ESD02-009 ×3, ESD02-010 ×3, ESD02-011 ×3, ESD02-012 ×3, ESD02-013 ×1, ESD02-014 ×3, ESD02-015 ×3

**P2 (opponent, top board `Player2Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023) → ESD01-002 Godzilla(2023); position **Zone 5**; rage **0**
- Monster deck: ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: Zone 1: ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); Zone 2: ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); Zone 6: ESD01-011 Godzilla(2023) (battle 5, CP 3,000, inv 1); Zone 7: ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); every other zone empty
- Strategy zones: both empty
- Hand (5): ESD01-012 Godzilla(2023) (battle 7, CP 7,000, inv 2); ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1)
- Discard pile (3): ESD01-007 Godzilla(2023); ESD01-007 Godzilla(2023); ESD01-016 Heat Ray
- Deck (38, top → bottom): 1. ESD01-010 City of Tokyo; 2. ESD01-014 Godzilla Emerges; 3. ESD01-009 Reinforcements; then positions 4–38: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×2, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×3, ESD01-011 ×2, ESD01-012 ×2, ESD01-013 ×3, ESD01-014 ×1, ESD01-015 ×3, ESD01-016 ×1

## Steps

1. **explain** · `P1.Zone6` (your monster stack) · top
   "Your monster is rank III, Godzilla(1992). The rank I and II cards are
   underneath: only the top card counts." (3.2.3, 3.2.3.1; Q53)
2. **explain** · card **ESD02-005 Godzilla(1993)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (III), *trait* (《Godzilla》), *threat level* (20000) · top
   "**Play a monster card:** it must be the **same rank** as your monster and
   share a **trait**. Godzilla(1993) is rank III with 《Godzilla》: it fits."
   (8.5.1; Q60)
3. **explain** · card **ESD02-006 Godzilla(1995)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (IV) · top
   "Your rank IV cards don't fit: wrong rank. A higher rank never comes from
   your hand." (8.5.1; Q55)
4. **action** · `ActionPanel/Row2/PlayMonster` · top
   "Press **Play Monster** and play Godzilla(1993)."
   - Allowed action: `PLAY_MONSTER` **ESD02-005** from hand.
   - Fixed prompt answers: hand card = ESD02-005.
5. **explain** · `P1.Zone6` + `P1.RageDisplay` · top
   "It goes **on top** of your stack and becomes your monster: threat level
   20000. Playing a monster also gives **+1 rage**: 25000." (10.5.2.3.1,
   8.5.1.1, 3.4.5; Q56, Q87)
6. **action** · `ActionPanel/Row2/EndMain` · top
   "You can play only **one monster card per turn**, so you're done: press
   **End Main**." (8.5.2 in the Japanese rules; Q240)
   - Allowed action: `PASS`.
7. **explain** · `P1.Zone7` · top · *waits for:* your end-phase advance
   "Your monster advances to zone 7." (7.5.2)
8. **explain** · `P2.Zone8` · bottom · *waits for:* opponent move 1
   "Your opponent plays a rank 7 Godzilla(2023) battle card into their
   zone 8. It gets +3000 there: 10000. Their counter power is now
   **25000**." (8.2.1, 7.4.2)
9. **explain** · `P1.RageDisplay` + `P2.CPDisplay` · centre · *waits for:*
   P2's counter check
   "25000 against your 25000: **countered**. Your monster is pushed back
   from zone 7 to zone 4." (7.4.3, 5.15.1.1, 4.4.5.1; Q88, Q89)
10. **explain** · `P1.MonsterInfo` → `P1.Zone4` · top
    "This is **ranking up**: the next rank, IV, comes out of your monster
    deck and goes on top. It's the only way to reach a higher rank."
    (5.15.1.2, 4.7.2; Q55)
    - Fixed prompt answers (if the engine asks you to choose):
      **ESD02-004** Godzilla(1994), the only candidate.
11. **explain** · `P1.MonsterInfo` · top
    "Your monster deck is now **empty**. If you are countered again, you
    can't rank up, and you lose." (1.2.1.2, 5.15.1.2.1; Q288)
12. **explain** · spotlight none · centre
    "Play monsters from your hand for threat and rage; rank up only when
    countered. Lesson complete."

## Scripted opponent moves

Turn 16 (P2):
1. Start phase runs (draws 3: ESD01-010, ESD01-014, ESD01-009). Main phase:
   `PLAY_BATTLE` **ESD01-012** Godzilla(2023) from hand → **P2 Zone 8**.
2. `PASS`. The counter phase counters you (25000 ≥ 25000).

## Rules cited

- 1.2.1.2 lose when unable to play a new monster when countered. 3.2.3,
  3.2.3.1 a stack is one card; only the top card's information counts.
  3.4.5 rage threat. 4.4.5.1 zone 7 is in front of zone 4. 4.7.2 the new
  invading monster goes on top. 5.15.1.1–5.15.1.2.1 counter: move behind,
  next rank from the monster deck, lose if none. 7.4.2–7.4.3 counter phase.
  7.5.2 end-phase advance. 8.2.1 battle rank vs your zone (7 ≤ 7). 8.5.1
  same rank and shared trait; 8.5.1.1 +1 rage. 10.5.2.3.1 a played monster
  card is stacked on top.
- Q53: "Q: Do the Threat Level of monster cards in a stack get added together? A: No, they do not. Only the top-most card is present in the zone, so only that card's abilities and Threat Level is considered."
- Q55: "Q: When a monster card is countered, can you play a higher ranked monster card from the hand instead of the Monster Deck? A: No, you may not."
- Q56: "Q: When a new monster card is played, does the previous one get discarded? A: No, it does not. The existing monster card stays and the new one is stacked above it."
- Q60: "Q: When a monster card is played, can a different monster card be played as well? A: This is generally not possible. When playing a monster card, both cards must share a common Trait. For example, if there is a blue《Biollante》, 《Godzilla》cannot be played as they do not share a Trait."
- Q87: "Q: What are the advantages of playing a new monster card from your hand during the Main Phase? A: Some advantages include playing monster cards with a higher Threat Level or to trigger "Enter" abilities. When a monster card is played from the hand, you'll also gain 1 Rage."
- Q88: "Q: Is the counter successful if the total Counter Power is the same as the opponent's Threat Level? A: Yes, as long as the value is equal or greater, it will be successful."
- Q89: "Q: Which happens first: retreating due to being countered or ranking up due to being countered? A: Retreating will happen first."
- Q288: "Q: If your monster is countered and there are no monster cards in your Monster Deck that share a required trait to play, what happens? A: You can no longer play a monster card, so your opponent wins by Counter Victory."

## Open questions

1. **A lesson the player "loses".** The player does everything right and is
   still countered, to show rank-up from their own side. Alternative: end at
   step 5 (the monster play) and leave rank-up to Lesson 05 (opponent's side)
   and Lesson 08. Maintainer's call (course content).
2. ~~**Once-per-turn monster play.**~~ Settled 2026-12-10: the limit is a
   rule, and this lesson teaches it (step 6). The English 8.5 omits it; the
   Japanese original has it, rules-ja.txt 8.5.2: 「この行動は各ターン中に 1 回のみ実行できます。」 ("This action can be performed only once per turn"; the English 8.5 omits it). The engine enforces it
   (`has_played_monster_this_turn`).
3. **Rage after rank-up.** Does the rank IV monster keep the 1 rage? Rule 3.4.1
   gives rage to the invading monster (the stack); the text avoids the claim.
4. **Player prompt on the opponent's turn.** Step 10's rank-up choice is the
   player's prompt during P2's turn, inside a waiting explain step. hunterdurbin/godzilla-sim-issue-tracker#152 row 27
   only fixes prompt answers on action steps. Auto-answer when there is one
   candidate?
