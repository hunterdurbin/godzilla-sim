extends CardEffect

## EBP05-062: Gravity Beam - Strategy Rank 4 (Green)
## Your opponent’s <Rage> becomes half its current value, rounded up. (For
## example, if your opponent’s <Rage> is 8, it becomes 4; if it is 3, it
## becomes 2.)
##
## Tested: Yes
## Known issues: None
## Edge cases: 0 or 1 Rage is unchanged.
## Rules: 5.19.2 "reduce by half": 'To "reduce" the value of a piece of
##   information "by half" means to "decrease the value of that information
##   by half of the value of that information at the point in time this
##   effect was first applied". Any fractions are rounded down.' — the
##   decrease rounds down, so the Rage left rounds up (8 → 4, 3 → 2).
##   5.19.2.1: 'If, for any reason, this value can only be decreased down to
##   a certain value, the value is decreased until it reaches that value.' —
##   a Rage floor (EBP05-005) stops it there; reduction prevention
##   (EBP03-004) applies as to any decrease
##   (hunterdurbin/godzilla-sim-issue-tracker#65 row 11).
##   Official Q&A: Q730 "Q: Is “reduce 【Rage】 by half” included in “reduce
##   【Rage】”? A: Yes, it is included."
## Interactions: EBP05-005 (Rage floor), EBP03-004 (prevention).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The halving would lower the opponent's Rage now: half of it, rounded
	## down (5.19.2), is at least 1, and the reduction is neither prevented
	## (EBP03-004) nor held at a Rage floor (EBP05-005; 5.19.2.1: 'If, for
	## any reason, this value can only be decreased down to a certain value,
	## the value is decreased until it reaches that value.') —
	## EffectHandler.get_half_reducible_rage_by_opponent, what
	## reduce_rage_by_half takes.
	if effect_handler == null:
		return opponent.rage >= 2
	return effect_handler.get_half_reducible_rage_by_opponent(opponent.player_id) > 0


func on_enter(ctx: EffectContext) -> void:
	ctx.effect_handler.reduce_rage_by_half(ctx.opponent.player_id)
