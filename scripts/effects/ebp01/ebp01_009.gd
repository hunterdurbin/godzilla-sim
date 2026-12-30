extends CardEffect

## EBP01-009: Godzilla(2023) - Monster Rank 3 (Burst II)
## <Burst 2> (You can play this card from rank II. If you do, send this card
## to your discard pile at the beginning of that turn's end phase.)
## <When Invading> If this card has 2 or more <Rage>, <Destroy> 1 of your
## opponent’s rank 6 or lower battle cards. (If you invaded 2 zones, activate
## this effect 2 times)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 6


func bot_can_fulfill_on_when_invading(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.rage >= 2


func get_burst_rank() -> int:
	return 2


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if ctx.owner.rage >= 2:
		await ctx.effect_handler.destroy_zone_target(
			ctx.owner.player_id, ctx.opponent,
			func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 6,
			PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [6]))
