extends CardEffect
# Aqua Mothra R4
# If you have a card with <Base> in play, this card gains +10,000 threat level.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_threat_level(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.has_strategy_in_play_matching(CardUtils.is_base)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	if ctx.owner.has_strategy_in_play_matching(CardUtils.is_base):
		return 10000
	return 0
