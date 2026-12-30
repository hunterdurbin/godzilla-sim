extends CardEffect

## EBP05-031: Baby Godzilla - Battle Rank 2 (Blue)
## You can play 《Little Godzilla》 battle cards from your hand by ignoring
## their rank and placing them on top of this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: Only from the hand (the Play action or an effect playing it
##   from the hand). The card stacks on top instead of overloading it.
## Rules: Engine-enforced through hosts_play_on_top (RulesEngine skips the
##   rank cost for this zone; EnterZone stacks the card).
##   Official Q&A: Q719 "Q: Can you place cards on top of it at any time, and
##   as many as you like? A: No, you may not. You can place only 1 card, and
##   only during your Main Phase, the same as a normal play." Q738 "Q: If a
##   card is played on top of this card, is this card destroyed? A: No, it is
##   not. It stays stacked underneath the played card."
## Interactions: EBP05-033 Little Godzilla evolves into Godzilla Jr.
## Implementation notes: A Little Godzilla
##   played into this zone always stacks (the "may" is playing it here at
##   all): the overload alternative is not offered.


func get_bot_tags() -> Array[String]:
	return ["plays_other_cards"]


func hosts_play_on_top(_ctx: EffectContext, card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and CardUtils.has_trait(card, CardEnums.CardTrait.LITTLE_GODZILLA)
