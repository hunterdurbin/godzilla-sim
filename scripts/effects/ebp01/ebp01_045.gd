extends CardEffect

## EBP01-045: Meganula - Battle Rank 2 (Blue)
## <Enter> If this card is in the same column as your opponent's monster card and you
## have 2 or more battle cards in your zones, reduce your opponent's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["column_dependent_monster", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The column is not checked: the hint is asked before a zone is picked.
	## Every zone the opponent's monster can stand in faces one of ours, and
	## "column_dependent_monster" steers the zone pick there.
	## This card is one of the "2 or more battle cards" once it is in a zone.
	return not owner.get_battle_card_zone_indices().is_empty() \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if not is_in_opponent_monster_column(ctx):
		return

	if ctx.owner.get_battle_card_zone_indices().size() < 2:
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
