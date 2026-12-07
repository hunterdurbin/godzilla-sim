extends CardEffect

## EBP01-007: Godzilla(1975) - Monster Rank 4 (Burst III)
## <Burst3> (You can play this card from rank III. If you do, send this card to your
## discard pile at the beginning of your next end phase.)
## <When Invading> When this card <Destroy> your battle cards, reduce your opponent's
## <Rage> by 2.
##
## Tested: Yes
## Known issues: zone_had_battle_card is captured before the crush, so a
##   destroy replacement that saves the crushed card still reduces the Rage.
## Edge cases: 
##   1step, 1 crush => reduce rage x2 (works)
##   2step, 1 crush (first zone) => reduce rage x2? TODO: double check if this is intended
##   2step, 1 crush (second zone) => reduce rage x2? TODO: double check if this is intended
##   2step, 2 crush => reduce rage x4 (ability triggers twice) (works)
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_burst_rank() -> int:
	return 3


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	# "When this card <Destroy> your battle cards": the zone it invaded into
	# had a battle card on top, for the crush to <Destroy> (11.3.3). Captured
	# at collection time since the crush resolves before deferred abilities.
	if ctx.metadata.get("zone_had_battle_card", false):
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 2, ctx.owner.player_id)
