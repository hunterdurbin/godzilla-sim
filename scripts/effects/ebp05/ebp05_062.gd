extends CardEffect

## EBP05-062: Gravity Beam - Strategy Rank 4 (Green)
## Halve your opponent's <Rage>, rounding up. (For example, 8 <Rage> becomes
## 4, and 3 becomes 2.)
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
## Interactions: EBP05-005 (Rage floor), EBP03-004 (prevention).
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler = null) -> bool:
	## The halving would lower the opponent's Rage now: half of it, rounded
	## down (5.19.2), is at least 1, and the reduction is neither prevented
	## (EBP03-004) nor held at a Rage floor (EBP05-005; 5.19.2.1: 'If, for
	## any reason, this value can only be decreased down to a certain value,
	## the value is decreased until it reaches that value.') —
	## EffectHandler.get_reducible_rage, the cap RageMover applies.
	@warning_ignore("integer_division")
	var halved: int = opponent.rage / 2
	if effect_handler == null:
		return halved > 0
	return mini(halved, effect_handler.get_reducible_rage(opponent.player_id, owner.player_id)) > 0


func on_enter(ctx: EffectContext) -> void:
	ctx.effect_handler.reduce_rage_by_half(ctx.opponent.player_id, ctx.owner.player_id)
