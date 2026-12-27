extends CardEffect

## EBP03-041: Godzilla(2023) - Battle Rank 8 (Red)
## <Enter> If this is in the same column as your opponent’s monster card and your
## monster card has 2 or more <Rage> , reduce your opponent’s <Rage> by 2.
## When this card would be <Destroy> , put this card on the bottom of your deck instead.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent", "column_dependent_monster"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The column is not checked: the hint is asked before a zone is picked.
	## Every zone the opponent's monster can stand in faces one of ours, and
	## "column_dependent_monster" steers the zone pick there.
	return owner.rage >= 2 and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if not is_in_opponent_monster_column(ctx):
		return

	# Check own rage >= 2
	if ctx.owner.rage < 2:
		return

	# Reduce opponent rage by 2
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 2)


func on_would_be_destroyed(_ctx: EffectContext) -> bool:
	# Move to deck bottom instead of being destroyed
	return true
