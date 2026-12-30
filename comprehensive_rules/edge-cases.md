# Edge cases to ask a judge about

Weird interactions that no official ruling settles. Each entry gives the
question to ask, what the simulator does until a judge answers, and the
rulings and rules that behaviour rests on, quoted beside it. The effect script
of each card involved carries the same case in its header.

**Adding an entry:** take the next `EC` number, and add the case to the effect
scripts too. Quote every source with its Q or rule number, and say what it does
not cover.
**When a judge or a new ruling answers:** write the answer, its source and the
date under the entry, change Status to `Answered`, and fix the simulator if it
differs.

Status is one of `Open` (assumed, not asked yet), `Asked` or `Answered`.

---

## EC-1: An effect plays Godzilla Earth while Zone 8 is not available

- **Status:** Open
- **Cards:** EBP04-067 Godzilla Earth, with any effect that plays it, such as
  EBP03-080 Odo Island
- **Ask:** Godzilla Earth says "This card can only be played in zone 8." Does
  that also apply when another card's effect plays it? If my monster is in
  zone 8, or my opponent's SpaceGodzilla (EBP02-055) blocks it, can the effect
  not play it at all?
- **Assumed:** Yes to both. An effect can play it only in zone 8. When zone 8
  is not available, the effect can't play it.
- **In the simulator:** as assumed. Every play applies the limit
  (`EnterZone.rule_legal_zones`;
  hunterdurbin/godzilla-sim-issue-tracker#387).

Sources:
- Japanese card text: 「これはエリア８にしか出現できない。」 It uses 出現, the
  same verb as plays by effects.
- Q215 (EBP01-073): "Q: Even when played by another effect or swapped with a
  card in hand, must this card still meet its appearance conditions? A: Yes, it
  does." It is about another card, whose condition is not a zone.
- Q269 (EBP02-055): "Q: If there is a mandatory effect to “play” a card and
  another effect that says it “cannot be played,” what happens? A: It cannot be
  played. In general, “cannot” takes priority."
- Rule 1.3.3: when an effect tells a player to do something and another effect
  restricts it, the restriction takes precedence.

## EC-2: Engineered Future when the highest-rank card can't be played

- **Status:** Open
- **Cards:** ESD05-005 Engineered Future, with EBP04-067 Godzilla Earth or
  EBP01-073 Godzilla Against Mechagodzilla (both rank 7)
- **Ask:** Engineered Future says "play 1 battle card with the highest rank from
  your discard pile." Godzilla Earth is the only card with the highest rank
  there, and zone 8 is not available. Do I play nothing, or the card with the
  next highest rank? The same for Godzilla Against Mechagodzilla ("This card
  cannot be played if you have 7 or fewer monster cards in your discard pile.")
  with 7 or fewer monster cards there.
- **Assumed:** Nothing is played, and the card stays in the discard pile.
  It is still the highest rank there, so a lower card does not qualify. If
  another card shares that rank, that one is played.
- **In the simulator:** as assumed
  (hunterdurbin/godzilla-sim-issue-tracker#387,
  hunterdurbin/godzilla-sim-issue-tracker#393).
- **Depends on:** EC-1, for Godzilla Earth. Q215, quoted there, settles that
  Godzilla Against Mechagodzilla can't be played.

Sources:
- Q269, quoted in EC-1: a mandatory "play" loses to "cannot be played". It does
  not say whether another card is chosen instead.
- Rule 1.3.2: "If anything attempts to make a player do something they cannot
  perform, nothing happens."
- Q668–Q672, Q706 and Q707 are about Engineered Future. None covers a
  highest-rank card that can't be played.

## EC-3: Crystal Prison releases a card that can't be played

- **Status:** Open
- **Cards:** EBP05-058 Crystal Prison, with EBP04-067 Godzilla Earth or
  EBP01-073 Godzilla Against Mechagodzilla, stored after its rank was reduced
  to 4 or lower
- **Ask:** Crystal Prison leaves play and says to "play each battle card
  underneath it, keeping them stacked", in zones I choose. Must Godzilla Earth
  go to zone 8? If zone 8 is not available, what happens to it and the cards
  stacked with it? And what happens to Godzilla Against Mechagodzilla while I
  have 7 or fewer monster cards in my discard pile?
- **Assumed:** Godzilla Earth can only go to zone 8. A card that can't be
  played goes to the discard pile with its stack.
- **In the simulator:** as assumed (`EnterZone.enter_stack`;
  hunterdurbin/godzilla-sim-issue-tracker#387,
  hunterdurbin/godzilla-sim-issue-tracker#393).
- **Depends on:** EC-1, for Godzilla Earth.

Sources:
- Q215 and Q269, quoted in EC-1.
- Q270 (EBP02-055): "Q: Does this effect also prevent cards from being played
  via effects such as 【Evolution】? A: Yes, it does." So a "cannot be played"
  effect stops plays by effects.
- Q728 (EBP05-058): "Q: When this card leaves the strategy zone and the battle
  cards are played again, can you switch the top and bottom order of the
  stacked cards? A: No, you may not." It calls the release a play.
- No ruling says where a stored card goes when it can't be played. The discard
  pile is our assumption.

## EC-4: Multi-purpose Fighting System-3 reveals a red/blue battle card

- **Status:** Open
- **Cards:** EBP03-011 Multi-purpose Fighting System-3, with a battle card that
  is both red and blue (none exists yet)
- **Ask:** The card says "Add up to 1 red battle card and up to 1 blue battle
  card among them to your hand." If a red/blue battle card is among them, can I
  add it as the red card and another blue card as well, or as the blue card and
  another red card as well? Can I add two red/blue cards, one as each?
- **Assumed:** Yes to all. A red/blue card is added as either the red card or
  the blue one, whichever I choose, and uses up only that one. The order I pick
  in does not matter. I never add more than 2 cards, 2 cards that are only red,
  or 2 that are only blue.
- **In the simulator:** as assumed (`PickLimits`;
  hunterdurbin/godzilla-sim-issue-tracker#364).

Sources:
- Japanese card text: 「その中の赤と青の交戦カードをそれぞれ１枚手札に加え、残りを
  捨て札にする。」 It asks for one of each (それぞれ), and does not mention a card
  of both colors.
- Q395, and Q396 with the same text, which is linked to EBP03-011: "Q: How are
  cards with multiple colors treated in terms of color? A: It has both colors.
  For example, a “Red/Blue” card is treated as both Red and Blue." Japanese:
  「「その両方の色」を持っています。 例えば「赤青」であれば、「赤」としても「青」としても扱われます。」
  They do not say whether such a card uses up one of the two picks or both.

## EC-5: Mothra(imago)(1992) when one effect discards several cards

- **Status:** Open
- **Cards:** EBP04-052 Mothra(imago)(1992), with any opponent's effect that
  discards more than 1 card from your hand, such as EBP01-079
- **Ask:** Mothra is in zone 8, and one effect of my opponent makes me discard
  3 cards. Does my monster card's Rage increase by 2, or by 2 for each card (6)?
- **Assumed:** By 2 for each card.
- **In the simulator:** as assumed
  (hunterdurbin/godzilla-sim-issue-tracker#402).

Sources:
- Card text: "Whenever your opponent’s effect causes you to discard cards from
  your hand, if this card is in zone 8, increase your monster card’s <Rage> by
  2." Japanese: 「相手の効果であなたが手札を捨てるたび、これがエリア８にいるなら、
  あなたの怪獣カードの<怒り>を２増やす。」 The Japanese does not say whether the
  event is one card or the whole discard; the English "cards" could be read as
  the whole discard.
- Q455 (EBP03-015, EBP03-016, EBP03-017): "Q: If you discard multiple cards, does
  it trigger that many times? A: Yes, they do." Japanese: 「Q: 複数の手札を捨てた場合、
  その枚数分発動しますか？ A: はい、発動します。」 Those cards say "Whenever you discard a
  battle card from your hand" (「あなたが手札から交戦カードを捨てるたび」), with the
  same たび. The ruling is not linked to Mothra.
- Rule 10.6.2.1: "If an automatic ability’s trigger condition is fulfilled
  multiple times, that automatic ability enters standby that many times." It
  does not say what counts as one time here.
- EBP05-046, for a similar wording, explains itself: 「相手が交戦カードの効果でカードを
  引くたび、あなたの怪獣カードの<怒り>を１増やす。(例えば２枚引いて２枚捨てたら<怒り>を
  ２増やす)」, so 2 cards drawn give Rage 2. It is about draws, which happen one at a
  time (rule 5.4.3).
- Q573 and Q598, the rulings linked to Mothra, are about playing into an occupied
  zone and who activates the effect.

## EC-6: All Together: a sweep of each player's cards on another player's turn

- **Status:** Open
- **Cards:** EBP01-004 Godzilla(1954), with an effect of the turn player that
  advances it to zone 8, such as EBP05-067; likewise ESD03-002 Godzilla(2026)
  entering during another player's main phase
- **Ask:** At a table of 3 or more, the turn player's effect moves my
  Godzilla(1954) to zone 8 during their main phase. Does "<Destroy> all battle
  cards in each player's zones" destroy every player's battle cards, or only
  mine and the turn player's?
- **Assumed:** Every player's, on anyone's turn.
- **In the simulator:** as assumed: a sweep of each player's cards covers
  every player (`EffectContext.swept_opponents`,
  hunterdurbin/godzilla-sim-issue-tracker#211 row 6).

Sources:
- AT-6.2: 「相手を選ばずに、各プレイヤーに効果を及ぼすカードは全員に効果を及ぼせる。」 (cards
  that affect each player without choosing an opponent affect everyone), and
  AT-6.2.1: 「決着」 destroys every player's battle cards. Neither says on whose
  turn; read alone they favour every player.
- AT-6.1.1: 「対戦相手のターン中：そのターンプレイヤーを自動的に選ぶ」 (on an opponent's
  turn, the turn player is chosen). It is about effects that choose an
  opponent, which this one does not.
- In a counter phase there is no question: the opponents who are not the
  counter opponent are treated as not there (AT-5.4.2).

## EC-7: Declining to search your deck

- **Status:** Open
- **Cards:** EBP04-072 Sanda
- **Ask:** The English text says "you may search your deck". Can I choose not to
  search at all, so that my deck is not shuffled? Or do I always search and
  shuffle, and only choose whether to take a card?
- **Assumed:** I can choose not to search. Then I look at no card, my deck is
  not shuffled, and nothing else in the ability happens. If I do search and take
  no card, my deck is shuffled.
- **In the simulator:** as assumed. You are asked "Search your deck?" before any
  card is shown, whatever your deck holds
  (hunterdurbin/godzilla-sim-issue-tracker#418).

Sources:
- EBP04-072: "Whenever your opponent plays a battle card from their deck, if this
  card is in zone 5, you may search your deck for up to 1 card, add it to your
  hand, then shuffle your deck." Japanese: 「相手が山札から交戦カードを出現させる
  たび、これがエリア５にいるなら、あなたは自分の山札からカードを１枚まで探して手札に
  加え、山札をシャッフルする。」
- The Japanese text says "up to 1" (１枚まで) but has no "you may" (てよい). Read
  alone, it would always search and shuffle. The simulator follows the English text
  for this card, a named exception to the rule that the Japanese card text wins.
- Q124, for Evolution only: "Q: At the start of the Main Phase, can I choose not to
  activate Evolution at all, including the searching and shuffling of my deck? A:
  Yes, you may." Its Japanese rule does say てよい (12.6.2: 「探して公開してよい」).
- Q560 (EBP04-072): "Q: If a valid card exists in the deck when
  searching, can you choose not to find it? A: Yes, you may." It is about a search
  that is made, and doesn't say whether it can be declined.

## EC-8: Evolving in a zone where no card can be played

- **Status:** Open
- **Cards:** every card with 【Evolution】, and every effect that says "evolve"
- **Ask:** My battle card with 【Evolution】 is in a zone where I can't play a card:
  my own monster is there, or my opponent's SpaceGodzilla (EBP02-055) blocks it.
  The card can't evolve. May I still search my deck and shuffle it?
- **Assumed:** No search. I am not asked, I look at no card and my deck is not
  shuffled, whatever it holds.
- **In the simulator:** as assumed. The game log shows the card's Evolution as
  "(blocked)" (`CardMover.perform_evolution`;
  hunterdurbin/godzilla-sim-issue-tracker#418). In a zone where a card can be
  played, I may search even if my deck holds no card that fits, and the deck is
  then shuffled.

Sources:
- 5.11.1.1: "If a battle card is to be played to a specific zone due to an effect, if
  that zone is occupied by your invading monster, that battle card is not played."
- Q270 (EBP02-055): "Q: Does this effect also prevent cards from being played via
  effects such as 【Evolution】? A: Yes, it does." / 「この効果は【進化】などのカードの
  効果による出現も「できない」のですか？」「はい、そうです。」 It says that the card
  is not played, not what happens to the search.
- 1.3.2: "If anything attempts to make a player do something they cannot perform,
  nothing happens." This is the reading used: the Evolve as a whole can't be
  performed. It goes on: "If anything attempts to make a player do something they can
  only partially perform, then the player only performs the part they can." Read
  that way, the search and the shuffle would remain.
- Japanese 12.6.2: 「山札から等級が（等級）以下で（特徴）を特徴に持つ交戦カードを 1 枚
  探して公開してよい。公開した場合、このカードをその公開したカードに進化させる。探した
  場合、山札をシャッフルする」 The shuffle follows the search, not the evolve. It
  doesn't say whether you may search when the card can't evolve.
- 5.8.1.2: "If information other than the number of cards is specified, there is no
  guarantee that there are cards with that information in the deck." It lets you
  search a deck that holds no such card; it is not about a zone.

## EC-9: A vertical move into zone 8 and "when this card reaches zone 8"

- **Status:** Open
- **Cards:** EBP01-004 Godzilla(1954), with EBP03-068 Godzilla Flies or
  EBP04-078 The Slithering Disaster
- **Ask:** My Godzilla(1954) is in zone 3, and a card moves it vertically to
  zone 8. Does "When this card reaches zone 8, <Destroy> all battle cards in each
  player's zones" activate? And do "whenever this card advances" abilities
  activate on such a move?
- **Assumed:** Every move into zone 8 is reaching it, so it activates, once.
  A vertical move is not an advance, so "advances" abilities do not activate.
- **In the simulator:** as assumed (`MonsterMover.teleport`,
  `CardEffect.on_monster_reached_zone`;
  hunterdurbin/godzilla-sim-issue-tracker#450). The battle card in zone 8 is
  crushed during the move, and the ability resolves after the card that moved the
  monster.

Sources:
- EBP01-004: "When this card reaches zone 8, <Destroy> all battle cards in each
  player's zones." Japanese: 「これがエリア８に到達した時、各プレイヤーの交戦カードを
  すべて<破壊>する。（進攻の場合、前進をすべて終えてから発動）」 It says 到達 (reach),
  not 前進 (advance), and its note about an invasion speaks of one way to get there.
- EBP03-068: "Move your rank III or higher monster card in zone 3 vertically to
  zone 8." Japanese: 「エリア３にいるあなたの等級Ⅲ以上の怪獣カードをエリア８に縦方向に
  移動させる。(その際、エリア４～７にいるあなたの交戦カードは破壊されない)」
- EBP04-078: "Move an opponent’s monster card in zones 3–5 vertically. (Move it from
  zone 3 to zone 8, from zone 4 to zone 7, or from zone 5 to zone 6. Battle cards in
  zones between them are not <Destroy>.)" Japanese: 「エリア３～５にいる
  相手の怪獣カードを縦方向に移動させる。(エリア３→８、４→７、５→６に移動させ、その際、
  間のエリアにいる相手の交戦カードは破壊されない)」
- Q158 (EBP01-004, EBP01-011, EBP01-037): "Q: Do abilities like “When this
  advances” or “When this reaches” also trigger during End Phase advancement or
  advancement caused by card effects? A: Yes, they do." Japanese: 「Q: 「前進した時」や
  「到達した時」は、エンドフェイズの前進やカード効果による前進でも発動しますか？ A: はい、
  発動します。」
- Q44: "Q: Do abilities such as "When this card advances" and "When this card
  reaches" activate during the End Phase or movement due to an ability? A: Yes, they
  do." Its Japanese is the same as Q158's: the "movement" is 前進, an advance.
- Q222 (EBP01-004): "Q: If you play this card via 【Burst】 onto a monster in zone 8,
  does “When this reaches zone 8” trigger? A: No, it will not." Japanese: 「Q: エリア８に
  いる怪獣カードに対してこのカードを「強襲」で出現させました。「エリア８に到達した時」は
  発動しますか？ A: いいえ、しません。」 Nothing moved there.
- Rule 5.13.1: an advance puts the monster in "the zone with a zone number greater
  than the zone number of the currently occupied zone by 1". From zone 3 to zone 8
  is not that.
- No ruling names a vertical move together with "reaches" or "advances".
