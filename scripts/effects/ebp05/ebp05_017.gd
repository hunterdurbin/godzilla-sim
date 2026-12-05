extends CardEffect

## EBP05-017: King Ghidorah(2026) - Monster Rank 3 (Green)
## <When Invading> If you discarded a card with <《MINUS ZERO》> from your hand
## for this invasion, decrease your opponent's <Rage> by 1. (Activates twice
## if you invade by 2 zones.)
##
## Tested: Yes
## Known issues: None
## Edge cases: An invasion cost replaced by a mill (EBP03-004) discards no
##   card from the hand (PlayerState.last_invasion_card is {}).
## Rules: <When Invading> resolves once per zone advanced (12.3), hence
##   twice on an invade 2.
## Interactions: Same condition as EBP05-015.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, opponent: PlayerState, effect_handler = null) -> bool:
	return _reduces_rage(owner, opponent, effect_handler) and owner.hand.any(CardUtils.is_minus_zero_cost)


func bot_prefers_invasion_cost(owner: PlayerState, opponent: PlayerState, cost_card: Dictionary, effect_handler = null) -> bool:
	return CardUtils.is_minus_zero_cost(cost_card) and _reduces_rage(owner, opponent, effect_handler)


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if not CardUtils.has_trait(ctx.owner.last_invasion_card, CardEnums.CardTrait.MINUS_ZERO):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)


func _reduces_rage(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler) -> bool:
	## The reduction would lower the opponent's Rage now: not prevented, and
	## above its floor (EffectHandler.get_reducible_rage, what
	## RageMover.decrease applies). Read before the invasion moves our
	## monster, so a floor that depends on the zones (EBP05-005's
	## <Dominate>) is read on the current ones.
	if effect_handler == null:
		return opponent.has_rage()
	return effect_handler.get_reducible_rage(opponent.player_id, owner.player_id) > 0
