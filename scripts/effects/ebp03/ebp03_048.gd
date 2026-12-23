extends CardEffect
# Mechagodzilla(1993) (Battle R6)
# <Enter> If there are 2 or more other battle cards in your zones, reduce your
# opponent’s <Rage> by 1.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (<Enter>): what it can take now.
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	return owner.get_battle_card_zone_indices().size() >= 2


func on_enter(ctx: EffectContext) -> void:
	var my_id: String = ctx.card_data.get("id", "")
	var other_battle_count: int = ctx.owner.count_battle_cards_matching(func(c: Dictionary) -> bool:
		return c.get("id", "") != my_id)

	if other_battle_count < 2:
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
