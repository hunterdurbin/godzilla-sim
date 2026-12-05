extends CardEffect

## ESD02-005: Godzilla(1993) - Monster Rank 3
## <When Invading> Reduce your opponent's <Rage> by 1.
## (If you invaded 2 zones, activate this effect 2 times.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_when_invading(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return opponent.has_rage()


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
