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
##   Official Q&A: Q749: <When Invading> triggers after this monster card
##   advances as a result of invading. Q750: the advancement resolves before
##   the <When Invading> effect. Q751 "Q: If I discard a card with an Invade
##   value of 2 and advance 2 zones, do I resolve the 【When Invading】 effect
##   once after moving the first zone, before advancing to the second? A: No,
##   it does not. Resolve all advancement first, then resolve the 【When
##   Invading】 ability." Q753: it does not trigger from end-phase or effect
##   advancement. Q787: all advancement from invading resolves first, then
##   <When Invading>; the monster cannot advance a second time into a zone 8
##   that the effect has just emptied.
## Interactions: Same condition as EBP05-015.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Read before the invasion moves our monster, so a floor that depends on
	## the zones (EBP05-005's <Dominate>) is read on the current ones.
	return opponent_rage_reducible_now(owner, opponent, effect_handler) \
			and owner.hand.any(CardUtils.is_minus_zero_cost)


func bot_prefers_invasion_cost(owner: PlayerState, opponent: PlayerState, cost_card: Dictionary, effect_handler: EffectHandler = null) -> bool:
	return CardUtils.is_minus_zero_cost(cost_card) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if not CardUtils.has_trait(ctx.owner.last_invasion_card, CardEnums.CardTrait.MINUS_ZERO):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
