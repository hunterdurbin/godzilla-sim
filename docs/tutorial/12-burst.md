# Lesson 12 — Keyword: Burst

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Optional keyword
lesson. Conventions: [README](README.md#conventions).

## Goal

【Burst N】 lets you play a higher-rank monster card from your hand while
your monster is rank N. It stays only until your end phase, then goes to the
discard pile.

**End condition:** at your end phase, ESD01-005 is sent to your discard pile
and Godzilla(2023) rank I is your monster again.

## Starter decks

- You (P1): **ESD01** Godzilla Minus One (ESD01-005 【Burst 1】【Enter】).
- Opponent (P2): **ESD02** Heisei Series Godzilla.

## Preset board

Your third turn; both monsters are rank I in zone 3.

Turn **5** · turn player **P1** · phase **MAIN**, sub-phase 0 (the F4 Turn dialog always sets sub-phase 0, which runs the beginning-of-main check timing, 7.3.1; no beginning-of-main ability is on this board) · first player P1 · flags: has_invaded_this_turn = false, has_played_monster_this_turn = false (both players)

**P1 (you, bottom board `Player1Board`)** (ESD01)

- Invading monster (bottom → top): ESD01-001 Godzilla(2023); position **Zone 3**; rage **0**
- Monster deck: ESD01-002 Godzilla(2023), ESD01-003 Godzilla(2023), ESD01-004 Godzilla(2023)
- Zones: all empty
- Strategy zones: both empty
- Hand (6): ESD01-005 Godzilla(2023) (monster II, threat 12,000, inv 1); ESD01-006 Godzilla(2023) (monster III, threat 23,000, inv 1); ESD01-008 Shinseimaru (battle 2, CP 2,000, inv 1); ESD01-013 Ginza Annihilated (strategy 4, inv 1); ESD01-015 Operation Wadatsumi (strategy 7, inv 1); ESD01-009 Reinforcements (battle 4, CP 2,000, inv 1)
- Discard pile (0): empty
- Deck (44, top → bottom): positions 1–44: the rest of the list in card-id order — ESD01-002 ×2, ESD01-003 ×2, ESD01-004 ×2, ESD01-005 ×3, ESD01-006 ×3, ESD01-007 ×4, ESD01-008 ×3, ESD01-009 ×3, ESD01-010 ×4, ESD01-011 ×4, ESD01-012 ×4, ESD01-013 ×3, ESD01-014 ×2, ESD01-015 ×3, ESD01-016 ×2

**P2 (opponent, top board `Player2Board`)** (ESD02)

- Invading monster (bottom → top): ESD02-001 Godzilla(1984); position **Zone 3**; rage **0**
- Monster deck: ESD02-002 Godzilla(1989), ESD02-003 Godzilla(1992), ESD02-004 Godzilla(1994)
- Zones: all empty
- Strategy zones: both empty
- Hand (5): ESD02-005 Godzilla(1993) (monster III, threat 20,000, inv 1); ESD02-009 Super-X (battle 4, CP 3,000, inv 1); ESD02-014 The Legend of Infant Island (strategy 5, inv 2); ESD02-015 Burning Godzilla's Rampage (strategy 7, inv 1); ESD02-006 Godzilla(1995) (monster IV, threat 36,000, inv 1)
- Discard pile (0): empty
- Deck (45, top → bottom): positions 1–45: the rest of the list in card-id order — ESD01-016 ×2, ESD02-003 ×3, ESD02-004 ×3, ESD02-005 ×3, ESD02-006 ×3, ESD02-007 ×4, ESD02-008 ×4, ESD02-009 ×3, ESD02-010 ×4, ESD02-011 ×4, ESD02-012 ×4, ESD02-013 ×2, ESD02-014 ×3, ESD02-015 ×3

## Steps

1. **explain** · card **ESD01-005 Godzilla(2023)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (II), *【Burst 1】*, *【Enter】 text*, *threat level* (12000) · top
   STR_TUTORIAL_L12_STEP_01 (12.5.1, 12.5.2; Q142)
   - The lesson file names the two keyword callouts as one *text* callout
     (Open question 4).
2. **explain** · card **ESD01-006 Godzilla(2023)** @ `Player1Hand`, enlarged ·
   callouts: *【Burst 2】* (the *text* callout) · top
   STR_TUTORIAL_L12_STEP_02 (12.5.2)
3. **action** · `ActionPanel/Row2/PlayMonster` · top
   STR_TUTORIAL_L12_STEP_03
   - Allowed action: `PLAY_MONSTER` **ESD01-005** from hand (Burst play).
   - Fixed prompt answers: hand card = ESD01-005.
4. **explain** · `P1.Zone3` + `P1.RageDisplay` · top
   STR_TUTORIAL_L12_STEP_04 (12.5.2, 8.5.1.1; Q105)
5. **explain** · `P2.Zone3` · bottom · *waits for:* opponent move 1
   STR_TUTORIAL_L12_STEP_05 (12.2.2, 5.7.2; Q106, Q164)
6. **explain** · `ActionPanel/Row2/PlayMonster` · top
   STR_TUTORIAL_L12_STEP_06 (8.5.2 in the Japanese rules; Q240)
7. **action** · `ActionPanel/Row2/EndMain` · top
   STR_TUTORIAL_L12_STEP_07
   - Allowed action: `PASS`.
8. **explain** · `P1.Zone3` → `P1.DiscardInfo` · top · *waits for:* the
   end-phase Burst discard (in the lesson file: your end-phase advance,
   Open question 5)
   STR_TUTORIAL_L12_STEP_08 (12.5.2, 12.5.3; Q107, Q144)
9. **explain** · spotlight none · centre
   STR_TUTORIAL_L12_STEP_09 (3.4.1, 12.5.2)

## Scripted opponent moves

During your turn 5 (P2's choice for the 【Enter】):
1. P2 discards **ESD02-015** Burning Godzilla's Rampage (hand 5 → 4).

## Rules cited

- 5.7.2 "discard until you have (number) cards". 8.5.1.1 +1 rage when a
  monster is played. 12.2.2 【Enter】. 12.5.1–12.5.2 【Burst (rank)】;
  12.5.3 the monster underneath is not considered to have entered.
- Q105: "Q: When a monster card appears through Burst, will I also gain 1 Rage? A: Yes, you will."
- Q106: "Q: If a monster card is played through Burst and has an Enter ability, does that ability trigger? A: Yes, they do."
- Q107: "Q: If a monster card is played through Burst, but returns to the original monster card during the End Phase and that monster card has an Enter ability, does that ability trigger again? A: No, it does not."
- Q142: "Q: What is the 【Burst】 icon? A: This icon indicates that the card has the 【Burst】 ability. 【Burst】 allows you to temporarily play that monster card from your hand. For example, with 【Burst II】, if your current monster is Rank II during the Main Phase, you may play it from your hand ignoring its rank. A monster played with Burst is placed in the discard pile at the start of the End Phase, and the original monster returns."
- Q144: "Q: If a monster card is played via 【Burst】 and then returns to the original monster during the End Phase, does the returned monster’s 【Enter】 ability activate again? A: No, it does not."
- Q164: "Q: When an effect makes the opponent discard cards, who chooses which cards are discarded? A: The opponent chooses."
- Q240: "Q: After playing a monster via 【Burst】, can you play another monster during the Main Phase? A: No, you may not."

## Open questions

Settled while building the lesson file
(hunterdurbin/godzilla-sim-issue-tracker#172); the maintainer may still
override them.

1. ~~**Why Burst, in one sentence?**~~ Decided 2026-12-10: yes, step 9
   says so. The rage stays: rage belongs to the invading monster (3.4.1) and
   12.5.2 sends only "this card from the invading monster" to the discard
   pile; the engine's end-phase Burst discard
   (`scripts/core/actions/phase_actions.gd` `execute_end_phase_burst_discard`)
   leaves rage untouched.
2. **Burst vs normal play prompt.** At rank I, ESD01-005 can only be played
   through Burst; confirm the engine asks nothing.
   **Confirmed:** the engine opens no prompt for the player on the play (or
   anywhere in the lesson); `PLAY_MONSTER` ESD01-005 is a Burst play by
   itself (`scripts/core/actions/play_actions.gd`), and ESD01-005 is the only
   playable monster (ESD01-006 needs rank II).
3. **Opponent's discard is a prompt on the player's turn** (hunterdurbin/godzilla-sim-issue-tracker#152 row 26 only covers
   opponent moves on the opponent's turn). Scripted move 1 answers it.
   **Settled** by the row 26 amendment (2026-12-10): the scripted seat's
   answer (`choose_hand_discards` ESD02-015) is given inside the play's
   resolution and is not held; step 5 waits on it having been given
   (`scripted_action_taken`), so it is ready as soon as step 4's Next
   reaches it.
4. **Keyword callouts.** Card callouts are anchored per card frame
   (hunterdurbin/godzilla-sim-issue-tracker#157 amendment), and a keyword's
   line in the text box moves from card to card, so 【Burst 1】 and the
   【Enter】 text share the frame's *text* callout (steps 1 and 2). Per-keyword
   callouts would need anchors per card, not per frame.
5. **End-phase narration timing.** The Burst discard is not an engine
   moment; it runs at the beginning of the end phase, just before the
   advance (`scripts/tutorial/README.md` § Waits). Step 8 waits on your
   end-phase advance: it shows once the Burst card is in the discard pile
   and rank I is on top, and lets the advance run (your monster moves to
   zone 4). The goal waits on your end-phase refill, so steps 8–9 read that
   board in your end phase, before the hand refill and the opponent's turn.
6. **Wording changed from the draft** (for the maintainer's pass): step 1
   adds a comma after "rank I" and says "your discard pile" for "the
   discard pile"; step 4 says "on top of your stack" for "on top"; step 8
   writes the keyword as 【Enter】 for "Enter". Steps 4–6 and 8 also bold
   their key words ("+1 rage", 【Enter】, "one monster play", "End phase:").
