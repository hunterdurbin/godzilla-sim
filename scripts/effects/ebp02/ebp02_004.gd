extends CardEffect

## EBP02-004: Godzilla(2016) 3rd Form - Monster Rank 3 (Red)
## <Burst2> (You can play this card from rank II. If you do, send this card to your
## discard pile at the beginning of your next end phase.)
## <Enter> If there is a <《2nd Form》> card under this card, <Destroy> 1 of your
## opponent's rank 6 or lower battle cards for each strategy card in your strategy zone.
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


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return CardEffect.monster_has_trait(owner, CardEnums.CardTrait.SECOND_FORM)


func get_burst_rank() -> int:
	return 2


func on_enter(ctx: EffectContext) -> void:
	var has_second_form: bool = CardEffect.monster_stack_has_trait(ctx.owner, CardEnums.CardTrait.SECOND_FORM)

	if not has_second_form:
		return

	var strategy_count: int = ctx.owner.count_strategies_in_play()

	# Destroy 1 per strategy card (exact-N, clamped to available targets)
	await ctx.effect_handler.destroy_zone_targets(
		ctx.owner.player_id, ctx.opponent,
		func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 6,
		strategy_count, PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [6]))
