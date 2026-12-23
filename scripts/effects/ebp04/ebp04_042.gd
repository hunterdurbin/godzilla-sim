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
	## The -1 resolves on our turn (<Enter>), with its own condition: 3 or
	## more rank 1 strategy cards in our discard pile.
	return _has_three_rank_one_strategies(owner) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if not _has_three_rank_one_strategies(ctx.owner):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


static func _has_three_rank_one_strategies(player: PlayerState) -> bool:
	return CardUtils.count(player.discard_pile, CardUtils.is_strategy_of_rank.bind(1)) >= 3
