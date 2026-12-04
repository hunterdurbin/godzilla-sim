extends CardEffect

## EBP05-015: King Ghidorah(2026) - Monster Rank 2 (Green)
## <When Invading> If you discarded a card with <《MINUS ZERO》> from your hand
## for this invasion, <Destroy> 1 of your opponent's rank 6 or lower battle
## cards. (Activates twice if you invade by 2 zones.)
##
## Tested: Yes
## Known issues: None
## Edge cases: An invasion cost replaced by a mill (EBP03-004) discards no
##   card from the hand (PlayerState.last_invasion_card is {}).
## Rules: <When Invading> resolves once per zone advanced (12.3), hence
##   twice on an invade 2.
## Interactions: Same condition as EBP05-017.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 6


func bot_can_fulfill_on_when_invading(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.hand.any(_is_minus_zero_cost)


func bot_prefers_invasion_cost(_owner: PlayerState, opponent: PlayerState, cost_card: Dictionary) -> bool:
	return _is_minus_zero_cost(cost_card) and opponent.get_battle_card_zone_indices_matching(
			func(card: Dictionary) -> bool: return int(card.get("rank", 0)) <= 6).size() > 0


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if not CardUtils.has_trait(ctx.owner.last_invasion_card, CardEnums.CardTrait.MINUS_ZERO):
		return
	await ctx.effect_handler.destroy_zone_target(
		ctx.owner.player_id, ctx.opponent,
		func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 6,
		tr("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT") % 6)


static func _is_minus_zero_cost(card: Dictionary) -> bool:
	return int(card.get("invasion_icon", 0)) > 0 and CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)
