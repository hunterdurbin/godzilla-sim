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
	## The -1 resolves on our turn. Read before the invasion moves our
	## monster, as EBP05-017 does: a floor that depends on the zones
	## (EBP05-005's <Dominate>) is read on the current ones, so an invasion
	## that ends the <Dominate> is under-rated (approximate).
	return opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
