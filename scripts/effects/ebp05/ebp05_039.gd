extends CardEffect

## EBP05-039: Godzilla Jr. - Battle Rank 7 (Blue)
## If your opponent has no strategy cards in play, this card gains +5,000
## counter power.
## <Enter> <Destroy> 1 of your opponent's strategy cards. If there is a card
## underneath this card, <Destroy> all of your opponent's strategy cards
## instead.
##
## Tested: Yes
## Known issues: None
## Edge cases: A card underneath — it evolved from Little Godzilla, or was
##   played on top of a card — destroys every strategy card, no prompt.
## Rules: Q802 "Q: When destroying a strategy card, can you also destroy those
##   outside the strategy area? A: No, you may not."
## Interactions: EBP05-033 Little Godzilla evolves into it.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "boosts_cp"]


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return opponent.has_any_strategy_in_play()


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 0 if ctx.opponent.has_any_strategy_in_play() else 5000


func on_enter(ctx: EffectContext) -> void:
	var occupied: Array[int] = []
	for i in range(ctx.opponent.strategy_zones.size()):
		if not ctx.opponent.strategy_zones[i].is_empty():
			occupied.append(i)
	if occupied.is_empty():
		return
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx >= 0 and not ctx.effect_handler.get_cards_under_top(ctx.owner, zone_idx).is_empty():
		for strat_idx in occupied:
			await ctx.effect_handler.destroy_strategy_zone(ctx.opponent, strat_idx)
		return
	var chosen: int = await ctx.effect_handler.select_strategy_target(
		ctx.owner.player_id, ctx.opponent.player_id, occupied, tr("STR_EFF_DESTROY_OPP_STRATEGY"))
	if chosen >= 0:
		await ctx.effect_handler.destroy_strategy_zone(ctx.opponent, chosen)
