extends CardEffect

## ESD02-005: Godzilla(1993) - Monster Rank 3
## <When Invading> Reduce your opponent's <Rage> by 1.
## (If you invaded 2 zones, activate this effect 2 times.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: 5.19.2.1 (Rage floor caps the reduction; bot hint)
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The -1 would lower the opponent's Rage now (it resolves on our turn):
	## it is neither prevented (EBP03-004) nor held at a Rage floor
	## (EBP05-005; 5.19.2.1: 'If, for any reason, this value can only be
	## decreased down to a certain value, the value is decreased until it
	## reaches that value.') — EffectHandler.get_reducible_rage, the cap
	## RageMover applies.
	if effect_handler == null:
		return opponent.has_rage()
	return effect_handler.get_reducible_rage(opponent.player_id, owner.player_id) > 0


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
