extends CardEffect

## EBP05-018: King Ghidorah(2026) - Monster Rank 4 (Green)
## <Enter> If there are 5 or more 《MINUS ZERO》 cards in your discard pile,
## your opponent discards cards until they have 2 cards remaining in their
## hand.
##
## Tested: Yes
## Known issues: None
## Edge cases: An opponent with 2 or fewer cards in hand discards nothing.
## Rules: Q788 "Q: When an effect makes the opponent discard cards, who
##   chooses which cards are discarded? A: The opponent chooses."
##   Q756 "Q: Do a monster card’s 【Enter】 abilities trigger when it appears
##   after being countered? A: Yes, they do."
## Interactions: EBP05-013, EBP05-014 and MINUS ZERO invasion costs fill the
##   discard pile it counts.
## Implementation notes: None

const MINUS_ZERO_NEEDED := 5
const HAND_LEFT := 2


func get_bot_tags() -> Array[String]:
	return ["disrupts_hand"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return _has_minus_zero_cards(owner) and opponent.hand.size() > HAND_LEFT


func on_enter(ctx: EffectContext) -> void:
	if _has_minus_zero_cards(ctx.owner):
		await ctx.effect_handler.discard_hand_to(ctx.opponent.player_id, HAND_LEFT)


static func _has_minus_zero_cards(owner: PlayerState) -> bool:
	return CardUtils.count(owner.discard_pile, CardUtils.is_minus_zero) >= MINUS_ZERO_NEEDED
