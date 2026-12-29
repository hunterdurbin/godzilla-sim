extends CardEffect
## EBP04-049: Ebirah(2004) - Battle Rank 5 (Blue)
## At the beginning of your counter phase, if you have a rank 8 or higher battle card in
## your zones, reveal the top card of your deck and send it to your discard pile. If the
## revealed card is blue, <Destroy> 1 of your rank 8 or higher battle cards. If it is
## not blue, reduce your opponent’s <Rage> by 2.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent", "mill_self"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## An empty deck reveals nothing (it is not reshuffled for this). The
	## revealed card's color can't be known; with no Rage to take, the
	## ability can only <Destroy> our own card. Without a handler, printed
	## ranks.
	var has_rank8_plus: bool
	if effect_handler != null:
		has_rank8_plus = not effect_handler.get_zones_in_rank_range(owner.player_id, 8, -1).is_empty()
	else:
		has_rank8_plus = owner.has_battle_card_matching(CardUtils.rank_at_least.bind(8))
	return has_rank8_plus and not owner.main_deck.is_empty() \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var has_rank8_plus: bool = not ctx.effect_handler.get_zones_in_rank_range(
		ctx.owner.player_id, 8, -1).is_empty()
	if not has_rank8_plus:
		return

	var top_card := await ctx.mill_one()
	if top_card.is_empty():
		return

	var is_blue: bool = CardUtils.has_color(top_card, CardEnums.CardColor.BLUE)

	if not is_blue:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 2)
	else:
		var valid_zones: Array[int] = ctx.effect_handler.get_zones_in_rank_range(
			ctx.owner.player_id, 8, -1)
		if not valid_zones.is_empty():
			var chosen: int = await ctx.effect_handler.select_zone_target(
				ctx.owner.player_id, ctx.owner.player_id, valid_zones,
				PromptText.of("STR_EFF_DESTROY_OWN_RANK_HIGHER_FMT", [8]))
			if chosen >= 0:
				await ctx.effect_handler.destroy_zones(ctx.owner, [chosen])
