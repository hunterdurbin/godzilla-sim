extends CardEffect
## EBP04-056: Kumonga(2004) - Battle Rank 2 (Green)
## If this card is in the same column as your opponent’s monster card and your
## opponent’s <Rage> is 0, your opponent cannot invade.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["blocks_invade"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func prevents_opponent_invasion(ctx: EffectContext) -> bool:
	if ctx.opponent_has_rage():
		return false
	return is_in_opponent_monster_column(ctx)
