extends CardEffect

## EBP03-020: Mothra Leo - Monster Rank 3 (Blue)
## When you successfully counter your opponent’s monster card, if you have a card with
## <Base> in play, <Destroy> 1 opponent’s rank 7 or lower battle card.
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
	return 7


func bot_can_fulfill_counter_success(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.has_strategy_in_play_matching(CardUtils.is_base)


func on_counter_success(ctx: EffectContext) -> void:
	if not ctx.owner.has_strategy_in_play_matching(CardUtils.is_base):
		return
	await ctx.effect_handler.destroy_zone_target(
		ctx.owner.player_id, ctx.opponent,
		func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 7,
		PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [7]))
