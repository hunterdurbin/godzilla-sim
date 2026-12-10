extends CardEffect
## EBP04-006: Godzilla(2004) - Monster Rank 4 (Red)
## <Opponent’s Turn> If you have 3 or more rank 1 strategy cards in your discard pile,
## all of your opponent’s rank 5 or lower battle cards cannot engage with this card.
## (Their counter power is not included in the total during the counter phase.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func get_engagement_restriction(ctx: EffectContext) -> int:
	# Opponent's turn only
	if ctx.is_own_turn():
		return -1
	if CardUtils.count(ctx.owner.discard_pile, CardUtils.is_strategy_of_rank.bind(1)) < 3:
		return -1
	return 5
