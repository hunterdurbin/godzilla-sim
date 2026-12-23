extends CardEffect

## EBP02-075: Chibi Mothra - Battle Rank 3 (White)
## <Enter> If a card named "Chibi Mechagodzilla" is in your zones,
## reduce your opponent's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (<Enter>): what it can take now.
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	return owner.has_card_in_zones_matching(
		func(c: Dictionary) -> bool: return c.get("name", "") == "Chibi Mechagodzilla")


func on_enter(ctx: EffectContext) -> void:
	var has_mechagodzilla: bool = ctx.owner.has_card_in_zones_matching(
		func(c: Dictionary) -> bool: return c.get("name", "") == "Chibi Mechagodzilla")

	if has_mechagodzilla:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
