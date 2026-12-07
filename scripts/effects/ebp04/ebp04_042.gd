extends CardEffect
## EBP04-042: Mothra(imago)(2004) - Battle Rank 7 (Red)
## <Enter> If you have 3 or more rank 1 strategy cards in your discard pile, reduce your
## opponent’s <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: 5.19.2.1 (Rage floor caps the reduction; bot hint)
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The -1 would lower the opponent's Rage now (it resolves on our turn):
	## it is neither prevented (EBP03-004) nor held at a Rage floor
	## (EBP05-005; 5.19.2.1: 'If, for any reason, this value can only be
	## decreased down to a certain value, the value is decreased until it
	## reaches that value.') — EffectHandler.get_reducible_rage, the cap
	## RageMover applies.
	if effect_handler == null:
		return opponent.has_rage()
	return effect_handler.get_reducible_rage(opponent.player_id, owner.player_id) > 0


func on_enter(ctx: EffectContext) -> void:
	var rank1_strat_count: int = 0
	for card in ctx.owner.discard_pile:
		if CardUtils.is_strategy(card) and card.get("rank", 0) == 1:
			rank1_strat_count += 1
	if rank1_strat_count < 3:
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
