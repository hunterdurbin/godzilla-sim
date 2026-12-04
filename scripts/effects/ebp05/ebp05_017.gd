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


func bot_can_fulfill_on_when_invading(owner: PlayerState, opponent: PlayerState) -> bool:
	return opponent.has_rage() and owner.hand.any(_is_minus_zero_cost)


func bot_prefers_invasion_cost(_owner: PlayerState, opponent: PlayerState, cost_card: Dictionary) -> bool:
	return opponent.has_rage() and _is_minus_zero_cost(cost_card)


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if not CardUtils.has_trait(ctx.owner.last_invasion_card, CardEnums.CardTrait.MINUS_ZERO):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)


static func _is_minus_zero_cost(card: Dictionary) -> bool:
	return int(card.get("invasion_icon", 0)) > 0 and CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)
