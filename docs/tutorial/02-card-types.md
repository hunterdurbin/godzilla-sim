# Lesson 02 — Card types

Draft script (hunterdurbin/godzilla-sim-issue-tracker#155). Conventions:
[README](README.md#conventions).

## Goal

Tell the three card types apart and read each one's numbers: monster (rank,
threat level), battle (rank, counter power), strategy (rank, text), plus the
invasion icon every card has (hunterdurbin/godzilla-sim-issue-tracker#152 row 20).

**End condition:** the player presses Next on the last step (no action step;
see Lesson 01, Open question 1).

## Starter decks

- You (P1): **ESD02** Heisei Series Godzilla.
- Opponent (P2): **ESD01** Godzilla Minus One.

## Preset board

Same snapshot as [Lesson 01](01-board-tour.md#preset-board) (turn 1, your main phase).

## Steps

1. **explain** · spotlight none · centre
   "Every card is one of three types: **monster**, **battle** or
   **strategy**. The type is printed on the card." (2.2.1–2.2.4; Q19)
2. **explain** · card **ESD02-001 Godzilla(1984)** @ `P1.Zone1`, enlarged ·
   callouts: *type* (Monster), *rank* (I, Roman numeral), *trait*
   (《Godzilla》), *threat level* (6000), *invasion icon* (1), *colour*
   (blue) · top
   "A **monster card**. Its rank is written in Roman numerals, I to IV. Its
   **threat level** is how hard it is to counter. Its **trait** decides which
   monsters can follow it." (2.2.2, 2.3.2.1, 2.4.1–2.4.2, 2.5.1, 2.6.1; Q129)
3. **explain** · card **ESD02-005 Godzilla(1993)** @ `Player1Hand`, enlarged ·
   callouts: *rank* (III), *threat level* (20000), *text* (【When Invading】) · top
   "Monster cards can also be in your deck. From your hand you can play one
   on top of your monster, or discard one to gain rage. You'll try both
   later." (6.1.1.2.1, 8.4.1, 8.5.1, 2.9.1)
4. **explain** · card **ESD02-009 Super-X** @ `Player1Hand`, enlarged ·
   callouts: *type* (Battle), *rank* (4, Arabic numeral), *counter power*
   (3000), *traits* (《Super-X》《Weapon》), *text* (【Awakening 4】【Enter】),
   *invasion icon* (1) · top
   "A **battle card**. You place it in one of your zones. Its **counter
   power** adds up with your other battle cards to counter the enemy monster.
   Its rank limits when you may play it: no higher than the zone number of
   your opponent's monster." (2.2.3, 2.3.2.2, 2.7.1, 7.4.2, 8.2.1; Q70)
5. **explain** · card **ESD01-016 Heat Ray** @ `Player1Hand`, enlarged ·
   callouts: *type* (Strategy), *rank* (1), *colour* (white), *text* · top
   "A **strategy card**. You activate it into a strategy zone and its text
   happens at once. Its rank must be no higher than the zone number of *your
   own* monster. White cards fit in any deck." (2.2.4, 2.3.2.3, 8.3.1,
   10.1.1.1.2, 6.1.1.3; Q28, Q76)
6. **explain** · card **ESD02-013 Destoroyah Perfect Form** @ `Player1Hand`,
   enlarged · callouts: *invasion icon* (2), *counter power* (13000), *rank* (8) · top
   "Every card has an **invasion icon** in the corner (footprint). Discard any
   card to invade, and your monster advances that many zones. A deck may hold
   at most 10 cards with a 2." (2.8.1–2.8.2, 8.6.1, 6.1.1.2.2; Q11, Q35)
7. **explain** · card **ESD02-009 Super-X** @ `Player1Hand`, enlarged ·
   callouts: *reminder text* (the part in brackets) · top
   "Words in brackets are reminder text. They explain a keyword but change
   nothing." (2.9.2; Q132)
8. **explain** · spotlight none · centre
   "Monster cards march and threaten, battle cards counter, strategy cards
   change the game. Next: what happens in a turn." (Recap; lesson complete.)

## Scripted opponent moves

None.

## Rules cited

- 2.2.1–2.2.4 card types. 2.3.2.1–2.3.2.3 monster / battle / strategy ranks.
  2.4.1–2.4.2 colour. 2.5.1 traits. 2.6.1 threat level. 2.7.1 counter power.
  2.8.1–2.8.2 invasion icon. 2.9.1–2.9.2 text, reminder text. 6.1.1.2.1
  monster cards may be in the main deck; 6.1.1.2.2 at most 10 cards with a 2
  icon; 6.1.1.3 colour must be white or the rank I monster's colour.
  7.4.2 counter power is summed in the counter phase. 8.2.1 battle rank vs
  the opponent monster's zone. 8.3.1 strategy rank vs your monster's zone.
  8.4.1 gain rage. 8.5.1 play a monster. 8.6.1 invasion. 10.1.1.1.2
  strategy text resolves when placed.
- Q11: "Q: Are there any deck-building requirements for the Main Deck? A: Your Main Deck must contain exactly 50 cards. All cards in the Main Deck must either be the same color as your rank I monster card in the Monster Deck, or be white. Additionally, cards with a footprint icon showing the number “2” (in the lower-right corner) may be included up to a total of 10 copies in the Main Deck."
- Q19: "Q: Are all cards that depict monsters considered “Monster Cards”? A: No. Only cards that explicitly say “Monster Card” in the upper-right corner are treated as Monster Cards under the rules."
- Q28: "Q: What does "Color" refer to? A: When building a deck, you may only use cards of the same color. All decks may only be constructed using cards of the same color as the rank I card from your Monster Deck. However, White cards can be used in any deck. For example, if you choose red, you may construct a deck with white and red cards. Additionally, during gameplay, certain card effects may also reference colors."
- Q35: "Q: Can any card be discarded from the hand to advance? A: Yes, any card may be discarded."
- Q70: "Q: What are the conditions for using a battle card in my hand? A: You may use a battle card if the rank of the battle card, indicated in the upper-left corner, is equal to or lower than the number of the zone in which the opponent's monster card is in. For example, if the opponent's monster card is in zone 4, you may use rank 1 to 4 battle cards."
- Q76: "Q: What are the conditions for using a strategy card in my hand? A: You may use a strategy card if the rank of the battle card, indicated in the upper-left corner, is equal to or lower than the number of the zone in which your monster card is in. strategy cards can be played into empty strategy zones. For example, if your monster card is in zone 4, you may use rank 1 to 4 strategy cards."
- Q129: "Q: What are the text such as 《Godzilla》 on the card? A: These are traits. They are information present on monster and battle cards, written under the name or at the bottom of the card. They are mainly referenced when playing monster cards or resolving abilities."
- Q132: "Q: On some cards that are the same except for their rarity, the text in parentheses is missing. Does that mean their abilities are different? A: No, their abilities are the same. The text in parentheses is simply a reminder or explanation as to what the ability does, and does not affect the ability itself."

## Open questions

1. **Callout anchors.** hunterdurbin/godzilla-sim-issue-tracker#152 row 11 names "cost, power, counter power, type"; this
   game has no cost. The callouts here are rank, threat level, counter power,
   trait, invasion icon, colour and text. The card art layout must expose
   anchor points for each (the enlarged `Card.tscn` / `CardZoomOverlay`), and
   threat level and counter power sit in the same corner on different card
   types.
2. **Card art vs data.** Callouts point at printed card art. Do the art files
   for ESD02-001, ESD02-005, ESD02-009, ESD01-016 and ESD02-013 show these
   fields where the callouts expect (and in English)?
3. **Opponent's hand.** P2's hand is face down here; it is in the snapshot
   only so the board is complete.
4. **Built as the lesson file (hunterdurbin/godzilla-sim-issue-tracker#162).**
   All eight steps are explain steps with no waits; the board is Lesson 01's
   (`assets/tutorial/boards/lesson_01_board_tour.json`). Step 2's *colour*
   points at the blue name bar (the monster frame had no colour anchor; added
   to `CardAnatomy`, with the same `STR_LESSON_CALLOUT_COLOUR` label). The
   art shows every field where the callouts expect, in English (checked in the
   playthrough screenshots; open question 2). A callout stack that ran off the
   bottom of the screen (traits, invasion icon, counter power sit at the
   card's foot) now slides up as a whole (`CardCalloutView.layout`).
   Step 4's *traits* callout points at the one line under the name, covering
   both 《Super-X》 and 《Weapon》.
